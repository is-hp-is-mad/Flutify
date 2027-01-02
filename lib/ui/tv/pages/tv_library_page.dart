import 'dart:async';

import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../../core/utils/pinyin_sort.dart';
import '../../../l10n/l10n.dart';
import '../../../models/album.dart';
import '../../../models/app_preferences.dart';
import '../../../models/artist.dart';
import '../../../models/playlist.dart';
import '../../../providers/download_provider.dart';
import '../../../providers/library_provider.dart';
import '../../../providers/preferences_provider.dart';
import '../../navigation/app_routes.dart';
import '../tv_actions.dart';
import '../tv_controls.dart';
import '../tv_lists.dart';
import '../tv_menu.dart';
import '../tv_screen.dart';

enum _Part { all, playlists, artists, albums }

/// The library on a TV: everything kept, as a wall of covers.
class TvLibraryPage extends StatefulWidget {
  const TvLibraryPage({super.key});

  @override
  State<TvLibraryPage> createState() => _TvLibraryPageState();
}

class _TvLibraryPageState extends State<TvLibraryPage> {
  _Part _part = _Part.all;
  LibrarySort _unsavedSort = LibrarySort.recent;
  String _query = '';
  final GlobalKey<TvShelvesState> _grid = GlobalKey();

  Future<void> _create() async {
    final playlist = await TvActions.createPlaylist(context);
    if (playlist != null && mounted) AppRoutes.openPlaylist(context, playlist);
  }

  Future<void> _pickSort(LibrarySort now) async {
    final l10n = context.l10n;
    final picked = await showTvMenu<LibrarySort>(
      context,
      title: l10n.trackSortBy,
      items: [
        TvMenuItem(
          LibrarySort.recent,
          l10n.librarySortRecent,
          selected: now == LibrarySort.recent,
        ),
        TvMenuItem(
          LibrarySort.alphabetical,
          l10n.librarySortAlphabetical,
          selected: now == LibrarySort.alphabetical,
        ),
      ],
    );
    if (picked == null || !mounted) return;
    final prefs = context.read<PreferencesProvider?>();
    if (prefs == null) {
      setState(() => _unsavedSort = picked);
    } else {
      prefs.update(prefs.prefs.copyWith(librarySort: picked));
    }
    _grid.currentState?.toStart();
  }

  Future<void> _search() async {
    final query = await showTvTextPrompt(
      context,
      title: context.l10n.librarySearchHint,
      initial: _query,
    );
    if (query == null || !mounted) return;
    setState(() => _query = query);
    _grid.currentState?.toStart();
  }

  List<TvCard> _cards(
    BuildContext context,
    List<SpotifyPlaylist> playlists,
    List<SpotifyArtist> artists,
    List<SpotifyAlbum> albums,
    int liked,
    int downloads,
    LibrarySort sort,
  ) {
    final l10n = context.l10n;
    final library = context.read<LibraryProvider>();
    final withPlaylists = _part == _Part.all || _part == _Part.playlists;
    final pinned = [
      if (withPlaylists) ...[
        TvCard(
          title: l10n.likedSongs,
          subtitle: l10n.songCount(liked),
          icon: Icons.favorite_rounded,
          color: TvActions.likedColor,
          onOpen: () =>
              AppRoutes.openPlaylist(context, library.likedSongsPlaylist),
        ),
        TvCard(
          title: l10n.downloadedSongs,
          subtitle: l10n.songCount(downloads),
          icon: Icons.download_done_rounded,
          color: const Color(0xFF1F7A5C),
          onOpen: () => AppRoutes.openDownloads(context),
        ),
      ],
    ];
    final rest = [
      if (withPlaylists)
        for (final p in playlists) TvActions.playlist(context, p),
      if (_part == _Part.all || _part == _Part.artists)
        for (final a in artists) TvActions.artist(context, a),
      if (_part == _Part.all || _part == _Part.albums)
        for (final a in albums) TvActions.album(context, a),
    ];
    if (sort == LibrarySort.alphabetical) {
      rest.sort((a, b) => compareByPinyin(a.title, b.title));
    }
    final cards = [...pinned, ...rest];
    if (_query.isEmpty) return cards;
    final query = _query.toLowerCase();
    return [
      for (final card in cards)
        if (card.title.toLowerCase().contains(query) ||
            card.subtitle.toLowerCase().contains(query))
          card,
    ];
  }

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final playlists = context.select<LibraryProvider, List<SpotifyPlaylist>>(
      (l) => l.playlists,
    );
    final artists = context.select<LibraryProvider, List<SpotifyArtist>>(
      (l) => l.artists,
    );
    final albums = context.select<LibraryProvider, List<SpotifyAlbum>>(
      (l) => l.albums,
    );
    final liked = context.select<LibraryProvider, int>(
      (l) => l.likedTracks.length,
    );
    final error = context.select<LibraryProvider, String?>((l) => l.loadError);
    final loading = context.select<LibraryProvider, bool>((l) => l.isLoading);
    final downloads = context.select<DownloadProvider?, int>(
      (d) => d?.count ?? 0,
    );
    final sort =
        context.select<PreferencesProvider?, LibrarySort?>(
          (p) => p?.prefs.librarySort,
        ) ??
        _unsavedSort;
    final cards = _cards(
      context,
      playlists,
      artists,
      albums,
      liked,
      downloads,
      sort,
    );
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(20, TvMetrics.top, 20, 6),
          child: TvTabs(
            column: 1,
            tabs: [
              TvTab(l10n.filterAll, selected: _part == _Part.all),
              TvTab(l10n.filterPlaylists, selected: _part == _Part.playlists),
              TvTab(l10n.filterArtists, selected: _part == _Part.artists),
              TvTab(l10n.filterAlbums, selected: _part == _Part.albums),
              TvTab(
                sort == LibrarySort.recent
                    ? l10n.librarySortRecent
                    : l10n.librarySortAlphabetical,
              ),
              TvTab(
                _query.isEmpty ? '' : '“$_query”',
                icon: _query.isEmpty ? Icons.search_rounded : null,
              ),
              const TvTab('', icon: Icons.add_rounded),
              TvTab('', icon: Icons.refresh_rounded, busy: loading),
            ],
            onPressed: (i) {
              switch (i) {
                case 4:
                  unawaited(_pickSort(sort));
                case 5:
                  unawaited(_search());
                case 6:
                  unawaited(_create());
                case 7:
                  if (!loading) {
                    unawaited(context.read<LibraryProvider>().refresh());
                  }
                default:
                  setState(() => _part = _Part.values[i]);
                  _grid.currentState?.toStart();
              }
            },
          ),
        ),
        if (error != null)
          Padding(
            padding: const EdgeInsets.fromLTRB(20, 0, 20, 6),
            child: Text(
              error,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                fontSize: 15,
                color: Theme.of(context).colorScheme.error,
              ),
            ),
          ),
        Expanded(
          child: cards.isEmpty
              ? loading
                    ? const TvMessage.loading()
                    : TvMessage(
                        icon: Icons.library_music_outlined,
                        title: l10n.libraryEmptyTitle,
                        message: l10n.libraryEmptyMessage,
                      )
              : LayoutBuilder(
                  builder: (context, box) => TvShelves(
                    key: _grid,
                    row: 1,
                    grid: true,
                    shelves: TvShelf.grid(
                      cards,
                      across: TvShelves.across(box.maxWidth),
                    ),
                    padding: const EdgeInsets.fromLTRB(
                      20,
                      8,
                      20,
                      TvMetrics.bottom,
                    ),
                  ),
                ),
        ),
      ],
    );
  }
}
