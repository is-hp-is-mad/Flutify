# 超级歌词

整块屏幕只放歌词的模式。电脑上是系统全屏，手机上锁定横屏；iOS 没有这个功能。

## 使用

- 入口：播放页和歌词面板上的电视图标、设置里的「超级歌词」，电脑上还有 `Shift+F11`（可在快捷键设置里改）。
- 进入前有操作说明，勾选「下次不再显示」后不再弹出，设置里可以重新打开。
- 长按、单击右键、`Esc` 或连按两下返回键：退出。
- 双击或播放 / 暂停快捷键：暂停、继续。
- 左划下一首、右划上一首（触控板双指同样有效，一次滑动只切一首），方向与播放页封面的 `SwipeableArtwork` 一致；也可以用切歌快捷键。
- 单击：角落再次显示小字提示，旁边有「调节」按钮。

歌词带逐字时间时，正在唱的位置由粒子聚成字，唱过的恢复成普通文字。设置里的「逐字粒子」调浓度，拖到最左边是关闭；粒子有光点、雪花、星光、花瓣、气泡、火花六种。歌词页也有同样的效果，在设置的「歌词」里单独调。开启「减少动态效果」或省电模式后不显示。

打开「唱到才出现」后，还没唱到的词不显示，下一句也一起隐藏。没有逐字时间的歌词不受影响。

系统读屏开启时手势归读屏使用，提示会一直显示，并多一个退出按钮。

## 电脑上的其他屏幕

在设置或「调节」面板的「其他屏幕」里打开一块屏幕后，歌词只在那块屏幕上显示，Flutify 的窗口回到原来的样子，它所在的屏幕可以照常用。选好的屏幕会记住，之后再打开超级歌词会直接在那边显示；把开关关掉，或者那块屏幕没接上时，仍在窗口所在的屏幕全屏。

关掉的办法：

- 在那块屏幕上：`Esc`、单击右键、长按、`Alt+F4`（Windows、Linux）。
- 在 Flutify 窗口里：再点一次电视图标（显示时是亮的）、再按一次 `Shift+F11`、开始时提示条上的「关闭」，或设置里的开关。窗口里的 `Esc` 不影响歌词。

运行中接上屏幕时，会弹窗问要不要在那块屏幕上启动，设置里的「接上新屏幕时询问」可以关掉。启动时就接着的屏幕不问。显示器休眠再唤醒对系统来说也是断开再接上，这种情况不问（Windows、macOS 会告诉应用显示器休眠了）。正在放歌而窗口最小化或收进托盘时，会先把窗口显示出来，不抢键盘；没放歌时，弹窗等窗口下次打开再出现。

手机上不变：外接屏、背屏和手机自己的屏幕可以同时显示。

## 结构

| 部分 | 位置 |
|---|---|
| 设置 | `lib/models/super_screen_settings.dart` |
| 显示内容与消息 | `lib/services/super_screen/super_screen_state.dart` |
| 控制（媒体控制端、歌词与封面加载、屏幕开关） | `lib/services/super_screen/super_screen_controls.dart` |
| 原生通道 | `lib/services/super_screen/super_screen_channel.dart` |
| 界面 | `lib/ui/widgets/super_screen/`、`lib/ui/screens/player/super_screen_page.dart` |
| 逐字粒子（与歌词页共用） | `lib/ui/widgets/lyrics_particles/` |
| 其他屏幕上的界面 | `lib/ui/super_screen_mirror_app.dart` |

其他屏幕各有一个独立的 Flutter 引擎，用参数 `--super-screen-mirror` 启动同一个 `main`，只负责显示，没有插件，也不访问账号。Windows 上这个引擎放在单独的进程里：同一个进程里的引擎共用显卡驱动的状态，关掉一个时另一个还在画，可能让整个应用退出。
应用把每次变化作为一条消息同时用于自己的画面和其他屏幕，原生代码只转发消息。

| 平台 | 其他屏幕的显示方式 |
|---|---|
| Windows | 每块显示器一个进程，画一个无边框置顶窗口（`windows/runner/super_screen.cpp`、`super_screen_mirror.cpp`），用管道传消息，关闭时直接结束进程；Flutify 退出时系统会一起结束它们 |
| macOS | 每块显示器一个无边框 `NSWindow`（`macos/Runner/SuperScreenChannel.swift`） |
| Linux | 每块显示器一个 GTK 全屏窗口，关闭时只隐藏，下次继续用（`linux/runner/super_screen.cc`） |
| Android 外接屏 | `Presentation`（`superscreen/SuperScreenMirror.kt`） |
| 小米背屏 | 普通 Activity（`superscreen/RearScreenActivity.kt`） |

## 小米手机背屏

适用于 17 Pro、17 Pro Max、18 Pro、18 Pro Max。不需要 root 或 Shizuku。代码按公开资料编写，在安卓模拟器的第二块屏幕（976×596）上验证过显示、手势和 adb 打开，还没有在这些手机上实测。

澎湃 OS 不允许其他应用的悬浮窗和 `Presentation` 出现在背屏，但允许声明了
`<meta-data android:name="miui.rear.policy" android:value="1" />` 的 Activity 用 `setLaunchDisplayId` 启动到背屏；没有这条声明时启动会被取消。

- 要在锁屏前打开。锁屏后从后台启动会被系统拦下。
- 系统会在背屏休眠时切回自己的时钟。Flutify 在前台时每 3 秒检查一次，不见了就重新显示，两次启动至少间隔 5 秒。
- 画面左侧约三成被摄像头挡住，默认留空 31%，可以在设置里调。

### 用 adb 打开

先在 Flutify 里放歌，再执行（背屏的编号一般是 1）：

```
adb shell am start --display 1 -n com.flutify.music.flutify_app/.superscreen.RearScreenActivity
```

在背屏上长按即可退出，也可以执行：

```
adb shell am force-stop com.flutify.music.flutify_app
```

后一条会把 Flutify 整个关掉。两条命令都不改系统设置。背屏编号可以这样查：

```
adb shell dumpsys display | grep mDisplayId
```

### 资料来源

- [hyperos-neon-pick-tuner](https://github.com/AndreySkyFoxSidorov/hyperos-neon-pick-tuner)（MIT）：背屏的查找、启动和保持显示改写自这个项目，许可证见 `THIRD_PARTY_NOTICES.md`。
- [MiRearScreenSwitcher #26](https://github.com/AntiOblivionis/MiRearScreenSwitcher/issues/26)：系统拦截规则的分析。
- [dsh-rear-screen 开发指南](https://github.com/littleming1025/dsh-rear-screen/blob/main/docs/开发指南.md)：Activity 的建议配置。

folia-rear-lyrics、folia-android、HyperRear（AGPL-3.0）和 ZHITool（GPL-3.0）的代码没有使用：这两种许可证要求整个 Flutify 改用同样的许可证。
