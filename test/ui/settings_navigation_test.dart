import 'package:flutify_app/core/utils/artwork_palette.dart';
import 'package:flutify_app/main.dart';
import 'package:flutify_app/services/eme/eme_player.dart';
import 'package:flutify_app/services/storage_service.dart';
import 'package:flutify_app/ui/screens/settings/sections/appearance_section.dart';
import 'package:flutify_app/ui/screens/settings/sections/connect_section.dart';
import 'package:flutify_app/ui/screens/settings/sections/playback_section.dart';
import 'package:flutify_app/ui/screens/settings/settings_category.dart';
import 'package:flutify_app/ui/screens/settings/settings_screen.dart';
import 'package:flutify_app/ui/screens/settings/widgets/account_card.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../fakes/fake_audio_player_service.dart';
import '../fakes/fake_spotify_api_service.dart';
import '../fakes/fake_track_audio_source.dart';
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

  Future<void> pumpApp(WidgetTester tester, Size size) async {
    tester.view.physicalSize = size;
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final palette = ArtworkPalette.enabled;
    ArtworkPalette.enabled = false;
    addTearDown(() => ArtworkPalette.enabled = palette);
    SharedPreferences.setMockInitialValues({});
    final storage = await StorageService.init();
    await tester.pumpWidget(
      FlutifyApp(
        storageService: storage,
        audioEngine: FakeAudioPlayerService(),
        emePlayer: EmePlayer(),
        spotifyApiService: FakeSpotifyApiService(storage.auth),
        trackAudioLoader: FakeTrackAudioSource(),
      ),
    );
    await settle(tester);
  }

  Future<void> tearDownApp(WidgetTester tester) async {
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pump(const Duration(seconds: 11));
  }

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
      find.descendant(
        of: find.byType(AppBar),
        matching: find.text('播放与歌词'),
      ),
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
    tester.view.physicalSize = const Size(820, 900);
    await settle(tester);
    expect(groups, findsOneWidget);
    expect(
      tester.getRect(find.byKey(SettingsCategory.about.key)).bottom,
      lessThan(tester.getRect(groups).top),
    );
    await tester.tap(find.byKey(SettingsCategory.playback.key));
    await settle(tester);
    expect(find.byType(PlaybackSection), findsOneWidget);
    expect(tester.takeException(), isNull);
    await tearDownApp(tester);
  });
}
