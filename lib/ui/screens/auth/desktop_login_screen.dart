import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_inappwebview/flutter_inappwebview.dart';
import 'package:provider/provider.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../../core/platform/flutify_platform.dart';
import '../../../l10n/l10n.dart';
import '../../../services/auth/auth_constants.dart';
import '../../../services/auth/desktop_session_service.dart';
import '../../widgets/app_button.dart';
import '../../widgets/flutify_progress.dart';
import 'widgets/auth_error_banner.dart';

/// Signs in with the Desktop API in a browser (OAuth), without a Web session.
///
/// Computers open the system browser and wait here for it to call back.
/// Phones and tablets show the page in the app instead: once a system browser
/// covers the app there, nothing keeps it running to receive the call.
class DesktopLoginScreen extends StatefulWidget {
  const DesktopLoginScreen({super.key, required this.session, this.openPage});

  final DesktopSessionService session;

  /// Replaces the system browser in tests.
  final Future<bool> Function(Uri page)? openPage;

  /// Returns whether a Desktop session has been saved.
  static Future<bool> open(BuildContext context) async {
    final session = context.read<DesktopSessionService?>();
    if (session == null) return false;
    final ok = await Navigator.of(context, rootNavigator: true).push<bool>(
      MaterialPageRoute(
        fullscreenDialog: true,
        builder: (_) => DesktopLoginScreen(session: session),
      ),
    );
    return ok == true;
  }

  @override
  State<DesktopLoginScreen> createState() => _DesktopLoginScreenState();
}

class _DesktopLoginScreenState extends State<DesktopLoginScreen> {
  static final bool _embedded =
      FlutifyPlatform.isMobile && FlutifyPlatform.supportsInAppWebView;

  /// The page to sign in on, once it is known.
  Uri? _page;
  String _userAgent = '';
  String? _error;

  /// Identifies the current attempt: an older one that ends later is ignored.
  int _attempt = 0;

  @override
  void initState() {
    super.initState();
    unawaited(_signIn());
  }

  @override
  void dispose() {
    ++_attempt;
    widget.session.cancelSignIn();
    super.dispose();
  }

  Future<void> _signIn() async {
    final attempt = ++_attempt;
    setState(() {
      _page = null;
      _error = null;
    });
    try {
      final ok = await widget.session.signInWithBrowser(_open);
      if (!mounted || attempt != _attempt) return;
      if (ok) {
        Navigator.of(context).pop(true);
      } else {
        setState(() => _error = context.l10n.loginDesktopNotFinished);
      }
    } catch (e) {
      debugPrint('[desktop-login] 登录失败：$e');
      if (!mounted || attempt != _attempt) return;
      setState(() => _error = context.l10n.authErrorFailed('$e'));
    }
  }

  Future<void> _open(Uri page) async {
    if (_embedded) _userAgent = await _embeddedUserAgent();
    if (!mounted) return;
    setState(() => _page = page);
    if (_embedded) return;
    final launch =
        widget.openPage ??
        (uri) => launchUrl(uri, mode: LaunchMode.externalApplication);
    if (!await launch(page)) throw StateError('Could not open the browser');
  }

  /// Same user agent as the Web sign-in page; empty keeps the system's own.
  static Future<String> _embeddedUserAgent() async {
    if (FlutifyPlatform.usesWKWebView) return '';
    String? raw;
    try {
      raw = await InAppWebViewController.getDefaultUserAgent();
    } catch (_) {
      raw = null;
    }
    return FlutifyPlatform.isOhos
        ? SpotifyAuthConstants.ohosWebViewUserAgent(raw)
        : SpotifyAuthConstants.cleanAndroidWebViewUserAgent(raw);
  }

  @override
  Widget build(BuildContext context) {
    final page = _page;
    return Scaffold(
      appBar: AppBar(title: Text(context.l10n.loginDesktopTitle)),
      body: _embedded && page != null && _error == null
          ? _EmbeddedBrowser(
              page: page,
              userAgent: _userAgent,
              session: widget.session,
            )
          : _Waiting(
              error: _error,
              onRetry: () => unawaited(_signIn()),
              canReopen: page != null,
            ),
    );
  }
}

/// Waits for the system browser, or shows why signing in stopped.
class _Waiting extends StatelessWidget {
  const _Waiting({
    required this.error,
    required this.onRetry,
    required this.canReopen,
  });

  final String? error;
  final VoidCallback onRetry;
  final bool canReopen;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final l10n = context.l10n;
    return Center(
      child: SingleChildScrollView(
        padding: const EdgeInsets.all(28),
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 420),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              if (error == null) ...[
                const FlutifyLoadingIndicator(),
                const SizedBox(height: 28),
                Text(
                  l10n.loginDesktopWaitingTitle,
                  textAlign: TextAlign.center,
                  style: theme.textTheme.headlineSmall?.copyWith(
                    fontWeight: FontWeight.w600,
                  ),
                ),
                const SizedBox(height: 10),
                Text(
                  l10n.loginDesktopWaitingMessage,
                  textAlign: TextAlign.center,
                  style: theme.textTheme.bodyLarge?.copyWith(
                    color: theme.colorScheme.onSurfaceVariant,
                    height: 1.5,
                  ),
                ),
                if (canReopen) ...[
                  const SizedBox(height: 24),
                  AppButton.text(
                    onPressed: onRetry,
                    child: Text(l10n.loginDesktopOpenAgain),
                  ),
                ],
              ] else ...[
                AuthErrorBanner(message: error),
                const SizedBox(height: 24),
                AppButton.filled(
                  onPressed: onRetry,
                  child: Text(l10n.commonRetry),
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }
}

class _EmbeddedBrowser extends StatelessWidget {
  const _EmbeddedBrowser({
    required this.page,
    required this.userAgent,
    required this.session,
  });

  final Uri page;
  final String userAgent;
  final DesktopSessionService session;

  @override
  Widget build(BuildContext context) => InAppWebView(
    key: ValueKey(page),
    initialUrlRequest: URLRequest(url: WebUri.uri(page)),
    initialSettings: InAppWebViewSettings(
      useShouldOverrideUrlLoading: true,
      thirdPartyCookiesEnabled: true,
      userAgent: userAgent,
    ),
    // The redirect goes to a loopback address: catch it before the page tries
    // to load it
    shouldOverrideUrlLoading: (_, action) async {
      final url = action.request.url;
      return action.isForMainFrame && url != null && session.handleRedirect(url)
          ? NavigationActionPolicy.CANCEL
          : NavigationActionPolicy.ALLOW;
    },
    onLoadStart: (_, url) {
      if (url != null) session.handleRedirect(url);
    },
  );
}
