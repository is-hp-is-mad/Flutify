import 'dart:async';
import 'dart:math';

import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;

import '../../models/connect_cluster.dart';
import 'connect_state_client.dart';
import 'dealer_client.dart';

export 'connect_state_client.dart' show ConnectException;
export 'dealer_client.dart' show DealerConnector;

/// Connect connection status (only these four are exposed).
enum ConnectStatus {
  /// Not started (or already [ConnectService.stop]ped).
  idle,

  /// Connecting to the dealer / registering the observer.
  connecting,

  /// Registered: receives state pushes and can send control commands.
  online,

  /// Connection failed or dropped; retrying automatically.
  offline,
}

/// Spotify Connect remote-control service: this device joins the account's
/// Connect network as a hidden observer, receives state and controls other
/// devices, without playing anything itself.
///
/// Contract:
/// - [start] connects the dealer → gets the connection id → registers the
///   observer → emits the first cluster. It never throws network errors: on
///   failure [status] becomes [ConnectStatus.offline] and it retries
///   automatically, re-registering when a reconnect yields a new connection
///   id;
/// - [clusters] emits after a successful registration, on every push and
///   after [refresh]; after [stop] the snapshot is reset to
///   [ConnectCluster.empty] and emitted;
/// - Control commands are only sent while [ConnectStatus.online], otherwise
///   they throw [ConnectException]; a command's effect is confirmed by the
///   pushes that follow;
/// - [observerId] is fixed for the lifetime of the process: derived from the
///   device id when that is 40 hex digits, otherwise randomly generated.
class ConnectService {
  static final RegExp _hex40 = RegExp(r'^[0-9a-fA-F]{40}$');
  static const String _clusterUri = 'hm://connect-state/v1/cluster';

  final String Function() _deviceId;
  final DealerClient _dealer;
  late final ConnectStateClient _state;
  final Duration _registerRetryDelay;
  final Duration confirmationTimeout;
  int _snapshotRevision = 0;
  int _commandGeneration = 0;
  Future<void> _commandTail = Future.value();

  final _clusters = StreamController<ConnectCluster>.broadcast();
  final _statusChanges = StreamController<ConnectStatus>.broadcast();
  final List<StreamSubscription<Object?>> _subscriptions = [];

  ConnectCluster _current = ConnectCluster.empty;
  final Stopwatch _sinceSnapshot = Stopwatch();
  ConnectStatus _status = ConnectStatus.idle;
  String? _observerId;

  bool _running = false;
  bool _disposed = false;
  Future<void>? _starting;

  /// Registration state for the current connection id; all of it is
  /// discarded on a connection change / disconnect.
  String? _registrationId;
  Future<void>? _registration;
  bool _registered = false;
  bool _registerFailed = false;
  int _registerAttempts = 0;
  Timer? _registerRetryTimer;

  /// [dealer] and [registerRetryDelay] are only for test injection (shorter
  /// timings, fake channel).
  ConnectService({
    required http.Client client,
    required Future<Map<String, String>> Function() headers,
    required this._deviceId,
    bool Function()? useRustSession,
    DealerConnector? connector,
    Uri? apresolve,
    DealerClient? dealer,
    this._registerRetryDelay = const Duration(seconds: 3),
    this.confirmationTimeout = const Duration(seconds: 2),
  }) : _dealer =
           dealer ??
           DealerClient(
             client: client,
             headers: headers,
             connector: connector,
             apresolve: apresolve,
           ) {
    _state = ConnectStateClient(
      client: client,
      headers: headers,
      spclientHost: () =>
          _dealer.spclientHost ?? DealerClient.defaultSpclientHost,
      connectionId: () => _dealer.connectionId,
      useRustBackend: dealer == null && apresolve == null,
      useRustSession: useRustSession,
    );
    _subscriptions
      ..add(_dealer.messages.listen(_onDealerMessage))
      ..add(_dealer.connectionIds.listen(_onConnectionId))
      ..add(_dealer.statusChanges.listen(_onDealerStatus));
  }

  /// Broadcast: emits the latest snapshot after a successful registration,
  /// on every push and after [refresh].
  Stream<ConnectCluster> get clusters => _clusters.stream;

  /// The most recent snapshot; initially [ConnectCluster.empty].
  ConnectCluster get current => _current;

  Stream<ConnectStatus> get statusChanges => _statusChanges.stream;

  ConnectStatus get status => _status;

  /// This device's observer id: `hobs_` + 40 hex digits.
  String get observerId => _observerId ??= _deriveObserverId();

  /// The server's current time (ms), estimated from the latest snapshot's
  /// server time and the local time it was received; uses the local clock
  /// when there's no snapshot yet.
  int get serverNowMs {
    final serverMs = _current.serverTimestampMs;
    if (serverMs == 0) return DateTime.now().millisecondsSinceEpoch;
    return serverMs + _sinceSnapshot.elapsedMilliseconds;
  }

  /// Starts and keeps the connection alive; idempotent. If already started
  /// but offline, retries once immediately.
  Future<void> start() {
    if (_disposed) throw StateError('ConnectService 已释放');
    _running = true;
    _refreshStatus();
    return _starting ??= _run().whenComplete(() => _starting = null);
  }

  Future<void> _run() async {
    try {
      await _dealer.connect();
      final id = _dealer.connectionId;
      if (id != null && _running) await _register(id);
    } catch (_) {
      // Failures are reflected in status; the dealer and registration each
      // retry with backoff
    } finally {
      // The dealer's status stream is delivered asynchronously; sync once
      // here so status is up to date when start returns
      _refreshStatus();
    }
  }

  /// Unregisters the observer (best effort, failures ignored), closes the
  /// dealer and returns the status to idle.
  Future<void> stop() async {
    if (!_running) return;
    _running = false;
    ++_commandGeneration;
    final id = _dealer.connectionId;
    final wasRegistered = _registered;
    _resetRegistration();
    _refreshStatus();
    if (wasRegistered && id != null) {
      try {
        await _state
            .unregister(observerId, id)
            .timeout(const Duration(seconds: 3));
      } catch (_) {}
    }
    await _dealer.close();
    _applyCluster(ConnectCluster.empty);
    _refreshStatus();
  }

  /// Re-registers the observer to get the full cluster.
  Future<void> refresh() async {
    final id = _requireOnline();
    final revision = _snapshotRevision;
    final cluster = await _state.registerObserver(observerId, id);
    if (_running &&
        _dealer.connectionId == id &&
        revision == _snapshotRevision) {
      _applyCluster(cluster);
    }
  }

  /// Transfers playback to [toDeviceId]; when [play] is false it stays
  /// paused on arrival.
  Future<void> transfer(
    String toDeviceId, {
    bool play = true,
    bool confirm = false,
  }) => _runPlaybackCommand(
    () async {
      _requireOnline();
      await _state.transfer(observerId, toDeviceId, play: play);
    },
    (cluster) => cluster.activeDeviceId == toDeviceId,
    confirm: confirm,
  );

  /// Plays new content on [deviceId].
  ///
  /// - With a context (playlist / album / artist / liked songs), pass
  ///   [contextUri] and the remote device expands the tracks and what plays
  ///   next by itself;
  /// - Without a usable context (search results, single tracks, playlists
  ///   that only exist on this device), pass [trackUris] to play an ad-hoc
  ///   list;
  /// - For a playlist the user has reordered, pass both: like the official
  ///   client, the context still carries the playlist URI and the sorted
  ///   list goes into `pages`, so the remote plays in list order;
  ///   [sortingCriteria] is written to `context.metadata["sorting.criteria"]`
  ///   and [originalIndexes] (matching [trackUris]) to each row's
  ///   `metadata.original_index`;
  /// - [trackUri] / [trackIndex] say which track to start from (from the
  ///   beginning if neither is given).
  ///
  /// The whole list is sent; only when the server rejects it as too large
  /// (400 / 413) do we resend [fallbackTrackWindow] tracks starting from the
  /// starting track, in the same order. The playlist URI is then dropped:
  /// once that slice finishes, the remote continues in the playlist's
  /// original order.
  Future<void> play(
    String deviceId, {
    String contextUri = '',
    List<String> trackUris = const [],
    String sortingCriteria = '',
    List<int?> originalIndexes = const [],
    String? trackUri,
    int? trackIndex,
    int? seekToMs,
    bool paused = false,
    bool? repeatingContext,
    bool? repeatingTrack,
    bool? shufflingContext,
    bool confirm = false,
  }) => _runPlaybackCommand(
    () => _sendTrackList(
      trackUris,
      trackIndex,
      trackUri,
      (uris, index, window) => _playCommand(
        deviceId,
        contextUri: window == null ? contextUri : '',
        trackUris: uris,
        sortingCriteria: window == null ? sortingCriteria : '',
        originalIndexes: window == null ? originalIndexes : const [],
        trackUri: trackUri,
        trackIndex: index,
        seekToMs: seekToMs,
        paused: paused,
        repeatingContext: repeatingContext,
        repeatingTrack: repeatingTrack,
        shufflingContext: shufflingContext,
      ),
    ),
    (cluster) =>
        cluster.activeDeviceId == deviceId &&
        ((trackUri == null && (contextUri.isNotEmpty || trackUris.isEmpty)) ||
            cluster.player.trackUri ==
                (trackUri ??
                    trackUris[(trackIndex ?? 0).clamp(
                      0,
                      trackUris.length - 1,
                    )])) &&
        (paused ? cluster.player.isPaused : cluster.player.isAudible),
    confirm: confirm,
  );

  /// Number of tracks to fall back to when the server rejects the whole
  /// ad-hoc list.
  static const fallbackTrackWindow = 500;

  /// Sends the whole list first ([window] is null); if it's rejected as too
  /// large (400 / 413) and the list is longer than [fallbackTrackWindow],
  /// sends a slice starting at the starting track instead ([window] is the
  /// slice's start in the original list), with the same starting track.
  static Future<void> _sendTrackList(
    List<String> trackUris,
    int? trackIndex,
    String? trackUri,
    Future<void> Function(List<String> uris, int? index, int? window) send,
  ) async {
    try {
      await send(trackUris, trackIndex, null);
    } on ConnectException catch (e) {
      final tooLarge = e.statusCode == 400 || e.statusCode == 413;
      if (!tooLarge || trackUris.length <= fallbackTrackWindow) rethrow;
      final start = (trackIndex ?? max(0, trackUris.indexOf(trackUri ?? '')))
          .clamp(0, trackUris.length - 1);
      final end = (start + fallbackTrackWindow).clamp(0, trackUris.length);
      await send(
        trackUris.sublist(start, end),
        trackIndex == null ? null : 0,
        start,
      );
    }
  }

  Future<void> _playCommand(
    String deviceId, {
    required String contextUri,
    required List<String> trackUris,
    String sortingCriteria = '',
    List<int?> originalIndexes = const [],
    required String? trackUri,
    required int? trackIndex,
    required int? seekToMs,
    required bool paused,
    required bool? repeatingContext,
    required bool? repeatingTrack,
    required bool? shufflingContext,
  }) => _command(deviceId, 'play', {
    'context': {
      'uri': contextUri,
      'url': contextUri.isEmpty ? '' : 'context://$contextUri',
      'metadata': <String, Object?>{
        if (contextUri.isNotEmpty && sortingCriteria.isNotEmpty)
          'sorting.criteria': sortingCriteria,
      },
      if (contextUri.isEmpty || trackUris.isNotEmpty)
        'pages': [
          {
            'tracks': [
              for (var i = 0; i < trackUris.length; i++)
                {
                  'uri': trackUris[i],
                  // A string in the official client
                  if (i < originalIndexes.length && originalIndexes[i] != null)
                    'metadata': {'original_index': '${originalIndexes[i]}'},
                },
            ],
          },
        ],
    },
    'play_origin': <String, Object?>{},
    'options': {
      'license': 'on-demand',
      'skip_to': {'track_uri': ?trackUri, 'track_index': ?trackIndex},
      'seek_to': ?seekToMs,
      if (paused) 'initially_paused': true,
      'player_options_override': <String, Object?>{
        'repeating_context': ?repeatingContext,
        'repeating_track': ?repeatingTrack,
        // Without it the server reuses the account's last shuffle state: it
        // may serve a shuffled order even though shuffle is off locally
        'shuffling_context': ?shufflingContext,
      },
    },
  });

  /// Play / transfer requests run in send order; only requests that are
  /// still the latest intent are retried. After an HTTP success, waits for
  /// the device state, fetches a snapshot if a push was missed, and resends
  /// at most once.
  Future<void> _runPlaybackCommand(
    Future<void> Function() send,
    bool Function(ConnectCluster) matches, {
    required bool confirm,
  }) async {
    final generation = ++_commandGeneration;
    bool current() => !_disposed && generation == _commandGeneration;
    var revision = _snapshotRevision;
    for (var attempt = 0; attempt < (confirm ? 2 : 1); attempt++) {
      if (!current()) return;
      final sent = _commandTail.then((_) async {
        if (!current()) return;
        revision = _snapshotRevision;
        await send();
      });
      _commandTail = sent.catchError((Object _) {});
      try {
        await sent;
      } on ConnectException catch (e) {
        if (!current()) return;
        final retryable =
            e.statusCode == null ||
            e.statusCode == 404 ||
            (e.statusCode ?? 0) >= 500;
        if (!confirm || !retryable || attempt == 1) rethrow;
      }
      if (!confirm || !current()) return;
      bool applied() => _snapshotRevision > revision && matches(_current);
      if (applied()) return;
      await _waitForState(() => !current() || applied());
      if (!current() || applied()) return;
      try {
        await refresh();
      } on ConnectException catch (_) {
        // The retries below are still gated by the connection-state check.
      }
      if (!current() || applied()) return;
    }
    throw const ConnectException(null, '设备尚未确认播放指令，请检查连接后重试');
  }

  Future<void> _waitForState(bool Function() done) async {
    if (done()) return;
    final ready = Completer<void>();
    final subscription = clusters.listen((_) {
      if (done() && !ready.isCompleted) ready.complete();
    });
    final timer = Timer(confirmationTimeout, () {
      if (!ready.isCompleted) ready.complete();
    });
    try {
      await ready.future;
    } finally {
      timer.cancel();
      await subscription.cancel();
    }
  }

  Future<void> _transport(String deviceId, String endpoint) {
    ++_commandGeneration;
    final sent = _commandTail.then((_) => _command(deviceId, endpoint));
    _commandTail = sent.catchError((Object _) {});
    return sent;
  }

  Future<void> pause(String deviceId) => _transport(deviceId, 'pause');

  Future<void> resume(String deviceId) => _transport(deviceId, 'resume');

  Future<void> skipNext(String deviceId) => _transport(deviceId, 'skip_next');

  Future<void> skipPrevious(String deviceId) =>
      _transport(deviceId, 'skip_prev');

  Future<void> seekTo(String deviceId, int positionMs) =>
      _command(deviceId, 'seek_to', {'value': max(0, positionMs)});

  Future<void> setShuffle(String deviceId, bool value) =>
      _command(deviceId, 'set_shuffling_context', {'value': value});

  Future<void> setRepeat(
    String deviceId, {
    required bool context,
    required bool track,
  }) => _command(deviceId, 'set_options', {
    'repeating_context': context,
    'repeating_track': track,
  });

  /// [volume] is 0 – 1, converted to the server's 0 – 65535.
  Future<void> setVolume(String deviceId, double volume) async {
    _requireOnline();
    await _state.setVolume(
      observerId,
      deviceId,
      (volume.clamp(0.0, 1.0) * 65535).round(),
    );
  }

  /// Releases all resources; unusable afterwards.
  void dispose() {
    if (_disposed) return;
    _disposed = true;
    final id = _dealer.connectionId;
    final wasRegistered = _registered;
    _running = false;
    _resetRegistration();
    for (final sub in _subscriptions) {
      sub.cancel().ignore();
    }
    // Unregistering is best effort; don't wait for the result
    if (wasRegistered && id != null) {
      _state.unregister(observerId, id).catchError((Object _) {}).ignore();
    }
    unawaited(
      _dealer.dispose().whenComplete(() {
        _clusters.close();
        _statusChanges.close();
      }),
    );
  }

  Future<void> _command(
    String deviceId,
    String endpoint, [
    Map<String, Object?> extra = const {},
  ]) async {
    _requireOnline();
    await _state.command(observerId, deviceId, endpoint, extra: extra);
  }

  /// Commands can only be sent while online; returns the current connection
  /// id.
  String _requireOnline() {
    final id = _dealer.connectionId;
    if (_status != ConnectStatus.online || id == null) {
      throw const ConnectException(null, '尚未连接到 Spotify Connect');
    }
    return id;
  }

  // ---- dealer events ----

  void _onDealerMessage(DealerMessage message) {
    if (!_running || message.uri != _clusterUri || message.payloads.isEmpty) {
      return;
    }
    final payload = message.payloads.first;
    if (payload is! Map) return;
    try {
      _applyCluster(ConnectCluster.fromJson(payload.cast<String, dynamic>()));
    } catch (e) {
      // Failed to parse: ignore this push
      debugPrint('[Connect] 集群推送解析失败：$e');
    }
  }

  void _onConnectionId(String id) {
    if (_running) _register(id).ignore();
  }

  void _onDealerStatus(DealerStatus status) {
    debugPrint('[Connect] 遥控 dealer：${status.name}');
    // Disconnected / reconnecting: registration on the old connection id is
    // void; register again once the new id arrives
    if (status != DealerStatus.online) _resetRegistration();
    _refreshStatus();
  }

  // ---- registration ----

  /// Registers the observer on connection [id]; each id is registered only
  /// once (calling again after a failure retries).
  Future<void> _register(String id) {
    final pending = _registration;
    if (pending != null && _registrationId == id) return pending;
    _registerRetryTimer?.cancel();
    _registrationId = id;
    return _registration = _doRegister(id);
  }

  Future<void> _doRegister(String id) async {
    _registerFailed = false;
    _refreshStatus();
    try {
      final cluster = await _state.registerObserver(observerId, id);
      // Stopped in the meantime, or the connection id changed: discard this
      // result
      if (!_running || _dealer.connectionId != id) return;
      _registered = true;
      _registerAttempts = 0;
      _applyCluster(cluster);
      _refreshStatus();
    } catch (e) {
      debugPrint('[Connect] 观察者注册失败：$e');
      if (_running && _dealer.connectionId == id) {
        _registration = null;
        _registerFailed = true;
        _refreshStatus();
        _scheduleRegisterRetry(id);
      }
      rethrow;
    }
  }

  void _scheduleRegisterRetry(String id) {
    var delay = _registerRetryDelay * (1 << min(_registerAttempts, 10));
    if (delay > const Duration(seconds: 60)) {
      delay = const Duration(seconds: 60);
    }
    _registerAttempts++;
    _registerRetryTimer = Timer(delay, () {
      if (_running && !_registered && _dealer.connectionId == id) {
        _register(id).ignore();
      }
    });
  }

  void _resetRegistration() {
    _registerRetryTimer?.cancel();
    _registerRetryTimer = null;
    _registrationId = null;
    _registration = null;
    _registered = false;
    _registerFailed = false;
    _registerAttempts = 0;
  }

  // ---- state and snapshots ----

  String? _lastClusterSummary;

  void _applyCluster(ConnectCluster cluster) {
    if (cluster != ConnectCluster.empty &&
        cluster.serverTimestampMs > 0 &&
        cluster.serverTimestampMs < _current.serverTimestampMs) {
      return;
    }
    ++_snapshotRevision;
    // Log a line only when the active device / device list changes, to debug
    // "a device is missing from the list" and "handoff doesn't go through"
    final summary =
        'active=${cluster.activeDeviceId} '
        'devices=${cluster.devices.map((d) => '${d.name}(${d.id})').join(', ')}';
    if (summary != _lastClusterSummary) {
      _lastClusterSummary = summary;
      debugPrint('[Connect] 集群：$summary');
    }
    _current = cluster;
    _sinceSnapshot
      ..reset()
      ..start();
    if (!_clusters.isClosed) _clusters.add(cluster);
  }

  void _refreshStatus() {
    final next = !_running
        ? ConnectStatus.idle
        : switch (_dealer.status) {
            DealerStatus.idle ||
            DealerStatus.connecting => ConnectStatus.connecting,
            DealerStatus.offline => ConnectStatus.offline,
            DealerStatus.online =>
              _registered
                  ? ConnectStatus.online
                  : _registerFailed
                  ? ConnectStatus.offline
                  : ConnectStatus.connecting,
          };
    if (next == _status) return;
    _status = next;
    if (!_statusChanges.isClosed) _statusChanges.add(next);
  }

  String _deriveObserverId() {
    final deviceId = _deviceId();
    if (_hex40.hasMatch(deviceId)) return 'hobs_${deviceId.toLowerCase()}';
    final random = Random.secure();
    return 'hobs_${List.generate(20, (_) => random.nextInt(256).toRadixString(16).padLeft(2, '0')).join()}';
  }
}
