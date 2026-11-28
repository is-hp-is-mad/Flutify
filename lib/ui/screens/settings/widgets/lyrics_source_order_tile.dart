import 'package:flutter/material.dart';

import '../../../../l10n/l10n.dart';
import '../../../../models/lyrics_source.dart';

/// 歌词来源优先级：整行列表，拖动右侧手柄调整顺序（越靠前越优先）。
///
/// 辅助功能由 [ReorderableListView] 自带的「上移 / 下移」语义操作提供。
class LyricsSourceOrderTile extends StatelessWidget {
  final List<LyricsSource> order;

  /// 「补全歌词」关闭时 LRCLIB 不参与查询，行内置灰并说明原因。
  final bool lrclibEnabled;

  /// 关闭 Apple Music 逐句 / 逐字富歌词时隐藏 AMLL TTML，但在拖拽其他来源时保留其原槽位。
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

  /// onReorderItem 已按「先移除旧项」修正过 newIndex，这里直接插入；
  /// 当 AMLL TTML 被隐藏时保留其在完整顺序中的原槽位，重新开启后不丢顺序。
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
                  l10n.settingsLyricsSourceOrderSubtitle,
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
              return ConstrainedBox(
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
            },
          ),
        ],
      ),
    );
  }
}
