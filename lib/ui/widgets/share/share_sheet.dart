import 'package:flutter/material.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../../core/utils/frame_stats.dart';
import '../../../l10n/l10n.dart';
import '../../../models/share_target.dart';
import '../../../theme/flutify_tokens.dart';
import '../../shell/shell_breakpoints.dart';
import '../app_modal.dart';
import '../cover_image.dart';
import 'embed_code_panel.dart';
import 'share_action_tile.dart';

/// Share sheet, shared by tracks / albums / playlists / artists.
///
/// - Desktop: a centered dialog (at most [maxWidth] wide);
/// - Mobile: a bottom sheet that can be dragged to dismiss.
/// Contents: header (cover + title + type) → quick actions (copy link / copy
/// URI / open on web) → embed code.
/// All feedback happens in place inside the sheet; no more SnackBars.
class ShareSheet extends StatelessWidget {
  final ShareTarget target;

  /// Shows a close button in the top-right corner of the desktop dialog.
  final bool showClose;

  const ShareSheet({super.key, required this.target, this.showClose = false});

  /// Max dialog width.
  static const double maxWidth = 520;

  static Future<void> show(BuildContext context, ShareTarget target) {
    FrameStats.watch('分享面板');
    if (ShellBreakpoints.isDesktop(MediaQuery.sizeOf(context).width)) {
      final tokens = context.tokens;
      return showAppDialog<void>(
        context: context,
        useRootNavigator: true,
        builder: (dialogContext) => AppDialog(
          backgroundColor: Theme.of(
            dialogContext,
          ).colorScheme.surfaceContainerHigh,
          borderRadius: tokens.radius(28),
          insetPadding: const EdgeInsets.all(24),
          child: SizedBox(
            width: maxWidth,
            child: ShareSheet(target: target, showClose: true),
          ),
        ),
      );
    }
    return showAppBottomSheet<void>(
      context: context,
      useRootNavigator: true,
      isScrollControlled: true,
      useSafeArea: true,
      showDragHandle: true,
      builder: (_) => ShareSheet(target: target),
    );
  }

  /// Opens the web link in the system browser; on failure returns the link
  /// text so the card falls back to copying it.
  Future<String?> _openWeb() async {
    final ok = await launchUrl(
      Uri.parse(target.webUrl),
      mode: LaunchMode.externalApplication,
    ).catchError((_) => false);
    return ok ? null : target.webUrl;
  }

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    // The bottom sheet already has a drag handle at the top; the desktop
    // dialog needs its own top padding
    final top = showClose ? 24.0 : 0.0;
    final maxHeight = MediaQuery.sizeOf(context).height * 0.9;

    return ConstrainedBox(
      constraints: BoxConstraints(maxHeight: maxHeight),
      child: SafeArea(
        top: false,
        child: SingleChildScrollView(
          padding: EdgeInsets.fromLTRB(20, top, 20, 20),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              _ShareHeader(target: target, showClose: showClose),
              const SizedBox(height: 20),
              Row(
                children: [
                  Expanded(
                    child: ShareActionTile(
                      icon: Icons.link_rounded,
                      label: l10n.shareCopyLink,
                      copyText: target.webUrl,
                    ),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: ShareActionTile(
                      icon: Icons.tag_rounded,
                      label: l10n.shareCopyUri,
                      copyText: target.uri,
                    ),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: ShareActionTile(
                      icon: Icons.open_in_new_rounded,
                      label: l10n.shareOpenWeb,
                      onTap: _openWeb,
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 24),
              EmbedCodePanel(target: target),
            ],
          ),
        ),
      ),
    );
  }
}

/// Header: cover (round for artists) + title + "type · subtitle", with a
/// close button on the right on desktop.
class _ShareHeader extends StatelessWidget {
  final ShareTarget target;
  final bool showClose;

  const _ShareHeader({required this.target, required this.showClose});

  String _kindLabel(BuildContext context) {
    final l10n = context.l10n;
    return switch (target.kind) {
      ShareKind.track => l10n.typeTrack,
      ShareKind.album => l10n.typeAlbum,
      ShareKind.playlist => l10n.typePlaylist,
      ShareKind.artist => l10n.typeArtist,
    };
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final tokens = context.tokens;
    final isArtist = target.kind == ShareKind.artist;
    final kind = _kindLabel(context);
    final meta = target.subtitle.isEmpty
        ? kind
        : context.l10n.subtitleJoin(kind, target.subtitle);

    return Row(
      children: [
        CoverImage(
          url: target.imageUrl,
          size: 60,
          circular: isArtist,
          borderRadius: tokens.radius(12),
          placeholderIcon: isArtist
              ? Icons.person_rounded
              : Icons.music_note_rounded,
        ),
        const SizedBox(width: 14),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                target.title,
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
                style: theme.textTheme.titleMedium?.copyWith(
                  fontWeight: FontWeight.w600,
                ),
              ),
              const SizedBox(height: 2),
              Text(
                meta,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: theme.textTheme.bodySmall?.copyWith(
                  color: theme.colorScheme.onSurfaceVariant,
                ),
              ),
            ],
          ),
        ),
        if (showClose)
          IconButton(
            tooltip: MaterialLocalizations.of(context).closeButtonTooltip,
            onPressed: () => Navigator.of(context).pop(),
            icon: const Icon(Icons.close_rounded),
          ),
      ],
    );
  }
}
