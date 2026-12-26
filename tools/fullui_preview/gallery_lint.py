"""gallery_lint.py: the token lint. A hard-coded colour (K.rgba(, a 0xAARRGGBB literal, IM_COL32) in
kraken-ui/ashita/addons/libs/xi_ui_*.lua is a failure, outside xi_ui_ios.lua, xi_ui_theme.lua and xi_ui_art.lua (colours
come from K.C / F.Theme.tok: docs/fullui-conventions.md). The offenders that were there when the lint was written are
in gallery_lint_baseline.txt (file, tab, the line's text); only new ones fail.
Usage: python3 gallery_lint.py <libs_dir> <baseline.txt> [--update]   (--update or no baseline: write it)"""
import collections, glob, os, re, sys

EXEMPT = {'xi_ui_ios.lua', 'xi_ui_theme.lua', 'xi_ui_art.lua'}
PAT = re.compile(r'K\.rgba\s*\(|\b0x[0-9A-Fa-f]{8}\b|IM_COL32')


def code(line):
    """the line without its -- comment (a -- inside a quoted string is kept)"""
    out, q, i = [], None, 0
    while i < len(line):
        c = line[i]
        if q:
            if c == '\\':
                out.append(line[i:i + 2]); i += 2; continue
            if c == q:
                q = None
        elif c in '\'"':
            q = c
        elif line.startswith('--', i):
            break
        out.append(c); i += 1
    return ''.join(out)


def scan(libs):
    found = []
    for path in sorted(glob.glob(os.path.join(libs, 'xi_ui_*.lua'))):
        name = os.path.basename(path)
        if name in EXEMPT:
            continue
        block = False
        for n, line in enumerate(open(path, encoding='utf-8', errors='replace'), 1):
            if block:
                if ']]' in line:
                    block = False
                continue
            if line.lstrip().startswith('--[['):
                block = ']]' not in line
                continue
            c = code(line)
            if PAT.search(c):
                found.append((name, n, ' '.join(c.split())))
    return found


def main():
    libs, base = sys.argv[1], sys.argv[2]
    found = scan(libs)
    if '--update' in sys.argv or not os.path.exists(base):
        with open(base, 'w') as f:
            for name, _, text in found:
                f.write('%s\t%s\n' % (name, text))
        print('token lint: baseline written, %d hard-coded colour lines in %d files (%s)' % (len(found), len({x[0] for x in found}), base))
        return 0
    left = collections.Counter(tuple(l.rstrip('\n').split('\t', 1)) for l in open(base) if '\t' in l)
    new = []
    for name, n, text in found:
        if left[(name, text)] > 0:
            left[(name, text)] -= 1
        else:
            new.append((name, n, text))
    for name, n, text in new:
        print('FAIL token-lint: %s:%d: a hard-coded colour (use K.C / F.Theme.tok): %s' % (name, n, text[:160]))
    print('token lint: %d hard-coded colour lines, %d in the baseline, %d new' % (len(found), len(found) - len(new), len(new)))
    return 1 if new else 0


if __name__ == '__main__':
    sys.exit(main())
