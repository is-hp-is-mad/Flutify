import 'dart:async';

import 'package:flutify_app/providers/preferences_provider.dart';
import 'package:flutify_app/services/auth/playplay_desktop_auth_service.dart';
import 'package:flutify_app/services/auth/web_token_service.dart';
import 'package:flutify_app/services/storage/auth_session_store.dart';
import 'package:flutify_app/services/storage/key_value_store.dart';
import 'package:flutify_app/services/storage/preferences_store.dart';
import 'package:flutify_app/ui/screens/auth/desktop_oauth_screen.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';

class _PendingGrant extends PlayPlayDesktopAuthService {
  _PendingGrant(super.storage, PreferencesProvider prefs)
    : super(isEnabled: () => prefs.prefs.useDesktopPlayPlayApi);

  final response = Completer<bool>();
  int attempts = 0;

  @override
  Future<bool> authorizeViaWebView(
    Future<void> Function(String url) navigateWebView, {
    Duration timeout = const Duration(minutes: 2),
  }) {
    attempts++;
    return response.future;
  }

  @override
  void cancelAuthorization() {
    if (!response.isCompleted) response.complete(false);
  }
}

void main() {
  testWidgets('开启时已有 Web 登录会打开授权页，取消后仍可使用原账号', (tester) async {
    final store = MemoryKeyValueStore();
    final storage = AuthSessionStore(store);
    final preferences = PreferencesProvider(PreferencesStore(store));
    final auth = _PendingGrant(storage, preferences);
    await storage.markDesktopSession();
    await storage.setSpDc('web');
    await tester.pumpWidget(
      MultiProvider(
        providers: [
          Provider<PlayPlayDesktopAuthService?>.value(value: auth),
          Provider<WebTokenService>.value(value: WebTokenService(storage)),
          ChangeNotifierProvider.value(value: preferences),
        ],
        child: MaterialApp(
          home: Scaffold(
            body: Builder(
              builder: (context) => TextButton(
                onPressed: () => DesktopOAuthScreen.authorizeIfNeeded(context),
                child: const Text('Open'),
              ),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('Open'));
    await tester.pump();
    expect(auth.attempts, 0);
    preferences.update(preferences.prefs.copyWith(useDesktopPlayPlayApi: true));
    await tester.tap(find.text('Open'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 500));
    expect(find.byType(DesktopOAuthScreen), findsOneWidget);
    expect(auth.attempts, 1);
    await tester.tap(find.byType(CloseButton));
    await tester.pumpAndSettle();
    expect(preferences.prefs.useDesktopPlayPlayApi, isFalse);
    expect(storage.spDc, 'web');
    expect(storage.isLoggedIn, isTrue);
    expect(auth.response.isCompleted, isTrue);
    expect(find.byType(DesktopOAuthScreen), findsNothing);
  });
}
