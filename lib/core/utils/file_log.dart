import 'dart:async';
import 'dart:convert';
import 'dart:ffi' as ffi;
import 'dart:io';

import 'package:flutter/foundation.dart';

import '../platform/flutify_platform.dart';

/// Diagnostic log categories written alongside the combined `flutify.log`.
enum LogCategory {
  /// Combined log containing every line (kept as `flutify.log` for
  /// backwards compatibility).
  all('flutify'),

  /// Decryption, DRM, Widevine / FairPlay, PlayPlay v5 key & AES-CTR logs.
  decrypt('decrypt'),

  /// HTTP / HTTP2, auth, OAuth, token, proxy, gateway, and API requests.
  network('network'),

  /// Frame timings, shaders, glass/blur, lyrics layout, canvas, and Flutter UI.
  render('render'),

  /// Playback queue, audio engine, prefetch, and system media controls.
  playback('playback'),

  /// General application logs that do not belong to the categories above.
  other('other');

  final String stem;
  const LogCategory(this.stem);

  String get fileName => '$stem.log';
  String get previousFileName => '$stem.prev.log';
}

/// Writes both `debugPrint` output and global uncaught exceptions to
/// categorized log files (`flutify.log`, `decrypt.log`, `network.log`,
/// `render.log`, `playback.log`, `other.log`) inside [logDirectory].
///
/// On every launch previous logs are rotated to `<stem>.prev.log` and new logs
/// are created; writing stops once a file passes its per-run byte cap.
void installFileLog({Directory? directory}) {
  if (directory != null) {
    _logDirectory = directory;
  }
  _rustLogActive = _RustFileLog.init(_logDirectory.path);
  if (!_rustLogActive) {
    _openAllSinks(rotate: true);
  }

  if (!_debugPrintHooked) {
    _debugPrintHooked = true;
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
  }

  _installGlobalErrorHooks();
}

Directory _logDirectory = Directory.systemTemp;
bool _rustLogActive = false;
final Map<LogCategory, IOSink> _sinks = {};
final Map<LogCategory, int> _writtenBytes = {};
final Set<LogCategory> _failedCategories = {};
bool _debugPrintHooked = false;
bool _errorHooksInstalled = false;
const int _maxAllLogBytes = 8 * 1024 * 1024;
const int _maxCategoryLogBytes = 4 * 1024 * 1024;

/// Directory where all current-run and previous-run log files are stored.
Directory get logDirectory => _logDirectory;

/// Switches the active log directory at runtime (for example, once Android
/// external storage or `Download/Flutify/logs` becomes available), migrating
/// any bytes already logged during early startup so nothing is lost.
Future<bool> setLogDirectory(Directory nextDir) async {
  if (nextDir.path == _logDirectory.path) return true;
  if (_rustLogActive) {
    final ok = _RustFileLog.setDir(nextDir.path);
    if (ok) {
      _logDirectory = nextDir;
      return true;
    }
    return false;
  }
  try {
    await nextDir.create(recursive: true);
    // Verify writability before closing current sinks.
    final probe = File(
      '${nextDir.path}${Platform.pathSeparator}.flutify_log_probe',
    );
    await probe.writeAsString('ok', flush: true);
    try {
      await probe.delete();
    } catch (_) {}
  } catch (_) {
    return false;
  }

  final oldDir = _logDirectory;
  await _closeAllSinks();

  // Copy existing current-session logs into the new directory before reopening
  // in append mode, so early startup lines are preserved.
  for (final cat in LogCategory.values) {
    try {
      final oldFile = File(
        '${oldDir.path}${Platform.pathSeparator}${cat.fileName}',
      );
      if (oldFile.existsSync() && oldFile.lengthSync() > 0) {
        final newFile = File(
          '${nextDir.path}${Platform.pathSeparator}${cat.fileName}',
        );
        final prevFile = File(
          '${nextDir.path}${Platform.pathSeparator}${cat.previousFileName}',
        );
        if (newFile.existsSync() && newFile.lengthSync() > 0) {
          if (prevFile.existsSync()) prevFile.deleteSync();
          newFile.renameSync(prevFile.path);
        }
        await oldFile.copy(newFile.path);
      }
    } catch (_) {}
  }

  _logDirectory = nextDir;
  _openAllSinks(rotate: false, append: true);
  return true;
}

Future<void> _closeAllSinks() async {
  final sinks = _sinks.values.toList();
  _sinks.clear();
  for (final sink in sinks) {
    try {
      await sink.flush();
      await sink.close();
    } catch (_) {}
  }
}

void _openAllSinks({required bool rotate, bool append = false}) {
  try {
    _logDirectory.createSync(recursive: true);
  } catch (_) {
    return;
  }
  _failedCategories.clear();
  for (final cat in LogCategory.values) {
    if (rotate) _rotatePreviousLog(cat);
    try {
      final file = logFileFor(cat);
      final sink = file.openWrite(
        mode: append ? FileMode.append : FileMode.write,
      );
      _sinks[cat] = sink;
      _writtenBytes[cat] = append && file.existsSync() ? file.lengthSync() : 0;
      sink.done.catchError((Object _) {
        _failedCategories.add(cat);
        if (identical(_sinks[cat], sink)) _sinks.remove(cat);
      });
    } catch (_) {
      _failedCategories.add(cat);
    }
  }
}

void _rotatePreviousLog(LogCategory category) {
  try {
    final current = logFileFor(category);
    if (!current.existsSync() || current.lengthSync() <= 0) return;
    final prev = previousLogFileFor(category);
    if (prev.existsSync()) prev.deleteSync();
    current.renameSync(prev.path);
  } catch (_) {}
}

/// Classifies a log entry into its dedicated diagnostic category.
LogCategory classifyLogCategory(String level, String message) {
  if (level == 'FlutterError') return LogCategory.render;
  final lower = message.toLowerCase();

  // 1. Decryption / DRM / PlayPlay / key exchange
  if (lower.contains('[playplay') ||
      lower.contains('[eme') ||
      lower.contains('[drm') ||
      lower.contains('[widevine') ||
      lower.contains('[fairplay') ||
      lower.contains('[license') ||
      lower.contains('decrypt') ||
      lower.contains('widevine') ||
      lower.contains('playplay') ||
      lower.contains('key_exchange') ||
      lower.contains('cenc') ||
      lower.contains('cdm')) {
    return LogCategory.decrypt;
  }

  // 2. Network / HTTP / auth / OAuth / proxy / Connect / API
  if (lower.contains('[http') ||
      lower.contains('[net') ||
      lower.contains('[proxy') ||
      lower.contains('[auth') ||
      lower.contains('[desktop-auth') ||
      lower.contains('[web-token') ||
      lower.contains('[connect') ||
      lower.contains('[gateway') ||
      lower.contains('[region') ||
      lower.contains('[api') ||
      lower.contains('[pathfinder') ||
      lower.contains('spclient') ||
      lower.contains('accounts.spotify.com') ||
      lower.contains('dpop') ||
      lower.contains('oauth')) {
    return LogCategory.network;
  }

  // 3. Rendering / frames / shaders / glass / lyrics / canvas / super-screen
  if (lower.contains('[frame') ||
      lower.contains('[render') ||
      lower.contains('[shader') ||
      lower.contains('[glass') ||
      lower.contains('[lyrics') ||
      lower.contains('[super') ||
      lower.contains('[taskbar') ||
      lower.contains('[canvas') ||
      lower.contains('[motion') ||
      lower.contains('[apple_music') ||
      lower.contains('renderflex') ||
      lower.contains('overflowed')) {
    return LogCategory.render;
  }

  // 4. Playback / audio engine / prefetch / media controls
  if (lower.contains('[playback') ||
      lower.contains('[audio') ||
      lower.contains('[media') ||
      lower.contains('[prefetch') ||
      message.contains('[起播]')) {
    return LogCategory.playback;
  }

  return LogCategory.other;
}

void _writeToCategory(LogCategory cat, String line) {
  final sink = _sinks[cat];
  final limit = cat == LogCategory.all ? _maxAllLogBytes : _maxCategoryLogBytes;
  final written = _writtenBytes[cat] ?? 0;
  if (sink == null || written > limit || _failedCategories.contains(cat)) {
    return;
  }
  _writtenBytes[cat] = written + line.length;
  sink.write(line);
}

void _appendLogLine(String level, String message) {
  if (_rustLogActive) {
    _RustFileLog.write(level, message);
    return;
  }
  final now = DateTime.now().toIso8601String();
  final line = '$now [$level] $message\n';
  _writeToCategory(LogCategory.all, line);
  final cat = classifyLogCategory(level, message);
  if (cat != LogCategory.all) {
    _writeToCategory(cat, line);
  }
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

/// Log file for a specific [category] in the current run.
File logFileFor(LogCategory category) =>
    File('${_logDirectory.path}${Platform.pathSeparator}${category.fileName}');

/// Log file for a specific [category] from the previous run.
File previousLogFileFor(LogCategory category) => File(
  '${_logDirectory.path}${Platform.pathSeparator}${category.previousFileName}',
);

/// Combined log file of the current run.
File get logFile => logFileFor(LogCategory.all);

/// Combined log file of the previous run (so the scene can still be traced
/// after a crash and restart).
File get previousLogFile => previousLogFileFor(LogCategory.all);

/// Reads at most [maxChars] characters from the end of the log (flushing the
/// buffer to disk first), for "Copy log"; returns an empty string when there
/// is no log.
Future<String> readLogTail({
  int maxChars = 200 * 1024,
  LogCategory category = LogCategory.all,
}) async {
  try {
    if (_rustLogActive) {
      _RustFileLog.flush();
    } else {
      await _sinks[category]?.flush();
    }
    final text = await logFileFor(category).readAsString();
    return text.length <= maxChars
        ? text
        : text.substring(text.length - maxChars);
  } catch (_) {
    return '';
  }
}

/// Reads the full log for [category] (including `<stem>.prev.log` from the
/// previous run plus the current run's log), for exporting to a file.
Future<String> readCategoryLog(
  LogCategory category, {
  bool includePrevious = true,
}) async {
  try {
    if (_rustLogActive) {
      _RustFileLog.flush();
    } else {
      await _sinks[category]?.flush();
    }
  } catch (_) {}
  final buffer = StringBuffer();
  final prevFile = previousLogFileFor(category);
  final currFile = logFileFor(category);
  if (includePrevious) {
    try {
      if (await prevFile.exists()) {
        final prev = await prevFile.readAsString();
        if (prev.trim().isNotEmpty) {
          buffer.writeln(
            '===== Previous Session (${category.previousFileName}) =====',
          );
          buffer.writeln(prev.trimRight());
          buffer.writeln();
        }
      }
    } catch (_) {}
  }
  try {
    if (await currFile.exists()) {
      final current = await currFile.readAsString();
      if (current.trim().isNotEmpty) {
        if (buffer.isNotEmpty) {
          buffer.writeln('===== Current Session (${category.fileName}) =====');
        }
        buffer.writeln(current.trimRight());
      }
    }
  } catch (_) {}
  return buffer.toString();
}

/// Reads the full combined log (including `flutify.prev.log` left from the
/// previous run plus the current run's log), for exporting to a file.
Future<String> readFullLog({bool includePrevious = true}) =>
    readCategoryLog(LogCategory.all, includePrevious: includePrevious);

typedef _LogStrNative = ffi.Int32 Function(ffi.Pointer<ffi.Uint8>);
typedef _LogStrDart = int Function(ffi.Pointer<ffi.Uint8>);
typedef _LogWriteNative =
    ffi.Void Function(ffi.Pointer<ffi.Uint8>, ffi.Pointer<ffi.Uint8>);
typedef _LogWriteDart =
    void Function(ffi.Pointer<ffi.Uint8>, ffi.Pointer<ffi.Uint8>);
typedef _LogFlushNative = ffi.Void Function();
typedef _LogFlushDart = void Function();

/// Thin C-ABI bridge to `rust_lib_flutify`'s buffered categorized logger.
class _RustFileLog {
  static ffi.DynamicLibrary? _lib;
  static bool _triedOpen = false;
  static _LogStrDart? _initFn;
  static _LogStrDart? _setDirFn;
  static _LogWriteDart? _writeFn;
  static _LogFlushDart? _flushFn;

  static bool _ensureLoaded() {
    if (_triedOpen) return _lib != null;
    _triedOpen = true;
    if (kIsWeb || FlutifyPlatform.isTest) return false;
    try {
      ffi.DynamicLibrary? lib;
      if (Platform.isIOS) {
        lib = ffi.DynamicLibrary.process();
      } else if (Platform.isWindows) {
        final exeDir = File(Platform.resolvedExecutable).parent.path;
        for (final path in [
          '$exeDir${Platform.pathSeparator}rust_lib_flutify.dll',
          'rust_lib_flutify.dll',
        ]) {
          try {
            lib = ffi.DynamicLibrary.open(path);
            break;
          } catch (_) {}
        }
      } else if (Platform.isMacOS) {
        for (final path in [
          'rust_builder.framework/rust_builder',
          'librust_lib_flutify.dylib',
        ]) {
          try {
            lib = ffi.DynamicLibrary.open(path);
            break;
          } catch (_) {}
        }
      } else {
        lib = ffi.DynamicLibrary.open('librust_lib_flutify.so');
      }
      if (lib == null) return false;
      _initFn = lib.lookupFunction<_LogStrNative, _LogStrDart>(
        'flutify_log_init',
      );
      _setDirFn = lib.lookupFunction<_LogStrNative, _LogStrDart>(
        'flutify_log_set_dir',
      );
      _writeFn = lib.lookupFunction<_LogWriteNative, _LogWriteDart>(
        'flutify_log_write',
      );
      _flushFn = lib.lookupFunction<_LogFlushNative, _LogFlushDart>(
        'flutify_log_flush',
      );
      _lib = lib;
      return true;
    } catch (_) {
      _lib = null;
      return false;
    }
  }

  static ffi.Pointer<ffi.Uint8> _allocCString(String s) {
    final encoded = utf8.encode(s);
    final crt = Platform.isWindows
        ? ffi.DynamicLibrary.open('ucrtbase.dll')
        : ffi.DynamicLibrary.process();
    final mallocFn = crt
        .lookupFunction<
          ffi.Pointer<ffi.Uint8> Function(ffi.IntPtr),
          ffi.Pointer<ffi.Uint8> Function(int)
        >('malloc');
    final ptr = mallocFn(encoded.length + 1);
    final view = ptr.asTypedList(encoded.length + 1);
    view.setAll(0, encoded);
    view[encoded.length] = 0;
    return ptr;
  }

  static void _free(ffi.Pointer<ffi.Uint8> ptr) {
    if (ptr == ffi.nullptr) return;
    final crt = Platform.isWindows
        ? ffi.DynamicLibrary.open('ucrtbase.dll')
        : ffi.DynamicLibrary.process();
    final freeFn = crt
        .lookupFunction<
          ffi.Void Function(ffi.Pointer<ffi.Uint8>),
          void Function(ffi.Pointer<ffi.Uint8>)
        >('free');
    freeFn(ptr);
  }

  static bool init(String dir) {
    if (!_ensureLoaded()) return false;
    final ptr = _allocCString(dir);
    try {
      return _initFn!(ptr) == 0;
    } finally {
      _free(ptr);
    }
  }

  static bool setDir(String dir) {
    if (!_ensureLoaded()) return false;
    final ptr = _allocCString(dir);
    try {
      return _setDirFn!(ptr) == 0;
    } finally {
      _free(ptr);
    }
  }

  static void write(String level, String message) {
    if (_writeFn == null) return;
    final lPtr = _allocCString(level);
    final mPtr = _allocCString(message);
    try {
      _writeFn!(lPtr, mPtr);
    } finally {
      _free(lPtr);
      _free(mPtr);
    }
  }

  static void flush() => _flushFn?.call();
}
