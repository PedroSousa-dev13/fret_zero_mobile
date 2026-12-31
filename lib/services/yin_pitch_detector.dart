import 'dart:math' as math;
import 'dart:typed_data';

/// Result of one YIN analysis frame.
class PitchDetection {
  const PitchDetection({required this.frequencyHz, required this.confidence});

  final double frequencyHz;

  /// 1 − cumulative-mean-normalized difference at the chosen period.
  /// Clean periodic tones score ≳ 0.9; noisy/aperiodic frames score low.
  final double confidence;
}

/// YIN fundamental-frequency estimator (de Cheveigné & Kawahara, 2002).
///
/// Pure Dart, intended for the downsampled (~8 kHz) band-limited stream: the
/// lag search (28–400 Hz) covers every preset string from B0 (~30.9 Hz)
/// to E4 (~329.6 Hz) with room for sharp detunes. The difference function is
/// evaluated lazily and the scan stops at the first qualifying dip, so high
/// notes only pay for the lags they need. Parabolic interpolation is applied
/// to the raw difference function, whose extremum is far less biased than
/// the normalized curve, giving sub-sample period accuracy.
class YinPitchDetector {
  static const defaultMinHz = 28.0;
  static const defaultMaxHz = 400.0;

  YinPitchDetector({
    required this.sampleRate,
    this.minFrequency = defaultMinHz,
    this.maxFrequency = defaultMaxHz,
    this.threshold = 0.15,
    this.minRms = 0.0015,
  });

  final int sampleRate;
  final double minFrequency;
  final double maxFrequency;

  /// Absolute-threshold on the CMNDF for period selection.
  final double threshold;

  /// Frames quieter than this RMS are treated as silence.
  ///
  /// Measured after the 700 Hz analysis low-pass, which removes most of a
  /// pluck's energy: 0.0015 lets quiet, weak-fundamental plucks through while
  /// staying above typical microphone self-noise and low-frequency rumble.
  final double minRms;

  /// Returns null for silence or clearly aperiodic frames.
  PitchDetection? detect(Float32List samples) {
    if (samples.isEmpty) return null;

    var squareSum = 0.0;
    for (final sample in samples) {
      squareSum += sample * sample;
    }
    final rms = math.sqrt(squareSum / samples.length);
    if (rms < minRms) return null;

    final maxTau = sampleRate ~/ minFrequency;
    final minTau = math.max(2, sampleRate ~/ maxFrequency);
    final window = samples.length - maxTau;
    if (window <= 0 || maxTau <= minTau) return null;

    // Difference function d(tau) = Σ (x[j] − x[j+tau])² and the cumulative
    // mean normalized difference d′(tau), evaluated lazily in one pass. The
    // scan can stop as soon as the first dip below [threshold] has been
    // descended to its local minimum; lags beyond it are never computed.
    final difference = Float64List(maxTau + 1);
    final cmndf = Float64List(maxTau + 1);
    cmndf[0] = 1;
    var runningSum = 0.0;
    var tau = 1;
    var dipped = false;
    for (; tau <= maxTau; tau++) {
      final sum = _differenceAt(samples, window, tau);
      difference[tau] = sum;
      runningSum += sum;
      final value = runningSum == 0 ? 1.0 : sum * tau / runningSum;
      cmndf[tau] = value;
      if (tau >= minTau && value < threshold) {
        dipped = true;
        break;
      }
    }

    var chosenTau = 0;
    if (dipped) {
      // Walk down to the local minimum of the first qualifying dip.
      while (tau < maxTau) {
        final next = tau + 1;
        final sum = _differenceAt(samples, window, next);
        difference[next] = sum;
        runningSum += sum;
        final value = runningSum == 0 ? 1.0 : sum * next / runningSum;
        cmndf[next] = value;
        if (value >= cmndf[tau]) break;
        tau = next;
      }
      chosenTau = tau;
    } else {
      // Fall back to the global minimum; reject if still aperiodic.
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

    // Subharmonic correction: noise can lift the normalized difference at
    // the true period just above [threshold], so the first qualifying dip
    // lands on a multiple of the period (an octave or twelfth below the
    // played note) even though the true dip is still nearly as deep. Prefer
    // the shortest submultiple whose dip is within a small margin of the
    // chosen one. Only a few lags are inspected, and only for notes low
    // enough to have submultiples inside the search range.
    final chosenValue = cmndf[chosenTau];
    if (chosenTau >= 2 * minTau) {
      final limit = math.min(0.35, chosenValue + 0.15);
      for (var k = chosenTau ~/ minTau; k >= 2; k--) {
        final candidate = (chosenTau / k).round();
        if (candidate < minTau) continue;
        final radius = math.max(2, (candidate * 0.05).round());
        final start = math.max(minTau, candidate - radius);
        final end = math.min(chosenTau - 1, candidate + radius);
        var bestTau = -1;
        var bestValue = double.infinity;
        for (var t = start; t <= end; t++) {
          if (cmndf[t] < bestValue) {
            bestValue = cmndf[t];
            bestTau = t;
          }
        }
        if (bestTau >= 0 && bestValue <= limit) {
          chosenTau = bestTau;
          break;
        }
      }
    }

    // Parabolic interpolation on the raw difference function: its dip is
    // symmetric around a true period, unlike the normalized curve, so the
    // sub-sample estimate is markedly less biased.
    var shift = 0.0;
    if (chosenTau > 0 && chosenTau < maxTau) {
      final s0 = difference[chosenTau - 1];
      final s1 = difference[chosenTau];
      final s2 = difference[chosenTau + 1];
      final denominator = s0 - 2 * s1 + s2;
      if (denominator != 0) {
        shift = 0.5 * (s0 - s2) / denominator;
        shift = shift.clamp(-1, 1).toDouble();
      }
    }

    final estimatedTau = chosenTau + shift;
    if (estimatedTau <= 0) return null;
    final confidence = (1 - cmndf[chosenTau]).clamp(0, 1).toDouble();
    return PitchDetection(
      frequencyHz: sampleRate / estimatedTau,
      confidence: confidence,
    );
  }

  static double _differenceAt(Float32List samples, int window, int tau) {
    var sum = 0.0;
    for (var j = 0; j < window; j++) {
      final diff = samples[j] - samples[j + tau];
      sum += diff * diff;
    }
    return sum;
  }
}
