--[[ xi_auc_send.lua (packets lane): the Auction House's bid and sale as the client's own 0x04E, only at a counter.

Onzozo approved (2026-12-08) "Auction House bid and sell, only while you're at a counter, with a two-tap confirm".
"At a counter" is read, never assumed: the game itself sent its 0x04E WorkCheck (what its AH window sends when it
opens: command 0x0A, work index -1) in this zone, and one of its AH windows ('auc...') is in front right now (the
sheet that draws over it calls A.seen each frame). Leaving the window, a zone or the server's error ends it. There
is no open-AH-anywhere: nothing here can open the AH.

    A.on_packet(dir, id, data, injected)
    A.seen(now)                      the game's AH window is in front this frame
    A.at_counter(now)                true, or false + why
    A.free_slot(E, now)              the next empty sale slot (0-6) the game knows of, or nil + why
    A.bid(E, id, single, price)      one 0x04E Bid; true or false + why. The answer: A.result.bid
    A.ask(E, inv, id, single, price) a sale's first step (0x04E AskCommit: the server quotes the fee): A.quote
    A.sell(E)                        the sale itself (0x04E LotIn) for the quote just answered; A.result.sell

Packet (LandSandBoat c2s/0x04e_auc.h + atom0s world/client/0x004E; Windower fields.lua agrees on every offset below):
  0x04 Command u8, 0x05 AucWorkIndex i8, 0x06 Result 0, 0x07 ResultStatus 0, then Param (12 bytes):
    Bid       0x0E  BidPrice u32, ItemNo u16, pad u16, ItemStacks u32 (0 a stack, 1 one)    work: the next free slot
    AskCommit 0x04  Commission u32 (the price), ItemWorkIndex u16 (inventory slot), ItemNo u16, ItemStacks u32
    LotIn     0x0B  LimitPrice u32, ItemWorkIndex u16, pad u16, ItemStacks u32           work: the next free slot
  then Parcel (40 bytes) all zero from the client. The server checks: price 1..999,999,999, stacks 0/1, work 0..6.
Answers (in 0x04C, read by xi_ui_econ too): 0x06 Result: 1 done; 0xC5 (197) refused (a bid too low, no seller at that
price, a fee you can not pay); 0xE5 an error (full inventory, a Rare you have). AskCommit's answer carries the fee at
0x08.
--]]
local S = require('xi_ui_send');
local A = { visit = nil, front_at = nil, quote = nil, result = {}, flog = nil };
A.FRONT = 1.5;        -- seconds without the game's AH window in front before "at the counter" ends
A.SETTLE = 1.0;       -- seconds after WorkCheck before the sale slots are trusted (the server's slot list arrives)
A.QUOTE_LIFE = 60;    -- a fee quote older than this must be asked again

local function u8(s, o) return s:byte(o + 1) or 0; end
local function u16(s, o) return u8(s, o) + u8(s, o + 1) * 256; end
local function u32(s, o) return u16(s, o) + u16(s, o + 2) * 65536; end
local function i8(s, o) local v = u8(s, o); return v >= 128 and v - 256 or v; end
local function note(s) if (A.flog) then pcall(A.flog, 'auction: ' .. s); end end
local function clock() if (xi and xi.clock) then return xi.clock(); end return os.clock(); end

function A.on_packet(dir, id, data, injected)
    if (type(data) ~= 'string') then return; end
    if (dir == 'out' and id == 0x04E and #data >= 8 and not injected and not S.ours()) then
        if (u8(data, 4) == 0x0A and i8(data, 5) == -1) then
            A.visit = { at = clock() };
            A.quote = nil;
            note('the game opened the AH (WorkCheck)');
        end
    elseif (dir == 'in' and id == 0x04C and #data >= 0x10) then
        local cmd, res = u8(data, 4), u8(data, 6);
        local t = clock();
        if (cmd == 0x04 and A.quote and A.quote.asked and not A.quote.fee and not A.quote.refused) then
            -- (AH fix, Windower AuctionHelper's check) the answer is for this item: its ItemWorkIndex and ItemNo
            -- (0x0C, 0x0E) are the ones we asked about; another answer (the game's own window) is not ours
            local inv, id = u16(data, 12), u16(data, 14);
            if (inv ~= A.quote.inv or id ~= A.quote.id) then note(('fee answer for slot %d item %d: not ours'):format(inv, id));
            elseif (res == 1) then A.quote.fee = u32(data, 8); A.quote.at = t; note('fee quoted ' .. A.quote.fee);
            else A.quote.refused = res; note('fee refused ' .. res); end
        elseif (cmd == 0x0E and A.result.bid and A.result.bid.waiting) then
            A.result.bid.waiting, A.result.bid.code, A.result.bid.at = false, res, t;
            note('bid answer ' .. res);
        elseif (cmd == 0x0B and A.result.sell and A.result.sell.waiting) then
            A.result.sell.waiting, A.result.sell.code, A.result.sell.at = false, res, t;
            A.quote = nil;
            note('sale answer ' .. res);
        end
    elseif (dir == 'in' and (id == 0x00A or id == 0x00B)) then
        A.visit, A.quote, A.front_at = nil, nil, nil;
    end
end

function A.seen(now) A.front_at = now or clock(); end

function A.at_counter(now)
    now = now or clock();
    if (A.visit == nil) then return false, 'Open the Auction House at a counter first'; end
    if (A.front_at == nil or now - A.front_at > A.FRONT) then return false, 'The Auction House window is not open'; end
    return true;
end

function A.free_slot(E, now)
    now = now or clock();
    if (A.visit == nil or now - A.visit.at < A.SETTLE) then return nil, 'Reading your sales'; end
    local sales = (E and E.auc and E.auc.sales) or {};
    for w = 0, 6 do if (sales[w] == nil) then return w; end end
    return nil, 'All 7 of your sale slots are in use';
end

local function price_ok(p) p = tonumber(p); return p ~= nil and p == math.floor(p) and p >= 1 and p <= 999999999; end
local function body(cmd, work, p1, p2, p3, p4)
    return S.le(cmd, 1) .. S.le(work, 1) .. '\0\0' .. S.le(p1, 4) .. S.le(p2, 2) .. S.le(p3, 2) .. S.le(p4, 4) .. string.rep('\0', 40);
end
A.body = body;

function A.bid(E, id, single, price)
    local now = clock();
    local ok, why = A.at_counter(now);
    if (not ok) then return false, why; end
    if (not price_ok(price)) then return false, 'Price must be 1 to 999,999,999'; end
    if (type(id) ~= 'number' or id <= 0 or id >= 65535) then return false, 'No item'; end
    if (A.result.bid and A.result.bid.waiting and now - A.result.bid.sent < 5) then return false, 'Waiting for the last bid'; end
    local work = A.free_slot(E, now) or 0;   -- (a bid takes no sale slot; LandSandBoat checks the index is 0..6)
    local sent, w2 = S.send('auction', 0x04E, body(0x0E, work, price, id, 0, single and 1 or 0));
    if (not sent) then return false, 'Not sent: ' .. tostring(w2); end
    A.result.bid = { waiting = true, sent = now, id = id, single = single, price = price };
    note(('bid %d gil on %d (%s)'):format(price, id, single and 'single' or 'stack'));
    return true;
end

-- the sale, step 1: ask the fee (what the game does when you enter a price)
function A.ask(E, inv, id, single, price)
    local now = clock();
    local ok, why = A.at_counter(now);
    if (not ok) then return false, why; end
    if (not price_ok(price)) then return false, 'Price must be 1 to 999,999,999'; end
    if (type(inv) ~= 'number' or inv < 1 or inv > 80) then return false, 'No item'; end
    local slot, sw = A.free_slot(E, now);
    if (slot == nil) then return false, sw; end
    local sent, w2 = S.send('auction', 0x04E, body(0x04, 0, price, inv, id, single and 1 or 0));
    if (not sent) then return false, 'Not sent: ' .. tostring(w2); end
    A.quote = { asked = now, inv = inv, id = id, single = single, price = price };
    note(('ask fee: %d gil for slot %d item %d'):format(price, inv, id));
    return true;
end

-- the sale, step 2 (after the two-tap confirm): put it up, at the price and slot the fee was quoted for
function A.sell(E, still_there)
    local now = clock();
    local ok, why = A.at_counter(now);
    if (not ok) then return false, why; end
    local q = A.quote;
    if (q == nil or q.fee == nil) then return false, 'Ask the fee first'; end
    if (now - (q.at or 0) > A.QUOTE_LIFE) then A.quote = nil; return false, 'The fee quote is old: ask again'; end
    if (still_there and not still_there(q.inv, q.id)) then A.quote = nil; return false, 'The item moved'; end
    local slot, sw = A.free_slot(E, now);
    if (slot == nil) then return false, sw; end
    local sent, w2 = S.send('auction', 0x04E, body(0x0B, slot, q.price, q.inv, 0, q.single and 1 or 0));
    if (not sent) then return false, 'Not sent: ' .. tostring(w2); end
    A.result.sell = { waiting = true, sent = now, id = q.id, price = q.price, single = q.single, slot = slot };
    note(('sell %d for %d gil in slot %d'):format(q.id, q.price, slot));
    return true;
end

A.ANSWER = { [1] = 'Done', [0xC5] = 'Refused by the Auction House', [0xE5] = 'Could not: check your inventory' };
return A;
