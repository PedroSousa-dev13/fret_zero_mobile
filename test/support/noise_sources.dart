import 'dart:math' as math;
import 'dart:typed_data';

/// Sample rate of the synthetic 48 kHz buffers fed to [pcm16Bytes].
const int noiseSampleRate = 48000;

/// Uniform white noise scaled to full-band RMS [rms].
Float32List whiteNoise(int n, double rms, int seed) {
  final random = math.Random(seed);
  final out = Float32List(n);
  var sum = 0.0;
  for (var i = 0; i < n; i++) {
    final v = random.nextDouble() * 2 - 1;
    out[i] = v;
    sum += v * v;
  }
  final scale = rms / math.sqrt(sum / n);
  for (var i = 0; i < n; i++) {
    out[i] *= scale;
  }
  return out;
}

/// 1/f pink noise (Paul Kellet's filter bank) scaled to RMS [rms].
Float32List pinkNoise(int n, double rms, int seed) {
  final random = math.Random(seed);
  final out = Float32List(n);
  var b0 = 0.0;
  var b1 = 0.0;
  var b2 = 0.0;
  var b3 = 0.0;
  var b4 = 0.0;
  var b5 = 0.0;
  var b6 = 0.0;
  var sum = 0.0;
  for (var i = 0; i < n; i++) {
    final white = random.nextDouble() * 2 - 1;
    b0 = 0.99886 * b0 + white * 0.0555179;
    b1 = 0.99332 * b1 + white * 0.0750759;
    b2 = 0.96900 * b2 + white * 0.1538520;
    b3 = 0.86650 * b3 + white * 0.3104856;
    b4 = 0.55000 * b4 + white * 0.5329522;
    b5 = -0.7616 * b5 - white * 0.0168980;
    final v = b0 + b1 + b2 + b3 + b4 + b5 + b6 + white * 0.5362;
    b6 = white * 0.115926;
    out[i] = v;
    sum += v * v;
  }
  final scale = rms / math.sqrt(sum / n);
  for (var i = 0; i < n; i++) {
    out[i] *= scale;
  }
  return out;
}

/// Low-passed random walk (brown-ish rumble) scaled to RMS [rms].
Float32List brownNoise(int n, double rms, int seed) {
  final random = math.Random(seed);
  final out = Float32List(n);
  var v = 0.0;
  for (var i = 0; i < n; i++) {
    v = (v + (random.nextDouble() * 2 - 1) * 0.02) * 0.998;
    out[i] = v;
  }
  var sum = 0.0;
  for (final x in out) {
    sum += x * x;
  }
  final scale = rms / math.sqrt(sum / n);
  for (var i = 0; i < n; i++) {
    out[i] *= scale;
  }
  return out;
}

/// Mains hum at [baseHz] with harmonics 1..[harmonics] at 1/h amplitude,
/// optional slow amplitude modulation and phase offset, scaled to RMS [rms].
Float32List mainsHum(
  int n,
  double rms,
  double baseHz, {
  int harmonics = 6,
  double phase = 0,
  double modDepth = 0,
}) {
  final out = Float32List(n);
  var sum = 0.0;
  for (var i = 0; i < n; i++) {
    final t = i / noiseSampleRate;
    final mod = modDepth == 0
        ? 1.0
        : 1 + modDepth * math.sin(2 * math.pi * 0.7 * t);
    var v = 0.0;
    for (var h = 1; h <= harmonics; h++) {
      v += math.sin(2 * math.pi * baseHz * h * t + h * 0.4 + phase) / h;
    }
    out[i] = v * mod;
    sum += out[i] * out[i];
  }
  final scale = rms / math.sqrt(sum / n);
  for (var i = 0; i < n; i++) {
    out[i] *= scale;
  }
  return out;
}

/// Voiced speech-like babble: a formant-shaped harmonic series whose pitch
/// sweeps around 110 Hz, gated by a slow syllable envelope and mixed with a
/// little broadband noise, scaled to RMS [rms].
Float32List babble(int n, double rms, int seed) {
  final random = math.Random(seed);
  final out = Float32List(n);
  var phase = 0.0;
  var f0 = 110.0;
  for (var i = 0; i < n; i++) {
    final t = i / noiseSampleRate;
    f0 =
        110 +
        22 * math.sin(2 * math.pi * 1.3 * t) +
        12 * math.sin(2 * math.pi * 3.7 * t);
    phase += 2 * math.pi * f0 / noiseSampleRate;
    var v = 0.0;
    final f1 = 500 + 200 * math.sin(2 * math.pi * 2.1 * t);
    final f2 = 1500 + 500 * math.sin(2 * math.pi * 1.7 * t);
    for (var h = 1; h <= 30; h++) {
      final freq = f0 * h;
      final amp = 1.0 / h;
      final form =
          math.exp(-math.pow((freq - f1) / 120, 2)) +
          0.6 * math.exp(-math.pow((freq - f2) / 200, 2)) +
          0.15;
      v += amp * form * math.sin(h * phase + h * 0.3);
    }
    final env = 0.5 + 0.5 * math.sin(2 * math.pi * 1.7 * t);
    final gate = math.sin(2 * math.pi * 0.28 * t) > -0.35 ? 1.0 : 0.0;
    out[i] = v * env * gate + (random.nextDouble() * 2 - 1) * 0.02;
  }
  var sum = 0.0;
  for (var i = 0; i < n; i++) {
    sum += out[i] * out[i];
  }
  final scale = rms / math.sqrt(sum / n);
  for (var i = 0; i < n; i++) {
    out[i] *= scale;
  }
  return out;
}

/// Warm sustained test tone: harmonics 1..[maxHarmonic] at 1/h^1.1 amplitude
/// (a dominant fundamental with modest upper partials) with a gentle decay
/// envelope, scaled to RMS [rms]. Models a held note with a full harmonic
/// series, as opposed to a pluck whose upper partials die quickly.
Float32List steadyTone(
  int n,
  double rms,
  double hz, {
  int maxHarmonic = 10,
}) {
  final out = Float32List(n);
  for (var i = 0; i < n; i++) {
    final t = i / noiseSampleRate;
    var v = 0.0;
    for (var h = 1; h <= maxHarmonic; h++) {
      v += math.sin(2 * math.pi * hz * h * t + h * 0.5) / math.pow(h, 1.1);
    }
    out[i] = v * (0.4 + 0.6 * math.exp(-t / 1.5));
  }
  var sum = 0.0;
  for (final x in out) {
    sum += x * x;
  }
  final scale = rms / math.sqrt(sum / n);
  for (var i = 0; i < n; i++) {
    out[i] *= scale;
  }
  return out;
}

/// Sample-wise sum of two equal-length buffers.
Float32List mixSignals(Float32List a, Float32List b) =>
    Float32List.fromList([for (var i = 0; i < a.length; i++) a[i] + b[i]]);

/// [a] with [b] added from sample [startSample] onwards (truncated to fit).
Float32List addFrom(Float32List a, Float32List b, int startSample) {
  final out = Float32List.fromList(a);
  for (var i = 0; i < b.length && startSample + i < out.length; i++) {
    out[startSample + i] += b[i];
  }
  return out;
}
