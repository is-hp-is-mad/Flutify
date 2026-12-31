import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../../l10n/l10n.dart';
import '../../../models/track_sort.dart';
import '../../shell/shell_breakpoints.dart';
import '../menu/desktop_menu.dart';

/// Tools on the right of the playlist page action row (Spotify desktop
/// style): search within the playlist · the `自定义顺序 ≡` sort / view menu.
///
/// - Search: tapping the magnifier expands the field and focuses it; it
///   collapses when it loses focus while empty; Esc clears and collapses it;
///   expand / collapse is reported via [onSearchOpenChanged] (narrow layouts
///   use this to move the field onto its own row);
/// - Sort menu: picking another field sorts in its natural direction, picking
///   the same field again reverses it (same as tapping the column header);
/// - View (shown when [onCompactChanged] is non-null, desktop table only):
///   list / compact.
class TrackListToolbar extends StatefulWidget {
  final String query;
  final ValueChanged<String> onQueryChanged;
  final TrackSort sort;
  final ValueChanged<TrackSort> onSortChanged;

  /// Whether to offer sorting by date added (generated playlists have no
  /// added time).
  final bool hasAddedAt;

  final bool compact;
  final ValueChanged<bool>? onCompactChanged;

  /// Called when the search field expands / collapses (narrow phone layouts
  /// use this to move the field onto its own row).
  final ValueChanged<bool>? onSearchOpenChanged;

  const TrackListToolbar({
    super.key,
    required this.query,
    required this.onQueryChanged,
    required this.sort,
    required this.onSortChanged,
    required this.hasAddedAt,
    this.compact = false,
    this.onCompactChanged,
    this.onSearchOpenChanged,
  });

  /// Display name of a sort field (shared by menu items and the button
  /// label).
  static String sortLabel(AppLocalizations l10n, TrackSortKey key) =>
      switch (key) {
        TrackSortKey.custom => l10n.trackSortCustom,
        TrackSortKey.title => l10n.trackColumnTitle,
        TrackSortKey.artist => l10n.trackColumnArtist,
        TrackSortKey.album => l10n.trackColumnAlbum,
        TrackSortKey.addedAt => l10n.trackColumnAddedAt,
        TrackSortKey.duration => l10n.trackColumnDuration,
      };

  @override
  State<TrackListToolbar> createState() => _TrackListToolbarState();
}

class _TrackListToolbarState extends State<TrackListToolbar> {
  static const double _fieldWidth = 220;

  late final TextEditingController _controller = TextEditingController(
    text: widget.query,
  );
  final FocusNode _focus = FocusNode();
  late bool _open = widget.query.isNotEmpty;

  @override
  void initState() {
    super.initState();
    _focus.addListener(_onFocusChanged);
  }

  @override
  void didUpdateWidget(TrackListToolbar oldWidget) {
    super.didUpdateWidget(oldWidget);
    // Sync the field when cleared externally (e.g. the playlist changed)
    if (widget.query != _controller.text) _controller.text = widget.query;
  }

  @override
  void dispose() {
    _focus.dispose();
    _controller.dispose();
    super.dispose();
  }

  void _setOpen(bool open) {
    if (_open == open) return;
    setState(() => _open = open);
    widget.onSearchOpenChanged?.call(open);
  }

  void _onFocusChanged() {
    if (!_focus.hasFocus && _controller.text.isEmpty) _setOpen(false);
  }

  void _openSearch() {
    _setOpen(true);
    _focus.requestFocus();
  }

  void _closeSearch() {
    _controller.clear();
    widget.onQueryChanged('');
    _focus.unfocus();
    _setOpen(false);
  }

  Future<void> _showMenu(BuildContext anchorContext) async {
    final l10n = context.l10n;
    final sort = widget.sort;
    final keys = [
      for (final key in TrackSortKey.values)
        if (key != TrackSortKey.addedAt || widget.hasAddedAt) key,
    ];
    final picked = await DesktopMenu.show<String>(
      anchorContext,
      DesktopMenu.anchorOf(anchorContext),
      [
        DesktopMenu.heading(l10n.trackSortBy),
        for (final key in keys)
          DesktopMenu.check(
            'sort:${key.name}',
            TrackListToolbar.sortLabel(l10n, key),
            checked: sort.key == key,
          ),
        if (widget.onCompactChanged != null) ...[
          DesktopMenu.divider,
          DesktopMenu.heading(l10n.trackViewAs),
          DesktopMenu.check(
            'view:compact',
            l10n.trackViewCompact,
            checked: widget.compact,
          ),
          DesktopMenu.check(
            'view:list',
            l10n.trackViewList,
            checked: !widget.compact,
          ),
        ],
      ],
    );
    if (picked == null || !mounted) return;
    if (picked.startsWith('view:')) {
      widget.onCompactChanged?.call(picked == 'view:compact');
      return;
    }
    final key = TrackSortKey.values.byName(picked.substring(5));
    // Picking the current field again reverses it; custom order has no
    // direction
    final next = key == sort.key && key != TrackSortKey.custom
        ? TrackSort(key, descending: !sort.descending)
        : TrackSort.initial(key);
    widget.onSortChanged(next);
  }

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final muted = scheme.onSurfaceVariant;

    // The field itself: 34 tall on desktop (dense), 44 on touch (reachable
    // by a finger).
    Widget field({required double height}) => SizedBox(
      height: height,
      child: CallbackShortcuts(
        bindings: {
          const SingleActivator(LogicalKeyboardKey.escape): _closeSearch,
        },
        child: TextField(
          controller: _controller,
          focusNode: _focus,
          onChanged: widget.onQueryChanged,
          style: theme.textTheme.bodyMedium,
          textAlignVertical: TextAlignVertical.center,
          decoration: InputDecoration(
            isDense: true,
            filled: true,
            fillColor: scheme.onSurface.withAlpha(20),
            hintText: l10n.trackSearchHint,
            contentPadding: EdgeInsets.zero,
            prefixIcon: Icon(Icons.search_rounded, size: 20, color: muted),
            suffixIcon: IconButton(
              icon: const Icon(Icons.close_rounded, size: 18),
              color: muted,
              tooltip: l10n.trackSearchClose,
              onPressed: _closeSearch,
            ),
            border: OutlineInputBorder(
              borderRadius: BorderRadius.circular(8),
              borderSide: BorderSide.none,
            ),
          ),
        ),
      ),
    );

    // A tight slot has no room for the in-between widths of the expand /
    // collapse animation (it would overflow the row), so jump instead;
    // in this case _open takes the full-row branch above, so only the
    // collapsed icon is left here.
    Widget search({required bool tight}) {
      final child = _open
          ? ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: _fieldWidth),
              child: field(height: _fieldHeight(context)),
            )
          : IconButton(
              icon: const Icon(Icons.search_rounded),
              color: muted,
              tooltip: l10n.trackSearchHint,
              onPressed: _openSearch,
            );
      if (tight) return child;
      return AnimatedSize(
        duration: const Duration(milliseconds: 200),
        curve: Curves.easeOutCubic,
        alignment: Alignment.centerRight,
        child: child,
      );
    }

    final sortButton = Builder(
      builder: (anchorContext) => TextButton(
        onPressed: () => _showMenu(anchorContext),
        style: TextButton.styleFrom(
          foregroundColor: muted,
          padding: const EdgeInsets.symmetric(horizontal: 10),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Flexible(
              child: Text(
                TrackListToolbar.sortLabel(l10n, widget.sort.key),
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: theme.textTheme.bodyMedium?.copyWith(
                  color: muted,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ),
            const SizedBox(width: 6),
            Icon(
              widget.compact
                  ? Icons.menu_rounded
                  : Icons.format_list_bulleted_rounded,
              size: 20,
            ),
          ],
        ),
      ),
    );

    return LayoutBuilder(
      builder: (context, constraints) {
        // Short on space (squeezed into a narrow slot): next to the sort
        // button only a few dozen pixels would remain, too small to tap.
        // Once search is opened it takes the full row, and when collapsed it
        // goes back to search button + sort button side by side.
        final tight = constraints.maxWidth < 320;
        if (_open && tight) {
          return SizedBox(
            width: double.infinity,
            child: field(height: _fieldHeight(context)),
          );
        }
        return Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            // The field comes first: it takes what it needs (capped at
            // _fieldWidth); when space runs short the sort button truncates
            // its text
            search(tight: tight),
            const SizedBox(width: 4),
            Flexible(child: sortButton),
          ],
        );
      },
    );
  }

  /// Field height: 34 on desktop (dense), 44 on phones (touch targets must
  /// not be smaller).
  static double _fieldHeight(BuildContext context) =>
      MediaQuery.sizeOf(context).width < ShellBreakpoints.desktop ? 44 : 34;
}
