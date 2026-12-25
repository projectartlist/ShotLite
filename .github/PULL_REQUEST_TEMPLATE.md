## Summary

- What does this PR change and why?

## Engineering Checklist

- [ ] **Zero external dependencies:** `Package.swift` remains 100% pure Swift 6 + Apple frameworks.
- [ ] **Zero compiler warnings:** `bash scripts/test.sh` and `bash scripts/build-app.sh` compile cleanly.
- [ ] **Memory & GPU hygiene:** Ephemeral windows/panels release backing stores on close (`0 KB` idle `IOSurface`).
- [ ] **Bilingual parity:** All user-facing strings use `L10n.text(en:tr:)`.
- [ ] **Tests:** Added or updated unit tests in `Tests/ShotLiteCoreTests/ShotLiteCoreTests.swift`.
