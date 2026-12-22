import 'dart:convert';

import 'package:flutify_app/core/utils/artwork_palette.dart';
import 'package:flutify_app/main.dart';
import 'package:flutify_app/models/appearance.dart';
import 'package:flutify_app/services/eme/eme_player.dart';
import 'package:flutify_app/services/storage_service.dart';
import 'package:flutify_app/ui/screens/settings/settings_category.dart';
import 'package:flutify_app/ui/screens/settings/settings_screen.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../fakes/fake_audio_player_service.dart';
import '../fakes/fake_spotify_api_service.dart';
import '../fakes/fake_track_audio_source.dart';
import '../support/open_settings.dart';

/// Layout fallback: renders home and settings across a range of window
/// widths (phone → desktop, including both sides of each breakpoint) and at
/// default / largest font size;
/// any RenderFlex overflow / layout exception fails the test (overflow is an
/// error in Flutter tests).
///
/// Desktop windows can shrink to 360 wide, so users can really drag to
/// every width.
void main() {
  const widths = <double>[
    320,
    360,
    390,
    414,
    480,
    520,
    600,
    700,
    799,
    800,
    900,
    1024,
    1100,
    1280,
    1440,
  ];
  // Plenty of height: the mobile settings page is a lazily built ListView, and
  // every group must fit on one screen to be laid out
  const height = 2400.0;

  for (final fontScale in const [1.0, AppearanceSettings.maxFontScale]) {
    testWidgets(
      'no overflow across widths (font ${(fontScale * 100).round()}%)',
      (tester) async {
        ArtworkPalette.enabled = false;
        addTearDown(tester.view.reset);
        tester.view.devicePixelRatio = 1;

        SharedPreferences.setMockInitialValues({});
        final storage = await StorageService.init();
        await storage.preferences.setAppearanceJson(
          jsonEncode(
            AppearanceSettings.defaults.copyWith(fontScale: fontScale).toJson(),
          ),
        );

        for (final width in widths) {
          tester.view.physicalSize = Size(width, height);
          await tester.pumpWidget(
            FlutifyApp(
              key: ValueKey(width),
              storageService: storage,
              audioEngine: FakeAudioPlayerService(),
              emePlayer: EmePlayer(),
              spotifyApiService: FakeSpotifyApiService(storage.auth),
              trackAudioLoader: FakeTrackAudioSource(),
            ),
          );
          await tester.pump(const Duration(milliseconds: 500));

          // The category list, then every category
          for (final category in [null, ...SettingsCategory.values]) {
            pushSettings(tester, category: category);
            for (var i = 0; i < 6; i++) {
              await tester.pump(const Duration(milliseconds: 100));
            }
            expect(
              find.byType(SettingsScreen),
              findsOneWidget,
              reason: '宽度 $width，分类 $category',
            );
            Navigator.of(tester.element(find.byType(SettingsScreen))).pop();
            for (var i = 0; i < 6; i++) {
              await tester.pump(const Duration(milliseconds: 100));
            }
          }
          // Overflow is reported by the framework directly (with the creation site of
          // the offending widget); print the width here to help locate it
          debugPrint('layout sweep ok: width=$width fontScale=$fontScale');
        }

        await tester.pumpWidget(const SizedBox.shrink());
        await tester.pump(const Duration(seconds: 11));
      },
    );
  }
}
