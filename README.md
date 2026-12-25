<div align="center">

# ShotLite

**Native macOS screen capture, 60 FPS clip recorder, Before / After visual diff studio, secret shield & offline OCR — engineered to run in 10.8 MB of RAM.**

*Pure Swift 6 · AppKit · ScreenCaptureKit · Zero external dependencies · 0 KB idle `IOSurface` · ~3.1 MB `.app` bundle.*

**English** · [Türkçe](README.tr.md) · [Website](https://projectartlist.github.io/ShotLite/) · [Changelog](CHANGELOG.md) · [Releases](https://github.com/projectartlist/ShotLite/releases/latest)

[![CI](https://github.com/projectartlist/ShotLite/actions/workflows/ci.yml/badge.svg)](https://github.com/projectartlist/ShotLite/actions/workflows/ci.yml)
[![Release](https://img.shields.io/github/v/release/projectartlist/ShotLite?color=0A84FF)](https://github.com/projectartlist/ShotLite/releases/latest)
![Platform](https://img.shields.io/badge/macOS-14.0%2B-161618?style=flat&logo=apple&logoColor=white)
![Swift](https://img.shields.io/badge/Swift-6.0-F05138?style=flat&logo=swift&logoColor=white)
![Idle RAM](https://img.shields.io/badge/Idle%20RAM-10.8%20MB-30D158?style=flat)
![Dependencies](https://img.shields.io/badge/Dependencies-0-2EA043?style=flat)
![Homebrew](https://img.shields.io/badge/Homebrew-Cask-FBB040?style=flat&logo=homebrew&logoColor=white)
![License](https://img.shields.io/badge/License-MIT-0A84FF?style=flat)

<br />

<img src="docs/assets/menubar-studio.png" alt="ShotLite v1.6.0 Neutral Carbon Menu Bar Studio — Capture & Settings" width="920" />

</div>

---

## Overview

Most macOS capture utilities ask you to choose between features and system hygiene: lightweight tools stop at basic cropping, while full-featured suites bundle browser runtimes, hold tens of megabytes of abandoned GPU `IOSurface` backing stores after closing windows, or keep Vision/CoreML models permanently resident in memory.

**ShotLite** brings a complete visual workflow for engineers, designers, and product teams — **interactive capture, 60 FPS MP4/GIF recording, flexible 2-region Before / After pixel diffing, full-page scrolling capture, 1-click PII/secret redaction, edge-snapping pixel ruler, Ghost reference pins, Beautify Studio, and offline OCR + QR decoding** — while staying practically invisible in Activity Monitor.

| Benchmark (`vmmap --summary` on Apple Silicon, macOS 26) | ShotLite v1.6.0 | Typical Heavy / Electron Capture Suite |
| :--- | :---: | :---: |
| **Cold Idle Physical Footprint** | **10.8 MB** (`11.2 MB` peak) | 180 – 450 MB |
| **Retained `IOSurface` GPU Memory (Idle)** | **0 KB** | 20 – 120 MB |
| **Resident Vision / OCR / QR RAM (Idle)** | **0 KB** (`116 KB` isolated helper) | 80 – 250 MB |
| **Native Binary Size (`arm64`, CMO + `dead_strip`)** | **1.4 MB** app + **116 KB** OCR | 120 – 350 MB |
| **Third-Party Dependencies / Network Calls** | **0 / 0** (100% offline & local) | Chromium, Node, `ffmpeg`, telemetry SDKs |
| **Interactive Overlay & Clip Pipeline** | **120 FPS GPU `CAShapeLayer`** · **60 FPS H.264** | 30 – 60 FPS CPU repaint |

---

## Before / After Visual Diff Studio (`1 → 2`)

Built for pull requests, design QA, and performance audits. Compare UI states across refactors without opening an image editor or worrying about exact crop alignment.

<div align="center">
  <img src="docs/assets/before-after-showcase.png" alt="ShotLite Before / After Visual Diff Studio — Split Curtain, Flexible Step 2 HUD & Pixel Diff X-Ray" width="920" />
</div>

- **Flexible 2-Step Capture Across Any Display:**
  1. **Capture Frame (`Move Frame`):** Capture your baseline (`1/2 · Before`), make your code or design change, optionally drag the dashed guide frame by its `Move Frame` handle to a new location (even on another monitor), and click **Capture Frame**.
  2. **1-Click Stamp Viewfinder (`New Area`):** Click **New Area** to pick any second region anywhere on screen. Hovering shows an exact-dimension viewfinder stamp so a single click captures an identically sized second frame — or drag freely to compare two regions of different sizes (aspect-fitted onto a shared canvas without stretching).
  3. **Window-to-Window Comparison (`Space`):** Press `Space` inside **New Area** mode to compare two separate windows directly.
- **Automatic `±10 px` Sub-Region Alignment:** A fast 2D sum-of-absolute-differences registration pass automatically compensates for `1–10 px` hand-selection offsets so unchanged edges never trigger false diff halos.
- **Split Curtain, Pixel Diff X-Ray & PR Card Export:**
  - Drag the live **Before / After** split curtain at 120 FPS, press **`D`** for **Pixel Diff X-Ray** (unchanged regions dim to dark graphite while changed pixels light up in vermilion with an exact `% changed` badge), or press **`⌘E`** to copy a studio-formatted side-by-side PNG card straight into GitHub PRs, Linear, or Slack.
  - Already pinned a screenshot (`P`)? Press **`⌘R`** on any active Pin to re-capture and turn it into an interactive Before / After comparison in place.

---

## Native 60 FPS Clip Recorder & Developer Power Tools

<div align="center">
  <img src="docs/assets/clip-and-devtools-showcase.png" alt="ShotLite 60 FPS Clip Recorder, Auto-Redact Secrets & Edge-Snapping Pixel Ruler" width="920" />
</div>

### Native 60 FPS Studio Clip Recorder (`MP4` & `GIF89a`)
- **Zero-`ffmpeg` Hardware Pipeline:** Select any region or window (`Space`) in **Record Clip** mode to record hardware-cropped **60 FPS H.264 `.mp4`** or optimized looping **`GIF89a` `.gif`** clips via `ScreenCaptureKit` (`SCStreamConfiguration.sourceRect`) + `AVAssetWriter` / `ImageIO`.
- **Live Click Pulse & Privacy-Safe Keycaster:** Composites smooth double-ring click ripples and clean shortcut pills (`⌘ K`, `⇧ ⌘ P`, `F5`) directly onto recorded frames. Plain typing, international `Option + key` characters (`@`, `€`, `{`, `}`), and macOS **Secure Event Input** password fields are strictly filtered out so sensitive keystrokes never leak into demos.
- **Instant Drag-and-Drop Output:** Finished clips open in the floating Quick Preview card with duration & format badges — drag straight into GitHub PRs, Slack, or Finder, or copy to clipboard in one click.

### 1-Click Auto-Redact Secrets & PII Shield (`X`)
- **Offline Credential & PII Detection (`PIIRedactor`):** Press **`X`** inside any selection to run token-level offline Vision OCR paired with structural secret detectors and Luhn checksum validation.
- **Surgical Gaussian Redaction:** Automatically blurs API tokens (`sk_live_...`, `ghp_...`, `AKIA...`, Slack/Google/Bearer tokens), `.env` secret assignments (`SECRET=`, `TOKEN=`, `PASSWORD=`, `API_KEY=`), JWTs, credentialed URLs, email addresses, IBANs, phone numbers, and Luhn-verified payment cards — while leaving safe keys (`NODE_ENV=production`, `PORT=8080`) and documentation placeholders (`example@example.com`, `YOUR_API_KEY`) untouched.
- **Proactive Secret Shield:** When enabled in Settings, ShotLite warns you on the Quick Preview card if an unredacted capture appears to contain live credentials.

### Edge-Snapping Pixel & Point Ruler (`I`)
- **Sub-0.05 ms Zero-Copy Raycast (`PixelRuler`):** Press **`I`** inside the capture overlay (or launch **Screen Ruler** from the menu bar) to cast 4-directional edge rays directly across the zero-copy `FastPixelSampler` buffer.
- **Retina `px` & Logical `pt` Readouts:** Inspect exact container widths, heights, padding, and inter-element gaps with live crosshair guides, or click to stamp permanent engineering dimension callouts onto your screenshot.

### Full-Page Scrolling Capture (`Scrolling`)
- **Hardware-Cropped Vertical Stitching (`ScrollStitcher`):** Select a scrollable viewport and scroll naturally (trackpad, mouse wheel, `↓`, `Page Down`, or `Space`). ShotLite tracks vertical motion via 1D Rec.601 luma-row registration (`FastPixelSampler.sampleLumaRow`), automatically strips fixed sticky headers and footers, and stitches clean full-height captures up to `18,000 px` tall.

### Offline Text & Smart QR / Barcode Decoder (`⌥⇧T` / `O`)
- **Zero Resident ML Memory:** Runs `VNRecognizeTextRequest` and `VNDetectBarcodesRequest` in parallel inside the standalone **116 KB** `ShotLiteOCR` helper process over a zero-zlib `"SLRW"` raw BGRA pipe. Copies structured multi-line text and decoded QR/barcode payloads (`URLs`, tokens, codes) to your clipboard 100% offline, then exits immediately so **0 KB** of Vision/CoreML memory remains in `ShotLite`.

---

## Beautify Studio, Ghost Reference Pins & Annotation Suite

<div align="center">
  <img src="docs/assets/beautify-showcase.png" alt="ShotLite Beautify Studio & Apple Silicon Memory Telemetry" width="920" />
</div>

### Beautify Studio (`G`) — 100% Native CoreGraphics
- **8 Studio Backdrops:** `Adaptive` (extracts a balanced gradient palette directly from your capture), `Obsidian`, `Tahoe`, `Midnight`, `Sunset`, `Emerald`, `Prism`, and `Studio` light paper.
- **3 Frame Styles & 4 Aspect Ratios:** `Plain`, `Glass` bezel, and native `macOS` traffic-light window chrome across `Auto`, `16:9`, `4:3`, and `1:1` ratios.
- **Coalesced Real-Time Controls:** Adjust padding, corner radius, multi-layer contact shadow depth, and cached procedural film grain at 60+ FPS with full-resolution background export.

### Floating Reference Pins & Ghost Alignment Overlay (`P`)
- **Always-on-Top Reference Cards:** Float code snippets, tickets, or Figma mocks above all spaces (`25% – 400%` scroll zoom, `Option + Drag` PNG file promise into any app).
- **Translucent Ghost Click-Through (`L`):** Lower pin opacity and press **`L`** to enable click-through Ghost Mode — trace or code directly *underneath* a semi-transparent design mockup to verify pixel alignment, then unlock anytime from the menu bar.

### 14 Overlay Tools + Full Undo / Redo (`⌘Z` / `⇧⌘Z`)
- **Shapes & Callouts:** Rectangle (`1`), Oval (`2`), Arrow (`3`), Curved Bezier Arrow (`4`), Line (`5`), Freehand Pen (`6`), Highlighter (`7`), Sequential Step Badges (`8`), Spotlight Scrim (`9`), Fast Fixed-Point Gaussian Blur (`B`), Mosaic Pixelate (`M`), Inline Text (`T`), Auto-Redact Secrets (`X`), Pixel Ruler (`I`), Live `#HEX` Eyedropper (`C`), and Select / Move / Resize (`0`).
- **Magnetic Alignment & Precision Nudging:** Automatic center/edge snap guides, `Arrow` (`1 px`) and `⇧Arrow` (`10 px`) selection nudging, and a lazy-loaded floating Style Bar for stroke weights and colors.

---

## Complete Feature Matrix

| Capability | Details |
| :--- | :--- |
| **Capture Modes** | Area (`⌥⇧A`), Smart Window (`Space`), Multi-Monitor Full Screen (`⌥⇧F`), 3-Second Timer |
| **Video & GIF Clips** | 60 FPS H.264 `.mp4` & `GIF89a` `.gif`, Click Pulse ring, privacy-safe Shortcut Keycaster |
| **Before / After Diff** | Moveable Step 2 frame, `New Area` 1-click stamp / custom drag / window pick, `±10 px` auto-align, Split, X-Ray (`D`), PR Card (`⌘E`) |
| **Scrolling Capture** | Sticky-header/footer-aware vertical stitching up to `18,000 px` |
| **Privacy & Security** | 1-Click Auto-Redact (`X`) for API keys, `.env`, JWTs, emails, IBANs, Luhn cards + proactive Secret Shield |
| **Inspection Tools** | Edge-snapping Pixel/Point Ruler (`I`), zero-copy `#HEX` / RGB Eyedropper (`C`) with magnifier loupe |
| **Offline OCR + QR** | Multi-language Apple Vision text recognition + QR/Barcode decoding (`⌥⇧T` / `O`), 0 KB idle RAM |
| **Annotation & Studio** | 12 drawing/redaction tools, Undo/Redo, Beautify Studio (`G`), Floating & Ghost Click-Through Pins (`P` / `L`) |
| **Localization & UX** | Neutral Carbon Studio UI, instant zero-restart `Auto \| EN \| TR` switching, Carbon global hotkeys (no Accessibility permission required) |

---

## Keyboard Shortcuts

### Global Shortcuts (Customizable in Settings)

| Shortcut | Action |
| :--- | :--- |
| `⌥⇧A` | Area Capture (interactive 120 FPS overlay) |
| `⌥⇧F` | Full Screen Capture |
| `⌥⇧T` | Offline OCR & QR / Barcode Copy |

### Inside Capture Overlay

| Key | Action |
| :--- | :--- |
| `Space` | Toggle Smart Window Detection (before dragging, or in Clip / Step 2 picker) |
| `C` | Sample & copy live `#HEX` color under cursor (before dragging) |
| `1` – `9` | Rectangle, Oval, Arrow, Curved Arrow, Line, Pen, Highlighter, Step Badge, Spotlight |
| `B` / `M` / `T` | Gaussian Blur / Mosaic Pixelate / Inline Text |
| `X` | **Auto-Redact Secrets & PII** inside current selection |
| `I` | **Edge-Snapping Pixel & Point Ruler** (click to stamp measurement) |
| `0` | Select / Move / Resize existing annotations |
| `G` / `P` / `O` | Open in **Beautify Studio** / **Pin to Screen** / **Copy Text & QR (OCR)** |
| `⌘Z` / `⇧⌘Z` | Undo / Redo annotation |
| `Arrow` / `⇧Arrow` | Nudge selection by `1 px` / `10 px` |
| `Enter` / `⌘C` | Copy capture to clipboard (or start/stop in Clip & Scrolling modes) |
| `⌘S` / `⇧⌘S` | Quick Save / Save As |
| `Esc` | Cancel session |

### Inside Pin & Before / After Visual Diff Window

| Key / Gesture | Action |
| :--- | :--- |
| `Drag Divider` | Scrub live **Before / After** split curtain |
| `D` | Toggle **Pixel Diff X-Ray** mode (`% changed` highlight) |
| `⌘E` | Copy studio **Before / After Presentation Card** (PNG) to clipboard |
| `⌘R` | Re-capture pinned region into live **Before / After** diff mode |
| `L` | Enable **Ghost Click-Through** overlay mode (unlock from menu bar) |
| `Scroll` / `⌥Scroll` | Zoom (`25% – 400%`) / Adjust pin translucency (`15% – 100%`) |
| `⌥ + Drag` | Drag instant PNG file promise into Finder, Slack, Figma, or GitHub |

---

## Architecture

ShotLite is structured as a zero-dependency, warning-free **Swift 6.0** package with strict process and backing-store isolation:

```text
ShotLite/
├── Package.swift                            # Swift 6.0 (macOS 14+, 0 external dependencies)
├── Sources/
│   ├── ShotLiteCore/                        # Pure, deterministic, unit-tested engine
│   │   ├── AnnotationRenderer.swift         # Fixed-point box blur, vector callouts & Retina export
│   │   ├── Annotations.swift                # Value-type annotation model & Undo/Redo history
│   │   ├── BeautifyRenderer.swift           # Adaptive palette extractor, frames & cached film grain
│   │   ├── Geometry.swift                   # Retina coordinate transforms & magnetic snap solver
│   │   ├── HotKeySpec.swift                 # Carbon hotkey serialization & keycap tokenizer
│   │   ├── ImageDiffEngine.swift            # ±10px 2D registration, X-Ray diff & PR card compositor
│   │   ├── ImageEncoder.swift               # PNG, JPEG, GIF89a & zero-copy "SLRW" raw BGRA IPC
│   │   ├── Localization.swift               # Lock-safe zero-I/O runtime localization (Auto/EN/TR)
│   │   ├── MemoryStats.swift                # phys_footprint telemetry & malloc_zone_pressure_relief
│   │   ├── PIIRedactor.swift                # Token-level secret, API key, JWT, IBAN & Luhn detector
│   │   ├── PixelRuler.swift                 # <0.05ms 4-directional edge raycaster (px & pt)
│   │   ├── PixelSampler.swift               # Zero-copy FastPixelSampler (~5ns/pixel) & luma rows
│   │   └── ScrollStitcher.swift             # Sticky-chrome-aware 1D luma vertical frame stitcher
│   ├── ShotLite/                            # AppKit Neutral Carbon UI, ScreenCaptureKit & recorders
│   │   ├── AppDelegate.swift                # Lazy status menu, non-blocking I/O & workflow coordinator
│   │   ├── BeautifyStudioWindow.swift       # Coalesced background preview studio
│   │   ├── BeforeAfterCaptureController.swift # Moveable Step 2 guide frame & stamp/region picker
│   │   ├── GlassControls.swift              # Neutral Carbon theme, controls & backing-store releaser
│   │   ├── MenuBarPopover.swift             # Zero-shift 2-tab Menu Bar Studio (Capture & Settings)
│   │   ├── OverlayWindow.swift              # 120 FPS CAShapeLayer selection, loupe, ruler & canvas
│   │   ├── PinWindow.swift                  # GPU pins, Ghost click-through & interactive Split/X-Ray
│   │   ├── QuickPreviewHUD.swift            # Zero-PNG-RAM disk-backed floating preview & drag card
│   │   ├── ScreenCapturer.swift             # Parallel multi-display & hardware-cropped capture
│   │   ├── ScreenClipRecorder.swift         # 60 FPS H.264 MP4 / GIF89a recorder, click pulse & keycast
│   │   └── ScrollingCaptureController.swift # Live scrolling capture HUD & heartbeat stitcher
│   └── ShotLiteOCR/                         # 116 KB isolated Vision OCR + QR/Barcode helper binary
├── Tests/ShotLiteCoreTests/                 # 32 Swift Testing unit & security regression tests
└── scripts/
    ├── test.sh                              # Runs full test suite (Xcode or standalone CLT)
    └── build-app.sh                         # Release CMO + dead_strip builder & .app packager
```

### Key Engineering Decisions

1. **Deterministic Backing-Store Teardown (`0 KB IOSurface`):** macOS WindowManagement retains GPU window buffers (`~19.8 MB` per Retina fullscreen panel) if borderless panels are merely ordered out. Every ephemeral panel in ShotLite routes teardown through `NSWindow.releaseBackingStoreAndClose()` followed by `malloc_zone_pressure_relief`, returning idle `IOSurface` usage to **`0 KB`**.
2. **Process-Isolated Vision & Barcode Engine (`ShotLiteOCR`):** Loading Apple's Vision/CoreML graph allocates `80–150 MB` of private heap that never fully unloads inside a long-lived process. ShotLite streams raw BGRA pixels (`"SLRW"` header, zero PNG/zlib overhead, zero-copy `CGDataProvider` decode) into `ShotLiteOCR`, reads recognized text + QR payloads, and lets the OS reclaim 100% of ML memory on child exit.
3. **Hardware WindowServer Cropping:** Repeated region grabs in **Record Clip**, **Scrolling Capture**, and **Before / After** configure `SCStreamConfiguration.sourceRect` so cropping happens directly on the display compositor instead of copying full-display textures.

---

## Download & Install

### Option 1: Homebrew Cask (Recommended — Apple Silicon)

Install via the official [`projectartlist/homebrew-tap`](https://github.com/projectartlist/homebrew-tap) repository (automatically installs `ShotLite.app` to `/Applications` and clears the macOS quarantine attribute):

```bash
brew tap projectartlist/tap
brew trust projectartlist/tap   # required once on Homebrew 7+
brew install --cask projectartlist/tap/shotlite
```

### Option 2: Prebuilt Release (`.dmg` / `.zip`)

1. Download the latest **`ShotLite-v1.6.0-macos-arm64.dmg`** (or `.zip`) from [**GitHub Releases**](https://github.com/projectartlist/ShotLite/releases/latest).
2. Move **`ShotLite.app`** into `/Applications`.
3. Because community open-source builds are ad-hoc signed, clear the macOS quarantine flag once on first install:
   ```bash
   xattr -cr /Applications/ShotLite.app
   open /Applications/ShotLite.app
   ```

### Option 3: Build from Source (~15 Seconds, Zero Dependencies)

**Requirements:** macOS 14.0+ (Apple Silicon or Intel) and Swift 6.0+ (Xcode 16+ or Apple Command Line Tools).

```bash
git clone https://github.com/projectartlist/ShotLite.git
cd ShotLite

# 1. Run all 32 unit & security regression tests
bash scripts/test.sh

# 2. Build optimized release bundle (CMO + dead_strip) and install to /Applications
bash scripts/build-app.sh --install
open /Applications/ShotLite.app
```

> **Permissions:** On first capture, macOS prompts once for **Screen & System Audio Recording** (`System Settings → Privacy & Security → Screen & System Audio Recording`). Global hotkeys use native Carbon registration and **do not** require Accessibility permission (note: optional live shortcut keycasting during video recording uses standard NSEvent monitoring if available, while always blocking plain text and secure password fields).

---

## Contributing

Contributions are welcome. Please read [CONTRIBUTING.md](CONTRIBUTING.md) before opening a pull request — ShotLite maintains strict gates on **zero external dependencies**, **zero compiler warnings**, **`0 KB` idle `IOSurface` leakage**, and **full English + Turkish (`L10n`) parity**.

## License

Released under the [MIT License](LICENSE).
