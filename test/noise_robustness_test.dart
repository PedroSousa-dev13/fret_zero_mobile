import 'dart:typed_data';

import 'package:afinador/models/music_theory.dart';
import 'package:flutter_test/flutter_test.dart';

import 'support/decaying_pluck.dart';
import 'support/gate_relay.dart';
import 'support/noise_sources.dart';

const List<int> _guitarMidis = <int>[40, 45, 50, 55, 59, 64];
const Map<int, String> _stringLabels = <int, String>{
  40: 'E2',
  45: 'A2',
  50: 'D3',
  55: 'G3',
  59: 'B3',
  64: 'E4',
};

Float32List _pluck48(
  int midi, {
  double seconds = 5,
  double onsetRms = 0.07,
  double decaySeconds = 2,
  double noise = 0.02,
  double fundAmp = 0.35,
}) => decayingPluck48(
  frequencyHz: MusicTheory.frequencyForMidi(midi, 440),
  seconds: seconds,
  onsetRms: onsetRms,
  decaySeconds: decaySeconds,
  noise: noise,
  seed: 2,
  fundAmp: midi <= 28 ? 0.4 : fundAmp,
);

void main() {
  test('plucks over white, pink, hum and babble noise stay on pitch', () {
    const n = noiseSampleRate * 5;
    final backgrounds = <String, Float32List>{
      'white 0.01': whiteNoise(n, 0.01, 21),
      'pink 0.007': pinkNoise(n, 0.007, 22),
      'hum 50 Hz 0.004': mainsHum(n, 0.004, 50),
      'hum 60 Hz 0.004': mainsHum(n, 0.004, 60),
      'babble 0.008': babble(n, 0.008, 23),
    };
    for (final midi in _guitarMidis) {
      final pluck = _pluck48(midi);
      final expectedString = standardStringIndex[midi]!;
      for (final entry in backgrounds.entries) {
        final label = '${_stringLabels[midi]} + ${entry.key}';
        final result = relayThroughGate(
          mixSignals(pluck, entry.value),
          expectedMidi: midi,
        );
        expect(result.activeCount, greaterThanOrEqualTo(130), reason: label);
        expect(result.strings, <int>{expectedString}, reason: label);
        expect(result.wrongFrames, 0, reason: label);
        expect(result.chimes, 1, reason: label);
        expect(result.maxErrorCents, lessThan(12), reason: label);
        expect(result.maxStepCents, lessThan(10), reason: label);
        expect(result.transitions, lessThanOrEqualTo(2), reason: label);
      }
    }
  });

  test('strong mains hum never pulls a pluck onto a subharmonic slip', () {
    const n = noiseSampleRate * 5;
    final cases = <(int, double, double)>[
      (40, 60, 0.03),
      (45, 50, 0.02),
      (45, 50, 0.03),
      (45, 60, 0.03),
      (50, 50, 0.03),
      (50, 60, 0.03),
      (55, 60, 0.03),
      (59, 50, 0.02),
      (59, 60, 0.03),
      (64, 50, 0.02),
      (64, 50, 0.03),
      (64, 60, 0.03),
    ];
    for (final (midi, humHz, humRms) in cases) {
      final label =
          '${_stringLabels[midi]} + hum ${humHz.round()} Hz $humRms';
      final result = relayThroughGate(
        mixSignals(_pluck48(midi), mainsHum(n, humRms, humHz)),
        expectedMidi: midi,
      );
      expect(result.wrongFrames, 0, reason: label);
      expect(
        result.strings.difference(<int>{standardStringIndex[midi]!}),
        isEmpty,
        reason: label,
      );
      expect(result.chimes, lessThanOrEqualTo(1), reason: label);
      expect(result.maxErrorCents, lessThan(12), reason: label);
      expect(result.maxStepCents, lessThan(10), reason: label);
    }
  });

  test('low preset strings stay readable over noise', () {
    const n = noiseSampleRate * 4;
    final backgrounds = <String, Float32List>{
      'white 0.01': whiteNoise(n, 0.01, 71),
      'pink 0.007': pinkNoise(n, 0.007, 72),
      'hum 50 Hz 0.004': mainsHum(n, 0.004, 50),
      'hum 60 Hz 0.004': mainsHum(n, 0.004, 60),
    };
    for (final midi in <int>[25, 28, 30, 35]) {
      final pluck = _pluck48(midi, seconds: 4);
      for (final entry in backgrounds.entries) {
        final label = 'MIDI $midi + ${entry.key}';
        final result = relayThroughGate(
          mixSignals(pluck, entry.value),
          expectedMidi: midi,
          singleString: true,
        );
        expect(result.activeCount, greaterThan(80), reason: label);
        expect(result.strings, <int>{0}, reason: label);
        expect(result.wrongFrames, 0, reason: label);
        expect(result.chimes, 1, reason: label);
        expect(result.maxErrorCents, lessThan(15), reason: label);
        expect(result.maxStepCents, lessThan(10), reason: label);
      }
    }
  });

  test('soft and weak-fundamental plucks stay detectable over noise', () {
    const n = noiseSampleRate * 4;
    final backgrounds = <String, Float32List>{
      'white 0.01': whiteNoise(n, 0.01, 31),
      'white 0.02': whiteNoise(n, 0.02, 32),
      'pink 0.01': pinkNoise(n, 0.01, 33),
      'hum 50 Hz 0.004': mainsHum(n, 0.004, 50),
    };
    final cases =
        <(String, int, double, double, double, String)>[
          // label, midi, onsetRms, decaySeconds, fundAmp, background
          ('E2 0.03 pink', 40, 0.03, 1.2, 0.7, 'pink 0.01'),
          ('E2 0.02 white 0.02', 40, 0.02, 1.2, 0.7, 'white 0.02'),
          ('E2 0.02 hum', 40, 0.02, 1.2, 0.7, 'hum 50 Hz 0.004'),
          ('A2 0.02 white 0.02', 45, 0.02, 1.5, 0.7, 'white 0.02'),
          ('A2 0.02 hum', 45, 0.02, 1.5, 0.7, 'hum 50 Hz 0.004'),
          ('A2 0.03 pink', 45, 0.03, 1.5, 0.7, 'pink 0.01'),
          ('A2 0.03 finger white', 45, 0.03, 1.5, 0.25, 'white 0.01'),
          ('E4 0.02 white 0.02', 64, 0.02, 1.5, 0.7, 'white 0.02'),
          ('E4 0.03 pink', 64, 0.03, 1.5, 0.7, 'pink 0.01'),
          ('E4 0.02 hum', 64, 0.02, 1.5, 0.7, 'hum 50 Hz 0.004'),
        ];
    for (final (label, midi, onset, decay, fund, bg) in cases) {
      final pluck = decayingPluck48(
        frequencyHz: MusicTheory.frequencyForMidi(midi, 440),
        seconds: 4,
        onsetRms: onset,
        decaySeconds: decay,
        noise: 0.02,
        seed: 2,
        fundAmp: fund,
      );
      final result = relayThroughGate(
        mixSignals(pluck, backgrounds[bg]!),
        expectedMidi: midi,
      );
      expect(result.activeCount, greaterThanOrEqualTo(70), reason: label);
      expect(result.strings, <int>{standardStringIndex[midi]!}, reason: label);
      expect(result.wrongFrames, 0, reason: label);
      expect(result.chimes, 1, reason: label);
      expect(result.maxErrorCents, lessThan(12), reason: label);
      expect(result.maxStepCents, lessThan(10), reason: label);
    }
  });

  test('noise before a pluck never acquires and does not delay the note', () {
    const n = noiseSampleRate * 5;
    final pluck = decayingPluck48(
      frequencyHz: MusicTheory.frequencyForMidi(45, 440),
      seconds: 3,
      onsetRms: 0.08,
      decaySeconds: 1.8,
      noise: 0.005,
      seed: 29,
    );
    Float32List latePluck(Float32List background) =>
        addFrom(background, pluck, 2 * noiseSampleRate);
    final cases = <(String, Float32List, bool)>[
      ('mains hum only', mainsHum(n, 0.01, 50), false),
      ('mains hum then A2', latePluck(mainsHum(n, 0.01, 50)), true),
      ('babble only', babble(n, 0.01, 131), false),
      ('babble then A2', latePluck(babble(n, 0.01, 131)), true),
      (
        'noise floor then A2',
        latePluck(whiteNoise(n, 0.005, 41)),
        true,
      ),
    ];
    for (final (label, samples, hasNote) in cases) {
      final result = relayThroughGate(samples, expectedMidi: 45);
      final before = result.frames.where((frame) => frame.time < 2.0);
      expect(
        before.any((frame) => frame.active),
        isFalse,
        reason: '$label: acquired noise before the pluck',
      );
      if (!hasNote) {
        expect(result.activeCount, 0, reason: label);
        expect(result.chimes, 0, reason: label);
        continue;
      }
      expect(result.activeCount, greaterThanOrEqualTo(70), reason: label);
      expect(result.strings, <int>{standardStringIndex[45]!}, reason: label);
      expect(result.wrongFrames, 0, reason: label);
      expect(result.chimes, 1, reason: label);
      expect(result.maxErrorCents, lessThan(12), reason: label);
      expect(result.maxStepCents, lessThan(10), reason: label);
      expect(result.firstActiveTime, isNotNull, reason: label);
      expect(result.firstActiveTime!, lessThan(2.5), reason: label);
    }
  });

  test('noise bursts during a held note do not drop or re-chime it', () {
    const n = noiseSampleRate * 5;
    final e2 = steadyTone(n, 0.01, MusicTheory.frequencyForMidi(40, 440));
    final burstStart = (1.5 * noiseSampleRate).round();
    final burstEnd = (3.0 * noiseSampleRate).round();
    Float32List windowed(Float32List noise) {
      final out = Float32List(n);
      for (var i = burstStart; i < burstEnd; i++) {
        out[i] = noise[i];
      }
      return out;
    }

    final cases = <(String, Float32List)>[
      ('mains hum burst', windowed(mainsHum(n, 0.006, 50))),
      ('white noise burst', windowed(whiteNoise(n, 0.03, 51))),
      ('babble burst', windowed(babble(n, 0.015, 131))),
    ];
    for (final (label, burst) in cases) {
      final result = relayThroughGate(mixSignals(e2, burst), expectedMidi: 40);
      expect(result.activeCount, greaterThanOrEqualTo(150), reason: label);
      expect(result.transitions, 1, reason: label);
      expect(result.strings, <int>{standardStringIndex[40]!}, reason: label);
      expect(result.wrongFrames, 0, reason: label);
      expect(result.chimes, 1, reason: label);
      expect(result.maxErrorCents, lessThan(10), reason: label);
      expect(result.maxStepCents, lessThan(8), reason: label);
    }
  });

  test('genuine string changes settle on the new string despite hum', () {
    const n = noiseSampleRate * 5;
    final switches = <(int, int, double, double, double)>[
      // from, to, start of the second pluck (s), hum rms, hum Hz
      (64, 40, 2.3, 0.0, 60),
      (64, 40, 2.3, 0.004, 60),
      (64, 45, 2.3, 0.004, 50),
      (55, 50, 2.3, 0.004, 50),
      (45, 50, 2.3, 0.004, 60),
      (50, 55, 2.3, 0.004, 50),
      (40, 64, 2.3, 0.004, 60),
      (64, 40, 1.2, 0.0, 60),
      (64, 40, 1.2, 0.004, 50),
      (64, 45, 1.2, 0.004, 60),
      (59, 40, 1.2, 0.004, 50),
    ];
    for (final (fromMidi, toMidi, gap, humRms, humHz) in switches) {
      final tone1 = _pluck48(fromMidi, seconds: 2.2);
      final tone2 = _pluck48(toMidi, seconds: 2.4);
      final mixed = Float32List(n);
      if (humRms > 0) {
        final hum = mainsHum(n, humRms, humHz);
        for (var i = 0; i < n; i++) {
          mixed[i] += hum[i];
        }
      }
      for (var i = 0; i < tone1.length; i++) {
        mixed[i] += tone1[i];
      }
      final offset = (gap * noiseSampleRate).round();
      for (var i = 0; i < tone2.length && offset + i < n; i++) {
        mixed[offset + i] += tone2[i];
      }
      final label =
          '${_stringLabels[fromMidi]} -> ${_stringLabels[toMidi]} '
          'gap $gap hum $humRms/${humHz.round()}';
      final result = relayThroughGate(mixed, expectedMidi: toMidi);
      final newIndex = standardStringIndex[toMidi]!;
      final firstNew = result.frames.where(
        (frame) =>
            frame.time >= gap &&
            frame.active &&
            frame.stringIndex == newIndex &&
            (frame.errorCents?.abs() ?? 999) < 20,
      );
      expect(firstNew, isNotEmpty, reason: '$label: never reached new string');
      expect(
        firstNew.first.time,
        lessThanOrEqualTo(gap + 0.7),
        reason: '$label: slow switch',
      );
      // Once the new pluck has had half a second to dominate, the old string
      // must be gone and the needle on the new pitch until that note ends.
      for (final frame in result.frames.where(
        (frame) => frame.time >= gap + 0.7 && frame.time <= gap + 2.2,
      )) {
        expect(
          frame.active,
          isTrue,
          reason: '$label: dropped reading at t=${frame.time}',
        );
        expect(
          frame.stringIndex,
          newIndex,
          reason: '$label: wrong string at t=${frame.time}',
        );
        expect(
          frame.errorCents!.abs(),
          lessThan(15),
          reason:
              '$label: pitch error ${frame.errorCents!.toStringAsFixed(1)} '
              'at t=${frame.time}',
        );
      }
      expect(result.chimes, 2, reason: '$label: one chime per note');
    }
  });
}
