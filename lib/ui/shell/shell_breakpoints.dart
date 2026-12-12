import 'package:flutter/widgets.dart';

/// 主框架的响应式分档（按窗口逻辑宽度）。
///
/// | 宽度          | 布局                                           |
/// | ------------- | ---------------------------------------------- |
/// | < 800         | 移动端：底部导航 + 悬浮迷你播放器              |
/// | 800 – 1100    | 桌面：音乐库收起为 72px 图标栏 + 内容           |
/// | 1100 – 1280   | 桌面：音乐库 + 内容；右栏按需打开（浮于内容上） |
/// | ≥ 1280        | 桌面：完整三栏                                 |
class ShellBreakpoints {
  ShellBreakpoints._();

  static const double desktop = 800;
  static const double sidebarExpandable = 1100;
  static const double threeColumn = 1280;

  /// 音乐库栏宽度范围与收起宽度。
  static const double sidebarCollapsed = 72;
  static const double sidebarMin = 280;
  static const double sidebarMax = 420;
  static const double sidebarDefault = 320;

  /// 右侧「正在播放」栏宽度。
  static const double nowPlayingWidth = 340;

  /// 面板之间、面板与窗口边缘的间距。
  static const double gutter = 8;

  static bool isDesktop(double width) => width >= desktop;
}

/// 标记子树位于桌面三栏框架的内容区里（只在桌面布局下由 MainShell 包在各 Tab 外面）。
///
/// 页面要按「自己实际放在哪」选排版，而不是只看窗口宽度：平板竖屏时设置页推到根 Navigator
/// 整屏盖住底部导航，转成横屏后窗口变宽，但它仍是整屏页面，没有顶栏可后退，
/// 必须继续用带返回键的手机排版。各 Tab 的页面跟着主框架在两种布局间搬家时，
/// 这个标记随之出现或消失，依赖它的页面会自动重建。
class DesktopContentScope extends InheritedWidget {
  const DesktopContentScope({super.key, required super.child});

  /// [context] 是否在桌面内容区里（根 Navigator 上的整屏页面、手机布局下都为 false）。
  static bool of(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<DesktopContentScope>() != null;

  @override
  bool updateShouldNotify(DesktopContentScope oldWidget) => false;
}
