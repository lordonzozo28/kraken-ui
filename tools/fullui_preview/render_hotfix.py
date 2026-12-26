"""render_hotfix.py: a hotfix lane's recordings (a check's BURST_PICS folder: burst_*.json, chat_*.json) as PNGs over
the dark lighting2 backdrop, one PNG per recording, the same name.
Usage, from tools/fullui_preview: python3 render_hotfix.py <rec_dir> <out_dir>      (Pillow; preview tooling only)"""
import os
import sys

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import render

if __name__ == '__main__':
    rec, out = sys.argv[1], sys.argv[2]
    os.makedirs(out, exist_ok=True)
    render.set_backdrop('lighting2.jpg:dark')
    n = 0
    for f in sorted(os.listdir(rec)):
        if f.endswith('.json'):
            render.render(os.path.join(rec, f), os.path.join(out, f[:-5] + '.png'))
            n += 1
    print(n, 'rendered')
