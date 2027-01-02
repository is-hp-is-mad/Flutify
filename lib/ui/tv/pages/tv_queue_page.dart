import 'dart:async';

import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../../l10n/l10n.dart';
import '../../../models/track.dart';
import '../../../providers/playback_provider.dart';
import '../tv_actions.dart';
import '../tv_collection.dart';
import '../tv_controls.dart';
import '../tv_menu.dart';

/// What plays next: what was added by hand first, then the rest of the list.
/// OK goes to a song, held down it opens what else can be done with it.
class TvQueuePage extends StatelessWidget {
  const TvQueuePage({super.key});

  static Future<void> open(BuildContext context) => Navigator.of(
    context,
    rootNavigator: true,
  ).push(MaterialPageRoute<void>(builder: (_) => const TvQueuePage()));

  Future<void> _menu(
    BuildContext context,
    SpotifyTrack track,
    int index, {
    required bool byHand,
    required int length,
  }) => TvActions.trackMenu(
    context,
    track,
    extra: [
      TvMenuItem(
        'remove',
        context.l10n.commonRemove,
        icon: Icons.remove_circle_outline_rounded,
      ),
      if (index > 0) ...[
        TvMenuItem(
          'first',
          context.l10n.tvMoveFirst,
          icon: Icons.vertical_align_top_rounded,
        ),
        TvMenuItem(
          'up',
          context.l10n.tvMoveUp,
          icon: Icons.arrow_upward_rounded,
        ),
      ],
      if (index < length - 1)
        TvMenuItem(
          'down',
          context.l10n.tvMoveDown,
          icon: Icons.arrow_downward_rounded,
        ),
    ],
    onExtra: (action) {
      final playback = context.read<PlaybackProvider>();
      // While the menu was open the list may have moved on
      final list = byHand ? playback.userQueue : playback.upNext;
      if (index >= list.length || list[index].track.uri != track.uri) return;
      void move(int to) => byHand
          ? playback.reorderUserQueue(index, to)
          : playback.reorderUpNext(index, to);
      switch (action) {
        case 'remove':
          byHand
              ? playback.removeFromUserQueue(index)
              : playback.removeFromUpNext(index);
        case 'first':
          move(0);
        case 'up':
          move(index - 1);
        case 'down':
          move(index + 1);
      }
    },
  );

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final playback = context.watch<PlaybackProvider>();
    final byHand = playback.userQueue;
    final next = playback.upNext;
    final current = playback.currentTrack;
    final from = playback.playbackContext.name;
    bool isByHand(int i) => i < byHand.length;
    SpotifyTrack trackAt(int i) =>
        (isByHand(i) ? byHand[i] : next[i - byHand.length]).track;
    return TvCollection(
      imageUrl: current?.coverUrl ?? '',
      kind: l10n.queueTitle,
      title: current?.name ?? l10n.playerNothingPlayingTitle,
      details: [
        current?.artistNames ?? '',
        from.isEmpty ? '' : l10n.queueNextFrom(from),
      ],
      listFirst: true,
      buttons: [
        if (byHand.isNotEmpty)
          TvButton(
            icon: Icons.clear_all_rounded,
            label: l10n.queueClear,
            onPressed: playback.clearUserQueue,
          ),
        TvButton(
          icon: Icons.shuffle_rounded,
          label: playback.shuffle
              ? l10n.playerShuffleOff
              : l10n.playerShuffleOn,
          active: playback.shuffle,
          onPressed: () => unawaited(playback.toggleShuffle()),
        ),
      ],
      placeholder: TvMessage(
        icon: Icons.queue_music_rounded,
        title: l10n.queueEmpty,
      ),
      hint: l10n.tvHoldForMore,
      count: byHand.length + next.length,
      builder: (context, i, selected) => TvTrackRow(
        track: trackAt(i),
        index: i + 1,
        selected: selected,
        subtitle: isByHand(i)
            ? l10n.subtitleJoin(l10n.queueNextInQueue, trackAt(i).artistNames)
            : null,
      ),
      onOk: (i) => unawaited(
        isByHand(i)
            ? playback.playFromUserQueue(i)
            : playback.playFromUpNext(i - byHand.length),
      ),
      onMenu: (i) => unawaited(
        _menu(
          context,
          trackAt(i),
          isByHand(i) ? i : i - byHand.length,
          byHand: isByHand(i),
          length: isByHand(i) ? byHand.length : next.length,
        ),
      ),
    );
  }
}
