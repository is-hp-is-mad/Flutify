// The registration, activation and update rules follow librespot's Connect
// implementation (MIT License, Copyright (c) 2015 Paul Lietar). See
// THIRD_PARTY_NOTICES.md.
import 'dart:async';
import 'dart:convert';
import 'dart:math';

import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;

import '../connect_state_client.dart' show ConnectException;
import '../dealer_client.dart';
import 'device_player_state.dart';
import 'player_command.dart';

/// The player behind a [ConnectStateDevice].
abstract interface class ConnectDeviceHost {
  /// What is playing right now.
  DevicePlayerState get state;
  double get volume;

  /// Starts carrying out [command]; false when it can't be done.
  bool handle(PlayerCommand command);
  void setVolume(double volume);

  /// Another device took over: stop making sound.
  void deactivated();
}

/// Makes this app a Spotify Connect device in a Desktop session.
///
/// It is the counterpart of `ConnectReceiver`, which speaks the web player's
/// protocol. There the server keeps the queue; here the device does: it
/// reports its state to `connect-state/v1/devices/{id}` and gets commands over
/// the dealer connection.
///
/// - [start] keeps the device registered, across reconnects, until [stop].
/// - [stateChanged] is called after every local change. Reports are merged,
///   and skipped when other devices would not see a difference.
/// - The device becomes active when it starts playing or is told to, and
///   inactive when the cluster names another active device.
class ConnectStateDevice {
  ConnectStateDevice({
    required this.host,
    required this.describe,
    required http.Client client,
    required Future<Map<String, String>> Function() headers,
    DealerClient? dealer,
    this.updateDelay = const Duration(milliseconds: 200),
    this.volumeDelay = const Duration(milliseconds: 500),
    this.retryDelay = const Duration(seconds: 5),
    int Function()? nowMs,
  }) : _client = client,
       _headers = headers,
       _dealer = dealer ?? DealerClient(client: client, headers: headers),
       _nowMs = nowMs ?? (() => DateTime.now().millisecondsSinceEpoch) {
    _subscriptions = [
      _dealer.connectionIds.listen((_) => _register()),
      _dealer.messages.listen(_onMessage),
      _dealer.requests.listen(_onRequest),
    ];
  }

  static const String _commandIdent = 'hm://connect-state/v1/player/command';
  static const String _clusterUri = 'hm://connect-state/v1/cluster';
  static const String _volumeUri = 'hm://connect-state/v1/connect/volume';

  /// A position this far from where it should be by now is a seek.
  static const int _seekToleranceMs = 2000;

  /// How long after taking over a cluster naming the previous device may still
  /// be on its way.
  static const int _takeoverGraceMs = 8000;

  final ConnectDeviceHost host;
  final DeviceDescription Function() describe;
  final http.Client _client;
  final Future<Map<String, String>> Function() _headers;
  final DealerClient _dealer;
  final int Function() _nowMs;
  final Duration updateDelay;
  final Duration volumeDelay;
  final Duration retryDelay;
  late final List<StreamSubscription<Object?>> _subscriptions;

  bool _running = false;
  bool _registered = false;
  int _messageId = 0;
  final String _sessionId = _randomHex(16);

  int? _activeSinceMs;

  /// The cluster has named this device active since it took over.
  bool _takeoverSeen = false;

  String _lastCommandDevice = '';
  int _lastCommandId = 0;

  Timer? _updateTimer;
  Timer? _volumeTimer;
  Timer? _retryTimer;
  int _failures = 0;
  bool _sending = false;
  PutStateReason? _pending;

  String? _reportedSignature;
  double? _reportedVolume;
  int _reportedPositionMs = 0;
  int _reportedAtMs = 0;
  bool _reportedPlaying = false;

  String _playbackId = '';
  String? _playbackOf;

  bool get isRunning => _running;
  bool get isRegistered => _registered;
  bool get isActive => _activeSinceMs != null;

  Future<void> start() async {
    if (_running) return;
    _running = true;
    try {
      await _dealer.connect();
    } catch (e) {
      // The dealer keeps retrying by itself
      debugPrint('[Device] 连接失败，稍后重试：$e');
    }
  }

  Future<void> stop() async {
    if (!_running) return;
    _running = false;
    _cancelTimers();
    final id = _dealer.connectionId;
    final wasRegistered = _registered;
    _registered = false;
    _activeSinceMs = null;
    _reportedSignature = null;
    if (wasRegistered && id != null) {
      try {
        await _send(
          'DELETE',
          '/connect-state/v1/devices/${describe().id}',
          connectionId: id,
        ).timeout(const Duration(seconds: 3));
      } catch (_) {}
    }
    await _dealer.close();
  }

  Future<void> dispose() async {
    await stop();
    for (final subscription in _subscriptions) {
      await subscription.cancel();
    }
    await _dealer.dispose();
  }

  void _cancelTimers() {
    _updateTimer?.cancel();
    _volumeTimer?.cancel();
    _retryTimer?.cancel();
    _updateTimer = _volumeTimer = _retryTimer = null;
    _pending = null;
  }

  // ---------------------------------------------------------------------------
  // Reporting
  // ---------------------------------------------------------------------------

  /// The local player or its queue changed.
  void stateChanged() {
    if (!_running) return;
    if (!isActive && host.state.playing) _activate();
    if (!_registered) return;
    if (host.volume != _reportedVolume) {
      _volumeTimer ??= Timer(volumeDelay, () {
        _volumeTimer = null;
        if (host.volume != _reportedVolume) {
          _report(PutStateReason.volumeChanged);
        }
      });
    }
    if (!isActive) return;
    _updateTimer ??= Timer(updateDelay, () {
      _updateTimer = null;
      if (_differs(host.state)) _report(PutStateReason.playerStateChanged);
    });
  }

  /// Whether other devices would notice the change from the last report.
  bool _differs(DevicePlayerState state) {
    if (state.signature != _reportedSignature) return true;
    final expected = _reportedPlaying
        ? _reportedPositionMs + (_nowMs() - _reportedAtMs)
        : _reportedPositionMs;
    return (state.positionMs - expected).abs() > _seekToleranceMs;
  }

  void _activate() {
    if (isActive) return;
    _activeSinceMs = _nowMs();
    _takeoverSeen = false;
    _reportedSignature = null;
  }

  void _register() {
    if (!_running) return;
    _registered = false;
    _report(PutStateReason.newDevice);
  }

  /// Sends the current state. Requests go out one at a time; what changes
  /// meanwhile goes out in one more.
  void _report(PutStateReason reason) {
    if (_pending != PutStateReason.newDevice) _pending = reason;
    if (!_sending) unawaited(_drain());
  }

  Future<void> _drain() async {
    _sending = true;
    try {
      while (_running) {
        final reason = _pending;
        final id = _dealer.connectionId;
        if (reason == null || id == null) return;
        _pending = null;
        try {
          await _putState(reason, id);
          _failures = 0;
        } catch (e) {
          debugPrint('[Device] 上报状态失败（${reason.name}）：$e');
          if (!_running || _dealer.connectionId != id) return;
          if (_pending == null || reason == PutStateReason.newDevice) {
            _pending = reason;
          }
          // 5 s, 10 s, … up to 160 s
          final delay = retryDelay * (1 << min(_failures++, 5));
          _retryTimer ??= Timer(delay, () {
            _retryTimer = null;
            if (_pending != null && !_sending) unawaited(_drain());
          });
          return;
        }
      }
    } finally {
      _sending = false;
    }
  }

  Future<void> _putState(PutStateReason reason, String connectionId) async {
    final device = describe();
    final state = host.state;
    final volume = host.volume;
    final now = _nowMs();
    final uri = state.track?.uri;
    if (uri != _playbackOf) {
      _playbackOf = uri;
      _playbackId = _randomHex(16);
    }
    final signature = state.signature;
    final response = await _send(
      'PUT',
      '/connect-state/v1/devices/${device.id}',
      connectionId: connectionId,
      body: putStateRequest(
        device: device,
        // A device that isn't in use has nothing to report
        state: isActive ? state : const DevicePlayerState(),
        volume: volume,
        reason: reason,
        active: isActive,
        messageId: ++_messageId,
        nowMs: now,
        sessionId: _sessionId,
        playbackId: _playbackId,
        lastCommandDevice: _lastCommandDevice,
        lastCommandId: _lastCommandId,
        activeSinceMs: _activeSinceMs,
      ),
    );
    if (!_running || _dealer.connectionId != connectionId) return;
    _reportedVolume = volume;
    if (isActive) {
      _reportedSignature = signature;
      _reportedPositionMs = state.positionMs;
      _reportedAtMs = now;
      _reportedPlaying = state.playing;
    }
    if (reason == PutStateReason.newDevice) {
      _registered = true;
      debugPrint('[Device] 已注册为播放设备：${device.name}');
      _onCluster(response.bodyBytes);
      stateChanged();
    }
  }

  Future<http.Response> _send(
    String method,
    String path, {
    required String connectionId,
    Uint8List? body,
  }) async {
    final request = http.Request(method, _uri(path));
    request.headers.addAll({
      ...await _headers(),
      'X-Spotify-Connection-Id': connectionId,
      if (body != null) ...{
        'Content-Type': 'application/x-protobuf',
        'Accept': 'application/x-protobuf',
      },
    });
    if (body != null) request.bodyBytes = body;
    final response = await _client
        .send(request)
        .then(http.Response.fromStream)
        .timeout(const Duration(seconds: 15));
    if (response.statusCode < 200 || response.statusCode >= 300) {
      throw ConnectException.fromStatus(response.statusCode);
    }
    return response;
  }

  Uri _uri(String path) => Uri.parse(
    'https://${_dealer.spclientHost ?? DealerClient.defaultSpclientHost}$path',
  );

  /// GETs JSON from spclient, for looking contexts up.
  Future<Object?> getJson(String path) async {
    final response = await _client
        .get(_uri(path), headers: await _headers())
        .timeout(const Duration(seconds: 15));
    if (response.statusCode != 200) {
      throw ConnectException.fromStatus(response.statusCode);
    }
    return jsonDecode(utf8.decode(response.bodyBytes));
  }

  // ---------------------------------------------------------------------------
  // Incoming
  // ---------------------------------------------------------------------------

  void _onMessage(DealerMessage message) {
    if (!_running) return;
    final bytes = message.payloads.whereType<Uint8List>().firstOrNull;
    if (bytes == null) return;
    if (message.uri.startsWith(_clusterUri)) {
      final cluster = clusterOfUpdate(bytes);
      if (cluster != null) _onCluster(cluster);
    } else if (message.uri.startsWith(_volumeUri)) {
      final raw = volumeOfCommand(bytes);
      host.setVolume(
        (raw / DeviceDescription.maxVolume).clamp(0, 1).toDouble(),
      );
      stateChanged();
    }
  }

  void _onCluster(Uint8List cluster) {
    final since = _activeSinceMs;
    if (since == null) return;
    final active = activeDeviceOf(cluster);
    if (active == describe().id) {
      _takeoverSeen = true;
      return;
    }
    if (active == null) return;
    // This device has just taken over: the server may not know yet
    if (!_takeoverSeen && _nowMs() - since < _takeoverGraceMs) return;
    debugPrint('[Device] 播放已转到其他设备');
    _activeSinceMs = null;
    _reportedSignature = null;
    _updateTimer?.cancel();
    _updateTimer = null;
    host.deactivated();
    final id = _dealer.connectionId;
    if (id == null) return;
    unawaited(
      _send(
        'PUT',
        '/connect-state/v1/devices/${describe().id}/inactive?notify=false',
        connectionId: id,
      ).then<void>((_) {}, onError: (_) {}),
    );
  }

  void _onRequest(DealerRequest request) {
    if (!_running) return;
    if (!request.ident.startsWith(_commandIdent)) {
      request.reply(success: false);
      return;
    }
    final payload = request.payload;
    final command = PlayerCommand.parse(payload['command']);
    if (command == null) {
      final raw = payload['command'];
      debugPrint(
        '[Device] 不支持的指令：${raw is Map ? raw['endpoint'] : raw.runtimeType}',
      );
      request.reply(success: false);
      return;
    }
    debugPrint('[Device] 收到指令：${command.runtimeType}');
    _lastCommandDevice = payload['sent_by_device_id'] as String? ?? '';
    _lastCommandId = (payload['message_id'] as num?)?.toInt() ?? 0;
    final accepted = host.handle(command);
    request.reply(success: accepted);
    if (accepted && (command is PlayCommand || command is TransferCommand)) {
      _activate();
    }
    // The sender waits to see its command id come back, even when nothing
    // else changed
    if (isActive) {
      _reportedSignature = null;
      stateChanged();
    }
  }

  static String _randomHex(int bytes) {
    final random = Random.secure();
    return [
      for (var i = 0; i < bytes; i++)
        random.nextInt(256).toRadixString(16).padLeft(2, '0'),
    ].join();
  }
}
