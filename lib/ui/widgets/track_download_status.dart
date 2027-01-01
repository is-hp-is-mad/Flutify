import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../l10n/l10n.dart';
import '../../models/track.dart';
import '../../providers/download_provider.dart';

class TrackDownloadStatus extends StatelessWidget {
  const TrackDownloadStatus({super.key, required this.track, this.endGap = 0});

  final SpotifyTrack track;
  final double endGap;
  static const width = 24.0;

  @override
  Widget build(BuildContext context) {
    final value = context.select<DownloadProvider?, double?>(
      (d) => d?.status(track),
    );
    if (value == null) return const SizedBox.shrink();
    final colors = Theme.of(context).colorScheme;
    final label = value == 1
        ? context.l10n.songDownloaded
        : '${context.l10n.songDownloading} ${(value * 100).round()}%';
    final indicator = Tooltip(
      message: label,
      child: SizedBox.square(
        dimension: width,
        child: Center(
          child: value == 1
              ? Container(
                  width: 16,
                  height: 16,
                  decoration: BoxDecoration(
                    shape: BoxShape.circle,
                    color: colors.onSurface.withValues(alpha: 0.46),
                  ),
                  child: Icon(
                    Icons.arrow_downward_rounded,
                    size: 13,
                    color: colors.surface,
                  ),
                )
              : SizedBox.square(
                  dimension: 16,
                  child: CircularProgressIndicator(
                    value: value,
                    strokeWidth: 3.4,
                    strokeCap: StrokeCap.round,
                    color: colors.onSurface,
                    backgroundColor: colors.onSurface.withValues(alpha: 0.22),
                  ),
                ),
        ),
      ),
    );
    if (endGap == 0) return indicator;
    return Padding(
      padding: EdgeInsets.only(right: endGap),
      child: indicator,
    );
  }
}
