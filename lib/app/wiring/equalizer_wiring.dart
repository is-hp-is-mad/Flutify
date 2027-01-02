import 'dart:async';

import 'package:flutter/foundation.dart';

import '../../models/equalizer.dart';
import '../../providers/preferences_provider.dart';
import '../../services/audio/audio_engine.dart';
import '../../services/audio/equalizer_engine.dart';

/// Hands the equalizer of the settings to the player, now and whenever it
/// changes.
void bindEqualizer({
  required PreferencesProvider preferences,
  required AudioEngine engine,
}) {
  if (!EqualizerEngine.supported || engine is! EqualizerEngine) return;
  final equalizer = engine as EqualizerEngine;
  EqualizerCurve? sent;
  void sync() {
    final curve = preferences.prefs.equalizer.curve;
    if (curve == sent) return;
    sent = curve;
    unawaited(
      equalizer.setEqualizer(curve).catchError((Object e) {
        debugPrint('[eq] 设置失败: $e');
      }),
    );
  }

  sync();
  preferences.addListener(sync);
}
