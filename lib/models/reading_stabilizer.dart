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
  /// reading is only being held through an unconfirmed change, an unconfirmed
  /// octave-sized gap or a short dropout.
  final bool frameApplied;
}

/// Temporal stabilizer between the pitch detector and the tuner gauge.
///
/// It keeps a decaying note steady while its signal sinks into the noise
/// floor, without slowing down fresh plucks heard clearly:
///
/// * Full-quality frames (`confidence >= fullQualityConfidence`) keep the
///   exact [CentsSmoother] response: clean plucks, the demo source and tests
///   all land here, and a large gap opens the filter in a single frame.
/// * Trusted frames (`confidence >= instantConfidence`) acquire immediately
///   and switch target string immediately. Between [instantConfidence] and
///   [fullQualityConfidence] the needle moves through the damped path below.
/// * Damped frames (`confidence < fullQualityConfidence`, same target) never
///   open the filter above [CentsSmoother.steadyAlpha]. The step is
///   `alpha * gap`, where `alpha` runs from [dampedAlphaFloor] to 1 times
///   [CentsSmoother.steadyAlpha] as confidence quality rises from
///   [qualityFloor] to [fullQualityConfidence]; for gaps beyond
///   [farGapCents] the step is capped at `alpha * farGapCents`. The needle
///   still follows a real drift (a peg turn, a bending string, the late tail
///   of a low note), but a coherent noise burst far from the reading only
///   nudges it instead of dragging it across the scale.
/// * An octave-sized gap (`> hugeGapCents`) on a damped frame is held until
///   [hugeGapFrames] consecutive frames agree in direction and stay within
///   [toleranceCents] of the first, then the reading snaps to the latest
///   frame. A lone subharmonic or octave slip never moves the needle.
/// * Weak frames (`confidence < acquireConfidence`) never acquire a note.
///   From [acquireConfidence] up, [weakAcquireFrames] consistent frames
///   acquire (or re-acquire) and [weakSwitchFrames] consistent frames change
///   target string in Auto mode.
/// * Valid frames on the active string never drop the lock. A short dropout
///   after a damped reading holds the last reading for up to [holdFrames]
///   missed frames so the end of a decay stops once instead of flickering
///   between reading and silence. A dropout after a trusted reading clears
///   immediately.
class ReadingStabilizer {
  static const double instantConfidence = 0.9;
  static const double fullQualityConfidence = 0.95;
  static const double qualityFloor = 0.75;
  static const double acquireConfidence = 0.8;
  static const double dampedAlphaFloor = 0.4;
  static const double farGapCents = 6.0;
  static const double toleranceCents = 10.0;
  static const double hugeGapCents = 100.0;
  static const int weakAcquireFrames = 3;
  static const int weakSwitchFrames = 3;
  static const int hugeGapFrames = 3;
  static const int holdFrames = 3;

  int? _targetIndex;
  double? _value;
  double _lastConfidence = 0;
  int _missStreak = 0;

  // Agreeing frames for acquiring a weak note from scratch.
  int? _acquireTarget;
  double _acquireAnchor = 0;
  int _acquireCount = 0;

  // Agreeing frames for a weak target-string change in Auto mode.
  int? _switchTarget;
  double _switchAnchor = 0;
  int _switchCount = 0;

  // Agreeing frames for an octave-sized gap on a damped frame.
  int _hugeSign = 0;
  double _hugeAnchor = 0;
  int _hugeCount = 0;

  /// String of the active reading, or null when there is none.
  int? get targetIndex => _targetIndex;

  /// Latest stabilized cents, or null when there is no active reading.
  double? get value => _value;

  static double _quality(double confidence) =>
      ((confidence - qualityFloor) / (fullQualityConfidence - qualityFloor))
          .clamp(0.0, 1.0);

  static double _dampedAlpha(double confidence) =>
      CentsSmoother.steadyAlpha *
      (dampedAlphaFloor + (1 - dampedAlphaFloor) * _quality(confidence));

  static double _classicAlpha(double gapAbs) {
    final t =
        ((gapAbs - CentsSmoother.jumpStartCents) /
                (CentsSmoother.jumpFullCents - CentsSmoother.jumpStartCents))
            .clamp(0.0, 1.0);
    return CentsSmoother.steadyAlpha +
        (CentsSmoother.jumpAlpha - CentsSmoother.steadyAlpha) * t;
  }

  StabilizedReading _active({required bool applied}) => StabilizedReading(
    targetIndex: _targetIndex!,
    cents: _value!,
    frameApplied: applied,
  );

  void _clearAcquirePending() {
    _acquireTarget = null;
    _acquireAnchor = 0;
    _acquireCount = 0;
  }

  void _clearSwitchPending() {
    _switchTarget = null;
    _switchAnchor = 0;
    _switchCount = 0;
  }

  void _clearHugePending() {
    _hugeSign = 0;
    _hugeAnchor = 0;
    _hugeCount = 0;
  }

  void _clearPending() {
    _clearAcquirePending();
    _clearSwitchPending();
    _clearHugePending();
  }

  void _clear() {
    _targetIndex = null;
    _value = null;
    _lastConfidence = 0;
    _missStreak = 0;
    _clearPending();
  }

  void _activate(int targetIndex, double cents) {
    _targetIndex = targetIndex;
    _value = cents;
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
  /// Returns the held reading through a brief dropout after a damped frame,
  /// or null when the reading was cleared (immediately after a trusted frame,
  /// or after [holdFrames] consecutive misses were held after a damped one).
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
    if (_missStreak > holdFrames) {
      _clear();
      return null;
    }
    return _active(applied: false);
  }

  /// Feeds one valid frame: [rawCents] is the deviation against
  /// [candidateIndex], the string the raw pitch points at.
  ///
  /// Returns null when a weak note is still waiting for confirmation; the
  /// caller should show no active pitch then.
  StabilizedReading? add({
    required int candidateIndex,
    required double rawCents,
    required double confidence,
  }) {
    _missStreak = 0;
    _lastConfidence = confidence;
    final activeValue = _value;
    final activeTarget = _targetIndex;

    if (activeValue == null || activeTarget == null) {
      _clearSwitchPending();
      _clearHugePending();
      if (confidence >= instantConfidence) {
        _activate(candidateIndex, rawCents);
        return _active(applied: true);
      }
      return _acquireWeak(candidateIndex, rawCents, confidence);
    }

    if (candidateIndex != activeTarget) {
      _clearAcquirePending();
      _clearHugePending();
      if (confidence >= instantConfidence) {
        _activate(candidateIndex, rawCents);
        return _active(applied: true);
      }
      return _switchWeak(candidateIndex, rawCents);
    }

    // Same target: the frame either lands on the active reading or waits.
    _clearAcquirePending();
    _clearSwitchPending();

    if (confidence >= fullQualityConfidence) {
      _clearHugePending();
      final gap = rawCents - activeValue;
      _value = activeValue + gap * _classicAlpha(gap.abs());
      return _active(applied: true);
    }
    return _applyDampedMove(activeValue, rawCents, confidence);
  }

  /// Confidence-damped move on the active target.
  ///
  /// Small gaps follow `alpha * gap`; far gaps are capped at
  /// `alpha * farGapCents` per frame; octave-sized gaps are held until
  /// [hugeGapFrames] agreeing frames prove they are real.
  StabilizedReading _applyDampedMove(
    double activeValue,
    double rawCents,
    double confidence,
  ) {
    final gap = rawCents - activeValue;
    final absGap = gap.abs();

    if (absGap > hugeGapCents) {
      final sign = gap.isNegative ? -1 : 1;
      if (_hugeSign == sign &&
          _hugeCount > 0 &&
          (rawCents - _hugeAnchor).abs() <= toleranceCents) {
        _hugeCount++;
      } else {
        _hugeSign = sign;
        _hugeAnchor = rawCents;
        _hugeCount = 1;
      }
      if (_hugeCount >= hugeGapFrames) {
        _value = rawCents;
        _clearPending();
        return _active(applied: true);
      }
      return _active(applied: false);
    }
    _clearHugePending();

    final alpha = _dampedAlpha(confidence);
    final step = absGap > farGapCents
        ? (gap.isNegative ? -1 : 1) * alpha * farGapCents
        : gap * alpha;
    _value = activeValue + step;
    return _active(applied: true);
  }

  StabilizedReading? _switchWeak(int candidateIndex, double rawCents) {
    if (_switchTarget == candidateIndex &&
        _switchCount > 0 &&
        (rawCents - _switchAnchor).abs() <= toleranceCents) {
      _switchCount++;
    } else {
      _switchTarget = candidateIndex;
      _switchAnchor = rawCents;
      _switchCount = 1;
    }
    if (_switchCount >= weakSwitchFrames) {
      _activate(candidateIndex, rawCents);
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
      _clearAcquirePending();
      return null;
    }
    if (_acquireTarget == candidateIndex &&
        _acquireCount > 0 &&
        (rawCents - _acquireAnchor).abs() <= toleranceCents) {
      _acquireCount++;
    } else {
      _acquireTarget = candidateIndex;
      _acquireAnchor = rawCents;
      _acquireCount = 1;
    }
    if (_acquireCount >= weakAcquireFrames) {
      _activate(candidateIndex, rawCents);
      return _active(applied: true);
    }
    return null;
  }
}
