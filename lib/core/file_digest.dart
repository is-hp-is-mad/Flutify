import 'dart:io';

import 'package:crypto/crypto.dart';

import '../src/rust/api/protocol.dart' as rust;
import 'rust_core.dart';

/// SHA-256 of a file (lowercase hex).
///
/// At runtime Rust computes it as a stream on a background thread (update
/// packages and cache files are often hundreds of MB, which is slow in Dart);
/// unit test environments without the Rust core fall back to package:crypto.
Future<String> sha256OfFile(File file) async {
  if (RustCore.ready) return rust.sha256File(path: file.path);
  return (await sha256.bind(file.openRead()).first).toString();
}
