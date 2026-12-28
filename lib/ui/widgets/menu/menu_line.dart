import 'package:flutter/material.dart';

/// What a line of a popup menu says, apart from how Flutter draws it. A native
/// menu (see `immersive_menu.dart`) is built from this.
@immutable
class MenuLine {
  const MenuLine({
    this.icon,
    required this.label,
    this.subtitle,
    this.iconColor,
    this.submenu = false,
    this.destructive = false,
    this.checked = false,
    this.heading = false,
  });

  final IconData? icon;
  final String label;
  final String? subtitle;

  /// Null: the color of the text.
  final Color? iconColor;
  final bool submenu;
  final bool destructive;
  final bool checked;

  /// A group heading, which can't be chosen.
  final bool heading;
}

/// The content of a menu item, a [Builder] that also knows its [line].
class MenuLineView extends StatelessWidget {
  const MenuLineView({super.key, required this.line, required this.builder});

  final MenuLine line;
  final WidgetBuilder builder;

  @override
  Widget build(BuildContext context) => builder(context);
}
