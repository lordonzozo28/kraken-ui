"""render_v20_themes.py: r17f's themes (preview/v20/themes): every v19 state and a sample of the earlier rounds' states,
recorded by run.lua's theme check in Dark glass, FFXI blue and Light glass (<rec>/v20/th_<theme>_<state>_<shape>.json),
on the four geometries. Each state over the bright backdrop: preview/v20/themes/<theme>/<state>_<shape>.png; and one
storyboard per theme per shape for the contrast audit, each state over a bright, a dark and a sky-blue (rgb 110,160,230)
backdrop side by side: preview/v20/themes/storyboard_<theme>_<shape>.png.
Usage: FULLUI_S=2 python3 render_v20_themes.py <rec_dir> <out_dir> [theme ...]   (out_dir: preview/v20/themes)"""
import glob, os, re, sys
from PIL import Image, ImageDraw
import render
import render_v10 as R10

SCREENS = R10.SCREENS
THEMES = [('dark', 'Dark glass'), ('ffxi', 'FFXI blue'), ('light', 'Light glass')]
LOOKS = [('bright', 'godrays.jpg'), ('dark', 'lighting2.jpg:dark'), ('sky', None)]
TITLE = 'Full UI r17f - themes'


def sky():
    """the risky backdrop for FFXI blue: a clear sky, rgb(110,160,230) with a little gradient"""
    im = Image.new('RGB', (1920, 612), (110, 160, 230))
    d = ImageDraw.Draw(im)
    for y in range(612):
        k = y / 611
        d.line([(0, y), (1919, y)], fill=(int(96 + 28 * k), int(146 + 28 * k), int(222 + 16 * k)))
    return im


def set_look(spec):
    if spec is None:
        render.set_backdrop('sky')
        render._shot = sky()
    else:
        render.set_backdrop(spec)


def stems(rec, theme):
    out = []
    for p in sorted(glob.glob(os.path.join(rec, 'v20', 'th_%s_*_inner.json' % theme))):
        s = os.path.basename(p)[len('th_%s_' % theme):-len('_inner.json')]
        out.append(s)
    # v19 first, then the rest in round order
    def key(s):
        m = re.match(r'v(\d+)_', s)
        return (0 if s.startswith('v19_') else 1, int(m.group(1)) if m else 0, s)
    return sorted(out, key=key)


def main():
    rec, out = sys.argv[1], sys.argv[2]
    want = sys.argv[3:] or [t for t, _ in THEMES]
    tmp = os.path.join(out, '_tmp')
    os.makedirs(tmp, exist_ok=True)
    for theme, tname in THEMES:
        if theme not in want:
            continue
        tdir = os.path.join(out, theme)
        os.makedirs(tdir, exist_ok=True)
        names = stems(rec, theme)
        shots = {}
        for look, spec in LOOKS:
            set_look(spec)
            for stem in names:
                for scr in SCREENS:
                    src = os.path.join(rec, 'v20', 'th_%s_%s_%s.json' % (theme, stem, scr))
                    if not os.path.exists(src):
                        continue
                    dst = os.path.join(tdir, '%s_%s.png' % (stem, scr)) if look == 'bright' else os.path.join(tmp, '%s_%s_%s_%s.png' % (theme, stem, look, scr))
                    img, _, _ = render.render(src, dst)
                    shots[(stem, look, scr)] = img
        for scr in SCREENS:
            land = 'land' in scr
            tw = 300 if land else 200
            per = 2 if land else 3     # states a row, each three backdrops wide
            cells = [s for s in names if (s, 'bright', scr) in shots]
            rows = [cells[k:k + per] for k in range(0, len(cells), per)]
            th = int(tw * (466 / 678 if land else 951 / 669)) + 4
            W = 16 + per * (3 * (tw + 6) + 24)
            sheet = Image.new('RGB', (W, 70 + len(rows) * (th + 44)), (18, 18, 21))
            d = ImageDraw.Draw(sheet)
            d.text((16, 22), '%s: %s, %s (%s) - each state over a bright, a dark and a sky-blue picture' % (TITLE, tname, scr, 'turned' if land else 'upright'),
                   font=render.font(13, 'bold'), fill=(240, 240, 245))
            y = 60
            for r in rows:
                for k, stem in enumerate(r):
                    x = 16 + k * (3 * (tw + 6) + 24)
                    d.text((x, y + 4), stem.replace('_', ' ', 1), font=render.font(9, 'semibold'), fill=(215, 215, 222))
                    for j, (look, _) in enumerate(LOOKS):
                        im = shots.get((stem, look, scr))
                        if im is None:
                            continue
                        t = im.resize((tw, int(im.height * tw / im.width)), Image.LANCZOS)
                        sheet.paste(t, (x + j * (tw + 6), y + 22))
                y += th + 44
            sheet.save(os.path.join(out, 'storyboard_%s_%s.png' % (theme, scr)))
    for p in glob.glob(os.path.join(tmp, '*.png')):
        os.remove(p)
    try:
        os.rmdir(tmp)
    except OSError:
        pass


if __name__ == '__main__':
    main()
