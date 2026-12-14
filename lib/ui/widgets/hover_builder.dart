import 'package:flutter/material.dart';

/// Mouse hover state builder: only rebuilds its own subtree, suitable for hover
/// effects on list rows and cards.
///
/// Touch devices have no hover events, so [builder] always receives `false`;
/// callers must decide the default appearance on mobile themselves.
class HoverBuilder extends StatefulWidget {
  final Widget Function(BuildContext context, bool hovered) builder;
  final MouseCursor cursor;

  /// Called when the hover state flips (only on change, so no side effects run
  /// in build).
  final ValueChanged<bool>? onHoverChanged;

  const HoverBuilder({
    super.key,
    required this.builder,
    this.cursor = MouseCursor.defer,
    this.onHoverChanged,
  });

  @override
  State<HoverBuilder> createState() => _HoverBuilderState();
}

class _HoverBuilderState extends State<HoverBuilder> {
  bool _hovered = false;

  void _set(bool value) {
    if (_hovered != value) {
      setState(() => _hovered = value);
      widget.onHoverChanged?.call(value);
    }
  }

  @override
  Widget build(BuildContext context) {
    return MouseRegion(
      cursor: widget.cursor,
      onEnter: (_) => _set(true),
      onExit: (_) => _set(false),
      child: widget.builder(context, _hovered),
    );
  }
}
