import 'package:flutify_app/ui/navigation/app_routes.dart';
import 'package:flutify_app/ui/screens/main_shell.dart';
import 'package:flutify_app/ui/screens/settings/settings_screen.dart';
import 'package:flutify_app/ui/shell/shell_breakpoints.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

/// 按 App 的真实入口打开设置：手机布局压到根导航器，桌面布局压进当前标签页的内容导航器。
///
/// 设置页只在桌面内容区里使用桌面排版（见 DesktopContentScope），
/// 所以测试也得走同一条路，才能覆盖到桌面排版。
void pushSettings(WidgetTester tester) {
  final shell = tester.element(find.byType(MainShell));
  final desktop = ShellBreakpoints.isDesktop(MediaQuery.sizeOf(shell).width);
  final navigator = desktop
      ? AppRoutes.contentNavigator!()!
      : Navigator.of(shell, rootNavigator: true);
  navigator.push(
    MaterialPageRoute<void>(
      settings: const RouteSettings(name: SettingsScreen.routeName),
      builder: (_) => const SettingsScreen(),
    ),
  );
}
