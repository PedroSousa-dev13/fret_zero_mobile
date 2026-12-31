---
project: Afinador
type: registo
tags:
  - afinador
  - release
  - android
status: ativo
updated: 2026-12-31
---

# FretZero — Version 1.0.7

## 2026-12-31 — Android release with the microphone noise gate (opencode)

- Version bumped from `1.0.6+7` to `1.0.7+8` in `pubspec.yaml`
  (`versionName` 1.0.7, `versionCode` 8). It ships the changes from
  `docs/FretZero-noise-gate-2026-12-31.md`: new `PitchNoiseGate` on the
  real microphone path (`AudioPitchSource` only; `MockPitchSource`,
  controller tests and the stabilizer contracts untouched) rejecting
  white/pink/brown noise, 50/60 Hz mains hum and harmonics, babble,
  handling thumps, noise bursts and hum-locked subharmonic slips; clean
  acquisition needs 2 agreeing frames from silence / 3 to switch strings;
  hum-mixed frames keep full confidence only within 6 cents of the anchor
  and otherwise hold it (bounded hold, quiet reset); near-mains low strings
  (E1, F#1, A#1, B1) additionally require exact harmonic purity ≥ 0.98 to
  move the anchor so hum cannot pull them toward 50/60 Hz. No new
  dependencies and no persistence changes (`tuner_state_v1` unchanged).
- Build: standard `flutter build apk --release` on 2026-12-31
  (Gradle `assembleRelease`, 61.9 s). Output
  `build/app/outputs/flutter-apk/app-release.apk`, copied to
  `build/app/outputs/flutter-apk/FretZero-1.0.7.apk`.
- APK facts: 50,108,720 bytes (47.8 MB), SHA-256
  `557C61F4D02947632E14B4790A73BF8163EF792DBD7BE0BF31329883F84D6D83`;
  package `com.pedri.afinador`, label `FretZero`, versionName `1.0.7`,
  versionCode `8`, minSdk 24, targetSdk 36, compileSdk 36, native
  arm64-v8a / armeabi-v7a / x86_64; v2-signed with the local Android
  Debug certificate (SHA-256
  `fd61827643cf981a2a180f7c8924ad75dc2e75e93a6126caa37a22959fd1d433`).
- Verification: `flutter analyze` clean, 128 tests pass (111 existing +
  17 new gate/robustness tests); `dart run tool/pitch_benchmark.dart`
  detector accuracy/latency/stability/throughput unchanged; APK metadata,
  ABIs and signer checked with aapt2 and apksigner; GitHub asset digest
  verified. No physical-device install or real-guitar check was performed
  for this build yet.
- Release: commit `cba48dc` on `main`, tag `v1.0.7`; GitHub Release
  `v1.0.7` ("FretZero v1.0.7 — APK Android") with asset
  `FretZero-1.0.7.apk` at
  https://github.com/PedroSousa-dev13/fret_zero_mobile/releases/tag/v1.0.7.
