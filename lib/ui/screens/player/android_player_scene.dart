import 'dart:math' as math;

import 'package:flutter/foundation.dart' show defaultTargetPlatform;
import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:hyper_glass/hyper_glass.dart';

import '../../../theme/flutify_tokens.dart';
import '../../widgets/freeze_when_covered.dart';
import '../../widgets/hyper_surface.dart';
import '../../widgets/liquid_glass.dart';
import 'lyrics/player_lyrics_preview.dart';
import 'player_lyrics_layout.dart';
import 'player_lyrics_motion.dart';

/// Explicit interaction from a scene descendant that pointer tracking misses,
/// such as keyboard activation or a menu in the root overlay. The nearest
/// [AndroidPlayerScene] reveals its controls and restarts the idle fold.
class PlayerSceneActivityNotification extends Notification {
  const PlayerSceneActivityNotification();
}

/// Shared player composition for every platform. Each slot keeps its identity as its bounds move;
/// playback and translation remain owned by the existing player widgets.
class AndroidPlayerScene extends StatefulWidget {
  const AndroidPlayerScene({
    super.key,
    required this.lyricsMode,
    required this.queueMode,
    required this.background,
    required this.lyricsBackground,
    required this.topBar,
    this.title,
    this.titleBuilder,
    this.controls,
    this.controlsBuilder,
    this.footer,
    this.footerBuilder,
    this.controlsHeightReduction = 0,
    this.footerHeightReduction = 0,
    required this.artworkBuilder,
    required this.lyrics,
    this.lyricsPreview,
    required this.translation,
    required this.queue,
    this.onArtworkTap,
    this.interactionSuspended = false,
    this.maxLandscapeWidth = 960,
    this.controlsOnLeft = false,
    this.activity,
    this.onControlsVisibleChanged,
    this.hideFooterWhenIdle = false,
    this.expandControlsOnArtworkTap = false,
    this.idleMini,
    this.expandOut,
    this.pinned = false,
    this.initiallyExpanded = false,
  }) : assert((title == null) != (titleBuilder == null)),
       assert((controls == null) != (controlsBuilder == null)),
       assert((footer == null) != (footerBuilder == null));

  final bool lyricsMode;
  final bool queueMode;
  final Widget background;
  final Widget lyricsBackground;
  final Widget topBar;

  final Widget? title;

  /// Alternative to [title], using the artwork's already-eased progress (0–1).
  final Widget Function(BuildContext context, double progress)? titleBuilder;
  final Widget? controls;
  final Widget Function(BuildContext context, double progress)? controlsBuilder;
  final Widget? footer;
  final Widget Function(BuildContext context, double progress)? footerBuilder;

  /// Expanded minus compact height, keeping flight endpoints fixed while
  /// controls reflow. Builders must interpolate their heights with progress.
  final double controlsHeightReduction;
  final double footerHeightReduction;
  final Widget Function(BuildContext context, double size, double progress)
  artworkBuilder;
  final Widget lyrics;

  /// A few lyric lines under the large artwork, shown only in the artwork view.
  final Widget? lyricsPreview;
  final Widget translation;
  final Widget queue;
  final VoidCallback? onArtworkTap;
  final bool interactionSuspended;

  /// Content width cap when the scene is laid out in landscape.
  final double maxLandscapeWidth;

  /// Landscape only: controls card on the left, lyrics / artwork / queue on the right.
  final bool controlsOnLeft;

  /// External pointer activity (e.g. hovering a button the host draws above the
  /// scene) that keeps the controls awake without tapping into this scene.
  final Listenable? activity;

  /// Reports whether the auto-hiding chrome is currently shown, so a host can
  /// hide its own floating buttons together with the scene's controls.
  final ValueChanged<bool>? onControlsVisibleChanged;

  /// Also hide the footer (device / lyrics / queue buttons) while idle.
  final bool hideFooterWhenIdle;

  /// Landscape + [controlsOnLeft]: tapping the card's cover enlarges / restores
  /// the controls card instead of returning to the artwork view.
  final bool expandControlsOnArtworkTap;

  /// Compact bar (cover, title, a few buttons) shown in the footer while the
  /// controls card is folded away by inactivity; replaces the hidden footer.
  final Widget? idleMini;

  /// Mirrors the controls-card expansion (0–1) so the host can scale text.
  final ValueNotifier<double>? expandOut;

  /// Pinned control area: does not collapse into the bottom mini bar
  /// automatically.
  final bool pinned;

  /// In landscape with [controlsOnLeft], starts directly with the enlarged
  /// control card (large cover).
  final bool initiallyExpanded;
  @override
  State<AndroidPlayerScene> createState() => _AndroidPlayerSceneState();
}

class _AndroidPlayerSceneState extends State<AndroidPlayerScene>
    with TickerProviderStateMixin, WidgetsBindingObserver {
  late final PlayerLyricsController _motion;
  final PlayerLyricsGeometry _geometry = PlayerLyricsGeometry();
  bool _tickerEnabled = true;
  bool _appActive = true;
  bool _queueMounted = false;
  bool _lyricsMounted = false;

  static bool get _android => defaultTargetPlatform == TargetPlatform.android;
  bool? _reportedVisible;
  Offset? _lastHover;
  final GlobalKey _miniKey = GlobalKey();
  late final AnimationController _expand;

  /// Android control card: cross-fade between the full soft glass surface (1)
  /// and the flat, unblurred material (0), see [_androidCard].
  late final AnimationController _cardGlass;
  bool _reduceMotion = false;
  bool _expanded = false;
  bool _initialExpandDone = false;
  bool get _cardMode => widget.lyricsMode || widget.queueMode;

  /// Corner radius of the lyrics / queue control cards. The original 28 looked
  /// too round next to the 48-high buttons and capsules in the card, so it
  /// was reduced to 22.
  static const double _cardCorner = 22;

  @override
  void initState() {
    super.initState();
    _motion = PlayerLyricsController(vsync: this);
    _expand = AnimationController(vsync: this);
    _expand.addListener(_publishExpand);
    _lastTransition = _motion.transition.value;
    _cardGlass = AnimationController(
      vsync: this,
      value: _lastTransition >= 1 ? 1 : 0,
    );
    _motion.transition.addListener(_syncCardGlass);
    _queueMounted = widget.queueMode;
    _lyricsMounted = widget.lyricsMode;
    _appActive =
        WidgetsBinding.instance.lifecycleState == null ||
        WidgetsBinding.instance.lifecycleState == AppLifecycleState.resumed;
    WidgetsBinding.instance.addObserver(this);
    GestureBinding.instance.pointerRouter.addGlobalRoute(_releasePointer);
    widget.activity?.addListener(_externalActivity);
    _motion.addListener(_reportChrome);
    _motion.setPinned(widget.pinned);
  }

  void _toggleExpand() {
    _expanded = !_expanded;
    _motion.activity();
    _expand.animateTo(
      _expanded ? 1 : 0,
      duration: context.motion(PlayerLyricsMotion.foldDuration),
      curve: PlayerLyricsMotion.foldCurve,
    );
  }

  void _externalActivity() => _motion.activity();

  /// Once the card is in place (progress == 1), the flat material fades into
  /// the full surface; as soon as collapsing starts it fades back to the flat
  /// material, and only the flat material is drawn mid-transition (see
  /// [_androidCard]).
  void _syncCardGlass() {
    if (!_android) return;
    final value = _motion.transition.value;
    final last = _lastTransition;
    _lastTransition = value;
    final target = value >= 1 ? 1.0 : 0.0;
    // When jumping straight into place (opening directly on the lyrics page,
    // motion off), the card is also placed directly without an extra
    // fade-in
    if (_reduceMotion || (value - last).abs() >= 1) {
      _cardGlass.value = target;
      return;
    }
    if (_cardGlass.value == target) return;
    final forward = target == 1;
    final status = _cardGlass.status;
    if (forward
        ? status == AnimationStatus.forward
        : status == AnimationStatus.reverse) {
      return;
    }
    _cardGlass.animateTo(
      target,
      duration: forward ? _cardGlassIn : _cardGlassOut,
      curve: Curves.easeOut,
    );
  }

  double _lastTransition = 0;

  static const _cardGlassIn = Duration(milliseconds: 220);
  // While collapsing the card is moving, and the full surface must repaint
  // its border and shadow every frame, so keep this stretch as short as
  // possible
  static const _cardGlassOut = Duration(milliseconds: 120);

  void _publishExpand() => widget.expandOut?.value = _expand.value;

  // The controller notifies from inside build (setView); defer the host callback.
  void _reportChrome() {
    final visible = _motion.controlsVisible;
    if (visible == (_reportedVisible ?? true)) return;
    _reportedVisible = visible;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) widget.onControlsVisibleChanged?.call(visible);
    });
  }

  // Hover events can be re-sent while the content under a still cursor moves
  // (auto-scrolling lyrics); only real pointer movement counts as activity.
  void _hover(PointerHoverEvent event) {
    if (event.position == _lastHover) return;
    _lastHover = event.position;
    // A still-folded mini bar stays folded while the pointer is on it, so its
    // buttons can be clicked without the card unfolding underneath the cursor.
    if (widget.idleMini != null && !_motion.controlsVisible) {
      final box = _miniKey.currentContext?.findRenderObject();
      if (box is RenderBox && box.attached && box.hasSize) {
        final local = box.globalToLocal(event.position);
        if ((Offset.zero & box.size).contains(local)) return;
      }
    }
    _motion.passiveActivity();
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _reduceMotion = context.reduceMotion;
    _motion.configure(
      reduceMotion: context.reduceMotion,
      accessibleNavigation: MediaQuery.accessibleNavigationOf(context),
    );
    _motion.setView(lyrics: widget.lyricsMode, queue: widget.queueMode);
    _motion.setInteractionSuspended(widget.interactionSuspended);
    _tickerEnabled = TickerMode.valuesOf(context).enabled;
    _motion.setActive(_appActive && _tickerEnabled);
  }

  @override
  void didUpdateWidget(AndroidPlayerScene oldWidget) {
    super.didUpdateWidget(oldWidget);
    _queueMounted = _queueMounted || widget.queueMode;
    _lyricsMounted = _lyricsMounted || widget.lyricsMode;
    _motion.setView(lyrics: widget.lyricsMode, queue: widget.queueMode);
    _motion.setInteractionSuspended(widget.interactionSuspended);
    _motion.setPinned(widget.pinned);
    if (!_cardMode && _expanded) {
      _expanded = false;
      _expand.animateTo(
        0,
        duration: PlayerLyricsMotion.foldDuration,
        curve: PlayerLyricsMotion.foldCurve,
      );
    }
    if (oldWidget.activity != widget.activity) {
      oldWidget.activity?.removeListener(_externalActivity);
      widget.activity?.addListener(_externalActivity);
    }
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    // Desktop: an unfocused window reports `inactive` while still on screen,
    // and the controls must keep auto-hiding there. On mobile `inactive` is a
    // real interruption (call, system sheet) and still pauses the timer.
    final desktop = const {
      TargetPlatform.windows,
      TargetPlatform.linux,
      TargetPlatform.macOS,
    }.contains(defaultTargetPlatform);
    _appActive =
        state == AppLifecycleState.resumed ||
        (desktop && state == AppLifecycleState.inactive);
    _motion.setActive(_appActive && _tickerEnabled);
  }

  void _releasePointer(PointerEvent event) {
    // A reveal, modal, or route transition may change the original hit tree.
    // Complete only pointers this scene enrolled, even if local up is lost.
    if (event is PointerUpEvent || event is PointerCancelEvent) {
      _motion.pointerUp(event.pointer);
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    widget.activity?.removeListener(_externalActivity);
    _motion.removeListener(_reportChrome);
    _expand.dispose();
    _motion.transition.removeListener(_syncCardGlass);
    _cardGlass.dispose();
    GestureBinding.instance.pointerRouter.removeGlobalRoute(_releasePointer);
    _motion.dispose();
    super.dispose();
  }

  /// Lyrics flight and the idle fold share this chip. Folding eases [chrome]
  /// most of the way down immediately; [PlayerLyricsMotion.chipFold] keeps the
  /// chip readable while it rides the card, then settles it away.
  double get _translationPresence =>
      (_motion.translationReveal.value *
              PlayerLyricsMotion.chipFold(_motion.chrome.value))
          .clamp(0.0, 1.0);

  Widget _chrome(Widget child, {double factor = 1, double? opacity}) {
    final fade = (opacity ?? _motion.chrome.value * factor).clamp(0.0, 1.0);
    final blocked = !_motion.controlsVisible || fade == 0;
    return ExcludeFocus(
      excluding: blocked,
      child: ExcludeSemantics(
        excluding: blocked,
        child: IgnorePointer(
          ignoring: blocked,
          child: Opacity(opacity: fade, child: child),
        ),
      ),
    );
  }

  /// Android soft glass control card.
  ///
  /// Mid-transition (0 < progress < 1) the card moves and scales every frame:
  /// the full surface has to stack background blur, shadow, and bloom inside
  /// an offscreen Opacity layer, which Impeller must redo every frame, so
  /// only the flat, unblurred material is drawn then (the same blend color,
  /// with opacity by progress). The background is the heavily blurred
  /// flowing cover, so the flat material looks almost identical to the full
  /// surface.
  ///
  /// Once in place, it does not switch to the full surface all at once: the
  /// full surface is laid underneath first and the flat material fades out
  /// over [_cardGlassIn]; when collapsing starts it is reversed, with the
  /// full surface fading out over [_cardGlassOut] and handing over to the
  /// flat material, which keeps fading.
  /// In power saving mode or with background blur off, the full surface is a
  /// solid color anyway, so both sides draw the solid color.
  Widget _androidCard(BuildContext context, double progress) {
    final t = progress.clamp(0.0, 1.0);
    final glass = _cardGlass.value;
    final full = t * glass, flat = t * (1 - glass);
    final radius = context.tokens.radius(_cardCorner);
    final material = HyperBlendSurface.bar(context);
    const tint = Color(0x33101216);
    final solidOnly = HyperBlendSurface.solidOnly(context);
    return _cardHitRegion(
      Stack(
        key: const ValueKey('lyrics-control-card'),
        fit: StackFit.expand,
        children: [
          if (full > 0)
            Opacity(
              key: const ValueKey('lyrics-control-card-glass'),
              opacity: full,
              child: HyperBlendSurface(
                material: material,
                borderRadius: radius,
                bloom: HyperBlendSurface.barBloom(context),
                shadow: true,
                child: const ColoredBox(color: tint),
              ),
            ),
          if (flat > 0)
            ClipRRect(
              key: const ValueKey('lyrics-control-card-flat'),
              borderRadius: radius,
              child: CustomPaint(
                painter: _FlatCardPainter(
                  material: material,
                  solid: solidOnly,
                  tint: tint,
                  opacity: flat,
                ),
              ),
            ),
        ],
      ),
    );
  }

  Widget _cardHitRegion(Widget child) => GestureDetector(
    behavior: HitTestBehavior.opaque,
    excludeFromSemantics: true,
    onTap: _cardMode ? _motion.activity : null,
    onVerticalDragUpdate: _cardMode ? (_) {} : null,
    child: child,
  );

  Widget _body(PlayerSceneSlot slot, Widget child) => ExcludeFocus(
    excluding: !_motion.controlsVisible,
    child: ExcludeSemantics(
      excluding: !_motion.controlsVisible,
      child: IgnorePointer(
        ignoring: !_motion.controlsVisible,
        child: ClipRect(
          clipper: PlayerCardBodyClipper(geometry: _geometry, slot: slot),
          child: child,
        ),
      ),
    ),
  );

  @override
  Widget build(BuildContext context) =>
      NotificationListener<PlayerSceneActivityNotification>(
        onNotification: (_) {
          _motion.activity();
          return true;
        },
        child: _scene(context),
      );

  Widget _scene(BuildContext context) => Listener(
    behavior: HitTestBehavior.translucent,
    onPointerDown: (event) => _motion.pointerDown(event.pointer),
    onPointerMove: (event) => _motion.pointerMove(event.pointer, event.delta),
    onPointerUp: (event) => _motion.pointerUp(event.pointer),
    onPointerCancel: (event) => _motion.pointerUp(event.pointer),
    onPointerSignal: (_) => _motion.passiveActivity(),
    child: MouseRegion(
      onHover: _hover,
      child: AnimatedBuilder(
        animation: Listenable.merge([_motion, _expand, _cardGlass]),
        builder: (context, _) {
          final progress = _motion.transition.value;
          final lyricsProgress = _motion.lyricsProgress;
          final queueProgress = _motion.queueTransition.value;
          final hasLyrics = widget.lyricsMode || lyricsProgress > 0;
          // Neither pane owns gestures/accessibility during the crossfade:
          // a tap on an outgoing row must not play or seek the incoming pane.
          final lyricsInteractive = widget.lyricsMode && lyricsProgress == 1;
          final queueInteractive = widget.queueMode && queueProgress == 1;
          Widget slot(PlayerSceneSlot id, Widget child) =>
              LayoutId(id: id, child: child);
          final background = Stack(
            fit: StackFit.expand,
            children: [
              widget.background,
              if (hasLyrics)
                IgnorePointer(
                  child: Opacity(
                    key: const ValueKey('lyrics-background-blend'),
                    opacity: lyricsProgress,
                    child: widget.lyricsBackground,
                  ),
                ),
            ],
          );
          return _withBackground(
            context,
            background,
            SafeArea(
              child: LayoutBuilder(
                builder: (context, box) {
                  // Same landscape check as PlayerLyricsLayout: the capped
                  // width >= 600 and greater than the height; otherwise
                  // limit the width as portrait (no longer relying on the
                  // whole window's MediaQuery orientation, which let wide
                  // windows take the portrait layout without a width limit)
                  final capped = math.min(
                    box.maxWidth,
                    widget.maxLandscapeWidth,
                  );
                  final landscape = capped >= 600 && capped > box.maxHeight;
                  // The collapsed mini bar is only used in landscape; in
                  // portrait it collapses entirely
                  final idleMini = landscape && widget.controlsOnLeft
                      ? widget.idleMini
                      : null;
                  if (widget.initiallyExpanded &&
                      !_initialExpandDone &&
                      landscape &&
                      widget.controlsOnLeft &&
                      _cardMode) {
                    _initialExpandDone = true;
                    WidgetsBinding.instance.addPostFrameCallback((_) {
                      if (!mounted || _expanded) return;
                      _expanded = true;
                      _expand.value = 1;
                    });
                  }
                  return Center(
                    child: ConstrainedBox(
                      constraints: BoxConstraints(
                        maxWidth: landscape ? widget.maxLandscapeWidth : 480,
                      ),
                      child: ClipRect(
                        child: CustomMultiChildLayout(
                          delegate: PlayerLyricsLayout(
                            progress: progress,
                            chrome: _motion.chrome.value,
                            geometry: _geometry,
                            lyricsProgress: lyricsProgress,
                            queueProgress: queueProgress,
                            controlsOnLeft: widget.controlsOnLeft,
                            expand: _expand.value * _motion.chrome.value,
                            controlsHeightReduction:
                                widget.controlsHeightReduction,
                            footerHeightReduction: widget.footerHeightReduction,
                            previewInset: PlayerLyricsPreview.horizontalInset,
                            previewMinHeight: PlayerLyricsPreview.minHeight,
                          ),
                          children: [
                            // Android: once opened, lyrics stay resident
                            // (Offstage + TickerMode, like the queue), so
                            // tapping "Lyrics" again does not have to build
                            // and lay out the whole song's lyrics from scratch
                            // on the first transition frame
                            if (hasLyrics || (_android && _lyricsMounted))
                              slot(
                                PlayerSceneSlot.lyrics,
                                Offstage(
                                  offstage: !hasLyrics,
                                  child: TickerMode(
                                    enabled: hasLyrics,
                                    child: ExcludeFocus(
                                      excluding: !lyricsInteractive,
                                      child: ExcludeSemantics(
                                        excluding: !lyricsInteractive,
                                        child: IgnorePointer(
                                          ignoring: !lyricsInteractive,
                                          child: ClipRect(
                                            child: Opacity(
                                              key: const ValueKey(
                                                'player-lyrics-opacity',
                                              ),
                                              opacity: lyricsProgress,
                                              child: widget.lyrics,
                                            ),
                                          ),
                                        ),
                                      ),
                                    ),
                                  ),
                                ),
                              ),
                            slot(
                              PlayerSceneSlot.queue,
                              Offstage(
                                offstage:
                                    !widget.queueMode && queueProgress == 0,
                                child: TickerMode(
                                  enabled: widget.queueMode,
                                  child: ExcludeFocus(
                                    excluding: !queueInteractive,
                                    child: ExcludeSemantics(
                                      excluding: !queueInteractive,
                                      child: IgnorePointer(
                                        ignoring: !queueInteractive,
                                        child: Opacity(
                                          key: const ValueKey(
                                            'player-queue-opacity',
                                          ),
                                          opacity: queueProgress,
                                          child: _queueMounted
                                              ? widget.queue
                                              : const SizedBox.expand(),
                                        ),
                                      ),
                                    ),
                                  ),
                                ),
                              ),
                            ),
                            slot(
                              PlayerSceneSlot.surface,
                              // Soft glass: the official HyperGlassScene
                              // fades the card glass in with progress; keep
                              // it as is.
                              // MD3E: use the non-linear _FrameReveal
                              // transition so the box does not pop in / out.
                              context.tokens.hyperMaterial
                                  ? IgnorePointer(
                                      ignoring: progress == 0,
                                      child: _android
                                          ? _androidCard(context, progress)
                                          : Opacity(
                                              opacity: progress,
                                              child: _cardHitRegion(
                                                HyperBlendSurface(
                                                  key: const ValueKey(
                                                    'lyrics-control-card',
                                                  ),
                                                  material:
                                                      HyperBlendSurface.bar(
                                                        context,
                                                      ),
                                                  borderRadius: context.tokens
                                                      .radius(_cardCorner),
                                                  bloom:
                                                      HyperBlendSurface.barBloom(
                                                        context,
                                                      ),
                                                  shadow: true,
                                                  child: const ColoredBox(
                                                    color: Color(0x33101216),
                                                  ),
                                                ),
                                              ),
                                            ),
                                    )
                                  : _FrameReveal(
                                      t: _motion.frame.value,
                                      blurSigma: context.tokens.glassSigma,
                                      borderRadius: context.tokens.radius(
                                        _cardCorner,
                                      ),
                                      child: _cardHitRegion(
                                        const ColoredBox(
                                          key: ValueKey('lyrics-control-card'),
                                          color: Color(0x59101216),
                                        ),
                                      ),
                                    ),
                            ),
                            slot(
                              PlayerSceneSlot.title,
                              _body(
                                PlayerSceneSlot.title,
                                _cardHitRegion(
                                  widget.titleBuilder?.call(
                                        context,
                                        progress,
                                      ) ??
                                      widget.title!,
                                ),
                              ),
                            ),
                            slot(
                              PlayerSceneSlot.controls,
                              _body(
                                PlayerSceneSlot.controls,
                                _cardHitRegion(
                                  widget.controlsBuilder?.call(
                                        context,
                                        progress,
                                      ) ??
                                      widget.controls!,
                                ),
                              ),
                            ),
                            slot(
                              PlayerSceneSlot.footer,
                              idleMini != null
                                  ? Stack(
                                      children: [
                                        _chrome(
                                          _cardHitRegion(
                                            widget.footerBuilder?.call(
                                                  context,
                                                  progress,
                                                ) ??
                                                widget.footer!,
                                          ),
                                        ),
                                        // Do not mount the mini bar while the
                                        // control area is fully shown, to
                                        // avoid duplicate title text
                                        if (!_motion.controlsVisible ||
                                            _motion.chrome.value < 1)
                                          Positioned.fill(
                                            child: ExcludeFocus(
                                              excluding:
                                                  _motion.controlsVisible,
                                              child: ExcludeSemantics(
                                                excluding:
                                                    _motion.controlsVisible,
                                                child: IgnorePointer(
                                                  ignoring:
                                                      _motion.controlsVisible,
                                                  child: Opacity(
                                                    key: _miniKey,
                                                    opacity:
                                                        (1 -
                                                            _motion
                                                                .chrome
                                                                .value) *
                                                        progress,
                                                    // The folded pill is exactly the footer rect.
                                                    child: Center(
                                                      child: idleMini,
                                                    ),
                                                  ),
                                                ),
                                              ),
                                            ),
                                          ),
                                      ],
                                    )
                                  : widget.hideFooterWhenIdle
                                  ? _chrome(
                                      _cardHitRegion(
                                        widget.footerBuilder?.call(
                                              context,
                                              progress,
                                            ) ??
                                            widget.footer!,
                                      ),
                                    )
                                  : _cardHitRegion(
                                      widget.footerBuilder?.call(
                                            context,
                                            progress,
                                          ) ??
                                          widget.footer!,
                                    ),
                            ),
                            // Gone once the artwork has landed in the card,
                            // so it follows no lyrics behind the lyrics view
                            if (widget.lyricsPreview != null && progress < 1)
                              slot(
                                PlayerSceneSlot.preview,
                                ExcludeFocus(
                                  excluding: _cardMode,
                                  child: ExcludeSemantics(
                                    excluding: _cardMode,
                                    child: IgnorePointer(
                                      ignoring: _cardMode || progress >= 0.4,
                                      child: Opacity(
                                        // Out of the way before the artwork
                                        // and the lyrics cross it
                                        opacity: (1 - progress * 2.5).clamp(
                                          0.0,
                                          1.0,
                                        ),
                                        child: RepaintBoundary(
                                          child: widget.lyricsPreview,
                                        ),
                                      ),
                                    ),
                                  ),
                                ),
                              ),
                            slot(
                              PlayerSceneSlot.artwork,
                              _body(
                                PlayerSceneSlot.artwork,
                                Semantics(
                                  label: _cardMode
                                      ? MaterialLocalizations.of(
                                          context,
                                        ).backButtonTooltip
                                      : null,
                                  button:
                                      _cardMode && widget.onArtworkTap != null,
                                  child: GestureDetector(
                                    behavior: HitTestBehavior.opaque,
                                    onTap: _cardMode
                                        ? (widget.expandControlsOnArtworkTap &&
                                                  landscape &&
                                                  widget.controlsOnLeft
                                              ? _toggleExpand
                                              : widget.onArtworkTap)
                                        : null,
                                    onVerticalDragUpdate: _cardMode
                                        ? (_) {}
                                        : null,
                                    child: IgnorePointer(
                                      ignoring:
                                          (widget.lyricsMode ||
                                              widget.queueMode) &&
                                          !(widget.controlsOnLeft && landscape),
                                      child: ExcludeSemantics(
                                        excluding: _cardMode,
                                        child: LayoutBuilder(
                                          builder: (context, box) =>
                                              widget.artworkBuilder(
                                                context,
                                                box.maxWidth,
                                                progress,
                                              ),
                                        ),
                                      ),
                                    ),
                                  ),
                                ),
                              ),
                            ),
                            slot(
                              PlayerSceneSlot.toolbar,
                              ExcludeFocus(
                                excluding: !lyricsInteractive,
                                child: ExcludeSemantics(
                                  excluding: !lyricsInteractive,
                                  child: IgnorePointer(
                                    ignoring: !lyricsInteractive,
                                    child: _chrome(
                                      _TranslationPop(
                                        t: _translationPresence,
                                        child: widget.translation,
                                      ),
                                      opacity: _translationPresence,
                                    ),
                                  ),
                                ),
                              ),
                            ),
                            slot(PlayerSceneSlot.top, widget.topBar),
                          ],
                        ),
                      ),
                    ),
                  );
                },
              ),
            ),
          );
        },
      ),
    ),
  );

  /// With the "Soft glass" material, the whole background (flowing cover
  /// background + lyrics background) is used as the sampling source of a
  /// [HyperGlassScene], so the LiquidGlass controls on top render as real
  /// soft glass; no scene is built in power saving mode.
  Widget _withBackground(
    BuildContext context,
    Widget background,
    Widget foreground,
  ) {
    final tokens = context.tokens;
    if (tokens.hyperMaterial && !tokens.powerSaving) {
      // The background is the flowing cover already blurred at σ70, with no
      // detail: capture it at 1/4 resolution (1/16 of the pixels); the glass
      // refraction looks the same while the per-frame capture and sampling
      // cost drops sharply
      // While the "⋯" menu or share panel covers it, the whole page is
      // frozen into an image: the overlay's background blur no longer
      // repaints the glass and lyrics every frame
      return FreezeWhenCovered(
        enabled: _android,
        child: _PlayerGlassScene(
          android: _android,
          // Android (Impeller): when switching lyrics / queue or while the
          // card expands or collapses, the background is not recaptured and
          // each glass's refraction texture is not recomputed every frame;
          // the glass reuses one full-screen capture taken when the
          // transition starts
          paused: _android && _motion.isAnimating,
          background: background,
          child: foreground,
        ),
      );
    }
    return FreezeWhenCovered(
      enabled: _android,
      child: Stack(fit: StackFit.expand, children: [background, foreground]),
    );
  }
}

/// Soft glass scene for the player screen. "Whether a popup covers it" is
/// read only at this level: when tapping "⋯" opens the menu or the menu
/// closes, only this rebuilds, [background] and [child] are the same
/// instances, and the whole player screen (title, controls, cover, lyrics)
/// no longer rebuilds on the menu's first frame.
class _PlayerGlassScene extends StatelessWidget {
  const _PlayerGlassScene({
    required this.android,
    required this.paused,
    required this.background,
    required this.child,
  });

  final bool android;
  final bool paused;
  final Widget background;
  final Widget child;

  @override
  Widget build(BuildContext context) => HyperGlassScene(
    background: background,
    captureScale: 0.25,
    // Android (Impeller): while a menu or other popup covers it, just stop
    // capturing and keep the current image; unlike transitions, do not take
    // an extra full-screen capture and recompute each glass's refraction
    // texture, or the first frame after tapping "⋯" would stutter
    animate: !android || (ModalRoute.isCurrentOf(context) ?? true),
    paused: paused,
    // Android's flowing background only produces a frame every 42ms (every
    // 33ms while it follows the beat, too soft for the glass to show the
    // difference), so the glass capturing every 42ms is enough; otherwise a
    // 120Hz screen would take full-screen captures and recompute every
    // glass's refraction texture 120 times a second, making the phone hotter
    // and slower over time
    minCaptureInterval: android
        ? const Duration(milliseconds: 42)
        : Duration.zero,
    // The background is the heavily blurred flowing cover: when tapping the
    // capsule to expand the player screen, the content moves up and fades in
    // frame by frame; the glass no longer repaints every frame but reuses
    // the result from a few frames earlier, repainting at the current
    // position once a new capture lands
    smoothBackground: android,
    child: child,
  );
}

/// Frosted frame around the gathered metadata.
///
/// Opacity and a slight settle use [PlayerLyricsMotion.frameCurve], which is
/// slower to arrive than the shared-element flight. The frame stays readable
/// while the song info spreads, then dissolves instead of popping off.
class _FrameReveal extends StatelessWidget {
  const _FrameReveal({
    required this.t,
    required this.blurSigma,
    required this.borderRadius,
    required this.child,
  });

  final double t;
  final double blurSigma;
  final BorderRadius borderRadius;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final reveal = t.clamp(0.0, 1.0);
    final scale = reveal == 0 ? 1.0 : 0.96 + 0.04 * reveal;
    return IgnorePointer(
      ignoring: reveal == 0,
      child: Opacity(
        opacity: reveal,
        child: Transform.scale(
          scale: scale,
          alignment: Alignment.bottomCenter,
          filterQuality: FilterQuality.low,
          child: LiquidGlass(
            borderRadius: borderRadius,
            blur: blurSigma * reveal,
            backdrop: reveal > 0,
            child: child,
          ),
        ),
      ),
    );
  }
}

/// Translation chip pops in and back on the same flight as the lyrics frame.
class _TranslationPop extends StatelessWidget {
  const _TranslationPop({required this.t, required this.child});

  final double t;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final reveal = t.clamp(0.0, 1.0);
    // Settled: draw the chip untouched so the glyph matches upstream exactly.
    if (reveal >= 1) return child;
    // No filterQuality: keep the glyph as vector paths instead of a
    // low-quality raster while it scales.
    return Transform.scale(
      scale: 0.86 + 0.14 * reveal,
      alignment: Alignment.bottomRight,
      child: child,
    );
  }
}

/// Flat card material without background blur: the blend color of
/// [material] (or a solid fallback in power saving mode) with a [tint]
/// layer on top, each layer's opacity scaled by [opacity], without an
/// offscreen layer.
class _FlatCardPainter extends CustomPainter {
  const _FlatCardPainter({
    required this.material,
    required this.solid,
    required this.tint,
    required this.opacity,
  });

  final BlendMaterial material;
  final bool solid;
  final Color tint;
  final double opacity;

  @override
  void paint(Canvas canvas, Size size) {
    final rect = Offset.zero & size;
    if (solid) {
      final c = material.fallback;
      canvas.drawRect(
        rect,
        Paint()..color = c.withValues(alpha: c.a * opacity),
      );
    } else {
      HyperBlendSurface.paintLayers(
        canvas,
        rect,
        material.layers,
        opacity: opacity,
      );
    }
    canvas.drawRect(
      rect,
      Paint()..color = tint.withValues(alpha: tint.a * opacity),
    );
  }

  @override
  bool shouldRepaint(_FlatCardPainter old) =>
      old.material != material ||
      old.solid != solid ||
      old.tint != tint ||
      old.opacity != opacity;
}
