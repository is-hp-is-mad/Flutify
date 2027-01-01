import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';

import 'tv_markers.dart';

enum TvTargetKind { button, field, slider, webPage }

/// How much a place belongs to the page itself, for where a new page puts the
/// frame: its content first, then its own header, then the parts around it.
enum TvPlace { content, header, chrome, player }

/// Something the remote control can go to: whatever reacts to a tap.
class TvTarget {
  final Element element;
  final RenderBox box;
  final Rect rect;
  final TvTargetKind kind;
  final TvPlace place;

  /// The target this one lies in, like the track row around a heart.
  TvTarget? parent;

  /// The scrolling areas around it, from the inside out.
  final List<ScrollableState> scrollers;

  /// Stays the same for everything on one page.
  final Object? page;

  TvTarget._({
    required this.element,
    required this.box,
    required this.rect,
    required this.kind,
    required this.place,
    required this.parent,
    required this.scrollers,
    required this.page,
  });

  /// Closes its page, going by its icon: a new page should not start there.
  bool get leavesPage {
    var leaves = false;
    void visit(Element element) {
      if (element.widget case Icon(:final icon)) {
        leaves = leaves || _leavingIcons.contains(icon);
      }
      if (!leaves) element.visitChildren(visit);
    }

    if (kind == TvTargetKind.button && rect.width < 80) visit(element);
    return leaves;
  }

  static final _leavingIcons = {
    Icons.arrow_back,
    Icons.arrow_back_rounded,
    Icons.arrow_back_ios_new_rounded,
    Icons.keyboard_arrow_down_rounded,
    Icons.close_rounded,
  };

  bool isInside(TvTarget other) {
    for (var p = parent; p != null; p = p.parent) {
      if (identical(p, other)) return true;
    }
    return false;
  }
}

/// Everything on screen the remote control can go to at one moment.
///
/// It is read from the widget tree each time a key is pressed: anything that
/// can be tapped counts, so pages and controls need nothing of their own to
/// work on a TV.
class TvTargets {
  final List<TvTarget> all = [];

  /// What takes the keys on the page in front, see [TvKeys].
  ValueChanged<KeyEvent>? keys;

  /// Every scrolling area, with the page it is on.
  final List<(ScrollableState, Object?)> scrollers = [];

  final Map<RenderObject, TvTarget> _byBox = {};
  final int viewId;
  final Rect screen;

  /// Larger areas are not things to choose but backgrounds that close
  /// something, or pages that show their controls when tapped.
  static const double _largestShare = 0.5;

  /// The same goes for what holds more than these, like the card with all the
  /// playback controls. A track row has a few buttons of its own.
  static const int _mostInside = 6;

  TvTargets.find(Element root, {required this.viewId, required this.screen}) {
    _visit(root, const _Surroundings());
    final inside = <TvTarget, int>{};
    for (final target in all) {
      if (target.parent case final parent?) {
        inside[parent] = (inside[parent] ?? 0) + 1;
      }
    }
    inside.removeWhere((_, count) => count <= _mostInside);
    if (inside.isEmpty) return;
    for (final target in all) {
      while (inside.containsKey(target.parent)) {
        target.parent = target.parent!.parent;
      }
    }
    all.removeWhere(inside.containsKey);
    _byBox.removeWhere((_, target) => inside.containsKey(target));
  }

  void _visit(Element element, _Surroundings around) {
    final widget = element.widget;
    switch (widget) {
      // Pages below the one in front, and tabs that are not selected
      case TickerMode(enabled: false) ||
          Offstage(offstage: true) ||
          AbsorbPointer(absorbing: true) ||
          SliverIgnorePointer(ignoring: true):
        return;
      case IgnorePointer(:final ignoring):
        // Each scrolling area has one of its own that is on while it moves,
        // and its widget may still say so long after that
        if (ignoring && !around.inScroller) return;
        around = around.copyWith(inScroller: false);
      case TvKeys(:final onKey?):
        keys = onKey;
      case TvChrome(:final player):
        around = around.copyWith(
          place: player ? TvPlace.player : TvPlace.chrome,
        );
      case AppBar() || SliverAppBar():
        if (around.place == TvPlace.content) {
          around = around.copyWith(place: TvPlace.header);
        }
      case PageStorage():
        // Each route has its own
        around = around.copyWith(page: widget.bucket);
    }
    if (_isKeptAside(element)) return;

    final kind = _kindOf(widget);
    if (kind != null) {
      final target = _add(element, kind, around);
      if (kind != TvTargetKind.button) return;
      if (target != null) around = around.copyWith(parent: target);
    }
    if (element is StatefulElement) {
      final state = element.state;
      if (state is ScrollableState) {
        scrollers.add((state, around.page));
        around = around.copyWith(
          scrollers: [state, ...around.scrollers],
          inScroller: true,
        );
      }
    }
    element.visitChildren((child) => _visit(child, around));
  }

  /// List items that are kept but not shown.
  static bool _isKeptAside(Element element) {
    if (element is! RenderObjectElement) return false;
    final data = element.renderObject.parentData;
    return data is KeepAliveParentDataMixin && data.keptAlive;
  }

  static TvTargetKind? _kindOf(Widget widget) => switch (widget) {
    TextField(:final enabled, :final readOnly)
        when (enabled ?? true) && !readOnly =>
      TvTargetKind.field,
    Slider(:final onChanged) when onChanged != null => TvTargetKind.slider,
    TvAdjustable(:final onChanged) when onChanged != null =>
      TvTargetKind.slider,
    // What a web page can be clicked on is not known to Flutter, so a pointer
    // moves on it
    AndroidView() || PlatformViewLink() => TvTargetKind.webPage,
    InkResponse(:final onTap, :final onTapUp)
        when onTap != null || onTapUp != null =>
      TvTargetKind.button,
    GestureDetector(:final onTap, :final onTapUp)
        when onTap != null || onTapUp != null =>
      TvTargetKind.button,
    _ => null,
  };

  TvTarget? _add(Element element, TvTargetKind kind, _Surroundings around) {
    final box = element.findRenderObject();
    if (box is! RenderBox || !box.attached || !box.hasSize) return null;
    final rect = rectOf(box);
    if (rect == null || rect.width < 8 || rect.height < 8) return null;
    final parent = around.parent;
    // Buttons are made of several layers that react to the same tap
    if (parent != null && _same(parent.rect, rect)) {
      _byBox[box] = parent;
      return null;
    }
    if (kind == TvTargetKind.button &&
        rect.width * rect.height >
            screen.width * screen.height * _largestShare) {
      return null;
    }
    final target = TvTarget._(
      element: element,
      box: box,
      rect: rect,
      kind: kind,
      place: around.place,
      parent: parent,
      scrollers: around.scrollers,
      page: around.page,
    );
    all.add(target);
    _byBox[box] = target;
    return target;
  }

  static bool _same(Rect a, Rect b) =>
      (a.left - b.left).abs() < 2 &&
      (a.top - b.top).abs() < 2 &&
      (a.right - b.right).abs() < 2 &&
      (a.bottom - b.bottom).abs() < 2;

  /// Where [box] is on screen; null when it isn't laid out.
  static Rect? rectOf(RenderBox box) {
    if (!box.attached || !box.hasSize) return null;
    final rect = MatrixUtils.transformRect(
      box.getTransformTo(null),
      Offset.zero & box.size,
    );
    return rect.isFinite ? rect : null;
  }

  /// The part of [target] that the scrolling areas around it show, up to but
  /// not including [until].
  static Rect shown(TvTarget target, {ScrollableState? until}) {
    var rect = target.rect;
    for (final scroller in target.scrollers) {
      if (identical(scroller, until)) break;
      final area = areaOf(scroller);
      if (area != null) rect = rect.intersect(area);
    }
    return rect;
  }

  static Rect? areaOf(ScrollableState scroller) {
    if (!scroller.mounted) return null;
    final box = scroller.context.findRenderObject();
    return box is RenderBox ? rectOf(box) : null;
  }

  /// A point where a tap reaches [target] and nothing else; null when it is
  /// covered or outside of the screen.
  Offset? aim(TvTarget target) {
    final rect = shown(target).intersect(screen);
    if (rect.width < 4 || rect.height < 4) return null;
    final inset = Offset(
      (rect.width / 2).clamp(0, 20),
      (rect.height / 2).clamp(0, 12),
    );
    for (final point in [
      rect.center,
      Offset(rect.left + rect.width * 0.25, rect.center.dy),
      Offset(rect.left + inset.dx, rect.center.dy),
      Offset(rect.right - inset.dx, rect.center.dy),
      Offset(rect.center.dx, rect.top + inset.dy),
      Offset(rect.center.dx, rect.bottom - inset.dy),
    ]) {
      if (identical(at(point), target)) return point;
    }
    return null;
  }

  /// The target that a tap at [point] reaches.
  TvTarget? at(Offset point) {
    final result = HitTestResult();
    RendererBinding.instance.hitTestInView(result, point, viewId);
    for (final entry in result.path) {
      final target = _byBox[entry.target];
      if (target != null) return target;
    }
    return null;
  }

  /// Finds a target again after the tree was read anew.
  TvTarget? again(Element element) {
    for (final target in all) {
      if (identical(target.element, element)) return target;
    }
    return null;
  }
}

class _Surroundings {
  final TvPlace place;
  final TvTarget? parent;
  final List<ScrollableState> scrollers;
  final Object? page;

  /// Between a scrolling area and its own [IgnorePointer].
  final bool inScroller;

  const _Surroundings({
    this.place = TvPlace.content,
    this.parent,
    this.scrollers = const [],
    this.page,
    this.inScroller = false,
  });

  _Surroundings copyWith({
    TvPlace? place,
    TvTarget? parent,
    List<ScrollableState>? scrollers,
    Object? page,
    bool? inScroller,
  }) => _Surroundings(
    place: place ?? this.place,
    parent: parent ?? this.parent,
    scrollers: scrollers ?? this.scrollers,
    page: page ?? this.page,
    inScroller: inScroller ?? this.inScroller,
  );
}
