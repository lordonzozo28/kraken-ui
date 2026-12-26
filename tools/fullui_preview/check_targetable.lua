-- check_targetable.lua (fixes 12-11, Onzozo in his Mog House: "Why are the furniture names floating"): a chip, a Map row, a
-- Targets row and a tap only for what the game itself lets the player target. One predicate, G.targetable, read from the
-- game's own code (xi_ui_game.lua says where): Render.Flags0 0x200 and 0x2000 (waived for players, index 0x400 and up),
-- not Flags4 0x80, not Flags2 0x10, not dead. A mock zone with each kind; the NPC chips, the Map's list (G.radar), the
-- Targets page and the monster chips (G.mobs) and tap-to-target (G.set_target) must all agree.
--   build/luajit tools/fullui_preview/check_targetable.lua [kraken-ui/ashita]
local STAGE = arg and arg[1] or 'kraken-ui/ashita';
local HERE = (arg and arg[0] or ''):match('^(.*)/') or 'tools/fullui_preview';
local f = assert(io.open(HERE .. '/run.lua', 'rb'));
local src = f:read('*a'); f:close();
local cut = src:find('\n%-+ scenarios\nlocal SC0');
assert(cut, 'check_targetable: run.lua has no scenarios marker to cut at');
local body = [==[
local bad, checks = 0, 0;
local function ok(c, what) checks = checks + 1; if (not c) then bad = bad + 1; io.stdout:write('FAIL ', what, '\n'); end end
local G = require('xi_ui_game');
local Fo = require('xi_ui_follow');
local T0 = 1000;
G.now = function () T0 = T0 + 1; return T0; end   -- every call a fresh scan (no 0.25 s cache)
-- the zone: what the game targets has Flags0 0x2200; furniture and event triggers are drawn only (0x200)
local DRAWN, TARGET = 0x200, 0x2200;
MOCK.mobs = {
    [210] = { name = 'Apex Toad', dist = 4.2, hpp = 72, claim = 0 },
    [211] = { name = 'Apex Bat', dist = 5.0, hpp = 0, claim = 0, status = 3 },            -- dead: gone from everything
    [212] = { name = 'Hidden Wyrm', dist = 5.5, hpp = 100, claim = 0, f4 = 0x80 },          -- the game hides it (Flags4 0x80)
};
MOCK.npcs = {
    [301] = { name = 'Moogle', dist = 1.2 },
    [302] = { name = 'Furniture', dist = 1.5, f0 = DRAWN },                                 -- Mog House furniture
    [303] = { name = 'Furniture', dist = 1.8, f0 = DRAWN },
    [304] = { name = 'Door: Mog House', dist = 2.0 },                                      -- doors: targetable, keep a chip
    [305] = { name = '???', dist = 2.2 },
    [306] = { name = 'Home Point #1', dist = 2.4 },
    [307] = { name = 'Treasure Coffer', dist = 2.6 },
    [308] = { name = 'Logging Point', dist = 2.8 },
    [309] = { name = 'Event Trigger', dist = 1.0, f0 = DRAWN },                            -- an invisible event NPC
    [310] = { name = 'Not Here', dist = 1.1, f0 = 0 },                                     -- not drawn at all
    [311] = { name = 'Stand-in', dist = 1.3, f2 = 0x10 },                                  -- Flags2 0x10: the game skips it
};
MOCK.pcs = { [1300] = { name = 'Vantablack', dist = 5.2, sid = 0x30001, f0 = DRAWN },    -- players: 0x2000 waived
    [1800] = { name = 'Shantotto II', dist = 3.0, sid = 0x30002 } };                       -- a trust
local YES = { ['Apex Toad'] = 'mob', Moogle = 'npc', ['Door: Mog House'] = 'npc', ['???'] = 'npc', ['Home Point #1'] = 'npc',
    ['Treasure Coffer'] = 'npc', ['Logging Point'] = 'npc', Vantablack = 'pc', ['Shantotto II'] = 'pc' };
local NO = { 'Furniture', 'Event Trigger', 'Not Here', 'Stand-in', 'Apex Bat', 'Hidden Wyrm' };
local ent = AshitaCore:GetMemoryManager():GetEntity();
-- the predicate itself
for i, o in pairs(MOCK.npcs) do ok(G.targetable(ent, i) == (YES[o.name] ~= nil), 'targetable ' .. o.name .. ' (' .. i .. ')'); end
for i, o in pairs(MOCK.mobs) do ok(G.targetable(ent, i) == (YES[o.name] ~= nil), 'targetable ' .. o.name); end
for i, o in pairs(MOCK.pcs) do ok(G.targetable(ent, i), 'targetable player / trust ' .. o.name); end
-- the Map's list, the Search and the NPC chips' source
local r = G.radar(50);
local seen = {};
for _, t in ipairs(r and r.list or {}) do seen[t.name] = (seen[t.name] or 0) + 1; end
for name, kind in pairs(YES) do ok(seen[name] ~= nil, 'Map list has ' .. name); end
for _, name in ipairs(NO) do ok(seen[name] == nil, 'Map list has no ' .. name); end
-- the NPC chips (nearest first, 3 at most): never furniture, even nearest
Fo.NPC_MAX = 99;
local chips = {};
for _, t in ipairs(Fo.npcs_near(0)) do chips[#chips + 1] = t.name; ok(YES[t.name] == 'npc', 'NPC chip for ' .. t.name); end
ok(#chips == 6, 'six NPC chips (Moogle, door, ???, home point, coffer, logging point): ' .. table.concat(chips, ', '));
Fo.NPC_MAX = 3;
local near3 = {}; for _, t in ipairs(Fo.npcs_near(0)) do near3[#near3 + 1] = t.name; end
ok(table.concat(near3, ',') == 'Moogle,Door: Mog House,???', 'the three nearest chips skip the nearer furniture: ' .. table.concat(near3, ','));
-- the Targets page and the monster chips
G.mobs_invalidate();
local mobs = {}; for _, m in ipairs(G.mobs(30)) do mobs[#mobs + 1] = m.name; end
ok(table.concat(mobs, ',') == 'Apex Toad', 'Targets / monster chips: ' .. table.concat(mobs, ','));
-- tap to target: refused for what the game would not target, sent for the rest
local sent = {};
xi.game = xi.game or {};
local old = xi.game.set_target_index;
xi.game.set_target_index = function (i) sent[#sent + 1] = i; end
G.set_target(302); G.set_target(309); G.set_target(301); G.set_target(1300);
xi.game.set_target_index = old;
ok(#sent == 2 and sent[1] == 301 and sent[2] == 1300, 'tap to target: Moogle and the player only (' .. table.concat(sent, ',') .. ')');
-- every list agrees with the predicate (one rule, no list of names)
for _, t in ipairs(r and r.list or {}) do ok(G.targetable(ent, t.idx), 'Map row ' .. t.name .. ' passes the predicate'); end
-- (fixes 12-11b, Onzozo's three "Belabori...Wasp") look-alikes: a letter each by entity index, the others none
do
    local l = { { idx = 30, name = 'Belaboring Wasp' }, { idx = 12, name = 'Belaboring Wasp' }, { idx = 50, name = 'Apex Toad' }, { idx = 20, name = 'Belaboring Wasp' } };
    G.tag_alike(l);
    ok(l[2].tag == 'A' and l[4].tag == 'B' and l[1].tag == 'C' and l[3].tag == nil, 'look-alikes: A B C by index, a lone name none');
    table.remove(l, 2);
    G.tag_alike(l);
    ok(l[3].tag == 'A' and l[1].tag == 'B', 'look-alikes: one gone, the rest lettered again');
end
io.stdout:write(('check_targetable: %d checks, %d failed (%d kinds in the mock zone)\n'):format(checks, bad, 14));
os.exit(bad == 0 and 0 or 1);
]==];
arg = { [0] = HERE .. '/run.lua', STAGE, (os.getenv('TMPDIR') or '/tmp') .. '/fullui_targetable' };
local chunk = assert(loadstring(src:sub(1, cut) .. body, '=run.lua+check_targetable'));
chunk();
