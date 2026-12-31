// ignore_for_file: avoid_print
//
// Before/after benchmark for the FretZero pitch pipeline.
//
// Run from the repo root:
//   dart run tool/pitch_benchmark.dart
//
// "Legacy" reproduces the v1.0.1 engine: boxcar 48 kHz → 8 kHz decimation,
// 2048-sample window, hop 1024 (128 ms), full YIN scan with CMNDF parabolic
// interpolation and a fixed EMA α = 0.45.
// "Current" uses the package code: 21-tap 700 Hz low-pass in
// PcmPitchWindows, 1024-sample window, hop 256 (32 ms), early-exit YIN with
// difference-function parabolic interpolation and CentsSmoother.
//
// The benchmark is deterministic (fixed seeds) and needs no audio device.

import 'dart:math' as math;
import 'dart:typed_data';

import 'package:afinador/models/cents_smoother.dart';
import 'package:afinador/models/music_theory.dart';
import 'package:afinador/services/dsp.dart';
import 'package:afinador/services/yin_pitch_detector.dart';

const int _sr48 = 48000;
const int _sr8 = 8000;

// ---------------------------------------------------------------------------
// Legacy engine (v1.0.1)
// ---------------------------------------------------------------------------

class _LegacyEma {
  _LegacyEma(this.alpha);
  final double alpha;
  double? _value;
  double? get value => _value;
  void reset() => _value = null;
  double add(double raw) {
    final previous = _value;
    if (previous == null) return _value = raw;
    return _value = previous + (raw - previous) * alpha;
  }
}

/// Old PcmPitchWindows without the band-limiting filter.
List<Float32List> _legacyWindows(
  Uint8List bytes, {
  int windowSize = 2048,
  int hopSize = 1024,
}) {
  final decimated = downsampleAverage(pcm16BytesToFloat(bytes), 6);
  final windows = <Float32List>[];
  for (
    var start = 0;
    start + windowSize <= decimated.length;
    start += hopSize
  ) {
    windows.add(Float32List.sublistView(decimated, start, start + windowSize));
  }
  return windows;
}

/// Old YIN: every lag computed, CMNDF parabola, same selection rules.
({double hz, double confidence})? _legacyDetect(Float32List samples) {
  const sampleRate = _sr8;
  const minFrequency = 28.0;
  const maxFrequency = 400.0;
  const threshold = 0.15;
  const minRms = 0.008;
  if (samples.isEmpty) return null;
  var squareSum = 0.0;
  for (final sample in samples) {
    squareSum += sample * sample;
  }
  if (math.sqrt(squareSum / samples.length) < minRms) return null;
  final maxTau = sampleRate ~/ minFrequency;
  final minTau = math.max(2, sampleRate ~/ maxFrequency);
  final window = samples.length - maxTau;
  if (window <= 0 || maxTau <= minTau) return null;

  final difference = Float64List(maxTau + 1);
  for (var tau = 1; tau <= maxTau; tau++) {
    var sum = 0.0;
    for (var j = 0; j < window; j++) {
      final diff = samples[j] - samples[j + tau];
      sum += diff * diff;
    }
    difference[tau] = sum;
  }
  final cmndf = Float64List(maxTau + 1);
  cmndf[0] = 1;
  var runningSum = 0.0;
  for (var tau = 1; tau <= maxTau; tau++) {
    runningSum += difference[tau];
    cmndf[tau] = runningSum == 0 ? 1 : difference[tau] * tau / runningSum;
  }
  var tau = minTau;
  while (tau <= maxTau && cmndf[tau] >= threshold) {
    tau++;
  }
  final int chosenTau;
  if (tau <= maxTau) {
    while (tau + 1 <= maxTau && cmndf[tau + 1] < cmndf[tau]) {
      tau++;
    }
    chosenTau = tau;
  } else {
    var bestTau = minTau;
    var bestValue = cmndf[minTau];
    for (var t = minTau + 1; t <= maxTau; t++) {
      if (cmndf[t] < bestValue) {
        bestValue = cmndf[t];
        bestTau = t;
      }
    }
    if (bestValue > 0.3) return null;
    chosenTau = bestTau;
  }
  var shift = 0.0;
  if (chosenTau > 0 && chosenTau < maxTau) {
    final s0 = cmndf[chosenTau - 1];
    final s1 = cmndf[chosenTau];
    final s2 = cmndf[chosenTau + 1];
    final denominator = s0 - 2 * s1 + s2;
    if (denominator != 0) {
      shift = (0.5 * (s0 - s2) / denominator).clamp(-1.0, 1.0);
    }
  }
  final estimatedTau = chosenTau + shift;
  if (estimatedTau <= 0) return null;
  return (
    hz: sampleRate / estimatedTau,
    confidence: (1 - cmndf[chosenTau]).clamp(0.0, 1.0),
  );
}

// ---------------------------------------------------------------------------
// Synthesis helpers
// ---------------------------------------------------------------------------

double _freqFromCents(int midi, double cents) =>
    MusicTheory.frequencyForMidi(midi, 440) *
    math.pow(2, cents / 1200).toDouble();

/// The 4-harmonic 8 kHz tone used by the calibration tests.
Float32List _tone8(double frequencyHz, {required int length}) {
  final out = Float32List(length);
  for (var i = 0; i < length; i++) {
    final t = i / _sr8;
    var value = math.sin(2 * math.pi * frequencyHz * t);
    value += 0.5 * math.sin(2 * math.pi * frequencyHz * 2 * t);
    value += 0.25 * math.sin(2 * math.pi * frequencyHz * 3 * t);
    value += 0.12 * math.sin(2 * math.pi * frequencyHz * 4 * t);
    out[i] = 0.4 * value;
  }
  return out;
}

/// 48 kHz string-like tone with optional inharmonicity and white noise.
/// Normalized to an RMS of about 0.25 so the noise floor is comparable
/// across notes.
Float32List _tone48(
  double frequencyHz, {
  int length = _sr48,
  int harmonics = 14,
  double inharmonicity = 0,
  double noise = 0,
  int seed = 1,
  double fundamentalGain = 1,
}) {
  final out = Float32List(length);
  final raw = Float32List(length);
  var rms = 0.0;
  for (var i = 0; i < length; i++) {
    final t = i / _sr48;
    var v = 0.0;
    for (var h = 1; h <= harmonics; h++) {
      final fh = frequencyHz * h * math.sqrt(1 + inharmonicity * h * h);
      if (fh >= _sr48 / 2) continue;
      final amp = (h == 1 ? fundamentalGain : 1.0) / math.pow(h, 1.1);
      v += amp * math.sin(2 * math.pi * fh * t + h * 0.7);
    }
    raw[i] = v;
    rms += v * v;
  }
  final scale = rms == 0 ? 0.0 : 0.25 / math.sqrt(rms / length);
  final random = math.Random(seed);
  for (var i = 0; i < length; i++) {
    out[i] = raw[i] * scale + (random.nextDouble() * 2 - 1) * noise;
  }
  return out;
}

Uint8List _toPcm16(Float32List samples) {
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

List<Uint8List> _packets(Uint8List bytes, {int packetBytes = 960 * 2}) {
  final out = <Uint8List>[];
  for (var start = 0; start < bytes.length; start += packetBytes) {
    out.add(
      Uint8List.sublistView(
        bytes,
        start,
        math.min(start + packetBytes, bytes.length),
      ),
    );
  }
  return out;
}

// ---------------------------------------------------------------------------
// Engines
// ---------------------------------------------------------------------------

typedef _Frame = ({double endMs, double? hz, double confidence});

class _Engine {
  _Engine.legacy() : label = 'Legacy', windowSize = 2048, hopSize = 1024;
  _Engine.current() : label = 'Current', windowSize = 1024, hopSize = 256;

  final String label;
  final int windowSize;
  final int hopSize;

  double get hopMs => hopSize / (_sr8 / 1000);

  ({double hz, double confidence})? detect(Float32List window) {
    if (label == 'Legacy') return _legacyDetect(window);
    final d = YinPitchDetector(sampleRate: _sr8).detect(window);
    if (d == null) return null;
    return (hz: d.frequencyHz, confidence: d.confidence);
  }

  /// Runs a 48 kHz PCM16 stream in 20 ms recorder packets and returns frames
  /// stamped with the audio time of the last sample of their window.
  List<_Frame> stream(Uint8List bytes) {
    final frames = <_Frame>[];
    final detector = YinPitchDetector(sampleRate: _sr8);
    var windowIndex = 0;
    if (label == 'Legacy') {
      for (final window in _legacyWindows(
        bytes,
        windowSize: windowSize,
        hopSize: hopSize,
      )) {
        final pick = _legacyDetect(window);
        frames.add((
          endMs: (windowIndex * hopSize + windowSize) / (_sr8 / 1000),
          hz: pick?.hz,
          confidence: pick?.confidence ?? 0,
        ));
        windowIndex++;
      }
      return frames;
    }
    final windows = PcmPitchWindows(
      factor: 6,
      windowSize: windowSize,
      hopSize: hopSize,
    );
    for (final packet in _packets(bytes)) {
      for (final window in windows.add(packet)) {
        final pick = detector.detect(window);
        frames.add((
          endMs: (windowIndex * hopSize + windowSize) / (_sr8 / 1000),
          hz: pick?.frequencyHz,
          confidence: pick?.confidence ?? 0,
        ));
        windowIndex++;
      }
    }
    return frames;
  }
}

// ---------------------------------------------------------------------------
// Measurements
// ---------------------------------------------------------------------------

void _accuracyClean(_Engine engine) {
  var worst = 0.0;
  var sumAbs = 0.0;
  var count = 0;
  var nulls = 0;
  for (var midi = 23; midi <= 64; midi++) {
    for (var cents = -45.0; cents <= 45.0; cents += 15) {
      final target = _freqFromCents(midi, cents);
      final pick = engine.detect(_tone8(target, length: engine.windowSize));
      if (pick == null) {
        nulls++;
        continue;
      }
      final err = MusicTheory.centsBetween(pick.hz, target).abs();
      sumAbs += err;
      count++;
      if (err > worst) worst = err;
    }
  }
  print(
    '  ${engine.label.padRight(8)} '
    'window=${engine.windowSize}  nulls=$nulls  '
    'mean=${(sumAbs / count).toStringAsFixed(3)} c  '
    'worst=${worst.toStringAsFixed(3)} c  (n=$count)',
  );
}

void _accuracyRealistic(
  _Engine engine, {
  required String name,
  required double inharmonicity,
  required double noise,
  double fundamentalGain = 0.6,
}) {
  final errs = <double>[];
  var nulls = 0;
  var octave = 0;
  for (var midi = 23; midi <= 64; midi++) {
    final target = MusicTheory.frequencyForMidi(midi, 440);
    final signal = _tone48(
      target,
      inharmonicity: inharmonicity,
      noise: noise,
      seed: midi * 3 + 1,
      fundamentalGain: fundamentalGain,
    );
    final bytes = _toPcm16(signal);
    final frames = engine.stream(bytes);
    final last = frames.last;
    if (last.hz == null || last.confidence < 0.6) {
      nulls++;
      continue;
    }
    final err = MusicTheory.centsBetween(last.hz!, target).abs();
    if (err > 100) {
      octave++;
    } else {
      errs.add(err);
    }
  }
  errs.sort();
  final mean = errs.reduce((a, b) => a + b) / errs.length;
  final p95 = errs[((errs.length - 1) * 0.95).round()];
  print(
    '  ${engine.label.padRight(8)} $name: nulls=$nulls octave=$octave '
    'mean=${mean.toStringAsFixed(2)} c  p95=${p95.toStringAsFixed(2)} c  '
    'worst=${errs.last.toStringAsFixed(2)} c',
  );
}

void _speed(_Engine engine) {
  void benchNote(int midi, String name) {
    final window = _tone8(
      MusicTheory.frequencyForMidi(midi, 440),
      length: engine.windowSize,
    );
    for (var i = 0; i < 200; i++) {
      engine.detect(window);
    }
    const iterations = 1500;
    final stopwatch = Stopwatch()..start();
    for (var i = 0; i < iterations; i++) {
      engine.detect(window);
    }
    stopwatch.stop();
    final us = stopwatch.elapsedMicroseconds / iterations;
    final duty = us / (engine.hopMs * 1000) * 100;
    print(
      '  ${engine.label.padRight(8)} $name: '
      '${us.toStringAsFixed(0)} us/frame  '
      '(${duty.toStringAsFixed(2)}% of one core at ${engine.hopMs.toStringAsFixed(0)} ms hop)',
    );
  }

  benchNote(23, 'B0 (lowest)');
  benchNote(40, 'E2');
  benchNote(64, 'E4 (highest)');
}

({Float32List signal, List<double> starts, List<double> freqs}) _timeline() {
  const duration = 7.0;
  final count = (_sr48 * duration).round();
  final signal = Float32List(count);
  final random = math.Random(11);
  const harmonics = 10;
  const inharmonicity = 5e-5;
  final e2 = MusicTheory.frequencyForMidi(40, 440);
  final d3 = MusicTheory.frequencyForMidi(50, 440);
  final freqs = <double>[
    0,
    e2 * math.pow(2, 20 / 1200).toDouble(),
    e2 * math.pow(2, -15 / 1200).toDouble(),
    d3,
    0,
  ];
  const starts = <double>[0.0, 0.5, 2.5, 4.5, 6.5];
  const attack = <bool>[false, true, false, true, false];
  final phases = List<double>.filled(harmonics, 0);
  var segment = 0;
  for (var i = 0; i < count; i++) {
    final t = i / _sr48;
    while (segment < freqs.length - 1 && t >= starts[segment + 1]) {
      segment++;
      if (attack[segment]) phases.fillRange(0, phases.length, 0);
    }
    final f = freqs[segment];
    var v = 0.0;
    if (f > 0) {
      final local = t - starts[segment];
      final env = attack[segment] ? math.min(1.0, local / 0.008) : 1.0;
      for (var h = 1; h <= harmonics; h++) {
        phases[h - 1] +=
            2 * math.pi * f * h * math.sqrt(1 + inharmonicity * h * h) / _sr48;
        v += math.sin(phases[h - 1] + h * 0.5) / h;
      }
      v *= 0.3 * env;
    }
    signal[i] = v + (random.nextDouble() * 2 - 1) * 0.01;
  }
  return (signal: signal, starts: starts, freqs: freqs);
}

void _latency(_Engine engine) {
  final line = _timeline();
  final bytes = _toPcm16(line.signal);
  final frames = engine.stream(bytes);
  double? firstWithin(double fromMs, double toMs, double targetHz, double tol) {
    for (final frame in frames) {
      if (frame.endMs < fromMs) continue;
      if (frame.endMs >= toMs) break;
      final hz = frame.hz;
      if (hz == null || frame.confidence < 0.6) continue;
      if (MusicTheory.centsBetween(hz, targetHz).abs() <= tol) {
        return frame.endMs - fromMs;
      }
    }
    return null;
  }

  // Raw detector latency (first frame within 5 cents of the new pitch).
  final onsetRaw = firstWithin(500, 2500, line.freqs[1], 5);
  final stepRaw = firstWithin(2500, 4500, line.freqs[2], 5);
  final changeRaw = firstWithin(4500, 6500, line.freqs[3], 5);

  // Smoothed controller output, mirroring TunerController: the target string
  // is the nearest string of standard E for each confident frame; a target
  // change or an invalid frame starts a fresh reading. Raw cents are
  // deviations from the tuned string, so the same-string step moves the
  // reading from +20 c to -15 c.
  const stringMidis = [40, 45, 50, 55, 59, 64];
  int nearestString(double hz) {
    var best = 0;
    var bestAbs = double.infinity;
    for (var i = 0; i < stringMidis.length; i++) {
      final abs = MusicTheory.centsBetween(
        hz,
        MusicTheory.frequencyForMidi(stringMidis[i], 440),
      ).abs();
      if (abs < bestAbs) {
        bestAbs = abs;
        best = i;
      }
    }
    return best;
  }

  final smoother = engine.label == 'Legacy' ? null : CentsSmoother();
  final ema = engine.label == 'Legacy' ? _LegacyEma(0.45) : null;
  final smoothed = <({double endMs, int stringIndex, double? cents})>[];
  var previousString = -1;
  for (final frame in frames) {
    final hz = frame.hz;
    if (hz == null || frame.confidence < 0.6) {
      smoother?.reset();
      ema?.reset();
      previousString = -1;
      smoothed.add((endMs: frame.endMs, stringIndex: -1, cents: null));
      continue;
    }
    final index = nearestString(hz);
    if (index != previousString) {
      smoother?.reset();
      ema?.reset();
      previousString = index;
    }
    final targetHz = MusicTheory.frequencyForMidi(stringMidis[index], 440);
    final raw = MusicTheory.centsBetween(hz, targetHz);
    final value = smoother != null ? smoother.add(raw) : ema!.add(raw);
    smoothed.add((endMs: frame.endMs, stringIndex: index, cents: value));
  }

  double? lockSmoothed(
    double fromMs,
    double toMs,
    int stringIndex,
    double trueCents,
    double tolerance,
  ) {
    // First frame after which the reading stays on [stringIndex] and within
    // [tolerance] of the true deviation for the rest of the segment.
    double? locked;
    for (final sample in smoothed) {
      if (sample.endMs < fromMs) continue;
      if (sample.endMs >= toMs) break;
      final cents = sample.cents;
      final ok =
          cents != null &&
          sample.stringIndex == stringIndex &&
          (cents - trueCents).abs() <= tolerance;
      if (ok) {
        locked ??= sample.endMs - fromMs;
      } else {
        locked = null;
      }
    }
    return locked;
  }

  final onsetSmooth = lockSmoothed(500, 2500, 0, 20, 2);
  final stepSmooth = lockSmoothed(2500, 4500, 0, -15, 2);
  final changeSmooth = lockSmoothed(4500, 6500, 2, 0, 2);
  final inTuneLock = lockSmoothed(4500, 6500, 2, 0, 5);

  String fmt(double? value) => value == null ? 'n/a' : '${value.round()} ms';
  print(
    '  ${engine.label.padRight(8)} '
    'frames every ${engine.hopMs.toStringAsFixed(0)} ms | '
    'raw: onset ${fmt(onsetRaw)}, same-string step ${fmt(stepRaw)}, '
    'string change ${fmt(changeRaw)}',
  );
  print(
    '  ${engine.label.padRight(8)} '
    'smoothed: onset ${fmt(onsetSmooth)}, same-string step ${fmt(stepSmooth)}, '
    'string change ${fmt(changeSmooth)} (in-tune lock ${fmt(inTuneLock)})',
  );
}

double _std(List<double> values) {
  final mean = values.reduce((a, b) => a + b) / values.length;
  var sum = 0.0;
  for (final v in values) {
    sum += (v - mean) * (v - mean);
  }
  return math.sqrt(sum / values.length);
}

double _rmsDelta(List<double> values) {
  var sum = 0.0;
  for (var i = 1; i < values.length; i++) {
    final d = values[i] - values[i - 1];
    sum += d * d;
  }
  return math.sqrt(sum / (values.length - 1));
}

void _stability(
  _Engine engine,
  String name,
  int midi,
  double cents, {
  double noise = 0.03,
}) {
  final seconds = 4.0;
  final target = MusicTheory.frequencyForMidi(midi, 440);
  final played = target * math.pow(2, cents / 1200).toDouble();
  final signal = _tone48(
    played,
    length: (_sr48 * seconds).round(),
    inharmonicity: 5e-5,
    noise: noise,
    seed: midi * 5 + 3,
    fundamentalGain: 0.6,
  );
  final frames = engine.stream(_toPcm16(signal));
  final smoother = engine.label == 'Legacy' ? null : CentsSmoother();
  final ema = engine.label == 'Legacy' ? _LegacyEma(0.45) : null;
  final rawSteady = <double>[];
  final smoothSteady = <double>[];
  final allSmoothed = <double>[];
  for (final frame in frames) {
    final hz = frame.hz;
    if (hz == null || frame.confidence < 0.6) {
      smoother?.reset();
      ema?.reset();
      continue;
    }
    final raw = MusicTheory.centsBetween(hz, target) - cents;
    final smoothed = smoother != null ? smoother.add(raw) : ema!.add(raw);
    allSmoothed.add(smoothed);
    if (frame.endMs >= 600) {
      rawSteady.add(raw);
      smoothSteady.add(smoothed);
    }
  }
  final rawDelta = _rmsDelta(rawSteady);
  final smoothDelta = _rmsDelta(smoothSteady);
  print(
    '  ${engine.label.padRight(8)} $name: '
    'frames=${frames.length}  '
    'raw std=${_std(rawSteady).toStringAsFixed(2)} c  '
    'smoothed std=${_std(smoothSteady).toStringAsFixed(2)} c  '
    'raw dRMS=${rawDelta.toStringAsFixed(2)} c  '
    'smoothed dRMS=${smoothDelta.toStringAsFixed(2)} c/frame',
  );
}

void _throughput(_Engine engine) {
  final target = MusicTheory.frequencyForMidi(40, 440) * 1.015;
  final signal = _tone48(
    target,
    length: _sr48 * 4,
    inharmonicity: 5e-5,
    noise: 0.03,
    seed: 7,
  );
  final packets = _packets(_toPcm16(signal));
  var bestMs = double.infinity;
  var frames = 0;
  for (var run = 0; run < 3; run++) {
    frames = 0;
    final stopwatch = Stopwatch()..start();
    if (engine.label == 'Legacy') {
      final joined = Uint8List.fromList(packets.expand((p) => p).toList());
      for (final window in _legacyWindows(joined)) {
        engine.detect(window);
        frames++;
      }
    } else {
      final windows = PcmPitchWindows(
        factor: 6,
        windowSize: engine.windowSize,
        hopSize: engine.hopSize,
      );
      for (final packet in packets) {
        for (final window in windows.add(packet)) {
          engine.detect(window);
          frames++;
        }
      }
    }
    stopwatch.stop();
    final ms = stopwatch.elapsedMicroseconds / 1000;
    if (ms < bestMs) bestMs = ms;
  }
  final audioMs = packets.length * 20.0;
  print(
    '  ${engine.label.padRight(8)} decode+filter+window+detect 4.0 s of audio: '
    '${bestMs.toStringAsFixed(0)} ms wall '
    '(${(audioMs / bestMs).toStringAsFixed(0)}x real time, '
    '${(frames / 4000 * 1000).round()} frames/s)',
  );
}

void main() {
  final engines = [_Engine.legacy(), _Engine.current()];

  print('== 1. Accuracy: clean 8 kHz 4-harmonic sweep, MIDI 23–64, ±45 c ==');
  for (final engine in engines) {
    _accuracyClean(engine);
  }

  print('\n== 2. Accuracy: full 48 kHz → 8 kHz pipeline, MIDI 23–64 ==');
  for (final engine in engines) {
    _accuracyRealistic(
      engine,
      name: 'clean harmonics      ',
      inharmonicity: 0,
      noise: 0,
    );
    _accuracyRealistic(
      engine,
      name: 'pluck b=5e-5, n=.03  ',
      inharmonicity: 5e-5,
      noise: 0.03,
    );
    _accuracyRealistic(
      engine,
      name: 'noisy b=1e-4, n=.06  ',
      inharmonicity: 1e-4,
      noise: 0.06,
    );
  }

  print('\n== 3. Detector cost ==');
  for (final engine in engines) {
    _speed(engine);
  }

  print(
    '\n== 4. Latency: silence → E2 +20c (0.5 s) → E2 -15c (2.5 s) → '
    'D3 (4.5 s) → silence (6.5 s) ==',
  );
  for (final engine in engines) {
    _latency(engine);
  }

  print('\n== 5. Stability: steady note with noise 0.20 (after 600 ms) ==');
  for (final engine in engines) {
    _stability(engine, 'E2 +3c', 40, 3, noise: 0.2);
    _stability(engine, 'E4  0c', 64, 0, noise: 0.2);
  }

  print('\n== 6. Streaming throughput (20 ms recorder packets, best of 3) ==');
  for (final engine in engines) {
    _throughput(engine);
  }
}
