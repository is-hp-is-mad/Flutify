# HarmonyOS (OHOS) 支持说明

Flutify 已添加 HarmonyOS NEXT / OpenHarmony 工程与原生平台通道支持。运行要求 HarmonyOS 5.0.5（API 17）及以上，这是鸿蒙版 Flutter 3.44 的最低版本。

> **目前是测试支持**：可能不可用，没有现成安装包，需要自行构建并自行签名。
> 下表的「✅ 支持」表示代码已经接好，并在 CI 里用公开的 OpenHarmony SDK 编译通过；**还没有在真机上跑过**，用之前请当作未验证。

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
| 应用内网页登录、添加备份帐号、登录前地区检测、分享预览 | ✅ 支持 | ArkWeb，经 `flutter_inappwebview` 的鸿蒙移植版；依赖由 `ohos/pubspec_overrides.yaml` 切换。打不开时登录页右上角仍可手动填 `sp_dc` |
| 系统音频输出选择 | ✅ 支持 | `AudioOutputPlugin.ets`（`avSession.AVCastPickerHelper`） |
| 艺人页与歌曲的动态头图 | ✅ 支持 | `MotionVideoPlugin.ets`（`AVPlayer` 解码到 Flutter 纹理，静音循环，不抢音频焦点）；放不了时保留静态图片 |
| 系统返回手势 | ✅ 支持 | `Index.ets` 把返回事件交给 Flutter 处理 |
| 启动异常页重启应用 | ✅ 支持 | `AppRestartPlugin.ets`（`applicationContext.restartApp`） |
| 折叠屏外屏适配（Pocket / Pura X / Mate X） | ✅ 支持 | `OhosDisplayPlugin.ets`（`foldStatusChange` / `foldDisplayModeChange`）+ `OhosDisplayService` + `OhosCoverScreen` 紧凑外屏播放器（支持一键展开完整界面，展开内屏自动恢复） |
| 外接显示器与折叠副屏枚举（超级歌词） | ⚠️ 部分支持 | `SuperScreenPlugin.ets` 支持主屏、折叠外屏（`rear: true`）与外接屏枚举及折叠/热插拔通知；独立副屏镜像引擎待接入 |
| 非加密音频播放（本地 / 播客 / 试听） | ✅ 支持 | `RoutedAudioEngine` → `just_audio`（需使用鸿蒙适配版插件） |
| **Desktop API (PlayPlay v5) 原生加密曲目解密播放** | ✅ 支持（可选开关） | 纯 Rust `playplay_core` 静态编入 `librust_lib_flutify.so`，在「设置 → 播放」中勾选封号风险确认后开启，绕过 Widevine 直接解密 Ogg 原生播放；默认仍为 WebView (EME) 模式（鸿蒙端 EME 由 `UnsupportedDrmAudioEngine` 兜底提示） |

## 不支持鸿蒙的组件与自动降级说明

以下依赖或原生组件目前没有官方 HarmonyOS 实现，已在代码中做平台隔离与安全降级，避免运行时崩溃：

- **网页播放器的 DRM（EME）**：网页组件能用，不代表能放加密歌曲。ArkWeb 只提供 WisePlay 和 ClearKey 两种 DRM，Spotify 网页播放器用的是 Widevine / PlayReady / FairPlay，拿不到授权，所以 `FlutifyPlatform.supportsEmbeddedDrm` 在鸿蒙上仍为 `false`，默认播放方式放加密歌曲时会给出明确提示。
- **`just_audio_media_kit` / `media_kit`**：仅在 Windows / Linux 初始化，鸿蒙端不会加载 `libmpv`。
- **`AppleMusicBackground`（原生流体背景纹理）**：鸿蒙端通过 `supportsNativeAppleMusicBackground` 自动降级为调色板背景，不触发缺失通道报错。
- **超级歌词单独显示到其他屏幕**：能列出外屏和外接屏，但每块屏需要一个独立的 Flutter 引擎窗口，还没做。
- **`audio_service` / `window_manager` / `hotkey_manager` / `tray_manager` / `file_selector`**：在鸿蒙端均不调用；系统媒体控制由原生 `OhosMediaControlsPlugin.ets`（AVSession）接管。

## 沉浸光感主题

「设置 → 外观 → 材质」里的「鸿蒙沉浸光感」只在鸿蒙上出现，默认不开。选中后，下面这些由系统自己的 ArkUI 组件绘制，带系统的沉浸光感材质（`uiMaterial.ImmersiveMaterial`）：

- 底部导航栏（`Tabs` 的悬浮样式，叠在 Flutter 页面上，位置和大小与原来的胶囊相同）
- 歌曲、排序、睡眠定时等菜单和设置里的下拉菜单
- 只有「取消 / 确定」的确认弹窗
- 不带按钮的提示

系统只给这几类组件上材质，普通容器设置了也不生效，所以迷你播放器、带输入框或列表的弹窗、底部面板、带按钮的提示和页面本身仍由 Flutter 绘制，外观与 MD3E 相同。

材质需要 HarmonyOS 7.0（API 26），并且设备支持。启动时检查一次（`ImmersiveGlassPlugin.ets`），版本不够、设备不支持或开启省电模式时，整个应用自动使用 MD3E 外观，设置里会写明原因。API 26 的代码单独放在 `ImmersiveLayer.ets`，只在检查通过后动态加载，不影响在更早的系统上运行。

弹窗、菜单、播放页或键盘出现时，系统底栏会让开，由 Flutter 画的同款底栏顶上；系统确认底栏已经显示后，Flutter 才藏起自己的，不会出现没有底栏的情况。

还没有在真机上看过：材质是否会透出下面 Flutter 画的内容、系统底栏与菜单的实际观感都未验证。

## 构建步骤

### 1. 环境准备
1. 安装 [DevEco Studio](https://developer.huawei.com/consumer/cn/deveco-studio/) 26.0.0 或更新版本，自带 HarmonyOS SDK（编译要求 API 26）、`ohpm` 和 `hvigorw`。
2. 安装鸿蒙版 Flutter **3.44.9+ohos-1.0.0**（Dart 3.12，本项目要求 Dart 3.12 及以上，3.41 和更早的鸿蒙版 Flutter 用不了）：
   ```bash
   git clone --depth 1 -b 3.44.9+ohos-1.0.0 https://gitcode.com/CPF-Flutter/flutter_flutter.git
   ```
   把其中的 `bin` 目录加到 `PATH`，放在官方版 Flutter 前面。
3. 配置环境变量 `DEVECO_SDK_HOME` 指向 DevEco Studio 的 `sdk` 目录，`OHOS_NDK_HOME` 指向其中的 `default/openharmony/native`（内含 `llvm/bin` 与 `sysroot`）。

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

### 3. 切换到鸿蒙版插件
网页组件、音频播放、存储、网络状态、链接和文件选择等插件需要换成鸿蒙移植版，清单在 `ohos/pubspec_overrides.yaml`。另外 `material_ui`、`cupertino_ui`、`material_3_expressive` 三个界面包不认识鸿蒙 Flutter 新增的平台值，原样编译会报错，需要用改过的本地副本。下面的命令一次做完（用鸿蒙版 Flutter 自带的 `dart`，各系统通用），写出的文件都已被 git 忽略：

```bash
dart tool/ohos_prepare.dart
```

构建其他平台前要换回来：`dart tool/ohos_prepare.dart --undo`，它会删掉这些文件并还原 `pubspec.lock`。

### 4. 构建 HAP 包
```bash
# 插件仓库里的示例视频走 Git LFS，匿名下载会失败，跳过它们
export GIT_LFS_SKIP_SMUDGE=1
flutter pub get
flutter build hap --release --target-platform ohos-arm64
```
签名配置请在 DevEco Studio 中打开 `ohos/` 工程完成，或在 `ohos/build-profile.json5` 中配置 `signingConfigs`。

仓库里的 `HarmonyOS` 工作流（`.github/workflows/ohos.yml`）用公开可下载的 OpenHarmony SDK 跑同样的步骤，只检查能不能编译和打包，产物没有签名，不能直接安装。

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
