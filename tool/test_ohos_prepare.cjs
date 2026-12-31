const assert = require('node:assert/strict');
const fs = require('node:fs');
const os = require('node:os');
const path = require('node:path');
const test = require('node:test');

const {
  adaptSource,
  apiLevelFor,
  gitDependency,
  lockedVersion,
  patchWebView,
  routeUserAgent,
} = require('./ohos_prepare.cjs');

test('each HarmonyOS Flutter gets the oldest system its engine supports', () => {
  assert.equal(apiLevelFor('3.44.9+ohos-1.0.0'), '5.0.5(17)');
  assert.equal(apiLevelFor('3.50.0+ohos-1.4.3'), '6.1.1(24)');
  assert.equal(apiLevelFor('4.0.0'), '6.1.1(24)');
  assert.throws(() => apiLevelFor('3.41.0'), /too old/);
});

test('switches treat HarmonyOS as Android, comparisons stay as they are', () => {
  assert.equal(
    adaptSource('case TargetPlatform.android:'),
    'case TargetPlatform.android:\ncase TargetPlatform.ohos:',
  );
  assert.equal(
    adaptSource('TargetPlatform.android => 1'),
    'TargetPlatform.android || TargetPlatform.ohos => 1',
  );
  const comparison = 'platform == TargetPlatform.android || other';
  assert.equal(adaptSource(comparison), comparison);
});

test('reads a version from pubspec.lock', () => {
  const lock = [
    'packages:',
    '  first_ui:',
    '    dependency: transitive',
    '    description:',
    '      name: first_ui',
    '    source: hosted',
    '    version: "1.0.2"',
    '  second_ui:',
    '    dependency: "direct main"',
    '    version: "2.3.4"',
    '',
  ].join('\n');
  assert.equal(lockedVersion(lock, 'first_ui'), '1.0.2');
  assert.equal(lockedVersion(lock, 'second_ui'), '2.3.4');
  assert.equal(lockedVersion(lock.replaceAll('\n', '\r\n'), 'second_ui'), '2.3.4');
  assert.throws(() => lockedVersion(lock, 'third_ui'), /not in pubspec.lock/);
});

test('reads where a package comes from', () => {
  const real = fs.readFileSync(path.join(__dirname, '..', 'ohos', 'pubspec_overrides.yaml'), 'utf8');
  const { url, ref } = gitDependency(real, 'flutter_inappwebview');
  assert.match(url, /^https:\/\/.*\/flutter_inappwebview\.git$/);
  assert.match(ref, /ohos/);
  assert.deepEqual(gitDependency(real.replace(/\r?\n/g, '\r\n'), 'flutter_inappwebview'), { url, ref });
  assert.throws(() => gitDependency(real, 'tray_manager'), /no git url/);
});

test('every way the plugin sets a user agent goes through applyUserAgent', () => {
  const source = [
    '// License',
    ' * ArkWeb: setCustomUserAgent() changes the string only.',
    '  // this.controller.setCustomUserAgent(a);',
    "import web_webview from '@ohos.web.webview'",
    'this.requireController().setCustomUserAgent(this.customSettings.userAgent);',
    'this.controller.setCustomUserAgent(a + " " + b);',
    'this.controller!!.setCustomUserAgent(a);',
    'realSettings.set("userAgent", controller.getCustomUserAgent());',
  ].join('\n');
  assert.deepEqual(routeUserAgent(source, '../Hints'), {
    text: [
      '// License',
      ' * ArkWeb: setCustomUserAgent() changes the string only.',
      '  // this.controller.setCustomUserAgent(a);',
      "import { applyUserAgent } from '../Hints';",
      "import web_webview from '@ohos.web.webview'",
      'applyUserAgent(this.requireController(), this.customSettings.userAgent);',
      'applyUserAgent(this.controller, a + " " + b);',
      'applyUserAgent(this.controller!!, a);',
      'realSettings.set("userAgent", controller.getCustomUserAgent());',
    ].join('\n'),
    calls: 3,
  });
  assert.deepEqual(routeUserAgent('let a = 1', './Hints'), { text: 'let a = 1', calls: 0 });
  for (const unknown of ['controller?.setCustomUserAgent(a)', 'WebviewController.setAppCustomUserAgent(a)']) {
    assert.throws(() => routeUserAgent(`import a from 'a'\n${unknown}`, './Hints'), /unknown way/);
  }
});

test('patches the plugin, and stops when it no longer looks as expected', (t) => {
  const plugin = fs.mkdtempSync(path.join(os.tmpdir(), 'webview-'));
  t.after(() => fs.rmSync(plugin, { recursive: true }));
  const webview = path.join(plugin, 'ohos', 'src', 'main', 'ets', 'components', 'plugin', 'webview');
  const file = path.join(webview, 'in_app_webview', 'InAppWebView.ets');
  const source = "import a from 'a'\nthis.controller.setCustomUserAgent(a);\nthis.controller.setCustomUserAgent(b);\n";
  fs.mkdirSync(path.dirname(file), { recursive: true });

  fs.writeFileSync(file, source);
  assert.throws(() => patchWebView(plugin, 3), /in 2 places, expected 3/);
  assert.ok(!fs.existsSync(path.join(webview, 'UserAgentClientHints.ets')));

  fs.writeFileSync(file, source);
  patchWebView(plugin, 2);
  assert.match(fs.readFileSync(file, 'utf8'), /^import \{ applyUserAgent \} from '\.\.\/UserAgentClientHints';/);
  assert.ok(fs.existsSync(path.join(webview, 'UserAgentClientHints.ets')));
});
