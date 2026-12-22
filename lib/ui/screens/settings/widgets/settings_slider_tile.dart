import 'package:flutter/material.dart';

import '../../../../theme/flutify_tokens.dart';

/// Slider row (iOS brightness / font size slider style, with small icons at
/// both ends).
///
/// Performance: while dragging only this row's draft value updates, and
/// [onPreview] lets the containing group show a local preview; [onChanged] is
/// called to commit only on release, because committing an appearance setting
/// rebuilds the whole tree and committing every frame would stutter.
///
/// The layout switches with the row width:
/// - Narrow (phones): title + value on the right, with the slider on the next
///   line;
/// - Wide (desktop, ≥ [wideBreakpoint]): title on the left, slider in the
///   middle, value on the right, all on one line.
class SettingsSliderTile extends StatefulWidget {
  final String title;

  /// Grey description below the title (optional).
  final String? subtitle;

  /// Formats the value as the label on the right (e.g. `65%`).
  final String Function(double value) labelOf;
  final double value;
  final double min;
  final double max;
  final int? divisions;
  final IconData? minIcon;
  final IconData? maxIcon;

  /// Draft value while dragging (null means dragging ended and the committed
  /// value is back).
  final ValueChanged<double?>? onPreview;

  /// Commits on release / tap.
  final ValueChanged<double> onChanged;

  const SettingsSliderTile({
    super.key,
    required this.title,
    this.subtitle,
    required this.labelOf,
    required this.value,
    this.min = 0,
    this.max = 1,
    this.divisions,
    this.minIcon,
    this.maxIcon,
    this.onPreview,
    required this.onChanged,
  });

  static const double wideBreakpoint = 460;

  @override
  State<SettingsSliderTile> createState() => _SettingsSliderTileState();
}

class _SettingsSliderTileState extends State<SettingsSliderTile> {
  double? _draft;

  double get _current => (_draft ?? widget.value).clamp(widget.min, widget.max);

  void _onDrag(double value) {
    setState(() => _draft = value);
    widget.onPreview?.call(value);
  }

  void _onEnd(double value) {
    widget.onChanged(value);
    setState(() => _draft = null);
    widget.onPreview?.call(null);
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final muted = theme.colorScheme.onSurfaceVariant;

    final title = Text(
      widget.title,
      style: theme.textTheme.bodyLarge?.copyWith(fontWeight: FontWeight.w600),
    );
    final Widget titleText = widget.subtitle == null
        ? title
        : Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              title,
              const SizedBox(height: 2),
              Text(
                widget.subtitle!,
                style: theme.textTheme.bodySmall?.copyWith(color: muted),
              ),
            ],
          );
    final valueText = Text(
      widget.labelOf(_current),
      textAlign: TextAlign.end,
      style: theme.textTheme.bodyMedium?.copyWith(
        color: muted,
        fontFeatures: const [FontFeature.tabularFigures()],
      ),
    );
    final slider = context.tokens.hyperMaterial
        ? _HyperSeekBar(
            value: _current,
            min: widget.min,
            max: widget.max,
            divisions: widget.divisions,
            onChanged: _onDrag,
            onChangeEnd: _onEnd,
            // The value while dragging lives in _draft: the closure built at
            // this point may still be from the previous frame
            onDragEnd: () => _onEnd(_current),
          )
        : Row(
            children: [
              if (widget.minIcon != null)
                Icon(widget.minIcon, size: 16, color: muted),
              Expanded(
                // Divisions are only used for snapping; no tick marks are drawn
                // (the iOS slider looks cleaner)
                child: SliderTheme(
                  data: SliderTheme.of(context).copyWith(
                    tickMarkShape: SliderTickMarkShape.noTickMark,
                    showValueIndicator: ShowValueIndicator.never,
                  ),
                  child: Slider(
                    value: _current,
                    min: widget.min,
                    max: widget.max,
                    divisions: widget.divisions,
                    onChanged: _onDrag,
                    onChangeEnd: _onEnd,
                  ),
                ),
              ),
              if (widget.maxIcon != null)
                Icon(widget.maxIcon, size: 22, color: muted),
            ],
          );

    return LayoutBuilder(
      builder: (context, constraints) {
        if (constraints.maxWidth >= SettingsSliderTile.wideBreakpoint) {
          return Padding(
            padding: const EdgeInsets.fromLTRB(16, 6, 16, 6),
            child: Row(
              children: [
                SizedBox(width: constraints.maxWidth * 0.32, child: titleText),
                Expanded(child: slider),
                const SizedBox(width: 8),
                // A minimum, so that the slider keeps its length for most
                // values and long ones never wrap
                ConstrainedBox(
                  constraints: const BoxConstraints(minWidth: 48),
                  child: valueText,
                ),
              ],
            ),
          );
        }
        return Padding(
          padding: const EdgeInsets.fromLTRB(16, 12, 16, 4),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                children: [
                  Expanded(child: titleText),
                  valueText,
                ],
              ),
              slider,
            ],
          ),
        );
      },
    );
  }
}

/// The miuix progress bar: a 28-high capsule filled from the left, draggable
/// along its whole length; while held it fills to the finger, and commits only
/// on release.
class _HyperSeekBar extends StatelessWidget {
  final double value;
  final double min;
  final double max;
  final int? divisions;
  final ValueChanged<double> onChanged;
  final ValueChanged<double> onChangeEnd;
  final VoidCallback onDragEnd;

  const _HyperSeekBar({
    required this.value,
    required this.min,
    required this.max,
    required this.divisions,
    required this.onChanged,
    required this.onChangeEnd,
    required this.onDragEnd,
  });

  double _at(double dx, double width) {
    final t = (dx / width).clamp(0.0, 1.0);
    final steps = divisions;
    final snapped = steps == null ? t : (t * steps).round() / steps;
    return min + (max - min) * snapped;
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final fraction = max == min ? 0.0 : (value - min) / (max - min);
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 8),
      child: LayoutBuilder(
        builder: (context, box) {
          final width = box.maxWidth;
          return MouseRegion(
            cursor: SystemMouseCursors.click,
            child: GestureDetector(
              behavior: HitTestBehavior.opaque,
              onHorizontalDragStart: (d) =>
                  onChanged(_at(d.localPosition.dx, width)),
              onHorizontalDragUpdate: (d) =>
                  onChanged(_at(d.localPosition.dx, width)),
              onHorizontalDragEnd: (_) => onDragEnd(),
              onHorizontalDragCancel: onDragEnd,
              onTapUp: (d) => onChangeEnd(_at(d.localPosition.dx, width)),
              child: Container(
                height: 28,
                alignment: Alignment.centerLeft,
                clipBehavior: Clip.antiAlias,
                decoration: BoxDecoration(
                  color: scheme.surfaceContainerHighest,
                  borderRadius: BorderRadius.circular(14),
                ),
                child: FractionallySizedBox(
                  widthFactor: fraction.clamp(0.0, 1.0),
                  heightFactor: 1,
                  child: DecoratedBox(
                    decoration: BoxDecoration(
                      color: scheme.primary,
                      borderRadius: BorderRadius.circular(14),
                    ),
                  ),
                ),
              ),
            ),
          );
        },
      ),
    );
  }
}
