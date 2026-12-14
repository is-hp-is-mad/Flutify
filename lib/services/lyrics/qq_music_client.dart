import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';

import 'package:http/http.dart' as http;

import '../../core/rust_core.dart';
import '../../src/rust/api/backend.dart' as rust;
import '../auth/auth_constants.dart';
import '../network/retry_after_cooldown.dart';
import '../rust_backend_bridge.dart';

class QqMusicSong {
  final int id;

  /// QQ Music songmid (AMLL TTML DB indexes QQ tracks by it); empty string when
  /// the API doesn't provide one.
  final String mid;
  final String title;
  final String artists;
  final int durationMs;
  final int songType;

  const QqMusicSong({
    required this.id,
    this.mid = '',
    required this.title,
    required this.artists,
    this.durationMs = 0,
    this.songType = 0,
  });

  static QqMusicSong? fromJson(Object? value, {bool detail = false}) {
    if (value is! Map) return null;
    final rawId = value['id'] ?? value['songid'];
    final id = rawId is int ? rawId : int.tryParse('$rawId');
    final title = value['title'] ?? value['name'];
    final singer = value['singer'];
    final artists = singer is String
        ? singer
        : singer is List
        ? [
            for (final s in singer)
              if (s is Map && s['name'] is String) s['name'],
          ].join(', ')
        : '';
    final interval = value['interval'];
    final type = value['type'];
    if (id == null ||
        id <= 0 ||
        title is! String ||
        title.trim().isEmpty ||
        artists.trim().isEmpty) {
      return null;
    }
    if (detail &&
        (interval is! int || interval <= 0 || type is! int || type < 0)) {
      return null;
    }
    final mid = value['mid'] ?? value['songmid'];
    return QqMusicSong(
      id: id,
      mid: mid is String ? mid.trim() : '',
      title: title,
      artists: artists,
      durationMs: interval is int ? interval * 1000 : 0,
      songType: type is int ? type : 0,
    );
  }
}

class QqMusicLyrics {
  final String lrc;
  final String tlyric;
  final String roma;
  final String qrcHex;
  final String transHex;
  final String romaHex;

  /// songmid of the QQ track these lyrics belong to (empty string if unknown).
  final String mid;

  const QqMusicLyrics({
    this.lrc = '',
    this.tlyric = '',
    this.roma = '',
    this.qrcHex = '',
    this.transHex = '',
    this.romaHex = '',
    this.mid = '',
  });

  bool get hasQrc => qrcHex.isNotEmpty;

  QqMusicLyrics withMid(String mid) => QqMusicLyrics(
    lrc: lrc,
    tlyric: tlyric,
    roma: roma,
    qrcHex: qrcHex,
    transHex: transHex,
    romaHex: romaHex,
    mid: mid,
  );

  String encode() => jsonEncode({
    'lrc': lrc,
    'tlyric': tlyric,
    if (roma.isNotEmpty) 'roma': roma,
    if (qrcHex.isNotEmpty) 'qrcHex': qrcHex,
    if (transHex.isNotEmpty) 'transHex': transHex,
    if (romaHex.isNotEmpty) 'romaHex': romaHex,
    if (mid.isNotEmpty) 'mid': mid,
  });

  static QqMusicLyrics? decode(String raw) {
    try {
      final json = jsonDecode(raw);
      if (json is! Map || json['lrc'] is! String || json['tlyric'] is! String) {
        return null;
      }
      String opt(String key) => json[key] is String ? json[key] as String : '';
      return QqMusicLyrics(
        lrc: json['lrc'] as String,
        tlyric: json['tlyric'] as String,
        roma: opt('roma'),
        qrcHex: opt('qrcHex'),
        transHex: opt('transHex'),
        romaHex: opt('romaHex'),
        mid: opt('mid'),
      );
    } catch (_) {
      return null;
    }
  }
}

/// A confirmed miss differs from an unavailable/malformed response: only the
/// former may be cached. Requests never use Spotify or QQ account credentials.
class QqMusicResult<T> {
  final T? value;
  final bool networkError;

  const QqMusicResult(this.value, {this.networkError = false});
}

class QqMusicClient {
  static const timeout = Duration(seconds: 3);
  static const maxResponseBytes = 512 * 1024;
  final http.Client _client;
  final Duration requestTimeout;
  final DateTime Function() _now;
  final RetryAfterCooldown _rateLimit;
  final bool useRustBackend;
  DateTime? _blockedUntil;

  QqMusicClient(
    this._client, {
    this.requestTimeout = timeout,
    DateTime Function()? now,
    this.useRustBackend = false,
  }) : _now = now ?? DateTime.now,
       _rateLimit = RetryAfterCooldown(now: now);

  Future<QqMusicResult<List<QqMusicSong>>> search(String keyword) async {
    final data = await _request(
      'GET',
      Uri.https('c.y.qq.com', '/splcloud/fcgi-bin/smartbox_new.fcg', {
        'key': keyword,
        'format': 'json',
      }),
    );
    final result = data?['data'];
    final category = result is Map ? result['song'] : null;
    final songs = category is Map ? category['itemlist'] : null;
    if (songs is! List) return const QqMusicResult(null, networkError: true);
    final parsed = [
      for (final song in songs.take(10)) ?QqMusicSong.fromJson(song),
    ];
    if (songs.isNotEmpty && parsed.isEmpty) {
      return const QqMusicResult(null, networkError: true);
    }
    return QqMusicResult(parsed);
  }

  Future<QqMusicResult<QqMusicSong>> detail(int songId) async {
    final data = await _rpc('music.pf_song_detail_svr', 'get_song_detail_yqq', {
      'song_id': songId,
    });
    final song = QqMusicSong.fromJson(data?['track_info'], detail: true);
    if (song == null || song.id != songId) {
      return const QqMusicResult(null, networkError: true);
    }
    return QqMusicResult(song);
  }

  static final RegExp _hexOnly = RegExp(r'^[0-9A-Fa-f]+$');

  static bool _looksLikeQrcHex(String raw) {
    final t = raw.trim();
    return t.length >= 16 && t.length % 16 == 0 && _hexOnly.hasMatch(t);
  }

  /// Fetches encrypted QRC word-synced lyrics + translation + romanization; if
  /// the track has no QRC (empty string), falls back cleanly to [lyric]
  /// (`crypt: 0` plain Base64 LRC).
  Future<QqMusicResult<QqMusicLyrics>> lyricRich(
    int songId, {
    int songType = 0,
  }) async {
    final data =
        await _rpc('music.musichallSong.PlayLyricInfo', 'GetPlayLyricInfo', {
          'songId': songId,
          'type': songType,
          'crypt': 1,
          'qrc': 1,
          'qrc_t': 0,
          'lrc_t': 0,
          'trans': 1,
          'trans_t': 0,
          'roma': 1,
          'roma_t': 0,
        });
    if (data == null) return const QqMusicResult(null, networkError: true);
    final rawLyric = data['lyric'];
    final rawTrans = data['trans'];
    final rawRoma = data['roma'];
    if (rawLyric is! String ||
        (rawTrans != null && rawTrans is! String) ||
        (rawRoma != null && rawRoma is! String)) {
      return const QqMusicResult(null, networkError: true);
    }
    final lyricStr = rawLyric.trim();
    final transStr = (rawTrans as String? ?? '').trim();
    final romaStr = (rawRoma as String? ?? '').trim();

    // No encrypted QRC: fall back cleanly to plain Base64 LRC (crypt: 0)
    if (lyricStr.isEmpty) {
      return lyric(songId, songType: songType);
    }

    if (_looksLikeQrcHex(lyricStr)) {
      return QqMusicResult(
        QqMusicLyrics(qrcHex: lyricStr, transHex: transStr, romaHex: romaStr),
      );
    }

    // Handle songs or servers that return Base64 LRC directly, so no second
    // RPC is needed
    try {
      String decodeBase64(String value) =>
          value.isEmpty ? '' : utf8.decode(base64Decode(value));
      return QqMusicResult(
        QqMusicLyrics(
          lrc: decodeBase64(lyricStr),
          tlyric: decodeBase64(transStr),
          roma: decodeBase64(romaStr),
        ),
      );
    } catch (_) {
      return const QqMusicResult(null, networkError: true);
    }
  }

  Future<QqMusicResult<QqMusicLyrics>> lyric(
    int songId, {
    int songType = 0,
  }) async {
    final data = await _rpc(
      'music.musichallSong.PlayLyricInfo',
      'GetPlayLyricInfo',
      {
        // crypt=0 returns Base64 LRC, avoiding the encrypted QRC format entirely.
        'songId': songId, 'type': songType, 'crypt': 0,
        'qrc': 0, 'qrc_t': 0, 'lrc_t': 0, 'trans': 1, 'trans_t': 0,
        'roma': 0, 'roma_t': 0,
      },
    );
    try {
      String decode(Object? value) {
        if (value is! String) {
          throw const FormatException('Missing lyric field');
        }
        return utf8.decode(base64Decode(value));
      }

      return QqMusicResult(
        QqMusicLyrics(
          lrc: decode(data?['lyric']),
          tlyric: decode(data?['trans']),
        ),
      );
    } catch (_) {
      return const QqMusicResult(null, networkError: true);
    }
  }

  Future<Map?> _rpc(
    String module,
    String method,
    Map<String, Object> param,
  ) async {
    final json = await _request(
      'POST',
      Uri.https('u.y.qq.com', '/cgi-bin/musicu.fcg'),
      body: {
        'comm': {'ct': 24, 'cv': 0, 'format': 'json', 'uin': 0},
        'request': {'module': module, 'method': method, 'param': param},
      },
    );
    final response = json?['request'];
    if (response is Map && response['code'] is num && response['code'] != 0) {
      _blockedUntil = _now().add(const Duration(minutes: 1));
    }
    if (response is! Map || response['code'] != 0 || response['data'] is! Map) {
      return null;
    }
    return response['data'] as Map;
  }

  /// Bound both response size and total request time; abort timed-out/oversized
  /// requests and reject redirects. No immediate retries before the next source.
  Future<Map?> _request(
    String method,
    Uri url, {
    Map<String, Object>? body,
  }) async {
    if (_rateLimit.active ||
        (_blockedUntil != null && _now().isBefore(_blockedUntil!))) {
      return null;
    }
    final abort = Completer<void>();
    try {
      return await (() async {
        final reqHeaders = <String, String>{
          'User-Agent': SpotifyAuthConstants.webUserAgent,
          'Referer': 'https://y.qq.com/',
          'Accept': 'application/json',
          if (body != null) 'Content-Type': 'application/json',
        };
        if (useRustBackend && RustCore.ready) {
          final proxy = await RustBackendBridge.proxyForUrl(url.toString());
          if (proxy != null) {
            final raw = await rust.rustLyricsHttpRequest(
              method: method,
              url: url.toString(),
              headers: [for (final e in reqHeaders.entries) (e.key, e.value)],
              body: body != null
                  ? Uint8List.fromList(utf8.encode(jsonEncode(body)))
                  : null,
              proxy: proxy,
            );
            final fakeRes = http.Response.bytes(raw.body, raw.status);
            if (_rateLimit.observe(fakeRes)) return null;
            if (raw.status == 403) {
              _blockedUntil = _now().add(const Duration(minutes: 1));
            }
            if (raw.status != 200) return null;
            if (raw.body.length > maxResponseBytes) return null;
            final json = jsonDecode(utf8.decode(raw.body));
            if (json is Map && json['code'] is num && json['code'] != 0) {
              _blockedUntil = _now().add(const Duration(minutes: 1));
            }
            if (json is! Map || json['code'] != 0) return null;
            return json;
          }
        }
        final request =
            http.AbortableRequest(method, url, abortTrigger: abort.future)
              ..followRedirects = false
              ..headers.addAll(reqHeaders);
        if (body != null) {
          request.body = jsonEncode(body);
        }
        final response = await _client.send(request);
        if (_rateLimit.observe(
          // QQ sometimes sends `text/plain; charset=utf-8;` (trailing ;).
          // Response(String) parses that invalid media type; bytes do not.
          http.Response.bytes(
            const [],
            response.statusCode,
            headers: response.headers,
          ),
        )) {
          return null;
        }
        if (response.statusCode == 403) {
          _blockedUntil = _now().add(const Duration(minutes: 1));
        }
        if (response.statusCode != 200) return null;
        final bytes = <int>[];
        await for (final chunk in response.stream) {
          if (bytes.length + chunk.length > maxResponseBytes) return null;
          bytes.addAll(chunk);
        }
        final json = jsonDecode(utf8.decode(bytes));
        if (json is Map && json['code'] is num && json['code'] != 0) {
          _blockedUntil = _now().add(const Duration(minutes: 1));
        }
        if (json is! Map || json['code'] != 0) return null;
        return json;
      })().timeout(requestTimeout);
    } catch (_) {
      return null;
    } finally {
      abort.complete();
    }
  }
}
