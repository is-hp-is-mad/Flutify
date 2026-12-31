// Written release notes for beta and stable releases.
//
// Every version promoted to beta needs its own notes file on main, named after
// the number shared by its self-test, beta and stable tags:
//   v0.19.521-selftest / v0.19.521-beta / v0.19.521 -> docs/releases/v0.19.521.md
//
// - beta: `check` runs before anything is built and fails when the file is
//   missing, empty, or a copy of another version's file;
// - stable: uses the same file as its beta. If the file cannot be used, the
//   release still goes out with the automatic notes. It never falls back to
//   another version's file.
//
// The files are read from the commit the workflow runs on (main), not from the
// promoted commit, so notes can be written after the self-test was built. This
// script has to run from that checkout too: promoted commits may predate it.
// Self-test notes list commits and are written by build.yml itself.
//
// Usage: node tool/release_notes.cjs check
//        node tool/release_notes.cjs compose <output file>
// with RELEASE_TAG, CHANNEL and SOURCE_TAG in the environment, and HAS_IOS /
// HAS_OHOS set to true when those packages were built.
const { execFileSync } = require('node:child_process');
const { appendFileSync, readFileSync, readdirSync, writeFileSync } = require('node:fs');
const { join } = require('node:path');
const { parseTag } = require('./release_config.cjs');

const DIR = 'docs/releases';
const PACKAGES = 'Windows x64 / ARM64 提供安装版和便携版；Android 提供三种 ABI 与通用 APK；macOS 提供未做 Developer ID 签名和 Apple 公证的测试 ZIP；Linux x64 提供实验性 .deb 与发行版中立的 tar.gz。';
const IOS = 'iOS / iPadOS 15 及以上提供未签名的 .ipa，要用自己的 Apple 帐户签名后才能安装，步骤见 docs/IOS.md；';
const OHOS = '鸿蒙（HarmonyOS 5.0.5 及以上，arm64）提供未签名的 .hap，要自己签名后才能安装，说明见 docs/HARMONYOS.md。';
const CHECKSUMS = '校验和见 SHA256SUMS.txt。';

// iOS and HarmonyOS packages are left out when a promoted commit predates them
function packages({ ios, ohos }) {
  const mobile = [ios && IOS, ohos && OHOS].filter(Boolean).join('').replace(/；$/, '。');
  return PACKAGES + mobile;
}
const automatic = (built) => `${packages(built)}全部平台构建及产物校验通过后发布，${CHECKSUMS}\n构建通过不代表所有设备兼容性问题已完成实机验证，已知问题见 README。\n`;
const HOW = '请先把这一版的更新说明写进 main，再新开一次 Build，不要点 Re-run：重跑用的还是旧提交，看不到新文件。';

function version(tag) {
  const parsed = parseTag(tag);
  if (!parsed) throw new Error(`发布标签 ${tag || '（空）'} 的格式不对。`);
  return `v${parsed.base}.${parsed.build}`;
}

const notesPath = (tag) => `${DIR}/${version(tag)}.md`;

// The channel banner, the package section and the compare link are added here
// per channel, so drop them if the file brings its own: a beta banner must not
// end up on the stable release.
function clean(text) {
  return text
    .replace(/^\uFEFF/, '')
    .replace(/\r\n/g, '\n')
    .replace(/^> \*\*(?:self-test 自测版|beta 测试版|正式版)\*\*.*$/gm, '')
    .replace(/^\*\*Full Changelog\*\*:.*$/gm, '')
    .replace(/^## 安装包[ \t]*\n[\s\S]*?(?=^## |(?![\s\S]))/gm, '')
    .trim();
}

// Returns the notes written for exactly this version, or throws an error that
// says what is missing. `files` maps file names in docs/releases to their text.
function writtenNotes(tag, files) {
  const path = notesPath(tag);
  const name = `${version(tag)}.md`;
  if (files[name] === undefined) {
    throw new Error(`没有 ${version(tag)} 的更新说明，缺少文件 ${path}。`);
  }
  const notes = clean(files[name]);
  if (!notes) throw new Error(`${path} 是空的，没有写更新说明。`);
  const copied = Object.keys(files)
    .find((other) => other !== name && other.endsWith('.md') && clean(files[other]) === notes);
  if (copied) {
    throw new Error(`${path} 和 ${DIR}/${copied} 的内容一模一样，看起来是复制后没有改。`);
  }
  return notes;
}

// The previous release on the same channel, for the compare link
function previousTag(tag, tags) {
  const current = parseTag(tag);
  const key = (p) => [...p.base.split('.').map(Number), p.build];
  const compare = (a, b) => {
    const [x, y] = [key(a), key(b)];
    const i = x.findIndex((n, at) => n !== y[at]);
    return i === -1 ? 0 : x[i] - y[i];
  };
  const older = tags.map(parseTag)
    .filter((p) => p && p.channel === current.channel && compare(p, current) < 0)
    .sort(compare);
  return older.length ? older[older.length - 1].tag : null;
}

function compose({ tag, channel, source, files, tags, repo, built = {} }) {
  const banner = channel === 'beta'
    ? `> **beta 测试版**：由 ${source} 经人工确认后提升。\n\n`
    : `> **正式版**：由 ${source} 提升。\n\n`;
  let notes;
  let problem = '';
  try {
    notes = writtenNotes(tag, files);
  } catch (error) {
    if (channel === 'beta') throw error;
    problem = error.message;
  }
  // Optional notice shared by a whole version series on purpose:
  // v0.18.222 -> docs/releases/v0.18-notice.md
  const notice = files[`v${parseTag(tag).base}-notice.md`];
  let body = banner + (notice ? `${notice}\n` : '');
  if (!notes) return { body: body + automatic(built), written: false, problem };
  body += `${notes}\n\n## 安装包\n\n${packages(built)}${CHECKSUMS}\n`;
  const previous = previousTag(tag, tags);
  if (previous) body += `\n**Full Changelog**: https://github.com/${repo}/compare/${previous}...${tag}\n`;
  return { body, written: true, problem };
}

function readFiles(root) {
  const dir = join(root, DIR);
  return Object.fromEntries(readdirSync(dir)
    .filter((name) => name.endsWith('.md'))
    .map((name) => [name, readFileSync(join(dir, name), 'utf8')]));
}

function main([command, output], env, root = join(__dirname, '..')) {
  const { RELEASE_TAG: tag, CHANNEL: channel, SOURCE_TAG: source } = env;
  const built = { ios: env.HAS_IOS === 'true', ohos: env.HAS_OHOS === 'true' };
  const report = (level, message) => {
    console.log(`::${level} title=更新说明::${message.replace(/%/g, '%25').replace(/\r?\n/g, '%0A')}`);
    if (env.GITHUB_STEP_SUMMARY) appendFileSync(env.GITHUB_STEP_SUMMARY, `${message}\n`);
  };
  try {
    if (channel !== 'beta' && channel !== 'release') throw new Error(`Channel ${channel} has no written notes.`);
    if (command === 'check') {
      writtenNotes(tag, readFiles(root));
      console.log(`${notesPath(tag)} OK`);
      return 0;
    }
    if (command !== 'compose' || !output) throw new Error('Usage: release_notes.cjs check | compose <output file>');
    let tags = [];
    try {
      tags = execFileSync('git', ['tag', '--list', 'v*'], { encoding: 'utf8' }).split('\n').filter(Boolean);
    } catch { /* no compare link */ }
    const result = compose({ tag, channel, source, tags, repo: env.GITHUB_REPOSITORY, files: readFiles(root), built });
    writeFileSync(output, result.body);
    if (env.GITHUB_OUTPUT) appendFileSync(env.GITHUB_OUTPUT, `written=${result.written}\n`);
    if (result.problem) report('warning', `${result.problem}正式版照常发布，这次用自动生成的说明。`);
    console.log(result.body);
    return 0;
  } catch (error) {
    if (channel !== 'release') {
      report('error', `${error.message}${HOW}`);
      return 1;
    }
    // Never hold back a stable release because of its notes
    report('warning', `${error.message}正式版照常发布，这次用自动生成的说明。`);
    if (command === 'compose' && output) writeFileSync(output, `> **正式版**：由 ${source} 提升。\n\n${automatic(built)}`);
    return 0;
  }
}

if (require.main === module) process.exitCode = main(process.argv.slice(2), process.env);

module.exports = { clean, compose, main, notesPath, previousTag, writtenNotes };
