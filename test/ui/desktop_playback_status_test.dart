import 'dart:async';

import 'package:flutify_app/l10n/l10n.dart';
import 'package:flutify_app/services/auth/playplay_desktop_auth_service.dart';
import 'package:flutify_app/services/storage/auth_session_store.dart';
import 'package:flutify_app/services/storage/key_value_store.dart';
import 'package:flutify_app/ui/screens/settings/sections/desktop_playback_status_line.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:provider/provider.dart';

void main() {
  late AuthSessionStore store;
  late PlayPlayDesktopAuthService auth;
  late bool enabled;
  late Completer<http.Response> response;
  late int calls;

  setUp(() {
    store = AuthSessionStore(MemoryKeyValueStore());
    enabled = true;
    calls = 0;
    auth = PlayPlayDesktopAuthService(
      store,
      isEnabled: () => enabled,
      sign: (_, _, _, {nonce}) => 'proof',
      client: MockClient((_) {
        calls++;
        return response.future;
      }),
    );
  });

  Future<void> webLogin() async {
    await store.markDesktopSession();
    await store.setUsername('account');
    await store.setSpDc('test-cookie');
  }

  Future<void> grant() async {
    await store.setPlayPlayCredentials(
      owner: 'account',
      refreshToken: 'test-refresh',
      dpopPem: 'test-key',
      accessToken: 'test-token',
      accessExpiryMs: 0,
    );
  }

  Future<void> pumpLine(WidgetTester tester, {Locale? locale}) async {
    await tester.pumpWidget(
      Provider<PlayPlayDesktopAuthService?>.value(
        value: auth,
        child: MaterialApp(
          locale: locale ?? const Locale('zh'),
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          home: Scaffold(
            body: SizedBox(
              width: 220,
              child: DesktopPlaybackStatusLine(key: ValueKey(enabled)),
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
  }

  testWidgets('刷新、失效、重新授权和登出时自动更新，不额外发送请求', (tester) async {
    response = Completer<http.Response>();
    await webLogin();
    await grant();
    await pumpLine(tester);
    expect(find.text('Desktop API 已启用'), findsOneWidget);
    expect(calls, 0);

    final refresh = auth.prepareForRead();
    await tester.pumpAndSettle();
    expect(find.text('正在刷新 Desktop API 令牌…'), findsOneWidget);
    response.complete(http.Response('{"error":"invalid_grant"}', 400));
    await refresh;
    await tester.pumpAndSettle();
    expect(find.text('授权已失效，当前使用 Web API'), findsOneWidget);
    expect(enabled, isTrue);
    expect(store.spDc, 'test-cookie');

    final cancelled = Completer<bool>();
    final first = auth.trackQrAuthorization(() => cancelled.future);
    await tester.pumpAndSettle();
    expect(find.text('正在重新授权 Desktop API…'), findsOneWidget);
    cancelled.complete(false);
    expect(await first, isFalse);
    await tester.pumpAndSettle();
    expect(find.text('授权已失效，当前使用 Web API'), findsOneWidget);

    await auth.trackQrAuthorization(() async {
      await grant();
      return true;
    });
    await tester.pumpAndSettle();
    expect(find.text('Desktop API 已启用'), findsOneWidget);
    await store.invalidateSession(store.sessionEpoch);
    await tester.pumpAndSettle();
    expect(find.text('请先登录 Spotify'), findsOneWidget);
    expect(calls, 1);
    expect(find.textContaining('test-'), findsNothing);
  });

  testWidgets('独立 Desktop 登录不显示 Web 回退，关闭开关后保留授权', (tester) async {
    await store.writeSession(
      store.sessionEpoch,
      store.desktopSessionWrites(
        refreshToken: 'desktop-refresh',
        dpopPem: 'desktop-key',
        accessToken: 'desktop-token',
        accessExpiryMs: 0,
      ),
    );
    await pumpLine(tester);
    expect(find.text('播放尚未授权，请扫码授权'), findsOneWidget);
    await grant();
    enabled = false;
    await pumpLine(tester);
    expect(find.text('Desktop API 播放已关闭'), findsOneWidget);
    expect(store.playPlayRefreshToken, 'test-refresh');
    expect(calls, 0);
  });

  testWidgets('窄屏和大字体下四种语言均可换行，不把首次授权显示为失效', (tester) async {
    tester.platformDispatcher.textScaleFactorTestValue = 2;
    addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
    await webLogin();
    for (final locale in AppLocalizations.supportedLocales) {
      await pumpLine(tester, locale: locale);
      final l10n = await AppLocalizations.delegate.load(locale);
      expect(find.text(l10n.desktopPlaybackWeb), findsOneWidget);
      expect(tester.takeException(), isNull);
    }
    expect(calls, 0);
  });
}
