import 'package:flutter/widgets.dart';

/// Responsive breakpoints of the main shell (by window logical width).
///
/// | Width       | Layout                                                   |
/// | ----------- | -------------------------------------------------------- |
/// | < 800       | Mobile: bottom navigation + floating mini player         |
/// | 800 – 1100  | Desktop: library collapsed to a 72px icon rail + content |
/// | 1100 – 1280 | Desktop: library + content; right panel floats on demand |
/// | ≥ 1280      | Desktop: full three columns                              |
class ShellBreakpoints {
  ShellBreakpoints._();

  static const double desktop = 800;
  static const double sidebarExpandable = 1100;
  static const double threeColumn = 1280;

  /// Library sidebar width range and collapsed width.
  static const double sidebarCollapsed = 72;
  static const double sidebarMin = 280;
  static const double sidebarMax = 420;
  static const double sidebarDefault = 320;

  /// Width of the right "Now playing" panel.
  static const double nowPlayingWidth = 340;

  /// Gap between panels, and between panels and the window edge.
  static const double gutter = 8;

  static bool isDesktop(double width) => width >= desktop;
}

/// Marks a subtree as being inside the content area of the desktop three-column
/// shell (MainShell wraps each tab with it only in the desktop layout).
///
/// Pages should pick their layout by where they are actually placed, not just
/// the window width: in tablet portrait the settings page is pushed onto the
/// root Navigator and covers the bottom navigation. After rotating to landscape
/// the window gets wider, but it is still a full-screen page with no top bar to
/// go back from, so it must keep the phone layout with a back button. As each
/// tab's pages move between the two layouts with the shell, this marker appears
/// or disappears and pages depending on it rebuild automatically.
class DesktopContentScope extends InheritedWidget {
  const DesktopContentScope({super.key, required super.child});

  /// Whether [context] is inside the desktop content area (false for
  /// full-screen pages on the root Navigator and in the phone layout).
  static bool of(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<DesktopContentScope>() != null;

  @override
  bool updateShouldNotify(DesktopContentScope oldWidget) => false;
}
