import 'dart:async';

import 'package:flutter/foundation.dart';

import '../models/album.dart';
import '../models/connect_cluster.dart';
import '../models/image.dart';
import '../models/playback_context.dart';
import '../models/track.dart';
import '../services/connect/connect_play_request.dart';
import '../services/connect/connect_service.dart';
import '../services/playback/playback_port.dart';

/// Spotify Connect remote: the list of other devices on the same account,
/// their playback state, and remote control.
///
/// This device joins as a hidden observer (it never appears in anyone else's
/// device list), so the active device in the cluster is always "another
/// device".
/// - Only desktop sessions can use it ([available]); for any other session
///   every operation is a no-op.
/// - Artist names and other details for remote tracks are filled in by
///   [resolveTrack] (cached per URI).
/// - Failed commands throw [ConnectException]; the UI decides how to report
///   them (the server rejects some operations for free accounts).
class ConnectProvider extends ChangeNotifier implements RemoteConnectMediaPort {
  final ConnectService? _service;
  final bool Function() _available;
  final Future<SpotifyTrack?> Function(String uri) _resolveTrack;
  final Future<String> Function(String uri)? _resolveContextName;

  StreamSubscription<ConnectCluster>? _clusterSub;
  StreamSubscription<ConnectStatus>? _statusSub;
  ConnectCluster _cluster = ConnectCluster.empty;
  ConnectStatus _status = ConnectStatus.idle;

  /// Cache of resolved remote tracks: URI -> track (null means resolving
  /// failed; do not request it again).
  final Map<String, SpotifyTrack?> _tracks = {};
  final Set<String> _resolving = {};

  /// Cache of resolved context names: when the server omits
  /// `context_description`, fetch it once by URI. Only names that were found
  /// are cached.
  final Map<String, String> _contextNames = {};
  final Set<String> _contextNamesResolving = {};

  /// When a name lookup failed (not signed in, network error, no permission,
  /// etc.): retry after [contextNameRetryDelay], or immediately once the
  /// sign-in state changes ([sessionChanged]).
  final Map<String, DateTime> _contextNameFailedAt = {};

  @visibleForTesting
  static Duration contextNameRetryDelay = const Duration(seconds: 30);

  /// Local value while the volume is being dragged, so the slider does not
  /// jump back to the old value before the server push arrives.
  double? _pendingVolume;
  Timer? _volumeTimer;

  bool _disposed = false;

  ConnectProvider(
    this._service, {
    required this._available,
    required this._resolveTrack,
    this._resolveContextName,
  }) {
    final service = _service;
    if (service == null) return;
    // Broadcast streams do not replay: take the service's current snapshot
    // first, then subscribe to later changes.
    _cluster = service.current;
    _status = service.status;
    _remoteInControl = hasRemoteSession && player.isAudible;
    _resolveRemoteTrack(_cluster.player.trackUri);
    _resolveRemoteContextName();
    _updateDisplayTrack();
    _syncPositionTicker();
    _clusterSub = service.clusters.listen(_onCluster);
    _statusSub = service.statusChanges.listen((s) {
      _status = s;
      _notify();
    });
    sessionChanged();
  }

  /// Whether the current session can use Connect (desktop sign-in).
  bool get available => _service != null && _available();

  ConnectStatus get status => _status;
  ConnectCluster get cluster => _cluster;

  /// Other devices (excluding the player registered by this device, which the
  /// UI shows as "this device").
  List<ConnectDevice> get devices => [
    for (final d in _cluster.devices)
      if (d.id != receiverDeviceId) d,
  ];

  /// Device id this device registered as a Connect player: when it is
  /// selected the audio plays locally, so it does not count as a "remote"
  /// device.
  String? receiverDeviceId;
  String? _pendingTarget;
  int _targetRevision = 0;
  Future<void>? _receiverTransfer;

  /// While switching devices, route subsequent track picks to the target the
  /// user selected right away instead of the stale PC snapshot.
  Future<void> _withTarget(
    String target,
    Future<void> Function() action,
  ) async {
    final revision = ++_targetRevision;
    _pendingTarget = target;
    _notify();
    try {
      await action();
    } finally {
      if (revision == _targetRevision) {
        _pendingTarget = null;
        _notify();
      }
    }
  }

  /// The local player shows up in the account's device list: local track
  /// picks are sent to ourselves through Connect so other devices stay in
  /// sync.
  bool get receiverOnline =>
      receiverDeviceId != null &&
      _cluster.devices.any((d) => d.id == receiverDeviceId);

  /// Plays on the local player (the server then pushes replace_state to this
  /// device).
  Future<void> playOnReceiver(
    ConnectPlayRequest request, {
    int? seekToMs,
    bool paused = false,
    bool? repeatingContext,
    bool? repeatingTrack,
    bool? shufflingContext,
  }) {
    final id = receiverDeviceId;
    final service = _service;
    if (id == null || service == null) return Future.value();
    return _withTarget(
      id,
      () => service.play(
        id,
        contextUri: request.contextUri,
        trackUris: request.trackUris,
        sortingCriteria: request.sortingCriteria,
        originalIndexes: request.originalIndexes,
        trackUri: request.trackUri,
        trackIndex: request.trackIndex,
        seekToMs: seekToMs,
        paused: paused,
        repeatingContext: repeatingContext,
        repeatingTrack: repeatingTrack,
        shufflingContext: shufflingContext,
        confirm: true,
      ),
    );
  }

  /// Changes shuffle / repeat on the local player: sent to the server, and
  /// other devices update accordingly.
  Future<bool> setReceiverOptions({
    bool? shuffle,
    bool? repeatContext,
    bool? repeatTrack,
  }) async {
    final id = receiverDeviceId;
    if (id == null) return false;
    try {
      if (shuffle != null) {
        await _service!.setShuffle(id, shuffle);
      }
      if (repeatContext != null || repeatTrack != null) {
        await _service!.setRepeat(
          id,
          context: repeatContext ?? false,
          track: repeatTrack ?? false,
        );
      }
      return true;
    } catch (e) {
      debugPrint('[Connect] 同步接收端选项失败: $e');
      return false;
    }
  }

  /// Transfers playback from the remote device to the local player (same
  /// track, same position).
  Future<void> transferToReceiver() {
    final id = receiverDeviceId;
    final service = _service;
    if (id == null || service == null) return Future.value();
    return _receiverTransfer ??= _withTarget(
      id,
      () => service.transfer(id, confirm: true),
    ).whenComplete(() => _receiverTransfer = null);
  }

  /// The (remote) device in use; null when there is no active device.

  ConnectDevice? get activeDevice {
    final pending = _pendingTarget;
    if (pending == receiverDeviceId && pending != null) return null;
    if (pending != null) {
      for (final device in _cluster.devices) {
        if (device.id == pending) return device;
      }
    }
    final device = _cluster.activeDevice;
    return device != null && device.id == receiverDeviceId ? null : device;
  }

  @override
  ConnectPlayerState get player => _cluster.player;

  /// There is a remote device and it has a track (playing or paused).
  bool get hasRemoteSession => activeDevice != null && player.hasTrack;

  /// Whether playback controls (playback bar, shortcuts, media keys) should go
  /// to the remote device, i.e. whether the playback bar is in remote mode.
  /// The cluster state decides: as long as the cluster has an active device
  /// with a track (playing or paused), control is remote. It is local only
  /// while this device is producing sound ([localPlaying]). We no longer guess
  /// "who played last".
  @override
  bool controlsRemote({
    required bool localPlaying,
    required bool localHasTrack,
  }) =>
      // The cluster state decides: this app is only an observer and not a
      // Connect device itself, so if the cluster has an active device with a
      // track, that device is what's playing. Control is local only while
      // this device is producing sound (local files, etc.). We no longer
      // guess "who played last".
      hasRemoteSession && !localPlaying;

  /// Whether the side that last produced sound is a remote device: set to
  /// true when the remote starts playing, and to false when local playback
  /// starts ([localPlaybackStarted]).
  bool get remoteInControl => _remoteInControl;
  bool _remoteInControl = false;

  /// Called when local playback starts (wired up in main.dart by listening to
  /// the playback provider): control returns to this device.
  void localPlaybackStarted() {
    if (!_remoteInControl) return;
    _remoteInControl = false;
    _notify();
  }

  /// Full info for the remote track (including artists); null while
  /// resolving or on failure, in which case the UI falls back to the title /
  /// album in [player].
  SpotifyTrack? get remoteTrack => _tracks[player.trackUri];

  /// For screens that display "per track", like lyrics and the right panel:
  /// the full track once resolved, otherwise assembled from the title / album
  /// / cover in [player]. Null when it is not a track (podcast episodes,
  /// etc.). Cached per track, so the same song returns the same object and
  /// `select` does not rebuild needlessly.
  @override
  SpotifyTrack? get displayTrack => _displayTrack;
  SpotifyTrack? _displayTrack;

  /// Remote playback position (extrapolated from the server snapshot):
  /// updated every 250ms while the remote is playing; lyrics switch lines by
  /// it.
  @override
  ValueListenable<Duration> get position => _position;
  final ValueNotifier<Duration> _position = ValueNotifier(Duration.zero);
  Timer? _positionTimer;

  /// Current server time, used to extrapolate the remote playback position.
  @override
  int get serverNowMs =>
      _service?.serverNowMs ?? DateTime.now().millisecondsSinceEpoch;

  /// Current volume of the remote device (the local value wins while
  /// dragging).
  double get volume => _pendingVolume ?? activeDevice?.volume ?? 1;

  /// Called on every [sessionChanged], so this device's own player can follow
  /// the sign-in too.
  VoidCallback? onSessionChanged;

  /// Called after the sign-in state changes: desktop sessions connect,
  /// anything else disconnects and clears state.
  Future<void> sessionChanged() async {
    onSessionChanged?.call();
    final service = _service;
    if (service == null) return;
    // When signed out, name lookups return an empty string right away, so
    // there is no need to wait out the backoff after signing in.
    _contextNameFailedAt.clear();
    if (available) {
      _resolveRemoteContextName();
      try {
        await service.start();
      } catch (_) {
        // Connection failures show up in status (offline); the service
        // reconnects on its own.
      }
    } else {
      _volumeTimer?.cancel();
      _volumeTimer = null;
      _pendingVolume = null;
      _pendingTarget = null;
      await service.stop();
      _cluster = ConnectCluster.empty;
      _remoteInControl = false;
      _tracks.clear();
      _updateDisplayTrack();
      _syncPositionTicker();
      _notify();
    }
  }

  /// Called when the device panel opens: actively fetch the full state once
  /// in case a push was missed.
  Future<void> refresh() async {
    if (!available || _status != ConnectStatus.online) return;
    try {
      await _service!.refresh();
    } catch (_) {}
  }

  void _onCluster(ConnectCluster cluster) {
    // Take over only when the remote "starts producing sound": a snapshot in
    // which the remote kept playing during local playback should not steal
    // control.
    final wasAudible = hasRemoteSession && player.isAudible;
    _cluster = cluster;
    if (!wasAudible && hasRemoteSession && player.isAudible) {
      _remoteInControl = true;
    }
    if (_pendingVolume != null && _volumeTimer == null) _pendingVolume = null;
    _resolveRemoteTrack(cluster.player.trackUri);
    _resolveRemoteContextName();
    _updateDisplayTrack();
    _syncPositionTicker();
    _notify();
  }

  /// Source the remote device is playing from (for the player screen's top
  /// bar): tracks inserted into the queue show the queue as their source;
  /// when the server gives no context name, the name resolved by URI is used.
  PlaybackContext get remoteContext =>
      player.isFromQueue ? PlaybackContext.queue : playerContext;

  /// The context of the cluster player (ignoring queue insertions), using the
  /// resolved name when the name is missing. When this device is the Connect
  /// player, this also supplies the context for the local playback state.
  PlaybackContext get playerContext {
    final context = player.sourceContext;
    if (context.name.isNotEmpty) return context;
    return context.withName(_contextNames[context.uri] ?? '');
  }

  void _resolveRemoteContextName() {
    final resolve = _resolveContextName;
    final p = player;
    final uri = p.contextUri;
    if (resolve == null ||
        uri.isEmpty ||
        p.contextDescription.isNotEmpty ||
        _contextNames.containsKey(uri) ||
        _contextNamesResolving.contains(uri)) {
      return;
    }
    final failedAt = _contextNameFailedAt[uri];
    if (failedAt != null &&
        DateTime.now().difference(failedAt) < contextNameRetryDelay) {
      return;
    }
    _contextNamesResolving.add(uri);
    void failed() => _contextNameFailedAt[uri] = DateTime.now();
    resolve(uri).then(
      (name) {
        _contextNamesResolving.remove(uri);
        if (_disposed) return;
        if (name.isEmpty) return failed();
        _contextNameFailedAt.remove(uri);
        _contextNames[uri] = name;
        if (player.contextUri == uri) _notify();
      },
      onError: (_) {
        _contextNamesResolving.remove(uri);
        failed();
      },
    );
  }

  void _resolveRemoteTrack(String uri) {
    if (uri.isEmpty || _tracks.containsKey(uri) || _resolving.contains(uri)) {
      return;
    }
    _resolving.add(uri);
    _resolveTrack(uri)
        .then(
          (track) => _tracks[uri] = track,
          onError: (_) => _tracks[uri] = null,
        )
        .whenComplete(() {
          _resolving.remove(uri);
          _updateDisplayTrack();
          _notify();
        });
  }

  void _updateDisplayTrack() {
    final p = player;
    final resolved = remoteTrack;
    if (resolved != null) {
      _displayTrack = resolved;
    } else if (p.trackId.isEmpty) {
      _displayTrack = null;
    } else if (_displayTrack?.uri != p.trackUri) {
      _displayTrack = SpotifyTrack(
        id: p.trackId,
        name: p.title,
        uri: p.trackUri,
        durationMs: p.durationMs,
        album: SpotifyAlbum(
          id: p.albumUri.startsWith('spotify:album:')
              ? p.albumUri.substring(14)
              : '',
          name: p.albumTitle,
          uri: p.albumUri,
          images: [if (p.imageUrl.isNotEmpty) SpotifyImage(url: p.imageUrl)],
        ),
      );
    }
  }

  /// Extrapolates the position on a timer while the remote is playing; when
  /// paused / without a session the timer stops and the position updates
  /// only when a snapshot arrives.
  void _syncPositionTicker() {
    if (_disposed) return;
    _tickPosition();
    final ticking = hasRemoteSession && player.isAudible;
    if (ticking && _positionTimer == null) {
      _positionTimer = Timer.periodic(
        const Duration(milliseconds: 250),
        (_) => _tickPosition(),
      );
    } else if (!ticking) {
      _positionTimer?.cancel();
      _positionTimer = null;
    }
  }

  void _tickPosition() =>
      _position.value = Duration(milliseconds: player.positionAt(serverNowMs));

  // ---------------------------------------------------------------------------
  // Remote control: everything acts on the current active device
  // ---------------------------------------------------------------------------

  String? get _target => activeDevice?.id;

  /// Transfers playback to [device] (continues playing by default rather
  /// than keeping the previous play / pause state).
  Future<void> transferTo(ConnectDevice device) => _withTarget(
    device.id,
    () => _service!.transfer(device.id, confirm: true),
  );

  /// Plays new content on the active device (called by PlaybackProvider's
  /// remote takeover hook when a track is picked locally). Once sent, the
  /// remote is treated as having control and the playback bar stays in remote
  /// mode.
  Future<void> play(ConnectPlayRequest request) async {
    final target = _target;
    if (target == null) return;
    await _service!.play(
      target,
      contextUri: request.contextUri,
      trackUris: request.trackUris,
      sortingCriteria: request.sortingCriteria,
      originalIndexes: request.originalIndexes,
      trackUri: request.trackUri,
      trackIndex: request.trackIndex,
      confirm: true,
    );
    _remoteInControl = true;
    _notify();
  }

  @override
  Future<void> togglePlayPause() async {
    final target = _target;
    if (target == null) return;
    player.isAudible
        ? await _service!.pause(target)
        : await _service!.resume(target);
  }

  @override
  Future<void> pause() async {
    final target = _target;
    if (target != null && player.isAudible) await _service!.pause(target);
  }

  @override
  Future<void> skipNext() async {
    final target = _target;
    if (target != null) await _service!.skipNext(target);
  }

  @override
  Future<void> skipPrevious() async {
    final target = _target;
    if (target != null) await _service!.skipPrevious(target);
  }

  @override
  Future<void> seekTo(int positionMs) async {
    final target = _target;
    if (target != null) await _service!.seekTo(target, positionMs);
  }

  Future<void> toggleShuffle() async {
    final target = _target;
    if (target != null) await _service!.setShuffle(target, !player.shuffle);
  }

  /// Repeat: off -> repeat all -> repeat one -> off (same as the local
  /// player).
  Future<void> cycleRepeat() async {
    final target = _target;
    if (target == null) return;
    final (context, track) = switch ((
      player.repeatContext,
      player.repeatTrack,
    )) {
      (false, false) => (true, false),
      (true, false) => (true, true),
      _ => (false, false),
    };
    await _service!.setRepeat(target, context: context, track: track);
  }

  /// Dragging the volume: applies locally right away; requests are throttled
  /// to once every 150ms.
  void setVolume(double value) {
    final target = _target;
    if (target == null) return;
    _pendingVolume = value.clamp(0.0, 1.0);
    _notify();
    _volumeTimer ??= Timer(const Duration(milliseconds: 150), () {
      _volumeTimer = null;
      final v = _pendingVolume;
      if (v != null) _service!.setVolume(target, v).catchError((_) {});
    });
  }

  void _notify() {
    if (!_disposed) notifyListeners();
  }

  @override
  void dispose() {
    _disposed = true;
    _volumeTimer?.cancel();
    _positionTimer?.cancel();
    _position.dispose();
    _clusterSub?.cancel();
    _statusSub?.cancel();
    _service?.stop();
    super.dispose();
  }
}
