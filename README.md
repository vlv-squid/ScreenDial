<div align="center">

<img src="docs/media/hero-en.jpg" width="100%" alt="ScreenDial on two displays with one continuous wallpaper">

**Control both displays with your Mac’s brightness keys. Switch HiDPI modes and refresh rates from the menu bar.**

**English** · [简体中文](README_CN.md)

[![Build](https://github.com/vlv-squid/ScreenDial/actions/workflows/release.yml/badge.svg)](https://github.com/vlv-squid/ScreenDial/actions/workflows/release.yml)
![Platform](https://img.shields.io/badge/macOS-15%2B%20%7C%20Apple%20Silicon-16181d?logo=apple)
![Swift](https://img.shields.io/badge/Swift-AppKit%20%2B%20SwiftUI-F05138?logo=swift&logoColor=white)
[![License: MITNC-1.1](https://img.shields.io/badge/License-MITNC--1.1-red.svg)](LICENSE)

[Download DMG](https://github.com/vlv-squid/ScreenDial/releases/latest) · [Features](#features) · [Install](#installation) · [Build Locally](#build-locally) · [Changelog](CHANGELOG.md) · [Report an Issue](https://github.com/vlv-squid/ScreenDial/issues/new/choose)

[Website](https://vlv-squid.github.io/ScreenDial/) · [24-second demo](https://vlv-squid.github.io/ScreenDial/#demo) · [v3.13.0](https://github.com/vlv-squid/ScreenDial/releases/tag/v3.13.0)

</div>

---

## 3.13.0 · Layout recall, menu customization and preset copies

![Menu customization](docs/media/settings-en.png)

- **Remember a desktop** — Apply a multi-display layout and click **Remember**. At launch, wake or reconnect, ScreenDial matches display identities and logical sizes before restoring arrangement and main display. Each set has one record. Confirming a new arrangement updates a remembered set. Pause recall or forget a record under **Recovery**. Layout recall leaves rotation and resolution alone and runs separately from parameter recovery.
- **Customize menus** — Under **Menu Layout**, move features with the arrows and hide them with switches. Hold Option when opening the menu to temporarily reveal hidden supported items. Settings and Quit stay available.
- **Reuse presets** — Rename with the pencil or create a separate copy with the plus icon. Copies can be saved, applied, deleted or selected for recovery. The three original shortcut assignments remain intact.

Run `zsh Scripts/test.sh` for automated tests. Run `zsh Scripts/test-layout.sh` manually on a Mac with one built-in display only. It temporarily adds a virtual screen, changes the main display and simulates reconnection. Windows may move.

<details>
<summary>Display setup, key permissions, HDR and hardware test notes</summary>

## Display arrangement and presets

![Display arrangement panel](docs/layout-312.png)

In **Settings → Displays**, choose **Identify** to show display numbers. Drag the previews to snap their edges together. Choose the main display (white bar), then **Apply Layout**. Alternatively, choose **Make Main Display** in the menu bar. Confirm within 15 seconds or the app will try to restore the original layout.

Save a preset to capture external rotation, arrangement and main display. Resave older presets to include the new fields. Only manual preset application restores orientation and placement. Mirroring, ambiguous identities, inactive displays and mismatched display sets prevent layout restoration.

## Persistent brightness helper and external rotation

1. Under **Settings → Keyboard Shortcuts**, enable software brightness following and choose **Enable ScreenDialKeys**.
2. Add the selected **ScreenDialKeys.app** to **System Settings → Privacy & Security → Input Monitoring**, grant access, and reopen ScreenDial. Look for **ScreenDialKeys connected**.
3. Replace the main app normally. Keep the installed helper at `~/Library/Application Support/ScreenDial/ScreenDialKeys.app` and retain the app preferences.

The helper reports brightness direction and connection status only. It stops when following is off, no external display is present, full capture takes over, or ScreenDial exits. Initial migration needs separate consent. Replacing the helper or resetting privacy permissions may require renewed consent. Accessibility for full capture remains separate.

**Rotation** — Expand an external display in the menu or open **Settings → Displays**. Choose 0°, 90°, 180° or 270°. Confirm within 15 seconds or ScreenDial attempts to restore the original orientation. Direct rotation excludes internal, mirrored, ambiguous and unsupported displays. This feature uses a private macOS interface.

On an M4 Mac mini with a Xiaomi G Pro 27U, 90°, 180° and 270° all retained 160 Hz and 10-bit HDR10. Each unconfirmed rotation automatically returned to the original 0° orientation.

## 3.10.0 · Follow brightness keys

**Settings → Shortcuts → Follow brightness keys for software dimming** is on by default. F1/F2 use the selected step for software-dimmed external displays (20–100%). Standard function-key layouts may require Fn.

- Follow mode leaves volume, mute and built-in brightness to macOS. It respects the cursor, fixed display or sync target. Active full capture takes priority to prevent double adjustments.
- macOS manages built-in HDR playback automatically. Current EDR headroom does not indicate an HDR switch.

### Single presses and permissions

| Action | Expected result at the default step |
| --- | --- |
| Tap brightness down | 100% → 95% |
| Hold the key or receive repeat events | No auto-repeat in follow mode |
| Release and tap brightness up | 95% → 100% |

Keyboard Shortcuts shows the most recent brightness key received. If no feedback appears, check permissions and the display target. If feedback appears without a change, check that the external display uses software dimming and is within its adjustment range. Full capture uses a separate Accessibility permission.

> **Upgrading**　3.10.0 uses ad-hoc signing. macOS may require renewed consent. Quit the old version and replace it in place. If the toggle is on but keys do nothing, remove the old Input Monitoring entry with the minus button, drag in the installed ScreenDial.app, enable it, then quit and reopen the app.

Tested with an M4 Mac mini, Bluetooth Magic Keyboard and Xiaomi G Pro 27U. One isolated down press moved both the menu and the output curve from 100% to 95%, with no further drop for 12 seconds. Software dimming leaves the monitor backlight unchanged.

## 3.9.0 · HDR10 and SDR

Choose **High Dynamic Range** under an external display in the menu bar or open **Settings → Displays → HDR**. The screen may briefly go black. Confirm within 15 seconds to keep the new signal. Otherwise ScreenDial attempts to restore the original mode.

- The menu reads the active output signal. EDR headroom and the macOS HDR preference can differ from that signal.
- ScreenDial matches resolution, refresh rate, VRR and encoding, preferring the original bit depth. Direct switching is unavailable for mirrored or ambiguous displays and incompatible modes.
- HDR10 and SDR remember software dimming and contrast separately. Save a preset again to include the output format. Older presets leave HDR unchanged. Wake and reconnect use automatic readback without a confirmation dialog.
- Private macOS APIs may change. Verified over HDMI on an M4 Mac mini and REDMI G Pro 27U at 4K, 160 Hz fixed, 10-bit 4:4:4.

## 3.8.0 · Adaptive external display controls

ScreenDial checks each control independently. After three unsuccessful reads, only the affected control changes.

| Monitor response | Menu behavior |
| --- | --- |
| DDC/CI available | Adjust the corresponding hardware value directly |
| Brightness or contrast unavailable | Software dimming (20–100%) or software contrast (70–130%). 100% is neutral |
| Monitor volume unavailable | Hide the monitor slider and keep available Mac audio controls. System volume does not change the monitor’s speaker setting |

Software adjustments can affect HDR range. After changing cables or enabling DDC/CI, choose **Color & Gamut → Retry hardware controls**. Run the executable with `--check-controls` for a read-only report.

**REDMI G Pro 27U (beta)** On the tested XMI product ID 10163, open **Color & Gamut → Redmi remote** and enter the display’s Bonjour hostname (`MiTV-….local`). Use `dns-sd -B _airkan._tcp local.` to find devices and `dns-sd -L "device name" _airkan._tcp local.` to look up a hostname. The optional remote sends relative volume keys over plain HTTP on a trusted LAN. It is off by default and independent of shortcuts and presets.

## Adjust two displays together

1. Enable DDC/CI in the monitor’s on-screen menu. Check that ScreenDial can adjust its brightness.
2. In **Settings → Shortcuts**, enable native media key capture, grant Accessibility access when prompted and select the multi-display sync target.
3. Press F1 or F2 to adjust brightness. Open **Presets** and save your settings for each display under Office, Reading or Cinema.

<img src="docs/presets-en.png" width="760" alt="Office, Reading and Cinema presets with separate settings for two displays">

</details>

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

| Displays, color profiles and HDR | Recovery after wake or reconnect |
| :---: | :---: |
| <img src="docs/displays-en.png" width="372" alt="Displays tab with ColorEngine sliders, ICC gamut switcher, and HDR status"> | <img src="docs/recovery-en.png" width="372" alt="Choose which preset to restore after wake or reconnect"> |

| Brightness HUD | Volume HUD |
| :---: | :---: |
| <img src="docs/brightness.png" width="320" alt="External display brightness HUD"> | <img src="docs/sound.png" width="320" alt="External display volume HUD"> |

</div>

## Installation

### Homebrew

[Tap and uninstall instructions](https://github.com/vlv-squid/homebrew-screendial)

```sh
brew install --cask vlv-squid/screendial/screendial
```

Quit ScreenDial before updating

```sh
brew update && brew upgrade --cask screendial
```

This is a project-maintained third-party tap. Quit and move any manually installed copy aside first. Use Homebrew for future updates. Builds are ad hoc signed and unnotarized. Verify the source before opening if macOS blocks first launch.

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
<img src="docs/shortcuts-en.png" width="720" alt="Shortcut recorder, control target, adjustment step, and HUD toggle">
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
| **HDR & Software Color** | Direct HDR10 / SDR switching for compatible outputs, with separate EDR headroom readings. Software color uses a unified Gamma LUT and restores via `CGDisplayRestoreColorSyncSettings()` on reset/quit. |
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

## Release history and roadmap

- **V3.4**: Core stability & performance, DDC burst coalescing, native media keys, universal HiDPI derivation, GitHub Releases updater, and DMG packaging
- **V3.5**: Directory restructure & multi-file `swiftc` build, unified `ColorEngine`, HDR/EDR inspection, dedicated Displays tab, and `MITNC-1.1` release bundles
- **V3.6**: Display-only RGB ICC gamut switcher, external DDC `0x14` hardware color presets & RGB gains, and custom display aliases
- **V3.7**: Live in-app English/Chinese switcher (`System / 简体中文 / English` + sidebar `中/EN` toggle), full-height flush sidebar layout & pixel-aligned UI (`820×620`)
- **V4.0+**: Menu bar customization, DDC input-source switching, and automation rules

## License

**Source available under [MIT + No Capture License (MITNC-1.1)](LICENSE) (`LicenseRef-MITNC-1.1`).** This is a source-available license, not OSI open source. All text and data mining rights are reserved (including EU Directive 2019/790 Art. 4(3)), and rights are excluded for Excluded Parties as defined in Section 2 of [LICENSE](LICENSE).

Copyright (c) 2026 vlv-squid. [MITNC-1.1 upstream source](https://github.com/the-shop/mitnc/blob/v1.1/LICENSE).
