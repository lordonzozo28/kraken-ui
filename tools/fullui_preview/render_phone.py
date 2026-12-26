"""render_phone.py (hot-gate): the phone-reality pictures. check_phone.lua's recordings (PHONE_PICS=<rec>: one
<state>_<shape>.json and its written checklist <state>_<shape>.txt per state x shape, the game's windows drawn as
stand-in boxes "game: <name>") as PNGs over the dark lighting2 backdrop, the checklists copied beside them.
Usage, from the tree's root:
  PHONE_PICS=/tmp/phone_rec build/luajit -joff tools/fullui_preview/check_phone.lua kraken-ui/ashita
  PYTHONPATH=tools/fullui_preview ~/Git/xoa-art/.venv/bin/python3 tools/fullui_preview/render_phone.py /tmp/phone_rec ~/Git/xoa-fullui/art/hotfix/phone
(Pillow; preview tooling only)"""
import os
import shutil
import sys

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import render

if __name__ == '__main__':
    rec, out = sys.argv[1], os.path.expanduser(sys.argv[2])
    os.makedirs(out, exist_ok=True)
    bg = 'lighting2.jpg'
    if not os.path.exists(os.path.join(render.ROOT, 'screenshots', bg)):   # (a sparse worktree: the main checkout's)
        alt = os.path.expanduser('~/Git/xoa-fullui/screenshots/' + bg)
        bg = alt if os.path.exists(alt) else bg
    render.set_backdrop(bg + ':dark')
    n = 0
    for f in sorted(os.listdir(rec)):
        if f.endswith('.json'):
            render.render(os.path.join(rec, f), os.path.join(out, f[:-5] + '.png'))
            n += 1
        elif f.endswith('.txt'):
            shutil.copy(os.path.join(rec, f), os.path.join(out, f))
    print(n, 'rendered to', out)
