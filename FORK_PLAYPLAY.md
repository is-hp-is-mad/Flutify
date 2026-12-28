# Flutify PlayPlay v5 Fork (`flutify-fork`)

本 Fork 基于 `is-hp-is-mad/flutify`，将播放管线升级为 **纯 Rust PlayPlay v5 + 硬件 AES-128-CTR 原生播放**（脱离 WebView2/Widevine EME，零外部 DLL、零 Unicorn），并实现**开启 Desktop API 开关后，用当前 Web 账号发起 Desktop OAuth2 PKCE + DPoP 授权**。

## 核心改动一览

### 1. 纯 Rust 核心嵌入 (`rust/playplay_core/` → `rust/flutify_core/`)
- 将零依赖纯 Rust 的 `playplay-core`（内嵌 `rust/assets/playplay_lifted.bin.z`）直接静态链接进 `rust_lib_flutify`，无需重新运行 `flutter_rust_bridge_codegen`，零外部 DLL / Unicorn 依赖。
- 直接导出 4 个 C-ABI 符号供 `dart:ffi` 调用：
  - `playplay_extract_key(obf_key, out_aes_key)`：16B `obfuscated_key` → 16B 明文 AES-128 密钥 `K0`（~180ms，内存缓存）
  - `playplay_decrypt_range(aes_key, offset, in_buf, out_buf, len)`：纯 Rust 硬件加速 `AES-128-CTR`（4.82 MB 约 4 ms）
  - `playplay_generate_es256_pem(out_buf, cap)`：生成 RFC 9449 DPoP 所需的 P-256 PKCS8 PEM 私钥
  - `playplay_make_dpop_jwt(pem, htm, htu, nonce, out_buf, cap)`：签发 DPoP ES256 JWT

### 2. Desktop 授权和账号数据

- 默认关闭。打开开关、完成 Web 登录或启动时恢复已启用的 Web 会话，都会检查当前账号是否需要 Desktop 授权。已验证的授权可以复用，关闭开关会保留授权，退出账号则清除。
- 授权页使用登录时的浏览器会话。如果 Spotify 要求确认，用户可在页面中确认或取消。回调地址为 `http://127.0.0.1:8898/login`。WebView 导航和本机回环监听共用一次性校验，拒绝路径或 `state` 不符的回调。
- 换取令牌后核对账号。拒绝授权、取消或账号不符时保留 Web 登录，并可在播放设置中重试。
- 曲库、歌单、歌词、Canvas 和发现流使用当前授权对应的访问令牌、client-token 和请求头。Desktop 数据请求不走只保存 Web 会话的 Rust 查询接口。发现流的 spclient protobuf 接口仍把平台头声明为 Android（见 `docs/DISCOVERY_FEED.md`）。独立的备份账号保留原有的身份。

### 3. 播放模式切换与封号风险确认（默认 WebView）
- 文件：`lib/models/app_preferences.dart`、`lib/ui/screens/settings/sections/playback_section.dart`、`lib/services/protocol/playplay_track_audio_source.dart`、`lib/bootstrap/app_bootstrap.dart`
- **默认使用 WebView (EME) 播放**（`AppPreferences.useDesktopPlayPlayApi = false`），确保开箱即用且不主动触发非官方协议调用。
- 在 **设置 → 播放** 中提供「使用 Desktop API (PlayPlay v5) 播放」开关：
  - 关闭时立即切回默认 WebView (EME)；
  - 开启时弹出风险提示弹窗，**必须手动勾选「我已知晓并自愿承担封号风险」复选框后**「确认切换」按钮才会解锁。已有 Web 登录时，确认后会直接发起 Desktop 授权。

### 4. 原生 Ogg Vorbis 播放源 (`PlayPlayTrackAudioSource`)
- 文件：`lib/services/protocol/playplay_track_audio_source.dart`、`lib/services/playplay/playplay_native_ffi.dart`、`lib/bootstrap/app_bootstrap.dart`、`lib/app/flutify_app.dart`
- 启用 Desktop API 模式后走 PlayPlay v5 管线：`extended-metadata` → `POST /playplay/v1/key/{file_id}` → `PlayPlayNativeFfi.extractAudioKey` → `storage-resolve/v2` → `PlayPlayNativeFfi.decryptRange` → 剥离 `0xA7` 头部缓存标准 `.ogg`，直接返回 `LoadedAudio(file: oggFile, emeContent: null)`，由 `just_audio` / `media_kit` (libmpv) 原生低延迟播放。
- 未开启开关、播客/剧集或尚未完成 Desktop 授权时自动无缝回退到原有 `EmeTrackAudioSource`。

## 构建
1. Rust 核心已在本机验证通过：`cd rust/flutify_core && cargo build --release`
2. 安装 Flutter SDK (`>= 3.12`) 后直接运行 `flutter build windows` / `flutter build macos` / `flutter build linux` / `flutter build apk`。
