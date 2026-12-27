import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart' show PlatformViewHitTestBehavior;
import 'package:flutter/services.dart';

/// The native view samples the scene behind it. Keep all content and input
/// above it in Flutter, including during interactive player transitions.
class NativeGlass extends StatelessWidget {
  const NativeGlass({
    super.key,
    required this.borderRadius,
    required this.child,
  });

  final BorderRadius borderRadius;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final dark = Theme.of(context).brightness == Brightness.dark;
    final radius = borderRadius.topLeft.x;
    return Stack(
      fit: StackFit.passthrough,
      children: [
        Positioned.fill(
          child: IgnorePointer(
            child: ExcludeSemantics(
              child: UiKitView(
                // Flutter only sends creationParams when a view is created.
                key: ValueKey((dark, radius)),
                viewType: 'com.flutify/native_glass',
                creationParams: {'dark': dark, 'radius': radius},
                creationParamsCodec: const StandardMessageCodec(),
                hitTestBehavior: PlatformViewHitTestBehavior.transparent,
              ),
            ),
          ),
        ),
        ClipRRect(borderRadius: borderRadius, child: child),
      ],
    );
  }
}
