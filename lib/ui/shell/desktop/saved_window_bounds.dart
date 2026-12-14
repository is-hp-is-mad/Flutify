import 'dart:convert';
import 'dart:ui';

/// Remembered window position / size (logical pixels) and maximized state.
///
/// When maximized, [rect] holds the normal window position from before
/// maximizing; on restore the window goes there first and is then maximized, so
/// un-maximizing returns it to its original position.
class SavedWindowBounds {
  final Rect rect;
  final bool maximized;

  const SavedWindowBounds(this.rect, {this.maximized = false});

  /// Parses the persisted string; returns null (default centered) when it is
  /// empty, corrupt or has an unreasonable size.
  static SavedWindowBounds? decode(String raw, {required Size minimumSize}) {
    if (raw.isEmpty) return null;
    try {
      final json = jsonDecode(raw);
      if (json is! Map<String, dynamic>) return null;
      final values = [json['x'], json['y'], json['w'], json['h']];
      if (values.any((v) => v is! num || !v.isFinite)) return null;
      final [x, y, w, h] = values.cast<num>().map((v) => v.toDouble()).toList();
      if (w < minimumSize.width || h < minimumSize.height) return null;
      return SavedWindowBounds(
        Rect.fromLTWH(x, y, w, h),
        maximized: json['maximized'] == true,
      );
    } catch (_) {
      return null;
    }
  }

  String encode() => jsonEncode({
    'x': rect.left,
    'y': rect.top,
    'w': rect.width,
    'h': rect.height,
    'maximized': maximized,
  });

  /// The window counts as recoverable (draggable) only if the middle of its top
  /// title bar lies within the visible area of some display. After a display is
  /// unplugged or the resolution changes the window may end up off screen, and
  /// it should then fall back to the default centered position.
  bool isReachableOn(List<Rect> displays) {
    final grip = Offset(rect.center.dx, rect.top + 20);
    return displays.any((d) => d.contains(grip));
  }
}
