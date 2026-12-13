"""render_v5.py: round 7's previews (preview/v5) - the staged shared xi_band and readout in Full UI's iOS look, the
party with trusts, the "more" sheet's Party page, the Trusts view floating, lifted windows; both Duo screens, the pad
by the app's own touch shader (padrender), a sheet per state.
Usage: PADRENDER=<padrender binary> FULLUI_S=2 python3 render_v5.py <rec_dir> <out_dir>
Preview tooling only; nothing here is installed on the phone."""
import os, sys
from PIL import Image, ImageDraw
import render

STATES = ['lifted_spell_list', 'lifted_three_choices', 'lifted_yes_no', 'party_trusts', 'more_party_page', 'trusts_view',
          'mob_targeted', 'chat_bubbles', 'engaged_ios_band']


def main():
    rec, out = sys.argv[1], sys.argv[2]
    os.makedirs(out, exist_ok=True)
    S = render.S
    for stem in STATES:
        shots = {}
        for scr in ('cover', 'inner'):
            png = os.path.join(out, '%s_%s.png' % (stem, scr))
            img, _, _ = render.render(os.path.join(rec, 'v5', '%s_%s.json' % (stem, scr)), png)
            shots[scr] = img
        a, b = shots['cover'], shots['inner']
        sheet = Image.new('RGB', (a.width + b.width + 60, max(a.height, b.height) + 80), (30, 30, 34))
        sheet.paste(a, (20, 60))
        sheet.paste(b, (a.width + 40, 60))
        ImageDraw.Draw(sheet).text((20, 20), '%s  -  cover 466x678 (left), inner 669x951 (right), @%dx, iOS pad, round 7' % (stem, S),
                                   font=render.font(14, 'semibold'), fill=(230, 230, 235))
        sheet.save(os.path.join(out, 'sheet_' + stem + '.png'))


if __name__ == '__main__':
    main()
