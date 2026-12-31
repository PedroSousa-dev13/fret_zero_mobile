import 'dart:math' as math;
import 'dart:typed_data';

/// Builds a plucked-string-like reference tone as a mono 16-bit WAV:
/// fundamental plus decaying harmonics, 2.2 s, short attack and fade.
Uint8List buildReferenceToneWav(
  double frequencyHz, {
  double durationSeconds = 2.2,
  int sampleRate = 44100,
}) {
  final length = (durationSeconds * sampleRate).round();
  final samples = Float64List(length);
  const harmonicWeights = <double>[1.0, 0.5, 0.25, 0.12, 0.06, 0.03];
  final nyquist = sampleRate / 2;
  for (var i = 0; i < length; i++) {
    final t = i / sampleRate;
    var value = 0.0;
    for (var h = 0; h < harmonicWeights.length; h++) {
      final harmonic = h + 1;
      final freq = frequencyHz * harmonic;
      if (freq >= nyquist) break;
      value += harmonicWeights[h] *
          math.sin(2 * math.pi * freq * t) *
          math.exp(-t * (1.6 + h * 0.9));
    }
    samples[i] = value;
  }
  _applyRamps(samples, sampleRate, attackSeconds: 0.004, fadeSeconds: 0.08);
  return _encodeWavMono16(samples, 0.5, sampleRate);
}

/// Short two-note chime (E6 → B6) played when a string lands in tune.
Uint8List buildChimeWav({int sampleRate = 44100}) {
  const duration = 0.42;
  final length = (duration * sampleRate).round();
  final samples = Float64List(length);
  for (var i = 0; i < length; i++) {
    final t = i / sampleRate;
    var value = math.sin(2 * math.pi * 1318.51 * t) * math.exp(-t * 9);
    final t2 = t - 0.11;
    if (t2 > 0) {
      value += 0.7 * math.sin(2 * math.pi * 1975.53 * t2) * math.exp(-t2 * 9);
    }
    samples[i] = value;
  }
  _applyRamps(samples, sampleRate, attackSeconds: 0.003, fadeSeconds: 0.03);
  return _encodeWavMono16(samples, 0.55, sampleRate);
}

void _applyRamps(
  Float64List samples,
  int sampleRate, {
  required double attackSeconds,
  required double fadeSeconds,
}) {
  final length = samples.length;
  final attack = (attackSeconds * sampleRate).round();
  for (var i = 0; i < attack && i < length; i++) {
    samples[i] *= i / attack;
  }
  final fade = (fadeSeconds * sampleRate).round();
  for (var i = 0; i < fade && i < length; i++) {
    samples[length - 1 - i] *= i / fade;
  }
}

Uint8List _encodeWavMono16(
  Float64List samples,
  double gain,
  int sampleRate,
) {
  final dataSize = samples.length * 2;
  final bytes = ByteData(44 + dataSize);

  void writeAscii(int offset, String text) {
    for (var i = 0; i < text.length; i++) {
      bytes.setUint8(offset + i, text.codeUnitAt(i));
    }
  }

  writeAscii(0, 'RIFF');
  bytes.setUint32(4, 36 + dataSize, Endian.little);
  writeAscii(8, 'WAVE');
  writeAscii(12, 'fmt ');
  bytes.setUint32(16, 16, Endian.little);
  bytes.setUint16(20, 1, Endian.little); // PCM
  bytes.setUint16(22, 1, Endian.little); // mono
  bytes.setUint32(24, sampleRate, Endian.little);
  bytes.setUint32(28, sampleRate * 2, Endian.little); // byte rate
  bytes.setUint16(32, 2, Endian.little); // block align
  bytes.setUint16(34, 16, Endian.little); // bits per sample
  writeAscii(36, 'data');
  bytes.setUint32(40, dataSize, Endian.little);

  for (var i = 0; i < samples.length; i++) {
    var value = samples[i] * gain;
    if (value > 0.98) value = 0.98;
    if (value < -0.98) value = -0.98;
    bytes.setInt16(44 + i * 2, (value * 32767).round(), Endian.little);
  }
  return bytes.buffer.asUint8List();
}
