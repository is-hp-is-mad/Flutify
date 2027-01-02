import 'dart:async';
import 'dart:math';

import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;

import '../../../models/audio_playback_info.dart';
import '../dealer_client.dart';
import 'listening_progress.dart';
import 'track_playback_api.dart';
import 'track_playback_state.dart';

/// The local player that the receiver drives (wired to PlaybackProvider by
/// [PlaybackReceiverHost]).
abstract class ReceiverHost {
  /// Plays the tracks for [order] (state indexes in play order, the first
  /// being current) from [positionMs], stopping there when [paused].
  Future<void> load(
    TpStateMachine machine,
    List<int> order, {
    required int positionMs,
    required bool paused,
  });

  /// When the current track is unchanged, only syncs pause / position; a null
  /// [positionMs] (only repeat / shuffle etc. changed) leaves the position
  /// alone.
  Future<void> sync({required int? positionMs, required bool paused});

  /// The server extended the window around the current track; don't reload
  /// the current audio.
  void updateQueue(TpStateMachine machine, List<int> order);

  /// Shuffle / repeat mode.
  void applyOptions(TpOptions options);

  /// 0–1.
  void setVolume(double volume);

  /// Current local position (ms).
  int get positionMs;
  bool get isAudible;
  AudioPlaybackInfo get audioPlaybackInfo;

  /// The remote moved playback away / logged out: stop on this device.
  Future<void> stop();
}

/// Spotify Connect receiver: makes Flutify show up in other devices' "device
/// list" and play on this device once selected.
///
/// The protocol is track-playback (the same one the Web Player uses; works
/// with free accounts):
/// 1. Open a **separate** dealer connection with the Web token (a different
///    dealer identity from the one used for remote control) and get its
///    connection_id;
/// 2. Register with `POST track-playback/v1/devices`; register again whenever
///    a dealer reconnect yields a new id;
/// 3. The dealer pushes `hm://track-playback/v1/command`: `replace_state`
///    (play / pause / track change / seek all go through it), `set_volume`,
///    `log_out`, `ping`;
/// 4. Local state changes (playback started, paused, resumed, moved to the
///    next state, 30 seconds played) are reported with `PUT …/state`, and the
///    server updates what other devices show accordingly;
/// 5. On [stop], unregister with `DELETE`.
class ConnectReceiver {
  static const String defaultDeviceName = 'Web Player';

  final ReceiverHost host;

  /// Device name: read on every registration; a rename takes effect after
  /// [stop] and [start].
  final String Function() deviceName;
  late final TrackPlaybackApi _api;
  final DealerClient _dealer;

  StreamSubscription<String>? _idSub;
  StreamSubscription<DealerMessage>? _msgSub;
  StreamSubscription<DealerStatus>? _statusSub;
  final Duration registerRetryDelay;
  Timer? _registerRetry;
  String? _registrationId;
  Future<void>? _registration;
  int _registrationEpoch = 0;
  int _registerAttempts = 0;
  bool _started = false;
  bool _registered = false;

  TpStateMachine? _machine;
  int _stateIndex = -1;
  bool _paused = true;
  int _revision = 0;

  /// Whether "30 seconds played" has already been reported for this state.
  final _listening = ListeningProgress();
  final _clock = Stopwatch()..start();

  ConnectReceiver({
    required this.host,
    required this.deviceName,
    required http.Client client,
    required Future<String> Function() webToken,
    required String deviceId,
    DealerClient? dealer,
    this.registerRetryDelay = const Duration(seconds: 2),
  }) : _dealer =
           dealer ??
           DealerClient(
             client: client,
             headers: () async => {
               'Authorization': 'Bearer ${await webToken()}',
               'User-Agent': TrackPlaybackApi.userAgent,
             },
           ) {
    _api = TrackPlaybackApi(
      client: client,
      webToken: webToken,
      deviceId: deviceId,
      spclientHostProvider: () => _dealer.spclientHost,
    );
  }

  String get deviceId => _api.deviceId;

  /// Called on every successful registration (including re-registration
  /// after a dealer reconnect).
  VoidCallback? onRegistered;

  /// Whether this device is selected by the remote and playing (has a
  /// current state).
  bool get isActive => _machine != null && _stateIndex >= 0;

  /// Whether a command from the server would get lost right now: the
  /// connection is down, or has yet to prove that it survived the app being
  /// suspended. The server may still list this device as online.
  bool get isDeaf => _started && (!_registered || _dealer.isChecking);

  /// The current state machine and the playable order from the current
  /// state; null when this is not the active receiver.
  ({TpStateMachine machine, List<int> order})? get window {
    final m = _machine;
    if (m == null || _stateIndex < 0) return null;
    return (machine: m, order: m.playableChain(_stateIndex));
  }

  /// Whether [uri] belongs to the current state machine: once this device
  /// plays a track outside it, the server's context no longer applies.
  bool hasTrack(String uri) =>
      _machine?.tracks.any((t) => t.uri == uri) ?? false;

  void invalidateSession() => _api.invalidate();

  Future<void> start() async {
    if (_started) return;
    _started = true;
    _idSub = _dealer.connectionIds.listen(_register);
    _msgSub = _dealer.messages.listen(_onMessage);
    _statusSub = _dealer.statusChanges.listen((status) {
      if (status != DealerStatus.online) _resetRegistration();
    });
    try {
      await _dealer.connect();
    } catch (e) {
      debugPrint('[Receiver] dealer 连接失败（后台重试）：$e');
    }
  }

  Future<void> stop() async {
    if (!_started) return;
    _started = false;
    final wasRegistered = _registered;
    _resetRegistration();
    await _idSub?.cancel();
    await _msgSub?.cancel();
    await _statusSub?.cancel();
    _clear();
    if (wasRegistered) {
      try {
        await _api.deregister().timeout(const Duration(seconds: 3));
      } catch (e) {
        debugPrint('[Receiver] 注销失败：$e');
      }
    }
    await _dealer.close();
  }

  void _resetRegistration() {
    ++_registrationEpoch;
    ++_revision;
    _registerRetry?.cancel();
    _registerRetry = null;
    _registrationId = null;
    _registration = null;
    _registered = false;
    _registerAttempts = 0;
  }

  Future<void> _register(String connectionId) {
    if (!_started) return Future.value();
    if (_registrationId == connectionId && _registration != null) {
      return _registration!;
    }
    _registerRetry?.cancel();
    _registrationId = connectionId;
    final epoch = ++_registrationEpoch;
    return _registration = _doRegister(connectionId, epoch);
  }

  Future<void> _doRegister(String connectionId, int epoch) async {
    bool current() =>
        _started &&
        epoch == _registrationEpoch &&
        _dealer.connectionId == connectionId;
    try {
      final name = deviceName();
      await _api.register(
        connectionId: connectionId,
        name: name,
        volume: 65535,
        isCurrent: current,
      );
      if (!current()) return;
      _registered = true;
      _registerAttempts = 0;
      debugPrint('[Receiver] 已注册为 Connect 设备「$name」');
      onRegistered?.call();
    } catch (e) {
      if (!current()) return;
      _registration = null;
      _registered = false;
      debugPrint('[Receiver] 注册失败：$e');
      final delay = registerRetryDelay * (1 << min(_registerAttempts++, 4));
      _registerRetry = Timer(delay, () {
        if (current()) unawaited(_register(connectionId));
      });
    }
  }

  void _onMessage(DealerMessage message) {
    if (!_started || message.uri != 'hm://track-playback/v1/command') return;
    for (final raw in message.payloads) {
      if (raw is! Map) continue;
      _performCommand(raw.cast<String, dynamic>());
    }
  }

  void _performCommand(Map<String, dynamic> payload) {
    final type = payload['type'];
    debugPrint('[Receiver] 命令 $type');
    switch (type) {
      case 'replace_state':
        // Same as the official Web Player: the previous state a command is
        // based on (prev_state_ref) must be this device's current state;
        // otherwise the command was issued against a stale state (e.g. this
        // device had just reported another change when the server sent it).
        // Reject it via state_conflict so the server sends the right command,
        // instead of following the stale one. Commands without that field
        // (old format) still run; only a clear mismatch is rejected.
        if (payload.containsKey('prev_state_ref') &&
            !_isCurrentStateRef(payload['prev_state_ref'])) {
          debugPrint(
            '[Receiver] replace_state 基于过期状态 '
            '${payload['prev_state_ref']}，本机为 $_currentStateRef，拒绝',
          );
          _rejectState(_stateRefOf(payload));
          return;
        }
        // track-playback uses an absent/null state_ref to revoke ownership.
        // This is a stop command, not an invalid state machine to ignore.
        if (payload['state_ref'] == null) {
          _clear();
          unawaited(host.stop());
          _report('state_clear', clear: true);
          return;
        }
        final cmd = TpReplaceState.fromJson(payload);
        if (cmd != null) unawaited(_replaceState(cmd));
      case 'set_volume':
        final v = (payload['volume'] as num?)?.toDouble();
        if (v != null) host.setVolume((v / 65535).clamp(0.0, 1.0));
      case 'log_out':
        _clear();
        unawaited(host.stop());
      case 'ping':
        // Include the actual position: reporting 0 makes the progress bar on
        // other devices jump back to the start
        _report('ping', positionMs: isActive ? host.positionMs : 0);
    }
  }

  /// Reference to this device's current state (state_machine_id / state_id /
  /// paused); null when there is no state.
  Map<String, Object>? get _currentStateRef {
    final m = _machine;
    final s = m?.state(_stateIndex);
    if (m == null || s == null) return null;
    return {'state_machine_id': m.id, 'state_id': s.stateId, 'paused': _paused};
  }

  /// Whether [prev] is exactly this device's current state (both having no
  /// state also counts as a match).
  bool _isCurrentStateRef(Object? prev) {
    final cur = _currentStateRef;
    if (prev is! Map) return cur == null;
    return cur != null &&
        prev['state_machine_id'] == cur['state_machine_id'] &&
        prev['state_id'] == cur['state_id'] &&
        (prev['paused'] == true) == cur['paused'];
  }

  /// Reference to the state a replace_state command switches to (used to
  /// report the rejected state via state_conflict).
  static Map<String, Object>? _stateRefOf(Map<String, dynamic> payload) {
    final machine = payload['state_machine'];
    final ref = payload['state_ref'];
    if (machine is! Map || ref is! Map) return null;
    final states = machine['states'];
    final index = ref['state_index'];
    if (states is! List ||
        index is! int ||
        index < 0 ||
        index >= states.length) {
      return null;
    }
    final state = states[index];
    return {
      'state_machine_id': machine['state_machine_id'] ?? '',
      'state_id': state is Map ? state['state_id'] ?? '' : '',
      'paused': ref['paused'] == true,
    };
  }

  final List<Map<String, Object>?> _rejectedStates = [];
  bool _sendingConflict = false;

  /// Reports rejected states and runs the commands the server returns in the
  /// response (matching the official Web Player's `_rejectState`: one request
  /// at a time, at most 5 per request, then handle whatever is queued).
  void _rejectState(Map<String, Object>? rejected) {
    _rejectedStates.add(rejected);
    _sendNextConflict();
  }

  void _sendNextConflict() {
    if (!_registered || _sendingConflict || _rejectedStates.isEmpty) return;
    _sendingConflict = true;
    final batch = _rejectedStates.take(5).toList();
    _rejectedStates.removeRange(0, batch.length);
    _sending = _sending.then((_) async {
      try {
        final cur = _currentStateRef;
        final m = _machine;
        final s = m?.state(_stateIndex);
        final commands = await _api.postStateConflict(
          stateMachineId: cur?['state_machine_id'] as String?,
          stateId: cur?['state_id'] as String?,
          paused: _paused,
          positionMs: host.positionMs,
          durationMs: s == null ? 0 : m!.trackOf(s)?.durationMs ?? 0,
          rejected: [for (final r in batch) ?r],
        );
        debugPrint('[Receiver] 状态冲突 → ${commands.length} 条命令');
        for (final c in commands) {
          _performCommand(c);
        }
      } catch (e) {
        debugPrint('[Receiver] $e');
      } finally {
        _sendingConflict = false;
        _sendNextConflict();
      }
    });
  }

  Future<void> _replaceState(TpReplaceState cmd) async {
    final revision = ++_revision;
    final prev = _currentTrackUri;
    final playable = cmd.machine.playableState(cmd.ref.stateIndex);
    if (playable == null) {
      // All ads / an ad loop with no playable successor: cancel the old load
      // and don't show or play the ads.
      _clear();
      _report('state_clear', clear: true);
      await host.stop();
      return;
    }
    final skippedAd = playable != cmd.ref.stateIndex;
    if (skippedAd) debugPrint('[Receiver] 跳过广告，加载后续曲目');
    _machine = cmd.machine;
    _stateIndex = playable;
    _paused = cmd.ref.paused;
    // Ad progress must not become the start position of later songs.
    final seekTo = skippedAd ? 0 : cmd.seekTo;
    final position = seekTo ?? 0;
    _listening.anchor(
      seekTo ?? host.positionMs,
      _clock.elapsedMilliseconds,
      reset: prev != _currentTrackUri,
    );
    host.applyOptions(cmd.machine.options);
    try {
      if (prev != null && prev == _currentTrackUri) {
        host.updateQueue(cmd.machine, cmd.machine.playableChain(_stateIndex));
        await host.sync(positionMs: seekTo, paused: _paused);
      } else {
        _report('before_track_load', positionMs: position);
        await host.load(
          cmd.machine,
          cmd.machine.playableChain(_stateIndex),
          positionMs: position,
          paused: _paused,
        );
      }
      if (revision != _revision) return;
      _listening.anchor(seekTo ?? host.positionMs, _clock.elapsedMilliseconds);
      _report(
        _paused ? 'pause' : 'started_playing',
        positionMs: seekTo ?? host.positionMs,
      );
    } catch (e) {
      debugPrint('[Receiver] 执行 replace_state 失败：$e');
    }
  }

  String? get _currentTrackUri {
    final m = _machine;
    final s = m?.state(_stateIndex);
    return s == null ? null : m!.trackOf(s)?.uri;
  }

  // ---------------------------------------------------------------------------
  // Local player → server
  // ---------------------------------------------------------------------------

  /// This device moved to track [trackUri] (auto-advance after finishing /
  /// next or previous pressed locally): find the target state via the
  /// transition table and report it. If not found (this device switched to
  /// another song), clear the state; Flutify is no longer the active
  /// receiver.
  void onLocalTrackChanged(String trackUri, {required int durationMs}) {
    final m = _machine;
    final cur = m?.state(_stateIndex);
    if (m == null || cur == null) return;
    if (_currentTrackUri == trackUri) return;
    int? target;
    for (final (ref, backwards) in [
      (cur.advance, false),
      (cur.skipNext, false),
      (cur.skipPrev, true),
    ]) {
      final index = ref == null
          ? null
          : m.playableState(ref.stateIndex, backwards: backwards);
      final s = index == null ? null : m.state(index);
      if (s != null && m.trackOf(s)?.uri == trackUri) {
        target = index;
        break;
      }
    }
    if (target == null) {
      debugPrint('[Receiver] 本机改播状态机外的曲目，退出 Connect 播放');
      _clear();
      _report('state_clear', clear: true);
      return;
    }
    _stateIndex = target;
    _revision++;
    _listening.anchor(0, _clock.elapsedMilliseconds, reset: true);
    _report('started_playing', positionMs: 0, durationMs: durationMs);
  }

  void onLocalPausedChanged(
    bool paused, {
    required int positionMs,
    required int durationMs,
  }) {
    if (!isActive || paused == _paused) return;
    _paused = paused;
    _listening.anchor(positionMs, _clock.elapsedMilliseconds);
    _report(
      paused ? 'pause' : 'resume',
      positionMs: positionMs,
      durationMs: durationMs,
    );
  }

  void onLocalSeek(int fromMs, int toMs, {required int durationMs}) {
    if (!isActive) return;
    _listening.anchor(toMs, _clock.elapsedMilliseconds);
    _report(
      'seek',
      positionMs: toMs,
      durationMs: durationMs,
      previousPositionMs: fromMs,
    );
  }

  void onLocalProgress(int positionMs, {required int durationMs}) {
    if (!isActive ||
        !_listening.sample(
          positionMs,
          _clock.elapsedMilliseconds,
          playing: !_paused && host.isAudible,
        )) {
      return;
    }
    _report(
      'played_threshold_reached',
      positionMs: positionMs,
      durationMs: durationMs,
    );
  }

  /// The server queue (connect-state cluster) changed but the local state
  /// machine hasn't caught up (e.g. another device added to the queue via the
  /// Web API, while the next track in the state machine window is still the
  /// old one): report the current state once so the server returns the
  /// latest state machine in its response. Local playback is not changed; a
  /// state machine in the response that doesn't match the current track is
  /// still not adopted.
  void refreshState() {
    if (!isActive || !_registered) return;
    _report('ping', positionMs: host.positionMs);
  }

  void onLocalVolume(double volume) {
    if (!isActive) return;
    unawaited(
      _api
          .putVolume((volume * 65535).round())
          .catchError((Object e) => debugPrint('[Receiver] $e')),
    );
  }

  void _clear() {
    _revision++;
    _machine = null;
    _stateIndex = -1;
    _paused = true;
    _listening.anchor(0, _clock.elapsedMilliseconds, reset: true);
  }

  void _report(
    String debugSource, {
    int positionMs = 0,
    int? durationMs,
    int? previousPositionMs,
    bool clear = false,
  }) {
    if (!_registered) return;
    final revision = _revision;
    // Send serially: each one must reference the new state machine returned
    // by the previous response; concurrent sends would reference a stale
    // state_id
    _sending = _sending.then((_) async {
      if (revision != _revision || !_registered) return;
      final m = _machine;
      final s = m?.state(_stateIndex);
      final duration =
          durationMs ?? (s == null ? 0 : m!.trackOf(s)?.durationMs ?? 0);
      try {
        final res = await _api.putState(
          debugSource: debugSource,
          stateMachineId: clear ? null : m?.id,
          stateId: clear ? null : s?.stateId,
          paused: _paused,
          positionMs: positionMs,
          durationMs: duration,
          previousPositionMs: previousPositionMs,
          audio: clear || debugSource == 'before_track_load'
              ? const AudioPlaybackInfo()
              : host.audioPlaybackInfo,
        );
        debugPrint(
          '[Receiver] 汇报 $debugSource（${s?.stateId}, paused=$_paused, ${positionMs}ms）'
          '→ ${res == null ? '空响应' : res.keys.join(',')}',
        );
        if (revision == _revision && !clear) _adoptMachine(res);
      } catch (e) {
        debugPrint('[Receiver] $e');
      }
    });
  }

  Future<void> _sending = Future.value();

  /// A new state machine in a report response (the server extended the
  /// tracks before and after): replace the state machine and map back to the
  /// current state by state_id, without reloading.
  void _adoptMachine(Map<String, dynamic>? res) {
    if (res == null) return;
    final next = TpStateMachine.fromJson(res['state_machine']);
    if (next == null) return;
    final ref = TpStateRef.fromJson(res['updated_state_ref']);
    final curId = _machine?.state(_stateIndex)?.stateId;
    final index =
        ref?.stateIndex ?? next.states.indexWhere((s) => s.stateId == curId);
    final state = next.state(index);
    if (state == null || next.trackOf(state)?.uri != _currentTrackUri) {
      debugPrint(
        '[Receiver] 新状态机对不上当前曲目，未采用（index=$index, '
        '${next.states.length} 个状态）',
      );
      return;
    }
    _machine = next;
    _stateIndex = index;
    final order = next.playableChain(index);
    debugPrint('[Receiver] 采用新状态机：当前之后还有 ${order.length - 1} 首');
    host.updateQueue(next, order);
  }
}
