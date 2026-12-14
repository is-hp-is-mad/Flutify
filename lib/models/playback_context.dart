import 'track.dart';

/// Type of the playback source; determines the caption at the top of the
/// full-screen player (see l10n/model_labels.dart).
enum PlaybackContextKind {
  playlist,
  album,
  artist,

  /// Liked Songs / library.
  collection,
  search,

  /// A single track (on-demand plays without a context, such as share links).
  track,

  /// Song radio / Spotify radio.
  radio,

  /// Autoplay after the list ends ("Recommended for you"), without a name.
  autoplay,
  podcast,

  /// Discovery feed.
  feed,

  /// The current track came from "Add to queue". Only used for the top bar
  /// display, never saved as playback state.
  queue,

  /// Fallback when the context of the remote device being controlled is
  /// unknown; [PlaybackContext.name] is the device name.
  device,
  none,
}

/// Current playback source (playlist / album / artist / search / library /
/// radio / podcast ...).
/// Corresponds to the `context` field of Spotify's player state, used for
/// "Playing from playlist" at the top of the full-screen player and "Next
/// from: ..." on the queue page (strings in l10n/model_labels.dart).
class PlaybackContext {
  final PlaybackContextKind kind;
  final String name;
  final String uri;

  /// The tracks were sorted by the order the user chose on the playlist page,
  /// which differs from the original order the server gets by expanding
  /// [uri].
  /// When playing via Connect this means sending the whole list instead (see
  /// `ConnectPlayRequest.from`), so the remote device / local player plays in
  /// this order.
  /// It only affects how playback is requested and does not count as a
  /// different source, so it is not part of [operator ==].
  final bool reordered;

  /// When sorted, how the official client spells this sort (Connect `play`'s
  /// `context.metadata["sorting.criteria"]`, e.g. `title,original_index`);
  /// empty for sorts that do not match an official spelling (including drag /
  /// custom order), in which case the remote plays in the order of the list
  /// sent.
  /// Like [reordered], not part of [operator ==].
  final String sortingCriteria;

  /// The list before sorting (the playlist's own order, the same track
  /// objects as the sorted queue), used to tag each row of a Connect play
  /// request with `original_index`. In memory only, not persisted; no tags
  /// when absent.
  final List<SpotifyTrack>? originalOrder;

  const PlaybackContext({
    required this.kind,
    this.name = '',
    this.uri = '',
    this.reordered = false,
    this.sortingCriteria = '',
    this.originalOrder,
  });

  /// Returns a copy with [reordered] set; when sorted, [sortingCriteria] and
  /// the pre-sort [originalOrder] can be passed along too.
  PlaybackContext withReordered(
    bool reordered, {
    String sortingCriteria = '',
    List<SpotifyTrack>? originalOrder,
  }) {
    final criteria = reordered ? sortingCriteria : '';
    final original = reordered ? originalOrder : null;
    if (reordered == this.reordered &&
        criteria == this.sortingCriteria &&
        identical(original, this.originalOrder)) {
      return this;
    }
    return PlaybackContext(
      kind: kind,
      name: name,
      uri: uri,
      reordered: reordered,
      sortingCriteria: criteria,
      originalOrder: original,
    );
  }

  /// Type name for persistence / logging.
  String get type => kind.name;

  /// Restores from the persisted type name; unknown types are inferred from
  /// the URI.
  factory PlaybackContext.fromType(
    String type, {
    String name = '',
    String uri = '',
    bool reordered = false,
    String sortingCriteria = '',
  }) {
    final kind = PlaybackContextKind.values
        .where((k) => k.name == type)
        .firstOrNull;
    if (kind == null) {
      return PlaybackContext.fromUri(
        uri,
        name: name,
      ).withReordered(reordered, sortingCriteria: sortingCriteria);
    }
    // Older versions saved podcasts as collection (shown as "Playing from
    // library" after restore): recognize podcasts again by URI
    if (kind == PlaybackContextKind.collection &&
        kindOfUri(uri) == PlaybackContextKind.podcast) {
      return PlaybackContext(
        kind: PlaybackContextKind.podcast,
        name: name,
        uri: uri,
        reordered: reordered,
        sortingCriteria: reordered ? sortingCriteria : '',
      );
    }
    return PlaybackContext(
      kind: kind,
      name: name,
      uri: uri,
      reordered: reordered,
      sortingCriteria: reordered ? sortingCriteria : '',
    );
  }

  /// Infers the type from the URI when that is all we know (Connect server
  /// contexts); [PlaybackContextKind.none] when unrecognized.
  factory PlaybackContext.fromUri(String uri, {String name = ''}) =>
      PlaybackContext(kind: kindOfUri(uri), name: name, uri: uri);

  /// Derived from the Connect player state, with the same priority as the
  /// official client:
  /// track provider (autoplay) -> context URI -> origin page (search).
  ///
  /// The name prefers the server's `context_description`, otherwise it is
  /// taken from the track info by type.
  factory PlaybackContext.fromPlayer({
    required String contextUri,
    String contextDescription = '',
    String provider = '',
    String viewUri = '',
    String featureIdentifier = '',
    String trackTitle = '',
    String albumTitle = '',
  }) {
    var kind = kindOfUri(contextUri);
    if (isAutoplayProvider(provider)) {
      return PlaybackContext.autoplay(uri: contextUri);
    } else if (kind == PlaybackContextKind.none &&
        (featureIdentifier == 'search' ||
            viewUri.startsWith('spotify:search'))) {
      kind = PlaybackContextKind.search;
    }
    if (kind == PlaybackContextKind.none) {
      return contextUri.isEmpty
          ? none
          : PlaybackContext(kind: kind, uri: contextUri);
    }
    final name = contextDescription.isNotEmpty
        ? contextDescription
        : switch (kind) {
            PlaybackContextKind.album => albumTitle,
            PlaybackContextKind.track => trackTitle,
            PlaybackContextKind.search => _searchQuery(
              contextUri.startsWith('spotify:search:') ? contextUri : viewUri,
            ),
            _ => '',
          };
    return PlaybackContext(kind: kind, name: name, uri: contextUri);
  }

  /// Tracks injected by autoplay: `autoplay`, plus the official
  /// recommendation feed `mft-lens/*` (except context switches / prefill).
  static bool isAutoplayProvider(String provider) =>
      provider == 'autoplay' ||
      (provider.startsWith('mft') &&
          !provider.contains('context_switch') &&
          !provider.contains('inject_filler_tracks'));

  static PlaybackContextKind kindOfUri(String uri) => switch (uri) {
    _ when uri.startsWith('spotify:album:') => PlaybackContextKind.album,
    _ when uri.startsWith('spotify:artist:') => PlaybackContextKind.artist,
    _ when uri.endsWith(':collection') || uri == 'spotify:collection:tracks' =>
      PlaybackContextKind.collection,
    _ when uri.startsWith('spotify:playlist:') || uri.contains(':playlist:') =>
      PlaybackContextKind.playlist,
    _
        when uri.startsWith('spotify:show:') ||
            uri.startsWith('spotify:episode:') =>
      PlaybackContextKind.podcast,
    _ when uri.startsWith('spotify:track:') => PlaybackContextKind.track,
    _
        when uri.startsWith('spotify:station:') ||
            uri.startsWith('spotify:radio:') =>
      PlaybackContextKind.radio,
    _ when uri.startsWith('spotify:search') => PlaybackContextKind.search,
    _ => PlaybackContextKind.none,
  };

  /// `spotify:search:lemon+yonezu` -> `lemon yonezu`.
  static String _searchQuery(String uri) {
    const prefix = 'spotify:search:';
    if (!uri.startsWith(prefix)) return '';
    final raw = uri.substring(prefix.length).replaceAll('+', ' ');
    try {
      return Uri.decodeComponent(raw);
    } on ArgumentError {
      return raw;
    }
  }

  static const none = PlaybackContext(kind: PlaybackContextKind.none);
  static const queue = PlaybackContext(kind: PlaybackContextKind.queue);

  const PlaybackContext.playlist(this.name, {this.uri = ''})
    : kind = PlaybackContextKind.playlist,
      reordered = false,
      sortingCriteria = '',
      originalOrder = null;
  const PlaybackContext.album(this.name, {this.uri = ''})
    : kind = PlaybackContextKind.album,
      reordered = false,
      sortingCriteria = '',
      originalOrder = null;
  const PlaybackContext.artist(this.name, {this.uri = ''})
    : kind = PlaybackContextKind.artist,
      reordered = false,
      sortingCriteria = '',
      originalOrder = null;
  const PlaybackContext.search(this.name)
    : kind = PlaybackContextKind.search,
      uri = 'spotify:search',
      reordered = false,
      sortingCriteria = '',
      originalOrder = null;
  const PlaybackContext.collection(this.name, {this.uri = ''})
    : kind = PlaybackContextKind.collection,
      reordered = false,
      sortingCriteria = '',
      originalOrder = null;
  const PlaybackContext.podcast(this.name, {this.uri = ''})
    : kind = PlaybackContextKind.podcast,
      reordered = false,
      sortingCriteria = '',
      originalOrder = null;
  const PlaybackContext.track(this.name, {this.uri = ''})
    : kind = PlaybackContextKind.track,
      reordered = false,
      sortingCriteria = '',
      originalOrder = null;

  /// Song radio: [name] is the seed track's name, [uri] is the radio
  /// playlist.
  const PlaybackContext.radio(this.name, {this.uri = ''})
    : kind = PlaybackContextKind.radio,
      reordered = false,
      sortingCriteria = '',
      originalOrder = null;

  /// Autoplay: [uri] is the radio playlist actually being played.
  const PlaybackContext.autoplay({this.uri = ''})
    : kind = PlaybackContextKind.autoplay,
      name = '',
      reordered = false,
      sortingCriteria = '',
      originalOrder = null;
  const PlaybackContext.feed()
    : kind = PlaybackContextKind.feed,
      name = '',
      uri = '',
      reordered = false,
      sortingCriteria = '',
      originalOrder = null;
  const PlaybackContext.device(this.name)
    : kind = PlaybackContextKind.device,
      uri = '',
      reordered = false,
      sortingCriteria = '',
      originalOrder = null;

  bool get isNone => kind == PlaybackContextKind.none;

  /// "Loose" sources: search results, queue, single track, discovery feed,
  /// recommendations, no source. None of them has a name that represents the
  /// whole run of tracks, so the second line of the top bar shows the current
  /// track instead, updated track by track; playlists / albums / artists
  /// still show the source name.
  bool get followsTrack => switch (kind) {
    PlaybackContextKind.search ||
    PlaybackContextKind.queue ||
    PlaybackContextKind.track ||
    PlaybackContextKind.feed ||
    PlaybackContextKind.autoplay ||
    PlaybackContextKind.none => true,
    _ => false,
  };

  PlaybackContext withName(String name) => name == this.name
      ? this
      : PlaybackContext(
          kind: kind,
          name: name,
          uri: uri,
          reordered: reordered,
          sortingCriteria: sortingCriteria,
          originalOrder: originalOrder,
        );

  @override
  bool operator ==(Object other) =>
      other is PlaybackContext &&
      other.kind == kind &&
      other.name == name &&
      other.uri == uri;

  @override
  int get hashCode => Object.hash(kind, name, uri);

  @override
  String toString() => 'PlaybackContext($type, $name, $uri)';
}
