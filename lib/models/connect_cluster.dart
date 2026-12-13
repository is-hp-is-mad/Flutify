/// Spotify Connect 的账号级状态（cluster）：同一账号下所有在线设备 + 当前播放状态。
///
/// 来源有两处，结构相同（JSON）：
/// - 注册观察者 `PUT connect-state/v1/devices/hobs_{id}` 的响应体本身；
/// - dealer 推送 `hm://connect-state/v1/cluster` 的 `payloads[0].cluster`。
/// 64 位整数（时间戳、进度、时长）在 JSON 里是字符串，统一用 [_int] 解析。
library;

import 'playback_context.dart';

/// Connect 设备类型（服务端 `device_type` 枚举名）。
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

/// 一台 Connect 设备。
class ConnectDevice {
  final String id;
  final String name;
  final ConnectDeviceType type;

  /// 音量 0 – 1（服务端为 0 – 65535）。
  final double volume;

  /// 音量级数；0 表示设备不允许远程调音量。
  final int volumeSteps;

  /// 能否作为播放端（转移播放的目标）。
  final bool canPlay;

  /// 能否被远程控制（播放 / 暂停 / 切歌）。
  final bool isControllable;

  /// 与本机在同一局域网。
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
    final caps = (json['capabilities'] as Map?)?.cast<String, dynamic>() ?? const {};
    // 隐藏设备（其他观察者，如网页播放器的 hobs_ 设备）不展示
    if (caps['hidden'] == true) return null;
    final id = json['device_id'] as String? ?? key;
    if (id.isEmpty) return null;
    return ConnectDevice(
      id: id,
      name: json['name'] as String? ?? '',
      type: ConnectDeviceType.parse(json['device_type'] as String?),
      volume: (_int(json['volume']) / 65535).clamp(0.0, 1.0),
      volumeSteps: _int(caps['volume_steps']),
      canPlay: json['can_play'] as bool? ?? caps['can_be_player'] as bool? ?? true,
      isControllable: caps['is_controllable'] as bool? ?? true,
      isSameNetwork: json['is_same_network'] as bool? ?? false,
    );
  }
}

/// 活动设备上的播放状态。
class ConnectPlayerState {
  final String trackUri;
  final String title;
  final String albumTitle;
  final String albumUri;
  final String artistUri;

  /// 封面（https；服务端给的是 `spotify:image:{hex}`，已转换）。
  final String imageUrl;
  final String contextUri;

  /// 服务端下发的上下文展示名（`context_metadata.context_description`，通常是歌单 / 专辑名）。
  final String contextDescription;

  /// 当前曲目在上下文里的来源（`track.provider`）：`context` / `queue` / `autoplay` / `mft-lens/…`。
  final String trackProvider;

  /// 起播页面（`play_origin.view_uri` / `feature_identifier`），用于认出从搜索页起播。
  final String viewUri;
  final String featureIdentifier;
  final bool isPlaying;
  final bool isPaused;

  /// [timestampMs]（服务端时钟）时刻的播放进度。
  final int positionMs;
  final int timestampMs;
  final int durationMs;
  final double playbackSpeed;
  final bool shuffle;
  final bool repeatContext;
  final bool repeatTrack;

  /// 服务端队列里当前曲目之后的曲目 URI（`next_tracks`，按播放顺序：先「添加到队列」的，
  /// 再接上下文剩下的、自动续播的）。只保留 `spotify:track:`；分隔标记、广告、隐藏项都跳过。
  /// 这是其他设备和 Web API 看到的完整队列；本机作为播放端时服务端只给一小段状态机窗口。
  final List<String> nextTrackUris;

  /// 队列版本（`queue_revision`），队列有任何变化都会变；没有时为空。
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

  /// 当前曲目是「添加到队列」插进来的。
  bool get isFromQueue => trackProvider == 'queue';

  /// 播放器所在的上下文（不看队列插播），规则见 [PlaybackContext.fromPlayer]。
  PlaybackContext get sourceContext => PlaybackContext.fromPlayer(
    contextUri: contextUri,
    contextDescription: contextDescription,
    provider: trackProvider,
    viewUri: viewUri,
    featureIdentifier: featureIdentifier,
    trackTitle: title,
    albumTitle: albumTitle,
  );

  /// 正在出声（播放中且未暂停）。
  bool get isAudible => isPlaying && !isPaused;

  /// 曲目 base62 id（`spotify:track:{id}`）；非曲目（播客单集等）为空。
  String get trackId => trackUri.startsWith('spotify:track:') ? trackUri.substring(14) : '';

  /// 按服务端时间 [serverNowMs] 推算的当前进度。
  int positionAt(int serverNowMs) {
    if (!isAudible || timestampMs == 0) return positionMs.clamp(0, durationMs > 0 ? durationMs : positionMs);
    final elapsed = ((serverNowMs - timestampMs) * playbackSpeed).round();
    final position = positionMs + (elapsed > 0 ? elapsed : 0);
    return durationMs > 0 ? position.clamp(0, durationMs) : position;
  }

  factory ConnectPlayerState.fromJson(Map<String, dynamic> json) {
    final track = (json['track'] as Map?)?.cast<String, dynamic>() ?? const {};
    final meta = (track['metadata'] as Map?)?.cast<String, dynamic>() ?? const {};
    final options = (json['options'] as Map?)?.cast<String, dynamic>() ?? const {};
    final contextMeta = (json['context_metadata'] as Map?)?.cast<String, dynamic>() ?? const {};
    final origin = (json['play_origin'] as Map?)?.cast<String, dynamic>() ?? const {};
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

  /// 队列最多取这么多首：够列表展示，推送很频繁时也不为几百首的上下文分配列表。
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

  /// `spotify:image:{hex}` → `https://i.scdn.co/image/{hex}`；已是 http(s) 的原样返回。
  static String imageUrlOf(String? raw) {
    if (raw == null || raw.isEmpty) return '';
    if (raw.startsWith('http')) return raw;
    const prefix = 'spotify:image:';
    return raw.startsWith(prefix) ? 'https://i.scdn.co/image/${raw.substring(prefix.length)}' : '';
  }
}

/// 账号级 Connect 状态快照。
class ConnectCluster {
  /// 当前出声的设备；没有活动设备时为空。
  final String activeDeviceId;

  /// 可见设备：活动设备在前，其余按名称排序。
  final List<ConnectDevice> devices;
  final ConnectPlayerState player;

  /// 服务端生成该快照的时间，用于推算进度与本地时钟偏差。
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

  /// 同时接受注册响应（cluster 本身）与推送（`{cluster, update_reason, …}`）。
  factory ConnectCluster.fromJson(Map<String, dynamic> json) {
    final body = json['cluster'] is Map ? (json['cluster'] as Map).cast<String, dynamic>() : json;
    final activeId = body['active_device_id'] as String? ?? '';
    final rawDevices = (body['devices'] as Map?)?.cast<String, dynamic>() ?? const {};
    final devices =
        <ConnectDevice>[
          for (final entry in rawDevices.entries)
            if (entry.value is Map) ?ConnectDevice.fromJson(entry.key, (entry.value as Map).cast<String, dynamic>()),
        ]..sort((a, b) {
          if (a.id == activeId) return -1;
          if (b.id == activeId) return 1;
          return a.name.toLowerCase().compareTo(b.name.toLowerCase());
        });
    final player = body['player_state'] is Map
        ? ConnectPlayerState.fromJson((body['player_state'] as Map).cast<String, dynamic>())
        : ConnectPlayerState.idle;
    return ConnectCluster(
      activeDeviceId: activeId,
      devices: devices,
      player: player,
      serverTimestampMs: _int(body['server_timestamp_ms']).nonZeroOr(_int(body['timestamp'])),
    );
  }
}

/// JSON 里的 64 位整数可能是字符串或数字。
int _int(Object? v) => switch (v) {
  int i => i,
  num n => n.toInt(),
  String s => int.tryParse(s) ?? 0,
  _ => 0,
};

extension on int {
  int nonZeroOr(int other) => this != 0 ? this : other;
}
