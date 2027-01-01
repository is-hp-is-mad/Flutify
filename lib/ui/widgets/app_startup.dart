import 'dart:async';
import 'dart:io' show Platform;
import 'dart:ui' show PlatformDispatcher;

import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../core/platform/flutify_platform.dart';
import '../../core/render/ui_scale.dart';
import '../../core/utils/file_log.dart';
import '../../l10n/app_localizations.dart';
import '../../theme/md3e_theme.dart';
import '../tv/tv_remote.dart';
import 'app_button.dart';

/// Paint a frame before opening plugins or touching persistent storage. During
/// initialization only the window background is drawn; the first content page
/// goes straight into the app, and diagnostics appear only on errors.
///
/// When the watchdog fires it only shows the stuck step and diagnostics;
/// initialization itself keeps running and enters the app as usual once done.
class AppStartup extends StatefulWidget {
  const AppStartup({
    super.key,
    required this.initialize,
    this.watchdog = defaultWatchdog,
    this.restart,
  });

  final Future<Widget> Function(ValueChanged<String> reportStage) initialize;

  /// How long before showing "which step it's stuck on".
  final Duration watchdog;

  /// What the "Restart" button does; when null, Android kills the whole process
  /// and reopens, and other platforms don't show the button.
  final Future<void> Function()? restart;

  static const defaultWatchdog = Duration(seconds: 90);

  static const _restartChannel = MethodChannel('flutify/app_restart');

  /// Android: the Activity and the background media service share a cached
  /// engine, so swiping the app away and reopening reattaches to the same
  /// engine; only killing the process truly starts over (see
  /// AppRestartPlugin.kt).
  static Future<void> restartProcess() =>
      _restartChannel.invokeMethod<void>('restart');

  @override
  State<AppStartup> createState() => _AppStartupState();
}

class _AppStartupState extends State<AppStartup> {
  String _stage = 'starting';
  String? _failure;
  String? _reason;
  Widget? _app;
  Timer? _timer;
  final Stopwatch _total = Stopwatch();
  final Stopwatch _stageWatch = Stopwatch();
  bool _restarting = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) unawaited(_start());
    });
  }

  Future<void> _start() async {
    _total.start();
    _stageWatch.start();
    _timer = Timer(widget.watchdog, () {
      debugPrint(
        '[Startup] Still at $_stage after ${_total.elapsedMilliseconds}ms',
      );
      if (mounted) setState(() => _reason = _l10n.startupTimeout(_stage));
    });
    try {
      final app = await widget.initialize((stage) {
        _endStage();
        debugPrint('[Startup] $stage');
        if (mounted) _stage = stage;
      });
      _endStage();
      if (mounted) setState(() => _app = app);
      debugPrint('[Startup] Ready in ${_total.elapsedMilliseconds}ms');
    } catch (error, stack) {
      debugPrint(
        '[Startup] Failed at $_stage after ${_total.elapsedMilliseconds}ms: '
        '$error\n$stack',
      );
      if (mounted) {
        setState(() {
          _failure = '$error\n$stack';
          _reason = '$error';
        });
      }
    } finally {
      _timer?.cancel();
    }
  }

  /// Records how long the previous step took (every step's duration is logged,
  /// so the diagnostics show where it's slow).
  void _endStage() {
    if (_stage != 'starting') {
      debugPrint('[Startup] $_stage took ${_stageWatch.elapsedMilliseconds}ms');
    }
    _stageWatch.reset();
  }

  Future<void> Function()? get _restartAction {
    final custom = widget.restart;
    if (custom != null) return custom;
    if (!kIsWeb && (Platform.isAndroid || FlutifyPlatform.isOhos)) {
      return AppStartup.restartProcess;
    }
    return null;
  }

  Future<void> _restart(Future<void> Function() action) async {
    if (_restarting) return;
    setState(() => _restarting = true);
    debugPrint('[Startup] Restart requested at $_stage');
    try {
      await action();
    } catch (error) {
      debugPrint('[Startup] Restart failed: $error');
      if (mounted) setState(() => _restarting = false);
    }
  }

  Future<void> _copyDiagnostics() async {
    final log = await readLogTail().timeout(
      const Duration(seconds: 2),
      onTimeout: () => '',
    );
    await Clipboard.setData(
      ClipboardData(
        text: 'Flutify startup: $_stage\n${_failure ?? _reason}\n$log',
      ),
    );
  }

  /// The startup failure page is shown before the localization delegates are
  /// ready, so its text is picked by system locale (unsupported locales fall
  /// back to English).
  AppLocalizations get _l10n {
    final locale = PlatformDispatcher.instance.locale;
    try {
      return lookupAppLocalizations(locale);
    } catch (_) {
      return lookupAppLocalizations(const Locale('en'));
    }
  }

  @override
  void dispose() {
    _timer?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    if (_app != null) return _app!;
    final restart = _restartAction;
    return MaterialApp(
      debugShowCheckedModeBanner: false,
      theme: MD3ETheme.light,
      darkTheme: MD3ETheme.dark,
      builder: (context, child) => UiScaleMedia(child: TvRemote(child: child!)),
      home: Scaffold(
        body: _reason == null
            ? const SizedBox.expand()
            : SafeArea(
                child: Center(
                  child: SingleChildScrollView(
                    padding: const EdgeInsets.all(24),
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        const Text('Flutify', style: TextStyle(fontSize: 28)),
                        const SizedBox(height: 24),
                        Text(_l10n.startupFailed(_stage)),
                        const SizedBox(height: 12),
                        SelectableText(_reason!),
                        const SizedBox(height: 12),
                        Text(
                          restart == null
                              ? _l10n.startupCopyHint
                              : _l10n.startupRestartHint,
                        ),
                        const SizedBox(height: 12),
                        Wrap(
                          spacing: 12,
                          runSpacing: 12,
                          alignment: WrapAlignment.center,
                          children: [
                            if (restart != null)
                              AppButton.filled(
                                onPressed: _restarting
                                    ? null
                                    : () => _restart(restart),
                                child: Text(_l10n.startupRestart),
                              ),
                            AppButton.outlined(
                              onPressed: _copyDiagnostics,
                              child: Text(_l10n.startupCopyDiagnostics),
                            ),
                          ],
                        ),
                      ],
                    ),
                  ),
                ),
              ),
      ),
    );
  }
}
