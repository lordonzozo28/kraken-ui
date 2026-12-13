-- check_exp.lua (r17p, Onzozo 9 Dec: "I also don't have like my EXP progress marker anywhere. Can we also make like XP and
-- Gil show up as floating rewards? ... the icons of like items and treasure that float up are a little too close to the
-- center of the screen"). On the REAL floating layer (run.lua's fake game, as check_rest):
--   the bar: which progress from IPlayer mocks shaped as the host returns them (numbers; IsLimitModeEnabled a boolean),
--     never from a field the client leaves 0; drawn inside the home capsule in the four shapes, drawer open and shut;
--     the long press's numbers; the fill eases up on a gain and jumps on a level
--   the floats: the game's lines -> "+1,234 EXP" (Chain #3), limit / capacity / exemplar points, "+1,500 gil";
--     someone else's gain none; a burst merges; nothing from values changing (zone-in, a job change, a level)
--   the lane: a third of the way in from the edge, clear of the capsule, the pad's handle, Rest, the cluster, the chips
--   previews: r17p/expbar_*, r17p/burst_* in cover, inner, cover_land, inner_land
--   build/luajit tools/fullui_preview/check_exp.lua [kraken-ui/ashita]
local STAGE = arg and arg[1] or 'kraken-ui/ashita';
local HERE = (arg and arg[0] or ''):match('^(.*)/') or 'tools/fullui_preview';
local f = assert(io.open(HERE .. '/run.lua', 'rb'));
local src = f:read('*a'); f:close();
local cut = src:find('\n%-+ scenarios\nlocal SC0');
assert(cut, 'check_exp: run.lua has no scenarios marker to cut at');
local body = [==[
ERRORS = {};
local bad, checks = 0, 0;
local function ok(c, what) checks = checks + 1; if (not c) then bad = bad + 1; io.stdout:write('FAIL ', what, '\n'); end end
local Fl = require('xi_ui_float');
Fl.cfg.log_stacks = 'stacked';   -- (hot-stacks C) the floats' own lane (LF.draw): the old arrangement keeps it; side by side they
-- enter the chat column (check_stacks)
local LF = require('xi_ui_lootfloat');
local EB = require('xi_ui_expbar');
local function over(a, b) return a and b and a[3] and b[3] and a[1] < b[1] + b[3] and b[1] < a[1] + a[3] and a[2] < b[2] + b[4] and b[2] < a[2] + a[4]; end

-- 1. the bar's state from IPlayer mocks (the host's shapes: Get* numbers, GetIsLimitModeEnabled a boolean)
local function P(t)
    local o = {};
    for k, v in pairs(t) do o['Get' .. k] = function (_, ...) if (type(v) == 'function') then return v(...); end return v; end end
    return o;
end
local base = { MainJob = 9, MainJobLevel = 75, ExpCurrent = 12345, ExpNeeded = 34000, IsLimitModeEnabled = false,
    LimitPoints = 0, MeritPoints = 0, MeritPointsMax = 0, MasteryJob = 0, MasteryExp = 0, MasteryExpNeeded = 0,
    CapacityPoints = 0, JobPoints = 0, JobPointsSpent = 0, JobMasterLevel = 0 };
local function with(t) local o = {}; for k, v in pairs(base) do o[k] = v; end for k, v in pairs(t) do o[k] = v; end return P(o); end
local s = EB.read(with({}));
ok(s and s.mode == 'exp' and s.cur == 12345 and s.need == 34000 and s.job == 'BST' and s.lvl == 75, 'Lv.75 BST: the plain EXP bar');
ok(EB.line(s) == 'Lv.75 BST  12,345 / 34,000 EXP', 'the numbers line: ' .. tostring(EB.line(s)));
s = EB.read(with({ IsLimitModeEnabled = true, LimitPoints = 6500, MeritPoints = 12, MeritPointsMax = 30 }));
ok(s and s.mode == 'limit' and s.cur == 6500 and s.need == 10000, 'limit mode: limit points toward a merit');
local _, l2 = EB.line(s);
ok(l2 == 'Merit points 12 / 30', 'limit mode: merits held / max: ' .. tostring(l2));
s = EB.read(with({ MainJobLevel = 99, CapacityPoints = 12000, JobPoints = 3, JobPointsSpent = 450 }));
ok(s and s.mode == 'cp' and s.cur == 12000 and s.need == 30000 and s.jp == 3, 'Lv.99 with job points: capacity toward a job point');
s = EB.read(with({ MainJobLevel = 99, MasteryJob = 9, MasteryExp = 800, MasteryExpNeeded = 2500, JobMasterLevel = 4, CapacityPoints = 5 }));
ok(s and s.mode == 'ep' and s.cur == 800 and s.need == 2500 and s.ml == 4, 'Lv.99 mastered job: exemplar points');
s = EB.read(with({ MainJobLevel = 99, MasteryJob = 3, MasteryExpNeeded = 2500 }));
ok(s and s.mode == 'exp', 'Lv.99, another job mastered, no job points: the EXP bar (nothing guessed)');
ok(EB.read(with({ ExpNeeded = 0 })) == nil, 'nothing to show when the client leaves the EXP fields 0');
ok(EB.read(with({ MainJob = 0 })) == nil, 'no job (the title screen): no bar');
ok(EB.read(nil) == nil, 'no player: no bar');
ok(EB.read(P({ MainJob = 9 })) == nil, 'a player without the fields: no bar, no error');
-- the fill: up over EB.EASE on a gain, at once on a level (a new bar)
EB.reset();
local a0 = { mode = 'exp', lvl = 75, cur = 1000, need = 10000 };
ok(math.abs(EB.shown_frac(a0, 10) - 0.1) < 1e-6, 'the first frame: as it is');
local a1 = { mode = 'exp', lvl = 75, cur = 5000, need = 10000 };
EB.shown_frac(a1, 10.0);
local mid = EB.shown_frac(a1, 10.1);
ok(mid > 0.1 and mid < 0.5, 'a gain eases up (' .. mid .. ')');
ok(math.abs(EB.shown_frac(a1, 11) - 0.5) < 1e-6, 'and gets there');
ok(math.abs(EB.shown_frac({ mode = 'exp', lvl = 76, cur = 200, need = 11000 }, 11.1) - 200 / 11000) < 1e-6, 'a level up: the new bar at once');

-- 2. the lines -> floats
local me = 'Rinna';
local function fresh() LF.clear(); LF.chain_seen = nil; LF.opts = { exp = true, gil = true }; end
local function q() local t = {}; for _, e in ipairs(LF.live) do t[#t + 1] = e; end for _, e in ipairs(LF.queue) do t[#t + 1] = e; end return t; end
fresh();
ok(LF.text('Rinna gains 1234 experience points.', me) and #q() == 1 and q()[1].kind == 'exp' and q()[1].count == 1234, 'an EXP gain');
fresh();
LF.text('EXP chain #3! Rinna gains 300 experience points.', me);
ok(#q() == 1 and q()[1].chain == 3, 'a chain on the same line');
fresh();
LF.text('EXP chain #4!', me); LF.text('Rinna gains 320 experience points.', me);
ok(#q() == 1 and q()[1].chain == 4 and q()[1].count == 320, 'a chain line, then its gain');
fresh();
LF.text('EXP chain #4!', me); MOCK.clock = MOCK.clock + 3; LF.text('Rinna gains 320 experience points.', me);
ok(#q() == 1 and q()[1].chain == nil, 'a chain line 3 s old is not this gain\'s');
fresh();
ok(LF.text('Norg gains 500 experience points.', me) and #q() == 0, 'someone else\'s gain: no float');
fresh();
LF.text('Rinna gains 300 limit points.', me); LF.text('Rinna gains 1,200 capacity points.', me); LF.text('Rinna gains 50 exemplar points.', me);
local kinds = {}; for _, e in ipairs(q()) do kinds[e.kind] = e.count; end
ok(kinds.limit == 300 and kinds.cp == 1200 and kinds.ep == 50, 'limit, capacity and exemplar points');
fresh();
LF.text('Rinna obtains 1,500 gil.', me);
ok(#q() == 1 and q()[1].kind == 'gil' and q()[1].count == 1500, '+1,500 gil');
fresh();
LF.text('Rinna gains 100 experience points.', me); LF.text('Rinna gains 120 experience points.', me);
ok(#q() == 1 and q()[1].count == 220, 'two gains within a moment: one row, the sum');
fresh();
LF.opts.exp = false; LF.text('Rinna gains 100 experience points.', me);
LF.opts.gil = false; LF.text('Rinna obtains 10 gil.', me);
ok(#q() == 0, '/fullui loot float exp off, gil off: none');
fresh();
LF.push({ kind = 'exp', name = 'exp', count = 0 }); LF.push({ kind = 'exp', name = 'exp', count = -40 });
ok(#q() == 0, 'never "+0", never a loss');

-- 2b. (r17p1) the game's own packet, as Onzozo's phone recorded it (tape 2026-12-09 10:54, an Eschan Worm): 0x02D actor
-- 785752 (Chocobogirl) param 640 message 8, and 3.2 s later its line; one float, never two
local function unhex(h) return (h:gsub('%x%x', function (c) return string.char(tonumber(c, 16)); end)); end
local REAL = unhex('2d0e5b0258fd0b0008001201d1050800800200000000000008000100');
fresh();
ok(LF.packet(REAL, 785752) and #q() == 1 and q()[1].kind == 'exp' and q()[1].count == 640, 'the real 0x02D: +640 EXP');
MOCK.clock = MOCK.clock + 3.2;
LF.text('Chocobogirl gains 640 experience points.', 'Chocobogirl');
ok(#q() == 1 and q()[1].count == 640, 'its line 3.2 s later: not counted again (' .. tostring(q()[1] and q()[1].count) .. ')');
fresh();
ok(LF.packet(REAL, 123456) and #q() == 0, 'the same packet for another character: none');
fresh();
LF.text('Chocobogirl gains 640 experience points.', 'Chocobogirl');
ok(#q() == 1 and q()[1].count == 640, 'the line alone (no packet): the fallback float');
-- the other two 0x02D of that kill (messages 697, 698): not points of ours, nothing
fresh();
LF.packet(unhex('2d0e5b0258fd0b0058fd0b00d105d1050c00000000000000b9020000'), 785752);
LF.packet(unhex('2d0e5b0258fd0b0058fd0b00d105d10597000000c8000000ba020000'), 785752);
ok(#q() == 0, 'messages 697 / 698 of the same kill: no float');
-- a chain (message 253: param 2 the chain) and limit / capacity
local function m2d(msg, p1, p2) return REAL:sub(1, 0x10) .. string.char(p1 % 256, math.floor(p1 / 256) % 256, 0, 0, p2 % 256, 0, 0, 0, msg % 256, math.floor(msg / 256), 0, 0); end
fresh();
LF.packet(m2d(253, 300, 3), 785752);
ok(#q() == 1 and q()[1].chain == 3 and q()[1].count == 300, 'message 253: +300 EXP Chain #3');
fresh();
LF.packet(m2d(371, 250, 0), 785752); LF.packet(m2d(735, 1200, 2), 785752);
local kk = {}; for _, e in ipairs(q()) do kk[e.kind] = e; end
ok(kk.limit and kk.limit.count == 250 and kk.cp and kk.cp.count == 1200 and kk.cp.chain == 2, 'messages 371 and 735: limit and capacity points');

-- 3. the layer in the four shapes, drawer open and shut: the bar in the capsule; nothing floats from values changing
local seen_lane = {};
for _, case in ipairs({ { 'cover', true }, { 'inner', true }, { 'cover_land', true }, { 'inner_land', true }, { 'cover', false }, { 'cover_land', false } }) do
    local sname, drawer = case[1], case[2];
    local scr = SCREENS[sname];
    local tag = sname .. (drawer and ' (pad drawer)' or ' (no drawer)');
    local O = { name = 'exp', drawer_model = drawer, float = true };
    REG.front = ''; REG.items = nil; MOCK.target_index, MOCK.my_status = 0, 0;
    Fl.bubbles = {}; Fl.pop = nil; Fl.cfg.expbar = nil; Fl.exp_pop_until = nil;
    fresh(); EB.reset();
    -- values changing with no line: zone-in, a job change, a level up, a level down: never a float
    for _, st in ipairs({ { mode = 'exp', lvl = 75, job = 'BST', cur = 0, need = 34000 }, { mode = 'exp', lvl = 75, job = 'BST', cur = 30000, need = 34000 },
                          { mode = 'exp', lvl = 37, job = 'WHM', cur = 100, need = 9000 }, { mode = 'limit', lvl = 99, job = 'WAR', cur = 4000, need = 10000 } }) do
        Fl.exp_mock = st; frame_float(scr, O); frame_float(scr, O);
    end
    ok(#q() == 0, tag .. ': no float from values changing (zone-in, job change, level)');
    for _, pv in ipairs({ { 'zero', 0 }, { 'mid', 0.46 }, { 'full', 0.97 } }) do
        Fl.exp_mock = { mode = 'exp', lvl = 75, job = 'BST', cur = math.floor(34000 * pv[2]), need = 34000 }; EB.reset();
        frame_float(scr, O); frame_float(scr, O);
        local cmv, gv = frame_float(scr, O);
        local r = Fl.exp_rect;
        local hx, hy, hw, hh;
        if (drawer) then hx, hy, hw, hh = Fl.home_rect_of(); else local j = Fl.job_handle_rect or { 0, 0, 0, 0 }; hx, hy, hw, hh = j[1], j[2] - 12, j[3], j[4] + 12; end
        ok(r ~= nil, tag .. ' ' .. pv[1] .. ': the bar is drawn');
        if (r) then
            ok(r[1] >= hx and r[1] + r[3] <= hx + hw and r[2] >= hy and r[2] + r[4] <= hy + hh, tag .. ': inside the home capsule / the handle');
            ok(math.abs(r.f - pv[2]) < 0.01, tag .. ' ' .. pv[1] .. ': the fill (' .. r.f .. ')');
            ok(not over(r, Fl.pad_handle) and not over(r, Fl.rest_rect) and not over(r, Fl.cluster_rect), tag .. ': off the handle, Rest and the cluster');
        end
        if (drawer) then pcall(save, ('r17p/expbar_%s_%s'):format(case[1], pv[1]), scr, cmv, gv); end
    end
    -- level 99 merit mode with the numbers up (the long press)
    Fl.exp_mock = { mode = 'limit', lvl = 99, job = 'WAR', cur = 6500, need = 10000, merits = 12, merit_max = 30 }; EB.reset();
    Fl.exp_pop_until = MOCK.clock + 100;
    frame_float(scr, O); frame_float(scr, O);
    local cmv, gv = frame_float(scr, O);
    local pr = Fl.exp_pop_rect;
    ok(pr ~= nil and pr[1] >= 0 and pr[1] + pr[3] <= scr.W and pr[2] >= 0, tag .. ': the numbers on screen');
    ok(pr and not over(pr, drawer and Fl.home_rect or Fl.job_handle_rect) and not over(pr, Fl.cluster_rect), tag .. ': the numbers off the capsule and the cluster');
    if (drawer) then pcall(save, ('r17p/expbar_%s_merit'):format(case[1]), scr, cmv, gv); end
    Fl.exp_pop_until = nil;
    -- /fullui expbar off
    Fl.cfg.expbar = false; frame_float(scr, O);
    ok(Fl.exp_rect == nil, tag .. ': /fullui expbar off hides it');
    Fl.cfg.expbar = nil;
    -- a burst: EXP (chain) + gil + two items; the lane out from the middle, clear of ours
    fresh();
    Fl.exp_mock = { mode = 'exp', lvl = 75, job = 'BST', cur = 21000, need = 34000 };
    LF.text('EXP chain #2! Rinna gains 1234 experience points.', me);
    LF.text('Rinna obtains 1,500 gil.', me);
    LF.push({ kind = 'obtain', name = 'Beehive Chip', id = 912 }); LF.push({ kind = 'pool', name = 'Bat Wing', id = 922 });
    frame_float(scr, O); frame_float(scr, O);
    MOCK.clock = MOCK.clock + 0.6;
    local cmb, gb = frame_float(scr, O);
    ok(#LF.rects == 4, tag .. ': the burst, four rows (' .. #LF.rects .. ')');
    local W = scr.W;
    local col = LF.col;
    local ccx = col and (col[1] + col[3] * 0.5) or W * 0.5;
    ok(math.abs(ccx - W * 0.5) >= W * 0.12, ('%s: the lane pulled out from the middle (its centre %.0f of %d)'):format(tag, ccx, W));
    seen_lane[tag] = ccx;
    for _, r in ipairs(LF.rects) do for _, av in ipairs(Fl.loot_avoid or {}) do ok(not over(r, av), ('%s: %s off what of ours it avoids (%d,%d %dx%d)'):format(tag, tostring(r.e.name), av[1], av[2], av[3], av[4])); end end
    for _, r in ipairs(LF.rects) do
        for _, o in ipairs({ { 'capsule', drawer and Fl.home_rect or Fl.job_handle_rect }, { 'pad handle', Fl.pad_handle }, { 'Rest', Fl.rest_rect }, { 'cluster', Fl.cluster_rect }, { 'bar', Fl.exp_rect } }) do
            ok(not over(r, o[2]), tag .. ': a row off the ' .. o[1]);
        end
    end
    pcall(save, ('r17p/burst_%s_%s'):format(case[1], drawer and 'drawer' or 'nodrawer'), scr, cmb, gb);
    -- with a game menu and its cluster up: no row over the cluster
    fresh();
    LF.push({ kind = 'exp', name = 'exp', count = 500 });
    REG.front = 'menu    query   '; REG.items = { name = 'menu    query   ', kind = 1 };
    frame_float(scr, O); frame_float(scr, O);
    for _, r in ipairs(LF.rects) do ok(not over(r, Fl.cluster_rect), tag .. ': a row off the menu\'s cluster'); end
    REG.front = ''; REG.items = nil;
    MOCK.clock = MOCK.clock + 10; frame_float(scr, O);
end
Fl.exp_mock = nil;
ok(#ERRORS == 0, 'no guarded errors: ' .. table.concat(ERRORS, ' | '));
io.stdout:write(('check_exp: %d checks, %d failed\n'):format(checks, bad));
os.exit(bad == 0 and 0 or 1);
]==];
local chunk = assert(loadstring(src:sub(1, cut) .. body, '=check_exp'));
arg = { [0] = HERE .. '/run.lua', STAGE, (os.getenv('EXP_OUT') or ((os.getenv('TMPDIR') or '/tmp') .. '/fullui_exp')) };
chunk();
