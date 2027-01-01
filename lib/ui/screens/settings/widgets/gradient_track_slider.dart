import 'package:flutter/material.dart';

import '../../../tv/tv_markers.dart';

/// Gradient-track slider (for the color picker): the track itself previews the
/// colors of the value range, and a white-rimmed round thumb shows the current
/// color.
///
/// Supports tap-to-jump and dragging; the value range is fixed at 0 to 1.
class GradientTrackSlider extends StatelessWidget {
  final double value;
  final List<Color> colors;
  final Color thumbColor;
  final ValueChanged<double> onChanged;

  const GradientTrackSlider({
    super.key,
    required this.value,
    required this.colors,
    required this.thumbColor,
    required this.onChanged,
  });

  static const double _height = 28;

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (context, box) {
        final width = box.maxWidth;
        // Reachable range of the thumb center: leave half a thumb at each end
        // so the thumb never goes past the track
        const half = _height / 2;
        final usable = (width - _height).clamp(1.0, double.infinity);
        void update(double dx) =>
            onChanged(((dx - half) / usable).clamp(0.0, 1.0));

        return TvAdjustable(
          value: value,
          onChanged: onChanged,
          child: MouseRegion(
            // Matches the default clickable cursor of the Material Slider
            cursor: SystemMouseCursors.click,
            child: GestureDetector(
              behavior: HitTestBehavior.opaque,
              onTapDown: (d) => update(d.localPosition.dx),
              onHorizontalDragStart: (d) => update(d.localPosition.dx),
              onHorizontalDragUpdate: (d) => update(d.localPosition.dx),
              child: SizedBox(
                height: _height,
                child: Stack(
                  clipBehavior: Clip.none,
                  children: [
                    Positioned.fill(
                      child: DecoratedBox(
                        decoration: BoxDecoration(
                          gradient: LinearGradient(colors: colors),
                          borderRadius: BorderRadius.circular(half),
                        ),
                      ),
                    ),
                    Positioned(
                      left: value.clamp(0.0, 1.0) * usable,
                      top: 0,
                      child: Container(
                        width: _height,
                        height: _height,
                        decoration: BoxDecoration(
                          color: thumbColor,
                          shape: BoxShape.circle,
                          border: Border.all(color: Colors.white, width: 3),
                          boxShadow: [
                            BoxShadow(
                              color: Colors.black.withValues(alpha: 0.3),
                              blurRadius: 4,
                              offset: const Offset(0, 1),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        );
      },
    );
  }
}
