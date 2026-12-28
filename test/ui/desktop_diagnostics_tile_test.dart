import 'package:flutify_app/services/auth/catalog_diagnostics.dart';
import 'package:flutify_app/services/auth/playplay_desktop_auth_service.dart';
import 'package:flutify_app/services/auth/spotify_auth_service.dart';
import 'package:flutify_app/services/spotify_api_service.dart';
import 'package:flutify_app/services/storage/auth_session_store.dart';
import 'package:flutify_app/services/storage/key_value_store.dart';
import 'package:flutify_app/ui/screens/settings/sections/desktop_diagnostics_tile.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:provider/provider.dart';

void main() {
  testWidgets('只读检查核对实际发送的身份，切回 Web 后更新记录，登出清空', (tester) async {
    final store = AuthSessionStore(MemoryKeyValueStore());
    final expiry = DateTime.now()
        .add(const Duration(hours: 1))
        .millisecondsSinceEpoch;
    await store.markDesktopSession();
    await store.setUsername('private-account');
    await store.setSpDc('private-session');
    await store.setAccessToken('private-web');
    await store.setAccessTokenExpiry(expiry);
    await store.setClientToken('private-web-client');
    await store.setPlayPlayCredentials(
      owner: store.username,
      refreshToken: 'private-refresh',
      dpopPem: 'private-pem',
      accessToken: 'private-access',
      accessExpiryMs: expiry,
    );
    await store.setPlayPlayClientToken('private-client', expiry);
    var desktop = true;
    var calls = 0;
    final client = MockClient((request) async {
      calls++;
      expect(request.method, 'GET');
      expect(request.url.path, '/playlist/v2/user/private-account/rootlist');
      expect(request.url.queryParameters['length'], '1');
      return http.Response('{}', desktop ? 200 : 403);
    });
    final auth = PlayPlayDesktopAuthService(
      store,
      isEnabled: () => desktop,
      client: client,
    );
    final api = SpotifyApiService(store, client)
      ..attachAuth(SpotifyAuthService(store, client))
      ..attachDesktopAuth(auth);
    await tester.pumpWidget(
      MultiProvider(
        providers: [
          Provider<SpotifyApiService>.value(value: api),
          Provider<PlayPlayDesktopAuthService?>.value(value: auth),
          Provider<AuthSessionStore>.value(value: store),
        ],
        child: const MaterialApp(
          home: Scaffold(
            body: SingleChildScrollView(child: DesktopDiagnosticsTile()),
          ),
        ),
      ),
    );
    await tester.tap(find.byType(ExpansionTile));
    await tester.pumpAndSettle();
    expect(calls, 0);
    expect(find.textContaining('Account matched'), findsOneWidget);
    for (final enabled in [true, false]) {
      desktop = enabled;
      await tester.tap(find.text('Check playlist access (read only)'));
      await tester.pumpAndSettle();
      expect(
        find.textContaining(enabled ? 'Desktop · HTTP 200' : 'Web · HTTP 403'),
        findsOneWidget,
      );
      expect(find.textContaining('private-'), findsNothing);
    }
    expect(calls, 2);
    await store.invalidateSession(store.sessionEpoch);
    await tester.pumpAndSettle();
    expect(api.diagnostics.last(CatalogRequest.playlist), isNull);
    expect(find.textContaining('HTTP 403'), findsNothing);
  });
}
