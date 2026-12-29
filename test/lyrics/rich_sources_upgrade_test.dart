import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutify_app/core/rust_core.dart';
import 'package:flutify_app/models/app_preferences.dart';
import 'package:flutify_app/models/lyrics.dart';
import 'package:flutify_app/models/lyrics_query.dart';
import 'package:flutify_app/models/track.dart';
import 'package:flutify_app/providers/spotify_provider.dart';
import 'package:flutify_app/services/lyric_bridge/lyric_bridge_channel.dart';
import 'package:flutify_app/services/lyric_bridge/lyric_metadata_controls.dart';
import 'package:flutify_app/services/lyrics/amll_ttml_source.dart';
import 'package:flutify_app/services/lyrics/lrc_parser.dart';
import 'package:flutify_app/services/lyrics/lrclib_client.dart';
import 'package:flutify_app/services/lyrics/lrclib_lyrics_source.dart';
import 'package:flutify_app/services/lyrics/lyrics_disk_cache.dart';
import 'package:flutify_app/services/lyrics/lyrics_resolver.dart';
import 'package:flutify_app/services/lyrics/netease_client.dart';
import 'package:flutify_app/services/lyrics/netease_translation_source.dart';
import 'package:flutify_app/services/lyrics/qq_music_client.dart';
import 'package:flutify_app/services/lyrics/qq_translation_source.dart';
import 'package:flutify_app/services/media_controls/system_media_controls.dart';
import 'package:flutify_app/services/spotify_api_service.dart';
import 'package:flutify_app/services/storage_service.dart';
import 'package:flutify_app/services/taskbar_lyrics/taskbar_lyrics_channel.dart';
import 'package:flutify_app/services/taskbar_lyrics/taskbar_lyrics_controls.dart';
import 'package:flutify_app/src/rust/api/lyrics.dart' as rust;
import 'package:flutter_rust_bridge/flutter_rust_bridge_for_generated.dart'
    show ExternalLibrary;
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:shared_preferences/shared_preferences.dart';

const _query = LyricsQuery(
  trackId: 'lemon-track',
  title: 'Lemon',
  artist: 'Kenshi Yonezu',
  durationMs: 255000,
);

const _spotifyLineSynced = SpotifyLyrics(
  syncType: 'LINE_SYNCED',
  language: 'ja',
  provider: LyricsProvider.spotify,
  lines: [
    LyricLine(startTimeMs: 1500, words: '夢ならばどれほどよかったでしょう'),
    LyricLine(startTimeMs: 7000, words: '未だにあなたのことを夢にみる'),
    LyricLine(startTimeMs: 13000, words: '忘れた物を取りに帰るように'),
    LyricLine(startTimeMs: 19000, words: '古びた思い出の埃を払う'),
  ],
);

const _richAmllLyrics = SpotifyLyrics(
  syncType: 'SYLLABLE_SYNCED',
  language: 'ja',
  provider: LyricsProvider.amllTtml,
  songwriters: ['Kenshi Yonezu'],
  lines: [
    LyricLine(
      startTimeMs: 1500,
      endTimeMs: 6200,
      words: '夢ならばどれほどよかったでしょう',
      wordTimings: [
        LyricWord(startTimeMs: 1500, endTimeMs: 2200, text: '夢'),
        LyricWord(startTimeMs: 2200, endTimeMs: 6200, text: 'ならばどれほどよかったでしょう'),
      ],
      backgroundWords: [
        LyricWord(startTimeMs: 5500, endTimeMs: 6200, text: 'ooh'),
      ],
      backgroundText: 'ooh',
      backgroundTranslation: '哦',
      backgroundPronunciation: 'oo',
      agentId: 'v1',
      alignment: LyricAlignment.start,
    ),
    LyricLine(
      startTimeMs: 7000,
      endTimeMs: 12000,
      words: '未だにあなたのことを夢にみる',
      wordTimings: [
        LyricWord(startTimeMs: 7000, endTimeMs: 12000, text: '未だにあなたのことを夢にみる'),
      ],
      agentId: 'v2',
      alignment: LyricAlignment.end,
    ),
    LyricLine(
      startTimeMs: 13000,
      endTimeMs: 18000,
      words: '忘れた物を取りに帰るように',
      wordTimings: [
        LyricWord(startTimeMs: 13000, endTimeMs: 18000, text: '忘れた物を取りに帰るように'),
      ],
    ),
    LyricLine(
      startTimeMs: 19000,
      endTimeMs: 24000,
      words: '古びた思い出の埃を払う',
      wordTimings: [
        LyricWord(startTimeMs: 19000, endTimeMs: 24000, text: '古びた思い出の埃を払う'),
      ],
    ),
  ],
);

const _fakeQrcHex = 'AABBCCDDEEFF00112233445566778899';
const _fakeTransHex = '11223344556677889900AABBCCDDEEFF';
const _fakeRomaHex = 'FFEEDDCCBBAA99887766554433221100';

http.Response _json(Object body, [int status = 200]) => http.Response(
  jsonEncode(body),
  status,
  headers: {'content-type': 'application/json; charset=utf-8'},
);

http.Response _qqRpc(Object data) => _json({
  'code': 0,
  'request': {'code': 0, 'data': data},
});

rust.RichLyricsDto _sampleQrcDto() => const rust.RichLyricsDto(
  syncType: 'SYLLABLE_SYNCED',
  language: 'ja',
  songwriters: ['Kenshi Yonezu'],
  lines: [
    rust.RichLyricLineDto(
      startTimeMs: 0,
      endTimeMs: 500,
      words: '作词：Kenshi Yonezu',
      translation: '',
      pronunciation: '',
      wordTimings: [],
      backgroundWords: [],
      backgroundText: '',
      backgroundTranslation: '',
      backgroundPronunciation: '',
      agentId: null,
      alignment: rust.RichLyricAlignmentDto.full,
    ),
    rust.RichLyricLineDto(
      startTimeMs: 1500,
      endTimeMs: 6200,
      words: '夢ならばどれほどよかったでしょう',
      translation: '如果这一切都是梦境该有多好',
      pronunciation: 'yu me na ra ba',
      wordTimings: [
        rust.RichLyricWordDto(
          startTimeMs: 1500,
          endTimeMs: 1900,
          text: '夢',
          pronunciation: 'yu me',
          isWhitespace: false,
        ),
        rust.RichLyricWordDto(
          startTimeMs: 1900,
          endTimeMs: 6200,
          text: 'ならばどれほどよかったでしょう',
          pronunciation: 'na ra ba',
          isWhitespace: false,
        ),
      ],
      backgroundWords: [],
      backgroundText: '',
      backgroundTranslation: '',
      backgroundPronunciation: '',
      agentId: null,
      alignment: rust.RichLyricAlignmentDto.full,
    ),
    rust.RichLyricLineDto(
      startTimeMs: 7000,
      endTimeMs: 12000,
      words: '未だにあなたのことを夢にみる',
      translation: '至今仍会在梦中与你相见',
      pronunciation: 'i ma da ni',
      wordTimings: [
        rust.RichLyricWordDto(
          startTimeMs: 7000,
          endTimeMs: 12000,
          text: '未だにあなたのことを夢にみる',
          pronunciation: 'i ma da ni',
          isWhitespace: false,
        ),
      ],
      backgroundWords: [],
      backgroundText: '',
      backgroundTranslation: '',
      backgroundPronunciation: '',
      agentId: null,
      alignment: rust.RichLyricAlignmentDto.full,
    ),
    rust.RichLyricLineDto(
      startTimeMs: 13000,
      endTimeMs: 18000,
      words: '忘れた物を取りに帰るように',
      translation: '仿佛回去取回遗忘之物般',
      pronunciation: 'wa su re ta',
      wordTimings: [
        rust.RichLyricWordDto(
          startTimeMs: 13000,
          endTimeMs: 18000,
          text: '忘れた物を取りに帰るように',
          pronunciation: 'wa su re ta',
          isWhitespace: false,
        ),
      ],
      backgroundWords: [],
      backgroundText: '',
      backgroundTranslation: '',
      backgroundPronunciation: '',
      agentId: null,
      alignment: rust.RichLyricAlignmentDto.full,
    ),
    rust.RichLyricLineDto(
      startTimeMs: 19000,
      endTimeMs: 24000,
      words: '古びた思い出の埃を払う',
      translation: '拂去陈旧回忆上的尘埃',
      pronunciation: 'fu ru bi ta',
      wordTimings: [
        rust.RichLyricWordDto(
          startTimeMs: 19000,
          endTimeMs: 24000,
          text: '古びた思い出の埃を払う',
          pronunciation: 'fu ru bi ta',
          isWhitespace: false,
        ),
      ],
      backgroundWords: [],
      backgroundText: '',
      backgroundTranslation: '',
      backgroundPronunciation: '',
      agentId: null,
      alignment: rust.RichLyricAlignmentDto.full,
    ),
  ],
);

void main() {
  late Directory dir;
  late LyricsDiskCache cache;

  setUp(() {
    dir = Directory.systemTemp.createTempSync('flutify_rich_sources_test');
    cache = LyricsDiskCache(dir);
  });
  tearDown(() => dir.deleteSync(recursive: true));

  group('QQ Music QRC + Roma upgrade', () {
    test(
      'lyricRich sends crypt:1, qrc:1, roma:1 and decodes encrypted hex payload',
      () async {
        Map<String, Object?>? sentParams;
        final client = QqMusicClient(
          MockClient((req) async {
            sentParams = (jsonDecode(req.body)['request']['param'] as Map)
                .cast<String, Object?>();
            return _qqRpc({
              'lyric': _fakeQrcHex,
              'trans': _fakeTransHex,
              'roma': _fakeRomaHex,
            });
          }),
        );

        final res = await client.lyricRich(213086592, songType: 0);
        expect(res.networkError, isFalse);
        expect(sentParams, {
          'songId': 213086592,
          'type': 0,
          'crypt': 1,
          'qrc': 1,
          'qrc_t': 0,
          'lrc_t': 0,
          'trans': 1,
          'trans_t': 0,
          'roma': 1,
          'roma_t': 0,
        });
        expect(res.value!.hasQrc, isTrue);
        expect(res.value!.qrcHex, _fakeQrcHex);
        expect(res.value!.transHex, _fakeTransHex);
        expect(res.value!.romaHex, _fakeRomaHex);
        expect(QqMusicLyrics.decode(res.value!.encode())?.qrcHex, _fakeQrcHex);
      },
    );

    test(
      'lyricRich falls back cleanly to crypt:0 Base64 LRC when QRC is empty',
      () async {
        final cryptValues = <int>[];
        const plainLrc = '[00:01.00]Fallback line\n[00:02.00]Second line';
        const plainTrans = '[00:01.00]回退行\n[00:02.00]第二行';
        final client = QqMusicClient(
          MockClient((req) async {
            final param = jsonDecode(req.body)['request']['param'] as Map;
            final crypt = param['crypt'] as int;
            cryptValues.add(crypt);
            if (crypt == 1) {
              return _qqRpc({'lyric': '', 'trans': '', 'roma': ''});
            }
            return _qqRpc({
              'lyric': base64Encode(utf8.encode(plainLrc)),
              'trans': base64Encode(utf8.encode(plainTrans)),
            });
          }),
        );

        final res = await client.lyricRich(42);
        expect(res.networkError, isFalse);
        expect(cryptValues, [1, 0]);
        expect(res.value!.hasQrc, isFalse);
        expect(res.value!.lrc, plainLrc);
        expect(res.value!.tlyric, plainTrans);
      },
    );

    test(
      'QqTranslationSource decodes QRC into SYLLABLE_SYNCED, upgrades v2 cache, and aligns pronunciation',
      () async {
        // Seed an old v2 plain-LRC cache entry to ensure v3 upgrades transparently.
        await cache.write(
          'qqmusic|v2|${_query.trackId}',
          const QqMusicLyrics(lrc: '[00:01.00]old plain').encode(),
        );
        expect(
          QqTranslationSource.cacheKey(_query),
          'qqmusic|v5|${_query.trackId}',
        );

        var rpcCalls = 0;
        var decodeCalls = 0;
        final source = QqTranslationSource(
          QqMusicClient(
            MockClient((req) async {
              rpcCalls++;
              if (req.method == 'GET') {
                return _json({
                  'code': 0,
                  'data': {
                    'song': {
                      'itemlist': [
                        {
                          'id': '213086592',
                          'name': 'Lemon',
                          'singer': 'Kenshi Yonezu',
                        },
                      ],
                    },
                  },
                });
              }
              final method = jsonDecode(req.body)['request']['method'];
              if (method == 'get_song_detail_yqq') {
                return _qqRpc({
                  'track_info': {
                    'id': 213086592,
                    'title': 'Lemon',
                    'type': 0,
                    'interval': 255,
                    'singer': [
                      {'name': 'Kenshi Yonezu'},
                    ],
                  },
                });
              }
              return _qqRpc({
                'lyric': _fakeQrcHex,
                'trans': _fakeTransHex,
                'roma': _fakeRomaHex,
              });
            }),
          ),
          cache: cache,
          qrcDecoder: (lyricHex, trans, roma) {
            decodeCalls++;
            expect(lyricHex, _fakeQrcHex);
            expect(trans, _fakeTransHex);
            expect(roma, _fakeRomaHex);
            return _sampleQrcDto();
          },
        );

        final found = await source.findLyrics(_query);
        expect(found.networkError, isFalse);
        final lyrics = found.lyrics!;
        expect(lyrics.provider, LyricsProvider.qqMusic);
        expect(lyrics.translationProvider, LyricsProvider.qqMusic);
        expect(lyrics.isSyllableSynced, isTrue);
        expect(lyrics.songwriters, ['Kenshi Yonezu']);
        // Early credit line stripped while 4 sung lines preserved.
        expect(lyrics.lines, hasLength(4));
        expect(lyrics.lines.first.endTimeMs, 6200);
        expect(lyrics.lines.first.wordTimings.first.pronunciation, 'yu me');
        expect(lyrics.lines.first.pronunciation, 'yu me na ra ba');
        expect(lyrics.lines.first.translation, '如果这一切都是梦境该有多好');
        expect(rpcCalls, 3);

        // Pronunciation lookup reuses v3 cache with zero extra HTTP requests.
        final pron = await source.findPronunciation(
          _query,
          _spotifyLineSynced.lines,
        );
        expect(pron.networkError, isFalse);
        expect(pron.lines, [
          'yu me na ra ba',
          'i ma da ni',
          'wa su re ta',
          'fu ru bi ta',
        ]);
        expect(rpcCalls, 3);

        // Translation lookup also reuses decoded QRC cache cleanly.
        final trans = await source.find(_query, _spotifyLineSynced.lines);
        expect(trans.lines?.first.words, '如果这一切都是梦境该有多好');
        expect(rpcCalls, 3);
        // Matching, original text, pronunciation and translation share one
        // decryption result: the synchronous FFI runs only once
        expect(decodeCalls, 1);
      },
    );

    test(
      'real Rust FFI decryptAndParseQrc parses real Lemon QRC fixture if dylib built',
      () async {
        final dylib = File(
          Platform.isMacOS
              ? 'rust/flutify_core/target/release/librust_lib_flutify.dylib'
              : Platform.isWindows
              ? 'rust/flutify_core/target/release/rust_lib_flutify.dll'
              : 'rust/flutify_core/target/release/librust_lib_flutify.so',
        );
        if (!dylib.existsSync()) return;
        await RustCore.initialize(
          exitOnFailure: false,
          externalLibrary: ExternalLibrary.open(dylib.absolute.path),
        );
        final fixture =
            jsonDecode(
                  File(
                    'rust/flutify_core/tests/fixtures/qq_qrc_lemon.json',
                  ).readAsStringSync(),
                )
                as Map<String, dynamic>;
        final dto = rust.decryptAndParseQrc(
          lyricHex: fixture['lyric'] as String,
          transHexOrText: fixture['trans'] as String,
          romaHexOrText: fixture['roma'] as String,
        );
        expect(dto.syncType, 'SYLLABLE_SYNCED');
        expect(dto.lines.any((l) => l.wordTimings.isNotEmpty), isTrue);
        expect(dto.lines.any((l) => l.pronunciation.isNotEmpty), isTrue);
        expect(dto.lines.any((l) => l.translation.isNotEmpty), isTrue);
      },
    );
  });

  group('NetEase YRC + Roma upgrade', () {
    const sampleYrc =
        '{"t":0,"c":[{"tx":"作词: "},{"tx":"Kenshi Yonezu"}]}\n'
        '[1500,4700](1500,400,0)夢(1900,4300,0)ならばどれほどよかったでしょう\n'
        '[7000,5000](7000,5000,0)未だにあなたのことを夢にみる\n'
        '[13000,5000](13000,5000,0)忘れた物を取りに帰るように\n'
        '[19000,5000](19000,5000,0)古びた思い出の埃を払う';
    const sampleYtlrc =
        '[00:01.500]如果这一切都是梦境该有多好\n'
        '[00:07.000]至今仍会在梦中与你相见\n'
        '[00:13.000]仿佛回去取回遗忘之物般\n'
        '[00:19.000]拂去陈旧回忆上的尘埃';
    const sampleYromalrc =
        '[00:01.500]yu me na ra ba\n'
        '[00:07.000]i ma da ni\n'
        '[00:13.000]wa su re ta\n'
        '[00:19.000]fu ru bi ta';

    test(
      'NeteaseClient.lyric requests /api/song/lyric/v1 and parses all 6 lyric fields',
      () async {
        late Uri capturedUrl;
        final client = NeteaseClient(
          MockClient((req) async {
            capturedUrl = req.url;
            return _json({
              'code': 200,
              'lrc': {'lyric': '[00:01.50]夢ならば'},
              'tlyric': {'lyric': '[00:01.50]如果是梦'},
              'romalrc': {'lyric': '[00:01.50]yu me'},
              'yrc': {'lyric': sampleYrc},
              'ytlrc': {'lyric': sampleYtlrc},
              'yromalrc': {'lyric': sampleYromalrc},
            });
          }),
          sleep: (_) async {},
        );

        final res = await client.lyric(536622304);
        expect(res.networkError, isFalse);
        expect(capturedUrl.path, '/api/song/lyric/v1');
        expect(capturedUrl.queryParameters, {
          'id': '536622304',
          'cp': 'false',
          'lv': '0',
          'kv': '0',
          'tv': '0',
          'rv': '0',
          'yv': '0',
          'ytv': '0',
          'yrv': '0',
        });
        final bundle = res.value!;
        expect(bundle.yrc, sampleYrc);
        expect(bundle.ytlrc, sampleYtlrc);
        expect(bundle.yromalrc, sampleYromalrc);
        expect(bundle.romalrc, '[00:01.50]yu me');
        final decoded = NeteaseLyricBundle.decode(bundle.encode())!;
        expect(decoded.yrc, sampleYrc);
        expect(decoded.yromalrc, sampleYromalrc);
      },
    );

    test(
      'NeteaseTranslationSource parses YRC into SYLLABLE_SYNCED, upgrades v3->v4 cache, and falls back to LRC when yrc empty',
      () async {
        expect(
          NeteaseTranslationSource.cacheKey(_query),
          'netease|v5|${_query.trackId}',
        );
        await cache.write(
          'netease|v3|${_query.trackId}',
          const NeteaseLyricBundle(lrc: '[00:01.00]stale').encode(),
        );

        var yrcEnabled = true;
        final source = NeteaseTranslationSource(
          NeteaseClient(
            MockClient((req) async {
              if (req.url.path.contains('search')) {
                return _json({
                  'code': 200,
                  'result': {
                    'songs': [
                      {
                        'id': 536622304,
                        'name': 'Lemon',
                        'artists': [
                          {'name': 'Kenshi Yonezu'},
                        ],
                        'duration': 255000,
                      },
                    ],
                  },
                });
              }
              return _json({
                'code': 200,
                'lrc': {
                  'lyric':
                      '[00:01.50]夢ならばどれほどよかったでしょう\n'
                      '[00:07.00]未だにあなたのことを夢にみる\n'
                      '[00:13.00]忘れた物を取りに帰るように\n'
                      '[00:19.00]古びた思い出の埃を払う',
                },
                'tlyric': {'lyric': sampleYtlrc},
                'romalrc': {'lyric': sampleYromalrc},
                if (yrcEnabled) 'yrc': {'lyric': sampleYrc},
                if (yrcEnabled) 'ytlrc': {'lyric': sampleYtlrc},
                if (yrcEnabled) 'yromalrc': {'lyric': sampleYromalrc},
              });
            }),
            sleep: (_) async {},
          ),
          cache: cache,
          sleep: (_) async {},
        );

        final rich = (await source.findLyrics(_query)).lyrics!;
        expect(rich.provider, LyricsProvider.netease);
        expect(rich.translationProvider, LyricsProvider.netease);
        expect(rich.isSyllableSynced, isTrue);
        expect(rich.songwriters, ['Kenshi Yonezu']);
        expect(rich.lines.first.endTimeMs, 6200);
        expect(rich.lines.first.wordTimings.first.text, '夢');
        expect(rich.lines.first.translation, '如果这一切都是梦境该有多好');
        expect(rich.lines.first.pronunciation, 'yu me na ra ba');

        // Fallback when yrc is absent -> LINE_SYNCED with translation & romalrc.
        await source.forget(_query);
        yrcEnabled = false;
        final fallback = (await source.findLyrics(_query)).lyrics!;
        expect(fallback.syncType, 'LINE_SYNCED');
        expect(fallback.isSyllableSynced, isFalse);
        expect(fallback.lines.first.translation, '如果这一切都是梦境该有多好');
        expect(fallback.lines.first.pronunciation, 'yu me na ra ba');
      },
    );
  });

  group('Enhanced LRC in LrcParser & LrclibLyricsSource', () {
    const enhancedLrc =
        '[00:10.00]<00:10.00>Hello <00:10.50>world<00:11.20>\n'
        '[00:12.00]<00:12.00>Bright <00:12.60>stars<00:13.40>';

    test(
      'LrcParser.parseEnhanced detects word timings vs standard LINE_SYNCED',
      () {
        final rich = LrcParser.parseEnhanced(enhancedLrc);
        expect(rich.isSyllableSynced, isTrue);
        expect(rich.lines.first.words, 'Hello world');
        expect(rich.lines.first.endTimeMs, 11200);
        expect(rich.lines.first.wordTimings, hasLength(2));
        expect(rich.lines.first.wordTimings.first.text, 'Hello ');
        expect(rich.lines.first.wordTimings.last.endTimeMs, 11200);

        final plain = LrcParser.parseEnhanced(
          '[00:10.00]Hello world\n[00:12.00]Bright stars',
        );
        expect(plain.syncType, 'LINE_SYNCED');
        expect(plain.isSyllableSynced, isFalse);
      },
    );

    test(
      'LrclibLyricsSource upgrades Enhanced LRC candidates to SYLLABLE_SYNCED including cache hits',
      () async {
        final source = LrclibLyricsSource(
          LrclibClient(
            MockClient((req) async {
              if (req.url.path.endsWith('/get')) {
                return _json({
                  'trackName': 'Starlight',
                  'artistName': 'Artist',
                  'duration': 180,
                  'syncedLyrics': enhancedLrc,
                });
              }
              return _json([]);
            }),
            sleep: (_) async {},
          ),
          cache: cache,
          sleep: (_) async {},
        );
        const q = LyricsQuery(
          trackId: 'elrc-1',
          title: 'Starlight',
          artist: 'Artist',
          durationMs: 180000,
        );

        final first = (await source.find(q)).lyrics!;
        expect(first.isSyllableSynced, isTrue);
        expect(first.provider, LyricsProvider.lrclib);
        expect(first.lines.first.wordTimings, hasLength(2));

        final second = (await source.find(q)).lyrics!;
        expect(second.isSyllableSynced, isTrue);
        expect(second.lines.first.wordTimings, hasLength(2));
      },
    );
  });

  group('Quality-aware LyricsResolver & progressive SpotifyProvider', () {
    test(
      'preferRichLyrics upgrades Spotify LINE_SYNCED to rich source and emits preliminary callback',
      () async {
        final preliminarySeen = <SpotifyLyrics>[];
        final amll = AmllTtmlLyricsSource(
          MockClient((_) async => http.Response('Not Found', 404)),
        );
        final qq = QqTranslationSource(
          QqMusicClient(
            MockClient((req) async {
              if (req.method == 'GET') {
                return _json({
                  'code': 0,
                  'data': {
                    'song': {
                      'itemlist': [
                        {
                          'id': '213086592',
                          'name': 'Lemon',
                          'singer': 'Kenshi Yonezu',
                        },
                      ],
                    },
                  },
                });
              }
              final method = jsonDecode(req.body)['request']['method'];
              if (method == 'get_song_detail_yqq') {
                return _qqRpc({
                  'track_info': {
                    'id': 213086592,
                    'title': 'Lemon',
                    'type': 0,
                    'interval': 255,
                    'singer': [
                      {'name': 'Kenshi Yonezu'},
                    ],
                  },
                });
              }
              return _qqRpc({
                'lyric': _fakeQrcHex,
                'trans': _fakeTransHex,
                'roma': _fakeRomaHex,
              });
            }),
          ),
          qrcDecoder: (_, _, _) => _sampleQrcDto(),
        );

        final resolver = LyricsResolver(
          (_) async => _spotifyLineSynced,
          amllTtml: amll,
          qqTranslation: qq,
          preferRichLyrics: () => true,
          translationEnabled: () => false,
        );

        final resolved = await resolver.resolve(
          _query,
          onPreliminary: preliminarySeen.add,
        );
        expect(preliminarySeen, hasLength(1));
        expect(preliminarySeen.single.provider, LyricsProvider.spotify);
        expect(resolved.cacheable, isTrue);
        expect(resolved.lyrics.provider, LyricsProvider.qqMusic);
        expect(resolved.lyrics.isSyllableSynced, isTrue);
      },
    );

    test(
      'when all rich sources miss or fail, falls back to bestLineFallback and marks cacheable:false on networkError',
      () async {
        final amll = AmllTtmlLyricsSource(
          MockClient((_) async => http.Response('', 503)),
        );
        final resolver = LyricsResolver(
          (_) async => _spotifyLineSynced,
          amllTtml: amll,
          preferRichLyrics: () => true,
          translationEnabled: () => false,
        );

        final resolved = await resolver.resolve(_query);
        expect(resolved.lyrics.provider, LyricsProvider.spotify);
        expect(resolved.lyrics.isSynced, isTrue);
        expect(resolved.cacheable, isFalse);
      },
    );

    test(
      'attaching external translation and pronunciation preserves every rich field on AMLL TTML',
      () async {
        final amll = AmllTtmlLyricsSource(
          MockClient((_) async => http.Response('<tt/>', 200)),
          parser: (_) => _richAmllLyrics,
        );
        final netease = NeteaseTranslationSource(
          NeteaseClient(
            MockClient((req) async {
              if (req.url.path.contains('search')) {
                return _json({
                  'code': 200,
                  'result': {
                    'songs': [
                      {
                        'id': 536622304,
                        'name': 'Lemon',
                        'artists': [
                          {'name': 'Kenshi Yonezu'},
                        ],
                        'duration': 255000,
                      },
                    ],
                  },
                });
              }
              return _json({
                'code': 200,
                'lrc': {
                  'lyric':
                      '[00:01.50]夢ならばどれほどよかったでしょう\n'
                      '[00:07.00]未だにあなたのことを夢にみる\n'
                      '[00:13.00]忘れた物を取りに帰るように\n'
                      '[00:19.00]古びた思い出の埃を払う',
                },
                'tlyric': {
                  'lyric':
                      '[00:01.50]如果这一切都是梦境该有多好\n'
                      '[00:07.00]至今仍会在梦中与你相见\n'
                      '[00:13.00]仿佛回去取回遗忘之物般\n'
                      '[00:19.00]拂去陈旧回忆上的尘埃',
                },
                'romalrc': {
                  'lyric':
                      '[00:01.50]yu me na ra ba\n'
                      '[00:07.00]i ma da ni\n'
                      '[00:13.00]wa su re ta\n'
                      '[00:19.00]fu ru bi ta',
                },
              });
            }),
            sleep: (_) async {},
          ),
          sleep: (_) async {},
        );

        final resolver = LyricsResolver(
          (_) async => _spotifyLineSynced,
          amllTtml: amll,
          translation: netease,
          preferRichLyrics: () => true,
          translationEnabled: () => true,
        );

        final resolved = await resolver.resolve(_query);
        final lyrics = resolved.lyrics;
        expect(lyrics.provider, LyricsProvider.amllTtml);
        expect(lyrics.translationProvider, LyricsProvider.netease);
        expect(lyrics.isSyllableSynced, isTrue);
        expect(lyrics.songwriters, ['Kenshi Yonezu']);

        final l0 = lyrics.lines.first;
        expect(l0.endTimeMs, 6200);
        expect(l0.wordTimings, hasLength(2));
        expect(l0.backgroundText, 'ooh');
        expect(l0.backgroundWords.single.text, 'ooh');
        expect(l0.backgroundTranslation, '哦');
        expect(l0.backgroundPronunciation, 'oo');
        expect(l0.agentId, 'v1');
        expect(l0.alignment, LyricAlignment.start);
        expect(l0.translation, '如果这一切都是梦境该有多好');
        expect(l0.pronunciation, 'yu me na ra ba');
        expect(lyrics.lines[1].alignment, LyricAlignment.end);
      },
    );

    test(
      'SpotifyProvider emits fast LINE_SYNCED immediately then upgrades cache and lyricsGeneration in background',
      () async {
        SharedPreferences.setMockInitialValues({});
        final storage = await StorageService.init();
        final richGate = Completer<void>();

        final qq = QqTranslationSource(
          QqMusicClient(
            MockClient((req) async {
              if (req.method == 'GET') {
                await richGate.future;
                return _json({
                  'code': 0,
                  'data': {
                    'song': {
                      'itemlist': [
                        {
                          'id': '213086592',
                          'name': 'Lemon',
                          'singer': 'Kenshi Yonezu',
                        },
                      ],
                    },
                  },
                });
              }
              final method = jsonDecode(req.body)['request']['method'];
              if (method == 'get_song_detail_yqq') {
                return _qqRpc({
                  'track_info': {
                    'id': 213086592,
                    'title': 'Lemon',
                    'type': 0,
                    'interval': 255,
                    'singer': [
                      {'name': 'Kenshi Yonezu'},
                    ],
                  },
                });
              }
              return _qqRpc({
                'lyric': _fakeQrcHex,
                'trans': _fakeTransHex,
                'roma': _fakeRomaHex,
              });
            }),
          ),
          qrcDecoder: (_, _, _) => _sampleQrcDto(),
        );

        final amllCache = LyricsDiskCache(Directory('${dir.path}/amll'));
        final amll = AmllTtmlLyricsSource(
          MockClient((_) async => http.Response('Not Found', 404)),
          cache: amllCache,
        );

        final provider = SpotifyProvider(
          SpotifyApiService(storage.auth, MockClient((_) async => _json({}))),
          storage.library,
          lyrics: LyricsResolver(
            (_) async => _spotifyLineSynced,
            amllTtml: amll,
            qqTranslation: qq,
            preferRichLyrics: () => true,
            translationEnabled: () => false,
          ),
        );
        addTearDown(provider.dispose);

        final cachedEvents = <String>[];
        final sub = provider.lyricsCached.listen(cachedEvents.add);
        addTearDown(sub.cancel);

        final genBefore = provider.lyricsGenerationFor(_query.trackId);
        // Resolves immediately with Spotify LINE_SYNCED while QQ QRC is still blocked on richGate!
        final initial = await provider.fetchLyrics(_query);
        expect(initial.provider, LyricsProvider.spotify);
        expect(initial.isSyllableSynced, isFalse);
        expect(provider.cachedLyrics(_query.trackId), same(initial));

        final upgraded = Completer<void>();
        void onNotify() {
          if (provider.lyricsGenerationFor(_query.trackId) > genBefore &&
              !upgraded.isCompleted) {
            upgraded.complete();
          }
        }

        provider.addListener(onNotify);
        richGate.complete();
        await upgraded.future;
        provider.removeListener(onNotify);

        final after = provider.cachedLyrics(_query.trackId)!;
        expect(after.provider, LyricsProvider.qqMusic);
        expect(after.isSyllableSynced, isTrue);
        expect(provider.lyricsGenerationFor(_query.trackId), genBefore + 1);
        expect(cachedEvents, [_query.trackId, _query.trackId]);

        // clearLyricsCache clears AMLL cache as well.
        await amllCache.write('amll|v1|test', '<tt/>');
        await provider.clearLyricsCache();
        expect(await amllCache.count(), 0);
        expect(provider.cachedLyrics(_query.trackId), isNull);
      },
    );
  });

  test(
    'SpotifyTrack.fromJson -> LyricsQuery preserves track metadata cleanly',
    () {
      const track = SpotifyTrack(
        id: 't1',
        name: 'Lemon',
        uri: 'spotify:track:t1',
        durationMs: 255000,
      );
      final q = LyricsQuery.fromTrack(track);
      expect(q.trackId, 't1');
      expect(q.durationMs, 255000);
    },
  );

  group(
    'Audit fixes: Taskbar/Car progressive sync, uncacheable upgrade, free romaji & QRC aux isolation',
    () {
      test(
        'TaskbarLyricsControls & LyricMetadataControls receive progressive bilingual & QRC upgrades without redundant pushes',
        () async {
          SharedPreferences.setMockInitialValues({});
          final storage = await StorageService.init();
          final richGate = Completer<void>();

          final qq = QqTranslationSource(
            QqMusicClient(
              MockClient((req) async {
                if (req.method == 'GET') {
                  await richGate.future;
                  return _json({
                    'code': 0,
                    'data': {
                      'song': {
                        'itemlist': [
                          {
                            'id': '213086592',
                            'name': 'Lemon',
                            'singer': 'Kenshi Yonezu',
                          },
                        ],
                      },
                    },
                  });
                }
                final method = jsonDecode(req.body)['request']['method'];
                if (method == 'get_song_detail_yqq') {
                  return _qqRpc({
                    'track_info': {
                      'id': 213086592,
                      'title': 'Lemon',
                      'type': 0,
                      'interval': 255,
                      'singer': [
                        {'name': 'Kenshi Yonezu'},
                      ],
                    },
                  });
                }
                return _qqRpc({
                  'lyric': _fakeQrcHex,
                  'trans': _fakeTransHex,
                  'roma': _fakeRomaHex,
                });
              }),
            ),
            qrcDecoder: (_, _, _) => _sampleQrcDto(),
          );

          final provider = SpotifyProvider(
            SpotifyApiService(storage.auth, MockClient((_) async => _json({}))),
            storage.library,
            lyrics: LyricsResolver(
              (_) async => _spotifyLineSynced,
              amllTtml: AmllTtmlLyricsSource(
                MockClient((_) async => http.Response('Not Found', 404)),
              ),
              qqTranslation: qq,
              preferRichLyrics: () => true,
              translationEnabled: () => true,
            ),
          );
          addTearDown(provider.dispose);

          final taskbarPlatform = _FakeTaskbarPlatform();
          final taskbar = TaskbarLyricsControls(
            taskbarPlatform,
            client: MockClient((_) async => http.Response('', 404)),
          )..lyricsLoader = provider.fetchLyrics;
          addTearDown(taskbar.dispose);

          final carInner = _FakeCarInner();
          final carBridge = _FakeCarBridge();
          final car = LyricMetadataControls(
            carInner,
            carBridge,
            now: () => DateTime(2026),
          )..lyricsLoader = provider.fetchLyrics;
          addTearDown(() {
            car.dispose();
            carBridge.devicesController.close();
          });

          final taskbarSub = provider.lyricsCached.listen(taskbar.lyricsCached);
          final carSub = provider.lyricsCached.listen(car.lyricsCached);
          addTearDown(() async {
            await taskbarSub.cancel();
            await carSub.cancel();
          });

          const track = MediaTrackInfo(
            id: 'lemon-track',
            title: 'Lemon',
            artist: 'Kenshi Yonezu',
            album: 'Lemon',
            artUrl: '',
            duration: Duration(milliseconds: 255000),
          );

          await pumpEventQueue();
          taskbar.configure(
            enabled: true,
            style: const TaskbarLyricsStyle(),
            bilingual: true,
            locale: 'zh-Hans',
            // Word-synced timelines are only delivered with the word sweep on (matching
            // the in-app "Word-by-word karaoke" toggle)
            karaoke: true,
          );
          car.configure(
            mode: BluetoothLyricsMode.car,
            withTranslation: true,
            extraDevices: const [],
            flymeStatusBar: false,
          );
          carBridge.devicesController.add(const [
            BluetoothAudioDevice(address: 'AA', name: 'Car', isCar: true),
          ]);

          await taskbar.setTrack(track);
          await car.setTrack(track);
          await car.setPlayback(
            const MediaPlaybackInfo(
              playing: true,
              buffering: false,
              position: Duration(seconds: 2),
              canNext: true,
              canPrevious: true,
            ),
          );
          await pumpEventQueue();

          // Phase 1: preliminary Spotify LINE_SYNCED (untranslated) delivered immediately.
          expect(taskbarPlatform.lyrics?.first.words, '夢ならばどれほどよかったでしょう');
          expect(taskbarPlatform.lyrics?.first.translation, isEmpty);
          expect(carInner.tracks.last?.title, '夢ならばどれほどよかったでしょう');

          // Phase 2: background rich QRC + Chinese translation resolves and pushes to BOTH controls.
          final pushesBefore = taskbarPlatform.lyricsPushes;
          final carTracksBefore = carInner.tracks.length;
          richGate.complete();
          await pumpEventQueue();

          expect(taskbarPlatform.lyrics?.first.translation, '如果这一切都是梦境该有多好');
          expect(taskbarPlatform.lyrics?.first.hasWordTimings, isTrue);
          expect(taskbarPlatform.lyricsPushes, pushesBefore + 1);
          expect(
            carInner.tracks.last?.title,
            '夢ならばどれほどよかったでしょう / 如果这一切都是梦境该有多好',
          );
          expect(carInner.tracks.length, greaterThan(carTracksBefore));

          // Phase 3: duplicate lyricsCached notification for identical lines does not re-push.
          final pushesAfter = taskbarPlatform.lyricsPushes;
          final carTracksAfter = carInner.tracks.length;
          taskbar.lyricsCached(track.id);
          car.lyricsCached(track.id);
          await pumpEventQueue();
          expect(taskbarPlatform.lyricsPushes, pushesAfter);
          expect(carInner.tracks.length, carTracksAfter);
        },
      );

      test(
        'post-preliminary translation still delivers when cacheable is false and retries after TTL expires',
        () async {
          SharedPreferences.setMockInitialValues({});
          final storage = await StorageService.init();
          var now = DateTime.utc(2026, 11, 28, 12);
          var amllCalls = 0;
          var amllFail = true;
          final neteaseGate = Completer<void>();

          final amll = AmllTtmlLyricsSource(
            MockClient((_) async {
              amllCalls++;
              if (amllFail) return http.Response('', 503);
              return http.Response('<tt/>', 200);
            }),
            parser: (_) => _richAmllLyrics,
          );
          final netease = NeteaseTranslationSource(
            NeteaseClient(
              MockClient((req) async {
                if (!neteaseGate.isCompleted) await neteaseGate.future;
                if (req.url.path.contains('search')) {
                  return _json({
                    'code': 200,
                    'result': {
                      'songs': [
                        {
                          'id': 536622304,
                          'name': 'Lemon',
                          'artists': [
                            {'name': 'Kenshi Yonezu'},
                          ],
                          'duration': 255000,
                        },
                      ],
                    },
                  });
                }
                return _json({
                  'code': 200,
                  'lrc': {
                    'lyric':
                        '[00:01.50]夢ならばどれほどよかったでしょう\n'
                        '[00:07.00]未だにあなたのことを夢にみる\n'
                        '[00:13.00]忘れた物を取りに帰るように\n'
                        '[00:19.00]古びた思い出の埃を払う',
                  },
                  'tlyric': {
                    'lyric':
                        '[00:01.50]如果这一切都是梦境该有多好\n'
                        '[00:07.00]至今仍会在梦中与你相见\n'
                        '[00:13.00]仿佛回去取回遗忘之物般\n'
                        '[00:19.00]拂去陈旧回忆上的尘埃',
                  },
                });
              }),
              sleep: (_) async {},
            ),
            sleep: (_) async {},
          );

          final provider = SpotifyProvider(
            SpotifyApiService(storage.auth, MockClient((_) async => _json({}))),
            storage.library,
            now: () => now,
            lyrics: LyricsResolver(
              (_) async => _spotifyLineSynced,
              amllTtml: amll,
              translation: netease,
              preferRichLyrics: () => true,
              translationEnabled: () => true,
              sourceOrder: () => const [
                LyricsSource.amllTtml,
                LyricsSource.spotify,
                LyricsSource.qqMusic,
                LyricsSource.netease,
                LyricsSource.lrclib,
              ],
            ),
          );
          addTearDown(provider.dispose);

          final genBefore = provider.lyricsGenerationFor(_query.trackId);
          // AMLL 503s -> Spotify emits untranslated preliminary while NetEase is pending.
          final first = await provider.fetchLyrics(_query);
          expect(first.provider, LyricsProvider.spotify);
          expect(first.lines.first.translation, isEmpty);
          // After the default mirror returns 503, fall back to GitHub once more
          expect(amllCalls, 2);

          final upgraded = Completer<void>();
          void onNotify() {
            if (provider.lyricsGenerationFor(_query.trackId) > genBefore &&
                !upgraded.isCompleted) {
              upgraded.complete();
            }
          }

          provider.addListener(onNotify);
          neteaseGate.complete();
          await upgraded.future;
          provider.removeListener(onNotify);

          // Active listeners immediately read the translated lyrics without triggering a refetch loop!
          final delivered = provider.cachedLyrics(_query.trackId);
          expect(delivered, isNotNull);
          expect(delivered!.lines.first.translation, '如果这一切都是梦境该有多好');
          expect(
            provider.cachedLyricsCount,
            0,
            reason: 'uncacheable result must not pin persistent cache',
          );
          expect(await provider.fetchLyrics(_query), same(delivered));
          // The song ID matched on NetEase is also looked up in AMLL once (mirror and
          // GitHub both 503)
          expect(amllCalls, 4);

          // Within the memory retention period, view rebuilds reuse it directly (no
          // refetch)
          now = now.add(const Duration(minutes: 9));
          expect(provider.cachedLyrics(_query.trackId), same(delivered));
          expect(amllCalls, 4);

          // Once ephemeral TTL expires, re-opening retries AMLL and upgrades to SYLLABLE_SYNCED.
          now = now.add(const Duration(minutes: 2));
          expect(provider.cachedLyrics(_query.trackId), isNull);
          amllFail = false;
          final retried = await provider.fetchLyrics(_query);
          expect(amllCalls, 5);
          expect(retried.provider, LyricsProvider.amllTtml);
          expect(retried.isSyllableSynced, isTrue);
        },
      );

      test(
        'free in-memory cachedPronunciation attaches romalrc even when tlyric is empty and autoPronunciation is off',
        () async {
          var httpCalls = 0;
          final netease = NeteaseTranslationSource(
            NeteaseClient(
              MockClient((req) async {
                httpCalls++;
                if (req.url.path.contains('search')) {
                  return _json({
                    'code': 200,
                    'result': {
                      'songs': [
                        {
                          'id': 536622304,
                          'name': 'Lemon',
                          'artists': [
                            {'name': 'Kenshi Yonezu'},
                          ],
                          'duration': 255000,
                        },
                      ],
                    },
                  });
                }
                return _json({
                  'code': 200,
                  'lrc': {
                    'lyric':
                        '[00:01.50]夢ならばどれほどよかったでしょう\n'
                        '[00:07.00]未だにあなたのことを夢にみる\n'
                        '[00:13.00]忘れた物を取りに帰るように\n'
                        '[00:19.00]古びた思い出の埃を払う',
                  },
                  'tlyric': {'lyric': ''},
                  'romalrc': {
                    'lyric':
                        '[00:01.50]yu me na ra ba\n'
                        '[00:07.00]i ma da ni\n'
                        '[00:13.00]wa su re ta\n'
                        '[00:19.00]fu ru bi ta',
                  },
                });
              }),
              sleep: (_) async {},
            ),
            sleep: (_) async {},
          );

          final resolver = LyricsResolver(
            (_) async => _spotifyLineSynced,
            translation: netease,
            translationEnabled: () => true,
            pronunciationEnabled: () => false,
          );

          final resolved = await resolver.resolve(_query);
          // Only 2 HTTP calls (search + lyric/v1 for translation check), ZERO extra requests for romaji.
          expect(httpCalls, 2);
          expect(resolved.lyrics.lines.first.translation, isEmpty);
          expect(resolved.lyrics.lines.first.pronunciation, 'yu me na ra ba');
          expect(resolved.lyrics.lines.last.pronunciation, 'fu ru bi ta');
        },
      );

      test(
        'QqTranslationSource isolates corrupt trans/roma payloads and salvages main QRC word timings',
        () async {
          final attempts = <(String?, String?)>[];
          final cryptCalls = <int>[];
          final source = QqTranslationSource(
            QqMusicClient(
              MockClient((req) async {
                if (req.method == 'GET') {
                  return _json({
                    'code': 0,
                    'data': {
                      'song': {
                        'itemlist': [
                          {
                            'id': '213086592',
                            'name': 'Lemon',
                            'singer': 'Kenshi Yonezu',
                          },
                        ],
                      },
                    },
                  });
                }
                final method = jsonDecode(req.body)['request']['method'];
                if (method == 'get_song_detail_yqq') {
                  return _qqRpc({
                    'track_info': {
                      'id': 213086592,
                      'title': 'Lemon',
                      'type': 0,
                      'interval': 255,
                      'singer': [
                        {'name': 'Kenshi Yonezu'},
                      ],
                    },
                  });
                }
                cryptCalls.add(
                  jsonDecode(req.body)['request']['param']['crypt'] as int,
                );
                return _qqRpc({
                  'lyric': _fakeQrcHex,
                  'trans': _fakeTransHex,
                  'roma': _fakeRomaHex,
                });
              }),
            ),
            qrcDecoder: (lyricHex, trans, roma) {
              attempts.add((trans, roma));
              // Simulate corrupt trans and roma throwing, while main QRC alone succeeds.
              if (trans != null || roma != null) {
                throw StateError('corrupt aux payload');
              }
              return _sampleQrcDto();
            },
          );

          final found = await source.findLyrics(_query);
          expect(found.lyrics?.isSyllableSynced, isTrue);
          expect(
            cryptCalls,
            [1],
            reason: 'should salvage main QRC without falling back to crypt:0',
          );
          expect(attempts, contains((null, null)));
        },
      );
    },
  );
}

class _FakeTaskbarPlatform implements TaskbarLyricsPlatform {
  final controller = StreamController<TaskbarLyricsEvent>.broadcast();
  List<LyricLine>? lyrics;
  int lyricsPushes = 0;

  @override
  Stream<TaskbarLyricsEvent> get events => controller.stream;

  @override
  Future<void> setEnabled(bool enabled) async {}

  @override
  Future<void> setStyle(TaskbarLyricsStyle style) async {}

  @override
  Future<void> setTrack(({String title, String artist})? track) async {}

  @override
  Future<void> setArt(Uint8List? bytes) async {}

  @override
  Future<void> setLyrics(List<LyricLine>? lines) async {
    lyrics = lines;
    if (lines != null) lyricsPushes++;
  }

  @override
  Future<void> setPlayback({
    required bool playing,
    required Duration position,
    bool muteButton = false,
    bool muted = false,
  }) async {}
}

class _FakeCarInner implements SystemMediaControls {
  final tracks = <MediaTrackInfo?>[];

  @override
  Stream<MediaControlEvent> get events => const Stream.empty();

  @override
  bool get needsPeriodicTimeline => false;

  @override
  Future<void> setTrack(MediaTrackInfo? track) async => tracks.add(track);

  @override
  Future<void> setPlayback(MediaPlaybackInfo info) async {}

  @override
  void dispose() {}
}

class _FakeCarBridge implements LyricBridgePlatform {
  @override
  bool hasBluetooth = true;
  @override
  bool keepsLiveLyrics = false;
  @override
  Future<LiveLyricsStatus> liveLyricsStatus() async =>
      LiveLyricsStatus.unsupported;
  @override
  Future<void> allowLiveLyrics() async {}
  @override
  Future<void> setLiveLyrics(
    LiveLyrics? lyrics, {
    required String channelName,
  }) async {}
  final devicesController = StreamController<List<BluetoothAudioDevice>>();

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
  Stream<List<BluetoothAudioDevice>> get devices => devicesController.stream;
}
