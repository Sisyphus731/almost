# Changelog

All notable changes to **almost** will be documented in this file.

The format is based on [Keep a Changelog](https://keepachangelog.com/zh-CN/1.1.0/),
and this project adheres to [Semantic Versioning](https://semver.org/lang/en/).

## [1.0.0] - 2026-12-30

### Added
- **Native macOS 26+ Liquid Glass Menu Bar Utility Suite**:
  - `NSStatusItem` + `NSPopover` Liquid Glass control panel and standalone 7-tab Settings Center (`General`, `Icon Workshop`, `Screenshot`, `Clean Mode`, `Dock Preview`, `System Monitor`, `Permissions & About`).
  - Unified `FeatureSwitchboard` ensuring zero background residue whenever any module is toggled off, plus `SMAppService` launch-at-login and multi-display hotplug window guards.
  - Restrained spring micro-interactions with full macOS **Reduce Motion** adaptation and seamless light/dark appearance live redraw.
- **Keyboard & Screen Clean Mode**:
  - Strict separation between module availability toggle and explicit blackout engagement.
  - Multi-display pure-black overlay, full `CGEventTap` input/gesture blocking, 6-tap pure `⌘ Command` unlock (`1.0s–3.0s` configurable), and pre-check + runtime heartbeat fail-safes.
- **Dock Window Preview**:
  - Accessibility-based Dock icon hover detection (bottom/left/right & auto-hide) with hover corridor and debounce grace period.
  - Concurrent `ScreenCaptureKit` live thumbnails across spaces, fullscreen, and minimized windows with graceful fallback, instant window actions (switch, minimize, zoom/restore, close), and `⌥⌘D` global window overview.
- **Apple Silicon Real-Time System Monitor**:
  - Slim 2×2 dashboard with CPU utilization & P/E-core topology, Metal/IOAccelerator GPU stats, dual-engine `AppleSMC` + `IOHIDEventSystem` chip temperature sampling, physical memory breakdown, kernel memory pressure badges, Top 2 memory apps, and 30-point sparklines.
- **Screenshot, Annotation Editor & 11 Authentic CC0 Camera Shutters**:
  - Interactive region/window/fullscreen capture (`⌥⌘S` + customizable presets), annotation editor (shapes, arrows, text, mosaic/blur, numbering, crop), floating pin windows, and OCR.
  - 0ms pre-warmed audio engine bundling 11 stereo CC0 real-camera shutter recordings (Hasselblad 500C, Fujifilm X100S, Leica M10, Canon AE-1, Polaroid SX-70, Olympus Trip 35, Nikon FM2, Canon 5D Mark II, Sony A7 III, Rolleiflex, Nikon F4 Wind) plus custom audio import.
- **Menu Bar Icon Workshop**:
  - 3 studio vector packs (18 icons), classic styles, and custom Emoji/PNG/SVG Retina importer with template/full-color modes.
- **Portable Build, Test & Local Signing Pipeline**:
  - Portable `scripts/test.sh`, `scripts/build-app.sh` (auto-resolving project root, SDK, and single-source version from `FeatureToggles.appShortVersion`), `scripts/setup-signing.sh`, and CoreGraphics `scripts/generate-icon.swift`.
