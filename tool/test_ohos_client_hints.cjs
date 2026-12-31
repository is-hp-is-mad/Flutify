// Runs ohos/plugin_patches/.../UserAgentClientHints.ets with stand-ins for the
// HarmonyOS modules it imports.
const assert = require('node:assert/strict');
const fs = require('node:fs');
const { stripTypeScriptTypes } = require('node:module');
const path = require('node:path');
const nodeTest = require('node:test');

const root = path.join(__dirname, '..');
const source = path.join(root, 'ohos', 'plugin_patches', 'flutter_inappwebview_ohos', 'UserAgentClientHints.ets');
const constants = path.join(root, 'lib', 'services', 'auth', 'auth_constants.dart');

// Node can read the types away from 22.13 on.
const test = (name, body) => nodeTest(name, { skip: !stripTypeScriptTypes && 'needs Node 22.13' }, body);

/** The user agent the app gives every sign-in WebView, on Chrome 144. */
const appUserAgent = fs
  .readFileSync(constants, 'utf8')
  .match(/androidWebUserAgent =\s*'([^']+)'/)[1]
  .replace(/Chrome\/\d+/, 'Chrome/144');

function load({ api = 26, broken = false } = {}) {
  const log = [];
  const created = [];
  /** Remembers what each setter was given. */
  const recorder = (kind) =>
    class {
      constructor() {
        if (broken) throw new Error('unsupported engine');
        created.push(kind);
        return new Proxy(this, {
          get: (target, key) =>
            key.startsWith?.('set')
              ? (value) => void (target[key[3].toLowerCase() + key.slice(4)] = value)
              : target[key],
        });
      }
    };
  const webview = {
    UserAgentBrandVersion: recorder('brand'),
    UserAgentMetadata: recorder('metadata'),
    UserAgentFormFactor: { MOBILE: 'Mobile', TABLET: 'Tablet' },
    WebviewController: { setUserAgentClientHintsEnabled: (on) => log.push(['enabled', on]) },
  };
  const code = stripTypeScriptTypes(fs.readFileSync(source, 'utf8'))
    .replace(/^import .*$/gm, '')
    .replace(/^export /gm, '');
  const module = new Function(
    'web_webview',
    'deviceInfo',
    'Log',
    `${code}; return { applyUserAgent, parseAndroidChrome };`,
  )(webview, { sdkApiVersion: api }, { w: (_, message) => log.push(['warning', message]) });
  const controller = {
    setUserAgentMetadata: (userAgent, metadata) => log.push(['metadata', userAgent, metadata]),
    setCustomUserAgent: (userAgent) => log.push(['userAgent', userAgent]),
  };
  return { ...module, controller, created, log };
}

test('reads the user agent the app sends', () => {
  const { parseAndroidChrome } = load();
  assert.deepEqual({ ...parseAndroidChrome(appUserAgent) }, {
    chromeVersion: '144.0.0.0',
    chromeMajor: '144',
    androidVersion: '14.0.0',
    mobile: true,
  });
});

test('reads other Android versions, tablets and an added app name', () => {
  const { parseAndroidChrome } = load();
  const tablet = parseAndroidChrome(
    'Mozilla/5.0 (Linux; Android 8.1.0; K) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/99.0.4844.88 Safari/537.36 MyApp/1.0',
  );
  assert.deepEqual({ ...tablet }, {
    chromeVersion: '99.0.4844.88',
    chromeMajor: '99',
    androidVersion: '8.1.0',
    mobile: false,
  });
});

test('leaves every other user agent alone', () => {
  const { applyUserAgent, controller, created, log } = load();
  const others = [
    '',
    'Mozilla/5.0 (Phone; OpenHarmony 7.0) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/144.0.0.0 Safari/537.36 ArkWeb/7.0.0.1 Mobile',
    'Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/144.0.0.0 Safari/537.36',
    'Mozilla/5.0 (X11; Linux x86_64) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/144.0.0.0 Safari/537.36',
    'Mozilla/5.0 (iPhone; CPU iPhone OS 18_0 like Mac OS X) AppleWebKit/605.1.15 (KHTML, like Gecko) Version/18.0 Mobile/15E148 Safari/604.1',
    'Mozilla/5.0 (Android 14; Mobile; rv:140.0) Gecko/140.0 Firefox/140.0',
    'Mozilla/5.0 (Linux; Android 14; Pixel 8; wv) AppleWebKit/537.36 (KHTML, like Gecko) Version/4.0 Chrome/144.0.0.0 Mobile Safari/537.36',
    `${appUserAgent} EdgA/144.0.0.0`,
    `${appUserAgent} ArkWeb/7.0.0.1`,
    appUserAgent.replace(/Chrome\/\S+ /, ''),
    appUserAgent.replace(/Chrome\/\S+/, 'Chrome/'),
  ];
  for (const userAgent of others) applyUserAgent(controller, userAgent);
  assert.deepEqual(log, others.map((userAgent) => ['userAgent', userAgent]));
  assert.deepEqual(created, []);
});

test('sets hints that match the user agent before the user agent itself', () => {
  const { applyUserAgent, controller, log } = load();
  applyUserAgent(controller, appUserAgent);
  assert.deepEqual(log.map(([name]) => name), ['enabled', 'metadata', 'userAgent']);
  assert.equal(log[0][1], true);
  assert.equal(log[1][1], appUserAgent);
  assert.equal(log[2][1], appUserAgent);
  const { brandVersionList, ...rest } = log[1][2];
  assert.deepEqual(rest, {
    fullVersion: '144.0.0.0',
    platform: 'Android',
    platformVersion: '14.0.0',
    mobile: true,
    formFactors: ['Mobile'],
  });
  assert.deepEqual(brandVersionList.map((entry) => ({ ...entry })), [
    { brand: 'Not?A_Brand', majorVersion: '99', fullVersion: '99.0.0.0' },
    { brand: 'Chromium', majorVersion: '144', fullVersion: '144.0.0.0' },
    { brand: 'Google Chrome', majorVersion: '144', fullVersion: '144.0.0.0' },
  ]);
});

test('builds the hints once for all WebViews, and again for another user agent', () => {
  const { applyUserAgent, controller, created, log } = load();
  applyUserAgent(controller, appUserAgent);
  applyUserAgent(controller, appUserAgent);
  assert.equal(created.filter((kind) => kind === 'metadata').length, 1);
  assert.equal(log.filter(([name]) => name === 'metadata').length, 2);
  applyUserAgent(controller, appUserAgent.replace('144', '150'));
  assert.equal(created.filter((kind) => kind === 'metadata').length, 2);
  assert.equal(log.at(-2)[2].fullVersion, '150.0.0.0');
});

test('still sets the user agent on older systems and when the hints fail', () => {
  const old = load({ api: 23 });
  old.applyUserAgent(old.controller, appUserAgent);
  assert.deepEqual(old.log, [['userAgent', appUserAgent]]);

  const broken = load({ broken: true });
  broken.applyUserAgent(broken.controller, appUserAgent);
  assert.deepEqual(broken.log.map(([name]) => name), ['warning', 'userAgent']);
});
