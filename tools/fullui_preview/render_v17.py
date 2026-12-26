"""render_v17.py: round 17's previews (preview/v17), step 1: the smaller band (36 / 38 pt icons on a 46 / 48 pt pitch,
more rows, names off with a hold callout) on the four geometries over a bright and a dark backdrop, a storyboard per
geometry. Usage: FULLUI_S=2 python3 render_v17.py <rec_dir> <out_dir> [sub] (sub: the recordings' folder, default v17)."""
import os, sys
from PIL import Image, ImageDraw
import render
import render_v10 as R10
R10.ROUND = 'round 17'

SCREENS = R10.SCREENS
LOOKS = [('bright', 'godrays.jpg'), ('dark', 'lighting2.jpg:dark')]
STATES = [('band_row', 'The row: 36 pt icons, no names'),
          ('band_row_callout', 'Held on the row: the callout'),
          ('band_full', 'Open: the grid, emoji-keyboard pitch'),
          ('band_callout', 'Held: the name, MP, recast'),
          ('band_war', 'WAR in a fight: weapon skills first'),
          ('band_callout_ws', 'Held on a weapon skill: TP'),
          ('band_full_names', 'Layout: Names under actions on'),
          ('band_edit', 'Edit (the top bar\'s button)'),
          ('band_search', 'Search'),
          ('band_chain', 'A skillchain open: the closer'),
          ('band_geo', 'GEO\'s first page'),
          ('band_brd', 'BRD\'s first page'),
          ('band_row_drawer', 'Pinned over the pad\'s drawer')]
TITLE = 'Full UI round 17 (1) - the smaller band, names on a hold'


def main():
    rec, out = sys.argv[1], sys.argv[2]
    sub = sys.argv[3] if len(sys.argv) > 3 else 'v17'
    os.makedirs(out, exist_ok=True)
    shots = {}
    for look, spec in LOOKS:
        render.set_backdrop(spec)
        for stem, _ in STATES:
            got = {}
            for scr in SCREENS:
                src = os.path.join(rec, sub, '%s_%s.json' % (stem, scr))
                if not os.path.exists(src):
                    continue
                img, _, _ = render.render(src, os.path.join(out, '%s_%s_%s.png' % (stem, look, scr)))
                got[scr] = img
            if got:
                shots[(stem, look)] = got
    for look, _ in LOOKS:
        for scr in SCREENS:
            steps = [(cap, shots[(stem, look)][scr]) for stem, cap in STATES if (stem, look) in shots and scr in shots[(stem, look)]]
            tw = 260 if 'land' not in scr else 380
            cols = 6 if 'land' not in scr else 4
            rows = [steps[k:k + cols] for k in range(0, len(steps), cols)]
            rh = [max(int(im.height * tw / im.width) for _, im in r) for r in rows]
            sheet = Image.new('RGB', (16 + cols * (tw + 14), 70 + sum(h + 40 for h in rh)), (18, 18, 21))
            d = ImageDraw.Draw(sheet)
            d.text((16, 22), '%s, %s (%s, %s)' % (TITLE, scr, 'turned' if 'land' in scr else 'upright', look),
                   font=render.font(13, 'bold'), fill=(240, 240, 245))
            y = 60
            for r, h in zip(rows, rh):
                for k, (cap, im) in enumerate(r):
                    x = 16 + k * (tw + 14)
                    d.text((x, y + 4), cap, font=render.font(8, 'semibold'), fill=(215, 215, 222))
                    sheet.paste(im.resize((tw, int(im.height * tw / im.width)), Image.LANCZOS), (x, y + 24))
                y += h + 40
            sheet.save(os.path.join(out, 'storyboard_%s_%s.png' % (scr, look)))


if __name__ == '__main__':
    main()
