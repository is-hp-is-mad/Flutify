import 'package:flutter/material.dart';

/// Accent-colored ambient glow for page backgrounds: a low-opacity radial
/// gradient at the top plus a fainter touch of the secondary color at the
/// bottom, so large empty areas don't look flat. Shared by the sign-in page and
/// onboarding.
class AmbientGlow extends StatelessWidget {
  const AmbientGlow({super.key});

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    return Positioned.fill(
      child: IgnorePointer(
        child: Stack(
          fit: StackFit.expand,
          children: [
            DecoratedBox(
              decoration: BoxDecoration(
                gradient: RadialGradient(
                  center: const Alignment(0, -1.1),
                  radius: 1.1,
                  colors: [
                    colorScheme.primary.withAlpha(40),
                    colorScheme.primary.withAlpha(0),
                  ],
                ),
              ),
            ),
            DecoratedBox(
              decoration: BoxDecoration(
                gradient: RadialGradient(
                  center: const Alignment(1.1, 1.2),
                  radius: 0.9,
                  colors: [
                    colorScheme.tertiary.withAlpha(22),
                    colorScheme.tertiary.withAlpha(0),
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
