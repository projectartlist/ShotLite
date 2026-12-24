<div align="center">

# ShotLite

**Ultra-light, zero-dependency native macOS screenshot, annotation, Beautify Studio, Pin & offline OCR app.**

*Built in pure Swift 6 + AppKit + ScreenCaptureKit. ~15 MB idle RAM. 0 KB idle IOSurface. 2.8 MB `.app` bundle.*

**English** · [Türkçe](README.tr.md)

[![CI](https://github.com/projectartlist/ShotLite/actions/workflows/ci.yml/badge.svg)](https://github.com/projectartlist/ShotLite/actions/workflows/ci.yml)
[![Release](https://img.shields.io/github/v/release/projectartlist/ShotLite?color=0A84FF)](https://github.com/projectartlist/ShotLite/releases/latest)
![Platform](https://img.shields.io/badge/macOS-14.0%2B-0A84FF?style=flat&logo=apple&logoColor=white)
![Swift](https://img.shields.io/badge/Swift-6.0-F05138?style=flat&logo=swift&logoColor=white)
![Dependencies](https://img.shields.io/badge/Dependencies-0-2EA043?style=flat)
![Bundle Size](https://img.shields.io/badge/App%20Bundle-2.8%20MB-6E56CF?style=flat)
![License](https://img.shields.io/badge/License-MIT-blue?style=flat)

<br />

<img src="docs/assets/menubar-studio.png" alt="ShotLite Menu Bar Studio — Capture & Settings (English)" width="880" />

</div>

---

## Why ShotLite?

Modern screenshot tools often ship a bundled browser runtime, hold tens of megabytes of abandoned GPU `IOSurface` buffers in RAM after every capture, or keep heavy CoreML/Vision models permanently resident in memory.

**ShotLite** is engineered around strict macOS memory and frame-time budgets so it stays invisible in your menu bar until the millisecond you press a shortcut:

| Metric | ShotLite (Measured on Apple Silicon) | Typical Electron / Heavy Screenshot App |
| :--- | :---: | :---: |
| **Cold Idle RAM** (`vmmap` footprint) | **~14.7 MB** | 150–400 MB |
| **Post-Capture Idle RAM** | **~29 MB** (18.2 MB dirty) | 250–600 MB |
| **Idle `IOSurface` Memory** | **0 KB** | 20–120 MB |
| **Idle OCR / Vision RAM** | **0 KB** (isolated 94 KB subprocess) | 80–250 MB resident |
| **Total `.app` Bundle Size** | **2.8 MB** (`1.1 MB` app + `94 KB` OCR) | 120–350 MB |
| **External Dependencies** | **0** (100% Apple native frameworks) | Dozens / Chromium + Node |
| **Selection & Annotation Overlay** | **120 FPS GPU `CAShapeLayer`** | 30–60 FPS CPU repaint |

### How It Stays This Light

- **Zero Idle Backing Stores:** Every ephemeral window/panel (capture overlay, menu bar studio, quick preview HUD, toast, countdown, shortcut editor, Beautify Studio, pins) releases its backing store immediately on close and triggers `malloc_zone_pressure_relief`.
- **Isolated Zero-RAM OCR (`ShotLiteOCR`):** Apple's Vision framework runs inside a standalone **94 KB** child binary (`ShotLiteOCR`). Frames stream over a pipe using a lightweight 16-byte `"SLRW"` raw BGRA8888 format (skipping zlib PNG encode/decode overhead), and the helper exits the instant text is copied — leaving **0 KB** of Vision/CoreML memory inside `ShotLite`.
- **120 FPS GPU Overlay:** The frozen display frame sits directly on a static GPU `CALayer`. Selection scrims, crosshairs, magnetic snap guides, handles, and drag previews render via `CAShapeLayer` without full-screen CPU `draw(_:)` repaints.
- **Zero-Copy Pixel Sampling:** The live HEX eyedropper and magnifier read pixel bytes straight from `CGImage.dataProvider` (`~5 ns/pixel`, zero per-frame allocations).

---

## Beautify Studio (100% Native CoreGraphics)

Turn raw screenshots into presentation-ready visuals in one click (`G`) — no web views, no cloud uploads, no lag:

<div align="center">
  <img src="docs/assets/beautify-showcase.png" alt="ShotLite Beautify Studio Showcase" width="760" />
</div>

- **8 Studio Presets:** `Adaptive` (automatically extracts a matching gradient palette from your screenshot), `Tahoe`, `Midnight`, `Sunset`, `Emerald`, `Prism`, `Obsidian`, and `Studio`.
- **3 Frame Styles:** `Plain`, `Glass` bezel, and native `macOS` traffic-light window chrome.
- **Aspect Ratios & Fine Controls:** `Auto`, `16:9`, `4:3`, `1:1` plus real-time padding, corner radius, shadow depth, and deterministic film grain sliders backed by a coalesced background preview renderer.

---

## Features

- **Flexible Capture Modes:**
  - **Area Capture (`⌥⇧A`):** Free-select with magnifier loupe, live dimensions, and pixel-accurate arrow nudging.
  - **Smart Window Detection (`Space`):** Hover to highlight and capture any macOS window cleanly.
  - **Full Screen (`⌥⇧F`):** Instant full-display capture with parallel multi-monitor support via `ScreenCaptureKit`.
  - **3-Second Timer:** Delayed capture with a crisp non-blocking countdown HUD for menus and hover states.
- **12 Built-in Annotation Tools + Full Undo/Redo:**
  - Rectangle (`1`), Oval (`2`), Arrow (`3`), Curved Arrow (`4`), Line (`5`), Freehand Pen (`6`), Highlighter (`7`), Numbered Step Badges (`8`), Spotlight Focus (`9`), Gaussian Blur (`B`), Mosaic Pixelate (`M`), and Inline Text (`T`) — plus `0` Select/Move/Resize and `⌘Z` / `⇧⌘Z` Undo/Redo.
  - Floating Style Bar with color swatches and stroke widths.
- **Pin to Screen (`P`):**
  - Float any capture above all windows as a borderless reference card.
  - Scroll-wheel zoom (`25%`–`400%`), `Option + Drag` PNG file promise straight into Slack/Figma/Finder, and quick copy/save controls.
- **Offline Text Recognition / OCR (`⌥⇧T` or `O`):**
  - Select any text region on screen (code, images, video, PDFs) and copy recognized text straight to your clipboard via Apple Vision — 100% offline.
- **Live HEX Color Picker (`C`):**
  - Press `C` before dragging in any capture session — or launch Color Picker directly — to inspect pixels in the magnifier and copy exact `#RRGGBB` values.
- **Quick Preview Card & Recent Captures:**
  - Drag-and-drop floating preview card backed by disk files (zero raw PNG buffers retained in RAM) plus quick copy, Beautify, Pin, OCR, and Reveal in Finder actions.
- **Bilingual Interface (`Auto | EN | TR`):**
  - Automatically follows your macOS language (Turkish on `tr` locales, English everywhere else) and supports instant zero-restart switching between `Auto`, `EN`, and `TR` right inside Settings or the right-click menu.
- **Customizable Global Hotkeys:**
  - Built-in conflict-aware Shortcut Editor powered by Carbon global hotkeys (no Accessibility permission required).

---

## Keyboard Shortcuts

### Global Shortcuts (Customizable in Settings)

| Shortcut | Action |
| :--- | :--- |
| `⌥⇧A` | Area Capture (interactive overlay) |
| `⌥⇧F` | Full Screen Capture |
| `⌥⇧T` | Offline OCR (Copy Text from Screen) |

### Inside Capture Overlay

| Key | Action |
| :--- | :--- |
| `Space` | Toggle Smart Window Detection (before dragging) |
| `C` | Copy live `#HEX` color under cursor (before dragging) |
| `1` – `9` | Rectangle, Oval, Arrow, Curved Arrow, Line, Pen, Highlighter, Step, Spotlight |
| `B` / `M` / `T` | Blur / Mosaic Pixelate / Inline Text |
| `0` | Select / Move / Resize tool |
| `G` / `P` / `O` | Open in Beautify Studio / Pin to Screen / Run OCR on selection |
| `⌘Z` / `⇧⌘Z` | Undo / Redo annotation |
| `Arrow` / `⇧Arrow` | Nudge selection by `1 px` / `10 px` |
| `Enter` / `⌘C` | Copy annotated capture to clipboard |
| `⌘S` / `⇧⌘S` | Quick Save / Save As |
| `Esc` | Cancel capture |

---

## Architecture

ShotLite is organized as a clean, zero-dependency 3-target Swift Package:

```text
ShotLite/
├── Package.swift                 # Swift 6.0 package (macOS 14+, 0 external deps)
├── Sources/
│   ├── ShotLiteCore/             # Pure, unit-tested engine (CoreGraphics/CoreText/ImageIO)
│   │   ├── AnnotationRenderer.swift
│   │   ├── Annotations.swift
│   │   ├── BeautifyRenderer.swift
│   │   ├── Geometry.swift
│   │   ├── HotKeySpec.swift
│   │   ├── ImageEncoder.swift    # PNG/JPEG + zero-zlib "SLRW" raw BGRA IPC
│   │   ├── Localization.swift    # Concurrency-safe Auto/EN/TR runtime localization
│   │   ├── MemoryStats.swift     # phys_footprint + malloc_zone_pressure_relief
│   │   └── PixelSampler.swift    # Zero-copy FastPixelSampler (~5 ns/pixel)
│   ├── ShotLite/                 # AppKit menu bar UI, ScreenCaptureKit, overlays & HUDs
│   └── ShotLiteOCR/              # 94 KB isolated Vision OCR helper executable
├── Tests/ShotLiteCoreTests/      # Swift Testing suite (22 unit tests)
└── scripts/
    ├── test.sh                   # Works with both Xcode and standalone CLT
    └── build-app.sh              # Release build (CMO + dead_strip) & .app packager
```

---

## Download & Install

### Option 1: Download Prebuilt Release (Apple Silicon)

1. Download **`ShotLite-v1.4.0-macos-arm64.dmg`** (or `.zip`) from [**GitHub Releases**](https://github.com/projectartlist/ShotLite/releases/latest).
2. Drag **ShotLite.app** into `/Applications`.
3. Because ShotLite is currently ad-hoc signed (open-source community build, not Apple Developer notarized), clear the macOS quarantine attribute once before opening:
   ```bash
   xattr -cr /Applications/ShotLite.app
   open /Applications/ShotLite.app
   ```

> On Intel Macs (or if you prefer building locally), use Option 2 below — building from source takes ~15 seconds and needs zero external dependencies.

### Option 2: Build & Install from Source

#### Requirements

- **macOS 14.0 (Sonoma)** or later (Apple Silicon or Intel)
- **Swift 6.0+** (Xcode 16+ or Apple Command Line Tools)

#### 1. Clone & Run Tests

```bash
git clone https://github.com/projectartlist/ShotLite.git
cd ShotLite
bash scripts/test.sh
```

#### 2. Build & Install `/Applications/ShotLite.app`

```bash
bash scripts/build-app.sh --install
open /Applications/ShotLite.app
```

> **macOS Screen Recording Permission:** On first capture, macOS will ask for **Screen & System Audio Recording** permission (`System Settings → Privacy & Security → Screen & System Audio Recording`). Enable **ShotLite** and relaunch it once. Global hotkeys use Carbon and do **not** require Accessibility permission.

#### Build Options for Contributors

- Build without installing to `/Applications`:
  ```bash
  bash scripts/build-app.sh
  ```
  Outputs `build/ShotLite.app`.
- Custom bundle identifier or code-signing identity:
  ```bash
  SHOTLITE_BUNDLE_ID="com.yourname.ShotLite" SHOTLITE_SIGN_IDENTITY="-" bash scripts/build-app.sh
  ```

---

## Contributing

Contributions are welcome! Please read [CONTRIBUTING.md](CONTRIBUTING.md) first — ShotLite enforces zero external dependencies, zero compiler warnings, strict idle RAM / `0 KB IOSurface` discipline, and full English + Turkish localization for all user-facing strings.

## License

MIT License — see [LICENSE](LICENSE) for details.
