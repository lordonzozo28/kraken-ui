"""fullui_emblem_test.py (hot-kmenu, Onzozo's phone: the Kraken emblem's "UI" ran off the right edge and the bottom, the I
cut in half): addons/fullui/art/brand_kraken.png (art/brand/kraken_emblem.py) drawn round in the Kraken button (and
the Touch Controller's "Full UI" button):
  - no opaque pixel (alpha > 16) within EDGE px of the picture's border;
  - every pixel of the letters (where the emblem differs from the bare club, art/brand/kclub_hires_192.png) inside the
    button's circle, R of the size from the centre;
  - the letters lower-right of the centre, and there at all.
Plain Python (zlib)."""
import os, sys, zlib, struct

HERE = os.path.dirname(os.path.abspath(__file__))
EMB = os.path.join(HERE, '..', '..', '..', 'kraken-ui', 'ashita', 'addons', 'fullui', 'art', 'brand_kraken.png')
CLUB = os.path.join(HERE, '..', '..', '..', 'art', 'brand', 'kclub_hires_192.png')
EDGE, R = 2, 0.46

def png_rgba(path):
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
        rows.append(bytes(line)); prev = line
    return w, h, rows

bad = []
w, h, e = png_rgba(EMB)
cw, ch, c = png_rgba(CLUB) if os.path.exists(CLUB) else (w, h, None)
assert (cw, ch) == (w, h), 'the club and the emblem one size'
near, out, n, sx, sy = 0, 0, 0, 0, 0
for y in range(h):
    for x in range(w):
        a = e[y][x * 4 + 3]
        if a > 16 and (x < EDGE or y < EDGE or x >= w - EDGE or y >= h - EDGE): near += 1
        if c is None or a <= 16: continue
        if any(abs(e[y][x * 4 + k] - c[y][x * 4 + k]) > 24 for k in range(4)):   # a letter's pixel (the outline, the dark edge)
            n += 1; sx += x; sy += y
            if ((x + 0.5 - w / 2) ** 2 + (y + 0.5 - h / 2) ** 2) ** 0.5 > R * w: out += 1
if near: bad.append('%d opaque pixels within %d px of the border' % (near, EDGE))
if c is None: bad.append('no bare club to tell the letters by (%s)' % CLUB)
elif n < 200: bad.append('the letters missing (%d pixels)' % n)
else:
    if out: bad.append('%d of the letters\' %d pixels outside the button\'s circle (r %.2f)' % (out, n, R))
    if not (sx / n > w / 2 and sy / n > h / 2): bad.append('the letters not lower-right (centre %.0f,%.0f)' % (sx / n, sy / n))
if bad:
    print('emblem: FAIL\n  ' + '\n  '.join(bad)); sys.exit(1)
print('emblem: ok (%dx%d, letters %d px inside r %.2f, none near the border)' % (w, h, n, R))
