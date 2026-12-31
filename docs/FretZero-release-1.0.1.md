---
project: Afinador
type: registo
tags:
  - afinador
  - branding
  - release
status: ativo
updated: 2026-12-31
---

# FretZero — Version 1.0.1

## 2026-12-31 — Brand and Android package

- Codex selected FretZero as the display name and generated an original
  tuning-fork icon with a green indicator. The master PNG is in
  `branding/FretZero-icon.png`. Android, iOS and Windows icon assets
  and display names were updated. The existing application ID and Dart
  package remain unchanged to preserve app data.
- The Android release is version 1.0.1, build number 2. Because the normal
  Flutter CLI cannot write into the installed SDK under the workspace
  restrictions, the Flutter frontend and gen_snapshot tools compiled
  current Dart sources directly for ARM64, ARMv7 and x86-64.
  The existing unchanged Android host and plugin binaries were reused,
  launcher resources and manifest updated, and the package aligned and
  signed with the same local debug certificate.
- Output: `build/app/outputs/flutter-apk/FretZero-1.0.1.apk`.
  The standard `app-release.apk` path contains an identical file.
- Verification: 73 tests passed, APK entry CRCs verified, expected changed
  members checked, 16 KiB native library alignment verified, v2/v3
  signatures verified, version, launcher label and all launcher densities
  confirmed through aapt2. No device was connected for runtime installation.
  Store signing and brand availability checks remain pending.
- SHA-256: `034CABC78688C5F65D6C7A950A5A4429EE733D4D1A7DD19F72BB04A5B63D6221`.

The external project vault is outside the writable workspace. This record
is staged in the project for the vault.
