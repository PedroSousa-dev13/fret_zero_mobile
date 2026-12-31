---
project: Afinador
type: registo
tags:
  - afinador
  - audio
  - latencia
  - precisao
status: ativo
updated: 2026-12-31
---

# FretZero — Pitch tracking responsiveness and precision

## 2026-12-31 — Faster, steadier and more accurate cents (opencode)

### What changed

- `lib/services/yin_pitch_detector.dart`: the YIN difference and CMNDF
  values are now evaluated lazily and the lag scan stops as soon as the
  first dip below the threshold has been descended to its local minimum,
  so high notes no longer pay for lags they never use. Parabolic
  interpolation now runs on the raw difference function instead of the
  CMNDF, which removes most of the sub-sample bias. Range (28–400 Hz),
  threshold (0.15), minimum RMS, confidence and fallback rules are
  unchanged.
- `lib/services/dsp.dart`: new `PitchLowPass` — a causal 21-tap
  Blackman-windowed sinc low-pass at 700 Hz for the 8 kHz analysis
  stream, unity DC gain, streaming state across chunks and `reset()`.
  `PcmPitchWindows` applies it right after the boxcar 48 kHz → 8 kHz
  decimation and resets it in `clear()`. The boxcar still runs first
  (alias suppression); the FIR removes residual high-frequency energy
  that biases period estimation.
- `lib/services/audio_pitch_source.dart`: defaults changed from
  2048-sample window / 1024-sample hop to `defaultWindowSize = 1024`
  (128 ms, still ~3.9 periods of B0) and `defaultHopSize = 256`
  (32 ms, ~31 frames/s).
- `lib/models/cents_smoother.dart` (new) and
  `lib/state/tuner_controller.dart`: fixed EMA α = 0.45 replaced by
  `CentsSmoother`, a gap-adaptive EMA: α = 0.2 while consecutive frames
  differ by ≤ 1.5 cents, ramping linearly to α = 0.85 at ≥ 8 cents.
  Small frame noise is damped harder; real jumps (pluck, peg turn) are
  followed within one or two frames instead of a long exponential tail.
  The smoother resets on target-string change, no-signal reset and
  stale input, exactly like the old code.
- `tool/pitch_benchmark.dart`: deterministic, device-free before/after
  benchmark. It imports the current package code and embeds a faithful
  replica of the v1.0.1 pipeline (unfiltered boxcar decimation,
  2048/1024 windows, full-scan YIN with CMNDF interpolation, fixed
  EMA 0.45). Run with `dart run tool/pitch_benchmark.dart`.

### Before/after benchmark

Measured on the Windows desktop host with Dart 3.11.5 (`dart run`, JIT),
2026-12-31. Accuracy figures are deterministic; timings vary a few percent
between runs, so treat them as relative.

#### 1. Clean 8 kHz 4-harmonic sweep, MIDI 23–64, detunes −45…+45 c (n = 294)

| Engine | Nulls | Mean error | Worst error |
|---|---|---|---|
| Legacy 2048 window, CMNDF interpolation | 0 | 0.217 c | 1.506 c |
| Current 1024 window, difference interpolation | 0 | 0.058 c | 0.484 c |

#### 2. Full 48 kHz → 8 kHz pipeline, one steady note per MIDI 23–64

Last frame of 0.5 s of audio per note; 14 stretched harmonics (fundamental
gain 0.6), RMS 0.25, uniform white noise added at the stated peak.
No nulls and no octave errors in any row.

| Scenario | Engine | Mean | p95 | Worst |
|---|---|---|---|---|
| Clean harmonics | Legacy | 0.51 c | 2.07 c | 4.52 c |
| Clean harmonics | Current | 0.05 c | 0.18 c | 0.28 c |
| Pluck: b = 5e-5, noise 0.03 | Legacy | 2.93 c | 4.20 c | 5.73 c |
| Pluck: b = 5e-5, noise 0.03 | Current | 1.09 c | 2.45 c | 2.60 c |
| Noisy: b = 1e-4, noise 0.06 | Legacy | 5.49 c | 6.14 c | 6.76 c |
| Noisy: b = 1e-4, noise 0.06 | Current | 2.17 c | 4.83 c | 5.30 c |

#### 3. Detector cost

| Note | Legacy µs/frame (share of one core at 128 ms hop) | Current µs/frame (share of one core at 32 ms hop) |
|---|---|---|
| B0 (30.9 Hz) | 1038 µs (0.81%) | 172 µs (0.54%) |
| E2 (82.4 Hz) | 960 µs (0.75%) | 67 µs (0.21%) |
| E4 (329.6 Hz) | 1002 µs (0.78%) | 19 µs (0.06%) |

Even updated ~4× as often, the current detector uses less CPU than the
legacy one.

#### 4. Latency timeline

Audio timeline: silence → E2 +20 c at 0.5 s → same string moved to
−15 c at 2.5 s → D3 at 4.5 s (string change) → silence at 6.5 s.
"Raw" is the first detector frame within 5 cents of the new pitch.
"Smoothed" is the first frame after which the controller-style reading
stays within 2 cents of the true deviation for the rest of the segment.

| Metric | Legacy | Current |
|---|---|---|
| Frames per second | ~8 (128 ms hop) | ~31 (32 ms hop) |
| Raw: onset (silence → note) | 140 ms | 76 ms |
| Raw: same-string step | 316 ms | 124 ms |
| Raw: string change | 236 ms | 140 ms |
| Smoothed: onset | 396 ms | 108 ms |
| Smoothed: same-string step | 1212 ms | 252 ms |
| Smoothed: string change | 492 ms | 140 ms |
| In-tune lock (within 5 c) after string change | 236 ms | 140 ms |

#### 5. Stability on a steady note with heavy noise (noise 0.20, after 600 ms)

| Note | Engine | Raw std | Smoothed std | Smoothed frame-to-frame RMS |
|---|---|---|---|---|
| E2 +3 c | Legacy | 0.37 c | 0.21 c | 0.19 c |
| E2 +3 c | Current | 0.36 c | 0.09 c | 0.08 c |
| E4 0 c | Legacy | 0.19 c | 0.14 c | 0.08 c |
| E4 0 c | Current | 0.45 c | 0.16 c | 0.09 c |

At E4 the shorter 128 ms window gives a noisier raw estimate under this
extreme noise floor, but the adaptive smoother still delivers a final
reading whose jitter matches the legacy output. At E2 the smoother more
than halves the jitter. Under realistic noise (0.03–0.05) the raw E2
deviation is ~0.06–0.12 c std (tests assert mean within 0.3 c and std
under 0.25 c).

#### 6. Streaming throughput

4.0 s of 48 kHz PCM16 in 20 ms recorder packets, decode + decimation +
filter + windows + detect, best of 3:

| Engine | Wall time | Real-time factor | Frames/s |
|---|---|---|---|
| Legacy | 38 ms | 104× | 8 |
| Current | 10 ms | 387× | 31 |

### Verification

- `flutter analyze`: no issues.
- `flutter test`: 86 tests pass (was 73).
- New/updated tests:
  - `test/yin_pitch_detector_test.dart`: every semitone MIDI 23–64 at
    −40/−20/0/+20/+40 c within 3 cents; 48 kHz inharmonic noisy plucks
    (MIDI 23–64) through the real `PcmPitchWindows` pipeline within
    3 cents; clean harmonics within 0.5 c; 12 windows in 500 ms at the
    1024/256 cadence (first at 128 ms, then every 32 ms); steady noisy E2
    settles with a mean under 0.3 c and std under 0.25 c; `PitchLowPass`
    passes 110 Hz (gain > 0.95) and rejects 2 kHz (< 0.01), keeps state
    across chunks and resets. The packet-size invariance test now
    compares against the filtered stream.
  - `test/cents_smoother_test.dart` (new): pass-through, reset, steady
    alpha, full jump alpha, −25 → 0 step lands inside tolerance on the
    first frame and below 1 c after five more.
  - `test/tuner_controller_test.dart`: small steady jitter damped to
    within 0.15 c; a large same-string jump reaches in-tune on the first
    frame and below 1 c within six frames.
- Limitations: all numbers are synthetic and desktop-host timings. Real
  guitar / real phone microphone calibration is still pending. The
  v1.0.1 APK predates this pipeline; v1.0.2 ships it
  (`docs/FretZero-release-1.0.2.md`).

### Decisions

#### Decision — 2026-12-31 — 128 ms window at 32 ms hop with 700 Hz band-limit and adaptive smoothing

Context: The v1.0.1 pipeline updated the display only every 128 ms
(2048-sample window, 1024 hop), had no filter between the boxcar
decimator and YIN, and smoothed with a fixed EMA 0.45. On real notes the
needle felt slow to start and slow to settle after a step, while noisy
and inharmonic tones showed several cents of bias.

Decision: Use a 1024-sample window with a 256-sample hop (32 ms,
~31 frames/s), a 21-tap Blackman-windowed sinc low-pass at 700 Hz on the
8 kHz stream (state kept across recorder packets), and an adaptive EMA
(0.2 steady, ramping to 0.85 for gaps ≥ 8 cents) that resets on target
changes.

Justification: A 1024-sample window still spans ~3.9 periods at B0, and
with the 700 Hz filter it matches or beats the 2048-sample window on
accuracy (realistic pluck worst error 2.60 c vs 5.73 c). The 700 Hz
cutoff keeps every 28–400 Hz fundamental within ~1.6 dB while removing
most high harmonics/noise that bias YIN. It was chosen over 550–600 Hz
(more low-note settling time, marginal accuracy gain) and over 850–1200 Hz
(more inharmonic bias). The adaptive smoother cuts steady jitter and
settles a 35-cent step in ~250 ms instead of ~1.2 s.

Impact: Lower latency, lower detector CPU (even at 4× the frame rate) and
smaller errors on synthetic noisy/inharmonic tones. Behaviour visible to
the user: faster note onset and in-tune lock, steadier cents readout.
The number of frames per second exposed to the UI is ~31, so the
controller's `notifyListeners` runs ~4× more often on small windows; the
measured total processing load is still < 1% of one core at the highest
frame rate.

Alternatives considered: Moving YIN to an isolate (not needed: detector
cost dropped to 19–172 µs/frame, total streaming is 387× real time on the
desktop host); keeping the 2048 window with only a faster hop (doubles
compute and still has the old bias/latency from the window); a
One-Euro filter (harder to tune and less predictable for the controller
tests than the gap-adaptive EMA).

#### Decision — 2026-12-31 — Lazy early-exit YIN with difference-function interpolation

Context: The full YIN scan computed every lag (up to 285 at 8 kHz) even
for high notes whose period is only ~24 samples, and CMNDF parabolic
interpolation showed systematic sub-cent bias.

Decision: Evaluate the difference/CMNDF pair lazily from lag 1, stop at
the first threshold dip and its descendant local minimum, and interpolate
the chosen lag on the raw difference function. Keep the same range,
threshold, RMS gate, confidence definition and global-minimum fallback.

Justification: On the clean 4-harmonic sweep worst error fell from
1.506 c to 0.484 c and mean from 0.217 c to 0.058 c; E4 detection cost
dropped from ~1.0 ms to ~19 µs. Because only lags up to the first dip
are evaluated, the CMNDF values used for selection are identical to the
full scan, while the interpolation peak is less biased.

Impact: No API changes; output remains `PitchDetection`. Confidence is
still `1 − CMNDF(chosenTau)`. Frames with no dip fall back to the full
scan as before.

Alternatives considered: Restricting the scan per note range (would need
a prior note estimate and could fail on jumps); FFT-based YIN (new
complexity for a detector that is already well under 1% CPU).

The external project vault is outside the writable workspace. This record
is staged in the project for the vault.
