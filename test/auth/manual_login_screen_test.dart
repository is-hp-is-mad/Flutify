import 'package:flutify_app/l10n/app_localizations.dart';
import 'package:flutify_app/services/auth/web_token_service.dart';
import 'package:flutify_app/services/storage_service.dart';
import 'package:flutify_app/ui/screens/auth/manual_login_screen.dart';
import 'package:flutify_app/ui/screens/auth/web_login_screen.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Manual sign-in with a pasted sp_dc (issue #133: head units whose WebView
/// cannot finish Apple sign-in).
void main() {
  const spDc =
      'AQB3x_Zk9-TL0aV1qD3nWm8eYc2Rr5Tt7Uu9Ww1Xx3Yy5Zz7Aa9Bb1Cc3Dd5Ee7Ff9Gg';
  late StorageService storage;

  setUp(() async {
    WebTokenService.loginRetryDelay = Duration.zero;
    SharedPreferences.setMockInitialValues({});
    storage = await StorageService.init();
  });

  Future<List<WebLoginResult?>> pump(
    WidgetTester tester,
    int tokenStatus, {
    List<http.Request>? requests,
  }) async {
    final results = <WebLoginResult?>[];
    final tokens = WebTokenService(
      storage.auth,
      MockClient((request) async {
        requests?.add(request);
        if (request.url.path == '/api/server-time') {
          return http.Response('{"serverTime": 1}', 200);
        }
        return http.Response(
          tokenStatus == 200 ? '{"accessToken":"web-token"}' : 'denied',
          tokenStatus,
        );
      }),
    );
    await tester.pumpWidget(
      Provider<WebTokenService>.value(
        value: tokens,
        child: MaterialApp(
          locale: const Locale('zh'),
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          home: Builder(
            builder: (context) => TextButton(
              onPressed: () async =>
                  results.add(await ManualLoginScreen.open(context)),
              child: const Text('open'),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();
    return results;
  }

  Future<void> submit(WidgetTester tester) async {
    await tester.tap(find.byKey(const ValueKey('manual-login-submit')));
    await tester.runAsync(() => Future<void>.delayed(Duration.zero));
    await tester.pumpAndSettle();
  }

  testWidgets('a pasted cookie string signs in and returns sp_dc', (
    tester,
  ) async {
    final requests = <http.Request>[];
    final results = await pump(tester, 200, requests: requests);
    await tester.enterText(
      find.byKey(const ValueKey('manual-login-sp-dc')),
      'sp_t=abc; sp_dc=$spDc',
    );
    await tester.enterText(
      find.byKey(const ValueKey('manual-login-user-agent')),
      'Mozilla/5.0 Test',
    );
    await submit(tester);

    expect(results.single?.spDc, spDc);
    expect(storage.auth.spDc, spDc);
    expect(storage.auth.webAccessToken, 'web-token');
    final mint = requests.firstWhere((r) => r.url.path == '/api/token');
    expect(mint.headers['User-Agent'], 'Mozilla/5.0 Test');
    expect(mint.headers['Cookie'], 'sp_dc=$spDc');
  });

  testWidgets('an unusable paste shows an error and sends nothing', (
    tester,
  ) async {
    final requests = <http.Request>[];
    final results = await pump(tester, 200, requests: requests);
    await tester.enterText(
      find.byKey(const ValueKey('manual-login-sp-dc')),
      'sp_t=abc',
    );
    await submit(tester);

    expect(find.text('没找到有效的 sp_dc，请检查粘贴的内容'), findsOneWidget);
    expect(requests, isEmpty);
    expect(results, isEmpty);
  });

  testWidgets('a rejected sp_dc shows an error and is not kept', (
    tester,
  ) async {
    final results = await pump(tester, 401);
    await tester.enterText(
      find.byKey(const ValueKey('manual-login-sp-dc')),
      spDc,
    );
    await submit(tester);

    expect(find.textContaining('Spotify 不接受这个 sp_dc'), findsOneWidget);
    expect(storage.auth.spDc, isEmpty);
    expect(results, isEmpty);
  });
}
