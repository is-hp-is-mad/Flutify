const assert = require('node:assert/strict');
const test = require('node:test');

const { adaptSource, apiLevelFor, lockedVersion } = require('./ohos_prepare.cjs');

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
