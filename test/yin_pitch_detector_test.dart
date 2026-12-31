import 'dart:math' as math;
import 'dart:typed_data';

import 'package:afinador/models/music_theory.dart';
import 'package:afinador/services/dsp.dart';
import 'package:afinador/services/yin_pitch_detector.dart';
import 'package:flutter_test/flutter_test.dart';

/// Synthetic string tone: fundamental + decaying harmonics, amplitude 0.4.
Float32List _tone(
  double frequencyHz, {
  int sampleRate = 8000,
  int length = 2048,
}) {
  final out = Float32List(length);
  for (var i = 0; i < length; i++) {
    final t = i / sampleRate;
    var value = math.sin(2 * math.pi * frequencyHz * t);
    value += 0.5 * math.sin(2 * math.pi * frequencyHz * 2 * t);
    value += 0.25 * math.sin(2 * math.pi * frequencyHz * 3 * t);
    value += 0.12 * math.sin(2 * math.pi * frequencyHz * 4 * t);
    out[i] = 0.4 * value;
  }
  return out;
}

double _freqFromCents(int midi, double cents) {
  return MusicTheory.frequencyForMidi(midi, 440) *
      math.pow(2, cents / 1200).toDouble();
}

void main() {
  final detector = YinPitchDetector(sampleRate: 8000);

  group('YIN on synthetic strings', () {
    // Every open string across 6/7/8/9-string standards + bass.
    const midis = [23, 25, 28, 30, 33, 35, 38, 40, 43, 45, 50, 55, 59, 64];
    for (final midi in midis) {
      test(
        'MIDI $midi (${MusicTheory.nameForMidi(midi, Notation.letter)}) within 3 cents',
        () {
          final target = _freqFromCents(midi, 0);
          final detection = detector.detect(_tone(target));
          expect(detection, isNotNull);
          final errorCents = MusicTheory.centsBetween(
            detection!.frequencyHz,
            target,
          );
          expect(errorCents.abs(), lessThan(3));
          expect(detection.confidence, greaterThan(0.85));
        },
      );
    }

    test('detuned tones keep their sign and magnitude', () {
      for (final cents in [-40.0, -15.0, 18.0, 45.0]) {
        final target = _freqFromCents(40, cents); // E2 detuned
        final detection = detector.detect(_tone(target))!;
        final measured = MusicTheory.centsBetween(
          detection.frequencyHz,
          _freqFromCents(40, 0),
        );
        expect(measured, closeTo(cents, 3), reason: 'cents=$cents');
      }
    });
  });

  group('rejection', () {
    test('silence returns null', () {
      expect(detector.detect(Float32List(2048)), isNull);
    });

    test('white noise returns null or negligible confidence', () {
      final random = math.Random(42);
      final noise = Float32List(2048);
      for (var i = 0; i < noise.length; i++) {
        noise[i] = (random.nextDouble() * 2 - 1) * 0.4;
      }
      final detection = detector.detect(noise);
      expect(detection == null || detection.confidence < 0.6, isTrue);
    });
  });

  group('dsp helpers', () {
    test('PCM packet sizes do not change pitch or overlapping windows', () {
      final samples = _tone(110, sampleRate: 48000, length: 4096 * 6);
      final data = ByteData(samples.length * 2);
      for (var i = 0; i < samples.length; i++) {
        data.setInt16(i * 2, (samples[i] * 32767).round(), Endian.little);
      }
      final bytes = data.buffer.asUint8List();
      final expected = downsampleAverage(pcm16BytesToFloat(bytes), 6);
      for (final size in [960, 1024, 2048, 2051, bytes.length]) {
        final stream = PcmPitchWindows(
          factor: 6,
          windowSize: 2048,
          hopSize: 1024,
        );
        final windows = <Float32List>[];
        for (var i = 0; i < bytes.length; i += size) {
          windows.addAll(
            stream.add(bytes.sublist(i, math.min(i + size, bytes.length))),
          );
        }
        expect(windows, hasLength(3), reason: 'packet size $size');
        for (var i = 0; i < windows.length; i++) {
          expect(windows[i], expected.sublist(i * 1024, i * 1024 + 2048));
          final pitch = detector.detect(windows[i])!;
          expect(
            MusicTheory.centsBetween(pitch.frequencyHz, 110).abs(),
            lessThan(1),
          );
        }
      }
    });

    test('reset discards incomplete PCM samples as well as window history', () {
      final stream = PcmPitchWindows(factor: 2, windowSize: 2, hopSize: 1);
      expect(stream.add(Uint8List.fromList(List.filled(7, 255))), isEmpty);
      stream.clear();
      expect(stream.add(Uint8List(8)).single, [0.0, 0.0]);
    });

    test('pcm16 conversion', () {
      final bytes = Uint8List.fromList([
        0x00, 0x40, // +16384 -> 0.5
        0x00, 0x80, // -32768 -> -1.0
        0xFF, 0x7F, // +32767 -> ~1.0
      ]);
      final floats = pcm16BytesToFloat(bytes);
      expect(floats[0], closeTo(0.5, 0.001));
      expect(floats[1], closeTo(-1, 0.001));
      expect(floats[2], closeTo(1, 0.001));
    });

    test('downsampleAverage decimates by the factor', () {
      final input = Float32List.fromList([1, 3, 5, 7, 9, 11]);
      final out = downsampleAverage(input, 3);
      expect(out, [3.0, 9.0]);
    });

    test('rmsLevel of silence is zero', () {
      expect(rmsLevel(Float32List(16)), 0);
    });
  });
}
