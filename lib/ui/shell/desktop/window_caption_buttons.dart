import 'package:flutter/material.dart';
import 'package:window_manager/window_manager.dart';

import '../../../l10n/l10n.dart';
import 'desktop_window.dart';
import 'snap_layout_bridge.dart';

/// Windows 11 style window buttons: minimize / maximize (restore) / close.
///
/// - Each button is 46 wide (40 high by default); glyphs are drawn with 1px
///   lines by a CustomPainter (matching Segoe Fluent Icons proportions);
/// - Hover shows a translucent background; the close button turns system red
///   #C42B1C on hover with a white glyph;
/// - Listens to the window's maximized state to switch between the "maximize"
///   and "restore down" glyphs.
class WindowCaptionButtons extends StatefulWidget {
  /// Button height: 40 for the desktop top bar, a shorter 32 for the
  /// narrow-window title strip.
  final double height;

  const WindowCaptionButtons({super.key, this.height = 40});

  /// Total width of the three buttons; the top bar reserves this much space on
  /// the right.
  static const double width = _CaptionButton.width * 3;

  @override
  State<WindowCaptionButtons> createState() => _WindowCaptionButtonsState();
}

class _WindowCaptionButtonsState extends State<WindowCaptionButtons>
    with WindowListener {
  bool _maximized = false;

  @override
  void initState() {
    super.initState();
    windowManager.addListener(this);
    windowManager.isMaximized().then((value) {
      if (mounted) setState(() => _maximized = value);
    });
  }

  @override
  void dispose() {
    windowManager.removeListener(this);
    super.dispose();
  }

  @override
  void onWindowMaximize() => setState(() => _maximized = true);

  @override
  void onWindowUnmaximize() => setState(() => _maximized = false);

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        _CaptionButton(
          tooltip: l10n.windowMinimize,
          glyph: _Glyph.minimize,
          height: widget.height,
          onPressed: windowManager.minimize,
        ),
        // Windows 11: hovering pops up snap layouts; hover / press / click are
        // taken over by the native side (see SnapLayoutBridge).
        SnapLayoutAnchor(
          child: _CaptionButton(
            tooltip: _maximized ? l10n.windowRestore : l10n.windowMaximize,
            glyph: _maximized ? _Glyph.restore : _Glyph.maximize,
            height: widget.height,
            onPressed: DesktopWindow.toggleMaximize,
            nativeState: true,
          ),
        ),
        _CaptionButton(
          tooltip: l10n.windowClose,
          glyph: _Glyph.close,
          destructive: true,
          height: widget.height,
          onPressed: windowManager.close,
        ),
      ],
    );
  }
}

enum _Glyph { minimize, maximize, restore, close }

class _CaptionButton extends StatefulWidget {
  final String tooltip;
  final _Glyph glyph;
  final bool destructive;
  final double height;
  final VoidCallback onPressed;

  /// Hover / pressed state also takes the value reported by the native side
  /// (the maximize button gets no pointer events inside the snap layout area).
  final bool nativeState;

  const _CaptionButton({
    required this.tooltip,
    required this.glyph,
    required this.height,
    required this.onPressed,
    this.destructive = false,
    this.nativeState = false,
  });

  static const double width = 46;

  @override
  State<_CaptionButton> createState() => _CaptionButtonState();
}

class _CaptionButtonState extends State<_CaptionButton> {
  bool _hover = false;
  bool _pressed = false;

  static const Color _closeRed = Color(0xFFC42B1C);

  @override
  Widget build(BuildContext context) {
    if (!widget.nativeState) return _build(context, _hover, _pressed);
    return ListenableBuilder(
      listenable: Listenable.merge([
        SnapLayoutBridge.hovered,
        SnapLayoutBridge.pressed,
      ]),
      builder: (context, _) => _build(
        context,
        _hover || SnapLayoutBridge.hovered.value,
        _pressed || SnapLayoutBridge.pressed.value,
      ),
    );
  }

  Widget _build(BuildContext context, bool hover, bool pressed) {
    final colorScheme = Theme.of(context).colorScheme;
    final Color background;
    final Color foreground;
    if (widget.destructive && (hover || pressed)) {
      background = pressed ? _closeRed.withAlpha(230) : _closeRed;
      foreground = Colors.white;
    } else {
      background = pressed
          ? colorScheme.onSurface.withAlpha(20)
          : hover
          ? colorScheme.onSurface.withAlpha(14)
          : Colors.transparent;
      foreground = colorScheme.onSurface.withAlpha(hover ? 255 : 210);
    }

    return Tooltip(
      message: widget.tooltip,
      waitDuration: const Duration(milliseconds: 600),
      child: MouseRegion(
        onEnter: (_) => setState(() => _hover = true),
        onExit: (_) => setState(() => _hover = _pressed = false),
        child: GestureDetector(
          onTapDown: (_) => setState(() => _pressed = true),
          onTapCancel: () => setState(() => _pressed = false),
          onTapUp: (_) => setState(() => _pressed = false),
          onTap: widget.onPressed,
          child: AnimatedContainer(
            duration: const Duration(milliseconds: 120),
            width: _CaptionButton.width,
            height: widget.height,
            color: background,
            child: CustomPaint(
              painter: _GlyphPainter(widget.glyph, foreground),
            ),
          ),
        ),
      ),
    );
  }
}

/// A 10x10 line glyph drawn centered in the button; coordinates use .5 so 1px
/// lines land on pixel centers.
class _GlyphPainter extends CustomPainter {
  final _Glyph glyph;
  final Color color;

  _GlyphPainter(this.glyph, this.color);

  @override
  void paint(Canvas canvas, Size size) {
    final paint = Paint()
      ..color = color
      ..strokeWidth = 1
      ..style = PaintingStyle.stroke
      ..isAntiAlias = glyph == _Glyph.close;
    final o = Offset(
      (size.width / 2).floorToDouble() - 5 + 0.5,
      (size.height / 2).floorToDouble() - 5 + 0.5,
    );

    switch (glyph) {
      case _Glyph.minimize:
        canvas.drawLine(o + const Offset(0, 5), o + const Offset(10, 5), paint);
      case _Glyph.maximize:
        canvas.drawRRect(
          RRect.fromRectAndRadius(
            Rect.fromLTWH(o.dx, o.dy, 10, 10),
            const Radius.circular(1.5),
          ),
          paint..isAntiAlias = true,
        );
      case _Glyph.restore:
        paint.isAntiAlias = true;
        canvas.drawRRect(
          RRect.fromRectAndRadius(
            Rect.fromLTWH(o.dx, o.dy + 2, 8, 8),
            const Radius.circular(1.5),
          ),
          paint,
        );
        final back = Path()
          ..moveTo(o.dx + 2, o.dy + 2)
          ..lineTo(o.dx + 2, o.dy + 1)
          ..quadraticBezierTo(o.dx + 2, o.dy, o.dx + 3, o.dy)
          ..lineTo(o.dx + 9, o.dy)
          ..quadraticBezierTo(o.dx + 10, o.dy, o.dx + 10, o.dy + 1)
          ..lineTo(o.dx + 10, o.dy + 7)
          ..quadraticBezierTo(o.dx + 10, o.dy + 8, o.dx + 9, o.dy + 8)
          ..lineTo(o.dx + 8, o.dy + 8);
        canvas.drawPath(back, paint);
      case _Glyph.close:
        canvas.drawLine(o, o + const Offset(10, 10), paint);
        canvas.drawLine(
          o + const Offset(10, 0),
          o + const Offset(0, 10),
          paint,
        );
    }
  }

  @override
  bool shouldRepaint(_GlyphPainter old) =>
      old.glyph != glyph || old.color != color;
}
