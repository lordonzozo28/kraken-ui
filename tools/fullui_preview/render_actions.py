"""render_actions.py: the actions lane's previews (preview/actions): every frame check_actions.lua recorded (the item
picker, the trade / delivery sheets with their buttons, the combat and travel states), one PNG per frame.
Usage, from tools/fullui_preview: python3 render_actions.py <rec_dir> <out_dir> [name filter]
(recordings in <rec_dir>/actions; run.lua's "actions check" writes them)."""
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
    rec, out = os.path.join(sys.argv[1], 'actions'), sys.argv[2]
    want = sys.argv[3] if len(sys.argv) > 3 else None
    os.makedirs(out, exist_ok=True)
    jobs = [(os.path.join(rec, f), os.path.join(out, f[:-5] + '.png')) for f in sorted(os.listdir(rec))
            if f.endswith('.json') and (want is None or want in f)]
    # the Travel page's states this lane changed (the Cast on row for Warp II, the grip swap), from <rec_dir>/travel
    trv = os.path.join(sys.argv[1], 'travel')
    if os.path.isdir(trv):
        jobs += [(os.path.join(trv, f), os.path.join(out, 'travel_' + f[:-5] + '.png')) for f in sorted(os.listdir(trv))
                 if f.endswith('.json') and f.startswith(('blm_caston', 'grip_job', 'blm_ffxi', 'blm_light', 'blm_cover', 'blm_inner'))
                 and (want is None or want in 'travel_' + f)]
    with Pool(8) as p:
        errs = [e for e in p.imap_unordered(one, jobs, 4) if e]
    print(len(jobs), 'rendered,', len(errs), 'errors')
    print('\n'.join(errs[:10]))
