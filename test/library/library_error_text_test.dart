import 'package:flutify_app/l10n/app_localizations.dart';
import 'package:flutify_app/services/library/http_error_detail.dart';
import 'package:flutify_app/services/library/library_source.dart';
import 'package:flutify_app/ui/widgets/library_error_text.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  final zh = lookupAppLocalizations(const Locale('zh'));

  group('同步歌单失败的提示说清是哪一步', () {
    LibrarySourceException err(LibraryWriteStep step) => LibrarySourceException(
      'x',
      400,
      LibraryErrorKind.writeFailed,
      'HTTP 400 · bad request',
      step,
    );

    test('各步骤', () {
      expect(
        libraryErrorText(zh, err(LibraryWriteStep.saveToLibrary)),
        '加入音乐库失败：HTTP 400 · bad request',
      );
      expect(
        libraryErrorText(zh, err(LibraryWriteStep.createPlaylist)),
        '新建歌单失败：HTTP 400 · bad request',
      );
      expect(
        libraryErrorText(zh, err(LibraryWriteStep.addNewToLibrary)),
        '歌单已建好，但加入音乐库失败：HTTP 400 · bad request',
      );
    });

    test('没有步骤时保持原来的提示', () {
      expect(
        libraryErrorText(
          zh,
          const LibrarySourceException('x', 400, LibraryErrorKind.writeFailed),
        ),
        '同步失败：HTTP 400',
      );
    });
  });

  group('serverReason', () {
    List<int> b(String s) => s.codeUnits;

    test('JSON 取 message，嵌套 error 也能取到', () {
      expect(
        serverReason(
          b('{"error":{"status":400,"message":"Invalid base revision"}}'),
        ),
        'Invalid base revision',
      );
      expect(serverReason(b('{"message":"nope"}')), 'nope');
    });

    test('去掉令牌和长串，截短，HTML 不显示', () {
      expect(
        serverReason(b('denied Bearer abc.def-ghi')),
        'denied Bearer <redacted>',
      );
      expect(serverReason(b('token ${'a' * 60} end')), 'token <redacted> end');
      expect(serverReason(b('<html><body>Bad Request</body></html>')), '');
      expect(
        serverReason(b('${'x' * 30} ${'y' * 300}'), maxChars: 20).length,
        21,
      );
      expect(serverReason(const []), '');
    });
  });
}
