import 'dart:io';

import 'package:flutify_app/services/eme/chrome/linux_chrome.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('LinuxChrome sandbox (issue #111)', () {
    const rootStatus =
        'Name:\tflutify\nUmask:\t0022\nUid:\t0\t0\t0\t0\nGid:\t0\t0\t0\t0\n';
    const userStatus = 'Name:\tflutify\nUid:\t1000\t1000\t1000\t1000\n';

    test('reads the effective uid from /proc/self/status', () {
      expect(LinuxChrome.effectiveUidFromProcStatus(rootStatus), 0);
      expect(LinuxChrome.effectiveUidFromProcStatus(userStatus), 1000);
      // A regular real UID with an effective UID of root (setuid) is also treated
      // as root.
      expect(
        LinuxChrome.effectiveUidFromProcStatus('Uid:\t1000\t0\t0\t0\n'),
        0,
      );
      expect(LinuxChrome.effectiveUidFromProcStatus('Name:\tx\n'), isNull);
    });

    test('adds --no-sandbox only for root or when forced', () {
      expect(
        LinuxChrome.needsNoSandbox(
          environment: const {},
          procStatus: rootStatus,
        ),
        isTrue,
      );
      expect(
        LinuxChrome.needsNoSandbox(
          environment: const {},
          procStatus: userStatus,
        ),
        isFalse,
      );
      expect(
        LinuxChrome.needsNoSandbox(
          environment: const {'FLUTIFY_CHROME_NO_SANDBOX': '1'},
          procStatus: userStatus,
        ),
        isTrue,
      );
    });
  });

  group('LinuxChrome launch failure message', () {
    test('keeps the reason Chrome printed before exiting', () {
      final message = LinuxChrome.exitMessage(1, const [
        '[1234:1234:1209/184545.123456:ERROR:zygote_host_impl_linux.cc(100)] '
            'Running as root without --no-sandbox is not supported. See https://crbug.com/638180.',
      ]);
      expect(
        message,
        'Chrome exited right after launch (code=1): Running as root without --no-sandbox '
        'is not supported. See https://crbug.com/638180.',
      );
    });

    test('falls back to the plain message without stderr', () {
      expect(
        LinuxChrome.exitMessage(1, const []),
        'Chrome exited right after launch (code=1)',
      );
    });

    test(
      'launch reports the stderr reason when the browser exits at once',
      () async {
        final dir = await Directory.systemTemp.createTemp(
          'flutify_chrome_test',
        );
        addTearDown(() => dir.delete(recursive: true));
        final script = File('${dir.path}/fake-chrome');
        await script.writeAsString(
          '#!/bin/sh\n'
          'echo "[1:1:0101/000000.000000:ERROR:fake.cc(1)] something broke" >&2\n'
          'exit 1\n',
        );
        await Process.run('chmod', ['+x', script.path]);
        await expectLater(
          LinuxChrome.launch(
            userDataDir: Directory('${dir.path}/profile'),
            headless: true,
            executable: script.path,
          ),
          throwsA(
            isA<StateError>().having(
              (e) => e.message,
              'message',
              'Chrome exited right after launch (code=1): something broke',
            ),
          ),
        );
      },
      skip: !Platform.isLinux && !Platform.isMacOS,
    );
  });
}
