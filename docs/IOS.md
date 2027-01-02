# iOS 说明

[Releases](https://github.com/is-hp-is-mad/Flutify/releases) 附带 `Flutify-<版本>-ios-unsigned.ipa`，支持 iOS / iPadOS 15 及以上，自测版、beta 和正式版都有。

> [!IMPORTANT]
> **这个 `.ipa` 没有签名，iPhone 不会直接安装它。** 要先用自己的 Apple 帐户签名。登录、连续播放、锁屏控制和手势还没有在真机上完整验证过。

## 安装

1. 下载 `.ipa`，不用解压。
2. 用会自动签名的工具安装，例如 [AltStore](https://altstore.io)、[SideStore](https://sidestore.io) 或 [Sideloadly](https://sideloadly.io)，按工具的说明登录自己的 Apple 帐户。
3. iOS 16 及以上要在「设置 → 隐私与安全性 → 开发者模式」里打开开发者模式，手机会重启一次。
4. 首次打开前，在「设置 → 通用 → VPN 与设备管理」里信任自己的开发者帐户。

安装包里带有一个应用扩展，小组件和灵动岛歌词都靠它（iOS 17 及以上可用）。AltStore 和 SideStore 安装时可能会问要不要保留应用扩展：

- **保留**：可以用小组件和灵动岛歌词，会多占一个 App ID。免费帐户 7 天内最多注册 10 个。
- **移除**：没有这两样，其他功能不受影响。提示 App ID 不够时选这个。

有些签名方式不会保留 App Group，这时小组件只有按钮，不显示正在播放的歌曲。

免费 Apple 帐户签的应用 7 天后会过期，要用同一个工具重新签一次；用同一个帐户覆盖安装，登录状态和设置会保留。付费开发者帐户签的应用有效期是一年。

应用内更新在 iOS 上不能直接安装，新版本要从发布页下载后重新签名安装。

## 自己构建

需要 Mac、Xcode 26 或更新版本（原生液态玻璃用到 iOS 26 SDK）、CocoaPods 和 Flutter 3.44.9。

```sh
flutter pub get
flutter build ios --release --no-codesign
```

产物是 `build/ios/iphoneos/Runner.app`。放进名为 `Payload` 的文件夹再压缩成 zip，改后缀为 `.ipa`，就和发布页的文件差不多；发布页的还多一步，把 App Group 写进临时签名，签名工具才知道小组件需要它，命令见 `build.yml` 的「Record the App Group」。要直接装到自己的手机，用 Xcode 打开 `ios/Runner.xcworkspace`，在 Signing & Capabilities 里选自己的团队，再运行。

`Podfile` 和 `Podfile.lock` 纳入版本控制，`Pods` 目录不提交。

## 和其他平台不同的地方

- **播放**：和 macOS 一样，由 WebKit 原生 HLS 与 FairPlay 播放。播放页由应用内的本机服务提供，只监听 `127.0.0.1`。应用在后台被挂起后，系统可能收走监听端口，所以每次播放和继续播放前会先检查，失效就在原端口重新监听。
- **被系统打断**：来电、别的应用放声音、拔掉耳机时，按钮会变成已暂停，点一下就接着放。只有回到主屏幕时被停下、又没有别的应用在放声音，才会自动接着放一次。诊断日志里带 `[ios-play]` 的几行写着原因。
- **登录**：网页登录页上方有「注册 Spotify」和「去设置密码」，都在单独的 Safari 页面里打开。授权页要自己点同意，不会自动点。
- **材质**：外观设置里多一个「原生液态玻璃」，iOS 26 及以上是系统液态玻璃，更早的版本是系统磨砂。用在浮在内容上面的部分：底栏、迷你播放器、弹窗、底部面板、菜单、提示、返回按钮和搜索框；卡片、列表和滑块不用。省电模式下不使用。
- **底栏**：上滑页面时音乐条和导航栏会收起，在「设置 → 外观 → 动效」里可以关闭。
- **系统集成**：图标长按菜单、小组件、快捷指令、锁屏和灵动岛歌词，见 [系统集成](SYSTEM_FEATURES.md)。
- **没有的功能**：超级歌词。

## CI

`build.yml` 的 `ios` 任务在 PR 和三个发布通道里都构建；提升 beta 或正式版时，如果用的旧提交还没有 iOS 工程，就跳过。打包后由 `tool/verify_ios_ipa.py` 检查包名、版本号、最低系统、后台播放声明、小组件扩展和 App Group，以及主程序、扩展和所有框架都是 iOS 真机用的 arm64。小组件的状态和取色由 `tool/test_ios_widgets.swift` 在 `macos` 任务里检查。

`CFBundleShortVersionString` 只能是数字，所以 `v0.19.540-selftest` 在系统里显示为 `0.19.540`，构建号是 Build 工作流的运行编号。
