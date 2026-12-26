-- check_synth.lua (pg-world): the Synthesis launcher (xi_pg_synth) and the Menu tile that opens it.
--   ~/Git/xoa-fullui/build/luajit tools/fullui_preview/check_synth.lua
-- Headless, the game stubbed. What it proves: the crystals listed from the bags (read only), the button only while the
-- menu driver is on, the button's one effect ctx.open_menu('inventor', 'Items', true) (never a cold open, never a use),
-- the Menu's Synthesis tile opens the page when it is there and keeps its banner when it is not.
package.path = 'kraken-ui/ashita/addons/libs/?.lua;' .. package.path;
local zero = setmetatable({}, { __index = function () return 0; end });
local K = setmetatable({ C = zero, T = zero, R = zero, compact = true, frame_no = 1 }, { __index = function () return function () return nil; end end });
K.tw = function (s) return #tostring(s) * 7; end
package.loaded['xi_ui_ios'] = K;
package.loaded['imgui'] = {};
local G = require('xi_ui_game');
local P = require('xi_pg_synth');
local bad, checks = 0, 0;
local function ok(c, what) checks = checks + 1; if (not c) then bad = bad + 1; print('FAIL ' .. what); end end

local BAG = { { id = 4096, name = 'Fire Crystal', count = 12, kind = 'crystal' }, { id = 4116, name = 'Hi-Potion', count = 3, kind = 'use' },
    { id = 4097, name = 'Ice Crystal', count = 5, kind = 'crystal' }, { id = 4096, name = 'Fire Crystal', count = 30, kind = 'crystal' } };
local sent = {};
G.bag_items = function (bag) return (bag == 0) and BAG or {}; end
G.cmd = function (s) sent[#sent + 1] = s; end

local cr = P.crystals();
ok(cr and #cr == 2 and cr[1].name == 'Fire Crystal' and cr[1].count == 42 and cr[2].count == 5, 'crystals: one row a kind, stacks added, element order');

local opened = {};
local ctx_off = { open_menu = function (...) opened[#opened + 1] = { ... }; end, Drive = { enabled = false } };
local ctx_on = { open_menu = function (...) opened[#opened + 1] = { ... }; end, Drive = { enabled = true } };
ok(P.spec(ctx_off).actions == nil, 'driver off: no button (the Items window is never opened cold)');
ok(P.handle(ctx_off, { action = 'items' }) == nil and #opened == 0, 'driver off: an action does nothing');
local sp = P.spec(ctx_on);
ok(sp.actions and sp.actions[1].key == 'items', 'driver on: the button');
ok(P.handle(ctx_on, { action = 'items' }) == 'close' and #opened == 1 and opened[1][1] == 'inventor' and opened[1][3] == true,
    'the button: the game\'s own Items window, as it is (own), through ctx.open_menu');
ok(#sent == 0, 'nothing used, no command');
ok(P.handle(ctx_on, { back = true }) == 'menu' and P.handle(ctx_on, { close = true }) == 'close', 'Back: the Menu; Close: shut');
G.bag_items = function () error('not in game'); end
ok(P.crystals() == nil and P.spec(ctx_off).want_h > 0, 'bags unreadable: a placeholder row, no error');
local src = io.open('kraken-ui/ashita/addons/libs/xi_pg_synth.lua'):read('*a');
ok(not src:find('G%.cmd') and not src:find('AddOutgoing') and not src:find('xi%.ui%.menu_open') and not src:find('xi%.packet'), 'the page sends nothing, opens nothing cold');

-- the Menu tile
local Menu = require('xi_ui_menu');
local e = Menu.stub_entry('Synthesis');
ok(e and e.page_opt == 'Synthesis' and e.banner, 'the tile: the page when there, its banner kept');
local popped;
local ctxm = { pages = { Synthesis = P }, pop_open = function (n) popped = n; end };
Menu.activate(ctxm, e);
ok(popped == 'Synthesis', 'the tile opens the page');
popped = nil;
Menu.activate({ pages = {}, pop_open = function (n) popped = n; end }, e);
ok(popped == nil, 'no page: the banner, not a page');

print(('check_synth: %d checks, %d failed'):format(checks, bad));
os.exit(bad == 0 and 0 or 1);
