import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../../../l10n/l10n.dart';
import '../../../../providers/auth_provider.dart';
import '../../../../services/auth/playplay_desktop_auth_service.dart';

/// The switch is the user's preference. This line follows the actual grant.
class DesktopPlaybackStatusLine extends StatelessWidget {
  const DesktopPlaybackStatusLine({super.key});

  @override
  Widget build(BuildContext context) {
    final auth = context.read<PlayPlayDesktopAuthService?>();
    if (auth == null) return const SizedBox.shrink();
    final session = context.watch<AuthProvider?>();
    final l10n = context.l10n;
    final theme = Theme.of(context);
    final dark = theme.brightness == Brightness.dark;
    final green = dark ? Colors.greenAccent.shade100 : Colors.green.shade800;
    final amber = dark ? Colors.amber.shade300 : const Color(0xFF914000);
    final blue = dark ? Colors.lightBlue.shade200 : Colors.blue.shade800;
    final muted = theme.colorScheme.onSurfaceVariant;
    return ListenableBuilder(
      listenable: auth.statusChanges,
      builder: (context, _) {
        final (icon, color, label) = switch (auth.playbackStatus) {
          DesktopPlaybackStatus.disabled => (
            Icons.pause_circle_outline_rounded,
            muted,
            l10n.desktopPlaybackDisabled,
          ),
          _ when session?.sessionExpired == true => (
            Icons.lock_clock_outlined,
            amber,
            l10n.authSessionExpiredTitle,
          ),
          DesktopPlaybackStatus.signedOut => (
            Icons.person_outline_rounded,
            muted,
            l10n.desktopPlaybackSignedOut,
          ),
          DesktopPlaybackStatus.active => (
            Icons.check_circle_rounded,
            green,
            l10n.desktopPlaybackActive,
          ),
          DesktopPlaybackStatus.webFallback => (
            Icons.warning_amber_rounded,
            amber,
            l10n.desktopPlaybackFallback,
          ),
          DesktopPlaybackStatus.webWithoutGrant => (
            Icons.info_outline_rounded,
            amber,
            l10n.desktopPlaybackWeb,
          ),
          DesktopPlaybackStatus.needsPlaybackGrant => (
            Icons.qr_code_rounded,
            amber,
            l10n.desktopPlaybackNeedsGrant,
          ),
          DesktopPlaybackStatus.authorizing => (
            Icons.sync_rounded,
            blue,
            auth.fellBackToWeb
                ? l10n.desktopPlaybackReauthorizing
                : l10n.desktopPlaybackAuthorizing,
          ),
          DesktopPlaybackStatus.refreshing => (
            Icons.sync_rounded,
            blue,
            l10n.desktopPlaybackRefreshing,
          ),
        };
        return Semantics(
          liveRegion: true,
          child: Padding(
            padding: const EdgeInsets.fromLTRB(16, 0, 16, 12),
            child: Row(
              children: [
                Icon(icon, size: 17, color: color),
                const SizedBox(width: 6),
                Expanded(
                  child: Text(
                    label,
                    style: theme.textTheme.labelLarge?.copyWith(color: color),
                  ),
                ),
              ],
            ),
          ),
        );
      },
    );
  }
}
