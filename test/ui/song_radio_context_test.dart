import 'package:flutify_app/core/utils/artwork_palette.dart';
import 'package:flutify_app/l10n/app_locale.dart';
import 'package:flutify_app/models/playback_context.dart';
import 'package:flutify_app/models/playlist.dart';
import 'package:flutify_app/models/track.dart';
import 'package:flutify_app/providers/appearance_provider.dart';
import 'package:flutify_app/providers/connect_provider.dart';
import 'package:flutify_app/providers/library_provider.dart';
import 'package:flutify_app/providers/playback_provider.dart';
import 'package:flutify_app/providers/preferences_provider.dart';
import 'package:flutify_app/services/backup/playlist_backup_service.dart';
import 'package:flutify_app/services/spotify_api_service.dart';
import 'package:flutify_app/services/storage_service.dart';
import 'package:flutify_app/ui/screens/detail/playlist_detail_screen.dart';
import 'package:flutify_app/ui/screens/detail/widgets/collection_widgets.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../fakes/fake_audio_player_service.dart';
import '../fakes/fake_spotify_api_service.dart';
import '../fakes/fake_track_audio_source.dart';

/// The playlist page opened by `前往歌曲电台`: playing from here reports song
/// radio as the source, not a regular playlist.
void main() {
  setUp(() => ArtworkPalette.enabled = false);
  tearDown(ArtworkPalette.clear);

  const seed = SpotifyTrack(
    id: 'seed',
    uri: 'spotify:track:seed',
    name: 'Lemon',
  );
  const radio = SpotifyPlaylist(
    id: 'radio',
    name: 'Lemon Radio',
    tracks: [SpotifyTrack(id: 'r1', name: 'Radio Song')],
    totalTracks: 1,
  );

  Future<PlaybackContext> playButtonContext(
    WidgetTester tester,
    PlaylistDetailScreen page,
  ) async {
    tester.view.physicalSize = const Size(1280, 900);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    SharedPreferences.setMockInitialValues({});
    final storage = await StorageService.init();
    final appearance = AppearanceProvider(storage.preferences);
    final playback = PlaybackProvider(
      FakeAudioPlayerService(),
      storage.playback,
      audioLoader: FakeTrackAudioSource(),
    );
    final library = LibraryProvider(storage.library);
    addTearDown(appearance.dispose);
    addTearDown(playback.dispose);
    addTearDown(library.dispose);
    await tester.pumpWidget(
      MultiProvider(
        providers: [
          Provider<SpotifyApiService>.value(
            value: FakeSpotifyApiService(storage.auth),
          ),
          ChangeNotifierProvider.value(value: library),
          ChangeNotifierProvider.value(value: playback),
          ChangeNotifierProvider.value(value: appearance),
          Provider<ConnectProvider?>.value(value: null),
          Provider<PlaylistBackupService?>.value(value: null),
          Provider<PreferencesProvider?>.value(value: null),
        ],
        child: MaterialApp(
          locale: const Locale('zh'),
          localizationsDelegates: AppLocale.delegates,
          supportedLocales: AppLocale.supportedLocales,
          theme: appearance.theme(Brightness.dark),
          home: page,
        ),
      ),
    );
    await tester.pump();
    return tester
        .widget<ContextPlayButton>(find.byType(ContextPlayButton).first)
        .playbackContext;
  }

  testWidgets('song radio page plays as a radio named after the seed', (
    tester,
  ) async {
    final ctx = await playButtonContext(
      tester,
      PlaylistDetailScreen(playlist: radio, radioSeedName: seed.name),
    );
    expect(ctx.kind, PlaybackContextKind.radio);
    expect(ctx.name, 'Lemon');
    expect(ctx.uri, radio.contextUri);
  });

  testWidgets('an ordinary playlist page still plays as a playlist', (
    tester,
  ) async {
    final ctx = await playButtonContext(
      tester,
      const PlaylistDetailScreen(playlist: radio),
    );
    expect(ctx.kind, PlaybackContextKind.playlist);
    expect(ctx.name, 'Lemon Radio');
  });
}
