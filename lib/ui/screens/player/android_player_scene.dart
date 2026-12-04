import 'dart:async';
import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/foundation.dart' show defaultTargetPlatform;
import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter/physics.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:hyper_glass/hyper_glass.dart';

import '../../../core/theme/flutify_tokens.dart';
import '../../widgets/hyper_surface.dart';
import '../../widgets/liquid_glass.dart';
import 'player_lyrics_layout.dart';
import 'player_lyrics_motion.dart';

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
    this.onPinnedChanged,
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

  /// 固定控制区：不自动收起成底部迷你栏。
  final bool pinned;

  /// 卡片展开时长按钉住、钉住后点一下取消；为 null 时不支持手势钉住。
  final ValueChanged<bool>? onPinnedChanged;

  /// 横屏 + [controlsOnLeft] 时，一进来就是放大的控制卡片（大封面）。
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
  bool? _reportedVisible;
  Offset? _lastHover;
  final GlobalKey _miniKey = GlobalKey();
  late final AnimationController _expand;
  bool _expanded = false;
  bool _initialExpandDone = false;
  // 钉住 / 取消钉住：整张卡片的弹簧缩放、扫过玻璃的高光、常驻的亮边
  late final AnimationController _pinScale;
  late final AnimationController _pinShine;
  late final AnimationController _pinRim;
  bool _shineForward = true;
  Timer? _unpinTimer;
  bool get _cardMode => widget.lyricsMode || widget.queueMode;

  @override
  void initState() {
    super.initState();
    _motion = PlayerLyricsController(vsync: this);
    _expand = AnimationController(vsync: this);
    _expand.addListener(_publishExpand);
    _pinScale = AnimationController.unbounded(vsync: this, value: 1);
    _pinShine = AnimationController(vsync: this);
    _pinRim = AnimationController(vsync: this, value: widget.pinned ? 1 : 0);
    _queueMounted = widget.queueMode;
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

  bool get _canPin =>
      widget.onPinnedChanged != null &&
      _cardMode &&
      _motion.controlsVisible &&
      _unpinTimer == null;

  void _pin() {
    if (!_canPin || widget.pinned) return;
    HapticFeedback.mediumImpact();
    widget.onPinnedChanged!(true);
    _motion.setPinned(true);
    if (context.reduceMotion) {
      _pinRim.value = 1;
      return;
    }
    _shineForward = true;
    _pinShine.value = 0;
    _pinShine.animateTo(
      1,
      duration: PlayerPinMotion.shineDuration,
      curve: PlayerPinMotion.shineCurve,
    );
    _pinRim.animateTo(
      1,
      duration: PlayerPinMotion.rimDuration,
      curve: PlayerPinMotion.rimCurve,
    );
    // 先被按进玻璃里一点，再带一点回弹地落定
    _pinScale
        .animateTo(
          PlayerPinMotion.pressScale,
          duration: PlayerPinMotion.pressDuration,
          curve: PlayerPinMotion.pressCurve,
        )
        .then((_) {
          if (!mounted) return;
          _springScale(PlayerPinMotion.settle, PlayerPinMotion.settleVelocity);
        });
  }

  // A spring only settles within tolerance; land exactly on 1 so the card
  // drops its transform layer once at rest.
  void _springScale(SpringDescription spring, double velocity) {
    _pinScale
        .animateWith(SpringSimulation(spring, _pinScale.value, 1, velocity))
        .then((_) {
          if (mounted) _pinScale.value = 1;
        });
  }

  void _unpin() {
    if (!_canPin || !widget.pinned) return;
    HapticFeedback.selectionClick();
    final reduce = context.reduceMotion;
    if (!reduce) {
      // 高光反向扫回、亮边熄灭，卡片轻轻浮起后再收起
      _shineForward = false;
      _pinShine.value = 0;
      _pinShine.animateTo(
        1,
        duration: PlayerPinMotion.shineDuration,
        curve: PlayerPinMotion.shineCurve,
      );
      _pinRim.animateTo(
        0,
        duration: PlayerPinMotion.releaseDuration,
        curve: PlayerPinMotion.pressCurve,
      );
      _springScale(PlayerPinMotion.lift, PlayerPinMotion.liftVelocity);
    } else {
      _pinRim.value = 0;
    }
    _unpinTimer = Timer(
      reduce ? Duration.zero : PlayerPinMotion.releaseDuration,
      () {
        _unpinTimer = null;
        if (!mounted) return;
        widget.onPinnedChanged?.call(false);
        _motion.setPinned(false);
        _motion.fold();
      },
    );
  }

  void _cardTap() => widget.pinned && _canPin ? _unpin() : _motion.activity();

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
    _motion.setView(lyrics: widget.lyricsMode, queue: widget.queueMode);
    _motion.setInteractionSuspended(widget.interactionSuspended);
    _motion.setPinned(widget.pinned);
    if (oldWidget.pinned != widget.pinned && _unpinTimer == null) {
      // 外部开关（如沉浸式底栏）改了固定状态：亮边跟着亮起 / 熄灭
      _pinRim.animateTo(
        widget.pinned ? 1 : 0,
        duration: context.motion(PlayerPinMotion.rimDuration),
        curve: PlayerPinMotion.rimCurve,
      );
    }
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
    _unpinTimer?.cancel();
    _pinScale.dispose();
    _pinShine.dispose();
    _pinRim.dispose();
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

  Widget _cardHitRegion(Widget child) => GestureDetector(
    behavior: HitTestBehavior.opaque,
    excludeFromSemantics: true,
    onTap: _cardMode ? _cardTap : null,
    onLongPress: _cardMode && widget.onPinnedChanged != null ? _pin : null,
    onVerticalDragUpdate: _cardMode ? (_) {} : null,
    child: child,
  );

  /// Every card slot scales about the card's own centre, so the card moves as
  /// one piece while it is pinned or released.
  Widget _pinned(PlayerSceneSlot slot, Widget child) => _CardScale(
    scale: _pinScale.value,
    geometry: _geometry,
    slot: slot,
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
  Widget build(BuildContext context) => Listener(
    behavior: HitTestBehavior.translucent,
    onPointerDown: (event) => _motion.pointerDown(event.pointer),
    onPointerMove: (event) => _motion.pointerMove(event.pointer, event.delta),
    onPointerUp: (event) => _motion.pointerUp(event.pointer),
    onPointerCancel: (event) => _motion.pointerUp(event.pointer),
    onPointerSignal: (_) => _motion.passiveActivity(),
    child: MouseRegion(
      onHover: _hover,
      child: AnimatedBuilder(
        animation: Listenable.merge([
          _motion,
          _expand,
          _pinScale,
          _pinShine,
          _pinRim,
        ]),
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
                  // 与 PlayerLyricsLayout 的横屏判定一致：封顶后的宽度 >= 600 且大于高度，
                  // 否则按竖屏限宽（不再依赖整窗的 MediaQuery 方向，避免宽窗口走了竖屏布局却不限宽）
                  final capped = math.min(
                    box.maxWidth,
                    widget.maxLandscapeWidth,
                  );
                  final landscape = capped >= 600 && capped > box.maxHeight;
                  // 收起后的迷你栏只用于横屏；竖屏直接整体收起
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
                          ),
                          children: [
                            if (hasLyrics)
                              slot(
                                PlayerSceneSlot.lyrics,
                                ExcludeFocus(
                                  excluding: !lyricsInteractive,
                                  child: ExcludeSemantics(
                                    excluding: !lyricsInteractive,
                                    child: IgnorePointer(
                                      ignoring: !lyricsInteractive,
                                      child: Opacity(
                                        opacity: lyricsProgress,
                                        child: widget.lyrics,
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
                              _pinned(
                                PlayerSceneSlot.surface,
                                CustomPaint(
                                  foregroundPainter: _PinGlowPainter(
                                    shine: _pinShine.value,
                                    rim: _pinRim.value,
                                    forward: _shineForward,
                                    presence:
                                        _motion.frame.value *
                                        _motion.chrome.value,
                                    borderRadius: context.tokens.radius(28),
                                  ),
                                  child:
                                // 柔光玻璃：官方 HyperGlassScene 让卡片玻璃随 progress 渐显，保持原样。
                                // MD3E：用非线性 _FrameReveal 过渡，避免方框突然出现 / 消失。
                                context.tokens.hyperMaterial
                                    ? IgnorePointer(
                                        ignoring: progress == 0,
                                        child: Opacity(
                                          opacity: progress,
                                          child: _cardHitRegion(
                                            HyperBlendSurface(
                                              key: const ValueKey(
                                                'lyrics-control-card',
                                              ),
                                              material: HyperBlendSurface.bar(context),
                                              borderRadius: context.tokens.radius(28),
                                              bloom: HyperBlendSurface.barBloom(context),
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
                                        borderRadius: context.tokens.radius(28),
                                        child: _cardHitRegion(
                                          const ColoredBox(
                                            key: ValueKey('lyrics-control-card'),
                                            color: Color(0x59101216),
                                          ),
                                        ),
                                      ),
                                ),
                              ),
                            ),
                            slot(
                              PlayerSceneSlot.title,
                              _pinned(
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
                            ),
                            slot(
                              PlayerSceneSlot.controls,
                              _pinned(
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
                            ),
                            slot(
                              PlayerSceneSlot.footer,
                              _pinned(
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
                                        // 控制区完全显示时不挂载迷你栏，避免重复的歌名文字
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
                            ),
                            slot(
                              PlayerSceneSlot.artwork,
                              _pinned(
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
                                        ? (widget.pinned && _canPin
                                              ? _unpin
                                              : widget.expandControlsOnArtworkTap &&
                                                  landscape &&
                                                  widget.controlsOnLeft
                                              ? _toggleExpand
                                              : widget.onArtworkTap)
                                        : null,
                                    onLongPress:
                                        _cardMode &&
                                            widget.onPinnedChanged != null
                                        ? _pin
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
                            ),
                            slot(
                              PlayerSceneSlot.toolbar,
                              _pinned(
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

  /// 材质为「柔光玻璃」时把整个背景（封面流动背景 + 歌词背景）作为 [HyperGlassScene]
  /// 的采样源，其上的 LiquidGlass 控件就会画成真正的柔光玻璃；省电模式不建场景。
  Widget _withBackground(
    BuildContext context,
    Widget background,
    Widget foreground,
  ) {
    final tokens = context.tokens;
    if (tokens.hyperMaterial && !tokens.powerSaving) {
      // 背景是已做 σ70 大模糊的流动封面，没有细节：按 1/4 分辨率截取（像素量 1/16），
      // 玻璃折射看起来一样，每帧的截图与采样开销大幅下降
      return HyperGlassScene(
        background: background,
        captureScale: 0.25,
        child: foreground,
      );
    }
    return Stack(fit: StackFit.expand, children: [background, foreground]);
  }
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

/// Scales a card slot about the card's centre. The transform is resolved at
/// paint time from this frame's layout, so slots never lag the moving card.
class _CardScale extends SingleChildRenderObjectWidget {
  const _CardScale({
    required this.scale,
    required this.geometry,
    required this.slot,
    super.child,
  });

  final double scale;
  final PlayerLyricsGeometry geometry;
  final PlayerSceneSlot slot;

  @override
  RenderObject createRenderObject(BuildContext context) =>
      _RenderCardScale(scale, geometry, slot);

  @override
  void updateRenderObject(BuildContext context, _RenderCardScale renderObject) {
    renderObject
      ..scale = scale
      ..geometry = geometry
      ..slot = slot;
  }
}

class _RenderCardScale extends RenderProxyBox {
  _RenderCardScale(this._scale, this.geometry, this.slot);

  PlayerLyricsGeometry geometry;
  PlayerSceneSlot slot;

  double _scale;
  set scale(double value) {
    if (value == _scale) return;
    _scale = value;
    markNeedsPaint();
  }

  Matrix4? get _transform {
    if (_scale == 1) return null;
    final position = geometry.positionOf(slot);
    if (position == null) return null;
    final origin = geometry.surface.center - position;
    return Matrix4.translationValues(origin.dx, origin.dy, 0)
      ..multiply(Matrix4.diagonal3Values(_scale, _scale, 1))
      ..multiply(Matrix4.translationValues(-origin.dx, -origin.dy, 0));
  }

  @override
  void paint(PaintingContext context, Offset offset) {
    final transform = _transform;
    if (transform == null) {
      layer = null;
      super.paint(context, offset);
      return;
    }
    layer = context.pushTransform(
      needsCompositing,
      offset,
      transform,
      super.paint,
      oldLayer: layer is TransformLayer ? layer as TransformLayer : null,
    );
  }

  @override
  bool hitTest(BoxHitTestResult result, {required Offset position}) {
    final transform = _transform;
    if (transform == null) return super.hitTest(result, position: position);
    return result.addWithPaintTransform(
      transform: transform,
      position: position,
      hitTest: (result, position) => super.hitTest(result, position: position),
    );
  }

  @override
  void applyPaintTransform(RenderBox child, Matrix4 transform) {
    final own = _transform;
    if (own != null) transform.multiply(own);
  }
}

/// Light on the pinned card: a specular band that sweeps the glass when it is
/// pinned (and back when released), plus a lit rim that stays while pinned.
class _PinGlowPainter extends CustomPainter {
  const _PinGlowPainter({
    required this.shine,
    required this.rim,
    required this.forward,
    required this.presence,
    required this.borderRadius,
  });

  final double shine;
  final double rim;
  final bool forward;
  final double presence;
  final BorderRadius borderRadius;

  @override
  void paint(Canvas canvas, Size size) {
    if (size.isEmpty || presence <= 0) return;
    final sweeping = shine > 0 && shine < 1;
    if (rim <= 0 && !sweeping) return;
    final rect = Offset.zero & size;
    final rrect = borderRadius.toRRect(rect);
    // Peaks mid-sweep, then fades out with the band.
    final flash = sweeping ? math.sin(math.pi * shine) : 0.0;
    final presenceAlpha = presence.clamp(0.0, 1.0);

    if (sweeping) {
      canvas.save();
      canvas.clipRRect(rrect);
      // A soft diagonal band travels corner to corner across the card.
      final diagonal = Offset(size.width, size.height * 0.6);
      final from = forward ? rect.topLeft : rect.bottomRight;
      final direction = forward ? diagonal : -diagonal;
      final centre = from + direction * (-0.25 + 1.5 * shine);
      final band = direction / direction.distance * size.shortestSide * 0.9;
      final alpha = 0.26 * flash * presenceAlpha;
      canvas.drawRect(
        rect,
        Paint()
          ..blendMode = BlendMode.plus
          ..shader = ui.Gradient.linear(
            centre - band,
            centre + band,
            [
              Colors.white.withValues(alpha: 0),
              Colors.white.withValues(alpha: alpha * 0.35),
              Colors.white.withValues(alpha: alpha),
              Colors.white.withValues(alpha: alpha * 0.35),
              Colors.white.withValues(alpha: 0),
            ],
            const [0, 0.38, 0.5, 0.62, 1],
          ),
      );
      canvas.restore();
    }

    final glow = (rim * 0.5 + flash * 0.5) * presenceAlpha;
    if (glow <= 0) return;
    final edge = rrect.deflate(0.6);
    // Outer bloom, brightest while the band crosses.
    canvas.drawRRect(
      edge,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 2
        ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 6)
        ..color = Colors.white.withValues(alpha: 0.10 * rim + 0.22 * flash),
    );
    // Crisp rim lit from the top-left, like light catching a glass edge.
    canvas.drawRRect(
      edge,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.2
        ..shader = ui.Gradient.linear(rect.topLeft, rect.bottomRight, [
          Colors.white.withValues(alpha: 0.62 * glow),
          Colors.white.withValues(alpha: 0.10 * glow),
          Colors.white.withValues(alpha: 0.34 * glow),
        ], const [0, 0.55, 1]),
    );
  }

  @override
  bool shouldRepaint(_PinGlowPainter oldDelegate) =>
      shine != oldDelegate.shine ||
      rim != oldDelegate.rim ||
      forward != oldDelegate.forward ||
      presence != oldDelegate.presence ||
      borderRadius != oldDelegate.borderRadius;
}
