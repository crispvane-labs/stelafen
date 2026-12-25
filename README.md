# Stelafen

**Stelafen** is a native macOS chess application built with SwiftUI and AppKit (Swift 6, App Sandbox) featuring:

- **Historical AI Piece Sculpting:** Generate monochrome, inverse-outline vector chess pieces inspired by any **Country of Origin** and **Year**.
- **Top-Down Fallback AI API Keys:** Store multiple labeled AI API keys securely in the macOS Keychain with automatic top-down fallback and full offline playability.
- **Adaptive Personalization:** Hybrid local FIDE chess rules engine and adaptive AI strategist calibrated slightly above your last match skill level.
- **Timestamped Markdown Match Reports:** Turn-by-turn chess notation with date, timestamp, city timezone code, inter-turn durations, and plain-English coaching saved to your chosen folder.
- **Accessible Pure Monochrome UI:** High-contrast `#000000` / `#FFFFFF` design across Light, Dark, and Auto modes with four-rounded-corner board and controls.

## Build & Test

```bash
swift test
./scripts/build_macos_app.sh
```
