-- check_floaticons_centre.lua (floaticons): the painted floating-text icons sit 16-20 pt beside text, so each must look
-- centred in its square: every addons/fullui/art/fi_*.png that xi_ui_floaticons names is a 96 px RGBA picture, its
-- alpha's centre of mass within 6% of the cell's centre, nothing opaque on its outer 1 px (an even margin), and it
-- covers enough of its square to read (alpha area 25%..85%). The PNGs are read here with the system's zlib (ffi):
-- preview tooling only.
--   build/luajit tools/fullui_preview/check_floaticons_centre.lua [kraken-ui/ashita]
local STAGE = arg and arg[1] or 'kraken-ui/ashita';
package.path = STAGE .. '/addons/libs/?.lua;' .. package.path;
local HERE = (arg and arg[0] or ''):match('^(.*)/') or 'tools/fullui_preview';
local png_rgba = dofile(HERE .. '/png_read.lua');
local function png_alpha(path)
    local w, h, px = png_rgba(path);
    if (w == nil) then return nil, h; end
    return w, h, function (x, y) return select(4, px(x, y)); end;
end
package.loaded['xi_ui_ios'] = package.loaded['xi_ui_ios'] or { C = {}, alpha = function (c, a) return a; end };   -- (the registry alone: no ImGui here)
local Fi = require('xi_ui_floaticons');
local bad, n = 0, 0;
local function fail(m) bad = bad + 1; io.stdout:write('FAIL ', m, '\n'); end
local worst, worst_name = 0, '';
for _, cat in ipairs(Fi.ORDER) do
    local pic = Fi.CAT[cat][1];
    local path = STAGE .. '/addons/' .. Fi.DIR .. pic .. '.png';
    local w, h, A = png_alpha(path);
    if (w == nil) then fail(pic .. ': ' .. tostring(h));
    else
        n = n + 1;
        if (w ~= 96 or h ~= 96) then fail(('%s: %dx%d, not 96 px'):format(pic, w, h)); end
        local sum, sx, sy, area, edge = 0, 0, 0, 0, 0;
        for y = 0, h - 1 do for x = 0, w - 1 do
            local a = A(x, y);
            if (a > 0) then
                sum, sx, sy = sum + a, sx + a * (x + 0.5), sy + a * (y + 0.5);
                if (a > 128) then area = area + 1; end
                if ((x == 0 or y == 0 or x == w - 1 or y == h - 1) and a > 40) then edge = edge + 1; end
            end
        end end
        if (sum == 0) then fail(pic .. ': empty');
        else
            local dx, dy = (sx / sum - w * 0.5) / w, (sy / sum - h * 0.5) / h;
            local off = math.sqrt(dx * dx + dy * dy);
            if (off > worst) then worst, worst_name = off, pic; end
            if (math.abs(dx) > 0.06 or math.abs(dy) > 0.06) then fail(('%s: off centre by %.1f%%, %.1f%%'):format(pic, dx * 100, dy * 100)); end
            if (edge > 0) then fail(pic .. ': opaque on its outer edge (' .. edge .. ' px): no even margin'); end
            local cover = area / (w * h);
            if (cover < 0.25 or cover > 0.85) then fail(('%s: covers %.0f%% of its square'):format(pic, cover * 100)); end
        end
    end
end
print(('check_floaticons_centre: %d icons, worst centre offset %.1f%% (%s), %s'):format(n, worst * 100, worst_name, bad == 0 and 'PASS' or (bad .. ' FAIL')));
os.exit(bad == 0 and 0 or 1);
