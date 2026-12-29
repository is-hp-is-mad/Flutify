import 'dart:convert';

import 'package:http/http.dart' as http;

import '../../core/rust_core.dart';
import '../../l10n/app_locale.dart';
import '../../models/podcast.dart';
import '../../src/rust/api/backend.dart' as rust;
import '../auth/auth_constants.dart';
import '../network/http2_client.dart';
import '../rust_backend_bridge.dart';

/// Podcast show data source: parses the server-rendered state of
/// open.spotify.com show pages.
///
/// Why not the internal APIs / Web API:
/// - the public Web API (api.spotify.com /v1/shows) for the desktop client_id
///   is persistently rate-limited with 429s;
/// - desktop / mobile show pages use the hm:// bridge or uncaptured persisted
///   queries, neither of which can be reused;
/// - open.spotify.com show page HTML embeds a base64 `initialState` JSON with
///   the full show info and the latest page of episodes (about 12), with no
///   auth and no rate limit.
///
/// More episode metadata (playback state, etc.) can be filled in later with
/// Pathfinder `decorateContextEpisodesOrChapters`.
///
/// Page parsing (initialState → show / episodes) is done by Rust
/// `catalog_backend`; the page itself is also fetched by Rust by default, and
/// when the custom gateway is needed, it's fetched with Dart HTTP and handed
/// to Rust to parse.
class PodcastService {
  final http.Client? _client;

  /// Rust fetches the page (proxy routed by target address). False when a
  /// custom http.Client is injected (tests).
  final bool _useRustBackend;

  /// Note: the UA decides which page variant is returned. A full desktop Chrome
  /// UA gets the desktop SPA shell without initialState; only this trimmed UA
  /// gets the mobile-web-player page with embedded entity data (verified with
  /// tool/show_page_probe.py).
  /// Follows the UI language (consistent with the Spotify APIs) instead of
  /// always using Simplified Chinese.
  static String get _acceptLanguage {
    final lang = AppLocale.spotifyLanguage;
    final base = lang.split('-').first;
    return base == lang ? '$lang,en;q=0.8' : '$lang,$base;q=0.9,en;q=0.8';
  }

  static String get _userAgent => SpotifyAuthConstants.podcastUserAgent;

  PodcastService([http.Client? client, bool? useRustBackend])
    : _client = client,
      _useRustBackend = useRustBackend ?? client == null;

  /// Debug hook (for the probe): called with the raw HTML.
  static void Function(String html)? debugHtml;

  /// Fetches show details and the latest episodes; throws
  /// [PodcastServiceException] on failure (network / structure change).
  Future<PodcastShow> fetchShow(String showId) async {
    final url = 'https://open.spotify.com/show/$showId';
    final proxy = await _rustProxy(url);
    if (proxy != null) {
      return _rustCall(
        () => rust.rustFetchPodcastShow(
          showId: showId,
          proxy: proxy,
          acceptLanguage: _acceptLanguage,
        ),
        _showFromDto,
      );
    }
    final html = await _fetchHtml(url);
    return _rustCall(
      () async => rust.rustParsePodcastShowHtml(showId: showId, html: html),
      _showFromDto,
    );
  }

  /// Fetches episode details (initialState of
  /// open.spotify.com/episode/{id}).
  ///
  /// Mainly for entry points like "Recently played" that only carry an episode
  /// URI: parse out the parent show, then open the show page.
  /// Falls back to the show cover when the episode has none of its own. Throws
  /// [PodcastServiceException] on failure.
  Future<PodcastEpisode> fetchEpisode(String episodeId) async {
    final url = 'https://open.spotify.com/episode/$episodeId';
    final proxy = await _rustProxy(url);
    if (proxy != null) {
      return _rustCall(
        () => rust.rustFetchPodcastEpisode(
          episodeId: episodeId,
          proxy: proxy,
          acceptLanguage: _acceptLanguage,
        ),
        _episodeFromDto,
      );
    }
    final html = await _fetchHtml(url);
    return _rustCall(
      () async =>
          rust.rustParsePodcastEpisodeHtml(episodeId: episodeId, html: html),
      _episodeFromDto,
    );
  }

  /// Proxy used when Rust fetches the page directly; null means Dart fetches it
  /// (tests / gateway needed).
  Future<String?> _rustProxy(String url) async {
    if (!_useRustBackend || !RustCore.ready) return null;
    return RustBackendBridge.proxyForUrl(url);
  }

  /// Calls Rust to fetch / parse, converting error strings into
  /// [PodcastServiceException]: `http:{status}:{message}` carries a status
  /// code; any other error string is a Chinese message that can be shown
  /// directly.
  static Future<R> _rustCall<D, R>(
    Future<D> Function() call,
    R Function(D dto) convert,
  ) async {
    if (!RustCore.ready) {
      throw const PodcastServiceException('页面数据无法解析：Rust 核心未加载');
    }
    try {
      return convert(await call());
    } catch (e) {
      final msg = e.toString();
      final m = RegExp(r'^http:(\d+):(.*)$').firstMatch(msg);
      if (m != null) {
        throw PodcastServiceException(m.group(2)!, int.parse(m.group(1)!));
      }
      throw PodcastServiceException(msg);
    }
  }

  /// Fetches the page HTML with Dart HTTP (parsing is left to Rust).
  Future<String> _fetchHtml(String url) async {
    final http.Response res;
    final c = _client ?? appHttpClient();
    try {
      res = await c.get(
        Uri.parse(url),
        headers: {'User-Agent': _userAgent, 'Accept-Language': _acceptLanguage},
      );
    } catch (e) {
      if (_client == null) c.close();
      throw PodcastServiceException('网络请求失败，请检查网络：$e');
    }
    if (_client == null) c.close();
    if (res.statusCode != 200) {
      throw PodcastServiceException('加载失败', res.statusCode);
    }
    final String html;
    try {
      html = utf8.decode(res.bodyBytes);
    } on FormatException {
      throw const PodcastServiceException('页面数据无法解析');
    }
    debugHtml?.call(html);
    return html;
  }
}

/// Failed to load a show page. [message] is a Simplified Chinese description
/// that can be shown directly.
class PodcastServiceException implements Exception {
  final String message;
  final int? statusCode;

  const PodcastServiceException(this.message, [this.statusCode]);

  @override
  String toString() =>
      statusCode == null ? message : '$message（HTTP $statusCode）';
}

PodcastShow _showFromDto(rust.RustPodcastShowDto dto) => PodcastShow(
  id: dto.id,
  uri: dto.uri,
  name: dto.name,
  publisher: dto.publisher,
  description: dto.description,
  images: [for (final img in dto.images) RustBackendBridge.imageFromDto(img)],
  episodes: [for (final ep in dto.episodes) _episodeFromDto(ep)],
);

PodcastEpisode _episodeFromDto(rust.RustPodcastEpisodeDto dto) =>
    PodcastEpisode(
      id: dto.id,
      uri: dto.uri,
      name: dto.name,
      description: dto.description,
      durationMs: dto.durationMs,
      releaseDate: dto.releaseDate,
      images: [
        for (final img in dto.images) RustBackendBridge.imageFromDto(img),
      ],
      showUri: dto.showUri,
      showName: dto.showName,
      previewUrl: dto.previewUrl,
      resumeMs: dto.resumeMs,
      played: dto.played,
    );
