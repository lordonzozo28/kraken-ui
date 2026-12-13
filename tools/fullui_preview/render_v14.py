"""render_v14.py (from render_v13): round 14's previews (preview/v13): the drawer model - the picture whole, the
sticks invisible, the pad in a drawer from the foot, the band as iOS's emoji keyboard, the side drawer for the
information pages, the slim equipment grid, the items' flags and record, the nearby monsters, the two smoke stacks.
Every state on the four geometries, the contact sheets per theme, and a storyboard per geometry.
Usage: PADRENDER=<padrender binary> FULLUI_S=2 python3 render_v13.py <rec_dir> <out_dir>. Preview tooling only."""
import json, os, sys
from PIL import Image, ImageDraw
import render
import render_v10 as R10
import render_v12 as R12
R10.ROUND = 'round 15'

SCREENS = R10.SCREENS
BACKDROPS = R10.BACKDROPS
THEMES = {
    'drawer': ['idle', 'drawer_open', 'fight', 'fight_drawer', 'capsule_hint', 'chat_button'],
    'typing': ['type_empty', 'type_reply', 'type_party', 'type_drawer'],
    'band': ['band_full', 'band_full_nolabels', 'band_edit', 'band_search', 'band_utility', 'band_pinned_drawer', 'band_chain'],
    'jobs': ['band_geo', 'band_nin', 'band_brd', 'band_war'],
    'stacks': ['stacks_chat', 'stacks_both', 'stacks_pinned'],
    'side': ['side_status', 'side_party', 'side_menu', 'side_trusts', 'side_magic', 'side_abilities', 'side_map', 'side_layout', 'side_keyitems'],
    'equipment': ['equip', 'equip_slot', 'equip_slot_weapon', 'equip_slot_empty', 'equip_change'],
    'items': ['items', 'items_record', 'items_bags_scrolled'],
    'hud': ['hud_unknown_buffs', 'hud_party_low'],
}
STORY = [
    ('1  Start: Full UI off', None, 'Full UI is off at every start.\nThe app draws exactly what it always has\n(band_equal: call for call).\n\nUtility -> Full UI turns it on.'),
    ('2  The picture whole; the capsule\'s hint once', 'capsule_hint', None),
    ('3  The pad: two clusters, the middle the game\'s', 'drawer_open', None),
    ('4  A fight: the band\'s one row', 'fight', None),
    ('5  Swipe up: the band, a page per section', 'band_full', None),
    ('6  Labels off (Layout)', 'band_full_nolabels', None),
    ('7  Long press: Edit', 'band_edit', None),
    ('8  The Utility page (Type, Run, Mount...)', 'band_utility', None),
    ('9  Pinned over the clusters: icons only', 'band_pinned_drawer', None),
    ('10  A chain window: the closer lit', 'band_chain', None),
    ('11  Chat at the left edge', 'stacks_chat', None),
    ('12  Swipe right: combat, coloured, backed', 'stacks_both', None),
    ('13  Status: dense, the same 4 x 4', 'side_status', None),
    ('14  Equipment: the slim drawer', 'equip', None),
    ('15  A slot: its bubble beside the drawer', 'equip_slot', None),
    ('16  Items', 'items', None),
    ('17  The phone turned', 'fight', 'TURN'),
]
TYPE_STORY = [
    ('1  No chat yet: the chat button', 'chat_button', None),
    ('2  Tap it: the bar on the keyboard', 'type_empty', None),
    ('3  Chat comes in bottom-left', 'stacks_chat', None),
    ('4  Tap the tell: reply above the keys', 'type_reply', None),
    ('5  In a fight, the stacks stay in view', 'type_party', None),
    ('6  Drawer was open: tucked', 'type_drawer', None),
    ('7  Sent: the picture whole again', 'stacks_chat', None),
    ('8  Turned: the same', 'type_reply', 'TURN'),
]


def main():
    rec, out = sys.argv[1], sys.argv[2]
    os.makedirs(out, exist_ok=True)
    S = render.S

    def rec_path(stem, scr):
        p = os.path.join(rec, 'v14', '%s_%s.json' % (stem, scr))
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
                png = os.path.join(out, '%s_%s.png' % (stem, scr))
                img, _, _ = render.render(src, png)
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
    for story, tag, title in ((STORY, '', 'the audit fixed'), (TYPE_STORY, 'type_', 'type a message')):
      for scr in SCREENS:
        steps = []
        for cap, stem, extra in story:
            if stem is None:
                ref = shots_by.get('idle', ({}, ''))[0].get(scr)
                size = ref.size if ref else (932, 1356)
                steps.append((cap, R12.card(extra, size)))
                continue
            sc = turned[scr] if extra == 'TURN' else scr
            got = shots_by.get(stem, ({}, ''))[0].get(sc)
            if got is None:
                continue
            steps.append((cap if extra != 'TURN' else cap + ' (%s)' % sc, got))
        tw = 300 if 'land' not in scr else 380
        cols = 5 if 'land' not in scr else 4
        rows = [steps[k:k + cols] for k in range(0, len(steps), cols)]
        rh = [max(int(im.height * tw / im.width) for _, im in r) for r in rows]
        sheet = Image.new('RGB', (16 + cols * (tw + 14), 70 + sum(h + 44 for h in rh)), (18, 18, 21))
        d = ImageDraw.Draw(sheet)
        d.text((16, 22), 'Full UI round 15 - %s, %s (%s)' % (title, scr, 'turned' if 'land' in scr else 'upright'),
               font=render.font(13, 'bold'), fill=(240, 240, 245))
        y = 60
        for r, h in zip(rows, rh):
            for k, (cap, im) in enumerate(r):
                x = 16 + k * (tw + 14)
                d.text((x, y + 4), cap, font=render.font(9, 'semibold'), fill=(215, 215, 222))
                t = im.resize((tw, int(im.height * tw / im.width)), Image.LANCZOS)
                sheet.paste(t, (x, y + 26))
            y += h + 44
        sheet.save(os.path.join(out, 'storyboard_%s%s.png' % (tag, scr)))


if __name__ == '__main__':
    main()
