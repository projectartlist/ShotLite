# Security & Privacy Policy

## Architectural Privacy Guarantees

ShotLite is engineered to be **100% offline and local-only**:

- **Zero Network Calls:** ShotLite imports no networking libraries, makes zero outbound HTTP/socket requests, and includes zero analytics, crash-reporting, or telemetry SDKs.
- **Process-Isolated OCR & Barcode Recognition:** Text (`VNRecognizeTextRequest`) and QR/Barcode (`VNDetectBarcodesRequest`) recognition execute exclusively on-device via Apple Vision inside the short-lived `ShotLiteOCR` subprocess, which exits immediately after writing results over a local pipe.
- **Offline Secret & PII Redaction:** `PIIRedactor` runs 100% locally in memory; detected API keys, `.env` values, JWTs, emails, IBANs, and Luhn payment cards never leave your Mac.
- **Privacy-Safe Keycaster:** When shortcut keycasting is enabled in **Record Clip** mode, ShotLite queries `IsSecureEventInputEnabled()` to suppress all events while password fields are focused and requires `⌘` or `⌃` modifiers for character keys so plain typing and `Option + key` symbols never appear in recorded clips.

## Supported Versions

| Version | Supported |
| :--- | :--- |
| `1.6.x` | Yes |
| `< 1.6.0` | Upgrade to `1.6.0+` recommended |

## Reporting a Vulnerability

If you discover a security or privacy issue (for example, a secret-redaction bypass, buffer handling flaw, or input-filtering leak), please report it privately via [**GitHub Security Advisories**](https://github.com/projectartlist/ShotLite/security/advisories/new) rather than opening a public issue. We aim to triage and patch verified reports within 48 hours.
