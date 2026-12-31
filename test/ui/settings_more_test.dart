import 'dart:convert';

import 'package:flutify_app/core/constants/app_info.dart';
import 'package:flutify_app/core/utils/artwork_palette.dart';
import 'package:flutify_app/core/utils/byte_size.dart';
import 'package:flutify_app/main.dart';
import 'package:flutify_app/models/app_preferences.dart';
import 'package:flutify_app/models/appearance.dart';
import 'package:flutify_app/models/proxy_mode.dart';
import 'package:flutify_app/providers/playback_provider.dart';
import 'package:flutify_app/services/eme/eme_player.dart';
import 'package:flutify_app/services/protocol/audio_cache_store.dart';
import 'package:flutify_app/services/protocol/track_audio_loader.dart';
import 'package:flutify_app/services/storage_service.dart';
import 'package:flutify_app/ui/navigation/tab_navigator.dart';
import 'package:flutify_app/ui/screens/settings/sections/language_section.dart';
import 'package:flutify_app/ui/screens/settings/settings_category.dart';
import 'package:flutify_app/ui/screens/settings/settings_screen.dart';
import 'package:flutify_app/ui/screens/settings/widgets/settings_slider_tile.dart';
import 'package:flutify_app/ui/screens/settings/widgets/shortcuts_dialog.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_3_expressive/material_3_expressive.dart'
    show M3EButton;
import 'package:shared_preferences/shared_preferences.dart';

import '../fakes/fake_audio_player_service.dart';
import '../fakes/fake_spotify_api_service.dart';
import '../fakes/fake_track_audio_source.dart';
import '../support/open_settings.dart';

/// Loader stand-in with cache management (the real EmeTrackAudioSource
/// implements both interfaces).
class _FakeCachingLoader extends FakeTrackAudioSource
    implements AudioCacheStore {
  int bytes = 3 * ByteSize.mb;

  @override
  int maxCacheBytes = 512 * ByteSize.mb;

  @override
  Future<int> sizeBytes() async => bytes;

  @override
  Future<int> clear() async {
    final freed = bytes;
    bytes = 0;
    return freed;
  }
}

/// End to end for the new settings groups: language / lyrics / playback /
/// Connect / storage / privacy / startup / about.
/// Each item checks "takes effect on selection + persisted".
void main() {
  late StorageService storage;

  Future<void> settle(WidgetTester tester) async {
    for (var i = 0; i < 8; i++) {
      await tester.pump(const Duration(milliseconds: 100));
    }
  }

  /// Closes the overlay and waits for it to finish opening/closing while
  /// "every pump advances time".
  ///
  /// [settle] is a fixed number of pumps that advances time even when the tree
  /// is already stable, so the overlay's close animation
  /// always finishes and no ghost is left in the next frame's hit-test list.
  Future<void> closeOverlay(WidgetTester tester) async {
    await tester.pump();
    for (var i = 0; i < 12; i++) {
      await tester.pump(const Duration(milliseconds: 100));
    }
  }

  // Plenty of height: a mobile settings page is a lazy single column, so
  // every group fits on one screen and the test needs no scrolling
  Future<void> pumpApp(
    WidgetTester tester, {
    Size size = const Size(500, 6400),
    TrackAudioSource? loader,
    Future<void> Function(StorageService storage)? seed,
  }) async {
    tester.view.physicalSize = size;
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);
    ArtworkPalette.enabled = false;

    SharedPreferences.setMockInitialValues({});
    storage = await StorageService.init();
    await seed?.call(storage);
    await tester.pumpWidget(
      FlutifyApp(
        key: UniqueKey(),
        storageService: storage,
        audioEngine: FakeAudioPlayerService(),
        emePlayer: EmePlayer(),
        spotifyApiService: FakeSpotifyApiService(storage.auth),
        trackAudioLoader: loader ?? FakeTrackAudioSource(),
      ),
    );
    await tester.pump(const Duration(milliseconds: 300));
  }

  Future<void> openSettings(
    WidgetTester tester,
    SettingsCategory category,
  ) async {
    pushSettings(tester, category: category);
    await settle(tester);
  }

  Future<void> tapText(WidgetTester tester, String text) async {
    await tester.ensureVisible(find.text(text).last);
    await settle(tester);
    await tester.tap(find.text(text).last);
    await settle(tester);
  }

  AppPreferences savedPrefs() =>
      AppPreferences.decode(storage.preferences.preferencesJson);

  /// Selects [label] in the language menu.
  ///
  /// Menu items are located by [label], with no text constraint on the button
  /// itself: whatever
  /// language name the button title happens to show, only the menu item
  /// matches, never the button or same-named text elsewhere.
  ///
  /// The menu is opened with the keyboard: Enter once the button has focus.
  /// The button isn't tapped because the menu is anchored on the button with
  /// the same width,
  /// so the expanded first item covers the button's center exactly, and a
  /// real tap at the center (or even the left edge)
  /// may be swallowed by the menu item or the menu's own TapRegion: it looks
  /// like it closes right after opening, and the next step finds nothing.
  /// The keyboard path has no pointer events, so there is no such race.
  ///
  /// Both opening and closing the menu wait for the animation to finish: a
  /// leftover overlay stays in the hit-test list, and the next
  /// `find.text(...).last` could land on old text that is fading out.
  Future<void> selectLanguage(WidgetTester tester, String label) async {
    final dropdown = find.byKey(const ValueKey('interface-language'));
    await tester.ensureVisible(dropdown);
    await settle(tester);
    tester.widget<FilledButton>(dropdown).focusNode!.requestFocus();
    await settle(tester);
    await tester.sendKeyEvent(LogicalKeyboardKey.enter);
    await closeOverlay(tester);
    final item = find.descendant(
      of: find.ancestor(
        of: find.text(label),
        matching: find.byType(MenuItemButton),
      ),
      matching: find.text(label),
    );
    expect(item, findsOneWidget, reason: '语言菜单里应恰好有一项「$label」');
    await tester.ensureVisible(item);
    await settle(tester);
    await tester.tap(item);
    await closeOverlay(tester);
  }

  int currentTab(WidgetTester tester) => tester
      .widget<IndexedStack>(
        find
            .ancestor(
              of: find.byType(TabNavigator).first,
              matching: find.byType(IndexedStack),
            )
            .first,
      )
      .index!;

  testWidgets('language switches the UI locale and persists', (tester) async {
    await pumpApp(tester);
    await openSettings(tester, SettingsCategory.appearance);

    await selectLanguage(tester, 'English');
    final context = tester.element(find.byType(SettingsScreen));
    expect(Localizations.localeOf(context).languageCode, 'en');
    expect(find.text('Language'), findsWidgets);
    expect(savedPrefs().language, AppLanguage.en);

    await selectLanguage(tester, '日本語');
    expect(Localizations.localeOf(context).languageCode, 'ja');
    expect(find.text('アプリの言語'), findsOneWidget);
    expect(savedPrefs().language, AppLanguage.ja);

    await selectLanguage(tester, '简体中文');
    expect(find.text('语言'), findsWidgets);
    expect(savedPrefs().language, AppLanguage.zh);
  });

  testWidgets('Japanese is selectable on a narrow screen with large text', (
    tester,
  ) async {
    await pumpApp(
      tester,
      size: const Size(320, 1800),
      seed: (s) => s.preferences.setAppearanceJson(
        jsonEncode(
          AppearanceSettings.defaults.copyWith(fontScale: 1.3).toJson(),
        ),
      ),
    );
    await openSettings(tester, SettingsCategory.appearance);
    Future<void> showLanguage() async {
      await tester.scrollUntilVisible(
        find.byType(LanguageSection),
        500,
        scrollable: find
            .descendant(
              of: find.byType(SettingsScreen),
              matching: find.byType(Scrollable),
            )
            .first,
      );
      await settle(tester);
    }

    await showLanguage();
    await selectLanguage(tester, '日本語');
    expect(savedPrefs().language, AppLanguage.ja);
    // Japanese makes the groups above taller, which moves this one down
    await showLanguage();
    expect(find.text('アプリの言語'), findsOneWidget);
    expect(tester.takeException(), isNull);
    await selectLanguage(tester, '简体中文');
    expect(savedPrefs().language, AppLanguage.zh);
    expect(tester.takeException(), isNull);
  });

  testWidgets(
    'desktop language menu supports keyboard selection and cancel',
    (tester) async {
      await pumpApp(tester, size: const Size(1440, 2400));
      await openSettings(tester, SettingsCategory.appearance);
      final dropdown = find.byKey(const ValueKey('interface-language'));
      await tester.ensureVisible(dropdown);
      tester.widget<FilledButton>(dropdown).focusNode!.requestFocus();
      await settle(tester);
      await tester.sendKeyEvent(LogicalKeyboardKey.enter);
      await settle(tester);
      // Select the first item (system), then the second item (Simplified Chinese).
      await tester.sendKeyEvent(LogicalKeyboardKey.arrowDown);
      await tester.sendKeyEvent(LogicalKeyboardKey.arrowDown);
      await tester.sendKeyEvent(LogicalKeyboardKey.enter);
      await settle(tester);
      expect(savedPrefs().language, AppLanguage.zh);
      expect(
        find.descendant(of: dropdown, matching: find.text('简体中文')),
        findsOneWidget,
      );

      await tester.sendKeyEvent(LogicalKeyboardKey.enter);
      await tester.sendKeyEvent(LogicalKeyboardKey.arrowUp);
      await tester.sendKeyEvent(LogicalKeyboardKey.escape);
      await settle(tester);
      expect(savedPrefs().language, AppLanguage.zh);
      expect(
        find.descendant(of: dropdown, matching: find.text('简体中文')),
        findsOneWidget,
      );
      expect(tester.takeException(), isNull);
    },
    variant: TargetPlatformVariant.only(TargetPlatform.windows),
  );

  testWidgets('lyrics, playback and Connect options apply and persist', (
    tester,
  ) async {
    await pumpApp(tester);
    await openSettings(tester, SettingsCategory.playback);

    await tapText(tester, '居中');
    expect(savedPrefs().lyricsAlign, LyricsAlign.center);

    await tapText(tester, '音量均衡');
    expect(storage.playback.normalizeVolume, isTrue);

    // The gain is off by default and its slider shows only when it is on. The
    // slider commits on release; dragging to the far left is the lowest gain
    expect(find.text('增益大小'), findsNothing);
    await tapText(tester, '音量增益');
    expect(storage.playback.volumeGainEnabled, isTrue);
    final gain = find.descendant(
      of: find.ancestor(
        of: find.text('增益大小'),
        matching: find.byType(SettingsSliderTile),
      ),
      matching: find.byType(Slider),
    );
    await tester.ensureVisible(gain);
    await settle(tester);
    expect(find.text('\u221210 dB'), findsOneWidget);
    await tester.drag(gain, const Offset(-1000, 0));
    await settle(tester);
    expect(storage.playback.volumeGainDb, PlaybackProvider.minVolumeGainDb);

    await openSettings(tester, SettingsCategory.account);
    // Turning off Connect: the lead-time slider hides along with it
    expect(find.text('远程歌词提前'), findsOneWidget);
    await tapText(tester, '启用 Spotify Connect');
    expect(savedPrefs().connectEnabled, isFalse);
    expect(find.text('远程歌词提前'), findsNothing);
  });

  testWidgets('storage: usage, limit change and clear', (tester) async {
    final loader = _FakeCachingLoader();
    await pumpApp(tester, loader: loader);
    await openSettings(tester, SettingsCategory.storage);

    expect(find.text('已用 3 MB，上限 512 MB'), findsOneWidget);

    await tapText(tester, '1 GB');
    expect(storage.cache.audioCacheLimitMb, 1024);
    expect(loader.maxCacheBytes, ByteSize.gb);
    expect(find.text('已用 3 MB，上限 1 GB'), findsOneWidget);

    await tapText(tester, '清除音频缓存');
    expect(find.text('清除音频缓存？'), findsOneWidget);
    await tester.tap(find.widgetWithText(M3EButton, '清除'));
    await settle(tester);
    expect(loader.bytes, 0);
    expect(find.text('已释放 3 MB，0 个使用中，0 个未成功'), findsOneWidget);
    expect(find.text('已用 0 KB，上限 1 GB'), findsOneWidget);
  });

  testWidgets('network: proxy mode and manual server persist', (tester) async {
    await pumpApp(tester);
    await openSettings(tester, SettingsCategory.network);

    expect(savedPrefs().proxyMode, ProxyMode.system);
    final proxyDropdown = find.byKey(const ValueKey('proxy-mode'));
    await tester.ensureVisible(proxyDropdown);
    await settle(tester);
    await tester.tap(proxyDropdown);
    await settle(tester);
    await tapText(tester, '不使用');
    expect(savedPrefs().proxyMode, ProxyMode.none);
    expect(find.byKey(const ValueKey('proxy-host')), findsNothing);

    await tester.tap(proxyDropdown);
    await settle(tester);
    await tapText(tester, '手动');
    expect(savedPrefs().proxyMode, ProxyMode.manual);

    // Paste host:port straight into the address field and the port is split out
    // automatically
    await tester.enterText(
      find.byKey(const ValueKey('proxy-host')),
      '127.0.0.1:7890',
    );
    await tester.testTextInput.receiveAction(TextInputAction.done);
    await settle(tester);
    expect(savedPrefs().proxyHost, '127.0.0.1');
    expect(savedPrefs().proxyPort, 7890);

    // Invalid port: show a hint and don't overwrite the saved value
    await tester.enterText(find.byKey(const ValueKey('proxy-port')), '0');
    await tester.testTextInput.receiveAction(TextInputAction.done);
    await settle(tester);
    expect(find.text('请填写有效的地址和 1–65535 之间的端口'), findsOneWidget);
    expect(savedPrefs().proxyPort, 7890);
  });

  testWidgets('privacy: clearing search history empties it', (tester) async {
    await pumpApp(tester, seed: (s) => s.library.addRecentSearch('lofi'));
    await openSettings(tester, SettingsCategory.storage);

    await tapText(tester, '清除搜索记录');
    expect(storage.library.recentSearches, isEmpty);
    expect(find.text('没有搜索记录'), findsOneWidget);
    expect(find.text('已清除'), findsOneWidget);
  });

  testWidgets('start page: library and last position', (tester) async {
    await pumpApp(
      tester,
      seed: (s) => s.preferences.setPreferencesJson(
        const AppPreferences(startPage: StartPage.library).encode(),
      ),
    );
    expect(currentTab(tester), 2);

    await pumpApp(
      tester,
      seed: (s) async {
        await s.preferences.setPreferencesJson(
          const AppPreferences(startPage: StartPage.last).encode(),
        );
        await s.preferences.setLastTab(1);
      },
    );
    expect(currentTab(tester), 1);
  });

  testWidgets('desktop about: version and keyboard shortcuts dialog', (
    tester,
  ) async {
    await pumpApp(tester, size: const Size(1440, 2400));
    await openSettings(tester, SettingsCategory.about);

    expect(find.text(AppInfo.releaseTag), findsOneWidget);
    await tapText(tester, '启动与快捷键');
    await tapText(tester, '键盘快捷键');
    expect(find.byType(ShortcutsDialog), findsOneWidget);
    expect(find.text('Space'), findsOneWidget);
  });
}
