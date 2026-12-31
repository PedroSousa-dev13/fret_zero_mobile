import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import 'app.dart';
import 'services/audio_pitch_source.dart';
import 'services/tone_player.dart';
import 'services/tuner_feedback.dart';
import 'services/tuner_store.dart';
import 'state/tuner_controller.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  await SystemChrome.setPreferredOrientations(const [
    DeviceOrientation.portraitUp,
    DeviceOrientation.portraitDown,
  ]);

  final tonePlayer = TonePlayer();
  final controller = TunerController(
    source: AudioPitchSource(),
    usesMicrophone: true,
    store: SharedPrefsTunerStore(),
    feedback: DeviceTunerFeedback(tones: tonePlayer),
  );
  await controller.restore();

  runApp(AfinadorApp(controller: controller, tonePlayer: tonePlayer));
}
