import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../core/platform/tv_performance.dart';

/// Measures of the TV interface, in logical pixels of a screen 960 wide and
/// 540 high, which every TV is laid out as (see `UiScale`).
abstract final class TvMetrics {
  /// Older TVs cut off the edges of the picture.
  static const double side = 48;
  static const double top = 27;
  static const double bottom = 27;

  /// The bar with the main pages, when the frame is elsewhere.
  static const double rail = 76;
}

/// A page made for a TV: used from the sofa, with arrow keys, OK and Back.
///
/// Its content consists of [TvZone]s. While such a page is in front, `TvRemote`
/// leaves the keys to it.
class TvScreen extends StatefulWidget {
  /// Drawn behind everything, e.g. a color taken from the cover.
  final Color? tint;

  /// [tint] as one even color, see [evenColor]. Otherwise a gradient, where
  /// the TV keeps up with that.
  final bool even;

  /// See-through pages (menus) keep the page below visible.
  final bool transparent;

  /// The zones of all columns are in the same rows: left and right stay in
  /// one instead of going to what was used last.
  final bool inRows;
  final Widget child;

  const TvScreen({
    super.key,
    this.tint,
    this.even = false,
    this.transparent = false,
    this.inRows = false,
    required this.child,
  });

  /// The one that gets the keys now, if it is what the viewer looks at.
  static TvScreenState? get front {
    for (final page in _pages.reversed) {
      if (page.isInFront) return page;
    }
    return null;
  }

  static final List<TvScreenState> _pages = [];

  static TvScreenState of(BuildContext context) =>
      context.findAncestorStateOfType<TvScreenState>()!;

  /// What [tint] makes of the background.
  static Color evenColor(BuildContext context, Color? tint) {
    final base = Theme.of(context).colorScheme.surface;
    return tint == null
        ? base
        : Color.alphaBlend(tint.withValues(alpha: 0.18), base);
  }

  @override
  State<TvScreen> createState() => TvScreenState();
}

class TvScreenState extends State<TvScreen> {
  final List<TvZoneState> _zones = [];
  final Map<int, TvZoneState> _lastInColumn = {};
  ModalRoute<Object?>? _route;

  /// The viewer has pressed something: content that arrives later doesn't take
  /// the frame away any more.
  bool _touched = false;

  bool get isInFront => mounted && (_route?.isCurrent ?? true);

  /// Whether the keys reach one of the zones.
  bool get hasFocus => _zones.any((z) => z._node.hasFocus);

  @override
  void initState() {
    super.initState();
    TvScreen._pages.add(this);
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _route = ModalRoute.of(context);
    _settleSoon();
  }

  @override
  void dispose() {
    TvScreen._pages.remove(this);
    super.dispose();
  }

  void _add(TvZoneState zone) {
    _zones.add(zone);
    _settleSoon();
  }

  void _remove(TvZoneState zone) {
    _zones.remove(zone);
    _lastInColumn.removeWhere((_, z) => identical(z, zone));
    _settleSoon();
  }

  bool _settling = false;

  void _settleSoon() {
    if (_settling) return;
    _settling = true;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _settling = false;
      if (mounted) settle();
    });
    WidgetsBinding.instance.ensureVisualUpdate();
  }

  /// Puts the frame where it belongs: on the most important zone there is,
  /// or, once the viewer has moved it, where it was for as long as possible.
  void settle() {
    if (!isInFront) return;
    final open = [
      for (final z in _zones)
        if (z._open) z,
    ];
    if (open.isEmpty) return;
    final current = open.where((z) => z._node.hasFocus).firstOrNull;
    var best = open.first;
    for (final z in open) {
      if (z.widget.priority > best.widget.priority) best = z;
    }
    if (current != null &&
        (_touched || current.widget.priority >= best.widget.priority)) {
      return;
    }
    best.focus();
  }

  /// A new page in the same place: its content gets the frame again.
  void startOver() {
    _touched = false;
    _settleSoon();
  }

  /// Keeps the frame on [column] when what follows loads.
  void touched() => _touched = true;

  /// From [zone] to what lies next to it. Zones are arranged in columns; a
  /// column is left for the zone that was used there last.
  bool _leave(TvZoneState zone, AxisDirection direction) {
    final column = zone.widget.column;
    final open = [
      for (final z in _zones)
        if (z._open && !identical(z, zone)) z,
    ];
    final TvZoneState? next;
    switch (direction) {
      case AxisDirection.up || AxisDirection.down:
        final sign = direction == AxisDirection.down ? 1 : -1;
        final there = [
          for (final z in open)
            if (z.widget.column == column &&
                (z.widget.row - zone.widget.row) * sign > 0)
              z,
        ]..sort((a, b) => (a.widget.row - b.widget.row) * sign);
        next = there.firstOrNull;
      case AxisDirection.left || AxisDirection.right:
        final sign = direction == AxisDirection.right ? 1 : -1;
        final columns = {
          for (final z in open)
            if ((z.widget.column - column) * sign > 0) z.widget.column,
        }.toList()..sort((a, b) => (a - b) * sign);
        if (columns.isEmpty) return false;
        final there = [
          for (final z in open)
            if (z.widget.column == columns.first) z,
        ];
        final last = widget.inRows
            ? there.where((z) => z.widget.row == zone.widget.row).firstOrNull
            : _lastInColumn[columns.first];
        if (last != null && there.contains(last)) {
          next = last;
        } else {
          there.sort((a, b) {
            final by = b.widget.priority - a.widget.priority;
            return by != 0 ? by : a.widget.row - b.widget.row;
          });
          next = there.first;
        }
    }
    if (next == null) return false;
    next.focus(from: direction);
    return true;
  }

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    final content = MediaQuery.withClampedTextScaling(
      minScaleFactor: 1,
      maxScaleFactor: 1.1,
      child: widget.child,
    );
    if (widget.transparent) {
      return Material(type: MaterialType.transparency, child: content);
    }
    final base = colors.surface;
    final even = widget.even || TvPerformance.isLow;
    final tint = even ? null : widget.tint;
    return Scaffold(
      resizeToAvoidBottomInset: false,
      // A single color is drawn once, a gradient anew in every frame
      backgroundColor: even ? TvScreen.evenColor(context, widget.tint) : base,
      body: DecoratedBox(
        decoration: BoxDecoration(
          gradient: tint == null
              ? null
              : LinearGradient(
                  begin: Alignment.topLeft,
                  end: Alignment.bottomRight,
                  colors: [
                    Color.alphaBlend(tint.withValues(alpha: 0.5), base),
                    base,
                  ],
                  stops: const [0, 0.8],
                ),
        ),
        child: SizedBox.expand(child: content),
      ),
    );
  }
}

/// A part of a [TvScreen] the frame moves in by itself: a row of buttons, a
/// list, shelves. It has the keyboard focus as a whole, and keeps track of
/// which of its items the frame is on, so the frame can't get lost when a list
/// loads, reloads or scrolls.
class TvZone extends StatefulWidget {
  /// Where it is on the page: up and down lead to the next [row] in the same
  /// column, left and right to the next column.
  final int column;
  final int row;

  /// Among the zones of a new page, the one with the highest gets the frame.
  final int priority;

  /// Without anything in it, a zone is passed by.
  final bool enabled;

  /// Returns false when nothing is on that side within the zone.
  final bool Function(AxisDirection direction, {required bool held}) onMove;
  final VoidCallback? onOk;

  /// OK held down, or the menu key.
  final VoidCallback? onMenu;

  /// The frame came in from the opposite side of [from]; null when it was put
  /// here.
  final ValueChanged<AxisDirection?>? onEnter;
  final ValueChanged<bool>? onFocus;
  final Widget Function(BuildContext context, bool focused) builder;

  const TvZone({
    super.key,
    this.column = 0,
    this.row = 0,
    this.priority = 0,
    this.enabled = true,
    required this.onMove,
    this.onOk,
    this.onMenu,
    this.onEnter,
    this.onFocus,
    required this.builder,
  });

  @override
  State<TvZone> createState() => TvZoneState();
}

class TvZoneState extends State<TvZone> {
  late final FocusNode _node = FocusNode(
    debugLabel: 'tv-zone ${widget.column}/${widget.row}',
  );
  late final TvScreenState _page;

  /// Held down for this long, OK opens the menu.
  static const Duration holdTime = Duration(milliseconds: 550);

  /// The fastest a held arrow key moves the frame.
  static const Duration _repeat = Duration(milliseconds: 75);

  /// Something to go to, on a page that shows.
  bool get _open => widget.enabled && _active;
  bool _active = true;

  Timer? _hold;
  bool _down = false;
  final Stopwatch _sinceMove = Stopwatch()..start();

  @override
  void initState() {
    super.initState();
    _page = TvScreen.of(context).._add(this);
    _node.addListener(_onFocus);
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final active = TvActivePage.of(context);
    if (active == _active) return;
    _active = active;
    _page._settleSoon();
  }

  @override
  void didUpdateWidget(TvZone oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.enabled != widget.enabled ||
        oldWidget.priority != widget.priority) {
      _page._settleSoon();
    }
  }

  @override
  void dispose() {
    _hold?.cancel();
    _page._remove(this);
    _node.dispose();
    super.dispose();
  }

  void focus({AxisDirection? from}) {
    widget.onEnter?.call(from);
    _node.requestFocus();
  }

  bool _focused = false;

  void _onFocus() {
    if (_node.hasFocus) _page._lastInColumn[widget.column] = this;
    // Typing in a field inside keeps the zone marked
    if (_focused == _node.hasFocus) return;
    if (!_node.hasFocus) _cancel();
    setState(() => _focused = _node.hasFocus);
    widget.onFocus?.call(_focused);
  }

  void _cancel() {
    _hold?.cancel();
    _hold = null;
    _down = false;
  }

  static final _okKeys = {
    LogicalKeyboardKey.select,
    LogicalKeyboardKey.enter,
    LogicalKeyboardKey.numpadEnter,
    LogicalKeyboardKey.gameButtonA,
  };

  static AxisDirection? directionOf(LogicalKeyboardKey key) => switch (key) {
    LogicalKeyboardKey.arrowLeft => AxisDirection.left,
    LogicalKeyboardKey.arrowRight => AxisDirection.right,
    LogicalKeyboardKey.arrowUp => AxisDirection.up,
    LogicalKeyboardKey.arrowDown => AxisDirection.down,
    _ => null,
  };

  KeyEventResult _onKey(FocusNode node, KeyEvent event) {
    // A text field inside is being typed in
    if (!node.hasPrimaryFocus) return KeyEventResult.ignored;
    final key = event.logicalKey;
    if (directionOf(key) case final direction?) {
      if (event is! KeyUpEvent) {
        move(direction, held: event is KeyRepeatEvent);
      }
      return KeyEventResult.handled;
    }
    if (_okKeys.contains(key)) {
      _onOkKey(event);
      return KeyEventResult.handled;
    }
    if (key == LogicalKeyboardKey.contextMenu && widget.onMenu != null) {
      if (event is KeyDownEvent) widget.onMenu!();
      return KeyEventResult.handled;
    }
    return KeyEventResult.ignored;
  }

  void move(AxisDirection direction, {bool held = false}) {
    _cancel();
    if (held && _sinceMove.elapsed < _repeat) return;
    _sinceMove.reset();
    _page._touched = true;
    if (widget.onMove(direction, held: held)) return;
    // A held key stops at the end of a list instead of leaving it
    if (held) return;
    _page._leave(this, direction);
  }

  void _onHeld() {
    if (!_down || !mounted) return;
    _cancel();
    widget.onMenu?.call();
  }

  void _onOkKey(KeyEvent event) {
    switch (event) {
      case KeyDownEvent():
        _page._touched = true;
        if (widget.onMenu == null) {
          widget.onOk?.call();
          return;
        }
        _down = true;
        _hold?.cancel();
        _hold = Timer(holdTime, _onHeld);
      case KeyRepeatEvent():
        // The system's own idea of a long press
        _onHeld();
      case KeyUpEvent():
        // Without a press here first, it belongs to what opened this page
        if (!_down) return;
        _cancel();
        widget.onOk?.call();
    }
  }

  @override
  Widget build(BuildContext context) => Focus(
    focusNode: _node,
    canRequestFocus: _open,
    onKeyEvent: _onKey,
    child: widget.builder(context, _focused),
  );
}

/// Tells the zones of a page that is kept but not shown.
class TvActivePage extends InheritedWidget {
  final bool active;

  const TvActivePage({super.key, required this.active, required super.child});

  static bool of(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<TvActivePage>()?.active ??
      true;

  @override
  bool updateShouldNotify(TvActivePage old) => old.active != active;
}

/// Which item of a zone the frame is on. Items listen to it on their own, so
/// moving the frame rebuilds two of them and not the whole page.
class TvSelection extends ChangeNotifier {
  int row;
  int index;
  bool focused = false;

  TvSelection({this.row = 0, this.index = 0});

  void set({int? row, int? index, bool? focused}) {
    final r = row ?? this.row;
    final i = index ?? this.index;
    final f = focused ?? this.focused;
    if (r == this.row && i == this.index && f == this.focused) return;
    this.row = r;
    this.index = i;
    this.focused = f;
    notifyListeners();
  }

  bool isOn(int row, int index) =>
      focused && this.row == row && this.index == index;
}

/// Builds one item, again only when the frame comes or goes.
class TvSelected extends StatefulWidget {
  final TvSelection selection;
  final int row;
  final int index;
  final Widget Function(BuildContext context, bool selected) builder;

  const TvSelected({
    super.key,
    required this.selection,
    this.row = 0,
    required this.index,
    required this.builder,
  });

  @override
  State<TvSelected> createState() => _TvSelectedState();
}

class _TvSelectedState extends State<TvSelected> {
  late bool _on;

  bool get _now => widget.selection.isOn(widget.row, widget.index);

  @override
  void initState() {
    super.initState();
    _on = _now;
    widget.selection.addListener(_check);
  }

  @override
  void didUpdateWidget(TvSelected oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (!identical(oldWidget.selection, widget.selection)) {
      oldWidget.selection.removeListener(_check);
      widget.selection.addListener(_check);
    }
    _on = _now;
  }

  @override
  void dispose() {
    widget.selection.removeListener(_check);
    super.dispose();
  }

  void _check() {
    if (_on != _now) setState(() => _on = _now);
  }

  @override
  Widget build(BuildContext context) => widget.builder(context, _on);
}

/// Scrolls so that the frame's item, from [start] to [end], is on screen with
/// [lead] to spare on both sides.
void tvReveal(
  ScrollController controller,
  double start,
  double end, {
  required double lead,
  required bool held,
}) {
  if (!controller.hasClients) return;
  final position = controller.position;
  if (!position.hasContentDimensions) return;
  final view = position.viewportDimension;
  var to = position.pixels;
  if (end + lead - to > view) to = end + lead - view;
  if (start - lead < to) to = start - lead;
  tvScrollTo(controller, to, held: held);
}

void tvScrollTo(ScrollController controller, double to, {required bool held}) {
  if (!controller.hasClients) return;
  final position = controller.position;
  final target = to.clamp(position.minScrollExtent, position.maxScrollExtent);
  if ((target - position.pixels).abs() < 0.5) return;
  unawaited(
    controller.animateTo(
      target.toDouble(),
      duration: Duration(milliseconds: held ? 110 : 220),
      curve: held ? Curves.linear : Curves.easeOutCubic,
    ),
  );
}
