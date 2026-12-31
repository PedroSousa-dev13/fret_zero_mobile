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

# FretZero — Version 1.0.3

## 2026-12-31 — Android release with audio focus, sensitivity and tuned-string marks (opencode)

- Version bumped from `1.0.2+3` to `1.0.3+4` in `pubspec.yaml`
  (`versionName` 1.0.3, `versionCode` 4). It ships the three fixes from
  `docs/FretZero-audio-focus-sensitivity-tuned-marks-2026-12-31.md`:
  non-focus-stealing tone playback (`TonePlayer.playbackContext`,
  Android `AndroidAudioFocus.none`, iOS `playAndRecord` + mixing) and
  interruption-agnostic recording (`AudioInterruptionMode.none`, AGC off)
  so capture keeps streaming during reference notes and the in-tune
  chime; lower YIN silence gate (`minRms` 0.008 → 0.0015 on the filtered
  8 kHz window) for quiet/weak-fundamental plucks; session-only green
  squares on manually pinned strings that reached in-tune
  (`tunedStringIndices`). No new dependencies and no persistence changes.
- Build: standard `flutter build apk --release` on 2026-12-31
  (Gradle `assembleRelease`, 83.3 s). Output
  `build/app/outputs/flutter-apk/app-release.apk`, copied to
  `build/app/outputs/flutter-apk/FretZero-1.0.3.apk`.
- APK facts: 49,928,584 bytes (47.62 MB), SHA-256
  `AA12FEA41551F17D23A19ACDEB771C5E78B6D4729A8478461275B823B845A43F`;
  package `com.pedri.afinador`, label `FretZero`, versionName `1.0.3`,
  versionCode `4`, minSdk 24, targetSdk 36, compileSdk 36, native
  arm64-v8a / armeabi-v7a / x86_64; v2-signed with the local Android
  Debug certificate (SHA-256
  `fd61827643cf981a2a180f7c8924ad75dc2e75e93a6126caa37a22959fd1d433`).
- Verification: `flutter analyze` clean, 93 tests pass; APK metadata and
  signer checked with aapt2 and apksigner. No physical-device install or
  real-guitar check was performed for this build yet.
- Release: GitHub Release `v1.0.3` ("FretZero v1.0.3 — APK Android") with
  asset `FretZero-1.0.3.apk` at
  https://github.com/PedroSousa-dev13/fret_zero_mobile/releases/tag/v1.0.3.
