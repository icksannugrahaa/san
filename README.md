<div align="center">

<img src="docs/media/san-icon.png" width="96" alt="SAN icon">

# SAN — Sandroid Assistant Notch

**Your emerald droid companion that lives in your Mac's notch — or at the top of your screen on Windows and Linux — and bridges your AI coding agents, developer utilities, and Android/iOS phone.**

![macOS 15+](https://img.shields.io/badge/macOS-15%2B-black?logo=apple)
![iOS 18+](https://img.shields.io/badge/iOS-18%2B-black?logo=apple)
![Android 11+](https://img.shields.io/badge/Android-11%2B-3DDC84?logo=android&logoColor=white)
![Windows 10/11](https://img.shields.io/badge/Windows-10%2F11-0078D4?logo=windows&logoColor=white)
![Linux](https://img.shields.io/badge/Linux-AppImage%20%7C%20deb%20%7C%20rpm-FCC624?logo=linux&logoColor=black)
![Swift 6](https://img.shields.io/badge/Swift-6-F05138?logo=swift&logoColor=white)
![Tauri 2](https://img.shields.io/badge/Tauri-2-FFC131?logo=tauri&logoColor=black)
![License: MIT](https://img.shields.io/badge/license-MIT-green)

</div>

---

## Meet Sandroid

**Sandroid** is the mint-emerald droid mascot of the Sandroid ecosystem (`sandroid.my.id`): dual glowing antennae, dark glass visor with neon-mint eyes that track your cursor, chest core LED, jetpack thrusters when hopping or flying onto your desktop, and 29 original synthesized droid chimes.

## Core Capabilities

- **Live AI Coding Agents**: Monitor Claude Code, Codex, Gemini CLI, Antigravity, Cursor, Copilot CLI, OpenCode, Hermes, and more directly in the notch with live diffs, one-click Allow/Deny approvals, and multi-choice prompts.
- **Cross-Device Mac ↔ Android Sync Hub**:
  - **Copies (Clipboard Sync)**: Bidirectional encrypted LAN sync between Mac Copies and Android, plus Quick Settings tile, notification quick actions, and a `Copy to Mac` text-selection menu.
  - **Files & Shelf**: Drop, paste, drag-out, and send/receive files between Mac Files & Shelf and Android (including Android Share target).
  - **Notification Mirroring**: Show selected Android app notifications on Mac with remote Reply/Dismiss, and mirror Mac alerts to Android.
  - **Phone Screen Monitor & Remote Control**: Stream your Android screen over LAN to Mac (`PhoneIslandView` & `PhoneScreenWindow`) with optional remote touch/keyboard control.
- **Built-in Developer & Productivity Utilities (macOS Notch)**:
  - **System Monitor**: Live CPU, RAM, disk, network throughput, and safe process Force Quit.
  - **Clean Storage**: High-speed `getattrlistbulk` disk scanner and Smart Sweeps for developer caches.
  - **Copies Retention**: Recent clipboard history (`Last`, `5m`–`24h`) with disk persistence and auto-prune.
  - **2FA / TOTP**: Live 30s authenticator codes, `otpauth://` / Base32 import, and Keychain vault.
  - **Dev Tools**: JSON prettify/minify, Unix timestamp (`WIB`/`UTC`) & days-between calculator, and native screen color picker.
  - **Passwords**: CSPRNG password generator with concealed copy and Keychain vault (optional Touch ID / password lock).
  - **Split Main Menu**: Customizable Left/Right header quick-launch menus.
- **SAN Flow & Notetaker**: Hold-to-dictate voice input (offline Parakeet / macOS speech), local call recording with transcript/summary, and voice commands (**« OK SAN »**).
- **Memory (`san-brain`) & San-Bots**: Local searchable memory across sessions plus autonomous **San-Bots** that prepare draft PRs, reviews, and briefs awaiting your click.
- **Integrations**: GitHub, Vercel, Stripe, n8n, Notion, Cal.com, Resend, Apple Mail / Outlook, Spotify, Apple Music, Crypto Portfolio, and WhatsApp/Telegram bridges.

## Repository Layout

| Path | Description |
|---|---|
| `SanApple/` | Native Swift 6 / SwiftUI macOS, iOS, and WidgetKit targets (`SanApp`, `SanKit`, `SanPhone`, `SanWidgets`) |
| `android/` | Native Kotlin / Jetpack Compose Android companion (`id.my.sandroid.san`) |
| `windows/` | Cross-platform Tauri 2 (Rust + TypeScript) app for Windows & Linux |
| `linux/` | Linux desktop integration & packaging |
| `brain/` | `san-brain` local memory CLI & MCP server |
| `cloud/` | `san-cloud` background runner for San-Bots |
| `relay/` | `san-relay` stateless Cloudflare Worker for mobile push relay |
| `community/san-bots/` | Community San-Bot team templates |
| `scripts/` | Build, test, icon (`generate-san-icons.py`), and synth sound (`generate-san-sounds.py`) scripts |

## Quick Start

### macOS
```bash
cd SanApple && xcodegen && xcodebuild -scheme SanApp -configuration Debug build
```

### Android
```bash
cd android && ./gradlew testDebugUnitTest assembleDebug
```

### Windows & Linux
```bash
cd windows && npm install && npm run tauri dev
```

### SAN Brain CLI
```bash
cd brain && npm install && npm run build
```

## License

MIT License — © 2026 Icksan Nugraha (Sandroid). See [LICENSE](LICENSE) and [THIRD_PARTY_NOTICES.md](THIRD_PARTY_NOTICES.md).
