import 'dart:async';

import 'package:flutify_app/core/utils/artwork_palette.dart';
import 'package:flutify_app/main.dart';
import 'package:flutify_app/models/album.dart';
import 'package:flutify_app/models/artist.dart';
import 'package:flutify_app/models/track.dart';
import 'package:flutify_app/providers/playback_provider.dart';
import 'package:flutify_app/providers/preferences_provider.dart';
import 'package:flutify_app/services/eme/eme_player.dart';
import 'package:flutify_app/services/lyric_bridge/lyric_bridge_channel.dart';
import 'package:flutify_app/services/lyric_bridge/lyric_metadata_controls.dart';
import 'package:flutify_app/services/media_controls/system_media_controls.dart';
import 'package:flutify_app/services/platform_features/android_features.dart';
import 'package:flutify_app/services/platform_features/icon_menu.dart';
import 'package:flutify_app/services/platform_features/platform_feature_services.dart';
import 'package:flutify_app/services/storage_service.dart';
import 'package:flutify_app/theme/back_gesture_transitions.dart';
import 'package:flutify_app/ui/screens/detail/playlist_detail_screen.dart';
import 'package:flutify_app/ui/screens/main_shell.dart';
import 'package:flutify_app/ui/screens/player/full_player_sheet.dart';
import 'package:flutify_app/ui/screens/search/search_screen.dart';
import 'package:flutify_app/ui/screens/settings/sections/external_lyrics_section.dart';
import 'package:flutify_app/ui/screens/settings/sections/platform_features_section.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:just_audio/just_audio.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../fakes/fake_audio_player_service.dart';
import '../fakes/fake_spotify_api_service.dart';
import '../fakes/fake_track_audio_source.dart';

class _NoControls implements SystemMediaControls {
  @override
  Stream<MediaControlEvent> get events => const Stream.empty();
  @override
  bool get needsPeriodicTimeline => false;
  @override
  Future<void> setTrack(MediaTrackInfo? track) async {}
  @override
  Future<void> setPlayback(MediaPlaybackInfo info) async {}
  @override
  void dispose() {}
}

class _Bridge implements LyricBridgePlatform {
  @override
  bool hasBluetooth = true;
  @override
  bool keepsLiveLyrics = false;
  LiveLyricsStatus live = LiveLyricsStatus.blocked;
  int asked = 0;

  @override
  Future<LiveLyricsStatus> liveLyricsStatus() async => live;
  @override
  Future<void> allowLiveLyrics() async => asked++;
  @override
  Future<void> setLiveLyrics(
    LiveLyrics? lyrics, {
    required String channelName,
  }) async {}
  @override
  Future<bool> isFlyme() async => false;
  @override
  Future<void> setTicker(String? text) async {}
  @override
  Future<bool> hasBluetoothPermission() async => true;
  @override
  Future<void> requestBluetoothPermission() async {}
  @override
  Future<List<BluetoothAudioDevice>> connectedDevices() async => const [];
  @override
  Stream<List<BluetoothAudioDevice>> get devices => const Stream.empty();
}

Future<void> _settle(WidgetTester tester) async {
  // Playback animates continuously, so pumpAndSettle cannot be used.
  for (var i = 0; i < 12; i++) {
    await tester.pump(const Duration(milliseconds: 100));
  }
}

/// A choice in the icon menu, on a widget or in Shortcuts.
Future<void> _open(WidgetTester tester, String link) async {
  await tester.binding.defaultBinaryMessenger.handlePlatformMessage(
    'flutify/protocol',
    const StandardMethodCodec().encodeMethodCall(MethodCall('openLink', link)),
    (_) {},
  );
  await _settle(tester);
}

void main() {
  late FakeAudioPlayerService audio;
  late _Bridge bridge;
  late int sdk;

  Future<BuildContext> pumpApp(WidgetTester tester) async {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final paletteEnabled = ArtworkPalette.enabled;
    ArtworkPalette.enabled = false;
    addTearDown(() => ArtworkPalette.enabled = paletteEnabled);
    final messenger = tester.binding.defaultBinaryMessenger;
    const features = MethodChannel('flutify/android_features');
    const protocol = MethodChannel('flutify/protocol');
    messenger
      ..setMockMethodCallHandler(
        features,
        (call) async => call.method == 'sdk' ? sdk : 'present',
      )
      ..setMockMethodCallHandler(protocol, (_) async => '');
    addTearDown(() {
      messenger
        ..setMockMethodCallHandler(features, null)
        ..setMockMethodCallHandler(protocol, null);
    });
    SharedPreferences.setMockInitialValues({});
    final storage = await StorageService.init();
    audio = FakeAudioPlayerService();
    bridge = _Bridge();
    await tester.pumpWidget(
      FlutifyApp(
        storageService: storage,
        audioEngine: audio,
        emePlayer: EmePlayer(),
        spotifyApiService: FakeSpotifyApiService(storage.auth),
        trackAudioLoader: FakeTrackAudioSource(),
        lyricBridge: LyricMetadataControls(_NoControls(), bridge),
        platformFeatures: PlatformFeatureServices(
          iconMenu: IconMenu(storage.preferences),
          android: AndroidFeatures(),
        ),
      ),
    );
    await _settle(tester);
    return tester.element(find.byType(MainShell));
  }

  Future<void> finish(WidgetTester tester) async {
    await tester.pumpWidget(const SizedBox());
    await tester.pump(const Duration(seconds: 10));
  }

  setUp(() => sdk = 36);

  testWidgets('图标菜单：搜索和已点赞的歌曲会先收起盖着的播放页', (tester) async {
    final context = await pumpApp(tester);
    await context.read<PlaybackProvider>().playTrack(
      const SpotifyTrack(
        id: 'track',
        name: 'Track',
        durationMs: 180000,
        artists: [SpotifyArtist(id: 'artist', name: 'Artist')],
        album: SpotifyAlbum(id: 'album', name: 'Album'),
      ),
    );
    audio.stateController.add(PlayerState(true, ProcessingState.ready));
    await _settle(tester);
    Future<void> openPlayer() async {
      unawaited(FullPlayerSheet.show(tester.element(find.byType(MainShell))));
      await _settle(tester);
      expect(find.byType(FullPlayerSheet), findsOneWidget);
    }

    await openPlayer();
    await _open(tester, 'flutify:search');
    expect(find.byType(FullPlayerSheet), findsNothing);
    expect(find.byType(SearchScreen), findsOneWidget);

    await openPlayer();
    await _open(tester, 'flutify:likedSongs');
    expect(find.byType(FullPlayerSheet), findsNothing);
    expect(find.byType(PlaylistDetailScreen), findsOneWidget);
    await finish(tester);
  });

  testWidgets('继续播放：正在播放时不会变成暂停', (tester) async {
    final context = await pumpApp(tester);
    final playback = context.read<PlaybackProvider>();
    await playback.playTrack(
      const SpotifyTrack(
        id: 'track',
        name: 'Track',
        durationMs: 180000,
        artists: [SpotifyArtist(id: 'artist', name: 'Artist')],
        album: SpotifyAlbum(id: 'album', name: 'Album'),
      ),
    );
    audio.stateController.add(PlayerState(true, ProcessingState.ready));
    await _settle(tester);
    expect(playback.isPlaybackActive, isTrue);
    await _open(tester, 'flutify:resume');
    expect(playback.isPlaybackActive, isTrue);
    await _open(tester, 'flutify:toggle');
    expect(playback.isPlaybackActive, isFalse);
    await _open(tester, 'flutify:resume');
    expect(playback.isPlaybackActive, isTrue);
    await finish(tester);
  });

  testWidgets('设置：安卓 16 有全部开关，关掉返回预览立即生效', (tester) async {
    final context = await pumpApp(tester);
    unawaited(
      Navigator.of(context, rootNavigator: true).push(
        MaterialPageRoute<void>(
          builder: (_) => const Scaffold(
            body: SingleChildScrollView(
              child: Column(
                children: [PlatformFeaturesSection(), ExternalLyricsSection()],
              ),
            ),
          ),
        ),
      ),
    );
    await _settle(tester);
    expect(find.text('快捷设置磁贴'), findsOneWidget);
    expect(BackGesturePreview.enabled, isTrue);
    await tester.tap(find.text('返回手势预览'));
    await _settle(tester);
    expect(BackGesturePreview.enabled, isFalse);
    BackGesturePreview.enabled = true;

    // Turning live lyrics on asks the system at once, and the hint stays
    // until it allows them
    await tester.ensureVisible(find.text('实时歌词通知'));
    await tester.tap(find.text('实时歌词通知'));
    await _settle(tester);
    expect(bridge.asked, 1);
    expect(
      context.read<PreferencesProvider>().prefs.platformFeatures.liveLyrics,
      isTrue,
    );
    expect(find.text('系统还没有允许'), findsOneWidget);
    bridge.live = LiveLyricsStatus.ready;
    await context.read<LyricMetadataControls?>()!.recheckLiveLyrics();
    await _settle(tester);
    expect(find.text('系统还没有允许'), findsNothing);
    await finish(tester);
  });

  testWidgets('设置：iPhone 锁屏歌词卡片能设透明背景、关掉进度条', (tester) async {
    final context = await pumpApp(tester);
    bridge
      ..hasBluetooth = false
      ..live = LiveLyricsStatus.ready;
    await context.read<LyricMetadataControls?>()!.recheckLiveLyrics();
    unawaited(
      Navigator.of(context, rootNavigator: true).push(
        MaterialPageRoute<void>(
          builder: (_) => const Scaffold(
            body: SingleChildScrollView(child: ExternalLyricsSection()),
          ),
        ),
      ),
    );
    await _settle(tester);
    expect(find.text('锁屏卡片透明背景'), findsNothing, reason: '歌词没开时不显示');
    await tester.tap(find.text('锁屏和灵动岛歌词'));
    await _settle(tester);
    await tester.tap(find.text('锁屏卡片透明背景'));
    await _settle(tester);
    await tester.tap(find.text('锁屏卡片进度条'));
    await _settle(tester);
    final features = context.read<PreferencesProvider>().prefs.platformFeatures;
    expect(features.liveLyricsTransparent, isTrue);
    expect(features.liveLyricsProgress, isFalse);
    await finish(tester);
  });

  testWidgets('设置：旧系统不显示做不到的项目', (tester) async {
    sdk = 30;
    final context = await pumpApp(tester);
    bridge.live = LiveLyricsStatus.unsupported;
    await context.read<LyricMetadataControls?>()!.recheckLiveLyrics();
    unawaited(
      Navigator.of(context, rootNavigator: true).push(
        MaterialPageRoute<void>(
          builder: (_) => const Scaffold(
            body: SingleChildScrollView(
              child: Column(
                children: [PlatformFeaturesSection(), ExternalLyricsSection()],
              ),
            ),
          ),
        ),
      ),
    );
    await _settle(tester);
    expect(find.text('快捷设置磁贴'), findsOneWidget);
    expect(find.text('添加'), findsNothing);
    expect(find.text('返回手势预览'), findsNothing);
    expect(find.text('实时歌词通知'), findsNothing);
    await finish(tester);
  });
}
