import 'dart:async';

import 'package:flutify_app/models/lyrics.dart';
import 'package:flutify_app/models/lyrics_query.dart';
import 'package:flutify_app/models/lyrics_source.dart';
import 'package:flutify_app/services/lyrics/amll_ttml_source.dart';
import 'package:flutify_app/services/lyrics/community_lyrics.dart';
import 'package:flutify_app/services/lyrics/lyrics_disk_cache.dart';
import 'package:flutify_app/services/lyrics/lyrics_resolver.dart';
import 'package:flutify_app/services/lyrics/translation_source.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

const _query = LyricsQuery(trackId: 'track1', title: 'Song', artist: 'Singer');
const _line = SpotifyLyrics(
  lines: [LyricLine(startTimeMs: 1000, words: 'first line')],
);
const _ttml =
    '<tt xmlns="http://www.w3.org/ns/ttml" itunes:timing="Word" xmlns:itunes="http://music.apple.com/lyric-ttml-internal"><body><div>'
    '<p begin="00:01.000" end="00:02.000"><span begin="00:01.000" end="00:02.000">amll</span></p>'
    '</div></body></tt>';

SpotifyLyrics _rich(LyricsProvider provider) => SpotifyLyrics(
  syncType: 'SYLLABLE_SYNCED',
  provider: provider,
  lines: const [
    LyricLine(
      startTimeMs: 1000,
      words: 'rich',
      wordTimings: [
        LyricWord(startTimeMs: 1000, endTimeMs: 2000, text: 'rich'),
      ],
    ),
  ],
);

class _FakeSource implements TranslationSource, OriginalLyricsSource {
  @override
  final LyricsProvider provider;
  final Completer<SourceLyricsLookup> result = Completer();
  var calls = 0;

  _FakeSource(this.provider);

  @override
  LyricsDiskCache? get cache => null;

  @override
  Future<SourceLyricsLookup> findLyrics(LyricsQuery query) {
    calls++;
    return result.future;
  }

  @override
  Future<TranslationSourceLookup> find(
    LyricsQuery q,
    List<LyricLine> o,
  ) async => const TranslationSourceLookup(null);

  @override
  Future<void> forget(LyricsQuery query) async {}
}

void main() {
  late Completer<SpotifyLyrics> official;
  late Completer<http.Response> amllResponse;
  late _FakeSource qq;
  late _FakeSource netease;
  late LyricsResolver resolver;

  setUp(() {
    official = Completer();
    amllResponse = Completer();
    qq = _FakeSource(LyricsProvider.qqMusic);
    netease = _FakeSource(LyricsProvider.netease);
    resolver = LyricsResolver(
      (_) => official.future,
      amllTtml: AmllTtmlLyricsSource(MockClient((_) => amllResponse.future)),
      qqTranslation: qq,
      translation: netease,
      preferRichLyrics: () => true,
      translationEnabled: () => false,
      sourceOrder: () => LyricsSource.defaultOrder,
    );
  });

  test('AMLL 与 QQ 在 Spotify 返回前就同时发出，网易云不提前查', () async {
    final pending = resolver.resolve(_query);
    await Future<void>.delayed(Duration.zero);
    expect(qq.calls, 1);
    expect(netease.calls, 0);

    official.complete(_line);
    qq.result.complete(SourceLyricsLookup(_rich(LyricsProvider.qqMusic)));
    amllResponse.complete(http.Response('', 404));
    expect((await pending).lyrics.provider, LyricsProvider.qqMusic);
    expect(netease.calls, 0);
  });

  test('QQ 先返回也不越级：AMLL 命中逐字时仍采用 AMLL', () async {
    final pending = resolver.resolve(_query);
    official.complete(_line);
    qq.result.complete(SourceLyricsLookup(_rich(LyricsProvider.qqMusic)));
    await Future<void>.delayed(const Duration(milliseconds: 10));
    amllResponse.complete(http.Response(_ttml, 200));
    expect((await pending).lyrics.provider, LyricsProvider.amllTtml);
  });

  test('AMLL 与 QQ 都没有逐字时才查网易云', () async {
    final pending = resolver.resolve(_query);
    official.complete(_line);
    amllResponse.complete(http.Response('', 404));
    qq.result.complete(const SourceLyricsLookup(null));
    await Future<void>.delayed(Duration.zero);
    netease.result.complete(SourceLyricsLookup(_rich(LyricsProvider.netease)));
    expect((await pending).lyrics.provider, LyricsProvider.netease);
    expect(netease.calls, 1);
  });
}
