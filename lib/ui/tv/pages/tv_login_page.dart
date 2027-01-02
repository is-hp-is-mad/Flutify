import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../../core/utils/qr_code.dart';
import '../../../l10n/l10n.dart';
import '../../../providers/auth_provider.dart';
import '../../screens/auth/widgets/auth_error_banner.dart';
import '../../screens/auth/widgets/flutify_mark.dart';
import '../../screens/auth/widgets/login_intro_view.dart';
import '../tv_actions.dart';
import '../tv_controls.dart';
import '../tv_screen.dart';

/// The sign-in page of a TV. The two ways that need nothing typed are next to
/// each other, the ones that open a web page on the TV below them.
class TvLoginView extends StatelessWidget {
  final VoidCallback onPhone;

  /// Null where signing in with the Desktop API isn't available.
  final VoidCallback? onDesktopPair;
  final VoidCallback? onDesktopBrowser;
  final VoidCallback onWeb;

  const TvLoginView({
    super.key,
    required this.onPhone,
    required this.onDesktopPair,
    required this.onDesktopBrowser,
    required this.onWeb,
  });

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final colors = Theme.of(context).colorScheme;
    final failure = context.select<AuthProvider, AuthFailure?>(
      (a) => a.failure,
    );
    return TvScreen(
      inRows: true,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(
          TvMetrics.side,
          TvMetrics.top + 6,
          TvMetrics.side,
          TvMetrics.bottom,
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                const FlutifyMark(size: 46, glow: false),
                const SizedBox(width: 18),
                Expanded(child: TvTitle(l10n.loginTitle)),
              ],
            ),
            if (failure != null)
              AuthErrorBanner(message: authFailureText(l10n, failure)),
            const SizedBox(height: 22),
            Expanded(
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Expanded(
                    child: _Way(
                      column: 0,
                      priority: 10,
                      icon: Icons.phone_android_rounded,
                      title: l10n.tvLoginTitle,
                      description: l10n.tvLoginDescription,
                      action: l10n.tvLoginAction,
                      onPressed: onPhone,
                    ),
                  ),
                  if (onDesktopPair case final pair?) ...[
                    const SizedBox(width: 24),
                    Expanded(
                      child: _Way(
                        column: 1,
                        icon: Icons.computer_rounded,
                        title: l10n.loginDesktopTitle,
                        description: l10n.loginDesktopDescription,
                        action: l10n.tvLoginDesktopPair,
                        onPressed: pair,
                      ),
                    ),
                  ],
                ],
              ),
            ),
            const SizedBox(height: 18),
            Row(
              children: [
                TvButtons(
                  row: 1,
                  buttons: [
                    TvButton(
                      icon: Icons.language_rounded,
                      label: l10n.tvLoginWebHere,
                      onPressed: onWeb,
                    ),
                  ],
                ),
                if (onDesktopBrowser case final browser?) ...[
                  const SizedBox(width: 12),
                  TvButtons(
                    column: 1,
                    row: 1,
                    buttons: [
                      TvButton(
                        icon: Icons.open_in_browser_rounded,
                        label: l10n.tvLoginDesktopHere,
                        onPressed: browser,
                      ),
                    ],
                  ),
                ],
              ],
            ),
            const SizedBox(height: 12),
            Text(
              '${l10n.loginPasswordPrivate} · ${l10n.loginTermsNotice}',
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                fontSize: 13,
                height: 1.35,
                color: colors.onSurfaceVariant,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _Way extends StatelessWidget {
  final int column;
  final int priority;
  final IconData icon;
  final String title;
  final String description;
  final String action;
  final VoidCallback onPressed;

  const _Way({
    required this.column,
    this.priority = 5,
    required this.icon,
    required this.title,
    required this.description,
    required this.action,
    required this.onPressed,
  });

  @override
  Widget build(BuildContext context) => TvZone(
    column: column,
    priority: priority,
    onMove: (_, {required held}) => false,
    onOk: onPressed,
    builder: (context, focused) {
      final colors = Theme.of(context).colorScheme;
      final ink = TvLook.ink(context, selected: focused);
      return GestureDetector(
        onTap: onPressed,
        child: AnimatedContainer(
          duration: TvLook.time,
          padding: const EdgeInsets.fromLTRB(26, 22, 26, 20),
          decoration: BoxDecoration(
            color: TvLook.fill(context, selected: focused),
            borderRadius: BorderRadius.circular(20),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Icon(icon, size: 44, color: ink),
              const SizedBox(height: 14),
              Text(
                title,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  fontSize: 23,
                  height: 1.25,
                  fontWeight: FontWeight.w700,
                  color: ink,
                ),
              ),
              const SizedBox(height: 8),
              Expanded(
                child: Text(
                  description,
                  overflow: TextOverflow.fade,
                  style: TextStyle(
                    fontSize: 16,
                    height: 1.4,
                    color: TvLook.faintInk(context, selected: focused),
                  ),
                ),
              ),
              const SizedBox(height: 10),
              Row(
                children: [
                  Icon(
                    Icons.qr_code_rounded,
                    size: 24,
                    color: focused ? ink : colors.primary,
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Text(
                      action,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontSize: 18,
                        fontWeight: FontWeight.w700,
                        color: focused ? ink : colors.primary,
                      ),
                    ),
                  ),
                ],
              ),
            ],
          ),
        ),
      );
    },
  );
}

/// Waiting for the phone: a code to scan, what to do with it, and a short
/// code to compare or to type in there.
class TvQrSignIn extends StatelessWidget {
  final String title;
  final bool busy;
  final QrCode? qr;
  final List<String> steps;
  final String code;
  final Key? codeKey;
  final String note;
  final String? error;
  final VoidCallback onRetry;

  const TvQrSignIn({
    super.key,
    required this.title,
    required this.busy,
    this.qr,
    this.steps = const [],
    this.code = '',
    this.codeKey,
    this.note = '',
    this.error,
    required this.onRetry,
  });

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final colors = Theme.of(context).colorScheme;
    final failed = error != null;
    final Widget content;
    if (busy) {
      content = const TvMessage.loading();
    } else if (failed || qr == null) {
      content = TvMessage(
        icon: Icons.qr_code_2_rounded,
        title: error ?? l10n.tvLoginNoNetwork,
        column: 0,
        buttons: [
          TvButton(
            icon: Icons.refresh_rounded,
            label: l10n.commonRetry,
            onPressed: onRetry,
          ),
          TvButton(
            icon: Icons.arrow_back_rounded,
            label: l10n.commonCancel,
            onPressed: () => Navigator.of(context).pop(false),
          ),
        ],
      );
    } else {
      content = Row(
        children: [
          TvQrCode(code: qr!, size: 300),
          const SizedBox(width: 48),
          Expanded(
            child: Column(
              mainAxisAlignment: MainAxisAlignment.center,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                TvTitle(title, size: 26, maxLines: 2),
                const SizedBox(height: 14),
                for (final (i, step) in steps.indexed)
                  Padding(
                    padding: const EdgeInsets.only(bottom: 8),
                    child: Text(
                      '${i + 1}. $step',
                      style: TextStyle(
                        fontSize: 18,
                        height: 1.4,
                        color: colors.onSurface,
                      ),
                    ),
                  ),
                if (code.isNotEmpty)
                  Padding(
                    padding: const EdgeInsets.symmetric(vertical: 6),
                    child: FittedBox(
                      fit: BoxFit.scaleDown,
                      child: Text(
                        code,
                        key: codeKey,
                        style: TextStyle(
                          fontSize: 50,
                          height: 1.2,
                          fontWeight: FontWeight.w700,
                          letterSpacing: 8,
                          color: colors.primary,
                        ),
                      ),
                    ),
                  ),
                if (note.isNotEmpty)
                  Text(
                    note,
                    style: TextStyle(
                      fontSize: 15,
                      height: 1.45,
                      color: colors.onSurfaceVariant,
                    ),
                  ),
                const SizedBox(height: 18),
                TvButtons(
                  buttons: [
                    TvButton(
                      icon: Icons.arrow_back_rounded,
                      label: l10n.commonCancel,
                      onPressed: () => Navigator.of(context).pop(false),
                    ),
                    TvButton(
                      icon: Icons.refresh_rounded,
                      label: l10n.tvLoginNewCode,
                      onPressed: onRetry,
                    ),
                  ],
                ),
              ],
            ),
          ),
        ],
      );
    }
    return TvScreen(
      child: Padding(
        padding: const EdgeInsets.symmetric(
          horizontal: TvMetrics.side,
          vertical: TvMetrics.top,
        ),
        child: content,
      ),
    );
  }
}
