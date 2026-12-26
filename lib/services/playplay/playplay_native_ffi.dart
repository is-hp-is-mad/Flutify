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

typedef _GenPemNative = ffi.Int32 Function(ffi.Pointer<ffi.Uint8>, ffi.IntPtr);
typedef _GenPemDart = int Function(ffi.Pointer<ffi.Uint8>, int);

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
    final fn = lib.lookupFunction<_DecryptRangeNative, _DecryptRangeDart>(
      'playplay_decrypt_range',
    );
    final keyPtr = _allocBytes(aesKey);
    final inPtr = _allocBytes(encrypted);
    final outPtr = _calloc(encrypted.length);
    try {
      final rc = fn(keyPtr, fileOffset, inPtr, outPtr, encrypted.length);
      if (rc != 0) throw StateError('playplay_decrypt_range failed (rc=$rc)');
      return Uint8List.fromList(outPtr.asTypedList(encrypted.length));
    } finally {
      _free(keyPtr);
      _free(inPtr);
      _free(outPtr);
    }
  }

  /// Offloads 16B obfuscated_key -> 16B plaintext AES-128 K0 to a worker isolate.
  static Future<Uint8List> extractAudioKey(Uint8List obfKey) {
    if (kIsWeb) {
      throw UnsupportedError('PlayPlayNativeFfi is not available on web');
    }
    return Isolate.run(() => _extractKeySync(obfKey));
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
      if (n <= 0) throw StateError('playplay_make_dpop_jwt failed (rc=$n)');
      return utf8.decode(outPtr.asTypedList(n));
    } finally {
      _free(pemPtr);
      _free(htmPtr);
      _free(htuPtr);
      _free(noncePtr);
      _free(outPtr);
    }
  }
}
