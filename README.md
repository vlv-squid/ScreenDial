<div align="center">

<img src="docs/icon.png" width="116" height="116" alt="ScreenDial App Icon">

# ScreenDial

**A lightweight, native, zero-dependency macOS menu bar display manager**

**English** · [简体中文](README_CN.md)

[![Build](https://github.com/vlv-squid/ScreenDial/actions/workflows/release.yml/badge.svg)](https://github.com/vlv-squid/ScreenDial/actions/workflows/release.yml)
![Platform](https://img.shields.io/badge/macOS-15%2B%20%7C%20Apple%20Silicon-16181d?logo=apple)
![Swift](https://img.shields.io/badge/Swift-AppKit%20%2B%20SwiftUI-F05138?logo=swift&logoColor=white)
[![License: MITNC-1.1](https://img.shields.io/badge/License-MITNC--1.1-red.svg)](https://github.com/the-shop/mitnc/blob/v1.1/LICENSE)

[Download DMG](https://github.com/vlv-squid/ScreenDial/releases/latest) · [Features](#features) · [Install](#installation) · [Build Locally](#build-locally) · [Changelog](CHANGELOG.md) · [Report an Issue](https://github.com/vlv-squid/ScreenDial/issues/new/choose)

<br>

<img src="docs/presets.png" width="760" alt="ScreenDial preferences window saving Office, Reading, and Cinema display presets">

</div>

---

Switch HiDPI modes and refresh rates from the menu bar, control per-display brightness and volume with **native `F1/F2/F10–F12` media keys** or custom shortcuts, switch **monitor RGB color gamuts (ICC)** and **DDC `0x14` hardware color presets**, adjust software ultra-low dimming/warmth/gamma/RGB via a unified color pipeline, and automatically restore Office/Reading/Cinema presets on wake or reconnect.

## Features

| Area | Capabilities |
| --- | --- |
| **Display Modes & HiDPI** | Continuous menu bar scaling slider, HiDPI / standard toggle, refresh rate switching, favorite modes, **15-second confirm & rollback**, **universal aspect-matched HiDPI profile derivation** (auto-backup on first write + one-click restore), and custom per-display aliases |
| **Hardware Control (DDC/CI)** | Built-in brightness, software contrast, and built-in speaker volume; external DDC/CI brightness, contrast, and volume with **burst-write coalescing**, arbitrary max-value scaling, scroll-wheel fine tuning, and strict duplicate-ID safety |
| **Color Gamut, Color & HDR** | Unified `ColorEngine` LUT pipeline (ultra-low dimming `20–100%`, contrast, warmth, gamma, RGB gains with clean ColorSync restore on quit); **display-only RGB ICC gamut switcher** (`Display P3`, `sRGB`, `Adobe RGB`, `DCI-P3`, `Rec.709`, `Rec.2020`, etc.); external **DDC `0x14` hardware color presets & `0x16/0x18/0x1A` RGB gains**; public **HDR/EDR status inspection** |
| **Native Media Keys & Shortcuts** | Optional `F1/F2/F10–F12` capture (mouse-under-pointer external screen while keeping built-in native, fixed display, or multi-display sync) plus freely recordable global shortcuts with conflict checking and temporary unbind during recording |
| **HUD, Presets & Recovery** | Non-activating, click-through native HUD on the target screen; Office / Reading / Cinema presets with per-display failure isolation; automatic wake and reconnect restore; privacy-safe Diagnostics & About tab |
| **Zero-Dependency & Updates** | Pure Swift multi-file build (no Xcode project or third-party runtime dependencies); built-in GitHub Releases updater with progress bar, **`SHA256SUMS` / bundle ID / version / `codesign` verification**, and atomic rollback |

<div align="center">

| Displays, Color Gamut & HDR | Diagnostics & About |
| :---: | :---: |
| <img src="docs/displays.png" width="372" alt="Displays tab with ColorEngine sliders, ICC gamut switcher, and HDR status"> | <img src="docs/about.png" width="372" alt="Diagnostics & About tab with MITNC-1.1 and privacy-safe hardware summary"> |

| Brightness HUD | Volume HUD |
| :---: | :---: |
| <img src="docs/brightness.png" width="320" alt="External display brightness HUD"> | <img src="docs/sound.png" width="320" alt="External display volume HUD"> |

</div>

## Installation

### DMG Installer (Recommended)

1. Download `ScreenDial-<version>-arm64.dmg` and `SHA256SUMS` from [Releases](https://github.com/vlv-squid/ScreenDial/releases/latest).
2. *(Optional)* Verify integrity:
   ```sh
   shasum -a 256 -c SHA256SUMS --ignore-missing
   ```
3. Quit any older version, open the DMG, and drag **ScreenDial.app** into **Applications**.
4. Because releases are currently ad-hoc signed (not notarized), allow ScreenDial under **System Settings → Privacy & Security** if prompted, or build locally from source.

> `ScreenDial-<version>-arm64.zip` is also attached to every release for in-app updates and direct extraction.

### Shortcuts & Permissions

<div align="center">
<img src="docs/shortcuts.png" width="720" alt="Shortcut recorder, control target, adjustment step, and HUD toggle">
</div>

| Default Shortcut | Action |
| --- | --- |
| `⌃⌥⌘ ↑ / ↓` | Increase / decrease brightness |
| `⌃⌥⌘ ← / →` | Decrease / increase volume |
| `⌃⌥⌘ 1 / 2 / 3` | Office / Reading / Cinema preset |
| `⌃⌥⌘ ,` | Open Settings |

- **Native media keys (`F1/F2/F10–F12`)**: Off by default. Enable under **Settings → Shortcuts** and grant **Accessibility** permission when guided. When the cursor is on the built-in display in default mode, macOS keeps handling media keys natively to avoid double-stepping.

## Compatibility & Safety Notes

| Feature | Notes |
| --- | --- |
| **External DDC/CI** | Matched uniquely against `DCPAVServiceProxy` by vendor, product, and serial number. Hardware writes pause automatically when duplicate identifiers or mirror conflicts are detected. Single external display is hardware-verified; multi-external routing is unit-tested with simulated topologies. |
| **Color Gamut (ICC) & DDC `0x14`** | ICC switching filters strictly via ColorSync header signatures (`mntr` + `RGB `), hiding CMYK, gray, and filter profiles; one click resets to the system default. DDC `0x14` preset meanings vary by monitor firmware and are only shown when probing reports support. |
| **HDR & Software Color** | macOS offers no public API to toggle HDR on external displays; ScreenDial reports live EDR headroom and links to System Settings. Software color uses a unified Gamma LUT and restores via `CGDisplayRestoreColorSyncSettings()` on reset/quit. |
| **Custom / Universal HiDPI** | Two hardware models have verified exact profiles; other displays derive aspect-matched experimental profiles using `gcd`. Writing `/Library/Displays` requires admin approval and a reboot, with automatic backup to `/Library/Application Support/ScreenDial` and one-click restore under **Display Mode → Restore Original HiDPI Profile…**. |
| **Signing & Updates** | Currently ad-hoc signed without Apple notarization. In-app updates verify `SHA256SUMS`, bundle ID, version, and `codesign --verify --strict --deep` before atomic replacement. |

## Build Locally

Requirements: Apple Silicon, macOS 15+, Xcode Command Line Tools (developed and tested on macOS 27, Swift 6.4).

```sh
git clone https://github.com/vlv-squid/ScreenDial.git
cd ScreenDial
zsh Scripts/test.sh     # Zero-hardware-write multi-file test suite
zsh Scripts/build.sh    # Multi-file swiftc build & ad-hoc sign ScreenDial.app
zsh Scripts/package.sh  # Build dist/ DMG, ZIP, and SHA256SUMS
open ScreenDial.app
```

Read-only hardware & HDR diagnostics (serial numbers are omitted):

```sh
./ScreenDial.app/Contents/MacOS/ScreenDial --diagnose
```

## Project Structure

```text
Sources/
  App/        # main.swift, ScreenDial.swift, Controls.swift
  Hardware/   # Hardware.swift, ColorEngine.swift, MediaKeys.swift
  Features/   # Studio.swift, Updater.swift
Tests/        # Tests.swift (zero-hardware-write regression suite)
Scripts/      # Icon.swift, build.sh, test.sh, package.sh
docs/         # App icon and README screenshots
```

## Roadmap

- **V3.4**: Core stability & performance, DDC burst coalescing, native media keys, universal HiDPI derivation, GitHub Releases updater, and DMG packaging
- **V3.5**: Directory restructure & multi-file `swiftc` build, unified `ColorEngine`, HDR/EDR inspection, dedicated Displays tab, and `MITNC-1.1` release bundles
- **V3.6**: Display-only RGB ICC gamut switcher, external DDC `0x14` hardware color presets & RGB gains, and custom display aliases
- **V3.7**: Live in-app English/Chinese switcher (`System / 简体中文 / English` + sidebar `中/EN` toggle), full-height flush sidebar layout & pixel-aligned UI (`820×620`)
- **V3.8+**: Menu bar customization, display arrangement/rotation/primary switching, DDC input-source switching, and automation rules

## License

**Source available under [MIT + No Capture License (MITNC-1.1)](LICENSE) (`LicenseRef-MITNC-1.1`).** This is a source-available license, not OSI open source. All text and data mining rights are reserved (including EU Directive 2019/790 Art. 4(3)), and rights are excluded for Excluded Parties as defined in Section 2 of [LICENSE](LICENSE).

Copyright (c) 2026 vlv-squid. [MITNC-1.1 upstream source](https://github.com/the-shop/mitnc/blob/v1.1/LICENSE).
