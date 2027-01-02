import 'package:flutter/material.dart';
import 'package:hyper_glass/hyper_ui.dart' show Pressable;
import 'package:material_3_expressive/material_3_expressive.dart';

import '../../core/platform/tv_mode.dart';
import '../../l10n/l10n.dart';
import '../../services/immersive/immersive_glass.dart';
import '../../theme/flutify_tokens.dart';
import '../tv/tv_menu.dart';
import 'app_button.dart';
import 'app_modal.dart';
import 'hyper_surface.dart';
import 'native_glass.dart';

/// Asks a yes-or-no question. With HarmonyOS immersive light the system's own
/// dialog asks it, otherwise a [FlutifyDialog].
///
/// Resolves to true only when [confirmLabel] is chosen.
Future<bool> showConfirmDialog(
  BuildContext context, {
  required String title,
  required String message,
  required String confirmLabel,
  Widget? icon,
  bool destructive = false,
}) async {
  final cancelLabel = context.l10n.commonCancel;
  if (TvMode.isActive) {
    return showTvConfirm(
      context,
      title: title,
      message: message,
      confirmLabel: confirmLabel,
      cancelLabel: cancelLabel,
      destructive: destructive,
    );
  }
  if (context.tokens.useImmersiveGlass) {
    final answer = await ImmersiveGlass.instance.confirm(
      title: title,
      message: message,
      cancel: cancelLabel,
      confirm: confirmLabel,
      destructive: destructive,
    );
    if (answer != null || !context.mounted) return answer ?? false;
  }
  final confirmed = await showAppDialog<bool>(
    context: context,
    builder: (dialogContext) => FlutifyDialog(
      icon: icon,
      title: title,
      content: Material(type: MaterialType.transparency, child: Text(message)),
      actions: [
        AppButton.text(
          onPressed: () => Navigator.pop(dialogContext, false),
          child: Text(cancelLabel),
        ),
        if (destructive)
          AppButton.text(
            onPressed: () => Navigator.pop(dialogContext, true),
            decoration: M3EButtonDecoration(
              foregroundColor: WidgetStatePropertyAll(
                Theme.of(dialogContext).colorScheme.error,
              ),
            ),
            child: Text(confirmLabel),
          )
        else
          AppButton.filled(
            onPressed: () => Navigator.pop(dialogContext, true),
            child: Text(confirmLabel),
          ),
      ],
    ),
  );
  return confirmed ?? false;
}

/// An MD3E dialog to put inside `showDialog`.
///
/// [M3EDialog] is just a container with a background and rounded corners; it
/// neither centers itself nor limits its height, so returning it directly from
/// a `showDialog` builder stretches it across the whole window via the dialog
/// route. This centers it and leaves screen margins so it sizes to its content
/// (the same layout as `M3EDialog.show`). Parameters match [M3EDialog].
///
/// The look copies [M3EDialog] (the same `M3ETheme.dialogTheme` values); the
/// only difference is that the content area is wrapped in [Flexible]:
/// [M3EDialog] puts the content straight into `Column(mainAxisSize: min)`, so
/// the content gets unbounded height, a [SingleChildScrollView] in long content
/// can't scroll, and whatever exceeds the window (buttons included) gets
/// clipped. As with [AlertDialog], the title and buttons stay fixed while the
/// content area shrinks and scrolls when it doesn't fit.
class FlutifyDialog extends StatelessWidget {
  const FlutifyDialog({
    super.key,
    required this.title,
    this.icon,
    this.content,
    this.contentPadding,
    this.actions = const <Widget>[],
    this.topDivider = false,
    this.bottomDivider = false,
  });

  final String title;
  final Widget? icon;
  final Widget? content;
  final EdgeInsets? contentPadding;
  final List<Widget> actions;
  final bool topDivider;
  final bool bottomDivider;

  @override
  Widget build(BuildContext context) {
    // Soft glass shows the dialog docked to the bottom at phone widths (miuix's
    // dialog-default); desktop stays centered.
    final bottom =
        context.tokens.hyperMaterial && MediaQuery.sizeOf(context).width < 600;
    final inset = bottom
        ? const EdgeInsets.fromLTRB(16, 24, 16, 24)
        : const EdgeInsets.symmetric(horizontal: 40, vertical: 24);
    // Same as the Material [Dialog]: make room for the soft keyboard so text
    // fields aren't hidden behind it.
    return AnimatedPadding(
      padding: MediaQuery.viewInsetsOf(context) + inset,
      duration: const Duration(milliseconds: 100),
      curve: Curves.decelerate,
      child: MediaQuery.removeViewInsets(
        removeLeft: true,
        removeTop: true,
        removeRight: true,
        removeBottom: true,
        context: context,
        child: Align(
          alignment: bottom ? Alignment.bottomCenter : Alignment.center,
          child: Material(
            type: MaterialType.transparency,
            child: _TvText(child: M3EComponentTheme(builder: _buildDialog)),
          ),
        ),
      ),
    );
  }

  Widget _buildDialog(BuildContext context) {
    final hyper = context.tokens.hyperMaterial;
    final native = context.tokens.useNativeGlass;
    final isPortrait = MediaQuery.sizeOf(context).width < 600;

    // Only in portrait with the soft glass theme: fully match Xiaomi HyperOS's
    // native dialog spec, following the demo.
    if (hyper && isPortrait) {
      final dark = Theme.of(context).brightness == Brightness.dark;
      final scheme = Theme.of(context).colorScheme;
      final contentWidget = Container(
        constraints: const BoxConstraints(minWidth: 280, maxWidth: 440),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(24, 24, 24, 0),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.center,
                children: [
                  if (icon != null) ...[
                    IconTheme.merge(
                      data: IconThemeData(color: scheme.primary, size: 28),
                      child: icon!,
                    ),
                    const SizedBox(height: 12),
                  ],
                  Text(
                    title,
                    textAlign: TextAlign.center,
                    style: TextStyle(
                      color: scheme.onSurface,
                      fontSize: 18,
                      fontWeight: FontWeight.w600,
                      height: 1.3,
                    ),
                  ),
                ],
              ),
            ),
            if (content != null) ...[
              const SizedBox(height: 14),
              Flexible(
                child: Padding(
                  padding:
                      contentPadding ??
                      const EdgeInsets.symmetric(horizontal: 24),
                  child: DefaultTextStyle.merge(
                    style: TextStyle(
                      color: dark
                          ? const Color(0xb3ffffff)
                          : const Color(0x99000000),
                      fontSize: 15,
                      height: 1.45,
                    ),
                    textAlign: TextAlign.center,
                    child: content!,
                  ),
                ),
              ),
            ],
            if (actions.isNotEmpty) ...[
              const SizedBox(height: 20),
              Padding(
                padding: const EdgeInsets.fromLTRB(20, 0, 20, 18),
                child: _HyperActions(actions),
              ),
            ] else ...[
              const SizedBox(height: 18),
            ],
          ],
        ),
      );
      return HyperBlendSurface(
        material: HyperBlendSurface.dialog(context),
        borderRadius: BorderRadius.circular(context.tokens.corner(28)),
        bloom: HyperBlendSurface.dialogBloom(context),
        child: contentWidget,
      );
    }

    final theme = M3ETheme.of(context);
    final dialogTheme = theme.dialogTheme;
    final scheme = theme.colorScheme;
    final padding = dialogTheme.padding;
    final hasActions = actions.isNotEmpty;
    final hasBelowHeader = content != null || hasActions;
    final align = icon == null && !hyper
        ? CrossAxisAlignment.start
        : CrossAxisAlignment.center;
    final dialog = Container(
      constraints: BoxConstraints(
        minWidth: dialogTheme.minWidth,
        maxWidth: dialogTheme.maxWidth,
      ),
      decoration: hyper || native
          ? null
          : BoxDecoration(
              color: dialogTheme.containerColor(scheme),
              borderRadius: dialogTheme.borderRadius,
              boxShadow: M3EElevation.shadows(
                M3EElevation.level3,
                shadowColor: scheme.shadow,
              ),
            ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: align,
        children: [
          Padding(
            padding: padding,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: align,
              children: [
                if (icon != null) ...[
                  IconTheme.merge(
                    data: IconThemeData(
                      color: scheme.secondary,
                      size: dialogTheme.iconSize,
                    ),
                    child: icon!,
                  ),
                  SizedBox(height: dialogTheme.gapAfterIcon),
                ],
                Text(
                  title,
                  textAlign: icon == null && !hyper
                      ? TextAlign.start
                      : TextAlign.center,
                  style: hyper
                      ? Theme.of(context).textTheme.titleLarge?.copyWith(
                          color: scheme.onSurface,
                          fontWeight: FontWeight.w600,
                        )
                      : theme.typeScale.headlineSmall.copyWith(
                          color: scheme.onSurface,
                        ),
                ),
              ],
            ),
          ),
          if (topDivider && hasBelowHeader)
            hyper
                ? Divider(height: 1, color: scheme.outlineVariant)
                : M3EDivider(color: scheme.outlineVariant),
          if (content != null)
            Flexible(
              child: Padding(
                padding:
                    contentPadding ??
                    (topDivider && bottomDivider
                        ? padding
                        : EdgeInsets.only(
                            left: padding.left,
                            right: padding.right,
                          )),
                child: DefaultTextStyle(
                  style: theme.typeScale.bodyMedium.copyWith(
                    color: scheme.onSurfaceVariant,
                  ),
                  child: content!,
                ),
              ),
            ),
          if (bottomDivider && hasActions)
            hyper
                ? Divider(height: 1, color: scheme.outlineVariant)
                : M3EDivider(color: scheme.outlineVariant),
          if (hasActions)
            Padding(
              padding: padding,
              child: hyper
                  ? _HyperActions(actions)
                  : SizedBox(
                      width: double.infinity,
                      child: OverflowBar(
                        alignment: MainAxisAlignment.end,
                        spacing: dialogTheme.actionGap,
                        overflowAlignment: OverflowBarAlignment.end,
                        overflowSpacing: dialogTheme.actionGap,
                        children: actions,
                      ),
                    ),
            ),
        ],
      ),
    );
    if (native) {
      return NativeGlass(
        borderRadius: BorderRadius.circular(context.tokens.corner(32)),
        child: dialog,
      );
    }
    if (!hyper) return dialog;
    return HyperBlendSurface(
      material: HyperBlendSurface.dialog(context),
      borderRadius: BorderRadius.circular(context.tokens.corner(32)),
      bloom: HyperBlendSurface.dialogBloom(context),
      child: dialog,
    );
  }
}

/// Larger text on a TV, which is read from the sofa.
class _TvText extends StatelessWidget {
  final Widget child;

  const _TvText({required this.child});

  @override
  Widget build(BuildContext context) => TvMode.isActive
      ? MediaQuery.withClampedTextScaling(
          minScaleFactor: 1.2,
          maxScaleFactor: 1.35,
          child: child,
        )
      : child;
}

class _HyperActions extends StatelessWidget {
  final List<Widget> actions;

  const _HyperActions(this.actions);

  @override
  Widget build(BuildContext context) {
    final hasFilled = actions.any(
      (a) => a is AppButton && a.style == M3EButtonStyle.filled,
    );
    Widget buildItem(int i) => switch (actions[i]) {
      final AppButton a => _HyperAction(
        primary: hasFilled
            ? a.style == M3EButtonStyle.filled
            : actions.length > 1 && i == actions.length - 1,
        onTap: a.enabled ? a.onPressed : null,
        child: a.content(),
      ),
      final other => Center(child: other),
    };
    if (actions.length > 2) {
      return Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          for (var i = 0; i < actions.length; i++) ...[
            if (i > 0) const SizedBox(height: 10),
            buildItem(i),
          ],
        ],
      );
    }
    return Row(
      children: [
        for (var i = 0; i < actions.length; i++) ...[
          if (i > 0) const SizedBox(width: 12),
          Expanded(child: buildItem(i)),
        ],
      ],
    );
  }
}

class _HyperAction extends StatelessWidget {
  final bool primary;
  final VoidCallback? onTap;
  final Widget? child;

  const _HyperAction({required this.primary, this.onTap, this.child});

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final dark = scheme.brightness == Brightness.dark;
    final foreground = primary ? scheme.onPrimary : scheme.onSurface;
    return Opacity(
      opacity: onTap == null ? 0.4 : 1,
      child: Pressable(
        onTap: onTap,
        child: Container(
          height: 50,
          alignment: Alignment.center,
          padding: const EdgeInsets.symmetric(horizontal: 12),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(25),
            color: primary
                ? scheme.primary
                : (dark ? const Color(0x1fffffff) : const Color(0x14000000)),
          ),
          child: IconTheme.merge(
            data: IconThemeData(color: foreground, size: 20),
            child: DefaultTextStyle.merge(
              style: TextStyle(
                color: foreground,
                fontSize: 17,
                fontWeight: FontWeight.w500,
              ),
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              child: FittedBox(fit: BoxFit.scaleDown, child: child),
            ),
          ),
        ),
      ),
    );
  }
}
