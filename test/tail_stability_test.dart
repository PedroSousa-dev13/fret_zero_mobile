import 'dart:math' as math;

import 'package:afinador/models/music_theory.dart';
import 'package:afinador/models/pitch_reading.dart';
import 'package:afinador/services/dsp.dart';
import 'package:afinador/services/yin_pitch_detector.dart';
import 'package:afinador/state/tuner_controller.dart';
import 'package:flutter_test/flutter_test.dart';

import 'support/decaying_pluck.dart';

void main() {
  final detector = YinPitchDetector(sampleRate: 8000);
  PcmPitchWindows pipeline() =>
      PcmPitchWindows(factor: 6, windowSize: 1024, hopSize: 256);

  test(
    'decaying noisy plucks keep their string and stop cleanly without flicker',
    () {
      // Standard-E string indices for the Auto-mode cases.
      const standard = {40: 0, 45: 1, 50: 2, 55: 3, 59: 4, 64: 5};
      // (midi, detune cents, noise seed). B0 has no slot in standard E, so
      // it runs in a single-string custom tuning; everything else runs in
      // stock Auto mode and must never flip to a neighbour string.
      const cases = <(int, double, int)>[
        (23, 0, 2),
        (23, 12, 3),
        (40, 0, 2),
        (40, 12, 3),
        (45, -12, 1),
        (45, 0, 2),
        (50, -12, 1),
        (50, 12, 3),
        (55, 0, 2),
        (59, -12, 1),
        (64, 0, 2),
        (64, 12, 3),
      ];

      var rawLateTailOutliers = 0;
      var totalActiveFrames = 0;

      for (final (midi, offsetCents, seed) in cases) {
        final reason = 'MIDI $midi seed $seed';
        final played =
            MusicTheory.frequencyForMidi(midi, 440) *
            math.pow(2, offsetCents / 1200).toDouble();
        final controller = TunerController();
        addTearDown(controller.dispose);
        if (midi == 23) {
          controller.addCustomTuning(
            name: 'B0',
            stringMidis: const [23],
            isBass: true,
          );
        }
        final expectedIndex = midi == 23 ? 0 : standard[midi]!;
        final windows = pipeline()
            .add(
              pcm16Bytes(
                decayingPluck48(
                  frequencyHz: played,
                  seconds: 7,
                  onsetRms: 0.09,
                  decaySeconds: 1.8,
                  noise: 0.02,
                  seed: seed,
                ),
              ),
            )
            .toList();

        var wasActive = false;
        var transitions = 0;
        var activeFrames = 0;
        double? previousCents;
        var maxError = 0.0;
        var maxJump = 0.0;

        for (var i = 0; i < windows.length; i++) {
          final window = windows[i];
          final level = rmsLevel(window);
          final detection = detector.detect(window);
          if (level < 0.004 &&
              detection != null &&
              detection.confidence >= 0.6) {
            final rawError = MusicTheory.centsBetween(
              detection.frequencyHz,
              played,
            ).abs();
            if (rawError > 500) rawLateTailOutliers++;
          }
          controller.handleFrame(
            PitchFrame(
              frequencyHz: detection?.frequencyHz,
              confidence: detection?.confidence ?? 0,
              level: level,
              timestamp: DateTime(2026),
            ),
          );

          final active = controller.cents != null;
          if (active != wasActive) transitions++;
          wasActive = active;
          if (!active) {
            previousCents = null;
            expect(controller.state, TunerState.noSignal, reason: reason);
            expect(controller.resolvedStringIndex, isNull, reason: reason);
            continue;
          }

          activeFrames++;
          expect(
            controller.resolvedStringIndex,
            expectedIndex,
            reason: '$reason window $i',
          );
          final targetMidi = controller
              .activeTuning
              .stringMidis[controller.resolvedStringIndex!];
          final error =
              (controller.cents! +
                      MusicTheory.centsBetween(
                        MusicTheory.frequencyForMidi(targetMidi, 440),
                        played,
                      ))
                  .abs();
          maxError = math.max(maxError, error);
          if (previousCents != null) {
            maxJump = math.max(maxJump, (controller.cents! - previousCents).abs());
          }
          previousCents = controller.cents;
        }

        // One transition into a reading and one clean stop back to silence:
        // no re-acquisition bursts or flicker at the end of the tail.
        expect(transitions, 2, reason: '$reason transitions');
        expect(controller.state, TunerState.noSignal, reason: reason);
        expect(controller.cents, isNull, reason: reason);
        expect(controller.resolvedStringIndex, isNull, reason: reason);
        expect(activeFrames, greaterThan(100), reason: reason);
        // The played note is at most ±12 c from its target, so a reading
        // within 35 c of the played pitch stays within ~23 c of the string's
        // true deviation; octave jumps would show up as >1000 c errors.
        expect(maxError, lessThan(35), reason: '$reason maxError $maxError');
        expect(maxJump, lessThan(45), reason: '$reason maxJump $maxJump');
        totalActiveFrames += activeFrames;
      }

      // The raw detector still emits a few octave guesses in the deepest
      // noise; the regression scenario must include them so the controller
      // is proven to keep them off the gauge.
      expect(rawLateTailOutliers, greaterThan(0));
      expect(totalActiveFrames, greaterThan(1500));
    },
  );
}
