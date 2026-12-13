#!/usr/bin/env python3
"""fullui_mode_src_test.py - (modes) the host's wiring of the three modes, read from the source (touch.c is not a unit):
Game mode hides the controls (and with them the bands and Full UI's layer: layout() with no controls zeroes the panel),
the bars and the echo; a touch in Game mode does not bring the pad back; the three-finger sheet only in the game; the
controller offer on GAMEPAD_ADDED; a chip's touch (C_PANEL / C_FULLUI) is never handed to the camera later."""
import re, sys
import re as _re
def _flat(s):
    # (port) upstream's clang-format reflows lines: compare with whitespace runs as one space
    s = _re.sub(r'\s+', ' ', s)
    return s.replace('( ', '(').replace(' )', ')')
src = open('host/touch.c').read()
src = _flat(src)
mod = open('host/modern.c').read()
mod = _flat(mod)
lx = open('host/addons/lua_xi.c').read()
lx = _flat(lx)
nat = open('host/ios_native.m').read()
nat = _flat(nat)
bad = 0
def ok(c, what):
    global bad
    if not c:
        bad += 1
        print('FAIL', what)
ok('!game_hidden()' in re.search(r'int show = [^;]*;', src).group(0), 'refresh: Game mode hides the controls')
ok(re.search(r'if \(!controls\)\s*\{\s*xi_panel_set_rect\(0, 0, 0, 0, 1.0f\);', src) is not None, 'no controls: the panel (bands, Full UI layer) zeroed')
ok('!touch_drawer_model() && !game_hidden()' in src, 'the echo pill hidden in Game mode')
ok('g_in_game && !game_hidden() ? net_bars()' in src, 'the network bars hidden in Game mode')
ok('SDL_GetAtomicInt(&g_pad_used) && !game_hidden())' in src, 'a touch in Game mode does not bring the pad back')
ok(re.search(r'fu_hold_check\(&g_hold[^;]*g_in_game\s*&&\s*!modern_pregame\(\)', src) is not None, 'the sheet only in the game')
# (Kraken UI, Onzozo 13 Dec: "only one menu to control it") every way in opens touch_mode_menu; nothing pops up for a controller
ok('SDL_EVENT_GAMEPAD_ADDED' in src and 'ios_native_mode_offer' not in src, 'a controller connecting: no pop-up, no switch')
ok(src.count('touch_mode_menu("') >= 3, 'the Kraken button, the Utility pill and three fingers all open the one menu')
ok('"mode_menu", pn_mode_menu' in lx, 'xi.panel.mode_menu: the Kraken card opens the same menu')
ok('modern_fullui_toggle();' not in re.sub(r'/\*.*?\*/', '', src, flags=re.S), 'no Full UI switch of its own in the pad')
ok('&& !modern_pregame(); }' in src, 'Game mode only in the game (the pre-game Back kept)')
ok('mode_hold_event(e, x, y);' in src, 'every finger event seen by the three-finger hold')
# chip ownership: a C_PANEL / C_FULLUI finger is never turned into C_LOOK / C_STICK
for m in re.finditer(r'(\w+)->what = C_(LOOK|STICK|PINCH)', src):
    pass
conv = re.findall(r'if \([^)]*what == C_(?:PANEL|FULLUI)[^)]*\)\s*[^;{]*what = C_(LOOK|STICK|PINCH)', src)
ok(not conv, 'a chip touch is never handed to the camera')
pinch_pairs = re.findall(r'o->what == C_LOOK', src)
ok(len(pinch_pairs) >= 2, 'the pinches pair camera fingers only')
ok('fu_mode_frame();' in mod and 'ios_native_mode_pick()' in mod, 'the sheet answered on the game thread')
ok(mod.count('fu_mode_crash();') >= 2, 'Full UI down: the note (both give-up paths)')
ok('"game_mode", pn_game_mode' in lx and '"ui_mode_pending"' in lx and '"status_bar"' in lx, 'xi.panel.game_mode / ui_mode_pending / status_bar')
ok('"fumode\\tpick\\t"' in nat, "the host's answers never reach Lua's mailbox")
# (hot-host) the Kraken button: Touch Controller from Touch back to Touch in one tap, as the sheet's Touch
ok(re.search(r'fu_kraken_show\(g_in_game,\s*modern_pregame\(\),\s*modern_fullui\(\),\s*1\b', src) is not None, 'the Kraken: in the game, always in Touch Controller (the way to the menu)')
ok(re.search(r'if \(!controls \|\| !kraken_want\(\)', src) is not None, 'the Kraken: laid out only when wanted, with the pad up')
ok(re.search(r'C_KRAKEN\)[^}]*if \(over && !g_editing\)\s*\{\s*touch_mode_menu\(', src) is not None, 'the Kraken: a tap opens the menu')
ok(re.search(r'int w = SDL_SetAtomicInt\(&g_mode_want, -1\);\s*if \(w >= 0 && w <= 2 && !\(w == FU_MODE_TOUCH && fu_back_ask\(FU_BACK_MODE, [^)]*\)\)\)\s*modern_ui_mode_set\(w,', mod) is not None, 'the Kraken: Touch done as the sheet does it, on the game thread (a game window in front: closed first, fu_back.h)')
# (hot-fuback) Full UI and the game's menus never together: every way on goes through the closing; nothing in the chat log
ok(mod.count('fu_back_ask(') >= 4 and 'fu_back_frame(state);' in mod, 'Full UI asked over a game window: the Kraken, the sheet and the Utility switch close it first')
ok(re.search(r'static void fu_back_frame\(int state\)(?:(?!\} static )[\s\S])*xi_chat_write', mod) is None, 'the closing never writes to the chat log')
ok(re.search(r'if \(!mode && g_fu > 0\).{0,240}?SDL_SetAtomicInt\(&g_fu_left, 1\);', mod) is not None, 'Touch Controller from Touch: Full UI turned off after on')
ok('if (r == -1) /* (hot-host)' in mod, "a fault's restart is not the player's Touch Controller")
print('fullui_mode_src_test: %s' % ('ok' if not bad else '%d failed' % bad))
sys.exit(1 if bad else 0)
