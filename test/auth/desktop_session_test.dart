import 'dart:async';
import 'dart:convert';

import 'package:flutify_app/services/auth/client_profile.dart';
import 'package:flutify_app/services/auth/desktop_oauth_callback.dart';
import 'package:flutify_app/services/auth/desktop_session_service.dart';
import 'package:flutify_app/services/auth/session_expired_exception.dart';
import 'package:flutify_app/services/auth/spotify_auth_service.dart';
import 'package:flutify_app/services/playplay/playplay_native_ffi.dart';
import 'package:flutify_app/services/spotify_api_service.dart';
import 'package:flutify_app/services/storage/auth_session_store.dart';
import 'package:flutify_app/services/storage/key_value_store.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

http.Response _json(
  Object? body, {
  int status = 200,
  Map<String, String> headers = const {},
}) => http.Response(jsonEncode(body), status, headers: headers);

Map<String, Object> _grant(int n) => {
  'access_token': 'access-$n',
  'refresh_token': 'refresh-$n',
  'expires_in': 3600,
};

void main() {
  late AuthSessionStore storage;
  late List<http.Request> requests;
  late Future<http.Response> Function(http.Request request) respond;
  late DesktopSessionService desktop;

  /// Nonce of each DPoP proof, in order.
  late List<String?> nonces;
  DpopSigningException? signError;

  setUp(() {
    storage = AuthSessionStore(MemoryKeyValueStore());
    requests = [];
    nonces = [];
    signError = null;
    respond = (_) async => _json(_grant(1));
    desktop = DesktopSessionService(
      storage,
      client: MockClient((request) {
        requests.add(request);
        return respond(request);
      }),
      generateKey: () => 'pem',
      sign: (pem, method, url, {nonce}) {
        nonces.add(nonce);
        if (signError != null) throw signError!;
        return 'proof';
      },
      pollInterval: Duration.zero,
    );
  });

  Map<String, String> bodyOf(http.Request request) =>
      Uri.splitQueryString(request.body);

  Future<bool> signInWithBrowser() => desktop.signInWithBrowser((page) async {
    final state = page.queryParameters['state']!;
    desktop.handleRedirect(
      DesktopOAuthCallback.redirect.replace(
        queryParameters: {'code': 'the-code', 'state': state},
      ),
    );
  });

  group('浏览器登录', () {
    test('完成后就是 Desktop 会话，不需要 sp_dc', () async {
      Uri? page;
      final done = desktop.signInWithBrowser((uri) async {
        page = uri;
        desktop.handleRedirect(
          DesktopOAuthCallback.redirect.replace(
            queryParameters: {
              'code': 'the-code',
              'state': uri.queryParameters['state'],
            },
          ),
        );
      });
      expect(await done, isTrue);

      expect(page!.host, 'accounts.spotify.com');
      expect(page!.queryParameters['code_challenge_method'], 'S256');
      expect(
        page!.queryParameters['client_id'],
        SpotifyClientProfile.desktop.clientId,
      );
      final body = bodyOf(requests.single);
      expect(body['grant_type'], 'authorization_code');
      expect(body['code'], 'the-code');
      expect(body['code_verifier'], isNotEmpty);

      expect(storage.isDesktopSession, isTrue);
      expect(storage.isLoggedIn, isTrue);
      expect(storage.spDc, isEmpty);
      expect(storage.accessToken, 'access-1');
      expect(storage.desktopSessionRefreshToken, 'refresh-1');
    });

    test('不动 Desktop API 播放开关用的凭据', () async {
      await signInWithBrowser();
      expect(storage.playPlayRefreshToken, isEmpty);
      expect(storage.playPlayDpopPem, isEmpty);
      expect(storage.playPlayAccessToken, isEmpty);
    });

    test('别处来的回调不算数，拒绝后返回 false', () async {
      final result = desktop.signInWithBrowser((page) async {
        desktop.handleRedirect(
          DesktopOAuthCallback.redirect.replace(
            queryParameters: {'code': 'stolen', 'state': 'other'},
          ),
        );
        desktop.handleRedirect(
          DesktopOAuthCallback.redirect.replace(
            queryParameters: {
              'error': 'access_denied',
              'state': page.queryParameters['state'],
            },
          ),
        );
      });
      expect(await result, isFalse);
      expect(requests, isEmpty);
      expect(storage.isLoggedIn, isFalse);
    });

    test('取消后不留下会话', () async {
      final result = desktop.signInWithBrowser(
        (_) async => desktop.cancelSignIn(),
      );
      expect(await result, isFalse);
      expect(storage.isLoggedIn, isFalse);
    });

    test('等着的时候重新打开登录页，新的一次照常完成', () async {
      final opened = Completer<void>();
      final first = desktop.signInWithBrowser((_) async => opened.complete());
      await opened.future;
      expect(await signInWithBrowser(), isTrue);
      expect(await first, isFalse);
      expect(storage.isDesktopSession, isTrue);
    });

    test('服务端要 nonce 时带上再试一次', () async {
      respond = (request) async => requests.length == 1
          ? _json(
              {'error': 'use_dpop_nonce'},
              status: 400,
              headers: {'dpop-nonce': 'n1'},
            )
          : _json(_grant(1));
      expect(await signInWithBrowser(), isTrue);
      expect(nonces, [null, 'n1']);
    });
  });

  group('扫码登录', () {
    test('等待、放慢，确认后建立会话', () async {
      final answers = [
        _json({
          'device_code': 'device',
          'user_code': 'ABCD',
          'verification_uri': 'https://spotify.com/pair',
          'expires_in': 600,
          'interval': 5,
        }),
        _json(
          {'error': 'authorization_pending'},
          status: 400,
          headers: {'dpop-nonce': 'n1'},
        ),
        _json(_grant(1)),
      ];
      respond = (_) async => answers.removeAt(0);
      final session = await desktop.startDeviceAuthorization();
      expect(session.userCode, 'ABCD');
      expect(session.verificationUriComplete, contains('ABCD'));
      expect(
        await desktop.pollDeviceAuthorization(
          session,
          isCancelled: () => false,
        ),
        isTrue,
      );
      // A new nonce on "still waiting" is not a reason to ask again at once
      expect(requests, hasLength(3));
      expect(storage.isDesktopSession, isTrue);
    });

    test('手机上拒绝：返回 false', () async {
      respond = (request) async => request.url.path.endsWith('authorize')
          ? _json({'device_code': 'device', 'user_code': 'ABCD'})
          : _json({'error': 'access_denied'}, status: 400);
      final session = await desktop.startDeviceAuthorization();
      expect(
        await desktop.pollDeviceAuthorization(
          session,
          isCancelled: () => false,
        ),
        isFalse,
      );
      expect(storage.isLoggedIn, isFalse);
    });
  });

  group('Desktop 会话', () {
    late SpotifyAuthService auth;
    late List<http.Request> apiRequests;
    late http.Response Function(http.Request request) apiRespond;

    setUp(() async {
      await signInWithBrowser();
      requests.clear();
      apiRequests = [];
      apiRespond = (_) => http.Response('{}', 200);
      auth = SpotifyAuthService(
        storage,
        MockClient((request) async {
          apiRequests.add(request);
          return apiRespond(request);
        }),
      )..attachDesktopSession(desktop);
    });

    test('令牌过期时用 refresh token 换新的，并记下轮换后的那一个', () async {
      respond = (_) async => _json(_grant(2));
      await storage.setAccessTokenExpiry(0);
      expect(await auth.ensureAccessToken(), 'access-2');
      expect(bodyOf(requests.single)['refresh_token'], 'refresh-1');
      expect(storage.desktopSessionRefreshToken, 'refresh-2');
      expect(await auth.ensureAccessToken(), 'access-2');
      expect(requests, hasLength(1));
    });

    test('损坏的本地密钥只尝试一次并要求重新登录，其他签名错误可重试', () async {
      await storage.setAccessTokenExpiry(0);
      signError = const DpopSigningException(-4);
      await expectLater(
        auth.ensureAccessToken(),
        throwsA(isA<DpopSigningException>()),
      );
      expect(auth.sessionExpired.value, isFalse);
      nonces.clear();
      signError = const DpopSigningException(-3);
      for (var i = 0; i < 2; i++) {
        await expectLater(
          auth.ensureAccessToken(),
          throwsA(isA<SessionExpiredException>()),
        );
        expect(auth.sessionExpired.value, isTrue);
      }
      expect(nonces, hasLength(1));
      expect(requests, isEmpty);
      expect(storage.isDesktopSession, isTrue);
    });

    test('授权被撤销才算登录过期', () async {
      respond = (_) async => _json({'error': 'server_error'}, status: 503);
      await expectLater(auth.refreshAccessToken(), throwsStateError);
      expect(auth.sessionExpired.value, isFalse);

      respond = (_) async => _json({'error': 'invalid_grant'}, status: 400);
      await expectLater(
        auth.refreshAccessToken(),
        throwsA(isA<SessionExpiredException>()),
      );
      expect(auth.sessionExpired.value, isTrue);
    });

    test('client-token 和请求头都用 Desktop 身份', () async {
      respond = (_) async => _json({
        'granted_token': {'token': 'ct', 'expires_after_seconds': 3600},
      });
      expect(await auth.ensureClientToken(), 'ct');
      expect(storage.clientTokenProfile, 'desktop');
      expect(
        auth.clientHeaders['user-agent'],
        SpotifyClientProfile.desktop.userAgent,
      );
    });

    test('接口用 Desktop 令牌请求；一个 401 不会退出登录', () async {
      respond = (_) async => _json({
        'granted_token': {'token': 'ct', 'expires_after_seconds': 3600},
      });
      final api = SpotifyApiService(
        storage,
        MockClient((request) async {
          apiRequests.add(request);
          return http.Response('', 401);
        }),
      )..attachAuth(auth);
      final headers = await api.sessionHeaders();
      expect(headers['Authorization'], 'Bearer access-1');
      expect(headers['client-token'], 'ct');
      expect(headers['app-platform'], 'Win32_x86_64');

      await storage.setUsername('me');
      await api.checkPlaylistAccess();
      expect(storage.isLoggedIn, isTrue);
      // The token is renewed before the next request instead
      expect(storage.accessTokenExpiry, 0);
      final renewed = DateTime.now().add(const Duration(hours: 1));
      await storage.setAccessTokenExpiry(renewed.millisecondsSinceEpoch);
      await api.checkPlaylistAccess();
      expect(
        storage.accessTokenExpiry,
        isNot(0),
        reason: 'an endpoint that keeps refusing must not renew every time',
      );
    });

    test('退出登录清掉 Desktop 凭据', () async {
      await auth.logout();
      expect(storage.isLoggedIn, isFalse);
      expect(storage.isDesktopSession, isFalse);
      expect(storage.desktopSessionRefreshToken, isEmpty);
      expect(storage.desktopSessionDpopPem, isEmpty);
    });
  });

  test('已有的 Web 登录还是 Web 会话', () async {
    await storage.markDesktopSession();
    await storage.setSpDc('cookie');
    await storage.setPlayPlayCredentials(
      owner: 'me',
      refreshToken: 'r',
      dpopPem: 'p',
      accessToken: 'a',
      accessExpiryMs: 1,
    );
    expect(storage.isLoggedIn, isTrue);
    expect(storage.isDesktopSession, isFalse);
  });
}
