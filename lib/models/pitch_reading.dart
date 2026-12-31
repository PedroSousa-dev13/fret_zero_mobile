/// One analysis frame coming from a pitch-detection engine.
class PitchFrame {
  const PitchFrame({
    required this.frequencyHz,
    required this.confidence,
    required this.level,
    required this.timestamp,
  });

  /// Detected fundamental frequency, or null when no pitch was found.
  final double? frequencyHz;

  /// 0..1 — how trustworthy the detection is.
  final double confidence;

  /// 0..1 — input level of the frame (for the mic-level meter).
  final double level;

  final DateTime timestamp;

  bool get hasPitch =>
      frequencyHz != null && frequencyHz! > 0 && confidence > 0;
}

/// High-level state shown by the tuner screen.
enum TunerState {
  /// No confident pitch (silence / noise).
  noSignal,

  /// Pitch detected but still settling.
  detecting,

  /// Within tolerance of the target string.
  inTune,

  /// Pitch detected, outside tolerance.
  outOfTune,

  /// A string is pinned but another string was played.
  wrongString,
}
