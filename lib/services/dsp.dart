import 'dart:math' as math;
import 'dart:typed_data';

/// Keeps the sample clock continuous across arbitrary PCM16 packet boundaries.
/// A packet may end mid-sample, mid-decimation group or mid-window.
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
    _samples.addAll(downsampleAverage(pcm, factor));
    while (_samples.length >= windowSize) {
      final window = Float32List.fromList(_samples.sublist(0, windowSize));
      _samples.removeRange(0, hopSize);
      yield window;
    }
  }

  void clear() {
    _samples.clear();
    _tail = Uint8List(0);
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
