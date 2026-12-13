"""render_gallery.py: the gallery check's one contact sheet (preview/gallery/contact.png): every Full UI page and the
page frame's demo (xi_ui_page: content, loading, empty), one row each, in the four shapes, Dark glass over the dark
backdrop. Drawn from the recorded frames by render.py, as the render_vNN.py previews.
Usage: FULLUI_S=1 python3 render_gallery.py <rec_dir> <out_dir>   (recordings: <rec_dir>/gallery, list: index.txt)"""
import os, sys
from multiprocessing import Pool
from PIL import Image, ImageDraw
import render

SCREENS = ['cover', 'inner', 'cover_land', 'inner_land']
CELL_H = 340


def one(job):
    src, png = job
    if not os.path.exists(src):
        return None
    render.set_backdrop(os.environ.get('GALLERY_BG') or 'lighting2.jpg:dark')   # (polish) GALLERY_BG: another backdrop (the themes' risky skies)
    render.render(src, png)
    return png


def main():
    rec, out = sys.argv[1], sys.argv[2]
    sub = os.path.join(rec, 'gallery')
    tmp = os.path.join(rec, 'gallery_png')
    os.makedirs(out, exist_ok=True)
    os.makedirs(tmp, exist_ok=True)
    rows = [l.rstrip('\n').split('\t') for l in open(os.path.join(sub, 'index.txt')) if l.strip()]
    jobs = [(os.path.join(sub, '%s_%s.json' % (stem, scr)), os.path.join(tmp, '%s_%s.png' % (stem, scr)))
            for stem, _ in rows for scr in SCREENS]
    with Pool(min(8, os.cpu_count() or 2)) as pool:
        done = pool.map(one, jobs)
    shots = dict(zip([(stem, scr) for stem, _ in rows for scr in SCREENS], done))
    widths = {}
    for scr in SCREENS:
        w = 0
        for stem, _ in rows:
            p = shots.get((stem, scr))
            if p:
                im = Image.open(p)
                w = max(w, int(im.width * CELL_H / im.height))
        widths[scr] = w or 200
    gap, head, lab = 12, 46, 22
    sheet = Image.new('RGB', (gap + sum(widths[s] + gap for s in SCREENS), head + len(rows) * (CELL_H + lab + gap)), (18, 18, 21))
    d = ImageDraw.Draw(sheet)
    d.text((gap, 14), 'Full UI gallery: every page and the page frame, four shapes, %s (%d rows)' % ({'ffxi': 'FFXI blue', 'light': 'Light glass'}.get(os.environ.get('FORCE_THEME') or '', 'Dark glass'), len(rows)),
           font=render.font(15, 'bold'), fill=(240, 240, 245))
    y = head
    for stem, label in rows:
        x = gap
        for scr in SCREENS:
            d.text((x, y + 4), '%s  -  %s' % (label, scr), font=render.font(11, 'semibold'), fill=(215, 215, 222))
            p = shots.get((stem, scr))
            if p:
                im = Image.open(p).convert('RGB')
                sheet.paste(im.resize((int(im.width * CELL_H / im.height), CELL_H), Image.LANCZOS), (x, y + lab))
            else:
                d.rectangle([x, y + lab, x + widths[scr], y + lab + CELL_H], outline=(200, 60, 60))
                d.text((x + 8, y + lab + 8), 'not recorded', font=render.font(11, 'semibold'), fill=(230, 90, 90))
            x += widths[scr] + gap
        y += CELL_H + lab + gap
    sheet.save(os.path.join(out, 'contact.png'))
    print('gallery: %s (%d rows x %d shapes)' % (os.path.join(out, 'contact.png'), len(rows), len(SCREENS)))


if __name__ == '__main__':
    main()
