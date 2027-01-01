import 'dart:async';

import 'package:flutter/material.dart';

import '../../../core/utils/qr_code.dart';
import '../../../l10n/l10n.dart';
import '../../../services/tv_sign_in/tv_sign_in_host.dart';
import '../../widgets/app_button.dart';
import '../../widgets/flutify_progress.dart';
import 'sp_dc_sign_in.dart';

/// Signs in a TV with the phone: shows a QR code, and waits for Flutify on the
/// phone that scans it to send its Web sign-in over the home network
/// (see [TvSignInHost]).
class TvPhoneLoginScreen extends StatefulWidget {
  const TvPhoneLoginScreen({super.key});

  /// Whether the TV is signed in now.
  static Future<bool> open(BuildContext context) async {
    final ok = await Navigator.of(context, rootNavigator: true).push<bool>(
      MaterialPageRoute(
        fullscreenDialog: true,
        builder: (_) => const TvPhoneLoginScreen(),
      ),
    );
    return ok ?? false;
  }

  @override
  State<TvPhoneLoginScreen> createState() => _TvPhoneLoginScreenState();
}

class _TvPhoneLoginScreenState extends State<TvPhoneLoginScreen> {
  TvSignInHost? _host;
  QrCode? _qr;
  String? _error;
  bool _busy = true;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_host == null && _busy) unawaited(_wait());
  }

  @override
  void dispose() {
    unawaited(_host?.close());
    super.dispose();
  }

  Future<void> _wait() async {
    final l10n = context.l10n;
    final text = TvSignInPageText(
      language: Localizations.localeOf(context).toLanguageTag(),
      title: l10n.tvLoginPageTitle,
      body: l10n.tvLoginPageBody,
      open: l10n.tvLoginPageOpen,
      hint: l10n.tvLoginNeeds,
      otherBrowser: l10n.tvLoginPageOtherBrowser,
    );
    TvSignInHost? host;
    try {
      host = await TvSignInHost.start(text);
    } catch (e) {
      debugPrint('[TV] 手机登录服务没能开始: $e');
    }
    if (!mounted) {
      unawaited(host?.close());
      return;
    }
    setState(() {
      _busy = false;
      _host = host;
      _qr = host == null ? null : QrCode.encode(host.link.page);
      if (host == null) _error = l10n.tvLoginNoNetwork;
    });
    if (host == null) return;
    final spDc = await host.spDc;
    if (!mounted) return;
    setState(() {
      _busy = true;
      _error = null;
    });
    final error = await signInWithSpDc(context, spDc);
    if (!mounted) return;
    if (error == null) {
      Navigator.of(context, rootNavigator: true).pop(true);
      return;
    }
    // A code works once
    unawaited(host.close());
    setState(() {
      _host = null;
      _qr = null;
      _busy = false;
      _error = error;
    });
  }

  void _retry() {
    setState(() {
      _busy = true;
      _error = null;
    });
    unawaited(_wait());
  }

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final theme = Theme.of(context);
    final colorScheme = theme.colorScheme;
    final host = _host;
    return Scaffold(
      appBar: AppBar(
        title: Text(l10n.tvLoginTitle),
        leading: IconButton(
          icon: const Icon(Icons.close_rounded),
          tooltip: l10n.commonClose,
          onPressed: () => Navigator.of(context, rootNavigator: true).pop(),
        ),
      ),
      body: SafeArea(
        child: Center(
          child: SingleChildScrollView(
            padding: const EdgeInsets.fromLTRB(32, 8, 32, 32),
            child: _busy || host == null
                ? Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      if (_busy) const FlutifyLoadingIndicator(),
                      if (_error case final error?) ...[
                        ConstrainedBox(
                          constraints: const BoxConstraints(maxWidth: 480),
                          child: Text(
                            error,
                            textAlign: TextAlign.center,
                            style: theme.textTheme.titleMedium,
                          ),
                        ),
                        const SizedBox(height: 24),
                        AppButton.filled(
                          onPressed: _retry,
                          child: Text(l10n.commonRetry),
                        ),
                      ],
                    ],
                  )
                : Wrap(
                    spacing: 48,
                    runSpacing: 24,
                    alignment: WrapAlignment.center,
                    crossAxisAlignment: WrapCrossAlignment.center,
                    children: [
                      if (_qr case final qr?)
                        // Black on white in every theme, or cameras miss it
                        Container(
                          width: 264,
                          height: 264,
                          padding: const EdgeInsets.all(22),
                          decoration: BoxDecoration(
                            color: Colors.white,
                            borderRadius: BorderRadius.circular(20),
                          ),
                          child: CustomPaint(painter: _QrPainter(qr)),
                        ),
                      SizedBox(
                        width: 400,
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            for (final (i, step) in [
                              l10n.tvLoginStepScan,
                              l10n.tvLoginStepOpen,
                              l10n.tvLoginStepConfirm,
                            ].indexed)
                              Padding(
                                padding: const EdgeInsets.only(bottom: 10),
                                child: Text(
                                  '${i + 1}. $step',
                                  style: theme.textTheme.titleMedium?.copyWith(
                                    height: 1.4,
                                  ),
                                ),
                              ),
                            const SizedBox(height: 4),
                            Text(
                              host.link.cipher.code,
                              key: const ValueKey('tv-login-code'),
                              style: theme.textTheme.displayMedium?.copyWith(
                                fontWeight: FontWeight.w700,
                                letterSpacing: 8,
                                color: colorScheme.primary,
                              ),
                            ),
                            const SizedBox(height: 10),
                            Text(
                              l10n.tvLoginNeeds,
                              style: theme.textTheme.bodyMedium?.copyWith(
                                color: colorScheme.onSurfaceVariant,
                                height: 1.5,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
          ),
        ),
      ),
    );
  }
}

class _QrPainter extends CustomPainter {
  final QrCode code;

  const _QrPainter(this.code);

  @override
  void paint(Canvas canvas, Size size) {
    // Without anti-aliasing there are no lines between the modules
    final paint = Paint()
      ..color = Colors.black
      ..isAntiAlias = false;
    final module = size.width / code.size;
    for (var row = 0; row < code.size; row++) {
      for (var column = 0; column < code.size; column++) {
        if (!code.isDark(row, column)) continue;
        canvas.drawRect(
          Rect.fromLTWH(column * module, row * module, module, module),
          paint,
        );
      }
    }
  }

  @override
  bool shouldRepaint(_QrPainter old) => !identical(old.code, code);
}
