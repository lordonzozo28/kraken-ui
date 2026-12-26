#!/bin/sh
# Full UI previews: record the staged addon on a fake game (LuaJIT), render PNGs (Pillow), refresh
# stage/MANIFEST.txt. LUAJIT: a luajit binary (one can be linked from the repo's own LuaJIT build:
#   cc -O1 -o luajit -Ibuild/third_party/luajit-src/src third_party/luajit/src/luajit.c build/third_party/luajit-src/src/libluajit.a -lm)
# PYTHON: a python3 with Pillow. Preview tooling only; nothing here is installed on the phone.
set -e
cd "$(dirname "$0")/../.."
LUAJIT=${LUAJIT:-luajit}
PYTHON=${PYTHON:-python3}
REC=$(mktemp -d)
mkdir -p "$REC/phase1" "$REC/phase2" "$REC/v3" "$REC/v5" "$REC/v6" "$REC/v7" "$REC/v10" "$REC/v11" "$REC/v12" "$REC/v13" "$REC/v14" "$REC/v15"
for f in kraken-ui/ashita/addons/libs/*.lua kraken-ui/ashita/addons/fullui/fullui.lua kraken-ui/ashita/addons/readout/readout.lua; do
  "$LUAJIT" -e "local f, e = loadfile('$f'); if not f then print(e); os.exit(1) end"
done
"$LUAJIT" tools/fullui_preview/run.lua kraken-ui/ashita "$REC"
# round 14: every state again in the drawer model (the picture whole, the pad in its drawer), taps checked; no renders
DREC=$(mktemp -d); mkdir -p "$DREC/phase1" "$DREC/phase2" "$DREC/v3" "$DREC/v5" "$DREC/v6" "$DREC/v7" "$DREC/v10" "$DREC/v11" "$DREC/v12" "$DREC/v13" "$DREC/v14" "$DREC/v15"
DRAWER_ALL=1 TAPTEST=1 "$LUAJIT" tools/fullui_preview/run.lua kraken-ui/ashita "$DREC"
rm -rf "$DREC"
"$PYTHON" tools/fullui_preview/render.py "$REC" preview
( cd tools/fullui_preview && "$PYTHON" pad_mockup.py "$REC" ../../preview/v3/dynamic_pad_mockup.png )
# round 6: preview/v4 - the iOS pad drawn by the app's own touch shader (padrender, this Mac's Metal), 2x and 3x
PADRENDER=${PADRENDER:-$REC/padrender}
[ -x "$PADRENDER" ] || swiftc -O tools/fullui_preview/padrender/padrender.swift -o "$PADRENDER"
PADRENDER="$PADRENDER" FULLUI_S=2 "$PYTHON" tools/fullui_preview/render_v4.py "$REC" preview/v4 full
PADRENDER="$PADRENDER" FULLUI_S=3 "$PYTHON" tools/fullui_preview/render_v4.py "$REC" preview/v4 bottom
# round 7: preview/v5 - the staged shared xi_band and readout in Full UI's iOS look, party / trusts, lifted windows
PADRENDER="$PADRENDER" FULLUI_S=2 "$PYTHON" tools/fullui_preview/render_v5.py "$REC" preview/v5
# round 8: preview/v6 - safe area, player-only bubbles, the real geoband / trustsets in the iOS look, the Status page
PADRENDER="$PADRENDER" FULLUI_S=2 "$PYTHON" tools/fullui_preview/render_v6.py "$REC" preview/v6
# round 9: preview/v7 - buffs as chips, the compose bar, our pages for the game's item list / main menu, the one
# Status tab, a list of names in one column with the pager (run.lua fails on any Lua error drawn in any frame)
PADRENDER="$PADRENDER" FULLUI_S=2 "$PYTHON" tools/fullui_preview/render_v7.py "$REC" preview/v7
# round 12: preview/v11 - every state over four backdrops, contacts, the Utility pop-up, a storyboard per geometry
PADRENDER="$PADRENDER" FULLUI_S=2 "$PYTHON" tools/fullui_preview/render_v11.py "$REC" preview/v11
# round 13: preview/v12 - the moments (zone titles, the fight starting, a foe defeated), the storyboards with them
PADRENDER="$PADRENDER" FULLUI_S=2 "$PYTHON" tools/fullui_preview/render_v12.py "$REC" preview/v12
# round 14: preview/v13 - the drawer model, the emoji band, the side drawer, equipment, items, the smoke stacks
PADRENDER="$PADRENDER" FULLUI_S=2 "$PYTHON" tools/fullui_preview/render_v13.py "$REC" preview/v13
# round 15: preview/v14 - typing in the full-screen model, the slim equipment drawer, density, the pad's two clusters,
# the capsule, the band as a paged grid, the stacks' backing, the HUD nits; a "type a message" storyboard
PADRENDER="$PADRENDER" FULLUI_S=2 "$PYTHON" tools/fullui_preview/render_v14.py "$REC" preview/v14
# round 9: every iOS branch of the shared code on phone-shaped mocks (an ImFont / ImVec2 userdata), failing on any error
"$LUAJIT" tools/fullui_preview/ios_branches.lua
# round 12: the same states on the app's own ImGui Lua binding (realbind: gui_lua.cpp + the phone's libs/imgui.lua,
# read from the phone mirror), the contract and ImGui's real press order; any error or ImGui assertion fails
PHONELIBS=${PHONELIBS:-$HOME/Git/xoa-phone-push/ashita/addons/libs}
[ -x build/realbind ] || clang++ -std=c++17 -O1 -Ithird_party/imgui -Ithird_party/luajit/src -Ihost/addons -Ihost -Iruntime -Igenerated \
  '-DIMGUI_USER_CONFIG="../../host/addons/imconfig_xi.h"' tools/fullui_preview/realbind/realbind.cpp host/addons/gui_lua.cpp \
  build/third_party/imgui.a build/third_party/luajit.a -o build/realbind
RB=$(mktemp -d); mkdir -p "$RB/phase1" "$RB/phase2" "$RB/v3" "$RB/v5" "$RB/v6" "$RB/v7" "$RB/v10" "$RB/v11" "$RB/v12" "$RB/v13" "$RB/v14" "$RB/v15"
build/realbind tools/fullui_preview/realbind/realbind.lua kraken-ui/ashita "$PHONELIBS" "$RB"
rm -rf "$RB"
# round 7: with Full UI's iOS look off, the staged xi_band and readout draw exactly as the phone's copies (phone_base/)
"$LUAJIT" tools/fullui_preview/band_equal.lua
( cd stage && find . -type f ! -name MANIFEST.txt | sort | while read -r f; do echo "$(md5 -q "$f")  ${f#./}"; done ) > stage/MANIFEST.txt
cp "$REC/geo.txt" preview/geo.txt
rm -rf "$REC"
cat stage/MANIFEST.txt
