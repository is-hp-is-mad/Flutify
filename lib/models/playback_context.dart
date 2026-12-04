/// 播放来源的类型，决定全屏播放器顶部的说明文案（见 l10n/model_labels.dart）。
enum PlaybackContextKind {
  playlist,
  album,
  artist,

  /// 已点赞的歌曲 / 音乐库。
  collection,
  search,

  /// 单曲（分享链接等没有上下文的点播）。
  track,

  /// 歌曲电台 / Spotify 电台。
  radio,

  /// 列表播完后的自动续播（「为你推荐」），不带名字。
  autoplay,
  podcast,

  /// 发现流。
  feed,

  /// 当前曲目来自「添加到队列」。只用于顶栏展示，不作为播放状态保存。
  queue,

  /// 遥控的远程设备上下文未知时的兜底；[PlaybackContext.name] 是设备名。
  device,
  none,
}

/// 当前播放来源（歌单 / 专辑 / 艺人 / 搜索 / 媒体库 / 电台 / 播客 …）。
/// 对应 Spotify player state 中的 `context` 字段，用于全屏播放器顶部
/// 「正在播放歌单」以及队列页「接下来播放：…」的展示（文案见 l10n/model_labels.dart）。
class PlaybackContext {
  final PlaybackContextKind kind;
  final String name;
  final String uri;

  /// 曲目是按用户在歌单页选的排序排过的，与服务端展开 [uri] 得到的原顺序不同。
  /// Connect 点歌时据此改为带上整个列表（见 `ConnectPlayRequest.from`），远程设备 / 本机播放端才会按这个顺序播。
  /// 只影响点歌方式，不算换了来源，所以不参与 [operator ==]。
  final bool reordered;

  const PlaybackContext({
    required this.kind,
    this.name = '',
    this.uri = '',
    this.reordered = false,
  });

  /// 复制一份并设置 [reordered]。
  PlaybackContext withReordered(bool reordered) => reordered == this.reordered
      ? this
      : PlaybackContext(kind: kind, name: name, uri: uri, reordered: reordered);

  /// 持久化 / 日志用的类型名。
  String get type => kind.name;

  /// 按持久化的类型名还原；未知类型按 URI 推断。
  factory PlaybackContext.fromType(
    String type, {
    String name = '',
    String uri = '',
    bool reordered = false,
  }) {
    final kind = PlaybackContextKind.values
        .where((k) => k.name == type)
        .firstOrNull;
    if (kind == null) {
      return PlaybackContext.fromUri(uri, name: name).withReordered(reordered);
    }
    // 旧版本把播客存成 collection（还原后显示「正在播放音乐库」）：按 URI 认回播客
    if (kind == PlaybackContextKind.collection &&
        kindOfUri(uri) == PlaybackContextKind.podcast) {
      return PlaybackContext(
        kind: PlaybackContextKind.podcast,
        name: name,
        uri: uri,
        reordered: reordered,
      );
    }
    return PlaybackContext(
      kind: kind,
      name: name,
      uri: uri,
      reordered: reordered,
    );
  }

  /// 只知道 URI 时（Connect 服务端的上下文）按 URI 推断类型；认不出时为 [PlaybackContextKind.none]。
  factory PlaybackContext.fromUri(String uri, {String name = ''}) =>
      PlaybackContext(kind: kindOfUri(uri), name: name, uri: uri);

  /// 由 Connect 播放器状态推导，优先级与官方客户端一致：
  /// 曲目来源（自动续播）→ 上下文 URI → 起播页面（搜索）。
  ///
  /// 名字优先用服务端下发的 `context_description`，没有时再按类型从曲目信息里取。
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

  /// 自动续播注入的曲目：`autoplay`，以及官方推荐流 `mft-lens/*`（换上下文 / 预填充除外）。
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

  /// `spotify:search:lemon+yonezu` → `lemon yonezu`。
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
      reordered = false;
  const PlaybackContext.album(this.name, {this.uri = ''})
    : kind = PlaybackContextKind.album,
      reordered = false;
  const PlaybackContext.artist(this.name, {this.uri = ''})
    : kind = PlaybackContextKind.artist,
      reordered = false;
  const PlaybackContext.search(this.name)
    : kind = PlaybackContextKind.search,
      uri = 'spotify:search',
      reordered = false;
  const PlaybackContext.collection(this.name, {this.uri = ''})
    : kind = PlaybackContextKind.collection,
      reordered = false;
  const PlaybackContext.podcast(this.name, {this.uri = ''})
    : kind = PlaybackContextKind.podcast,
      reordered = false;
  const PlaybackContext.track(this.name, {this.uri = ''})
    : kind = PlaybackContextKind.track,
      reordered = false;

  /// 歌曲电台：[name] 是种子曲目名，[uri] 是电台歌单。
  const PlaybackContext.radio(this.name, {this.uri = ''})
    : kind = PlaybackContextKind.radio,
      reordered = false;

  /// 自动续播：[uri] 是实际播放的电台歌单。
  const PlaybackContext.autoplay({this.uri = ''})
    : kind = PlaybackContextKind.autoplay,
      name = '',
      reordered = false;
  const PlaybackContext.feed()
    : kind = PlaybackContextKind.feed,
      name = '',
      uri = '',
      reordered = false;
  const PlaybackContext.device(this.name)
    : kind = PlaybackContextKind.device,
      uri = '',
      reordered = false;

  bool get isNone => kind == PlaybackContextKind.none;

  /// 「散装」来源：搜索结果、队列、单曲、发现流、推荐、无来源。它们没有一个能代表整串歌的名字，
  /// 顶栏第二行改为显示当前歌曲，逐首更新；歌单 / 专辑 / 艺人等仍显示来源名。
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
      : PlaybackContext(kind: kind, name: name, uri: uri, reordered: reordered);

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
