import '../../models/playback_context.dart';
import '../../models/track.dart';

/// A single "play" request sent to a Connect remote device (mirrors the
/// arguments of [ConnectService.play]).
///
/// Three shapes:
/// - Only [contextUri]: the remote device expands the context itself
///   (playlist / album / artist / liked songs), starting at [trackUri];
/// - Only [trackUris]: plays an ad-hoc list (search results, single tracks
///   and other cases without a Spotify context), starting at [trackIndex];
/// - Both: a playlist the user has reordered; the remote plays in the order
///   of [trackUris], and the context is still that playlist.
class ConnectPlayRequest {
  final String contextUri;
  final List<String> trackUris;
  final String? trackUri;
  final int? trackIndex;

  /// Sort order sent along with [contextUri] (the official
  /// `sorting.criteria`); an empty string means it is omitted.
  final String sortingCriteria;

  /// Matches [trackUris] one to one: each row's position in the playlist's
  /// own order (the official `original_index`), or null when unknown.
  final List<int?> originalIndexes;

  const ConnectPlayRequest({
    this.contextUri = '',
    this.trackUris = const [],
    this.trackUri,
    this.trackIndex,
    this.sortingCriteria = '',
    this.originalIndexes = const [],
  });

  /// The local "Liked Songs" URI (see LibraryProvider.likedSongsUri); remote
  /// devices only accept the per-username form.
  static const _likedSongsUri = 'spotify:collection:tracks';

  /// Context prefixes that a remote device can expand directly.
  static const _contextPrefixes = [
    'spotify:playlist:',
    'spotify:album:',
    'spotify:artist:',
  ];

  /// Builds the remote request from local playback arguments: a null [start]
  /// means playing the whole context from the beginning (the big play button
  /// on a detail page).
  ///
  /// [shuffle]: whether shuffle is currently on. For a list the user has
  /// reordered ([PlaybackContext.reordered]) with shuffle off, we follow the
  /// official client and send the playlist URI together with the whole sorted
  /// list: the remote plays in list order while still knowing which playlist
  /// is playing. When the sort matches an official one we also send
  /// `sorting.criteria`, and when the pre-sort order is known each row gets
  /// `original_index`. With shuffle on the order doesn't matter, so the
  /// remote still expands the context itself.
  ///
  /// Returns null when this playback can't be handed to a remote device (the
  /// starting track has no Spotify URI, e.g. a local file) and should play on
  /// this device.
  static ConnectPlayRequest? from({
    required PlaybackContext context,
    required List<SpotifyTrack> tracks,
    SpotifyTrack? start,
    required String username,
    bool shuffle = false,
  }) {
    final startUri = start == null ? null : _uriOf(start);
    if (start != null && startUri == null) return null;

    var contextUri = context.uri;
    if (contextUri == _likedSongsUri) {
      contextUri = username.isEmpty ? '' : 'spotify:user:$username:collection';
    }
    final keepOrder = context.reordered && !shuffle;
    final expandable =
        _contextPrefixes.any(contextUri.startsWith) ||
        contextUri.endsWith(':collection');
    if (!keepOrder && expandable) {
      return ConnectPlayRequest(contextUri: contextUri, trackUri: startUri);
    }

    // Send the whole list (skipping local files and other tracks without a
    // URI)
    final original = keepOrder ? context.originalOrder : null;
    final positions = Map<SpotifyTrack, int>.identity();
    if (original != null) {
      for (var i = 0; i < original.length; i++) {
        positions.putIfAbsent(original[i], () => i);
      }
    }
    var uris = <String>[];
    var indexes = <int?>[];
    for (final t in tracks) {
      final uri = _uriOf(t);
      if (uri == null) continue;
      uris.add(uri);
      indexes.add(positions[t]);
    }
    if (startUri != null && !uris.contains(startUri)) {
      uris = [startUri, ...uris];
      indexes = [null, ...indexes];
    }
    if (uris.isEmpty) return null;
    // Send the whole list so the remote can play it through in the sorted
    // order; if the server says it's too large, ConnectService.play falls
    // back to a slice.
    final index = startUri == null ? null : uris.indexOf(startUri);
    final sorted = keepOrder && expandable;
    return ConnectPlayRequest(
      contextUri: sorted ? contextUri : '',
      trackUris: uris,
      trackUri: startUri,
      trackIndex: index,
      sortingCriteria: sorted ? context.sortingCriteria : '',
      originalIndexes: sorted && indexes.any((i) => i != null)
          ? indexes
          : const [],
    );
  }

  /// Spotify URI of a track / episode; null for local files and others that
  /// can't be played remotely.
  static String? _uriOf(SpotifyTrack track) {
    final uri = track.uri.isNotEmpty
        ? track.uri
        : (track.id.isEmpty ? '' : 'spotify:track:${track.id}');
    return uri.startsWith('spotify:track:') ||
            uri.startsWith('spotify:episode:')
        ? uri
        : null;
  }
}
