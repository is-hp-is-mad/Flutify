import 'dart:convert';

import 'package:flutify_app/core/render/ui_scale.dart';
import 'package:flutify_app/core/utils/artwork_palette.dart';
import 'package:flutify_app/main.dart';
import 'package:flutify_app/models/appearance.dart';
import 'package:flutify_app/services/eme/eme_player.dart';
import 'package:flutify_app/services/storage_service.dart';
import 'package:flutify_app/ui/screens/main_shell.dart';
import 'package:flutify_app/ui/screens/settings/settings_category.dart';
import 'package:flutify_app/ui/screens/settings/settings_screen.dart';
import 'package:flutify_app/ui/screens/settings/widgets/settings_slider_tile.dart';
import 'package:flutify_app/ui/widgets/app_switch.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../fakes/fake_audio_player_service.dart';
import '../fakes/fake_spotify_api_service.dart';
import '../fakes/fake_track_audio_source.dart';
import '../support/open_settings.dart';

/// The test binding with the same mixin as the app's own, so that the
/// interface size really changes the layout.
class _ScaledTestBinding extends AutomatedTestWidgetsFlutterBinding
    with UiScaleBinding {}

void main() {
  _ScaledTestBinding();

  late StorageService storage;

  Future<void> pumpApp(
    WidgetTester tester,
    Size size, {
    double density = 1,
    double uiScale = UiScale.auto,
  }) async {
    ArtworkPalette.enabled = false;
    tester.view.display.size = size;
    tester.view.display.devicePixelRatio = density;
    tester.view.physicalSize = size;
    tester.view.devicePixelRatio = density;
    addTearDown(() {
      UiScale.debugReset();
      tester.view.reset();
      tester.view.display.reset();
    });
    SharedPreferences.setMockInitialValues({});
    storage = await StorageService.init();
    await storage.preferences.setAppearanceJson(
      jsonEncode(
        AppearanceSettings.defaults.copyWith(uiScale: uiScale).toJson(),
      ),
    );
    await tester.pumpWidget(
      FlutifyApp(
        key: UniqueKey(),
        storageService: storage,
        audioEngine: FakeAudioPlayerService(),
        emePlayer: EmePlayer(),
        spotifyApiService: FakeSpotifyApiService(storage.auth),
        trackAudioLoader: FakeTrackAudioSource(),
      ),
    );
    await tester.pump(const Duration(milliseconds: 500));
  }

  Future<void> settle(WidgetTester tester) async {
    for (var i = 0; i < 8; i++) {
      await tester.pump(const Duration(milliseconds: 100));
    }
  }

  Future<void> close(WidgetTester tester) async {
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pump(const Duration(seconds: 11));
  }

  Size layoutOf(WidgetTester tester) =>
      MediaQuery.sizeOf(tester.element(find.byType(MainShell)));

  testWidgets('a 2.5K head unit starts enlarged, the slider changes it', (
    tester,
  ) async {
    await pumpApp(tester, const Size(2560, 1440));
    // In the first frame already
    expect(layoutOf(tester), const Size(1600, 900));

    pushSettings(tester, category: SettingsCategory.appearance);
    await settle(tester);
    final tile = find.byKey(const ValueKey('ui-scale'));
    await tester.scrollUntilVisible(
      tile,
      300,
      scrollable: find
          .descendant(
            of: find.byType(SettingsScreen),
            matching: find.byType(Scrollable),
          )
          .last,
    );
    await tester.ensureVisible(tile);
    await settle(tester);
    expect(
      find.descendant(of: tile, matching: find.text('160%')),
      findsOneWidget,
    );
    Finder automatic() => find.descendant(
      of: find.ancestor(
        of: find.text('自动调整界面大小'),
        matching: find.byType(MergeSemantics),
      ),
      matching: find.byType(AppSwitch),
    );
    expect(tester.widget<AppSwitch>(automatic()).value, isTrue);

    // Nothing moves under the finger before it is lifted
    final slider = find.descendant(of: tile, matching: find.byType(Slider));
    final drag = await tester.startGesture(tester.getCenter(slider));
    await drag.moveBy(const Offset(30, 0));
    await drag.moveBy(const Offset(30, 0));
    await tester.pump();
    expect(UiScale.value, closeTo(1.6, 1e-9));
    final chosen = tester.widget<Slider>(slider).value;
    expect(chosen, greaterThan(1.6));
    await drag.up();
    await settle(tester);
    expect(UiScale.value, closeTo(chosen, 1e-6));
    expect(layoutOf(tester).width, closeTo(2560 / chosen, 1e-3));
    expect(tester.widget<AppSwitch>(automatic()).value, isFalse);
    expect(
      (jsonDecode(storage.preferences.appearanceJson) as Map)['uiScale'],
      closeTo(chosen, 1e-9),
    );

    // Back to automatic
    await tester.ensureVisible(automatic());
    await settle(tester);
    await tester.tap(automatic());
    await settle(tester);
    expect(UiScale.value, closeTo(1.6, 1e-9));
    await close(tester);
  });

  testWidgets('a phone offers no more than fits', (tester) async {
    await pumpApp(tester, const Size(1080, 2400), density: 2.625, uiScale: 2.5);
    expect(layoutOf(tester).width, closeTo(320, 0.01));
    pushSettings(tester, category: SettingsCategory.appearance);
    await settle(tester);
    final tile = find.byKey(const ValueKey('ui-scale'), skipOffstage: false);
    await tester.scrollUntilVisible(
      tile,
      300,
      scrollable: find
          .descendant(
            of: find.byType(SettingsScreen),
            matching: find.byType(Scrollable),
          )
          .last,
    );
    expect(tester.widget<SettingsSliderTile>(tile).max, closeTo(1.25, 1e-9));
    await close(tester);
  });

  // Head units, tablets, phones and small desktop windows, at sizes far from
  // what the pages were drawn for. Overflow fails the test by itself.
  for (final (size, density, scale) in const [
    (Size(2560, 1440), 1.0, 2.5),
    (Size(2560, 1440), 1.0, 0.7),
    (Size(1920, 720), 1.0, 1.6),
    (Size(1024, 600), 1.0, 1.5),
    (Size(1024, 600), 1.0, 0.7),
    (Size(1600, 2560), 2.0, 2.5),
    (Size(1080, 2400), 2.625, 1.25),
    (Size(1080, 2400), 2.625, 0.7),
    (Size(360, 600), 1.0, 2.5),
    (Size(1360, 860), 1.0, 2.5),
  ]) {
    testWidgets(
      'no overflow: ${size.width.round()}x${size.height.round()} @$density, '
      '${(scale * 100).round()}%',
      (tester) async {
        await pumpApp(tester, size, density: density, uiScale: scale);
        final layout = layoutOf(tester);
        expect(layout.width, greaterThanOrEqualTo(319.99));
        for (final category in [null, ...SettingsCategory.values]) {
          pushSettings(tester, category: category);
          await settle(tester);
          expect(find.byType(SettingsScreen), findsOneWidget);
          Navigator.of(tester.element(find.byType(SettingsScreen))).pop();
          await settle(tester);
        }
        await close(tester);
      },
    );
  }
}
