#!/usr/bin/env python3
"""(Kraken UI) the one mode menu's ways in, checked in the source (no game, no device). History below.

On, from the off state (the utility row is there then): every iOS layout with the utility row's pop-up
(portrait's "..." pill, landscape's "Utility" pill) puts a "Full UI" pill in it, and its release toggles
Full UI on the game's thread. Also the chat command /fullui on | off.
Off, from inside Full UI (the drawer model has no utility row): the band's Utility section ends with
"Full UI off", the side drawer's Layout page has a Full UI switch, both by /fullui off.
"""
import re
import sys
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent.parent.parent
fails = []


def check(cond, what):
    print(("ok   " if cond else "FAIL ") + what)
    if not cond:
        fails.append(what)


def func_body(src, name):
    m = re.search(r"^static void " + name + r"\([^;{]*?\)\n\{", src, re.M | re.S)
    if not m:
        return ""
    i, depth = m.end(), 1
    while depth and i < len(src):
        depth += {"{": 1, "}": -1}.get(src[i], 0)
        i += 1
    return src[m.start():i]


import re as _re
def _flat(s):
    # (port) upstream's clang-format reflows lines: whitespace runs compare as one space
    return _re.sub(r"\s+", " ", s).replace("( ", "(").replace(" )", ")")


# (Kraken UI, Onzozo 13 Dec: "only one menu to control it") every pop-up's old Full UI pill is the Kraken UI pill now,
# and it opens the one mode menu (touch_mode_menu, iOS's sheet); nothing in the pad switches the mode by itself
touch = (ROOT / "host/touch.c").read_text()
for fn in ("layout_portrait", "layout_fan", "layout_landscape"):
    body = _flat(func_body(touch, fn))
    more = body.find("C_MORE")
    pill = body.find('add(C_SOUND, 2, GFX_TOUCH_PILL, 0, "Kraken UI"')
    check(more >= 0 and pill > more and "if (g_more)" in body[more:pill + 1],
          f"{fn}: the utility pop-up (C_MORE) holds the Kraken UI pill")

up = _flat(func_body(touch, "finger_up_row"))
check(re.search(r"f->what == C_SOUND && c->btn == 2\)[^{]*\{ g_more = 0; touch_mode_menu\(", up) is not None,
      "finger_up_row: the Kraken UI pill opens the one menu")
check(re.search(r"int armed = [^;]*f->what == C_SOUND", up) is not None,
      "finger_up_row: the pop-up's pills answer a plain tap (no 300 ms hold)")
check("modern_fullui_toggle();" not in up, "finger_up_row: no Full UI switch of its own")

cmd = _flat((ROOT / "host/addons/cmd.c").read_text())
check('!strcasecmp(a, "on") ? 1' in cmd and '!strcasecmp(a, "off") ? 0' in cmd and "modern_fullui_set(m);" in cmd,
      "cmd.c: /fullui on | off (typed, for the tests and scripts)")

dock = (ROOT / "kraken-ui/ashita/addons/libs/xi_ui_dock.lua").read_text()
check("add('Kraken UI', 'power', function ()" in dock and "xi.panel.mode_menu" in dock,
      "band > Utility: the Kraken UI menu")
check("/fullui off" not in "\n".join(l for l in dock.splitlines() if not l.strip().startswith("--")),
      "band > Utility: no Full UI switch of its own")
check("Utility = 'sliders'" in dock, "band: the Utility section has its glyph")
lay = (ROOT / "kraken-ui/ashita/addons/libs/xi_ui_layout.lua").read_text()
check("switch_row('full_ui'" not in lay and "header = 'Mode'" not in lay, "Layout: no mode switch of its own")
menu = (ROOT / "kraken-ui/ashita/addons/libs/xi_ui_menu.lua").read_text()
check("label = 'Layout'" in menu, "the menu lists the Layout page")

print("PASS" if not fails else f"{len(fails)} FAILED")
sys.exit(1 if fails else 0)
