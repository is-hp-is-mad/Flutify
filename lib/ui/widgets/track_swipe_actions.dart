import 'dart:math' as math;

import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter/physics.dart';
import 'package:flutter/services.dart';
import 'package:provider/provider.dart';

import '../../l10n/l10n.dart';
import '../../models/track.dart';
import '../../providers/library_provider.dart';
import '../../providers/playback_provider.dart';
import '../../providers/preferences_provider.dart';
import '../../theme/md3e_colors.dart';
import '../shell/shell_breakpoints.dart';
import 'toast/app_toast.dart';

/// Swipe gestures on playlist / album track rows (active once enabled under
/// the settings page's `滑动手势`, phone layout only):
/// swipe right for "play next", swipe left to add to the library (or remove
/// it if already there); both sync to the Spotify account.
///
/// [trailingOverride] replaces the left-swipe action (on user-created
/// playlists, swiping left still removes the track from the playlist).
/// Returns [child] as is when both switches are off, in the desktop layout,
/// or when [enabled] is false.
class TrackSwipeGestures extends StatelessWidget {
  final SpotifyTrack track;
  final Widget child;
  final bool enabled;
  final TrackSwipeAction? trailingOverride;

  const TrackSwipeGestures({
    super.key,
    required this.track,
    required this.child,
    this.enabled = true,
    this.trailingOverride,
  });

  /// Whether swipe gestures are currently added to track rows (callers use
  /// this to decide whether to keep the old Dismissible).
  static bool active(BuildContext context) {
    final (
      playNext,
      library,
    ) = context.select<PreferencesProvider?, (bool, bool)>(
      (p) =>
          (p?.prefs.swipeToPlayNext ?? false, p?.prefs.swipeToLibrary ?? false),
    );
    return (playNext || library) &&
        !ShellBreakpoints.isDesktop(MediaQuery.sizeOf(context).width);
  }

  @override
  Widget build(BuildContext context) {
    final (
      playNext,
      library,
    ) = context.select<PreferencesProvider?, (bool, bool)>(
      (p) =>
          (p?.prefs.swipeToPlayNext ?? false, p?.prefs.swipeToLibrary ?? false),
    );
    if (!enabled ||
        track.id.isEmpty ||
        ShellBreakpoints.isDesktop(MediaQuery.sizeOf(context).width)) {
      return child;
    }
    final saved = context.select<LibraryProvider, bool>(
      (l) => l.isLiked(track.id),
    );
    final l10n = context.l10n;
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    // Plain green has too little contrast on white, so the icon uses a
    // darker shade
    final green = theme.brightness == Brightness.light
        ? MD3EColors.spotifyGreenOnLight
        : MD3EColors.spotifyGreen;

    final leading = playNext ? TrackSwipeAction.playNext(context, track) : null;
    final trailing =
        trailingOverride ??
        (library
            // Spotify's heart: an outlined green heart when not liked, a
            // solid green heart when liked (swipe again to unlike)
            ? TrackSwipeAction(
                icon: saved
                    ? Icons.favorite_rounded
                    : Icons.favorite_border_rounded,
                iconColor: green,
                circleColor: scheme.surfaceContainerHighest,
                backgroundColor: green,
                semanticLabel: saved ? l10n.likeRemove : l10n.likeAdd,
                onTriggered: () {
                  context.read<LibraryProvider>().toggleLike(track);
                  AppToast.show(
                    context,
                    saved ? l10n.toastLikeRemoved : l10n.toastLikeAdded,
                    icon: saved
                        ? Icons.favorite_border_rounded
                        : Icons.favorite_rounded,
                    tone: ToastTone.success,
                    duration: const Duration(seconds: 2),
                  );
                },
              )
            : null);
    if (leading == null && trailing == null) return child;
    return TrackSwipeActions(
      leading: leading,
      trailing: trailing,
      child: child,
    );
  }
}

/// Actions revealed by swiping a track row left or right (gesture modeled on
/// Apple Music 7.0's `SwipeActionsConfig`, Spotify-style look).
///
/// The row follows the finger and reveals a round button at the edge:
/// swiping past "button width + 20% of the remaining width", or flinging,
/// slides the whole row out and runs the action. A partial swipe settles at
/// the button width or closes based on position (30%) and release velocity;
/// then tapping the round button runs the action, while tapping the row,
/// swiping back or scrolling the list closes it. After running, the row
/// springs back into place.
/// Only drags within 30° of horizontal (including two-finger trackpad
/// swipes) count as swipes, so scrolling the list at an angle does not
/// trigger them.
/// Only one row is open at a time: starting to swipe another row closes the
/// previously open one.
/// [leading] is on the row's left (revealed by swiping right), [trailing] on
/// its right (revealed by swiping left); both may be null.
class TrackSwipeActions extends StatefulWidget {
  final TrackSwipeAction? leading;
  final TrackSwipeAction? trailing;
  final Widget child;

  const TrackSwipeActions({
    super.key,
    this.leading,
    this.trailing,
    required this.child,
  });

  @override
  State<TrackSwipeActions> createState() => _TrackSwipeActionsState();
}

/// One side's action: the round button's icon and color, plus the callback
/// when triggered.
class TrackSwipeAction {
  final IconData icon;
  final Color iconColor;
  final Color circleColor;

  /// Color of the glow in the revealed area: fades inward from the row edge
  /// and deepens once the swipe can trigger; transparent when null.
  final Color? backgroundColor;
  final String semanticLabel;
  final VoidCallback onTriggered;

  factory TrackSwipeAction.playNext(BuildContext context, SpotifyTrack track) {
    final label = context.l10n.toastPlayNext;
    return TrackSwipeAction(
      icon: Icons.playlist_play_rounded,
      iconColor: Colors.black,
      circleColor: MD3EColors.spotifyGreen,
      backgroundColor: Theme.of(context).brightness == Brightness.light
          ? MD3EColors.spotifyGreenOnLight
          : MD3EColors.spotifyGreen,
      semanticLabel: label,
      onTriggered: () {
        context.read<PlaybackProvider>().playNext(track);
        AppToast.show(
          context,
          label,
          icon: Icons.playlist_play_rounded,
          tone: ToastTone.success,
          duration: const Duration(seconds: 2),
        );
      },
    );
  }

  const TrackSwipeAction({
    required this.icon,
    required this.iconColor,
    required this.circleColor,
    this.backgroundColor,
    required this.semanticLabel,
    required this.onTriggered,
  });
}

class _TrackSwipeActionsState extends State<TrackSwipeActions>
    with SingleTickerProviderStateMixin {
  static const double _circle = 44;

  // The ratios below are Apple Music 7.0's SwipeActionsConfig defaults.
  /// Settled open width as a fraction of the row width (AM
  /// actionWidthFraction).
  static const double _revealFraction = 0.25;

  /// Full-swipe trigger point: this fraction of the remaining width past the
  /// settled width (AM fullSwipeRatio).
  static const double _fullSwipeRatio = 0.2;

  /// On release, settles open when swiped past this fraction of the settled
  /// width (AM snapThresholdFraction).
  static const double _snapFraction = 0.3;

  /// When the release velocity exceeds "settled width per second", moves one
  /// more step in the fling direction (AM snapVelocityThreshold).
  static const double _snapVelocity = 1;

  /// Fling to run: velocity above "row width × 6 per second" and swiped at
  /// least 30% of the settled width (AM fullSwipeVelocityThreshold).
  static const double _fullSwipeVelocity = 6;
  static const double _fullSwipeMinDrag = 0.3;

  /// When computing the fling threshold from the row width, the width is
  /// capped at this value (about the logical width of a large phone).
  /// Rows in narrow desktop windows / tablets can be nearly 800 wide, making
  /// "row width × 6" close to 4800px/s, which a mouse or trackpad can barely
  /// reach; with the cap, every width flings at about 2500px/s, as on a
  /// phone.
  static const double _flingReferenceWidth = 420;

  /// Only drags at less than this angle from horizontal count as swipes (AM
  /// angleThresholdDegrees).
  static const double _angleDegrees = 30;

  /// Critically damped springs: stiffness 400 for open / slide out, 1500 for
  /// close (AM animationStiffness / closeAnimationStiffness).
  static final _openSpring = SpringDescription.withDampingRatio(
    mass: 1,
    stiffness: 400,
  );
  static final _closeSpring = SpringDescription.withDampingRatio(
    mass: 1,
    stiffness: 1500,
  );

  late final AnimationController _settle;

  double _dx = 0;
  double _width = 1;
  bool _armed = false;
  bool _dragging = false;
  ScrollPosition? _scroll;

  /// The row currently open (or being swiped).
  static _TrackSwipeActionsState? _openRow;

  /// Width revealed when settled open (round button + padding on both sides),
  /// scaled with the row width.
  double get _revealExtent => (_width * _revealFraction).clamp(76.0, 112.0);

  double get _triggerExtent =>
      _revealExtent + (_width - _revealExtent) * _fullSwipeRatio;

  TrackSwipeAction? get _active => _dx > 0
      ? widget.leading
      : _dx < 0
      ? widget.trailing
      : null;

  @override
  void initState() {
    super.initState();
    // Cannot be created lazily: a row that was never swiped would look up its
    // TickerMode ancestor only in dispose when the list recycles it, and
    // assert
    _settle = AnimationController.unbounded(vsync: this)
      ..addListener(() => setState(() => _dx = _settle.value));
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    // Like AM's CloseSwipeActionsOnScroll: close the open row as soon as the
    // list scrolls
    final scroll = Scrollable.maybeOf(context, axis: Axis.vertical)?.position;
    if (scroll != _scroll) {
      _scroll?.isScrollingNotifier.removeListener(_onScroll);
      _scroll = scroll?..isScrollingNotifier.addListener(_onScroll);
    }
  }

  @override
  void dispose() {
    if (_openRow == this) _openRow = null;
    _scroll?.isScrollingNotifier.removeListener(_onScroll);
    _settle.dispose();
    super.dispose();
  }

  void _onScroll() {
    if (_scroll?.isScrollingNotifier.value == true && !_dragging && _dx != 0) {
      _animateTo(0);
    }
  }

  void _onStart(DragStartDetails _) {
    final previous = _openRow;
    if (previous != null && previous != this && previous.mounted) {
      previous._animateTo(0);
    }
    _openRow = this;
    _dragging = true;
  }

  void _onUpdate(DragUpdateDetails d) {
    _settle.stop();
    var next = (_dx + d.primaryDelta!).clamp(-_width, _width);
    if (widget.leading == null && next > 0) next = 0;
    if (widget.trailing == null && next < 0) next = 0;
    final armed = next.abs() >= _triggerExtent;
    if (armed != _armed) HapticFeedback.mediumImpact();
    setState(() {
      _dx = next;
      _armed = armed;
    });
  }

  void _onEnd(DragEndDetails d) {
    _dragging = false;
    final v = d.primaryVelocity ?? 0;
    final action = _active;
    if (action == null) {
      _animateTo(0, velocity: v);
      return;
    }
    final reveal = _revealExtent;
    final extent = _dx.abs();
    final flung =
        v.abs() > _fullSwipeVelocity * math.min(_width, _flingReferenceWidth) &&
        v.sign == _dx.sign &&
        extent > reveal * _fullSwipeMinDrag;
    if (_armed || flung) return _fire(action, velocity: v);
    // AM's snapping rule: past 30% counts as one step, and a fast enough
    // release moves one more step in the fling direction (flinging back
    // closes)
    var step = (extent / reveal + 1 - _snapFraction).floor();
    if (v.abs() > _snapVelocity * reveal) step += (v.sign * _dx.sign).round();
    _animateTo(step.clamp(0, 1) * _dx.sign * reveal, velocity: v);
  }

  void _onCancel() {
    _dragging = false;
    _animateTo(0);
  }

  /// After running, the whole row first slides out to the row width, then
  /// quickly returns to place.
  void _fire(TrackSwipeAction action, {double velocity = 0}) {
    final side = _dx == 0 ? 1.0 : _dx.sign;
    action.onTriggered();
    _armed = true;
    _animateTo(side * _width, velocity: velocity).whenComplete(() {
      if (!mounted) return;
      _armed = false;
      _animateTo(0);
    });
  }

  TickerFuture _animateTo(double target, {double velocity = 0}) {
    if (target == 0 && _openRow == this) _openRow = null;
    if (target == 0) _armed = false;
    _settle.value = _dx;
    final future = _settle.animateWith(
      SpringSimulation(
        target == 0 ? _closeSpring : _openSpring,
        _dx,
        target,
        velocity,
      ),
    );
    // The spring stops within tolerance rather than at the exact value: snap
    // it at the end, since the background is removed and taps restored only
    // once it is back at 0
    future.whenCompleteOrCancel(() {
      if (mounted && !_settle.isAnimating && (_dx - target).abs() < 1) {
        setState(() => _dx = target);
      }
    });
    return future;
  }

  @override
  Widget build(BuildContext context) {
    final action = _active;
    final open = _dx != 0;
    return LayoutBuilder(
      builder: (context, constraints) {
        _width = constraints.maxWidth;
        return RawGestureDetector(
          behavior: HitTestBehavior.translucent,
          gestures: {
            _AngledHorizontalDragRecognizer:
                GestureRecognizerFactoryWithHandlers<
                  _AngledHorizontalDragRecognizer
                >(
                  () => _AngledHorizontalDragRecognizer(
                    maxAngle: _angleDegrees * math.pi / 180,
                    debugOwner: this,
                  ),
                  (r) => r
                    ..onStart = _onStart
                    ..onUpdate = _onUpdate
                    ..onEnd = _onEnd
                    ..onCancel = _onCancel,
                ),
          },
          child: Stack(
            children: [
              if (action != null)
                Positioned.fill(child: _background(context, action)),
              Transform.translate(
                offset: Offset(_dx, 0),
                child: open
                    ? Stack(
                        children: [
                          // When open, tapping the row first closes it
                          // without starting playback
                          IgnorePointer(child: widget.child),
                          Positioned.fill(
                            child: GestureDetector(
                              behavior: HitTestBehavior.opaque,
                              onTap: () => _animateTo(0),
                            ),
                          ),
                        ],
                      )
                    : widget.child,
              ),
            ],
          ),
        );
      },
    );
  }

  Widget _background(BuildContext context, TrackSwipeAction action) {
    final leading = _dx > 0;
    final extent = _dx.abs();
    // The round button grows with the revealed width and is full size at the
    // settled width
    final grow = (extent / _revealExtent).clamp(0.0, 1.0);
    final scale = _armed ? 1.12 : 0.6 + 0.4 * grow;
    final circle = Semantics(
      button: true,
      label: action.semanticLabel,
      child: GestureDetector(
        onTap: () => _fire(action),
        child: AnimatedScale(
          scale: scale,
          duration: const Duration(milliseconds: 120),
          child: Container(
            width: _circle,
            height: _circle,
            decoration: BoxDecoration(
              color: action.circleColor,
              shape: BoxShape.circle,
              boxShadow: [
                BoxShadow(
                  color: Colors.black.withValues(alpha: 0.18),
                  blurRadius: 8,
                  offset: const Offset(0, 2),
                ),
              ],
            ),
            child: Icon(action.icon, color: action.iconColor, size: 24),
          ),
        ),
      ),
    );
    return Align(
      alignment: leading ? Alignment.centerLeft : Alignment.centerRight,
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 2),
        child: ClipRRect(
          borderRadius: BorderRadius.circular(16),
          child: AnimatedContainer(
            duration: const Duration(milliseconds: 160),
            width: extent,
            decoration: _glow(action.backgroundColor, leading),
            alignment: Alignment.center,
            child: OverflowBox(
              maxWidth: double.infinity,
              child: Opacity(opacity: grow, child: circle),
            ),
          ),
        ),
      ),
    );
  }

  /// A glow strongest at the row edge and fading inward; deepens as a whole
  /// past the trigger point, hinting that releasing will run the action.
  BoxDecoration? _glow(Color? color, bool leading) {
    if (color == null) return null;
    final edge = _armed ? 0.55 : 0.32;
    final inner = _armed ? 0.22 : 0.06;
    return BoxDecoration(
      gradient: LinearGradient(
        begin: leading ? Alignment.centerLeft : Alignment.centerRight,
        end: leading ? Alignment.centerRight : Alignment.centerLeft,
        colors: [
          color.withValues(alpha: edge),
          color.withValues(alpha: inner),
        ],
      ),
    );
  }
}

/// Accepts only drags at less than [maxAngle] from horizontal; steeper drags
/// are left to vertical list scrolling.
///
/// Mouse drags do not scroll the list ([ScrollBehavior.dragDevices] excludes
/// the mouse by default), so the list does not compete; once the row's tap
/// recognizer moves out of its slop, this is the only competitor and the
/// gesture arena hands it the win, so diagonal mouse drags also open the row
/// and the angle does not need to be relaxed for mice.
class _AngledHorizontalDragRecognizer extends HorizontalDragGestureRecognizer {
  _AngledHorizontalDragRecognizer({required this.maxAngle, super.debugOwner});

  final double maxAngle;

  /// Total displacement of this gesture since pointer down (or since a
  /// two-finger trackpad gesture began).
  Offset _moved = Offset.zero;

  @override
  void addAllowedPointer(PointerDownEvent event) {
    _moved = Offset.zero;
    super.addAllowedPointer(event);
  }

  // Two-finger trackpad swipes (precision trackpads on macOS / Windows) come
  // as PointerPanZoom events, with no PointerDown
  @override
  void addAllowedPointerPanZoom(PointerPanZoomStartEvent event) {
    _moved = Offset.zero;
    super.addAllowedPointerPanZoom(event);
  }

  @override
  void handleEvent(PointerEvent event) {
    if (event is PointerMoveEvent) {
      _moved += event.delta;
    } else if (event is PointerPanZoomUpdateEvent) {
      _moved += event.panDelta;
    }
    super.handleEvent(event);
  }

  @override
  bool hasSufficientGlobalDistanceToAccept(
    PointerDeviceKind pointerDeviceKind,
    double? deviceTouchSlop,
  ) =>
      super.hasSufficientGlobalDistanceToAccept(
        pointerDeviceKind,
        deviceTouchSlop,
      ) &&
      math.atan2(_moved.dy.abs(), _moved.dx.abs()) < maxAngle;
}
