import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_inappwebview/flutter_inappwebview.dart';
import 'package:provider/provider.dart';

import '../../../core/platform/flutify_platform.dart';
import '../../../providers/preferences_provider.dart';
import '../../../services/auth/playplay_desktop_auth_service.dart';
import '../../../services/auth/web_token_service.dart';
import '../../../services/eme/chrome/linux_chrome.dart';
import '../../../services/eme/eme_player.dart';
import '../../shell/desktop/desktop_window.dart';
import '../../shell/desktop/window_frame.dart';
import '../../shell/shell_breakpoints.dart';
import '../../widgets/toast/app_toast.dart';

/// Reuse the Web login cookie store without running the Web sign-in flow
/// again. A consent prompt, if any, stays visible and interactive.
class DesktopOAuthScreen extends StatefulWidget {
  const DesktopOAuthScreen._(this.auth, this.tokens);

  final PlayPlayDesktopAuthService auth;
  final WebTokenService tokens;

  static Future<void> authorizeIfNeeded(BuildContext context) async {
    final auth = context.read<PlayPlayDesktopAuthService?>();
    if (auth == null || !auth.needsAuthorization) return;
    final tokens = context.read<WebTokenService>();
    final preferences = context.read<PreferencesProvider>();
    final ok = await Navigator.of(context, rootNavigator: true).push<bool>(
      MaterialPageRoute(
        fullscreenDialog: true,
        builder: (_) => DesktopOAuthScreen._(auth, tokens),
      ),
    );
    if (ok == true || !context.mounted || !auth.needsAuthorization) return;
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
  WebUri? _url;
  bool _closed = false;

  @override
  void initState() {
    super.initState();
    unawaited(_authorize());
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

  PreferredSizeWidget _appBar(BuildContext context) {
    const title = Text('Spotify Desktop');
    // Narrow windows already have a separate title strip in WindowFrame.
    if (!DesktopWindow.macNativeWindow ||
        !ShellBreakpoints.isDesktop(MediaQuery.sizeOf(context).width)) {
      return AppBar(title: title);
    }

    return AppBar(
      toolbarHeight: WindowFrame.captionHeightMac,
      automaticallyImplyLeading: false,
      centerTitle: true,
      titleSpacing: DesktopWindow.macTrafficLightsInset,
      titleTextStyle: Theme.of(
        context,
      ).textTheme.titleMedium?.copyWith(fontWeight: FontWeight.w600),
      title: const IgnorePointer(child: title),
      flexibleSpace: const WindowDragArea(child: SizedBox.expand()),
      actions: const [
        Padding(padding: EdgeInsets.only(right: 8), child: CloseButton()),
      ],
    );
  }

  @override
  Widget build(BuildContext context) => PopScope<bool>(
    onPopInvokedWithResult: (didPop, _) {
      if (didPop) _close();
    },
    child: Scaffold(
      appBar: _appBar(context),
      body: _url == null
          ? const Center(child: CircularProgressIndicator())
          : InAppWebView(
              webViewEnvironment: EmePlayer.cachedEnvironment,
              initialUrlRequest: URLRequest(url: _url),
              initialSettings: InAppWebViewSettings(
                useShouldOverrideUrlLoading: true,
              ),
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
                if (url != null) widget.auth.handleRedirect(url);
              },
            ),
    ),
  );
}
