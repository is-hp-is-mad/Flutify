import 'package:flutter/material.dart';

import '../../../../l10n/l10n.dart';
import '../../../widgets/app_button.dart';

/// Home section header row: [leading] (artist avatar) + title / subtitle +
/// "Show all" on the right.
///
/// The title takes at most two lines and the subtitle one; both truncate on
/// narrow screens and at large font sizes without squeezing "Show all".
class HomeSectionHeader extends StatelessWidget {
  final String title;
  final String subtitle;
  final Widget? leading;
  final VoidCallback? onShowAll;

  const HomeSectionHeader({
    super.key,
    required this.title,
    this.subtitle = '',
    this.leading,
    this.onShowAll,
  });

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colorScheme = theme.colorScheme;

    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 20, 8, 8),
      child: Row(
        children: [
          if (leading != null) ...[leading!, const SizedBox(width: 12)],
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(
                  context.l10n.homeSectionTitle(title),
                  style: theme.textTheme.titleLarge?.copyWith(
                    fontWeight: FontWeight.w600,
                    color: colorScheme.onSurface,
                  ),
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                ),
                if (subtitle.isNotEmpty) ...[
                  const SizedBox(height: 2),
                  Text(
                    subtitle,
                    style: theme.textTheme.bodySmall?.copyWith(
                      color: colorScheme.onSurfaceVariant,
                    ),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                ],
              ],
            ),
          ),
          if (onShowAll != null)
            AppButton.text(
              onPressed: onShowAll,
              child: Text(
                context.l10n.commonShowAll,
                style: TextStyle(
                  color: colorScheme.onSurfaceVariant,
                  fontWeight: FontWeight.w500,
                  fontSize: 13,
                ),
              ),
            ),
        ],
      ),
    );
  }
}
