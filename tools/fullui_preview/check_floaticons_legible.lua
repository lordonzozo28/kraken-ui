-- check_floaticons_legible.lua (fi2, the coordinator: "the minimum contrast/brightness of each float icon at 18 pt
-- against both a dark and a bright scene, so dim icons fail by construction"). Each fi_*.png that xi_ui_floaticons
-- names is boxed down to 36 px (18 pt at 2x, the size it is drawn beside text), laid over a dark scene (a night sky,
-- 18 20 26) and a bright one (a lit wall, 232 232 236), and each of its pixels (alpha over half) gets its WCAG contrast
-- ratio against the scene. The icon reads when its best-contrasting fifth does: the 80th percentile of those ratios is
-- at least 3:1 (WCAG's floor for graphics) on BOTH scenes. A dark icon fails the night, a pale one the wall.
--   build/luajit tools/fullui_preview/check_floaticons_legible.lua [kraken-ui/ashita]
local STAGE = arg and arg[1] or 'kraken-ui/ashita';
local HERE = (arg and arg[0] or ''):match('^(.*)/') or 'tools/fullui_preview';
package.path = STAGE .. '/addons/libs/?.lua;' .. package.path;
local png_rgba = dofile(HERE .. '/png_read.lua');
package.loaded['xi_ui_ios'] = package.loaded['xi_ui_ios'] or { C = {}, alpha = function (c, a) return a; end };   -- (the registry alone)
local Fi = require('xi_ui_floaticons');

local MIN = 3.0;   -- the 80th percentile's contrast ratio, each scene
local PX = 36;     -- 18 pt at 2x
local SCENES = { { 'dark', 18, 20, 26 }, { 'bright', 232, 232, 236 } };
local function lin(c) c = c / 255; if (c <= 0.04045) then return c / 12.92; end return ((c + 0.055) / 1.055) ^ 2.4; end
local function lum(r, g, b) return 0.2126 * lin(r) + 0.7152 * lin(g) + 0.0722 * lin(b); end

-- the picture boxed down to PX x PX: { r, g, b, a } per cell (premultiplied mean, as a box filter does)
local function boxed(w, h, px)
    local out = {};
    for cy = 0, PX - 1 do for cx = 0, PX - 1 do
        local x0, x1 = math.floor(cx * w / PX), math.floor((cx + 1) * w / PX) - 1;
        local y0, y1 = math.floor(cy * h / PX), math.floor((cy + 1) * h / PX) - 1;
        local sr, sg, sb, sa, n = 0, 0, 0, 0, 0;
        for y = y0, y1 do for x = x0, x1 do
            local r, g, b, a = px(x, y);
            sr, sg, sb, sa, n = sr + r * a, sg + g * a, sb + b * a, sa + a, n + 1;
        end end
        out[#out + 1] = { sa > 0 and sr / sa or 0, sa > 0 and sg / sa or 0, sa > 0 and sb / sa or 0, sa / n / 255 };
    end end
    return out;
end

local bad, n = 0, 0;
local rows = {};
for _, cat in ipairs(Fi.ORDER) do
    local pic = Fi.CAT[cat][1];
    local w, h, px = png_rgba(STAGE .. '/addons/' .. Fi.DIR .. pic .. '.png');
    if (w == nil) then bad = bad + 1; io.stdout:write('FAIL ', pic, ': ', tostring(h), '\n');
    else
        n = n + 1;
        local cells = boxed(w, h, px);
        local res = {};
        for _, sc in ipairs(SCENES) do
            local bl = lum(sc[2], sc[3], sc[4]);
            local crs = {};
            for _, c in ipairs(cells) do
                if (c[4] > 0.5) then
                    local a = c[4];
                    local l = lum(c[1] * a + sc[2] * (1 - a), c[2] * a + sc[3] * (1 - a), c[3] * a + sc[4] * (1 - a));
                    crs[#crs + 1] = (math.max(l, bl) + 0.05) / (math.min(l, bl) + 0.05);
                end
            end
            table.sort(crs);
            local p80 = (#crs > 0) and crs[math.max(1, math.ceil(#crs * 0.8))] or 0;
            res[#res + 1] = p80;
            if (p80 < MIN) then
                bad = bad + 1;
                io.stdout:write(('FAIL %s: too dim on the %s scene at 18 pt (80th percentile contrast %.2f, needs %.1f)\n'):format(pic, sc[1], p80, MIN));
            end
        end
        rows[#rows + 1] = { pic, res[1], res[2] };
    end
end
table.sort(rows, function (a, b) return math.min(a[2], a[3]) < math.min(b[2], b[3]); end);
local lo = rows[1];
print(('check_floaticons_legible: %d icons at 18 pt on a dark and a bright scene, the least legible %s (%.2f dark, %.2f bright), %s'):format(
    n, lo and lo[1] or '-', lo and lo[2] or 0, lo and lo[3] or 0, bad == 0 and 'PASS' or (bad .. ' FAIL')));
os.exit(bad == 0 and 0 or 1);
