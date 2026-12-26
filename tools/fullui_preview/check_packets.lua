-- check_packets.lua (packets lane): the one sender (xi_ui_send), warps (xi_warp), the Auction House (xi_auc_send) and
-- merits / job points (xi_merits) on packets built to LandSandBoat's and atom0s' layouts, with no game.
-- Usage: luajit tools/fullui_preview/check_packets.lua   (from the repo root)
package.path = 'kraken-ui/ashita/addons/libs/?.lua;' .. package.path;
local fails, n = 0, 0;
local function check(c, what) n = n + 1; if (not c) then fails = fails + 1; print('FAIL ' .. what); else print('ok   ' .. what); end end
local function hex(s) return (s:gsub('.', function (c) return string.format('%02X', c:byte()); end)); end

-- the game: a packet manager that records
local SENT = {};
local clock = 100;
xi = { clock = function () return clock; end };
local INJ = {};   -- (warps guard) incoming packets injected to our own client
AshitaCore = { GetPacketManager = function () return { AddOutgoingPacket = function (_, id, bytes)
    local t = {}; for i = 1, #bytes do t[i] = string.char(bytes[i]); end
    SENT[#SENT + 1] = { id = id, data = table.concat(t) };
end, AddIncomingPacket = function (_, id, bytes)
    local t = {}; for i = 1, #bytes do t[i] = string.char(bytes[i]); end
    INJ[#INJ + 1] = { id = id, data = table.concat(t) };
end }; end };
package.loaded['xi_ui_game'] = { now = function () return clock; end, key_items = function () return {}; end, entity = function () return nil; end };

local S = require('xi_ui_send');
local function le(v, k) return S.le(v, k); end
local function pkt(id, body) local size = math.ceil((#body + 4) / 4) * 4; body = body .. string.rep('\0', size - 4 - #body); return le(id + (size / 4) * 512, 2) .. '\0\0' .. body; end

-------------------------------------------------------------------------------- the sender
check(S.send('warp', 0x04E, string.rep('\0', 0x38)) == false, 'a lane may not send another lane\'s packet');
check(S.send('warp', 0x05B, string.rep('\0', 4)) == false, 'a wrong size is refused');
check(#SENT == 0, 'nothing went out for refused sends');
check(S.send('merits', 0x0BE, '\1\1\0\0\0\0\0\0') == false, 'merit change-mode (kind 1) is refused');
check(S.send('merits', 0x0BE, '\3\1\32\0\0\0\0\0') == true, 'merit edit (kind 3) goes');
check(#SENT == 1 and hex(SENT[1].data) == 'BE060000' .. '03012000' .. '00000000', '0x0BE header: id 0x0BE, size 0x0C -> ' .. hex(SENT[1].data));
check(S.send('merits', 0x0BE, '\3\1\32\0\0\0\0\0') == false, 'a second merit send inside 2 s is the burst limit');
clock = clock + 3;
S.off = true;
check(S.send('merits', 0x0BE, '\3\1\32\0\0\0\0\0') == false, 'S.off stops everything');
S.off = false;
SENT = {};

-------------------------------------------------------------------------------- warps
local W = require('xi_warp');
-- (r17n, Onzozo: "let's not worry about the teleports") warps are OFF by default: W.OFF and the warp lane refuse; the
-- saved switch /fullui warps on (Float.cfg.warps) turns both on. The warp checks below run with it on.
check(W.OFF == true, 'warps off by default (xi_warp W.OFF)');
check(S.lanes_off and S.lanes_off.warp == true, 'warps off by default (the warp lane refuses)');
do local ok, why = S.send('warp', 0x05B, string.rep('\0', 0x14 - 4)); check(not ok and why == 'lane off', 'a warp packet with warps off: refused (' .. tostring(why) .. ')'); end
local Fl = package.loaded['xi_ui_float'] or { cfg = {} };   -- (the saved switch lives in Float.cfg: a stand-in here)
package.loaded['xi_ui_float'] = Fl;
Fl.cfg = Fl.cfg or {};
local Pk = require('xi_ui_packets');
Fl.cfg.warps = nil; Pk.warps_sync();
check(W.OFF == true and S.lanes_off.warp == true, 'no saved switch: still off');
Fl.cfg.warps = true; Pk.warps_sync();
check(W.OFF == false and S.lanes_off.warp == false, '/fullui warps on: on (the guard is in)');
W.sim = { names = { [303] = 'Home Point #3', [77] = 'Survival Guide' }, me = 1024, ki = {} };
-- a home point menu in Ru'Lude Gardens (zone 243), standing at Ru'Lude Gardens #3 (npc 303, index 31)
local params = {};
for i = 1, 32 do params[i] = 0; end
local function setbit(x) local b = math.floor(x / 8) + 1; params[b] = params[b] + 2 ^ (x % 8); end
setbit(32 + 31);   -- here
setbit(32 + 37);   -- Port Jeuno #1 (index 37)
setbit(32 + 65);   -- Aht Urhgan Whitegate #1 (expac 3)
setbit(24 * 8 + 3) -- has Treasures of Aht Urhgan
local function bytes(t) local s = {}; for i = 1, #t do s[i] = string.char(t[i]); end return table.concat(s); end
local p = params;
-- gil 50,000 at byte 20 (i32)
local g = le(50000, 4); for i = 1, 4 do p[20 + i] = g:byte(i); end
local ev = le(0x01000123, 4) .. bytes(p) .. le(303, 2) .. le(243, 2) .. le(8701, 2) .. le(8, 2) .. le(243, 2) .. '\0\0';
W.on_packet('in', 0x034, pkt(0x034, ev));
local e = W.event();
check(e and e.kind == 'home' and e.menu == 8701 and e.zone == 243, 'a Home Point 0x034 opens a home menu');
local list, err, purse = W.places();
check(err == nil and purse and purse.gil == 50000, 'the menu\'s gil reads 50,000 (' .. tostring(purse and purse.gil) .. ')');
local names = {};
for _, r in ipairs(list) do names[#names + 1] = r.name .. (r.why and ('(' .. r.why .. ')') or ''); end
check(#list == 3, 'three unlocked destinations: ' .. table.concat(names, ', '));
check(list[1].why == nil and list[#list].why ~= nil, 'usable rows first, this area last (' .. tostring(list[#list].why) .. ')');
local pj = nil; for _, r in ipairs(list) do if (r.d.index == 37) then pj = r; end end
check(pj and pj.why == nil and pj.cost == 'Up to 1,000 gil', 'Port Jeuno #1 is usable, cost shown');
-- the sequence
check(W.go(pj) == true, 'go starts');
for _ = 1, 30 do clock = clock + 0.25; W.tick(); end
check(#SENT == 3 and SENT[3].id == 0x114, 'three steps out, then it waits for the server\'s 0x05C (' .. #SENT .. ')');
check(hex(SENT[1].data) == '16040000' .. '0004' .. '0000', '0x016 = our index 1024: ' .. hex(SENT[1].data));
local want2 = '5B0A0000' .. '23010001' .. '08000000' .. '2F01' .. '0100' .. 'F300' .. 'FD21';
check(hex(SENT[2].data) == want2, '0x05B page 8, mode 1: ' .. hex(SENT[2].data));
W.on_packet('in', 0x05C, pkt(0x05C, string.rep('\0', 0x20)));
for _ = 1, 10 do clock = clock + 0.25; W.tick(); end
check(#SENT == 5, 'the last two steps after the reply (' .. #SENT .. ')');
check(hex(SENT[4].data) == '5B0A0000' .. '23010001' .. '02002500' .. '2F01' .. '0100' .. 'F300' .. 'FD21', '0x05B destination 37, mode 1: ' .. hex(SENT[4].data));
check(hex(SENT[5].data) == '5B0A0000' .. '23010001' .. '02002500' .. '2F01' .. '0000' .. 'F300' .. 'FD21', '0x05B warp, mode 0: ' .. hex(SENT[5].data));
W.on_packet('in', 0x00B, pkt(0x00B, string.rep('\0', 0x20)));
check(W.state.done and W.event() == nil, 'the zone change ends it: arrived');
check(#INJ == 0, 'a warp that arrives injects nothing to the client');

-------------------------------------------------------------------------------- (warps guard) a warp stopped half way
local CANCEL = '5B0A0000' .. '23010001' .. '00000040' .. '2F01' .. '0000' .. 'F300' .. 'FD21';
local REL = '52040000' .. '00000000' .. '|' .. '52040000' .. '01000000' .. '|' .. '52040000' .. '02FD2100' .. '|' .. '52040000' .. '01000000';
local function injected() local t = {}; for _, x in ipairs(INJ) do t[#t + 1] = hex(x.data); end return table.concat(t, '|'); end
local function open_home()
    clock = clock + 10;
    W.on_packet('in', 0x034, pkt(0x034, le(0x01000123, 4) .. bytes(params) .. le(303, 2) .. le(243, 2) .. le(8701, 2) .. le(8, 2) .. le(243, 2) .. '\0\0'));
    local l = W.places(); local r = nil; for _, x in ipairs(l) do if (x.d.index == 37) then r = x; end end
    SENT, INJ = {}, {};
    return r;
end
-- 1. the server never answers the map request: its event has our page-8 update; cancel it, free the client
check(W.go(open_home()) == true, 'guard: go');
for _ = 1, 8 do clock = clock + 0.25; W.tick(); end
check(#SENT == 3, 'guard: three steps out, waiting for 0x05C');
for _ = 1, 30 do clock = clock + 0.25; W.tick(); end
check(#SENT == 4 and hex(SENT[4].data) == CANCEL, 'timeout: the game\'s own cancel (EndPara 0x40000000, mode 0): ' .. hex(SENT[4] and SENT[4].data or ''));
check(injected() == REL, 'timeout: the client freed (0x052 mode 0, 1, 2|menu<<8, 1): ' .. injected());
check(W.state.failed and W.state.released and W.state.cancel_sent and W.state.msg == 'The game did not answer', 'timeout: failed, cancelled, released (' .. tostring(W.state.msg) .. ')');
for _ = 1, 20 do clock = clock + 0.25; W.tick(); end
check(#SENT == 4 and #INJ == 4, 'timeout: once, nothing more after');
-- by hand: Release frees the client again, no second cancel
check(W.release() == true and #SENT == 4 and #INJ == 8, 'Release by hand: the client again, no second cancel');
-- 2. Stop after the page-8 update: the same reset
check(W.go(open_home()) == true, 'guard: go again');
for _ = 1, 5 do clock = clock + 0.25; W.tick(); end
check(#SENT == 2 and SENT[2].id == 0x05B, 'guard: the page update is out');
W.cancel();
check(#SENT == 3 and hex(SENT[3].data) == CANCEL and injected() == REL, 'Stop mid-warp: cancel + release');
-- 3. Stop before any update reached the server: nothing to undo
check(W.go(open_home()) == true, 'guard: go a third time');
clock = clock + 0.45; W.tick();
check(#SENT == 1 and SENT[1].id == 0x016, 'guard: only the update request is out');
W.cancel();
check(#SENT == 1 and #INJ == 0 and W.state.failed, 'Stop before any 0x05B: nothing sent, nothing injected');
-- 4. the player pokes something mid-warp (as Superwarp: reset)
check(W.go(open_home()) == true, 'guard: go a fourth time');
for _ = 1, 5 do clock = clock + 0.25; W.tick(); end
W.on_packet('out', 0x01A, pkt(0x01A, string.rep('\0', 0x0C)), false);
check(#SENT == 3 and hex(SENT[3].data) == CANCEL and injected() == REL and W.state.failed, 'the player acting mid-warp: cancel + release');
-- 5. the last step went out but no zone change: the server ended its event, so only the client is freed
check(W.go(open_home()) == true, 'guard: go a fifth time');
for _ = 1, 8 do clock = clock + 0.25; W.tick(); end
W.on_packet('in', 0x05C, pkt(0x05C, string.rep('\0', 0x20)));
for _ = 1, 6 do clock = clock + 0.25; W.tick(); end
check(#SENT == 5 and W.state.final, 'guard: the last step is out');
for _ = 1, 60 do clock = clock + 0.25; W.tick(); end
check(#SENT == 5 and injected() == REL and W.state.failed, 'no zone after the last step: no cancel, the client freed');
-- 6. a cancel the shared gap refuses is tried again
check(W.go(open_home()) == true, 'guard: go a sixth time');
for _ = 1, 5 do clock = clock + 0.25; W.tick(); end
S.last = { lane = 'auction', id = 0x04E, at = clock, ok = true };   -- (another lane's packet just now)
W.cancel();
check(#SENT == 2, 'a cancel inside the shared gap is refused at first');
for _ = 1, 4 do clock = clock + 0.25; W.tick(); end
check(#SENT == 3 and hex(SENT[3].data) == CANCEL, 'then sent on the next try');
check(injected() == REL, 'the gap retry: the client freed only after the cancel went (' .. injected() .. ')');
-- (r17l review) 7. packets off mid-warp: the cancel cannot go, so the client is NOT freed (the server still holds the
-- event); the game's own menu stays open for the player to back out of, and the Travel row says so
check(W.go(open_home()) == true, 'r17l: go a seventh time');
for _ = 1, 5 do clock = clock + 0.25; W.tick(); end
check(#SENT == 2, 'r17l: the page update is out');
S.off = true;
W.cancel();
for _ = 1, 20 do clock = clock + 0.25; W.tick(); end
check(#SENT == 2 and #INJ == 0, 'packets off mid-warp: no cancel, and the client is not freed alone (' .. #SENT .. ', ' .. #INJ .. ')');
check(W.state.failed and not W.state.released and W.state.msg:find('back out', 1, true) ~= nil, 'packets off: the row says back out of the game\'s menu (' .. tostring(W.state.msg) .. ')');
local okR, whyR = W.release();
check(okR == false and #INJ == 0 and tostring(whyR):find('back out', 1, true) ~= nil, 'Release by hand with packets off: refused, nothing injected');
S.off = false;
check(W.release() == true and #SENT == 3 and hex(SENT[3].data) == CANCEL and injected() == REL, 'packets on again, Release: cancel, then the client');
-- 8. Full UI off / the addon reloaded mid-warp (fullui.lua disable -> W.stop_all)
check(W.go(open_home()) == true, 'r17l: go an eighth time');
for _ = 1, 5 do clock = clock + 0.25; W.tick(); end
check(W.stop_all('Full UI off') == true and #SENT == 3 and hex(SENT[3].data) == CANCEL and injected() == REL, 'Full UI off mid-warp: cancel + release at once');
check(W.stop_all('Full UI off') == false and #SENT == 3 and #INJ == 4, 'stop_all twice: nothing more');
check(W.go(open_home()) == true, 'r17l: go a ninth time');
clock = clock + 0.45; W.tick();
check(W.stop_all('Full UI off') == true and #SENT == 1 and #INJ == 0 and W.state.failed, 'Full UI off before any 0x05B: nothing to undo');
-- 9. a zone change before the last step (the server moved us: its event is gone): ends it, sends nothing more
check(W.go(open_home()) == true, 'r17l: go a tenth time');
for _ = 1, 5 do clock = clock + 0.25; W.tick(); end
W.on_packet('in', 0x00B, pkt(0x00B, string.rep('\0', 0x20)));
for _ = 1, 40 do clock = clock + 0.25; W.tick(); end
check(#SENT == 2 and #INJ == 0 and W.state.failed, 'a zone mid-way: ended, nothing more sent or injected');
-- 10. a warp is one sequence per confirmed tap: a second go while one runs is refused, no step is ever re-sent
check(W.go(open_home()) == true, 'r17l: go an eleventh time');
local again, whyA = W.go(W.places()[1]);
check(again == false and whyA == 'A warp is already going', 'a second tap while a warp runs: refused');
for _ = 1, 8 do clock = clock + 0.25; W.tick(); end
W.on_packet('in', 0x05C, pkt(0x05C, string.rep('\0', 0x20)));
for _ = 1, 10 do clock = clock + 0.25; W.tick(); end
local ids = {}; for _, x in ipairs(SENT) do ids[#ids + 1] = ('%03X'):format(x.id); end
check(table.concat(ids, ' ') == '016 05B 114 05B 05B', 'one sequence, each step once: ' .. table.concat(ids, ' '));
W.on_packet('in', 0x00B, pkt(0x00B, string.rep('\0', 0x20)));
-- packets off: the release still frees the client (nothing reaches the server)
S.off = true;
check(S.release('warp', 0x052, le(0, 4)) == true, 'packets off: a release to our own client still goes');
check(S.release('warp', 0x052, le(3, 4)) == false and S.release('auction', 0x052, le(0, 4)) == false, 'release: only 0x052 modes 0-2, only the warp lane');
S.off = false;
W.on_packet('in', 0x00B, pkt(0x00B, string.rep('\0', 0x20)));
clock = clock + 5;

-- a menu we stand at that reads locked: nothing offered
SENT = {};
clock = clock + 10;
for i = 1, 32 do params[i] = 0; end
setbit(32 + 37);
ev = le(0x01000123, 4) .. bytes(params) .. le(303, 2) .. le(243, 2) .. le(8701, 2) .. le(8, 2) .. le(243, 2) .. '\0\0';
W.on_packet('in', 0x034, pkt(0x034, ev));
list, err = W.places();
check(#list == 0 and err and err:find('did not read'), 'where we stand reads locked: the list is not trusted');

-- the player's own choice closes it; an NPC with the wrong name opens nothing
W.on_packet('out', 0x05B, pkt(0x05B, le(1, 4) .. le(0, 4) .. le(303, 2) .. le(0, 2) .. le(243, 2) .. le(8701, 2)), false);
check(W.event() == nil, 'the game ending the menu closes ours');
W.sim.names[303] = 'Moogle';
W.on_packet('in', 0x034, pkt(0x034, ev));
check(W.event() == nil, 'an NPC not named Home Point opens nothing');

-- survival guide, Thrifty Transit
W.sim.names[77] = 'Survival Guide';
for i = 1, 32 do params[i] = 0; end
setbit(96 + 27);  -- Ru'Lude Gardens (offset 27)
setbit(96 + 1);   -- Valkurm Dunes (offset 1)
g = le(300, 4); for i = 1, 4 do params[8 + i] = g:byte(i); end
ev = le(0x01000077, 4) .. bytes(params) .. le(77, 2) .. le(243, 2) .. le(8501, 2) .. le(8, 2) .. le(243, 2) .. '\0\0';
W.on_packet('in', 0x034, pkt(0x034, ev));
list, err = W.places();
local vd = nil; for _, r in ipairs(list) do if (r.d.zone == 103) then vd = r; end end
check(vd and vd.why == nil and vd.cost == 'Free (Thrifty Transit)', 'guide with Thrifty Transit: free even with 300 gil');
ev = le(0x01000077, 4) .. bytes(params) .. le(77, 2) .. le(243, 2) .. le(8500, 2) .. le(8, 2) .. le(243, 2) .. '\0\0';
W.on_packet('in', 0x034, pkt(0x034, ev));
list = W.places();
vd = nil; for _, r in ipairs(list) do if (r.d.zone == 103) then vd = r; end end
check(vd and vd.why == 'Not enough gil', 'guide without it: 1,000 gil, 300 is not enough');

-------------------------------------------------------------------------------- the Auction House
SENT = {};
clock = clock + 10;
local A = require('xi_auc_send');
local E = require('xi_ui_econ');
E.reset();
local ok, why = A.bid(E, 4096, false, 2000);
check(ok == false and why:find('counter'), 'no bid before the game opened the AH (' .. tostring(why) .. ')');
-- the game's own WorkCheck (not ours), then its window in front
A.on_packet('out', 0x04E, pkt(0x04E, '\10\255\0\0' .. string.rep('\0', 52)), false);
A.seen(clock);
ok, why = A.bid(E, 4096, false, 2000);
check(ok == true and #SENT == 1, 'a bid at the counter goes (' .. tostring(why) .. ')');
local b = SENT[1] and SENT[1].data or '';
check(#b == 0x3C and hex(b:sub(1, 20)) == '4E1E0000' .. '0E000000' .. 'D0070000' .. '0010' .. '0000' .. '00000000', '0x04E Bid: stack, 2,000 gil, Fire Crystal: ' .. hex(b:sub(1, 20)));
check(b:sub(21) == string.rep('\0', 40), 'the parcel is zero');
ok, why = A.bid(E, 4096, false, 2000);
check(ok == false, 'a second bid while the first waits is refused (' .. tostring(why) .. ')');
A.on_packet('in', 0x04C, pkt(0x04C, '\14\0\1\0' .. string.rep('\0', 52)));
check(A.result.bid.code == 1, 'the answer: bought');
clock = clock + 3;
A.seen(clock - 2);
ok, why = A.bid(E, 4096, true, 100);
check(ok == false and why:find('not open'), 'the AH window gone: no bid (' .. tostring(why) .. ')');
-- a sale: ask the fee, then put it up in the next free slot
A.seen(clock);
E.auc.sales[0] = { id = 640 };
SENT = {};
ok, why = A.ask(E, 5, 12345, true, 9000);
check(ok == true and #SENT == 1, 'ask the fee (' .. tostring(why) .. ')');
check(hex(SENT[1].data:sub(5, 20)) == '04000000' .. '28230000' .. '0500' .. '3930' .. '01000000', '0x04E AskCommit: 9,000 gil, slot 5, item 12345, single: ' .. hex(SENT[1].data:sub(5, 20)));
ok, why = A.sell(E);
check(ok == false and why:find('fee'), 'no sale before the fee comes back');
-- (AH fix) an AskCommit answer for another slot or item (the game's own window) is not ours (Windower AuctionHelper's check)
A.on_packet('in', 0x04C, pkt(0x04C, '\4\0\1\2' .. le(999, 4) .. le(6, 2) .. le(12345, 2) .. le(1, 4) .. string.rep('\0', 40)));
A.on_packet('in', 0x04C, pkt(0x04C, '\4\0\1\2' .. le(999, 4) .. le(5, 2) .. le(12346, 2) .. le(1, 4) .. string.rep('\0', 40)));
check(A.quote.fee == nil and A.quote.refused == nil, 'a fee answer for another slot or item is not taken');
A.on_packet('in', 0x04C, pkt(0x04C, '\4\0\1\2' .. le(450, 4) .. le(5, 2) .. le(12345, 2) .. le(1, 4) .. string.rep('\0', 40)));
check(A.quote.fee == 450, 'the fee read: 450');
clock = clock + 2.5;
A.seen(clock);
SENT = {};
ok, why = A.sell(E, function (inv, id) return inv == 5 and id == 12345; end);
check(ok == true and #SENT == 1, 'the sale goes (' .. tostring(why) .. ')');
check(hex(SENT[1].data:sub(5, 20)) == '0B010000' .. '28230000' .. '0500' .. '0000' .. '01000000', '0x04E LotIn: slot 1 (0 is taken), 9,000 gil, inventory 5, single: ' .. hex(SENT[1].data:sub(5, 20)));
A.on_packet('in', 0x00A, pkt(0x00A, string.rep('\0', 16)));
A.seen(clock);
ok = A.bid(E, 4096, true, 100);
check(ok == false, 'a zone ends the counter');

-------------------------------------------------------------------------------- merits and job points
SENT = {};
clock = clock + 10;
local Mr = require('xi_merits');
ok, why = Mr.raise(0x40);
check(ok == false, 'no merit send before the list (' .. tostring(why) .. ')');
-- a full list (Mog House: next above 0): Max HP level 2 next 3; INT level 0 next 3; Fire Magic Potency level 1 next 2
local function merit(idx, nx, cnt) return le(idx, 2) .. string.char(nx, cnt); end
Mr.on_packet('in', 0x08C, pkt(0x08C, le(3, 2) .. '\0\0' .. merit(0x40, 3, 2) .. merit(0x88, 3, 0) .. merit(578, 2, 1)));
Mr.on_packet('in', 0x063, pkt(0x063, le(2, 2) .. '\0\0' .. le(1200, 2) .. le(5, 2) .. string.rep('\0', 4)));
check(Mr.in_mog_house() == true and Mr.points().merits == 5, 'in a Mog House, 5 merit points');
ok, why = Mr.raise(0x88);
check(ok == true and #SENT == 1, 'raise INT goes (' .. tostring(why) .. ')');
check(hex(SENT[1].data) == 'BE060000' .. '03014400' .. '00000000', '0x0BE raise INT: param 0x44 = 0x88 / 2: ' .. hex(SENT[1].data));
-- the server's single answer names INT: checked
Mr.on_packet('in', 0x08C, pkt(0x08C, le(1, 2) .. '\0\0' .. merit(0x88, 3, 1)));
check(Mr.verified and not Mr.broken, 'the answer names INT: the encoding is confirmed');
clock = clock + 3;
SENT = {};
ok = Mr.raise(0x40);
-- a wrong answer (as if the server read STR): every later merit send stops
Mr.on_packet('in', 0x08C, pkt(0x08C, le(1, 2) .. '\0\0' .. merit(0x80, 3, 1)));
check(Mr.broken ~= nil, 'a mismatched answer turns merit sends off: ' .. tostring(Mr.broken));
clock = clock + 3;
ok, why = Mr.raise(0x40);
check(ok == false, 'and nothing more goes');
Mr.broken = nil;
ok, why = Mr.raise(578);
check(ok == true, 'Fire Magic Potency (next 2, 5 points) goes');
clock = clock + 3;
Mr.on_packet('in', 0x08C, pkt(0x08C, le(1, 2) .. '\0\0' .. merit(578, 2, 2)));
Mr.on_packet('in', 0x08C, pkt(0x08C, le(2, 2) .. '\0\0' .. merit(0x40, 9, 2) .. merit(0x88, 9, 0)));
Mr.on_packet('in', 0x063, pkt(0x063, le(2, 2) .. '\0\0' .. le(0, 2) .. le(1, 2) .. string.rep('\0', 4)));
ok, why = Mr.raise(0x40);
check(ok == false and why:find('Needs 9'), 'too few points: refused before sending (' .. tostring(why) .. ')');
-- job points: Black Mage (4), Manafont Effect (0)
SENT = {};
Mr.on_packet('in', 0x08D, pkt(0x08D, le(4 * 32 + 0, 2) .. le(1 + 3 * 1024, 2) .. le(4 * 32 + 1, 2) .. le(0, 2)));
local jinfo = le(2, 2) .. '\0\0' .. '\1\0\0\0';
for j = 0, 23 do jinfo = jinfo .. ((j == 4) and (le(100, 2) .. le(30, 2) .. le(450, 2)) or string.rep('\0', 6)); end
Mr.on_packet('in', 0x063, pkt(0x063, le(5, 2) .. jinfo:sub(3)));
check(Mr.jp_info(4) and Mr.jp_info(4).jp == 30, 'Black Mage: 30 job points to spend');
check(Mr.JP_OFF == false, 'job point spends on (index = job << 5 | point, LSB job_points.h and fields.lua agree)');
ok, why = Mr.spend_jp(4, 0);
check(ok == true and #SENT == 1 and hex(SENT[1].data) == 'BF040000' .. '8000' .. '0000', '0x0BF Manafont Effect: index 128: ' .. hex(SENT[1] and SENT[1].data or ''));
clock = clock + 3;
ok, why = Mr.spend_jp(4, 1);
check(ok == false and why:find('cap'), 'a point at its cap is refused (' .. tostring(why) .. ')');
Mr.on_packet('in', 0x00A, pkt(0x00A, string.rep('\0', 16)));
check(Mr.in_mog_house() == false, 'a zone forgets the Mog House');

-- the Travel page's warp section and the AH panel load and draw nothing broken without a game (smoke)
check(pcall(require, 'xi_ui_packets'), 'xi_ui_packets loads');

print(('check_packets: %d checks, %d failed'):format(n, fails));
os.exit(fails == 0 and 0 or 1);
