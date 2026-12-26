"""render_mainmenu.py: the main menu's looks side by side (Onzozo: "not clip art"). Draws the Menu page recorded by the
gallery run (gallery.sh with MENU_STYLE=<style> and REC=<rec>_<style>) at @2x, Dark glass, and one contact sheet per
screen shape: current, A (list), B (grid), C (type).
Usage: python3 render_mainmenu.py <rec_prefix> <out_dir>"""
import os, sys
os.environ.setdefault('FULLUI_S', '2')
from PIL import Image, ImageDraw
import render

STYLES = [('cur', 'Now: coloured app tiles, home-made glyphs'), ('list', 'A  Settings list, SF Symbols on tinted squares'),
          ('grid', 'B  Glass grid, one SF Symbol each in the tint'), ('type', 'C  Type first, two columns, no icons')]
SHAPES = [('cover', 'Cover screen 466 x 678 pt'), ('inner', 'Inner screen 669 x 951 pt'), ('inner_land', 'Inner screen, landscape 951 x 669 pt')]


def main():
    global STYLES
    pre, out = sys.argv[1], sys.argv[2]
    if len(sys.argv) > 3 and sys.argv[3] == 'ffxi':   # (Onzozo's pick: A + C, the generated icons beside Apple's symbols)
        STYLES = [('tiles', 'Now: coloured tiles'), ('ti_sf', 'A + C with Apple symbols'), ('ti_ffxi', 'A + C with fantasy icons (default)')]
    if len(sys.argv) > 3 and sys.argv[3] == 'fourth':   # (the fourth look, beside A and C)
        STYLES = [('list', 'A  Settings list'), ('type', 'C  Type first'), ('type_icons', 'A + C  A\'s squares in two columns')]
    os.makedirs(out, exist_ok=True)
    render.set_backdrop('lighting2.jpg:dark')
    for shp, title in SHAPES:
        shots = []
        for st, lab in STYLES:
            src = os.path.join('%s_%s' % (pre, st), 'gallery', 'page_menu_%s.json' % shp)
            png = os.path.join(out, '%s_%s.png' % (st, shp))
            render.render(src, png)
            shots.append((Image.open(png), lab))
        h = 1100 if shp != 'inner_land' else 760
        ims = [(im.resize((int(im.width * h / im.height), h), Image.LANCZOS), lab) for im, lab in shots]
        gap, head, lab_h = 24, 76, 56
        W = gap + sum(im.width + gap for im, _ in ims)
        sheet = Image.new('RGB', (W, head + lab_h + h + gap), (18, 18, 21))
        d = ImageDraw.Draw(sheet)
        d.text((gap, 20), 'Main menu, ' + title + ', Dark glass', font=render.font(30, 'bold'), fill=(240, 240, 245))
        x = gap
        for im, lab in ims:
            d.text((x, head + 6), lab, font=render.font(22, 'semibold'), fill=(200, 200, 210))
            sheet.paste(im, (x, head + lab_h))
            x += im.width + gap
        name = (('contact_ffxi_%s.png' if sys.argv[3] == 'ffxi' else 'contact_fourth_%s.png') if len(STYLES) == 3 else 'contact_%s.png') % shp
        sheet.save(os.path.join(out, name))
        print('wrote', os.path.join(out, name))


main()
