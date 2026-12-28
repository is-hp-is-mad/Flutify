import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;

import '../../models/playlist.dart';
import '../auth/auth_constants.dart';
import '../network/http2_client.dart';

/// Finds out whether a playlist can be read by someone who isn't signed in.
///
/// It loads the playlist's embed page on open.spotify.com, the one websites
/// show in a frame. No cookie and no token is sent, and the answer comes from
/// the page's own data:
/// - the playlist is there: public;
/// - "page not found": private or deleted. Spotify answers both the same way.
///
/// The page lists at most 100 tracks, so it only settles this one question;
/// the tracks are still read with an account.
class PublicPlaylistChecker {
  /// [client] is only for tests. It must never be a client that adds the
  /// signed-in account's credentials.
  PublicPlaylistChecker({http.Client? client})
    : _client = client ?? appHttpClient();

  final http.Client _client;

  static const Duration timeout = Duration(seconds: 15);

  static Uri pageOf(String playlistId) =>
      Uri.https('open.spotify.com', '/embed/playlist/$playlistId');

  /// true: public; false: not public; null: no clear answer (offline, rate
  /// limited, a page that can't be understood), so the previous result still
  /// stands.
  Future<bool?> isPublic(String playlistId) async {
    if (!SpotifyPlaylist(id: playlistId, name: '').hasSpotifyId) return null;
    try {
      final res = await _client
          .get(
            pageOf(playlistId),
            headers: {
              'User-Agent': SpotifyAuthConstants.webUserAgent,
              'Accept': 'text/html',
            },
          )
          .timeout(timeout);
      return parse(
        playlistId,
        utf8.decode(res.bodyBytes, allowMalformed: true),
      );
    } catch (_) {
      return null;
    }
  }

  static final RegExp _pageData = RegExp(
    r'<script id="__NEXT_DATA__"[^>]*>(.*?)</script>',
    dotAll: true,
  );

  /// Reads the answer from the page. The HTTP status isn't used: a missing
  /// playlist also comes with 200, and a 404 or 403 may just as well come from
  /// a proxy on the way.
  @visibleForTesting
  static bool? parse(String playlistId, String html) {
    final source = _pageData.firstMatch(html)?.group(1);
    if (source == null) return null;
    final Object? page;
    try {
      page = jsonDecode(source);
    } on FormatException {
      return null;
    }
    final props = _at(page, const ['props', 'pageProps']);
    final uri = _at(props, const ['state', 'data', 'entity', 'uri']);
    if (uri == 'spotify:playlist:$playlistId') return true;
    return switch (_at(props, const ['status'])) {
      403 || 404 || 410 => false,
      _ => null,
    };
  }

  static Object? _at(Object? value, List<String> path) {
    var current = value;
    for (final key in path) {
      if (current is! Map<String, dynamic>) return null;
      current = current[key];
    }
    return current;
  }
}
