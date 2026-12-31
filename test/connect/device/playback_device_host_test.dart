import 'dart:math';

import 'package:flutify_app/models/playback_context.dart';
import 'package:flutify_app/models/playback_state.dart';
import 'package:flutify_app/models/track.dart';
import 'package:flutify_app/providers/playback_provider.dart';
import 'package:flutify_app/services/connect/dealer_client.dart';
import 'package:flutify_app/services/connect/device/connect_state_device.dart';
import 'package:flutify_app/services/connect/device/device_player_state.dart';
import 'package:flutify_app/services/connect/device/playback_device_host.dart';
import 'package:flutify_app/services/connect/device/player_command.dart';
import 'package:flutify_app/services/storage_service.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../fakes/fake_audio_player_service.dart';
import '../../fakes/fake_dealer.dart' show until;
import '../../fakes/fake_track_audio_source.dart';

String _uri(String id) => 'spotify:track:$id';

SpotifyTrack _track(String id) =>
    SpotifyTrack(id: id, name: 'Song $id', uri: _uri(id), durationMs: 1000);

/// The local player as another device sees and steers it.
void main() {
  const context = PlaybackContext.playlist('List', uri: 'spotify:playlist:p');
  final tracks = [for (final id in 'abcde'.split('')) _track(id)];

  late PlaybackProvider playback;
  late PlaybackDeviceHost host;
  late String? contextJson;
  late List<List<String>> lookups;

  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    final storage = await StorageService.init();
    playback = PlaybackProvider(
      FakeAudioPlayerService(),
      storage.playback,
      random: Random(1),
      audioLoader: FakeTrackAudioSource(),
    );
    contextJson = null;
    lookups = [];
    host = PlaybackDeviceHost(
      playback,
      resolveTracks: (uris) async {
        lookups.add(uris);
        return [for (final uri in uris) _track(uri.split(':').last)];
      },
      username: () => 'me',
      nowMs: () => 10000,
      random: Random(1),
    );
    final client = MockClient(
      (request) async => contextJson == null
          ? http.Response('', 404)
          : http.Response(contextJson!, 200),
    );
    Future<Map<String, String>> headers() async => const {};
    host.device = ConnectStateDevice(
      host: host,
      describe: () =>
          const DeviceDescription(id: 'd', name: 'D', mobile: false),
      client: client,
      headers: headers,
      dealer: DealerClient(client: client, headers: headers),
    );
    addTearDown(() async {
      host.dispose();
      await host.device.dispose();
      playback.dispose();
    });
  });

  Future<void> play([int index = 0]) =>
      playback.playTrack(tracks[index], contextQueue: tracks, context: context);

  String ids(Iterable<DeviceTrack> tracks) =>
      [for (final t in tracks) t.uri.split(':').last].join();
  String next() => ids(host.state.next);

  group('上报', () {
    test('没有歌、只有本地文件时什么都不报', () async {
      expect(host.state.track, isNull);
      await playback.playTrack(
        const SpotifyTrack(id: '', name: 'File', uri: 'spotify:local:x'),
      );
      expect(host.state.track, isNull);
      expect(host.state.playing, isFalse);
    });

    test('当前、前后的歌和来源', () async {
      await play(2);
      final state = host.state;
      expect(state.track!.uri, _uri('c'));
      expect(state.contextUri, 'spotify:playlist:p');
      expect(state.trackIndex, 2);
      expect(ids(state.previous), 'ab');
      expect(ids(state.next), 'de');
      expect(state.playing, isTrue);
    });

    test('插队的歌排在前面，标成 queue', () async {
      await play();
      playback.addToQueue(_track('x'));
      final state = host.state;
      expect(ids(state.next), 'xbcde');
      expect(state.next.first.provider, DeviceTrack.providerQueue);
      expect(state.next.first.metadata['is_queued'], 'true');
      expect(state.next[1].provider, DeviceTrack.providerContext);

      await playback.nextTrack();
      expect(host.state.track!.provider, DeviceTrack.providerQueue);
      // The context track before it is history now
      expect(ids(host.state.previous), 'a');
      expect(next(), 'bcde');
    });

    test('列表循环时接上下一轮，单曲循环时不接', () async {
      await play(3);
      playback.setRepeatMode(SpotifyRepeatMode.context);
      final state = host.state;
      expect(state.next[0].uri, _uri('e'));
      expect(state.next[1].uri, DeviceTrack.delimiterUri);
      expect(ids(state.next.skip(2)), 'abcde');
      expect((state.repeatContext, state.repeatTrack), (true, false));

      playback.setRepeatMode(SpotifyRepeatMode.track);
      expect(next(), 'e');
      expect((host.state.repeatContext, host.state.repeatTrack), (true, true));
    });

    test('随机：报的顺序就是真的会放的顺序', () async {
      await play();
      playback.setShuffle(true);
      final order = next();
      expect(order, isNot('bcde'));
      expect(host.state.shuffle, isTrue);
      final played = StringBuffer();
      for (var i = 0; i < 4; i++) {
        await playback.nextTrack();
        played.write(playback.currentTrack!.id);
      }
      expect('$played', order);
    });

    test('最多报 80 首', () async {
      final many = [for (var i = 0; i < 200; i++) _track('t$i')];
      await playback.playTrack(many[50], contextQueue: many, context: context);
      expect(host.state.next, hasLength(80));
      expect(host.state.previous, hasLength(10));
      expect(host.state.previous.last.uri, _uri('t49'));
    });

    test('收藏的歌和搜索结果有别的设备打得开的来源', () async {
      await playback.playTrack(
        tracks[0],
        contextQueue: tracks,
        context: const PlaybackContext.collection(
          'Liked',
          uri: 'spotify:collection:tracks',
        ),
      );
      expect(host.state.contextUri, 'spotify:user:me:collection');
      await playback.playTrack(
        tracks[1],
        contextQueue: tracks,
        context: const PlaybackContext.search('q'),
      );
      expect(host.state.contextUri, _uri('b'));
    });
  });

  group('遥控', () {
    test('下一首可以指定跳到哪一首', () async {
      await play();
      playback.addToQueue(_track('x'));
      final target = host.state.next[3];
      expect(target.uri, _uri('d'));
      expect(host.handle(SkipNextCommand(target)), isTrue);
      expect(playback.currentTrack!.id, 'd');

      host.handle(SkipNextCommand(host.state.next.first));
      expect(playback.currentTrack!.id, 'x');
      host.handle(const SkipNextCommand());
      expect(playback.currentTrack!.id, 'e');
    });

    test('同一首歌出现两次时，跳到选中的那一个', () async {
      final list = [_track('a'), _track('b'), _track('a'), _track('c')];
      await playback.playTrack(list[1], contextQueue: list, context: context);
      host.handle(SkipNextCommand(host.state.next[0]));
      expect(next(), 'c');
    });

    test('选项：两个循环开关对应本机的三种循环', () {
      host.handle(const OptionsCommand(repeatContext: true));
      expect(playback.repeatMode, SpotifyRepeatMode.context);
      host.handle(const OptionsCommand(repeatTrack: true));
      expect(playback.repeatMode, SpotifyRepeatMode.track);
      host.handle(const OptionsCommand(repeatTrack: false));
      expect(playback.repeatMode, SpotifyRepeatMode.context);
      host.handle(const OptionsCommand(repeatContext: false));
      expect(playback.repeatMode, SpotifyRepeatMode.off);
      host.handle(const OptionsCommand(shuffle: true));
      expect(playback.shuffle, isTrue);
    });

    test('加入队列：先放进去，再补歌名', () async {
      await play();
      expect(host.handle(AddToQueueCommand(DeviceTrack(uri: _uri('z')))), true);
      expect(next(), 'zbcde');
      await until(() => playback.userQueue.single.track.name == 'Song z');
    });

    test('改队列：移动、删掉、插入都认得出原来的歌', () async {
      await play();
      playback.addToQueue(_track('x'));
      final [x, b, c, d, e] = host.state.next;
      host.handle(
        SetQueueCommand([
          x,
          DeviceTrack(uri: _uri('y'), provider: DeviceTrack.providerQueue),
          e,
          b,
          d,
        ]),
      );
      expect(next(), 'xyebd');
      expect(playback.userQueue, hasLength(2));
      // Untouched entries keep their details, only new ones are looked up
      expect(playback.upNext.map((q) => q.track.name), contains('Song e'));
      expect(c.uri, _uri('c'));
      await until(() => playback.userQueue.last.track.name == 'Song y');
      expect(lookups.expand((l) => l), [_uri('y')]);
    });

    test('改队列只动报出去的那一段，后面的还在', () async {
      final many = [for (var i = 0; i < 120; i++) _track('t$i')];
      await playback.playTrack(many[0], contextQueue: many, context: context);
      final reported = host.state.next;
      host.handle(SetQueueCommand(reported.skip(1).toList()));
      expect(playback.upNext, hasLength(118));
      expect(playback.upNext.first.track.id, 't2');
      expect(playback.upNext.last.track.id, 't119');
    });

    test('播放歌单：取曲目，从指定那首、那个位置开始', () async {
      contextJson =
          '{"uri":"spotify:playlist:q","metadata":{"context_description":'
          '"Remote"},"pages":[{"tracks":[{"uri":"${_uri('m')}","uid":"1"},'
          '{"uri":"${_uri('n')}","uid":"2"},{"uri":"${_uri('m')}","uid":"3"},'
          '{"uri":"${_uri('o')}","uid":"4"}]}]}';
      host.handle(
        PlayCommand(
          context: const CommandContext(uri: 'spotify:playlist:q'),
          startUri: _uri('m'),
          startUid: '3',
          positionMs: 500,
          options: const OptionsCommand(repeatContext: true, shuffle: false),
        ),
      );
      await until(() => playback.isPlaybackActive);
      expect(playback.currentTrack!.name, 'Song m');
      expect(playback.playbackContext.name, 'Remote');
      expect(playback.upNext.map((q) => q.track.id), ['o']);
      expect(playback.repeatMode, SpotifyRepeatMode.context);
      expect(host.state.trackIndex, 2);
    });

    test('歌单取不到时至少放选中的那首', () async {
      host.handle(
        PlayCommand(
          context: const CommandContext(uri: 'spotify:playlist:q'),
          startUri: _uri('m'),
        ),
      );
      await until(() => playback.currentTrack?.id == 'm');
      expect(playback.upNext, isEmpty);
    });

    test('远端只带 sorting.criteria 不带 pages 时按该规则重排歌单', () async {
      contextJson =
          '{"uri":"spotify:playlist:sorted","metadata":{"context_description":'
          '"Sorted"},"pages":[{"tracks":[{"uri":"${_uri('c')}","uid":"1"},'
          '{"uri":"${_uri('a')}","uid":"2"},{"uri":"${_uri('b')}","uid":"3"}]}]}';
      host.handle(
        PlayCommand(
          context: const CommandContext(
            uri: 'spotify:playlist:sorted',
            sortingCriteria: 'title,original_index',
          ),
          startUri: _uri('a'),
          options: const OptionsCommand(shuffle: false),
        ),
      );
      await until(() => playback.isPlaybackActive);
      expect(playback.currentTrack!.id, 'a');
      expect(playback.upNext.map((q) => q.track.id), ['b', 'c']);
    });

    test('接着放：位置、队列、插队的歌都带过来', () async {
      host.handle(
        TransferCommand(
          context: CommandContext(
            uri: 'spotify:playlist:q',
            tracks: [
              for (final (i, id) in 'mno'.split('').indexed)
                DeviceTrack(uri: _uri(id), uid: '$i'),
            ],
          ),
          current: DeviceTrack(uri: _uri('x')),
          currentFromQueue: true,
          contextUid: '1',
          queue: [DeviceTrack(uri: _uri('y'))],
          positionMs: 200,
          timestampMs: 9900,
          paused: true,
        ),
      );
      await until(() => playback.currentTrack?.id == 'x');
      expect(next(), 'yo');
      expect(playback.position, const Duration(milliseconds: 200));
      expect(playback.isPlaybackActive, isFalse);
    });

    test('没有歌时，暂停之类的指令回做不到', () {
      expect(host.handle(const PauseCommand()), isFalse);
      expect(host.handle(const ResumeCommand()), isFalse);
      expect(
        host.handle(const TransferCommand(context: CommandContext())),
        isFalse,
      );
    });

    test('别的设备接手后本机暂停', () async {
      await play();
      host.deactivated();
      expect(playback.isPlaybackActive, isFalse);
    });
  });
}
