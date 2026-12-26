-- flat_check.lua (r17f2, Onzozo: "Every UI element has like a stretch pill across the top to kind of show like a fake
-- shine or 3D shading. Let's not do it that way."): every recorded frame of run.lua checked for a highlight band.
-- Preview tooling only. Usage (from the worktree's root, after run.lua wrote its JSON into <rec_dir>):
--   luajit tools/fullui_preview/flat_check.lua <rec_dir>
-- It fails (exit 1) on any of:
--   band      a light, translucent filled rect laid over the top part of a filled shape drawn just before it: same
--             top (within 2.5 pt), inside it, at least half its width, 15-70% of its height (the old sheen, the
--             tile / button "light from above", the inner top highlight)
--   top rim   a light horizontal line along a filled shape's top edge (within 1.5 pt), at least half its width (the
--             old brighter top rim)
--   gradient  the same filled shape drawn 3+ times in a row, each clipped to a horizontal slice of it, in different
--             colours (the old clipped-band vertical gradients on the Attack and alert pills)
-- Not counted (listed as "host"): the band run.lua itself draws for the host's C story card (gui.cpp's name plate,
-- base 0xFFE65C5E): host C, outside the Lua lane; it is reported so it is not forgotten.
-- Also a static check: no theme (xi_ui_theme) carries a sheen / inner_top / rim_top token.
-- A colour is "light" when its brightest channel is at least 200 and its mean at least 150 (white, the old FFXI blue
-- sheen 110,150,255); "translucent" when its alpha is under 255.
local DIR = arg[1];
assert(DIR, 'usage: luajit flat_check.lua <rec_dir>');

local function rgba(c)
    return c % 256, math.floor(c / 256) % 256, math.floor(c / 65536) % 256, math.floor(c / 16777216) % 256;
end
local function light(c)
    local r, g, b, a = rgba(c);
    local mx = math.max(r, g, b);
    return mx >= 200 and (r + g + b) / 3 >= 150, a;
end

-- one command line of run.lua's JSON (only the kinds we read: rectf, line, clip, unclip; all numbers)
local function parse(line)
    local kind = line:match('^%s*%["(%a+)"');
    if (kind ~= 'rectf' and kind ~= 'line' and kind ~= 'clip' and kind ~= 'unclip') then return nil; end
    local nums = {};
    for n in line:gmatch('-?%d+%.?%d*') do nums[#nums + 1] = tonumber(n); end
    return kind, nums;
end

local files = {};
do
    local p = io.popen('find "' .. DIR .. '" -name "*.json" | sort');
    for f in p:lines() do files[#files + 1] = f; end
    p:close();
end
assert(#files > 0, 'no recorded frames in ' .. DIR);

local bad, shown, nrect, nfiles = 0, 0, 0, 0;
local by_kind = { band = 0, ['top rim'] = 0, gradient = 0 };
local HOST_BASE = { [0xFFE65C5E] = 'gui.cpp story card name plate (host C)' };
local host = 0;
local function fail(kind, file, msg)
    bad = bad + 1;
    by_kind[kind] = by_kind[kind] + 1;
    if (shown < 40) then shown = shown + 1; print(('FLAT %s: %s: %s'):format(kind, file:sub(#DIR + 2), msg)); end
end

for _, file in ipairs(files) do
    nfiles = nfiles + 1;
    local fh = io.open(file, 'r');
    local recent = {};     -- the last filled rects: { x0, y0, x1, y1, col, clip }
    local clips = {};      -- the clip stack: { x0, y0, x1, y1 }
    local run = nil;       -- a clipped-slice run: { key, n, cols }
    for line in fh:lines() do
        local kind, n = parse(line);
        if (kind == 'clip') then clips[#clips + 1] = { n[1], n[2], n[3], n[4] };
        elseif (kind == 'unclip') then clips[#clips] = nil;
        elseif (kind == 'rectf') then
            nrect = nrect + 1;
            local o = { n[1], n[2], n[3], n[4], n[5], clips[#clips] };
            local w, h = o[3] - o[1], o[4] - o[2];
            -- a band over the top of a shape drawn just before (the last 4 fills)
            local lt, a = light(o[5]);
            if (lt and a < 255 and w > 4 and h > 1) then
                for k = #recent, math.max(1, #recent - 3), -1 do
                    local b = recent[k];
                    local bw, bh = b[3] - b[1], b[4] - b[2];
                    if (bh >= 8 and math.abs(o[2] - b[2]) <= 2.5 and o[1] >= b[1] - 0.5 and o[3] <= b[3] + 0.5
                        and w >= 0.5 * bw and h >= 0.15 * bh and h <= 0.70 * bh) then
                        if (HOST_BASE[b[5]]) then host = host + 1; break; end
                        fail('band', file, ('%.0fx%.0f at (%.0f,%.0f) over the top %.0f%% of %.0fx%.0f, colour %08x'):format(w, h, o[1], o[2], 100 * h / bh, bw, bh, o[5]));
                        break;
                    end
                end
            end
            -- a gradient by clipped slices: the same shape, a clip narrower than it vertically, the colour changing
            local c = o[6];
            if (c and c[2] > o[2] + 0.5 and c[4] < o[4] + 1.5 and (c[4] - c[2]) < 0.6 * h and c[1] <= o[1] + 1 and c[3] >= o[3] - 1) then
                local key = ('%.1f,%.1f,%.1f,%.1f'):format(o[1], o[2], o[3], o[4]);
                if (run and run.key == key) then
                    run.n = run.n + 1;
                    if (run.last ~= o[5]) then run.cols = run.cols + 1; end
                    run.last = o[5];
                    if (run.n == 3 and run.cols >= 3) then fail('gradient', file, ('%.0fx%.0f at (%.0f,%.0f) drawn in horizontal slices'):format(w, h, o[1], o[2])); end
                else run = { key = key, n = 1, cols = 1, last = o[5] }; end
            else run = nil; end
            recent[#recent + 1] = o;
            if (#recent > 8) then table.remove(recent, 1); end
        elseif (kind == 'line') then
            local x0, y0, x1, y1, col = n[1], n[2], n[3], n[4], n[5];
            local lt = light(col);
            if (lt and math.abs(y0 - y1) < 0.01) then
                for k = #recent, math.max(1, #recent - 3), -1 do
                    local b = recent[k];
                    local bw, bh = b[3] - b[1], b[4] - b[2];
                    -- (12-11l) a shape its clip leaves under 8 pt of (a list row scrolled to the list's edge) is no shape to rim
                    local bc = b[6];
                    local vh = bc and (math.min(b[4], bc[4]) - math.max(b[2], bc[2])) or bh;
                    if (bh >= 8 and vh >= 8 and math.abs(y0 - b[2]) <= 1.5 and math.min(x0, x1) >= b[1] - 0.5 and math.max(x0, x1) <= b[3] + 0.5
                        and math.abs(x1 - x0) >= 0.5 * bw) then
                        fail('top rim', file, ('a light line along the top of %.0fx%.0f at (%.0f,%.0f), colour %08x'):format(bw, bh, b[1], b[2], col));
                        break;
                    end
                end
            end
        end
    end
    fh:close();
end

-- the tokens: no theme keeps a highlight token for a module to pick up again
package.path = 'kraken-ui/ashita/addons/libs/?.lua;' .. package.path;
local tok_bad = 0;
local okT, T = pcall(function ()
    local stub = setmetatable({}, { __index = function () return function () end; end });
    package.preload['imgui'] = package.preload['imgui'] or function () return stub; end
    return require('xi_ui_theme');
end);
if (okT and type(T) == 'table' and T.THEMES) then
    for name, th in pairs(T.THEMES) do
        for _, key in ipairs({ 'sheen', 'inner_top', 'rim_top' }) do
            if ((th.tok and th.tok[key] ~= nil) or (th.C and th.C[key] ~= nil)) then
                tok_bad = tok_bad + 1; print(('FLAT token: theme %s still has %s'):format(name, key));
            end
        end
    end
    local K = package.loaded['xi_ui_ios'];
    for _, key in ipairs({ 'sheen', 'rim_top' }) do
        if (K and K.C and T.BASE[key] ~= nil) then tok_bad = tok_bad + 1; print('FLAT token: K.C (Dark glass) still has ' .. key); end
    end
else
    print('flat check: note: xi_ui_theme not loadable here (' .. tostring(T) .. '); token check skipped');
end

print(('flat check (r17f2): %d frames, %d filled rects, %d highlight bands, %d top rims, %d gradients, %d highlight tokens%s')
    :format(nfiles, nrect, by_kind.band, by_kind['top rim'], by_kind.gradient, tok_bad,
        host > 0 and ('; host (not Lua, not counted): ' .. host .. ' bands on gui.cpp\'s story-card name plate') or ''));
os.exit((bad + tok_bad) == 0 and 0 or 1);
