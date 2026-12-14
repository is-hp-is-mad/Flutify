import '../models/update_release.dart';

/// Launch arguments specific to self-test builds.
///
/// Non-self-test builds (e.g. stable / beta) ignore all test arguments, so
/// even if a user passes `--mock` on desktop or via an Android Intent, they
/// never end up in mock mode by accident.
class LaunchArgs {
  /// Enters sign-in-free mock mode, where every feature except real audio
  /// streams can be browsed and used freely.
  final bool mockMode;

  /// With `--self-test-e2e=<dir>`, automatically runs the full UI +
  /// performance E2E test suite.
  final String? e2eOutputDir;

  const LaunchArgs({this.mockMode = false, this.e2eOutputDir});

  static const LaunchArgs none = LaunchArgs();

  /// Parses command-line arguments (or entry arguments converted from an
  /// Android Intent).
  ///
  /// [isSelfTest] defaults to the compile-time channel
  /// `UpdateVersion.isSelfTestBuild` (can be overridden in unit tests).
  factory LaunchArgs.parse(List<String> args, {bool? isSelfTest}) {
    final allowed = isSelfTest ?? UpdateVersion.isSelfTestBuild;
    if (!allowed || args.isEmpty) return LaunchArgs.none;

    var mock = false;
    String? e2eDir;

    for (var i = 0; i < args.length; i++) {
      final raw = args[i].trim();
      if (raw.isEmpty) continue;
      // Unrelated system arguments injected by macOS Finder / Xcode; ignore
      // them.
      if (raw.startsWith('-psn_') || raw == '-NSDocumentRevisionsDebugMode') {
        continue;
      }
      if (raw == '--mock' || raw == '--mock=true' || raw == '--flutify-mock') {
        mock = true;
      } else if (raw.startsWith('--self-test-e2e=')) {
        final value = raw.substring('--self-test-e2e='.length).trim();
        if (value.isNotEmpty) {
          e2eDir = value;
          mock = true;
        }
      } else if (raw == '--self-test-e2e' && i + 1 < args.length) {
        final next = args[++i].trim();
        if (next.isNotEmpty) {
          e2eDir = next;
          mock = true;
        }
      }
    }

    if (!mock && e2eDir == null) return LaunchArgs.none;
    return LaunchArgs(mockMode: mock, e2eOutputDir: e2eDir);
  }
}
