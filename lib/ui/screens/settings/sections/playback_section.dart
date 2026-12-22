import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../../../l10n/l10n.dart';
import '../../../../models/playback_state.dart' show SpotifyRepeatMode;
import '../../../../providers/playback_provider.dart';
import '../../../../providers/preferences_provider.dart';
import '../widgets/settings_menu_field.dart';
import '../widgets/settings_section.dart';
import '../widgets/settings_slider_tile.dart';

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
        SettingsSwitchTile(
          title: l10n.settingsCanvas,
          subtitle: l10n.settingsCanvasSubtitle,
          value: canvasEnabled,
          onChanged: (v) =>
              preferences.update(preferences.prefs.copyWith(canvasEnabled: v)),
        ),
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
