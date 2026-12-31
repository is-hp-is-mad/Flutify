import 'dart:async';
import 'dart:collection';
import 'dart:io' show Platform;

import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter/material.dart';
import 'package:flutter_inappwebview/flutter_inappwebview.dart';
import 'package:material_3_expressive/material_3_expressive.dart'
    show M3EButtonStyle;
import 'package:provider/provider.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../../core/platform/flutify_platform.dart';
import '../../../core/render/ui_scale.dart';
import '../../../l10n/l10n.dart';
import '../../../providers/auth_provider.dart';
import '../../../services/auth/auth_constants.dart';
import '../../../services/auth/login_region_check.dart';
import '../../../services/auth/web_login_flow.dart';
import '../../../services/auth/web_token_exception.dart';
import '../../../services/auth/web_token_service.dart';
import '../../../services/auth/webview_error_logger.dart';
import '../../../services/eme/eme_player.dart';
import '../../shell/desktop/desktop_window.dart';
import '../../shell/desktop/window_frame.dart';
import '../../widgets/app_button.dart';
import '../../widgets/flutify_progress.dart';
import '../../widgets/toast/app_toast.dart';
import 'desktop_oauth_screen.dart';
import 'ios_account_links.dart';
import 'linux_web_login_screen.dart';
import 'manual_login_screen.dart';

export '../../../services/auth/web_login_flow.dart' show WebLoginStage;

/// Unified sign-in page: one web sign-in in an embedded WebView2, with
/// everything else wrapped up automatically.
///
/// 1. The user signs in to open.spotify.com in the WebView (the only visible
///    step);
/// 2. Once signed in, `sp_dc` (the web session credential, httpOnly) is
///    captured automatically and a web token is minted: **everything needed
///    is fetched automatically**;
/// 3. When requested, Desktop OAuth reuses the Web session after this
///    route closes, including Linux and manual sign-in.
///
/// Performance note: this is a **one-off sign-in page the user opens
/// deliberately**, not a background-resident render of open.spotify.com; the
/// WebView is destroyed once sign-in completes.
/// Only fetch response bodies with status >=400 on accounts.spotify.com are
/// captured (Android WebView's onReceivedHttpError cannot get the body);
/// they are redacted and written to the log via console.error to help
/// pinpoint the cause of 400s.
const String _kAccountsFetchErrorLogScript = r'''
(() => {
  if (window.__flutifyFetchErrHooked) return;
  window.__flutifyFetchErrHooked = true;
  if (location.hostname !== 'accounts.spotify.com' || typeof window.fetch !== 'function') return;
  const origFetch = window.fetch.bind(window);
  window.fetch = async function(input, init) {
    const res = await origFetch(input, init);
    try {
      if (res && res.status >= 400) {
        const rawUrl = typeof input === 'string' ? input : (input && input.url) || '';
        const u = new URL(rawUrl, location.href);
        if (u.hostname === 'accounts.spotify.com') {
          const method = ((init && init.method) || (input && input.method) || 'GET').toUpperCase();
          res.clone().text().then((txt) => {
            const clean = String(txt || '').replace(/\s+/g, ' ').slice(0, 300);
            console.error('[fetch-err] ' + method + ' ' + u.pathname + ' status=' + res.status + ' body=' + clean);
          }).catch(() => {});
        }
      }
    } catch (_) {}
    return res;
  };
})();
''';

class WebLoginScreen extends StatefulWidget {
  const WebLoginScreen({super.key, this.regionProbe});

  /// Network region check before sign-in; by default reads the Cloudflare
  /// trace inside the WebView (see [LoginRegionCheck]); tests can inject one.
  final LoginRegionProbe? regionProbe;

  /// Opens the unified sign-in page. Returns the sign-in result (null when
  /// the user cancels / skips).
  static Future<WebLoginResult?> open(BuildContext context) async {
    final result = await _openWeb(context);
    if (result?.webSignedIn == true && context.mounted) {
      await DesktopOAuthScreen.authorizeIfNeeded(context);
    }
    return result;
  }

  static Future<WebLoginResult?> _openWeb(BuildContext context) {
    // Linux has no embedded WebView: grab sp_dc with the system Chrome (see
    // LinuxWebLoginScreen).
    if (FlutifyPlatform.isLinuxDesktop) {
      return LinuxWebLoginScreen.open(context);
    }
    // Platforms without flutter_inappwebview fall back to the manual sp_dc
    // login screen instead of crashing on InAppWebView.
    if (!FlutifyPlatform.supportsInAppWebView) {
      return ManualLoginScreen.open(context);
    }
    return Navigator.of(context, rootNavigator: true).push<WebLoginResult?>(
      MaterialPageRoute(
        fullscreenDialog: true,
        builder: (_) => const WebLoginScreen(),
      ),
    );
  }

  @override
  State<WebLoginScreen> createState() => _WebLoginScreenState();
}

/// Sign-in result: a non-empty [spDc] means the web session is ready (global
/// sign-in has completed as well).
class WebLoginResult {
  final String? spDc;
  const WebLoginResult({this.spDc});

  bool get webSignedIn => spDc != null && spDc!.isNotEmpty;
}

class _WebLoginScreenState extends State<WebLoginScreen> {
  InAppWebViewController? _controller;
  late final WebLoginFlow _flow;
  late final WebTokenService _tokens;
  bool _sessionRejected = false;
  bool _webViewReady = false;
  bool _preparingLogin = false;
  String? _preparationError;
  int _pageRevision = 0;

  /// Network region check before sign-in: the latest result, whether a check
  /// is running, and whether the user chose to force-skip.
  LoginRegion? _region;
  bool _regionChecking = false;
  bool _regionSkipped = false;
  Timer? _regionWatchTimer;

  /// Interval for rechecking the egress region during sign-in: if it
  /// switches to a mainland China egress midway, the WebView is destroyed
  /// immediately and a notice is shown.
  static const Duration _regionWatchInterval = Duration(seconds: 45);

  bool get _regionBlocked =>
      !_regionSkipped && (_region?.isMainlandChina ?? false);

  LoginRegionProbe get _probeRegion =>
      widget.regionProbe ??
      () => LoginRegionCheck.detect(environment: EmePlayer.cachedEnvironment);

  Timer? _pollTimer;
  Timer? _consentTimer;

  /// The page has ended (been popped); all later callbacks are ignored.
  bool _done = false;

  /// How many times Spotify refused to mint a token (401) on this page.
  int _rejectedMints = 0;

  /// The most recent page URL (the basis for auto-clicking the consent page).
  String? _currentUrl;

  // Leave WKWebView's UA untouched, including on iPad, where WebKit
  // chooses between mobile and desktop presentation.
  final IosAccountLinks? _iosLinks = !kIsWeb && Platform.isIOS
      ? IosAccountLinks()
      : null;
  late String _webViewUserAgent = FlutifyPlatform.usesWKWebView
      ? ''
      : SpotifyAuthConstants.webUserAgent;

  /// How long the sign-in page gets to show something before it counts as
  /// blank, and how often a blank page is looked at again.
  static const Duration _blankAfter = Duration(seconds: 15);
  static const Duration _blankRecheck = Duration(seconds: 5);

  /// Text or a visible element; sign-in pages also carry invisible frames.
  static const String _hasContentScript =
      "!!document.body && (document.body.innerText.trim() !== '' || "
      "Array.from(document.querySelectorAll('input,button,iframe,img,svg'))"
      '.some(e => { const r = e.getBoundingClientRect(); '
      'return r.width > 20 && r.height > 20; }))';

  /// The page stayed blank or failed to load: a notice offers to load it
  /// again. Without it the user only sees white, with no way to tell why or
  /// to go on (issue #202).
  bool _pageBlank = false;
  Timer? _blankTimer;

  /// Counts the WebViews created: a new number replaces the current one.
  int _webViewCount = 0;
  bool _recoveredFromCrash = false;

  /// Sign-in popups get their own window on Android and HarmonyOS (see
  /// [_openPopup]); other platforms keep their current behavior.
  bool get _popupWindows =>
      !kIsWeb && (Platform.isAndroid || FlutifyPlatform.isOhos);

  /// Chrome major version of the Android System WebView when it is older
  /// than [SpotifyAuthConstants.minLoginWebViewMajor]; null otherwise.
  int? _outdatedWebViewMajor;

  @override
  void initState() {
    super.initState();
    final tokens = context.read<WebTokenService>();
    _tokens = tokens;
    final auth = context.read<AuthProvider?>();
    _flow = WebLoginFlow(
      // Key point: CookieManager must use the same WebViewEnvironment as the
      // WebView. Using the default environment conflicts with EME's custom
      // environment (same user data directory, different browser
      // arguments): creation fails with ERROR_INVALID_STATE and reading
      // cookies always throws, which was the root cause of sign-in getting
      // stuck on open.spotify.com.
      readSpDc: _readSpDc,
      saveSpDc: tokens.setSpDc,
      prepareWebToken: () async {
        try {
          await tokens
              .mintForLogin(fetchInPage: _fetchInPage)
              .timeout(const Duration(seconds: 30));
        } on WebTokenHttpException catch (e) {
          // Keep the cookie after the first refusal so "Retry" does not
          // require signing in again; only two refusals in a row count as an
          // invalid session, clearing the cookie so the user can switch
          // accounts or sign in again
          if (e.statusCode == 401 && ++_rejectedMints >= 2) {
            unawaited(tokens.rejectSession());
          }
          rethrow;
        }
        await auth?.completeWebSignIn();
      },
      onFinished: (_) => _finish(WebLoginResult(spDc: _flow.spDc)),
    );
    _flow.addListener(_onFlowChanged);
    tokens.sessionInvalidated.addListener(_onSessionInvalidated);
    tokens.addCookieCleanupHook(_stopRejectedWebView);
    // Fallback: advance the flow every 2 seconds (polling for sp_dc; the
    // redirect path is not fixed, so navigation events alone are not
    // enough)
    _pollTimer = Timer.periodic(
      const Duration(seconds: 2),
      (_) => _flow.poll(),
    );
    // Consent page auto-click: the React page's buttons render after
    // onLoadStop, so try several times on a short cycle
    if (!FlutifyPlatform.usesWKWebView) {
      _consentTimer = Timer.periodic(
        const Duration(milliseconds: 900),
        (_) => _tryAutoApprove(),
      );
    }
    _regionWatchTimer = Timer.periodic(
      _regionWatchInterval,
      (_) => _watchRegion(),
    );
    // Only allow creating the WebView after clearing the cookies of the last
    // invalid session and confirming the egress region.
    unawaited(_prepareLoginPage());
  }

  @override
  void dispose() {
    _pollTimer?.cancel();
    _consentTimer?.cancel();
    _regionWatchTimer?.cancel();
    _blankTimer?.cancel();
    _flow.removeListener(_onFlowChanged);
    _tokens.sessionInvalidated.removeListener(_onSessionInvalidated);
    _tokens.removeCookieCleanupHook(_stopRejectedWebView);
    // Async results that arrive after the page closes are always dropped
    unawaited(_flow.cancel());
    _flow.dispose();
    super.dispose();
  }

  void _finish(WebLoginResult? result) {
    if (_done || !mounted) return;
    _done = true;
    final navigator = Navigator.of(context, rootNavigator: true);
    // A sign-in popup may still sit on top (e.g. the cookie landed while it
    // was open): drop it so the pop below closes this page.
    final popup = _popupRoute;
    _popupRoute = null;
    if (popup != null && popup.isActive) navigator.removeRoute(popup);
    navigator.pop(result);
  }

  /// Manual sign-in with a pasted sp_dc; closes this page once it succeeds.
  Future<void> _openManualLogin() async {
    final result = await ManualLoginScreen.open(context);
    if (result != null && result.webSignedIn) _finish(result);
  }

  /// The route showing a sign-in popup ([_openPopup]), while one is open.
  Route<void>? _popupRoute;

  /// Opens a window that the sign-in page asked for (Apple / Google sign-in
  /// may use a popup that reports back through `window.opener`). Android
  /// only: without this the popup replaces the sign-in page itself and the
  /// sign-in never returns (issue #133).
  Future<bool> _openPopup(CreateWindowAction action) async {
    if (!mounted || _done || (_popupRoute?.isActive ?? false)) return false;
    final route = MaterialPageRoute<void>(
      fullscreenDialog: true,
      builder: (_) =>
          _LoginPopupPage(action: action, userAgent: _webViewUserAgent),
    );
    _popupRoute = route;
    unawaited(
      Navigator.of(context, rootNavigator: true).push(route).whenComplete(() {
        if (identical(_popupRoute, route)) _popupRoute = null;
      }),
    );
    return true;
  }

  // ---------------------------------------------------------------------------
  // Advancing the flow
  // ---------------------------------------------------------------------------

  void _onFlowChanged() {
    if (!mounted || _done) return;
    setState(() {});
  }

  void _onSessionInvalidated() {
    if (!mounted || _done) return;
    ++_pageRevision;
    _sessionRejected = true;
    _webViewReady = false;
    _currentUrl = null;
    _flow.invalidateSession();
  }

  Future<void> _stopRejectedWebView() async {
    if (!mounted || _done) return;
    try {
      await _controller?.stopLoading();
    } catch (_) {}
    // Let Flutter dispose the old login page before clearing cookies, so its
    // pending navigation cannot immediately refill the cookie store.
    await WidgetsBinding.instance.endOfFrame.timeout(
      const Duration(seconds: 5),
    );
    _controller = null;
  }

  Future<void> _retry() => _prepareLoginPage(retry: true);

  /// Keep password setup separate from the embedded login session.
  Future<void> _openPasswordReset() async {
    try {
      final opened = await launchUrl(
        Uri.parse(SpotifyAuthConstants.passwordResetUrl),
        mode: LaunchMode.externalApplication,
      );
      if (opened) return;
    } catch (_) {
      // The system may have no browser available.
    }
    if (!mounted || _done) return;
    AppToast.show(
      context,
      context.l10n.webLoginBrowserFailed,
      tone: ToastTone.error,
    );
  }

  Future<void> _prepareLoginPage({bool retry = false}) async {
    if (_preparingLogin) return;
    final revision = _pageRevision;
    _preparingLogin = true;
    try {
      await _tokens.prepareForLogin();
      if (!mounted || _done || revision != _pageRevision) return;
      await EmePlayer.ensureEnvironment();
      if (!mounted || _done || revision != _pageRevision) return;
      if (!kIsWeb && Platform.isAndroid) {
        await _resolveAndroidUserAgent();
        if (!mounted || _done || revision != _pageRevision) return;
      }
      if (FlutifyPlatform.isOhos) {
        await _resolveOhosUserAgent();
        if (!mounted || _done || revision != _pageRevision) return;
      }
      // Confirm the egress region before loading the sign-in page; with a
      // mainland China egress, do not create the WebView and wait for the
      // user to choose
      if (!_regionSkipped && !await _checkRegion(revision)) return;
      setState(() {
        _sessionRejected = false;
        _webViewReady = true;
        _preparationError = null;
      });
      if (retry) await _flow.retry();
      if (!mounted || _done || revision != _pageRevision) return;
      await _flow.poll();
    } catch (e, st) {
      debugPrint('[WebLogin] 准备登录页失败: $e\n$st');
      if (mounted && !_done && revision == _pageRevision) {
        setState(() {
          _webViewReady = false;
          _preparationError = context.l10n.webLoginPreparationFailed;
        });
      }
    } finally {
      _preparingLogin = false;
    }
  }

  /// Checks the egress region (by running a script in the WebView). Returns
  /// true if loading the sign-in page can proceed; false if it was blocked
  /// (mainland China egress, notice shown) or the page state has changed.
  Future<bool> _checkRegion(int revision) async {
    if (mounted && !_done) setState(() => _regionChecking = true);
    LoginRegion region;
    try {
      region = await _probeRegion();
    } catch (e) {
      debugPrint('[WebLogin] 地区检测异常: $e');
      region = const LoginRegion.unknown();
    }
    if (!mounted || _done) return false;
    if (revision != _pageRevision) {
      setState(() => _regionChecking = false);
      return false;
    }
    setState(() {
      _regionChecking = false;
      _region = region;
      if (region.isMainlandChina) {
        _webViewReady = false;
        _controller = null;
      }
    });
    return !region.isMainlandChina;
  }

  /// Silent recheck during sign-in: on detecting a switch to a mainland China
  /// egress, immediately destroys the sign-in WebView (removing it from the
  /// tree destroys it) and shows a notice.
  Future<void> _watchRegion() async {
    if (_done ||
        _regionSkipped ||
        _regionChecking ||
        _preparingLogin ||
        !_webViewReady ||
        _flow.stage != WebLoginStage.webSignIn) {
      return;
    }
    final revision = _pageRevision;
    LoginRegion region;
    try {
      region = await _probeRegion();
    } catch (e) {
      debugPrint('[WebLogin] 地区复查异常: $e');
      return;
    }
    if (!mounted ||
        _done ||
        _regionSkipped ||
        revision != _pageRevision ||
        !region.isMainlandChina) {
      return;
    }
    setState(() {
      _region = region;
      _webViewReady = false;
      _controller = null;
    });
  }

  void _enterWebView() {
    setState(() {
      _sessionRejected = false;
      _webViewReady = true;
      _preparationError = null;
    });
  }

  /// "Check again": reruns only the region check, then creates the sign-in
  /// WebView if it passes.
  Future<void> _recheckRegion() async {
    if (_regionChecking || _preparingLogin || _done) return;
    if (!await _checkRegion(_pageRevision)) return;
    if (!mounted || _done) return;
    _enterWebView();
    await _flow.poll();
  }

  /// "Force skip": no more checks for this session; creates the sign-in
  /// WebView directly.
  ///
  /// Like "Skip the check this time", it only applies in memory: the next
  /// launch checks again.
  void _skipRegionCheck() {
    if (!mounted || _done) return;
    LoginRegionCheck.skipForThisRun();
    _regionSkipped = true;
    _enterWebView();
    unawaited(_flow.poll());
  }

  /// "Skip the check this time": during the check, lets the user go in
  /// without waiting for the result; later rechecks are skipped as well.
  Future<void> _skipRegionForThisRun() async {
    if (!mounted || _done) return;
    LoginRegionCheck.skipForThisRun();
    _regionSkipped = true;
    _regionChecking = false;
    if (!_webViewReady && !_preparingLogin) unawaited(_prepareLoginPage());
    if (mounted && !_done) setState(() {});
  }

  /// Reads sp_dc: tries each source in turn (the cookie's domain binding may
  /// land on accounts or open).
  Future<String?> _readSpDc() async {
    if (!_webViewReady || _sessionRejected || !mounted || _done) return null;
    final manager = CookieManager.instance(
      webViewEnvironment: EmePlayer.cachedEnvironment,
    );
    for (final url in const [
      'https://open.spotify.com',
      'https://accounts.spotify.com',
    ]) {
      try {
        final cookie = await manager.getCookie(url: WebUri(url), name: 'sp_dc');
        final value = cookie?.value?.toString() ?? '';
        if (value.isNotEmpty) return value;
      } catch (_) {
        // Environment not ready / sign-in not finished: try the next source
        // or the next polling cycle
      }
    }
    return null;
  }

  /// Requests a token inside the signed-in page (using the browser's network
  /// stack and cookies); only works same-origin on open.spotify.com.
  Future<({int status, String body})?> _fetchInPage(Uri uri) async {
    final controller = _controller;
    final page = Uri.tryParse(_currentUrl ?? '');
    if (controller == null || page?.host != uri.host) return null;
    try {
      final result = await controller.callAsyncJavaScript(
        functionBody:
            "const r = await fetch(url, {credentials: 'include'}); "
            'return {status: r.status, body: await r.text()};',
        arguments: {'url': uri.toString()},
      );
      final value = result?.value;
      if (value is! Map) return null;
      final status = value['status'];
      final body = value['body'];
      if (status is! num || body is! String) return null;
      return (status: status.toInt(), body: body);
    } catch (e) {
      debugPrint('[web-login] 页面内铸造失败：$e');
      return null;
    }
  }

  /// Consent page auto-click (the account authorization confirmation page
  /// that occasionally appears in the sign-in redirect chain).
  Future<void> _tryAutoApprove() async {
    final controller = _controller;
    if (controller == null || _done || _flow.stage != WebLoginStage.webSignIn) {
      return;
    }
    if (!isSpotifyAccountsPageUrl(_currentUrl)) return;
    try {
      await controller.evaluateJavascript(source: kConsentAutoApproveScript);
    } catch (_) {
      // The page is mid-redirect; try again next cycle
    }
  }

  void _onNav(String? url) {
    if (url == null || _done || _sessionRejected || !_webViewReady) return;
    _currentUrl = url;
    if (!_pageBlank) _watchPage(_blankAfter);
    if (!FlutifyPlatform.usesWKWebView) _tryAutoApprove();
  }

  void _watchPage(Duration after) {
    _blankTimer?.cancel();
    _blankTimer = Timer(after, () => unawaited(_checkPage()));
  }

  /// Asks the page whether it shows anything. A page that cannot even run a
  /// script counts as blank.
  Future<void> _checkPage() async {
    final controller = _controller;
    bool waiting() =>
        mounted &&
        !_done &&
        _webViewReady &&
        identical(controller, _controller) &&
        _flow.stage == WebLoginStage.webSignIn;
    if (controller == null || !waiting()) return;
    Object? shown;
    try {
      shown = await controller
          .evaluateJavascript(source: _hasContentScript)
          .timeout(const Duration(seconds: 5));
    } catch (e) {
      debugPrint('[WebLogin] 登录页不响应脚本: $e');
    }
    if (!waiting()) return;
    final blank = '$shown' != 'true' && '$shown' != '1';
    if (blank) _watchPage(_blankRecheck);
    _setPageBlank(blank, 'script=$shown');
  }

  void _setPageBlank(bool blank, String reason) {
    if (!mounted || _done || blank == _pageBlank) return;
    debugPrint(
      '[WebLogin] 登录页${blank ? '没有内容' : '显示出来了'}（$reason）：'
      '${WebViewErrorLogger.sanitizeUrl(_currentUrl)}',
    );
    setState(() => _pageBlank = blank);
  }

  void _onLoadError(WebResourceRequest request, WebResourceError error) {
    WebViewErrorLogger.logResourceError(
      scope: 'WebLogin',
      request: request,
      error: error,
    );
    // Redirects cancel the load before them
    if (request.isForMainFrame != true ||
        error.type == WebResourceErrorType.CANCELLED) {
      return;
    }
    _setPageBlank(true, 'error=${error.type}');
    _watchPage(_blankRecheck);
  }

  /// WebKit ended the page's process (it does under memory pressure), which
  /// leaves the view white for good. The first time, just load it again.
  void _onPageProcessGone() {
    debugPrint('[WebLogin] WebKit 结束了登录页的进程');
    if (_recoveredFromCrash) return _setPageBlank(true, 'process gone');
    _recoveredFromCrash = true;
    _reloadPage();
  }

  /// Starts over with a new WebView: the old one may be beyond reloading.
  void _reloadPage() {
    if (!mounted || _done) return;
    _blankTimer?.cancel();
    setState(() {
      _pageBlank = false;
      _controller = null;
      _currentUrl = null;
      ++_webViewCount;
    });
  }

  Future<void> _resolveAndroidUserAgent() async {
    String? raw;
    try {
      raw = await InAppWebViewController.getDefaultUserAgent();
    } catch (_) {
      raw = null;
    }
    _webViewUserAgent = SpotifyAuthConstants.cleanAndroidWebViewUserAgent(raw);
    final major = SpotifyAuthConstants.chromeMajorVersion(raw);
    _outdatedWebViewMajor =
        major != null && major < SpotifyAuthConstants.minLoginWebViewMajor
        ? major
        : null;
    // The user agent carries no account data; logging it lets a shared log
    // show which WebView build and UA the sign-in page actually used.
    debugPrint(
      '[WebLogin] WebView UA: default=${raw ?? '<unavailable>'} '
      'used=$_webViewUserAgent',
    );
  }

  Future<void> _resolveOhosUserAgent() async {
    String? raw;
    try {
      raw = await InAppWebViewController.getDefaultUserAgent();
    } catch (_) {
      raw = null;
    }
    _webViewUserAgent = SpotifyAuthConstants.ohosWebViewUserAgent(raw);
    debugPrint(
      '[WebLogin] ArkWeb UA: default=${raw ?? '<unavailable>'} '
      'used=$_webViewUserAgent',
    );
  }

  // ---------------------------------------------------------------------------
  // UI
  // ---------------------------------------------------------------------------

  @override
  Widget build(BuildContext context) {
    final iosLinks = _iosLinks;
    final useWebKit = FlutifyPlatform.usesWKWebView;
    final stage = _flow.stage;
    final showOverlay = !_regionBlocked && stage == WebLoginStage.preparing;

    final media = MediaQuery.of(context);
    final macInset = DesktopWindow.macNativeWindow
        ? UiScale.fromWindow(28)
        : 0.0;
    final captionInset = WindowFrame.floatingButtonsWidthOf(context);
    final scaffold = Scaffold(
      appBar: AppBar(
        title: Text(context.l10n.webLoginTitle),
        flexibleSpace: macInset > 0
            ? const WindowDragArea(child: SizedBox.expand())
            : null,
        leading: IconButton(
          icon: const Icon(Icons.close_rounded),
          tooltip: context.l10n.commonClose,
          onPressed: () => _finish(null),
        ),
        actions: [
          // On HarmonyOS the WebView is a separate plugin port: when it cannot
          // even be prepared, pasting sp_dc is the only way left to sign in
          if (stage == WebLoginStage.webSignIn ||
              stage == WebLoginStage.failed ||
              (FlutifyPlatform.isOhos && _preparationError != null))
            TextButton(
              onPressed: _openManualLogin,
              child: Text(context.l10n.manualLoginEntry),
            ),
          // Wide Windows / Linux windows: the window buttons float over the
          // top-right corner (see WindowFrame), so actions stay left of them
          if (captionInset > 0) SizedBox(width: captionInset),
        ],
      ),
      body: Column(
        children: [
          if (stage != WebLoginStage.done)
            const FlutifyLinearProgress(thickness: 4),
          if (stage == WebLoginStage.webSignIn)
            if (iosLinks != null)
              IosLoginActions(links: iosLinks)
            else
              _SocialAccountHint(
                onSetPassword: useWebKit ? _openPasswordReset : null,
              ),
          if (stage == WebLoginStage.webSignIn && _outdatedWebViewMajor != null)
            _NoticeBar(
              text: context.l10n.webLoginOldWebViewHint(
                '$_outdatedWebViewMajor',
              ),
              icon: Icons.system_update_rounded,
              actionLabel: context.l10n.webLoginSetPassword,
              onAction: _openPasswordReset,
            ),
          if (_flow.noticeIssue != null)
            _NoticeBar(
              text: _issueText(context.l10n, _flow.noticeIssue!),
              icon: Icons.info_outline_rounded,
            ),
          if (_pageBlank && _webViewReady && stage == WebLoginStage.webSignIn)
            _NoticeBar(
              text: context.l10n.webLoginPageBlank,
              icon: Icons.web_asset_off_rounded,
              actionLabel: context.l10n.commonRetry,
              onAction: _reloadPage,
            ),
          if (stage == WebLoginStage.failed || _preparationError != null)
            _NoticeBar(
              text:
                  _preparationError ??
                  (_flow.errorIssue == null
                      ? context.l10n.loginFailed
                      : _issueText(context.l10n, _flow.errorIssue!)),
              icon: Icons.error_outline_rounded,
              actionLabel: context.l10n.commonRetry,
              onAction: _retry,
            ),
          Expanded(
            child: Stack(
              children: [
                if (_webViewReady && !_sessionRejected)
                  InAppWebView(
                    key: ValueKey(_webViewCount),
                    // Reuse EME's custom environment: only one environment
                    // instance is allowed per user data directory; not
                    // passing it makes the plugin create another environment
                    // (ERROR_INVALID_STATE) and WebView creation fails
                    webViewEnvironment: EmePlayer.cachedEnvironment,
                    initialUrlRequest: URLRequest(
                      url: WebUri(
                        'https://accounts.spotify.com/login?continue=https%3A%2F%2Fopen.spotify.com%2F',
                      ),
                    ),
                    initialUserScripts: UnmodifiableListView<UserScript>([
                      // Leave the account page's fetch implementation intact on WebKit.
                      if (!useWebKit)
                        UserScript(
                          source: _kAccountsFetchErrorLogScript,
                          injectionTime:
                              UserScriptInjectionTime.AT_DOCUMENT_START,
                        ),
                    ]),
                    initialSettings: InAppWebViewSettings(
                      disableContextMenu: iosLinks == null,
                      supportZoom: iosLinks != null,
                      thirdPartyCookiesEnabled: true,
                      userAgent: _webViewUserAgent,
                      supportMultipleWindows: _popupWindows,
                      javaScriptCanOpenWindowsAutomatically: _popupWindows,
                    ),
                    shouldOverrideUrlLoading: iosLinks == null
                        ? null
                        : (_, action) => iosLinks.navigate(context, action),
                    onCreateWindow: _popupWindows
                        ? (_, action) => _openPopup(action)
                        : null,
                    onWebViewCreated: (controller) {
                      _controller = controller;
                      _watchPage(_blankAfter);
                    },
                    onReceivedError: (_, request, error) =>
                        _onLoadError(request, error),
                    onWebContentProcessDidTerminate: (_) =>
                        _onPageProcessGone(),
                    onReceivedHttpError: (_, request, errorResponse) =>
                        WebViewErrorLogger.logHttpError(
                          scope: 'WebLogin',
                          request: request,
                          errorResponse: errorResponse,
                        ),
                    onConsoleMessage: useWebKit
                        ? null
                        : (_, message) => WebViewErrorLogger.logConsoleError(
                            scope: 'WebLogin',
                            message: message,
                          ),
                    onUpdateVisitedHistory: (_, url, _) =>
                        _onNav(url?.toString()),
                    onLoadStop: (_, url) => _onNav(url?.toString()),
                  ),
                if (showOverlay)
                  _ProgressOverlay(
                    stage: stage,
                    checkingRegion: _regionChecking,
                    onSkipRegion: _skipRegionForThisRun,
                  ),
                if (_regionBlocked)
                  _RegionBlockedView(
                    code: _region?.code ?? '',
                    checking: _regionChecking,
                    onRecheck: _recheckRegion,
                    onSkip: _skipRegionCheck,
                  ),
              ],
            ),
          ),
        ],
      ),
    );
    if (macInset == 0) return scaffold;
    return MediaQuery(
      data: media.copyWith(
        padding: media.padding.copyWith(top: media.padding.top + macInset),
      ),
      child: scaffold,
    );
  }
}

/// A window opened by the sign-in page (Apple / Google sign-in popup),
/// shown on its own page; it closes when the page calls `window.close()`.
/// It shares the cookie store with the sign-in WebView, so the session it
/// creates is picked up by the normal sp_dc polling.
class _LoginPopupPage extends StatelessWidget {
  final CreateWindowAction action;
  final String userAgent;
  const _LoginPopupPage({required this.action, required this.userAgent});

  @override
  Widget build(BuildContext context) {
    void close() {
      final route = ModalRoute.of(context);
      if (route == null || !route.isActive) return;
      final navigator = Navigator.of(context, rootNavigator: true);
      if (route.isCurrent) {
        navigator.pop();
      } else {
        navigator.removeRoute(route);
      }
    }

    return Scaffold(
      appBar: AppBar(
        title: Text(context.l10n.webLoginPopupTitle),
        leading: IconButton(
          icon: const Icon(Icons.close_rounded),
          tooltip: context.l10n.commonClose,
          onPressed: close,
        ),
      ),
      body: InAppWebView(
        windowId: action.windowId,
        webViewEnvironment: EmePlayer.cachedEnvironment,
        initialSettings: InAppWebViewSettings(
          disableContextMenu: true,
          supportZoom: false,
          thirdPartyCookiesEnabled: true,
          userAgent: userAgent,
        ),
        onCloseWindow: (_) => close(),
        onReceivedError: (_, request, error) =>
            WebViewErrorLogger.logResourceError(
              scope: 'WebLoginPopup',
              request: request,
              error: error,
            ),
        onConsoleMessage: (_, message) => WebViewErrorLogger.logConsoleError(
          scope: 'WebLoginPopup',
          message: message,
        ),
      ),
    );
  }
}

/// Progress overlay covering the WebView during the background wrap-up: the
/// user only sees "Signed in, finishing up".
class _ProgressOverlay extends StatelessWidget {
  final WebLoginStage stage;

  /// Checking the egress region (before the sign-in page loads).
  final bool checkingRegion;

  /// Gave up waiting during the check: no more checks for this session; the
  /// sign-in page loads directly.
  final VoidCallback? onSkipRegion;
  const _ProgressOverlay({
    required this.stage,
    this.checkingRegion = false,
    this.onSkipRegion,
  });

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colorScheme = theme.colorScheme;
    final text = checkingRegion
        ? context.l10n.webLoginRegionChecking
        : switch (stage) {
            WebLoginStage.preparing => context.l10n.webLoginPreparing,
            _ => context.l10n.webLoginFinishing,
          };
    return Positioned.fill(
      child: ColoredBox(
        color: colorScheme.surface,
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            const FlutifyLoadingIndicator(),
            const SizedBox(height: 24),
            Text(
              text,
              style: theme.textTheme.titleMedium?.copyWith(
                fontWeight: FontWeight.w600,
              ),
            ),
            const SizedBox(height: 8),
            Text(
              checkingRegion
                  ? context.l10n.webLoginRegionCheckingHint
                  : context.l10n.webLoginBackgroundHint,
              textAlign: TextAlign.center,
              style: theme.textTheme.bodyMedium?.copyWith(
                color: colorScheme.onSurfaceVariant,
              ),
            ),
            if (checkingRegion && onSkipRegion != null) ...[
              const SizedBox(height: 20),
              AppButton.text(
                onPressed: onSkipRegion,
                child: Text(context.l10n.webLoginRegionSkipThisRun),
              ),
            ],
          ],
        ),
      ),
    );
  }
}

/// Notice covering the whole page after a mainland China egress is detected
/// (the sign-in WebView has already been destroyed by then).
class _RegionBlockedView extends StatelessWidget {
  final String code;
  final bool checking;
  final VoidCallback onRecheck;
  final VoidCallback onSkip;
  const _RegionBlockedView({
    required this.code,
    required this.checking,
    required this.onRecheck,
    required this.onSkip,
  });

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colorScheme = theme.colorScheme;
    final l10n = context.l10n;
    return Positioned.fill(
      child: ColoredBox(
        color: colorScheme.surface,
        child: Center(
          child: SingleChildScrollView(
            padding: const EdgeInsets.all(24),
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 420),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Icon(
                    Icons.public_off_rounded,
                    size: 56,
                    color: colorScheme.error,
                  ),
                  const SizedBox(height: 20),
                  Text(
                    l10n.webLoginRegionBlockedTitle,
                    textAlign: TextAlign.center,
                    style: theme.textTheme.titleLarge?.copyWith(
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                  const SizedBox(height: 8),
                  Text(
                    code,
                    style: theme.textTheme.labelLarge?.copyWith(
                      color: colorScheme.error,
                      fontWeight: FontWeight.w600,
                      letterSpacing: 1,
                    ),
                  ),
                  const SizedBox(height: 12),
                  Text(
                    l10n.webLoginRegionBlockedBody,
                    textAlign: TextAlign.center,
                    style: theme.textTheme.bodyMedium?.copyWith(
                      color: colorScheme.onSurfaceVariant,
                    ),
                  ),
                  const SizedBox(height: 24),
                  AppButton.icon(
                    style: M3EButtonStyle.filled,
                    onPressed: checking ? null : onRecheck,
                    icon: checking
                        ? const SizedBox(
                            width: 16,
                            height: 16,
                            child: FlutifySpinner(size: 16),
                          )
                        : const Icon(Icons.refresh_rounded),
                    label: Text(
                      checking
                          ? l10n.webLoginRegionChecking
                          : l10n.webLoginRegionRecheck,
                    ),
                  ),
                  const SizedBox(height: 8),
                  AppButton.text(
                    onPressed: checking ? null : onSkip,
                    child: Text(l10n.webLoginRegionForceSkip),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// Account notice: accounts registered with Google or Apple sign in on this
/// page with "email + password".
class _SocialAccountHint extends StatelessWidget {
  const _SocialAccountHint({this.onSetPassword});

  final VoidCallback? onSetPassword;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colorScheme = theme.colorScheme;
    return Container(
      width: double.infinity,
      color: colorScheme.secondaryContainer.withAlpha(120),
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
      child: Row(
        children: [
          Icon(
            Icons.info_outline_rounded,
            size: 18,
            color: colorScheme.onSecondaryContainer,
          ),
          const SizedBox(width: 10),
          Expanded(
            child: Text(
              context.l10n.webLoginSocialHint,
              style: theme.textTheme.bodySmall?.copyWith(
                color: colorScheme.onSurfaceVariant,
              ),
            ),
          ),
          if (onSetPassword != null)
            AppButton.text(
              onPressed: onSetPassword,
              child: Text(context.l10n.webLoginSetPassword),
            ),
        ],
      ),
    );
  }
}

/// Top info bar (non-fatal notice / error + action).
class _NoticeBar extends StatelessWidget {
  final String text;
  final IconData icon;
  final String? actionLabel;
  final VoidCallback? onAction;
  const _NoticeBar({
    required this.text,
    required this.icon,
    this.actionLabel,
    this.onAction,
  });

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colorScheme = theme.colorScheme;
    return Container(
      width: double.infinity,
      color: colorScheme.errorContainer.withAlpha(90),
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
      child: Row(
        children: [
          Icon(icon, size: 18, color: colorScheme.onErrorContainer),
          const SizedBox(width: 10),
          Expanded(
            child: Text(
              text,
              style: theme.textTheme.bodySmall?.copyWith(
                color: colorScheme.onSurfaceVariant,
              ),
            ),
          ),
          if (actionLabel != null)
            AppButton.text(onPressed: onAction, child: Text(actionLabel!)),
        ],
      ),
    );
  }
}

/// Localized messages for sign-in flow problems.
String _issueText(AppLocalizations l10n, WebLoginIssue issue) =>
    switch (issue.kind) {
      WebLoginIssueKind.saveSessionFailed => l10n.webLoginSaveSessionFailed(
        issue.detail,
      ),
      WebLoginIssueKind.sessionRejected => l10n.webLoginSessionRejected,
      WebLoginIssueKind.tlsIntercepted => l10n.webLoginTlsIntercepted(
        issue.detail,
      ),
      WebLoginIssueKind.tokenPending => l10n.webLoginTokenPending(issue.detail),
    };
