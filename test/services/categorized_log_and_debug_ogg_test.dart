import 'dart:io';

import 'package:flutify_app/core/utils/file_log.dart';
import 'package:flutify_app/models/app_preferences.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test(
    'classifyLogCategory separates decrypt, network, render, playback, other',
    () {
      expect(
        classifyLogCategory('LOG', '[playplay-src] Fast-start track'),
        LogCategory.decrypt,
      );
      expect(
        classifyLogCategory('LOG', '[eme] Widevine license OK'),
        LogCategory.decrypt,
      );
      expect(
        classifyLogCategory('LOG', '[HTTP] spclient.wg.spotify.com h2'),
        LogCategory.network,
      );
      expect(
        classifyLogCategory('LOG', '[desktop-auth] DPoP refresh OK'),
        LogCategory.network,
      );
      expect(
        classifyLogCategory('FlutterError', 'RenderFlex overflowed'),
        LogCategory.render,
      );
      expect(
        classifyLogCategory('LOG', '[lyrics] word sync frame'),
        LogCategory.render,
      );
      expect(
        classifyLogCategory('LOG', '[playback] started track'),
        LogCategory.playback,
      );
      expect(classifyLogCategory('LOG', '[起播] 210ms'), LogCategory.playback);
      expect(classifyLogCategory('LOG', '[startup] hello'), LogCategory.other);
    },
  );

  test('setLogDirectory migrates categorized logs cleanly', () async {
    final dirA = await Directory.systemTemp.createTemp('flutify_log_a_');
    final dirB = await Directory.systemTemp.createTemp('flutify_log_b_');
    addTearDown(() async {
      await setLogDirectory(Directory.systemTemp);
      if (dirA.existsSync()) await dirA.delete(recursive: true);
      if (dirB.existsSync()) await dirB.delete(recursive: true);
    });

    installFileLog(directory: dirA);
    debugPrint('[playplay-src] decrypt test line');
    debugPrint('[HTTP] network test line');
    debugPrint('[render] render test line');

    expect(await setLogDirectory(dirB), isTrue);
    expect(logDirectory.path, dirB.path);

    final decryptText = await readCategoryLog(LogCategory.decrypt);
    final networkText = await readCategoryLog(LogCategory.network);
    final renderText = await readCategoryLog(LogCategory.render);
    final fullText = await readFullLog();

    expect(decryptText, contains('decrypt test line'));
    expect(decryptText, isNot(contains('network test line')));
    expect(networkText, contains('network test line'));
    expect(renderText, contains('render test line'));
    expect(fullText, contains('decrypt test line'));
    expect(fullText, contains('network test line'));
    expect(fullText, contains('render test line'));
  });

  test('AppPreferences.debugSaveDesktopOgg defaults false and round-trips', () {
    expect(AppPreferences.defaults.debugSaveDesktopOgg, isFalse);
    final enabled = AppPreferences.defaults.copyWith(debugSaveDesktopOgg: true);
    final decoded = AppPreferences.decode(enabled.encode());
    expect(decoded.debugSaveDesktopOgg, isTrue);
    expect(decoded, equals(enabled));
  });
}
