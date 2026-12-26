/// A small lexer that separates comments from the rest of a source file.
///
/// It understands just enough of each language (strings, raw strings,
/// interpolation, nested block comments) to tell a real comment from text
/// that only looks like one, such as `//` inside a URL string. It is used by
/// the architecture tests and is not meant to be a full tokenizer.
library;

/// What a [SourceSegment] holds.
enum SegmentKind { code, string, comment }

/// A run of source text of a single [kind], starting at [line] (1-based).
class SourceSegment {
  final SegmentKind kind;
  final String text;
  final int line;

  const SourceSegment(this.kind, this.text, this.line);

  @override
  String toString() => '${kind.name}@$line: $text';
}

/// The comment and string syntax of one language family.
class CommentSyntax {
  /// Markers that start a comment running to the end of the line.
  final List<String> lineComments;

  /// Block comment delimiters, or null when the language has none.
  final (String, String)? blockComment;

  /// Whether block comments nest (`/* /* */ */` is one comment).
  final bool nestedBlocks;

  /// Quote characters that start a string literal.
  final List<String> quotes;

  /// Whether `'''` and `"""` start multi-line strings.
  final bool tripleQuotes;

  /// Whether `${...}` inside a string contains code (Dart, Kotlin, JS).
  final bool braceInterpolation;

  /// Whether `r'...'` / `r"..."` is a raw string (Dart).
  final bool dartRawStrings;

  /// Whether `r#"..."#` / `br"..."` is a raw string and `'a` may be a
  /// lifetime rather than a character literal (Rust).
  final bool rustLiterals;

  /// Whether `\` escapes the next character inside strings.
  final bool backslashEscapes;

  /// Whether a line comment marker only counts at the start of a line or
  /// after whitespace (`#` in YAML and shell: `a#b` is not a comment).
  final bool markerNeedsSpace;

  const CommentSyntax({
    this.lineComments = const ['//'],
    this.blockComment = ('/*', '*/'),
    this.nestedBlocks = false,
    this.quotes = const ['"', "'"],
    this.tripleQuotes = false,
    this.braceInterpolation = false,
    this.dartRawStrings = false,
    this.rustLiterals = false,
    this.backslashEscapes = true,
    this.markerNeedsSpace = false,
  });

  static const dart = CommentSyntax(
    nestedBlocks: true,
    tripleQuotes: true,
    braceInterpolation: true,
    dartRawStrings: true,
  );
  static const rust = CommentSyntax(
    nestedBlocks: true,
    quotes: ['"', "'"],
    rustLiterals: true,
  );
  static const kotlin = CommentSyntax(
    nestedBlocks: true,
    tripleQuotes: true,
    braceInterpolation: true,
  );
  static const swift = CommentSyntax(nestedBlocks: true, quotes: ['"']);
  static const cFamily = CommentSyntax();
  static const javaScript = CommentSyntax(
    quotes: ['"', "'", '`'],
    braceInterpolation: true,
  );
  static const hash = CommentSyntax(
    lineComments: ['#'],
    blockComment: null,
    tripleQuotes: true,
    markerNeedsSpace: true,
  );
  static const powerShell = CommentSyntax(
    lineComments: ['#'],
    blockComment: ('<#', '#>'),
    backslashEscapes: false,
    markerNeedsSpace: true,
  );
  static const xml = CommentSyntax(
    lineComments: [],
    blockComment: ('<!--', '-->'),
    quotes: [],
  );

  /// The syntax for a file, chosen by its name, or null when unknown.
  static CommentSyntax? forPath(String path) {
    final name = path.split('/').last.toLowerCase();
    final ext = name.contains('.') ? name.split('.').last : '';
    if (name == 'cmakelists.txt' || name == 'podfile' || name == '.gitignore') {
      return hash;
    }
    return switch (ext) {
      'dart' => dart,
      'rs' => rust,
      'kt' || 'kts' || 'gradle' => kotlin,
      'swift' => swift,
      'c' || 'cc' || 'cpp' || 'h' || 'hpp' || 'm' || 'mm' || 'frag' => cFamily,
      'js' || 'cjs' || 'mjs' || 'ts' || 'ets' => javaScript,
      'py' ||
      'sh' ||
      'yml' ||
      'yaml' ||
      'toml' ||
      'properties' ||
      'cmake' => hash,
      'ps1' => powerShell,
      'xml' || 'svg' => xml,
      _ => null,
    };
  }
}

/// Splits [source] into code, string and comment segments.
List<SourceSegment> splitSource(String source, CommentSyntax syntax) =>
    _Lexer(source, syntax).run();

/// The comments in [source], in order.
Iterable<SourceSegment> commentsOf(String source, CommentSyntax syntax) =>
    splitSource(source, syntax).where((s) => s.kind == SegmentKind.comment);

class _Lexer {
  _Lexer(this.src, this.syntax);

  final String src;
  final CommentSyntax syntax;
  final List<SourceSegment> out = [];
  int pos = 0;
  int line = 1;

  /// Start of the pending code run, and the line it starts on.
  int codeStart = 0;
  int codeLine = 1;

  /// Brace depth of each enclosing `${` interpolation, innermost last.
  final List<int> interpolationDepth = [];

  /// The string each open interpolation returns to, innermost last.
  final List<_StringKind> interpolationStrings = [];

  List<SourceSegment> run() {
    while (pos < src.length) {
      if (_atInterpolationEnd()) {
        _flushCode();
        pos++;
        interpolationDepth.removeLast();
        final kind = interpolationStrings.removeLast();
        // The closing brace starts the string segment that follows.
        _lexString(kind, pos - 1, line);
        continue;
      }
      if (_tryComment() || _tryString()) continue;
      final c = src[pos];
      if (interpolationDepth.isNotEmpty) {
        if (c == '{') interpolationDepth[interpolationDepth.length - 1]++;
        if (c == '}') interpolationDepth[interpolationDepth.length - 1]--;
      }
      _advance(1);
    }
    _flushCode();
    return out;
  }

  bool _atInterpolationEnd() =>
      interpolationDepth.isNotEmpty &&
      interpolationDepth.last == 0 &&
      src[pos] == '}';

  void _advance(int n) {
    for (var i = 0; i < n && pos < src.length; i++) {
      if (src[pos] == '\n') line++;
      pos++;
    }
  }

  void _flushCode() {
    if (pos > codeStart) {
      out.add(
        SourceSegment(
          SegmentKind.code,
          src.substring(codeStart, pos),
          codeLine,
        ),
      );
    }
    codeStart = pos;
    codeLine = line;
  }

  void _emit(SegmentKind kind, int start, int startLine) {
    out.add(SourceSegment(kind, src.substring(start, pos), startLine));
    codeStart = pos;
    codeLine = line;
  }

  bool _tryComment() {
    final spaced =
        !syntax.markerNeedsSpace ||
        pos == 0 ||
        ' \t\r\n'.contains(src[pos - 1]);
    for (final marker in syntax.lineComments) {
      if (spaced && src.startsWith(marker, pos)) {
        _flushCode();
        final start = pos, startLine = line;
        final end = src.indexOf('\n', pos);
        _advance((end < 0 ? src.length : end) - pos);
        _emit(SegmentKind.comment, start, startLine);
        return true;
      }
    }
    final block = syntax.blockComment;
    if (block != null && src.startsWith(block.$1, pos)) {
      _flushCode();
      final start = pos, startLine = line;
      var depth = 0;
      while (pos < src.length) {
        if (src.startsWith(block.$1, pos) &&
            (depth == 0 || syntax.nestedBlocks)) {
          depth++;
          _advance(block.$1.length);
        } else if (src.startsWith(block.$2, pos)) {
          depth--;
          _advance(block.$2.length);
          if (depth == 0) break;
        } else {
          _advance(1);
        }
      }
      _emit(SegmentKind.comment, start, startLine);
      return true;
    }
    return false;
  }

  bool _tryString() {
    final c = src[pos];
    if (syntax.rustLiterals && _tryRustLiteral()) return true;
    var raw = false;
    var prefix = 0;
    if (syntax.dartRawStrings &&
        c == 'r' &&
        pos + 1 < src.length &&
        (src[pos + 1] == '"' || src[pos + 1] == "'") &&
        !_isIdentifierChar(pos - 1)) {
      raw = true;
      prefix = 1;
    }
    final q = pos + prefix < src.length ? src[pos + prefix] : '';
    if (!syntax.quotes.contains(q)) return false;
    if (prefix == 0 &&
        q == "'" &&
        _isIdentifierChar(pos - 1) &&
        !syntax.tripleQuotes) {
      // An apostrophe right after a word (C, Swift) is not a quote.
      return false;
    }
    _flushCode();
    final start = pos, startLine = line;
    _advance(prefix);
    final triple = syntax.tripleQuotes && src.startsWith(q * 3, pos);
    final delimiter = triple ? q * 3 : q;
    _advance(delimiter.length);
    _lexString(_StringKind(delimiter, raw), start, startLine);
    return true;
  }

  /// Lexes the body of a string whose opening quote is already consumed.
  void _lexString(_StringKind kind, int start, int startLine) {
    while (pos < src.length) {
      final c = src[pos];
      if (!kind.raw && syntax.backslashEscapes && c == '\\') {
        _advance(2);
        continue;
      }
      if (src.startsWith(kind.delimiter, pos)) {
        _advance(kind.delimiter.length);
        _emit(SegmentKind.string, start, startLine);
        return;
      }
      if (!kind.raw &&
          syntax.braceInterpolation &&
          src.startsWith(r'${', pos)) {
        _advance(2);
        _emit(SegmentKind.string, start, startLine);
        interpolationDepth.add(0);
        interpolationStrings.add(kind);
        return;
      }
      if (kind.delimiter.length == 1 && c == '\n' && kind.delimiter != '`') {
        // Unterminated single-line string: stop at the line end.
        _emit(SegmentKind.string, start, startLine);
        return;
      }
      _advance(1);
    }
    _emit(SegmentKind.string, start, startLine);
  }

  /// Rust: `r#"..."#`, `br"..."`, `b'x'`, char literals and lifetimes.
  bool _tryRustLiteral() {
    final c = src[pos];
    if (c != 'r' && c != 'b' && c != "'") return false;
    final rest = src.substring(pos, (pos + 4).clamp(0, src.length));
    final rawMatch = _isIdentifierChar(pos - 1)
        ? null
        : _rustRawStart.firstMatch(
            src.substring(pos, (pos + 64).clamp(0, src.length)),
          );
    if (rawMatch != null) {
      _flushCode();
      final start = pos, startLine = line;
      final closing = '"${rawMatch[1]}';
      _advance(rawMatch[0]!.length);
      final end = src.indexOf(closing, pos);
      _advance((end < 0 ? src.length : end + closing.length) - pos);
      _emit(SegmentKind.string, start, startLine);
      return true;
    }
    if (rest.startsWith("'") || rest.startsWith("b'")) {
      final offset = rest.startsWith("b'") ? 1 : 0;
      final charMatch = _rustChar.firstMatch(
        src.substring(pos + offset, (pos + offset + 16).clamp(0, src.length)),
      );
      if (charMatch == null) {
        // A lifetime such as `'a` or `'static`: plain code.
        return false;
      }
      _flushCode();
      final start = pos, startLine = line;
      _advance(offset + charMatch[0]!.length);
      _emit(SegmentKind.string, start, startLine);
      return true;
    }
    return false;
  }

  bool _isIdentifierChar(int index) {
    if (index < 0 || index >= src.length) return false;
    final c = src.codeUnitAt(index);
    return (c >= 48 && c <= 57) ||
        (c >= 65 && c <= 90) ||
        (c >= 97 && c <= 122) ||
        c == 95 ||
        c == 36;
  }
}

final _rustRawStart = RegExp(r'^b?r(#*)"');
final _rustChar = RegExp(
  r"^'(\\(x[0-9a-fA-F]{2}|u\{[0-9a-fA-F]+\}|.)|[^\\'])'",
);

class _StringKind {
  final String delimiter;
  final bool raw;

  const _StringKind(this.delimiter, this.raw);
}
