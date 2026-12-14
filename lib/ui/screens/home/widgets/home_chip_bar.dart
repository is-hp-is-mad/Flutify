import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:hyper_glass/hyper_ui.dart' show HyTextTabs, Pressable;

import '../../../../l10n/l10n.dart';
import '../../../../models/home_feed.dart';
import '../../../../theme/flutify_tokens.dart';
import '../../../widgets/filter_pill.dart';
import '../../../widgets/hover_builder.dart';
import '../../../widgets/text_metrics.dart';

/// Filter chip bar at the top of home (following Xiaomi HyperOS guidelines;
/// scrolls with the page content by default and is only visible at the top).
///
/// Chips come from the server's homeChips:
/// - No chip selected: "All" + each top-level chip;
/// - A top-level chip (or one of its sub-chips) selected: "×" to clear + that
///   top-level chip + its sub-chips.
/// [leading] is the avatar on the left on phones (tap to open Settings).
class HomeChipBar extends StatelessWidget {
  final List<HomeChip> chips;

  /// Current facet (empty = all).
  final String selected;
  final ValueChanged<String> onSelected;
  final Widget? leading;
  final Widget? trailing;

  /// Gradient slice at the same position as the page background, covering
  /// the content scrolling underneath when pinned (fully transparent when
  /// not pinned or null).
  final Widget? background;

  /// Whether it is pinned (defaults to true for existing pinned uses; the
  /// Xiaomi HyperOS home passes false explicitly so it scrolls with the
  /// page).
  final bool pinned;

  const HomeChipBar({
    super.key,
    required this.chips,
    required this.selected,
    required this.onSelected,
    this.background,
    this.pinned = true,
    this.leading,
    this.trailing,
  });

  static const double _verticalPadding = 8;
  static const double _leadingSize = 36;

  /// Capsule height: follows Xiaomi HyperOS guidelines (a 40dp rounded pill).
  static const double pillHeight = 40;

  /// Chip row height: the larger of the capsule and the avatar, plus vertical
  /// padding.
  static double extentOf(BuildContext context, {bool hasSubChips = false}) {
    final pill =
        TextMetrics.lineHeight(
          context,
          Theme.of(context).textTheme.labelMedium,
        ) +
        10;
    final base = math.max(pill, _leadingSize) + _verticalPadding * 2;
    return hasSubChips ? base + 48 : base;
  }

  /// Which top-level chip the selected facet belongs to (the top-level chip
  /// itself or one of its sub-chips).
  HomeChip? get _parent {
    if (selected.isEmpty) return null;
    for (final chip in chips) {
      if (chip.id == selected || chip.subChips.any((s) => s.id == selected)) {
        return chip;
      }
    }
    return null;
  }

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final parent = _parent;
    final hyper = context.tokens.hyperMaterial;

    final Widget content;
    if (hyper) {
      final items = [
        l10n.filterAll,
        for (final chip in chips) l10n.homeChipLabel(chip.label, chip.id),
      ];
      final primaryIndex = parent == null
          ? 0
          : (chips.contains(parent) ? chips.indexOf(parent) + 1 : 0);

      content = Padding(
        padding: const EdgeInsets.symmetric(vertical: _verticalPadding),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                if (leading != null)
                  Padding(
                    padding: const EdgeInsets.only(left: 16),
                    child: leading!,
                  ),
                Expanded(
                  child: SingleChildScrollView(
                    scrollDirection: Axis.horizontal,
                    padding: EdgeInsets.fromLTRB(
                      leading == null ? 16 : 10,
                      0,
                      16,
                      0,
                    ),
                    child: HyTextTabs(
                      items: items,
                      index: primaryIndex,
                      onChanged: (index) {
                        if (index == 0) {
                          onSelected('');
                        } else {
                          final chip = chips[index - 1];
                          if (parent?.id == chip.id) {
                            onSelected('');
                          } else {
                            onSelected(chip.id);
                          }
                        }
                      },
                    ),
                  ),
                ),
                if (trailing != null)
                  Padding(
                    padding: const EdgeInsets.only(right: 8),
                    child: trailing!,
                  ),
              ],
            ),
            if (parent != null && parent.subChips.isNotEmpty)
              Padding(
                padding: const EdgeInsets.only(top: 10),
                child: SingleChildScrollView(
                  scrollDirection: Axis.horizontal,
                  padding: EdgeInsets.fromLTRB(
                    leading == null ? 16 : 10,
                    0,
                    16,
                    0,
                  ),
                  child: Row(
                    children: [
                      for (final sub in parent.subChips)
                        Padding(
                          padding: const EdgeInsets.only(right: 8),
                          child: FilterPill(
                            label: l10n.homeChipLabel(sub.label, sub.id),
                            isSelected: selected == sub.id,
                            onTap: () {
                              if (selected == sub.id) {
                                onSelected(parent.id);
                              } else {
                                onSelected(sub.id);
                              }
                            },
                          ),
                        ),
                    ],
                  ),
                ),
              ),
          ],
        ),
      );
    } else {
      final pills = <Widget>[
        if (parent == null) ...[
          FilterPill(
            label: l10n.filterAll,
            isSelected: true,
            onTap: () => onSelected(''),
          ),
          for (final chip in chips)
            FilterPill(
              label: l10n.homeChipLabel(chip.label, chip.id),
              isSelected: false,
              onTap: () => onSelected(chip.id),
            ),
        ] else ...[
          _ClearPill(
            tooltip: l10n.homeClearFilter,
            onTap: () => onSelected(''),
          ),
          FilterPill(
            label: l10n.homeChipLabel(parent.label, parent.id),
            isSelected: selected == parent.id,
            onTap: () => onSelected(parent.id),
          ),
          for (final sub in parent.subChips)
            FilterPill(
              label: l10n.homeChipLabel(sub.label, sub.id),
              isSelected: selected == sub.id,
              onTap: () => onSelected(sub.id),
            ),
        ],
      ];

      content = Padding(
        padding: const EdgeInsets.symmetric(vertical: _verticalPadding),
        child: Row(
          children: [
            if (leading != null)
              Padding(
                padding: const EdgeInsets.only(left: 16),
                child: leading!,
              ),
            Expanded(
              child: SingleChildScrollView(
                scrollDirection: Axis.horizontal,
                padding: EdgeInsets.fromLTRB(
                  leading == null ? 16 : 10,
                  0,
                  16,
                  0,
                ),
                child: Row(
                  children: [
                    for (final pill in pills)
                      Padding(
                        padding: const EdgeInsets.only(right: 12),
                        child: SizedBox(height: pillHeight, child: pill),
                      ),
                  ],
                ),
              ),
            ),
            if (trailing != null)
              Padding(
                padding: const EdgeInsets.only(right: 8),
                child: trailing!,
              ),
          ],
        ),
      );
    }

    if (!pinned) {
      return SliverToBoxAdapter(
        child: background == null
            ? content
            : Stack(
                children: [
                  Positioned.fill(child: background!),
                  content,
                ],
              ),
      );
    }

    final hasSubChips = hyper && parent != null && parent.subChips.isNotEmpty;
    return SliverPersistentHeader(
      pinned: true,
      delegate: _ChipBarDelegate(
        extent: extentOf(context, hasSubChips: hasSubChips),
        background: background ?? const SizedBox.shrink(),
        child: content,
      ),
    );
  }
}

class _ChipBarDelegate extends SliverPersistentHeaderDelegate {
  final double extent;
  final Widget background;
  final Widget child;

  _ChipBarDelegate({
    required this.extent,
    required this.background,
    required this.child,
  });

  @override
  double get minExtent => extent;

  @override
  double get maxExtent => extent;

  @override
  Widget build(
    BuildContext context,
    double shrinkOffset,
    bool overlapsContent,
  ) =>
      // Must fill the extent: a pinned sliver uses its child's height as the
      // paint height
      SizedBox.expand(
        child: Stack(fit: StackFit.expand, children: [background, child]),
      );

  @override
  bool shouldRebuild(_ChipBarDelegate old) =>
      old.extent != extent ||
      old.background != background ||
      old.child != child;
}

/// "×" to clear the filter (a round button as tall as the capsules).
class _ClearPill extends StatelessWidget {
  final String tooltip;
  final VoidCallback onTap;

  const _ClearPill({required this.tooltip, required this.onTap});

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colorScheme = theme.colorScheme;
    final hyper = context.tokens.hyperMaterial;
    final isDark = theme.brightness == Brightness.dark;
    const size = HomeChipBar.pillHeight;
    return Tooltip(
      message: tooltip,
      child: HoverBuilder(
        cursor: SystemMouseCursors.click,
        builder: (context, hovered) {
          final button = AnimatedContainer(
            duration: context.motion(const Duration(milliseconds: 200)),
            width: size,
            height: size,
            decoration: BoxDecoration(
              color: hyper
                  ? (isDark
                        ? (hovered
                              ? const Color(0x24ffffff)
                              : const Color(0x14ffffff))
                        : (hovered
                              ? const Color(0x14000000)
                              : const Color(0x0a000000)))
                  : (hovered
                        ? colorScheme.surfaceContainerHighest
                        : colorScheme.surfaceContainerHigh),
              shape: BoxShape.circle,
            ),
            child: Icon(
              Icons.close_rounded,
              size: 18,
              color: hyper
                  ? colorScheme.onSurface.withValues(alpha: 0.85)
                  : colorScheme.onSurface,
            ),
          );
          if (hyper) {
            return Pressable(onTap: onTap, child: button);
          }
          return GestureDetector(onTap: onTap, child: button);
        },
      ),
    );
  }
}
