import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../../../core/platform/tv_mode.dart';
import '../../../../l10n/l10n.dart';
import '../../../../models/app_preferences.dart';
import '../../../../providers/preferences_provider.dart';
import '../../../../providers/spotify_provider.dart';
import '../../../../services/lyrics/amll_ttml_source.dart';
import '../../../../services/lyrics/lyrics_language.dart';
import '../../../widgets/app_button.dart';
import '../../../widgets/app_modal.dart';
import '../../../widgets/flutify_dialog.dart';
import '../widgets/lyrics_keep_awake_tile.dart';
import '../widgets/lyrics_particles_tile.dart';
import '../widgets/lyrics_source_order_tile.dart';
import '../widgets/settings_section.dart';
import '../widgets/settings_segmented.dart';
import '../widgets/settings_slider_tile.dart';

/// Lyrics: karaoke animation, particles, font size, alignment, current line
/// position, prefer rich lyrics, source order, AMLL mirror, translation / pronunciation
/// preferences, rhythm background, keep-awake and full-screen settings.
///
/// Applies to every lyrics view (right pane, phone lyrics panel, full-screen
/// player, immersive lyrics, including remote mode).
class LyricsSection extends StatelessWidget {
  const LyricsSection({super.key});

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final provider = context.read<PreferencesProvider>();
    final prefs = context.select<PreferencesProvider, AppPreferences>(
      (p) => p.prefs,
    );
    final immersiveScreen = context.select<PreferencesProvider, bool>(
      (p) => p.immersiveScreen,
    );
    int? cachedLyricsCount;
    try {
      cachedLyricsCount = context.select<SpotifyProvider, int>(
        (p) => p.cachedLyricsCount,
      );
    } on ProviderNotFoundException {
      cachedLyricsCount = null;
    }

    return SettingsSection(
      title: l10n.settingsLyricsSection,
      children: [
        SettingsSwitchTile(
          title: l10n.lyricsRichFeatureTitle,
          subtitle: l10n.lyricsRichFeatureSubtitle,
          value: prefs.richLyricsEnabled,
          onChanged: (v) =>
              provider.update(provider.prefs.copyWith(richLyricsEnabled: v)),
        ),
        if (prefs.richLyricsEnabled) ...[
          SettingsSwitchTile(
            title: l10n.lyricsKaraokeTitle,
            subtitle: l10n.lyricsKaraokeSubtitle,
            value: prefs.lyricsKaraoke,
            onChanged: (v) =>
                provider.update(provider.prefs.copyWith(lyricsKaraoke: v)),
          ),
          if (prefs.lyricsKaraoke && !TvMode.isActive)
            LyricsParticlesTile(
              selected: prefs.lyricsParticles,
              onChanged: (v) =>
                  provider.update(provider.prefs.copyWith(lyricsParticles: v)),
            ),
          SettingsSwitchTile(
            title: l10n.lyricsPreferRichTitle,
            subtitle: l10n.lyricsPreferRichSubtitle,
            value: prefs.lyricsPreferRich,
            onChanged: (v) =>
                provider.update(provider.prefs.copyWith(lyricsPreferRich: v)),
          ),
          SettingsSwitchTile(
            title: l10n.lyricsAutoPronunciationTitle,
            subtitle: l10n.lyricsAutoPronunciationSubtitle,
            value: prefs.lyricsAutoPronunciation,
            onChanged: (v) => provider.update(
              provider.prefs.copyWith(lyricsAutoPronunciation: v),
            ),
          ),
        ],
        SettingsSwitchTile(
          title: l10n.settingsLyricsAutoTranslate,
          subtitle: l10n.settingsLyricsAutoTranslateSubtitle,
          value: prefs.lyricsAutoTranslate,
          onChanged: (v) =>
              provider.update(provider.prefs.copyWith(lyricsAutoTranslate: v)),
        ),
        SettingsSwitchTile(
          title: l10n.settingsLyricsExcludeInterface,
          value: prefs.lyricsExcludeInterfaceLanguage,
          onChanged: (v) => provider.update(
            provider.prefs.copyWith(lyricsExcludeInterfaceLanguage: v),
          ),
        ),
        SettingsTile(
          title: l10n.settingsLyricsExcluded,
          subtitle: prefs.lyricsExcludedLanguages.isEmpty
              ? l10n.settingsLyricsExcludedHint
              : prefs.lyricsExcludedLanguages.join(', '),
          trailing: const Icon(Icons.chevron_right_rounded),
          onTap: () => _editLanguages(context, provider),
        ),
        SettingsSliderTile(
          title: l10n.settingsLyricsSize,
          value: prefs.lyricsScale,
          min: AppPreferences.minLyricsScale,
          max: AppPreferences.maxLyricsScale,
          divisions: 12,
          minIcon: Icons.text_decrease_rounded,
          maxIcon: Icons.text_increase_rounded,
          labelOf: (v) => '${(v * 100).round()}%',
          onChanged: (v) =>
              provider.update(provider.prefs.copyWith(lyricsScale: v)),
        ),
        SettingsTile(
          title: l10n.settingsLyricsAlign,
          below: SettingsSegmented<LyricsAlign>(
            values: LyricsAlign.values,
            labelOf: (v) => v == LyricsAlign.left
                ? l10n.settingsLyricsAlignLeft
                : l10n.settingsLyricsAlignCenter,
            selected: prefs.lyricsAlign,
            onChanged: (v) =>
                provider.update(provider.prefs.copyWith(lyricsAlign: v)),
          ),
        ),
        if (!TvMode.isActive)
          SettingsSliderTile(
            title: l10n.settingsLyricsFocusPosition,
            subtitle: l10n.settingsLyricsFocusPositionSubtitle,
            value: prefs.lyricsFocusPosition,
            min: AppPreferences.minLyricsFocusPosition,
            max: AppPreferences.maxLyricsFocusPosition,
            divisions: 30,
            minIcon: Icons.vertical_align_top_rounded,
            maxIcon: Icons.vertical_align_bottom_rounded,
            labelOf: (v) => '${(v * 100).round()}%',
            onChanged: (v) => provider.update(
              provider.prefs.copyWith(lyricsFocusPosition: v),
            ),
          ),
        if (!TvMode.isActive)
          SettingsSwitchTile(
            title: l10n.settingsLyricsRhythm,
            subtitle: l10n.settingsLyricsRhythmSubtitle,
            value: prefs.lyricsRhythmBackground,
            onChanged: (v) => provider.update(
              provider.prefs.copyWith(lyricsRhythmBackground: v),
            ),
          ),
        const LyricsKeepAwakeTile(),
        SettingsSwitchTile(
          title: l10n.settingsLyricsFallback,
          subtitle: l10n.settingsLyricsFallbackSubtitle,
          value: prefs.lyricsFallback,
          onChanged: (v) =>
              provider.update(provider.prefs.copyWith(lyricsFallback: v)),
        ),
        LyricsSourceOrderTile(
          order: prefs.lyricsSourceOrder,
          lrclibEnabled: prefs.lyricsFallback,
          showAmllTtml: prefs.richLyricsEnabled,
          onChanged: (order) => provider.update(
            provider.prefs.copyWith(lyricsSourceOrder: order),
          ),
        ),
        if (prefs.richLyricsEnabled)
          SettingsTile(
            title: l10n.lyricsAmllMirrorTitle,
            subtitle: prefs.amllMirrorUrl.isEmpty
                ? l10n.lyricsAmllMirrorHint
                : prefs.amllMirrorUrl,
            trailing: const Icon(Icons.chevron_right_rounded),
            onTap: () => _editAmllMirror(context, provider),
          ),
        SettingsSwitchTile(
          title: l10n.settingsLyricsBilingual,
          subtitle: l10n.settingsLyricsBilingualSubtitle,
          value: prefs.lyricsBilingual,
          onChanged: (v) =>
              provider.update(provider.prefs.copyWith(lyricsBilingual: v)),
        ),
        SettingsTile(
          title: l10n.settingsLyricsCacheTtl,
          subtitle: cachedLyricsCount == null
              ? l10n.settingsLyricsCacheTtlSubtitle
              : l10n.settingsLyricsCacheTtlSubtitleWithCount(cachedLyricsCount),
          below: SettingsSegmented<int>(
            values: AppPreferences.lyricsCacheTtlOptions,
            labelOf: (days) => days == 0
                ? l10n.settingsLyricsCacheTtlNever
                : l10n.settingsLyricsCacheTtlDays(days),
            selected: _nearestTtlOption(prefs.lyricsCacheTtlDays),
            onChanged: (days) => provider.update(
              provider.prefs.copyWith(lyricsCacheTtlDays: days),
            ),
          ),
        ),
        if (!TvMode.isActive)
          SettingsSwitchTile(
            title: l10n.settingsLyricsImmersiveScreen,
            subtitle: l10n.settingsLyricsImmersiveScreenSubtitle,
            value: immersiveScreen,
            onChanged: provider.setImmersiveScreen,
          ),
      ],
    );
  }

  static int _nearestTtlOption(int days) {
    if (days <= 0) return 0;
    const finite = [7, 14, 30, 90];
    return finite.reduce(
      (a, b) => (a - days).abs() <= (b - days).abs() ? a : b,
    );
  }

  Future<void> _editAmllMirror(
    BuildContext context,
    PreferencesProvider provider,
  ) async {
    final result = await showAppDialog<String>(
      context: context,
      builder: (_) =>
          _AmllMirrorDialog(initialUrl: provider.prefs.amllMirrorUrl),
    );
    if (context.mounted && result != null) {
      provider.update(provider.prefs.copyWith(amllMirrorUrl: result.trim()));
    }
  }

  Future<void> _editLanguages(
    BuildContext context,
    PreferencesProvider provider,
  ) async {
    var input = provider.prefs.lyricsExcludedLanguages.join(', ');
    final form = GlobalKey<FormState>();
    final l10n = context.l10n;
    final result = await showAppDialog<List<String>>(
      context: context,
      builder: (context) => FlutifyDialog(
        title: l10n.settingsLyricsExcluded,
        content: Material(
          type: MaterialType.transparency,
          child: Form(
            key: form,
            child: TextFormField(
              initialValue: input,
              onChanged: (value) => input = value,
              autofocus: true,
              decoration: InputDecoration(
                helperText: l10n.settingsLyricsExcludedHint,
                helperMaxLines: 3,
              ),
              validator: (value) =>
                  _languages(value ?? '').every(
                    (code) => RegExp(
                      r'^[a-z]{2,3}(?:-[A-Za-z]{2,4})?$',
                    ).hasMatch(code),
                  )
                  ? null
                  : l10n.settingsLyricsExcludedInvalid,
            ),
          ),
        ),
        actions: [
          AppButton.text(
            onPressed: () => Navigator.pop(context),
            child: Text(MaterialLocalizations.of(context).cancelButtonLabel),
          ),
          AppButton.filled(
            onPressed: () {
              if (form.currentState!.validate()) {
                Navigator.pop(context, _languages(input));
              }
            },
            child: Text(MaterialLocalizations.of(context).saveButtonLabel),
          ),
        ],
      ),
    );
    if (context.mounted && result != null) {
      provider.update(
        provider.prefs.copyWith(
          lyricsExcludedLanguages: List.unmodifiable(result),
        ),
      );
    }
  }

  List<String> _languages(String value) => value
      .toLowerCase()
      .split(RegExp(r'[,，\s]+'))
      .where((v) => v.isNotEmpty)
      .map((v) => v.replaceAll('_', '-'))
      .map(
        (v) => RegExp(r'^[a-z]{2,3}(?:-[a-z]{2,4})?$').hasMatch(v)
            ? LyricsLanguage.normalize(v)
            : v,
      )
      .toSet()
      .toList();
}

class _AmllMirrorDialog extends StatefulWidget {
  final String initialUrl;

  const _AmllMirrorDialog({required this.initialUrl});

  @override
  State<_AmllMirrorDialog> createState() => _AmllMirrorDialogState();
}

class _AmllMirrorDialogState extends State<_AmllMirrorDialog> {
  final _form = GlobalKey<FormState>();
  late final TextEditingController _controller = TextEditingController(
    text: widget.initialUrl,
  );

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  void _save() {
    if (_form.currentState!.validate()) {
      Navigator.pop(context, _controller.text.trim());
    }
  }

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    return FlutifyDialog(
      title: l10n.lyricsAmllMirrorTitle,
      content: Material(
        type: MaterialType.transparency,
        child: SizedBox(
          width: 420,
          child: Form(
            key: _form,
            child: TextFormField(
              key: const ValueKey('amll-mirror-url-field'),
              controller: _controller,
              autofocus: true,
              keyboardType: TextInputType.url,
              autocorrect: false,
              onFieldSubmitted: (_) => _save(),
              decoration: InputDecoration(
                hintText: 'https://amll-ttml-db.gbclstudio.cn',
                helperText: l10n.lyricsAmllMirrorSubtitle,
                helperMaxLines: 3,
                suffixIcon: ValueListenableBuilder<TextEditingValue>(
                  valueListenable: _controller,
                  builder: (context, value, _) => value.text.isEmpty
                      ? const SizedBox.shrink()
                      : IconButton(
                          tooltip: l10n.lyricsAmllMirrorReset,
                          onPressed: _controller.clear,
                          icon: const Icon(Icons.close_rounded, size: 18),
                        ),
                ),
              ),
              validator: (value) =>
                  AmllTtmlLyricsSource.isValidMirrorUrl(value ?? '')
                  ? null
                  : l10n.lyricsAmllMirrorInvalid,
            ),
          ),
        ),
      ),
      actions: [
        if (widget.initialUrl.isNotEmpty)
          AppButton.text(
            onPressed: () => Navigator.pop(context, ''),
            child: Text(l10n.lyricsAmllMirrorReset),
          ),
        AppButton.text(
          onPressed: () => Navigator.pop(context),
          child: Text(MaterialLocalizations.of(context).cancelButtonLabel),
        ),
        AppButton.filled(
          onPressed: _save,
          child: Text(MaterialLocalizations.of(context).saveButtonLabel),
        ),
      ],
    );
  }
}
