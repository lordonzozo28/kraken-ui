"""render_packets.py (packets lane): every frame scenarios_packets.lua recorded (warps on the Travel page, the Merits
page, the Auction House's Buy / Sell), one PNG per frame, then one contact sheet per shape.
Usage, from tools/fullui_preview: python3 render_packets.py <rec_dir> <out_dir> [name filter]
(recordings in <rec_dir>/packets; run.lua's "packets page check" writes them)."""
import os
import sys
import json
import tempfile
from multiprocessing import Pool

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import render


def one(job):
    src, png = job
    try:
        d = json.load(open(src))
        g = d.get('geo')
        if not isinstance(g, dict):
            g = {}
        if 'band_y' not in g:
            # a direct-drawn page (no band): the page alone over the backdrop
            g.update(band_y=d['H'], band_h=0, pic=d['H'], pad={'drawer': True, 'pills': [], 'sticks': [], 'face': []}, pad_look='ios')
            g['float'] = True
            d['geo'] = g
            t = tempfile.NamedTemporaryFile('w', suffix='.json', delete=False)
            json.dump(d, t)
            t.close()
            src = t.name
        render.set_backdrop('lighting2.jpg:dark')
        render.render(src, png)
        return None
    except Exception as e:  # noqa: BLE001 (reported, the rest go on)
        return '%s: %r' % (src, e)


if __name__ == '__main__':
    rec, out = os.path.join(sys.argv[1], 'packets'), sys.argv[2]
    want = sys.argv[3] if len(sys.argv) > 3 else None
    os.makedirs(out, exist_ok=True)
    jobs = [(os.path.join(rec, f), os.path.join(out, f[:-5] + '.png')) for f in sorted(os.listdir(rec))
            if f.endswith('.json') and (want is None or want in f)]
    with Pool(8) as p:
        errs = [e for e in p.imap_unordered(one, jobs, 4) if e]
    print(len(jobs), 'rendered,', len(errs), 'errors')
    print('\n'.join(errs[:10]))
    # one sheet a shape: every state side by side, small
    from PIL import Image
    for shape in ('cover', 'inner', 'cover_land', 'inner_land'):
        pngs = sorted(f for f in os.listdir(out) if f.endswith('_' + shape + '.png') and not (shape in ('cover', 'inner') and f.endswith('_land.png')))
        if not pngs:
            continue
        ims = [Image.open(os.path.join(out, f)) for f in pngs]
        sc = 360.0 / max(ims[0].size)
        tw, th = int(ims[0].size[0] * sc), int(ims[0].size[1] * sc)
        cols = 5
        rows = (len(ims) + cols - 1) // cols
        sheet = Image.new('RGB', (cols * (tw + 8) + 8, rows * (th + 8) + 8), (20, 20, 24))
        for i, im in enumerate(ims):
            sheet.paste(im.convert('RGB').resize((tw, th)), (8 + (i % cols) * (tw + 8), 8 + (i // cols) * (th + 8)))
        sheet.save(os.path.join(out, 'sheet_' + shape + '.png'))
