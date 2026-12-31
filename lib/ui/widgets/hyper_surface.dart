import 'dart:async';
import 'dart:ui';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:hyper_glass/hyper_glass.dart';
import 'package:hyper_glass/hyper_ui.dart' show Hy;

import '../../core/debug_toggles.dart';
import '../../core/perf_flags.dart';
import '../../core/render/clip_safe_fill.dart';
import '../../theme/flutify_tokens.dart';
import '../../theme/hyper_back_chevron.dart';
import '../shell/desktop/desktop_window.dart';
import 'hyper_icons.dart';

bool _hyperWarm = false;

/// When soft glass is selected, caps Skia's GPU resource cache at 32 MB (every
/// glass refresh allocates offscreen textures; the default cache makes the
/// process hold several hundred MB more and stutters when it's reclaimed), and
/// loads the `ViewShadow` shader. Safe to call repeatedly. Compiling and
/// warming up the glass shaders is left to [HyperGlassWarmup] and not touched
/// here.
void warmUpHyperGlass() {
  if (_hyperWarm) return;
  _hyperWarm = true;
  WidgetsBinding.instance.addPostFrameCallback((_) {
    unawaited(HyperGlass.init().catchError((Object _) {}));
    unawaited(HyperIcons.ensure());
  });
}

/// HyperOS color-blended blur (blendBlur) surface, used for menus, dialogs and
/// overlays.
///
/// Uses the same material parameters as `HyperBlendBlur` ([BlendMaterial]: blur
/// radius + up to three blend colors) and the same Bloom stroke, but doesn't
/// need a `HyperGlassScene`: the blur is a single `BackdropFilter.grouped`
/// layer (plain blur only, like LiquidGlass, to avoid the Windows engine crash
/// with composed filters), and the blend layers are painted with their
/// [BlendMode] directly over the blurred image, so it can float anywhere in the
/// app.
///
/// In battery saver mode, with background blur off, or during a full-screen
/// switch transition, it falls back to the material's own solid
/// [BlendMaterial.fallback] color.
class HyperBlendSurface extends StatelessWidget {
  final BlendMaterial material;
  final BorderRadius borderRadius;
  final Widget child;

  /// Bloom stroke, painted above the blend layers and below [child].
  final BloomStroke? bloom;

  /// System shadow (`ShadowToken.Regular`), used for floating controls and
  /// menus but not dialogs.
  final bool shadow;

  const HyperBlendSurface({
    super.key,
    required this.material,
    required this.borderRadius,
    required this.child,
    this.bloom,
    this.shadow = false,
  });

  // Same unit as miuix's maskBlur: an LM radius (dp), not a Gaussian sigma; see
  // [blurSigma].
  static const double _menuBlur = 60; // popupview-glass
  static const double _dialogBlur = 100; // dialog-default
  static const double _barBlur = 20; // internal-pured-thin-glass

  /// Every blur radius the materials use (for warm-up at startup).
  static const List<double> blurRadii = [
    _barBlur,
    _menuBlur,
    _dialogBlur,
    ...HyperProgressiveBlur.radii,
  ];

  static bool _dark(BuildContext context) =>
      Theme.of(context).brightness == Brightness.dark;

  static BlendMaterial _popup(BuildContext context) => _dark(context)
      ? BlendMaterial.popupMenuDark
      : BlendMaterial.popupMenuLight;

  /// Converts an LM radius to a Gaussian sigma (libhwui generateLMGaussianBlur:
  /// radius x 0.25 x 0.45).
  static double blurSigma(double radius) => radius * 0.25 * 0.45;

  /// Popup menu material: `Pured_Thin_Glass` + maskBlur 60.
  static BlendMaterial menu(BuildContext context) {
    final base = _popup(context);
    return BlendMaterial(
      sigma: _menuBlur,
      layers: base.layers,
      fallback: base.fallback,
    );
  }

  static BloomStroke menuBloom(BuildContext context) => _dark(context)
      ? BloomTokens.strokeSmallDark
      : BloomTokens.strokeSmallLight;

  /// Dialog material: `Pured_Thin` / `Pured_Regular` + maskBlur 100.
  static BlendMaterial dialog(BuildContext context) => BlendMaterial(
    sigma: _dialogBlur,
    layers: _popup(context).layers,
    fallback: Hy.card(_dark(context)),
  );

  static BloomStroke dialogBloom(BuildContext context) => _dark(context)
      ? BloomTokens.strokeSmallLight
      : BloomTokens.strokeBigLight;

  /// Floating control material (thin glass: called glass but actually a
  /// color-blended blur), used for glass surfaces outside a scene.
  static BlendMaterial bar(BuildContext context) =>
      Hy.thinGlass(_dark(context));

  static BloomStroke barBloom(BuildContext context) => _dark(context)
      ? BloomTokens.strokeMiddleDark
      : BloomTokens.strokeMiddleLight;

  /// Whether to paint only the material's own solid fallback (battery saver,
  /// background blur off).
  static bool solidOnly(BuildContext context) =>
      context.tokens.powerSaving ||
      PerfFlags.noBackdrop ||
      DebugToggles.of(context).isOff(DebugToggle.glassBackdrop);

  /// Paints only the blend colors of [layers] (no background blur, no stroke),
  /// scaling each layer's alpha by [opacity].
  ///
  /// When the background is already heavily blurred this looks almost the same
  /// as the full surface but needs no offscreen layer: the Android player
  /// screen's control card uses it instead of the full surface while it moves,
  /// scales and fades.
  static void paintLayers(
    Canvas canvas,
    Rect rect,
    List<BlendLayer> layers, {
    double opacity = 1,
  }) {
    for (final l in layers) {
      canvas.drawRect(
        rect,
        Paint()
          ..color = l.color.withValues(alpha: l.color.a * opacity)
          ..blendMode = _BlendLayersPainter._mode(l.mode),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final solid = ClipRRect(
      borderRadius: borderRadius,
      child: ColoredBox(color: clipSafeFill(material.fallback), child: child),
    );
    if (solidOnly(context)) return solid;
    final radius = borderRadius.topLeft.x;
    final layered = CustomPaint(
      painter: _BlendLayersPainter(
        material.layers,
        bloom,
        radius,
        MediaQuery.devicePixelRatioOf(context),
      ),
      child: child,
    );
    final sigma = blurSigma(material.sigma);
    final surface = ValueListenableBuilder<bool>(
      valueListenable: DesktopWindow.fullscreenTransition,
      builder: (context, transitioning, _) {
        // The engine can't do background blur during a full-screen switch
        // (about 1 s): lay down a frosted surface color first and then the
        // blend layers, the same fallback as LiquidGlass (without the base the
        // content underneath would show through).
        if (transitioning) {
          return ClipRRect(
            borderRadius: borderRadius,
            child: ColoredBox(
              color: Theme.of(
                context,
              ).colorScheme.surfaceContainerHigh.withValues(alpha: 0.86),
              child: layered,
            ),
          );
        }
        return ClipRRect(
          borderRadius: borderRadius,
          child: BackdropFilter.grouped(
            filter: ImageFilter.blur(
              sigmaX: sigma,
              sigmaY: sigma,
              tileMode: TileMode.mirror,
            ),
            child: layered,
          ),
        );
      },
    );
    if (!shadow) return surface;
    return ViewShadow(radius: radius, hollow: true, child: surface);
  }
}

/// Progressive blur of the content behind it: strongest at the top, fading out
/// continuously to nothing at the bottom, tinted with [color] on the way.
///
/// Same math as HyperOS (libhwui 019_3917 and ActionBarContainer's
/// OverlayMaskConfig): every row interpolates between the sharp content, a
/// slightly blurred copy and a fully blurred copy, so neither the blur nor the
/// tint ever changes in steps.
///
/// A `ShaderMask` around a `BackdropFilter` can't do this (its offscreen layer
/// has no background to sample). Instead each blur level fades itself out from
/// the inside: its child is drawn into the filter's own layer with
/// [BlendMode.dstIn], which erases the blurred copy by the mask before it is
/// put over the content.
class HyperProgressiveBlur extends StatelessWidget {
  final Color color;

  /// Strength of the whole effect. Use this instead of an `Opacity` around it:
  /// inside an `Opacity` layer there is no background left to blur.
  final double opacity;

  const HyperProgressiveBlur({
    super.key,
    required this.color,
    this.opacity = 1,
  });

  // LM radii: 40dp at the top edge, about 10dp in between, 0 at the bottom.
  static const double _fullBlur = 40;
  static const double _midBlur = 10;

  /// Blur radius of each level, strongest first.
  static const List<double> radii = [_fullBlur, _midBlur];

  // OverlayMaskConfig's DEFAULT_POSITIONS and DEFAULT_ALPHA_FACTORS.
  static const List<double> tintStops = [
    0.0,
    0.5,
    0.555,
    0.605,
    0.65,
    0.69,
    0.725,
    0.76,
    0.785,
    0.815,
    0.84,
    0.865,
    0.89,
    0.915,
    0.94,
    0.97,
    1.0,
  ];
  static const List<double> tintAlphas = [
    0.98,
    0.98,
    0.97,
    0.94,
    0.91,
    0.86,
    0.80,
    0.74,
    0.67,
    0.59,
    0.51,
    0.42,
    0.34,
    0.25,
    0.16,
    0.08,
    0.0,
  ];

  /// Share of the blur at [y] (0 top, 1 bottom) where the middle level is all
  /// there is; above it the full level takes over.
  static const double _midShare = 0.45;

  /// The full level only shows above this height (where [_blurAt] drops to
  /// [_midShare]), so nothing below it has to be blurred twice.
  static const double _fullExtent = 0.54;

  static double _blurAt(double y) => 1 - y * y * (3 - 2 * y);

  static double _midAlpha(double y) => (_blurAt(y) / _midShare).clamp(0.0, 1.0);

  static double _fullAlpha(double y) =>
      ((_blurAt(y) - _midShare) / (1 - _midShare)).clamp(0.0, 1.0);

  Widget _level(double radius, double Function(double) mask, double extent) {
    final sigma = HyperBlendSurface.blurSigma(radius);
    return Align(
      alignment: Alignment.topCenter,
      child: FractionallySizedBox(
        widthFactor: 1,
        heightFactor: extent,
        child: ClipRect(
          child: BackdropFilter.grouped(
            filter: ImageFilter.blur(
              sigmaX: sigma,
              sigmaY: sigma,
              tileMode: TileMode.mirror,
            ),
            child: CustomPaint(
              painter: _FadeOutPainter(mask, extent, opacity),
              // Never raster-cached: a cached copy would lose the blend mode.
              willChange: true,
              child: const SizedBox.expand(),
            ),
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    if (opacity <= 0) return const SizedBox.shrink();
    final tint = DecoratedBox(
      decoration: BoxDecoration(
        gradient: LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [
            for (final a in tintAlphas) color.withValues(alpha: a * opacity),
          ],
          stops: tintStops,
        ),
      ),
      child: const SizedBox.expand(),
    );
    return ValueListenableBuilder<bool>(
      valueListenable: DesktopWindow.fullscreenTransition,
      builder: (context, transitioning, _) {
        // No background blur during a full-screen switch (see
        // [HyperBlendSurface]); the tint alone still hides the content.
        if (transitioning) return tint;
        // Both levels read the same background: on Impeller (Android) every
        // separate BackdropFilter interrupts rendering once to copy the whole
        // screen; grouped, it's copied only once.
        return BackdropGroup(
          child: Stack(
            fit: StackFit.expand,
            children: [
              _level(_midBlur, _midAlpha, 1),
              _level(_fullBlur, _fullAlpha, _fullExtent),
              tint,
            ],
          ),
        );
      },
    );
  }
}

/// Multiplies what is already in the layer by [mask] from top to bottom. The
/// painted area is the top [extent] of the height the mask is defined over.
class _FadeOutPainter extends CustomPainter {
  final double Function(double) mask;
  final double extent;
  final double opacity;

  const _FadeOutPainter(this.mask, this.extent, this.opacity);

  static const int _steps = 24;

  @override
  void paint(Canvas canvas, Size size) {
    final rect = Offset.zero & size;
    canvas.drawRect(
      // Slightly larger, so rounding can't leave an unmasked line at the edge.
      rect.inflate(2),
      Paint()
        ..blendMode = BlendMode.dstIn
        ..shader = ui.Gradient.linear(
          rect.topLeft,
          rect.bottomLeft,
          [
            for (var i = 0; i <= _steps; i++)
              Color.fromRGBO(0, 0, 0, mask(extent * i / _steps) * opacity),
          ],
          [for (var i = 0; i <= _steps; i++) i / _steps],
        ),
    );
  }

  @override
  bool shouldRepaint(_FadeOutPainter old) =>
      old.mask != mask || old.extent != extent || old.opacity != opacity;
}

/// Top bar background: a [HyperProgressiveBlur] that also reaches [extend]
/// below the bar, so the title keeps a calm background and the fade has room
/// to end. For an `AppBar` use [HyperAppBarBackground.appBar].
///
/// With battery saver on or background blur off it is the plain color, exactly
/// as tall as the bar.
class HyperAppBarBackground extends StatelessWidget {
  final Color? tintColor;

  /// Strength while the bar fades in; don't wrap this in an `Opacity` (see
  /// [HyperProgressiveBlur.opacity]).
  final double opacity;

  /// How far the fade reaches below the bar. Painted outside this widget's
  /// bounds; taps there still go to the content.
  final double extend;

  const HyperAppBarBackground({
    super.key,
    this.tintColor,
    this.opacity = 1,
    this.extend = overhang,
  });

  /// Where HyperOS ends the fade: 28dp below the bar.
  static const double overhang = 28;

  /// For an `AppBar`'s `flexibleSpace` (make the bar itself transparent): only
  /// appears once content has scrolled under the bar, so the first items below
  /// the bar aren't faded while the page is at the top.
  static Widget appBar() => const _HyperScrolledUnderBackground();

  @override
  Widget build(BuildContext context) {
    final color = tintColor ?? Theme.of(context).colorScheme.surface;
    if (HyperBlendSurface.solidOnly(context)) {
      return ColoredBox(
        color: color.withValues(alpha: color.a * opacity),
        child: const SizedBox.expand(),
      );
    }
    return Stack(
      clipBehavior: Clip.none,
      children: [
        Positioned(
          left: 0,
          right: 0,
          top: 0,
          bottom: -extend,
          child: HyperProgressiveBlur(color: color, opacity: opacity),
        ),
      ],
    );
  }
}

/// Clips a pinned header's content to its own height, plus [below] for the part
/// of [HyperAppBarBackground] that reaches past it.
class HyperHeaderClipper extends CustomClipper<Rect> {
  final double below;

  const HyperHeaderClipper(this.below);

  @override
  Rect getClip(Size size) =>
      Rect.fromLTRB(0, 0, size.width, size.height + below);

  @override
  bool shouldReclip(HyperHeaderClipper old) => old.below != below;
}

class _HyperScrolledUnderBackground extends StatefulWidget {
  const _HyperScrolledUnderBackground();

  @override
  State<_HyperScrolledUnderBackground> createState() =>
      _HyperScrolledUnderBackgroundState();
}

class _HyperScrolledUnderBackgroundState
    extends State<_HyperScrolledUnderBackground> {
  ScrollNotificationObserverState? _observer;
  bool _scrolled = false;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _observer?.removeListener(_onScroll);
    _observer = ScrollNotificationObserver.maybeOf(context);
    _observer?.addListener(_onScroll);
  }

  @override
  void dispose() {
    _observer?.removeListener(_onScroll);
    super.dispose();
  }

  // The page's own vertical list only, not shelves scrolling sideways in it.
  void _onScroll(ScrollNotification n) {
    if (n is! ScrollUpdateNotification ||
        n.depth != 0 ||
        n.metrics.axis != Axis.vertical) {
      return;
    }
    final scrolled = n.metrics.extentBefore > 0.5;
    if (scrolled != _scrolled) setState(() => _scrolled = scrolled);
  }

  @override
  Widget build(BuildContext context) {
    if (HyperBlendSurface.solidOnly(context)) {
      return const HyperAppBarBackground();
    }
    return TweenAnimationBuilder<double>(
      tween: Tween(end: _scrolled ? 1 : 0),
      duration: const Duration(milliseconds: 220),
      builder: (_, v, _) => HyperAppBarBackground(opacity: v),
    );
  }
}

/// Round glass button at the top left of a page (miuix FloatingBar back button:
/// 40dp, floating control material).
class HyperCircleIcon extends StatelessWidget {
  final IconData? icon;

  const HyperCircleIcon(IconData this.icon, {super.key});

  /// A thin-line back "<" on a round glass base (as at the top left of HyperOS
  /// settings pages).
  const HyperCircleIcon.back({super.key}) : icon = null;

  static const double size = 40;

  /// AppBar icon slot: no solid base before any scrolling, using HyperOS's
  /// native thin icons so the body isn't obscured.
  static Widget inIconSlot(IconData icon) =>
      Center(child: Icon(icon, size: 19));

  @override
  Widget build(BuildContext context) {
    return SizedBox.square(
      dimension: size,
      child: HyperBlendSurface(
        material: HyperBlendSurface.bar(context),
        borderRadius: BorderRadius.circular(size / 2),
        bloom: HyperBlendSurface.barBloom(context),
        shadow: true,
        child: Center(
          child: icon == null
              ? HyperBackChevron(
                  size: 22,
                  color: Theme.of(context).colorScheme.onSurface,
                )
              : Icon(
                  icon,
                  size: 22,
                  color: Theme.of(context).colorScheme.onSurface,
                ),
        ),
      ),
    );
  }
}

/// HyperOS-style back button: before scrolling it is just a thin "<"; once the
/// list scrolls down and triggers the top bar blur, a detailed soft-glass round
/// base (HyperBlendSurface) fades in smoothly behind it with a springy scale.
class HyperBackButton extends StatelessWidget {
  final VoidCallback? onPressed;
  final bool floating;
  final Color? color;

  const HyperBackButton({
    super.key,
    this.onPressed,
    this.floating = false,
    this.color,
  });

  @override
  Widget build(BuildContext context) {
    final fg = color ?? Theme.of(context).colorScheme.onSurface;
    return Center(
      child: SizedBox.square(
        dimension: 40,
        child: GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTap: onPressed ?? () => Navigator.maybePop(context),
          child: TweenAnimationBuilder<double>(
            tween: Tween(end: floating ? 1 : 0),
            duration: const Duration(milliseconds: 220),
            curve: Curves.easeOut,
            builder: (context, v, child) => Stack(
              fit: StackFit.expand,
              children: [
                if (v > 0.001)
                  Transform.scale(
                    scale: 0.8 + 0.2 * v,
                    child: Opacity(
                      opacity: v,
                      child: HyperBlendSurface(
                        material: HyperBlendSurface.bar(context),
                        borderRadius: BorderRadius.circular(20),
                        bloom: HyperBlendSurface.barBloom(context),
                        shadow: true,
                        child: const SizedBox.expand(),
                      ),
                    ),
                  ),
                child!,
              ],
            ),
            child: Center(child: HyperBackChevron(color: fg, size: 22)),
          ),
        ),
      ),
    );
  }
}

/// Stacks the material's blend layers one by one over the blurred image (in the
/// same compositing order as mi_blend_blur.frag), then adds the Bloom stroke.
class _BlendLayersPainter extends CustomPainter {
  final List<BlendLayer> layers;
  final BloomStroke? bloom;
  final double radius;
  final double dpr;

  const _BlendLayersPainter(this.layers, this.bloom, this.radius, this.dpr);

  static BlendMode _mode(BlendLayerMode m) => switch (m) {
    BlendLayerMode.srcOver => BlendMode.srcOver,
    BlendLayerMode.overlay => BlendMode.overlay,
    BlendLayerMode.hardLight => BlendMode.hardLight,
    BlendLayerMode.softLight => BlendMode.softLight,
    BlendLayerMode.colorBurn => BlendMode.colorBurn,
    BlendLayerMode.colorDodge => BlendMode.colorDodge,
    BlendLayerMode.luminosity => BlendMode.luminosity,
    // Flutter has no plusDarker; these layers are all low-alpha black, where
    // multiply looks identical.
    BlendLayerMode.plusDarker => BlendMode.multiply,
    BlendLayerMode.plusLighter => BlendMode.plus,
    BlendLayerMode.darken => BlendMode.darken,
    BlendLayerMode.color => BlendMode.color,
  };

  @override
  void paint(Canvas canvas, Size size) {
    HyperBlendSurface.paintLayers(canvas, Offset.zero & size, layers);
    final b = bloom;
    if (b != null) {
      HyperGlassRenderer.ready?.paintBloom(canvas, size, b, radius, dpr);
    }
  }

  @override
  bool shouldRepaint(_BlendLayersPainter old) =>
      old.layers != layers ||
      old.bloom != bloom ||
      old.radius != radius ||
      old.dpr != dpr;
}

/// Soft-glass first-frame warm-up: once soft glass is selected, actually paints
/// soft glass and the various color-blended blur surfaces once at the very
/// bottom of the UI (a small patch at the top left covered by all content),
/// then removes them. It all happens in the background while the UI shows as
/// usual.
///
/// [warmUpHyperGlass] only runs once on an offscreen texture; on-screen drawing
/// uses a different target format and blend state, so Skia recompiles these
/// large shaders the first time they reach the screen, freezing the whole
/// window for seconds when the lyrics page / settings preview first appears.
/// This moves that compilation to just after the first frame and logs how long
/// it takes, for checking in the logs.
class HyperGlassWarmup extends StatefulWidget {
  final Widget child;

  const HyperGlassWarmup({super.key, required this.child});

  @override
  State<HyperGlassWarmup> createState() => _HyperGlassWarmupState();
}

class _HyperGlassWarmupState extends State<HyperGlassWarmup> {
  static bool _done = false;

  bool _started = false;

  /// Shaders are loaded and the bottom-layer warm-up scene has started actually
  /// drawing.
  bool _ready = false;
  int _frames = 0;
  final Stopwatch _clock = Stopwatch();

  static bool _logging = false;

  @override
  void initState() {
    super.initState();
    // Log for both materials, to compare whether the same action (e.g. opening
    // full-screen lyrics) also drops frames with the fake liquid glass.
    if (_logging) return;
    _logging = true;
    _since.start();
    WidgetsBinding.instance.addTimingsCallback(_onTimings);
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_done || _started || !context.tokens.hyperMaterial) return;
    _started = true;
    _clock.start();
    // Let the UI reach the screen first, then start compiling: the window
    // doesn't wait for shaders.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      HyperGlassRenderer.shared().then(
        (_) async {
          if (!mounted) return;
          debugPrint(
            '[hyper_glass] shader 加载完成：${_clock.elapsedMilliseconds} ms',
          );
          await ViewShadow.load();
          await _warmBlurs();
          if (!mounted) return;
          setState(() => _ready = true);
          _countFrames();
        },
        onError: (Object e) {
          debugPrint('[hyper_glass] 预热失败：$e');
          if (mounted) setState(() => _done = true);
        },
      );
    });
  }

  /// Skia's Gaussian blur generates a different GPU program per blur kernel
  /// width, and each strength has to be compiled the first time it appears
  /// (about 200 ms each in the logs). The levels the soft material uses
  /// ([HyperBlendSurface.blurRadii]) are each run once at startup at the
  /// current pixel density, so opening menus, dialogs and the player screen
  /// afterwards no longer stutters.
  Future<void> _warmBlurs() async {
    final dpr = MediaQuery.devicePixelRatioOf(context);
    final rec = ui.PictureRecorder();
    ui.Canvas(rec).drawCircle(
      const Offset(128, 128),
      90,
      Paint()..color = const Color(0xff3070c0),
    );
    final src = rec.endRecording().toImageSync(256, 256);
    for (final radius in HyperBlendSurface.blurRadii.toSet()) {
      final sigma = HyperBlendSurface.blurSigma(radius);
      final clock = Stopwatch()..start();
      final r = ui.PictureRecorder();
      final c = ui.Canvas(r);
      c.saveLayer(
        null,
        Paint()
          ..imageFilter = ui.ImageFilter.blur(
            sigmaX: sigma * dpr,
            sigmaY: sigma * dpr,
            tileMode: TileMode.mirror,
          ),
      );
      c.drawImage(src, Offset.zero, Paint());
      c.restore();
      final img = r.endRecording().toImageSync(256, 256);
      await img.toByteData();
      img.dispose();
      debugPrint('[hyper_glass] 预热模糊 σ$sigma：${clock.elapsedMilliseconds} ms');
    }
    src.dispose();
  }

  /// Raster time of each frame during the on-screen warm-up: beyond the
  /// offscreen warm-up, any compilation triggered by on-screen drawing shows up
  /// here. Frames whose raster or build time exceeds 34 ms within 2 minutes of
  /// startup are logged (for both materials), to locate where the remaining
  /// stutters come from when first opening the lyrics page, menus and dialogs.
  static final Stopwatch _since = Stopwatch();

  static void _onTimings(List<FrameTiming> timings) {
    // No timer (a test would end with a pending timer); the callback
    // unregisters itself once 2 minutes have passed.
    if (_since.elapsed > const Duration(minutes: 2)) {
      WidgetsBinding.instance.removeTimingsCallback(_onTimings);
      return;
    }
    for (final t in timings) {
      final raster = t.rasterDuration.inMilliseconds;
      final build = t.buildDuration.inMilliseconds;
      if (raster < 34 && build < 34) continue;
      debugPrint('[hyper_glass] 慢帧：光栅 $raster ms，构建 $build ms');
    }
  }

  // The scene has to capture the background once before the surfaces really
  // draw; leave a few extra frames to make sure both materials reached the
  // screen.
  void _countFrames() {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      if (++_frames < 6) {
        WidgetsBinding.instance.ensureVisualUpdate();
        _countFrames();
        return;
      }
      debugPrint('[hyper_glass] 上屏预热完成：${_clock.elapsedMilliseconds} ms');
      setState(() => _done = true);
    });
  }

  @override
  Widget build(BuildContext context) {
    final hyper = context.tokens.hyperMaterial;
    final warming = !_done && _ready && hyper;
    // The structure is always the same Stack (warm-up layer / UI), so the UI
    // isn't remounted when the warm-up layer appears or disappears.
    return Stack(
      textDirection: TextDirection.ltr,
      fit: StackFit.expand,
      children: [
        if (!warming)
          const SizedBox.shrink()
        else
          Positioned(
            left: 0,
            top: 0,
            width: 24,
            height: 24,
            child: IgnorePointer(
              child: HyperGlassScene(
                animate: false,
                background: const ColoredBox(color: Color(0xff3070c0)),
                child: Row(
                  children: [
                    Expanded(
                      child: HyperGlass(
                        borderRadius: 1,
                        bloom: HyperBlendSurface.barBloom(context),
                      ),
                    ),
                    Expanded(
                      child: HyperBlendBlur(
                        material: HyperBlendSurface.menu(context),
                        borderRadius: 1,
                      ),
                    ),
                    // Surfaces outside a scene: blend layers and Bloom are
                    // drawn inside the BackdropFilter, which is another batch
                    // of GPU programs.
                    Expanded(
                      child: HyperBlendSurface(
                        material: HyperBlendSurface.menu(context),
                        borderRadius: BorderRadius.circular(1),
                        bloom: HyperBlendSurface.menuBloom(context),
                        shadow: true,
                        child: const SizedBox.expand(),
                      ),
                    ),
                    Expanded(
                      child: HyperBlendSurface(
                        material: HyperBlendSurface.dialog(context),
                        borderRadius: BorderRadius.circular(1),
                        bloom: HyperBlendSurface.dialogBloom(context),
                        child: const SizedBox.expand(),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        Positioned.fill(child: widget.child),
      ],
    );
  }
}
