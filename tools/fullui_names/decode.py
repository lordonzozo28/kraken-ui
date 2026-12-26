"""decode.py: a menu sprite's caption, read from its parts when they are the menus' own letters
("font/font"; host/datui.c's GLYPHS give each letter's place in that texture). The game draws a caption
twice: a faint shadow (alpha 32) and the letters (alpha 127); the letters are read left to right, a gap
of 3 texels or more a space. Tooling only."""
import re

GLYPHS = {}   # (u, v) -> character

def load_glyphs(datui_c):
    body = open(datui_c).read().split('static const UiGlyph GLYPHS[] = {', 1)[1].split('};', 1)[0]
    for m in re.finditer(r"\{ '(\\?.)', (\d+), (\d+), (\d+), (\d+), (\d+) \}", body):
        GLYPHS[(int(m.group(2)), int(m.group(3)))] = m.group(1).replace('\\', '')

def caption(parts):
    """the caption's text, or None (no letters, or one not known)"""
    letters = [p for p in parts if p['image'] == 'font    font    ']
    if not letters:
        return None
    top = max(p['color'][3] for p in letters)
    main = sorted((p for p in letters if p['color'][3] == top), key=lambda p: (min(p['y']) // 10, min(p['x'])))
    out, prev = '', None
    for p in main:
        c = GLYPHS.get((p['u'], p['v']))
        if c is None:
            return None
        x0, x1, y0 = min(p['x']), max(p['x']), min(p['y'])
        if prev is not None and (abs(y0 - prev[2]) > 8 or x0 - prev[1] >= 3):
            out += ' '
        out += c
        prev = (x0, x1, y0)
    return out
