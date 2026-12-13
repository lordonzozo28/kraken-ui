--[[ xi_ui_aucpk.lua (packets lane): Buy and Sell on the Auction House sheet, sent as the client's own 0x04E
(xi_auc_send), with a two-tap confirm. Drawn inside xi_ui_auction's sheet while the game's AH window is in front.

  Buy    find an item by name (the game's item names, read once in the background), Single or Stack, the price
         (iOS's number pad), then "Bid N gil" and "Tap again to bid": one 0x04E Bid. The answer shows under it.
  Sell   an inventory item that can go on the AH (not Ex, not worn, not in your bazaar), Single or Stack, the price;
         the fee is asked at once (the game's own first step, nothing is put up: Windower's AuctionHelper does the
         same, AskCommit then LotIn on the answer), then "Sell for N gil" and "Tap again": one 0x04E LotIn into
         your next free sale slot.

(AH fix, 2026-12-09, Onzozo: "I can set price but nothing happens") the price came back from iOS's number pad into the
native bridge's queue, but it was read only through env.nat, which is nil unless Layout -> iOS controls -> Lists is
on: the price was never taken and nothing was ever sent. The answer is now read from xi_ui_native itself, whatever
the switches (as the pad is used whatever they are), and every state says what comes next.

  P.draw(dl, env, z, x, y, w, h, mode)   mode 'buy' | 'sell'; returns 'back' when its Back is tapped
  P.reset()
--]]
local K = require('xi_ui_ios');
local okG, G = pcall(require, 'xi_ui_game');
if (not okG) then G = nil; end
local A = require('xi_auc_send');
local E = require('xi_ui_econ');

local P = { mode = nil, query = '', sel = nil, single = true, price = nil, armed = nil, msg = nil, idx = nil, idx_next = 1, sim = nil };
P.ARM = 4;            -- seconds a first tap stays armed
P.MAX_ID = 30000;     -- item ids scanned for names
P.SCAN = 1500;        -- ids read a frame

local function now() return (G and G.now()) or os.clock(); end
local function fmt(n)
    local s = tostring(math.floor(n or 0));
    while true do local r, k = s:gsub('^(%d+)(%d%d%d)', '%1,%2'); s = r; if (k == 0) then break; end end
    return s;
end

function P.reset() P.sel, P.price, P.armed, P.msg, P.query, P.single, P.auto = nil, nil, nil, nil, '', true, nil; A.quote = nil; end
local function gil() if (P.sim and P.sim.gil) then return P.sim.gil; end return (G and G.gil and G.gil()) or nil; end

-- the names, a slice a frame: { { id, name, low, stack } }
local function scan()
    if (P.sim and P.sim.names) then P.idx = P.sim.names; return; end
    P.idx = P.idx or {};
    if (P.idx_next > P.MAX_ID or G == nil) then return; end
    local last = math.min(P.MAX_ID, P.idx_next + P.SCAN - 1);
    for id = P.idx_next, last do
        local it = G.item(id);
        local nm = it and it.Name and (it.Name[1] or it.Name[0]);
        if (type(nm) == 'string') then nm = require('xi_text').game(nm); end   -- (r17m) searched and shown as UTF-8
        if (type(nm) == 'string' and nm ~= '' and nm ~= '.') then
            local fl = tonumber(it.Flags) or 0;
            if (math.floor(fl / 0x4000) % 2 == 0 and math.floor(fl / 0x40) % 2 == 0) then   -- not Ex, not "no auction"
                P.idx[#P.idx + 1] = { id = id, name = nm, low = nm:lower(), stack = tonumber(it.StackSize) or 1 };
            end
        end
    end
    P.idx_next = last + 1;
end

local function matches(q)
    q = (q or ''):lower():gsub('^%s+', ''):gsub('%s+$', '');
    if (#q < 2) then return {}; end
    local out = {};
    for _, e in ipairs(P.idx or {}) do
        local at = e.low:find(q, 1, true);
        if (at) then out[#out + 1] = { e = e, score = (at == 1) and 0 or 1 }; end
    end
    table.sort(out, function (a, b) if (a.score ~= b.score) then return a.score < b.score; end return a.e.name < b.e.name; end);
    local r = {};
    for i = 1, math.min(#out, 30) do r[i] = out[i].e; end
    return r;
end
P.matches = matches;

local function sellable()
    local list = (P.sim and P.sim.inv) or (G and G.bag_items(0)) or {};
    local out = {};
    for _, e in ipairs(list) do
        local fl = e.it and tonumber(e.it.Flags) or 0;
        if (not e.ex and not e.equipped and not e.bazaar and not e.ls and math.floor(fl / 0x40) % 2 == 0) then out[#out + 1] = e; end
    end
    return out;
end

local function still_there(inv, id)
    for _, e in ipairs(sellable()) do if (e.slot == inv and e.id == id) then return true; end end
    return false;
end

local function ask_price(env, title)
    if (xi and xi.ui and type(xi.ui.nat_number) == 'function') then
        if (P.native) then P.native.take('aucpk_price'); end   -- (an old answer never sets this price)
        pcall(xi.ui.nat_number, 'aucpk_price', title, 'Gil', P.price and tostring(P.price) or '');
        P.asking_price = true;
    else
        P.msg = 'Enter the price on the phone';
    end
end

-- (AH fix) the pad's answer comes through the native bridge's own queue: read it there, not through env.nat (only
-- set when the native lists are on)
local okN, Native = pcall(require, 'xi_ui_native');
if (not okN or type(Native) ~= 'table') then Native = nil; end
P.native = Native;
local function take_price(env)
    local Nat = P.native or (env and env.nat);
    if (not (Nat and P.asking_price)) then return; end
    for _, e in ipairs(Nat.take('aucpk_price')) do
        if (e.kind == 'number') then
            local v = tonumber((tostring(e[1] or ''):gsub('[^%d]', '')));
            if (v and v >= 1 and v <= 999999999) then P.price = v; P.armed = nil; A.quote = nil; P.auto = nil; P.msg = nil;
                if (A.flog) then pcall(A.flog, 'auction: price set ' .. v); end
            else P.msg = 'Price must be 1 to 999,999,999'; end
            P.asking_price = false;
        elseif (e.kind == 'cancel') then P.asking_price = false; end
    end
end

local function armed(key) return P.armed and P.armed.key == key and now() - P.armed.t < P.ARM; end

-- one line under the buttons: the server's answer, or what is missing
local function answer_line(kind)
    local r = A.result[kind];
    if (r == nil) then return nil; end
    if (r.waiting and now() - (r.sent or now()) > 3) then return 'Did not go through: no answer in 3 s (not sent again)', K.C.red; end   -- (r17k review)
    if (r.waiting) then return 'Waiting for the Auction House…', K.C.label2; end
    if (now() - (r.at or 0) > 30) then return nil; end
    if (r.code == 1) then return (kind == 'bid') and ('Bought for ' .. fmt(r.price) .. ' gil') or ('On sale for ' .. fmt(r.price) .. ' gil'), K.C.green; end
    return (A.ANSWER[r.code] or ('Answer ' .. tostring(r.code))), K.C.red;
end

local function head(dl, z, x, y, w, title)
    local C, T = K.C, K.T;
    local back = K.button(dl, z, x + 12, y, 74, 36, 'Back', 'plain', T.body);
    K.text_c(dl, x, K.vc(y, 36, T.headline), w, T.headline, C.label, title, 'semibold');
    return back;
end

local function options(dl, z, x, y, w, stack_ok)
    local C, T = K.C, K.T;
    local items = stack_ok and { 'Single', 'Stack' } or { 'Single' };
    -- (AH fix) the segment gets its own zone: K.segmented takes a tap anywhere in its zone's height, so with the
    -- sheet's zone every tap below it (Bid, Sell, their "Tap again") also chose Single, which dropped the armed tap
    -- and the fee quote: the second tap re-armed, the sale re-asked its fee, and nothing ever went
    local zs = K.zone('##aucpk_single', x + 16, y, w - 32, 32);
    local s = K.segmented(dl, zs, x + 16, y, w - 32, 32, items, (P.single or not stack_ok) and 1 or 2);
    if (s) then P.single = (s == 1); P.armed = nil; A.quote = nil; end
    if (not stack_ok) then P.single = true; end
    local py = y + 42;
    local label = P.price and (fmt(P.price) .. ' gil') or 'Set a price';
    K.text(dl, x + 20, py + 10, T.body, C.label2, 'Price');
    local tap = K.button(dl, z, x + w - 16 - 170, py, 170, 36, label, P.price and 'plain' or 'filled', T.body);
    return tap, py + 46;
end

function P.draw(dl, env, z, x, y, w, h, mode)
    local C, T = K.C, K.T;
    if (P.mode ~= mode) then P.reset(); P.mode = mode; end
    A.seen(now());
    take_price(env);
    local at, why = A.at_counter(now());
    if (head(dl, z, x, y, w, (mode == 'buy') and 'Buy an item' or 'Sell an item')) then P.reset(); P.mode = nil; return 'back'; end
    local cy = y + 44;
    if (not at) then K.text(dl, x + 20, cy, T.footnote, C.red, K.fit(why, T.footnote, w - 40)); return; end
    if (mode == 'buy') then
        scan();
        if (P.sel == nil) then
            local Nat = env.nat;
            if (Nat) then
                Nat.search('aucpk_q', x + 16, cy, w - 32, 34, 'Item name', P.query, false);
                for _, e in ipairs(Nat.take('aucpk_q')) do if (e.kind == 'text') then P.query = e[1] or ''; end end
            else
                K.rect(dl, x + 16, cy, w - 32, 34, C.fill, 10);
                K.text(dl, x + 28, K.vc(cy, 34, T.body), T.body, (P.query ~= '') and C.label or C.label3, (P.query ~= '') and P.query or 'Item name');
            end
            cy = cy + 42;
            local rows = {};
            for _, e in ipairs(matches(P.query)) do
                rows[#rows + 1] = { key = 'm' .. e.id, title = e.name, sub = (e.stack > 1) and ('Stacks of ' .. e.stack) or 'Single only', h = 44, e = e, chevron = true };
            end
            local done = P.idx_next > P.MAX_ID or (P.sim ~= nil);
            local foot = (#P.query < 2) and 'Type two letters or more' or ((#rows == 0) and (done and 'No item by that name' or 'Still reading item names…') or nil);
            local t = K.list(dl, z, K.scroll('aucpk_buy'), x, cy, w, h - (cy - y), { { rows = rows, footer = foot } }, { top = -6 });
            if (t and t.e) then P.sel = t.e; P.single = true; P.price = nil; P.armed = nil; K.haptic('light'); end
            return;
        end
        local e = P.sel;
        K.text(dl, x + 20, cy, T.body, C.label, K.fit(e.name, T.body, w - 100), 'semibold');
        if (K.button(dl, z, x + w - 16 - 74, cy - 6, 74, 30, 'Change', 'plain', T.footnote)) then P.sel = nil; P.armed = nil; return; end
        cy = cy + 30;
        local tap_price, ny = options(dl, z, x, cy, w, e.stack > 1);
        if (tap_price) then ask_price(env, 'Bid on ' .. e.name); end
        cy = ny + 6;
        local g = gil();
        if (P.price and g and P.price > g) then
            K.text(dl, x + 20, cy, T.footnote, C.red, K.fit(('You have %s gil'):format(fmt(g)), T.footnote, w - 40));
            cy = cy + 22;
        elseif (P.price == nil) then
            K.text(dl, x + 20, cy, T.footnote, C.label2, K.fit('Set your price, then tap Bid twice', T.footnote, w - 40));
            cy = cy + 22;
        elseif (P.price) then
            local key = 'bid' .. e.id .. (P.single and 's' or 'k') .. P.price;
            local lbl = armed(key) and ('Tap again to bid ' .. fmt(P.price) .. ' gil') or ('Bid ' .. fmt(P.price) .. ' gil' .. (P.single and '' or ' (stack)'));
            if (K.button(dl, z, x + 16, cy, w - 32, 44, lbl, armed(key) and 'red' or 'filled', T.body)) then
                if (armed(key)) then
                    P.armed = nil;
                    local ok, w2 = A.bid(E, e.id, P.single, P.price);
                    P.msg = ok and nil or w2;
                    K.haptic(ok and 'medium' or 'warning');
                else P.armed = { key = key, t = now() }; K.haptic('light'); end
            end
            cy = cy + 52;
        end
        local s, col = answer_line('bid');
        if (P.msg) then s, col = P.msg, C.red; end
        if (s) then K.text(dl, x + 20, cy, T.footnote, col, K.fit(s, T.footnote, w - 40)); end
        return;
    end
    -- sell
    -- (AH fix) a sale the server took: back to the list, with its answer on top (no fee asked again for it)
    local done = A.result.sell;
    if (done and done.code == 1 and not done.shown and P.sel) then done.shown = true; P.sel, P.price, P.auto, P.armed, P.msg = nil, nil, nil, nil, nil; end
    if (P.sel == nil) then
        local s0, c0 = answer_line('sell');
        if (s0) then K.text(dl, x + 20, cy, T.footnote, c0, K.fit(s0, T.footnote, w - 40)); cy = cy + 22; end
        local slot, sw = A.free_slot(E, now());
        if (slot == nil) then K.text(dl, x + 20, cy, T.footnote, C.orange, K.fit(sw, T.footnote, w - 40)); cy = cy + 22; end
        local rows = {};
        for _, e in ipairs(sellable()) do
            rows[#rows + 1] = { key = 'i' .. e.slot, title = e.name .. (' x' .. (e.count or 1)), h = 44, e = e, chevron = true,
                sub = e.rare and 'Rare' or nil };
        end
        local t = K.list(dl, z, K.scroll('aucpk_sell'), x, cy, w, h - (cy - y), { { rows = rows, footer = (#rows == 0) and 'Nothing in your inventory can go on the Auction House' or nil } }, { top = -6 });
        if (t and t.e and slot) then P.sel = t.e; P.single = true; P.price = nil; P.armed = nil; A.quote = nil; K.haptic('light'); end
        return;
    end
    local e = P.sel;
    if (not still_there(e.slot, e.id)) then P.sel = nil; P.msg = 'That item moved'; return; end
    local stack_size = e.it and tonumber(e.it.StackSize) or 1;
    K.text(dl, x + 20, cy, T.body, C.label, K.fit(e.name .. (' x' .. (e.count or 1)), T.body, w - 100), 'semibold');
    if (K.button(dl, z, x + w - 16 - 74, cy - 6, 74, 30, 'Change', 'plain', T.footnote)) then P.sel = nil; P.armed = nil; A.quote = nil; return; end
    cy = cy + 30;
    local tap_price, ny = options(dl, z, x, cy, w, stack_size > 1 and e.count >= stack_size);
    if (tap_price) then ask_price(env, 'Sell ' .. e.name); end
    cy = ny + 6;
    local q = A.quote;
    local mine = q and q.inv == e.slot and q.id == e.id and q.price == P.price and q.single == P.single;
    local quoted = mine and q.fee;
    if (P.price == nil) then
        K.text(dl, x + 20, cy, T.footnote, C.label2, K.fit('Set your price: the fee is asked next', T.footnote, w - 40));
        cy = cy + 22;
    elseif (not quoted) then
        -- (AH fix) the fee is asked as soon as the price is set (AuctionHelper: AskCommit, then LotIn on the answer);
        -- a send the one sender holds back (its 0.5 s gap, the lane's burst) is tried again for a few seconds
        local key = e.slot .. ':' .. e.id .. ':' .. P.price .. (P.single and 's' or 'k');
        local t = now();
        local asked = mine and q.asked and not q.refused;
        local late = asked and t - q.asked > 4;
        if (not asked and not (mine and q.refused)) then
            if (P.auto == nil or P.auto.key ~= key) then P.auto = { key = key, t = t }; end
            if (t - P.auto.t < 5) then
                local ok, w2 = A.ask(E, e.slot, e.id, P.single, P.price);
                if (ok) then P.msg = nil; q = A.quote; asked = true;
                elseif (w2 ~= 'Not sent: too soon' and w2 ~= 'Not sent: burst' and w2 ~= 'Reading your sales') then P.msg = w2; P.auto.t = -1e9; end
            elseif (P.msg == nil) then P.msg = 'Could not ask the fee'; end
        end
        local lbl = (asked and not late) and 'Asking the fee…' or 'Ask the fee again';
        if (K.button(dl, z, x + 16, cy, w - 32, 44, lbl, 'gray', T.body) and not (asked and not late)) then
            A.quote = nil; P.auto = { key = key, t = now() }; P.msg = nil; K.haptic('light');
        end
        cy = cy + 52;
        if (mine and q.refused) then K.text(dl, x + 20, cy, T.footnote, C.red, K.fit('The Auction House would not take it at that price', T.footnote, w - 40)); cy = cy + 20;
        elseif (late) then K.text(dl, x + 20, cy, T.footnote, C.red, K.fit('No answer from the Auction House', T.footnote, w - 40)); cy = cy + 20; end
    elseif (quoted and gil() and q.fee > gil()) then
        K.text(dl, x + 20, cy, T.footnote, C.red, K.fit(('The fee is %s gil and you have %s'):format(fmt(q.fee), fmt(gil())), T.footnote, w - 40));
        cy = cy + 22;
    elseif (quoted) then
        K.text(dl, x + 20, cy, T.footnote, C.label2, ('Fee %s gil, paid now, kept if it does not sell'):format(fmt(q.fee)));
        cy = cy + 22;
        local key = 'sell' .. e.slot .. P.price .. (P.single and 's' or 'k');
        local lbl = armed(key) and 'Tap again to put it up' or ('Sell for ' .. fmt(P.price) .. ' gil' .. (P.single and '' or ' (stack)'));
        if (K.button(dl, z, x + 16, cy, w - 32, 44, lbl, armed(key) and 'red' or 'filled', T.body)) then
            if (armed(key)) then
                P.armed = nil;
                local ok, w2 = A.sell(E, still_there);
                P.msg = ok and nil or w2;
                K.haptic(ok and 'medium' or 'warning');
            else P.armed = { key = key, t = now() }; K.haptic('light'); end
        end
        cy = cy + 52;
    end
    local s, col = answer_line('sell');
    if (P.msg) then s, col = P.msg, C.red; end
    if (s) then K.text(dl, x + 20, cy, T.footnote, col, K.fit(s, T.footnote, w - 40)); end
end

return P;
