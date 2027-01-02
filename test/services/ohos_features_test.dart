import 'package:fake_async/fake_async.dart';
import 'package:flutify_app/models/app_preferences.dart';
import 'package:flutify_app/models/lyrics.dart';
import 'package:flutify_app/models/playback_context.dart';
import 'package:flutify_app/models/playback_session.dart';
import 'package:flutify_app/providers/playback_provider.dart';
import 'package:flutify_app/services/media_controls/system_media_controls.dart';
import 'package:flutify_app/services/ohos/ohos_features.dart';
import 'package:flutify_app/services/ohos/ohos_features_channel.dart';
import 'package:flutify_app/services/playback_session_store.dart';
import 'package:flutify_app/services/storage_service.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../fakes/fake_audio_player_service.dart';
import '../fakes/fake_ohos_features.dart';
import '../fakes/fake_track_audio_source.dart';
import '../fixtures/sample_catalog.dart';

const _all = OhosFeatureSettings(desktopLyrics: true, standLyrics: true);

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('settings survive saving, and broken values fall back', () {
    const settings = OhosFeatureSettings(
      holdingHand: false,
      desktopLyrics: true,
      standLyrics: true,
      continuation: false,
    );
    final prefs = const AppPreferences().copyWith(ohosFeatures: settings);
    expect(AppPreferences.decode(prefs.encode()).ohosFeatures, settings);
    expect(OhosFeatureSettings.fromJson(null), OhosFeatureSettings.defaults);
    expect(
      OhosFeatureSettings.fromJson(const {'holdingHand': 'yes'}),
      OhosFeatureSettings.defaults,
    );
  });

  test('a system without the native part supports nothing', () async {
    final features = OhosFeatures(MethodChannelOhosFeatures());
    addTearDown(features.dispose);
    await features.ready;
    expect(features.hasAny, isFalse);
    features.configure(_all);
    await features.setTrack(_track('a'));
    expect(await features.takeHandover(), isNull);
  });

  test('the native names match the features', () async {
    final messenger =
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    messenger.setMockMethodCallHandler(
      MethodChannelOhosFeatures.channel,
      (call) async => switch (call.method) {
        'supported' => ['controlCenterLyrics', 'holdingHand', 'somethingNew'],
        'takeHandover' => {
          'session': '{}',
          'positionMs': 1500.4,
          'playing': true,
        },
        _ => throw PlatformException(code: '801'),
      },
    );
    addTearDown(
      () => messenger.setMockMethodCallHandler(
        MethodChannelOhosFeatures.channel,
        null,
      ),
    );
    final platform = MethodChannelOhosFeatures();
    expect(await platform.supported(), {
      OhosFeature.controlCenterLyrics,
      OhosFeature.holdingHand,
    });
    expect(await platform.watchHoldingHand(true), isFalse);
    expect(await platform.takeHandover(), (
      session: '{}',
      position: const Duration(milliseconds: 1500),
      playing: true,
    ));
  });

  test('a feature the system lacks is never switched on', () async {
    final platform = FakeOhosFeaturesPlatform({
      OhosFeature.controlCenterLyrics,
      OhosFeature.continuation,
    });
    final features = OhosFeatures(platform);
    addTearDown(features.dispose);
    features.configure(_all);
    await features.ready;
    expect(platform.watchingHand, isFalse);
    expect(platform.watchingStand, isFalse);
    expect(platform.desktopLyrics, isFalse);
    expect(features.supports(OhosFeature.desktopLyrics), isFalse);
    // Even if the system says something
    platform.hand!(1);
    expect(features.hand, ReachHand.none);
  });

  test('switches turn the system parts on and off', () async {
    final platform = FakeOhosFeaturesPlatform();
    final features = OhosFeatures(platform);
    addTearDown(features.dispose);
    await features.ready;
    features.configure(OhosFeatureSettings.defaults);
    expect(platform.watchingHand, isTrue);
    expect(platform.watchingStand, isFalse);
    expect(platform.desktopLyrics, isFalse);
    features.configure(_all);
    expect(platform.watchingStand, isTrue);
    expect(platform.desktopLyrics, isTrue);
    features.configure(_all.copyWith(holdingHand: false, desktopLyrics: false));
    expect(platform.watchingHand, isFalse);
    expect(platform.desktopLyrics, isFalse);
  });

  test('buttons follow a hand once it stays, and keep it when put down', () {
    fakeAsync((async) {
      final platform = FakeOhosFeaturesPlatform();
      final features = OhosFeatures(platform)
        ..configure(OhosFeatureSettings.defaults);
      async.flushMicrotasks();
      final seen = <ReachHand>[];
      features.addListener(() => seen.add(features.hand));

      platform.hand!(1);
      async.elapse(const Duration(milliseconds: 300));
      expect(features.hand, ReachHand.none);
      async.elapse(const Duration(milliseconds: 400));
      expect(features.hand, ReachHand.left);

      // Passing through the right hand is not a change
      platform.hand!(2);
      async.elapse(const Duration(milliseconds: 200));
      platform.hand!(1);
      async.elapse(const Duration(seconds: 2));
      expect(features.hand, ReachHand.left);

      // Put down, then not recognized
      platform.hand!(0);
      platform.hand!(16);
      async.elapse(const Duration(seconds: 2));
      expect(features.hand, ReachHand.left);

      platform.hand!(3);
      async.elapse(const Duration(seconds: 1));
      expect(features.hand, ReachHand.none);
      expect(seen, [ReachHand.left, ReachHand.none]);

      platform.hand!(1);
      async.elapse(const Duration(seconds: 1));
      features.configure(
        OhosFeatureSettings.defaults.copyWith(holdingHand: false),
      );
      expect(features.hand, ReachHand.none);
      features.dispose();
    });
  });

  group('system lyrics', () {
    test('LRC keeps times, empty lines and single-line text', () {
      expect(
        OhosFeatures.lrcOf(const [
          LyricLine(startTimeMs: 1230, words: ' 你好 \n 世界 '),
          LyricLine(startTimeMs: 61005, words: ''),
          LyricLine(startTimeMs: 6000000, words: 'End'),
        ]),
        '[00:01.23]你好 世界\n[01:01.00]\n[100:00.00]End\n',
      );
    });

    test('follow the track, the switches and better lyrics', () async {
      final platform = FakeOhosFeaturesPlatform();
      final features = OhosFeatures(platform);
      addTearDown(features.dispose);
      await features.ready;
      var text = 'one';
      features
        ..configure(OhosFeatureSettings.defaults)
        ..lyricsLoader = (query) async => SpotifyLyrics(
          lines: [
            LyricLine(startTimeMs: 1000, words: '${query.trackId} $text'),
          ],
          syncType: 'LINE_SYNCED',
        );
      await features.setTrack(_track('a'));
      await pumpEventQueue();
      expect(platform.lyrics, [('a', '[00:01.00]a one\n')]);

      // Same track again: nothing new to send
      await features.setTrack(_track('a'));
      await pumpEventQueue();
      expect(platform.lyrics, hasLength(1));

      // A discovery feed clip in between has none
      await features.setTrack(
        const MediaTrackInfo(
          id: 'watch-feed:1',
          title: 'Clip',
          artist: 'Artist',
          album: '',
          artUrl: '',
          duration: Duration(seconds: 30),
          preview: true,
        ),
      );
      await features.setTrack(_track('a'));
      await pumpEventQueue();
      expect(platform.lyrics, hasLength(1));

      text = 'two';
      features.lyricsCached('a');
      await pumpEventQueue();
      expect(platform.lyrics.last, ('a', '[00:01.00]a two\n'));

      const off = OhosFeatureSettings(controlCenterLyrics: false);
      features.configure(off);
      expect(platform.lyrics.last, ('a', null));
      await features.setTrack(_track('b'));
      await pumpEventQueue();
      expect(platform.lyrics.last, ('a', null));

      // Floating lyrics alone need them too
      features.configure(off.copyWith(desktopLyrics: true));
      await pumpEventQueue();
      expect(platform.lyrics.last, ('b', '[00:01.00]b two\n'));
    });
  });

  test('the session to continue follows its switch', () async {
    final platform = FakeOhosFeaturesPlatform();
    final features = OhosFeatures(platform);
    addTearDown(features.dispose);
    await features.ready;
    features
      ..configure(OhosFeatureSettings.defaults)
      ..updateSession('s1')
      ..updateSession('s1');
    expect(platform.handovers, ['s1']);
    features.configure(
      OhosFeatureSettings.defaults.copyWith(continuation: false),
    );
    expect(platform.handovers, ['s1', null]);
    features.updateSession('s2');
    expect(platform.handovers, ['s1', null]);
    features.configure(OhosFeatureSettings.defaults);
    expect(platform.handovers.last, 's2');
  });

  group('continuing a session', () {
    const a = SampleCatalog.track1;
    const b = SampleCatalog.track2;
    const c = SampleCatalog.track3;
    const x = SampleCatalog.track4;

    test('trimming keeps the current track in place', () {
      const session = PlaybackSession(
        tracks: [a, b, c, x],
        index: 2,
        current: c,
        userQueue: [a, b],
      );
      final small = session.trimmed(before: 1, after: 0, queued: 1);
      expect(small.tracks, [b, c]);
      expect(small.tracks[small.index], c);
      expect(small.userQueue, [a]);
      final none = session.trimmed(before: 0, after: 0, queued: 0);
      expect(none.tracks, [c]);
      expect(none.index, 0);
    });

    test('replaces what was playing and goes on from the position', () async {
      SharedPreferences.setMockInitialValues({});
      final storage = await StorageService.init();
      final audio = FakeAudioPlayerService();
      final store = MemoryPlaybackSessionStore();
      final playback = PlaybackProvider(
        audio,
        storage.playback,
        audioLoader: FakeTrackAudioSource(),
        sessionStore: store,
      );
      addTearDown(playback.dispose);
      await playback.playTrack(x, contextQueue: [x]);

      const context = PlaybackContext.playlist('Mix', uri: 'spotify:p:1');
      await playback.adoptSession(
        const PlaybackSession(
          tracks: [a, b, c],
          index: 1,
          current: b,
          userQueue: [x],
          context: context,
          position: Duration(seconds: 42),
        ),
        play: true,
      );
      expect(playback.currentTrack, b);
      expect(playback.playbackContext, context);
      expect(playback.isPlaybackActive, isTrue);
      expect(playback.position, const Duration(seconds: 42));
      expect(playback.upcomingTracks(5).map((t) => t.id), [x.id, c.id]);
      expect(store.session?.current.id, b.id);

      await playback.adoptSession(
        const PlaybackSession(tracks: [a], index: 0, current: a),
        play: false,
      );
      expect(playback.currentTrack, a);
      expect(playback.isPlaybackActive, isFalse);
    });
  });
}

MediaTrackInfo _track(String id) => MediaTrackInfo(
  id: id,
  title: 'Title $id',
  artist: 'Artist',
  album: 'Album',
  artUrl: '',
  duration: const Duration(minutes: 3),
);
