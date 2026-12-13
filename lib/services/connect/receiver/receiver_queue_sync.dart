import 'dart:async';

import 'package:flutter/foundation.dart';

import '../../../models/connect_cluster.dart';
import '../../../models/track.dart';
import '../../playback/playback_port.dart';

/// 本机作为 Connect 播放端出声时，让本机播放列表跟上服务端的完整队列（issue #130）。
///
/// track-playback 状态机只是当前曲目前后的一小段窗口，本机列表原先只能显示这一段；
/// 超出窗口的部分保留的是本机自己原来的上下文（比如之前本机放的电台），服务端并不会放这些歌，
/// 本机播完窗口后接着放它们，就和其他设备、Web API 看到的队列分叉了。
///
/// 账号的 connect-state 集群里有服务端认定的完整队列（`player_state.next_tracks`）：
/// - 它与状态机窗口一致时：窗口之后接上集群里剩下的曲目，替换掉本机旧尾部；
/// - 不一致（服务端队列变了，状态机没跟上，例如别的设备经 Web API 加了队列）时：
///   本机列表只按状态机排（本机实际按它切歌），并请服务端刷新一次状态机；刷新后再对一次。
///
/// 集群只给 URI，窗口外曲目的名字 / 封面按 URI 批量补全；补全前只接到第一首未知曲目之前，
/// 保证顺序不乱。
class ReceiverQueueSync {
  ReceiverQueueSync({
    required this.playback,
    required this.isActive,
    required this.refreshState,
    required this.resolveTracks,
    this.refreshCooldown = const Duration(seconds: 3),
    this.resolveRetryDelay = const Duration(seconds: 30),
  });

  final ReceiverPlaybackPort playback;

  /// 集群队列有这么多首及以上时，可能只是服务端截取的前一段。
  static const int truncatedQueueLength = 50;

  /// 本机是否正被选中出声（有当前状态）。
  final bool Function() isActive;

  /// 请服务端给出最新状态机（见 `ConnectReceiver.refreshState`）。
  final void Function() refreshState;

  /// 按 URI 批量取曲目信息；取不到的不返回。
  final Future<List<SpotifyTrack>> Function(List<String> uris) resolveTracks;

  final Duration refreshCooldown;
  final Duration resolveRetryDelay;

  /// 集群里本机是活动设备时的播放状态；本机不是活动设备时为 null。
  ConnectPlayerState? _player;

  final Map<String, SpotifyTrack> _known = {};
  final Map<String, DateTime> _failedAt = {};
  bool _resolving = false;

  String? _refreshedFor;
  DateTime? _lastRefreshAt;
  Timer? _refreshTimer;
  bool _disposed = false;

  /// 集群推送（或刷新）后调用。
  void onCluster(ConnectCluster cluster, String? deviceId) {
    _player = deviceId != null && cluster.activeDeviceId == deviceId
        ? cluster.player
        : null;
    sync();
  }

  void dispose() {
    _disposed = true;
    _refreshTimer?.cancel();
  }

  /// 按最新集群与状态机窗口对齐本机列表；本机列表或状态机变化后也会调用。
  void sync() {
    final player = _player;
    if (_disposed || player == null || !isActive()) return;
    final current = playback.currentTrack;
    // 集群说的必须正是本机在放的这首：切歌时迟到的旧快照里的队列不能用
    if (current == null || player.trackUri != current.uri) return;
    final clusterNext = player.nextTrackUris;
    if (clusterNext.isEmpty) return;
    final window = playback.receiverWindow?.call() ?? const <SpotifyTrack>[];
    if (window.isEmpty || window.first.uri != current.uri) return;
    for (final t in window) {
      _known.putIfAbsent(t.uri, () => t);
    }
    final windowNext = [for (final t in window.skip(1)) t.uri];
    final consistent =
        windowNext.length <= clusterNext.length &&
        Iterable<int>.generate(
          windowNext.length,
        ).every((i) => windowNext[i] == clusterNext[i]);
    if (!consistent) {
      debugPrint(
        '[Receiver] 服务端队列与状态机不一致（队列下一首 ${clusterNext.first}，'
        '状态机下一首 ${windowNext.isEmpty ? '无' : windowNext.first}），按状态机排并请求刷新',
      );
      playback.replaceReceiverUpcoming(window);
      _requestRefresh(player, clusterNext);
      return;
    }
    final upcoming = [...window];
    final missing = <String>[];
    var contiguous = true;
    for (final uri in clusterNext.skip(windowNext.length)) {
      final known = _known[uri];
      if (known != null) {
        if (contiguous) upcoming.add(known);
        continue;
      }
      contiguous = false;
      final failedAt = _failedAt[uri];
      // 补全失败的过一会儿再试；在那之前列表只接到它前面，不跳过它（跳过会让本机顺序和服务端分叉）
      if (failedAt == null ||
          DateTime.now().difference(failedAt) >= resolveRetryDelay) {
        missing.add(uri);
      }
    }
    if (clusterNext.length >= truncatedQueueLength) {
      // 队列很长时服务端只给前面一段：本机已有、且与之一致的后续曲目可以留着（大歌单不被截短）
      playback.updateReceiverQueue(upcoming);
    } else {
      // 服务端给的就是完整队列：本机多出来的旧尾部服务端不会放，去掉
      playback.replaceReceiverUpcoming(upcoming);
    }
    if (missing.isNotEmpty) _resolve(missing);
  }

  void _requestRefresh(ConnectPlayerState player, List<String> clusterNext) {
    final key = '${player.queueRevision}|${clusterNext.take(5).join(',')}';
    if (key == _refreshedFor) return;
    final last = _lastRefreshAt;
    final wait = last == null
        ? Duration.zero
        : refreshCooldown - DateTime.now().difference(last);
    if (wait > Duration.zero) {
      _refreshTimer ??= Timer(wait, () {
        _refreshTimer = null;
        sync();
      });
      return;
    }
    _refreshedFor = key;
    _lastRefreshAt = DateTime.now();
    refreshState();
  }

  void _resolve(List<String> uris) {
    if (_resolving) return;
    _resolving = true;
    final batch = uris.take(50).toList();
    unawaited(() async {
      List<SpotifyTrack> found = const [];
      try {
        found = await resolveTracks(batch);
      } catch (e) {
        debugPrint('[Receiver] 队列曲目补全失败：$e');
      } finally {
        _resolving = false;
      }
      if (_disposed) return;
      for (final t in found) {
        if (t.uri.isNotEmpty) _known[t.uri] = t;
      }
      final now = DateTime.now();
      for (final uri in batch) {
        if (!_known.containsKey(uri)) _failedAt[uri] = now;
      }
      // 缓存只为当前这段队列服务，别无限长
      if (_known.length > 500) {
        final keep = {...?_player?.nextTrackUris};
        _known.removeWhere((uri, _) => !keep.contains(uri));
      }
      sync();
    }());
  }
}
