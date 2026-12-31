import '../models/pitch_reading.dart';

class MicrophonePermissionDenied implements Exception {
  const MicrophonePermissionDenied();
}

/// Shared contract for the microphone and the simulated source.
abstract interface class PitchSource {
  Stream<PitchFrame> get frames;

  Future<void> start();

  Future<void> stop();

  void dispose();
}
