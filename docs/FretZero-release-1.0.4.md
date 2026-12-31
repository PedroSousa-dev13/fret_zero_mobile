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

# FretZero — Version 1.0.4

## 2026-12-31 — Android release with pinned focus and green tuned border (opencode)

- Version bumped from `1.0.3+4` to `1.0.4+5` in `pubspec.yaml`
  (`versionName` 1.0.4, `versionCode` 5). It ships the fixes from
  `docs/FretZero-pinned-focus-green-border-2026-12-31.md`: manual mode
  locks the target onto the pinned string (no wrong-string switch or
  notice; `TunerState.wrongString` and the `wrongString` colour branch
  removed; big note shows the pinned note), and the tuned-string marker
  is a 2 px green border on the string key instead of a 6 px square. No
  new dependencies and no persistence changes.
- Build: standard `flutter build apk --release` on 2026-12-31
  (Gradle `assembleRelease`, 83.3 s). Output
  `build/app/outputs/flutter-apk/app-release.apk`, copied to
  `build/app/outputs/flutter-apk/FretZero-1.0.4.apk`.
- APK facts: 49,928,492 bytes (47.62 MB), SHA-256
  `CBE0FBAA7B229089774CB78E33C413513EDB089F364B9738717BCA5A94BB822F`;
  package `com.pedri.afinador`, label `FretZero`, versionName `1.0.4`,
  versionCode `5`, minSdk 24, targetSdk 36, compileSdk 36, native
  arm64-v8a / armeabi-v7a / x86_64; v2-signed with the local Android
  Debug certificate (SHA-256
  `fd61827643cf981a2a180f7c8924ad75dc2e75e93a6126caa37a22959fd1d433`).
- Verification: `flutter analyze` clean, 93 tests pass; APK metadata and
  signer checked with aapt2 and apksigner. No physical-device install or
  real-guitar check was performed for this build yet.
- Release: GitHub Release `v1.0.4` ("FretZero v1.0.4 — APK Android") with
  asset `FretZero-1.0.4.apk` at
  https://github.com/PedroSousa-dev13/fret_zero_mobile/releases/tag/v1.0.4.
