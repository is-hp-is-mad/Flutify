import '../../../../models/watch_feed.dart';
import '../../../../services/spotify_api_service.dart';

/// Window size classes (see the official `--size` variable: ≤ 800 small, ≤ 1050
/// medium, > 1050 large).
enum DesktopWatchFeedSize { small, medium, large }

/// Data source: entity feeds page by offset, #tag feeds page by token.
abstract class DesktopWatchFeedSource {
  bool get hasMore;
  Future<List<WatchFeedItem>> next();
}

class EntityWatchFeedSource implements DesktopWatchFeedSource {
  EntityWatchFeedSource(this.api, this.uri, WatchFeedEntityPage? first) {
    if (first != null) _pending = first;
  }

  final SpotifyApiService api;
  final String uri;
  WatchFeedEntityPage? _pending;
  int? _nextOffset = 0;
  int _loaded = 0;

  /// Official behavior: keep loading only while no more than 50 items have been
  /// loaded and the server has another page.
  @override
  bool get hasMore => _nextOffset != null && _loaded <= 50;

  @override
  Future<List<WatchFeedItem>> next() async {
    final page =
        _pending ??
        await api.watchFeed.fetchEntityFeed(uri, offset: _nextOffset ?? 0);
    _pending = null;
    _nextOffset = page.nextOffset;
    _loaded += page.items.length;
    return page.items;
  }
}

class DiscoveryWatchFeedSource implements DesktopWatchFeedSource {
  DiscoveryWatchFeedSource(this.api, this.uri);

  final SpotifyApiService api;
  final String uri;
  bool _started = false;
  dynamic _token;

  @override
  bool get hasMore => !_started || _token != null;

  @override
  Future<List<WatchFeedItem>> next() async {
    final page = await api.watchFeed.fetchFeed(uri, pageToken: _token);
    _started = true;
    _token = page.nextPageToken;
    return page.items;
  }
}
