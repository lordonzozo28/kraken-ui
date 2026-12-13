-- econ_test.lua: xi_ui_econ's packet readers on packets built to LandSandBoat's layouts (src/map/packets, base c8faae5).
-- Usage: luajit tools/fullui_preview/econ_test.lua   (from the repo root)
package.path = 'kraken-ui/ashita/addons/libs/?.lua;' .. package.path;
local E = require('xi_ui_econ');
local fails = 0;
local function check(c, what) if (not c) then fails = fails + 1; print('FAIL ' .. what); else print('ok   ' .. what); end end

-- a little packet builder: { 'u8', v }, { 'u16', v }, { 'u32', v }, { 'str', s, n }, { 'pad', n }
local function le(v, n) local t = {}; for i = 1, n do t[i] = string.char(v % 256); v = math.floor(v / 256); end return table.concat(t); end
local function pkt(id, fields)
    local body = {};
    for _, f in ipairs(fields) do
        local k = f[1];
        if (k == 'u8') then body[#body + 1] = le(f[2] % 256, 1);
        elseif (k == 'u16') then body[#body + 1] = le(f[2], 2);
        elseif (k == 'u32') then body[#body + 1] = le(f[2] % 4294967296, 4);
        elseif (k == 'str') then body[#body + 1] = (f[2] .. string.rep('\0', f[3])):sub(1, f[3]);
        elseif (k == 'pad') then body[#body + 1] = string.rep('\0', f[2]); end
    end
    local b = table.concat(body);
    while ((#b + 4) % 4 ~= 0) do b = b .. '\0'; end
    local size = (#b + 4) / 4;
    return le(id % 512 + (size % 128) * 512, 2) .. '\0\0' .. b;
end

local ITEMS = { [4096] = 'Fire Crystal', [4509] = 'Distilled Water', [12345] = 'Bronze Sword', [640] = 'Copper Ore' };
local INV = {};
E.G = {
    item_name = function (id) return ITEMS[id] or ('Item ' .. id); end,
    entity = function (idx) if (idx == 1234) then return { name = 'Aldo', idx = idx }; elseif (idx == 77) then return { name = 'Tenzen', idx = 77 }; end return nil; end,
    bag_items = function () return INV; end,
};

-- shop: two parts of a list
local function shop_entry(price, id, idx) return { 'u32', price }, { 'u16', id }, { 'u8', idx }, { 'u8', 0 }, { 'u16', 0 }, { 'u16', 0 }; end
local f = { { 'u16', 0 }, { 'u8', 0 }, { 'u8', 0 } };
for _, e in ipairs({ { shop_entry(16, 4509, 0) }, { shop_entry(24, 4096, 1) } }) do for _, x in ipairs(e) do f[#f + 1] = x; end end
E.on_packet('in', 0x03C, pkt(0x03C, f), 10);
local f2 = { { 'u16', 2 }, { 'u8', 0 }, { 'u8', 0 } };
for _, x in ipairs({ shop_entry(1200, 12345, 2) }) do f2[#f2 + 1] = x; end
E.on_packet('in', 0x03C, pkt(0x03C, f2), 10.1);
check(E.shop.open and #E.shop.goods == 3, 'shop: 3 goods from 2 parts');
check(E.shop.goods[3].name == 'Bronze Sword' and E.shop.goods[3].price == 1200 and E.shop.goods[3].index == 2, 'shop: third good named, priced, indexed');
check(E.shop.goods[1].id == 4509 and E.shop.goods[1].price == 16, 'shop: first good');
-- a new shop later starts a fresh list
E.on_packet('in', 0x03C, pkt(0x03C, { { 'u16', 0 }, { 'u8', 0 }, { 'u8', 0 }, shop_entry(5, 640, 0) }), 100);
check(#E.shop.goods == 1 and E.shop.goods[1].id == 640, 'shop: a later shop replaces the list');
-- appraisal: 12 Copper Ore in inventory slot 5 quoted 60
INV = { { slot = 5, id = 640, count = 12 } };
E.on_packet('in', 0x03D, pkt(0x03D, { { 'u32', 60 }, { 'u8', 5 }, { 'u8', 0 }, { 'u16', 0 }, { 'u32', 12 } }), 101);
check(E.shop.quotes[640] == 5, 'shop: quote kept per unit (60 for 12 = 5)');
E.on_packet('in', 0x03F, pkt(0x03F, { { 'u16', 0 }, { 'u8', 1 }, { 'u8', 0 }, { 'u32', 3 } }), 102);
check(E.shop.last_buy.count == 3 and E.shop.last_buy.index == 0, 'shop: purchase answer');

-- trade: request, start, their item, my gil, they accept, I accept, a change, end
E.on_packet('in', 0x021, pkt(0x021, { { 'u32', 0x1000ABC }, { 'u16', 1234 }, { 'u16', 0 } }), 200);
check(E.trade.asked_by == 'Aldo', 'trade: request names the asker');
E.on_packet('in', 0x022, pkt(0x022, { { 'u32', 0x1000ABC }, { 'u32', 0 }, { 'u16', 1234 } }), 201);
check(E.trade.open and E.trade.with == 'Aldo', 'trade: start opens it with Aldo');
E.on_packet('in', 0x023, pkt(0x023, { { 'u32', 12 }, { 'u16', 3 }, { 'u16', 4096 }, { 'u8', 20 }, { 'u8', 0 }, { 'pad', 24 } }), 202);
E.on_packet('in', 0x025, pkt(0x025, { { 'u32', 5000 }, { 'u16', 65535 }, { 'u8', 8 }, { 'u8', 0 } }), 203);
local th, mi = E.side_list(E.trade.theirs), E.side_list(E.trade.mine);
check(#th == 1 and th[1].name == 'Fire Crystal' and th[1].count == 12, 'trade: their 12 Fire Crystal');
check(#mi == 1 and mi[1].gil and mi[1].count == 5000, 'trade: my 5000 gil');
check(E.trade.counter == 3 and E.trade.free == 20, 'trade: counter and their free slots');
E.on_packet('in', 0x022, pkt(0x022, { { 'u32', 0x1000ABC }, { 'u32', 2 }, { 'u16', 1234 } }), 204);
check(E.trade.they_ok and not E.trade.me_ok, 'trade: they accepted');
E.on_packet('out', 0x033, pkt(0x033, { { 'u32', 2 }, { 'u16', 3 } }), 205);
check(E.trade.me_ok, 'trade: our own OK (0x033 out)');
E.on_packet('in', 0x023, pkt(0x023, { { 'u32', 0 }, { 'u16', 4 }, { 'u16', 0 }, { 'u8', 20 }, { 'u8', 0 }, { 'pad', 24 } }), 206);
check(not E.trade.they_ok and not E.trade.me_ok and #E.side_list(E.trade.theirs) == 0, 'trade: a removed item clears it and both OKs');
E.on_packet('in', 0x022, pkt(0x022, { { 'u32', 0x1000ABC }, { 'u32', 9 }, { 'u16', 1234 } }), 207);
check(not E.trade.open and E.trade.result == 'end' and E.trade.with == 'Aldo', 'trade: end closes it, remembers with whom');

-- bazaar: open Tenzen's (0x105 out), two items, one sold out, a buy result
E.on_packet('out', 0x105, pkt(0x105, { { 'u32', 0x1000999 }, { 'u16', 77 }, { 'u16', 0 } }), 300);
check(E.bazaar.owner == 'Tenzen', 'bazaar: whose');
local function baz(price, count, id, slot) return pkt(0x105, { { 'u32', price }, { 'u32', count }, { 'u16', 0 }, { 'u16', id }, { 'u8', slot }, { 'pad', 27 } }); end
E.on_packet('in', 0x105, baz(800, 12, 4096, 3), 301);
E.on_packet('in', 0x105, baz(150000, 1, 12345, 1), 301);
check(#E.bazaar.items == 2 and E.bazaar.items[1].slot == 1 and E.bazaar.items[2].count == 12, 'bazaar: two items sorted by slot');
E.on_packet('in', 0x105, baz(0, 0, 0, 1), 302);
check(#E.bazaar.items == 1 and E.bazaar.items[1].id == 4096, 'bazaar: an emptied slot goes');
E.on_packet('in', 0x106, pkt(0x106, { { 'u32', 0 }, { 'str', 'Tenzen', 16 } }), 303);
check(E.bazaar.result == 'ok' and E.bazaar.result_who == 'Tenzen', 'bazaar: purchase ok');

-- delivery: open, an incoming item (long form), taken
local function post_long(cmd, box, slot, result, stat, who, id, stack)
    return pkt(0x04B, { { 'u8', cmd }, { 'u8', box }, { 'u8', slot }, { 'u8', 255 }, { 'u32', 4294967295 }, { 'u8', result }, { 'u8', 1 }, { 'u8', 255 }, { 'u8', 255 },
        { 'u32', stat }, { 'str', who, 16 }, { 'u32', 0 }, { 'u32', 0 }, { 'u32', 0 }, { 'u16', id }, { 'u16', 0 }, { 'u32', 0 }, { 'u32', stack }, { 'pad', 28 } });
end
E.on_packet('in', 0x04B, pkt(0x04B, { { 'u8', 0x0D }, { 'u8', 255 }, { 'u8', 255 }, { 'u8', 255 }, { 'u32', 4294967295 }, { 'u8', 1 }, { 'pad', 7 } }), 400);
check(E.post.open and E.post.mode == 'delivery', 'post: delivery mode');
E.on_packet('in', 0x04B, post_long(0x06, 1, 0, 1, 7, 'Aldo', 4096, 12), 401);
E.on_packet('in', 0x04B, post_long(0x06, 1, 2, 1, 7, 'AH Bastok', 65535, 52000), 401);
local rows = E.post_rows(1);
check(#rows == 2 and rows[1].name == 'Fire Crystal' and rows[1].who == 'Aldo' and rows[2].count == 52000, 'post: two incoming rows');
E.on_packet('in', 0x04B, post_long(0x0A, 1, 0, 1, 7, 'Aldo', 4096, 12), 402);
check(#E.post_rows(1) == 1, 'post: a taken item goes');
E.on_packet('in', 0x04B, pkt(0x04B, { { 'u8', 0x0F }, { 'u8', 255 }, { 'u8', 255 }, { 'u8', 255 }, { 'u32', 0 }, { 'u8', 1 }, { 'pad', 7 } }), 403);
check(not E.post.open and #E.post_rows(1) == 0, 'post: close clears it');

-- auction: a sale in work slot 2 (LandSandBoat's lot_check reply), then cancelled
local function auc(cmd, work, stat, id, q, price, name)
    return pkt(0x04C, { { 'u8', cmd }, { 'u8', work }, { 'u8', 1 }, { 'u8', 0 }, { 'pad', 12 },
        { 'u8', stat }, { 'u8', 0 }, { 'u8', 1 }, { 'u8', 0 }, { 'str', name or '', 16 }, { 'u16', id }, { 'u8', q }, { 'u8', 2 }, { 'u32', price }, { 'u32', 0 }, { 'u32', 0 }, { 'u32', 0 } });
end
E.on_packet('in', 0x04C, auc(0x0D, 2, 3, 640, 0, 9000, 'Me'), 500);
check(E.auc.sales[2] and E.auc.sales[2].name == 'Copper Ore' and E.auc.sales[2].price == 9000 and not E.auc.sales[2].single, 'auc: a stack on sale in slot 2');
E.on_packet('in', 0x04C, auc(0x0C, 2, 0, 0, 0, 0), 501);
check(E.auc.sales[2] == nil, 'auc: cancelled sale goes');

-- selling: our AskCommit (0x04E out: price, inventory slot, item, stacks), the server's fee (0x04C AskCommit), LotIn clears
E.on_packet('out', 0x04E, pkt(0x04E, { { 'u8', 0x04 }, { 'u8', 255 }, { 'u8', 0 }, { 'u8', 0 }, { 'u32', 3800 }, { 'u16', 7 }, { 'u16', 4096 }, { 'u32', 0 } }), 510);
check(E.auc.asking and E.auc.asking.price == 3800 and E.auc.asking.id == 4096 and E.auc.asking.inv == 7 and not E.auc.asking.single, 'auction: our asking price read');
E.on_packet('in', 0x04C, pkt(0x04C, { { 'u8', 0x04 }, { 'u8', 255 }, { 'u8', 1 }, { 'u8', 2 }, { 'u32', 238 }, { 'u16', 7 }, { 'u16', 4096 }, { 'u32', 0 } }), 511);
check(E.auc.ask and E.auc.ask.fee == 238 and E.auc.ask.id == 4096 and E.auc.ask.price == 3800 and not E.auc.ask.single, 'auction: the fee with our price');
E.on_packet('out', 0x04E, pkt(0x04E, { { 'u8', 0x0B }, { 'u8', 255 }, { 'u8', 0 }, { 'u8', 0 }, { 'u32', 3800 }, { 'u16', 7 }, { 'u16', 0 }, { 'u32', 0 } }), 512);
check(E.auc.ask == nil and E.auc.asking == nil, 'auction: LotIn clears the question');
E.on_packet('out', 0x04E, pkt(0x04E, { { 'u8', 0x0E }, { 'u8', 255 }, { 'u8', 0 }, { 'u8', 0 }, { 'u32', 41000 }, { 'u16', 4096 }, { 'u16', 0 }, { 'u32', 1 } }), 513);
check(E.auc.bid and E.auc.bid.price == 41000 and E.auc.bid.id == 4096 and E.auc.bid.single, 'auction: our bid read');

-- a zone change shuts everything
E.on_packet('in', 0x00A, pkt(0x00A, { { 'pad', 8 } }), 600);
check(not E.shop.open and not E.bazaar.open and not E.auc.open, 'zone: all shut');
check(E.shop.quotes[640] == 5, 'zone: vendor quotes survive');
check(E.err == nil, 'no reader raised (' .. tostring(E.err) .. ')');

print(fails == 0 and 'econ_test: all passed' or ('econ_test: ' .. fails .. ' failed'));
os.exit(fails == 0 and 0 or 1);
