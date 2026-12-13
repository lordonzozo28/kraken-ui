#!/bin/sh
# polish_themes.sh <out_dir>: the gallery in the three themes, each over its riskiest backdrop (Dark glass over the
# night scene, FFXI blue over the bright sky, Light glass over the night scene), in parallel; one contact sheet each
# in <out_dir>/<theme>/contact.png and the singles in <out_dir>/<theme>/png. Failures: <out_dir>/<theme>/gallery.txt.
cd "$(dirname "$0")/../.." || exit 2
OUT=${1:-preview/polish/now}
SCR=${TMPDIR:-/tmp}/fullui_polish
for th in dark ffxi light; do
  case $th in ffxi) bg=lighting2.jpg ;; *) bg=lighting2.jpg:dark ;; esac
  (
    mkdir -p "$OUT/$th"
    W=$SCR/$th; rm -rf "$W"; mkdir -p "$W/repo"
    # (each theme its own contact path: gallery.sh writes preview/gallery/contact.png, so render here)
    REC=$W FORCE_THEME=$th GALLERY_BG=$bg sh tools/fullui_preview/gallery.sh > "$OUT/$th/gallery.txt" 2>&1 || true
  ) &
  sleep 2
done
wait
for th in dark ffxi light; do
  ( cd tools/fullui_preview && FORCE_THEME=$th GALLERY_BG=$( [ $th = ffxi ] && echo lighting2.jpg || echo lighting2.jpg:dark ) FULLUI_S=1 ${PYTHON:-$HOME/Git/xoa-art/.venv/bin/python3} render_gallery.py "$SCR/$th" "../../$OUT/$th" ) > /dev/null
  rm -rf "$OUT/$th/png"; cp -R "$SCR/$th/gallery_png" "$OUT/$th/png"
  echo "$th: $(tail -1 "$OUT/$th/gallery.txt")  $(grep -c '^FAIL' "$OUT/$th/gallery.txt") FAIL lines, $(grep '^FAIL' "$OUT/$th/gallery.txt" | grep -vc page_map) not the map's"
done
