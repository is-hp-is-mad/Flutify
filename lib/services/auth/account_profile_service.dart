import 'dart:convert';

import 'package:http/http.dart' as http;

import '../../core/constants/spotify_endpoints.dart';
import '../pathfinder/pathfinder_client.dart';
import '../pathfinder/pathfinder_operations.dart';
import 'client_profile.dart';

/// Fetches account display info (display name + avatar) after sign-in.
///
/// - Prefers the internal profile API
///   `user-profile-view/v3/profile/{username}` ([fetchProfileView]).
/// - On failure, falls back to the public Web API `GET /v1/me` ([fetchMe]);
///   the desktop client_id is often rate-limited, so it is only a fallback.
class AccountProfileService {
  final http.Client _client;

  AccountProfileService(this._client);

  /// Web player Pathfinder `profileAttributes`: fetches the username, display
  /// name and avatar in one request. Does not depend on the TCP AP and is not
  /// affected by the public `/v1/me` 429 rate limit. Returns null on failure.
  Future<AccountProfile?> fetchProfileAttributes({
    required String accessToken,
    required String clientToken,
    SpotifyClientProfile profile = SpotifyClientProfile.web,
  }) async {
    try {
      final res = await _client.post(
        Uri.parse(PathfinderClient.endpoint),
        headers: {
          'Authorization': 'Bearer $accessToken',
          if (clientToken.isNotEmpty) 'client-token': clientToken,
          'Content-Type': 'application/json;charset=UTF-8',
          'Accept': 'application/json',
          'User-Agent': profile.userAgent,
          ...profile.headers,
        },
        body: jsonEncode({
          'variables': const <String, Object?>{},
          'operationName': PathfinderOperation.profileAttributes.name,
          'extensions': {
            'persistedQuery': {
              'version': 1,
              'sha256Hash': PathfinderOperation.profileAttributes.sha256Hash,
            },
          },
        }),
      );
      if (res.statusCode != 200) return null;
      final json =
          jsonDecode(utf8.decode(res.bodyBytes)) as Map<String, dynamic>;
      final data = json['data'];
      final me = data is Map<String, dynamic> ? data['me'] : null;
      final p = me is Map<String, dynamic> ? me['profile'] : null;
      if (p is! Map<String, dynamic>) return null;
      final username = (p['username'] as String? ?? '').trim();
      final name = (p['name'] as String? ?? '').trim();
      final avatar = p['avatar'];
      final sources = avatar is Map<String, dynamic>
          ? (avatar['sources'] as List?)
                ?.whereType<Map<String, dynamic>>()
                .toList()
          : null;
      if (sources != null && sources.length > 1) {
        sources.sort(
          (a, b) =>
              ((b['width'] as num?) ?? 0).compareTo((a['width'] as num?) ?? 0),
        );
      }
      final avatarUrl = sources == null || sources.isEmpty
          ? ''
          : sources.first['url'] as String? ?? '';
      if (username.isEmpty && name.isEmpty) return null;
      return AccountProfile(
        id: username,
        displayName: name.isNotEmpty ? name : username,
        avatarUrl: avatarUrl,
      );
    } catch (_) {
      return null;
    }
  }

  /// Internal profile API (used by desktop sessions).
  ///
  /// The desktop client_id is shared by many clients, so the public Web API
  /// is rate-limited with 429 all the time; the internal API is unaffected.
  /// Note: the path must contain the real username; `profile/me` is treated
  /// as a different account whose username is "me".
  Future<AccountProfile?> fetchProfileView({
    required String username,
    required String accessToken,
    required String clientToken,
    SpotifyClientProfile profile = SpotifyClientProfile.web,
  }) async {
    if (username.isEmpty) return null;
    try {
      final res = await _client.get(
        Uri.parse(
          '${SpotifyEndpoints.defaultSpClientBase}/user-profile-view/v3/profile/'
          '${Uri.encodeComponent(username)}?playlist_limit=0&artist_limit=0',
        ),
        headers: {
          'Authorization': 'Bearer $accessToken',
          if (clientToken.isNotEmpty) 'client-token': clientToken,
          'Accept': 'application/json',
          'User-Agent': profile.userAgent,
          ...profile.headers,
        },
      );
      if (res.statusCode != 200) return null;
      final json =
          jsonDecode(utf8.decode(res.bodyBytes)) as Map<String, dynamic>;
      final name = (json['name'] as String? ?? '').trim();
      if (name.isEmpty) return null;
      return AccountProfile(
        displayName: name,
        avatarUrl: json['image_url'] as String? ?? '',
      );
    } catch (_) {
      return null;
    }
  }

  /// Public `/v1/me`: the id in the response is the username, which can fill
  /// in the username when the AP is unreachable. Returns null on failure.
  Future<AccountProfile?> fetchMe(
    String accessToken, {
    SpotifyClientProfile profile = SpotifyClientProfile.web,
  }) async {
    try {
      final res = await _client.get(
        Uri.parse(
          '${SpotifyEndpoints.defaultWebApiBase}${SpotifyEndpoints.me}',
        ),
        headers: {
          'Authorization': 'Bearer $accessToken',
          'Accept': 'application/json',
          'User-Agent': profile.userAgent,
        },
      );
      if (res.statusCode != 200) return null;
      final json =
          jsonDecode(utf8.decode(res.bodyBytes)) as Map<String, dynamic>;
      final images =
          (json['images'] as List?)
              ?.whereType<Map<String, dynamic>>()
              .toList() ??
          const [];
      images.sort(
        (a, b) =>
            ((b['width'] as num?) ?? 0).compareTo((a['width'] as num?) ?? 0),
      );
      return AccountProfile(
        id: json['id'] as String? ?? '',
        email: (json['email'] as String? ?? '').trim(),
        displayName:
            (json['display_name'] as String?)?.trim().isNotEmpty == true
            ? json['display_name'] as String
            : json['id'] as String? ?? '',
        avatarUrl: images.isEmpty ? '' : images.first['url'] as String? ?? '',
      );
    } catch (_) {
      return null;
    }
  }
}

/// Account display info.
class AccountProfile {
  /// User ID (only returned by /v1/me; can serve as the username).
  final String id;
  final String email;
  final String displayName;
  final String avatarUrl;

  const AccountProfile({
    this.id = '',
    this.email = '',
    required this.displayName,
    required this.avatarUrl,
  });
}
