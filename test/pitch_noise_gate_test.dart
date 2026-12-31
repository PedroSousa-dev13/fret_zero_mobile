import 'dart:math' as math;
import 'dart:typed_data';

import 'package:afinador/models/music_theory.dart';
import 'package:afinador/models/pitch_reading.dart';
import 'package:afinador/services/pitch_noise_gate.dart';
import 'package:flutter_test/flutter_test.dart';

import 'support/decaying_pluck.dart';
import 'support/gate_relay.dart';
import 'support/noise_sources.dart';

/// First 8 kHz analysis window of a short 48 kHz buffer.
Float32List _singleWindow(Float32List samples) => relayWindows(samples).first;

/// Feeds every window of [samples] through [gate] and returns the frames.
List<PitchFrame> _processAll(PitchNoiseGate gate, Float32List samples) => <
  PitchFrame
>[
  for (final window in relayWindows(samples))
    gate.process(window, timestamp: DateTime(2026)),
];

void main() {
  test('rejects broadband noise, mains hum and babble without acquiring', () {
    const n = noiseSampleRate * 3;
    final cases = <String, Float32List>{
      'white 0.01': whiteNoise(n, 0.01, 101),
      'white 0.05': whiteNoise(n, 0.05, 102),
      'pink 0.01': pinkNoise(n, 0.01, 103),
      'pink 0.05': pinkNoise(n, 0.05, 104),
      'brown 0.02': brownNoise(n, 0.02, 105),
      'brown 0.08': brownNoise(n, 0.08, 106),
      'hum 50 Hz 0.005': mainsHum(n, 0.005, 50),
      'hum 50 Hz 0.03': mainsHum(n, 0.03, 50),
      'hum 60 Hz 0.005': mainsHum(n, 0.005, 60),
      'hum 60 Hz 0.03': mainsHum(n, 0.03, 60),
      'modulated hum 50 Hz': mainsHum(n, 0.02, 50, modDepth: 0.3),
      'babble 0.008': babble(n, 0.008, 107),
      'babble 0.02': babble(n, 0.02, 108),
    };
    for (final entry in cases.entries) {
      final gate = PitchNoiseGate(sampleRate: relayAnalysisRate);
      for (final frame in _processAll(gate, entry.value)) {
        expect(frame.frequencyHz, isNull, reason: entry.key);
        expect(frame.confidence, 0, reason: entry.key);
      }
      final relayed = relayThroughGate(entry.value);
      expect(relayed.activeCount, 0, reason: entry.key);
      expect(relayed.transitions, 0, reason: entry.key);
      expect(relayed.chimes, 0, reason: entry.key);
      expect(relayed.strings, isEmpty, reason: entry.key);
    }
  });

  test('rejects handling thumps and clicks', () {
    const n = noiseSampleRate * 4;
    final thumps = Float32List(n);
    for (var k = 0; k < 6; k++) {
      final start = ((0.3 + k * 0.7) * noiseSampleRate).round();
      final random = math.Random(100 + k);
      for (var i = 0; i < (0.12 * noiseSampleRate).round() && start + i < n; i++) {
        final t = i / noiseSampleRate;
        final env = math.exp(-t / 0.025);
        thumps[start + i] +=
            env *
            (math.sin(2 * math.pi * 85 * t) * 0.25 +
                (random.nextDouble() * 2 - 1) * 0.2);
      }
    }
    final gate = PitchNoiseGate(sampleRate: relayAnalysisRate);
    for (final frame in _processAll(gate, thumps)) {
      expect(frame.frequencyHz, isNull);
      expect(frame.confidence, 0);
    }
    final relayed = relayThroughGate(thumps);
    expect(relayed.activeCount, 0);
    expect(relayed.chimes, 0);
  });

  test('acquires a warm sustained tone after one confirming frame', () {
    const n = noiseSampleRate * 2;
    for (final (label, hz) in <(String, double)>[
      ('E2', 82.41),
      ('A2', 110.0),
    ]) {
      final windows = relayWindows(steadyTone(n, 0.05, hz));
      final gate = PitchNoiseGate(sampleRate: relayAnalysisRate);
      final first = gate.process(windows[0], timestamp: DateTime(2026));
      expect(
        first.frequencyHz,
        isNull,
        reason: '$label: first frame must wait for confirmation',
      );
      expect(gate.anchorHz, isNull, reason: label);
      final second = gate.process(windows[1], timestamp: DateTime(2026));
      expect(second.frequencyHz, isNotNull, reason: '$label second frame');
      expect(second.confidence, greaterThanOrEqualTo(0.95), reason: label);
      expect(
        MusicTheory.centsBetween(second.frequencyHz!, hz).abs(),
        lessThan(2.0),
        reason: label,
      );
      expect(gate.anchorHz, closeTo(hz, 1.0), reason: label);
      final third = gate.process(windows[2], timestamp: DateTime(2026));
      expect(third.confidence, greaterThanOrEqualTo(0.95), reason: label);
    }
  });

  test('acquires a clean decaying pluck after two clean frames', () {
    final spec = DecayingPluckSpec(midi: 40, seconds: 2, seed: 2);
    final windows = relayWindows(spec.render());
    final gate = PitchNoiseGate(sampleRate: relayAnalysisRate);
    final first = gate.process(windows[0], timestamp: DateTime(2026));
    expect(first.frequencyHz, isNull);
    expect(gate.anchorHz, isNull);
    final second = gate.process(windows[1], timestamp: DateTime(2026));
    expect(second.frequencyHz, isNotNull);
    expect(second.confidence, greaterThanOrEqualTo(0.9));
    expect(gate.anchorHz, isNotNull);
  });

  test('low strings next to the mains grid acquire and hold against hum', () {
    const n = noiseSampleRate * 4;
    // B1 (61.7 Hz) sits 51 c from 60 Hz, so its harmonic bins overlap the hum
    // grid; a clean plucked B1 must still acquire after two frames.
    final b1 = decayingPluck48(
      frequencyHz: MusicTheory.frequencyForMidi(35, 440),
      seconds: 4,
      onsetRms: 0.07,
      decaySeconds: 2,
      noise: 0.02,
      seed: 2,
      fundAmp: 0.4,
    );
    final b1Result = relayThroughGate(b1, expectedMidi: 35, singleString: true);
    expect(b1Result.activeCount, greaterThan(80));
    expect(b1Result.strings, <int>{0});
    expect(b1Result.chimes, 1);
    expect(b1Result.maxErrorCents, lessThan(10));

    // F#1 (46.2 Hz) with hum on top: YIN's raw period walks from 46.3 Hz up
    // past 47.5 Hz as the pluck decays; the gate must hold the clean anchor
    // instead of following the hum pull toward 50 Hz.
    final fSharp1 = decayingPluck48(
      frequencyHz: MusicTheory.frequencyForMidi(30, 440),
      seconds: 4,
      onsetRms: 0.07,
      decaySeconds: 2,
      noise: 0.02,
      seed: 2,
      fundAmp: 0.4,
    );
    final pulled = relayThroughGate(
      mixSignals(fSharp1, mainsHum(n, 0.004, 50)),
      expectedMidi: 30,
      singleString: true,
    );
    expect(pulled.activeCount, greaterThan(80));
    expect(pulled.strings, <int>{0});
    expect(pulled.chimes, 1);
    expect(pulled.maxErrorCents, lessThan(10));
    expect(pulled.maxStepCents, lessThan(8));
  });

  test('switching strings waits for three agreeing clean frames', () {
    const sr = noiseSampleRate;
    final lockWindows = relayWindows(steadyTone(sr * 2, 0.05, 110.0));
    final gate = PitchNoiseGate(sampleRate: relayAnalysisRate);
    for (var i = 0; i < 8; i++) {
      gate.process(lockWindows[i], timestamp: DateTime(2026));
    }
    expect(gate.anchorHz, closeTo(110, 0.1));

    final otherWindows = relayWindows(steadyTone(sr, 0.05, 196.0));
    for (var i = 0; i < 2; i++) {
      final held = gate.process(otherWindows[i], timestamp: DateTime(2026));
      expect(held.frequencyHz, closeTo(110, 0.1), reason: 'held frame $i');
      expect(held.confidence, PitchNoiseGate.holdConfidence);
      expect(gate.anchorHz, closeTo(110, 0.1), reason: 'anchor frame $i');
    }
    final switched = gate.process(
      otherWindows[2],
      timestamp: DateTime(2026),
    );
    expect(switched.frequencyHz, closeTo(196, 1.0));
    expect(switched.confidence, greaterThanOrEqualTo(0.95));
    expect(gate.anchorHz, closeTo(196, 1.0));
  });

  test('hum-mixed frames far from the anchor are capped and keep the anchor', () {
    const sr = noiseSampleRate;
    final lockWindows = relayWindows(steadyTone(sr * 2, 0.05, 110.0));
    PitchNoiseGate lockedGate() {
      final gate = PitchNoiseGate(sampleRate: relayAnalysisRate);
      for (var i = 0; i < 8; i++) {
        gate.process(lockWindows[i], timestamp: DateTime(2026));
      }
      expect(gate.anchorHz, closeTo(110, 0.1));
      return gate;
    }

    const start = sr ~/ 4;
    const length = 1024 * 6;
    Float32List slice(Float32List buffer) =>
        buffer.sublist(start, start + length);
    final tone = steadyTone(sr, 0.05, 112.2);

    // A pure frame 34 c from the anchor moves the anchor with full confidence.
    final cleanGate = lockedGate();
    final clean = cleanGate.process(
      _singleWindow(slice(tone)),
      timestamp: DateTime(2026),
    );
    expect(clean.confidence, greaterThanOrEqualTo(0.95));
    // The gate forwards the detector frequency unchanged (the detector itself
    // sits ~1.5 c high at this window).
    expect(
      MusicTheory.centsBetween(clean.frequencyHz!, 112.2).abs(),
      lessThan(2.5),
    );
    expect(cleanGate.anchorHz, closeTo(112.2, 0.5));

    // Strong hum on the same note pulls the raw period; trust is capped and
    // the reference anchor stays where the pure frames left it.
    final humGate = lockedGate();
    final mixed = mixSignals(slice(tone), slice(mainsHum(sr, 0.02, 50)));
    final capped = humGate.process(
      _singleWindow(mixed),
      timestamp: DateTime(2026),
    );
    expect(capped.frequencyHz, isNotNull);
    expect(capped.confidence, lessThanOrEqualTo(PitchNoiseGate.holdConfidence));
    expect(humGate.anchorHz, closeTo(110, 0.1));
  });

  test('hold is bounded, and a quiet gap forgets the anchor', () {
    const sr = noiseSampleRate;
    final lockWindows = relayWindows(steadyTone(sr * 2, 0.05, 110.0));
    final humWindows = relayWindows(mainsHum(sr * 4, 0.02, 50));
    final gate = PitchNoiseGate(sampleRate: relayAnalysisRate);
    for (var i = 0; i < 8; i++) {
      gate.process(lockWindows[i], timestamp: DateTime(2026));
    }
    for (var i = 0; i < PitchNoiseGate.maxHoldFrames; i++) {
      final frame = gate.process(humWindows[i], timestamp: DateTime(2026));
      expect(frame.frequencyHz, closeTo(110, 0.1), reason: 'hold frame $i');
      expect(frame.confidence, PitchNoiseGate.holdConfidence);
    }
    final exhausted = gate.process(
      humWindows[PitchNoiseGate.maxHoldFrames],
      timestamp: DateTime(2026),
    );
    expect(exhausted.frequencyHz, isNull);
    expect(exhausted.confidence, 0);
    expect(gate.anchorHz, isNotNull, reason: 'hum must not clear the anchor');

    // A true quiet window (no usable detection) clears the exhausted anchor.
    final quiet = gate.process(Float32List(1024), timestamp: DateTime(2026));
    expect(quiet.frequencyHz, isNull);
    expect(gate.anchorHz, isNull);
  });

  test('quiet windows cut a fresh hold after maxSilenceHoldFrames', () {
    const sr = noiseSampleRate;
    final lockWindows = relayWindows(steadyTone(sr * 2, 0.05, 110.0));
    final gate = PitchNoiseGate(sampleRate: relayAnalysisRate);
    for (var i = 0; i < 8; i++) {
      gate.process(lockWindows[i], timestamp: DateTime(2026));
    }
    for (var i = 0; i < PitchNoiseGate.maxSilenceHoldFrames; i++) {
      final frame = gate.process(Float32List(1024), timestamp: DateTime(2026));
      expect(frame.frequencyHz, closeTo(110, 0.1), reason: 'hold frame $i');
      expect(frame.confidence, PitchNoiseGate.holdConfidence);
    }
    final silent = gate.process(Float32List(1024), timestamp: DateTime(2026));
    expect(silent.frequencyHz, isNull);
    expect(silent.confidence, 0);
    expect(gate.anchorHz, isNull);
  });

  test('reset forgets the anchor and allows a fresh acquisition', () {
    const sr = noiseSampleRate;
    final toneWindows = relayWindows(steadyTone(sr * 2, 0.05, 110.0));
    final humWindows = relayWindows(mainsHum(sr, 0.02, 50));
    final gate = PitchNoiseGate(sampleRate: relayAnalysisRate);
    gate.process(toneWindows[0], timestamp: DateTime(2026));
    final acquired = gate.process(toneWindows[1], timestamp: DateTime(2026));
    expect(acquired.frequencyHz, isNotNull);
    expect(gate.anchorHz, closeTo(110, 1.0));

    gate.reset();
    expect(gate.anchorHz, isNull);
    final hum = gate.process(humWindows[3], timestamp: DateTime(2026));
    expect(hum.frequencyHz, isNull);
    expect(hum.confidence, 0);

    final fresh = PitchNoiseGate(sampleRate: relayAnalysisRate);
    fresh.process(toneWindows[0], timestamp: DateTime(2026));
    final reacquired = fresh.process(toneWindows[1], timestamp: DateTime(2026));
    expect(reacquired.frequencyHz, isNotNull);
    expect(reacquired.confidence, greaterThanOrEqualTo(0.95));
  });
}
