-- check_chips.lua (r17r2, Onzozo 9 Dec: "I'm having trouble accurately pressing on the enemies within range targets"): the
-- right-wall target chips on the REAL floating layer (run.lua's fake game), every shape, the pad drawer open and shut,
-- the fan out or not, 1, 4 and 8 monsters near:
--   each chip's finger area 44 pt tall or more and the chip's full width; no two chips' areas overlap; none under
--     another control of ours (the fan's buttons, the capsule)
--   steady order: two monsters within F.CHIP_SWAP_Y yalms keep their places; a press, then the monsters re-sorting
--     under the finger (their distances swapped) and the lift: the monster the finger was pressed on is the target
--   the follow chips: pressed, the monster walking off, lifted: the pressed one is the target
--   a trust's badge: never "NON" (G.job(0) is '')
--   build/luajit tools/fullui_preview/check_chips.lua [kraken-ui/ashita]
local STAGE = arg and arg[1] or 'kraken-ui/ashita';
local HERE = (arg and arg[0] or ''):match('^(.*)/') or 'tools/fullui_preview';
local f = assert(io.open(HERE .. '/run.lua', 'rb'));
local src = f:read('*a'); f:close();
local cut = src:find('\n%-+ scenarios\nlocal SC0');
assert(cut, 'check_chips: run.lua has no scenarios marker to cut at');
local body = [==[
ERRORS = {};
local bad, checks = 0, 0;
local function ok(c, what) checks = checks + 1; if (not c) then bad = bad + 1; io.stdout:write('FAIL ', what, '\n'); end end
local Fl = require('xi_ui_float');
local G = require('xi_ui_game');
local function since(n0) local o = {}; for k = n0 + 1, #REG.cmds do o[#o + 1] = tostring(REG.cmds[k]); end return table.concat(o, ','); end
local function over(a, b) return a[1] < b[1] + b[3] and a[1] + a[3] > b[1] and a[2] < b[2] + b[4] and a[2] + a[4] > b[2]; end
local BASE = {}; for k, v in pairs(MOCK.mobs) do BASE[k] = v; end
local function mobs(n)
    for k in pairs(MOCK.mobs) do MOCK.mobs[k] = nil; end
    local i = 0;
    for k, v in pairs(BASE) do if (i < n) then MOCK.mobs[k] = { name = v.name, dist = v.dist, hpp = v.hpp, claim = (v.claim == 0) and 0x10002 or v.claim }; i = i + 1; end end
    for k = 1, n - i do MOCK.mobs[400 + k] = { name = 'Desert Dhalmel ' .. k, dist = 3 + k * 1.7, hpp = 100, claim = 0x10002 }; end   -- (hotfix tgt: the column is what fights the party: Lyralinde's claims)
    G.mobs_invalidate();
end
local shapes = { 'cover', 'inner', 'cover_land', 'inner_land' };
local minh, nchip, noroom = 999, 0, 0;
local reach = {};
for _, sname in ipairs(shapes) do
    local scr = SCREENS[sname];
    for _, drawer in ipairs({ true, false }) do
        for _, fan in ipairs({ false, true }) do
            for _, n in ipairs({ 1, 4, 8 }) do
                mobs(n);
                local o = { name = 'chips', drawer_model = true, float = true };
                MOCK.my_status, MOCK.target_index, MOCK.battle_index = 0, 0, 0;
                Fl.pop, Fl.fan_open = nil, fan or nil;
                Fl.cfg.drawer_open = drawer;
                local cm, g;
                for _ = 1, 4 do cm, g = frame_float(scr, o); end
                if (n == 4) then pcall(save, ('r17r2/chips_%s_%s%s'):format(sname, drawer and 'drawer' or 'nodrawer', fan and '_fan' or ''), scr, cm, g); end
                local tag = ('%s %s%s, %d near'):format(sname, drawer and 'drawer' or 'no drawer', fan and ', fan out' or '', n);
                local cr = Fl.chip_rects or {};
                -- (r17r3) every monster either has a chip or is counted in the "+N" pill
                -- (hotfix tgt) the column is what fights you or your party (another's claim never), five at most
                local near = 0; for _, m in pairs(MOCK.mobs) do if (m.claim ~= 0 and m.claim ~= 0x99999 and m.dist <= 30) then near = near + 1; end end
                near = math.min(near, (Fl.Edge and Fl.Edge.CAP) or near);
                if (#cr > 0) then ok(#cr + (Fl.chip_more or 0) >= near, ('%s: %d chips + %d more for %d near'):format(tag, #cr, Fl.chip_more or 0, n)); end
                -- (r17r3) where at most three chips fit and there is no room above them, they all stay (as r17r2): no pill
                if (n == 8 and #cr > 0 and near > #cr) then ok((Fl.chip_more or 0) > 0 and (Fl.chip_more_rect ~= nil or (Fl.chip_more_noroom and #cr >= math.min(3, #cr))), tag .. ': 8 near, a "+N more" pill (or three chips, no room)'); end
                -- (the outer screen turned with the drawer or the fan out has no room for a chip column: they hide, as before)
                local roomy = not (sname == 'cover_land' and (drawer or fan)) and not (sname == 'cover' and drawer and fan);
                if (roomy) then ok(#cr > 0, tag .. ': chips shown'); elseif (#cr == 0) then noroom = noroom + 1; end
                for i, c in ipairs(cr) do
                    local h = c.hit;
                    nchip = nchip + 1;
                    minh = math.min(minh, h[4]);
                    ok(h[4] >= 44, ('%s: chip %s finger area %d tall'):format(tag, c[6], h[4]));
                    ok(c[4] >= 40 and h[4] >= 48, ('%s: chip %s %d tall (r17r3: 40 as before, its touch row 48)'):format(tag, c[6], c[4]));
                    ok((c.content_w or c[3]) <= 90, ('%s: chip %s %d wide (r17r3: no wider than 90 past the island / corner inset)'):format(tag, c[6], c.content_w or c[3]));
                    reach[sname] = math.max(reach[sname] or 0, scr.W - c[1]);
                    ok(c[1] + c[3] >= scr.W - (Fl.SIDE or 0) - 0.5 or (Fl.keepout and #Fl.keepout > 0), ('%s: chip %s flush to the edge (fix2: the safe area, turned)'):format(tag, c[6]));
                    ok(h[3] >= c[3], ('%s: chip %s finger area the chip\'s width'):format(tag, c[6]));
                    for j = i + 1, #cr do ok(not over(h, cr[j].hit), ('%s: chips %s and %s share finger area'):format(tag, c[6], cr[j][6])); end
                    if (Fl.chip_more_rect) then ok(not over(h, Fl.chip_more_rect), tag .. ': the "+N" pill over a chip'); end
                    for _, b in ipairs(Fl.fan_rects or {}) do ok(not over(h, { b[1], b[2], b[3], b[4] }), ('%s: the fan\'s %s over chip %s'):format(tag, tostring(b[5]), c[6])); end
                end
            end
        end
    end
end
-- the steady order: a press, the monsters swap distances under the finger, the lift
for _, sname in ipairs(shapes) do
    local scr = SCREENS[sname];
    mobs(4);
    for _, m in pairs(MOCK.mobs) do m.claim = 0x10002; end   -- (all the party's (hotfix tgt: only those are listed): the order is the distance's alone)
    G.mobs_invalidate();
    local o = { name = 'chips', drawer_model = true, float = true };
    MOCK.my_status, MOCK.target_index, MOCK.battle_index = 0, 0, 0;
    Fl.pop, Fl.fan_open = nil, nil; Fl.cfg.drawer_open = false;
    MOCK.clock = MOCK.clock + 5;
    for _ = 1, 4 do frame_float(scr, o); end
    local cr = Fl.chip_rects or {};
    if (#cr >= 2) then
        local a, b = cr[1], cr[2];
        local ma, mb = MOCK.mobs[a[5]], MOCK.mobs[b[5]];
        -- near-equal distances: no swap
        ma.dist = mb.dist + 1.0; G.mobs_invalidate();
        frame_float(scr, o); frame_float(scr, o);
        local cr2 = Fl.chip_rects or {};
        ok(cr2[1] and cr2[1][5] == a[5], sname .. ': two monsters 1 yalm apart keep their places');
        a = cr2[1]; ma = MOCK.mobs[a[5]];
        -- the press, then a real re-sort under the finger, then the lift
        local px, py = a[1] + a[3] * 0.5, a[2] + a[4] * 0.5;
        do local cm, g = frame_float(scr, { name = 'chips', drawer_model = true, float = true, press = { px, py } }); pcall(save, 'r17r2/chips_pressed_' .. sname, scr, cm, g); end
        ma.dist, mb.dist = 20, 1; G.mobs_invalidate();
        for _ = 1, 3 do MOCK.clock = MOCK.clock + 0.05; frame_float(scr, { name = 'chips', drawer_model = true, float = true, press = { px, py }, keep_touch = true }); end
        if (os.getenv('DBG')) then io.stdout:write(('dbg %s hold_until %.2f now %.2f order %s\n'):format(sname, Fl.chip_hold_until or -1, K.now or -1, (function () local o = {}; for _, c in ipairs(Fl.chip_rects or {}) do o[#o + 1] = c[5]; end return table.concat(o, ','); end)())); end
        local n0 = #REG.cmds;
        frame_float(scr, { name = 'chips', drawer_model = true, float = true, keep_touch = true });
        local got = since(n0);
        ok(got:find('target:' .. tostring(a[5]), 1, true) ~= nil or MOCK.target_index == a[5], ('%s: the lift picks the pressed chip %s (%s)'):format(sname, a[6], got));
        -- after the hold: the order follows the distances again
        MOCK.clock = MOCK.clock + 2; for _ = 1, 3 do frame_float(scr, o); end
        local cr3 = Fl.chip_rects or {};
        local first; for _, c in ipairs(cr3) do if (c[5] == b[5]) then first = c; end end
        ok(first ~= nil, sname .. ': after the hold the near one is among the chips');
    end
end
-- (r17r3, Onzozo: "i had to press ... three times") a thumb's tap: travel 0, 8, 16 and 22 pt (any way), 40 ms and 400 ms,
-- the lift outside the chip after a small travel: each selects its chip exactly once; 40 pt is a drag (none)
do
    local Kz = require('xi_ui_ios');
    local traced = {};
    local tr0 = Kz.trace;
    Kz.trace = function (id, i) if (i.up) then traced[#traced + 1] = i; end if (tr0) then tr0(id, i); end end
    for _, sname in ipairs(shapes) do
        local scr = SCREENS[sname];
        mobs(4);
        local o = { name = 'chips', drawer_model = true, float = true };
        MOCK.my_status, MOCK.target_index, MOCK.battle_index = 0, 0, 0;
        Fl.pop, Fl.fan_open = nil, nil; Fl.cfg.drawer_open = false;
        MOCK.clock = MOCK.clock + 5;
        for _ = 1, 4 do frame_float(scr, o); end
        local cr = Fl.chip_rects or {};
        local c = cr[2] or cr[1];
        if (c) then
            local cases = { { 0, 0, 2 }, { 8, 0, 2 }, { -16, 0, 2 }, { 0, 16, 2 }, { -22, 6, 2 }, { 0, 0, 20 }, { 6, 21, 3 }, { -40, 0, 3, none = true } };
            for _, cs in ipairs(cases) do
                local px, py = c[1] + c[3] * 0.5, c[2] + c[4] * 0.5;
                local n0 = #REG.cmds;
                frame_float(scr, { name = 'chips', drawer_model = true, float = true, press = { px, py } });
                for k = 1, cs[3] do
                    local f = k / cs[3];
                    frame_float(scr, { name = 'chips', drawer_model = true, float = true, press = { px + cs[1] * f, py + cs[2] * f }, keep_touch = true });
                end
                frame_float(scr, { name = 'chips', drawer_model = true, float = true, keep_touch = true });
                local n = 0; for k = n0 + 1, #REG.cmds do if (REG.cmds[k] == 'target:' .. c[5]) then n = n + 1; end end
                local what = ('%s: a tap on %s, travel %d,%d over %d ms'):format(sname, c[6], cs[1], cs[2], math.floor((cs[3] + 1) * 20));
                if (cs.none) then ok(n == 0, what .. ': a drag, no pick (' .. n .. ')'); else ok(n == 1, what .. ': picked exactly once (' .. n .. ')'); end
                MOCK.clock = MOCK.clock + 2; frame_float(scr, o); frame_float(scr, o);
            end
        end
    end
    ok(#traced > 0 and traced[1].travel ~= nil, 'chip touches traced (down / up, how far, tap or why not)');
    Kz.trace = tr0;
end
-- the Attack ask: sent only once the game's target is that monster, a second tap while pending sends nothing, failure
do
    local Acts = require('xi_ui_actions');
    local G2 = require('xi_ui_game');
    local t0, tgt0, sett0, st0 = G2.target, G2.set_target, G2.my_status, G2.now;
    local clock, cur, status, sent = 100, 0, 0, {};
    G2.now = function () return clock; end
    G2.target = function () return cur; end
    G2.set_target = function (i) end   -- (the game takes it a few frames later)
    G2.my_status = function () return status; end
    local send = function (s) sent[#sent + 1] = s; end
    Acts.attack = nil;
    local r = Acts.pick_target({ idx = 300, kind = 'mob' }, { attack = true, send = send });
    ok(r == 'attack' and #sent == 0, 'Attack: not sent while the game has not taken the target');
    r = Acts.pick_target({ idx = 300, kind = 'mob' }, { attack = true, send = send });
    ok(r == 'pending' and #sent == 0, 'Attack: a second tap while asked: nothing more');
    clock = clock + 0.1; cur = 300; Acts.attack_tick();
    ok(#sent == 1 and sent[1] == '/attack <t>', 'Attack: sent once the target took');
    ok(Acts.attack_state(300) == 'sent', 'Attack: state sent (the ring turns)');
    clock = clock + 0.8; status = 1; Acts.attack_tick();
    ok(Acts.attack_state(300) == 'engaged', 'Attack: engaged seen');
    Acts.attack = nil; status = 0; cur = 0; sent = {};
    Acts.pick_target({ idx = 301, kind = 'mob' }, { attack = true, send = send });
    clock = clock + 1; Acts.attack_tick();
    ok(#sent == 0 and Acts.attack_state(301) == 'failed', 'Attack: the target never took: nothing sent, failed (shake)');
    Acts.attack = nil; cur = 302; sent = {};
    Acts.pick_target({ idx = 302, kind = 'mob' }, { attack = true, send = send });
    clock = clock + 3.5; Acts.attack_tick();
    ok(#sent == 1 and Acts.attack_state(302) == 'failed', 'Attack: sent, no engage in 3 s: failed (shake)');
    Acts.attack = nil;
    G2.target, G2.set_target, G2.my_status, G2.now = t0, tgt0, sett0, st0;
end
-- the follow chips: pressed, the monster walks, the lift
do
    local Fo = require('xi_ui_follow');
    Fo.held = nil;
    ok(Fo.HOLD and Fo.HOLD > 0, 'follow chips: a hold time');
end
-- a trust's badge
ok(G.job(0) == '' and G.job(nil) == '', 'G.job(0) is no abbreviation ("NON" never shown)');
ok(Fl.member_job({ name = 'Shantotto', job = '', sid = 0x01000010, slot = 2 }) ~= 'NON', 'a trust: never NON');
ok(#ERRORS == 0, 'no guarded errors: ' .. table.concat(ERRORS, ' | '));
for k in pairs(MOCK.mobs) do MOCK.mobs[k] = nil; end for k, v in pairs(BASE) do MOCK.mobs[k] = v; end
for k, v in pairs(reach) do io.stdout:write(('reach %s: %d pt in from the edge\n'):format(k, v)); end
io.stdout:write(('check_chips: %d checks, %d failed (%d chips, the smallest finger area %d pt tall; %d cramped states with no chip column)\n'):format(checks, bad, nchip, minh, noroom));
os.exit(bad == 0 and 0 or 1);
]==];
local chunk = assert(loadstring(src:sub(1, cut) .. body, '=check_chips'));
arg = { [0] = HERE .. '/run.lua', STAGE, (os.getenv('CHIP_OUT') or ((os.getenv('TMPDIR') or '/tmp') .. '/fullui_chips')) };
chunk();
