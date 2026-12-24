# Contributing to ShotLite

Thank you for your interest in contributing to ShotLite.

## Engineering Principles

ShotLite is built around a strict set of native macOS constraints:

1. **Zero external dependencies.** Keep `Package.swift` free of third-party packages — use pure Swift 6 and built-in Apple frameworks (`AppKit`, `ScreenCaptureKit`, `CoreGraphics`, `CoreText`, `ImageIO`, `Vision`, `Carbon`, `ServiceManagement`).
2. **Ultra-low idle memory footprint.**
   - Ephemeral windows/panels must tear down cleanly and drop GPU backing stores (`0 KB` idle `IOSurface`).
   - Heavy subsystems (such as Vision/CoreML OCR) run inside the isolated short-lived `ShotLiteOCR` helper process so zero ML memory stays resident in the main app.
   - Avoid retaining full-resolution `CGImage` or raw PNG buffers in idle UI views.
3. **120 FPS GPU-first rendering.** Prefer `CALayer` / `CAShapeLayer` compositing over full-screen CPU `draw(_:)` redraws, and stop all repeating animations on hover exit or view teardown.
4. **Zero compiler warnings.** Both `scripts/test.sh` and `scripts/build-app.sh` must build cleanly without warnings.

## Local Development

Requirements:
- macOS 14.0+ (Apple Silicon or Intel)
- Swift 6.0+ (Xcode 16+ or macOS Command Line Tools)

```bash
# Run unit tests
bash scripts/test.sh

# Build release .app bundle (CMO + dead_strip)
bash scripts/build-app.sh

# Build and install to /Applications/ShotLite.app
bash scripts/build-app.sh --install
```

You can override the bundle identifier or signing identity locally if needed:

```bash
SHOTLITE_BUNDLE_ID="com.example.ShotLite" SHOTLITE_SIGN_IDENTITY="-" bash scripts/build-app.sh
```

## Pull Requests

- Keep pull requests focused on a single feature or bug fix.
- Add or update Swift Testing cases in `Tests/ShotLiteCoreTests/ShotLiteCoreTests.swift` whenever modifying core geometry, rendering, encoding, or sampling logic.
- Verify both `bash scripts/test.sh` and `bash scripts/build-app.sh` pass before opening a PR.
