import 'dart:math' as math;
import 'dart:typed_data';

/// Keeps the sample clock continuous across arbitrary PCM16 packet boundaries.
/// A packet may end mid-sample, mid-decimation group or mid-window.
///
/// Decimated samples pass through [PitchLowPass] (state kept across packets)
/// before windows are cut, so every window is band-limited to the guitar
/// range before pitch detection.
class PcmPitchWindows {
  PcmPitchWindows({
    required this.factor,
    required this.windowSize,
    required this.hopSize,
  }) : assert(factor > 0 && hopSize > 0 && hopSize <= windowSize);

  final int factor;
  final int windowSize;
  final int hopSize;
  final _samples = <double>[];
  final _lowPass = PitchLowPass();
  Uint8List _tail = Uint8List(0);

  Iterable<Float32List> add(Uint8List chunk) sync* {
    final bytes = _tail.isEmpty
        ? chunk
        : (Uint8List(_tail.length + chunk.length)
            ..setAll(0, _tail)
            ..setAll(_tail.length, chunk));
    final end = bytes.length - bytes.length % (factor * 2);
    _tail = bytes.sublist(end);
    final pcm = pcm16BytesToFloat(Uint8List.sublistView(bytes, 0, end));
    _samples.addAll(_lowPass.process(downsampleAverage(pcm, factor)));
    while (_samples.length >= windowSize) {
      final window = Float32List.fromList(_samples.sublist(0, windowSize));
      _samples.removeRange(0, hopSize);
      yield window;
    }
  }

  void clear() {
    _samples.clear();
    _tail = Uint8List(0);
    _lowPass.reset();
  }
}

/// Causal low-pass for the 8 kHz analysis stream: 21-tap Blackman-windowed
/// sinc, 700 Hz cutoff, unity DC gain.
///
/// Leaves every fundamental in the 28–400 Hz range within ~1.6 dB while
/// attenuating noise and upper harmonics above ~1 kHz (≈13 dB at 1 kHz,
/// ≈39 dB at 1.5 kHz, ≈82 dB at 2 kHz). That lowers the cents error on noisy
/// and inharmonic tones. Filter state persists across chunks so packet
/// boundaries never add transients.
class PitchLowPass {
  PitchLowPass({this.sampleRate = 8000, this.cutoffHz = 700, int taps = 21})
    : assert(taps.isOdd && taps > 1, 'taps must be odd and at least 3'),
      _taps = _design(taps, cutoffHz / sampleRate),
      _history = Float64List(taps - 1);

  final int sampleRate;
  final double cutoffHz;
  final Float64List _taps;
  final Float64List _history;

  static Float64List _design(int taps, double normalizedCutoff) {
    final mid = (taps - 1) / 2.0;
    final coeffs = Float64List(taps);
    var sum = 0.0;
    for (var i = 0; i < taps; i++) {
      final n = i - mid;
      final sinc = n == 0
          ? 2 * normalizedCutoff
          : math.sin(2 * math.pi * normalizedCutoff * n) / (math.pi * n);
      final phase = 2 * math.pi * i / (taps - 1);
      final window =
          0.42 - 0.5 * math.cos(phase) + 0.08 * math.cos(2 * phase);
      coeffs[i] = sinc * window;
      sum += coeffs[i];
    }
    for (var i = 0; i < taps; i++) {
      coeffs[i] /= sum;
    }
    return coeffs;
  }

  /// Filters [input], continuing from the samples seen in earlier calls.
  Float32List process(Float32List input) {
    final out = Float32List(input.length);
    final history = _history;
    final last = history.length - 1;
    for (var n = 0; n < input.length; n++) {
      final sample = input[n];
      var acc = _taps[0] * sample;
      for (var j = 0; j <= last; j++) {
        acc += _taps[j + 1] * history[j];
      }
      for (var j = last; j > 0; j--) {
        history[j] = history[j - 1];
      }
      history[0] = sample;
      out[n] = acc;
    }
    return out;
  }

  /// Drops the filter memory (starts again as if preceded by silence).
  void reset() {
    _history.fillRange(0, _history.length, 0);
  }
}

/// Converts little-endian signed 16-bit PCM bytes to floats in [-1, 1].
Float32List pcm16BytesToFloat(Uint8List bytes) {
  final count = bytes.length ~/ 2;
  final data = ByteData.sublistView(bytes);
  final out = Float32List(count);
  for (var i = 0; i < count; i++) {
    out[i] = data.getInt16(i * 2, Endian.little) / 32768;
  }
  return out;
}

/// Boxcar-average decimation by an integer [factor].
///
/// Cheap low-pass + downsample: pitch detection only needs frequencies up
/// to a few hundred Hz, so 48 kHz → 8 kHz keeps the analysis fast while
/// averaging suppresses aliasing of the fundamental range.
Float32List downsampleAverage(Float32List input, int factor) {
  if (factor <= 1) return input;
  final outLength = input.length ~/ factor;
  final out = Float32List(outLength);
  for (var i = 0; i < outLength; i++) {
    var sum = 0.0;
    final start = i * factor;
    for (var j = 0; j < factor; j++) {
      sum += input[start + j];
    }
    out[i] = sum / factor;
  }
  return out;
}

/// Root-mean-square level of a frame (0..1 for typical signals).
double rmsLevel(Float32List samples) {
  if (samples.isEmpty) return 0;
  var sum = 0.0;
  for (final sample in samples) {
    sum += sample * sample;
  }
  return math.sqrt(sum / samples.length);
}
