import { effectKit } from '@kit.ArkGraphics2D';
import { fileIo } from '@kit.CoreFileKit';
import { image } from '@kit.ImageKit';
import { CardState, CoverColors, coverColors, Rgb } from './CardModel';

/** Shorter side of the cover on a card; the system allows 2 MB per image. */
const COVER_PX = 480;
const COVER_PREFIX = 'cover-';
/** The most the system gives. */
const COLOR_COUNT = 10;

/**
 * Makes the small cover and the colors for `state` from the app's cover file
 * at `path` ('' or a file that can't be read: no cover). The image gets a new
 * name each time, or the cards would keep showing the one they have.
 */
export async function setCover(state: CardState, path: string, folder: string): Promise<void> {
  let name = '';
  let colors: CoverColors = { base: '', control: '' };
  if (path !== '') {
    try {
      const pixels = await decode(path);
      colors = coverColors(await commonColors(pixels));
      name = COVER_PREFIX + Date.now().toString();
      await write(pixels, folder + '/' + name);
      await pixels.release();
    } catch {
      name = '';
      colors = { base: '', control: '' };
    }
  }
  state.cover = name;
  // A cover that failed is tried again with the next update.
  state.coverPath = name === '' ? '' : path;
  state.base = colors.base;
  state.control = colors.control;
}

/** Call once the new state is saved: a card may still read the old one. */
export function removeOldCovers(folder: string, current: string): void {
  try {
    for (const name of fileIo.listFileSync(folder)) {
      if (name.startsWith(COVER_PREFIX) && name !== current) {
        fileIo.unlinkSync(folder + '/' + name);
      }
    }
  } catch {
    // Tried again with the next cover.
  }
}

async function decode(path: string): Promise<image.PixelMap> {
  const source = image.createImageSource(path);
  try {
    const size = source.getImageInfoSync().size;
    const scale = Math.min(1, COVER_PX / Math.min(size.width, size.height));
    return await source.createPixelMap({
      desiredSize: {
        width: Math.round(size.width * scale),
        height: Math.round(size.height * scale),
      },
    });
  } finally {
    await source.release();
  }
}

async function commonColors(pixels: image.PixelMap): Promise<Array<Rgb>> {
  const picker = await effectKit.createColorPicker(pixels);
  const colors: Array<Rgb> = [];
  picker.getTopProportionColors(COLOR_COUNT).forEach((color: effectKit.Color | null) => {
    if (color !== null && color !== undefined) {
      colors.push({ red: color.red, green: color.green, blue: color.blue });
    }
  });
  return colors;
}

async function write(pixels: image.PixelMap, path: string): Promise<void> {
  const packer = image.createImagePacker();
  const file = fileIo.openSync(path,
    fileIo.OpenMode.CREATE | fileIo.OpenMode.TRUNC | fileIo.OpenMode.READ_WRITE);
  try {
    await packer.packToFile(pixels, file.fd, { format: 'image/jpeg', quality: 88 });
  } finally {
    fileIo.closeSync(file);
    await packer.release();
  }
}
