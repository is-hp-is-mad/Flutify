import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../../../core/platform/tv_mode.dart';
import '../../../../l10n/l10n.dart';
import '../../../../models/playback_state.dart' show SpotifyRepeatMode;
import '../../../../providers/auth_provider.dart';
import '../../../../providers/playback_provider.dart';
import '../../../../providers/preferences_provider.dart';
import '../../../../services/auth/playplay_desktop_auth_service.dart';
import '../../../widgets/app_button.dart';
import '../../../widgets/app_modal.dart';
import '../../../widgets/flutify_dialog.dart';
import '../../auth/desktop_oauth_screen.dart';
import '../../auth/desktop_qr_login_screen.dart';
import '../widgets/settings_menu_field.dart';
import '../widgets/settings_section.dart';
import '../widgets/settings_slider_tile.dart';
import 'desktop_diagnostics_tile.dart';
import 'desktop_playback_status_line.dart';

/// Playback: auto-pause after several tracks in a row fail to play (on by
/// default), smart previous, volume normalization, overall gain, crossfade
/// between tracks.
///
/// All of these apply only to local playback; when controlling another device
/// (Spotify Connect), that device's own settings decide.
class PlaybackSection extends StatelessWidget {
  const PlaybackSection({super.key});

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final playback = context.read<PlaybackProvider>();
    final preferences = context.read<PreferencesProvider>();
    final canvasEnabled = context.select<PreferencesProvider, bool>(
      (p) => p.prefs.canvasEnabled,
    );
    final appleMusicArtistMedia = context.select<PreferencesProvider, bool>(
      (p) => p.prefs.appleMusicArtistMedia,
    );
    final useDesktopPlayPlayApi = context.select<PreferencesProvider, bool>(
      (p) => p.prefs.useDesktopPlayPlayApi,
    );
    // Playback then follows the login itself: nothing to turn on or authorize
    final desktopSession = context.select<AuthProvider?, bool>(
      (a) => a?.isDesktopSession ?? false,
    );
    final debugSaveDesktopOgg = context.select<PreferencesProvider, bool>(
      (p) => p.prefs.debugSaveDesktopOgg,
    );
    final isZh = Localizations.localeOf(context).languageCode == 'zh';
    final (
      autoplay,
      pauseAfterFailures,
      smartPrevious,
      normalize,
      gainEnabled,
      gainDb,
      fadeSeconds,
    ) = context
        .select<PlaybackProvider, (bool, bool, bool, bool, bool, int, int)>(
          (p) => (
            p.autoplay,
            p.pauseAfterFailures,
            p.smartPrevious,
            p.normalizeVolume,
            p.volumeGainEnabled,
            p.volumeGainDb,
            p.fadeSeconds,
          ),
        );

    return SettingsSection(
      title: l10n.settingsPlaybackSection,
      children: [
        if (desktopSession)
          SettingsTile(
            title: l10n.accountModeDesktop,
            subtitle: l10n.accountModeDesktopPlayback,
          )
        else
          Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              SettingsSwitchTile(
                title: isZh
                    ? '使用 Desktop API (PlayPlay v5) 播放'
                    : 'Use Desktop API (PlayPlay v5) playback',
                subtitle: isZh
                    ? '默认使用 WebView (EME) 播放。开启后绕过 WebView2/Widevine，使用本机纯 Rust 解密 Ogg 原生播放（存在封号风险）。开启后会沿用当前 Web 登录请求 Desktop 授权，用于曲库和歌单等接口。'
                    : 'Defaults to WebView (EME). When enabled, bypasses WebView2/Widevine with native Rust PlayPlay v5 Ogg decryption (account ban risk). Uses your Web session to request Desktop access for the catalog and playlists.',
                value: useDesktopPlayPlayApi,
                onChanged: (v) async {
                  if (!v) {
                    preferences.update(
                      preferences.prefs.copyWith(useDesktopPlayPlayApi: false),
                    );
                    return;
                  }
                  final confirmed = await _DesktopApiRiskDialog.show(
                    context,
                    isZh: isZh,
                  );
                  if (confirmed == true && context.mounted) {
                    preferences.update(
                      preferences.prefs.copyWith(useDesktopPlayPlayApi: true),
                    );
                    await DesktopOAuthScreen.authorizeIfNeeded(
                      context,
                      userInitiated: true,
                    );
                  }
                },
              ),
              DesktopPlaybackStatusLine(key: ValueKey(useDesktopPlayPlayApi)),
              if (useDesktopPlayPlayApi) _DesktopQrTile(isZh: isZh),
            ],
          ),
        DesktopDiagnosticsTile(key: ValueKey(useDesktopPlayPlayApi)),
        if (useDesktopPlayPlayApi)
          SettingsSwitchTile(
            title: isZh
                ? '调试保存 Desktop API 音频 (.ogg)'
                : 'Debug: save Desktop API audio (.ogg)',
            subtitle: isZh
                ? '播放时将解密后的 Ogg 音频额外保存到调试目录（Android: Download/Flutify/debug_ogg，桌面端: 缓存目录/debug_ogg）供排查问题。'
                : 'Saves decrypted Desktop API Ogg audio to a debug folder (Android: Download/Flutify/debug_ogg, desktop: <cache>/debug_ogg) for troubleshooting.',
            value: debugSaveDesktopOgg,
            onChanged: (v) => preferences.update(
              preferences.prefs.copyWith(debugSaveDesktopOgg: v),
            ),
          ),
        SettingsSwitchTile(
          title: l10n.settingsCanvas,
          subtitle: l10n.settingsCanvasSubtitle,
          value: canvasEnabled,
          onChanged: (v) =>
              preferences.update(preferences.prefs.copyWith(canvasEnabled: v)),
        ),
        if (!TvMode.isActive)
          SettingsSwitchTile(
            title: l10n.settingsAppleMusicArtist,
            subtitle: l10n.settingsAppleMusicArtistSubtitle,
            value: appleMusicArtistMedia,
            onChanged: (v) => preferences.update(
              preferences.prefs.copyWith(appleMusicArtistMedia: v),
            ),
          ),
        const DefaultRepeatTile(),
        SettingsSwitchTile(
          title: l10n.settingsAutoplay,
          subtitle: l10n.settingsAutoplaySubtitle,
          value: autoplay,
          onChanged: playback.setAutoplay,
        ),
        SettingsSwitchTile(
          title: l10n.settingsSmartPrevious,
          subtitle: l10n.settingsSmartPreviousSubtitle,
          value: smartPrevious,
          onChanged: playback.setSmartPrevious,
        ),
        SettingsSwitchTile(
          title: l10n.settingsPauseAfterFailures,
          subtitle: l10n.settingsPauseAfterFailuresSubtitle(
            PlaybackProvider.failureLimit,
          ),
          value: pauseAfterFailures,
          onChanged: playback.setPauseAfterFailures,
        ),
        SettingsSwitchTile(
          title: l10n.settingsNormalize,
          subtitle: l10n.settingsNormalizeSubtitle,
          value: normalize,
          onChanged: playback.setNormalizeVolume,
        ),
        SettingsSwitchTile(
          title: l10n.settingsVolumeGain,
          subtitle: l10n.settingsVolumeGainSubtitle,
          value: gainEnabled,
          onChanged: playback.setVolumeGainEnabled,
        ),
        if (gainEnabled)
          SettingsSliderTile(
            title: l10n.settingsVolumeGainAmount,
            value: gainDb.toDouble(),
            min: PlaybackProvider.minVolumeGainDb.toDouble(),
            max: PlaybackProvider.maxVolumeGainDb.toDouble(),
            divisions:
                PlaybackProvider.maxVolumeGainDb -
                PlaybackProvider.minVolumeGainDb,
            labelOf: (v) => l10n.settingsDecibels(_signedDb(v.round())),
            // Heard while dragging, so the level can be picked by ear
            onPreview: (v) {
              if (v != null) {
                playback.setVolumeGainDb(v.round(), persist: false);
              }
            },
            onChanged: (v) => playback.setVolumeGainDb(v.round()),
          ),
        SettingsSliderTile(
          title: l10n.settingsFade,
          subtitle: l10n.settingsFadeSubtitle,
          value: fadeSeconds.toDouble(),
          max: PlaybackProvider.maxFadeSeconds.toDouble(),
          divisions: PlaybackProvider.maxFadeSeconds,
          labelOf: (v) => v.round() == 0
              ? l10n.settingsOff
              : l10n.settingsSeconds(v.round()),
          onChanged: (v) => playback.setFadeSeconds(v.round()),
        ),
      ],
    );
  }
}

/// Minus sign instead of a hyphen, as wide as a digit, so the label doesn't
/// shift while dragging.
String _signedDb(int db) => db < 0 ? '\u2212${-db}' : '$db';

/// "Default repeat mode": shared by the settings page and onboarding.
class DefaultRepeatTile extends StatelessWidget {
  const DefaultRepeatTile({super.key});

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final playback = context.read<PlaybackProvider>();
    final preferences = context.read<PreferencesProvider>();
    final defaultRepeat = context
        .select<PreferencesProvider, SpotifyRepeatMode>(
          (p) => p.prefs.defaultRepeatMode,
        );
    return SettingsTile(
      title: l10n.settingsDefaultRepeat,
      subtitle: l10n.settingsDefaultRepeatSubtitle,
      below: SettingsMenuField<SpotifyRepeatMode>(
        semanticLabel: l10n.settingsDefaultRepeat,
        icon: Icons.repeat_rounded,
        value: defaultRepeat,
        options: [
          SettingsMenuOption(
            value: SpotifyRepeatMode.off,
            label: l10n.settingsRepeatOff,
          ),
          SettingsMenuOption(
            value: SpotifyRepeatMode.context,
            label: l10n.settingsRepeatList,
          ),
          SettingsMenuOption(
            value: SpotifyRepeatMode.track,
            label: l10n.settingsRepeatTrack,
          ),
        ],
        // Besides saving it, hand it to the player right away: the player is
        // what actually holds the repeat mode. Otherwise the user wouldn't see
        // the effect of their choice in settings until the next launch (or even
        // the next playlist).
        onChanged: (v) {
          preferences.update(preferences.prefs.copyWith(defaultRepeatMode: v));
          playback.updateDefaultRepeatMode(v);
        },
      ),
    );
  }
}

/// Authorizes Desktop API playback for the Web login. Gone once that is done,
/// back when the authorization is lost.
class _DesktopQrTile extends StatelessWidget {
  final bool isZh;

  const _DesktopQrTile({required this.isZh});

  @override
  Widget build(BuildContext context) {
    final auth = context.read<PlayPlayDesktopAuthService?>();
    if (auth == null) return const SizedBox.shrink();
    return ListenableBuilder(
      listenable: auth.statusChanges,
      builder: (context, _) => auth.hasDesktopCredentials
          ? const SizedBox.shrink()
          : SettingsTile(
              title: isZh
                  ? 'Spotify Desktop 扫码授权'
                  : 'Spotify Desktop QR sign-in',
              subtitle: isZh
                  ? '使用手机 Spotify 扫描二维码或输入配对码快速完成 Desktop API 授权'
                  : 'Scan a QR code with Spotify on your phone to authorize Desktop API',
              trailing: Icon(
                Icons.qr_code_2_rounded,
                color: Theme.of(context).colorScheme.onSurfaceVariant,
                size: 20,
              ),
              onTap: () => DesktopQrLoginScreen.open(context),
            ),
    );
  }
}

/// Risk confirmation dialog shown before enabling Desktop API (PlayPlay v5).
/// The confirm button stays disabled until the user explicitly ticks the
/// ban-risk acknowledgment checkbox.
class _DesktopApiRiskDialog extends StatefulWidget {
  final bool isZh;

  const _DesktopApiRiskDialog({required this.isZh});

  static Future<bool?> show(BuildContext context, {required bool isZh}) {
    return showAppDialog<bool>(
      context: context,
      builder: (_) => _DesktopApiRiskDialog(isZh: isZh),
    );
  }

  @override
  State<_DesktopApiRiskDialog> createState() => _DesktopApiRiskDialogState();
}

class _DesktopApiRiskDialogState extends State<_DesktopApiRiskDialog> {
  bool _accepted = false;

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final theme = Theme.of(context);
    final colorScheme = theme.colorScheme;
    final isZh = widget.isZh;

    return FlutifyDialog(
      title: isZh ? '切换到 Desktop API 风险提示' : 'Desktop API Risk Warning',
      content: Material(
        type: MaterialType.transparency,
        child: SizedBox(
          width: 380,
          child: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Container(
                  padding: const EdgeInsets.all(12),
                  decoration: BoxDecoration(
                    color: colorScheme.errorContainer.withValues(alpha: 0.45),
                    borderRadius: BorderRadius.circular(12),
                    border: Border.all(
                      color: colorScheme.error.withValues(alpha: 0.4),
                    ),
                  ),
                  child: Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Icon(
                        Icons.warning_amber_rounded,
                        color: colorScheme.error,
                        size: 22,
                      ),
                      const SizedBox(width: 10),
                      Expanded(
                        child: Text(
                          isZh
                              ? 'Desktop API (PlayPlay v5) 属于非官方协议调用方式，可能违反 Spotify 服务条款，存在账号受限、冻结或永久封禁（封号）的风险。\n\n建议优先使用默认 WebView (EME) 模式，或仅在备用小号上启用此功能。'
                              : 'Desktop API (PlayPlay v5) uses unofficial protocol calls that may violate Spotify Terms of Service and carries a risk of account restriction, suspension, or permanent ban.\n\nUsing the default WebView (EME) mode or a secondary account is strongly recommended.',
                          style: theme.textTheme.bodyMedium?.copyWith(
                            color: colorScheme.onSurface,
                            height: 1.45,
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 14),
                InkWell(
                  borderRadius: BorderRadius.circular(10),
                  onTap: () => setState(() => _accepted = !_accepted),
                  child: Padding(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 4,
                      vertical: 6,
                    ),
                    child: Row(
                      crossAxisAlignment: CrossAxisAlignment.center,
                      children: [
                        Checkbox(
                          value: _accepted,
                          onChanged: (v) =>
                              setState(() => _accepted = v ?? false),
                        ),
                        const SizedBox(width: 6),
                        Expanded(
                          child: Text(
                            isZh
                                ? '我已知晓并自愿承担使用 Desktop API 可能带来的封号风险'
                                : 'I understand and accept the risk of account suspension or ban',
                            style: theme.textTheme.bodyMedium?.copyWith(
                              fontWeight: FontWeight.w500,
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
      actions: [
        AppButton.text(
          onPressed: () => Navigator.pop(context, false),
          child: Text(l10n.commonCancel),
        ),
        AppButton.filled(
          enabled: _accepted,
          onPressed: _accepted ? () => Navigator.pop(context, true) : null,
          child: Text(isZh ? '确认切换' : 'Confirm Switch'),
        ),
      ],
    );
  }
}
