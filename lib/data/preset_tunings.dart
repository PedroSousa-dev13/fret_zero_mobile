import '../models/tuning.dart';

/// Factory presets. MIDI reference: C4 = 60, A4 = 69.
///
/// Guitar standard ranges from E2 (40) to E4 (64); extended-range presets
/// reach down to C#1 (25, ~34.7 Hz) on 9-string instruments.
abstract final class PresetTunings {
  static const standardEId = 'standard-e';

  static const List<Tuning> all = <Tuning>[
    // --- 6 strings -------------------------------------------------------
    Tuning(
      id: standardEId,
      name: 'Standard E',
      stringMidis: [40, 45, 50, 55, 59, 64], // E2 A2 D3 G3 B3 E4
      isFavorite: true,
    ),
    Tuning(
      id: 'drop-d',
      name: 'Drop D',
      stringMidis: [38, 45, 50, 55, 59, 64], // D2 A2 D3 G3 B3 E4
    ),
    Tuning(
      id: 'eb-standard',
      name: 'Eb Standard',
      stringMidis: [39, 44, 49, 54, 58, 63], // Eb2 Ab2 Db3 Gb3 Bb3 Eb4
    ),
    Tuning(
      id: 'd-standard',
      name: 'D Standard',
      stringMidis: [38, 43, 48, 53, 57, 62], // D2 G2 C3 F3 A3 D4
    ),
    Tuning(
      id: 'drop-c',
      name: 'Drop C',
      stringMidis: [36, 43, 48, 53, 57, 62], // C2 G2 C3 F3 A3 D4
    ),
    Tuning(
      id: 'dadgad',
      name: 'DADGAD',
      stringMidis: [38, 45, 50, 55, 57, 62], // D2 A2 D3 G3 A3 D4
    ),
    Tuning(
      id: 'open-g',
      name: 'Open G',
      stringMidis: [38, 43, 50, 55, 59, 62], // D2 G2 D3 G3 B3 D4
    ),
    // --- 7 strings -------------------------------------------------------
    Tuning(
      id: 'standard-b-7',
      name: 'Standard B (7)',
      stringMidis: [35, 40, 45, 50, 55, 59, 64], // B1 E2 A2 D3 G3 B3 E4
    ),
    Tuning(
      id: 'drop-a-7',
      name: 'Drop A (7)',
      stringMidis: [33, 40, 45, 50, 55, 59, 64], // A1 E2 A2 D3 G3 B3 E4
    ),
    // --- 8 strings -------------------------------------------------------
    Tuning(
      id: 'standard-fsharp-8',
      name: 'Standard F# (8)',
      stringMidis: [30, 35, 40, 45, 50, 55, 59, 64], // F#1 B1 E2...E4
    ),
    Tuning(
      id: 'drop-e-8',
      name: 'Drop E (8)',
      stringMidis: [28, 35, 40, 45, 50, 55, 59, 64], // E1 B1 E2...E4
    ),
    // --- 9 strings -------------------------------------------------------
    Tuning(
      id: 'standard-csharp-9',
      name: 'Standard C# (9)',
      stringMidis: [25, 30, 35, 40, 45, 50, 55, 59, 64], // C#1 F#1 B1...E4
    ),
    // --- Bass ------------------------------------------------------------
    Tuning(
      id: 'bass-4',
      name: 'Baixo Standard (4)',
      stringMidis: [28, 33, 38, 43], // E1 A1 D2 G2
      isBass: true,
    ),
    Tuning(
      id: 'bass-5',
      name: 'Baixo Standard (5)',
      stringMidis: [23, 28, 33, 38, 43], // B0 E1 A1 D2 G2
      isBass: true,
    ),
  ];
}
