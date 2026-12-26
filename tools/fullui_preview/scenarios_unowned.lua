-- scenarios_unowned.lua (r17f integrator): the windows no thread owns yet (Macros mcr*, Monstrosity mp_*, acoption,
-- emosortw, tskill1). Each must reach the never-stuck safety net: the generic list with its rows (named from the
-- names table), Show original and a working Back (the game's Escape). run.lua's "unowned check" block checks each
-- (sc.unowned). The names and captions come from generated/fullui_names.inc, so a window added there is tested here.
return function (MOCK, F, REG, K, STAGE)
    local here = debug.getinfo(1, 'S').source:match('^@(.*)/') or '.';
    local ok7, v7 = pcall(dofile, here .. '/scenarios7.lua');
    if (not ok7) then error(v7); end
    local base_sc;
    for _, sc in ipairs(v7(MOCK, F, REG, K, STAGE)) do if (sc.name == 'v7/idle_buffs') then base_sc = sc; end end
    local Fl = require('xi_ui_float');
    local Gen = require('xi_ui_generic');
    local UNOWNED = { '^mcr', '^mp_', '^acoption$', '^emosortw$', '^tskill1$', '^chsclev$' };
    local okW, Wm = pcall(require, 'xi_ui_world');   -- (the world thread's windows, typing ones included, are owned now)
    local function unowned(n)
        if (okW and Wm.FAMILY[n]) then return false; end
        for _, p in ipairs(UNOWNED) do if (n:find(p)) then return true; end end return false;
    end
    -- the names table (repo root is two up from here)
    local f = io.open(here .. '/../../generated/fullui_names.inc', 'rb');
    local src = f and f:read('*a') or '';
    if (f) then f:close(); end
    local caps, order = {}, {};
    for name, idx, cap in src:gmatch('{ "([^"]+)", (%d+), "([^"]*)" }') do
        if (unowned(name)) then
            if (caps[name] == nil) then caps[name] = {}; order[#order + 1] = name; end
            caps[name][tonumber(idx)] = cap;
        end
    end
    local list = {};
    -- (r17f2) one window no thread owns whose rows all have names: a claimed sheet, so Back's release is tested
    -- (the real ones above have unnamed rows now and are left to the game)
    caps['mcrrel'] = { 'Book 1', 'Book 2', 'Book 3' }; order[#order + 1] = 'mcrrel';
    for _, name in ipairs(order) do
        local t = { name = name, kind = 1, pager = false };
        local n = 0; for i in pairs(caps[name]) do n = math.max(n, i); end
        for i = 1, n do t[#t + 1] = { item = i, cap = caps[name][i] or '', cursor = i == 1 }; end
        if (name == 'mcrrel') then t.question = 'Which book will you read?'; end   -- (r17n) the game's own words: never a fallback title over nothing
        local capl = {}; for i, it in ipairs(t) do capl[i] = it.cap; end
        list[#list + 1] = { name = 'v20/unowned_' .. name, float = true, frames = 3, gitems = t, unowned = #t,
            lifted = { kind = 1, items = capl },
            setup = function (scr)
                base_sc.setup(scr);
                REG.front = name;
                REG.classic = true;
                Gen.sim = t; Gen.said = {}; Gen.clear();
                Gen.GRACE = 0;
                Fl.event_show = nil;
            end,
            teardown = function ()
                REG.front, REG.classic = nil, nil;
                Gen.sim = nil; Gen.clear(); Gen.GRACE = 0.25; Gen.drawn = nil;
                Fl.event_show = nil;
            end };
    end
    UNOWNED_COUNT = #order;
    UNOWNED_NAMES = table.concat(order, ' ');
    return list;
end
