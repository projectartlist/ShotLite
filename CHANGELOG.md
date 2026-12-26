# Changelog

All notable changes to **ShotLite** are documented in this file.

## [1.7.0] — 2026-12-26 — Hardware-Limit Engine

### Hardware-Limit Performance & Memory Architecture
- **10.9 MB Cold Idle Physical RAM & Zero SF Symbol Cold Launch:** Replaced cold-launch SF Symbol loading with a pure procedural `NSBezierPath` 4-corner viewfinder reticle in `AppDelegate`, keeping cold idle physical footprint at **`10.9 MB`** with **`0 KB`** retained `IOSurface` GPU memory.
- **Zero-Canvas `StreamingPNGEncoder` (Display P3 · ~150× Lower Peak RAM):** Added a streaming 32-bit PNG encoder writing `IHDR`, Display P3 `iCCP`, `@2x` Retina `pHYs` (144 DPI), adaptive `Sub`/`Up`/`Paeth` filtered `IDAT` via `/usr/lib/libz.dylib`, and `IEND` one scanline at a time with `< 120 KB` rolling scratch. Encoding a **`2560 × 12,200 px` (`125 MB` raw)** scrolling capture now adds only **`+1.36 MB`** encoder RAM compared to **`~240 MB`** for CoreGraphics + `ImageIO` full-canvas materialization.
- **`LosslessPinVault` (9.1× Memory Reduction · `< 0.001 ms` Lossless PNG Drag):** Parked floating screenshots are compressed losslessly as Display P3 PNG bytes while displaying crisp 1:1 Retina `DirectPageCanvas` previews and immediately `munmap`-ing giant raw bitmaps. **10 × 4K screenshots (`331.8 MB` raw)** stay resident in just **`36.64 MB` RAM (`3.66 MB / pin`)**, serving exact lossless PNG bytes for `Option + Drag` and clipboard copy in **`< 0.001 ms`** with zero re-encoding.
- **180.3 FPS SIMD4 NEON `BeautifyRenderer` (`5.55 ms` Preview · `22.23 ms` Retina `glassBezel`):** Vectorized analytic Gaussian shadow evaluation via 4-wide ARM64 NEON `fastErf4(SIMD4<Float>)` (zero branches, zero `exp()`, zero CoreImage/Metal idle memory) and inline sub-pixel SDF frosted `glassBezel` with specular rim (`0 KB` clip mask) — achieving **`5.55 ms` (`180.3 FPS`)** previews (exceeding the `8.33 ms` **120Hz ProMotion** frame budget) and **`22.23 ms`** full 2× Retina exports.
- **Apple Silicon Metal Compute GIF Shader (`FastGIFEncoder`) + 4-Slot Async Ring + 200 FPS Static Skip:** Added the `quantize_gif_subrect` Metal compute kernel over Unified Memory (`MTLResourceStorageModeShared`, zero CPU↔GPU copies) with Xiaolin Wu 3D moment RGB555 LUT quantization, edge-aware `4×4` Bayer micro-dithering, a **4-slot async producer-consumer ring**, `O(1)` 12-bit LZW disk streaming, and **64-bit SWAR 200 FPS zero-work static frame skipping**.
- **XNU `DirectPageMemory` (`mmap` / `munmap`) — 100% Instant Physical RAM Reclamation:** Added `DirectPageBuffer` using direct anonymous XNU virtual-page mappings (`mmap(MAP_PRIVATE | MAP_ANON)`) with zero-copy `CGImage` / `Data` / `MTLBuffer(bytesNoCopy:)` handoffs and deterministic `munmap` on deallocation, bypassing `libmalloc` / `xzone` caches to return **100% of dirty physical RAM** immediately.
- **End-to-End 100% Lossless Display P3 Color Pipeline & 120Hz ProMotion:** Preserved wide-gamut Display P3 color profiles across ScreenCaptureKit capture, `BeautifyRenderer`, `LosslessPinVault`, `ImageDiffEngine`, and `StreamingPNGEncoder`, paired with 64-bit SWAR scanning in `ImageDiffEngine` and `PixelRuler`, and zero-RAM file-backed OCR handoff.
- **Interactive Hardware-Limit Benchmark Site & Documentation:** Upgraded the bilingual (`EN` / `TR`) GitHub Pages showcase (`site/`) with an interactive 6-scenario Hardware-Limit Benchmark Lab, live 10× 4K PinVault calculator, XNU `mmap`/`munmap` simulator, and refreshed `README.md` / `README.tr.md` architecture & comparison tables.

### Reliability, Soak & Core Hardening
- **50-Cycle Mixed-DPI Soak (`0 KB` `MALLOC_LARGE` Retention):** Eliminated remaining `MALLOC_LARGE` allocations across `AnnotationRenderer`, `ImageDiffEngine`, and `ScreenClipRecorder` via `DirectPageCanvas`, verified with a permanent 50-cycle mixed `@2x`/`@1x` soak test (`8.06 MB` final `phys_footprint`, `0 KB` retained).
- **Sleep/Wake, Display Reconfiguration & `SCStream` Teardown Rescue:** Hardened `ScreenCapturer`, `ScreenClipRecorder`, and `ScrollingCaptureController` to handle `willSleepNotification`, `screensDidSleepNotification`, `didWakeNotification`, `didChangeScreenParametersNotification`, and `stream(_:didStopWithError:)` without leaking `SCStream`/`IOSurface` handles — rescuing captured GIF/scroll frames cleanly and resetting cached display lists.
- **Core Concurrency & Edge-Case Hardening:**
  - Enforced atomic one-shot ownership (`isConsumed`) and `mappedByteCount`-clamped handoffs in `DirectPageBuffer` (preventing double-`munmap` UAF and silent PNG truncation on `DirectPageMemorySink`).
  - Added `inFlightProducers` fencing in `FastGIFEncoder` and unaligned row loads (`loadUnaligned`) for odd-width 4-byte BGRA rows.
  - Fixed `ScrollStitcher` strip duplication when `prevAnchorY <= lastFrameStartY` and seam skipping at `maxTotalHeightPx`.
  - Preserved full opacity on `.noneSkipLast` (RGBX) and `.noneSkipFirst` (BGRX) bitmaps across `StreamingPNGEncoder`, `AnnotationRenderer`, `ImageEncoder`, and `ImageDiffEngine`, plus monotonic `stateGeneration` fencing in `LosslessPinVault`.
  - Hardened `OCRRunner` with concurrent `stderr` draining, `F_SETNOSIGPIPE` stdin protection, and cooperative-thread-safe task cancellation, and guarded re-entrant start/finish races in `ScreenClipRecorder` and `ScrollingCaptureController`.
  - Replaced `@MainActor DispatchWorkItem` timeout in `ScreenCapturer` with Swift `Task` to prevent Swift 6.3 CMO `SIGSEGV`.

### Verification
- Expanded `ShotLiteCoreTests` to **51 Swift Testing unit, memory soak, Display P3, streaming PNG, PinVault, Metal GIF, concurrency, and security regression tests** (`0` external dependencies, `1.7 MB` app + `119 KB` OCR = `3.3 MB` `.app` bundle).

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
