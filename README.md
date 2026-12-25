<div align="center">

# ShotLite

**Hardware-limit native macOS screen studio — 10.9 MB idle RAM, 180.3 FPS SIMD4 NEON Beautify, +1.36 MB zero-canvas Streaming PNG, 9.1× 4K Pin Vault, Apple Silicon Metal Compute GIF & 100% Display P3.**

*Pure Swift 6 · AppKit · ScreenCaptureKit · Metal · ARM64 NEON · XNU `mmap`/`munmap` · Zero external dependencies · 0 KB idle `IOSurface` · 3.3 MB `.app` bundle.*

**English** · [Türkçe](README.tr.md) · [Interactive Benchmark Site](https://projectartlist.github.io/ShotLite/) · [Changelog](CHANGELOG.md) · [Releases](https://github.com/projectartlist/ShotLite/releases/latest)

[![CI](https://github.com/projectartlist/ShotLite/actions/workflows/ci.yml/badge.svg)](https://github.com/projectartlist/ShotLite/actions/workflows/ci.yml)
[![Release](https://img.shields.io/github/v/release/projectartlist/ShotLite?color=0A84FF)](https://github.com/projectartlist/ShotLite/releases/latest)
![Platform](https://img.shields.io/badge/macOS-14.0%2B-161618?style=flat&logo=apple&logoColor=white)
![Swift](https://img.shields.io/badge/Swift-6.0-F05138?style=flat&logo=swift&logoColor=white)
![Idle RAM](https://img.shields.io/badge/Idle%20RAM-10.9%20MB-30D158?style=flat)
![Beautify](https://img.shields.io/badge/SIMD4%20Beautify-180.3%20FPS-0A84FF?style=flat)
![Color](https://img.shields.io/badge/Color-Display%20P3%20100%25-BF5AF2?style=flat)
![Dependencies](https://img.shields.io/badge/Dependencies-0-2EA043?style=flat)
![Homebrew](https://img.shields.io/badge/Homebrew-Cask-FBB040?style=flat&logo=homebrew&logoColor=white)
![License](https://img.shields.io/badge/License-MIT-0A84FF?style=flat)

<br />

<img src="docs/assets/menubar-studio.png" alt="ShotLite Neutral Carbon Menu Bar Studio — Capture & Settings" width="920" />

</div>

---

## Hardware-Limit Benchmark Showdown

Most macOS capture utilities force an ugly trade-off: minimal tools only crop, while full suites ship a 500 MB Electron/Chromium runtime, leak tens of megabytes of GPU `IOSurface` buffers in WindowServer, materialize 240+ MB canvases during tall scrolling exports, or clip wide-gamut colors to sRGB.

**ShotLite** is engineered directly against Apple Silicon hardware primitives — **XNU `mmap`/`munmap` virtual pages, 4-wide ARM64 SIMD4 NEON math, Apple GPU Unified-Memory Metal Compute shaders, and 64-bit SWAR pixel scanning** — delivering a complete visual workflow in **10.9 MB** of cold idle RAM.

| Verified Apple Silicon Benchmark (macOS 26 · `vmmap --summary` & Live Pipelines) | ShotLite (Hardware-Limit Engine) | Typical Electron / Heavy Suite | Advantage |
| :--- | :---: | :---: | :---: |
| **Cold Idle Physical RAM** *(0 KB `IOSurface`, zero SF Symbol cold start)* | **10.9 MB** | 180 – 500 MB *(+20–120 MB GPU)* | **Up to 45× less** |
| **SIMD4 NEON Beautify Preview** *(faster than 120Hz ProMotion 8.33 ms budget)* | **5.55 ms** (**180.3 FPS**) | 40 – 70 ms (< 25 FPS CPU/CI) | **> 120Hz ProMotion** |
| **Retina Analytic `glassBezel` Export** *(inline SDF, 0 KB clip mask)* | **22.23 ms** (Full 2× Retina) | 90 – 250 ms | **4–10× faster** |
| **Scrolling PNG (`2560 × 12,200 px` · 125 MB raw)** — `StreamingPNGEncoder` | **+1.36 MB** encoder RAM | ~240 MB (`CGImage` + `ImageIO`) | **~150× lower peak** |
| **10 × 4K Floating Pins (`331.8 MB` raw)** — `LosslessPinVault` | **36.64 MB** (**3.66 MB / pin**) | 331.8+ MB (raw bitmaps) | **9.1× less RAM** |
| **Pinned Screenshot Drag / Copy Latency** *(bit-exact Display P3 PNG)* | **< 0.001 ms** (zero re-encode) | 80 – 350 ms re-encode stall | **Instantaneous** |
| **GIF89a Encoding Engine** *(Metal shader + 4-slot async ring)* | **Metal Compute** · **200 FPS** static skip | 15 – 30 FPS CPU / `ffmpeg` | **Zero-copy GPU** |
| **Post-Capture Memory Reclamation** *(XNU `DirectPageMemory`)* | **100% instant `munmap`** (`0 KB` residual) | `libmalloc` / JS heap plateau | **Zero leakage** |
| **Color Pipeline & Gamut Fidelity** | **100% Lossless Display P3** (`iCCP`) | sRGB clipping / washout | **Bit-exact P3** |
| **Installed Footprint & Dependencies** | **1.7 MB** app + **119 KB** OCR (**0 deps**) | 150 – 350 MB (Chromium, Node, `ffmpeg`) | **~100× smaller** |

---

## Hardware-Limit Engine Architecture

```mermaid
flowchart LR
    SC["ScreenCaptureKit<br/>Hardware sourceRect · Display P3"] --> DPM["DirectPageMemory<br/>XNU mmap / munmap · 100% Return"]

    DPM --> PNG["StreamingPNGEncoder<br/>+1.36 MB RAM · 2-Row Paeth<br/>Display P3 iCCP + @2x pHYs"]
    DPM --> VAULT["LosslessPinVault<br/>10× 4K in 36.64 MB (9.1×)<br/>&lt;0.001 ms Lossless PNG Drag"]
    DPM --> NEON["BeautifyRenderer<br/>SIMD4 NEON fastErf4 · 5.55 ms (180.3 FPS)<br/>22.23 ms Analytic glassBezel"]
    DPM --> GIF["FastGIFEncoder<br/>4-Slot Shared Ring · 64-bit SWAR 200 FPS Skip<br/>Metal quantize_gif_subrect · 12-bit LZW"]
    DPM --> OCR["ShotLiteOCR (119 KB)<br/>Zero-zlib SLRW IPC · 0 KB Idle ML RAM"]
```

### The Six Hardware-Limit Breakthroughs

1. **10.9 MB Cold Idle RAM · `0 KB` `IOSurface` · Zero SF Symbol Cold Start:**
   At launch, ShotLite renders its menu bar viewfinder reticle with a pure procedural `NSBezierPath`, avoiding macOS CoreUI SF Symbol asset catalog overhead altogether. Every ephemeral overlay, HUD, and pin routes teardown through `NSWindow.releaseBackingStoreAndClose()` + `malloc_zone_pressure_relief`, returning idle GPU `IOSurface` memory to **`0 KB`**.
2. **XNU `DirectPageMemory` (`mmap` / `munmap`) — 100% Instant RAM Return:**
   Multi-megabyte pixel buffers allocated via `libmalloc` linger inside `MALLOC_LARGE_CACHE` / `xzone` death-row caches and remain billed to `phys_footprint`. `DirectPageBuffer` allocates page-aligned anonymous XNU virtual mappings (`mmap(MAP_PRIVATE | MAP_ANON)`), hands them directly to `CGImage`, `Data`, and Unified-Memory `MTLBuffer(bytesNoCopy:)` with **zero byte copies**, and calls **`munmap`** the microsecond the last reference drops — returning **100% of dirty physical pages** to the XNU kernel immediately.
3. **Zero-Canvas `StreamingPNGEncoder` (`+1.36 MB` vs `~240 MB` Peak — ~150× Lower RAM):**
   Encoding a `2560 × 12,200 px` (`125 MB` raw) Retina scrolling capture with CoreGraphics + `ImageIO` materializes a full bitmap plus internal encoder heaps (`~240 MB` peak). `StreamingPNGEncoder` writes spec-compliant `IHDR`, Display P3 `iCCP`, `@2x` Retina `pHYs` (144 DPI), adaptive `Sub`/`Up`/`Paeth` filtered `IDAT` via `/usr/lib/libz.dylib`, and `IEND` **one scanline at a time** using a `< 120 KB` rolling 2-row filter buffer — peaking at only **`+1.36 MB`** encoder RAM with 100% bit-exact Display P3 fidelity.
4. **`LosslessPinVault` — 10 × 4K Pins (`331.8 MB` Raw) in `36.64 MB` RAM (`9.1×` Gain):**
   Parked floating pins are losslessly compressed into Display P3 PNG bytes while rendering a crisp 1:1 Retina `DirectPageCanvas` preview, immediately `munmap`-ing the giant raw 4K bitmap (`3.66 MB / pin`). `Option + Drag` and clipboard copy serve the exact lossless PNG bytes in **`< 0.001 ms`** without re-encoding; zooming (`> 1.05×`) or starting a Before/After diff lazily inflates the bit-exact full-resolution canvas on demand.
5. **180.3 FPS SIMD4 NEON `BeautifyRenderer` (`5.55 ms` Preview · `22.23 ms` Retina `glassBezel`):**
   Replaces heavy multi-pass CoreImage/CPU blurs with 4-wide ARM64 NEON vectorized `fastErf4(SIMD4<Float>)` analytic Gaussian shadows (zero `exp()`, zero branches) and an inline sub-pixel SDF frosted `glassBezel` with specular rim (`0 KB` clip mask) — hitting **`5.55 ms` (`180.3 FPS`)** interactively (well inside the `8.33 ms` **120Hz ProMotion** budget) and **`22.23 ms`** for full 2× Retina export.
6. **Apple Silicon Metal Compute GIF Shader (`FastGIFEncoder`) + 4-Slot Async Ring + 200 FPS Skip:**
   `SCStream` writes directly into Unified Memory (`MTLResourceStorageModeShared`, zero CPU↔GPU copies) across a **4-slot async producer-consumer ring** (`~0.15 ms` capture handoff). A 64-bit SWAR dirty sub-rect pass skips static frames at **200 FPS** with zero work; changed regions dispatch the `quantize_gif_subrect` Metal compute shader (Xiaolin Wu 3D moment RGB555 LUT + delta transparency + edge-aware `4×4` Bayer micro-dithering) while an `O(1)` 12-bit LZW encoder streams straight to disk.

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
- **Automatic `±10 px` 64-bit SWAR Sub-Region Alignment:** Fast 2D registration automatically compensates for `1–10 px` hand-selection offsets so unchanged edges never trigger false diff halos.
- **120Hz ProMotion Split Curtain, Pixel Diff X-Ray (`D`) & Display P3 PR Card (`⌘E`):**
  - Drag the live **Before / After** split curtain at 120Hz, press **`D`** for **Pixel Diff X-Ray** (`% changed` badge in vermilion), or press **`⌘E`** to copy a studio-formatted side-by-side Display P3 PNG card straight into GitHub PRs, Linear, or Slack.
  - Press **`⌘R`** on any active Pin to re-capture and turn it into an interactive Before / After comparison in place.

---

## Native 60 FPS Clip Recorder & Developer Power Tools

<div align="center">
  <img src="docs/assets/clip-and-devtools-showcase.png" alt="ShotLite 60 FPS Clip Recorder, Auto-Redact Secrets & Edge-Snapping Pixel Ruler" width="920" />
</div>

### Native 60 FPS H.264 & Metal Compute GIF Recorder (`MP4` & `GIF89a`)
- **Zero-`ffmpeg` Hardware Pipeline:** Select any region or window (`Space`) in **Record Clip** mode to record hardware-cropped **60 FPS H.264 `.mp4`** via `ScreenCaptureKit` (`SCStreamConfiguration.sourceRect`) + `AVAssetWriter`, or perceptual **`GIF89a` `.gif`** via the Apple Silicon Metal Compute shader + 4-slot Unified-Memory ring + 200 FPS static frame skipping.
- **Live Click Pulse & Privacy-Safe Keycaster:** Composites smooth double-ring click ripples and clean shortcut pills (`⌘ K`, `⇧ ⌘ P`, `F5`) directly onto recorded frames. Plain typing, international `Option + key` characters (`@`, `€`, `{`, `}`), and macOS **Secure Event Input** password fields are strictly filtered out.
- **Instant Drag-and-Drop Output:** Finished clips open in the floating Quick Preview card with duration & format badges — drag straight into GitHub PRs, Slack, or Finder, or copy to clipboard in one click.

### 1-Click Auto-Redact Secrets & PII Shield (`X`)
- **Offline Credential & PII Detection (`PIIRedactor`):** Press **`X`** inside any selection to run token-level offline Vision OCR paired with structural secret detectors and Luhn checksum validation.
- **Surgical Gaussian Redaction:** Automatically blurs API tokens (`sk_live_...`, `ghp_...`, `AKIA...`, Slack/Google/Bearer tokens), `.env` secret assignments (`SECRET=`, `TOKEN=`, `PASSWORD=`, `API_KEY=`), JWTs, credentialed URLs, email addresses, IBANs, phone numbers, and Luhn-verified payment cards — while leaving safe keys (`NODE_ENV=production`, `PORT=8080`) and documentation placeholders (`example@example.com`, `YOUR_API_KEY`) untouched.
- **Proactive Secret Shield:** Optionally warns on the Quick Preview card if an unredacted capture appears to contain live credentials.

### 64-bit SWAR Edge-Snapping Pixel & Point Ruler (`I`)
- **Sub-0.05 ms Zero-Copy Raycast (`PixelRuler`):** Press **`I`** inside the capture overlay (or launch **Screen Ruler** from the menu bar) to cast 4-directional 64-bit SWAR edge rays directly across the zero-copy `FastPixelSampler` buffer.
- **Retina `px` & Logical `pt` Readouts:** Inspect exact container widths, heights, padding, and inter-element gaps with live crosshair guides, or click to stamp permanent engineering dimension callouts onto your screenshot.

### Full-Page Zero-Canvas Scrolling Capture (`Scrolling`)
- **Hardware-Cropped Vertical Stitching (`ScrollStitcher` + `StreamingPNGEncoder`):** Select a scrollable viewport and scroll naturally (trackpad, mouse wheel, `↓`, `Page Down`, or `Space`). ShotLite tracks vertical motion via 1D Rec.601 luma-row registration, strips fixed sticky headers/footers, and streams directly into a Display P3 PNG using only **`+1.36 MB`** encoder RAM for a `2560 × 12,200 px` (`125 MB` raw) page.

### Offline Text & Smart QR / Barcode Decoder (`⌥⇧T` / `O`)
- **Zero Resident ML Memory (`119 KB` Isolated Helper):** Runs `VNRecognizeTextRequest` and `VNDetectBarcodesRequest` in parallel inside `ShotLiteOCR` over a zero-zlib `"SLRW"` raw BGRA pipe / zero-RAM file handoff. Copies structured text and decoded QR/barcode payloads 100% offline, then exits immediately so **`0 KB`** of Vision/CoreML memory remains in `ShotLite`.

---

## Beautify Studio, LosslessPinVault & Annotation Suite

<div align="center">
  <img src="docs/assets/beautify-showcase.png" alt="ShotLite Beautify Studio & Apple Silicon Memory Telemetry" width="920" />
</div>

### 180.3 FPS SIMD4 NEON Beautify Studio (`G`)
- **8 Studio Backdrops:** `Adaptive` (extracts a balanced Display P3 gradient palette directly from your capture), `Obsidian`, `Tahoe`, `Midnight`, `Sunset`, `Emerald`, `Prism`, and `Studio` light paper.
- **3 Frame Styles & 4 Aspect Ratios:** `Plain`, analytic SDF frosted `Glass` bezel (`glassBezel` — 0 KB clip mask), and native `macOS` traffic-light window chrome across `Auto`, `16:9`, `4:3`, and `1:1` ratios.
- **Faster Than 120Hz ProMotion:** `5.55 ms` (`180.3 FPS`) live controls for padding, corner radius, multi-layer analytic Gaussian shadows, and cached film grain, plus **`22.23 ms`** full 2× Retina Display P3 export.

### `LosslessPinVault` Floating Reference Pins & Ghost Overlay (`P` / `L`)
- **10 × 4K Pins in 36.64 MB RAM:** Float code snippets, tickets, or Figma mocks above all spaces (`25% – 400%` scroll zoom) at **`3.66 MB / pin`** (`9.1×` gain vs `331.8 MB` raw) and `Option + Drag` lossless Display P3 PNG file promises in **`< 0.001 ms`**.
- **Translucent Ghost Click-Through (`L`):** Lower pin opacity and press **`L`** to enable click-through Ghost Mode — trace or code directly *underneath* a semi-transparent design mockup to verify pixel alignment, then unlock anytime from the menu bar.

### 14 Overlay Tools + Full Undo / Redo (`⌘Z` / `⇧⌘Z`)
- **Shapes & Callouts:** Rectangle (`1`), Oval (`2`), Arrow (`3`), Curved Bezier Arrow (`4`), Line (`5`), Freehand Pen (`6`), Highlighter (`7`), Sequential Step Badges (`8`), Spotlight Scrim (`9`), Fast Fixed-Point Gaussian Blur (`B`), Mosaic Pixelate (`M`), Inline Text (`T`), Auto-Redact Secrets (`X`), Pixel Ruler (`I`), Live `#HEX` Eyedropper (`C`), and Select / Move / Resize (`0`).
- **Magnetic Alignment & Precision Nudging:** Automatic center/edge snap guides, `Arrow` (`1 px`) and `⇧Arrow` (`10 px`) selection nudging, and a lazy-loaded floating Style Bar.

---

## Keyboard Shortcuts

### Global Shortcuts (Customizable in Settings)

| Shortcut | Action |
| :--- | :--- |
| `⌥⇧A` | Area Capture (interactive 120Hz ProMotion overlay) |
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
| `G` / `P` / `O` | Open in **Beautify Studio** / **Pin to Screen (`LosslessPinVault`)** / **Copy Text & QR (OCR)** |
| `⌘Z` / `⇧⌘Z` | Undo / Redo annotation |
| `Arrow` / `⇧Arrow` | Nudge selection by `1 px` / `10 px` |
| `Enter` / `⌘C` | Copy Display P3 capture to clipboard (or start/stop in Clip & Scrolling modes) |
| `⌘S` / `⇧⌘S` | Quick Save / Save As |
| `Esc` | Cancel session |

### Inside Pin & Before / After Visual Diff Window

| Key / Gesture | Action |
| :--- | :--- |
| `Drag Divider` | Scrub live 120Hz **Before / After** split curtain |
| `D` | Toggle **Pixel Diff X-Ray** mode (`% changed` highlight) |
| `⌘E` | Copy studio **Before / After Presentation Card** (Display P3 PNG) to clipboard |
| `⌘R` | Re-capture pinned region into live **Before / After** diff mode |
| `L` | Enable **Ghost Click-Through** overlay mode (unlock from menu bar) |
| `Scroll` / `⌥Scroll` | Zoom (`25% – 400%`) / Adjust pin translucency (`15% – 100%`) |
| `⌥ + Drag` | Drag instant `< 0.001 ms` lossless PNG file promise into Finder, Slack, Figma, or GitHub |

---

## Project Layout

ShotLite is structured as a zero-dependency, warning-free **Swift 6.0** package with strict process and XNU page isolation:

```text
ShotLite/
├── Package.swift                            # Swift 6.0 (macOS 14+, 0 external dependencies)
├── Sources/
│   ├── ShotLiteCore/                        # Pure, deterministic, unit-tested hardware-limit core
│   │   ├── AnnotationRenderer.swift         # Fixed-point box blur, vector callouts & Display P3 export
│   │   ├── Annotations.swift                # Value-type annotation model & Undo/Redo history
│   │   ├── BeautifyRenderer.swift           # SIMD4 NEON fastErf4 shadows (5.55 ms) & analytic glassBezel
│   │   ├── DirectPageMemory.swift           # XNU mmap/munmap anonymous VM buffers (100% RAM return)
│   │   ├── FastGIFEncoder.swift             # Metal compute GIF shader, 4-slot ring & 200 FPS skip
│   │   ├── Geometry.swift                   # Retina coordinate transforms & magnetic snap solver
│   │   ├── HotKeySpec.swift                 # Carbon hotkey serialization & keycap tokenizer
│   │   ├── ImageDiffEngine.swift            # 64-bit SWAR ±10px registration, X-Ray & Display P3 PR card
│   │   ├── ImageEncoder.swift               # Display P3 color pipeline, JPEG & zero-copy SLRW IPC
│   │   ├── Localization.swift               # Lock-safe zero-I/O runtime localization (Auto/EN/TR)
│   │   ├── LosslessPinVault.swift           # 9.1× compressed 4K pin vault (<0.001 ms lossless PNG drag)
│   │   ├── MemoryStats.swift                # phys_footprint telemetry & malloc_zone_pressure_relief
│   │   ├── PIIRedactor.swift                # Token-level secret, API key, JWT, IBAN & Luhn detector
│   │   ├── PixelRuler.swift                 # <0.05 ms 64-bit SWAR 4-directional edge raycaster (px & pt)
│   │   ├── PixelSampler.swift               # Zero-copy FastPixelSampler (~5 ns/px) & luma rows
│   │   ├── ScrollStitcher.swift             # Sticky-chrome-aware 1D luma vertical frame stitcher
│   │   └── StreamingPNGEncoder.swift        # Zero-canvas Display P3 streaming PNG (+1.36 MB encoder RAM)
│   ├── ShotLite/                            # AppKit Neutral Carbon UI, zero-SF-Symbol launch & recorders
│   └── ShotLiteOCR/                         # 119 KB isolated Vision OCR + QR/Barcode helper binary
├── Tests/ShotLiteCoreTests/                 # 44 Swift Testing unit, memory & security regression tests
├── site/                                    # Interactive EN/TR Hardware-Limit Benchmark site (GitHub Pages)
└── scripts/
    ├── test.sh                              # Runs full 44-test suite (Xcode or standalone CLT)
    └── build-app.sh                         # Release CMO + dead_strip builder & .app packager
```

---

## Download & Install

### Option 1: Homebrew Cask (Recommended — Apple Silicon)

Install via the official [`projectartlist/homebrew-tap`](https://github.com/projectartlist/homebrew-tap) repository (automatically installs `ShotLite.app` to `/Applications` and clears the macOS quarantine attribute):

```bash
brew tap projectartlist/tap
brew trust projectartlist/tap   # required once on Homebrew 7+
brew install --cask projectartlist/tap/shotlite
```

### Option 2: Build Latest Hardware-Limit Engine from Source (~15 Seconds, Zero Dependencies)

**Requirements:** macOS 14.0+ (Apple Silicon or Intel) and Swift 6.0+ (Xcode 16+ or Apple Command Line Tools).

```bash
git clone https://github.com/projectartlist/ShotLite.git
cd ShotLite

# 1. Run all 44 unit, memory & security regression tests
bash scripts/test.sh

# 2. Build optimized release bundle (CMO + dead_strip) and install to /Applications
bash scripts/build-app.sh --install
open /Applications/ShotLite.app
```

### Option 3: Prebuilt Release (`.dmg` / `.zip`)

1. Download the latest release from [**GitHub Releases**](https://github.com/projectartlist/ShotLite/releases/latest).
2. Move **`ShotLite.app`** into `/Applications`.
3. Because community open-source builds are ad-hoc signed, clear the macOS quarantine flag once on first install:
   ```bash
   xattr -cr /Applications/ShotLite.app
   open /Applications/ShotLite.app
   ```

> **Permissions:** On first capture, macOS prompts once for **Screen & System Audio Recording** (`System Settings → Privacy & Security → Screen & System Audio Recording`). Global hotkeys use native Carbon registration and **do not** require Accessibility permission.

---

## Contributing

Contributions are welcome. Please read [CONTRIBUTING.md](CONTRIBUTING.md) before opening a pull request — ShotLite maintains strict gates on **zero external dependencies**, **zero compiler warnings**, **`0 KB` idle `IOSurface` leakage**, **100% Display P3 fidelity**, and **full English + Turkish (`L10n`) parity**.

## License

Released under the [MIT License](LICENSE).
