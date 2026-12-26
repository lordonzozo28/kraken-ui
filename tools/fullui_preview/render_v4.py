"""render_v4.py: round 6's previews (preview/v4) - Full UI's iOS-native bottom drawn by the app's own touch
shader (padrender, on this Mac's GPU) under five full-screen states on both Duo screens (sheet_*.png as
before), and the bottom alone at 3x (FULLUI_S=3) in its idle, pressed (D-pad right + Confirm), Run-latched
and stick-travel states.
Usage: PADRENDER=<padrender binary> FULLUI_S=2|3 python3 render_v4.py <rec_dir> <out_dir> full|bottom
Preview tooling only; nothing here is installed on the phone."""
import os, sys
from PIL import Image, ImageDraw
import render

FULL = ['idle', 'engaged_job_page', 'menu_popover', 'talk_long', 'party_targets']
STATES = {'idle': {}, 'pressed': {'dpad_right': 1, 'confirm': 1}, 'run_latched': {'run': 1}, 'stick_travel': {'stick': 1}}
SIZE = {'cover': '466x678', 'inner': '669x951'}


def main():
    rec, out, what = sys.argv[1], sys.argv[2], sys.argv[3]
    os.makedirs(out, exist_ok=True)
    S = render.S
    if what == 'full':
        for stem in FULL:
            shots = {}
            for scr in ('cover', 'inner'):
                png = os.path.join(out, '%s_%s.png' % (stem, scr))
                img, small, _ = render.render(os.path.join(rec, 'v3', '%s_%s.json' % (stem, scr)), png)
                shots[scr] = img
            a, b = shots['cover'], shots['inner']
            sheet = Image.new('RGB', (a.width + b.width + 60, max(a.height, b.height) + 80), (30, 30, 34))
            sheet.paste(a, (20, 60))
            sheet.paste(b, (a.width + 40, 60))
            ImageDraw.Draw(sheet).text((20, 20), '%s  -  cover 466x678 (left), inner 669x951 (right), @%dx, iOS pad' % (stem, S),
                                       font=render.font(14, 'semibold'), fill=(230, 230, 235))
            sheet.save(os.path.join(out, 'sheet_' + stem + '.png'))
        return
    import json
    for scr in ('cover', 'inner'):
        path = os.path.join(rec, 'v3', 'idle_%s.json' % scr)
        g = json.load(open(path))['geo']
        top = g['pic'] - 30  # a little of the picture: the material edge and the hairline
        row = []
        for name, st in STATES.items():
            png = os.path.join(out, 'bottom_%s_%s.png' % (name, scr))
            img, _, _ = render.render(path, png, st)
            img = img.crop((0, int(top * S), img.width, img.height))
            img.save(png)
            row.append((name, img))
        w = sum(i.width for _, i in row) + 20 * (len(row) + 1)
        sheet = Image.new('RGB', (w, row[0][1].height + 90), (30, 30, 34))
        dd = ImageDraw.Draw(sheet)
        x = 20
        for name, i in row:
            sheet.paste(i, (x, 70))
            dd.text((x, 30), name, font=render.font(10, 'semibold'), fill=(230, 230, 235))
            x += i.width + 20
        sheet.save(os.path.join(out, 'sheet_bottom_%s.png' % scr))


if __name__ == '__main__':
    main()
