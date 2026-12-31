import 'dart:convert';
import 'dart:typed_data';

import 'package:http/http.dart' as http;

import '../core/constants/spotify_endpoints.dart';
import '../core/rust_core.dart';
import '../models/lyrics.dart';
import '../src/rust/api/backend.dart' as rust;
import 'rust_backend_bridge.dart';

/// Failed to fetch lyrics (network / auth / server error). Having no lyrics is
/// not a failure; see [LyricsService.fetch].
class LyricsException implements Exception {
  final String message;
  final int? statusCode;

  const LyricsException(this.message, [this.statusCode]);

  @override
  String toString() =>
      statusCode == null ? message : '$message（HTTP $statusCode）';
}

/// Lyrics service: spclient `GET /color-lyrics/v2/track/{trackId}` (the synced
/// lyrics API used by Spotify's official clients).
///
/// Request headers reuse the session identity ([headers]: Bearer,
/// client-token, and the User-Agent / app-platform / spotify-app-version
/// matching `client_profile.dart`, so a desktop session sends desktop headers).
/// Developer-app OAuth sessions have no official client identity, so they
/// declare the web player with `app-platform: WebPlayer`.
class LyricsService {
  final http.Client _client;
  final Future<Map<String, String>> Function() headers;
  final Future<void> Function()? onUnauthorized;

  final bool Function()? useRustSession;

  LyricsService(
    this._client, {
    required this.headers,
    this.onUnauthorized,
    this.useRustSession,
  });

  /// Fetches lyrics for [trackId] (base62).
  ///
  /// - 200: parse the lyrics (line-synced or unsynced);
  /// - 404: this track has no lyrics; returns empty lyrics (cacheable);
  /// - other status codes / network errors: throws [LyricsException] (callers
  ///   should not cache).
  Future<SpotifyLyrics> fetch(String trackId) async {
    if (trackId.isEmpty) return const SpotifyLyrics(lines: []);

    if (RustCore.ready && (useRustSession?.call() ?? true)) {
      final proxy = await RustBackendBridge.proxyForUrl(
        '${SpotifyEndpoints.defaultSpClientBase}/color-lyrics/v2/track/$trackId',
      );
      if (proxy != null) {
        try {
          final dto = await rust.rustFetchColorLyrics(
            spclientBase: SpotifyEndpoints.defaultSpClientBase,
            trackId: trackId,
            proxy: proxy,
          );
          if (dto == null) return const SpotifyLyrics(lines: []);
          return _lyricsFromDto(dto);
        } catch (e) {
          if (e.toString().contains(':404:')) {
            return const SpotifyLyrics(lines: []);
          }
          throw LyricsException('获取歌词失败：$e');
        }
      }
    }

    final path = SpotifyEndpoints.spclientColorLyrics.replaceAll(
      '{track_id}',
      trackId,
    );
    final uri = Uri.parse(
      '${SpotifyEndpoints.defaultSpClientBase}$path?format=json&vocalRemoval=false&market=from_token&clientLanguage=all',
    );
    Future<http.Response> send() async {
      final reqHeaders = await headers();
      return _client.get(
        // The official player's ALL_LANGUAGES mode: fetch the translations the
        // source already has in one request.
        uri,
        headers: {
          // Without an official client identity (no app-platform header),
          // declare as the web player
          if (!reqHeaders.containsKey('app-platform'))
            'app-platform': 'WebPlayer',
          ...reqHeaders,
          'Accept': 'application/json',
        },
      );
    }

    http.Response res;
    try {
      res = await send();
      if (res.statusCode == 401 && onUnauthorized != null) {
        try {
          await onUnauthorized!();
          res = await send();
        } catch (_) {}
      }
    } catch (e) {
      throw LyricsException('获取歌词失败，请检查网络：$e');
    }

    if (res.statusCode == 404) return const SpotifyLyrics(lines: []);
    if (res.statusCode != 200) throw LyricsException('获取歌词失败', res.statusCode);
    return parse(res.bodyBytes);
  }

  /// Parses a color-lyrics response
  /// (`{lyrics: {syncType, lines[{startTimeMs, words}]}, colors, ...}`);
  /// returns empty lyrics instead of throwing on malformed structure.
  static SpotifyLyrics parse(List<int> body) {
    if (RustCore.ready) {
      try {
        final dto = rust.rustParseColorLyricsJson(
          body: Uint8List.fromList(body),
        );
        if (dto != null) return _lyricsFromDto(dto);
      } catch (_) {}
    }
    try {
      final json = jsonDecode(utf8.decode(body));
      if (json is! Map<String, dynamic>) return const SpotifyLyrics(lines: []);
      final lyrics = SpotifyLyrics.fromJson(json);
      // Blank lines in synced lyrics mark instrumental breaks / pauses (used to
      // advance the current line) and must be kept; but all-blank lyrics are
      // the same as no lyrics
      if (lyrics.lines.every((l) => l.words.trim().isEmpty)) {
        return const SpotifyLyrics(lines: []);
      }
      return lyrics;
    } catch (_) {
      return const SpotifyLyrics(lines: []);
    }
  }
}

SpotifyLyrics _lyricsFromDto(rust.RustSpotifyLyricsDto dto) => SpotifyLyrics(
  syncType: dto.syncType,
  language: dto.language,
  lines: [
    for (final l in dto.lines)
      LyricLine(
        startTimeMs: l.startTimeMs,
        words: l.words,
        translation: l.translation,
        syllables: l.syllables,
      ),
  ],
  alternatives: [
    for (final a in dto.alternatives)
      LyricsAlternative(language: a.language, lines: a.lines),
  ],
);
