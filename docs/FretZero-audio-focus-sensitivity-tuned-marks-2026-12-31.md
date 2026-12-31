---
project: Afinador
type: registo
tags:
  - afinador
  - audio
  - sensibilidade
  - interface
status: ativo
updated: 2026-12-31
---

# FretZero — Audio focus, quiet-pluck sensitivity and tuned-string marks

## 2026-12-31 — Three user-reported fixes (opencode)

### What changed

- `lib/services/tone_player.dart`: new `TonePlayer.playbackContext`
  (`AudioContext` with Android `audioFocus: AndroidAudioFocus.none` and
  iOS `category: playAndRecord` + `mixWithOthers`, `defaultToSpeaker`,
  `allowBluetooth`, `allowBluetoothA2DP`). Every `AudioPlayer.play(...)`
  in `_play` passes `ctx: playbackContext`.
- `lib/services/audio_pitch_source.dart`: the recording options now come
  from the pure-Dart `buildPitchRecordConfig(sampleRate:)`, which keeps
  `echoCancel: false`, `noiseSuppress: false` and adds explicit
  `autoGain: false` and `audioInterruption: AudioInterruptionMode.none`.
- `lib/services/yin_pitch_detector.dart`: default `minRms` lowered from
  `0.008` to `0.0015` (RMS on the 700 Hz-filtered 8 kHz window). Doc
  comment records why the gate is low. Range, threshold, confidence and
  fallback rules are unchanged.
- `lib/state/tuner_controller.dart`: new session-only
  `tunedStringIndices` (`Set<int>`, unmodifiable getter). An index is
  added when a frame resolves to `inTune` while that exact string is
  pinned; it is kept when the reading drifts out of tune and across
  stop/start or string changes. Auto mode and wrong-string frames never
  mark. The set clears on `selectTuning`, `addCustomTuning`, deleting
  the active custom tuning, and an A4 reference change; tolerance and
  confidence changes keep it. Nothing is persisted (no schema change).
- `lib/widgets/string_strip.dart` and `lib/screens/tuner_screen.dart`:
  `StringStrip` takes `tunedIndices` and each `_StringKey` with an index
  in it renders a 6×6 px solid `AppColors.inTune` square (1 px radius)
  beside the string number, keyed `ValueKey('tuned-indicator-<index>')`;
  the semantics label appends `, afinada`. The existing green outline
  for the currently in-tune string is unchanged.
- Tests: new `test/audio_session_test.dart` (record config flags and
  interruption mode; tone playback context values); `test/
  yin_pitch_detector_test.dart` (quiet thin-fundamental plucks across
  MIDI 23–64, 0.02 RMS brown-ish rumble rejection, `minRms` floor);
  `test/tuner_controller_test.dart` (full marker lifecycle);
  `test/widget_test.dart` (green square appears on a pinned phone flow,
  survives the next string, clears on tuning change).

### Why

- **Capture stopped during reference notes / chimes.** `audioplayers`
  defaults to `AUDIOFOCUS_GAIN` on Android; `record_android` requests
  focus for the recorder and its focus listener listens for
  `AUDIOFOCUS_LOSS`, `LOSS_TRANSIENT` and `LOSS_TRANSIENT_CAN_DUCK`,
  then pauses capture (default `AudioInterruptionMode.pause`) and does
  not resume it. On iOS, `audioplayers_darwin` activates a `playback`
  session when playback completes, while `record_ios` expects
  `playAndRecord`. The reference note and chime therefore silenced the
  tuner until it was restarted. Requesting no Android focus, keeping the
  iOS category in `playAndRecord` with mixing, and telling the recorder
  not to react to interruptions removes both causes; microphone release
  when the app hides is still driven by the screen lifecycle.
- **Needed very loud plucks.** The silence gate ran on the filtered
  window: the 700 Hz low-pass keeps little energy from high strings or
  soft plucks whose fundamental is weak. Synthetic 48 kHz plucks
  (fundamental −20 dB, 16 stretched harmonics) at 0.008 full-band RMS
  produced 0/20 frames at `minRms = 0.008` despite clean periodicity;
  lowering the gate to 0.0015 recovers them. In the same probes
  white/pink/brown noise produced zero YIN detections at every probed
  threshold, and the confidence gate (0.6) still rejects low-coherence
  input. A strongly periodic 50 Hz hum above roughly −56 dBFS filtered
  can be detected, reading as G1, which is not a preset string and never
  reaches in-tune for one.
- **Manual tuning progress.** When tuning string by string, once a
  string reaches the in-tune window there was no lasting indication of
  which strings were already done. The green square provides a checklist
  in the flat studio palette; it is deliberately not persisted because
  it reflects the current tuning session.

### Verification

- `flutter analyze`: no issues.
- `flutter test`: 93 tests pass (7 new: 2 audio session, 3 detector, 1
  controller lifecycle, 1 widget flow).
- Synthetic-only; no physical-device run was possible here. To confirm
  on a phone: start listening, play a reference note, confirm the input
  meter keeps moving; tune until the chime plays, detune slowly, confirm
  the pitch readout keeps updating; play soft plucks on all strings;
  pin strings in manual mode and watch the green squares appear and
  persist.
