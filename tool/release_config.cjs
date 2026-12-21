// Decides whether this Build run compiles, which channel it publishes to, and
// what tag it uses.
//
// Three channels (every build is published; only the channel differs):
// - self-test: published automatically when someone with repo write / admin
//   permission pushes to main, for developer self-testing (not for PRs or
//   external contributors);
// - beta: promoted by manually running the workflow once a self-test build has
//   been checked by a person;
// - release: stable. Runs daily on a schedule and publishes automatically only
//   when the latest beta has been out for 24 hours with no new issue opened
//   since; can also be promoted manually.
//
// The "meaningful version number" is the third part of the tag:
// v0.18.135-selftest / v0.18.135-beta / v0.18.135. A self-test build uses
// this workflow's run number (GITHUB_RUN_NUMBER), which goes up by one per
// build. A promoted build keeps the number of the build it was promoted from:
// a beta keeps its self-test's number and a stable release keeps its beta's.
// Self-test builds come out much faster than promotions, so a promoted build
// numbered by its own (later) run would rank above self-test builds that
// carry newer code, and their users would be "updated" back to older code.
// Clients only update from a lower number to a higher one. (The Android
// versionCode still follows the run number, so installing a promoted build
// over the build it came from keeps working.)
// The self-test suffix is deliberately unparseable by old clients, so existing
// beta users are never moved onto self-test builds.
const { execFileSync } = require('node:child_process');
const { appendFileSync, readFileSync } = require('node:fs');
const { join } = require('node:path');

const TAG = /^v(\d+)\.(\d+)\.(\d+)(?:-(beta|selftest))?$/;
const SUFFIX = { 'self-test': '-selftest', beta: '-beta', release: '' };

function parseTag(tag) {
  const match = TAG.exec(tag || '');
  if (!match) return null;
  return {
    tag,
    base: `${match[1]}.${match[2]}`,
    build: Number(match[3]),
    channel: match[4] === 'selftest' ? 'self-test' : match[4] || 'release',
  };
}


function skip(reason) {
  return {
    build: 'false',
    publish: 'false',
    run_tests: 'false',
    use_release_signing: 'false',
    reason,
  };
}

function releaseConfig(env, deps) {
  let build = Number(env.GITHUB_RUN_NUMBER);
  if (!Number.isInteger(build) || build <= 0) throw new Error('Missing workflow run number.');
  const baseMatch = /^v(\d+\.\d+)$/.exec(env.BASE_TAG || '');
  if (!baseMatch) throw new Error('AppInfo release tag must look like v0.18.');
  let base = baseMatch[1];
  let channel;
  let sha = env.GITHUB_SHA;
  let source = '';

  const published = () => deps.listReleases().filter((r) => !r.draft);
  const promote = (from) => {
    if (env.CONFIRMED !== 'true') {
      throw new Error(`Promoting to ${channel} requires ticking the manual confirmation that ${from} was tested.`);
    }
    const parsed = parseTag((env.SOURCE_TAG || '').trim());
    if (!parsed || parsed.channel !== from) {
      throw new Error(`source_tag must be a published ${from} tag.`);
    }
    if (!published().some((r) => r.tag === parsed.tag)) {
      throw new Error(`${parsed.tag} is not a published release.`);
    }
    const commit = deps.resolveTag(parsed.tag);
    if (!commit) throw new Error(`Cannot resolve ${parsed.tag}.`);
    base = parsed.base;
    sha = commit;
    source = parsed.tag;
    return parsed;
  };
  // A promoted build takes the number of its source; refuse a source that is
  // not newer than what the target channel already has (it would not reach
  // anyone, or would publish the same tag twice).
  const newest = (name) => published()
    .map((r) => parseTag(r.tag))
    .filter((p) => p && p.channel === name)
    .sort((a, b) => b.build - a.build)[0];
  const promoteNumbered = (from) => {
    const parsed = promote(from);
    for (const name of channel === 'beta' ? ['beta', 'release'] : ['release']) {
      const current = newest(name);
      if (current && current.build >= parsed.build) {
        throw new Error(`${parsed.tag} is not newer than ${current.tag}.`);
      }
    }
    build = parsed.build;
  };

  if (env.GITHUB_EVENT_NAME === 'push' || env.GITHUB_EVENT_NAME === 'pull_request') {
    channel = 'self-test';
  } else if (env.GITHUB_EVENT_NAME === 'workflow_dispatch') {
    channel = env.CHANNEL || 'self-test';
    if (channel === 'beta') promoteNumbered('self-test');
    else if (channel === 'release') promoteNumbered('beta');
    else if (channel !== 'self-test') throw new Error(`Unknown channel ${channel}.`);
  } else if (env.GITHUB_EVENT_NAME === 'schedule') {
    channel = 'release';
    const releases = published().map((r) => ({ ...r, parsed: parseTag(r.tag) })).filter((r) => r.parsed);
    const newest = (name) => releases
      .filter((r) => r.parsed.channel === name)
      .sort((a, b) => b.parsed.build - a.parsed.build)[0];
    const beta = newest('beta');
    const stable = newest('release');
    if (!beta || (stable && stable.parsed.build >= beta.parsed.build)) {
      return skip('No beta newer than the current release.');
    }
    const commit = deps.resolveTag(beta.tag);
    if (!commit) throw new Error(`Cannot resolve ${beta.tag}.`);
    const stableCommit = stable ? deps.resolveTag(stable.tag) : null;
    if (
      stable &&
      ((stableCommit && stableCommit === commit) ||
        (deps.commitsBetween && deps.commitsBetween(stable.tag, beta.tag) === 0))
    ) {
      return skip(`No new commits since ${stable.tag}; not releasing.`);
    }
    // Every issue opened after the release counts, whether or not it is closed
    // now: if someone reported a problem, leave the decision to a person
    if (!/^\d{4}-\d{2}-\d{2}T[\d:.]+Z$/.test(beta.publishedAt || '')) {
      return skip(`${beta.tag} has no publication time.`);
    }
    const publishedMs = Date.parse(beta.publishedAt);
    const nowMs = deps.now ? deps.now() : Date.now();
    const minAgeMs = 24 * 60 * 60 * 1000;
    if (!Number.isFinite(publishedMs) || nowMs - publishedMs < minAgeMs) {
      return skip(`${beta.tag} was published less than 24h ago; not releasing.`);
    }
    const created = deps.issuesCreatedSince(beta.publishedAt);
    if (created > 0) {
      return skip(`${created} issue(s) opened since ${beta.tag} was published; not releasing.`);
    }
    base = beta.parsed.base;
    build = beta.parsed.build;
    sha = commit;
    source = beta.tag;
  } else {
    return skip(`Event ${env.GITHUB_EVENT_NAME} does not build.`);
  }

  if (!/^[0-9a-f]{7,40}$/.test(sha || '')) throw new Error('Invalid commit.');
  const tag = `v${base}.${build}${SUFFIX[channel]}`;
  const existing = deps.resolveTag(tag);
  if (existing && existing !== sha) throw new Error(`Tag ${tag} points to another commit.`);
  // Automatic builds (push / PR) compile but do not publish by default; only
  // builds triggered by "someone with repo admin permission (admin / maintain /
  // write) pushing to main" publish self-test. PRs, forks, other branches and
  // pushes without permission never publish.
  const trustedPush = env.GITHUB_EVENT_NAME === 'push' && env.GITHUB_REF === 'refs/heads/main' &&
    Boolean(deps.actorCanPublish && deps.actorCanPublish(env.GITHUB_ACTOR));
  const isAutoRun = (env.GITHUB_EVENT_NAME === 'push' || env.GITHUB_EVENT_NAME === 'pull_request') && !trustedPush;
  const useReleaseSigning = !isAutoRun
    || (env.GITHUB_EVENT_NAME === 'push' && env.GITHUB_REF === 'refs/heads/main');
  return {
    build: 'true',
    publish: String(!isAutoRun),
    run_tests: String(!isAutoRun),
    use_release_signing: String(useReleaseSigning),
    channel,
    tag,
    label: tag,
    sha,
    source,
    prerelease: String(channel !== 'release'),
    latest: String(channel === 'release'),
    reason: '',
  };
}

if (require.main === module) {
  const repo = process.env.GITHUB_REPOSITORY;
  const gh = (args) => execFileSync('gh', args, {
    encoding: 'utf8',
    maxBuffer: 16 * 1024 * 1024,
    stdio: ['ignore', 'pipe', 'inherit'],
  });
  let releases;
  const appInfo = readFileSync(join(__dirname, '../lib/core/constants/app_info.dart'), 'utf8');
  const config = releaseConfig(
    { ...process.env, BASE_TAG: (/defaultValue: '(v[\d.]+)'/.exec(appInfo) || [])[1] },
    {
      resolveTag: (tag) => {
        try {
          return execFileSync('git', ['rev-parse', '--verify', `refs/tags/${tag}^{commit}`], {
            encoding: 'utf8', stdio: ['ignore', 'pipe', 'ignore'],
          }).trim();
        } catch { return null; }
      },
      commitsBetween: (from, to) => {
        try {
          return Number(execFileSync('git', ['rev-list', '--count', `${from}..${to}`], {
            encoding: 'utf8', stdio: ['ignore', 'pipe', 'ignore'],
          }).trim());
        } catch { return null; }
      },
      actorCanPublish: (actor) => {
        if (!/^[A-Za-z0-9-]{1,39}(\[bot\])?$/.test(actor || '')) return false;
        try {
          const role = gh(['api', `repos/${repo}/collaborators/${actor}/permission`, '--jq', '.permission']).trim();
          return ['admin', 'maintain', 'write'].includes(role);
        } catch { return false; }
      },
      listReleases: () => releases ??= JSON.parse(gh([
        'api', `repos/${repo}/releases?per_page=100`, '--jq', '[.[] | {tag_name, draft, published_at}]',
      ]))
        .map((r) => ({ tag: r.tag_name, draft: r.draft, publishedAt: r.published_at })),
      issuesCreatedSince: (time) => Number(gh([
        'api', '-X', 'GET', 'search/issues', '-f', `q=repo:${repo} is:issue created:>${time}`, '--jq', '.total_count',
      ])),
    },
  );
  appendFileSync(process.env.GITHUB_OUTPUT,
    Object.entries(config).map(([key, value]) => `${key}=${value}\n`).join(''));
  const summary = config.build === 'true'
    ? `Channel ${config.channel}, tag ${config.tag}, commit ${config.sha}${config.source ? `, promoted from ${config.source}` : ''}`
    : `Not building: ${config.reason}`;
  console.log(summary);
  if (process.env.GITHUB_STEP_SUMMARY) appendFileSync(process.env.GITHUB_STEP_SUMMARY, `${summary}\n`);
}

module.exports = { releaseConfig, parseTag };
