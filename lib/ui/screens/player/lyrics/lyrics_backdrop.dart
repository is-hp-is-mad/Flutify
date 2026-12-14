import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';

import '../../../../core/debug_toggles.dart';
import '../../../../providers/appearance_provider.dart';
import '../../../../theme/flutify_tokens.dart';
import '../../../widgets/apple_music_background.dart';
import '../../../widgets/liquid_artwork_background.dart';

/// The liquid background shared by every lyrics screen: flowing blurred
/// artwork + a dimming layer.
///
/// Full-screen lyrics, the full-screen player's lyrics view, the desktop
/// right-pane lyrics and immersive lyrics all use it, so they look the same.
/// Like the native Android background, it keeps flowing slowly while paused; it
/// stops only under "Reduce motion" or battery saver. The dimming layer follows
/// the app's dark / light mode (lighter dimming and a brighter background in
/// light mode), while foreground text is always white, as in Apple Music 7.0;
/// this holds even when the host page forces a dark theme.
class LyricsBackdrop extends StatelessWidget {
  final String imageUrl;
  final bool reducedEffects;

  const LyricsBackdrop({
    super.key,
    required this.imageUrl,
    this.reducedEffects = false,
  });

  @override
  Widget build(BuildContext context) {
    final dark = AppearanceProvider.brightnessOf(context) == Brightness.dark;
    if (!kIsWeb && defaultTargetPlatform == TargetPlatform.android) {
      return AppleMusicBackground(
        imageUrl: imageUrl,
        reducedEffects: reducedEffects,
        dark: dark,
      );
    }
    // Non-lyrics views (artwork / queue) show only the static blurred artwork,
    // matching reducedEffects on Android; flowing resumes when switching to
    // lyrics, which avoids constant repainting of the whole player on Windows.
    final animate =
        !context.reduceMotion &&
        !context.tokens.powerSaving &&
        !reducedEffects &&
        !DebugToggles.of(context).isOff(DebugToggle.flowingBackground);
    // Same recipe as the native Android background: black base, same rotation /
    // saturation / dimming / blur
    return LiquidArtworkBackground(
      imageUrl: imageUrl,
      animate: animate,
      dark: dark,
    );
  }
}
