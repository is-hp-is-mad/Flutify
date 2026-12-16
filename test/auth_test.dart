import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutify_app/providers/auth_provider.dart';
import 'package:flutify_app/services/auth/auth_constants.dart';
import 'package:flutify_app/services/auth/proto_codec.dart';
import 'package:flutify_app/services/auth/session_expired_exception.dart';
import 'package:flutify_app/services/auth/spotify_auth_service.dart';
import 'package:flutify_app/services/storage_service.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Simulates the server per the client-token wire protocol and profile
/// endpoints, verifying the only sign-in method, "Web sign-in":
/// signed-in state from a Web session, desktop-identity client-token,
/// profile fetching, and handling of sessions from older versions.
void main() {
  late StorageService storage;
  late List<http.Request> clientTokenRequests;
  late List<http.Request> accountsRequests;

  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    storage = await StorageService.init();
    clientTokenRequests = [];
    accountsRequests = [];
  });

  Uint8List grantedClientToken() {
    final granted = ProtoWriter()
      ..string(1, 'fake-client-token')
      ..int32(2, 1209600);
    return (ProtoWriter()..message(2, granted)).toBytes();
  }

  MockClient fakeServer() {
    return MockClient((request) async {
      final url = request.url;
      if (url.host == 'clienttoken.spotify.com') {
        clientTokenRequests.add(request);
        if (request.headers['Content-Type']?.contains('json') ?? false) {
          // Web Player format: JSON response granted_token
          return http.Response(
            jsonEncode({
              'response_type': 'RESPONSE_GRANTED_TOKEN_RESPONSE',
              'granted_token': {
                'token': 'fake-client-token',
                'expires_after_seconds': 1209600,
                'refresh_after_seconds': 1209600,
                'domains': [
                  {'domain': 'spotify.com'},
                ],
              },
            }),
            200,
          );
        }
        return http.Response.bytes(grantedClientToken(), 200);
      }
      if (url.host == 'spclient.wg.spotify.com') {
        // Real server behavior: profile/me is a different account whose username is
        // "me"; only a request by the user's own username returns their profile
        if (url.path == '/user-profile-view/v3/profile/me') {
          return http.Response(
            jsonEncode({
              'name': 'Someone Else',
              'image_url': 'https://i.scdn.co/other',
            }),
            200,
          );
        }
        if (url.path == '/user-profile-view/v3/profile/web-user') {
          return http.Response(
            jsonEncode({
              'name': 'Web User',
              'image_url': 'https://i.scdn.co/me',
            }),
            200,
          );
        }
        return http.Response('', 200); // /api/logout/v1
      }
      if (url.host == 'accounts.spotify.com') {
        // Desktop OAuth has been removed: no token endpoint request should appear
        accountsRequests.add(request);
        return http.Response('gone', 410);
      }
      return http.Response('not found', 404);
    });
  }

  SpotifyAuthService webAuth({void Function(String token)? onResolve}) =>
      SpotifyAuthService(storage.auth, fakeServer(), (token, _) async {
        onResolve?.call(token);
        return 'web-user';
      });

  Future<void> seedWebSession() async {
    await storage.auth.setSpDc('sp-dc-cookie');
    await storage.auth.setWebAccessToken(
      'web-access',
      DateTime.now().add(const Duration(hours: 1)).millisecondsSinceEpoch,
    );
  }

  group('Web 登录', () {
    test('Web 会话 → 全局登录态 → Web 播放器身份 client-token → 按用户名拉资料', () async {
      await seedWebSession();
      final resolverTokens = <String>[];
      final auth = webAuth(onResolve: resolverTokens.add);

      await auth.completeWebSignIn();
      expect(auth.isLoggedIn, isTrue);
      expect(await auth.ensureAccessToken(), 'web-access');

      // The token carries no username: use it to ask the AP for the canonical
      // username (the library is addressed by it)
      expect(resolverTokens, ['web-access']);
      expect(auth.username, 'web-user');

      // client-token: belongs to the Web Player like the token (JSON request,
      // matching the open.spotify.com frontend)
      final body =
          jsonDecode(clientTokenRequests.single.body) as Map<String, dynamic>;
      final clientData = body['client_data'] as Map<String, dynamic>;
      expect(clientData['client_id'], SpotifyAuthConstants.webClientId);
      expect(
        clientData['client_version'],
        SpotifyAuthConstants.webClientVersion,
      );
      expect((clientData['js_sdk_data'] as Map)['device_type'], 'computer');
      expect(storage.auth.clientTokenProfile, 'web');
      expect(storage.auth.clientToken, 'fake-client-token');
      expect(auth.clientHeaders['app-platform'], 'WebPlayer');

      expect(
        auth.displayName,
        'Web User',
        reason: '资料来自内部 profile-view/{用户名}，不能用 profile/me',
      );
      expect(auth.avatarUrl, 'https://i.scdn.co/me');
      expect(accountsRequests, isEmpty);

      await auth.logout();
      expect(auth.isLoggedIn, isFalse);
      expect(auth.clientHeaders, isEmpty);
    });
  });

  group('旧版本会话', () {
    test('Login5 / 开发者应用登录的会话视为未登录，并清除残留凭据', () async {
      SharedPreferences.setMockInitialValues({
        'sp_auth_method': 'login5',
        'sp_access_token': 'old-access',
        'sp_refresh_token': 'old-refresh',
        'sp_stored_credential': 'blob',
        'sp_client_id': '0123456789abcdef0123456789abcdef',
      });
      final legacy = await StorageService.init();
      expect(legacy.auth.isLoggedIn, isFalse);
      expect(legacy.auth.accessToken, isEmpty);
      final prefs = await SharedPreferences.getInstance();
      expect(prefs.containsKey('sp_stored_credential'), isFalse);
      expect(prefs.containsKey('sp_client_id'), isFalse);
    });

    test('旧版桌面授权会话（无 sp_dc）：续期时标记登录过期，不再请求令牌端点', () async {
      SharedPreferences.setMockInitialValues({
        'sp_auth_method': 'desktop',
        'sp_access_token': 'desktop-access',
        'sp_access_token_expiry': 0,
        'sp_refresh_token': 'desktop-refresh',
      });
      storage = await StorageService.init();
      final auth = webAuth();

      await expectLater(
        auth.ensureAccessToken(),
        throwsA(isA<SessionExpiredException>()),
      );
      expect(auth.sessionExpired.value, isTrue);
      await expectLater(
        auth.ensureAccessToken(),
        throwsA(isA<SessionExpiredException>()),
      );
      expect(accountsRequests, isEmpty, reason: '桌面 OAuth 已移除，不再请求令牌端点');

      await auth.logout();
      expect(auth.sessionExpired.value, isFalse);
      expect(auth.isLoggedIn, isFalse);
    });
  });

  group('AuthProvider', () {
    test('会话缺用户名：启动时补齐用户名、改正昵称并重新加载媒体库', () async {
      // After signing in, older versions stored only someone else's display name
      // from profile/me, with an empty username
      await storage.auth.markDesktopSession();
      await seedWebSession();
      await storage.auth.setAccessToken('web-access');
      await storage.auth.setAccessTokenExpiry(
        DateTime.now().add(const Duration(hours: 1)).millisecondsSinceEpoch,
      );
      await storage.auth.setDisplayName('Someone Else');
      expect(storage.auth.isLoggedIn, isTrue);

      final provider = AuthProvider(webAuth());
      final reloaded = Completer<void>();
      provider.onSessionChanged = reloaded.complete;
      await reloaded.future.timeout(const Duration(seconds: 5));

      expect(provider.username, 'web-user');
      expect(provider.displayName, 'Web User');
    });

    test('错误翻译', () {
      expect(
        AuthProvider.describeError(const SocketException('x')),
        contains('网络'),
      );
      expect(
        AuthProvider.describeError(const SessionExpiredException()),
        contains('过期'),
      );
    });
  });

  group('平台 UA 与 js_sdk_data 对齐', () {
    test('按平台返回对应 UA 与 client-token 平台元数据', () {
      expect(
        SpotifyAuthConstants.webUserAgentForPlatform('windows'),
        contains('Windows NT 10.0'),
      );
      expect(
        SpotifyAuthConstants.webUserAgentForPlatform('macos'),
        contains('Macintosh; Intel Mac OS X'),
      );
      expect(
        SpotifyAuthConstants.webUserAgentForPlatform('linux'),
        contains('X11; Linux x86_64'),
      );
      expect(
        SpotifyAuthConstants.webUserAgentForPlatform('android'),
        contains('Android 14; Mobile'),
      );

      expect(
        SpotifyAuthConstants.podcastUserAgentForPlatform('windows'),
        isNot(contains('Chrome/')),
      );
      expect(
        SpotifyAuthConstants.podcastUserAgentForPlatform('macos'),
        contains('Macintosh'),
      );
      expect(
        SpotifyAuthConstants.podcastUserAgentForPlatform('linux'),
        contains('Linux'),
      );
      expect(
        SpotifyAuthConstants.podcastUserAgentForPlatform('android'),
        contains('Android'),
      );

      expect(SpotifyAuthConstants.jsSdkPlatformFor('windows'), (
        os: 'windows',
        osVersion: 'NT 10.0',
        deviceType: 'computer',
      ));
      expect(SpotifyAuthConstants.jsSdkPlatformFor('macos'), (
        os: 'osx',
        osVersion: '10.15.7',
        deviceType: 'computer',
      ));
      expect(SpotifyAuthConstants.jsSdkPlatformFor('linux'), (
        os: 'linux',
        osVersion: 'x86_64',
        deviceType: 'computer',
      ));
      expect(SpotifyAuthConstants.jsSdkPlatformFor('android'), (
        os: 'android',
        osVersion: '14',
        deviceType: 'smartphone',
      ));

      expect(
        SpotifyAuthConstants.webPlatformIdentifierFor('windows'),
        contains('windows'),
      );
      expect(
        SpotifyAuthConstants.webPlatformIdentifierFor('macos'),
        contains('osx'),
      );
      expect(
        SpotifyAuthConstants.webPlatformIdentifierFor('linux'),
        contains('linux'),
      );
      expect(
        SpotifyAuthConstants.webPlatformIdentifierFor('android'),
        contains('android'),
      );
    });

    test('清洗 Android WebView UA 去掉 wv 与 Version 标记', () {
      const raw =
          'Mozilla/5.0 (Linux; Android 15; Pixel 9; wv) AppleWebKit/537.36 (KHTML, like Gecko) Version/4.0 Chrome/134.0.6998.135 Mobile Safari/537.36';
      final cleaned = SpotifyAuthConstants.cleanAndroidWebViewUserAgent(raw);
      expect(cleaned, isNot(contains('; wv')));
      expect(cleaned, isNot(contains('Version/4.0')));
      expect(cleaned, contains('Chrome/134.0.6998.135 Mobile Safari/537.36'));
      expect(
        SpotifyAuthConstants.cleanAndroidWebViewUserAgent(''),
        SpotifyAuthConstants.androidWebUserAgent,
      );
      expect(
        SpotifyAuthConstants.cleanAndroidWebViewUserAgent(null),
        SpotifyAuthConstants.androidWebUserAgent,
      );
    });

    test('reads the Chrome major version of a WebView user agent', () {
      const car =
          'Mozilla/5.0 (Linux; Android 11; T8; wv) AppleWebKit/537.36 (KHTML, like Gecko) Version/4.0 Chrome/83.0.4103.120 Mobile Safari/537.36';
      expect(SpotifyAuthConstants.chromeMajorVersion(car), 83);
      expect(
        SpotifyAuthConstants.chromeMajorVersion(car)! <
            SpotifyAuthConstants.minLoginWebViewMajor,
        isTrue,
      );
      expect(
        SpotifyAuthConstants.chromeMajorVersion(
          SpotifyAuthConstants.androidWebUserAgent,
        ),
        131,
      );
      expect(SpotifyAuthConstants.chromeMajorVersion(null), isNull);
      expect(SpotifyAuthConstants.chromeMajorVersion('Mozilla/5.0'), isNull);
    });
  });
}
