import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../models/music_theory.dart';
import '../services/yin_pitch_detector.dart';
import '../state/tuner_controller.dart';
import '../theme/app_theme.dart';
import '../widgets/sheet_controls.dart';
import '../widgets/square_icon_button.dart';

class TuningEditorScreen extends StatefulWidget {
  const TuningEditorScreen({super.key, required this.controller});
  final TunerController controller;

  @override
  State<TuningEditorScreen> createState() => _TuningEditorScreenState();
}

/// Each instrument keeps its own draft. Changing the string count reveals
/// or hides slots, preserving edits when the user changes their mind.
class _InstrumentDraft {
  _InstrumentDraft(this.slots, this.count, {required this.bass});
  final List<int> slots;
  int count;
  final bool bass;

  int get offset => bass ? (count == 4 ? 1 : 0) : slots.length - count;
  List<int> get notes => slots.sublist(offset, offset + count);
}

class _TuningEditorScreenState extends State<TuningEditorScreen> {
  final _name = TextEditingController();
  final _nameFocus = FocusNode();
  final _guitar = _InstrumentDraft(
    [25, 30, 35, 40, 45, 50, 55, 59, 64],
    6,
    bass: false,
  );
  final _bass = _InstrumentDraft(
    [23, 28, 33, 38, 43, 48, 53, 58, 63],
    4,
    bass: true,
  );
  late _InstrumentDraft _draft = _guitar;
  bool _missingName = false;

  bool _inRange(int midi) {
    final hz = MusicTheory.frequencyForMidi(
      midi,
      widget.controller.settings.a4Hz,
    );
    return hz >= YinPitchDetector.defaultMinHz &&
        hz <= YinPitchDetector.defaultMaxHz;
  }

  void _save() {
    final name = _name.text.trim();
    if (name.isEmpty) {
      setState(() => _missingName = true);
      _nameFocus.requestFocus();
      return;
    }
    widget.controller.addCustomTuning(
      name: name,
      stringMidis: _draft.notes,
      isBass: _draft.bass,
    );
    Navigator.pop(context, true);
  }

  @override
  void dispose() {
    _name.dispose();
    _nameFocus.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final settings = widget.controller.settings;
    final notes = _draft.notes;
    final valid = notes.every(_inRange);
    return Scaffold(
      appBar: AppBar(title: const Text('Nova afinação')),
      body: SafeArea(
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 620),
            child: Column(
              children: [
                Expanded(
                  child: ListView(
                    keyboardDismissBehavior:
                        ScrollViewKeyboardDismissBehavior.onDrag,
                    padding: const EdgeInsets.all(AppSpacing.md),
                    children: [
                      TextField(
                        controller: _name,
                        focusNode: _nameFocus,
                        textCapitalization: TextCapitalization.sentences,
                        onChanged: (text) {
                          if (_missingName && text.trim().isNotEmpty) {
                            setState(() => _missingName = false);
                          }
                        },
                        decoration: InputDecoration(
                          labelText: 'Nome da afinação',
                          hintText: 'Ex.: Drop D',
                          errorText: _missingName
                              ? 'Dá um nome à afinação.'
                              : null,
                        ),
                      ),
                      const SizedBox(height: 18),
                      OptionSelector<bool>(
                        options: const {false: 'Guitarra', true: 'Baixo'},
                        selected: _draft.bass,
                        onChanged: (bass) =>
                            setState(() => _draft = bass ? _bass : _guitar),
                      ),
                      const SizedBox(height: 16),
                      Row(
                        children: [
                          const Expanded(
                            child: Text(
                              'Número de cordas',
                              style: TextStyle(
                                fontSize: 14,
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                          ),
                          SquareIconButton(
                            icon: Icons.remove,
                            tooltip: 'Menos cordas',
                            size: 40,
                            onPressed: _draft.count > 4
                                ? () => setState(() => _draft.count--)
                                : null,
                          ),
                          SizedBox(
                            width: 44,
                            child: Text(
                              '${_draft.count}',
                              textAlign: TextAlign.center,
                              style: AppTypography.mono(
                                fontSize: 16,
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                          ),
                          SquareIconButton(
                            icon: Icons.add,
                            tooltip: 'Mais cordas',
                            size: 40,
                            onPressed: _draft.count < 9
                                ? () => setState(() => _draft.count++)
                                : null,
                          ),
                        ],
                      ),
                      const Divider(height: 32),
                      Row(
                        children: [
                          const Expanded(
                            child: Text(
                              'Notas por corda',
                              style: TextStyle(
                                fontSize: 15,
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                          ),
                          const SizedBox(width: 8),
                          Text(
                            'A4 = ${settings.a4Hz.round()} Hz',
                            style: AppTypography.mono(
                              fontSize: 12,
                              color: AppColors.textSecondary,
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 4),
                      const Text(
                        'Da mais grave à mais aguda. Escolhe a nota e a oitava.',
                        style: TextStyle(
                          color: AppColors.textSecondary,
                          fontSize: 13,
                        ),
                      ),
                      const SizedBox(height: 14),
                      for (var i = 0; i < notes.length; i++)
                        _StringEditor(
                          number: notes.length - i,
                          midi: notes[i],
                          notation: settings.notation,
                          a4Hz: settings.a4Hz,
                          valid: _inRange(notes[i]),
                          onChanged: (midi) => setState(
                            () => _draft.slots[_draft.offset + i] = midi,
                          ),
                        ),
                    ],
                  ),
                ),
                const Divider(),
                Padding(
                  padding: const EdgeInsets.fromLTRB(16, 10, 16, 12),
                  child: SizedBox(
                    width: double.infinity,
                    child: FilledButton(
                      onPressed: valid ? _save : null,
                      child: const Text('Guardar afinação'),
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _StringEditor extends StatelessWidget {
  const _StringEditor({
    required this.number,
    required this.midi,
    required this.notation,
    required this.a4Hz,
    required this.valid,
    required this.onChanged,
  });
  final int number;
  final int midi;
  final Notation notation;
  final double a4Hz;
  final bool valid;
  final ValueChanged<int> onChanged;

  @override
  Widget build(BuildContext context) {
    final hz = MusicTheory.frequencyForMidi(midi, a4Hz);
    final octave = midi ~/ 12 - 1;
    final pitch = midi % 12;
    final scale = MediaQuery.textScalerOf(context).scale(14) / 14;
    final compact = MediaQuery.sizeOf(context).width < 380 || scale > 1.3;
    const min = YinPitchDetector.defaultMinHz;
    const max = YinPitchDetector.defaultMaxHz;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 3),
      margin: const EdgeInsets.only(bottom: 8),
      decoration: BoxDecoration(
        color: AppColors.surface,
        borderRadius: BorderRadius.circular(AppRadius.md),
        border: Border.all(color: AppColors.surfaceBorder),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Text(
                compact ? '$number' : 'Corda $number',
                semanticsLabel: 'Corda $number',
                style: AppTypography.mono(
                  fontSize: 13,
                  color: AppColors.textSecondary,
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                flex: 4,
                child: _Picker(
                  label: 'Nota da corda $number',
                  value: pitch,
                  count: 12,
                  text: (i) => MusicTheory.pitchClassName(i, notation),
                  onChanged: (value) => onChanged((octave + 1) * 12 + value),
                ),
              ),
              const SizedBox(width: 8),
              Expanded(
                flex: 3,
                child: _Picker(
                  label: 'Oitava da corda $number',
                  value: octave,
                  count: 5,
                  text: (i) => '$i',
                  onChanged: (value) => onChanged((value + 1) * 12 + pitch),
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                flex: 5,
                child: FittedBox(
                  fit: BoxFit.scaleDown,
                  alignment: Alignment.centerRight,
                  child: Text(
                    '${hz.toStringAsFixed(1).replaceAll('.', ',')} Hz',
                    style: AppTypography.mono(
                      fontSize: 13,
                      color: AppColors.textSecondary,
                    ),
                  ),
                ),
              ),
            ],
          ),
          if (!valid)
            Padding(
              padding: const EdgeInsets.only(bottom: 8),
              child: Text(
                'Escolhe uma nota entre ${min.round()} e ${max.round()} Hz.',
                style: const TextStyle(
                  fontSize: 13,
                  color: AppColors.textPrimary,
                ),
              ),
            ),
        ],
      ),
    );
  }
}

class _Picker extends StatelessWidget {
  const _Picker({
    required this.label,
    required this.value,
    required this.count,
    required this.text,
    required this.onChanged,
  });
  final String label;
  final int value;
  final int count;
  final String Function(int) text;
  final ValueChanged<int> onChanged;

  @override
  Widget build(BuildContext context) {
    return Semantics(
      label: label,
      child: DropdownButton<int>(
        value: value,
        isExpanded: true,
        elevation: 0,
        menuWidth: math.min(144, MediaQuery.sizeOf(context).width),
        borderRadius: BorderRadius.circular(AppRadius.md),
        dropdownColor: AppColors.panel,
        icon: const Icon(
          Icons.expand_more,
          size: 18,
          color: AppColors.textSecondary,
        ),
        underline: const SizedBox.shrink(),
        style: const TextStyle(
          fontSize: 15,
          fontWeight: FontWeight.w600,
          color: AppColors.textPrimary,
        ),
        items: [
          for (var i = 0; i < count; i++)
            DropdownMenuItem(
              value: i,
              child: FittedBox(fit: BoxFit.scaleDown, child: Text(text(i))),
            ),
        ],
        onChanged: (item) {
          if (item != null) onChanged(item);
        },
      ),
    );
  }
}
