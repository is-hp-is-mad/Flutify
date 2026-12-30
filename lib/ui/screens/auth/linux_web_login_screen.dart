import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:material_3_expressive/material_3_expressive.dart';
import 'package:provider/provider.dart';

import '../../../l10n/l10n.dart';
import '../../../providers/auth_provider.dart';
import '../../../services/auth/web_token_service.dart';
import '../../../services/eme/chrome/linux_chrome.dart';
import '../../widgets/app_button.dart';
import '../../widgets/flutify_progress.dart';
import '../../widgets/toast/app_toast.dart';
import 'manual_login_screen.dart';
import 'web_login_screen.dart' show WebLoginResult;

/// Linux web sign-in for full-track playback: there is no embedded WebView,
/// so a managed system Chrome opens the official Spotify sign-in page. After
/// the user signs in in that window, the app reads the HttpOnly `sp_dc`
/// cookie over CDP (needed for the real Widevine keys), then the window hides
/// itself and the sign-in state is persisted.
class LinuxWebLoginScreen extends StatefulWidget {
  const LinuxWebLoginScreen({super.key});

  static Future<WebLoginResult?> open(BuildContext context) {
    return Navigator.of(context, rootNavigator: true).push<WebLoginResult?>(
      MaterialPageRoute(
        fullscreenDialog: true,
        builder: (_) => const LinuxWebLoginScreen(),
      ),
    );
  }

  @override
  State<LinuxWebLoginScreen> createState() => _LinuxWebLoginScreenState();
}

class _LinuxWebLoginScreenState extends State<LinuxWebLoginScreen> {
  static final Uri _loginUrl = Uri.parse(
    'https://accounts.spotify.com/login?continue=https%3A%2F%2Fopen.spotify.com%2F',
  );

  late final WebTokenService _tokens = context.read<WebTokenService>();
  AuthProvider? _auth;
  Timer? _poll;
  String? _error;
  bool _busy = true;
  bool _done = false;

  @override
  void initState() {
    super.initState();
    _auth = context.read<AuthProvider?>();
    unawaited(_start());
  }

  @override
  void dispose() {
    _poll?.cancel();
    super.dispose();
  }

  Future<void> _start() async {
    final tokens = _tokens;
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      await tokens.prepareForLogin();
      if (tokens.hasSpDc) {
        _finish(tokens.spDc);
        return;
      }
      await LinuxChromeManager.instance.page(_loginUrl, visible: true);
    } catch (e) {
      if (mounted) {
        setState(() {
          _busy = false;
          _error = '$e';
        });
      }
      return;
    }
    if (!mounted) return;
    _poll?.cancel();
    _poll = Timer.periodic(
      const Duration(seconds: 2),
      (_) => unawaited(_check()),
    );
  }

  Future<void> _check() async {
    if (_done) return;
    try {
      final cookies = await LinuxChromeManager.instance.cookies(
        'https://open.spotify.com',
      );
      final spDc = cookies['sp_dc'];
      if (spDc == null || spDc.isEmpty) return;
      await _tokens.setSpDc(spDc);
      try {
        await _tokens.mintAccessToken().timeout(const Duration(seconds: 15));
        await _auth?.completeWebSignIn();
      } catch (_) {}
      // Sign-in done: close the visible Chrome window; full-track playback
      // will relaunch it later in windowless (headless) mode.
      await LinuxChromeManager.instance.dispose();
      _finish(spDc);
    } catch (_) {}
  }

  void _finish(String? spDc) {
    if (_done || !mounted) return;
    _done = true;
    _poll?.cancel();
    Navigator.of(context, rootNavigator: true).pop(WebLoginResult(spDc: spDc));
  }

  /// Relaunches the managed Chrome sign-in window; on failure the reason is
  /// shown as usual.
  ///
  /// It does not fall back to the system default browser: after signing in
  /// there the app cannot read `sp_dc`, and an already signed-in browser
  /// jumps straight to open.spotify.com, which looks as if the sign-in page
  /// never opened (issue #111).
  Future<void> _reopen() async {
    if (_busy && _error == null) {
      try {
        await LinuxChromeManager.instance.page(_loginUrl, visible: true);
        return;
      } catch (_) {
        // The shared Chrome is gone: run the full launch flow and show the
        // error.
      }
    }
    await _start();
  }

  /// Manual sign-in with a pasted sp_dc, for when the managed Chrome cannot
  /// be used.
  Future<void> _openManualLogin() async {
    final result = await ManualLoginScreen.open(context);
    if (result == null || !result.webSignedIn) return;
    _poll?.cancel();
    try {
      await LinuxChromeManager.instance.dispose();
    } catch (_) {}
    _finish(result.spDc);
  }

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    return Scaffold(
      appBar: AppBar(
        title: Text(l10n.webLoginTitle),
        leading: IconButton(
          icon: const Icon(Icons.close_rounded),
          tooltip: l10n.commonClose,
          onPressed: () => _finish(_tokens.spDc),
        ),
      ),
      body: Column(
        children: [
          if (_busy) const FlutifyLinearProgress(thickness: 4),
          Expanded(
            child: Center(
              child: Padding(
                padding: const EdgeInsets.all(24),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    if (_error == null) ...[
                      const SizedBox(
                        width: 64,
                        height: 64,
                        child: FlutifyLoadingIndicator(),
                      ),
                      const SizedBox(height: 24),
                      Text(
                        l10n.webLoginAuthorizing,
                        textAlign: TextAlign.center,
                        style: Theme.of(context).textTheme.titleMedium,
                      ),
                      const SizedBox(height: 8),
                      Text(
                        l10n.loginBrowserSubtitle,
                        textAlign: TextAlign.center,
                        style: Theme.of(context).textTheme.bodyMedium,
                      ),
                      const SizedBox(height: 12),
                      Container(
                        constraints: const BoxConstraints(maxWidth: 420),
                        padding: const EdgeInsets.symmetric(
                          horizontal: 14,
                          vertical: 10,
                        ),
                        decoration: BoxDecoration(
                          color: Theme.of(context)
                              .colorScheme
                              .surfaceContainerHighest
                              .withValues(alpha: 0.6),
                          borderRadius: BorderRadius.circular(12),
                        ),
                        child: Text(
                          Localizations.localeOf(context).languageCode == 'zh'
                              ? '提示：Linux 支持 Chrome / Chromium 与本机 Firefox。如使用 Firefox，请先在 Firefox 设置（常规 → 数字版权管理 DRM）中勾选并安装「播放受 DRM 控制的内容」，否则可能无法播放加密音频。'
                              : 'Tip: Linux supports Chrome / Chromium and native Firefox. If using Firefox, make sure "Play DRM-controlled content" is checked in Firefox Settings (General → Digital Rights Management) so Widevine is installed, otherwise encrypted audio may fail to play.',
                          textAlign: TextAlign.center,
                          style: Theme.of(context).textTheme.bodySmall
                              ?.copyWith(
                                color: Theme.of(
                                  context,
                                ).colorScheme.onSurfaceVariant,
                              ),
                        ),
                      ),
                    ] else ...[
                      Icon(
                        Icons.error_outline_rounded,
                        color: Theme.of(context).colorScheme.error,
                        size: 48,
                      ),
                      const SizedBox(height: 16),
                      Text(
                        '${l10n.loginFailed}：$_error',
                        textAlign: TextAlign.center,
                      ),
                    ],
                    const SizedBox(height: 24),
                    Wrap(
                      spacing: 8,
                      children: [
                        AppButton.icon(
                          style: M3EButtonStyle.tonal,
                          onPressed: _reopen,
                          icon: const Icon(Icons.open_in_new_rounded),
                          label: Text(l10n.loginReopen),
                        ),
                        AppButton.icon(
                          style: M3EButtonStyle.outlined,
                          onPressed: () async {
                            final messenger = ScaffoldMessenger.maybeOf(
                              context,
                            );
                            await Clipboard.setData(
                              ClipboardData(text: _loginUrl.toString()),
                            );
                            AppToast.showOn(
                              messenger,
                              l10n.loginLinkCopied,
                              icon: Icons.link_rounded,
                              tone: ToastTone.success,
                            );
                          },
                          icon: const Icon(Icons.link_rounded),
                          label: Text(l10n.loginCopyLink),
                        ),
                        AppButton.icon(
                          style: M3EButtonStyle.text,
                          onPressed: _openManualLogin,
                          icon: const Icon(Icons.key_rounded),
                          label: Text(l10n.manualLoginEntry),
                        ),
                      ],
                    ),
                  ],
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}
