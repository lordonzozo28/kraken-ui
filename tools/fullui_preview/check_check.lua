-- check_check.lua (pg-world): the Check page (xi_pg_check) and its reads (xi_ui_inspect 0x0C9; xi_ui_econ 0x105).
--   ~/Git/xoa-fullui/build/luajit tools/fullui_preview/check_check.lua
-- Headless: packets built byte by byte as the layouts in xi_ui_inspect / xi_ui_econ say, the game stubbed (G.now, G.target,
-- G.entity, G.cmd). What it proves: the parse, no half-loaded card, the placeholder / missed / card states, the bazaar
-- list, /check as the only thing a tap sends, nothing sent from a bazaar row.
package.path = 'kraken-ui/ashita/addons/libs/?.lua;' .. package.path;
local zero = setmetatable({}, { __index = function () return 0; end });
local K = setmetatable({ C = zero, T = zero, R = zero, compact = true, frame_no = 1 }, { __index = function () return function () return nil; end end });
K.tw = function (s) return #tostring(s) * 7; end
package.loaded['xi_ui_ios'] = K;
package.loaded['imgui'] = {};
local G = require('xi_ui_game');
local I = require('xi_ui_inspect');
local E = require('xi_ui_econ');
local P = require('xi_pg_check');
local bad, checks = 0, 0;
local function ok(c, what) checks = checks + 1; if (not c) then bad = bad + 1; print('FAIL ' .. what); end end

-- the game, stubbed
local T, TGT, sent = 100, 0, {};
local ENT = { [1300] = { idx = 1300, name = 'Vantablack', kind = 'pc' }, [210] = { idx = 210, name = 'Apex Toad', kind = 'mob' } };
G.now = function () return T; end
G.target = function () return TGT, 0; end
G.entity = function (i) return ENT[i]; end
G.cmd = function (s) sent[#sent + 1] = s; end
G.item_name = function (id) return 'Item#' .. id; end
I.G, E.G = G, G;

local function le(v, n) local t = {}; for i = 1, n do t[i] = string.char(v % 256); v = math.floor(v / 256); end return table.concat(t); end
local function pad(s, n) return s .. string.rep('\0', n - #s); end
-- 0x0C9 kind 3: header 0x0C, then n entries of 0x1C (id u16, slot u8, pad, 24 extra bytes)
local function check_pkt(sid, idx, entries)
    local b = { le(0xC9, 2), le(0, 2), le(sid, 4), le(idx, 2), string.char(3), string.char(#entries) };
    for _, e in ipairs(entries) do b[#b + 1] = pad(le(e[1], 2) .. string.char(e[2]), 0x1C); end
    return table.concat(b);
end

-- 1 nothing yet, no target: the target row, not tappable
local sp = P.spec({});
ok(sp.state == nil and sp.tabs and sp.tabs[1] == 'Gear', 'empty: the frame draws the body, Gear | Bazaar tabs');
local secs = select(1, (function () P.tab = 1; return P.want_h({}) end)());
ok(type(secs) == 'number' and secs > 0, 'want_h is a height');

-- 2 a target player; the tap's command
TGT = 1300;
I.ask(T, 'Vantablack');
ok(P.spec({}).state == 'loading', 'asked: the placeholder (nothing half drawn)');
-- the first half arrives: still the placeholder
I.on_packet(0x0C9, check_pkt(0x30001, 1300, { { 21160, 0 }, { 26419, 1 }, { 23468, 5 } }), T + 0.2);
T = T + 0.3;
ok(I.check_ready(T) == nil and P.spec({}).state == 'loading', 'one part in, the next due: still the placeholder');
I.on_packet(0x0C9, check_pkt(0x30001, 1300, { { 23423, 4 }, { 28420, 10 } }), T + 0.1);
T = T + 0.2;
local c = I.check_ready(T);
ok(c and c.n == 5 and c.name == 'Vantablack', 'both parts: the card whole (5 pieces, the name from the entity)');
ok(c and c.gear[5].name == 'Item#23468' and c.gear[10].id == 28420 and c.gear[3] == nil, 'pieces in their slots, an empty slot nil');
ok(P.spec({}).state == nil, 'the card shows');
ok(I.asked == nil, 'the answer clears the question');

-- a single part then quiet: whole after QUIET seconds (a player with eight or fewer pieces)
I.check = nil;
I.on_packet(0x0C9, check_pkt(0x30002, 1301, { { 21160, 0 } }), T);
ok(I.check_ready(T + 0.1) == nil, 'one part, just in: not whole yet');
ok(I.check_ready(T + I.QUIET + 0.01) ~= nil, 'one part, then quiet: whole');

-- malformed: the wrong kind, a count that does not fit, a slot out of range
I.check = nil;
local bad1 = check_pkt(1, 1, { { 100, 0 } }); bad1 = bad1:sub(1, 10) .. string.char(1) .. bad1:sub(12);
I.on_packet(0x0C9, bad1, T); ok(I.check == nil, 'kind 1 (the general card) is not read as gear');
I.on_packet(0x0C9, check_pkt(1, 1, { { 100, 0 } }):sub(1, 20), T); ok(I.check == nil, 'a short packet is dropped');
I.on_packet(0x0C9, check_pkt(1, 1, { { 100, 22 } }), T); ok(I.check and I.check.n == 0, 'a slot past 15 is dropped');

-- missed: asked, nothing came
I.check = nil;
I.ask(T, 'Vantablack');
T = T + I.WAIT + 0.1;
ok(P.spec({}).state == nil, 'missed: no endless placeholder');
P.tab = 1;
local s = select(2, pcall(function () return P.want_h({}); end));
ok(type(s) == 'number', 'missed: measured');

-- a monster target: no check offered
TGT = 210;
I.asked = nil; I.check = nil;
ok(P.spec({}).state == nil, 'a monster targeted: the plain page');

-- 3 the bazaar (xi_ui_econ's 0x105, read only)
E.reset();
P.tab = 2;
ok(P.spec({}).state == nil, 'no bazaar: the page says how to open one');
local function baz(price, count, id, slot) return le(0x105, 2) .. le(0, 2) .. le(price, 4) .. le(count, 4) .. le(0, 2) .. le(id, 2) .. string.char(slot) .. '\0\0\0'; end
E.on_packet('out', 0x105, le(0x105, 2) .. le(0, 2) .. le(0x30001, 4) .. le(1300, 2) .. '\0\0', T);
ok(E.bazaar.owner == 'Vantablack', 'the bazaar\'s owner from the entity');
E.on_packet('in', 0x105, baz(12000, 3, 4116, 0), T);
E.on_packet('in', 0x105, baz(150000, 1, 28540, 1), T + 0.1);
ok(P.spec({}).state == 'loading', 'items still arriving: the placeholder');
T = T + 1;
ok(P.spec({}).state == nil and #E.bazaar.items == 2, 'the list: two items');

-- what a tap may send: only /check <t>, only for a player
local src = io.open('kraken-ui/ashita/addons/libs/xi_pg_check.lua'):read('*a');
local cmds = {};
for c2 in src:gmatch("G%.cmd%('([^']*)'") do cmds[#cmds + 1] = c2; end
ok(#cmds == 1 and cmds[1] == '/check <t>', 'the page sends one command: /check <t>');
ok(not src:find('AddOutgoing') and not src:find('xi%.packet') and not src:find('menu_open'), 'no packet sending, no cold window in the page');
local isrc = io.open('kraken-ui/ashita/addons/libs/xi_ui_inspect.lua'):read('*a');
ok(not isrc:find('AddOutgoing') and not isrc:find('G%.cmd') and not isrc:find('xi%.ui'), 'the reads send nothing, open nothing');

-- a zone: all gone
I.on_packet(0x00A, '', T); ok(I.check == nil and I.asked == nil, 'a zone clears the check');

print(('check_check: %d checks, %d failed'):format(checks, bad));
os.exit(bad == 0 and 0 or 1);
