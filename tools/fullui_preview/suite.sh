#!/bin/bash
# suite.sh: the whole headless Full UI suite, one command (about 4 minutes, parts in parallel). Preview tooling only.
#   run.lua plain, run.lua DRAWER_ALL=1 TAPTEST=1, the session tapes (run.lua REPLAY=tests/host/fullui/fullui_tapes, replay.lua), every
#   check_*.lua / *_test.lua, flat_check, the gallery. One "FAIL <part>" line a failing part, then its first errors.
#   Exit 1 on any failure. KEEP=1 keeps the output folder (printed); TREE (default: this checkout), LUAJIT, OUT can be set.
TREE=${TREE:-$(cd "$(dirname "$0")/../.." && pwd)}
cd "$TREE" || exit 2
LJ=${LUAJIT:-$HOME/Git/xoa-fullui/build/luajit}
[ -x $LJ ] || LJ=build/luajit
LJ="$LJ -joff"   # (r17r3) the JIT off, as on the phone: faster here and no load-only miscompiles (run.lua)
OUT=${OUT:-${TMPDIR:-/tmp}/fullui_suite_$$}
rm -rf "$OUT"; mkdir -p "$OUT/rec" "$OUT/drec"
T0=$(date +%s)
QUICK=0; if [ "$1" = --quick ]; then QUICK=1; shift; QFILES="$*"; fi
P=tools/fullui_preview
part() { n=$1; shift; local t0=$(date +%s); "$@" > "$OUT/$n.txt" 2>&1; echo $? > "$OUT/$n.rc"; echo $(( $(date +%s) - t0 )) > "$OUT/$n.sec"; }
# (r17r3) --quick [files]: a small Lua fix's lane. Every check_*.lua + band_equal (they take seconds), then the tap test
# only for the states quick_map.txt names for the changed files, dark theme only unless a theme file changed; no
# plain run, replay or gallery. Files default to what git sees changed under stage/. Not for an install with an app
# build: that needs the whole suite.
if [ "$QUICK" = 1 ]; then
  files="$QFILES"; [ -n "$files" ] || files=$(git status --porcelain -- kraken-ui | awk '{print $NF}')
  pats=""; full=0; themes=0
  for f in $files; do
    b=$(basename "$f" .lua)
    case "$b" in xi_ui_theme*|xi_ui_tokens*) themes=1;; esac
    m=$(awk -v b="$b" '!/^#/ && NF>=2 && b ~ "^"$1"$" {print $2; exit}' $P/quick_map.txt)
    if [ -z "$m" ]; then full=1; elif [ "$m" != - ]; then pats="$pats $m"; fi
  done
  skip='_ffxi,_light'; [ $themes = 1 ] && skip=''
  echo "quick lane: $(echo $files | wc -w | tr -d ' ') file(s); tap states: $([ $full = 1 ] && echo all || echo "${pats:-none}"); themes: $([ $themes = 1 ] && echo all || echo dark)"
  if [ $full = 1 ]; then
    ( export SKIP="$skip"; DRAWER_ALL=1 TAPTEST=1 part tap $LJ $P/run.lua kraken-ui/ashita "$OUT/drec" ) &
  else
    i=0; for p in $pats; do i=$((i+1)); mkdir -p "$OUT/drec$i"; ( export SKIP="$skip" ONLY="$p"; DRAWER_ALL=1 TAPTEST=1 part tap$i $LJ $P/run.lua kraken-ui/ashita "$OUT/drec$i" ) & done
  fi
fi
[ "$QUICK" = 1 ] || {
part run $LJ $P/run.lua kraken-ui/ashita "$OUT/rec" &
DRAWER_ALL=1 TAPTEST=1 part tap $LJ $P/run.lua kraken-ui/ashita "$OUT/drec" &
mkdir -p "$OUT/rrec"; REPLAY=tests/host/fullui/fullui_tapes DRAWER_ALL=1 TAPTEST=1 part replay $LJ $P/run.lua kraken-ui/ashita "$OUT/rrec" &
}
# (hot-island) every gallery state on 7 shapes (the gallery's 4, the inner screen turned as the phone measured it, an
# iPad both ways): no tap target or text under iOS's status corner (gallery.lua G.check_island; the gallery's own run
# checks its 4 shapes too)
mkdir -p "$OUT/irec/gallery"; ISLAND=1 GALLERY=1 DRAWER_ALL=1 NO_EXITS=1 part island $LJ $P/run.lua kraken-ui/ashita "$OUT/irec" &
for t in band_equal ios_branches start_test econ_test check_econ_state check_map check_mapdots check_prompt check_compose \
         check_r17f1 check_r17f2 check_r17f2_chatpad check_targeting check_review check_rowtap router_test theme_check check_packets check_menugate check_hptree check_progress_dat check_fallback_title check_gbwalk check_compare check_rest check_text_codes check_exp check_lootfloat check_disengage check_trusts check_trustrel check_tilenames check_engaged check_detail check_keepout check_trustsave check_chips check_modes check_parts check_npctrade check_targetable check_corenpc check_names check_progress_names check_strip check_nochat check_floaticons check_floaticons_centre check_combatfmt check_stacks check_roe check_floaticons_legible check_action check_roe_data check_perf check_images check_gm_sweep check_burstdock check_holds check_targets_edge check_curated check_scen check_playermo check_phone1412 check_range check_phone check_gearpage check_gbgate check_itemrow check_kmenu check_fuback check_hotchat check_fulltext check_hoticons check_pad; do
  [ -f $P/$t.lua ] && part $t $LJ $P/$t.lua kraken-ui/ashita &
done
( clang -w -I host -I runtime -I runtime/portable -I runtime/portable/winapi tests/host/fullui/fullui_pregame_test.c -o "$OUT/pregame_test" && "$OUT/pregame_test" ) > "$OUT/pregame_test.txt" 2>&1; echo $? > "$OUT/pregame_test.rc" &   # (r17o) Full UI before the game
bash $P/check_pregame.sh > "$OUT/check_pregame.txt" 2>&1; echo $? > "$OUT/check_pregame.rc" &   # (r17r) the pre-game screen: Back only, nothing of ours drawn
( clang -w -I host -I runtime -I runtime/portable -I runtime/portable/winapi tests/host/fullui/fullui_talk_test.c -o "$OUT/talk_test" && "$OUT/talk_test" ) > "$OUT/talk_test.txt" 2>&1; echo $? > "$OUT/talk_test.rc" &   # (fixes 12-11) one NPC conversation, one look
( clang -w -I host -I runtime -I runtime/portable -I runtime/portable/winapi tests/host/fullui/fullui_child_test.c -o "$OUT/child_test" && "$OUT/child_test" ) > "$OUT/child_test.txt" 2>&1; echo $? > "$OUT/child_test.rc" &   # (fixes 12-11b) the trade's item list stays the game's
( clang -w -I host -I runtime -I runtime/portable -I runtime/portable/winapi tests/host/fullui/fullui_guard_test.c -o "$OUT/guard_test" && "$OUT/guard_test" ) > "$OUT/guard_test.txt" 2>&1; echo $? > "$OUT/guard_test.rc" &   # (heal) fu_guard.h, the heal policy
( clang -w -I host -I runtime -I runtime/portable -I runtime/portable/winapi tests/host/fullui/fullui_strip_test.c -o "$OUT/strip_test" && "$OUT/strip_test" ) > "$OUT/strip_test.txt" 2>&1; echo $? > "$OUT/strip_test.rc" &   # (strip) Touch Controller turned: the strip's layout maths
( clang -w -I host -I runtime -I runtime/portable -I runtime/portable/winapi tests/host/fullui/fullui_kraken_test.c -o "$OUT/kraken_test" && "$OUT/kraken_test" ) > "$OUT/kraken_test.txt" 2>&1; echo $? > "$OUT/kraken_test.rc" &   # (hot-host) the Kraken button: when, and where on the shapes
# (port) the host's text converter for check_text_codes, built once
[ -f build/libres_utf8.dylib ] || cc -std=c11 -O1 -w -shared -fPIC -Ihost -Ihost/addons -Iruntime -Iruntime/portable -Iruntime/portable/winapi -Ithird_party/sdl3-ios/include host/addons/res.c runtime/portable/vfs.c runtime/portable/plat_posix.c -o build/libres_utf8.dylib 2> "$OUT/libres_utf8.txt" || true
( clang -w -I host -I runtime -I runtime/portable -I runtime/portable/winapi tests/host/fullui/fullui_mode_test.c -o "$OUT/mode_test" && "$OUT/mode_test" && python3 tests/host/fullui/fullui_mode_src_test.py ) > "$OUT/mode_test.txt" 2>&1; echo $? > "$OUT/mode_test.rc" &   # (modes) fu_mode.h + the host's wiring
( clang -w -I host -I runtime -I runtime/portable -I runtime/portable/winapi tests/host/fullui/fullui_session_test.c -o "$OUT/session_test" && "$OUT/session_test" ) > "$OUT/session_test.txt" 2>&1; echo $? > "$OUT/session_test.rc" &   # (hot-flap) the one state machine owning the mode in a game menu session: replay, sweep, blink detector
( clang -w -I host -I runtime -I runtime/portable -I runtime/portable/winapi tests/host/fullui/fullui_back_test.c -o "$OUT/back_test" && "$OUT/back_test" ) > "$OUT/back_test.txt" 2>&1; echo $? > "$OUT/back_test.rc" &   # (hot-fuback) Full UI asked over a game menu: the windows closed first (Back), or the reason; the mode button in every state
( clang -w -I host -I runtime -I runtime/portable -I runtime/portable/winapi tests/host/fullui/fullui_safebox_test.c -o "$OUT/safebox_test" && "$OUT/safebox_test" ) > "$OUT/safebox_test.txt" 2>&1; echo $? > "$OUT/safebox_test.rc" &   # (12-11h) the interface in the safe area; the game menu session's switch
( clang -I runtime/portable tests/host/fullui/fullui_pad_test.c -o "$OUT/pad_test" && "$OUT/pad_test" && python3 tests/host/fullui/fullui_pad_src_test.py ) > "$OUT/pad_test.txt" 2>&1; echo $? > "$OUT/pad_test.rc" &   # (fullui-pad) the face buttons by position, one table for the Touch Controller and a controller; the default map per position
( python3 tests/host/fullui/fullui_icon_centre_test.py ) > "$OUT/icon_centre.txt" 2>&1; echo $? > "$OUT/icon_centre.rc" &   # (12-11e) round-button emblems centred
( python3 tests/host/fullui/fullui_emblem_test.py ) > "$OUT/emblem.txt" 2>&1; echo $? > "$OUT/emblem.rc" &   # (hot-kmenu) the Kraken emblem's letters inside the button's circle
wait
[ -f "$OUT/run.rc" ] && [ "$QUICK" != 1 ] && part flat_check $LJ $P/flat_check.lua "$OUT/rec"
REC="$OUT/grec" LUAJIT=$LJ part gallery sh $P/gallery.sh
fail=0
for rc in "$OUT"/*.rc; do
  n=$(basename "$rc" .rc)
  e=$(grep -c 'LUA ERROR\|^FAIL replay' "$OUT/$n.txt")
  if [ "$(cat "$rc")" != 0 ] || [ "$e" != 0 ]; then
    fail=1
    echo "FAIL $n (exit $(cat "$rc"), $e Lua errors)"
    { grep 'LUA ERROR\|^FAIL' "$OUT/$n.txt" || tail -4 "$OUT/$n.txt"; } | sed 's/^LUA ERROR in a preview: //' | head -${SHOW:-8} | cut -c1-260 | sed 's/^/    /'
  else
    echo "ok   $n${SECS:+ ($(cat "$OUT/$n.sec" 2>/dev/null) s)}"
  fi
done
echo "suite$([ "$QUICK" = 1 ] && echo " (quick lane)"): $([ $fail = 0 ] && echo GREEN || echo RED) in $(( $(date +%s) - T0 )) s ($OUT)"
[ $fail = 0 ] && [ -z "$KEEP" ] && rm -rf "$OUT"
exit $fail
