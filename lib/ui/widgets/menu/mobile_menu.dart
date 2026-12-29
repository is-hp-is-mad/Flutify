import 'package:flutter/material.dart';
import 'package:hyper_glass/hyper_ui.dart' show Pressable;

import 'menu_line.dart';

/// Entries for the mobile soft-glass popup menu (still opened via
/// [DesktopMenu.show] → HyperMenuRoute), laid out like the iOS long-press
/// menu: a top row of quick actions with the icon above the label, then
/// large grouped menu rows below, which can carry a gray subtitle (album
/// name, artist name, etc., up to two lines).
class MobileMenu {
  MobileMenu._();

  static const double _hPad = 20;

  /// A menu row: icon + title, with an optional subtitle; when [submenu] is
  /// true a › is shown on the right; when [destructive] is true the whole row
  /// is red.
  /// With [onTap], tapping does not close the current menu; the callback
  /// opens a submenu above it instead.
  static PopupMenuEntry<T> item<T>(
    T value,
    IconData icon,
    String label, {
    String? subtitle,
    Color? iconColor,
    bool submenu = false,
    bool destructive = false,
    bool selected = false,
    void Function(BuildContext itemContext)? onTap,
  }) {
    final hasSubtitle = subtitle != null && subtitle.isNotEmpty;
    final rowHeight = hasSubtitle ? 60.0 : 50.0;
    Widget buildRow(BuildContext context) {
      final scheme = Theme.of(context).colorScheme;
      // Destructive actions (delete, etc.): icon and text are red (Apple
      // menu destructive style)
      // Selected items (e.g. a playlist that already has this track): icon
      // and text use the theme blue, with no check mark (HyperOS)
      final labelColor = destructive
          ? scheme.error
          : selected
          ? scheme.primary
          : scheme.onSurface;
      return Row(
        children: [
          Icon(icon, size: 24, color: iconColor ?? labelColor),
          const SizedBox(width: 16),
          Expanded(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  label,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(fontSize: 16, color: labelColor),
                ),
                if (hasSubtitle) ...[
                  const SizedBox(height: 2),
                  Text(
                    subtitle,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontSize: 13,
                      color: scheme.onSurfaceVariant,
                    ),
                  ),
                ],
              ],
            ),
          ),
          if (submenu) ...[
            const SizedBox(width: 8),
            Icon(
              Icons.chevron_right_rounded,
              size: 20,
              color: scheme.onSurfaceVariant,
            ),
          ],
        ],
      );
    }

    if (onTap != null) {
      return _MobileSubmenuEntry<T>(
        value: value,
        height: rowHeight,
        padding: const EdgeInsets.symmetric(horizontal: _hPad),
        onTap: onTap,
        builder: buildRow,
      );
    }

    return PopupMenuItem<T>(
      value: value,
      height: rowHeight,
      padding: const EdgeInsets.symmetric(horizontal: _hPad),
      child: MenuLineView(
        line: MenuLine(
          icon: icon,
          label: label,
          subtitle: subtitle,
          iconColor: iconColor,
          submenu: submenu,
          destructive: destructive,
          checked: selected,
        ),
        builder: buildRow,
      ),
    );
  }

  /// Divider between groups (with the same side margins as menu rows).
  static const PopupMenuDivider divider = PopupMenuDivider(
    height: 13,
    indent: _hPad,
    endIndent: _hPad,
  );
}

/// Quick action button: icon on top, label below.
class MobileMenuAction<T> {
  const MobileMenuAction(
    this.value,
    this.icon,
    this.label, {
    this.color,
    this.onTap,
  });

  final T value;
  final IconData icon;
  final String label;
  final Color? color;
  final void Function(BuildContext actionContext)? onTap;
}

/// The row of quick actions at the top of the menu; tapping one closes the
/// menu with [MobileMenuAction.value], like a normal menu item.
class MobileMenuActionRow<T> extends PopupMenuEntry<T> {
  const MobileMenuActionRow(this.actions, {super.key});

  final List<MobileMenuAction<T>> actions;

  @override
  double get height => 68;

  @override
  bool represents(T? value) => actions.any((a) => a.value == value);

  @override
  State<MobileMenuActionRow<T>> createState() => _MobileMenuActionRowState<T>();
}

class _MobileMenuActionRowState<T> extends State<MobileMenuActionRow<T>> {
  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return SizedBox(
      height: widget.height,
      child: Row(
        children: [
          for (final action in widget.actions)
            Expanded(
              child: Semantics(
                button: true,
                label: action.label,
                excludeSemantics: true,
                child: Builder(
                  builder: (actionContext) => Pressable(
                    onTap: action.onTap != null
                        ? () => action.onTap!(actionContext)
                        : () => Navigator.of(actionContext).pop(action.value),
                    child: Column(
                      mainAxisAlignment: MainAxisAlignment.center,
                      children: [
                        Icon(
                          action.icon,
                          size: 26,
                          color: action.color ?? scheme.onSurface,
                        ),
                        const SizedBox(height: 6),
                        Text(
                          action.label,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            fontSize: 13,
                            color: scheme.onSurface,
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            ),
        ],
      ),
    );
  }
}

/// An entry that does not close the current menu when tapped, used to stack a
/// submenu on top of the existing menu.
class _MobileSubmenuEntry<T> extends PopupMenuEntry<T> {
  const _MobileSubmenuEntry({
    required this.value,
    required this.height,
    required this.padding,
    required this.onTap,
    required this.builder,
  });

  final T value;
  @override
  final double height;
  final EdgeInsetsGeometry padding;
  final void Function(BuildContext itemContext) onTap;
  final WidgetBuilder builder;

  @override
  bool represents(T? value) => this.value == value;

  @override
  State<_MobileSubmenuEntry<T>> createState() => _MobileSubmenuEntryState<T>();
}

class _MobileSubmenuEntryState<T> extends State<_MobileSubmenuEntry<T>> {
  @override
  Widget build(BuildContext context) {
    return InkWell(
      onTap: () => widget.onTap(context),
      child: ConstrainedBox(
        constraints: BoxConstraints(minHeight: widget.height),
        child: Padding(
          padding: widget.padding,
          child: Align(
            alignment: AlignmentDirectional.centerStart,
            child: widget.builder(context),
          ),
        ),
      ),
    );
  }
}
