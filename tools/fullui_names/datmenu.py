"""datmenu.py: the menu DAT's layouts (0x30) and sprite sheets (0x31), parsed (host/datui.h, modern.c's
block()). Preview / table tooling only; reads the install, writes nothing into it."""
import struct

def chunks(data):
    o = 0
    while o + 16 <= len(data):
        info = struct.unpack_from('<I', data, o + 4)[0]
        n = ((info >> 7) & 0x7FFFF) * 16
        if n < 16 or o + n > len(data):
            break
        yield info & 0x7F, data[o + 16:o + n]
        o += n

def nm(b):
    return b.decode('latin1')

def sheet(p):
    ntex = p[16]
    at = 17 + ntex * 16
    ns = struct.unpack_from('<H', p, at)[0]; at += 2
    sprites = []
    for s in range(ns):
        k = p[at]; at += 1
        parts = []
        for i in range(k):
            r = p[at:at + 45]
            xs = struct.unpack_from('<8h', r, 0)
            uw, uh, u, v = struct.unpack_from('<4h', r, 16)
            parts.append({'x': xs[0::2], 'y': xs[1::2], 'uw': uw, 'uh': uh, 'u': u, 'v': v,
                          'color': r[25:41], 'mode': r[41:45], 'image': nm(p[at + 45:at + 61])})
            at += 61
        sprites.append(parts)
    return sprites

def layout(p):
    """the window block and the item blocks: {id, x, y, w, h, refs: [(slot, sprite, sheet)]}"""
    o = 0x20
    out = []
    n = p[0x11]
    for b in range(-1, n):
        if o + 0x20 > len(p):
            break
        size = struct.unpack_from('<H', p, o)[0]
        if size < 0x20 or o + size > len(p):
            break
        q = p[o:o + size]
        x, y = struct.unpack_from('<hh', q, 2)
        w, h = struct.unpack_from('<hh', q, 0xa)
        if b < 0:
            nrefs, iid = q[0x14], -1
        else:
            nrefs, iid = q[0x1b], struct.unpack_from('<H', q, 0x12)[0]
        refs = []
        for r in range(nrefs):
            slot, spr = struct.unpack_from('<Hh', q, 0x20 + 20 * r)
            refs.append((slot, spr, nm(q[0x20 + 20 * r + 4:0x20 + 20 * r + 20])))
        out.append({'id': iid, 'x': x, 'y': y, 'w': w, 'h': h, 'refs': refs, 'links': list(q[0x15:0x1b]) if b >= 0 else None})
        o += size
    return out

def load(path):
    data = open(path, 'rb').read()
    layouts, sheets = {}, {}
    for t, p in chunks(data):
        if t == 0x30:
            layouts[nm(p[:16])] = p
        elif t == 0x31:
            try:
                sheets[nm(p[:16])] = sheet(p)
            except Exception:
                pass
    return layouts, sheets
