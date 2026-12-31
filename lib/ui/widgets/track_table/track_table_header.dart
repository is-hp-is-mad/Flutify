import 'package:flutter/material.dart';

import '../../../l10n/l10n.dart';
import '../../../models/track_sort.dart';
import '../../../theme/flutify_tokens.dart';
import '../../screens/detail/widgets/collection_hero.dart';
import '../hover_builder.dart';
import '../hyper_surface.dart';
import '../track_download_status.dart';
import 'track_table_columns.dart';

/// Column header of the desktop track table (a sliver, pinned below the
/// title bar once the detail page collapses):
/// `#` · title · [artist] · [album] · [date added] · 🕒
///
/// - Shares [TrackTableColumns] with TrackTile, so every column lines up;
/// - Tapping a column name sorts by that column (rules in [TrackSort.tap]);
///   the current sort column is highlighted with a direction arrow;
/// - Once pinned it gets a background so it does not overlap the tracks
///   scrolling beneath.
/// Content of the desktop track table's column header (a plain widget, for
/// the combined pinned bar or a flowing list):
/// `#` · title · [artist] · [album] · [date added] · 🕒
///
/// - Shares [TrackTableColumns] with TrackTile, so every column lines up;
/// - Tapping a column name sorts by that column (rules in [TrackSort.tap]);
///   the current sort column is highlighted with a direction arrow.
class TrackTableHeaderContent extends StatelessWidget {
  final TrackTableColumns columns;
  final TrackSort sort;
  final ValueChanged<TrackSortKey> onSort;
  final bool showBottomBorder;

  const TrackTableHeaderContent({
    super.key,
    required this.columns,
    required this.sort,
    required this.onSort,
    this.showBottomBorder = false,
  });

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final scheme = Theme.of(context).colorScheme;

    Widget cell(
      TrackSortKey key,
      String label, {
      TextAlign align = TextAlign.start,
    }) => _SortLabel(
      label: label,
      active: sort.key == key,
      descending: sort.descending,
      align: align,
      onTap: () => onSort(key),
    );

    final row = SizedBox(
      height: TrackTableHeader.height,
      child: Padding(
        padding: const EdgeInsets.symmetric(
          horizontal: TrackTableColumns.horizontalPadding,
        ),
        child: Row(
          children: [
            SizedBox(
              width: columns.leadWidth,
              child: Center(
                child: Text('#', style: _SortLabel.baseStyle(context)),
              ),
            ),
            const SizedBox(width: TrackTableColumns.leadGap),
            Expanded(
              flex: TrackTableColumns.titleFlex,
              child: cell(TrackSortKey.title, l10n.trackColumnTitle),
            ),
            if (columns.artist)
              Expanded(
                flex: TrackTableColumns.artistFlex,
                child: cell(TrackSortKey.artist, l10n.trackColumnArtist),
              ),
            if (columns.album)
              Expanded(
                flex: TrackTableColumns.albumFlex,
                child: cell(TrackSortKey.album, l10n.trackColumnAlbum),
              ),
            if (columns.addedAt)
              SizedBox(
                width: TrackTableColumns.addedAtWidth,
                child: cell(TrackSortKey.addedAt, l10n.trackColumnAddedAt),
              ),
            const SizedBox(width: TrackTableColumns.actionWidth),
            SizedBox(
              width: TrackTableColumns.durationWidth,
              child: Tooltip(
                message: l10n.trackColumnDuration,
                child: _SortLabel(
                  icon: Icons.schedule_rounded,
                  active: sort.key == TrackSortKey.duration,
                  descending: sort.descending,
                  align: TextAlign.end,
                  onTap: () => onSort(TrackSortKey.duration),
                ),
              ),
            ),
            const SizedBox(width: TrackDownloadStatus.width),
            const SizedBox(width: TrackTableColumns.actionWidth),
          ],
        ),
      ),
    );

    if (showBottomBorder) {
      return DecoratedBox(
        decoration: BoxDecoration(
          border: Border(
            bottom: BorderSide(color: scheme.onSurface.withAlpha(20)),
          ),
        ),
        child: row,
      );
    }
    return row;
  }
}

/// Column header of the desktop track table (a sliver):
/// normally it flows with the page; once scrolled to 64dp (below the pinned
/// title bar) it stays pinned there and shows a highly saturated tinted glass
/// and frosted-glass effect.
class TrackTableHeader extends StatelessWidget {
  final TrackTableColumns columns;
  final TrackSort sort;
  final ValueChanged<TrackSortKey> onSort;

  const TrackTableHeader({
    super.key,
    required this.columns,
    required this.sort,
    required this.onSort,
  });

  static const double height = 40;

  /// How far the soft glass fade reaches below the pinned header.
  static const double _overhang = 24;

  @override
  Widget build(BuildContext context) {
    return SliverLayoutBuilder(
      builder: (context, constraints) {
        // scrollOffset > 0 means the header has reached 64dp and is pinned;
        // scrollOffset == 0 means the header is still flowing upward, and the
        // background is fully transparent.
        final bool stuck = constraints.scrollOffset > 0;
        final scheme = Theme.of(context).colorScheme;
        final tone = CollectionTint.maybeOf(context);
        final hyper = context.tokens.hyperMaterial;

        final content = TrackTableHeaderContent(
          columns: columns,
          sort: sort,
          onSort: onSort,
          showBottomBorder: !stuck,
        );

        final Widget bar;
        if (!stuck) {
          // Before reaching 64dp: flows normally with the page, 100%
          // transparent with no background, so no abrupt color block appears
          bar = content;
        } else if (hyper) {
          final color = tone ?? scheme.surface;
          bar = HyperBlendSurface.solidOnly(context)
              ? ColoredBox(color: color, child: content)
              : Stack(
                  fit: StackFit.expand,
                  clipBehavior: Clip.none,
                  children: [
                    // One fade for the title bar and this header together: it
                    // starts at the top of the title bar pinned above (which
                    // is painted over it and fades out at its own edge) and
                    // ends a little below the header. Comes in over the first
                    // few pixels, before a row reaches the labels
                    Positioned(
                      left: 0,
                      right: 0,
                      top: -constraints.overlap,
                      bottom: -_overhang,
                      child: HyperProgressiveBlur(
                        color: color,
                        opacity: (constraints.scrollOffset / 12).clamp(
                          0.0,
                          1.0,
                        ),
                      ),
                    ),
                    content,
                  ],
                );
        } else {
          bar = DecoratedBox(
            decoration: BoxDecoration(
              color: scheme.surfaceContainer,
              border: Border(
                bottom: BorderSide(color: scheme.onSurface.withAlpha(28)),
              ),
            ),
            child: content,
          );
        }

        return PinnedHeaderSliver(
          child: SizedBox(height: height, child: bar),
        );
      },
    );
  }
}

/// A tappable column name (or icon): brightens on hover; the current sort
/// column is highlighted and shows ▲ / ▼.
class _SortLabel extends StatelessWidget {
  final String? label;
  final IconData? icon;
  final bool active;
  final bool descending;
  final TextAlign align;
  final VoidCallback onTap;

  const _SortLabel({
    this.label,
    this.icon,
    required this.active,
    required this.descending,
    required this.align,
    required this.onTap,
  });

  static TextStyle? baseStyle(BuildContext context) =>
      Theme.of(context).textTheme.bodySmall?.copyWith(
        color: Theme.of(context).colorScheme.onSurfaceVariant,
        fontWeight: FontWeight.w500,
      );

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final arrow = Icon(
      descending ? Icons.arrow_drop_down_rounded : Icons.arrow_drop_up_rounded,
      size: 20,
      color: scheme.primary,
    );
    return HoverBuilder(
      cursor: SystemMouseCursors.click,
      builder: (context, hovered) {
        final color = active || hovered
            ? scheme.onSurface
            : scheme.onSurfaceVariant;
        final content = icon != null
            ? Icon(icon, size: 18, color: color)
            : Flexible(
                child: Text(
                  label!,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: baseStyle(context)?.copyWith(color: color),
                ),
              );
        return GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTap: onTap,
          child: Padding(
            // Left-aligned columns keep the same 16 column gap as the text
            // columns in rows; the right-aligned duration column hugs the
            // right edge
            padding: EdgeInsets.only(right: align == TextAlign.end ? 0 : 16),
            child: Row(
              mainAxisAlignment: align == TextAlign.end
                  ? MainAxisAlignment.end
                  : MainAxisAlignment.start,
              children: [
                // Right-aligned columns (duration) put the arrow on the left,
                // so the icon always lines up with the right edge of the
                // durations below
                if (active && align == TextAlign.end) arrow,
                content,
                if (active && align != TextAlign.end) arrow,
              ],
            ),
          ),
        );
      },
    );
  }
}
