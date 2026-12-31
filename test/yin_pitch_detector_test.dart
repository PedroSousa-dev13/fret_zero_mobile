import 'dart:math' as math;
import 'dart:typed_data';

import 'package:afinador/models/music_theory.dart';
import 'package:afinador/services/audio_pitch_source.dart';
import 'package:afinador/services/dsp.dart';
import 'package:afinador/services/yin_pitch_detector.dart';
import 'package:flutter_test/flutter_test.dart';

import 'support/decaying_pluck.dart';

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

/// 48 kHz plucked-string model: stretched harmonics (mild inharmonicity)
/// normalized to ~0.25 RMS, plus uniform white noise.
Float32List _pluckedString48(
  double frequencyHz, {
  required int length,
  int harmonics = 14,
  double inharmonicity = 5e-5,
  double noise = 0.03,
  int seed = 1,
  double fundamentalGain = 0.6,
}) {
  final raw = Float32List(length);
  var sumSquares = 0.0;
  for (var i = 0; i < length; i++) {
    final t = i / 48000;
    var value = 0.0;
    for (var h = 1; h <= harmonics; h++) {
      final partial = frequencyHz * h * math.sqrt(1 + inharmonicity * h * h);
      if (partial >= 24000) continue;
      final amplitude =
          (h == 1 ? fundamentalGain : 1.0) / math.pow(h, 1.1).toDouble();
      value += amplitude * math.sin(2 * math.pi * partial * t + h * 0.7);
    }
    raw[i] = value;
    sumSquares += value * value;
  }
  final scale = sumSquares == 0 ? 0.0 : 0.25 / math.sqrt(sumSquares / length);
  final random = math.Random(seed);
  final out = Float32List(length);
  for (var i = 0; i < length; i++) {
    out[i] = raw[i] * scale + (random.nextDouble() * 2 - 1) * noise;
  }
  return out;
}

/// Quiet 48 kHz pluck with a thin fundamental (-20 dB against the harmonics),
/// normalized to [targetRms] full-band before adding uniform broadband noise
/// of ±[noise] peak. Models a softly plucked string with weak fundamental
/// content picked up by a phone microphone.
Float32List _quietPluckedString48(
  double frequencyHz, {
  required int length,
  double targetRms = 0.008,
  double noise = 0.0005,
  int seed = 1,
}) {
  final raw = Float32List(length);
  var sumSquares = 0.0;
  for (var i = 0; i < length; i++) {
    final t = i / 48000;
    final envelope = math.min(1.0, t / 0.008) * math.exp(-t * 1.2);
    var value = 0.0;
    for (var h = 1; h <= 16; h++) {
      final partial = frequencyHz * h * math.sqrt(1 + 5e-5 * h * h);
      if (partial >= 24000) continue;
      final amplitude = (h == 1 ? 0.1 : 1.0) / math.pow(h, 1.1).toDouble();
      value += amplitude * math.sin(2 * math.pi * partial * t + h * 0.7);
    }
    raw[i] = value * envelope;
    sumSquares += raw[i] * raw[i];
  }
  final scale = sumSquares == 0
      ? 0.0
      : targetRms / math.sqrt(sumSquares / length);
  final random = math.Random(seed);
  final out = Float32List(length);
  for (var i = 0; i < length; i++) {
    out[i] = raw[i] * scale + (random.nextDouble() * 2 - 1) * noise;
  }
  return out;
}

Uint8List _pcm16(Float32List samples) {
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

    test('every semitone MIDI 23–64 stays within 3 cents at ±40 c', () {
      for (var midi = 23; midi <= 64; midi++) {
        for (final cents in const [-40.0, -20.0, 0.0, 20.0, 40.0]) {
          final target = _freqFromCents(midi, cents);
          final detection = detector.detect(_tone(target));
          expect(detection, isNotNull, reason: 'MIDI $midi at $cents c');
          final error = MusicTheory.centsBetween(
            detection!.frequencyHz,
            target,
          );
          expect(error.abs(), lessThan(3), reason: 'MIDI $midi at $cents c');
          expect(detection.confidence, greaterThan(0.85));
        }
      }
    });
  });

  group('48 kHz microphone pipeline', () {
    PcmPitchWindows pipeline() =>
        PcmPitchWindows(factor: 6, windowSize: 1024, hopSize: 256);

    test('inharmonic noisy plucks MIDI 23–64 stay within 3 cents', () {
      for (var midi = 23; midi <= 64; midi++) {
        final target = MusicTheory.frequencyForMidi(midi, 440);
        final bytes = _pcm16(
          _pluckedString48(target, length: 24000, seed: midi * 3 + 1),
        );
        final detection = detector.detect(pipeline().add(bytes).last);
        expect(detection, isNotNull, reason: 'MIDI $midi');
        expect(detection!.confidence, greaterThan(0.6), reason: 'MIDI $midi');
        final error = MusicTheory.centsBetween(
          detection.frequencyHz,
          target,
        ).abs();
        expect(error, lessThan(3), reason: 'MIDI $midi');
      }
    });

    test('clean harmonics stay within half a cent across MIDI 23–64', () {
      for (var midi = 23; midi <= 64; midi++) {
        final target = MusicTheory.frequencyForMidi(midi, 440);
        final bytes = _pcm16(
          _pluckedString48(
            target,
            length: 16000,
            inharmonicity: 0,
            noise: 0,
            seed: midi,
          ),
        );
        final detection = detector.detect(pipeline().add(bytes).last)!;
        final error = MusicTheory.centsBetween(
          detection.frequencyHz,
          target,
        ).abs();
        expect(error, lessThan(0.5), reason: 'MIDI $midi');
      }
    });

    test('windows arrive every 32 ms after the first 128 ms window', () {
      expect(AudioPitchSource.defaultWindowSize, 1024);
      expect(AudioPitchSource.defaultHopSize, 256);
      final bytes = _pcm16(
        Float32List.fromList([
          for (var i = 0; i < 24000; i++)
            0.4 * math.sin(2 * math.pi * 110 * i / 48000),
        ]),
      );
      final stream = PcmPitchWindows(
        factor: 6,
        windowSize: AudioPitchSource.defaultWindowSize,
        hopSize: AudioPitchSource.defaultHopSize,
      );
      final windows = <Float32List>[];
      final counts = <int>[];
      for (var start = 0; start < bytes.length; start += 1920) {
        windows.addAll(
          stream.add(
            Uint8List.sublistView(
              bytes,
              start,
              math.min(start + 1920, bytes.length),
            ),
          ),
        );
        counts.add(windows.length);
      }
      // 25 recorder packets of 20 ms = 500 ms of audio = 4000 samples at 8 kHz.
      for (var k = 1; k <= counts.length; k++) {
        final decimated = k * 160;
        final expected = decimated < 1024 ? 0 : (decimated - 1024) ~/ 256 + 1;
        expect(counts[k - 1], expected, reason: 'after ${k * 20} ms');
      }
      expect(windows, hasLength(12));
      for (var i = 0; i < windows.length; i++) {
        final pitch = detector.detect(windows[i]);
        expect(pitch, isNotNull, reason: 'window $i');
        expect(
          MusicTheory.centsBetween(pitch!.frequencyHz, 110).abs(),
          lessThan(3),
        );
      }
    });

    test('quiet thin-fundamental plucks across the string range are detected', () {
      const midis = [23, 25, 28, 30, 33, 35, 38, 40, 43, 45, 50, 55, 59, 64];
      for (final midi in midis) {
        final target = MusicTheory.frequencyForMidi(midi, 440);
        final bytes = _pcm16(
          _quietPluckedString48(target, length: 48000, seed: 1),
        );
        final windows = pipeline().add(bytes).toList();
        // ~0.38 s to ~0.93 s, after the onset and before the tail dies out.
        for (var i = 8; i < windows.length; i++) {
          final detection = detector.detect(windows[i]);
          expect(detection, isNotNull, reason: 'MIDI $midi window $i');
          expect(
            detection!.confidence,
            greaterThan(0.6),
            reason: 'MIDI $midi window $i',
          );
          // Sensitivity guard: at this level onset/noise frames can wobble a
          // few cents; the sub-3-cent calibration tests above cover precision.
          final error = MusicTheory.centsBetween(
            detection.frequencyHz,
            target,
          ).abs();
          expect(error, lessThan(5), reason: 'MIDI $midi window $i');
        }
      }
    });

    test('decaying noisy plucks keep their fundamental while usable', () {
      // (midi, detune cents, noise seed): fixed cases spanning the low B0 to
      // high E4 range, including flat/on-pitch/sharp tails. Before the
      // subharmonic correction these tails produced 10–30 octave/twelfth
      // errors above 1000 c each once the filtered level fell near 0.004–0.005.
      const cases = <(int, double, int)>[
        (23, 12, 3),
        (40, 0, 2),
        (45, 0, 2),
        (50, -12, 1),
        (55, 0, 2),
        (59, -12, 1),
        (64, 0, 2),
      ];
      for (final (midi, offsetCents, seed) in cases) {
        final target = _freqFromCents(midi, offsetCents);
        final bytes = _pcm16(
          decayingPluck48(
            frequencyHz: target,
            seconds: 7,
            onsetRms: 0.09,
            decaySeconds: 1.8,
            noise: 0.02,
            seed: seed,
          ),
        );
        final windows = pipeline().add(bytes).toList();
        var preciseWindows = 0;
        for (var i = 0; i < windows.length; i++) {
          final level = rmsLevel(windows[i]);
          final detection = detector.detect(windows[i]);
          if (level < 0.004) continue;
          expect(
            detection,
            isNotNull,
            reason: 'MIDI $midi seed $seed window $i level $level',
          );
          expect(
            detection!.confidence,
            greaterThan(0.6),
            reason: 'MIDI $midi seed $seed window $i',
          );
          final error = MusicTheory.centsBetween(
            detection.frequencyHz,
            target,
          ).abs();
          // Octave and twelfth errors land beyond 1100 c.
          expect(
            error,
            lessThan(200),
            reason: 'MIDI $midi seed $seed window $i level $level',
          );
          if (level >= 0.005) {
            expect(
              error,
              lessThan(60),
              reason: 'MIDI $midi seed $seed window $i level $level',
            );
            preciseWindows++;
          }
        }
        expect(
          preciseWindows,
          greaterThan(100),
          reason: 'MIDI $midi seed $seed exercised enough usable tail',
        );
        // Once the string has faded into the noise the detector stops
        // reporting a usable pitch instead of guessing at the noise.
        final last = detector.detect(windows.last);
        expect(
          last == null || last.confidence < 0.6,
          isTrue,
          reason: 'MIDI $midi seed $seed final window',
        );
      }
    });

    test('a steady noisy E2 settles with sub-cent jitter', () {
      final target =
          MusicTheory.frequencyForMidi(40, 440) *
          math.pow(2, 3 / 1200).toDouble();
      final bytes = _pcm16(
        _pluckedString48(
          target,
          length: 48000 * 2,
          inharmonicity: 0,
          noise: 0.05,
          seed: 40 * 5 + 3,
        ),
      );
      final errors = <double>[];
      var index = 0;
      for (final window in pipeline().add(bytes)) {
        if (index >= 30) {
          final detection = detector.detect(window);
          expect(detection, isNotNull, reason: 'window $index');
          errors.add(
            MusicTheory.centsBetween(detection!.frequencyHz, target),
          );
        }
        index++;
      }
      expect(errors.length, greaterThan(20));
      final mean = errors.reduce((a, b) => a + b) / errors.length;
      final deviation = math.sqrt(
        errors
                .map((e) => (e - mean) * (e - mean))
                .reduce((a, b) => a + b) /
            errors.length,
      );
      expect(mean.abs(), lessThan(0.3), reason: 'mean $mean');
      expect(deviation, lessThan(0.25), reason: 'std $deviation');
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

    test('loud low-frequency rumble never reports a note', () {
      // Leaky-integrated white noise (brown-ish), 0.02 RMS (-34 dBFS).
      final random = math.Random(99);
      final noise = Float32List(48000);
      var state = 0.0;
      var sumSquares = 0.0;
      for (var i = 0; i < noise.length; i++) {
        state = (state + 0.02 * (random.nextDouble() * 2 - 1)) / 1.02;
        noise[i] = state;
        sumSquares += state * state;
      }
      final scale = 0.02 / math.sqrt(sumSquares / noise.length);
      for (var i = 0; i < noise.length; i++) {
        noise[i] *= scale;
      }
      final frames = PcmPitchWindows(
        factor: 6,
        windowSize: 1024,
        hopSize: 256,
      ).add(_pcm16(noise)).toList();
      expect(frames, isNotEmpty);
      for (final window in frames) {
        final detection = detector.detect(window);
        expect(detection == null || detection.confidence < 0.6, isTrue);
      }
    });

    test('silence gate sits between mic noise and quiet plucks', () {
      Float32List sine(double rms) => Float32List.fromList([
        for (var i = 0; i < 2048; i++)
          rms * math.sqrt(2) * math.sin(2 * math.pi * 110 * i / 8000),
      ]);
      final fresh = YinPitchDetector(sampleRate: 8000);
      expect(fresh.minRms, 0.0015);
      expect(fresh.detect(sine(0.0012)), isNull);
      final quiet = fresh.detect(sine(0.003));
      expect(quiet, isNotNull);
      expect(
        MusicTheory.centsBetween(quiet!.frequencyHz, 110).abs(),
        lessThan(1),
      );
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
      final expected = PitchLowPass().process(
        downsampleAverage(pcm16BytesToFloat(bytes), 6),
      );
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
          // The first window still carries the causal filter's short
          // warm-up; later windows are well under a tenth of a cent.
          expect(
            MusicTheory.centsBetween(pitch.frequencyHz, 110).abs(),
            lessThan(3),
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

    test('PitchLowPass passes fundamentals and rejects highs', () {
      Float32List sine(double hz) => Float32List.fromList([
        for (var i = 0; i < 8000; i++)
          0.5 * math.sin(2 * math.pi * hz * i / 8000),
      ]);
      double tailRms(Float32List x) =>
          rmsLevel(Float32List.sublistView(x, 1000));
      final lowInput = sine(110);
      final lowOutput = PitchLowPass().process(lowInput);
      final highInput = sine(2000);
      final highOutput = PitchLowPass().process(highInput);
      expect(tailRms(lowOutput) / tailRms(lowInput), greaterThan(0.95));
      expect(tailRms(highOutput) / tailRms(highInput), lessThan(0.01));
    });

    test('PitchLowPass keeps filter state across chunks and resets', () {
      final input = Float32List.fromList([
        for (var i = 0; i < 4000; i++)
          0.5 * math.sin(2 * math.pi * 110 * i / 8000),
      ]);
      final whole = PitchLowPass().process(input);
      final streamed = PitchLowPass();
      final first = streamed.process(Float32List.sublistView(input, 0, 1234));
      final second = streamed.process(Float32List.sublistView(input, 1234));
      expect(first, whole.sublist(0, 1234));
      expect(second, whole.sublist(1234));
      streamed.reset();
      final head = Float32List.sublistView(input, 0, 500);
      expect(streamed.process(head), PitchLowPass().process(head));
    });

    test('rmsLevel of silence is zero', () {
      expect(rmsLevel(Float32List(16)), 0);
    });
  });
}
