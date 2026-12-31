import 'dart:io';

import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:material_3_expressive/material_3_expressive.dart' show M3ETheme;
import 'package:provider/provider.dart';

import '../core/debug_toggles.dart';
import '../core/perf_flags.dart';
import '../core/platform/flutify_platform.dart';
import '../core/render/frame_rate_binding.dart';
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
import 'widgets/freeze_when_covered.dart';
import 'widgets/hyper_surface.dart';
import 'widgets/lyric_bridge_binding.dart';
import 'widgets/next_stage_notice.dart';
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

  @override
  void initState() {
    super.initState();
    LinuxScaleService.ensureInitialized();
    final automation = widget.automation;
    if (automation != null) {
      WidgetsBinding.instance.addPostFrameCallback(
        (_) => automation.onAppStarted(),
      );
    }
  }

  /// HarmonyOS draws its own components in the system's color mode, so the
  /// brightness chosen in Flutify has to reach the system. Any other material
  /// leaves the system alone.
  static void _syncImmersiveColorMode(AppearanceSettings settings) {
    if (!FlutifyPlatform.supportsImmersiveGlass) return;
    ImmersiveGlass.instance.setColorMode(
      settings.glassMaterial == GlassMaterial.immersive && !settings.powerSaving
          ? settings.themeMode.name
          : ThemeMode.system.name,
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
      scrollBehavior: settings.glassMaterial == GlassMaterial.hyper
          ? const HyperScrollBehavior()
          : const MaterialScrollBehavior(),
      locale: AppLocale.localeFor(language),
      supportedLocales: AppLocale.supportedLocales,
      localizationsDelegates: AppLocale.delegates,
      themeMode: settings.themeMode,
      darkTheme: appearance.theme(Brightness.dark),
      theme: appearance.theme(Brightness.light),
      themeAnimationDuration: Duration.zero,
      navigatorObservers: _navigatorObservers,
      builder: (context, child) {
        if (AppLocale.resolved(Localizations.localeOf(context))) {
          RustBackendBridge.syncLanguage();
        }
        final media = MediaQuery.of(context);
        final content = WindowFrame(child: HyperGlassWarmup(child: child!));
        return DebugTogglesBinding(
          builder: (context, motionOff) {
            return ValueListenableBuilder<double>(
              valueListenable: LinuxScaleService.scale,
              builder: (context, linuxScale, _) {
                final baseTextScaler =
                    linuxScale > 1.0 &&
                        (media.textScaler.scale(1.0) - linuxScale).abs() < 0.05
                    ? TextScaler.noScaling
                    : media.textScaler;
                final scaledMedia = linuxScale > 1.0
                    ? media.copyWith(
                        size: Size(
                          media.size.width / linuxScale,
                          media.size.height / linuxScale,
                        ),
                        devicePixelRatio: media.devicePixelRatio * linuxScale,
                        padding: media.padding / linuxScale,
                        viewInsets: media.viewInsets / linuxScale,
                        viewPadding: media.viewPadding / linuxScale,
                        textScaler: AppTextScaler(
                          baseTextScaler,
                          settings.fontScale,
                        ),
                        disableAnimations:
                            media.disableAnimations ||
                            settings.reduceMotion ||
                            motionOff,
                      )
                    : media.copyWith(
                        textScaler: AppTextScaler(
                          media.textScaler,
                          settings.fontScale,
                        ),
                        disableAnimations:
                            media.disableAnimations ||
                            settings.reduceMotion ||
                            motionOff,
                      );

                final appTree = M3ETheme(
                  data: m3eThemeFrom(Theme.of(context)),
                  child: MediaQuery(
                    data: scaledMedia,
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
                                        widget.automation?.wrapContent(
                                          content,
                                        ) ??
                                        content,
                                  ),
                                ),
                              ),
                            ),
                          ),
                        ),
                      ),
                    ),
                  ),
                );

                if (linuxScale <= 1.0) return appTree;
                return LayoutBuilder(
                  builder: (context, constraints) {
                    final logicalWidth = constraints.maxWidth / linuxScale;
                    final logicalHeight = constraints.maxHeight / linuxScale;
                    return OverflowBox(
                      alignment: Alignment.topLeft,
                      minWidth: logicalWidth,
                      maxWidth: logicalWidth,
                      minHeight: logicalHeight,
                      maxHeight: logicalHeight,
                      child: Transform.scale(
                        scale: linuxScale,
                        alignment: Alignment.topLeft,
                        child: appTree,
                      ),
                    );
                  },
                );
              },
            );
          },
        );
      },
      home: UpdatePromptBinding(
        child: PlaylistSyncPromptBinding(
          child: SuperScreenDisplayPrompt(
            child: OhosFeaturesBinding(
              child: widget.showOnboarding
                  ? const NextStageNoticeBinding(
                      child: OnboardingPromptBinding(child: MainShell()),
                    )
                  : const MainShell(),
            ),
          ),
        ),
      ),
    );
  }
}
