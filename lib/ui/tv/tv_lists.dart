import 'dart:math' as math;

import 'package:flutter/material.dart';

import 'tv_controls.dart';
import 'tv_screen.dart';

/// A list of rows that are all equally high.
class TvList extends StatefulWidget {
  final int count;
  final double extent;
  final Widget Function(BuildContext context, int index, bool selected) builder;
  final ValueChanged<int> onOk;
  final ValueChanged<int>? onMenu;

  /// Left and right on a row; returns whether the row did something with it.
  final bool Function(int index, AxisDirection direction)? onSideways;
  final ValueChanged<int>? onSelected;
  final int initial;
  final int column;
  final int row;
  final int priority;
  final EdgeInsets padding;

  const TvList({
    super.key,
    required this.count,
    required this.extent,
    required this.builder,
    required this.onOk,
    this.onMenu,
    this.onSideways,
    this.onSelected,
    this.initial = 0,
    this.column = 0,
    this.row = 0,
    this.priority = 0,
    this.padding = EdgeInsets.zero,
  });

  @override
  State<TvList> createState() => TvListState();
}

class TvListState extends State<TvList> {
  late final TvSelection _at = TvSelection(
    index: widget.initial.clamp(0, math.max(0, widget.count - 1)),
  );
  late final ScrollController _scroll = ScrollController(
    initialScrollOffset: math.max(0, (_at.index - 2) * widget.extent),
  );

  int get index => _at.index;

  @override
  void didUpdateWidget(TvList oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (_at.index >= widget.count && widget.count > 0) {
      _at.index = widget.count - 1;
      _show(held: false);
    }
  }

  @override
  void dispose() {
    _at.dispose();
    _scroll.dispose();
    super.dispose();
  }

  void select(int index, {bool held = false}) {
    _at.set(index: index.clamp(0, math.max(0, widget.count - 1)));
    widget.onSelected?.call(_at.index);
    _show(held: held);
  }

  void _show({required bool held}) {
    final start = widget.padding.top + _at.index * widget.extent;
    tvReveal(
      _scroll,
      start,
      start + widget.extent,
      lead: widget.extent * 1.4,
      held: held,
    );
  }

  bool _move(AxisDirection direction, {required bool held}) {
    switch (direction) {
      case AxisDirection.up || AxisDirection.down:
        final to = _at.index + (direction == AxisDirection.down ? 1 : -1);
        if (to < 0) return false;
        // The end of a list; only a new press goes on from there
        if (to >= widget.count) return false;
        select(to, held: held);
        return true;
      case AxisDirection.left || AxisDirection.right:
        return widget.onSideways?.call(_at.index, direction) ?? false;
    }
  }

  @override
  Widget build(BuildContext context) => TvZone(
    column: widget.column,
    row: widget.row,
    priority: widget.priority,
    enabled: widget.count > 0,
    onMove: _move,
    onOk: () => widget.onOk(_at.index),
    onMenu: widget.onMenu == null ? null : () => widget.onMenu!(_at.index),
    onFocus: (focused) => _at.set(focused: focused),
    builder: (context, _) => ListView.builder(
      controller: _scroll,
      padding: widget.padding,
      itemExtent: widget.extent,
      itemCount: widget.count,
      itemBuilder: (context, i) => GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: () {
          select(i);
          widget.onOk(i);
        },
        child: TvSelected(
          selection: _at,
          index: i,
          builder: (context, selected) => widget.builder(context, i, selected),
        ),
      ),
    ),
  );
}

/// One row of cards in [TvShelves].
class TvShelf {
  /// The same after loading anew, so the frame stays where it was.
  final Object id;
  final String title;
  final List<TvCard> cards;

  const TvShelf({required this.id, this.title = '', required this.cards});

  /// [cards] in rows of [across], without headlines.
  static List<TvShelf> grid(List<TvCard> cards, {required int across}) => [
    for (var i = 0; i < cards.length; i += across)
      TvShelf(
        id: i,
        cards: cards.sublist(i, math.min(i + across, cards.length)),
      ),
  ];
}

/// Rows of cards below each other. Up and down go from row to row, each of
/// which remembers its card; in a [grid] the frame stays in its column.
class TvShelves extends StatefulWidget {
  final List<TvShelf> shelves;
  final bool grid;
  final int column;
  final int row;
  final int priority;
  final EdgeInsets padding;

  /// Something above the rows that scrolls with them.
  final double headerHeight;
  final Widget? header;

  const TvShelves({
    super.key,
    required this.shelves,
    this.grid = false,
    this.column = 1,
    this.row = 0,
    this.priority = 10,
    this.padding = const EdgeInsets.fromLTRB(
      20,
      TvMetrics.top,
      20,
      TvMetrics.bottom,
    ),
    this.headerHeight = 0,
    this.header,
  });

  /// How many cards fit into [width] next to each other.
  static int across(double width) =>
      math.max(2, ((width - 40 + TvCardView.gap) / TvCardView.width).floor());

  @override
  State<TvShelves> createState() => TvShelvesState();
}

class TvShelvesState extends State<TvShelves> {
  static const double _titleHeight = 42;

  final TvSelection _at = TvSelection();
  final ScrollController _scroll = ScrollController();
  final Map<Object, int> _indexes = {};
  final Map<Object, ScrollController> _rows = {};

  @override
  void didUpdateWidget(TvShelves oldWidget) {
    super.didUpdateWidget(oldWidget);
    final shelves = widget.shelves;
    if (identical(shelves, oldWidget.shelves) || shelves.isEmpty) return;
    // The same row, wherever it is now
    final id = _at.row < oldWidget.shelves.length
        ? oldWidget.shelves[_at.row].id
        : null;
    var row = shelves.indexWhere((s) => s.id == id);
    if (row < 0) row = math.min(_at.row, shelves.length - 1);
    final index = math.min(_at.index, shelves[row].cards.length - 1);
    if (row == _at.row && index == _at.index) return;
    _at
      ..row = row
      ..index = math.max(0, index);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _show(held: false);
    });
  }

  @override
  void dispose() {
    _at.dispose();
    _scroll.dispose();
    for (final row in _rows.values) {
      row.dispose();
    }
    super.dispose();
  }

  /// Back to the first card of the first row.
  void toStart() {
    _indexes.clear();
    _at.set(row: 0, index: 0);
    for (final row in _rows.values) {
      if (row.hasClients) row.jumpTo(0);
    }
    if (_scroll.hasClients) _scroll.jumpTo(0);
  }

  double _heightOf(int row) =>
      TvCardView.height +
      (widget.shelves[row].title.isEmpty ? 0 : _titleHeight);

  double _topOf(int row) {
    var top = widget.padding.top + widget.headerHeight;
    for (var i = 0; i < row; i++) {
      top += _heightOf(i);
    }
    return top;
  }

  void _show({required bool held}) {
    final row = _at.row;
    if (row >= widget.shelves.length) return;
    // The first row shows what is above it as well
    final above = math.min(widget.padding.top, TvMetrics.top);
    tvScrollTo(_scroll, row == 0 ? 0 : _topOf(row) - above, held: held);
    if (_rows[widget.shelves[row].id] case final controller?) {
      final start = widget.padding.left + _at.index * TvCardView.width;
      tvReveal(
        controller,
        start,
        start + TvCardView.width,
        lead: TvCardView.width * 0.6,
        held: held,
      );
    }
  }

  void _select(int row, int index, {bool held = false}) {
    _at.set(row: row, index: index);
    _indexes[widget.shelves[row].id] = index;
    _show(held: held);
  }

  bool _move(AxisDirection direction, {required bool held}) {
    final shelves = widget.shelves;
    switch (direction) {
      case AxisDirection.left || AxisDirection.right:
        final to = _at.index + (direction == AxisDirection.right ? 1 : -1);
        if (to < 0) return false;
        if (to >= shelves[_at.row].cards.length) return true;
        _select(_at.row, to, held: held);
        return true;
      case AxisDirection.up || AxisDirection.down:
        final row = _at.row + (direction == AxisDirection.down ? 1 : -1);
        if (row < 0) return false;
        if (row >= shelves.length) return true;
        final cards = shelves[row].cards.length;
        final index = widget.grid ? _at.index : _indexes[shelves[row].id] ?? 0;
        _select(row, math.min(index, cards - 1), held: held);
        return true;
    }
  }

  TvCard? get _card {
    if (_at.row >= widget.shelves.length) return null;
    final cards = widget.shelves[_at.row].cards;
    return _at.index < cards.length ? cards[_at.index] : null;
  }

  @override
  Widget build(BuildContext context) {
    final shelves = widget.shelves;
    final menus = shelves.any((s) => s.cards.any((c) => c.onMenu != null));
    return TvZone(
      column: widget.column,
      row: widget.row,
      priority: widget.priority,
      enabled: shelves.isNotEmpty,
      onMove: _move,
      onOk: () => _card?.onOpen(),
      onMenu: menus ? () => _card?.onMenu?.call() : null,
      onFocus: (focused) => _at.set(focused: focused),
      builder: (context, _) => CustomScrollView(
        controller: _scroll,
        slivers: [
          SliverToBoxAdapter(
            child: SizedBox(
              height: widget.padding.top + widget.headerHeight,
              child: widget.header == null
                  ? null
                  : Padding(
                      padding: EdgeInsets.fromLTRB(
                        widget.padding.left,
                        widget.padding.top,
                        widget.padding.right,
                        0,
                      ),
                      child: widget.header,
                    ),
            ),
          ),
          SliverVariedExtentList.builder(
            itemCount: shelves.length,
            itemExtentBuilder: (row, _) =>
                row < shelves.length ? _heightOf(row) : null,
            itemBuilder: _buildRow,
          ),
          SliverToBoxAdapter(
            child: SizedBox(height: math.max(widget.padding.bottom, 60)),
          ),
        ],
      ),
    );
  }

  Widget _buildRow(BuildContext context, int row) {
    final shelf = widget.shelves[row];
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        if (shelf.title.isNotEmpty)
          Container(
            height: _titleHeight,
            alignment: Alignment.topLeft,
            padding: EdgeInsets.symmetric(horizontal: widget.padding.left),
            child: Text(
              shelf.title,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                fontSize: 20,
                height: 1.3,
                fontWeight: FontWeight.w700,
                color: Theme.of(context).colorScheme.onSurface,
              ),
            ),
          ),
        SizedBox(
          height: TvCardView.height,
          child: ListView.builder(
            controller: _rows[shelf.id] ??= ScrollController(),
            scrollDirection: Axis.horizontal,
            // The frame's card is larger than its place
            clipBehavior: Clip.none,
            padding: EdgeInsets.symmetric(horizontal: widget.padding.left),
            itemExtent: TvCardView.width,
            itemCount: shelf.cards.length,
            itemBuilder: (context, i) => GestureDetector(
              behavior: HitTestBehavior.opaque,
              onTap: () {
                _select(row, i);
                shelf.cards[i].onOpen();
              },
              child: TvSelected(
                selection: _at,
                row: row,
                index: i,
                builder: (context, selected) =>
                    TvCardView(card: shelf.cards[i], selected: selected),
              ),
            ),
          ),
        ),
      ],
    );
  }
}
