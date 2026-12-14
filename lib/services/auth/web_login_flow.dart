import 'dart:async';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'web_token_exception.dart';

/// Unified sign-in flow: **Web sign-in -> fetch the required credentials
/// automatically**.
///
/// Both stages are fully automatic; the user only notices the first one
/// (signing in inside the WebView):
/// 1. `webSignIn`: polls the WebView cookies until it reads `sp_dc` (the Web
///    session credential; httpOnly, so only the Cookie API can read it).
///    Set-Cookie headers in the sign-in redirect chain arrive in order, so
///    keep waiting if it is not there yet.
/// 2. `preparing`: saves sp_dc and mints a Web token
///    (`sp_dc + TOTP → open.spotify.com/api/token`), which also verifies that
///    sp_dc is valid, then establishes the global signed-in state.
///
/// Decoupled from the UI: reading cookies, saving credentials and
/// establishing the signed-in state are all injected by the caller; the UI
/// only renders according to [stage].
class WebLoginFlow extends ChangeNotifier {
  WebLoginFlow({
    required this.readSpDc,
    required this.saveSpDc,
    required this.prepareWebToken,
    this.onFinished,
  });

  /// Reads `sp_dc` from the WebView cookie store; returns null if absent.
  /// Note: this must use the CookieManager of **the same WebViewEnvironment**
  /// as the WebView, otherwise the default and custom environments conflict
  /// (ERROR_INVALID_STATE) and reading cookies always throws.
  final Future<String?> Function() readSpDc;

  /// Saves sp_dc (persisted through the plugin).
  final Future<void> Function(String spDc) saveSpDc;

  /// Mints a Web token and establishes the signed-in state (which also
  /// verifies sp_dc); a 401 aborts sign-in, other failures show a notice and
  /// continue.
  final Future<void> Function() prepareWebToken;

  /// Callback once everything is done (the UI closes the page).
  final void Function(WebLoginFlow flow)? onFinished;

  WebLoginStage _stage = WebLoginStage.webSignIn;
  String? _error;
  String? _notice;
  WebLoginIssue? _errorIssue;
  WebLoginIssue? _noticeIssue;
  bool _busy = false;
  bool _finished = false;
  int _revision = 0;

  WebLoginStage get stage => _stage;

  /// Error to display (set in [WebLoginStage.failed]).
  String? get error => _error;

  /// Structured reason matching [error]; the UI shows localized text based
  /// on it.
  WebLoginIssue? get errorIssue => _errorIssue;

  /// Non-fatal notice (e.g. minting the Web token failed, but sp_dc is saved
  /// and sign-in can continue).
  String? get notice => _notice;

  /// Structured reason matching [notice].
  WebLoginIssue? get noticeIssue => _noticeIssue;

  /// The captured sp_dc.
  String? spDc;

  bool get webSignedIn => spDc != null && spDc!.isNotEmpty;
  bool get isDone => _stage == WebLoginStage.done;

  // ---------------------------------------------------------------------------

  bool _disposed = false;

  @override
  void notifyListeners() {
    if (_disposed) return;
    super.notifyListeners();
  }

  @override
  void dispose() {
    ++_revision;
    _disposed = true;
    _finished = true;
    super.dispose();
  }

  /// Advances the flow on a timer / event. Safe to re-enter.
  Future<void> poll() async {
    if (_busy || _finished) return;
    switch (_stage) {
      case WebLoginStage.webSignIn:
        await _captureWebSession();
      case WebLoginStage.preparing:
      case WebLoginStage.done:
      case WebLoginStage.failed:
        break;
    }
  }

  /// Stage one: poll for sp_dc. Once read, save it and move on to fetching
  /// credentials.
  Future<void> _captureWebSession() async {
    final revision = _revision;
    _busy = true;
    try {
      final value = await readSpDc();
      if (_finished ||
          revision != _revision ||
          _stage != WebLoginStage.webSignIn) {
        return;
      }
      if (value == null || value.isEmpty) return; // Not signed in; retry later
      spDc = value;
      notifyListeners();
      await saveSpDc(value);
      if (_finished ||
          revision != _revision ||
          _stage != WebLoginStage.webSignIn) {
        return;
      }
      await _prepare();
    } catch (e) {
      if (_finished ||
          revision != _revision ||
          _stage == WebLoginStage.failed) {
        return;
      }
      _fail(
        '保存 Web 会话失败：$e',
        WebLoginIssue(WebLoginIssueKind.saveSessionFailed, '$e'),
      );
    } finally {
      _busy = false;
    }
  }

  /// Stage two: mint a Web token (sp_dc + TOTP -> /api/token). A 401 discards
  /// the session; other failures are downgraded to a notice, and the token
  /// can be fetched again later.
  Future<void> _prepare() async {
    final revision = _revision;
    _stage = WebLoginStage.preparing;
    notifyListeners();
    try {
      await prepareWebToken();
      if (_finished || revision != _revision) return;
      _notice = null;
      _noticeIssue = null;
    } catch (e) {
      if (_finished || revision != _revision) return;
      if (e is WebTokenHttpException && e.statusCode == 401) {
        invalidateSession();
        return;
      }
      _notice = webTokenMintNotice(e);
      _noticeIssue = webTokenMintIssue(e);
    }
    if (_finished ||
        revision != _revision ||
        _stage != WebLoginStage.preparing) {
      return;
    }
    _complete();
  }

  /// Retry after failure: mint the token again if the Web session is already
  /// in hand, otherwise go back to waiting for Web sign-in.
  Future<void> retry() async {
    if (_busy || _finished) return;
    _busy = true;
    try {
      _error = null;
      _errorIssue = null;
      if (webSignedIn) {
        await _prepare();
      } else {
        _stage = WebLoginStage.webSignIn;
        notifyListeners();
      }
    } finally {
      _busy = false;
    }
  }

  /// Cleanup when the page closes: async results arriving afterwards are all
  /// discarded.
  Future<void> cancel() async {
    ++_revision;
    _finished = true;
  }

  void _complete() {
    if (_finished) return;
    _finished = true;
    _stage = WebLoginStage.done;
    notifyListeners();
    onFinished?.call(this);
  }

  void _fail(String message, WebLoginIssue issue) {
    if (_finished) return;
    // Do not set _finished: the failed state can retry; poll / authorization
    // callbacks only advance in their own stage.
    _stage = WebLoginStage.failed;
    _error = message;
    _errorIssue = issue;
    notifyListeners();
  }

  /// A rejected account session must return to Web login, never continue with
  /// the captured cookie.
  void invalidateSession() {
    ++_revision;
    spDc = null;
    _notice = null;
    _noticeIssue = null;
    _fail(
      'Spotify 拒绝了这次登录（HTTP 401），请重试；反复出现时多半是代理或 VPN 出口被拦截',
      const WebLoginIssue(WebLoginIssueKind.sessionRejected),
    );
  }
}

/// Non-fatal notice for a minting failure: when the TLS certificate is
/// intercepted, give an actionable explanation; otherwise show it as is.
/// Certificate details (issuer, etc.) are written to the diagnostic log by
/// the ProxyHttpOverrides logging hook.
WebLoginIssue webTokenMintIssue(Object error) => WebLoginIssue(
  error is HandshakeException
      ? WebLoginIssueKind.tlsIntercepted
      : WebLoginIssueKind.tokenPending,
  '$error',
);

/// Categories of problems the UI should report during sign-in (no text; the
/// UI shows localized text per category).
enum WebLoginIssueKind {
  saveSessionFailed,
  sessionRejected,
  tlsIntercepted,
  tokenPending,
}

class WebLoginIssue {
  const WebLoginIssue(this.kind, [this.detail = '']);

  final WebLoginIssueKind kind;

  /// Description of the underlying exception (not translated).
  final String detail;
}

String webTokenMintNotice(Object error) {
  if (error is HandshakeException) {
    return 'TLS 证书验证失败，无法连接 Spotify（$error）。'
        '若有代理 / 安全软件在拦截 HTTPS，请为其配置公共证书或先关闭。';
  }
  return 'Web token 暂未取到（$error），稍后会自动重试';
}

/// Stage of the unified sign-in flow.
enum WebLoginStage {
  /// Waiting for the Web sign-in inside the WebView to finish (polling
  /// sp_dc).
  webSignIn,

  /// sp_dc obtained: save it + mint a Web token.
  preparing,

  /// All done.
  done,

  /// An error occurred ([WebLoginFlow.error] is set); [WebLoginFlow.retry] is
  /// possible.
  failed,
}

/// Auto-confirmation is limited to Spotify's HTTPS account pages.
bool isSpotifyAccountsPageUrl(String? url) {
  final uri = Uri.tryParse(url ?? '');
  return uri != null &&
      uri.scheme == 'https' &&
      uri.host == 'accounts.spotify.com' &&
      uri.port == 443 &&
      uri.userInfo.isEmpty;
}

/// "Agree" is matched only on the authorization page; an explicit "Continue
/// to app" after sign-in may be matched on the accounts site's intermediate
/// pages.
bool isConsentPageUrl(String? url) {
  final uri = Uri.tryParse(url ?? '');
  if (uri == null || !isSpotifyAccountsPageUrl(url)) return false;
  return uri.pathSegments.any((s) => s == 'authorize' || s == 'consent');
}

/// Multilingual authorization confirmation: matches the full text and checks
/// that it is visible / clickable; each node is clicked only once. React's
/// async rendering is handled by a time-limited MutationObserver, and the
/// address is re-validated before every click.
const String kConsentAutoApproveScript = r'''
(() => {
  const trusted = () => location.protocol === 'https:' && location.hostname === 'accounts.spotify.com' &&
    (!location.port || location.port === '443') && !location.username && !location.password;
  if (!trusted()) return '';
  const consentPage = () => location.pathname.split('/').some(p => p === 'authorize' || p === 'consent');
  const agree = ['agree', 'agree and continue', 'agree & continue', 'agree to continue', 'allow access',
    '同意', '同意并继续', '同意並繼續', '允许访问', '允許存取', '授权', '授權',
    'zustimmen', 'j’accepte', "j'accepte", 'accepter', 'aceptar', 'acepto', 'concordo', 'aceitar',
    'accetto', 'accetta', 'akkoord', 'godkänn', 'godta', 'accepterer', 'hyväksyn',
    'zgadzam się', 'souhlasím', 'elfogadom', 'kabul et', 'согласен', '同意する', '동의', 'setuju'];
  const proceed = ['continue to app', 'continue to the app', 'continue using the app',
    '继续使用应用', '继续使用此应用', '继续前往应用', '繼續使用應用程式', '繼續使用應用', '繼續前往應用程式',
    'weiter zur app', 'zur app', 'continuer vers l’application', "continuer vers l'application",
    'continuer sur l’application', "continuer sur l'application", 'accéder à l’application', "accéder à l'application",
    'continuar a la aplicación', 'continuar en la aplicación', 'ir a la aplicación',
    'continuar para o aplicativo', 'continuar para a aplicação', 'continuar no aplicativo',
    'continua nell’app', "continua nell'app", 'vai all’app', "vai all'app", 'doorgaan naar app',
    'doorgaan naar de app', 'fortsätt till appen', 'fortsett til appen', 'fortsæt til appen',
    'jatka sovellukseen', 'przejdź do aplikacji', 'pokračovat do aplikace', 'tovább az alkalmazáshoz',
    'uygulamaya devam et', 'перейти в приложение', 'продовжити в застосунку',
    'アプリに進む', 'アプリの使用を続行', '앱으로 계속', '앱으로 이동', 'lanjutkan ke aplikasi',
    'teruskan ke aplikasi', 'tiếp tục đến ứng dụng', 'ดำเนินการต่อไปยังแอป', 'المتابعة إلى التطبيق'];
  const norm = (s) => (s || '').normalize('NFKC').replace(/\s+/g, ' ').trim().toLowerCase();
  const state = window.__flutifyConsentState ||= { clicked: new WeakSet(), observer: null };
  const click = () => {
    if (!trusted()) return '';
    const nodes = document.querySelectorAll('button, [role="button"], input[type="submit"], a[href]');
    for (const n of nodes) {
      if (state.clicked.has(n) || n.disabled || n.getAttribute('aria-disabled') === 'true' ||
          n.closest('[hidden], [inert], [aria-hidden="true"]') || !n.getClientRects().length) continue;
      const style = getComputedStyle(n);
      if (style.visibility !== 'visible' || style.display === 'none' || style.opacity === '0') continue;
      const t = norm(n.innerText || n.value || n.getAttribute('aria-label'));
      if (!t) continue;
      if (proceed.includes(t) || (consentPage() && agree.includes(t))) {
        state.clicked.add(n);
        n.click();
        return t;
      }
    }
    return '';
  };
  const stop = () => {
    state.observer?.disconnect();
    state.observer = null;
    clearTimeout(state.timer);
  };
  const hit = click();
  if (hit) { stop(); return hit; }
  if (state.observer) return '';
  state.observer = new MutationObserver(() => {
    if (!trusted() || click()) stop();
  });
  state.observer.observe(document.documentElement, { childList: true, subtree: true,
    characterData: true, attributes: true, attributeFilter: ['disabled', 'aria-disabled', 'hidden', 'style', 'class'] });
  state.timer = setTimeout(stop, 12000);
  return '';
})()
''';
