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

# FretZero — Stable decaying-tail reading (no random oscillation)

## 2026-12-31 — Subharmonic detector guard and confidence-aware reading stabilizer (opencode)

### Problem

While a plucked string decays into the noise floor, the tuner reading and
needle oscillated randomly: the note/string flickered, cents jumped by
tens of cents (sometimes octaves) and the readout dropped and reacquired
several times before settling on `Parado`.

### Root causes (confirmed by synthetic decay probes)

- **Detector picked period multiples.** `YinPitchDetector` stops at the
  first CMNDF dip below 0.15 and descends to its local minimum. With noise
  on a decaying tail, the true-period dip hovers around or slightly above
  0.15 while a multiple (2T, 3T…) still dips below it, so the detector
  returned an octave or twelfth below the played note with a confidence
  (0.72–0.87) above the controller's 0.6 gate. The global-minimum
  fallback and subharmonic branch could also land on multiples.
  On a 21-sequence decay set the old detector produced 23 octave/twelfth
  outliers above 1000 cents on top of 74–116 frames > 30 cents.
- **Needle jitter at low SNR.** Even with the correct period, raw cents
  errors reached 67–89 cents on B0 and up to ~80 cents on E2 at filtered
  levels 0.003–0.005, where confidence stayed 0.70–0.95. The old
  `CentsSmoother` trusted every frame equally and opened to α = 0.85 on
  any gap ≥ 8 cents, so these noisy frames moved the needle directly.
- **End-of-tail flicker.** With an immediate reset on any invalid frame,
  all 21 decay sequences re-validated after a gap (69 valid↔invalid
  transitions; gaps of 2–7 frames followed by 1–4-frame bursts at
  confidence 0.66–0.74 near level 0.003), making the display blink
  between a reading and `Parado` at the end.

### What changed

- `lib/services/yin_pitch_detector.dart`: after choosing `chosenTau` in
  either branch, if it is at least `2 * minTau` the detector checks the
  shortest submultiples `chosenTau / k` (k down from
  `chosenTau ~/ minTau` to 2) inside a ±max(2, 5 %) window around each
  candidate and prefers the first (shortest) one whose CMNDF value is
  `<= min(0.35, cmndf[chosenTau] + 0.15)`. This mirrors the existing
  subharmonic check but also covers period multiples produced by the
  early-exit branch, with only a few extra lag lookups. Parabolic
  interpolation on the raw difference function, thresholds and range are
  unchanged.
- `lib/models/reading_stabilizer.dart` (new): temporal stabilizer between
  detector and gauge, replacing direct use of `CentsSmoother` in the
  controller.
  - **Trusted path** (`confidence >= 0.90`): acquires and switches target
    immediately. Only full-quality frames (`>= 0.95`) open the filter to
    α = 0.85 in one frame like the old smoother, preserving clean-pluck
    response, the demo source (0.92 small steps) and existing controller
    tests. Frames at 0.90–0.95 still confirm larger gaps over two frames
    and are quality-damped, so low strings whose confidence stays just
    below 0.95 in late tail do not wobble the needle.
  - **Weak path** (`confidence < 0.90`): quality
    `q = clamp((conf − 0.75) / 0.20, 0, 1)` damps the steady α as
    `0.2 * (0.25 + 0.75q)`. Gaps ≤ 1.5 cents always follow at that damped
    rate; larger gaps (> 1.5 c) need two agreeing frames (same sign,
    within 10 c), open with `alpha = steady + (open − steady) * q^6`, and
    a gap > 100 c (octave-sized) is never followed. Unconfirmed jumps
    accumulate `_weakMoves` and drop the lock after 5 frames, after which
    re-acquisition needs three consistent frames at confidence ≥ 0.85.
    Weak Auto target changes need three consistent frames on the new
    string and hold the previous reading meanwhile.
  - **Dropouts**: after a trusted reading a miss clears at once (keeps the
    single-null → `noSignal` test); after a weak reading up to 3
    consecutive misses hold the reading so the tail ends once instead of
    flickering.
  - `seed(...)` restarts from the latest valid frame when the user changes
    target/tuning/A4; `StabilizedReading.frameApplied` tells the
    controller whether the frame actually moved the reading.
- `lib/state/tuner_controller.dart`: owns a `ReadingStabilizer`;
  `handleFrame` delegates to `_handleFrame` with the detector validation
  unchanged (confidence gate 0.6, invalid frequency rejection). Held
  readings keep `state`, `resolvedStringIndex` and `readingFrequencyHz`
  steady during brief misses; `detectedMidi`/`readingFrequencyHz` only
  update when a frame was applied, so the note and Hz readout do not
  flicker while a weak string change is held. `_resetReading` clears the
  stabilizer (with an opt-out when pending weak acquisition should stay);
  `_reevaluate` seeds from the latest frame.
- `lib/screens/tuner_screen.dart`: the live Hz readout uses
  `controller.readingFrequencyHz` instead of `latestFrame?.frequencyHz`
  (level meter still uses `latestFrame?.level`).
- Tests:
  - `test/support/decaying_pluck.dart` synthesizes 48 kHz decaying
    plucks (16 stretched harmonics, thinner fundamental, faster-decaying
    upper partials, constant white noise).
  - `test/yin_pitch_detector_test.dart` adds "48 kHz microphone pipeline
    decaying noisy plucks keep their fundamental while usable": B0–E4
    cases through the real PCM/window/filter/YIN pipeline assert no
    octave/twelfth errors (previously 10–30 per case), < 60 c error at
    filtered level ≥ 0.005 and a clean stop at the noise floor.
  - `test/reading_stabilizer_test.dart` (8 tests) pins trusted/weak
    acquisition, outlier rejection, quality-damped confirmed moves,
    two-frame confirmation at 0.90–0.95, weak octave rejection and lock
    drop, weak string switching, dropout hold and `seed`.
  - `test/tail_stability_test.dart` drives the real detector + window
    pipeline into `TunerController` for 12 decaying plucks (B0 custom
    single-string plus stock Auto E2–E4 at −12/0/+12 c) and asserts a
    single start, a single stop back to `noSignal`, no string changes,
    max error < 35 c, max frame-to-frame jump < 45 c, and that raw
    late-tail octave guesses actually occur (so the guard is exercised).

### Why

Stability during decay requires both a detector that cannot lock onto a
period multiple when the true dip is masked by noise, and a temporal
filter that distinguishes high-confidence plucks from low-SNR tail frames
instead of trusting every frame through the same fast EMA and resetting
instantly on every dropout.

### Verification

- `flutter analyze` clean; `flutter test` 103 tests pass (was 93).
- Detector probe over 21 decaying sequences: 32 octave errors → 0,
  mean error 4.6 c; `tool/pitch_benchmark.dart` accuracy and speed
  unchanged (B0/E2/E4 ≈ 264/101/32 µs/frame, ~470× real-time streaming).
- Controller probe over the 21 decay sequences with the real detector and
  `ReadingStabilizer`:
  - single-string tuning: 0 re-validations, 0 target flips, max error
    21.8 c (worst B0 late tail at level 0.0047), tail mean error 2.1 c,
    max frame jump 20.6 c;
  - stock Auto: 0 re-validations, 0 target flips, max error 12.6 c, tail
    mean error 1.7 c, max jump 8.5 c.
  - Before the changes the same probe showed max error 4058 c, max jump
    3524 c and tail mean error 16.6 c.
- All synthetic: real-phone/guitar verification of the tail behaviour is
  still pending.
