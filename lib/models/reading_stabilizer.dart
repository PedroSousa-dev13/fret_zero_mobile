import 'dart:math' as math;

import 'cents_smoother.dart';

/// Outcome of feeding one frame to [ReadingStabilizer].
class StabilizedReading {
  const StabilizedReading({
    required this.targetIndex,
    required this.cents,
    required this.frameApplied,
  });

  /// String this reading belongs to.
  final int targetIndex;

  /// Stabilized deviation from [targetIndex]'s pitch, in cents.
  final double cents;

  /// True when this frame's pitch fed [targetIndex]; false when the previous
  /// reading is only being held through an unconfirmed string change.
  final bool frameApplied;
}

/// Temporal stabilizer between the pitch detector and the tuner gauge.
///
/// Keeps a decaying note steady while its signal sinks into the noise floor,
/// without slowing down fresh plucks heard clearly:
///
/// * Trusted frames (`confidence >= instantConfidence`) acquire immediately
///   and switch target immediately. Only full-quality frames
///   (`confidence >= fullQualityConfidence`) open the filter fully in one
///   frame like [CentsSmoother]: clean plucks, the demo source and tests all
///   land here. Merely trusted frames (0.90–0.95, typical of the late tail of
///   a low string) still confirm larger gaps over two frames and are damped
///   by quality, which keeps tail jitter out of the needle.
/// * Weak frames (`confidence < instantConfidence`) are damped by
///   confidence, need two agreeing frames before the filter opens on a move
///   larger than [jumpStartCents], never follow an octave-sized gap on their
///   own, and need [weakAcquireFrames] consistent frames at
///   [acquireConfidence] or better to acquire (or re-acquire) or
///   [weakSwitchFrames] consistent frames to change target string in Auto
///   mode.
/// * A run of weak frames that keeps jumping by more than [hugeGapCents]
///   drops the lock instead of chasing the noise.
/// * A short dropout right after a weak reading holds the last reading for
///   [holdFrames] frames, so the end of a decay stops once instead of
///   flickering between reading and silence. A dropout after a trusted
///   reading clears immediately.
class ReadingStabilizer {
  static const double instantConfidence = 0.9;
  static const double qualityFloor = 0.75;
  static const double fullQualityConfidence = 0.95;
  static const double acquireConfidence = 0.85;
  static const double toleranceCents = 10.0;
  static const double hugeGapCents = 100.0;
  static const int weakAcquireFrames = 3;
  static const int weakSwitchFrames = 3;
  static const int weakClearFrames = 5;
  static const int holdFrames = 3;
  static const double jumpQualityExponent = 6.0;

  int? _targetIndex;
  double? _value;
  double _lastConfidence = 0;
  int _missStreak = 0;

  // Agreeing frames for a weak pitch move on the active target.
  double? _pendingJump;
  int _pendingSign = 0;
  int _pendingJumpCount = 0;
  int _weakMoves = 0;

  // Agreeing frames for acquiring a weak note from scratch.
  int? _acquireTarget;
  double? _acquireValue;
  int _acquireCount = 0;

  // Agreeing frames for a weak target-string change in Auto mode.
  int? _pendingTarget;
  double? _pendingTargetValue;
  int _pendingTargetCount = 0;

  /// String of the active reading, or null when there is none.
  int? get targetIndex => _targetIndex;

  /// Latest stabilized cents, or null when there is no active reading.
  double? get value => _value;

  static double _quality(double confidence) =>
      ((confidence - qualityFloor) / (fullQualityConfidence - qualityFloor))
          .clamp(0.0, 1.0);

  StabilizedReading _active({required bool applied}) => StabilizedReading(
    targetIndex: _targetIndex!,
    cents: _value!,
    frameApplied: applied,
  );

  void _clearPending() {
    _pendingJump = null;
    _pendingSign = 0;
    _pendingJumpCount = 0;
    _weakMoves = 0;
    _acquireTarget = null;
    _acquireValue = null;
    _acquireCount = 0;
    _pendingTarget = null;
    _pendingTargetValue = null;
    _pendingTargetCount = 0;
  }

  void _clear() {
    _targetIndex = null;
    _value = null;
    _lastConfidence = 0;
    _missStreak = 0;
    _clearPending();
  }

  /// Drops all state. Call on start/stop, tuning/target changes or when the
  /// caller discards the current reading.
  void reset() => _clear();

  /// Restarts from a single known [cents] on [targetIndex], bypassing the
  /// weak-frame confirmation. Used when the user changes a target, tuning or
  /// pitch setting and the latest frame is re-evaluated immediately.
  StabilizedReading seed({
    required int targetIndex,
    required double cents,
    required double confidence,
  }) {
    _targetIndex = targetIndex;
    _value = cents;
    _lastConfidence = confidence;
    _missStreak = 0;
    _clearPending();
    return _active(applied: true);
  }

  /// Feeds a frame that failed validation (silence or low confidence).
  ///
  /// Returns the held reading during a brief dropout after a weak frame, or
  /// null when the reading was cleared (immediately after a trusted frame,
  /// or after [holdFrames] consecutive misses after a weak one).
  StabilizedReading? miss() {
    if (_value == null) {
      _clearPending();
      _missStreak = 0;
      return null;
    }
    if (_lastConfidence >= instantConfidence) {
      _clear();
      return null;
    }
    _missStreak++;
    _clearPending();
    if (_missStreak >= holdFrames) {
      _clear();
      return null;
    }
    return _active(applied: false);
  }

  /// Feeds one valid frame: [rawCents] is the deviation against
  /// [candidateIndex], the string the raw pitch points at.
  ///
  /// Returns null when a weak note is still waiting for confirmation or when
  /// the reading was dropped; the caller should show no active pitch then.
  StabilizedReading? add({
    required int candidateIndex,
    required double rawCents,
    required double confidence,
  }) {
    _missStreak = 0;
    _lastConfidence = confidence;
    final activeValue = _value;
    final activeTarget = _targetIndex;

    // Trusted frames acquire and switch target at once.
    if (confidence >= instantConfidence) {
      if (activeValue == null || activeTarget != candidateIndex) {
        _clearPending();
        _targetIndex = candidateIndex;
        _value = rawCents;
        return _active(applied: true);
      }
      // Only full-quality frames open the filter on a large gap in a single
      // frame; merely trusted frames (0.90–0.95) still go through the
      // two-frame confirmation, which keeps late-tail jitter out of the
      // needle on low strings whose confidence stays high while the noise
      // starts to shift the period.
      if (confidence >= fullQualityConfidence) {
        _clearPending();
        final gap = rawCents - activeValue;
        final t =
            ((gap.abs() - CentsSmoother.jumpStartCents) /
                    (CentsSmoother.jumpFullCents -
                        CentsSmoother.jumpStartCents))
                .clamp(0.0, 1.0);
        final alpha =
            CentsSmoother.steadyAlpha +
            (CentsSmoother.jumpAlpha - CentsSmoother.steadyAlpha) * t;
        _value = activeValue + gap * alpha;
        return _active(applied: true);
      }
      return _applyMove(rawCents, confidence);
    }

    if (activeValue == null || activeTarget == null) {
      return _acquireWeak(candidateIndex, rawCents, confidence);
    }
    if (candidateIndex != activeTarget) {
      return _switchWeak(candidateIndex, rawCents);
    }
    return _applyMove(rawCents, confidence);
  }

  /// Quality-damped move on the active target: follows small gaps slowly,
  /// opens only after two agreeing frames on larger gaps, and never accepts
  /// an octave-sized gap from a non-full-confidence frame.
  StabilizedReading? _applyMove(double rawCents, double confidence) {
    final activeValue = _value!;
    _pendingTarget = null;
    _pendingTargetValue = null;
    _pendingTargetCount = 0;

    final q = _quality(confidence);
    final steady = CentsSmoother.steadyAlpha * (0.25 + 0.75 * q);
    final gap = rawCents - activeValue;
    final absGap = gap.abs();
    if (absGap <= CentsSmoother.jumpStartCents) {
      _pendingJump = null;
      _pendingSign = 0;
      _pendingJumpCount = 0;
      _weakMoves = 0;
      _value = activeValue + gap * steady;
      return _active(applied: true);
    }

    final sign = gap < 0 ? -1 : 1;
    final pending = _pendingJump;
    if (pending != null &&
        _pendingSign == sign &&
        (rawCents - pending).abs() <= toleranceCents) {
      _pendingJumpCount++;
      _pendingJump = rawCents;
    } else {
      _pendingJump = rawCents;
      _pendingSign = sign;
      _pendingJumpCount = 1;
    }

    if (_pendingJumpCount >= 2 && absGap <= hugeGapCents) {
      final t =
          ((absGap - CentsSmoother.jumpStartCents) /
                  (CentsSmoother.jumpFullCents -
                      CentsSmoother.jumpStartCents))
              .clamp(0.0, 1.0);
      final open =
          CentsSmoother.steadyAlpha +
          (CentsSmoother.jumpAlpha - CentsSmoother.steadyAlpha) * t;
      final alpha = steady + (open - steady) * math.pow(q, jumpQualityExponent);
      _value = activeValue + gap * alpha;
      _weakMoves = 0;
      return _active(applied: true);
    }
    if (absGap <= toleranceCents) {
      _value = activeValue + gap * steady;
      _weakMoves = 0;
      return _active(applied: true);
    }
    _weakMoves++;
    if (_weakMoves >= weakClearFrames) {
      _clear();
      return null;
    }
    return _active(applied: false);
  }

  StabilizedReading? _switchWeak(int candidateIndex, double rawCents) {
    final pending = _pendingTargetValue;
    if (_pendingTarget == candidateIndex &&
        pending != null &&
        (rawCents - pending).abs() <= toleranceCents) {
      _pendingTargetCount++;
    } else {
      _pendingTarget = candidateIndex;
      _pendingTargetCount = 1;
    }
    _pendingTargetValue = rawCents;
    _pendingJump = null;
    _pendingSign = 0;
    _pendingJumpCount = 0;
    _weakMoves = 0;
    if (_pendingTargetCount >= weakSwitchFrames) {
      _targetIndex = candidateIndex;
      _value = rawCents;
      _clearPending();
      return _active(applied: true);
    }
    return _active(applied: false);
  }

  StabilizedReading? _acquireWeak(
    int candidateIndex,
    double rawCents,
    double confidence,
  ) {
    if (confidence < acquireConfidence) {
      _clearPending();
      return null;
    }
    final pending = _acquireValue;
    if (_acquireTarget == candidateIndex &&
        pending != null &&
        (rawCents - pending).abs() <= toleranceCents) {
      _acquireCount++;
    } else {
      _acquireTarget = candidateIndex;
      _acquireCount = 1;
    }
    _acquireValue = rawCents;
    if (_acquireCount >= weakAcquireFrames) {
      _targetIndex = candidateIndex;
      _value = rawCents;
      _clearPending();
      return _active(applied: true);
    }
    return null;
  }
}
