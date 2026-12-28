// Switches the checkout to HarmonyOS dependencies, so `flutter pub get` with
// the HarmonyOS Flutter SDK picks up packages that build there:
//
//   node tool/ohos_prepare.cjs          # before a HarmonyOS build
//   node tool/ohos_prepare.cjs --undo   # back to every other platform
//
// It writes pubspec_overrides.yaml to the repository root (git-ignored there):
// the plugin ports listed in ohos/pubspec_overrides.yaml, plus local copies of
// a few UI packages adapted to that SDK, see ADAPTED_PACKAGES. It also sets the
// lowest HarmonyOS version the app installs on, see API_LEVELS.
//
// Node and not Dart: every HarmonyOS build needs Node anyway, and on a
// HarmonyOS PC the Dart VM may not be able to run a script from source.
const { execFileSync } = require('child_process');
const fs = require('fs');
const os = require('os');
const path = require('path');

// Packages that switch over every `TargetPlatform` value. The HarmonyOS SDK
// adds `TargetPlatform.ohos`, which makes those switches incomplete and stops
// the build. The copies give it the Android branch.
const ADAPTED_PACKAGES = ['cupertino_ui', 'material_3_expressive', 'material_ui'];

// The oldest system each Flutter version's engine is built for, newest first.
const API_LEVELS = [
  { flutter: [3, 50], compatibleSdkVersion: '6.1.1(24)' },
  { flutter: [3, 44], compatibleSdkVersion: '5.0.5(17)' },
];
const DEFAULT_API_LEVEL = '5.0.5(17)';

const root = path.dirname(__dirname);
const overrides = path.join(root, 'pubspec_overrides.yaml');
const copies = path.join(root, 'ohos', '.adapted_packages');
const buildProfile = path.join(root, 'ohos', 'build-profile.json5');

function run(command, args, options = {}) {
  // On Windows flutter and dart are batch files, which only a shell can start.
  const shell = process.platform === 'win32' && command !== 'git';
  return execFileSync(command, args, { cwd: root, stdio: 'inherit', shell, ...options });
}

/** Sets compatibleSdkVersion, leaving a signing configuration alone. */
function setApiLevel(version) {
  const text = fs.readFileSync(buildProfile, 'utf8');
  fs.writeFileSync(
    buildProfile,
    text.replace(/("compatibleSdkVersion": )"[^"]*"/, `$1"${version}"`),
  );
}

function apiLevelFor(flutterVersion) {
  const [major, minor] = flutterVersion.split('.').map(Number);
  const match = API_LEVELS.find(
    ({ flutter }) => major > flutter[0] || (major === flutter[0] && minor >= flutter[1]),
  );
  if (!match) {
    throw new Error(`Flutter ${flutterVersion} is too old, see docs/HARMONYOS.md`);
  }
  return match.compatibleSdkVersion;
}

function flutterVersion() {
  const output = run('flutter', ['--version', '--machine'], {
    stdio: ['ignore', 'pipe', 'inherit'],
    encoding: 'utf8',
  });
  // The first run may print download progress before the JSON.
  return JSON.parse(output.slice(output.indexOf('{'))).frameworkVersion;
}

function lockedVersion(lock, name) {
  const match = lock.match(new RegExp(`^  ${name}:\\r?\\n(?:    .*\\r?\\n)*?    version: "([^"]+)"`, 'm'));
  if (!match) throw new Error(`${name} is not in pubspec.lock`);
  return match[1];
}

/**
 * The package's directory in the pub cache. The parent directory is named
 * after the package host, which is not pub.dev when a mirror is configured.
 */
function cachedPackage(name) {
  const cache =
    process.env.PUB_CACHE ||
    (process.platform === 'win32'
      ? path.join(process.env.LOCALAPPDATA, 'Pub', 'Cache')
      : path.join(os.homedir(), '.pub-cache'));
  const hosted = path.join(cache, 'hosted');
  const found = fs
    .readdirSync(hosted)
    .map((host) => path.join(hosted, host, name))
    .find((dir) => fs.existsSync(dir));
  if (!found) throw new Error(`${name} is not in ${hosted}`);
  return found;
}

/** Adds `TargetPlatform.ohos` wherever a switch handles Android. */
function adaptSource(text) {
  return text
    .replaceAll(
      'case TargetPlatform.android:',
      'case TargetPlatform.android:\ncase TargetPlatform.ohos:',
    )
    .replace(
      // Patterns only, not `platform == TargetPlatform.android || …`
      /(?<![=!]= )TargetPlatform\.android (\|\||=>)/g,
      'TargetPlatform.android || TargetPlatform.ohos $1',
    );
}

/** Copies what a build needs from source to target. */
function adaptPackage(source, target) {
  fs.mkdirSync(target, { recursive: true });
  for (const file of ['pubspec.yaml', 'LICENSE']) {
    fs.copyFileSync(path.join(source, file), path.join(target, file));
  }
  const copyDirectory = (from, to) => {
    fs.mkdirSync(to, { recursive: true });
    for (const entry of fs.readdirSync(from, { withFileTypes: true })) {
      const input = path.join(from, entry.name);
      const output = path.join(to, entry.name);
      if (entry.isDirectory()) copyDirectory(input, output);
      else if (!entry.name.endsWith('.dart')) fs.copyFileSync(input, output);
      else fs.writeFileSync(output, adaptSource(fs.readFileSync(input, 'utf8')));
    }
  };
  copyDirectory(path.join(source, 'lib'), path.join(target, 'lib'));
}

function undo() {
  fs.rmSync(copies, { recursive: true, force: true });
  fs.rmSync(overrides, { force: true });
  setApiLevel(DEFAULT_API_LEVEL);
  run('git', ['checkout', '--', 'pubspec.lock']);
  console.log('Removed pubspec_overrides.yaml, restored pubspec.lock.');
}

function prepare() {
  const version = flutterVersion();
  const apiLevel = apiLevelFor(version);
  fs.rmSync(copies, { recursive: true, force: true });
  const lock = fs.readFileSync(path.join(root, 'pubspec.lock'), 'utf8');
  let text = fs.readFileSync(path.join(root, 'ohos', 'pubspec_overrides.yaml'), 'utf8');
  for (const name of ADAPTED_PACKAGES) {
    const packageVersion = lockedVersion(lock, name);
    run('dart', ['pub', 'cache', 'add', name, '--version', packageVersion]);
    adaptPackage(cachedPackage(`${name}-${packageVersion}`), path.join(copies, name));
    text += `  ${name}:\n    path: ohos/.adapted_packages/${name}\n`;
  }
  fs.writeFileSync(overrides, text);
  setApiLevel(apiLevel);
  console.log(`Wrote pubspec_overrides.yaml. Flutter ${version}, HarmonyOS ${apiLevel} and later.`);
}

if (require.main === module) {
  if (process.argv.includes('--undo')) undo();
  else prepare();
}

module.exports = { adaptSource, apiLevelFor, lockedVersion };
