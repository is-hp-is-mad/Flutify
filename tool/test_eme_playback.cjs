// Exercise the actual embedded player script with delayed browser events.
const { test } = require('node:test');
const assert = require('node:assert/strict');
const fs = require('node:fs');
const path = require('node:path');
const vm = require('node:vm');
const dart = fs.readFileSync(path.join(__dirname, '../lib/services/eme/eme_page_html.dart'), 'utf8');
const html = dart.split("const String emePageHtml = r'''")[1].split("''';")[0];
const script = html.match(/<script>([\s\S]*?)<\/script>/)[1];
const deferred = () => {
  let resolve;
  const promise = new Promise(r => { resolve = r; });
  return { promise, resolve };
};
const flush = async () => { for (let i = 0; i < 8; i++) await Promise.resolve(); };

function harness({ ios = false } = {}) {
  const audios = [], players = [], sessions = [], sent = [], timers = [];
  class Events {
    listeners = new Map();
    addEventListener(name, fn) {
      this.listeners.set(name, [...(this.listeners.get(name) || []), fn]);
    }
    removeEventListener(name, fn) {
      this.listeners.set(name, (this.listeners.get(name) || []).filter(f => f !== fn));
    }
    emit(name, event = {}) { for (const fn of this.listeners.get(name) || []) fn(event); }
  }
  class Media extends Events {
    paused = true;
    muted = false;
    currentTime = 0;
    duration = 100;
    playCalls = 0;
    playDone = null;
    ignorePlay = false;
    play() {
      this.playCalls++;
      // WebKit without the audio session: no event, no rejection, still paused
      if (this.ignorePlay) return new Promise(() => {});
      this.paused = false;
      return this.playDone?.promise || Promise.resolve();
    }
    pause() { this.paused = true; this.emit('pause'); }
    load() {}
    remove() { this.removed = true; }
    removeAttribute(name) { delete this[name]; }
    setAttribute(name, value) { this[name] = value; }
    canPlayType() { return 'probably'; }
    webkitSetMediaKeys(keys) { this.webkitKeys = keys; }
  }
  class Hls extends Events {
    static Events = { ERROR: 'error', MANIFEST_PARSED: 'manifest' };
    static isSupported() { return true; }
    constructor(config) { super(); this.config = config; players.push(this); }
    on(name, fn) { this.addEventListener(name, fn); }
    destroy() { this.destroyed = true; }
    loadSource() {}
    attachMedia() {}
  }
  class WebKitMediaKeys {
    static isTypeSupported() { return true; }
    createSession() {
      const session = new Events();
      session.updates = 0;
      session.update = () => session.updates++;
      sessions.push(session);
      return session;
    }
  }
  const context = new Events();
  Object.assign(context, {
    Hls, WebKitMediaKeys, TextDecoder, performance: { now: () => 0 },
    document: {
      title: '',
      // The Dart side marks the page with data-ios on iPhone and iPad
      documentElement: { hasAttribute: name => ios && name === 'data-ios' },
      createElement: () => new Media(),
      body: { appendChild: a => audios.push(a) },
    },
    navigator: { userAgent: 'test' },
    flutter_inappwebview: { callHandler: (_, json) => sent.push(JSON.parse(json)) },
    setInterval: () => 1, clearInterval() {}, setTimeout: (fn, ms) => timers.push({ fn, ms }), clearTimeout() {},
    fetch: async () => ({ ok: true, arrayBuffer: async () => new ArrayBuffer(8) }),
  });
  context.window = context;
  vm.runInNewContext(script, context);
  return {
    context, audios, players, sessions, sent,
    /** Runs the timers that are waiting now, not the ones they set. */
    async tick(ms) {
      const due = timers.filter(t => ms === undefined || t.ms === ms);
      for (const t of due) timers.splice(timers.indexOf(t), 1);
      for (const t of due) t.fn();
      await flush();
    },
    interrupted: () => sent.filter(e => e.type === 'interrupted').map(e => e.why),
  };
}

for (const mode of ['hls', 'fairplay', 'fairplay on iOS']) {
  const ios = mode === 'fairplay on iOS';
  const start = (h, gen, autoplay = true, revision = 1, position = 0) => mode === 'hls'
    ? h.context.emePlayHls(false, gen, autoplay, revision, position)
    : h.context.emePlayNativeFps(gen, '0123456789abcdef', autoplay, revision, position);
  const manifest = h => { if (mode === 'hls') h.players.at(-1).emit('manifest'); };

  test(`${mode}: paused preparation preserves position and waits for explicit resume`, async () => {
    const h = harness({ ios });
    assert.equal(await start(h, 1, false, 1, 42), 'ok');
    const a = h.audios.at(-1);
    manifest(h);
    a.emit('loadedmetadata');
    assert.equal(a.currentTime, 42);
    assert.equal(a.playCalls, 0);
    h.context.emeResume(1, 2);
    await flush();
    assert.equal(a.playCalls, 1);
    assert.equal(a.muted, false);
  });

  test(`${mode}: a pause delivered before delayed start overrides autoplay`, async () => {
    const h = harness({ ios });
    h.context.emePause(1, 2);
    assert.equal(await start(h, 1, true), 'ok');
    manifest(h);
    assert.equal(h.audios.at(-1).playCalls, 0);
    h.context.emeResume(1, 3);
    await flush();
    assert.equal(h.audios.at(-1).paused, false);
  });

  test(`${mode}: late play acknowledgement cannot unmute after pause`, async () => {
    const h = harness({ ios });
    await start(h, 1, false);
    const a = h.audios.at(-1);
    a.playDone = deferred();
    h.context.emeResume(1, 2);
    h.context.emePause(1, 3);
    a.playDone.resolve();
    await flush();
    assert.equal(a.paused, true);
    // iOS starts with sound on, the pause alone has to silence it
    assert.equal(a.muted, !ios);
  });

  test(`${mode}: stop rejects stale starts and stale resume commands`, async () => {
    const h = harness({ ios });
    await start(h, 1, false);
    h.context.emeStop(2, 2);
    assert.equal(await start(h, 1), 'cancelled');
    await start(h, 3, false, 3);
    const a = h.audios.at(-1);
    h.context.emeResume(1, 99);
    manifest(h);
    assert.equal(a.playCalls, 0);
  });
}

test('HLS: manifest arriving after pause never restarts audio', async () => {
  const h = harness();
  await h.context.emePlayHls(false, 1, true, 1);
  h.context.emePause(1, 2);
  h.players[0].emit('manifest');
  assert.equal(h.audios[0].playCalls, 0);
  await h.context.emePlayHls(false, 2, false, 3);
  h.players[0].emit('manifest');
  assert.equal(h.audios[1].playCalls, 0);
});

test('FairPlay: certificate completing after stop does not create a DRM session', async () => {
  const h = harness();
  const cert = deferred();
  h.context.fetch = () => cert.promise;
  await h.context.emePlayNativeFps(1, 'file', false, 1);
  h.audios[0].emit('webkitneedkey', { initData: new Uint8Array([1, 2]) });
  h.context.emeStop(2, 2);
  cert.resolve({ ok: true, arrayBuffer: async () => new ArrayBuffer(8) });
  await flush();
  assert.equal(h.sessions.length, 0);
});

test('FairPlay: stale license completion cannot update the previous session', async () => {
  const h = harness();
  await h.context.emePlayNativeFps(1, 'file', false, 1);
  h.audios[0].emit('webkitneedkey', { initData: new Uint8Array([1, 2]) });
  await flush();
  assert.equal(h.sessions.length, 1);
  const license = deferred();
  h.context.fetch = () => license.promise;
  h.sessions[0].emit('webkitkeymessage', { message: new Uint8Array([1]) });
  await h.context.emePlayNativeFps(2, 'next', false, 2);
  license.resolve({ ok: true, arrayBuffer: async () => new ArrayBuffer(8) });
  await flush();
  assert.equal(h.sessions[0].updates, 0);
});

test('iOS: the playlist address names the generation, other platforms keep the plain one', async () => {
  for (const ios of [true, false]) {
    const h = harness({ ios });
    await h.context.emePlayNativeFps(7, '0123456789abcdef', false, 1, 0);
    assert.equal(h.audios.at(-1).src, ios ? '/audio.m3u8?gen=7' : '/audio.m3u8');
  }
});

const iosPlaying = async () => {
  const h = harness({ ios: true });
  await h.context.emePlayNativeFps(1, '0123456789abcdef', true, 1);
  await flush();
  return { h, a: h.audios.at(-1) };
};

test('iOS: a pause by the system is reported, one by the listener is not', async () => {
  const { h, a } = await iosPlaying();
  h.context.emePause(1, 2);
  assert.deepEqual(h.interrupted(), []);
  h.context.emeResume(1, 3);
  await flush();
  a.pause();
  assert.deepEqual(h.interrupted(), ['paused']);
  // The song had started, so the page doesn't start it again by itself
  const calls = a.playCalls;
  for (const ms of [700, 1500, 3000]) await h.tick(ms);
  assert.equal(a.playCalls, calls);
  h.context.emeRecover(1);
  await flush();
  assert.equal(a.paused, false);
});

test('iOS: recovering respects a pause, a stop and a new song', async () => {
  const { h, a } = await iosPlaying();
  a.pause();
  h.context.emePause(1, 2);
  const calls = a.playCalls;
  h.context.emeRecover(1);
  await h.context.emePlayNativeFps(2, '0123456789abcdef', false, 3);
  h.context.emeRecover(1);
  h.context.emeRecover(2);
  assert.equal(a.playCalls, calls);
});

test('iOS: the end of a song is no interruption', async () => {
  const { h, a } = await iosPlaying();
  a.ended = true;
  a.pause();
  assert.deepEqual(h.interrupted(), []);
});

test('iOS: an ignored play() is asked again, then reported', async () => {
  const h = harness({ ios: true });
  await h.context.emePlayNativeFps(1, '0123456789abcdef', false, 1);
  const a = h.audios.at(-1);
  a.ignorePlay = true;
  h.context.emeResume(1, 2);
  await h.tick(700);
  assert.equal(a.playCalls, 2);
  a.ignorePlay = false;
  await h.tick(1500);
  assert.equal(a.playCalls, 3);
  assert.equal(a.paused, false);
  await h.tick(3000);
  assert.deepEqual(h.interrupted(), []);

  a.pause = function () { this.paused = true; };
  h.context.emePause(1, 3);
  a.ignorePlay = true;
  h.context.emeResume(1, 4);
  for (const ms of [700, 1500, 3000]) await h.tick(ms);
  assert.deepEqual(h.interrupted(), ['play-ignored']);
});

test('iOS: pausing ends the retries of an ignored play()', async () => {
  const h = harness({ ios: true });
  await h.context.emePlayNativeFps(1, '0123456789abcdef', false, 1);
  const a = h.audios.at(-1);
  a.ignorePlay = true;
  h.context.emeResume(1, 2);
  h.context.emePause(1, 3);
  for (const ms of [700, 1500, 3000]) await h.tick(ms);
  assert.equal(a.playCalls, 1);
  assert.deepEqual(h.interrupted(), []);
});

test('other platforms do not watch for the iOS pauses', async () => {
  const h = harness();
  await h.context.emePlayNativeFps(1, '0123456789abcdef', true, 1);
  h.audios.at(-1).pause();
  assert.deepEqual(h.interrupted(), []);
});

// ---- Equalizer ----
function withWebAudio(h) {
  const made = { contexts: [], sources: [] };
  const param = value => ({ value, setTargetAtTime(v) { this.value = v; } });
  class Node {
    outputs = [];
    connect(to) { this.outputs.push(to); return to; }
    disconnect() { this.outputs = []; }
  }
  h.context.AudioContext = class {
    currentTime = 0; destination = new Node(); state = 'suspended';
    constructor() { made.contexts.push(this); }
    createGain() { return this.preamp = Object.assign(new Node(), { gain: param(1) }); }
    createBiquadFilter() { return Object.assign(new Node(), { frequency: param(0), Q: param(1), gain: param(0) }); }
    createMediaElementSource(el) { const s = Object.assign(new Node(), { el }); made.sources.push(s); return s; }
    resume() { this.state = 'running'; }
    suspend() { this.state = 'suspended'; }
  };
  /** The chain from a source to the speakers. */
  made.chain = source => { const nodes = []; for (let n = source.outputs[0]; n; n = n.outputs[0]) nodes.push(n); return nodes; };
  return made;
}
const curve = { frequencies: [100, 1000], q: 1.41, gains: [6, -3], preamp: -6 };
const playHls = async (h, gen) => {
  assert.equal(await h.context.emePlayHls(false, gen, true, 1, 0), 'ok');
  h.players.at(-1).emit('manifest');
  await flush();
  h.audios.at(-1).emit('play');
};

test('equalizer: off leaves the song alone', async () => {
  const h = harness(), made = withWebAudio(h);
  h.context.emeSetEqualizer(null);
  await playHls(h, 1);
  assert.equal(made.contexts.length, 0);
});

test('equalizer: every song goes through it, and the setting changes at once', async () => {
  const h = harness(), made = withWebAudio(h);
  await playHls(h, 1);
  h.context.emeSetEqualizer(curve);
  const [context] = made.contexts;
  const chain = made.chain(made.sources[0]);
  assert.equal(made.sources[0].el, h.audios[0]);
  assert.equal(chain.at(-1), context.destination);
  assert.ok(Math.abs(chain[0].gain.value - 0.501) < 0.001);
  assert.deepEqual(chain.slice(1, 3).map(n => [n.type, n.frequency.value, n.Q.value, n.gain.value]),
    [['peaking', 100, 1.41, 6], ['peaking', 1000, 1.41, -3]]);
  assert.equal(context.state, 'running', 'a playing song must not wait');

  h.context.emeSetEqualizer({ ...curve, gains: [0, 2] });
  assert.deepEqual(chain.slice(1, 3).map(n => n.gain.value), [0, 2]);

  await playHls(h, 2);
  assert.equal(made.contexts.length, 1);
  assert.equal(made.sources[1].el, h.audios[1]);
  assert.equal(made.sources[0].outputs.length, 0, 'the last song is let go');
  assert.equal(made.chain(made.sources[1]).at(-1), context.destination);
});

test('equalizer: a pause lets the sound device go, playing on takes it back', async () => {
  const h = harness(), made = withWebAudio(h);
  h.context.emeSetEqualizer(curve);
  await playHls(h, 1);
  const [context] = made.contexts;
  h.context.emePause(1, 2);
  await h.tick(500);
  assert.equal(context.state, 'suspended');
  h.context.emeResume(1, 3);
  h.audios[0].emit('play');
  await h.tick(500);
  assert.equal(context.state, 'running');
});

test('equalizer: turned off, this song stays flat and the next one plays without it', async () => {
  const h = harness(), made = withWebAudio(h);
  h.context.emeSetEqualizer(curve);
  await playHls(h, 1);
  h.context.emeSetEqualizer(null);
  assert.deepEqual(made.chain(made.sources[0]).slice(0, 3).map(n => n.gain.value), [1, 0, 0]);
  await playHls(h, 2);
  assert.equal(made.sources.length, 1);
  assert.equal(made.contexts[0].state, 'suspended');
});

test('equalizer: a browser without it still plays', async () => {
  const h = harness();
  h.context.emeSetEqualizer(curve);
  await playHls(h, 1);
  assert.ok(h.sent.some(e => e.type === 'log' && /接不上/.test(e.msg)));
  assert.equal(h.audios[0].paused, false);
});
