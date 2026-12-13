-- check_detail.lua (r17r1, Onzozo 9 Dec: "I need ability and spell descriptions somewhere"): an action's card
-- (xi_ui_detail) on the REAL floating layer (run.lua's fake game, as check_engaged):
--   a hold on a tray tile: the card on the lift, and NO command (a long press never fires the action)
--   a tap on a tray tile: its command, no card
--   the card: the game's description (the fake resources' .Description), its facts; Cast / Use sends the tray's own
--     command once; Close and a tap outside shut it with nothing sent; while it is up nothing under it takes a tap
--   Magic / Abilities rows: the info button opens the card with no cast; a long press on an ability row too
--   previews: a spell, a job ability, a weapon skill, a BST Ready move, upright and turned (r17r1/card_*)
--   build/luajit tools/fullui_preview/check_detail.lua [kraken-ui/ashita]
local STAGE = arg and arg[1] or 'kraken-ui/ashita';
local HERE = (arg and arg[0] or ''):match('^(.*)/') or 'tools/fullui_preview';
local f = assert(io.open(HERE .. '/run.lua', 'rb'));
local src = f:read('*a'); f:close();
local cut = src:find('\n%-+ scenarios\nlocal SC0');
assert(cut, 'check_detail: run.lua has no scenarios marker to cut at');
local body = [==[
ERRORS = {};
local bad, checks = 0, 0;
local function ok(c, what) checks = checks + 1; if (not c) then bad = bad + 1; io.stdout:write('FAIL ', what, '\n'); end end
local Fl = require('xi_ui_float');
local Dk = require('xi_ui_dock');
local Dt = require('xi_ui_detail');
local A = require('xi_ui_actions');
local function since(n0) local o = {}; for k = n0 + 1, #REG.cmds do o[#o + 1] = tostring(REG.cmds[k]); end return table.concat(o, ','); end
-- the fake resources' text (fixture wording, not the game's): what the card must show as given
local FIX = {};
local function fix(rec, key, extra) if (rec) then local d = 'Fixture text for ' .. key .. '.'; rec.Description = { d, d }; FIX[key] = d; for k, v in pairs(extra or {}) do rec[k] = v; end end end
fix(MOCK.SPELLS[148], 'Fire V', { CastTime = 34, RecastDelay = 116, Element = 0, Skill = 36 });
fix(MOCK.SPELLS[164], 'Thunder VI', { CastTime = 40, RecastDelay = 120, Element = 4, Skill = 36 });
fix(MOCK.ABILS[0x200 + 35], 'Mana Wall', { Element = 6 });
fix(MOCK.ABILS[0x5a], 'Shattersoul', {});
MOCK.ABILS[0x700 + 5] = { Name = { 'Foot Kick', 'Foot Kick' }, TPCost = 0, ManaCost = 0, Targets = 32, RecastTimerId = 102 };
fix(MOCK.ABILS[0x700 + 5], 'Foot Kick', {});

-- pure: the card's reading
do
    local d = Dt.info({ k = 'ma', name = 'Fire V', id = 148 }, 4);
    ok(d and d.desc == FIX['Fire V'], 'spell: the game\'s description (' .. tostring(d and d.desc) .. ')');
    local fs = {}; for _, x in ipairs(d and d.facts or {}) do fs[x[1]] = x[2]; end
    ok(fs['MP'] == '228', 'spell: MP 228 (' .. tostring(fs['MP']) .. ')');
    ok(fs['Casting time'] == '8.5 s', 'spell: casting time 8.5 s (' .. tostring(fs['Casting time']) .. ')');
    ok(fs['Recast'] == '29 s', 'spell: recast 29 s (' .. tostring(fs['Recast']) .. ')');
    ok(fs['Element'] == 'Fire' and fs['Skill'] == 'Elemental Magic', 'spell: element and skill');
    ok(fs['Level'] == '87', 'spell: the level for the main job (' .. tostring(fs['Level']) .. ')');
    ok(fs['Target'] == 'Enemy', 'spell: whom it takes (' .. tostring(fs['Target']) .. ')');
    local w = Dt.info({ k = 'ws', name = 'Shattersoul', id = 0x5a });
    ok(w and w.desc == FIX['Shattersoul'], 'weapon skill: its description');
    local j = Dt.info({ k = 'ja', name = 'Mana Wall', id = 0x200 + 35 });
    ok(j and j.desc == FIX['Mana Wall'] and j.kind == 'Job ability', 'job ability: its description');
    local n = Dt.info({ k = 'ja', name = 'Nothing', id = 0x5ff });
    ok(n and n.desc == nil, 'no record: no text of ours (' .. tostring(n and n.desc) .. ')');
    ok(not Dt.open({ k = 'util', name = 'Map' }) and not Dt.open({ k = 'cmd', name = 'x' }) and Dt.cur == nil, 'utility / command tiles: no card');
end

local function run_shape(sname)
    local scr = SCREENS[sname];
    local o = { name = 'card', drawer_model = true, float = true };
    local function fr(x) x = x or {}; for k, v in pairs(o) do if (x[k] == nil) then x[k] = v; end end return frame_float(scr, x); end
    local function tapat(x, y) local n0 = #REG.cmds; fr({ press = { x, y } }); fr({ keep_touch = true }); return since(n0); end
    local function holdat(x, y)
        local n0 = #REG.cmds;
        fr({ press = { x, y } });
        for _ = 1, 4 do MOCK.clock = MOCK.clock + 0.2; fr({ press = { x, y }, keep_touch = true }); end
        fr({ keep_touch = true }); fr();
        return since(n0);
    end
    MOCK.my_status, MOCK.target_index, MOCK.battle_index = 1, 210, 210;
    MOCK.clock = (MOCK.clock or 0) + 30;
    Fl.pop, Fl.fan_open, Fl.job_up, Fl.band_full, Fl.dock_full = nil, nil, false, false, false;
    Fl.cfg.drawer_open = false;
    Dt.close();
    for _ = 1, 4 do fr(); end
    local tiles = Dk.tile_rects or {};
    local t;
    for _, r in ipairs(tiles) do if (r.it and (r.it.k == 'ma' or r.it.k == 'ja' or r.it.k == 'ws')) then t = t or r; end end
    ok(t ~= nil, sname .. ': a tray tile to hold (' .. #tiles .. ' tiles)');
    if (t) then
        local cx, cy = t[1] + t[3] * 0.5, t[2] + t[4] * 0.5;
        local got = holdat(cx, cy);
        ok(got == '', sname .. ': a hold on ' .. tostring(t.it.name) .. ' sends nothing (' .. got .. ')');
        ok(Dt.cur ~= nil and Dt.cur.name == t.it.name, sname .. ': the lift opens its card (' .. tostring(Dt.cur and Dt.cur.name) .. ')');
        fr(); fr();
        local L = Dt.last;
        ok(L and L.rect, sname .. ': the card is drawn');
        if (L and L.rect) then
            -- nothing under it takes a tap: the tile again, under the card or not
            local n0 = #REG.cmds;
            local g2 = tapat(cx, cy);
            ok(g2 == '' and Dt.cur == nil, sname .. ': a tap outside the card shuts it, nothing sent (' .. g2 .. ')');
            holdat(cx, cy); fr(); fr();
            L = Dt.last;
            local cl = L.close;
            local g3 = tapat(cl[1] + cl[3] * 0.5, cl[2] + cl[4] * 0.5);
            ok(g3 == '' and Dt.cur == nil, sname .. ': Close shuts it, nothing sent (' .. g3 .. ')');
            holdat(cx, cy); fr(); fr();
            L = Dt.last;
            local u = L.use;
            if (u.off) then
                ok(true, 'use off: ' .. tostring(u.why));
                local g4 = tapat(u[1] + u[3] * 0.5, u[2] + u[4] * 0.5);
                ok(g4 == '', sname .. ': a greyed Use sends nothing (' .. g4 .. ')');
                Dt.close(); fr();
            else
                local g4 = tapat(u[1] + u[3] * 0.5, u[2] + u[4] * 0.5);
                ok(g4 ~= '' and not g4:find(',', 1, true) and Dt.cur == nil, sname .. ': Cast / Use sends its command once and shuts (' .. g4 .. ')');
            end
        end
        fr(); fr();
        local g5 = tapat(cx, cy);
        ok(Dt.cur == nil, sname .. ': a tap on the tile opens no card');
        TAPS = (TAPS or '') .. g5;
    end
    -- the previews: the four kinds
    for _, k in ipairs({ { 'spell', { k = 'ma', name = 'Fire V', id = 148, mp = 228, targets = 32 } },
                         { 'ja', { k = 'ja', name = 'Mana Wall', id = 0x200 + 35, timer = 39, targets = 1 } },
                         { 'ws', { k = 'ws', name = 'Shattersoul', id = 0x5a, targets = 32 } },
                         { 'ready', { k = 'pet', name = 'Foot Kick', id = 0x705, timer = 102, targets = 32 } } }) do
        Dt.open(k[2]);
        local cmf, gf; for _ = 1, 3 do cmf, gf = fr(); end
        ok(Dt.last and Dt.last.data and Dt.last.data.desc == FIX[k[2].name], sname .. ' ' .. k[1] .. ': the card shows the game\'s text');
        local r = Dt.rect;
        ok(r and r[1] >= 0 and r[2] >= 0 and r[1] + r[3] <= scr.W + 0.5 and r[2] + r[4] <= scr.H + 0.5, sname .. ' ' .. k[1] .. ': the card on the screen');
        pcall(save, ('r17r1/card_%s_%s'):format(k[1], sname), scr, cmf, gf);
        Dt.close(); fr();
    end
end
for _, s in ipairs({ 'cover', 'cover_land', 'inner', 'inner_land' }) do run_shape(s); end

-- the pages: the info button and a long press never cast
do
    local scr = SCREENS['cover'];
    local o = { name = 'card', drawer_model = true, float = true };
    local function fr(x) x = x or {}; for k, v in pairs(o) do if (x[k] == nil) then x[k] = v; end end return frame_float(scr, x); end
    local function tapat(x, y) local n0 = #REG.cmds; fr({ press = { x, y } }); fr({ keep_touch = true }); return since(n0); end
    MOCK.my_status, MOCK.target_index = 0, 210;
    for _, pg in ipairs({ 'Magic', 'Abilities' }) do
        Dt.close(); Fl.pop = nil; fr();
        Fl.open(pg, F.ctx);
        for _ = 1, 4 do fr(); end
        local ir = A.info_rects and A.info_rects[1];
        ok(ir ~= nil, pg .. ': rows have an info button (' .. tostring(A.info_rects and #A.info_rects) .. ')');
        if (ir) then
            local got = tapat(ir[1] + ir[3] * 0.5, ir[2] + ir[4] * 0.5);
            ok(got == '' and Dt.cur ~= nil, pg .. ': the info button opens the card, nothing cast (' .. got .. ', ' .. tostring(Dt.cur and Dt.cur.name) .. ')');
            local cmf, gf; for _ = 1, 3 do cmf, gf = fr(); end
            pcall(save, 'r17r1/card_from_' .. pg:lower(), scr, cmf, gf);
            ok(Fl.pop == nil, pg .. ': the page steps aside while the card is up (' .. tostring(Fl.pop) .. ')');
            local cl = Dt.last.close;
            tapat(cl[1] + cl[3] * 0.5, cl[2] + cl[4] * 0.5); fr();
            ok(Dt.cur == nil and Fl.pop == pg, pg .. ': Close: back on the page (' .. tostring(Fl.pop) .. ')');
            for _ = 1, 3 do fr(); end
            ir = A.info_rects and A.info_rects[1];
            if (ir) then
                tapat(ir[1] + ir[3] * 0.5, ir[2] + ir[4] * 0.5); fr(); fr();
                local u = Dt.last and Dt.last.use;
                if (u and not u.off) then
                    local g = tapat(u[1] + u[3] * 0.5, u[2] + u[4] * 0.5);
                    ok(g ~= '' and not g:find(',', 1, true) and Fl.pop == pg, pg .. ': the card\'s Cast / Use sends once, back on the page (' .. g .. ')');
                end
            end
            Dt.close(); fr();
        end
        if (pg == 'Abilities' and ir) then
            local n0 = #REG.cmds;
            local x, y = ir[1] - 40, ir[2] + 10;
            fr({ press = { x, y } });
            for _ = 1, 4 do MOCK.clock = MOCK.clock + 0.2; fr({ press = { x, y }, keep_touch = true }); end
            fr({ keep_touch = true }); fr();
            ok(since(n0) == '' and Dt.cur ~= nil, 'Abilities: a long press on a row opens its card, nothing used (' .. since(n0) .. ')');
            Dt.close(); fr();
        end
        Fl.pop = nil; fr();
    end
end
ok(#ERRORS == 0, 'no guarded errors: ' .. table.concat(ERRORS, ' | '));
io.stdout:write(('check_detail: %d checks, %d failed\n'):format(checks, bad));
os.exit(bad == 0 and 0 or 1);
]==];
local chunk = assert(loadstring(src:sub(1, cut) .. body, '=check_detail'));
arg = { [0] = HERE .. '/run.lua', STAGE, (os.getenv('DET_OUT') or ((os.getenv('TMPDIR') or '/tmp') .. '/fullui_det')) };
chunk();
