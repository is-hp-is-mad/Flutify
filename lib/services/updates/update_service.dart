import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;
import 'package:path/path.dart' as p;

import '../../core/constants/app_info.dart';
import '../../models/update_release.dart';
import '../network/http2_client.dart';
import '../storage/update_state_store.dart';
import 'update_downloader.dart';
import 'update_installer.dart';

enum UpdateStatus {
  idle,
  checking,
  available,
  downloading,
  ready,
  installing,
  failed,
}

class UpdateService extends ChangeNotifier {
  final UpdateStateStore storage;
  final UpdateInstaller installer;
  final http.Client client;
  final UpdateDownloader Function() downloaderFactory;
  final String currentTag;
  UpdateMode mode;

  /// Which channel to receive updates from; defaults to the channel of the
  /// installed version.
  UpdateChannel channel;
  UpdateStatus status = UpdateStatus.idle;
  UpdateRelease? release;
  UpdateTarget? target;
  File? package;
  String? checksum;
  String? error;
  bool needsInstallPermission = false;
  int received = 0;
  int total = 0;
  int notification = 0;
  String? _skipped;
  DateTime? _lastCheck;
  Timer? _timer;
  UpdateDownloader? _downloader;
  bool _disposed = false;
  int _generation = 0;
  Future<void>? _restoreFuture;
  String? _notifiedTag;

  UpdateService({
    required this.storage,
    required this.installer,
    http.Client? client,
    UpdateDownloader Function()? downloaderFactory,
    this.currentTag = AppInfo.releaseTag,
  }) : client = client ?? appHttpClient(),
       downloaderFactory = downloaderFactory ?? UpdateDownloader.new,
       mode = UpdateMode.values.firstWhere(
         (m) => m.name == storage.updateMode,
         orElse: () => UpdateMode.manual,
       ),
       channel = UpdateChannel.values.firstWhere(
         (c) => c.name == storage.updateChannel,
         orElse: () =>
             UpdateVersion.parse(currentTag)?.channel ?? UpdateChannel.release,
       ) {
    _skipped = storage.skippedUpdate;
    _lastCheck = DateTime.tryParse(storage.lastUpdateCheck);
  }

  UpdateVersion get currentVersion => UpdateVersion.parse(currentTag)!;

  /// Whether [version] is one the current channel would receive and is newer
  /// than the installed version.
  bool _accepts(UpdateVersion version) =>
      version.channel.index <= channel.index &&
      version.isUpgradeFrom(currentVersion);

  /// Switches channel. Only affects which versions arrive from now on: a
  /// higher version already installed is not swapped back (upgrade only, no
  /// downgrade). After switching from the self-test build back to stable,
  /// updates resume only once a stable release's effective version number
  /// exceeds the current version.
  Future<void> setChannel(UpdateChannel value) async {
    if (value == channel) return;
    channel = value;
    await storage.setUpdateChannel(value.name);
    if (_disposed) return;
    final selected = release;
    if (selected != null &&
        !_accepts(selected.version) &&
        status != UpdateStatus.installing) {
      // A found / downloaded version that does not belong to the new channel:
      // drop it so it cannot be installed.
      _generation++;
      _downloader?.cancel();
      release = null;
      package = null;
      checksum = null;
      status = UpdateStatus.idle;
      try {
        final root = await installer.downloadDirectory();
        final state = File(p.join(root.path, 'pending.json'));
        if (await state.exists()) await state.delete();
      } catch (_) {}
      if (_disposed) return;
    }
    _lastCheck = null;
    _notify();
    if (mode != UpdateMode.disabled) unawaited(check());
  }

  bool get busy => const [
    UpdateStatus.checking,
    UpdateStatus.downloading,
    UpdateStatus.installing,
  ].contains(status);
  bool get canDownload =>
      release?.assetFor(
            target ?? const UpdateTarget(UpdatePlatform.unsupported, ''),
          ) !=
          null &&
      release?.checksums != null;
  double? get progress => total > 0 ? (received / total).clamp(0.0, 1.0) : null;
  void _notify() {
    if (!_disposed) notifyListeners();
  }

  void start() {
    _timer?.cancel();
    if (mode == UpdateMode.disabled) return;
    unawaited(_start());
    _timer = Timer.periodic(
      const Duration(hours: 1),
      (_) => unawaited(check()),
    );
  }

  Future<void> _start() async {
    await (_restoreFuture ??= _restoreReady());
    await cleanupInstalledUpdates();
    await check();
  }

  bool _cleaned = false;

  /// Cleans up leftovers of installed (or abandoned) updates: runs once at
  /// startup and deletes everything in the download directory except "the
  /// installer still waiting to be installed" (old installers, temp
  /// directories left by interrupted downloads, the Windows update script's
  /// working directory). The Windows working directory may still be held by
  /// the update helper, so only entries untouched for over 10 minutes are
  /// deleted; any failure is ignored.
  Future<void> cleanupInstalledUpdates() async {
    if (_cleaned || _disposed || busy) return;
    _cleaned = true;
    try {
      final root = await installer.downloadDirectory();
      if (!await root.exists()) return;
      final keepFile = status == UpdateStatus.ready ? package : null;
      final keepDir = keepFile?.parent.path;
      final now = DateTime.now();
      await for (final entry in root.list(followLinks: false)) {
        final name = p.basename(entry.path);
        try {
          if (keepFile != null &&
              (name == 'pending.json' || entry.path == keepDir)) {
            continue;
          }
          if (name.startsWith('apply-') &&
              now.difference((await entry.stat()).modified) <
                  const Duration(minutes: 10)) {
            continue;
          }
          await entry.delete(recursive: true);
        } catch (e) {
          debugPrint('[Updates] Cleanup skipped $name: $e');
        }
      }
    } catch (e) {
      debugPrint('[Updates] Cleanup failed: $e');
    }
  }

  Future<void> _restoreReady() async {
    try {
      final root = await installer.downloadDirectory();
      final state = File(p.join(root.path, 'pending.json'));
      if (!await state.exists()) return;
      final json =
          jsonDecode(await state.readAsString()) as Map<String, dynamic>;
      final saved = UpdateRelease.fromJson(
        json['release'] as Map<String, dynamic>,
      );
      final file = File(p.normalize(p.join(root.path, json['file'] as String)));
      final digest = json['checksum'] as String;
      if (saved == null ||
          !_accepts(saved.version) ||
          saved.tag == _skipped ||
          !p.isWithin(root.path, file.path) ||
          !RegExp(r'^[a-f0-9]{64}$').hasMatch(digest) ||
          !await file.exists()) {
        return;
      }
      target ??= await installer.target();
      if (saved.assetFor(target!)?.name != p.basename(file.path)) return;
      if (_disposed || busy || mode == UpdateMode.disabled) return;
      release = saved;
      package = file;
      checksum = digest;
      status = UpdateStatus.ready;
      notification++;
      _notify();
    } catch (_) {
      // Cache eviction or invalid state simply requires another download.
    }
  }

  Future<void> _saveReady(
    UpdateRelease selected,
    File file,
    String digest,
  ) async {
    final root = await installer.downloadDirectory();
    final state = File(p.join(root.path, 'pending.json'));
    final temp = File('${state.path}.tmp');
    await temp.writeAsString(
      jsonEncode({
        'file': p.relative(file.path, from: root.path),
        'checksum': digest,
        'release': {
          'tag_name': selected.tag,
          'body': selected.notes,
          'assets': [
            for (final a in selected.assets)
              {
                'name': a.name,
                'size': a.size,
                'browser_download_url': a.url.toString(),
              },
          ],
        },
      }),
      flush: true,
    );
    await temp.rename(state.path);
  }

  Future<void> setMode(UpdateMode value) async {
    mode = value;
    await storage.setUpdateMode(value.name);
    if (_disposed) return;
    if (value == UpdateMode.disabled) {
      _generation++;
      _timer?.cancel();
      cancelDownload();
      if (status == UpdateStatus.checking) status = UpdateStatus.idle;
    } else {
      start();
      if (value == UpdateMode.automatic &&
          status == UpdateStatus.available &&
          canDownload) {
        unawaited(download());
      }
    }
    _notify();
  }

  Future<void> skip() async {
    final tag = release?.tag;
    if (tag == null || status == UpdateStatus.installing) return;
    _skipped = tag;
    await storage.setSkippedUpdate(tag);
    cancelDownload();
    release = null;
    final oldPackage = package;
    package = null;
    status = UpdateStatus.idle;
    _notify();
    try {
      final root = await installer.downloadDirectory();
      final state = File(p.join(root.path, 'pending.json'));
      if (await state.exists()) await state.delete();
      if (oldPackage != null &&
          p.isWithin(root.path, oldPackage.path) &&
          await oldPackage.exists()) {
        await oldPackage.delete();
      }
    } catch (_) {}
  }

  Future<void> check({bool manual = false}) async {
    if (_disposed || busy || status == UpdateStatus.ready) return;
    if (!manual &&
        (mode == UpdateMode.disabled ||
            (_lastCheck != null &&
                DateTime.now().difference(_lastCheck!) <
                    const Duration(hours: 6)))) {
      return;
    }
    final generation = _generation;
    status = UpdateStatus.checking;
    error = null;
    _notify();
    try {
      target ??= await installer.target();
      // /latest excludes every beta / self-test release. Sort parsed versions,
      // rather than relying on publication order (old tags can be republished).
      final response = await client
          .get(
            Uri.https(
              'api.github.com',
              '/repos/is-hp-is-mad/Flutify/releases',
              {'per_page': '100'},
            ),
            headers: {
              'Accept': 'application/vnd.github+json',
              'X-GitHub-Api-Version': '2022-11-28',
              'User-Agent': 'Flutify-Updater',
            },
          )
          .timeout(const Duration(seconds: 30));
      if (response.statusCode != 200) {
        throw HttpException('GitHub HTTP ${response.statusCode}');
      }
      final decoded = jsonDecode(response.body);
      if (decoded is! List) {
        throw const FormatException('Invalid releases response');
      }
      final candidates =
          <UpdateRelease>[
            for (final item in decoded)
              if (item is Map<String, dynamic>)
                if (UpdateRelease.fromJson(item) case final r?)
                  if (_accepts(r.version)) r,
          ]..sort((a, b) {
            // Highest effective version number first; older tags (no
            // effective version number) are compared by version.
            final byBuild = b.version.build.compareTo(a.version.build);
            return byBuild != 0 ? byBuild : b.version.compareTo(a.version);
          });
      if (_disposed || generation != _generation) return;
      _lastCheck = DateTime.now();
      await storage.setLastUpdateCheck(_lastCheck!.toIso8601String());
      if (_disposed || generation != _generation) return;
      final latest = candidates.firstOrNull;
      release = latest != null && (manual || latest.tag != _skipped)
          ? latest
          : null;
      status = release == null ? UpdateStatus.idle : UpdateStatus.available;
      if (release != null && !manual && _notifiedTag != release!.tag) {
        _notifiedTag = release!.tag;
        notification++;
      }
      _notify();
      if (release != null && mode == UpdateMode.automatic && canDownload) {
        await download();
      }
    } catch (e) {
      if (_disposed || generation != _generation) return;
      status = UpdateStatus.failed;
      error = e.toString();
      debugPrint('[Updates] Check failed: $e');
      _notify();
    }
  }

  Future<void> download() async {
    if (busy || status == UpdateStatus.ready || !canDownload || _disposed) {
      return;
    }
    final selected = release!;
    final asset = selected.assetFor(target!)!;
    final generation = ++_generation;
    status = UpdateStatus.downloading;
    error = null;
    received = 0;
    total = asset.size;
    final downloader = downloaderFactory();
    _downloader = downloader;
    _notify();
    try {
      final sums = await client
          .get(selected.checksums!.url)
          .timeout(const Duration(seconds: 30));
      if (sums.statusCode != 200 || sums.bodyBytes.length > 1024 * 1024) {
        throw const FormatException('Missing update checksums');
      }
      final matches = RegExp(r'^([a-fA-F0-9]{64}) [ *](.+)$', multiLine: true)
          .allMatches(sums.body.replaceAll('\r', ''))
          .where((m) => m[2] == asset.name)
          .toList();
      if (matches.length != 1) {
        throw const FormatException('Missing or duplicate update checksum');
      }
      final digest = matches.single[1]!.toLowerCase();
      if (_disposed || generation != _generation) return;
      final root = await installer.downloadDirectory();
      await root.create(recursive: true);
      final directory = await root.createTemp('download-');
      final file = File(p.join(directory.path, asset.name));
      var lastNotify = DateTime.fromMillisecondsSinceEpoch(0);
      await downloader.download(
        url: asset.url,
        size: asset.size,
        sha256Hex: digest,
        destination: file,
        onProgress: (bytes, size) {
          if (_disposed || generation != _generation) return;
          received = bytes;
          total = size;
          if (DateTime.now().difference(lastNotify).inMilliseconds >= 100) {
            lastNotify = DateTime.now();
            _notify();
          }
        },
      );
      if (_disposed || generation != _generation) {
        if (await file.exists()) await file.delete();
        return;
      }
      await _saveReady(selected, file, digest);
      if (_disposed || generation != _generation) return;
      package = file;
      checksum = digest;
      status = UpdateStatus.ready;
      notification++;
      _notify();
    } on UpdateCancelled {
      // Cancellation changes the state synchronously in cancelDownload().
    } catch (e) {
      if (_disposed || generation != _generation) return;
      status = UpdateStatus.failed;
      error = e.toString();
      debugPrint('[Updates] Download failed: $e');
      _notify();
    } finally {
      if (identical(_downloader, downloader)) _downloader = null;
    }
  }

  void cancelDownload() {
    if (status != UpdateStatus.downloading) return;
    _generation++;
    _downloader?.cancel();
    status = release == null ? UpdateStatus.idle : UpdateStatus.available;
    _notify();
  }

  /// Callback before installing / opening the release page for a manual
  /// update (records the "resume after update" marker, etc.); a failure does
  /// not affect the update.
  Future<void> Function()? beforeInstall;

  Future<void> install() async {
    if (package == null || checksum == null || status != UpdateStatus.ready) {
      return;
    }
    status = UpdateStatus.installing;
    error = null;
    needsInstallPermission = false;
    _notify();
    try {
      await beforeInstall?.call();
    } catch (e) {
      debugPrint('[Updates] beforeInstall failed: $e');
    }
    try {
      final opened = await installer.install(package!, checksum!);
      needsInstallPermission = !opened;
      // Keep APK ready if the user cancels the system installer or grants permission.
      status = UpdateStatus.ready;
    } catch (e) {
      status = UpdateStatus.ready;
      error = e.toString();
      debugPrint('[Updates] Installation failed: $e');
    }
    _notify();
  }

  @override
  void dispose() {
    _disposed = true;
    _generation++;
    _timer?.cancel();
    _downloader?.cancel();
    client.close();
    super.dispose();
  }
}
