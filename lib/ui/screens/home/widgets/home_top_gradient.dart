import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';

/// Home top gradient (official desktop effect): a soft wash of color at the
/// top that changes with the color of the hovered card's cover.
///
/// Purely background decoration: pinned to the top of the content by the
/// parent `Positioned` (does not scroll), above the Scaffold background and
/// below the cards; color changes transition smoothly via
/// [AnimatedContainer]; with no hover it uses a low-opacity wash of the
/// theme color.
class HomeTopGradient extends StatelessWidget {
  /// Dominant color of the hovered cover; null means nothing is hovered (the
  /// default wash color is used).
  final ValueListenable<Color?> tint;
  static const double extent = 360;

  /// The pinned bar repaints the gradient slice it sits on, covering the
  /// scrolling content while staying continuous with the page background.
  final double topOffset;
  final Color? background;

  const HomeTopGradient({
    super.key,
    required this.tint,
    this.topOffset = 0,
    this.background,
  });

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    return ValueListenableBuilder<Color?>(
      valueListenable: tint,
      builder: (context, color, _) {
        final top = (color ?? colorScheme.primary).withAlpha(
          color == null ? 30 : 64,
        );
        Color sample(double offset) {
          final tint = Color.lerp(
            top,
            top.withAlpha(0),
            (offset / extent).clamp(0, 1),
          )!;
          return background == null
              ? tint
              : Color.alphaBlend(tint, background!);
        }

        return IgnorePointer(
          child: LayoutBuilder(
            builder: (context, constraints) => AnimatedContainer(
              duration: const Duration(milliseconds: 280),
              curve: Curves.easeOut,
              decoration: BoxDecoration(
                gradient: LinearGradient(
                  begin: Alignment.topCenter,
                  end: Alignment.bottomCenter,
                  colors: [
                    sample(topOffset),
                    sample(topOffset + constraints.maxHeight),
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
