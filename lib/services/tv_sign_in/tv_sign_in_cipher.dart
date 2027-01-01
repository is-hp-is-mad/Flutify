import 'dart:convert';
import 'dart:math';
import 'dart:typed_data';

import 'package:crypto/crypto.dart';

/// Protects the sign-in on its way from the phone to the TV. Both are on the
/// same network, but so is everyone else there.
///
/// The key only ever travels as the picture of the QR code: the TV draws it
/// and the phone scans it. Data is encrypted with HMAC-SHA256 as a stream and
/// then signed with a second key made from the same one.
class TvSignInCipher {
  static const int keyLength = 16;
  static const int _nonceLength = 16;
  static const int _tagLength = 32;

  final Uint8List key;

  TvSignInCipher(this.key) : assert(key.length == keyLength);

  factory TvSignInCipher.random() => TvSignInCipher(_random(keyLength));

  /// Null unless [text] is a key as written by [encoded].
  static TvSignInCipher? parse(String text) {
    try {
      final key = base64Url.decode(base64Url.normalize(text));
      return key.length == keyLength ? TvSignInCipher(key) : null;
    } on FormatException {
      return null;
    }
  }

  String get encoded => base64Url.encode(key).replaceAll('=', '');

  /// Four digits that both screens show, to see that they mean each other.
  String get code {
    final digest = Hmac(sha256, key).convert(utf8.encode('code')).bytes;
    final number = (digest[0] << 16 | digest[1] << 8 | digest[2]) % 10000;
    return number.toString().padLeft(4, '0');
  }

  static Uint8List _random(int length) {
    final random = Random.secure();
    return Uint8List.fromList([
      for (var i = 0; i < length; i++) random.nextInt(256),
    ]);
  }

  Uint8List seal(List<int> plain) {
    final nonce = _random(_nonceLength);
    final body = [...nonce, ..._stream(nonce, plain)];
    return Uint8List.fromList([...body, ..._tag(body)]);
  }

  /// Null when [sealed] was not made with this key, or changed on the way.
  Uint8List? open(List<int> sealed) {
    if (sealed.length < _nonceLength + _tagLength) return null;
    final body = sealed.sublist(0, sealed.length - _tagLength);
    final tag = sealed.sublist(body.length);
    final expected = _tag(body);
    var difference = 0;
    for (var i = 0; i < _tagLength; i++) {
      difference |= tag[i] ^ expected[i];
    }
    if (difference != 0) return null;
    return _stream(body.sublist(0, _nonceLength), body.sublist(_nonceLength));
  }

  List<int> _derived(String purpose) =>
      Hmac(sha256, key).convert(utf8.encode(purpose)).bytes;

  List<int> _tag(List<int> body) =>
      Hmac(sha256, _derived('sign')).convert(body).bytes;

  Uint8List _stream(List<int> nonce, List<int> data) {
    final hmac = Hmac(sha256, _derived('encrypt'));
    final out = Uint8List(data.length);
    for (var block = 0; block * 32 < data.length; block++) {
      final pad = hmac.convert([...nonce, block >> 8 & 255, block & 255]).bytes;
      for (var i = block * 32; i < min(data.length, block * 32 + 32); i++) {
        out[i] = data[i] ^ pad[i & 31];
      }
    }
    return out;
  }
}
