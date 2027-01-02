import 'dart:async';

import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../../l10n/l10n.dart';
import '../../../models/album.dart';
import '../../../models/artist.dart';
import '../../../models/category.dart';
import '../../../models/home_feed.dart';
import '../../../services/spotify_api_service.dart';
import '../../navigation/app_routes.dart';
import '../tv_actions.dart';
import '../tv_collection.dart';
import '../tv_controls.dart';
import '../tv_lists.dart';
import '../tv_screen.dart';

/// A page full of cards under a headline.
class TvGridPage extends StatelessWidget {
  final String title;
  final Color? tint;

  /// Null while they load.
  final List<TvCard>? cards;

  /// In place of [cards], rows with a headline each.
  final List<TvShelf>? shelves;
  final VoidCallback? onRetry;
  final bool failed;
  final String emptyMessage;

  const TvGridPage({
    super.key,
    required this.title,
    this.tint,
    this.cards,
    this.shelves,
    this.onRetry,
    this.failed = false,
    this.emptyMessage = '',
  });

  static const EdgeInsets _padding = EdgeInsets.fromLTRB(
    TvMetrics.side,
    TvMetrics.top,
    TvMetrics.side,
    TvMetrics.bottom,
  );

  @override
  Widget build(BuildContext context) {
    final cards = this.cards;
    final rows =
        shelves ??
        (cards == null
            ? null
            : TvShelf.grid(
                cards,
                across: TvShelves.across(
                  MediaQuery.sizeOf(context).width - TvMetrics.side * 2 + 40,
                ),
              ));
    return TvScreen(
      tint: tint,
      child: failed
          ? tvLoadFailed(context, onRetry ?? () {})
          : rows == null
          ? const TvMessage.loading()
          : rows.isEmpty
          ? TvMessage(title: title, message: emptyMessage)
          : TvShelves(
              shelves: rows,
              grid: shelves == null,
              padding: _padding,
              headerHeight: 58,
              header: TvTitle(title),
            ),
    );
  }
}

/// "Show all" of a part of the home page.
class TvHomeSectionPage extends StatefulWidget {
  final HomeSection section;
  final String facet;

  const TvHomeSectionPage({super.key, required this.section, this.facet = ''});

  @override
  State<TvHomeSectionPage> createState() => _TvHomeSectionPageState();
}

class _TvHomeSectionPageState extends State<TvHomeSectionPage> {
  late HomeSection _section = widget.section;

  @override
  void initState() {
    super.initState();
    unawaited(_load());
  }

  Future<void> _load() async {
    try {
      final full = await context.read<SpotifyApiService>().getHomeSection(
        widget.section.uri,
        facet: widget.facet,
      );
      if (mounted && full.items.length > _section.items.length) {
        setState(() => _section = full);
      }
    } catch (_) {
      // What the home page had stays
    }
  }

  @override
  Widget build(BuildContext context) => TvGridPage(
    title: context.l10n.homeSectionTitle(_section.title),
    cards: [
      for (final item in _section.items) TvActions.homeItem(context, item),
    ],
  );
}

/// A category from the search page.
class TvCategoryPage extends StatefulWidget {
  final SpotifyCategory category;

  const TvCategoryPage({super.key, required this.category});

  @override
  State<TvCategoryPage> createState() => _TvCategoryPageState();
}

class _TvCategoryPageState extends State<TvCategoryPage> {
  List<HomeSection>? _sections;
  bool _failed = false;

  @override
  void initState() {
    super.initState();
    unawaited(_load());
  }

  Future<void> _load() async {
    setState(() {
      _sections = null;
      _failed = false;
    });
    try {
      final sections = await context.read<SpotifyApiService>().getBrowsePage(
        widget.category.id,
      );
      if (mounted) setState(() => _sections = sections);
    } catch (_) {
      if (mounted) setState(() => _failed = true);
    }
  }

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final sections = _sections;
    return TvGridPage(
      title: l10n.categoryName(widget.category.name, widget.category.id),
      tint: widget.category.color,
      failed: _failed,
      onRetry: () => unawaited(_load()),
      emptyMessage: l10n.homeEmptyTitle,
      shelves: sections == null ? null : tvShelvesOf(context, sections),
    );
  }
}

/// Parts of the home page or a category as shelves.
List<TvShelf> tvShelvesOf(
  BuildContext context,
  List<HomeSection> sections, {
  String facet = '',
}) {
  final l10n = context.l10n;
  return [
    for (final (i, section) in sections.indexed)
      if (section.items.isNotEmpty)
        TvShelf(
          id: '${section.uri}#$i',
          title: l10n.homeSectionTitle(section.title),
          cards: [
            for (final item in section.items) TvActions.homeItem(context, item),
            if (section.hasMore)
              TvCard(
                title: l10n.commonShowAll,
                icon: Icons.arrow_forward_rounded,
                color: const Color(0xFF3A3F47),
                onOpen: () =>
                    AppRoutes.openHomeSection(context, section, facet: facet),
              ),
          ],
        ),
  ];
}

/// All albums of an artist.
class TvArtistAlbumsPage extends StatefulWidget {
  final SpotifyArtist artist;

  const TvArtistAlbumsPage({super.key, required this.artist});

  @override
  State<TvArtistAlbumsPage> createState() => _TvArtistAlbumsPageState();
}

class _TvArtistAlbumsPageState extends State<TvArtistAlbumsPage> {
  List<SpotifyAlbum>? _albums;
  bool _failed = false;

  @override
  void initState() {
    super.initState();
    unawaited(_load());
  }

  /// Page after page: an artist has a few hundred at most.
  Future<void> _load() async {
    setState(() => _failed = false);
    final api = context.read<SpotifyApiService>();
    var offset = 0;
    final known = <String>{};
    final albums = <SpotifyAlbum>[];
    try {
      while (true) {
        final page = await api.getArtistAlbumsPage(
          widget.artist.id,
          offset: offset,
        );
        if (!mounted) return;
        albums.addAll(page.items.where((a) => known.add(a.id)));
        setState(() => _albums = List.of(albums));
        final next = page.nextOffset;
        if (next == null || next <= offset) return;
        offset = next;
      }
    } catch (_) {
      if (mounted && albums.isEmpty) setState(() => _failed = true);
    }
  }

  @override
  Widget build(BuildContext context) => TvGridPage(
    title: '${widget.artist.name} · ${context.l10n.filterAlbums}',
    failed: _failed,
    onRetry: () => unawaited(_load()),
    emptyMessage: context.l10n.artistNoAlbums,
    cards: _albums == null
        ? null
        : [
            for (final album in _albums!)
              TvActions.album(context, album, year: true),
          ],
  );
}
