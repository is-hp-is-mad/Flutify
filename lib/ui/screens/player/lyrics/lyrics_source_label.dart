import 'package:flutter/material.dart';

import '../../../../l10n/l10n.dart';
import '../../../../models/lyrics.dart';

/// The small "Lyrics source" caption at the bottom of the lyrics page.
///
/// It lives in the same scroll subtree as the lyric list, and its position is
/// laid out by the lyrics page; this widget only handles changes to the text
/// itself: when the original and the translation come from the same source they
/// are merged into one line, otherwise split into two, and switching
/// cross-fades along the given curve with the same duration / curve as the
/// line-change scroll, so the wrap between two lyric lines and this caption
/// appear to move as one block.
class LyricsSourceLabel extends StatelessWidget {
  /// The one or two source lines to show (original first, translation second).
  final List<String> lines;
  final double fontSize;
  final Duration duration;
  final Curve curve;
  final bool centered;

  const LyricsSourceLabel({
    super.key,
    required this.lines,
    required this.fontSize,
    required this.duration,
    required this.curve,
    this.centered = false,
  });

  /// Source text for the original lyrics; returns null when [provider] is null
  /// (not resolved yet).
  static String? textOf(BuildContext context, LyricsProvider? provider) {
    final l10n = context.l10n;
    return switch (provider) {
      LyricsProvider.lrclib => l10n.lyricsFromLrclib,
      LyricsProvider.qqMusic => l10n.lyricsFromQqMusic,
      LyricsProvider.netease => l10n.lyricsFromNetease,
      LyricsProvider.amllTtml => l10n.lyricsFromAmllTtml,
      _ => null,
    };
  }

  /// Source text for the translation.
  ///
  /// Spotify's own translations share the original's source (a translation
  /// track in the same lyrics record), so they reuse the original's text;
  /// everything else is labeled by where the translation actually came from;
  /// inferring the translation's label from the original's source alone would
  /// be wrong.
  static String? translationOf(BuildContext context, LyricsProvider? provider) {
    final l10n = context.l10n;
    return switch (provider) {
      LyricsProvider.qqMusic => l10n.lyricsTranslationFromQqMusic,
      LyricsProvider.netease => l10n.lyricsTranslationFromNetease,
      LyricsProvider.amllTtml => l10n.lyricsTranslationFromAmllTtml,
      LyricsProvider.spotify => l10n.lyricsFromSpotify,
      _ => null,
    };
  }

  @override
  Widget build(BuildContext context) {
    final key = ValueKey<String>(lines.join('\u0000'));
    final align = centered ? Alignment.topCenter : Alignment.topLeft;
    return Padding(
      padding: const EdgeInsets.only(top: 28),
      child: AnimatedSwitcher(
        duration: duration,
        switchInCurve: curve,
        switchOutCurve: curve,
        layoutBuilder: (currentChild, previousChildren) => Stack(
          alignment: align,
          children: <Widget>[...previousChildren, ?currentChild],
        ),
        child: key.value.isEmpty
            ? const SizedBox.shrink(key: ValueKey<String>(''))
            : SizedBox(
                key: key,
                width: double.infinity,
                child: Column(
                  crossAxisAlignment: centered
                      ? CrossAxisAlignment.center
                      : CrossAxisAlignment.start,
                  children: [
                    for (final line in lines)
                      Text(
                        line,
                        textAlign: centered
                            ? TextAlign.center
                            : TextAlign.start,
                        style: TextStyle(
                          color: Colors.white54,
                          fontSize: fontSize,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                  ],
                ),
              ),
      ),
    );
  }
}
