import 'dart:async';
import 'dart:collection';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_inappwebview/flutter_inappwebview.dart';

import '../../../core/platform/flutify_platform.dart';
import '../../../l10n/l10n.dart';
import '../../../services/auth/auth_constants.dart';
import '../../../services/auth/login_region_check.dart';
import '../../../services/auth/webview_error_logger.dart';
import '../../../services/eme/eme_player.dart';
import '../../widgets/app_button.dart';
import '../../widgets/flutify_progress.dart';
import 'ios_account_links.dart';

/// Result of the standalone WebView profile sign-in page: credentials and the
/// account's unique identifier (email / unique user ID) taken directly from
/// the `open.spotify.com` WebView session, without minting a token by hand.
class BackupLoginResult {
  final String spDc;
  final String accessToken;
  final String clientToken;
  final String userId;
  final String email;
  final String displayName;
  final String avatarUrl;
  final String profileDir;

  const BackupLoginResult({
    required this.spDc,
    this.accessToken = '',
    this.clientToken = '',
    this.userId = '',
    this.email = '',
    this.displayName = '',
    this.avatarUrl = '',
    this.profileDir = '',
  });
}

/// Standalone WebView profile sign-in page (used to add extra accounts for
/// playlist backup):
///
/// - Each backup account uses its own `userDataFolder` (Windows
///   `WebViewEnvironment`) or its own incognito storage, fully isolated from
///   the main account's `EmePlayer.cachedEnvironment` so accounts never mix;
/// - After signing in to `open.spotify.com`, intercepts / reads
///   `open.spotify.com`'s own `accessToken`, `clientToken`, `sp_dc`, and the
///   account's unique identifiers (`email` and unique `id`) directly from the
///   page session, **without minting a token by hand**.
class BackupAccountLoginScreen extends StatefulWidget {
  const BackupAccountLoginScreen({super.key, this.regionProbe});

  final LoginRegionProbe? regionProbe;

  static Future<BackupLoginResult?> open(BuildContext context) {
    if (!FlutifyPlatform.supportsInAppWebView) {
      return Future.value();
    }
    return Navigator.of(context, rootNavigator: true).push<BackupLoginResult?>(
      MaterialPageRoute(
        fullscreenDialog: true,
        builder: (_) => const BackupAccountLoginScreen(),
      ),
    );
  }

  @override
  State<BackupAccountLoginScreen> createState() =>
      _BackupAccountLoginScreenState();
}

class _BackupAccountLoginScreenState extends State<BackupAccountLoginScreen> {
  static const String _loginUrl =
      'https://accounts.spotify.com/zh-CN/login?continue=https%3A%2F%2Fopen.spotify.com%2F';

  /// Pre-script injected into `open.spotify.com`: captures the Bearer token /
  /// client-token carried by the page's own requests, or the `#session` JSON
  /// embedded in the page; never builds a TOTP to mint a token by hand.
  static const String _sessionHookScript = r'''
(function() {
  if (window.__flutifyBackupHooked) return;
  window.__flutifyBackupHooked = true;
  window.__flutifySession = { accessToken: '', clientToken: '', id: '', email: '', displayName: '', avatarUrl: '' };

  function recordAuth(val) {
    if (typeof val === 'string' && val.startsWith('Bearer ')) {
      var t = val.slice(7).trim();
      if (t.length > 20) window.__flutifySession.accessToken = t;
    }
  }
  function recordClientToken(val) {
    if (typeof val === 'string' && val.trim().length > 10) {
      window.__flutifySession.clientToken = val.trim();
    }
  }
  function inspectHeaders(h) {
    if (!h) return;
    try {
      if (typeof Headers !== 'undefined' && h instanceof Headers) {
        recordAuth(h.get('authorization') || h.get('Authorization'));
        recordClientToken(h.get('client-token'));
      } else if (Array.isArray(h)) {
        for (var i = 0; i < h.length; i++) {
          var k = String(h[i][0] || '').toLowerCase();
          if (k === 'authorization') recordAuth(h[i][1]);
          if (k === 'client-token') recordClientToken(h[i][1]);
        }
      } else if (typeof h === 'object') {
        for (var key in h) {
          var lk = key.toLowerCase();
          if (lk === 'authorization') recordAuth(h[key]);
          if (lk === 'client-token') recordClientToken(h[key]);
        }
      }
    } catch (_) {}
  }

  var origFetch = window.fetch;
  if (typeof origFetch === 'function') {
    window.fetch = function(input, init) {
      try {
        if (init && init.headers) inspectHeaders(init.headers);
        if (input && typeof input === 'object' && input.headers) inspectHeaders(input.headers);
      } catch (_) {}
      return origFetch.apply(this, arguments);
    };
  }

  var origSetHeader = XMLHttpRequest.prototype.setRequestHeader;
  XMLHttpRequest.prototype.setRequestHeader = function(name, value) {
    try {
      var lk = String(name || '').toLowerCase();
      if (lk === 'authorization') recordAuth(value);
      if (lk === 'client-token') recordClientToken(value);
    } catch (_) {}
    return origSetHeader.apply(this, arguments);
  };
})();
''';

  WebViewEnvironment? _environment;
  InAppWebViewController? _controller;
  late final String _profileDir;
  Timer? _pollTimer;
  bool _envReady = false;
  bool _regionChecking = false;
  bool _regionBlocked = false;
  bool _busy = false;
  bool _done = false;
  int _openSpotifyTicks = 0;
  final IosAccountLinks? _iosLinks = Platform.isIOS ? IosAccountLinks() : null;
  late String _webViewUserAgent = FlutifyPlatform.usesWKWebView
      ? ''
      : SpotifyAuthConstants.webUserAgent;

  @override
  void initState() {
    super.initState();
    _profileDir =
        '${Directory.systemTemp.path}${Platform.pathSeparator}flutify_backup_profile_${DateTime.now().millisecondsSinceEpoch}';
    _pollTimer = Timer.periodic(
      const Duration(seconds: 2),
      (_) => unawaited(_pollSession()),
    );
    unawaited(_initIsolatedEnvironment());
  }

  Future<void> _initIsolatedEnvironment() async {
    if (Platform.isWindows && _environment == null) {
      try {
        final dir = Directory(_profileDir);
        if (!dir.existsSync()) dir.createSync(recursive: true);
        _environment = await WebViewEnvironment.create(
          settings: WebViewEnvironmentSettings(userDataFolder: _profileDir),
        );
      } catch (_) {}
    }

    if (!LoginRegionCheck.skippedThisRun) {
      if (mounted && !_done) setState(() => _regionChecking = true);
      final probe =
          widget.regionProbe ??
          () => LoginRegionCheck.detect(environment: _environment);
      LoginRegion region;
      try {
        region = await probe();
      } catch (_) {
        region = const LoginRegion.unknown();
      }
      if (!mounted || _done) return;
      if (region.isMainlandChina) {
        setState(() {
          _regionChecking = false;
          _regionBlocked = true;
        });
        return;
      }
      setState(() => _regionChecking = false);
    }

    if (Platform.isAndroid) {
      String? raw;
      try {
        raw = await InAppWebViewController.getDefaultUserAgent();
      } catch (_) {
        raw = null;
      }
      _webViewUserAgent = SpotifyAuthConstants.cleanAndroidWebViewUserAgent(
        raw,
      );
      if (!mounted || _done) return;
    }

    if (FlutifyPlatform.isOhos) {
      await _clearSharedCookies();
      String? raw;
      try {
        raw = await InAppWebViewController.getDefaultUserAgent();
      } catch (_) {
        raw = null;
      }
      _webViewUserAgent = SpotifyAuthConstants.ohosWebViewUserAgent(raw);
    }

    if (!mounted || _done) return;
    setState(() {
      _regionBlocked = false;
      _envReady = true;
    });
  }

  /// HarmonyOS: `incognito` does not give this page its own cookies, it reads
  /// and writes the same store as the main account's sign-in page. Without
  /// clearing it first, the main account's sp_dc would be taken for the backup
  /// account's; clearing it again on close keeps the backup account out of the
  /// next main sign-in. The main session itself lives in the app's own storage
  /// and is not affected.
  Future<void> _clearSharedCookies() async {
    try {
      await EmePlayer.clearSessionCookies();
    } catch (e) {
      debugPrint('[backup-login] WebView Cookie 清理失败：$e');
    }
  }

  void _skipRegionAndContinue() {
    LoginRegionCheck.skipForThisRun();
    setState(() => _regionBlocked = false);
    unawaited(_initIsolatedEnvironment());
  }

  Future<String?> _readSpDc() async {
    if (!_envReady || !mounted || _done) return null;
    final manager = CookieManager.instance(webViewEnvironment: _environment);
    for (final url in const [
      'https://open.spotify.com',
      'https://accounts.spotify.com',
      'https://www.spotify.com',
    ]) {
      try {
        final c = await manager.getCookie(url: WebUri(url), name: 'sp_dc');
        final v = c?.value.trim();
        if (v != null && v.isNotEmpty) return v;
      } catch (_) {}
    }
    return null;
  }

  /// Reads the ready session and the account's unique identifier (email /
  /// user ID) directly from the `open.spotify.com` page, without minting a
  /// token by hand.
  Future<void> _pollSession() async {
    if (_busy || _done || !_envReady || !mounted) return;
    _busy = true;
    try {
      final spDc = await _readSpDc();
      if (spDc == null || spDc.isEmpty || _done || !mounted) return;

      final controller = _controller;
      if (controller == null) return;

      final currentUrl = (await controller.getUrl())?.toString() ?? '';
      // If sign-in just finished on accounts.spotify.com but has not yet
      // redirected to open.spotify.com, go there once to get the page
      // session
      if (!currentUrl.startsWith('https://open.spotify.com')) {
        await controller.loadUrl(
          urlRequest: URLRequest(url: WebUri('https://open.spotify.com/')),
        );
        return;
      }

      _openSpotifyTicks++;
      final raw = await controller.evaluateJavascript(
        source: r'''
(function() {
  var s = window.__flutifySession || { accessToken: '', clientToken: '' };
  if (!s.accessToken) {
    try {
      var el = document.getElementById('session');
      if (el && el.textContent) {
        var parsed = JSON.parse(el.textContent);
        if (parsed && parsed.accessToken && parsed.isAnonymous === false) {
          s.accessToken = parsed.accessToken;
        }
      }
    } catch (_) {}
  }
  return JSON.stringify(s);
})();
''',
      );

      var accessToken = '';
      var clientToken = '';
      if (raw is String && raw.isNotEmpty) {
        try {
          final map = jsonDecode(raw);
          if (map is Map<String, dynamic>) {
            accessToken = (map['accessToken'] as String? ?? '').trim();
            clientToken = (map['clientToken'] as String? ?? '').trim();
          }
        } catch (_) {}
      }

      // Give open.spotify.com up to 3 polling cycles (about 6 seconds) to
      // finish its own initialization and capture the token; end the sign-in
      // page as soon as a token is obtained or the limit is reached.
      if (accessToken.isEmpty && _openSpotifyTicks < 3) {
        return;
      }

      var userId = '';
      var email = '';
      var displayName = '';
      var avatarUrl = '';

      if (accessToken.isNotEmpty) {
        try {
          final profileRaw = await controller.callAsyncJavaScript(
            functionBody: r'''
try {
  var r = await fetch('https://api.spotify.com/v1/me', {
    headers: { 'Authorization': 'Bearer ' + token, 'Accept': 'application/json' }
  });
  if (r.ok) {
    var me = await r.json();
    return JSON.stringify({
      id: me.id || '',
      email: me.email || '',
      displayName: me.display_name || '',
      avatarUrl: (me.images && me.images.length > 0 && me.images[0].url) ? me.images[0].url : ''
    });
  }
} catch (_) {}
return '';
''',
            arguments: {'token': accessToken},
          );
          final val = profileRaw?.value;
          if (val is String && val.isNotEmpty) {
            final me = jsonDecode(val);
            if (me is Map<String, dynamic>) {
              userId = (me['id'] as String? ?? '').trim();
              email = (me['email'] as String? ?? '').trim();
              displayName = (me['displayName'] as String? ?? '').trim();
              avatarUrl = (me['avatarUrl'] as String? ?? '').trim();
            }
          }
        } catch (_) {}
      }

      _finish(
        BackupLoginResult(
          spDc: spDc,
          accessToken: accessToken,
          clientToken: clientToken,
          userId: userId,
          email: email,
          displayName: displayName,
          avatarUrl: avatarUrl,
          profileDir: _profileDir,
        ),
      );
    } finally {
      _busy = false;
    }
  }

  void _finish(BackupLoginResult? result) {
    if (_done || !mounted) return;
    _done = true;
    Navigator.of(context, rootNavigator: true).pop(result);
  }

  @override
  void dispose() {
    _done = true;
    _pollTimer?.cancel();
    if (FlutifyPlatform.isOhos) unawaited(_clearSharedCookies());
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    return Scaffold(
      appBar: AppBar(
        title: Text(l10n.backupLoginTitle),
        leading: IconButton(
          icon: const Icon(Icons.close_rounded),
          tooltip: l10n.commonClose,
          onPressed: () => _finish(null),
        ),
      ),
      body: _regionChecking
          ? Center(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  const FlutifyLoadingIndicator(),
                  const SizedBox(height: 16),
                  Text(l10n.webLoginRegionChecking),
                ],
              ),
            )
          : _regionBlocked
          ? Center(
              child: Padding(
                padding: const EdgeInsets.all(24),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    const Icon(Icons.public_off_rounded, size: 48),
                    const SizedBox(height: 16),
                    Text(
                      l10n.webLoginRegionBlockedTitle,
                      style: Theme.of(context).textTheme.titleMedium,
                    ),
                    const SizedBox(height: 8),
                    Text(
                      l10n.webLoginRegionBlockedBody,
                      textAlign: TextAlign.center,
                    ),
                    const SizedBox(height: 20),
                    AppButton.filled(
                      onPressed: _skipRegionAndContinue,
                      child: Text(l10n.regionCheckSkipThisRun),
                    ),
                  ],
                ),
              ),
            )
          : !_envReady
          ? const Center(child: FlutifyLoadingIndicator())
          : InAppWebView(
              webViewEnvironment: _environment,
              initialUrlRequest: URLRequest(url: WebUri(_loginUrl)),
              initialUserScripts: UnmodifiableListView<UserScript>([
                UserScript(
                  source: _sessionHookScript,
                  injectionTime: UserScriptInjectionTime.AT_DOCUMENT_START,
                ),
              ]),
              initialSettings: InAppWebViewSettings(
                incognito: !Platform.isWindows,
                javaScriptEnabled: true,
                thirdPartyCookiesEnabled: true,
                userAgent: _webViewUserAgent,
              ),
              shouldOverrideUrlLoading: _iosLinks == null
                  ? null
                  : (_, action) => _iosLinks.navigate(context, action),
              onWebViewCreated: (controller) => _controller = controller,
              onReceivedError: (_, request, error) =>
                  WebViewErrorLogger.logResourceError(
                    scope: 'BackupLogin',
                    request: request,
                    error: error,
                  ),
              onReceivedHttpError: (_, request, errorResponse) =>
                  WebViewErrorLogger.logHttpError(
                    scope: 'BackupLogin',
                    request: request,
                    errorResponse: errorResponse,
                  ),
              onConsoleMessage: (_, message) =>
                  WebViewErrorLogger.logConsoleError(
                    scope: 'BackupLogin',
                    message: message,
                  ),
              onLoadStop: (_, _) => unawaited(_pollSession()),
            ),
    );
  }
}
