import 'dart:ui';

import '../../models/album.dart';
import '../../models/artist.dart';
import '../../models/catalog_page.dart';
import '../../models/category.dart';
import '../../models/home_feed.dart';
import '../../models/playlist.dart';
import '../../models/podcast.dart';
import '../../models/track.dart';
import '../../src/rust/api/pathfinder.dart' as rust;
import '../rust_backend_bridge.dart';
import 'pathfinder_parsers.dart';

/// Rust Pathfinder parse results (`api/pathfinder.rs`) → in-memory models.
abstract final class RustPathfinderDto {
  static HomeFeed homeFeed(rust.RustHomeFeedDto dto) => HomeFeed(
    greeting: dto.greeting,
    chips: [for (final c in dto.chips) _chip(c)],
    shortcuts: [for (final i in dto.shortcuts) ?_item(i)],
    sections: [for (final s in dto.sections) ?homeSection(s)],
  );

  static HomeChip _chip(rust.RustHomeChipDto dto) => HomeChip(
    id: dto.id,
    label: dto.label,
    subChips: [for (final c in dto.subChips) _chip(c)],
  );

  static HomeSection? homeSection(rust.RustHomeSectionDto dto) {
    if (dto.kind < 0 || dto.kind >= HomeSectionKind.values.length) return null;
    return HomeSection(
      uri: dto.uri,
      kind: HomeSectionKind.values[dto.kind],
      title: dto.title,
      subtitle: dto.subtitle,
      headerArtist: dto.headerArtist == null
          ? null
          : RustBackendBridge.artistFromDto(dto.headerArtist!),
      items: [for (final i in dto.items) ?_item(i)],
      totalCount: dto.totalCount,
    );
  }

  static HomeItem? _item(rust.RustHomeItemDto dto) {
    if (dto.kind < 0 || dto.kind >= HomeItemKind.values.length) return null;
    return HomeItem(
      kind: HomeItemKind.values[dto.kind],
      uri: dto.uri,
      title: dto.title,
      subtitle: dto.subtitle,
      images: [for (final i in dto.images) RustBackendBridge.imageFromDto(i)],
      reason: dto.reason,
      reasonArtist: dto.reasonArtist == null
          ? null
          : RustBackendBridge.artistFromDto(dto.reasonArtist!),
      playlist: dto.playlist == null
          ? null
          : RustBackendBridge.playlistSummaryFromDto(dto.playlist!),
      album: dto.album == null
          ? null
          : RustBackendBridge.albumFromDto(dto.album!),
      artist: dto.artist == null
          ? null
          : RustBackendBridge.artistFromDto(dto.artist!),
      parentUri: dto.parentUri,
    );
  }

  /// Default color matches Dart `PathfinderParsers.categories`.
  static SpotifyCategory category(rust.RustCategoryDto dto) => SpotifyCategory(
    id: dto.id,
    name: dto.name,
    iconUrl: dto.iconUrl,
    color:
        PathfinderParsers.hexColor(
          dto.colorHex.isEmpty ? null : dto.colorHex,
        ) ??
        const Color(0xFF1DB954),
  );

  static CatalogPage<SpotifyTrack> trackPage(
    rust.RustTrackCatalogPageDto dto,
  ) => CatalogPage(
    items: List.unmodifiable([
      for (final t in dto.items) RustBackendBridge.trackFromDto(t),
    ]),
    offset: dto.offset,
    total: dto.total,
    nextOffset: dto.nextOffset,
  );

  static CatalogPage<SpotifyArtist> artistPage(
    rust.RustArtistCatalogPageDto dto,
  ) => CatalogPage(
    items: List.unmodifiable([
      for (final a in dto.items) RustBackendBridge.artistFromDto(a),
    ]),
    offset: dto.offset,
    total: dto.total,
    nextOffset: dto.nextOffset,
  );

  static CatalogPage<SpotifyPlaylist> playlistPage(
    rust.RustPlaylistCatalogPageDto dto,
  ) => CatalogPage(
    items: List.unmodifiable([
      for (final p in dto.items) RustBackendBridge.playlistSummaryFromDto(p),
    ]),
    offset: dto.offset,
    total: dto.total,
    nextOffset: dto.nextOffset,
  );

  static CatalogPage<SpotifyAlbum> albumPage(
    rust.RustAlbumCatalogPageDto dto,
  ) => CatalogPage(
    items: List.unmodifiable([
      for (final a in dto.items) RustBackendBridge.albumFromDto(a),
    ]),
    offset: dto.offset,
    total: dto.total,
    nextOffset: dto.nextOffset,
  );

  static CatalogPage<PodcastShow> podcastPage(
    rust.RustPodcastCatalogPageDto dto,
  ) => CatalogPage(
    items: List.unmodifiable([
      for (final p in dto.items)
        PodcastShow(
          id: p.id,
          uri: p.uri,
          name: p.name,
          publisher: p.publisher,
          images: [for (final i in p.images) RustBackendBridge.imageFromDto(i)],
        ),
    ]),
    offset: dto.offset,
    total: dto.total,
    nextOffset: dto.nextOffset,
  );

  static SearchPage searchPage(rust.RustSearchPageDto dto) => SearchPage(
    tracks: trackPage(dto.tracks),
    artists: artistPage(dto.artists),
    playlists: playlistPage(dto.playlists),
    podcasts: podcastPage(dto.podcasts),
  );

  /// Album info + first screen of tracks; null when the album is missing (same
  /// as `PathfinderParsers.albumPage`).
  static ({SpotifyAlbum album, List<SpotifyTrack> tracks})? album(
    rust.RustAlbumQueryDto dto,
  ) {
    final album = dto.album;
    if (album == null) return null;
    return (
      album: RustBackendBridge.albumFromDto(album),
      tracks: [for (final t in dto.tracks) RustBackendBridge.trackFromDto(t)],
    );
  }

  /// One page of album tracks; throws [FormatException] when page parsing fails
  /// (same as `PathfinderParsers.albumTracksPage`).
  static CatalogPage<SpotifyTrack> albumTracks(
    rust.RustAlbumQueryDto dto,
    int offset,
  ) {
    final error = dto.pageError;
    if (error != null) {
      throw FormatException(error.replaceFirst(RegExp(r'^format:'), ''));
    }
    return CatalogPage(
      items: List.unmodifiable([
        for (final t in dto.tracks) RustBackendBridge.trackFromDto(t),
      ]),
      offset: offset,
      total: dto.total,
      nextOffset: dto.nextOffset,
    );
  }

  static ({SpotifyArtist artist, List<SpotifyTrack> topTracks})? artist(
    rust.RustArtistOverviewDto? dto,
  ) {
    if (dto == null) return null;
    return (
      artist: RustBackendBridge.artistFromDto(dto.artist),
      topTracks: [
        for (final t in dto.topTracks) RustBackendBridge.trackFromDto(t),
      ],
    );
  }

  static ({List<SpotifyTrack> items, int totalCount}) libraryTracks(
    rust.RustLibraryTracksPageDto dto,
  ) => (
    items: [
      for (final i in dto.items)
        RustBackendBridge.trackFromDto(
          i.track,
        ).copyWith(addedAt: SpotifyTrack.parseAddedAt(i.addedAtIso)),
    ],
    totalCount: dto.totalCount,
  );
}
