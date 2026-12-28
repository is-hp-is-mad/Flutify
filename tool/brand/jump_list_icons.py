#!/usr/bin/env python3
"""Draws the icons of the Windows jump list into windows/runner/resources/jump_*.ico.

The list follows the taskbar and can be light or dark, while an .ico has one color for both, so the glyphs use a
green that stands out on either. Every size is drawn on its own with straight edges on whole pixels.

Usage: python tool/brand/jump_list_icons.py   (needs Pillow)
"""
import pathlib

from PIL import Image, ImageDraw

OUT = pathlib.Path(__file__).resolve().parents[2] / 'windows' / 'runner' / 'resources'
SIZES = [16, 20, 24, 32, 40, 48, 64]
COLOR = (26, 168, 74, 255)
SCALE = 16  # supersampling for slanted and round edges


class Canvas:
    """A square of [size] pixels, drawn in whole-pixel coordinates."""

    def __init__(self, size):
        self.size = size
        self.image = Image.new('RGBA', (size * SCALE, size * SCALE), COLOR[:3] + (0,))
        self.draw = ImageDraw.Draw(self.image)

    def px(self, fraction):
        return round(self.size * fraction)

    def bar(self, left, top, width, bottom):
        s = SCALE
        self.draw.rectangle((left * s, top * s, (left + width) * s - 1, bottom * s - 1), fill=COLOR)

    def triangle(self, left, top, right, bottom, pointing_left=False):
        s = SCALE
        middle = (top + bottom) / 2
        points = [(right, top), (right, bottom), (left, middle)] if pointing_left else [
            (left, top), (left, bottom), (right, middle)]
        self.draw.polygon([(x * s, y * s) for x, y in points], fill=COLOR)

    def ellipse(self, left, top, right, bottom):
        s = SCALE
        self.draw.ellipse((left * s, top * s, right * s - 1, bottom * s - 1), fill=COLOR)

    def done(self):
        return self.image.resize((self.size, self.size), Image.BOX)


def frame(size):
    """Top and bottom shared by all playback glyphs, an even distance apart."""
    top = round(size * 0.1875)
    return top, size - top


def play_pause(c):
    top, bottom = frame(c.size)
    bar = max(2, c.px(0.11))
    gap = max(1, c.px(0.08))
    right = c.size - c.px(0.06)
    second = right - bar
    first = second - gap - bar
    c.bar(first, top, bar, bottom)
    c.bar(second, top, bar, bottom)
    c.triangle(c.px(0.06), top, first - max(1, c.px(0.08)), bottom)


def next_track(c):
    top, bottom = frame(c.size)
    bar = max(2, c.px(0.11))
    left = c.px(0.1875)
    right = c.size - left
    c.bar(right - bar, top, bar, bottom)
    c.triangle(left, top, right - bar, bottom)


def previous_track(c):
    top, bottom = frame(c.size)
    bar = max(2, c.px(0.11))
    left = c.px(0.1875)
    right = c.size - left
    c.bar(left, top, bar, bottom)
    c.triangle(left + bar, top, right, bottom, pointing_left=True)


def music(c):
    """A beamed pair of notes."""
    top = round(c.size * 0.125)
    bottom = c.size - top
    stem = max(1, c.px(0.08))
    head = c.px(0.3)
    left = c.px(0.125)
    right = c.size - left
    first = left + head - stem
    second = right - stem
    beam = max(2, c.px(0.15))
    half = head * 0.8 / 2
    c.bar(first, top, right - first, top + beam)
    c.bar(first, top, stem, bottom - round(half))
    c.bar(second, top, stem, bottom - round(half))
    c.ellipse(left, bottom - head * 0.8, left + head, bottom)
    c.ellipse(right - head, bottom - head * 0.8, right, bottom)


def main():
    for name, paint in {'play_pause': play_pause, 'next': next_track, 'previous': previous_track,
                        'music': music}.items():
        images = []
        for size in SIZES:
            canvas = Canvas(size)
            paint(canvas)
            images.append(canvas.done())
        images[-1].save(OUT / f'jump_{name}.ico', sizes=[(s, s) for s in SIZES], append_images=images[:-1])


if __name__ == '__main__':
    main()
