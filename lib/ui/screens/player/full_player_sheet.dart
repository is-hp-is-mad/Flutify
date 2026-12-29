import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:provider/provider.dart';

import '../../../core/platform/flutify_platform.dart';
import '../../../core/utils/frame_stats.dart';
import '../../../l10n/l10n.dart';
import '../../../models/playback_context.dart';
import '../../../models/track.dart';
import '../../../providers/appearance_provider.dart';
import '../../../providers/connect_provider.dart';
import '../../../providers/playback_provider.dart';
import '../../../services/storage/preferences_store.dart';
import '../../../theme/back_gesture_transitions.dart';
import '../../../theme/flutify_tokens.dart';
import '../../../theme/md3e_theme.dart';
import '../../../theme/system_bars.dart';
import '../../navigation/app_routes.dart';
import '../../widgets/connect/connect_actions.dart';
import '../../widgets/empty_state.dart';
import 'player_expansion.dart';
import 'player_modal.dart';
import 'player_scene_view.dart';
import 'widgets/swipeable_artwork.dart';

/// Full-screen player (a full-screen bottom sheet on mobile / a centered
/// dialog on desktop).
///
/// - The middle area switches between "cover / lyrics / queue" (two buttons
///   at the bottom; tapping again returns to the cover), while the title,
///   progress bar, and playback controls always stay below;
/// - The cover can be dragged left and right to change tracks
///   ([SwipeableArtwork]);
/// - The background is a gradient from the cover's dominant color to near
///   black; switching to the lyrics view cross-fades it into the flowing
///   cover, and the controls move into glass;
/// - In both dark and light themes it draws with the dark theme of the
///   user's appearance settings (white controls);
/// - **Remote mode** (Connect controlling another device): shows the remote
///   track, and progress and controls are sent to the remote device.
///
/// This widget only rebuilds on track or playback context changes; the
/// progress bar, play button, shuffle/repeat, and like button are all
/// independently subscribed children.
class FullPlayerSheet extends StatefulWidget {
  const FullPlayerSheet({
    super.key,
    this.fullscreen = false,
    this.expansionAnimation,
    this.initialView = PlayerView.artwork,
  });

  /// Presentation is selected when opening the route. Resizing keeps it, except that
  /// the wide-window dialog turns into the full-screen route once the window gets narrow.
  final bool fullscreen;
  final Animation<double>? expansionAnimation;

  /// View shown on open. When the wide-screen dialog is swapped for the
  /// full-screen page, the view being shown in the dialog is kept.
  final PlayerView initialView;

  /// Opens as a bottom sheet or a dialog depending on the window width.
  static Future<void> show(BuildContext context) =>
      _show(context, interactive: false);

  /// Wide screens use a centered dialog that does not take part in mini bar
  /// expansion (so there is no swipe up to open).
  static bool _isDesktop(BuildContext context) {
    final screen = MediaQuery.sizeOf(context);
    return screen.width >= 800 && screen.height >= 600;
  }

  static Future<void> _show(
    BuildContext context, {
    required bool interactive,
  }) => PlayerModal.show(context, (captureRoute) async {
    // Wide but short windows (phone landscape, squashed desktop windows)
    // cannot fit the 420x720 dialog, so use the full-screen route and let
    // the scene switch to its landscape layout.
    if (_isDesktop(context)) {
      final navigator = Navigator.of(context, rootNavigator: true);
      // After a tablet rotates to portrait or a desktop window is dragged
      // narrow, the dialog is swapped in place for the full-screen player
      // screen, so it does not float over the phone layout (mini bar, bottom
      // bar)
      Route<void>? replacement;
      await showDialog<void>(
        context: context,
        builder: (dialogContext) {
          captureRoute(dialogContext);
          return _DesktopPlayerDialog(
            fullScreenRoute: (view) => replacement = _fullScreenRoute(
              navigator.context,
              captureRoute,
              interactive: false,
              instant: true,
              initialView: view,
            ),
          );
        },
      );
      await replacement?.popped;
      return;
    }
    final navigator = Navigator.of(context, rootNavigator: true);
    final route = _fullScreenRoute(
      context,
      captureRoute,
      interactive: interactive,
    );
    if (route.previewKey != null && !await route.previewOpen()) return;
    await navigator.push<void>(route);
  });

  /// Narrow windows (phones, narrow portrait Windows windows) share the same
  /// full-screen route expanding from the mini player on all platforms.
  ///
  /// [instant] is for the moment a dialog is swapped for the full-screen
  /// page: it appears directly instead of expanding from the mini bar again.
  static _PlayerPageRoute _fullScreenRoute(
    BuildContext context,
    void Function(BuildContext) captureRoute, {
    required bool interactive,
    bool instant = false,
    PlayerView initialView = PlayerView.artwork,
  }) {
    FrameStats.watch('打开播放页');
    final navigator = Navigator.of(context, rootNavigator: true);
    final origin = PlayerExpansionSource.capture(context);
    final reduceMotion = context.reduceMotion;
    final themes = InheritedTheme.capture(from: context, to: navigator.context);
    late final _PlayerPageRoute route;
    route = _PlayerPageRoute(
      navigatorState: navigator,
      origin: origin,
      reduceMotion: reduceMotion,
      interactiveOpen: interactive && !reduceMotion,
      settings: const RouteSettings(name: AppRoutes.fullPlayerRouteName),
      // Fully expanded and at rest, the whole screen is the player screen:
      // the route is opaque so the main UI underneath stops painting every
      // frame (Impeller has no occlusion culling, so the covered top bar blur
      // and floating bottom bar glass would each still read the background
      // every frame).
      // While expanding, collapsing, or dragging, TransitionRoute treats it
      // as transparent itself, so the main UI and the mini bar show through
      // as usual
      opaque: true,
      fullscreenDialog: true,
      barrierColor: Colors.black26,
      transitionDuration: reduceMotion || instant
          ? Duration.zero
          : PlayerExpansionMotion.duration,
      reverseTransitionDuration: reduceMotion
          ? Duration.zero
          : PlayerExpansionMotion.reverseDuration,
      pageBuilder: (sheetContext, animation, secondaryAnimation) {
        if (route.navigator != null) captureRoute(sheetContext);
        final media = MediaQuery.of(sheetContext);
        return themes.wrap(
          MediaQuery(
            data: media.copyWith(
              padding: media.viewPadding,
              disableAnimations: reduceMotion,
            ),
            child: FullPlayerSheet(
              key: route.previewKey,
              fullscreen: true,
              expansionAnimation: animation,
              initialView: initialView,
            ),
          ),
        );
      },
      transitionsBuilder: (context, animation, secondaryAnimation, child) =>
          Material(
            type: MaterialType.transparency,
            child: PlayerExpansionTransition(
              animation: animation,
              origin: origin,
              onDragStart: route.dragStart,
              onDragUpdate: route.dragUpdate,
              onDragEnd: route.dragEnd,
              child: child,
            ),
          ),
    );
    return route;
  }

  /// Swipe up on the mini bar: opens the player screen from the mini bar,
  /// following the finger (swiping up again mid-collapse grabs it again).
  static _PlayerPageRoute? _beginOpenDrag(BuildContext context) {
    if (_isDesktop(context)) return null;
    final navigator = Navigator.of(context, rootNavigator: true);
    if (_PlayerPageRoute._active[navigator] == null) {
      _show(context, interactive: true);
    }
    return _PlayerPageRoute._active[navigator]?..dragStart();
  }

  @override
  State<FullPlayerSheet> createState() => _FullPlayerSheetState();
}

/// Wide-screen player dialog. When the window narrows (tablet rotated to
/// portrait, desktop window dragged narrow), it is swapped in place for the
/// full-screen player screen, which keeps showing the current view.
class _DesktopPlayerDialog extends StatefulWidget {
  const _DesktopPlayerDialog({required this.fullScreenRoute});

  final Route<void> Function(PlayerView view) fullScreenRoute;

  @override
  State<_DesktopPlayerDialog> createState() => _DesktopPlayerDialogState();
}

class _DesktopPlayerDialogState extends State<_DesktopPlayerDialog> {
  bool _leaving = false;

  void _leave() {
    if (!mounted) return;
    final route = ModalRoute.of(context);
    if (route == null || !route.isActive) return;
    // Replace in place: no fade-out, so the two player screens are never on
    // screen together; if immersive lyrics, a menu, etc. still cover it, the
    // full-screen page stays underneath them too
    final view = PlayerSceneView.currentViewIn(context) ?? PlayerView.artwork;
    route.navigator!.replace(
      oldRoute: route,
      newRoute: widget.fullScreenRoute(view),
    );
  }

  @override
  Widget build(BuildContext context) {
    if (!_leaving && !FullPlayerSheet._isDesktop(context)) {
      _leaving = true;
      WidgetsBinding.instance.addPostFrameCallback((_) => _leave());
    }
    return const Dialog(
      backgroundColor: Colors.transparent,
      insetPadding: EdgeInsets.all(24),
      child: SizedBox(width: 420, height: 720, child: FullPlayerSheet()),
    );
  }
}

/// Swipe-up gesture around the mini bar: when dragging up, hands the finger
/// over to the [FullPlayerSheet] route.
class PlayerOpenDrag extends StatefulWidget {
  const PlayerOpenDrag({super.key, required this.child});

  final Widget child;

  @override
  State<PlayerOpenDrag> createState() => _PlayerOpenDragState();
}

class _PlayerOpenDragState extends State<PlayerOpenDrag> {
  _PlayerPageRoute? _route;

  @override
  void dispose() {
    // A track can disappear while the finger is still down.
    _route?.cancelPreview();
    super.dispose();
  }

  void _end(double velocity) {
    _route?.dragEnd(velocity);
    _route = null;
  }

  @override
  Widget build(BuildContext context) => Listener(
    // An accepted vertical drag reports pointer cancellation as a drag end.
    // Mark the preview cancelled before the gesture recognizer settles it.
    onPointerCancel: (_) => _route?.cancelPreview(),
    child: GestureDetector(
      onVerticalDragUpdate: (d) {
        if (_route == null && d.delta.dy >= 0) return;
        _route ??= FullPlayerSheet._beginOpenDrag(context);
        _route?.dragUpdate(d.delta.dy);
      },
      onVerticalDragEnd: (d) => _end(d.primaryVelocity ?? 0),
      onVerticalDragCancel: () => _end(0),
      child: widget.child,
    ),
  );
}

/// Full-screen player route: the sole owner of progress P (=
/// controller.value).
///
/// - Opening / collapsing / release all use the [PlayerExpansionMotion]
///   spring ([createSimulation]), with continuous velocity;
/// - Closing (button, system back, Esc, pull down) does not pop right away:
///   P first springs back to 0 while the route is still there, and the
///   route only pops after landing on the mini bar. Meanwhile the shell can
///   still be grabbed again and expanded in reverse;
/// - A drag can take over at any time (while expanding, collapsing, or fully
///   expanded), continuing from the current P without jumping back to 0
///   or 1.
class _PlayerPageRoute extends PageRouteBuilder<void> {
  _PlayerPageRoute({
    required this.navigatorState,
    required this.origin,
    required this.reduceMotion,
    required this.interactiveOpen,
    required super.settings,
    required super.pageBuilder,
    required super.transitionsBuilder,
    super.opaque,
    super.fullscreenDialog,
    super.barrierColor,
    super.transitionDuration,
    super.reverseTransitionDuration,
  }) {
    _active[navigatorState] = this;
  }

  static final _active = Expando<_PlayerPageRoute>();

  final NavigatorState navigatorState;
  final PlayerExpansionOrigin? origin;
  final bool reduceMotion;

  /// Opened by swiping up on the mini bar: P stays at 0 waiting for the
  /// finger instead of springing open automatically.
  bool interactiveOpen;

  // Navigator.push cancels active pointers. During an iOS swipe, render
  // the same page in the root overlay until release. The global key moves
  // the live player into the route without restarting its artwork or audio.
  late final GlobalKey? previewKey = interactiveOpen && FlutifyPlatform.isIOS
      ? GlobalKey()
      : null;
  AnimationController? _preview;
  late final _release = Completer<double?>();
  double _releaseVelocity = 0;

  Future<bool> previewOpen() async {
    final progress = _preview = AnimationController(vsync: navigatorState);
    final entry = OverlayEntry(
      builder: (context) => AbsorbPointer(
        child: Stack(
          fit: StackFit.expand,
          children: [
            FadeTransition(
              opacity: progress.drive(CurveTween(curve: barrierCurve)),
              child: ColoredBox(color: barrierColor!),
            ),
            transitionsBuilder(
              context,
              progress,
              kAlwaysDismissedAnimation,
              pageBuilder(context, progress, kAlwaysDismissedAnimation),
            ),
          ],
        ),
      ),
    );
    origin?.setArtworkHidden?.call(true);
    navigatorState.overlay!.insert(entry);
    var opening = false;
    try {
      final velocity = await _release.future;
      _releaseVelocity = velocity ?? 0;
      opening =
          velocity != null &&
          navigatorState.mounted &&
          PlayerExpansionMotion.shouldExpand(
            progress.value,
            velocity,
            opening: true,
          );
      if (opening) {
        interactiveOpen = false;
        return true;
      }
      if (navigatorState.mounted && progress.value > 0) {
        await progress.animateBackWith(
          PlayerExpansionMotion.simulation(
            from: progress.value,
            to: 0,
            velocity: _releaseVelocity,
          ),
        );
      }
      return false;
    } finally {
      entry.remove();
      entry.dispose();
      if (!opening) {
        progress.dispose();
        _preview = null;
        dispose();
      }
    }
  }

  void cancelPreview() {
    if (_preview != null && !_release.isCompleted) _release.complete(null);
  }

  @override
  AnimationController createAnimationController() {
    final progress = _preview;
    if (progress == null) return super.createAnimationController();
    _preview = null;
    return progress
      ..duration = transitionDuration
      ..reverseDuration = reverseTransitionDuration;
  }

  bool _dragging = false;
  bool _dismissing = false;

  /// Which end this drag started from: pulling up from the mini bar (P near
  /// 0) or pulling down from the player screen.
  bool _dragOpening = false;
  bool _finishing = false;

  /// Distance the shell's top edge travels from the mini bar to the top of
  /// the screen: dragging 1 pixel = 1/travel of P.
  double get _travel {
    final top = origin?.bounds.top;
    if (top != null && top > 1) return top;
    final box = navigatorState.context.findRenderObject();
    return box is RenderBox && box.hasSize ? box.size.height : 800;
  }

  void _syncPresentation() =>
      PlayerExpansionMotion.presentation.value = animation?.value ?? 0;

  /// Restores the real mini bar's visibility and the marquee TickerMode
  /// synchronously before the route actually leaves the stack, because the
  /// route's OverlayEntry is removed in that frame while [dispose] waits for
  /// finalizeTree, which would make the bottom bar or cover flash transparent
  /// for 1 frame as it settles.
  void _restoreOrigin() {
    if (_active[navigatorState] != null && _active[navigatorState] != this) {
      return;
    }
    PlayerExpansionMotion.presentation.value = 0;
    origin?.setArtworkHidden?.call(false);
  }

  void _handleRouteAnimationStatus(AnimationStatus status) {
    if (status == AnimationStatus.dismissed &&
        !interactiveOpen &&
        !_dragging &&
        (!isCurrent || _finishing)) {
      _restoreOrigin();
    }
  }

  @override
  void install() {
    super.install();
    animation!.addListener(_syncPresentation);
    animation!.addStatusListener(_handleRouteAnimationStatus);
    origin?.setArtworkHidden?.call(true);
  }

  @override
  Simulation? createSimulation({required bool forward}) {
    if (reduceMotion) return null;
    if (!forward) {
      // A user close ([dismiss]) has already sprung P back to 0: popping
      // ends instantly.
      if (_finishing) return null;
      // Programmatic pop (popUntil, go to album, etc.): turn around in place
      // from the current position and spring back to the mini bar.
      return PlayerExpansionMotion.simulation(from: controller!.value, to: 0);
    }
    if (interactiveOpen) return _HoldSimulation(0);
    return PlayerExpansionMotion.simulation(
      from: controller!.value,
      to: 1,
      velocity: _releaseVelocity,
    );
  }

  /// User close (close button, system back, Esc): P first springs back to 0
  /// while the route is still there, and can be grabbed again meanwhile; the
  /// route only pops after landing on the mini bar. pop / popUntil in code
  /// do not go through here and pop immediately as usual.
  void dismiss() {
    final c = controller;
    if (c == null || _finishing || _dismissing || !isActive) return;
    if (reduceMotion) {
      _finishing = true;
      _restoreOrigin();
      navigator?.pop();
      return;
    }
    _dragging = false;
    // Closed mid-expansion: turn around in place, like
    // UIViewPropertyAnimator.isReversed.
    _dismiss(0);
  }

  void _dismiss(double velocity) {
    final c = controller!;
    _dismissing = true;
    c
        .animateBackWith(
          PlayerExpansionMotion.simulation(
            from: c.value,
            to: 0,
            velocity: velocity,
          ),
        )
        .then((_) {
          if (_dismissing && c.isDismissed) _finish();
        });
  }

  void _finish() {
    if (_finishing || !isActive) return;
    _finishing = true;
    _restoreOrigin();
    final nav = navigator;
    if (nav == null) return;
    if (isCurrent) {
      nav.pop();
    } else {
      nav.removeRoute(this);
    }
  }

  /// Already popped (in any way): dragging no longer takes over.
  bool get _popped =>
      !isActive ||
      (animation!.status == AnimationStatus.reverse && !_dismissing);

  /// With close motion off, do not follow the finger: just accumulate the
  /// offset and close directly if released far / fast enough.
  double _reducedDrag = 0;

  void dragStart() {
    final c = controller;
    if (c == null || _finishing || _popped) return;
    _dragging = true;
    _reducedDrag = 0;
    if (reduceMotion) return;
    _dragOpening = c.value < 0.5;
    _dismissing = false;
    interactiveOpen = false;
    c.stop();
  }

  void dragUpdate(double dy) {
    final preview = _preview;
    if (preview != null && !_release.isCompleted) {
      preview.value = (preview.value - dy / _travel).clamp(0.0, 1.0);
      return;
    }
    final c = controller;
    if (!_dragging || c == null) return;
    if (reduceMotion) {
      _reducedDrag += dy;
      return;
    }
    c.value = (c.value - dy / _travel).clamp(0.0, 1.0);
  }

  void dragEnd(double velocity) {
    if (_preview != null && !_release.isCompleted) {
      _release.complete((-velocity / _travel).clamp(-30.0, 30.0));
      return;
    }
    final c = controller;
    if (!_dragging || c == null) return;
    _dragging = false;
    if (reduceMotion) {
      if (_reducedDrag > 100 || velocity > 600) dismiss();
      return;
    }
    // Pixels/second (positive downward) -> P/second (positive upward)
    final v = (-velocity / _travel).clamp(-30.0, 30.0);
    if (PlayerExpansionMotion.shouldExpand(c.value, v, opening: _dragOpening)) {
      c.animateWith(
        PlayerExpansionMotion.simulation(from: c.value, to: 1, velocity: v),
      );
    } else {
      _dismiss(v);
    }
  }

  /// How far a held back gesture pulls the player down: enough to see where it
  /// goes, while most of it stays readable.
  static const double _backPull = 0.2;

  /// Android's back gesture starts: from here the player follows it like a
  /// drag. False while it is already on its way out.
  bool backGestureStart() {
    if (reduceMotion || _dismissing || !isCurrent) return false;
    dragStart();
    return _dragging;
  }

  void backGestureUpdate(double progress) {
    final c = controller;
    if (_dragging && c != null) c.value = 1 - _backPull * progress;
  }

  void backGestureEnd({required bool close}) {
    final c = controller;
    if (!_dragging || c == null) return;
    _dragging = false;
    if (close) {
      _dismiss(0);
    } else {
      c.animateWith(PlayerExpansionMotion.simulation(from: c.value, to: 1));
    }
  }

  @override
  void dispose() {
    animation?.removeListener(_syncPresentation);
    animation?.removeStatusListener(_handleRouteAnimationStatus);
    _restoreOrigin();
    if (_active[navigatorState] == this) _active[navigatorState] = null;
    super.dispose();
  }
}

/// Placeholder when opening by swipe up: P stays put until the finger takes
/// over.
class _HoldSimulation extends Simulation {
  _HoldSimulation(this.value);

  final double value;

  @override
  double x(double time) => value;

  @override
  double dx(double time) => 0;

  @override
  bool isDone(double time) => false;
}

class _FullPlayerSheetState extends State<FullPlayerSheet> {
  late bool _pinned;
  PreferencesStore? _storage;

  @override
  void initState() {
    super.initState();
    _storage = context.read<PreferencesStore?>();
    _pinned = _storage?.immersivePinned ?? false;
  }

  void _setPinned(bool value) {
    setState(() => _pinned = value);
    _storage?.setImmersivePinned(value);
  }

  @override
  Widget build(BuildContext context) {
    // Always draw with the "dark" theme of the user's appearance settings
    // (accent color, corner radius, and glass strength all apply)
    final theme =
        context.watch<AppearanceProvider?>()?.theme(Brightness.dark) ??
        MD3ETheme.dark;
    return Theme(
      data: theme,
      child: AnnotatedRegion<SystemUiOverlayStyle>(
        value: systemBarsStyle(Brightness.dark),
        child: Builder(builder: _buildContent),
      ),
    );
  }

  Widget _buildContent(BuildContext context) {
    // Remote mode: show the remote track, with the device name in the title
    // row (control rules match the player bar)
    final remote = ConnectActions.showRemote(context);
    final track = remote
        ? context.select<ConnectProvider?, SpotifyTrack?>(
            (c) => c?.displayTrack,
          )
        : context.select<PlaybackProvider, SpotifyTrack?>(
            (p) => p.currentTrack,
          );
    // While remote controlling, the top bar shows the real source on the
    // remote device (playlist / album ...); the device name is already on
    // the device button at the bottom; fall back to the device name only
    // when the remote context is unknown
    final playbackContext = remote
        ? context.select<ConnectProvider?, PlaybackContext>((c) {
            final remoteContext = c?.remoteContext ?? PlaybackContext.none;
            return remoteContext.isNone
                ? PlaybackContext.device(c?.activeDevice?.name ?? '')
                : remoteContext;
          })
        : context.select<PlaybackProvider, PlaybackContext>(
            (p) => p.displayContext,
          );
    final colorScheme = Theme.of(context).colorScheme;
    final fullscreen = widget.fullscreen;
    final radius = fullscreen
        ? BorderRadius.zero
        : BorderRadius.circular(context.tokens.corner(32));
    if (track == null) {
      return _closeOnEscape(
        context,
        _NothingPlaying(
          color: colorScheme.surfaceContainerLowest,
          borderRadius: radius,
        ),
      );
    }

    final content = ClipRRect(
      borderRadius: radius,
      clipBehavior: radius == BorderRadius.zero ? Clip.none : Clip.antiAlias,
      // The control card and the lyrics page's glass buttons share the same
      // background sample (as the immersive lyrics page already does);
      // otherwise each LiquidGlass copies the content below separately.
      child: BackdropGroup(
        child: PlayerSceneView(
          track: track,
          playbackContext: playbackContext,
          remote: remote,
          initialView: widget.initialView,
          expansionAnimation: widget.expansionAnimation,
          pinned: _pinned,
          onPinnedChanged: _setPinned,
        ),
      ),
    );
    // Pull-down-to-collapse in full screen is taken over by the shell
    // (PlayerExpansionTransition): it is outside the route's IgnorePointer,
    // so it can be grabbed again mid-collapse.
    return _closeOnEscape(context, _DeferPop(child: content));
  }

  /// Esc closes the player (desktop keyboard). Placed outermost: when focus is
  /// on any inner button, the key bubbles up here as well; upper routes such
  /// as the destination menu and the device picker have their own focus
  /// scopes and handle Esc first.
  Widget _closeOnEscape(BuildContext context, Widget child) =>
      CallbackShortcuts(
        bindings: {
          const SingleActivator(LogicalKeyboardKey.escape): () =>
              Navigator.maybePop(context),
        },
        child: Focus(autofocus: true, skipTraversal: true, child: child),
      );
}

/// The close button / system back / Esc all reach here via maybePop: the
/// route performs an interruptible collapse.
///
/// Kept as a separate widget: `ModalRoute.of` notifies its dependents when
/// routes such as menus pop up / close above it, and placing it in
/// [_FullPlayerSheetState] would rebuild the whole player scene (including
/// the full lyrics) along with it; here [child] is the same instance, so
/// only this level rebuilds.
class _DeferPop extends StatefulWidget {
  const _DeferPop({required this.child});

  final Widget child;

  @override
  State<_DeferPop> createState() => _DeferPopState();
}

class _DeferPopState extends State<_DeferPop> with WidgetsBindingObserver {
  _PlayerPageRoute? _route;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  // Android's back gesture: the player already follows the finger before it is
  // decided whether it closes
  @override
  bool handleStartBackGesture(PredictiveBackEvent backEvent) =>
      BackGesturePreview.enabled &&
      !backEvent.isButtonEvent &&
      (_route?.backGestureStart() ?? false);

  @override
  void handleUpdateBackGestureProgress(PredictiveBackEvent backEvent) =>
      _route?.backGestureUpdate(backEvent.progress);

  @override
  void handleCommitBackGesture() => _route?.backGestureEnd(close: true);

  @override
  void handleCancelBackGesture() => _route?.backGestureEnd(close: false);

  @override
  Widget build(BuildContext context) {
    final route = ModalRoute.of(context);
    _route = route is _PlayerPageRoute ? route : null;
    if (route != null && route is! _PlayerPageRoute) return widget.child;
    return PopScope<void>(
      canPop: false,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop && route is _PlayerPageRoute) route.dismiss();
      },
      child: widget.child,
    );
  }
}

/// Placeholder when there is no current track (e.g. the panel is still open
/// after the queue is cleared).
class _NothingPlaying extends StatelessWidget {
  final Color color;
  final BorderRadius borderRadius;

  const _NothingPlaying({required this.color, required this.borderRadius});

  @override
  Widget build(BuildContext context) {
    return DecoratedBox(
      decoration: BoxDecoration(color: color, borderRadius: borderRadius),
      child: SafeArea(
        child: Stack(
          children: [
            Align(
              alignment: Alignment.topLeft,
              child: IconButton(
                icon: const Icon(Icons.keyboard_arrow_down_rounded, size: 30),
                tooltip: context.l10n.commonClose,
                onPressed: () => Navigator.maybePop(context),
              ),
            ),
            Center(
              child: EmptyState(
                icon: Icons.music_note_rounded,
                title: context.l10n.playerNothingPlayingTitle,
                message: context.l10n.playerNothingPlayingMessage,
              ),
            ),
          ],
        ),
      ),
    );
  }
}
