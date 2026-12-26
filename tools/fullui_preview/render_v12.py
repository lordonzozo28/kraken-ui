"""render_v12.py (from render_v11): round 13; was round 12's previews (preview/v11): the first five minutes on the phone. Every state on the four
geometries over four backdrops (as render_v10), the contact sheets, and a storyboard per geometry: the first minutes
in order, from Full UI off to Full UI off again, each step the state it leaves on the screen.
Usage: PADRENDER=<padrender binary> FULLUI_S=2 python3 render_v11.py <rec_dir> <out_dir>
(rec_dir: run.lua's recordings with v7/ and v11/; rec_dir/motion from a MOTION=1 run.) Preview tooling only."""
import json, os, sys
from PIL import Image, ImageDraw
import render
import render_v10 as R10
R10.ROUND = 'round 13'

SCREENS = R10.SCREENS
BACKDROPS = R10.BACKDROPS
THEMES = dict(R10.THEMES)
THEMES['flow'] = THEMES['flow'] + ['chat_tab', 'util_on', 'off_again']
THEMES['hud'] = THEMES['hud'] + ['ws_ready']
THEMES['safety'] = ['safe_engaged', 'layout_safety', 'dock_broken', 'layer_broken']
THEMES['moments'] = ['zone_card', 'zone_card_long', 'engage_pulse', 'defeated', 'layout_moments']
THEMES['deck'] = ['deck', 'deck_ws', 'deck_magic']

# the storyboard: (caption, stem, card text) - a stem's frame, or a card for what is not ours to draw
STORY = [
    ('1  Start: Full UI off', None, 'Full UI is off at every start.\nThe app draws exactly what it always has\n(band_equal: call for call).\n\nUtility (...) -> Full UI turns it on.'),
    ('2  Utility (...) -> Full UI, lit', 'util_on', None),
    ('3  The first-run tips', 'coach', None),
    ('4  The HUD, idle', 'idle_buffs', None),
    ('4b  Arriving somewhere new', 'zone_card', None),
    ('5  A monster targeted', 'mob_readout', None),
    ('6  Its plate -> the fight menu', 'actions_mob', None),
    ('7  The fight starts', 'engage_pulse', None),
    ('7b  Engaged: dock, ticker, party', 'engaged_buffs', None),
    ('8  TP 1000+: a weapon skill ready', 'ws_ready', None),
    ('8b  Swipe up: the command deck', 'deck_ws', None),
    ('8c  The foe defeated', 'defeated', None),
    ('9  The hub (Menu)', 'menu_to_menu', None),
    ('10  Bags', 'items_to_bags', None),
    ('11  Chat', 'chat_tab', None),
    ('12  Party', 'party_tab', None),
    ('13  Status', 'status_tab', None),
    ('14  Equipment: a slot\'s picker', 'equipment_pick', None),
    ('15  Trusts: Summon', 'trusts_page', None),
    ('16  An NPC talks', 'talk_card', None),
    ('17  Its question', 'talk_choices', None),
    ('18  Typing a message', 'compose_kb_party', None),
    ('19  The phone turned', 'engaged_buffs', 'TURN'),
    ('20  Utility -> Full UI: off (the pad as before)', 'off_again', None),
]


def util_popup(img, g, W, H, lit):
    """touch.c's Utility pop-up over the frame (it is the pad's, drawn by the app's shader: a stand-in here) -
    portrait: the row of six over the utility row and the Sound / Full UI row above it; turned: the 3 x 3 menu above the
    strip, Sound reset and Full UI over its outer columns"""
    S = render.S
    d = ImageDraw.Draw(img, 'RGBA')

    def pill(cx, cy, hw, hh, label, on=False):
        render.rounded(d, render.P((cx - hw, cy - hh)), render.P((cx + hw, cy + hh)), (10, 132, 255, 240) if on else (44, 44, 48, 236), hh * S)
        d.text(render.P((cx, cy)), label, font=render.font(max(8, hh * 0.95), 'semibold'), fill=(255, 255, 255, 240), anchor='mm')
    pad = g.get('pad') or {}
    if pad.get('pills'):
        pills = pad['pills']
        px = [p[0] for p in pills]
        ry, pw, ph = pills[0][1], pills[0][2], pills[0][3]
        py2 = ry - 2 * ph - 6
        py3 = py2 - 2 * ph - 6
        for x, lab in zip(px, ('Warp', 'Trusts', 'Hide UI', 'Ctrl', 'Alt', 'Mount')):
            pill(x, py2, pw, ph, lab)
        pill(px[0], py3, pw, ph, 'Full UI', lit)
        pill(px[4], py3, pw, ph, 'Sound reset')
        pill(px[5], py3, pw, ph, 'Mute')
        pill(px[5], ry, pw, ph, '•••', True)
    else:
        k = W / 678.0
        sx0, sy0, sw0 = 240 * k, H - 24 * k, 198 * k
        cw = sw0 / 3.0
        hw, hh = cw * 0.5 - 3 * k, 10.5 * k
        labels = ['Run', 'Sneak', 'Invisible', 'Warp', 'Ride', 'Mute', 'Trusts', 'Mount', 'Hide UI']
        for i in range(9):
            x = sx0 + cw * (i % 3) + cw * 0.5
            y = sy0 - 14 * k - (2 - i // 3) * 25 * k
            if i == 0:
                pill(x, y - 25 * k, hw, hh, 'Sound reset')
            if i == 2:
                pill(x, y - 25 * k, hw, hh, 'Full UI', lit)
            pill(x, y, hw, hh, labels[i])


def card(text, size):
    w, h = size
    im = Image.new('RGB', (w, h), (14, 14, 17))
    d = ImageDraw.Draw(im)
    f = render.font(max(14, w // 34), 'semibold')
    lines = []
    for para in text.split('\n'):
        cur = ''
        for word in para.split(' '):
            t = (cur + ' ' + word).strip()
            if cur and d.textlength(t, font=f) > w * 0.84:
                lines.append(cur)
                cur = word
            else:
                cur = t
        lines.append(cur)
    y = h * 0.3
    for line in lines:
        d.text((w * 0.08, y), line, font=f, fill=(235, 235, 242))
        y += max(18, w // 24)
    return im


def main():
    rec, out = sys.argv[1], sys.argv[2]
    os.makedirs(out, exist_ok=True)
    S = render.S
    only = os.environ.get('ONLY')

    def rec_path(stem, scr):
        for sub in ('v12', 'v11', 'v10', 'v7'):
            p = os.path.join(rec, sub, '%s_%s.json' % (stem, scr))
            if os.path.exists(p):
                return p
        return None
    wanted = []
    for t in THEMES.values():
        for s in t:
            if s not in wanted:
                wanted.append(s)
    shots_by = {}
    for i, stem in enumerate(wanted):
        if only and not any(o in stem for o in only.split(',')):
            continue
        bname, bspec = BACKDROPS[i % len(BACKDROPS)]
        if stem.startswith('engaged_buffs') or stem in ('ws_ready', 'zone_card', 'defeated', 'engage_pulse', 'deck', 'deck_ws', 'deck_magic'):
            bname, bspec = 'sky', BACKDROPS[0][1]
        render.set_backdrop(bspec)
        shots = {}
        for scr in SCREENS:
            src = rec_path(stem, scr)
            if src is None:
                continue
            png = os.path.join(out, '%s_%s.png' % (stem, scr))
            img, _, _ = render.render(src, png)
            data = json.load(open(src))
            g = data['geo']
            if g.get('util'):
                img = img.convert('RGB')
                util_popup(img, g, data['W'], data['H'], g.get('util') == 'on')
                img.save(png)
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
    # the storyboards: one per geometry, the steps in order
    turned = {'cover': 'cover_land', 'inner': 'inner_land', 'cover_land': 'cover', 'inner_land': 'inner'}
    for scr in SCREENS:
        steps = []
        for cap, stem, extra in STORY:
            if stem is None:
                ref = shots_by.get('idle_buffs', ({}, ''))[0].get(scr)
                size = ref.size if ref else (932, 1356)
                steps.append((cap, card(extra, size)))
                continue
            sc = turned[scr] if extra == 'TURN' else scr
            got = shots_by.get(stem, ({}, ''))[0].get(sc)
            if got is None:
                continue
            steps.append((cap if extra != 'TURN' else cap + ' (%s)' % sc, got))
        if not steps:
            continue
        tw = 300 if 'land' not in scr else 380
        cols = 5 if 'land' not in scr else 4
        rows = [steps[i:i + cols] for i in range(0, len(steps), cols)]
        rh = [max(int(im.height * tw / im.width) for _, im in r) for r in rows]
        sheet = Image.new('RGB', (16 + cols * (tw + 14), 70 + sum(h + 44 for h in rh)), (18, 18, 21))
        d = ImageDraw.Draw(sheet)
        d.text((16, 22), 'Full UI round 13 - the first five minutes, %s (%s)' % (scr, 'turned' if 'land' in scr else 'upright'),
               font=render.font(13, 'bold'), fill=(240, 240, 245))
        y = 60
        for r, h in zip(rows, rh):
            for i, (cap, im) in enumerate(r):
                x = 16 + i * (tw + 14)
                d.text((x, y + 4), cap, font=render.font(9, 'semibold'), fill=(215, 215, 222))
                t = im.resize((tw, int(im.height * tw / im.width)), Image.LANCZOS)
                sheet.paste(t, (x, y + 26))
            y += h + 44
        sheet.save(os.path.join(out, 'storyboard_%s.png' % scr))


if __name__ == '__main__':
    main()
