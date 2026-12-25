# Changelog

All notable changes to **ShotLite** are documented in this file.

## [1.6.0] — 2026-12-25

### Added
- **Native 60 FPS Studio Clip Recorder (`Record Clip` — MP4 & GIF89a):** Hardware-cropped 60 FPS H.264 `.mp4` and looping `GIF89a` `.gif` screen clip recording via `ScreenCaptureKit` + `AVAssetWriter` / `ImageIO` with zero `ffmpeg` dependency, live double-ring Click Pulse overlays, and a privacy-safe Shortcut Keycaster that strictly filters plain typing, `Option + key` international characters, and macOS Secure Event Input password fields.
- **Flexible 2-Region Before / After Visual Diff Studio (`1 → 2`):**
  - Draggable Step 2 guide frame (`Move Frame` handle pill) across multiple monitors.
  - `New Area` picker supporting 1-click exact-size stamp viewfinder, arbitrary freehand second regions (aspect-fitted onto a shared canvas), and `Space` window-to-window comparisons.
  - Automatic `±10 px` 2D sub-region registration (`ImageDiffEngine`) eliminating hand-selection shift artifacts, interactive Split Curtain, Pixel Diff X-Ray (`D`), and 1-click PR Presentation Card export (`⌘E`).
- **Smart Offline QR & Barcode Decoder:** Parallel `VNDetectBarcodesRequest` inside the isolated `ShotLiteOCR` subprocess (`0 KB` resident Vision memory in the main app).
- **Full-Page Scrolling Capture (`ScrollStitcher`):** Hardware-cropped vertical scroll stitching up to `18,000 px` tall with automatic sticky header/footer removal.
- **1-Click Auto-Redact Secrets & PII Shield (`X` / `PIIRedactor`):** Token-level offline detection and Gaussian redaction for API keys, `.env` secrets, JWTs, bearer URLs, emails, IBANs, phone numbers, and Luhn-validated cards, plus optional proactive Secret Shield warnings.
- **Edge-Snapping Pixel & Point Ruler (`I` / `PixelRuler`):** `< 0.05 ms` 4-directional edge raycaster measuring logical `pt` and Retina `px` dimensions with click-to-stamp callouts.
- **Ghost Click-Through Reference Pins (`L`) & In-Place Diff Recapture (`⌘R`):** Translucent click-through overlay mode for pixel-perfect UI tracing and instant Pin-to-Diff recapture.
- **Neutral Carbon Studio UI:** Complete redesign of the Menu Bar Studio (`0.0 pt` tab switch height shift), Quick Preview card, Toast/Countdown HUDs, Shortcut Editor, and Beautify Studio in matte neutral carbon surfaces.

### Performance & Security
- Reduced cold idle physical RAM footprint to **`10.8 MB`** (`11.2 MB` peak) with **`0 KB`** retained `IOSurface` memory via deterministic `NSWindow.releaseBackingStoreAndClose()` teardown across every ephemeral panel.
- Hardware GPU region cropping via `SCStreamConfiguration.sourceRect` and zero-copy `"SLRW"` raw BGRA `CGDataProvider` decoding with fail-closed integer-overflow guards.
- Hoisted channel-layout branching in `FastPixelSampler.sampleLumaRow` (~3.5× faster scroll and diff alignment registration) and offloaded recent-capture disk I/O off the main thread.
- Expanded `ShotLiteCoreTests` suite to **32 unit and security regression tests** (`0` compiler warnings).

## [1.4.0] — 2026-12-24

### Added
- Initial public open-source release featuring Area, Window, Full Screen, and 3s Timer captures, 12 GPU-backed annotation tools, Beautify Studio, Floating Pins, zero-RAM out-of-process Vision OCR, live `#HEX` Eyedropper, customizable Carbon global hotkeys, and runtime English/Turkish (`Auto | EN | TR`) localization.
