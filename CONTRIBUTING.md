# Contributing to ShotLite

Thank you for your interest in contributing to ShotLite.

## Engineering Principles

ShotLite is built around strict native macOS performance, privacy, and visual-craft standards:

1. **Zero external dependencies & 100% offline execution.** Keep `Package.swift` free of third-party packages and network calls — use pure Swift 6 and Apple system frameworks (`AppKit`, `ScreenCaptureKit`, `AVFoundation`, `CoreGraphics`, `CoreText`, `ImageIO`, `Vision`, `Carbon`, `ServiceManagement`).
2. **Ultra-low idle memory footprint (`~11 MB` RAM, `0 KB` `IOSurface`).**
   - Every ephemeral window or panel must tear down via `releaseBackingStoreAndClose()` and trigger `MemoryStats.reclaimUnusedMemory()` so zero GPU window backing stores stay resident after closing.
   - Heavy ML subsystems (Vision OCR & QR/Barcode decoding) run inside the isolated short-lived `ShotLiteOCR` helper executable so `0 KB` of Vision/CoreML heap remains in `ShotLite`.
   - Never retain full-resolution `CGImage` or multi-megabyte raw PNG buffers in idle views; pass lightweight thumbnails plus disk backing URLs.
3. **120 FPS GPU-first UI & Neutral Carbon craft.** Prefer `CALayer` / `CAShapeLayer` compositing over full-screen CPU `draw(_:)` repaints, use `StudioTheme` matte neutral carbon tokens (avoiding saturated neon gradients), and maintain `0.0 pt` layout stability across tabs and bilingual labels.
4. **Privacy by default.** Never log or render raw keystrokes; any input telemetry (such as the Clip Recorder shortcut keycaster) must enforce `IsSecureEventInputEnabled()` checks and require command/control modifiers.
5. **Bilingual parity (`EN` + `TR`) & zero warnings.** Route every user-facing string through `L10n.text(en:tr:)` and ensure both `bash scripts/test.sh` and `bash scripts/build-app.sh` complete with **0 compiler warnings**.

## Local Development

Requirements:
- macOS 14.0+ (Apple Silicon or Intel)
- Swift 6.0+ (Xcode 16+ or macOS Command Line Tools)

```bash
# Run all 32 unit & security regression tests
bash scripts/test.sh

# Build release .app bundle (arm64, CMO + dead_strip)
bash scripts/build-app.sh

# Build and install to /Applications/ShotLite.app
bash scripts/build-app.sh --install
```

Override the bundle identifier or signing identity locally if needed:

```bash
SHOTLITE_BUNDLE_ID="com.example.ShotLite" SHOTLITE_SIGN_IDENTITY="-" bash scripts/build-app.sh
```

## Pull Requests

- Keep pull requests focused on a single capability or bug fix.
- Add or update Swift Testing cases in `Tests/ShotLiteCoreTests/ShotLiteCoreTests.swift` whenever modifying core geometry, diff alignment, PII detection, pixel sampling, rendering, or encoding logic.
- Verify both `bash scripts/test.sh` and `bash scripts/build-app.sh` pass with zero warnings before opening a PR.
