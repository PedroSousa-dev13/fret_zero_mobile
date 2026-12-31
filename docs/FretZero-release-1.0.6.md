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

# FretZero — Version 1.0.6

## 2026-12-31 — Android release with decaying-tail convergence, single chime and raw capture (opencode)

- Version bumped from `1.0.5+6` to `1.0.6+7` in `pubspec.yaml`
  (`versionName` 1.0.6, `versionCode` 7). It ships the fixes from
  `docs/FretZero-tail-decay-stability-2026-12-31.md`: `ReadingStabilizer`
  v2 (full-quality frames keep the classic `CentsSmoother` response;
  damped same-target frames use confidence-scaled base alpha with a 6 c
  Huber cap and converge on real drifts; > 100 c gaps hold until 3
  agreeing frames; weak acquire/switch at conf ≥ 0.80 needs 3 consistent
  frames; valid frames never drop the lock; 3-miss dropout hold then clean
  stop), `TunerController` in-tune release hysteresis (3 c) with a
  once-per-reading chime latch, and `buildPitchRecordConfig()` requesting
  `AndroidAudioSource.unprocessed` (Android 7.0+, OEM fallback to
  `DEFAULT`). No new dependencies and no persistence changes.
- Build: standard `flutter build apk --release` on 2026-12-31
  (Gradle `assembleRelease`, 63.6 s). Output
  `build/app/outputs/flutter-apk/app-release.apk`, copied to
  `build/app/outputs/flutter-apk/FretZero-1.0.6.apk`.
- APK facts: 50,010,416 bytes (47.7 MB), SHA-256
  `033D1811235CDD8EB7EBAA8D153BC0192852EF3E2E2D69A754F6E06E11DF6E88`;
  package `com.pedri.afinador`, label `FretZero`, versionName `1.0.6`,
  versionCode `7`, minSdk 24, targetSdk 36, compileSdk 36, native
  arm64-v8a / armeabi-v7a / x86_64; v2-signed with the local Android
  Debug certificate (SHA-256
  `fd61827643cf981a2a180f7c8924ad75dc2e75e93a6126caa37a22959fd1d433`).
- Verification: `flutter analyze` clean, 111 tests pass; APK metadata,
  ABIs and signer checked with aapt2 and apksigner; GitHub asset digest
  verified. No physical-device install or real-guitar check was performed
  for this build yet.
- Release: commit `ee53f62` on `main`, tag `v1.0.6`; GitHub Release
  `v1.0.6` ("FretZero v1.0.6 — APK Android") with asset
  `FretZero-1.0.6.apk` at
  https://github.com/PedroSousa-dev13/fret_zero_mobile/releases/tag/v1.0.6.
