import 'package:http/http.dart' as http;

import '../network/http2_client.dart';
import '../storage/auth_session_store.dart';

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

  @override
  Future<http.StreamedResponse> send(http.BaseRequest request) async {
    final epoch = auth.sessionEpoch;
    final accountRequest = _isAccountRequest(request);
    final response = await _client.send(request);
    if (response.statusCode == 401 && accountRequest) {
      await auth.invalidateSession(epoch);
    }
    return response;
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

  @override
  void close() => _client.close();
}
