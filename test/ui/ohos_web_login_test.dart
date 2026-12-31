import 'dart:io' show Platform;

import 'package:flutify_app/core/platform/flutify_platform.dart';
import 'package:flutify_app/l10n/app_locale.dart';
import 'package:flutify_app/services/auth/login_region_check.dart';
import 'package:flutify_app/services/auth/web_token_service.dart';
import 'package:flutify_app/services/eme/eme_player.dart';
import 'package:flutify_app/services/storage_service.dart';
import 'package:flutify_app/ui/screens/auth/backup_account_login_screen.dart';
import 'package:flutify_app/ui/screens/auth/manual_login_screen.dart';
import 'package:flutify_app/ui/screens/auth/web_login_screen.dart';
import 'package:flutter/material.dart';
import 'package:flutter_inappwebview/flutter_inappwebview.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

const _arkWebUserAgent =
    'Mozilla/5.0 (Phone; OpenHarmony 6.0) AppleWebKit/537.36 (KHTML, like '
    'Gecko) Chrome/132.0.6834.88 Safari/537.36 ArkWeb/6.0.0.47 Mobile';

/// Stand-in for the HarmonyOS plugin port: one cookie store shared by every
/// page, and a WebView that draws nothing.
class _FakeWebViewPlatform extends InAppWebViewPlatform {
  final List<String> log = [];
  final Map<String, String> cookies = {};
  bool broken = false;

  /// What the page answers when asked whether it shows anything.
  Object? pageShown = true;

  @override
  PlatformCookieManager createPlatformCookieManager(
    PlatformCookieManagerCreationParams params,
  ) => _FakeCookieManager(this, params);

  @override
  PlatformInAppWebViewController createPlatformInAppWebViewControllerStatic() =>
      _FakeController(this);

  @override
  PlatformInAppWebViewWidget createPlatformInAppWebViewWidget(
    PlatformInAppWebViewWidgetCreationParams params,
  ) {
    log.add('webview');
    return _FakeWebView(params);
  }
}

class _FakeCookieManager extends PlatformCookieManager {
  _FakeCookieManager(this.platform, super.params) : super.implementation();

  final _FakeWebViewPlatform platform;

  @override
  Future<bool> deleteAllCookies() async {
    if (platform.broken) throw StateError('no web engine');
    platform.log.add('clear');
    platform.cookies.clear();
    return true;
  }

  @override
  Future<Cookie?> getCookie({
    required WebUri url,
    required String name,
    PlatformInAppWebViewController? iosBelow11WebViewController,
    PlatformInAppWebViewController? webViewController,
  }) async {
    final value = platform.cookies[name];
    return value == null ? null : Cookie(name: name, value: value);
  }
}

class _FakeController extends PlatformInAppWebViewController {
  _FakeController(this.platform)
    : super.implementation(
        const PlatformInAppWebViewControllerCreationParams(id: null),
      );

  final _FakeWebViewPlatform platform;

  @override
  Future<String> getDefaultUserAgent() async {
    platform.log.add('engine');
    return _arkWebUserAgent;
  }
}

/// The page that a sign-in screen talks to.
class _FakePage extends Fake implements InAppWebViewController {
  _FakePage(this.platform);

  final _FakeWebViewPlatform platform;

  @override
  Future<dynamic> evaluateJavascript({
    required String source,
    ContentWorld? contentWorld,
  }) async => platform.pageShown;
}

class _FakeWebView extends PlatformInAppWebViewWidget {
  _FakeWebView(super.params) : super.implementation();

  @override
  Widget build(BuildContext context) => const SizedBox.expand();

  @override
  T controllerFromPlatform<T>(PlatformInAppWebViewController controller) =>
      throw UnimplementedError();

  @override
  void dispose() {}
}

/// Pumps until the login page has gone through its preparation steps. The
/// WebView environment future is shared by the whole app and completes outside
/// the fake clock (see `setUpAll`), so real async has to run in between.
Future<void> _settle(WidgetTester tester) async {
  for (var i = 0; i < 20; i++) {
    await tester.runAsync(() => Future<void>.delayed(Duration.zero));
    await tester.pump();
  }
}

void main() {
  // One for the whole file: the plugin keeps its first cookie manager.
  final platform = _FakeWebViewPlatform();

  // Created once per process: in a widget test's own zone it would never
  // complete for the tests after it.
  setUpAll(EmePlayer.ensureEnvironment);

  setUp(() {
    FlutifyPlatform.debugIsOhosOverride = true;
    platform
      ..broken = false
      ..pageShown = true
      ..log.clear()
      ..cookies.clear();
    InAppWebViewPlatform.instance = platform;
    LoginRegionCheck.resetForTest();
  });

  tearDown(() => FlutifyPlatform.debugIsOhosOverride = null);

  Future<void> pumpApp(WidgetTester tester, Widget home) async {
    SharedPreferences.setMockInitialValues({});
    final storage = await StorageService.init();
    await tester.pumpWidget(
      Provider<WebTokenService>.value(
        value: WebTokenService(storage.auth),
        child: MaterialApp(
          locale: const Locale('zh'),
          supportedLocales: AppLocale.supportedLocales,
          localizationsDelegates: AppLocale.delegates,
          home: home,
        ),
      ),
    );
  }

  testWidgets('macOS 登录沿用 WebKit 默认 UA，保留原生请求并提供密码设置入口', (tester) async {
    FlutifyPlatform.debugIsOhosOverride = false;
    await pumpApp(
      tester,
      WebLoginScreen(regionProbe: () async => const LoginRegion('US')),
    );
    await _settle(tester);

    final view = tester.widget<InAppWebView>(find.byType(InAppWebView));
    final params = view.platform.params;
    expect(params.initialSettings!.userAgent, isEmpty);
    expect(params.initialUserScripts, isEmpty);
    expect(params.onConsoleMessage, isNull);
    expect(params.initialUrlRequest!.url!.host, 'accounts.spotify.com');
    expect(find.text('去设置密码'), findsOneWidget);
    await tester.pumpWidget(const SizedBox());
  }, skip: !Platform.isMacOS);

  testWidgets('macOS 备份帐号登录也沿用 WebKit 默认 UA', (tester) async {
    FlutifyPlatform.debugIsOhosOverride = false;
    await pumpApp(
      tester,
      BackupAccountLoginScreen(
        regionProbe: () async => const LoginRegion('US'),
      ),
    );
    await _settle(tester);

    final view = tester.widget<InAppWebView>(find.byType(InAppWebView));
    expect(view.platform.params.initialSettings!.userAgent, isEmpty);
    await tester.pumpWidget(const SizedBox());
    await _settle(tester);
  }, skip: !Platform.isMacOS);

  testWidgets('鸿蒙登录打开应用内网页，不再直接要求手填 sp_dc', (tester) async {
    await pumpApp(
      tester,
      Builder(
        builder: (context) => TextButton(
          onPressed: () => WebLoginScreen.open(context),
          child: const Text('登录'),
        ),
      ),
    );
    await tester.tap(find.text('登录'));
    await _settle(tester);
    await tester.pump(const Duration(seconds: 1));

    expect(find.byType(WebLoginScreen), findsOneWidget);
    expect(find.byType(ManualLoginScreen), findsNothing);
    final view = tester.widget<InAppWebView>(find.byType(InAppWebView));
    final settings = view.platform.params.initialSettings!;
    expect(settings.userAgent, contains('Chrome/132.0.0.0'));
    expect(settings.userAgent, isNot(contains('OpenHarmony')));
    // Apple / Google sign-in reports back through a popup window
    expect(settings.supportMultipleWindows, isTrue);

    await tester.pumpWidget(const SizedBox());
  });

  group('登录页白屏（#202）', () {
    final notice = find.textContaining('登录页没有显示出来');

    PlatformInAppWebViewWidgetCreationParams page(WidgetTester tester) =>
        tester.widget<InAppWebView>(find.byType(InAppWebView)).platform.params;

    Future<InAppWebViewController> openPage(WidgetTester tester) async {
      await pumpApp(
        tester,
        WebLoginScreen(regionProbe: () async => const LoginRegion('US')),
      );
      await _settle(tester);
      final controller = _FakePage(platform);
      page(tester).onWebViewCreated!(controller);
      return controller;
    }

    testWidgets('一直空白就给出提示，重试换一个新网页；有内容后提示消失', (tester) async {
      platform.pageShown = false;
      await openPage(tester);
      final first = tester.widget(find.byType(InAppWebView)).key;
      expect(notice, findsNothing);

      await tester.pump(const Duration(seconds: 16));
      await _settle(tester);
      expect(notice, findsOneWidget);
      expect(find.text('手动登录'), findsOneWidget);

      await tester.tap(find.text('重试'));
      await tester.pump();
      expect(notice, findsNothing);
      expect(tester.widget(find.byType(InAppWebView)).key, isNot(first));

      // The new page is slow too, then shows up by itself
      page(tester).onWebViewCreated!(_FakePage(platform));
      await tester.pump(const Duration(seconds: 16));
      await _settle(tester);
      expect(notice, findsOneWidget);
      platform.pageShown = true;
      await tester.pump(const Duration(seconds: 6));
      await _settle(tester);
      expect(notice, findsNothing);
      await tester.pumpWidget(const SizedBox());
    });

    testWidgets('主页面加载失败马上提示，子资源失败和重定向取消不提示', (tester) async {
      final controller = await openPage(tester);
      void fail({
        required bool mainFrame,
        required WebResourceErrorType type,
      }) => page(tester).onReceivedError!(
        controller,
        WebResourceRequest(
          url: WebUri('https://accounts.spotify.com/login'),
          isForMainFrame: mainFrame,
        ),
        WebResourceError(type: type, description: 'synthetic'),
      );
      fail(mainFrame: false, type: WebResourceErrorType.TIMEOUT);
      fail(mainFrame: true, type: WebResourceErrorType.CANCELLED);
      await tester.pump();
      expect(notice, findsNothing);

      fail(mainFrame: true, type: WebResourceErrorType.TIMEOUT);
      await tester.pump();
      expect(notice, findsOneWidget);
      await tester.pumpWidget(const SizedBox());
    });

    testWidgets('网页进程被系统结束：第一次自动重开，再来一次才提示', (tester) async {
      final controller = await openPage(tester);
      final first = tester.widget(find.byType(InAppWebView)).key;
      page(tester).onWebContentProcessDidTerminate!(controller);
      await tester.pump();
      expect(notice, findsNothing);
      expect(tester.widget(find.byType(InAppWebView)).key, isNot(first));

      page(tester).onWebContentProcessDidTerminate!(controller);
      await tester.pump();
      expect(notice, findsOneWidget);
      await tester.pumpWidget(const SizedBox());
    });
  });

  testWidgets('鸿蒙网页组件用不了时，登录页还能改成手填', (tester) async {
    SharedPreferences.setMockInitialValues({
      'auth_cookie_cleanup_pending': true,
    });
    final storage = await StorageService.init();
    platform.broken = true;
    storage.auth.clearWebViewCookies = EmePlayer.clearSessionCookies;
    await tester.pumpWidget(
      Provider<WebTokenService>.value(
        value: WebTokenService(storage.auth),
        child: const MaterialApp(
          locale: Locale('zh'),
          supportedLocales: AppLocale.supportedLocales,
          localizationsDelegates: AppLocale.delegates,
          home: WebLoginScreen(),
        ),
      ),
    );
    await _settle(tester);

    expect(find.byType(InAppWebView), findsNothing);
    expect(find.text('手动登录'), findsOneWidget);

    await tester.pumpWidget(const SizedBox());
  });

  test('鸿蒙退出登录：先载入网页引擎再清 Cookie', () async {
    platform.cookies['sp_dc'] = 'main';
    await EmePlayer.clearSessionCookies();
    expect(platform.log, ['engine', 'clear']);
    expect(platform.cookies, isEmpty);
  });

  testWidgets('鸿蒙添加备份帐号：打开前后都清 Cookie，不会读到主帐号', (tester) async {
    platform.cookies['sp_dc'] = 'main';
    await pumpApp(
      tester,
      BackupAccountLoginScreen(
        regionProbe: () async => const LoginRegion('US'),
      ),
    );
    await _settle(tester);

    expect(find.byType(InAppWebView), findsOneWidget);
    expect(platform.cookies, isEmpty);
    expect(
      platform.log.indexOf('clear'),
      lessThan(platform.log.indexOf('webview')),
    );

    platform.cookies['sp_dc'] = 'backup';
    await tester.pumpWidget(const SizedBox());
    await _settle(tester);
    expect(platform.cookies, isEmpty);
  });
}
