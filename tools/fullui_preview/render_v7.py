"""render_v7.py: round 9's previews (preview/v7) - every effect as chips, the readout's iOS card,
the compose bar, the game's item list and main menu replaced by our pages, the one Status tab, the Party tab, a lifted
list of names in one column with the pager; both Duo screens, the pad by the app's own touch shader, a sheet per state.
Usage: PADRENDER=<padrender binary> FULLUI_S=2 python3 render_v7.py <rec_dir> <out_dir>
Preview tooling only; nothing here is installed on the phone."""
import os, sys
from PIL import Image, ImageDraw
import render

STATES = ['idle_buffs', 'mob_readout', 'engaged_buffs', 'compose_party', 'compose_say_empty', 'compose_kb_party', 'compose_kb_empty', 'items_to_bags', 'menu_to_menu', 'status_tab', 'classic_sheet', 'equipment_grid', 'equipment_pick', 'layout_page', 'coach', 'party_tab', 'quest_list_one_column',
          'magic_black', 'magic_white', 'magic_trusts', 'abilities_ja', 'abilities_ws', 'party_solo_invite', 'party_member_lead', 'actions_mob', 'actions_engaged', 'actions_player', 'actions_self', 'trusts_page', 'trusts_page_support']  # (step B: our pages from data)


def main():
    rec, out = sys.argv[1], sys.argv[2]
    os.makedirs(out, exist_ok=True)
    S = render.S
    for stem in STATES:
        shots = {}
        for scr in ('cover', 'inner', 'cover_land', 'inner_land'):
            png = os.path.join(out, '%s_%s.png' % (stem, scr))
            src = os.path.join(rec, 'v7', '%s_%s.json' % (stem, scr))
            if os.path.exists(src):
                img, _, _ = render.render(src, png)
                shots[scr] = img
        a, b = shots['cover'], shots['inner']
        c, e = shots.get('cover_land'), shots.get('inner_land')
        top_h = max(a.height, b.height)
        land_h = max(c.height if c else 0, e.height if e else 0)
        width = max(a.width + b.width + 60, (c.width if c else 0) + (e.width if e else 0) + 60)
        sheet = Image.new('RGB', (width, top_h + land_h + 120), (30, 30, 34))
        sheet.paste(a, (20, 60))
        sheet.paste(b, (a.width + 40, 60))
        if c:
            sheet.paste(c, (20, top_h + 90))
        if e:
            sheet.paste(e, ((c.width if c else 0) + 40, top_h + 90))
        ImageDraw.Draw(sheet).text((20, 20), '%s  -  cover 466x678, inner 669x951; turned (below) 678x466, 951x669; @%dx, iOS pad, round 10' % (stem, S),
                                   font=render.font(14, 'semibold'), fill=(230, 230, 235))
        sheet.save(os.path.join(out, 'sheet_' + stem + '.png'))


if __name__ == '__main__':
    main()
