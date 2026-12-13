-- check_econ_state.lua (review): a question never outlives its window. The economy sheets on stubs of K and the game,
-- fed the packets and the taps of six real-gil cases; each must end safe. Preview tooling only.
-- Usage (from the worktree's root): luajit tools/fullui_preview/check_econ_state.lua kraken-ui/ashita
package.path = (arg[1] or 'kraken-ui/ashita') .. '/addons/libs/?.lua;' .. package.path;
local FAILS, N = {}, 0;
local function check(ok, what) N = N + 1; if (not ok) then FAILS[#FAILS + 1] = what; io.stderr:write('FAIL econ state: ', what, '\n'); end end
local PRESS, LISTTAP = {}, nil;
local zero = setmetatable({}, { __index = function () return 0; end });
local K = setmetatable({ C = zero, T = zero, R = zero, compact = true, frame_no = 1 }, { __index = function (t, k) return function () return nil; end end });
K.fit = function (s) return s; end
K.wrap = function (s) return { s }; end
K.tw = function () return 10; end
K.appear = function () return 1; end
K.vc = function (y) return y; end
K.zone = function () return {}; end
K.scroll = function () return {}; end
K.button = function (dl, z, x, y, w, h, label) local p = PRESS[label]; PRESS[label] = nil; return p == true; end
K.list = function () local t = LISTTAP; LISTTAP = nil; return t; end
K.hit = function () return false; end
package.loaded['xi_ui_ios'] = K;
package.loaded['imgui'] = {};
local E = require('xi_ui_econ');
local S = require('xi_ui_shop');
local X = require('xi_ui_aucflow');
local Tr = require('xi_ui_trade');
local ITEMS = { [4096] = 'Fire Crystal', [4509] = 'Distilled Water', [12345] = 'Bronze Sword', [640] = 'Copper Ore', [4116]='Hi-Potion',[17000]='Kraken Club' };
local G = { item_name = function (id) return ITEMS[id] or ('Item ' .. id); end, item = function (id) return { StackSize = 12, Flags = 0 }; end,
  gil = function () return 5000000; end, bags = function () return { { id = 0, count = 5, max = 80 } }; end, bag_items = function () return {}; end, entity = function () return { name = 'Aldo' }; end };
E.G = G;
local function le(v, n) local t = {}; for i = 1, n do t[i] = string.char(v % 256); v = math.floor(v / 256); end return table.concat(t); end
local function shop(off, list) local b = '\60\0\0\0' .. le(off, 2) .. '\0\0'; for _, e in ipairs(list) do b = b .. le(e[1], 4) .. le(e[2], 2) .. le(e[3], 1) .. '\0\0\0\0\0'; end return b; end


G.now = function () return 0; end
package.loaded['xi_ui_game'] = G;   -- (the sheets' entry point takes the game from here)
local M = require('xi_ui_market');
local cmds = {};
local function env(now) return { x = 0, w = 400, bottom = 600, top = 0, material = function () end, hit = function () end, flog = function (s) end,
  press = function (k) cmds[#cmds + 1] = 'press:' .. k; end, show_original = function () end, cmd = function (c) cmds[#cmds + 1] = c; end, E = E, G = G, now = now }; end

-- 1 two vendors 12 s apart: the second list replaces the first
E.on_packet('in', 0x03C, shop(0, { { 16, 4509, 0 }, { 24, 4096, 1 }, { 1200, 12345, 2 }, { 900000, 17000, 3 } }), 100);
E.on_packet('in', 0x03C, shop(0, { { 300, 4116, 0 } }), 112);
check(#E.shop.goods == 1 and E.shop.goods[1].id == 4116, 'two vendors 12 s apart: ' .. #E.shop.goods .. ' goods listed, wanted the second vendor\'s 1');
-- (a list in parts is still one list)
E.reset('shop');
E.on_packet('in', 0x03C, shop(0, { { 16, 4509, 0 }, { 24, 4096, 1 } }), 200);
E.on_packet('in', 0x03C, shop(0, { { 1200, 12345, 2 }, { 900000, 17000, 3 } }), 200.1);
check(#E.shop.goods == 4, 'a list in two parts: ' .. #E.shop.goods .. ' goods, wanted 4');

-- 2 a guild shop is not ours (it sends no list: the goods held are the last vendor's)
check(S.claims('menu    guildsho', E, 400) ~= true, 'the guild shop window is claimed with the last vendor\'s goods');

-- 3 a question left up, the shop gone, another vendor: no question, and its Buy sends nothing
S.TRADE = true;
E.reset('shop');
E.on_packet('in', 0x03C, shop(0, { { 16, 4509, 0 }, { 24, 4096, 1 }, { 1200, 12345, 2 } }), 1000);
S.open_key = 'g0'; M.draw({}, env(1001), 'shop');
PRESS['Buy 12  \194\183  192 gil'] = true; M.draw({}, env(1001.02), 'shop');
check(S.confirm ~= nil, 'setup: the Buy 12 question did not come up (the test no longer reaches its case)');
E.reset('shop');
E.on_packet('in', 0x03C, shop(0, { { 900000, 17000, 0 } }), 1120);
cmds = {};
PRESS['Buy'] = true; M.draw({}, env(1122), 'shop');
check(S.confirm == nil and S.rec == nil, 'the last vendor\'s question is still up at the next vendor');
check(#cmds == 0, 'Buy at the next vendor sent: ' .. table.concat(cmds, ' | '));
PRESS = {};
-- (the same vendor, the sheet away for a while: the question is dropped too)
S.open_key = 'g0'; M.draw({}, env(1123), 'shop');
local lbl = nil;
for _, act in ipairs(S.rec and S.rec.acts or {}) do if (act[3]:find('k') and not act[3]:find('x')) then lbl = lbl or act[1]; end end
if (lbl) then PRESS[lbl] = true; M.draw({}, env(1123.02), 'shop'); end
check(S.confirm ~= nil, 'setup: no question at the second vendor');
M.draw({}, env(1130), 'shop');
check(S.confirm == nil and S.rec == nil, 'a question survived the sheet being away 6 s');
-- (a record whose goods changed under it refuses to buy)
check(S.same_goods(E, { index = 0, id = 4509, price = 16 }) == false and S.same_goods(E, { index = 0, id = 17000, price = 900000 }) == true, 'same_goods does not tell a changed list');
PRESS = {};

-- 4 AH: a sale declined, then a bid inside the minute: the question is the bid's
E.on_packet('out', 0x04E, '\78\0\0\0' .. '\4\0\0\0' .. le(3800, 4) .. le(5, 2) .. le(4096, 2) .. le(0, 4), 2000);
E.on_packet('in', 0x04C, '\76\0\0\0' .. '\4\0\1\0' .. le(238, 4) .. le(5, 2) .. le(4096, 2) .. le(0, 4) .. string.rep('\0', 40), 2001);
check(X.claims('menu    aucyn', E, 2002) == 'aucyn' and X.deal(E, 2002) == 'sell', 'setup: the sale\'s own question is not stated as a sale');
X.claims('menu    auc1', E, 2003);
X.start('bid', { id = 17000, single = true, price = 900000 }, 2020); X.flow.set = 900000;
X.claims('menu    auc1', E, 2021);
check(X.deal(E, 2022) == 'bid', 'a bid after a declined sale is stated as: ' .. tostring(X.deal(E, 2022)));
local q = X.question({ G = G }, E, 2022);
check(q:find('Bid', 1, true) ~= nil and q:find('Fire Crystal', 1, true) == nil, 'the bid\'s question reads: ' .. tostring(q));
-- (No on a stated deal keeps nothing)
E.on_packet('out', 0x04E, '\78\0\0\0' .. '\4\0\0\0' .. le(3800, 4) .. le(5, 2) .. le(4096, 2) .. le(0, 4), 2100);
E.on_packet('in', 0x04C, '\76\0\0\0' .. '\4\0\1\0' .. le(238, 4) .. le(5, 2) .. le(4096, 2) .. le(0, 4) .. string.rep('\0', 40), 2101);
X.flow = nil;
X.claims('menu    aucyn', E, 2102);
local picks = {};
local e4 = env(2103); e4.pick = function (i) picks[#picks + 1] = i; end
PRESS['No'] = true; X.draw({}, e4, 'aucyn');
check(#picks == 1 and E.auc.ask == nil, 'No on the sale\'s question: ' .. #picks .. ' picks, the ask ' .. (E.auc.ask and 'kept' or 'dropped'));
PRESS = {};

-- 5 AH left: no later number window is the auction's
X.claims('menu    auc1', E, 3000);
X.start('sell', nil, 3000);
X.claims('', E, 3001); X.claims('', E, 3003);
X.sim_items = { name = 'menu    shopnum' };
check(X.claims('menu    shopnum', E, 3030) == nil, 'a number window 30 s after leaving the auction house is claimed as its price');
check(X.flow == nil, 'the flow outlived the auction house');
-- (the house's own number window right after Sell is still its price)
X.claims('menu    auc1', E, 3100);
X.start('sell', nil, 3100);
local held = X.claims('menu    shopnum', E, 3100.5) == 'auc_price';
for t = 3101, 3140, 0.5 do held = held and X.claims('menu    shopnum', E, t) == 'auc_price'; end   -- (the player thinks about the price for 40 s)
check(held, 'the auction\'s own number window is not its price sheet for as long as it is in front');
X.sim_items = nil; X.flow = nil;

-- 6 trade: the offer changes under the question; a new trade starts clean
E.reset('trade'); E.trade.open, E.trade.with = true, 'Aldo';
E.trade.mine[0] = { id = 65535, count = 500000 }; E.trade.theirs[0] = { id = 17000, count = 1 };
picks = {};
local function tenv(now) local e = env(now); e.pick = function (i) picks[#picks + 1] = i; end; return e; end
Tr.sim = { { item = 9, cap = 'OK' }, { item = 10, cap = 'Cancel' } };
PRESS['OK'] = true; M.draw({}, tenv(4000), 'trade');
for i = 1, 20 do M.draw({}, tenv(4000 + i * 0.02), 'trade'); end
check(Tr.confirm == true, 'setup: the trade question did not come up');
E.trade.theirs[0] = { id = 12345, count = 1 };
M.draw({}, tenv(4000.5), 'trade');
check(Tr.confirm == nil, 'the question stayed up after their offer changed');
PRESS['Trade'] = true; M.draw({}, tenv(4000.52), 'trade');
check(#picks == 0, 'Trade right after their change picked ' .. table.concat(picks, ','));
PRESS = {};
PRESS['OK'] = true; M.draw({}, tenv(4001), 'trade');
for i = 1, 20 do M.draw({}, tenv(4001 + i * 0.02), 'trade'); end
check(Tr.confirm == true, 'setup: the question did not come up again');
E.reset('trade'); E.trade.open, E.trade.with = true, 'Zeid';
E.trade.mine[0] = { id = 65535, count = 500000 }; E.trade.theirs[0] = { id = 12345, count = 1 };
picks = {};
M.draw({}, tenv(4060), 'trade'); PRESS['Trade'] = true; M.draw({}, tenv(4060.02), 'trade');
check(Tr.confirm == nil and #picks == 0, 'a new trade opened on the last one\'s question (picks ' .. table.concat(picks, ',') .. ')');
-- (unchanged, the question still trades)
PRESS = {}; PRESS['OK'] = true; M.draw({}, tenv(4061), 'trade');
for i = 1, 20 do M.draw({}, tenv(4061 + i * 0.02), 'trade'); end
PRESS['Trade'] = true; M.draw({}, tenv(4061.5), 'trade');
check(#picks == 1 and picks[1] == 9, 'an unchanged offer: Trade picked ' .. table.concat(picks, ','));

io.stdout:write(('econ state check: %d checks, %d failed\n'):format(N, #FAILS));
os.exit(#FAILS > 0 and 1 or 0);
