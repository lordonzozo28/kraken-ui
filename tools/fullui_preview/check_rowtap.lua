-- check_rowtap.lua - (r17g) a direct tap on a game window's rows (xi_ui_rowtap): rows placed through the menus' map; the
-- first tap the cursor, a second (or one on the highlighted row) chooses; and the host binds it (fu_guard, its own test).
--   build/luajit tools/fullui_preview/check_rowtap.lua kraken-ui/ashita
local stage = arg[1] or 'kraken-ui/ashita';
package.path = stage .. '/addons/libs/?.lua;' .. package.path;
local RT = require('xi_ui_rowtap');
local ok, fails = 0, 0;
local function check(c, what) if (c) then ok = ok + 1; else fails = fails + 1; print('FAIL: ' .. what); end end
local function near(a, b) return math.abs(a - b) < 0.01; end
-- the host's shape: rows in the array part, rects in the layer's pixels (668 x 950)
local t = { name = 'menu    rem4li2', { item = 1, x0 = 16, y0 = 300, x1 = 200, y1 = 320, cursor = true }, { item = 2, x0 = 16, y0 = 320, x1 = 200, y1 = 340 },
    { item = 3, x0 = 16, y0 = 340, x1 = 200, y1 = 360 } };
-- the whole layer over the whole picture
local mm = { x0 = 0, y0 = 0, x1 = 1, y1 = 1, u0 = 0, v0 = 0, u1 = 1, v1 = 1, mw = 668, mh = 950, seen = true };
local r = RT.rows(t, mm, 334, 475);
check(#r == 3, 'three rows placed');
check(near(r[2].x, 8) and near(r[2].y, 160) and near(r[2].w, 92) and near(r[2].h, 10), 'row 2 at half scale');
-- the layer drawn on the picture's lower half only (portrait: the band below)
local mm2 = { x0 = 0, y0 = 0.5, x1 = 1, y1 = 1, u0 = 0, v0 = 0, u1 = 1, v1 = 1, mw = 668, mh = 950 };
local r2 = RT.rows(t, mm2, 668, 950);
check(near(r2[1].y, 475 + 300 * 0.5), 'row 1 through a half-height map');
-- a crop of the layer (u0..u1): the part shown fills the picture
local mm3 = { x0 = 0, y0 = 0, x1 = 1, y1 = 1, u0 = 0, v0 = 0.25, u1 = 0.5, v1 = 0.75, mw = 668, mh = 950 };
local r3 = RT.rows(t, mm3, 668, 950);
check(near(r3[1].x, 32) and near(r3[1].y, (300 / 950 - 0.25) / 0.5 * 950), 'row 1 through a crop');
check(#RT.rows(t, { mw = 0, mh = 0 }, 100, 100) == 0, 'no map: no rows');
check(#RT.rows({ name = 'x', rows = { { item = 1, x0 = 0, y0 = 0, x1 = 9, y1 = 9 } } }, mm, 100, 100) == 0, 'rows in t.rows are not the host\'s shape');
-- taps
local st = {};
check(RT.tap(st, 'rem4li2', r[2], 10) == true, 'first tap on row 2: the cursor only');
check(RT.tap(st, 'rem4li2', r[2], 11) == false, 'second tap on row 2: chosen');
check(RT.tap(st, 'rem4li2', r[3], 12) == true, 'then row 3: the cursor');
check(RT.tap(st, 'rem4li2', r[2], 12.5) == true, 'row 2 again after another: the cursor');
check(RT.tap(st, 'rem4li2', r[1], 13) == false, 'a tap on the highlighted row: chosen at once');
check(RT.tap(st, 'rem4li2', r[3], 20) == true and RT.tap(st, 'rem4li2', r[3], 25) == true, 'a second tap after 4 s: the cursor again');
check(RT.tap(st, 'other', r[3], 25.5) == true, 'another window: the cursor first');
print(('%d ok, %d failed'):format(ok, fails));
os.exit(fails == 0 and 0 or 1);
