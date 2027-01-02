import 'package:flutify_app/l10n/app_localizations.dart';
import 'package:flutify_app/providers/auth_provider.dart';
import 'package:flutify_app/ui/tv/pages/tv_login_page.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';

class _Auth extends ChangeNotifier implements AuthProvider {
  @override
  AuthFailure? get failure => null;

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

void main() {
  testWidgets('phone and Desktop sign-in are side by side', (tester) async {
    tester.view.physicalSize = const Size(1920, 1080);
    tester.view.devicePixelRatio = 2;
    addTearDown(tester.view.reset);
    final auth = _Auth();
    addTearDown(auth.dispose);
    final log = <String>[];
    await tester.pumpWidget(
      ChangeNotifierProvider<AuthProvider>.value(
        value: auth,
        child: MaterialApp(
          locale: const Locale('zh'),
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          home: TvLoginView(
            onPhone: () => log.add('phone'),
            onDesktopPair: () => log.add('pair'),
            onDesktopBrowser: () => log.add('browser'),
            onWeb: () => log.add('web'),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    final phone = tester.getTopLeft(find.text('用手机登录'));
    final desktop = tester.getTopLeft(find.text('Desktop API'));
    expect(desktop.dy, phone.dy);
    expect(desktop.dx, greaterThan(phone.dx));

    Future<void> press(LogicalKeyboardKey key) async {
      await tester.sendKeyEvent(key);
      await tester.pumpAndSettle();
    }

    await press(LogicalKeyboardKey.select);
    await press(LogicalKeyboardKey.arrowRight);
    await press(LogicalKeyboardKey.select);
    await press(LogicalKeyboardKey.arrowDown);
    await press(LogicalKeyboardKey.select);
    await press(LogicalKeyboardKey.arrowLeft);
    await press(LogicalKeyboardKey.select);
    expect(log, ['phone', 'pair', 'browser', 'web']);
  });
}
