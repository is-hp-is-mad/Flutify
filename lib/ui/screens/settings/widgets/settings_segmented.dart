import 'package:flutter/material.dart';
import 'package:hyper_glass/hyper_ui.dart' show HySegmented;

import '../../../../theme/flutify_tokens.dart';
import 'settings_menu_field.dart';

/// iOS-style segmented control: a recessed track + a raised sliding thumb.
///
/// Options are equal width; switching slides the thumb smoothly to its target
/// (it jumps straight there under reduced motion).
class SettingsSegmented<T> extends StatelessWidget implements SettingsChoice {
  final List<T> values;
  final String Function(T value) labelOf;
  final T selected;
  final ValueChanged<T> onChanged;

  const SettingsSegmented({
    super.key,
    required this.values,
    required this.labelOf,
    required this.selected,
    required this.onChanged,
  });

  @override
  List<String> get choices => [for (final value in values) labelOf(value)];

  @override
  int get chosen => values.indexOf(selected);

  @override
  ValueChanged<int> get onChosen =>
      (i) => onChanged(values[i]);

  static const double _height = 36;
  static const double _inset = 3;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colorScheme = theme.colorScheme;
    final tokens = context.tokens;
    final isDark = theme.brightness == Brightness.dark;
    final index = values.indexOf(selected).clamp(0, values.length - 1);
    if (tokens.hyperMaterial) {
      return HySegmented(
        items: [for (final value in values) labelOf(value)],
        index: index,
        onChanged: (i) => onChanged(values[i]),
      );
    }
    // The thumb's corner radius is one inset smaller than the track's, so the
    // two stay concentric
    final trackRadius = tokens.corner(10);
    final thumbRadius = (trackRadius - _inset).clamp(2.0, 100.0);
    final trackColor = colorScheme.surfaceContainerHighest;
    // In dark mode the thumb is one step brighter than the track (iOS dark
    // segmented control); in light mode it is pure white
    final thumbColor = isDark
        ? Color.alphaBlend(Colors.white.withValues(alpha: 0.16), trackColor)
        : Colors.white;

    return Container(
      height: _height,
      padding: const EdgeInsets.all(_inset),
      decoration: BoxDecoration(
        color: trackColor,
        borderRadius: BorderRadius.circular(trackRadius),
      ),
      child: Stack(
        children: [
          AnimatedAlign(
            duration: context.motion(const Duration(milliseconds: 240)),
            curve: Curves.easeOutCubic,
            alignment: Alignment(
              values.length == 1 ? 0 : -1 + 2 * index / (values.length - 1),
              0,
            ),
            child: FractionallySizedBox(
              widthFactor: 1 / values.length,
              heightFactor: 1,
              child: DecoratedBox(
                decoration: BoxDecoration(
                  color: thumbColor,
                  borderRadius: BorderRadius.circular(thumbRadius),
                  boxShadow: [
                    BoxShadow(
                      color: Colors.black.withValues(alpha: isDark ? 0.3 : 0.1),
                      blurRadius: 6,
                      offset: const Offset(0, 2),
                    ),
                  ],
                ),
              ),
            ),
          ),
          Row(
            children: [
              for (final value in values)
                Expanded(
                  child: Semantics(
                    button: true,
                    selected: value == selected,
                    child: MouseRegion(
                      cursor: SystemMouseCursors.click,
                      child: GestureDetector(
                        behavior: HitTestBehavior.opaque,
                        onTap: () => onChanged(value),
                        child: Center(
                          child: Text(
                            labelOf(value),
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: theme.textTheme.labelLarge?.copyWith(
                              fontWeight: value == selected
                                  ? FontWeight.w600
                                  : FontWeight.w500,
                              color: value == selected
                                  ? colorScheme.onSurface
                                  : colorScheme.onSurfaceVariant,
                            ),
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
            ],
          ),
        ],
      ),
    );
  }
}
