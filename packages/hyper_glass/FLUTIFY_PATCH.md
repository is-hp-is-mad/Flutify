# hyper_glass（Flutify 内置）

来源：`D:\miuiweather\flutter\hyper_showcase\packages\hyper_glass`（2026-11-01 初次同步，2026-11-08 对齐 2026-11-07 Debug 编译版）。旧来源 `flutter/hyper_glass` 已停止更新。上游规则看它旁边的 `PORTING.md`（第 4 节使用规则、第 7 节内存规则）。

同步方法：拷 `lib/` 与 `shaders/`（不拷 `shader_layout.g.dart` 以外的生成脚本），再按下面逐条重做。上游的 `test/errors_test.dart` 里「shadow before init」与这里的改动 6 冲突，不拷。

## 2026-11-08 对齐与完善点（Debug 编译版）

1. **`mi_blend_blur.frag` 渐变混色模糊升级**：
   - 接入原生 `uGradientBlur`（基于 ROM `019_3917.sksl`）与 `uOverlayMask`（17 段 `OverlayMaskConfig` 平滑 alpha 衰减曲线 `overlayMaskFactor`）。
   - 支持三路采样插值（sharp 0dp -> mid ~10dp -> full blur 40/60dp）。
   - `HyperBlendBlur` 与 `HyperPage` 现可直接通过 `gradientBlur: true` 与 `overlayMask: ...` 原生呈现顶栏渐变模糊，无需层层叠加裁剪遮罩。
2. **GPU 跨帧延期安全释放（`deferDispose`）**：
   - 在 `HyperGlassRenderer` 中实现 `deferDispose({image, shader})` 双代缓存，防止 `Picture.toImageSync` 等中间资源在光栅线程绘制完成前被过早释放导致黑屏、撕裂或崩溃。
   - 在 `view_shadow.dart`、`hyper_glass.dart`、`hyper_glass_renderer.dart` 全面接入。
3. **`HyperGlassScene` 调度防漏机制**：
   - 新增 `_dirty` 标记：在后台快照运行中若发生新调度，帧回调自动排队补发，解决动画中状态丢帧。

## 相对来源的改动

### `lib/src/hyper_glass.dart`

1. `HyperGlassScene.captureScale`：玻璃场景的截取分辨率，给没有细节的背景用（播放页 0.25，设置页预览 0.5）。Skia 只在滤镜可融合时生效，其他情况退回 1；Impeller 一律生效（见 5.9）。`fusedGlassShader` / `drawGlass` / `glassShader` 的 `backdropScale` 与之配套。
2. `HyperGlassScene.isIn(context)`：`LiquidGlass` 据此选择柔光玻璃或混色模糊。
3. 场景不拥有渲染器：用 `HyperGlassRenderer.shared()`，`dispose` 时不释放（SDF 缓存全进程共用，进出场景不重建）。shader 加载失败只打日志。
4. `HyperGlass` / `HyperBlendBlur` 的 Stack 用 `StackFit.passthrough`（上游是 `expand`）：`LiquidGlass` 包的是自适应内容，`expand` 会把它们撑满。
5. `_captureInPaint`：上游在 `scale < 1` 时跳过同步截取；有了 `captureScale` 后改成「只有全是混色表面才跳过」，玻璃表面在第一帧就画完整。首帧保活的 3 秒定时器可取消（否则 widget 测试报定时器未触发）。
5.1 `HyperGlassScene.paused`：为 true 时整屏截一次背景后停止重新截取（重建也不截），所有玻璃沿用这一张；恢复为 false 后照常截取。Android 播放页在切换歌词 / 队列、卡片收放时打开它：过渡里玻璃每帧都在移动、缩放，每次截图都要清掉并重算每种玻璃的折射纹理，是掉帧的主要来源（截图分辨率见 5.9，Impeller 下同样按 `captureScale` 降低）。上面盖着弹出层时改用 5.5。
5.4 `HyperGlassScene.minCaptureInterval`：`animate` 时两次截取之间的最短间隔，默认 0（每帧，与上游一致）。非 0 时不再用 ticker 每个 vsync 驱动一帧，改由定时器按间隔截取；`paused` 的整屏截取和第一次截取不等待。Android 播放页设为 42ms，与流动背景的出帧间隔一致：Impeller 下每次截取都要重算每种玻璃的整套离屏 pass，120Hz 屏幕上每秒 120 次，是播放页越用越烫、越卡的主要来源。
5.5 `animate` 从 true 变 false 时只停止截取，不补截、不重算，已经排队或在途的那次截取也作废。Android 播放页在上面盖着弹出层（⋯ 菜单等）时用它代替 `paused`：`paused` 会先截一张整屏、再重算每种玻璃的折射纹理，点「⋯」的头一帧就卡；弹出层下面的玻璃不动，当前这张截图本来就够。
5.6 `paused` 冻结后，`refractFor` 的折射纹理直接覆盖整张冻结截图。过渡中玻璃每帧都在移动，只覆盖当前位置加 80px 的裁剪很快就出界，出界就要重跑整条折射链，从歌词页返回这类过渡几乎每帧一次；冻结期间一张整屏纹理就够，恢复截取时随新截图清掉。
5.7 `_RenderGlass.paint`（Impeller）记下上次渲染时用到的全部输入（滤镜、折射纹理、位置、尺寸、圆角、不透明度、`GlassFx`、遮罩），都没变就直接再画上次的结果，不再排一次离屏渲染；Bloom 描边和按压光按尺寸、圆角、不透明度和按压参数同样复用。玻璃和按钮内容、点按水波纹、歌词等在同一图层里，旁边任何东西重绘都会让每块玻璃跟着重绘，原来每帧每块玻璃 2 次离屏渲染。`GlassFx`、`BloomStroke`、`PressLight` 为此加了值相等。`HyperGlassRenderer.debugPassCount` 记离屏渲染次数，给 `test/hyper_glass_repaint_cost_test.dart` 用。
5.8 `_RenderGlass.paint`（Impeller）：场景冻结（`paused` 且整屏截图已落地，即播放页切歌词 / 队列、卡片收放的过渡里）时，只是位置变了、尺寸差在 6% 以内的玻璃，50ms 内沿用上一张结果画到当前位置（尺寸差按拉伸画），Bloom 描边和按压光同理；滤镜、折射纹理、不透明度、`GlassFx` 或遮罩变了照常重画，过渡结束后的第一次截图落地也会按落点重画。冻结的背景是大模糊过的截图，几帧前的玻璃画在新位置看不出差别；原来每块移动中的玻璃每帧一次离屏渲染（播放页 120Hz 歌词页返回 80 帧 585 次 → 111 次）。
5.9 Impeller（Android）：截图按 `captureScale` 降分辨率，`refractFor` 的裁剪和折射链都在截图分辨率上跑（模糊半径同比缩小），玻璃仍按屏幕分辨率画，`drawGlass` 用 `backdropScale` 换算坐标；可融合的滤镜（默认玻璃，播放页按钮）改用 `drawFusedGlass`：每块玻璃一次离屏渲染直接读截图，不再跑折射链，与 Skia 画在画布上的是同一个 shader。原来 Impeller 每次截图都是全分辨率，再算 5 张以上全尺寸折射纹理：播放页一秒约 346 Mpx，现在约 4.5 Mpx；设置页预览每帧 11 Mpx → 0.8 Mpx。半分辨率折射链与全分辨率的平均差约 2/255，融合 shader 与折射链约 0.7/255（`test/hyper_glass_impeller_test.dart`）。`debugPassPixels` / `debugCaptureCount` 记写入像素和截图次数。
5.10 Impeller：`ViewShadow` 和 `paintBloom`（场景外的 `HyperBlendSurface` 用）记住上次离屏渲染的结果，尺寸、圆角、不透明度等没变就直接再画。浮动底栏里的内容每次变化都会让整块表面重绘，原来每次都要重新离屏渲染阴影和描边。`paintBloom` 的缓存见改动 12.1。
5.11 `HyperGlassScene.smoothBackground`：背景没有细节（大模糊的流动封面）时，只是位置变了、尺寸差在 6% 以内的玻璃，50ms 内沿用上一张结果画到当前位置，与 5.8 冻结时一样，但照常截图，新截图落地就按当前位置重画。Android 播放页打开它：点底部胶囊展开播放页时内容逐帧上移、淡入，原来后半段每帧 6 块玻璃各一次离屏渲染（120Hz 下 80 帧 360 次 → 约 90 次）。
5.12 截图只在背景真正显示在屏幕上时进行：`TickerMode` 关掉（被不透明页面盖住、Offstage）时取消 `minCaptureInterval` 的定时器、不再排截图，重新显示时补截；`TickerMode` 开着但背景图层不在屏幕上（`IndexedStack` 藏起来的 Tab、`SnapshotWidget` 定格的页面、路由过渡的快照）时也不截，只用不要帧的定时器每 100ms 看一眼，回到屏幕上再补截。原来设了间隔后截图由定时器驱动，`TickerMode` 停不住，设置页预览被盖住时仍每 42ms 截一次并要一帧。
5.13 Skia 路径的玻璃本体也经 `_pixelRect` 画到像素格上，与 Bloom 描边、按压光一致；原来本体按排版位置画，描边挪到像素格上，两者最多差半个物理像素。
5.2 上游如带有 `native_rom.dart`（小米原生 / 小米移植两种 Android PlatformView 渲染）不再移植：2026-11-27 起 Android 与其他平台一样只用 Flutter 管线。

### `lib/src/view_shadow.dart`

6. 去掉 `program != null` 的 assert：shader 未载入时不画阴影（测试环境、切换材质后的头几帧）。
7. `hollow`：阴影不画在子组件下方。`BackdropFilter` 子组件会把阴影模糊进自己，表面整体发灰。

### `lib/src/hyper_glass_renderer.dart`

8. `shared()` / `ready`：全进程一个渲染器（上游的 `ready` 每次新建）。
9. `_loadPrograms` 逐个加载并写耗时日志（`debugPrint`，Flutify 转存到日志文件）。
10. `_warmUp`（Skia）：滤镜可融合时不预热 LM 下采样 / 模糊 / 上采样，这条路径用不到。
11. `warmOnscreen` 不预热按压光：Flutify 没用它。
12. `canFuse(filter)`、`paintBloom(...)`：后者给场景外的 `HyperBlendSurface` 画 Bloom（Impeller 走离屏，与 `_paintOverlays` 同样的原因）。
12.1 `paintBloom` 的缓存（Impeller）：新画的描边先进最多 3 张的候选，再被要一次才进缓存，尺寸 / 不透明度动画只在候选里轮换；缓存按 12 张和约 600 万像素双重封顶，从最久没用的淘汰。`clearCaches()` 清空描边与 SDF 缓存，`shared()` 装上的观察者在系统内存吃紧和应用退到后台（`paused`）时调用。淘汰和清空都经 `deferDispose`。

### `lib/src/ui/arc_menu.dart`

13. 几何抽成 `ArcMotion.frame(anchor, menu, endRadius:)`：`HyperMenuRoute` 用 `BackdropFilter` 表面，不能直接用 `ArcMenu`，但要同一套几何。`ArcMenu` 也改用它，行为不变。
14. 菜单项外包透明 `Material`：修正悬停 / 水波纹画在远处祖先上导致的错位。

### `lib/src/ui/bottom_bar.dart`

- `HyperBottomBar.surface`：由宿主画胶囊表面（`HyperBlendSurface`），此时不再自己定位到父组件底部。Flutify 的底栏不在场景里。
- 胶囊可拖动：跟手移动，松手落到最近一项。上游的 PORTING 记着这项未做。

### shader

15. `mi_glass_v13_f16.frag` / `mi_lm_upsample_tint.frag`：本移植里恒定的开关改成编译期常量（HDR、遮罩贴图、图标光、旋转、色彩空间为 0，着色开关为 1），Skia 在交给 ANGLE 前就能删掉分支；uniform 仍声明，布局不变。`uHit` 上游用浮点、没有分支，不动。因此 `GlassFx.rotation` 和 `iconRect` 在这里不生效，要用时先恢复对应的 `#define`。
15.1 `mi_glass_v13_f16.frag` 末尾在 `_198_uUseMaskTex__f > 1.5` 时读一次 `uMaskTex`（Dart 恒传 0，不会进分支）。改动 15 之后 `uMaskTex` 只出现在死代码里，impellerc 把它删掉，而 Impeller 按剩下的采样器依次绑定，后面每个都早一位：折射纹理被当成 SDF、SDF 被当成折射纹理，Android 上玻璃大面积透明、左右两边各一条暗黄竖条（设置页预览、播放页按钮）。Skia 按声明顺序绑定，不受影响。同步上游时如果改了这几个采样器，重跑 `test/hyper_glass_impeller_test.dart`（`flutter test --enable-impeller`）。

## 不移植的部分

- `HyperOverlay`（整页外层场景）：菜单和弹窗走 `HyperBlendSurface` + `BackdropFilter`，不做整窗截取。
- `ArcMenu` 收起时内容模糊到 30dp：动画里 sigma 连续变化，Skia 每种强度都要现编译程序。`HyperMenuRoute` 不做；设置页预览用的是 `ArcMenu` 本身，保留。
- `lib/src/morph_menu.dart` 已删。上游查明按钮变形只对应 `TransformAnimation`，下拉菜单是 `ArcAnimation`。

`hyper_ui.dart` 的控件（`HyperBottomBar`、`HyperDialogButton`、`FloatSurface` 等）随包同步，Flutify 目前只用到 `Hy`、`ArcMotion`、`ArcMenu`、`menuRectFor`、`HyperTheme`。
