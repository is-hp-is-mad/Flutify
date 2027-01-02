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

  void create({
    bool? separate,
    DateTime Function()? now,
    List<SuperScreenDisplay>? connected,
  }) {
    platform = FakeSuperScreenPlatform();
    if (connected != null) platform.connected = connected;
    controls = SuperScreenControls(
      platform,
      client: MockClient((_) async => http.Response('', 404)),
      separate: separate,
      now: now,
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

  test('stays with the paused song during a discovery feed clip', () async {
    create();
    controls.lyricsLoader = (_) async => synced;
    await controls.enter();
    await controls.setTrack(track);
    await controls.setPlayback(
      playback(playing: true, position: const Duration(seconds: 70)),
    );
    await pumpEventQueue();

    await controls.setTrack(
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
    await controls.setPlayback(
      const MediaPlaybackInfo(
        playing: true,
        buffering: false,
        position: Duration.zero,
        canNext: true,
        canPrevious: true,
        muted: false,
      ),
    );
    await pumpEventQueue();
    expect(controls.state.track?.title, 'Song');
    expect(controls.state.lines, hasLength(1));
    expect(controls.state.playing, isFalse);
    expect(controls.state.positionMs, inInclusiveRange(70000, 72000));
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

  group('on a computer', () {
    const tv = 'external:TV';
    const main = SuperScreenDisplay(
      id: 'main',
      name: 'Laptop',
      width: 1920,
      height: 1080,
      current: true,
    );
    const other = SuperScreenDisplay(
      id: tv,
      name: 'TV',
      width: 1920,
      height: 1080,
    );

    test('the page leaves the other displays alone', () async {
      create(separate: true);
      configure([tv]);
      await controls.enter();
      await pumpEventQueue();
      expect(platform.opened, isEmpty);
      expect(controls.pageOpen, isTrue);
    });

    test('the displays used last time show it without the page', () async {
      create(separate: true);
      configure([tv]);
      expect(await controls.showOnChosen(), isTrue);
      expect(platform.opened, {tv});
      expect(controls.shown.single.id, tv);
      expect(controls.pageOpen, isFalse);
      controls.leave();
      await pumpEventQueue();
      expect(platform.opened, isEmpty);
      expect(controls.active, isFalse);
    });

    test('says when none of them can', () async {
      create(separate: true);
      configure(['unplugged']);
      expect(await controls.showOnChosen(), isFalse);
      configure([tv]);
      platform.refuse = true;
      expect(await controls.showOnChosen(), isFalse);
      expect(controls.active, isFalse);
    });

    /// Runs [body] on a computer that starts with only its own display.
    void plugging(
      void Function(
        FakeAsync async,
        void Function(List<SuperScreenDisplay> displays) connect,
      )
      body, {
      bool separate = true,
    }) => fakeAsync((async) {
      final start = DateTime(2026);
      create(
        separate: separate,
        now: () => start.add(async.elapsed),
        connected: const [main],
      );
      async.flushMicrotasks();
      void connect(List<SuperScreenDisplay> displays) {
        platform.connected = displays;
        platform.controller.add(const SuperScreenDisplaysChanged());
        async.elapse(SuperScreenControls.settleTime);
      }

      body(async, connect);
    });

    test('a display that was there from the start is not new', () {
      fakeAsync((async) {
        create(separate: true);
        async.flushMicrotasks();
        platform.controller.add(const SuperScreenDisplaysChanged());
        async.elapse(SuperScreenControls.settleTime);
        expect(controls.newDisplay, isNull);
      });
    });

    test('a display is offered once each time it is connected', () {
      plugging((async, connect) {
        connect(const [main, other]);
        expect(controls.newDisplay?.id, tv);
        controls.answerNewDisplay(tv);
        expect(controls.newDisplay, isNull);
        // Another resolution.
        connect(const [main, other]);
        // A loose cable.
        connect(const [main]);
        connect(const [main, other]);
        expect(controls.newDisplay, isNull);
        connect(const [main]);
        async.elapse(SuperScreenControls.quietTime);
        connect(const [main, other]);
        expect(controls.newDisplay?.id, tv);
      });
    });

    test('one that was there from the start is offered when it is back', () {
      fakeAsync((async) {
        create(separate: true, connected: const [main, other]);
        async.flushMicrotasks();
        platform.connected = const [main];
        platform.controller.add(const SuperScreenDisplaysChanged());
        async.elapse(SuperScreenControls.settleTime);
        expect(controls.newDisplay, isNull);
        platform.connected = const [main, other];
        platform.controller.add(const SuperScreenDisplaysChanged());
        async.elapse(SuperScreenControls.settleTime);
        expect(controls.newDisplay?.id, tv);
      });
    });

    test('displays that slept are not new', () {
      plugging((async, connect) {
        void sleep(bool asleep) =>
            platform.controller.add(SuperScreenSleep(asleep: asleep));
        connect(const [main, other]);
        controls.answerNewDisplay(tv);
        sleep(true);
        connect(const [main]);
        async.elapse(const Duration(hours: 9));
        sleep(false);
        connect(const [main, other]);
        async.elapse(SuperScreenControls.wakeTime);
        expect(controls.newDisplay, isNull);
        // Unplugged for real, now that everything is awake.
        connect(const [main]);
        connect(const [main, other]);
        expect(controls.newDisplay?.id, tv);
      });
    });

    test('unplugging it before the answer takes the question back', () {
      plugging((async, connect) {
        connect(const [main, other]);
        expect(controls.newDisplay, isNotNull);
        connect(const [main]);
        expect(controls.newDisplay, isNull);
        connect(const [main, other]);
        expect(controls.newDisplay?.id, tv);
      });
    });

    test('one that went away while in use is offered again', () {
      plugging((async, connect) {
        connect(const [main, other]);
        controls.answerNewDisplay(tv);
        unawaited(controls.setDisplay(tv, on: true));
        async.flushMicrotasks();
        expect(controls.shown, hasLength(1));
        async.elapse(SuperScreenControls.quietTime);
        platform.controller.add(const SuperScreenClosed(tv));
        connect(const [main]);
        expect(controls.active, isFalse);
        connect(const [main, other]);
        expect(controls.newDisplay?.id, tv);
      });
    });

    test('a display that never starts is given up', () {
      plugging((async, connect) {
        connect(const [main, other]);
        platform.gate = Completer<void>();
        unawaited(controls.setDisplay(tv, on: true));
        async.elapse(SuperScreenControls.openTimeout);
        expect(controls.active, isFalse);
        expect(controls.isRefused(tv), isTrue);
        platform.gate!.complete();
        async.flushMicrotasks();
        expect(controls.active, isFalse);
      });
    });

    test('a short interruption is not a new display', () {
      plugging((async, connect) {
        connect(const [main, other]);
        controls.answerNewDisplay(tv);
        async.elapse(SuperScreenControls.quietTime);
        platform.connected = const [main];
        platform.controller.add(const SuperScreenDisplaysChanged());
        async.elapse(const Duration(milliseconds: 500));
        connect(const [main, other]);
        expect(controls.newDisplay, isNull);
      });
    });

    test('a phone never offers one', () {
      plugging(separate: false, (async, connect) {
        connect(const [main, other]);
        expect(controls.newDisplay, isNull);
      });
    });
  });

  test('the mirror argument is what the native sides pass', () {
    create();
    expect(MethodChannelSuperScreen.mirrorArgument, '--super-screen-mirror');
    expect(SuperScreenState().track, isNull);
  });
}
