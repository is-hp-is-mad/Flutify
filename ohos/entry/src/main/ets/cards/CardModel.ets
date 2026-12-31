/**
 * What the home screen cards show, and how it changes. No system interface is
 * used here: the card pages can only import modules like this one, and
 * `tool/test_ohos_cards.cjs` runs it without a device.
 *
 * The rules are the ones of the Android widgets (`WidgetState`,
 * `WidgetArtwork` and `ui/` in `android/.../widget/`).
 */

/** Ability that Flutify runs in, and the method the cards call there. */
export const APP_ABILITY = 'EntryAbility';
export const CARD_METHOD = 'flutifyCard';

/**
 * A playing state that nothing confirmed for this long counts as paused: the
 * app was closed by the system and could not say so.
 */
const PAUSE_TIMEOUT_MS = 480000;

/** One line of the up next list. */
export interface CardTrack {
  id: string;
  title: string;
  artist: string;
}

/** Playback state from Dart, kept in a file for when only a card runs. */
export interface CardState {
  id: string;
  title: string;
  artist: string;
  durationMs: number;
  isPlaying: boolean;
  isBuffering: boolean;
  /** File name of the small cover the cards use, '' for none. */
  cover: string;
  /** Cover file of the app that `cover` was made from. */
  coverPath: string;
  /** Colors from the cover as #RRGGBB, '' without one. */
  base: string;
  control: string;
  updatedAt: number;
  /** Playlist or album being played, may be ''. */
  contextName: string;
  queue: Array<CardTrack>;
  /** Language chosen in the app, '' for the system's. */
  locale: string;
}

/** Texts in the app's language; the card pages only know the system's. */
export interface CardLabels {
  playPause: string;
  previous: string;
  next: string;
  openApp: string;
  empty: string;
  upNext: string;
  queueEmpty: string;
}

/** What a card page gets, under the key `card`. */
export interface CardData {
  hasTrack: boolean;
  title: string;
  artist: string;
  /** "From xx", or ''. */
  from: string;
  showsPause: boolean;
  /** Image name behind `memory://`, '' for none. */
  cover: string;
  base: string;
  control: string;
  queue: Array<CardTrack>;
  labels: CardLabels;
}

export function emptyState(): CardState {
  return {
    id: '',
    title: '',
    artist: '',
    durationMs: 0,
    isPlaying: false,
    isBuffering: false,
    cover: '',
    coverPath: '',
    base: '',
    control: '',
    updatedAt: 0,
    contextName: '',
    queue: [],
    locale: '',
  };
}

/** Until the first data arrives. */
export function emptyCard(): CardData {
  return {
    hasTrack: false,
    title: '',
    artist: '',
    from: '',
    showsPause: false,
    cover: '',
    base: '',
    control: '',
    queue: [],
    labels: { playPause: '', previous: '', next: '', openApp: '', empty: '', upNext: '', queueEmpty: '' },
  };
}

export function hasTrack(state: CardState): boolean {
  return state.id !== '' && state.title !== '';
}

/** Whether the button shows "pause"; buffering counts as playing. */
export function showsPause(state: CardState, now: number): boolean {
  // A long episode sends nothing while it plays, so its length counts too.
  const limit = Math.max(PAUSE_TIMEOUT_MS, state.durationMs);
  return (state.isPlaying || state.isBuffering) && now - state.updatedAt <= limit;
}

/** The track changed or not; the cover is set separately. */
export function setTrack(state: CardState, id: string, title: string, artist: string, durationMs: number): void {
  // Going on to the next track: take it off "up next" at once, the full list
  // follows with the next push.
  if (id !== state.id && state.queue.length > 0 && state.queue[0].id === id) {
    state.queue = state.queue.slice(1);
  }
  state.id = id;
  state.title = title;
  state.artist = artist;
  state.durationMs = durationMs;
}

/** The button was pressed: show the result before Dart confirms it. */
export function togglePlaying(state: CardState, now: number): void {
  state.isPlaying = !showsPause(state, now);
  state.isBuffering = false;
  state.updatedAt = now;
}

/** `from` is `contextName` in its sentence. */
export function toCardData(state: CardState, labels: CardLabels, from: string, now: number): CardData {
  return {
    hasTrack: hasTrack(state),
    title: state.title,
    artist: state.artist,
    from: state.contextName === '' ? '' : from,
    showsPause: showsPause(state, now),
    cover: state.cover,
    base: state.base,
    control: state.control,
    queue: state.queue,
    labels: labels,
  };
}

// --- Up next list ---

export const QUEUE_ROW_HEIGHT = 36;
const QUEUE_HEADER_HEIGHT = 48 + 10 + 20;
const QUEUE_PADDING = 24;
const QUEUE_MAX_ROWS = 6;

/** Rows that fit a card of this height. */
export function queueRows(height: number): number {
  const rows = Math.floor((height - QUEUE_PADDING - QUEUE_HEADER_HEIGHT) / QUEUE_ROW_HEIGHT);
  return Math.min(QUEUE_MAX_ROWS, Math.max(0, rows));
}

// --- Blurred background ---

/** Added to a cover's name for its small, blurred copy. */
export const BLURRED = '-blurred';
/** The card stretches it, which softens it further. */
export const BLURRED_PX = 64;
const BLUR_RADIUS = 4;

/** One direction of a box blur over 4-byte pixels, the edges repeated. */
function blurLines(from: Uint8Array, to: Uint8Array, lines: number, length: number, line: number, step: number): void {
  const span = 2 * BLUR_RADIUS + 1;
  for (let i = 0; i < lines; i++) {
    for (let channel = 0; channel < 4; channel++) {
      const start = i * line + channel;
      const at = (k: number): number => from[start + Math.min(length - 1, Math.max(0, k)) * step];
      let sum = 0;
      for (let k = -BLUR_RADIUS; k <= BLUR_RADIUS; k++) {
        sum += at(k);
      }
      for (let k = 0; k < length; k++) {
        to[start + k * step] = Math.round(sum / span);
        sum += at(k + BLUR_RADIUS + 1) - at(k - BLUR_RADIUS);
      }
    }
  }
}

/**
 * Blurs `pixels` in place. Blurring in the card itself would mix in the
 * wallpaper at the rounded corners.
 */
export function blur(pixels: Uint8Array, width: number, height: number): void {
  const half = new Uint8Array(pixels.length);
  for (let pass = 0; pass < 3; pass++) {
    blurLines(pixels, half, height, width, width * 4, 4);
    blurLines(half, pixels, width, height, 4, width * 4);
  }
}

// --- Colors from the cover ---

export interface Rgb {
  red: number;
  green: number;
  blue: number;
}

export interface Hsl {
  hue: number;
  saturation: number;
  lightness: number;
}

export interface CoverColors {
  /** Background, dark enough for white text. */
  base: string;
  /** Button background on top of it. */
  control: string;
}

export function toHsl(color: Rgb): Hsl {
  const red = color.red / 255;
  const green = color.green / 255;
  const blue = color.blue / 255;
  const max = Math.max(red, green, blue);
  const min = Math.min(red, green, blue);
  const delta = max - min;
  const lightness = (max + min) / 2;
  if (delta === 0) {
    return { hue: 0, saturation: 0, lightness: lightness };
  }
  let hue = 0;
  if (max === red) {
    hue = ((green - blue) / delta) % 6;
  } else if (max === green) {
    hue = (blue - red) / delta + 2;
  } else {
    hue = (red - green) / delta + 4;
  }
  return {
    hue: (hue * 60 + 360) % 360,
    saturation: delta / (1 - Math.abs(2 * lightness - 1)),
    lightness: lightness,
  };
}

export function toRgb(color: Hsl): Rgb {
  const chroma = (1 - Math.abs(2 * color.lightness - 1)) * color.saturation;
  const channel = (offset: number): number => {
    const k = (offset + color.hue / 60) % 6;
    const value = color.lightness - chroma / 2 + chroma * Math.max(0, Math.min(1, Math.abs(k - 3) - 1));
    return Math.round(value * 255);
  };
  return { red: channel(0), green: channel(4), blue: channel(2) };
}

function toHex(color: Rgb): string {
  const part = (value: number): string => value.toString(16).padStart(2, '0');
  return '#' + part(color.red) + part(color.green) + part(color.blue);
}

/**
 * The most lively color, or the most common one on a gray cover. `colors`
 * come from the system, the most common first. The weights are those of
 * Android's Palette library for its "vibrant" color.
 */
function pickSeed(colors: Array<Rgb>): Rgb {
  let best = -1;
  let seed: Rgb = colors.length > 0 ? colors[0] : { red: 0x44, green: 0x44, blue: 0x44 };
  colors.forEach((color: Rgb, index: number) => {
    const hsl = toHsl(color);
    if (hsl.saturation < 0.35 || hsl.lightness < 0.15 || hsl.lightness > 0.7) {
      return;
    }
    const score = 0.24 * hsl.saturation +
      0.52 * (1 - Math.abs(hsl.lightness - 0.5)) +
      0.24 * (1 - index / colors.length);
    if (score > best) {
      best = score;
      seed = color;
    }
  });
  return seed;
}

export function coverColors(colors: Array<Rgb>): CoverColors {
  const seed = toHsl(pickSeed(colors));
  const base = toRgb({
    hue: seed.hue,
    saturation: Math.min(seed.saturation, 0.62),
    lightness: Math.min(0.26, Math.max(0.16, seed.lightness)),
  });
  const lighter = (value: number): number => Math.round(value + (255 - value) * 0.16);
  return {
    base: toHex(base),
    control: toHex({ red: lighter(base.red), green: lighter(base.green), blue: lighter(base.blue) }),
  };
}
