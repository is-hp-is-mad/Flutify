import 'package:flutter/widgets.dart';

import '../../../core/utils/pinyin_sort.dart';
import '../../../l10n/app_localizations.dart';
import '../../../models/app_preferences.dart';
import '../../../providers/download_provider.dart';
import '../../../providers/library_provider.dart';
import '../../navigation/app_routes.dart';

/// Filter type of the library sidebar.
enum LibraryKind { playlist, album, artist }

/// View model for one row in the library sidebar (playlists / albums / artists
/// presented uniformly).
class LibrarySidebarEntry {
  final String id;
  final String uri;
  final LibraryKind kind;
  final String title;
  final String subtitle;
  final String imageUrl;
  final bool pinned;
  final bool isLikedSongs;
  final void Function(BuildContext context) open;

  const LibrarySidebarEntry({
    required this.id,
    required this.uri,
    required this.kind,
    required this.title,
    required this.subtitle,
    required this.imageUrl,
    required this.open,
    this.pinned = false,
    this.isLikedSongs = false,
  });

  bool get circular => kind == LibraryKind.artist;

  /// Builds entries from library data.
  ///
  /// Rules (matching Spotify desktop):
  /// - "Liked Songs" is always pinned to the top, appears only under the "All /
  ///   Playlists" filters, and is unaffected by sorting (only by search
  ///   filtering);
  /// - Recently added: keeps each type's original order in the library (newest
  ///   first), with types ordered playlists → albums → artists;
  /// - Alphabetical: sorts non-pinned entries by title (Chinese by pinyin);
  /// - Search: title or subtitle contains the query (case-insensitive).
  static List<LibrarySidebarEntry> build({
    required LibraryProvider library,
    required AppLocalizations l10n,
    required LibraryKind? filter,
    required LibrarySort sort,
    required String query,
    int downloadCount = 0,
  }) {
    final entries = <LibrarySidebarEntry>[];
    final showPlaylists = filter == null || filter == LibraryKind.playlist;

    if (showPlaylists) {
      entries.add(
        LibrarySidebarEntry(
          id: LibraryProvider.likedSongsId,
          uri: LibraryProvider.likedSongsUri,
          kind: LibraryKind.playlist,
          title: l10n.likedSongs,
          subtitle: l10n.subtitleJoin(
            l10n.typePlaylist,
            l10n.songCount(library.likedTracks.length),
          ),
          imageUrl: '',
          pinned: true,
          isLikedSongs: true,
          open: (context) =>
              AppRoutes.openPlaylist(context, library.likedSongsPlaylist),
        ),
      );
      entries.add(
        LibrarySidebarEntry(
          id: DownloadProvider.collectionUri,
          uri: DownloadProvider.collectionUri,
          kind: LibraryKind.playlist,
          title: l10n.downloadedSongs,
          subtitle: l10n.subtitleJoin(
            l10n.songCount(downloadCount),
            l10n.downloadsOnlyShort,
          ),
          imageUrl: '',
          pinned: true,
          open: AppRoutes.openDownloads,
        ),
      );
      for (final p in library.playlists) {
        entries.add(
          LibrarySidebarEntry(
            id: p.id,
            uri: p.uri,
            kind: LibraryKind.playlist,
            title: p.name,
            subtitle: l10n.subtitleJoin(l10n.typePlaylist, p.ownerName),
            imageUrl: p.coverUrl,
            open: (context) => AppRoutes.openPlaylist(context, p),
          ),
        );
      }
    }
    if (filter == null || filter == LibraryKind.album) {
      for (final a in library.albums) {
        entries.add(
          LibrarySidebarEntry(
            id: a.id,
            uri: a.uri,
            kind: LibraryKind.album,
            title: a.name,
            subtitle: l10n.subtitleJoin(l10n.typeAlbum, a.artistNames),
            imageUrl: a.coverUrl,
            open: (context) => AppRoutes.openAlbum(context, a),
          ),
        );
      }
    }
    if (filter == null || filter == LibraryKind.artist) {
      for (final a in library.artists) {
        entries.add(
          LibrarySidebarEntry(
            id: a.id,
            uri: a.uri,
            kind: LibraryKind.artist,
            title: a.name,
            subtitle: l10n.typeArtist,
            imageUrl: a.avatarUrl,
            open: (context) => AppRoutes.openArtist(context, a),
          ),
        );
      }
    }

    final q = query.trim().toLowerCase();
    var result = q.isEmpty
        ? entries
        : entries
              .where(
                (e) =>
                    e.title.toLowerCase().contains(q) ||
                    e.subtitle.toLowerCase().contains(q),
              )
              .toList();

    if (sort == LibrarySort.alphabetical) {
      final pinned = result.where((e) => e.pinned);
      final rest = result.where((e) => !e.pinned).toList()
        ..sort((a, b) => compareByPinyin(a.title, b.title));
      result = [...pinned, ...rest];
    }
    return result;
  }
}
