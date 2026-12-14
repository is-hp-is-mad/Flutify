import '../../core/rust_core.dart';
import '../../src/rust/api/session_tokens.dart' as rust;
import '../rust_backend_bridge.dart';
import '../storage/auth_session_store.dart';
import 'auth_constants.dart';
import 'web_token_exception.dart';

/// A renewed token and its expiry time (millisecond timestamp).
typedef SessionToken = ({String token, int expiryMs});

/// Source for renewing session tokens (in production, the Rust session core
/// [RustSessionTokenSource]).
///
/// Returning null means it does not handle this request (Rust core not
/// loaded, target needs a custom gateway, transport failure), and the caller
/// falls back to the Dart HTTP implementation. Deterministic failures such
/// as HTTP rejections are thrown directly:
/// - Web token: [WebTokenHttpException] (status code),
///   [WebSignInRequiredException] (missing sp_dc), [StateError].
/// - client-token: [StateError].
///
/// The caller writes the result back to [AuthSessionStore] by session epoch.
abstract interface class SessionTokenSource {
  /// Forces a new Web access_token to be minted with the session's `sp_dc`.
  Future<SessionToken?> refreshWebAccessToken(AuthSessionStore storage);

  /// Forces a new web player client-token to be requested with the session's
  /// device_id.
  Future<SessionToken?> refreshClientToken(AuthSessionStore storage);
}

/// Common handling before a [SessionTokenSource] renewal result is written
/// back: a 401 from the token endpoint means `sp_dc` was revoked. Consistent
/// with how [SessionHttpClient] handles Dart requests, this clears the
/// session's signed-in state (including WebView cookies).
Future<SessionToken?> refreshWebTokenVia(
  SessionTokenSource source,
  AuthSessionStore storage,
) async {
  final epoch = storage.sessionEpoch;
  try {
    return await source.refreshWebAccessToken(storage);
  } on WebTokenHttpException catch (e) {
    if (e.statusCode == 401) await storage.invalidateSession(epoch);
    rethrow;
  }
}

/// Token renewal through the Rust session core (`spotify_session`):
/// single-flight, with results written back to the Rust session by epoch.
///
/// Before each call, the session stored in Dart (sp_dc / device_id / epoch)
/// is synced to Rust; the proxy is chosen per target address by
/// [RustBackendBridge.proxyForUrl], and requests that need a gateway are
/// handed back to Dart.
class RustSessionTokenSource implements SessionTokenSource {
  const RustSessionTokenSource();

  static const String _tokenEndpoint = 'https://open.spotify.com/api/token';

  @override
  Future<SessionToken?> refreshWebAccessToken(AuthSessionStore storage) async {
    if (!RustCore.ready) return null;
    final proxy = await RustBackendBridge.proxyForUrl(_tokenEndpoint);
    if (proxy == null) return null;
    RustBackendBridge.syncSession(storage);
    try {
      final r = await rust.rustSessionEnsureWebAccessToken(
        forceRefresh: true,
        proxy: proxy,
      );
      return (token: r.token, expiryMs: r.expiryMs.toInt());
    } catch (e) {
      final msg = e.toString();
      final status = _httpStatus(msg);
      if (status != null) throw WebTokenHttpException(status);
      if (msg.contains('auth:')) throw WebSignInRequiredException();
      if (msg.contains('decode:')) {
        throw StateError('Minting the web token failed: invalid response');
      }
      return null; // connect:/timeout:/request: transport errors -> Dart
    }
  }

  @override
  Future<SessionToken?> refreshClientToken(AuthSessionStore storage) async {
    if (!RustCore.ready) return null;
    final proxy = await RustBackendBridge.proxyForUrl(
      SpotifyAuthConstants.clientTokenEndpoint,
    );
    if (proxy == null) return null;
    RustBackendBridge.syncSession(storage);
    try {
      final r = await rust.rustSessionEnsureClientToken(
        forceRefresh: true,
        proxy: proxy,
      );
      return (token: r.token, expiryMs: r.expiryMs.toInt());
    } catch (e) {
      final msg = e.toString();
      final status = _httpStatus(msg);
      if (status != null) throw StateError('client-token HTTP $status');
      if (msg.contains('auth:') || msg.contains('decode:')) {
        throw StateError('Requesting the client token failed: $msg');
      }
      return null;
    }
  }

  static int? _httpStatus(String msg) {
    final m = RegExp(r'http:(\d+):').firstMatch(msg);
    return m == null ? null : int.parse(m.group(1)!);
  }
}
