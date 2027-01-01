import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

import 'update_problem.dart';

/// What the in-app installer on HarmonyOS is doing right now.
enum OhosUpdateStage { signing, connecting, trust, sending, installing }

/// What came of picking or storing signing files.
enum OhosSigningResult { stored, needPassword, cancelled }

/// The person's signing files and the device's debugging service, through
/// `UpdateInstallerPlugin.ets`. HarmonyOS only installs packages signed for
/// the device, and a published package is not signed: the app signs it here,
/// with files that never leave the device.
class OhosUpdateSetup extends ChangeNotifier {
  static const defaultPort = 36825;
  static const _channel = MethodChannel('flutify/update_installer');

  final DateTime Function() _now;
  OhosUpdateSetup({DateTime Function() now = DateTime.now}) : _now = now {
    _channel.setMethodCallHandler(_onCall);
  }

  /// Whether this build can install updates at all. Builds made without the
  /// native library behave as before: they lead to the release page.
  bool available = false;
  bool loaded = false;

  /// Null when the signing files are there and valid.
  UpdateProblem? problem = UpdateProblem.signingMissing;

  /// Files someone put into the folder that could not be used.
  UpdateProblem? folderProblem;

  /// Files from the folder wait for their password.
  bool folderNeedsPassword = false;
  DateTime? validUntil;
  String? folder;
  int port = defaultPort;

  OhosUpdateStage? stage;

  /// Share of the package handed over, 0 to 1.
  double sent = 0;

  bool get ready => available && problem == null;

  /// Worth a word before it stops updates: a debug certificate lasts weeks.
  bool get expiresSoon =>
      problem == null &&
      validUntil != null &&
      validUntil!.difference(_now()) < const Duration(days: 7);

  Future<void>? _refreshing;
  bool _disposed = false;

  Future<void> refresh() =>
      _refreshing ??= _refresh().whenComplete(() => _refreshing = null);

  Future<void> _refresh() async {
    try {
      final status = await _channel.invokeMapMethod<String, Object?>('status');
      final code = status?['code'] as String? ?? 'unavailable';
      available = code != 'unavailable';
      problem = code == 'ok' ? null : problemOf(code);
      final folderCode = status?['folderCode'] as String?;
      folderNeedsPassword = folderCode == 'needPassword';
      folderProblem =
          folderCode == null || folderCode == 'ok' || folderNeedsPassword
          ? null
          : problemOf(folderCode);
      final until = (status?['validUntil'] as num?)?.toInt();
      validUntil = until == null || until <= 0
          ? null
          : DateTime.fromMillisecondsSinceEpoch(until * 1000);
      folder = status?['folder'] as String?;
      port = (status?['port'] as num?)?.toInt() ?? defaultPort;
    } on MissingPluginException {
      available = false;
    } on PlatformException catch (e) {
      // Without the message: it may hold a path the person chose.
      debugPrint('[Updates] HarmonyOS installer status failed: ${e.code}');
      available = false;
    }
    loaded = true;
    _notify();
  }

  /// Lets the person choose signing files in the system's file picker.
  Future<OhosSigningResult> pickFiles() => _choose('pick');

  /// Shows the folder signing files can be put into; files chosen there are
  /// taken like in [pickFiles].
  Future<OhosSigningResult> openFolder() => _choose('openFolder');

  Future<OhosSigningResult> _choose(String method) async {
    final answer = await _channel.invokeMapMethod<String, Object?>(method);
    final code = answer?['code'] as String? ?? 'cancelled';
    if (code == 'needPassword') return OhosSigningResult.needPassword;
    await refresh();
    if (code == 'cancelled') return OhosSigningResult.cancelled;
    if (code == 'ok') return OhosSigningResult.stored;
    throw UpdateInstallException(
      problemOf(code),
      answer?['missing'] as String? ?? '',
    );
  }

  /// Stores the files chosen last once [password] opens them.
  Future<void> store(String password, {String keyPassword = ''}) async {
    final code = await _channel.invokeMethod<String>('store', {
      'password': password,
      'keyPassword': keyPassword,
    });
    await refresh();
    if (code != 'ok') throw UpdateInstallException(problemOf(code ?? ''));
  }

  /// Forgets files that were chosen but not stored.
  Future<void> discard() => _channel.invokeMethod<void>('discard');

  Future<void> setPort(int value) async {
    await _channel.invokeMethod<void>('setPort', value);
    port = value;
    _notify();
  }

  /// Removes files, password and the app's own debugging key.
  Future<void> remove() async {
    await _channel.invokeMethod<void>('remove');
    await refresh();
  }

  Future<void> cancel() => _channel.invokeMethod<void>('cancel');

  /// Connects without installing anything. The first time, the device asks
  /// whether to trust Flutify.
  Future<void> checkConnection() => _run('check', null);

  Future<void> install(String path) => _run('install', path);

  Future<void> _run(String method, Object? argument) async {
    stage = OhosUpdateStage.connecting;
    sent = 0;
    _notify();
    try {
      final answer = await _channel.invokeMapMethod<String, Object?>(
        method,
        argument,
      );
      final code = answer?['code'] as String? ?? '';
      if (code == 'ok') return;
      final detail = answer?['detail'] as String? ?? '';
      throw UpdateInstallException(
        code == 'installFailed' ? refusalOf(detail) : problemOf(code),
        detail,
      );
    } finally {
      stage = null;
      _notify();
    }
  }

  Future<void> _onCall(MethodCall call) async {
    if (call.method != 'stage' || stage == null) return;
    final event = (call.arguments as Map).cast<String, Object?>();
    final value = (event['value'] as num?)?.toDouble() ?? 0;
    switch (event['stage']) {
      case 'signing':
        stage = OhosUpdateStage.signing;
      case 'connecting' || 'connected':
        stage = OhosUpdateStage.connecting;
      case 'trust':
        stage = OhosUpdateStage.trust;
      case 'sent':
        sent = value.clamp(0, 1);
        stage = value >= 1
            ? OhosUpdateStage.installing
            : OhosUpdateStage.sending;
    }
    _notify();
  }

  @visibleForTesting
  static UpdateProblem problemOf(String code) => switch (code) {
    'none' => UpdateProblem.signingMissing,
    'incomplete' => UpdateProblem.signingIncomplete,
    'keyStoreUnreadable' => UpdateProblem.keyStoreUnreadable,
    'passwordWrong' => UpdateProblem.passwordWrong,
    'keyPasswordWrong' => UpdateProblem.keyPasswordWrong,
    'certificateUnreadable' => UpdateProblem.certificateUnreadable,
    'profileUnreadable' => UpdateProblem.profileUnreadable,
    'keyMismatch' => UpdateProblem.keyMismatch,
    'profileMismatch' => UpdateProblem.profileMismatch,
    'bundleMismatch' => UpdateProblem.bundleMismatch,
    'expired' => UpdateProblem.signingExpired,
    'notYetValid' => UpdateProblem.signingNotYetValid,
    'refused' || 'notHdc' => UpdateProblem.debuggingOff,
    'trustDenied' => UpdateProblem.trustDenied,
    'trustTimeout' => UpdateProblem.trustTimeout,
    'forbidden' || 'authFailed' => UpdateProblem.deviceForbids,
    'noSpace' => UpdateProblem.noSpace,
    'packageUnreadable' ||
    'signFailed' ||
    'fileError' => UpdateProblem.packageDamaged,
    _ => UpdateProblem.connectionLost,
  };

  /// The system installer's error codes, as documented for its `bm` tool.
  @visibleForTesting
  static UpdateProblem refusalOf(String words) {
    final code = RegExp(r'code:\s*(\d+)').firstMatch(words)?[1];
    return switch (code) {
      '9568322' || '9568423' => UpdateProblem.deviceNotInProfile,
      '9568332' ||
      '9568264' ||
      '9568286' ||
      '9568336' => UpdateProblem.signatureDiffers,
      '9568329' => UpdateProblem.bundleMismatch,
      '9568257' || '9568321' => UpdateProblem.profileUnreadable,
      '9568263' => UpdateProblem.olderVersion,
      '9568401' => UpdateProblem.developerModeOff,
      '9568297' => UpdateProblem.systemTooOld,
      '9568303' || '9568410' || '9568421' => UpdateProblem.deviceForbids,
      '9568288' => UpdateProblem.noSpace,
      '9568337' => UpdateProblem.packageDamaged,
      _ => UpdateProblem.systemRefused,
    };
  }

  void _notify() {
    if (!_disposed) notifyListeners();
  }

  @override
  void dispose() {
    _disposed = true;
    _channel.setMethodCallHandler(null);
    super.dispose();
  }
}
