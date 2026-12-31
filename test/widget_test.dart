import 'package:afinador/app.dart';
import 'package:afinador/models/music_theory.dart';
import 'package:afinador/services/pitch_source.dart';
import 'package:afinador/services/tone_player.dart';
import 'package:afinador/state/tuner_controller.dart';
import 'package:afinador/theme/app_theme.dart';
import 'package:afinador/widgets/cents_scale.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'support/test_pitch_source.dart';

class _ReferenceSpy extends Fake implements TonePlayer {
  double? lastHz;

  @override
  Future<void> playReference(double frequencyHz) async => lastHz = frequencyHz;
}

void _phone(WidgetTester tester, {double scale = 1}) {
  addTearDown(tester.view.resetPhysicalSize);
  addTearDown(tester.view.resetDevicePixelRatio);
  addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
  tester.view.devicePixelRatio = 1;
  tester.view.physicalSize = const Size(320, 568);
  tester.platformDispatcher.textScaleFactorTestValue = scale;
}

void main() {
  testWidgets('shows tuner screen and pins a string on tap', (tester) async {
    final controller = TunerController();
    addTearDown(controller.dispose);

    await tester.pumpWidget(AfinadorApp(controller: controller));

    expect(find.text('FRETZERO'), findsOneWidget);
    expect(find.text('Standard E'), findsOneWidget);
    expect(find.text('E2'), findsOneWidget);
    expect(find.text('Afinação automática'), findsOneWidget);
    expect(find.text('0%'), findsOneWidget);
    expect(find.text('Ouvir demo'), findsOneWidget);
    expect(find.text('Prime «Ouvir demo» para começar'), findsOneWidget);
    expect(find.text('Toca uma corda…'), findsNothing);

    // Pin the D string (index 2 in standard E).
    await tester.tap(find.text('D3'));
    await tester.pump();
    expect(controller.pinnedStringIndex, 2);
    expect(find.text('Nota de referência'), findsOneWidget);
    expect(find.text('146,8 Hz'), findsOneWidget);
  });

  testWidgets('opens tunings sheet and switches tuning', (tester) async {
    final controller = TunerController();
    addTearDown(controller.dispose);

    await tester.pumpWidget(AfinadorApp(controller: controller));

    await tester.tap(find.text('Standard E'));
    await tester.pumpAndSettle();
    expect(find.text('Afinações'), findsOneWidget);
    expect(find.text('Drop D'), findsOneWidget);

    await tester.tap(find.text('Drop D'));
    await tester.pumpAndSettle();

    expect(controller.activeTuning.name, 'Drop D');
    expect(find.text('Drop D'), findsOneWidget);
  });

  testWidgets('demo listening runs through every state and stops cleanly', (
    tester,
  ) async {
    final controller = TunerController();
    addTearDown(controller.dispose);

    await tester.pumpWidget(AfinadorApp(controller: controller));

    await tester.tap(find.text('Ouvir demo'));
    await tester.pump();
    expect(controller.isListening, isTrue);
    expect(find.text('Parar'), findsOneWidget);
    expect(find.text('A ouvir'), findsOneWidget);

    // The demo script is 30 frames at 120 ms each; run through it and more.
    for (var i = 0; i < 45; i++) {
      await tester.pump(const Duration(milliseconds: 120));
      expect(tester.takeException(), isNull, reason: 'frame $i');
    }
    expect(find.text('A ouvir'), findsOneWidget);

    await tester.tap(find.text('Parar'));
    await tester.pump();
    expect(controller.isListening, isFalse);
    expect(find.text('Ouvir demo'), findsOneWidget);
    expect(find.text('Parado'), findsOneWidget);
  });

  testWidgets('lays out without overflow on phone and desktop sizes', (
    tester,
  ) async {
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    tester.view.devicePixelRatio = 1.0;

    final controller = TunerController();
    addTearDown(controller.dispose);

    for (final size in const [
      Size(320, 568),
      Size(360, 740),
      Size(700, 600),
      Size(1280, 800),
    ]) {
      tester.view.physicalSize = size;
      await tester.pumpWidget(AfinadorApp(controller: controller));
      await tester.pump();
      expect(tester.takeException(), isNull, reason: 'overflow at $size');
    }

    // Longest preset (9 strings) on the narrowest phone width.
    controller.selectTuning('standard-csharp-9');
    tester.view.physicalSize = const Size(320, 568);
    await tester.pumpWidget(AfinadorApp(controller: controller));
    await tester.pump();
    expect(tester.takeException(), isNull);
    expect(find.text('Auto'), findsOneWidget);
  });

  testWidgets('opens settings sheet without overflow on a phone', (
    tester,
  ) async {
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    tester.view.devicePixelRatio = 1.0;
    tester.view.physicalSize = const Size(360, 640);

    final controller = TunerController();
    addTearDown(controller.dispose);
    await tester.pumpWidget(AfinadorApp(controller: controller));

    await tester.tap(find.byTooltip('Definições'));
    await tester.pumpAndSettle();
    expect(find.text('Definições'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets(
    'reference, wrong string and stopped meter reflect the real target',
    (tester) async {
      _phone(tester);
      final input = TestPitchSource();
      final controller = TunerController(source: input, usesMicrophone: true);
      addTearDown(controller.dispose);
      final speaker = _ReferenceSpy();
      await tester.pumpWidget(
        AfinadorApp(controller: controller, tonePlayer: speaker),
      );
      final reference = find.byKey(const ValueKey('reference-button'));
      await tester.tap(reference);
      expect(speaker.lastHz, isNull);
      await tester.tap(find.text('E2'));
      await tester.pumpAndSettle();
      await tester.tap(reference);
      expect(speaker.lastHz, closeTo(82.407, 0.01));
      await tester.tap(find.text('Ouvir'));
      await tester.pumpAndSettle();
      input.play(110);
      await tester.pump();
      expect(find.text('Corda errada · Alvo E2'), findsOneWidget);
      expect(find.text('60%'), findsOneWidget);
      expect(tester.widget<CentsScale>(find.byType(CentsScale)).cents, isNull);
      await tester.tap(reference);
      expect(speaker.lastHz, closeTo(82.407, 0.01));
      await tester.tap(find.text('Auto'));
      await tester.pumpAndSettle();
      expect(find.text('Corda afinada'), findsOneWidget);
      await tester.tap(reference);
      expect(speaker.lastHz, closeTo(110, 0.01));
      await tester.tap(find.text('Parar'));
      await tester.pumpAndSettle();
      expect(find.text('0%'), findsOneWidget);
      expect(find.text('Corda afinada'), findsNothing);
    },
  );

  testWidgets('microphone failures remain visible when suggestions are off', (
    tester,
  ) async {
    _phone(tester);
    final input = TestPitchSource()
      ..startError = const MicrophonePermissionDenied();
    final controller = TunerController(source: input, usesMicrophone: true)
      ..setShowActionHint(false);
    addTearDown(controller.dispose);
    await tester.pumpWidget(AfinadorApp(controller: controller));
    await tester.tap(find.text('Ouvir'));
    await tester.pumpAndSettle();
    expect(
      find.textContaining('Permite o acesso ao microfone'),
      findsOneWidget,
    );
    expect(controller.isStopping, isFalse);
    input.startError = null;
    await tester.tap(find.text('Ouvir'));
    await tester.pumpAndSettle();
    expect(find.textContaining('Permite o acesso ao microfone'), findsNothing);
    expect(find.text('Parar'), findsOneWidget);
  });

  testWidgets('losing focus keeps the input, hiding the app releases it', (
    tester,
  ) async {
    final input = TestPitchSource();
    final controller = TunerController(source: input, usesMicrophone: true);
    addTearDown(controller.dispose);
    await tester.pumpWidget(AfinadorApp(controller: controller));
    await tester.tap(find.text('Ouvir'));
    await tester.pumpAndSettle();
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
    expect(controller.isListening, isTrue);
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.hidden);
    expect(controller.isListening, isFalse);
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    await tester.pumpAndSettle();
    expect(input.stops, 1);
    expect(find.text('Ouvir'), findsOneWidget);
  });

  testWidgets('all nine strings and Auto fit without horizontal scrolling', (
    tester,
  ) async {
    _phone(tester);
    final controller = TunerController()
      ..selectTuning('standard-csharp-9')
      ..setNotation(Notation.solfege);
    addTearDown(controller.dispose);
    await tester.pumpWidget(AfinadorApp(controller: controller));
    for (final label in [
      'Auto',
      'Dó#1',
      'Fá#1',
      'Si1',
      'Mi2',
      'Lá2',
      'Ré3',
      'Sol3',
      'Si3',
      'Mi4',
    ]) {
      expect(find.text(label).hitTestable(), findsOneWidget, reason: label);
    }
    await tester.tap(find.text('Mi4'));
    await tester.pumpAndSettle();
    expect(controller.pinnedStringIndex, 8);
    expect(find.text('329,6 Hz'), findsOneWidget);
  });

  testWidgets('editor keeps draft notes and separate bass defaults', (
    tester,
  ) async {
    final controller = TunerController();
    addTearDown(controller.dispose);
    await tester.pumpWidget(AfinadorApp(controller: controller));
    await tester.tap(find.text('Standard E'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Criar afinação'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Guardar afinação'));
    await tester.pumpAndSettle();
    expect(find.text('Dá um nome à afinação.'), findsOneWidget);
    await tester.enterText(find.byType(TextField), 'Drop custom');
    await tester.pumpAndSettle();
    await tester.tap(find.byType(DropdownButton<int>).first);
    await tester.pumpAndSettle();
    await tester.tap(find.text('D').last);
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('Mais cordas'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Baixo'));
    await tester.pumpAndSettle();
    expect(find.text('41,2 Hz'), findsOneWidget);
    await tester.tap(find.text('Guitarra'));
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('Menos cordas'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Guardar afinação'));
    await tester.pumpAndSettle();
    expect(controller.activeTuning.stringMidis, [38, 45, 50, 55, 59, 64]);
    expect(controller.activeTuning.name, 'Drop custom');
  });

  testWidgets('editor explains out-of-range notes before saving', (
    tester,
  ) async {
    final controller = TunerController();
    addTearDown(controller.dispose);
    await tester.pumpWidget(AfinadorApp(controller: controller));
    await tester.tap(find.text('Standard E'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Criar afinação'));
    await tester.pumpAndSettle();
    await tester.tap(find.byType(DropdownButton<int>).at(1));
    await tester.pumpAndSettle();
    await tester.tap(find.text('0').last);
    await tester.pumpAndSettle();
    expect(find.textContaining('entre 28 e 400 Hz'), findsOneWidget);
    final save = find.widgetWithText(FilledButton, 'Guardar afinação');
    expect(tester.widget<FilledButton>(save).onPressed, isNull);
    expect(controller.activeTuning.isCustom, isFalse);
  });

  testWidgets('pinned strings earn a green square once tuned', (tester) async {
    _phone(tester);
    final input = TestPitchSource();
    final controller = TunerController(source: input, usesMicrophone: true);
    addTearDown(controller.dispose);
    await tester.pumpWidget(AfinadorApp(controller: controller));
    await tester.tap(find.text('Ouvir'));
    await tester.pumpAndSettle();

    await tester.tap(find.text('E2'));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('tuned-indicator-0')), findsNothing);
    input.play(MusicTheory.frequencyForMidi(40, 440));
    await tester.pump();

    final lowE = find.byKey(const ValueKey('tuned-indicator-0'));
    expect(lowE, findsOneWidget);
    final marker = tester.widget<Container>(lowE);
    expect((marker.decoration! as BoxDecoration).color, AppColors.inTune);
    expect(tester.takeException(), isNull);

    // Pin the next string and tune it; both markers stay visible.
    await tester.tap(find.text('A2'));
    await tester.pumpAndSettle();
    input.play(110);
    await tester.pump();
    expect(find.byKey(const ValueKey('tuned-indicator-0')), findsOneWidget);
    expect(find.byKey(const ValueKey('tuned-indicator-1')), findsOneWidget);
    expect(tester.takeException(), isNull);

    // Changing tuning starts a fresh checklist.
    controller.selectTuning('drop-d');
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('tuned-indicator-0')), findsNothing);
    expect(find.byKey(const ValueKey('tuned-indicator-1')), findsNothing);
  });

  testWidgets('custom tuning deletion requires confirmation', (tester) async {
    final controller = TunerController();
    addTearDown(controller.dispose);
    controller.addCustomTuning(name: 'Local', stringMidis: [40, 45, 50, 55]);
    await tester.pumpWidget(AfinadorApp(controller: controller));
    await tester.tap(find.text('Local'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Minhas'));
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('Apagar afinação'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Cancelar'));
    await tester.pumpAndSettle();
    expect(controller.activeTuning.name, 'Local');
    await tester.tap(find.byTooltip('Apagar afinação'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Apagar'));
    await tester.pumpAndSettle();
    expect(controller.activeTuning.name, 'Standard E');
    expect(find.text('Ainda não criaste nenhuma afinação.'), findsOneWidget);
  });

  testWidgets('large text, long names and solfege fit on the smallest phone', (
    tester,
  ) async {
    _phone(tester, scale: 1.6);
    final input = TestPitchSource();
    final controller = TunerController(source: input, usesMicrophone: true)
      ..setNotation(Notation.solfege);
    addTearDown(controller.dispose);
    const name = 'Afinação personalizada de nove cordas com nome comprido';
    controller.addCustomTuning(
      name: name,
      stringMidis: [25, 30, 35, 40, 45, 50, 55, 59, 64],
    );
    await tester.pumpWidget(
      AfinadorApp(controller: controller, tonePlayer: _ReferenceSpy()),
    );
    await tester.tap(find.text('Ouvir'));
    await tester.pumpAndSettle();
    input.play(110, level: 1);
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
    final bottomOfScale = tester.getBottomLeft(find.byType(CentsScale)).dy;
    expect(bottomOfScale, lessThan(tester.getTopLeft(find.text('Parar')).dy));
    expect(find.text('Mi4').hitTestable(), findsOneWidget);
    await tester.tap(find.byTooltip('Definições'));
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
    await tester.tap(find.byTooltip('Fechar'));
    await tester.pumpAndSettle();
    await tester.tap(find.text(name));
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
    await tester.tap(find.text('Criar afinação'));
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
    await tester.drag(find.byType(ListView), const Offset(0, -450));
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
  });
}
