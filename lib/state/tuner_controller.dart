import 'dart:async';

import 'package:flutter/foundation.dart';

import '../data/preset_tunings.dart';
import '../models/music_theory.dart';
import '../models/pitch_reading.dart';
import '../models/reading_stabilizer.dart';
import '../models/tuner_settings.dart';
import '../models/tuning.dart';
import '../services/mock_pitch_source.dart';
import '../services/pitch_source.dart';
import '../services/tuner_feedback.dart';
import '../services/tuner_store.dart';

enum ListeningError { permissionDenied, unavailable, interrupted }

/// Owns all tuner state: active tuning, pinned string, settings and the
/// latest (smoothed) pitch reading. The UI rebuilds from this notifier.
class TunerController extends ChangeNotifier {
  TunerController({
    PitchSource? source,
    this.usesMicrophone = false,
    TunerStore? store,
    TunerFeedback? feedback,
  }) : _source = source ?? MockPitchSource(),
       _store = store,
       _feedback = feedback {
    _tunings = List<Tuning>.of(PresetTunings.all);
  }

  final PitchSource _source;
  final TunerStore? _store;
  final TunerFeedback? _feedback;

  /// True when the source captures real microphone audio (vs. the demo).
  final bool usesMicrophone;
  StreamSubscription<PitchFrame>? _subscription;

  TunerSettings settings = const TunerSettings();

  List<Tuning> _tunings = const [];
  List<Tuning> get tunings => List<Tuning>.unmodifiable(_tunings);

  String _activeTuningId = PresetTunings.standardEId;
  Tuning get activeTuning {
    for (final tuning in _tunings) {
      if (tuning.id == _activeTuningId) return tuning;
    }
    return _tunings.first;
  }

  /// String the user pinned (null = Auto: follow the detected string).
  int? pinnedStringIndex;

  bool isListening = false;
  ListeningError? listeningError;
  Future<void>? _pendingStart;
  bool _stopping = false;
  bool _disposed = false;

  bool get isStarting => isListening && _pendingStart != null;
  bool get isStopping => _stopping;

  // --- Latest reading -----------------------------------------------------
  PitchFrame? latestFrame;
  TunerState state = TunerState.noSignal;
  int? detectedMidi;
  int? resolvedStringIndex;
  final ReadingStabilizer _stabilizer = ReadingStabilizer();
  double? _readingFrequencyHz;

  /// Extra cents past the tolerance window the reading must leave before the
  /// controller stops reporting [TunerState.inTune]. Keeps the state colour
  /// from flickering when the needle sits at the edge of the window
  /// (tolerance 5 c: enter at 5 c, release only past 8 c).
  static const double inTuneReleaseMarginCents = 3.0;
  bool _inTuneLatch = false;

  /// True once the in-tune feedback fired for the current reading. It resets
  /// only when the reading ends (silence/new note), the target string
  /// changes, or the reading is re-evaluated, so one decaying note chimes
  /// once even if a noisy tail dips in and out of the window.
  bool _inTuneChimed = false;

  double? get smoothedCents => _stabilizer.value;
  double? get cents => smoothedCents;

  /// Measured frequency of the frame that last fed the active reading, kept
  /// steady while the stabilizer holds a reading through a short dropout.
  double? get readingFrequencyHz => _readingFrequencyHz;

  final Set<int> _tunedStrings = <int>{};

  /// Strings of the active tuning that reached the in-tune window while
  /// manually pinned in this session. Cleared when the tuning or the A4
  /// reference changes.
  Set<int> get tunedStringIndices => Set<int>.unmodifiable(_tunedStrings);

  /// MIDI the gauge is currently centred on.
  int? get targetMidi {
    final tuning = activeTuning;
    final pinned = pinnedStringIndex;
    if (pinned != null && pinned >= 0 && pinned < tuning.stringCount) {
      return tuning.stringMidis[pinned];
    }
    final resolved = resolvedStringIndex;
    if (resolved != null && resolved < tuning.stringCount) {
      return tuning.stringMidis[resolved];
    }
    return detectedMidi;
  }

  /// MIDI shown in big type: the pinned target in manual mode, otherwise the
  /// detected note (then the resolved target).
  int? get displayMidi {
    final tuning = activeTuning;
    final pinned = pinnedStringIndex;
    if (pinned != null && pinned >= 0 && pinned < tuning.stringCount) {
      return tuning.stringMidis[pinned];
    }
    return detectedMidi ?? targetMidi;
  }

  bool get isInTune => state == TunerState.inTune;

  // --- Persistence --------------------------------------------------------

  TunerSnapshot _snapshot() {
    return TunerSnapshot(
      settings: settings,
      activeTuningId: _activeTuningId,
      favoriteIds: {
        for (final tuning in _tunings)
          if (tuning.isFavorite) tuning.id,
      },
      customTunings: [
        for (final tuning in _tunings)
          if (tuning.isCustom) tuning,
      ],
    );
  }

  void _persist() {
    final store = _store;
    if (store == null) return;
    unawaited(store.save(_snapshot()));
  }

  /// Loads persisted settings, favourites, custom tunings and the active
  /// tuning. Call once at startup before/after runApp.
  Future<void> restore() async {
    final store = _store;
    if (store == null) return;
    final snapshot = await store.load();
    if (snapshot == null) return;
    settings = snapshot.settings;
    final favorites = snapshot.favoriteIds;
    _tunings = [
      for (final tuning in PresetTunings.all)
        tuning.copyWith(isFavorite: favorites.contains(tuning.id)),
      for (final tuning in snapshot.customTunings)
        tuning.copyWith(isFavorite: favorites.contains(tuning.id)),
    ];
    _activeTuningId = _tunings.any((t) => t.id == snapshot.activeTuningId)
        ? snapshot.activeTuningId
        : PresetTunings.standardEId;
    notifyListeners();
  }

  // --- Listening lifecycle ------------------------------------------------

  Future<void> toggleListening() async {
    if (isListening) {
      await stop();
    } else {
      await start();
    }
  }

  Future<void> start() async {
    if (_disposed || isListening || _stopping) return;
    listeningError = null;
    _resetReading();
    latestFrame = null;
    isListening = true;
    try {
      _subscription = _source.frames.listen(
        (frame) {
          if (isListening && !_disposed) handleFrame(frame);
        },
        onError: (Object _) => _onInterrupted(),
        onDone: _onInterrupted,
      );
      _pendingStart = _source.start();
      notifyListeners();
      await _pendingStart;
    } catch (error) {
      if (!_disposed && isListening) {
        listeningError = error is MicrophonePermissionDenied
            ? ListeningError.permissionDenied
            : ListeningError.unavailable;
        // A failed start must not leave the level or stream active.
        _pendingStart = null;
        await stop();
      }
    } finally {
      _pendingStart = null;
      if (!_disposed && isListening) notifyListeners();
    }
  }

  void _onInterrupted() {
    if (!isListening || _disposed) return;
    listeningError = ListeningError.interrupted;
    unawaited(stop());
  }

  Future<void> stop() async {
    if (!isListening || _disposed) return;
    _stopping = true;
    isListening = false;
    latestFrame = null;
    _resetReading();
    notifyListeners();
    // Both sources use a broadcast stream. Cancelling detaches the listener
    // immediately. The device itself is released by stop() below.
    _subscription?.cancel().ignore();
    _subscription = null;
    try {
      await _stopInput();
    } catch (_) {
      listeningError ??= ListeningError.interrupted;
    } finally {
      _stopping = false;
      if (!_disposed) notifyListeners();
    }
  }

  Future<void> _stopInput() async {
    final pending = _pendingStart;
    try {
      if (pending != null) await pending;
    } finally {
      if (!_disposed) await _source.stop();
    }
  }

  // --- Frame processing ---------------------------------------------------

  void handleFrame(PitchFrame frame) => _handleFrame(frame);

  void _handleFrame(PitchFrame frame, {bool resume = false}) {
    latestFrame = frame;

    final freq = frame.frequencyHz;
    if (freq == null ||
        !freq.isFinite ||
        freq <= 0 ||
        !frame.confidence.isFinite ||
        frame.confidence < settings.minConfidence) {
      final held = _stabilizer.miss();
      if (held == null) {
        _resetReading(resetStabilizer: false);
      }
      // Otherwise the previous reading stays on screen for a few frames
      // while a fading tail dips in and out of the noise floor.
      notifyListeners();
      return;
    }

    final tuning = activeTuning;

    double centsToMidi(int midi) => MusicTheory.centsBetween(
      freq,
      MusicTheory.frequencyForMidi(midi, settings.a4Hz),
    );

    final pinned = pinnedStringIndex;
    final hasPinned =
        pinned != null && pinned >= 0 && pinned < tuning.stringCount;

    // Manual mode locks the target onto the pinned string, however far off
    // the played pitch is. Only Auto follows the closest string.
    var targetIndex = hasPinned ? pinned : 0;
    if (!hasPinned) {
      var bestAbs = double.infinity;
      for (var i = 0; i < tuning.stringCount; i++) {
        final abs = centsToMidi(tuning.stringMidis[i]).abs();
        if (abs < bestAbs) {
          bestAbs = abs;
          targetIndex = i;
        }
      }
    }

    final rawCents = centsToMidi(tuning.stringMidis[targetIndex]);
    final reading = resume
        ? _stabilizer.seed(
            targetIndex: targetIndex,
            cents: rawCents,
            confidence: frame.confidence,
          )
        : _stabilizer.add(
            candidateIndex: targetIndex,
            rawCents: rawCents,
            confidence: frame.confidence,
          );
    if (reading == null) {
      // A weak note still waiting for its confirming frames: show silence
      // until the signal earns a stable reading. Pending acquisition state
      // stays in the stabilizer.
      _resetReading(resetStabilizer: false);
      notifyListeners();
      return;
    }

    if (reading.frameApplied) {
      detectedMidi = MusicTheory.nearestMidi(freq, settings.a4Hz);
      _readingFrequencyHz = freq;
    }
    final previousString = resolvedStringIndex;
    resolvedStringIndex = reading.targetIndex;

    final smoothed = reading.cents;
    final absCents = smoothed.abs();
    final tolerance = settings.toleranceCents;
    if (previousString != reading.targetIndex) {
      _inTuneLatch = false;
      _inTuneChimed = false;
    }
    if (_inTuneLatch) {
      if (absCents > tolerance + inTuneReleaseMarginCents) {
        _inTuneLatch = false;
      }
    } else if (absCents <= tolerance) {
      _inTuneLatch = true;
    }
    state = _inTuneLatch ? TunerState.inTune : TunerState.outOfTune;
    if (state == TunerState.inTune && hasPinned) {
      _tunedStrings.add(pinned);
    }
    if (state == TunerState.inTune && !_inTuneChimed) {
      _inTuneChimed = true;
      _feedback?.onInTune(
        haptics: settings.hapticsEnabled,
        sound: settings.feedbackSoundEnabled,
      );
    }
    notifyListeners();
  }

  void _resetReading({bool resetStabilizer = true}) {
    state = TunerState.noSignal;
    _inTuneLatch = false;
    _inTuneChimed = false;
    detectedMidi = null;
    resolvedStringIndex = null;
    _readingFrequencyHz = null;
    if (resetStabilizer) _stabilizer.reset();
  }

  void _reevaluate() {
    _stabilizer.reset();
    // Re-evaluate the latch and chime against the new tolerance/pin/tuning
    // instead of carrying the old state over.
    _inTuneLatch = false;
    _inTuneChimed = false;
    final frame = latestFrame;
    if (frame != null && isListening) {
      _handleFrame(frame, resume: true);
    } else {
      _resetReading();
      notifyListeners();
    }
  }

  // --- User actions -------------------------------------------------------

  void selectString(int? index) {
    if (index != null && (index < 0 || index >= activeTuning.stringCount)) {
      return;
    }
    pinnedStringIndex = index;
    _reevaluate();
  }

  void selectTuning(String id) {
    if (!_tunings.any((t) => t.id == id)) return;
    _activeTuningId = id;
    pinnedStringIndex = null;
    _tunedStrings.clear();
    _resetReading();
    _reevaluate();
    _persist();
  }

  void toggleFavorite(String id) {
    _tunings = _tunings
        .map((t) => t.id == id ? t.copyWith(isFavorite: !t.isFavorite) : t)
        .toList();
    notifyListeners();
    _persist();
  }

  /// Adds a custom tuning, selects it and returns it.
  Tuning addCustomTuning({
    required String name,
    required List<int> stringMidis,
    bool isBass = false,
  }) {
    final tuning = Tuning(
      id: 'custom-${DateTime.now().microsecondsSinceEpoch}',
      name: name.trim(),
      stringMidis: List<int>.unmodifiable(stringMidis),
      isCustom: true,
      isBass: isBass,
    );
    _tunings = [..._tunings, tuning];
    _activeTuningId = tuning.id;
    pinnedStringIndex = null;
    _tunedStrings.clear();
    _resetReading();
    notifyListeners();
    _persist();
    return tuning;
  }

  void deleteTuning(String id) {
    if (!_tunings.any((t) => t.isCustom && t.id == id)) return;
    _tunings = _tunings.where((t) => t.id != id).toList();
    if (_activeTuningId == id) {
      _activeTuningId = PresetTunings.standardEId;
      pinnedStringIndex = null;
      _tunedStrings.clear();
      _resetReading();
    }
    notifyListeners();
    _persist();
  }

  void updateSettings(TunerSettings value) {
    final a4Changed = settings.a4Hz != value.a4Hz;
    final affectsPitch =
        a4Changed ||
        settings.toleranceCents != value.toleranceCents ||
        settings.minConfidence != value.minConfidence;
    // Strings tuned against the old reference no longer qualify.
    if (a4Changed) _tunedStrings.clear();
    settings = value;
    if (affectsPitch) {
      _reevaluate();
    } else {
      notifyListeners();
    }
    _persist();
  }

  void setA4(double value) => updateSettings(settings.copyWith(a4Hz: value));

  void setToleranceCents(int value) =>
      updateSettings(settings.copyWith(toleranceCents: value));

  void setNotation(Notation value) =>
      updateSettings(settings.copyWith(notation: value));

  void setShowHz(bool value) =>
      updateSettings(settings.copyWith(showHz: value));

  void setShowActionHint(bool value) =>
      updateSettings(settings.copyWith(showActionHint: value));

  void setHapticsEnabled(bool value) =>
      updateSettings(settings.copyWith(hapticsEnabled: value));

  void setFeedbackSoundEnabled(bool value) =>
      updateSettings(settings.copyWith(feedbackSoundEnabled: value));

  @override
  void dispose() {
    _disposed = true;
    _subscription?.cancel();
    _source.dispose();
    _feedback?.dispose();
    super.dispose();
  }
}
