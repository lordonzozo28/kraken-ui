"""Gear Builder mockups (study): seven screens on both Duo screens, both ways up, drawn from the real BLM import.

    ~/Git/xoa-art/.venv/bin/python3 tools/gearbuilder/mockups.py tools/gearbuilder/out/blm_try.json preview/gearbuilder

Screens: sets library, set editor (tags), rule list, rule edit sheet, flow canvas (a node editor: lanes, cards, ports, curves; one spell rule, one family rule),
Try-it (the engine's own answer), the BLM import result. Sizes in points, drawn @2x. The look is iOS's own (grouped
lists, chips, sheets, segmented controls), the way the native pieces would draw it.
"""
import json
import os
import sys

from PIL import Image, ImageDraw, ImageFont

S = 2
FONT = '/System/Library/Fonts/SFNS.ttf'
_f = {}


def font(size, w='regular'):
    k = (size, w)
    if k not in _f:
        f = ImageFont.truetype(FONT, int(size * S))
        f.set_variation_by_name({'regular': 'Regular', 'medium': 'Medium', 'semibold': 'Semibold', 'bold': 'Bold'}[w])
        _f[k] = f
    return _f[k]


BG = (0, 0, 0)
GROUP = (28, 28, 30)
CELL = (44, 44, 46)
CELL2 = (58, 58, 60)
SEP = (56, 56, 58)
LABEL = (255, 255, 255)
LABEL2 = (152, 152, 159)
LABEL3 = (99, 99, 102)
TINT = (10, 132, 255)
GREEN = (48, 209, 88)
ORANGE = (255, 159, 10)
RED = (255, 69, 58)
YELLOW = (255, 214, 10)
PURPLE = (191, 90, 242)
TEAL = (100, 210, 255)
PINK = (255, 55, 95)
INDIGO = (94, 92, 230)
TAG_COL = {'nuke': ORANGE, 'elemental': ORANGE, 'burst': PINK, 'overlay': LABEL2, 'idle': TEAL, 'defense': TEAL,
           'refresh': TEAL, 'engaged': RED, 'tp': RED, 'accuracy': RED, 'ja': YELLOW, 'precast': GREEN,
           'fast cast': GREEN, 'ws': PURPLE, 'magic': PURPLE, 'mp': INDIGO, 'dark': INDIGO, 'enfeebling': INDIGO,
           'healing': GREEN, 'enhancing': GREEN, 'ninjutsu': LABEL2, 'waist': YELLOW, 'weapons': TINT, 'cast': TINT}
SLOT_ORDER = ['Main', 'Sub', 'Range', 'Ammo', 'Head', 'Neck', 'Ear1', 'Ear2', 'Body', 'Hands', 'Ring1', 'Ring2',
              'Back', 'Waist', 'Legs', 'Feet']
MOMENTS = [('idle', 'Idle and engaged'), ('ability', 'Job abilities'), ('precast', 'Precast'), ('midcast', 'Midcast'),
           ('weaponskill', 'Weapon skills')]
RULE_COL = [ORANGE, TINT, PINK, YELLOW, GREEN, PURPLE, TEAL, INDIGO]
# flow canvas colours (the theme sets them)
CANVAS = (16, 16, 18)
DOT = (44, 44, 48)
OUTL = (70, 70, 74)       # card outline
HAIR = (66, 66, 70)       # hairline inside a card
GHOSTL = (80, 80, 86)     # + Add a rule outline
GHOSTF = (58, 58, 62)     # + Add a rule disc
FRAME = (48, 48, 52)      # canvas frame
SEGSEL = (99, 99, 102)    # selected segment
TBASE = (0, 0, 0)         # what a tinted fill mixes into
TAMT = 1.0                # tint strength
INNER = None              # FFXI's dark inner frame line
GOLD = None               # FFXI's set-card colour

# Full UI themes (mockups/theme/THEME_SPEC.md): a full-screen editor is the "panel" case, so each theme gives the
# grouped-list backgrounds plus its own system colours. Dark glass = iOS dark, Light glass = iOS light, FFXI blue =
# navy panels with the double-frame edge and gold accent.
THEMES = {
    'dark': dict(BG=(0, 0, 0), GROUP=(28, 28, 30), CELL=(44, 44, 46), CELL2=(58, 58, 60), SEP=(56, 56, 58),
                 LABEL=(255, 255, 255), LABEL2=(152, 152, 159), LABEL3=(99, 99, 102), TINT=(10, 132, 255),
                 GREEN=(48, 209, 88), ORANGE=(255, 159, 10), RED=(255, 69, 58), YELLOW=(255, 214, 10),
                 PURPLE=(191, 90, 242), TEAL=(100, 210, 255), PINK=(255, 106, 193), INDIGO=(94, 92, 230),
                 CANVAS=(16, 16, 18), DOT=(44, 44, 48), OUTL=(70, 70, 74), HAIR=(66, 66, 70), GHOSTL=(80, 80, 86),
                 GHOSTF=(58, 58, 62), FRAME=(48, 48, 52), SEGSEL=(99, 99, 102), TBASE=(0, 0, 0), TAMT=1.0,
                 INNER=None, GOLD=None),
    'ffxi': dict(BG=(8, 16, 58), GROUP=(22, 40, 116), CELL=(30, 52, 140), CELL2=(46, 72, 168), SEP=(70, 96, 180),
                 LABEL=(244, 246, 255), LABEL2=(176, 192, 236), LABEL3=(128, 146, 200), TINT=(243, 207, 106),
                 GREEN=(98, 224, 138), ORANGE=(255, 176, 74), RED=(255, 106, 92), YELLOW=(243, 207, 106),
                 PURPLE=(201, 155, 255), TEAL=(143, 224, 255), PINK=(255, 143, 208), INDIGO=(127, 176, 255),
                 CANVAS=(12, 24, 78), DOT=(36, 56, 128), OUTL=(140, 164, 230), HAIR=(70, 96, 180),
                 GHOSTL=(110, 136, 210), GHOSTF=(46, 72, 168), FRAME=(140, 164, 230), SEGSEL=(70, 100, 196),
                 TBASE=(12, 24, 78), TAMT=1.0, INNER=(8, 14, 50), GOLD=(243, 207, 106)),
    'light': dict(BG=(242, 242, 247), GROUP=(255, 255, 255), CELL=(255, 255, 255), CELL2=(238, 238, 243),
                  SEP=(216, 216, 222), LABEL=(18, 18, 20), LABEL2=(104, 104, 112), LABEL3=(160, 160, 168),
                  TINT=(0, 122, 255), GREEN=(40, 177, 76), ORANGE=(255, 149, 0), RED=(255, 59, 48),
                  YELLOW=(217, 164, 0), PURPLE=(155, 69, 217), TEAL=(10, 159, 216), PINK=(229, 51, 143),
                  INDIGO=(88, 86, 214), CANVAS=(236, 236, 241), DOT=(206, 206, 214), OUTL=(208, 208, 216),
                  HAIR=(226, 226, 232), GHOSTL=(190, 190, 200), GHOSTF=(226, 226, 232), FRAME=(212, 212, 220),
                  SEGSEL=(255, 255, 255), TBASE=(255, 255, 255), TAMT=0.62, INNER=None, GOLD=None),
}
THEME = 'dark'


def apply_theme(name):
    global THEME, TAG_COL, RULE_COL
    THEME = name
    globals().update(THEMES[name])
    TAG_COL = {'nuke': ORANGE, 'elemental': ORANGE, 'burst': PINK, 'overlay': LABEL2, 'idle': TEAL, 'defense': TEAL,
               'refresh': TEAL, 'engaged': RED, 'tp': RED, 'accuracy': RED, 'ja': YELLOW, 'precast': GREEN,
               'fast cast': GREEN, 'ws': PURPLE, 'magic': PURPLE, 'mp': INDIGO, 'dark': INDIGO,
               'enfeebling': INDIGO, 'healing': GREEN, 'enhancing': GREEN, 'ninjutsu': LABEL2, 'waist': YELLOW,
               'weapons': TINT, 'cast': TINT}
    RULE_COL = [ORANGE, TINT, PINK, YELLOW, GREEN, PURPLE, TEAL, INDIGO]


def mix(a, b, t):
    return tuple(int(round(a[i] + (b[i] - a[i]) * t)) for i in range(3))


def tint(col, a):
    """a fill of col at strength a over the theme's base (dark: col * a, as before)"""
    return mix(TBASE, col, min(1.0, a * TAMT))


def lum(c):
    def ch(v):
        v /= 255
        return v / 12.92 if v <= 0.03928 else ((v + 0.055) / 1.055) ** 2.4
    return 0.2126 * ch(c[0]) + 0.7152 * ch(c[1]) + 0.0722 * ch(c[2])


def contrast(a, b):
    la, lb = sorted((lum(a), lum(b)), reverse=True)
    return (la + 0.05) / (lb + 0.05)


CONTRAST = []   # (where, ratio) for every coloured text drawn through readable()


def readable(col, bg, need=4.5, where=''):
    """col, moved toward the theme's text colour until it reads on bg (orange on light orange in Light glass)"""
    c, t = col, 0.0
    while contrast(c, bg) < need and t < 1:
        t += 0.05
        c = mix(col, LABEL, t)
    CONTRAST.append((where, round(contrast(c, bg), 2)))
    return c


class Cv:
    def __init__(self, W, H):
        self.W, self.H = W, H
        self.im = Image.new('RGB', (W * S, H * S), BG)
        self.d = ImageDraw.Draw(self.im)

    def P(self, x, y):
        return (int(x * S), int(y * S))

    def rect(self, x, y, w, h, fill=None, r=0, outline=None, width=1):
        self.d.rounded_rectangle([self.P(x, y), self.P(x + w, y + h)], radius=int(r * S), fill=fill, outline=outline,
                                 width=int(width * S))

    def text(self, x, y, s, size=15, col=None, w='regular', anchor='la'):
        col = LABEL if col is None else col
        self.d.text(self.P(x, y), s, font=font(size, w), fill=col, anchor=anchor)

    def tw(self, s, size=15, w='regular'):
        return self.d.textlength(s, font=font(size, w)) / S

    def fit(self, s, maxw, size=15, w='regular'):
        if self.tw(s, size, w) <= maxw:
            return s
        while s and self.tw(s + '…', size, w) > maxw:
            s = s[:-1]
        return s + '…'

    def line(self, pts, col=None, width=1):
        col = SEP if col is None else col
        self.d.line([self.P(*p) for p in pts], fill=col, width=max(1, int(width * S)), joint='curve')

    def circle(self, cx, cy, r, fill=None, outline=None, width=1):
        self.d.ellipse([self.P(cx - r, cy - r), self.P(cx + r, cy + r)], fill=fill, outline=outline, width=int(width * S))

    def chip(self, x, y, s, col, size=12, solid=False, h=None):
        h = h or size + 10
        w = self.tw(s, size, 'semibold') + 16
        fill = col if solid else tint(col, 0.22)
        self.rect(x, y, w, h, fill=fill, r=h / 2)
        if solid:
            tc = max([(0, 0, 0), (255, 255, 255)], key=lambda t: contrast(t, fill))
        else:
            tc = readable(col, fill, 4.5, 'chip ' + s)
        self.text(x + w / 2, y + h / 2, s, size, tc, 'semibold', 'mm')
        return w

    def switch(self, x, y, on=True):
        self.rect(x, y, 46, 28, fill=GREEN if on else CELL2, r=14)
        self.circle(x + (32 if on else 14), y + 14, 12, fill=(255, 255, 255))

    def segmented(self, x, y, w, items, sel, h=30):
        self.rect(x, y, w, h, fill=(227, 227, 232) if THEME == 'light' else CELL, r=9)
        n = len(items)
        sw = (w - 4) / n
        for i, s in enumerate(items):
            if i == sel:
                self.rect(x + 2 + i * sw, y + 2, sw, h - 4, fill=SEGSEL, r=7)
            self.text(x + 2 + i * sw + sw / 2, y + h / 2, s, 13, LABEL, 'semibold' if i == sel else 'medium', 'mm')

    def chevron(self, x, y, col=None, s=7):
        col = LABEL3 if col is None else col
        self.line([(x - s * 0.4, y - s * 0.8), (x + s * 0.4, y), (x - s * 0.4, y + s * 0.8)], col, 2)

    def check(self, x, y, col=None, s=9):
        col = GREEN if col is None else col
        self.line([(x - s * 0.5, y), (x - s * 0.1, y + s * 0.45), (x + s * 0.6, y - s * 0.5)], col, 2.2)

    def save(self, path):
        self.im.save(path, optimize=True)


def nav(cv, title, tab, sub=None, back=None):
    """the top bar: back / large title, the job, the four tabs"""
    W = cv.W
    y = 12
    if back:
        cv.chevron(18, y + 14, TINT, 9)
        cv.text(28, y + 14, back, 17, TINT, 'regular', 'lm')
        cv.text(W / 2, y + 14, title, 17, LABEL, 'semibold', 'mm')
        y += 38
    else:
        cv.text(16, y + 2, title, 28 if W < 600 else 30, LABEL, 'bold')
        jw = cv.chip(W - 16 - 62, y + 6, 'BLM', ORANGE, 13, True, 24)
        y += 44
    if sub:
        cv.text(16, y, sub, 13, LABEL2)
        y += 22
    if tab is not None:
        cv.segmented(16, y, W - 32, ['Sets', 'Rules', 'Flow', 'Try it'], tab)
        y += 40
    return y


def set_card(cv, x, y, w, name, s, used):
    h = 96
    cv.rect(x, y, w, h, fill=CELL, r=12)
    cv.text(x + 12, y + 10, cv.fit(name, w - 70, 16, 'semibold'), 16, LABEL, 'semibold')
    n = len(s['items'])
    cv.text(x + w - 12, y + 12, '%d slots' % n, 12, LABEL2, 'regular', 'ra')
    cx = x + 12
    for t in s.get('tags', [])[:3]:
        cw = cv.chip(cx, y + 36, t, TAG_COL.get(t, LABEL2), 11, False, 20)
        cx += cw + 5
        if cx > x + w - 60:
            break
    # the 16 slots as a strip: filled where the set names an item
    gx = x + 12
    for i, sl in enumerate(SLOT_ORDER):
        on = sl in s['items']
        cv.rect(gx + i * ((w - 24) / 16), y + 66, (w - 24) / 16 - 2, 8, fill=(TAG_COL.get((s.get('tags') or ['x'])[0], TINT) if on else CELL2), r=2)
    cv.text(x + 12, y + 80, 'in %d rule%s' % (used, '' if used == 1 else 's'), 11, LABEL3)
    return h


def uses(R, name):
    return [r for r in R['rules'] if name in (r.get('equip') or []) or r.get('weapons') == name]


def screen_sets(cv, R):
    y = nav(cv, 'Gear Builder', 0)
    W = cv.W
    cv.rect(16, y, W - 32, 34, fill=CELL, r=10)
    cv.circle(34, y + 16, 6, outline=LABEL2, width=1.8)
    cv.line([(38.5, y + 20.5), (43, y + 25)], LABEL2, 1.8)
    cv.text(50, y + 17, 'Search sets, items, tags', 16, LABEL2, 'regular', 'lm')
    y += 44
    x = 16
    for i, t in enumerate(['All', 'nuke', 'burst', 'idle', 'engaged', 'ws', 'weapons', 'precast', 'dark', 'ja']):
        if x > W - 60:
            break
        x += cv.chip(x, y, t, TINT if i == 0 else TAG_COL.get(t, LABEL2), 13, i == 0, 26) + 6
    y += 38
    cols = max(1, int((W - 32 + 10) // 210))
    cw = (W - 32 - (cols - 1) * 10) / cols
    order = ['Nuke', 'Burst', 'BurstRelic', 'Occult', 'Spaekona', 'Impact', 'ImpactBurst', 'Obi', 'Orpheus',
             'Precast', 'PrecastImpact', 'PrecastStun', 'Idle', 'RefreshIdle', 'DT', 'Engaged', 'EngagedKraken',
             'EngagedDW', 'WS', 'MagicWS', 'BlackHalo', 'Myrkr', 'Dark', 'Aspir', 'Enfeebling', 'Stun', 'Cure',
             'Enhancing', 'Utsusemi', 'Manafont', 'ManaWall', 'ElementalSeal', 'W_auto', 'W_laev', 'W_kraken']
    sets = R['sets']
    cv.text(16, y, ('%d SETS' % len(sets)), 13, LABEL2, 'regular')
    cv.text(W - 16, y, 'New set  +', 15, TINT, 'semibold', 'ra')
    y += 24
    i = 0
    for name in order:
        if name not in sets:
            continue
        col, row = i % cols, i // cols
        yy = y + row * 106
        if yy + 96 > cv.H - 8:
            break
        set_card(cv, 16 + col * (cw + 10), yy, cw, name, sets[name], len(uses(R, name)))
        i += 1


def item_tile(cv, x, y, w, h, slot, it, col=TINT, src=None):
    cv.rect(x, y, w, h, fill=CELL if it else GROUP, r=10, outline=None if it else CELL2, width=1)
    cv.text(x + 8, y + 7, slot.upper(), 10, col if it else LABEL3, 'semibold')
    if not it:
        cv.text(x + 8, y + 24, 'keeps what’s on', 12, LABEL3)
        return
    if isinstance(it, str):
        name, aug = it, None
    else:
        name, aug = it.get('name') or it.get('Name'), it.get('aug') or it.get('Augment')
    words, lines, cur = name.split(' '), [], ''
    for wd in words:
        t = (cur + ' ' + wd).strip()
        if cv.tw(t, 13, 'semibold') > w - 16 and cur:
            lines.append(cur)
            cur = wd
        else:
            cur = t
    lines.append(cur)
    for k, ln in enumerate(lines[:2]):
        cv.text(x + 8, y + 22 + k * 16, cv.fit(ln, w - 16, 13, 'semibold'), 13, LABEL, 'semibold')
    if aug:
        a = aug if isinstance(aug, str) else ' | '.join(aug)
        cv.rect(x + 6, y + h - 22, w - 12, 16, fill=(60, 40, 90), r=5)
        cv.text(x + 10, y + h - 14, cv.fit(a, w - 22, 10, 'medium'), 10, (220, 190, 255), 'medium', 'lm')
    if src:
        cv.text(x + w - 8, y + 7, src, 10, col, 'semibold', 'ra')


def slot_grid(cv, x, y, w, items, colfn=None, srcfn=None, th=74):
    gw = (w - 3 * 6) / 4
    for i, sl in enumerate(SLOT_ORDER):
        c, r = i % 4, i // 4
        it = items.get(sl)
        col = colfn(sl) if colfn else TINT
        item_tile(cv, x + c * (gw + 6), y + r * (th + 6), gw, th, sl, it, col, srcfn(sl) if srcfn else None)
    return 4 * (th + 6)


def screen_set_editor(cv, R):
    W, H = cv.W, cv.H
    y = nav(cv, 'Nuke', None, back='Sets')
    cv.text(W - 16, 26, 'Try', 17, TINT, 'semibold', 'rm')
    s = R['sets']['Nuke']
    wide = W >= 600 and W > H
    gw = (W * 0.6) if wide else W - 32
    cv.text(16, y, 'TAGS', 13, LABEL2)
    y += 20
    x = 16
    for t in s['tags'] + ['free nuke']:
        x += cv.chip(x, y, t, TAG_COL.get(t, LABEL2), 13, False, 28) + 6
    cv.rect(x, y, 84, 28, outline=TINT, r=14, width=1.2)
    cv.text(x + 42, y + 14, '+ Add tag', 13, TINT, 'semibold', 'mm')
    y += 42
    cv.text(16, y, 'GEAR  ·  13 OF 16 SLOTS', 13, LABEL2)
    cv.text(16 + gw, y, 'Fill from what’s worn', 13, TINT, 'semibold', 'ra')
    y += 20
    th = 74 if H > 700 or wide else 64
    gh = slot_grid(cv, 16, y, gw, s['items'], lambda sl: ORANGE, th=th)
    ux, uy = (16 + gw + 16, y - 40) if wide else (16, y + gh + 10)
    uw = (W - ux - 16)
    cv.text(ux, uy, 'USED BY', 13, LABEL2)
    uy += 20
    rows = uses(R, 'Nuke') + [{'id': 'r22', 'label': 'Enfeebling', 'when': ['midcast'], 'ghost': True}]
    rows = uses(R, 'Nuke')
    cv.rect(ux, uy, uw, 44 * len(rows) + 44, fill=CELL, r=12)
    for k, r in enumerate(rows):
        yy = uy + k * 44
        cv.text(ux + 14, yy + 22, '%s  %s' % (r['id'], r['label']), 15, LABEL, 'regular', 'lm')
        cv.text(ux + uw - 30, yy + 22, 'Midcast · Elemental Magic', 13, LABEL2, 'regular', 'rm')
        cv.chevron(ux + uw - 14, yy + 22)
        cv.line([(ux + 14, yy + 44), (ux + uw, yy + 44)])
    cv.text(ux + 14, uy + 44 * len(rows) + 22, 'Band tile: equip Nuke now', 15, TINT, 'regular', 'lm')
    if wide:
        uy += 44 * len(rows) + 64
        cv.text(ux, uy, 'CHECKS', 13, LABEL2)
        uy += 20
        for k, (ok, s2) in enumerate([(True, 'All 13 items are in your bags'), (True, 'Cape keeps its augment string'),
                                      (True, 'Every item fits BLM'), (True, 'Wicce 5/5: Conserve MP set bonus')]):
            cv.check(ux + 10, uy + 9 + k * 26)
            cv.text(ux + 26, uy + 9 + k * 26, cv.fit(s2, uw - 30, 14), 14, LABEL, 'regular', 'lm')


def cond_text(c):
    k = c['k']
    if k == 'toggle':
        return '%s %s' % (c['key'], 'on' if c.get('is', True) is not False else 'off')
    if k == 'mode':
        return '%s = %s' % (c['key'], c['is'])
    if k == 'mode_tag':
        return '%s is %s' % (c['key'], c['tag'])
    if k == 'buff':
        return '%s up' % c['name']
    if k in ('mpp', 'hpp', 'tp'):
        return '%s %s %s' % ({'mpp': 'MP%', 'hpp': 'HP%', 'tp': 'TP'}[k], c['op'], c['v'])
    if k == 'subjob':
        return 'sub ' + '/'.join(c['any'])
    if k == 'worn':
        return '%s in %s' % (c['item'], 'a hand' if c['slot'] == 'either' else c['slot'])
    if k == 'dist':
        return 'target %s %s' % (c['op'], c['v'])
    if k == 'obi':
        return 'day/weather: ' + c['is']
    if k == 'name':
        return c.get('is') or ', '.join(c.get('any', []))
    if k == 'family':
        return c['is'] + ' family'
    if k == 'skill':
        return c['is']
    if k == 'not':
        return 'not ' + cond_text(c['c'])
    if k == 'any':
        return 'borrow rule' if len(c['c']) == 2 and c['c'][0].get('k') == 'mode' else ' or '.join(cond_text(x) for x in c['c'])
    if k == 'all':
        return ' and '.join(cond_text(x) for x in c['c'])
    return k


def match_text(r):
    m = r.get('match') or []
    if not m:
        return 'anything'
    t = cond_text(m[0])
    if t == 'Elemental Magic and not Impact':
        t = 'Elemental, not Impact'
    return t


def rule_row(cv, x, y, w, r, gi, R):
    h = 58
    cv.rect(x, y, w, h, fill=CELL)
    if r.get('group'):
        cv.rect(x, y + 4, 4, h - 8, fill=RULE_COL[gi % len(RULE_COL)], r=2)
    cv.text(x + 14, y + 10, r['id'][1:], 12, LABEL3, 'semibold')
    cv.text(x + 40, y + 8, cv.fit(r['label'], w - 140, 16, 'semibold'), 16, LABEL, 'semibold')
    cx = x + 40
    cx += cv.chip(cx, y + 31, cv.fit(match_text(r), 150, 11, 'semibold'), TINT, 11, False, 20) + 4
    for c in (r.get('cond') or [])[:2]:
        if cx > x + w - 160:
            break
        cx += cv.chip(cx, y + 31, cv.fit(cond_text(c), 140, 11, 'semibold'), ORANGE, 11, False, 20) + 4
    cv.text(cx + 2, y + 41, '→', 13, LABEL2, 'semibold', 'lm')
    cx += 16
    for s in (r.get('equip') or [])[:2] + ([r['weapons']] if r.get('weapons') else []):
        if cx > x + w - 70:
            break
        cx += cv.chip(cx, y + 31, s, PURPLE if s.startswith('W_') else GREEN, 11, False, 20) + 4
    cv.switch(x + w - 58, y + 15, r.get('off') is not True)
    cv.line([(x + 40, y + h), (x + w, y + h)])
    return h


def screen_rules(cv, R, start='midcast'):
    W, H = cv.W, cv.H
    y = nav(cv, 'Gear Builder', 1)
    intro = ('Read top to bottom: every row that matches puts its sets on, a later one over an earlier one. '
             'A coloured bar marks a group that stops at its first match.')
    ln = ''
    for wd in intro.split(' '):
        if cv.tw(ln + ' ' + wd, 12) > W - 32:
            cv.text(16, y, ln.strip(), 12, LABEL2)
            y += 16
            ln = wd
        else:
            ln += ' ' + wd
    cv.text(16, y, ln.strip(), 12, LABEL2)
    y += 24
    groups = [g['key'] for g in R['groups']]
    order = [m for m, _ in MOMENTS]
    i0 = order.index(start)
    for mk, title in MOMENTS[i0:] + MOMENTS[:i0]:
        rows = [r for r in R['rules'] if mk in r['when'] or (mk == 'idle' and 'engaged' in r['when'] and 'idle' not in r['when'])]
        if mk == 'idle':
            rows = [r for r in R['rules'] if set(r['when']) & {'idle', 'engaged', 'resting'} and len(r['when']) <= 3]
        if y + 60 > H:
            break
        g = next((r.get('group') for r in rows if r.get('group')), None)
        cv.text(16, y + 4, title.upper(), 13, LABEL2)
        if g:
            gl = next(x['label'] for x in R['groups'] if x['key'] == g)
            cv.text(W - 16, y + 4, 'first match: ' + gl, 12, LABEL3, 'regular', 'ra')
        y += 22
        cv.rect(16, y, W - 32, 1, fill=GROUP)
        top = y
        for r in rows:
            if y + 58 > H - 4:
                break
            gi = groups.index(r['group']) if r.get('group') else 0
            y += rule_row(cv, 16, y, W - 32, r, gi, R)
        cv.rect(16, top, W - 32, y - top, outline=None, r=12)
        y += 14
    # the add button
    cv.circle(W - 40, H - 40, 24, fill=TINT)
    cv.line([(W - 40, H - 50), (W - 40, H - 30)], LABEL, 3)
    cv.line([(W - 50, H - 40), (W - 30, H - 40)], LABEL, 3)


def screen_rule_sheet(cv, R):
    W, H = cv.W, cv.H
    screen_rules(cv, R)
    over = Image.new('RGBA', cv.im.size, (0, 0, 0, 150))
    cv.im = Image.alpha_composite(cv.im.convert('RGBA'), over).convert('RGB')
    cv.d = ImageDraw.Draw(cv.im)
    wide = W >= 600
    sx, sw = (W * 0.12, W * 0.76) if wide else (0, W)
    sy = 36 if not wide else 40
    cv.rect(sx, sy, sw, H - sy + 20, fill=GROUP, r=14)
    cv.rect(sx + sw / 2 - 18, sy + 6, 36, 5, fill=CELL2, r=3)
    cv.text(sx + 16, sy + 32, 'Cancel', 17, TINT, 'regular', 'lm')
    cv.text(sx + sw / 2, sy + 32, 'Rule 26', 17, LABEL, 'semibold', 'mm')
    cv.text(sx + sw - 16, sy + 32, 'Done', 17, TINT, 'semibold', 'rm')
    x, w = sx + 16, sw - 32
    y = sy + 60

    def section(title, h):
        nonlocal y
        cv.text(x + 4, y, title, 13, LABEL2)
        y += 20
        cv.rect(x, y, w, h, fill=CELL, r=12)
        top = y
        y += h + 16
        return top

    t = section('NAME', 44)
    cv.text(x + 14, t + 22, 'Burst', 17, LABEL, 'regular', 'lm')
    t = section('WHEN', 44)
    cx = x + 10
    for i, m in enumerate(['Idle', 'Engaged', 'Precast', 'Midcast', 'Ability', 'WS', 'Ranged', 'Pet']):
        if cx > x + w - 50:
            break
        cx += cv.chip(cx, t + 9, m, TINT, 13, m == 'Midcast', 26) + 6
    t = section('MATCH', 88)
    cv.segmented(x + 10, t + 8, w - 20, ['Any', 'Spell', 'Family', 'Skill'], 3)
    cv.text(x + 14, t + 64, 'Elemental Magic', 17, LABEL, 'regular', 'lm')
    cv.text(x + w - 30, t + 64, 'except Impact', 15, LABEL2, 'regular', 'rm')
    cv.chevron(x + w - 14, t + 64)
    t = section('CONDITIONS  ·  ALL MUST HOLD', 88)
    cv.text(x + 14, t + 22, 'Magic Burst', 17, LABEL, 'regular', 'lm')
    cv.text(x + w - 30, t + 22, 'is on', 15, LABEL2, 'regular', 'rm')
    cv.chevron(x + w - 14, t + 22)
    cv.line([(x + 14, t + 44), (x + w, t + 44)])
    cv.text(x + 14, t + 66, '+ Add condition', 17, TINT, 'regular', 'lm')
    t = section('THEN', 132)
    cv.text(x + 14, t + 22, 'Put on', 17, LABEL, 'regular', 'lm')
    cv.chip(x + w - 140, t + 10, 'Burst', GREEN, 13, False, 24)
    cv.text(x + w - 14, t + 22, '+ Set', 15, TINT, 'semibold', 'rm')
    cv.line([(x + 14, t + 44), (x + w, t + 44)])
    cv.text(x + 14, t + 66, 'Weapons for the cast', 17, LABEL, 'regular', 'lm')
    cv.text(x + w - 30, t + 66, 'None', 15, LABEL2, 'regular', 'rm')
    cv.chevron(x + w - 14, t + 66)
    cv.line([(x + 14, t + 88), (x + w, t + 88)])
    cv.text(x + 14, t + 110, 'Cast note', 17, LABEL, 'regular', 'lm')
    cv.text(x + w - 14, t + 110, 'BURST', 15, LABEL2, 'regular', 'rm')
    if y + 64 < H:
        t = section('GROUP', 44)
        cv.text(x + 14, t + 22, 'Burst / Occult', 17, LABEL, 'regular', 'lm')
        cv.text(x + w - 30, t + 22, 'first match only', 15, LABEL2, 'regular', 'rm')
        cv.chevron(x + w - 14, t + 22)
    if y + 50 < H:
        cv.rect(x, y, w, 44, fill=TINT, r=12)
        cv.text(x + w / 2, y + 22, 'Try with Fire VI', 17, LABEL, 'semibold', 'mm')


# ---- flow view: a node editor (cards, ports, smooth curves), top-down lanes --------------------------------------
def lane_col():
    return {'trigger': TINT if THEME != 'ffxi' else GOLD, 'precast': GREEN, 'midcast': ORANGE, 'aftercast': TEAL}


def flow_lanes():
    return [
        ('precast', 'Precast', 'Fast Cast first', [
            {'kind': 'ANY SPELL', 'say': 'Every spell', 'chips': [('Fast Cast 80%', GREEN)], 'sets': ['Precast']},
            {'kind': 'SPELL RULE', 'say': 'The spell is Impact', 'chips': [('keeps Twilight Cloak', BLUE())],
             'sets': ['PrecastImpact'], 'added': True},
        ]),
        ('midcast', 'Midcast', 'first match wins', [
            {'kind': 'SPELL RULE', 'say': 'The spell is Impact', 'chips': [('Twilight Cloak stays on', BLUE())],
             'sets': ['Impact'], 'cond': ('Magic Burst on', 'ImpactBurst'), 'added': True},
            {'kind': 'FAMILY RULE', 'say': 'The spell is in the Aspir family',
             'chips': [('Aspir', BLUE()), ('Aspir II', BLUE()), ('Aspir III', BLUE())], 'sets': ['Dark', 'Aspir'],
             'added': True},
            {'kind': 'BY SKILL', 'say': 'Any other spell, by its skill',
             'rows': [('Elemental', 'Nuke'), ('Dark', 'Dark'), ('Healing', 'Cure'), ('Enhancing', 'Enhancing'),
                      ('Enfeebling', 'Enfeebling')]},
        ]),
        ('aftercast', 'Aftercast', 'back to idle', [
            {'kind': 'ANY SPELL', 'say': 'Every spell', 'chips': [], 'sets': ['Idle'],
             'cond': ('MP under 51%', 'RefreshIdle')},
        ]),
    ]


def BLUE():
    """spell-name chips are blue in every theme (FFXI's accent is gold, its blue is the pastel)"""
    return (127, 176, 255) if THEME == 'ffxi' else TINT


CHAIN_LABEL = {'precast': 'you press cast', 'midcast': 'while it casts', 'aftercast': 'when it lands'}
RW, SETW, SGAP, IND, STW = 182, 104, 78, 44, 134    # rule width, set width, rule-to-set gap, rule indent, stage width


def wrap(cv, s, maxw, size, w):
    out, ln = [], ''
    for word in s.split():
        t = (ln + ' ' + word).strip()
        if cv.tw(t, size, w) > maxw and ln:
            out.append(ln)
            ln = word
        else:
            ln = t
    return out + [ln]


def bez(p0, d0, p3, d3, k0=None, k3=None):
    dist = ((p3[0] - p0[0]) ** 2 + (p3[1] - p0[1]) ** 2) ** 0.5
    k0 = k0 if k0 is not None else max(24, dist * 0.42)
    k3 = k3 if k3 is not None else max(24, dist * 0.42)
    p1 = (p0[0] + d0[0] * k0, p0[1] + d0[1] * k0)
    p2 = (p3[0] - d3[0] * k3, p3[1] - d3[1] * k3)
    pts = []
    for i in range(41):
        t = i / 40
        a, b, c, d = (1 - t) ** 3, 3 * (1 - t) ** 2 * t, 3 * (1 - t) * t * t, t ** 3
        pts.append((a * p0[0] + b * p1[0] + c * p2[0] + d * p3[0], a * p0[1] + b * p1[1] + c * p2[1] + d * p3[1]))
    return pts


def flow_layout(cv, land):
    """world layout: cards {id,kind,x,y,w,h,...}, edges {pts,col,label,lab_at}; positions in points"""
    cards, edges = [], []

    def card(**k):
        cards.append(k)
        return k

    def rule_card(x, y, r, col):
        lines = wrap(cv, r['say'], RW - 24, 13, 'semibold')
        h = 30 + 18 * len(lines)
        chip_rows = []
        if r.get('chips'):
            cx, row = 0, []
            for s, c in r['chips']:
                cw = cv.tw(s, 11, 'semibold') + 16
                if cx + cw > RW - 24 and row:
                    chip_rows.append(row)
                    cx, row = 0, []
                row.append((s, c, cx))
                cx += cw + 4
            chip_rows.append(row)
        h += 26 * len(chip_rows)
        rows = r.get('rows') or []
        h += 24 * len(rows)
        if r.get('cond'):
            h += 28
        h += 8
        c = card(id=r['say'] + r['kind'], kind='rule', x=x, y=y, w=RW, h=h, col=col, r=r, lines=lines,
                 chip_rows=chip_rows)
        outs = []   # (port y, set names, label)
        yy = y + 30 + 18 * len(lines) + 26 * len(chip_rows)
        if r.get('sets'):
            outs.append((y + 19, r['sets'], None))
        for i, (sk, st) in enumerate(rows):
            outs.append((yy + 24 * i + 12, [st], None))
        yy += 24 * len(rows)
        if r.get('cond'):
            c['cond_y'] = yy + 2
            outs.append((yy + 14, [r['cond'][1]], 'on top'))
        return c, outs

    def lane(key, title, sub, rules, ox, oy):
        col = lane_col()[key]
        st = card(id=key, kind='stage', x=ox, y=oy, w=STW, h=44, col=col, title=title, sub=sub, side=land)
        port = (ox + 18, oy + 44)
        y = oy + 44 + 18
        set_bottom = oy + 44 + 8
        sx = ox + IND + RW + SGAP
        for r in rules:
            rc, outs = rule_card(ox + IND, y, r, col)
            edges.append(dict(pts=bez(port, (0, 1), (rc['x'], rc['y'] + 19), (1, 0), min(60, (rc['y'] + 19 - port[1]) * 0.7), 18),
                              col=col))
            for py, names, lab in outs:
                n = len(names)
                for i, nm in enumerate(names):
                    want = py - 15 + (i - (n - 1) / 2) * 36
                    sy = max(want, set_bottom + 6)
                    sc = card(id=nm + str(len(cards)), kind='set', x=sx, y=sy, w=SETW, h=30, col=col, name=nm)
                    set_bottom = sy + 30
                    edges.append(dict(pts=bez((rc['x'] + RW, py), (1, 0), (sx, sy + 15), (1, 0)), col=col,
                                      label=lab, lab_at=0.5, dim=lab is not None))
            y = max(y + rc['h'] + 14, rc['y'] + rc['h'] + 14)
        # the ghost: + Add rule on its own curve
        gy = max(y, set_bottom + 10)
        g = card(id='ghost' + key, kind='ghost', x=ox + IND, y=gy, w=118, h=28, col=col)
        edges.append(dict(pts=bez(port, (0, 1), (g['x'], gy + 14), (1, 0), min(60, (gy + 14 - port[1]) * 0.7), 18),
                          col=GHOSTL))
        return st, gy + 28

    LX = 40 if land else 64
    trig = card(id='trigger', kind='trigger', x=LX, y=20, w=208, h=52, col=lane_col()['trigger'])
    prev, prev_port = trig, (LX + 18, 72)
    if not land:
        y = 72 + 46
        for key, title, sub, rules in flow_lanes():
            st, bottom = lane(key, title, sub, rules, LX, y)
            if prev is trig:
                a, b = prev_port, (st['x'] + 18, st['y'])
                edges.append(dict(pts=bez(a, (0, 1), b, (0, 1)), col=lane_col()[key], label=CHAIN_LABEL[key],
                                  lab_pt=(a[0], 72 + (b[1] - 72) / 2), chain=True))
            else:
                a, b = (prev['x'], prev['y'] + 30), (st['x'], st['y'] + 14)
                pts = bez(a, (-1, 0), b, (1, 0), 34, 34)
                lx = min(p[0] for p in pts)
                edges.append(dict(pts=pts, col=lane_col()[key], label=CHAIN_LABEL[key],
                                  lab_pt=(lx, prev_gap_top + (st['y'] - prev_gap_top) / 2), chain=True))
            prev, prev_port, prev_gap_top = st, (st['x'] + 18, st['y'] + 44), bottom
            y = bottom + 48
        ww = LX + IND + RW + SGAP + SETW + 24
        wh = y - 48 + 20
    else:
        colw = IND + RW + SGAP + SETW
        y0 = 72 + 46
        for i, (key, title, sub, rules) in enumerate(flow_lanes()):
            ox = 40 + i * (colw + 40)
            st, bottom = lane(key, title, sub, rules, ox, y0)
            if prev is trig:
                a, b = (58, 72), (st['x'] + 18, st['y'])
                edges.append(dict(pts=bez(a, (0, 1), b, (0, 1)), col=lane_col()[key], label=CHAIN_LABEL[key],
                                  lab_pt=(58, 72 + 23), chain=True))
            else:
                a, b = (prev['x'] + STW, prev['y'] + 22), (st['x'], st['y'] + 22)
                edges.append(dict(pts=bez(a, (1, 0), b, (1, 0)), col=lane_col()[key], label=CHAIN_LABEL[key],
                                  lab_at=0.5, chain=True))
            prev = st
        ww = 40 + 3 * colw + 2 * 40 + 24
        wh = max(c['y'] + c['h'] for c in cards) + 24
    return cards, edges, ww, wh


def pill_rect(cv, e):
    if 'lab_pt' in e:
        x, y = e['lab_pt']
    else:
        x, y = e['pts'][int(round(e['lab_at'] * 40))]
    w = cv.tw(e['label'], 11, 'semibold') + 16
    return (x - w / 2, y - 10, w, 20)


def overlaps(a, b, m=0):
    return a[0] < b[0] + b[2] + m and b[0] < a[0] + a[2] + m and a[1] < b[1] + b[3] + m and b[1] < a[1] + a[3] + m


def flow_check(cv, cards, edges, chrome):
    """layout assertion: no card overlaps another card or a label pill; no two pills overlap; chrome boxes apart"""
    bad = []
    R = [(c['id'], (c['x'], c['y'], c['w'], c['h'])) for c in cards]
    P = [(e['label'], pill_rect(cv, e)) for e in edges if e.get('label')]
    for i in range(len(R)):
        for j in range(i + 1, len(R)):
            if overlaps(R[i][1], R[j][1], 4):
                bad.append('card %s / card %s' % (R[i][0], R[j][0]))
        for n, p in P:
            if overlaps(R[i][1], p, 2):
                bad.append('card %s / label %s' % (R[i][0], n))
    for i in range(len(P)):
        for j in range(i + 1, len(P)):
            if overlaps(P[i][1], P[j][1], 2):
                bad.append('label %s / label %s' % (P[i][0], P[j][0]))
    for i in range(len(chrome)):
        for j in range(i + 1, len(chrome)):
            if overlaps(chrome[i][1], chrome[j][1]):
                bad.append('%s / %s' % (chrome[i][0], chrome[j][0]))
    return bad


FLOW_PROBLEMS = []


def stage_fill(col, a):
    """a stage / trigger card's fill: its lane colour, faint; on FFXI blue a plain lighter panel (orange on navy is mud)"""
    return CELL2 if THEME == 'ffxi' else tint(col, a)


def box(cv, x, y, w, h, fill, r, outline, width):
    """a card: fill and edge; FFXI blue adds its dark inner line (the classic double-frame window)"""
    cv.rect(x, y, w, h, fill=fill, r=r, outline=outline, width=width)
    if INNER:
        cv.rect(x + width + 0.5, y + width + 0.5, w - 2 * width - 1, h - 2 * width - 1, r=max(2, r - width - 0.5),
                outline=INNER, width=1)


def draw_world(cv, cards, edges):
    for gx in range(0, int(cv.W), 20):
        for gy in range(0, int(cv.H), 20):
            cv.circle(gx + 10, gy + 10, 0.9, fill=DOT)
    for e in edges:   # curves under the cards
        col = e['col']
        if e.get('dim'):
            col = mix(CANVAS, col, 0.7)
        cv.line(e['pts'], col, 2.4 if e.get('chain') else 2)
    for c in cards:
        x, y, w, h, col = c['x'], c['y'], c['w'], c['h'], c['col']
        k = c['kind']
        if k == 'trigger':
            box(cv, x, y, w, h, stage_fill(col, 0.2), 14, col, 1.5)
            cv.text(x + 14, y + 10, 'WHEN', 10, readable(col, stage_fill(col, 0.2), 4.5, 'WHEN'), 'bold')
            cv.text(x + 14, y + 24, 'You cast any spell', 15, LABEL, 'semibold')
            cv.chip(x + w - 62, y + 9, 'mage', col, 10, False, 18)
            cv.circle(x + 18, y + h, 4.5, fill=col, outline=CANVAS, width=2)
        elif k == 'stage':
            box(cv, x, y, w, h, stage_fill(col, 0.28), 12, col, 1.5)
            cv.text(x + 30, y + 8, c['title'], 15, LABEL, 'bold')
            cv.text(x + 30, y + 27, cv.fit(c['sub'], w - 36, 10), 10, readable(LABEL2, stage_fill(col, 0.28), 4.5, 'stage sub'))
            cv.circle(x + 16, y + 16, 5, fill=col)
            ports = [(x + 18, y + h)]                       # out: to its rules
            if c['id'] == 'precast':
                ports.append((x + 18, y))                   # in: from the trigger
            elif c.get('side'):
                ports.append((x, y + 22))                   # in: from the stage on its left
            else:
                ports.append((x, y + 14))                   # in: from the stage above
            if c.get('side') and c['id'] != 'aftercast':
                ports.append((x + w, y + 22))               # out: to the next stage
            elif not c.get('side') and c['id'] != 'aftercast':
                ports.append((x, y + 30))
            for px, py in ports:
                cv.circle(px, py, 4.5, fill=col, outline=CANVAS, width=2)
        elif k == 'rule':
            r = c['r']
            box(cv, x, y, w, h, CELL, 12, OUTL, 1)
            cv.rect(x, y + 10, 3, 18, fill=col, r=1.5)
            cv.text(x + 12, y + 9, r['kind'], 10, LABEL2, 'bold')
            if r.get('added'):
                cv.chip(x + w - 54, y + 7, 'added', PINK, 9, False, 16)
            yy = y + 26
            for ln in c['lines']:
                cv.text(x + 12, yy, ln, 13, LABEL, 'semibold')
                yy += 18
            yy += 4
            for row in c['chip_rows']:
                for s, cc, cx in row:
                    cv.chip(x + 12 + cx, yy, s, cc, 11, False, 20)
                yy += 26
            for sk, st in r.get('rows') or []:
                cv.rect(x + 10, yy, w - 20, 21, fill=CELL2, r=6)
                cv.text(x + 18, yy + 10.5, sk, 12, LABEL, 'medium', 'lm')
                cv.text(x + w - 16, yy + 10.5, '→', 12, LABEL2, 'semibold', 'rm')
                cv.circle(x + w, yy + 10.5, 4, fill=col, outline=CANVAS, width=2)
                yy += 24
            if r.get('cond'):
                cv.line([(x + 10, c['cond_y'] - 2), (x + w - 10, c['cond_y'] - 2)], HAIR, 1)
                cv.text(x + 12, c['cond_y'] + 12, 'and if', 11, LABEL2, 'regular', 'lm')
                cv.chip(x + 50, c['cond_y'] + 2, r['cond'][0], ORANGE, 11, False, 20)
                cv.circle(x + w, c['cond_y'] + 12, 4, fill=ORANGE, outline=CANVAS, width=2)
            cv.circle(x, y + 19, 4.5, fill=col, outline=CANVAS, width=2)
            if r.get('sets'):
                cv.circle(x + w, y + 19, 4.5, fill=col, outline=CANVAS, width=2)
        elif k == 'set':
            box(cv, x, y, w, h, tint(GREEN, 0.2), 15, GREEN, 1.2)
            cv.text(x + 14, y + h / 2, cv.fit(c['name'], w - 22, 12, 'semibold'), 12, LABEL, 'semibold', 'lm')
            cv.circle(x, y + h / 2, 4, fill=GREEN, outline=CANVAS, width=2)
        elif k == 'ghost':
            cv.rect(x, y, w, h, fill=CANVAS, r=14, outline=GHOSTL, width=1.2)
            cv.circle(x + 15, y + h / 2, 8, fill=GHOSTF)
            cv.text(x + 15, y + h / 2, '+', 13, LABEL, 'bold', 'mm')
            cv.text(x + 30, y + h / 2, 'Add a rule', 12, LABEL2, 'medium', 'lm')
    for e in edges:   # labels last, each on a pill
        if e.get('label'):
            px, py, pw, ph = pill_rect(cv, e)
            col = e['col']
            cv.rect(px, py, pw, ph, fill=CANVAS, r=10, outline=mix(CANVAS, col, 0.6), width=1)
            cv.text(px + pw / 2, py + ph / 2, e['label'], 11, readable(col, CANVAS, 4.5, 'pill ' + e['label']), 'semibold', 'mm')


def screen_flow(cv, R, tag=''):
    """the mage workflow as a node editor: any spell, Precast / Midcast / Aftercast lanes top to bottom, one spell
    rule (Impact) and one family rule (Aspir) added; smooth curves port to port; pan, pinch, fit, mini-map"""
    W, H = cv.W, cv.H
    land = W > H
    big = min(W, H) > 600
    y0 = nav(cv, 'Gear Builder', 2)
    tmp = Cv(10, 10)
    cards, edges, ww, wh = flow_layout(tmp, land)
    # chrome: toolbar, canvas, caption, tray, mini-map
    tb = (16, y0 - 4, W - 32, 30)
    mmh = 64 if land else 76
    mmw = max(48, min(150, mmh * ww / wh))
    bot = H - 12
    mm = (W - 16 - mmw, bot - mmh, mmw, mmh)
    tray = (16, bot - 52, W - 32 - mmw - 10, 52)
    cap = (16, tray[1] - 24, W - 32 - mmw - 10, 18)
    can = (8, tb[1] + tb[3] + 6, W - 16, min(cap[1], mm[1]) - 8 - (tb[1] + tb[3] + 6))
    # zoom: the inner screen fits it all; the cover keeps it readable and pans to Midcast
    fitz = min(can[2] / ww, can[3] / wh)
    z = min(1.0, fitz) if big else max(fitz, 0.76 if land else min(1.0, can[2] / ww))
    z = min(z, 1.0)
    vw, vh = can[2] / z, can[3] / z
    if vw >= ww:
        ox = -(vw - ww) / 2
    else:
        mid = [c for c in cards if c['id'] == 'midcast'][0]
        ox = min(max(0, mid['x'] - 30 if land else 0), ww - vw)
    if vh >= wh:
        oy = -(vh - wh) / 2
    else:
        mid = [c for c in cards if c['id'] == 'midcast'][0]
        oy = min(max(0, mid['y'] - (44 if not land else 24)), wh - vh)
    world = Cv(int(ww), int(wh))
    world.im.paste(CANVAS, [0, 0, world.im.width, world.im.height])
    draw_world(world, cards, edges)
    # the canvas
    cv.rect(*can[:2], can[2], can[3], fill=CANVAS, r=14)
    big_im = Image.new('RGB', (int(vw * S), int(vh * S)), CANVAS)
    big_im.paste(world.im, (int(-ox * S), int(-oy * S)))
    view = big_im.resize((int(can[2] * S), int(can[3] * S)), Image.LANCZOS)
    mask = Image.new('L', view.size, 0)
    ImageDraw.Draw(mask).rounded_rectangle([0, 0, view.size[0] - 1, view.size[1] - 1], radius=int(14 * S), fill=255)
    cv.im.paste(view, cv.P(can[0], can[1]), mask)
    cv.rect(can[0], can[1], can[2], can[3], r=14, outline=FRAME, width=1)
    # toolbar
    cv.text(tb[0], tb[1] + 15, 'Mage', 15, LABEL, 'bold', 'lm')
    cv.text(tb[0] + cv.tw('Mage', 15, 'bold') + 8, tb[1] + 15, 'any spell · 3 stages · 9 rules', 13, LABEL2, 'regular', 'lm')
    bx = tb[0] + tb[2]
    for s, wd in (('Fit', 44), ('%d%%' % round(z * 100), 54), ('+', 30), ('−', 30)):
        bx -= wd
        cv.rect(bx, tb[1] + 2, wd, 26, fill=CELL, r=13)
        cv.text(bx + wd / 2, tb[1] + 15, s, 13 if len(s) > 1 else 16, TINT if s == 'Fit' else LABEL, 'semibold', 'mm')
        bx -= 6
    # caption
    cv.text(cap[0], cap[1] + 9, cv.fit('Drag a set onto a card · + adds a rule · pinch to zoom · same rules as the list',
                                       cap[2], 11), 11, LABEL2, 'regular', 'lm')
    # tray of sets
    cv.rect(*tray[:2], tray[2], tray[3], fill=GROUP, r=12)
    cv.text(tray[0] + 12, tray[1] + 11, 'SETS', 10, LABEL2, 'bold', 'lm')
    cv.text(tray[0] + 46, tray[1] + 11, 'drag onto a card', 10, LABEL3, 'regular', 'lm')
    cx = tray[0] + 10
    for nm in ['Burst', 'Occult', 'Obi', 'Orpheus', 'Spaekona', 'Stun', 'Utsusemi', 'DT', 'Engaged', 'ManaWall']:
        w = cv.tw(nm, 11, 'semibold') + 18
        if cx + w > tray[0] + tray[2] - 8:
            cv.text(tray[0] + tray[2] - 12, tray[1] + 35, '…', 13, LABEL2, 'bold', 'rm')
            break
        cv.rect(cx, tray[1] + 24, w, 22, fill=tint(GREEN, 0.2), r=11, outline=GREEN, width=1)
        cv.text(cx + w / 2, tray[1] + 35, nm, 11, LABEL, 'semibold', 'mm')
        cx += w + 5
    # mini-map with the view box
    mini = world.im.resize((int(mm[2] * S), int(mm[3] * S)), Image.LANCZOS)
    cv.im.paste(mini, cv.P(mm[0], mm[1]))
    cv.rect(mm[0], mm[1], mm[2], mm[3], r=4, outline=OUTL, width=1)
    sx, sy = mm[2] / ww, mm[3] / wh
    vx0, vy0 = max(0, ox) * sx, max(0, oy) * sy
    vx1, vy1 = min(ww, ox + vw) * sx, min(wh, oy + vh) * sy
    cv.rect(mm[0] + vx0, mm[1] + vy0, vx1 - vx0, vy1 - vy0, r=3, outline=TINT, width=1.5)
    chrome = [('toolbar', tb), ('canvas', can), ('caption', cap), ('tray', tray), ('mini-map', mm)]
    probs = flow_check(cv, cards, edges, chrome)
    if can[3] < 120:
        probs.append('canvas too short')
    FLOW_PROBLEMS.extend('%dx%d: %s' % (W, H, p) for p in probs)


def screen_try(cv, R, T):
    W, H = cv.W, cv.H
    y = nav(cv, 'Gear Builder', 3)
    wide = W > H and W >= 600
    lw = W * 0.42 if wide else W - 32
    x = 16
    cv.text(x, y, 'TRY', 13, LABEL2)
    y += 20
    rows = [('Action', 'Fire VI', 'Elemental · Fire'), ('Moment', 'Midcast', ''), ('Weapons', 'Auto', ''),
            ('Magic Burst', 'On', ''), ('Day / weather', 'Firesday / clear', 'one match'), ('Target', '2.0 yalms', '')]
    if not wide and H < 800:
        rows = rows[:1] + rows[3:5] + rows[5:]
    cv.rect(x, y, lw, 40 * len(rows), fill=CELL, r=12)
    for k, (a, b, c) in enumerate(rows):
        yy = y + k * 40
        cv.text(x + 14, yy + 20, a, 15, LABEL, 'regular', 'lm')
        cv.text(x + lw - 28, yy + 20, b, 15, LABEL2 if a != 'Magic Burst' else GREEN, 'regular', 'rm')
        cv.chevron(x + lw - 14, yy + 20)
        if k:
            cv.line([(x + 14, yy), (x + lw, yy)])
    y += 40 * len(rows) + 16
    rules = {r['id']: r for r in R['rules']}
    fired = T['fired']
    colmap = {rid: RULE_COL[i % len(RULE_COL)] for i, rid in enumerate(fired)}
    cv.text(x, y, 'RULES THAT FIRED, IN ORDER', 13, LABEL2)
    y += 20
    skipped = ['r25', 'r29', 'r31', 'r37']
    n = len(fired) + len(skipped)
    cv.rect(x, y, lw, 34 * n, fill=CELL, r=12)
    for k, rid in enumerate(fired + skipped):
        yy = y + k * 34
        on = rid in fired
        if on:
            cv.circle(x + 18, yy + 17, 6, fill=colmap[rid])
        else:
            cv.circle(x + 18, yy + 17, 6, outline=LABEL3, width=1.5)
        r = rules[rid]
        cv.text(x + 34, yy + 17, '%s  %s' % (rid, r['label']), 14, LABEL if on else LABEL3, 'semibold' if on else 'regular', 'lm')
        why = {'r25': 'Relic burst off', 'r29': 'weather is clear', 'r31': 'group done (Orpheus)', 'r37': 'Mana Wall down'}.get(rid)
        if why:
            cv.text(x + lw - 12, yy + 17, why, 12, LABEL3, 'regular', 'rm')
        else:
            n_sl = sum(1 for v in T['source'].values() if v == rid)
            cv.text(x + lw - 12, yy + 17, '%d slot%s' % (n_sl, '' if n_sl == 1 else 's'), 12, LABEL2, 'regular', 'rm')
        if k:
            cv.line([(x + 34, yy), (x + lw, yy)])
    y += 34 * n + 16
    gx, gy = (16 + lw + 16, nav_y(cv)) if wide else (16, y)
    gw = (W - gx - 16)
    cv.text(gx, gy, 'WHAT YOU WEAR  ·  COLOURED BY THE RULE THAT PUT IT ON', 13, LABEL2)
    gy += 20
    th = 74 if (wide or H > 900) else 58
    if gy + 4 * (th + 6) > H:
        th = max(44, int((H - gy - 8) / 4 - 6))
    slot_grid(cv, gx, gy, gw, T['worn'], lambda sl: colmap.get(T['source'].get(sl), LABEL2),
              lambda sl: T['source'].get(sl), th=th)


def nav_y(cv):
    return 12 + 44 + 40


def screen_import(cv, R):
    W, H = cv.W, cv.H
    y = nav(cv, 'Import BLM.lua', None, back='Gear Builder')
    wide = W > H and W >= 600
    lw = W * 0.5 - 24 if wide else W - 32
    x = 16
    cv.rect(x, y, lw, 74, fill=CELL, r=12)
    stats = [('44', 'sets'), ('37', 'rules'), ('6', 'toggles'), ('10', 'weapons')]
    sw = lw / 4
    for k, (a, b) in enumerate(stats):
        cv.text(x + sw * k + sw / 2, y + 30, a, 26, LABEL, 'bold', 'mm')
        cv.text(x + sw * k + sw / 2, y + 56, b, 12, LABEL2, 'regular', 'mm')
    y += 90
    cv.text(x, y, 'CHECKED', 13, LABEL2)
    y += 20
    checks = [
        'All 200 item uses found in the 3 Dec item export',
        'Five Taranus’s Capes keep their augment string',
        'Shneddick Ring written by name (one copy, no augment)',
        'Same gear as BLM.lua: 691,200 of 691,200 steps',
        '12,800 test runs: weapons x toggles x day x Mana Wall',
        'A bad or missing file runs BLM.lua (5 of 5 cases)',
    ]
    cv.rect(x, y, lw, 34 * len(checks), fill=CELL, r=12)
    for k, s in enumerate(checks):
        yy = y + k * 34
        cv.check(x + 18, yy + 17)
        cv.text(x + 34, yy + 17, cv.fit(s, lw - 44, 14), 14, LABEL, 'regular', 'lm')
        if k:
            cv.line([(x + 34, yy), (x + lw, yy)])
    y += 34 * len(checks) + 16
    cv.text(x, y, 'NOT CARRIED OVER (ON PURPOSE)', 13, LABEL2)
    y += 20
    left = ['Use-item guard: built into the engine for every job', 'Phone sets file: sets are edited here instead',
            'Chat notes: each rule’s note (Notify toggle kept)']
    cv.rect(x, y, lw, 34 * len(left), fill=CELL, r=12)
    for k, s in enumerate(left):
        yy = y + k * 34
        cv.circle(x + 18, yy + 17, 3, fill=LABEL2)
        cv.text(x + 34, yy + 17, cv.fit(s, lw - 44, 14), 14, LABEL2, 'regular', 'lm')
    y += 34 * len(left) + 16
    cv.text(x, y, 'BLM RUNS', 13, LABEL2)
    y += 20
    cv.segmented(x, y, lw, ['Existing profile', 'Builder'], 0, 34)
    y += 42
    cv.text(x, y, cv.fit('The existing profile stays the default. A file that fails a check runs it too.', lw, 12), 12, LABEL2)
    y += 26
    # every job's share
    jx, jy = (W / 2 + 8, nav(cv, '', None, back=None) - 44 + 30) if wide else (16, y)
    if wide:
        jy = 50
    jw = W - jx - 16
    if jy + 60 > H:
        return
    cv.text(jx, jy, 'EVERY JOB  ·  SETS / RULES', 13, LABEL2)
    jy += 20
    jobs = [('BLM', 200, 200, 'worked'), ('BRD', 125, 125, 'hand'), ('BST', 147, 147, 'hand'), ('DNC', 144, 194, 'mote'),
            ('DRG', 79, 79, 'hand'), ('DRK', 193, 193, 'mote'), ('GEO', 252, 252, 'mote'), ('MNK', 149, 149, 'hand'),
            ('NIN', 149, 149, 'hand'), ('PLD', 61, 61, 'mote'), ('PUP', 203, 203, 'hand'), ('RDM', 204, 204, 'hand'),
            ('RNG', 237, 245, 'mote'), ('SAM', 51, 51, 'mote'), ('SCH', 347, 347, 'mote'), ('SMN', 212, 216, 'mote'),
            ('THF', 76, 76, 'hand'), ('WAR', 95, 95, 'hand'), ('WHM', 199, 299, 'mote')]
    rh = 24 if (H - jy) / len(jobs) >= 24 else max(16, (H - jy - 8) / len(jobs))
    cv.rect(jx, jy, jw, rh * len(jobs) + 8, fill=CELL, r=12)
    for k, (j, a, b, kind) in enumerate(jobs):
        yy = jy + 4 + k * rh
        if yy + rh > H:
            break
        cv.text(jx + 12, yy + rh / 2, j, 12, LABEL, 'semibold', 'lm')
        bx, bw = jx + 52, jw * 0.42
        cv.rect(bx, yy + rh / 2 - 4, bw, 8, fill=CELL2, r=4)
        cv.rect(bx, yy + rh / 2 - 4, bw * a / b, 8, fill=GREEN if a == b else ORANGE, r=4)
        cv.text(bx + bw + 8, yy + rh / 2, '%d%%' % round(100 * a / b), 11, LABEL2, 'regular', 'lm')
        lab = {'worked': 'rules checked', 'mote': 'rules by table', 'hand': 'rules by hand'}[kind]
        cv.text(jx + jw - 12, yy + rh / 2, lab, 11, GREEN if kind == 'worked' else (TINT if kind == 'mote' else LABEL2), 'regular', 'rm')


SIZES = {'cover': (466, 678), 'inner': (669, 951)}


def main():
    src, out = sys.argv[1], sys.argv[2]
    os.makedirs(out, exist_ok=True)
    D = json.load(open(src))
    R = D['rules']
    apply_theme('dark')
    screens = [('1_sets', lambda cv: screen_sets(cv, R)), ('2_set_editor', lambda cv: screen_set_editor(cv, R)),
               ('3_rules', lambda cv: screen_rules(cv, R)), ('4_rule_sheet', lambda cv: screen_rule_sheet(cv, R)),
               ('5_flow', lambda cv: screen_flow(cv, R)), ('6_try_it', lambda cv: screen_try(cv, R, D['tries'][0])),
               ('7_blm_import', lambda cv: screen_import(cv, R))]
    n = 0
    for name, fn in screens:
        for scr, (w, h) in SIZES.items():
            for land in (False, True):
                W, H = (h, w) if land else (w, h)
                cv = Cv(W, H)
                fn(cv)
                cv.save(os.path.join(out, '%s_%s%s.png' % (name, scr, '_land' if land else '')))
                n += 1
    # the flow canvas in the other two Full UI themes (dark glass is the set above)
    for th in ('ffxi', 'light'):
        apply_theme(th)
        for scr, (w, h) in SIZES.items():
            for land in (False, True):
                W, H = (h, w) if land else (w, h)
                cv = Cv(W, H)
                screen_flow(cv, R)
                cv.save(os.path.join(out, '5_flow_%s_%s%s.png' % (th, scr, '_land' if land else '')))
                n += 1
    apply_theme('dark')
    print('%d mockups in %s' % (n, out))
    low = sorted({(w, r) for w, r in CONTRAST if r < 4.5}, key=lambda t: t[1])
    if low:
        print('CONTRAST under 4.5:1:\n  ' + '\n  '.join('%s %.2f' % t for t in low))
        sys.exit(1)
    print('contrast: every coloured label 4.5:1 or better (%d checked)' % len(CONTRAST))
    if FLOW_PROBLEMS:
        print('FLOW LAYOUT FAILED:\n  ' + '\n  '.join(FLOW_PROBLEMS))
        sys.exit(1)
    print('flow layout: no card overlaps a card, caption or label (4 views)')


if __name__ == '__main__':
    main()
