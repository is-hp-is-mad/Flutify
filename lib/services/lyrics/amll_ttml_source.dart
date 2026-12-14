import 'dart:async';
import 'dart:collection';
import 'dart:convert';

import 'package:http/http.dart' as http;

import '../../core/rust_core.dart';
import '../../models/lyrics.dart';
import '../../models/lyrics_query.dart';
import '../../src/rust/api/backend.dart' as rust;
import '../auth/auth_constants.dart';
import '../network/retry_after_cooldown.dart';
import '../rust_backend_bridge.dart';
import 'community_lyrics.dart';
import 'lyrics_disk_cache.dart';
import 'rich_lyrics_mapper.dart';

/// Looks up hand-tuned word-synced TTML rich lyrics in the open-source
/// `AMLL TTML DB` directly by Spotify track ID: by default fetched through
/// the third-party mirror the AMLL author lists in the repo README,
/// `https://amll-ttml-db.stevexmh.net/spotify/{trackId}`
/// (`raw.githubusercontent.com` is often blocked in mainland China, and
/// jsDelivr returns 403 because the repo is over 50 MB); when the default
/// mirror fails at the network level, falls back to the original GitHub repo.
/// A custom mirror prefix or `{trackId}` template URL can be configured in
/// settings.
/// When the Spotify ID isn't indexed, it can also look up by the track ID
/// matched on QQ Music / NetEase Cloud Music ([findByPlatformId]).
///
/// - Hits are written to the local [LyricsDiskCache] as
///   `'amll|v1|{trackId}'`;
/// - HTTP 404 goes into a session-level in-memory negative cache (bucketed by
///   mirror prefix + trackId), to avoid re-requesting missing tracks;
/// - Timeouts / 5xx / 429 / offline / over the size limit never write the
///   negative cache, and return `networkError: true` so it can be retried
///   later.
class AmllTtmlLyricsSource implements OriginalLyricsSource {
  static const String _defaultMirrorRoot = 'https://amll-ttml-db.stevexmh.net';
  static const String defaultBaseUrl = '$_defaultMirrorRoot/spotify/{trackId}';
  static const String githubBaseUrl =
      'https://raw.githubusercontent.com/amll-dev/amll-ttml-db/main';
  static const Duration timeout = Duration(seconds: 5);
  static const int maxResponseBytes = 2 * 1024 * 1024;
  static const int maxNegativeCacheEntries = 512;

  static final RegExp _safeTrackId = RegExp(r'^[A-Za-z0-9_-]+$');

  final http.Client _client;
  final LyricsDiskCache? cache;
  final Duration requestTimeout;
  final bool useRustBackend;
  final RetryAfterCooldown _rateLimit;
  final SpotifyLyrics? Function(String xml)? parser;
  String Function() _mirrorUrl;

  /// Session-level 404 negative cache (ordered and de-duplicated; evicts the
  /// oldest entry when full, so memory doesn't balloon in long sessions).
  final LinkedHashSet<String> _notFound = LinkedHashSet<String>();

  AmllTtmlLyricsSource(
    this._client, {
    this.cache,
    String Function()? mirrorUrl,
    this.requestTimeout = timeout,
    this.useRustBackend = false,
    DateTime Function()? now,
    this.parser,
  }) : _mirrorUrl = mirrorUrl ?? (() => ''),
       _rateLimit = RetryAfterCooldown(now: now);

  LyricsProvider get provider => LyricsProvider.amllTtml;

  /// Binds a preference reader at runtime (e.g. hooking up
  /// `prefs.amllMirrorUrl` in `FlutifyApp`).
  set mirrorUrlProvider(String Function() provider) => _mirrorUrl = provider;

  /// The AMLL base prefix currently in effect (used to compute the smart
  /// lyrics cache config signature).
  String get effectiveMirrorUrl => effectiveBaseUrl(_mirrorUrl());

  static String cacheKey(LyricsQuery query) =>
      'amll|v1|${query.trackId.trim()}';

  /// Validates the AMLL mirror URL the user typed: an empty string means
  /// restoring the default source; otherwise it must be a valid http(s) URL.
  static bool isValidMirrorUrl(String raw) {
    final trimmed = raw.trim();
    if (trimmed.isEmpty) return true;
    final probe = trimmed.replaceAll('{trackId}', 'track');
    final uri = Uri.tryParse(probe);
    return uri != null &&
        (uri.scheme == 'https' || uri.scheme == 'http') &&
        uri.host.isNotEmpty;
  }

  /// Normalizes the base prefix; safely falls back to the default mirror
  /// when the custom URL is invalid.
  static String effectiveBaseUrl(String rawMirrorUrl) {
    final trimmed = rawMirrorUrl.trim();
    if (trimmed.isEmpty || !isValidMirrorUrl(trimmed)) {
      return defaultBaseUrl;
    }
    return trimmed.replaceFirst(RegExp(r'/+$'), '');
  }

  /// Builds a safe TTML request URL for Spotify [trackId]; returns null for
  /// an invalid trackId.
  static Uri? buildTrackUri(String trackId, {String mirrorUrl = ''}) {
    final id = trackId.trim();
    if (id.isEmpty || !_safeTrackId.hasMatch(id)) return null;
    final base = effectiveBaseUrl(mirrorUrl);
    final encodedId = Uri.encodeComponent(id);
    final raw = base.contains('{trackId}')
        ? base.replaceAll('{trackId}', encodedId)
        : '$base/spotify-lyrics/$encodedId.ttml';
    final uri = Uri.tryParse(raw);
    if (uri == null ||
        (uri.scheme != 'https' && uri.scheme != 'http') ||
        uri.host.isEmpty) {
      return null;
    }
    return uri;
  }

  /// Builds a TTML request URL by platform track ID: `…/qq/{id}` and
  /// `…/ncm/{id}` for the default mirror, and `{base}/qq-lyrics/{id}.ttml`
  /// and `{base}/ncm-lyrics/{id}.ttml` for prefix mirrors with the GitHub
  /// layout. A custom `{trackId}` template only describes Spotify IDs, so it
  /// returns null; invalid IDs also return null.
  static Uri? buildPlatformUri(PlatformTrackId ref, {String mirrorUrl = ''}) {
    final id = ref.id.trim();
    if (id.isEmpty || !_safeTrackId.hasMatch(id)) return null;
    final base = effectiveBaseUrl(mirrorUrl);
    final encodedId = Uri.encodeComponent(id);
    if (base != defaultBaseUrl && base.contains('{trackId}')) return null;
    final uri = Uri.tryParse(
      base == defaultBaseUrl
          ? '$_defaultMirrorRoot/${ref.platform}/$encodedId'
          : '$base/${ref.platform}-lyrics/$encodedId.ttml',
    );
    if (uri == null ||
        (uri.scheme != 'https' && uri.scheme != 'http') ||
        uri.host.isEmpty) {
      return null;
    }
    return uri;
  }

  /// Clears this session's 404 negative cache (called when clearing the
  /// lyrics cache).
  void clearNegativeCache() => _notFound.clear();

  /// Deletes a single track's disk cache and session negative cache
  /// ("re-fetch lyrics").
  Future<void> forget(LyricsQuery query) async {
    final id = query.trackId.trim();
    if (id.isNotEmpty) {
      _notFound.removeWhere((entry) => entry.endsWith('|$id'));
    }
    await cache?.remove(cacheKey(query));
  }

  @override
  Future<SourceLyricsLookup> findLyrics(LyricsQuery query) async {
    final id = query.trackId.trim();
    final mirror = _mirrorUrl();
    final url = buildTrackUri(id, mirrorUrl: mirror);
    if (url == null) return const SourceLyricsLookup(null);
    return _lookup(
      url,
      fallback: effectiveBaseUrl(mirror) == defaultBaseUrl
          ? buildTrackUri(id, mirrorUrl: githubBaseUrl)
          : null,
      cacheKey: cacheKey(query),
      negKey: '${effectiveBaseUrl(mirror)}|$id',
    );
  }

  /// When the Spotify ID isn't indexed, looks up by the track [ref] matched
  /// on QQ Music / NetEase Cloud Music; a hit is cached under [query]'s
  /// Spotify track, so the next [findLyrics] reads it from disk directly.
  Future<SourceLyricsLookup> findByPlatformId(
    LyricsQuery query,
    PlatformTrackId ref,
  ) async {
    final mirror = _mirrorUrl();
    final url = buildPlatformUri(ref, mirrorUrl: mirror);
    if (url == null) return const SourceLyricsLookup(null);
    final trackId = query.trackId.trim();
    return _lookup(
      url,
      fallback: effectiveBaseUrl(mirror) == defaultBaseUrl
          ? buildPlatformUri(ref, mirrorUrl: githubBaseUrl)
          : null,
      cacheKey: trackId.isNotEmpty && _safeTrackId.hasMatch(trackId)
          ? cacheKey(query)
          : null,
      negKey: '${effectiveBaseUrl(mirror)}|$ref',
    );
  }

  Future<SourceLyricsLookup> _lookup(
    Uri url, {
    required Uri? fallback,
    required String? cacheKey,
    required String negKey,
  }) async {
    final generation = cache?.generation;
    final cachedXml = cacheKey == null ? null : await cache?.read(cacheKey);
    if (cachedXml != null) {
      final parsed = _parseXml(cachedXml);
      if (parsed != null && parsed.isSynced) {
        return SourceLyricsLookup(parsed);
      }
    }

    if (_notFound.contains(negKey)) {
      return const SourceLyricsLookup(null);
    }

    var fetched = await _fetchXml(url);
    if (fetched.networkError && fallback != null) {
      fetched = await _fetchXml(fallback);
    }
    if (fetched.notFound) {
      _rememberNotFound(negKey);
      return const SourceLyricsLookup(null);
    }
    if (fetched.networkError || fetched.xml == null) {
      return SourceLyricsLookup(null, networkError: fetched.networkError);
    }

    final parsed = _parseXml(fetched.xml!);
    if (parsed == null || !parsed.isSynced) {
      return const SourceLyricsLookup(null);
    }
    if (cacheKey != null) {
      await cache?.write(
        cacheKey,
        fetched.xml!,
        expectedGeneration: generation,
      );
    }
    return SourceLyricsLookup(parsed);
  }

  SpotifyLyrics? _parseXml(String xml) {
    final custom = parser;
    if (custom != null) {
      try {
        return custom(xml);
      } catch (_) {
        return null;
      }
    }
    return RichLyricsMapper.parseTtml(xml, provider: provider);
  }

  void _rememberNotFound(String negKey) {
    _notFound.remove(negKey);
    _notFound.add(negKey);
    while (_notFound.length > maxNegativeCacheEntries) {
      _notFound.remove(_notFound.first);
    }
  }

  Future<({String? xml, bool notFound, bool networkError})> _fetchXml(
    Uri url,
  ) async {
    if (_rateLimit.active) {
      return (xml: null, notFound: false, networkError: true);
    }

    final headers = <String, String>{
      'User-Agent': SpotifyAuthConstants.webUserAgent,
      'Accept': 'application/ttml+xml, application/xml, text/xml, text/plain',
    };

    if (useRustBackend && RustCore.ready) {
      try {
        final proxy = await RustBackendBridge.proxyForUrl(url.toString());
        if (proxy != null) {
          final raw = await rust
              .rustLyricsHttpRequest(
                method: 'GET',
                url: url.toString(),
                headers: [for (final e in headers.entries) (e.key, e.value)],
                body: null,
                proxy: proxy,
              )
              .timeout(requestTimeout);
          final probeRes = http.Response.bytes(const [], raw.status);
          if (_rateLimit.observe(probeRes)) {
            return (xml: null, notFound: false, networkError: true);
          }
          if (raw.status == 404) {
            return (xml: null, notFound: true, networkError: false);
          }
          if (raw.status == 403 || raw.status >= 500 || raw.status == 0) {
            return (xml: null, notFound: false, networkError: true);
          }
          if (raw.status != 200) {
            return (xml: null, notFound: false, networkError: false);
          }
          if (raw.body.length > maxResponseBytes) {
            return (xml: null, notFound: false, networkError: true);
          }
          return (
            xml: utf8.decode(raw.body, allowMalformed: false),
            notFound: false,
            networkError: false,
          );
        }
      } catch (_) {
        return (xml: null, notFound: false, networkError: true);
      }
    }

    final abort = Completer<void>();
    try {
      return await (() async {
        final req = http.AbortableRequest(
          'GET',
          url,
          abortTrigger: abort.future,
        )..headers.addAll(headers);
        final res = await _client.send(req);
        if (_rateLimit.observe(
          http.Response.bytes(const [], res.statusCode, headers: res.headers),
        )) {
          return (xml: null, notFound: false, networkError: true);
        }
        if (res.statusCode == 404) {
          return (xml: null, notFound: true, networkError: false);
        }
        if (res.statusCode == 403 ||
            res.statusCode >= 500 ||
            res.statusCode == 0) {
          return (xml: null, notFound: false, networkError: true);
        }
        if (res.statusCode != 200) {
          return (xml: null, notFound: false, networkError: false);
        }
        final bytes = <int>[];
        await for (final chunk in res.stream) {
          if (bytes.length + chunk.length > maxResponseBytes) {
            return (xml: null, notFound: false, networkError: true);
          }
          bytes.addAll(chunk);
        }
        return (
          xml: utf8.decode(bytes, allowMalformed: false),
          notFound: false,
          networkError: false,
        );
      })().timeout(requestTimeout);
    } catch (_) {
      return (xml: null, notFound: false, networkError: true);
    } finally {
      if (!abort.isCompleted) abort.complete();
    }
  }
}
