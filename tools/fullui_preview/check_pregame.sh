#!/bin/bash
# (r17r) the pre-game screen, a check of its own (band_equal is left as it is: in the game nothing changed).
#  1. fu_pregame_hide over the stages (title, character list, the lobby's Config, yes / no, lobby bar, fades, zone
#     changes, logout, disconnect) in both modes: tests/fullui_pregame_test.c
#  2. the host's wiring, read from the source: before the game the pad / band / bar are put away (show 0), the addons'
#     drawing over the game left out (gui.cpp overlay), Back is the only control and sends Escape only (one a tap),
#     every other tap is the game's own click (keep_event: put away, only the toggle / Back are ours), never a press
#  3. where Back sits in the four shapes of Onzozo's iPhone Duo (cover / inner, portrait / landscape): its rect
cd "$(dirname "$0")/../.."
fail=0; n=0
ok() { n=$((n+1)); if eval "$1"; then :; else echo "FAIL: $2"; fail=$((fail+1)); fi; }
T=${TMPDIR:-/tmp}/pregame_test.$$
cc -w -O1 -Ihost -Iruntime -Iruntime/portable -Iruntime/portable/winapi -o "$T" tests/host/fullui/fullui_pregame_test.c && "$T" | tail -1 | tee "$T.out"; rm -f "$T"
ok 'grep -q ", 0 failed" "$T.out"' "fu_pregame_hide stages"; rm -f "$T.out"
FT=$(mktemp); tr -s ' \t\n' '   ' < host/touch.c | sed 's/( /(/g; s/ )/)/g' > "$FT"   # (port) clang-format reflows lines
ok 'grep -q "&& !pre_hidden()" "$FT"' "refresh: show not forced off before the game"
ok 'grep -q "if (pre_hidden())" host/touch.c' "layout: Back not laid out alone before the game"
ok '[ "$(grep -c "add(C_PREBACK" host/touch.c)" = 1 ]' "more than one Back"
ok 'awk "/f->what == C_PREBACK/,/return;/" host/touch.c | grep -q "escape(e->windowID"' "Back does not send Escape"
ok '! awk "/f->what == C_PREBACK/,/return;/" host/touch.c | grep -q "press(\|click(\|key(\|want_button"' "Back sends something other than Escape"
ok 'grep -q "g_ctl\[i\].ctl == C_TOGGLE || g_ctl\[i\].ctl == C_PREBACK)) && !finger(POINTER_FINGER))" "$FT"' "keep_event: taps off Back not the game's own"
ok 'grep -q "if (modern_pregame() && !modern_pad_window())" host/addons/gui.cpp' "gui overlay: addons drawn before the game"
ok 'grep -q "SDL_SetAtomicInt(&g_pregame, 0)" host/modern.c' "no way back in a zone without the menus"
ok '! ls host runtime/portable/winapi | grep -q "signin_ios\|k32_pol\|autologin\|polsignin"' "private sign-in files in the public tree"
# 3. the four shapes (points; safe-area insets as the Duo reports them; TOGGLE 44, margins as touch.c)
python3 - <<'PY' || fail=$((fail+1))
S = [("cover portrait", 466, 678, 0, 59, 0, 34), ("cover landscape", 678, 466, 59, 0, 59, 21),
     ("inner portrait", 669, 951, 0, 44, 0, 34), ("inner landscape", 951, 669, 44, 0, 44, 21)]
bad = 0
for name, w, h, l, t, r, b in S:
    sx, sy, sw, sh = l, t, w - l - r, h - t - b
    portrait = h > w
    bar = (not portrait) and sx >= 44 + 8
    tx = sx * 0.5 if bar else sx + 16 + 22
    by = sy + sh - (44 if bar else 16) - 22
    rect = (tx - 22, by - 22, tx + 22, by + 22)
    # the game's picture: portrait 4:3 at the top of the safe area; landscape the safe area
    pic = (sx, sy, sx + sw, sy + sw * 3 / 4) if portrait else (sx, sy, sx + sw, sy + sh)
    over = not (rect[2] <= pic[0] or rect[0] >= pic[2] or rect[3] <= pic[1] or rect[1] >= pic[3])
    onscreen = rect[0] >= 0 and rect[1] >= 0 and rect[2] <= w and rect[3] <= h
    where = "over the picture's bottom-left corner" if over else "off the picture"
    print(f"  {name:16s} Back at ({rect[0]:.0f},{rect[1]:.0f})-({rect[2]:.0f},{rect[3]:.0f}): {where}")
    if not onscreen: print(f"FAIL: {name}: Back off the screen"); bad += 1
raise SystemExit(bad)
PY
n=$((n+1))
echo "pre-game check: $n checks, $fail failed"
[ $fail = 0 ]
