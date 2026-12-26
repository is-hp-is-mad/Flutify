// Enforces the rule that code comments are written in English.
//
// Text in user-facing strings (log lines, test names, localized resources) is
// not affected; only comments are checked. To quote non-English text in a
// comment, for example a lyric sample or a server message, wrap it in
// backticks: `like this`.
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

import 'support/source_comments.dart';

/// Folders whose source files are checked.
const _roots = [
  '.github',
  'android',
  'lib',
  'linux',
  'macos',
  'ohos',
  'packages',
  'rust',
  'rust_builder',
  'test',
  'tool',
  'windows',
];

/// Generated files, which are rewritten by their generators.
bool _isGenerated(String path) =>
    path.startsWith('lib/src/rust/') ||
    path.startsWith('lib/l10n/app_localizations') ||
    path.endsWith('frb_generated.rs') ||
    path.endsWith('frb_generated.io.rs') ||
    path.endsWith('frb_generated.web.rs') ||
    path.endsWith('.g.dart') ||
    path.endsWith('.freezed.dart') ||
    path.contains('/GeneratedPluginRegistrant') ||
    path.contains('/generated_plugin') ||
    path.contains('/Flutter/ephemeral/') ||
    path.endsWith('/Podfile.lock');

/// CJK ideographs, kana, hangul, and CJK / full-width punctuation.
final _nonEnglish = RegExp('[　-〿぀-ヿ㐀-䶿一-鿿가-힯＀-￯]');

/// Backtick spans, where quoting non-English text is allowed.
final _quoted = RegExp('`[^`\n]*`');

void main() {
  test('comments are written in English', () {
    final files = _trackedFiles();
    expect(files, isNotEmpty);
    final offenders = <String>[];
    for (final path in files) {
      final syntax = CommentSyntax.forPath(path);
      if (syntax == null || _isGenerated(path)) continue;
      final source = File(path).readAsStringSync();
      if (!_nonEnglish.hasMatch(source)) continue;
      for (final comment in commentsOf(source, syntax)) {
        final text = comment.text.replaceAll(_quoted, '');
        if (_nonEnglish.hasMatch(text)) {
          final first = comment.text.split('\n').first.trim();
          offenders.add('$path:${comment.line}: $first');
        }
      }
    }
    expect(
      offenders,
      isEmpty,
      reason:
          '${offenders.length} comments contain non-English text:\n'
          '${offenders.take(50).join('\n')}',
    );
  });
}

/// Source files under [_roots], from git when available.
List<String> _trackedFiles() {
  try {
    final result = Process.runSync('git', ['ls-files', '--', ..._roots]);
    if (result.exitCode == 0) {
      return (result.stdout as String)
          .split('\n')
          .where((p) => p.isNotEmpty && File(p).existsSync())
          .toList();
    }
  } on ProcessException {
    // Fall through to a directory walk.
  }
  return [
    for (final root in _roots)
      if (Directory(root).existsSync())
        for (final entity in Directory(root).listSync(recursive: true))
          if (entity is File &&
              !entity.path.contains('/build/') &&
              !entity.path.contains('/.dart_tool/') &&
              !entity.path.contains('/target/'))
            entity.path.replaceAll('\\', '/'),
  ];
}
