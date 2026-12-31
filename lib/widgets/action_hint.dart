import 'package:flutter/material.dart';

import '../models/pitch_reading.dart';
import '../state/tuner_controller.dart';
import '../theme/app_theme.dart';

/// One instruction at a time. Input failures and a wrong target are always
/// visible, even when optional tuning advice has been turned off.
class ActionHint extends StatelessWidget {
  const ActionHint({
    super.key,
    required this.state,
    required this.cents,
    required this.listening,
    required this.usesMicrophone,
    required this.error,
    required this.pinnedNote,
    required this.starting,
  });

  final TunerState state;
  final double? cents;
  final bool listening;
  final bool usesMicrophone;
  final ListeningError? error;
  final String? pinnedNote;
  final bool starting;

  (IconData, String, Color) get _message {
    const neutral = AppColors.textSecondary;
    if (error != null) {
      final text = switch (error!) {
        ListeningError.permissionDenied =>
          'Permite o acesso ao microfone nas definições do dispositivo.',
        ListeningError.unavailable =>
          'Microfone indisponível. Verifica a entrada de áudio e tenta de novo.',
        ListeningError.interrupted =>
          'A captação foi interrompida. Prime «Ouvir» para retomar.',
      };
      return (Icons.mic_off_outlined, text, AppColors.textPrimary);
    }
    if (starting) {
      return (Icons.mic_none, 'A iniciar…', neutral);
    }
    if (!listening) {
      return (
        Icons.play_arrow_rounded,
        usesMicrophone
            ? 'Prime «Ouvir» para começar'
            : 'Prime «Ouvir demo» para começar',
        neutral,
      );
    }
    final color = AppTuningColors.forCents(
      cents,
      inTune: state == TunerState.inTune,
      wrongString: state == TunerState.wrongString,
    );
    return switch (state) {
      TunerState.noSignal || TunerState.detecting => (
        Icons.music_note_outlined,
        pinnedNote == null ? 'Toca uma corda…' : 'Toca a corda $pinnedNote',
        neutral,
      ),
      TunerState.wrongString => (
        Icons.warning_amber_rounded,
        'Toca $pinnedNote ou usa Auto',
        color,
      ),
      TunerState.inTune => (Icons.check_rounded, 'Corda afinada', color),
      TunerState.outOfTune =>
        cents != null && cents! < 0
            ? (Icons.arrow_upward_rounded, 'Aperta a corda', color)
            : (Icons.arrow_downward_rounded, 'Afrouxa a corda', color),
    };
  }

  @override
  Widget build(BuildContext context) {
    final (icon, text, color) = _message;
    final message = Text(
      text,
      textAlign: TextAlign.center,
      style: TextStyle(
        color: color,
        fontSize: 15,
        height: 1.35,
        fontWeight: FontWeight.w600,
      ),
    );
    return Semantics(
      liveRegion: true,
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(icon, size: 20, color: color),
          const SizedBox(width: 8),
          Flexible(
            child: error != null
                ? message
                : FittedBox(fit: BoxFit.scaleDown, child: message),
          ),
        ],
      ),
    );
  }
}
