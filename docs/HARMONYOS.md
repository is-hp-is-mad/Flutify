# HarmonyOS (OHOS) 支持说明

Flutify 已添加 HarmonyOS NEXT / OpenHarmony 工程与原生平台通道支持。最低系统看用哪个鸿蒙版 Flutter 编译：3.44 是 HarmonyOS 5.0.5（API 17），3.50 是 HarmonyOS 6.1.1（API 24）。

> **目前是测试支持**：`self-test` 通道的 Releases 已提供未签名 `arm64` 安装包（`Flutify-*-ohos-arm64-unsigned.hap`），需自行签名后安装，也可按本文步骤自行构建。
> 鸿蒙端 ArkWeb 不支持 Widevine，登录页会自动优先展示 **Desktop API（PlayPlay v5）** 独立登录，可直接播放加密全曲与 Spotify 托管播客。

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
| **Desktop API (PlayPlay v5) 独立登录与全曲/播客播放** | ✅ 支持（鸿蒙默认优先推荐） | 纯 Rust `playplay_core` 静态编入 `librust_lib_flutify.so`，登录页因检测到无 Widevine 自动优先展示 Desktop API；支持扫码 / OAuth 独立登录并直接流式解密播放 Ogg 曲目与 `EPISODE_V4` 播客（无需 WebView EME） |
| 桌面卡片：当前播放栏、专辑卡片、方形封面、待播清单 | ✅ 已接入，未在真机上试过 | `HomeCardsPlugin.ets` + `ets/cards/`（ArkTS 动态卡片，`FormExtensionAbility`），见[桌面卡片](#桌面卡片) |
| 鸿蒙独占功能：智感握姿、系统桌面歌词、播控中心歌词、立起来看歌词、换设备接着听 | ✅ 已接入，未在真机上试过 | `OhosFeaturesPlugin.ets` + `lib/services/ohos/`，各自的开关和系统版本见下节 |

## 鸿蒙独占功能

开关都在「设置 → 播放与歌词 → 鸿蒙独占」。每项功能在启动时检查这台设备有没有对应的接口，没有就不启用，也不显示开关，所以不会抬高最低系统。

| 功能 | 默认 | 最低系统 | 接口 | 说明 |
|---|---|---|---|---|
| 智感握姿 | 开 | API 20 | `motion.on('holdingHandChanged')` | 左手拿手机时，迷你播放条的按钮、播放页底部一行和歌词卡片上方的按钮移到左边；右手或双手时是平常的布局，放下手机保持上一次的位置。只在竖屏手机宽度下生效，设备没有握持检测时接口返回 801，按不支持处理 |
| 系统桌面歌词 | 关 | API 23 | `avSession.enableDesktopLyric` | 系统的悬浮歌词窗，不需要悬浮窗权限 |
| 播控中心歌词 | 开 | API 17 | `AVMetadata.lyric` | 把当前歌曲的歌词以 LRC 交给播控中心 |
| 立起来看歌词 | 关 | API 18 | `deviceStatus.on('steadyStandingDetect')` | 播放时把手机立在桌上打开超级歌词，拿起来关闭；只关闭由它打开的那一次 |
| 换设备接着听 | 开 | API 17 | `UIAbility.onContinue` | 应用接续：同一华为帐号的另一台设备从当前队列和位置接着放。带过去的只有歌曲信息和播放位置，不含登录凭据，另一台设备要自己登录过 |

- 新增权限只有 `ohos.permission.DETECT_GESTURE`（智感握姿），属于系统自动授予的普通权限，不弹窗。
- 没有接入的：闪控球（`ohos.permission.USE_FLOAT_BALL`）和悬浮窗要向华为申请受限权限；实况窗要向华为申请开通；碰一碰、隔空传送分享的 Share Kit 不在公开的 OpenHarmony SDK 里，CI 编译不了。
- 这些功能只经过编译和界面测试，没有在鸿蒙真机上运行过。

## 桌面卡片

长按桌面，在服务卡片里找到 Flutify；API 18 起也能在「设置 → 桌面卡片」里点「添加」，会打开系统的卡片页面。内容、配色和操作照 Android 小组件做，封面和歌名点一下打开应用。

| 卡片 | 尺寸（行×列，粗体是默认） | 内容 |
|---|---|---|
| 当前播放栏 | **1×2**、2×2、2×4 | 封面和播放、下一首；2×2 起有歌名，2×4 有三个按钮 |
| 专辑卡片 | 2×2、**2×4**、4×4 | 大封面、歌名、来自哪个歌单、三个按钮，背景是模糊的封面 |
| 方形封面 | **2×2**、4×4 | 封面铺满，下面是歌名和播放键；4×4 有三个按钮 |
| 待播清单 | 2×4、**4×4** | 当前歌曲和接下来最多 6 首，点一行直接播放 |

和 Android 不一样的地方：

- **尺寸**：系统只有上面这几种，没有 1×4 和 3×4。所以细长的播放栏只有两格宽，放不下歌名和上一首；待播清单默认高一格。
- **应用没在运行时按按钮**：系统的 `call` 事件会在后台启动 Flutify，等 Dart 就绪后再执行，不会打开界面。例外是卡片还显示「正在播放」时按暂停：应用其实已经被系统关掉，这时只把卡片改成暂停，不会反而放起歌来。
- **应用被系统关掉后**：没人告诉卡片已经停了，系统每半小时让卡片刷新一次，那时才改成暂停。应用自己正常退出时会马上改。
- **待播清单点一行没成功**（清单刚变过）：Android 会打开应用，鸿蒙不允许后台的应用自己打开界面，所以什么也不会发生。
- **没有封面时的颜色**：用固定的浅色或深色，不跟随壁纸取色。

实现上要注意的：

- 卡片在系统的渲染进程里，只能用声明了 `@form` 的组件和属性，也读不到应用的文件，封面靠 `formImages` 传过去（API 19 及以前每张不能超过 2 MB，这里压到 480 像素）。
- 应用和卡片进程各跑各的，共用 `files/cards` 里的状态文件。卡片进程不能加载音频、后台任务等模块，否则会直接退出，`test/architecture/ohos_arkts_test.dart` 会检查。
- 模糊背景由应用先做成 64 像素的小图，不在卡片里用 `.blur()`：那样圆角处会透出壁纸的颜色。
- `CardModel.ets` 不用任何系统接口，规则由 `node --test tool/test_ohos_cards.cjs` 测试。

四种卡片的样子在 OpenHarmony SDK 自带的预览器里看过（各尺寸，有无封面，浅色和深色）。添加、按钮、后台启动和刷新要真机才能验证，还没有试过。

## 不支持鸿蒙的组件与自动降级说明

以下依赖或原生组件目前没有官方 HarmonyOS 实现，已在代码中做平台隔离与安全降级，避免运行时崩溃：

- **网页播放器的 DRM（EME）**：网页组件能用，不代表能放加密歌曲。ArkWeb 只提供 WisePlay 和 ClearKey 两种 DRM，Spotify 网页播放器用的是 Widevine / PlayReady / FairPlay，拿不到授权，所以 `FlutifyPlatform.supportsEmbeddedDrm` 在鸿蒙上仍为 `false`，默认播放方式放加密歌曲时会给出明确提示。
- **`just_audio_media_kit` / `media_kit`**：仅在 Windows / Linux 初始化，鸿蒙端不会加载 `libmpv`。
- **`AppleMusicBackground`（原生流体背景纹理）**：鸿蒙端通过 `supportsNativeAppleMusicBackground` 自动降级为调色板背景，不触发缺失通道报错。
- **超级歌词单独显示到其他屏幕**：能列出外屏和外接屏，但每块屏需要一个独立的 Flutter 引擎窗口，还没做。
- **`audio_service` / `window_manager` / `hotkey_manager` / `tray_manager` / `file_selector`**：在鸿蒙端均不调用；系统媒体控制由原生 `OhosMediaControlsPlugin.ets`（AVSession）接管。

## 沉浸光感主题

鸿蒙上默认启用，没有开关。下面这些由系统自己的 ArkUI 组件绘制，带系统的沉浸光感材质（`uiMaterial.ImmersiveMaterial`）：

- 底部导航栏（`Tabs` 的悬浮样式，叠在 Flutter 页面上，位置和大小与原来的胶囊相同）
- 歌曲、排序、睡眠定时等菜单和设置里的下拉菜单
- 只有「取消 / 确定」的确认弹窗
- 不带按钮的提示

系统只给这几类组件上材质，普通容器设置了也不生效，所以迷你播放器、带输入框或列表的弹窗、底部面板、带按钮的提示和页面本身仍由 Flutter 绘制，外观跟随「设置 → 外观 → 材质」里选的 MD3E 或柔光玻璃。旧版里选过「鸿蒙沉浸光感」材质的，更新后按 MD3E 处理，其他设置不变。

材质需要 HarmonyOS 7.0（API 26），并且设备支持。启动时检查一次（`ImmersiveGlassPlugin.ets`），版本不够、设备不支持或开启省电模式时，这几样也改由 Flutter 按所选材质绘制，「材质」下面会写明原因。API 26 的代码单独放在 `ImmersiveLayer.ets`，只在检查通过后动态加载，不影响在更早的系统上运行。

弹窗、菜单、播放页或键盘出现时，系统底栏会让开，由 Flutter 画的同款底栏顶上；系统确认底栏已经显示后，Flutter 才藏起自己的，不会出现没有底栏的情况。

系统菜单或确认弹窗 1 秒内没有出现、系统提示报错时，自动换成 Flutter 画的；菜单出过一次问题后，本次运行都直接用 Flutter 的。

真机反馈（2026-12-31）：第一版的菜单弹不出来，原因是界面状态对象创建得太早，系统收不到「打开菜单」的变化，底栏也因此一直没有换成系统的。已修正，修正后还没有在真机上看过：材质是否会透出下面 Flutter 画的内容、系统底栏与菜单的实际观感都未验证。

## 构建步骤

### 0. 选一个鸿蒙版 Flutter

两个版本用同一份代码和同一套插件，`tool/ohos_prepare.cjs` 会按 `PATH` 里的 Flutter 版本自动写好最低系统版本。

| 鸿蒙版 Flutter | 来源 | 安装包能装的最低系统 | 适合 |
|---|---|---|---|
| **3.44.9+ohos-1.0.0**（Dart 3.12） | [CPF-Flutter](https://gitcode.com/CPF-Flutter/flutter_flutter) | HarmonyOS 5.0.5（API 17） | 在 Windows / macOS / Linux 上编译，想兼容更旧的手机和平板 |
| **3.50.0+ohos-1.4.3**（Dart 3.14） | [oh-flutter](https://atomgit.com/oh-flutter/flutter_flutter)，社区团队维护的另一个分支 | HarmonyOS 6.1.1（API 24） | **直接在鸿蒙电脑上编译**，见[第 6 节](#6-只用一台鸿蒙电脑完成编译签名和安装)；其他系统也能用 |

最低系统取自各版本引擎包（`flutter.har`）里写的 `minAPIVersion`，各插件没有自己的下限。所以**在鸿蒙电脑上编译出来的包，装不到 HarmonyOS 6.1.1 以下的设备上**，要兼容更旧的设备就换一台电脑用 3.44.9 编译。3.41 和更早的鸿蒙版用不了，本项目要求 Dart 3.12 及以上。

### 1. 环境准备（Windows / macOS / Linux）
1. 安装 [DevEco Studio](https://developer.huawei.com/consumer/cn/deveco-studio/) 26.0.0 或更新版本，自带 HarmonyOS SDK（编译要求 API 26）、`ohpm`、`hvigorw` 和 Node.js，把后三个加进 `PATH`。
2. 下载鸿蒙版 Flutter，把其中的 `bin` 目录加到 `PATH`，放在官方版 Flutter 前面：
   ```bash
   git clone --depth 1 -b 3.44.9+ohos-1.0.0 https://gitcode.com/CPF-Flutter/flutter_flutter.git
   ```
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
网页组件、音频播放、存储、网络状态、链接和文件选择等插件需要换成鸿蒙移植版，清单在 `ohos/pubspec_overrides.yaml`。另外 `material_ui`、`cupertino_ui`、`material_3_expressive` 三个界面包不认识鸿蒙 Flutter 新增的平台值，原样编译会报错，需要用改过的本地副本。下面的命令一次做完，各系统通用：

```bash
node tool/ohos_prepare.cjs
```

网页组件插件 `flutter_inappwebview_ohos` 也会按 `ohos/pubspec_overrides.yaml` 里的版本下载一份到本地再改：ArkWeb 的 `setCustomUserAgent` 只改浏览器标识字符串，不带 Chrome 应有的 Client Hints（`navigator.userAgentData` 和 `sec-ch-ua` 请求头），Spotify 登录页看到两边对不上就不发验证码。脚本把插件里每一处设置浏览器标识的地方换成 `ohos/plugin_patches/flutter_inappwebview_ohos/UserAgentClientHints.ets` 里的 `applyUserAgent`，两样一起设置。这个接口要 HarmonyOS API 24，更早的系统还是只改字符串。插件换版本后设置的处数变了，脚本会报错停下，核对后再改 `tool/ohos_prepare.cjs` 里的 `WEBVIEW_USER_AGENT_CALLS`。

它写出的文件都已被 git 忽略，只有 `ohos/build-profile.json5` 里的最低系统版本会按 Flutter 版本改动。构建其他平台前要换回来：`node tool/ohos_prepare.cjs --undo`，它会删掉这些文件，还原 `pubspec.lock` 和最低系统版本，签名配置不动。3.50 的 `flutter pub get` 还会改 `analysis_options.yaml`，提交代码前用 `git checkout -- analysis_options.yaml` 还原。换了 Flutter 版本后重新跑一次，再执行 `flutter clean`。

### 4. 构建 HAP 包
```bash
# 插件仓库里的示例视频走 Git LFS，匿名下载会失败，跳过它们
export GIT_LFS_SKIP_SMUDGE=1
flutter pub get
flutter build hap --release --target-platform ohos-arm64
```
签名配置请在 DevEco Studio 中打开 `ohos/` 工程完成，或在 `ohos/build-profile.json5` 中配置 `signingConfigs`。3.50 在没有签名配置时会先打开浏览器让你登录华为帐号，自动申请调试签名。只想看能不能编译，加 `--no-codesign`。

仓库里的 `HarmonyOS` 工作流（`.github/workflows/ohos.yml`）用公开可下载的 OpenHarmony SDK，把上面两个 Flutter 版本各跑一遍同样的步骤，只检查能不能编译和打包，产物没有签名，不能直接安装。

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

### 6. 只用一台鸿蒙电脑完成编译、签名和安装

> **还没有人在真的鸿蒙电脑上跑过这一节**。步骤按 oh-flutter 的 [HarmonyOS PC 开发指南](https://atomgit.com/oh-flutter/flutter_flutter/blob/3.50.0+ohos-1.4.3/docs/ohos-pc-development.md)和本仓库的脚本整理，每步都写了最可能失败的地方。第 1 步和第 3 步的命令在 arm64 的 musl 容器里用同一套鸿蒙版工具跑通过，第 2 步和第 4 步只在 Linux 上验证过对应的编译。

**准备系统**

1. 「设置 → 系统 → 开发者选项」里打开「开发者选项」和「无线调试」，「设置 → 隐私和安全 → 高级」里允许运行来自非应用市场的扩展程序。不开后一项，下载来的命令行程序都会报 `Permission denied`。
2. 准备 HarmonyOS 命令行工具（Command Line Tools）26.0.0 或更新版本，里面有 SDK、`hvigorw`、`ohpm` 和 Node.js，不需要 DevEco Studio。装了 DevEco Studio 或开发者工具的电脑可能已经自带一份，先看这个目录在不在：
   ```bash
   ls -d /data/service/hnp/hmos-clt.org/hmos-clt_*
   ```
   没有就从华为开发者网站下载，解压到自己的目录。
3. 安装 [Harmonybrew](https://harmonybrew.atomgit.com)，再装其余工具：
   ```bash
   brew install rust ohos-sdk openjdk@17 git bash
   ```

**配置环境变量**（写进 `~/.zshrc`，路径按实际位置改）

```bash
export CLT_HOME="$(ls -d /data/service/hnp/hmos-clt.org/hmos-clt_* | tail -1)"
export DEVECO_SDK_HOME="$CLT_HOME/sdk"
export HOS_SDK_HOME="$DEVECO_SDK_HOME"
export NODE_HOME="$CLT_HOME/node"
export JAVA_HOME="$(brew --prefix openjdk@17)"
export PATH="$HOME/flutter_flutter/bin:$CLT_HOME/hvigor/bin:$CLT_HOME/ohpm/bin:$NODE_HOME/bin:$JAVA_HOME/bin:$PATH"
export GIT_LFS_SKIP_SMUDGE=1
```

**编译并安装**

```bash
cd ~
git clone --depth 1 -b 3.50.0+ohos-1.4.3 https://atomgit.com/oh-flutter/flutter_flutter.git
# 新下载的 1.4.3 缺这个文件夹时，第一次运行会报 .ohos-host-artifacts.failed 并退出
mkdir -p flutter_flutter/bin/cache/artifacts/engine
flutter doctor -v                 # 第 1 步
git clone https://github.com/is-hp-is-mad/flutify.git && cd flutify
./tool/build_rust_ohos.sh         # 第 2 步
node tool/ohos_prepare.cjs        # 第 3 步
flutter pub get
flutter run --release -d ohos-local   # 第 4 步
```

| 步骤 | 正常的样子 | 最可能失败的地方 |
|---|---|---|
| 1. `flutter doctor -v` | 首次会下载鸿蒙版 Dart，还可能在本机重新编译一次 Flutter 命令，要等一两分钟；HarmonyOS 那一段没有红叉，其他平台的红叉不用管 | 找不到 SDK：检查 `DEVECO_SDK_HOME`。`Permission denied`：上面的扩展程序开关没开 |
| 2. 编译 Rust | 最后一行是 `Installed …/librust_lib_flutify.so` | `build-script-build` 报 `Permission denied`：链接器没有给生成的程序签名，确认装了 Harmonybrew 的 `ohos-sdk`，脚本会优先用它；`Interrupted system call`：重跑一次 |
| 3. 切换插件 | 最后一行写着 `Flutter 3.50.0…, HarmonyOS 6.1.1(24) and later` | 版本不是 3.50：`PATH` 里排在前面的是别的 Flutter。插件仓库下载中断：重跑 `flutter pub get`。`Failed to find "npm"`：命令行工具自带的 Node.js 里没有 npm，执行 `brew install node` |
| 4. 打包、签名、安装 | 第一次会打开浏览器登录华为帐号（要实名），随后自动装好并启动 | 签名失败：把包名和报错记下来，或用 DevEco Studio 打开 `ohos/` 签名。安装时报 `Unauthorized`：在弹窗里点允许，再运行 `hdc kill -r` 后重试 |

装好后窗口全黑的话，把 `ohos/entry/src/main/resources/base/profile/buildinfo.json5` 里 `enable_impeller` 的值改成 `"false"`，再执行一次第 4 步，会换用另一套画面渲染方式。

只要安装包、不要启动的话，第 4 步换成 `flutter build hap --release`，产物是 `build/ohos/hap/entry-default-signed.hap`。自动签名会把签名配置写进 `ohos/build-profile.json5`，这个文件被 git 跟踪，提交代码时别带上它。
