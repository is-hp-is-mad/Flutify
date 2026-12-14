import 'dart:convert';
import 'dart:isolate';
import 'dart:typed_data';

/// JSON responses larger than this are decoded in a background isolate.
///
/// Spawning an isolate has a fixed cost of about 1~2ms, so small responses
/// are faster to decode directly; for responses of a few hundred KB to
/// several MB, such as the home page (up to 99 sections), large playlist
/// pages and album / artist pages, UTF-8 + JSON decoding takes tens of
/// milliseconds on the main thread, which is a visible dropped frame on a
/// phone.
const int jsonOffMainThreshold = 64 * 1024;

/// Decodes UTF-8 encoded JSON bytes into Dart objects; anything larger than
/// [jsonOffMainThreshold] goes to a background isolate.
///
/// The result is transferred back via `Isolate.exit` (not copied piece by
/// piece), so the main thread only pays for one very short handoff.
/// Decode failures throw [FormatException], same as
/// `jsonDecode(utf8.decode(bytes))`.
Future<Object?> decodeJsonBytes(Uint8List bytes) {
  if (bytes.length < jsonOffMainThreshold) {
    // Future.sync: decode synchronously, but still surface parse errors as a
    // failed Future, consistent with the large-response branch
    return Future.sync(() => _decode(bytes));
  }
  return Isolate.run(() => _decode(bytes), debugName: 'json-decode');
}

Object? _decode(Uint8List bytes) => jsonDecode(utf8.decode(bytes));
