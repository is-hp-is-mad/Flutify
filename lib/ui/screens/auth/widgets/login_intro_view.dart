import 'dart:async';

import 'package:flutter/material.dart';
import 'package:material_3_expressive/material_3_expressive.dart';
import 'package:provider/provider.dart';

import '../../../../l10n/l10n.dart';
import '../../../../providers/auth_provider.dart';
import '../../../../services/auth/drm_capability_probe.dart';
import '../../../widgets/app_button.dart';
import 'auth_error_banner.dart';
import 'login_hero.dart';

/// Initial state of the sign-in page: hero + title + one card per way to sign
/// in.
///
/// Platforms with working WebView/DRM decryption (macOS, iOS, Windows with
/// WebView2, Android with Widevine, Linux with Chrome/Firefox) put Web API
/// first; platforms without it (HarmonyOS, Android devices lacking Widevine,
/// etc.) put Desktop API first so users immediately see the working playback
/// option.
///
/// The Desktop card is left out when that sign-in is not available. On a TV
/// the phone ([onPhoneSignIn]) and the Desktop card come first, side by side:
/// both are done on a phone, and typing with a remote is slow.
class LoginIntroView extends StatefulWidget {
  final VoidCallback? onPhoneSignIn;
  final VoidCallback onWebSignIn;
  final VoidCallback? onDesktopBrowser;
  final VoidCallback? onDesktopQr;

  /// Width of the page when two cards are side by side.
  static const double wideWidth = 860;

  /// Optional test override for whether Desktop API is prioritized first.
  @visibleForTesting
  final bool? preferDesktopOverride;

  const LoginIntroView({
    super.key,
    this.onPhoneSignIn,
    required this.onWebSignIn,
    this.onDesktopBrowser,
    this.onDesktopQr,
    this.preferDesktopOverride,
  });

  @override
  State<LoginIntroView> createState() => _LoginIntroViewState();
}

class _LoginIntroViewState extends State<LoginIntroView> {
  late bool _preferDesktop;

  @override
  void initState() {
    super.initState();
    _preferDesktop =
        widget.preferDesktopOverride ?? DrmCapabilityProbe.initialPreferDesktop;
    if (widget.preferDesktopOverride == null) {
      unawaited(
        DrmCapabilityProbe.preferDesktopLogin().then((prefer) {
          if (mounted && prefer != _preferDesktop) {
            setState(() => _preferDesktop = prefer);
          }
        }),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colorScheme = theme.colorScheme;
    final l10n = context.l10n;
    final failure = context.select<AuthProvider, AuthFailure?>(
      (a) => a.failure,
    );
    final desktop =
        widget.onDesktopBrowser != null || widget.onDesktopQr != null;
    final desktopFirst = desktop && _preferDesktop;
    final phone = widget.onPhoneSignIn != null;

    final webCard = _MethodCard(
      icon: Icons.language_rounded,
      title: l10n.loginWebTitle,
      description: _preferDesktop
          ? l10n.loginWebDescriptionNoDrm
          : l10n.loginWebDescription,
      actions: [
        if (desktopFirst || phone)
          AppButton.outlined(
            size: M3EButtonSize.md,
            onPressed: widget.onWebSignIn,
            child: Text(l10n.accountSignIn),
          )
        else
          AppButton.icon(
            size: M3EButtonSize.md,
            onPressed: widget.onWebSignIn,
            icon: const Icon(Icons.login_rounded, size: 20),
            label: Text(l10n.accountSignIn),
          ),
      ],
    );

    Widget desktopButton(VoidCallback? onPressed, String label, bool filled) =>
        filled
        ? AppButton.filled(
            size: M3EButtonSize.md,
            onPressed: onPressed,
            child: Text(label),
          )
        : AppButton.outlined(
            size: M3EButtonSize.md,
            onPressed: onPressed,
            child: Text(label),
          );
    final browserButton = widget.onDesktopBrowser == null
        ? null
        : desktopButton(
            widget.onDesktopBrowser,
            l10n.loginDesktopBrowser,
            desktopFirst && !phone,
          );
    final qrButton = widget.onDesktopQr == null
        ? null
        : desktopButton(
            widget.onDesktopQr,
            phone ? l10n.tvLoginDesktopPair : l10n.loginDesktopQr,
            phone || (desktopFirst && browserButton == null),
          );
    final desktopCard = desktop
        ? _MethodCard(
            icon: Icons.computer_rounded,
            title: l10n.loginDesktopTitle,
            description: l10n.loginDesktopDescription,
            // A TV rarely has a browser: the code for the phone goes first
            actions: [
              if (phone) ...[
                ?qrButton,
                ?browserButton,
              ] else ...[
                ?browserButton,
                ?qrButton,
              ],
            ],
          )
        : null;

    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Center(child: LoginHero(size: phone ? 72 : 132)),
        SizedBox(height: phone ? 12 : 24),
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
        if (phone) ...[
          _PhoneAndDesktop(
            phone: _MethodCard(
              icon: Icons.phone_android_rounded,
              title: l10n.tvLoginTitle,
              description: l10n.tvLoginDescription,
              actions: [
                AppButton.icon(
                  size: M3EButtonSize.md,
                  onPressed: widget.onPhoneSignIn,
                  icon: const Icon(Icons.qr_code_rounded, size: 20),
                  label: Text(l10n.tvLoginAction),
                ),
              ],
            ),
            desktop: desktopCard,
          ),
          const SizedBox(height: 14),
          webCard,
        ] else if (desktopFirst) ...[
          desktopCard!,
          const SizedBox(height: 14),
          webCard,
        ] else ...[
          webCard,
          if (desktopCard != null) ...[const SizedBox(height: 14), desktopCard],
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

/// The two cards side by side and equally high, or one below the other where
/// there is no room for that.
class _PhoneAndDesktop extends StatelessWidget {
  final Widget phone;
  final Widget? desktop;

  const _PhoneAndDesktop({required this.phone, required this.desktop});

  @override
  Widget build(BuildContext context) {
    final desktop = this.desktop;
    if (desktop == null) return phone;
    return LayoutBuilder(
      builder: (context, box) => box.maxWidth < 640
          ? Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [phone, const SizedBox(height: 14), desktop],
            )
          : IntrinsicHeight(
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Expanded(child: phone),
                  const SizedBox(width: 14),
                  Expanded(child: desktop),
                ],
              ),
            ),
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
          // The buttons line up with those of a higher card beside this one
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Column(
              mainAxisSize: MainAxisSize.min,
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
              ],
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
