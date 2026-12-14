import 'dart:convert';
import 'dart:typed_data';

import 'package:http/http.dart' as http;
import '../../../core/rust_core.dart';
import '../../../models/audio_playback_info.dart';
import '../../../src/rust/api/backend.dart' as rust;
import '../../auth/auth_constants.dart';
import '../../auth/client_profile.dart';
import '../../rust_backend_bridge.dart';

/// The track-playback device API (`{spclient}/track-playback/v1/devices…`).
///
/// Contract:
/// - Must use the **Web Player identity**: Web token (sp_dc + TOTP) + Web
///   client-token (`js_sdk_data`), plus the Web Player's `app-platform` /
///   `spotify-app-version` / Origin / Referer; registering with a desktop
///   token is rejected.
/// - The client-token is requested per [deviceId] and cached, with concurrent
///   calls merged into one request; when the server gives a lifetime it is
///   renewed before expiry, and when auth is rejected (401) [invalidate]
///   requests a new one; on 403 the state is kept and left to the caller.
/// - Every report carries an increasing `seq_num`, starting from the
///   `initial_seq_num` in the register response.
class TrackPlaybackApi {
  static const String webClientId = 'd8a5ed958d274c2e8ee717e6a4b0971d';
  static const String webClientVersion = '1.3.5.31.ga27a71fef885';

  /// UA for the receiver's dealer connection and register API: based on the
  /// platform the receiver declares (see
  /// [SpotifyAuthConstants.connectReceiverOs]).
  static String get userAgent => SpotifyAuthConstants.webUserAgentForPlatform(
    SpotifyAuthConstants.connectReceiverOs,
  );

  final http.Client _client;
  final Future<String> Function() _webToken;
  final String deviceId;

  /// The declared platform (`windows` / `macos` / `linux`), which decides the
  /// UA, the client-token and the device type in the registration.
  final String operatingSystem;
  final String _spclientHost;
  final String? Function()? _spclientHostProvider;
  final DateTime Function() _now;

  String get spclientHost => _spclientHostProvider?.call() ?? _spclientHost;

  String? _clientToken;
  DateTime? _clientTokenRefreshAt;
  Future<String>? _clientTokenInFlight;
  int _clientTokenGeneration = 0;
  int _seq = 0;

  TrackPlaybackApi({
    required this._client,
    required this._webToken,
    required this.deviceId,
    String? operatingSystem,
    this._spclientHost = 'gae2-spclient.spotify.com',
    this._spclientHostProvider,
    DateTime Function()? now,
  }) : operatingSystem =
           operatingSystem ?? SpotifyAuthConstants.connectReceiverOs,
       _now = now ?? DateTime.now;

  void invalidate() {
    ++_clientTokenGeneration;
    _clientToken = null;
    _clientTokenRefreshAt = null;
    _clientTokenInFlight = null;
  }

  Future<Map<String, String>> headers() async => {
    'Authorization':
        'Bearer ${await _webToken().timeout(const Duration(seconds: 10))}',
    'client-token': await _ensureClientToken(),
    'User-Agent': SpotifyAuthConstants.webUserAgentForPlatform(operatingSystem),
    'Origin': 'https://open.spotify.com',
    'Referer': 'https://open.spotify.com/',
    'app-platform': 'WebPlayer',
    'spotify-app-version': webClientVersion,
    'Content-Type': 'application/json',
  };

  Future<String> _ensureClientToken() {
    final cached = _clientToken;
    final refreshAt = _clientTokenRefreshAt;
    if (cached != null && (refreshAt == null || _now().isBefore(refreshAt))) {
      return Future.value(cached);
    }
    final existing = _clientTokenInFlight;
    if (existing != null) return existing;
    late final Future<String> pending;
    pending = _requestClientToken(_clientTokenGeneration).whenComplete(() {
      if (identical(_clientTokenInFlight, pending)) {
        _clientTokenInFlight = null;
      }
    });
    return _clientTokenInFlight = pending;
  }

  Future<String> _requestClientToken(int generation) async {
    final res = await _client
        .post(
          Uri.parse('https://clienttoken.spotify.com/v1/clienttoken'),
          headers: {
            'content-type': 'application/json',
            'accept': 'application/json',
            'User-Agent': SpotifyAuthConstants.webUserAgentForPlatform(
              operatingSystem,
            ),
          },
          body: jsonEncode({
            'client_data': {
              'client_version': webClientVersion,
              'client_id': webClientId,
              'js_sdk_data': SpotifyClientProfile.web.jsSdkData(
                deviceId,
                operatingSystem: operatingSystem,
              ),
            },
          }),
        )
        .timeout(const Duration(seconds: 10));
    if (generation != _clientTokenGeneration) return _ensureClientToken();
    if (res.statusCode != 200) {
      throw StateError(
        'Requesting the web client token failed: HTTP ${res.statusCode}',
      );
    }
    final granted =
        (jsonDecode(utf8.decode(res.bodyBytes)) as Map)['granted_token']
            as Map?;
    final token = granted?['token'];
    if (token is! String || token.isEmpty) {
      throw StateError(
        'Requesting the web client token failed: HTTP ${res.statusCode}',
      );
    }
    final deadlines = [
      granted?['refresh_after_seconds'],
      granted?['expires_after_seconds'],
    ].whereType<int>().where((seconds) => seconds >= 0).toList()..sort();
    // Without a TTL, cache briefly; a short TTL must still expire, and no
    // later than expires_after.
    final ttl = deadlines.isEmpty ? 300 : deadlines.first;
    final refreshIn = (ttl - (ttl ~/ 10).clamp(1, 60)).clamp(0, ttl);
    _clientTokenRefreshAt = _now().add(Duration(seconds: refreshIn));
    return _clientToken = token;
  }

  Uri _uri(String path) =>
      Uri.https(spclientHost, '/track-playback/v1/devices$path');

  Future<({int statusCode, Uint8List bodyBytes})> _send(
    String method,
    String path,
    String body,
  ) async {
    if (RustCore.ready) {
      final proxy = await RustBackendBridge.proxyForUrl(
        'https://$spclientHost',
      );
      if (proxy != null) {
        try {
          final bearerToken = await _webToken().timeout(
            const Duration(seconds: 10),
          );
          final clientToken = await _ensureClientToken();
          final raw = await rust.rustTrackPlaybackRequest(
            spclientHost: spclientHost,
            method: method,
            path: '/track-playback/v1/devices$path',
            bearerToken: bearerToken,
            clientToken: clientToken,
            appVersion: webClientVersion,
            proxy: proxy,
            bodyJson: body,
          );
          return (statusCode: raw.status, bodyBytes: raw.body);
        } catch (_) {}
      }
    }
    final uri = _uri(path);
    final req = http.Request(method, uri)
      ..headers.addAll(await headers())
      ..body = body;
    final streamed = await _client
        .send(req)
        .timeout(const Duration(seconds: 10));
    final res = await http.Response.fromStream(streamed);
    return (statusCode: res.statusCode, bodyBytes: res.bodyBytes);
  }

  /// Registers as a receiver; [connectionId] comes from the dealer connection
  /// opened with the same Web token.
  Future<void> register({
    required String connectionId,
    required String name,
    required int volume,
    bool Function()? isCurrent,
  }) async {
    final payload = jsonEncode({
      'device': {
        'brand': 'spotify',
        'capabilities': {
          'change_volume': true,
          'enable_play_token': true,
          'supports_file_media_type': true,
          'play_token_lost_behavior': 'pause',
          'disable_connect': false,
          'audio_podcasts': true,
          'video_playback': false,
          'manifest_formats': [
            'file_ids_mp3',
            'file_urls_mp3',
            'file_urls_external',
            'file_ids_mp4',
            'file_ids_mp4_dual',
          ],
        },
        'device_id': deviceId,
        'device_type': SpotifyAuthConstants.jsSdkPlatformFor(
          operatingSystem,
        ).deviceType,
        'metadata': {},
        'model': 'web_player',
        'name': name,
        'platform_identifier': SpotifyAuthConstants.webPlatformIdentifierFor(
          operatingSystem,
        ),
        'is_group': false,
      },
      'outro_endcontent_snooping': false,
      'connection_id': connectionId,
      'client_version': 'harmony:4.62.0',
      'volume': volume,
    });
    final res = await _send('POST', '', payload);
    if (isCurrent != null && !isCurrent()) return;
    _check(res, '注册');
    _seq =
        ((jsonDecode(utf8.decode(res.bodyBytes)) as Map)['initial_seq_num']
                as num?)
            ?.toInt() ??
        0;
  }

  /// Reports the current state; an empty [stateMachineId] means "no state"
  /// (stopped / playing something else on this device).
  ///
  /// The response may carry a new state machine (the server extended the
  /// tracks before and after on report), returned to the caller as is.
  Future<Map<String, dynamic>?> putState({
    required String debugSource,
    String? stateMachineId,
    String? stateId,
    bool paused = false,
    int positionMs = 0,
    int durationMs = 0,
    int? previousPositionMs,
    AudioPlaybackInfo audio = const AudioPlaybackInfo(),
  }) async {
    final payload = jsonEncode({
      'seq_num': ++_seq,
      'state_ref': stateMachineId == null
          ? null
          : {
              'state_machine_id': stateMachineId,
              'state_id': stateId,
              'paused': paused,
            },
      'sub_state': {
        'playback_speed': paused ? 0 : 1,
        'position': positionMs,
        'duration': durationMs,
        'media_type': 'AUDIO',
        'bitrate': ?audio.bitrate,
        'format': ?audio.format,
      },
      'previous_position': ?previousPositionMs,
      'debug_source': debugSource,
    });
    final res = await _send('PUT', '/$deviceId/state', payload);
    _check(res, '汇报 $debugSource');
    if (res.bodyBytes.isEmpty) return null;
    final json = jsonDecode(utf8.decode(res.bodyBytes));
    return json is Map<String, dynamic> ? json : null;
  }

  /// Rejects a replace_state that doesn't match this device's current state
  /// (its `prev_state_ref` is not the current state): sends this device's
  /// current state and the rejected [rejected] state reference, and the
  /// server responds with the commands to run. Matches the official Web
  /// Player's `state_conflict`; returns the `commands` from the response.
  Future<List<Map<String, dynamic>>> postStateConflict({
    String? stateMachineId,
    String? stateId,
    bool paused = true,
    int positionMs = 0,
    int durationMs = 0,
    required List<Map<String, dynamic>> rejected,
  }) async {
    final payload = jsonEncode({
      'seq_nums': [for (var i = 0; i < rejected.length; i++) ++_seq],
      'state_ref': stateMachineId == null
          ? null
          : {
              'state_machine_id': stateMachineId,
              'state_id': stateId,
              'paused': paused,
            },
      'sub_state': {
        'playback_speed': paused ? 0 : 1,
        'position': positionMs,
        'duration': durationMs,
        'media_type': 'AUDIO',
      },
      'rejected_state_refs': rejected,
      'debug_source': 'state_conflict',
    });
    final res = await _send('POST', '/$deviceId/state_conflict', payload);
    _check(res, '状态冲突');
    if (res.bodyBytes.isEmpty) return const [];
    final json = jsonDecode(utf8.decode(res.bodyBytes));
    final commands = json is Map ? json['commands'] : null;
    return commands is List
        ? [
            for (final c in commands)
              if (c is Map) c.cast<String, dynamic>(),
          ]
        : const [];
  }

  Future<void> putVolume(int volume) async {
    final payload = jsonEncode({
      'seq_num': ++_seq,
      'command_id': '',
      'volume': volume,
    });
    final res = await _send('PUT', '/$deviceId/volume', payload);
    _check(res, '音量');
  }

  Future<void> deregister() async {
    final payload = jsonEncode({
      'seq_num': ++_seq,
      'state_ref': null,
      'sub_state': {'playback_speed': 0, 'position': 0, 'duration': 0},
      'debug_source': 'deregister',
    });
    final res = await _send('DELETE', '/$deviceId', payload);
    _check(res, '注销');
  }

  void _check(({int statusCode, Uint8List bodyBytes}) res, String what) {
    if (res.statusCode == 401) invalidate();
    if (res.statusCode >= 300) {
      final bodyStr = utf8.decode(res.bodyBytes, allowMalformed: true);
      throw StateError(
        'track-playback $what 失败：HTTP ${res.statusCode} $bodyStr',
      );
    }
  }
}
