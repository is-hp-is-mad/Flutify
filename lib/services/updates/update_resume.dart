import 'dart:io';

import '../../core/constants/app_info.dart';
import '../storage/update_state_store.dart';

/// Auto-resume after an update: if something is playing when "Install
/// update" is tapped, a marker is recorded; the new version consumes it at
/// startup.
///
/// - Windows: the update script / installer relaunches Flutify right after
///   installing; the time limit is relaxed to 10 minutes (UAC prompt,
///   installer time);
/// - Android: the system installer does not reopen the app when done; resume
///   if the user reopens it within 5 minutes;
/// - macOS / Linux: no in-app install; tapping update only opens the release
///   page, and downloading, replacing, and reopening are all manual; the time
///   limit is 30 minutes;
/// - Only resume if the version actually changed: if the user cancels in the
///   system installer and opens the old version a bit later, music should
///   not start out of nowhere;
/// - The marker is single-use: it is cleared at startup whether or not
///   playback resumes.
class UpdateResume {
  UpdateResume(
    this._store, {
    String? currentVersion,
    DateTime Function()? now,
    Duration? window,
  }) : _currentVersion = currentVersion ?? AppInfo.releaseTag,
       _now = now ?? DateTime.now,
       window = window ?? defaultWindow;

  final UpdateStateStore _store;
  final String _currentVersion;
  final DateTime Function() _now;

  /// Longest interval from tapping update to the new version starting.
  final Duration window;

  static Duration get defaultWindow {
    if (Platform.isAndroid) return const Duration(minutes: 5);
    if (Platform.isWindows) return const Duration(minutes: 10);
    return const Duration(minutes: 30);
  }

  /// Called before installing (or opening the release page for a manual
  /// update); the caller first checks that something is playing and has saved
  /// the playback session.
  Future<void> mark() => _store.setResumeAfterUpdate(
    _now().millisecondsSinceEpoch,
    _currentVersion,
  );

  /// Called once at startup: clears any marker; returns true if the version
  /// changed and it is within the time limit.
  Future<bool> consume() async {
    final at = _store.resumeAfterUpdateAt;
    if (at == null) return false;
    final from = _store.resumeAfterUpdateFrom;
    await _store.clearResumeAfterUpdate();
    if (from == _currentVersion) return false;
    final elapsed = _now().difference(DateTime.fromMillisecondsSinceEpoch(at));
    return !elapsed.isNegative && elapsed <= window;
  }
}
