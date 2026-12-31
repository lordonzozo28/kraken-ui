"""Makes the HD interface's two fonts from Inter.

XIOA Label is Inter Bold, narrowed and slanted to the shape of the game's own
menu font. XIOA Button is a weight between Inter Regular and Bold, slanted.
Both stay under Inter's licence (assets/fonts/LICENSE.inter.txt).

Usage: python3 tools/make_hd_fonts.py   (needs fonttools)
"""

import math
import pathlib

from fontTools import subset
from fontTools import ttLib
from fontTools.pens import recordingPen
from fontTools.pens import transformPen
from fontTools.pens import ttGlyphPen

FONTS = pathlib.Path(__file__).resolve().parent.parent / 'assets' / 'fonts'
EXTRA = [0x2013, 0x2014, 0x2018, 0x2019, 0x201c, 0x201d, 0x2026, 0x2032]
UNUSED = ('fpgm', 'prep', 'cvt ', 'gasp', 'DSIG', 'STAT', 'GPOS', 'GSUB')


def load(name):
    """Opens a font with only the characters the interface needs."""
    font = ttLib.TTFont(FONTS / name)
    options = subset.Options()
    options.layout_features = []
    options.notdef_outline = True
    options.hinting = False
    subsetter = subset.Subsetter(options)
    subsetter.populate(unicodes=list(range(32, 0x250)) + EXTRA)
    subsetter.subset(font)
    return font


def blend(light, bold, amount):
    """Moves each outline of bold back towards light."""
    for name in bold.getGlyphOrder():
        a, b = light['glyf'][name], bold['glyf'][name]
        if b.isComposite():
            for c, d in zip(a.components, b.components):
                d.x = round(c.x + (d.x - c.x) * amount)
                d.y = round(c.y + (d.y - c.y) * amount)
        elif b.numberOfContours > 0:
            if len(a.coordinates) != len(b.coordinates):
                raise ValueError(f'{name}: the outlines do not match')
            for i, (p, q) in enumerate(zip(a.coordinates, b.coordinates)):
                b.coordinates[i] = (round(p[0] + (q[0] - p[0]) * amount),
                                    round(p[1] + (q[1] - p[1]) * amount))
        wide, wider = light['hmtx'][name][0], bold['hmtx'][name][0]
        bold['hmtx'][name] = (round(wide + (wider - wide) * amount), 0)


def slant(font, width, degrees, shift):
    """Scales the glyphs across, slants them and moves them by shift."""
    matrix = (width, 0, math.tan(math.radians(degrees)), 1, shift, 0)
    glyphs = font.getGlyphSet()
    drawn = {}
    for name in font.getGlyphOrder():
        shape = recordingPen.DecomposingRecordingPen(glyphs)
        glyphs[name].draw(shape)
        pen = ttGlyphPen.TTGlyphPen(None)
        shape.replay(transformPen.TransformPen(pen, matrix))
        drawn[name] = pen.glyph()
    for name, glyph in drawn.items():
        font['glyf'][name] = glyph
        glyph.recalcBounds(font['glyf'])
        font['hmtx'][name] = (round(font['hmtx'][name][0] * width),
                              getattr(glyph, 'xMin', 0))
    font['post'].italicAngle = -degrees


def save(font, family, style):
    """Names the font and writes it."""
    file = f'{family}-{style}'.replace(' ', '')
    names = {1: family, 2: style, 3: file + '-1', 4: f'{family} {style}',
             6: file, 16: family, 17: style}
    for record in font['name'].names:
        if record.nameID in names:
            record.string = names[record.nameID]
    for table in UNUSED:
        if table in font:
            del font[table]
    font.save(FONTS / f'{file}.ttf')


def main():
    label = load('Inter-Bold.ttf')
    slant(label, 0.86, 13, 0)
    save(label, 'XIOA Label', 'Bold Italic')

    button = load('Inter-Bold.ttf')
    blend(load('Inter-Regular.ttf'), button, 0.55)
    half_cap = button['OS/2'].sCapHeight / 2
    slant(button, 1, 12, -math.tan(math.radians(12)) * half_cap)
    button['OS/2'].usWeightClass = 600
    save(button, 'XIOA Button', 'SemiBold Italic')


if __name__ == '__main__':
    main()
