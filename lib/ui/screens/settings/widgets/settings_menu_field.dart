import 'package:flutter/material.dart';

import '../../../../theme/flutify_tokens.dart';
import '../../../widgets/menu/desktop_menu.dart';
import '../../../widgets/menu/immersive_menu.dart';
import '../../../widgets/menu/menu_line.dart';
import '../../../widgets/native_glass.dart';

/// A control with a few values to choose from. On a TV the row it is in opens
/// them as a list (see `SettingsTile`).
abstract interface class SettingsChoice {
  List<String> get choices;
  int get chosen;
  ValueChanged<int>? get onChosen;
}

/// An option of [SettingsMenuField].
@immutable
class SettingsMenuOption<T> {
  final T value;
  final String label;
  final IconData? icon;

  const SettingsMenuOption({
    required this.value,
    required this.label,
    this.icon,
  });
}

/// Single-choice dropdown for the settings page: Material 3 Expressive style;
/// HyperOS style under soft glass.
///
/// The trigger is a full-width tonal rounded button (surfaceContainerHighest),
/// and the menu is a rounded surfaceContainer panel as wide as the trigger; the
/// selected item is filled with secondaryContainer + a check mark, and the
/// focus ring is a 2dp primary outline; corner radii scale with the settings
/// page's "Corner style".
///
/// Soft glass: when collapsed it is the grey "current value ⇕" on the right of
/// the settings row (no longer a pill button), and the whole row is tappable;
/// expanded, it is a tall list narrowed to the option text, with the current
/// item shown in the theme's blue text and no check mark (matching the dropdown
/// preferences in HyperOS settings).
///
/// Replaces `DropdownButtonFormField`: that is an M2-era form dropdown
/// (text-field look, menu width and position don't follow the trigger, no
/// selected-state container), which looks inconsistent with the other settings.
/// The whole control is disabled when [onChanged] is null.
class SettingsMenuField<T> extends StatefulWidget implements SettingsChoice {
  final T value;
  final List<SettingsMenuOption<T>> options;
  final ValueChanged<T>? onChanged;

  /// Control name for screen readers (usually the title of the containing
  /// setting).
  final String semanticLabel;

  /// Icon on the left of the trigger; only text is shown when null.
  final IconData? icon;

  /// Drawn in place of [icon], for an icon that is not a font glyph. It takes
  /// its size and color from the ambient [IconTheme], like [Icon].
  final Widget? iconWidget;

  /// Key of the trigger button, for locating it in tests.
  final Key? buttonKey;

  const SettingsMenuField({
    super.key,
    required this.value,
    required this.options,
    required this.onChanged,
    required this.semanticLabel,
    this.icon,
    this.iconWidget,
    this.buttonKey,
  });

  @override
  List<String> get choices => [for (final option in options) option.label];

  @override
  int get chosen => options.indexWhere((option) => option.value == value);

  @override
  ValueChanged<int>? get onChosen =>
      onChanged == null ? null : (i) => onChanged!(options[i].value);

  @override
  State<SettingsMenuField<T>> createState() => _SettingsMenuFieldState<T>();
}

class _SettingsMenuFieldState<T> extends State<SettingsMenuField<T>> {
  final _focusNode = FocusNode();
  bool _open = false;

  @override
  void dispose() {
    _focusNode.dispose();
    super.dispose();
  }

  /// The soft-glass trigger (the "current value ⇕" on the right): the menu pops
  /// up from here.
  final _hyperAnchor = GlobalKey();

  /// Soft glass: pops up a HyperOS-style single-choice list from the trigger
  /// (see [showHyperChoiceMenu]).
  Future<void> _openHyper() async {
    final anchor = _hyperAnchor.currentContext;
    if (anchor == null || _open) return;
    setState(() => _open = true);
    final picked = await showHyperChoiceMenu<T>(
      anchor,
      options: widget.options,
      selected: widget.value,
    );
    if (!mounted) return;
    setState(() => _open = false);
    if (picked != null) widget.onChanged?.call(picked);
  }

  String get _currentLabel => widget.options
      .firstWhere(
        (o) => o.value == widget.value,
        orElse: () => widget.options.first,
      )
      .label;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final radius = context.tokens.radius(16);
    final enabled = widget.onChanged != null;

    if (context.tokens.hyperMaterial) {
      // The whole containing settings row is tappable: hand opening the menu to
      // the row (see [SettingsMenuRowScope])
      SettingsMenuRowScope.maybeOf(context)?.open = enabled ? _openHyper : null;
      return _HyperMenuValue(
        key: _hyperAnchor,
        buttonKey: widget.buttonKey,
        focusNode: _focusNode,
        label: _currentLabel,
        semanticLabel: widget.semanticLabel,
        expanded: _open,
        // Not inside a settings row (e.g. a lone dropdown in a dialog): there
        // is no title on the left, so fill the full width
        standalone: SettingsMenuRowScope.maybeOf(context) == null,
        icon: widget.icon,
        iconWidget: widget.iconWidget,
        onTap: enabled ? _openHyper : null,
      );
    }

    final native = context.tokens.useNativeGlass;
    final items = [
      for (final option in widget.options)
        MenuItemButton(
          onPressed: enabled ? () => widget.onChanged!(option.value) : null,
          leadingIcon: option.icon == null ? null : Icon(option.icon),
          trailingIcon: option.value == widget.value
              ? const Icon(Icons.check_rounded)
              : const SizedBox(width: 24),
          style: settingsMenuItemStyle(
            context,
            selected: option.value == widget.value,
          ),
          child: Text(option.label),
        ),
    ];

    return LayoutBuilder(
      builder: (context, constraints) => MenuAnchor(
        childFocusNode: _focusNode,
        crossAxisUnconstrained: false,
        alignmentOffset: const Offset(0, 4),
        onOpen: () => setState(() => _open = true),
        onClose: () => setState(() => _open = false),
        style: settingsMenuStyle(context, constraints.maxWidth),
        menuChildren: native
            ? [NativeGlassMenuPanel(borderRadius: radius, children: items)]
            : items,
        builder: (context, controller, child) => Semantics(
          label: widget.semanticLabel,
          expanded: _open,
          child: FilledButton(
            key: widget.buttonKey,
            focusNode: _focusNode,
            onPressed: enabled
                ? () => controller.isOpen
                      ? controller.close()
                      : openSettingsMenu<T>(
                          _focusNode.context ?? context,
                          controller,
                          options: widget.options,
                          selected: widget.value,
                          onSelected: widget.onChanged!,
                        )
                : null,
            style:
                FilledButton.styleFrom(
                  backgroundColor: colors.surfaceContainerHighest,
                  foregroundColor: colors.onSurface,
                  textStyle: theme.textTheme.bodyLarge,
                  minimumSize: const Size.fromHeight(56),
                  padding: const EdgeInsets.all(16),
                  shape: RoundedRectangleBorder(borderRadius: radius),
                ).copyWith(
                  side: WidgetStateProperty.resolveWith(
                    (states) => states.contains(WidgetState.focused)
                        ? BorderSide(color: colors.primary, width: 2)
                        : BorderSide.none,
                  ),
                ),
            child: Row(
              children: [
                if (widget.iconWidget != null) ...[
                  widget.iconWidget!,
                  const SizedBox(width: 12),
                ] else if (widget.icon != null) ...[
                  Icon(widget.icon),
                  const SizedBox(width: 12),
                ],
                Expanded(child: Text(_currentLabel)),
                const SizedBox(width: 12),
                Icon(
                  _open ? Icons.expand_less_rounded : Icons.expand_more_rounded,
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// Opens the dropdown of a settings field from its button ([field]): the
/// system's own menu with HarmonyOS immersive light, otherwise [controller]'s.
Future<void> openSettingsMenu<T>(
  BuildContext field,
  MenuController controller, {
  required List<SettingsMenuOption<T>> options,
  required T selected,
  required ValueChanged<T> onSelected,
}) async {
  final box = field.findRenderObject();
  if (!ImmersiveMenu.enabled(field) || box is! RenderBox || !box.hasSize) {
    controller.open();
    return;
  }
  final picked = await ImmersiveMenu.show<T>(
    field,
    box.localToGlobal(Offset.zero) & box.size,
    [
      for (final option in options)
        PopupMenuItem<T>(
          value: option.value,
          child: MenuLineView(
            line: MenuLine(
              icon: option.icon,
              label: option.label,
              checked: option.value == selected,
            ),
            builder: (_) => Text(option.label),
          ),
        ),
    ],
    otherwise: () async {
      if (field.mounted) controller.open();
      return null;
    },
  );
  if (picked != null && field.mounted) onSelected(picked);
}

/// The dropdown of a settings field, exactly as wide as the field. With iOS
/// native glass it draws nothing: the items sit on a [NativeGlassMenuPanel].
MenuStyle settingsMenuStyle(BuildContext context, double width) {
  final radius = context.tokens.radius(16);
  if (context.tokens.useNativeGlass) return nativeGlassMenuStyle(radius, width);
  return MenuStyle(
    minimumSize: WidgetStatePropertyAll(Size(width, 0)),
    maximumSize: WidgetStatePropertyAll(Size(width, double.infinity)),
    backgroundColor: WidgetStatePropertyAll(
      Theme.of(context).colorScheme.surfaceContainer,
    ),
    shape: WidgetStatePropertyAll(RoundedRectangleBorder(borderRadius: radius)),
    padding: const WidgetStatePropertyAll(EdgeInsets.all(8)),
  );
}

/// An option in that dropdown. On native glass the selected one gets a
/// translucent fill, so the glass stays visible through it.
ButtonStyle settingsMenuItemStyle(
  BuildContext context, {
  required bool selected,
}) {
  final colors = Theme.of(context).colorScheme;
  final native = context.tokens.useNativeGlass;
  return MenuItemButton.styleFrom(
    minimumSize: const Size(0, 48),
    backgroundColor: !selected
        ? null
        : native
        ? colors.onSurface.withValues(alpha: 0.10)
        : colors.secondaryContainer,
    foregroundColor: selected && !native
        ? colors.onSecondaryContainer
        : colors.onSurface,
    shape: RoundedRectangleBorder(borderRadius: context.tokens.radius(12)),
  );
}

/// Soft glass: lets a settings row wire "tap the whole row" to the
/// [SettingsMenuField] inside it.
///
/// In HyperOS, tapping anywhere on a dropdown preference row opens the menu;
/// under soft glass, [SettingsTile] wraps a dropdown in this, and during build
/// the dropdown registers its menu-opening callback in [SettingsMenuRowLink].
class SettingsMenuRowScope extends InheritedWidget {
  const SettingsMenuRowScope({
    super.key,
    required this.link,
    required super.child,
  });

  final SettingsMenuRowLink link;

  static SettingsMenuRowLink? maybeOf(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<SettingsMenuRowScope>()?.link;

  @override
  bool updateShouldNotify(SettingsMenuRowScope oldWidget) =>
      oldWidget.link != link;
}

/// The callback registered in [SettingsMenuRowScope]; null when the dropdown is
/// disabled.
class SettingsMenuRowLink {
  VoidCallback? open;
}

/// Layout of the HyperOS single-choice list: option font size, row height and
/// horizontal padding (the miuix dropdown menu).
const double _hyperChoiceHeight = 56;
const double _hyperChoicePadding = 24;
const double _hyperChoiceIconGap = 12;
const double _hyperChoiceMinWidth = 152;
const double _hyperChoiceMaxWidth = 280;

TextStyle? _hyperChoiceStyle(BuildContext context) => Theme.of(
  context,
).textTheme.bodyLarge?.copyWith(fontSize: 16, fontWeight: FontWeight.w500);

/// Soft-glass single-choice menu: tall, narrowed to the longest option, with
/// the current item in the theme's blue text and no check mark.
///
/// Pops up from [anchor] (the trigger); returns the selected value, or null
/// when dismissed by tapping outside.
Future<T?> showHyperChoiceMenu<T>(
  BuildContext anchor, {
  required List<SettingsMenuOption<T>> options,
  required T selected,
}) {
  final style = _hyperChoiceStyle(anchor);
  final scaler = MediaQuery.textScalerOf(anchor);
  final direction = Directionality.of(anchor);
  var widest = 0.0;
  for (final option in options) {
    final painter = TextPainter(
      text: TextSpan(text: option.label, style: style),
      textDirection: direction,
      textScaler: scaler,
      maxLines: 1,
    )..layout();
    final iconWidth = option.icon == null ? 0.0 : 20 + _hyperChoiceIconGap;
    widest = widest > painter.width + iconWidth
        ? widest
        : painter.width + iconWidth;
    painter.dispose();
  }
  final width = (widest + _hyperChoicePadding * 2 + 1).clamp(
    _hyperChoiceMinWidth,
    _hyperChoiceMaxWidth,
  );
  return DesktopMenu.show<T>(anchor, DesktopMenu.anchorOf(anchor), [
    for (final option in options)
      _HyperChoiceItem<T>(option: option, selected: option.value == selected),
  ], hyperWidth: width);
}

/// An item of the single-choice menu: when selected, its text (and icon) use
/// the theme's blue.
class _HyperChoiceItem<T> extends PopupMenuItem<T> {
  _HyperChoiceItem({
    required SettingsMenuOption<T> option,
    required bool selected,
  }) : super(
         value: option.value,
         height: _hyperChoiceHeight,
         padding: const EdgeInsets.symmetric(horizontal: _hyperChoicePadding),
         child: MenuLineView(
           line: MenuLine(
             icon: option.icon,
             label: option.label,
             checked: selected,
           ),
           builder: (context) {
             final colors = Theme.of(context).colorScheme;
             final color = selected ? colors.primary : colors.onSurface;
             return Semantics(
               selected: selected,
               child: Row(
                 children: [
                   if (option.icon != null) ...[
                     Icon(option.icon, size: 20, color: color),
                     const SizedBox(width: _hyperChoiceIconGap),
                   ],
                   Expanded(
                     child: Text(
                       option.label,
                       maxLines: 1,
                       overflow: TextOverflow.ellipsis,
                       style: _hyperChoiceStyle(
                         context,
                       )?.copyWith(color: color),
                     ),
                   ),
                 ],
               ),
             );
           },
         ),
       );
}

/// Collapsed state of the soft-glass dropdown: the grey current value + up/down
/// arrows (⇕), indicating it can be tapped to change.
class _HyperMenuValue extends StatelessWidget {
  const _HyperMenuValue({
    super.key,
    required this.buttonKey,
    required this.focusNode,
    required this.label,
    required this.semanticLabel,
    required this.expanded,
    required this.standalone,
    required this.icon,
    required this.iconWidget,
    required this.onTap,
  });

  final Key? buttonKey;
  final FocusNode focusNode;
  final String label;
  final String semanticLabel;
  final bool expanded;
  final bool standalone;
  final IconData? icon;
  final Widget? iconWidget;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final enabled = onTap != null;
    final muted = colors.onSurfaceVariant;
    final value = Text(
      label,
      maxLines: 1,
      overflow: TextOverflow.ellipsis,
      style: theme.textTheme.bodyMedium?.copyWith(
        fontSize: 15,
        color: standalone ? colors.onSurface : muted,
      ),
    );
    final arrow = Icon(Icons.unfold_more_rounded, size: 18, color: muted);

    final Widget content = standalone
        ? Container(
            constraints: const BoxConstraints(minHeight: 52),
            padding: const EdgeInsets.symmetric(horizontal: 16),
            decoration: BoxDecoration(
              color: colors.surfaceContainerHighest,
              borderRadius: context.tokens.radius(16),
            ),
            child: Row(
              children: [
                if (iconWidget != null) ...[
                  IconTheme.merge(
                    data: IconThemeData(size: 20, color: colors.onSurface),
                    child: iconWidget!,
                  ),
                  const SizedBox(width: 12),
                ] else if (icon != null) ...[
                  Icon(icon, size: 20, color: colors.onSurface),
                  const SizedBox(width: 12),
                ],
                Expanded(child: value),
                const SizedBox(width: 8),
                arrow,
              ],
            ),
          )
        : Padding(
            padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 8),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Flexible(child: value),
                const SizedBox(width: 4),
                arrow,
              ],
            ),
          );

    return Semantics(
      label: semanticLabel,
      expanded: expanded,
      button: true,
      enabled: enabled,
      child: Opacity(
        opacity: enabled ? 1 : 0.38,
        child: InkWell(
          key: buttonKey,
          focusNode: focusNode,
          onTap: onTap,
          borderRadius: context.tokens.radius(standalone ? 16 : 10),
          child: content,
        ),
      ),
    );
  }
}
