import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math';

import 'package:crypto/crypto.dart';
import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;

import '../network/http2_client.dart';
import '../playplay/playplay_native_ffi.dart';
import '../storage/auth_session_store.dart';
import 'auth_constants.dart';
import 'client_profile.dart';
import 'client_token_service.dart';
import 'desktop_oauth_callback.dart';
import 'device_authorizer.dart';
import 'proto_codec.dart';
import 'session_expired_exception.dart';
import 'session_token_source.dart';

/// Signs in with the Desktop API alone, without a Web session: OAuth in the
/// browser (PKCE + loopback redirect) or a QR code (RFC 8628).
///
/// This is a sign-in of its own. It keeps its grant in
/// [AuthSessionStore.desktopSessionWrites] and never reads or changes the
/// optional Desktop API playback setting or that setting's credentials.
///
/// The grant is DPoP-bound: refreshing it needs the ES256 key made at sign-in,
/// and Spotify rotates the refresh token, so every refresh is written back
/// before its access token is handed out. An answer that gets lost takes the
/// sign-in with it, so a renewal is never given up while its answer may still
/// come, and never sent twice at the same time.
class DesktopSessionService implements DeviceAuthorizer {
  static const String _tokenUrl = 'https://accounts.spotify.com/api/token';
  static const String _deviceUrl =
      'https://accounts.spotify.com/oauth2/device/authorize';
  static const String _clientId = SpotifyAuthConstants.desktopClientId;
  static const Duration _requestTimeout = Duration(seconds: 20);

  /// Longest wait for the token endpoint. [Http2Client] may spend 15 s on a
  /// connection that fails and then [Http2Client.timeout] on the answer:
  /// giving up before it does would throw away a grant on its way here.
  static const Duration _answerTimeout = Duration(seconds: 45);

  /// How long a renewal may stay open in all. Its callers stop waiting after
  /// [_answerTimeout]; an answer that comes later is still saved.
  static const Duration _renewalTimeout = Duration(minutes: 2);

  /// Scopes the desktop client asks for.
  static const List<String> scopes = [
    'streaming',
    'user-read-email',
    'user-read-private',
    'user-read-playback-state',
    'user-modify-playback-state',
    'playlist-read',
    'playlist-read-private',
    'playlist-read-collaborative',
    'playlist-modify',
    'playlist-modify-private',
    'playlist-modify-public',
    'user-library-read',
    'user-library-modify',
    'user-follow-read',
    'user-follow-modify',
    'user-personalized',
    'user-modify',
    'user-read-recently-played',
    'user-top-read',
  ];

  final AuthSessionStore _storage;

  /// Plain client on purpose: a 401 here must not be read as "the current
  /// session was revoked" before this class has looked at the reason.
  final http.Client _client;
  final String Function() _generateKey;
  final String Function(String pem, String method, String url, {String? nonce})
  _sign;
  final Duration? _pollInterval;

  DesktopOAuthCallback? _callback;

  /// Completes once a cancelled attempt has let go of the loopback port.
  Future<void> _released = Future.value();
  String? _nonce;

  /// The renewal under way and the session it belongs to.
  ({int epoch, Future<SessionToken> result})? _renewal;

  /// Renewals since the last saved grant that were sent and never answered:
  /// Spotify may have replaced the refresh token in any of them.
  int _unanswered = 0;

  DesktopSessionService(
    this._storage, {
    http.Client? client,
    @visibleForTesting String Function()? generateKey,
    @visibleForTesting
    String Function(String, String, String, {String? nonce})? sign,
    @visibleForTesting this._pollInterval,
  }) : _client = client ?? appHttpClient(),
       _generateKey = generateKey ?? PlayPlayNativeFfi.generateEs256Pem,
       _sign = sign ?? PlayPlayNativeFfi.makeDpopJwt;

  bool get signingIn => _callback != null;

  /// Hands a redirect caught by an embedded browser to the pending sign-in.
  bool handleRedirect(Uri uri) {
    if (!DesktopOAuthCallback.matches(uri)) return false;
    _callback?.accept(uri);
    return true;
  }

  void cancelSignIn() {
    final callback = _callback;
    if (callback == null) return;
    _callback = null;
    _released = callback.close();
  }

  // ---------------------------------------------------------------------------
  // Browser OAuth
  // ---------------------------------------------------------------------------

  /// Opens Spotify's sign-in page through [openPage] and waits for its
  /// redirect. Returns false when the user cancels or declines.
  Future<bool> signInWithBrowser(
    Future<void> Function(Uri page) openPage, {
    Duration timeout = const Duration(minutes: 10),
  }) async {
    cancelSignIn();
    await _released;
    await _storage.prepareForLogin();
    final epoch = _storage.sessionEpoch;
    final callback = _callback = DesktopOAuthCallback(_random(18));
    try {
      await callback.listen();
      final verifier = _random(48);
      final challenge = base64UrlEncode(
        sha256.convert(utf8.encode(verifier)).bytes,
      ).replaceAll('=', '');
      final redirectUri = DesktopOAuthCallback.redirect.toString();
      await openPage(
        Uri.https('accounts.spotify.com', '/authorize', {
          'client_id': _clientId,
          'response_type': 'code',
          'redirect_uri': redirectUri,
          'code_challenge': challenge,
          'code_challenge_method': 'S256',
          'state': callback.state,
          'scope': scopes.join(' '),
        }),
      );
      final code = await callback.result.timeout(
        timeout,
        onTimeout: () => null,
      );
      if (code == null || !identical(callback, _callback)) return false;
      final pem = _generateKey();
      final body = {
        'grant_type': 'authorization_code',
        'code': code,
        'redirect_uri': redirectUri,
        'client_id': _clientId,
        'code_verifier': verifier,
      };
      final resp = await _postToken(pem, body, singleUse: true);
      if (resp.statusCode != 200) {
        throw StateError('Desktop sign-in failed (HTTP ${resp.statusCode})');
      }
      if (!identical(callback, _callback)) return false;
      await _establish(epoch, pem, resp);
      return true;
    } finally {
      if (identical(callback, _callback)) _callback = null;
      await callback.close();
    }
  }

  // ---------------------------------------------------------------------------
  // QR code
  // ---------------------------------------------------------------------------

  @override
  Future<DeviceAuthorizationSession> startDeviceAuthorization() async {
    await _storage.prepareForLogin();
    final resp = await _client
        .post(
          Uri.parse(_deviceUrl),
          headers: const {
            'Content-Type': 'application/x-www-form-urlencoded',
            'User-Agent': SpotifyAuthConstants.desktopUserAgent,
          },
          body: {'client_id': _clientId, 'scope': scopes.join(' ')},
        )
        .timeout(_requestTimeout);
    if (resp.statusCode != 200) {
      throw StateError('Could not get a QR code (HTTP ${resp.statusCode})');
    }
    return DeviceAuthorizationSession.fromJson(
      jsonDecode(resp.body) as Map<String, dynamic>,
    );
  }

  @override
  Future<bool> pollDeviceAuthorization(
    DeviceAuthorizationSession session, {
    required bool Function() isCancelled,
  }) async {
    final epoch = _storage.sessionEpoch;
    final pem = _generateKey();
    var interval = _pollInterval ?? Duration(seconds: session.intervalSeconds);
    while (!isCancelled() && !session.isExpired) {
      await Future<void>.delayed(interval);
      if (isCancelled() || session.isExpired) return false;
      final http.Response resp;
      try {
        resp = await _postToken(pem, {
          'grant_type': 'urn:ietf:params:oauth:grant-type:device_code',
          'device_code': session.deviceCode,
          'client_id': _clientId,
        });
      } on Exception catch (e) {
        // The phone may take minutes: a dropped connection is not an answer
        if (!_isConnectionError(e)) rethrow;
        continue;
      }
      if (isCancelled()) return false;
      if (resp.statusCode == 200) {
        await _establish(epoch, pem, resp);
        return true;
      }
      switch (_errorCode(resp)) {
        case 'authorization_pending':
          break;
        case 'slow_down':
          interval += const Duration(seconds: 5);
        case 'expired_token' || 'access_denied':
          return false;
        default:
          throw StateError('QR code sign-in failed (HTTP ${resp.statusCode})');
      }
    }
    return false;
  }

  /// Saves a fresh grant as the app's session.
  Future<void> _establish(int epoch, String pem, http.Response resp) async {
    final grant = _parseGrant(resp);
    if (grant.refresh.isEmpty) {
      throw StateError('Desktop sign-in returned no refresh token');
    }
    _unanswered = 0;
    final session = await _storage.beginLoginSession(expectedEpoch: epoch);
    await _storage.writeSession(
      session,
      _storage.desktopSessionWrites(
        refreshToken: grant.refresh,
        dpopPem: pem,
        accessToken: grant.access,
        accessExpiryMs: grant.expiryMs,
      ),
    );
  }

  // ---------------------------------------------------------------------------
  // Tokens
  // ---------------------------------------------------------------------------

  /// Exchanges the stored refresh token for a new access token and saves both.
  /// Throws [SessionExpiredException] once Spotify has revoked the grant.
  ///
  /// Joins a renewal that is still waiting for its answer: sending the same
  /// refresh token again could only get it refused.
  Future<SessionToken> refreshAccessToken() {
    final epoch = _storage.sessionEpoch;
    var renewal = _renewal;
    if (renewal == null || renewal.epoch != epoch) {
      final started = renewal = (epoch: epoch, result: _renew(epoch));
      _renewal = started;
      void done() {
        if (_renewal == started) _renewal = null;
      }

      started.result.then((_) => done(), onError: (_) => done()).ignore();
    }
    return renewal.result.timeout(
      _answerTimeout,
      onTimeout: () {
        debugPrint('$_logTag 刷新令牌还没等到回应，先不等了；晚到的结果照样保存');
        throw TimeoutException('Desktop token refresh', _answerTimeout);
      },
    );
  }

  /// Waits for a renewal under way to be saved (see
  /// [SpotifyAuthService.settle]).
  Future<void> settle() async {
    try {
      await _renewal?.result;
    } catch (_) {}
  }

  Future<SessionToken> _renew(int epoch) async {
    final pem = _storage.desktopSessionDpopPem;
    final refresh = _storage.desktopSessionRefreshToken;
    final watch = Stopwatch()..start();
    final body = {
      'grant_type': 'refresh_token',
      'refresh_token': refresh,
      'client_id': _clientId,
    };
    final http.Response resp;
    try {
      resp = await _postToken(
        pem,
        body,
        singleUse: true,
        timeout: _renewalTimeout,
      );
    } on DpopSigningException catch (e) {
      if (!e.invalidKey) rethrow;
      _storage.checkSession(epoch);
      if (pem != _storage.desktopSessionDpopPem ||
          refresh != _storage.desktopSessionRefreshToken) {
        rethrow;
      }
      _nonce = null;
      debugPrint('$_logTag 本机签名密钥不可用，需要重新登录');
      throw const SessionExpiredException();
    } on Exception catch (e) {
      if (_isConnectionError(e) && !_neverSent(e)) _unanswered++;
      rethrow;
    }
    if (resp.statusCode != 200) {
      final code = _errorCode(resp);
      debugPrint(
        '$_logTag 刷新令牌失败：HTTP ${resp.statusCode} ${_loggable(code)}，'
        '此前有 $_unanswered 次没等到回应',
      );
      if (code == 'invalid_grant') throw const SessionExpiredException();
      // A gateway may answer for a server that did replace the token
      if (resp.statusCode >= 500 && resp.statusCode != 503) _unanswered++;
      throw StateError('Desktop token refresh HTTP ${resp.statusCode}');
    }
    final grant = _parseGrant(resp);
    final rotated = grant.refresh.isNotEmpty && grant.refresh != refresh;
    await _storage.writeSession(epoch, [
      // First: without it the sign-in is lost if the app is killed here
      if (rotated) () => _storage.setDesktopSessionRefreshToken(grant.refresh),
      () => _storage.setAccessToken(grant.access),
      () => _storage.setAccessTokenExpiry(grant.expiryMs),
    ]);
    _unanswered = 0;
    debugPrint(
      '$_logTag 令牌已刷新：${watch.elapsedMilliseconds} ms，'
      'refresh token ${rotated ? '换了新的' : '没有换'}',
    );
    return (token: grant.access, expiryMs: grant.expiryMs);
  }

  /// Requests a client-token as the desktop client; the caller stores it.
  Future<SessionToken> requestClientToken(String deviceId) async {
    http.Response? resp;
    Object? lastError;
    for (var retry = 0; retry < 2; retry++) {
      try {
        resp = await _client
            .post(
              Uri.parse(SpotifyAuthConstants.clientTokenEndpoint),
              headers: const {
                'Content-Type': 'application/x-protobuf',
                'Accept': 'application/json',
                'User-Agent': SpotifyAuthConstants.desktopUserAgent,
              },
              body: clientTokenRequest(deviceId),
            )
            .timeout(_requestTimeout);
        if (resp.statusCode >= 500 && retry == 0) {
          Http2Client.resetConnections();
          await Future<void>.delayed(const Duration(milliseconds: 500));
          continue;
        }
        break;
      } on Exception catch (e) {
        if (!_isConnectionError(e) || retry > 0) rethrow;
        lastError = e;
        Http2Client.resetConnections();
        await Future<void>.delayed(const Duration(milliseconds: 500));
      }
    }
    if (resp == null) throw lastError!;
    if (resp.statusCode != 200) {
      throw StateError('client-token HTTP ${resp.statusCode}');
    }
    final granted = GrantedClientToken.fromJson(jsonDecode(resp.body));
    return (
      token: granted.token,
      expiryMs: granted.expiryEpochMs(DateTime.now()),
    );
  }

  /// `ClientTokenRequest` for the Windows desktop client, the platform this
  /// identity declares everywhere.
  @visibleForTesting
  static Uint8List clientTokenRequest(String deviceId) =>
      (ProtoWriter()
            ..varintAlways(1, 1) // REQUEST_CLIENT_DATA_REQUEST
            ..message(
              2,
              ProtoWriter()
                ..string(1, SpotifyClientProfile.desktop.clientVersion)
                ..string(2, SpotifyClientProfile.desktop.clientId)
                ..message(
                  3,
                  ProtoWriter()
                    ..message(
                      1,
                      ProtoWriter()..message(
                        4, // desktop_windows
                        ProtoWriter()
                          ..varintAlways(1, 10) // os_version
                          ..varintAlways(3, 22631) // os_build
                          ..varintAlways(5, 9), // unnamed in the client
                      ),
                    )
                    ..string(2, deviceId),
                ),
            ))
          .toBytes();

  // ---------------------------------------------------------------------------
  // Transport
  // ---------------------------------------------------------------------------

  static const String _logTag = '[auth-desktop]';

  /// POSTs to the token endpoint with a DPoP proof, answering a
  /// `dpop-nonce` challenge and transient failures.
  ///
  /// With [singleUse] (a refresh token or an authorization code) the request
  /// is only sent again when it was certainly not carried out: no connection
  /// was made, the answer asks for a nonce, or the server is unavailable.
  Future<http.Response> _postToken(
    String pem,
    Map<String, String> body, {
    bool singleUse = false,
    Duration timeout = _answerTimeout,
  }) async {
    const retryDelays = [
      Duration(milliseconds: 500),
      Duration(milliseconds: 1200),
    ];
    var challenges = 0;
    var failures = 0;
    while (true) {
      final proof = _sign(pem, 'POST', _tokenUrl, nonce: _nonce);
      final watch = Stopwatch()..start();
      final http.Response resp;
      try {
        resp = await _client
            .post(
              Uri.parse(_tokenUrl),
              headers: {
                'Content-Type': 'application/x-www-form-urlencoded',
                'DPoP': proof,
                'User-Agent': SpotifyAuthConstants.desktopUserAgent,
              },
              body: body,
            )
            .timeout(timeout);
      } on Exception catch (e) {
        final connection = _isConnectionError(e);
        final again =
            connection &&
            (!singleUse || _neverSent(e)) &&
            failures < retryDelays.length;
        debugPrint(
          '$_logTag 换令牌失败（${_failureKind(e)}，${watch.elapsedMilliseconds} ms），'
          '${again ? '稍后再发' : '不再重发'}',
        );
        if (connection) Http2Client.resetConnections();
        if (!again) rethrow;
        await Future<void>.delayed(retryDelays[failures++]);
        continue;
      }
      final nonce = resp.headers['dpop-nonce'];
      final challenged = nonce != null && nonce.isNotEmpty && nonce != _nonce;
      if (challenged) _nonce = nonce;
      if (resp.statusCode == 200) return resp;
      // Every answer to a poll may carry a new nonce: only retry when the
      // answer itself is not the final word
      if (challenged &&
          resp.statusCode < 500 &&
          !_pollAnswers.contains(_errorCode(resp)) &&
          challenges++ < 2) {
        continue;
      }
      final unavailable = singleUse
          ? resp.statusCode == 503
          : resp.statusCode >= 500;
      if (unavailable && failures < retryDelays.length) {
        debugPrint('$_logTag 换令牌：HTTP ${resp.statusCode}，稍后再发');
        Http2Client.resetConnections();
        await Future<void>.delayed(retryDelays[failures++]);
        continue;
      }
      return resp;
    }
  }

  static const Set<String> _pollAnswers = {
    'authorization_pending',
    'slow_down',
    'expired_token',
    'access_denied',
  };

  static bool _isConnectionError(Object e) =>
      e is SocketException ||
      e is TimeoutException ||
      e is http.ClientException;

  /// Whether [e] means that no connection was made, so nothing was sent.
  static bool _neverSent(Object e) =>
      e is SocketException &&
      const [
        'Failed host lookup',
        'Connection failed',
        'Connection refused',
      ].any(e.message.startsWith);

  /// What went wrong, without the message: it may hold request details.
  static String _failureKind(Object e) {
    if (e is TimeoutException) return 'timeout';
    if (e is SocketException) return _neverSent(e) ? 'connect' : 'socket';
    final message = '$e';
    for (final kind in const ['connect', 'timeout', 'request']) {
      if (message.contains('$kind:')) return kind;
    }
    return '${e.runtimeType}';
  }

  /// An OAuth error code is a short word; anything else stays out of the log.
  static String _loggable(String code) =>
      RegExp(r'^[a-z_]{1,40}$').hasMatch(code) ? code : '(无错误码)';

  static String _errorCode(http.Response resp) {
    try {
      final body = jsonDecode(resp.body);
      return body is Map ? '${body['error'] ?? ''}' : '';
    } on FormatException {
      return '';
    }
  }

  static ({String access, String refresh, int expiryMs}) _parseGrant(
    http.Response resp,
  ) {
    final Map<String, dynamic> body;
    try {
      body = jsonDecode(resp.body) as Map<String, dynamic>;
    } on FormatException {
      // Its message quotes the answer, tokens included
      throw StateError('Desktop token response is not valid JSON');
    }
    final access = body['access_token'];
    if (access is! String || access.isEmpty) {
      throw StateError('Desktop token response has no access token');
    }
    final refresh = body['refresh_token'];
    final expiresIn = (body['expires_in'] as num?)?.toInt() ?? 3600;
    return (
      access: access,
      refresh: refresh is String ? refresh : '',
      expiryMs: DateTime.now()
          .add(Duration(seconds: expiresIn))
          .millisecondsSinceEpoch,
    );
  }

  static String _random(int bytes) {
    final random = Random.secure();
    return base64UrlEncode(
      List.generate(bytes, (_) => random.nextInt(256)),
    ).replaceAll('=', '');
  }
}
