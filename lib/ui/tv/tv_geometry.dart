import 'dart:math' as math;
import 'dart:ui';

import 'package:flutter/widgets.dart' show AxisDirection;

/// Which of several rectangles lies next to another one in a direction, the
/// way Android moves the focus on a TV (android.view.FocusFinder): things
/// straight ahead win over things to the side, then the closer one wins.
abstract final class TvGeometry {
  /// The best of [candidates] from [from] towards [direction]; null when
  /// nothing lies there.
  static T? nearest<T>(
    Rect from,
    Iterable<T> candidates,
    Rect Function(T) rectOf,
    AxisDirection direction,
  ) {
    T? best;
    for (final candidate in candidates) {
      final rect = rectOf(candidate);
      if (!_lies(from, rect, direction)) continue;
      if (best == null || _better(from, rect, rectOf(best), direction)) {
        best = candidate;
      }
    }
    return best;
  }

  /// The space between the facing edges, 0 when they overlap.
  static double gap(Rect from, Rect to, AxisDirection direction) =>
      math.max(0, switch (direction) {
        AxisDirection.left => from.left - to.right,
        AxisDirection.right => to.left - from.right,
        AxisDirection.up => from.top - to.bottom,
        AxisDirection.down => to.top - from.bottom,
      });

  static bool _lies(
    Rect from,
    Rect to,
    AxisDirection direction,
  ) => switch (direction) {
    AxisDirection.left =>
      (from.right > to.right || from.left >= to.right) && from.left > to.left,
    AxisDirection.right =>
      (from.left < to.left || from.right <= to.left) && from.right < to.right,
    AxisDirection.up =>
      (from.bottom > to.bottom || from.top >= to.bottom) && from.top > to.top,
    AxisDirection.down =>
      (from.top < to.top || from.bottom <= to.top) && from.bottom < to.bottom,
  };

  static bool _better(Rect from, Rect a, Rect b, AxisDirection direction) {
    if (_beats(from, a, b, direction)) return true;
    if (_beats(from, b, a, direction)) return false;
    return _distance(from, a, direction) < _distance(from, b, direction);
  }

  /// [a] is straight ahead and [b] is not, and nothing speaks for [b].
  static bool _beats(Rect from, Rect a, Rect b, AxisDirection direction) {
    if (!_ahead(from, a, direction) || _ahead(from, b, direction)) return false;
    final bIsBeyond = switch (direction) {
      AxisDirection.left => from.left >= b.right,
      AxisDirection.right => from.right <= b.left,
      AxisDirection.up => from.top >= b.bottom,
      AxisDirection.down => from.bottom <= b.top,
    };
    if (!bIsBeyond) return true;
    // Sideways, straight ahead always wins: that is the same row
    if (direction == AxisDirection.left || direction == AxisDirection.right) {
      return true;
    }
    final bFar = switch (direction) {
      AxisDirection.up => from.top - b.top,
      _ => b.bottom - from.bottom,
    };
    return gap(from, a, direction) < math.max(1, bFar);
  }

  static bool _ahead(Rect from, Rect to, AxisDirection direction) =>
      switch (direction) {
        AxisDirection.left ||
        AxisDirection.right => to.bottom > from.top && to.top < from.bottom,
        AxisDirection.up ||
        AxisDirection.down => to.right > from.left && to.left < from.right,
      };

  static double _distance(Rect from, Rect to, AxisDirection direction) {
    final along = gap(from, to, direction);
    final sideways =
        direction == AxisDirection.left || direction == AxisDirection.right;
    // Something as wide as the page has everything above it straight ahead:
    // which of it is closer to the middle only decides between equals
    final across = sideways
        ? math.max(from.top - to.bottom, to.top - from.bottom)
        : math.max(from.left - to.right, to.left - from.right);
    final offCenter = sideways
        ? from.center.dy - to.center.dy
        : from.center.dx - to.center.dx;
    return 13 * along * along +
        math.pow(math.max(0, across), 2) +
        0.05 * offCenter * offCenter;
  }
}
