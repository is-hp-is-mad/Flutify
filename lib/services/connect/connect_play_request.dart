import '../../models/playback_context.dart';
import '../../models/track.dart';

/// 发给 Connect 远程设备的一次「播放」请求（对应 [ConnectService.play] 的参数）。
///
/// 三种形态：
/// - 只有 [contextUri]：远程设备自己展开上下文（歌单 / 专辑 / 艺人 / 已点赞的歌曲），从 [trackUri] 开始；
/// - 只有 [trackUris]：临时列表播放（搜索结果、单曲等没有 Spotify 上下文的场景），从 [trackIndex] 开始；
/// - 两个都有：用户排过序的歌单，远程照 [trackUris] 的顺序播，上下文仍是这个歌单。
class ConnectPlayRequest {
  final String contextUri;
  final List<String> trackUris;
  final String? trackUri;
  final int? trackIndex;

  /// 和 [contextUri] 一起发的排序方式（官方的 `sorting.criteria`），空串表示不写。
  final String sortingCriteria;

  /// 与 [trackUris] 一一对应：每一行在歌单自己的顺序里的位置（官方的 `original_index`），不知道时为 null。
  final List<int?> originalIndexes;

  const ConnectPlayRequest({
    this.contextUri = '',
    this.trackUris = const [],
    this.trackUri,
    this.trackIndex,
    this.sortingCriteria = '',
    this.originalIndexes = const [],
  });

  /// 本机的「已点赞的歌曲」URI（见 LibraryProvider.likedSongsUri），远程设备只认按用户名的形式。
  static const _likedSongsUri = 'spotify:collection:tracks';

  /// 远程设备能直接展开的上下文前缀。
  static const _contextPrefixes = ['spotify:playlist:', 'spotify:album:', 'spotify:artist:'];

  /// 由本机的播放参数生成远程请求：[start] 为 null 表示从头播放整个上下文（详情页大播放按钮）。
  ///
  /// [shuffle]：当前是否随机播放。用户排过序的列表（[PlaybackContext.reordered]）在不随机时按官方客户端的做法，
  /// 歌单 URI 和排好序的整个列表一起发：远程照列表的顺序播，同时知道是哪个歌单在放；能对上官方写法的排序再带上
  /// `sorting.criteria`，知道排序前顺序时每行带 `original_index`。随机时顺序无所谓，仍交给远程展开上下文。
  ///
  /// 返回 null 表示这次播放无法交给远程设备（起始曲目没有 Spotify URI，如本地文件），应在本机播放。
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
    if (contextUri == _likedSongsUri) contextUri = username.isEmpty ? '' : 'spotify:user:$username:collection';
    final keepOrder = context.reordered && !shuffle;
    final expandable = _contextPrefixes.any(contextUri.startsWith) || contextUri.endsWith(':collection');
    if (!keepOrder && expandable) {
      return ConnectPlayRequest(contextUri: contextUri, trackUri: startUri);
    }

    // 带上整个列表（跳过本地文件等没有 URI 的曲目）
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
    // 整份列表都带上，远程才能按排好的顺序播完；服务端嫌大时由 ConnectService.play 退回截取。
    final index = startUri == null ? null : uris.indexOf(startUri);
    final sorted = keepOrder && expandable;
    return ConnectPlayRequest(
      contextUri: sorted ? contextUri : '',
      trackUris: uris,
      trackUri: startUri,
      trackIndex: index,
      sortingCriteria: sorted ? context.sortingCriteria : '',
      originalIndexes: sorted && indexes.any((i) => i != null) ? indexes : const [],
    );
  }

  /// 曲目 / 单集的 Spotify URI；本地文件等无法远程播放的返回 null。
  static String? _uriOf(SpotifyTrack track) {
    final uri = track.uri.isNotEmpty ? track.uri : (track.id.isEmpty ? '' : 'spotify:track:${track.id}');
    return uri.startsWith('spotify:track:') || uri.startsWith('spotify:episode:') ? uri : null;
  }
}
