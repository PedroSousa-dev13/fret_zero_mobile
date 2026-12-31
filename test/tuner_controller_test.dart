import 'dart:async';
import 'dart:math' as math;

import 'package:afinador/models/music_theory.dart';
import 'package:afinador/models/pitch_reading.dart';
import 'package:afinador/services/pitch_source.dart';
import 'package:afinador/services/tuner_feedback.dart';
import 'package:afinador/state/tuner_controller.dart';
import 'package:flutter_test/flutter_test.dart';

import 'support/test_pitch_source.dart';

class _FakeFeedback implements TunerFeedback {
  int inTuneCalls = 0;
  bool? lastHaptics;
  bool? lastSound;
  bool disposed = false;

  @override
  void onInTune({required bool haptics, required bool sound}) {
    inTuneCalls++;
    lastHaptics = haptics;
    lastSound = sound;
  }

  @override
  void dispose() {
    disposed = true;
  }
}

PitchFrame _frameForMidi(
  int midi,
  double centsOffset, {
  double confidence = 0.95,
}) {
  final freq =
      MusicTheory.frequencyForMidi(midi, 440) *
      math.pow(2, centsOffset / 1200).toDouble();
  return PitchFrame(
    frequencyHz: freq,
    confidence: confidence,
    level: 0.6,
    timestamp: DateTime(2026),
  );
}

void main() {
  late TunerController controller;

  setUp(() {
    controller = TunerController();
  });

  tearDown(() {
    controller.dispose();
  });

  test('exact pitch is in tune', () {
    controller.handleFrame(_frameForMidi(50, 0)); // D3
    expect(controller.state, TunerState.inTune);
    expect(controller.cents, closeTo(0, 0.01));
    expect(controller.detectedMidi, 50);
  });

  test('an automatic string change starts a fresh cents estimate', () {
    controller.handleFrame(_frameForMidi(40, -40));
    controller.handleFrame(_frameForMidi(45, 0));
    expect(controller.resolvedStringIndex, 1);
    expect(controller.state, TunerState.inTune);
    expect(controller.cents, closeTo(0, 0.01));
  });

  test('a different string cannot inherit a false in-tune result', () {
    controller.handleFrame(_frameForMidi(40, -18));
    controller.handleFrame(_frameForMidi(45, 22));
    expect(controller.state, TunerState.outOfTune);
    expect(controller.cents, closeTo(22, 0.01));
    controller.setShowHz(false);
    expect(controller.cents, closeTo(22, 0.01));
  });

  test('invalid input cannot crash the pitch conversion', () {
    for (final frequency in [double.nan, double.infinity, -1.0]) {
      controller.handleFrame(
        PitchFrame(
          frequencyHz: frequency,
          confidence: 1,
          level: 0.4,
          timestamp: DateTime(2026),
        ),
      );
      expect(controller.state, TunerState.noSignal);
    }
  });

  test(
    'invalid selections and preset deletion cannot change the catalogue',
    () {
      final size = controller.tunings.length;
      controller.selectString(2);
      controller.selectString(-1);
      controller.selectString(6);
      controller.selectTuning('missing');
      controller.deleteTuning('standard-e');
      expect(controller.pinnedStringIndex, 2);
      expect(controller.tunings, hasLength(size));
      expect(controller.activeTuning.id, 'standard-e');
    },
  );

  group('input lifecycle', () {
    late TestPitchSource input;
    late TunerController tuner;
    setUp(() {
      input = TestPitchSource();
      tuner = TunerController(source: input, usesMicrophone: true);
    });
    tearDown(() => tuner.dispose());

    test('denial stays stopped and the next start can succeed', () async {
      input.startError = const MicrophonePermissionDenied();
      await tuner.start();
      expect(tuner.isListening, isFalse);
      expect(tuner.listeningError, ListeningError.permissionDenied);
      expect(input.input.hasListener, isFalse);
      input.startError = null;
      await tuner.start();
      expect(tuner.isListening, isTrue);
      expect(tuner.listeningError, isNull);
      input.play(110);
      expect(tuner.isInTune, isTrue);
    });

    test(
      'stopping clears the level, ignores late input and keeps the pin',
      () async {
        tuner.selectString(1);
        await tuner.start();
        input.play(110);
        await tuner.stop();
        input.play(110);
        expect(tuner.latestFrame, isNull);
        expect(tuner.pinnedStringIndex, 1);
        expect(tuner.state, TunerState.noSignal);
        await tuner.start();
        tuner.setA4(441);
        expect(tuner.latestFrame, isNull);
        expect(tuner.cents, isNull);
      },
    );

    test(
      'a stop while the input is opening waits for it and releases it once',
      () async {
        final opening = input.opening = Completer<void>();
        final starting = tuner.start();
        await tuner.start();
        final stopping = tuner.stop();
        expect(input.starts, 1);
        expect(input.stops, 0);
        opening.complete();
        await Future.wait([starting, stopping]);
        expect(input.stops, 1);
        expect(tuner.isListening, isFalse);
        expect(tuner.isStopping, isFalse);
        expect(input.input.hasListener, isFalse);
      },
    );

    test(
      'an interruption releases the stream even if closing the device fails',
      () async {
        await tuner.start();
        input.play(110);
        input.failStop = true;
        input.input.addError(StateError('Device lost'));
        await pumpEventQueue();
        expect(tuner.listeningError, ListeningError.interrupted);
        expect(tuner.latestFrame, isNull);
        expect(tuner.isListening, isFalse);
        expect(input.input.hasListener, isFalse);
        input.failStop = false;
        await tuner.start();
        expect(tuner.listeningError, isNull);
      },
    );
  });

  test('flat pitch against a pinned string is out of tune', () {
    controller.selectString(2); // pin D3 in standard E
    controller.handleFrame(_frameForMidi(50, -20));
    controller.handleFrame(_frameForMidi(50, -20));
    expect(controller.state, TunerState.outOfTune);
    expect(controller.cents, closeTo(-20, 0.5));
  });

  test('small steady jitter is damped to a fraction of a cent', () {
    controller.handleFrame(_frameForMidi(50, 3.0));
    for (var i = 0; i < 12; i++) {
      controller.handleFrame(_frameForMidi(50, i.isEven ? 3.8 : 2.2));
    }
    // Gaps stay under 1.5 c, so the steady alpha (0.2) turns ±0.8 c frame
    // noise into a ±0.09 c needle movement.
    expect(controller.cents, closeTo(3.0, 0.15));
  });

  test('a large same-string jump is tracked within two frames', () {
    controller.handleFrame(_frameForMidi(50, -25));
    controller.handleFrame(_frameForMidi(50, 0));
    expect(controller.cents, closeTo(-3.75, 0.01));
    expect(controller.state, TunerState.inTune);
    for (var i = 0; i < 5; i++) {
      controller.handleFrame(_frameForMidi(50, 0));
    }
    // A fixed EMA 0.45 would still read -13.75 c after the jump frame.
    expect(controller.cents!.abs(), lessThan(1));
  });

  test('a pinned string stays the target however far the pitch is', () {
    controller.selectString(2); // pin D3
    controller.handleFrame(_frameForMidi(55, 0)); // G3 is 500 c sharp of D3
    expect(controller.state, TunerState.outOfTune);
    expect(controller.resolvedStringIndex, 2);
    expect(controller.targetMidi, 50);
    expect(controller.displayMidi, 50);
    expect(controller.cents, closeTo(500, 0.5));

    controller.handleFrame(
      PitchFrame(
        frequencyHz: null,
        confidence: 0,
        level: 0,
        timestamp: DateTime(2026),
      ),
    );
    controller.selectString(1); // pin A2
    controller.handleFrame(_frameForMidi(38, 0)); // D2 is 700 c flat of A2
    expect(controller.state, TunerState.outOfTune);
    expect(controller.resolvedStringIndex, 1);
    expect(controller.targetMidi, 45);
    expect(controller.displayMidi, 45);
    expect(controller.cents, closeTo(-700, 0.5));

    // Only Auto follows the closest string.
    controller.selectString(null);
    controller.handleFrame(_frameForMidi(50, 0)); // D3
    expect(controller.resolvedStringIndex, 2);
    expect(controller.state, TunerState.inTune);
  });

  test('silence resets to noSignal', () {
    controller.handleFrame(_frameForMidi(45, 0));
    controller.handleFrame(
      PitchFrame(
        frequencyHz: null,
        confidence: 0,
        level: 0.02,
        timestamp: DateTime(2026),
      ),
    );
    expect(controller.state, TunerState.noSignal);
    expect(controller.cents, isNull);
  });

  test('low-confidence frames are ignored', () {
    controller.handleFrame(
      PitchFrame(
        frequencyHz: 110,
        confidence: 0.3,
        level: 0.4,
        timestamp: DateTime(2026),
      ),
    );
    expect(controller.state, TunerState.noSignal);
  });

  test('selecting a tuning clears the pinned string', () {
    controller.selectString(1);
    controller.selectTuning('drop-d');
    expect(controller.pinnedStringIndex, isNull);
    expect(controller.activeTuning.name, 'Drop D');
  });

  test('feedback fires once per in-tune entry and honours settings', () {
    final feedback = _FakeFeedback();
    final c = TunerController(feedback: feedback);
    addTearDown(c.dispose);

    c.handleFrame(_frameForMidi(50, 0));
    expect(feedback.inTuneCalls, 1);
    expect(feedback.lastHaptics, isTrue);
    expect(feedback.lastSound, isFalse);

    // Still in tune: no new feedback.
    c.handleFrame(_frameForMidi(50, 1));
    expect(feedback.inTuneCalls, 1);

    // Leave the window (sharp) and let the note stop: a fresh in-tune pluck
    // chimes again, honouring the updated feedback settings.
    for (var i = 0; i < 3; i++) {
      c.handleFrame(_frameForMidi(50, 30));
    }
    expect(c.state, TunerState.outOfTune);
    c.handleFrame(
      PitchFrame(
        frequencyHz: null,
        confidence: 0,
        level: 0,
        timestamp: DateTime(2026),
      ),
    );
    c.updateSettings(
      c.settings.copyWith(hapticsEnabled: false, feedbackSoundEnabled: true),
    );
    c.handleFrame(_frameForMidi(50, 0));
    expect(c.state, TunerState.inTune);
    expect(feedback.inTuneCalls, 2);
    expect(feedback.lastHaptics, isFalse);
    expect(feedback.lastSound, isTrue);
  });

  test('in-tune state holds at the window edge and chimes only once', () {
    final feedback = _FakeFeedback();
    final c = TunerController(feedback: feedback);
    addTearDown(c.dispose);

    c.handleFrame(_frameForMidi(50, 0));
    expect(c.state, TunerState.inTune);
    expect(feedback.inTuneCalls, 1);

    // Damped frames (+10 c at 0.92) walk the needle past the 5 c window
    // without jumping: inside the 8 c release margin it stays in tune.
    var guard = 0;
    while (c.cents! <= 5.5 && guard++ < 20) {
      c.handleFrame(_frameForMidi(50, 10, confidence: 0.92));
    }
    expect(guard, lessThan(20));
    expect(c.cents!, inInclusiveRange(5.5, 8.0));
    expect(c.state, TunerState.inTune);
    expect(feedback.inTuneCalls, 1);

    // Past 8 c the state releases; the chime stays disarmed for this note.
    guard = 0;
    while (c.cents! <= 8.0 && guard++ < 20) {
      c.handleFrame(_frameForMidi(50, 10, confidence: 0.92));
    }
    expect(guard, lessThan(20));
    expect(c.state, TunerState.outOfTune);
    expect(feedback.inTuneCalls, 1);

    // Coming back inside the window re-enters in tune silently.
    guard = 0;
    while (c.cents! > 4.5 && guard++ < 40) {
      c.handleFrame(_frameForMidi(50, 0, confidence: 0.92));
    }
    expect(guard, lessThan(40));
    expect(c.cents!, inInclusiveRange(3.8, 5.0));
    expect(c.state, TunerState.inTune);
    expect(feedback.inTuneCalls, 1);

    // Even a deep excursion on the same reading does not re-chime: the note
    // must stop (or change string) before feedback fires again.
    for (var i = 0; i < 3; i++) {
      c.handleFrame(_frameForMidi(50, 30));
    }
    expect(c.state, TunerState.outOfTune);
    c.handleFrame(_frameForMidi(50, 0));
    expect(c.state, TunerState.inTune);
    expect(feedback.inTuneCalls, 1);

    // Silence resets the latch so a fresh in-tune note chimes again.
    c.handleFrame(
      PitchFrame(
        frequencyHz: null,
        confidence: 0,
        level: 0,
        timestamp: DateTime(2026),
      ),
    );
    expect(c.state, TunerState.noSignal);
    c.handleFrame(_frameForMidi(50, 0));
    expect(c.state, TunerState.inTune);
    expect(feedback.inTuneCalls, 2);
  });

  test('switching to another string in tune chimes for the new string', () {
    final feedback = _FakeFeedback();
    final c = TunerController(feedback: feedback);
    addTearDown(c.dispose);

    c.handleFrame(_frameForMidi(40, 0)); // E2 in tune
    expect(c.state, TunerState.inTune);
    expect(feedback.inTuneCalls, 1);

    // A weak note 3 c sharp of A2 needs three frames to switch target; once
    // resolved it is in tune and chimes for the new string.
    for (var i = 0; i < 3; i++) {
      c.handleFrame(_frameForMidi(45, 3, confidence: 0.86));
    }
    expect(c.resolvedStringIndex, 1);
    expect(c.cents, closeTo(3, 0.01));
    expect(c.state, TunerState.inTune);
    expect(feedback.inTuneCalls, 2);
  });

  test('feedback is disposed with the controller', () {
    final feedback = _FakeFeedback();
    final c = TunerController(feedback: feedback);
    c.dispose();
    expect(feedback.disposed, isTrue);
  });

  test('custom tuning can be added, selected and deleted', () {
    final tuning = controller.addCustomTuning(
      name: 'Minha',
      stringMidis: const [38, 45, 50, 55],
    );
    expect(controller.activeTuning.id, tuning.id);
    expect(controller.tunings.any((t) => t.id == tuning.id), isTrue);

    controller.deleteTuning(tuning.id);
    expect(controller.tunings.any((t) => t.id == tuning.id), isFalse);
    expect(controller.activeTuning.id, 'standard-e');
  });

  test('manually tuned strings keep a marker until tuning or A4 changes', () {
    // Auto mode detects the string but does not mark manual progress.
    controller.handleFrame(_frameForMidi(45, 0));
    expect(controller.tunedStringIndices, isEmpty);

    controller.selectString(1); // pin A2
    controller.handleFrame(_frameForMidi(45, 0));
    expect(controller.state, TunerState.inTune);
    expect(controller.tunedStringIndices, {1});

    // Drifting out of tune does not erase the completed marker.
    for (var i = 0; i < 4; i++) {
      controller.handleFrame(_frameForMidi(45, 35));
    }
    expect(controller.state, TunerState.outOfTune);
    expect(controller.tunedStringIndices, {1});

    // A different string while pinned stays on D3 and marks nothing.
    controller.selectString(2); // pin D3
    controller.handleFrame(_frameForMidi(45, 0));
    expect(controller.state, TunerState.outOfTune);
    expect(controller.resolvedStringIndex, 2);
    expect(controller.cents, closeTo(-500, 0.5));
    expect(controller.tunedStringIndices, {1});

    for (var i = 0; i < 3; i++) {
      controller.handleFrame(_frameForMidi(50, 0));
    }
    expect(controller.state, TunerState.inTune);
    expect(controller.tunedStringIndices, {1, 2});

    // Changing the A4 reference invalidates previous tuning progress.
    controller.setA4(442);
    expect(controller.tunedStringIndices, isEmpty);

    // Tolerance changes do not invalidate it.
    controller.selectString(1);
    controller.handleFrame(
      PitchFrame(
        frequencyHz: MusicTheory.frequencyForMidi(45, 442),
        confidence: 0.95,
        level: 0.6,
        timestamp: DateTime(2026),
      ),
    );
    expect(controller.tunedStringIndices, {1});
    controller.setToleranceCents(10);
    expect(controller.tunedStringIndices, {1});

    // Switching tuning clears markers for the new target set.
    controller.selectTuning('drop-d');
    expect(controller.tunedStringIndices, isEmpty);

    // Creating and selecting a custom tuning also starts clean.
    controller.selectString(0);
    controller.handleFrame(_frameForMidi(38, 0)); // D2 in Drop D
    expect(controller.tunedStringIndices, {0});
    controller.addCustomTuning(
      name: 'Minha',
      stringMidis: const [38, 45, 50, 55],
    );
    expect(controller.tunedStringIndices, isEmpty);
  });
}
