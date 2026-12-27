import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_inappwebview/flutter_inappwebview.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../../l10n/l10n.dart';
import '../../widgets/toast/app_toast.dart';

/// Keep registration out of the login redirect chain. Open a clean Spotify
/// page in Safari, without forwarding the login flow's query parameters.
enum IosAccountPage {
  signup('https://www.spotify.com/signup/'),
  password('https://www.spotify.com/password-reset/');

  const IosAccountPage(this.url);
  final String url;

  static bool isSignup(NavigationAction action) {
    final url = action.request.url;
    if (url == null ||
        url.scheme != 'https' ||
        url.userInfo.isNotEmpty ||
        url.port != 443 ||
        (action.request.method ?? 'GET').toUpperCase() != 'GET' ||
        (!action.isForMainFrame && action.targetFrame != null) ||
        action.sourceFrame?.isMainFrame == false) {
      return false;
    }
    final parts = url.pathSegments.where((s) => s.isNotEmpty).toList();
    if (parts.isNotEmpty &&
        RegExp(r'^[a-z]{2}(-[a-zA-Z]{2})?$').hasMatch(parts.first)) {
      parts.removeAt(0);
    }
    final path = parts.join('/');
    return switch (url.host) {
      'accounts.spotify.com' => path == 'login/signup' || path == 'signup',
      'www.spotify.com' || 'spotify.com' => path == 'signup',
      _ => false,
    };
  }
}

class IosAccountLinks {
  IosAccountLinks({Future<bool> Function(Uri)? launch})
    : _launch = launch ?? _openSafari;

  final Future<bool> Function(Uri) _launch;
  bool _opening = false;

  static Future<bool> _openSafari(Uri url) =>
      launchUrl(url, mode: LaunchMode.inAppBrowserView);

  Future<void> open(BuildContext context, IosAccountPage page) async {
    if (_opening || !context.mounted) return;
    _opening = true;
    try {
      if (await _launch(Uri.parse(page.url))) return;
    } catch (_) {
      // The OS may reject the presentation. Always give the user feedback.
    } finally {
      _opening = false;
    }
    if (!context.mounted) return;
    AppToast.show(
      context,
      context.l10n.webLoginBrowserFailed,
      tone: ToastTone.error,
      actionLabel: context.l10n.commonRetry,
      onAction: () => open(context, page),
    );
  }

  Future<NavigationActionPolicy> navigate(
    BuildContext context,
    NavigationAction action,
  ) async {
    if (!IosAccountPage.isSignup(action)) return NavigationActionPolicy.ALLOW;
    // WebKit needs its policy decision before Safari finishes loading.
    unawaited(open(context, IosAccountPage.signup));
    return NavigationActionPolicy.CANCEL;
  }
}

class IosLoginActions extends StatelessWidget {
  const IosLoginActions({super.key, required this.links});
  final IosAccountLinks links;

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    return ColoredBox(
      color: Theme.of(context).colorScheme.secondaryContainer.withAlpha(120),
      child: SizedBox(
        width: double.infinity,
        child: Wrap(
          alignment: WrapAlignment.center,
          spacing: 12,
          children: [
            TextButton.icon(
              icon: const Icon(Icons.open_in_browser_rounded, size: 18),
              label: Text(l10n.webLoginSignUp),
              onPressed: () => links.open(context, IosAccountPage.signup),
            ),
            TextButton.icon(
              icon: const Icon(Icons.lock_reset_rounded, size: 18),
              label: Text(l10n.webLoginSetPassword),
              onPressed: () => links.open(context, IosAccountPage.password),
            ),
          ],
        ),
      ),
    );
  }
}
