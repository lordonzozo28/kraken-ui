-- check_itempkt.lua (r17j-items): headless checks of xi_ui_itempkt (the Items page's Drop / Move / Sort packets) over
-- the preview's made-up game (mock.lua). Run from the repo root:
--   build/luajit tools/fullui_preview/check_itempkt.lua
-- Each refusal (the slot changed, fewer than asked, worn, locked, a bag out of reach, a full or wrong destination, a
-- linkshell, nothing to stack), the exact bytes against the layouts (Windower fields.lua / LandSandBoat c2s), one
-- packet a tap, the 0.5 s gap (ours and the treasure page's), nothing sent zoning / in an event / knocked out /
-- before the inventory settled / while one is in flight, and "Drop did not go through" after 3 s with no change.
package.path = 'kraken-ui/ashita/addons/libs/?.lua;tools/fullui_preview/?.lua;' .. package.path;
local zero = setmetatable({}, { __index = function () return 0; end });
local K = setmetatable({ C = zero, T = zero, R = zero, compact = true, frame_no = 1 }, { __index = function () return function () return nil; end end });
K.rgba = function () return 0; end
package.loaded['xi_ui_ios'] = K;
package.loaded['imgui'] = {};
local M = require('mock');
M.stacks = { [4096] = 99, [4112] = 12 };   -- (resources are cached: set before the first read)
M.rflags[4155] = 0x0100;   -- Remedy (inventory slot 15) made a linkshell-type item for the refusal (resources are cached)
local REG = { cmds = {} };
local core = M.core(REG);
local pkts = {};
local PM = { AddOutgoingPacket = function (_, id, b) local c = {}; for i, v in ipairs(b) do c[i] = v; end pkts[#pkts + 1] = { id = id, b = c }; end };
AshitaCore = setmetatable({ GetPacketManager = function () return PM; end }, { __index = core });
local G = require('xi_ui_game');
local clock = 1000;
G.now = function () return clock; end
local status = 0;
G.my_status = function () return status; end
local IP = require('xi_ui_itempkt');
local Grp = require('xi_ui_group');

local bad, checks = 0, 0;
local function ok(c, what) checks = checks + 1; if (not c) then bad = bad + 1; print('FAIL ' .. what); end end
local function bytes_are(b, want) if (#b ~= #want) then return false; end for i = 1, #want do if (b[i] ~= want[i]) then return false; end end return true; end
local function hex(b) local t = {}; for i, v in ipairs(b or {}) do t[i] = ('%02X'):format(v); end return table.concat(t, ' '); end
local function row(bag, slot)
    G.bags_invalidate();
    for _, e in ipairs(G.bag_items(bag)) do if (e.slot == slot) then return e; end end
    return nil;
end
local function step(dt) clock = clock + (dt or 0); IP.tick(clock); end
local function reset() IP.pending, IP.notice, IP.last_at, IP.sort_at = nil, nil, nil, {}; Grp.last_packet = nil; step(1); end

-------------------------------------------------------------------------------- the bytes (pure)
-- 0x028: Count u32 @04, Bag @08, Index @09, junk u16 @0A; header id 0x28, size 3 words (byte 1 = 3 << 1)
ok(bytes_are(IP.packet('drop', 3, 0, 7), { 0x28, 0x06, 0, 0, 3, 0, 0, 0, 0, 7, 0, 0 }), 'drop bytes: ' .. hex(IP.packet('drop', 3, 0, 7)));
ok(bytes_are(IP.packet('drop', 0x01020304, 5, 80), { 0x28, 0x06, 0, 0, 4, 3, 2, 1, 5, 80, 0, 0 }), 'drop count is little-endian u32 @04');
-- 0x029: Count u32 @04, Bag @08, Target Bag @09, Current Index @0A, Target Index @0B (0x52: to a free slot)
ok(bytes_are(IP.packet('move', 12, 0, 5, 1, 0x52), { 0x29, 0x06, 0, 0, 12, 0, 0, 0, 0, 5, 1, 0x52 }), 'move bytes: ' .. hex(IP.packet('move', 12, 0, 5, 1, 0x52)));
-- 0x03A: Bag @04 (LandSandBoat: u32 Category), the rest 0; 8 bytes (byte 1 = 2 << 1)
ok(bytes_are(IP.packet('sort', 6), { 0x3A, 0x04, 0, 0, 6, 0, 0, 0 }), 'sort bytes: ' .. hex(IP.packet('sort', 6)));
-- the header's size bits say the length (as the host's packet_bytes keeps them)
for _, k in ipairs({ { 'drop', IP.packet('drop', 1, 0, 1) }, { 'move', IP.packet('move', 1, 0, 5, 1, 0x52) }, { 'sort', IP.packet('sort', 0) } }) do
    local b = k[2];
    ok(math.floor((b[1] + b[2] * 256) / 512) * 4 == #b, k[1] .. ': the header\'s size is the length');
end
ok(IP.send('drop', IP.packet('sort', 0)) == false and #pkts == 0, 'send refuses bytes whose id is not the kind\'s');
ok(IP.send('lot', { 0x41, 4, 0, 0, 0, 0, 0, 0 }) == false and #pkts == 0, 'send refuses any other kind');

-------------------------------------------------------------------------------- blocked states
IP.ready_since, IP.seen, IP.last_zone = nil, false, nil;
step(0);
ok(IP.blocked() == nil, 'loaded in a zone with the inventory: settled at once');
M.login_status = 1; step(0.1);
local echo = row(0, 3);   -- Echo Drops x3
ok(echo and echo.id == 4151 and echo.count == 3, 'fixture: Echo Drops x3 in inventory slot 3');
ok(IP.blocked() == 'Not while zoning' and not IP.drop(echo) and #pkts == 0, 'zoning: nothing sent');
M.login_status = nil; step(0.1);
ok(IP.blocked() == 'The inventory is still loading' and not IP.drop(echo) and #pkts == 0, 'just zoned in: nothing sent until it settles');
step(IP.SETTLE + 0.1);
ok(IP.blocked() == nil, 'settled after ' .. IP.SETTLE .. ' s');
M.members[0].zone = 230; step(0.1);
ok(IP.blocked() ~= nil and not IP.sort(0), 'a new zone: unsettled again');
step(IP.SETTLE + 0.1);
local saved = M.bag_max[0]; M.bag_max[0] = 0; step(0.1);
ok(IP.blocked() ~= nil and not IP.drop(echo) and #pkts == 0, 'no inventory yet: nothing sent');
M.bag_max[0] = saved; step(0.1); step(IP.SETTLE + 0.1);
status = 4;
ok(IP.blocked() == 'Not during an event' and not IP.drop(echo) and not IP.sort(0) and #pkts == 0, 'an event: nothing sent');
status = 2;
ok(IP.blocked() == 'Not while knocked out' and not IP.move(echo, 5) and #pkts == 0, 'knocked out: nothing sent');
status = 3; ok(not IP.drop(echo) and #pkts == 0, 'KO (3): nothing sent');
status = 0;
ok(IP.blocked() == nil, 'idle: free');

-------------------------------------------------------------------------------- Drop: refusals
reset();
local function refused(f, what, pat)
    local n = #pkts;
    local r, why = f();
    ok(r == false and #pkts == n and (pat == nil or tostring(why):find(pat, 1, true)), what .. ' (' .. tostring(why) .. ')');
end
local coat = row(0, 9);   -- Arch. Coat +3, flags 5 (worn)
refused(function () return IP.drop(coat); end, 'drop: worn (flags 5)', 'Take it off');
local swap = { bag = 0, slot = 3, id = 4116, count = 1, name = 'Hi-Potion' };
refused(function () return IP.drop(swap); end, 'drop: the slot holds another item now', 'moved');
local more = { bag = 0, slot = 3, id = 4151, count = 4, name = 'Echo Drops' };
refused(function () return IP.drop(more); end, 'drop: more than the slot holds', 'fewer');
M.items[0][3][3] = 25; refused(function () return IP.drop(row(0, 3)); end, 'drop: in the bazaar (flags 25)', 'bazaar');
M.items[0][3][3] = 19; refused(function () return IP.drop(row(0, 3)); end, 'drop: linkshell in use (flags 19)', 'linkshell');
M.items[0][3][3] = 0x1B; refused(function () return IP.drop(row(0, 3)); end, 'drop: any other lock flag', 'locked');
M.items[0][3][3] = nil;
refused(function () return IP.drop(row(5, 0)); end, 'drop: from the Satchel (Inventory only, as before)', 'Inventory');
refused(function () return IP.drop({ bag = 0, slot = 0, id = 65535, count = 1 }); end, 'drop: gil');
refused(function () return IP.drop(row(0, 15)); end, 'drop: a linkshell item', 'linkshell');
local w1 = row(8, 1);   -- Nyame Gauntlets in the Wardrobe, worn by the equipment table (flags 0 in the fixture)
refused(function () return IP.move(w1, 0); end, 'move: worn (the equipment table names it)', 'Take it off');
-- Rare / Ex: the game's menu drops them (the server's ITEM_DUMP has no Rare / Ex rule); so do we
local ring = row(0, 18);
ok(ring and ring.rare and ring.ex and IP.can_drop(ring) == true, 'drop: Rare/Ex is droppable, as in the game\'s menu');

-------------------------------------------------------------------------------- Drop: one packet, then the change
reset();
echo = row(0, 3);
ok(IP.drop_question(echo) == 'Drop Echo Drops x3?', 'the question names item and count: ' .. IP.drop_question(echo));
local r1 = IP.drop(echo);
ok(r1 == true and #pkts == 1 and pkts[1].id == 0x28 and bytes_are(pkts[1].b, { 0x28, 0x06, 0, 0, 3, 0, 0, 0, 0, 3, 0, 0 }), 'drop: one 0x028, bytes ' .. hex(pkts[1] and pkts[1].b));
ok(IP.drop(echo) == false and #pkts == 1, 'a second tap while it is in flight: nothing');
clock = clock + 0.6;
ok(IP.sort(0) == false and #pkts == 1, 'nothing else while one is in flight');
-- no change in 3 s: the message and nothing else (no retry)
step(1); step(1); step(1.2);
ok(IP.pending == nil and IP.notice and IP.notice.text == 'Drop did not go through' and IP.notice.ok == false, 'no change in 3 s: "Drop did not go through"');
step(5);
ok(#pkts == 1, 'never retried');
-- the server answers: the slot empties
reset();
echo = row(0, 3);
ok(IP.drop(echo) and #pkts == 2, 'drop again: one more packet');
local keep = M.items[0][3];
M.items[0][3] = { 0, 0 };
step(0.3);
ok(IP.pending == nil and IP.notice and IP.notice.ok and IP.notice.text == 'Dropped Echo Drops x3', 'the slot changed: "Dropped Echo Drops x3"');
M.items[0][3] = keep;

-------------------------------------------------------------------------------- the 0.5 s gap
reset();
IP.last_at = clock - 0.2;
refused(function () return IP.drop(row(0, 3)); end, '0.2 s after our last packet: nothing', 'moment');
IP.last_at = nil;
Grp.last_packet = { kind = 'lot', slot = 0, at = clock - 0.3 };
refused(function () return IP.drop(row(0, 3)); end, '0.3 s after a treasure Lot: nothing', 'moment');
Grp.last_packet.at = clock - 0.6;
local n0 = #pkts;
ok(IP.drop(row(0, 3)) and #pkts == n0 + 1, '0.6 s after: sent');

-------------------------------------------------------------------------------- Move
reset();
local hp = row(0, 1);   -- Hi-Potion x12
refused(function () return IP.move(hp, 8); end, 'move: a potion into a Wardrobe', 'gear only');
refused(function () return IP.move(hp, 1); end, 'move: to the Safe (Mog House access not read)', 'Not a bag');
refused(function () return IP.move(hp, 2); end, 'move: to Storage', 'Not a bag');
refused(function () return IP.move(hp, 4); end, 'move: to the Locker', 'Not a bag');
refused(function () return IP.move(hp, 13); end, 'move: to a Wardrobe the player lacks', 'Not a bag');
refused(function () return IP.move(hp, 0); end, 'move: to its own bag', 'Not a bag');
refused(function () return IP.move({ bag = 1, slot = 0, id = 4112, count = 1 }, 0); end, 'move: from the Safe', 'Only from');
local full = M.items[7]; M.items[7] = {}; for i = 1, 80 do M.items[7][i] = { 4112, 1 }; end
refused(function () return IP.move(hp, 7); end, 'move: to a full Case', 'full');
M.items[7] = full;
local d = IP.dests(hp);
local names = {}; for _, x in ipairs(d) do names[#names + 1] = x.name; end
ok(table.concat(names, ',') == 'Satchel,Sack,Case', 'Hi-Potion can go to: ' .. table.concat(names, ','));
local n1 = #pkts;
ok(IP.move(hp, 5) and #pkts == n1 + 1 and pkts[#pkts].id == 0x29 and bytes_are(pkts[#pkts].b, { 0x29, 0x06, 0, 0, 12, 0, 0, 0, 0, 5, 1, 0x52 }), 'move: one 0x029, bytes ' .. hex(pkts[#pkts].b));
step(3.2);
ok(IP.notice and IP.notice.text == 'Move did not go through' and #pkts == n1 + 1, 'move: no change in 3 s: "Move did not go through"');
reset();
refused(function () return IP.move(row(0, 10), 10); end, 'move: the worn hat (equipment table: head = inventory 10)', 'Take it off');
local mail = row(0, 12);   -- Twilight Mail: gear, not worn
local n2 = #pkts;
ok(IP.move(mail, 10) and #pkts == n2 + 1 and bytes_are(pkts[#pkts].b, { 0x29, 0x06, 0, 0, 1, 0, 0, 0, 0, 10, 12, 0x52 }), 'move: gear into Wardrobe 2, bytes ' .. hex(pkts[#pkts].b));
local k2 = M.items[0][12]; M.items[0][12] = { 0, 0 }; step(0.2);
ok(IP.notice and IP.notice.ok and IP.notice.text == 'Moved Twilight Mail to Wardrobe 2', 'move: the slot changed: ' .. tostring(IP.notice and IP.notice.text));
M.items[0][12] = k2;

-------------------------------------------------------------------------------- Sort
reset();
refused(function () return IP.sort(0); end, 'sort: no part stacks to join', 'Nothing to stack');
refused(function () return IP.sort(1); end, 'sort: the Safe', 'Sort Inventory');
M.items[5][5] = { 4112, 5 };   -- a second part stack of Potion in the Satchel (30 > 12 is not part; add one)
M.items[5][1] = { 4112, 7 };
local n3 = #pkts;
ok(IP.sort(5) and #pkts == n3 + 1 and pkts[#pkts].id == 0x3A and bytes_are(pkts[#pkts].b, { 0x3A, 0x04, 0, 0, 5, 0, 0, 0 }), 'sort: one 0x03A for the Satchel, bytes ' .. hex(pkts[#pkts].b));
M.items[5][1] = { 4112, 12 }; M.items[5][5] = nil; step(0.2);
ok(IP.notice and IP.notice.ok and IP.notice.text == 'Sorted Satchel', 'sort: the bag changed: "Sorted Satchel"');
M.items[5][5] = { 4112, 5 }; M.items[5][1] = { 4112, 7 };
clock = clock + 0.6;
refused(function () return IP.sort(5); end, 'sort: the same bag again within 2 s', 'moment ago');
clock = clock + 2;
local n4 = #pkts;
ok(IP.sort(5) and #pkts == n4 + 1, 'sort: after 2 s, one more');
step(3.5);
ok(IP.notice and IP.notice.text == 'Sort did not go through', 'sort: no change in 3 s: "Sort did not go through"');
M.items[5][1] = { 4112, 30 }; M.items[5][5] = nil;

-------------------------------------------------------------------------------- switched off
reset();
IP.OFF.drop = true;
refused(function () return IP.drop(row(0, 3)); end, 'Drop switched off: nothing, the hint', 'main menu');
IP.OFF.drop = false;

-------------------------------------------------------------------------------- the Items page uses it
local okB, Bags = pcall(require, 'xi_ui_bags');
ok(okB and Bags.IP == IP, 'xi_ui_bags drives Drop / Move / Sort through xi_ui_itempkt' .. (okB and '' or (': ' .. tostring(Bags))));
if (okB) then
    reset();
    Bags.detail_at = clock - 5;
    local ctx = {};
    Bags.detail = row(0, 3);
    local n5 = #pkts;
    Bags.act(ctx, 'drop');
    ok(#pkts == n5 and Bags.confirm ~= nil, 'page: Drop\'s first tap asks, sends nothing');
    Bags.act(ctx, 'drop_yes');
    ok(#pkts == n5 + 1 and pkts[#pkts].id == 0x28, 'page: the second tap sends one Drop');
    Bags.act(ctx, 'drop_yes');
    ok(#pkts == n5 + 1, 'page: a third tap sends nothing');
    reset();
    Bags.detail = row(0, 1); Bags.detail_at = clock - 5;
    Bags.act(ctx, 'move_to:5');
    ok(#pkts == n5 + 1, 'page: a destination without Move tapped first: nothing');
    Bags.act(ctx, 'move');
    ok(#pkts == n5 + 1 and Bags.move_pick ~= nil, 'page: Move shows the bags, sends nothing');
    Bags.act(ctx, 'move_to:5');
    ok(#pkts == n5 + 2 and pkts[#pkts].id == 0x29, 'page: a bag tapped: one Move');
    local src = io.open('kraken-ui/ashita/addons/libs/xi_ui_bags.lua'):read('*a');
    ok(not src:find('Try the new Drop', 1, true) and not src:find('beta_start', 1, true), 'page: the Drop (beta) row is gone');
end

print(('itempkt check: %d checks, %d failed'):format(checks, bad));
os.exit(bad == 0 and 0 or 1);
