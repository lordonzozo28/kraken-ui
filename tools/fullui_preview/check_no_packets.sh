#!/bin/bash
# check_no_packets.sh - (r17h; r17k one sender) Full UI sends packets only where Onzozo approved, through ONE call site:
#   the one sender xi_ui_send.lua's S.send (marked "fullui-packet-ok: xi_ui_send lanes"), whose lanes may send only:
#   warp 0x016 0x05B 0x114, auction 0x04E (bid, ask fee, sell), merits 0x0BE 0x0BF 0x0C0, items 0x028 0x029 0x03A,
#   buffs 0x0F1, treasure 0x041 0x042, roe 0x10C 0x10D (S.LANES pinned below, sizes included).
# Fails (exit 1) on any other outgoing-packet call in the Full UI tree, on a second call in xi_ui_send.lua, or when the
# lane table, the auction commands or the shared gap change. Reading incoming packets is fine.
#   bash tools/fullui_preview/check_no_packets.sh [stage dir]
cd "$(dirname "$0")/../.." || exit 1
STAGE=${1:-kraken-ui/ashita}
PAT='AddOutgoingPacket|GetPacketManager|QueuePacket|packets[.:%]+inject|xi[.]packets|inject_packet|packet_inject|send_packet|SendPacket'
SEND="$STAGE/addons/libs/xi_ui_send.lua"
SMARK='-- fullui-packet-ok: xi_ui_send lanes'
fail=0
[ -f "$SEND" ] || { echo "check_no_packets: FAIL - no $SEND"; exit 1; }
hits=$(grep -rnE "$PAT" "$STAGE/addons/fullui" "$STAGE/addons/libs" 2>/dev/null)
send_hits=$(printf '%s\n' "$hits" | grep -F "$SEND:")
bad=$(printf '%s\n' "$hits" | grep -v '^$' | grep -vF "$SEND:")
if [ -n "$bad" ]; then echo "check_no_packets: FAIL - an outgoing-packet call outside the one sender xi_ui_send.lua:"; echo "$bad"; fail=1; fi
RMARK='-- fullui-packet-ok: xi_ui_send release (incoming)'
sn=$(printf '%s\n' "$send_hits" | grep -c .)
sok=$(printf '%s\n' "$send_hits" | grep -cF -- "$SMARK")
rok=$(printf '%s\n' "$send_hits" | grep -cF -- "$RMARK")
if [ "$sn" -ne 2 ] || [ "$sok" -ne 1 ] || [ "$rok" -ne 1 ]; then echo "check_no_packets: FAIL - xi_ui_send.lua must have exactly one marked send and one marked incoming release ($sn calls, $sok send, $rok release)"; fail=1; fi
awk '/^function S.release\(/,/^end/' "$SEND" | grep -qF -- "$RMARK" || { echo "check_no_packets: FAIL - the marked release is not in S.release"; fail=1; }
awk '/^function S.release\(/,/^end/' "$SEND" | grep -q 'AddIncomingPacket' || { echo "check_no_packets: FAIL - S.release must inject incoming only"; fail=1; }
inl=$(awk '/^S.IN = \{/,/^\};/' "$SEND" | sed 's/--.*//' | tr -d ' ')
if [ "$inl" != 'S.IN={
warp={[0x052]=0x08},
};' ]; then echo "check_no_packets: FAIL - the incoming release table changed:"; echo "$inl"; fail=1; fi
awk '/^function S.send\(/,/^end/' "$SEND" | grep -qF -- "$SMARK" || { echo "check_no_packets: FAIL - the marked send is not in S.send"; fail=1; }
lanes=$(awk '/^S.LANES = \{/,/^\};/' "$SEND" | sed 's/--.*//' | tr -d ' ')
want='S.LANES={
warp={[0x016]=0x08,[0x05B]=0x14,[0x114]=0x04},
auction={[0x04E]=0x3C},
merits={[0x0BE]=0x0C,[0x0BF]=0x08,[0x0C0]=0x04},
items={[0x028]=0x0C,[0x029]=0x0C,[0x03A]=0x08},
buffs={[0x0F1]=0x08},
treasure={[0x041]=0x08,[0x042]=0x08},
roe={[0x10C]=0x08,[0x10D]=0x08},
};'
if [ "$lanes" != "$want" ]; then echo "check_no_packets: FAIL - xi_ui_send.lua's lanes changed:"; echo "$lanes"; fail=1; fi
auc=$(grep -E '^S.AUC_OK = ' "$SEND" | tr -d ' ')
if [ "$auc" != 'S.AUC_OK={[0x04]=true,[0x0B]=true,[0x0E]=true};' ]; then echo "check_no_packets: FAIL - auction commands changed: $auc"; fail=1; fi
gap=$(grep -E '^S.GAP = ' "$SEND" | sed 's/--.*//' | tr -d ' ')
if [ "$gap" != 'S.GAP=0.5;' ]; then echo "check_no_packets: FAIL - the shared gap changed: $gap"; fail=1; fi
# the callers name their lane: the Items, buff-cancel and treasure modules go through the sender's byte entry
grep -qF "send_bytes('items', bytes)" "$STAGE/addons/libs/xi_ui_itempkt.lua" || { echo "check_no_packets: FAIL - IP.send is not the items lane"; fail=1; }
grep -qF "send_bytes('buffs', bytes)" "$STAGE/addons/libs/xi_ui_buffcancel.lua" || { echo "check_no_packets: FAIL - BC.send is not the buffs lane"; fail=1; }
grep -qF "send_bytes('treasure', bytes)" "$STAGE/addons/libs/xi_pg_treasure.lua" || { echo "check_no_packets: FAIL - P.send is not the treasure lane"; fail=1; }
grep -qF "S_.send('roe', " "$STAGE/addons/libs/xi_ui_roelive.lua" || { echo "check_no_packets: FAIL - RoE Set / Remove is not the roe lane"; fail=1; }
[ $fail -eq 0 ] || exit 1
echo "check_no_packets: ok (1 call site: xi_ui_send.lua S.send; lanes warp 0x016/0x05B/0x114, auction 0x04E (bid, ask fee, sell), merits 0x0BE/0x0BF/0x0C0, items 0x028/0x029/0x03A, buffs 0x0F1, treasure 0x041/0x042, roe 0x10C/0x10D (Set / Remove); shared gap 0.5 s; incoming release 0x052 only, for a stopped warp; nothing else sends)"
