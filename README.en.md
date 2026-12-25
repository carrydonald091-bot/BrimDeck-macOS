<div align="center">

<img src="docs/icon.png" width="96" height="96" alt="BrimDeck macOS Icon" />

# BrimDeck macOS Lightweight

**A pure-native Swift Dynamic Island for macOS — 9-of-9 feature parity with Windows BrimDeck, ultra-low resource usage, and built-in "Restart to update".**

[简体中文](README.md) | [English](README.en.md)

![macOS 13+](https://img.shields.io/badge/macOS-13.0%2B-000000?logo=apple)
![Apple Silicon & Intel](https://img.shields.io/badge/Arch-Universal%20(arm64%20%2B%20x86__64)-4A4A4A)
![Pure Swift](https://img.shields.io/badge/Swift-Pure%20Native-F05138?logo=swift&logoColor=white)
![License: Apache-2.0](https://img.shields.io/badge/License-Apache--2.0-blue.svg)

</div>

---

## Highlights

- **Pure native & featherweight**: Built with SwiftUI + AppKit (no Electron, no WebView), stripped Universal binary (`arm64` + `x86_64`).
- **Near-zero idle footprint**: Demand-driven timers, `Equatable` change-gating, `mtime`-gated macOS notification DB checks, and `NSTrackingArea` hover detection (~`0%–0.3%` idle CPU, ~`30 MB` RSS, `0` idle child processes).
- **All 9 Windows BrimDeck features**:
  1. **AI Usage (Antigravity)**: Gemini 5-hour / Weekly quotas, Claude toggle, today/7-day `$USD` cost, 7-column model breakdown, and trend chart.
  2. **Music**: Apple Music & NetEase Music controls.
  3. **System Monitor**: Per-core CPU bars with peak hold, CPU/network sparklines, memory/SSD/battery, and top apps with real icons.
  4. **Clipboard & File Shelf**: Filtered history (text, URL, code, color swatch, image) and path-only drag-and-drop shelf.
  5. **Device Batteries**: Built-in battery health/cycles/temperature + wireless HID & Bluetooth peripherals (including AirPods L/R/Case).
  6. **Weather**: Open-Meteo current conditions, hourly temperature curve with gradient wash & precipitation bars, daily forecast, and sunrise/sunset/UV/pressure details.
  7. **Notification Center**: Read-only macOS Notification Center feed with real app icons, unread badge, category filter, verification-code copy, and quick add-to-planner.
  8. **Planner**: 6×7 Monday-first month calendar with tri-state markers, day timeline events, per-day to-dos, and dark-safe transparent `NSTextView` notes.
  9. **Settings & Themes**: 11 official BrimDeck themes, Notch/Capsule/Indicator styles, launch at login, and built-in updater controls.
- **In-app "Restart to update"**: Polls GitHub Releases (cookie-less), downloads the Universal `.zip`, verifies `SHA256SUMS.txt` and `codesign`, atomically swaps the `.app` with rollback protection, and relaunches cleanly.

---

## Install

1. Download the latest **`BrimDeck-macOS-vX.Y.Z-Universal.dmg`** from [Releases](https://github.com/carrydonald091-bot/BrimDeck-macOS/releases/latest).
2. Open the DMG and drag **`BrimDeck.app`** into **`Applications`**.
3. Because releases are ad-hoc signed (not Apple-notarized), clear the quarantine flag once if Gatekeeper warns:
   ```bash
   xattr -cr /Applications/BrimDeck.app
   ```
4. Launch BrimDeck and hover or click at the top center of your screen.

---

## Build & Test

Requires **Apple Command Line Tools** on macOS 13.0+:

```bash
./Tests/run_tests.sh                      # Run automated tests
./scripts/build_app.sh --universal --install
./scripts/build_app.sh --native --install # Fast local build
./scripts/build_release.sh 1.5.0          # Produce ZIP, DMG & SHA256SUMS.txt
```

---

## Credits & License

Inspired by and adapted from [MoFeng2223/BrimDeck](https://github.com/MoFeng2223/BrimDeck) (Apache-2.0). Official themes and icon assets originate from the upstream repository. Licensed under [Apache License 2.0](LICENSE).
