import 'dart:async';
import 'dart:typed_data';

import 'package:record/record.dart';

import '../models/pitch_reading.dart';
import 'dsp.dart';
import 'pitch_noise_gate.dart';
import 'pitch_source.dart';

/// Recording settings for the microphone pitch engine.
///
/// [AudioInterruptionMode.none] stops `record_android` from requesting audio
/// focus (and pausing capture on focus loss), so the microphone keeps
/// streaming while the app plays a reference note or the in-tune chime. The
/// app already releases the microphone when it leaves the screen.
///
/// No echo cancellation, noise suppression or automatic gain: those device
/// effects distort sustained tones and duck quiet plucks.
///
/// On Android the config also asks for [AndroidAudioSource.unprocessed]. The
/// plugin's `autoGain`/`noiseSuppress`/`echoCancel` switches only toggle
/// effects it attaches to its own audio session; `MediaRecorder.AudioSource`
/// defaults to `DEFAULT`, which some OEM HALs route through platform voice
/// processing (AGC, noise suppression, high-pass) that starves the decaying
/// tail of a pluck. `UNPROCESSED` asks for the raw microphone path on API 24+
/// (our minSdk); devices that do not implement it fall back to `DEFAULT`.
/// iOS uses its plain `.playAndRecord` category with no voice processing, so
/// no extra `iOSRecordConfig` is needed.
RecordConfig buildPitchRecordConfig({required int sampleRate}) {
  return RecordConfig(
    encoder: AudioEncoder.pcm16bits,
    sampleRate: sampleRate,
    numChannels: 1,
    autoGain: false,
    echoCancel: false,
    noiseSuppress: false,
    audioInterruption: AudioInterruptionMode.none,
    androidConfig: const AndroidRecordConfig(
      audioSource: AndroidAudioSource.unprocessed,
    ),
  );
}

/// Real microphone pitch engine.
///
/// Captures mono PCM16 with the `record` plugin, decimates 48 kHz → 8 kHz
/// (the only band a guitar fundamental lives in), band-limits it with a
/// 700 Hz low-pass, keeps a sliding 1024-sample window (128 ms at 8 kHz —
/// still ~3.9 periods of B0) and runs YIN every 256 samples of audio
/// (32 ms, ~31 frames/s). Every window goes through [PitchNoiseGate], which
/// rejects hum, babble, broadband noise and hum-locked subharmonic slips
/// before frames reach the controller. No echo cancellation / noise
/// suppression: those Android effects distort sustained tones.
class AudioPitchSource implements PitchSource {
  static const defaultWindowSize = 1024;
  static const defaultHopSize = 256;

  AudioPitchSource({
    this.inputSampleRate = 48000,
    this.decimationFactor = 6,
    this.windowSize = defaultWindowSize,
    this.hopSize = defaultHopSize,
  });

  final int inputSampleRate;
  final int decimationFactor;
  final int windowSize;
  final int hopSize;

  final AudioRecorder _recorder = AudioRecorder();
  final StreamController<PitchFrame> _controller =
      StreamController<PitchFrame>.broadcast();

  late final PitchNoiseGate _gate = PitchNoiseGate(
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
    _gate.reset();
    final stream = await _recorder.startStream(
      buildPitchRecordConfig(sampleRate: inputSampleRate),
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
      final frame = _gate.process(window, timestamp: DateTime.now());
      if (!_controller.isClosed) {
        _controller.add(frame);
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
    _gate.reset();
    try {
      await subscription?.cancel();
    } finally {
      await _recorder.stop();
    }
  }

  @override
  void dispose() {
    _running = false;
    _gate.reset();
    unawaited(_subscription?.cancel());
    unawaited(_recorder.dispose());
    _controller.close();
  }
}
