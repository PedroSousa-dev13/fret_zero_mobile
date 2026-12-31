import 'dart:async';

import 'package:afinador/models/pitch_reading.dart';
import 'package:afinador/services/pitch_source.dart';

/// Simulates device acquisition and disconnection without platform channels.
class TestPitchSource implements PitchSource {
  final input = StreamController<PitchFrame>.broadcast(sync: true);
  Completer<void>? opening;
  Object? startError;
  bool failStop = false;
  int starts = 0;
  int stops = 0;

  @override
  Stream<PitchFrame> get frames => input.stream;

  @override
  Future<void> start() async {
    starts++;
    if (startError != null) throw startError!;
    if (opening != null) await opening!.future;
  }

  @override
  Future<void> stop() async {
    stops++;
    if (failStop) throw StateError('Input disconnected');
  }

  void play(double frequency, {double level = 0.6}) {
    input.add(
      PitchFrame(
        frequencyHz: frequency,
        confidence: 1,
        level: level,
        timestamp: DateTime(2026),
      ),
    );
  }

  @override
  void dispose() {
    input.close();
  }
}
