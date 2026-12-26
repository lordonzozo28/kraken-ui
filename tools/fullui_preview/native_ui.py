"""native_ui.py: (round 17, step 2) stand-ins for iOS's own controls (host/ios_native.m) in the previews, drawn from
the spec the layer sent (geo.nat: the last frame's; geo.nat_all: every frame of the state, for a list's rows and a
one-shot menu or alert). Drawn after everything else: UIKit's views are over the Metal view, the pad included.
They follow iOS's dark look (systemGray fills, the inset grouped list, UIMenu's platter, UIAlertController) but are
stand-ins: iOS draws the real ones. SF Symbols are drawn as plain shapes."""
import math
import os
from PIL import Image, ImageDraw, ImageFilter

import render
from render import P, font, rounded

S = render.S
LABEL = (255, 255, 255, 255)
LABEL2 = (235, 235, 245, 153)
LABEL3 = (235, 235, 245, 77)
FILL = (118, 118, 128, 61)
GROUPED = (28, 28, 30, 255)
ELEV = (44, 44, 46, 255)
SEP = (84, 84, 88, 150)
TINT = (10, 132, 255, 255)
RED = (255, 69, 58, 255)


def parse(text):
    """the spec's lines -> pieces in order: (kind, fields, sub lines)"""
    out = []
    for line in (text or '').split('\n'):
        if not line:
            continue
        f = line.split('\t')
        if f[0] in ('i', 'a', 's', 'r', 'm', 'b') and out:
            out[-1][2].append(f)
        else:
            out.append((f[0], f, []))
    return out


def num(f, i):
    try:
        return float(f[i])
    except (IndexError, ValueError):
        return 0.0


def symbol(d, name, cx, cy, s, col):
    """an SF Symbol as a plain shape (a stand-in)"""
    w = max(1, int(s * 0.12 * S))
    n = name or ''
    if n.startswith('sf:'):
        n = n[3:]
    if 'magnifyingglass' in n or n == 'search':
        r = s * 0.3
        d.ellipse([P((cx - r - s * 0.08, cy - r - s * 0.08)), P((cx + r - s * 0.08, cy + r - s * 0.08))], outline=col, width=w)
        d.line([P((cx + r * 0.55, cy + r * 0.55)), P((cx + s * 0.42, cy + s * 0.42))], fill=col, width=w)
    elif n.startswith('xmark'):
        k = s * 0.28
        d.line([P((cx - k, cy - k)), P((cx + k, cy + k))], fill=col, width=w)
        d.line([P((cx - k, cy + k)), P((cx + k, cy - k))], fill=col, width=w)
    elif n.startswith('pin'):
        d.ellipse([P((cx - s * 0.2, cy - s * 0.42)), P((cx + s * 0.2, cy - s * 0.02))], fill=col if 'fill' in n else None, outline=col, width=w)
        d.line([P((cx, cy)), P((cx, cy + s * 0.42))], fill=col, width=w)
        if 'slash' in n:
            d.line([P((cx - s * 0.35, cy - s * 0.4)), P((cx + s * 0.35, cy + s * 0.4))], fill=col, width=w)
    elif n == 'checkmark' or n == 'check':
        d.line([P((cx - s * 0.3, cy)), P((cx - s * 0.08, cy + s * 0.25)), P((cx + s * 0.32, cy - s * 0.3))], fill=col, width=w, joint='curve')
    elif 'plus' in n or 'minus' in n:
        r = s * 0.4
        d.ellipse([P((cx - r, cy - r)), P((cx + r, cy + r))], outline=col, width=w)
        d.line([P((cx - r * 0.5, cy)), P((cx + r * 0.5, cy))], fill=col, width=w)
        if 'plus' in n:
            d.line([P((cx, cy - r * 0.5)), P((cx, cy + r * 0.5))], fill=col, width=w)
    elif 'arrow' in n:
        d.line([P((cx, cy + s * 0.35)), P((cx, cy - s * 0.3))], fill=col, width=w)
        d.line([P((cx - s * 0.22, cy - s * 0.08)), P((cx, cy - s * 0.32)), P((cx + s * 0.22, cy - s * 0.08))], fill=col, width=w)
        if 'line' in n:
            d.line([P((cx - s * 0.3, cy - s * 0.42)), P((cx + s * 0.3, cy - s * 0.42))], fill=col, width=w)
    elif 'shield' in n:
        pts = [(cx - s * 0.3, cy - s * 0.32), (cx + s * 0.3, cy - s * 0.32), (cx + s * 0.28, cy + s * 0.05), (cx, cy + s * 0.4), (cx - s * 0.28, cy + s * 0.05)]
        d.polygon([P(p) for p in pts], outline=col, width=w)
    elif 'diamond' in n:
        pts = [(cx, cy - s * 0.4), (cx + s * 0.3, cy), (cx, cy + s * 0.4), (cx - s * 0.3, cy)]
        d.polygon([P(p) for p in pts], outline=col, width=w)
    elif 'vial' in n:
        rounded(d, P((cx - s * 0.16, cy - s * 0.4)), P((cx + s * 0.16, cy + s * 0.4)), None, s * 0.16 * S, outline=col, width=w)
    elif 'info' in n:
        r = s * 0.4
        d.ellipse([P((cx - r, cy - r)), P((cx + r, cy + r))], outline=col, width=w)
        d.line([P((cx, cy - s * 0.05)), P((cx, cy + s * 0.22))], fill=col, width=w)
        d.ellipse([P((cx - s * 0.04, cy - s * 0.2)), P((cx + s * 0.04, cy - s * 0.12))], fill=col)
    elif 'hand' in n:
        d.ellipse([P((cx - s * 0.12, cy - s * 0.4)), P((cx + s * 0.12, cy - s * 0.16))], outline=col, width=w)
        rounded(d, P((cx - s * 0.28, cy - s * 0.1)), P((cx + s * 0.28, cy + s * 0.4)), None, s * 0.12 * S, outline=col, width=w)
    else:  # a box (shippingbox, square.grid, sparkles...)
        rounded(d, P((cx - s * 0.32, cy - s * 0.3)), P((cx + s * 0.32, cy + s * 0.32)), None, s * 0.08 * S, outline=col, width=w)
        d.line([P((cx - s * 0.32, cy - s * 0.08)), P((cx + s * 0.32, cy - s * 0.08))], fill=col, width=w)


def material(cv, x0, y0, x1, y1, r, tint=(37, 37, 40, 200)):
    """UIBlurEffect systemMaterialDark: what is under it blurred and tinted, rounded"""
    box = (int(x0 * S), int(y0 * S), int(x1 * S), int(y1 * S))
    if box[2] <= box[0] or box[3] <= box[1]:
        return
    region = cv.base.crop(box).filter(ImageFilter.GaussianBlur(14 * S / 2))
    over = Image.new('RGBA', region.size, tint)
    region = Image.alpha_composite(region.convert('RGBA'), over)
    mask = Image.new('L', region.size, 0)
    ImageDraw.Draw(mask).rounded_rectangle([0, 0, region.size[0] - 1, region.size[1] - 1], radius=int(r * S), fill=255)
    cv.base.paste(region.convert('RGB'), box, mask)


def search(cv, f):
    d = cv.d
    x, y, w, h = num(f, 2), num(f, 3), num(f, 4), num(f, 5)
    ph, text = f[6] if len(f) > 6 else '', f[7] if len(f) > 7 else ''
    rounded(d, P((x, y)), P((x + w, y + h)), (58, 58, 62, 255), 10 * S)
    symbol(d, 'magnifyingglass', x + 16, y + h / 2, 15, LABEL2)
    fs = 16 if h >= 32 else 15
    d.text(P((x + 30, y + h / 2)), text or ph, font=font(fs, 'regular'), fill=LABEL if text else LABEL2, anchor='lm')
    if text:
        d.ellipse([P((x + w - 22, y + h / 2 - 8)), P((x + w - 6, y + h / 2 + 8))], fill=(142, 142, 147, 255))
        symbol(d, 'xmark', x + w - 14, y + h / 2, 9, (44, 44, 46, 255))


def load_icon(spec, px):
    if spec.startswith('file:') and os.path.exists(spec[5:]):
        try:
            return Image.open(spec[5:]).convert('RGBA').resize((px, px), Image.LANCZOS)
        except OSError:
            return None
    return None


def grid(cv, f, rows_spec):
    """a 'page' or 'grid' collection view: sections side by side (page), round icons on the pitch, a header each"""
    d = cv.d
    x, y, w, h = num(f, 2), num(f, 3), num(f, 4), num(f, 5)
    p = num(f, 7) or 46
    page = f[6] == 'page'
    nrows = max(1, int((h - 22) / p))
    cx0 = x
    for sec, rows in rows_spec:
        if cx0 >= x + w:
            break
        d.text(P((cx0 + 4, y + 4)), (sec or '').upper(), font=font(11, 'semibold'), fill=LABEL2, anchor='la')
        for i, r in enumerate(rows):
            col, row = (i // nrows, i % nrows) if page else (i % max(1, int(w / p)), i // max(1, int(w / p)))
            cx, cy = cx0 + col * p + p / 2, y + 22 + row * p + p / 2
            if cx > x + w:
                break
            s = p * 0.78
            im = load_icon(r[5] if len(r) > 5 else '', int(s * S))
            if im is not None:
                m = Image.new('L', im.size, 0)
                ImageDraw.Draw(m).ellipse([0, 0, im.size[0] - 1, im.size[1] - 1], fill=255)
                cv.base.paste(im.convert('RGB'), (int((cx - s / 2) * S), int((cy - s / 2) * S)), m)
            else:
                d.ellipse([P((cx - s / 2, cy - s / 2)), P((cx + s / 2, cy + s / 2))], fill=(64, 64, 68, 255))
                d.text(P((cx, cy)), (r[2] if len(r) > 2 else '?')[:2], font=font(12, 'semibold'), fill=LABEL, anchor='mm')
            if 'c' in (r[6] if len(r) > 6 else ''):
                d.ellipse([P((cx + s * 0.22, cy - s * 0.5)), P((cx + s * 0.5 + 4, cy - s * 0.22 + 4))], fill=TINT)
                symbol(d, 'checkmark', cx + s * 0.36 + 2, cy - s * 0.36 + 2, 10, LABEL)
        ncols = (len(rows) + nrows - 1) // nrows if page else 0
        cx0 += (ncols * p + 12) if page else w
    # the stand-in's mark (drag to reorder is iOS's own)
    d.text(P((x + w - 4, y + 4)), 'UICollectionView', font=font(8, 'regular'), fill=LABEL3, anchor='ra')


def list_inset(cv, f, rows_spec):
    d = cv.d
    x, y, w, h = num(f, 2), num(f, 3), num(f, 4), num(f, 5)
    inset = f[6] == 'inset'
    m = 16 if inset else 0
    cy = y + (6 if inset else 0)
    for sec, rows in rows_spec:
        if sec:
            d.text(P((x + m + 4, cy + 6)), sec.upper(), font=font(12, 'regular'), fill=LABEL2, anchor='la')
            cy += 26
        top = cy
        for i, r in enumerate(rows):
            sub = r[3] if len(r) > 3 else ''
            rh = 58 if sub else 44
            if cy > y + h:
                break
            rounded(d, P((x + m, cy)), P((x + w - m, cy + rh)), GROUPED, (10 if inset else 0) * S,
                    flags=0 if len(rows) == 1 else (48 if i == 0 else (192 if i == len(rows) - 1 else 256)))
            ix = x + m + 16
            symbol(d, r[5] if len(r) > 5 else '', ix + 12, cy + rh / 2, 20, TINT)
            tx = ix + 40
            trailing = r[4] if len(r) > 4 else ''
            flags = r[6] if len(r) > 6 else ''
            if sub:
                d.text(P((tx, cy + 10)), r[2], font=font(16, 'regular'), fill=LABEL, anchor='la')
                d.text(P((tx, cy + 33)), sub, font=font(13, 'regular'), fill=LABEL2, anchor='la')
            else:
                d.text(P((tx, cy + rh / 2)), r[2], font=font(16, 'regular'), fill=LABEL, anchor='lm')
            rx = x + w - m - 16
            if 'c' in flags:
                symbol(d, 'checkmark', rx - 6, cy + rh / 2, 14, TINT)
                rx -= 26
            if trailing:
                d.text(P((rx, cy + rh / 2)), trailing, font=font(16, 'regular'), fill=LABEL2, anchor='rm')
            if i < len(rows) - 1:
                d.line([P((tx, cy + rh - 0.5)), P((x + w - m, cy + rh - 0.5))], fill=SEP, width=1)
            cy += rh
        cy += 12
        if cy > y + h:
            break
    # cut at the view's foot as a scroll view is
    d.text(P((x + w - m - 2, y + h - 10)), 'UICollectionView (list)', font=font(8, 'regular'), fill=LABEL3, anchor='rb')


def panel(cv, f):
    d = cv.d
    x, y, w, h = num(f, 2), num(f, 3), num(f, 4), num(f, 5)
    hx, hy, hw, hh = num(f, 7), num(f, 8), num(f, 9), num(f, 10)
    head = (hy - y) if hh > 0 else 44
    material(cv, x, y, x + w, y + head, 22)  # (r17f) the host's glass ends where the hole (the drawn page) starts
    d.text(P((x + 16, y + head / 2)), f[6], font=font(17, 'semibold'), fill=LABEL, anchor='lm')
    bx = x + w - 12
    for b in reversed((f[11] if len(f) > 11 else '').split(',')):
        if ':' not in b:
            continue
        sym = b.split(':')[0]
        bx -= 30
        d.ellipse([P((bx, y + head / 2 - 15)), P((bx + 30, y + head / 2 + 15))], fill=(118, 118, 128, 90))
        symbol(d, sym, bx + 15, y + head / 2, 14, LABEL2)
        bx -= 6


def menu(cv, W, H, f, items):
    d = cv.d
    x, y, w, h = num(f, 2), num(f, 3), num(f, 4), num(f, 5)
    title = f[6] if len(f) > 6 else ''
    mw = 250
    rh = 44
    n = len(items)
    mh = n * rh + (28 if title else 0) + sum(8 for it in items if '-' in (it[4] if len(it) > 4 else ''))
    mx = min(max(8, x + w / 2 - mw / 2), W - 8 - mw)
    my = y + h + 8 if y + h + 8 + mh < H - 20 else max(50, y - 8 - mh)
    # the source lifted a little (iOS: the element stays, the rest dims slightly)
    d.rectangle([0, 0, W * S, H * S], fill=(0, 0, 0, 40))
    material(cv, mx, my, mx + mw, my + mh, 13, tint=(30, 30, 32, 215))
    cy = my
    if title:
        d.text(P((mx + 16, cy + 14)), title, font=font(13, 'regular'), fill=LABEL2, anchor='lm')
        cy += 28
        d.line([P((mx, cy)), P((mx + mw, cy))], fill=SEP, width=1)
    for i, it in enumerate(items):
        fl = it[4] if len(it) > 4 else ''
        if '-' in fl:
            d.rectangle([P((mx, cy)), P((mx + mw, cy + 8))], fill=(0, 0, 0, 60))
            cy += 8
        col = RED if 'd' in fl else (LABEL3 if 'x' in fl else LABEL)
        lx = mx + 16
        if 'c' in fl:
            symbol(d, 'checkmark', mx + 18, cy + rh / 2, 14, LABEL)
        if any('c' in (j[4] if len(j) > 4 else '') for j in items):
            lx = mx + 40
        d.text(P((lx, cy + rh / 2)), it[2], font=font(17, 'regular'), fill=col, anchor='lm')
        if len(it) > 3 and it[3]:
            symbol(d, it[3], mx + mw - 24, cy + rh / 2, 18, col)
        cy += rh
        if i < n - 1:
            d.line([P((mx, cy)), P((mx + mw, cy))], fill=SEP, width=1)


def alert(cv, W, H, f, acts):
    d = cv.d
    d.rectangle([0, 0, W * S, H * S], fill=(0, 0, 0, 102))
    aw = 270
    title, msg = f[3] if len(f) > 3 else '', f[4] if len(f) > 4 else ''
    th = 20 + 22 + (20 if msg else 0) + 18
    ah = th + 44
    ax, ay = (W - aw) / 2, (H - ah) / 2
    material(cv, ax, ay, ax + aw, ay + ah, 14, tint=(40, 40, 42, 225))
    d.text(P((ax + aw / 2, ay + 20 + 10)), title, font=font(17, 'semibold'), fill=LABEL, anchor='mm')
    if msg:
        d.text(P((ax + aw / 2, ay + 20 + 22 + 10)), msg, font=font(13, 'regular'), fill=LABEL, anchor='mm')
    by = ay + th
    d.line([P((ax, by)), P((ax + aw, by))], fill=SEP, width=1)
    n = max(1, len(acts))
    bw = aw / n
    for i, a in enumerate(acts):
        kind = a[3] if len(a) > 3 else 'default'
        col = RED if kind == 'destructive' else TINT
        d.text(P((ax + bw * i + bw / 2, by + 22)), a[2], font=font(17, 'semibold' if kind == 'cancel' else 'regular'), fill=col, anchor='mm')
        if i > 0:
            d.line([P((ax + bw * i, by)), P((ax + bw * i, by + 44))], fill=SEP, width=1)


def draw(cv, W, H, last, every, layouts=None):
    """every native piece of the state over the picture: kept ones from the last frame, a list's rows from the last
    frame that sent them, a menu or alert sent in any of the state's frames"""
    rows_of = {}
    oneshot = []
    for kind, f, sub in parse(every):
        if kind == 'list' and sub:
            secs = []
            for s in sub:
                if s[0] == 's':
                    secs.append([s[2] if len(s) > 2 else '', []])
                elif s[0] == 'r' and secs:
                    secs[-1][1].append(s)
            rows_of[f[1]] = secs
        elif kind in ('menu', 'alert', 'record'):
            oneshot.append((kind, f, sub))
    for kind, f, sub in parse(last):
        if kind == 'panel':
            panel(cv, f)
    for kind, f, sub in parse(last):
        if kind == 'bar':
            bar(cv, f, sub)
    for kind, f, sub in parse(last):
        if kind == 'search':
            search(cv, f)
        elif kind == 'list':
            secs = rows_of.get(f[1], [])
            lay = (layouts or {}).get(f[1])
            if f[6] in ('rows', 'grid') and lay:
                rows_or_grid(cv, f, secs, lay)  # (r17f) drawn from N.layout's geometry (the host's numbers)
            elif f[6] in ('page', 'grid'):
                grid(cv, f, secs)
            else:
                list_inset(cv, f, secs)
    for kind, f, sub in oneshot:
        if kind == 'menu':
            menu(cv, W, H, f, sub)
        elif kind == 'record':
            record(cv, W, H, f, sub)
        else:
            alert(cv, W, H, f, sub)


# ---- (r17f) compact rows, the vertical grid, the item's record, the action bar ----
# (this Pillow draws text opaque whatever the fill's alpha: the secondary and disabled greys pre-blended on the dark)
TXT2 = (152, 152, 158, 255)
TXT3 = (102, 102, 108, 255)
BADGE = {'E': (10, 132, 255), 'Rare': (255, 159, 10), 'Ex': (255, 69, 58), 'Aug': (100, 210, 255)}  # (r17f panels: Rare orange, the conventions'; host request: badge_colour systemOrangeColor)
YELLOW = (255, 214, 10, 255)


def picture(spec, px):
    """an image spec as the host reads it: item:<id> (the game's picture: res/item_<id>.png), file:<path>"""
    if spec.startswith('item:'):
        p = os.path.join(render.RES, 'item_' + spec[5:] + '.png')
        if os.path.exists(p):
            return Image.open(p).convert('RGBA').resize((px, px), Image.LANCZOS)
        return None
    return load_icon(spec, px)


def badges(d, names, rx, cy, size=9.5):
    """small capsules right to left from rx; returns the width used"""
    used = 0
    for n in reversed([b for b in names if b]):
        c = BADGE.get(n, (142, 142, 147))
        f = font(size, 'bold')
        tw = f.getlength(n) / S
        bw = tw + 8
        x = rx - used - bw
        rounded(d, P((x, cy - 8)), P((x + bw, cy + 8)), c + (52,), 4 * S)
        d.text(P((x + bw / 2, cy)), n, font=f, fill=c + (255,), anchor='mm')
        used += bw + 4
    return used


def rows_or_grid(cv, f, secs, lay):
    x, y, w, h = num(f, 2), num(f, 3), num(f, 4), num(f, 5)
    kind = f[6]
    geo = lay.get('geo') or {}
    rowmap = {}
    for _, rows in secs:
        for r in rows:
            rowmap[r[1]] = r
    # drawn on a layer of the list's own size, then cut to its bounds (a scroll view clips)
    lw, lh = int(w * S), int(h * S)
    if lw <= 0 or lh <= 0:
        return
    layer = Image.new('RGBA', (lw, lh), (0, 0, 0, 0))
    d = ImageDraw.Draw(layer, 'RGBA')
    cells = geo.get('cells') or []
    if kind == 'rows':
        # the groups' backgrounds: each run of cells between headers / gaps
        groups, cur = [], []
        for c in cells:
            if cur and abs(c[1] - (cur[-1][1] + cur[-1][3])) > 0.5:
                groups.append(cur)
                cur = []
            cur.append(c)
        if cur:
            groups.append(cur)
        for gcells in groups:
            a, b = gcells[0], gcells[-1]
            rounded(d, P((a[0], a[1])), P((a[0] + a[2], b[1] + b[3])), GROUPED, 10 * S)
            for k, c in enumerate(gcells):
                r = rowmap.get(c[4])
                if r is None:
                    continue
                cx, cy, cw, ch = c[0], c[1], c[2], c[3]
                flags = r[6] if len(r) > 6 else ''
                lx = cx + 10
                if 's' in flags:
                    on = 'c' in flags
                    d.ellipse([P((lx, cy + ch / 2 - 10)), P((lx + 20, cy + ch / 2 + 10))], fill=TINT if on else None, outline=TINT if on else TXT3, width=int(1.5 * S))
                    if on:
                        symbol(d, 'checkmark', lx + 10, cy + ch / 2, 11, LABEL)
                    lx += 28
                isz = 26 if ch >= 38 else 24
                im = picture(r[5] if len(r) > 5 else '', int(isz * S))
                if im is not None:
                    m = Image.new('L', im.size, 0)
                    ImageDraw.Draw(m).rounded_rectangle([0, 0, im.size[0] - 1, im.size[1] - 1], radius=int(5 * S), fill=255)
                    layer.paste(im, (int(lx * S), int((cy + (ch - isz) / 2) * S)), Image.composite(im.split()[3], Image.new('L', im.size, 0), m))
                tx = lx + (isz + 10 if im is not None else 6)
                trailing = r[4] if len(r) > 4 else ''
                rx = cx + cw - 12
                fs = 15 if ch >= 38 else 14
                if trailing:
                    tf = font(14, 'regular')
                    d.text(P((rx, cy + ch / 2)), trailing, font=tf, fill=TXT2, anchor='rm')
                    rx -= tf.getlength(trailing) / S + 8
                bw = badges(d, (r[3] if len(r) > 3 else '').split(','), rx, cy + ch / 2)
                nf = font(fs, 'regular')
                name = r[2]
                room = rx - bw - 6 - tx
                while name and nf.getlength(name) / S > room:
                    name = name[:-2] + '…' if len(name) > 2 else ''
                d.text(P((tx, cy + ch / 2)), name, font=nf, fill=LABEL, anchor='lm')
                if k < len(gcells) - 1:
                    d.line([P((tx, cy + ch - 0.5)), P((cx + cw, cy + ch - 0.5))], fill=SEP, width=1)
    else:
        for hd in geo.get('heads') or []:
            d.text(P((hd[0], hd[1] + 5)), (hd[4] or '').upper(), font=font(11, 'semibold'), fill=TXT2, anchor='la')
        for c in cells:
            r = rowmap.get(c[4])
            if r is None:
                continue
            p = c[2]
            s = p * 0.78
            cx, cy = c[0] + p / 2, c[1] + p / 2
            im = picture(r[5] if len(r) > 5 else '', int(s * S))
            if im is not None:
                m = Image.new('L', im.size, 0)
                ImageDraw.Draw(m).ellipse([0, 0, im.size[0] - 1, im.size[1] - 1], fill=255)
                layer.paste(im, (int((cx - s / 2) * S), int((cy - s / 2) * S)), Image.composite(im.split()[3], Image.new('L', im.size, 0), m))
            else:
                d.ellipse([P((cx - s / 2, cy - s / 2)), P((cx + s / 2, cy + s / 2))], fill=(64, 64, 68, 255))
            if 'c' in (r[6] if len(r) > 6 else ''):
                d.ellipse([P((cx + s * 0.22, cy - s * 0.5)), P((cx + s * 0.5 + 4, cy - s * 0.22 + 4))], fill=TINT)
                symbol(d, 'checkmark', cx + s * 0.36 + 2, cy - s * 0.36 + 2, 10, LABEL)
    d.text(P((w - 4, h - 3)), 'UICollectionView', font=font(8, 'regular'), fill=TXT3, anchor='rb')
    cv.base.paste(layer.convert('RGB'), (int(x * S), int(y * S)), layer)


def bar(cv, f, buttons):
    """UIToolbar at the list's foot: the count, then its buttons (a disabled one grey)"""
    d = cv.d
    x, y, w, h = num(f, 2), num(f, 3), num(f, 4), num(f, 5)
    material(cv, x, y, x + w, y + h, 12, tint=(44, 44, 46, 235))
    d.text(P((x + 14, y + h / 2)), f[6] if len(f) > 6 else '', font=font(13, 'semibold'), fill=LABEL, anchor='lm')
    bx = x + w - 10
    for b in reversed(buttons):
        fl = b[4] if len(b) > 4 else ''
        col = TXT3 if 'x' in fl else (RED if 'd' in fl else TINT)
        tf = font(14, 'semibold')
        tw = tf.getlength(b[2]) / S
        d.text(P((bx, y + h / 2)), b[2], font=tf, fill=col, anchor='rm')
        bx -= tw + 16


def record(cv, W, H, f, acts):
    """the item's own record: a sheet from the foot (medium detent): grabber, picture, name, badges, where; its words;
    the actions as an inset list, a disabled one grey with its reason under it, Drop red"""
    d = cv.d
    d.rectangle([0, 0, W * S, H * S], fill=(0, 0, 0, 96))
    title, sub, img, body, bdg = (f[2:7] + [''] * 5)[:5]
    rows = []
    for a in acts:
        a = a + [''] * 7
        rows.append(a)
    rh = 44
    words = []
    if body:
        tf = font(13, 'regular')
        cur = ''
        for wd in body.split():
            t = (cur + ' ' + wd).strip()
            if tf.getlength(t) / S > min(W, 520) - 48 and cur:
                words.append(cur)
                cur = wd
            else:
                cur = t
        if cur:
            words.append(cur)
        words = words[:4]
    sh = 14 + 56 + len(words) * 17 + 12 + sum(rh + (14 if r[5] and 'x' in r[4] else 0) + (8 if '-' in r[4] else 0) for r in rows) + 30
    sw = min(W, 520)
    sx = (W - sw) / 2
    sy = max(60, H - sh)
    material(cv, sx, sy, sx + sw, H + 20, 22, tint=(28, 28, 30, 245))
    d.rounded_rectangle([P((sx + sw / 2 - 18, sy + 5)), P((sx + sw / 2 + 18, sy + 10))], radius=3 * S, fill=(120, 120, 128, 160))
    y = sy + 18
    im = picture(img, int(40 * S))
    tx = sx + 20
    if im is not None:
        cv.base.paste(im.convert('RGB'), (int(tx * S), int(y * S)), im)
        tx += 52
    d.text(P((tx, y + 2)), title, font=font(17, 'semibold'), fill=LABEL, anchor='la')
    badges(d, bdg.split(','), sx + sw - 54, y + 11)
    d.text(P((tx, y + 25)), sub, font=font(13, 'regular'), fill=TXT2, anchor='la')
    d.ellipse([P((sx + sw - 46, y - 4)), P((sx + sw - 16, y + 26))], fill=(118, 118, 128, 90))
    symbol(d, 'xmark', sx + sw - 31, y + 11, 12, TXT2)
    y += 54
    for ln in words:
        d.text(P((sx + 20, y)), ln, font=font(13, 'regular'), fill=TXT2, anchor='la')
        y += 17
    y += 10
    gx0, gx1 = sx + 16, sx + sw - 16
    for i, r in enumerate(rows):
        fl, reason = r[4], r[5]
        if '-' in fl:
            y += 8
        h = rh + (14 if reason and 'x' in fl else 0)
        first = i == 0 or '-' in fl
        last = i == len(rows) - 1 or '-' in (rows[i + 1][4] if i + 1 < len(rows) else '')
        rounded(d, P((gx0, y)), P((gx1, y + h)), ELEV, 10 * S, flags=0 if (first and last) else (48 if first else (192 if last else 256)))
        dis = 'x' in fl
        col = TXT3 if dis else (RED if 'd' in fl else LABEL)
        symbol(d, r[3], gx0 + 22, y + 22, 18, TXT3 if dis else (RED if 'd' in fl else TINT))
        d.text(P((gx0 + 44, y + 22)), r[2], font=font(16, 'regular'), fill=col, anchor='lm')
        if reason and dis:
            d.text(P((gx0 + 44, y + 37)), reason, font=font(11, 'regular'), fill=TXT3, anchor='lm')
        if not last:
            d.line([P((gx0 + 44, y + h - 0.5)), P((gx1, y + h - 0.5))], fill=SEP, width=1)
        y += h
    d.text(P((gx1, min(H - 6, y + 14))), 'UISheetPresentationController', font=font(8, 'regular'), fill=TXT3, anchor='ra')
