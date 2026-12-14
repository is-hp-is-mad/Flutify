import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../../../l10n/l10n.dart';
import '../../../../models/home_feed.dart';
import '../../../../providers/library_provider.dart';
import '../../../widgets/expressive_card.dart';
import '../home_item_actions.dart';

/// Home card: maps a [HomeItem] to an [ExpressiveCard] (title / subtitle /
/// cover shape / tap and play).
class HomeItemCard extends StatelessWidget {
  final HomeItem item;
  final double width;
  final EdgeInsetsGeometry margin;

  const HomeItemCard({
    super.key,
    required this.item,
    required this.width,
    this.margin = const EdgeInsets.only(right: 14.0),
  });

  /// Main title of a card / shortcut ("Liked Songs" follows the UI
  /// language).
  static String titleOf(AppLocalizations l10n, HomeItem item) =>
      item.kind == HomeItemKind.likedSongs ? l10n.likedSongs : item.title;

  /// Subtitle: uses the server's when given; artists / podcasts / episodes
  /// without one show their type.
  static String subtitleOf(
    AppLocalizations l10n,
    HomeItem item, {
    int likedCount = 0,
  }) {
    if (item.kind == HomeItemKind.likedSongs) return l10n.songCount(likedCount);
    if (item.subtitle.isNotEmpty) return item.subtitle;
    return switch (item.kind) {
      HomeItemKind.artist => l10n.typeArtist,
      HomeItemKind.podcast => l10n.homeTypePodcast,
      HomeItemKind.episode => l10n.homeTypeEpisode,
      _ => '',
    };
  }

  /// "Liked Songs" always uses the official gradient heart cover.
  static const String likedSongsCover =
      'https://misc.scdn.co/liked-songs/liked-songs-640.png';

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final liked = item.kind == HomeItemKind.likedSongs;
    final likedCount = liked
        ? context.select<LibraryProvider, int>((l) => l.likedTracks.length)
        : 0;
    return ExpressiveCard(
      title: titleOf(l10n, item),
      subtitle: subtitleOf(l10n, item, likedCount: likedCount),
      imageUrl: liked ? likedSongsCover : item.imageUrl,
      isCircular: item.isCircular,
      width: width,
      margin: margin,
      onTap: () => HomeItemActions.open(context, item),
      onPlayTap: HomeItemActions.canPlay(item)
          ? () => HomeItemActions.play(context, item)
          : null,
    );
  }
}
