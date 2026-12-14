import 'package:flutter/material.dart';
import 'package:material_3_expressive/material_3_expressive.dart';
import 'package:provider/provider.dart';

import '../../../../l10n/l10n.dart';
import '../../../../providers/auth_provider.dart';
import '../../../widgets/app_button.dart';
import 'auth_error_banner.dart';
import 'login_hero.dart';

/// Initial state of the sign-in page: hero + title + three reassurance notes
/// + the primary "Sign in" button.
///
/// Tapping it opens the in-app unified sign-in page (WebLoginScreen) via
/// [onSignIn]: the user signs in once on the official sign-in page, and the
/// full-track playback credential (sp_dc) and desktop authorization are both
/// completed automatically in the background, without jumping to the system
/// browser.
class LoginIntroView extends StatelessWidget {
  final VoidCallback onSignIn;

  const LoginIntroView({super.key, required this.onSignIn});

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colorScheme = theme.colorScheme;
    final failure = context.select<AuthProvider, AuthFailure?>(
      (a) => a.failure,
    );

    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const Center(child: LoginHero()),
        const SizedBox(height: 36),
        Text(
          context.l10n.loginTitle,
          textAlign: TextAlign.center,
          style: theme.textTheme.displaySmall?.copyWith(
            fontWeight: FontWeight.w600,
            letterSpacing: -1.2,
            height: 1.1,
          ),
        ),
        const SizedBox(height: 12),
        Text(
          context.l10n.loginSubtitle,
          textAlign: TextAlign.center,
          style: theme.textTheme.bodyLarge?.copyWith(
            color: colorScheme.onSurfaceVariant,
            height: 1.5,
          ),
        ),
        const SizedBox(height: 28),
        const _ReassuranceCard(),
        const SizedBox(height: 28),
        SizedBox(
          height: 60,
          child: AppButton.icon(
            size: M3EButtonSize.md,
            onPressed: onSignIn,
            icon: const Icon(Icons.login_rounded, size: 22),
            label: Text(context.l10n.accountSignIn),
          ),
        ),
        AuthErrorBanner(
          message: failure == null
              ? null
              : authFailureText(context.l10n, failure),
        ),
        const SizedBox(height: 20),
        Text(
          context.l10n.loginTermsNotice,
          textAlign: TextAlign.center,
          style: theme.textTheme.bodySmall?.copyWith(
            color: colorScheme.onSurfaceVariant.withAlpha(170),
          ),
        ),
      ],
    );
  }
}

/// The three reassurance notes, in one large-radius light tonal card (MD3E
/// container hierarchy).
class _ReassuranceCard extends StatelessWidget {
  const _ReassuranceCard();

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    return DecoratedBox(
      decoration: BoxDecoration(
        color: colorScheme.surfaceContainerHigh,
        borderRadius: BorderRadius.circular(28),
      ),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 14),
        child: Column(
          children: [
            _Point(
              icon: Icons.verified_user_rounded,
              text: context.l10n.loginPasswordPrivate,
            ),
            _Point(
              icon: Icons.account_circle_outlined,
              text: context.l10n.loginOfficialPage,
            ),
            _Point(
              icon: Icons.devices_rounded,
              text: context.l10n.loginRemoteDevices,
            ),
          ],
        ),
      ),
    );
  }
}

class _Point extends StatelessWidget {
  final IconData icon;
  final String text;

  const _Point({required this.icon, required this.text});

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colorScheme = theme.colorScheme;
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 6),
      child: Row(
        children: [
          Container(
            width: 34,
            height: 34,
            decoration: BoxDecoration(
              color: colorScheme.secondaryContainer,
              borderRadius: BorderRadius.circular(12),
            ),
            child: Icon(
              icon,
              size: 18,
              color: colorScheme.onSecondaryContainer,
            ),
          ),
          const SizedBox(width: 14),
          Expanded(
            child: Text(
              text,
              style: theme.textTheme.bodyMedium?.copyWith(
                fontWeight: FontWeight.w600,
              ),
            ),
          ),
        ],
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
