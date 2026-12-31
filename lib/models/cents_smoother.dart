/// Adaptive smoothing of cents readings for one target string.
///
/// Tuned for the real engine's 32 ms frame hop: on a held note small
/// frame-to-frame differences are filtered hard so the needle stays still;
/// larger jumps open the filter up so a pluck or peg turn is tracked within
/// one or two frames instead of a long exponential tail.
///
/// Deviations from different strings have different zero points, so callers
/// must [reset] when the target string changes.
class CentsSmoother {
  static const double steadyAlpha = 0.2;
  static const double jumpAlpha = 0.85;
  static const double jumpStartCents = 1.5;
  static const double jumpFullCents = 8.0;

  double? _value;

  /// Latest smoothed reading, or null when there is no active pitch.
  double? get value => _value;

  /// Smoothes [rawCents] and returns the new reading.
  ///
  /// The first sample after construction or [reset] is taken as-is, so a new
  /// string starts from its exact raw deviation.
  double add(double rawCents) {
    final previous = _value;
    if (previous == null) {
      return _value = rawCents;
    }
    final gap = (rawCents - previous).abs();
    final t = ((gap - jumpStartCents) / (jumpFullCents - jumpStartCents)).clamp(
      0.0,
      1.0,
    );
    final alpha = steadyAlpha + (jumpAlpha - steadyAlpha) * t;
    return _value = previous + (rawCents - previous) * alpha;
  }

  void reset() {
    _value = null;
  }
}
