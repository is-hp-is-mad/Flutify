import 'dart:async';
import 'dart:convert';

import 'package:fake_async/fake_async.dart';
import 'package:flutify_app/models/lyrics.dart';
import 'package:flutify_app/models/shortcut_settings.dart';
import 'package:flutify_app/models/super_screen_settings.dart';
import 'package:flutify_app/services/media_controls/system_media_controls.dart';
import 'package:flutify_app/services/super_screen/super_screen_channel.dart';
import 'package:flutify_app/services/super_screen/super_screen_controls.dart';
import 'package:flutify_app/services/super_screen/super_screen_state.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

import '../support/fake_super_screen_platform.dart';

void main() {
  const track = MediaTrackInfo(
    id: 't1',
    title: 'Song',
    artist: 'Singer',
    album: 'Album',
    artUrl: '',
    duration: Duration(minutes: 3),
  );
  const synced = SpotifyLyrics(
    syncType: 'LINE_SYNCED',
    lines: [LyricLine(startTimeMs: 0, words: 'hello')],
  );

  MediaPlaybackInfo playback({
    required bool playing,
    required Duration position,
  }) => MediaPlaybackInfo(
    playing: playing,
    buffering: false,
    position: position,
    canNext: true,
    canPrevious: true,
  );

  late FakeSuperScreenPlatform platform;
  late SuperScreenControls controls;

  void create() {
    platform = FakeSuperScreenPlatform();
    controls = SuperScreenControls(
      platform,
      client: MockClient((_) async => http.Response('', 404)),
    );
  }

  void configure(List<String> displays) => controls.configure(
    settings: SuperScreenSettings(displays: displays),
    shortcuts: const ShortcutSettings(),
    karaoke: false,
    accent: 0xFFFFFFFF,
    locale: 'en',
    reduceMotion: false,
  );

  tearDown(() => controls.dispose());

  test('loads lyrics only once something shows them', () async {
    create();
    var asked = 0;
    controls.lyricsLoader = (_) async {
      asked++;
      return synced;
    };
    await controls.setTrack(track);
    await pumpEventQueue();
    expect(asked, 0);
    await controls.enter();
    await pumpEventQueue();
    expect(asked, 1);
    expect(controls.state.lines.single.words, 'hello');
  });

  test('lyrics of a track that is over are dropped', () async {
    create();
    final first = Completer<SpotifyLyrics>();
    controls.lyricsLoader = (query) =>
        query.trackId == 't1' ? first.future : Future.value(synced);
    await controls.enter();
    await controls.setTrack(track);
    await controls.setTrack(
      const MediaTrackInfo(
        id: 't2',
        title: 'Next',
        artist: '',
        album: '',
        artUrl: '',
        duration: Duration.zero,
      ),
    );
    await pumpEventQueue();
    first.complete(
      const SpotifyLyrics(
        syncType: 'LINE_SYNCED',
        lines: [LyricLine(startTimeMs: 0, words: 'old')],
      ),
    );
    await pumpEventQueue();
    expect(controls.state.lines.single.words, 'hello');
  });

  test('asks again when no lyrics came back', () {
    fakeAsync((async) {
      create();
      var asked = 0;
      controls.lyricsLoader = (_) async {
        if (++asked == 1) throw Exception('offline');
        return synced;
      };
      unawaited(controls.enter());
      unawaited(controls.setTrack(track));
      async.flushMicrotasks();
      expect(asked, 1);
      async.elapse(const Duration(seconds: 10));
      expect(asked, 2);
      expect(controls.state.lines, hasLength(1));
    });
  });

  test('opens the displays used last time and closes them again', () async {
    create();
    configure(['rear', 'unplugged']);
    await controls.enter();
    await pumpEventQueue();
    expect(platform.opened, {'rear'});
    expect(controls.showsElsewhere, isTrue);
    controls.leave();
    await pumpEventQueue();
    expect(platform.opened, isEmpty);
    expect(controls.active, isFalse);
  });

  test('other displays can stay when the page closes', () async {
    create();
    configure(['rear']);
    await controls.enter();
    await pumpEventQueue();
    controls.leave(keepDisplays: true);
    await pumpEventQueue();
    expect(controls.pageOpen, isFalse);
    expect(platform.opened, {'rear'});
  });

  test('a new display gets everything, then every change', () async {
    create();
    configure(const []);
    await controls.setTrack(track);
    await controls.setDisplay('rear', on: true);
    platform.controller.add(const SuperScreenReady('rear'));
    await pumpEventQueue();
    List<Object?> types() =>
        platform.sent['rear']!.map((m) => m['type']).toList();
    expect(types(), ['display', 'style', 'track', 'art', 'lyrics', 'playback']);
    final display = platform.sent['rear']!.first['json']! as String;
    expect(jsonDecode(display), {'rear': true});
    await controls.setPlayback(
      playback(playing: true, position: const Duration(seconds: 3)),
    );
    await pumpEventQueue();
    expect(types().last, 'playback');
  });

  test('says so when the system refuses a display', () async {
    create();
    platform.refuse = true;
    await controls.setDisplay('rear', on: true);
    expect(controls.isShowing('rear'), isFalse);
    expect(controls.isRefused('rear'), isTrue);
    platform.refuse = false;
    await controls.setDisplay('rear', on: true);
    expect(controls.isRefused('rear'), isFalse);
    expect(controls.isShowing('rear'), isTrue);
  });

  test('turning a display off while it opens closes it after all', () async {
    create();
    final gate = platform.gate = Completer<void>();
    unawaited(controls.setDisplay('rear', on: true));
    await pumpEventQueue();
    await controls.setDisplay('rear', on: false);
    expect(controls.isShowing('rear'), isFalse);
    gate.complete();
    await pumpEventQueue();
    expect(platform.opened, isEmpty);
    expect(controls.isShowing('rear'), isFalse);
  });

  test('remembers what was turned on', () async {
    create();
    List<String>? chosen;
    controls.onDisplaysChosen = (ids) => chosen = ids;
    configure(['external:TV']);
    await controls.setDisplay('rear', on: true);
    expect(chosen, ['external:TV', 'rear']);
    configure(chosen!);
    await controls.setDisplay('external:TV', on: false);
    expect(chosen, ['rear']);
  });

  test('a display started with adb joins in', () async {
    create();
    await controls.setTrack(track);
    platform.controller.add(const SuperScreenReady('rear'));
    await pumpEventQueue();
    expect(controls.isShowing('rear'), isTrue);
    expect(platform.sent['rear'], isNotEmpty);
    platform.controller.add(const SuperScreenClosed('rear'));
    await pumpEventQueue();
    expect(controls.active, isFalse);
  });

  test('commands work from every display', () async {
    create();
    final commands = <SuperScreenCommand>[];
    controls.onPlaybackCommand = commands.add;
    configure(['rear']);
    await controls.enter();
    await pumpEventQueue();
    platform.controller
      ..add(const SuperScreenCommanded(SuperScreenCommand.next))
      ..add(const SuperScreenCommanded(SuperScreenCommand.toggle));
    await pumpEventQueue();
    expect(commands, [SuperScreenCommand.next, SuperScreenCommand.toggle]);
    platform.controller.add(
      const SuperScreenCommanded(SuperScreenCommand.exit),
    );
    await pumpEventQueue();
    expect(controls.pageOpen, isFalse);
    expect(platform.opened, isEmpty);
  });

  test('corrects the position only when it is noticeably off', () async {
    create();
    await controls.setTrack(track);
    await controls.setPlayback(
      playback(playing: false, position: const Duration(seconds: 10)),
    );
    controls.syncPosition(const Duration(milliseconds: 10040));
    expect(controls.state.positionMs, 10000);
    controls.syncPosition(const Duration(milliseconds: 10200));
    expect(controls.state.positionMs, 10200);
  });

  test('a display that was ready before the refusal is not kept', () async {
    create();
    final gate = platform.gate = Completer<void>();
    unawaited(controls.setDisplay('rear', on: true));
    await pumpEventQueue();
    platform.controller.add(const SuperScreenReady('rear'));
    await pumpEventQueue();
    platform.refuse = true;
    gate.complete();
    await pumpEventQueue();
    expect(controls.isShowing('rear'), isFalse);
    expect(controls.isRefused('rear'), isTrue);
    expect(controls.active, isFalse);
  });

  test('never covers the display the app moved to', () async {
    create();
    await pumpEventQueue();
    platform.connected = const [
      SuperScreenDisplay(
        id: 'external:TV',
        name: 'TV',
        width: 1920,
        height: 1080,
        current: true,
      ),
    ];
    await controls.setDisplay('external:TV', on: true);
    expect(platform.opened, isEmpty);
    expect(controls.otherDisplays, isEmpty);
  });

  test('lyrics that failed are loaded again the next time', () async {
    create();
    var asked = 0;
    controls.lyricsLoader = (_) async {
      if (++asked == 1) throw Exception('offline');
      return synced;
    };
    await controls.setTrack(track);
    await controls.enter();
    await pumpEventQueue();
    controls.leave();
    await controls.enter();
    await pumpEventQueue();
    expect(asked, 2);
    expect(controls.state.lines, hasLength(1));
  });

  test('never asks for periodic updates', () {
    create();
    expect(controls.needsPeriodicTimeline, isFalse);
  });

  test('the mirror argument is what the native sides pass', () {
    create();
    expect(MethodChannelSuperScreen.mirrorArgument, '--super-screen-mirror');
    expect(SuperScreenState().track, isNull);
  });
}
