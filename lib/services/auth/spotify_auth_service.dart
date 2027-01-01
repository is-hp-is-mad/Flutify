import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;

import '../../core/constants/spotify_endpoints.dart';
import '../network/http2_client.dart';
import '../rust_backend_bridge.dart';
import '../storage/auth_session_store.dart';
import 'account_profile_service.dart';
import 'auth_constants.dart';
import 'client_profile.dart';
import 'client_token_service.dart';
import 'desktop_session_service.dart';
import 'session_expired_exception.dart';
import 'session_http_client.dart';
import 'session_token_source.dart';
import 'web_token_exception.dart';
import 'web_token_service.dart';

/// Top-level controller for Spotify authentication, for both ways to sign in.
///
/// **Desktop API sign-in** ([completeDesktopSignIn]): browser OAuth or a QR
/// code as the desktop client, with no Web session. [DesktopSessionService]
/// holds the grant; tokens, headers and profile requests then all use the
/// desktop identity ([AuthSessionStore.isDesktopSession]).
///
/// **Web sign-in** ([completeWebSignIn]): the user signs in to
/// open.spotify.com in an in-app WebView (system Chrome on Linux) to obtain the Web session credential `sp_dc`, which is then used
/// with `sp_dc + TOTP` to mint an access_token; on expiry the same `sp_dc`
/// mints a new one. The app never touches the password. The client-token is
/// requested as the web player. Token renewal goes to the Rust session core
/// first ([SessionTokenSource]), with results written back to
/// [AuthSessionStore] by session epoch; when Rust does not handle it
/// (gateways / tests), Dart HTTP is used.
///
/// Note: accessing Spotify as the official client violates Spotify's Terms of
/// Service and risks account restrictions; testing with a secondary account
/// is recommended.
class SpotifyAuthService {
  /// Early renewal margin: a token with less remaining validity than this is
  /// treated as expired.
  static const int _refreshMarginMs = 60 * 1000;

  /// The client that owns the current tokens: the client-token and request
  /// headers must use the same identity.
  SpotifyClientProfile get _profile => _storage.isDesktopSession
      ? SpotifyClientProfile.desktop
      : SpotifyClientProfile.web;

  final AuthSessionStore _storage;
  final http.Client _client;
  final ClientTokenService _clientTokenService;
  final AccountProfileService _profiles;

  /// Token renewal source (the Rust session core in production); when null,
  /// only Dart HTTP is used.
  final SessionTokenSource? _tokens;

  /// Optional custom username resolver (only injected as a test double;
  /// production no longer connects to the Desktop AP by default).
  final Future<String> Function(String accessToken, String deviceId)?
  _usernameResolver;

  /// Renews Desktop API sessions; attached at startup.
  DesktopSessionService? _desktop;

  /// The renewal request in progress: concurrent calls share the same Future
  /// to avoid hitting the token endpoint repeatedly.
  Future<String>? _refreshInFlight;
  Future<String>? _clientTokenInFlight;

  /// The sign-in is no longer valid: the server revoked the renewal
  /// credential and the only fix is to sign in again. Once set, the token
  /// endpoint is no longer requested (to avoid hitting it on every request);
  /// cleared on sign-in or sign-out. Not persisted: restarting the app tries
  /// renewal once more.
  final ValueNotifier<bool> sessionExpired = ValueNotifier(false);

  SpotifyAuthService._(
    this._storage,
    this._client,
    this._usernameResolver,
    this._tokens,
  ) : _clientTokenService = ClientTokenService(_client),
      _profiles = AccountProfileService(_client) {
    _storage.sessionInvalidated.addListener(() {
      _refreshInFlight = null;
      _clientTokenInFlight = null;
      sessionExpired.value = false;
    });
  }

  factory SpotifyAuthService(
    AuthSessionStore storage, [
    http.Client? client,
    Future<String> Function(String accessToken, String deviceId)?
    usernameResolver,
    SessionTokenSource? tokens,
  ]) {
    final http.Client effectiveClient = SessionHttpClient(
      storage,
      client ?? appHttpClient(),
    );
    return SpotifyAuthService._(
      storage,
      effectiveClient,
      usernameResolver,
      // Consistent with other services: when a custom http.Client is
      // injected (tests), Rust is not used.
      tokens ?? (client == null ? const RustSessionTokenSource() : null),
    );
  }

  void attachDesktopSession(DesktopSessionService desktop) {
    _desktop = desktop;
  }

  bool get isLoggedIn => _storage.isLoggedIn;

  /// Signed in with the Desktop API only (no Web session).
  bool get isDesktopSession => _storage.isDesktopSession;
  ValueListenable<int> get sessionInvalidated => _storage.sessionInvalidated;
  String get username => _storage.username;
  String get displayName => _storage.displayName.isNotEmpty
      ? _storage.displayName
      : _storage.username;
  String get avatarUrl => _storage.avatarUrl;

  /// Client headers that API requests should carry (User-Agent / app-platform
  /// / spotify-app-version), matching the client that owns the token.
  Map<String, String> get clientHeaders {
    if (!isLoggedIn) return const {};
    return {'user-agent': _profile.userAgent, ..._profile.headers};
  }

  /// access_token expiry time; null when signed out.
  DateTime? get accessTokenExpiry {
    final ms = _storage.accessTokenExpiry;
    return ms == 0 ? null : DateTime.fromMillisecondsSinceEpoch(ms);
  }

  /// Device ID: generated and persisted on first call (the client-token is
  /// bound to it, so it must not be changed casually).
  Future<String> _deviceId() async {
    var id = _storage.deviceId;
    if (id.isEmpty) {
      id = SpotifyAuthConstants.generateDeviceId();
      await _storage.setDeviceId(id);
    }
    return id;
  }

  static bool _isFresh(int expiryMs) =>
      expiryMs > DateTime.now().millisecondsSinceEpoch + _refreshMarginMs;

  // ---------------------------------------------------------------------------
  // client-token
  // ---------------------------------------------------------------------------

  /// Gets a valid client-token for the current identity; requests a new one
  /// when it is expired, missing, or belongs to a different identity.
  Future<String> ensureClientToken() {
    _storage.checkSession(_storage.sessionEpoch);
    if (_storage.clientToken.isNotEmpty &&
        _storage.clientTokenProfile == _profile.name &&
        _isFresh(_storage.clientTokenExpiry)) {
      return Future.value(_storage.clientToken);
    }
    if (_clientTokenInFlight != null) return _clientTokenInFlight!;
    late final Future<String> pending;
    pending = _requestClientToken().whenComplete(() {
      if (identical(_clientTokenInFlight, pending)) _clientTokenInFlight = null;
    });
    return _clientTokenInFlight = pending;
  }

  Future<String> _requestClientToken() async {
    final epoch = _storage.sessionEpoch;
    final deviceId = await _deviceId();
    _storage.checkSession(epoch);
    final profile = _profile;
    final SessionToken granted = profile == SpotifyClientProfile.desktop
        ? await _desktopService.requestClientToken(deviceId)
        : await _tokens?.refreshClientToken(_storage) ??
              await _requestClientTokenDart(deviceId);
    await _storage.writeSession(epoch, [
      () => _storage.setClientToken(granted.token),
      () => _storage.setClientTokenExpiry(granted.expiryMs),
      () => _storage.setClientTokenProfile(profile.name),
    ]);
    RustBackendBridge.syncSession(_storage);
    return granted.token;
  }

  Future<SessionToken> _requestClientTokenDart(String deviceId) async {
    final granted = await _clientTokenService.request(deviceId);
    return (
      token: granted.token,
      expiryMs: granted.expiryEpochMs(DateTime.now()),
    );
  }

  /// Mints a new Web access_token with `sp_dc`: the Rust session core first,
  /// falling back to Dart HTTP when it does not handle it.
  Future<SessionToken> _mintWebToken() async =>
      await _webTokenViaSource() ??
      await WebTokenService.mintTokenForSpDc(_storage.spDc, client: _client);

  Future<SessionToken?> _webTokenViaSource() {
    final tokens = _tokens;
    if (tokens == null) return Future.value();
    return refreshWebTokenVia(tokens, _storage);
  }

  // ---------------------------------------------------------------------------
  // Web sign-in
  // ---------------------------------------------------------------------------

  /// Establishes the global signed-in state from a completed Web session
  /// (`sp_dc` + the minted `webAccessToken`).
  Future<void> completeWebSignIn() async {
    final epoch = _storage.sessionEpoch;
    _storage.checkSession(epoch);
    var token = _storage.webAccessToken;
    var expiryMs = _storage.webAccessTokenExpiry;
    if (token.isEmpty || !_isFresh(expiryMs)) {
      final minted = await _mintWebToken();
      token = minted.token;
      expiryMs = minted.expiryMs;
    }
    await _storage.writeSession(epoch, [
      _storage.markDesktopSession,
      () => _storage.setWebAccessToken(token, expiryMs),
      () => _storage.setAccessToken(token),
      () => _storage.setAccessTokenExpiry(expiryMs),
    ]);
    sessionExpired.value = false;
    RustBackendBridge.syncSession(_storage);
    try {
      await ensureClientToken();
    } catch (_) {}
    _storage.checkSession(epoch);
    try {
      await _loadProfile();
    } catch (_) {}
    _storage.checkSession(epoch);
  }

  // ---------------------------------------------------------------------------
  // Desktop API sign-in
  // ---------------------------------------------------------------------------

  DesktopSessionService get _desktopService =>
      _desktop ?? (throw StateError('Desktop sign-in is not available'));

  /// Finishes a sign-in that [DesktopSessionService] has just saved: fetches
  /// the client-token and the account profile.
  Future<void> completeDesktopSignIn() async {
    final epoch = _storage.sessionEpoch;
    _storage.checkSession(epoch);
    if (!_storage.isDesktopSession) {
      throw StateError('Desktop sign-in was not completed');
    }
    sessionExpired.value = false;
    RustBackendBridge.syncSession(_storage);
    try {
      await ensureClientToken();
    } catch (_) {}
    _storage.checkSession(epoch);
    try {
      await _loadProfile();
    } catch (_) {}
    _storage.checkSession(epoch);
  }

  Future<String> _refreshDesktop() async {
    final epoch = _storage.sessionEpoch;
    try {
      final renewed = await _desktopService.refreshAccessToken();
      sessionExpired.value = false;
      return renewed.token;
    } on SessionExpiredException {
      if (epoch == _storage.sessionEpoch) sessionExpired.value = true;
      rethrow;
    }
  }

  // ---------------------------------------------------------------------------
  // Token renewal
  // ---------------------------------------------------------------------------

  /// Whether the stored access_token is non-empty and still inside its fresh
  /// validity window.
  bool get hasFreshAccessToken =>
      _storage.accessToken.isNotEmpty && _isFresh(_storage.accessTokenExpiry);

  /// Proactively refreshes expired access / client tokens when the app returns
  /// to the foreground after being suspended or backgrounded.
  Future<void> refreshIfExpiredOnResume() async {
    if (!isLoggedIn || sessionExpired.value) return;
    final futures = <Future<Object?>>[];
    if (!hasFreshAccessToken) {
      futures.add(ensureAccessToken().catchError((Object _) => ''));
    }
    if (_storage.clientToken.isEmpty ||
        _storage.clientTokenProfile != _profile.name ||
        !_isFresh(_storage.clientTokenExpiry)) {
      futures.add(ensureClientToken().catchError((Object _) => ''));
    }
    if (futures.isNotEmpty) await Future.wait(futures);
  }

  /// Returns a valid access_token; renews it when expired (minted with `sp_dc`
  /// in a Web session, refreshed in a Desktop session).
  Future<String> ensureAccessToken() {
    _storage.checkSession(_storage.sessionEpoch);
    if (_storage.accessToken.isNotEmpty &&
        _isFresh(_storage.accessTokenExpiry)) {
      return Future.value(_storage.accessToken);
    }
    return refreshAccessToken();
  }

  /// Forces renewal (concurrent calls are merged).
  Future<String> refreshAccessToken() {
    if (!_storage.isLoggedIn) {
      return Future.error(StateError('未登录，无法获取 access_token'));
    }
    if (sessionExpired.value) {
      return Future.error(const SessionExpiredException());
    }
    if (_refreshInFlight != null) return _refreshInFlight!;
    late final Future<String> pending;
    pending = _refresh().whenComplete(() {
      if (identical(_refreshInFlight, pending)) _refreshInFlight = null;
    });
    return _refreshInFlight = pending;
  }

  /// Waits for an in-progress renewal to be persisted (call before closing
  /// the window).
  Future<void> settle() async {
    try {
      await _refreshInFlight;
    } catch (_) {}
    // May still wait for an answer its callers have given up on
    await _desktop?.settle();
  }

  Future<String> _refresh() async {
    if (_storage.isDesktopSession) return _refreshDesktop();
    final epoch = _storage.sessionEpoch;
    // No Web session: desktop authorization sessions from older versions
    // (refresh_token only) are no longer supported; sign in again.
    if (_storage.spDc.isEmpty) {
      sessionExpired.value = true;
      throw const SessionExpiredException();
    }
    try {
      final minted = await _mintWebToken();
      await _storage.writeSession(epoch, [
        _storage.markDesktopSession,
        () => _storage.setWebAccessToken(minted.token, minted.expiryMs),
        () => _storage.setAccessToken(minted.token),
        () => _storage.setAccessTokenExpiry(minted.expiryMs),
      ]);
      sessionExpired.value = false;
      RustBackendBridge.syncSession(_storage);
      return _storage.accessToken;
    } on WebTokenHttpException catch (e) {
      if (epoch == _storage.sessionEpoch && e.statusCode == 401) {
        sessionExpired.value = true;
        throw const SessionExpiredException();
      }
      rethrow;
    }
  }

  // ---------------------------------------------------------------------------
  // Account profile
  // ---------------------------------------------------------------------------

  /// Tries the web player Pathfinder `profileAttributes` first (username,
  /// display name and avatar in one request), then falls back to the
  /// internal profile API / public `/v1/me` (no longer opens a Desktop AP
  /// connection).
  Future<void> _loadProfile() async {
    final epoch = _storage.sessionEpoch;
    _storage.checkSession(epoch);
    final identity = _profile;
    final webProfile = await _profiles.fetchProfileAttributes(
      accessToken: _storage.accessToken,
      clientToken: _storage.clientToken,
      profile: identity,
    );
    _storage.checkSession(epoch);
    if (webProfile != null) {
      await _storage.writeSession(epoch, [
        if (webProfile.id.isNotEmpty && _storage.username.isEmpty)
          () => _storage.setUsername(webProfile.id),
        if (webProfile.displayName.isNotEmpty)
          () => _storage.setDisplayName(webProfile.displayName),
        if (webProfile.avatarUrl.isNotEmpty)
          () => _storage.setAvatarUrl(webProfile.avatarUrl),
      ]);
      if (_storage.username.isNotEmpty) return;
    }
    if (_storage.username.isEmpty) {
      // Older versions fetched another account's profile via `profile/me`;
      // clear it first, and show the username if no new profile can be
      // fetched.
      await _storage.writeSession(epoch, [
        () => _storage.setDisplayName(''),
        () => _storage.setAvatarUrl(''),
      ]);
      final resolver = _usernameResolver;
      if (resolver != null) {
        try {
          final username = await resolver(
            _storage.accessToken,
            _storage.deviceId,
          );
          if (username.isNotEmpty) {
            await _storage.writeSession(epoch, [
              () => _storage.setUsername(username),
            ]);
          }
        } catch (_) {
          // Leave it to the /v1/me fallback (its response id is the
          // username).
        }
      }
    }
    _storage.checkSession(epoch);
    final profile =
        (_storage.username.isNotEmpty
            ? await _profiles.fetchProfileView(
                username: _storage.username,
                accessToken: _storage.accessToken,
                clientToken: _storage.clientToken,
                profile: identity,
              )
            : null) ??
        await _profiles.fetchMe(_storage.accessToken, profile: identity);
    _storage.checkSession(epoch);
    if (profile == null) return;
    await _storage.writeSession(epoch, [
      if (profile.id.isNotEmpty && _storage.username.isEmpty)
        () => _storage.setUsername(profile.id),
      if (profile.email.isNotEmpty) () => _storage.setEmail(profile.email),
      () => _storage.setDisplayName(profile.displayName),
      () => _storage.setAvatarUrl(profile.avatarUrl),
    ]);
  }

  /// A restored session needs its profile fetched again when it is missing
  /// the display name or username (e.g. the profile API failed at sign-in).
  bool get needsProfile =>
      isLoggedIn && (_storage.displayName.isEmpty || _storage.username.isEmpty);

  /// Fetches the missing profile; fails silently.
  Future<void> ensureProfile() async {
    if (!needsProfile) return;
    try {
      await ensureAccessToken();
      await ensureClientToken();
      await _loadProfile();
    } catch (_) {}
  }

  // ---------------------------------------------------------------------------
  // Sign-out
  // ---------------------------------------------------------------------------

  /// Signs out: notifies the server on a best-effort basis
  /// (`/api/logout/v1`), then clears all signed-in state (device_id is kept).
  Future<void> logout() async {
    final epoch = _storage.sessionEpoch;
    // An expired session needs no server notification (its token expired
    // long ago).
    final expired = sessionExpired.value;
    sessionExpired.value = false;
    final token = _storage.accessToken;
    if (!expired && isLoggedIn && token.isNotEmpty) {
      try {
        await _client
            .post(
              Uri.parse(
                '${SpotifyEndpoints.defaultSpClientBase}/api/logout/v1',
              ),
              headers: {
                'Authorization': 'Bearer $token',
                if (_storage.clientToken.isNotEmpty)
                  'client-token': _storage.clientToken,
                ...clientHeaders,
              },
            )
            .timeout(const Duration(seconds: 5));
      } catch (_) {}
    }
    await _storage.invalidateSession(epoch);
    RustBackendBridge.clearSession();
  }
}
