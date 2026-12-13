-- check_scan.lua (pg-world): the Wide Scan page (xi_pg_scan) and its reads (xi_ui_inspect 0x0F4 / 0x0F6).
--   ~/Git/xoa-fullui/build/luajit tools/fullui_preview/check_scan.lua
-- Headless: packets built byte by byte as xi_ui_inspect's layouts say (GUESSES until the phone shows one), the game
-- stubbed. What it proves: the parse, no half list while scanning, nearest first, the filters, a live entity's distance
-- over the scan's offset, Target only when near, Track / Map only through ctx.open_menu('map0', ..., own), nothing sent.
package.path = 'kraken-ui/ashita/addons/libs/?.lua;' .. package.path;
local zero = setmetatable({}, { __index = function () return 0; end });
local K = setmetatable({ C = zero, T = zero, R = zero, compact = true, frame_no = 1 }, { __index = function () return function () return nil; end end });
K.tw = function (s) return #tostring(s) * 7; end
package.loaded['xi_ui_ios'] = K;
package.loaded['imgui'] = {};
local G = require('xi_ui_game');
local I = require('xi_ui_inspect');
local P = require('xi_pg_scan');
local bad, checks = 0, 0;
local function ok(c, what) checks = checks + 1; if (not c) then bad = bad + 1; print('FAIL ' .. what); end end

local T, targeted, opened, sent = 50, nil, {}, {};
local ENT = { [210] = { idx = 210, name = 'Apex Toad', kind = 'mob', dist = 4.2 }, [905] = { idx = 905, name = 'Someone Else', kind = 'pc', dist = 3 } };
G.now = function () return T; end
G.entity = function (i) return ENT[i]; end
G.set_target = function (i) targeted = i; end
G.cmd = function (s) sent[#sent + 1] = s; end
I.G = G;
local ctx = { open_menu = function (name, label, own) opened[#opened + 1] = { name, label, own }; end };

local function le(v, n) local t = {}; for i = 1, n do t[i] = string.char(v % 256); v = math.floor(v / 256); end return table.concat(t); end
local function s16(v) if (v < 0) then v = v + 65536; end return le(v, 2); end
local function entry(idx, lvl, kind, x, z, name)
    return le(0xF4, 2) .. le(0, 2) .. le(idx, 2) .. string.char(lvl, kind) .. s16(x) .. s16(z) .. name .. string.rep('\0', 16 - #name);
end
local function state(st) return le(0xF6, 2) .. le(0, 2) .. string.char(st) .. '\0\0\0'; end

-- nothing yet
ok(P.spec(ctx).state == nil and I.scan_state(T) == 'idle', 'idle: the page says how to run one');

-- a scan arrives
I.on_packet(0x0F6, state(1), T);
I.on_packet(0x0F4, entry(262, 77, 2, 30, -40, 'Apex Eft'), T);
I.on_packet(0x0F4, entry(210, 75, 2, 99, 99, 'Apex Toad'), T);   -- (loaded: its live 4.2 wins over the offset)
I.on_packet(0x0F4, entry(300, 0, 1, -3, 4, 'Home Point #2'), T);
ok(P.spec(ctx).state == 'loading', 'scanning: the placeholder (no half list)');
ok(I.scan_rows(nil, T) == nil, 'no rows while scanning');
I.on_packet(0x0F6, state(2), T + 0.1);
T = T + 0.2;
local rows = I.scan_rows(nil, T);
ok(rows and #rows == 3, 'the scan: three entries');
ok(rows[1].name == 'Apex Toad' and not rows[1].approx and rows[1].near, 'nearest first, the live entity\'s distance, near');
ok(rows[2].name == 'Home Point #2' and rows[2].approx and math.abs(rows[2].dist - 5) < 0.01, 'an unloaded one: the offset (~5)');
ok(rows[3].name == 'Apex Eft' and rows[3].lvl == 77, 'the farthest last, its level');
ok(#I.scan_rows('mob', T) == 2 and #I.scan_rows('other', T) == 1, 'the filters: Monsters 2, Others 1');
ok(P.spec(ctx).state == nil, 'the list shows');

-- malformed entries are dropped, never a wrong row
I.on_packet(0x0F6, state(1), T);
I.on_packet(0x0F4, entry(0, 1, 2, 0, 0, 'Zero'), T);
I.on_packet(0x0F4, entry(5, 1, 9, 0, 0, 'Odd kind'), T);
I.on_packet(0x0F4, entry(6, 1, 2, 0, 0, 'Ctl\1'), T);
I.on_packet(0x0F4, entry(7, 1, 2, 0, 0, 'Short'):sub(1, 20), T);
I.on_packet(0x0F4, entry(214, 70, 2, 8, 0, 'Apex Bat'), T);
-- no end packet: whole 3 s after the last entry
ok(I.scan_state(T + 1) == 'scanning', 'no end seen: still scanning');
T = T + 3.5;
rows = I.scan_rows(nil, T);
ok(rows and #rows == 1 and rows[1].name == 'Apex Bat', 'bad entries dropped; no end packet: whole after 3 s');

-- an entry with no start seen begins a scan
I.scan = { state = 'done', list = {}, at = 0, began = 0 };
I.on_packet(0x0F4, entry(214, 70, 2, 8, 0, 'Apex Bat'), T);
ok(I.scan.state == 'scanning', 'an entry with no start: a new scan');

-- the actions: what the page's taps do, read from the source (the drawing needs the previews)
local src = io.open('kraken-ui/ashita/addons/libs/xi_pg_scan.lua'):read('*a');
ok(src:find("ctx.open_menu('map0', 'Map', true)", 1, true) ~= nil, 'Track / Map: the game\'s own map window, as it is (own)');
ok(not src:find('G%.cmd') and not src:find('AddOutgoing') and not src:find('xi%.ui%.menu_open') and not src:find('xi%.packet'), 'the page sends nothing, opens nothing cold');
ok(src:find('if (sel and sel.near) then G.set_target', 1, true) ~= nil, 'Target only when it is near');

-- a zone: all gone
I.on_packet(0x00A, '', T); ok(I.scan.state == 'idle' and #I.scan.list == 0, 'a zone clears the scan');

print(('check_scan: %d checks, %d failed'):format(checks, bad));
os.exit(bad == 0 and 0 or 1);
