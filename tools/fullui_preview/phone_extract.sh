#!/bin/bash
# phone_extract.sh (hot-gate): the phone-reality fixtures from a phone log, our own lines only.
#   phone_extract.sh <fullui log> <from HH:MM:SS> <to HH:MM:SS> > fixtures/phone_<when>.log
# Keeps only the window list, the windows in front, the canvas line, replaced / the game's own window / keep-off /
# gamemenu / bar / fan / drawer / target lines and the menu models' rows (their texts={...} dropped: those carry the
# chat log's painted lines, other players' words). Never a chat line, a "float for a line", a probe or a name.
LOG=$1; FROM=$2; TO=$3
awk -v a="$FROM" -v b="$TO" '$2 >= a && $2 <= b' "$LOG" \
  | grep -E 'hud windows:|in front:|\] sit=|^.{20}replaced:|the game.s own window|keep off the game.s windows|gamemenu:|\] bar:|\] fan:|pad drawer|\] target [^:]*: (cursor|attack)|model: \{name="(playermo|quest01|query|mogext|jobchang|menuwind|statcom2|comyn|socialme)"|menu session|^.{20}  [a-z0-9]+ *@[0-9]+,[0-9]+-[0-9]+,[0-9]+ ->|safe box:|names over heads' \
  | grep -v 'no float for a line' \
  | sed -E 's/,texts=\{.*$/}/'
