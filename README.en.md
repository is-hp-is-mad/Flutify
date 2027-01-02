<div align="center">

<img src="assets/brand/flutify_logo_1024.png" width="112" alt="Flutify" />

# Flutify

[简体中文](README.md) · [繁體中文](README.zh-Hant.md) · [English](README.en.md) · [日本語](README.ja.md) · [한국어](README.ko.md) · [Русский](README.ru.md) · [Español](README.es.md) · [Français](README.fr.md) · [فارسی](README.fa.md)

An unofficial cross-platform Spotify client built with **Flutter + Rust (`flutify_core`)** · Windows (x64 / ARM64) · Android · macOS · iOS · Linux · HarmonyOS

[Download](https://github.com/is-hp-is-mad/Flutify/releases)

[![Release](https://img.shields.io/github/v/release/is-hp-is-mad/Flutify?label=Release&color=2ea44f&cacheSeconds=300)](https://github.com/is-hp-is-mad/Flutify/releases/latest)
[![Beta](https://img.shields.io/github/v/release/is-hp-is-mad/Flutify?include_prereleases&sort=date&filter=*-beta&label=Beta&color=1f6feb&cacheSeconds=300)](https://github.com/is-hp-is-mad/Flutify/releases)
[![Self-Test](https://img.shields.io/github/v/release/is-hp-is-mad/Flutify?include_prereleases&sort=date&filter=*-selftest&label=Self-Test&color=d97706&cacheSeconds=300)](https://github.com/is-hp-is-mad/Flutify/releases)

</div>

---

## ✨ Features

### 🎧 Listening and library
- **Dual sign-in & browsing**: supports both **Web API (in-app web login)** and **Desktop API (QR / OAuth standalone login)**. The login screen automatically probes Widevine / WebView DRM support on the current device and prioritizes the best option. Sign in once and Flutify keeps your session and tokens up to date across Home, Discovery (WatchFeed), Search, playlists, albums, artists, podcast shows and episodes, and animated Canvas artwork
- **Full-track playback while downloading**: supports Widevine (Windows WebView2 / Android Media3 / Linux Chrome & Firefox), FairPlay (macOS / iOS), and Desktop API (PlayPlay v5 tracks & podcasts) with headfile fast-start and progressive decryption, plus ReplayGain volume normalization, crossfades, and resume after restart
- **Two-layer queue**: "Next in queue" (songs you add by hand) and "Next from" a playlist or album (the context queue), plus shuffle, repeat list and repeat track
- **Playlist backup for multiple accounts**: link several Spotify accounts and back up each one's Liked Songs and saved playlists separately. Backups are written to disk atomically, and you can pick individual items to import and merge into the current account. On every backup, each playlist is checked without signing in and marked as public or not: public ones are imported by their ID, the others from the saved tracks

### 📝 Lyrics
- **Multiple sources with aligned translations**: official synced lyrics come first, and missing ones are filled in from [LRCLIB](https://lrclib.net). You can optionally turn on community translations from QQ Music / NetEase Music, matched precisely to the timeline, and convert between Simplified and Traditional Chinese at phrase level
- **Immersive view and desktop integration**: an Apple-style flowing background with line-by-line focus animation, immersive lyrics on the desktop (`F11`), and lyrics embedded in the Windows taskbar
- **Super lyrics**: fills the whole screen with nothing but lyrics, in a style you can adjust, and can also show them on other displays and on the rear display of Xiaomi phones at the same time (`Shift+F11`, see the [guide](docs/SUPER_LYRICS.md))

### 📡 Spotify Connect
- **Control and be controlled**: built on the Dealer WebSocket and the `connect-state/v1` protocol. Control other devices on the same account, or register this device as a player that other devices can find and control, with playback state and progress synced both ways
- **Custom device name**: set the name this device shows in Connect from Settings

### 🎨 Appearance, interaction and network
- **Materials and themes**: choose between two materials, MD3E (Material 3 Expressive) and soft-light glass (Hyper Glass), with dark, light and pure black backgrounds. The accent colour can follow the album artwork automatically
- **Responsive layout and shortcuts**: a three-column desktop layout that switches to the mobile layout with a floating bottom bar when the window gets narrow. Supports system media controls (SMTC / MPRIS / MediaSession / lock screen), in-app shortcuts and custom global shortcuts. App icon menus, widgets, quick settings and more per system: see [System integration](docs/SYSTEM_FEATURES.md) (Chinese)
- **Network routing and cache management**: supports the system proxy or a manual HTTP proxy, Rust HTTP/2 connection pools isolated by task, and an optional `FlutifyPS` HTTPS reverse proxy (the "Spotify gateway") that can switch automatically based on the country/region of your network exit. On desktop, the audio, artwork and lyrics caches can each be moved to their own folder and are cleaned up automatically when they reach the limit
- **In-app updates**: check for and install updates from the `self-test` / `beta` / `release` channels

---

## 🏗️ Architecture

Flutify is layered as **a Flutter presentation layer + highly cohesive domain service ports + a Rust core backend** (see [CODE_STANDARDS.md](docs/CODE_STANDARDS.md) for dependency directions and conventions):

| Layer | Directory | Responsibility |
|---|---|---|
| **Composition and startup** | `lib/app/`, `lib/bootstrap/` | The composition root creates all state and wires up cross-feature interactions; startup builds either the real services or the self-test ones |
| **UI and state** | `lib/ui/`, `lib/providers/`, `lib/theme/`, `lib/l10n/` | Responsive interface, theme and glass rendering, interface text, and orchestration of playback / library / Connect state |
| **Services and ports** | `lib/services/` | Decoupled, independent modules for storage (`storage/`), playback control (`playback/`), backup (`backup/`), the EME loopback host page (`eme/`), Connect, lyrics and more |
| **Rust core** | `rust/flutify_core/` | Exposed through `flutter_rust_bridge`: a unified HTTP/2 client with per-request proxy isolation, single-flight refresh of session/TOTP tokens, the AP protocol (DH/Shannon/Mercury/AudioKey), concurrent segmented downloads, Protobuf/Pathfinder/WatchFeed/LRC/OpenCC encoding and decoding, and atomic file operations for cache and backup |

---

## 📦 Installation

Download the package for your platform from [Releases](https://github.com/is-hp-is-mad/Flutify/releases):

| Platform | Installer / archive | Notes |
|---|---|---|
| **Windows x64** | `*-windows-x64-setup.exe` or `*-windows-x64.zip` | Installer, or a portable version you just unzip and run. The MSVC runtime is included; playback needs the WebView2 Runtime (included with Windows 11 by default) |
| **Windows ARM64** | `*-windows-arm64-setup.exe` or `*-windows-arm64.zip` | Native ARM64 installer or portable version |
| **Android** | `*-android-arm64-v8a.apk` | The right choice for most phones. If you're not sure about your architecture, use `*-android-universal.apk` |
| **Android TV** | `*-android-armeabi-v7a.apk` | Android 6 or later. Has an interface of its own for the remote control and signs in by scanning a code with your phone. See the [Android TV notes](docs/ANDROID_TV.md) (in Chinese) |
| **macOS** | `*-macos.zip` | Includes FairPlay EME playback. Not signed with a Developer ID or notarized by Apple; see the [macOS notes](docs/MACOS.md) |
| **iOS 15+** | `*-ios-unsigned.ipa` | Unsigned: sign it with your own Apple account to install it. Not fully verified on a real device yet; see the [iOS notes](docs/IOS.md) |
| **Linux** | `*-linux-x64.deb` or `*-linux-x64.tar.gz` | Use the `.deb` on Debian/Ubuntu (`sudo apt install ./Flutify-*-linux-x64.deb`), follows system DPI scaling, requires `libmpv`; Web mode uses Chrome / Chromium / Firefox (with Widevine), or sign in directly with Desktop API without a browser. See the [Linux notes](docs/LINUX.md) |
| **HarmonyOS (test support)** | `*-ohos-arm64-unsigned.hap` | API 17+ (HarmonyOS 5.0.5+); unsigned, sign with your own certificate before installing, or build from source per [HarmonyOS notes](docs/HARMONYOS.md). Desktop API is prioritized on login for full-track & podcast playback |

### Quick start
1. When you open the app for the first time, go to "Settings → Log in" and log in on the official Spotify login page that opens.
2. If your network can't reach Spotify directly, set up the system proxy or a manual HTTP proxy in "Settings → Network", or turn on "Spotify gateway" together with automatic region detection (which uses `https://cloudflare.com/cdn-cgi/trace` to determine the country/region of your network exit).
3. On desktop, you can change the cache folders for audio, artwork and lyrics separately in "Settings → Storage & backup" (existing cache files can be moved automatically when you change a folder).

---

## 🌐 Optional self-hosted service

[FlutifyPS](https://github.com/is-hp-is-mad/FlutifyPS) is an optional self-hosted HTTPS reverse proxy for Flutify. It covers the Spotify API, media downloads and Connect connections. If your network can reach Spotify directly, you don't need to deploy it.

> [!WARNING]
> **Using Cloudflare as the reverse proxy is known to carry an extremely high chance of getting your Spotify account banned. Be careful when setting up a reverse proxy.**

For deployment, see the [FlutifyPS deployment and setup guide](https://github.com/is-hp-is-mad/FlutifyPS#部署). Once it's deployed, enter the HTTPS address and credentials in "Settings → Network → Spotify gateway".

---

## 🧪 Known limitations

- **macOS**: not signed with a Developer ID or notarized, so you need to allow it in the system's "Privacy & Security" settings the first time you open it.
- **iOS**: the package is unsigned, so an iPhone will not install it as is. Apps signed with a free Apple account have to be signed again after 7 days; see the [iOS notes](docs/IOS.md).
- **Linux**: there is no built-in WebView. Web login mode depends on Google Chrome / Chromium / Firefox (with Widevine) and `libmpv`; you can also sign in directly with Desktop API for standalone playback without a browser. See the [Linux notes](docs/LINUX.md).
- **HarmonyOS (test support)**: releases include an unsigned `arm64` `.hap` (self-signing required). ArkWeb does not support Widevine, so the login screen prioritizes **Desktop API (PlayPlay v5)** for full-track and podcast playback; super lyrics cannot yet be shown separately on other displays. See the [HarmonyOS notes](docs/HARMONYOS.md).

If you run into a problem, feel free to open an [issue](https://github.com/is-hp-is-mad/Flutify/issues).

---

## ⚠️ Disclaimer

- This is an unofficial third-party client. **It is not affiliated with Spotify AB in any way.** `Spotify` is a registered trademark of Spotify AB.
- This project is for learning and research only. Using a third-party client may violate the Spotify Terms of Service. **Your account may be restricted, so using a secondary account is recommended.** You bear the consequences of using it.
- This project does not provide or store any audio or copyrighted content. All data comes from the user's own Spotify account and public lyrics sources.
- Please support official releases and subscribe to Spotify Premium.

---

## 📄 License and development

- License: [MIT License](LICENSE). Notices for bundled third-party components are in [THIRD_PARTY_NOTICES.md](THIRD_PARTY_NOTICES.md).
- Development and build guide: see [docs/DEVELOPMENT.md](docs/DEVELOPMENT.md).

## 🙏 Acknowledgements

Thanks to the <a href="https://linux.do">LINUX DO</a> community for its feedback and support.
