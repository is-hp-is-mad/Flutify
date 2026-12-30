import 'device_player_state.dart';
import 'player_command.dart';

/// A context with all its tracks looked up.
class ResolvedContext {
  final String uri;
  final String name;
  final List<DeviceTrack> tracks;

  const ResolvedContext({
    required this.uri,
    this.name = '',
    this.tracks = const [],
  });
}

/// Turns a context URI (playlist, album, artist, liked songs, …) into its list
/// of tracks through spclient's `context-resolve`, following its pages.
class ContextResolver {
  /// GETs a spclient path and returns the decoded JSON.
  final Future<Object?> Function(String path) getJson;

  const ContextResolver(this.getJson);

  /// More than this is not needed to play on for days, and every page is one
  /// more request.
  static const int maxTracks = 5000;
  static const int _maxPages = 60;

  Future<ResolvedContext> resolve(String uri) async {
    final json = await getJson('/context-resolve/v1/$uri');
    if (json is! Map) throw const FormatException('Invalid context');
    final tracks = <DeviceTrack>[];
    var requests = 0;

    Future<void> follow(Object? url) async {
      var path = _pathOf(url);
      while (path != null && tracks.length < maxTracks) {
        if (++requests > _maxPages) return;
        final page = await getJson(path);
        if (page is! Map) return;
        tracks.addAll(tracksFromJson(page['tracks']));
        path = _pathOf(page['next_page_url'] ?? page['nextPageUrl']);
      }
    }

    final pages = json['pages'];
    if (pages is List) {
      for (final page in pages.whereType<Map<Object?, Object?>>()) {
        final loaded = tracksFromJson(page['tracks']);
        tracks.addAll(loaded);
        // A page is either here already or only named by its URL
        if (loaded.isEmpty) await follow(page['page_url'] ?? page['pageUrl']);
        await follow(page['next_page_url'] ?? page['nextPageUrl']);
      }
    }
    final metadata = json['metadata'];
    return ResolvedContext(
      uri: json['uri'] as String? ?? uri,
      name: metadata is Map ? '${metadata['context_description'] ?? ''}' : '',
      tracks: [
        for (final track in tracks.take(maxTracks))
          if (_isPlayable(track.uri)) track,
      ],
    );
  }

  static bool _isPlayable(String uri) =>
      uri.startsWith('spotify:track:') || uri.startsWith('spotify:episode:');

  /// `hm://artistplaycontext/v1/…` names a path on spclient. Anything else is
  /// not followed.
  static String? _pathOf(Object? url) {
    const scheme = 'hm:/';
    return url is String && url.startsWith('hm://') && url.length > 5
        ? url.substring(scheme.length)
        : null;
  }
}
