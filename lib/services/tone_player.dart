import 'dart:io';
import 'dart:typed_data';

import 'package:audioplayers/audioplayers.dart';
import 'package:path_provider/path_provider.dart';

import 'tone_synth.dart';

/// Plays generated tones (reference note, in-tune chime) from cached WAV
/// files in the temporary directory. All failures are swallowed: audio
/// feedback is a convenience, never a blocker for tuning.
class TonePlayer {
  TonePlayer({AudioPlayer? player}) : _player = player ?? AudioPlayer();

  /// Audio context for the short in-app tones.
  ///
  /// On Android the plugin default (`audioFocus: gain`) makes
  /// `record_android`'s focus listener pause the active microphone recording
  /// and never resume it. Requesting no focus keeps capture alive while a
  /// reference note or the in-tune chime plays. On iOS the session stays in
  /// `playAndRecord` (matching `record_ios`) and mixes with the active
  /// recorder instead of replacing it with `playback`.
  static final AudioContext playbackContext = AudioContext(
    android: const AudioContextAndroid(audioFocus: AndroidAudioFocus.none),
    iOS: AudioContextIOS(
      category: AVAudioSessionCategory.playAndRecord,
      options: const {
        AVAudioSessionOptions.mixWithOthers,
        AVAudioSessionOptions.defaultToSpeaker,
        AVAudioSessionOptions.allowBluetooth,
        AVAudioSessionOptions.allowBluetoothA2DP,
      },
    ),
  );

  final AudioPlayer _player;
  final Map<String, String> _files = {};
  bool _disposed = false;

  Future<void> playReference(double frequencyHz) async {
    final path = await _wavPath(
      'ref_${frequencyHz.toStringAsFixed(1)}',
      () => buildReferenceToneWav(frequencyHz),
    );
    await _play(path);
  }

  Future<void> playChime() async {
    final path = await _wavPath('chime', buildChimeWav);
    await _play(path);
  }

  Future<void> stop() async {
    if (_disposed) return;
    try {
      await _player.stop();
    } catch (_) {
      // No audio backend (e.g. headless): ignore.
    }
  }

  Future<void> _play(String? path) async {
    if (path == null || _disposed) return;
    try {
      await _player.stop();
      await _player.play(DeviceFileSource(path), ctx: playbackContext);
    } catch (_) {
      // Audio output unavailable: ignore.
    }
  }

  Future<String?> _wavPath(String name, Uint8List Function() builder) async {
    final cached = _files[name];
    if (cached != null) return cached;
    try {
      final dir = await getTemporaryDirectory();
      final file = File('${dir.path}${Platform.pathSeparator}afinador_$name.wav');
      if (!file.existsSync()) {
        await file.writeAsBytes(builder(), flush: true);
      }
      _files[name] = file.path;
      return file.path;
    } catch (_) {
      return null;
    }
  }

  Future<void> dispose() async {
    if (_disposed) return;
    _disposed = true;
    try {
      await _player.dispose();
    } catch (_) {
      // Ignore teardown failures.
    }
  }
}
