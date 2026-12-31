import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../models/music_theory.dart';
import '../models/pitch_reading.dart';
import '../services/tone_player.dart';
import '../state/tuner_controller.dart';
import '../theme/app_theme.dart';
import '../widgets/action_hint.dart';
import '../widgets/cents_scale.dart';
import '../widgets/mic_level_bar.dart';
import '../widgets/square_icon_button.dart';
import '../widgets/string_strip.dart';
import 'settings_sheet.dart';
import 'tunings_sheet.dart';

const _maxWidth = 760.0;

/// The control bars stay within thumb reach while the instrument can scroll
/// on small screens or with a large system text size.
class TunerScreen extends StatelessWidget {
  const TunerScreen({super.key, required this.controller, this.tonePlayer});

  final TunerController controller;
  final TonePlayer? tonePlayer;

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: AppColors.background,
      body: ListenableBuilder(
        listenable: controller,
        builder: (context, _) => Column(
          children: [
            _TopBar(controller: controller),
            Expanded(
              child: SafeArea(
                top: false,
                bottom: false,
                child: _Stage(controller: controller),
              ),
            ),
            _BottomBar(controller: controller, tonePlayer: tonePlayer),
          ],
        ),
      ),
    );
  }
}

class _Stage extends StatelessWidget {
  const _Stage({required this.controller});

  final TunerController controller;

  @override
  Widget build(BuildContext context) {
    final tuning = controller.activeTuning;
    final settings = controller.settings;
    final pinned = controller.pinnedStringIndex;
    final listening = controller.isListening;
    final state = listening ? controller.state : TunerState.noSignal;
    final wrongString = state == TunerState.wrongString;
    final detected = listening ? controller.resolvedStringIndex : null;
    final pinnedNote = pinned == null
        ? null
        : MusicTheory.nameForMidi(
            tuning.stringMidis[pinned],
            settings.notation,
          );

    return LayoutBuilder(
      builder: (context, constraints) {
        final height = constraints.maxHeight;
        final compact = height < 500;
        final inset = compact ? 12.0 : 24.0;
        final usable = (height - inset * 2).clamp(0.0, 800.0);
        final outer = math.max(inset, (height - usable) / 2);
        return SingleChildScrollView(
          padding: EdgeInsets.symmetric(
            horizontal: AppSpacing.md,
            vertical: outer,
          ),
          child: Center(
            child: ConstrainedBox(
              constraints: BoxConstraints(
                maxWidth: _maxWidth,
                minHeight: usable,
              ),
              child: Column(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  Column(
                    children: [
                      Row(
                        children: [
                          Expanded(
                            child: FittedBox(
                              fit: BoxFit.scaleDown,
                              alignment: Alignment.centerLeft,
                              child: Text(
                                '${tuning.isBass ? 'Baixo' : 'Guitarra'} · ${tuning.stringCount} cordas',
                                style: const TextStyle(
                                  fontSize: 13,
                                  fontWeight: FontWeight.w600,
                                  color: AppColors.textSecondary,
                                ),
                              ),
                            ),
                          ),
                          const SizedBox(width: 8),
                          Text(
                            'A4 = ${settings.a4Hz.round()} Hz',
                            style: AppTypography.mono(
                              fontSize: 13,
                              color: AppColors.textSecondary,
                            ),
                          ),
                        ],
                      ),
                      SizedBox(height: compact ? 8 : 12),
                      StringStrip(
                        compact: compact,
                        tuning: tuning,
                        notation: settings.notation,
                        pinnedIndex: pinned,
                        highlightedIndex: detected,
                        inTuneIndex: state == TunerState.inTune
                            ? detected
                            : null,
                        tunedIndices: controller.tunedStringIndices,
                        onSelected: controller.selectString,
                      ),
                    ],
                  ),
                  Padding(
                    padding: EdgeInsets.symmetric(vertical: compact ? 8 : 20),
                    child: _Readout(controller: controller, compact: compact),
                  ),
                  Column(
                    children: [
                      CentsScale(
                        compact: compact,
                        state: state,
                        cents: listening && !wrongString
                            ? controller.cents
                            : null,
                        toleranceCents: settings.toleranceCents,
                      ),
                      if (settings.showActionHint ||
                          wrongString ||
                          controller.listeningError != null) ...[
                        SizedBox(height: compact ? 6 : 20),
                        ActionHint(
                          state: state,
                          cents: controller.cents,
                          listening: listening,
                          starting: controller.isStarting,
                          usesMicrophone: controller.usesMicrophone,
                          error: controller.listeningError,
                          pinnedNote: pinnedNote,
                        ),
                      ],
                      SizedBox(
                        height: compact ? 0 : (usable * 0.045).clamp(0, 32),
                      ),
                    ],
                  ),
                ],
              ),
            ),
          ),
        );
      },
    );
  }
}

/// Reserve the same space for silence, a pinned target and a live note.
/// The measured frequency is never substituted with a target frequency.
class _Readout extends StatelessWidget {
  const _Readout({required this.controller, required this.compact});

  final TunerController controller;
  final bool compact;

  @override
  Widget build(BuildContext context) {
    final tuning = controller.activeTuning;
    final settings = controller.settings;
    final pinned = controller.pinnedStringIndex;
    final live = controller.isListening && controller.cents != null;
    final target = pinned ?? (live ? controller.resolvedStringIndex : null);
    final wrong = live && controller.isWrongString;
    final inTune = live && controller.isInTune;
    final midi = controller.displayMidi;
    final cents = live && !wrong ? controller.cents : null;
    final stateColor = AppTuningColors.forCents(
      cents,
      inTune: inTune,
      wrongString: wrong,
    );
    final enlarged = MediaQuery.textScalerOf(context).scale(14) > 18;
    final noteSize = compact ? (enlarged ? 74.0 : 96.0) : 136.0;
    final hasError = controller.listeningError != null;
    final targetName = target == null
        ? null
        : MusicTheory.nameForMidi(
            tuning.stringMidis[target],
            settings.notation,
          );
    final frequency = live
        ? controller.latestFrame?.frequencyHz
        : midi == null
        ? null
        : MusicTheory.frequencyForMidi(midi, settings.a4Hz);

    final String caption;
    if (hasError && pinned == null) {
      caption = 'Microfone inativo';
    } else if (wrong) {
      caption = 'Corda errada · Alvo $targetName';
    } else if (target == null) {
      caption = controller.isListening
          ? 'À espera de sinal'
          : 'Afinação automática';
    } else if (!live) {
      caption = 'Nota de referência';
    } else {
      caption = '${tuning.stringCount - target}.ª corda · Alvo $targetName';
    }

    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        if (midi != null) _Caption(caption, warning: wrong),
        SizedBox(
          height: noteSize + (compact ? 8 : 20),
          child: midi == null
              ? Center(
                  child: hasError
                      ? const Icon(
                          Icons.mic_off_outlined,
                          size: 64,
                          color: AppColors.textSecondary,
                        )
                      : const _IdleSignal(),
                )
              : _NoteReadout(
                  midi: midi,
                  notation: settings.notation,
                  size: noteSize,
                  inTune: inTune,
                  cents: cents,
                  color: stateColor,
                ),
        ),
        if (midi == null)
          _Caption(caption)
        else if (cents != null || settings.showHz && frequency != null)
          FittedBox(
            fit: BoxFit.scaleDown,
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                if (settings.showHz && frequency != null)
                  Text(
                    '${frequency.toStringAsFixed(1).replaceAll('.', ',')} Hz',
                    style: AppTypography.mono(
                      fontSize: 18,
                      color: AppColors.textSecondary,
                    ),
                  ),
                if (settings.showHz && frequency != null && cents != null)
                  Container(
                    width: 1,
                    height: 18,
                    margin: const EdgeInsets.symmetric(horizontal: 18),
                    color: AppColors.surfaceBorder,
                  ),
                if (cents != null)
                  Text(
                    _formatCents(cents),
                    style: AppTypography.mono(
                      fontSize: 19,
                      fontWeight: FontWeight.w700,
                      color: stateColor,
                    ),
                  ),
              ],
            ),
          )
        else
          const SizedBox(height: 26),
      ],
    );
  }
}

String _formatCents(double cents) {
  final rounded = cents.round();
  final sign = rounded < 0
      ? '−'
      : rounded > 0
      ? '+'
      : '';
  return '$sign${rounded.abs()} ${rounded.abs() == 1 ? 'cent' : 'cents'}';
}

class _Caption extends StatelessWidget {
  const _Caption(this.text, {this.warning = false});
  final String text;
  final bool warning;

  @override
  Widget build(BuildContext context) {
    return Text(
      text,
      textAlign: TextAlign.center,
      style: TextStyle(
        fontSize: 15,
        fontWeight: FontWeight.w600,
        letterSpacing: 0.25,
        color: warning ? AppColors.close : AppColors.textSecondary,
      ),
    );
  }
}

/// Static, neutral sound-wave symbol for automatic mode. No simulated
/// readings are placed on the scale or the input meter.
class _IdleSignal extends StatelessWidget {
  const _IdleSignal();

  @override
  Widget build(BuildContext context) {
    const bars = [5, 8, 14, 24, 15, 9, 21, 43, 62, 33, 18, 46, 84, 108];
    return ExcludeSemantics(
      child: FittedBox(
        fit: BoxFit.scaleDown,
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            for (final height in [...bars, ...bars.reversed.skip(1)])
              Container(
                height: height.toDouble(),
                width: 4,
                margin: const EdgeInsets.symmetric(horizontal: 2),
                color: height >= 40
                    ? AppColors.textSecondary
                    : AppColors.textDisabled,
              ),
          ],
        ),
      ),
    );
  }
}

class _NoteReadout extends StatelessWidget {
  const _NoteReadout({
    required this.midi,
    required this.notation,
    required this.size,
    required this.inTune,
    required this.cents,
    required this.color,
  });

  final int midi;
  final Notation notation;
  final double size;
  final bool inTune;
  final double? cents;
  final Color color;

  @override
  Widget build(BuildContext context) {
    final indicate = cents != null && !inTune;
    return Semantics(
      label: MusicTheory.nameForMidi(midi, notation),
      excludeSemantics: true,
      child: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 420),
          child: Row(
            children: [
              Icon(
                Icons.chevron_left,
                size: 40,
                color: indicate && cents! < 0 ? color : AppColors.tickInactive,
              ),
              Expanded(
                child: FittedBox(
                  fit: BoxFit.scaleDown,
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: CrossAxisAlignment.end,
                    children: [
                      Text(
                        MusicTheory.pitchClassName(midi % 12, notation),
                        style: TextStyle(
                          fontSize: size,
                          height: 1,
                          letterSpacing: -2,
                          fontWeight: FontWeight.w700,
                          color: inTune ? color : AppColors.textPrimary,
                        ),
                      ),
                      Padding(
                        padding: EdgeInsets.only(left: 5, bottom: size * 0.095),
                        child: Text(
                          '${midi ~/ 12 - 1}',
                          style: AppTypography.mono(
                            fontSize: size * 0.32,
                            fontWeight: FontWeight.w600,
                            height: 1,
                            color: inTune ? color : AppColors.textSecondary,
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
              Icon(
                Icons.chevron_right,
                size: 40,
                color: indicate && cents! > 0 ? color : AppColors.tickInactive,
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _Bar extends StatelessWidget {
  const _Bar({required this.top, required this.child});
  final bool top;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    const border = BorderSide(color: AppColors.panelBorder);
    return DecoratedBox(
      decoration: BoxDecoration(
        color: AppColors.panel,
        border: top ? const Border(bottom: border) : const Border(top: border),
      ),
      child: SafeArea(
        top: top,
        bottom: !top,
        child: Container(
          height: top ? 52 : 64,
          alignment: Alignment.center,
          padding: const EdgeInsets.symmetric(horizontal: AppSpacing.md),
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: _maxWidth),
            child: child,
          ),
        ),
      ),
    );
  }
}

class _TopBar extends StatelessWidget {
  const _TopBar({required this.controller});
  final TunerController controller;

  @override
  Widget build(BuildContext context) {
    final listening = controller.isListening;
    final tuning = controller.activeTuning;
    final name = tuning.name;
    return _Bar(
      top: true,
      child: LayoutBuilder(
        builder: (context, constraints) {
          final width = constraints.maxWidth;
          final scale = MediaQuery.textScalerOf(context).scale(13) / 13;
          final showStatus = width >= 358 * scale;
          // The string count is already visible above the selector.
          final shortName = !tuning.isCustom && width < 430 * scale
              ? name.replaceFirst(' (${tuning.stringCount})', '')
              : name;
          final nameLabel = Text(
            shortName,
            semanticsLabel: name,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w600),
          );
          return Row(
            children: [
              const Flexible(
                flex: 3,
                fit: FlexFit.tight,
                child: Align(
                  alignment: Alignment.centerLeft,
                  child: FittedBox(
                    fit: BoxFit.scaleDown,
                    child: Text(
                      'FRETZERO',
                      style: TextStyle(
                        fontSize: 14,
                        fontWeight: FontWeight.w800,
                        letterSpacing: 1.65,
                        color: AppColors.textPrimary,
                      ),
                    ),
                  ),
                ),
              ),
              const SizedBox(width: 8),
              Flexible(
                flex: 5,
                child: Align(
                  alignment: Alignment.centerRight,
                  child: Tooltip(
                    message: 'Afinações · $name',
                    child: Material(
                      color: AppColors.surface,
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(AppRadius.md),
                        side: const BorderSide(color: AppColors.surfaceBorder),
                      ),
                      clipBehavior: Clip.antiAlias,
                      child: InkWell(
                        onTap: () => showTuningsSheet(context, controller),
                        child: Container(
                          constraints: const BoxConstraints(maxWidth: 280),
                          height: 38,
                          padding: const EdgeInsets.symmetric(horizontal: 10),
                          child: Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Flexible(
                                child: tuning.isCustom
                                    ? nameLabel
                                    : FittedBox(
                                        fit: BoxFit.scaleDown,
                                        child: nameLabel,
                                      ),
                              ),
                              const SizedBox(width: 6),
                              const Icon(Icons.expand_more, size: 18),
                            ],
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
              ),
              const SizedBox(width: 10),
              Semantics(
                label: showStatus ? null : (listening ? 'A ouvir' : 'Parado'),
                child: Container(
                  width: 6,
                  height: 6,
                  decoration: BoxDecoration(
                    color: listening
                        ? AppColors.textPrimary
                        : AppColors.textDisabled,
                    shape: BoxShape.circle,
                  ),
                ),
              ),
              if (showStatus) ...[
                const SizedBox(width: 6),
                Text(
                  controller.isStarting
                      ? 'A iniciar'
                      : listening
                      ? 'A ouvir'
                      : 'Parado',
                  style: TextStyle(
                    fontSize: 12,
                    color: listening
                        ? AppColors.textPrimary
                        : AppColors.textSecondary,
                  ),
                ),
              ],
              const SizedBox(width: 10),
              SquareIconButton(
                icon: Icons.settings_outlined,
                tooltip: 'Definições',
                size: 38,
                iconSize: 20,
                onPressed: () => showSettingsSheet(context, controller),
              ),
            ],
          );
        },
      ),
    );
  }
}

class _BottomBar extends StatelessWidget {
  const _BottomBar({required this.controller, this.tonePlayer});
  final TunerController controller;
  final TonePlayer? tonePlayer;

  @override
  Widget build(BuildContext context) {
    final listening = controller.isListening;
    final input = listening ? controller.latestFrame?.level ?? 0.0 : 0.0;
    final level = input.isFinite ? input.clamp(0.0, 1.0) : 0.0;
    final player = tonePlayer;
    final midi = controller.targetMidi;
    final settings = controller.settings;
    final percent = '${(level * 100).round()}%';

    return _Bar(
      top: false,
      child: Row(
        children: [
          Expanded(
            child: Semantics(
              label: 'Nível do microfone',
              value: percent,
              excludeSemantics: true,
              child: Row(
                children: [
                  const Icon(Icons.mic_none, size: 19),
                  const SizedBox(width: 8),
                  Flexible(
                    child: ConstrainedBox(
                      constraints: const BoxConstraints(maxWidth: 260),
                      child: MicLevelBar(level: level),
                    ),
                  ),
                  const SizedBox(width: 8),
                  SizedBox(
                    width: 39,
                    child: FittedBox(
                      alignment: Alignment.centerRight,
                      fit: BoxFit.scaleDown,
                      child: Text(
                        percent,
                        style: AppTypography.mono(
                          fontSize: 13,
                          color: AppColors.textSecondary,
                        ),
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
          const SizedBox(width: 12),
          if (player != null) ...[
            SquareIconButton(
              key: const ValueKey('reference-button'),
              icon: Icons.volume_up_outlined,
              size: 44,
              iconSize: 21,
              iconColor: AppColors.textPrimary,
              tooltip: midi == null
                  ? 'Escolhe uma corda para ouvir a referência'
                  : 'Ouvir referência · ${MusicTheory.nameForMidi(midi, settings.notation)}',
              onPressed: midi == null
                  ? null
                  : () {
                      final hz = MusicTheory.frequencyForMidi(
                        midi,
                        settings.a4Hz,
                      );
                      unawaited(player.playReference(hz));
                    },
            ),
            const SizedBox(width: 8),
          ],
          _ListenButton(controller: controller),
        ],
      ),
    );
  }
}

class _ListenButton extends StatelessWidget {
  const _ListenButton({required this.controller});
  final TunerController controller;

  @override
  Widget build(BuildContext context) {
    final listening = controller.isListening;
    final label = listening
        ? 'Parar'
        : controller.usesMicrophone
        ? 'Ouvir'
        : 'Ouvir demo';
    final foreground = listening ? AppColors.textPrimary : AppColors.onActive;
    return Material(
      color: listening ? AppColors.surface : AppColors.active,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(AppRadius.md),
        side: BorderSide(
          color: listening ? AppColors.textSecondary : AppColors.active,
        ),
      ),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: controller.isStopping ? null : controller.toggleListening,
        child: SizedBox(
          height: 44,
          width: controller.usesMicrophone ? 106 : 134,
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 10),
            child: FittedBox(
              fit: BoxFit.scaleDown,
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Icon(
                    listening ? Icons.stop_rounded : Icons.play_arrow_rounded,
                    color: foreground,
                    size: 20,
                  ),
                  const SizedBox(width: 6),
                  Text(
                    label,
                    style: TextStyle(
                      fontSize: 15,
                      fontWeight: FontWeight.w700,
                      color: foreground,
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}
