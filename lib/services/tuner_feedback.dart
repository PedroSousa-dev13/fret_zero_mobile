import 'dart:async';

import 'package:flutter/services.dart';

import 'tone_player.dart';

/// Side-channel feedback triggered by tuner state transitions.
abstract interface class TunerFeedback {
  /// Called when a string enters the in-tune window.
  void onInTune({required bool haptics, required bool sound});

  void dispose();
}

/// Device implementation: haptic tap and/or short chime.
class DeviceTunerFeedback implements TunerFeedback {
  DeviceTunerFeedback({TonePlayer? tones}) : _tones = tones ?? TonePlayer();

  final TonePlayer _tones;

  @override
  void onInTune({required bool haptics, required bool sound}) {
    if (haptics) unawaited(HapticFeedback.mediumImpact());
    if (sound) unawaited(_tones.playChime());
  }

  @override
  void dispose() {
    unawaited(_tones.dispose());
  }
}
