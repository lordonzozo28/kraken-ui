"""render.py: draws the Full UI preview recordings (run.lua's JSON) as PNGs @2x, the way ImGui would
(rounded rects, lines, circles, text in the system font's regular / semibold / bold), on the iPhone Duo
screen as the app lays it out (run.lua's port of host/touch.c): a game screenshot in the picture, the
band at its true rect, the page tabs as gui.cpp's segmented control, and under the band the utility row
and the pad drawn with the app's own crystal art (assets/crystal) over panel_bg. Icons are the game's
own (res/, from resdump) when there, else none. Also writes one contact sheet per page (both screens
side by side) and an audit of tap targets under 40 pt.

Usage: python3 render.py <rec_dir> <out_dir>      (Pillow; preview tooling only)
The system font is read from /System/Library/Fonts for rendering only; it is not copied anywhere.
"""
import json, math, os, sys, glob, hashlib
from PIL import Image, ImageDraw, ImageFont

S = int(os.environ.get('FULLUI_S', '2'))  # @2x (FULLUI_S=3: the bottom's close-ups)
HERE = os.path.dirname(os.path.abspath(__file__))
ROOT = os.path.join(HERE, '..', '..')
ART = os.path.join(ROOT, 'assets', 'crystal')
RES = os.path.join(HERE, 'res')
SHOT = os.environ.get('FULLUI_BG') or os.path.join(ROOT, 'screenshots', 'lighting.jpg')
XI_DIR = os.environ.get('XI_ICONS') or os.path.expanduser('~/Git/xoa-phone-push/ashita/addons/libs/xi_icons')
FONT = '/System/Library/Fonts/SFNS.ttf'
VAR = {'regular': 'Regular', 'semibold': 'Semibold', 'bold': 'Bold', 'band': 'Bold'}
_fonts = {}
_m = ImageFont.truetype(FONT, 1000)
_m.set_variation_by_name('Bold')
ASC, DESC = _m.getmetrics()


# (r17m) Japanese as the phone has it: Hiragino Sans merged after the UI font (W3 for regular, W6 for the bolder)
CJK = {'regular': '/System/Library/Fonts/ヒラギノ角ゴシック W3.ttc', 'bold': '/System/Library/Fonts/ヒラギノ角ゴシック W6.ttc'}
_cjk = {}


def cjk_font(size, weight='bold'):
    k = (round(size * S * 4) / 4, 'regular' if weight == 'regular' else 'bold')
    f = _cjk.get(k)
    if f is None:
        f = ImageFont.truetype(CJK[k[1]], max(1, int(round(k[0]))))
        _cjk[k] = f
    return f


def is_cjk(ch):
    o = ord(ch)
    return o >= 0x2E80 and o != 0xFFFD


def runs(text):
    out, cur, kind = [], '', None
    for ch in text:
        k = is_cjk(ch)
        if kind is not None and k != kind:
            out.append((kind, cur))
            cur = ''
        cur, kind = cur + ch, k
    if cur:
        out.append((kind, cur))
    return out


def draw_text(d, pos, text, size, wt, fill):
    """text at pos (left, baseline); a run of Japanese in Hiragino, the rest in the UI font"""
    if not any(is_cjk(ch) for ch in text):
        d.text(pos, text, font=font(size, wt), fill=fill, anchor='ls')
        return
    x, y = pos
    for k, t in runs(text):
        f = cjk_font(size, wt) if k else font(size, wt)
        d.text((x, y), t, font=f, fill=fill, anchor='ls')
        x += f.getlength(t)


def font(size, weight='bold'):
    """an ImGui pixel-height size (pt) as a Pillow font @2x, in a weight"""
    k = (round(size * S * 4) / 4, weight)
    f = _fonts.get(k)
    if f is None:
        em = k[0] * 1000 / (ASC + DESC)
        f = ImageFont.truetype(FONT, max(1, int(round(em))))
        f.set_variation_by_name(VAR.get(weight, 'Bold'))
        _fonts[k] = f
    return f


_art = {}


def art(name):
    im = _art.get(name)
    if im is None:
        p = os.path.join(ART, name + '.png')
        im = Image.open(p).convert('RGBA') if os.path.exists(p) else None
        _art[name] = im
    return im


def paste_art(base, name, cx, cy, hw, hh, alpha=1.0):
    """an art picture centred at (cx, cy) points, half sizes hw, hh"""
    im = art(name)
    if im is None:
        return
    w, h = max(1, int(round(hw * 2 * S))), max(1, int(round(hh * 2 * S)))
    r = im.resize((w, h), Image.LANCZOS)
    if alpha < 1.0:
        a = r.getchannel('A').point(lambda v: int(v * alpha))
        r.putalpha(a)
    base.paste(r, (int(round(cx * S - w / 2)), int(round(cy * S - h / 2))), r)


def fill_cover(base, im, x0, y0, x1, y1):
    """im over the rect (points), aspect-filled and centred"""
    W, H = int((x1 - x0) * S), int((y1 - y0) * S)
    if W <= 0 or H <= 0 or im is None:
        return
    ia, ra = im.width / im.height, W / H
    if ia > ra:
        cw = int(im.height * ra)
        c = im.crop(((im.width - cw) // 2, 0, (im.width - cw) // 2 + cw, im.height))
    else:
        ch = int(im.width / ra)
        c = im.crop((0, (im.height - ch) // 2, im.width, (im.height - ch) // 2 + ch))
    base.paste(c.convert('RGB').resize((W, H), Image.LANCZOS), (int(x0 * S), int(y0 * S)))


def col(u):
    u = int(u)
    return (u & 255, (u >> 8) & 255, (u >> 16) & 255, (u >> 24) & 255)


def P(p):
    return (p[0] * S, p[1] * S)


def rounded(d, a, b, fill, r, flags=0, outline=None, width=1):
    x0, y0 = a
    x1, y1 = b
    if x1 <= x0 or y1 <= y0:
        return
    r = max(0, min(r, (x1 - x0) / 2, (y1 - y0) / 2))
    if flags == 0 or flags & 0xF0 == 0xF0:
        corners = (True, True, True, True)
    elif flags == 256:
        corners = (False, False, False, False)
    else:
        corners = (bool(flags & 16), bool(flags & 32), bool(flags & 128), bool(flags & 64))
    if r < 0.5:
        d.rectangle([x0, y0, x1 - 1, y1 - 1], fill=fill, outline=outline, width=width)
        return
    d.rounded_rectangle([x0, y0, x1 - 1, y1 - 1], radius=r, fill=fill, outline=outline, width=width, corners=corners)


class Canvas:
    def __init__(self, W, H):
        self.base = Image.new('RGB', (W * S, H * S), (0, 0, 0))
        self.clips = []
        self.layer = None
        self.d = ImageDraw.Draw(self.base, 'RGBA')

    def push(self, a, b):
        self.flush()
        r = (a[0] * S, a[1] * S, b[0] * S, b[1] * S)
        if self.clips:
            c = self.clips[-1]
            r = (max(r[0], c[0]), max(r[1], c[1]), min(r[2], c[2]), min(r[3], c[3]))
        self.clips.append(r)
        self.layer = self.base.copy()
        self.d = ImageDraw.Draw(self.layer, 'RGBA')

    def pop(self):
        self.flush()
        if self.clips:
            self.clips.pop()
        if self.clips:
            self.layer = self.base.copy()
            self.d = ImageDraw.Draw(self.layer, 'RGBA')
        else:
            self.layer = None
            self.d = ImageDraw.Draw(self.base, 'RGBA')

    def flush_draw(self):
        pass

    def flush(self):
        if self.layer is None or not self.clips:
            return
        c = [int(v) for v in self.clips[-1]]
        if c[2] > c[0] and c[3] > c[1]:
            crop = self.layer.crop(c)
            self.base.paste(crop, (c[0], c[1]))
        self.layer = self.base.copy()
        self.d = ImageDraw.Draw(self.layer, 'RGBA')


_icons = {}


def icon(cv, ref, a, b, tint=None, rad=0):
    """the game's icon (res/status_<id>.png, res/item_<id>.png), keyed as the app keys it; none when the
    dump lacks it (the app draws nothing then either)"""
    kind, _, key = ref.partition(':')
    if kind == 'XI':  # (round 11) xi_icons' pictures (the phone's icon set), read from XI_ICONS
        p = os.path.join(XI_DIR, '..', key + '.png')
    elif kind == 'PNG':  # (jobicons lane) a picture of the stage's own, by its path (relative: to the repo's root)
        p = key if os.path.isabs(key) else os.path.join(os.path.dirname(os.path.abspath(__file__)), '..', '..', key)
    elif kind == 'MAP' and key != 'mapsim':  # (fullui-map) an area's map picture, decoded by the host's own decoder (tests/fullui_mapdat_test.c)
        p = os.path.join(os.environ.get('XI_MAPS') or os.path.join(os.path.dirname(os.path.abspath(__file__)), '..', '..', 'preview', 'r17g-map', 'maps'), 'map_' + key + '.png')
    else:
        p = os.path.join(RES, ('status_' if kind == 'STATUS' else 'item_') + key + '.png')
    im = _icons.get(p)
    if im is None:
        im = Image.open(p).convert('RGBA') if os.path.exists(p) else False
        _icons[p] = im
    if not im:
        return
    x0, y0 = P(a)
    x1, y1 = P(b)
    w, h = int(round(x1 - x0)), int(round(y1 - y0))
    if w <= 0 or h <= 0:
        return
    r = im.resize((w, h), Image.LANCZOS)
    if tint is not None and (tint & 0xFFFFFF) != 0xFFFFFF:  # (main menu) ImGui multiplies the picture by the tint's colour (ABGR)
        from PIL import ImageChops
        tr, tg, tb = tint & 255, (tint >> 8) & 255, (tint >> 16) & 255
        rgb = ImageChops.multiply(r.convert('RGB'), Image.new('RGB', r.size, (tr, tg, tb)))
        rgb.putalpha(r.getchannel('A'))
        r = rgb
    if tint is not None and (tint >> 24) & 255 < 255:  # (round 11) a dimmed picture (the tint's alpha)
        a = (tint >> 24) & 255
        r.putalpha(r.getchannel('A').point(lambda v: v * a // 255))
    if rad > 0:  # (round 11) AddImageRounded: the corners cut
        m = Image.new('L', (w, h), 0)
        ImageDraw.Draw(m).rounded_rectangle([0, 0, w - 1, h - 1], radius=rad * S, fill=255)
        from PIL import ImageChops
        r.putalpha(ImageChops.multiply(r.getchannel('A'), m))
    tgt = cv.layer if cv.layer is not None else cv.base
    tgt.paste(r, (int(round(x0)), int(round(y0))), r)


def glass_backdrop(img, x, y, w, h, r, a, blur, sat, bright):
    """(visuals) the host's glass (gfx_metal.m glass_fs): the picture under a rounded rect blurred (blur pt as a Gaussian's
    sigma), saturated and brightened, laid in with its coverage (the host samples the game's frame alone; here what is
    drawn so far is under it, close enough for a look)"""
    from PIL import ImageFilter, ImageEnhance
    x0, y0, x1, y1 = int(x * S), int(y * S), int((x + w) * S), int((y + h) * S)
    x0, y0 = max(0, x0), max(0, y0)
    x1, y1 = min(img.width, x1), min(img.height, y1)
    if x1 <= x0 or y1 <= y0:
        return
    pad = int(blur * S * 2)
    bx0, by0, bx1, by1 = max(0, x0 - pad), max(0, y0 - pad), min(img.width, x1 + pad), min(img.height, y1 + pad)
    reg = img.crop((bx0, by0, bx1, by1)).convert('RGB')
    small = reg.resize((max(1, reg.width // 8), max(1, reg.height // 8)), Image.BILINEAR)   # (an eighth, as the host)
    small = small.filter(ImageFilter.GaussianBlur(max(0.5, blur * S / 8.0)))
    reg = small.resize(reg.size, Image.BILINEAR)
    reg = ImageEnhance.Color(reg).enhance(sat)
    reg = ImageEnhance.Brightness(reg).enhance(bright)
    part = reg.crop((x0 - bx0, y0 - by0, x1 - bx0, y1 - by0))
    mask = Image.new('L', part.size, 0)
    ImageDraw.Draw(mask).rounded_rectangle([0, 0, part.width - 1, part.height - 1], radius=int(min(r * S, part.width / 2, part.height / 2)), fill=int(255 * max(0, min(1, a))))
    img.paste(part, (x0, y0), mask)


def draw_cmds(cv, cmds, audit):
    for c in cmds:
        op = c[0]
        d = cv.d
        if op == 'glass':
            glass_backdrop(cv.layer if cv.layer is not None else cv.base, c[1], c[2], c[3], c[4], c[5], c[6], c[7], c[8], c[9])
        elif op == 'rectf':
            rounded(d, P(c[1]), P(c[2]), col(c[3]), c[4] * S, int(c[5]))
        elif op == 'rect':
            t = max(1, int(round(c[6] * S)))
            rounded(d, P(c[1]), P(c[2]), None, c[4] * S, int(c[5]), outline=col(c[3]), width=t)
        elif op == 'line':
            d.line([P(c[1]), P(c[2])], fill=col(c[3]), width=max(1, int(round(c[4] * S))))
        elif op == 'poly':
            pts = [P(p) for p in c[1]]
            if len(pts) > 1:
                d.line(pts, fill=col(c[2]), width=max(1, int(round(c[3] * S))), joint='curve')
        elif op == 'tri':
            d.polygon([P(p) for p in c[1]], fill=col(c[2]))
        elif op == 'circle':
            x, y = P(c[1]); r = c[2] * S
            d.ellipse([x - r, y - r, x + r, y + r], outline=col(c[3]), width=max(1, int(round(c[4] * S))))
        elif op == 'circlef':
            x, y = P(c[1]); r = c[2] * S
            d.ellipse([x - r, y - r, x + r, y + r], fill=col(c[3]))
        elif op == 'ellipse':
            x, y = P(c[1]); rx, ry = c[2][0] * S, c[2][1] * S
            d.ellipse([x - rx, y - ry, x + rx, y + ry], outline=col(c[3]), width=max(1, int(round(c[4] * S))))
        elif op == 'text':
            size = c[2]
            wt = c[5] if len(c) > 5 else 'band'
            x, y = P(c[1])
            cc = col(c[3])
            pos = (x, y + size * S * ASC / (ASC + DESC))
            if cc[3] >= 255:
                draw_text(d, pos, c[4], size, wt, cc)
            elif cc[3] > 0:
                tgt = cv.layer if cv.layer is not None else cv.base
                mask = Image.new('L', tgt.size, 0)
                draw_text(ImageDraw.Draw(mask), pos, c[4], size, wt, cc[3])
                tgt.paste(Image.new('RGB', tgt.size, cc[:3]), (0, 0), mask)
        elif op == 'image':
            cv.flush_draw()
            icon(cv, c[1], c[2], c[3], int(c[4]) if len(c) > 4 else None, float(c[5]) if len(c) > 5 else 0)
        elif op == 'grad':
            (x0, y0), (x1, y1) = P(c[1]), P(c[2])
            c1, c2 = col(c[3]), col(c[4])
            c3, c4 = (col(c[5]), col(c[6])) if len(c) > 6 else (c2, c1)
            if c1 == c2 and c3 == c4 and c1 != c4:   # (round 13) a vertical one: ImGui's bottom-right, bottom-left
                n = max(1, int(y1 - y0))
                for i in range(n):
                    t = i / max(1, n - 1)
                    cc = tuple(int(c1[k] + (c4[k] - c1[k]) * t) for k in range(4))
                    d.line([(x0, y0 + i), (x1, y0 + i)], fill=cc)
                continue
            n = max(1, int(x1 - x0))
            for i in range(n):
                t = i / max(1, n - 1)
                cc = tuple(int(c1[k] + (c2[k] - c1[k]) * t) for k in range(4))
                d.line([(x0 + i, y0), (x0 + i, y1)], fill=cc)
        elif op == 'clip':
            cv.push(c[1], c[2])
        elif op == 'unclip':
            cv.pop()
        elif op == 'seg':
            # gui.cpp's segmented control: grey track, the chosen a lighter grey with a semibold label
            (x, y), (w, h) = c[1], c[2]
            names, on = c[3], c[4]
            n = max(1, len(names))
            r = min(9, h * 0.32)
            rounded(d, P((x, y)), P((x + w, y + h)), (118, 118, 128, 61), r * S)
            sw = w / n
            idx = names.index(on) if on in names else -1
            for i, nm in enumerate(names):
                ax = x + sw * i
                if i == idx:
                    rounded(d, P((ax + 2, y + 2)), P((ax + sw - 2, y + h - 2)), (99, 99, 102, 255), max(1, r - 2) * S)
                elif i > 0 and i - 1 != idx:
                    d.line([P((ax, y + h * 0.25)), P((ax, y + h * 0.75))], fill=(142, 142, 147, 90), width=2)
                f = font(13, 'semibold' if i == idx else 'regular')
                d.text(P((ax + sw / 2, y + h / 2)), nm, font=f, fill=(255, 255, 255, 255), anchor='mm')
        elif op == 'target':
            audit.append((c[1], c[2]))
    while cv.clips:
        cv.pop()


_shot = None


def load_shot(spec):
    """a backdrop: a screenshot's game area; 'file.jpg:dark' the same at night (a cave's light: dim, cool)"""
    path, _, mode = spec.partition(':')
    if not os.path.isabs(path):
        path = os.path.join(ROOT, 'screenshots', path) if not os.path.exists(path) else path
    if not os.path.exists(path):
        return Image.new('RGB', (16, 9), (40, 60, 80))
    im = Image.open(path).convert('RGB').crop((0, 24, 1920, 636))
    if mode == 'dark':
        from PIL import ImageEnhance
        im = ImageEnhance.Brightness(im).enhance(0.26)
        r, g, b = im.split()
        im = Image.merge('RGB', (r.point(lambda v: int(v * 0.8)), g.point(lambda v: int(v * 0.9)), b))
    return im


def set_backdrop(spec):
    global _shot, SHOT
    SHOT, _shot = spec, None


def pad(cv, g, W, H):
    """the utility row and the pad under the band, with the app's art (touch.c's sizes)"""
    L = g['pad']
    base = cv.base
    d = cv.d
    if not L.get('discs'):  # (round 14) the drawer model, its drawer shut: no pad
        return sh
    dx, cy, R = L['discs'][0]
    paste_art(base, 'dpad', dx, cy, R * 1.06, R * 1.06)
    fx, fcy, FR = L['discs'][1]
    for (bx, by, nm) in L['face']:
        gy = fcy + (by - fcy) * 0.82 - FR * 0.1
        paste_art(base, 'face_' + nm, bx, gy, FR * 0.3, FR * 0.3)
    for k, (sx, sy, sr) in enumerate(L['sticks']):
        paste_art(base, 'stick_right' if k else 'stick_left', sx, sy, sr * 1.25, sr * 1.25)
    for (px, py, pw, ph, label) in L['pills']:
        hw = pw * 1.12
        hh = hw / 2.875
        paste_art(base, 'pill', px, py, hw, hh)
        if label:
            d.text(P((px, py)), label, font=font(max(8, min(15, ph * 0.72)), 'semibold'), fill=(235, 240, 255, 235), anchor='mm')
    ro = L.get('readout')
    if ro:
        x, y, w, h = ro
        rounded(d, P((x, y)), P((x + w, y + h)), (10, 14, 26, 150), 10 * S, outline=(120, 150, 200, 90), width=2)
        d.text(P((x + w / 2, y + h / 2)), 'readout (the job band\'s)', font=font(11, 'regular'), fill=(200, 210, 230, 140), anchor='mm')


def pad_ios(cv, g, W, H):
    """the same controls in Full UI's iOS look (gfx_metal touch_fs, th[0].w 2): plain dark discs, system
    grey pills and knobs, white glyphs"""
    L = g['pad']
    d = cv.d
    if not L.get('discs'):  # (round 14) the drawer shut: no pad
        return
    for (x, y, R) in L['discs']:
        d.ellipse([P((x - R, y - R)), P((x + R, y + R))], fill=(28, 28, 30, 245), outline=(56, 56, 59, 255), width=2)
    dx, cy, R = L['discs'][0]
    k = R * 0.62
    for (ax, ay, rot) in ((0, -1, 0), (0, 1, 180), (-1, 0, 270), (1, 0, 90)):
        cx, cyy = dx + ax * k, cy + ay * k
        s = R * 0.16
        if rot == 0:
            pts = [(cx, cyy - s), (cx - s, cyy + s * 0.7), (cx + s, cyy + s * 0.7)]
        elif rot == 180:
            pts = [(cx, cyy + s), (cx - s, cyy - s * 0.7), (cx + s, cyy - s * 0.7)]
        elif rot == 270:
            pts = [(cx - s, cyy), (cx + s * 0.7, cyy - s), (cx + s * 0.7, cyy + s)]
        else:
            pts = [(cx + s, cyy), (cx - s * 0.7, cyy - s), (cx - s * 0.7, cyy + s)]
        d.polygon([P(p) for p in pts], fill=(255, 255, 255, 235))
    fx, fcy, FR = L['discs'][1]
    names = {'triangle': 'Menu', 'cross': 'Confirm', 'square': 'Target', 'circle': 'Cancel'}
    # (round 17d) as touch.c / gfx_metal's ios_ctl draw them: systemGray5 tinted by the button's colour (Menu orange,
    # Confirm red, Target green, Cancel blue), a tinted hairline, the label in the colour
    tint = {'triangle': (255, 159, 10), 'cross': (255, 69, 58), 'square': (48, 209, 88), 'circle': (10, 132, 255)}
    for (bx, by, nm) in L['face']:
        r = FR * 0.31
        t = tint.get(nm, (142, 142, 147))
        body = tuple(int(44 * 0.84 + c * 0.16) for c in t) + (255,)
        ring = tuple(int(c * 0.8 + 255 * 0.2) for c in t) + (150,)
        d.ellipse([P((bx - r, by - r)), P((bx + r, by + r))], fill=body, outline=ring, width=max(2, int(1.5 * S)))
        d.text(P((bx, by)), names.get(nm, nm), font=font(max(9, min(13, FR * 0.16)), 'semibold'),
               fill=tuple(int(c * 0.88 + 255 * 0.12) for c in t) + (255,), anchor='mm')
    for (sx, sy, sr) in L['sticks']:
        d.ellipse([P((sx - sr, sy - sr)), P((sx + sr, sy + sr))], outline=(255, 255, 255, 48), width=3)
        kr = sr * 0.45
        d.ellipse([P((sx - kr, sy - kr)), P((sx + kr, sy + kr))], fill=(235, 235, 240, 240))
    for (px, py, pw, ph, label) in L['pills']:
        hw = pw * 1.12
        hh = hw / 2.875
        rounded(d, P((px - hw, py - hh)), P((px + hw, py + hh)), (44, 44, 46, 255), hh * S)
        if label:
            d.text(P((px, py)), label, font=font(max(8, min(15, ph * 0.72)), 'semibold'), fill=(255, 255, 255, 240), anchor='mm')
    ro = L.get('readout')
    if ro:
        x, y, w, h = ro
        rounded(d, P((x, y)), P((x + w, y + h)), (28, 28, 30, 200), 10 * S)
        d.text(P((x + w / 2, y + h / 2)), 'readout (the job band\'s)', font=font(11, 'regular'), fill=(200, 200, 210, 140), anchor='mm')


KNOB, STICK = 24, 58  # touch.c
PADRENDER = os.environ.get('PADRENDER')  # padrender/padrender.swift built: the app's own touch shader on this Mac's GPU
_msl = None


def touch_msl():
    """gfx_metal.m's CLEAR_MSL (the touch shader's library) as a .metal source, for padrender"""
    global _msl
    if _msl is None:
        import re, tempfile
        s = open(os.path.join(ROOT, 'runtime', 'portable', 'gfx_metal.m')).read()
        i = s.index('static const char CLEAR_MSL[] =')
        body = s[i:s.index(';\n', s.index('"}\\n"', s.index('crop_fs', i)))]
        body = re.sub(r'/\*.*?\*/', '', body, flags=re.S)
        lits = re.findall(r'"((?:[^"\\]|\\.)*)"', body)
        fd, _msl = tempfile.mkstemp(suffix='.metal')
        os.write(fd, ''.join(bytes(l, 'utf-8').decode('unicode_escape') for l in lits).encode())
        os.close(fd)
    return _msl


def ios_pad_shapes(L, st):
    """the shapes touch.c's draw() hands gfx_metal for Full UI's iOS pad (round 6), in pixels: the D-pad's
    disc (the directions down), the face disc (drawn as nothing), the utility row's capsules, the chevrons,
    the face buttons (glyph, place << 4), the thumb pads and knobs. st: dpad_right, confirm, run, stick"""
    sh = []

    def add(x, y, hw, hh, kind, sym=0, pressed=0, alpha=1.0, label=''):
        sh.append(dict(x=x * S, y=y * S, hw=hw * S, hh=hh * S, kind=kind, sym=sym, pressed=pressed, alpha=alpha, label=label))
    dx, cy, R = L['discs'][0]
    fx, fcy, FR = L['discs'][1]
    add(dx, cy, R, R, 3, 13, 8 if st.get('dpad_right') else 0)
    add(fx, fcy, FR, FR, 3, 14)
    for (px, py, pw, ph, label) in L['pills']:
        add(px, py, pw * 1.04, ph * 1.02, 2, 0, 1 if (label == 'Run' and st.get('run')) else 0, 1.0, label)
    off, br = R * 0.62, R * 0.3
    for sym, (ox, oy) in ((5, (0, -1)), (6, (0, 1)), (7, (-1, 0)), (8, (1, 0))):
        add(dx + ox * off, cy + oy * off, br, br, 5, sym, 2 if (sym == 8 and st.get('dpad_right')) else 0)
    names = {'triangle': 'Menu', 'cross': 'Confirm', 'square': 'Target', 'circle': 'Cancel'}
    glyph = {'Menu': 18, 'Confirm': 16, 'Target': 19, 'Cancel': 17}
    slot = {'triangle': 1, 'cross': 2, 'square': 3, 'circle': 4}
    for (bx, by, nm) in L['face']:
        fing = 2 if (nm == 'cross' and st.get('confirm')) else 0
        add(bx, by, FR * 0.36, FR * 0.36, 5, glyph[names[nm]], fing | (slot[nm] << 4))
    for k, (sx, sy, sr) in enumerate(L['sticks']):
        kr = KNOB * sr / STICK
        moving = st.get('stick') and k == 0
        add(sx, sy, sr, sr, 3, 0, 2 if moving else 0)
        kx, ky = (sx + sr * 0.55, sy - sr * 0.62) if moving else (sx, sy)
        add(kx, ky, kr, kr, 4, 0, 2 if moving else 0, 1.0 if moving else 0.9)
    return sh


def ios_bottom(cv, g, W, H):
    """gui.cpp's backdrop for the iOS pad (floating): black under the picture, a soft darkening over its last
    22 points, a hairline; the readout a grouped card (its own well made see-through), its text as
    readout.lua draws it (its font, colours and lines: not restyled)"""
    pic = g['pic']
    d = cv.d
    d.rectangle([0, pic * S, W * S, H * S], fill=(0, 0, 0, 255))
    for i in range(int(22 * S)):
        a = int(110 * (i + 1) / (22 * S))
        d.line([(0, pic * S - 22 * S + i), (W * S, pic * S - 22 * S + i)], fill=(0, 0, 0, a))
    d.rectangle([0, pic * S - 1, W * S, pic * S - 1], fill=(255, 255, 255, 46))
    ro = g['pad'].get('readout')
    if ro:
        x, y, w, h = ro
        rounded(d, P((x, y)), P((x + w, y + h)), (28, 28, 30, 255), 13 * S)
        if g.get('readout_cmds') is not None:  # round 7: the staged readout.lua's own drawing (run.lua real_band)
            draw_cmds(cv, g['readout_cmds'], [])
            return
        lh = h / 4
        fs = 18 * max(0.5, min(0.9, (lh - 2) / 16))
        pad = 6
        f = font(fs, 'bold')

        def line(i):
            return y + (i - 1) * lh + (lh - fs) / 2
        d.text(P((x + w - pad, line(1))), "4.2'", font=f, fill=(130, 230, 150, 255), anchor='ra')
        d.text(P((x + pad, line(1))), 'Apex Toad', font=f, fill=(255, 255, 255, 255), anchor='la')
        bw = w - pad * 3 - d.textlength('100%', font=f) / S
        by = y + lh + lh / 2 - 3
        rounded(d, P((x + pad, by)), P((x + pad + bw, by + 6)), (150, 40, 48, 255), 3 * S)
        rounded(d, P((x + pad, by)), P((x + pad + bw * 0.72, by + 6)), (235, 96, 96, 255), 3 * S)
        d.text(P((x + w - pad, line(2))), '72%', font=f, fill=(255, 255, 255, 255), anchor='ra')


def glass(cv, x0, y0, x1, y1, tint=(30, 30, 33, 170), blur=18):
    """a system material over the picture: what is under it blurred, a dark tint on it (UIBlurEffect dark)"""
    from PIL import ImageFilter
    box = (int(x0 * S), int(y0 * S), int(x1 * S), int(y1 * S))
    if box[2] <= box[0] or box[3] <= box[1]:
        return
    region = cv.base.crop(box).filter(ImageFilter.GaussianBlur(blur * S / 2))
    over = Image.new('RGBA', region.size, tint)
    cv.base.paste(Image.alpha_composite(region.convert('RGBA'), over).convert('RGB'), box)


def native_keyboard(cv, W, H, kb, text):
    """(round 17) iOS's keyboard as iOS draws it in the dark look: a translucent material the picture shows
    faintly through, translucent keys, the app's key bar (ios_hinge.m) on it and the native compose bar
    (ios_compose.m: Cancel, the channel menu, a text field, Send) riding on top. A stand-in for iOS's own drawing."""
    ktop = H - kb
    nb = ktop - 52
    glass(cv, 0, nb, W, ktop, (28, 28, 31, 150), 16)       # the compose bar: systemChromeMaterialDark
    glass(cv, 0, ktop, W, H, (24, 24, 27, 178), 22)         # the keyboard's backdrop
    d = cv.d
    d.line([P((0, nb)), P((W, nb))], fill=(255, 255, 255, 40), width=1)
    # the compose bar
    cy = nb + 26
    # (r17f2) the hide-keyboard chevron (keyboard.chevron.compact.down) in Cancel's place: a keyboard outline over a chevron
    kc = (150, 150, 158, 255)
    rounded(d, P((12, cy - 11)), P((32, cy + 1)), None, 2 * S, outline=kc, width=int(1.4 * S))
    d.line([P((17, cy + 5)), P((22, cy + 9)), P((27, cy + 5))], fill=kc, width=int(1.6 * S), joint='curve')
    ch = 'Say'
    for pre, name in (('/p ', 'Party'), ('/t ', 'Tell'), ('/l2 ', 'Linkshell 2'), ('/l ', 'Linkshell'), ('/sh ', 'Shout'), ('/yell ', 'Yell')):
        if text.startswith(pre):
            ch = name
            break
    cw = d.textlength(ch, font=font(15, 'semibold')) / S + 34
    rounded(d, P((44, cy - 16)), P((44 + cw, cy + 16)), (255, 255, 255, 38), 16 * S)
    d.text(P((56, cy)), ch, font=font(15, 'semibold'), fill=(10, 132, 255, 255), anchor='lm')
    vx = 44 + cw - 15
    d.line([P((vx - 4, cy - 2)), P((vx, cy + 2)), P((vx + 4, cy - 2))], fill=(10, 132, 255, 255), width=int(2 * S), joint='curve')
    fx0, fx1 = 44 + cw + 8, W - 54
    rounded(d, P((fx0, cy - 18)), P((fx1, cy + 18)), (255, 255, 255, 26), 18 * S)
    shown = text if text else 'Message'
    f = font(16, 'regular' if text else 'regular')
    while text and d.textlength(shown, font=f) / S > fx1 - fx0 - 30 and len(shown) > 4:
        shown = shown[1:]
    # (r17m) iOS's field draws Japanese in its system font: the same runs as draw_text (baseline from 'lm')
    bx, by = P((fx0 + 12, cy))
    draw_text(d, (bx, by + 16 * S * 0.35), shown, 16, 'regular', (255, 255, 255, 255) if text else (150, 150, 158, 255))
    if text:
        tw = sum((cjk_font(16, 'regular') if k else f).getlength(t) for k, t in runs(shown))
        tx = fx0 + 12 + tw / S + 2
        d.rectangle([P((tx, cy - 11)), P((tx + 2, cy + 11))], fill=(10, 132, 255, 255))   # iOS's caret
    d.ellipse([P((W - 46, cy - 16)), P((W - 14, cy + 16))], fill=(10, 132, 255, 255))
    d.text(P((W - 30, cy - 1)), '\u2191', font=font(18, 'bold'), fill=(255, 255, 255, 255), anchor='mm')
    # (r17f1c) no key bar (Tab / arrows) on the native compose bar's keyboard
    # the keys: translucent, as iOS's dark keyboard over content
    rows = ['qwertyuiop', 'asdfghjkl', 'zxcvbnm', ' ']
    kh = (kb - 44 - 34) / 4.0
    kw = (W - 6) / 10.0
    for ri, row in enumerate(rows):
        y0 = ktop + 44 + ri * kh
        if ri == 3:
            rounded(d, P((W * 0.25, y0 + 5)), P((W * 0.75, y0 + kh - 5)), (255, 255, 255, 52), 5 * S)
            d.text(P((W * 0.5, y0 + kh / 2)), 'space', font=font(14, 'regular'), fill=(255, 255, 255, 230), anchor='mm')
            rounded(d, P((W * 0.78, y0 + 5)), P((W - 6, y0 + kh - 5)), (10, 132, 255, 230), 5 * S)
            d.text(P(((W * 0.78 + W - 6) / 2, y0 + kh / 2)), 'send', font=font(14, 'semibold'), fill=(255, 255, 255, 255), anchor='mm')
            continue
        x0 = 3 + (10 - len(row)) * kw / 2
        for ci, c in enumerate(row):
            x = x0 + ci * kw
            rounded(d, P((x + 3, y0 + 5)), P((x + kw - 3, y0 + kh - 5)), (255, 255, 255, 52), 5 * S)
            d.text(P((x + kw / 2, y0 + kh / 2)), c, font=font(18, 'regular'), fill=(255, 255, 255, 255), anchor='mm')
    d.text(P((W - 10, H - 12)), 'iOS keyboard %d pt (stand-in)' % kb, font=font(9), fill=(170, 170, 176, 200), anchor='rm')


def render(path, out_png, st=None):
    global _shot
    data = json.load(open(path))
    W, H, g = data['W'], data['H'], data['geo']
    by, bh, pic = g['band_y'], g['band_h'], g['pic']
    bb = by + bh
    cv = Canvas(W, H)
    # the game (a screenshot of it), panel_bg behind the band and the pad (touch.c: from the panel's top
    # down), the pad, then the band's drawing over it
    if _shot is None:
        _shot = load_shot(SHOT)
    fill_cover(cv.base, _shot, 0, 0, W, pic)
    # Full UI: iOS's black behind the band and the pad (gui.cpp), the pad in iOS's look (/fullui pad ios);
    # floating (layout V2): the picture down to the pad, nothing behind it but the pad
    if g.get('float'):
        cv.d.rectangle([0, pic * S, W * S, H * S], fill=(0, 0, 0, 255))
    else:
        cv.d.rectangle([0, min(pic, by) * S, W * S, H * S], fill=(0, 0, 0, 255))
    # round 6: iOS's native look is Full UI's default again (touch.c; /fullui pad art for the pictures)
    ios = g.get('pad_look', 'ios') == 'ios'
    kb = g.get('kb')
    if kb and g.get('native'):  # (round 17) iOS's own: the picture whole, the keyboard and our bar of iOS's materials over it
        native_keyboard(cv, W, H, kb, g['native'].get('text', ''))
    elif kb:  # (step B) iOS's keyboard (a stand-in: its grey, four rows of keys), no pad
        ktop = H - kb
        if pic < ktop:
            cv.d.rectangle([0, pic * S, W * S, ktop * S], fill=(0, 0, 0, 255))
        cv.d.rectangle([0, ktop * S, W * S, H * S], fill=(43, 43, 46, 255))
        rows = ['qwertyuiop', 'asdfghjkl', 'zxcvbnm', ' ']
        kh = (kb - 44 - 34) / 4.0
        for ri, row in enumerate(rows):
            n = 10 if ri < 3 else 1
            kw = (W - 6) / 10.0
            y0 = ktop + 44 + ri * kh
            if ri == 3:
                rounded(cv.d, P((W * 0.25, y0 + 5)), P((W * 0.75, y0 + kh - 5)), (108, 108, 112, 255), 5 * S)
                continue
            x0 = 3 + (10 - len(row)) * kw / 2
            for ci, ch in enumerate(row):
                x = x0 + ci * kw
                rounded(cv.d, P((x + 3, y0 + 5)), P((x + kw - 3, y0 + kh - 5)), (108, 108, 112, 255), 5 * S)
                cv.d.text(P((x + kw / 2, y0 + kh / 2)), ch, font=font(18), fill=(255, 255, 255, 255), anchor='mm')
        # (round 15) the app's own bar on the keyboard (ios_hinge.m: Tab, Shift+Tab, the arrows) and the keyboard's height
        cv.d.rectangle([0, ktop * S, W * S, (ktop + 44) * S], fill=(58, 58, 62, 255))
        bx = 8
        for lbl in ('Tab', '\u21e7Tab', '\u2190', '\u2192', '\u2191', '\u2193'):
            bw = 54 if 'Tab' in lbl else 40
            rounded(cv.d, P((bx, ktop + 7)), P((bx + bw, ktop + 37)), (90, 90, 96, 255), 6 * S)
            cv.d.text(P((bx + bw / 2, ktop + 22)), lbl, font=font(13, 'semibold'), fill=(255, 255, 255, 255), anchor='mm')
            bx += bw + 6
        cv.d.text(P((W - 10, ktop + 22)), 'keyboard %d pt' % kb, font=font(10), fill=(150, 150, 156, 255), anchor='rm')
    elif ios and PADRENDER:
        ios_bottom(cv, g, W, H)
    elif g.get('pad_look') == 'art':
        bg = art('panel_bg')
        if bg is not None:
            fill_cover(cv.base, bg, 0, pic, W, H)
        pad(cv, g, W, H)
    else:
        pad_ios(cv, g, W, H)
    # the status bar (time, battery) over the picture's top, as iOS draws it
    if W < H:  # (iOS shows no status bar turned)
        cv.d.text(P((30, 24)), '9:41', font=font(15, 'semibold'), fill=(255, 255, 255, 255), anchor='lm')
        rounded(cv.d, P((W - 52, 18)), P((W - 28, 30)), None, 3 * S, outline=(255, 255, 255, 200), width=2)
        rounded(cv.d, P((W - 50, 20)), P((W - 34, 28)), (255, 255, 255, 230), 2 * S)
    # the status bar's and home indicator's places
    cv.d.rounded_rectangle([(W / 2 - 67) * S, (H - 13) * S, (W / 2 + 67) * S, (H - 8) * S], radius=3 * S, fill=(255, 255, 255, 200))
    audit = []
    draw_cmds(cv, data['cmds'], audit)
    img = cv.base
    img.save(out_png)
    land = bool((g.get('pad') or {}).get('land'))
    if land and not kb:  # (round 10) turned: layout B's discs over the corners (a stand-in for the shader), the strip
        k = W / 678.0
        d = ImageDraw.Draw(img, 'RGBA')
        for cx in (93 * k, W - 93 * k):
            cy, r = H - 82 * k, 50 * k
            d.ellipse([(cx - r) * S, (cy - r) * S, (cx + r) * S, (cy + r) * S], fill=(20, 20, 24, 150), outline=(255, 255, 255, 90), width=int(2 * S))
            for a in range(4):
                import math
                ang = a * math.pi / 2
                mx, my = cx + 1.22 * r * math.cos(ang), cy + 1.22 * r * math.sin(ang)
                d.ellipse([(mx - 14 * k) * S, (my - 14 * k) * S, (mx + 14 * k) * S, (my + 14 * k) * S], fill=(30, 30, 34, 170), outline=(255, 255, 255, 80))
        for lbl, x, wd in (('Type', 240 * k + 198 * k - 63 * k, 16 * k), ('Utility', 240 * k + 198 * k - 23 * k, 21 * k)):
            y = H - 24 * k + 10 * k
            rounded(d, P((x - wd, y - 8 * k)), P((x + wd, y + 8 * k)), (40, 40, 44, 220), 8 * k * S)
            d.text(P((x, y)), lbl, font=font(9 * k, 'semibold'), fill=(255, 255, 255, 230), anchor='mm')
        img.save(out_png)
    elif ios and PADRENDER and not kb and (g['pad'] or {}).get('discs'):  # the pad over it all, by the app's own shader (draw_touch comes after the panel)
        import subprocess, tempfile
        fd, sp = tempfile.mkstemp(suffix='.json')
        os.write(fd, json.dumps({'ios': 1, 'shapes': ios_pad_shapes(g['pad'], st or {})}).encode())
        os.close(fd)
        subprocess.check_call([PADRENDER, touch_msl(), sp, out_png, out_png])
        os.unlink(sp)
        img = Image.open(out_png).convert('RGB')
    if g.get('nat'):  # (round 17, step 2) iOS's own controls over it all (UIKit's views are over the Metal view)
        import native_ui

        class _Over:
            pass
        ov = _Over()
        ov.base = img if img.mode == 'RGB' else img.convert('RGB')
        ov.d = ImageDraw.Draw(ov.base, 'RGBA')
        native_ui.draw(ov, W, H, g['nat'], g.get('nat_all') or g['nat'], g.get('nat_layouts') or {})
        img = ov.base
        img.save(out_png)
    small = []
    for (x, y), (w, h) in audit:
        if min(w, h) < 40 - 0.01:
            small.append((round(x), round(y), round(w), round(h)))
    return img, small, (pic, bb)


def main():
    rec, out = sys.argv[1], sys.argv[2]
    pages = {}
    report = []
    for path in sorted(glob.glob(os.path.join(rec, '**', '*.json'), recursive=True)):
        rel = os.path.relpath(path, rec)[:-5]
        phase, name = os.path.split(rel)
        os.makedirs(os.path.join(out, phase), exist_ok=True)
        png = os.path.join(out, phase, name + '.png')
        img, small, (pic, bb) = render(path, png)
        stem, screen = name.rsplit('_', 1)
        pages.setdefault((phase, stem), {})[screen] = (img, pic, bb)
        if small:
            report.append('%s: %d tap targets under 40 pt: %s' % (rel, len(small), small[:6]))
    # contact sheets: the band region of both screens side by side (cover left, inner right), full height scaled
    for (phase, stem), shots in pages.items():
        if 'cover' not in shots or 'inner' not in shots:
            continue
        a, b = shots['cover'][0], shots['inner'][0]
        h = max(a.height, b.height)
        sheet = Image.new('RGB', (a.width + b.width + 60, h + 80), (30, 30, 34))
        sheet.paste(a, (20, 60))
        sheet.paste(b, (a.width + 40, 60))
        dd = ImageDraw.Draw(sheet)
        dd.text((20, 20), '%s  -  cover 466x678 (left), inner 669x951 (right), @2x' % stem, font=font(14, 'semibold'), fill=(230, 230, 235))
        sheet.save(os.path.join(out, phase, 'sheet_' + stem + '.png'))
    with open(os.path.join(out, 'audit.txt'), 'w') as f:
        f.write('\n'.join(report) + '\n')
    print('\n'.join(report) if report else 'no tap targets under 40 pt')


if __name__ == '__main__':
    main()
