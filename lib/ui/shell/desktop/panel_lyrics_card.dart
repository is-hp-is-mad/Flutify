import 'package:flutter/material.dart';
import 'package:hyper_glass/hyper_glass.dart';
import 'package:provider/provider.dart';

import '../../../l10n/l10n.dart';
import '../../../models/track.dart';
import '../../../theme/flutify_tokens.dart';
import '../../screens/player/immersive_lyrics_screen.dart';
import '../../screens/player/lyrics/glass_icon_button.dart';
import '../../screens/player/lyrics/lyrics_backdrop.dart';
import '../../screens/player/lyrics/lyrics_translation_controls.dart';
import '../../screens/player/lyrics/lyrics_view.dart';
import '../../screens/player/super_screen_page.dart';
import '../../widgets/cover_image.dart';
import '../../widgets/marquee_text.dart';
import '../shell_layout_controller.dart';

/// Lyrics card in the right panel's "Now playing" view: the same glass look as
/// full-screen lyrics (flowing cover background + white focused lyrics).
///
/// - Inline ([expanded] false): fixed height, between the track title and
///   "About the artist", labeled "Lyrics" at the top left;
/// - Expanded ([expanded] true): fills the whole panel, and the top left shows
///   a small cover + track title / artist instead, so it's clear what's
///   playing.
///
/// Glass buttons at the top right, in this order: translation, expand /
/// collapse (toggles [ShellLayoutController.lyricsExpanded]), super lyrics
/// (where available) and immersive lyrics.
class PanelLyricsCard extends StatelessWidget {
  final SpotifyTrack track;
  final bool remote;
  final bool expanded;

  const PanelLyricsCard({
    super.key,
    required this.track,
    required this.remote,
    required this.expanded,
  });

  /// Height of the top button strip: lyrics scroll from below it so the first
  /// line isn't covered by the buttons.
  static const double _barHeight = 56;

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final layout = context.read<ShellLayoutController>();

    return LyricsTranslationScope(
      key: ValueKey((track.id, remote)),
      child: ClipRRect(
        borderRadius: BorderRadius.circular(28),
        child: BackdropGroup(
          child: _withBackdrop(
            context,
            LyricsBackdrop(imageUrl: track.coverUrl),
            Stack(
              fit: StackFit.expand,
              children: [
                LyricsView(
                  key: ValueKey((track.id, remote)),
                  track: track,
                  remote: remote,
                  topInset: _barHeight + (expanded ? 8 : 0),
                  bottomInset: 16,
                  // The same Apple style as full-screen lyrics (focus blur,
                  // line-by-line scrolling, small translation text), just with
                  // smaller font size and spacing for the right panel width.
                  appleMusicStyle: true,
                  appleFontSize: expanded ? 28 : 24,
                  applePadding: 22,
                ),
                // Darken the top so the buttons and title stay readable on any
                // cover color.
                const Positioned(
                  left: 0,
                  right: 0,
                  top: 0,
                  height: _barHeight + 16,
                  child: IgnorePointer(
                    child: DecoratedBox(
                      decoration: BoxDecoration(
                        gradient: LinearGradient(
                          begin: Alignment.topCenter,
                          end: Alignment.bottomCenter,
                          colors: [Color(0x66000000), Color(0x00000000)],
                        ),
                      ),
                    ),
                  ),
                ),
                Positioned(
                  left: 14,
                  right: 10,
                  top: 10,
                  height: 36,
                  child: Row(
                    children: [
                      Expanded(
                        child: expanded
                            ? _TrackLabel(track: track)
                            : _CardLabel(text: l10n.lyricsTitle),
                      ),
                      const LyricsTranslationButton(),
                      const SizedBox(width: 8),
                      GlassIconButton(
                        icon: expanded
                            ? Icons.close_fullscreen_rounded
                            : Icons.open_in_full_rounded,
                        tooltip: expanded
                            ? l10n.lyricsCollapse
                            : l10n.lyricsExpand,
                        size: 36,
                        onPressed: layout.toggleLyricsExpanded,
                      ),
                      if (SuperScreenPage.available(context)) ...[
                        const SizedBox(width: 8),
                        GlassIconButton(
                          icon: Icons.tv_rounded,
                          selected: SuperScreenPage.isElsewhere(context)
                              ? true
                              : null,
                          tooltip: SuperScreenPage.isElsewhere(context)
                              ? l10n.superScreenStop
                              : l10n.superScreenOpen,
                          size: 36,
                          onPressed: () => SuperScreenPage.open(context),
                        ),
                      ],
                      const SizedBox(width: 8),
                      GlassIconButton(
                        icon: Icons.fullscreen_rounded,
                        tooltip: l10n.lyricsImmersive,
                        size: 36,
                        onPressed: () => ImmersiveLyricsScreen.open(context),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// The "Lyrics" label at the top left in the inline state.
class _CardLabel extends StatelessWidget {
  final String text;

  const _CardLabel({required this.text});

  @override
  Widget build(BuildContext context) {
    return Align(
      alignment: Alignment.centerLeft,
      child: Text(
        text,
        style: Theme.of(context).textTheme.titleSmall?.copyWith(
          color: Colors.white,
          fontWeight: FontWeight.w600,
        ),
      ),
    );
  }
}

/// Top left in the expanded state: small cover + track title / artist (white
/// text).
class _TrackLabel extends StatelessWidget {
  final SpotifyTrack track;

  const _TrackLabel({required this.track});

  @override
  Widget build(BuildContext context) {
    final textTheme = Theme.of(context).textTheme;
    return Row(
      children: [
        CoverImage(
          url: track.coverUrl,
          size: 34,
          borderRadius: BorderRadius.circular(8),
        ),
        const SizedBox(width: 10),
        Expanded(
          child: Column(
            mainAxisAlignment: MainAxisAlignment.center,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              MarqueeText(
                text: track.name,
                style: textTheme.labelLarge?.copyWith(
                  color: Colors.white,
                  fontWeight: FontWeight.w600,
                  height: 1.2,
                ),
              ),
              Text(
                track.artistNames,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: textTheme.labelSmall?.copyWith(
                  color: Colors.white.withAlpha(190),
                  height: 1.2,
                ),
              ),
            ],
          ),
        ),
        const SizedBox(width: 8),
      ],
    );
  }
}

/// With the "soft glass" material, uses the lyrics background as the sampling
/// source of a [HyperGlassScene] so the top-right glass buttons are drawn as
/// real soft glass (same as full-screen lyrics); otherwise keeps the plain
/// background + content stack.
Widget _withBackdrop(BuildContext context, Widget backdrop, Widget content) {
  final tokens = context.tokens;
  if (tokens.hyperMaterial && !tokens.powerSaving) {
    return HyperGlassScene(
      background: backdrop,
      captureScale: 0.25,
      child: content,
    );
  }
  return Stack(fit: StackFit.expand, children: [backdrop, content]);
}
