import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;

import '../auth/playplay_desktop_auth_service.dart';
import '../network/http2_client.dart';
import '../playplay/playplay_native_ffi.dart';
import 'progressive_download.dart';

/// Play-while-downloading decrypted Ogg Vorbis stream for PlayPlay v5.
///
/// Pre-populates the leading bytes from Spotify's unauthenticated headfile CDN
/// (`heads-fa-tls13.spotifycdn.com/head/{file_id}`) so playback begins
/// immediately while the remaining encrypted range streams from the CDN and
/// decrypts chunk-by-chunk via pure-Rust AES-128-CTR.
class PlayPlayProgressiveAudio implements ProgressiveAudio {
  static const int spotifyOggHeaderSize = 0xA7;

  @override
  final int length;

  @override
  String get contentType => 'audio/ogg';

  final Uint8List _buffer;
  final int headerStrip;
  int _available = 0;
  bool _completed = false;
  bool _cancelled = false;
  Object? _error;
  StackTrace? _stackTrace;
  Completer<void> _notify = Completer<void>();
  final Completer<void> _done = Completer<void>();
  StreamSubscription<List<int>>? _tailSub;

  PlayPlayProgressiveAudio._({
    required this.length,
    required this.headerStrip,
    required Uint8List initialPlaintext,
  }) : _buffer = Uint8List(length) {
    final copyLen = math.min(initialPlaintext.length, length);
    if (copyLen > 0) {
      _buffer.setRange(0, copyLen, initialPlaintext);
      _available = copyLen;
    }
    if (_available >= length) {
      _completed = true;
      _done.complete();
    }
    // Avoid unhandled errors if nobody awaits [done] before cancellation.
    _done.future.ignore();
  }

  /// Creates a progressive stream backed by [initialPlaintext] (decrypted head
  /// bytes with the Spotify Ogg header already stripped) and immediately starts
  /// streaming the remaining encrypted tail from [cdnUrl] / [cdnUrls] (or
  /// [openTailResponse] if already opened), resuming with HTTP Range across
  /// fallback CDNs if the stream drops or stalls mid-track.
  static PlayPlayProgressiveAudio start({
    required http.Client client,
    required Uint8List audioKey,
    required int totalEncryptedLength,
    required int headerStrip,
    required Uint8List initialPlaintext,
    required int nextEncryptedOffset,
    required String cdnUrl,
    List<String> cdnUrls = const [],
    http.StreamedResponse? openTailResponse,
    Future<void> Function(Uint8List fullOgg)? onComplete,
    void Function(double progress)? onProgress,
  }) {
    final urls = <String>[
      if (cdnUrl.isNotEmpty) cdnUrl,
      for (final u in cdnUrls)
        if (u.isNotEmpty && u != cdnUrl) u,
    ];
    final totalPlain = math.max(0, totalEncryptedLength - headerStrip);
    final audio = PlayPlayProgressiveAudio._(
      length: totalPlain,
      headerStrip: headerStrip,
      initialPlaintext: initialPlaintext,
    );
    if (!audio._completed) {
      unawaited(
        audio._streamTail(
          client: client,
          audioKey: audioKey,
          nextEncryptedOffset: nextEncryptedOffset,
          totalEncryptedLength: totalEncryptedLength,
          cdnUrls: urls,
          openTailResponse: openTailResponse,
          onComplete: onComplete,
          onProgress: onProgress,
        ),
      );
    } else if (onComplete != null) {
      unawaited(onComplete(audio._buffer).catchError((Object _) {}));
    }
    return audio;
  }

  @override
  double get progress => length <= 0 ? 1.0 : (_available / length).clamp(0, 1);

  @override
  Future<void> get done => _done.future;

  void _wake() {
    if (!_notify.isCompleted) {
      _notify.complete();
    }
    _notify = Completer<void>();
  }

  void cancel() {
    if (_cancelled || _completed) return;
    _cancelled = true;
    unawaited(_tailSub?.cancel());
    _tailSub = null;
    if (!_done.isCompleted) _done.complete();
    _wake();
  }

  static const int _maxResumeAttempts = 6;
  static const Duration _chunkInactivityTimeout = Duration(seconds: 12);

  Future<void> _streamTail({
    required http.Client client,
    required Uint8List audioKey,
    required int nextEncryptedOffset,
    required int totalEncryptedLength,
    required List<String> cdnUrls,
    http.StreamedResponse? openTailResponse,
    Future<void> Function(Uint8List fullOgg)? onComplete,
    void Function(double progress)? onProgress,
  }) async {
    try {
      var pendingInitial = openTailResponse;
      var urlIndex = 0;
      var attempts = 0;
      Object? lastError;
      StackTrace? lastStack;

      while (_available < length && !_cancelled) {
        final http.StreamedResponse resp;
        var encOffset = _available == 0 && pendingInitial != null
            ? nextEncryptedOffset
            : (pendingInitial != null
                  ? nextEncryptedOffset
                  : headerStrip + _available);
        try {
          if (pendingInitial != null) {
            resp = pendingInitial;
            pendingInitial = null;
          } else {
            final url = cdnUrls[urlIndex % cdnUrls.length];
            final req = http.Request('GET', Uri.parse(url))
              ..headers['User-Agent'] =
                  PlayPlayDesktopAuthService.desktopUserAgent;
            if (encOffset > 0) {
              req.headers['Range'] = 'bytes=$encOffset-';
            }
            resp = await client.send(req).timeout(const Duration(seconds: 15));
            if (resp.statusCode != 200 && resp.statusCode != 206) {
              await resp.stream.listen(null).cancel();
              throw StateError('PlayPlay CDN tail HTTP ${resp.statusCode}');
            }
            // If the CDN ignored Range and returned 200 from byte 0, skip
            // already populated bytes cleanly.
            if (resp.statusCode == 200 && encOffset > 0) {
              encOffset = 0;
            }
          }

          final availBefore = _available;
          await _consumeStream(
            resp: resp,
            audioKey: audioKey,
            startEncOffset: encOffset,
            onProgress: onProgress,
          );
          if (_cancelled) return;
          if (_available >= length) break;
          // Stream ended early without an error: if we made forward progress,
          // keep resuming seamlessly; otherwise count as a failed attempt.
          if (_available > availBefore) {
            attempts = 0;
          } else {
            attempts++;
          }
          lastError = StateError(
            'PlayPlay CDN stream ended early ($_available / $length bytes)',
          );
          lastStack = StackTrace.current;
        } catch (e, st) {
          if (_cancelled) return;
          lastError = e;
          lastStack = st;
          attempts++;
        }

        if (_available >= length || _cancelled) break;
        if (attempts >= _maxResumeAttempts || cdnUrls.isEmpty) {
          Error.throwWithStackTrace(lastError, lastStack);
        }
        // Reset dead pooled sockets and rotate to the next CDN mirror before
        // resuming from `headerStrip + _available`, keeping ExoPlayer playing
        // smoothly from already-decrypted bytes.
        Http2Client.resetConnections();
        urlIndex = (urlIndex + 1) % cdnUrls.length;
        final delayMs = math.min(200 * attempts, 1200);
        debugPrint(
          '[playplay-src] Resuming tail at $_available/$length '
          '(attempt $attempts/$_maxResumeAttempts, cdn #$urlIndex)',
        );
        await Future<void>.delayed(Duration(milliseconds: delayMs));
      }

      if (_cancelled) return;
      _completed = true;
      onProgress?.call(1.0);
      _wake();
      if (onComplete != null) {
        try {
          await onComplete(_buffer);
        } catch (e) {
          debugPrint('[playplay-src] Cache write skipped: $e');
        }
      }
      if (!_done.isCompleted) _done.complete();
    } catch (e, st) {
      if (_cancelled) return;
      _error = e;
      _stackTrace = st;
      _wake();
      if (!_done.isCompleted) _done.completeError(e, st);
    }
  }

  Future<void> _consumeStream({
    required http.StreamedResponse resp,
    required Uint8List audioKey,
    required int startEncOffset,
    void Function(double progress)? onProgress,
  }) async {
    var streamEncPos = startEncOffset;
    final chunkCompleter = Completer<void>();
    final pending = <Uint8List>[];
    var processing = false;
    var streamDone = false;

    Future<void> drain() async {
      if (processing) return;
      processing = true;
      try {
        while (pending.isNotEmpty && !_cancelled) {
          final chunk = pending.removeAt(0);
          if (chunk.isEmpty) continue;
          final chunkStart = streamEncPos;
          streamEncPos += chunk.length;

          final neededEncStart = headerStrip + _available;
          if (streamEncPos <= neededEncStart) continue;

          final skip = math.max(0, neededEncStart - chunkStart);
          final effectiveEncOffset = chunkStart + skip;
          final slice = skip == 0 ? chunk : Uint8List.sublistView(chunk, skip);
          final plain = slice.length <= 256 * 1024
              ? PlayPlayNativeFfi.decryptRangeSync(
                  audioKey,
                  effectiveEncOffset,
                  slice,
                )
              : await PlayPlayNativeFfi.decryptRange(
                  audioKey,
                  effectiveEncOffset,
                  slice,
                );
          if (_cancelled) break;
          final writable = math.min(plain.length, length - _available);
          if (writable > 0) {
            _buffer.setRange(_available, _available + writable, plain);
            _available += writable;
            onProgress?.call(0.35 + 0.65 * progress);
            _wake();
          }
        }
        if (streamDone && !chunkCompleter.isCompleted) {
          chunkCompleter.complete();
        }
      } catch (e, st) {
        if (!chunkCompleter.isCompleted) chunkCompleter.completeError(e, st);
      } finally {
        processing = false;
      }
    }

    _tailSub = resp.stream
        .timeout(_chunkInactivityTimeout)
        .listen(
          (data) {
            if (_cancelled) return;
            pending.add(data is Uint8List ? data : Uint8List.fromList(data));
            unawaited(drain());
          },
          onError: (Object e, StackTrace st) {
            if (!chunkCompleter.isCompleted) {
              chunkCompleter.completeError(e, st);
            }
          },
          onDone: () {
            streamDone = true;
            unawaited(drain());
          },
          cancelOnError: true,
        );

    try {
      await chunkCompleter.future;
    } finally {
      final sub = _tailSub;
      _tailSub = null;
      if (sub != null) unawaited(sub.cancel());
    }
  }

  @override
  Stream<List<int>> read(int start, [int? end]) async* {
    final stop = (end ?? length).clamp(0, length);
    if (start < 0 || start > stop) {
      throw RangeError.range(start, 0, stop);
    }
    var pos = start;
    while (pos < stop) {
      if (_available > pos) {
        final takeEnd = math.min(stop, _available);
        yield Uint8List.sublistView(_buffer, pos, takeEnd);
        pos = takeEnd;
        continue;
      }
      if (_error != null) {
        Error.throwWithStackTrace(_error!, _stackTrace ?? StackTrace.current);
      }
      if (_completed || _cancelled) return;
      await _notify.future;
    }
  }
}
