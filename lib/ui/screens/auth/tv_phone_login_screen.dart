import 'dart:async';

import 'package:flutter/material.dart';

import '../../../core/utils/qr_code.dart';
import '../../../l10n/l10n.dart';
import '../../../services/tv_sign_in/tv_sign_in_host.dart';
import '../../tv/pages/tv_login_page.dart';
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
    unawaited(_host?.close());
    setState(() {
      _host = null;
      _qr = null;
      _busy = true;
      _error = null;
    });
    unawaited(_wait());
  }

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    return TvQrSignIn(
      title: l10n.tvLoginTitle,
      busy: _busy,
      qr: _qr,
      steps: [
        l10n.tvLoginStepScan,
        l10n.tvLoginStepOpen,
        l10n.tvLoginStepConfirm,
      ],
      code: _host?.link.cipher.code ?? '',
      codeKey: const ValueKey('tv-login-code'),
      note: l10n.tvLoginNeeds,
      error: _error,
      onRetry: _retry,
    );
  }
}
