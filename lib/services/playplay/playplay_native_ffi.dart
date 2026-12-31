import 'dart:convert';
import 'dart:ffi' as ffi;
import 'dart:io';
import 'dart:isolate';

import 'package:flutter/foundation.dart';

// C-ABI signatures exported directly by rust_lib_flutify (playplay_core::ffi)
typedef _ExtractKeyNative =
    ffi.Int32 Function(ffi.Pointer<ffi.Uint8>, ffi.Pointer<ffi.Uint8>);
typedef _ExtractKeyDart =
    int Function(ffi.Pointer<ffi.Uint8>, ffi.Pointer<ffi.Uint8>);

typedef _DecryptRangeNative =
    ffi.Int32 Function(
      ffi.Pointer<ffi.Uint8>,
      ffi.Uint64,
      ffi.Pointer<ffi.Uint8>,
      ffi.Pointer<ffi.Uint8>,
      ffi.IntPtr,
    );
typedef _DecryptRangeDart =
    int Function(
      ffi.Pointer<ffi.Uint8>,
      int,
      ffi.Pointer<ffi.Uint8>,
      ffi.Pointer<ffi.Uint8>,
      int,
    );

typedef _DecryptInPlaceNative =
    ffi.Int32 Function(
      ffi.Pointer<ffi.Uint8>,
      ffi.Uint64,
      ffi.Pointer<ffi.Uint8>,
      ffi.IntPtr,
    );
typedef _DecryptInPlaceDart =
    int Function(ffi.Pointer<ffi.Uint8>, int, ffi.Pointer<ffi.Uint8>, int);

typedef _BytesInOutNative =
    ffi.Int32 Function(
      ffi.Pointer<ffi.Uint8>,
      ffi.IntPtr,
      ffi.Pointer<ffi.Uint8>,
      ffi.IntPtr,
    );
typedef _BytesInOutDart =
    int Function(ffi.Pointer<ffi.Uint8>, int, ffi.Pointer<ffi.Uint8>, int);

typedef _CStrOutNative =
    ffi.Int32 Function(
      ffi.Pointer<ffi.Uint8>,
      ffi.Pointer<ffi.Uint8>,
      ffi.IntPtr,
    );
typedef _CStrOutDart =
    int Function(ffi.Pointer<ffi.Uint8>, ffi.Pointer<ffi.Uint8>, int);

typedef _ClientTokenReqNative =
    ffi.Int32 Function(
      ffi.Pointer<ffi.Uint8>,
      ffi.Pointer<ffi.Uint8>,
      ffi.Pointer<ffi.Uint8>,
      ffi.Pointer<ffi.Uint8>,
      ffi.IntPtr,
    );
typedef _ClientTokenReqDart =
    int Function(
      ffi.Pointer<ffi.Uint8>,
      ffi.Pointer<ffi.Uint8>,
      ffi.Pointer<ffi.Uint8>,
      ffi.Pointer<ffi.Uint8>,
      int,
    );

typedef _BytesToKey16Native =
    ffi.Int32 Function(
      ffi.Pointer<ffi.Uint8>,
      ffi.IntPtr,
      ffi.Pointer<ffi.Uint8>,
    );
typedef _BytesToKey16Dart =
    int Function(ffi.Pointer<ffi.Uint8>, int, ffi.Pointer<ffi.Uint8>);

typedef _GenPemNative = ffi.Int32 Function(ffi.Pointer<ffi.Uint8>, ffi.IntPtr);
typedef _GenPemDart = int Function(ffi.Pointer<ffi.Uint8>, int);

typedef _RhythmPaletteNative =
    ffi.Int32 Function(
      ffi.Pointer<ffi.Uint8>,
      ffi.IntPtr,
      ffi.Pointer<ffi.Uint32>,
      ffi.Pointer<ffi.Double>,
    );
typedef _RhythmPaletteDart =
    int Function(
      ffi.Pointer<ffi.Uint8>,
      int,
      ffi.Pointer<ffi.Uint32>,
      ffi.Pointer<ffi.Double>,
    );

typedef _MakeDpopNative =
    ffi.Int32 Function(
      ffi.Pointer<ffi.Uint8>,
      ffi.Pointer<ffi.Uint8>,
      ffi.Pointer<ffi.Uint8>,
      ffi.Pointer<ffi.Uint8>,
      ffi.Pointer<ffi.Uint8>,
      ffi.IntPtr,
    );
typedef _MakeDpopDart =
    int Function(
      ffi.Pointer<ffi.Uint8>,
      ffi.Pointer<ffi.Uint8>,
      ffi.Pointer<ffi.Uint8>,
      ffi.Pointer<ffi.Uint8>,
      ffi.Pointer<ffi.Uint8>,
      int,
    );

/// Native status is the contract. Diagnostics are never used to decide
/// whether to discard a grant and are not included in user-facing errors.
class DpopSigningException implements Exception {
  const DpopSigningException(this.code, {this.detail});

  final int code;
  final String? detail;
  bool get invalidKey => code == -3;

  @override
  String toString() => 'DPoP signing failed (rc=$code)';
}

/// Pure-Rust PlayPlay v5 FFI bridge bound directly to `rust_lib_flutify`.
/// Zero external DLLs, zero Unicorn, zero WebView2/Widevine EME.
class PlayPlayNativeFfi {
  PlayPlayNativeFfi._();

  static ffi.DynamicLibrary? _cachedLib;

  static ffi.DynamicLibrary _openLib() {
    if (_cachedLib != null) return _cachedLib!;
    if (Platform.isIOS) {
      _cachedLib = ffi.DynamicLibrary.process();
      return _cachedLib!;
    }
    const stem = 'rust_lib_flutify';
    final candidates = <String>[];
    if (Platform.isWindows) {
      final exeDir = File(Platform.resolvedExecutable).parent.path;
      candidates.addAll([
        '$exeDir${Platform.pathSeparator}$stem.dll',
        'rust${Platform.pathSeparator}flutify_core${Platform.pathSeparator}target${Platform.pathSeparator}release${Platform.pathSeparator}$stem.dll',
        '$stem.dll',
      ]);
    } else if (Platform.isMacOS) {
      candidates.addAll([
        'rust_builder.framework/rust_builder',
        '$stem.framework/$stem',
        'lib$stem.dylib',
      ]);
    } else {
      candidates.addAll(['lib$stem.so']);
    }
    Object? lastErr;
    for (final path in candidates) {
      try {
        _cachedLib = ffi.DynamicLibrary.open(path);
        return _cachedLib!;
      } catch (e) {
        lastErr = e;
      }
    }
    throw StateError('Failed to load $stem for PlayPlay FFI: $lastErr');
  }

  static ffi.Pointer<ffi.Uint8> _allocBytes(Uint8List data) {
    final ptr = _calloc(data.length);
    ptr.asTypedList(data.length).setAll(0, data);
    return ptr;
  }

  static ffi.Pointer<ffi.Uint8> _allocCString(String s) {
    final encoded = utf8.encode(s);
    final ptr = _calloc(encoded.length + 1);
    final view = ptr.asTypedList(encoded.length + 1);
    view.setAll(0, encoded);
    view[encoded.length] = 0;
    return ptr;
  }

  static ffi.Pointer<ffi.Uint8> _calloc(int byteCount) {
    // Use Dart's native malloc/free via standard C runtime on every OS.
    final lib = Platform.isWindows
        ? ffi.DynamicLibrary.open('ucrtbase.dll')
        : ffi.DynamicLibrary.process();
    final mallocFn = lib
        .lookupFunction<
          ffi.Pointer<ffi.Uint8> Function(ffi.IntPtr),
          ffi.Pointer<ffi.Uint8> Function(int)
        >('malloc');
    final ptr = mallocFn(byteCount > 0 ? byteCount : 1);
    if (ptr == ffi.nullptr) {
      throw StateError('Native malloc($byteCount) failed');
    }
    return ptr;
  }

  static void _free(ffi.Pointer<ffi.Uint8> ptr) {
    if (ptr == ffi.nullptr) return;
    final lib = Platform.isWindows
        ? ffi.DynamicLibrary.open('ucrtbase.dll')
        : ffi.DynamicLibrary.process();
    final freeFn = lib
        .lookupFunction<
          ffi.Void Function(ffi.Pointer<ffi.Uint8>),
          void Function(ffi.Pointer<ffi.Uint8>)
        >('free');
    freeFn(ptr);
  }

  static Uint8List _extractKeySync(Uint8List obfKey) {
    if (obfKey.length != 16) {
      throw ArgumentError('obfuscatedKey must be 16 bytes');
    }
    final lib = _openLib();
    final fn = lib.lookupFunction<_ExtractKeyNative, _ExtractKeyDart>(
      'playplay_extract_key',
    );
    final inPtr = _allocBytes(obfKey);
    final outPtr = _calloc(16);
    try {
      final rc = fn(inPtr, outPtr);
      if (rc != 0) throw StateError('playplay_extract_key failed (rc=$rc)');
      return Uint8List.fromList(outPtr.asTypedList(16));
    } finally {
      _free(inPtr);
      _free(outPtr);
    }
  }

  static Uint8List _decryptRangeSync(
    Uint8List aesKey,
    int fileOffset,
    Uint8List encrypted,
  ) {
    if (aesKey.length != 16) {
      throw ArgumentError('aesKey must be 16 bytes');
    }
    if (encrypted.isEmpty) return Uint8List(0);
    final lib = _openLib();
    final keyPtr = _allocBytes(aesKey);
    final bufPtr = _allocBytes(encrypted);
    try {
      try {
        final inPlace = lib
            .lookupFunction<_DecryptInPlaceNative, _DecryptInPlaceDart>(
              'playplay_decrypt_in_place',
            );
        final rc = inPlace(keyPtr, fileOffset, bufPtr, encrypted.length);
        if (rc != 0) {
          throw StateError('playplay_decrypt_in_place failed (rc=$rc)');
        }
        return Uint8List.fromList(bufPtr.asTypedList(encrypted.length));
      } on ArgumentError {
        final fn = lib.lookupFunction<_DecryptRangeNative, _DecryptRangeDart>(
          'playplay_decrypt_range',
        );
        final rc = fn(keyPtr, fileOffset, bufPtr, bufPtr, encrypted.length);
        if (rc != 0) {
          throw StateError('playplay_decrypt_range failed (rc=$rc)');
        }
        return Uint8List.fromList(bufPtr.asTypedList(encrypted.length));
      }
    } finally {
      _free(keyPtr);
      _free(bufPtr);
    }
  }

  /// Offloads 16B obfuscated_key -> 16B plaintext AES-128 K0 to a worker isolate.
  static Future<Uint8List> extractAudioKey(Uint8List obfKey) {
    if (kIsWeb) {
      throw UnsupportedError('PlayPlayNativeFfi is not available on web');
    }
    return Isolate.run(() => _extractKeySync(obfKey));
  }

  /// Synchronous pure-Rust hardware-accelerated AES-128-CTR decryption.
  /// Prefer this for small streaming chunks (<= 256 KB) to avoid spawning
  /// hundreds of worker isolates per track (~30 us for 64 KB in Rust).
  static Uint8List decryptRangeSync(
    Uint8List aesKey,
    int fileOffset,
    Uint8List encrypted,
  ) {
    if (kIsWeb) {
      throw UnsupportedError('PlayPlayNativeFfi is not available on web');
    }
    return _decryptRangeSync(aesKey, fileOffset, encrypted);
  }

  /// Offloads pure-Rust hardware-accelerated AES-128-CTR decryption to a worker isolate.
  static Future<Uint8List> decryptRange(
    Uint8List aesKey,
    int fileOffset,
    Uint8List encrypted,
  ) {
    if (kIsWeb) {
      throw UnsupportedError('PlayPlayNativeFfi is not available on web');
    }
    return Isolate.run(() => _decryptRangeSync(aesKey, fileOffset, encrypted));
  }

  /// Generates a fresh ES256 (P-256) PKCS8 PEM private key for RFC 9449 DPoP.
  static String generateEs256Pem() {
    final lib = _openLib();
    final fn = lib.lookupFunction<_GenPemNative, _GenPemDart>(
      'playplay_generate_es256_pem',
    );
    const cap = 1024;
    final outPtr = _calloc(cap);
    try {
      final n = fn(outPtr, cap);
      if (n <= 0) {
        throw StateError('playplay_generate_es256_pem failed (rc=$n)');
      }
      return utf8.decode(outPtr.asTypedList(n));
    } finally {
      _free(outPtr);
    }
  }

  /// Signs an RFC 9449 DPoP ES256 JWT using the bound P-256 PEM private key.
  static String makeDpopJwt(
    String pem,
    String htm,
    String htu, {
    String? nonce,
  }) {
    final lib = _openLib();
    final fn = lib.lookupFunction<_MakeDpopNative, _MakeDpopDart>(
      'playplay_make_dpop_jwt',
    );
    final pemPtr = _allocCString(pem);
    final htmPtr = _allocCString(htm);
    final htuPtr = _allocCString(htu);
    final noncePtr = (nonce != null && nonce.isNotEmpty)
        ? _allocCString(nonce)
        : ffi.nullptr;
    const cap = 2048;
    final outPtr = _calloc(cap);
    try {
      final n = fn(pemPtr, htmPtr, htuPtr, noncePtr, outPtr, cap);
      if (n <= 0) {
        throw DpopSigningException(n, detail: _lastError(lib));
      }
      return utf8.decode(outPtr.asTypedList(n));
    } finally {
      _free(pemPtr);
      _free(htmPtr);
      _free(htuPtr);
      _free(noncePtr);
      _free(outPtr);
    }
  }

  static String? _lastError(ffi.DynamicLibrary lib) {
    try {
      final fn = lib.lookupFunction<_GenPemNative, _GenPemDart>(
        'playplay_last_error',
      );
      const cap = 512;
      final outPtr = _calloc(cap);
      try {
        final n = fn(outPtr, cap);
        if (n <= 0) return null;
        return utf8.decode(outPtr.asTypedList(n));
      } finally {
        _free(outPtr);
      }
    } catch (_) {
      return null;
    }
  }

  /// Pure-Rust `extended-metadata` protobuf request builder (null if native
  /// library unavailable, e.g. headless unit tests).
  static Uint8List? tryBuildExtendedMetadataReq(String trackId) {
    try {
      final lib = _openLib();
      final fn = lib.lookupFunction<_CStrOutNative, _CStrOutDart>(
        'playplay_build_extended_metadata_req',
      );
      final idPtr = _allocCString(trackId);
      const cap = 512;
      final outPtr = _calloc(cap);
      try {
        final n = fn(idPtr, outPtr, cap);
        if (n <= 0) return null;
        return Uint8List.fromList(outPtr.asTypedList(n));
      } finally {
        _free(idPtr);
        _free(outPtr);
      }
    } catch (_) {
      return null;
    }
  }

  /// Pure-Rust Ogg Vorbis `file_id` extractor from `extended-metadata` bytes.
  static String? tryParseOggFileId(Uint8List metaPb) {
    try {
      final lib = _openLib();
      final fn = lib.lookupFunction<_BytesInOutNative, _BytesInOutDart>(
        'playplay_parse_ogg_file_id',
      );
      final inPtr = _allocBytes(metaPb);
      const cap = 64;
      final outPtr = _calloc(cap);
      try {
        final n = fn(inPtr, metaPb.length, outPtr, cap);
        if (n <= 0) return null;
        return utf8.decode(outPtr.asTypedList(n));
      } finally {
        _free(inPtr);
        _free(outPtr);
      }
    } catch (_) {
      return null;
    }
  }

  /// Pure-Rust PlayPlay v5 license key request encoder.
  static Uint8List? tryBuildKeyReq() {
    try {
      final lib = _openLib();
      final fn = lib.lookupFunction<_GenPemNative, _GenPemDart>(
        'playplay_build_key_req',
      );
      const cap = 128;
      final outPtr = _calloc(cap);
      try {
        final n = fn(outPtr, cap);
        if (n <= 0) return null;
        return Uint8List.fromList(outPtr.asTypedList(n));
      } finally {
        _free(outPtr);
      }
    } catch (_) {
      return null;
    }
  }

  /// Pure-Rust PlayPlay v5 license response parser -> 16B `obfuscated_key`.
  static Uint8List? tryParseKeyResp(Uint8List respPb) {
    try {
      final lib = _openLib();
      final fn = lib.lookupFunction<_BytesToKey16Native, _BytesToKey16Dart>(
        'playplay_parse_key_resp',
      );
      final inPtr = _allocBytes(respPb);
      final outPtr = _calloc(16);
      try {
        final rc = fn(inPtr, respPb.length, outPtr);
        if (rc != 0) return null;
        return Uint8List.fromList(outPtr.asTypedList(16));
      } finally {
        _free(inPtr);
        _free(outPtr);
      }
    } catch (_) {
      return null;
    }
  }

  /// Pure-Rust `storage-resolve/v2` CDN URL extractor.
  static String? tryParseStorageResolve(Uint8List respPb) {
    try {
      final lib = _openLib();
      final fn = lib.lookupFunction<_BytesInOutNative, _BytesInOutDart>(
        'playplay_parse_storage_resolve',
      );
      final inPtr = _allocBytes(respPb);
      const cap = 2048;
      final outPtr = _calloc(cap);
      try {
        final n = fn(inPtr, respPb.length, outPtr, cap);
        if (n <= 0) return null;
        return utf8.decode(outPtr.asTypedList(n));
      } finally {
        _free(inPtr);
        _free(outPtr);
      }
    } catch (_) {
      return null;
    }
  }

  /// Pure-Rust Desktop `client-token` protobuf request builder.
  static Uint8List? tryBuildClientTokenReq(
    String version,
    String clientId,
    String deviceId,
  ) {
    try {
      final lib = _openLib();
      final fn = lib.lookupFunction<_ClientTokenReqNative, _ClientTokenReqDart>(
        'playplay_build_client_token_req',
      );
      final vPtr = _allocCString(version);
      final cPtr = _allocCString(clientId);
      final dPtr = _allocCString(deviceId);
      const cap = 512;
      final outPtr = _calloc(cap);
      try {
        final n = fn(vPtr, cPtr, dPtr, outPtr, cap);
        if (n <= 0) return null;
        return Uint8List.fromList(outPtr.asTypedList(n));
      } finally {
        _free(vPtr);
        _free(cPtr);
        _free(dPtr);
        _free(outPtr);
      }
    } catch (_) {
      return null;
    }
  }

  /// Pure-Rust `dbrts` protobuf parser -> `(refreshToken, dpopPem)`.
  static ({String refreshToken, String dpopPem})? tryParseDbrts(Uint8List raw) {
    try {
      final lib = _openLib();
      final fn = lib.lookupFunction<_BytesInOutNative, _BytesInOutDart>(
        'playplay_parse_dbrts',
      );
      final inPtr = _allocBytes(raw);
      const cap = 8192;
      final outPtr = _calloc(cap);
      try {
        final n = fn(inPtr, raw.length, outPtr, cap);
        if (n <= 0) return null;
        final map =
            jsonDecode(utf8.decode(outPtr.asTypedList(n)))
                as Map<String, dynamic>;
        final rt = map['refresh_token'] as String? ?? '';
        final pem = map['dpop_pem'] as String? ?? '';
        if (rt.isEmpty || pem.isEmpty) return null;
        return (refreshToken: rt, dpopPem: pem);
      } finally {
        _free(inPtr);
        _free(outPtr);
      }
    } catch (_) {
      return null;
    }
  }

  /// Pure-Rust QR code encoder -> `(size, modules)` (`0`/`1`, row-major).
  static ({int size, Uint8List modules})? tryEncodeQr(String text) {
    try {
      final lib = _openLib();
      final fn = lib.lookupFunction<_CStrOutNative, _CStrOutDart>(
        'flutify_qr_encode',
      );
      final inPtr = _allocCString(text);
      const cap = 41 * 41;
      final outPtr = _calloc(cap);
      try {
        final size = fn(inPtr, outPtr, cap);
        if (size <= 0 || size * size > cap) return null;
        return (
          size: size,
          modules: Uint8List.fromList(outPtr.asTypedList(size * size)),
        );
      } finally {
        _free(inPtr);
        _free(outPtr);
      }
    } catch (_) {
      return null;
    }
  }

  /// Pure-Rust lyrics formatter (LRC / enhanced word-synced LRC / plain TXT).
  /// Returns null when the native library is unavailable (e.g. unit tests).
  static String? tryFormatLyricsJson(String inputJson) {
    try {
      final lib = _openLib();
      final fn = lib.lookupFunction<_CStrOutNative, _CStrOutDart>(
        'flutify_format_lyrics_json',
      );
      final inPtr = _allocCString(inputJson);
      var cap = inputJson.length * 2 + 4096;
      if (cap < 16384) cap = 16384;
      try {
        for (var attempt = 0; attempt < 2; attempt++) {
          final outPtr = _calloc(cap);
          try {
            final n = fn(inPtr, outPtr, cap);
            if (n >= 0) {
              return utf8.decode(outPtr.asTypedList(n));
            }
            if (n == -4 && attempt == 0) {
              cap *= 4;
              continue;
            }
            return null;
          } finally {
            _free(outPtr);
          }
        }
        return null;
      } finally {
        _free(inPtr);
      }
    } catch (_) {
      return null;
    }
  }

  /// Pure-Rust RGBA cover palette extractor for `RhythmPalette.fromRgba`.
  static ({List<int> argb, double strength})? tryExtractRhythmPalette(
    Uint8List rgba,
  ) {
    if (kIsWeb) return null;
    try {
      final lib = _openLib();
      final fn = lib.lookupFunction<_RhythmPaletteNative, _RhythmPaletteDart>(
        'flutify_rhythm_palette_from_rgba',
      );
      final inPtr = rgba.isEmpty ? ffi.nullptr : _allocBytes(rgba);
      final argbPtr = _calloc(12).cast<ffi.Uint32>();
      final strengthPtr = _calloc(8).cast<ffi.Double>();
      try {
        final rc = fn(inPtr, rgba.length, argbPtr, strengthPtr);
        if (rc != 0) return null;
        final argbView = argbPtr.asTypedList(3);
        return (
          argb: [argbView[0], argbView[1], argbView[2]],
          strength: strengthPtr.value,
        );
      } finally {
        if (inPtr != ffi.nullptr) _free(inPtr);
        _free(argbPtr.cast<ffi.Uint8>());
        _free(strengthPtr.cast<ffi.Uint8>());
      }
    } catch (_) {
      return null;
    }
  }

  /// Pure-Rust OAuth PKCE `(verifier, challenge)` generator using OS CSPRNG
  /// and SHA-256.
  static ({String verifier, String challenge})? tryGeneratePkce() {
    if (kIsWeb) return null;
    try {
      final lib = _openLib();
      final fn = lib.lookupFunction<_GenPemNative, _GenPemDart>(
        'playplay_generate_pkce_json',
      );
      const cap = 512;
      final outPtr = _calloc(cap);
      try {
        final n = fn(outPtr, cap);
        if (n <= 0) return null;
        final map =
            jsonDecode(utf8.decode(outPtr.asTypedList(n)))
                as Map<String, dynamic>;
        final verifier = map['verifier'] as String? ?? '';
        final challenge = map['challenge'] as String? ?? '';
        if (verifier.isEmpty || challenge.isEmpty) return null;
        return (verifier: verifier, challenge: challenge);
      } finally {
        _free(outPtr);
      }
    } catch (_) {
      return null;
    }
  }

  /// Pure-Rust Spotify Audio Analysis JSON parser for `TrackRhythm`.
  /// Returns the compact little-endian binary payload (empty `Uint8List` when
  /// the analysis has no beats), or `null` if native FFI is unavailable.
  static Uint8List? tryParseTrackRhythmBinary(Uint8List jsonBytes) {
    if (kIsWeb || jsonBytes.isEmpty) return null;
    try {
      final lib = _openLib();
      final fn = lib.lookupFunction<_BytesInOutNative, _BytesInOutDart>(
        'flutify_parse_track_rhythm',
      );
      final inPtr = _allocBytes(jsonBytes);
      var cap = 131072;
      try {
        for (var attempt = 0; attempt < 3; attempt++) {
          final outPtr = _calloc(cap);
          try {
            final n = fn(inPtr, jsonBytes.length, outPtr, cap);
            if (n == 0) return Uint8List(0);
            if (n > 0) {
              return Uint8List.fromList(outPtr.asTypedList(n));
            }
            if (n == -4 && attempt < 2) {
              cap *= 4;
              continue;
            }
            return null;
          } finally {
            _free(outPtr);
          }
        }
        return null;
      } finally {
        _free(inPtr);
      }
    } catch (_) {
      return null;
    }
  }
}
