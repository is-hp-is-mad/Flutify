import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:hyper_glass/hyper_ui.dart' show Pressable;

import '../../../../core/utils/artwork_palette.dart';
import '../../../../l10n/l10n.dart';
import '../../../../models/home_feed.dart';
import '../../../../theme/flutify_tokens.dart';
import '../../../../theme/md3e_shapes.dart';
import '../../../widgets/cover_image.dart';
import '../../../widgets/hover_builder.dart';
import '../../../widgets/text_metrics.dart';
import '../home_item_actions.dart';
import 'home_item_card.dart';

/// Top shortcuts (official HomeShortcutsGrid): square cover on the left +
/// two-line bold title.
///
/// - Desktop (content area >= [_wideWidth]): 4 columns when the item count
///   is a multiple of 4, otherwise 3; cover 64 when the content area is >=
///   [_largeWidth], otherwise 48 (matching the official small / large
///   tiers); on hover the background lightens and a play button floats in
///   on the right;
/// - Phone: 2 columns, cover 56.
/// Row height is the larger of "cover side" and "measured two-line title
/// height", so larger fonts do not overflow; the cover grows with the row to
/// the same side length and always hugs the left edge, with the card's
/// corner radius clipping its top-left / bottom-left corners (on phones the
/// two-line title is often taller than 56, and a cover kept at 56 would
/// float in the middle of the card, exposing misaligned square corners).
class HomeShortcutsGrid extends StatelessWidget {
  final List<HomeItem> items;
  final bool desktop;

  /// Called with the cover's dominant color while hovering an item (null on
  /// exit); the home top gradient takes its color from it.
  final ValueChanged<Color?>? onHoverTint;

  const HomeShortcutsGrid({
    super.key,
    required this.items,
    required this.desktop,
    this.onHoverTint,
  });

  static const double _wideWidth = 720;
  static const double _largeWidth = 1141;
  static const double _spacing = 8;

  @override
  Widget build(BuildContext context) {
    final titleStyle = Theme.of(
      context,
    ).textTheme.bodyMedium?.copyWith(fontWeight: FontWeight.w600, height: 1.25);
    final twoLines = TextMetrics.lineHeight(context, titleStyle) * 2 + 8;

    return SliverPadding(
      padding: const EdgeInsets.fromLTRB(16, 8, 16, 4),
      sliver: SliverLayoutBuilder(
        builder: (context, constraints) {
          final width = constraints.crossAxisExtent;
          final wide = desktop && width >= _wideWidth;
          final columns = wide ? (items.length % 4 == 0 ? 4 : 3) : 2;
          final minCover = desktop
              ? (width >= _largeWidth ? 64.0 : 48.0)
              : 56.0;
          final extent = math.max(minCover, twoLines);
          final tileWidth = (width - _spacing * (columns - 1)) / columns;

          return SliverGrid(
            gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
              crossAxisCount: columns,
              mainAxisSpacing: _spacing,
              crossAxisSpacing: _spacing,
              mainAxisExtent: extent,
            ),
            delegate: SliverChildBuilderDelegate(
              (context, index) => _ShortcutTile(
                item: items[index],
                cover: extent,
                titleStyle: titleStyle,
                // When too narrow, skip the play button and leave the space
                // to the title
                showPlay:
                    desktop &&
                    tileWidth >= 200 &&
                    HomeItemActions.canPlay(items[index]),
                onHoverTint: onHoverTint,
              ),
              childCount: items.length,
            ),
          );
        },
      ),
    );
  }
}

class _ShortcutTile extends StatefulWidget {
  final HomeItem item;
  final double cover;
  final TextStyle? titleStyle;
  final bool showPlay;
  final ValueChanged<Color?>? onHoverTint;

  const _ShortcutTile({
    required this.item,
    required this.cover,
    required this.titleStyle,
    required this.showPlay,
    this.onHoverTint,
  });

  @override
  State<_ShortcutTile> createState() => _ShortcutTileState();
}

class _ShortcutTileState extends State<_ShortcutTile> {
  /// Hover generation: if the pointer has left (or hovered another item) by
  /// the time the cover color resolves asynchronously, the result is
  /// discarded.
  int _hoverGen = 0;

  void _onHoverChanged(bool hovered) {
    final gen = ++_hoverGen;
    final tint = widget.onHoverTint;
    if (tint == null) return;
    if (!hovered) {
      tint(null);
      return;
    }
    final liked = widget.item.kind == HomeItemKind.likedSongs;
    final url = liked ? HomeItemCard.likedSongsCover : widget.item.imageUrl;
    ArtworkPalette.resolve(url).then((color) {
      if (mounted && gen == _hoverGen) tint(color);
    });
  }

  @override
  Widget build(BuildContext context) {
    final item = widget.item;
    final cover = widget.cover;
    final titleStyle = widget.titleStyle;
    final showPlay = widget.showPlay;
    final colorScheme = Theme.of(context).colorScheme;
    final tokens = context.tokens;
    final radius = tokens.radius(MD3EShapes.radiusSmall);
    final liked = item.kind == HomeItemKind.likedSongs;

    return HoverBuilder(
      cursor: SystemMouseCursors.click,
      onHoverChanged: _onHoverChanged,
      builder: (context, hovered) {
        final content = Row(
          children: [
            // The cover hugs the left at row height; the card's corner
            // radius clips its two left corners
            SizedBox(
              width: cover,
              height: cover,
              child: CoverImage(
                url: liked ? HomeItemCard.likedSongsCover : item.imageUrl,
                size: cover,
                circular: item.isCircular,
                placeholderIcon: item.isCircular
                    ? Icons.person_rounded
                    : Icons.music_note_rounded,
              ),
            ),
            const SizedBox(width: 10),
            Expanded(
              child: Text(
                HomeItemCard.titleOf(context.l10n, item),
                style: titleStyle,
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
              ),
            ),
            if (showPlay)
              AnimatedOpacity(
                opacity: hovered ? 1 : 0,
                duration: context.motion(const Duration(milliseconds: 160)),
                child: IgnorePointer(
                  ignoring: !hovered,
                  child: Padding(
                    padding: const EdgeInsets.only(right: 8),
                    child: _PlayButton(
                      onPressed: () => HomeItemActions.play(context, item),
                    ),
                  ),
                ),
              )
            else
              const SizedBox(width: 8),
          ],
        );

        if (tokens.hyperMaterial) {
          return Pressable(
            onTap: () => HomeItemActions.open(context, item),
            child: AnimatedContainer(
              duration: context.motion(const Duration(milliseconds: 200)),
              decoration: BoxDecoration(
                color: hovered
                    ? colorScheme.surfaceContainerHighest
                    : colorScheme.surfaceContainerHigh,
                borderRadius: radius,
              ),
              clipBehavior: Clip.antiAlias,
              child: content,
            ),
          );
        }

        return Material(
          color: hovered
              ? colorScheme.surfaceContainerHighest
              : colorScheme.surfaceContainerHigh,
          borderRadius: radius,
          clipBehavior: Clip.antiAlias,
          child: InkWell(
            mouseCursor: SystemMouseCursors.click,
            onTap: () => HomeItemActions.open(context, item),
            hoverColor: Colors.transparent,
            child: content,
          ),
        );
      },
    );
  }
}

/// Accent-colored round play button on the right of a shortcut (appears on
/// hover).
class _PlayButton extends StatelessWidget {
  final VoidCallback onPressed;

  const _PlayButton({required this.onPressed});

  static const double _size = 32;

  @override
  Widget build(BuildContext context) {
    final tokens = context.tokens;
    final hyper = tokens.hyperMaterial;

    final icon = SizedBox.square(
      dimension: _size,
      child: Icon(
        Icons.play_arrow_rounded,
        size: 22,
        color: hyper
            ? Theme.of(context).colorScheme.onPrimary
            : tokens.onAccent,
      ),
    );

    if (hyper) {
      return Pressable(
        onTap: onPressed,
        child: Container(
          width: _size,
          height: _size,
          decoration: BoxDecoration(
            color: Theme.of(context).colorScheme.primary,
            shape: BoxShape.circle,
          ),
          child: icon,
        ),
      );
    }

    return Material(
      color: tokens.accent,
      shape: tokens.squareCorners
          ? RoundedRectangleBorder(borderRadius: BorderRadius.circular(8))
          : const CircleBorder(),
      elevation: 3,
      child: InkWell(
        mouseCursor: SystemMouseCursors.click,
        onTap: onPressed,
        customBorder: const CircleBorder(),
        child: icon,
      ),
    );
  }
}
