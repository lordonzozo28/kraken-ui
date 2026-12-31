"""Cuts Noto Sans CJK down to the font the addon host carries.

assets/fonts/NotoSansCJKsc-Subset.otf stands in when the system has no Chinese,
Japanese or Korean font that stb_truetype can read (host/addons/cjk.cpp). It
keeps the characters of the common national sets: GB2312, Big5's frequent
characters, Shift-JIS and EUC-KR.

  python3 tools/make_cjk_font.py NotoSansCJK-Regular.ttc

The input is the static font from https://github.com/notofonts/noto-cjk (the
variable one has outlines stb_truetype cannot read). Needs fonttools.
"""
import argparse
import os

from fontTools import subset

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
OUT = os.path.join(ROOT, 'assets', 'fonts', 'NotoSansCJKsc-Subset.otf')
SIMPLIFIED_FACE = 2

# Each set's codec, then its first and last lead byte.
SETS = [
    ('gb2312', 0xA1, 0xF7),
    ('big5', 0xA1, 0xC6),
    ('cp932', 0x81, 0xFC),
    ('euc_kr', 0xA1, 0xFD),
]
HALF_WIDTH_KATAKANA = range(0xFF61, 0xFFA0)
PRIVATE_USE = range(0xE000, 0xF900)


def characters():
    """The code points of every set, without ASCII and private use."""
    out = set(HALF_WIDTH_KATAKANA)
    for codec, first, last in SETS:
        for lead in range(first, last + 1):
            for trail in range(0x40, 0xFF):
                try:
                    text = bytes([lead, trail]).decode(codec)
                except UnicodeDecodeError:
                    continue
                out.update(ord(c) for c in text)
    return sorted(c for c in out if c > 0x7F and c not in PRIVATE_USE)


def main():
    """Writes the subset font."""
    ap = argparse.ArgumentParser(description=__doc__.splitlines()[0])
    ap.add_argument('font', help='NotoSansCJK-Regular.ttc')
    ap.add_argument('--out', default=OUT)
    args = ap.parse_args()
    options = subset.Options(
        font_number=SIMPLIFIED_FACE, hinting=False, layout_features=[])
    font = subset.load_font(args.font, options)
    cutter = subset.Subsetter(options)
    cutter.populate(unicodes=characters())
    cutter.subset(font)
    subset.save_font(font, args.out, options)
    print(f'{args.out}: {os.path.getsize(args.out)} bytes')


if __name__ == '__main__':
    main()
