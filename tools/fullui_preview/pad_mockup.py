"""The dynamic pad, as a mockup only (no app code does this yet): the same controls as today's pad, shown
when they are used. Sticks always; the d-pad and face buttons when a menu, talk or a fight needs them; a
shorter utility row. Draws over the recorded idle frames of both screens.
usage: render_mockup.py <rec dir> <out png>"""
import json, sys, copy
from PIL import Image, ImageDraw
import render as R

STATES = [
    ('Exploring', 'sticks only: move + camera, bigger and wider apart; utility row Run / Sneak / •••',
     dict(dpad=False, face=False, sticks='wide', pills=('Run', 'Sneak', '•••'))),
    ('Engaged', 'sticks + face (Target / Confirm / Cancel / Menu); no d-pad; utility row Run / •••',
     dict(dpad=False, face=True, sticks='left', pills=('Run', '•••'))),
    ('Menu or talk open', 'd-pad + face buttons; sticks hidden (the camera is not needed); no utility row',
     dict(dpad=True, face=True, sticks=None, pills=())),
]


def draw_pad(cv, L, o, W):
    d = cv.d
    P = R.P
    (lx, ly, LR), (rx, ry, RR) = L['discs']
    def disc(x, y, r):
        d.ellipse([P((x - r, y - r)), P((x + r, y + r))], fill=(28, 28, 30, 245), outline=(56, 56, 59, 255), width=2)
    n = 0
    if o['dpad']:
        disc(lx, ly, LR); n += 4
        k, s = LR * 0.62, LR * 0.16
        for ax, ay in ((0, -1), (0, 1), (-1, 0), (1, 0)):
            cx, cy = lx + ax * k, ly + ay * k
            if ay:
                pts = [(cx, cy + ay * s), (cx - s, cy - ay * s * 0.7), (cx + s, cy - ay * s * 0.7)]
            else:
                pts = [(cx + ax * s, cy), (cx - ax * s * 0.7, cy - s), (cx - ax * s * 0.7, cy + s)]
            d.polygon([P(p) for p in pts], fill=(255, 255, 255, 235))
    if o['face']:
        disc(rx, ry, RR)
        names = {'triangle': 'Menu', 'cross': 'Confirm', 'square': 'Target', 'circle': 'Cancel'}
        for bx, by, nm in L['face']:
            r = RR * 0.26
            d.ellipse([P((bx - r, by - r)), P((bx + r, by + r))], fill=(44, 44, 46, 255))
            d.text(P((bx, by)), names[nm], font=R.font(max(9, min(13, RR * 0.16)), 'semibold'), fill=(255, 255, 255, 240), anchor='mm')
            n += 1
    sticks = []
    (s1x, s1y, sr), (s2x, s2y, _) = L['sticks']
    if o['sticks'] == 'wide':
        sticks = [(lx, ly, sr * 1.45), (rx, ry, sr * 1.45)]
    elif o['sticks'] == 'left':
        sticks = [(lx, ly, sr * 1.45), (rx - RR - sr - 14, ry, sr)]
    elif o['sticks']:
        sticks = L['sticks']
    for sx, sy, r in sticks:
        d.ellipse([P((sx - r, sy - r)), P((sx + r, sy + r))], outline=(255, 255, 255, 48), width=3)
        kr = r * 0.45
        d.ellipse([P((sx - kr, sy - kr)), P((sx + kr, sy + kr))], fill=(235, 235, 240, 240))
        n += 1
    py, ph = L['pills'][0][1], L['pills'][0][3]
    hw = L['pills'][0][2] * 1.12
    hh = hw / 2.875
    labels = o['pills']
    for i, lab in enumerate(labels):
        px = W - 12 - hw - (len(labels) - 1 - i) * (2 * hw + 8) if lab == '•••' or True else 0
        R.rounded(d, P((px - hw, py - hh)), P((px + hw, py + hh)), (44, 44, 46, 255), hh * R.S)
        d.text(P((px, py)), lab, font=R.font(max(8, min(15, ph * 0.72)), 'semibold'), fill=(255, 255, 255, 240), anchor='mm')
        n += 1
    return n


def frame(rec, scr, title, sub, o):
    data = json.load(open('%s/v3/idle_%s.json' % (rec, scr)))
    W, H, g = data['W'], data['H'], data['geo']
    cv = R.Canvas(W, H)
    if R._shot is None:
        R._shot = Image.open(R.SHOT).crop((0, 24, 1920, 636))
    R.fill_cover(cv.base, R._shot, 0, 0, W, g['pic'])
    cv.d.rectangle([0, g['pic'] * R.S, W * R.S, H * R.S], fill=(0, 0, 0, 255))
    n = draw_pad(cv, g['pad'], o, W)
    R.draw_cmds(cv, data['cmds'], [])
    cv.d.rectangle([0, 0, W * R.S, 66 * R.S], fill=(0, 0, 0, 200))
    cv.d.text(R.P((W / 2, 30)), '%s  (%d pad controls)' % (title, n), font=R.font(17, 'semibold'), fill=(255, 255, 255, 255), anchor='mm')
    cv.d.text(R.P((W / 2, 52)), sub, font=R.font(11, 'regular'), fill=(235, 235, 245, 220), anchor='mm')
    return cv.base, n


def main():
    rec, out = sys.argv[1], sys.argv[2]
    rows = []
    for scr in ('cover', 'inner'):
        ims = [frame(rec, scr, t, s, o)[0] for t, s, o in STATES]
        sc = 0.5 if scr == 'cover' else 0.36
        ims = [i.resize((int(i.width * sc), int(i.height * sc))) for i in ims]
        rows.append(ims)
    w = max(sum(i.width for i in r) + 12 * len(r) for r in rows)
    h = sum(max(i.height for i in r) for r in rows) + 12
    m = Image.new('RGB', (w, h), (30, 30, 34))
    y = 0
    for r in rows:
        x = 0
        for i in r:
            m.paste(i, (x, y)); x += i.width + 12
        y += max(i.height for i in r) + 12
    m.save(out)
    print('today\'s pad: 22 controls (d-pad 4, face 4, sticks 2, utility 6, readout + discs)')


if __name__ == '__main__':
    main()
