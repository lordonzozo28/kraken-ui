-- check_worldframe.lua (pg-status): the game's world sheets (Region Info, the Mog House menu, chocobo, party and
-- alliance setup: xi_ui_world's 'menu' family) stand in the one page frame at the frame's own geometry: the sheet's
-- zone starts under the frame's title bar (P.HEAD, never across it), the question line sits under the bar, the rows
-- under the line; the frame's Close is the window's own way out; no row reads "Choice N". Headless (no drawing).
--   build/luajit tools/fullui_preview/check_worldframe.lua      (from the repo root)
package.path = 'kraken-ui/ashita/addons/libs/?.lua;' .. package.path;
local zero = setmetatable({}, { __index = function () return 0; end });
local zones, texts, lists = {}, {}, {};
local K = setmetatable({ C = zero, T = setmetatable({ row = 44 }, { __index = zero }), R = zero, compact = false, frame_no = 1 },
    { __index = function () return function () return nil; end end });
K.tw = function (s) return #tostring(s or '') * 7; end
K.fit = function (s) return s; end
K.zone = function (id, x, y, w, h) local z = { id = id, x = x, y = y, w = w, h = h }; zones[#zones + 1] = z; return z; end
K.text = function (dl, x, y, size, col, s) texts[#texts + 1] = { x = x, y = y, size = size, s = s }; end
K.list = function (dl, z, s, x, y, w, h, secs) lists[#lists + 1] = { x = x, y = y, w = w, h = h, secs = secs }; return nil; end
K.button = function () return false; end
K.appear = function () return 1; end
K.wrap = function (s) return { s }; end
K.hit = function () return false; end
package.loaded['xi_ui_ios'] = K;
package.loaded['imgui'] = {};
package.loaded['xi_ui_game'] = { now = function () return 100; end, JOBS = {}, JOB_NAMES = {} };
local Page = require('xi_ui_page');
local W = require('xi_ui_world');
local bad, checks = 0, 0;
local function ok(c, what) checks = checks + 1; if (not c) then bad = bad + 1; print('FAIL ' .. what); end end

local picked, pressed = {}, {};
local function env_for(name)
    return { name = 'menu    ' .. name, x = 100, w = 360, top = 40, bottom = 700, page = Page, nat = nil,
        hit = function () end, pick = function (i, t) picked[#picked + 1] = { i, t }; end, press = function (k) pressed[#pressed + 1] = k; end,
        flog = function () end, material = function () end };
end
local function window(name, caps)
    local t = { name = name, kind = 1, question = '' };
    for i, c in ipairs(caps) do t[i] = { item = i, cap = c, x0 = 10, y0 = 10 + i * 16, x1 = 200, y1 = 26 + i * 16, cursor = i == 1 }; end
    return t;
end

local CASES = {
    { 'region', { 'Conquest', 'Besieged', 'Campaign', 'Colonization', 'Exit' } },
    { 'myroom', { 'Layout', 'Mog Safe', 'Storage', 'Exit' } },
    { 'choconor', { 'Dismount', 'Chocobo Info', 'Back' } },
    { 'prty2', { 'Leave Party', 'Seek Party', 'Level Sync', 'Back' } },
    { 'prty7', { 'Alliance', 'Leave Party', 'Back' } },
};
for _, c in ipairs(CASES) do
    local name, caps = c[1], c[2];
    zones, texts, lists, picked, pressed = {}, {}, {}, {}, {};
    W.clear();
    W.sim = window(name, caps);
    local r = W.draw(nil, env_for(name));
    ok(r and r.framed, name .. ': stands in the page frame');
    local head, body;
    for _, z in ipairs(zones) do
        if (z.id == '##pg_head_world') then head = z; end
        if (z.id == '##fu_world') then body = z; end
    end
    ok(head and head.h == Page.HEAD, name .. ': the frame\'s title bar, P.HEAD tall');
    ok(head and body and body.y >= head.y + head.h, name .. ': the sheet\'s zone starts under the title bar (' .. tostring(body and body.y) .. ' vs ' .. tostring(head and head.y + head.h) .. ')');
    local sub;
    for _, t in ipairs(texts) do if (t.size == 13) then sub = t; end end
    ok(sub and head and sub.y >= head.y + head.h, name .. ': the question line under the bar, never across it');
    local L = lists[1];
    ok(L and sub and L.y >= sub.y + sub.size, name .. ': the rows under the question line');
    for _, s in ipairs((L and L.secs) or {}) do
        for _, row in ipairs(s.rows) do ok(not tostring(row.title):find('^Choice'), name .. ': no "Choice N" row'); end
    end
end

-- the frame's Close: the window's own way out (its Exit / Back item), else the game's Escape
zones, texts, lists, picked, pressed = {}, {}, {}, {}, {};
W.clear();
W.sim = window('region', { 'Conquest', 'Exit' });
local hit0 = K.hit;
K.hit = function (z, kind, x, y, w, h) return z and z.id == '##pg_head_world' and kind == 'tap' and x > 300; end
W.draw(nil, env_for('region'));
K.hit = hit0;
ok(#picked == 1 and picked[1][2] == 'Exit' and #pressed == 0, 'the frame\'s Close picks the window\'s own Exit');
zones, texts, lists, picked, pressed = {}, {}, {}, {}, {};
W.clear();
W.sim = window('choconor', { 'Dismount', 'Chocobo Info' });
K.hit = function (z, kind, x, y, w, h) return z and z.id == '##pg_head_world' and kind == 'tap' and x > 300; end
W.draw(nil, env_for('choconor'));
K.hit = hit0;
ok(#picked == 0 and pressed[1] == 'escape', 'no way-out item: the frame\'s Close presses the game\'s Escape');

-- without the frame (the older look) the sheet keeps its own head
zones, texts, lists = {}, {}, {};
W.clear();
W.sim = window('region', { 'Conquest', 'Exit' });
local e = env_for('region'); e.page = nil;
local r = W.draw(nil, e);
ok(r and not r.framed and lists[1] and lists[1].y - 0 > 0, 'without the frame: the older look, still drawn');
W.sim = nil;

print(('check_worldframe: %d checks, %d failed'):format(checks, bad));
os.exit(bad == 0 and 0 or 1);
