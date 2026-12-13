-- check_npctrade.lua (fixes 12-11, Onzozo: "I can't find a way to target a npc and open a trade menu"):
--   the fan and the capsule per target type: monster Attack/Check (no Trade), NPC Talk/Trade/Check, player Tell/Trade/...
--   NPC chips: the near ones, named, nearest first, at most Fo.NPC_MAX, never the target twice, none when switched off
--   Trade on an NPC: the menu driver on for one action, then the game's own main menu > Trade > handover (own), planned
--     from nothing in front; on a player the game's /trade <t>; the driver not coming on: the way by hand said, nothing sent
--   the handover window's OK and Cancel are the game's own rows (generated/fullui_names.inc), so adding items, OK and Cancel
--     are the game's window's own taps
package.path = 'kraken-ui/ashita/addons/libs/?.lua;' .. package.path;
package.loaded['imgui'] = setmetatable({}, { __index = function () return function () return 0, 0; end; end });
local bad = 0;
local function ok(c, m) if (not c) then bad = bad + 1; print('FAIL ' .. m); end end
local K = require('xi_ui_ios');
local Tg = require('xi_ui_targeting');
local function labels(items) local o = {}; for _, it in ipairs(items) do o[#o + 1] = it.label; end return table.concat(o, ','); end
local fns = { act = function () end, trade = function () end, cmd = function () return function () end; end, check = function () end, open = function () end };
local mob = labels(Tg.fan_items({ idx = 5, kind = 'mob', name = 'Apex Toad' }, 'idle', false, {}, fns, false));
ok(mob:find('Attack') and not mob:find('Trade'), 'monster fan: ' .. mob);
local npc = labels(Tg.fan_items({ idx = 6, kind = 'npc', name = 'Shabi' }, 'npc', false, {}, fns, false));
ok(npc:find('^Talk,Trade,Check'), 'NPC fan: ' .. npc);
local pc = labels(Tg.fan_items({ idx = 7, kind = 'pc', name = 'Aldo' }, 'idle', false, {}, fns, false));
ok(pc:find('Tell') and pc:find('Trade'), 'player fan: ' .. pc);
local cap = labels(Tg.capsule_items('npc', 'npc', false));
ok(cap:find('^Talk,Trade,Check'), 'NPC capsule: ' .. cap);
ok(not labels(Tg.capsule_items('mob', 'idle', false)):find('Trade'), 'monster capsule has no Trade');
-- NPC chips
local G = require('xi_ui_game');
G.radar = function () return { list = {
    { idx = 10, kind = 'mob', name = 'Apex Toad', dist = 2 }, { idx = 11, kind = 'npc', name = 'Home Point #1', dist = 1.5 },
    { idx = 12, kind = 'npc', name = '', dist = 2 }, { idx = 13, kind = 'npc', name = 'Shabi', dist = 3 },
    { idx = 14, kind = 'npc', name = 'Door', dist = 4 }, { idx = 15, kind = 'npc', name = 'Guard', dist = 5 },
    { idx = 16, kind = 'npc', name = 'Far One', dist = 20 } } }; end
local Fo = require('xi_ui_follow');
local near = Fo.npcs_near(0);
local names = {}; for _, t in ipairs(near) do names[#names + 1] = t.name; end
ok(table.concat(names, ',') == 'Home Point #1,Shabi,Door', 'NPC chips: ' .. table.concat(names, ','));
near = Fo.npcs_near(13);
for _, t in ipairs(near) do ok(t.idx ~= 13, 'the target is not listed twice'); end
-- Trade on an NPC through the driver
local D = require('xi_ui_drive');
D.reset();
local path = D.plan('', 'handover');
local steps = {}; for _, e in ipairs(path or {}) do steps[#steps + 1] = (e.pad and ('pad:' .. e.pad)) or (e.tap and ('tap:' .. e.tap)) or '?'; end
ok(table.concat(steps, ' ') == 'pad:menu tap:Trade', 'the way to handover: ' .. table.concat(steps, ' '));
local names_inc = io.open('generated/fullui_names.inc'):read('*a');
ok(names_inc:find('{ "handover", 9, "OK" }', 1, true) and names_inc:find('{ "handover", 10, "Cancel" }', 1, true), 'handover OK / Cancel are the game\'s rows');
ok(names_inc:find('{ "menuwind", 7, "Trade" }', 1, true), 'the main menu has Trade');
-- the float's trade flow (xi_ui_float with a fake ctx)
xi = { log = function () end };
local okF, Fl = pcall(require, 'xi_ui_float');
if (not okF) then ok(false, 'xi_ui_float: ' .. tostring(Fl)); else
    local opened, sent = {}, {};
    local ctx = { tidx = 13, target = { idx = 13, kind = 'npc', name = 'Shabi' }, open_menu = function (n, l, own) opened[#opened + 1] = { n, l, own }; end };
    local t0 = 100; G.now = function () return t0; end
    D.enabled = false;
    Fl.trade_with(ctx, 'npc');
    ok(Fl.trade_pending ~= nil and D.once_on(), 'Trade: the driver on for this one action');
    Fl.trade_tick(ctx);
    ok(#opened == 0, 'nothing opened before the driver is on');
    D.sim = { gate = function () return true; end, now = function () return t0; end };
    Fl.trade_tick(ctx);
    ok(#opened == 1 and opened[1][1] == 'handover' and opened[1][3] == true, 'Trade: the game\'s handover window, as it is');
    ok(Fl.trade_pending == nil, 'pending cleared');
    -- the driver never coming on: the hint, nothing opened
    D.sim = { gate = function () return false; end, now = function () return t0; end };
    opened = {};
    Fl.trade_with(ctx, 'npc');
    t0 = t0 + 2;
    Fl.trade_tick(ctx);
    ok(#opened == 0 and Fl.trade_pending == nil, 'no driver: nothing opened, the way by hand said');
    D.sim = nil;
end
print(bad == 0 and 'check_npctrade: ok' or ('check_npctrade: ' .. bad .. ' failed'));
os.exit(bad == 0 and 0 or 1);
