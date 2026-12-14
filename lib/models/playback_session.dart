import 'playback_context.dart';
import 'playback_state.dart';
import 'track.dart';

/// The last playback session (restores the mini player / playback bar, queue
/// and position after a restart).
///
/// Only a window around the current track in play order is saved
/// ([maxBefore] tracks before + [maxAfter] tracks after), so huge playlists do
/// not write thousands of tracks to the file; after restore, playback
/// continues in the saved play order.
class PlaybackSession {
  /// Max tracks kept before the current one (so "Previous" works).
  static const int maxBefore = 20;

  /// Max tracks kept after the current one.
  static const int maxAfter = 200;

  /// Max tracks kept from the user's manually added queue.
  static const int maxUserQueue = 100;

  /// Context tracks in play order (already trimmed by [maxBefore] /
  /// [maxAfter]).
  final List<SpotifyTrack> tracks;

  /// Index of the context play position in [tracks] ("Up next" starts after
  /// it).
  /// When the current track came from the user queue, this is the last
  /// context track played, which differs from [current].
  final int index;

  /// The current track.
  final SpotifyTrack current;

  final List<SpotifyTrack> userQueue;
  final PlaybackContext context;

  /// [current] was taken from the user queue to play (the top bar shows
  /// "Playing from queue").
  final bool currentFromQueue;
  final Duration position;
  final bool shuffle;
  final SpotifyRepeatMode repeatMode;

  const PlaybackSession({
    required this.tracks,
    required this.index,
    required this.current,
    this.userQueue = const [],
    this.context = PlaybackContext.none,
    this.currentFromQueue = false,
    this.position = Duration.zero,
    this.shuffle = false,
    this.repeatMode = SpotifyRepeatMode.off,
  });

  Map<String, dynamic> toJson() => {
    'v': 1,
    'tracks': [for (final t in tracks) t.toJson()],
    'index': index,
    'current': current.toJson(),
    'queue': [for (final t in userQueue) t.toJson()],
    'context': {
      'type': context.type,
      'name': context.name,
      'uri': context.uri,
      // Sorted list: still send the whole list when handing off to Connect
      // after a restart, so the remote does not expand it in the playlist's
      // original order
      if (context.reordered) 'reordered': true,
      if (context.sortingCriteria.isNotEmpty)
        'sorting_criteria': context.sortingCriteria,
    },
    if (currentFromQueue) 'current_from_queue': true,
    'position_ms': position.inMilliseconds,
    'shuffle': shuffle,
    'repeat': repeatMode.name,
  };

  /// Returns null when parsing fails (old format / corrupted file); the
  /// caller treats that as "no previous session".
  static PlaybackSession? fromJson(Object? json) {
    if (json is! Map) return null;
    try {
      List<SpotifyTrack> trackList(Object? raw) => [
        for (final item in (raw as List?) ?? const [])
          if (item is Map) SpotifyTrack.fromJson(item.cast<String, dynamic>()),
      ];
      final current = json['current'];
      if (current is! Map) return null;
      final track = SpotifyTrack.fromJson(current.cast<String, dynamic>());
      if (track.id.isEmpty) return null;
      final tracks = trackList(json['tracks']);
      final rawIndex = (json['index'] as num?)?.toInt() ?? 0;
      final index = tracks.isEmpty ? 0 : rawIndex.clamp(0, tracks.length - 1);
      final ctx = json['context'];
      return PlaybackSession(
        tracks: tracks,
        index: index,
        current: track,
        userQueue: trackList(json['queue']),
        context: ctx is Map
            ? PlaybackContext.fromType(
                ctx['type'] as String? ?? 'none',
                name: ctx['name'] as String? ?? '',
                uri: ctx['uri'] as String? ?? '',
                reordered: ctx['reordered'] == true,
                sortingCriteria: ctx['sorting_criteria'] as String? ?? '',
              )
            : PlaybackContext.none,
        currentFromQueue: json['current_from_queue'] == true,
        position: Duration(
          milliseconds: ((json['position_ms'] as num?)?.toInt() ?? 0).clamp(
            0,
            1 << 31,
          ),
        ),
        shuffle: json['shuffle'] == true,
        repeatMode: SpotifyRepeatMode.values.firstWhere(
          (m) => m.name == json['repeat'],
          orElse: () => SpotifyRepeatMode.off,
        ),
      );
    } catch (_) {
      return null;
    }
  }
}
