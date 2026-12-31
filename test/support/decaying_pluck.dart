import 'dart:math' as math;
import 'dart:typed_data';

/// 48 kHz decaying pluck with a constant uniform white-noise floor.
///
/// 16 stretched harmonics (inharmonicity 5e-5) with a thin fundamental and
/// upper partials that die faster than the fundamental, scaled to
/// [onsetRms] full-band at t = 0. [seconds] of audio are returned, clamping
/// the tone to ±1 after adding noise of ±[noise] peak.
Float32List decayingPluck48({
  required double frequencyHz,
  required double seconds,
  double onsetRms = 0.09,
  double decaySeconds = 1.8,
  double noise = 0.02,
  int seed = 1,
}) {
  final length = (48000 * seconds).round();
  final partials = <double>[];
  final amplitudes = <double>[];
  for (var h = 1; h <= 16; h++) {
    final partial = frequencyHz * h * math.sqrt(1 + 5e-5 * h * h);
    if (partial >= 24000) continue;
    partials.add(partial);
    amplitudes.add((h == 1 ? 0.7 : 1.0) / math.pow(h, 1.1).toDouble());
  }
  final random = math.Random(seed);
  final phases = List<double>.generate(
    partials.length,
    (_) => random.nextDouble() * 2 * math.pi,
  );

  var squareSum = 0.0;
  const probeSamples = 2400;
  for (var i = 0; i < probeSamples; i++) {
    final t = i / 48000;
    var value = 0.0;
    for (var k = 0; k < partials.length; k++) {
      value +=
          amplitudes[k] * math.sin(2 * math.pi * partials[k] * t + phases[k]);
    }
    squareSum += value * value;
  }
  final scale = onsetRms / math.sqrt(squareSum / probeSamples);

  final out = Float32List(length);
  for (var i = 0; i < length; i++) {
    final t = i / 48000;
    var value = 0.0;
    for (var k = 0; k < partials.length; k++) {
      final harmonic = k + 1;
      final tau = decaySeconds / (1 + 0.35 * (harmonic - 1));
      value +=
          amplitudes[k] *
          math.exp(-t / tau) *
          math.sin(2 * math.pi * partials[k] * t + phases[k]);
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
