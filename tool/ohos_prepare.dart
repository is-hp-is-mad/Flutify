// Switches the checkout to HarmonyOS dependencies, so `flutter pub get` with
// the HarmonyOS Flutter SDK picks up packages that build there:
//
//   dart tool/ohos_prepare.dart          # before a HarmonyOS build
//   dart tool/ohos_prepare.dart --undo   # back to every other platform
//
// It writes pubspec_overrides.yaml to the repository root (git-ignored there):
// the plugin ports listed in ohos/pubspec_overrides.yaml, plus local copies of
// a few UI packages adapted to that SDK, see [_adaptedPackages].
import 'dart:io';

/// Packages that switch over every `TargetPlatform` value. The HarmonyOS SDK
/// adds `TargetPlatform.ohos`, which makes those switches incomplete and stops
/// the build. The copies give it the Android branch.
const _adaptedPackages = [
  'cupertino_ui',
  'material_3_expressive',
  'material_ui',
];

final _root = File.fromUri(Platform.script).parent.parent;
final _overrides = File('${_root.path}/pubspec_overrides.yaml');
final _copies = Directory('${_root.path}/ohos/.adapted_packages');

Future<void> main(List<String> args) async {
  if (_copies.existsSync()) _copies.deleteSync(recursive: true);
  if (args.contains('--undo')) {
    if (_overrides.existsSync()) _overrides.deleteSync();
    await _run('git', ['checkout', '--', 'pubspec.lock']);
    stdout.writeln('Removed pubspec_overrides.yaml, restored pubspec.lock.');
    return;
  }

  final text = StringBuffer(
    File('${_root.path}/ohos/pubspec_overrides.yaml').readAsStringSync(),
  );
  final lock = File('${_root.path}/pubspec.lock').readAsStringSync();
  for (final name in _adaptedPackages) {
    final version = RegExp(
      '^  $name:\$.*?^    version: "([^"]+)"',
      multiLine: true,
      dotAll: true,
    ).firstMatch(lock)?.group(1);
    if (version == null) throw StateError('$name is not in pubspec.lock');
    await _run(Platform.resolvedExecutable, [
      'pub',
      'cache',
      'add',
      name,
      '--version',
      version,
    ]);
    _adapt(_cached('$name-$version'), Directory('${_copies.path}/$name'));
    text
      ..writeln('  $name:')
      ..writeln('    path: ohos/.adapted_packages/$name');
  }
  _overrides.writeAsStringSync(text.toString());
  stdout.writeln('Wrote pubspec_overrides.yaml.');
}

/// The package's directory in the pub cache. The parent directory is named
/// after the package host, which is not pub.dev when a mirror is configured.
Directory _cached(String package) {
  final env = Platform.environment;
  final cache =
      env['PUB_CACHE'] ??
      (Platform.isWindows
          ? '${env['LOCALAPPDATA']}/Pub/Cache'
          : '${env['HOME']}/.pub-cache');
  return Directory('$cache/hosted')
      .listSync()
      .whereType<Directory>()
      .map((host) => Directory('${host.path}/$package'))
      .firstWhere((dir) => dir.existsSync());
}

/// Copies what a build needs from [source] to [target], adding
/// `TargetPlatform.ohos` wherever a switch handles Android.
void _adapt(Directory source, Directory target) {
  target.createSync(recursive: true);
  for (final file in ['pubspec.yaml', 'LICENSE']) {
    File('${source.path}/$file').copySync('${target.path}/$file');
  }
  final lib = Directory('${source.path}/lib');
  for (final file in lib.listSync(recursive: true).whereType<File>()) {
    final copy = File(
      '${target.path}/lib/${file.path.substring(lib.path.length + 1)}',
    )..parent.createSync(recursive: true);
    if (!file.path.endsWith('.dart')) {
      file.copySync(copy.path);
      continue;
    }
    copy.writeAsStringSync(
      file
          .readAsStringSync()
          .replaceAll(
            'case TargetPlatform.android:',
            'case TargetPlatform.android:\ncase TargetPlatform.ohos:',
          )
          .replaceAllMapped(
            // Patterns only, not `platform == TargetPlatform.android || …`
            RegExp(r'(?<![=!]= )TargetPlatform\.android (\|\||=>)'),
            (match) =>
                'TargetPlatform.android || TargetPlatform.ohos ${match[1]}',
          ),
    );
  }
}

Future<void> _run(String executable, List<String> arguments) async {
  final process = await Process.start(
    executable,
    arguments,
    workingDirectory: _root.path,
    mode: ProcessStartMode.inheritStdio,
  );
  final code = await process.exitCode;
  if (code != 0) {
    throw ProcessException(executable, arguments, 'failed', code);
  }
}
