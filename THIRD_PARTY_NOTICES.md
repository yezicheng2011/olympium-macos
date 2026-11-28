# Third-Party Notices — Olympium for macOS (Universal2)

## First-Party Code
All first-party Swift source code and Universal2 packaging scripts in this repository are licensed under **Apache License, Version 2.0** ([LICENSE](LICENSE), [NOTICE](NOTICE)).

## Third-Party Components & External Runtimes

| Component | Role on macOS | License | Distribution / Link Model |
| :--- | :--- | :--- | :--- |
| **Swift Standard Library & SwiftPM** | Language runtime & Universal2 (`arm64` + `x86_64`) build system | **Apache-2.0 with Runtime Library Exception** | System toolchain / macOS runtime |
| **Apple AppKit / Foundation / LaunchServices / Rosetta 2** | Native macOS GUI, file associations, Intel-on-Apple-Silicon translation | Apple macOS System SDK / OS Frameworks (Proprietary) | Dynamically linked macOS OS components; not redistributed |
| **Wine** (`wine-stable` / CrossOver / Whisky, user-installed) | Automatic background Windows `.exe`/`.msi` execution | **LGPL-2.1-or-later** | Invoked as separate external process (not bundled in `.app`) |
| **Lima** (`limactl`, user-installed) | Lightweight Linux VM for cross-arch Linux `.deb`/`.rpm`/ELF execution | **Apache-2.0** | Invoked as separate external process |
| **QEMU** (`qemu-user-static` inside Linux guest, user-installed) | Cross-architecture `x86`/`x86_64`/`arm32`/`arm64` translation | **GPL-2.0-only** | Runs inside external Linux guest; not linked into `OlympiumMac` |
| **Android Platform Tools (`adb`)** (user-installed) | Slim Android `.apk` installation | **Apache-2.0** | Invoked as external CLI process |
| **scrcpy** (user-installed) | Slim Android display mirroring & clipboard sync | **Apache-2.0** | Invoked as external process |
| **microG Services Core (`GmsCore`)** | Open-source GMS APIs for Android runtime (no proprietary Play Store bundled) | **Apache-2.0** | Optional APK staged/installed via ADB |
| **OpenHarmony `hdc`** (user-installed) | Slim OpenHarmony `.hap` installation | **Apache-2.0** | Invoked as external CLI process |

> **Compliance Note**: `Olympium.app` bundles `LICENSE`, `NOTICE`, and `THIRD_PARTY_NOTICES.md` inside `Contents/Resources/Licenses/`. No Apple closed artwork, fonts, or GPL binaries are bundled inside `Olympium.app`.
