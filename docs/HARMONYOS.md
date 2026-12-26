# HarmonyOS (OHOS) 支持说明

Flutify 已添加 HarmonyOS NEXT / OpenHarmony（API 12+）工程与原生平台通道支持。

## 当前支持范围

| 能力 | 状态 | 实现方式 |
|---|---|---|
| Flutter UI、自适应手机/平板布局与屏幕方向策略 | ✅ 支持 | `FlutifyPlatform.isOhos` / `isMobile`、`OrientationPolicy`、`SystemUiSetup` |
| Rust 核心 (`flutify_core`) | ✅ 支持 | `aarch64-unknown-linux-ohos` / `x86_64-unknown-linux-ohos`，打包至 `ohos/entry/libs/<abi>/librust_lib_flutify.so` |
| Spotify API / 搜索 / 歌单 / 歌词 / 备份 / Connect | ✅ 支持 | 与移动端共享 Dart + Rust 核心（`spotify_session.rs` 已针对 `target_env = "ohos"` 适配 UA 与 Connect 身份） |
| 系统媒体控制（播控中心、锁屏卡片、耳机按键）与后台播放保活 | ✅ 支持 | `OhosMediaControlsPlugin.ets`（`@kit.AVSessionKit` + `@kit.BackgroundTasksKit`） |
| 歌词页屏幕常亮 | ✅ 支持 | `ScreenAwakePlugin.ets`（`window.setWindowKeepScreenOn`） |
| 读屏（无障碍）状态检测 | ✅ 支持 | `ScreenReaderPlugin.ets`（`@kit.AccessibilityKit`） |
| `spotify:` / `https://open.spotify.com` 深链接 | ✅ 支持 | `module.json5` `skills` + `SpotifyLinkPlugin.ets` |
| 系统 HTTP 代理读取 | ✅ 支持 | `SystemProxyPlugin.ets`（`@kit.NetworkKit` `getDefaultHttpProxy`） |
| 设备名称读取（Spotify Connect 默认名） | ✅ 支持 | `DeviceInfoPlugin.ets`（`@kit.BasicServicesKit` `deviceInfo`） |
| 启动异常页重启应用 | ✅ 支持 | `AppRestartPlugin.ets`（`applicationContext.restartApp`） |
| 折叠屏外屏适配（Pocket / Pura X / Mate X） | ✅ 支持 | `OhosDisplayPlugin.ets`（`foldStatusChange` / `foldDisplayModeChange`）+ `OhosDisplayService` + `OhosCoverScreen` 紧凑外屏播放器（支持一键展开完整界面，展开内屏自动恢复） |
| 外接显示器与折叠副屏枚举（超级歌词） | ⚠️ 部分支持 | `SuperScreenPlugin.ets` 支持主屏、折叠外屏（`rear: true`）与外接屏枚举及折叠/热插拔通知；独立副屏镜像引擎待接入 |
| 非加密音频播放（本地 / 播客 / 试听） | ✅ 支持 | `RoutedAudioEngine` → `just_audio`（需使用鸿蒙适配版插件） |
| **Desktop API (PlayPlay v5) 原生加密曲目解密播放** | ✅ 支持（可选开关） | 纯 Rust `playplay_core` 静态编入 `librust_lib_flutify.so`，在「设置 → 播放」中勾选封号风险确认后开启，绕过 Widevine 直接解密 Ogg 原生播放；默认仍为 WebView (EME) 模式（鸿蒙端 EME 由 `UnsupportedDrmAudioEngine` 兜底提示） |

## 不支持鸿蒙的组件与自动降级说明

以下依赖或原生组件目前没有官方 HarmonyOS 实现，已在代码中做平台隔离与安全降级，避免运行时崩溃：

- **`flutter_inappwebview`**：鸿蒙端 `FlutifyPlatform.supportsInAppWebView` 为 `false`。登录自动降级至 `ManualLoginScreen`（手动填入 `sp_dc`），分享页跳过内嵌预览仅保留链接/iframe 复制，地区检测直接走 HTTP 客户端，退出登录跳过 WebView Cookie 清理。
- **`just_audio_media_kit` / `media_kit`**：仅在 Windows / Linux 初始化，鸿蒙端不会加载 `libmpv`。
- **`MotionVideo`（艺人页动态头图）与 `AppleMusicBackground`（原生流体背景纹理）**：鸿蒙端通过 `supportsMotionVideo` / `supportsNativeAppleMusicBackground` 自动降级为静态封面/调色板背景，不触发缺失通道报错。
- **`audio_service` / `window_manager` / `hotkey_manager` / `tray_manager` / `file_selector`**：在鸿蒙端均不调用；系统媒体控制由原生 `OhosMediaControlsPlugin.ets`（AVSession）接管。

## 构建步骤

### 1. 环境准备
1. 安装 [DevEco Studio](https://developer.huawei.com/consumer/cn/deveco-studio/) 与 HarmonyOS SDK（API 12 / 5.0.0+）。
2. 安装 OpenHarmony 适配版 Flutter SDK（[`openharmony-tpc/flutter_flutter`](https://gitee.com/openharmony-sig/flutter_flutter)）。
3. 配置环境变量 `OHOS_NDK_HOME` 指向 HarmonyOS SDK 下的 `native` 目录（内含 `llvm/bin` 与 `sysroot`）。

### 2. 编译 Rust 核心 (`librust_lib_flutify.so`)

Linux / macOS：
```bash
export OHOS_NDK_HOME=/path/to/openharmony/native
./tool/build_rust_ohos.sh arm64-v8a
```

Windows PowerShell：
```powershell
$env:OHOS_NDK_HOME = "C:\path\to\openharmony\native"
.\tool\build_rust_ohos.ps1 -Abi arm64-v8a
```

脚本会自动编译 `rust/flutify_core` 并将产物复制到 `ohos/entry/libs/arm64-v8a/librust_lib_flutify.so`。

### 3. 适配第三方 Flutter 插件
在鸿蒙 SDK 环境下构建前，部分依赖原生能力的 pub 插件（如 `shared_preferences`、`path_provider`、`connectivity_plus`、`url_launcher`、`just_audio`、`flutter_inappwebview`）需通过 `pubspec_overrides.yaml` 指向 `openharmony-tpc/flutter_packages` 对应的 OHOS 适配版本。

### 4. 构建 HAP 包
```bash
flutter pub get
flutter build hap --release
```
签名配置请在 DevEco Studio 中打开 `ohos/` 工程完成，或在 `ohos/build-profile.json5` 中配置 `signingConfigs`。

### 5. 在 HarmonyOS PC (`2in1`) 上安装运行
`ohos/entry/src/main/module.json5` 已声明 `"deviceTypes": ["phone", "tablet", "2in1"]`，可直接安装到鸿蒙电脑（MateBook Fold / MateBook Pro 等 HarmonyOS NEXT PC）：

1. **开启开发者模式与 USB / 无线调试**
   - 在鸿蒙 PC 上打开「设置 → 系统 → 开发者选项」（若未显示，在「关于本机」连续点击版本号 7 次开启）。
   - 打开「USB 调试」或「无线调试」。
2. **配置真机调试签名（必须，鸿蒙系统不允许安装未签名 HAP）**
   - 在 DevEco Studio 中打开 `ohos/` 目录；
   - 连接鸿蒙 PC（USB 数据线，或在鸿蒙 PC 本机/局域网执行 `hdc tconn <PC_IP>:<调试端口>`）；
   - 打开 `File → Project Structure → Project → Signing Configs`，勾选 **Automatically generate signature**，登录华为开发者账号自动生成与该鸿蒙 PC UDID 绑定的调试证书与 Profile（免费，无需企业账号）。
3. **安装 HAP（两种方式任选）**
   - **方式 A（最简单，DevEco Studio 一键运行）**：在顶部设备栏选择你的鸿蒙 PC，直接点击 **Run (`entry`)** 即可自动签名并安装启动。
   - **方式 B（命令行 `hdc` 安装已签名 HAP）**：
     ```bash
     # 查看设备已连接
     hdc list targets
     # 安装签名后的 entry-default-signed.hap
     hdc install -r ohos/entry/build/default/outputs/default/entry-default-signed.hap
     ```
   - 如需卸载重装：`hdc uninstall com.flutify.music.flutify_app`。

> **提示**：鸿蒙 PC 无法像 Windows 那样双击未签名安装包直接安装；如果要在多台设备分发，可在 AppGallery Connect 申请「内部测试」分发链接，或使用企业签名/上架应用市场。
