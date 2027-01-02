import 'dart:typed_data';

import 'package:flutify_app/core/utils/artwork_palette.dart';
import 'package:flutify_app/l10n/app_locale.dart';
import 'package:flutify_app/models/watch_feed.dart';
import 'package:flutify_app/providers/library_provider.dart';
import 'package:flutify_app/providers/playback_provider.dart';
import 'package:flutify_app/providers/preferences_provider.dart';
import 'package:flutify_app/services/media_controls/media_controls_sync.dart';
import 'package:flutify_app/services/media_controls/system_media_controls.dart';
import 'package:flutify_app/services/spotify_api_service.dart';
import 'package:flutify_app/services/storage_service.dart';
import 'package:flutify_app/services/watchfeed/preview_player.dart';
import 'package:flutify_app/ui/screens/detail/album_detail_screen.dart';
import 'package:flutify_app/ui/screens/watchfeed/watch_feed_screen.dart';
import 'package:flutify_app/ui/shell/shell_chrome.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../fakes/fake_audio_player_service.dart';
import '../support/recording_media_controls.dart';
import 'support/dart_watch_feed_parser.dart';
import 'watch_feed_fixtures.dart';

/// A preview player stand-in that records calls (the test environment has no
/// audio platform implementation).
class FakePreviewPlayer extends ChangeNotifier
    implements WatchFeedPreviewPlayer {
  final List<String> played = [];
  int pauses = 0;
  bool _playing = false;
  String? _url;
  bool _muted = false;

  @override
  final ValueNotifier<Duration> position = ValueNotifier(Duration.zero);

  @override
  Duration get duration => const Duration(seconds: 30);
  @override
  String? get currentUrl => _url;
  @override
  bool get muted => _muted;
  @override
  bool get isPlaying => _playing;
  @override
  bool get isLoading => false;

  @override
  Future<void> play(WatchFeedAudio audio) async {
    played.add(audio.url);
    _url = audio.url;
    _playing = true;
    notifyListeners();
  }

  @override
  Future<void> pause() async {
    pauses++;
    _playing = false;
    notifyListeners();
  }

  @override
  Future<void> resume() async {
    _playing = true;
    notifyListeners();
  }

  @override
  Future<void> toggle() => _playing ? pause() : resume();

  final List<Duration> seeks = [];

  @override
  Future<void> seek(Duration to) async {
    seeks.add(to);
    position.value = to;
  }

  double baseVolume = 1;

  @override
  void setBaseVolume(double value) => baseVolume = value;

  @override
  void setMuted(bool value) {
    _muted = value;
    notifyListeners();
  }

  @override
  Future<void> stop() async {
    _url = null;
    _playing = false;
    notifyListeners();
  }
}

/// Main player stand-in: only tracks whether it is playing, to simulate the
/// user pressing play on the album page.
class _MainPlayback extends PlaybackProvider {
  _MainPlayback(super.audio, super.storage);

  bool playing = false;

  @override
  bool get isPlaying => playing;
  @override
  bool get isPlaybackActive => playing;

  @override
  Future<void> pause() async {
    playing = false;
    notifyListeners();
  }

  @override
  Future<void> togglePlayPause() async {
    playing = !playing;
    notifyListeners();
  }
}

void main() {
  setUp(() => ArtworkPalette.enabled = false);
  tearDown(() => ArtworkPalette.enabled = true);

  /// Two main feed items (no video, so the test does not create a WebView) + one
  /// related feed; one item in the #tag feed.
  Future<
    ({
      FakePreviewPlayer player,
      StorageService storage,
      List<String> feeds,
      _MainPlayback playback,
    })
  >
  pump(WidgetTester tester, {bool onboardingShown = true}) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(420, 860);
    addTearDown(tester.view.reset);
    SharedPreferences.setMockInitialValues({
      'sp_access_token': 'token',
      'watch_feed_onboarding_shown': onboardingShown,
      'watch_feed_pivot_hint_shown': true,
    });
    final storage = await StorageService.init();
    final feeds = <String>[];
    final api = SpotifyApiService(
      storage.auth,
      MockClient((request) async {
        final spec = request.bodyBytes;
        final body = String.fromCharCodes(spec);
        feeds.add(body);
        final Uint8List bytes;
        if (body.contains('h3')) {
          bytes = feedResponse(items: [previewItem('n1', name: 'Nested')]);
        } else if (body.contains('assoc')) {
          bytes = feedResponse(items: [previewItem('s1', name: 'Side')]);
        } else {
          bytes = feedResponse(
            items: [
              previewItem('t1', name: 'First', withAlbum: true),
              previewItem('t2', name: 'Second'),
            ],
            headerTitles: ['Similar to First', '#folk'],
            associated: ['spotify:watch-feed:discovery-feed:assoc'],
          );
        }
        return http.Response.bytes(bytes, 200);
      }),
      const DartWatchFeedDecoder(),
    );
    final prefs = PreferencesProvider(storage.preferences);
    final library = LibraryProvider(storage.library);
    final player = FakePreviewPlayer();
    final audio = FakeAudioPlayerService();
    final playback = _MainPlayback(audio, storage.playback);
    addTearDown(() {
      prefs.dispose();
      library.dispose();
      player.dispose();
      playback.dispose();
      audio.dispose();
    });
    await tester.pumpWidget(
      MultiProvider(
        providers: [
          Provider<SpotifyApiService>.value(value: api),
          ChangeNotifierProvider.value(value: prefs),
          ChangeNotifierProvider.value(value: library),
          ChangeNotifierProvider<PlaybackProvider>.value(value: playback),
        ],
        child: MaterialApp(
          locale: const Locale('en'),
          supportedLocales: AppLocale.supportedLocales,
          localizationsDelegates: AppLocale.delegates,
          home: WatchFeedScreen(
            feedUri: 'spotify:watch-feed:discovery-feed:main',
            title: '#entry',
            player: player,
          ),
        ),
      ),
    );
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 50));
    return (player: player, storage: storage, feeds: feeds, playback: playback);
  }

  /// Overlay components enter one after another (200ms × index + 400ms).
  Future<void> settle(WidgetTester tester) async {
    for (var i = 0; i < 12; i++) {
      await tester.pump(const Duration(milliseconds: 100));
    }
  }

  testWidgets('加载首页：显示曲目行与 #标签，播放首条试听，顶栏换成服务端标题', (tester) async {
    final env = await pump(tester);
    await settle(tester);
    expect(find.text('First'), findsOneWidget);
    expect(find.text('#autumn'), findsWidgets);
    expect(env.player.played, ['https://p.scdn.co/mp3-preview/pt1']);
    expect(find.text('Similar to First'), findsOneWidget);
  });

  testWidgets('上滑到下一条：切换试听', (tester) async {
    final env = await pump(tester);
    await settle(tester);
    await tester.fling(find.text('First'), const Offset(0, -500), 2000);
    await settle(tester);
    expect(env.player.played.last, 'https://p.scdn.co/mp3-preview/pt2');
    expect(find.text('Second'), findsOneWidget);
  });

  testWidgets('轻点画面暂停 / 继续', (tester) async {
    final env = await pump(tester);
    await settle(tester);
    await tester.tap(find.byKey(const Key('watch-feed-gesture-layer')).first);
    await tester.pump(const Duration(milliseconds: 400));
    expect(env.player.isPlaying, isFalse);
    expect(find.byIcon(Icons.play_arrow_rounded), findsOneWidget);
    await tester.tap(find.byKey(const Key('watch-feed-gesture-layer')).first);
    await tester.pump(const Duration(milliseconds: 400));
    expect(env.player.isPlaying, isTrue);
  });

  testWidgets('左右滑到关联 feed：标题换成对应 #标签', (tester) async {
    await pump(tester);
    await settle(tester);
    await tester.fling(
      find.byType(PageView).first,
      const Offset(-400, 0),
      2000,
    );
    await settle(tester);
    expect(find.text('#folk'), findsOneWidget);
    expect(find.text('Side'), findsOneWidget);
  });

  testWidgets('点 #标签进入该标签的 feed，上一层试听暂停', (tester) async {
    final env = await pump(tester);
    await settle(tester);
    await tester.tap(find.byKey(const ValueKey('watch-feed-hashtag-h3')).first);
    await settle(tester);
    expect(env.player.pauses, greaterThan(0));
    // The covered layer below is offstage.
    expect(find.byType(WatchFeedScreen, skipOffstage: false), findsNWidgets(2));
    expect(find.text('Nested'), findsOneWidget);
  });

  testWidgets('首次进入显示竖滑引导，点击后消失并记住', (tester) async {
    final env = await pump(tester, onboardingShown: false);
    await settle(tester);
    final hint = find.byKey(const Key('watch-feed-vertical-hint'));
    expect(hint, findsOneWidget);
    expect(find.text('Swipe up to see more'), findsOneWidget);
    await tester.tap(hint);
    await tester.pump();
    expect(hint, findsNothing);
    expect(env.storage.preferences.watchFeedOnboardingShown, isTrue);
  });

  testWidgets('切到后台暂停试听，回到前台继续', (tester) async {
    final env = await pump(tester);
    await settle(tester);
    expect(env.player.isPlaying, isTrue);

    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.hidden);
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.paused);
    await tester.pump();
    expect(env.player.isPlaying, isFalse);

    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.hidden);
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    await tester.pump();
    expect(env.player.isPlaying, isTrue);
  });

  testWidgets('手动暂停后切到后台再回来，保持暂停', (tester) async {
    final env = await pump(tester);
    await settle(tester);
    await tester.tap(find.byKey(const Key('watch-feed-gesture-layer')).first);
    await tester.pump(const Duration(milliseconds: 400));
    expect(env.player.isPlaying, isFalse);

    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.hidden);
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.paused);
    await tester.pump();
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.hidden);
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    await tester.pump();
    expect(env.player.isPlaying, isFalse);
  });

  testWidgets('点左下角曲目行：进入所在专辑并定位到这首，试听暂停', (tester) async {
    final env = await pump(tester);
    await settle(tester);
    await tester.tap(find.byKey(const Key('watch-feed-entity-row')).first);
    await settle(tester);
    final album = tester.widget<AlbumDetailScreen>(
      find.byType(AlbumDetailScreen),
    );
    expect(album.album.id, 'albt1');
    expect(album.album.name, 'Album of First');
    expect(album.focusTrack?.id, 't1');
    expect(env.player.isPlaying, isFalse);
    // No discovery feed above the album page any more: withdraw the "hide bottom
    // navigation" request.
    final navigator = tester.state<NavigatorState>(find.byType(Navigator));
    expect(ShellChrome.instance.hiddenFor(navigator), isFalse);

    // Back to the feed: the preview resumes.
    await tester.pageBack();
    await settle(tester);
    expect(find.byType(AlbumDetailScreen), findsNothing);
    expect(env.player.isPlaying, isTrue);
    expect(ShellChrome.instance.hiddenFor(navigator), isTrue);
  });

  testWidgets('发现流是当前页时请求隐藏底部导航，离开后撤回', (tester) async {
    await pump(tester);
    await settle(tester);
    final navigator = tester.state<NavigatorState>(find.byType(Navigator));
    expect(ShellChrome.instance.hiddenFor(navigator), isTrue);

    await tester.pumpWidget(const SizedBox());
    await tester.pump();
    expect(ShellChrome.instance.hiddenFor(navigator), isFalse);
  });

  testWidgets('在专辑页点了播放再返回：试听不打断主播放，上滑到下一首才接管', (tester) async {
    final env = await pump(tester);
    await settle(tester);
    await tester.tap(find.byKey(const Key('watch-feed-entity-row')).first);
    await settle(tester);
    // The user starts playback on the album page.
    env.playback.playing = true;

    await tester.pageBack();
    await settle(tester);
    expect(env.playback.playing, isTrue, reason: '主播放不被暂停');
    expect(env.player.isPlaying, isFalse, reason: '试听保持暂停');
    expect(env.player.played, ['https://p.scdn.co/mp3-preview/pt1']);

    await tester.fling(find.text('First'), const Offset(0, -500), 2000);
    await settle(tester);
    expect(env.playback.playing, isFalse, reason: '翻到下一首后 feed 接管');
    expect(env.player.isPlaying, isTrue);
    expect(env.player.played.last, 'https://p.scdn.co/mp3-preview/pt2');
  });

  group('系统媒体卡片', () {
    Future<
      ({
        FakePreviewPlayer player,
        RecordingMediaControls card,
        _MainPlayback playback,
      })
    >
    pumpWithCard(WidgetTester tester) async {
      final env = await pump(tester);
      final card = RecordingMediaControls();
      final sync = MediaControlsSync(env.playback, card);
      addTearDown(sync.dispose);
      await settle(tester);
      return (player: env.player, card: card, playback: env.playback);
    }

    testWidgets('跟着滑动换内容，系统的切歌键翻条目', (tester) async {
      final env = await pumpWithCard(tester);
      expect(env.card.track?.title, 'First');
      expect(env.card.track?.artist, 'Discovery');
      expect(env.card.playback.canPrevious, isFalse);
      expect(env.card.playback.canNext, isTrue);

      env.card.press(MediaButton.next);
      await settle(tester);
      expect(find.text('Second'), findsOneWidget);
      expect(env.card.track?.title, 'Second');
      expect(env.card.playback.canPrevious, isTrue);
      expect(env.card.playback.canNext, isFalse);

      // The related feed beside it
      await tester.fling(
        find.byType(PageView).first,
        const Offset(-400, 0),
        2000,
      );
      await settle(tester);
      expect(env.card.track?.title, 'Side');

      await tester.pumpWidget(const SizedBox());
      await tester.pump();
      expect(env.card.track, isNull, reason: '没有别的歌');
    });

    testWidgets('#标签的 feed 接手卡片，返回后还给上一层', (tester) async {
      final env = await pumpWithCard(tester);
      await tester.tap(
        find.byKey(const ValueKey('watch-feed-hashtag-h3')).first,
      );
      await settle(tester);
      expect(env.card.track?.title, 'Nested');
      await tester.pageBack();
      await settle(tester);
      expect(find.text('Nested'), findsNothing);
      expect(env.card.track?.title, 'First');
      expect(env.card.playback.playing, isTrue);
    });

    testWidgets('盖上专辑页时交还，回来再接手', (tester) async {
      final env = await pumpWithCard(tester);
      await tester.tap(find.byKey(const Key('watch-feed-entity-row')).first);
      await settle(tester);
      expect(env.card.track, isNull);
      env.card.press(MediaButton.next);
      await settle(tester);
      expect(env.player.played, hasLength(1));

      await tester.pageBack();
      await settle(tester);
      expect(env.card.track?.title, 'First');
    });

    testWidgets('在后台从系统开始放歌，回来时试听不插进来', (tester) async {
      final env = await pumpWithCard(tester);
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
      await tester.pump();
      expect(env.card.track?.title, 'First', reason: '拉下通知栏不算后台');
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.hidden);
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.paused);
      await tester.pump();
      expect(env.card.track, isNull);
      env.card.press(MediaButton.play);
      await tester.pump();
      expect(env.playback.playing, isTrue);

      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.hidden);
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
      await settle(tester);
      expect(env.playback.playing, isTrue);
      expect(env.player.isPlaying, isFalse);

      await tester.fling(find.text('First'), const Offset(0, -500), 2000);
      await settle(tester);
      expect(env.playback.playing, isFalse);
      expect(env.card.track?.title, 'Second');
    });
  });
}
