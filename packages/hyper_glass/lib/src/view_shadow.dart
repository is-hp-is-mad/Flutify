import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/rendering.dart';
import 'package:flutter/widgets.dart';

import 'hyper_glass_renderer.dart' show HyperGlassRenderer, shaderRoot;

/// `miuix.theme.token.ShadowToken`. The values reach `View.setMiShadow` unscaled, so they are physical pixels
/// of a 3x screen.
class ShadowToken {
  const ShadowToken(this.offsetY, this.radius);
  final double offsetY, radius;

  static const color = Color(0x59000000), dispersion = 0.5;
  static const low = ShadowToken(0, 44);
  static const regular = ShadowToken(2, 64);
}

/// libhwui's view shadow around a rounded [child]. Its `smoothstep(0.1, 1, alpha)` is why the system's shadow is so
/// much lighter than its #59000000 suggests: the darkest point is about 12%, which a BoxShadow cannot express.
class ViewShadow extends SingleChildRenderObjectWidget {
  const ViewShadow({
    super.key,
    this.token = ShadowToken.regular,
    required this.radius,
    this.opacity = 1,
    this.hollow = false,
    this.resizing = false,
    super.child,
  });
  final ShadowToken token;
  final double radius, opacity;

  /// The child is changing size or corner radius every frame (a morph). On Impeller the shadow is rendered into an
  /// image, and a new size would render it again on every frame; while this is true the last image is stretched
  /// nine-slice instead, until the size or radius has drifted too far from it. Set it back to false once the child
  /// settles: the next paint renders the exact shadow once (Flutify).
  final bool resizing;

  /// Leaves the area under [child] out of the shadow: a BackdropFilter child would otherwise blur it into itself.
  final bool hollow;

  static ui.FragmentProgram? _program;

  /// Called by `HyperGlass.init`.
  static Future<void> load() async {
    _program = await ui.FragmentProgram.fromAsset('${shaderRoot}shaders/mi_view_shadow.frag');
  }

  @override
  RenderObject createRenderObject(BuildContext context) => _RenderViewShadow()
    ..token = token
    ..radius = radius
    ..opacity = opacity
    ..hollow = hollow
    ..resizing = resizing;

  @override
  void updateRenderObject(BuildContext context, _RenderViewShadow ro) => ro
    ..token = token
    ..radius = radius
    ..opacity = opacity
    ..hollow = hollow
    ..resizing = resizing
    ..markNeedsPaint();
}

class _RenderViewShadow extends RenderProxyBox {
  ShadowToken token = ShadowToken.regular;
  double radius = 0, opacity = 1;
  bool hollow = false, resizing = false;
  ui.FragmentShader? _shader;
  ui.Image? _image;

  @override
  void paint(PaintingContext context, Offset offset) {
    final program = ViewShadow._program;
    if (program != null && opacity > 0.001 && !size.isEmpty) {
      final blur = token.radius / 3;
      // past this the gaussian is under the smoothstep's 0.1 edge
      final reach = blur * 3;
      final area = (Offset.zero & size).inflate(reach);
      final canvas = context.canvas;
      if (hollow) {
        canvas
          ..save()
          ..clipPath(
            Path()
              ..fillType = PathFillType.evenOdd
              ..addRect(area.shift(offset))
              ..addRRect(RRect.fromRectAndRadius(offset & size, Radius.circular(radius))),
          );
      }
      if (ui.ImageFilter.isShaderFilterSupported) {
        // Impeller's FlutterFragCoord is in device space, so it is rendered at the origin first. The shadow only
        // depends on these, so it is rendered again only when one changes, not each time the surface repaints
        // (a floating bar repaints with whatever is inside it). It is rendered opaque and faded when drawn, so a
        // fade-in does not render it again either (Flutify).
        final key = (token.offsetY, token.radius, radius, size);
        var img = _image;
        final paint = Paint()..color = Color.fromRGBO(0, 0, 0, opacity.clamp(0.0, 1.0));
        final center = img == null || _key == key || !resizing ? null : _stretchable(reach);
        if (img == null || (_key != key && center == null)) {
          final rec = ui.PictureRecorder();
          Canvas(rec).drawRect(Offset.zero & area.size, Paint()..shader = _shaderFor(program, reach, blur, 1));
          final pic = rec.endRecording();
          HyperGlassRenderer.debugPassCount++;
          HyperGlassRenderer.debugPassPixels += area.width.ceil() * area.height.ceil();
          img = pic.toImageSync(area.width.ceil(), area.height.ceil());
          pic.dispose();
          HyperGlassRenderer.deferDispose(image: _image);
          _image = img;
          _key = key;
          _keySize = size;
          _keyRadius = radius;
          _keyToken = token;
        }
        if (center == null) {
          canvas.drawImage(img, offset + area.topLeft, paint);
        } else {
          canvas.drawImageNine(img, center, area.shift(offset), paint);
        }
      } else {
        canvas
          ..save()
          ..translate(offset.dx + area.left, offset.dy + area.top)
          ..drawRect(Offset.zero & area.size, Paint()..shader = _shaderFor(program, reach, blur))
          ..restore();
      }
      if (hollow) canvas.restore();
    }
    super.paint(context, offset);
  }

  Object? _key;
  Size _keySize = Size.zero;
  double _keyRadius = 0;
  ShadowToken? _keyToken;

  /// The middle of the cached image, to stretch it to the current size while [resizing], or null when the cached
  /// image is too far off: another token, a corner radius more than 2 off, a size more than 30% off, or corners that
  /// would no longer fit.
  Rect? _stretchable(double reach) {
    final img = _image;
    if (img == null || _keyToken != token || (_keyRadius - radius).abs() > 2) {
      return null;
    }
    bool near(double a, double b) => a > 0 && b > 0 && a / b < 1.3 && b / a < 1.3;
    if (!near(size.width, _keySize.width) || !near(size.height, _keySize.height)) {
      return null;
    }
    // corners plus the y offset stay unscaled; the edges between them are the same all along
    final corner = math.max(_keyRadius, radius) + token.offsetY / 3 + 1;
    final inset = reach + corner;
    final w = img.width.toDouble(), h = img.height.toDouble();
    if (w - 2 * inset < 1 || h - 2 * inset < 1) return null;
    if (size.width < 2 * corner || size.height < 2 * corner) return null;
    return Rect.fromLTRB(inset, inset, w - inset, h - inset);
  }

  ui.FragmentShader _shaderFor(ui.FragmentProgram program, double reach, double blur, [double? alpha]) {
    final s = program.fragmentShader();
    var i = 0;
    void f(double v) => s.setFloat(i++, v);
    f(reach + size.width / 2);
    f(reach + size.height / 2);
    f(ShadowToken.color.r);
    f(ShadowToken.color.g);
    f(ShadowToken.color.b);
    f(ShadowToken.color.a);
    f(0);
    f(token.offsetY / 3);
    f(blur);
    f(radius);
    f(ShadowToken.dispersion);
    f(size.width / 2);
    f(size.height / 2);
    f(alpha ?? opacity);
    HyperGlassRenderer.deferDispose(shader: _shader);
    _shader = s; // the recorded frame still reads it
    return s;
  }

  @override
  void dispose() {
    HyperGlassRenderer.deferDispose(shader: _shader, image: _image);
    _shader = null;
    _image = null;
    _key = null;
    _keyToken = null;
    super.dispose();
  }
}
