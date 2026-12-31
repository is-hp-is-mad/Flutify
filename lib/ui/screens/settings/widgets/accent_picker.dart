import 'package:flutter/material.dart';

import '../../../../l10n/l10n.dart';
import '../../../../models/appearance.dart';
import '../../../../theme/flutify_tokens.dart';
import 'custom_color_dialog.dart';

/// Accent color palette: 7 presets + 1 rainbow "Custom" swatch.
///
/// - The selected item has an outer ring separated from the background (the iOS
///   wallpaper / icon color picker style);
/// - When the custom color is selected, the center of the rainbow swatch shows
///   that color;
/// - When [dimmed] is true (taking the color from the artwork is on), the whole
///   palette is semi-transparent but can still be tapped to pick the fallback
///   color.
class AccentPicker extends StatelessWidget {
  final Color selected;
  final bool dimmed;
  final ValueChanged<Color> onChanged;

  const AccentPicker({
    super.key,
    required this.selected,
    required this.onChanged,
    this.dimmed = false,
  });

  static const double _size = 34;

  bool get _isCustom => AccentPreset.values.every((p) => p.color != selected);

  Future<void> _pickCustom(BuildContext context) async {
    final color = await CustomColorDialog.show(context, initial: selected);
    if (color != null) onChanged(color);
  }

  /// Minimum gap between swatches: the same value is used to decide how many
  /// fit on a row and to lay out a single row, otherwise it overflows at the
  /// boundary width.
  static const double _gap = 14;

  @override
  Widget build(BuildContext context) {
    final swatches = <Widget>[
      for (final preset in AccentPreset.values)
        _Swatch(
          selected: preset.color == selected,
          onTap: () => onChanged(preset.color),
          child: _Fill(color: preset.color),
        ),
      _Swatch(
        selected: _isCustom,
        tooltip: context.l10n.settingsAccentCustom,
        onTap: () => _pickCustom(context),
        child: _RainbowFill(center: _isCustom ? selected : null),
      ),
    ];

    return AnimatedOpacity(
      opacity: dimmed ? 0.45 : 1,
      duration: context.motion(const Duration(milliseconds: 200)),
      child: LayoutBuilder(
        builder: (context, box) {
          // Use one row if everything fits; otherwise split evenly into several
          // rows (4 + 4 on phones) to avoid a 6 + 2 leftover row
          final fit = ((box.maxWidth + _gap) / (_Swatch.outer + _gap))
              .floor()
              .clamp(1, swatches.length);
          final rows = (swatches.length / fit).ceil();
          final perRow = (swatches.length / rows).ceil();
          return Column(
            children: [
              for (var r = 0; r < rows; r++)
                Padding(
                  padding: EdgeInsets.only(top: r == 0 ? 0 : 12),
                  child: Row(
                    mainAxisAlignment: rows == 1
                        ? MainAxisAlignment.start
                        : MainAxisAlignment.spaceBetween,
                    children: [
                      for (final (i, s)
                          in swatches
                              .skip(r * perRow)
                              .take(perRow)
                              .indexed) ...[
                        if (rows == 1 && i > 0) const SizedBox(width: _gap),
                        s,
                      ],
                    ],
                  ),
                ),
            ],
          );
        },
      ),
    );
  }
}

/// Swatch frame: draws the outer ring when selected.
class _Swatch extends StatelessWidget {
  final bool selected;
  final String? tooltip;
  final VoidCallback onTap;
  final Widget child;

  const _Swatch({
    required this.selected,
    this.tooltip,
    required this.onTap,
    required this.child,
  });

  /// Outer diameter including the selection ring.
  static const double outer = AccentPicker._size + 8;

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    Widget swatch = Semantics(
      button: true,
      selected: selected,
      child: GestureDetector(
        onTap: onTap,
        child: AnimatedContainer(
          duration: context.motion(const Duration(milliseconds: 180)),
          width: outer,
          height: outer,
          padding: const EdgeInsets.all(3),
          decoration: BoxDecoration(
            shape: BoxShape.circle,
            border: Border.all(
              color: selected ? colorScheme.onSurface : Colors.transparent,
              width: 2,
            ),
          ),
          child: child,
        ),
      ),
    );
    if (tooltip != null) swatch = Tooltip(message: tooltip!, child: swatch);
    return MouseRegion(cursor: SystemMouseCursors.click, child: swatch);
  }
}

/// Drawn as a circle rather than a square clipped to one: on HarmonyOS an opaque
/// square inside a round clip erases parts of the ring around it (see
/// `clipSafeFill`).
class _Fill extends StatelessWidget {
  final Color color;

  const _Fill({required this.color});

  @override
  Widget build(BuildContext context) => DecoratedBox(
    decoration: BoxDecoration(color: color, shape: BoxShape.circle),
    child: const SizedBox.expand(),
  );
}

/// Rainbow sweep gradient; when the custom color is selected, a small dot of
/// that color is overlaid in the center.
class _RainbowFill extends StatelessWidget {
  final Color? center;

  const _RainbowFill({required this.center});

  @override
  Widget build(BuildContext context) {
    return DecoratedBox(
      decoration: const BoxDecoration(
        shape: BoxShape.circle,
        gradient: SweepGradient(
          colors: [
            Color(0xFFFF4D4D),
            Color(0xFFFFC23D),
            Color(0xFF4DE34D),
            Color(0xFF2EE6D6),
            Color(0xFF3D8BFF),
            Color(0xFFA06BFF),
            Color(0xFFFF4D9A),
            Color(0xFFFF4D4D),
          ],
        ),
      ),
      child: Center(
        child: center == null
            ? const Icon(Icons.add_rounded, size: 18, color: Colors.white)
            : Container(
                width: 16,
                height: 16,
                decoration: BoxDecoration(
                  color: center,
                  shape: BoxShape.circle,
                  border: Border.all(color: Colors.white, width: 2),
                ),
              ),
      ),
    );
  }
}
