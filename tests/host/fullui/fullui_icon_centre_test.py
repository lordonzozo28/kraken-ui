"""fullui_icon_centre_test.py: every round-button emblem (addons/fullui/art/fan_*.png, alternates included, medals
are full discs and skip) has its visual centre of mass within TOL of the picture's centre, so an off-centre icon
fails the suite (12-11e, Onzozo: "it needs to be centered"). Check (the magnifier) is anchored on its lens instead: the
handle runs off to the lower right by design, so its lens ring, not its mass, is the one tested. Plain Python (zlib)."""
import os, sys, zlib, struct, glob

TOL = 0.05
ART = os.path.join(os.path.dirname(os.path.abspath(__file__)), '..', '..', '..', 'kraken-ui', 'ashita', 'addons', 'fullui', 'art')

def png_alpha(path):
    d = open(path, 'rb').read()
    assert d[:8] == b'\x89PNG\r\n\x1a\n', path
    i, idat, w = 8, b'', None
    while i < len(d):
        n, t = struct.unpack('>I4s', d[i:i + 8]); c = d[i + 8:i + 8 + n]; i += 12 + n
        if t == b'IHDR':
            w, h, bd, ct, _, _, il = struct.unpack('>IIBBBBB', c)
            assert bd == 8 and ct == 6 and il == 0, (path, 'want 8-bit RGBA')
        elif t == b'IDAT': idat += c
    raw = zlib.decompress(idat); bpp, stride = 4, w * 4
    rows, prev, p = [], bytearray(stride), 0
    for _ in range(h):
        f = raw[p]; line = bytearray(raw[p + 1:p + 1 + stride]); p += 1 + stride
        for x in range(stride):
            a = line[x - bpp] if x >= bpp else 0; b = prev[x]; c = prev[x - bpp] if x >= bpp else 0
            if f == 1: line[x] = (line[x] + a) & 255
            elif f == 2: line[x] = (line[x] + b) & 255
            elif f == 3: line[x] = (line[x] + ((a + b) >> 1)) & 255
            elif f == 4:
                pa, pb, pc = abs(b - c), abs(a - c), abs(a + b - 2 * c)
                line[x] = (line[x] + (a if pa <= pb and pa <= pc else b if pb <= pc else c)) & 255
        rows.append(line[3::4]); prev = line
    return w, h, rows

def centre(rows, w, h, box=None):
    t = sx = sy = 0
    for y, r in enumerate(rows):
        for x in range(w):
            v = r[x]
            if v and (box is None or (box[0] <= x < box[2] and box[1] <= y < box[3])): t += v; sx += v * x; sy += v * y
    return sx / t, sy / t

bad, n = [], 0
for f in sorted(glob.glob(os.path.join(ART, 'fan_*.png'))):
    b = os.path.basename(f)
    if b.endswith('_medal.png'): continue
    w, h, rows = png_alpha(f); n += 1
    if 'Check' in b:   # the lens ring is the upper-left-most thing: its top/left edges and its width across its middle row
        T = next(y for y, r in enumerate(rows) if max(r) > 128)
        L = min(next((x for x in range(w) if r[x] > 128), w) for r in rows)
        D = int(w * 0.6)
        for _ in range(3):
            r = rows[min(h - 1, T + D // 2)]
            x0 = next((x for x in range(w) if r[x] > 128), 0); x = x0
            while x < w and r[x] > 128: x += 1
            D = x - x0
        cx, cy = x0 + D / 2, T + D / 2
        e = max(abs(cx - w / 2), abs(cy - h / 2)) / w
        if e > TOL: bad.append('%s lens off centre by %.1f%%' % (b, e * 100))
        continue
    cx, cy = centre(rows, w, h)
    e = max(abs(cx - (w - 1) / 2), abs(cy - (h - 1) / 2)) / w
    if e > TOL: bad.append('%s off centre by %.1f%%' % (b, e * 100))
if bad:
    print('icon_centre: FAIL\n  ' + '\n  '.join(bad)); sys.exit(1)
print('icon_centre: ok (%d emblems)' % n)
