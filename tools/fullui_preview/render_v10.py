"""render_v10.py: round 11's previews (preview/v10): every state on the four geometries, over four backdrops
(a bright sky, the town's daylight, a sunlit wall and a dark night), contact sheets by theme (hud, hub, fight,
flow, motion) and the motion strips (6 frames each, recorded by run.lua with MOTION=1).
Usage: PADRENDER=<padrender binary> FULLUI_S=2 python3 render_v10.py <rec_dir> <out_dir>
Preview tooling only; nothing here is installed on the phone."""
import glob, json, os, sys
from PIL import Image, ImageDraw
import render
ROUND = 'round 11'

BACKDROPS = [('sky', 'godrays.jpg'), ('town', 'lighting.jpg'), ('wall', 'shadows_ao.jpg'), ('night', 'lighting2.jpg:dark')]
SCREENS = ('cover', 'inner', 'cover_land', 'inner_land')

THEMES = {
    'hud': ['idle_buffs', 'mob_readout', 'engaged_buffs', 'engaged_many', 'engaged_low', 'party_tab', 'coach'],
    'hub': ['menu_to_menu', 'items_to_bags', 'status_tab', 'equipment_grid', 'equipment_pick', 'layout_page', 'quests_page', 'map_page', 'key_items'],
    'fight': ['actions_engaged', 'actions_mob', 'magic_black', 'magic_white', 'abilities_ja', 'abilities_ws', 'trusts_page', 'trusts_page_support'],
    'flow': ['talk_card', 'talk_typing', 'talk_choices', 'classic_sheet', 'compose_party', 'compose_kb_party', 'party_solo_invite', 'actions_player'],
}


def rec_path(rec, stem, scr):
    for sub in ('v10', 'v7'):
        p = os.path.join(rec, sub, '%s_%s.json' % (stem, scr))
        if os.path.exists(p):
            return p
    return None


def sheet_of(stem, shots, S):
    a, b = shots.get('cover'), shots.get('inner')
    c, e = shots.get('cover_land'), shots.get('inner_land')
    top_h = max(a.height if a else 0, b.height if b else 0)
    land_h = max(c.height if c else 0, e.height if e else 0)
    width = max((a.width if a else 0) + (b.width if b else 0) + 60, (c.width if c else 0) + (e.width if e else 0) + 60)
    sheet = Image.new('RGB', (width, top_h + land_h + 120), (22, 22, 26))
    if a: sheet.paste(a, (20, 60))
    if b: sheet.paste(b, ((a.width if a else 0) + 40, 60))
    if c: sheet.paste(c, (20, top_h + 90))
    if e: sheet.paste(e, ((c.width if c else 0) + 40, top_h + 90))
    ImageDraw.Draw(sheet).text((20, 20), '%s  -  cover 466x678, inner 669x951; turned 678x466, 951x669; @%dx, ' % (stem, S) + ROUND,
                               font=render.font(14, 'semibold'), fill=(230, 230, 235))
    return sheet


def contact(out, name, items, cols=4, tw=520):
    """items: [(label, image)] -> one sheet, thumbnails tw px wide"""
    if not items:
        return
    thumbs = []
    for label, im in items:
        k = tw / im.width
        thumbs.append((label, im.resize((tw, int(im.height * k)), Image.LANCZOS)))
    rows = [thumbs[i:i + cols] for i in range(0, len(thumbs), cols)]
    rh = [max(t[1].height for t in r) + 40 for r in rows]
    W = cols * (tw + 16) + 16
    sheet = Image.new('RGB', (W, sum(rh) + 70), (18, 18, 21))
    d = ImageDraw.Draw(sheet)
    d.text((16, 20), 'Full UI %s - %s' % (ROUND, name), font=render.font(13, 'bold'), fill=(240, 240, 245))
    y = 60
    for r, h in zip(rows, rh):
        x = 16
        for label, t in r:
            sheet.paste(t, (x, y + 26))
            d.text((x, y + 4), label, font=render.font(8, 'semibold'), fill=(200, 200, 208))
            x += tw + 16
        y += h
    sheet.save(os.path.join(out, 'contact_%s.png' % name))


def main():
    rec, out = sys.argv[1], sys.argv[2]
    os.makedirs(out, exist_ok=True)
    S = render.S
    only = os.environ.get('ONLY')
    stems = set()
    for sub in ('v7', 'v10'):
        for p in glob.glob(os.path.join(rec, sub, '*_inner.json')):
            stems.add(os.path.basename(p)[:-len('_inner.json')])
    wanted = [s for t in THEMES.values() for s in t]
    stems = [s for s in wanted if s in stems]
    if only:
        stems = [s for s in stems if any(o in s for o in only.split(','))]
    by_stem = {}
    for i, stem in enumerate(stems):
        bname, bspec = BACKDROPS[i % len(BACKDROPS)]
        if stem.startswith('engaged_buffs'):
            bname, bspec = 'sky', BACKDROPS[0][1]
        render.set_backdrop(bspec)
        shots = {}
        for scr in SCREENS:
            src = rec_path(rec, stem, scr)
            if src is None:
                continue
            img, _, _ = render.render(src, os.path.join(out, '%s_%s.png' % (stem, scr)))
            shots[scr] = img
        if shots:
            sheet_of(stem, shots, S).save(os.path.join(out, 'sheet_' + stem + '.png'))
            by_stem[stem] = (shots, bname)
    # the backdrops test: the engaged HUD and the hub over all four (legibility over bright sky and a dark night)
    if not only or 'backdrops' in only:
        bd = []
        for stem in ('engaged_buffs', 'menu_to_menu', 'talk_card'):
            for bname, bspec in BACKDROPS:
                src = rec_path(rec, stem, 'inner')
                if src is None:
                    continue
                render.set_backdrop(bspec)
                png = os.path.join(out, '%s_inner_%s.png' % (stem, bname))
                img, _, _ = render.render(src, png)
                bd.append(('%s over %s' % (stem, bname), img))
        contact(out, 'backdrops', bd, cols=4, tw=480)
    for theme, list_ in THEMES.items():
        items = []
        for stem in list_:
            if stem not in by_stem:
                continue
            shots, bname = by_stem[stem]
            for scr in SCREENS:
                if scr in shots:
                    items.append(('%s  %s  (%s)' % (stem, scr, bname), shots[scr]))
        contact(out, theme, items, cols=4, tw=440)
    # motion strips: rec/motion/<strip>_<i>.json, six frames each, inner portrait
    strips = {}
    for p in sorted(glob.glob(os.path.join(rec, 'motion', '*.json'))):
        name = os.path.basename(p)[:-5]
        strip, _, i = name.rpartition('_')
        strips.setdefault(strip, []).append((int(i), p))
    render.set_backdrop(BACKDROPS[1][1])
    rows = []
    for strip, frames in sorted(strips.items()):
        imgs = []
        for i, p in sorted(frames):
            data = json.load(open(p))
            img, _, _ = render.render(p, os.path.join(out, 'motion_%s_%d.png' % (strip, i)))
            crop = data.get('crop')
            if crop:
                img = img.crop([int(v * S) for v in crop])
            imgs.append(img)
        rows.append((strip, imgs))
    if rows:
        tw = 300
        ths = [max(int(im.height * tw / im.width) for im in ims) for _, ims in rows]
        sheet = Image.new('RGB', (16 + 6 * (tw + 12) + 4, 60 + sum(t + 44 for t in ths)), (18, 18, 21))
        d = ImageDraw.Draw(sheet)
        d.text((16, 20), 'Full UI round 11 - motion (six frames each, at 50 frames a second: sheet, dock swipe, recast, a hit, a banner, the story card)', font=render.font(13, 'bold'), fill=(240, 240, 245))
        y = 60
        for (strip, ims), th in zip(rows, ths):
            d.text((16, y + 4), strip, font=render.font(9, 'semibold'), fill=(210, 210, 218))
            x = 16
            for im in ims[:6]:
                t = im.resize((tw, int(im.height * tw / im.width)), Image.LANCZOS)
                sheet.paste(t, (x, y + 26))
                x += tw + 12
            y += th + 44
        sheet.save(os.path.join(out, 'contact_motion.png'))


if __name__ == '__main__':
    main()
