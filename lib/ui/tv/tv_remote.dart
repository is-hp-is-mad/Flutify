import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/scheduler.dart';
import 'package:flutter/services.dart';

import '../../core/platform/tv_mode.dart';
import '../../core/utils/orientation_policy.dart';
import 'tv_geometry.dart';
import 'tv_markers.dart';
import 'tv_screen.dart';
import 'tv_targets.dart';

/// The keys for playback on a remote control. They work on every page.
abstract interface class TvPlaybackKeys {
  void playPause();
  void play();
  void pause();
  void next();
  void previous();
  void seekBy(Duration offset);
}

/// Makes the whole app usable with a remote control: arrow keys, OK, Back and
/// the playback keys.
///
/// A frame marks one thing on screen ([TvTargets] finds what there is). The
/// arrow keys move it to what lies next to it, scrolling where needed, and OK
/// taps it; held down, it is a long press. Taps are real pointer events, and a
/// mouse that isn't there follows the frame, so everything reacts as it does
/// to a finger or a mouse: buttons that a track row only shows under the
/// mouse, controls that hide after a while, and so on.
///
/// - Sliders: left and right change them.
/// - Left and right, where nothing is on that side: to the player bar.
/// - Text fields: OK opens the system's keyboard.
/// - Web pages: a pointer that moves freely, see [_FreePointer].
/// - A page can take the keys itself with `TvKeys`.
///
/// Does nothing, and adds nothing to the screen, outside of [TvMode]. Using a
/// real mouse or finger hides the frame until the next key.
class TvRemote extends StatefulWidget {
  final Widget child;

  /// Looked up when a key is pressed, with a context below the providers.
  final TvPlaybackKeys? Function(BuildContext context)? playback;

  const TvRemote({super.key, required this.child, this.playback});

  @override
  State<TvRemote> createState() => TvRemoteState();
}

@visibleForTesting
class TvRemoteState extends State<TvRemote> with WidgetsBindingObserver {
  final GlobalKey _content = GlobalKey(debugLabel: 'tv-content');

  /// Where the frame is drawn; null while it is hidden.
  final ValueNotifier<Rect?> _frame = ValueNotifier(null);
  final ValueNotifier<Offset?> _pointer = ValueNotifier(null);

  /// What the frame was on, oldest first; the last one is the current one.
  final List<_Place> _places = [];
  _Place? get _current => _places.lastOrNull;

  bool get _active => TvMode.isActive;
  bool _hidden = false;
  bool _following = false;

  @visibleForTesting
  Rect? get frame => _frame.value;
  @visibleForTesting
  Offset? get pointer => _pointer.value;
  @visibleForTesting
  Element? get currentElement => _current?.element;

  @override
  void initState() {
    super.initState();
    if (!TvMode.possible) return;
    FocusManager.instance.addEarlyKeyEventHandler(_onKey);
    TvMode.active.addListener(_onModeChanged);
    WidgetsBinding.instance.addObserver(this);
    unawaited(TvMode.initialize());
    if (_active) _onModeChanged();
  }

  @override
  void dispose() {
    FocusManager.instance.removeEarlyKeyEventHandler(_onKey);
    TvMode.active.removeListener(_onModeChanged);
    WidgetsBinding.instance.removeObserver(this);
    _settleTimer?.cancel();
    _sliderTimer?.cancel();
    if (_listening) {
      GestureBinding.instance.pointerRouter.removeGlobalRoute(_onPointer);
    }
    _pointerAnimation?.cancel();
    _frame.dispose();
    _pointer.dispose();
    super.dispose();
  }

  bool _listening = false;

  void _onModeChanged() {
    unawaited(OrientationPolicy.apply());
    if (!_active) {
      _places.clear();
      _frame.value = null;
      return;
    }
    if (!_listening) {
      _listening = true;
      GestureBinding.instance.pointerRouter.addGlobalRoute(_onPointer);
    }
    _follow();
    _settleSoon(const Duration(milliseconds: 400));
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) {
      unawaited(TvMode.initialize());
    } else {
      _release(cancel: true);
    }
  }

  // ---------------------------------------------------------------------------
  // Keys
  // ---------------------------------------------------------------------------

  static final _okKeys = {
    LogicalKeyboardKey.select,
    LogicalKeyboardKey.enter,
    LogicalKeyboardKey.numpadEnter,
    LogicalKeyboardKey.gameButtonA,
  };

  static AxisDirection? _directionOf(LogicalKeyboardKey key) => switch (key) {
    LogicalKeyboardKey.arrowLeft => AxisDirection.left,
    LogicalKeyboardKey.arrowRight => AxisDirection.right,
    LogicalKeyboardKey.arrowUp => AxisDirection.up,
    LogicalKeyboardKey.arrowDown => AxisDirection.down,
    _ => null,
  };

  KeyEventResult _onKey(KeyEvent event) {
    final key = event.logicalKey;
    // Only remote controls have this key: a box that didn't say it is a TV
    if (!_active && key == LogicalKeyboardKey.select && TvMode.possible) {
      TvMode.activate();
    }
    if (!_active || !mounted) return KeyEventResult.ignored;
    if (_onPlaybackKey(event)) return KeyEventResult.handled;

    final direction = _directionOf(key);
    final ok = _okKeys.contains(key);
    if (direction == null && !ok) return KeyEventResult.ignored;
    // A real keyboard: Enter ends typing
    if (ok && key != LogicalKeyboardKey.select && _typing) {
      return KeyEventResult.ignored;
    }
    // Pages made for a TV have their own way of moving around
    if (TvScreen.front case final page?) {
      if (!page.hasFocus && !_typing) page.settle();
      return KeyEventResult.ignored;
    }
    final wasHidden = _hidden;
    _hidden = false;
    final targets = _find();
    if (targets == null) return KeyEventResult.ignored;
    if (targets.keys case final keys?) {
      keys(event);
      return KeyEventResult.handled;
    }

    if (ok) {
      switch (event) {
        case KeyDownEvent():
          _press(targets, wasHidden: wasHidden);
        case KeyUpEvent():
          _release();
      }
      return KeyEventResult.handled;
    }
    if (event is KeyUpEvent) {
      _pointerAnimation?.release(direction!);
    } else if (wasHidden) {
      // Only shows where the frame is
      _settle(targets, patient: false);
    } else {
      _release(cancel: true);
      _move(targets, direction!, held: event is KeyRepeatEvent);
    }
    return KeyEventResult.handled;
  }

  bool get _typing {
    final context = FocusManager.instance.primaryFocus?.context;
    return context != null &&
        (context.widget is EditableText ||
            context.findAncestorWidgetOfExactType<EditableText>() != null);
  }

  bool _onPlaybackKey(KeyEvent event) {
    final action = switch (event.logicalKey) {
      LogicalKeyboardKey.mediaPlayPause => (TvPlaybackKeys k) => k.playPause(),
      LogicalKeyboardKey.mediaPlay => (TvPlaybackKeys k) => k.play(),
      LogicalKeyboardKey.mediaPause ||
      LogicalKeyboardKey.mediaStop => (TvPlaybackKeys k) => k.pause(),
      LogicalKeyboardKey.mediaTrackNext => (TvPlaybackKeys k) => k.next(),
      LogicalKeyboardKey.mediaTrackPrevious =>
        (TvPlaybackKeys k) => k.previous(),
      LogicalKeyboardKey.mediaFastForward => (TvPlaybackKeys k) => k.seekBy(
        const Duration(seconds: 10),
      ),
      LogicalKeyboardKey.mediaRewind => (TvPlaybackKeys k) => k.seekBy(
        const Duration(seconds: -10),
      ),
      _ => null,
    };
    if (action == null) return false;
    final keys = widget.playback?.call(context);
    if (keys == null) return false;
    final seeks =
        event.logicalKey == LogicalKeyboardKey.mediaFastForward ||
        event.logicalKey == LogicalKeyboardKey.mediaRewind;
    if (event is KeyDownEvent || (seeks && event is KeyRepeatEvent)) {
      action(keys);
    }
    return true;
  }

  // ---------------------------------------------------------------------------
  // Moving the frame
  // ---------------------------------------------------------------------------

  TvTargets? _find() {
    final root = _content.currentContext;
    if (root is! Element) return null;
    final size = MediaQuery.maybeSizeOf(context);
    if (size == null || size.isEmpty) return null;
    return TvTargets.find(
      root,
      viewId: View.of(context).viewId,
      screen: Offset.zero & size,
    );
  }

  DateTime _lastMove = DateTime.fromMillisecondsSinceEpoch(0);

  void _move(TvTargets targets, AxisDirection direction, {bool held = false}) {
    // Held down, the key repeats faster than lists can follow
    final now = DateTime.now();
    if (held && now.difference(_lastMove).inMilliseconds < 90) return;
    _lastMove = now;
    _pageBefore = null;

    final element = _current?.element;
    final from = element == null ? null : targets.again(element);
    if (from == null || (!_scrolling && targets.aim(from) == null)) {
      _settle(targets, patient: false);
      return;
    }
    if (_pointer.value != null) {
      _movePointer(from, direction);
      return;
    }
    final sideways = axisDirectionToAxis(direction) == Axis.horizontal;
    if (from.kind == TvTargetKind.slider && sideways) {
      _adjust(from, direction == AxisDirection.right ? 1 : -1);
      return;
    }
    if (_typing) FocusManager.instance.primaryFocus?.unfocus();

    // Things on the current one: a track's heart and menu button
    if (direction == AxisDirection.right) {
      final inner = [
        for (final t in targets.all)
          if (identical(t.parent, from) && targets.aim(t) != null) t,
      ]..sort((a, b) => a.rect.left.compareTo(b.rect.left));
      if (inner.isNotEmpty) return _select(targets, inner.first);
    }
    final around = from.parent;
    if (around != null) {
      final next = TvGeometry.nearest(
        from.rect,
        targets.all.where(
          (t) => identical(t.parent, around) && targets.aim(t) != null,
        ),
        (t) => t.rect,
        direction,
      );
      if (next != null) return _select(targets, next);
      if (direction == AxisDirection.left && targets.aim(around) != null) {
        return _select(targets, around);
      }
    }
    final start = around ?? from;
    final rect = sideways ? start.rect : from.rect;
    bool outer(TvTarget t) =>
        !identical(t, start) &&
        !t.isInside(start) &&
        (t.parent == null || start.isInside(t.parent!));

    // In the scrolling areas around it, from the inside out: what comes next
    // may still be outside of the screen
    for (final scroller in start.scrollers) {
      if (!scroller.mounted) continue;
      final area = TvTargets.areaOf(scroller);
      if (area == null) continue;
      final along = scroller.position.axis == axisDirectionToAxis(direction);
      if (!along) continue;
      final next = TvGeometry.nearest(
        rect,
        targets.all.where((t) {
          if (!outer(t) || !t.scrollers.contains(scroller)) return false;
          final shown = TvTargets.shown(t, until: scroller);
          return shown.width >= 4 && shown.height >= 4;
        }),
        (t) => t.rect,
        direction,
      );
      final room = _room(scroller, direction);
      final length = along && !sideways ? area.height : area.width;
      if (next != null) {
        final gap = TvGeometry.gap(rect, next.rect, direction);
        // Something to read in between: don't jump over it
        if (gap > length * 0.7 && room > 1) {
          _scrollBy(scroller, direction, length * 0.5, held: held);
        } else {
          _select(targets, next, held: held);
        }
        return;
      }
      if (room > 1) {
        _scrollBy(scroller, direction, length * 0.5, held: held);
        return;
      }
    }

    // The player bar lies over the page: what shows above it is not beside it
    final onPlayer = start.place == TvPlace.player;
    final rest = {
      for (final t in targets.all)
        if (outer(t) && (!sideways || (t.place == TvPlace.player) == onPlayer))
          t,
    };
    while (true) {
      var next = TvGeometry.nearest(rect, rest, TvTargets.shown, direction);
      if (next == null) break;
      if (sideways && next.kind == TvTargetKind.slider) {
        // Left and right would end there: a button in the same row goes first
        final button = TvGeometry.nearest(
          rect,
          rest.where((t) => t.kind != TvTargetKind.slider),
          TvTargets.shown,
          direction,
        );
        if (button != null &&
            button.rect.top < rect.bottom &&
            button.rect.bottom > rect.top) {
          next = button;
        }
      }
      if (targets.aim(next) != null) return _select(targets, next, held: held);
      rest.remove(next);
    }
    if (sideways && from.place != TvPlace.player && !held) {
      final player = [
        for (final t in targets.all)
          if (t.place == TvPlace.player && t.parent == null) t,
      ]..sort((a, b) => a.rect.left.compareTo(b.rect.left));
      for (final t in player) {
        if (targets.aim(t) != null) return _select(targets, t);
      }
    }
    _scrollPage(targets, from, direction, held: held);
  }

  /// Nothing to go to: a page with only text below its buttons.
  void _scrollPage(
    TvTargets targets,
    TvTarget from,
    AxisDirection direction, {
    required bool held,
  }) {
    ScrollableState? largest;
    var size = 0.0;
    for (final (scroller, page) in targets.scrollers) {
      if (page != from.page || !scroller.mounted) continue;
      if (scroller.position.axis != axisDirectionToAxis(direction)) continue;
      if (_room(scroller, direction) <= 1) continue;
      final area = TvTargets.areaOf(scroller)?.intersect(targets.screen);
      if (area == null || area.width <= 0 || area.height <= 0) continue;
      if (area.width * area.height <= size) continue;
      size = area.width * area.height;
      largest = scroller;
    }
    if (largest == null) return;
    final by = largest.position.viewportDimension * 0.5;
    _scrollBy(largest, direction, by, held: held);
  }

  void _select(TvTargets targets, TvTarget target, {bool held = false}) {
    final old = _current;
    _leavePointer();
    _finishAdjusting();
    // The way back after closing a page leads over what opened it
    if (old != null && !old.opened) _places.removeLast();
    _places.add(_Place(target));
    if (_places.length > 32) _places.removeAt(0);
    _frame.value = target.rect;
    _reveal(target, held: held);
    final aim = targets.aim(target);
    if (aim != null) _hover(aim);
    if (target.kind == TvTargetKind.webPage) _enterPointer(target);
  }

  // ---------------------------------------------------------------------------
  // Scrolling
  // ---------------------------------------------------------------------------

  static const Duration _scrollTime = Duration(milliseconds: 220);
  DateTime _scrollingUntil = DateTime.fromMillisecondsSinceEpoch(0);
  bool get _scrolling => DateTime.now().isBefore(_scrollingUntil);

  /// How far [scroller] can still go towards [direction].
  static double _room(ScrollableState scroller, AxisDirection direction) {
    final position = scroller.position;
    if (!position.hasContentDimensions || !position.hasPixels) return 0;
    return position.axisDirection == direction
        ? position.maxScrollExtent - position.pixels
        : position.pixels - position.minScrollExtent;
  }

  void _scrollBy(
    ScrollableState scroller,
    AxisDirection direction,
    double by, {
    required bool held,
  }) {
    final position = scroller.position;
    final sign = position.axisDirection == direction ? 1 : -1;
    _scrollTo(position, position.pixels + sign * by, held: held);
  }

  void _scrollTo(ScrollPosition position, double to, {required bool held}) {
    final target = to.clamp(position.minScrollExtent, position.maxScrollExtent);
    if ((target - position.pixels).abs() < 1) return;
    final time = held ? _scrollTime ~/ 2 : _scrollTime;
    _scrollingUntil = DateTime.now().add(
      time + const Duration(milliseconds: 60),
    );
    unawaited(
      position.animateTo(target, duration: time, curve: Curves.easeOutCubic),
    );
  }

  /// Scrolls until [target] is well inside every area around it, so that what
  /// comes after it shows as well.
  void _reveal(TvTarget target, {required bool held}) {
    RenderObject inside = target.box;
    for (final scroller in target.scrollers) {
      if (!scroller.mounted) return;
      final position = scroller.position;
      final viewport = RenderAbstractViewport.maybeOf(inside);
      if (viewport == null || !position.hasContentDimensions) return;
      final length = position.viewportDimension;
      final vertical = position.axis == Axis.vertical;
      final media = scroller.context
          .getInheritedWidgetOfExactType<MediaQuery>()
          ?.data;
      final before = vertical ? length * 0.2 : 56.0;
      final after = vertical
          ? math.max(length * 0.2, (media?.padding.bottom ?? 0) + 24)
          : 56.0;
      final first = viewport.getOffsetToReveal(target.box, 0).offset - before;
      final last = viewport.getOffsetToReveal(target.box, 1).offset + after;
      var to = position.pixels;
      if (to < last) to = last;
      if (to > first) to = first;
      _scrollTo(position, to, held: held);
      final outer = scroller.context.findRenderObject();
      if (outer == null) return;
      inside = outer;
    }
  }

  // ---------------------------------------------------------------------------
  // Following what the frame is on
  // ---------------------------------------------------------------------------

  void _follow() {
    if (_following) return;
    _following = true;
    SchedulerBinding.instance.addPostFrameCallback(_onFrame);
  }

  DateTime _lastLook = DateTime.fromMillisecondsSinceEpoch(0);
  Timer? _settleTimer;

  /// After every frame: the thing may have moved, gone, or been covered by a
  /// new page.
  void _onFrame(Duration _) {
    _following = false;
    if (!mounted || !_active) return;
    _follow();
    if (TvScreen.front != null) {
      _standBack();
      return;
    }
    final place = _current;
    final rect = place == null || _hidden ? null : place.rect;
    if (rect != null && _missingSince == null) {
      place!.lastRect = rect;
      if (_frame.value != rect) _frame.value = rect;
    }
    final now = DateTime.now();
    if (now.difference(_lastLook).inMilliseconds < 160) {
      _settleSoon(const Duration(milliseconds: 180));
      return;
    }
    _lastLook = now;
    _settleSoon(const Duration(milliseconds: 120));
  }

  void _settleSoon(Duration after) {
    if (_settleTimer?.isActive ?? false) return;
    _settleTimer = Timer(after, () {
      if (!mounted || !_active || _hidden || TvScreen.front != null) return;
      if (_scrolling || _pressed != null) return;
      final targets = _find();
      if (targets == null) return;
      if (targets.keys != null) {
        _leavePointer();
        _missingSince ??= DateTime.now();
        _frame.value = null;
        return;
      }
      final element = _current?.element;
      final current = element == null ? null : targets.again(element);
      if (current != null && targets.aim(current) != null) {
        _missingSince = null;
        _current!.seen(current);
        if (_enterOpened(targets, current)) return;
        // Scrolled in after the frame had gone there
        if (_pointer.value == null && !current.rect.contains(_mouseAt)) {
          _hover(targets.aim(current)!);
        }
        return;
      }
      _settle(targets, patient: true);
    });
  }

  /// A page that needs no frame is in front. What the frame was on before is
  /// kept, for when that page closes.
  void _standBack() {
    if (_frame.value == null && _missingSince != null) return;
    _leavePointer();
    _finishAdjusting();
    _release(cancel: true);
    _frame.value = null;
    _missingSince = DateTime.now();
    _current?.opened = true;
  }

  DateTime? _missingSince;

  /// The frame's thing is gone or covered: finds it another place. [patient]
  /// waits a little for a page that is still coming in or loading.
  void _settle(TvTargets targets, {required bool patient}) {
    final now = DateTime.now();
    final since = _missingSince ??= now;
    final waited = now.difference(since).inMilliseconds;
    // Covered for a moment (a page sliding in, a ripple of a dialog)
    if (patient && waited < 140) {
      _frame.value = null;
      _settleSoon(const Duration(milliseconds: 150));
      return;
    }

    TvTarget? next;
    final old = _current;
    // Back from a page or a menu: to what it was opened from
    while (_places.isNotEmpty) {
      final place = _places.last;
      if (place.element.mounted) {
        final target = targets.again(place.element);
        if (target != null && targets.aim(target) != null) {
          next = target;
        } else {
          place.opened = true;
        }
        break;
      }
      _places.removeLast();
    }
    if (next == null) {
      final open = [
        for (final t in targets.all)
          if (t.parent == null && targets.aim(t) != null) t,
      ];
      // The same page, built anew
      final samePage = [
        for (final t in open)
          if (old != null && t.page == old.page && t.place == old.place) t,
      ];
      if (samePage.isNotEmpty) {
        old?.opened = false;
        samePage.sort(
          (a, b) => (a.rect.center - old!.lastRect.center).distance.compareTo(
            (b.rect.center - old.lastRect.center).distance,
          ),
        );
        next = samePage.first;
      } else {
        next = _startOf(open);
        final patience = switch (next == null ? null : _placeOf(next)) {
          TvPlace.content => 0,
          TvPlace.header => 900,
          _ => 1600,
        };
        // A page is opening, which slow TVs take their time for
        final opening = now.difference(_pressedAt).inSeconds < 5;
        if (patient && waited < (opening ? patience * 2 : patience)) {
          _settleSoon(const Duration(milliseconds: 200));
          return;
        }
        if (next != null && _placeOf(next) != TvPlace.content) {
          // A slow page: goes there once its content has come
          _pageBefore = Object();
          _pressedAt = now;
        }
      }
    }
    if (next == null) {
      // The next frame looks again
      _frame.value = null;
      return;
    }
    _missingSince = null;
    if (identical(next.element, _current?.element)) {
      _current!.seen(next);
      _frame.value = next.rect;
      _hover(targets.aim(next)!);
    } else {
      _select(targets, next);
    }
  }

  static TvPlace _placeOf(TvTarget target) =>
      target.place == TvPlace.content && target.leavesPage
      ? TvPlace.header
      : target.place;

  /// Where the frame goes on a page that is new.
  static TvTarget? _startOf(List<TvTarget> open) {
    final places = {for (final t in open) t: _placeOf(t)};
    open.sort((a, b) {
      final place = places[a]!.index - places[b]!.index;
      if (place != 0) return place;
      final row = a.rect.top - b.rect.top;
      if (row.abs() > 24) return row < 0 ? -1 : 1;
      return a.rect.left.compareTo(b.rect.left);
    });
    return open.firstOrNull;
  }

  /// What was open beside the bar when something on it was pressed, until the
  /// frame is moved.
  Object? _pageBefore;
  DateTime _pressedAt = DateTime.fromMillisecondsSinceEpoch(0);

  static List<TvTarget> _contentOf(TvTargets targets) => [
    for (final t in targets.all)
      if (t.place.index <= TvPlace.header.index &&
          t.parent == null &&
          targets.aim(t) != null)
        t,
  ];

  /// A button on the bars opened a page beside them: goes there.
  bool _enterOpened(TvTargets targets, TvTarget current) {
    final before = _pageBefore;
    if (before == null) return false;
    if (current.place.index <= TvPlace.header.index ||
        DateTime.now().difference(_pressedAt).inSeconds >= 10) {
      _pageBefore = null;
      return false;
    }
    final open = [
      for (final t in _contentOf(targets))
        if (t.page != before) t,
    ];
    final start = _startOf(open);
    // Until its content is there, a page may have only a back button
    if (start == null || _placeOf(start) != TvPlace.content) return false;
    _pageBefore = null;
    _current!.opened = true;
    _select(targets, start);
    return true;
  }

  // ---------------------------------------------------------------------------
  // OK
  // ---------------------------------------------------------------------------

  static const int _mouse = 0x74560001;
  static int _nextPointer = 0x74560100;
  PointerDownEvent? _pressed;

  void _press(TvTargets targets, {required bool wasHidden}) {
    if (_pressed != null) return;
    if (wasHidden) return _settle(targets, patient: false);
    final element = _current?.element;
    final target = element == null ? null : targets.again(element);
    final aim = target == null ? null : targets.aim(target);
    if (target == null || aim == null) {
      _settle(targets, patient: false);
      return;
    }
    switch (target.kind) {
      case TvTargetKind.slider:
        return;
      case TvTargetKind.webPage:
        final pointer = _pointer.value;
        pointer == null ? _enterPointer(target) : _tapDown(pointer);
      case TvTargetKind.button || TvTargetKind.field:
        _pageBefore = target.place.index <= TvPlace.header.index
            ? null
            : _contentOf(targets).firstOrNull?.page ?? Object();
        _pressedAt = DateTime.now();
        _tapDown(aim);
    }
  }

  void _tapDown(Offset position) {
    final down = PointerDownEvent(
      viewId: View.of(context).viewId,
      timeStamp: _now,
      pointer: _nextPointer++,
      device: _mouse + 1,
      position: position,
    );
    _pressed = down;
    GestureBinding.instance.handlePointerEvent(down);
  }

  void _release({bool cancel = false}) {
    final down = _pressed;
    if (down == null) return;
    _pressed = null;
    GestureBinding.instance.handlePointerEvent(
      cancel
          ? PointerCancelEvent(
              viewId: down.viewId,
              timeStamp: _now,
              pointer: down.pointer,
              device: down.device,
              position: down.position,
            )
          : PointerUpEvent(
              viewId: down.viewId,
              timeStamp: _now,
              pointer: down.pointer,
              device: down.device,
              position: down.position,
            ),
    );
    _settleSoon(const Duration(milliseconds: 200));
  }

  static Duration get _now =>
      Duration(microseconds: DateTime.now().microsecondsSinceEpoch);

  bool _mouseThere = false;
  Offset _mouseAt = Offset.zero;

  /// Moves the mouse that isn't there.
  void _hover(Offset to) {
    final viewId = View.of(context).viewId;
    if (!_mouseThere) {
      _mouseThere = true;
      GestureBinding.instance.handlePointerEvent(
        PointerAddedEvent(
          viewId: viewId,
          kind: PointerDeviceKind.mouse,
          device: _mouse,
          position: to,
        ),
      );
    }
    GestureBinding.instance.handlePointerEvent(
      PointerHoverEvent(
        viewId: viewId,
        timeStamp: _now,
        kind: PointerDeviceKind.mouse,
        device: _mouse,
        position: to,
        delta: to - _mouseAt,
      ),
    );
    _mouseAt = to;
  }

  /// A finger, or the mouse some remote controls have built in: the frame
  /// would only be in the way.
  void _onPointer(PointerEvent event) {
    if (event.device == _mouse || event.device == _mouse + 1) return;
    if (event is! PointerDownEvent && event is! PointerHoverEvent) return;
    if (event is PointerHoverEvent && event.delta == Offset.zero) return;
    if (_hidden) return;
    _hidden = true;
    _leavePointer();
    _frame.value = null;
    if (_mouseThere) {
      _mouseThere = false;
      GestureBinding.instance.handlePointerEvent(
        PointerRemovedEvent(
          viewId: View.of(context).viewId,
          kind: PointerDeviceKind.mouse,
          device: _mouse,
          position: _mouseAt,
        ),
      );
    }
  }

  // ---------------------------------------------------------------------------
  // Sliders
  // ---------------------------------------------------------------------------

  double? _sliderValue;
  VoidCallback? _sliderEnd;
  Timer? _sliderTimer;

  void _adjust(TvTarget target, int steps) {
    final slider = _SliderControls.of(target.element.widget);
    if (slider == null) return;
    if (_sliderValue == null) slider.onChangeStart?.call(slider.value);
    final value = ((_sliderValue ?? slider.value) + steps * slider.step).clamp(
      slider.min,
      slider.max,
    );
    _sliderValue = value;
    slider.onChanged(value);
    _sliderEnd = () => slider.onChangeEnd?.call(value);
    // Seeking once, after the last press
    _sliderTimer?.cancel();
    _sliderTimer = Timer(const Duration(milliseconds: 450), _finishAdjusting);
  }

  void _finishAdjusting() {
    _sliderTimer?.cancel();
    final end = _sliderEnd;
    _sliderEnd = null;
    _sliderValue = null;
    end?.call();
  }

  // ---------------------------------------------------------------------------
  // Web pages
  // ---------------------------------------------------------------------------

  _FreePointer? _pointerAnimation;

  void _enterPointer(TvTarget page) {
    _pointer.value = TvTargets.shown(page).center;
    _pointerAnimation = _FreePointer(onMove: (delta) => _slidePointer(delta));
    TvMode.setPointerOnPage(true);
  }

  void _leavePointer() {
    if (_pointer.value == null) return;
    _pointerAnimation?.cancel();
    _pointerAnimation = null;
    _pointer.value = null;
    TvMode.setPointerOnPage(false);
  }

  void _movePointer(TvTarget page, AxisDirection direction) {
    final area = TvTargets.shown(page);
    final at = _pointer.value!;
    // Up against the top edge: back to the buttons above the page
    if (direction == AxisDirection.up && at.dy <= area.top + 2) {
      _leavePointer();
      final targets = _find();
      final from = targets?.again(page.element);
      if (targets != null && from != null) _move(targets, direction);
      return;
    }
    _pointerAnimation?.press(direction);
  }

  void _slidePointer(Offset delta) {
    final place = _current;
    final at = _pointer.value;
    final area = place?.rect;
    if (at == null || area == null) return _leavePointer();
    final to = Offset(
      (at.dx + delta.dx).clamp(area.left + 1, area.right - 2),
      (at.dy + delta.dy).clamp(area.top + 1, area.bottom - 2),
    );
    _pointer.value = to;
    // At the edge the page scrolls, as under a finger
    final over = at + delta - to;
    if (over.dy.abs() > 0.5 && area.height > 120) _dragPage(area, over.dy);
  }

  bool _dragging = false;

  Future<void> _dragPage(Rect area, double over) async {
    if (_dragging || _pressed != null) return;
    _dragging = true;
    final by = -over.sign * area.height * 0.3;
    final start = Offset(area.center.dx, area.center.dy - by / 2);
    final viewId = View.of(context).viewId;
    final pointer = _nextPointer++;
    final binding = GestureBinding.instance;
    binding.handlePointerEvent(
      PointerDownEvent(
        viewId: viewId,
        timeStamp: _now,
        pointer: pointer,
        device: _mouse + 1,
        position: start,
      ),
    );
    const steps = 8;
    var at = start;
    for (var i = 1; i <= steps; i++) {
      await Future<void>.delayed(const Duration(milliseconds: 16));
      final next = start + Offset(0, by * i / steps);
      binding.handlePointerEvent(
        PointerMoveEvent(
          viewId: viewId,
          timeStamp: _now,
          pointer: pointer,
          device: _mouse + 1,
          position: next,
          delta: next - at,
        ),
      );
      at = next;
    }
    // Resting before letting go: no fling
    await Future<void>.delayed(const Duration(milliseconds: 60));
    binding.handlePointerEvent(
      PointerUpEvent(
        viewId: viewId,
        timeStamp: _now,
        pointer: pointer,
        device: _mouse + 1,
        position: at,
      ),
    );
    _dragging = false;
  }

  // ---------------------------------------------------------------------------
  // Drawing
  // ---------------------------------------------------------------------------

  @override
  Widget build(BuildContext context) {
    if (!TvMode.possible) return widget.child;
    return Stack(
      fit: StackFit.expand,
      children: [
        KeyedSubtree(key: _content, child: widget.child),
        Positioned.fill(
          child: IgnorePointer(
            child: ExcludeSemantics(
              child: RepaintBoundary(
                child: CustomPaint(
                  painter: _FramePainter(
                    _frame,
                    _pointer,
                    Theme.of(context).colorScheme,
                  ),
                ),
              ),
            ),
          ),
        ),
      ],
    );
  }
}

/// Something the frame is or was on.
class _Place {
  final Element element;
  final Object? page;
  final TvPlace place;
  Rect lastRect;

  /// A page or menu opened over it.
  bool opened = false;

  _Place(TvTarget target)
    : element = target.element,
      page = target.page,
      place = target.place,
      lastRect = target.rect;

  void seen(TvTarget target) {
    opened = false;
    lastRect = target.rect;
  }

  Rect? get rect {
    if (!element.mounted) return null;
    final box = element.findRenderObject();
    return box is RenderBox ? TvTargets.rectOf(box) : null;
  }
}

class _SliderControls {
  final double value;
  final double min;
  final double max;
  final double step;
  final ValueChanged<double>? onChangeStart;
  final ValueChanged<double> onChanged;
  final ValueChanged<double>? onChangeEnd;

  const _SliderControls._({
    required this.value,
    required this.min,
    required this.max,
    required this.step,
    this.onChangeStart,
    required this.onChanged,
    this.onChangeEnd,
  });

  static _SliderControls? of(Widget widget) {
    switch (widget) {
      case Slider(:final onChanged?):
        return _SliderControls._(
          value: widget.value,
          min: widget.min,
          max: widget.max,
          step: _stepOf(widget.max - widget.min, widget.divisions),
          onChangeStart: widget.onChangeStart,
          onChanged: onChanged,
          onChangeEnd: widget.onChangeEnd,
        );
      case TvAdjustable(:final onChanged?):
        return _SliderControls._(
          value: widget.value,
          min: widget.min,
          max: widget.max,
          step: widget.step ?? (widget.max - widget.min) / 20,
          onChanged: onChanged,
          onChangeEnd: widget.onChangeEnd,
        );
      default:
        return null;
    }
  }

  /// At most about 40 presses from one end to the other.
  static double _stepOf(double range, int? divisions) {
    if (divisions == null || divisions <= 0) return range / 20;
    return range / divisions * (divisions / 40).ceil();
  }
}

/// Moves the pointer on a web page while an arrow key is held: slowly at
/// first, to hit small things, then faster.
class _FreePointer {
  final void Function(Offset delta) onMove;
  Timer? _timer;
  AxisDirection? _direction;
  DateTime _since = DateTime.now();
  DateTime _lastPress = DateTime.now();

  _FreePointer({required this.onMove});

  void press(AxisDirection direction) {
    final now = DateTime.now();
    _lastPress = now;
    if (_direction == direction && _timer != null) return;
    _direction = direction;
    _since = now;
    onMove(_unit(direction) * 10);
    _timer ??= Timer.periodic(const Duration(milliseconds: 16), (_) {
      final direction = _direction;
      final now = DateTime.now();
      final held = now.difference(_since).inMilliseconds;
      // Some remote controls never say that the key was let go
      if (direction == null ||
          now.difference(_lastPress).inMilliseconds > 700) {
        return cancel();
      }
      if (held < 250) return;
      onMove(_unit(direction) * math.min(14, 3 + held / 130));
    });
  }

  void release(AxisDirection direction) {
    if (_direction == direction) cancel();
  }

  void cancel() {
    _timer?.cancel();
    _timer = null;
    _direction = null;
  }

  static Offset _unit(AxisDirection direction) => switch (direction) {
    AxisDirection.left => const Offset(-1, 0),
    AxisDirection.right => const Offset(1, 0),
    AxisDirection.up => const Offset(0, -1),
    AxisDirection.down => const Offset(0, 1),
  };
}

class _FramePainter extends CustomPainter {
  final ValueListenable<Rect?> frame;
  final ValueListenable<Offset?> pointer;
  final ColorScheme colors;

  _FramePainter(this.frame, this.pointer, this.colors)
    : super(repaint: Listenable.merge([frame, pointer]));

  @override
  void paint(Canvas canvas, Size size) {
    final at = pointer.value;
    if (at != null) return _paintPointer(canvas, at);
    final rect = frame.value?.inflate(3).intersect(Offset.zero & size);
    if (rect == null || rect.width <= 0 || rect.height <= 0) return;
    final round = rect.shortestSide <= 64 && rect.longestSide <= 80;
    final shape = RRect.fromRectAndRadius(
      rect.deflate(1.5),
      Radius.circular(round ? rect.shortestSide / 2 : 12),
    );
    // Two colors: one of them stands out on any background
    canvas
      ..drawRRect(
        shape,
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = 5
          ..color = const Color(0xB3000000),
      )
      ..drawRRect(
        shape,
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = 3
          ..color = Colors.white,
      );
  }

  void _paintPointer(Canvas canvas, Offset at) {
    final arrow = Path()
      ..moveTo(at.dx, at.dy)
      ..relativeLineTo(0, 26)
      ..relativeLineTo(6.5, -6)
      ..relativeLineTo(4.5, 10)
      ..relativeLineTo(4.5, -2)
      ..relativeLineTo(-4.5, -9.5)
      ..relativeLineTo(8.5, 0)
      ..close();
    canvas
      ..drawPath(
        arrow,
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = 4
          ..strokeJoin = StrokeJoin.round
          ..color = Colors.black,
      )
      ..drawPath(arrow, Paint()..color = Colors.white);
  }

  @override
  bool shouldRepaint(_FramePainter old) => old.colors != colors;
}
