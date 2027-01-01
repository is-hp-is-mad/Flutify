import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../../l10n/l10n.dart';
import '../../../services/auth/web_token_service.dart';
import '../../../services/tv_sign_in/tv_sign_in_link.dart';
import '../../../services/tv_sign_in/tv_sign_in_sender.dart';
import '../../widgets/flutify_dialog.dart';
import '../../widgets/toast/app_toast.dart';

/// On the phone that scanned a TV's QR code: asks first, then sends this
/// phone's Web sign-in to the TV.
Future<void> shareSignInWithTv(BuildContext context, TvSignInLink link) async {
  final l10n = context.l10n;
  final messenger = ScaffoldMessenger.maybeOf(context);
  final tokens = context.read<WebTokenService?>();
  if (tokens == null || !tokens.hasSpDc) {
    AppToast.showOn(
      messenger,
      l10n.tvLoginNeedsWeb,
      tone: ToastTone.warning,
      maxLines: 3,
    );
    return;
  }
  final confirmed = await showConfirmDialog(
    context,
    icon: const Icon(Icons.tv_rounded),
    title: l10n.tvLoginConfirmTitle,
    message: l10n.tvLoginConfirmMessage(link.cipher.code, link.host.address),
    confirmLabel: l10n.tvLoginConfirmAction,
  );
  if (!confirmed || !tokens.hasSpDc) return;
  try {
    await sendTvSignIn(link, tokens.spDc);
    AppToast.showOn(
      messenger,
      l10n.tvLoginSent,
      icon: Icons.tv_rounded,
      tone: ToastTone.success,
    );
  } catch (e) {
    debugPrint('[TV] 登录没发到电视: $e');
    AppToast.showOn(
      messenger,
      l10n.tvLoginNotSent,
      tone: ToastTone.error,
      maxLines: 4,
    );
  }
}
