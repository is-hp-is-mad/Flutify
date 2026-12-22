import 'package:flutter/material.dart';

import '../../../../theme/flutify_tokens.dart';
import '../../../widgets/app_switch.dart';
import 'settings_menu_field.dart';

/// An iOS Settings-style group: a small grey group title + a rounded card, with
/// hairline dividers between rows. No group title is drawn when [title] is
/// empty.
class SettingsSection extends StatelessWidget {
  final String title;
  final List<Widget> children;

  /// Small grey note below the card (the iOS group footer).
  final String? footer;

  const SettingsSection({
    super.key,
    required this.title,
    required this.children,
    this.footer,
  });

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colorScheme = theme.colorScheme;
    return Padding(
      padding: const EdgeInsets.only(bottom: 24),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          // With an empty title only the card is drawn (each onboarding page
          // has its own large title)
          if (title.isNotEmpty)
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
              child: Text(
                title,
                // miuix_preference_category: small light 13sp text
                style: context.tokens.hyperMaterial
                    ? theme.textTheme.bodySmall?.copyWith(
                        color: colorScheme.onSurfaceVariant,
                        fontSize: 13,
                      )
                    : theme.textTheme.labelLarge?.copyWith(
                        color: colorScheme.onSurfaceVariant,
                        fontWeight: FontWeight.w600,
                      ),
              ),
            ),
          Material(
            color: colorScheme.surfaceContainerHigh,
            borderRadius: context.tokens.radius(16),
            clipBehavior: Clip.antiAlias,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                for (var i = 0; i < children.length; i++) ...[
                  // miuix groups have no dividers
                  if (i > 0 && !context.tokens.hyperMaterial)
                    Divider(
                      height: 1,
                      thickness: 0.5,
                      indent: 16,
                      color: colorScheme.outlineVariant.withValues(alpha: 0.6),
                    ),
                  children[i],
                ],
              ],
            ),
          ),
          if (footer != null)
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 8, 16, 0),
              child: Text(
                footer!,
                style: theme.textTheme.bodySmall?.copyWith(
                  color: colorScheme.onSurfaceVariant,
                ),
              ),
            ),
        ],
      ),
    );
  }
}

/// A row in a group: optional icon + title + optional description + control on
/// the right.
///
/// Under soft glass, when [below] / [trailing] is a [SettingsMenuField], the
/// dropdown is always placed on the right and the whole row is tappable.
///
/// [below] is for wider controls (e.g. a segmented picker): when the row is
/// narrower than [wideBreakpoint] (phones) it spans the full row below the
/// title; when wider (desktop) it moves to the right, limited to
/// [_wideControlMaxWidth], as in macOS System Settings.
class SettingsTile extends StatelessWidget {
  final String title;
  final String? subtitle;
  final Widget? leading;
  final Widget? trailing;
  final Widget? below;
  final VoidCallback? onTap;

  const SettingsTile({
    super.key,
    required this.title,
    this.subtitle,
    this.leading,
    this.trailing,
    this.below,
    this.onTap,
  });

  static const double wideBreakpoint = 460;
  static const double _wideControlMaxWidth = 300;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final heading = Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          title,
          style: theme.textTheme.bodyLarge?.copyWith(
            fontWeight: FontWeight.w600,
          ),
        ),
        if (subtitle != null) ...[
          const SizedBox(height: 2),
          Text(
            subtitle!,
            style: theme.textTheme.bodySmall?.copyWith(
              color: theme.colorScheme.onSurfaceVariant,
            ),
          ),
        ],
      ],
    );

    Widget row(Widget? side) => Row(
      children: [
        if (leading != null) ...[leading!, const SizedBox(width: 14)],
        Expanded(child: heading),
        if (side != null) ...[const SizedBox(width: 12), side],
      ],
    );

    // Soft-glass dropdowns: as in HyperOS settings, always placed to the right
    // of the title regardless of width (grey current value ⇕), and tapping
    // anywhere on the row opens the menu
    final menu = context.tokens.hyperMaterial
        ? (below is SettingsMenuField
              ? below
              : trailing is SettingsMenuField
              ? trailing
              : null)
        : null;
    if (menu != null) {
      final link = SettingsMenuRowLink();
      return InkWell(
        mouseCursor: SystemMouseCursors.click,
        // Screen readers go through the dropdown's own button rather than
        // announcing a second tappable row
        excludeFromSemantics: true,
        onTap: () => link.open?.call(),
        borderRadius: context.tokens.radius(16),
        child: ConstrainedBox(
          constraints: const BoxConstraints(minHeight: 56),
          child: Padding(
            padding: const EdgeInsets.fromLTRB(16, 12, 12, 12),
            child: LayoutBuilder(
              builder: (context, constraints) => row(
                ConstrainedBox(
                  constraints: BoxConstraints(
                    maxWidth: constraints.maxWidth * 0.45,
                  ),
                  child: SettingsMenuRowScope(link: link, child: menu),
                ),
              ),
            ),
          ),
        ),
      );
    }

    final Widget body = below == null
        ? row(trailing)
        : LayoutBuilder(
            builder: (context, constraints) {
              if (constraints.maxWidth >= wideBreakpoint) {
                final width = (constraints.maxWidth * 0.55).clamp(
                  0.0,
                  _wideControlMaxWidth,
                );
                return row(SizedBox(width: width, child: below));
              }
              return Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [row(trailing), const SizedBox(height: 10), below!],
              );
            },
          );

    final content = ConstrainedBox(
      constraints: const BoxConstraints(minHeight: 56),
      child: Padding(
        padding: const EdgeInsets.fromLTRB(16, 12, 12, 12),
        child: body,
      ),
    );
    if (onTap == null) return content;
    return InkWell(
      mouseCursor: SystemMouseCursors.click,
      onTap: onTap,
      borderRadius: context.tokens.radius(16),
      child: content,
    );
  }
}

/// Switch row: the whole row is tappable.
class SettingsSwitchTile extends StatelessWidget {
  final String title;
  final String? subtitle;
  final bool value;
  final ValueChanged<bool> onChanged;

  const SettingsSwitchTile({
    super.key,
    required this.title,
    this.subtitle,
    required this.value,
    required this.onChanged,
  });

  @override
  Widget build(BuildContext context) {
    return MergeSemantics(
      child: SettingsTile(
        title: title,
        subtitle: subtitle,
        onTap: () => onChanged(!value),
        trailing: Semantics(
          toggled: value,
          child: AppSwitch(value: value, onChanged: onChanged),
        ),
      ),
    );
  }
}
