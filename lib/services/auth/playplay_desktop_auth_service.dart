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
import 'account_profile_service.dart';
import 'auth_constants.dart';
import 'client_profile.dart';
import 'desktop_oauth_callback.dart';
import 'device_authorizer.dart';

export 'device_authorizer.dart' show DeviceAuthorizationSession;

/// The optional playback grant is separate from a Desktop-only sign-in.
enum DesktopPlaybackStatus {
  disabled,
  signedOut,
  active,
  webFallback,
  webWithoutGrant,
  needsPlaybackGrant,
  authorizing,
  refreshing,
}

/// Optional Desktop OAuth. Its access and client tokens are independent of
/// the Web session. Only a grant verified against the current Web account
/// may be used for catalog and library requests.
class PlayPlayDesktopAuthService implements DeviceAuthorizer {
  static const desktopClientId = SpotifyAuthConstants.desktopClientId;
  static const desktopUserAgent = SpotifyAuthConstants.desktopUserAgent;
  static const _scopes = [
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
  static const int _refreshMarginMs = 60 * 1000;

  final AuthSessionStore _storage;
  final http.Client _client;

  /// Whether the user has turned on Desktop API playback. Asked each time
  /// before obtaining credentials, so a change in settings counts right away.
  final bool Function() isEnabled;

  final File? Function() _localDbrtsFile;

  final String Function() _generateKey;
  final String Function(String, String, String, {String? nonce}) _sign;
  DesktopOAuthCallback? _callback;
  int? _pendingEpoch;
  String? _lastDpopNonce;
  Future<String>? _accessInFlight;
  Future<String>? _clientTokenInFlight;

  PlayPlayDesktopAuthService(
    this._storage, {
    required this.isEnabled,
    http.Client? client,
    @visibleForTesting String Function()? generateKey,
    @visibleForTesting
    String Function(String, String, String, {String? nonce})? sign,
    @visibleForTesting File? Function()? localDbrtsFile,
  }) : _client = client ?? appHttpClient(),
       _generateKey = generateKey ?? PlayPlayNativeFfi.generateEs256Pem,
       _sign = sign ?? PlayPlayNativeFfi.makeDpopJwt,
       _localDbrtsFile = localDbrtsFile ?? _defaultDbrtsFile;

  bool get hasDesktopCredentials =>
      _storage.playPlayRefreshToken.isNotEmpty &&
      _storage.playPlayDpopPem.isNotEmpty &&
      (_storage.spDc.isEmpty || _verifiedOwner);

  bool get _verifiedOwner =>
      _storage.username.isNotEmpty &&
      _storage.desktopOAuthOwner == _storage.username;

  static bool _isFresh(int expiryMs) =>
      expiryMs > DateTime.now().millisecondsSinceEpoch + _refreshMarginMs;

  static String _randomBase64Url(int byteLen) {
    final rng = Random.secure();
    final bytes = Uint8List.fromList(
      List<int>.generate(byteLen, (_) => rng.nextInt(256)),
    );
    return base64UrlEncode(bytes).replaceAll('=', '');
  }

  bool get hasWebSession => _storage.isLoggedIn && _storage.spDc.isNotEmpty;
  int get sessionEpoch => _storage.sessionEpoch;

  bool get hasWebGrant => hasWebSession && hasDesktopCredentials;

  bool get useForApi => isEnabled() && hasWebGrant;
  bool get needsAuthorization => isEnabled() && hasWebSession && !hasWebGrant;

  final _lostGrant = ValueNotifier<int?>(null);
  ValueListenable<int?> get lostGrant => _lostGrant;
  // The notification is transient. The account's fallback survives a restart.
  bool get fellBackToWeb => needsAuthorization && _storage.desktopGrantLost;

  final _statusRevision = ValueNotifier<int>(0);
  late final Listenable statusChanges = Listenable.merge([
    _statusRevision,
    _lostGrant,
    _storage.sessionInvalidated,
  ]);
  int? _qrEpoch;

  DesktopPlaybackStatus get playbackStatus {
    if (!isEnabled()) return DesktopPlaybackStatus.disabled;
    if (_callback != null || _qrEpoch == _storage.sessionEpoch) {
      return DesktopPlaybackStatus.authorizing;
    }
    if (hasDesktopCredentials) {
      return _pendingEpoch == _storage.sessionEpoch && _accessInFlight != null
          ? DesktopPlaybackStatus.refreshing
          : DesktopPlaybackStatus.active;
    }
    if (fellBackToWeb) return DesktopPlaybackStatus.webFallback;
    if (hasWebSession) return DesktopPlaybackStatus.webWithoutGrant;
    if (_storage.isDesktopSession) {
      return DesktopPlaybackStatus.needsPlaybackGrant;
    }
    return DesktopPlaybackStatus.signedOut;
  }

  // WebView authorization can start during a route's build. Notify after it.
  void _statusChanged() => scheduleMicrotask(() => _statusRevision.value++);

  /// Track the whole QR flow, including requesting a code and closing the
  /// screen while the last poll may still be waiting for a response.
  Future<bool> trackQrAuthorization(Future<bool> Function() open) async {
    final epoch = _storage.sessionEpoch;
    if (_qrEpoch == epoch) return false;
    _qrEpoch = epoch;
    _statusChanged();
    try {
      return await open();
    } finally {
      if (_qrEpoch == epoch) {
        _qrEpoch = null;
        _statusChanged();
      }
    }
  }

  /// Resolve an expired optional grant before selecting a read backend.
  /// Never replay an API request or switch accounts during renewal.
  Future<void> prepareForRead() async {
    if (!useForApi ||
        (_storage.playPlayAccessToken.isNotEmpty &&
            _isFresh(_storage.playPlayAccessExpiry))) {
      return;
    }
    final epoch = _storage.sessionEpoch;
    final owner = _storage.username;
    try {
      await ensureDesktopAccessToken();
    } on _GrantInvalidated {
      if (!fellBackToWeb) rethrow;
    }
    _storage.checkSession(epoch);
    if (!hasWebSession || owner != _storage.username) {
      throw StateError('Account changed during Desktop renewal');
    }
  }

  bool handleRedirect(Uri uri) {
    if (!DesktopOAuthCallback.matches(uri)) return false;
    _callback?.accept(uri);
    return true;
  }

  void cancelAuthorization() {
    _callback?.cancel();
    _callback = null;
    _statusChanged();
  }

  /// Open Spotify's consent page in the existing browser session. The
  /// browser may redirect immediately for a previously approved client.
  Future<bool> authorizeViaWebView(
    Future<void> Function(String url) navigateWebView, {
    Duration timeout = const Duration(minutes: 2),
  }) async {
    if (!isEnabled()) return false;
    if (hasWebGrant) return true;
    if (_callback != null) return false;

    final epoch = _storage.sessionEpoch;
    final callback = _callback = DesktopOAuthCallback(_randomBase64Url(18));
    _statusChanged();
    void checkActive() {
      _storage.checkSession(epoch);
      if (!identical(callback, _callback) || !isEnabled()) {
        throw StateError('Desktop authorization cancelled');
      }
    }

    _storage.sessionInvalidated.addListener(cancelAuthorization);
    try {
      await callback.listen();
      checkActive();
      final pkce = PlayPlayNativeFfi.tryGeneratePkce();
      final codeVerifier = pkce?.verifier ?? _randomBase64Url(48);
      final codeChallenge =
          pkce?.challenge ??
          base64UrlEncode(
            sha256.convert(utf8.encode(codeVerifier)).bytes,
          ).replaceAll('=', '');
      final redirectUri = DesktopOAuthCallback.redirect.toString();
      final authUri = Uri.https('accounts.spotify.com', '/authorize', {
        'client_id': desktopClientId,
        'response_type': 'code',
        'redirect_uri': redirectUri,
        'code_challenge': codeChallenge,
        'code_challenge_method': 'S256',
        'state': callback.state,
        'scope': _scopes.join(' '),
      });
      await navigateWebView(authUri.toString()).timeout(timeout);
      final code = await callback.result.timeout(timeout);
      if (code == null) return false;
      checkActive();
      await _exchangeCodeWithDpop(
        code: code,
        codeVerifier: codeVerifier,
        redirectUri: redirectUri,
        dpopPem: _generateKey(),
        checkActive: checkActive,
      );
      return true;
    } catch (e) {
      debugPrint('[desktop-auth] Authorization failed (${e.runtimeType})');
      return false;
    } finally {
      _storage.sessionInvalidated.removeListener(cancelAuthorization);
      if (identical(callback, _callback)) {
        _callback = null;
        _statusChanged();
      }
      await callback.close();
    }
  }

  /// Starts Spotify Desktop QR code / Device Authorization flow
  /// (`POST https://accounts.spotify.com/oauth2/device/authorize`).
  @override
  Future<DeviceAuthorizationSession> startDeviceAuthorization() async {
    final resp = await _client
        .post(
          Uri.parse('https://accounts.spotify.com/oauth2/device/authorize'),
          headers: {
            'Content-Type': 'application/x-www-form-urlencoded',
            'User-Agent': desktopUserAgent,
          },
          body: {'client_id': desktopClientId, 'scope': _scopes.join(' ')},
        )
        .timeout(const Duration(seconds: 20));
    if (resp.statusCode != 200) {
      throw StateError(
        'Desktop device authorization failed HTTP ${resp.statusCode}',
      );
    }
    final data = jsonDecode(resp.body) as Map<String, dynamic>;
    final deviceCode = data['device_code'] as String? ?? '';
    final userCode = data['user_code'] as String? ?? '';
    final uri =
        data['verification_uri'] as String? ?? 'https://spotify.com/pair';
    final uriComplete =
        data['verification_uri_complete'] as String? ?? '$uri?code=$userCode';
    final expiresIn = (data['expires_in'] as num?)?.toInt() ?? 1800;
    final interval = (data['interval'] as num?)?.toInt() ?? 5;
    if (deviceCode.isEmpty || userCode.isEmpty) {
      throw StateError('Device authorization response missing code');
    }
    return DeviceAuthorizationSession(
      deviceCode: deviceCode,
      userCode: userCode,
      verificationUri: uri,
      verificationUriComplete: uriComplete,
      expiresAt: DateTime.now().add(Duration(seconds: expiresIn)),
      intervalSeconds: interval.clamp(2, 30),
    );
  }

  /// Polls `POST https://accounts.spotify.com/api/token` for [session] until
  /// the user approves on their phone, cancels, or the code expires.
  @override
  Future<bool> pollDeviceAuthorization(
    DeviceAuthorizationSession session, {
    required bool Function() isCancelled,
  }) async {
    const tokenUrl = 'https://accounts.spotify.com/api/token';
    final epoch = _storage.sessionEpoch;
    final dpopPem = _generateKey();
    var interval = session.intervalSeconds;
    String? nonce = _lastDpopNonce;

    while (!isCancelled() && !session.isExpired) {
      await Future<void>.delayed(Duration(seconds: interval));
      if (isCancelled() || session.isExpired) return false;
      _storage.checkSession(epoch);

      http.Response? resp;
      for (var attempt = 0; attempt < 3; attempt++) {
        resp = await _postTokenWithRetry(
          tokenUrl,
          signDpop: () => _sign(dpopPem, 'POST', tokenUrl, nonce: nonce),
          body: {
            'grant_type': 'urn:ietf:params:oauth:grant-type:device_code',
            'device_code': session.deviceCode,
            'client_id': desktopClientId,
          },
        );
        _rememberNonce(resp.headers);
        final nextNonce = _extractNonce(resp.headers);
        if (resp.statusCode != 200 &&
            nextNonce != null &&
            nextNonce != nonce &&
            attempt < 2) {
          nonce = nextNonce;
          continue;
        }
        break;
      }
      if (resp == null) continue;
      if (resp.statusCode == 200) {
        final data = jsonDecode(resp.body) as Map<String, dynamic>;
        final access = data['access_token'] as String? ?? '';
        final refresh = data['refresh_token'] as String? ?? '';
        final expiresIn = (data['expires_in'] as num?)?.toInt() ?? 3600;
        if (access.isEmpty || refresh.isEmpty) {
          throw StateError('Device token response missing access/refresh');
        }
        final expiryMs =
            DateTime.now().millisecondsSinceEpoch + expiresIn * 1000;
        _storage.checkSession(epoch);
        final String owner;
        if (_storage.spDc.isNotEmpty) {
          owner = await _verifyOwner(access);
        } else {
          final profiles = AccountProfileService(_client);
          const desktop = SpotifyClientProfile.desktop;
          final profile =
              await profiles
                  .fetchProfileAttributes(
                    accessToken: access,
                    clientToken: await ensureDesktopClientToken(),
                    profile: desktop,
                  )
                  .timeout(const Duration(seconds: 15)) ??
              await profiles
                  .fetchMe(access, profile: desktop)
                  .timeout(const Duration(seconds: 15));
          owner = profile?.id ?? '';
          if (owner.isNotEmpty) {
            await _storage.setUsername(owner);
            if (profile != null && profile.displayName.isNotEmpty) {
              await _storage.setDisplayName(profile.displayName);
            }
            if (profile != null && profile.avatarUrl.isNotEmpty) {
              await _storage.setAvatarUrl(profile.avatarUrl);
            }
          }
          await _storage.markDesktopSession();
        }
        _storage.checkSession(epoch);
        final saved = await _storage.setPlayPlayCredentials(
          owner: owner,
          refreshToken: refresh,
          dpopPem: dpopPem,
          accessToken: access,
          accessExpiryMs: expiryMs,
        );
        if (!saved) throw StateError('Could not save Desktop QR grant');
        _lostGrant.value = null;
        _statusChanged();
        return true;
      }

      String errCode = '';
      try {
        final decoded = jsonDecode(resp.body);
        if (decoded is Map) errCode = decoded['error']?.toString() ?? '';
      } catch (_) {}

      if (errCode == 'authorization_pending') {
        continue;
      }
      if (errCode == 'slow_down') {
        interval = (interval + 5).clamp(5, 30);
        continue;
      }
      if (errCode == 'expired_token' || errCode == 'access_denied') {
        return false;
      }
      throw StateError(
        'Device authorization poll failed HTTP ${resp.statusCode} ($errCode)',
      );
    }
    return false;
  }

  Future<String> _verifyOwner(String access) async {
    final profiles = AccountProfileService(_client);
    const desktop = SpotifyClientProfile.desktop;
    final profile = await profiles
        .fetchProfileAttributes(
          accessToken: access,
          clientToken: await ensureDesktopClientToken(),
          profile: desktop,
        )
        .timeout(const Duration(seconds: 15));
    final owner = profile != null && profile.id.isNotEmpty
        ? profile.id
        : (await profiles
                  .fetchMe(access, profile: desktop)
                  .timeout(const Duration(seconds: 15)))
              ?.id;
    if (owner == null || owner.isEmpty || owner != _storage.username) {
      throw StateError('Could not verify Desktop account');
    }
    return owner;
  }

  Future<void> _exchangeCodeWithDpop({
    required String code,
    required String codeVerifier,
    required String redirectUri,
    required String dpopPem,
    required void Function() checkActive,
  }) async {
    const tokenUrl = 'https://accounts.spotify.com/api/token';
    String? nonce = _lastDpopNonce;
    for (var attempt = 0; attempt < 3; attempt++) {
      checkActive();
      final resp = await _postTokenWithRetry(
        tokenUrl,
        signDpop: () => _sign(dpopPem, 'POST', tokenUrl, nonce: nonce),
        body: {
          'grant_type': 'authorization_code',
          'code': code,
          'redirect_uri': redirectUri,
          'client_id': desktopClientId,
          'code_verifier': codeVerifier,
        },
      );
      _rememberNonce(resp.headers);
      if (resp.statusCode == 200) {
        final data = jsonDecode(resp.body) as Map<String, dynamic>;
        final access = data['access_token'] as String? ?? '';
        final refresh = data['refresh_token'] as String? ?? '';
        final expiresIn = (data['expires_in'] as num?)?.toInt() ?? 3600;
        if (access.isEmpty || refresh.isEmpty) {
          throw StateError('OAuth token response missing access/refresh token');
        }
        final expiryMs =
            DateTime.now().millisecondsSinceEpoch + expiresIn * 1000;
        checkActive();
        final owner = await _verifyOwner(access);
        checkActive();
        final saved = await _storage.setPlayPlayCredentials(
          owner: owner,
          refreshToken: refresh,
          dpopPem: dpopPem,
          accessToken: access,
          accessExpiryMs: expiryMs,
        );
        if (!saved) throw StateError('Could not save Desktop grant');
        _lostGrant.value = null;
        return;
      }
      final nextNonce = _extractNonce(resp.headers);
      if (nextNonce != null && nextNonce != nonce && attempt < 2) {
        nonce = nextNonce;
        continue;
      }
      throw StateError(
        'Desktop OAuth2 code exchange failed HTTP ${resp.statusCode}',
      );
    }
  }

  /// Optional zero-network fallback on desktop: imports local Spotify Desktop
  /// `dbrts` (DpopBoundRefreshTokenStorage) if present. The file isn't read
  /// while the Desktop API setting is off.
  Future<bool> tryImportLocalDbrts() async {
    if (hasDesktopCredentials) return true;
    if (!isEnabled() || _storage.spDc.isNotEmpty) return false;
    final epoch = _storage.sessionEpoch;
    final File? f = _localDbrtsFile();
    if (f == null || !f.existsSync()) return false;
    try {
      final raw = await f.readAsBytes();
      _storage.checkSession(epoch);
      if (!isEnabled() || _storage.spDc.isNotEmpty) return false;
      final rustParsed = PlayPlayNativeFfi.tryParseDbrts(raw);
      final String refreshToken;
      final String pem;
      if (rustParsed != null) {
        refreshToken = rustParsed.refreshToken;
        pem = rustParsed.dpopPem;
      } else {
        final top = _pbFields(raw);
        final itemBytes = top.firstWhere((e) => e.$1 == 1).$2;
        final item = _pbFields(itemBytes);
        final rtMsg = _pbFields(item.firstWhere((e) => e.$1 == 1).$2);
        final dpopMsg = _pbFields(item.firstWhere((e) => e.$1 == 2).$2);
        refreshToken = utf8.decode(rtMsg.firstWhere((e) => e.$1 == 1).$2);
        pem = utf8.decode(
          _pbFields(
            dpopMsg.firstWhere((e) => e.$1 == 1).$2,
          ).firstWhere((e) => e.$1 == 1).$2,
        );
      }
      if (refreshToken.isNotEmpty && pem.contains('PRIVATE KEY')) {
        await _storage.setPlayPlayCredentials(
          refreshToken: refreshToken,
          dpopPem: pem,
          accessToken: '',
          accessExpiryMs: 0,
        );
        _statusChanged();
        debugPrint('[playplay-auth] Auto-imported local Spotify Desktop dbrts');
        return true;
      }
    } catch (e) {
      debugPrint('[playplay-auth] Local dbrts import skipped: $e');
    }
    return false;
  }

  static File? _defaultDbrtsFile() {
    if (kIsWeb) return null;
    if (Platform.isWindows) {
      final local = Platform.environment['LOCALAPPDATA'] ?? '';
      return local.isEmpty ? null : File('$local\\Spotify\\dbrts');
    }
    if (Platform.isMacOS) {
      final home = Platform.environment['HOME'] ?? '';
      return home.isEmpty
          ? null
          : File('$home/Library/Application Support/Spotify/dbrts');
    }
    if (Platform.isLinux) {
      final home = Platform.environment['HOME'] ?? '';
      final xdg = Platform.environment['XDG_CACHE_HOME'] ?? '$home/.cache';
      return File('$xdg/spotify/dbrts');
    }
    return null;
  }

  void _checkPendingSession() {
    final epoch = _storage.sessionEpoch;
    _storage.checkSession(epoch);
    if (epoch == _pendingEpoch) return;
    _pendingEpoch = epoch;
    _lastDpopNonce = null;
    _accessInFlight = null;
    _clientTokenInFlight = null;
  }

  /// Wait for any in-flight refresh to persist before the window closes.
  /// Spotify rotates refresh tokens on refresh; killing the process mid-flight
  /// would leave the revoked token on disk and break the next launch.
  Future<void> settle() async {
    final inFlight = _accessInFlight;
    if (inFlight == null) return;
    try {
      await inFlight;
    } catch (_) {}
  }

  /// Returns a valid Desktop DPoP-refreshed Bearer Access Token.
  Future<String> ensureDesktopAccessToken({bool forceRefresh = false}) async {
    _checkPendingSession();
    if (!hasDesktopCredentials) {
      await tryImportLocalDbrts();
    }
    if (!hasDesktopCredentials) {
      throw StateError('Desktop PlayPlay credentials not available');
    }
    if (!forceRefresh &&
        _storage.playPlayAccessToken.isNotEmpty &&
        _isFresh(_storage.playPlayAccessExpiry)) {
      return _storage.playPlayAccessToken;
    }
    if (_accessInFlight != null) return _accessInFlight!;
    late final Future<String> pending;
    pending = _refreshDesktopAccessToken().whenComplete(() {
      if (identical(_accessInFlight, pending)) {
        _accessInFlight = null;
        _statusChanged();
      }
    });
    _statusChanged();
    return _accessInFlight = pending;
  }

  static String? _extractNonce(Map<String, String> headers) {
    final v = headers['dpop-nonce'] ?? headers['DPoP-Nonce'];
    return (v != null && v.isNotEmpty) ? v : null;
  }

  void _rememberNonce(Map<String, String> headers) {
    final next = _extractNonce(headers);
    if (next != null) _lastDpopNonce = next;
  }

  /// Proactively refreshes expired Desktop OAuth tokens when the app resumes
  /// from background so the first foreground API call does not race with a
  /// stale token or cold connection.
  Future<void> refreshIfExpiredOnResume() async {
    if (!useForApi) return;
    final futures = <Future<Object?>>[];
    if (_storage.playPlayAccessToken.isEmpty ||
        !_isFresh(_storage.playPlayAccessExpiry)) {
      futures.add(ensureDesktopAccessToken().catchError((Object _) => ''));
    }
    if (_storage.playPlayClientToken.isEmpty ||
        !_isFresh(_storage.playPlayClientTokenExpiry)) {
      futures.add(ensureDesktopClientToken().catchError((Object _) => ''));
    }
    if (futures.isNotEmpty) await Future.wait(futures);
  }

  Future<http.Response> _postTokenWithRetry(
    String tokenUrl, {
    required String Function() signDpop,
    required Map<String, String> body,
  }) async {
    const retryDelays = [
      Duration(milliseconds: 500),
      Duration(milliseconds: 1200),
    ];
    Object? lastError;
    for (var retry = 0; retry <= retryDelays.length; retry++) {
      try {
        final resp = await _client
            .post(
              Uri.parse(tokenUrl),
              headers: {
                'Content-Type': 'application/x-www-form-urlencoded',
                'DPoP': signDpop(),
                'User-Agent': desktopUserAgent,
              },
              body: body,
            )
            .timeout(const Duration(seconds: 20));
        if (resp.statusCode >= 500 && retry < retryDelays.length) {
          Http2Client.resetConnections();
          await Future<void>.delayed(retryDelays[retry]);
          continue;
        }
        return resp;
      } on SocketException catch (e) {
        lastError = e;
      } on TimeoutException catch (e) {
        lastError = e;
      } on http.ClientException catch (e) {
        lastError = e;
      }
      if (retry < retryDelays.length) {
        Http2Client.resetConnections();
        await Future<void>.delayed(retryDelays[retry]);
      }
    }
    throw lastError!;
  }

  Future<String> _refreshDesktopAccessToken() async {
    const tokenUrl = 'https://accounts.spotify.com/api/token';
    final epoch = _storage.sessionEpoch;
    final pem = _storage.playPlayDpopPem;
    final refreshToken = _storage.playPlayRefreshToken;
    final owner = _storage.username;
    final grantOwner = _storage.desktopOAuthOwner;
    String? nonce = _lastDpopNonce;

    bool sameGrant() =>
        owner == _storage.username &&
        grantOwner == _storage.desktopOAuthOwner &&
        pem == _storage.playPlayDpopPem &&
        refreshToken == _storage.playPlayRefreshToken;

    Future<Never> invalidateGrant() async {
      _storage.checkSession(epoch);
      if (!sameGrant()) {
        throw StateError('Desktop grant was replaced');
      }
      _lastDpopNonce = null;
      final hadWebGrant = hasWebGrant;
      final cleared = _storage.setPlayPlayCredentials(
        fallbackOwner: hadWebGrant ? owner : null,
        refreshToken: '',
        dpopPem: '',
        accessToken: '',
        accessExpiryMs: 0,
      );
      // The preference cache updates synchronously. Mark the loss before
      // yielding so startup cannot open a new consent screen mid-refresh.
      if (hadWebGrant) _lostGrant.value = epoch;
      final saved = await cleared.catchError((Object _) => false);
      _storage.checkSession(epoch);
      if (!saved) {
        debugPrint('[playplay-auth] Failed to persist Desktop grant removal');
      } else {
        debugPrint('[playplay-auth] Removed invalid Desktop grant');
      }
      throw _GrantInvalidated();
    }

    for (var attempt = 0; attempt < 3; attempt++) {
      final http.Response resp;
      try {
        resp = await _postTokenWithRetry(
          tokenUrl,
          signDpop: () => _sign(pem, 'POST', tokenUrl, nonce: nonce),
          body: {
            'grant_type': 'refresh_token',
            'refresh_token': refreshToken,
            'client_id': desktopClientId,
          },
        );
      } on DpopSigningException catch (e) {
        if (!e.invalidKey) rethrow;
        return invalidateGrant();
      }
      _rememberNonce(resp.headers);
      if (resp.statusCode == 200) {
        final data = jsonDecode(resp.body) as Map<String, dynamic>;
        final access = data['access_token'] as String? ?? '';
        final returnedRefresh = data['refresh_token'] as String?;
        final newRefresh =
            (returnedRefresh != null && returnedRefresh.isNotEmpty)
            ? returnedRefresh
            : refreshToken;
        final expiresIn = (data['expires_in'] as num?)?.toInt() ?? 3600;
        final expiryMs =
            DateTime.now().millisecondsSinceEpoch + expiresIn * 1000;
        _storage.checkSession(epoch);
        if (access.isEmpty || !sameGrant()) {
          throw StateError('Invalid or superseded Desktop refresh');
        }
        await _storage.setPlayPlayCredentials(
          owner: _storage.desktopOAuthOwner,
          refreshToken: newRefresh,
          dpopPem: pem,
          accessToken: access,
          accessExpiryMs: expiryMs,
        );
        return access;
      }
      final nextNonce = _extractNonce(resp.headers);
      if (nextNonce != null && nextNonce != nonce && attempt < 2) {
        nonce = nextNonce;
        continue;
      }
      // A revoked grant must not prevent reauthorization on the next
      // enable. Do not sign out Web or retry a possibly non-idempotent write.
      if (resp.statusCode == 400 || resp.statusCode == 401) {
        _storage.checkSession(epoch);
        Object? error;
        try {
          error = jsonDecode(resp.body);
        } catch (_) {
          error = null;
        }
        if (error is Map && error['error'] == 'invalid_grant') {
          return invalidateGrant();
        }
      }
      throw StateError('Desktop DPoP refresh failed HTTP ${resp.statusCode}');
    }
    throw StateError('Desktop DPoP refresh exhausted retries');
  }

  /// Returns a valid Desktop `client-token` matching `desktopClientId`.
  Future<String> ensureDesktopClientToken() async {
    _checkPendingSession();
    if (_storage.playPlayClientToken.isNotEmpty &&
        _isFresh(_storage.playPlayClientTokenExpiry)) {
      return _storage.playPlayClientToken;
    }
    if (_clientTokenInFlight != null) return _clientTokenInFlight!;
    late final Future<String> pending;
    pending = _fetchDesktopClientToken().whenComplete(() {
      if (identical(_clientTokenInFlight, pending)) _clientTokenInFlight = null;
    });
    return _clientTokenInFlight = pending;
  }

  Future<String> _stableDeviceId() async {
    var id = _storage.deviceId;
    if (id.isEmpty) {
      id = SpotifyAuthConstants.generateDeviceId();
      await _storage.setDeviceId(id);
    }
    return id;
  }

  Future<String> _fetchDesktopClientToken() async {
    final epoch = _storage.sessionEpoch;
    final deviceId = await _stableDeviceId();
    final pbReq =
        PlayPlayNativeFfi.tryBuildClientTokenReq(
          SpotifyAuthConstants.desktopVersion,
          desktopClientId,
          deviceId,
        ) ??
        _concat([
          _pbVarint(1, 1),
          _pbBytes(
            2,
            _concat([
              _pbBytes(1, utf8.encode(SpotifyAuthConstants.desktopVersion)),
              _pbBytes(2, utf8.encode(desktopClientId)),
              _pbBytes(
                3,
                _concat([
                  _pbBytes(
                    1,
                    _pbBytes(
                      4,
                      _concat([
                        _pbVarint(1, 10),
                        _pbVarint(3, 22631),
                        _pbVarint(5, 9),
                      ]),
                    ),
                  ),
                  _pbBytes(2, utf8.encode(deviceId)),
                ]),
              ),
            ]),
          ),
        ]);

    http.Response? resp;
    Object? lastError;
    for (var retry = 0; retry < 2; retry++) {
      try {
        resp = await _client
            .post(
              Uri.parse('https://clienttoken.spotify.com/v1/clienttoken'),
              headers: {
                'Content-Type': 'application/x-protobuf',
                'Accept': 'application/json',
                'User-Agent': desktopUserAgent,
              },
              body: pbReq,
            )
            .timeout(const Duration(seconds: 20));
        if (resp.statusCode >= 500 && retry == 0) {
          Http2Client.resetConnections();
          await Future<void>.delayed(const Duration(milliseconds: 500));
          continue;
        }
        break;
      } on SocketException catch (e) {
        lastError = e;
      } on TimeoutException catch (e) {
        lastError = e;
      } on http.ClientException catch (e) {
        lastError = e;
      }
      if (retry == 0) {
        Http2Client.resetConnections();
        await Future<void>.delayed(const Duration(milliseconds: 500));
      }
    }
    if (resp == null) throw lastError!;
    if (resp.statusCode != 200) {
      throw StateError('Desktop client-token HTTP ${resp.statusCode}');
    }
    final data = jsonDecode(resp.body) as Map<String, dynamic>;
    final granted = data['granted_token'] as Map<String, dynamic>?;
    final token = granted?['token'] as String? ?? '';
    final ttl = (granted?['expires_after_seconds'] as num?)?.toInt() ?? 3600;
    if (token.isEmpty) {
      throw StateError('Desktop client-token response missing token');
    }
    final expiryMs = DateTime.now().millisecondsSinceEpoch + ttl * 1000;
    _storage.checkSession(epoch);
    await _storage.setPlayPlayClientToken(token, expiryMs);
    return token;
  }

  // Minimal Protobuf helpers for dbrts & client-token
  static Uint8List _encodeVarint(int value) {
    final out = <int>[];
    var v = value;
    while (true) {
      final b = v & 0x7F;
      v >>>= 7;
      if (v != 0) {
        out.add(b | 0x80);
      } else {
        out.add(b);
        break;
      }
    }
    return Uint8List.fromList(out);
  }

  static Uint8List _pbVarint(int fn, int v) => v == 0
      ? Uint8List(0)
      : _concat([_encodeVarint((fn << 3) | 0), _encodeVarint(v)]);

  static Uint8List _pbBytes(int fn, List<int> b) => b.isEmpty
      ? Uint8List(0)
      : _concat([
          _encodeVarint((fn << 3) | 2),
          _encodeVarint(b.length),
          Uint8List.fromList(b),
        ]);

  static Uint8List _concat(List<Uint8List> parts) {
    final total = parts.fold<int>(0, (s, p) => s + p.length);
    final out = Uint8List(total);
    var off = 0;
    for (final p in parts) {
      out.setAll(off, p);
      off += p.length;
    }
    return out;
  }

  static List<(int, Uint8List)> _pbFields(Uint8List buf) {
    final out = <(int, Uint8List)>[];
    var pos = 0;
    int readVarint() {
      var res = 0;
      var shift = 0;
      while (pos < buf.length) {
        final b = buf[pos++];
        res |= (b & 0x7F) << shift;
        if ((b & 0x80) == 0) return res;
        shift += 7;
      }
      throw const FormatException('Truncated varint');
    }

    while (pos < buf.length) {
      final tag = readVarint();
      final fn = tag >> 3;
      final wt = tag & 7;
      if (wt == 0) {
        readVarint();
      } else if (wt == 2) {
        final len = readVarint();
        out.add((fn, Uint8List.sublistView(buf, pos, pos + len)));
        pos += len;
      } else if (wt == 1) {
        pos += 8;
      } else if (wt == 5) {
        pos += 4;
      } else {
        break;
      }
    }
    return out;
  }
}

class _GrantInvalidated extends StateError {
  _GrantInvalidated() : super('Desktop authorization is no longer valid');
}
