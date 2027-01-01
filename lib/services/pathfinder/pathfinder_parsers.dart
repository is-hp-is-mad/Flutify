import 'package:flutter/material.dart';

import '../../models/album.dart';
import '../../models/artist.dart';
import '../../models/artist_overview.dart';
import '../../models/catalog_page.dart';
import '../../models/category.dart';
import '../../models/image.dart';
import '../../models/playlist.dart';
import '../../models/podcast.dart';
import '../../models/track.dart';
import '../library/playlist_cover.dart';

/// Converts responses from the desktop client's internal APIs (Pathfinder
/// GraphQL / spclient playlist v2) into app data models.
///
/// Response shapes are set by the server's query documents and may change
/// between versions, so every field is read leniently as possibly missing; a
/// single item that fails to parse is just skipped.
class PathfinderParsers {
  PathfinderParsers._();

  // ---------------------------------------------------------------------------
  // Common
  // ---------------------------------------------------------------------------

  /// `spotify:track:xxx` → `xxx`.
  static String idFromUri(String uri) =>
      uri.isEmpty ? '' : uri.substring(uri.lastIndexOf(':') + 1);

  /// Image sources: [{url, width|maxWidth, height|maxHeight, size?}], sorted by
  /// width from largest to smallest (models use the first as the cover).
  /// When some APIs omit numeric sizes, sorting falls back to Spotify image
  /// size identifiers or CDN hash prefixes, so 64/300px thumbnails don't end up
  /// first.
  static List<SpotifyImage> images(Object? sources) {
    final list = <SpotifyImage>[];
    for (final s in _list(sources)) {
      final m = _map(s);
      final url = m?['url'];
      if (url is! String || url.isEmpty) continue;
      final w =
          _int(m!['width']) ??
          _int(m['maxWidth']) ??
          _inferredImageWidth(url, m['size']);
      list.add(
        SpotifyImage(
          url: url,
          width: w,
          height: _int(m['height']) ?? _int(m['maxHeight']) ?? w,
        ),
      );
    }
    list.sort((a, b) => (b.width ?? 0).compareTo(a.width ?? 0));
    return list;
  }

  static int? _inferredImageWidth(String url, Object? sizeLabel) {
    switch (sizeLabel) {
      case 'XLARGE':
      case 'xlarge':
        return 640;
      case 'LARGE':
      case 'large':
      case 'DEFAULT':
      case 'default':
        return 300;
      case 'SMALL':
      case 'small':
        return 64;
    }
    if (url.contains('ab67616d0000b273')) return 640;
    if (url.contains('ab67616d00001e02')) return 300;
    if (url.contains('ab67616d00004851')) return 64;
    return null;
  }

  /// Unwraps `{__typename: XxxResponseWrapper | XxxWrapper, data: {...}}`;
  /// non-wrapper objects are returned as is.
  static Map<String, dynamic>? unwrap(Object? value) {
    final m = _map(value);
    if (m == null) return null;
    final typename = m['__typename'];
    if (typename is String && typename.endsWith('Wrapper')) {
      return _map(m['data']);
    }
    return m;
  }

  /// Also unwraps items like `{data: {...}}` that wrap a single data layer
  /// without a `*Wrapper` type name (artist page featuringV2 / discoveredOnV2
  /// items and playlist ownerV2 all have this shape).
  static Map<String, dynamic>? unwrapData(Object? value) {
    final m = unwrap(value);
    if (m == null) return null;
    final data = m['data'];
    if (!m.containsKey('uri') && data is Map) return _map(data);
    return m;
  }

  // ---------------------------------------------------------------------------
  // Entities
  // ---------------------------------------------------------------------------

  /// Artist (minimal: profile.name + uri, optionally visuals.avatarImage and
  /// stats).
  static SpotifyArtist? artist(Object? value) {
    final m = unwrap(value);
    final uri = m?['uri'];
    if (m == null || uri is! String) return null;
    final profile = _map(m['profile']);
    return SpotifyArtist(
      id: m['id'] as String? ?? idFromUri(uri),
      name: profile?['name'] as String? ?? '',
      uri: uri,
      images: images(_map(_map(m['visuals'])?['avatarImage'])?['sources']),
      followers: _int(_map(m['stats'])?['followers']),
    );
  }

  static List<SpotifyArtist> _artists(Object? page) => _list(
    _map(page)?['items'],
  ).map(artist).whereType<SpotifyArtist>().toList();

  /// Track (shared by decorateContextTracks / search / album tracks / artist
  /// top tracks). [album] is for album pages: album track responses have no
  /// albumOfTrack, so the caller fills it in.
  static SpotifyTrack? track(Object? value, {SpotifyAlbum? album}) {
    final m = unwrap(value);
    final uri = m?['uri'];
    if (m == null || uri is! String || !uri.startsWith('spotify:track:')) {
      return null;
    }
    final albumOfTrack = _map(m['albumOfTrack']);
    return SpotifyTrack(
      id: m['id'] as String? ?? idFromUri(uri),
      name: m['name'] as String? ?? '',
      uri: uri,
      artists: _artists(m['artists']),
      album: album ?? (albumOfTrack == null ? null : _albumRef(albumOfTrack)),
      durationMs: _int(_map(m['duration'])?['totalMilliseconds']) ?? 0,
      explicit: _map(m['contentRating'])?['label'] == 'EXPLICIT',
      isPlayable: _map(m['playability'])?['playable'] as bool? ?? true,
    );
  }

  /// `{track: {...}}` / `{item: {...}}` / a bare Track in a track list.
  static SpotifyTrack? trackItem(Object? item, {SpotifyAlbum? album}) {
    final m = _map(item);
    if (m == null) return null;
    return track(m['track'] ?? m['item'] ?? m, album: album);
  }

  /// Reference to the track's album (name and cover only).
  static SpotifyAlbum _albumRef(Map<String, dynamic> m) {
    final uri = m['uri'] as String? ?? '';
    return SpotifyAlbum(
      id: m['id'] as String? ?? idFromUri(uri),
      name: m['name'] as String? ?? '',
      uri: uri,
      images: images(_map(m['coverArt'])?['sources']),
      artists: _artists(m['artists']),
    );
  }

  /// Album (shared by getAlbum's albumUnion, search results and discography
  /// releases).
  static SpotifyAlbum? album(
    Object? value, {
    List<SpotifyArtist>? fallbackArtists,
  }) {
    final m = unwrap(value);
    final uri = m?['uri'];
    if (m == null || uri is! String || !uri.startsWith('spotify:album:')) {
      return null;
    }
    final date = _map(m['date']);
    final iso = date?['isoString'] as String?;
    final artists = _artists(m['artists']);
    return SpotifyAlbum(
      id: m['id'] as String? ?? idFromUri(uri),
      name: m['name'] as String? ?? '',
      uri: uri,
      albumType: (m['type'] as String? ?? 'album').toLowerCase(),
      releaseDate: iso != null && iso.length >= 10
          ? iso.substring(0, 10)
          : '${date?['year'] ?? ''}',
      totalTracks:
          _int(_map(m['tracksV2'])?['totalCount']) ??
          _int(_map(m['tracks'])?['totalCount']) ??
          0,
      images: images(_map(m['coverArt'])?['sources']),
      artists: artists.isEmpty ? (fallbackArtists ?? const []) : artists,
    );
  }

  /// Playlist (home cards, search results).
  static SpotifyPlaylist? playlist(Object? value) {
    final m = unwrapData(value);
    final uri = m?['uri'];
    if (m == null || uri is! String || !uri.startsWith('spotify:playlist:')) {
      return null;
    }
    final imageItems = _list(_map(m['images'])?['items']);
    final owner = unwrapData(m['ownerV2']);
    return SpotifyPlaylist(
      id: idFromUri(uri),
      name: m['name'] as String? ?? '',
      uri: uri,
      description: stripHtml(m['description'] as String? ?? ''),
      ownerName: owner?['name'] as String? ?? 'Spotify',
      images: imageItems.isEmpty
          ? const []
          : images(_map(imageItems.first)?['sources']),
      totalTracks: _int(_map(m['content'])?['totalCount']) ?? 0,
    );
  }

  // ---------------------------------------------------------------------------
  // Pages
  // ---------------------------------------------------------------------------

  /// browseAll: category cards (title, cover, background color). The id is
  /// `spotify:page:*`.
  static List<SpotifyCategory> categories(Map<String, dynamic> data) {
    final result = <SpotifyCategory>[];
    for (final section in _list(
      _map(_map(data['browseStart'])?['sections'])?['items'],
    )) {
      for (final item in _list(
        _map(_map(section)?['sectionItems'])?['items'],
      )) {
        final m = _map(item);
        final card = _map(
          _map(unwrap(m?['content']))?['data'],
        )?['cardRepresentation'];
        final cardMap = _map(card);
        if (m == null || cardMap == null) continue;
        final artwork = images(_map(cardMap['artwork'])?['sources']);
        result.add(
          SpotifyCategory(
            id: m['uri'] as String? ?? '',
            name: _map(cardMap['title'])?['transformedLabel'] as String? ?? '',
            iconUrl: artwork.isEmpty ? '' : artwork.first.url,
            color:
                hexColor(_map(cardMap['backgroundColor'])?['hex'] as String?) ??
                const Color(0xFF1DB954),
          ),
        );
      }
    }
    return result;
  }

  /// searchDesktop: tracks, artists, playlists.
  static ({
    List<SpotifyTrack> tracks,
    List<SpotifyArtist> artists,
    List<SpotifyPlaylist> playlists,
  })
  search(Map<String, dynamic> data) {
    final s = _map(data['searchV2']);
    return (
      tracks: _list(
        _map(s?['tracksV2'])?['items'],
      ).map((i) => trackItem(i)).whereType<SpotifyTrack>().toList(),
      artists: _list(
        _map(s?['artists'])?['items'],
      ).map(artist).whereType<SpotifyArtist>().toList(),
      playlists: _list(
        _map(s?['playlists'])?['items'],
      ).map(playlist).whereType<SpotifyPlaylist>().toList(),
    );
  }

  /// Paginated counterpart to the legacy preview parser. A missing collection
  /// is a protocol error, not a successful empty/end-of-list response.
  static SearchPage searchPage(
    Map<String, dynamic> data, {
    int offset = 0,
    int limit = 20,
  }) {
    final search = _map(data['searchV2']);
    if (search == null) throw const FormatException('Missing search results');
    return SearchPage(
      tracks: _catalogPage(
        search['tracksV2'],
        (item) => trackItem(item),
        offset: offset,
        limit: limit,
      ),
      artists: _catalogPage(
        search['artists'],
        artist,
        offset: offset,
        limit: limit,
      ),
      playlists: _catalogPage(
        search['playlists'],
        playlist,
        offset: offset,
        limit: limit,
      ),
      podcasts: search['podcasts'] == null
          ? CatalogPage<PodcastShow>(items: const [], offset: offset)
          : _catalogPage(
              search['podcasts'],
              podcast,
              offset: offset,
              limit: limit,
            ),
    );
  }

  /// Podcast show wrapper (`PodcastResponseWrapper` -> `Podcast`).
  static PodcastShow? podcast(Object? item) {
    final m = unwrapData(item);
    if (m == null) return null;
    final uri = m['uri']?.toString() ?? '';
    if (!uri.startsWith('spotify:show:')) return null;
    final publisher = _map(m['publisher'])?['name']?.toString() ?? '';
    return PodcastShow(
      id: idFromUri(uri),
      uri: uri,
      name: m['name']?.toString() ?? '',
      publisher: publisher,
      images: images(_map(m['coverArt'])?['sources']),
    );
  }

  static CatalogPage<T> _catalogPage<T>(
    Object? value,
    T? Function(Object?) parse, {
    required int offset,
    required int limit,
  }) {
    final page = _map(value);
    if (page == null || page['items'] is! List) {
      throw const FormatException('Missing catalog items');
    }
    final rawItems = _list(page['items']);
    final paging = _map(page['pagingInfo']) ?? _map(page['pageInfo']);
    final total = _int(page['totalCount']);
    final next = _int(paging?['nextOffset']);
    if (total != null && total < 0 || next != null && next < 0) {
      throw const FormatException('Invalid catalog pagination');
    }
    return CatalogPage<T>.fromSlice(
      items: rawItems.map(parse).whereType<T>().toList(),
      offset: offset,
      limit: limit,
      rawCount: rawItems.length,
      total: total,
      nextOffset: next,
      hasNextPage: paging?['hasNextPage'] is bool
          ? paging!['hasNextPage'] as bool
          : null,
    );
  }

  /// getAlbum: album info and tracks (tracks get the album filled in so the
  /// cover is available).
  static ({SpotifyAlbum album, List<SpotifyTrack> tracks})? albumPage(
    Map<String, dynamic> data,
  ) {
    final union = _map(data['albumUnion']);
    final parsed = album(union);
    if (parsed == null) return null;
    final tracks = _list(_map(union!['tracksV2'])?['items'])
        .map((i) => trackItem(i, album: parsed))
        .whereType<SpotifyTrack>()
        .toList();
    return (album: parsed, tracks: tracks);
  }

  static CatalogPage<SpotifyTrack> albumTracksPage(
    Map<String, dynamic> data, {
    int offset = 0,
    int limit = 50,
  }) {
    final union = _map(data['albumUnion']);
    final parsedAlbum = album(union);
    if (parsedAlbum == null) throw const FormatException('Missing album');
    return _catalogPage(
      union!['tracksV2'],
      (item) => trackItem(item, album: parsedAlbum),
      offset: offset,
      limit: limit,
    );
  }

  /// queryArtistOverview: artist info and top tracks.
  static ({SpotifyArtist artist, List<SpotifyTrack> topTracks})? artistPage(
    Map<String, dynamic> data,
  ) {
    final union = _map(data['artistUnion']);
    final parsed = artist(union);
    if (parsed == null) return null;
    final topTracks = _list(
      _map(_map(union!['discography'])?['topTracks'])?['items'],
    ).map((i) => trackItem(i)).whereType<SpotifyTrack>().toList();
    return (artist: parsed, topTracks: topTracks);
  }

  /// The remaining artist page sections in queryArtistOverview: header image,
  /// bio, monthly listeners, latest release, albums / singles, similar
  /// artists, plus two playlist sections, "Featuring xx" (featuringV2) and
  /// "Discovered on" (discoveredOnV2).
  /// Missing fields are left empty and the corresponding section isn't shown.
  static ArtistOverview artistOverview(Map<String, dynamic> data) {
    final union = _map(data['artistUnion']);
    final parsed = artist(union);
    final fallback = parsed == null ? null : [parsed];
    final discography = _map(union?['discography']);
    final stats = _map(union?['stats']);
    final related = _map(union?['relatedContent']);
    List<SpotifyAlbum> releases(Object? group) => _list(_map(group)?['items'])
        .map((i) {
          final items = _list(_map(_map(i)?['releases'])?['items']);
          return items.isEmpty
              ? null
              : album(items.first, fallbackArtists: fallback);
        })
        .whereType<SpotifyAlbum>()
        .toList();
    return ArtistOverview(
      headerImages: images(
        _map(_map(union?['visuals'])?['headerImage'])?['sources'],
      ),
      biography: stripHtml(
        _map(_map(union?['profile'])?['biography'])?['text'] as String? ?? '',
      ),
      monthlyListeners: _int(stats?['monthlyListeners']),
      latestRelease: album(discography?['latest'], fallbackArtists: fallback),
      albums: releases(discography?['albums']),
      singles: releases(discography?['singles']),
      relatedArtists: _artists(related?['relatedArtists']),
      featuringPlaylists: _playlists(related?['featuringV2']),
      discoveredOnPlaylists: _playlists(related?['discoveredOnV2']),
    );
  }

  /// Playlist sections on the artist page. The web player
  /// (xpui-routes-artist) keeps only items with `__typename == "Playlist"`;
  /// here [playlist] only accepts `spotify:playlist:` URIs, with the same
  /// effect.
  static List<SpotifyPlaylist> _playlists(Object? page) {
    final seen = <String>{};
    return _list(_map(page)?['items'])
        .map(playlist)
        .whereType<SpotifyPlaylist>()
        .where((p) => seen.add(p.id))
        .toList();
  }

  /// queryArtistDiscographyAll: takes the first version from each item's
  /// releases.
  static List<SpotifyAlbum> discography(
    Map<String, dynamic> data, {
    SpotifyArtist? artist,
  }) {
    final all = _map(_map(_map(data['artistUnion'])?['discography'])?['all']);
    return _list(all?['items'])
        .map((i) {
          final releases = _list(_map(_map(i)?['releases'])?['items']);
          return releases.isEmpty
              ? null
              : album(
                  releases.first,
                  fallbackArtists: artist == null ? null : [artist],
                );
        })
        .whereType<SpotifyAlbum>()
        .toList();
  }

  static CatalogPage<SpotifyAlbum> discographyPage(
    Map<String, dynamic> data, {
    SpotifyArtist? artist,
    int offset = 0,
    int limit = 20,
  }) {
    final all = _map(_map(_map(data['artistUnion'])?['discography'])?['all']);
    return _catalogPage(
      all,
      (item) {
        final releases = _list(_map(_map(item)?['releases'])?['items']);
        return releases.isEmpty
            ? null
            : album(
                releases.first,
                fallbackArtists: artist == null ? null : [artist],
              );
      },
      offset: offset,
      limit: limit,
    );
  }

  /// spclient `playlist/v2/playlist/{id}` (JSON): metadata, track URI list and
  /// each track's added time.
  ///
  /// The item's `attributes.timestamp` is the added time (milliseconds, string
  /// or number); generated playlists (daylist etc.) don't have it.
  static ({
    SpotifyPlaylist playlist,
    List<String> trackUris,
    Map<String, DateTime> addedAt,
  })?
  playlistV2(String id, Map<String, dynamic> json) {
    final attributes = _map(json['attributes']);
    if (attributes == null) return null;
    final owner = json['ownerUsername'] as String? ?? '';
    final uris = <String>[];
    final addedAt = <String, DateTime>{};
    for (final raw in _list(_map(json['contents'])?['items'])) {
      final item = _map(raw);
      final uri = item?['uri'];
      if (uri is! String || !uri.startsWith('spotify:track:')) continue;
      uris.add(uri);
      final time = _timestampMs(_map(item?['attributes'])?['timestamp']);
      // Keep the earliest occurrence when a track appears more than once
      if (time != null) addedAt.putIfAbsent(uri, () => time);
    }
    return (
      playlist: SpotifyPlaylist(
        id: id,
        name: attributes['name'] as String? ?? '',
        uri: 'spotify:playlist:$id',
        description: stripHtml(attributes['description'] as String? ?? ''),
        ownerName: owner.isEmpty || owner == 'spotify' ? 'Spotify' : owner,
        images: PlaylistCover.fromAttributes(attributes),
        totalTracks: _int(json['length']) ?? uris.length,
      ),
      trackUris: uris,
      addedAt: addedAt,
    );
  }

  /// Millisecond timestamp (string or number); unreasonable values (≤ 0) count
  /// as missing.
  static DateTime? _timestampMs(Object? value) {
    final ms = switch (value) {
      final int v => v,
      final String v => int.tryParse(v),
      _ => null,
    };
    return ms == null || ms <= 0
        ? null
        : DateTime.fromMillisecondsSinceEpoch(ms);
  }

  /// decorateContextTracks: tracks completed in batches by URI.
  static List<SpotifyTrack> decoratedTracks(Map<String, dynamic> data) => _list(
    data['tracks'],
  ).map((t) => track(t)).whereType<SpotifyTrack>().toList();

  /// fetchLibraryTracks: one page of "Liked Songs" from open.spotify.com.
  static ({List<SpotifyTrack> items, int totalCount}) libraryTracksPage(
    Map<String, dynamic> data,
  ) {
    final page = _map(_map(_map(data['me'])?['library'])?['tracks']);
    if (page == null) return (items: const <SpotifyTrack>[], totalCount: 0);
    final total = _int(page['totalCount']) ?? 0;
    final items = <SpotifyTrack>[];
    for (final raw in _list(page['items'])) {
      final item = _map(raw);
      if (item == null) continue;
      final trackWrapper = _map(item['track']);
      if (trackWrapper == null) continue;
      final inner = _map(trackWrapper['data']) ?? trackWrapper;
      final uri = inner['uri'] as String? ?? trackWrapper['_uri'] as String?;
      final normalized = uri != null && inner['uri'] == null
          ? {...inner, 'uri': uri}
          : inner;
      final parsed = track(normalized);
      if (parsed == null) continue;
      final addedRaw = _map(item['addedAt'])?['isoString'] ?? item['addedAt'];
      items.add(parsed.copyWith(addedAt: SpotifyTrack.parseAddedAt(addedRaw)));
    }
    return (items: items, totalCount: total);
  }

  // ---------------------------------------------------------------------------
  // Utilities
  // ---------------------------------------------------------------------------

  /// Playlist descriptions often contain `<a href=...>` links; strip the tags
  /// and decode common entities before display.
  static String stripHtml(String text) => text
      .replaceAll(RegExp(r'<[^>]*>'), '')
      .replaceAll('&amp;', '&')
      .replaceAll('&quot;', '"')
      .replaceAll('&#x27;', "'")
      .replaceAll('&#39;', "'")
      .trim();

  /// `#dc148c` → Color.
  static Color? hexColor(String? hex) {
    if (hex == null) return null;
    final clean = hex.replaceFirst('#', '');
    final value = int.tryParse(
      clean.length == 6 ? 'FF$clean' : clean,
      radix: 16,
    );
    return value == null ? null : Color(value);
  }

  static Map<String, dynamic>? _map(Object? v) =>
      v is Map<String, dynamic> ? v : null;
  static List<Object?> _list(Object? v) => v is List ? v : const [];
  static int? _int(Object? v) =>
      v is num ? v.toInt() : (v is String ? int.tryParse(v) : null);
}
