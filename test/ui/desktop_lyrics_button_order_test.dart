import 'package:flutify_app/core/utils/artwork_palette.dart';
import 'package:flutify_app/main.dart';
import 'package:flutify_app/models/lyrics.dart';
import 'package:flutify_app/providers/playback_provider.dart';
import 'package:flutify_app/services/eme/eme_player.dart';
import 'package:flutify_app/services/storage_service.dart';
import 'package:flutify_app/services/super_screen/super_screen_controls.dart';
import 'package:flutify_app/ui/screens/main_shell.dart';
import 'package:flutify_app/ui/screens/player/full_player_sheet.dart';
import 'package:flutify_app/ui/screens/player/lyrics/glass_icon_button.dart';
import 'package:flutify_app/ui/shell/desktop/panel_lyrics_card.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../fakes/fake_audio_player_service.dart';
import '../fakes/fake_spotify_api_service.dart';
import '../fakes/fake_track_audio_source.dart';
import '../fixtures/sample_catalog.dart';
import '../support/fake_super_screen_platform.dart';

/// Order of the glass buttons over the lyrics: on desktop translation, super
/// lyrics, expand / collapse, immersive; phones keep translation last.
void main() {
  Future<void> settle(WidgetTester tester) async {
    for (var i = 0; i < 10; i++) {
      await tester.pump(const Duration(milliseconds: 100));
    }
  }

  Future<BuildContext> pumpApp(WidgetTester tester, Size size) async {
    tester.view
      ..physicalSize = size
      ..devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final paletteEnabled = ArtworkPalette.enabled;
    ArtworkPalette.enabled = false;
    addTearDown(() => ArtworkPalette.enabled = paletteEnabled);
    SharedPreferences.setMockInitialValues({});
    final storage = await StorageService.init();
    final controls = SuperScreenControls(
      FakeSuperScreenPlatform(),
      client: MockClient((_) async => http.Response('', 404)),
    );
    await tester.pumpWidget(
      FlutifyApp(
        storageService: storage,
        audioEngine: FakeAudioPlayerService(),
        emePlayer: EmePlayer(),
        spotifyApiService: FakeSpotifyApiService(
          storage.auth,
          lyricsById: {
            SampleCatalog.track1.id: const SpotifyLyrics(
              language: 'en',
              lines: [
                LyricLine(startTimeMs: 0, words: 'First synthetic line'),
                LyricLine(startTimeMs: 4000, words: 'Second synthetic line'),
              ],
            ),
          },
        ),
        trackAudioLoader: FakeTrackAudioSource(),
        mediaControls: controls,
        superScreen: controls,
      ),
    );
    await settle(tester);
    final shell = tester.element(find.byType(MainShell));
    await shell.read<PlaybackProvider>().playTrack(SampleCatalog.track1);
    await settle(tester);
    return shell;
  }

  Future<void> tearDownApp(WidgetTester tester) async {
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pump(const Duration(seconds: 11));
  }

  /// Checks the glass buttons inside [scope] from left to right: same line,
  /// even gaps, and the same order for the Tab key.
  Future<void> expectOrder(
    WidgetTester tester,
    Finder scope,
    List<IconData> icons,
  ) async {
    final buttons = find.descendant(
      of: scope,
      matching: find.byType(GlassIconButton),
    );
    Rect chip(Element e) => tester.getRect(
      find.descendant(
        of: find.byElementPredicate((x) => x == e),
        matching: find.byType(IconButton),
      ),
    );
    final row = buttons.evaluate().toList()
      ..sort((a, b) => chip(a).left.compareTo(chip(b).left));
    expect([for (final e in row) (e.widget as GlassIconButton).icon], icons);

    final rects = row.map(chip).toList();
    for (var i = 1; i < rects.length; i++) {
      expect(rects[i].left - rects[i - 1].right, moreOrLessEquals(8));
      expect(rects[i].center.dy, moreOrLessEquals(rects.first.center.dy));
    }

    final nodes = [
      for (final icon in icons)
        Focus.of(
          tester.element(
            find.descendant(of: scope, matching: find.byIcon(icon)),
          ),
        ),
    ].where((n) => n.canRequestFocus).toList();
    expect(nodes.length, greaterThanOrEqualTo(icons.length - 1));
    nodes.first.requestFocus();
    await tester.pump();
    for (final node in nodes.skip(1)) {
      primaryFocus!.nextFocus();
      await tester.pump();
      expect(primaryFocus, node);
    }
    primaryFocus!.unfocus();
    await tester.pump();
  }

  testWidgets('desktop right panel, inline and expanded', (tester) async {
    await pumpApp(tester, const Size(1440, 900));
    final card = find.byType(PanelLyricsCard);

    await expectOrder(tester, card, const [
      Icons.translate_rounded,
      Icons.tv_rounded,
      Icons.open_in_full_rounded,
      Icons.fullscreen_rounded,
    ]);

    await tester.tap(find.byTooltip('放大歌词'));
    await settle(tester);
    await expectOrder(tester, card, const [
      Icons.translate_rounded,
      Icons.tv_rounded,
      Icons.close_fullscreen_rounded,
      Icons.fullscreen_rounded,
    ]);
    await tearDownApp(tester);
  });

  testWidgets('desktop player dialog', (tester) async {
    final shell = await pumpApp(tester, const Size(1440, 900));
    final closed = FullPlayerSheet.show(shell);
    await settle(tester);
    final player = find.byType(FullPlayerSheet);
    await tester.tap(
      find.descendant(of: player, matching: find.byTooltip('歌词')),
    );
    await settle(tester);

    await expectOrder(tester, player, const [
      Icons.translate_rounded,
      Icons.tv_rounded,
      Icons.open_in_full_rounded,
    ]);
    Navigator.of(tester.element(player)).pop();
    await settle(tester);
    await closed;
    await tearDownApp(tester);
  });

  testWidgets('phone player keeps translation at the edge', (tester) async {
    final shell = await pumpApp(tester, const Size(400, 860));
    final closed = FullPlayerSheet.show(shell);
    await settle(tester);
    final player = find.byType(FullPlayerSheet);
    await tester.tap(
      find.descendant(of: player, matching: find.byTooltip('歌词')),
    );
    await settle(tester);

    await expectOrder(tester, player, const [
      Icons.tv_rounded,
      Icons.translate_rounded,
    ]);
    Navigator.of(tester.element(player)).pop();
    await settle(tester);
    await closed;
    await tearDownApp(tester);
  });
}
