import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../../core/utils/byte_size.dart';
import '../../../core/utils/pinyin_sort.dart';
import '../../../l10n/l10n.dart';
import '../../../models/playback_context.dart';
import '../../../providers/download_provider.dart';
import '../../../providers/playback_provider.dart';
import '../../widgets/app_button.dart';
import '../../widgets/cover_image.dart';
import '../../widgets/empty_state.dart';
import '../../widgets/flutify_dialog.dart';
import '../../widgets/menu/desktop_menu.dart';
import '../../widgets/toast/app_toast.dart';
import '../../widgets/track_download_status.dart';
import '../../widgets/track_swipe_actions.dart';

enum _Order { recent, title, artist, duration }

class DownloadedSongsScreen extends StatefulWidget {
  const DownloadedSongsScreen({super.key});

  @override
  State<DownloadedSongsScreen> createState() => _DownloadedSongsScreenState();
}

class _DownloadedSongsScreenState extends State<DownloadedSongsScreen> {
  final _search = TextEditingController();
  bool _searching = false;
  bool _selecting = false;
  bool _removing = false;
  final Set<String> _selected = {};

  @override
  void initState() {
    super.initState();
    context.read<DownloadProvider>().refresh();
  }

  @override
  void dispose() {
    _search.dispose();
    super.dispose();
  }

  void _finish() => setState(() {
    _selecting = false;
    _selected.clear();
  });

  void _toggle(String id) {
    if (!_selecting) FocusScope.of(context).unfocus();
    setState(() {
      _selecting = true;
      if (!_selected.add(id)) _selected.remove(id);
    });
  }

  Future<void> _remove(List<DownloadedSong> songs) async {
    if (_removing || songs.isEmpty) return;
    final l10n = context.l10n;
    final downloads = context.read<DownloadProvider>();
    final details = songs.length == 1
        ? songs.single.path
        : [
            l10n.subtitleJoin(
              l10n.songCount(songs.length),
              ByteSize.format(songs.fold<int>(0, (n, s) => n + s.bytes)),
            ),
            for (final song in songs.take(3)) song.track.name,
            if (songs.length > 3) '…',
          ].join('\n');
    final confirmed = await showConfirmDialog(
      context,
      title: l10n.downloadRemove,
      message: '${l10n.downloadRemoveMessage}\n\n$details',
      confirmLabel: l10n.commonRemove,
      destructive: true,
    );
    if (!confirmed || !mounted) return;
    setState(() => _removing = true);
    try {
      await downloads.removeAll(songs);
      if (mounted && _selecting) _finish();
    } catch (_) {
      if (mounted) {
        _selected.removeWhere((id) => !downloads.contains(id));
        AppToast.show(
          context,
          l10n.downloadRemoveFailed,
          tone: ToastTone.error,
        );
      }
    } finally {
      if (mounted) setState(() => _removing = false);
    }
  }

  Future<void> _saveOrder(List<DownloadedSong> songs) async {
    try {
      await context.read<DownloadProvider>().setOrder(songs);
    } catch (_) {
      if (mounted) {
        AppToast.show(
          context,
          context.l10n.downloadOrderFailed,
          tone: ToastTone.error,
        );
      }
    }
  }

  Widget _sortMenu(List<DownloadedSong> songs) {
    final l10n = context.l10n;
    return FlutifyPopupMenuButton<_Order>(
      icon: const Icon(Icons.sort_rounded),
      tooltip: l10n.trackSortBy,
      itemBuilder: (_) => [
        for (final order in _Order.values)
          PopupMenuItem(
            value: order,
            child: Text(switch (order) {
              _Order.recent => l10n.librarySortRecent,
              _Order.title => l10n.trackColumnTitle,
              _Order.artist => l10n.trackColumnArtist,
              _Order.duration => l10n.trackColumnDuration,
            }),
          ),
      ],
      onSelected: (order) {
        if (!mounted) return;
        final sorted = List.of(songs)
          ..sort((a, b) {
            final x = a.track;
            final y = b.track;
            final result = switch (order) {
              _Order.recent => b.modified.compareTo(a.modified),
              _Order.title => compareByPinyin(x.name, y.name),
              _Order.artist => compareByPinyin(x.artistNames, y.artistNames),
              _Order.duration => x.durationMs.compareTo(y.durationMs),
            };
            return result != 0 ? result : compareByPinyin(x.name, y.name);
          });
        _saveOrder(sorted);
      },
    );
  }

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final all = context.select<DownloadProvider, List<DownloadedSong>>(
      (d) => d.songs,
    );
    final query = _search.text.trim().toLowerCase();
    final songs = all.where((song) {
      final track = song.track;
      return query.isEmpty ||
          track.name.toLowerCase().contains(query) ||
          track.artistNames.toLowerCase().contains(query);
    }).toList();
    final selected = songs
        .where((s) => _selected.contains(s.track.id))
        .toList();
    final allSelected = selected.length == songs.length;
    final bytes = songs.fold<int>(0, (sum, song) => sum + song.bytes);
    final currentId = context.select<PlaybackProvider, String?>(
      (p) => p.currentTrack?.id,
    );

    void play(DownloadedSong song) {
      context.read<PlaybackProvider>().playLocal(
        song.track,
        contextQueue: songs.map((s) => s.track).toList(),
        context: PlaybackContext.collection(
          l10n.downloadedSongs,
          uri: DownloadProvider.collectionUri,
        ),
      );
    }

    Widget row(BuildContext context, int index) {
      final song = songs[index];
      final track = song.track;
      final colors = Theme.of(context).colorScheme;
      final checked = _selected.contains(track.id);
      final cover = CoverImage(
        url: track.coverUrl,
        size: 48,
        borderRadius: BorderRadius.circular(8),
      );
      final tile = ListTile(
        contentPadding: const EdgeInsets.only(left: 12, right: 12),
        leading: _selecting
            ? Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  AppCheckbox(
                    value: checked,
                    onChanged: (_) => _toggle(track.id),
                  ),
                  const SizedBox(width: 4),
                  cover,
                ],
              )
            : cover,
        title: Text(track.name, maxLines: 1, overflow: TextOverflow.ellipsis),
        subtitle: Text(
          [
            if (track.artistNames.isNotEmpty) track.artistNames,
            ByteSize.format(song.bytes),
          ].join(' · '),
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
        ),
        selected: _selecting ? checked : track.id == currentId,
        onTap: _selecting ? () => _toggle(track.id) : () => play(song),
        onLongPress: _selecting ? null : () => _toggle(track.id),
        trailing: _selecting
            ? ReorderableDragStartListener(
                index: index,
                child: MouseRegion(
                  cursor: SystemMouseCursors.grab,
                  child: Tooltip(
                    message: l10n.settingsLyricsSourceDrag,
                    child: const Padding(
                      padding: EdgeInsets.all(12),
                      child: Icon(Icons.drag_handle_rounded),
                    ),
                  ),
                ),
              )
            : TrackDownloadStatus(track: track),
      );
      if (_selecting) {
        return Material(
          key: ValueKey(track.id),
          type: MaterialType.transparency,
          child: tile,
        );
      }
      return TrackSwipeActions(
        key: ValueKey(track.id),
        leading: TrackSwipeAction(
          icon: Icons.delete_rounded,
          iconColor: colors.onErrorContainer,
          circleColor: colors.errorContainer,
          backgroundColor: colors.error,
          semanticLabel: l10n.downloadRemove,
          onTriggered: () => _remove([song]),
        ),
        trailing: TrackSwipeAction.playNext(context, track),
        child: tile,
      );
    }

    // Always in view, also while searching and when nothing is downloaded
    Widget note() {
      final theme = Theme.of(context);
      final color = theme.colorScheme.onSurfaceVariant;
      return SliverToBoxAdapter(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 8, 16, 0),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Icon(Icons.info_outline_rounded, size: 18, color: color),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  l10n.downloadsOnlyNote,
                  style: theme.textTheme.bodySmall?.copyWith(color: color),
                ),
              ),
            ],
          ),
        ),
      );
    }

    Widget header() => SliverToBoxAdapter(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(16, 8, 16, 16),
        child: Row(
          children: [
            Expanded(
              child: Text(
                l10n.subtitleJoin(
                  l10n.songCount(songs.length),
                  ByteSize.format(bytes),
                ),
                style: Theme.of(context).textTheme.titleSmall,
              ),
            ),
            if (_selecting)
              AppButton.text(
                onPressed: () => setState(() {
                  _selected.clear();
                  if (!allSelected) {
                    _selected.addAll(songs.map((s) => s.track.id));
                  }
                }),
                child: Text(
                  allSelected ? l10n.backupDeselectAll : l10n.menuSelectAll,
                ),
              )
            else
              AppButton.icon(
                onPressed: () => play(songs.first),
                icon: const Icon(Icons.play_arrow_rounded),
                label: Text(l10n.mediaPlay),
              ),
          ],
        ),
      ),
    );

    return PopScope(
      canPop: !_selecting && !_removing,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop && !_removing && _selecting) _finish();
      },
      child: Scaffold(
        appBar: AppBar(
          leading: _selecting
              ? IconButton(
                  tooltip: l10n.commonDone,
                  icon: const Icon(Icons.check_rounded),
                  onPressed: _removing ? null : _finish,
                )
              : null,
          title: _selecting
              ? Text(l10n.backupSelectedCount(selected.length, songs.length))
              : !_searching
              ? Text(l10n.downloadedSongs)
              : TextField(
                  controller: _search,
                  autofocus: true,
                  onChanged: (_) => setState(() {}),
                  decoration: InputDecoration(
                    hintText: l10n.downloadSearch,
                    border: InputBorder.none,
                  ),
                ),
          actions: [
            if (_selecting) ...[
              if (!_removing && songs.length > 1) _sortMenu(songs),
              IconButton(
                tooltip: l10n.downloadRemove,
                color: Theme.of(context).colorScheme.error,
                icon: const Icon(Icons.delete_outline_rounded),
                onPressed: selected.isEmpty || _removing
                    ? null
                    : () => _remove(selected),
              ),
            ] else
              IconButton(
                tooltip: _searching
                    ? l10n.trackSearchClose
                    : l10n.downloadSearch,
                icon: Icon(
                  _searching ? Icons.close_rounded : Icons.search_rounded,
                ),
                onPressed: () => setState(() {
                  _searching = !_searching;
                  if (!_searching) _search.clear();
                }),
              ),
          ],
        ),
        body: AbsorbPointer(
          absorbing: _removing,
          child: RefreshIndicator(
            notificationPredicate: (n) => !_selecting && n.depth == 0,
            onRefresh: context.read<DownloadProvider>().refresh,
            child: CustomScrollView(
              physics: const AlwaysScrollableScrollPhysics(),
              slivers: [
                note(),
                if (songs.isEmpty)
                  SliverToBoxAdapter(
                    child: EmptyState(
                      icon: query.isEmpty
                          ? Icons.download_rounded
                          : Icons.search_off_rounded,
                      title: query.isEmpty
                          ? l10n.downloadedSongs
                          : l10n.trackSearchNoResults(_search.text.trim()),
                      message: query.isEmpty ? l10n.downloadsEmpty : null,
                    ),
                  )
                else ...[
                  header(),
                  if (_selecting)
                    SliverReorderableList(
                      itemCount: songs.length,
                      itemBuilder: row,
                      onReorderItem: (from, to) {
                        if (from == to) return;
                        final ordered = List.of(songs);
                        ordered.insert(to, ordered.removeAt(from));
                        _saveOrder(ordered);
                      },
                    )
                  else
                    SliverList.builder(
                      itemCount: songs.length,
                      itemBuilder: row,
                    ),
                ],
                SliverToBoxAdapter(
                  child: SizedBox(
                    height: MediaQuery.paddingOf(context).bottom + 32,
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
