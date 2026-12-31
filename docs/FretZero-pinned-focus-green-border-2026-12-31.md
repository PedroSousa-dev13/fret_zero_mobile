---
project: Afinador
type: registo
tags:
  - afinador
  - interface
  - afinacao
status: ativo
updated: 2026-12-31
---

# FretZero — Pinned-string focus and green tuned border

## 2026-12-31 — Manual mode never leaves the selected string (opencode)

Supersedes the wrong-string behaviour and the green-square marker from
`docs/FretZero-audio-focus-sensitivity-tuned-marks-2026-12-31.md`.

### What changed

- `lib/state/tuner_controller.dart`: in manual mode (a string is pinned)
  the pinned index is always the target. The earlier `pinnedIsFar` branch
  that switched the target to whichever string was closest to the played
  pitch and reported `TunerState.wrongString` is gone. Cents, smoothing,
  state and `resolvedStringIndex` are computed against the pinned string
  however far the played pitch is; only Auto resolves the closest string.
  `displayMidi` now returns the pinned string's MIDI while pinned (so the
  big note stays on the selected string and no longer shows a neighbouring
  note when the string is > 50 cents off), otherwise the detected note.
  `tunedStringIndices` still marks a pinned string only when it actually
  reaches `inTune`.
- `lib/models/pitch_reading.dart`: `TunerState.wrongString` removed.
- `lib/theme/app_theme.dart`: `AppTuningColors.forCents(cents,
  inTune: ...)` no longer takes `wrongString`; the amber wrong-string
  branch is gone.
- `lib/widgets/action_hint.dart`, `lib/widgets/cents_scale.dart`,
  `lib/screens/tuner_screen.dart`: removed the wrong-string notice, the
  "Corda errada · Alvo X" caption and the gauge suppression; cents and
  needle are always shown while a frame is live. In pinned mode the
  readout keeps the pinned note big, shows the measured Hz, the signed
  cents relative to the pinned string (gauge clamped at ±50 c) and the
  existing tighten/loosen hint.
- `lib/widgets/string_strip.dart`: removed the 6×6 px square next to the
  number. Each key's `Material` is keyed `string-key-<index>` and draws a
  2 px `AppColors.inTune` border with green label while a reading is in
  tune and — persistently for the session — for every index in
  `tunedIndices`; a pinned selected key keeps its white fill and dark ink
  with the green border. Semantics still appends `, afinada` for tuned
  keys.
- `lib/services/mock_pitch_source.dart`: comment cleanup only (no
  wrong-string demo state).
- Tests: `test/tuner_controller_test.dart` replaces the wrong-string test
  with a pinned-focus test (G3 while D3 pinned reads +500 c, D2 while A2
  pinned reads −700 c, target/display stay pinned; Auto resolves again);
  the tuned-marker test now expects `outOfTune` and −500 c when another
  string is played under a pin. `test/widget_test.dart` checks the pinned
  readout (`6.ª corda · Alvo E2`, `+500 cents`, `Afrouxa a corda`, the
  non-target key stays unhighlighted) and that pinned keys keep a green
  border once tuned, across drift out of tune, and lose it on a tuning
  change.

### Why

Selecting a single string did not hold: when the played pitch was more
than 50 cents from the pinned string and closer to another string
(common while bringing a string up to pitch), the tuner abandoned the pin
and followed the other string with a "wrong string" warning. The user
expects selecting a string to mean "tune this string only". Likewise the
in-tune marker requested for manual mode is a green border around the
string's own button rather than a small dot.

### Verification

- `flutter analyze` clean; `flutter test` 93 tests pass.
- Behaviour not yet re-checked on a physical phone: pin a string that is
  more than a semitone off and confirm the readout, gauge and hint stay on
  it until it reaches the in-tune window and its button turns green.
