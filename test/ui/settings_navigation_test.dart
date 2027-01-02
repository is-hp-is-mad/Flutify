import 'dart:io';

import 'package:flutify_app/core/utils/artwork_palette.dart';
import 'package:flutify_app/main.dart';
import 'package:flutify_app/providers/playback_provider.dart';
import 'package:flutify_app/providers/preferences_provider.dart';
import 'package:flutify_app/services/eme/eme_player.dart';
import 'package:flutify_app/services/storage_service.dart';
import 'package:flutify_app/ui/screens/main_shell.dart';
import 'package:flutify_app/ui/screens/settings/sections/appearance_section.dart';
import 'package:flutify_app/ui/screens/settings/sections/connect_section.dart';
import 'package:flutify_app/ui/screens/settings/sections/network_section.dart';
import 'package:flutify_app/ui/screens/settings/sections/playback_section.dart';
import 'package:flutify_app/ui/screens/settings/settings_category.dart';
import 'package:flutify_app/ui/screens/settings/settings_screen.dart';
import 'package:flutify_app/ui/screens/settings/widgets/account_card.dart';
import 'package:flutify_app/ui/screens/settings/widgets/device_name_field.dart';
import 'package:flutify_app/ui/widgets/filter_pill.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:just_audio/just_audio.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../fakes/fake_audio_player_service.dart';
import '../fakes/fake_spotify_api_service.dart';
import '../fakes/fake_track_audio_source.dart';
import '../fixtures/sample_catalog.dart';
import '../support/open_settings.dart';

/// Finding things in settings (#153): the same categories on phones (a list
/// that opens one page per category) and on desktop (a column next to the
/// groups).
void main() {
  Future<void> settle(WidgetTester tester) async {
    for (var i = 0; i < 8; i++) {
      await tester.pump(const Duration(milliseconds: 100));
    }
  }

  Future<FakeAudioPlayerService> pumpApp(
    WidgetTester tester,
    Size size, {
    bool desktopLogin = false,
  }) async {
    final audio = FakeAudioPlayerService();
    tester.view.physicalSize = size;
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final palette = ArtworkPalette.enabled;
    ArtworkPalette.enabled = false;
    addTearDown(() => ArtworkPalette.enabled = palette);
    SharedPreferences.setMockInitialValues({});
    final storage = await StorageService.init();
    if (desktopLogin) {
      await storage.auth.setUsername('account');
      await storage.auth.writeSession(
        storage.auth.sessionEpoch,
        storage.auth.desktopSessionWrites(
          refreshToken: 'test-refresh',
          dpopPem: 'test-key',
          accessToken: 'test-token',
          accessExpiryMs: DateTime.now()
              .add(const Duration(hours: 1))
              .millisecondsSinceEpoch,
        ),
      );
    }
    await tester.pumpWidget(
      FlutifyApp(
        storageService: storage,
        audioEngine: audio,
        emePlayer: EmePlayer(),
        spotifyApiService: FakeSpotifyApiService(storage.auth),
        trackAudioLoader: FakeTrackAudioSource(),
      ),
    );
    await settle(tester);
    return audio;
  }

  Future<void> tearDownApp(WidgetTester tester) async {
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pump(const Duration(seconds: 11));
  }

  for (final desktopLogin in [false, true]) {
    testWidgets('a Desktop login ($desktopLogin) is not asked to authorize '
        'playback again', (tester) async {
      await pumpApp(tester, const Size(390, 844), desktopLogin: desktopLogin);
      pushSettings(tester);
      await settle(tester);
      await tester.tap(find.byKey(SettingsCategory.playback.key));
      await settle(tester);
      expect(
        find.text('使用 Desktop API (PlayPlay v5) 播放'),
        desktopLogin ? findsNothing : findsOneWidget,
      );
      expect(
        find.text('播放和曲库都用这次登录，不用再授权。'),
        desktopLogin ? findsOneWidget : findsNothing,
      );
      expect(find.text('播放尚未授权，请扫码授权'), findsNothing);
      await tearDownApp(tester);
    });
  }

  test('every group file is used by a category', () {
    final source = File(
      'lib/ui/screens/settings/settings_category.dart',
    ).readAsStringSync();
    final files = Directory('lib/ui/screens/settings/sections')
        .listSync()
        .map((file) => file.uri.pathSegments.last)
        .where((name) => name.endsWith('_section.dart'));
    expect(files, isNotEmpty);
    for (final name in files) {
      final type = name
          .replaceAll('.dart', '')
          .split('_')
          .map((word) => word[0].toUpperCase() + word.substring(1))
          .join();
      expect(source, contains('$type()'), reason: '$type 没有归进任何分类');
    }
  });

  test('no group is listed in two categories', () {
    final groups = [
      for (final category in SettingsCategory.values)
        for (final section in category.sections)
          if (section is! SizedBox) section.runtimeType,
    ];
    expect(groups.toSet(), hasLength(groups.length));
  });

  testWidgets('phone: the category list opens one page per category', (
    tester,
  ) async {
    await pumpApp(tester, const Size(390, 844));
    pushSettings(tester);
    await settle(tester);

    // Logging in stays one tap away; no group is on the first page
    expect(find.byType(AccountCard), findsOneWidget);
    expect(find.byType(PlaybackSection), findsNothing);
    for (final category in SettingsCategory.values) {
      expect(find.byKey(category.key), findsOneWidget);
    }
    // Phones have no keyboard shortcuts, so the name doesn't mention them
    expect(find.text('启动'), findsOneWidget);
    expect(find.text('启动与快捷键'), findsNothing);
    // What is inside is written under each category
    expect(find.text('播放 · 滑动手势 · 歌词'), findsOneWidget);

    await tester.tap(find.byKey(SettingsCategory.playback.key));
    await settle(tester);
    expect(
      find.descendant(of: find.byType(AppBar), matching: find.text('播放与歌词')),
      findsOneWidget,
    );
    expect(find.byType(PlaybackSection), findsOneWidget);
    expect(find.byType(AppearanceSection), findsNothing);

    await tester.binding.handlePopRoute();
    await settle(tester);
    expect(find.byType(SettingsScreen), findsOneWidget);
    expect(find.byKey(SettingsCategory.appearance.key), findsOneWidget);
    expect(tester.takeException(), isNull);
    await tearDownApp(tester);
  });

  testWidgets('desktop: categories sit left of the groups, above when narrow', (
    tester,
  ) async {
    await pumpApp(tester, const Size(1440, 900));
    pushSettings(tester);
    await settle(tester);

    expect(find.byType(ConnectSection), findsOneWidget);
    expect(find.text('启动与快捷键'), findsOneWidget);
    await tester.tap(find.byKey(SettingsCategory.appearance.key));
    await settle(tester);
    expect(find.byType(ConnectSection), findsNothing);
    final groups = find.byType(AppearanceSection);
    expect(groups, findsOneWidget);
    expect(
      tester.getRect(find.byKey(SettingsCategory.about.key)).right,
      lessThan(tester.getRect(groups).left),
    );

    // The selection survives resizing
    // With the sidebar and the now playing panel this leaves the least room
    tester.view.physicalSize = const Size(1280, 900);
    await settle(tester);
    expect(groups, findsOneWidget);
    expect(
      tester.getRect(find.byKey(SettingsCategory.about.key)).bottom,
      lessThan(tester.getRect(groups).top),
    );
    await tester.tap(find.byKey(SettingsCategory.playback.key));
    await settle(tester);
    expect(find.byType(PlaybackSection), findsOneWidget);
    // The desktop layout has no row swipes
    expect(find.text('滑动手势'), findsNothing);

    // Keyboard and screen readers reach the categories too
    final network = find.byKey(SettingsCategory.network.key);
    Focus.of(
      tester.element(
        find.descendant(of: network, matching: find.byType(FilterPill)),
      ),
    ).requestFocus();
    await tester.pump();
    await tester.sendKeyEvent(LogicalKeyboardKey.enter);
    await settle(tester);
    expect(find.byType(NetworkSection), findsOneWidget);
    expect(
      Focus.of(
        tester.element(
          find.descendant(of: network, matching: find.byType(FilterPill)),
        ),
      ).hasPrimaryFocus,
      isTrue,
      reason: '选中后焦点还在这一项上，Tab 从这里继续',
    );
    expect(
      tester.getSemantics(network),
      isSemantics(isButton: true, isSelected: true),
    );
    expect(tester.takeException(), isNull);
    await tearDownApp(tester);
  });

  testWidgets('keyboard shortcuts still work after picking categories', (
    tester,
  ) async {
    final audio = await pumpApp(tester, const Size(1440, 900));
    final playback = tester
        .element(find.byType(MainShell))
        .read<PlaybackProvider>();
    await playback.playTrack(
      SampleCatalog.track1,
      contextQueue: const [SampleCatalog.track1],
    );
    audio.stateController.add(PlayerState(true, ProcessingState.ready));
    await settle(tester);
    expect(audio.isPlaying, isTrue);
    pushSettings(tester);
    await settle(tester);
    for (final category in [
      SettingsCategory.appearance,
      SettingsCategory.network,
      SettingsCategory.about,
    ]) {
      await tester.tap(find.byKey(category.key));
      await settle(tester);
    }
    await tester.sendKeyEvent(LogicalKeyboardKey.space);
    await settle(tester);
    expect(audio.isPlaying, isFalse);
    await tearDownApp(tester);
  });

  testWidgets('an edited field is saved when another category is tapped', (
    tester,
  ) async {
    await pumpApp(tester, const Size(1440, 900));
    pushSettings(tester);
    await settle(tester);
    await tester.enterText(
      find.descendant(
        of: find.byType(DeviceNameField),
        matching: find.byType(TextField),
      ),
      'My tablet',
    );
    await tester.tap(find.byKey(SettingsCategory.appearance.key));
    await settle(tester);
    expect(
      tester
          .element(find.byType(MainShell, skipOffstage: false))
          .read<PreferencesProvider>()
          .prefs
          .connectDeviceName,
      'My tablet',
    );
    await tearDownApp(tester);
  });
}
