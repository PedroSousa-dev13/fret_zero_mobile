import 'music_theory.dart';

/// User-adjustable tuner preferences.
class TunerSettings {
  const TunerSettings({
    this.a4Hz = 440,
    this.toleranceCents = 5,
    this.notation = Notation.letter,
    this.showHz = true,
    this.showActionHint = true,
    this.minConfidence = 0.6,
    this.hapticsEnabled = true,
    this.feedbackSoundEnabled = false,
  });

  /// A4 reference pitch in Hz (typically 430..450).
  final double a4Hz;

  /// "In tune" window, in cents around the target.
  final int toleranceCents;

  final Notation notation;

  final bool showHz;
  final bool showActionHint;

  /// Minimum detector confidence (0..1) before a pitch is trusted.
  final double minConfidence;

  /// Vibrate when the tuned string enters the in-tune window.
  final bool hapticsEnabled;

  /// Play a short chime when the tuned string enters the in-tune window.
  final bool feedbackSoundEnabled;

  TunerSettings copyWith({
    double? a4Hz,
    int? toleranceCents,
    Notation? notation,
    bool? showHz,
    bool? showActionHint,
    double? minConfidence,
    bool? hapticsEnabled,
    bool? feedbackSoundEnabled,
  }) {
    return TunerSettings(
      a4Hz: a4Hz ?? this.a4Hz,
      toleranceCents: toleranceCents ?? this.toleranceCents,
      notation: notation ?? this.notation,
      showHz: showHz ?? this.showHz,
      showActionHint: showActionHint ?? this.showActionHint,
      minConfidence: minConfidence ?? this.minConfidence,
      hapticsEnabled: hapticsEnabled ?? this.hapticsEnabled,
      feedbackSoundEnabled: feedbackSoundEnabled ?? this.feedbackSoundEnabled,
    );
  }
}
