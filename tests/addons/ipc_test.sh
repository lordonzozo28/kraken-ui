#!/bin/sh
# Two games at once: Windower's ipc messages between them (host/svc/ipc.c),
# and the send addon on top. Runs two addon harnesses on one data folder,
# with the players "Tester" and "Second", and compares what each one saw with
# tests/addons/ipc_test.expected.
#
#   tests/addons/ipc_test.sh --game <FFXI folder> [--update]
#
# The send part needs Windower's own send addon and libs, which are not in
# this repository. They come from WINDOWER, by default the windower folder of
# the player's data folder. Without them only ipctest runs, and its lines are
# compared.
set -e
here=$(cd "$(dirname "$0")" && pwd)
. "$here/common.sh"
args "$@"

data=$(mktemp -d "${TMPDIR:-/tmp}/ipctest.XXXXXX")
trap 'rm -rf "$data"' EXIT
mkdir -p "$data/windower/addons"
cp -R "$here/ipctest" "$data/windower/addons/"

: "${WINDOWER:=$(python3 "$root/tools/paths.py" game-data)/windower}"
send=0
if [ -f "$WINDOWER/addons/send/send.lua" ]; then
    send=1
    cp -R "$WINDOWER/addons/send" "$WINDOWER/addons/libs" "$data/windower/addons/"
    [ -d "$WINDOWER/res" ] && cp -R "$WINDOWER/res" "$data/windower/"
fi

# the login packets of the survey, for a player of this name (6 letters)
login() {
    (cd "$root" && python3 -c "
import sys; sys.path.insert(0, 'tools/addons'); import windower_survey as w
old, new = b'Tester'.hex(), sys.argv[1].encode().hex()
print('\n'.join('packet_in ' + p.replace(old, new) for p in w.LOGIN))" "$1")
}

# load_all <player>: the script's start. The run gives the other game time to
# come up, and the two time to find each other.
load_all() {
    echo "load ipctest windower"
    [ $send -eq 0 ] || echo "load send windower"
    login "$1"
    echo "run 4"
}

{
    load_all Tester
    echo "command //ipctest bytes"
    echo "command //ipctest empty"
    echo "command //ipctest number"
    if [ $send -eq 1 ]; then
        echo "command //send Second /echo one name"
        echo "command //send second //ipctest number"
        echo "command //send Tester /echo own name"
        echo "command //send Nobody /echo nobody"
        echo "command //send @all /echo all"
        echo "command //send @others /echo others"
        echo "command //send @war /echo job"
        echo "command //send @whm /echo another job"
        echo "command //send @zone /echo zone"
        echo "command //send Second /ma \"Cure IV\" <t>"
    fi
    echo "run 3"
} > "$data/first.txt"
{
    load_all Second
    echo "run 4"
} > "$data/second.txt"

game_run() {
    FFXI_ADDONS_LUA="$root/host/addons/lua" "$host64" --game "$game" \
        --data-dir "$data" --addon-harness "$data/$1.txt" \
        > "$data/$1.raw" 2>&1 || true
}
game_run second &
game_run first
wait

out="$data/out.txt"
for g in first second; do
    echo "--- $g"
    grep -E '^\[chat |^\[game\]|error' "$data/$g.raw" |
        grep -v 'patch.ver' || true
done > "$out"
if [ $send -eq 0 ] && [ "$update" -eq 0 ]; then
    echo "ipc_test: no send addon in $WINDOWER, so only ipctest ran"
    grep -E '^---|ipc: ' "$out" > "$out.part" && mv "$out.part" "$out"
    here="$data"
    sed -e '/^\[chat 1\] ipc: 42 (send)$/d' "$root/tests/addons/ipc_test.expected" |
        grep -E '^---|ipc: ' > "$data/ipc_test.expected"
fi
compare ipc_test "$out"
