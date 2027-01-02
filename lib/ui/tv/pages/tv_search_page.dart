import 'dart:async';

import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../../l10n/l10n.dart';
import '../../../l10n/model_labels.dart';
import '../../../models/album.dart';
import '../../../models/artist.dart';
import '../../../models/category.dart';
import '../../../models/playback_context.dart';
import '../../../models/playlist.dart';
import '../../../models/podcast.dart';
import '../../../models/share_target.dart';
import '../../../models/track.dart';
import '../../../models/watch_feed.dart';
import '../../../providers/playback_provider.dart';
import '../../../providers/spotify_provider.dart';
import '../../../services/spotify_api_service.dart';
import '../../navigation/app_routes.dart';
import '../../screens/auth/login_screen.dart';
import '../tv_actions.dart';
import '../tv_collection.dart';
import '../tv_controls.dart';
import '../tv_lists.dart';
import '../tv_menu.dart';
import '../tv_screen.dart';
import 'tv_player_page.dart';
import 'tv_watch_feed_page.dart';

enum _Part { all, songs, artists, playlists, podcasts }

/// Search on a TV: a field on top, and below it what was found, or what was
/// looked for before and the categories.
class TvSearchPage extends StatefulWidget {
  const TvSearchPage({super.key});

  @override
  State<TvSearchPage> createState() => _TvSearchPageState();
}

class _TvSearchPageState extends State<TvSearchPage> {
  final TextEditingController _text = TextEditingController();
  _Part _part = _Part.all;

  String get _query => _text.text.trim();

  @override
  void initState() {
    super.initState();
    _text.text = context.read<SpotifyProvider>().searchQuery;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) {
        unawaited(context.read<SpotifyProvider>().loadDiscoverShelf());
      }
    });
  }

  @override
  void dispose() {
    _text.dispose();
    super.dispose();
  }

  void _search(String query) {
    context.read<SpotifyProvider>().performSearch(query);
    setState(() {});
  }

  void _setQuery(String query) {
    _text.text = query;
    _search(query);
  }

  void _commit() =>
      context.read<SpotifyProvider>().commitRecentSearch(_text.text);

  void _submit(String query) {
    _commit();
    unawaited(_openLink(query));
  }

  /// A pasted link opens what it leads to.
  Future<void> _openLink(String raw) async {
    final link = SpotifyLink.parse(raw);
    if (link == null) return;
    switch (link.kind) {
      case ShareKind.track:
        final playback = context.read<PlaybackProvider>();
        final track = await context.read<SpotifyProvider>().resolveTrackByUri(
          link.uri,
        );
        if (!mounted || track == null) return;
        unawaited(
          playback.playTrack(
            track,
            context: PlaybackContext.track(track.name, uri: track.uri),
          ),
        );
        TvPlayerPage.open(context);
      case ShareKind.album:
        AppRoutes.openAlbum(context, SpotifyAlbum(id: link.id, name: ''));
      case ShareKind.playlist:
        AppRoutes.openPlaylist(context, SpotifyPlaylist(id: link.id, name: ''));
      case ShareKind.artist:
        AppRoutes.openArtist(context, SpotifyArtist(id: link.id, name: ''));
    }
  }

  void _play(SpotifyTrack track, List<SpotifyTrack> tracks) {
    _commit();
    unawaited(
      context.read<PlaybackProvider>().playTrack(
        track,
        contextQueue: tracks,
        context: PlaybackContext.search(_query),
      ),
    );
    TvPlayerPage.open(context);
  }

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final searching = _query.isNotEmpty;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(
            20,
            TvMetrics.top,
            TvMetrics.side,
            10,
          ),
          child: TvTextField(
            controller: _text,
            hint: l10n.searchHint,
            action: TextInputAction.search,
            column: 1,
            priority: 12,
            onChanged: _search,
            onSubmitted: _submit,
          ),
        ),
        if (searching)
          Padding(
            padding: const EdgeInsets.fromLTRB(20, 2, 20, 6),
            child: TvTabs(
              column: 1,
              row: 1,
              tabs: [
                for (final (i, label) in [
                  l10n.filterAll,
                  l10n.filterSongs,
                  l10n.filterArtists,
                  l10n.filterPlaylists,
                  l10n.filterPodcasts,
                ].indexed)
                  TvTab(label, selected: i == _part.index),
                TvTab(l10n.commonClear, icon: Icons.close_rounded),
              ],
              onPressed: (i) => i == _Part.values.length
                  ? _setQuery('')
                  : setState(() => _part = _Part.values[i]),
            ),
          ),
        Expanded(child: searching ? _results(context) : _browse(context)),
      ],
    );
  }

  static const EdgeInsets _padding = EdgeInsets.fromLTRB(
    20,
    8,
    20,
    TvMetrics.bottom,
  );

  Widget _browse(BuildContext context) {
    final l10n = context.l10n;
    final provider = context.read<SpotifyProvider>();
    final recent = context.select<SpotifyProvider, List<String>>(
      (s) => s.recentSearches,
    );
    final categories = context.select<SpotifyProvider, List<SpotifyCategory>>(
      (s) => s.categories,
    );
    final discover = context.select<SpotifyProvider, WatchFeedShelf?>(
      (s) => s.discoverShelf,
    );
    return LayoutBuilder(
      builder: (context, box) {
        final across = TvShelves.across(box.maxWidth);
        final rows = TvShelf.grid([
          for (final category in categories)
            TvCard(
              title: l10n.categoryName(category.name, category.id),
              imageUrl: category.iconUrl,
              icon: Icons.category_rounded,
              color: category.iconUrl.isEmpty ? category.color : null,
              onOpen: () => AppRoutes.openCategory(context, category),
            ),
        ], across: across);
        final shelves = [
          if (recent.isNotEmpty)
            TvShelf(
              id: 'recent',
              title: l10n.searchRecent,
              cards: [
                for (final query in recent)
                  TvCard(
                    title: query,
                    icon: Icons.history_rounded,
                    color: const Color(0xFF3A3F47),
                    onOpen: () => _setQuery(query),
                    onMenu: () => unawaited(_recentMenu(query)),
                  ),
                TvCard(
                  title: l10n.searchClearAll,
                  icon: Icons.delete_outline_rounded,
                  color: const Color(0xFF3A3F47),
                  onOpen: provider.clearRecentSearches,
                ),
              ],
            ),
          if (discover != null && discover.entries.isNotEmpty)
            TvShelf(
              id: 'discover',
              title: discover.title.isEmpty
                  ? l10n.watchFeedDiscoverTitle
                  : discover.title,
              cards: [
                for (final entry in discover.entries)
                  TvCard(
                    title: entry.title,
                    subtitle: entry.subtitle,
                    imageUrl: entry.imageUrl,
                    icon: Icons.smart_display_outlined,
                    onOpen: () => unawaited(
                      TvWatchFeedPage.open(
                        context,
                        entry.feedUri,
                        title: entry.title,
                      ),
                    ),
                  ),
              ],
            ),
          for (final (i, row) in rows.indexed)
            TvShelf(
              id: 'category-$i',
              title: i == 0 ? l10n.searchBrowseAll : '',
              cards: row.cards,
            ),
        ];
        if (shelves.isEmpty) return const SizedBox.shrink();
        return TvShelves(row: 2, shelves: shelves, padding: _padding);
      },
    );
  }

  Future<void> _recentMenu(String query) async {
    final provider = context.read<SpotifyProvider>();
    final l10n = context.l10n;
    final action = await showTvMenu<String>(
      context,
      title: query,
      items: [
        TvMenuItem('search', l10n.navSearch, icon: Icons.search_rounded),
        TvMenuItem(
          'remove',
          l10n.commonRemove,
          icon: Icons.delete_outline_rounded,
        ),
      ],
    );
    if (!mounted) return;
    if (action == 'search') _setQuery(query);
    if (action == 'remove') provider.removeRecentSearch(query);
  }

  Widget _results(BuildContext context) {
    final l10n = context.l10n;
    final provider = context.watch<SpotifyProvider>();
    final tracks = provider.searchTracks;
    final artists = provider.searchArtists;
    final playlists = provider.searchPlaylists;
    final podcasts = provider.searchPodcasts;
    final empty =
        tracks.isEmpty &&
        artists.isEmpty &&
        playlists.isEmpty &&
        podcasts.isEmpty;
    if (empty) {
      if (provider.isSearching || provider.searchQuery != _query) {
        return const TvMessage.loading();
      }
      if (provider.searchRequiresSignIn) {
        return TvMessage(
          title: l10n.detailSignInRequired,
          row: 2,
          buttons: [
            TvButton(
              icon: Icons.login_rounded,
              label: l10n.shellSignIn,
              onPressed: () => unawaited(LoginScreen.open(context)),
            ),
          ],
        );
      }
      if (provider.searchError != null) {
        return TvMessage(
          icon: Icons.wifi_off_rounded,
          title: l10n.searchFailedTitle,
          message: l10n.searchFailedMessage,
          row: 2,
          buttons: [
            TvButton(
              icon: Icons.refresh_rounded,
              label: l10n.commonRetry,
              onPressed: () => unawaited(provider.retrySearch()),
            ),
          ],
        );
      }
      return TvMessage(
        icon: Icons.search_off_rounded,
        title: l10n.searchNoResultsTitle(_query),
        message: l10n.searchNoResultsMessage,
      );
    }
    if (_part == _Part.songs) return _songs(context, provider, tracks);
    return LayoutBuilder(
      builder: (context, box) {
        final all = _part == _Part.all;
        final cards = <_Part, List<TvCard>>{
          _Part.songs: [
            for (final track in tracks)
              TvActions.track(
                context,
                track,
                onPlay: () => _play(track, tracks),
              ),
          ],
          _Part.artists: [
            for (final SpotifyArtist a in artists) TvActions.artist(context, a),
          ],
          _Part.playlists: [
            for (final p in playlists) TvActions.playlist(context, p),
          ],
          _Part.podcasts: [
            for (final PodcastShow p in podcasts) TvActions.podcast(context, p),
          ],
        };
        if (all) {
          return TvShelves(
            row: 2,
            padding: _padding,
            shelves: [
              for (final MapEntry(:key, :value) in cards.entries)
                if (value.isNotEmpty)
                  TvShelf(
                    id: key,
                    title: switch (key) {
                      _Part.songs => l10n.filterSongs,
                      _Part.artists => l10n.filterArtists,
                      _Part.playlists => l10n.filterPlaylists,
                      _ => l10n.filterPodcasts,
                    },
                    cards: value,
                  ),
            ],
          );
        }
        final type = switch (_part) {
          _Part.artists => SearchResultType.artists,
          _Part.playlists => SearchResultType.playlists,
          _ => SearchResultType.podcasts,
        };
        final shown = [
          ...cards[_part]!,
          if (provider.searchHasMore(type))
            TvCard(
              title: l10n.commonLoadMore,
              icon: provider.isLoadingMoreSearch(type)
                  ? Icons.hourglass_top_rounded
                  : Icons.expand_more_rounded,
              color: const Color(0xFF3A3F47),
              onOpen: () => unawaited(provider.loadMoreSearch(type)),
            ),
        ];
        if (shown.isEmpty) {
          return TvMessage(
            title: l10n.searchFilterEmptyTitle,
            message: l10n.searchFilterEmptyMessage,
          );
        }
        return TvShelves(
          key: ValueKey((_part, _query)),
          row: 2,
          grid: true,
          padding: _padding,
          shelves: TvShelf.grid(shown, across: TvShelves.across(box.maxWidth)),
        );
      },
    );
  }

  Widget _songs(
    BuildContext context,
    SpotifyProvider provider,
    List<SpotifyTrack> tracks,
  ) {
    if (tracks.isEmpty) {
      return TvMessage(
        title: context.l10n.searchFilterEmptyTitle,
        message: context.l10n.searchFilterEmptyMessage,
      );
    }
    return TvList(
      key: ValueKey(_query),
      column: 1,
      row: 2,
      priority: 10,
      count: tracks.length,
      extent: TvTrackRow.height,
      padding: const EdgeInsets.fromLTRB(
        8,
        4,
        TvMetrics.side,
        TvMetrics.bottom,
      ),
      onSelected: (i) {
        if (i > tracks.length - 6 &&
            provider.searchHasMore(SearchResultType.tracks) &&
            !provider.isLoadingMoreSearch(SearchResultType.tracks)) {
          unawaited(provider.loadMoreSearch(SearchResultType.tracks));
        }
      },
      builder: (context, i, selected) =>
          TvTrackRow(track: tracks[i], index: i + 1, selected: selected),
      onOk: (i) => _play(tracks[i], tracks),
      onMenu: (i) => unawaited(TvActions.trackMenu(context, tracks[i])),
    );
  }
}
