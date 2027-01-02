import 'dart:async';

import 'package:flutify_app/core/platform/tv_mode.dart';
import 'package:flutify_app/core/utils/artwork_palette.dart';
import 'package:flutify_app/l10n/app_locale.dart';
import 'package:flutify_app/models/track.dart';
import 'package:flutify_app/models/watch_feed.dart';
import 'package:flutify_app/providers/library_provider.dart';
import 'package:flutify_app/providers/playback_provider.dart';
import 'package:flutify_app/services/media_controls/media_controls_sync.dart';
import 'package:flutify_app/services/media_controls/system_media_controls.dart';
import 'package:flutify_app/services/spotify_api_service.dart';
import 'package:flutify_app/services/storage_service.dart';
import 'package:flutify_app/ui/tv/pages/tv_watch_feed_page.dart';
import 'package:flutify_app/ui/tv/tv_playback.dart';
import 'package:flutify_app/ui/tv/tv_remote.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../fakes/fake_audio_player_service.dart';
import '../../support/recording_media_controls.dart';
import '../../watchfeed/support/dart_watch_feed_parser.dart';
import '../../watchfeed/watch_feed_screen_test.dart' show FakePreviewPlayer;

const LogicalKeyboardKey _ok = LogicalKeyboardKey.select;
const LogicalKeyboardKey _down = LogicalKeyboardKey.arrowDown;
const LogicalKeyboardKey _up = LogicalKeyboardKey.arrowUp;
const LogicalKeyboardKey _playPause = LogicalKeyboardKey.mediaPlayPause;

/// The song behind the feed.
class _Song extends PlaybackProvider {
  _Song(super.audio, super.storage);

  bool playing = true;

  @override
  SpotifyTrack? get currentTrack => const SpotifyTrack(
    id: 'song',
    name: 'The song',
    uri: 'spotify:track:song',
    durationMs: 200000,
  );
  @override
  bool get isPlaying => playing;
  @override
  bool get isPlaybackActive => playing;

  void play(bool value) {
    playing = value;
    notifyListeners();
  }

  @override
  Future<void> pause() async => play(false);
  @override
  Future<void> togglePlayPause() async => play(!playing);
}

WatchFeedItem _item(int i) => WatchFeedItem(
  id: 'item$i',
  uri: 'spotify:track:t$i',
  visual: const WatchFeedVisual(kind: WatchFeedVisualKind.trackPreview),
  audio: WatchFeedAudio(url: 'https://p.scdn.co/clip$i'),
  creator: const WatchFeedCreator(uri: 'spotify:artist:a1', name: 'Artist One'),
  entityRow: WatchFeedEntityRow(title: 'Clip $i', playUri: 'spotify:track:t$i'),
);

void main() {
  setUp(() {
    ArtworkPalette.enabled = false;
    TvMode.debugSet(active: true);
  });
  tearDown(() {
    ArtworkPalette.enabled = true;
    TvMode.debugSet(active: false);
  });

  Future<
    ({
      FakePreviewPlayer clip,
      _Song song,
      RecordingMediaControls card,
      NavigatorState navigator,
    })
  >
  open(WidgetTester tester) async {
    tester.view.physicalSize = const Size(1920, 1080);
    tester.view.devicePixelRatio = 2;
    addTearDown(tester.view.reset);
    SharedPreferences.setMockInitialValues({});
    final storage = await StorageService.init();
    final api = SpotifyApiService(
      storage.auth,
      MockClient((_) async => http.Response('{"items":[]}', 200)),
      const DartWatchFeedDecoder(),
    );
    final audio = FakeAudioPlayerService();
    final song = _Song(audio, storage.playback);
    final library = LibraryProvider(storage.library);
    final clip = FakePreviewPlayer();
    final card = RecordingMediaControls();
    final sync = MediaControlsSync(song, card);
    addTearDown(() {
      sync.dispose();
      song.dispose();
      library.dispose();
      audio.dispose();
    });
    final navigator = GlobalKey<NavigatorState>();
    await tester.pumpWidget(
      MultiProvider(
        providers: [
          Provider<SpotifyApiService>.value(value: api),
          ChangeNotifierProvider<PlaybackProvider>.value(value: song),
          ChangeNotifierProvider.value(value: library),
        ],
        child: MaterialApp(
          navigatorKey: navigator,
          locale: const Locale('en'),
          supportedLocales: AppLocale.supportedLocales,
          localizationsDelegates: AppLocale.delegates,
          builder: (_, child) =>
              TvRemote(playback: TvPlayback.new, child: child!),
          home: const SizedBox.shrink(),
        ),
      ),
    );
    expect(card.track?.title, 'The song');
    unawaited(
      navigator.currentState!.push(
        MaterialPageRoute<void>(
          builder: (_) => TvWatchFeedPage(
            feedUri: 'spotify:watch-feed:artist:a1',
            title: 'Artist One',
            initialPage: WatchFeedEntityPage(
              items: [for (var i = 1; i <= 3; i++) _item(i)],
              totalCount: 3,
            ),
            player: clip,
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    return (
      clip: clip,
      song: song,
      card: card,
      navigator: navigator.currentState!,
    );
  }

  Future<void> key(WidgetTester tester, LogicalKeyboardKey key) async {
    await tester.sendKeyEvent(key);
    await tester.pumpAndSettle();
  }

  Route<void> page() =>
      MaterialPageRoute<void>(builder: (_) => const Scaffold());

  testWidgets('the card shows the clip and gets the song back', (tester) async {
    final env = await open(tester);
    expect(env.song.playing, isFalse);
    expect(env.card.track?.title, 'Clip 1');
    expect(env.card.track?.artist, 'Discovery · Artist One');
    expect(env.card.playback.playing, isTrue);
    expect(env.card.playback.canPrevious, isFalse);

    await key(tester, _down);
    expect(env.card.track?.title, 'Clip 2');
    expect(env.card.playback.canPrevious, isTrue);
    await key(tester, _up);
    expect(env.card.track?.title, 'Clip 1');

    env.navigator.pop();
    await tester.pumpAndSettle();
    expect(env.card.track?.title, 'The song');
    expect(env.song.playing, isFalse);
  });

  testWidgets('pause pauses the clip, with the card, the remote and OK', (
    tester,
  ) async {
    final env = await open(tester);
    env.card.press(MediaButton.pause);
    await tester.pumpAndSettle();
    expect(env.clip.isPlaying, isFalse);
    expect(env.clip.muted, isFalse);
    expect(env.card.track?.title, 'Clip 1');
    expect(env.card.playback.playing, isFalse);

    await key(tester, _playPause);
    expect(env.clip.isPlaying, isTrue);
    await key(tester, LogicalKeyboardKey.mediaPause);
    expect(env.clip.isPlaying, isFalse);
    await key(tester, LogicalKeyboardKey.mediaPlay);
    expect(env.clip.isPlaying, isTrue);
    await key(tester, _ok);
    expect(env.clip.isPlaying, isFalse);
    expect(env.card.playback.playing, isFalse);
    expect(env.song.playing, isFalse);
  });

  testWidgets('the remote goes to the next clip and through this one', (
    tester,
  ) async {
    final env = await open(tester);
    await key(tester, LogicalKeyboardKey.mediaTrackNext);
    expect(env.card.track?.title, 'Clip 2');
    env.card.press(MediaButton.next);
    await tester.pumpAndSettle();
    expect(env.card.track?.title, 'Clip 3');
    expect(env.card.playback.canNext, isFalse);
    await key(tester, LogicalKeyboardKey.mediaTrackPrevious);
    expect(env.card.track?.title, 'Clip 2');

    await key(tester, LogicalKeyboardKey.mediaFastForward);
    expect(env.clip.seeks.last, const Duration(seconds: 10));
    await key(tester, LogicalKeyboardKey.mediaRewind);
    expect(env.clip.seeks.last, Duration.zero);
  });

  testWidgets('a page on top gets the song, and the feed comes back', (
    tester,
  ) async {
    final env = await open(tester);
    unawaited(env.navigator.push(page()));
    await tester.pumpAndSettle();
    expect(env.clip.isPlaying, isFalse);
    expect(env.card.track?.title, 'The song');
    env.navigator.pop();
    await tester.pumpAndSettle();
    expect(env.clip.isPlaying, isTrue);
    expect(env.card.track?.title, 'Clip 1');

    // A song started there plays on until the next clip
    unawaited(env.navigator.push(page()));
    await tester.pumpAndSettle();
    await key(tester, _playPause);
    expect(env.song.playing, isTrue);
    env.navigator.pop();
    await tester.pumpAndSettle();
    expect(env.clip.isPlaying, isFalse);
    expect(env.card.track?.title, 'The song');
    await key(tester, _playPause);
    expect(env.song.playing, isFalse);
    env.song.play(true);
    await key(tester, _down);
    expect(env.song.playing, isFalse);
    expect(env.card.track?.title, 'Clip 2');
    expect(env.card.playback.playing, isTrue);
  });

  testWidgets('a menu on top leaves the clip alone', (tester) async {
    final env = await open(tester);
    unawaited(
      env.navigator.push(
        PageRouteBuilder<void>(
          opaque: false,
          pageBuilder: (_, _, _) => const SizedBox.shrink(),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(env.clip.isPlaying, isTrue);
    expect(env.card.track?.title, 'Clip 1');
  });

  testWidgets('in the background the system has the song', (tester) async {
    final env = await open(tester);
    addTearDown(
      () => tester.binding.handleAppLifecycleStateChanged(
        AppLifecycleState.resumed,
      ),
    );
    for (final state in [
      AppLifecycleState.inactive,
      AppLifecycleState.hidden,
      AppLifecycleState.paused,
    ]) {
      tester.binding.handleAppLifecycleStateChanged(state);
    }
    await tester.pump();
    expect(env.clip.isPlaying, isFalse);
    expect(env.card.track?.title, 'The song');
    for (final state in [
      AppLifecycleState.hidden,
      AppLifecycleState.inactive,
      AppLifecycleState.resumed,
    ]) {
      tester.binding.handleAppLifecycleStateChanged(state);
    }
    await tester.pumpAndSettle();
    expect(env.clip.isPlaying, isTrue);
    expect(env.card.track?.title, 'Clip 1');
  });
}
