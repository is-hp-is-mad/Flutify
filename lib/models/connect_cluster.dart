/// Account-level Spotify Connect state (cluster): all online devices under
/// the same account + the current playback state.
///
/// It comes from two places with the same (JSON) structure:
/// - the response body of registering the observer
///   `PUT connect-state/v1/devices/hobs_{id}` itself;
/// - `payloads[0].cluster` of the dealer push
///   `hm://connect-state/v1/cluster`.
/// 64-bit integers (timestamps, progress, durations) are strings in the JSON
/// and are all parsed with [_int].
library;

import 'playback_context.dart';

/// Connect device type (the server's `device_type` enum name).
enum ConnectDeviceType {
  computer,
  smartphone,
  tablet,
  speaker,
  tv,
  castAudio,
  castVideo,
  automobile,
  gameConsole,
  smartWatch,
  unknown;

  static ConnectDeviceType parse(String? raw) => switch (raw) {
    'COMPUTER' => computer,
    'SMARTPHONE' => smartphone,
    'TABLET' => tablet,
    'SPEAKER' || 'AVR' || 'STB' || 'AUDIO_DONGLE' => speaker,
    'TV' => tv,
    'CAST_AUDIO' => castAudio,
    'CAST_VIDEO' => castVideo,
    'AUTOMOBILE' => automobile,
    'GAME_CONSOLE' => gameConsole,
    'SMARTWATCH' => smartWatch,
    _ => unknown,
  };
}

/// A Connect device.
class ConnectDevice {
  final String id;
  final String name;
  final ConnectDeviceType type;

  /// Volume 0 - 1 (0 - 65535 on the server).
  final double volume;

  /// Number of volume steps; 0 means the device does not allow remote volume
  /// control.
  final int volumeSteps;

  /// Whether it can act as the player (a target for transferring playback).
  final bool canPlay;

  /// Whether it can be controlled remotely (play / pause / skip).
  final bool isControllable;

  /// On the same LAN as this device.
  final bool isSameNetwork;

  const ConnectDevice({
    required this.id,
    required this.name,
    required this.type,
    this.volume = 1,
    this.volumeSteps = 0,
    this.canPlay = true,
    this.isControllable = true,
    this.isSameNetwork = false,
  });

  bool get supportsVolume => volumeSteps > 0;

  static ConnectDevice? fromJson(String key, Map<String, dynamic> json) {
    final caps =
        (json['capabilities'] as Map?)?.cast<String, dynamic>() ?? const {};
    // Hidden devices (other observers, such as the web player's hobs_
    // devices) are not shown
    if (caps['hidden'] == true) return null;
    final id = json['device_id'] as String? ?? key;
    if (id.isEmpty) return null;
    return ConnectDevice(
      id: id,
      name: json['name'] as String? ?? '',
      type: ConnectDeviceType.parse(json['device_type'] as String?),
      volume: (_int(json['volume']) / 65535).clamp(0.0, 1.0),
      volumeSteps: _int(caps['volume_steps']),
      canPlay:
          json['can_play'] as bool? ?? caps['can_be_player'] as bool? ?? true,
      isControllable: caps['is_controllable'] as bool? ?? true,
      isSameNetwork: json['is_same_network'] as bool? ?? false,
    );
  }
}

/// Playback state on the active device.
class ConnectPlayerState {
  final String trackUri;
  final String title;
  final String albumTitle;
  final String albumUri;
  final String artistUri;

  /// Cover (https; the server sends `spotify:image:{hex}`, already
  /// converted).
  final String imageUrl;
  final String contextUri;

  /// Context display name sent by the server
  /// (`context_metadata.context_description`, usually a playlist / album
  /// name).
  final String contextDescription;

  /// Where the current track comes from within the context
  /// (`track.provider`): `context` / `queue` / `autoplay` / `mft-lens/…`.
  final String trackProvider;

  /// The page playback started from (`play_origin.view_uri` /
  /// `feature_identifier`), used to recognize playback started from search.
  final String viewUri;
  final String featureIdentifier;
  final bool isPlaying;
  final bool isPaused;

  /// Playback position at [timestampMs] (server clock).
  final int positionMs;
  final int timestampMs;
  final int durationMs;
  final double playbackSpeed;
  final bool shuffle;
  final bool repeatContext;
  final bool repeatTrack;

  /// URIs of the tracks after the current one in the server queue
  /// (`next_tracks`, in play order: "Add to queue" items first, then the rest
  /// of the context and autoplay). Only `spotify:track:` is kept; delimiters,
  /// ads and hidden items are skipped.
  /// This is the full queue other devices and the Web API see; when this
  /// device is the player, the server only sends a small state machine
  /// window.
  final List<String> nextTrackUris;

  /// Queue revision (`queue_revision`), changes on any queue change; empty
  /// when absent.
  final String queueRevision;

  const ConnectPlayerState({
    this.trackUri = '',
    this.title = '',
    this.albumTitle = '',
    this.albumUri = '',
    this.artistUri = '',
    this.imageUrl = '',
    this.contextUri = '',
    this.contextDescription = '',
    this.trackProvider = '',
    this.viewUri = '',
    this.featureIdentifier = '',
    this.isPlaying = false,
    this.isPaused = false,
    this.positionMs = 0,
    this.timestampMs = 0,
    this.durationMs = 0,
    this.playbackSpeed = 1,
    this.shuffle = false,
    this.repeatContext = false,
    this.repeatTrack = false,
    this.nextTrackUris = const [],
    this.queueRevision = '',
  });

  static const ConnectPlayerState idle = ConnectPlayerState();

  bool get hasTrack => trackUri.isNotEmpty;

  /// The current track was inserted via "Add to queue".
  bool get isFromQueue => trackProvider == 'queue';

  /// The context the player is in (ignoring queue insertions); see
  /// [PlaybackContext.fromPlayer] for the rules.
  PlaybackContext get sourceContext => PlaybackContext.fromPlayer(
    contextUri: contextUri,
    contextDescription: contextDescription,
    provider: trackProvider,
    viewUri: viewUri,
    featureIdentifier: featureIdentifier,
    trackTitle: title,
    albumTitle: albumTitle,
  );

  /// Producing sound (playing and not paused).
  bool get isAudible => isPlaying && !isPaused;

  /// Track base62 id (`spotify:track:{id}`); empty for non-tracks (podcast
  /// episodes, etc.).
  String get trackId =>
      trackUri.startsWith('spotify:track:') ? trackUri.substring(14) : '';

  /// Current position extrapolated from server time [serverNowMs].
  int positionAt(int serverNowMs) {
    if (!isAudible || timestampMs == 0) {
      return positionMs.clamp(0, durationMs > 0 ? durationMs : positionMs);
    }
    final elapsed = ((serverNowMs - timestampMs) * playbackSpeed).round();
    final position = positionMs + (elapsed > 0 ? elapsed : 0);
    return durationMs > 0 ? position.clamp(0, durationMs) : position;
  }

  factory ConnectPlayerState.fromJson(Map<String, dynamic> json) {
    final track = (json['track'] as Map?)?.cast<String, dynamic>() ?? const {};
    final meta =
        (track['metadata'] as Map?)?.cast<String, dynamic>() ?? const {};
    final options =
        (json['options'] as Map?)?.cast<String, dynamic>() ?? const {};
    final contextMeta =
        (json['context_metadata'] as Map?)?.cast<String, dynamic>() ?? const {};
    final origin =
        (json['play_origin'] as Map?)?.cast<String, dynamic>() ?? const {};
    return ConnectPlayerState(
      trackUri: track['uri'] as String? ?? '',
      title: meta['title'] as String? ?? '',
      albumTitle: meta['album_title'] as String? ?? '',
      albumUri: meta['album_uri'] as String? ?? '',
      artistUri: meta['artist_uri'] as String? ?? '',
      imageUrl: imageUrlOf(
        meta['image_xlarge_url'] as String? ??
            meta['image_large_url'] as String? ??
            meta['image_url'] as String?,
      ),
      contextUri: json['context_uri'] as String? ?? '',
      contextDescription: contextMeta['context_description'] as String? ?? '',
      trackProvider: track['provider'] as String? ?? '',
      viewUri: origin['view_uri'] as String? ?? '',
      featureIdentifier: origin['feature_identifier'] as String? ?? '',
      isPlaying: json['is_playing'] as bool? ?? false,
      isPaused: json['is_paused'] as bool? ?? false,
      positionMs: _int(json['position_as_of_timestamp']),
      timestampMs: _int(json['timestamp']),
      durationMs: _int(json['duration']),
      playbackSpeed: (json['playback_speed'] as num?)?.toDouble() ?? 1,
      shuffle: options['shuffling_context'] as bool? ?? false,
      repeatContext: options['repeating_context'] as bool? ?? false,
      repeatTrack: options['repeating_track'] as bool? ?? false,
      nextTrackUris: _nextTrackUris(json['next_tracks']),
      queueRevision: json['queue_revision']?.toString() ?? '',
    );
  }

  /// Take at most this many queue tracks: enough for the list, without
  /// allocating lists for contexts of hundreds of tracks on frequent pushes.
  static const int maxNextTracks = 100;

  static List<String> _nextTrackUris(Object? raw) {
    if (raw is! List) return const [];
    final out = <String>[];
    for (final item in raw) {
      if (out.length >= maxNextTracks) break;
      if (item is! Map) continue;
      final uri = item['uri'];
      if (uri is! String || !uri.startsWith('spotify:track:')) continue;
      final meta = item['metadata'];
      if (meta is Map &&
          (meta['hidden'] == 'true' ||
              meta['hidden'] == true ||
              meta['is_advertisement'] == 'true')) {
        continue;
      }
      out.add(uri);
    }
    return out;
  }

  /// `spotify:image:{hex}` -> `https://i.scdn.co/image/{hex}`; values that are
  /// already http(s) are returned as is.
  static String imageUrlOf(String? raw) {
    if (raw == null || raw.isEmpty) return '';
    if (raw.startsWith('http')) return raw;
    const prefix = 'spotify:image:';
    return raw.startsWith(prefix)
        ? 'https://i.scdn.co/image/${raw.substring(prefix.length)}'
        : '';
  }
}

/// Snapshot of the account-level Connect state.
class ConnectCluster {
  /// The device currently producing sound; empty when there is no active
  /// device.
  final String activeDeviceId;

  /// Visible devices: the active device first, the rest sorted by name.
  final List<ConnectDevice> devices;
  final ConnectPlayerState player;

  /// When the server generated this snapshot, used to extrapolate progress
  /// and local clock skew.
  final int serverTimestampMs;

  const ConnectCluster({
    this.activeDeviceId = '',
    this.devices = const [],
    this.player = ConnectPlayerState.idle,
    this.serverTimestampMs = 0,
  });

  static const ConnectCluster empty = ConnectCluster();

  ConnectDevice? get activeDevice {
    for (final d in devices) {
      if (d.id == activeDeviceId) return d;
    }
    return null;
  }

  /// Accepts both the registration response (the cluster itself) and pushes
  /// (`{cluster, update_reason, …}`).
  factory ConnectCluster.fromJson(Map<String, dynamic> json) {
    final body = json['cluster'] is Map
        ? (json['cluster'] as Map).cast<String, dynamic>()
        : json;
    final activeId = body['active_device_id'] as String? ?? '';
    final rawDevices =
        (body['devices'] as Map?)?.cast<String, dynamic>() ?? const {};
    final devices =
        <ConnectDevice>[
          for (final entry in rawDevices.entries)
            if (entry.value is Map)
              ?ConnectDevice.fromJson(
                entry.key,
                (entry.value as Map).cast<String, dynamic>(),
              ),
        ]..sort((a, b) {
          if (a.id == activeId) return -1;
          if (b.id == activeId) return 1;
          return a.name.toLowerCase().compareTo(b.name.toLowerCase());
        });
    final player = body['player_state'] is Map
        ? ConnectPlayerState.fromJson(
            (body['player_state'] as Map).cast<String, dynamic>(),
          )
        : ConnectPlayerState.idle;
    return ConnectCluster(
      activeDeviceId: activeId,
      devices: devices,
      player: player,
      serverTimestampMs: _int(
        body['server_timestamp_ms'],
      ).nonZeroOr(_int(body['timestamp'])),
    );
  }
}

/// 64-bit integers in JSON may be strings or numbers.
int _int(Object? v) => switch (v) {
  final int i => i,
  final num n => n.toInt(),
  final String s => int.tryParse(s) ?? 0,
  _ => 0,
};

extension on int {
  int nonZeroOr(int other) => this != 0 ? this : other;
}
