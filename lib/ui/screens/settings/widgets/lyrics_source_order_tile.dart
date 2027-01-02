import 'package:flutter/material.dart';

import '../../../../core/platform/tv_mode.dart';
import '../../../../l10n/l10n.dart';
import '../../../../models/lyrics_source.dart';
import '../../../tv/tv_menu.dart';

/// Lyrics source priority: a full-row list; drag the handle on the right to
/// reorder (higher means preferred).
///
/// Accessibility is provided by the "Move up / Move down" semantic actions
/// built into [ReorderableListView].
class LyricsSourceOrderTile extends StatelessWidget {
  final List<LyricsSource> order;

  /// When "Fill in lyrics" is off, LRCLIB isn't queried, so its row is greyed
  /// out with the reason explained.
  final bool lrclibEnabled;

  /// When Apple Music line / word-synced rich lyrics are off, AMLL TTML is
  /// hidden, but its original slot is kept while other sources are dragged.
  final bool showAmllTtml;
  final ValueChanged<List<LyricsSource>> onChanged;

  const LyricsSourceOrderTile({
    super.key,
    required this.order,
    required this.lrclibEnabled,
    this.showAmllTtml = true,
    required this.onChanged,
  });

  List<LyricsSource> get _visibleOrder => showAmllTtml
      ? order
      : [
          for (final source in order)
            if (source != LyricsSource.amllTtml) source,
        ];

  static String _name(BuildContext context, LyricsSource source) {
    final l10n = context.l10n;
    return switch (source) {
      LyricsSource.amllTtml => l10n.settingsLyricsSourceAmllTtml,
      LyricsSource.spotify => l10n.settingsLyricsSourceSpotify,
      LyricsSource.qqMusic => l10n.settingsLyricsSourceQqMusic,
      LyricsSource.netease => l10n.settingsLyricsSourceNetease,
      LyricsSource.lrclib => l10n.settingsLyricsSourceLrclib,
    };
  }

  static String _role(BuildContext context, LyricsSource source) {
    final l10n = context.l10n;
    return switch (source) {
      LyricsSource.amllTtml => l10n.settingsLyricsSourceRoleAmllTtml,
      LyricsSource.spotify => l10n.settingsLyricsSourceRoleSpotify,
      LyricsSource.lrclib => l10n.settingsLyricsSourceRoleLrclib,
      LyricsSource.qqMusic ||
      LyricsSource.netease => l10n.settingsLyricsSourceRoleCommunity,
    };
  }

  /// onReorderItem has already adjusted newIndex for "remove the old item
  /// first", so insert directly here; when AMLL TTML is hidden its original
  /// slot in the full order is kept, so the order isn't lost when it is turned
  /// back on.
  void _move(int oldIndex, int newIndex) {
    if (oldIndex == newIndex) return;
    final visible = _visibleOrder;
    final nextVisible = [...visible];
    nextVisible.insert(newIndex, nextVisible.removeAt(oldIndex));
    if (showAmllTtml) {
      onChanged(List.unmodifiable(nextVisible));
      return;
    }
    final next = <LyricsSource>[];
    var vi = 0;
    for (final source in order) {
      if (source == LyricsSource.amllTtml) {
        next.add(source);
      } else {
        next.add(nextVisible[vi++]);
      }
    }
    while (vi < nextVisible.length) {
      next.add(nextVisible[vi++]);
    }
    onChanged(List.unmodifiable(next));
  }

  /// A remote control can't drag.
  Future<void> _moveOnTv(BuildContext context, int index) async {
    final l10n = context.l10n;
    final sources = _visibleOrder;
    final by = await showTvMenu<int>(
      context,
      title: _name(context, sources[index]),
      subtitle: l10n.settingsLyricsSourceOrder,
      items: [
        if (index > 0)
          TvMenuItem(-1, l10n.tvMoveUp, icon: Icons.arrow_upward_rounded),
        if (index < sources.length - 1)
          TvMenuItem(1, l10n.tvMoveDown, icon: Icons.arrow_downward_rounded),
      ],
    );
    if (by != null) _move(index, index + by);
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final l10n = context.l10n;
    final visible = _visibleOrder;
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 12, 4, 4),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Padding(
            padding: const EdgeInsets.only(right: 12),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  l10n.settingsLyricsSourceOrder,
                  style: theme.textTheme.bodyLarge?.copyWith(
                    fontWeight: FontWeight.w600,
                  ),
                ),
                const SizedBox(height: 2),
                Text(
                  TvMode.isActive
                      ? l10n.tvLyricsSourceOrderSubtitle
                      : l10n.settingsLyricsSourceOrderSubtitle,
                  style: theme.textTheme.bodySmall?.copyWith(
                    color: theme.colorScheme.onSurfaceVariant,
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: 4),
          ReorderableListView.builder(
            shrinkWrap: true,
            physics: const NeverScrollableScrollPhysics(),
            buildDefaultDragHandles: false,
            itemCount: visible.length,
            onReorderItem: _move,
            proxyDecorator: (child, index, animation) => Material(
              color: theme.colorScheme.surfaceContainerHighest,
              elevation: 4,
              borderRadius: BorderRadius.circular(12),
              child: child,
            ),
            itemBuilder: (context, index) {
              final source = visible[index];
              final off = source == LyricsSource.lrclib && !lrclibEnabled;
              final color = off
                  ? theme.colorScheme.onSurface.withValues(alpha: 0.45)
                  : theme.colorScheme.onSurface;
              final row = ConstrainedBox(
                key: ValueKey(source),
                constraints: const BoxConstraints(minHeight: 52),
                child: Row(
                  children: [
                    SizedBox(
                      width: 24,
                      child: Text(
                        '${index + 1}',
                        style: theme.textTheme.labelLarge?.copyWith(
                          color: theme.colorScheme.onSurfaceVariant,
                        ),
                      ),
                    ),
                    Expanded(
                      child: Column(
                        mainAxisAlignment: MainAxisAlignment.center,
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            _name(context, source),
                            style: theme.textTheme.bodyMedium?.copyWith(
                              color: color,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                          Text(
                            off
                                ? l10n.settingsLyricsSourceDisabled
                                : _role(context, source),
                            style: theme.textTheme.bodySmall?.copyWith(
                              color: theme.colorScheme.onSurfaceVariant,
                            ),
                          ),
                        ],
                      ),
                    ),
                    if (TvMode.isActive)
                      const Padding(
                        padding: EdgeInsets.all(12),
                        child: Icon(Icons.swap_vert_rounded),
                      )
                    else
                      ReorderableDragStartListener(
                        index: index,
                        child: MouseRegion(
                          cursor: SystemMouseCursors.grab,
                          child: Tooltip(
                            message: l10n.settingsLyricsSourceDrag,
                            child: const Padding(
                              padding: EdgeInsets.all(12),
                              child: Icon(Icons.drag_handle_rounded),
                            ),
                          ),
                        ),
                      ),
                  ],
                ),
              );
              if (!TvMode.isActive) return row;
              return InkWell(
                key: ValueKey(source),
                onTap: () => _moveOnTv(context, index),
                child: row,
              );
            },
          ),
        ],
      ),
    );
  }
}
