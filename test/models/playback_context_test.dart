import 'package:flutify_app/l10n/app_localizations_zh.dart';
import 'package:flutify_app/l10n/model_labels.dart';
import 'package:flutify_app/models/connect_cluster.dart';
import 'package:flutify_app/models/playback_context.dart';
import 'package:flutify_app/models/playback_session.dart';
import 'package:flutify_app/models/track.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('PlaybackContext.fromUri', () {
    test('认出各类上下文，未知 URI 不再一律当歌单', () {
      PlaybackContextKind kind(String uri) => PlaybackContext.fromUri(uri).kind;
      expect(kind('spotify:playlist:abc'), PlaybackContextKind.playlist);
      expect(
        kind('spotify:user:me:playlist:abc'),
        PlaybackContextKind.playlist,
      );
      expect(kind('spotify:album:abc'), PlaybackContextKind.album);
      expect(kind('spotify:artist:abc'), PlaybackContextKind.artist);
      expect(
        kind('spotify:user:me:collection'),
        PlaybackContextKind.collection,
      );
      expect(kind('spotify:collection:tracks'), PlaybackContextKind.collection);
      expect(kind('spotify:show:abc'), PlaybackContextKind.podcast);
      expect(kind('spotify:track:abc'), PlaybackContextKind.track);
      expect(kind('spotify:station:track:abc'), PlaybackContextKind.radio);
      expect(kind('spotify:search:lemon'), PlaybackContextKind.search);
      expect(kind('spotify:internal:temp'), PlaybackContextKind.none);
      expect(kind(''), PlaybackContextKind.none);
    });
  });

  group('PlaybackContext.fromPlayer', () {
    test('名字优先用服务端的 context_description', () {
      final c = PlaybackContext.fromPlayer(
        contextUri: 'spotify:playlist:abc',
        contextDescription: 'Lofi Beats',
      );
      expect(c.kind, PlaybackContextKind.playlist);
      expect(c.name, 'Lofi Beats');
    });

    test('专辑上下文没有描述时用曲目的专辑名', () {
      final c = PlaybackContext.fromPlayer(
        contextUri: 'spotify:album:abc',
        albumTitle: 'STRAY SHEEP',
      );
      expect(c.name, 'STRAY SHEEP');
    });

    test('单曲上下文用歌名', () {
      final c = PlaybackContext.fromPlayer(
        contextUri: 'spotify:track:abc',
        trackTitle: 'Lemon',
      );
      expect(c.kind, PlaybackContextKind.track);
      expect(c.name, 'Lemon');
    });

    test('自动续播注入的曲目（autoplay / mft-lens）显示为推荐', () {
      for (final provider in ['autoplay', 'mft-lens/radio']) {
        final c = PlaybackContext.fromPlayer(
          contextUri: 'spotify:playlist:abc',
          contextDescription: 'Mix',
          provider: provider,
        );
        expect(c.kind, PlaybackContextKind.autoplay, reason: provider);
        expect(c.name, isEmpty, reason: '续播只写「为你推荐」，不带歌单名');
      }
      // Switching context / prefilling does not count as a recommendation
      final switched = PlaybackContext.fromPlayer(
        contextUri: 'spotify:playlist:abc',
        provider: 'mft/context_switch',
      );
      expect(switched.kind, PlaybackContextKind.playlist);
    });

    test('临时列表从搜索页起播时显示搜索，关键词取自 view_uri', () {
      final c = PlaybackContext.fromPlayer(
        contextUri: '',
        viewUri: 'spotify:search:lemon+yonezu',
      );
      expect(c.kind, PlaybackContextKind.search);
      expect(c.name, 'lemon yonezu');
    });

    test('认不出来源时为 none', () {
      expect(PlaybackContext.fromPlayer(contextUri: '').isNone, isTrue);
      expect(
        PlaybackContext.fromPlayer(contextUri: 'spotify:internal:x').isNone,
        isTrue,
      );
    });
  });

  test('ConnectPlayerState 解析上下文名、曲目来源与起播页面', () {
    final state = ConnectPlayerState.fromJson({
      'context_uri': 'spotify:playlist:abc',
      'context_metadata': {'context_description': 'Lofi Beats'},
      'play_origin': {
        'feature_identifier': 'playlist',
        'view_uri': 'spotify:playlist:abc',
      },
      'track': {
        'uri': 'spotify:track:t1',
        'provider': 'queue',
        'metadata': {'title': 'Song', 'album_title': 'Album'},
      },
    });
    expect(state.contextDescription, 'Lofi Beats');
    expect(state.trackProvider, 'queue');
    expect(state.isFromQueue, isTrue);
    expect(state.featureIdentifier, 'playlist');
    expect(state.sourceContext.kind, PlaybackContextKind.playlist);
    expect(state.sourceContext.name, 'Lofi Beats');
  });

  test('值相等：同类型同名同 URI 的两个实例相等', () {
    expect(
      PlaybackContext.fromUri('spotify:album:a', name: 'A'),
      const PlaybackContext.album('A', uri: 'spotify:album:a'),
    );
    expect(
      const PlaybackContext.album('A', uri: 'spotify:album:a').withName('B'),
      isNot(const PlaybackContext.album('A', uri: 'spotify:album:a')),
    );
  });

  test('会话持久化保留新类型；旧会话里的类型名照常还原', () {
    const track = SpotifyTrack(id: 't1', name: 'Song');
    for (final ctx in const [
      PlaybackContext.podcast('Show', uri: 'spotify:show:s'),
      PlaybackContext.autoplay(uri: 'spotify:playlist:radio'),
      PlaybackContext.radio('Lemon', uri: 'spotify:playlist:radio'),
      PlaybackContext.playlist('List', uri: 'spotify:playlist:l'),
    ]) {
      final json = PlaybackSession(
        tracks: const [track],
        index: 0,
        current: track,
        context: ctx,
      ).toJson();
      expect(PlaybackSession.fromJson(json)?.context, ctx);
    }
    final legacy = PlaybackContext.fromType(
      'unknown-type',
      uri: 'spotify:album:a',
    );
    expect(legacy.kind, PlaybackContextKind.album);
  });

  test('旧会话把播客存成 collection：按 show / episode URI 还原为播客', () {
    final show = PlaybackContext.fromType(
      'collection',
      name: 'Show',
      uri: 'spotify:show:s',
    );
    expect(show, const PlaybackContext.podcast('Show', uri: 'spotify:show:s'));
    expect(
      PlaybackContext.fromType('collection', uri: 'spotify:episode:e').kind,
      PlaybackContextKind.podcast,
    );
    // The real library is unaffected
    expect(
      PlaybackContext.fromType(
        'collection',
        uri: 'spotify:user:me:collection',
      ).kind,
      PlaybackContextKind.collection,
    );
  });

  test('顶栏文案：每种类型都有专门说法，只有 device / none 退回「当前播放」', () {
    final l10n = AppLocalizationsZh();
    for (final kind in PlaybackContextKind.values) {
      final label = l10n.playingFrom(PlaybackContext(kind: kind, name: 'x'));
      if (kind == PlaybackContextKind.device ||
          kind == PlaybackContextKind.none) {
        expect(label, l10n.nowPlaying, reason: kind.name);
      } else {
        expect(label, isNot(l10n.nowPlaying), reason: kind.name);
      }
    }
    expect(
      l10n.playingFrom(const PlaybackContext.autoplay()),
      l10n.playingAutoplay,
    );
  });
}
