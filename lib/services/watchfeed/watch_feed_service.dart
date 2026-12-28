import 'dart:convert';
import 'dart:typed_data';

import 'package:http/http.dart' as http;

import '../../core/constants/spotify_endpoints.dart';
import '../../core/rust_core.dart';
import '../../models/watch_feed.dart';
import '../../src/rust/api/backend.dart' as rust;
import '../auth/proto_codec.dart';
import '../pathfinder/pathfinder_client.dart';
import '../pathfinder/pathfinder_operations.dart';
import '../rust_backend_bridge.dart';
import 'watch_feed_decoder.dart';
import 'watch_feed_request_spec.dart';

/// Watch Feed API failure (including not signed in).
class WatchFeedException implements Exception {
  final String message;
  final int? statusCode;

  const WatchFeedException(this.message, [this.statusCode]);

  @override
  String toString() => 'WatchFeedException($statusCode): $message';
}

/// Data channel for the official vertical-swipe discovery feed (Watch Feed):
/// spclient protobuf APIs.
///
/// Session headers (Bearer, client-token, language) reuse the `_headers` of
/// [SpotifyApiService], so they follow its current identity (Web or Desktop).
/// The protobuf APIs must still declare the platform as Android: in testing,
/// the same Web token with `app-platform: WebPlayer` makes them return empty
/// content (204 / empty 200), while declaring Android returns full data.
/// Desktop tokens have not been tested here; they keep the only declaration
/// known to return content.
class WatchFeedService {
  final http.Client _client;
  final Future<Map<String, String>> Function() _headers;

  /// Whether requests may use the Rust session, decided per request: that
  /// session always carries Web credentials.
  final bool Function()? useRustSession;

  /// Response parsing (Rust in production; tests can inject a stand-in).
  final WatchFeedDecoder _decoder;

  WatchFeedService(
    this._client, {
    required this._headers,
    this.useRustSession,
    this._decoder = const RustWatchFeedDecoder(),
  });

  bool get _useRust => RustCore.ready && (useRustSession?.call() ?? false);

  /// Entity feeds and `watchFeedView` go through Pathfinder with the session's
  /// original headers, without changing the platform. Stateless, so it is
  /// built per request to follow [useRustSession].
  PathfinderClient get _pathfinder =>
      PathfinderClient(_client, headers: _headers, useRustBackend: _useRust);

  /// One page of an entity feed
  /// (`spotify:watch-feed:{artist|album|playlist}:<id>`); the official web
  /// player uses 25 items per page.
  Future<WatchFeedEntityPage> fetchEntityFeed(
    String feedUri, {
    int offset = 0,
    int limit = 25,
  }) async {
    try {
      final data = await _pathfinder.query(
        PathfinderOperation.watchFeedEntity,
        {'watchFeedUri': feedUri, 'limit': limit, 'offset': offset},
      );
      return await _decoder.entityFeed(data);
    } on PathfinderException catch (e) {
      throw WatchFeedException(e.message, e.statusCode);
    }
  }

  /// Declared Android client version (same as the package used for reverse
  /// engineering).
  static const String androidAppVersion = '9.2.0.26';

  Future<Map<String, String>> _protoHeaders() async {
    final session = await _headers();
    if (!session.keys.any((k) => k.toLowerCase() == 'authorization')) {
      throw const WatchFeedException('未登录');
    }
    // Strip the client identity headers from the session (key casing
    // varies) and replace them with the Android identity.
    const overridden = {
      'content-type',
      'accept',
      'app-platform',
      'spotify-app-version',
      'user-agent',
      'origin',
      'referer',
    };
    return {
      for (final e in session.entries)
        if (!overridden.contains(e.key.toLowerCase())) e.key: e.value,
      'content-type': 'application/protobuf',
      'accept': 'application/protobuf',
      'app-platform': 'Android',
      'spotify-app-version': androidAppVersion,
      'user-agent': 'Spotify/$androidAppVersion Android/34 (Pixel 8)',
    };
  }

  Uri _uri(String path, [Map<String, String>? query]) => Uri.parse(
    '${SpotifyEndpoints.defaultSpClientBase}/$path',
  ).replace(queryParameters: query);

  Future<Uint8List?> _get(String path, Map<String, String> query) async {
    final res = await _client.get(
      _uri(path, query),
      headers: await _protoHeaders(),
    );
    if (res.statusCode == 204) return null;
    if (res.statusCode != 200) {
      throw WatchFeedException('请求失败', res.statusCode);
    }
    return res.bodyBytes;
  }

  /// Search page "Discover something new": the WatchFeed section in the
  /// browse page; null if there is none.
  Future<WatchFeedShelf?> fetchBrowseShelf({String? timezone}) async {
    if (_useRust) {
      final proxy = await RustBackendBridge.proxyForUrl(
        '${SpotifyEndpoints.defaultSpClientBase}/browsita/v1/browse',
      );
      if (proxy != null) {
        final dto = await rust.rustFetchWatchFeedBrowseShelf(
          spclientBase: SpotifyEndpoints.defaultSpClientBase,
          timezone: timezone,
          proxy: proxy,
        );
        return dto == null
            ? null
            : RustBackendBridge.watchFeedShelfFromDto(dto);
      }
    }
    final body = await _get('browsita/v1/browse', {'timezone': ?timezone});
    return body == null ? null : _decoder.browseShelf(body);
  }

  /// Track-seeded entry card (`Explore <artist>`); null when the server has
  /// no content.
  Future<WatchFeedShelf?> fetchSeedShelf({
    required String trackUri,
    required String creatorUri,
    String contextUri = '',
  }) async {
    if (_useRust) {
      final proxy = await RustBackendBridge.proxyForUrl(
        '${SpotifyEndpoints.defaultSpClientBase}/watch-feed-entrypoints/v1/discovery-from-seed',
      );
      if (proxy != null) {
        final dto = await rust.rustFetchWatchFeedSeedShelf(
          spclientBase: SpotifyEndpoints.defaultSpClientBase,
          trackUri: trackUri,
          creatorUri: creatorUri,
          contextUri: contextUri,
          proxy: proxy,
        );
        return dto == null
            ? null
            : RustBackendBridge.watchFeedShelfFromDto(dto);
      }
    }
    final body = await _get('watch-feed-entrypoints/v1/discovery-from-seed', {
      'entityUri': trackUri,
      'creatorUri': creatorUri,
      'contextUri': contextUri,
      'isTablet': 'false',
    });
    return body == null ? null : _decoder.seedShelf(body);
  }

  /// open.spotify.com web `watchFeedView`: fetches one page of the discovery
  /// feed (#tags).
  Future<WatchFeedPage> fetchDiscoveryFeedView(
    String discoveryFeedUri, {
    String firstItemUri = '',
    int offset = 0,
    int limit = 40,
    List<String> previousItems = const [],
    String country = '',
  }) async {
    try {
      final data = await _pathfinder.query(PathfinderOperation.watchFeedView, {
        'homeEndUserIntegration': kDesktopEndUserIntegration,
        'sp_t': '',
        'country': country,
        'discoveryFeedUri': discoveryFeedUri,
        'uri': 'spotify:section:0JQ5DABRtFWApcy61XJEvU',
        'firstItemUri': offset == 0 ? firstItemUri : '',
        'offset': offset,
        'limit': limit,
        'previousItems': previousItems,
      });
      return await _decoder.discoveryFeedView(
        data,
        previousItems: previousItems,
      );
    } on PathfinderException catch (e) {
      throw WatchFeedException(e.message, e.statusCode);
    }
  }

  static ({int offset, List<String> previousItems})? _decodeWebCursor(
    Uint8List? pageToken,
  ) {
    if (pageToken == null || pageToken.isEmpty) return null;
    try {
      final text = utf8.decode(pageToken);
      if (!text.startsWith('web:')) return null;
      final json = jsonDecode(text.substring(4));
      if (json is! Map) return null;
      final offset = (json['offset'] as num?)?.toInt() ?? 0;
      final prev = [
        for (final v in (json['previousItems'] as List? ?? const []))
          if (v is String) v,
      ];
      return (offset: offset, previousItems: prev);
    } catch (_) {
      return null;
    }
  }

  /// Fetches one page of a feed. [feedUri] is `spotify:watch-feed:…`;
  /// [pageToken] is the previous page's nextPageToken.
  ///
  /// For `discovery-feed`, the open.spotify.com web `watchFeedView`
  /// Pathfinder query is tried first; on failure or no results it falls back
  /// to the spclient protobuf API.
  Future<WatchFeedPage> fetchFeed(
    String feedUri, {
    Uint8List? pageToken,
  }) async {
    final webCursor = _decodeWebCursor(pageToken);
    if (webCursor != null) {
      return fetchDiscoveryFeedView(
        feedUri,
        offset: webCursor.offset,
        previousItems: webCursor.previousItems,
      );
    }
    if (pageToken == null &&
        feedUri.startsWith('spotify:watch-feed:discovery-feed')) {
      try {
        final webPage = await fetchDiscoveryFeedView(feedUri);
        if (webPage.items.isNotEmpty) return webPage;
      } catch (_) {}
    }
    final spec = WatchFeedRequestSpec.fromUri(feedUri);
    if (spec == null) throw WatchFeedException('无法识别的 feed：$feedUri');
    if (_useRust) {
      final proxy = await RustBackendBridge.proxyForUrl(
        '${SpotifyEndpoints.defaultSpClientBase}/watch-feed-view/v1/feed',
      );
      if (proxy != null) {
        final dto = await rust.rustFetchWatchFeedProto(
          spclientBase: SpotifyEndpoints.defaultSpClientBase,
          feedId: spec.feedId,
          entityId: spec.entityId,
          parameters: [
            for (final e in spec.parameters.entries) (e.key, e.value),
          ],
          pageToken: pageToken,
          proxy: proxy,
        );
        return RustBackendBridge.watchFeedPageFromDto(dto);
      }
    }
    final res = await _client.post(
      _uri('watch-feed-view/v1/feed'),
      headers: await _protoHeaders(),
      body: encodeRequest(spec, pageToken: pageToken),
    );
    if (res.statusCode != 200) {
      throw WatchFeedException('请求失败', res.statusCode);
    }
    return _decoder.feed(res.bodyBytes);
  }

  /// WatchFeedRequest{1 feed_id, 2 entity_id, 99 map parameters,
  /// 101 pagination{1 token}}.
  static Uint8List encodeRequest(
    WatchFeedRequestSpec spec, {
    Uint8List? pageToken,
  }) {
    final writer = ProtoWriter()..string(1, spec.feedId);
    final entity = spec.entityId;
    if (entity != null && entity.isNotEmpty) writer.string(2, entity);
    for (final e in spec.parameters.entries) {
      writer.message(
        99,
        ProtoWriter()
          ..string(1, e.key)
          ..string(2, e.value),
      );
    }
    if (pageToken != null && pageToken.isNotEmpty) {
      writer.message(101, ProtoWriter()..bytes(1, pageToken));
    }
    return writer.toBytes();
  }
}
