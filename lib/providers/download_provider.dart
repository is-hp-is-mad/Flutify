import 'dart:convert';
import 'dart:io';

import 'package:crypto/crypto.dart';
import 'package:flutter/foundation.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';

import '../models/artist.dart';
import '../models/audio_playback_info.dart';
import '../models/track.dart';
import '../services/diagnostics/android_log_storage.dart';
import '../services/protocol/track_audio_loader.dart';
import '../services/protocol/track_metadata.dart';
import '../services/storage/library_cache_store.dart';

class DownloadedSong {
  final SpotifyTrack track;
  final String path;
  final int bytes;
  final DateTime modified;

  const DownloadedSong(this.track, this.path, this.bytes, this.modified);

  Map<String, dynamic> toJson() => {
    'track': track.toJson(),
    'path': path,
    'bytes': bytes,
    'modified': modified.millisecondsSinceEpoch,
  };

  factory DownloadedSong.fromJson(Map<String, dynamic> json) => DownloadedSong(
    SpotifyTrack.fromJson(json['track'] as Map<String, dynamic>),
    json['path'] as String,
    json['bytes'] as int,
    DateTime.fromMillisecondsSinceEpoch(json['modified'] as int),
  );
}

/// User exports are independent of the disposable playback cache.
class DownloadProvider extends ChangeNotifier {
  static const collectionUri = 'flutify:downloads';
  static const _key = 'downloaded_songs_v1';
  static final _illegalChars = RegExp(r'[\\/:*?"<>|\r\n\t]+');

  final LibraryCacheStore _store;
  final Map<String, DownloadedSong> _songs = {};
  // Entries without a saved position are new downloads or pre-sort exports.
  final Map<String, int> _positions = {};
  final Map<String, double> _progress = {};
  final Set<String> _writing = {};
  final Set<String> _legacyNames = {};
  bool _disposed = false;

  DownloadProvider(this._store) {
    for (final json in _store.readJsonList(_key)) {
      try {
        final song = DownloadedSong.fromJson(json);
        if (song.track.id.isEmpty || !p.isAbsolute(song.path)) continue;
        _songs[song.track.id] = song;
        if (json['position'] case final int position) {
          _positions[song.track.id] = position;
        }
      } catch (_) {
        // Keep the rest of the index if one record is damaged.
      }
    }
    _rebuildIndex();
  }

  int get count => _songs.length;
  late List<DownloadedSong> _sorted;
  List<DownloadedSong> get songs => _sorted;
  bool contains(String id) => _songs.containsKey(id);

  static String baseName(SpotifyTrack track) {
    final raw = [
      track.artistNames.trim(),
      track.name.trim(),
    ].where((s) => s.isNotEmpty).join(' - ');
    final safe = raw.replaceAll(_illegalChars, '_').trim();
    return safe.isEmpty ? track.id : safe;
  }

  /// null = absent, [0, 1) = downloading, 1 = available on disk.
  double? status(SpotifyTrack track) {
    final progress = _progress[track.id];
    if (progress != null) return progress;
    if (_songs.containsKey(track.id)) return 1;
    if (_legacyNames.isNotEmpty && _legacyNames.contains(baseName(track))) {
      return 1;
    }
    return null;
  }

  /// Replace just the visible rows, preserving hidden rows during search.
  Future<void> setOrder(List<DownloadedSong> ordered) async {
    final ids = ordered.map((s) => s.track.id).toSet();
    if (ids.length != ordered.length || !ids.every(_songs.containsKey)) return;
    var next = 0;
    final updated = [
      for (final song in _sorted)
        if (ids.contains(song.track.id))
          ordered[next++].track.id
        else
          song.track.id,
    ];
    _positions.clear();
    for (final (index, id) in updated.indexed) {
      _positions[id] = index;
    }
    await _save();
  }

  void _rebuildIndex() {
    _positions.removeWhere((id, _) => !_songs.containsKey(id));
    _sorted = List.unmodifiable(
      _songs.values.toList()..sort((a, b) {
        final first = _positions[a.track.id] ?? -1;
        final second = _positions[b.track.id] ?? -1;
        if (first != second) return first.compareTo(second);
        return b.modified.compareTo(a.modified);
      }),
    );
    _legacyNames
      ..clear()
      ..addAll(
        _songs.values
            .where((s) => s.track.id.startsWith('local-'))
            .map((s) => p.basenameWithoutExtension(s.path)),
      );
  }

  Future<void> _save() async {
    _rebuildIndex();
    if (!_disposed) notifyListeners();
    if (!await _store.writeJsonList(
      _key,
      _songs.values.map(
        (s) => {...s.toJson(), 'position': ?_positions[s.track.id]},
      ),
    )) {
      throw const FileSystemException('Could not save download index');
    }
  }

  static Future<List<Directory>> mobileDirectories() async {
    final info = AndroidLogStorage.cachedInfo;
    final external = Platform.isAndroid
        ? await getExternalStorageDirectory()
        : null;
    return [
      if (Platform.isAndroid &&
          info != null &&
          info.hasPermission &&
          info.publicLogPath.isNotEmpty)
        Directory(p.join(p.dirname(info.publicLogPath), 'music')),
      ?await getDownloadsDirectory(),
      if (external != null) Directory(p.join(external.path, 'music')),
      Directory(
        p.join((await getApplicationDocumentsDirectory()).path, 'music'),
      ),
    ];
  }

  static Future<Directory> mobileOutputDirectory() async {
    for (final dir in await mobileDirectories()) {
      try {
        return await dir.create(recursive: true);
      } on FileSystemException {
        continue;
      }
    }
    throw const FileSystemException('No writable directory for downloads');
  }

  /// Older Android exports have only an "Artist - Title.ogg" filename.
  /// Never scan arbitrary desktop save locations or the audio cache.
  Future<void> refresh({List<Directory>? legacyDirectories}) async {
    try {
      await _refresh(legacyDirectories);
    } catch (error) {
      debugPrint('[downloads] Could not refresh local files: $error');
    }
  }

  Future<void> _refresh(List<Directory>? legacyDirectories) async {
    var changed = false;
    for (final song in _songs.values.toList()) {
      final stat = await FileStat.stat(song.path);
      if (!identical(_songs[song.track.id], song)) continue;
      if (stat.type != FileSystemEntityType.file ||
          stat.size != song.bytes ||
          stat.modified.millisecondsSinceEpoch !=
              song.modified.millisecondsSinceEpoch) {
        _songs.remove(song.track.id);
        changed = true;
      }
    }
    final dirs =
        legacyDirectories ??
        (Platform.isAndroid ? await mobileDirectories() : const <Directory>[]);
    final known = _songs.values.map((s) => s.path).toSet();
    for (final dir in dirs) {
      try {
        if (!await dir.exists()) continue;
        await for (final file in dir.list(followLinks: false)) {
          if (file is! File ||
              !file.path.endsWith('.ogg') ||
              known.contains(file.path) ||
              _writing.contains(file.path)) {
            continue;
          }
          final header = await file
              .openRead(0, 4)
              .fold<List<int>>([], (bytes, chunk) => bytes..addAll(chunk));
          if (String.fromCharCodes(header) != 'OggS') continue;
          final stat = await file.stat();
          if (stat.size <= 0 ||
              _writing.contains(file.path) ||
              _songs.values.any((s) => s.path == file.path)) {
            continue;
          }
          final name = p.basenameWithoutExtension(file.path);
          final split = name.indexOf(' - ');
          final id = 'local-${sha256.convert(utf8.encode(file.path))}';
          final track = SpotifyTrack(
            id: id,
            uri: 'flutify:$id',
            name: split < 0 ? name : name.substring(split + 3),
            artists: [
              if (split > 0)
                SpotifyArtist(id: '', name: name.substring(0, split)),
            ],
          );
          _songs[id] = DownloadedSong(
            track,
            file.path,
            stat.size,
            stat.modified,
          );
          changed = true;
        }
      } on FileSystemException {
        // A removable volume or permission may disappear during the scan.
      }
    }
    if (changed) await _save();
  }

  Future<String> _mobilePath(SpotifyTrack track) async {
    final dir = await mobileOutputDirectory();
    final base = p.join(dir.path, baseName(track));
    var path = '$base.ogg';
    for (var n = 2; _writing.contains(path) || File(path).existsSync(); n++) {
      path = '$base ($n).ogg';
    }
    return path;
  }

  Future<String> download(
    SpotifyTrack track,
    Future<File> Function(void Function(double) report) fetch, {
    String? destination,
  }) async {
    final id = track.id;
    if (status(track) != null) {
      throw StateError('Already downloaded or in progress');
    }
    _progress[id] = 0.05;
    notifyListeners();
    String? target;
    File? temp;
    try {
      final path = destination ?? await _mobilePath(track);
      if (!_writing.add(path)) throw StateError('File is in use');
      target = path;
      final audio = await fetch((value) {
        if (_disposed || !_progress.containsKey(id)) return;
        _progress[id] = value.clamp(0.05, 0.95);
        notifyListeners();
      });
      temp = File('$target.${DateTime.now().microsecondsSinceEpoch}.part');
      await audio.copy(temp.path);
      final stat = await temp.stat();
      if (stat.size <= 0) throw const FileSystemException('Empty download');
      await temp.rename(path);
      _songs.removeWhere((_, song) => song.path == path);
      _songs[id] = DownloadedSong(track, path, stat.size, stat.modified);
      await _save();
      return path;
    } finally {
      if (target != null) _writing.remove(target);
      _progress.remove(id);
      if (!_disposed) notifyListeners();
      if (temp != null && await temp.exists()) await temp.delete();
    }
  }

  Future<void> remove(DownloadedSong song) => removeAll([song]);

  /// Commit successful removals together. Leave failed rows available for retry.
  Future<void> removeAll(List<DownloadedSong> songs) async {
    var changed = false;
    Object? failure;
    for (final song in songs) {
      try {
        if (!identical(_songs[song.track.id], song)) continue;
        await _deleteFile(song);
        changed = true;
      } on FileSystemException catch (error) {
        failure = error;
      } on StateError catch (error) {
        failure = error;
      }
    }
    if (changed) await _save();
    if (failure != null) throw failure;
  }

  Future<void> _deleteFile(DownloadedSong song) async {
    if (!_writing.add(song.path)) throw StateError('File is in use');
    try {
      final file = File(song.path);
      final stat = await file.stat();
      if (stat.type == FileSystemEntityType.file) {
        if (stat.size != song.bytes ||
            stat.modified.millisecondsSinceEpoch !=
                song.modified.millisecondsSinceEpoch) {
          throw StateError('File changed since download');
        }
        await file.delete();
      }
      _songs.remove(song.track.id);
    } finally {
      _writing.remove(song.path);
    }
  }

  LoadedAudio open(String id) {
    final song = _songs[id];
    if (song == null || !File(song.path).existsSync()) {
      throw const TrackPlaybackException(
        TrackPlaybackFailure.unavailable,
        '下载文件已移除',
      );
    }
    return LoadedAudio(
      trackId: id,
      file: File(song.path),
      source: TrackAudioFile(
        fileId: Uint8List(0),
        format: AudioFileFormat.oggVorbis160,
      ),
      durationMs: song.track.durationMs,
      playbackInfo: const AudioPlaybackInfo(
        format: 'OGG_VORBIS_160',
        bitrate: 160000,
      ),
    );
  }

  @override
  void dispose() {
    _disposed = true;
    super.dispose();
  }
}
