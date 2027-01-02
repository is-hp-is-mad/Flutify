import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../../../../core/platform/tv_mode.dart';
import '../../../../theme/flutify_tokens.dart';
import '../../../tv/tv_markers.dart';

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

  /// Shows what a value looks like in a bubble next to the thumb: while it is
  /// dragged, and under a mouse pointer for the value it points at.
  final Widget Function(BuildContext context, double value)? thumbPreview;

  /// The bubble of [thumbPreview] also shows for a moment when this changes.
  final Object? thumbPreviewTrigger;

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
    this.thumbPreview,
    this.thumbPreviewTrigger,
  });

  static const double wideBreakpoint = 460;

  @override
  State<SettingsSliderTile> createState() => _SettingsSliderTileState();
}

class _SettingsSliderTileState extends State<SettingsSliderTile> {
  double? _draft;

  /// Stays attached while the row switches between its two layouts.
  final GlobalKey _sliderKey = GlobalKey();
  final OverlayPortalController _bubble = OverlayPortalController();
  Timer? _bubbleTimer;

  /// The value a mouse pointer is over.
  double? _hovered;

  @override
  void didUpdateWidget(SettingsSliderTile oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.thumbPreview != null &&
        oldWidget.thumbPreviewTrigger != widget.thumbPreviewTrigger) {
      // The overlay can't change while the tree is being built.
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) _showBubble(const Duration(milliseconds: 2600));
      });
    }
  }

  @override
  void dispose() {
    _bubbleTimer?.cancel();
    super.dispose();
  }

  /// Shows the bubble until [_hideBubble], or for [duration].
  void _showBubble([Duration? duration]) {
    if (widget.thumbPreview == null) return;
    _bubbleTimer?.cancel();
    _bubbleTimer = duration == null
        ? null
        : Timer(duration, () {
            if (mounted && _hovered == null) _bubble.hide();
          });
    if (!_bubble.isShowing) _bubble.show();
  }

  void _hideBubble() {
    _bubbleTimer?.cancel();
    _bubble.hide();
  }

  void _onHover(double x, double width) {
    final inset = _trackInset;
    final t = ((x - inset) / math.max(1, width - inset * 2)).clamp(0.0, 1.0);
    final steps = widget.divisions;
    final snapped = steps == null ? t : (t * steps).round() / steps;
    setState(() => _hovered = widget.min + (widget.max - widget.min) * snapped);
    _showBubble();
  }

  /// Where the middle of the thumb is at both ends of the slider. As Material
  /// lays it out: half of the overlay or the thumb, whichever is larger.
  double get _trackInset {
    if (context.tokens.hyperMaterial) return 0;
    final theme = SliderTheme.of(context);
    final overlay = theme.overlayShape ?? const RoundSliderOverlayShape();
    final thumb = theme.thumbShape ?? const RoundSliderThumbShape();
    return math.max(
          overlay.getPreferredSize(true, widget.divisions != null).width,
          thumb.getPreferredSize(true, widget.divisions != null).width,
        ) /
        2;
  }

  /// Above the slider, below it where there is no room.
  Widget _buildBubble(BuildContext context) {
    final slider = _sliderKey.currentContext?.findRenderObject();
    final overlay = Overlay.of(this.context).context.findRenderObject();
    final build = widget.thumbPreview;
    if (build == null ||
        slider is! RenderBox ||
        !slider.hasSize ||
        overlay is! RenderBox) {
      return const SizedBox.shrink();
    }
    final value = _draft ?? _hovered ?? _current;
    final range = widget.max - widget.min;
    final inset = _trackInset;
    final thumb = slider.localToGlobal(
      Offset(
        inset +
            (slider.size.width - inset * 2) *
                (range <= 0 ? 0 : (value - widget.min) / range),
        0,
      ),
      ancestor: overlay,
    );
    return Positioned.fill(
      child: IgnorePointer(
        child: ExcludeSemantics(
          child: CustomSingleChildLayout(
            delegate: _BubbleLayout(
              anchor: thumb,
              anchorHeight: slider.size.height,
              padding: MediaQuery.paddingOf(this.context),
            ),
            child: build(this.context, value),
          ),
        ),
      ),
    );
  }

  double get _current => (_draft ?? widget.value).clamp(widget.min, widget.max);

  void _onDrag(double value) {
    setState(() => _draft = value);
    widget.onPreview?.call(value);
    _showBubble();
  }

  void _onEnd(double value) {
    widget.onChanged(value);
    setState(() => _draft = null);
    widget.onPreview?.call(null);
    // Long enough to see what a tap has chosen
    if (_hovered == null) _showBubble(const Duration(milliseconds: 900));
  }

  // Divisions are only used for snapping; no tick marks are drawn (the iOS
  // slider looks cleaner)
  Widget _buildSlider(BuildContext context) => SliderTheme(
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
  );

  Widget _withBubble(Widget slider) => OverlayPortal(
    key: _sliderKey,
    controller: _bubble,
    overlayChildBuilder: _buildBubble,
    child: LayoutBuilder(
      builder: (context, constraints) => MouseRegion(
        onHover: (event) =>
            _onHover(event.localPosition.dx, constraints.maxWidth),
        onExit: (_) {
          _hovered = null;
          if (_draft == null) _hideBubble();
        },
        child: slider,
      ),
    ),
  );

  /// On a TV the whole row is the slider: left and right change it.
  Widget _buildTv(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    final range = widget.max - widget.min;
    return TvAdjustable(
      value: _current,
      min: widget.min,
      max: widget.max,
      // No more than twenty presses from one end to the other
      step: switch (widget.divisions) {
        null => range / 20,
        final n => range / n * (n / 20).ceil(),
      },
      onChanged: _onDrag,
      onChangeEnd: _onEnd,
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(18, 13, 18, 13),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                children: [
                  Expanded(
                    child: Text(
                      widget.title,
                      style: TextStyle(
                        fontSize: 17,
                        height: 1.3,
                        fontWeight: FontWeight.w600,
                        color: colors.onSurface,
                      ),
                    ),
                  ),
                  Text(
                    widget.labelOf(_current),
                    style: TextStyle(
                      fontSize: 15,
                      fontWeight: FontWeight.w600,
                      color: colors.primary,
                    ),
                  ),
                ],
              ),
              if (widget.subtitle != null)
                Text(
                  widget.subtitle!,
                  style: TextStyle(
                    fontSize: 13.5,
                    height: 1.4,
                    color: colors.onSurfaceVariant,
                  ),
                ),
              const SizedBox(height: 10),
              Row(
                children: [
                  Icon(Icons.chevron_left_rounded, color: colors.primary),
                  Expanded(
                    child: LinearProgressIndicator(
                      value: range <= 0 ? 0 : (_current - widget.min) / range,
                      minHeight: 6,
                      borderRadius: BorderRadius.circular(3),
                    ),
                  ),
                  Icon(Icons.chevron_right_rounded, color: colors.primary),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    if (TvMode.isActive) return _buildTv(context);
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
    final bar = context.tokens.hyperMaterial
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
        : widget.minIcon == null && widget.maxIcon == null
        ? _buildSlider(context)
        : Row(
            children: [
              if (widget.minIcon != null)
                Icon(widget.minIcon, size: 16, color: muted),
              Expanded(child: _buildSlider(context)),
              if (widget.maxIcon != null)
                Icon(widget.maxIcon, size: 22, color: muted),
            ],
          );

    final slider = widget.thumbPreview == null ? bar : _withBubble(bar);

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
                // Fixed, so that the slider keeps its length while dragging
                SizedBox(
                  width: MediaQuery.textScalerOf(context).scale(52),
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
                  // So that a longer value doesn't wrap the subtitle and move
                  // the slider away under the finger
                  ConstrainedBox(
                    constraints: BoxConstraints(
                      minWidth: MediaQuery.textScalerOf(context).scale(44),
                    ),
                    child: valueText,
                  ),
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

/// Puts the bubble above a slider whose top is [anchor], or below when it
/// doesn't fit there, and keeps it on the screen.
class _BubbleLayout extends SingleChildLayoutDelegate {
  final Offset anchor;
  final double anchorHeight;
  final EdgeInsets padding;

  const _BubbleLayout({
    required this.anchor,
    required this.anchorHeight,
    required this.padding,
  });

  static const double _margin = 8;

  @override
  BoxConstraints getConstraintsForChild(BoxConstraints constraints) =>
      constraints.loosen().deflate(const EdgeInsets.all(_margin));

  @override
  Offset getPositionForChild(Size size, Size childSize) {
    final right = math.max(_margin, size.width - childSize.width - _margin);
    final above = anchor.dy - childSize.height - 6;
    return Offset(
      (anchor.dx - childSize.width / 2).clamp(_margin, right),
      above >= padding.top + _margin
          ? above
          // Further away than above, where no finger is in between
          : anchor.dy + anchorHeight + 20,
    );
  }

  @override
  bool shouldRelayout(_BubbleLayout oldDelegate) =>
      oldDelegate.anchor != anchor ||
      oldDelegate.anchorHeight != anchorHeight ||
      oldDelegate.padding != padding;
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
          return TvAdjustable(
            value: value,
            min: min,
            max: max,
            step: divisions == null ? null : (max - min) / divisions!,
            onChanged: onChanged,
            onChangeEnd: onChangeEnd,
            child: MouseRegion(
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
            ),
          );
        },
      ),
    );
  }
}
