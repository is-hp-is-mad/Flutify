import 'dart:async';

import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../../core/utils/byte_size.dart';
import '../../../core/utils/pinyin_sort.dart';
import '../../../l10n/formatters.dart';
import '../../../l10n/l10n.dart';
import '../../../models/artist.dart';
import '../../../models/catalog_page.dart';
import '../../../models/playback_context.dart';
import '../../../models/podcast.dart';
import '../../../models/track.dart';
import '../../../providers/download_provider.dart';
import '../../../providers/playback_provider.dart';
import '../../../services/spotify_api_service.dart';
import '../../widgets/connect/equalizer_bars.dart';
import '../../widgets/connect/now_playing_source.dart';
import '../../widgets/cover_image.dart';
import '../../widgets/toast/app_toast.dart';
import '../tv_actions.dart';
import '../tv_collection.dart';
import '../tv_controls.dart';
import '../tv_menu.dart';
import 'tv_player_page.dart';

/// Every song of an artist on a TV, loaded as the frame gets there.
class TvArtistSongsPage extends StatefulWidget {
  final SpotifyArtist artist;
  final List<SpotifyTrack> initialTracks;

  const TvArtistSongsPage({
    super.key,
    required this.artist,
    this.initialTracks = const [],
  });

  @override
  State<TvArtistSongsPage> createState() => _TvArtistSongsPageState();
}

class _TvArtistSongsPageState extends State<TvArtistSongsPage> {
  late List<SpotifyTrack> _tracks = widget.initialTracks;
  ArtistTracksCursor? _cursor;
  bool _more = true;
  bool _loading = false;
  bool _failed = false;

  @override
  void initState() {
    super.initState();
    unawaited(_load());
  }

  Future<void> _load() async {
    if (_loading || !_more) return;
    setState(() {
      _loading = true;
      _failed = false;
    });
    final api = context.read<SpotifyApiService>();
    try {
      // Pages with nothing new in them happen; not without end
      for (var tries = 0; tries < 3; tries++) {
        final page = await api.getArtistTracksPage(
          widget.artist.id,
          cursor: _cursor,
        );
        if (!mounted) return;
        final known = {for (final t in _tracks) t.id};
        final fresh = [
          for (final t in page.items)
            if (known.add(t.id)) t,
        ];
        _cursor = page.nextCursor;
        _more = page.hasMore;
        setState(() => _tracks = [..._tracks, ...fresh]);
        if (fresh.isNotEmpty || !_more) break;
      }
    } catch (_) {
      _failed = true;
    }
    if (mounted) setState(() => _loading = false);
  }

  void _play({SpotifyTrack? start, bool? shuffle}) {
    if (_tracks.isEmpty) return;
    final playback = context.read<PlaybackProvider>();
    if (shuffle != null && playback.shuffle != shuffle) {
      playback.setShuffle(shuffle);
    }
    final source = PlaybackContext.artist(
      widget.artist.name,
      uri: widget.artist.contextUri,
    );
    final queue = List<SpotifyTrack>.unmodifiable(_tracks);
    unawaited(
      start == null
          ? playback.playContext(queue, source)
          : playback.playTrack(start, contextQueue: queue, context: source),
    );
    TvPlayerPage.open(context);
  }

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    return TvCollection(
      imageUrl: widget.artist.avatarUrl,
      circular: true,
      icon: Icons.person_rounded,
      kind: l10n.filterSongs,
      title: widget.artist.name,
      details: [if (_tracks.isNotEmpty) l10n.songCount(_tracks.length)],
      listFirst: true,
      buttons: [
        TvButton(
          icon: Icons.play_arrow_rounded,
          label: l10n.mediaPlay,
          onPressed: () => _play(shuffle: false),
        ),
        TvButton(
          icon: Icons.shuffle_rounded,
          label: l10n.tvShufflePlay,
          onPressed: () => _play(shuffle: true),
        ),
      ],
      count: _tracks.length,
      progress: _loading && _tracks.isNotEmpty ? -1 : null,
      hint: l10n.tvHoldForMore,
      placeholder: _failed
          ? tvLoadFailed(context, () => unawaited(_load()))
          : _loading
          ? const TvMessage.loading()
          : TvMessage(message: l10n.artistNoSongs),
      onSelected: (i) {
        if (i > _tracks.length - 12) unawaited(_load());
      },
      builder: (context, i, selected) => TvTrackRow(
        track: _tracks[i],
        index: i + 1,
        selected: selected,
        subtitle: _tracks[i].album?.name,
      ),
      onOk: (i) => _play(start: _tracks[i]),
      onMenu: (i) => unawaited(TvActions.trackMenu(context, _tracks[i])),
    );
  }
}

enum _DownloadOrder { recent, title, artist, duration }

/// The songs downloaded with Flutify on a TV.
class TvDownloadsPage extends StatefulWidget {
  const TvDownloadsPage({super.key});

  @override
  State<TvDownloadsPage> createState() => _TvDownloadsPageState();
}

class _TvDownloadsPageState extends State<TvDownloadsPage> {
  String _query = '';
  bool _selecting = false;
  final Set<String> _selected = {};

  @override
  void initState() {
    super.initState();
    unawaited(context.read<DownloadProvider>().refresh());
  }

  List<DownloadedSong> _shown(List<DownloadedSong> all) {
    final query = _query.toLowerCase();
    return query.isEmpty
        ? all
        : [
            for (final song in all)
              if (song.track.name.toLowerCase().contains(query) ||
                  song.track.artistNames.toLowerCase().contains(query))
                song,
          ];
  }

  void _play(List<DownloadedSong> songs, {SpotifyTrack? start, bool? shuffle}) {
    if (songs.isEmpty) return;
    final playback = context.read<PlaybackProvider>();
    if (shuffle != null && playback.shuffle != shuffle) {
      playback.setShuffle(shuffle);
    }
    final tracks = [for (final s in songs) s.track];
    unawaited(
      playback.playLocal(
        start ??
            (shuffle ?? false ? (tracks.toList()..shuffle()) : tracks).first,
        contextQueue: tracks,
        context: PlaybackContext.collection(
          context.l10n.downloadedSongs,
          uri: DownloadProvider.collectionUri,
        ),
      ),
    );
    TvPlayerPage.open(context);
  }

  Future<void> _remove(List<DownloadedSong> songs) async {
    if (songs.isEmpty) return;
    final l10n = context.l10n;
    final downloads = context.read<DownloadProvider>();
    final names = [
      for (final song in songs.take(3)) song.track.name,
      if (songs.length > 3) '…',
    ].join('\n');
    final size = ByteSize.format(songs.fold<int>(0, (n, s) => n + s.bytes));
    final sure = await showTvConfirm(
      context,
      title: l10n.downloadRemove,
      message:
          '${l10n.downloadRemoveMessage}\n\n'
          '${l10n.songCount(songs.length)} · $size\n$names',
      confirmLabel: l10n.commonRemove,
      cancelLabel: l10n.commonCancel,
      destructive: true,
    );
    if (!sure || !mounted) return;
    try {
      await downloads.removeAll(songs);
      if (!mounted) return;
      setState(() {
        _selecting = false;
        _selected.clear();
      });
    } catch (_) {
      if (!mounted) return;
      AppToast.show(context, l10n.downloadRemoveFailed, tone: ToastTone.error);
    }
  }

  Future<void> _more(List<DownloadedSong> songs) async {
    final l10n = context.l10n;
    final action = await showTvMenu<String>(
      context,
      title: l10n.downloadedSongs,
      subtitle: l10n.downloadsOnlyNote,
      items: [
        TvMenuItem('sort', l10n.trackSortBy, icon: Icons.sort_rounded),
        TvMenuItem('search', l10n.downloadSearch, icon: Icons.search_rounded),
        TvMenuItem(
          'select',
          l10n.downloadRemove,
          icon: Icons.checklist_rounded,
        ),
      ],
    );
    if (action == null || !mounted) return;
    switch (action) {
      case 'sort':
        final order = await showTvMenu<_DownloadOrder>(
          context,
          title: l10n.trackSortBy,
          items: [
            for (final order in _DownloadOrder.values)
              TvMenuItem(order, switch (order) {
                _DownloadOrder.recent => l10n.librarySortRecent,
                _DownloadOrder.title => l10n.trackColumnTitle,
                _DownloadOrder.artist => l10n.trackColumnArtist,
                _DownloadOrder.duration => l10n.trackColumnDuration,
              }),
          ],
        );
        if (order != null && mounted) await _sort(songs, order);
      case 'search':
        final query = await showTvTextPrompt(
          context,
          title: l10n.downloadSearch,
          initial: _query,
        );
        if (query != null && mounted) setState(() => _query = query);
      case 'select':
        setState(() => _selecting = true);
    }
  }

  Future<void> _sort(List<DownloadedSong> songs, _DownloadOrder order) async {
    final sorted = List.of(songs)
      ..sort((a, b) {
        final x = a.track;
        final y = b.track;
        final by = switch (order) {
          _DownloadOrder.recent => b.modified.compareTo(a.modified),
          _DownloadOrder.title => compareByPinyin(x.name, y.name),
          _DownloadOrder.artist => compareByPinyin(
            x.artistNames,
            y.artistNames,
          ),
          _DownloadOrder.duration => x.durationMs.compareTo(y.durationMs),
        };
        return by != 0 ? by : compareByPinyin(x.name, y.name);
      });
    try {
      await context.read<DownloadProvider>().setOrder(sorted);
    } catch (_) {
      if (!mounted) return;
      AppToast.show(
        context,
        context.l10n.downloadOrderFailed,
        tone: ToastTone.error,
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final all = context.select<DownloadProvider, List<DownloadedSong>>(
      (d) => d.songs,
    );
    final songs = _shown(all);
    final chosen = [
      for (final s in songs)
        if (_selected.contains(s.track.id)) s,
    ];
    final bytes = songs.fold<int>(0, (sum, s) => sum + s.bytes);
    return PopScope(
      canPop: !_selecting && _query.isEmpty,
      onPopInvokedWithResult: (popped, _) {
        if (popped) return;
        setState(() => _selecting ? _selecting = false : _query = '');
      },
      child: TvCollection(
        cover: const TvIconCover(
          icon: Icons.download_done_rounded,
          color: Color(0xFF1F7A5C),
        ),
        kind: l10n.downloadsOnlyShort,
        title: l10n.downloadedSongs,
        details: [
          if (songs.isNotEmpty)
            '${l10n.songCount(songs.length)} · ${ByteSize.format(bytes)}',
        ],
        listFirst: true,
        buttons: _selecting
            ? [
                TvButton(
                  icon: Icons.check_box_rounded,
                  label: chosen.length == songs.length
                      ? l10n.backupDeselectAll
                      : l10n.menuSelectAll,
                  onPressed: () => setState(() {
                    final every = chosen.length == songs.length;
                    _selected.clear();
                    if (!every) _selected.addAll(songs.map((s) => s.track.id));
                  }),
                ),
                TvButton(
                  icon: Icons.delete_outline_rounded,
                  label: l10n.commonRemove,
                  onPressed: () => unawaited(_remove(chosen)),
                ),
                TvButton(
                  icon: Icons.close_rounded,
                  label: l10n.commonCancel,
                  onPressed: () => setState(() {
                    _selecting = false;
                    _selected.clear();
                  }),
                ),
              ]
            : [
                TvButton(
                  icon: Icons.play_arrow_rounded,
                  label: l10n.mediaPlay,
                  onPressed: () => _play(songs, shuffle: false),
                ),
                TvButton(
                  icon: Icons.shuffle_rounded,
                  label: l10n.tvShufflePlay,
                  onPressed: () => _play(songs, shuffle: true),
                ),
                if (all.isNotEmpty)
                  TvButton(
                    icon: Icons.more_horiz_rounded,
                    label: l10n.tvMore,
                    onPressed: () => unawaited(_more(songs)),
                  ),
              ],
        count: songs.length,
        header: _query.isNotEmpty
            ? Text('“$_query”', style: const TextStyle(fontSize: 16))
            : _selecting
            ? Text(
                l10n.backupSelectedCount(chosen.length, songs.length),
                style: const TextStyle(fontSize: 16),
              )
            : null,
        hint: _selecting ? '' : l10n.tvHoldForMore,
        placeholder: TvMessage(
          icon: Icons.download_rounded,
          message: _query.isEmpty
              ? l10n.downloadsEmpty
              : l10n.trackSearchNoResults(_query),
        ),
        builder: (context, i, selected) => TvTrackRow(
          track: songs[i].track,
          index: i + 1,
          selected: selected,
          subtitle: [
            if (songs[i].track.artistNames.isNotEmpty)
              songs[i].track.artistNames,
            ByteSize.format(songs[i].bytes),
          ].join(' · '),
          checked: _selecting ? _selected.contains(songs[i].track.id) : null,
        ),
        onOk: (i) {
          final id = songs[i].track.id;
          if (!_selecting) return _play(songs, start: songs[i].track);
          setState(
            () => _selected.contains(id)
                ? _selected.remove(id)
                : _selected.add(id),
          );
        },
        onMenu: (i) => unawaited(
          TvActions.trackMenu(
            context,
            songs[i].track,
            extra: [
              TvMenuItem(
                'delete',
                l10n.downloadRemove,
                icon: Icons.delete_outline_rounded,
              ),
            ],
            onExtra: (_) => unawaited(_remove([songs[i]])),
          ),
        ),
      ),
    );
  }
}

/// A podcast on a TV.
class TvPodcastPage extends StatefulWidget {
  final String showId;
  final String initialTitle;
  final String initialCover;

  const TvPodcastPage({
    super.key,
    required this.showId,
    this.initialTitle = '',
    this.initialCover = '',
  });

  @override
  State<TvPodcastPage> createState() => _TvPodcastPageState();
}

class _TvPodcastPageState extends State<TvPodcastPage> {
  PodcastShow? _show;
  bool _failed = false;

  @override
  void initState() {
    super.initState();
    unawaited(_load());
  }

  Future<void> _load() async {
    setState(() => _failed = false);
    try {
      final show = await context.read<SpotifyApiService>().getPodcastShow(
        widget.showId,
      );
      if (mounted) setState(() => _show = show);
    } catch (_) {
      if (mounted) setState(() => _failed = true);
    }
  }

  void _play([int? index]) {
    final show = _show;
    if (show == null || show.episodes.isEmpty) return;
    final playback = context.read<PlaybackProvider>();
    final tracks = [for (final e in show.episodes) e.toTrack()];
    final start = tracks[index ?? 0];
    if (playback.currentTrack?.uri != start.uri) {
      unawaited(
        playback.playTrack(
          start,
          contextQueue: tracks,
          context: PlaybackContext.podcast(show.name, uri: show.uri),
        ),
      );
    } else if (!playback.isPlaying) {
      unawaited(playback.togglePlayPause());
    }
    TvPlayerPage.open(context);
  }

  Future<void> _about(PodcastShow show) => showTvPanel<Object>(
    context,
    (context) => TvTextPanel(
      title: show.name,
      subtitle: show.publisher,
      imageUrl: show.coverUrl,
      text: show.description,
    ),
  );

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final show = _show;
    final episodes = show?.episodes ?? const <PodcastEpisode>[];
    return TvCollection(
      imageUrl: show?.coverUrl ?? widget.initialCover,
      icon: Icons.podcasts_rounded,
      kind: l10n.typePodcast,
      title: show?.name ?? widget.initialTitle,
      details: [
        show?.publisher ?? '',
        if (episodes.isNotEmpty) l10n.podcastEpisodeCount(episodes.length),
      ],
      listFirst: true,
      extent: 74,
      buttons: [
        TvButton(
          icon: Icons.play_arrow_rounded,
          label: l10n.mediaPlay,
          onPressed: _play,
        ),
        if (show != null && show.description.isNotEmpty)
          TvButton(
            icon: Icons.info_outline_rounded,
            label: l10n.artistAbout,
            onPressed: () => unawaited(_about(show)),
          ),
      ],
      count: episodes.length,
      hint: l10n.tvHoldForMore,
      placeholder: _failed
          ? tvLoadFailed(context, () => unawaited(_load()))
          : show == null
          ? const TvMessage.loading()
          : TvMessage(icon: Icons.podcasts_rounded, message: l10n.podcastEmpty),
      builder: (context, i, selected) =>
          _EpisodeRow(episode: episodes[i], selected: selected),
      onOk: _play,
      onMenu: (i) =>
          unawaited(TvActions.trackMenu(context, episodes[i].toTrack())),
    );
  }
}

class _EpisodeRow extends StatelessWidget {
  final PodcastEpisode episode;
  final bool selected;

  const _EpisodeRow({required this.episode, required this.selected});

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final (current, playing) = NowPlayingSource.trackState(context, episode.id);
    final ink = TvLook.ink(context, selected: selected);
    final faint = TvLook.faintInk(context, selected: selected);
    final done = episode.durationMs <= 0
        ? 0.0
        : episode.played
        ? 1.0
        : (episode.resumeMs / episode.durationMs).clamp(0.0, 1.0);
    return TvRowBox(
      selected: selected,
      child: Row(
        children: [
          CoverImage(
            url: episode.coverUrl,
            size: 54,
            borderRadius: BorderRadius.circular(8),
            placeholderIcon: Icons.podcasts_rounded,
          ),
          const SizedBox(width: 16),
          Expanded(
            child: Column(
              mainAxisAlignment: MainAxisAlignment.center,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  episode.name,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: 17,
                    height: 1.3,
                    fontWeight: FontWeight.w600,
                    color: ink,
                  ),
                ),
                Text(
                  [
                    if (episode.releaseDate.isNotEmpty)
                      Formatters.formatReleaseDate(l10n, episode.releaseDate),
                    if (episode.durationMs > 0)
                      Formatters.formatLongDuration(l10n, episode.durationMs),
                    if (episode.description.isNotEmpty) episode.description,
                  ].join(' · '),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(fontSize: 14, height: 1.35, color: faint),
                ),
                if (done > 0)
                  Padding(
                    padding: const EdgeInsets.only(top: 5),
                    child: LinearProgressIndicator(
                      value: done,
                      minHeight: 3,
                      color: selected ? ink : null,
                    ),
                  ),
              ],
            ),
          ),
          if (current) ...[
            const SizedBox(width: 14),
            EqualizerBars(playing: playing, color: ink, size: 20),
          ],
        ],
      ),
    );
  }
}
