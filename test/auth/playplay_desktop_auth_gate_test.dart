import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutify_app/services/auth/playplay_desktop_auth_service.dart';
import 'package:flutify_app/services/storage_service.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// One length-delimited protobuf field; the fixtures stay under 128 bytes.
List<int> _field(int number, List<int> value) => [
  (number << 3) | 2,
  value.length,
  ...value,
];

/// The layout of the Spotify desktop client's saved sign-in, with made-up
/// values.
List<int> _localSignIn() => _field(1, [
  ..._field(1, _field(1, utf8.encode('local-refresh'))),
  ..._field(2, _field(1, _field(1, utf8.encode('FAKE PRIVATE KEY')))),
]);

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late Directory dir;
  late StorageService storage;
  late bool enabled;
  late int fileLookups;
  late int requests;
  late PlayPlayDesktopAuthService auth;

  // The test binding replaces HttpClient; the authorization case below talks
  // to a real loopback listener.
  setUpAll(() => HttpOverrides.global = null);

  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    storage = await StorageService.init();
    dir = await Directory.systemTemp.createTemp('flutify_desktop_auth');
    final file = File('${dir.path}/dbrts')..writeAsBytesSync(_localSignIn());
    enabled = false;
    fileLookups = 0;
    requests = 0;
    auth = PlayPlayDesktopAuthService(
      storage.auth,
      isEnabled: () => enabled,
      client: MockClient((_) async {
        requests++;
        return http.Response('', 500);
      }),
      localDbrtsFile: () {
        fileLookups++;
        return file;
      },
    );
  });

  tearDown(() => dir.delete(recursive: true));

  test('开关关着：不读本机 Spotify 的登录', () async {
    expect(await auth.tryImportLocalDbrts(), isFalse);
    expect(fileLookups, 0);
    expect(auth.hasDesktopCredentials, isFalse);
  });

  test('开关关着：网页登录后不打开授权页，也不发请求', () async {
    final opened = <String>[];
    expect(
      await auth.authorizeViaWebView((url) async => opened.add(url)),
      isFalse,
    );
    expect(opened, isEmpty);
    expect(fileLookups, 0);
    expect(requests, 0);
    expect(auth.hasDesktopCredentials, isFalse);
  });

  test('开关关着：以前存下的授权原样留着', () async {
    await storage.auth.setPlayPlayCredentials(
      refreshToken: 'stored',
      dpopPem: 'stored-key',
      accessToken: '',
      accessExpiryMs: 0,
    );
    expect(await auth.tryImportLocalDbrts(), isTrue);
    expect(storage.auth.playPlayRefreshToken, 'stored');
    expect(fileLookups, 0);
  });

  test('打开开关后马上生效：照旧读本机 Spotify 的登录', () async {
    expect(await auth.tryImportLocalDbrts(), isFalse);
    enabled = true;
    expect(await auth.tryImportLocalDbrts(), isTrue);
    expect(storage.auth.playPlayRefreshToken, 'local-refresh');
  });

  test('开关开着：网页登录后照旧打开授权页，被拒绝时再读本机登录', () async {
    enabled = true;
    final opened = <Uri>[];
    late Future<void> answered;
    final ok = await auth.authorizeViaWebView((url) async {
      final uri = Uri.parse(url);
      opened.add(uri);
      // Answer the way Spotify does when it refuses, after this returns
      answered = _get('${uri.queryParameters['redirect_uri']}?error=denied');
    });
    await answered;
    expect(opened.single.host, 'accounts.spotify.com');
    expect(ok, isTrue);
    expect(fileLookups, 1);
    expect(storage.auth.playPlayRefreshToken, 'local-refresh');
  });
}

Future<void> _get(String url) async {
  final client = HttpClient();
  try {
    final request = await client.getUrl(Uri.parse(url));
    await (await request.close()).drain<void>();
  } on IOException {
    // The listener closes as soon as it has its answer
  } finally {
    client.close(force: true);
  }
}
