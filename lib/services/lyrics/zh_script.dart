import '../../core/rust_core.dart';
import '../../src/rust/api/lyrics.dart' as rust;
import 'zh_script_table.dart';

/// Simplified/Traditional Chinese: decides whether a piece of Chinese text
/// leans Simplified or Traditional, and converts between them (the Rust side
/// uses OpenCC `zhconv` phrase-level disambiguation).
class ZhScript {
  ZhScript._();

  static final Map<int, int> _toSimp = _pairs(tradToSimpFrom, tradToSimpTo);
  static final Map<int, int> _toTrad = _pairs(simpToTradFrom, simpToTradTo);

  static Map<int, int> _pairs(String from, String to) {
    final a = from.codeUnits, b = to.codeUnits;
    return {for (var i = 0; i < a.length && i < b.length; i++) a[i]: b[i]};
  }

  /// Number of Traditional-only characters (ones that change when converted to
  /// Simplified).
  static int countTraditional(String text) {
    if (RustCore.ready) {
      return rust.zhCountTraditional(text: text);
    }
    return _count(text, _toSimp);
  }

  /// Number of Simplified-only characters (ones that change when converted to
  /// Traditional).
  static int countSimplified(String text) {
    if (RustCore.ready) {
      return rust.zhCountSimplified(text: text);
    }
    return _count(text, _toTrad);
  }

  static int _count(String text, Map<int, int> map) {
    var n = 0;
    for (final c in text.codeUnits) {
      if (map.containsKey(c)) n++;
    }
    return n;
  }

  /// Converts to Simplified ([toSimplified] true) or Traditional (the Rust side
  /// uses OpenCC phrase-level disambiguation).
  static String convert(String text, {required bool toSimplified}) {
    if (RustCore.ready) {
      return rust.zhConvert(text: text, toSimplified: toSimplified);
    }
    final map = toSimplified ? _toSimp : _toTrad;
    final units = text.codeUnits;
    List<int>? out;
    for (var i = 0; i < units.length; i++) {
      final mapped = map[units[i]];
      if (mapped == null) continue;
      (out ??= List.of(units))[i] = mapped;
    }
    return out == null ? text : String.fromCharCodes(out);
  }
}
