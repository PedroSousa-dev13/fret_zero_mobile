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

# FretZero — Version 1.0.2

## 2026-12-31 — Android release with the new pitch pipeline (opencode)

- Version bumped from `1.0.1+2` to `1.0.2+3` in `pubspec.yaml`
  (`versionName` 1.0.2, `versionCode` 3). It ships the pitch-pipeline
  changes from commit `9fc2810`: 1024-sample window at a 256-sample hop
  (32 ms, ~31 frames/s), 21-tap 700 Hz `PitchLowPass`, lazy early-exit
  YIN with difference-function parabolic interpolation and the
  gap-adaptive `CentsSmoother` (see
  `docs/FretZero-pitch-latency-precision-2026-12-31.md`). No UI,
  persistence or dependency changes in this release.
- Build: standard `flutter build apk --release` on 2026-12-31
  (Gradle `assembleRelease`, 120 s). Output
  `build/app/outputs/flutter-apk/app-release.apk`, copied to
  `build/app/outputs/flutter-apk/FretZero-1.0.2.apk`.
- APK facts: 49,928,584 bytes (47.62 MB), SHA-256
  `29FD3C80D4289EF4C54E44C93284A8DD96951CEC56DA1591A163A4BD0E0CAD1B`;
  package `com.pedri.afinador`, label `FretZero`, versionName `1.0.2`,
  versionCode `3`, minSdk 24, targetSdk 36, compileSdk 36, native
  arm64-v8a / armeabi-v7a / x86_64; v2-signed with the local Android
  Debug certificate (SHA-256
  `fd61827643cf981a2a180f7c8924ad75dc2e75e93a6126caa37a22959fd1d433`).
- Verification: `flutter analyze` clean, 86 tests pass (same sources as
  `9fc2810`); APK metadata and signer checked with aapt2 and apksigner.
  No physical-device install or real-guitar calibration was performed
  for this build yet.
- Release: GitHub Release `v1.0.2` ("FretZero v1.0.2 — APK Android") with
  asset `FretZero-1.0.2.apk` at
  https://github.com/PedroSousa-dev13/fret_zero_mobile/releases/tag/v1.0.2.

The external project vault is outside the writable workspace. This record
is staged in the project for the vault.
