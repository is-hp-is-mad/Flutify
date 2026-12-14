import 'package:flutter/material.dart';

import '../../../l10n/l10n.dart';
import '../../../theme/flutify_tokens.dart';
import 'copied_flash.dart';

/// Quick action card in the share sheet (copy link / copy URI / open on web).
///
/// MD3E style: tonal container + icon badge; on a successful copy the badge
/// morphs from a circle to a rounded square, the icon becomes a check mark,
/// the label becomes `已复制`, and the card background picks up the accent
/// color.
class ShareActionTile extends StatefulWidget {
  final IconData icon;
  final String label;

  /// Text to copy on tap; when null only [onTap] runs (e.g. "open on web").
  final String? copyText;

  /// Custom action; when it returns non-null text, that text is copied and
  /// `已复制` is shown (e.g. opening the browser failed and it falls back to
  /// copying the link).
  final Future<String?> Function()? onTap;

  const ShareActionTile({
    super.key,
    required this.icon,
    required this.label,
    this.copyText,
    this.onTap,
  });

  @override
  State<ShareActionTile> createState() => _ShareActionTileState();
}

class _ShareActionTileState extends State<ShareActionTile> with CopiedFlash {
  /// Side length of the icon badge.
  static const double _badge = 44;

  Future<void> _handleTap() async {
    final text = widget.copyText;
    if (text != null) {
      await copyAndFlash(text);
      return;
    }
    final fallback = await widget.onTap?.call();
    if (fallback != null && mounted) await copyAndFlash(fallback);
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colorScheme = theme.colorScheme;
    final tokens = context.tokens;
    final duration = context.motion(const Duration(milliseconds: 260));
    final accent = tokens.accent;

    return Semantics(
      button: true,
      label: widget.label,
      child: AnimatedContainer(
        duration: duration,
        curve: Curves.easeOutCubic,
        decoration: BoxDecoration(
          color: copied
              ? Color.alphaBlend(
                  accent.withAlpha(40),
                  colorScheme.surfaceContainerHighest,
                )
              : colorScheme.surfaceContainerHighest,
          borderRadius: tokens.radius(20),
        ),
        child: Material(
          type: MaterialType.transparency,
          child: InkWell(
            borderRadius: tokens.radius(20),
            mouseCursor: widget.copyText != null || widget.onTap != null
                ? SystemMouseCursors.click
                : MouseCursor.defer,
            onTap: _handleTap,
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 14),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  AnimatedContainer(
                    duration: duration,
                    curve: Curves.easeOutBack,
                    width: _badge,
                    height: _badge,
                    decoration: BoxDecoration(
                      color: copied ? accent : accent.withAlpha(36),
                      // Circle → rounded square: MD3E shape-morph feedback
                      borderRadius: BorderRadius.circular(
                        copied ? tokens.corner(14) : _badge / 2,
                      ),
                    ),
                    child: AnimatedSwitcher(
                      duration: duration,
                      transitionBuilder: (child, anim) =>
                          ScaleTransition(scale: anim, child: child),
                      child: Icon(
                        copied ? Icons.check_rounded : widget.icon,
                        key: ValueKey(copied),
                        size: 22,
                        color: copied ? tokens.onAccent : accent,
                      ),
                    ),
                  ),
                  const SizedBox(height: 10),
                  AnimatedSwitcher(
                    duration: duration,
                    child: Text(
                      copied ? context.l10n.shareCopied : widget.label,
                      key: ValueKey(copied),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      textAlign: TextAlign.center,
                      style: theme.textTheme.labelLarge?.copyWith(
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}
