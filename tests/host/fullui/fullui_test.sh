#!/bin/sh
# Full UI, phase 0: xi.ui.fullui/windows/tap/hide_party in the addon harness (no game window, no
# menus), with FFXI_FULLUI unset (off at the start, as the phone) and =1, then /fullui both and /fullui off.
#
#   tests/fullui_test.sh --game <FFXI folder>
set -e
here=$(cd "$(dirname "$0")" && pwd)
root=$(dirname "$here")
[ "$1" = "--game" ] && [ -n "$2" ] || { echo "usage: $0 --game <FFXI folder>"; exit 2; }
game="$2"
data=$(mktemp -d "${TMPDIR:-/tmp}/fullui.XXXXXX")
trap 'rm -rf "$data"' EXIT
mkdir -p "$data/xi/addons"
cp -R "$here/addons/fulluitest" "$data/xi/addons/"
fail=0
for mode in "" 1; do
    FFXI_FULLUI="$mode" FFXI_ADDONS_LUA="$root/host/addons/lua" "$root/build/host64" --game "$game" --data-dir "$data" \
        --addon-harness "$here/fullui_test.txt" > "$data/raw.txt" 2>&1 || true
    got=$(grep -E '^fullui=|^\[chat .*fullui=' "$data/raw.txt" | sed 's/^\[chat [0-9]*\] //' | tr '\n' '|')
    # at the start (FFXI_FULLUI: a desktop's; the phone has none), after /fullui both, after /fullui off
    want="fullui=${mode:-0} windows=0 tap=0 party_hidden=false|fullui=2 windows=0 tap=0 party_hidden=false|fullui=0 windows=0 tap=0 party_hidden=false|"
    if [ "$got" = "$want" ]; then
        echo "FFXI_FULLUI=${mode:-unset}: $got"
    else
        echo "FFXI_FULLUI=${mode:-unset}: FAIL: got '$got', want '$want'"
        grep -E 'fullui|error' "$data/raw.txt" | head -20
        fail=1
    fi
done
# the talk window: the line once, its name apart; a party line not taken; colour codes out
FFXI_ADDONS_LUA="$root/host/addons/lua" "$root/build/host64" --game "$game" --data-dir "$data" --addon-harness "$here/fullui_talk.txt" > "$data/talk.txt" 2>&1 || true
got=$(grep -E '^talk=|^\[chat .*talk=' "$data/talk.txt" | sed 's/^\[chat [0-9]*\] //' | tr '\n' '#')
want="talk=nil|nil#talk=Remiotte|Those Norvallen few fought unflinchingly to the very brink of obliteration... Their leader, Marquis Leonoyne, was#talk=Remiotte|Those Norvallen few fought unflinchingly to the very brink of obliteration... Their leader, Marquis Leonoyne, was#talk=Guard|Take the {Key Item} to the gate.#"
lines=$(grep -c 'talk line (mode' "$data/talk.txt" || true)
if [ "$got" = "$want" ] && [ "$lines" = 2 ]; then
    echo "talk: $got (lines kept: $lines)"
else
    echo "talk: FAIL: got '$got' (lines kept: $lines), want '$want' (2)"
    grep -E 'fullui|talk|error' "$data/talk.txt" | head -20
    fail=1
fi
# the tiles of a lifted window: every crop inside its own tile, every tile inside the view (host/fullui_layout.h)
if cc -I "$root/host" "$here/fullui_layout_test.c" -o "$data/fullui_layout_test" && "$data/fullui_layout_test"; then :; else fail=1; fi
# the see-through panel over a boxed picture: the whole drawable, not the picture's rectangle (round 7's squash)
if awk '/^static void draw_panel\(/,/^}/' "$root/runtime/portable/gfx_metal.m" | grep -q 'if (g_touch_ios)' &&
   awk '/^static void draw_panel\(/,/^}/' "$root/runtime/portable/gfx_metal.m" | grep -A1 'if (g_touch_ios)' | grep -q 'setViewport:(MTLViewport){ 0, 0, w, h, 0, 1 }'; then
    echo "panel viewport: the whole drawable under the iOS pad"
else
    echo "panel viewport: FAIL (draw_panel's see-through branch keeps the picture's viewport)"; fail=1
fi
[ $fail -eq 0 ] && echo "fullui_test: PASS" || { echo "fullui_test: FAIL"; exit 1; }
