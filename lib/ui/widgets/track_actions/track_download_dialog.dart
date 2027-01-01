import 'dart:async';
import 'dart:io';

import 'package:file_selector/file_selector.dart';
import 'package:flutter/material.dart';
import 'package:path/path.dart' as p;
import 'package:provider/provider.dart';

import '../../../core/platform/flutify_platform.dart';
import '../../../l10n/l10n.dart';
import '../../../models/lyrics.dart';
import '../../../models/lyrics_query.dart';
import '../../../models/lyrics_source.dart';
import '../../../models/track.dart';
import '../../../providers/download_provider.dart';
import '../../../providers/playback_provider.dart';
import '../../../providers/spotify_provider.dart';
import '../../../services/lyrics/community_lyrics.dart';
import '../../../services/lyrics/lyrics_exporter.dart';
import '../../../services/protocol/playplay_track_audio_source.dart';
import '../app_button.dart';
import '../app_modal.dart';
import '../flutify_dialog.dart';
import '../toast/app_toast.dart';

/// Desktop-API-only dialog for downloading a track's decrypted `.ogg` audio
/// together with its lyrics (`.lrc` / `.txt`) from any selectable source.
class TrackDownloadDialog extends StatefulWidget {
  final SpotifyTrack track;
  final PlayPlayTrackAudioSource audioSource;
  final SpotifyProvider spotify;

  const TrackDownloadDialog({
    super.key,
    required this.track,
    required this.audioSource,
    required this.spotify,
  });

  /// Returns whether Desktop API song download is available in [context].
  static bool isAvailable(BuildContext context, SpotifyTrack track) {
    if (track.id.isEmpty ||
        track.id.startsWith('local-') ||
        track.uri.contains(':episode:') ||
        track.uri.contains('/episode/')) {
      return false;
    }
    final loader = context.read<PlaybackProvider?>()?.audioLoader;
    return loader is PlayPlayTrackAudioSource && loader.isDesktopApiEnabled;
  }

  static Future<void> show(BuildContext context, SpotifyTrack track) async {
    final loader = context.read<PlaybackProvider?>()?.audioLoader;
    final spotify = context.read<SpotifyProvider?>();
    if (loader is! PlayPlayTrackAudioSource ||
        !loader.isDesktopApiEnabled ||
        spotify == null) {
      return;
    }
    return showAppDialog<void>(
      context: context,
      builder: (_) => TrackDownloadDialog(
        track: track,
        audioSource: loader,
        spotify: spotify,
      ),
    );
  }

  @override
  State<TrackDownloadDialog> createState() => _TrackDownloadDialogState();
}

class _TrackDownloadDialogState extends State<TrackDownloadDialog> {
  late final LyricsQuery _query;
  late final Map<LyricsSource, Future<SourceLyricsLookup>> _probes;
  final Map<LyricsSource, SourceLyricsLookup> _resolved = {};

  bool _downloadAudio = true;
  bool _downloadLyrics = true;
  LyricsSource? _selectedSource;
  LyricsExportFormat _format = LyricsExportFormat.lrc;
  bool _includeTranslation = true;
  bool _includePronunciation = false;
  bool _downloading = false;

  @override
  void initState() {
    super.initState();
    _query = LyricsQuery(
      trackId: widget.track.id,
      title: widget.track.name,
      artist: widget.track.artistNames,
      album: widget.track.album?.name ?? '',
      durationMs: widget.track.durationMs,
    );
    final sources = widget.spotify.selectableLyricsSources;
    _selectedSource =
        widget.spotify.lyricsSourceFor(_query.trackId) ??
        (sources.isNotEmpty ? sources.first : null);
    _probes = {
      for (final source in sources)
        source: widget.spotify.probeLyricsSource(_query, source),
    };
    for (final entry in _probes.entries) {
      unawaited(
        entry.value
            .then((lookup) {
              if (!mounted) return;
              setState(() {
                _resolved[entry.key] = lookup;
                final current = _selectedSource;
                if (current != null &&
                    _resolved[current]?.lyrics == null &&
                    lookup.lyrics != null) {
                  _selectedSource = entry.key;
                }
              });
            })
            .catchError((Object _) {}),
      );
    }
  }

  static String _sourceName(AppLocalizations l10n, LyricsSource source) =>
      switch (source) {
        LyricsSource.amllTtml => l10n.settingsLyricsSourceAmllTtml,
        LyricsSource.spotify => l10n.settingsLyricsSourceSpotify,
        LyricsSource.qqMusic => l10n.settingsLyricsSourceQqMusic,
        LyricsSource.netease => l10n.settingsLyricsSourceNetease,
        LyricsSource.lrclib => l10n.settingsLyricsSourceLrclib,
      };

  static String _statusLabel(
    AppLocalizations l10n,
    SourceLyricsLookup? lookup, {
    required bool isZh,
  }) {
    if (lookup == null) return isZh ? '查询中…' : 'Checking…';
    if (lookup.networkError) return l10n.lyricsSourceFailed;
    final lyrics = lookup.lyrics;
    if (lyrics == null) return l10n.lyricsSourceNone;
    if (lyrics.isSyllableSynced) return l10n.lyricsSourceSyllable;
    if (lyrics.isSynced) return l10n.lyricsSourceLine;
    return l10n.lyricsSourceUnsynced;
  }

  SpotifyLyrics? get _selectedLyrics =>
      _selectedSource == null ? null : _resolved[_selectedSource!]?.lyrics;

  Future<void> _startDownload(BuildContext context) async {
    if (_downloading) return;
    final isZh = Localizations.localeOf(context).languageCode == 'zh';
    final l10n = context.l10n;
    final messenger = ScaffoldMessenger.maybeOf(context);
    final downloads = context.read<DownloadProvider>();
    final track = widget.track;
    final audioSource = widget.audioSource;
    final wantAudio = _downloadAudio && downloads.status(track) == null;
    final lyrics = _downloadLyrics ? _selectedLyrics : null;
    final source = _selectedSource;
    final wantLyrics = _downloadLyrics && lyrics != null && source != null;
    if (!wantAudio && !wantLyrics) return;

    final baseName = DownloadProvider.baseName(track);
    final effectiveFormat =
        lyrics != null &&
            _format == LyricsExportFormat.enhancedLrc &&
            !lyrics.isSyllableSynced
        ? LyricsExportFormat.lrc
        : _format;

    // Pick destination before starting network work on desktop.
    String? desktopAudioPath;
    String? desktopLyricsPath;
    if (!FlutifyPlatform.isMobile) {
      if (wantAudio) {
        final location = await getSaveLocation(
          suggestedName: '$baseName.ogg',
          acceptedTypeGroups: const [
            XTypeGroup(label: 'Ogg Vorbis Audio', extensions: ['ogg']),
          ],
        );
        if (location == null) return;
        desktopAudioPath = location.path;
        if (wantLyrics) {
          desktopLyricsPath = p.setExtension(
            desktopAudioPath,
            '.${effectiveFormat.extension}',
          );
        }
      } else if (wantLyrics) {
        final fileName = LyricsExporter.suggestedFileName(
          _query,
          format: effectiveFormat,
          source: source,
        );
        final location = await getSaveLocation(
          suggestedName: fileName,
          acceptedTypeGroups: [
            XTypeGroup(
              label: effectiveFormat == LyricsExportFormat.txt
                  ? 'Text'
                  : 'LRC Lyrics',
              extensions: [effectiveFormat.extension],
            ),
          ],
        );
        if (location == null) return;
        desktopLyricsPath = location.path;
      }
    }

    if (!context.mounted || _downloading) return;
    setState(() => _downloading = true);
    // Capture all dialog options before closing. Audio progress now belongs
    // to the library and stays visible when the user navigates away.
    final content = wantLyrics
        ? LyricsExporter.format(
            lyrics,
            query: _query,
            format: effectiveFormat,
            includeTranslation: _includeTranslation,
            includePronunciation: _includePronunciation,
            sourceLabel: _sourceName(l10n, source),
          )
        : null;
    Navigator.pop(context);
    String? savedAudioPath;
    try {
      String? savedLyricsPath;
      if (wantAudio) {
        savedAudioPath = await downloads.download(
          track,
          (report) =>
              audioSource.downloadTrackOgg(track.id, onProgress: report),
          destination: desktopAudioPath,
        );
      }

      if (content != null) {
        final extension = '.${effectiveFormat.extension}';
        final targetPath =
            desktopLyricsPath ??
            (savedAudioPath != null
                ? p.setExtension(savedAudioPath, extension)
                : p.join(
                    (await DownloadProvider.mobileOutputDirectory()).path,
                    '$baseName$extension',
                  ));
        await File(targetPath).writeAsString('$content\n', flush: true);
        savedLyricsPath = targetPath;
      }

      if (messenger?.mounted != true) return;
      final summary = savedAudioPath != null && savedLyricsPath != null
          ? (isZh
                ? '已下载歌曲与歌词：$savedAudioPath'
                : 'Downloaded audio & lyrics: $savedAudioPath')
          : savedAudioPath != null
          ? (isZh
                ? '已下载歌曲：$savedAudioPath'
                : 'Downloaded audio: $savedAudioPath')
          : (isZh
                ? '已下载歌词：$savedLyricsPath'
                : 'Downloaded lyrics: $savedLyricsPath');
      AppToast.showOn(messenger, summary, tone: ToastTone.success);
    } catch (e) {
      debugPrint('[download] Track download failed: $e');
      if (messenger?.mounted != true) return;
      AppToast.showOn(
        messenger,
        savedAudioPath != null
            ? (isZh ? '歌曲已下载，歌词保存失败：$e' : 'Audio saved, lyrics failed: $e')
            : (isZh ? '下载失败：$e' : 'Download failed: $e'),
        tone: ToastTone.error,
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final isZh = Localizations.localeOf(context).languageCode == 'zh';
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final selectedLyrics = _selectedLyrics;
    final hasWordTimings = selectedLyrics?.isSyllableSynced ?? false;
    final hasTranslation =
        selectedLyrics?.lines.any((l) => l.translation.trim().isNotEmpty) ??
        false;
    final hasPronunciation =
        selectedLyrics?.lines.any((l) => l.pronunciation.trim().isNotEmpty) ??
        false;
    final status = context.select<DownloadProvider, double?>(
      (d) => d.status(widget.track),
    );
    final canStart =
        !_downloading &&
        ((_downloadAudio && status == null) ||
            (_downloadLyrics && selectedLyrics != null));

    return FlutifyDialog(
      icon: const Icon(Icons.download_rounded),
      title: isZh ? '下载歌曲和歌词' : 'Download song & lyrics',
      content: Material(
        type: MaterialType.transparency,
        child: SizedBox(
          width: 400,
          child: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Text(
                  '${widget.track.name} · ${widget.track.artistNames}',
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: theme.textTheme.bodyMedium?.copyWith(
                    fontWeight: FontWeight.w600,
                  ),
                ),
                const SizedBox(height: 8),
                CheckboxListTile(
                  value: _downloadAudio && status == null,
                  onChanged: _downloading || status != null
                      ? null
                      : (v) => setState(() => _downloadAudio = v ?? true),
                  dense: true,
                  contentPadding: EdgeInsets.zero,
                  title: Text(
                    status != null
                        ? (status == 1
                              ? l10n.songDownloaded
                              : l10n.songDownloading)
                        : isZh
                        ? '下载音频（Desktop API · Ogg Vorbis）'
                        : 'Download audio (Desktop API · Ogg Vorbis)',
                  ),
                ),
                CheckboxListTile(
                  value: _downloadLyrics,
                  onChanged: _downloading
                      ? null
                      : (v) => setState(() => _downloadLyrics = v ?? false),
                  dense: true,
                  contentPadding: EdgeInsets.zero,
                  title: Text(
                    isZh ? '同时下载同名歌词文件' : 'Also download matching lyrics file',
                  ),
                ),
                if (_downloadLyrics) ...[
                  const SizedBox(height: 6),
                  Text(
                    isZh ? '歌词来源' : 'Lyrics source',
                    style: theme.textTheme.labelMedium?.copyWith(
                      color: colors.onSurfaceVariant,
                    ),
                  ),
                  const SizedBox(height: 4),
                  for (final source in _probes.keys)
                    ListTile(
                      dense: true,
                      visualDensity: VisualDensity.compact,
                      contentPadding: const EdgeInsets.symmetric(horizontal: 6),
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(8),
                      ),
                      selected: _selectedSource == source,
                      selectedTileColor: colors.primaryContainer.withValues(
                        alpha: 0.45,
                      ),
                      title: Text(_sourceName(l10n, source)),
                      trailing: Text(
                        _statusLabel(l10n, _resolved[source], isZh: isZh),
                        style: theme.textTheme.labelSmall?.copyWith(
                          color: _resolved[source]?.lyrics != null
                              ? colors.primary
                              : colors.onSurfaceVariant,
                        ),
                      ),
                      onTap: _downloading || _resolved[source]?.lyrics == null
                          ? null
                          : () => setState(() => _selectedSource = source),
                    ),
                  const SizedBox(height: 8),
                  Wrap(
                    spacing: 8,
                    runSpacing: 6,
                    children: [
                      ChoiceChip(
                        label: Text(isZh ? '标准 LRC' : 'Standard LRC'),
                        selected: _format == LyricsExportFormat.lrc,
                        onSelected: _downloading
                            ? null
                            : (_) => setState(
                                () => _format = LyricsExportFormat.lrc,
                              ),
                      ),
                      if (hasWordTimings)
                        ChoiceChip(
                          label: Text(isZh ? '逐字 LRC' : 'Word-synced LRC'),
                          selected: _format == LyricsExportFormat.enhancedLrc,
                          onSelected: _downloading
                              ? null
                              : (_) => setState(
                                  () =>
                                      _format = LyricsExportFormat.enhancedLrc,
                                ),
                        ),
                      ChoiceChip(
                        label: Text(isZh ? '纯文本 TXT' : 'Plain TXT'),
                        selected: _format == LyricsExportFormat.txt,
                        onSelected: _downloading
                            ? null
                            : (_) => setState(
                                () => _format = LyricsExportFormat.txt,
                              ),
                      ),
                    ],
                  ),
                  if (hasTranslation)
                    CheckboxListTile(
                      value: _includeTranslation,
                      onChanged: _downloading
                          ? null
                          : (v) =>
                                setState(() => _includeTranslation = v ?? true),
                      dense: true,
                      contentPadding: EdgeInsets.zero,
                      title: Text(isZh ? '包含翻译' : 'Include translation'),
                    ),
                  if (hasPronunciation)
                    CheckboxListTile(
                      value: _includePronunciation,
                      onChanged: _downloading
                          ? null
                          : (v) => setState(
                              () => _includePronunciation = v ?? false,
                            ),
                      dense: true,
                      contentPadding: EdgeInsets.zero,
                      title: Text(isZh ? '包含音译/注音' : 'Include pronunciation'),
                    ),
                ],
              ],
            ),
          ),
        ),
      ),
      actions: [
        AppButton.text(
          enabled: !_downloading,
          onPressed: _downloading ? null : () => Navigator.pop(context),
          child: Text(l10n.commonCancel),
        ),
        AppButton.filled(
          enabled: canStart,
          onPressed: canStart ? () => _startDownload(context) : null,
          child: Text(
            _downloading
                ? (isZh ? '下载中…' : 'Downloading…')
                : (isZh ? '开始下载' : 'Download'),
          ),
        ),
      ],
    );
  }
}
