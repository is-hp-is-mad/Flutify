import 'package:flutter/material.dart';

import '../../../../theme/flutify_tokens.dart';
import '../../../widgets/liquid_glass.dart';

/// Round liquid-glass icon button: floating actions on the lyrics screen such
/// as "Full screen / Close / Exit".
class GlassIconButton extends StatelessWidget {
  final IconData icon;
  final String tooltip;
  final VoidCallback? onPressed;
  final double size;

  /// Glyph size. Defaults to 45% of [size], which keeps padding on a 40px chip.
  final double? iconSize;

  /// Hit area. When larger than [size], the visible chip stays [size] and is
  /// centered in a transparent [tapSize] square that also accepts taps.
  final double? tapSize;
  final bool glass;
  final bool? selected;
  final BorderRadius? borderRadius;

  const GlassIconButton({
    super.key,
    required this.icon,
    required this.tooltip,
    required this.onPressed,
    this.size = 40,
    this.iconSize,
    this.tapSize,
    this.glass = true,
    this.selected,
    this.borderRadius,
  });

  @override
  Widget build(BuildContext context) {
    final radius = borderRadius ?? BorderRadius.circular(size / 2);
    final enabled = onPressed != null;
    final fg = selected == true
        ? Colors.black87
        : (enabled ? Colors.white : Colors.white54);
    final button = Semantics(
      toggled: selected,
      child: AnimatedContainer(
        duration: context.motion(const Duration(milliseconds: 220)),
        curve: const Cubic(0.22, 1.0, 0.36, 1.0),
        width: size,
        height: size,
        decoration: BoxDecoration(
          color: selected == true ? Colors.white : Colors.transparent,
          borderRadius: radius,
        ),
        child: IconButton(
          icon: Icon(icon, size: iconSize ?? size * 0.45, color: fg),
          color: fg,
          disabledColor: Colors.white54,
          tooltip: tooltip,
          padding: EdgeInsets.zero,
          style: IconButton.styleFrom(
            foregroundColor: fg,
            disabledForegroundColor: Colors.white54,
            minimumSize: Size(size, size),
            maximumSize: Size(size, size),
            fixedSize: Size(size, size),
            tapTargetSize: MaterialTapTargetSize.shrinkWrap,
            shape: RoundedRectangleBorder(borderRadius: radius),
          ),
          isSelected: selected,
          onPressed: onPressed,
        ),
      ),
    );
    final chip = glass
        ? LiquidGlass(borderRadius: radius, child: button)
        : button;
    final hit = tapSize;
    if (hit == null || hit <= size) return chip;
    // Taps on the transparent ring fall through to this detector; taps on the
    // chip itself are won by the inner IconButton, which keeps its own ripple.
    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      excludeFromSemantics: true,
      onTap: onPressed,
      child: SizedBox.square(
        dimension: hit,
        child: Center(child: chip),
      ),
    );
  }
}
