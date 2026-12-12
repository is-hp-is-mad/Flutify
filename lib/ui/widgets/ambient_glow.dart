import 'package:flutter/material.dart';

/// 页面背景的主题色环境光：顶部一团低透明度径向渐变，底部再补一抹更淡的次要色，
/// 让大面积留白不至于单调。登录页与入门引导共用。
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
                  colors: [colorScheme.primary.withAlpha(40), colorScheme.primary.withAlpha(0)],
                ),
              ),
            ),
            DecoratedBox(
              decoration: BoxDecoration(
                gradient: RadialGradient(
                  center: const Alignment(1.1, 1.2),
                  radius: 0.9,
                  colors: [colorScheme.tertiary.withAlpha(22), colorScheme.tertiary.withAlpha(0)],
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
