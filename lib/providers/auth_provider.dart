import 'dart:async';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;

import '../services/auth/session_expired_exception.dart';
import '../services/auth/spotify_auth_service.dart';

/// Which stage the login flow is in.
enum AuthStatus {
  /// Not logged in (the login page can be shown).
  signedOut,

  /// Logged in.
  signedIn,
}

/// Spotify account login state (Desktop API login or web login).
///
/// The UI only talks to this class: it translates the async results of
/// [SpotifyAuthService] into renderable state and Chinese error messages.
/// After a successful login / logout it calls [onSessionChanged] so the
/// outside can refresh data that depends on the login state.
class AuthProvider extends ChangeNotifier {
  final SpotifyAuthService _auth;

  /// Callback after the login state changes (login succeeded / logged out).
  VoidCallback? onSessionChanged;

  AuthStatus _status;
  AuthFailure? _failure;
  bool _refreshing = false;
  int _revision = 0;
  bool _disposed = false;

  AuthProvider(this._auth)
    : _status = _auth.isLoggedIn ? AuthStatus.signedIn : AuthStatus.signedOut {
    // When a restored session lacks profile data (nickname / username), fetch
    // it after startup; once the username arrives the library must reload
    unawaited(_backfillProfile());
    _auth.sessionExpired.addListener(notifyListeners);
    _auth.sessionInvalidated.addListener(_onSessionInvalidated);
  }

  void _onSessionInvalidated() {
    ++_revision;
    _status = AuthStatus.signedOut;
    _refreshing = false;
    _failure = const AuthFailure(
      AuthFailureKind.sessionInvalidated,
      '登录已失效，已清除登录凭据，请重新登录',
    );
    notifyListeners();
    onSessionChanged?.call();
  }

  /// Backoff intervals for fetching the profile: right after login, AP may
  /// fail to return the username and /v1/me is often rate limited; without
  /// retries the username would only appear after an app restart (the
  /// library and playlists are all addressed by username).
  static const List<Duration> _profileRetryDelays = [
    Duration.zero,
    Duration(seconds: 3),
    Duration(seconds: 8),
    Duration(seconds: 20),
  ];

  /// Fetches the profile on [_profileRetryDelays] when it is missing, and
  /// calls [onSessionChanged] to refresh dependent data once the username
  /// changes.
  Future<void> _backfillProfile() async {
    for (final delay in _profileRetryDelays) {
      if (_disposed || !_auth.needsProfile) return;
      if (delay > Duration.zero) await Future<void>.delayed(delay);
      if (_disposed || !_auth.needsProfile) return;
      final usernameBefore = _auth.username;
      await _auth.ensureProfile();
      if (_disposed || !isSignedIn) return;
      if (_auth.username != usernameBefore || !_auth.needsProfile) {
        notifyListeners();
        if (_auth.username != usernameBefore) onSessionChanged?.call();
      }
    }
  }

  @override
  void dispose() {
    _disposed = true;
    ++_revision;
    _auth.sessionExpired.removeListener(notifyListeners);
    _auth.sessionInvalidated.removeListener(_onSessionInvalidated);
    super.dispose();
  }

  /// Logged in, but the renewal credentials were revoked by the server: the
  /// UI should say "login expired" and guide the user to log in again,
  /// instead of reporting a network error.
  bool get sessionExpired => isSignedIn && _auth.sessionExpired.value;

  AuthStatus get status => _status;
  bool get isSignedIn => _status == AuthStatus.signedIn;

  /// Logged in with the Desktop API only: no web session, so songs protected
  /// by Widevine cannot be played on this device.
  bool get isDesktopSession => isSignedIn && _auth.isDesktopSession;
  bool get isRefreshing => _refreshing;

  /// Error message of the most recent operation; cleared when a new
  /// operation starts.
  String? get error => _failure?.message;

  /// The structured reason matching [error]: the UI shows localized text
  /// based on [AuthFailure.kind]; [AuthFailure.message] is only the Chinese
  /// fallback (for logs / tests).
  AuthFailure? get failure => _failure;

  String get username => _auth.username;
  String get displayName => _auth.displayName;
  String get avatarUrl => _auth.avatarUrl;
  DateTime? get accessTokenExpiry => _auth.accessTokenExpiry;

  // ---------------------------------------------------------------------------
  // Login
  // ---------------------------------------------------------------------------

  /// Completes login with a finished web session (`sp_dc` + the minted
  /// `webAccessToken`).
  Future<void> completeWebSignIn() => _completeSignIn(_auth.completeWebSignIn);

  /// Completes a Desktop API login (browser OAuth or QR code) whose grant has
  /// been saved.
  Future<void> completeDesktopSignIn() =>
      _completeSignIn(_auth.completeDesktopSignIn);

  Future<void> _completeSignIn(Future<void> Function() complete) async {
    final revision = ++_revision;
    _failure = null;
    try {
      await complete();
    } catch (e) {
      if (_disposed || revision != _revision) return;
      _failure = describeFailure(e);
      notifyListeners();
      return;
    }
    if (_disposed || revision != _revision || !_auth.isLoggedIn) return;
    _status = AuthStatus.signedIn;
    notifyListeners();
    onSessionChanged?.call();
    unawaited(_backfillProfile());
  }

  // ---------------------------------------------------------------------------
  // Logged-in operations
  // ---------------------------------------------------------------------------

  /// Renews the access_token right away (settings "Refresh token").
  Future<void> refreshToken() async {
    if (!isSignedIn || _refreshing) return;
    _refreshing = true;
    final revision = _revision;
    _failure = null;
    notifyListeners();
    try {
      await _auth.refreshAccessToken();
    } catch (e) {
      if (_disposed || revision != _revision) return;
      _failure = describeFailure(e);
    }
    if (_disposed || revision != _revision) return;
    _refreshing = false;
    notifyListeners();
  }

  Future<void> signOut() async {
    await _auth.logout();
    if (_disposed) return;
    final changed = _status != AuthStatus.signedOut;
    _failure = null;
    _status = AuthStatus.signedOut;
    notifyListeners();
    if (changed) onSessionChanged?.call();
  }

  void clearError() {
    if (_failure == null) return;
    _failure = null;
    notifyListeners();
  }

  /// Translates a low-level exception into a user-facing Chinese message
  /// (fallback text; the UI goes by the kind from [describeFailure]).
  @visibleForTesting
  static String describeError(Object e) => describeFailure(e).message;

  /// Classifies a low-level exception as an [AuthFailure], which the UI uses
  /// to show a localized message.
  static AuthFailure describeFailure(Object e) {
    if (e is SessionExpiredException) {
      return AuthFailure(AuthFailureKind.sessionExpired, e.toString());
    }
    if (e is SocketException ||
        e is TimeoutException ||
        e is http.ClientException) {
      return const AuthFailure(
        AuthFailureKind.network,
        '无法连接到 Spotify，请检查网络或代理',
      );
    }
    if (e is StateError) {
      return AuthFailure(AuthFailureKind.message, e.message, detail: e.message);
    }
    return AuthFailure(AuthFailureKind.failed, '登录失败：$e', detail: '$e');
  }
}

/// Categories of login errors: the UI shows localized text per category.
enum AuthFailureKind {
  /// The server invalidated the login; credentials have been cleared.
  sessionInvalidated,

  /// Login expired.
  sessionExpired,

  /// Network unreachable (including proxy problems).
  network,

  /// The raw description from the lower layer; [AuthFailure.detail] is shown
  /// as is.
  message,

  /// Other failures, shown as `登录失败：detail`.
  failed,
}

class AuthFailure {
  const AuthFailure(this.kind, this.message, {this.detail = ''});

  final AuthFailureKind kind;

  /// Chinese fallback text.
  final String message;

  /// Low-level exception description (not translated).
  final String detail;

  @override
  bool operator ==(Object other) =>
      other is AuthFailure &&
      other.kind == kind &&
      other.message == message &&
      other.detail == detail;

  @override
  int get hashCode => Object.hash(kind, message, detail);
}
