import 'dart:async';
import 'dart:io';

import 'package:flutify_app/l10n/app_localizations.dart';
import 'package:flutify_app/services/auth/web_token_service.dart';
import 'package:flutify_app/services/storage_service.dart';
import 'package:flutify_app/services/tv_sign_in/tv_sign_in_host.dart';
import 'package:flutify_app/ui/screens/auth/tv_sign_in_sharing.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// The phone's half of signing in a TV (issue #208).
void main() {
  const text = TvSignInPageText(
    language: 'zh',
    title: '',
    body: '',
    open: '',
    hint: '',
    otherBrowser: '',
  );
  late StorageService storage;
  late TvSignInHost tv;

  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    storage = await StorageService.init();
  });

  Future<void> scan(WidgetTester tester) async {
    await tester.runAsync(() async {
      tv = (await TvSignInHost.start(
        text,
        address: InternetAddress.loopbackIPv4,
      ))!;
    });
    addTearDown(() => tester.runAsync(tv.close));
    await tester.pumpWidget(
      Provider<WebTokenService>.value(
        value: WebTokenService(
          storage.auth,
          MockClient((_) async => http.Response('', 500)),
        ),
        child: MaterialApp(
          locale: const Locale('zh'),
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          home: Scaffold(
            body: Builder(
              builder: (context) => TextButton(
                onPressed: () => shareSignInWithTv(context, tv.link),
                child: const Text('scan'),
              ),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('scan'));
    await tester.pumpAndSettle();
  }

  testWidgets('sends the Web sign-in after asking', (tester) async {
    await storage.auth.setSpDc('the-sp-dc');
    String? received;
    await scan(tester);
    unawaited(tv.spDc.then((spDc) => received = spDc));
    expect(find.textContaining(tv.link.cipher.code), findsOneWidget);
    expect(received, isNull);

    await tester.tap(find.text('登录电视'));
    for (var i = 0; i < 10; i++) {
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 20)),
      );
      await tester.pump(const Duration(milliseconds: 50));
    }
    expect(received, 'the-sp-dc');
    expect(find.text('已经发给电视'), findsOneWidget);
    await tester.pumpAndSettle(const Duration(seconds: 1));
  });

  testWidgets('a Desktop sign-in has nothing to send', (tester) async {
    await scan(tester);
    expect(find.textContaining('换成 Web API 登录后再扫一次'), findsOneWidget);
    expect(find.text('登录电视？'), findsNothing);
    await tester.pumpAndSettle(const Duration(seconds: 1));
  });
}
