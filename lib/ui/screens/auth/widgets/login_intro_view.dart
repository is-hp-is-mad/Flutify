import 'package:flutter/material.dart';
import 'package:material_3_expressive/material_3_expressive.dart';
import 'package:provider/provider.dart';

import '../../../../core/platform/flutify_platform.dart';
import '../../../../l10n/l10n.dart';
import '../../../../providers/auth_provider.dart';
import '../../../widgets/app_button.dart';
import 'auth_error_banner.dart';
import 'login_hero.dart';

/// Initial state of the sign-in page: hero + title + one card per way to sign
/// in.
///
/// - Web API ([onWebSignIn]): the in-app web sign-in page. Songs play on this
///   device.
/// - Desktop API ([onDesktopBrowser] / [onDesktopQr]): OAuth in the browser or
///   a QR code, with no Web sign-in. Songs protected by Widevine can't play on
///   this device, and the card says so before the user picks it.
///
/// The Desktop card is left out when that sign-in is not available.
class LoginIntroView extends StatelessWidget {
  final VoidCallback onWebSignIn;
  final VoidCallback? onDesktopBrowser;
  final VoidCallback? onDesktopQr;

  const LoginIntroView({
    super.key,
    required this.onWebSignIn,
    this.onDesktopBrowser,
    this.onDesktopQr,
  });

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colorScheme = theme.colorScheme;
    final l10n = context.l10n;
    final failure = context.select<AuthProvider, AuthFailure?>(
      (a) => a.failure,
    );
    final desktop = onDesktopBrowser != null || onDesktopQr != null;

    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const Center(child: LoginHero(size: 132)),
        const SizedBox(height: 24),
        Text(
          l10n.loginTitle,
          textAlign: TextAlign.center,
          style: theme.textTheme.displaySmall?.copyWith(
            fontWeight: FontWeight.w600,
            letterSpacing: -1.2,
            height: 1.1,
          ),
        ),
        const SizedBox(height: 10),
        Text(
          desktop ? l10n.loginChooseSubtitle : l10n.loginSubtitle,
          textAlign: TextAlign.center,
          style: theme.textTheme.bodyLarge?.copyWith(
            color: colorScheme.onSurfaceVariant,
            height: 1.5,
          ),
        ),
        const SizedBox(height: 24),
        _MethodCard(
          icon: Icons.language_rounded,
          title: l10n.loginWebTitle,
          description: FlutifyPlatform.supportsEmbeddedDrm
              ? l10n.loginWebDescription
              : l10n.loginWebDescriptionNoDrm,
          actions: [
            AppButton.icon(
              size: M3EButtonSize.md,
              onPressed: onWebSignIn,
              icon: const Icon(Icons.login_rounded, size: 20),
              label: Text(l10n.accountSignIn),
            ),
          ],
        ),
        if (desktop) ...[
          const SizedBox(height: 14),
          _MethodCard(
            icon: Icons.computer_rounded,
            title: l10n.loginDesktopTitle,
            description: l10n.loginDesktopDescription,
            actions: [
              if (onDesktopBrowser != null)
                AppButton.outlined(
                  size: M3EButtonSize.md,
                  onPressed: onDesktopBrowser,
                  child: Text(l10n.loginDesktopBrowser),
                ),
              if (onDesktopQr != null)
                AppButton.outlined(
                  size: M3EButtonSize.md,
                  onPressed: onDesktopQr,
                  child: Text(l10n.loginDesktopQr),
                ),
            ],
          ),
        ],
        AuthErrorBanner(
          message: failure == null ? null : authFailureText(l10n, failure),
        ),
        const SizedBox(height: 20),
        Text(
          '${l10n.loginPasswordPrivate}\n${l10n.loginTermsNotice}',
          textAlign: TextAlign.center,
          style: theme.textTheme.bodySmall?.copyWith(
            color: colorScheme.onSurfaceVariant.withAlpha(170),
            height: 1.6,
          ),
        ),
      ],
    );
  }
}

/// One way to sign in: what it is, what it gives, and its buttons.
class _MethodCard extends StatelessWidget {
  final IconData icon;
  final String title;
  final String description;
  final List<Widget> actions;

  const _MethodCard({
    required this.icon,
    required this.title,
    required this.description,
    required this.actions,
  });

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colorScheme = theme.colorScheme;
    return DecoratedBox(
      decoration: BoxDecoration(
        color: colorScheme.surfaceContainerHigh,
        borderRadius: BorderRadius.circular(28),
      ),
      child: Padding(
        padding: const EdgeInsets.all(20),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              children: [
                Container(
                  width: 40,
                  height: 40,
                  decoration: BoxDecoration(
                    color: colorScheme.secondaryContainer,
                    borderRadius: BorderRadius.circular(14),
                  ),
                  child: Icon(
                    icon,
                    size: 22,
                    color: colorScheme.onSecondaryContainer,
                  ),
                ),
                const SizedBox(width: 14),
                Expanded(
                  child: Text(
                    title,
                    style: theme.textTheme.titleLarge?.copyWith(
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 12),
            Text(
              description,
              style: theme.textTheme.bodyMedium?.copyWith(
                color: colorScheme.onSurfaceVariant,
                height: 1.5,
              ),
            ),
            const SizedBox(height: 16),
            Row(
              children: [
                for (final (i, action) in actions.indexed) ...[
                  if (i > 0) const SizedBox(width: 10),
                  Expanded(child: action),
                ],
              ],
            ),
          ],
        ),
      ),
    );
  }
}

/// Localized messages for sign-in failure reasons.
String authFailureText(AppLocalizations l10n, AuthFailure failure) =>
    switch (failure.kind) {
      AuthFailureKind.sessionInvalidated => l10n.authErrorSessionInvalidated,
      AuthFailureKind.sessionExpired => l10n.authErrorSessionExpired,
      AuthFailureKind.network => l10n.authErrorNetwork,
      AuthFailureKind.message => failure.detail,
      AuthFailureKind.failed => l10n.authErrorFailed(failure.detail),
    };
