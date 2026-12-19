import 'package:flutify_app/l10n/app_locale.dart';
import 'package:flutify_app/services/auth/login_region_check.dart';
import 'package:flutify_app/services/auth/web_token_service.dart';
import 'package:flutify_app/services/storage_service.dart';
import 'package:flutify_app/ui/screens/auth/web_login_screen.dart';
import 'package:flutify_app/ui/shell/desktop/desktop_window.dart';
import 'package:flutify_app/ui/shell/desktop/window_caption_buttons.dart';
import 'package:flutify_app/ui/shell/desktop/window_frame.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

Future<LoginRegion> _mainlandChina() async => const LoginRegion('CN');

/// Pumps the web sign-in page inside the desktop window frame. The region
/// probe answers mainland China, so no WebView is created while the app bar
/// still shows the manual sign-in entry.
Future<void> _pumpLogin(
  WidgetTester tester, {
  required Size size,
  required bool mac,
}) async {
  tester.view.physicalSize = size;
  tester.view.devicePixelRatio = 1.0;
  addTearDown(tester.view.reset);
  DesktopWindow.debugEnabledOverride = true;
  DesktopWindow.debugMacNativeWindowOverride = mac;
  addTearDown(() {
    DesktopWindow.debugEnabledOverride = null;
    DesktopWindow.debugMacNativeWindowOverride = null;
  });
  const channel = MethodChannel('window_manager');
  final messenger =
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
  messenger.setMockMethodCallHandler(channel, (_) async => false);
  addTearDown(() => messenger.setMockMethodCallHandler(channel, null));

  SharedPreferences.setMockInitialValues({});
  final storage = await StorageService.init();
  await tester.pumpWidget(
    Provider<WebTokenService>.value(
      value: WebTokenService(storage.auth),
      child: MaterialApp(
        locale: const Locale('zh'),
        supportedLocales: AppLocale.supportedLocales,
        localizationsDelegates: AppLocale.delegates,
        builder: (context, child) => WindowFrame(child: child!),
        home: const WebLoginScreen(regionProbe: _mainlandChina),
      ),
    ),
  );
  for (var i = 0; i < 6; i++) {
    await tester.pump();
  }
}

void main() {
  testWidgets('宽窗口：「手动登录」让开右上角的窗口按钮', (tester) async {
    await _pumpLogin(tester, size: const Size(1400, 900), mac: false);

    final buttons = tester.getRect(find.byType(WindowCaptionButtons));
    final manual = tester.getRect(find.widgetWithText(TextButton, '手动登录'));
    expect(buttons.right, 1400);
    expect(manual.overlaps(buttons), isFalse);
    expect(manual.right, lessThanOrEqualTo(buttons.left));
    // Everything else of the action stays as it was: same row as the title
    final title = tester.getRect(find.text('全曲播放：Web 登录'));
    expect(title.right, lessThan(manual.left));
    expect(manual.center.dy, moreOrLessEquals(title.center.dy, epsilon: 4));

    await tester.pumpWidget(const SizedBox.shrink());
    expect(tester.takeException(), isNull);
  });

  testWidgets('窄窗口：窗口按钮在标题条里，「手动登录」照常贴右', (tester) async {
    await _pumpLogin(tester, size: const Size(480, 800), mac: false);

    final buttons = tester.getRect(find.byType(WindowCaptionButtons));
    final manual = tester.getRect(find.widgetWithText(TextButton, '手动登录'));
    expect(buttons.bottom, WindowFrame.captionHeight);
    expect(manual.top, greaterThanOrEqualTo(buttons.bottom));
    expect(manual.right, greaterThan(480 - WindowCaptionButtons.width));

    await tester.pumpWidget(const SizedBox.shrink());
    expect(tester.takeException(), isNull);
  });

  testWidgets('macOS：窗口按钮在左上角，右边不留空', (tester) async {
    await _pumpLogin(tester, size: const Size(1400, 900), mac: true);

    expect(find.byType(WindowCaptionButtons), findsNothing);
    final manual = tester.getRect(find.widgetWithText(TextButton, '手动登录'));
    expect(manual.right, greaterThan(1400 - WindowCaptionButtons.width));

    await tester.pumpWidget(const SizedBox.shrink());
    expect(tester.takeException(), isNull);
  });
}
