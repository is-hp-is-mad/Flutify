import 'package:flutter/material.dart';

import '../../../../models/home_feed.dart';
import '../../../widgets/cover_image.dart';
import '../../../widgets/expressive_card.dart';
import 'home_item_card.dart';
import 'home_section_header.dart';

/// Home shelf: section header (optionally with an artist avatar, subtitle,
/// and "Show all") + horizontally scrolling cards.
///
/// Card width follows the layout: [desktopCardWidth] on desktop,
/// [mobileCardWidth] on phones; the shelf height is measured by
/// [ExpressiveCard.heightFor] at the current font size, so larger fonts do
/// not overflow.
class HomeShelf extends StatelessWidget {
  final HomeSection section;
  final bool desktop;
  final VoidCallback? onShowAll;

  const HomeShelf({
    super.key,
    required this.section,
    required this.desktop,
    this.onShowAll,
  });

  static const double desktopCardWidth = 180;
  static const double mobileCardWidth = 148;

  @override
  Widget build(BuildContext context) {
    final cardWidth = desktop ? desktopCardWidth : mobileCardWidth;
    final height = ExpressiveCard.heightFor(context, cardWidth);
    final artist = section.headerArtist;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        HomeSectionHeader(
          title: section.title,
          subtitle: section.subtitle,
          leading: artist == null
              ? null
              : SizedBox.square(
                  dimension: 44,
                  child: CoverImage(
                    url: artist.avatarUrl,
                    size: 44,
                    circular: true,
                    placeholderIcon: Icons.person_rounded,
                  ),
                ),
          onShowAll: section.hasMore ? onShowAll : null,
        ),
        SizedBox(
          height: height,
          child: ListView.builder(
            scrollDirection: Axis.horizontal,
            physics: const BouncingScrollPhysics(),
            // Cards have 6px of built-in padding: pad the left to align with
            // the title
            padding: const EdgeInsets.symmetric(horizontal: 10),
            itemCount: section.items.length,
            itemBuilder: (context, index) => HomeItemCard(
              item: section.items[index],
              width: cardWidth,
              margin: const EdgeInsets.only(right: 4),
            ),
          ),
        ),
      ],
    );
  }
}
