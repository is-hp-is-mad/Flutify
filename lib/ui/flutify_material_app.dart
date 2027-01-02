import 'dart:io';
import 'dart:math' as math;

import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:material_3_expressive/material_3_expressive.dart' show M3ETheme;
import 'package:provider/provider.dart';

import '../core/debug_toggles.dart';
import '../core/perf_flags.dart';
import '../core/platform/flutify_platform.dart';
import '../core/platform/tv_mode.dart';
import '../core/render/frame_rate_binding.dart';
import '../core/render/ui_scale.dart';
import '../l10n/app_locale.dart';
import '../models/app_preferences.dart';
import '../models/appearance.dart';
import '../providers/appearance_provider.dart';
import '../providers/preferences_provider.dart';
import '../services/immersive/immersive_glass.dart';
import '../services/linux/linux_scale_service.dart';
import '../services/rust_backend_bridge.dart';
import '../theme/app_text_scaler.dart';
import '../theme/m3e_theme_bridge.dart';
import '../theme/md3e_theme.dart';
import '../theme/system_bars.dart';
import 'app_automation.dart';
import 'navigation/app_routes.dart';
import 'screens/main_shell.dart';
import 'screens/onboarding/onboarding_prompt.dart';
import 'shell/desktop/mac_menu_bar.dart';
import 'shell/desktop/window_frame.dart';
import 'shell/ohos/ohos_features_binding.dart';
import 'tv/tv_playback.dart';
import 'tv/tv_remote.dart';
import 'widgets/freeze_when_covered.dart';
import 'widgets/hyper_surface.dart';
import 'widgets/lyric_bridge_binding.dart';
import 'widgets/platform_features_binding.dart';
import 'widgets/playlist_sync_prompt.dart';
import 'widgets/super_screen/super_screen_display_prompt.dart';
import 'widgets/super_screen_binding.dart';
import 'widgets/taskbar_lyrics_binding.dart';
import 'widgets/update_prompt.dart';

final bool _excludeWindowsSemantics =
    Platform.isWindows && !Platform.environment.containsKey('FLUTTER_TEST');

void _onMouseNavigation(PointerDownEvent event) {
  if (event.buttons & kBackMouseButton != 0) {
    AppRoutes.navigateBack?.call();
  } else if (event.buttons & kForwardMouseButton != 0) {
    AppRoutes.navigateForward?.call();
  }
}

/// The themed [MaterialApp] at the root of the widget tree.
///
/// It reads appearance and language from the providers that [FlutifyApp]
/// installs above it, and hosts the app-wide bindings (taskbar lyrics, lyric
/// bridge, window frame, update and playlist-sync prompts).
class FlutifyMaterialApp extends StatefulWidget {
  /// Optional external driver, such as the self-test E2E runner.
  final AppAutomation? automation;

  /// Whether to open the onboarding flow after sign-in (when not done yet).
  final bool showOnboarding;

  const FlutifyMaterialApp({
    super.key,
    this.automation,
    this.showOnboarding = false,
  });

  @override
  State<FlutifyMaterialApp> createState() => _FlutifyMaterialAppState();
}

class _FlutifyMaterialAppState extends State<FlutifyMaterialApp> {
  /// Watches pop transitions on the root navigator: pages frozen while covered
  /// by a modal ([FreezeWhenCovered]) stay frozen only during the modal's exit
  /// animation and resume live painting as soon as it ends.
  final _navigatorObservers = [FreezeWhenCovered.createObserver()];

  late final AppearanceProvider _appearance;

  @override
  void initState() {
    super.initState();
    _appearance = context.read<AppearanceProvider>()..addListener(_syncUiScale);
    LinuxScaleService.scale.addListener(_onSystemScale);
    LinuxScaleService.ensureInitialized();
    UiScale.system = LinuxScaleService.scale.value;
    _syncUiScale();
    TvMode.active.addListener(_onTv);
    final automation = widget.automation;
    if (automation != null) {
      WidgetsBinding.instance.addPostFrameCallback(
        (_) => automation.onAppStarted(),
      );
    }
  }

  @override
  void dispose() {
    TvMode.active.removeListener(_onTv);
    _appearance.removeListener(_syncUiScale);
    LinuxScaleService.scale.removeListener(_onSystemScale);
    super.dispose();
  }

  void _syncUiScale() => UiScale.preference = _appearance.settings.uiScale;

  Expando<ThemeData> _tvThemes = Expando('tvTheme');
  Size _tvThemesFor = Size.zero;

  /// On a TV, toasts are small and at the top: the buttons of the player are
  /// at the bottom.
  ThemeData _theme(AppearanceProvider appearance, Brightness mode) {
    final base = appearance.theme(mode);
    if (!TvMode.isActive) return base;
    final view = View.of(context);
    final size = view.physicalSize / view.devicePixelRatio / UiScale.value;
    if (size != _tvThemesFor) {
      _tvThemesFor = size;
      _tvThemes = Expando('tvTheme');
    }
    return _tvThemes[base] ??= base.copyWith(
      snackBarTheme: base.snackBarTheme.copyWith(
        insetPadding: EdgeInsets.fromLTRB(
          math.max(0, size.width / 2 - 240),
          0,
          math.max(0, size.width / 2 - 240),
          math.max(0, size.height - 110),
        ),
      ),
    );
  }

  /// Its own size, theme and pages.
  void _onTv() {
    UiScale.refresh();
    setState(() {});
  }

  void _onSystemScale() {
    UiScale.system = LinuxScaleService.scale.value;
    // The text size below depends on it as well
    setState(() {});
  }

  /// The system's text size. Linux desktops report their fractional scaling as
  /// a text size too: [UiScale] already covers it, so it isn't applied twice.
  static TextScaler _systemTextScaler(TextScaler scaler) {
    final linux = LinuxScaleService.scale.value;
    return linux > 1.0 && (scaler.scale(1.0) - linux).abs() < 0.05
        ? TextScaler.noScaling
        : scaler;
  }

  /// HarmonyOS draws its own components in the system's color mode, so the
  /// brightness chosen in Flutify has to reach the system. Power saving draws
  /// none of them and leaves the system alone.
  static void _syncImmersiveColorMode(AppearanceSettings settings) {
    if (!FlutifyPlatform.supportsImmersiveGlass) return;
    ImmersiveGlass.instance.setColorMode(
      settings.powerSaving ? ThemeMode.system.name : settings.themeMode.name,
    );
  }

  @override
  Widget build(BuildContext context) {
    final appearance = context.watch<AppearanceProvider>();
    final settings = appearance.settings;
    FrameRateBinding.maybeInstance?.frameRateLimit = settings.frameRateLimit;
    if (settings.glassMaterial == GlassMaterial.hyper) warmUpHyperGlass();
    _syncImmersiveColorMode(settings);
    final language = context.select<PreferencesProvider, AppLanguage>(
      (p) => p.prefs.language,
    );

    return MaterialApp(
      title: 'Flutify',
      debugShowCheckedModeBanner: false,
      showPerformanceOverlay: PerfFlags.overlay,
      scrollBehavior:
          settings.glassMaterial == GlassMaterial.hyper && !TvMode.isActive
          ? const HyperScrollBehavior()
          : const MaterialScrollBehavior(),
      locale: AppLocale.localeFor(language),
      supportedLocales: AppLocale.supportedLocales,
      localizationsDelegates: AppLocale.delegates,
      themeMode: AppearanceProvider.modeOf(settings),
      darkTheme: _theme(appearance, Brightness.dark),
      theme: _theme(appearance, Brightness.light),
      themeAnimationDuration: Duration.zero,
      navigatorObservers: _navigatorObservers,
      builder: (context, child) {
        if (AppLocale.resolved(Localizations.localeOf(context))) {
          RustBackendBridge.syncLanguage();
        }
        final content = TvRemote(
          playback: TvPlayback.new,
          child: WindowFrame(child: HyperGlassWarmup(child: child!)),
        );
        return M3ETheme(
          data: m3eThemeFrom(Theme.of(context)),
          child: UiScaleMedia(
            child: DebugTogglesBinding(
              builder: (context, motionOff) {
                final media = MediaQuery.of(context);
                return MediaQuery(
                  data: media.copyWith(
                    textScaler: AppTextScaler(
                      _systemTextScaler(media.textScaler),
                      settings.fontScale,
                    ),
                    disableAnimations:
                        media.disableAnimations ||
                        settings.reduceMotion ||
                        appearance.lowPerformance ||
                        motionOff,
                  ),
                  child: AnnotatedRegion<SystemUiOverlayStyle>(
                    value: systemBarsStyle(Theme.of(context).brightness),
                    child: ExcludeSemantics(
                      excluding: _excludeWindowsSemantics,
                      child: Listener(
                        behavior: HitTestBehavior.translucent,
                        onPointerDown: _onMouseNavigation,
                        child: MacMenuBar(
                          child: TaskbarLyricsBinding(
                            child: LyricBridgeBinding(
                              child: SuperScreenBinding(
                                child: PlatformFeaturesBinding(
                                  child:
                                      widget.automation?.wrapContent(content) ??
                                      content,
                                ),
                              ),
                            ),
                          ),
                        ),
                      ),
                    ),
                  ),
                );
              },
            ),
          ),
        );
      },
      home: UpdatePromptBinding(
        child: PlaylistSyncPromptBinding(
          child: SuperScreenDisplayPrompt(
            child: OhosFeaturesBinding(
              child: widget.showOnboarding && !TvMode.isActive
                  ? const OnboardingPromptBinding(child: MainShell())
                  : const MainShell(),
            ),
          ),
        ),
      ),
    );
  }
}
