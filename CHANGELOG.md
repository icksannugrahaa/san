# Changelog

All notable changes to **SAN (Sandroid Assistant Notch)** are documented in this file.

## [1.0.0] - 2026-12-06

### Added
- **Full SAN Brand & Sandroid Droid Mascot**:
  - Original emerald-mint Sandroid droid mascot rendered natively across macOS/iOS (Swift Canvas), Android (Jetpack Compose Canvas), and Windows/Linux (HTML5 Canvas) with dual glowing antennae, dark glass visor, neon-mint LED eyes & smile, chest core LED, and jetpack thruster flames.
  - Original SAN app icons, menu bar template icons, Android status bar & widget preview vectors generated from the Sandroid emblem.
  - 29 original synthesized droid/chime WAV sounds (`scripts/generate-san-sounds.py`).
- **Cross-Device Mac ↔ Android Sync Hub**:
  - Bidirectional encrypted LAN clipboard sync (Copies), Quick Settings tile, notification quick actions, and `Copy to Mac` text-selection menu.
  - Bidirectional Files & Shelf sharing (including Android single/multi-file Share target and native macOS notifications).
  - Bidirectional notification mirroring with remote Reply/Dismiss.
  - Android LAN Screen Monitor & optional Accessibility remote touch/keyboard control (`PhoneIslandView`, `PhoneScreenWindow`).
- **macOS Notch Utilities & Main Menu**:
  - System Monitor (live CPU/RAM/network + safe process Force Quit).
  - Clean Storage (`getattrlistbulk` disk scanner + Smart Sweeps).
  - Copies retention (`Last`, `5m`–`24h`), 2FA/TOTP Keychain vault, Dev Tools (JSON, Timestamp WIB/UTC, Color picker), CSPRNG Passwords vault, unified Files & Shelf, and split Left/Right Main Menu.
- **Full Ecosystem**:
  - `SanApple` (macOS & iOS), `android` (`id.my.sandroid.san`), `windows` & `linux` (Tauri 2), `san-brain` memory CLI/MCP, `san-cloud`, `san-relay`, and community **San-Bots** templates.
