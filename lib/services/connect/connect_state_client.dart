import 'dart:convert';

import 'package:http/http.dart' as http;

import '../../core/rust_core.dart';
import '../../models/connect_cluster.dart';
import '../../src/rust/api/backend.dart' as rust;
import '../network/retry_after_cooldown.dart';
import '../rust_backend_bridge.dart';

/// A failed Connect request. A null [statusCode] means no HTTP response was
/// received (network error / parse failure / not connected).
class ConnectException implements Exception {
  final int? statusCode;
  final String message;

  const ConnectException(this.statusCode, this.message);

  /// A short Chinese description for the status code.
  factory ConnectException.fromStatus(int statusCode) {
    final message = switch (statusCode) {
      401 => '登录已过期，请重新登录',
      403 => '无法控制该设备（免费账号可能受限）',
      404 => '设备已离线或不可用',
      429 => '请求过于频繁，请稍后再试',
      >= 500 => 'Spotify 服务暂时不可用',
      _ => '操作失败',
    };
    return ConnectException(statusCode, message);
  }

  @override
  String toString() =>
      statusCode == null ? message : '$message（HTTP $statusCode）';
}

/// The spclient `connect-state/v1` API: register / unregister the hidden
/// observer, plus transfer, playback commands and volume.
///
/// Contract:
/// - Every request carries the session headers [_headers] and
///   `X-Spotify-Connection-Id` (the dealer connection id); register /
///   unregister pass it explicitly, control commands use [_connectionId]
///   (throwing [ConnectException] when not connected);
/// - A control command's `from` is this device's observer id (`hobs_…`) and
///   `to` is the target device id;
/// - 2xx counts as success; anything else throws [ConnectException];
/// - The register response has no content-type but its body is JSON, so it
///   is parsed from bytes without looking at the headers.
class ConnectStateClient {
  final http.Client _client;
  final Future<Map<String, String>> Function() _headers;
  final String Function() _spclientHost;
  final String? Function() _connectionId;
  final RetryAfterCooldown _cooldown;
  final bool useRustBackend;

  /// Whether the Rust session is the one to send with. Asked per request: it
  /// is a Web session, so Desktop API sessions send from Dart.
  final bool Function() _useRustSession;
  int _cooldownStatus = 429;

  ConnectStateClient({
    required this._client,
    required this._headers,
    required this._spclientHost,
    required this._connectionId,
    DateTime Function()? now,
    this.useRustBackend = false,
    bool Function()? useRustSession,
  }) : _cooldown = RetryAfterCooldown(now: now),
       _useRustSession = useRustSession ?? (() => true);

  /// Registers a hidden observer (receives state only and doesn't show up in
  /// other devices' lists) and returns the full cluster.
  Future<ConnectCluster> registerObserver(
    String observerId,
    String connectionId,
  ) async {
    final res = await _send(
      'PUT',
      '/connect-state/v1/devices/${Uri.encodeComponent(observerId)}',
      connectionId: connectionId,
      body: {
        'member_type': 'CONNECT_STATE',
        'device': {
          'device_info': {
            'capabilities': {
              'can_be_player': false,
              'hidden': true,
              'needs_full_player_state': true,
            },
          },
        },
      },
    );
    try {
      final json = jsonDecode(utf8.decode(res.bodyBytes));
      if (json is Map) {
        return ConnectCluster.fromJson(json.cast<String, dynamic>());
      }
    } catch (_) {}
    throw ConnectException(res.statusCode, '无法解析设备状态');
  }

  /// Unregisters the observer (204).
  Future<void> unregister(String observerId, String connectionId) => _send(
    'DELETE',
    '/connect-state/v1/devices/${Uri.encodeComponent(observerId)}',
    connectionId: connectionId,
  );

  /// Transfers playback to [to]; when [play] is false it stays paused on
  /// arrival.
  Future<void> transfer(String from, String to, {bool play = true}) => _send(
    'POST',
    '/connect-state/v1/connect/transfer/from/${Uri.encodeComponent(from)}/to/${Uri.encodeComponent(to)}',
    body: {
      'transfer_options': {'restore_paused': play ? 'restore' : 'pause'},
    },
  );

  /// Sends a playback command to [to]:
  /// `{"command":{"endpoint":…, ...extra}}`.
  Future<void> command(
    String from,
    String to,
    String endpoint, {
    Map<String, Object?> extra = const {},
  }) => _send(
    'POST',
    '/connect-state/v1/player/command/from/${Uri.encodeComponent(from)}/to/${Uri.encodeComponent(to)}',
    body: {
      'command': {'endpoint': endpoint, ...extra},
    },
  );

  /// Sets the volume of [to]; [raw] is 0 – 65535 (out-of-range values are
  /// clamped).
  Future<void> setVolume(String from, String to, int raw) => _send(
    'PUT',
    '/connect-state/v1/connect/volume/from/${Uri.encodeComponent(from)}/to/${Uri.encodeComponent(to)}',
    body: {'volume': raw.clamp(0, 65535)},
  );

  String _requireConnectionId() {
    final id = _connectionId();
    if (id == null || id.isEmpty) {
      throw const ConnectException(null, '尚未连接到 Spotify Connect');
    }
    return id;
  }

  /// When [connectionId] is empty, uses the current dealer connection id.
  Future<http.Response> _send(
    String method,
    String path, {
    String? connectionId,
    Map<String, Object?>? body,
  }) async {
    _checkCooldown();
    final connId = connectionId ?? _requireConnectionId();
    if (useRustBackend && RustCore.ready && _useRustSession()) {
      // The Rust side reports failures as a plain string; callers only
      // handle ConnectException (and fall back to local playback on it).
      try {
        final proxy = await RustBackendBridge.proxyForUrl(
          'https://${_spclientHost()}$path',
        );
        if (proxy != null) {
          final raw = await rust.rustConnectStateRequest(
            spclientHost: _spclientHost(),
            method: method,
            path: path,
            connectionId: connId,
            bodyJson: body == null ? null : jsonEncode(body),
            proxy: proxy,
          );
          if (raw.status < 200 || raw.status >= 300) {
            throw ConnectException.fromStatus(raw.status);
          }
          return http.Response.bytes(raw.body, raw.status);
        }
      } on ConnectException {
        rethrow;
      } catch (_) {
        throw const ConnectException(null, '网络错误，无法连接 Spotify');
      }
    }
    final request = http.Request(
      method,
      Uri.parse('https://${_spclientHost()}$path'),
    );
    final http.Response res;
    try {
      request.headers.addAll({
        ...await _headers().timeout(const Duration(seconds: 10)),
        'Content-Type': 'application/json',
        'X-Spotify-Connection-Id': connId,
      });
      _checkCooldown(); // Another request may have been limited while awaiting credentials.
      if (body != null) request.body = jsonEncode(body);
      res = await _client
          .send(request)
          .then(http.Response.fromStream)
          .timeout(const Duration(seconds: 10));
    } on ConnectException {
      rethrow;
    } catch (_) {
      throw const ConnectException(null, '网络错误，无法连接 Spotify');
    }
    if (_cooldown.observe(res)) _cooldownStatus = res.statusCode;
    if (res.statusCode < 200 || res.statusCode >= 300) {
      throw ConnectException.fromStatus(res.statusCode);
    }
    return res;
  }

  void _checkCooldown() {
    if (_cooldown.active) throw ConnectException.fromStatus(_cooldownStatus);
  }
}
