import 'dart:convert';

import 'package:flutter/foundation.dart';

import 'equalizer.dart';
import 'lyrics_particles.dart';
import 'lyrics_source.dart';
import 'ohos_feature_settings.dart';
import 'platform_features.dart';
import 'playback_state.dart' show SpotifyRepeatMode;
import 'proxy_mode.dart';
import 'shortcut_settings.dart';
import 'spotify_gateway.dart';
import 'super_screen_settings.dart';

/// Network proxy: follow system / none (direct) / manual HTTP proxy (defined
/// in `proxy_mode.dart`).
export 'lyrics_particles.dart';
export 'lyrics_source.dart';
export 'ohos_feature_settings.dart';
export 'platform_features.dart';

/// UI language: follow system / always Chinese / always English.
enum AppLanguage { system, zh, zhHant, en, ja }

/// Page opened at startup; [last] is the tab that was open when the app was
/// last closed.
enum StartPage { home, library, last }

/// Alignment of lyric lines.
enum LyricsAlign { left, center }

/// Text color of taskbar lyrics: auto (black / white based on how light the
/// taskbar background is), white, black, follow accent, custom.
enum TaskbarLyricsColor { auto, white, black, accent, custom }

/// Replaces the system media info with the current lyric line while a
/// Bluetooth audio device is connected (lyrics on the car head unit screen).
/// - [off]: no replacement;
/// - [car]: replace only for devices recognized as car (car audio / hands-free)
///   and devices the user added manually;
/// - [all]: replace for every Bluetooth audio device.
enum BluetoothLyricsMode { off, car, all }

/// Sort order of the library list (shared by the phone "Library" page and the
/// desktop sidebar).
enum LibrarySort { recent, alphabetical }

/// Non-appearance UI preferences (appearance lives in `AppearanceSettings`;
/// playback preferences are held by PlaybackProvider).
///
/// Immutable; serialized as a single JSON blob under the `app_prefs` key.
/// Parsing rules: any missing / mistyped / out-of-range field falls back to
/// its default and is clamped into the valid range, so data from older
/// versions or hand-edited broken data never makes startup fail.
@immutable
class AppPreferences {
  final AppLanguage language;

  /// Lyrics font size multiplier (applied to each lyrics view's own base
  /// size).
  final double lyricsScale;
  final LyricsAlign lyricsAlign;

  /// Vertical position of the current lyric line's top within the visible
  /// lyrics area, as a fraction, keeping clear of top / bottom controls.
  final double lyricsFocusPosition;

  final StartPage startPage;

  /// Repeat mode at startup (off / repeat all / repeat one); overrides the
  /// repeat state saved from the last session.
  final SpotifyRepeatMode defaultRepeatMode;

  /// Desktop: remember window size and position (including maximized state).
  final bool rememberWindow;

  /// Whether Spotify Connect is enabled (when off, other devices are no longer
  /// shown / controlled).
  final bool connectEnabled;

  /// Sync this device's current track (paused) to Connect after startup even
  /// when nothing is playing, so other devices can see Flutify's state.
  final bool connectReportOnLaunch;

  /// Name this device shows in other devices' device lists; empty means the
  /// default "Web Player".
  final String connectDeviceName;

  /// Lyrics offset during remote playback (ms): positive switches lines
  /// earlier, negative later. Only affects lyrics, not the progress bar.
  final int remoteLyricsLeadMs;

  /// Compact view for desktop track tables (no covers, artist in its own
  /// column, shorter rows), toggled under "View as" on the playlist page.
  final bool compactTrackList;

  /// Sort order of the library list (shared by the phone library page and the
  /// desktop sidebar; once chosen it sticks).
  final LibrarySort librarySort;

  /// Track sort chosen on each playlist page: playlist id -> the result of
  /// `TrackSort.encode()`; no entry means custom order.
  final Map<String, String> playlistTrackSorts;

  /// Network proxy mode; [proxyHost] / [proxyPort] are only used with
  /// [ProxyMode.manual] (port 0 means not filled in).
  final ProxyMode proxyMode;
  final String proxyHost;
  final int proxyPort;
  final SpotifyGateway gateway;

  /// Username for manual proxy authentication (empty means the proxy needs no
  /// auth); the password is sensitive and is stored separately under
  /// StorageService's `sp_proxy_password` key, not in this JSON.
  final String proxyUsername;

  /// Network egress region check before login / playback (stops the list if
  /// mainland China is detected).
  /// On by default; when off, no check is made and login and playback are not
  /// blocked.
  final bool regionCheckEnabled;

  /// Re-check the egress region automatically when the network changes (only
  /// meaningful when [regionCheckEnabled] is on).
  final bool regionCheckOnNetworkChange;

  /// Whether playlist backup is enabled (multi-account backup in a separate
  /// WebView + automatic on-disk backup of the local account).
  final bool backupEnabled;

  /// With playlist backup on, whether to automatically back up the account
  /// currently signed in on this device (and write local library changes to
  /// disk immediately).
  final bool backupAutoCurrentAccount;

  /// Background polling backup interval for multiple accounts (minutes), at
  /// least [minBackupIntervalMinutes] (20 minutes) to avoid rate limits.
  final int backupIntervalMinutes;

  /// Fill in from LRCLIB when Spotify has no line-synced lyrics (only plain
  /// text or none at all).
  final bool lyricsFallback;

  /// Lyrics source priority; always contains each item of
  /// [LyricsSource.values] exactly once.
  final List<LyricsSource> lyricsSourceOrder;

  /// Format version of the saved [lyricsSourceOrder]; older settings get AMLL
  /// moved back after Spotify when read.
  static const int lyricsSourceOrderVersion = 2;
  final bool canvasEnabled;

  /// Prefer Apple Music animated video on artist pages, otherwise keep the
  /// Spotify image (sends the artist name to Apple).
  final bool appleMusicArtistMedia;

  /// Swipe right on a playlist / album track row on phones to "Play next"
  /// (settings "Swipe gestures", off by default).
  final bool swipeToPlayNext;

  /// Swipe left on a playlist / album track row on phones to add to / remove
  /// from the library (synced to the Spotify account's Liked Songs).
  final bool swipeToLibrary;

  /// Keep the screen on while the lyrics view is open (settings
  /// "Lyrics", off by default; OLED screens risk burn-in).
  final bool lyricsKeepScreenOn;

  /// The lyrics background follows the beat of the playing track (settings
  /// "Lyrics", on by default); paused it keeps the plain flow.
  final bool lyricsRhythmBackground;
  final List<String> lyricsExcludedLanguages;
  final bool lyricsExcludeInterfaceLanguage;
  final bool lyricsAutoTranslate;

  /// Bilingual lyrics: show the translation below the original (translation
  /// split from an LRCLIB bilingual version, or NetEase Cloud community
  /// translations).
  /// Off by default; when on, NetEase translations are prefetched. Manual /
  /// automatic translation can still be queried independently and sends the
  /// track title and artist.
  final bool lyricsBilingual;

  /// Master switch for Apple Music line-by-line / word-synced rich lyrics
  /// (off by default, turn on as needed); classic lyrics are used when off.
  final bool richLyricsEnabled;

  /// Word-by-word karaoke sweep and rich-sync effects (only when
  /// [richLyricsEnabled] is on).
  final bool lyricsKaraoke;

  /// Light specks rising from the word being sung (only with
  /// [lyricsKaraoke]).
  final LyricsParticles lyricsParticles;

  /// Prefer word-synced rich lyrics (only when [richLyricsEnabled] is on):
  /// if the first hit is only line-synced, keep querying the AMLL / QQ /
  /// NetEase / LRCLIB word-synced sources.
  final bool lyricsPreferRich;

  /// Show lyric pronunciation / romanization automatically (only when
  /// [richLyricsEnabled] is on).
  final bool lyricsAutoPronunciation;

  /// Custom mirror URL for the AMLL TTML lyrics database (only when
  /// [richLyricsEnabled] is on). An empty string uses the default third-party
  /// mirror `amll-ttml-db.stevexmh.net` (easier to reach from China), falling
  /// back to the original GitHub repo on network failure; see
  /// `AmllTtmlLyricsSource.defaultBaseUrl`.
  final String amllMirrorUrl;

  /// Idle retention in days for the smart lyrics cache (30 days by default;
  /// 0 means never expire).
  /// Tracks not played for longer than that have their parsed cache and
  /// external source cache cleaned up automatically.
  final int lyricsCacheTtlDays;

  /// Windows: embed the current lyrics in the taskbar (to the right of the
  /// weather widget).
  final bool taskbarLyrics;
  final TaskbarLyricsColor taskbarLyricsColor;

  /// Color (ARGB) used with [TaskbarLyricsColor.custom].
  final int taskbarLyricsCustomColor;

  /// Overall opacity of the taskbar lyrics text (percent,
  /// [minTaskbarLyricsOpacity] ~ 100).
  final int taskbarLyricsOpacity;

  /// Taskbar lyrics font size (percent, [minTaskbarLyricsFontScale] ~
  /// [maxTaskbarLyricsFontScale]); when it doesn't fit, the native layer
  /// still shrinks or wraps it automatically.
  final int taskbarLyricsFontScale;

  /// How far the taskbar lyrics are moved from the place found for them:
  /// percent of the taskbar width, negative to the left. That place is a guess
  /// on a taskbar whose icons can't be measured (StartAllBack and the like).
  final int taskbarLyricsOffset;

  /// Particles in the taskbar lyrics; off by default, the text there is small.
  final LyricsParticles taskbarLyricsParticles;

  /// Bluetooth lyrics (Android): see [BluetoothLyricsMode].
  final BluetoothLyricsMode bluetoothLyrics;

  /// Include the translation in Bluetooth lyrics ("original / translation").
  final bool bluetoothLyricsTranslation;

  /// Devices manually added for Bluetooth lyrics (Bluetooth MAC addresses);
  /// with [BluetoothLyricsMode.car] they apply together with automatically
  /// recognized car devices.
  final List<String> bluetoothLyricsDevices;

  /// Meizu Flyme status bar lyrics (Android, Flyme only).
  final bool flymeStatusBarLyrics;

  /// Local audio output device id; an empty string follows the system
  /// default device.
  final String audioOutputDevice;

  /// Custom keyboard shortcuts and global shortcuts.
  final ShortcutSettings shortcuts;

  /// Windows: minimize to the system tray when the window is closed, and keep
  /// the music playing.
  final bool closeToTray;

  /// Super screen lyrics: look and displays.
  final SuperScreenSettings superScreen;

  /// What Flutify adds to the system outside its window.
  final PlatformFeatures platformFeatures;

  /// Equalizer of this device, where its player can have one.
  final Equalizer equalizer;

  /// Features only HarmonyOS has.
  final OhosFeatureSettings ohosFeatures;

  /// Playback engine mode: false (default) uses WebView / Widevine EME;
  /// true enables the native Rust Desktop API (PlayPlay v5 + AES-128-CTR)
  /// playback path after explicit ban-risk confirmation in Settings.
  final bool useDesktopPlayPlayApi;

  /// Debug option: export decrypted Desktop API `.ogg` audio files to a
  /// user-accessible debug folder for inspection.
  final bool debugSaveDesktopOgg;

  const AppPreferences({
    this.language = AppLanguage.zh,
    this.lyricsScale = 1.0,
    this.lyricsAlign = LyricsAlign.left,
    this.lyricsFocusPosition = 0.16,
    this.startPage = StartPage.home,
    this.defaultRepeatMode = SpotifyRepeatMode.off,
    this.rememberWindow = true,
    this.connectEnabled = true,
    this.connectReportOnLaunch = false,
    this.connectDeviceName = '',
    this.remoteLyricsLeadMs = 0,
    this.compactTrackList = false,
    this.librarySort = LibrarySort.recent,
    this.playlistTrackSorts = const {},
    this.proxyMode = ProxyMode.system,
    this.proxyHost = '',
    this.proxyPort = 0,
    this.gateway = const SpotifyGateway(),
    this.proxyUsername = '',
    this.regionCheckEnabled = true,
    this.regionCheckOnNetworkChange = true,
    this.backupEnabled = false,
    this.backupAutoCurrentAccount = true,
    this.backupIntervalMinutes = defaultBackupIntervalMinutes,
    this.lyricsFallback = true,
    this.lyricsSourceOrder = LyricsSource.defaultOrder,
    this.canvasEnabled = true,
    this.appleMusicArtistMedia = true,
    this.swipeToPlayNext = false,
    this.swipeToLibrary = false,
    this.lyricsKeepScreenOn = false,
    this.lyricsRhythmBackground = true,
    this.lyricsExcludedLanguages = const [],
    this.lyricsExcludeInterfaceLanguage = true,
    this.lyricsAutoTranslate = true,
    this.lyricsBilingual = false,
    this.richLyricsEnabled = false,
    this.lyricsKaraoke = true,
    this.lyricsParticles = LyricsParticles.defaults,
    this.lyricsPreferRich = true,
    this.lyricsAutoPronunciation = false,
    this.amllMirrorUrl = '',
    this.lyricsCacheTtlDays = defaultLyricsCacheTtlDays,
    this.taskbarLyrics = false,
    this.taskbarLyricsColor = TaskbarLyricsColor.auto,
    this.taskbarLyricsCustomColor = defaultTaskbarLyricsCustomColor,
    this.taskbarLyricsOpacity = 100,
    this.taskbarLyricsFontScale = 100,
    this.taskbarLyricsOffset = 0,
    this.taskbarLyricsParticles = LyricsParticles.off,
    this.bluetoothLyrics = BluetoothLyricsMode.off,
    this.bluetoothLyricsTranslation = false,
    this.bluetoothLyricsDevices = const [],
    this.flymeStatusBarLyrics = false,
    this.audioOutputDevice = '',
    this.shortcuts = const ShortcutSettings(),
    this.closeToTray = false,
    this.superScreen = SuperScreenSettings.defaults,
    this.platformFeatures = PlatformFeatures.defaults,
    this.equalizer = Equalizer.defaults,
    this.ohosFeatures = OhosFeatureSettings.defaults,
    this.useDesktopPlayPlayApi = false,
    this.debugSaveDesktopOgg = false,
  });

  static const AppPreferences defaults = AppPreferences();

  static const double minLyricsScale = 0.8;
  static const double maxLyricsScale = 1.4;
  static const double minLyricsFocusPosition = 0.10;
  static const double maxLyricsFocusPosition = 0.70;
  static const int maxRemoteLyricsLeadMs = 2000;
  static const int minTaskbarLyricsOpacity = 15;
  static const int defaultTaskbarLyricsCustomColor = 0xFF1ED760;
  static const int minTaskbarLyricsFontScale = 80;
  static const int maxTaskbarLyricsFontScale = 130;
  static const int maxTaskbarLyricsOffset = 100;
  static const int minBackupIntervalMinutes = 20;
  static const int maxBackupIntervalMinutes = 1440;
  static const int defaultBackupIntervalMinutes = 60;
  static const List<int> backupIntervalOptions = [20, 60, 120, 720, 1440];
  static const int defaultLyricsCacheTtlDays = 30;
  static const int maxLyricsCacheTtlDays = 365;
  static const List<int> lyricsCacheTtlOptions = [7, 14, 30, 90, 0];

  AppPreferences copyWith({
    AppLanguage? language,
    double? lyricsScale,
    LyricsAlign? lyricsAlign,
    double? lyricsFocusPosition,
    StartPage? startPage,
    SpotifyRepeatMode? defaultRepeatMode,
    bool? rememberWindow,
    bool? connectEnabled,
    bool? connectReportOnLaunch,
    String? connectDeviceName,
    int? remoteLyricsLeadMs,
    bool? compactTrackList,
    LibrarySort? librarySort,
    Map<String, String>? playlistTrackSorts,
    ProxyMode? proxyMode,
    String? proxyHost,
    int? proxyPort,
    SpotifyGateway? gateway,
    String? proxyUsername,
    bool? regionCheckEnabled,
    bool? regionCheckOnNetworkChange,
    bool? backupEnabled,
    bool? backupAutoCurrentAccount,
    int? backupIntervalMinutes,
    bool? lyricsFallback,
    List<LyricsSource>? lyricsSourceOrder,
    bool? canvasEnabled,
    bool? appleMusicArtistMedia,
    bool? swipeToPlayNext,
    bool? swipeToLibrary,
    bool? lyricsKeepScreenOn,
    bool? lyricsRhythmBackground,
    List<String>? lyricsExcludedLanguages,
    bool? lyricsExcludeInterfaceLanguage,
    bool? lyricsAutoTranslate,
    bool? lyricsBilingual,
    bool? richLyricsEnabled,
    bool? lyricsKaraoke,
    LyricsParticles? lyricsParticles,
    bool? lyricsPreferRich,
    bool? lyricsAutoPronunciation,
    String? amllMirrorUrl,
    int? lyricsCacheTtlDays,
    bool? taskbarLyrics,
    TaskbarLyricsColor? taskbarLyricsColor,
    int? taskbarLyricsCustomColor,
    int? taskbarLyricsOpacity,
    int? taskbarLyricsFontScale,
    int? taskbarLyricsOffset,
    LyricsParticles? taskbarLyricsParticles,
    BluetoothLyricsMode? bluetoothLyrics,
    bool? bluetoothLyricsTranslation,
    List<String>? bluetoothLyricsDevices,
    bool? flymeStatusBarLyrics,
    String? audioOutputDevice,
    ShortcutSettings? shortcuts,
    bool? closeToTray,
    SuperScreenSettings? superScreen,
    PlatformFeatures? platformFeatures,
    Equalizer? equalizer,
    OhosFeatureSettings? ohosFeatures,
    bool? useDesktopPlayPlayApi,
    bool? debugSaveDesktopOgg,
  }) {
    return AppPreferences(
      language: language ?? this.language,
      lyricsScale: lyricsScale ?? this.lyricsScale,
      lyricsAlign: lyricsAlign ?? this.lyricsAlign,
      lyricsFocusPosition: lyricsFocusPosition ?? this.lyricsFocusPosition,
      startPage: startPage ?? this.startPage,
      defaultRepeatMode: defaultRepeatMode ?? this.defaultRepeatMode,
      rememberWindow: rememberWindow ?? this.rememberWindow,
      connectEnabled: connectEnabled ?? this.connectEnabled,
      connectReportOnLaunch:
          connectReportOnLaunch ?? this.connectReportOnLaunch,
      connectDeviceName: connectDeviceName ?? this.connectDeviceName,
      remoteLyricsLeadMs: remoteLyricsLeadMs ?? this.remoteLyricsLeadMs,
      compactTrackList: compactTrackList ?? this.compactTrackList,
      librarySort: librarySort ?? this.librarySort,
      playlistTrackSorts: playlistTrackSorts == null
          ? this.playlistTrackSorts
          : Map.unmodifiable(playlistTrackSorts),
      proxyMode: proxyMode ?? this.proxyMode,
      proxyHost: proxyHost ?? this.proxyHost,
      proxyPort: proxyPort ?? this.proxyPort,
      gateway: gateway ?? this.gateway,
      proxyUsername: proxyUsername ?? this.proxyUsername,
      regionCheckEnabled: regionCheckEnabled ?? this.regionCheckEnabled,
      regionCheckOnNetworkChange:
          regionCheckOnNetworkChange ?? this.regionCheckOnNetworkChange,
      backupEnabled: backupEnabled ?? this.backupEnabled,
      backupAutoCurrentAccount:
          backupAutoCurrentAccount ?? this.backupAutoCurrentAccount,
      backupIntervalMinutes: backupIntervalMinutes != null
          ? backupIntervalMinutes.clamp(
              minBackupIntervalMinutes,
              maxBackupIntervalMinutes,
            )
          : this.backupIntervalMinutes,
      lyricsFallback: lyricsFallback ?? this.lyricsFallback,
      lyricsSourceOrder: lyricsSourceOrder == null
          ? this.lyricsSourceOrder
          : LyricsSource.parseOrder(
              lyricsSourceOrder.map((s) => s.name).toList(),
            ),
      canvasEnabled: canvasEnabled ?? this.canvasEnabled,
      appleMusicArtistMedia:
          appleMusicArtistMedia ?? this.appleMusicArtistMedia,
      swipeToPlayNext: swipeToPlayNext ?? this.swipeToPlayNext,
      swipeToLibrary: swipeToLibrary ?? this.swipeToLibrary,
      lyricsKeepScreenOn: lyricsKeepScreenOn ?? this.lyricsKeepScreenOn,
      lyricsRhythmBackground:
          lyricsRhythmBackground ?? this.lyricsRhythmBackground,
      lyricsExcludedLanguages:
          lyricsExcludedLanguages ?? this.lyricsExcludedLanguages,
      lyricsExcludeInterfaceLanguage:
          lyricsExcludeInterfaceLanguage ?? this.lyricsExcludeInterfaceLanguage,
      lyricsAutoTranslate: lyricsAutoTranslate ?? this.lyricsAutoTranslate,
      lyricsBilingual: lyricsBilingual ?? this.lyricsBilingual,
      richLyricsEnabled: richLyricsEnabled ?? this.richLyricsEnabled,
      lyricsKaraoke: lyricsKaraoke ?? this.lyricsKaraoke,
      lyricsParticles: lyricsParticles ?? this.lyricsParticles,
      lyricsPreferRich: lyricsPreferRich ?? this.lyricsPreferRich,
      lyricsAutoPronunciation:
          lyricsAutoPronunciation ?? this.lyricsAutoPronunciation,
      amllMirrorUrl: amllMirrorUrl != null
          ? amllMirrorUrl.trim()
          : this.amllMirrorUrl,
      lyricsCacheTtlDays: lyricsCacheTtlDays != null
          ? (lyricsCacheTtlDays <= 0
                ? 0
                : lyricsCacheTtlDays.clamp(1, maxLyricsCacheTtlDays))
          : this.lyricsCacheTtlDays,
      taskbarLyrics: taskbarLyrics ?? this.taskbarLyrics,
      taskbarLyricsColor: taskbarLyricsColor ?? this.taskbarLyricsColor,
      taskbarLyricsCustomColor:
          taskbarLyricsCustomColor ?? this.taskbarLyricsCustomColor,
      taskbarLyricsOpacity: taskbarLyricsOpacity ?? this.taskbarLyricsOpacity,
      taskbarLyricsFontScale:
          taskbarLyricsFontScale ?? this.taskbarLyricsFontScale,
      taskbarLyricsOffset: taskbarLyricsOffset ?? this.taskbarLyricsOffset,
      taskbarLyricsParticles:
          taskbarLyricsParticles ?? this.taskbarLyricsParticles,
      bluetoothLyrics: bluetoothLyrics ?? this.bluetoothLyrics,
      bluetoothLyricsTranslation:
          bluetoothLyricsTranslation ?? this.bluetoothLyricsTranslation,
      bluetoothLyricsDevices:
          bluetoothLyricsDevices ?? this.bluetoothLyricsDevices,
      flymeStatusBarLyrics: flymeStatusBarLyrics ?? this.flymeStatusBarLyrics,
      audioOutputDevice: audioOutputDevice ?? this.audioOutputDevice,
      shortcuts: shortcuts ?? this.shortcuts,
      closeToTray: closeToTray ?? this.closeToTray,
      superScreen: superScreen ?? this.superScreen,
      platformFeatures: platformFeatures ?? this.platformFeatures,
      equalizer: equalizer ?? this.equalizer,
      ohosFeatures: ohosFeatures ?? this.ohosFeatures,
      useDesktopPlayPlayApi:
          useDesktopPlayPlayApi ?? this.useDesktopPlayPlayApi,
      debugSaveDesktopOgg: debugSaveDesktopOgg ?? this.debugSaveDesktopOgg,
    );
  }

  Map<String, dynamic> toJson() => {
    'language': language.name,
    'lyricsScale': lyricsScale,
    'lyricsAlign': lyricsAlign.name,
    'lyricsFocusPosition': lyricsFocusPosition,
    'startPage': startPage.name,
    'defaultRepeatMode': defaultRepeatMode.name,
    'rememberWindow': rememberWindow,
    'connectEnabled': connectEnabled,
    'connectReportOnLaunch': connectReportOnLaunch,
    'connectDeviceName': connectDeviceName,
    'remoteLyricsLeadMs': remoteLyricsLeadMs,
    'compactTrackList': compactTrackList,
    'librarySort': librarySort.name,
    'playlistTrackSorts': playlistTrackSorts,
    'proxyMode': proxyMode.name,
    'proxyHost': proxyHost,
    'proxyPort': proxyPort,
    'gateway': gateway.toJson(),
    'proxyUsername': proxyUsername,
    'regionCheckEnabled': regionCheckEnabled,
    'regionCheckOnNetworkChange': regionCheckOnNetworkChange,
    'backupEnabled': backupEnabled,
    'backupAutoCurrentAccount': backupAutoCurrentAccount,
    'backupIntervalMinutes': backupIntervalMinutes,
    'lyricsFallback': lyricsFallback,
    'lyricsSourceOrder': [for (final s in lyricsSourceOrder) s.name],
    'lyricsSourceOrderVersion': lyricsSourceOrderVersion,
    'canvasEnabled': canvasEnabled,
    'appleMusicArtistMedia': appleMusicArtistMedia,
    'swipeToPlayNext': swipeToPlayNext,
    'swipeToLibrary': swipeToLibrary,
    'lyricsKeepScreenOn': lyricsKeepScreenOn,
    'lyricsRhythmBackground': lyricsRhythmBackground,
    'lyricsExcludedLanguages': lyricsExcludedLanguages,
    'lyricsExcludeInterfaceLanguage': lyricsExcludeInterfaceLanguage,
    'lyricsAutoTranslate': lyricsAutoTranslate,
    'lyricsBilingual': lyricsBilingual,
    'richLyricsEnabled': richLyricsEnabled,
    'lyricsKaraoke': lyricsKaraoke,
    'lyricsParticles': lyricsParticles.toJson(),
    'lyricsPreferRich': lyricsPreferRich,
    'lyricsAutoPronunciation': lyricsAutoPronunciation,
    'amllMirrorUrl': amllMirrorUrl,
    'lyricsCacheTtlDays': lyricsCacheTtlDays,
    'taskbarLyrics': taskbarLyrics,
    'taskbarLyricsColor': taskbarLyricsColor.name,
    'taskbarLyricsCustomColor': taskbarLyricsCustomColor,
    'taskbarLyricsOpacity': taskbarLyricsOpacity,
    'taskbarLyricsFontScale': taskbarLyricsFontScale,
    'taskbarLyricsOffset': taskbarLyricsOffset,
    'taskbarLyricsParticles': taskbarLyricsParticles.toJson(),
    'bluetoothLyrics': bluetoothLyrics.name,
    'bluetoothLyricsTranslation': bluetoothLyricsTranslation,
    'bluetoothLyricsDevices': bluetoothLyricsDevices,
    'flymeStatusBarLyrics': flymeStatusBarLyrics,
    'audioOutputDevice': audioOutputDevice,
    'shortcuts': shortcuts.toJson(),
    'closeToTray': closeToTray,
    'superScreen': superScreen.toJson(),
    'platformFeatures': platformFeatures.toJson(),
    'equalizer': equalizer.toJson(),
    'ohosFeatures': ohosFeatures.toJson(),
    'useDesktopPlayPlayApi': useDesktopPlayPlayApi,
    'debugSaveDesktopOgg': debugSaveDesktopOgg,
  };

  factory AppPreferences.fromJson(Map<String, dynamic> json) {
    T pick<T extends Enum>(List<T> values, Object? name, T fallback) =>
        values.firstWhere((v) => v.name == name, orElse: () => fallback);
    double number(Object? v, double fallback, double min, double max) =>
        v is num && v.isFinite ? v.toDouble().clamp(min, max) : fallback;
    bool flag(Object? v, bool fallback) => v is bool ? v : fallback;

    const d = defaults;
    final lead = json['remoteLyricsLeadMs'];
    final port = json['proxyPort'];
    final customColor = json['taskbarLyricsCustomColor'];
    final opacity = json['taskbarLyricsOpacity'];
    final fontScale = json['taskbarLyricsFontScale'];
    final offset = json['taskbarLyricsOffset'];
    final backupInterval = json['backupIntervalMinutes'];
    final lyricsCacheTtl = json['lyricsCacheTtlDays'];
    final trackSorts = json['playlistTrackSorts'];
    return AppPreferences(
      language: pick(AppLanguage.values, json['language'], d.language),
      lyricsScale: number(
        json['lyricsScale'],
        d.lyricsScale,
        minLyricsScale,
        maxLyricsScale,
      ),
      lyricsAlign: pick(LyricsAlign.values, json['lyricsAlign'], d.lyricsAlign),
      lyricsFocusPosition: number(
        json['lyricsFocusPosition'],
        d.lyricsFocusPosition,
        minLyricsFocusPosition,
        maxLyricsFocusPosition,
      ),
      startPage: pick(StartPage.values, json['startPage'], d.startPage),
      defaultRepeatMode: pick(
        SpotifyRepeatMode.values,
        json['defaultRepeatMode'],
        d.defaultRepeatMode,
      ),
      rememberWindow: flag(json['rememberWindow'], d.rememberWindow),
      connectEnabled: flag(json['connectEnabled'], d.connectEnabled),
      connectReportOnLaunch: flag(
        json['connectReportOnLaunch'],
        d.connectReportOnLaunch,
      ),
      connectDeviceName: json['connectDeviceName'] is String
          ? (json['connectDeviceName'] as String).trim()
          : d.connectDeviceName,
      remoteLyricsLeadMs: lead is int
          ? lead.clamp(-maxRemoteLyricsLeadMs, maxRemoteLyricsLeadMs)
          : 0,
      compactTrackList: flag(json['compactTrackList'], d.compactTrackList),
      librarySort: pick(LibrarySort.values, json['librarySort'], d.librarySort),
      playlistTrackSorts: trackSorts is Map
          ? Map.unmodifiable({
              for (final e in trackSorts.entries)
                if (e.key is String &&
                    (e.key as String).isNotEmpty &&
                    e.value is String &&
                    (e.value as String).isNotEmpty)
                  e.key as String: e.value as String,
            })
          : d.playlistTrackSorts,
      proxyMode: pick(ProxyMode.values, json['proxyMode'], d.proxyMode),
      proxyHost: json['proxyHost'] is String
          ? (json['proxyHost'] as String).trim()
          : d.proxyHost,
      proxyPort: port is int && port > 0 && port <= 65535 ? port : d.proxyPort,
      gateway: SpotifyGateway.fromJson(json['gateway']),
      proxyUsername: json['proxyUsername'] is String
          ? (json['proxyUsername'] as String).trim()
          : d.proxyUsername,
      regionCheckEnabled: flag(
        json['regionCheckEnabled'],
        d.regionCheckEnabled,
      ),
      regionCheckOnNetworkChange: flag(
        json['regionCheckOnNetworkChange'],
        d.regionCheckOnNetworkChange,
      ),
      backupEnabled: flag(json['backupEnabled'], d.backupEnabled),
      backupAutoCurrentAccount: flag(
        json['backupAutoCurrentAccount'],
        d.backupAutoCurrentAccount,
      ),
      backupIntervalMinutes: backupInterval is int
          ? backupInterval.clamp(
              minBackupIntervalMinutes,
              maxBackupIntervalMinutes,
            )
          : d.backupIntervalMinutes,
      lyricsFallback: flag(json['lyricsFallback'], d.lyricsFallback),
      lyricsSourceOrder: switch (json['lyricsSourceOrderVersion']) {
        final int v when v >= lyricsSourceOrderVersion =>
          LyricsSource.parseOrder(json['lyricsSourceOrder']),
        _ => LyricsSource.withAmllAfterSpotify(
          LyricsSource.parseOrder(json['lyricsSourceOrder']),
        ),
      },
      canvasEnabled: flag(json['canvasEnabled'], d.canvasEnabled),
      appleMusicArtistMedia: flag(
        json['appleMusicArtistMedia'],
        d.appleMusicArtistMedia,
      ),
      swipeToPlayNext: flag(json['swipeToPlayNext'], d.swipeToPlayNext),
      swipeToLibrary: flag(json['swipeToLibrary'], d.swipeToLibrary),
      lyricsKeepScreenOn: flag(
        json['lyricsKeepScreenOn'],
        d.lyricsKeepScreenOn,
      ),
      lyricsRhythmBackground: flag(
        json['lyricsRhythmBackground'],
        d.lyricsRhythmBackground,
      ),
      lyricsExcludedLanguages: json['lyricsExcludedLanguages'] is List
          ? List.unmodifiable(
              (json['lyricsExcludedLanguages'] as List)
                  .whereType<String>()
                  .map((v) => v.trim().replaceAll('_', '-'))
                  .where(
                    (v) => RegExp(
                      r'^[a-zA-Z]{2,3}(?:-[a-zA-Z]{2,4})?$',
                    ).hasMatch(v),
                  )
                  .toSet(),
            )
          : d.lyricsExcludedLanguages,
      lyricsExcludeInterfaceLanguage: flag(
        json['lyricsExcludeInterfaceLanguage'],
        d.lyricsExcludeInterfaceLanguage,
      ),
      lyricsAutoTranslate: flag(
        json['lyricsAutoTranslate'],
        d.lyricsAutoTranslate,
      ),
      lyricsBilingual: flag(json['lyricsBilingual'], d.lyricsBilingual),
      richLyricsEnabled: flag(json['richLyricsEnabled'], d.richLyricsEnabled),
      lyricsKaraoke: flag(json['lyricsKaraoke'], d.lyricsKaraoke),
      lyricsParticles: LyricsParticles.fromJson(json['lyricsParticles']),
      lyricsPreferRich: flag(json['lyricsPreferRich'], d.lyricsPreferRich),
      lyricsAutoPronunciation: flag(
        json['lyricsAutoPronunciation'],
        d.lyricsAutoPronunciation,
      ),
      amllMirrorUrl: json['amllMirrorUrl'] is String
          ? (json['amllMirrorUrl'] as String).trim()
          : d.amllMirrorUrl,
      lyricsCacheTtlDays: lyricsCacheTtl is int
          ? (lyricsCacheTtl == 0
                ? 0
                : lyricsCacheTtl > 0
                ? lyricsCacheTtl.clamp(1, maxLyricsCacheTtlDays)
                : d.lyricsCacheTtlDays)
          : d.lyricsCacheTtlDays,
      taskbarLyrics: flag(json['taskbarLyrics'], d.taskbarLyrics),
      taskbarLyricsColor: pick(
        TaskbarLyricsColor.values,
        json['taskbarLyricsColor'],
        d.taskbarLyricsColor,
      ),
      // Only opaque colors are accepted: custom colors are always stored as
      // 0xFFxxxxxx
      taskbarLyricsCustomColor:
          customColor is int && customColor >= 0 && customColor <= 0xFFFFFFFF
          ? 0xFF000000 | customColor
          : d.taskbarLyricsCustomColor,
      taskbarLyricsOpacity: opacity is int
          ? opacity.clamp(minTaskbarLyricsOpacity, 100)
          : d.taskbarLyricsOpacity,
      taskbarLyricsFontScale: fontScale is int
          ? fontScale.clamp(
              minTaskbarLyricsFontScale,
              maxTaskbarLyricsFontScale,
            )
          : d.taskbarLyricsFontScale,
      taskbarLyricsOffset: offset is int
          ? offset.clamp(-maxTaskbarLyricsOffset, maxTaskbarLyricsOffset)
          : d.taskbarLyricsOffset,
      taskbarLyricsParticles: json['taskbarLyricsParticles'] == null
          ? d.taskbarLyricsParticles
          : LyricsParticles.fromJson(json['taskbarLyricsParticles']),
      bluetoothLyrics: pick(
        BluetoothLyricsMode.values,
        json['bluetoothLyrics'],
        d.bluetoothLyrics,
      ),
      bluetoothLyricsTranslation: flag(
        json['bluetoothLyricsTranslation'],
        d.bluetoothLyricsTranslation,
      ),
      bluetoothLyricsDevices: json['bluetoothLyricsDevices'] is List
          ? List.unmodifiable(
              (json['bluetoothLyricsDevices'] as List)
                  .whereType<String>()
                  .where((v) => v.isNotEmpty)
                  .toSet(),
            )
          : d.bluetoothLyricsDevices,
      flymeStatusBarLyrics: flag(
        json['flymeStatusBarLyrics'],
        d.flymeStatusBarLyrics,
      ),
      audioOutputDevice: json['audioOutputDevice'] is String
          ? json['audioOutputDevice'] as String
          : d.audioOutputDevice,
      shortcuts: ShortcutSettings.fromJson(json['shortcuts']),
      closeToTray: flag(json['closeToTray'], d.closeToTray),
      superScreen: SuperScreenSettings.fromJson(json['superScreen']),
      platformFeatures: PlatformFeatures.fromJson(json['platformFeatures']),
      equalizer: Equalizer.fromJson(json['equalizer']),
      ohosFeatures: OhosFeatureSettings.fromJson(json['ohosFeatures']),
      useDesktopPlayPlayApi: flag(
        json['useDesktopPlayPlayApi'],
        d.useDesktopPlayPlayApi,
      ),
      debugSaveDesktopOgg: flag(
        json['debugSaveDesktopOgg'],
        d.debugSaveDesktopOgg,
      ),
    );
  }

  /// Parses from the persisted string; returns the default when empty or
  /// corrupted.
  factory AppPreferences.decode(String raw) {
    if (raw.isEmpty) return defaults;
    try {
      final json = jsonDecode(raw);
      return json is Map<String, dynamic>
          ? AppPreferences.fromJson(json)
          : defaults;
    } catch (_) {
      return defaults;
    }
  }

  String encode() => jsonEncode(toJson());

  /// Records the track sort for playlist [playlistId]; removes the entry when
  /// [sort] is null (custom order).
  AppPreferences withPlaylistTrackSort(String playlistId, String? sort) {
    final next = {...playlistTrackSorts}..remove(playlistId);
    if (sort != null) next[playlistId] = sort;
    return copyWith(playlistTrackSorts: next);
  }

  @override
  bool operator ==(Object other) =>
      other is AppPreferences &&
      other.language == language &&
      other.lyricsScale == lyricsScale &&
      other.lyricsAlign == lyricsAlign &&
      other.lyricsFocusPosition == lyricsFocusPosition &&
      other.startPage == startPage &&
      other.defaultRepeatMode == defaultRepeatMode &&
      other.rememberWindow == rememberWindow &&
      other.connectEnabled == connectEnabled &&
      other.connectReportOnLaunch == connectReportOnLaunch &&
      other.connectDeviceName == connectDeviceName &&
      other.remoteLyricsLeadMs == remoteLyricsLeadMs &&
      other.compactTrackList == compactTrackList &&
      other.librarySort == librarySort &&
      mapEquals(other.playlistTrackSorts, playlistTrackSorts) &&
      other.proxyMode == proxyMode &&
      other.proxyHost == proxyHost &&
      other.proxyPort == proxyPort &&
      other.gateway == gateway &&
      other.proxyUsername == proxyUsername &&
      other.regionCheckEnabled == regionCheckEnabled &&
      other.regionCheckOnNetworkChange == regionCheckOnNetworkChange &&
      other.backupEnabled == backupEnabled &&
      other.backupAutoCurrentAccount == backupAutoCurrentAccount &&
      other.backupIntervalMinutes == backupIntervalMinutes &&
      other.lyricsFallback == lyricsFallback &&
      listEquals(other.lyricsSourceOrder, lyricsSourceOrder) &&
      other.canvasEnabled == canvasEnabled &&
      other.appleMusicArtistMedia == appleMusicArtistMedia &&
      other.swipeToPlayNext == swipeToPlayNext &&
      other.swipeToLibrary == swipeToLibrary &&
      other.lyricsKeepScreenOn == lyricsKeepScreenOn &&
      other.lyricsRhythmBackground == lyricsRhythmBackground &&
      listEquals(other.lyricsExcludedLanguages, lyricsExcludedLanguages) &&
      other.lyricsExcludeInterfaceLanguage == lyricsExcludeInterfaceLanguage &&
      other.lyricsAutoTranslate == lyricsAutoTranslate &&
      other.lyricsBilingual == lyricsBilingual &&
      other.richLyricsEnabled == richLyricsEnabled &&
      other.lyricsKaraoke == lyricsKaraoke &&
      other.lyricsParticles == lyricsParticles &&
      other.lyricsPreferRich == lyricsPreferRich &&
      other.lyricsAutoPronunciation == lyricsAutoPronunciation &&
      other.amllMirrorUrl == amllMirrorUrl &&
      other.lyricsCacheTtlDays == lyricsCacheTtlDays &&
      other.taskbarLyrics == taskbarLyrics &&
      other.taskbarLyricsColor == taskbarLyricsColor &&
      other.taskbarLyricsCustomColor == taskbarLyricsCustomColor &&
      other.taskbarLyricsOpacity == taskbarLyricsOpacity &&
      other.taskbarLyricsFontScale == taskbarLyricsFontScale &&
      other.taskbarLyricsOffset == taskbarLyricsOffset &&
      other.taskbarLyricsParticles == taskbarLyricsParticles &&
      other.bluetoothLyrics == bluetoothLyrics &&
      other.bluetoothLyricsTranslation == bluetoothLyricsTranslation &&
      listEquals(other.bluetoothLyricsDevices, bluetoothLyricsDevices) &&
      other.flymeStatusBarLyrics == flymeStatusBarLyrics &&
      other.audioOutputDevice == audioOutputDevice &&
      other.shortcuts == shortcuts &&
      other.closeToTray == closeToTray &&
      other.superScreen == superScreen &&
      other.platformFeatures == platformFeatures &&
      other.equalizer == equalizer &&
      other.ohosFeatures == ohosFeatures &&
      other.useDesktopPlayPlayApi == useDesktopPlayPlayApi &&
      other.debugSaveDesktopOgg == debugSaveDesktopOgg;

  @override
  int get hashCode => Object.hashAll([
    language,
    lyricsScale,
    lyricsAlign,
    lyricsFocusPosition,
    startPage,
    defaultRepeatMode,
    rememberWindow,
    connectEnabled,
    connectReportOnLaunch,
    connectDeviceName,
    remoteLyricsLeadMs,
    compactTrackList,
    librarySort,
    Object.hashAllUnordered(
      playlistTrackSorts.entries.map((e) => Object.hash(e.key, e.value)),
    ),
    proxyMode,
    proxyHost,
    proxyPort,
    gateway,
    proxyUsername,
    regionCheckEnabled,
    regionCheckOnNetworkChange,
    backupEnabled,
    backupAutoCurrentAccount,
    backupIntervalMinutes,
    lyricsFallback,
    Object.hashAll(lyricsSourceOrder),
    canvasEnabled,
    appleMusicArtistMedia,
    swipeToPlayNext,
    swipeToLibrary,
    lyricsKeepScreenOn,
    lyricsRhythmBackground,
    Object.hashAll(lyricsExcludedLanguages),
    lyricsExcludeInterfaceLanguage,
    lyricsAutoTranslate,
    lyricsBilingual,
    richLyricsEnabled,
    lyricsKaraoke,
    lyricsParticles,
    lyricsPreferRich,
    lyricsAutoPronunciation,
    amllMirrorUrl,
    lyricsCacheTtlDays,
    taskbarLyrics,
    taskbarLyricsColor,
    taskbarLyricsCustomColor,
    taskbarLyricsOpacity,
    taskbarLyricsFontScale,
    taskbarLyricsOffset,
    taskbarLyricsParticles,
    bluetoothLyrics,
    bluetoothLyricsTranslation,
    Object.hashAll(bluetoothLyricsDevices),
    flymeStatusBarLyrics,
    audioOutputDevice,
    shortcuts,
    closeToTray,
    superScreen,
    platformFeatures,
    equalizer,
    ohosFeatures,
    useDesktopPlayPlayApi,
    debugSaveDesktopOgg,
  ]);
}
