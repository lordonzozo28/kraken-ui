"""render_v15.py (from render_v14): round 16's previews (preview/v15): the drawer model's first-run tips (the
invisible sticks, the capsule, the band, the pages, the way out) and the banner when the game does not open a
window a menu tile asked for. Every state on the four geometries, a contact sheet per theme, a storyboard per
geometry (the first minute of a new player).
Usage: PADRENDER=<padrender binary> FULLUI_S=2 python3 render_v15.py <rec_dir> <out_dir>. Preview tooling only."""
import os, sys
from PIL import Image, ImageDraw
import render
import render_v10 as R10
import render_v12 as R12
R10.ROUND = 'round 16'

SCREENS = R10.SCREENS
BACKDROPS = R10.BACKDROPS
THEMES = {
    'coach': ['coach_drawer_1', 'coach_drawer_2', 'coach_drawer_3', 'coach_drawer_4', 'coach_drawer_5'],
    'menu': ['menu_failed'],
}
STORY = [
    ('1  Start: Full UI off', None, 'Full UI is off at every start.\nThe app draws exactly what it always has.\n\n'
     'Upright: hold "..." on the utility row\n(a third of a second), then Full UI.\nTurned: Utility, then Full UI.\nOr type /fullui on.'),
    ('2  The sticks: left moves, right looks', 'coach_drawer_1', None),
    ('3  The capsule', 'coach_drawer_2', None),
    ('4  The band', 'coach_drawer_3', None),
    ('5  Pages from the right', 'coach_drawer_4', None),
    ('6  The way back out', 'coach_drawer_5', None),
    ('7  Turned: the same tips', 'coach_drawer_1', 'TURN'),
    ('8  A tile the game did not open: said so', 'menu_failed', None),
]


def main():
    rec, out = sys.argv[1], sys.argv[2]
    os.makedirs(out, exist_ok=True)
    S = render.S

    def rec_path(stem, scr):
        p = os.path.join(rec, 'v15', '%s_%s.json' % (stem, scr))
        return p if os.path.exists(p) else None
    shots_by = {}
    i = 0
    for theme, stems in THEMES.items():
        for stem in stems:
            bname, bspec = BACKDROPS[i % len(BACKDROPS)]
            i += 1
            render.set_backdrop(bspec)
            shots = {}
            for scr in SCREENS:
                src = rec_path(stem, scr)
                if src is None:
                    continue
                img, _, _ = render.render(src, os.path.join(out, '%s_%s.png' % (stem, scr)))
                shots[scr] = img
            if shots:
                R10.sheet_of(stem, shots, S).save(os.path.join(out, 'sheet_' + stem + '.png'))
                shots_by[stem] = (shots, bname)
    for theme, list_ in THEMES.items():
        items = []
        for stem in list_:
            if stem in shots_by:
                shots, bname = shots_by[stem]
                for scr in SCREENS:
                    if scr in shots:
                        items.append(('%s  %s  (%s)' % (stem, scr, bname), shots[scr]))
        R10.contact(out, theme, items, cols=4, tw=440)
    turned = {'cover': 'cover_land', 'inner': 'inner_land', 'cover_land': 'cover', 'inner_land': 'inner'}
    for scr in SCREENS:
        steps = []
        for cap, stem, extra in STORY:
            if stem is None:
                ref = shots_by.get('coach_drawer_1', ({}, ''))[0].get(scr)
                size = ref.size if ref else (932, 1356)
                steps.append((cap, R12.card(extra, size)))
                continue
            sc = turned[scr] if extra == 'TURN' else scr
            got = shots_by.get(stem, ({}, ''))[0].get(sc)
            if got is None:
                continue
            steps.append((cap if extra != 'TURN' else cap + ' (%s)' % sc, got))
        tw = 300 if 'land' not in scr else 380
        cols = 4
        rows = [steps[k:k + cols] for k in range(0, len(steps), cols)]
        rh = [max(int(im.height * tw / im.width) for _, im in r) for r in rows]
        sheet = Image.new('RGB', (16 + cols * (tw + 14), 70 + sum(h + 44 for h in rh)), (18, 18, 21))
        d = ImageDraw.Draw(sheet)
        d.text((16, 22), 'Full UI round 16 - the first minute, %s (%s)' % (scr, 'turned' if 'land' in scr else 'upright'),
               font=render.font(13, 'bold'), fill=(240, 240, 245))
        y = 60
        for r, h in zip(rows, rh):
            for k, (cap, im) in enumerate(r):
                x = 16 + k * (tw + 14)
                d.text((x, y + 4), cap, font=render.font(9, 'semibold'), fill=(215, 215, 222))
                sheet.paste(im.resize((tw, int(im.height * tw / im.width)), Image.LANCZOS), (x, y + 26))
            y += h + 44
        sheet.save(os.path.join(out, 'storyboard_%s.png' % scr))


if __name__ == '__main__':
    main()
