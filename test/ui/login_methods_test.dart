import 'package:flutify_app/l10n/app_localizations.dart';
import 'package:flutify_app/providers/auth_provider.dart';
import 'package:flutify_app/services/auth/desktop_session_service.dart';
import 'package:flutify_app/services/storage/auth_session_store.dart';
import 'package:flutify_app/services/storage/key_value_store.dart';
import 'package:flutify_app/services/storage/update_state_store.dart';
import 'package:flutify_app/ui/screens/auth/desktop_login_screen.dart';
import 'package:flutify_app/ui/screens/auth/widgets/login_intro_view.dart';
import 'package:flutify_app/ui/widgets/next_stage_notice.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:provider/provider.dart';

class _Auth extends Fake with ChangeNotifier implements AuthProvider {
  @override
  AuthFailure? get failure => null;
}

Widget _app(Widget home, {Locale locale = const Locale('zh')}) => MaterialApp(
  locale: locale,
  localizationsDelegates: AppLocalizations.localizationsDelegates,
  supportedLocales: AppLocalizations.supportedLocales,
  builder: (context, child) => MediaQuery(
    data: MediaQuery.of(context).copyWith(disableAnimations: true),
    child: child!,
  ),
  home: home,
);

void main() {
  Future<void> pumpIntro(
    WidgetTester tester, {
    required VoidCallback onWeb,
    VoidCallback? onBrowser,
    VoidCallback? onQr,
    bool? preferDesktop,
    Locale locale = const Locale('zh'),
    Size size = const Size(360, 740),
  }) async {
    tester.view.physicalSize = size;
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final auth = _Auth();
    addTearDown(auth.dispose);
    await tester.pumpWidget(
      ChangeNotifierProvider<AuthProvider>.value(
        value: auth,
        child: _app(
          Scaffold(
            body: SingleChildScrollView(
              padding: const EdgeInsets.symmetric(horizontal: 28),
              child: LoginIntroView(
                onWebSignIn: onWeb,
                onDesktopBrowser: onBrowser,
                onDesktopQr: onQr,
                preferDesktopOverride: preferDesktop,
              ),
            ),
          ),
          locale: locale,
        ),
      ),
    );
    await tester.pump();
  }

  testWidgets('登录页分成 Web 和 Desktop 两种，各走各的', (tester) async {
    final taps = <String>[];
    await pumpIntro(
      tester,
      onWeb: () => taps.add('web'),
      onBrowser: () => taps.add('browser'),
      onQr: () => taps.add('qr'),
    );
    expect(find.text('Web API'), findsOneWidget);
    expect(find.text('Desktop API'), findsOneWidget);
    // Desktop sign-in explains that PlayPlay native playback is supported
    expect(find.textContaining('PlayPlay'), findsOneWidget);
    for (final label in ['登录', '浏览器登录', '扫码登录']) {
      await tester.ensureVisible(find.text(label));
      await tester.tap(find.text(label));
    }
    expect(taps, ['web', 'browser', 'qr']);
  });

  testWidgets('无 Widevine / WebView 解密时优先置顶 Desktop API', (tester) async {
    await pumpIntro(
      tester,
      onWeb: () {},
      onBrowser: () {},
      onQr: () {},
      preferDesktop: true,
    );
    final desktopY = tester.getTopLeft(find.text('Desktop API')).dy;
    final webY = tester.getTopLeft(find.text('Web API')).dy;
    expect(desktopY, lessThan(webY));
    expect(find.textContaining('无 Widevine'), findsOneWidget);
  });

  testWidgets('没有 Desktop 登录服务时只剩 Web', (tester) async {
    await pumpIntro(tester, onWeb: () {});
    expect(find.text('Desktop API'), findsNothing);
  });

  for (final locale in AppLocalizations.supportedLocales) {
    testWidgets('窄屏放得下：$locale', (tester) async {
      await pumpIntro(
        tester,
        onWeb: () {},
        onBrowser: () {},
        onQr: () {},
        locale: locale,
        size: const Size(320, 640),
      );
      expect(tester.takeException(), isNull);
    });
  }

  group('浏览器登录页', () {
    late DesktopSessionService session;

    setUp(() {
      session = DesktopSessionService(
        AuthSessionStore(MemoryKeyValueStore()),
        client: MockClient((_) async => http.Response('', 500)),
        generateKey: () => 'pem',
        sign: (_, _, _, {nonce}) => 'proof',
      );
    });

    testWidgets('打不开浏览器时说明并能重试', (tester) async {
      var opened = 0;
      await tester.runAsync(() async {
        await tester.pumpWidget(
          _app(
            DesktopLoginScreen(
              session: session,
              openPage: (page) async {
                expect(page.host, 'accounts.spotify.com');
                opened++;
                return false;
              },
            ),
          ),
        );
        await Future<void>.delayed(const Duration(milliseconds: 300));
      });
      await tester.pump();
      expect(opened, 1);
      expect(find.text('重试'), findsOneWidget);
      await tester.runAsync(() async {
        await tester.tap(find.text('重试'));
        await Future<void>.delayed(const Duration(milliseconds: 300));
      });
      expect(opened, 2);
      await tester.pumpWidget(const SizedBox());
    });

    testWidgets('关掉页面就取消登录', (tester) async {
      await tester.runAsync(() async {
        await tester.pumpWidget(
          _app(
            DesktopLoginScreen(session: session, openPage: (_) async => true),
          ),
        );
        await Future<void>.delayed(const Duration(milliseconds: 300));
      });
      await tester.pump();
      expect(find.text('在浏览器里完成登录'), findsOneWidget);
      expect(session.signingIn, isTrue);
      await tester.pumpWidget(const SizedBox());
      expect(session.signingIn, isFalse);
    });
  });

  testWidgets('自测版预告只弹一次', (tester) async {
    final store = UpdateStateStore(MemoryKeyValueStore());
    Widget app(Key key) => Provider<UpdateStateStore>.value(
      key: key,
      value: store,
      child: _app(
        const Scaffold(
          body: NextStageNoticeBinding(enabled: true, child: SizedBox()),
        ),
      ),
    );
    await tester.pumpWidget(app(const ValueKey(1)));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 500));
    expect(find.text('Flutify 即将进入下一阶段，敬请期待……'), findsOneWidget);

    await tester.pumpWidget(app(const ValueKey(2)));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 500));
    expect(find.text('Flutify 即将进入下一阶段，敬请期待……'), findsNothing);
  });
}
