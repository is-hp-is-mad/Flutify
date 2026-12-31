import 'package:http/http.dart' as http;

import '../network/http2_client.dart';
import '../storage/auth_session_store.dart';
import 'server_clock.dart';

/// Observes account-authenticated Spotify HTTP responses only. CDN URLs,
/// anonymous certificate requests and third-party services cannot log out an
/// account. Does not alter TLS, redirects, headers, or response bodies.
///
/// Direct Spotify API requests go through Rust HTTP/2 via [Http2Client] (one
/// multiplexed connection); all other requests (including gateways /
/// proxies, CDNs, and tests without the Rust core loaded) are passed to
/// [client] unchanged.
class SessionHttpClient extends http.BaseClient {
  SessionHttpClient(this.auth, http.Client client)
    : _client = client is Http2Client ? client : Http2Client(client);

  final AuthSessionStore auth;
  final http.Client _client;

  static const Duration _desktopExpiryGap = Duration(seconds: 15);
  DateTime? _desktopExpiredAt;
  DateTime? _playPlayExpiredAt;

  @override
  Future<http.StreamedResponse> send(http.BaseRequest request) async {
    final epoch = auth.sessionEpoch;
    final accountRequest = _isAccountRequest(request);
    final playPlayRequest = !accountRequest && _isPlayPlayRequest(request);
    final response = await _client.send(request);
    if (response.statusCode == 401 && playPlayRequest) {
      // Optional Desktop OAuth grant inside a Web session: never sign out the
      // Web session, only mark the Desktop access token expired so the next
      // call forces a DPoP refresh.
      final now = DateTime.now();
      final last = _playPlayExpiredAt;
      if (last == null || now.difference(last) > _desktopExpiryGap) {
        _playPlayExpiredAt = now;
        await auth.expirePlayPlayAccessToken(epoch);
      }
      return response;
    }
    if (response.statusCode == 401 && accountRequest) {
      if (auth.isDesktopSession) {
        // Only the refresh token decides whether a Desktop session is over
        // (see SpotifyAuthService): some endpoints take web tokens only and
        // must not sign the user out. A burst of 401s mints one new token.
        final now = DateTime.now();
        final last = _desktopExpiredAt;
        if (last == null || now.difference(last) > _desktopExpiryGap) {
          _desktopExpiredAt = now;
          await auth.expireAccessTokens(epoch);
        }
      } else if (!_isTokenRequest(request) && _deviceClockIsOff(response)) {
        // With the device clock far off, the token was most likely used past
        // its real expiry: mint a new one instead of signing out. A 401 from
        // the token endpoint itself still means the sign-in was revoked.
        await auth.expireAccessTokens(epoch);
      } else {
        await auth.invalidateSession(epoch);
      }
    }
    return response;
  }

  /// Compares the response's `Date` header with the device clock (roughly,
  /// see [clockOffsetMs]).
  static bool _deviceClockIsOff(http.BaseResponse response) {
    final serverMs = httpDateMs(response.headers['date']);
    if (serverMs == null) return false;
    return clockOffsetMs(serverMs, DateTime.now().millisecondsSinceEpoch) != 0;
  }

  static bool _isTokenRequest(http.BaseRequest request) {
    final uri = request.url;
    return (uri.host == 'open.spotify.com' ||
            uri.host == 'accounts.spotify.com') &&
        uri.path == '/api/token';
  }

  bool _isAccountRequest(http.BaseRequest request) {
    final uri = request.url;
    if (uri.scheme != 'https' ||
        !(uri.host == 'spotify.com' || uri.host.endsWith('.spotify.com'))) {
      return false;
    }
    String header(String name) =>
        request.headers.entries
            .where((e) => e.key.toLowerCase() == name)
            .map((e) => e.value)
            .firstOrNull ??
        '';
    final authorization = header('authorization');
    if ([
      auth.accessToken,
      auth.webAccessToken,
    ].any((token) => token.isNotEmpty && authorization == 'Bearer $token')) {
      return true;
    }
    if (auth.spDc.isNotEmpty &&
        header(
          'cookie',
        ).split(';').any((cookie) => cookie.trim() == 'sp_dc=${auth.spDc}')) {
      return true;
    }
    return uri.host == 'accounts.spotify.com' &&
        uri.path == '/api/token' &&
        request.method == 'POST';
  }

  bool _isPlayPlayRequest(http.BaseRequest request) {
    final token = auth.playPlayAccessToken;
    if (token.isEmpty) return false;
    final uri = request.url;
    if (uri.scheme != 'https' ||
        !(uri.host == 'spotify.com' || uri.host.endsWith('.spotify.com'))) {
      return false;
    }
    final authorization =
        request.headers.entries
            .where((e) => e.key.toLowerCase() == 'authorization')
            .map((e) => e.value)
            .firstOrNull ??
        '';
    return authorization == 'Bearer $token';
  }

  @override
  void close() => _client.close();
}
