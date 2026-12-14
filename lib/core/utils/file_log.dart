import 'dart:io';

import 'package:flutter/foundation.dart';

/// Writes both `debugPrint` output and global uncaught exceptions to the log
/// file `<system temp dir>/flutify.log` (`%TEMP%` on Windows, the app cache
/// directory on Android). There is no console when launched by double-click /
/// from the taskbar or on a phone, so this is the only way to debug.
///
/// On every launch the previous log is rotated to `flutify.prev.log` and a new
/// `flutify.log` is created; writing stops once a single run passes 8 MB, so
/// long sessions do not bloat the file.
void installFileLog() {
  _rotatePreviousLog();
  final IOSink sink;
  try {
    sink = logFile.openWrite(mode: FileMode.write);
  } catch (_) {
    return;
  }
  _sink = sink;
  _failed = false;
  _written = 0;
  // openWrite reports filesystem failures asynchronously through done.
  // Logging must not turn a recoverable startup error into an unhandled error.
  sink.done.catchError((Object _) {
    _failed = true;
    if (identical(_sink, sink)) _sink = null;
  });

  final original = debugPrint;
  debugPrint = (String? message, {int? wrapWidth}) {
    original(message, wrapWidth: wrapWidth);
    if (message == null) return;
    _appendLogLine('LOG', message);

    // If the message contains common error keywords, record the stack trace
    // to make debugging easier
    if (message.contains('失败') ||
        message.contains('错误') ||
        message.contains('异常') ||
        message.toLowerCase().contains('error') ||
        message.toLowerCase().contains('fail')) {
      _appendLogLine('STACK', StackTrace.current.toString());
    }
  };

  _installGlobalErrorHooks();
}

IOSink? _sink;
bool _failed = false;
int _written = 0;
bool _errorHooksInstalled = false;
const int _maxLogBytes = 8 * 1024 * 1024;

void _rotatePreviousLog() {
  try {
    final current = logFile;
    if (!current.existsSync() || current.lengthSync() <= 0) return;
    final prev = previousLogFile;
    if (prev.existsSync()) prev.deleteSync();
    current.renameSync(prev.path);
  } catch (_) {}
}

void _appendLogLine(String level, String message) {
  final sink = _sink;
  if (sink == null || _written > _maxLogBytes || _failed) return;
  final now = DateTime.now().toIso8601String();
  final line = '$now [$level] $message\n';
  _written += line.length;
  sink.write(line);
}

void _installGlobalErrorHooks() {
  if (_errorHooksInstalled) return;
  _errorHooksInstalled = true;

  final prevFlutterError = FlutterError.onError;
  FlutterError.onError = (FlutterErrorDetails details) {
    _appendLogLine(
      'FlutterError',
      '${details.exceptionAsString()}\n${details.stack ?? StackTrace.empty}',
    );
    prevFlutterError?.call(details);
  };

  final prevPlatformError = PlatformDispatcher.instance.onError;
  PlatformDispatcher.instance.onError = (Object error, StackTrace stack) {
    _appendLogLine('UncaughtError', '$error\n$stack');
    if (prevPlatformError != null) {
      return prevPlatformError(error, stack);
    }
    return false;
  };
}

/// Log file of the current run.
File get logFile =>
    File('${Directory.systemTemp.path}${Platform.pathSeparator}flutify.log');

/// Log file of the previous run (so the scene can still be traced after a
/// crash and restart).
File get previousLogFile => File(
  '${Directory.systemTemp.path}${Platform.pathSeparator}flutify.prev.log',
);

/// Reads at most [maxChars] characters from the end of the log (flushing the
/// buffer to disk first), for "Copy log"; returns an empty string when there
/// is no log.
Future<String> readLogTail({int maxChars = 200 * 1024}) async {
  try {
    await _sink?.flush();
    final text = await logFile.readAsString();
    return text.length <= maxChars
        ? text
        : text.substring(text.length - maxChars);
  } catch (_) {
    return '';
  }
}

/// Reads the full log (including `flutify.prev.log` left from the previous
/// run plus the current run's log), for exporting to a file.
Future<String> readFullLog({bool includePrevious = true}) async {
  try {
    await _sink?.flush();
  } catch (_) {}
  final buffer = StringBuffer();
  if (includePrevious) {
    try {
      if (await previousLogFile.exists()) {
        final prev = await previousLogFile.readAsString();
        if (prev.trim().isNotEmpty) {
          buffer.writeln('===== Previous Session (flutify.prev.log) =====');
          buffer.writeln(prev.trimRight());
          buffer.writeln();
        }
      }
    } catch (_) {}
  }
  try {
    if (await logFile.exists()) {
      final current = await logFile.readAsString();
      if (current.trim().isNotEmpty) {
        if (buffer.isNotEmpty) {
          buffer.writeln('===== Current Session (flutify.log) =====');
        }
        buffer.writeln(current.trimRight());
      }
    }
  } catch (_) {}
  return buffer.toString();
}
