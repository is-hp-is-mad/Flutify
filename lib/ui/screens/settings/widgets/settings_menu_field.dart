import 'package:flutter/material.dart';

import '../../../../core/theme/flutify_tokens.dart';
import '../../../widgets/menu/desktop_menu.dart';

/// [SettingsMenuField] 的一个选项。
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

/// 设置页的单选下拉：Material 3 Expressive 风格；柔光玻璃下改为澎湃 OS 样式。
///
/// 触发器是整宽的 tonal 圆角按钮（surfaceContainerHighest），菜单是与触发器同宽的
/// surfaceContainer 圆角面板，选中项用 secondaryContainer 填充 + 对勾，
/// 焦点环用 primary 2dp 描边；圆角随设置页「圆角风格」缩放。
///
/// 柔光玻璃：收起时是设置行右侧的灰色「当前值 ⇕」（不再是药丸按钮），整行可点；
/// 展开是按选项文字收窄的竖长列表，当前项用主题蓝色文字表示，不打勾
/// （对齐澎湃 OS 设置里的下拉偏好项）。
///
/// 取代 `DropdownButtonFormField`：后者是 M2 时代的表单下拉（输入框外观、
/// 菜单宽度与位置不跟随触发器、没有选中态容器），与其余设置项观感不一致。
/// [onChanged] 为空时整个控件禁用。
class SettingsMenuField<T> extends StatefulWidget {
  final T value;
  final List<SettingsMenuOption<T>> options;
  final ValueChanged<T>? onChanged;

  /// 读屏用的控件名（通常是所在设置项的标题）。
  final String semanticLabel;

  /// 触发器左侧图标；为空时只显示文字。
  final IconData? icon;

  /// 触发器按钮的 key，供测试定位。
  final Key? buttonKey;

  const SettingsMenuField({
    super.key,
    required this.value,
    required this.options,
    required this.onChanged,
    required this.semanticLabel,
    this.icon,
    this.buttonKey,
  });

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

  /// 柔光玻璃触发器（右侧的「当前值 ⇕」）：菜单从它这里弹出。
  final _hyperAnchor = GlobalKey();

  /// 柔光玻璃：从触发器弹出澎湃 OS 风格的单选列表（见 [showHyperChoiceMenu]）。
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
      // 所在设置行整行可点：把打开菜单交给行（见 [SettingsMenuRowScope]）
      SettingsMenuRowScope.maybeOf(context)?.open = enabled ? _openHyper : null;
      return _HyperMenuValue(
        key: _hyperAnchor,
        buttonKey: widget.buttonKey,
        focusNode: _focusNode,
        label: _currentLabel,
        semanticLabel: widget.semanticLabel,
        expanded: _open,
        // 不在设置行里（例如对话框里单独一个下拉）：没有左边的标题，铺满整宽
        standalone: SettingsMenuRowScope.maybeOf(context) == null,
        icon: widget.icon,
        onTap: enabled ? _openHyper : null,
      );
    }

    return LayoutBuilder(
      builder: (context, constraints) => MenuAnchor(
        childFocusNode: _focusNode,
        crossAxisUnconstrained: false,
        alignmentOffset: const Offset(0, 4),
        onOpen: () => setState(() => _open = true),
        onClose: () => setState(() => _open = false),
        style: MenuStyle(
          minimumSize: WidgetStatePropertyAll(Size(constraints.maxWidth, 0)),
          maximumSize: WidgetStatePropertyAll(
            Size(constraints.maxWidth, double.infinity),
          ),
          backgroundColor: WidgetStatePropertyAll(colors.surfaceContainer),
          shape: WidgetStatePropertyAll(
            RoundedRectangleBorder(borderRadius: radius),
          ),
          padding: const WidgetStatePropertyAll(EdgeInsets.all(8)),
        ),
        menuChildren: [
          for (final option in widget.options)
            MenuItemButton(
              onPressed: enabled ? () => widget.onChanged!(option.value) : null,
              leadingIcon: option.icon == null ? null : Icon(option.icon),
              trailingIcon: option.value == widget.value
                  ? const Icon(Icons.check_rounded)
                  : const SizedBox(width: 24),
              style: MenuItemButton.styleFrom(
                minimumSize: const Size(0, 48),
                backgroundColor: option.value == widget.value
                    ? colors.secondaryContainer
                    : null,
                foregroundColor: option.value == widget.value
                    ? colors.onSecondaryContainer
                    : colors.onSurface,
                shape: RoundedRectangleBorder(
                  borderRadius: context.tokens.radius(12),
                ),
              ),
              child: Text(option.label),
            ),
        ],
        builder: (context, controller, child) => Semantics(
          label: widget.semanticLabel,
          expanded: _open,
          child: FilledButton(
            key: widget.buttonKey,
            focusNode: _focusNode,
            onPressed: enabled
                ? () =>
                      controller.isOpen ? controller.close() : controller.open()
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
                if (widget.icon != null) ...[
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

/// 柔光玻璃：设置行把「点整行」接到行内的 [SettingsMenuField]。
///
/// 澎湃 OS 的下拉偏好项点整行都会弹出菜单；[SettingsTile] 在柔光玻璃下遇到下拉时
/// 用它包住下拉，下拉在 build 时把打开菜单的回调登记到 [SettingsMenuRowLink]。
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

/// [SettingsMenuRowScope] 里登记的回调；下拉禁用时为空。
class SettingsMenuRowLink {
  VoidCallback? open;
}

/// 澎湃 OS 单选列表的排版：选项字号、行高、左右留白（miuix 下拉菜单）。
const double _hyperChoiceHeight = 56;
const double _hyperChoicePadding = 24;
const double _hyperChoiceIconGap = 12;
const double _hyperChoiceMinWidth = 152;
const double _hyperChoiceMaxWidth = 280;

TextStyle? _hyperChoiceStyle(BuildContext context) => Theme.of(
  context,
).textTheme.bodyLarge?.copyWith(fontSize: 16, fontWeight: FontWeight.w500);

/// 柔光玻璃的单选菜单：竖长、按最长选项收窄，当前项是主题蓝色文字、不打勾。
///
/// 从 [anchor]（触发器）处弹出；返回选中的值，点外面关闭时为 null。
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

/// 单选菜单的一项：选中时文字（和图标）用主题蓝色。
class _HyperChoiceItem<T> extends PopupMenuItem<T> {
  _HyperChoiceItem({
    required SettingsMenuOption<T> option,
    required bool selected,
  }) : super(
         value: option.value,
         height: _hyperChoiceHeight,
         padding: const EdgeInsets.symmetric(horizontal: _hyperChoicePadding),
         child: Builder(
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

/// 柔光玻璃下拉的收起状态：灰色当前值 + 上下箭头（⇕），表示可以点开修改。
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
    required this.onTap,
  });

  final Key? buttonKey;
  final FocusNode focusNode;
  final String label;
  final String semanticLabel;
  final bool expanded;
  final bool standalone;
  final IconData? icon;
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
                if (icon != null) ...[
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
