// Runs the rules of the HarmonyOS home screen cards
// (ohos/entry/src/main/ets/cards/CardModel.ets) without a device.
const assert = require('node:assert/strict');
const fs = require('node:fs');
const { stripTypeScriptTypes } = require('node:module');
const path = require('node:path');
const nodeTest = require('node:test');

const source = path.join(__dirname, '..', 'ohos', 'entry', 'src', 'main', 'ets', 'cards', 'CardModel.ets');

// Node can read the types away from 22.13 on.
const test = (name, body) => nodeTest(name, { skip: !stripTypeScriptTypes && 'needs Node 22.13' }, body);

const load = () => {
  const code = stripTypeScriptTypes(fs.readFileSync(source, 'utf8'));
  const names = [...code.matchAll(/^export (?:function|const) (\w+)/gm)].map((match) => match[1]);
  return new Function(`${code.replace(/^export /gm, '')}; return { ${names} };`)();
};

const MINUTE = 60000;

function playing(model, over) {
  return Object.assign(model.emptyState(), {
    id: 'a', title: 'Song', artist: 'Singer', durationMs: 3 * MINUTE, isPlaying: true, updatedAt: 0,
  }, over);
}

test('a playing state nobody confirms turns into paused', () => {
  const model = load();
  assert.equal(model.showsPause(playing(model), 7 * MINUTE), true);
  assert.equal(model.showsPause(playing(model), 9 * MINUTE), false);
  // An hour-long episode reports nothing in between.
  assert.equal(model.showsPause(playing(model, { durationMs: 60 * MINUTE }), 50 * MINUTE), true);
  assert.equal(model.showsPause(playing(model, { isPlaying: false, isBuffering: true }), 0), true);
});

test('the button flips what the card shows', () => {
  const model = load();
  const state = playing(model);
  model.togglePlaying(state, MINUTE);
  assert.equal(model.showsPause(state, MINUTE), false);
  model.togglePlaying(state, 2 * MINUTE);
  assert.equal(model.showsPause(state, 2 * MINUTE), true);
  // Shown as paused although the file still says playing: pressing plays.
  const stale = playing(model);
  model.togglePlaying(stale, 20 * MINUTE);
  assert.equal(model.showsPause(stale, 20 * MINUTE), true);
});

test('the track that starts leaves the up next list', () => {
  const model = load();
  const queue = [{ id: 'b', title: 'B', artist: '' }, { id: 'c', title: 'C', artist: '' }];
  const state = playing(model, { queue });
  model.setTrack(state, 'a', 'Song', 'Singer', 0);
  assert.equal(state.queue.length, 2);
  model.setTrack(state, 'b', 'B', '', 0);
  assert.deepEqual(state.queue.map((item) => item.id), ['c']);
  model.setTrack(state, 'x', 'X', '', 0);
  assert.deepEqual(state.queue.map((item) => item.id), ['c']);
});

test('a card gets the sentence only with a playlist name', () => {
  const model = load();
  const labels = {};
  assert.equal(model.toCardData(playing(model), labels, 'From ', 0).from, '');
  assert.equal(model.toCardData(playing(model, { contextName: 'Mix' }), labels, 'From Mix', 0).from, 'From Mix');
  assert.equal(model.toCardData(model.emptyState(), labels, '', 0).hasTrack, false);
});

test('the up next list has as many rows as fit', () => {
  const model = load();
  assert.equal(model.queueRows(100), 0);
  assert.equal(model.queueRows(150), 1);
  assert.equal(model.queueRows(330), 6);
  assert.equal(model.queueRows(900), 6);
});

test('the blur spreads evenly and keeps the edges', () => {
  const model = load();
  const side = 32;
  const flat = new Uint8Array(side * side * 4).fill(200);
  model.blur(flat, side, side);
  assert.ok(flat.every((value) => value === 200));

  const pixels = new Uint8Array(side * side * 4);
  const red = (x, y) => pixels[(y * side + x) * 4];
  for (let y = 10; y < 22; y++) for (let x = 10; x < 22; x++) pixels[(y * side + x) * 4] = 255;
  model.blur(pixels, side, side);
  assert.ok(red(16, 16) > red(8, 16) && red(8, 16) > red(1, 16));
  assert.equal(red(8, 16), red(16, 8));
  assert.ok(pixels.every((value, i) => i % 4 === 0 || value === 0), 'channels stay apart');
});

test('hues survive the way through HSL', () => {
  const model = load();
  for (const [red, green, blue] of [[255, 0, 0], [0, 255, 0], [0, 0, 255], [18, 52, 86], [200, 120, 40], [90, 90, 90]]) {
    assert.deepEqual(model.toRgb(model.toHsl({ red, green, blue })), { red, green, blue });
  }
});

test('the background comes from the lively color and carries white text', () => {
  const model = load();
  const gray = { red: 128, green: 126, blue: 127 };
  const orange = { red: 230, green: 120, blue: 30 };
  const { base } = model.coverColors([gray, orange]);
  const part = (at) => parseInt(base.slice(at, at + 2), 16);
  assert.ok(part(1) > part(3) && part(3) > part(5), base);

  const luminance = (hex) =>
    [0.2126, 0.7152, 0.0722].reduce((sum, weight, i) => {
      const value = parseInt(hex.slice(1 + i * 2, 3 + i * 2), 16) / 255;
      return sum + weight * (value <= 0.03928 ? value / 12.92 : ((value + 0.055) / 1.055) ** 2.4);
    }, 0);
  const samples = [[], [gray], [orange], [{ red: 255, green: 255, blue: 0 }], [{ red: 250, green: 250, blue: 250 }],
    [{ red: 0, green: 255, blue: 255 }], [{ red: 0, green: 0, blue: 0 }]];
  for (const colors of samples) {
    const found = model.coverColors(colors);
    assert.match(found.base, /^#[0-9a-f]{6}$/);
    assert.match(found.control, /^#[0-9a-f]{6}$/);
    assert.ok(1.05 / (luminance(found.base) + 0.05) >= 4.5, `${JSON.stringify(colors)}: ${found.base}`);
  }
});
