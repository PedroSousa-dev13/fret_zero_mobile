import 'package:flutter/material.dart';

import '../models/music_theory.dart';
import '../state/tuner_controller.dart';
import '../theme/app_theme.dart';
import '../widgets/sheet_controls.dart';

Future<void> showSettingsSheet(
  BuildContext context,
  TunerController controller,
) {
  return showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    useSafeArea: true,
    builder: (_) => SettingsSheet(controller: controller),
  );
}

class SettingsSheet extends StatelessWidget {
  const SettingsSheet({super.key, required this.controller});
  final TunerController controller;

  @override
  Widget build(BuildContext context) {
    return SafeArea(
      top: false,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          const SheetHeader('Definições'),
          const Divider(),
          Flexible(
            child: SingleChildScrollView(
              padding: const EdgeInsets.fromLTRB(20, 18, 20, 24),
              child: ListenableBuilder(
                listenable: controller,
                builder: (context, _) {
                  final settings = controller.settings;
                  return Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      const _Section('Calibração'),
                      _SettingSlider(
                        title: 'Referência A4',
                        value: settings.a4Hz,
                        min: 430,
                        max: 450,
                        description: (n) => '$n Hz',
                        onChanged: controller.setA4,
                      ),
                      _SettingSlider(
                        title: 'Tolerância',
                        value: settings.toleranceCents.toDouble(),
                        min: 1,
                        max: 15,
                        description: (n) => '±$n ${n == 1 ? 'cent' : 'cents'}',
                        onChanged: (value) =>
                            controller.setToleranceCents(value.round()),
                      ),
                      const Divider(height: 22),
                      const _Section('Ecrã'),
                      const Text(
                        'Notação das notas',
                        style: TextStyle(
                          fontSize: 14,
                          fontWeight: FontWeight.w500,
                        ),
                      ),
                      const SizedBox(height: 10),
                      OptionSelector<Notation>(
                        options: const {
                          Notation.letter: 'Letras',
                          Notation.solfege: 'Solfejo',
                        },
                        selected: settings.notation,
                        onChanged: controller.setNotation,
                      ),
                      const SizedBox(height: 6),
                      SwitchListTile(
                        contentPadding: EdgeInsets.zero,
                        title: const Text('Mostrar frequência (Hz)'),
                        value: settings.showHz,
                        onChanged: controller.setShowHz,
                      ),
                      SwitchListTile(
                        contentPadding: EdgeInsets.zero,
                        title: const Text('Mostrar sugestões de afinação'),
                        value: settings.showActionHint,
                        onChanged: controller.setShowActionHint,
                      ),
                      const Divider(height: 28),
                      const _Section('Quando a corda fica afinada'),
                      SwitchListTile(
                        contentPadding: EdgeInsets.zero,
                        title: const Text('Vibrar'),
                        value: settings.hapticsEnabled,
                        onChanged: controller.setHapticsEnabled,
                      ),
                      SwitchListTile(
                        contentPadding: EdgeInsets.zero,
                        title: const Text('Emitir um som'),
                        value: settings.feedbackSoundEnabled,
                        onChanged: controller.setFeedbackSoundEnabled,
                      ),
                      const Divider(height: 24),
                      const Text(
                        'As alterações ficam guardadas neste dispositivo.',
                        style: TextStyle(
                          color: AppColors.textSecondary,
                          fontSize: 12,
                          height: 1.4,
                        ),
                      ),
                    ],
                  );
                },
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _Section extends StatelessWidget {
  const _Section(this.title);
  final String title;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 12),
      child: Semantics(
        header: true,
        child: Text(
          title.toUpperCase(),
          style: const TextStyle(
            color: AppColors.textSecondary,
            fontSize: 11,
            fontWeight: FontWeight.w700,
            letterSpacing: 1.3,
          ),
        ),
      ),
    );
  }
}

class _SettingSlider extends StatelessWidget {
  const _SettingSlider({
    required this.title,
    required this.value,
    required this.min,
    required this.max,
    required this.description,
    required this.onChanged,
  });
  final String title;
  final double min;
  final double max;
  final double value;
  final String Function(int) description;
  final ValueChanged<double> onChanged;

  @override
  Widget build(BuildContext context) {
    return Column(
      children: [
        Row(
          children: [
            Expanded(
              child: Text(
                title,
                style: const TextStyle(
                  fontSize: 14,
                  fontWeight: FontWeight.w500,
                ),
              ),
            ),
            const SizedBox(width: 8),
            Text(
              description(value.round()),
              style: AppTypography.mono(
                fontSize: 15,
                fontWeight: FontWeight.w600,
              ),
            ),
          ],
        ),
        Semantics(
          label: title,
          child: Slider(
            padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 22),
            value: value,
            min: min,
            max: max,
            divisions: (max - min).round(),
            semanticFormatterCallback: (v) => description(v.round()),
            onChanged: onChanged,
          ),
        ),
      ],
    );
  }
}
