#!/bin/sh
# gallery.sh: the gallery check, one command (under two minutes) in place of a long audit.
#   1. draws every Full UI page (ctx.pages, through the float layer's popover, the drawer model) and the page frame's
#      demo (xi_ui_page: content, loading, empty) in the four shapes, Dark glass, also with the keyboard up;
#   2. taps the centre of every drawn control (run.lua's TAPTEST) and fails on a Lua error, a tap that lands on the
#      wrong control, an F.Slots overlap, anything under the keyboard;
#   3. the token lint (gallery_lint.py): a new hard-coded colour in libs/xi_ui_*.lua fails;
#   4. renders one contact sheet: preview/gallery/contact.png.
# One "FAIL <kind>: ..." line a failure; exit 1 on any. GALLERY_LINT_UPDATE=1 rewrites the lint's baseline.
# LUAJIT, PYTHON, REC (the record folder) can be set; preview tooling only, nothing here goes to the phone.
cd "$(dirname "$0")/../.." || exit 2
LUAJIT=${LUAJIT:-$HOME/Git/xoa-fullui/build/luajit}
[ -x "${LUAJIT%% *}" ] || LUAJIT="build/luajit -joff"
PYTHON=${PYTHON:-$HOME/Git/xoa-art/.venv/bin/python3}
[ -x "$PYTHON" ] || PYTHON=python3
REC=${REC:-${TMPDIR:-/tmp}/fullui_gallery_rec}
rm -rf "$REC/gallery" "$REC/gallery_png"
mkdir -p "$REC/gallery" preview/gallery || exit 2
T0=$(date +%s)
fail=0
GALLERY=1 DRAWER_ALL=1 TAPTEST=1 $LUAJIT tools/fullui_preview/run.lua kraken-ui/ashita "$REC" 2> "$REC/gallery/stderr.txt"
rc=$?
if [ $rc -ne 0 ]; then
  fail=1
  # (a crash of the run itself, not a counted failure: its message)
  [ $rc -ne 1 ] || ! grep -q . "$REC/gallery/index.txt" 2>/dev/null && sed 's/^/FAIL lua-error: /' "$REC/gallery/stderr.txt" | tail -5
fi
"$PYTHON" tools/fullui_preview/gallery_lint.py kraken-ui/ashita/addons/libs tools/fullui_preview/gallery_lint_baseline.txt ${GALLERY_LINT_UPDATE:+--update} || fail=1
if [ -s "$REC/gallery/index.txt" ]; then
  ( cd tools/fullui_preview && FULLUI_S=${FULLUI_S:-1} "$PYTHON" render_gallery.py "$REC" ../../preview/gallery ) || { echo "FAIL render: the contact sheet was not drawn"; fail=1; }
else
  echo "FAIL render: nothing recorded, no contact sheet"; fail=1
fi
echo "gallery check: $([ $fail -eq 0 ] && echo PASS || echo FAIL) in $(( $(date +%s) - T0 )) s"
exit $fail
