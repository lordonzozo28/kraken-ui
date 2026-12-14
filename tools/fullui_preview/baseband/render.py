"""Draws every job's baseband pages (pages.lua's JSON) as one picture a job.

Tiles in the bands' look: the generated icon fills the tile, the name on a dark
strip at its foot. Preview tooling only.

  python3 render.py <pages.json> <out dir> [cols]
"""
import json
import os
import re
import sys

from PIL import Image, ImageDraw, ImageFont

HERE = os.path.dirname(os.path.abspath(__file__))
LIBS = os.path.join(HERE, '..', '..', '..', 'kraken-ui', 'ashita', 'addons',
                    'libs')
FONT = '/System/Library/Fonts/Supplemental/Arial Bold.ttf'
TILE, GAP, PAD = 74, 5, 14
TIER = re.compile(r'\s+[IVX]+$|:\s*(Ichi|Ni|San)$')


def load_map():
    """The icon map (xi_icons_map.lua) as {name: relative path}."""
    text = open(os.path.join(LIBS, 'xi_icons_map.lua'), encoding='utf-8').read()
    out = {}
    for name, path in re.findall(r'\["(.*?)"\]\s*=\s*"(.*?)"', text):
        out.setdefault(name, path)
    return out


def kin(name, imap):
    """xi_icons' rule: a set's first picture (Boost-STR for Boost-DEX)."""
    m = re.match(r'^([A-Za-z]+-)', name) or re.match(r'^(Bar)[a-z]', name)
    if not m:
        return None
    for key in sorted(imap):
        k = re.match(r'^([A-Za-z]+-)', key) or re.match(r'^(Bar)[a-z]', key)
        if k and k.group(1) == m.group(1):
            return imap[key]
    return None


def icon_for(name, imap, cache):
    """The tile's picture, by name, then by its family (Cure IV -> Cure)."""
    for key in (name, name.lower(), TIER.sub('', name), '\0kin'):
        path = kin(name, imap) if key == '\0kin' else imap.get(key)
        if path:
            file = os.path.join(LIBS, 'xi_icons', path + '.png')
            if os.path.exists(file):
                if file not in cache:
                    cache[file] = Image.open(file).convert('RGB').resize(
                        (TILE, TILE))
                return cache[file]
    return None


def short(name, font, width):
    """The name cut to fit the tile."""
    if font.getlength(name) <= width:
        return name
    while name and font.getlength(name + '.') > width:
        name = name[:-1]
    return name + '.'


def draw_tile(img, d, x, y, t, imap, cache, fonts):
    """One tile at x, y. Returns whether it had a picture."""
    name = t['n']
    pic = icon_for(name, imap, cache) if t['t'] != 'ra' else None
    if pic is None and t['t'] == 'ra':
        pic = icon_for('Ranged Attack', imap, cache)
    edge = {'ws': (255, 207, 107), 'pet': (120, 220, 255),
            'ra': (255, 207, 107)}.get(t['t'], (90, 104, 150))
    if t.get('sp'):
        edge = (186, 120, 255)
    if pic is not None:
        img.paste(pic, (x, y))
    else:
        d.rectangle([x, y, x + TILE, y + TILE], fill=(36, 40, 70))
        letters = ''.join(w[0] for w in name.split()[:2]).upper()
        d.text((x + TILE / 2, y + TILE / 2 - 8), letters, font=fonts[1],
               fill=(200, 210, 240), anchor='mm')
    d.rectangle([x, y + TILE - 19, x + TILE, y + TILE], fill=(8, 10, 22))
    d.text((x + TILE / 2, y + TILE - 10), short(name, fonts[0], TILE - 4),
           font=fonts[0], fill=(255, 255, 255), anchor='mm')
    d.rectangle([x, y, x + TILE, y + TILE], outline=edge, width=2)
    tgt = t.get('tgt') or ''
    if tgt and tgt != '<me>':
        d.text((x + TILE - 3, y + 2), tgt.strip('<>'), font=fonts[0],
               fill=(220, 230, 255), anchor='ra')
    return pic is not None


def draw_sky(d, x, y, w, h, fonts):
    """The SKY page stand-in: the field and its CAST pillar."""
    world = Image.open(os.path.join(LIBS, 'xi_skygrid', 'world.png')).convert(
        'RGB')
    return world.resize((int(w * 0.82), h)), (x, y), (
        x + int(w * 0.84), y, x + w, y + h)


def render(job, data, out, cols, imap, cache, fonts):
    pages = data['pages']
    pw = cols * TILE + (cols - 1) * GAP
    ph = 3 * TILE + 2 * GAP + 26
    per_row = 3
    rows = (len(pages) + per_row - 1) // per_row
    width = PAD + per_row * (pw + PAD)
    height = 54 + rows * (ph + PAD) + PAD
    img = Image.new('RGB', (width, height), (14, 16, 30))
    d = ImageDraw.Draw(img)
    n_ws, n_ab, n_sp = data['counts']
    d.text((PAD, 14), '%s/%s  baseband' % (job, data['sub']), font=fonts[2],
           fill=(255, 207, 107))
    d.text((PAD + 300, 20), '%d weapon skills, %d abilities, %d spells'
           ' read from the game' % (n_ws, n_ab, n_sp), font=fonts[0],
           fill=(170, 180, 210))
    missing = 0
    for i, p in enumerate(pages):
        px = PAD + (i % per_row) * (pw + PAD)
        py = 54 + (i // per_row) * (ph + PAD)
        d.text((px, py), p['name'], font=fonts[1], fill=(255, 207, 107))
        dots = ''.join('o' if j == i else '.' for j in range(len(pages)))
        d.text((px + pw, py + 4), dots, font=fonts[0], fill=(120, 130, 170),
               anchor='ra')
        ty = py + 24
        if p['kind'] == 'sky':
            pic, at, pillar = draw_sky(d, px, ty, pw, ph - 26, fonts)
            img.paste(pic, at)
            d.rectangle(pillar, fill=(60, 40, 20), outline=(255, 207, 107))
            d.text(((pillar[0] + pillar[2]) / 2, (pillar[1] + pillar[3]) / 2),
                   'CAST', font=fonts[1], fill=(255, 230, 180), anchor='mm')
            continue
        for k, t in enumerate(p['tiles']):
            x = px + (k % cols) * (TILE + GAP)
            y = ty + (k // cols) * (TILE + GAP)
            if not draw_tile(img, d, x, y, t, imap, cache, fonts):
                missing += 1
    path = os.path.join(out, '%s.jpg' % job.lower())
    img.save(path, quality=88)
    return missing, sum(len(p['tiles']) for p in pages)


def main():
    data = json.load(open(sys.argv[1], encoding='latin-1'))
    out = sys.argv[2]
    cols = int(sys.argv[3]) if len(sys.argv) > 3 else 6
    os.makedirs(out, exist_ok=True)
    fonts = [ImageFont.truetype(FONT, s) for s in (11, 15, 24)]
    imap, cache = load_map(), {}
    for job, v in data.items():
        miss, total = render(job, v, out, cols, imap, cache, fonts)
        print('%s: %d pages, %d tiles, %d without a picture' % (
            job, len(v['pages']), total, miss))


if __name__ == '__main__':
    main()
