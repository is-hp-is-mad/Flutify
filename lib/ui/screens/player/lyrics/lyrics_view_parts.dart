import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';

import '../../../widgets/skeleton.dart';

/// An instrumental section: [entry] is the line that shows the breathing dots
/// (-1 for the intro before the first line).
///
/// When [beforeLine] is true, the gap was triggered by a real gap between
/// `endTimeMs` ranges, and the breathing dots are inserted before the next sung
/// line at index [entry] (not relying on blank placeholder lines in the lyrics
/// text).
@immutable
class LyricsGap {
  final int entry;
  final int startMs;
  final int endMs;
  final bool beforeLine;

  const LyricsGap(
    this.entry,
    this.startMs,
    this.endMs, {
    this.beforeLine = false,
  });

  /// Stable unique row ID that tells `beforeLine` dynamic gaps apart from blank
  /// placeholder lines.
  int get rowId => beforeLine ? -(entry + 2) : entry;
}

class LyricsReflowScrollController extends ScrollController {
  final double? Function() reflowTarget;

  LyricsReflowScrollController({required this.reflowTarget});

  @override
  ScrollPosition createScrollPosition(
    ScrollPhysics physics,
    ScrollContext context,
    ScrollPosition? oldPosition,
  ) => _LyricsReflowScrollPosition(
    physics: physics,
    context: context,
    oldPosition: oldPosition,
    initialPixels: initialScrollOffset,
    keepScrollOffset: keepScrollOffset,
    reflowTarget: reflowTarget,
  );
}

class _LyricsReflowScrollPosition extends ScrollPositionWithSingleContext {
  final double? Function() reflowTarget;

  _LyricsReflowScrollPosition({
    required super.physics,
    required super.context,
    super.oldPosition,
    super.initialPixels,
    super.keepScrollOffset,
    required this.reflowTarget,
  });

  @override
  bool applyContentDimensions(double minScrollExtent, double maxScrollExtent) {
    final target = reflowTarget();
    if (target != null && hasPixels) {
      final corrected = target.clamp(minScrollExtent, maxScrollExtent);
      if (corrected != pixels) correctBy(corrected - pixels);
    }
    return super.applyContentDimensions(minScrollExtent, maxScrollExtent);
  }
}

/// Skeleton shown while lyrics load (translucent white bars, suited to the dark
/// flowing background).
class LyricsLoadingLines extends StatelessWidget {
  final double topInset;

  const LyricsLoadingLines({super.key, required this.topInset});

  static const List<double> _widths = [0.82, 0.64, 0.9, 0.48, 0.74, 0.58];

  @override
  Widget build(BuildContext context) {
    return SingleChildScrollView(
      physics: const NeverScrollableScrollPhysics(),
      padding: EdgeInsets.fromLTRB(28, topInset + 24, 28, 0),
      child: SkeletonPulse(
        child: LayoutBuilder(
          builder: (context, constraints) => Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              for (final w in _widths)
                Container(
                  width: constraints.maxWidth * w,
                  height: 26,
                  margin: const EdgeInsets.symmetric(vertical: 14),
                  decoration: BoxDecoration(
                    color: Colors.white.withValues(alpha: 0.16),
                    borderRadius: BorderRadius.circular(8),
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }
}

/// Single-layer offscreen compositing mask for fading out the top and bottom
/// edges of the lyrics area; optionally enables [additive] (`BlendMode.plus`,
/// reproducing the `PorterDuff.Mode.ADD` brightening blend of Apple Music 7.0
/// `AlphaGradientFrameLayout`), sharing the same `saveLayer` with the `dstIn`
/// edge mask, with zero extra offscreen layers.
///
/// [topClip] sets the height of the excluded area for the top title / controls:
/// every paint path (including the `ShaderMaskLayer` fallback and the
/// battery-saver degraded path) is hard-clipped to `[topClip, height]`, so
/// scrolled lyrics never bleed through the top title block.
///
/// When [enabled] is false no edge fade is applied (only for diagnostics / the
/// battery-saver degraded path).
class LyricsEdgeMask extends SingleChildRenderObjectWidget {
  const LyricsEdgeMask({
    super.key,
    required this.enabled,
    required this.shaderCallback,
    this.additive = false,
    this.topClip = 0.0,
    required super.child,
  });

  final bool enabled;
  final ShaderCallback shaderCallback;
  final bool additive;
  final double topClip;

  @override
  RenderObject createRenderObject(BuildContext context) =>
      _RenderLyricsEdgeMask(
        enabled: enabled,
        shaderCallback: shaderCallback,
        additive: additive,
        topClip: topClip,
      );

  @override
  void updateRenderObject(
    BuildContext context,
    covariant RenderObject renderObject,
  ) {
    (renderObject as _RenderLyricsEdgeMask)
      ..enabled = enabled
      ..shaderCallback = shaderCallback
      ..additive = additive
      ..topClip = topClip;
  }
}

class _RenderLyricsEdgeMask extends RenderProxyBox {
  _RenderLyricsEdgeMask({
    required this._enabled,
    required this._shaderCallback,
    required this._additive,
    required this._topClip,
  });

  final LayerHandle<ShaderMaskLayer> _maskLayer =
      LayerHandle<ShaderMaskLayer>();

  bool _enabled;
  bool get enabled => _enabled;
  set enabled(bool value) {
    if (_enabled == value) return;
    _enabled = value;
    markNeedsCompositingBitsUpdate();
    markNeedsPaint();
  }

  ShaderCallback _shaderCallback;
  ShaderCallback get shaderCallback => _shaderCallback;
  set shaderCallback(ShaderCallback value) {
    _shaderCallback = value;
    markNeedsPaint();
  }

  bool _additive;
  bool get additive => _additive;
  set additive(bool value) {
    if (_additive == value) return;
    _additive = value;
    markNeedsCompositingBitsUpdate();
    markNeedsPaint();
  }

  double _topClip;
  double get topClip => _topClip;
  set topClip(double value) {
    if (_topClip == value) return;
    final hadClip = _topClip > 0.0;
    _topClip = value;
    if (hadClip != (_topClip > 0.0)) {
      markNeedsCompositingBitsUpdate();
    }
    markNeedsPaint();
  }

  @override
  bool get alwaysNeedsCompositing => _enabled && !_additive && child != null;

  @override
  void dispose() {
    _maskLayer.layer = null;
    super.dispose();
  }

  @override
  void paint(PaintingContext context, Offset offset) {
    if (child == null) return;
    if (size.isEmpty) {
      layer = null;
      _maskLayer.layer = null;
      return;
    }
    final clipTop = _topClip.clamp(0.0, size.height);
    final clipRect = Rect.fromLTRB(0.0, clipTop, size.width, size.height);
    if (clipRect.isEmpty) {
      layer = null;
      _maskLayer.layer = null;
      return;
    }
    if (!_enabled) {
      _maskLayer.layer = null;
      if (clipTop > 0.0) {
        layer = context.pushClipRect(
          needsCompositing,
          offset,
          clipRect,
          super.paint,
          oldLayer: layer is ClipRectLayer ? layer as ClipRectLayer : null,
        );
      } else {
        layer = null;
        context.paintChild(child!, offset);
      }
      return;
    }
    if (_additive && !child!.needsCompositing) {
      layer = null;
      _maskLayer.layer = null;
      final clipBounds = clipRect.shift(offset);
      final canvas = context.canvas;
      // Single offscreen layer combining Apple Music 7.0 PorterDuff.Mode.ADD
      // (BlendMode.plus) with vertical dstIn edge feathering strictly below
      // any top header exclusion zone.
      canvas.save();
      canvas.clipRect(clipBounds);
      canvas.saveLayer(clipBounds, Paint()..blendMode = BlendMode.plus);
      context.paintChild(child!, offset);
      final maskPaint = Paint()
        ..blendMode = BlendMode.dstIn
        ..shader = _shaderCallback(Offset.zero & size);
      canvas.save();
      canvas.translate(offset.dx, offset.dy);
      canvas.drawRect(clipRect, maskPaint);
      canvas.restore();
      canvas.restore();
      canvas.restore();
      return;
    }
    // Compositing-safe path: always clip strictly to [clipRect] around the
    // ShaderMaskLayer so scrolled-off lyrics never bleed above the viewport or
    // into [0, topClip] when SingleChildScrollView uses Clip.none.
    final maskLayer = (_maskLayer.layer ??= ShaderMaskLayer())
      ..shader = _shaderCallback(Offset.zero & size)
      ..maskRect = offset & size
      ..blendMode = BlendMode.dstIn;
    layer = context.pushClipRect(
      true,
      offset,
      clipRect,
      (innerContext, innerOffset) {
        innerContext.pushLayer(maskLayer, super.paint, innerOffset);
      },
      oldLayer: layer is ClipRectLayer ? layer as ClipRectLayer : null,
    );
  }
}
