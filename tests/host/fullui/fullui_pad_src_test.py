import re as _re
def _flat(s):
    # (port) upstream's clang-format reflows lines: compare with whitespace runs as one space
    s = _re.sub(r'\s+', ' ', s)
    return s.replace('( ', '(').replace(' )', ')')
"""fullui_pad_src_test.py (fullui-pad): the Touch Controller and a real controller take their face buttons from ONE
table (runtime/portable/padface.h), so they cannot drift apart:
  - host/touch.c puts every face button it lays out (add_fn) on PADFACE[...].sdl and its XInput code from PADFACE
  - runtime/portable/input.c builds XInput's face bits from PADFACE, reads a real controller through its layout,
    never changes our own (virtual) pad, and applies a controller's remap only to a real one
  - the Lua binding (xi.input.controller / controller_set) is registered
Run from the repo's root: python3 tests/fullui_pad_src_test.py"""
import re
import sys

bad = 0


def ok(c, what):
    global bad
    if not c:
        bad += 1
        print('FAIL', what)


touch = open('host/touch.c').read()
touch = _flat(touch)
inp = open('runtime/portable/winapi/input.c').read()
inp = _flat(inp)
lua = open('host/addons/lua_xi.c').read()
lua = _flat(lua)

ok(re.search(r'#include "(?:\.\./runtime/portable/)?padface\.h"', touch) is not None, 'touch.c includes padface.h')
faces = re.findall(r'add_fn\(C_BUTTON, ([^,]+),', touch)
face_like = [f for f in faces if re.search(r'NORTH|SOUTH|EAST|WEST|PADFACE', f)]
ok(len(face_like) >= 8, 'touch.c lays out its face buttons with add_fn (%d found)' % len(face_like))
for f in face_like:
    ok(f.startswith('PADFACE['), 'touch.c face button from the table, not %s' % f)
ok('FB[4] = { PADFACE[PADFACE_TOP].sdl, PADFACE[PADFACE_BOTTOM].sdl, PADFACE[PADFACE_LEFT].sdl, PADFACE[PADFACE_RIGHT].sdl }' in touch,
   'the strip\'s face diamond from the table')
ok(re.search(r'return PADFACE\[across \?', touch) is not None, 'the discs\' face rim from the table')
ok('return PADFACE[padface_pos(btn)].code;' in touch, 'touch.c xinput_code: a face button\'s code from the table')
ok(not re.search(r'case SDL_GAMEPAD_BUTTON_(SOUTH|EAST|WEST|NORTH): return', touch), 'touch.c: no face code of its own')

xpad = inp[inp.index('int input_xpad('):inp.index('int input_pad_dinput(')]
ok('PADFACE[pos].xbit' in xpad, 'input_xpad: the face bits from the table')
ok(not re.search(r'SDL_GAMEPAD_BUTTON_(SOUTH|EAST|WEST|NORTH), 0x', xpad), 'input_xpad: no face bit of its own')
ok('face_layout(p)' in xpad and 'pad_button_as(' in xpad, 'input_xpad reads through the controller\'s layout')
ok(re.search(r'if \(SDL_IsJoystickVirtual\(SDL_GetGamepadID\(p\)\)\)\s*return PADFACE_POSITION;', inp) is not None,
   'our own pad (the touch controls\') always by position')
ok(re.search(r'if \(!SDL_IsJoystickVirtual\(SDL_GetGamepadID\(p\)\)\)\s*\{[^}]*padcfg_apply', xpad, re.S) is not None,
   'a remap only on a real controller')
ok('{ "controller", i_controller }, { "controller_set", i_controller_set }' in lua, 'xi.input.controller / controller_set')

print('fullui_pad_src_test: %s' % ('ok' if bad == 0 else '%d failed' % bad))
sys.exit(1 if bad else 0)
