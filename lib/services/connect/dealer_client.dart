import 'dart:async';
import 'dart:convert';

import 'package:http/http.dart' as http;

import '../auth/auth_constants.dart';
import 'dealer_channel.dart';
import 'dealer_message.dart';

export 'dealer_channel.dart';
export 'dealer_message.dart';

/// Dealer connection status.
enum DealerStatus {
  /// Not connected, and won't reconnect automatically (not yet
  /// [DealerClient.connect]ed, or already [DealerClient.close]d).
  idle,

  /// Connecting / waiting for the connection id.
  connecting,

  /// Has a connection id and the heartbeat is healthy.
  online,

  /// Connection failed or dropped; waiting to reconnect automatically.
  offline,
}

class DealerException implements Exception {
  final String message;

  /// Whether reconnecting automatically makes sense (retrying won't help with
  /// problems like not being logged in).
  final bool retryable;

  const DealerException(this.message, {this.retryable = true});

  @override
  String toString() => message;
}

/// Long-lived Spotify dealer connection (`wss://{dealer}/?access_token=…`):
/// connection id, pushed messages and heartbeat.
///
/// Contract:
/// - The endpoint comes from apresolve: take the first one and strip `:443`;
///   on failure use [defaultDealerHost] / [defaultSpclientHost].
///   [spclientHost] is resolved alongside, for connect-state requests.
/// - After connecting, the server first pushes
///   `hm://pusher/v1/connections/…`, whose `Spotify-Connection-Id` header is
///   the connection id; every successful (re)connect emits the new id on
///   [connectionIds], and the old id dies with its connection.
/// - Sends `{"type":"ping"}` every [pingInterval]; if no pong arrives within
///   [pongTimeout] after sending, the connection is treated as dropped.
/// - Reconnects automatically after a disconnect / error, with backoff
///   starting at [initialBackoff] and doubling each time up to [maxBackoff];
///   headers are fetched again before each reconnect (the token may have been
///   renewed). No reconnects after [close], but calling [connect] again
///   re-enables them.
/// - The token is taken from the headers' `Authorization: Bearer …`; without
///   a token there are no retries (see [DealerException.retryable]).
class DealerClient {
  static const String defaultDealerHost = 'dealer.spotify.com';
  static const String defaultSpclientHost = 'spclient.wg.spotify.com';
  static final Uri defaultApresolve = Uri.parse(
    'https://apresolve.spotify.com/?type=dealer&type=spclient',
  );
  static String get _defaultUserAgent => SpotifyAuthConstants.webUserAgent;

  final http.Client _client;
  final Future<Map<String, String>> Function() _headers;
  final DealerConnector _connector;
  final Uri _apresolve;

  final Duration pingInterval;
  final Duration pongTimeout;
  final Duration firstMessageTimeout;
  final Duration initialBackoff;
  final Duration maxBackoff;

  /// How long the server has to answer [checkAlive].
  final Duration checkTimeout;
  final DateTime Function() _now;

  static final Set<DealerClient> _clients = {};

  final _messages = StreamController<DealerMessage>.broadcast();
  final _requests = StreamController<DealerRequest>.broadcast();
  final _connectionIds = StreamController<String>.broadcast();
  final _statusChanges = StreamController<DealerStatus>.broadcast();

  DealerStatus _status = DealerStatus.idle;
  String? _connectionId;
  String? _dealerHost;
  String? _spclientHost;
  _Session? _session;
  Future<void>? _connecting;
  Timer? _retryTimer;

  /// Whether the connection should be kept alive; [connect] sets it to true,
  /// [close] to false.
  bool _wanted = false;

  /// Incremented on every [connect] attempt / [close], to discard async
  /// results that have been superseded.
  int _epoch = 0;
  int _attempts = 0;

  DealerClient({
    required this._client,
    required this._headers,
    DealerConnector? connector,
    Uri? apresolve,
    this.pingInterval = const Duration(seconds: 30),
    this.pongTimeout = const Duration(seconds: 10),
    this.firstMessageTimeout = const Duration(seconds: 10),
    this.initialBackoff = const Duration(seconds: 1),
    this.maxBackoff = const Duration(seconds: 60),
    this.checkTimeout = const Duration(seconds: 3),
    DateTime Function()? now,
  }) : _now = now ?? DateTime.now,
       _connector = connector ?? RustDealerChannel.connect,
       _apresolve = apresolve ?? defaultApresolve;

  /// All pushes except the connection handshake message (broadcast).
  Stream<DealerMessage> get messages => _messages.stream;

  /// Commands that wait for an answer (broadcast). Only devices that
  /// registered as controllable players get any.
  Stream<DealerRequest> get requests => _requests.stream;

  /// Emits the new connection id after every successful (re)connect.
  Stream<String> get connectionIds => _connectionIds.stream;

  Stream<DealerStatus> get statusChanges => _statusChanges.stream;

  DealerStatus get status => _status;

  /// The current connection id; null when not online.
  String? get connectionId => _connectionId;

  /// The spclient endpoint resolved by apresolve; null until the first
  /// connection attempt finishes.
  String? get spclientHost => _spclientHost;

  /// Whether the connection may be dead without anyone having noticed yet, see
  /// [checkAlive].
  bool get isChecking => _session?.checking ?? false;

  /// Checks every connection after the app comes back to the front.
  ///
  /// A phone suspends an app that plays nothing, and the server drops its
  /// connections meanwhile. The heartbeat was suspended too and only notices
  /// [pingInterval] + [pongTimeout] later; until then everything the server
  /// pushes is lost, so a song picked through Connect would never start.
  static void checkAllAlive() {
    for (final client in _clients.toList()) {
      client.checkAlive();
    }
  }

  /// Asks the server for a sign of life now and reconnects at once without
  /// one. Waits for no backoff if the connection is known to be lost.
  void checkAlive() {
    if (!_wanted) return;
    final s = _session;
    if (_status == DealerStatus.offline) {
      _attempts = 0;
      connect().ignore();
      return;
    }
    if (_status != DealerStatus.online || s == null || s.lost) return;
    final asked = _now();
    // Heard from lately: it was not suspended for long, if at all
    s.checking = asked.difference(s.heardAt) > pingInterval + pongTimeout;
    s.awaitsAnswer = true;
    void lost() {
      s.pongTimer = null;
      if (!s.awaitsAnswer) return;
      _attempts = 0;
      _onLost(s);
      if (_wanted) connect().ignore();
    }

    s.pongTimer?.cancel();
    s.pongTimer = Timer(checkTimeout, lost);
    try {
      s.channel.send(jsonEncode({'type': 'ping'}));
    } catch (_) {
      lost();
    }
  }

  /// Connects and waits for the connection id; idempotent (returns right away
  /// if already online, and reuses the same attempt if one is in progress).
  ///
  /// Throws if the first attempt fails, while still reconnecting with backoff
  /// in the background (except when not logged in).
  Future<void> connect() {
    _wanted = true;
    _clients.add(this);
    if (_status == DealerStatus.online) return Future.value();
    final pending = _connecting;
    if (pending != null) return pending;

    // Manual retry: don't wait for the backoff timer
    _retryTimer?.cancel();
    _retryTimer = null;
    final attempt = _open();
    _connecting = attempt;
    attempt.then<void>((_) {}, onError: (_) {}).whenComplete(() {
      if (identical(_connecting, attempt)) _connecting = null;
    });
    return attempt;
  }

  /// Disconnects and stops reconnecting.
  Future<void> close() async {
    _wanted = false;
    _clients.remove(this);
    _epoch++;
    _retryTimer?.cancel();
    _retryTimer = null;
    _connecting = null;
    _connectionId = null;
    final session = _session;
    _session = null;
    _setStatus(DealerStatus.idle);
    await session?.dispose();
  }

  /// Releases the stream controllers; unusable afterwards.
  Future<void> dispose() async {
    await close();
    await _messages.close();
    await _requests.close();
    await _connectionIds.close();
    await _statusChanges.close();
  }

  Future<void> _open() async {
    final epoch = ++_epoch;
    _setStatus(DealerStatus.connecting);
    _Session? session;
    try {
      final headers = await _headers();
      final token = _bearerToken(headers);
      if (token == null) {
        throw const DealerException('未登录，无法连接 dealer', retryable: false);
      }
      await _resolveHosts();
      _ensureCurrent(epoch);

      final uri = Uri(
        scheme: 'wss',
        host: _dealerHost ?? defaultDealerHost,
        path: '/',
        queryParameters: {'access_token': token},
      );
      final channel = await _connector(uri, {
        'User-Agent': _headerValue(headers, 'user-agent') ?? _defaultUserAgent,
      });
      if (epoch != _epoch) {
        unawaited(channel.close().catchError((Object _) {}));
        throw const DealerException('连接已取消', retryable: false);
      }

      final s = _Session(channel, _now());
      session = s;
      _session = s;
      s.sub = channel.messages.listen(
        (text) => _onText(s, text),
        onError: (Object _) => _onLost(s),
        onDone: () => _onLost(s),
        cancelOnError: true,
      );

      final id = await s.idCompleter.future.timeout(
        firstMessageTimeout,
        onTimeout: () => throw const DealerException('等待 dealer 连接 id 超时'),
      );
      _ensureCurrent(epoch);
      if (s.lost || !identical(s, _session)) {
        throw const DealerException('dealer 连接在握手后已断开');
      }

      _attempts = 0;
      _connectionId = id;
      _setStatus(DealerStatus.online);
      _connectionIds.add(id);
      _startHeartbeat(s);
    } catch (e) {
      if (session != null) {
        if (identical(_session, session)) _session = null;
        unawaited(session.dispose());
      }
      // When superseded by close() / a new attempt, the state is handled by
      // that side
      if (epoch == _epoch) {
        _connectionId = null;
        _setStatus(DealerStatus.offline);
        if (_wanted && !(e is DealerException && !e.retryable)) {
          _scheduleReconnect();
        }
      }
      rethrow;
    }
  }

  /// Throwing means this attempt has been superseded by [close].
  void _ensureCurrent(int epoch) {
    if (epoch != _epoch) throw const DealerException('连接已取消', retryable: false);
  }

  /// Gets the endpoint from apresolve; on failure keeps the previous result,
  /// and falls back to the default domains if there is none.
  Future<void> _resolveHosts() async {
    try {
      final res = await _client
          .get(_apresolve, headers: {'User-Agent': _defaultUserAgent})
          .timeout(const Duration(seconds: 10));
      if (res.statusCode == 200) {
        final json = jsonDecode(utf8.decode(res.bodyBytes));
        if (json is Map) {
          _dealerHost = _firstHost(json['dealer']) ?? _dealerHost;
          _spclientHost = _firstHost(json['spclient']) ?? _spclientHost;
        }
      }
    } catch (_) {}
    _dealerHost ??= defaultDealerHost;
    _spclientHost ??= defaultSpclientHost;
  }

  static String? _firstHost(Object? list) {
    if (list is! List || list.isEmpty || list.first is! String) return null;
    final host = (list.first as String).replaceAll(':443', '');
    return host.isEmpty ? null : host;
  }

  void _onText(_Session s, String text) {
    if (s.lost) return;
    s.heardAt = _now();
    s.checking = s.awaitsAnswer = false;
    final Object? json;
    try {
      json = jsonDecode(text);
    } catch (_) {
      return;
    }
    if (json is! Map<String, dynamic>) return;

    switch (json['type']) {
      case 'pong':
        s.pongTimer?.cancel();
        s.pongTimer = null;
      case 'message':
        final message = DealerMessage.fromJson(json);
        final id = message.uri.startsWith('hm://pusher/v1/connections/')
            ? message.header('Spotify-Connection-Id')
            : null;
        if (id != null && id.isNotEmpty) {
          _onConnectionId(s, id);
        } else {
          _messages.add(message);
        }
      case 'request' when _requests.hasListener:
        final key = json['key'];
        final request = DealerRequest.fromJson(json, (success) {
          if (s.lost) return;
          try {
            s.channel.send(
              jsonEncode({
                'type': 'reply',
                'key': key,
                'payload': {'success': success},
              }),
            );
          } catch (_) {
            _onLost(s);
          }
        });
        if (request != null) _requests.add(request);
    }
  }

  /// Connection handshake message: the first one goes to [_open]; if the id
  /// later changes on the same connection, update it and notify directly.
  void _onConnectionId(_Session s, String id) {
    if (!s.idCompleter.isCompleted) {
      s.idCompleter.complete(id);
    } else if (identical(s, _session) && id != _connectionId) {
      _connectionId = id;
      _connectionIds.add(id);
    }
  }

  void _startHeartbeat(_Session s) {
    if (s.lost) return;
    s.pingTimer = Timer.periodic(pingInterval, (_) {
      if (s.lost) return;
      try {
        s.channel.send(jsonEncode({'type': 'ping'}));
      } catch (_) {
        _onLost(s);
        return;
      }
      // If the previous ping hasn't got its pong yet, keep the old timer
      // instead of resetting it
      s.pongTimer ??= Timer(pongTimeout, () => _onLost(s));
    });
  }

  /// Connection lost (stream ended / error / pong timeout).
  void _onLost(_Session s) {
    if (s.lost) return;
    final connecting = !s.idCompleter.isCompleted;
    unawaited(s.dispose());
    // Still waiting for the connection id: handled by the catch in _open
    if (connecting || !identical(s, _session)) return;
    _session = null;
    _connectionId = null;
    _setStatus(DealerStatus.offline);
    if (_wanted) _scheduleReconnect();
  }

  void _scheduleReconnect() {
    if (_retryTimer != null) return;
    var delay = initialBackoff * (1 << (_attempts < 20 ? _attempts : 20));
    if (delay > maxBackoff) delay = maxBackoff;
    _attempts++;
    _retryTimer = Timer(delay, () {
      _retryTimer = null;
      if (_wanted) connect().ignore();
    });
  }

  void _setStatus(DealerStatus status) {
    if (_status == status) return;
    _status = status;
    if (!_statusChanges.isClosed) _statusChanges.add(status);
  }

  static String? _headerValue(Map<String, String> headers, String lowerName) {
    for (final entry in headers.entries) {
      if (entry.key.toLowerCase() == lowerName) return entry.value;
    }
    return null;
  }

  static String? _bearerToken(Map<String, String> headers) {
    final auth = _headerValue(headers, 'authorization');
    if (auth == null) return null;
    final token = auth
        .replaceFirst(RegExp(r'^Bearer\s+', caseSensitive: false), '')
        .trim();
    return token.isEmpty ? null : token;
  }
}

/// Runtime state of one WebSocket connection: channel, subscription and
/// heartbeat timers.
class _Session {
  final DealerChannel channel;
  final Completer<String> idCompleter = Completer<String>();
  StreamSubscription<String>? sub;
  Timer? pingTimer;
  Timer? pongTimer;
  bool lost = false;

  /// When the server last sent anything.
  DateTime heardAt;
  bool checking = false;
  bool awaitsAnswer = false;

  _Session(this.channel, this.heardAt) {
    // Failures are handled by _open's await; this avoids an unhandled error
    // when nobody is waiting
    idCompleter.future.ignore();
  }

  Future<void> dispose() async {
    if (lost) return;
    lost = true;
    pingTimer?.cancel();
    pongTimer?.cancel();
    if (!idCompleter.isCompleted) {
      idCompleter.completeError(const DealerException('dealer 连接已关闭'));
    }
    try {
      await sub?.cancel();
      await channel.close().timeout(
        const Duration(seconds: 2),
        onTimeout: () {},
      );
    } catch (_) {}
  }
}
