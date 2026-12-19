#!/usr/bin/env python3
"""Generates assets/fonts/FlutifyIcons.otf: Material icons whose stock glyph is broken, repaired.

Some glyphs in Flutter's MaterialIcons font draw a contour twice or lay contours over each other. Windows text
rendering knocks such overlaps out, so part of the icon goes missing (`rounded_corner` loses a dot). The glyphs in
GLYPHS are copied here with the overlaps merged and keep their Material code point; the app uses them through
lib/ui/widgets/flutify_icons.dart instead of `Icons.x`, in every theme.

python gen_flutify_icons.py <flutter sdk>/bin/cache/artifacts/material_fonts/materialicons-regular.otf <output>
Needs fonttools and skia-pathops.
"""
import pathlib
import sys

import pathops
from fontTools import subset
from fontTools.pens.t2CharStringPen import T2CharStringPen
from fontTools.ttLib import TTFont

from gen_hyper_icons import merge_overlaps

FAMILY = "FlutifyIcons"

# Glyph names as in the Material font. Add the IconData to flutify_icons.dart as well.
GLYPHS = ["rounded_corner_rounded"]


def main():
    source, out = pathlib.Path(sys.argv[1]), pathlib.Path(sys.argv[2])
    font = TTFont(source)
    options = subset.Options()
    options.glyph_names = True
    options.notdef_outline = True
    options.layout_features = []
    options.name_IDs = [1, 2, 4, 6]
    subsetter = subset.Subsetter(options)
    subsetter.populate(glyphs=GLYPHS)
    subsetter.subset(font)

    chars = font["CFF "].cff.topDictIndex[0].CharStrings
    glyphs = font.getGlyphSet()
    for name in GLYPHS:
        outline = pathops.Path()
        glyphs[name].draw(pathops.PathPen(outline))
        pen = T2CharStringPen(glyphs[name].width, None, roundTolerance=0.5)
        merge_overlaps(outline).draw(pen)
        old = chars[name]
        chars[name] = pen.getCharString(private=old.private, globalSubrs=old.globalSubrs)

    for record in font["name"].names:
        if record.nameID in (1, 4):
            record.string = FAMILY
        elif record.nameID == 6:
            record.string = f"{FAMILY}-Regular"
    cff = font["CFF "].cff
    cff.fontNames = [f"{FAMILY}-Regular"]
    top = cff.topDictIndex[0]
    top.FullName = FAMILY
    top.FamilyName = FAMILY

    out.parent.mkdir(parents=True, exist_ok=True)
    font.save(out)
    print(f"{len(GLYPHS)} glyphs, {out.stat().st_size} bytes")


if __name__ == "__main__":
    main()
