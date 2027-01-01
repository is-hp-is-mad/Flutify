import 'dart:convert';
import 'dart:typed_data';

/// A QR code for a short text, like the address on a TV's sign-in page.
///
/// Byte mode, error correction level M, versions 1 to 6: up to 106 bytes.
class QrCode {
  /// Modules along each side.
  final int size;
  final Uint8List _dark;
  final List<bool> _fixed;

  QrCode._(this.size)
    : _dark = Uint8List(size * size),
      _fixed = List.filled(size * size, false);

  bool isDark(int row, int column) => _dark[row * size + column] == 1;

  /// Data bytes, error correction bytes per block, and blocks by version.
  static const List<(int, int, int)> _versions = [
    (16, 10, 1),
    (28, 16, 1),
    (44, 26, 1),
    (64, 18, 2),
    (86, 24, 2),
    (108, 16, 4),
  ];

  /// Null when [text] is too long.
  static QrCode? encode(String text) {
    final bytes = utf8.encode(text);
    final index = _versions.indexWhere((v) => bytes.length + 2 <= v.$1);
    if (index < 0) return null;
    final code = QrCode._(21 + 4 * index)
      .._drawFixed()
      .._drawData(_codewords(bytes, _versions[index]))
      .._mask();
    return code;
  }

  void _set(int row, int column, bool dark) {
    _dark[row * size + column] = dark ? 1 : 0;
    _fixed[row * size + column] = true;
  }

  void _drawFixed() {
    for (var i = 0; i < size; i++) {
      _set(6, i, i.isEven);
      _set(i, 6, i.isEven);
    }
    for (final (top, left) in [(0, 0), (0, size - 7), (size - 7, 0)]) {
      for (var y = -1; y <= 7; y++) {
        for (var x = -1; x <= 7; x++) {
          final row = top + y, column = left + x;
          if (row < 0 || row >= size || column < 0 || column >= size) continue;
          // Rings around the center
          final ring = _larger((y - 3).abs(), (x - 3).abs());
          _set(row, column, ring != 2 && ring != 4);
        }
      }
    }
    if (size > 21) {
      for (var y = -2; y <= 2; y++) {
        for (var x = -2; x <= 2; x++) {
          _set(size - 7 + y, size - 7 + x, _larger(y.abs(), x.abs()) != 1);
        }
      }
    }
    _drawFormat(0);
  }

  static int _larger(int a, int b) => a > b ? a : b;

  /// Which mask is used, twice, with its own error correction.
  void _drawFormat(int mask) {
    // Level M is 00
    var rest = mask << 10;
    for (var i = 4; i >= 0; i--) {
      if (rest >> (i + 10) & 1 == 1) rest ^= 0x537 << i;
    }
    final bits = (mask << 10 | rest) ^ 0x5412;
    for (var i = 0; i < 15; i++) {
      final dark = bits >> i & 1 == 1;
      final (row, column) = switch (i) {
        < 6 => (i, 8),
        6 || 7 => (i + 1, 8),
        8 => (8, 7),
        _ => (8, 14 - i),
      };
      _set(row, column, dark);
      i < 8 ? _set(8, size - 1 - i, dark) : _set(size - 15 + i, 8, dark);
    }
    _set(size - 8, 8, true);
  }

  /// Two columns at a time, up and down from the right.
  void _drawData(Uint8List codewords) {
    var bit = 0;
    var up = true;
    for (var right = size - 1; right > 0; right -= 2, up = !up) {
      if (right == 6) right--;
      for (var i = 0; i < size; i++) {
        final row = up ? size - 1 - i : i;
        for (final column in [right, right - 1]) {
          final at = row * size + column;
          if (_fixed[at]) continue;
          if (bit < codewords.length * 8) {
            _dark[at] = codewords[bit >> 3] >> (7 - (bit & 7)) & 1;
          }
          bit++;
        }
      }
    }
  }

  static bool _inMask(int mask, int r, int c) => switch (mask) {
    0 => (r + c) % 2 == 0,
    1 => r % 2 == 0,
    2 => c % 3 == 0,
    3 => (r + c) % 3 == 0,
    4 => (r ~/ 2 + c ~/ 3) % 2 == 0,
    5 => r * c % 2 + r * c % 3 == 0,
    6 => (r * c % 2 + r * c % 3) % 2 == 0,
    _ => ((r + c) % 2 + r * c % 3) % 2 == 0,
  };

  void _toggle(int mask) {
    for (var i = 0; i < _dark.length; i++) {
      if (!_fixed[i] && _inMask(mask, i ~/ size, i % size)) _dark[i] ^= 1;
    }
  }

  /// Takes the mask that leaves the fewest even areas, which are hard to scan.
  void _mask() {
    var best = 0;
    int? fewest;
    for (var mask = 0; mask < 8; mask++) {
      _toggle(mask);
      _drawFormat(mask);
      final even = _evenAreas();
      _toggle(mask);
      if (fewest == null || even < fewest) {
        fewest = even;
        best = mask;
      }
    }
    _toggle(best);
    _drawFormat(best);
  }

  int _evenAreas() {
    var count = 0;
    for (var a = 0; a < size; a++) {
      var row = 1, column = 1;
      for (var b = 1; b < size; b++) {
        row = isDark(a, b) == isDark(a, b - 1) ? row + 1 : 1;
        column = isDark(b, a) == isDark(b - 1, a) ? column + 1 : 1;
        for (final run in [row, column]) {
          if (run == 5) count += 3;
          if (run > 5) count++;
        }
        if (a == 0) continue;
        final dark = isDark(a, b);
        if (dark == isDark(a - 1, b) &&
            dark == isDark(a, b - 1) &&
            dark == isDark(a - 1, b - 1)) {
          count += 3;
        }
      }
    }
    return count;
  }

  static Uint8List _codewords(List<int> bytes, (int, int, int) version) {
    final (length, corrections, blocks) = version;
    // Four bits for the mode, then the length, so everything is shifted
    final plain = [4, bytes.length >> 4, bytes.length & 15];
    final nibbles = [
      ...plain,
      for (final b in bytes) ...[b >> 4, b & 15],
      0,
    ];
    final data = Uint8List(length);
    for (var i = 0; i < length; i++) {
      data[i] = i * 2 < nibbles.length
          ? nibbles[i * 2] << 4 | nibbles[i * 2 + 1]
          : (i - nibbles.length ~/ 2).isEven
          ? 0xEC
          : 0x11;
    }
    final size = length ~/ blocks;
    final parts = [
      for (var i = 0; i < blocks; i++) data.sublist(i * size, (i + 1) * size),
    ];
    final checks = [for (final part in parts) _corrections(part, corrections)];
    return Uint8List.fromList([
      for (var i = 0; i < size; i++)
        for (final part in parts) part[i],
      for (var i = 0; i < corrections; i++)
        for (final check in checks) check[i],
    ]);
  }

  static int _multiply(int a, int b) {
    var result = 0;
    for (var i = 7; i >= 0; i--) {
      result = result << 1 ^ (result >> 7) * 0x11D;
      result ^= (b >> i & 1) * a;
    }
    return result;
  }

  /// Reed-Solomon.
  static Uint8List _corrections(Uint8List data, int length) {
    final divisor = Uint8List(length)..[length - 1] = 1;
    var root = 1;
    for (var i = 0; i < length; i++) {
      for (var j = 0; j < length; j++) {
        divisor[j] = _multiply(divisor[j], root);
        if (j + 1 < length) divisor[j] ^= divisor[j + 1];
      }
      root = _multiply(root, 2);
    }
    final rest = Uint8List(length);
    for (final byte in data) {
      final factor = byte ^ rest[0];
      rest.setRange(0, length - 1, rest, 1);
      rest[length - 1] = 0;
      for (var i = 0; i < length; i++) {
        rest[i] ^= _multiply(divisor[i], factor);
      }
    }
    return rest;
  }
}
