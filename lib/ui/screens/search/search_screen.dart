import 'dart:async';

import 'package:flutter/material.dart';
import 'package:hyper_glass/hyper_ui.dart' show HySegmented;
import 'package:material_3_expressive/material_3_expressive.dart';
import 'package:provider/provider.dart';

import '../../../l10n/l10n.dart';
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
import '../../../theme/flutify_tokens.dart';
import '../../navigation/app_routes.dart';
import '../../widgets/app_button.dart';
import '../../widgets/category_card.dart';
import '../../widgets/content_bottom_spacer.dart';
import '../../widgets/cover_image.dart';
import '../../widgets/empty_state.dart';
import '../../widgets/filter_pill.dart';
import '../../widgets/flutify_progress.dart';
import '../../widgets/native_glass.dart';
import '../../widgets/skeleton.dart';
import '../../widgets/track_tile.dart';
import '../detail/widgets/collection_widgets.dart';
import '../watchfeed/widgets/watch_feed_shelf_row.dart';

/// Search page: browse categories / recent searches / multi-type search
/// results.
///
/// Input is debounced by 300ms in SpotifyProvider and stale results are
/// dropped; tapping a result or pressing Enter records it in recent searches.
///
/// On desktop (width ≥ 800) the search box is in the top bar: MainShell passes
/// in the same [controller], and this page hides its own title and input box,
/// showing only category browsing / results.
class SearchScreen extends StatefulWidget {
  final TextEditingController? controller;

  const SearchScreen({super.key, this.controller});

  @override
  State<SearchScreen> createState() => _SearchScreenState();
}

class _SearchScreenState extends State<SearchScreen> {
  late final TextEditingController _searchController =
      widget.controller ?? TextEditingController();
  final FocusNode _focusNode = FocusNode();

  /// Result filter: 0 all / 1 tracks / 2 artists / 3 playlists / 4 podcasts.
  int _searchFilterIndex = 0;

  @override
  void initState() {
    super.initState();
    // Typing in the top bar must also switch this page between "browse /
    // results"
    _searchController.addListener(_onQueryChanged);
    // Entry to the official discovery feed ("Discover something new"):
    // idempotent; the entry is hidden on failure.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) context.read<SpotifyProvider>().loadDiscoverShelf();
    });
  }

  @override
  void dispose() {
    _searchController.removeListener(_onQueryChanged);
    if (widget.controller == null) _searchController.dispose();
    _focusNode.dispose();
    super.dispose();
  }

  void _onQueryChanged() {
    if (mounted) setState(() {});
  }

  void _setQuery(String query) {
    _searchController.value = TextEditingValue(
      text: query,
      selection: TextSelection.collapsed(offset: query.length),
    );
    context.read<SpotifyProvider>().performSearch(query);
    // Picking a recent search runs the query right away; clearing just prepares
    // for new input, so the keyboard stays up.
    if (query.trim().isNotEmpty) _dismissKeyboard();
    setState(() {});
  }

  void _commit() => context.read<SpotifyProvider>().commitRecentSearch(
    _searchController.text,
  );

  /// Dismisses the keyboard once a search is confirmed. If the input box kept
  /// focus, the route would hand focus back when returning to the search page
  /// and the keyboard would pop up again. Not dismissed while typing character
  /// by character, or typing couldn't continue.
  void _dismissKeyboard() {
    _focusNode.unfocus();
    FocusManager.instance.primaryFocus?.unfocus();
  }

  void _submitSearch() {
    _commit();
    _dismissKeyboard();
    unawaited(_tryOpenSpotifyLink(_searchController.text));
  }

  Future<void> _tryOpenSpotifyLink(String raw) async {
    final link = SpotifyLink.parse(raw);
    if (link == null || !mounted) return;
    switch (link.kind) {
      case ShareKind.track:
        final spotify = context.read<SpotifyProvider>();
        final playback = context.read<PlaybackProvider?>();
        if (playback == null) return;
        SpotifyTrack? track = spotify.searchTracks
            .where((t) => t.id == link.id)
            .firstOrNull;
        track ??= await spotify.resolveTrackByUri(link.uri);
        if (!mounted || track == null) return;
        await playback.playTrack(
          track,
          context: PlaybackContext.track(track.name, uri: track.uri),
        );
      case ShareKind.album:
        AppRoutes.openAlbum(context, SpotifyAlbum(id: link.id, name: ''));
      case ShareKind.playlist:
        final spotify = context.read<SpotifyProvider>();
        final existing = spotify.searchPlaylists
            .where((p) => p.id == link.id)
            .firstOrNull;
        AppRoutes.openPlaylist(
          context,
          existing ?? SpotifyPlaylist(id: link.id, name: ''),
        );
      case ShareKind.artist:
        final spotify = context.read<SpotifyProvider>();
        final existing = spotify.searchArtists
            .where((a) => a.id == link.id)
            .firstOrNull;
        AppRoutes.openArtist(
          context,
          existing ?? SpotifyArtist(id: link.id, name: ''),
        );
    }
  }

  void _onResultTap() {
    _dismissKeyboard();
    _commit();
  }

  /// iOS native glass: the search field is one piece of glass, like the
  /// system's.
  Widget _glassField(BuildContext context, Widget field) =>
      context.tokens.useNativeGlass
      ? NativeGlass(borderRadius: context.tokens.pill, child: field)
      : field;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final l10n = context.l10n;
    final searchFilters = [
      l10n.filterAll,
      l10n.filterSongs,
      l10n.filterArtists,
      l10n.filterPlaylists,
      l10n.filterPodcasts,
    ];
    final isQueryEmpty = _searchController.text.trim().isEmpty;
    final isDesktop = MediaQuery.sizeOf(context).width >= 800;

    return Scaffold(
      body: SafeArea(
        bottom: false,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            if (isDesktop) const SizedBox(height: 16),
            if (!isDesktop)
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 16, 16, 12),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      l10n.navSearch,
                      style: theme.textTheme.headlineMedium?.copyWith(
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                    const SizedBox(height: 14),
                    _glassField(
                      context,
                      TextField(
                        controller: _searchController,
                        focusNode: _focusNode,
                        textInputAction: TextInputAction.search,
                        onChanged: (val) {
                          context.read<SpotifyProvider>().performSearch(val);
                          setState(() {});
                        },
                        onSubmitted: (_) => _submitSearch(),
                        decoration: InputDecoration(
                          hintText: l10n.searchHint,
                          // The glass below is the fill.
                          filled: !context.tokens.useNativeGlass,
                          prefixIcon: const Icon(
                            Icons.search_rounded,
                            size: 24,
                          ),
                          suffixIcon: _searchController.text.isNotEmpty
                              ? IconButton(
                                  icon: const Icon(Icons.close_rounded),
                                  tooltip: l10n.commonClear,
                                  onPressed: () => _setQuery(''),
                                )
                              : null,
                        ),
                      ),
                    ),
                  ],
                ),
              ),

            if (!isQueryEmpty)
              context.tokens.hyperMaterial
                  ? Padding(
                      padding: const EdgeInsets.fromLTRB(16.0, 0, 16.0, 8.0),
                      child: HySegmented(
                        items: searchFilters,
                        index: _searchFilterIndex,
                        onChanged: (index) =>
                            setState(() => _searchFilterIndex = index),
                      ),
                    )
                  : SizedBox(
                      height: 40,
                      child: ListView.builder(
                        scrollDirection: Axis.horizontal,
                        padding: const EdgeInsets.symmetric(horizontal: 16.0),
                        itemCount: searchFilters.length,
                        itemBuilder: (context, index) => Padding(
                          padding: const EdgeInsets.only(right: 8.0),
                          // Center: the horizontal list gives children a tight
                          // 40-high constraint, and the capsule must be
                          // centered at its content height rather than
                          // stretched
                          child: Center(
                            child: FilterPill(
                              label: searchFilters[index],
                              isSelected: _searchFilterIndex == index,
                              onTap: () =>
                                  setState(() => _searchFilterIndex = index),
                            ),
                          ),
                        ),
                      ),
                    ),

            Expanded(
              child: isQueryEmpty
                  ? _BrowseView(onRecentTap: _setQuery)
                  : _SearchResults(
                      filterIndex: _searchFilterIndex,
                      onResultTap: _onResultTap,
                    ),
            ),
          ],
        ),
      ),
    );
  }
}

/// With no input: recent searches + category browsing.
class _BrowseView extends StatelessWidget {
  final ValueChanged<String> onRecentTap;

  const _BrowseView({required this.onRecentTap});

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final l10n = context.l10n;
    final categories = context.select<SpotifyProvider, List<SpotifyCategory>>(
      (s) => s.categories,
    );
    final recent = context.select<SpotifyProvider, List<String>>(
      (s) => s.recentSearches,
    );
    final isLoading = context.select<SpotifyProvider, bool>(
      (s) => s.isLoadingHome,
    );
    final discover = context.select<SpotifyProvider, WatchFeedShelf?>(
      (s) => s.discoverShelf,
    );

    return CustomScrollView(
      physics: const BouncingScrollPhysics(),
      slivers: [
        if (recent.isNotEmpty) ...[
          SliverToBoxAdapter(
            child: Padding(
              padding: const EdgeInsets.fromLTRB(16, 4, 8, 0),
              child: Row(
                children: [
                  Expanded(
                    child: Text(
                      l10n.searchRecent,
                      style: theme.textTheme.titleMedium?.copyWith(
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ),
                  AppButton.text(
                    onPressed: () =>
                        context.read<SpotifyProvider>().clearRecentSearches(),
                    child: Text(l10n.searchClearAll),
                  ),
                ],
              ),
            ),
          ),
          SliverList.builder(
            itemCount: recent.length.clamp(0, 6),
            itemBuilder: (context, i) => ListTile(
              dense: true,
              leading: const Icon(Icons.history_rounded),
              title: Text(
                recent[i],
                style: const TextStyle(fontWeight: FontWeight.w600),
              ),
              trailing: IconButton(
                icon: const Icon(Icons.close_rounded, size: 18),
                tooltip: l10n.commonRemove,
                onPressed: () => context
                    .read<SpotifyProvider>()
                    .removeRecentSearch(recent[i]),
              ),
              onTap: () => onRecentTap(recent[i]),
            ),
          ),
        ],

        // Entry to the official vertical-swipe discovery feed: a row of #tag
        // video cards (before "Browse all").
        if (discover != null)
          SliverToBoxAdapter(
            child: Padding(
              padding: const EdgeInsets.only(bottom: 8),
              child: WatchFeedShelfRow(
                shelf: discover,
                fallbackTitle: l10n.watchFeedDiscoverTitle,
              ),
            ),
          ),

        SliverToBoxAdapter(
          child: Padding(
            padding: const EdgeInsets.symmetric(
              horizontal: 16.0,
              vertical: 8.0,
            ),
            child: Text(
              l10n.searchBrowseAll,
              style: theme.textTheme.titleMedium?.copyWith(
                fontWeight: FontWeight.w600,
              ),
            ),
          ),
        ),
        if (categories.isEmpty)
          SliverPadding(
            padding: const EdgeInsets.symmetric(
              horizontal: 16.0,
              vertical: 8.0,
            ),
            sliver: SliverToBoxAdapter(
              child: isLoading
                  ? const SkeletonGrid()
                  : EmptyState(
                      icon: Icons.wifi_off_rounded,
                      title: l10n.searchCategoriesFailedTitle,
                      message: l10n.searchCategoriesFailedMessage,
                      actionLabel: l10n.commonRetry,
                      onAction: () =>
                          context.read<SpotifyProvider>().loadInitialData(),
                    ),
            ),
          )
        else
          SliverPadding(
            padding: const EdgeInsets.symmetric(
              horizontal: 16.0,
              vertical: 8.0,
            ),
            sliver: SliverLayoutBuilder(
              builder: (context, constraints) {
                final width = constraints.crossAxisExtent;
                final columns = width >= 1400
                    ? 5
                    : width >= 1000
                    ? 4
                    : width >= 640
                    ? 3
                    : 2;

                return SliverGrid(
                  gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
                    crossAxisCount: columns,
                    mainAxisSpacing: 14,
                    crossAxisSpacing: 14,
                    childAspectRatio: 1.6,
                  ),
                  delegate: SliverChildBuilderDelegate((context, index) {
                    final category = categories[index];
                    return CategoryCard(
                      category: category,
                      onTap: () => AppRoutes.openCategory(context, category),
                    );
                  }, childCount: categories.length),
                );
              },
            ),
          ),
        const ContentBottomSpacer(),
      ],
    );
  }
}

class _SearchResults extends StatelessWidget {
  final int filterIndex;
  final VoidCallback onResultTap;

  const _SearchResults({required this.filterIndex, required this.onResultTap});

  @override
  Widget build(BuildContext context) {
    final spotify = context.watch<SpotifyProvider>();
    final l10n = context.l10n;
    if (spotify.isSearching) {
      return const Center(child: FlutifyLoadingIndicator());
    }
    if (spotify.searchError != null) {
      if (spotify.searchRequiresSignIn) {
        return CustomScrollView(
          slivers: [
            CollectionErrorPlaceholder(
              signedOut: true,
              onRetry: spotify.retrySearch,
            ),
            const ContentBottomSpacer(),
          ],
        );
      }
      return Center(
        child: SingleChildScrollView(
          child: EmptyState(
            icon: Icons.wifi_off_rounded,
            title: l10n.searchFailedTitle,
            message: l10n.searchFailedMessage,
            actionLabel: l10n.commonRetry,
            onAction: spotify.retrySearch,
          ),
        ),
      );
    }

    final List<SpotifyTrack> tracks = spotify.searchTracks;
    final List<SpotifyArtist> artists = spotify.searchArtists;
    final List<SpotifyPlaylist> playlists = spotify.searchPlaylists;
    final List<PodcastShow> podcasts = spotify.searchPodcasts;
    final hasSongs =
        tracks.isNotEmpty || spotify.searchHasMore(SearchResultType.tracks);
    final hasArtists =
        artists.isNotEmpty || spotify.searchHasMore(SearchResultType.artists);
    final hasPlaylists =
        playlists.isNotEmpty ||
        spotify.searchHasMore(SearchResultType.playlists);
    final hasPodcasts =
        podcasts.isNotEmpty || spotify.searchHasMore(SearchResultType.podcasts);

    if (!hasSongs && !hasArtists && !hasPlaylists && !hasPodcasts) {
      return Center(
        child: Padding(
          padding: const EdgeInsets.only(bottom: 120),
          child: EmptyState(
            icon: Icons.search_off_rounded,
            title: l10n.searchNoResultsTitle(spotify.searchQuery.trim()),
            message: l10n.searchNoResultsMessage,
          ),
        ),
      );
    }

    final showSongs = filterIndex == 0 || filterIndex == 1;
    final showArtists = filterIndex == 0 || filterIndex == 2;
    final showPlaylists = filterIndex == 0 || filterIndex == 3;
    final showPodcasts = filterIndex == 0 || filterIndex == 4;
    final searchContext = PlaybackContext.search(spotify.searchQuery.trim());

    // When the current filter tab has no results (but other types do), show a
    // placeholder instead of a blank area
    final hasVisible =
        (showSongs && hasSongs) ||
        (showArtists && hasArtists) ||
        (showPlaylists && hasPlaylists) ||
        (showPodcasts && hasPodcasts);
    if (!hasVisible) {
      return Center(
        child: Padding(
          padding: const EdgeInsets.only(bottom: 120),
          child: EmptyState(
            icon: Icons.filter_alt_off_rounded,
            title: l10n.searchFilterEmptyTitle,
            message: l10n.searchFilterEmptyMessage,
          ),
        ),
      );
    }

    return CustomScrollView(
      key: ValueKey('${spotify.searchQuery}-$filterIndex'),
      physics: const BouncingScrollPhysics(),
      slivers: [
        if (showSongs && hasSongs) ...[
          SliverToBoxAdapter(child: _ResultHeader(l10n.filterSongs)),
          SliverList.builder(
            itemCount: tracks.length,
            itemBuilder: (context, index) {
              final track = tracks[index];
              return TrackTile(
                key: ValueKey('search-track-${track.id}'),
                track: track,
                contextQueue: tracks,
                playbackContext: searchContext,
                onTap: () {
                  onResultTap();
                  context.read<PlaybackProvider>().playTrack(
                    track,
                    contextQueue: tracks,
                    context: searchContext,
                  );
                },
              );
            },
          ),
          const SliverToBoxAdapter(
            child: _SearchPageControl(type: SearchResultType.tracks),
          ),
        ],
        if (showArtists && hasArtists) ...[
          SliverToBoxAdapter(child: _ResultHeader(l10n.filterArtists)),
          SliverList.builder(
            itemCount: artists.length,
            itemBuilder: (context, index) {
              final artist = artists[index];
              return ListTile(
                key: ValueKey('search-artist-${artist.id}'),
                leading: CoverImage(
                  url: artist.avatarUrl,
                  size: 48,
                  circular: true,
                  placeholderIcon: Icons.person_rounded,
                ),
                title: Text(
                  artist.name,
                  style: const TextStyle(fontWeight: FontWeight.w600),
                ),
                subtitle: Text(l10n.typeArtist),
                trailing: const Icon(Icons.chevron_right_rounded),
                onTap: () {
                  onResultTap();
                  AppRoutes.openArtist(context, artist);
                },
              );
            },
          ),
          const SliverToBoxAdapter(
            child: _SearchPageControl(type: SearchResultType.artists),
          ),
        ],
        if (showPlaylists && hasPlaylists) ...[
          SliverToBoxAdapter(child: _ResultHeader(l10n.filterPlaylists)),
          SliverList.builder(
            itemCount: playlists.length,
            itemBuilder: (context, index) {
              final playlist = playlists[index];
              return ListTile(
                key: ValueKey('search-playlist-${playlist.id}'),
                leading: CoverImage(
                  url: playlist.coverUrl,
                  size: 48,
                  borderRadius: BorderRadius.circular(6),
                ),
                title: Text(
                  playlist.name,
                  style: const TextStyle(fontWeight: FontWeight.w600),
                ),
                subtitle: Text(
                  l10n.subtitleJoin(l10n.typePlaylist, playlist.ownerName),
                ),
                onTap: () {
                  onResultTap();
                  AppRoutes.openPlaylist(context, playlist);
                },
              );
            },
          ),
          const SliverToBoxAdapter(
            child: _SearchPageControl(type: SearchResultType.playlists),
          ),
        ],
        if (showPodcasts && hasPodcasts) ...[
          SliverToBoxAdapter(child: _ResultHeader(l10n.filterPodcasts)),
          SliverList.builder(
            itemCount: podcasts.length,
            itemBuilder: (context, index) {
              final podcast = podcasts[index];
              final subtitle = podcast.publisher.isNotEmpty
                  ? l10n.subtitleJoin(l10n.typePodcast, podcast.publisher)
                  : l10n.typePodcast;
              return ListTile(
                key: ValueKey('search-podcast-${podcast.id}'),
                leading: CoverImage(
                  url: podcast.coverUrl,
                  size: 48,
                  borderRadius: BorderRadius.circular(6),
                  placeholderIcon: Icons.podcasts_rounded,
                ),
                title: Text(
                  podcast.name,
                  style: const TextStyle(fontWeight: FontWeight.w600),
                ),
                subtitle: Text(subtitle),
                trailing: const Icon(Icons.chevron_right_rounded),
                onTap: () {
                  onResultTap();
                  AppRoutes.openPodcast(
                    context,
                    podcast.uri.isNotEmpty ? podcast.uri : podcast.id,
                    initialTitle: podcast.name,
                    initialCover: podcast.coverUrl,
                  );
                },
              );
            },
          ),
          const SliverToBoxAdapter(
            child: _SearchPageControl(type: SearchResultType.podcasts),
          ),
        ],
        const ContentBottomSpacer(),
      ],
    );
  }
}

class _SearchPageControl extends StatelessWidget {
  final SearchResultType type;

  const _SearchPageControl({required this.type});

  @override
  Widget build(BuildContext context) {
    final spotify = context.watch<SpotifyProvider>();
    final l10n = context.l10n;
    if (!spotify.searchHasMore(type)) return const SizedBox.shrink();
    if (spotify.isLoadingMoreSearch(type)) {
      return Padding(
        padding: const EdgeInsets.all(16),
        child: Center(
          child: SizedBox.square(
            dimension: 24,
            child: FlutifySpinner(
              size: 24,
              key: ValueKey('search-loading-${type.name}'),
              semanticsLabel: l10n.commonLoadMore,
            ),
          ),
        ),
      );
    }
    final hasError = spotify.searchPageError(type) != null;
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
      child: Column(
        children: [
          if (hasError)
            Text(
              l10n.searchFailedMessage,
              textAlign: TextAlign.center,
              style: Theme.of(context).textTheme.bodySmall,
            ),
          AppButton.icon(
            style: M3EButtonStyle.text,
            key: ValueKey('search-load-more-${type.name}'),
            onPressed: () => spotify.loadMoreSearch(type),
            icon: Icon(
              hasError ? Icons.refresh_rounded : Icons.expand_more_rounded,
            ),
            label: Text(hasError ? l10n.commonRetry : l10n.commonLoadMore),
          ),
        ],
      ),
    );
  }
}

class _ResultHeader extends StatelessWidget {
  final String title;

  const _ResultHeader(this.title);

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 16.0, vertical: 8.0),
      child: Text(
        title,
        style: const TextStyle(fontWeight: FontWeight.w600, fontSize: 16),
      ),
    );
  }
}
