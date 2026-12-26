import 'dart:async';

import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../../l10n/l10n.dart';
import '../../../providers/playback_provider.dart';
import '../../widgets/cover_image.dart';

/// Compact outer / cover screen player for HarmonyOS foldable devices
/// (e.g. Huawei Pocket 2, Pocket S, Pura X 1:1 outer screen).
///
/// Replaces the cramped bottom-navigation shell when running on a small
/// cover screen while keeping full playback controls and an option to expand
/// back to the full navigation UI at any time.
class OhosCoverScreen extends StatelessWidget {
  final VoidCallback onExpandFullUi;

  const OhosCoverScreen({super.key, required this.onExpandFullUi});

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final playback = context.watch<PlaybackProvider?>();
    final track = playback?.currentTrack;
    final isPlaying = playback?.isPlaying ?? false;

    return Scaffold(
      backgroundColor: scheme.surface,
      body: SafeArea(
        child: LayoutBuilder(
          builder: (context, constraints) {
            final side = constraints.biggest.shortestSide;
            final compact = side < 300;
            final coverSize = (side * (compact ? 0.34 : 0.42)).clamp(
              72.0,
              156.0,
            );
            return Padding(
              padding: EdgeInsets.symmetric(
                horizontal: compact ? 12 : 16,
                vertical: compact ? 8 : 12,
              ),
              child: Column(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      Text(
                        'Flutify',
                        style: theme.textTheme.labelMedium?.copyWith(
                          color: scheme.onSurfaceVariant,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                      IconButton(
                        visualDensity: VisualDensity.compact,
                        tooltip: context.l10n.navHome,
                        icon: Icon(
                          Icons.open_in_full_rounded,
                          size: 18,
                          color: scheme.onSurfaceVariant,
                        ),
                        onPressed: onExpandFullUi,
                      ),
                    ],
                  ),
                  if (track == null)
                    Expanded(
                      child: Center(
                        child: Column(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Icon(
                              Icons.music_note_rounded,
                              size: 40,
                              color: scheme.onSurfaceVariant,
                            ),
                            const SizedBox(height: 8),
                            Text(
                              context.l10n.lyricsNotPlaying,
                              textAlign: TextAlign.center,
                              style: theme.textTheme.bodyMedium?.copyWith(
                                color: scheme.onSurfaceVariant,
                              ),
                            ),
                          ],
                        ),
                      ),
                    )
                  else
                    Expanded(
                      child: Column(
                        mainAxisAlignment: MainAxisAlignment.center,
                        children: [
                          CoverImage(
                            url: track.coverUrl,
                            size: coverSize,
                            borderRadius: BorderRadius.circular(14),
                          ),
                          SizedBox(height: compact ? 8 : 12),
                          Text(
                            track.name,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            textAlign: TextAlign.center,
                            style:
                                (compact
                                        ? theme.textTheme.titleSmall
                                        : theme.textTheme.titleMedium)
                                    ?.copyWith(fontWeight: FontWeight.w600),
                          ),
                          const SizedBox(height: 2),
                          Text(
                            track.artistNames,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            textAlign: TextAlign.center,
                            style: theme.textTheme.bodySmall?.copyWith(
                              color: scheme.onSurfaceVariant,
                            ),
                          ),
                          if (playback != null) ...[
                            SizedBox(height: compact ? 8 : 10),
                            _CoverProgressBar(playback: playback),
                          ],
                        ],
                      ),
                    ),
                  Row(
                    mainAxisAlignment: MainAxisAlignment.spaceEvenly,
                    children: [
                      IconButton(
                        iconSize: compact ? 24 : 28,
                        icon: const Icon(Icons.skip_previous_rounded),
                        onPressed: playback == null || track == null
                            ? null
                            : () => unawaited(playback.previousTrack()),
                      ),
                      FilledButton(
                        style: FilledButton.styleFrom(
                          shape: const CircleBorder(),
                          padding: EdgeInsets.all(compact ? 10 : 14),
                        ),
                        onPressed: playback == null || track == null
                            ? null
                            : () => unawaited(playback.togglePlayPause()),
                        child: Icon(
                          isPlaying
                              ? Icons.pause_rounded
                              : Icons.play_arrow_rounded,
                          size: compact ? 24 : 28,
                        ),
                      ),
                      IconButton(
                        iconSize: compact ? 24 : 28,
                        icon: const Icon(Icons.skip_next_rounded),
                        onPressed: playback == null || track == null
                            ? null
                            : () => unawaited(playback.nextTrack()),
                      ),
                    ],
                  ),
                ],
              ),
            );
          },
        ),
      ),
    );
  }
}

class _CoverProgressBar extends StatelessWidget {
  final PlaybackProvider playback;

  const _CoverProgressBar({required this.playback});

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final totalMs = playback.duration.inMilliseconds;
    return ValueListenableBuilder<Duration>(
      valueListenable: playback.positionNotifier,
      builder: (context, pos, _) {
        final ratio = totalMs > 0
            ? (pos.inMilliseconds / totalMs).clamp(0.0, 1.0)
            : 0.0;
        return ClipRRect(
          borderRadius: BorderRadius.circular(2),
          child: LinearProgressIndicator(
            value: ratio,
            minHeight: 3,
            backgroundColor: scheme.surfaceContainerHighest,
          ),
        );
      },
    );
  }
}
