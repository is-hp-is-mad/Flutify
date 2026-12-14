import 'package:flutify_app/ui/navigation/app_routes.dart';
import 'package:flutify_app/ui/screens/main_shell.dart';
import 'package:flutify_app/ui/screens/settings/settings_screen.dart';
import 'package:flutify_app/ui/shell/shell_breakpoints.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

/// Opens settings through the app's real entry point: the phone layout
/// pushes onto the root navigator, the desktop layout onto the current
/// tab's content navigator.
///
/// The settings page only uses the desktop layout inside the desktop content
/// area (see DesktopContentScope),
/// so tests must take the same path to cover the desktop layout.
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
