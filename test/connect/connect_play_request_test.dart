import 'package:flutify_app/models/playback_context.dart';
import 'package:flutify_app/models/track.dart';
import 'package:flutify_app/services/connect/connect_play_request.dart';
import 'package:flutify_app/ui/widgets/track_table/track_sort.dart';
import 'package:flutter_test/flutter_test.dart';

SpotifyTrack _t(String id, {String? uri}) =>
    SpotifyTrack(id: id, name: id, uri: uri ?? 'spotify:track:$id');

void main() {
  final tracks = [_t('a'), _t('b'), _t('c')];

  test('歌单 / 专辑 / 艺人：交给远程展开上下文，从点的那首开始', () {
    for (final uri in [
      'spotify:playlist:p1',
      'spotify:album:a1',
      'spotify:artist:r1',
    ]) {
      final r = ConnectPlayRequest.from(
        context: PlaybackContext.fromUri(uri, name: 'x'),
        tracks: tracks,
        start: tracks[1],
        username: 'me',
      )!;
      expect(r.contextUri, uri);
      expect(r.trackUri, 'spotify:track:b');
      expect(r.trackUris, isEmpty);
    }
  });

  test('用户排过序的歌单（不随机）：和官方一样，歌单 URI 和排好序的整个列表一起带上', () {
    final ctx = const PlaybackContext.playlist(
      'x',
      uri: 'spotify:playlist:p1',
    ).withReordered(true);

    final whole = ConnectPlayRequest.from(
      context: ctx,
      tracks: tracks,
      username: 'me',
    )!;
    expect(whole.contextUri, 'spotify:playlist:p1');
    expect(whole.trackUris, [
      'spotify:track:a',
      'spotify:track:b',
      'spotify:track:c',
    ]);
    expect(whole.trackUri, isNull);
    expect(whole.trackIndex, isNull);
    // Neither the pre-sort order nor an official form is present: send neither
    expect(whole.sortingCriteria, isEmpty);
    expect(whole.originalIndexes, isEmpty);

    final fromStart = ConnectPlayRequest.from(
      context: ctx,
      tracks: tracks,
      start: tracks[1],
      username: 'me',
    )!;
    expect(fromStart.contextUri, 'spotify:playlist:p1');
    expect(fromStart.trackUris, [
      'spotify:track:a',
      'spotify:track:b',
      'spotify:track:c',
    ]);
    expect(fromStart.trackUri, 'spotify:track:b');
    expect(fromStart.trackIndex, 1);
  });

  test('所有官方排序维度：带对应 sorting.criteria，每行的 original_index 是原顺序位置', () {
    final original = [_t('c'), _t('a'), _t('b')];
    const base = PlaybackContext.playlist('x', uri: 'spotify:playlist:p1');
    for (final (sort, criteria) in [
      (const TrackSort(TrackSortKey.title), 'title,original_index'),
      (
        const TrackSort(TrackSortKey.title, descending: true),
        'title DESC,original_index',
      ),
      (const TrackSort(TrackSortKey.duration), 'duration,original_index'),
      (
        const TrackSort(TrackSortKey.duration, descending: true),
        'duration DESC,original_index',
      ),
      (
        const TrackSort(TrackSortKey.artist),
        'artist_name,album_title,album_disc_number,album_track_number,original_index',
      ),
      (
        const TrackSort(TrackSortKey.artist, descending: true),
        'artist_name DESC,album_title,album_disc_number,album_track_number,original_index',
      ),
      (
        const TrackSort(TrackSortKey.album),
        'album_title,artist_name,album_disc_number,album_track_number,original_index',
      ),
      (
        const TrackSort(TrackSortKey.album, descending: true),
        'album_title DESC,artist_name,album_disc_number,album_track_number,original_index',
      ),
      (
        const TrackSort(TrackSortKey.addedAt),
        'added_at,album_title,album_disc_number,album_track_number,original_index',
      ),
      (
        const TrackSort(TrackSortKey.addedAt, descending: true),
        'added_at DESC,album_title,album_disc_number,album_track_number,original_index',
      ),
    ]) {
      final sorted = sort.apply(original);
      final r = ConnectPlayRequest.from(
        context: sort.mark(base, original),
        tracks: sorted,
        start: sorted[1],
        username: 'me',
      )!;
      expect(r.contextUri, 'spotify:playlist:p1', reason: criteria);
      expect(r.sortingCriteria, criteria, reason: criteria);
      expect(r.trackUris, [for (final t in sorted) t.uri], reason: criteria);
      expect(r.originalIndexes, [
        for (final t in sorted) original.indexOf(t),
      ], reason: criteria);
      expect(r.trackIndex, 1, reason: criteria);
    }
  });

  test('自定义顺序（拖动）：不算排序，交给远程展开上下文，不带 criteria', () {
    const base = PlaybackContext.playlist('x', uri: 'spotify:playlist:p1');
    final ctx = TrackSort.custom.mark(base, tracks);
    expect(ctx.reordered, isFalse);
    expect(ctx.sortingCriteria, isEmpty);
    final r = ConnectPlayRequest.from(
      context: ctx,
      tracks: tracks,
      start: tracks[2],
      username: 'me',
    )!;
    expect(r.contextUri, 'spotify:playlist:p1');
    expect(r.trackUris, isEmpty);
    expect(r.sortingCriteria, isEmpty);
  });

  test('起始曲目不在列表里时补在最前面，它没有 original_index', () {
    final original = [_t('b'), _t('a')];
    const sort = TrackSort(TrackSortKey.title);
    final r = ConnectPlayRequest.from(
      context: sort.mark(
        const PlaybackContext.playlist('x', uri: 'spotify:playlist:p1'),
        original,
      ),
      tracks: sort.apply(original),
      start: _t('z'),
      username: 'me',
    )!;
    expect(r.trackUris, [
      'spotify:track:z',
      'spotify:track:a',
      'spotify:track:b',
    ]);
    expect(r.originalIndexes, [null, 1, 0]);
    expect(r.trackIndex, 0);
  });

  test('用户排过序但随机播放：顺序无所谓，仍交给远程展开上下文', () {
    final ctx = const PlaybackContext.playlist(
      'x',
      uri: 'spotify:playlist:p1',
    ).withReordered(true, sortingCriteria: 'title,original_index');
    final r = ConnectPlayRequest.from(
      context: ctx,
      tracks: tracks,
      username: 'me',
      shuffle: true,
    )!;
    expect(r.contextUri, 'spotify:playlist:p1');
    expect(r.trackUris, isEmpty);
    expect(r.sortingCriteria, isEmpty);
  });

  test('用户排过序的已点赞歌曲：collection 上下文加排好序的列表；没有用户名时只带列表', () {
    final ctx = const PlaybackContext.collection(
      'Liked',
      uri: 'spotify:collection:tracks',
    ).withReordered(true);
    final r = ConnectPlayRequest.from(
      context: ctx,
      tracks: tracks,
      username: 'me',
    )!;
    expect(r.contextUri, 'spotify:user:me:collection');
    expect(r.trackUris, hasLength(3));

    final noUser = ConnectPlayRequest.from(
      context: ctx,
      tracks: tracks,
      username: '',
    )!;
    expect(noUser.contextUri, isEmpty);
    expect(noUser.trackUris, hasLength(3));
  });

  test('从头播放整个上下文：不带 skip_to', () {
    final r = ConnectPlayRequest.from(
      context: const PlaybackContext.album('x', uri: 'spotify:album:a1'),
      tracks: tracks,
      username: 'me',
    )!;
    expect(r.trackUri, isNull);
    expect(r.trackIndex, isNull);
  });

  test('已点赞的歌曲：换成按用户名的 collection；没有用户名时退回临时列表', () {
    const liked = PlaybackContext.collection(
      'Liked',
      uri: 'spotify:collection:tracks',
    );
    final r = ConnectPlayRequest.from(
      context: liked,
      tracks: tracks,
      start: tracks[2],
      username: 'me',
    )!;
    expect(r.contextUri, 'spotify:user:me:collection');
    expect(r.trackUri, 'spotify:track:c');

    final noUser = ConnectPlayRequest.from(
      context: liked,
      tracks: tracks,
      start: tracks[2],
      username: '',
    )!;
    expect(noUser.contextUri, isEmpty);
    expect(noUser.trackUris, hasLength(3));
  });

  test('搜索结果 / 无上下文：临时列表，从点的那首的下标开始', () {
    final r = ConnectPlayRequest.from(
      context: const PlaybackContext.search('q'),
      tracks: tracks,
      start: tracks[1],
      username: 'me',
    )!;
    expect(r.contextUri, isEmpty);
    expect(r.trackUris, [
      'spotify:track:a',
      'spotify:track:b',
      'spotify:track:c',
    ]);
    expect(r.trackIndex, 1);

    final single = ConnectPlayRequest.from(
      context: PlaybackContext.none,
      tracks: const [],
      start: _t('z'),
      username: 'me',
    )!;
    expect(single.trackUris, ['spotify:track:z']);
    expect(single.trackIndex, 0);
  });

  test('没有 Spotify URI 的曲目被跳过；起始曲目没有时返回 null（本机播放）', () {
    final odd = _t('x', uri: 'file:///x.mp3');
    final r = ConnectPlayRequest.from(
      context: PlaybackContext.none,
      tracks: [tracks[0], odd, tracks[1]],
      start: tracks[1],
      username: 'me',
    )!;
    expect(r.trackUris, ['spotify:track:a', 'spotify:track:b']);
    expect(r.trackIndex, 1);

    expect(
      ConnectPlayRequest.from(
        context: PlaybackContext.none,
        tracks: [odd],
        start: odd,
        username: 'me',
      ),
      isNull,
    );
  });

  test('超长列表：整份带上，不截断，下标指向点的那首', () {
    final many = [for (var i = 0; i < 1800; i++) _t('t$i')];
    final r = ConnectPlayRequest.from(
      context: PlaybackContext.none,
      tracks: many,
      start: many[600],
      username: 'me',
    )!;
    expect(r.trackUris, hasLength(1800));
    expect(r.trackUris.first, 'spotify:track:t0');
    expect(r.trackIndex, 600);
    expect(r.trackUris[r.trackIndex!], 'spotify:track:t600');
  });
}
