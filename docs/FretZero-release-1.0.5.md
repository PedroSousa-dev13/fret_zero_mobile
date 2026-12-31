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

# FretZero — Version 1.0.5

## 2026-12-31 — Android release with stable decaying-tail readings (opencode)

- Version bumped from `1.0.4+5` to `1.0.5+6` in `pubspec.yaml`
  (`versionName` 1.0.5, `versionCode` 6). It ships the fixes from
  `docs/FretZero-tail-stability-2026-12-31.md`: `YinPitchDetector`
  subharmonic correction on chosen period multiples (removes octave and
  twelfth errors in the low-SNR tail) and the new `ReadingStabilizer`
  (confidence-aware damping/confirmation, 3-frame dropout hold after weak
  readings, single-frame clearing after trusted ones, held Hz/note during
  weak target switches) wired into `TunerController`; the live Hz readout
  uses `readingFrequencyHz`. No new dependencies and no persistence
  changes.
- Build: standard `flutter build apk --release` on 2026-12-31
  (Gradle `assembleRelease`, 131.1 s). Output
  `build/app/outputs/flutter-apk/app-release.apk`, copied to
  `build/app/outputs/flutter-apk/FretZero-1.0.5.apk`.
- APK facts: 50,010,416 bytes (47.7 MB), SHA-256
  `912CFD8F20A67F2E7AC2EBC5E3D798E09F56A192646631465EF403AD84EAE0F5`;
  package `com.pedri.afinador`, label `FretZero`, versionName `1.0.5`,
  versionCode `6`, minSdk 24, targetSdk 36, compileSdk 36, native
  arm64-v8a / armeabi-v7a / x86_64; v2-signed with the local Android
  Debug certificate (SHA-256
  `fd61827643cf981a2a180f7c8924ad75dc2e75e93a6126caa37a22959fd1d433`).
- Verification: `flutter analyze` clean, 103 tests pass; APK metadata and
  signer checked with aapt2 and apksigner. No physical-device install or
  real-guitar check was performed for this build yet.
- Release: commit `e5156b5` on `main`, tag `v1.0.5`; GitHub Release
  `v1.0.5` ("FretZero v1.0.5 — APK Android") with asset
  `FretZero-1.0.5.apk` at
  https://github.com/PedroSousa-dev13/fret_zero_mobile/releases/tag/v1.0.5.
