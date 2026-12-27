# Flutify PlayPlay v5 Fork (`flutify-fork`)

本 Fork 基于 `is-hp-is-mad/flutify`，将播放管线升级为 **纯 Rust PlayPlay v5 + 硬件 AES-128-CTR 原生播放**（脱离 WebView2/Widevine EME，零外部 DLL、零 Unicorn），并实现**开启 Desktop API 开关后，登录时零点击自动授权 Desktop OAuth2 PKCE + DPoP**。

## 核心改动一览

### 1. 纯 Rust 核心嵌入 (`rust/playplay_core/` → `rust/flutify_core/`)
- 将零依赖纯 Rust 的 `playplay-core`（内嵌 `rust/assets/playplay_lifted.bin.z`）直接静态链接进 `rust_lib_flutify`，无需重新运行 `flutter_rust_bridge_codegen`，零外部 DLL / Unicorn 依赖。
- 直接导出 4 个 C-ABI 符号供 `dart:ffi` 调用：
  - `playplay_extract_key(obf_key, out_aes_key)`：16B `obfuscated_key` → 16B 明文 AES-128 密钥 `K0`（~180ms，内存缓存）
  - `playplay_decrypt_range(aes_key, offset, in_buf, out_buf, len)`：纯 Rust 硬件加速 `AES-128-CTR`（4.82 MB 约 4 ms）
  - `playplay_generate_es256_pem(out_buf, cap)`：生成 RFC 9449 DPoP 所需的 P-256 PKCS8 PEM 私钥
  - `playplay_make_dpop_jwt(pem, htm, htu, nonce, out_buf, cap)`：签发 DPoP ES256 JWT

### 2. 开启开关后，登录时零点击自动授权 (`PlayPlayDesktopAuthService`)
- 文件：`lib/services/auth/playplay_desktop_auth_service.dart`、`lib/ui/screens/auth/web_login_screen.dart`、`lib/services/storage/auth_session_store.dart`
- **只在「使用 Desktop API (PlayPlay v5) 播放」开关打开时进行**。开关关着时（默认），网页登录后不申请 Desktop 授权，应用启动时也不读取本机 Spotify Desktop 的登录；以前已经存下的授权不会被删除。
- 开关打开时，用户在 Flutify 内置 WebView 完成 `open.spotify.com` 登录并拿到 `sp_dc` 后，在 `completeWebSignIn()` 紧接着**静默触发 `authorizeViaWebView()`**：
  1. 启动本地一次性回环监听 `http://127.0.0.1:<随机端口>/login`；
  2. 在同一个已登录的 WebView 中加载 Desktop OAuth2 PKCE 授权 URL（`client_id = 65b708073fc0480ea92a077233ca87bd`）；
  3. 依托 Spotify 已登录会话自动跳转 + Flutify 原生 `kConsentAutoApproveScript` 自动放行，**全程零点击**；
  4. 回环截获 `code` 后立即用纯 Rust 生成的 ES256 P-256 密钥签发 DPoP JWT（含自动 `dpop-nonce` 重试）换取 Desktop `access_token` + `refresh_token`，持久化至 `AuthSessionStore`；
  5. 若本机已有 Spotify Desktop `dbrts`（例如 Linux Chrome 登录或手动粘贴 `sp_dc` 场景），也会自动静默导入兜底。

### 3. 播放模式切换与封号风险确认（默认 WebView）
- 文件：`lib/models/app_preferences.dart`、`lib/ui/screens/settings/sections/playback_section.dart`、`lib/services/protocol/playplay_track_audio_source.dart`、`lib/bootstrap/app_bootstrap.dart`
- **默认使用 WebView (EME) 播放**（`AppPreferences.useDesktopPlayPlayApi = false`），确保开箱即用且不主动触发非官方协议调用。
- 在 **设置 → 播放** 中提供「使用 Desktop API (PlayPlay v5) 播放」开关：
  - 关闭时立即切回默认 WebView (EME)；
  - 开启时弹出风险提示弹窗，**必须手动勾选「我已知晓并自愿承担封号风险」复选框后**「确认切换」按钮才会解锁。本机已有 Desktop 授权（或能读到本机 Spotify Desktop 的登录）时，确认后从下一次载入的歌曲开始生效；没有时要重新登录一次 Flutify 才会生效。

### 4. 原生 Ogg Vorbis 播放源 (`PlayPlayTrackAudioSource`)
- 文件：`lib/services/protocol/playplay_track_audio_source.dart`、`lib/services/playplay/playplay_native_ffi.dart`、`lib/bootstrap/app_bootstrap.dart`、`lib/app/flutify_app.dart`
- 启用 Desktop API 模式后走 PlayPlay v5 管线：`extended-metadata` → `POST /playplay/v1/key/{file_id}` → `PlayPlayNativeFfi.extractAudioKey` → `storage-resolve/v2` → `PlayPlayNativeFfi.decryptRange` → 剥离 `0xA7` 头部缓存标准 `.ogg`，直接返回 `LoadedAudio(file: oggFile, emeContent: null)`，由 `just_audio` / `media_kit` (libmpv) 原生低延迟播放。
- 未开启开关、播客/剧集或尚未完成 Desktop 授权时自动无缝回退到原有 `EmeTrackAudioSource`。

## 构建
1. Rust 核心已在本机验证通过：`cd rust/flutify_core && cargo build --release`
2. 安装 Flutter SDK (`>= 3.12`) 后直接运行 `flutter build windows` / `flutter build macos` / `flutter build linux` / `flutter build apk`。
