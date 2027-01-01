import 'package:flutify_app/core/utils/artwork_palette.dart';
import 'package:flutify_app/main.dart';
import 'package:flutify_app/models/home_feed.dart';
import 'package:flutify_app/services/auth/playplay_desktop_auth_service.dart';
import 'package:flutify_app/services/eme/eme_player.dart';
import 'package:flutify_app/services/pathfinder/pathfinder_client.dart';
import 'package:flutify_app/services/playplay/playplay_native_ffi.dart';
import 'package:flutify_app/services/spotify_api_service.dart';
import 'package:flutify_app/services/storage_service.dart';
import 'package:flutify_app/ui/screens/auth/desktop_oauth_screen.dart';
import 'package:flutify_app/ui/screens/home/home_screen.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../fakes/controlled_home_api.dart';
import '../fakes/fake_audio_player_service.dart';
import '../fakes/fake_track_audio_source.dart';
import '../fixtures/sample_home.dart';

void main() {
  for (final width in [390.0, 1280.0]) {
    testWidgets('home refresh button works at width $width', (tester) async {
      final api = await pumpHome(tester, width, SampleHome.feed);
      await tester.tap(find.byTooltip('刷新首页'));
      await tester.pump();
      expect(api.requests, hasLength(2));
      expect(
        tester
            .widget<IconButton>(
              find.widgetWithIcon(IconButton, Icons.refresh_rounded),
            )
            .onPressed,
        isNull,
      );
      api.requests.last.result.completeError(StateError('offline'));
      await tester.pump(const Duration(milliseconds: 500));
      expect(find.text('刷新失败，请检查网络后重试。'), findsOneWidget);
      expect(find.text('已点赞的歌曲'), findsWidgets);
      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pump(const Duration(seconds: 11));
    });
  }

  testWidgets('pull to refresh works with an empty short feed', (tester) async {
    final api = await pumpHome(tester, 390, HomeFeed.empty);
    final scroll = find.descendant(
      of: find.byType(HomeScreen),
      matching: find.byType(CustomScrollView),
    );
    await tester.drag(scroll, const Offset(0, 400));
    await tester.pump();
    await tester.pump(const Duration(seconds: 1));
    expect(api.requests, hasLength(2));
    api.requests.last.result.complete(SampleHome.feed);
    await tester.pump(const Duration(seconds: 1));
    await tester.pump(const Duration(seconds: 1));
    expect(find.text('已点赞的歌曲'), findsWidgets);
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pump(const Duration(seconds: 11));
  });

  testWidgets('resume retries an empty failed feed once, preserving success', (
    tester,
  ) async {
    final api = await pumpHome(tester, 390, HomeFeed.empty);
    await tester.tap(find.byTooltip('刷新首页'));
    await tester.pump();
    api.requests.last.result.completeError(StateError('offline'));
    await tester.pump(const Duration(milliseconds: 100));
    Future<void> resume() async {
      for (final state in [
        AppLifecycleState.inactive,
        AppLifecycleState.hidden,
        AppLifecycleState.paused,
        AppLifecycleState.hidden,
        AppLifecycleState.inactive,
        AppLifecycleState.resumed,
      ]) {
        tester.binding.handleAppLifecycleStateChanged(state);
      }
      await tester.pump(const Duration(seconds: 1));
    }

    await resume();
    expect(api.requests, hasLength(3));
    api.requests.last.result.complete(SampleHome.feed);
    await tester.pump(const Duration(seconds: 1));
    await resume();
    expect(api.requests, hasLength(3));
    expect(find.text('已点赞的歌曲'), findsWidgets);
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pump(const Duration(seconds: 11));
  });

  testWidgets(
    'lost grant at startup shows Web fallback without opening OAuth',
    (tester) async {
      SharedPreferences.setMockInitialValues({});
      final storage = await StorageService.init();
      final store = storage.auth;
      await store.markDesktopSession();
      await store.setUsername('me');
      await store.setDisplayName('Test');
      await store.setSpDc('test-cookie');
      await store.setPlayPlayCredentials(
        owner: 'me',
        refreshToken: 'refresh',
        dpopPem: 'bad',
        accessToken: '',
        accessExpiryMs: 0,
      );
      final desktop = PlayPlayDesktopAuthService(
        store,
        isEnabled: () => true,
        sign: (_, _, _, {nonce}) => throw const DpopSigningException(-3),
      );
      await desktop.prepareForRead();
      for (final restart in [false, true]) {
        final session = restart ? await StorageService.init() : storage;
        final auth = restart
            ? PlayPlayDesktopAuthService(session.auth, isEnabled: () => true)
            : desktop;
        expect(auth.playbackStatus, DesktopPlaybackStatus.webFallback);
        final api = ControlledHomeApi(session.auth);
        await tester.pumpWidget(
          FlutifyApp(
            storageService: session,
            audioEngine: FakeAudioPlayerService(),
            emePlayer: EmePlayer(),
            spotifyApiService: api,
            playPlayDesktopAuth: auth,
            trackAudioLoader: FakeTrackAudioSource(),
          ),
        );
        api.requests.single.result.complete(HomeFeed.empty);
        for (var i = 0; i < 5; i++) {
          await tester.pump(const Duration(milliseconds: 100));
        }
        expect(
          find.textContaining('已切换至 Web API'),
          restart ? findsNothing : findsOneWidget,
        );
        expect(find.byType(DesktopOAuthScreen), findsNothing);
        expect(find.byType(HomeScreen), findsOneWidget);
        await tester.pumpWidget(const SizedBox.shrink());
        await tester.pump(const Duration(seconds: 11));
      }
    },
  );

  testWidgets('empty home error state shows a concise error summary', (
    tester,
  ) async {
    ArtworkPalette.enabled = false;
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(390, 900);
    addTearDown(tester.view.reset);
    SharedPreferences.setMockInitialValues({});
    final storage = await StorageService.init();
    final api = ControlledHomeApi(storage.auth);
    await tester.pumpWidget(
      FlutifyApp(
        storageService: storage,
        audioEngine: FakeAudioPlayerService(),
        emePlayer: EmePlayer(),
        spotifyApiService: api,
        trackAudioLoader: FakeTrackAudioSource(),
      ),
    );
    api.requests.single.result.completeError(
      const SpotifyDataException('Bearer DUMMY_TOKEN sp_dc=secret', 403),
    );
    for (var i = 0; i < 5; i++) {
      await tester.pump(const Duration(milliseconds: 100));
    }
    expect(find.text('无法加载推荐内容'), findsOneWidget);
    expect(find.textContaining('HTTP 403'), findsOneWidget);
    expect(find.textContaining('DUMMY_TOKEN'), findsNothing);
    expect(find.textContaining('secret'), findsNothing);
    await tester.tap(find.byTooltip('刷新首页'));
    await tester.pump();
    api.requests.last.result.completeError(
      SpotifyDataException.fromPathfinder(
        const PathfinderException('home', 200, 'private', hashStale: true),
      ),
    );
    await tester.pump(const Duration(milliseconds: 500));
    expect(find.textContaining('请更新 Flutify'), findsWidgets);
    expect(find.textContaining('private'), findsNothing);
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pump(const Duration(seconds: 11));
  });
}

Future<ControlledHomeApi> pumpHome(
  WidgetTester tester,
  double width,
  HomeFeed feed,
) async {
  ArtworkPalette.enabled = false;
  tester.view.devicePixelRatio = 1;
  tester.view.physicalSize = Size(width, 900);
  addTearDown(tester.view.reset);
  SharedPreferences.setMockInitialValues({});
  final storage = await StorageService.init();
  final api = ControlledHomeApi(storage.auth);
  await tester.pumpWidget(
    FlutifyApp(
      storageService: storage,
      audioEngine: FakeAudioPlayerService(),
      emePlayer: EmePlayer(),
      spotifyApiService: api,
      trackAudioLoader: FakeTrackAudioSource(),
    ),
  );
  api.requests.single.result.complete(feed);
  for (var i = 0; i < 5; i++) {
    await tester.pump(const Duration(milliseconds: 100));
  }
  return api;
}
