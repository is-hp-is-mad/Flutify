@TestOn('linux')
library;

import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:dbus/dbus.dart';
import 'package:flutify_app/services/media_controls/mpris_media_controls.dart';
import 'package:flutify_app/services/media_controls/system_media_controls.dart';
import 'package:flutter_test/flutter_test.dart';

/// Runs against a private `dbus-daemon`, so it never touches the media card of
/// the machine running the tests.
void main() {
  final hasDaemon =
      Platform.isLinux &&
      Process.runSync('which', ['dbus-daemon']).exitCode == 0;

  const player = 'org.mpris.MediaPlayer2.Player';
  const track = MediaTrackInfo(
    id: '4uLU6hMCjMI75M1A2tKUQC',
    title: '歌名',
    artist: 'Singer',
    album: 'Album',
    artUrl: 'https://i.scdn.co/image/a',
    duration: Duration(minutes: 3),
  );
  MediaPlaybackInfo state({
    bool playing = true,
    Duration position = Duration.zero,
    bool canNext = true,
  }) => MediaPlaybackInfo(
    playing: playing,
    buffering: false,
    position: position,
    canNext: canNext,
    canPrevious: true,
  );

  late Process daemon;
  late DBusAddress address;
  late DBusClient client;
  late DBusRemoteObject remote;
  late MprisMediaControls controls;
  late List<MediaControlEvent> events;
  String? artFile;

  setUp(() async {
    daemon = await Process.start('dbus-daemon', [
      '--session',
      '--nofork',
      '--print-address',
    ]);
    final line = await daemon.stdout
        .transform(utf8.decoder)
        .transform(const LineSplitter())
        .first;
    address = DBusAddress(line);
    client = DBusClient(address);
    remote = DBusRemoteObject(
      client,
      name: MprisMediaControls.busName,
      path: DBusObjectPath('/org/mpris/MediaPlayer2'),
    );
    artFile = null;
    controls = MprisMediaControls(
      connect: () => DBusClient(address),
      artworkFile: (_) async => artFile,
    );
    events = [];
    controls.events.listen(events.add);
    await controls.setEnabled(true);
  });

  tearDown(() async {
    controls.dispose();
    await controls.setEnabled(false);
    await client.close();
    daemon.kill();
  });

  Future<DBusValue> read(String name) => remote.getProperty(player, name);
  Future<void> call(String name, [List<DBusValue> args = const []]) =>
      remote.callMethod(player, name, args);

  test('没有歌曲时是停止状态，桌面不显示媒体卡片', () async {
    expect((await read('PlaybackStatus')).asString(), 'Stopped');
    expect((await read('CanPlay')).asBoolean(), isFalse);
    expect(
      (await remote.getProperty(
        'org.mpris.MediaPlayer2',
        'DesktopEntry',
      )).asString(),
      'com.flutify.music.flutify_app',
    );
  }, skip: !hasDaemon);

  test('歌曲信息、播放状态和进度按规范给出', () async {
    await controls.setTrack(track);
    await controls.setPlayback(state(position: const Duration(seconds: 30)));
    final metadata = (await read('Metadata')).asStringVariantDict();
    expect(metadata['xesam:title']!.asString(), '歌名');
    expect(metadata['xesam:artist']!.asStringArray(), ['Singer']);
    expect(metadata['mpris:length']!.asInt64(), 180000000);
    expect(metadata['mpris:artUrl']!.asString(), track.artUrl);
    expect(
      metadata['mpris:trackid']!.asObjectPath().value,
      '/com/flutify/track/${track.id}',
    );
    expect((await read('PlaybackStatus')).asString(), 'Playing');
    expect(
      (await read('Position')).asInt64(),
      inInclusiveRange(30000000, 32000000),
    );
    await controls.setPlayback(
      state(playing: false, position: const Duration(seconds: 31)),
    );
    expect((await read('PlaybackStatus')).asString(), 'Paused');
    expect((await read('Position')).asInt64(), 31000000);
  }, skip: !hasDaemon);

  test('封面下载好以后换成本地文件，并通知桌面', () async {
    artFile = '/tmp/封面 1.jpg';
    final changes = StreamIterator(remote.propertiesChanged);
    final first = changes.moveNext();
    // Subscribing is asynchronous: wait until the match rule is in place
    await client.getId();
    await controls.setTrack(track);
    expect(await first, isTrue);
    expect(changes.current.changedProperties, contains('Metadata'));
    expect(await changes.moveNext(), isTrue);
    expect(
      changes.current.changedProperties['Metadata']!
          .asStringVariantDict()['mpris:artUrl']!
          .asString(),
      Uri.file(artFile!).toString(),
    );
    await changes.cancel();
  }, skip: !hasDaemon);

  test('按键转成播放命令，跳转超出歌曲时按规范处理', () async {
    await controls.setTrack(track);
    await controls.setPlayback(
      state(playing: false, position: const Duration(seconds: 10)),
    );
    for (final name in ['PlayPause', 'Play', 'Pause', 'Next', 'Previous']) {
      await call(name);
    }
    expect(
      [for (final e in events) (e as MediaButtonEvent).button],
      [
        MediaButton.toggle,
        MediaButton.play,
        MediaButton.pause,
        MediaButton.next,
        MediaButton.previous,
      ],
    );
    events.clear();
    await call('Seek', [const DBusInt64(-20000000)]);
    expect((events.single as MediaSeekEvent).position, Duration.zero);
    events.clear();
    await call('Seek', [const DBusInt64(600000000)]);
    expect((events.single as MediaButtonEvent).button, MediaButton.next);
    events.clear();
    final path = DBusObjectPath('/com/flutify/track/${track.id}');
    await call('SetPosition', [path, const DBusInt64(5000000)]);
    expect(
      (events.single as MediaSeekEvent).position,
      const Duration(seconds: 5),
    );
    events.clear();
    // Another track, or outside this one: ignored
    await call('SetPosition', [
      DBusObjectPath('/com/flutify/track/old'),
      const DBusInt64(5000000),
    ]);
    await call('SetPosition', [path, const DBusInt64(999000000)]);
    expect(events, isEmpty);
  }, skip: !hasDaemon);

  test('进度更新不重复通知，跳转才发 Seeked', () async {
    await controls.setTrack(track);
    await controls.setPlayback(state());
    final changed = <DBusPropertiesChangedSignal>[];
    final seeked = <DBusSignal>[];
    remote.propertiesChanged.listen(changed.add);
    DBusRemoteObjectSignalStream(
      object: remote,
      interface: player,
      name: 'Seeked',
    ).listen(seeked.add);
    await client.getId();
    await controls.setPlayback(
      state(position: const Duration(milliseconds: 5)),
    );
    await controls.setPlayback(state(position: const Duration(seconds: 90)));
    await read('Position');
    expect(changed, isEmpty);
    expect(seeked.single.values.single.asInt64(), 90000000);
  }, skip: !hasDaemon);

  test('关掉开关就从总线上消失，再打开又回来', () async {
    Future<bool> listed() async =>
        (await client.listNames()).contains(MprisMediaControls.busName);
    expect(await listed(), isTrue);
    await controls.setEnabled(false);
    expect(await listed(), isFalse);
    await controls.setTrack(track);
    await controls.setEnabled(true);
    expect(await listed(), isTrue);
    expect((await read('CanPlay')).asBoolean(), isTrue);
  }, skip: !hasDaemon);

  test('没有会话总线时安静地关掉', () async {
    final broken = MprisMediaControls(
      connect: () => DBusClient(DBusAddress('unix:path=/nonexistent/bus')),
    );
    await broken.setEnabled(true);
    expect(broken.isActive, isFalse);
    await broken.setTrack(track);
    await broken.setPlayback(state());
  });
}
