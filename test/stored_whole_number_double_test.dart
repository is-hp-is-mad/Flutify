import 'package:flutify_app/core/utils/artwork_palette.dart';
import 'package:flutify_app/main.dart';
import 'package:flutify_app/services/eme/eme_player.dart';
import 'package:flutify_app/services/storage_service.dart';
import 'package:flutify_app/ui/screens/main_shell.dart';
import 'package:flutify_app/ui/shell/shell_layout_controller.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'fakes/fake_audio_player_service.dart';
import 'fakes/fake_spotify_api_service.dart';

/// After a restart, HarmonyOS returns a saved 1.0 as the int 1. The volume is
/// read while the app's first frame is built, so a failed cast there left
/// nothing but the error placeholder in the window.
void main() {
  testWidgets('the app opens with the volume saved at 100%', (tester) async {
    tester.view
      ..physicalSize = const Size(1440, 900)
      ..devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final paletteEnabled = ArtworkPalette.enabled;
    ArtworkPalette.enabled = false;
    addTearDown(() => ArtworkPalette.enabled = paletteEnabled);
    SharedPreferences.setMockInitialValues({
      'sp_volume': 1,
      'shell_sidebar_width': 300,
    });
    final storage = await StorageService.init();
    final audio = FakeAudioPlayerService();
    await tester.pumpWidget(
      FlutifyApp(
        storageService: storage,
        audioEngine: audio,
        emePlayer: EmePlayer(),
        spotifyApiService: FakeSpotifyApiService(storage.auth),
      ),
    );
    await tester.pump(const Duration(milliseconds: 100));

    expect(tester.takeException(), isNull);
    expect(find.byType(MainShell), findsOneWidget);
    expect(storage.playback.volume, 1.0);
  });

  test('volume: whole numbers, fractions, and nothing usable', () async {
    for (final (stored, expected) in <(Object, double)>[
      (0, 0.0),
      (1, 1.0),
      (0.35, 0.35),
      ('1', 0.8),
    ]) {
      SharedPreferences.setMockInitialValues({'sp_volume': stored});
      final storage = await StorageService.init();
      expect(storage.playback.volume, expected, reason: '$stored');
    }
  });

  testWidgets('the sidebar keeps a whole-number width and what follows it', (
    tester,
  ) async {
    SharedPreferences.setMockInitialValues({
      'shell_sidebar_width': 300,
      'shell_sidebar_collapsed': true,
    });
    final layout = ShellLayoutController();
    addTearDown(layout.dispose);
    await tester.pump();

    expect(layout.sidebarWidth, 300.0);
    expect(layout.sidebarCollapsed, isTrue);
  });
}
