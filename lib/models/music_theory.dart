import 'dart:math' as math;

/// How note names are spelled in the UI.
enum Notation { letter, solfege }

/// Pure music-theory helpers: MIDI numbers, frequencies and cents.
///
/// MIDI 69 = A4. Frequency follows the equal-temperament formula anchored
/// at a configurable A4 reference (default 440 Hz).
abstract final class MusicTheory {
  static const letterNames = <String>[
    'C', 'C#', 'D', 'D#', 'E', 'F', 'F#', 'G', 'G#', 'A', 'A#', 'B',
  ];

  static const solfegeNames = <String>[
    'Dó', 'Dó#', 'Ré', 'Ré#', 'Mi', 'Fá', 'Fá#', 'Sol', 'Sol#', 'Lá',
    'Lá#', 'Si',
  ];

  static double frequencyForMidi(int midi, double a4Hz) {
    return a4Hz * math.pow(2, (midi - 69) / 12).toDouble();
  }

  /// Nearest equal-tempered note (as MIDI) for a given frequency.
  static int nearestMidi(double frequencyHz, double a4Hz) {
    if (frequencyHz <= 0) return 69;
    final semitonesFromA4 = 12 * (math.log(frequencyHz / a4Hz) / math.ln2);
    return 69 + semitonesFromA4.round();
  }

  /// Signed distance in cents (1/100 semitone) from [frequencyHz] to
  /// [targetHz]. Negative = flat (too low), positive = sharp (too high).
  static double centsBetween(double frequencyHz, double targetHz) {
    if (frequencyHz <= 0 || targetHz <= 0) return 0;
    return 1200 * (math.log(frequencyHz / targetHz) / math.ln2);
  }

  static String pitchClassName(int pitchClass, Notation notation) {
    final pc = ((pitchClass % 12) + 12) % 12;
    return notation == Notation.letter ? letterNames[pc] : solfegeNames[pc];
  }

  /// Full note name with octave, e.g. `E2`, `Ré3` (MIDI 40 -> `E2`).
  static String nameForMidi(int midi, Notation notation) {
    final pitchClass = ((midi % 12) + 12) % 12;
    final octave = (midi / 12).floor() - 1;
    return '${pitchClassName(pitchClass, notation)}$octave';
  }
}
