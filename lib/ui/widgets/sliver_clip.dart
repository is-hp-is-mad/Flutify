import 'dart:math';
import 'package:flutter/rendering.dart';
import 'package:flutter/widgets.dart';

/// Clips the contained sliver vertically in the viewport so its painting does
/// not go above a given top position (e.g. below a pinned header).
class SliverTopClip extends SingleChildRenderObjectWidget {
  final double top;

  const SliverTopClip({super.key, required this.top, required Widget sliver})
    : super(child: sliver);

  @override
  RenderSliverTopClip createRenderObject(BuildContext context) {
    return RenderSliverTopClip(top: top);
  }

  @override
  void updateRenderObject(
    BuildContext context,
    RenderSliverTopClip renderObject,
  ) {
    renderObject.top = top;
  }
}

class RenderSliverTopClip extends RenderProxySliver {
  double _top;

  RenderSliverTopClip({required this._top});

  double get top => _top;
  set top(double value) {
    if (_top == value) return;
    _top = value;
    markNeedsPaint();
  }

  @override
  void paint(PaintingContext context, Offset offset) {
    if (child != null && child!.geometry!.visible) {
      // offset.dy is the starting Y offset of this sliver in the current
      // paint coordinate space.
      // We make sure the child sliver's painting does not cross the top pixel
      // line on screen.
      final double clipTopInSliver = max(0.0, top - offset.dy);
      final double width = constraints.crossAxisExtent;
      final double height = constraints.remainingPaintExtent;

      if (clipTopInSliver >= height) {
        // Entirely clipped out of the viewport; nothing to paint
        layer = null;
        return;
      }

      final Rect clipRect = Rect.fromLTRB(0.0, clipTopInSliver, width, height);

      layer = context.pushClipRect(
        needsCompositing,
        offset,
        clipRect,
        super.paint,
        oldLayer: layer as ClipRectLayer?,
      );
    }
  }
}
