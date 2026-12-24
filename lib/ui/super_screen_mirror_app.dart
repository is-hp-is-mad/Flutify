import 'package:flutter/material.dart';

import '../l10n/app_locale.dart';
import '../l10n/l10n.dart';
import '../services/super_screen/super_screen_channel.dart';
import '../services/super_screen/super_screen_state.dart';
import '../theme/md3e_typography.dart';
import 'widgets/liquid_artwork_background.dart';
import 'widgets/super_screen/super_screen_gestures.dart';
import 'widgets/super_screen/super_screen_view.dart';

/// Runs in the engine behind another display, started with
/// [MethodChannelSuperScreen.mirrorArgument].
///
/// That engine has none of the app's plugins, services or providers: it only
/// draws what the app sends it (see [SuperScreenMirrorChannel]).
void runSuperScreenMirror() {
  WidgetsFlutterBinding.ensureInitialized();
  final state = SuperScreenState();
  final channel = SuperScreenMirrorChannel();
  runApp(SuperScreenMirrorApp(state: state, onCommand: channel.command));
  channel.attach(state);
}

class SuperScreenMirrorApp extends StatelessWidget {
  final SuperScreenState state;

  /// Passes on what the user did here; it applies to every display.
  final ValueChanged<SuperScreenCommand> onCommand;

  const SuperScreenMirrorApp({
    super.key,
    required this.state,
    required this.onCommand,
  });

  /// The app's language, or null (the system's) until the app has sent it.
  static Locale? _localeOf(String tag) {
    if (tag.isEmpty) return null;
    final parts = tag.split('-');
    return Locale.fromSubtags(
      languageCode: parts.first,
      scriptCode: parts.where((p) => p.length == 4).firstOrNull,
      countryCode: parts.skip(1).where((p) => p.length == 2).firstOrNull,
    );
  }

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: state,
    builder: (context, _) => MaterialApp(
      title: 'Flutify',
      debugShowCheckedModeBanner: false,
      locale: _localeOf(state.locale),
      supportedLocales: AppLocale.supportedLocales,
      localizationsDelegates: AppLocale.delegates,
      theme: ThemeData(
        brightness: Brightness.dark,
        fontFamily: MD3ETypography.fontFamily,
      ),
      home: _Mirror(state: state, onCommand: onCommand),
    ),
  );
}

class _Mirror extends StatelessWidget {
  final SuperScreenState state;
  final ValueChanged<SuperScreenCommand> onCommand;

  const _Mirror({required this.state, required this.onCommand});

  @override
  Widget build(BuildContext context) {
    final art = state.art;
    return Material(
      color: Colors.black,
      child: SuperScreenGestures(
        onCommand: onCommand,
        shortcuts: state.shortcuts,
        rear: state.rear,
        child: SuperScreenView(
          state: state,
          idleText: context.l10n.superScreenOpenApp,
          backdrop: LiquidArtworkBackground(
            image: art == null ? null : MemoryImage(art),
            animate: !state.reduceMotion,
          ),
        ),
      ),
    );
  }
}
