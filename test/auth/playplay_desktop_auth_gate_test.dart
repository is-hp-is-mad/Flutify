import 'dart:convert';
import 'dart:io';

import 'package:crypto/crypto.dart';
import 'package:flutify_app/services/auth/desktop_oauth_callback.dart';
import 'package:flutify_app/services/auth/playplay_desktop_auth_service.dart';
import 'package:flutify_app/services/playplay/playplay_native_ffi.dart';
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

  test('开关开着：收到匹配的拒绝回调后不导入本机其他账号', () async {
    enabled = true;
    final opened = <Uri>[];
    late Future<void> answered;
    final ok = await auth.authorizeViaWebView((url) async {
      final uri = Uri.parse(url);
      opened.add(uri);
      // Answer the way Spotify does when it refuses, after this returns
      final redirect = uri.queryParameters['redirect_uri'];
      final state = uri.queryParameters['state'];
      answered = _get('$redirect?error=denied&state=$state');
    }, timeout: const Duration(seconds: 3));
    await answered;
    expect(opened.single.host, 'accounts.spotify.com');
    expect(ok, isFalse);
    expect(fileLookups, 0);
    expect(auth.hasDesktopCredentials, isFalse);
  });

  test('回调只接受本次授权的地址、state 和单个 code，且只能使用一次', () async {
    final callback = DesktopOAuthCallback('current');
    const redirect = 'http://127.0.0.1:8898/login';
    for (final url in [
      'http://127.0.0.1:8898/other?state=current&code=wrong',
      'http://localhost:8898/login?state=current&code=wrong',
      'http://127.0.0.1:8897/login?state=current&code=wrong',
      '$redirect?code=wrong',
      '$redirect?state=stale&error=denied',
      '$redirect?state=current&state=stale&code=wrong',
      '$redirect?state=current&code=a&code=b',
    ]) {
      expect(callback.accept(Uri.parse(url)), isFalse);
    }
    expect(callback.completed, isFalse);
    final valid = Uri.parse('$redirect?state=current&code=correct');
    expect(callback.accept(valid), isTrue);
    expect(await callback.result, 'correct');
    expect(callback.accept(valid), isFalse);
  });

  group('已登录 Web 账号', () {
    late List<http.Request> sent;
    late String desktopUser;
    late Uri page;
    late int tokenStatus;
    late Object? signError;

    setUp(() async {
      await storage.auth.setUsername('web-user');
      await storage.auth.setSpDc('web-session');
      await storage.auth.markDesktopSession();
      await storage.auth.setAccessToken('web-access');
      sent = [];
      desktopUser = 'web-user';
      tokenStatus = 200;
      signError = null;
      auth = PlayPlayDesktopAuthService(
        storage.auth,
        isEnabled: () => enabled,
        generateKey: () => 'test-key',
        sign: (_, _, _, {nonce}) {
          if (signError != null) throw signError!;
          return nonce ?? 'first';
        },
        client: MockClient((r) async {
          sent.add(r);
          if (r.url.path == '/api/token') {
            if (tokenStatus == 400) {
              return http.Response('{"error":"invalid_grant"}', 400);
            }
            return http.Response(
              '{"access_token":"desktop-access","refresh_token":"refresh"}',
              tokenStatus,
            );
          }
          if (r.url.host == 'clienttoken.spotify.com') {
            return http.Response(
              '{"granted_token":{"token":"desktop-client"}}',
              200,
            );
          }
          return http.Response(
            '{"data":{"me":{"profile":{"username":"$desktopUser"}}}}',
            200,
          );
        }),
      );
    });

    Future<void> redirect(String url) async {
      page = Uri.parse(url);
      final params = page.queryParameters;
      auth.handleRedirect(
        Uri.parse(
          "${params['redirect_uri']}?state=${params['state']}&code=returned",
        ),
      );
    }

    test('开启后复用 Web 会话，校验 PKCE、歌单权限和账号，关闭再开启复用授权', () async {
      expect(auth.needsAuthorization, isFalse);
      enabled = true;
      expect(auth.needsAuthorization, isTrue);
      expect(await auth.tryImportLocalDbrts(), isFalse);
      expect(await auth.authorizeViaWebView(redirect), isTrue);
      expect(page.path, '/authorize');
      final params = page.queryParameters;
      expect(params['redirect_uri'], 'http://127.0.0.1:8898/login');
      expect(
        params['scope']!.split(' '),
        containsAll([
          'playlist-read-private',
          'playlist-read-collaborative',
          'playlist-modify-private',
          'playlist-modify-public',
          'user-library-read',
          'user-library-modify',
        ]),
      );
      final exchange = sent.first.bodyFields;
      expect(exchange['redirect_uri'], params['redirect_uri']);
      expect(exchange['code'], 'returned');
      expect(
        params['code_challenge'],
        base64UrlEncode(
          sha256.convert(utf8.encode(exchange['code_verifier']!)).bytes,
        ).replaceAll('=', ''),
      );
      expect(auth.useForApi, isTrue);
      expect(storage.auth.accessToken, 'web-access');
      expect(storage.auth.desktopOAuthOwner, 'web-user');
      enabled = false;
      expect(auth.useForApi, isFalse);
      enabled = true;
      expect(auth.needsAuthorization, isFalse);
      expect(await auth.authorizeViaWebView((_) async => fail('重复授权')), isTrue);
      await storage.auth.invalidateSession(storage.auth.sessionEpoch);
      expect(storage.auth.desktopOAuthOwner, isEmpty);
      expect(auth.useForApi, isFalse);
    });

    test('回环监听忽略无关路径和旧 state，接受正确的 GET 回调', () async {
      enabled = true;
      final ok = await auth.authorizeViaWebView((url) async {
        final params = Uri.parse(url).queryParameters;
        final redirect = params['redirect_uri'];
        final state = params['state'];
        await _get('$redirect/other?state=$state&code=wrong');
        await _get('$redirect?state=wrong&code=wrong');
        await _get('$redirect?state=$state&code=correct');
      }, timeout: const Duration(seconds: 3));
      expect(ok, isTrue);
      expect(sent.first.bodyFields['code'], 'correct');
    });

    test('撤销 Desktop 授权后允许再授权，Web 登录不变', () async {
      enabled = true;
      await storage.auth.setPlayPlayCredentials(
        owner: 'web-user',
        refreshToken: 'expired',
        dpopPem: 'test-key',
        accessToken: '',
        accessExpiryMs: 0,
      );
      tokenStatus = 400;
      await expectLater(auth.ensureDesktopAccessToken(), throwsStateError);
      expect(auth.needsAuthorization, isTrue);
      expect(storage.auth.accessToken, 'web-access');
      final restored = await StorageService.init();
      final restarted = PlayPlayDesktopAuthService(
        restored.auth,
        isEnabled: () => enabled,
        client: MockClient((_) async => fail('恢复回退时不应刷新授权')),
      );
      expect(restarted.playbackStatus, DesktopPlaybackStatus.webFallback);
      await restarted.prepareForRead();
      enabled = false;
      expect(restarted.playbackStatus, DesktopPlaybackStatus.disabled);
      enabled = true;
      expect(restarted.fellBackToWeb, isTrue);
      tokenStatus = 200;
      expect(await auth.authorizeViaWebView(redirect), isTrue);
      expect(restored.auth.desktopGrantLost, isFalse);
      expect(restarted.playbackStatus, DesktopPlaybackStatus.active);
    });

    test('回退仅属于失效账号，注销再登录同一账号也不会复用旧标记', () async {
      enabled = true;
      final store = storage.auth;
      await store.setPlayPlayCredentials(
        owner: 'web-user',
        refreshToken: 'expired',
        dpopPem: 'bad-key',
        accessToken: '',
        accessExpiryMs: 0,
      );
      signError = const DpopSigningException(-3);
      await auth.prepareForRead();
      expect(auth.fellBackToWeb, isTrue);
      await store.setUsername('second-user');
      expect(auth.playbackStatus, DesktopPlaybackStatus.webWithoutGrant);
      await store.invalidateSession(store.sessionEpoch);
      expect(auth.playbackStatus, DesktopPlaybackStatus.signedOut);
      await store.markDesktopSession();
      await store.setUsername('web-user');
      await store.setSpDc('new-session');
      expect(auth.playbackStatus, DesktopPlaybackStatus.webWithoutGrant);
      expect(store.desktopGrantLost, isFalse);
      expect(sent, isEmpty);
    });

    test('DPoP 签名失败（rc=-3）时清除损坏的 Desktop 凭据并保留 Web 登录', () async {
      enabled = true;
      await storage.auth.setPlayPlayCredentials(
        owner: 'web-user',
        refreshToken: 'expired',
        dpopPem: 'corrupt-pem',
        accessToken: '',
        accessExpiryMs: 0,
      );
      for (final error in [
        StateError('playplay_make_dpop_jwt failed (rc=-3)'),
        const DpopSigningException(-4),
        const DpopSigningException(-5),
      ]) {
        signError = error;
        await expectLater(
          auth.ensureDesktopAccessToken(),
          throwsA(same(error)),
        );
        expect(storage.auth.playPlayRefreshToken, 'expired');
        expect(auth.fellBackToWeb, isFalse);
      }
      signError = const DpopSigningException(-3);
      await expectLater(auth.ensureDesktopAccessToken(), throwsStateError);
      expect(auth.fellBackToWeb, isTrue);
      expect(auth.playbackStatus, DesktopPlaybackStatus.webFallback);
      expect(storage.auth.playPlayRefreshToken, isEmpty);
      expect(storage.auth.playPlayDpopPem, isEmpty);
      expect(auth.hasDesktopCredentials, isFalse);
      expect(auth.useForApi, isFalse);
      expect(auth.needsAuthorization, isTrue);
      expect(storage.auth.accessToken, 'web-access');
      expect(storage.auth.spDc, 'web-session');
      expect(sent, isEmpty);

      signError = null;
      expect(
        await auth.authorizeViaWebView((url) async {
          expect(auth.playbackStatus, DesktopPlaybackStatus.authorizing);
          await redirect(url);
        }),
        isTrue,
      );
      expect(auth.fellBackToWeb, isFalse);
      expect(auth.playbackStatus, DesktopPlaybackStatus.active);
    });

    test('账号不符、换令牌失败、关闭开关都不能覆盖 Web 登录', () async {
      enabled = true;
      desktopUser = 'other';
      expect(await auth.authorizeViaWebView(redirect), isFalse);
      desktopUser = 'web-user';
      tokenStatus = 401;
      expect(await auth.authorizeViaWebView(redirect), isFalse);
      tokenStatus = 200;
      expect(
        await auth.authorizeViaWebView((url) async {
          enabled = false;
          await redirect(url);
        }),
        isFalse,
      );
      expect(storage.auth.accessToken, 'web-access');
      expect(auth.hasDesktopCredentials, isFalse);
    });

    test('关闭页面和退出账号都能取消等待，迟到的回调不换令牌', () async {
      enabled = true;
      expect(
        await auth.authorizeViaWebView((url) async {
          auth.cancelAuthorization();
          await redirect(url);
        }),
        isFalse,
      );
      expect(
        await auth.authorizeViaWebView((url) async {
          await storage.auth.invalidateSession(storage.auth.sessionEpoch);
          await redirect(url);
        }),
        isFalse,
      );
      expect(sent, isEmpty);
      expect(auth.hasDesktopCredentials, isFalse);
    });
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
