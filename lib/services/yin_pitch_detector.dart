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
/// Pure Dart, intended for the downsampled (~8 kHz) stream: the octave
/// search (28–400 Hz) covers every preset string from B0 (~30.9 Hz)
/// to E4 (~329.6 Hz) with room for sharp detunes. Parabolic interpolation
/// of the cumulative mean normalized difference function gives sub-sample
/// period accuracy (well under a cent on steady tones).
class YinPitchDetector {
  static const defaultMinHz = 28.0;
  static const defaultMaxHz = 400.0;

  YinPitchDetector({
    required this.sampleRate,
    this.minFrequency = defaultMinHz,
    this.maxFrequency = defaultMaxHz,
    this.threshold = 0.15,
    this.minRms = 0.008,
  });

  final int sampleRate;
  final double minFrequency;
  final double maxFrequency;

  /// Absolute-threshold on the CMNDF for period selection.
  final double threshold;

  /// Frames quieter than this RMS are treated as silence.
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

    // Difference function d(tau) = Σ (x[j] − x[j+tau])².
    final difference = Float64List(maxTau + 1);
    for (var tau = 1; tau <= maxTau; tau++) {
      var sum = 0.0;
      for (var j = 0; j < window; j++) {
        final diff = samples[j] - samples[j + tau];
        sum += diff * diff;
      }
      difference[tau] = sum;
    }

    // Cumulative mean normalized difference function d′(tau).
    final cmndf = Float64List(maxTau + 1);
    cmndf[0] = 1;
    var runningSum = 0.0;
    for (var tau = 1; tau <= maxTau; tau++) {
      runningSum += difference[tau];
      cmndf[tau] = runningSum == 0 ? 1 : difference[tau] * tau / runningSum;
    }

    // Absolute threshold: first tau below threshold, then local minimum.
    var tau = minTau;
    var found = false;
    while (tau <= maxTau) {
      if (cmndf[tau] < threshold) {
        found = true;
        break;
      }
      tau++;
    }

    final int chosenTau;
    if (found) {
      while (tau + 1 <= maxTau && cmndf[tau + 1] < cmndf[tau]) {
        tau++;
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

    // Parabolic interpolation around the chosen period.
    var shift = 0.0;
    if (chosenTau > 0 && chosenTau < maxTau) {
      final s0 = cmndf[chosenTau - 1];
      final s1 = cmndf[chosenTau];
      final s2 = cmndf[chosenTau + 1];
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
}
