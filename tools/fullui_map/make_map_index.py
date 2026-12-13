#!/usr/bin/env python3
"""fullui-map: the area maps' files in a FINAL FANTASY XI install -> generated/fu_mapidx.inc.

The client finds a map's picture by its own file tables; this index is made once from an install (Onzozo's, the same
files the phone has) by reading every DAT of a map's size and taking the name the picture carries ("m_ZZZ_SS").
Where an old placeholder ("menumap", some "Dummy Map" art) and a later redraw ("ex*_data", "dl_data", "gf_data")
share a name, the redraw wins, as the game shows it. The host checks the name again when it opens the file.

  make_map_index.py "<FINAL FANTASY XI>" generated/fu_mapidx.inc
"""
import os, re, sys

def scan(game):
    found = {}
    for rom in sorted(os.listdir(game)):
        if not re.fullmatch(r'ROM\d*', rom):
            continue
        for sub in sorted(os.listdir(os.path.join(game, rom)), key=lambda s: (len(s), s)):
            d = os.path.join(game, rom, sub)
            if not (os.path.isdir(d) and sub.isdigit()):
                continue
            for f in sorted(os.listdir(d), key=lambda s: (len(s), s)):
                p = os.path.join(d, f)
                if not f.upper().endswith('.DAT') or os.path.getsize(p) not in (262416, 263424):
                    continue
                with open(p, 'rb') as fh:
                    h = fh.read(0x41)
                m = re.fullmatch(rb'm_(\d{3})_(\d{2})', h[0x39:0x41])
                if len(h) < 0x41 or h[0x30] not in (0xa1, 0xb1) or not m:
                    continue
                zone, fl = int(m.group(1)), int(m.group(2))
                cat = h[0x31:0x39].decode('ascii', 'replace').strip()
                rel = '%s\\%s\\%s' % (rom, sub, f)
                key = (zone, fl)
                old = found.get(key)
                if old is None or (old[1] == 'menumap' and cat != 'menumap'):
                    found[key] = (rel, cat)
    return found

def main():
    game, out = sys.argv[1], sys.argv[2]
    found = scan(game)
    with open(out, 'w') as o:
        o.write('/* fu_mapidx.inc: (zone, floor) -> the map picture\'s file, made by tools/fullui_map/make_map_index.py from an\n'
                ' * install (%d maps; a later redraw over an old placeholder of the same name). Generated: do not edit. */\n' % len(found))
        for (z, f), (rel, cat) in sorted(found.items()):
            o.write('{ %d, %d, "%s" }, /* %s */\n' % (z, f, rel.replace('\\', '\\\\'), cat))
    print('maps:', len(found))

if __name__ == '__main__':
    main()
