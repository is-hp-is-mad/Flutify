import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';

import '../../../widgets/skeleton.dart';

/// 一段无人声片段：[entry] 为显示呼吸点的行（-1 为第一句之前的前奏）。
///
/// 当 [beforeLine] 为 true 时，表示该间隙由 `endTimeMs` 真实区间空隙触发，
/// 呼吸点插在索引为 [entry] 的下一句正文之前（不依赖歌词文本中的空行占位）。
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

  /// 稳定的行级唯一标识，区分 `beforeLine` 动态间隙与空行占位。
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

/// 歌词加载中的骨架（白色半透明横条，适配深色流动背景）。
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

/// 歌词区上下边缘渐隐用的单层离屏合成遮罩；可选启用 [additive]（`BlendMode.plus`，
/// 复刻 Apple Music 7.0 `AlphaGradientFrameLayout` 的 `PorterDuff.Mode.ADD` 提亮混合），
/// 与 `dstIn` 边缘遮罩共享同一块 `saveLayer`，零额外离屏层开销。
///
/// [topClip] 指定顶部标题/控件排除区高度：所有绘制路径（含 `ShaderMaskLayer` 回落
/// 与省电降级路径）均硬裁剪到 `[topClip, height]`，杜绝滚动后的歌词穿透顶部标题块。
///
/// [enabled] 为 false 时不套边缘渐隐（仅诊断 / 省电降级用）。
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
  RenderObject createRenderObject(BuildContext context) => _RenderLyricsEdgeMask(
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
