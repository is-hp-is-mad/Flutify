import 'package:flutter/material.dart';

import '../../../l10n/l10n.dart';
import '../../../models/share_target.dart';
import 'share_sheet.dart';

/// Share button in a detail page's action row; takes no space when the
/// content has no public link (local playlists, liked songs).
class ShareButton extends StatelessWidget {
  final ShareTarget target;

  const ShareButton({super.key, required this.target});

  @override
  Widget build(BuildContext context) {
    if (!target.isShareable) return const SizedBox.shrink();
    return IconButton(
      tooltip: context.l10n.commonShare,
      icon: const Icon(Icons.ios_share_rounded, size: 26),
      onPressed: () => ShareSheet.show(context, target),
    );
  }
}
