<div align="center">

<img src="assets/brand/flutify_logo_1024.png" width="112" alt="Flutify" />

# Flutify

[简体中文](README.md) · [繁體中文](README.zh-Hant.md) · [English](README.en.md) · [日本語](README.ja.md) · [한국어](README.ko.md) · [Русский](README.ru.md) · [Español](README.es.md) · [Français](README.fr.md) · [فارسی](README.fa.md)

以 **Flutter + Rust（`flutify_core`）** 打造的跨平台 Spotify 第三方用戶端 · Windows (x64 / ARM64) · Android · macOS · iOS · Linux · HarmonyOS

[下載安裝](https://github.com/is-hp-is-mad/Flutify/releases)

[![正式版](https://img.shields.io/github/v/release/is-hp-is-mad/Flutify?label=%E6%AD%A3%E5%BC%8F%E7%89%88&color=2ea44f&cacheSeconds=300)](https://github.com/is-hp-is-mad/Flutify/releases/latest)
[![Beta 版](https://img.shields.io/github/v/release/is-hp-is-mad/Flutify?include_prereleases&sort=date&filter=*-beta&label=Beta&color=1f6feb&cacheSeconds=300)](https://github.com/is-hp-is-mad/Flutify/releases)
[![Self-Test 版](https://img.shields.io/github/v/release/is-hp-is-mad/Flutify?include_prereleases&sort=date&filter=*-selftest&label=Self-Test&color=d97706&cacheSeconds=300)](https://github.com/is-hp-is-mad/Flutify/releases)

</div>

---

## ✨ 核心功能

### 🎧 聽歌與音樂庫
- **雙通道登入與瀏覽**：支援 **Web API（網頁登入）** 與 **Desktop API（掃碼 / OAuth 獨立登入）** 兩種登入方式，登入頁會自動偵測目前平台是否具備 Widevine / WebView 解密能力並優先推薦合適方式；登入一次即可自動維護工作階段與權杖，支援首頁、探索（WatchFeed）、搜尋、播放清單、專輯、藝人、Podcast 節目與單集、Canvas 動態封面
- **全曲播放與邊下載邊播放**：支援 Widevine（Windows WebView2 / Android Media3 / Linux Chrome & Firefox）、FairPlay（macOS / iOS）以及 Desktop API（PlayPlay v5 曲目與 Podcast）headfile 秒開與串流解密；支援依檔案響度資料自動音量均衡（ReplayGain）、歌曲間淡入淡出，以及重新啟動後從上次位置繼續播放
- **雙層播放佇列**：支援「下一首播放（手動佇列）」與「來自播放清單/專輯（情境佇列）」、隨機播放、列表循環與單曲循環
- **多帳戶播放清單備份**：支援綁定多個 Spotify 帳戶，各自獨立備份已按讚的歌曲與收藏的播放清單，以原子方式寫入磁碟，並可勾選部分項目合併匯入目前帳戶；每次備份會在不登入的情況下檢查播放清單是否公開並標註，公開的依 ID 匯入，非公開的使用已儲存的曲目

### 📝 歌詞體驗
- **多來源歌詞與譯文對齊**：優先取得官方同步歌詞，缺少時自動從 [LRCLIB](https://lrclib.net) 補全；可選擇啟用 QQ 音樂 / 網易雲音樂社群譯文，依時間軸精準對齊，並支援詞組級簡繁轉換
- **沉浸與桌面整合**：Apple 風格流動背景與逐行焦點動效、桌面沉浸式歌詞（`F11`），以及 Windows 嵌入式工作列歌詞
- **超級歌詞**：整塊螢幕只放歌詞，樣式可調，可以同時顯示到其他顯示器和小米手機背面螢幕（`Shift+F11`，見 [說明](docs/SUPER_LYRICS.md)）

### 📡 Spotify Connect
- **雙向控制與接收端**：以 Dealer WebSocket 與 `connect-state/v1` 協定為基礎，既可遙控同帳戶的其他裝置，也可將本機註冊為可被其他裝置發現和遙控的播放端，播放狀態與進度雙向同步
- **自訂裝置名稱**：可在設定中自訂目前裝置在 Connect 顯示的名稱

### 🎨 外觀、互動與網路
- **材質與主題**：可選 MD3E（Material 3 Expressive）與柔光玻璃（Hyper Glass）兩種材質，支援深/淺色及純黑背景，強調色可自動跟隨專輯封面
- **響應式版面與快速鍵**：桌面三欄版面，視窗變窄時自動切換為行動版懸浮底欄互動；支援系統媒體控制（SMTC / MPRIS / MediaSession / 鎖定畫面）、應用程式內快速鍵與自訂全域快速鍵；各系統的圖示選單、小工具、快速設定等見 [系統整合](docs/SYSTEM_FEATURES.md)
- **網路路由與快取管理**：支援系統代理 / 手動 HTTP 代理、依任務隔離的 Rust HTTP/2 連線池，以及可選的 `FlutifyPS` HTTPS 反代與依網路出口國家/地區自動切換；桌面版支援音訊、封面、歌詞快取分目錄遷移，並依上限自動清理
- **應用程式內更新**：支援檢查並安裝 `self-test` / `beta` / `release` 通道更新

---

## 🏗️ 技術架構

Flutify 採用 **Flutter 表現層 + 高內聚領域服務埠 + Rust 核心後端** 的分層架構（相依方向與規範見 [CODE_STANDARDS.md](docs/CODE_STANDARDS.md)）：

| 層級 | 目錄 | 職責說明 |
|---|---|---|
| **組裝與啟動層** | `lib/app/`、`lib/bootstrap/` | 組合根建立全部狀態並接通跨功能連動，啟動時建構真實或自測服務 |
| **UI 與狀態層** | `lib/ui/`、`lib/providers/`、`lib/theme/`、`lib/l10n/` | 響應式介面、主題/玻璃算繪、介面文案，播放/音樂庫/Connect 狀態編排 |
| **服務與埠層** | `lib/services/` | 依儲存（`storage/`）、播放控制（`playback/`）、備份（`backup/`）、EME 回送宿主頁（`eme/`）、Connect 與歌詞等獨立模組解耦 |
| **Rust 核心層** | `rust/flutify_core/` | 透過 `flutter_rust_bridge` 提供統一的 HTTP/2 用戶端與依請求的代理隔離、工作階段/TOTP 權杖單次合併更新（single-flight）、AP 協定（DH/Shannon/Mercury/AudioKey）、分段並行下載、Protobuf/Pathfinder/WatchFeed/LRC/OpenCC 編解碼，以及快取/備份的原子檔案操作 |

---

## 📦 安裝

從 [Releases](https://github.com/is-hp-is-mad/Flutify/releases) 下載對應平台的安裝檔：

| 平台 | 安裝檔 / 壓縮檔 | 說明 |
|---|---|---|
| **Windows x64** | `*-windows-x64-setup.exe` 或 `*-windows-x64.zip` | 安裝版或解壓縮即用的可攜式版本；附帶 MSVC 執行階段程式庫，播放需要 WebView2 執行階段（Windows 11 預設內建） |
| **Windows ARM64** | `*-windows-arm64-setup.exe` 或 `*-windows-arm64.zip` | 原生 ARM64 安裝版或可攜式版本 |
| **Android** | `*-android-arm64-v8a.apk` | 絕大多數手機選這個版本；不確定架構可選 `*-android-universal.apk` |
| **Android TV** | `*-android-armeabi-v7a.apk` | Android 6 及以上，有專門的電視介面，用遙控器操作，登入用手機掃碼，詳見 [Android TV 說明](docs/ANDROID_TV.md) |
| **macOS** | `*-macos.zip` | 含 FairPlay EME 播放支援；未做 Developer ID 簽署與 Apple 公證，詳見 [macOS 說明](docs/MACOS.md) |
| **iOS 15+** | `*-ios-unsigned.ipa` | 未簽署，需用自己的 Apple 帳戶簽署後安裝，尚未在實機上完整驗證，詳見 [iOS 說明](docs/IOS.md) |
| **Linux** | `*-linux-x64.deb` 或 `*-linux-x64.tar.gz` | Debian/Ubuntu 用 `.deb`（`sudo apt install ./Flutify-*-linux-x64.deb`），遵循系統 DPI 縮放，執行需要 `libmpv`；Web 模式呼叫系統 Chrome / Chromium / Firefox（含 Widevine），也支援直接以 Desktop API 獨立播放，詳見 [Linux 說明](docs/LINUX.md) |
| **HarmonyOS（測試支援）** | `*-ohos-arm64-unsigned.hap` | API 17+（HarmonyOS 5.0.5+）；未簽署，需自簽後安裝，或依 [HarmonyOS 說明](docs/HARMONYOS.md) 自行建置；推薦登入時直接使用 Desktop API 播放全曲與 Podcast |

### 快速上手
1. 首次開啟時進入「設定 → 登入」，在彈出的 Spotify 官方登入頁完成登入。
2. 若目前網路無法直接連上 Spotify，可在「設定 → 網路」設定系統/手動 HTTP 代理，或開啟「Spotify 反代」並搭配自動地區偵測（透過 `https://cloudflare.com/cdn-cgi/trace` 判斷出口國家/地區）。
3. 桌面版可在「設定 → 儲存與備份」分別為音訊、封面與歌詞調整快取目錄（修改時支援自動遷移舊快取）。

---

## 🌐 可選自架服務

[FlutifyPS](https://github.com/is-hp-is-mad/FlutifyPS) 是 Flutify 的可選自架 HTTPS 反代服務，涵蓋 Spotify API、媒體下載與 Connect 連線。若目前網路環境可直接存取 Spotify，則無需部署。

> [!WARNING]
> **已知使用 Cloudflare 反向代理導致 Spotify 封號的機率極高，請謹慎反代。**

部署方式見 [FlutifyPS 部署與接入說明](https://github.com/is-hp-is-mad/FlutifyPS#部署)，部署後在「設定 → 網路 → Spotify 反代」填入 HTTPS 位址與憑證資訊即可。

---

## 🧪 已知注意事項

- **macOS**：未做 Developer ID 簽署與公證，首次開啟需在系統「隱私權與安全性」中允許。
- **iOS**：安裝包未簽署，iPhone 無法直接安裝；用免費 Apple 帳戶簽署的應用程式 7 天後需要重新簽署，詳見 [iOS 說明](docs/IOS.md)。
- **Linux**：不內建 WebView，Web 登入模式仰賴本機 Google Chrome / Chromium / Firefox（含 Widevine）及 `libmpv`；也可在登入頁直接使用 Desktop API 獨立登入與播放，無需瀏覽器；詳見 [Linux 說明](docs/LINUX.md)。
- **HarmonyOS（測試支援）**：發布頁提供未簽署 `arm64` `.hap`（需自簽安裝）；ArkWeb 不支援 Widevine，登入頁預設優先推薦 **Desktop API（PlayPlay v5）** 獨立登入並播放全曲與 Podcast；超級歌詞還不能單獨顯示到其他螢幕，詳見 [HarmonyOS 說明](docs/HARMONYOS.md)。

遇到問題歡迎提交 [Issue](https://github.com/is-hp-is-mad/Flutify/issues)。

---

## ⚠️ 免責聲明

- 本專案為非官方第三方用戶端，**與 Spotify AB 沒有任何關聯**，`Spotify` 是 Spotify AB 的註冊商標。
- 本專案僅供學習與研究交流使用。使用第三方用戶端可能違反 Spotify 服務條款，**存在帳戶受限風險，建議使用小號**，相關後果由使用者自行承擔。
- 本專案不提供、不儲存任何音訊或版權內容，所有資料均來自使用者自己的 Spotify 帳戶及公開歌詞來源。
- 請支持正版，訂閱 Spotify Premium。

---

## 📄 授權條款與開發

- 授權條款：[MIT License](LICENSE)，隨附第三方元件聲明見 [THIRD_PARTY_NOTICES.md](THIRD_PARTY_NOTICES.md)。
- 開發與建置指南：見 [docs/DEVELOPMENT.md](docs/DEVELOPMENT.md)。

## 🙏 致謝

感謝 <a href="https://linux.do">LINUX DO</a> 社群的回饋與支持。
