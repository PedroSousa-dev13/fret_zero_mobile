import 'music_theory.dart';

/// A named set of strings, ordered from lowest to highest.
class Tuning {
  const Tuning({
    required this.id,
    required this.name,
    required this.stringMidis,
    this.isFavorite = false,
    this.isCustom = false,
    this.isBass = false,
  });

  final String id;
  final String name;

  /// MIDI note per string, lowest first (e.g. standard guitar E2..E4).
  final List<int> stringMidis;

  final bool isFavorite;
  final bool isCustom;
  final bool isBass;

  int get stringCount => stringMidis.length;

  String get categoryLabel => isBass ? 'Baixo' : '$stringCount cordas';

  Tuning copyWith({bool? isFavorite}) {
    return Tuning(
      id: id,
      name: name,
      stringMidis: stringMidis,
      isFavorite: isFavorite ?? this.isFavorite,
      isCustom: isCustom,
      isBass: isBass,
    );
  }

  /// Human-readable string sequence, e.g. `E2  A2  D3  G3  B3  E4`.
  String describe(Notation notation) {
    return stringMidis
        .map((midi) => MusicTheory.nameForMidi(midi, notation))
        .join('  ');
  }
}
