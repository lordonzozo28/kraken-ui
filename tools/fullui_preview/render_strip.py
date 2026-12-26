"""render_strip.py (strip): Touch Controller turned, the strip along the foot (host/touch.c layout_strip), drawn from the
host's own maths: tests/fullui_strip_test.c --json prints host/fu_strip.h's rects for the Duo's screens turned (and an
ordinary phone's), and they are drawn here over a game backdrop as the host draws them (the picture above the strip,
the panel's picture behind it, the stick's ring, the D-pad's arrows, the face buttons' and Utility / Type's pills by
their functions, the band's bar and its one row of tiles). With --annotate each target's rect and its size in points.

(hot-strip) the default look: job pad skins off (fu_skins.h), so Full UI's dark glass behind the strip, its accent a
hairline along the top, the controls in Full UI's system greys, the face buttons a diamond, the Full UI button (the
Kraken's emblem over "Full UI") in the D-pad's top-left corner; --skins draws the skin look (crystal's panel picture).

(hot-art) the buttons in crystal's art either way (assets/crystal: the face gems, the stick's bezel; the D-pad, Utility,
Type and the Full UI button crystal's indigo glass as touch_fs draws it), each with its stroked outline (fu_strip.h
FU_STRIP_STROKE_*, read from the header). --press north,east,... draws those pressed (the accent's ring); --closeup also
writes the face diamond and Utility / Type enlarged.

usage: python3 render_strip.py <out_dir> [--annotate] [--skins] [--press east,...] [--closeup] [--backdrop lighting2.jpg:dark]
Preview tooling only."""
import json, os, subprocess, sys, tempfile
from PIL import Image, ImageDraw
import render as R

HERE = os.path.dirname(os.path.abspath(__file__))
TREE = os.path.normpath(os.path.join(HERE, '..', '..'))
MAIN = os.path.expanduser('~/Git/xoa-fullui')  # (a sparse worktree: the art and the screenshots read from the main checkout)
if not os.path.isdir(R.ART):
    R.ART = os.path.join(MAIN, 'assets', 'crystal')
S = R.S
FACE = ['Menu', 'Confirm', 'Window', 'Cancel']   # north, south, west, east: the game's default pad map's names (add_fn's)
ART = {0: 'face_triangle', 1: 'face_cross', 2: 'face_square', 3: 'face_circle'}
TILES = ['Berserk', 'Warcry', 'Aggressor', 'Savage Blade', 'Upheaval', 'Restraint', 'Blood Rage', 'Provoke', 'Retaliation', 'Warrior\'s Charge',
         'Tomahawk', 'Mighty Strikes']


def geometry():
    tmp = tempfile.mkdtemp()
    exe = os.path.join(tmp, 'strip_test')
    subprocess.check_call(['clang', '-I', os.path.join(TREE, 'host'), os.path.join(TREE, 'tests', 'fullui_strip_test.c'), '-o', exe])
    return json.loads(subprocess.check_output([exe, '--json']))


def stroke():
    """fu_strip.h's FU_STRIP_STROKE_* and the art's proportions (the host's own numbers)"""
    src = open(os.path.join(TREE, 'host', 'fu_strip.h')).read()
    import re
    v = {k: float(re.search(r'#define FU_STRIP_%s \(?(-?[0-9.]+)f' % k, src).group(1)) for k in
         ('STROKE_PT', 'STROKE_GAP_PT', 'STROKE_ALPHA', 'GEM_K', 'GEM_RIM', 'STICK_K', 'STICK_RIM', 'STICK_OX', 'STICK_OY', 'KRAKEN_K', 'BODY_K')}
    return {'pt': v['STROKE_PT'], 'gap': v['STROKE_GAP_PT'], 'alpha': v['STROKE_ALPHA'], 'gem_k': v['GEM_K'], 'gem_rim': v['GEM_RIM'],
            'stick_k': v['STICK_K'], 'stick_rim': v['STICK_RIM'], 'stick_ox': v['STICK_OX'], 'stick_oy': v['STICK_OY'], 'kraken_k': v['KRAKEN_K'], 'body_k': v['BODY_K']}


def P(x, y):
    return (x * S, y * S)


def box(d, r, fill, rad, outline=None, width=1):
    x, y, w, h = r
    R.rounded(d, P(x, y), P(x + w, y + h), fill, rad * S, outline=outline, width=width)


def text(d, x, y, s, size, fill=(240, 244, 255, 240), wt='semibold', anchor='mm'):
    d.text(P(x, y), s, font=R.font(size, wt), fill=fill, anchor=anchor)


def arrow(d, cx, cy, k, dx, dy, fill):
    if dy:
        pts = [(cx, cy + dy * k), (cx - k, cy - dy * k * 0.6), (cx + k, cy - dy * k * 0.6)]
    else:
        pts = [(cx + dx * k, cy), (cx - dx * k * 0.6, cy - k), (cx - dx * k * 0.6, cy + k)]
    d.polygon([P(*p) for p in pts], fill=fill)


def ring(d, cx, cy, bw, bh, st, on):
    """(hot-art) the stroked outline (gfx touch_fs kind 10): its centre line FU_STRIP_STROKE_GAP_PT + half the width
    outside the body's rim, FU_STRIP_STROKE_PT wide, white at FU_STRIP_STROKE_ALPHA (the accent #0a84ff pressed)"""
    o = st['gap'] + st['pt'] / 2
    fill = (10, 132, 255, 255) if on else (255, 255, 255, int(255 * st['alpha']))
    w = max(1, int(round(st['pt'] * S)))
    rr = min(bw, bh) + o
    d.rounded_rectangle([P(cx - bw - o + st['pt'] / 2, cy - bh - o + st['pt'] / 2), P(cx + bw + o - st['pt'] / 2, cy + bh + o - st['pt'] / 2)],
                        radius=(rr - st['pt'] / 2) * S, outline=fill, width=w)


def crystal_body(base, cx, cy, r, on):
    """crystal's glass body as touch_fs draws it with no skin: deep indigo, lighter at the top, a violet-grey rim inside
    its edge (violet pressed), a soft shadow under it"""
    n = int(r * 2 * S) + 4
    im = Image.new('RGBA', (n, n), (0, 0, 0, 0))
    px = im.load()
    rp = r * S
    top0, top1 = ((0.24, 0.18, 0.50), (0.165, 0.122, 0.353)) if on else ((0.135, 0.125, 0.31), (0.09, 0.082, 0.227))
    rim = (0.706, 0.612, 1.0) if on else (0.30, 0.29, 0.52)
    fill = 0.97 if on else 0.92
    c = n / 2
    for j in range(n):
        for i in range(n):
            dx, dy = i + 0.5 - c, j + 0.5 - c
            sd = (dx * dx + dy * dy) ** 0.5 - rp
            body = 1.0 - min(1.0, max(0.0, (sd + 1.5 * S / 2) / (1.5 * S / 2)))
            if body <= 0:
                continue
            t = min(1.0, max(0.0, dy / rp * 0.5 + 0.5))
            g = [top0[q] * (1 - t) + top1[q] * t for q in range(3)]
            rk = 1.0 - min(1.0, max(0.0, (abs(sd + 1.25 * S / 2) - 0.5 * S / 2) / (1.5 * S / 2)))
            col = [g[q] * (1 - rk) + rim[q] * rk for q in range(3)]
            px[i, j] = tuple(int(255 * v) for v in col) + (int(255 * body * fill),)
    base.paste(im, (int(round(cx * S - c)), int(round(cy * S - c))), im)


def draw(g, name, out, annotate, shot, skins=False, pressed=()):
    W, H, top, h = int(g['W']), int(g['H']), g['top'], g['h']
    base = Image.new('RGB', (W * S, H * S), (0, 0, 0))
    R.fill_cover(base, shot, 0, 0, W, top)                                      # the picture, above the strip
    d = ImageDraw.Draw(base, 'RGBA')
    if skins:
        R.fill_cover(base, R.art('panel_bg') or Image.new('RGB', (8, 8), (20, 24, 40)), 0, top, W, H)   # the panel's picture
        d.line([P(0, top), P(W, top)], fill=(255, 255, 255, 46), width=1)
    else:   # Full UI's dark glass (gfx_metal touch_fs kind 9), the accent's hairline along its top
        d.rectangle([P(0, top), P(W, H)], fill=(22, 22, 26, 240))
        d.rectangle([P(0, top), P(W, top + 0.67)], fill=(10, 132, 255, 230))
    # (hot-art) the buttons: crystal's art (skins off or on), each with its stroked outline (fu_strip.h FU_STRIP_STROKE_*)
    # the toggle (the controls put away; held: the layout), in the island's bar at the top left
    side = g['side']
    bar = side >= 52   # (touch.c: TOGGLE + 8) in the island's bar, else the safe area's corner over the picture
    cx, cy = (side * 0.5, 44 + 22) if bar else (side + 16 + 22, 16 + 22)
    d.ellipse([P(cx - 22, cy - 22), P(cx + 22, cy + 22)], fill=(30, 34, 52, 200), outline=(200, 210, 240, 120), width=2)
    text(d, cx, cy, 'pad', 10, wt='regular')
    st = g['stroke']
    # the stick: crystal's mythril bezel at rest in its zone, stroked
    sx, sy, sw, sh = g['stick']
    cx, cy = sx + sw / 2, sy + sh / 2
    br = g['stick_r'] * st['stick_k']
    R.paste_art(base, 'stick_left', cx, cy, br, br)
    ring(d, cx + br * st['stick_ox'], cy + br * st['stick_oy'], br * st['stick_rim'], br * st['stick_rim'], st, 'stick' in pressed)
    # the D-pad: crystal's glass buttons (touch_fs's own look), an arrow each, stroked
    for k, rr in enumerate(g['dpad']):
        c = (rr[0] + rr[2] / 2, rr[1] + rr[3] / 2)
        rb = min(rr[2], rr[3]) / 2 * st['body_k']
        on = ['up', 'down', 'left', 'right'][k] in pressed
        crystal_body(base, c[0], c[1], rb, on)
        dx, dy = [(0, -1), (0, 1), (-1, 0), (1, 0)][k]
        arrow(d, c[0], c[1], rb * 0.3, dx, dy, (236, 233, 255, 245))
        ring(d, c[0], c[1], rb, rb, st, on)
    # the face buttons: crystal's painted gems filling their places (no names: landscape's rule), stroked
    for k, rr in enumerate(g['face']):
        c = (rr[0] + rr[2] / 2, rr[1] + rr[3] / 2)
        hw = min(rr[2], rr[3]) / 2 * st['gem_k']
        on = ['north', 'south', 'west', 'east'][k] in pressed
        R.paste_art(base, ART[k], c[0], c[1], hw, hw)
        if on:   # gfx's sprite brightened 1.4 pressed
            d.ellipse([P(c[0] - hw * 0.7, c[1] - hw * 0.7), P(c[0] + hw * 0.7, c[1] + hw * 0.7)], fill=(255, 255, 255, 50))
        ring(d, c[0], c[1], hw * st['gem_rim'], hw * st['gem_rim'], st, on)
    # Utility over Type: crystal's glass, the name across it, stroked
    for rr, lab in ((g['util'], 'Utility'), (g['type'], 'Type')):
        c = (rr[0] + rr[2] / 2, rr[1] + rr[3] / 2)
        rb = min(rr[2], rr[3]) / 2 * st['body_k']
        on = lab.lower() in pressed
        crystal_body(base, c[0], c[1], rb, on)
        text(d, c[0], c[1], lab, max(9, min(12, rr[2] * 0.22)))
        ring(d, c[0], c[1], rb, rb, st, on)
    # (hot-strip) the Full UI button: crystal's glass body 0.9 of its place, the Kraken's emblem over its label, stroked
    if 'fullui' in g:
        x, y, w, hh = g['fullui']
        c = (x + w / 2, y + hh / 2)
        rb = min(w, hh) / 2 * st['kraken_k']
        crystal_body(base, c[0], c[1], rb, 'fullui' in pressed)
        em = os.path.join(MAIN, 'stage', 'ashita', 'addons', 'fullui', 'art', 'brand_kraken.png')
        if os.path.exists(em):
            k = w / 2 * 0.62
            im = Image.open(em).convert('RGBA').resize((int(k * 2 * S), int(k * 2 * S)), Image.LANCZOS)
            base.paste(im, (int((c[0] - k) * S), int((c[1] - hh / 2 * 0.2 - k) * S)), im)
        text(d, c[0], c[1] + hh / 2 * 0.62, 'Full UI', max(8, min(11, w * 0.2)))
        ring(d, c[0], c[1], rb, rb, st, 'fullui' in pressed)
    # the band: its bar (dots, TP) and one row of tiles (xi_strip's grid, fu_strip_grid's numbers)
    bx, by, bw, bh = g['band']
    tx, ty, tw, th = g['tiles']
    rows = (len(TILES) + g['cols'] - 1) // g['cols']
    dx = tx + 4
    for i in range(rows):
        on = i == 0
        d.rounded_rectangle([P(dx, ty - 13), P(dx + (10 if on else 4), ty - 9)], radius=2 * S, fill=(255, 207, 107, 255) if on else (86, 102, 156, 255))
        dx += 13 if on else 7
    text(d, dx + 6, ty - 11, 'TP 1240', 11, fill=(255, 207, 107, 255), anchor='lm')
    cw, ch = g['tile_w'], g['tile_h']
    y0 = ty + max(0, (th - ch) // 2)
    for i in range(g['cols']):
        x0 = tx + i * (cw + 3)
        R.paste_art(base, 'tile_normal', x0 + cw / 2, y0 + ch / 2, cw / 2, ch / 2)
        box(d, (x0, y0, cw, ch), (18, 22, 40, 120), 6, outline=(170, 190, 240, 120), width=1)
        lab = TILES[i]
        size = 9
        while R.font(size, 'semibold').getlength(lab) > (cw - 4) * S and size > 6:
            size -= 0.5
        if R.font(size, 'semibold').getlength(lab) > (cw - 4) * S:
            lab = lab.split(' ')[0][:6] + '.'
        text(d, x0 + cw / 2, y0 + ch - 9, lab, size)
        d.ellipse([P(x0 + cw / 2 - cw * 0.26, y0 + ch * 0.38 - cw * 0.26), P(x0 + cw / 2 + cw * 0.26, y0 + ch * 0.38 + cw * 0.26)], fill=(90, 110, 170, 150))
    if annotate:
        red, mono = (255, 90, 90, 230), 'regular'
        def note(rr, s, below=False):
            x, y, w, hh = rr
            d.rectangle([P(x, y), P(x + w, y + hh)], outline=red, width=2)
            text(d, x + w / 2, (y - 7) if not below else (y + hh + 7), s, 9, fill=(255, 220, 220, 255), wt=mono)
        note(g['stick'], 'stick %dx%d' % (sw, sh))
        for rr in g['dpad'] + g['face'] + [g['util'], g['type']] + ([g['fullui']] if 'fullui' in g else []):
            d.rectangle([P(rr[0], rr[1]), P(rr[0] + rr[2], rr[1] + rr[3])], outline=red, width=2)
        note(g['dpad'][0], '%d pt' % g['r'])
        note(g['face'][0], '%d pt' % g['r'])
        note((tx, y0, cw, ch), 'tile %dx%d' % (cw, ch))
        d.rectangle([P(bx, by), P(bx + bw, by + bh)], outline=(255, 200, 80, 200), width=2)
        text(d, 8, top - 16, '%s %dx%d: strip %d pt = %.1f%% (1/%.2f) of the height; picture %dx%d; band %d tiles a row' % (
            name, W, H, h, 100.0 * h / H, H / h, W, top, g['cols']), 12, fill=(255, 235, 200, 255), anchor='lm', wt=mono)
    base.save(out)
    return out


def main():
    args = sys.argv[1:]
    out_dir = args[0] if args and not args[0].startswith('--') else os.path.join(TREE, 'shots')
    annotate = '--annotate' in args
    skins = '--skins' in args
    bd = 'lighting2.jpg:dark'
    if '--backdrop' in args:
        bd = args[args.index('--backdrop') + 1]
    path, _, mode = bd.partition(':')
    if not os.path.isabs(path) and not os.path.exists(os.path.join(TREE, 'screenshots', path)):
        bd = os.path.join(MAIN, 'screenshots', path) + (':' + mode if mode else '')
    shot = R.load_shot(bd)
    os.makedirs(out_dir, exist_ok=True)
    pressed = tuple(args[args.index('--press') + 1].split(',')) if '--press' in args else ()
    geo = geometry()
    st = stroke()
    for name, g in geo.items():
        g['stroke'] = st
        for ann in ([False, True] if annotate else [False]):
            out = os.path.join(out_dir, 'strip_%s%s.png' % (name, '_annotated' if ann else ''))
            draw(g, name, out, ann, shot, skins, pressed)
            print(out)
            if '--closeup' in args and not ann:   # the face diamond and Utility / Type, enlarged
                f = g['face']
                x0, y0 = min(r[0] for r in f) - 10, g['top'] + 1
                x1, y1 = g['util'][0] + g['util'][2] + 8, g['top'] + g['h']
                im = Image.open(out).crop((int(x0 * S), int(y0 * S), int(x1 * S), int(y1 * S)))
                im = im.resize((im.width * 3, im.height * 3), Image.LANCZOS)
                cu = out.replace('.png', '_face_closeup.png')
                im.save(cu)
                print(cu)


if __name__ == '__main__':
    main()
