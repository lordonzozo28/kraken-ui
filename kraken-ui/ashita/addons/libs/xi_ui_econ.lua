--[[ xi_ui_econ.lua: what Full UI knows about the game's trade and economy windows, read from the zone packets the
game already receives (packet_in) and sends (packet_out). No drawing here; xi_ui_shop.lua and xi_ui_trade.lua draw.

Every layout below was checked against LandSandBoat (base c8faae5, src/map/packets) and atom0s' XiPackets. Offsets
are from the start of the packet as Ashita hands it over (the 4-byte header included, so a field at 0x00 of the
packet data is at 0x04 here).

  in  0x03C shop list      0x04 u16 offset, then 12-byte entries from 0x08: price u32, item u16, shop index u8, pad,
                           skill u16, guild u16
  in  0x03D shop sell      0x04 price u32, 0x08 inventory slot u8, 0x09 type u8, 0x0C count u32 (an appraisal)
  in  0x03F shop buy       0x04 shop index u16, 0x06 state u8, 0x08 count u32
  in  0x021 trade request  0x04 unique no u32, 0x08 act index u16
  in  0x022 trade result   0x04 unique no u32, 0x08 kind u32 (0 start, 1 cancel, 2 make, 3 make cancel, 4-8 errors,
                           9 end), 0x0C act index u16
  in  0x023 their item     0x04 count u32, 0x08 trade counter u16, 0x0A item u16, 0x0C free slots u8, 0x0D trade slot u8
  in  0x025 my item        0x04 count u32, 0x08 item u16, 0x0A trade slot u8, 0x0B inventory slot u8
  in  0x105 bazaar item    0x04 price u32, 0x08 count u32, 0x0C tax u16, 0x0E item u16, 0x10 bazaar slot u8
  in  0x106 bazaar buy     0x04 state u32 (0 ok, 1 error, 2 sold out), 0x08 name[16]
  in  0x04B delivery       0x04 command, 0x05 box (1 incoming, 2 outgoing), 0x06 slot, 0x07 item slot, 0x08 stacks i32,
                           0x0C result, 0x0D-0x0F params; the long form (0x58) adds 0x10 stat u32, 0x14 name[16]
                           (from / to), 0x30 item u16, 0x34 kind, 0x38 stack u32
  in  0x04C auction        0x04 command, 0x05 work index, 0x06 result, 0x07 status, 0x08 param[12],
                           0x14 parcel: stat u8, 0x16 item index, 0x18 name[16], 0x28 item u16, 0x2A quantity u8,
                           0x2B category, 0x2C price u32
  out 0x032 trade request  0x04 unique no u32, 0x08 act index u16 (who we asked)
  out 0x033 trade answer   0x04 kind u32 (2 OK, 3 OK taken back), 0x08 trade counter u16
  out 0x105 bazaar view    0x04 unique no u32, 0x08 act index u16 (whose bazaar we opened)

The Auction House's search results and price history are NOT here: the game gets them from the search server (a
separate TCP link, LandSandBoat src/search), which addons do not see. Browsing stays the game's own window until the
host passes those replies on.

  E.on_packet(dir, id, data, now)   dir 'in' | 'out'
  E.shop, E.trade, E.bazaar, E.post, E.auc   the state (see each reset below)
  E.reset(what)                      'shop' | 'trade' | 'bazaar' | 'post' | 'auc' | nil (all; a zone change) --]]

local E = {};
E.G = nil;   -- xi_ui_game (names, entities); set by the caller, so the tests can run without the game

local function u8(s, o) return s:byte(o + 1) or 0; end
local function u16(s, o) return u8(s, o) + u8(s, o + 1) * 256; end
local function u32(s, o) return u16(s, o) + u16(s, o + 2) * 65536; end
local function i8(s, o) local v = u8(s, o); return v >= 128 and v - 256 or v; end
local function i32(s, o) local v = u32(s, o); return v >= 2147483648 and v - 4294967296 or v; end
local function str(s, o, n) return (s:sub(o + 1, o + n):match('^[^%z]*')) or ''; end
E.u8, E.u16, E.u32, E.str = u8, u16, u32, str;

E.GIL = 65535;   -- the trade window's gil line: item 0xFFFF

local function name_of(id)
    if (id == E.GIL) then return 'Gil'; end
    if (E.G and E.G.item_name) then local ok, n = pcall(E.G.item_name, id); if (ok and n) then return n; end end
    return 'Item ' .. tostring(id);
end
E.name_of = name_of;
local function entity_name(idx)
    if (E.G and E.G.entity and idx and idx > 0) then
        local ok, e = pcall(E.G.entity, idx);
        if (ok and e and e.name) then return e.name; end
    end
    return nil;
end

---------------------------------------------------------------------------------------------------------------------
-- state
---------------------------------------------------------------------------------------------------------------------
function E.reset(what)
    if (what == nil or what == 'shop') then
        -- goods: by shop index (the game's own order); quotes: item id -> per-unit price a vendor quoted
        E.shop = { open = false, goods = {}, by_index = {}, at = 0, last_buy = nil, quotes = (E.shop and E.shop.quotes) or {}, last_quote = nil,
            serial = ((E.shop and E.shop.serial) or 0) + 1 };
    end
    if (what == nil or what == 'trade') then
        -- with: their name; theirs / mine: trade slot (0-8) -> { id, count, name }; they_ok / me_ok: accepted
        E.trade = { open = false, asked_by = nil, asked_at = 0, with = nil, with_idx = nil, theirs = {}, mine = {}, counter = 0,
            they_ok = false, me_ok = false, result = nil, result_at = 0, free = nil };
    end
    if (what == nil or what == 'bazaar') then
        E.bazaar = { open = false, owner = nil, owner_idx = nil, items = {}, by_slot = {}, at = 0, result = nil, result_at = 0 };
    end
    if (what == nil or what == 'post') then
        -- boxes[1] incoming, boxes[2] outgoing: slot (0-7) -> { id, count, who, stat }
        E.post = { open = false, mode = nil, boxes = { {}, {} }, at = 0, last = nil };
    end
    if (what == nil or what == 'auc') then
        -- sales: work index (0-6) -> { id, count, price, stat, name }
        E.auc = { open = false, sales = {}, at = 0, last = nil };
    end
end
E.reset();

-- the trade window's sides as sorted lists: { slot, id, count, name, gil }
local function side_list(t)
    local out = {};
    for slot, it in pairs(t) do
        if (it.id and it.id > 0 and it.count and it.count > 0) then
            out[#out + 1] = { slot = slot, id = it.id, count = it.count, name = name_of(it.id), gil = it.id == E.GIL };
        end
    end
    table.sort(out, function (a, b) if (a.gil ~= b.gil) then return a.gil; end return a.slot < b.slot; end);
    return out;
end
E.side_list = side_list;

-- the delivery box as sorted rows: { box, slot, id, count, name, who, stat }
function E.post_rows(box)
    local out = {};
    for slot, it in pairs(E.post.boxes[box] or {}) do
        out[#out + 1] = { box = box, slot = slot, id = it.id, count = it.count, name = name_of(it.id), who = it.who, stat = it.stat };
    end
    table.sort(out, function (a, b) return a.slot < b.slot; end);
    return out;
end

---------------------------------------------------------------------------------------------------------------------
-- the packets
---------------------------------------------------------------------------------------------------------------------
local IN, OUT = {}, {};

IN[0x03C] = function (d, now)
    local S = E.shop;
    local n = math.floor((#d - 8) / 12);
    -- a new shop (its list comes in parts): the first after a while, or (review) a part that starts again at an index
    -- already listed - the next vendor's list never lands under the last one's. S.serial counts the lists.
    local again = false;
    for i = 0, n - 1 do
        local id = u16(d, 8 + i * 12 + 4);
        if (id ~= 0 and id ~= 65535) then again = S.by_index[u8(d, 8 + i * 12 + 6)] ~= nil; break; end
    end
    if (not S.open or now - S.at > 30 or again) then S.goods, S.by_index = {}, {}; S.serial = (S.serial or 0) + 1; end
    S.open, S.at = true, now;
    for i = 0, n - 1 do
        local o = 8 + i * 12;
        local price, id, idx = u32(d, o), u16(d, o + 4), u8(d, o + 6);
        if (id ~= 0 and id ~= 65535) then
            local g = S.by_index[idx];
            if (g == nil) then g = { index = idx }; S.by_index[idx] = g; S.goods[#S.goods + 1] = g; end
            g.id, g.price, g.name, g.skill, g.guild = id, price, name_of(id), u16(d, o + 8), u16(d, o + 10);
        end
    end
    table.sort(S.goods, function (a, b) return a.index < b.index; end);
end

IN[0x03D] = function (d, now)
    -- an appraisal: the price of one stack of what sits in this inventory slot; kept per unit by item id
    local price, slot, kind, count = u32(d, 4), u8(d, 8), u8(d, 9), u32(d, 12);
    local id = nil;
    if (E.G and E.G.bag_items) then
        local ok, list = pcall(E.G.bag_items, 0);
        if (ok and list) then for _, it in ipairs(list) do if (it.slot == slot) then id = it.id; count = (count > 0) and count or it.count; end end end
    end
    if (kind == 1) then   -- (type 1: the sale went through; sellband's sims send it so)
        E.shop.sold = (E.shop.sold or 0) + 1; E.shop.last_sale = { slot = slot, at = now };
        return;
    end
    E.shop.last_quote = { slot = slot, price = price, count = count, id = id, at = now };
    if (id and count and count > 0) then E.shop.quotes[id] = price / count; end
end

IN[0x03F] = function (d, now)
    E.shop.last_buy = { index = u16(d, 4), state = u8(d, 6), count = u32(d, 8), at = now };
end

IN[0x021] = function (d, now)
    local T = E.trade;
    T.asked_by, T.asked_idx, T.asked_at = entity_name(u16(d, 8)) or 'Someone', u16(d, 8), now;
end

E.TRADE_KINDS = { [0] = 'start', 'cancel', 'make', 'make_cancel', 'error', 'not_found', 'busy', 'they_trade', 'logout', 'end' };
IN[0x022] = function (d, now)
    local T = E.trade;
    local kind = E.TRADE_KINDS[u32(d, 8)] or 'error';
    local idx = u16(d, 12);
    if (kind == 'start') then
        local who = entity_name(idx) or T.asked_by or T.with or 'Someone';
        E.reset('trade');
        T = E.trade;
        T.open, T.with, T.with_idx = true, who, idx;
    elseif (kind == 'make') then
        T.they_ok = true;   -- (the server tells only the other side; our own OK is our 0x033 out)
    elseif (kind == 'make_cancel') then
        T.they_ok, T.me_ok = false, false;
    else
        -- cancel, end, an error: the window is gone
        local was = T.with;
        E.reset('trade');
        E.trade.result, E.trade.result_at, E.trade.with = kind, now, was;
    end
end

IN[0x023] = function (d, now)
    local T = E.trade;
    local count, counter, id, free, slot = u32(d, 4), u16(d, 8), u16(d, 10), u8(d, 12), u8(d, 13);
    T.counter, T.free = counter, free;
    if (id == 0 or count == 0) then T.theirs[slot] = nil; else T.theirs[slot] = { id = id, count = count }; end
    T.they_ok, T.me_ok = false, false;   -- (a change unaccepts both, as the game does)
end

IN[0x025] = function (d, now)
    local T = E.trade;
    local count, id, slot, inv = u32(d, 4), u16(d, 8), u8(d, 10), u8(d, 11);
    if (id == 0 or count == 0) then T.mine[slot] = nil; else T.mine[slot] = { id = id, count = count, inv = inv }; end
    T.they_ok, T.me_ok = false, false;
end

IN[0x105] = function (d, now)
    local B = E.bazaar;
    if (not B.open or now - B.at > 30) then B.items, B.by_slot = {}, {}; end
    B.open, B.at = true, now;
    local price, count, tax, id, slot = u32(d, 4), u32(d, 8), u16(d, 12), u16(d, 14), u8(d, 16);
    local it = B.by_slot[slot];
    if (id == 0 or count == 0) then
        if (it) then for k, v in ipairs(B.items) do if (v == it) then table.remove(B.items, k); break; end end B.by_slot[slot] = nil; end
        return;
    end
    if (it == nil) then it = { slot = slot }; B.by_slot[slot] = it; B.items[#B.items + 1] = it; end
    it.id, it.count, it.price, it.tax, it.name = id, count, price, tax, name_of(id);
    table.sort(B.items, function (a, b) return a.slot < b.slot; end);
end

E.BAZAAR_STATES = { [0] = 'ok', 'error', 'sold_out' };
IN[0x106] = function (d, now)
    E.bazaar.result, E.bazaar.result_at = E.BAZAAR_STATES[u32(d, 4)] or 'error', now;
    E.bazaar.result_who = str(d, 8, 16);
end

E.POST_CMDS = { 'work', 'set', 'send', 'cancel', 'check', 'recv', 'confirm', 'accept', 'reject', 'get', 'clear', 'query',
    'deli_open', 'post_open', 'post_close' };
IN[0x04B] = function (d, now)
    local P = E.post;
    local cmd = E.POST_CMDS[u8(d, 4)] or '?';
    local box, slot, result = i8(d, 5), i8(d, 6), i8(d, 12);
    P.last, P.at = { cmd = cmd, box = box, slot = slot, result = result }, now;
    if (cmd == 'deli_open' or cmd == 'post_open') then
        E.reset('post');
        P = E.post;
        P.open, P.mode, P.at = true, (cmd == 'deli_open') and 'delivery' or 'post', now;
        return;
    elseif (cmd == 'post_close') then
        E.reset('post');
        return;
    end
    P.open = true;
    if ((box ~= 1 and box ~= 2) or slot < 0 or slot > 7) then return; end
    local b = P.boxes[box];
    -- an item's whole state comes in the long form only (0x58 bytes: up to the stack at 0x38)
    if (#d >= 0x3C) then
        local id, stat = u16(d, 0x30), u32(d, 0x10);
        local taken = (cmd == 'get' or cmd == 'clear' or cmd == 'reject') and result == 1;
        if (taken or id == 0) then b[slot] = nil;
        else b[slot] = { id = id, count = u32(d, 0x38), who = str(d, 0x14, 16), stat = stat }; end
    elseif ((cmd == 'get' or cmd == 'clear' or cmd == 'reject') and result == 1) then
        b[slot] = nil;
    end
end

E.AUC_CMDS = { [2] = 'open', [4] = 'ask_commit', [5] = 'info', [0x0A] = 'work_check', [0x0B] = 'lot_in', [0x0C] = 'lot_cancel',
    [0x0D] = 'lot_check', [0x0E] = 'bid' };
IN[0x04C] = function (d, now)
    local A = E.auc;
    local cmd = E.AUC_CMDS[u8(d, 4)] or '?';
    local work, result = i8(d, 5), i8(d, 6);
    A.open, A.at = true, now;
    A.last = { cmd = cmd, work = work, result = result, price = u32(d, 8), item = u16(d, 12), at = now };
    if (cmd == 'ask_commit') then
        -- the server's answer before the sale is confirmed: Commission (the fee) 0x08, ItemWorkIndex 0x0C, ItemNo 0x0E,
        -- ItemStacks 0x10 (0 a stack, 1 a single) - LandSandBoat s2c_0x04c_auc.cpp / GP_AUC_PARAM_ASKCOMMIT
        A.ask = { fee = u32(d, 8), inv = u16(d, 12), id = u16(d, 14), single = u32(d, 16) ~= 0, at = now, result = result,
            price = (A.asking and A.asking.id == u16(d, 14)) and A.asking.price or nil };
    end
    if ((cmd == 'lot_check' or cmd == 'info' or cmd == 'work_check' or cmd == 'lot_cancel') and work >= 0 and work <= 6) then
        local stat, id = u8(d, 0x14), u16(d, 0x28);
        if (id == 0 or stat == 0) then A.sales[work] = nil;
        else
            -- quantity: 1 - stack in LandSandBoat's own words (0 a stack, 1 a single): a stack shown as the item's stack size
            local q = u8(d, 0x2A);
            A.sales[work] = { id = id, single = q ~= 0, price = u32(d, 0x2C), stat = stat, name = name_of(id), seller = str(d, 0x18, 16) };
        end
    end
end

OUT[0x032] = function (d, now)
    E.trade.asking = { idx = u16(d, 8), at = now, name = entity_name(u16(d, 8)) };
end

-- 0x033 out: our answer in the trade window: 0x04 kind (2 OK, 3 take the OK back, 1 cancel), 0x08 trade counter
OUT[0x033] = function (d, now)
    local k = u32(d, 4);
    if (k == 2) then E.trade.me_ok = true; elseif (k == 3) then E.trade.me_ok = false; end
end

-- 0x04E our own auction commands (read only): AskCommit 0x04 (price 0x08, inventory slot 0x0C, item 0x0E, stacks
-- 0x10), Bid 0x0E (price 0x08, item 0x0C, stacks 0x10) - GP_AUC_PARAM_ASKCOMMIT / GP_AUC_PARAM_BID
OUT[0x04E] = function (d, now)
    local cmd = E.AUC_CMDS[u8(d, 4)];
    if (cmd == 'ask_commit') then
        E.auc.asking = { price = u32(d, 8), inv = u16(d, 12), id = u16(d, 14), single = u32(d, 16) ~= 0, at = now };
    elseif (cmd == 'bid') then
        E.auc.bid = { price = u32(d, 8), id = u16(d, 12), single = u32(d, 16) ~= 0, at = now };
    elseif (cmd == 'lot_in') then
        E.auc.ask, E.auc.asking = nil, nil;
    end
end

OUT[0x105] = function (d, now)
    E.reset('bazaar');
    E.bazaar.owner_idx = u16(d, 8);
    E.bazaar.owner = entity_name(u16(d, 8));
    E.bazaar.at = now;
end

-- 0x00A (zone in): everything shut
IN[0x00A] = function () E.reset(); end

function E.on_packet(dir, id, data, now)
    local f = (dir == 'out') and OUT[id] or IN[id];
    if (f == nil or type(data) ~= 'string') then return false; end
    local ok, err = pcall(f, data, now or 0);
    if (not ok) then E.err = err; end
    return ok;
end
E.handles = function (dir, id) return ((dir == 'out') and OUT[id] or IN[id]) ~= nil; end

return E;
