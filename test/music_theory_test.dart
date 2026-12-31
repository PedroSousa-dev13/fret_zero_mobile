import 'dart:math' as math;

import 'package:afinador/data/preset_tunings.dart';
import 'package:afinador/models/music_theory.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('frequencies', () {
    test('A4 reference is honoured', () {
      expect(MusicTheory.frequencyForMidi(69, 440), 440);
      expect(MusicTheory.frequencyForMidi(69, 442), 442);
    });

    test('guitar anchor notes', () {
      expect(MusicTheory.frequencyForMidi(40, 440), closeTo(82.41, 0.01)); // E2
      expect(MusicTheory.frequencyForMidi(64, 440), closeTo(329.63, 0.01)); // E4
    });

    test('extended-range low strings', () {
      expect(MusicTheory.frequencyForMidi(30, 440), closeTo(46.25, 0.01)); // F#1
      expect(MusicTheory.frequencyForMidi(25, 440), closeTo(34.65, 0.01)); // C#1
      expect(MusicTheory.frequencyForMidi(23, 440), closeTo(30.87, 0.01)); // B0
    });
  });

  group('cents', () {
    test('octave is 1200 cents, semitone is 100', () {
      final a2 = MusicTheory.frequencyForMidi(45, 440);
      expect(MusicTheory.centsBetween(a2 * 2, a2), closeTo(1200, 0.001));
      final a2Sharp = a2 * math.pow(2, 100 / 1200).toDouble();
      expect(MusicTheory.centsBetween(a2Sharp, a2), closeTo(100, 0.001));
    });

    test('signed deviation around a target', () {
      final e2 = MusicTheory.frequencyForMidi(40, 440);
      final flat = e2 * math.pow(2, -25 / 1200).toDouble();
      expect(MusicTheory.centsBetween(flat, e2), closeTo(-25, 0.001));
    });
  });

  group('names', () {
    test('letter notation with octave', () {
      expect(MusicTheory.nameForMidi(40, Notation.letter), 'E2');
      expect(MusicTheory.nameForMidi(25, Notation.letter), 'C#1');
      expect(MusicTheory.nameForMidi(69, Notation.letter), 'A4');
    });

    test('solfege notation', () {
      expect(MusicTheory.nameForMidi(50, Notation.solfege), 'Ré3');
      expect(MusicTheory.nameForMidi(45, Notation.solfege), 'Lá2');
    });

    test('nearest midi', () {
      expect(MusicTheory.nearestMidi(440, 440), 69);
      expect(MusicTheory.nearestMidi(82.41, 440), 40);
    });
  });

  group('presets', () {
    test('standard E is E2..E4', () {
      final standard = PresetTunings.all.firstWhere(
        (t) => t.id == PresetTunings.standardEId,
      );
      expect(standard.stringMidis, [40, 45, 50, 55, 59, 64]);
    });

    test('covers 6, 7, 8 and 9 strings plus bass', () {
      bool hasCount(int count) =>
          PresetTunings.all.any((t) => !t.isBass && t.stringCount == count);
      expect(hasCount(6), isTrue);
      expect(hasCount(7), isTrue);
      expect(hasCount(8), isTrue);
      expect(hasCount(9), isTrue);
      expect(PresetTunings.all.any((t) => t.isBass), isTrue);
    });
  });
}
