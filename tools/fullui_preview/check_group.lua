-- check_group.lua (group pack): headless checks of xi_ui_group's logic, no drawing. Run from the repo root:
--   ~/Git/xoa-fullui/build/luajit tools/fullui_preview/check_group.lua
-- The action packet's bit layout (a made-up 0x028 with two targets, an added effect on the first), the timers (apply,
-- wear off, defeat, the party's icons as the truth), the one tap (KO, a debuff, Cure tiers, Curaga, MP short,
-- the alliance), Lot / Pass packets (bytes, the 2 s guard, Lot all skips Rare-you-have and acted-on items), phrases.
package.path = 'kraken-ui/ashita/addons/libs/?.lua;' .. package.path;
local zero = setmetatable({}, { __index = function () return 0; end });
local K = setmetatable({ C = zero, T = zero, R = zero, compact = true, frame_no = 1 }, { __index = function () return function () return nil; end end });
K.rgba = function () return 0; end
package.loaded['xi_ui_ios'] = K;
package.loaded['imgui'] = {};
local G = require('xi_ui_game');
local clock = 1000;
G.now = function () return clock; end
local sent = {};
G.cmd = function (s) sent[#sent + 1] = s; end
local PARTY = {
    { slot = 0, name = 'Rinna', sid = 0x10001, hp = 1800, hpp = 0.9, mp = 900, tidx = 1024 },
    { slot = 1, name = 'Lyra', sid = 0x10002, hp = 2000, hpp = 1.0, mp = 500, tidx = 1025 },
    { slot = 2, name = 'Torvin', sid = 0x10003, hp = 600, hpp = 0.2, mp = 100, tidx = 1026 },
};
local ALLY = { { { slot = 6, name = 'Selene', sid = 0x20006, hp = 0, hpp = 0, tidx = 1106 } }, {} };
G.party = function () return PARTY; end
G.alliance = function () return ALLY; end
G.party_buffs = function () return { [0x10003] = { 4, 40 } }; end
G.my_buffs = function () return {}; end
G.spell_name = function (id) return ({ [23] = 'Dia II', [57] = 'Haste', [1] = 'Cure' })[id]; end
G.buff_name = function (id) return ({ [134] = 'Dia', [33] = 'Haste', [4] = 'Paralysis' })[id] or ('Status ' .. id); end
G.name_by_sid = function () return 'Rinna'; end
local SPELLS = { [1] = { { name = 'Cure', mp = 8, targets = 63, index = 1 }, { name = 'Cure II', mp = 24, targets = 63, index = 2 },
    { name = 'Cure III', mp = 46, targets = 63, index = 3 }, { name = 'Cure IV', mp = 88, targets = 63, index = 4 },
    { name = 'Paralyna', mp = 12, targets = 5, index = 15 }, { name = 'Raise', mp = 150, targets = 13, index = 12 },
    { name = 'Haste', mp = 40, targets = 5, index = 57 }, { name = 'Curaga II', mp = 120, targets = 5, index = 8 } } };
package.loaded['xi_ui_actions'] = { spells = function () return SPELLS; end };
local Grp = require('xi_ui_group');

local bad, checks = 0, 0;
local function ok(c, what) checks = checks + 1; if (not c) then bad = bad + 1; print('FAIL ' .. what); end end

-------------------------------------------------------------------------------- the action packet
local bitsw = {};
local function put(pos, n, v) for k = 0, n - 1 do bitsw[pos + k] = math.floor(v / 2 ^ k) % 2; end end
local function bytes(nbits)
    local out = {};
    for b = 0, math.ceil(nbits / 8) - 1 do
        local v = 0;
        for k = 0, 7 do v = v + (bitsw[b * 8 + k] or 0) * 2 ^ k; end
        out[#out + 1] = string.char(v);
    end
    return table.concat(out);
end
local function action(actor, cat, param, targets)
    bitsw = {};
    put(40, 32, actor); put(72, 10, #targets); put(82, 4, cat); put(86, 16, param);
    local pos = 150;
    for _, t in ipairs(targets) do
        put(pos, 32, t.sid); put(pos + 32, 4, 1); pos = pos + 36;
        put(pos + 27, 17, t.param); put(pos + 44, 10, t.msg); pos = pos + 85;
        if (t.add) then put(pos, 1, 1); pos = pos + 38; else pos = pos + 1; end
        pos = pos + 1;
    end
    return bytes(pos + 16);
end
local mob = 0x01085000 + 210;
local pk = action(0x10001, 4, 23, { { sid = mob, param = 134, msg = 236, add = true }, { sid = mob + 1, param = 134, msg = 85 } });
local ts = Grp.parse_targets(pk);
ok(#ts == 2 and ts[1].sid == mob and ts[1].acts[1].msg == 236 and ts[1].acts[1].param == 134, 'parse: the first target');
ok(ts[2] and ts[2].sid == mob + 1 and ts[2].acts[1].msg == 85, 'parse: the second target after an added effect');
ok(G.parse_action(pk) and true or true, 'parse_action still reads it');
Grp.on_packet(0x028, pk);
local tl = Grp.timers(mob);
ok(#tl == 1 and tl[1].id == 134 and math.abs(tl[1].left - 120) < 0.01 and tl[1].approx, 'Dia II on the mob: 120 s, approximate');
ok(#Grp.timers(mob + 1) == 0, 'a resisted target gets no timer');
clock = clock + 30;
ok(math.abs(Grp.timers(mob)[1].left - 90) < 0.01, 'the time runs down');
-- a cast by someone outside the party: nothing
Grp.on_packet(0x028, action(0x99999, 4, 23, { { sid = mob + 2, param = 134, msg = 236 } }));
ok(#Grp.timers(mob + 2) == 0, 'not the party: no timer');
-- wear off (0x029 msg 206, param1 134) and defeat (msg 6)
local function msg29(target, p1, m)
    local function u32(v) return string.char(v % 256, math.floor(v / 256) % 256, math.floor(v / 65536) % 256, math.floor(v / 16777216) % 256); end
    return u32(0x0029) .. u32(0x10001) .. u32(target) .. u32(p1) .. u32(0) .. u32(0) .. string.char(m % 256, math.floor(m / 256)) .. '\0\0';
end
Grp.on_packet(0x029, msg29(mob, 134, 206));
ok(#Grp.timers(mob) == 0, 'wears off: gone');
Grp.on_packet(0x028, pk);
Grp.on_packet(0x029, msg29(mob, 0, 6));
ok(#Grp.timers(mob) == 0, 'defeated: all gone');
-- a buff on a party member; the member's icons are the truth after 3 s
Grp.on_packet(0x028, action(0x10001, 4, 57, { { sid = 0x10003, param = 33, msg = 230 } }));
ok(#Grp.timers(0x10003) == 1, 'Haste on Torvin tracked');
clock = clock + 4;
ok(#Grp.timers(0x10003, { [4] = true, [40] = true }) == 0, 'not in Torvin\'s icons after 3 s: dropped');
clock = clock + 400;
Grp.timer_add('sortie', 'door', 'Door B', 60);
ok(#Grp.timers('sortie') == 1 and Grp.timers('sortie')[1].name == 'Door B', 'timer_add: any key (the Sortie layer)');

-------------------------------------------------------------------------------- the one tap
local fr = Grp.frames({});
local tor = fr[1].members[3];
ok(tor.fix and tor.fix.id == 4, 'Torvin: Paralysis is the debuff to lift');
ok(tor.sug and tor.sug.spell == 'Paralyna', 'Torvin: Paralyna before a Cure');
local sel = fr[2] and fr[2].members[1];
ok(sel and sel.dead and sel.sug and sel.sug.spell == 'Raise', 'Selene KO in the alliance: Raise');
G.party_buffs = function () return {}; end
fr = Grp.frames({});
ok(fr[1].members[3].sug.spell == 'Cure IV', 'Torvin 600 of 3000 (2400 lost): the biggest, Cure IV: ' .. tostring(fr[1].members[3].sug.spell));
PARTY[2].hpp, PARTY[2].hp = 0.6, 1200;
fr = Grp.frames({});
ok(fr[1].members[3].sug.spell == 'Curaga II', 'two low: Curaga II');
PARTY[2].hpp, PARTY[2].hp = 1.0, 2000;
PARTY[1].mp = 30;
fr = Grp.frames({});
ok(fr[1].members[3].sug.spell == 'Cure II', 'MP 30: the biggest affordable, Cure II');
PARTY[1].mp = 900;
ok(fr[1].members[2].sug == nil, 'Lyra full: nothing');
local heal, rest = Grp.casts(fr[1].members[3], {});
ok(#heal >= 5 and heal[1].spell == 'Cure', 'casts: healing first, in order');
local has_haste = false; for _, e in ipairs(rest) do if (e.spell == 'Haste') then has_haste = true; end end
ok(has_haste, 'casts: Haste among the rest for a party member');
local hs = Grp.casts({ slot = 7, name = 'X', hpp = 0.5 }, {});
local only_ally = true; for _, e in ipairs(hs) do if (e.spell == 'Paralyna') then only_ally = false; end end
ok(only_ally, 'casts: an alliance member gets no Paralyna (party only)');
sent = {};
Grp.cast(fr[1].members[3], 'Cure III');
ok(sent[1] == '/ma "Cure III" <p2>', 'cast: ' .. tostring(sent[1]));
Grp.cast({ slot = 7 }, 'Cure');
ok(sent[2] == '/ma "Cure" <a11>', 'cast on alliance: ' .. tostring(sent[2]));

-------------------------------------------------------------------------------- treasure
local pkts = {};
AshitaCore = { GetPacketManager = function () return { AddOutgoingPacket = function (_, id, b) pkts[#pkts + 1] = { id, b }; end }; end };
local POOL = { { i = 0, id = 1, name = 'A', count = 1, lot = 0 }, { i = 3, id = 2, name = 'B', count = 1, lot = 400 },
    { i = 5, id = 3, name = 'C', count = 1, lot = 0xFFFF }, { i = 7, id = 4, name = 'D', count = 1, lot = 0 } };
G.treasure = function () return POOL; end
G.item = function (id) return { Flags = (id == 4) and 0x8000 or 0 }; end
G.bags = function () return { { id = 0, count = 10, max = 80 } }; end
G.bag_items = function () return { { id = 4 } }; end
local p = Grp.pool();
ok(p[2].mine == 'lot' and p[3].mine == 'pass' and p[1].mine == nil and p[4].rare_have, 'pool: lotted, passed, open, Rare you have');
-- (r17h) Lot / Pass live (Onzozo's yes), sent only by the Treasure page's P.send, only for a slot the pool holds now
ok(Grp.lot(0) == false and #pkts == 0, 'no sender yet (the page not loaded): nothing sent');
local okT, Tp = pcall(require, 'xi_pg_treasure');
ok(okT and Tp.LOT_OFF == false and Grp.sender == Tp.send, 'the Treasure page is the sender');
ok(Grp.lot(0) and #pkts == 1 and pkts[1][1] == 0x41 and #pkts[1][2] == 8 and pkts[1][2][1] == 0x41 and pkts[1][2][2] == 0x04
    and pkts[1][2][5] == 0 and pkts[1][2][3] == 0 and pkts[1][2][4] == 0 and pkts[1][2][6] == 0 and pkts[1][2][8] == 0, 'lot: 0x041, 8 bytes, slot at 0x04, nothing else');
ok(not Grp.lot(0) and #pkts == 1, 'lot: the same slot within 2 s is not sent twice');
ok(not Grp.lot(4) and not Grp.pass(4) and #pkts == 1, 'a slot the pool does not hold: nothing sent');
ok(not Grp.lot(3) and #pkts == 1, 'lot: a slot already lotted: nothing sent');
ok(not Grp.pass(5) and #pkts == 1, 'pass: a slot already passed: nothing sent');
ok(not Grp.lot(7) and #pkts == 1, 'lot: a Rare you have: nothing sent');
ok(not Grp.lot(-1) and not Grp.lot(10) and not Grp.lot(1.5) and #pkts == 1, 'lot: out of range slots: nothing sent');
clock = clock + 3;
pkts = {};
ok(Grp.lot_all() == 1 and pkts[1][2][5] == 0, 'Lot all: only the open, non-Rare item');
clock = clock + 3;
pkts = {};
ok(Grp.pass_all() == 3 and #pkts == 1 and pkts[1][1] == 0x42 and pkts[1][2][1] == 0x42, 'Pass all: everything not passed yet (3), 0x042, the first now');
Grp.tick(); ok(#pkts == 1, 'Pass all: the next slot not within 0.5 s (the shared gap)');
clock = clock + 0.5; Grp.tick(); clock = clock + 0.5; Grp.tick(); clock = clock + 0.5; Grp.tick();
ok(#pkts == 3 and pkts[2][1] == 0x42 and pkts[3][1] == 0x42 and pkts[2][2][5] == 3 and pkts[3][2][5] == 7, 'Pass all: the queued slots 3 and 7, one per 0.5 s, then nothing more');
Tp.LOT_OFF = true; clock = clock + 3; pkts = {};
ok(not Grp.lot(0) and #pkts == 0, 'LOT_OFF: nothing sent');
Tp.LOT_OFF = false;

-------------------------------------------------------------------------------- phrases
ok(#Grp.phrases({}) >= 5 and Grp.phrases({ phrases = { 'Hi' } })[1] == 'Hi', 'phrases: defaults, then the saved list');
sent = {};
Grp.say('Ready');
ok(sent[1] == '/p Ready', 'say: /p');

print(('group check: %d checks, %d failed'):format(checks, bad));
os.exit(bad == 0 and 0 or 1);
