import 'dart:async';
import 'dart:typed_data';

import 'package:record/record.dart';

import '../models/pitch_reading.dart';
import 'dsp.dart';
import 'pitch_source.dart';
import 'yin_pitch_detector.dart';

/// Real microphone pitch engine.
///
/// Captures mono PCM16 with the `record` plugin, decimates 48 kHz → 8 kHz
/// (the only band a guitar fundamental lives in), keeps a sliding 2048-
/// sample window (~256 ms at 8 kHz — several periods even of C#1) and runs
/// YIN roughly every 128 ms of audio. No echo cancellation / noise
/// suppression: those Android effects distort sustained tones.
class AudioPitchSource implements PitchSource {
  AudioPitchSource({
    this.inputSampleRate = 48000,
    this.decimationFactor = 6,
    this.windowSize = 2048,
    this.hopSize = 1024,
  });

  final int inputSampleRate;
  final int decimationFactor;
  final int windowSize;
  final int hopSize;

  final AudioRecorder _recorder = AudioRecorder();
  final StreamController<PitchFrame> _controller =
      StreamController<PitchFrame>.broadcast();

  late final YinPitchDetector _detector = YinPitchDetector(
    sampleRate: inputSampleRate ~/ decimationFactor,
  );

  StreamSubscription<Uint8List>? _subscription;
  late final _windows = PcmPitchWindows(
    factor: decimationFactor,
    windowSize: windowSize,
    hopSize: hopSize,
  );
  bool _running = false;

  @override
  Stream<PitchFrame> get frames => _controller.stream;

  @override
  Future<void> start() async {
    if (_running) return;
    if (!await _recorder.hasPermission()) {
      throw const MicrophonePermissionDenied();
    }
    _windows.clear();
    final stream = await _recorder.startStream(
      RecordConfig(
        encoder: AudioEncoder.pcm16bits,
        sampleRate: inputSampleRate,
        numChannels: 1,
        echoCancel: false,
        noiseSuppress: false,
      ),
    );
    _running = true;
    _subscription = stream.listen(
      _onChunk,
      onError: (Object error, StackTrace _) {
        if (_running) _controller.addError(error);
      },
      onDone: () {
        if (_running) _controller.addError(StateError('Audio input ended'));
      },
    );
  }

  void _onChunk(Uint8List bytes) {
    if (!_running) return;
    for (final window in _windows.add(bytes)) {
      final detection = _detector.detect(window);
      if (!_controller.isClosed) {
        _controller.add(
          PitchFrame(
            frequencyHz: detection?.frequencyHz,
            confidence: detection?.confidence ?? 0,
            level: rmsLevel(window),
            timestamp: DateTime.now(),
          ),
        );
      }
    }
  }

  @override
  Future<void> stop() async {
    if (!_running) return;
    _running = false;
    final subscription = _subscription;
    _subscription = null;
    _windows.clear();
    try {
      await subscription?.cancel();
    } finally {
      await _recorder.stop();
    }
  }

  @override
  void dispose() {
    _running = false;
    unawaited(_subscription?.cancel());
    unawaited(_recorder.dispose());
    _controller.close();
  }
}
