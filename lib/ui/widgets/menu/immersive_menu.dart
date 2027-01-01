import 'dart:convert';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';

import '../../../services/immersive/immersive_glass.dart';
import '../../../theme/flutify_tokens.dart';
import 'apple_more_menu_route.dart' show AppleSubmenu;
import 'menu_line.dart';
import 'mobile_menu.dart' show MobileMenuActionRow;

/// Shows Flutify's popup menus as the system's own menus, with the immersive
/// light material of HarmonyOS.
abstract final class ImmersiveMenu {
  /// Null when some of the [entries] need Flutter to draw them.
  static List<(MenuLine?, T?, bool)>? _lines<T>(
    List<PopupMenuEntry<T>> entries,
  ) {
    final lines = <(MenuLine?, T?, bool)>[];
    for (final entry in entries) {
      switch (entry) {
        case PopupMenuItem<T>(onTap: != null):
          // Runs code of its own when tapped.
          return null;
        case PopupMenuItem<T>(
          child: MenuLineView(:final line),
          :final value,
          :final enabled,
        ):
          lines.add((line, value, enabled && !line.heading));
        case MobileMenuActionRow<T>(:final actions):
          if (actions.any((a) => a.onTap != null)) return null;
          for (final a in actions) {
            lines.add((
              MenuLine(icon: a.icon, label: a.label, iconColor: a.color),
              a.value,
              true,
            ));
          }
        case PopupMenuItem<T>(
          child: Text(:final data?),
          :final value,
          :final enabled,
        ):
          lines.add((MenuLine(label: data), value, enabled));
        case PopupMenuDivider():
          lines.add((null, null, false));
        default:
          return null;
      }
    }
    return lines;
  }

  /// Whether menus go to the system at all: the theme is on, and the system
  /// has not failed to show one.
  static bool enabled(BuildContext context) =>
      context.tokens.useImmersiveGlass && ImmersiveGlass.instance.menusWork;

  /// Whether a native menu can say all of [entries].
  static bool canShow<T>(
    BuildContext context,
    List<PopupMenuEntry<T>> entries,
  ) => enabled(context) && _lines(entries) != null;

  /// Opens at [anchor] (global). Submenus open in its place, with their title
  /// on top. Returns null when nothing was chosen; when the system can't show
  /// the menu, [otherwise] opens Flutter's.
  static Future<T?> show<T>(
    BuildContext context,
    Rect anchor,
    List<PopupMenuEntry<T>> entries, {
    Map<T, AppleSubmenu<T>> submenus = const {},
    String? title,
    required Future<T?> Function() otherwise,
  }) async {
    final scheme = Theme.of(context).colorScheme;
    final lines = [
      if (title != null) (MenuLine(label: title, heading: true), null, false),
      ...?_lines(entries),
    ];
    final native = <ImmersiveMenuLine>[];
    for (final (id, (line, _, enabled)) in lines.indexed) {
      if (line == null) {
        native.add(const ImmersiveMenuLine());
        continue;
      }
      final icon = line.icon;
      native.add(
        ImmersiveMenuLine(
          id: id,
          label: line.label,
          subtitle: line.subtitle ?? '',
          icon: icon == null
              ? ''
              : await MenuIconImages.of(
                  icon,
                  line.iconColor ??
                      (line.destructive
                          ? scheme.error
                          : line.checked
                          ? scheme.primary
                          : scheme.onSurface),
                ),
          checked: line.checked,
          destructive: line.destructive,
          enabled: enabled,
          submenu: line.submenu || submenus.containsKey(lines[id].$2),
          heading: line.heading,
        ),
      );
    }
    final id = await ImmersiveGlass.instance.showMenu(anchor, native);
    if (id == null) return otherwise();
    if (id < 0 || id >= lines.length) return null;
    final value = lines[id].$2;
    final submenu = submenus[value];
    if (submenu == null || !context.mounted) return value;
    if (submenu.load case final load?) {
      // A native menu can't change once it is open, so what is still missing
      // is waited for, but not for long.
      try {
        await load().timeout(const Duration(seconds: 4), onTimeout: () {});
      } on Object catch (e) {
        debugPrint('[immersive] 子菜单没有加载完：$e');
      }
      if (!context.mounted) return null;
    }
    return show(
      context,
      anchor,
      submenu.items(),
      title: submenu.title,
      // Nothing is on screen any more: start again with Flutter's menu.
      otherwise: otherwise,
    );
  }
}

/// The app's icons as small images: a native menu can't use Flutter's icon
/// fonts.
abstract final class MenuIconImages {
  static final Map<(IconData, int), String> _cache = {};

  /// Three times the 20 dp it is shown at.
  static const double _size = 60;

  /// Empty when the icon can't be drawn: a menu without an icon is better than
  /// no menu.
  static Future<String> of(IconData icon, Color color) async {
    final key = (icon, color.toARGB32());
    final hit = _cache[key];
    if (hit != null) return hit;
    try {
      final image = await _draw(
        icon,
        color,
      ).timeout(const Duration(seconds: 1), onTimeout: () => '');
      if (image.isEmpty) return '';
      if (_cache.length > 120) _cache.clear();
      return _cache[key] = image;
    } on Object catch (e) {
      debugPrint('[immersive] 菜单图标没有画出来：$e');
      return '';
    }
  }

  static Future<String> _draw(IconData icon, Color color) async {
    final recorder = ui.PictureRecorder();
    final painter = TextPainter(
      textDirection: TextDirection.ltr,
      text: TextSpan(
        text: String.fromCharCode(icon.codePoint),
        style: TextStyle(
          inherit: false,
          fontSize: _size,
          height: 1,
          color: color,
          fontFamily: icon.fontFamily,
          package: icon.fontPackage,
          fontFamilyFallback: icon.fontFamilyFallback,
        ),
      ),
    )..layout();
    painter.paint(
      Canvas(recorder),
      Offset((_size - painter.width) / 2, (_size - painter.height) / 2),
    );
    painter.dispose();
    final picture = recorder.endRecording();
    final image = await picture.toImage(_size.toInt(), _size.toInt());
    picture.dispose();
    final bytes = await image.toByteData(format: ui.ImageByteFormat.png);
    image.dispose();
    if (bytes == null) return '';
    return 'data:image/png;base64,${base64Encode(bytes.buffer.asUint8List())}';
  }
}
