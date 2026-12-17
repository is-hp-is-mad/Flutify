import 'dart:async';

import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../../l10n/l10n.dart';
import '../../../providers/auth_provider.dart';
import '../../../services/auth/manual_login_input.dart';
import '../../../services/auth/web_token_exception.dart';
import '../../../services/auth/web_token_service.dart';
import '../../widgets/app_button.dart';
import '../../widgets/flutify_progress.dart';
import 'web_login_screen.dart' show WebLoginResult;

/// Manual sign-in: the user pastes the `sp_dc` cookie (and optionally the
/// User-Agent) from a browser that is signed in to open.spotify.com.
///
/// For when the embedded WebView cannot finish the sign-in, e.g. a head unit
/// with an outdated Android System WebView where Apple sign-in never
/// redirects (issue #133). The pasted value goes through the same steps as
/// the WebView sign-in: save sp_dc, mint a Web token (which also checks the
/// value), then establish the signed-in state.
class ManualLoginScreen extends StatefulWidget {
  const ManualLoginScreen({super.key});

  static Future<WebLoginResult?> open(BuildContext context) {
    return Navigator.of(context, rootNavigator: true).push<WebLoginResult?>(
      MaterialPageRoute(
        fullscreenDialog: true,
        builder: (_) => const ManualLoginScreen(),
      ),
    );
  }

  @override
  State<ManualLoginScreen> createState() => _ManualLoginScreenState();
}

class _ManualLoginScreenState extends State<ManualLoginScreen> {
  final _spDc = TextEditingController();
  final _userAgent = TextEditingController();
  late final WebTokenService _tokens = context.read<WebTokenService>();
  bool _busy = false;
  String? _error;

  @override
  void dispose() {
    _spDc.dispose();
    _userAgent.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    if (_busy) return;
    final l10n = context.l10n;
    final spDc = parseSpDcInput(_spDc.text);
    if (spDc == null) {
      setState(() => _error = l10n.manualLoginInvalidSpDc);
      return;
    }
    String? userAgent;
    try {
      userAgent = parseUserAgentInput(_userAgent.text);
    } on InvalidUserAgentException {
      setState(() => _error = l10n.manualLoginInvalidUa);
      return;
    }
    final auth = context.read<AuthProvider?>();
    setState(() {
      _busy = true;
      _error = null;
    });
    String? error;
    try {
      await _tokens.prepareForLogin();
      await _tokens.setSpDc(spDc);
      await _tokens
          .mintForLogin(userAgent: userAgent)
          .timeout(const Duration(seconds: 30));
      await auth?.completeWebSignIn();
    } on WebTokenHttpException catch (e) {
      error = e.statusCode == 401 || e.statusCode == 403
          ? l10n.manualLoginRejected
          : l10n.manualLoginFailed('HTTP ${e.statusCode}');
    } catch (e) {
      error = l10n.manualLoginFailed('$e');
    }
    if (error != null) {
      // Leave no half-finished session behind: the user fixes the value and
      // tries again.
      try {
        await _tokens.clear();
      } catch (_) {}
      if (!mounted) return;
      setState(() {
        _busy = false;
        _error = error;
      });
      return;
    }
    if (!mounted) return;
    Navigator.of(context, rootNavigator: true).pop(WebLoginResult(spDc: spDc));
  }

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final theme = Theme.of(context);
    final colorScheme = theme.colorScheme;
    final muted = theme.textTheme.bodyMedium?.copyWith(
      color: colorScheme.onSurfaceVariant,
    );
    return Scaffold(
      appBar: AppBar(
        title: Text(l10n.manualLoginTitle),
        leading: IconButton(
          icon: const Icon(Icons.close_rounded),
          tooltip: l10n.commonClose,
          onPressed: _busy
              ? null
              : () => Navigator.of(context, rootNavigator: true).pop(),
        ),
      ),
      body: SafeArea(
        child: SingleChildScrollView(
          padding: const EdgeInsets.fromLTRB(20, 16, 20, 32),
          child: Center(
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 560),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Text(l10n.manualLoginIntro, style: muted),
                  const SizedBox(height: 12),
                  Text(l10n.manualLoginSteps, style: muted),
                  const SizedBox(height: 12),
                  Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Icon(
                        Icons.lock_outline_rounded,
                        size: 18,
                        color: colorScheme.error,
                      ),
                      const SizedBox(width: 8),
                      Expanded(
                        child: Text(
                          l10n.manualLoginWarning,
                          style: theme.textTheme.bodySmall?.copyWith(
                            color: colorScheme.error,
                          ),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 20),
                  TextField(
                    key: const ValueKey('manual-login-sp-dc'),
                    controller: _spDc,
                    enabled: !_busy,
                    minLines: 2,
                    maxLines: 5,
                    autocorrect: false,
                    enableSuggestions: false,
                    keyboardType: TextInputType.visiblePassword,
                    decoration: InputDecoration(
                      labelText: l10n.manualLoginSpDcLabel,
                      hintText: l10n.manualLoginSpDcHint,
                      border: const OutlineInputBorder(),
                    ),
                  ),
                  const SizedBox(height: 16),
                  TextField(
                    key: const ValueKey('manual-login-user-agent'),
                    controller: _userAgent,
                    enabled: !_busy,
                    minLines: 1,
                    maxLines: 3,
                    autocorrect: false,
                    enableSuggestions: false,
                    decoration: InputDecoration(
                      labelText: l10n.manualLoginUaLabel,
                      helperText: l10n.manualLoginUaHint,
                      helperMaxLines: 3,
                      border: const OutlineInputBorder(),
                    ),
                  ),
                  if (_error != null) ...[
                    const SizedBox(height: 16),
                    Text(
                      _error!,
                      style: theme.textTheme.bodyMedium?.copyWith(
                        color: colorScheme.error,
                      ),
                    ),
                  ],
                  const SizedBox(height: 24),
                  AppButton.filled(
                    key: const ValueKey('manual-login-submit'),
                    onPressed: _busy ? null : () => unawaited(_submit()),
                    child: _busy
                        ? const FlutifySpinner(size: 18)
                        : Text(l10n.manualLoginSubmit),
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
