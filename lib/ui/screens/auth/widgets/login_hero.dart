import 'package:flutter/material.dart';
import 'package:material_3_expressive/material_3_expressive.dart';

import '../../../../theme/flutify_tokens.dart';
import 'flutify_mark.dart';

/// Sign-in page hero: the brand mark sits on a slowly spinning MD3E
/// expressive shape (a twelve-lobed cookie), with a fainter soft-burst shape
/// spinning the other way around it, giving a layered "breathing" feel.
///
/// Both shapes stay still when reducing motion.
class LoginHero extends StatefulWidget {
  final double size;

  const LoginHero({super.key, this.size = 168});

  @override
  State<LoginHero> createState() => _LoginHeroState();
}

class _LoginHeroState extends State<LoginHero>
    with SingleTickerProviderStateMixin {
  /// One full turn takes 40 seconds: slow enough to be barely noticeable,
  /// just keeping the scene "alive".
  late final AnimationController _spin = AnimationController(
    vsync: this,
    duration: const Duration(seconds: 40),
  );

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (MediaQuery.disableAnimationsOf(context)) {
      _spin.stop();
    } else if (!_spin.isAnimating) {
      _spin.repeat();
    }
  }

  @override
  void dispose() {
    _spin.dispose();
    super.dispose();
  }

  /// Expressive shapes are MD3E's signature; under soft glass they become
  /// circles.
  Widget _shape(
    BuildContext context,
    M3EShapeKind kind,
    double size,
    Color color,
  ) {
    if (context.tokens.hyperMaterial) {
      return Container(
        width: size,
        height: size,
        decoration: BoxDecoration(color: color, shape: BoxShape.circle),
      );
    }
    return M3EShapeContainer(
      kind: kind,
      width: size,
      height: size,
      color: color,
    );
  }

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    final s = widget.size;
    return SizedBox.square(
      dimension: s,
      child: Stack(
        alignment: Alignment.center,
        children: [
          RotationTransition(
            turns: ReverseAnimation(_spin),
            child: _shape(
              context,
              M3EShapeKind.softBurst,
              s,
              colorScheme.primary.withAlpha(22),
            ),
          ),
          RotationTransition(
            turns: _spin,
            child: _shape(
              context,
              M3EShapeKind.cookie12Sided,
              s * 0.78,
              colorScheme.primaryContainer,
            ),
          ),
          FlutifyMark(size: s * 0.42),
        ],
      ),
    );
  }
}
