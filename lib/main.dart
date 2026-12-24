import 'package:flutter/material.dart';

import 'bootstrap/app_bootstrap.dart';
import 'core/render/frame_rate_binding.dart';
import 'core/utils/bundled_licenses.dart';
import 'core/utils/error_placeholder.dart';
import 'core/utils/file_log.dart';
import 'self_test/launch_args.dart';
import 'services/input/mouse_navigation_channel.dart';
import 'services/super_screen/super_screen_channel.dart';
import 'ui/navigation/app_routes.dart';
import 'ui/super_screen_mirror_app.dart';
import 'ui/widgets/app_startup.dart';

export 'app/flutify_app.dart';

Future<void> main(List<String> args) async {
  // The engine behind another display: only draws lyrics, and has none of the
  // plugins the start below needs
  if (args.contains(MethodChannelSuperScreen.mirrorArgument)) {
    runSuperScreenMirror();
    return;
  }
  // Must be created before any other binding: the frame rate cap takes effect
  // at the frame scheduling entry point
  FrameRateBinding.ensureInitialized();
  // The decoded image cache defaults to 1000 images / 100 MiB. Covers are all
  // decoded at display size (see CoverImage), so 400 images / 64 MiB is
  // enough and lowers the resident memory cap by about a third.
  PaintingBinding.instance.imageCache
    ..maximumSize = 400
    ..maximumSizeBytes = 64 << 20;
  installFileLog();
  installErrorPlaceholder();
  registerBundledLicenses();
  installMacOSMouseNavigation(
    onBack: () => AppRoutes.navigateBack?.call(),
    onForward: () => AppRoutes.navigateForward?.call(),
  );
  // Only self-test builds recognize --mock / --self-test-e2e; other builds
  // ignore them and keep LaunchArgs.none.
  final launchArgs = LaunchArgs.parse(args);
  runApp(
    AppStartup(
      initialize: (reportStage) =>
          initializeFlutifyApp(reportStage, launchArgs),
    ),
  );
}
