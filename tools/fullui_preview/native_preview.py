"""Full UI's native layer (host/modern.c fullui_frame layout + host/addons/gui.cpp drawing), mocked:
the lifted menu as tiles, the talk card, the whole-window fallback, on the Duo's two portrait screens.
A window with fixed captions (generated/fullui_names.inc: menuwind, abimenu, comyn ...) has them in the system
font, semibold 17 (gui.cpp); one filled in at run time (spells, the combat menu) keeps the game's lettering,
mocked as small bitmap text enlarged (as the menu target's is). Heights: the band's (touch.c) under the strip.
  python3 native_preview.py <out dir>"""
import sys, math
from PIL import Image, ImageDraw, ImageFont

OUT = sys.argv[1]
S = 2  # @2x
FONT = '/System/Library/Fonts/SFNS.ttf'
def font(pt, var='Bold'):
    f = ImageFont.truetype(FONT, int(pt * S)); f.set_variation_by_name(var); return f
BG, CELL, CELL_ON, TINT, LABEL, SECOND, GROUP = (0,0,0), (44,44,46), (58,58,60), (10,132,255), (255,255,255), (235,235,245,153), (28,28,30)
SCREENS = {'cover': (466, 101), 'inner': (669, 165)}  # width, the band's height under the strip (151 - 50, 227 - 62)

def lettering(text, h_px):
    """the game's bitmap lettering: ~12 px text in a 16 px row, enlarged to h_px (nearest)"""
    f = ImageFont.truetype(FONT, 11)
    w = int(f.getlength(text)) + 4
    im = Image.new('RGBA', (w, 16), (0,0,0,0))
    ImageDraw.Draw(im).text((2, 1), text, font=f, fill=(255,255,255,255))
    s = h_px / 16.0
    return im.resize((max(1, int(w * s)), int(h_px)), Image.NEAREST), w

def rrect(d, box, r, fill=None, outline=None, width=1):
    d.rounded_rectangle([v * S for v in box], radius=r * S, fill=fill, outline=outline, width=width * S)

def tiles(W, H, items, cursor):
    gap = 8.0; pad = 16.0 if W > 600 else 12.0
    AW, AH = W - 2 * pad, H - 2 * pad
    n = len(items); cells = n + 1
    th = 0; cols = 1
    for cols in range(1, 4):
        rows = (cells + cols - 1) // cols
        th = (AH - (rows - 1) * gap) / rows
        if th >= 44 or (AW - cols * gap) / (cols + 1) < 140: break
    first, shown = 0, n
    if th < 44:
        rows = max(1, int((AH + gap) / (44 + gap)))
        per = max(1, rows * cols - 1)
        ci = items.index(cursor) if cursor in items else 0
        first = ci // per * per; shown = min(per, n - first)
        th = (AH - (rows - 1) * gap) / rows
    th = min(th, 52.0)
    tw = (AW - (cols - 1) * gap) / cols
    out = []
    for k in range(shown + 1):
        x = pad + (k % cols) * (tw + gap); y = pad + (k // cols) * (th + gap)
        out.append(('back' if k == shown else items[first + k], x, y, tw, th))
    return out

def page(kind, scr, data):
    W, H = SCREENS[scr]
    im = Image.new('RGB', (int(W * S), int(H * S)), BG)
    d = ImageDraw.Draw(im, 'RGBA')
    if kind == 'tiles':
        items, cursor, fixed = data
        for name, x, y, w, h in tiles(W, H, items, cursor):
            if name == 'back':
                rrect(d, (x, y, x + w, y + h), min(14, h / 2), fill=TINT + (46,))
                f = font(17); tw_ = f.getlength('Back')
                d.text(((x + w / 2) * S - tw_ / 2, (y + h / 2) * S), 'Back', font=f, fill=TINT, anchor='lm')
                continue
            on = name == cursor
            rrect(d, (x, y, x + w, y + h), 12, fill=CELL_ON if on else CELL, outline=TINT if on else None, width=2 if on else 1)
            cx, cy, k = x + w - 16, y + h / 2, 5
            d.line([((cx - k * .6) * S, (cy - k) * S), ((cx + k * .4) * S, cy * S), ((cx - k * .6) * S, (cy + k) * S)], fill=SECOND, width=2 * S)
            if fixed:
                ls = min(17, h * 0.4)
                d.text(((x + 16) * S, (y + h / 2) * S), name, font=font(ls, 'Semibold'), fill=LABEL, anchor='lm')
                continue
            ih = h * 0.55 * S
            let, _ = lettering(name, ih)
            if let.width > (w - 46) * S:
                let = let.resize((int((w - 46) * S), int(ih * (w - 46) * S / let.width)), Image.NEAREST)
            im.paste(let, (int((x + 16) * S), int((y + h / 2) * S - let.height / 2)), let)
    elif kind == 'talk':
        who, say = data
        a, b = (8, 8), (W - 8, H - 8)
        rrect(d, (a[0], a[1], b[0], b[1]), 14, fill=GROUP)
        pad, y = 16, a[1] + 16
        d.text(((a[0] + pad) * S, y * S), who, font=font(17), fill=TINT); y += 25
        body = 22
        while True:
            f = font(body); lines = []; cur = ''
            for wd in say.split():
                t = (cur + ' ' + wd).strip()
                if f.getlength(t) > (b[0] - a[0] - 2 * pad) * S and cur: lines.append(cur); cur = wd
                else: cur = t
            lines.append(cur)
            lh = body * 1.2
            if len(lines) * lh <= (b[1] - pad - 13 - 8 - y) or body <= 15: break
            body -= 1
        for i, ln in enumerate(lines):
            d.text(((a[0] + pad) * S, (y + i * lh) * S), ln, font=f, fill=LABEL)
        g = font(13); gw = g.getlength('Tap to continue')
        d.text(((b[0] - pad) * S - gw, (b[1] - 12) * S), 'Tap to continue', font=g, fill=SECOND, anchor='ls')
    return im

def sheet(name, ims, labels):
    gap = 24 * S
    w = sum(i.width for i in ims) + gap * (len(ims) + 1); h = max(i.height for i in ims) + gap * 2 + 20 * S
    out = Image.new('RGB', (w, h), (60, 60, 64)); d = ImageDraw.Draw(out); x = gap
    for i, l in zip(ims, labels):
        d.text((x, 6 * S), l, font=font(12), fill=(220, 220, 220)); out.paste(i, (x, gap + 10 * S)); x += i.width + gap
    out.save(f'{OUT}/{name}_sheet.png')

ABIL = ['Job Traits', 'Job Abilities', 'Weapon Skills', 'Ranged Attack', 'Pet Command']
MAIN = ['Status', 'Equipment', 'Magic', 'Items', 'Abilities', 'Party', 'Trade', 'Search', 'Linkshell', 'Synthesis', 'Region Info', 'Map']
SPELLS = ['Stone', 'Water', 'Aero', 'Fire', 'Blizzard', 'Thunder', 'Stone II', 'Water II', 'Aero II', 'Fire II']
TALK = ('Remiotte', 'Those Norvallen few fought unflinchingly to the very brink of obliteration... Their leader, Marquis Leonoyne, was')
cases = [('tiles_abilities', 'tiles', (ABIL, 'Weapon Skills', True)), ('tiles_mainmenu', 'tiles', (MAIN, 'Magic', True)),
         ('tiles_spells', 'tiles', (SPELLS, 'Fire', False)), ('tiles_yesno', 'tiles', (['Yes', 'No'], 'Yes', True)), ('talk', 'talk', TALK)]
for name, kind, data in cases:
    ims = []
    for scr in ('cover', 'inner'):
        im = page(kind, scr, data); im.save(f'{OUT}/{name}_{scr}.png'); ims.append(im)
    sheet(name, ims, ['cover 466 pt', 'inner 669 pt'])
print('ok')
