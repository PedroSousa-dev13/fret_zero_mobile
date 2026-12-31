import 'dart:math' as math;
import 'dart:typed_data';

import 'package:afinador/models/music_theory.dart';
import 'package:afinador/models/pitch_reading.dart';
import 'package:afinador/services/dsp.dart';
import 'package:afinador/services/pitch_noise_gate.dart';
import 'package:afinador/services/tuner_feedback.dart';
import 'package:afinador/state/tuner_controller.dart';

import 'decaying_pluck.dart';

/// Window, hop and decimation used by the real microphone pipeline.
const int relayDecimation = 6;
const int relayWindowSize = 1024;
const int relayHopSize = 256;
const int relayAnalysisRate = 8000;

/// Standard-E string index for each open-string MIDI number.
const Map<int, int> standardStringIndex = <int, int>{
  40: 0,
  45: 1,
  50: 2,
  55: 3,
  59: 4,
  64: 5,
};

class _RelayFeedback implements TunerFeedback {
  int chimes = 0;

  @override
  void onInTune({required bool haptics, required bool sound}) {
    chimes++;
  }

  @override
  void dispose() {}
}

/// One frame after the gate and controller, with the needle error in cents
/// relative to the played note when [RelayResult.expectedMidi] is set.
class RelayFrame {
  const RelayFrame({
    required this.index,
    required this.time,
    required this.active,
    required this.cents,
    required this.state,
    required this.stringIndex,
    required this.errorCents,
    required this.gateConfidence,
    required this.gateFrequencyHz,
  });

  final int index;
  final double time;
  final bool active;
  final double? cents;
  final TunerState state;
  final int? stringIndex;
  final double? errorCents;
  final double gateConfidence;
  final double? gateFrequencyHz;
}

/// Result of feeding one 48 kHz buffer through windows → gate → controller.
class RelayResult {
  RelayResult({
    required this.frames,
    required this.chimes,
    required this.expectedMidi,
    required this.expectedStringIndex,
  });

  final List<RelayFrame> frames;
  final int chimes;
  final int? expectedMidi;
  final int? expectedStringIndex;

  Iterable<RelayFrame> get activeFrames =>
      frames.where((frame) => frame.active);

  int get activeCount => activeFrames.length;

  /// Number of transitions into or out of an active reading.
  int get transitions {
    var count = 0;
    var wasActive = false;
    for (final frame in frames) {
      if (frame.active != wasActive) count++;
      wasActive = frame.active;
    }
    return count;
  }

  /// String indices that showed an active reading.
  Set<int> get strings => <int>{
    for (final frame in activeFrames)
      if (frame.stringIndex != null) frame.stringIndex!,
  };

  /// Active frames on the wrong string or more than 60 cents off the note.
  int get wrongFrames {
    final expected = expectedStringIndex;
    if (expected == null) return 0;
    return activeFrames
        .where(
          (frame) =>
              frame.stringIndex != expected ||
              (frame.errorCents?.abs() ?? 0) > 60,
        )
        .length;
  }

  double get maxErrorCents => activeFrames.fold(
    0.0,
    (worst, frame) => math.max(worst, frame.errorCents?.abs() ?? 0),
  );

  double get maxStepCents {
    var worst = 0.0;
    double? previous;
    for (final frame in frames) {
      if (!frame.active || frame.cents == null) {
        previous = null;
        continue;
      }
      if (previous != null) {
        worst = math.max(worst, (frame.cents! - previous).abs());
      }
      previous = frame.cents;
    }
    return worst;
  }

  double? get firstActiveTime =>
      activeFrames.isEmpty ? null : activeFrames.first.time;

  double? get lastActiveTime =>
      activeFrames.isEmpty ? null : activeFrames.last.time;
}

/// Splits a 48 kHz buffer into 8 kHz analysis windows exactly like
/// [AudioPitchSource] does.
List<Float32List> relayWindows(
  Float32List samples, {
  int factor = relayDecimation,
  int windowSize = relayWindowSize,
  int hopSize = relayHopSize,
}) => PcmPitchWindows(
  factor: factor,
  windowSize: windowSize,
  hopSize: hopSize,
).add(pcm16Bytes(samples)).toList();

/// Feeds [samples] through the production window pipeline, [PitchNoiseGate]
/// and a fresh [TunerController], recording every frame.
RelayResult relayThroughGate(
  Float32List samples, {
  int? expectedMidi,
  bool singleString = false,
}) {
  final windows = relayWindows(samples);
  final gate = PitchNoiseGate(sampleRate: relayAnalysisRate);
  final feedback = _RelayFeedback();
  final controller = TunerController(feedback: feedback);
  if (singleString) {
    controller.addCustomTuning(
      name: 'Single',
      stringMidis: <int>[expectedMidi!],
      isBass: true,
    );
  }
  final frames = <RelayFrame>[];
  try {
    for (var i = 0; i < windows.length; i++) {
      final frame = gate.process(windows[i], timestamp: DateTime(2026));
      controller.handleFrame(frame);
      final stringIndex = controller.resolvedStringIndex;
      double? errorCents;
      if (expectedMidi != null &&
          stringIndex != null &&
          controller.cents != null) {
        final targetMidi = controller.activeTuning.stringMidis[stringIndex];
        errorCents =
            controller.cents! +
            MusicTheory.centsBetween(
              MusicTheory.frequencyForMidi(expectedMidi, 440),
              MusicTheory.frequencyForMidi(targetMidi, 440),
            );
      }
      frames.add(
        RelayFrame(
          index: i,
          time: (i * relayHopSize + relayWindowSize) / relayAnalysisRate,
          active: controller.cents != null,
          cents: controller.cents,
          state: controller.state,
          stringIndex: stringIndex,
          errorCents: errorCents,
          gateConfidence: frame.confidence,
          gateFrequencyHz: frame.frequencyHz,
        ),
      );
    }
  } finally {
    controller.dispose();
  }
  return RelayResult(
    frames: frames,
    chimes: feedback.chimes,
    expectedMidi: expectedMidi,
    expectedStringIndex: singleString ? 0 : standardStringIndex[expectedMidi],
  );
}
