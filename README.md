# Stelafen

**Stelafen** is a native macOS chess application built with SwiftUI and AppKit (Swift 6, App Sandbox) featuring:

- **Historical AI Piece Sculpting:** Generate monochrome, inverse-outline vector chess pieces inspired by any **Country of Origin** and **Year**, exported as offline `.png` + `.svg` image files into timestamped subfolders inside your chosen report folder.
- **Generated Chess Pieces Library:** Search saved historical piece sets in natural language or Boolean queries and convert the chessboard with one click.
- **Top-Down Fallback AI API Keys:** Store multiple labeled AI API keys in your local macOS Keychain (with an owner-only `0600` AES-GCM sandbox fallback on ad-hoc test builds) with automatic top-down provider and model fallback plus full offline playability.
- **Adaptive Personalization:** Hybrid local FIDE chess rules engine and adaptive AI strategist calibrated slightly above your last match skill level.
- **Rendered Timestamped Markdown Match Reports:** Key mistakes, improvement recommendations, and coaching at the top; full turn-by-turn notation (date, timestamp, city timezone, inter-turn duration, and engine quality) at the bottom — saved as `.md` to your chosen folder and previewed in rendered Markdown.
- **Accessible Pure Monochrome UI:** High-contrast `#000000` / `#FFFFFF` design across Light, Dark, and Auto modes with keyboard-navigable chessboard, live customizable shortcut mapping (unassigned by default), and four-rounded-corner controls.

## Build, Test & Package

```bash
swift test
./scripts/build_macos_app.sh release
./scripts/package_macos_dmg.sh
```
