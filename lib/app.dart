import 'dart:async';

import 'package:flutter/material.dart';

import 'screens/tuner_screen.dart';
import 'services/tone_player.dart';
import 'state/tuner_controller.dart';
import 'theme/app_theme.dart';

/// Root widget. Dark theme only for now (stage lighting use case).
class AfinadorApp extends StatefulWidget {
  const AfinadorApp({super.key, required this.controller, this.tonePlayer});

  final TunerController controller;

  /// Shared tone player for the reference-note button (null in tests).
  final TonePlayer? tonePlayer;

  @override
  State<AfinadorApp> createState() => _AfinadorAppState();
}

class _AfinadorAppState extends State<AfinadorApp> {
  late final AppLifecycleListener _lifecycle;

  @override
  void initState() {
    super.initState();
    // Permission prompts can briefly take focus. Release the microphone
    // only when the app actually leaves the screen.
    _lifecycle = AppLifecycleListener(
      onHide: () => unawaited(widget.controller.stop()),
    );
  }

  @override
  void dispose() {
    _lifecycle.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'FretZero',
      debugShowCheckedModeBanner: false,
      theme: buildAppTheme(),
      themeMode: ThemeMode.dark,
      home: TunerScreen(
        controller: widget.controller,
        tonePlayer: widget.tonePlayer,
      ),
    );
  }
}
