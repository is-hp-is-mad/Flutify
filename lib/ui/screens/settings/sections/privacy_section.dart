import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../../../core/utils/byte_size.dart';
import '../../../../l10n/l10n.dart';
import '../../../../providers/spotify_provider.dart';
import '../../../widgets/toast/app_toast.dart';
import '../widgets/settings_section.dart';

/// Privacy: clear search history, clear the lyrics cache.
///
/// Both affect only this device; each is greyed out and not tappable when there
/// is nothing to clear. A SnackBar briefly confirms after clearing.
class PrivacySection extends StatelessWidget {
  const PrivacySection({super.key});

  void _done(BuildContext context) {
    AppToast.show(
      context,
      context.l10n.settingsCleared,
      icon: Icons.delete_sweep_rounded,
      tone: ToastTone.success,
    );
  }

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final spotify = context.read<SpotifyProvider>();
    final (
      searchCount,
      lyricsCount,
      hasPins,
    ) = context.select<SpotifyProvider, (int, int, bool)>(
      (p) =>
          (p.recentSearches.length, p.cachedLyricsCount, p.hasLyricsSourcePins),
    );

    return SettingsSection(
      title: l10n.settingsPrivacySection,
      children: [
        _ActionTile(
          title: l10n.settingsClearSearchHistory,
          subtitle: searchCount == 0
              ? l10n.settingsSearchHistoryEmpty
              : l10n.settingsSearchHistoryCount(searchCount),
          icon: Icons.manage_search_rounded,
          onTap: searchCount == 0
              ? null
              : () {
                  spotify.clearRecentSearches();
                  _done(context);
                },
        ),
        _ActionTile(
          title: l10n.settingsClearLyricsCache,
          subtitle: lyricsCount == 0
              ? l10n.settingsClearLyricsCacheSubtitle
              : l10n.settingsClearLyricsCacheCount(lyricsCount),
          icon: Icons.lyrics_outlined,
          // Can also be cleared when only chosen lyrics sources remain
          onTap: lyricsCount == 0 && !hasPins
              ? null
              : () async {
                  try {
                    final result = await spotify.clearLyricsCache();
                    if (!context.mounted) return;
                    if (result.failed > 0) {
                      AppToast.show(
                        context,
                        l10n.settingsCacheCleared(
                          ByteSize.format(result.bytes),
                          result.deferred,
                          result.failed,
                        ),
                        tone: ToastTone.error,
                      );
                    } else {
                      _done(context);
                    }
                  } catch (_) {
                    if (context.mounted) {
                      AppToast.show(
                        context,
                        l10n.settingsCacheLocationInvalid,
                        tone: ToastTone.error,
                      );
                    }
                  }
                },
        ),
      ],
    );
  }
}

/// A one-off action row: the whole row is semi-transparent when unavailable.
class _ActionTile extends StatelessWidget {
  final String title;
  final String subtitle;
  final IconData icon;
  final VoidCallback? onTap;

  const _ActionTile({
    required this.title,
    required this.subtitle,
    required this.icon,
    this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    return Opacity(
      opacity: onTap == null ? 0.45 : 1,
      child: SettingsTile(
        title: title,
        subtitle: subtitle,
        trailing: Icon(
          icon,
          color: Theme.of(context).colorScheme.onSurfaceVariant,
        ),
        onTap: onTap,
      ),
    );
  }
}
