import 'dart:async';

import 'package:flutter/foundation.dart';

import '../../../models/connect_cluster.dart';
import '../../../models/track.dart';
import '../../playback/playback_port.dart';

/// When this device plays as a Connect receiver, keeps the local playlist in
/// step with the server's full queue (issue #130).
///
/// The track-playback state machine is only a small window around the
/// current track, and the local list used to show only that window. Beyond
/// it, the list kept this device's own previous context (e.g. a radio it was
/// playing before), which the server never plays; once the window ran out,
/// this device would play those songs and diverge from the queue other
/// devices and the Web API see.
///
/// The account's connect-state cluster holds the server's full queue
/// (`player_state.next_tracks`):
/// - When it matches the state machine window: append the rest of the
///   cluster's tracks after the window, replacing the old local tail;
/// - When it doesn't (the server queue changed but the state machine hasn't
///   caught up, e.g. another device added to the queue via the Web API): the
///   local list follows only the state machine (which is what this device
///   actually advances by), and the server is asked to refresh the state
///   machine once; check again after the refresh.
///
/// The cluster only gives URIs, so names / covers of tracks outside the
/// window are filled in by URI in batches; until then the list only extends
/// up to the first unknown track, so the order stays correct.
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

  /// With at least this many tracks, the cluster queue may be only the first
  /// part, truncated by the server.
  static const int truncatedQueueLength = 50;

  /// Whether this device is selected and playing (has a current state).
  final bool Function() isActive;

  /// Asks the server for the latest state machine (see
  /// `ConnectReceiver.refreshState`).
  final void Function() refreshState;

  /// Fetches track info by URI in batches; tracks that can't be fetched are
  /// not returned.
  final Future<List<SpotifyTrack>> Function(List<String> uris) resolveTracks;

  final Duration refreshCooldown;
  final Duration resolveRetryDelay;

  /// The playback state in the cluster when this device is the active
  /// device; null otherwise.
  ConnectPlayerState? _player;

  final Map<String, SpotifyTrack> _known = {};
  final Map<String, DateTime> _failedAt = {};
  bool _resolving = false;

  String? _refreshedFor;
  DateTime? _lastRefreshAt;
  Timer? _refreshTimer;
  bool _disposed = false;

  /// Called after a cluster push (or refresh).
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

  /// Aligns the local list with the latest cluster and state machine window;
  /// also called after the local list or state machine changes.
  void sync() {
    final player = _player;
    if (_disposed || player == null || !isActive()) return;
    final current = playback.currentTrack;
    // The cluster must be about exactly the track this device is playing: the
    // queue from a stale snapshot arriving late during a track change can't be
    // used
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
      // Retry failed lookups a bit later; until then the list only extends up
      // to just before it, without skipping it (skipping would make the local
      // order diverge from the server)
      if (failedAt == null ||
          DateTime.now().difference(failedAt) >= resolveRetryDelay) {
        missing.add(uri);
      }
    }
    if (clusterNext.length >= truncatedQueueLength) {
      // For a long queue the server only gives the first part: following
      // tracks already in the local list that agree with it can stay (so big
      // playlists aren't cut short)
      playback.updateReceiverQueue(upcoming);
    } else {
      // The server gave the full queue: it will never play the extra old local
      // tail, so drop it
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
      // The cache only serves the current stretch of queue; don't let it grow
      // without bound
      if (_known.length > 500) {
        final keep = {...?_player?.nextTrackUris};
        _known.removeWhere((uri, _) => !keep.contains(uri));
      }
      sync();
    }());
  }
}
