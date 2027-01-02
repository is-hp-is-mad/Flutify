import 'package:flutter/material.dart';

import '../../../core/platform/tv_mode.dart';
import '../../../l10n/l10n.dart';
import 'sections/about_section.dart';
import 'sections/accent_section.dart';
import 'sections/appearance_section.dart';
import 'sections/backup_section.dart';
import 'sections/connect_section.dart';
import 'sections/equalizer_section.dart';
import 'sections/external_lyrics_section.dart';
import 'sections/gesture_section.dart';
import 'sections/glass_section.dart';
import 'sections/home_widgets_section.dart';
import 'sections/language_section.dart';
import 'sections/lyrics_section.dart';
import 'sections/motion_section.dart';
import 'sections/network_section.dart';
import 'sections/ohos_section.dart';
import 'sections/platform_features_section.dart';
import 'sections/playback_section.dart';
import 'sections/privacy_section.dart';
import 'sections/region_check_section.dart';
import 'sections/shortcuts_section.dart';
import 'sections/startup_section.dart';
import 'sections/storage_section.dart';
import 'sections/super_screen_section.dart';
import 'sections/taskbar_lyrics_section.dart';
import 'sections/text_shape_section.dart';
import 'sections/update_section.dart';
import 'widgets/account_card.dart';

/// The settings categories, in display order. The phone and desktop layouts
/// share this list, so a setting is always found under the same name.
///
/// To add a group of settings, put its section into the category it belongs to
/// here (and into [summary], which tells users what a category holds).
enum SettingsCategory {
  account(Icons.account_circle_outlined),
  playback(Icons.music_note_rounded),
  appearance(Icons.palette_rounded),
  network(Icons.lan_rounded),
  storage(Icons.storage_rounded),
  startup(Icons.settings_suggest_rounded),
  about(Icons.info_outline_rounded);

  const SettingsCategory(this.icon);

  final IconData icon;

  /// Key of this category's entry in both layouts.
  Key get key => ValueKey('settings-category-$name');

  String title(BuildContext context) {
    final l10n = context.l10n;
    return switch (this) {
      account => l10n.settingsCategoryAccount,
      playback => l10n.settingsCategoryPlayback,
      appearance => l10n.settingsCategoryAppearance,
      network => l10n.settingsNetworkSection,
      storage => l10n.settingsCategoryStorage,
      startup =>
        ShortcutsSection.available(context)
            ? l10n.settingsCategoryStartup
            : l10n.settingsStartupSection,
      about => l10n.settingsCategoryAbout,
    };
  }

  /// The groups inside, by name, for the small text under the category in the
  /// phone list. Groups this device doesn't have are left out.
  String summary(BuildContext context) {
    final l10n = context.l10n;
    final groups = switch (this) {
      account => [l10n.accountTitle, l10n.settingsConnectSection],
      playback => [
        l10n.settingsPlaybackSection,
        if (EqualizerSection.available) l10n.settingsEqualizer,
        if (GestureSection.available(context)) l10n.settingsGestureSection,
        l10n.settingsLyricsSection,
        if (SuperScreenSection.available(context)) l10n.superScreenTitle,
        if (TaskbarLyricsSection.available(context))
          l10n.settingsTaskbarLyricsSection,
        if (ExternalLyricsSection.available(context))
          ExternalLyricsSection.title(context),
        if (OhosSection.available(context)) l10n.settingsOhosSection,
      ],
      appearance => [
        l10n.settingsAppearanceSection,
        l10n.settingsAccentSection,
        if (!TvMode.isActive) l10n.settingsGlassSection,
        l10n.settingsTextShapeSection,
        l10n.settingsMotionSection,
        l10n.settingsLanguageSection,
        if (HomeWidgetsSection.available(context))
          HomeWidgetsSection.title(l10n),
      ],
      network => [l10n.settingsProxy, l10n.regionCheckSectionTitle],
      storage => [
        l10n.settingsStorageSection,
        l10n.backupTitle,
        l10n.settingsPrivacySection,
      ],
      startup => [
        l10n.settingsStartPage,
        if (PlatformFeaturesSection.available(context))
          l10n.settingsPlatformSection,
        if (ShortcutsSection.available(context)) l10n.settingsShortcuts,
        if (!TvMode.isActive) l10n.settingsOnboarding,
      ],
      about => [l10n.updatesTitle, l10n.settingsAboutSection],
    };
    return groups.join(' · ');
  }

  /// The groups of this category. Each group hides itself when this device
  /// doesn't support it.
  List<Widget> get sections => switch (this) {
    account => const [AccountCard(), SizedBox(height: 28), ConnectSection()],
    playback => const [
      PlaybackSection(),
      EqualizerSection(),
      GestureSection(),
      LyricsSection(),
      SuperScreenSection(),
      TaskbarLyricsSection(),
      ExternalLyricsSection(),
      OhosSection(),
    ],
    appearance => const [
      AppearanceSection(),
      AccentSection(),
      GlassSection(),
      TextShapeSection(),
      MotionSection(),
      LanguageSection(),
      HomeWidgetsSection(),
    ],
    network => const [NetworkSection(), RegionCheckSection()],
    storage => const [StorageSection(), BackupSection(), PrivacySection()],
    startup => const [
      StartupSection(),
      PlatformFeaturesSection(),
      ShortcutsSection(),
    ],
    about => const [UpdateSection(), AboutSection()],
  };
}
