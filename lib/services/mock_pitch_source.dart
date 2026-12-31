import 'dart:async';
import 'dart:math' as math;

import '../models/music_theory.dart';
import '../models/pitch_reading.dart';
import 'pitch_source.dart';

/// Simulated pitch engine for UI-first development.
///
/// Loops a script of "virtual string plucks" on the standard-E guitar
/// strings: approaches from flat/sharp, settles in tune, jumps strings,
/// and includes silence gaps so every UI state can be seen without a
/// microphone. Replace with the real audio engine later — no UI changes
/// needed.
class MockPitchSource implements PitchSource {
  final StreamController<PitchFrame> _controller =
      StreamController<PitchFrame>.broadcast();

  Timer? _timer;
  int _tick = 0;
  late final List<PitchFrame> _script = _buildScript();

  @override
  Stream<PitchFrame> get frames => _controller.stream;

  @override
  Future<void> start() async {
    if (_timer != null) return;
    _timer = Timer.periodic(const Duration(milliseconds: 120), (_) {
      final frame = _script[_tick % _script.length];
      _tick++;
      if (!_controller.isClosed) _controller.add(frame);
    });
  }

  @override
  Future<void> stop() async {
    _timer?.cancel();
    _timer = null;
  }

  @override
  void dispose() {
    _timer?.cancel();
    _controller.close();
  }

  static PitchFrame _silence(DateTime at) => PitchFrame(
        frequencyHz: null,
        confidence: 0,
        level: 0.03,
        timestamp: at,
      );

  static PitchFrame _tone(
    int midi,
    double centsOffset,
    double level,
    DateTime at,
  ) {
    final base = MusicTheory.frequencyForMidi(midi, 440);
    final freq = base * math.pow(2, centsOffset / 1200).toDouble();
    return PitchFrame(
      frequencyHz: freq,
      confidence: 0.92,
      level: level,
      timestamp: at,
    );
  }

  static List<PitchFrame> _buildScript() {
    final at = DateTime.now();
    final frames = <PitchFrame>[];

    void silence(int n) {
      for (var i = 0; i < n; i++) {
        frames.add(_silence(at));
      }
    }

    void pluck(int midi, List<double> centsPath) {
      for (final cents in centsPath) {
        frames.add(_tone(midi, cents, 0.55, at));
      }
    }

    silence(3);
    pluck(40, [-22, -11, -3, 1, 6]); // E2 settles sharp
    silence(2);
    pluck(45, [24, 9, 2]); // A2 from sharp
    silence(2);
    pluck(50, [-28, -13, -2, 0]); // D3 lands in tune
    silence(2);
    pluck(55, [-6, 4]); // G3 — handy for the "wrong string" state
    silence(2);
    pluck(59, [15, 3]); // B3
    silence(3);
    return frames;
  }
}
