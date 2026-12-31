import 'package:flutter/material.dart';

import '../../../../core/render/clip_safe_fill.dart';
import '../../../../l10n/l10n.dart';
import '../../../../theme/flutify_tokens.dart';
import '../../../widgets/liquid_glass.dart';

/// Live liquid-glass preview: a glass capsule over a few colored blobs, so
/// slider changes are visible immediately.
///
/// The blob colors are the current accent color and two neighboring hues, so
/// the preview looks close to the real lyrics screen.
///
/// [blur] / [opacity] are draft values while dragging (0 to 1): until the
/// slider is released only the preview itself repaints, without rebuilding the
/// global theme; when null the applied theme values are used.
class GlassPreview extends StatelessWidget {
  final double? blur;
  final double? opacity;

  const GlassPreview({super.key, this.blur, this.opacity});

  @override
  Widget build(BuildContext context) {
    final tokens = context.tokens;
    final hsv = HSVColor.fromColor(tokens.accent);
    Color shifted(double deg) => hsv
        .withHue((hsv.hue + deg) % 360)
        .withSaturation(0.75)
        .withValue(0.95)
        .toColor();

    return ClipRRect(
      borderRadius: tokens.radius(14),
      child: SizedBox(
        height: 132,
        child: Stack(
          fit: StackFit.expand,
          children: [
            ColoredBox(color: clipSafeFill(const Color(0xFF14141A))),
            _Blob(
              alignment: const Alignment(-0.85, -0.6),
              size: 120,
              color: tokens.accent,
            ),
            _Blob(
              alignment: const Alignment(0.15, 0.9),
              size: 110,
              color: shifted(60),
            ),
            _Blob(
              alignment: const Alignment(0.9, -0.4),
              size: 100,
              color: shifted(-70),
            ),
            Center(
              child: LiquidGlass(
                blur: blur == null ? null : FlutifyTokens.sigmaFor(blur!),
                tint: opacity == null ? null : FlutifyTokens.tintFor(opacity!),
                padding: const EdgeInsets.symmetric(
                  horizontal: 22,
                  vertical: 14,
                ),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    const Icon(
                      Icons.lyrics_rounded,
                      color: Colors.white,
                      size: 20,
                    ),
                    const SizedBox(width: 10),
                    Flexible(
                      child: Text(
                        context.l10n.settingsGlassPreview,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(
                          color: Colors.white,
                          fontWeight: FontWeight.w600,
                          fontSize: 15,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// Soft-edged blob: a radial gradient fading from solid color to transparent.
class _Blob extends StatelessWidget {
  final Alignment alignment;
  final double size;
  final Color color;

  const _Blob({
    required this.alignment,
    required this.size,
    required this.color,
  });

  @override
  Widget build(BuildContext context) {
    return Align(
      alignment: alignment,
      child: Container(
        width: size,
        height: size,
        decoration: BoxDecoration(
          shape: BoxShape.circle,
          gradient: RadialGradient(colors: [color, color.withValues(alpha: 0)]),
        ),
      ),
    );
  }
}
