import 'dart:math' as math;

import 'package:afinador/models/music_theory.dart';
import 'package:afinador/models/pitch_reading.dart';
import 'package:afinador/services/dsp.dart';
import 'package:afinador/services/tuner_feedback.dart';
import 'package:afinador/services/yin_pitch_detector.dart';
import 'package:afinador/state/tuner_controller.dart';
import 'package:flutter_test/flutter_test.dart';

import 'support/decaying_pluck.dart';

/// Standard-E string index for each open-string MIDI number.
const Map<int, int> _standardStringIndex = {
  40: 0,
  45: 1,
  50: 2,
  55: 3,
  59: 4,
  64: 5,
};

class _FakeFeedback implements TunerFeedback {
  int inTuneCalls = 0;

  @override
  void onInTune({required bool haptics, required bool sound}) {
    inTuneCalls++;
  }

  @override
  void dispose() {}
}

class _FrameLog {
  const _FrameLog({
    required this.time,
    required this.level,
    required this.rawValid,
    required this.rawConfidence,
    required this.rawFrequencyHz,
    required this.active,
    required this.cents,
    required this.state,
    required this.stringIndex,
  });

  final double time;
  final double level;
  final bool rawValid;
  final double rawConfidence;
  final double? rawFrequencyHz;
  final bool active;
  final double? cents;
  final TunerState state;
  final int? stringIndex;
}

class _PluckRun {
  _PluckRun({
    required this.spec,
    required this.logs,
    required this.chimes,
    required this.expectedStringIndex,
  });

  final DecayingPluckSpec spec;
  final List<_FrameLog> logs;
  final int chimes;
  final int expectedStringIndex;

  List<_FrameLog> get activeLogs => logs.where((log) => log.active).toList();

  /// Number of transitions into or out of an active reading.
  int get transitions {
    var count = 0;
    var wasActive = false;
    for (final log in logs) {
      if (log.active != wasActive) count++;
      wasActive = log.active;
    }
    return count;
  }
}

_PluckRun _simulate(DecayingPluckSpec spec) {
  final detector = YinPitchDetector(sampleRate: 8000);
  final pipeline = PcmPitchWindows(factor: 6, windowSize: 1024, hopSize: 256);
  final feedback = _FakeFeedback();
  final controller = TunerController(feedback: feedback);
  if (spec.singleString) {
    controller.addCustomTuning(
      name: 'Single',
      stringMidis: [spec.midi],
      isBass: true,
    );
  }
  final windows = pipeline.add(pcm16Bytes(spec.render())).toList();
  final logs = <_FrameLog>[];
  try {
    for (var i = 0; i < windows.length; i++) {
      final window = windows[i];
      final level = rmsLevel(window);
      final detection = detector.detect(window);
      final rawValid =
          detection != null &&
          detection.confidence >= controller.settings.minConfidence;
      controller.handleFrame(
        PitchFrame(
          frequencyHz: detection?.frequencyHz,
          confidence: detection?.confidence ?? 0,
          level: level,
          timestamp: DateTime(2026),
        ),
      );
      logs.add(
        _FrameLog(
          time: (i * 256 + 1024) / 8000.0,
          level: level,
          rawValid: rawValid,
          rawConfidence: detection?.confidence ?? 0,
          rawFrequencyHz: detection?.frequencyHz,
          active: controller.cents != null,
          cents: controller.cents,
          state: controller.state,
          stringIndex: controller.resolvedStringIndex,
        ),
      );
    }
    return _PluckRun(
      spec: spec,
      logs: logs,
      chimes: feedback.inTuneCalls,
      expectedStringIndex: spec.singleString
          ? 0
          : _standardStringIndex[spec.midi]!,
    );
  } finally {
    controller.dispose();
  }
}

String _label(DecayingPluckSpec spec) {
  final bend = spec.glideSeconds > 0
      ? '${spec.startCents.round()}->${spec.endCents.round()} over '
            '${spec.glideSeconds}s'
      : '${spec.endCents.round()}c';
  return 'MIDI ${spec.midi} $bend seed ${spec.seed}';
}

/// Shared tail contract: one reading, one target string, no lock drop while
/// the reading is active, and one clean stop back to silence.
void _expectSingleCleanReading(_PluckRun run, {required int minActiveFrames}) {
  final label = _label(run.spec);
  expect(run.transitions, 2, reason: '$label: one start and one clean stop');
  final active = run.activeLogs;
  expect(active.length, greaterThan(minActiveFrames), reason: label);
  for (final log in active) {
    expect(
      log.stringIndex,
      run.expectedStringIndex,
      reason: '$label: wrong string at t=${log.time}',
    );
  }
  final first = run.logs.indexWhere((log) => log.active);
  final last = run.logs.lastIndexWhere((log) => log.active);
  expect(first, greaterThanOrEqualTo(0), reason: label);
  for (var i = first; i <= last; i++) {
    expect(
      run.logs[i].active,
      isTrue,
      reason: '$label: lock dropped at t=${run.logs[i].time}',
    );
  }
  final end = run.logs.last;
  expect(end.active, isFalse, reason: '$label: reading never stopped');
  expect(end.state, TunerState.noSignal, reason: label);
  expect(end.cents, isNull, reason: label);
  expect(end.stringIndex, isNull, reason: label);
}

void main() {
  test(
    'decaying noisy plucks keep their string and stop cleanly without flicker',
    () {
      // Standard-E string indices for the Auto-mode cases.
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
        final spec = DecayingPluckSpec(
          midi: midi,
          seconds: 7,
          endCents: offsetCents,
          seed: seed,
          singleString: midi == 23,
        );
        final label = _label(spec);
        final run = _simulate(spec);
        _expectSingleCleanReading(run, minActiveFrames: 100);

        final played =
            MusicTheory.frequencyForMidi(midi, 440) *
            math.pow(2, offsetCents / 1200).toDouble();
        double? previousCents;
        var maxError = 0.0;
        var maxJump = 0.0;
        for (final log in run.logs) {
          if (!log.active) {
            previousCents = null;
            continue;
          }
          final rawFrequency = log.rawFrequencyHz;
          if (log.level < 0.004 &&
              log.rawValid &&
              rawFrequency != null &&
              MusicTheory.centsBetween(rawFrequency, played).abs() > 500) {
            rawLateTailOutliers++;
          }
          final targetMidi = run.spec.midi;
          final error =
              (log.cents! +
                      MusicTheory.centsBetween(
                        MusicTheory.frequencyForMidi(targetMidi, 440),
                        played,
                      ))
                  .abs();
          maxError = math.max(maxError, error);
          if (previousCents != null) {
            maxJump = math.max(maxJump, (log.cents! - previousCents).abs());
          }
          previousCents = log.cents;
        }

        // The played note is at most ±12 c from its target, so a reading
        // within 35 c of the played pitch stays within ~23 c of the string's
        // true deviation; octave jumps would show up as >1000 c errors.
        expect(maxError, lessThan(35), reason: '$label maxError $maxError');
        expect(maxJump, lessThan(45), reason: '$label maxJump $maxJump');
        if (offsetCents == 0) {
          expect(run.chimes, 1, reason: '$label chimes once in tune');
        }
        totalActiveFrames += run.activeLogs.length;
      }

      // The raw detector still emits a few octave guesses in the deepest
      // noise; the regression scenario must include them so the controller
      // is proven to keep them off the gauge.
      expect(rawLateTailOutliers, greaterThan(0));
      expect(totalActiveFrames, greaterThan(1500));
    },
  );

  test('detuned-to-in-tune glides converge with bounded lag and hold tune', () {
    final specs = <DecayingPluckSpec>[
      const DecayingPluckSpec(
        midi: 40,
        seconds: 8,
        startCents: 30,
        endCents: 0,
        glideSeconds: 3,
        onsetRms: 0.07,
        decaySeconds: 2,
        noise: 0.035,
        seed: 31,
        fundAmp: 0.25,
      ),
      const DecayingPluckSpec(
        midi: 45,
        seconds: 8,
        startCents: 30,
        endCents: 0,
        glideSeconds: 3,
        onsetRms: 0.07,
        decaySeconds: 2,
        noise: 0.04,
        seed: 32,
        fundAmp: 0.25,
      ),
      const DecayingPluckSpec(
        midi: 50,
        seconds: 8,
        startCents: 30,
        endCents: 0,
        glideSeconds: 3,
        onsetRms: 0.06,
        decaySeconds: 2,
        noise: 0.035,
        seed: 34,
        fundAmp: 0.3,
      ),
      const DecayingPluckSpec(
        midi: 45,
        seconds: 7,
        startCents: -30,
        endCents: 0,
        glideSeconds: 3.5,
        onsetRms: 0.05,
        decaySeconds: 2,
        noise: 0.035,
        seed: 22,
      ),
      const DecayingPluckSpec(
        midi: 64,
        seconds: 7,
        startCents: -25,
        endCents: 0,
        glideSeconds: 2.5,
        onsetRms: 0.05,
        noise: 0.03,
        seed: 24,
      ),
    ];

    for (final spec in specs) {
      final label = _label(spec);
      final run = _simulate(spec);
      _expectSingleCleanReading(run, minActiveFrames: 100);

      var glideErrors = 0.0;
      var glideFrames = 0;
      var glideMax = 0.0;
      var settledFrames = 0;
      for (final log in run.activeLogs) {
        final truth = spec.centsAt(log.time);
        final trackingError = (log.cents! - truth).abs();
        if (log.time >= 0.3 && log.time <= spec.glideEndSeconds) {
          glideErrors += trackingError;
          glideFrames++;
          glideMax = math.max(glideMax, trackingError);
        }
        // After the bend finishes (and a quarter-second for the physical
        // window lag), the needle must sit inside the in-tune window and stay
        // there until the note stops.
        if (log.time >= spec.glideEndSeconds + 0.25) {
          settledFrames++;
          final targetError = (log.cents! - spec.endCents).abs();
          expect(
            targetError,
            lessThanOrEqualTo(5.0),
            reason: '$label: settled error $targetError at t=${log.time}',
          );
          expect(
            log.state,
            TunerState.inTune,
            reason: '$label: left in-tune at t=${log.time}',
          );
        }
      }
      expect(glideFrames, greaterThan(20), reason: label);
      expect(glideMax, lessThanOrEqualTo(8.0), reason: '$label lag $glideMax');
      expect(
        glideErrors / glideFrames,
        lessThanOrEqualTo(5.0),
        reason: '$label mean lag',
      );
      expect(settledFrames, greaterThan(15), reason: '$label settled tail');
      expect(run.chimes, 1, reason: '$label chimes once');
    }
  });

  test('weak-fundamental plucks reach and hold the target with one chime', () {
    final specs = <DecayingPluckSpec>[
      const DecayingPluckSpec(
        midi: 40,
        seconds: 8,
        endCents: 0,
        onsetRms: 0.07,
        decaySeconds: 2,
        noise: 0.035,
        seed: 35,
        fundAmp: 0.25,
      ),
      const DecayingPluckSpec(
        midi: 45,
        seconds: 8,
        endCents: -15,
        onsetRms: 0.07,
        decaySeconds: 2,
        noise: 0.04,
        seed: 36,
        fundAmp: 0.25,
      ),
    ];

    for (final spec in specs) {
      final label = _label(spec);
      final run = _simulate(spec);
      _expectSingleCleanReading(run, minActiveFrames: 100);

      // The weak fundamental makes the detector confidence fall through the
      // damped range before the tail drops out.
      expect(
        run.logs.any((log) => log.rawValid && log.rawConfidence < 0.9),
        isTrue,
        reason: '$label must exercise damped frames',
      );

      final inTuneNote = spec.endCents.abs() <= 5;
      for (final log in run.activeLogs) {
        final targetError = (log.cents! - spec.endCents).abs();
        expect(
          targetError,
          lessThanOrEqualTo(5.0),
          reason: '$label error $targetError at t=${log.time}',
        );
        // A note played at 0 c is in tune and chimes; the -15 c case must
        // track its detune accurately and stay out of tune.
        expect(
          log.state,
          inTuneNote ? TunerState.inTune : TunerState.outOfTune,
          reason: '$label state at t=${log.time}',
        );
      }
      final lastActive = run.activeLogs.last;
      expect((lastActive.cents! - spec.endCents).abs(), lessThanOrEqualTo(5.0));
      expect(run.chimes, inTuneNote ? 1 : 0, reason: '$label chimes');
    }
  });

  test('quiet starts acquire weakly, reach tune before stopping once', () {
    final specs = <DecayingPluckSpec>[
      const DecayingPluckSpec(
        midi: 40,
        seconds: 8,
        startCents: 30,
        endCents: 0,
        glideSeconds: 3,
        onsetRms: 0.04,
        decaySeconds: 2,
        noise: 0.03,
        seed: 61,
        fundAmp: 0.25,
      ),
      const DecayingPluckSpec(
        midi: 50,
        seconds: 8,
        startCents: 30,
        endCents: 0,
        glideSeconds: 3,
        onsetRms: 0.04,
        decaySeconds: 1.8,
        noise: 0.03,
        seed: 63,
        fundAmp: 0.3,
      ),
      const DecayingPluckSpec(
        midi: 40,
        seconds: 8,
        endCents: 0,
        onsetRms: 0.045,
        decaySeconds: 2,
        noise: 0.03,
        seed: 64,
        fundAmp: 0.3,
      ),
    ];

    for (final spec in specs) {
      final label = _label(spec);
      final run = _simulate(spec);
      _expectSingleCleanReading(run, minActiveFrames: 70);

      expect(
        run.logs.any((log) => log.rawValid && log.rawConfidence < 0.9),
        isTrue,
        reason: '$label must exercise weak frames',
      );

      var settledFrames = 0;
      for (final log in run.activeLogs) {
        final truth = spec.centsAt(log.time);
        final trackingError = (log.cents! - truth).abs();
        if (log.time >= 0.3) {
          expect(
            trackingError,
            lessThanOrEqualTo(8.0),
            reason: '$label: lag $trackingError at t=${log.time}',
          );
        }
        if (log.time >= spec.glideEndSeconds) {
          settledFrames++;
          // Once at pitch the reading stays inside the hysteresis band (5 c
          // window + 3 c release margin), even as the quiet tail fades.
          expect(
            (log.cents! - spec.endCents).abs(),
            lessThanOrEqualTo(8.0),
            reason: '$label: drift at t=${log.time}',
          );
          expect(
            log.state,
            TunerState.inTune,
            reason: '$label: left in-tune at t=${log.time}',
          );
        }
      }
      expect(settledFrames, greaterThan(3), reason: '$label settled tail');
      final lastActive = run.activeLogs.last;
      expect(
        (lastActive.cents! - spec.endCents).abs(),
        lessThanOrEqualTo(5.0),
        reason: '$label final reading',
      );
      expect(lastActive.state, TunerState.inTune, reason: label);
      expect(run.chimes, 1, reason: '$label chimes once');
    }
  });

  test('peg turns converge and hold the target as the note decays', () {
    final specs = <DecayingPluckSpec>[
      const DecayingPluckSpec(
        midi: 40,
        seconds: 8,
        startCents: 40,
        endCents: 0,
        glideStartSeconds: 2,
        glideSeconds: 1,
        onsetRms: 0.07,
        decaySeconds: 2.2,
        noise: 0.03,
        seed: 67,
      ),
      const DecayingPluckSpec(
        midi: 40,
        seconds: 7,
        startCents: 25,
        endCents: 0,
        glideStartSeconds: 1.8,
        glideSeconds: 1.2,
        noise: 0.025,
        seed: 51,
      ),
      const DecayingPluckSpec(
        midi: 40,
        seconds: 8,
        startCents: 25,
        endCents: 0,
        glideStartSeconds: 1.8,
        glideSeconds: 1.2,
        onsetRms: 0.05,
        decaySeconds: 2.4,
        noise: 0.035,
        seed: 65,
        fundAmp: 0.3,
      ),
    ];

    for (final spec in specs) {
      final label = _label(spec);
      final run = _simulate(spec);
      _expectSingleCleanReading(run, minActiveFrames: 100);

      var turnMax = 0.0;
      var settledErrors = 0.0;
      var settledFrames = 0;
      var settledInTune = 0;
      for (final log in run.activeLogs) {
        final truth = spec.centsAt(log.time);
        final trackingError = (log.cents! - truth).abs();
        if (log.time >= 0.3 && log.time <= spec.glideEndSeconds) {
          turnMax = math.max(turnMax, trackingError);
        }
        if (log.time >= spec.glideEndSeconds + 0.5) {
          final settledError = (log.cents! - spec.endCents).abs();
          settledErrors += settledError;
          settledFrames++;
          if (log.state == TunerState.inTune) settledInTune++;
          expect(
            settledError,
            lessThanOrEqualTo(10.0),
            reason: '$label: settled error $settledError at t=${log.time}',
          );
        }
      }
      expect(
        turnMax,
        lessThanOrEqualTo(8.0),
        reason: '$label turn lag $turnMax',
      );
      expect(settledFrames, greaterThan(10), reason: '$label settled tail');
      expect(
        settledErrors / settledFrames,
        lessThanOrEqualTo(5.0),
        reason: '$label mean settled error',
      );
      expect(settledInTune, greaterThan(0), reason: '$label reached tune');
      expect(
        (run.activeLogs.last.cents! - spec.endCents).abs(),
        lessThanOrEqualTo(6.0),
        reason: '$label final reading',
      );
      expect(run.chimes, 1, reason: '$label chimes once');
    }
  });

  test(
    'single-string B0 glides and peg turns stay near tune and chime once',
    () {
      final specs = <DecayingPluckSpec>[
        const DecayingPluckSpec(
          midi: 23,
          seconds: 8,
          startCents: 30,
          endCents: 0,
          glideSeconds: 3,
          onsetRms: 0.07,
          decaySeconds: 2,
          noise: 0.02,
          seed: 33,
          fundAmp: 0.4,
          singleString: true,
        ),
        const DecayingPluckSpec(
          midi: 23,
          seconds: 7,
          startCents: 25,
          endCents: 0,
          glideStartSeconds: 1.8,
          glideSeconds: 1.2,
          noise: 0.02,
          seed: 52,
          singleString: true,
        ),
        const DecayingPluckSpec(
          midi: 23,
          seconds: 8,
          startCents: 25,
          endCents: 0,
          glideStartSeconds: 1.8,
          glideSeconds: 1.2,
          onsetRms: 0.05,
          decaySeconds: 2.4,
          noise: 0.02,
          seed: 66,
          fundAmp: 0.4,
          singleString: true,
        ),
      ];

      for (final spec in specs) {
        final label = _label(spec);
        final run = _simulate(spec);
        _expectSingleCleanReading(run, minActiveFrames: 150);

        var turnErrors = 0.0;
        var turnFrames = 0;
        var turnMax = 0.0;
        var settledErrors = 0.0;
        var settledFrames = 0;
        var settledInTune = 0;
        for (final log in run.activeLogs) {
          final truth = spec.centsAt(log.time);
          final trackingError = (log.cents! - truth).abs();
          if (log.time >= 0.3 && log.time <= spec.glideEndSeconds) {
            turnErrors += trackingError;
            turnFrames++;
            turnMax = math.max(turnMax, trackingError);
          }
          if (log.time >= spec.glideEndSeconds) {
            settledErrors += (log.cents! - spec.endCents).abs();
            settledFrames++;
            if (log.state == TunerState.inTune) settledInTune++;
          }
        }
        expect(turnFrames, greaterThan(20), reason: label);
        expect(turnMax, lessThanOrEqualTo(8.0), reason: '$label lag $turnMax');
        expect(
          turnErrors / turnFrames,
          lessThanOrEqualTo(5.0),
          reason: '$label mean lag',
        );
        expect(settledFrames, greaterThan(30), reason: '$label settled tail');
        // B0 has only ~3.9 periods in the analysis window, so the raw noise
        // bursts reach ±10-17 c late in the tail; the stabilizer keeps the
        // settled average bounded and still reaches the in-tune window.
        expect(
          settledErrors / settledFrames,
          lessThanOrEqualTo(8.0),
          reason: '$label mean settled error',
        );
        expect(settledInTune, greaterThan(0), reason: '$label reached tune');
        expect(
          (run.activeLogs.last.cents! - spec.endCents).abs(),
          lessThanOrEqualTo(12.0),
          reason: '$label final reading',
        );
        // Coherent tail bursts may move the needle out of the window and back,
        // but the same decaying note must not chime again.
        expect(run.chimes, 1, reason: '$label chimes once');
      }
    },
  );
}
