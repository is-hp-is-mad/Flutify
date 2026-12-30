import 'dart:async';

import 'package:flutter/material.dart';

import '../../../../l10n/l10n.dart';
import '../../../../models/lyrics.dart';
import '../../../../models/lyrics_query.dart';
import '../../../../models/lyrics_source.dart';
import '../../../../providers/spotify_provider.dart';
import '../../../../services/lyrics/community_lyrics.dart';
import '../../../../services/lyrics/lyrics_exporter.dart';
import '../../../widgets/app_button.dart';
import '../../../widgets/app_modal.dart';
import '../../../widgets/flutify_dialog.dart';
import '../../../widgets/toast/app_toast.dart';

/// Dialog for downloading lyrics from any selectable [LyricsSource].
///
/// Probes all configured sources in parallel so the user can inspect sync
/// quality (word-synced / line-synced / plain / unavailable) for each source,
/// pick the desired source and output format, and save the file.
class LyricsDownloadDialog extends StatefulWidget {
  final SpotifyProvider spotify;
  final LyricsQuery query;
  final LyricsSource? initialSource;

  const LyricsDownloadDialog({
    super.key,
    required this.spotify,
    required this.query,
    this.initialSource,
  });

  static Future<void> show(
    BuildContext context, {
    required SpotifyProvider spotify,
    required LyricsQuery query,
    LyricsSource? initialSource,
  }) {
    return showAppDialog<void>(
      context: context,
      builder: (_) => LyricsDownloadDialog(
        spotify: spotify,
        query: query,
        initialSource: initialSource,
      ),
    );
  }

  @override
  State<LyricsDownloadDialog> createState() => _LyricsDownloadDialogState();
}

class _LyricsDownloadDialogState extends State<LyricsDownloadDialog> {
  late final Map<LyricsSource, Future<SourceLyricsLookup>> _probes;
  final Map<LyricsSource, SourceLyricsLookup> _resolved = {};
  LyricsSource? _selectedSource;
  LyricsExportFormat _format = LyricsExportFormat.lrc;
  bool _includeTranslation = true;
  bool _includePronunciation = false;
  bool _saving = false;

  @override
  void initState() {
    super.initState();
    final sources = widget.spotify.selectableLyricsSources;
    _selectedSource =
        widget.initialSource ??
        widget.spotify.lyricsSourceFor(widget.query.trackId) ??
        (sources.isNotEmpty ? sources.first : null);
    _probes = {
      for (final source in sources)
        source: widget.spotify.probeLyricsSource(widget.query, source),
    };
    for (final entry in _probes.entries) {
      unawaited(
        entry.value
            .then((lookup) {
              if (!mounted) return;
              setState(() {
                _resolved[entry.key] = lookup;
                // If the initially selected source has no lyrics, auto-select the
                // first available source once results arrive.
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

  Future<void> _download(BuildContext context) async {
    final source = _selectedSource;
    final lyrics = _selectedLyrics;
    if (source == null || lyrics == null || _saving) return;
    final isZh = Localizations.localeOf(context).languageCode == 'zh';
    final l10n = context.l10n;
    final messenger = ScaffoldMessenger.maybeOf(context);

    setState(() => _saving = true);
    try {
      final effectiveFormat =
          _format == LyricsExportFormat.enhancedLrc && !lyrics.isSyllableSynced
          ? LyricsExportFormat.lrc
          : _format;
      final content = LyricsExporter.format(
        lyrics,
        query: widget.query,
        format: effectiveFormat,
        includeTranslation: _includeTranslation,
        includePronunciation: _includePronunciation,
        sourceLabel: _sourceName(l10n, source),
      );
      final fileName = LyricsExporter.suggestedFileName(
        widget.query,
        format: effectiveFormat,
        source: source,
      );
      final savedPath = await LyricsExporter.saveToDisk(
        content: content,
        fileName: fileName,
        extension: effectiveFormat.extension,
      );
      if (!context.mounted) return;
      if (savedPath == null) {
        setState(() => _saving = false);
        return;
      }
      Navigator.pop(context);
      AppToast.showOn(
        messenger,
        isZh ? '已下载歌词：$savedPath' : 'Lyrics saved: $savedPath',
        tone: ToastTone.success,
      );
    } catch (e) {
      debugPrint('[lyrics] Download failed: $e');
      if (mounted) setState(() => _saving = false);
      AppToast.showOn(
        messenger,
        isZh ? '下载歌词失败：$e' : 'Failed to save lyrics: $e',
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
    final canDownload = selectedLyrics != null && !_saving;
    final hasWordTimings = selectedLyrics?.isSyllableSynced ?? false;
    final hasTranslation =
        selectedLyrics?.lines.any((l) => l.translation.trim().isNotEmpty) ??
        false;
    final hasPronunciation =
        selectedLyrics?.lines.any((l) => l.pronunciation.trim().isNotEmpty) ??
        false;

    return FlutifyDialog(
      icon: const Icon(Icons.download_rounded),
      title: isZh ? '下载歌词' : 'Download lyrics',
      content: Material(
        type: MaterialType.transparency,
        child: SizedBox(
          width: 380,
          child: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Text(
                  isZh ? '选择歌词来源' : 'Select lyrics source',
                  style: theme.textTheme.labelMedium?.copyWith(
                    color: colors.onSurfaceVariant,
                  ),
                ),
                const SizedBox(height: 6),
                for (final source in _probes.keys)
                  _SourcePickRow(
                    label: _sourceName(l10n, source),
                    status: _statusLabel(l10n, _resolved[source], isZh: isZh),
                    selected: _selectedSource == source,
                    loading: !_resolved.containsKey(source),
                    available: _resolved[source]?.lyrics != null,
                    onTap: _resolved[source]?.lyrics == null
                        ? null
                        : () => setState(() => _selectedSource = source),
                  ),
                const SizedBox(height: 12),
                Text(
                  isZh ? '导出格式' : 'Format',
                  style: theme.textTheme.labelMedium?.copyWith(
                    color: colors.onSurfaceVariant,
                  ),
                ),
                const SizedBox(height: 6),
                Wrap(
                  spacing: 8,
                  runSpacing: 6,
                  children: [
                    ChoiceChip(
                      label: Text(isZh ? '标准 LRC' : 'Standard LRC'),
                      selected: _format == LyricsExportFormat.lrc,
                      onSelected: (_) =>
                          setState(() => _format = LyricsExportFormat.lrc),
                    ),
                    if (hasWordTimings)
                      ChoiceChip(
                        label: Text(isZh ? '逐字 LRC' : 'Word-synced LRC'),
                        selected: _format == LyricsExportFormat.enhancedLrc,
                        onSelected: (_) => setState(
                          () => _format = LyricsExportFormat.enhancedLrc,
                        ),
                      ),
                    ChoiceChip(
                      label: Text(isZh ? '纯文本 TXT' : 'Plain TXT'),
                      selected: _format == LyricsExportFormat.txt,
                      onSelected: (_) =>
                          setState(() => _format = LyricsExportFormat.txt),
                    ),
                  ],
                ),
                if (hasTranslation || hasPronunciation) ...[
                  const SizedBox(height: 8),
                  if (hasTranslation)
                    CheckboxListTile(
                      dense: true,
                      contentPadding: EdgeInsets.zero,
                      controlAffinity: ListTileControlAffinity.leading,
                      value: _includeTranslation,
                      title: Text(isZh ? '包含译文' : 'Include translation'),
                      onChanged: (v) =>
                          setState(() => _includeTranslation = v ?? true),
                    ),
                  if (hasPronunciation)
                    CheckboxListTile(
                      dense: true,
                      contentPadding: EdgeInsets.zero,
                      controlAffinity: ListTileControlAffinity.leading,
                      value: _includePronunciation,
                      title: Text(isZh ? '包含发音/注音' : 'Include pronunciation'),
                      onChanged: (v) =>
                          setState(() => _includePronunciation = v ?? false),
                    ),
                ],
              ],
            ),
          ),
        ),
      ),
      actions: [
        AppButton.text(
          onPressed: _saving ? null : () => Navigator.pop(context),
          child: Text(l10n.commonCancel),
        ),
        AppButton.filled(
          enabled: canDownload,
          onPressed: canDownload ? () => _download(context) : null,
          child: Text(isZh ? '下载' : 'Download'),
        ),
      ],
    );
  }
}

class _SourcePickRow extends StatelessWidget {
  final String label;
  final String status;
  final bool selected;
  final bool loading;
  final bool available;
  final VoidCallback? onTap;

  const _SourcePickRow({
    required this.label,
    required this.status,
    required this.selected,
    required this.loading,
    required this.available,
    this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final disabled = !available && !loading;
    return Opacity(
      opacity: disabled ? 0.45 : 1.0,
      child: InkWell(
        borderRadius: BorderRadius.circular(10),
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 6),
          child: Row(
            children: [
              Icon(
                selected && available
                    ? Icons.radio_button_checked_rounded
                    : Icons.radio_button_off_rounded,
                size: 20,
                color: selected && available
                    ? colors.primary
                    : colors.onSurfaceVariant,
              ),
              const SizedBox(width: 10),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(label, style: theme.textTheme.bodyMedium),
                    Text(
                      status,
                      style: theme.textTheme.bodySmall?.copyWith(
                        color: colors.onSurfaceVariant,
                      ),
                    ),
                  ],
                ),
              ),
              if (loading)
                const SizedBox(
                  width: 14,
                  height: 14,
                  child: CircularProgressIndicator(strokeWidth: 2),
                ),
            ],
          ),
        ),
      ),
    );
  }
}
