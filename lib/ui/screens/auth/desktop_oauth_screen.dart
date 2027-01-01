import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_inappwebview/flutter_inappwebview.dart';
import 'package:provider/provider.dart';

import '../../../core/platform/flutify_platform.dart';
import '../../../providers/preferences_provider.dart';
import '../../../services/auth/playplay_desktop_auth_service.dart';
import '../../../services/auth/web_login_flow.dart'
    show isConsentPageUrl, kConsentAutoApproveScript;
import '../../../services/auth/web_token_service.dart';
import '../../../services/eme/chrome/linux_chrome.dart';
import '../../../services/eme/eme_player.dart';
import '../../shell/desktop/desktop_window.dart';
import '../../shell/desktop/window_frame.dart';
import '../../shell/shell_breakpoints.dart';
import '../../widgets/toast/app_toast.dart';
import 'desktop_qr_login_screen.dart';

/// Reuse the Web login cookie store without running the Web sign-in flow
/// again. A consent prompt, if any, stays visible and interactive.
class DesktopOAuthScreen extends StatefulWidget {
  const DesktopOAuthScreen._(this.auth, this.tokens);

  final PlayPlayDesktopAuthService auth;
  final WebTokenService tokens;

  static Future<void> authorizeIfNeeded(
    BuildContext context, {
    bool userInitiated = false,
  }) async {
    final auth = context.read<PlayPlayDesktopAuthService?>();
    if (auth == null || !auth.needsAuthorization) return;
    final recovering = auth.fellBackToWeb;
    if (recovering && !userInitiated) return;
    final tokens = context.read<WebTokenService>();
    final session = auth.sessionEpoch;
    final preferences = context.read<PreferencesProvider>();
    final ok = await Navigator.of(context, rootNavigator: true).push<bool>(
      MaterialPageRoute(
        fullscreenDialog: true,
        builder: (_) => DesktopOAuthScreen._(auth, tokens),
      ),
    );
    if (ok == true || !context.mounted || !auth.needsAuthorization) return;
    // Roll back only an incomplete first setup in the same Web session.
    if (recovering || auth.fellBackToWeb || session != auth.sessionEpoch) {
      return;
    }
    preferences.update(
      preferences.prefs.copyWith(useDesktopPlayPlayApi: false),
    );
    AppToast.show(
      context,
      Localizations.localeOf(context).languageCode == 'zh'
          ? 'Desktop 授权未完成，已保留 Web 登录。可在播放设置中重新开启。'
          : 'Desktop authorization was not completed. Web sign-in is still active. Retry in Playback settings.',
      tone: ToastTone.error,
      maxLines: 3,
    );
  }

  @override
  State<DesktopOAuthScreen> createState() => _DesktopOAuthScreenState();
}

class _DesktopOAuthScreenState extends State<DesktopOAuthScreen> {
  static const Duration _revealAfter = Duration(seconds: 12);
  static const Duration _consentPollInterval = Duration(milliseconds: 1500);

  WebUri? _url;
  InAppWebViewController? _controller;
  String? _currentUrl;
  Timer? _revealTimer;
  Timer? _consentTimer;
  bool _revealed = false;
  bool _closed = false;

  @override
  void initState() {
    super.initState();
    unawaited(_authorize());
    // Same fallback as early Flutify (a76896f4): keep the WebView hidden under
    // a progress overlay while zero-click redirect/consent runs, and reveal it
    // after 12 s if manual interaction is needed.
    _revealTimer = Timer(_revealAfter, () {
      if (mounted && !_closed && !_revealed) {
        setState(() => _revealed = true);
      }
    });
    _consentTimer = Timer.periodic(_consentPollInterval, (_) {
      _tryAutoApproveConsent();
    });
  }

  void _tryAutoApproveConsent() {
    if (_closed || !mounted) return;
    final ctrl = _controller;
    final url = _currentUrl;
    if (ctrl == null || !isConsentPageUrl(url)) return;
    unawaited(
      ctrl
          .evaluateJavascript(source: kConsentAutoApproveScript)
          .catchError((Object _) => null),
    );
  }

  Future<void> _authorize() async {
    final ok = await widget.auth.authorizeViaWebView(_navigate);
    if (!mounted || _closed) return;
    final route = ModalRoute.of<bool>(context);
    if (route == null || !route.isActive) return;
    final navigator = Navigator.of(context);
    if (route.isCurrent) {
      navigator.pop(ok);
    } else {
      navigator.removeRoute(route, ok);
    }
  }

  Future<void> _navigate(String url) async {
    if (FlutifyPlatform.isLinuxDesktop) {
      await LinuxChromeManager.instance.page(Uri.parse(url), visible: true);
      return;
    }
    if (!FlutifyPlatform.supportsInAppWebView) {
      throw UnsupportedError('No embedded browser');
    }
    await EmePlayer.ensureEnvironment();
    if (!mounted || _closed) return;
    final cookies = CookieManager.instance(
      webViewEnvironment: EmePlayer.cachedEnvironment,
    );
    final accounts = WebUri('https://accounts.spotify.com/');
    final existing = await cookies.getCookie(url: accounts, name: 'sp_dc');
    if (!mounted || _closed || !widget.tokens.hasSpDc) return;
    // A restored or manually entered session might have no WebView cookie.
    if (existing?.value != widget.tokens.spDc) {
      await cookies.setCookie(
        url: accounts,
        domain: '.spotify.com',
        name: 'sp_dc',
        value: widget.tokens.spDc,
        isSecure: true,
        isHttpOnly: true,
      );
    }
    if (mounted && !_closed) setState(() => _url = WebUri(url));
  }

  void _close() {
    if (_closed) return;
    _closed = true;
    _revealTimer?.cancel();
    _consentTimer?.cancel();
    widget.auth.cancelAuthorization();
    if (FlutifyPlatform.isLinuxDesktop) {
      unawaited(LinuxChromeManager.instance.setVisible(false));
    }
  }

  @override
  void dispose() {
    _close();
    super.dispose();
  }

  Future<void> _openQrAuth() async {
    if (_closed) return;
    _close();
    final ok = await DesktopQrLoginScreen.open(context);
    if (!mounted) return;
    Navigator.of(context).pop(ok);
  }

  PreferredSizeWidget _appBar(BuildContext context) {
    const title = Text('Spotify Desktop');
    final isZh = Localizations.localeOf(context).languageCode == 'zh';
    final qrAction = IconButton(
      tooltip: isZh ? '扫码授权' : 'QR Code',
      icon: const Icon(Icons.qr_code_2_rounded),
      onPressed: _openQrAuth,
    );
    // Narrow windows already have a separate title strip in WindowFrame.
    if (!DesktopWindow.macNativeWindow ||
        !ShellBreakpoints.isDesktop(MediaQuery.sizeOf(context).width)) {
      return AppBar(title: title, actions: [qrAction]);
    }

    return AppBar(
      toolbarHeight: WindowFrame.captionHeightMac,
      automaticallyImplyLeading: false,
      centerTitle: true,
      titleSpacing: DesktopWindow.macTrafficLightsInsetOf(context),
      titleTextStyle: Theme.of(
        context,
      ).textTheme.titleMedium?.copyWith(fontWeight: FontWeight.w600),
      title: const IgnorePointer(child: title),
      flexibleSpace: const WindowDragArea(child: SizedBox.expand()),
      actions: [
        qrAction,
        const Padding(padding: EdgeInsets.only(right: 8), child: CloseButton()),
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    final isZh = Localizations.localeOf(context).languageCode == 'zh';
    final theme = Theme.of(context);
    return PopScope<bool>(
      onPopInvokedWithResult: (didPop, _) {
        if (didPop) _close();
      },
      child: Scaffold(
        appBar: _appBar(context),
        body: _url == null
            ? const Center(child: CircularProgressIndicator())
            : Stack(
                children: [
                  InAppWebView(
                    webViewEnvironment: EmePlayer.cachedEnvironment,
                    initialUrlRequest: URLRequest(url: _url),
                    initialSettings: InAppWebViewSettings(
                      useShouldOverrideUrlLoading: true,
                    ),
                    onWebViewCreated: (controller) => _controller = controller,
                    shouldOverrideUrlLoading: (_, action) async {
                      final url = action.request.url;
                      if (action.isForMainFrame &&
                          url != null &&
                          widget.auth.handleRedirect(url)) {
                        return NavigationActionPolicy.CANCEL;
                      }
                      return NavigationActionPolicy.ALLOW;
                    },
                    onLoadStart: (_, url) {
                      _currentUrl = url?.toString();
                      if (url != null) widget.auth.handleRedirect(url);
                    },
                    onLoadStop: (_, url) {
                      _currentUrl = url?.toString();
                      if (url != null && widget.auth.handleRedirect(url)) {
                        return;
                      }
                      _tryAutoApproveConsent();
                    },
                  ),
                  if (!_revealed)
                    Positioned.fill(
                      child: ColoredBox(
                        color: theme.scaffoldBackgroundColor,
                        child: Center(
                          child: Column(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              const CircularProgressIndicator(),
                              const SizedBox(height: 16),
                              Text(
                                isZh
                                    ? '正在自动完成 Desktop 授权…'
                                    : 'Authorizing Spotify Desktop…',
                                style: theme.textTheme.bodyMedium?.copyWith(
                                  color: theme.colorScheme.onSurfaceVariant,
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                    ),
                ],
              ),
      ),
    );
  }
}
