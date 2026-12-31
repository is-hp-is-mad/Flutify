import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;

import '../../core/constants/spotify_endpoints.dart';
import '../../core/rust_core.dart';
import '../../core/utils/json_bytes.dart';
import '../../models/album.dart';
import '../../models/artist.dart';
import '../../models/artist_overview.dart';
import '../../models/catalog_page.dart';
import '../../models/category.dart';
import '../../models/editable_playlist.dart';
import '../../models/home_feed.dart';
import '../../models/image.dart';
import '../../models/playlist.dart';
import '../../models/track.dart';
import '../../models/track_credits.dart';
import '../../src/rust/api/backend.dart' as rust;
import '../../src/rust/api/pathfinder.dart' as rust_pf;
import '../library/playlist_cover.dart';
import '../rust_backend_bridge.dart';
import 'credits_parser.dart';
import 'home_parser.dart';
import 'pathfinder_client.dart';
import 'pathfinder_operations.dart';
import 'pathfinder_parsers.dart';
import 'rust_pathfinder_dto.dart';

/// Data source for desktop sessions: the same internal APIs as the official
/// desktop client.
///
/// The desktop client_id is shared by many third-party clients, so the public
/// Web API (api.spotify.com) is persistently rate-limited with 429s; this uses
/// Pathfinder GraphQL and spclient instead, matching the official desktop
/// client's request paths. Album and artist pages request "info" and then
/// "tracks"; queries for the same entity are reused within [_cacheTtl] to
/// avoid duplicate requests.
class DesktopDataSource {
  static const Duration _cacheTtl = Duration(minutes: 5);

  /// Number of tracks completed per decorateContextTracks call.
  static const int _decorateBatch = 50;

  /// Number of items requested per page of playlist details.
  static const int _playlistLimit = 100;

  /// Number of tracks sampled to build a four-tile mosaic cover.
  static const int _mosaicSampleSize = 12;

  final http.Client _client;
  final Future<Map<String, String>> Function() _headers;

  /// Keeps cached server-localized responses separate per request language.
  final String Function()? language;
  final PathfinderClient _pathfinder;
  final Map<String, _CacheEntry> _cache = {};

  /// Retry interval after a track completion batch fails (the nth retry waits n
  /// times as long).
  final Duration retryDelay;

  /// Whether to prefer the concurrent `flutify_core` Rust backend (off when
  /// tests inject a MockClient).
  final bool useRustBackend;

  DesktopDataSource(
    this._client, {
    required Future<Map<String, String>> Function() headers,
    Future<void> Function()? onUnauthorized,
    this.language,
    this.retryDelay = const Duration(milliseconds: 600),
    this.useRustBackend = false,
  }) : _headers = headers,
       _pathfinder = PathfinderClient(
         _client,
         headers: headers,
         onUnauthorized: onUnauthorized,
         useRustBackend: useRustBackend,
       );

  /// Identical queries within the validity window are merged into one request
  /// (including in-flight requests).
  Future<Map<String, dynamic>> _query(
    PathfinderOperation op,
    Map<String, Object?> variables,
  ) {
    final key = _queryKey(op, variables);
    final cached = _cache[key];
    if (cached != null && DateTime.now().isBefore(cached.expiresAt)) {
      return cached.future as Future<Map<String, dynamic>>;
    }
    final future = _pathfinder.query(op, variables);
    _cache[key] = _CacheEntry(future, DateTime.now().add(_cacheTtl));
    // Failed requests aren't cached
    future.catchError((Object _) {
      _cache.remove(key);
      return const <String, dynamic>{};
    });
    if (_cache.length > 64) _cache.remove(_cache.keys.first);
    return future;
  }

  String _queryKey(PathfinderOperation op, Map<String, Object?> variables) =>
      '${language?.call() ?? ''}:${op.name}:${jsonEncode(variables)}';

  /// Query + parse: when Rust is available and the gateway isn't used, Rust
  /// returns typed results directly ([rust]; the DTO is cached, so several
  /// views of the same query share one request); otherwise Dart parses
  /// ([parse]). When [cached] is false, it always goes to the network.
  Future<T> _typed<D, T>(
    PathfinderOperation op,
    Map<String, Object?> variables, {
    required Future<D> Function(String hash, String variablesJson, String proxy)
    rust,
    required T Function(D dto) fromRust,
    required T Function(Map<String, dynamic> data) parse,
    bool cached = true,
  }) async {
    final proxy = await _pathfinder.rustProxy();
    if (proxy != null) {
      final key = 'rust:${_queryKey(op, variables)}';
      final hit = cached ? _cache[key] : null;
      Future<D> future;
      if (hit != null && DateTime.now().isBefore(hit.expiresAt)) {
        future = hit.future as Future<D>;
      } else {
        future = _pathfinder.runRust(
          op,
          () => rust(op.sha256Hash, jsonEncode(variables), proxy),
        );
        if (cached) {
          _cache[key] = _CacheEntry(future, DateTime.now().add(_cacheTtl));
          // Failed requests aren't cached
          unawaited(
            future.then<void>(
              (_) {},
              onError: (Object _) {
                _cache.remove(key);
              },
            ),
          );
          if (_cache.length > 64) _cache.remove(_cache.keys.first);
        }
      }
      try {
        return fromRust(await future);
      } on RustPathfinderUnavailable {
        // Rust session not synced: use Dart this time
      } catch (_) {
        _cache.remove(key);
        rethrow;
      }
    }
    if (!cached) return parse(await _pathfinder.query(op, variables));
    return _catalogQuery(op, variables, parse);
  }

  /// A transport-successful but malformed page must not poison retries for the
  /// cache TTL. Only parsed catalog pages are reusable as successful results.
  Future<T> _catalogQuery<T>(
    PathfinderOperation op,
    Map<String, Object?> variables,
    T Function(Map<String, dynamic>) parse,
  ) async {
    final key = _queryKey(op, variables);
    try {
      return parse(await _query(op, variables));
    } catch (_) {
      _cache.remove(key);
      rethrow;
    }
  }

  // ---------------------------------------------------------------------------
  // Home / browse
  // ---------------------------------------------------------------------------

  /// Items returned per home section by default (same as the official desktop
  /// client).
  static const int homeItemsLimit = 10;

  /// Items returned per section for "Show all".
  static const int homeSectionItemsLimit = 50;

  /// Home (same query as the official desktop client). [facet] is the filter
  /// chip id (empty = all).
  Future<HomeFeed> home({String facet = ''}) =>
      _homeQuery(facet, homeItemsLimit, HomeParser.parse);

  /// "Show all": the same query with more items per section, then finds that
  /// section again by URI.
  Future<HomeSection?> homeSection(String uri, {String facet = ''}) async {
    final feed = await _homeQuery(
      facet,
      homeSectionItemsLimit,
      HomeParser.parse,
    );
    for (final s in feed.sections) {
      if (s.uri == uri) return s;
    }
    return null;
  }

  // Refreshing home must always hit the network (no cache); concurrent
  // refreshes are merged by SpotifyProvider.
  Future<HomeFeed> _homeQuery(
    String facet,
    int itemsLimit,
    HomeFeed Function(Map<String, dynamic>) parse,
  ) => _typed(
    PathfinderOperation.home,
    {
      'homeEndUserIntegration': kDesktopEndUserIntegration,
      'timeZone': _ianaTimeZone(),
      'sp_t': '',
      'facet': facet,
      'sectionItemsLimit': itemsLimit,
      'includeEpisodeContentRatingsV2': false,
    },
    rust: (hash, vars, proxy) =>
        rust_pf.rustPfHome(hash: hash, variablesJson: vars, proxy: proxy),
    fromRust: RustPathfinderDto.homeFeed,
    parse: parse,
    cached: false,
  );

  Future<List<SpotifyCategory>> categories() => _typed(
    PathfinderOperation.browseAll,
    {
      'pagePagination': {'offset': 0, 'limit': 10},
      'sectionPagination': {'offset': 0, 'limit': 99},
      'browseEndUserIntegration': kDesktopEndUserIntegration,
    },
    rust: (hash, vars, proxy) =>
        rust_pf.rustPfCategories(hash: hash, variablesJson: vars, proxy: proxy),
    fromRust: (dtos) => [for (final d in dtos) RustPathfinderDto.category(d)],
    parse: PathfinderParsers.categories,
  );

  /// Category page (browsePage): [uri] is a category URI returned by browseAll
  /// (`spotify:page:…`). Returns all sections and their items (items have the
  /// same shape as home, so the UI reuses the same cards).
  Future<List<HomeSection>> browsePage(String uri) => _typed(
    PathfinderOperation.browsePage,
    {
      'uri': uri,
      'pagePagination': {'offset': 0, 'limit': 20},
      'sectionPagination': {'offset': 0, 'limit': 20},
      'browseEndUserIntegration': kDesktopEndUserIntegration,
    },
    rust: (hash, vars, proxy) => rust_pf.rustPfBrowseSections(
      hash: hash,
      variablesJson: vars,
      proxy: proxy,
    ),
    fromRust: (dtos) => [
      for (final d in dtos) ?RustPathfinderDto.homeSection(d),
    ],
    parse: HomeParser.browseSections,
  );

  // ---------------------------------------------------------------------------
  // Albums / artists
  // ---------------------------------------------------------------------------

  Future<({SpotifyAlbum album, List<SpotifyTrack> tracks})?> albumPage(
    String id,
  ) => _typed(
    PathfinderOperation.getAlbum,
    {'uri': 'spotify:album:$id', 'locale': '', 'offset': 0, 'limit': 50},
    rust: _rustAlbum(0, 50),
    fromRust: RustPathfinderDto.album,
    parse: PathfinderParsers.albumPage,
  );

  Future<rust_pf.RustAlbumQueryDto> Function(String, String, String) _rustAlbum(
    int offset,
    int limit,
  ) =>
      (hash, vars, proxy) => rust_pf.rustPfAlbum(
        hash: hash,
        variablesJson: vars,
        offset: offset,
        limit: limit,
        proxy: proxy,
      );

  Future<CatalogPage<SpotifyTrack>> albumTracksPage(
    String id, {
    int offset = 0,
    int limit = 50,
  }) async {
    _validatePage(offset, limit);
    return _typed(
      PathfinderOperation.getAlbum,
      {
        'uri': 'spotify:album:$id',
        'locale': '',
        'offset': offset,
        'limit': limit,
      },
      rust: _rustAlbum(offset, limit),
      fromRust: (dto) => RustPathfinderDto.albumTracks(dto, offset),
      parse: (data) =>
          PathfinderParsers.albumTracksPage(data, offset: offset, limit: limit),
    );
  }

  Future<({SpotifyArtist artist, List<SpotifyTrack> topTracks})?> artistPage(
    String id,
  ) => _typed(
    PathfinderOperation.queryArtistOverview,
    {'uri': 'spotify:artist:$id', 'locale': '', 'preReleaseV2': false},
    rust: (hash, vars, proxy) => rust_pf.rustPfArtistOverview(
      hash: hash,
      variablesJson: vars,
      proxy: proxy,
    ),
    fromRust: RustPathfinderDto.artist,
    parse: PathfinderParsers.artistPage,
  );

  /// Same query as [artistPage] (served from cache); parses the remaining
  /// sections.
  Future<ArtistOverview> artistOverview(String id) async {
    final data = await _query(PathfinderOperation.queryArtistOverview, {
      'uri': 'spotify:artist:$id',
      'locale': '',
      'preReleaseV2': false,
    });
    return PathfinderParsers.artistOverview(data);
  }

  Future<List<SpotifyAlbum>> artistAlbums(String id) async {
    return (await artistAlbumsPage(id)).items;
  }

  Future<CatalogPage<SpotifyAlbum>> artistAlbumsPage(
    String id, {
    int offset = 0,
    int limit = 20,
  }) async {
    _validatePage(offset, limit);
    // Discography items carry no artist info: reuse the artist page query
    // (usually cached) to fill in the artist name
    SpotifyArtist? artist;
    try {
      artist = (await artistPage(id))?.artist;
    } catch (_) {}
    final fallback = artist == null ? null : _artistDto(artist);
    return _typed(
      PathfinderOperation.queryArtistDiscographyAll,
      {
        'uri': 'spotify:artist:$id',
        'offset': offset,
        'limit': limit,
        'order': 'DATE_DESC',
      },
      rust: (hash, vars, proxy) => rust_pf.rustPfDiscography(
        hash: hash,
        variablesJson: vars,
        fallbackArtist: fallback,
        offset: offset,
        limit: limit,
        proxy: proxy,
      ),
      fromRust: RustPathfinderDto.albumPage,
      parse: (data) => PathfinderParsers.discographyPage(
        data,
        artist: artist,
        offset: offset,
        limit: limit,
      ),
    );
  }

  // ---------------------------------------------------------------------------
  // Search
  // ---------------------------------------------------------------------------

  Future<
    ({
      List<SpotifyTrack> tracks,
      List<SpotifyArtist> artists,
      List<SpotifyPlaylist> playlists,
    })
  >
  search(String term) async {
    final page = await searchPage(term, limit: 10);
    return (
      tracks: page.tracks.items,
      artists: page.artists.items,
      playlists: page.playlists.items,
    );
  }

  Future<SearchPage> searchPage(
    String term, {
    int offset = 0,
    int limit = 20,
  }) async {
    _validatePage(offset, limit);
    return _typed(
      PathfinderOperation.searchDesktop,
      {
        'searchTerm': term,
        'offset': offset,
        'limit': limit,
        'numberOfTopResults': 5,
        'includeAudiobooks': false,
        'includeArtistHasConcertsField': false,
        'includePreReleases': false,
        'includeLocalConcertsField': false,
        'includeAuthors': false,
      },
      rust: (hash, vars, proxy) => rust_pf.rustPfSearch(
        hash: hash,
        variablesJson: vars,
        offset: offset,
        limit: limit,
        proxy: proxy,
      ),
      fromRust: RustPathfinderDto.searchPage,
      parse: (data) =>
          PathfinderParsers.searchPage(data, offset: offset, limit: limit),
      cached: false,
    );
  }

  static void _validatePage(int offset, int limit) {
    if (offset < 0 || limit < 1 || limit > 50) {
      throw ArgumentError('Catalog offset must be non-negative and limit 1–50');
    }
  }

  // ---------------------------------------------------------------------------
  // Playlists: spclient playlist/v2 for metadata and track URIs →
  // decorateContextTracks to complete them in batches
  // ---------------------------------------------------------------------------

  /// Lazily streams a playlist: returns the first 100 tracks so the page can
  /// render right away, then fills in the rest incrementally in the
  /// background.
  Stream<SpotifyPlaylist> watchPlaylist(String id) async* {
    if (useRustBackend && RustCore.ready) {
      final proxy = await RustBackendBridge.proxyForUrl(
        '${SpotifyEndpoints.defaultSpClientBase}/playlist/v2/playlist/$id',
      );
      if (proxy != null) {
        try {
          yield* rust
              .rustFetchPlaylistStream(
                spclientBase: SpotifyEndpoints.defaultSpClientBase,
                playlistId: id,
                decorateHash:
                    PathfinderOperation.decorateContextTracks.sha256Hash,
                proxy: proxy,
              )
              .map(RustBackendBridge.playlistFromDto);
          return;
        } catch (e) {
          debugPrint('[playlist] Rust 流式拉取失败：$e');
          rethrow;
        }
      }
    }
    final res = await _client.get(
      Uri.parse(
        '${SpotifyEndpoints.defaultSpClientBase}/playlist/v2/playlist/$id'
        '?decorate=attributes,length,owner&from=0&length=$_playlistLimit',
      ),
      headers: await _headers(),
    );
    if (res.statusCode == 404) return;
    if (res.statusCode != 200) {
      throw StateError('Playlist failed: ${res.statusCode}');
    }
    final data = await decodeJsonBytes(res.bodyBytes) as Map<String, dynamic>;
    final parsed = PathfinderParsers.playlistV2(id, data);
    if (parsed == null) return;

    final firstTracks = await tracksByUris(parsed.trackUris);
    final addedAt = {...parsed.addedAt};
    final loaded = [
      for (final t in firstTracks)
        addedAt[t.uri] == null ? t : t.copyWith(addedAt: addedAt[t.uri]),
    ];
    List<SpotifyImage> buildImages(List<SpotifyTrack> current) =>
        parsed.playlist.images.isNotEmpty
        ? parsed.playlist.images
        : PlaylistCover.fromAlbumCovers(
            current.take(12).map((t) => t.album?.images ?? const []),
          );
    yield SpotifyPlaylist(
      id: parsed.playlist.id,
      name: parsed.playlist.name,
      uri: parsed.playlist.uri,
      description: parsed.playlist.description,
      ownerName: parsed.playlist.ownerName,
      images: buildImages(loaded),
      totalTracks: parsed.playlist.totalTracks,
      tracks: List.unmodifiable(loaded),
    );

    final firstOffset =
        ((data['contents'] as Map?)?['items'] as List?)?.length ?? 0;
    if (firstOffset <= 0 || firstOffset >= parsed.playlist.totalTracks) return;

    var offset = firstOffset;
    while (offset < parsed.playlist.totalTracks) {
      final pageResponse = await _client.get(
        Uri.parse(
          '${SpotifyEndpoints.defaultSpClientBase}/playlist/v2/playlist/$id'
          '?decorate=attributes,length,owner&from=$offset&length=$_playlistLimit',
        ),
        headers: await _headers(),
      );
      if (pageResponse.statusCode != 200) {
        throw StateError('Playlist page failed: ${pageResponse.statusCode}');
      }
      final page =
          await decodeJsonBytes(pageResponse.bodyBytes) as Map<String, dynamic>;
      final items = ((page['contents'] as Map?)?['items'] as List?) ?? const [];
      if (items.isEmpty) {
        throw StateError('Playlist returned an empty page before its end');
      }
      final next = PathfinderParsers.playlistV2(id, {
        ...data,
        ...page,
        'attributes': data['attributes'],
      });
      if (next == null) throw StateError('Invalid playlist page');
      for (final entry in next.addedAt.entries) {
        addedAt.putIfAbsent(entry.key, () => entry.value);
      }
      final batch = await tracksByUris(next.trackUris);
      loaded.addAll(
        batch.map(
          (t) =>
              addedAt[t.uri] == null ? t : t.copyWith(addedAt: addedAt[t.uri]),
        ),
      );
      offset += items.length;
      yield SpotifyPlaylist(
        id: parsed.playlist.id,
        name: parsed.playlist.name,
        uri: parsed.playlist.uri,
        description: parsed.playlist.description,
        ownerName: parsed.playlist.ownerName,
        images: buildImages(loaded),
        totalTracks: parsed.playlist.totalTracks,
        tracks: List.unmodifiable(loaded),
      );
    }
  }

  Future<SpotifyPlaylist?> playlist(String id) async {
    if (useRustBackend && RustCore.ready) {
      try {
        final proxy = await RustBackendBridge.proxyForUrl(
          '${SpotifyEndpoints.defaultSpClientBase}/playlist/v2/playlist/$id',
        );
        if (proxy != null) {
          final dto = await rust.rustFetchPlaylistFull(
            spclientBase: SpotifyEndpoints.defaultSpClientBase,
            playlistId: id,
            decorateHash: PathfinderOperation.decorateContextTracks.sha256Hash,
            proxy: proxy,
          );
          return dto == null ? null : RustBackendBridge.playlistFromDto(dto);
        }
      } catch (e) {
        debugPrint('[playlist] Rust 并发拉取回退到 Dart：$e');
      }
    }
    final res = await _client.get(
      Uri.parse(
        '${SpotifyEndpoints.defaultSpClientBase}/playlist/v2/playlist/$id'
        '?decorate=attributes,length,owner&from=0&length=$_playlistLimit',
      ),
      headers: await _headers(),
    );
    if (res.statusCode != 200) return null;
    // Each page of a large playlist can be hundreds of KB: decode on a
    // background isolate (see decodeJsonBytes)
    final data = await decodeJsonBytes(res.bodyBytes) as Map<String, dynamic>;
    final parsed = PathfinderParsers.playlistV2(id, data);
    if (parsed == null) return null;

    final allUris = [...parsed.trackUris];
    final addedAt = {...parsed.addedAt};
    final firstOffset =
        ((data['contents'] as Map?)?['items'] as List?)?.length ?? 0;
    if (firstOffset > 0 && firstOffset < parsed.playlist.totalTracks) {
      Future<
        ({int itemCount, List<String> uris, Map<String, DateTime> addedAt})
      >
      fetchPage(int pageOffset) async {
        final pageResponse = await _client.get(
          Uri.parse(
            '${SpotifyEndpoints.defaultSpClientBase}/playlist/v2/playlist/$id'
            '?decorate=attributes,length,owner&from=$pageOffset&length=$_playlistLimit',
          ),
          headers: await _headers(),
        );
        if (pageResponse.statusCode != 200) {
          throw StateError('Playlist page failed: ${pageResponse.statusCode}');
        }
        final page =
            await decodeJsonBytes(pageResponse.bodyBytes)
                as Map<String, dynamic>;
        final items =
            ((page['contents'] as Map?)?['items'] as List?) ?? const [];
        if (items.isEmpty) {
          throw StateError('Playlist returned an empty page before its end');
        }
        // Later pages may not repeat the metadata, so keep using the first
        // page's playlist attributes.
        final next = PathfinderParsers.playlistV2(id, {
          ...data,
          ...page,
          'attributes': data['attributes'],
        });
        if (next == null) throw StateError('Invalid playlist page');
        return (
          itemCount: items.length,
          uris: next.trackUris,
          addedAt: next.addedAt,
        );
      }

      if (firstOffset < _playlistLimit) {
        // When the server returns short pages (fewer than _playlistLimit), step
        // by the number actually returned so no offset is skipped.
        var offset = firstOffset;
        while (offset < parsed.playlist.totalTracks) {
          final page = await fetchPage(offset);
          allUris.addAll(page.uris);
          for (final entry in page.addedAt.entries) {
            addedAt.putIfAbsent(entry.key, () => entry.value);
          }
          offset += page.itemCount;
        }
      } else {
        final offsets = <int>[
          for (
            var o = firstOffset;
            o < parsed.playlist.totalTracks;
            o += _playlistLimit
          )
            o,
        ];
        final pageResults =
            List<({List<String> uris, Map<String, DateTime> addedAt})?>.filled(
              offsets.length,
              null,
            );
        var cursor = 0;
        Future<void> pageWorker() async {
          while (cursor < offsets.length) {
            final idx = cursor++;
            final page = await fetchPage(offsets[idx]);
            pageResults[idx] = (uris: page.uris, addedAt: page.addedAt);
          }
        }

        const pageConcurrency = 6;
        await Future.wait([
          for (var i = 0; i < pageConcurrency && i < offsets.length; i++)
            pageWorker(),
        ]);
        for (final r in pageResults) {
          if (r == null) continue;
          allUris.addAll(r.uris);
          for (final entry in r.addedAt.entries) {
            addedAt.putIfAbsent(entry.key, () => entry.value);
          }
        }
      }
    }

    final batches = <Future<List<SpotifyTrack>>>[];
    for (var i = 0; i < allUris.length; i += _decorateBatch) {
      final uris = allUris.sublist(
        i,
        (i + _decorateBatch).clamp(0, allUris.length),
      );
      batches.add(
        _pathfinder
            .query(PathfinderOperation.decorateContextTracks, {'uris': uris})
            .then(PathfinderParsers.decoratedTracks),
      );
    }
    final byUri = {
      for (final t in (await Future.wait(batches)).expand((t) => t)) t.uri: t,
    };
    final tracks = [
      for (final uri in allUris)
        if (byUri[uri] case final track?) track.copyWith(addedAt: addedAt[uri]),
    ];

    // When a playlist has no custom cover, build a four-tile mosaic from the
    // first few tracks' album covers, like the official client
    final playlist = parsed.playlist;
    final images = playlist.images.isEmpty
        ? PlaylistCover.fromAlbumCovers(_albumCovers(tracks))
        : null;
    return playlist.copyWith(tracks: tracks, images: images);
  }

  /// Cover for playlists without one (for the library list): builds a
  /// four-tile mosaic from the first few tracks' album covers without loading
  /// the whole playlist.
  ///
  /// Samples a few extra: the first tracks may share an album and not yield 4
  /// distinct covers.
  Future<List<SpotifyImage>> playlistMosaic(String id) async {
    final res = await _client.get(
      Uri.parse(
        '${SpotifyEndpoints.defaultSpClientBase}/playlist/v2/playlist/$id'
        '?decorate=attributes&from=0&length=$_mosaicSampleSize',
      ),
      headers: await _headers(),
    );
    if (res.statusCode != 200) return const [];
    final parsed = PathfinderParsers.playlistV2(
      id,
      jsonDecode(utf8.decode(res.bodyBytes)) as Map<String, dynamic>,
    );
    if (parsed == null || parsed.trackUris.isEmpty) {
      return parsed?.playlist.images ?? const [];
    }
    if (parsed.playlist.images.isNotEmpty) return parsed.playlist.images;
    final data = await _pathfinder.query(
      PathfinderOperation.decorateContextTracks,
      {'uris': parsed.trackUris},
    );
    return PlaylistCover.fromAlbumCovers(
      _albumCovers(PathfinderParsers.decoratedTracks(data)),
    );
  }

  static Iterable<List<SpotifyImage>> _albumCovers(List<SpotifyTrack> tracks) =>
      tracks.map((t) => t.album?.images ?? const <SpotifyImage>[]);

  /// Completes tracks by URI in batches (decorateContextTracks,
  /// [_decorateBatch] tracks per batch, at most [concurrency] batches in
  /// parallel).
  ///
  /// Results follow the order of [uris]; tracks the server didn't return
  /// (removed / no permission) are skipped.
  ///
  /// Failed batches are retried [retries] times with backoff; when [complete]
  /// is true and a batch still fails, it throws instead of returning a list
  /// with a gap (the library writes the result to the cache and plays it as
  /// the complete playlist).
  Future<List<SpotifyTrack>> tracksByUris(
    List<String> uris, {
    int concurrency = 3,
    int retries = 2,
    bool complete = false,
  }) async {
    if (useRustBackend && RustCore.ready && uris.isNotEmpty) {
      try {
        final proxy = await RustBackendBridge.proxyForUrl(
          PathfinderClient.endpoint,
        );
        if (proxy != null) {
          final dtos = await rust.rustFetchTracksByUris(
            uris: uris,
            decorateHash: PathfinderOperation.decorateContextTracks.sha256Hash,
            proxy: proxy,
          );
          return [for (final dto in dtos) RustBackendBridge.trackFromDto(dto)];
        }
      } catch (e) {
        debugPrint('[tracks] Rust 批量补全回退到 Dart：$e');
      }
    }
    final batches = <List<String>>[
      for (var i = 0; i < uris.length; i += _decorateBatch)
        uris.sublist(i, (i + _decorateBatch).clamp(0, uris.length)),
    ];
    final results = List<List<SpotifyTrack>>.filled(batches.length, const []);
    var next = 0;
    Object? lastError;
    var failed = 0;
    Future<void> worker() async {
      while (next < batches.length) {
        final index = next++;
        for (var attempt = 0; ; attempt++) {
          try {
            final data = await _pathfinder.query(
              PathfinderOperation.decorateContextTracks,
              {'uris': batches[index]},
            );
            results[index] = PathfinderParsers.decoratedTracks(data);
            break;
          } catch (e) {
            if (attempt < retries) {
              await Future<void>.delayed(retryDelay * (attempt + 1));
              continue;
            }
            // One failed batch doesn't bring down the whole list
            debugPrint('[tracks] 第 ${index + 1}/${batches.length} 批曲目补全失败：$e');
            lastError = e;
            failed++;
            break;
          }
        }
      }
    }

    await Future.wait([
      for (var i = 0; i < concurrency && i < batches.length; i++) worker(),
    ]);
    // If every batch failed, it's a network / auth problem rather than a few
    // missing tracks: throw, so callers don't treat it as an "empty list"
    if (batches.isNotEmpty &&
        (failed == batches.length || (complete && failed > 0))) {
      throw lastError!;
    }
    final byId = {for (final t in results.expand((r) => r)) t.id: t};
    return [for (final uri in uris) ?byId[PathfinderParsers.idFromUri(uri)]];
  }

  /// Playlist summary (name, cover, track count, no tracks): fills in metadata
  /// missing from the rootlist.
  Future<SpotifyPlaylist?> playlistSummary(String id) async {
    final res = await _client.get(
      Uri.parse(
        '${SpotifyEndpoints.defaultSpClientBase}/playlist/v2/playlist/$id'
        '?decorate=attributes,length,owner&from=0&length=0',
      ),
      headers: await _headers(),
    );
    if (res.statusCode != 200) return null;
    return PathfinderParsers.playlistV2(
      id,
      jsonDecode(utf8.decode(res.bodyBytes)) as Map<String, dynamic>,
    )?.playlist;
  }

  // ---------------------------------------------------------------------------
  // Playlist writes (the same GraphQL operations as open.spotify.com)
  // ---------------------------------------------------------------------------

  static const int _editablePageSize = 50;

  /// Query at most this many times (pages + folders); with very many playlists,
  /// an incomplete list is better than endless requests.
  static const int _editableMaxQueries = 12;

  /// Playlists the current account can add [itemUri] to, in library order;
  /// playlists inside folders are expanded too. Pseudo-playlists like "Liked
  /// Songs" don't count (they have their own entry points).
  Future<List<EditablePlaylist>> editablePlaylists(String itemUri) async {
    final result = <EditablePlaylist>[];
    final seen = <String>{};
    final folders = <String?>[null];
    var queries = 0;
    while (folders.isNotEmpty && queries < _editableMaxQueries) {
      final folder = folders.removeAt(0);
      for (var offset = 0; queries < _editableMaxQueries;) {
        queries++;
        final data = await _pathfinder.query(
          PathfinderOperation.editablePlaylists,
          {
            'offset': offset,
            'limit': _editablePageSize,
            'textFilter': '',
            'folderUri': folder,
            'uris': [itemUri],
          },
        );
        final me = data['me'];
        final page = me is Map ? me['editablePlaylists'] : null;
        final items = page is Map ? page['items'] : null;
        if (items is! List || items.isEmpty) break;
        for (final entry in items) {
          if (entry is! Map) continue;
          final item = entry['item'];
          final inner = item is Map ? item['data'] : null;
          if (item is! Map || inner is! Map) continue;
          final uri = inner['uri'];
          if (uri is! String || !seen.add(uri)) continue;
          switch (item['__typename']) {
            case 'LibraryFolderResponseWrapper':
              folders.add(uri);
            case 'PlaylistResponseWrapper':
              if (!uri.startsWith('spotify:playlist:')) continue;
              result.add(
                EditablePlaylist(
                  uri: uri,
                  name: inner['name'] as String? ?? '',
                  coverUrl: _firstImageUrl(inner['images']),
                  containsTrack: entry['curates'] == true,
                ),
              );
          }
        }
        offset += items.length;
        final total = page is Map ? page['totalCount'] : null;
        if (total is int ? offset >= total : items.length < _editablePageSize) {
          break;
        }
      }
    }
    return result;
  }

  static String _firstImageUrl(Object? images) {
    final items = images is Map ? images['items'] : null;
    final first = items is List && items.isNotEmpty ? items.first : null;
    final sources = first is Map ? first['sources'] : null;
    if (sources is! List) return '';
    for (final source in sources) {
      final url = source is Map ? source['url'] : null;
      if (url is String && url.isNotEmpty) return url;
    }
    return '';
  }

  /// Appends [itemUris] to the end of playlist [playlistUri]; throws
  /// [PathfinderException] when the server rejects it.
  Future<void> addToPlaylist(String playlistUri, List<String> itemUris) async {
    await _pathfinder.query(PathfinderOperation.addToPlaylist, {
      'playlistUri': playlistUri,
      'playlistItemUris': itemUris,
      'newPosition': {'moveType': 'BOTTOM_OF_PLAYLIST', 'fromUid': null},
      'interactionId': null,
    }, failOnErrors: true);
  }

  /// Reads "Liked Songs" page by page (same GraphQL query as open.spotify.com;
  /// doesn't depend on username).
  Future<List<SpotifyTrack>> likedTracks({
    int pageSize = 50,
    int? limit,
    int maxPages = 300,
  }) async {
    final all = <SpotifyTrack>[];
    var offset = 0;
    for (var page = 0; page < maxPages; page++) {
      final remaining = limit == null ? pageSize : limit - all.length;
      if (remaining <= 0) break;
      final batchLimit = remaining < pageSize ? remaining : pageSize;
      final parsed = await _typed(
        PathfinderOperation.fetchLibraryTracks,
        {'offset': offset, 'limit': batchLimit},
        rust: (hash, vars, proxy) => rust_pf.rustPfLibraryTracks(
          hash: hash,
          variablesJson: vars,
          proxy: proxy,
        ),
        fromRust: RustPathfinderDto.libraryTracks,
        parse: PathfinderParsers.libraryTracksPage,
        cached: false,
      );
      if (parsed.items.isEmpty) break;
      all.addAll(parsed.items);
      offset += parsed.items.length;
      if (parsed.totalCount > 0) {
        if (offset >= parsed.totalCount) break;
      } else if (parsed.items.length < batchLimit) {
        break;
      }
    }
    return all;
  }

  /// Adds to the library (like / save album / follow artist; same mutation as
  /// open.spotify.com).
  Future<void> addToLibrary(List<String> uris) async {
    await _pathfinder.query(PathfinderOperation.addToLibrary, {
      'libraryItemUris': uris,
      'interactionId': null,
    }, failOnErrors: true);
  }

  /// Removes from the library (unlike / unsave / unfollow; same mutation as
  /// open.spotify.com).
  Future<void> removeFromLibrary(List<String> uris) async {
    await _pathfinder.query(PathfinderOperation.removeFromLibrary, {
      'libraryItemUris': uris,
    }, failOnErrors: true);
  }

  // ---------------------------------------------------------------------------
  // Tracks: credits / song radio
  // ---------------------------------------------------------------------------

  /// "Show credits" (same query as the official desktop client); returns null
  /// when the track doesn't exist.
  Future<TrackCredits?> trackCredits(String trackId) async {
    if (useRustBackend && RustCore.ready) {
      final proxy = await RustBackendBridge.proxyForUrl(
        PathfinderClient.endpoint,
      );
      if (proxy != null) {
        final dto = await rust.rustFetchTrackCredits(
          hash: PathfinderOperation.queryTrackCreditsGroupedModal.sha256Hash,
          trackUri: 'spotify:track:$trackId',
          proxy: proxy,
        );
        return dto == null ? null : RustBackendBridge.trackCreditsFromDto(dto);
      }
    }
    final data =
        await _query(PathfinderOperation.queryTrackCreditsGroupedModal, {
          'trackUri': 'spotify:track:$trackId',
          'contributorsLimit': 100,
          'contributorsOffset': 0,
        });
    return CreditsParser.parse(data);
  }

  /// "Go to song radio": gets the radio playlist id seeded by a track
  /// (spclient inspiredby-mix, the same API as the official desktop client).
  /// Returns null when the server hasn't generated a radio for the track.
  Future<String?> songRadioPlaylistId(String trackId) =>
      seedRadioPlaylistId('spotify:track:$trackId');

  /// "Go to artist radio": gets the radio playlist id seeded by an artist.
  /// The web player's artist page menu (xpui-routes-artist, string key
  /// contextmenu.go-to-artist-radio) uses the same seed_to_playlist API with a
  /// `spotify:artist:…` seed.
  Future<String?> artistRadioPlaylistId(String artistId) =>
      seedRadioPlaylistId('spotify:artist:$artistId');

  /// Gets a radio playlist seeded by any URI: takes the id of the first
  /// playlist URI in `mediaItems`, matching the web player's radio menu item
  /// (which opens `body.mediaItems[0].uri`).
  Future<String?> seedRadioPlaylistId(String seedUri) async {
    final res = await _client.get(
      Uri.parse(
        '${SpotifyEndpoints.defaultSpClientBase}/inspiredby-mix/v2/seed_to_playlist/'
        '$seedUri?response-format=json',
      ),
      headers: await _headers(),
    );
    if (res.statusCode == 404) return null;
    if (res.statusCode != 200) {
      throw http.ClientException(
        'seed_to_playlist HTTP ${res.statusCode}',
        res.request?.url,
      );
    }
    final items =
        (jsonDecode(utf8.decode(res.bodyBytes))
            as Map<String, dynamic>)['mediaItems'];
    if (items is! List) return null;
    for (final item in items.whereType<Map>()) {
      final uri = item['uri'] as String? ?? '';
      if (uri.startsWith('spotify:playlist:')) {
        return uri.substring('spotify:playlist:'.length);
      }
    }
    return null;
  }

  /// The home query needs an IANA time zone name; Dart only knows the UTC
  /// offset, so whole-hour offsets use `Etc/GMT∓N` (the sign is the reverse of
  /// the usual convention).
  static String _ianaTimeZone() {
    final offset = DateTime.now().timeZoneOffset;
    if (offset.inMinutes % 60 != 0 || offset == Duration.zero) return 'UTC';
    final hours = offset.inHours;
    return 'Etc/GMT${hours > 0 ? '-' : '+'}${hours.abs()}';
  }
}

/// Fills in the missing artist on discography items: only the identity fields
/// are needed.
rust.RustArtistDto _artistDto(SpotifyArtist a) => rust.RustArtistDto(
  id: a.id,
  name: a.name,
  uri: a.uri,
  images: const [],
  followers: null,
);

class _CacheEntry {
  /// `Map<String, dynamic>` on the Dart path, the matching DTO on the Rust
  /// path.
  final Future<Object?> future;
  final DateTime expiresAt;
  const _CacheEntry(this.future, this.expiresAt);
}
