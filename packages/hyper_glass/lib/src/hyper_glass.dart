import 'dart:async';
import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/foundation.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/scheduler.dart';
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';

import 'blend_material.dart';
import 'glass_filter.dart';
import 'hyper_glass_renderer.dart';
import 'view_shadow.dart';

/// Caps Skia's GPU resource cache (Skia backend only, e.g. Windows / Linux today; a no-op on Impeller).
///
/// Every glass refresh allocates fresh offscreen textures; freed ones stay in Skia's cache for reuse,
/// which by default lets the process hold several hundred MB. 32 MB is enough for this pipeline.
Future<void> limitSkiaResourceCache({int megabytes = 32}) =>
    SystemChannels.skia.invokeMethod<void>('Skia.setResourceCacheMaxBytes', megabytes << 20);

/// A filter's textures and the part of the backdrop they cover, in backdrop pixels.
typedef _Refract = ({RefractTexture tex, Rect crop});

/// Hosts the backdrop and the glass cards above it.
///
/// [background] is drawn inside a RepaintBoundary that is snapshotted at physical resolution after
/// every frame; that snapshot plays the role of the engine's backdrop texture. [child] holds
/// [HyperGlass] widgets (anywhere in its subtree).
class HyperGlassScene extends StatefulWidget {
  const HyperGlassScene({
    super.key,
    required this.background,
    required this.child,
    this.animate = true,
    this.paused = false,
    this.captureScale = 1,
    this.minCaptureInterval = Duration.zero,
    this.smoothBackground = false,
  });

  final Widget background;
  final Widget child;

  /// Re-snapshot every frame (animated backgrounds). When false, only on rebuild/resize.
  final bool animate;

  /// Freeze the backdrop (Flutify): while true the scene captures the whole background once and then stops
  /// re-capturing, even on rebuild, so every glass surface keeps refracting that one capture.
  ///
  /// For short transitions that move or resize glass every frame (the player switching to lyrics, a popup
  /// over the scene): re-capturing and re-deriving every filter's textures each frame is what drops frames on
  /// Impeller, and the background barely changes in a few hundred milliseconds. The full-size capture covers
  /// wherever the surfaces move meanwhile. Capturing resumes as soon as it turns false.
  final bool paused;

  /// Backdrop capture resolution relative to physical pixels for glass surfaces (Flutify).
  ///
  /// For a background without fine detail (e.g. an already heavily blurred one) a fraction such as 0.25
  /// captures 1/16 of the pixels per frame for the same look. Refracting glass captures at no less than half
  /// resolution, on Skia and Impeller alike; a scene of frosted surfaces only may go lower.
  final double captureScale;

  /// Shortest time between two backdrop captures while [animate] (Flutify).
  ///
  /// Every capture throws away and re-derives each glass filter's textures; on Impeller that is a chain of
  /// full-resolution offscreen passes per filter, at the display's refresh rate (up to 120 Hz). A background
  /// that itself only changes at, say, 24 fps gains nothing from that. With a non-zero interval the scene
  /// captures at most that often and no longer drives a frame every vsync with its own ticker; a change to
  /// [paused] and the first capture still happen at once.
  final Duration minCaptureInterval;

  /// The background has no detail (a heavily blurred cover, say), so glass rendered a few frames ago looks the
  /// same drawn a little further along (Flutify).
  ///
  /// On Impeller every new position or size of a surface is one more offscreen pass; a page transition that moves
  /// or fades in the content above the scene re-rendered every surface every frame. With this set, a surface that
  /// only moved, or changed size by a few percent, keeps drawing its last pass for up to 50 ms, as when the scene
  /// is frozen; a new capture, or any other change to what it is drawn from, still renders it again at once.
  final bool smoothBackground;

  /// How long the next capture has to wait for [minCaptureInterval].
  @visibleForTesting
  static Duration captureDelay({
    required Duration interval,
    required Duration? sinceLastCapture,
    required bool paused,
  }) {
    if (paused || sinceLastCapture == null || sinceLastCapture >= interval) return Duration.zero;
    return interval - sinceLastCapture;
  }

  /// Whether [context] is inside a [HyperGlassScene] (where [HyperGlass] / [HyperBlendBlur] can be used).
  static bool isIn(BuildContext context) => context.getInheritedWidgetOfExactType<_SceneScope>() != null;

  @override
  State<HyperGlassScene> createState() => _HyperGlassSceneState();
}

class _HyperGlassSceneState extends State<HyperGlassScene> with SingleTickerProviderStateMixin {
  final _boundary = GlobalKey();
  HyperGlassRenderer? _renderer;
  ui.Image? _backdrop; // covers [_region] of the background at [_dpr]
  Rect _region = Rect.zero; // logical px, background coordinates
  double _scale = 1; // backdrop pixels per physical pixel
  static const _blendCaptureScale = 0.5;
  double _dpr = 1;
  final _surfaces = <_RenderGlass>{};
  final _refract = <GlassFilter, _Refract>{};
  final _blurred = <double, ui.Image>{};
  final _frame = ValueNotifier<int>(0);
  Ticker? _ticker;

  @override
  void initState() {
    super.initState();
    _holdFirstFrame();
    _renderer = HyperGlassRenderer.ready;
    if (_renderer == null) {
      HyperGlassRenderer.shared().then(
        (r) {
          if (!mounted) return;
          setState(() => _renderer = r);
          _scheduleSnapshot();
        },
        onError: (Object e) {
          debugPrint('[hyper_glass] shader 加载失败：$e');
          _releaseFirstFrame();
        },
      );
    } else {
      _scheduleSnapshot();
    }
    _ticker = createTicker((_) => _scheduleSnapshot());
    if (_ticking && _everyFrame) _ticker!.start();
  }

  bool get _ticking => widget.animate && !widget.paused;

  /// Whether a surface that only moved may keep drawing its last pass for a few frames (see [_RenderGlass.paint]).
  bool get _reusesMoved => _frozen || widget.smoothBackground;

  /// Whether captures follow every frame (the ticker) rather than [HyperGlassScene.minCaptureInterval].
  bool get _everyFrame => widget.minCaptureInterval <= Duration.zero;

  /// Time since the last capture started; null before the first.
  Stopwatch? _sinceCapture;
  Timer? _throttle;

  /// While [HyperGlassScene.paused]: whether the one full-size capture has landed.
  bool _frozen = false;

  bool _shown = true;
  double _viewDpr = 1;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _viewDpr = MediaQuery.devicePixelRatioOf(context);
    // A hidden page (IndexedStack turns its tickers off) keeps its capture but not the textures derived from it: each
    // glass filter holds screen-sized images. They are rebuilt from the capture on the next paint, so nothing flashes.
    final shown = TickerMode.valuesOf(context).enabled;
    if (shown == _shown) return;
    _shown = shown;
    if (shown) {
      _scheduleSnapshot();
    } else {
      // Hidden (Flutify): with [HyperGlassScene.minCaptureInterval] captures run off a timer, not the ticker, so
      // TickerMode would not stop them; a covered settings page kept capturing and asking for frames every 42 ms.
      // Nothing captures while hidden; whatever was asked for is taken once it is shown again.
      _throttle?.cancel();
      _throttle = null;
      _onScreenCheck?.cancel();
      _onScreenCheck = null;
      _clearRefract();
      _releaseFirstFrame();
    }
  }

  @override
  void didUpdateWidget(HyperGlassScene old) {
    super.didUpdateWidget(old);
    if (_ticking && _everyFrame && !_ticker!.isActive) _ticker!.start();
    if (!(_ticking && _everyFrame) && _ticker!.isActive) _ticker!.stop();
    if (!widget.paused) _frozen = false;
    // Turning [animate] off (Flutify) only stops capturing: the current capture still covers every surface
    // where it stands, so a popup opening over the scene costs no capture and no texture rebuild.
    if (old.animate && !widget.animate && old.paused == widget.paused) {
      _throttle?.cancel();
      _throttle = null;
      _stopGen++; // and a capture already on its way is not swapped in either
      return;
    }
    _scheduleSnapshot();
  }

  // The app's first frame waits for this scene's first backdrop, so the first thing on screen is the
  // finished glass: the window (and Android's launch screen) stays up until then, instead of showing
  // a frozen frame while the raster thread compiles shaders and the cards pop in afterwards.
  bool _holding = false;
  Timer? _holdLimit;

  void _holdFirstFrame() {
    if (WidgetsBinding.instance.firstFrameRasterized) return;
    _holding = true;
    RendererBinding.instance.deferFirstFrame();
    _holdLimit = Timer(const Duration(seconds: 3), _releaseFirstFrame); // never leave the app without a frame
  }

  void _releaseFirstFrame() {
    _holdLimit?.cancel();
    if (!_holding) return;
    _holding = false;
    RendererBinding.instance.allowFirstFrame();
  }

  /// Logical px around each surface that refraction (reflectOffsetPx 110 physical) and blur may sample.
  static const _margin = 80.0;

  bool _pending = false;
  bool _inFlight = false;
  int _stopGen = 0;
  bool _dirty = false;

  void _scheduleSnapshot() {
    if (widget.paused && _frozen) return;
    _dirty = true;
    if (!_shown) return; // taken when shown again, see [didChangeDependencies]
    if (_pending) return;
    if (_throttle != null) {
      if (!widget.paused) return;
      _throttle!.cancel(); // pausing captures the whole background at once
      _throttle = null;
    }
    final wait = HyperGlassScene.captureDelay(
      interval: widget.minCaptureInterval,
      sinceLastCapture: _backdrop == null ? null : _sinceCapture?.elapsed,
      paused: widget.paused,
    );
    if (wait > Duration.zero) {
      _throttle = Timer(wait, () {
        _throttle = null;
        if (mounted) _scheduleSnapshot();
      });
      return;
    }
    _pending = true;
    final gen = _stopGen;
    SchedulerBinding.instance.addPostFrameCallback((_) {
      _pending = false;
      if (gen != _stopGen) return;
      if (!_capturedInPaint || _dirty) _snapshot();
    });
    SchedulerBinding.instance.ensureVisualUpdate();
  }

  // A scene whose surfaces are all frosted (menus, dialogs) only needs a heavily blurred backdrop, so
  // it is captured at a lower resolution directly.
  bool get _frostedOnly => _surfaces.every((g) => g.material is BlendMaterial && !g.gradientBlur);

  double get _captureScale {
    if (_frostedOnly) return math.min(_blendCaptureScale, widget.captureScale);
    if (_renderer == null) return 1;
    // Impeller (Flutify): the refract chain runs at the capture's resolution (see [refractFor]), so a scene that asks
    // for a lower one gets it here too. At full resolution every capture was five or more screen-sized passes per
    // filter, 120 times a second, which no phone GPU keeps up with.
    // Refracting glass reads its capture nearly unblurred along the rim; below half resolution each texel covers
    // four or more screen pixels there and the rim of a small chip turns blocky and noisy (Flutify).
    // Skia reads the same scaled refract texture through the same shader (see [refractFor], [_glassShader]), so a
    // filter that cannot be fused no longer forces a full-resolution capture there either: on Windows the settings
    // preview's default filter captured at full size and rebuilt its refract chain at that size every frame.
    return math.max(widget.captureScale, _minGlassCaptureScale);
  }

  static const _minGlassCaptureScale = 0.5;

  /// Only the area under glass surfaces (plus room for refraction / reflection offsets) is captured and processed.
  Rect? _captureRegion(RenderRepaintBoundary ro) {
    if (widget.paused) {
      // frozen capture: the whole background, since surfaces may move anywhere before capturing resumes
      if (!_surfaces.any((g) => g.attached && g.hasSize)) return null;
      return Offset.zero & Size(ro.size.width.floorToDouble(), ro.size.height.floorToDouble());
    }
    Rect? region;
    for (final g in _surfaces) {
      if (!g.attached || !g.hasSize) continue;
      final r = MatrixUtils.transformRect(g.getTransformTo(ro), Offset.zero & g.size);
      region = region == null ? r : region.expandToInclude(r);
    }
    region = region?.inflate(_margin).intersect(Offset.zero & ro.size);
    if (region == null || region.isEmpty) return null;
    // Snap outwards to whole logical px, but never past the boundary: its size is usually fractional
    // (e.g. 1265.33), and rounding up would add a transparent last column / row that glass touching
    // the right or bottom edge then refracts as a thin line.
    return Rect.fromLTRB(
      region.left.floorToDouble(),
      region.top.floorToDouble(),
      math.min(region.right.ceilToDouble(), ro.size.width.floorToDouble()),
      math.min(region.bottom.ceilToDouble(), ro.size.height.floorToDouble()),
    );
  }

  bool _capturedInPaint = false;

  /// A surface's first paint with no capture yet, as on a page that was never shown. The background was painted just
  /// before it in this same frame, so it is captured here and the surface is finished in its first frame.
  void _captureInPaint() {
    final ro = _boundary.currentContext?.findRenderObject();
    if (_renderer == null || ro is! RenderRepaintBoundary || !ro.hasSize || ro.size.isEmpty) return;
    // ignore: invalid_use_of_protected_member
    final layer = ro.layer as OffsetLayer?;
    final region = _captureRegion(ro);
    final scale = _captureScale;
    // frosted surfaces (menus, dialogs) fade in, so a frame's wait goes unseen and costs no stall in this frame
    if (layer == null || region == null || _frostedOnly) {
      _scheduleSnapshot();
      return;
    }
    _backdrop = layer.toImageSync(region, pixelRatio: _viewDpr * scale);
    HyperGlassRenderer.debugCaptureCount++;
    HyperGlassRenderer.debugPassPixels += (region.width * _viewDpr * scale).round() * (region.height * _viewDpr * scale).round();
    _sinceCapture = Stopwatch()..start();
    _region = region;
    _dpr = _viewDpr;
    _scale = scale;
    _capturedInPaint = true;
    SchedulerBinding.instance.addPostFrameCallback((_) {
      _capturedInPaint = false;
      _releaseFirstFrame();
    });
  }

  void _snapshot() {
    // Back-pressure: the async capture completes only after the raster thread has finished the
    // frames queued before it (including the previous refresh's pass chain). toImageSync cannot reuse
    // render targets, so without this a GPU that falls behind queues new texture chains every frame
    // and memory grows by gigabytes. When the GPU is slow the glass simply refreshes less often.
    if (_inFlight || !mounted || _renderer == null) return;
    if (!_shown) {
      _dirty = true;
      _releaseFirstFrame();
      return;
    }
    final ro = _boundary.currentContext?.findRenderObject();
    if (ro is! RenderRepaintBoundary || !ro.hasSize || ro.size.isEmpty) return;
    final dpr = MediaQuery.devicePixelRatioOf(context);
    final scale = _captureScale;
    final snapped = _captureRegion(ro);
    if (snapped == null) {
      _backdrop?.dispose();
      _backdrop = null;
      _clearRefract();
      _releaseFirstFrame();
      return;
    }
    // ignore: invalid_use_of_protected_member
    final layer = ro.layer as OffsetLayer?;
    if (layer == null) {
      _releaseFirstFrame(); // an offstage page captures in its first paint
      return;
    }
    if (!layer.attached) {
      // Not on screen though its tickers run (Flutify): a page an IndexedStack hides, or one drawn from a snapshot
      // (a page frozen under a popup, a route transition). Capturing it would only re-read the last frame it showed.
      _dirty = true;
      _releaseFirstFrame();
      _waitOnScreen();
      return;
    }
    _dirty = false;
    _inFlight = true;
    _sinceCapture = Stopwatch()..start();
    HyperGlassRenderer.debugCaptureCount++;
    HyperGlassRenderer.debugPassPixels += (snapped.width * dpr * scale).round() * (snapped.height * dpr * scale).round();
    final full = widget.paused;
    final gen = _stopGen;
    layer
        .toImage(snapped, pixelRatio: dpr * scale)
        .then(
          (img) {
            _inFlight = false;
            if (!mounted || gen != _stopGen) {
              img.dispose();
              return;
            }
            if (full && widget.paused) _frozen = true;
            _backdrop?.dispose();
            _backdrop = img;
            _region = snapped;
            _dpr = dpr;
            _scale = scale;
            _clearRefract();
            _frame.value++; // surfaces repaint with the new backdrop
            _releaseFirstFrame();
            if (_ticking || _dirty) _scheduleSnapshot();
          },
          onError: (Object _) {
            _inFlight = false;
            _releaseFirstFrame();
          },
        );
  }

  /// Polls, without asking for frames, until the background is on screen again, then captures what was asked for
  /// meanwhile (Flutify). A page hidden by TickerMode instead resumes from [didChangeDependencies].
  Timer? _onScreenCheck;

  void _waitOnScreen() {
    if (_onScreenCheck != null) return;
    _onScreenCheck = Timer.periodic(_onScreenPoll, (t) {
      // ignore: invalid_use_of_protected_member
      final layer = (_boundary.currentContext?.findRenderObject() as RenderRepaintBoundary?)?.layer;
      if (mounted && _shown && !(layer?.attached ?? false)) return;
      t.cancel();
      _onScreenCheck = null;
      if (mounted && _shown) _scheduleSnapshot();
    });
  }

  static const _onScreenPoll = Duration(milliseconds: 100);

  void _clearRefract() {
    _refract.values.forEach(_dropRefract);
    _refract.clear();
    for (final i in _blurred.values) {
      i.dispose();
    }
    _blurred.clear();
  }

  /// The backdrop blurred with an LM [radius] in logical px, computed once per snapshot. libhwui's
  /// generateLMGaussianBlur and the engine share one formula, sigma = radius * 0.25 * 0.45 (see
  /// LMGaussianState), so what miuix calls a blur of 20dp is a sigma of 2.25dp.
  ui.Image? blurredFor(double radius) {
    final b = _backdrop, r = _renderer;
    if (b == null || r == null) return null;
    final sigma = radius * 0.25 * 0.45;
    return _blurred.putIfAbsent(radius, () => r.gaussianBlur(b, sigma * _dpr * _scale, downscale: _scale < 1 ? 1 : 2));
  }

  /// The pre-tinted refract texture for [g], computed once per snapshot and shared by all cards.
  ///
  /// Only the area of the surfaces using [g] is processed, plus the margin they may sample: a screen-sized texture
  /// per filter is what made a page of many materials hold half a gigabyte. [physical] is the caller's rect in
  /// physical pixels from the captured region's top-left; the texture and its crop are in backdrop pixels, which
  /// are [_scale] physical pixels each (Flutify), and its blurs are scaled to match.
  _Refract? refractFor(GlassFilter g, Rect physical) {
    final b = _backdrop, r = _renderer;
    final boundary = _boundary.currentContext?.findRenderObject();
    if (b == null || r == null || boundary is! RenderBox) return null;
    final s = _scale;
    final surface = Rect.fromLTRB(physical.left * s, physical.top * s, physical.right * s, physical.bottom * s);
    final known = _refract[g];
    if (known != null) {
      if (known.crop.expandToInclude(surface) == known.crop) return known;
      _dropRefract(known); // a surface moved out of it without a new capture
    }
    var area = surface;
    for (final o in _surfaces) {
      if (!identical(o.material, g) || !o.attached || !o.hasSize) continue;
      area = area.expandToInclude(((o.localToGlobal(Offset.zero, ancestor: boundary) - _region.topLeft) * _dpr * s) & (o.size * _dpr * s));
    }
    final image = Offset.zero & Size(b.width.toDouble(), b.height.toDouble());
    // Frozen (Flutify): surfaces move every frame of the transition, and a crop that only covers where they are
    // now is outgrown and rebuilt (the whole refract chain) frame after frame. One texture over the whole frozen
    // capture serves the transition; capturing again afterwards clears it.
    final near = _frozen ? image : area.inflate(_margin * _dpr * s).intersect(image);
    final crop = Rect.fromLTRB(
      near.left.floorToDouble(),
      near.top.floorToDouble(),
      near.right.ceilToDouble(),
      near.bottom.ceilToDouble(),
    ).intersect(image);
    final rec = ui.PictureRecorder();
    Canvas(rec).drawImageRect(b, crop, Offset.zero & crop.size, Paint()..blendMode = BlendMode.src);
    final pic = rec.endRecording();
    HyperGlassRenderer.debugPassCount++;
    HyperGlassRenderer.debugPassPixels += crop.width.toInt() * crop.height.toInt();
    final cut = pic.toImageSync(crop.width.toInt(), crop.height.toInt());
    pic.dispose();
    final k = g.blurScaled(_dpr / 3);
    final tex = r.refractTexture(cut, s == 1 ? k : k.copyWith(baseBlur: k.baseBlur * s, refractBlur: k.refractBlur * s));
    HyperGlassRenderer.deferDispose(image: cut); // still alive in the pictures that read it
    return _refract[g] = (tex: tex, crop: crop);
  }

  static void _dropRefract(_Refract r) {
    HyperGlassRenderer.deferDispose(image: r.tex.rgb);
    HyperGlassRenderer.deferDispose(image: r.tex.a);
  }

  @override
  void dispose() {
    _releaseFirstFrame();
    _throttle?.cancel();
    _onScreenCheck?.cancel();
    _ticker?.dispose();
    _clearRefract();
    _backdrop?.dispose();
    // the renderer is process-wide (HyperGlassRenderer.shared), not owned by this scene
    _frame.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return _SceneScope(
      state: this,
      child: Stack(
        fit: StackFit.expand,
        children: [
          RepaintBoundary(key: _boundary, child: widget.background),
          widget.child,
        ],
      ),
    );
  }
}

class _SceneScope extends InheritedWidget {
  const _SceneScope({required this.state, required super.child});
  final _HyperGlassSceneState state;

  static _HyperGlassSceneState of(BuildContext context) {
    final scope = context.dependOnInheritedWidgetOfExactType<_SceneScope>();
    if (scope != null) return scope.state;
    throw FlutterError(
      'HyperGlass and HyperBlendBlur need a HyperGlassScene above them, in its child.\n'
      'Glass samples the background of its scene, so it cannot be used outside one.',
    );
  }

  @override
  bool updateShouldNotify(_SceneScope old) => old.state != state;
}

/// A glass card (MIUIWeather's `ImageFilter.glass` surface) with [child] on top of it.
class HyperGlass extends StatelessWidget {
  const HyperGlass({
    super.key,
    this.filter = const GlassFilter(),
    this.borderRadius = 24,
    this.opacity = 1,
    this.fx = const GlassFx(),
    this.bloom,
    this.press,
    this.pressAt = Offset.zero,
    this.pressOpacity = 0,
    this.mask,
    this.child,
  });

  /// Call once before runApp: loads the shadow shader and bounds Skia's GPU cache.
  static Future<void> init({int skiaCacheMegabytes = 32}) async {
    await limitSkiaResourceCache(megabytes: skiaCacheMegabytes);
    await ViewShadow.load();
  }

  final GlassFilter filter;
  final GlassFx fx;

  /// Bloom stroke drawn over the glass.
  final BloomStroke? bloom;

  /// Press light at [pressAt] (logical px inside the surface), faded by [pressOpacity].
  final PressLight? press;
  final Offset pressAt;
  final double pressOpacity;

  /// uMaskTex for [GlassFx.iconRect]; its red channel shapes the icon light.
  final ui.Image? mask;

  /// Logical pixels; converted to the engine's physical-pixel shape radius.
  final double borderRadius;
  final double opacity;
  final Widget? child;

  @override
  Widget build(BuildContext context) {
    final scene = _SceneScope.of(context);
    // passthrough: the child gets this widget's own constraints (a fixed-size button stays centred,
    // a filling bar keeps filling, a shrink-wrapped menu stays shrink-wrapped).
    return Stack(
      fit: StackFit.passthrough,
      children: [
        Positioned.fill(
          child: _GlassSurface(
            scene: scene,
            material: filter,
            radius: borderRadius,
            opacity: opacity,
            fx: fx,
            bloom: bloom,
            press: press,
            pressAt: pressAt,
            pressOpacity: pressOpacity,
            mask: mask,
          ),
        ),
        if (child != null) child!,
      ],
    );
  }
}

/// A HyperOS blendBlur surface (popup menus, dialogs) with [child] on top of it.
///
/// Inside a [HyperGlassScene] it blurs that scene's background; [material] supplies the blur and
/// blend layers (see [BlendMaterial]).
class HyperBlendBlur extends StatelessWidget {
  const HyperBlendBlur({
    super.key,
    required this.material,
    this.borderRadius = 16,
    this.opacity = 1,
    this.bloom,
    this.gradientBlur = false,
    this.overlayMask,
    this.child,
  });

  final BlendMaterial material;
  final BloomStroke? bloom;
  final double borderRadius;
  final double opacity;

  /// When true, applies ActionBarContainer's vertical progressive blur (40dp at top -> 0dp sharp at bottom).
  final bool gradientBlur;

  /// Optional OverlayMaskConfig base colour composited with the ROM's 17-stop alpha curve.
  final Color? overlayMask;
  final Widget? child;

  @override
  Widget build(BuildContext context) {
    final scene = _SceneScope.of(context);
    return Stack(
      fit: StackFit.passthrough, // see HyperGlass.build
      children: [
        Positioned.fill(
          child: _GlassSurface(
            scene: scene,
            material: material,
            radius: borderRadius,
            opacity: opacity,
            bloom: bloom,
            gradientBlur: gradientBlur,
            overlayMask: overlayMask,
          ),
        ),
        if (child != null) child!,
      ],
    );
  }
}

class _GlassSurface extends LeafRenderObjectWidget {
  const _GlassSurface({
    required this.scene,
    required this.material,
    required this.radius,
    required this.opacity,
    this.fx = const GlassFx(),
    this.bloom,
    this.press,
    this.pressAt = Offset.zero,
    this.pressOpacity = 0,
    this.mask,
    this.gradientBlur = false,
    this.overlayMask,
  });
  final _HyperGlassSceneState scene;
  final Object material; // GlassFilter | BlendMaterial
  final double radius, opacity;
  final GlassFx fx;
  final BloomStroke? bloom;
  final PressLight? press;
  final Offset pressAt;
  final double pressOpacity;
  final ui.Image? mask;
  final bool gradientBlur;
  final Color? overlayMask;

  @override
  RenderObject createRenderObject(BuildContext context) => _RenderGlass(scene, material, radius, opacity)
    ..fx = fx
    ..bloom = bloom
    ..press = press
    ..pressAt = pressAt
    ..pressOpacity = pressOpacity
    ..mask = mask
    ..gradientBlur = gradientBlur
    ..overlayMask = overlayMask;

  @override
  void updateRenderObject(BuildContext context, _RenderGlass ro) {
    ro
      ..scene = scene
      ..material = material
      ..radius = radius
      ..opacity = opacity
      ..fx = fx
      ..bloom = bloom
      ..press = press
      ..pressAt = pressAt
      ..pressOpacity = pressOpacity
      ..mask = mask
      ..gradientBlur = gradientBlur
      ..overlayMask = overlayMask
      ..markNeedsPaint();
  }
}

class _RenderGlass extends RenderBox {
  _RenderGlass(this._scene, this.material, this.radius, this.opacity);

  _HyperGlassSceneState _scene;
  Object material;
  double radius, opacity;
  GlassFx fx = const GlassFx();
  BloomStroke? bloom;
  PressLight? press;
  Offset pressAt = Offset.zero;
  double pressOpacity = 0;
  ui.Image? mask;
  bool gradientBlur = false;
  Color? overlayMask;

  set scene(_HyperGlassSceneState s) {
    if (identical(s, _scene)) return;
    if (attached) {
      _scene._frame.removeListener(markNeedsPaint);
      _scene._surfaces.remove(this);
    }
    _scene = s;
    if (attached) {
      _scene._frame.addListener(markNeedsPaint);
      _scene._surfaces.add(this);
    }
  }

  @override
  bool get sizedByParent => true;
  @override
  Size computeDryLayout(BoxConstraints constraints) => constraints.biggest;

  @override
  void attach(PipelineOwner owner) {
    super.attach(owner);
    _scene._frame.addListener(markNeedsPaint);
    _scene._surfaces.add(this);
  }

  @override
  void detach() {
    HyperGlassRenderer.deferDispose(shader: _lastShader, image: _lastImage);
    _lastShader = null;
    _lastImage = null;
    _lastKey = null;
    _lastLook = null;
    _clearOverlays();
    _scene._frame.removeListener(markNeedsPaint);
    _scene._surfaces.remove(this);
    super.detach();
  }

  @override
  void paint(PaintingContext context, Offset offset) {
    if (_scene._backdrop == null) _scene._captureInPaint();
    final r = _scene._renderer, backdrop = _scene._backdrop;
    final boundary = _scene._boundary.currentContext?.findRenderObject();
    if (r == null || backdrop == null || boundary is! RenderBox || size.isEmpty) return;
    final dpr = _scene._dpr;
    // The surface as it actually lands on the backdrop, after any scale above it (Pressable, page transitions).
    // The glass is rendered at that size and drawn back into [size]; the transform above shrinks it again, so one
    // shader pixel stays one screen pixel and the backdrop under the card is the one it samples. Without a
    // transform this is localToGlobal & size, as before.
    final onBackdrop = MatrixUtils.transformRect(getTransformTo(boundary), Offset.zero & size);
    final k = onBackdrop.width / size.width;
    final origin = (onBackdrop.topLeft - _scene._region.topLeft) * dpr;
    final w = (onBackdrop.width * dpr).round(), h = (onBackdrop.height * dpr).round();
    if (w < 2 || h < 2 || !k.isFinite || k <= 0) return;
    final radius = this.radius * k;
    final surface = origin & Size(w.toDouble(), h.toDouble());
    final m = material;
    final canvas = context.canvas;
    r.warmOnscreen(canvas);
    // Skia (no Impeller): the glass / blend shader is drawn straight onto the canvas from the plain
    // backdrop. toImageSync intermediates are what made Skia + ANGLE hold gigabytes; Impeller frees them
    // promptly, so it keeps the engine's exact multi-pass chain.
    if (!ui.ImageFilter.isShaderFilterSupported) {
      final ui.FragmentShader shader;
      if (m is GlassFilter) {
        shader =
            r.fusedGlassShader(
              m,
              backdrop,
              origin,
              w,
              h,
              radius * dpr,
              opacity: opacity,
              fx: fx,
              lengthScale: dpr / 3,
              mask: mask,
              backdropScale: _scene._scale,
            ) ??
            () {
              final e = _scene.refractFor(m, surface)!;
              return r.glassShader(
                m,
                e.tex,
                origin - e.crop.topLeft / _scene._scale,
                w,
                h,
                radius * dpr,
                opacity: opacity,
                fx: fx,
                lengthScale: dpr / 3,
                mask: mask,
                backdropScale: _scene._scale,
              );
            }();
      } else {
        m as BlendMaterial;
        final extent = _scene._region.size * dpr;
        shader = r.blendShader(
          m,
          _scene.blurredFor(m.sigma)!,
          extent,
          origin,
          w,
          h,
          radius * dpr,
          opacity: opacity,
          gradientBlur: gradientBlur,
          overlayMask: overlayMask,
          midBlurred: gradientBlur ? _scene.blurredFor(m.sigma * 0.25) : null,
          sharpBackdrop: gradientBlur ? backdrop : null,
        );
      }
      // On the pixel grid like the bloom stroke and press light drawn over it (see [_pixelRect], Flutify): drawn at the
      // laid-out offset the glass sat up to half a physical pixel off its own stroke on Windows / Linux.
      final dest = _pixelRect(offset, dpr, w, h) ?? offset & size;
      canvas
        ..save()
        ..translate(dest.left, dest.top)
        ..scale(dest.width / w, dest.height / h); // local units = physical pixels, as the shader expects
      canvas.drawRect(Rect.fromLTWH(0, 0, w.toDouble(), h.toDouble()), Paint()..shader = shader);
      canvas.restore();
      HyperGlassRenderer.deferDispose(shader: _lastShader); // kept until the next paint so the recorded frame can still use it
      _lastShader = shader;
      _paintOverlays(canvas, r, offset, dpr, w, h, k, SchedulerBinding.instance.currentFrameTimeStamp);
      return;
    }
    // Impeller: every surface is an offscreen pass of its own. Anything else repainting in the same layer (an ink
    // splash, a button fading, lyrics scrolling, a popup's source button) repaints the surface too; when nothing it
    // is drawn from changed, the last pass is drawn again instead of queuing a new one (Flutify).
    final Object key, look;
    final ui.Image Function() render;
    if (m is GlassFilter && r.canFuse(m)) {
      // A filter whose blurs fit in the glass shader (the default one, on the player) reads the plain capture in
      // its own pass, as Skia does on the canvas: no refract chain per capture at all (Flutify).
      final scale = _scene._scale;
      look = (m, backdrop, scale, opacity, fx, dpr, mask);
      key = (look, origin, w, h, radius * dpr);
      render = () => r.drawFusedGlass(
        m,
        backdrop,
        origin,
        w,
        h,
        radius * dpr,
        opacity: opacity,
        fx: fx,
        lengthScale: dpr / 3,
        mask: mask,
        backdropScale: scale,
      )!;
    } else if (m is GlassFilter) {
      final e = _scene.refractFor(m, surface)!;
      final scale = _scene._scale;
      final at = origin - e.crop.topLeft / scale; // physical px, like origin
      look = (m, e.tex.rgb, e.tex.a, opacity, fx, dpr, mask);
      key = (look, at, w, h, radius * dpr);
      render = () => r.drawGlass(
        m,
        e.tex,
        at,
        w,
        h,
        radius * dpr,
        opacity: opacity,
        fx: fx,
        lengthScale: dpr / 3,
        mask: mask,
        backdropScale: scale,
      );
    } else {
      m as BlendMaterial;
      // backdrop extent in output (physical) pixels, whatever resolution it was captured at
      final extent = _scene._region.size * dpr;
      final blurred = _scene.blurredFor(m.sigma)!;
      final mid = gradientBlur ? _scene.blurredFor(m.sigma * 0.25) : null;
      final sharp = gradientBlur ? backdrop : null;
      look = (m, blurred, mid, sharp, extent, opacity, gradientBlur, overlayMask);
      key = (look, origin, w, h, radius * dpr);
      render = () => r.drawBlend(
        m,
        blurred,
        extent,
        origin,
        w,
        h,
        radius * dpr,
        opacity: opacity,
        gradientBlur: gradientBlur,
        overlayMask: overlayMask,
        midBlurred: mid,
        sharpBackdrop: sharp,
      );
    }
    var img = _lastImage;
    final now = SchedulerBinding.instance.currentFrameTimeStamp;
    if (img == null || _lastKey != key) {
      // Frozen (Flutify): during a transition every surface moves and scales frame after frame, and each new
      // position or size was one more full-resolution pass per surface per frame (7 to 9 a frame on the player).
      // The backdrop under a moving card is the blurred, frozen capture, so the glass rendered a few frames ago
      // looks the same when drawn where the card is now; it is refreshed every [_frozenRefresh], at once when
      // what it is drawn from changes, and exactly again as soon as the scene captures after the transition.
      final reuse =
          img != null &&
          _scene._reusesMoved &&
          _lastLook == look &&
          now - _lastRenderedAt < _frozenRefresh &&
          _near(w, _lastW) &&
          _near(h, _lastH);
      if (!reuse) {
        HyperGlassRenderer.deferDispose(image: _lastImage);
        img = _lastImage = render();
        _lastKey = key;
        _lastLook = look;
        _lastW = w;
        _lastH = h;
        _lastRenderedAt = now;
      }
    }
    // Pixel-snapped (Flutify): the surface rarely starts on a whole screen pixel (a 40 dp chip at x = 233.3 on a
    // 3x screen, or any position on a 2.75x one). Drawn into [size] as laid out, every texel of the glass straddles
    // two screen pixels, and where the rounded pixel size differs from size * dpr a column is dropped or doubled
    // every few pixels: the one-pixel bright rim of a small round chip breaks into dashes and grit (the lyrics
    // translate button). Shifting it by under half a pixel onto the pixel grid draws it one texel per pixel.
    final dest = _pixelRect(offset, dpr, _lastW, _lastH) ?? offset & size;
    canvas.drawImageRect(
      img,
      Rect.fromLTWH(0, 0, _lastW.toDouble(), _lastH.toDouble()),
      dest,
      Paint()..filterQuality = FilterQuality.medium,
    );
    _paintOverlays(canvas, r, offset, dpr, w, h, k, now);
  }

  /// Where an image of [w] x [h] physical pixels lands one texel per screen pixel, with its top left corner on the
  /// screen pixel nearest to where this surface starts; null under a rotation or skew, or when [w] x [h] is not the
  /// surface's current size on screen (a moved surface stretching what it rendered a few frames ago).
  Rect? _pixelRect(Offset offset, double dpr, int w, int h) {
    final m = getTransformTo(null).storage;
    if (m[1] != 0 || m[4] != 0 || m[3] != 0 || m[7] != 0 || m[15] != 1) return null;
    final sx = m[0] * dpr, sy = m[5] * dpr;
    if (sx <= 0 || sy <= 0 || !sx.isFinite || !sy.isFinite) return null;
    if ((size.width * sx).round() != w || (size.height * sy).round() != h) return null;
    final x = m[12] * dpr, y = m[13] * dpr;
    return Rect.fromLTWH(
      offset.dx + (x.roundToDouble() - x) / sx,
      offset.dy + (y.roundToDouble() - y) / sy,
      w / sx,
      h / sy,
    );
  }

  /// How long a frozen surface may keep drawing glass rendered for where it stood before (see [paint]).
  static const _frozenRefresh = Duration(milliseconds: 50);

  /// A rendered surface or overlay is stretched to the current size only while that is a few percent off.
  static bool _near(int now, int rendered) => rendered > 0 && (now / rendered - 1).abs() <= 0.06;

  /// Bloom stroke and press light, both drawn over the finished surface in physical-pixel local units.
  ///
  /// [k] is the scale above this surface (see [paint]): shader pixels are screen pixels, so local lengths are scaled by it.
  void _paintOverlays(
    Canvas canvas,
    HyperGlassRenderer r,
    Offset offset,
    double dpr,
    int w,
    int h,
    double k,
    Duration now,
  ) {
    final fw = w.toDouble(), fh = h.toDouble();
    final rad = math.min(radius * k * dpr, math.min(fw, fh) / 2);
    final pressing = press != null && pressOpacity > 0.001;
    // The overlays are drawn at the surface's origin and depend only on these, not on where it stands (Flutify).
    final look = (
      bloom,
      pressing ? press : null,
      pressing ? pressAt * k * dpr : null,
      pressing ? pressOpacity * opacity : null,
      dpr,
      opacity,
    );
    final key = (look, fw, fh, rad);
    // Frozen: a surface that only changes size in a transition keeps its overlays for a few frames, stretched.
    final reuse =
        _scene._reusesMoved &&
        _overlayLook == look &&
        _overlayImages.length == _overlayModes.length &&
        now - _overlayRenderedAt < _frozenRefresh &&
        _near(w, _overlayW) &&
        _near(h, _overlayH);
    if (!reuse && (_overlayKey != key || _overlayImages.length != _overlayModes.length)) {
      _clearOverlays();
      _overlayKey = key;
      _overlayLook = look;
      _overlayW = w;
      _overlayH = h;
      _overlayRenderedAt = now;
      final layers = [
        if (bloom != null) (r.bloomShader(bloom!, fw, fh, rad, dpr, opacity), BlendMode.plus),
        if (pressing)
          (r.pressShader(press!, pressAt * k * dpr, fw, fh, rad, dpr, pressOpacity * opacity), BlendMode.srcOver),
      ];
      for (final (shader, mode) in layers) {
        final rect = Rect.fromLTWH(0, 0, fw, fh);
        // FlutterFragCoord is in device space; render overlay at the origin first to keep coordinates aligned
        final rec = ui.PictureRecorder();
        Canvas(rec).drawRect(
          rect,
          Paint()
            ..shader = shader
            ..blendMode = BlendMode.src,
        );
        final pic = rec.endRecording();
        HyperGlassRenderer.debugPassCount++;
        HyperGlassRenderer.debugPassPixels += w * h;
        final img = pic.toImageSync(w, h);
        pic.dispose();
        _overlayImages.add(img);
        _overlayShaders.add(shader);
        _overlayModes.add(mode);
      }
    }
    if (_overlayImages.isEmpty) return;
    // On the pixel grid like the surface under it (see [paint]): the stroke is a one-pixel ring
    final dest = _pixelRect(offset, dpr, _overlayW, _overlayH) ?? offset & size;
    canvas
      ..save()
      ..translate(dest.left, dest.top)
      ..scale(dest.width / _overlayW, dest.height / _overlayH);
    for (var i = 0; i < _overlayImages.length; i++) {
      // Bilinear (Flutify): the stroke is rendered at the rounded pixel size and drawn back into [size] (and stretched
      // a few percent while a moved surface reuses it). Nearest sampling drops or doubles a pixel column there, which
      // shows on a thin ring as jagged edges on small round chips (the lyrics translate button).
      canvas.drawImage(
        _overlayImages[i],
        Offset.zero,
        Paint()
          ..blendMode = _overlayModes[i]
          ..filterQuality = FilterQuality.low,
      );
    }
    canvas.restore();
  }

  void _clearOverlays() {
    for (final s in _overlayShaders) {
      HyperGlassRenderer.deferDispose(shader: s);
    }
    _overlayShaders.clear();
    for (final img in _overlayImages) {
      HyperGlassRenderer.deferDispose(image: img);
    }
    _overlayImages.clear();
    _overlayModes.clear();
    _overlayKey = null;
    _overlayLook = null;
  }

  final _overlayModes = <BlendMode>[];
  Object? _overlayKey, _overlayLook;
  int _overlayW = 0, _overlayH = 0;
  Duration _overlayRenderedAt = Duration.zero;
  Object? _lastKey, _lastLook;
  int _lastW = 0, _lastH = 0;
  Duration _lastRenderedAt = Duration.zero;
  final _overlayShaders = <ui.FragmentShader>[];
  final _overlayImages = <ui.Image>[];
  ui.FragmentShader? _lastShader;
  ui.Image? _lastImage;
}
