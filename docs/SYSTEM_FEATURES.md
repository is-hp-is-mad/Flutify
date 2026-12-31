# 系统集成

Flutify 在自己的窗口之外、用各系统自带的入口提供的功能。系统版本不够时，对应的功能和设置项不会出现，其他功能不受影响。

| 平台 | 功能 | 需要的系统 | 开关 |
|---|---|---|---|
| Linux | 桌面的媒体卡片、键盘媒体键、耳机按键（MPRIS） | 有会话 D-Bus，桌面支持 MPRIS（GNOME、KDE 等） | 设置 → 启动与快捷键 → 系统集成，默认开 |
| Windows | 任务栏图标的右键菜单（跳转列表）：播放控制、最近播放 | Windows 10 | 同上，默认开 |
| macOS | 程序坞图标的右键菜单：播放控制、最近播放 | macOS 12 | 同上，默认开 |
| macOS | 菜单栏播放器：封面、进度、播放控制 | macOS 12 | 同上，默认关 |
| Android | 长按图标的快捷方式：继续播放、搜索、已点赞的歌曲、最近播放 | Android 7.1，桌面要支持 | 同上，默认开 |
| Android | 快捷设置磁贴：正在播放的歌曲，点一下播放或暂停 | Android 7.0，从应用内添加需要 Android 13 | 加进快捷设置才有，移除就是关闭 |
| Android | 返回手势预览：滑动时先露出上一页 | Android 14 | 设置 → 启动与快捷键 → 系统集成，默认开 |
| Android | 实时歌词通知：正在唱的歌词显示在状态栏和锁屏 | Android 16 的 2025 年 9 月更新（16 QPR1）起，并在系统里允许实时通知 | 设置 → 播放 → 车机与状态栏歌词，默认关 |
| iOS | 长按图标的菜单：继续播放、搜索、已点赞的歌曲、最近播放 | iOS 15 | 设置 → 启动与快捷键 → 系统集成，默认开 |
| iOS | 快捷指令和 Siri：继续播放、播放或暂停、上一首、下一首、打开已点赞的歌曲、搜索 | iOS 16 | 在「快捷指令」App 里关闭 |
| iOS | 锁屏和灵动岛歌词：正在唱的歌词、歌名和进度（实时活动） | iOS 17，灵动岛要机型支持 | 设置 → 播放 → 锁屏歌词，默认关 |
| iOS | 主屏幕和锁屏小组件：正在播放的歌曲和播放控制 | iOS 17 | 添加了才有，移除就是关闭 |

| Android | 桌面小组件：当前播放栏、专辑卡片、方形封面、待播清单 | Android 7.0 | 添加了才有，移除就是关闭；设置 → 桌面小组件 能直接添加 |
| HarmonyOS | 桌面卡片：和 Android 小组件相同的四种 | HarmonyOS 5.0.5（API 17），从应用内添加要 API 18，长按调整大小要 API 20 | 添加了才有，移除就是关闭；设置 → 桌面卡片 能直接添加 |

最近播放只记当前帐号的歌单、专辑和艺人，退出登录或关掉开关时会清空。

## 说明

- **点选后怎么执行**：菜单、磁贴、小组件和快捷指令发出的都是 `flutify:<命令>`（见 `lib/models/app_command.dart`）或 `spotify:` 链接，和外部打开的链接走同一条通道 `flutify/protocol`，再由主界面按键盘快捷键的规则处理，所以也能控制正在播放的其他设备。
- **Windows**：`windows/runner/jump_list.cpp`。选播放控制不会把窗口带到前面。固定到任务栏的图标要是 Flutify 自己的，菜单才会出现在上面。
- **Linux**：`lib/services/media_controls/mpris_media_controls.dart`，纯 Dart 实现，总线名 `org.mpris.MediaPlayer2.flutify`。`playerctl -l` 能列出 `flutify` 就说明已经接上。
- **Android 实时歌词**：系统不接受媒体样式的通知作为实时通知，所以会比播放通知多出一条。状态栏里放不下整行，会按词切成小段，唱到哪段显示哪段。把通知划掉后，到下一首才会再出现。
- **Android 返回手势**：`lib/theme/back_gesture_transitions.dart`。被播放页盖住的页面和其他标签页不响应手势。
- **iOS 锁屏和灵动岛歌词**：`ios/Runner/LiveLyrics.swift`。实时活动只能在 App 打开时开始，所以同一个会一直用下去，换歌和暂停都不结束。正在后台放音频的 App 更新实时活动时，系统可能会拒绝，而且不告诉 App（有开发者在真机日志里见过 `Process is only playing background media so is forbidden to update activity`，[论坛记录](https://developer.apple.com/forums/thread/748569)）；改用推送更新需要自己的服务器和付费开发者帐户。所以每句歌词都带过期时间，过期后只显示歌名和进度条，进度条由系统自己走。系统自带的播放控制不受影响，照常出现在灵动岛和锁屏上。
- **iOS 小组件**：暂停、上一首和下一首在后台完成；继续播放要先打开 App，系统不允许它自己在后台开始放歌。歌曲信息靠 App Group 传给小组件，签名工具没有保留 App Group 时，小组件只有按钮，不显示歌曲。安装时的选择见 [iOS 说明](IOS.md)。

- **HarmonyOS 桌面卡片**：`ohos/entry/src/main/ets/cards/`，应用这边是 `HomeCardsPlugin.ets`，和 Android 小组件用同一条通道 `flutify/widget_bridge`。四种卡片的内容和操作照 Android 做，尺寸和行为的差别见 [鸿蒙说明](HARMONYOS.md#桌面卡片)。

## 没有做的

- **CarPlay**：需要 Apple 单独批准的权限，自己签名的安装包拿不到。
