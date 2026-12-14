import 'package:flutter/material.dart';

import '../../l10n/l10n.dart';
import '../../theme/flutify_tokens.dart';
import '../shell/shell_layout_controller.dart';
import 'cover_image.dart';
import 'hover_builder.dart';

/// The cover on the left of the player bar (shared by the local and remote
/// player bars), matching the official desktop app:
///
/// - In the three-column layout: tap opens / closes the right panel's "Now
///   Playing"; when the right panel is hidden, hovering shows an expand arrow
///   in the top-right corner;
/// - Without a layout ([layout] is null, i.e. the phone layout): runs
///   [onOpenFallback] (the full-screen player).
class PlayerBarCover extends StatelessWidget {
  static const double size = 56;

  final String url;
  final ShellLayoutController? layout;
  final VoidCallback? onOpenFallback;

  const PlayerBarCover({
    super.key,
    required this.url,
    required this.layout,
    this.onOpenFallback,
  });

  @override
  Widget build(BuildContext context) {
    final layout = this.layout;
    final canExpand = layout != null && !layout.playbackStatusVisible;
    final onTap = layout != null ? layout.togglePlaybackStatus : onOpenFallback;
    final radius = BorderRadius.circular(8);

    final cover = HoverBuilder(
      cursor: onTap != null ? SystemMouseCursors.click : MouseCursor.defer,
      builder: (context, hovered) => Stack(
        children: [
          CoverImage(url: url, size: size, borderRadius: radius),
          if (canExpand)
            Positioned(
              top: 4,
              right: 4,
              child: AnimatedOpacity(
                opacity: hovered ? 1 : 0,
                duration: context.motion(const Duration(milliseconds: 140)),
                child: const _ExpandBadge(),
              ),
            ),
        ],
      ),
    );

    if (onTap == null) return cover;
    return Tooltip(
      message: layout != null
          ? context.l10n.shellPlaybackStatus
          : context.l10n.openNowPlaying,
      child: InkWell(
        borderRadius: radius,
        mouseCursor: SystemMouseCursors.click,
        onTap: onTap,
        child: cover,
      ),
    );
  }
}

/// Expand arrow in the cover's top-right corner: translucent dark circle +
/// white up arrow.
class _ExpandBadge extends StatelessWidget {
  const _ExpandBadge();

  @override
  Widget build(BuildContext context) {
    return Container(
      width: 22,
      height: 22,
      decoration: BoxDecoration(
        color: Colors.black.withAlpha(170),
        shape: BoxShape.circle,
      ),
      child: const Icon(
        Icons.keyboard_arrow_up_rounded,
        size: 18,
        color: Colors.white,
      ),
    );
  }
}
