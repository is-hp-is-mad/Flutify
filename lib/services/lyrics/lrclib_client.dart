import 'dart:async';
import 'dart:convert';

import 'package:http/http.dart' as http;

import '../../core/rust_core.dart';
import '../../src/rust/api/backend.dart' as rust;
import '../network/retry_after_cooldown.dart';
import '../rust_backend_bridge.dart';
import 'lrclib_candidate.dart';

/// Result of one LRCLIB request. [networkError] means no result was obtained
/// due to being offline / timeout / rate limiting / a server error; in that
/// case the caller shouldn't cache "no lyrics" as final.
class LrclibResponse {
  final List<LrclibCandidate> candidates;
  final bool networkError;

  const LrclibResponse(this.candidates, {this.networkError = false});
}

/// LRCLIB (https://lrclib.net), a public lyrics database that needs no auth.
///
/// - `GET /api/get`: exact match on title + artist + album + duration;
///   returns 404 when nothing matches (the normal case);
/// - `GET /api/search`: searches by title / artist or full-text `q`, and
///   returns an array.
///
/// 404 = no such record; 429 / 503 with Retry-After enter a shared cooldown;
/// other 5xx / offline / timeout are retried at most twice more, and
/// failures aren't cached as "no lyrics".
class LrclibClient {
  static const String baseUrl = 'https://lrclib.net/api';
  static const Duration timeout = Duration(seconds: 12);

  final http.Client _client;
  final RetryAfterCooldown _cooldown;

  /// Delay before a retry; tests inject zero delay.
  final Future<void> Function(Duration) _sleep;
  final bool useRustBackend;

  LrclibClient(
    this._client, {
    Future<void> Function(Duration)? sleep,
    DateTime Function()? now,
    this.useRustBackend = false,
  }) : _sleep = sleep ?? Future.delayed,
       _cooldown = RetryAfterCooldown(now: now);

  Future<LrclibResponse> get({
    required String track,
    required String artist,
    String album = '',
    int durationSec = 0,
  }) async {
    if (useRustBackend && RustCore.ready) {
      final proxy = await RustBackendBridge.proxyForUrl('$baseUrl/get');
      if (proxy != null) {
        final dto = await rust.rustLrclibGet(
          track: track,
          artist: artist,
          album: album,
          durationSec: durationSec,
          proxy: proxy,
        );
        return RustBackendBridge.lrclibResponseFromDto(dto);
      }
    }
    return _request('/get', {
      'track_name': track,
      'artist_name': artist,
      if (album.isNotEmpty) 'album_name': album,
      if (durationSec > 0) 'duration': '$durationSec',
    });
  }

  Future<LrclibResponse> search({
    String? track,
    String? artist,
    String? q,
  }) async {
    if (useRustBackend && RustCore.ready) {
      final proxy = await RustBackendBridge.proxyForUrl('$baseUrl/search');
      if (proxy != null) {
        final dto = await rust.rustLrclibSearch(
          track: track ?? '',
          artist: artist ?? '',
          q: q ?? '',
          proxy: proxy,
        );
        return RustBackendBridge.lrclibResponseFromDto(dto);
      }
    }
    return _request('/search', {
      'track_name': ?track,
      if (artist != null && artist.isNotEmpty) 'artist_name': artist,
      'q': ?q,
    });
  }

  Future<LrclibResponse> _request(
    String path,
    Map<String, String> query,
  ) async {
    final uri = Uri.parse('$baseUrl$path').replace(queryParameters: query);
    for (var attempt = 0; ; attempt++) {
      if (_cooldown.active) return const LrclibResponse([], networkError: true);
      int code;
      try {
        final res = await _client
            .get(
              uri,
              headers: const {
                'User-Agent': 'Flutify (lyrics fallback)',
                'Accept': 'application/json',
              },
            )
            .timeout(timeout);
        code = res.statusCode;
        if (_cooldown.observe(res)) {
          return const LrclibResponse([], networkError: true);
        }
        if (code == 200) {
          try {
            return LrclibResponse(
              LrclibCandidate.listFrom(jsonDecode(utf8.decode(res.bodyBytes))),
            );
          } on FormatException {
            return const LrclibResponse([]);
          }
        }
      } catch (_) {
        code = 0; // Offline / timeout / TLS etc.
      }
      if (code == 404) return const LrclibResponse([]);
      final transient = code == 0 || code >= 500;
      if (!transient) return const LrclibResponse([]);
      if (attempt >= 2) return const LrclibResponse([], networkError: true);
      await _sleep(Duration(milliseconds: 600 * (attempt + 1)));
    }
  }
}
