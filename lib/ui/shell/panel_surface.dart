import 'package:flutter/material.dart';

import '../../theme/flutify_tokens.dart';

/// A single panel in the desktop three-column layout: radius 16 (scaled by the
/// "corner style"), clipped content, `surface` background.
///
/// Panels float on a one-step-darker window background
/// (`surfaceContainerLowest`) and are separated by the tonal difference rather
/// than borders or shadows, as in the new Spotify desktop app. Uses [Material]
/// rather than DecoratedBox so ink ripples in the subtree stay visible.
class PanelSurface extends StatelessWidget {
  final Widget child;

  const PanelSurface({super.key, required this.child});

  static const double baseRadius = 16;

  /// Panel corner radius for the current theme.
  static BorderRadius radiusOf(BuildContext context) =>
      context.tokens.radius(baseRadius);

  @override
  Widget build(BuildContext context) {
    return Material(
      color: Theme.of(context).colorScheme.surface,
      borderRadius: radiusOf(context),
      clipBehavior: Clip.antiAlias,
      child: child,
    );
  }
}
