[English](README.md) | [简体中文](README.zh-CN.md)

# almost

**A native macOS 26+ Liquid Glass menu bar utility suite built for Apple Silicon.**

**almost** brings five everyday Mac utilities into a single lightweight, zero-dependency Swift app — combining **Keyboard & Screen Clean Mode**, **Dock Window Preview**, **Apple Silicon System Monitor**, a **Screenshot & Annotation Editor with 11 authentic CC0 camera shutters**, and a **Menu Bar Icon Workshop**, all crafted around native macOS 26+ Liquid Glass and a strict zero-residue architecture.

---

## Highlights

### 1. Keyboard & Screen Clean Mode
- **Strict safety boundary**: Toggling the Clean Mode module in Settings only controls shortcut/panel availability and **never** turns the screen black automatically. Blackout engages only on explicit user action.
- **Multi-display blackout & full input blocking**: Covers every connected display (including hot-plugged monitors), hides the cursor, Dock, and menu bar, and intercepts keyboard, mouse, scroll, media keys, and trackpad gestures via `CGEventTap`.
- **6-tap `⌘ Command` safe unlock**: Requires 6 consecutive pure left/right `⌘ Command` taps within a configurable window (default `1.8s`, adjustable `1.0s–3.0s`); any other key or modifier combo immediately resets the counter to prevent accidental wipes.
- **Fail-safe guards**: Pre-checks Accessibility & Input Monitoring permissions before blackout and monitors event-tap health at runtime so you can never get locked out.

### 2. Dock Window Preview
- **Non-intrusive hover detection**: Reads running Dock icon geometry via Accessibility API across bottom, left, right, and auto-hidden Docks, with a hover corridor and debounce grace period so moving onto preview cards never flickers.
- **Live `ScreenCaptureKit` thumbnails**: Concurrently captures crisp previews across spaces, fullscreen windows, and minimized windows, and gracefully degrades to icon + window metadata cards if Screen Recording is not granted.
- **Instant window actions**: Switch & focus, minimize/restore, zoom-to-fill/restore original frame, or close directly from the preview card, plus a global `⌥⌘D` multi-window overview.

### 3. Apple Silicon System Monitor
- **Compact 2×2 real-time dashboard**: Tracks CPU utilization & P/E-core topology, GPU utilization & Metal device name, dual-engine chip temperature (`AppleSMC` with automatic `IOHIDEventSystem` fallback), and physical memory breakdown (`App / Wired / Compressed`) with kernel memory pressure badges and **Top 2 memory apps**.
- **Flexible menu bar telemetry**: Switch between compact numeric readouts, descriptive labels, or icon-only mode, paired with smooth 30-point sparklines.

### 4. Screenshot, Annotation Editor & 11 CC0 Camera Shutters
- **Fast capture & annotation**: Interactive region/window/fullscreen capture (`⌥⌘S` with customizable presets), built-in annotation editor (shapes, arrows, text, mosaic/blur, step numbers, crop), floating pin windows, and OCR.
- **0ms pre-warmed real-camera shutter engine**: Ships with **11 authentic stereo CC0 real-camera shutter recordings** alongside the native macOS shutter and custom audio import:
  - Hasselblad 500C · Fujifilm X100S · Leica M10 · Canon AE-1 · Polaroid SX-70 · Olympus Trip 35 · Nikon FM2 · Canon 5D Mark II · Sony A7 III · Rolleiflex · Nikon F4 Wind

### 5. Menu Bar Icon Workshop
- Customize your menu bar presence with **3 curated studio vector packs (18 icons)**, classic styles, or your own **Emoji / PNG / SVG** assets at 18×18 Retina resolution with template or full-color rendering modes.

### 6. Native Liquid Glass & Zero-Residue Architecture
- Built with native macOS 26+ `.glassEffect` surfaces, restrained spring micro-interactions with full **Reduce Motion** adaptation, and multi-display hotplug window guards.
- Every module runs through a unified `FeatureSwitchboard`: disabling any feature immediately tears down its timers, event taps, capture tasks, and sensor handles — leaving zero background residue.

---

## Architecture

Zero external Swift Package dependencies:

```text
almost/
├── Package.swift                  # SwiftPM manifest (macOS 26.0+, HIDEventSystem C bridge, Swift Testing)
├── Sources/
│   ├── HIDEventSystem/            # Modular C bridge for Apple Silicon IOHID temperature sensors
│   └── almost/
│       ├── App/                   # AppDelegate, StatusItemController, MenuPopover, 7-tab Settings Center
│       ├── Core/                  # Design tokens, FeatureToggles, FeatureSwitchboard, Permissions, Icon Workshop
│       ├── CleanMode/             # Multi-display blackout overlay, CGEventTap blocker, 6-tap Command detector
│       ├── DockPreview/           # Accessibility Dock hit-testing, hover corridor, ScreenCaptureKit thumbnails
│       ├── SystemMonitor/         # Mach CPU/Memory, IOAccelerator GPU, AppleSMC/IOHID temperature readers
│       ├── Screenshot/            # Capture overlay, annotation editor, pin/OCR, 0ms CC0 shutter sound engine
│       └── Resources/ShutterSounds/# 11 bundled stereo CC0 camera shutter .wav recordings
├── Tests/
│   └── almostTests/               # Full Swift Testing suite (84 tests)
└── scripts/
    ├── test.sh                    # Runs the full Swift Testing suite (no full Xcode required)
    ├── generate-icon.swift        # Pure CoreGraphics vector renderer for Liquid Glass AppIcon.icns
    ├── setup-signing.sh           # Creates a stable local signing cert so TCC permissions persist across rebuilds
    └── build-app.sh               # Isolated /tmp release build, signing, verification, and optional --install
```

---

## Requirements

- **macOS 26.0+** on **Apple Silicon (`arm64`)**
- **Xcode Command Line Tools** (Swift 5.9 / 6+, **no full Xcode required**)

---

## Quick Start (Build, Test & Install)

```bash
# 1. Clone the repository
git clone https://github.com/Sisyphus731/almost.git
cd almost

# 2. Run the full Swift Testing suite
./scripts/test.sh

# 3. Build, sign with a stable local certificate, and install to /Applications/almost.app
./scripts/build-app.sh --install

# 4. Launch almost
open /Applications/almost.app
```

- **Left-click menu bar icon**: Open the Liquid Glass control panel.
- **Right-click menu bar icon**: Quick context menu.
- **Gear icon or `⌘,`**: Open the 7-tab Settings Center (`General`, `Icon Workshop`, `Screenshot`, `Clean Mode`, `Dock Preview`, `System Monitor`, `Permissions & About`).

### Updating to the Latest Version

```bash
git pull
./scripts/build-app.sh --install
open /Applications/almost.app
```

Your preferences are stored in `UserDefaults`, and `setup-signing.sh` reuses your local signing identity so granted macOS privacy permissions persist cleanly across updates.

---

## macOS Privacy Permissions

Each module requests only the system permission it needs and degrades safely if omitted:

| Permission | System Settings Path | Purpose | Behavior When Not Granted |
| :--- | :--- | :--- | :--- |
| **Accessibility** | `Privacy & Security → Accessibility` | Input blocking in Clean Mode; Dock icon detection & window control in Dock Preview. | Clean Mode refuses blackout with guidance; Dock Preview shows basic metadata. |
| **Input Monitoring** | `Privacy & Security → Input Monitoring` | Detects 6 consecutive `⌘ Command` taps to safely unlock Clean Mode. | Fail-safe blocks entering blackout until granted. |
| **Screen Recording** | `Privacy & Security → Screen Recording` | Live window thumbnails (`ScreenCaptureKit`) and screenshot capture. | Dock Preview degrades gracefully to app icon + window cards; never crashes. |

---

## About This Project & Distribution

- **Built for daily personal use, shared as-is**: **almost** started as a personal menu bar toolkit crafted for my own Apple Silicon workflow and is shared freely under the MIT License. It is provided **AS IS**, with no commercial support commitment (focused PRs matching its native, lightweight ethos are always welcome).
- **Clean source distribution (no Gatekeeper confusion)**: As an independent free open-source project without a paid Apple Developer notarization certificate, **almost** is distributed as zero-dependency source code. Running `./scripts/build-app.sh --install` compiles and locally signs `/Applications/almost.app` in seconds on any macOS 26+ Apple Silicon Mac.

---

## Independence, Audio & Trademark Notice

- **Audio assets**: All 11 bundled camera shutter recordings under `Sources/almost/Resources/ShutterSounds/` are public-domain **CC0** audio assets.
- **No affiliation**: **almost** is a 100% independent open-source project and has no official affiliation, sponsorship, or endorsement from Apple Inc., Hasselblad, Fujifilm, Leica, Canon, Polaroid, Olympus, Nikon, Sony, Rollei, or any third-party macOS utility referenced solely for interoperability or compatibility avoidance.

---

## Support

**almost** is free and open-source under the MIT License. If it makes your Mac menu bar workflow a bit smoother and you'd like to buy me a coffee:

- **USDT (TRC20)**: `TGxRzitV26HPjcTXzZCjGjUnGpBnQvGC34`

<details>
<summary>Show QR Code (USDT · TRC20)</summary>
<br>
<img src="docs/assets/support-usdt-trc20.png" alt="USDT TRC20 QR Code" width="180" />
</details>

---

## License

Released under the [MIT License](LICENSE).
