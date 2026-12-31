const { test } = require('node:test');
const assert = require('node:assert/strict');
const { mkdirSync, mkdtempSync, readFileSync, rmSync, writeFileSync } = require('node:fs');
const { tmpdir } = require('node:os');
const { join } = require('node:path');
const { clean, compose, main, previousTag, writtenNotes } = require('./release_notes.cjs');

// These tests run before every scheduled stable release, so they only use made
// up files: a problem in the real docs/releases must never hold one back.
const NOTES = '## 新功能\n\n- 超级歌词\n';
const OLDER = '## 新功能\n\n- 旧功能\n';
const TAGS = ['v0.18.264', 'v0.19.99-beta', 'v0.19.443-beta', 'v0.19.447', 'v0.19.517-selftest',
  'v0.19.521-selftest', 'v0.19.521-beta', 'v0.19.530-beta', 'v0.19.530', 'v0.14-beta'];
const beta = (files) => compose({
  tag: 'v0.19.521-beta', channel: 'beta', source: 'v0.19.521-selftest', files, tags: TAGS, repo: 'o/r',
});
const stable = (files) => compose({
  tag: 'v0.19.521', channel: 'release', source: 'v0.19.521-beta', files, tags: TAGS, repo: 'o/r',
});

function run(t, files, channel, command) {
  const root = mkdtempSync(join(tmpdir(), 'release-notes-'));
  t.after(() => rmSync(root, { recursive: true, force: true }));
  if (files) {
    mkdirSync(join(root, 'docs/releases'), { recursive: true });
    for (const [name, text] of Object.entries(files)) writeFileSync(join(root, 'docs/releases', name), text);
  }
  const out = join(root, 'out.md');
  const output = join(root, 'github-output');
  writeFileSync(output, '');
  const logs = [];
  t.mock.method(console, 'log', (line) => logs.push(line));
  const code = main(command === 'compose' ? ['compose', out] : ['check'], {
    RELEASE_TAG: channel === 'beta' ? 'v0.19.521-beta' : 'v0.19.521',
    CHANNEL: channel,
    SOURCE_TAG: channel === 'beta' ? 'v0.19.521-selftest' : 'v0.19.521-beta',
    GITHUB_REPOSITORY: 'o/r',
    GITHUB_OUTPUT: output,
  }, root);
  t.mock.restoreAll();
  return {
    code,
    log: logs.join('\n'),
    output: readFileSync(output, 'utf8'),
    body: command === 'compose' && code === 0 ? readFileSync(out, 'utf8') : '',
  };
}

test('a beta carries the notes of its version, one banner and a link from the previous beta', () => {
  const { body, written } = beta({ 'v0.19.521.md': NOTES, 'v0.19.443.md': OLDER });
  assert.equal(written, true);
  assert.ok(body.startsWith('> **beta 测试版**：由 v0.19.521-selftest 经人工确认后提升。\n\n## 新功能\n\n- 超级歌词\n\n## 安装包\n'));
  assert.ok(body.endsWith('**Full Changelog**: https://github.com/o/r/compare/v0.19.443-beta...v0.19.521-beta\n'));
  assert.doesNotMatch(body, /旧功能/);
});

test('a beta without notes stops before building and names the missing file', (t) => {
  for (const files of [{}, { 'v0.19.md': NOTES }, { 'v0.19.443.md': OLDER }]) {
    const { code, log } = run(t, files, 'beta', 'check');
    assert.equal(code, 1);
    assert.match(log, /^::error .*缺少文件 docs\/releases\/v0\.19\.521\.md/);
  }
  assert.equal(run(t, { 'v0.19.521.md': NOTES }, 'beta', 'check').code, 0);
  assert.equal(run(t, {}, 'beta', 'compose').code, 1);
});

test('empty notes and unchanged copies of another version are refused for a beta', () => {
  assert.throws(() => writtenNotes('v0.19.521-beta', { 'v0.19.521.md': ' \n' }), /是空的/);
  assert.throws(() => writtenNotes('v0.19.521-beta', { 'v0.19.521.md': '> **beta 测试版**：由 x 提升。\n' }), /是空的/);
  assert.throws(
    () => writtenNotes('v0.19.521-beta', { 'v0.19.521.md': `${NOTES}\n`, 'v0.19.443.md': NOTES.replace(/\n/g, '\r\n') }),
    /v0\.19\.443\.md 的内容一模一样/,
  );
});

test('a stable release reuses the notes of its beta, with the stable banner only', () => {
  const file = `> **beta 测试版**：由 v0.19.521-selftest 经人工确认后提升。\n\n${NOTES}\n## 安装包\n\n旧的说法\n\n**Full Changelog**: https://example.com/a...b\n`;
  const { body, written } = stable({ 'v0.19.521.md': file });
  assert.equal(written, true);
  assert.ok(body.startsWith('> **正式版**：由 v0.19.521-beta 提升。\n\n## 新功能\n\n- 超级歌词\n'));
  assert.doesNotMatch(body, /beta 测试版|旧的说法|example\.com/);
  assert.equal(body.match(/## 安装包/g).length, 1);
  assert.ok(body.endsWith('compare/v0.19.447...v0.19.521\n'));
});

test('a stable release without usable notes still goes out, never with another version\'s notes', (t) => {
  for (const files of [null, {}, { 'v0.19.md': OLDER, 'v0.19.443.md': OLDER }, { 'v0.19.521.md': '' },
    { 'v0.19.521.md': OLDER, 'v0.19.443.md': OLDER }]) {
    const check = run(t, files, 'release', 'check');
    assert.equal(check.code, 0);
    assert.match(check.log, /^::warning /);
    const { code, body, output } = run(t, files, 'release', 'compose');
    assert.equal(code, 0);
    assert.doesNotMatch(output, /written=true/);
    assert.ok(body.startsWith('> **正式版**：由 v0.19.521-beta 提升。\n\nWindows x64 / ARM64'));
    assert.doesNotMatch(body, /旧功能/);
  }
  assert.match(run(t, { 'v0.19.521.md': NOTES }, 'release', 'compose').output, /written=true/);
});

test('iOS and HarmonyOS packages are listed only when they were built', () => {
  const body = (built) => compose({
    tag: 'v0.19.521-beta', channel: 'beta', source: 'v0.19.521-selftest', files: { 'v0.19.521.md': NOTES }, tags: TAGS, repo: 'o/r', built,
  }).body;
  assert.doesNotMatch(body(undefined), /\.ipa|\.hap/);
  assert.match(body({ ios: true, ohos: true }), /未签名的 \.ipa.*docs\/IOS\.md；鸿蒙.*未签名的 \.hap.*HARMONYOS\.md。校验和/);
  assert.match(body({ ios: true, ohos: false }), /docs\/IOS\.md。校验和/);
  assert.match(body({ ios: false, ohos: true }), /tar\.gz。鸿蒙/);
});

test('the notice of a version series comes before the notes', () => {
  const files = { 'v0.19.521.md': NOTES, 'v0.19-notice.md': '## 重要\n', 'v0.18-notice.md': '## 旧\n' };
  assert.match(beta(files).body, /提升。\n\n## 重要\n\n## 新功能/);
  assert.match(stable({ 'v0.19-notice.md': '## 重要\n' }).body, /提升。\n\n## 重要\n\nWindows/);
});

test('only the package section is dropped, sections after it stay', () => {
  assert.equal(clean('## 安装包\n\nx\n\n## 已知问题\n\n- y\n'), '## 已知问题\n\n- y');
});

test('the compare link starts at the previous release of the same channel, by number', () => {
  assert.equal(previousTag('v0.19.521-beta', TAGS), 'v0.19.443-beta');
  assert.equal(previousTag('v0.19.521', TAGS), 'v0.19.447');
  assert.equal(previousTag('v0.19.447', TAGS), 'v0.18.264');
  assert.equal(previousTag('v0.18.264', TAGS), null);
});

test('build.yml checks the notes before building and reads them from the workflow commit', () => {
  const source = readFileSync(join(__dirname, '../.github/workflows/build.yml'), 'utf8').replace(/\r\n/g, '\n');
  const check = source.indexOf('run: node tool/release_notes.cjs check');
  assert.ok(check > source.indexOf('run: node tool/release_config.cjs'));
  assert.ok(check < source.indexOf('\n  android:'));
  const release = source.slice(source.indexOf('\n  release:'), source.indexOf('\n  e2e-windows:'));
  assert.match(release, /ref: \$\{\{ github\.sha \}\}\n\s+path: \.workflow-source/);
  assert.match(release, /node \.workflow-source\/tool\/release_notes\.cjs compose "\$out"/);
  assert.match(release, /generate_release_notes: \$\{\{ steps\.notes\.outputs\.written != 'true' \}\}/);
});
