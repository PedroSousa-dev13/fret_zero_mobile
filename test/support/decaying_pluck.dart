import 'dart:math' as math;
import 'dart:typed_data';

import 'package:afinador/models/music_theory.dart';

/// 48 kHz decaying pluck with a constant uniform white-noise floor.
///
/// 16 stretched harmonics (inharmonicity 5e-5) with a thin fundamental and
/// upper partials that die faster than the fundamental, scaled to
/// [onsetRms] full-band at t = 0. [seconds] of audio are returned, clamping
/// the tone to ±1 after adding noise of ±[noise] peak.
///
/// [fundAmp] scales the fundamental against the upper partials (a weak
/// fundamental models what a phone microphone hears on a low string).
/// [startCents], [endCents], [glideStartSeconds] and [glideSeconds] bend the
/// pitch linearly in cents from [frequencyHz] between the start and the end
/// of the glide (phase is accumulated so the bend does not click); with
/// [glideSeconds] = 0 the pluck stays at [endCents].
Float32List decayingPluck48({
  required double frequencyHz,
  required double seconds,
  double onsetRms = 0.09,
  double decaySeconds = 1.8,
  double noise = 0.02,
  int seed = 1,
  double fundAmp = 0.7,
  double startCents = 0,
  double endCents = 0,
  double glideStartSeconds = 0,
  double glideSeconds = 0,
}) {
  final length = (48000 * seconds).round();
  final partials = <double>[];
  final amplitudes = <double>[];
  for (var h = 1; h <= 16; h++) {
    final partial = frequencyHz * h * math.sqrt(1 + 5e-5 * h * h);
    if (partial >= 24000) continue;
    partials.add(partial);
    amplitudes.add((h == 1 ? fundAmp : 1.0) / math.pow(h, 1.1).toDouble());
  }
  final random = math.Random(seed);
  final phases = List<double>.generate(
    partials.length,
    (_) => random.nextDouble() * 2 * math.pi,
  );

  double centsAt(double t) {
    if (glideSeconds <= 0 || startCents == endCents) return endCents;
    final p = ((t - glideStartSeconds) / glideSeconds).clamp(0.0, 1.0);
    return startCents + (endCents - startCents) * p;
  }

  double multAt(double t) => math.pow(2, centsAt(t) / 1200).toDouble();

  var squareSum = 0.0;
  const probeSamples = 2400;
  for (var i = 0; i < probeSamples; i++) {
    final t = i / 48000;
    final mult = multAt(t);
    var value = 0.0;
    for (var k = 0; k < partials.length; k++) {
      value +=
          amplitudes[k] *
          math.sin(2 * math.pi * partials[k] * mult * t + phases[k]);
    }
    squareSum += value * value;
  }
  final scale = onsetRms / math.sqrt(squareSum / probeSamples);

  final out = Float32List(length);
  final phaseAcc = List<double>.generate(partials.length, (_) => 0.0);
  for (var i = 0; i < length; i++) {
    final t = i / 48000;
    final mult = multAt(t);
    var value = 0.0;
    for (var k = 0; k < partials.length; k++) {
      final harmonic = k + 1;
      final tau = decaySeconds / (1 + 0.35 * (harmonic - 1));
      phaseAcc[k] += 2 * math.pi * partials[k] * mult / 48000;
      value +=
          amplitudes[k] *
          math.exp(-t / tau) *
          math.sin(phaseAcc[k] + phases[k]);
    }
    out[i] = value * scale + (random.nextDouble() * 2 - 1) * noise;
  }
  return out;
}

/// Little-endian signed 16-bit PCM bytes for [samples] in [-1, 1].
Uint8List pcm16Bytes(Float32List samples) {
  final data = ByteData(samples.length * 2);
  for (var i = 0; i < samples.length; i++) {
    data.setInt16(
      i * 2,
      (samples[i].clamp(-1.0, 1.0) * 32767).round(),
      Endian.little,
    );
  }
  return data.buffer.asUint8List();
}

/// One synthetic decaying pluck used by the tail-stability regressions.
///
/// Renders through [decayingPluck48] and knows its own true pitch over time,
/// so tests can measure the tuner's error against the played note instead of
/// against a fixed offset.
class DecayingPluckSpec {
  const DecayingPluckSpec({
    required this.midi,
    this.seconds = 7,
    this.startCents = 0,
    this.endCents = 0,
    this.glideStartSeconds = 0,
    this.glideSeconds = 0,
    this.onsetRms = 0.09,
    this.decaySeconds = 1.8,
    this.noise = 0.02,
    this.seed = 1,
    this.fundAmp = 0.7,
    this.singleString = false,
  });

  final int midi;
  final double seconds;
  final double startCents;
  final double endCents;
  final double glideStartSeconds;
  final double glideSeconds;
  final double onsetRms;
  final double decaySeconds;
  final double noise;
  final int seed;
  final double fundAmp;

  /// True when the string has no slot in standard E (Auto mode) and the test
  /// must pin it through a one-string custom tuning.
  final bool singleString;

  double get frequencyHz => MusicTheory.frequencyForMidi(midi, 440);

  /// True deviation from [midi] in cents at [timeSeconds] after the pluck.
  double centsAt(double timeSeconds) {
    if (glideSeconds <= 0) return endCents;
    final p = ((timeSeconds - glideStartSeconds) / glideSeconds).clamp(
      0.0,
      1.0,
    );
    return startCents + (endCents - startCents) * p;
  }

  /// Time at which the pitch bend finishes, or 0 when there is no glide.
  double get glideEndSeconds =>
      glideSeconds <= 0 ? 0 : glideStartSeconds + glideSeconds;

  Float32List render() => decayingPluck48(
    frequencyHz: frequencyHz,
    seconds: seconds,
    onsetRms: onsetRms,
    decaySeconds: decaySeconds,
    noise: noise,
    seed: seed,
    fundAmp: fundAmp,
    startCents: startCents,
    endCents: endCents,
    glideStartSeconds: glideStartSeconds,
    glideSeconds: glideSeconds,
  );
}
