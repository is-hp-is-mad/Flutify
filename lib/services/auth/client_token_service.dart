import 'dart:convert';

import 'package:http/http.dart' as http;

import 'auth_constants.dart';
import 'client_profile.dart';

/// Dart implementation for requesting a web player client-token
/// (`clienttoken.spotify.com/v1/clienttoken`).
///
/// In production the Rust session core requests it (see
/// `RustSessionTokenSource`); this is only used for custom gateways, when the
/// Rust transport fails, or in unit tests (where the Rust core is not
/// loaded).
///
/// client-token and access_token are two separate tokens: the former is
/// device/client state, and spclient internal APIs generally require it.
class ClientTokenService {
  final http.Client _client;

  ClientTokenService(this._client);

  /// Requests as the web player (matching the open.spotify.com frontend):
  /// JSON body
  /// `{client_data:{client_version, client_id, js_sdk_data:{…}}}`, and the
  /// response's `granted_token` is used. The web frontend does not handle
  /// challenges and neither do we: no token means failure (throws
  /// [StateError]).
  Future<GrantedClientToken> request(String deviceId) async {
    const profile = SpotifyClientProfile.web;
    final res = await _client.post(
      Uri.parse(SpotifyAuthConstants.clientTokenEndpoint),
      headers: {
        'Accept': 'application/json',
        'Content-Type': 'application/json',
        'User-Agent': profile.userAgent,
      },
      body: jsonEncode({
        'client_data': {
          'client_version': profile.clientVersion,
          'client_id': profile.clientId,
          'js_sdk_data': profile.jsSdkData(deviceId),
        },
      }),
    );
    if (res.statusCode != 200) {
      throw StateError('client-token HTTP ${res.statusCode}');
    }
    return GrantedClientToken.fromJson(jsonDecode(utf8.decode(res.bodyBytes)));
  }
}

/// A successfully obtained client-token and its validity period.
class GrantedClientToken {
  final String token;
  final int expiresAfterSeconds;
  final int refreshAfterSeconds;

  GrantedClientToken({
    required this.token,
    required this.expiresAfterSeconds,
    required this.refreshAfterSeconds,
  });

  /// Parses a `ClientTokenResponse` in its JSON form; throws [StateError]
  /// when no token was granted.
  factory GrantedClientToken.fromJson(Object? body) {
    final granted = body is Map ? body['granted_token'] : null;
    final token = granted is Map ? granted['token'] : null;
    if (token is! String || token.isEmpty) {
      throw StateError(
        'Requesting the client token failed: no token returned (${body is Map ? body['response_type'] : 'invalid'})',
      );
    }
    int seconds(Object? v, int fallback) => v is num ? v.toInt() : fallback;
    final refreshAfter = seconds(granted['refresh_after_seconds'], 1209600);
    return GrantedClientToken(
      token: token,
      expiresAfterSeconds: seconds(
        granted['expires_after_seconds'],
        refreshAfter,
      ),
      refreshAfterSeconds: refreshAfter,
    );
  }

  /// Expiry timestamp (milliseconds).
  int expiryEpochMs(DateTime now) =>
      now.add(Duration(seconds: expiresAfterSeconds)).millisecondsSinceEpoch;
}
