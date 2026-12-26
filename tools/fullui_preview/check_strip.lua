-- check_strip.lua (strip, Onzozo 9 Dec: "for horizontal, maybe it's just a bottom 1/6 of the screen"): the band's half of
-- Touch Controller's strip along a turned screen's foot (host/touch.c layout_strip, host/fu_strip.h):
--   xi_strip's grid: one row of tiles at least 44 points across, the same numbers as fu_strip_grid
--     (tests/fullui_strip_test.c checks the C side with these)
--   installed into an xi_land table: every function xi_land's own while the host says no strip (portrait, layout B,
--     the L5 panel: nothing changed), the row while it says strip; a page of more than a row cut into rows (subs), the
--     closers' dots, the burst nodules at the picture's foot
--   the staged xi_band.lua's draw_band in the strip: twelve tiles, the first row's eight at the band's width, the
--     rest on the next swipe (K.fan_step), the bar's dots one a row; the staged band addons' strip paths load
--   build/luajit tools/fullui_preview/check_strip.lua [kraken-ui/ashita]
local STAGE = arg and arg[1] or 'kraken-ui/ashita';
local HERE = (arg and arg[0] or ''):match('^(.*)/') or 'tools/fullui_preview';
local bad, checks = 0, 0;
local function ok(c, what) checks = checks + 1; if (not c) then bad = bad + 1; io.stdout:write('FAIL ', what, '\n'); end end

local clock = 100.0;
local function tick() clock = clock + 0.01; end
local strip_on = false;
local function fresh_env()
    local env = setmetatable({}, { __index = _G });
    env.os = setmetatable({ clock = function () return clock; end }, { __index = os });
    env.xi = { panel = { land_strip = function () return strip_on; end } };
    return env;
end
local function load_strip(env)
    local f = assert(loadfile(STAGE .. '/addons/libs/xi_strip.lua'));
    setfenv(f, env);
    return f();
end

-- 1. the grid (fu_strip_grid's numbers)
local S = load_strip(fresh_env());
local c, r, cw, ch = S.grid(401, 80);
ok(c == 8 and r == 1 and cw == 47 and ch == 58, ('grid 401 x 80 (inner): %d x %d of %d x %d'):format(c, r, cw, ch));
c, r, cw, ch = S.grid(188, 68);
ok(c == 4 and cw == 44 and ch == 55, ('grid 188 x 68 (cover): %d of %d x %d'):format(c, cw, ch));
ok(select(1, S.grid(30, 68)) == 1 and select(1, S.grid(2000, 68)) == 10, 'grid: one tile at least, ten at most');
for _, w in ipairs({ 44, 90, 140, 188, 260, 348, 401, 520 }) do
    local cc, _, ww = S.grid(w, 70);
    ok(ww >= 44 and cc * ww + (cc - 1) * 3 <= w, 'grid ' .. w .. ': tiles at least 44, inside the width');
end

-- 2. installed on an xi_land table
local function fake_land()
    local L = { BAR = 22, FONT = 0.52, calls = {} };
    local function rec(n) return function (...) L.calls[#L.calls + 1] = n; return 'own:' .. n; end end
    for _, n in ipairs({ 'begin', 'cell', 'finish', 'active', 'round', 'subs', 'seen', 'mark_closer', 'closer_recent', 'nodules' }) do L[n] = rec(n); end
    L.on = function () return true; end
    L.fan = function () return false; end
    return L;
end
do
    local env = fresh_env();
    local S2 = load_strip(env);
    local L = fake_land();
    S2.install(L);
    S2.install(L);   -- (twice: once)
    strip_on = false; tick();
    L.calls = {};
    L.begin(0, 0, 401, 80, 1, 1);
    local a = L.cell(); L.finish();
    ok(a == 'own:cell' and table.concat(L.calls, ',') == 'begin,cell,finish', 'no strip: xi_land\'s own begin / cell / finish (' .. table.concat(L.calls, ',') .. ')');
    ok(L.subs(1) == 'own:subs' and L.nodules(678, 466, true) == 'own:nodules', 'no strip: its own subs and nodules');
    strip_on = true; tick();
    L.calls = {};
    L.begin(10, 20, 401, 80, 'p1', 1);
    ok(L.active() == true and L.round() == false, 'strip: active, never round');
    local cells = {};
    for i = 1, 12 do local x, y, w, h = L.cell(); cells[i] = { x, y, w, h }; end
    L.finish();
    ok(#L.calls == 0, 'strip: none of xi_land\'s own called (' .. table.concat(L.calls, ',') .. ')');
    ok(cells[1][1] == 10 and cells[2][1] == 10 + 50 and cells[8][1] == 10 + 7 * 50 and cells[1][3] == 47 and cells[1][4] == 58,
        'strip: the first eight in a row of 47 x 58');
    ok(cells[1][2] == 20 + 11 and cells[8][2] == cells[1][2], 'strip: one row, centred in the height');
    ok(cells[9][1] == false and cells[12][1] == false, 'strip: past the row, not drawn (false)');
    ok(L.subs('p1') == 2 and L.seen('p1') == 12, 'strip: twelve tiles are two rows to swipe');
    L.begin(10, 20, 401, 80, 'p1', 2);
    local x9 = L.cell();
    for _ = 10, 12 do L.cell(); end
    L.finish();
    ok(x9 == false, 'strip, the second row: the first eight not drawn');
    L.begin(10, 20, 401, 80, 'p1', 2);
    for _ = 1, 8 do L.cell(); end
    local x, y, w = L.cell();
    L.mark_closer();
    L.finish();
    ok(x == 10 and w == 47, 'strip, the second row: tile nine first');
    ok(L.closer_recent('p1', 2) == true and L.closer_recent('p1', 1) == false, 'strip: a closer\'s row remembered');
    local nx, ny, nw, nh = L.nodules(678, 366, true);
    ok(ny + nh == 366 and nx > 0 and nw > 0, 'strip: the burst nodules at the picture\'s foot');
    strip_on = false; tick();
    ok(L.subs('p1') == 'own:subs', 'the strip gone: xi_land\'s own again');
end

-- 3. the staged xi_band's draw_band in the strip
do
    local B = dofile(HERE .. '/band_real.lua');
    local zones = {};
    local function emit(kind, ...) if (kind == 'zone') then zones[#zones + 1] = { ... }; end end
    local FONTW = dofile(HERE .. '/fontw.lua');
    local function textw(s, wt) local t = FONTW[wt] or FONTW.bold; local ww = 0; for i = 1, #s do ww = ww + (t[s:byte(i)] or 10); end return ww; end
    local st0 = {};
    local env, imgui = B.make_env(emit, textw, false, st0);
    env.os = setmetatable({ clock = function () return clock; end }, { __index = os });
    env.xi.panel.land_strip = function () return strip_on; end
    local released, drag = false, 0;
    imgui.PushClipRect = function () end; imgui.PopClipRect = function () end;
    imgui.IsMouseReleased = function () return released; end
    imgui.GetMouseDragDelta = function () return drag, 0; end
    imgui.GetIO = function () return { DisplaySize = { 401, 112 } }; end
    local dots = {};
    local XL = { BAR = 22, FONT = 0.52, on = function () return true; end, fan = function () return false; end,
        bar = function (dl, x, y, w, n, cur) dots = { n = n, cur = cur }; return y + 22; end, fit = function (s) return s; end,
        begin = function () end, cell = function () return nil; end, finish = function () end, active = function () return false; end,
        round = function () return false; end, subs = function () return 1; end, seen = function () return nil; end,
        mark_closer = function () end, closer_recent = function () return false; end, nodules = function () end,
        matte = function () return false; end, matte_gap = function () return 0, 0, 60; end, matte_edges = function () return nil; end };
    local base = env.require;
    local SX;
    env.require = function (n)
        if (n == 'xi_land') then return XL; end
        if (n == 'xi_strip') then SX = SX or B.load_in(STAGE .. '/addons/libs/xi_strip.lua', env); return SX; end
        return base(n);
    end
    local okk, K = pcall(B.load_in, STAGE .. '/addons/libs/xi_band.lua', env);
    ok(okk and type(K) == 'table', 'xi_band loads with xi_strip: ' .. tostring(okk and '' or K));
    if (okk) then
        ok(XL.__strip ~= nil, 'xi_band installed the strip into xi_land');
        env.imgui = imgui;
        imgui.GetWindowDrawList = function () return B.proxy(function () end, 0, 0, 1, imgui); end
        local pages = { { name = 'One', draw = function (dl, x, y, w, rh, st)
            for i = 1, 12 do K.tile(dl, '##s' .. i, x, y, 40, rh, { label = 'Tile ' .. i }); end
        end } };
        strip_on = true; tick();
        local stt = { tp = 1000, tp_bonus = 0, now = 100, pulse = 0 };
        local function frame() zones = {}; imgui.SetCursorScreenPos({ 6, 4 }); K.draw_band(401, 104, stt, pages, {}); tick(); end
        frame(); frame();   -- (the second knows the page's count)
        ok(#zones == 8, 'draw_band in the strip: eight tiles drawn (' .. #zones .. ')');
        if (#zones == 8) then
            local p1, s1, p8, s8 = zones[1][2], zones[1][3], zones[8][2], zones[8][3];   -- (emit: id, pos, size)
            ok(s1[1] >= 44 and s1[2] >= 44 and p1[2] == p8[2] and p8[1] + s8[1] <= 6 + 401, ('draw_band: one row of tiles 44 or more inside the band (%gx%g, last ends %g)'):format(s1[1], s1[2], p8[1] + s8[1]));
        end
        ok(dots.n == 2 and dots.cur == 1, 'draw_band: the bar\'s dots, one a row (' .. tostring(dots.n) .. ', ' .. tostring(dots.cur) .. ')');
        released, drag = true, -80;   -- a swipe to the left: the next row
        frame();
        released, drag = false, 0;
        frame();
        ok(#zones == 4 and dots.cur == 2, 'a swipe: the second row, the four left (' .. #zones .. ', dot ' .. tostring(dots.cur) .. ')');
        strip_on = false; tick();
        frame();
        ok(K.fan_step(K.P, 1, 0) == nil, 'no strip: fan_step as before (nil)');
    end
end

-- 4. the band addons that draw their own pages: their strip path is xi_band's (fan_step / fan_dots, XL.begin's sub)
for _, b in ipairs({ 'meleeband', 'bardband', 'geoband', 'archmage' }) do
    local f = io.open(STAGE .. '/addons/' .. b .. '/' .. b .. '.lua', 'rb');
    local src = f and f:read('*a') or '';
    if (f) then f:close(); end
    ok(src:find('KB.fan_step(P', 1, true) and src:find('XL.begin(px, y, w, avail, i, fsub)', 1, true) or src:find('fsub', 1, true),
        b .. ': pages by fan_step (the strip\'s rows come with it)');
end

io.stdout:write(('check_strip: %d checks, %d failed\n'):format(checks, bad));
os.exit(bad == 0 and 0 or 1);
