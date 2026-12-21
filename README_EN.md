# Mac Mouse & Keyboard Center

<p align="center">
  <a href="README.md">简体中文</a> · <strong>English</strong>
</p>

<p align="center">
  <a href="https://github.com/WhiteCatNa/mac-mouse-center/actions/workflows/ci.yml">
    <img src="https://github.com/WhiteCatNa/mac-mouse-center/actions/workflows/ci.yml/badge.svg" alt="CI" />
  </a>
  <a href="https://github.com/WhiteCatNa/mac-mouse-center/releases/latest">
    <img src="https://img.shields.io/github/v/release/WhiteCatNa/mac-mouse-center?label=Release" alt="Latest Release" />
  </a>
  <a href="LICENSE">
    <img src="https://img.shields.io/badge/License-MIT-blue.svg" alt="MIT License" />
  </a>
  <img src="https://img.shields.io/badge/macOS-13.0%2B%20Universal-black" alt="macOS 13+" />
  <a href="CONTRIBUTING.md">
    <img src="https://img.shields.io/badge/PRs-welcome-brightgreen.svg" alt="PRs Welcome" />
  </a>
</p>

A **zero-dependency, pure native Swift (macOS 13+ Universal Binary)** menu bar control center and CLI for **all external mice and keyboards** on macOS.
Replace bloated Electron/vendor suites with a lightweight ~3 MB native app offering live wireless battery tracking, on-board DPI/polling/LED/button configuration, independent mouse wheel reversal, 120 Hz smooth scrolling, per-app exclusion lists, sleep/wake self-healing, and permission-free kernel-level external keyboard remapping.

---

## Live Screenshots

<p align="center">
  <img src="docs/screenshots/mouse-hardware.png" width="46%" alt="Mouse On-board Hardware Controls (Polling Rate, 5-Stage DPI, LED Colors, Sleep, PAW3395)" />
  &nbsp;&nbsp;
  <img src="docs/screenshots/keyboard-mapping.png" width="46%" alt="Multi-Peripheral Grid & Dedicated External Keyboard Remapping (BLE 5.2 Battery, Alt-Win Swap, Caps Lock, Key Repeat)" />
</p>

---

## Key Features (v4.0)

- **Universal Mouse Enhancements (USB / 2.4G / Bluetooth & BLE)**
  - **Independent External Mouse Wheel Reverse** — reverses discrete mouse wheels while keeping MacBook Trackpad natural scrolling untouched.
  - **120 Hz Smooth Scrolling (Mos-style) + Scroll Multiplier**.
  - **Global Side & Middle Button Remapping** (`⌘[`, `⌘]`, Mission Control, Spaces Left/Right, Copy, Paste, Screenshot, Show Desktop).
  - **Per-App Exclusion List** — automatically bypasses wheel/button interception in CAD, 3D, Remote Desktop, VMs, or games (Blender, AutoCAD, Parallels, RDP, Steam, plus live running-app picker).
  - **Sleep/Wake Self-Healing** — automatically recovers `CGEventTap`, re-applies `hidutil` keyboard mappings, and refreshes hardware state after macOS sleep/wake.
  - **Per-Mouse Pointer Feel Memory**, Battery Sparkline & Runtime Estimator, and Native macOS Low-Battery / Full-Charge Notifications.
- **Universal External Keyboard Controls (Zero Accessibility Permissions)**
  - **Completely Separated Keyboard vs. Mouse UI** — selecting any external keyboard switches *Feel & Map* exclusively to keyboard controls.
  - **Per-Keyboard `hidutil` Kernel Remapping** — swap `Alt ↔ Win/⌘` and remap `Caps Lock → Control / Escape / Disabled` strictly for that external keyboard without affecting the MacBook's built-in keyboard.
  - **Ultra-Fast Key Repeat (`KeyRepeat = 1`), Initial Delay, Continuous Hold-Repeat, and Standard `F1–F12` Toggle**.
  - **Combo 2.4G Receiver Dual-Panel** — seamlessly toggle between Keyboard and Mouse panels on composite 2.4G dongles (e.g., YICHIP `3151:3020`, Logitech Unifying/Bolt).
- **Menu Bar Quick Control Menu + Adaptive Eco Polling + Live Bilingual UI**
  - Left-click opens the main window; **Right-click** opens a native quick menu to inspect batteries, switch DPI stages, change polling rate, or toggle wheel reverse, smooth scroll, and keyboard Windows layout.
  - **Adaptive Eco Polling** slows background polling to `30s+` when hidden and pauses during macOS sleep.
  - **Instant Chinese / English UI Switching** (`System Default / 简体中文 / English`).

---

## Hardware Protocol Support

| Tier | Supported Brands & Devices | Capabilities |
|---|---|---|
| **On-Board R/W + Battery** | **Xiaomi Mouse X1 / X2** (DPI, LED colors, on-board buttons, polling, LOD, Motion Sync), **AULA SC580** (USB/2.4G), **Xiaomi Gaming Mouse 2**, **Logitech HID++ 2.0**, **Razer OpenRazer** | Live battery/charging + verified read-back on-board hardware settings |
| **Wireless Battery Telemetry** | **ASUS ROG / TUF** (mice + keyboards), **Corsair Bragi / Slipstream**, **HyperX NGENUITY**, **SteelSeries**, **CompX Family** (VGN, VXE, ATK, MCHOSE, Pulsar, Hitscan, Lamzu, G-Wolves 8K), **WLmouse / G-Wolves 64B**, **Xiaomi Wireless Mouse 4 Pro**, **Apple Magic**, and **all BLE mice & keyboards** | Live battery %, charging state, history sparkline & alerts |
| **Universal OS Controls** | **Every USB / 2.4G / Bluetooth mouse & keyboard** (60+ vendor catalog) | Wheel reverse, smooth scroll, side-button remapping, app exclusions, pointer feel, keyboard remapping |
| **Declarative JSON v2 Plugins** | Any HID peripheral with a vendor channel | Zero-compile `~/.config/mac-mouse-center/protocols.json` supporting `sum16_le` / `sum8` / `xor8` / `compx_0x55` / `aula_neg_sum8` checksums and `u8` / `u8_mask` / `u16_le_tenths` / `mv_u16_le` encodings |

---

## Installation

### Download Release DMG (Recommended)
Grab `MacMouseCenter-4.0.0-macos-universal.dmg` (Apple Silicon + Intel, macOS 13.0+) from [GitHub Releases](https://github.com/WhiteCatNa/mac-mouse-center/releases/latest) and drag **MacMouseCenter.app** into **Applications**.

> If macOS Gatekeeper warns on first launch (ad-hoc signed open-source build), right-click → **Open**, or run:
> ```bash
> xattr -cr /Applications/MacMouseCenter.app
> ```

### Homebrew Cask
```bash
brew install --cask https://raw.githubusercontent.com/WhiteCatNa/mac-mouse-center/main/Casks/mac-mouse-center.rb
```

### Build from Source (Zero Dependencies / SwiftPM)
```bash
git clone https://github.com/WhiteCatNa/mac-mouse-center.git
cd mac-mouse-center
swift test           # SwiftPM + Swift Testing suite
./build.sh           # Native app + CLI + 170 Core & System Mock tests
./scripts/package.sh # Universal Binary (arm64 + x86_64) DMG & ZIP
```

---

## CLI Quick Reference (`mac-mouse-center`)

```bash
mac-mouse-center -v                                             # Full hardware & HID descriptor scan
mac-mouse-center drivers                                        # List registered modular brand drivers
mac-mouse-center validate-protocols examples/protocols.example.json # Validate declarative JSON v2 rules
mac-mouse-center settings                                       # Read live on-board mouse hardware settings
mac-mouse-center set-rate 1000 && mac-mouse-center set-dpi 1600 # Verified write + read-back
mac-mouse-center set-keyboard --swap-alt-cmd on --caps escape   # Per-keyboard hidutil remapping
```

---

## Contributing a Brand Driver

Adding a new wireless brand is modular and testable without physical hardware:
1. Implement `PeripheralDriver` in `Sources/MacMouseSystem/Drivers/` using `HidDeviceTransport`.
2. Register it in `DriverRegistry.builtInDrivers()` (`Sources/MacMouseSystem/DriverRegistry.swift`).
3. Add an integration test using `MockHidTransport` in `Tests/` and open a Pull Request! See [CONTRIBUTING.md](CONTRIBUTING.md).

---

## License

Released under the [MIT License](LICENSE).
