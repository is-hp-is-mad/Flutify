import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';

import 'package:http/http.dart' as http;

import '../../core/rust_core.dart';
import '../../src/rust/api/backend.dart' as rust;
import '../auth/auth_constants.dart';
import '../network/retry_after_cooldown.dart';
import '../rust_backend_bridge.dart';

/// One track from NetEase Cloud Music search results (only the fields needed
/// for lyrics matching).
class NeteaseSong {
  final int id;
  final String name;

  /// Multiple artists joined with ", " (same as [LyricsQuery.artist]).
  final String artists;
  final String album;
  final int durationMs;

  const NeteaseSong({
    required this.id,
    required this.name,
    this.artists = '',
    this.album = '',
    this.durationMs = 0,
  });

  static NeteaseSong? fromJson(Object? json) {
    if (json is! Map) return null;
    final id = json['id'];
    final name = json['name'];
    if (id is! int || name is! String || name.isEmpty) return null;
    final artists = json['artists'] is List
        ? json['artists'] as List
        : const [];
    final album = json['album'];
    final duration = json['duration'];
    return NeteaseSong(
      id: id,
      name: name,
      artists: [
        for (final a in artists)
          if (a is Map && a['name'] is String) a['name'] as String,
      ].join(', '),
      album: album is Map && album['name'] is String
          ? album['name'] as String
          : '',
      durationMs: duration is int ? duration : 0,
    );
  }
}

/// A track's original, word-synced YRC, translated and romanized lyrics
/// (empty string when a field is missing).
class NeteaseLyricBundle {
  final String lrc;
  final String tlyric;
  final String romalrc;
  final String yrc;
  final String ytlrc;
  final String yromalrc;

  /// ID of the NetEase track these lyrics belong to (empty string if unknown).
  final String songId;

  const NeteaseLyricBundle({
    this.lrc = '',
    this.tlyric = '',
    this.romalrc = '',
    this.yrc = '',
    this.ytlrc = '',
    this.yromalrc = '',
    this.songId = '',
  });

  NeteaseLyricBundle withSongId(String songId) => NeteaseLyricBundle(
    lrc: lrc,
    tlyric: tlyric,
    romalrc: romalrc,
    yrc: yrc,
    ytlrc: ytlrc,
    yromalrc: yromalrc,
    songId: songId,
  );

  /// Serializes to a single-line JSON string for the cache.
  String encode() => jsonEncode({
    'lrc': lrc,
    'tlyric': tlyric,
    if (romalrc.isNotEmpty) 'romalrc': romalrc,
    if (yrc.isNotEmpty) 'yrc': yrc,
    if (ytlrc.isNotEmpty) 'ytlrc': ytlrc,
    if (yromalrc.isNotEmpty) 'yromalrc': yromalrc,
    if (songId.isNotEmpty) 'id': songId,
  });

  static NeteaseLyricBundle? decode(String raw) {
    try {
      final json = jsonDecode(raw);
      if (json is! Map) return null;
      String field(String key) =>
          json[key] is String ? json[key] as String : '';
      return NeteaseLyricBundle(
        lrc: field('lrc'),
        tlyric: field('tlyric'),
        romalrc: field('romalrc'),
        yrc: field('yrc'),
        ytlrc: field('ytlrc'),
        yromalrc: field('yromalrc'),
        songId: field('id'),
      );
    } catch (_) {
      return null;
    }
  }
}

/// Result of one NetEase request. [networkError] means offline / timeout /
/// rate-limit block / server error; in that case callers must not cache "no
/// translation" as a final answer.
class NeteaseResponse<T> {
  final T? value;
  final bool networkError;

  const NeteaseResponse(this.value, {this.networkError = false});
}

/// NetEase Cloud Music public web API (https://music.163.com), no login
/// needed.
///
/// - `POST /api/search/get`: search tracks by keyword (`type=1` for songs);
/// - `GET /api/song/lyric`: `lrc` original LRC, `tlyric` community-translated
///   LRC (timed; many foreign-language songs have Chinese translations).
///
/// "Not found" and "request failed" are kept apart: 404 / empty results count
/// as not found; offline / timeout / ordinary 5xx are retried at most twice
/// and then reported as [NeteaseResponse.networkError].
/// 429 / 503 with Retry-After honor the server's cooldown and are not retried
/// immediately.
///
/// Rate-limit blocks (business code other than 200, e.g. `-460` / `-462`; or
/// HTTP 403) also count as network errors but are not retried: NetEase judges
/// by egress IP, so an immediate retry gets rejected too. For the following
/// [cooldown] no requests are sent and a network error is returned directly.
/// Requests do not spoof the source IP: NetworkProxy always connects to
/// music.163.com directly instead of through the overseas proxy the user set
/// up for Spotify.
class NeteaseClient {
  static const String _base = 'https://music.163.com';
  static const Duration timeout = Duration(seconds: 10);

  /// How long to pause requests after a rate-limit block (kept in memory only;
  /// cleared on restart).
  static const Duration cooldown = Duration(minutes: 10);

  static Map<String, String> get _headers => {
    'User-Agent': SpotifyAuthConstants.webUserAgent,
    'Referer': 'https://music.163.com',
  };

  final http.Client _client;
  final Future<void> Function(Duration) _sleep;
  final DateTime Function() _now;
  final RetryAfterCooldown _rateLimit;
  final bool useRustBackend;

  /// When the rate-limit cooldown ends; null if never blocked.
  DateTime? _cooldownUntil;

  NeteaseClient(
    this._client, {
    Future<void> Function(Duration)? sleep,
    DateTime Function()? now,
    this.useRustBackend = false,
  }) : _sleep = sleep ?? Future.delayed,
       _now = now ?? DateTime.now,
       _rateLimit = RetryAfterCooldown(now: now);

  Future<http.Response> _sendRequest({
    required String method,
    required Uri url,
    required Map<String, String> headers,
    List<int>? bodyBytes,
  }) async {
    if (useRustBackend && RustCore.ready) {
      final proxy = await RustBackendBridge.proxyForUrl(url.toString());
      if (proxy != null) {
        final raw = await rust.rustLyricsHttpRequest(
          method: method,
          url: url.toString(),
          headers: [for (final e in headers.entries) (e.key, e.value)],
          body: bodyBytes == null ? null : Uint8List.fromList(bodyBytes),
          proxy: proxy,
        );
        return http.Response.bytes(raw.body, raw.status);
      }
    }
    if (method == 'POST') {
      return _client
          .post(url, headers: headers, body: bodyBytes)
          .timeout(timeout);
    }
    return _client.get(url, headers: headers).timeout(timeout);
  }

  /// Searches tracks; returns an empty list when nothing matches.
  Future<NeteaseResponse<List<NeteaseSong>>> search(
    String keyword, {
    int limit = 6,
  }) async {
    return _retry(() async {
      final form = Uri(
        queryParameters: {'s': keyword, 'type': '1', 'limit': '$limit'},
      ).query;
      final res = await _sendRequest(
        method: 'POST',
        url: Uri.parse('$_base/api/search/get'),
        headers: {
          ..._headers,
          'Content-Type': 'application/x-www-form-urlencoded',
        },
        bodyBytes: utf8.encode(form),
      );
      if (res.statusCode != 200) return _http(res);
      try {
        final json = jsonDecode(utf8.decode(res.bodyBytes));
        if (_rejected(json)) return _blocked();
        final songs = json is Map && json['result'] is Map
            ? (json['result'] as Map)['songs']
            : null;
        if (songs is! List) return NeteaseResponse(const <NeteaseSong>[]);
        return NeteaseResponse([
          for (final s in songs) ?NeteaseSong.fromJson(s),
        ]);
      } on FormatException {
        return NeteaseResponse(const <NeteaseSong>[]);
      }
    });
  }

  /// Fetches a track's word-synced YRC / original / translated / romanized
  /// lyrics; returns an empty bundle when none are found.
  Future<NeteaseResponse<NeteaseLyricBundle>> lyric(int songId) async {
    return _retry(() async {
      final res = await _sendRequest(
        method: 'GET',
        url: Uri.parse(
          '$_base/api/song/lyric/v1?id=$songId&cp=false&lv=0&kv=0&tv=0&rv=0&yv=0&ytv=0&yrv=0',
        ),
        headers: _headers,
      );
      if (res.statusCode != 200) return _http(res);
      try {
        final json = jsonDecode(utf8.decode(res.bodyBytes));
        if (json is! Map) return const NeteaseResponse(NeteaseLyricBundle());
        if (_rejected(json)) return _blocked();
        String text(String key) {
          final obj = json[key];
          return obj is Map && obj['lyric'] is String
              ? obj['lyric'] as String
              : '';
        }

        return NeteaseResponse(
          NeteaseLyricBundle(
            lrc: text('lrc'),
            tlyric: text('tlyric'),
            romalrc: text('romalrc'),
            yrc: text('yrc'),
            ytlrc: text('ytlrc'),
            yromalrc: text('yromalrc'),
          ),
        );
      } on FormatException {
        return const NeteaseResponse(NeteaseLyricBundle());
      }
    });
  }

  /// Business code other than 200: NetEase rate-limit blocks (`-460` / `-462`
  /// etc.) and server-busy responses still use HTTP 200 and only report the
  /// error in the JSON `code`. Treat them as blocks ([_blocked]), never as "no
  /// lyrics / no results".
  static bool _rejected(Object? json) =>
      json is Map && json['code'] is num && json['code'] != 200;

  NeteaseResponse<T> _http<T>(http.Response response) {
    if (_rateLimit.observe(response)) {
      return const NeteaseResponse(null, networkError: true);
    }
    final code = response.statusCode;
    if (code == 403) return _blocked();
    if (code >= 500 || code == 0) {
      return const NeteaseResponse(null, networkError: true);
    }
    // 404 = no such entry; other 4xx are not retryable failures and are
    // treated as "not found"
    return NeteaseResponse(null);
  }

  /// Blocked by rate limiting: start the cooldown and report a network error
  /// (callers won't cache "no translation" as final and will retry after the
  /// cooldown).
  NeteaseResponse<T> _blocked<T>() {
    _cooldownUntil = _now().add(cooldown);
    return const NeteaseResponse(null, networkError: true);
  }

  bool get _coolingDown {
    final until = _cooldownUntil;
    return _rateLimit.active || (until != null && _now().isBefore(until));
  }

  Future<NeteaseResponse<T>> _retry<T>(
    Future<NeteaseResponse<T>> Function() request,
  ) async {
    for (var attempt = 0; ; attempt++) {
      // Send nothing while cooling down (including when another request got
      // blocked while this one was waiting to retry)
      if (_coolingDown) return const NeteaseResponse(null, networkError: true);
      NeteaseResponse<T> res;
      try {
        res = await request();
      } catch (_) {
        res = const NeteaseResponse(null, networkError: true);
      }
      // Don't retry right after being blocked (cooldown already started): an
      // immediate retry would be rejected too
      if (!res.networkError || attempt >= 2 || _coolingDown) return res;
      await _sleep(Duration(milliseconds: 600 * (attempt + 1)));
    }
  }
}
