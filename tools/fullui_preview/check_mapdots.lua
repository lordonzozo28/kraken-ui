-- check_mapdots.lua (fullui-map): the Map page's dots against the game's own arrow. tools/fullui_map/arrow_vectors.txt is
-- written by tests/fullui_mapdat_test.c from the client's map table (FFXiMain.dll) and fu_map_point (the arrow function
-- 0x101f8b80 as disassembled); here the page's P.to_px, fed the calibration xi.ui.map_image gives (fu_map_calib), must land
-- on the same pixel, and its grid square must be the game's <pos> one.
--   build/luajit tools/fullui_preview/check_mapdots.lua
package.path = 'kraken-ui/ashita/addons/libs/?.lua;' .. package.path;
local zero = setmetatable({}, { __index = function () return 0; end });
package.loaded['xi_ui_ios'] = setmetatable({ C = zero, T = zero, R = zero }, { __index = function () return function () return nil; end end });
package.loaded['imgui'] = {};
local P = require('xi_ui_map');
local bad, n = 0, 0;
for line in io.lines('tools/fullui_map/arrow_vectors.txt') do
    local z, f, sc, offx, offy, grp, ki, x, y, px, py = line:match('^(%S+) (%S+) (%S+) (%S+) (%S+) (%S+) (%S+) (%S+) (%S+) (%S+) (%S+)$');
    if (z) then
        sc, offx, offy, x, y, px, py = tonumber(sc), tonumber(offx), tonumber(offy), tonumber(x), tonumber(y), tonumber(px), tonumber(py);
        local k = sc * 0.2;
        local m = { ox = 0.5 - offx, oy = -0.5 - offy, sx = k, sy = -k };   -- (fu_map_calib)
        local gx, gy = P.to_px(m, x, y);
        n = n + 1;
        if (math.abs(gx - px) > 1e-3 or math.abs(gy - py) > 1e-3) then bad = bad + 1; print(('FAIL %s/%s (%g, %g): page %g, %g; game %d, %d'):format(z, f, x, y, gx, gy, px, py)); end
        -- the grid: the game's <pos> square ("(%c-%d)", 0x101f8c10): 'A' + (px - 16) / 32, (py - 16) / 32 + 1
        local want = (px >= 16 and py >= 16 and px < 496 and py < 496) and ('%s-%d'):format(string.char(65 + math.floor((px - 16) / 32)), math.floor((py - 16) / 32) + 1) or nil;
        if (P.grid(gx, gy) ~= want) then bad = bad + 1; print(('FAIL grid %s/%s: %s, wanted %s'):format(z, f, tostring(P.grid(gx, gy)), tostring(want))); end
    end
end
print(('check_mapdots: %d points from the game\'s arrow, %d failed'):format(n, bad));
os.exit((bad == 0 and n >= 40) and 0 or 1);
