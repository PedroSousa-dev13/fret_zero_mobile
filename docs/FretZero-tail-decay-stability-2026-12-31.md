---
project: Afinador
type: registo
tags:
  - afinador
  - afinacao
  - dsp
status: ativo
updated: 2026-12-31
---

# FretZero — Decaying-tail convergence, single chime and raw Android capture

## 2026-12-31 — ReadingStabilizer v2, in-tune hysteresis/chime latch and Android UNPROCESSED source (opencode)

### Problem

On a real phone the needle still misbehaved during a plucked note's decay:

- while confidence fell through the damped range the needle **crawled**
  toward the tuning point and often never arrived ("atrofia"), so a note
  that was audibly in tune could stay several cents away;
- once the note reached tuning the reading could lose stability again,
  the green in-tune state flickered and the chime/haptic **chattered**
  instead of settling at zero and stopping once;
- the user suspected Android noise cancellation on the capture path.

The v1.0.5 stabilizer (see `docs/FretZero-tail-stability-2026-12-31.md`)
removed octave jumps and end-of-tail flicker, but its weak path was too
conservative for decaying high-confidence frames and its hold window was
one frame short of the natural gaps in a fading tail.

### Capture-path audit (source-verified, not yet device-verified)

- `record` 6.x exposes `autoGain`, `noiseSuppress` and `echoCancel`, and
  `record_android` 1.5.2 only uses those flags to attach effects to its
  own audio session. With all three false there is nothing left for the
  plugin to suppress or gain-control.
- The Android `AudioSource` was still the platform default (`DEFAULT`,
  because `AndroidRecordConfig.audioSource` defaults to it). Some OEM
  HALs route `DEFAULT` through platform voice processing (AGC, noise
  suppression, high-pass), which can starve the decaying tail of a pluck
  regardless of the plugin flags. `RecordConfig.fromMap` maps
  `androidConfig.audioSource` to `MediaRecorder.AudioSource`; our minSdk
  is 24, the API level where `UNPROCESSED` exists.
- `record_ios` 1.2.1 records with `.playAndRecord` and no voice-processing
  mode, so no extra iOS config is needed.

Change: `buildPitchRecordConfig()` now passes
`androidConfig: const AndroidRecordConfig(audioSource: AndroidAudioSource.unprocessed)`
in addition to the three flags off and `AudioInterruptionMode.none`.
Devices that do not implement `UNPROCESSED` fall back to `DEFAULT` per
Android's contract, so this is a best-effort request for the raw path; it
has not been measured on a physical phone yet.

### What changed

- `lib/models/reading_stabilizer.dart` rewritten as v2:
  - **Full-quality path unchanged**: frames with confidence ≥ 0.95 on the
    active string keep the exact `CentsSmoother` response (steady α = 0.2,
    jump ramp to α = 0.85 for gaps 1.5–8 c), preserving clean plucks, the
    demo source and the smoother unit contracts.
  - **Trusted frames (≥ 0.90)** still acquire and switch target string
    immediately. Same-target frames between 0.90 and 0.95 now take the
    damped path below.
  - **Damped path (confidence < 0.95, same target)**: base alpha is
    `0.2 * (0.4 + 0.6q)` with `q = clamp((conf - 0.75) / 0.20, 0, 1)`
    (α 0.08 at ≤ 0.75 up to 0.20 at 0.95). The needle moves
    `alpha * gap` for gaps up to 6 c; larger gaps are capped at
    `alpha * 6 c` per frame (Huber-style). Damped frames never open the
    filter above that base, so the needle keeps moving on every decaying
    frame and a real sustained offset still converges, while a coherent
    noise burst far from the reading only nudges it. No "open after two
    frames" path remains.
  - **Octave-sized gaps (> 100 c) on damped frames** hold the reading
    (`frameApplied: false`) until 3 consecutive frames agree in direction
    and stay within 10 c of the first, then snap to the latest raw value.
    A lone subharmonic or octave slip never moves the needle.
  - **Weak acquisition/switching** needs confidence ≥ 0.80 and 3
    consecutive consistent frames (same string, each within 10 c of the
    first anchor). Below 0.80 the pending acquire is cleared. A weak
    Auto target change holds the old reading meanwhile (`frameApplied:
    false`); pending switch state is cleared as soon as a frame returns
    to the active target, and acquire state once active.
  - **No lock drop on valid frames**: a damped reading is never cleared
    by outlying, out-of-order or octave-sized frames on its active
    string (v1.0.5 dropped the lock after 5 unconfirmed jumps).
  - **Dropouts**: after a trusted reading (≥ 0.90) the first miss clears
    immediately as before. After a damped reading, up to 3 consecutive
    misses hold the last reading (`frameApplied: false`) and the 4th
    clears (v1.0.5 held 2 and cleared on the 3rd), so the fading tail
    stops once.
- `lib/state/tuner_controller.dart`:
  - In-tune state uses 3 c of release hysteresis: enter when
    `|cents| <= tolerance`, stay `inTune` until `|cents| > tolerance + 3`.
    The latch resets on target-string change, `_resetReading` and
    `_reevaluate` (tolerance/A4/min-confidence or tuning/pin changes).
  - `TunerFeedback.onInTune` fires **once per active reading**
    (`_inTuneChimed`). It resets only when the reading ends (silence /
    new note), when the target string changes, or on `_reevaluate`; a
    noisy tail dipping out of the window and back does not fire a second
    chime. State re-entry after an excursion is silent.
- Tests:
  - `test/reading_stabilizer_test.dart` rewritten (9 tests) for the v2
    contracts: full-quality classic response, trusted instant
    acquire/switch, damped α and 6 c cap with convergence, octave-gap
    hold/snap, weak-acquire confirmation, weak target switching, no lock
    drop on valid frames, dropout hold (3 misses, immediate after
    trusted) and `seed`.
  - `test/support/decaying_pluck.dart` now supports bent pitches
    (start/end cents, glide start/duration), weak fundamentals and
    `DecayingPluckSpec` with a true-pitch function.
  - `test/tail_stability_test.dart` grew to 6 tests over 27 rendered
    plucks: the original 12 stationary decaying plucks (B0 custom +
    stock Auto) plus detuned-to-in-tune glides, weak-fundamental plucks,
    quiet starts, peg turns (including a 1 s turn) and single-string B0
    glides/peg turns. All assert the shared contract (one reading, one
    target string, no null gap while active, one clean stop, atomic
    chime count) and specific lag/settling bounds.
  - `test/tuner_controller_test.dart` adds in-tune release hysteresis,
    once-per-reading chime, silence/string-change re-arm and weak string
    switch chime tests; `test/audio_session_test.dart` asserts the
    Android `unprocessed` audio source.
- Temporary probe/cache harnesses (`test/tmp_*_test.dart`) used for the
  comparison below were deleted before the release commit.

### Evidence (39-spec cached-frame harness)

39 synthetic specs were rendered once through the real 48 kHz → 8 kHz
window/filter/YIN pipeline and replayed through v1.0.5 and v2: 12
stationary decaying plucks (including 2 B0), 16 detuned→in-tune glides,
2 peg turns, 2 weak-fundamental tails, 4 quiet starts, 2 quiet peg
turns and 1 fast peg turn. Metrics: `tr` average reading start/stop
pairs per spec (1.00 = every spec starts once and stops once); `trail`
trailing raw-valid frames after the last displayed reading (specs with
> 10 in parentheses); tail error stats are absolute cents versus the
true played pitch after the bend/tail start; `tune` is the number of
in-tune-tail entries naive / with an 8 c release hysteresis; `lc` is
low-confidence valid frames (conf < 0.90) where the reading was null
over all low-confidence valid frames, `lcE` their mean/max error.

| Group | Version | tr | trail (>10) | tail >5 c | tail mean/max (>10 c specs) | peak (>35 c specs) | final mean/max | tune naive/hyst | lc null/valid | lcE mean/max |
|---|---|---:|---:|---:|---:|---:|---:|---:|---:|---:|
| All 39 | v1.0.5 | 1.03 | 148 (3) | 16% | 2.7 / 8.3 (12) | 25 (0) | 4.0 / 20 | 72 / 39 | 151 / 1594 | 3.3 / 22 |
| All 39 | v2 | 1.00 | 35 (0) | 11% | 2.1 / 6.2 (6) | 17 (0) | 2.7 / 10 | 44 / 13 | 35 / 1594 | 2.4 / 11 |
| Stationary tail (12) | v1.0.5 | 1.00 | 44 (1) | 7% | 1.5 / 7.9 (4) | 22 (0) | 3.0 / 8 | 20 / 14 | 44 / 556 | 2.9 / 22 |
| Stationary tail (12) | v2 | 1.00 | 17 (0) | 4% | 1.1 / 5.8 (2) | 16 (0) | 2.4 / 8 | 13 / 4 | 17 / 556 | 1.8 / 8 |
| Quiet starts (4) | v1.0.5 | 1.00 | 18 (0) | 9% | 2.8 / 5.4 (1) | 13 (0) | 2.8 / 4 | 5 / 3 | 18 / 245 | 2.6 / 13 |
| Quiet starts (4) | v2 | 1.00 | 4 (0) | 8% | 2.8 / 5.8 (1) | 11 (0) | 2.4 / 4 | 3 / 1 | 4 / 245 | 2.6 / 6 |
| B0 strings (6) | v1.0.5 | 1.17 | 29 (1) | 39% | 5.5 / 19.4 (6) | 25 (0) | 9.0 / 20 | 40 / 29 | 32 / 242 | 6.4 / 22 |
| B0 strings (6) | v2 | 1.00 | 2 (0) | 25% | 3.5 / 13.7 (6) | 17 (0) | 5.2 / 10 | 23 / 12 | 2 / 242 | 3.1 / 11 |

Selected per-spec changes (v1.0.5 → v2):

- `quiet-m50-g30-s63` (quiet 30→0 glide): trailing valid frames 5 → 0,
  final error 2.6 → 0.8 c.
- `pegfast-m40-s67` (40→0 peg turn in 1 s): trailing 26 → 1, glide
  tracking max 13 → 7 c, final error 8.3 → 0.8 c.
- `glide-m23-30-s33` (B0 30→0 glide, hard tail): trailing 5 → 0, glide
  tracking max 19.5 → 12.5 c, final error 19.4 → 10.0 c.
- `glide-m23-35-s15`: reading transitions 2 → 1 (the spec had a
  mid-tail reacquisition in v1.0.5; v2 starts once and stops once),
  final error 19.6 → 8.9 c.
- One small regression is recorded: `tail-m40-o0-s2` final error
  3.5 → 7.9 c (both inside the 10 c tail band); the far-gap cap gives up
  a little late-tail bias correction on that in-tune E2 spec in exchange
  for rejecting coherent bursts elsewhere.

Residual B0 noise: B0 has only ~3.9 periods in the 128 ms window, and
late-tail coherent noise bursts at confidence 0.94–0.96 (above the
full-quality 0.95 gate in places) can still move the needle ±10–15 c
for a few frames. The full-quality contract requires keeping the
classic smoother there; the v2 changes cap what the damped frames and
hysteresis can do and keep the B0 specs at one start/stop pair with no
lock drop. Trap: on the hardest B0 tests the in-tune *state* can still
leave and re-enter when the needle exceeds the 8 c release band, but the
chime no longer repeats.

Controller replay: feeding the same cached frames into the real
`TunerController` (with a fake feedback sink) gives exactly one chime
for every spec that enters the in-tune window, including all B0 specs
whose state flickers; before the chime latch, `tail-m23-o0-s2` chimed
twice, `glide-m23-30-s33` twice, `quietpeg-m23-s66` twice and
`peg-m23-25-s52` four times.

### Why v2 instead of more damping/opening

Explored and rejected on the cached-frame harness: holding the reading
until confirmed, opening above base after N frames (classic, capped or
linear, any confidence or ≥ 0.90 only), median-3 + persistence opening
to 0.85, plain α = 0.2 with classic opening, alpha-beta prediction, and
trend-gated opening/median-5. All either chased coherent tail bursts
(peak 62–84 c, tail max 16–29 c) or froze tracking on quiet glides. A
confidence-scaled base alpha with the 6 c far-gap cap and no opening on
damped frames was the best quiet-vs-B0 trade-off; hysteresis plus the
once-per-reading chime latch addresses the visual/audio chatter without
breaking the full-quality smoother contract.

### Verification

- `flutter analyze` clean; `flutter test` 111 tests pass (was 103):
  9 stabilizer tests, 24 controller tests (+2), 6 tail-stability tests
  (+5) and the audio-session assertion for `unprocessed`.
- `dart run tool/pitch_benchmark.dart`: detector accuracy and speed
  unchanged (clean 8 kHz worst 0.484 c, full 48 kHz pluck worst 2.60 c;
  streaming ~460× real time on this host).
- Still synthetic: no phone was attached and no real-guitar check was
  possible this session. Android `UNPROCESSED` fallback on OEM devices,
  the tail behaviour on real microphone noise floors and the single
  chime on a real decay all need an on-device pass with v1.0.6.
