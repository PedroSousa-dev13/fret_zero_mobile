---
project: Afinador
type: registo
tags:
  - afinador
  - afinacao
  - dsp
  - ruido
status: ativo
updated: 2026-12-31
---

# FretZero — Background-noise gate for the microphone pitch pipeline

## 2026-12-31 — PitchNoiseGate: hum, babble, broadband noise and hum-locked slips (opencode)

### Problem

After v1.0.6 the user reported on a real phone: "estou a afinar e está
tudo top. Mas o mínimo ruído de fundo confunde logo a agulha de afinação" —
even a small amount of room noise dragged or confused the needle while
tuning. The stabilizer and YIN changes from v1.0.2–v1.0.6 were kept; this
change adds a noise gate in front of the controller on the real microphone
path.

### Diagnosis (measured on synthetic buffers, full 48 kHz pipeline)

- **Pure broadband noise** (white/pink/brown) was already rejected by YIN
  (aperiodic, CMNDF never clears the threshold); no acquisition.
- **Pure mains hum** (50/60 Hz series) is perfectly periodic: YIN reports
  confidence 1.00 at the hum frequency. With v1.0.6 the controller could
  acquire a bogus G1-ish reading from hum alone.
- **Babble / voiced speech** is quasi-periodic with a sweeping pitch: YIN
  returns high-confidence frames and the needle wanders; overlapping a held
  string it drops/reacquires the reading and can re-chime.
- **Hum on top of a ringing note** is the worst case: the hum lines pull
  YIN's chosen lag onto subharmonics/rational multiples of the true string
  (e.g. A2 → 55 Hz, D3 → 49 Hz, G3 → 65 Hz, E4 → E4/7 ≈ 47 Hz or E4/11 =
  30 Hz) at confidence 0.95–1.00. Those frames look pure, steady and
  harmonic because the hum shares the candidate's harmonic grid.
- **Low strings next to mains** (E1 41.2 Hz, F#1 46.2 Hz, A#1 58.3 Hz,
  B1 61.7 Hz) have harmonics that overlap the 50/60 Hz grid at 128 ms
  resolution, so their Hann band purity is blind to hum mixed on top, and
  the hum pulls their raw period tens of cents toward 50/60 Hz as the pluck
  decays (F#1 + 50 Hz hum: raw walks from 46.3 Hz to 48.2 Hz, +52 cents).
- **Steady warm tones** (a held note with dominant fundamental and modest
  upper partials) are a genuine signal that must stay readable; a perfectly
  steady synthetic vowel at the same pitch is indistinguishable from it
  (accepted limitation below).

### What changed

- New `lib/services/pitch_noise_gate.dart` (`PitchNoiseGate`), wired only
  in `lib/services/audio_pitch_source.dart`: every 8 kHz window from
  `PcmPitchWindows` goes through `_gate.process(window, timestamp: ...)`
  before reaching the controller; `_gate.reset()` runs in `start()`,
  `stop()` and `dispose()`. `MockPitchSource`, widget tests, direct
  controller tests and `test/tail_stability_test.dart` (which relays raw
  synthetic windows) are untouched, so all existing smoothing/controller
  contracts keep their exact inputs.
- The gate inspects each window alongside the detector (YIN stays
  unchanged, `flutter analyze`, benchmark and detector calibration intact):
  - **Harmonic purity** — fraction of Hann-windowed AC energy within ±1
    DFT bin of the candidate's harmonics (`cleanPurity = 0.95`). A frame
    with hum on top is accepted when the energy on the union of the
    candidate and 50/60 Hz harmonic grids reaches `cleanUnionPurity = 0.94`
    and the candidate's own fundamental holds at least
    `cleanHumFundamentalShare = 0.28` of its band.
  - **Chirp and envelope slope** — first/second half-window period
    disagreement ≤ `cleanChirpCents = 12` and relative RMS change ≤
    `cleanEnvelopeSlope = 0.6` (speech sweeps and thumps fail).
  - **Mains hum** — detections within `humToleranceCents = 40` cents of 50
    or 60 Hz, or within 12 cents of 100/120/150/180 Hz, are never clean.
  - **Near-mains low strings** — when the detected or anchored pitch is
    within `nearMainsPurityCents = 350` cents of 50/60 Hz, the Hann purity
    cannot separate hum from the note. An exact harmonic projection
    (rectangular window, harmonics at exact k·f0) must reach
    `nearMainsPurePurity = 0.98` before a frame may move the anchor.
    Within `humMixedTrustCents = 6` cents of the anchor the frame keeps its
    confidence; farther hum-pulled frames hold the anchor at
    `holdConfidence = 0.7` instead of walking toward the mains.
  - **Harmonic shape for new pitches** — a new candidate needs
    `secondShare ≥ 0.20` and `thirdShare ≥ 0.05`, or the warm-tone branch
    (`fundamentalShare ≥ 0.45`, `secondShare ≥ 0.08`,
    `thirdShare ≥ 0.03`, not within 150 cents of mains). Subharmonic slips
    of hum leave gaps at the candidate's own low harmonics and fail.
  - **Onset / tail guards** — a window level rise (> 1.5× the lowest of the
    last 4 frames, held 12 frames) marks a pluck onset. Without an onset:
    a subharmonic candidate within 35 cents of anchor/k (k = 2…14) is
    rejected unless it looks like its own note (≥ 78% of its band off the
    anchor grid, ≤ 25% at the anchor fundamental, ≥ 8% own fundamental and
    not within 60 cents of mains); a far candidate in a tail below 50% of
    the anchor's peak level is rejected; a near-mains candidate is rejected
    while the hum grid holds > 35% of the window energy.
  - **Acquisition / switch confirmation** — a clean new pitch needs 2
    consecutive agreeing frames (within 10 cents) from silence or 3 frames
    when switching away from a locked string; while waiting the old reading
    is held. The first note after silence must also pass harmonic shape and
    carry at least 8% (with onset) or 18% (without) of its band at its own
    fundamental.
  - **Bounded hold** — non-clean frames within 50 cents of the anchor are
    forwarded damped (confidence capped at 0.7, up to 48 frames, except
    near-mains anchors which hold); anything else (hum, far pitch, octave
    slip, silence) holds the anchor at 0.7 for up to 64 frames (≈ 2.05 s)
    and then goes silent. When the window level drops below 25% of the
    anchor level the hold is cut to 6 frames (≈ 0.19 s). Only a true quiet
    frame with no usable detection forgets an exhausted anchor, so idle
    noise can never be acquired and a hum-dominated tail can never
    re-acquire as a fresh lower pitch.
- The `PitchNoiseGate` doc comment documents every check, constant and the
  hold/reject policy; the controller, stabilizer, persistence schema
  (`tuner_state_v1`), theme and audio capture config are unchanged.

### Tests and verification

- New support: `test/support/noise_sources.dart` (white, pink, brown,
  harmonics mains hum, formant-shaped babble, warm steady tone, mix/add),
  `test/support/gate_relay.dart` (production `PcmPitchWindows` → gate →
  `TunerController` relay with frame timeline, chimes and error metrics).
- New `test/pitch_noise_gate_test.dart` (10 tests): no acquisition on
  white/pink/brown noise, hum, modulated hum and babble; thumps/clicks
  rejected; warm sustained tone acquired after one confirming frame; clean
  pluck acquired after two frames; low strings next to mains (B1 clean,
  F#1 + hum pull held at anchor); string switch waits 3 agreeing frames;
  hum-mixed frames far from anchor capped and anchor kept; bounded hold and
  quiet reset; quiet windows cut hold; `reset()`.
- New `test/noise_robustness_test.dart` (7 controller-level tests over the
  real window pipeline):
  - 6 open strings × {white 0.01, pink 0.007, hum 50/60 Hz 0.004,
    babble 0.008}: ≥ 130 active frames, one string, zero wrong frames, one
    chime, max error < 12 cents, max step < 10 cents.
  - 12 strong-hum cases (up to 0.03 RMS): never slips onto a subharmonic,
    zero wrong frames, at most one chime, max error < 12 cents.
  - Low presets MIDI 25/28/30/35 (C#1, E1, F#1, B1) × white/pink/hum
    50/60: stays readable, max error < 15 cents, one chime.
  - Soft/weak plucks (onset RMS 0.02–0.03, thin fundamental) over white,
    pink, hum: ≥ 70 active frames, one chime, max error < 12 cents.
  - Noise before a pluck (hum, babble, white floor): never acquires before
    the note and does not delay it (< 0.5 s after onset).
  - Noise bursts during a held note (hum, white, babble): no drop or
    re-chime, max error < 10 cents, max step < 8 cents.
  - Genuine string switches (11 pairs, gap 1.2–2.3 s, with/without hum):
    settles on the new string within 0.7 s, stays there for 1.5 s, two
    chimes (one per note).
- `flutter analyze` clean; `flutter test` 128 tests pass (111 existing +
  17 new); `dart run tool/pitch_benchmark.dart` detector accuracy, latency,
  stability and throughput unchanged (YIN, windowing, filter and stabilizer
  were not modified).

### Known limitations

- A perfectly steady synthetic vowel at 110 Hz (constant pitch, no syllable
  motion) passes as a clean A2; real babble with pitch movement and the
  synthetic babble generator are rejected.
- Strong hum (0.02–0.03 RMS) on top of a pluck may hold the last clean
  reading and then go silent rather than keep tracking the tail; it never
  shows a wrong string or a wrong-pitch snap.
- Very low custom pitches below the preset range and real phone
  acoustics/microphones still need device verification; all validation here
  is synthetic audio through the production window/gate/controller path.
