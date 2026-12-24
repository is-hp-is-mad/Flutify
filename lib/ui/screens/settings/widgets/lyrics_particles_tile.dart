import 'package:flutter/material.dart';

import '../../../../l10n/l10n.dart';
import '../../../../models/lyrics_particles.dart';
import 'settings_section.dart';
import 'settings_segmented.dart';

/// How many light specks rise from word-by-word lyrics. The lyrics screen and
/// the super screen each keep their own choice.
class LyricsParticlesTile extends StatelessWidget {
  final LyricsParticles selected;
  final ValueChanged<LyricsParticles> onChanged;

  const LyricsParticlesTile({
    super.key,
    required this.selected,
    required this.onChanged,
  });

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    return SettingsTile(
      title: l10n.lyricsParticlesTitle,
      subtitle: l10n.lyricsParticlesSubtitle,
      below: SettingsSegmented<LyricsParticles>(
        values: LyricsParticles.values,
        labelOf: (v) => switch (v) {
          LyricsParticles.off => l10n.lyricsParticlesOff,
          LyricsParticles.few => l10n.lyricsParticlesFew,
          LyricsParticles.medium => l10n.lyricsParticlesMedium,
          LyricsParticles.many => l10n.lyricsParticlesMany,
        },
        selected: selected,
        onChanged: onChanged,
      ),
    );
  }
}
