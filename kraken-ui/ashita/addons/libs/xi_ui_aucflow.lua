--[[ xi_ui_aucflow.lua: the Auction House past its first window, as Full UI's own sheets: the listings, one item with
its price history and Bid, the price for a bid or a sale on iOS's number pad, and the game's yes / no (`aucyn`) with
the whole deal in words. Full UI sends no packet: every step is the game's own window, driven by its own rows and keys.

The listings and price history come over the search server, which no addon reads; the host reads them from the
client's memory and hands them over as one call (asked of the integrator; until then these two sheets never claim):

  xi.ui.auction() -> nil while no AH list is in front, else
    { view = 'results', title = 'Crystals',
      rows = { { item = <the game's row, for xi.ui.pick>, id = <item id>, stock = <how many on sale>, single = bool } } }
    { view = 'item', id, single, stock, item_bid = <the game's Bid row, optional>,
      history = { { price, single, when = <unix seconds>, seller, buyer } ... newest first } }

Two more host calls make the price iOS's (both asked; without them the game's own number window stays, through
the prompts lane's number card, and these sheets say which price to give it):

  xi.ui.nat_number(id, title, message, value)   a UIAlertController with a number-pad text field; its answer comes
                                                back through xi_ui_native's events: { kind = 'number', text } or
                                                { kind = 'cancel' }
  xi.ui.number(value) -> bool                   the game's number window in front takes this value (what the game
                                                shows changes; nothing is sent until its own Enter)

The flow (X.flow): Bid on an item, or Sell on the first window (xi_ui_auction), starts it. Bid asks the price on the
number pad, then picks the game's Bid row. When the game's number window comes up, the price sheet shows the deal
and the price; only its own button, tapped, puts the price in (xi.ui.number) and presses the game's Enter. The game
then asks yes / no (`aucyn`): that sheet says what is being agreed to, with the fee the server quoted for a sale
(0x04C AskCommit), and Yes wakes only after X.ARM draws (no double tap goes through).

  X.claims(front, E, now)   X.draw(dl, env, which)   X.contract()   X.start(kind, info)   X.items() --]]
local K = require('xi_ui_ios');
local X = {};

X.ARM = 15;           -- draws before a question's Yes wakes (the trade sheet's double-tap guard)
X.FRESH = 60;         -- seconds a flow stays alive
X.flow = nil;         -- { kind = 'bid' | 'sell', id, single, price, at }
X.sim = nil;          -- the previews: the contract
X.sim_items = nil;    -- the previews: xi.ui.items()
X.query = nil;        -- the listings' search text
X.last = nil;

local function fmt(n)
    local s = tostring(math.floor((n or 0) + 0.5));
    while true do local r, k = s:gsub('^(%d+)(%d%d%d)', '%1,%2'); s = r; if (k == 0) then break; end end
    return s;
end
X.fmt = fmt;
function X.short(front) return (tostring(front or ''):gsub('^menu%s+', ''):gsub('%s+$', '')); end

function X.contract()
    if (X.sim ~= nil) then return X.sim or nil; end
    if (xi and xi.ui and type(xi.ui.auction) == 'function') then
        local ok, t = pcall(xi.ui.auction);
        if (ok and type(t) == 'table' and (t.view == 'results' or t.view == 'item')) then return t; end
    end
    return nil;
end
function X.items()
    if (X.sim_items) then return X.sim_items; end
    if (xi and xi.ui and xi.ui.items) then local ok, t = pcall(xi.ui.items); if (ok and type(t) == 'table') then return t; end end
    return nil;
end
local function find_cap(t, cap)
    for _, r in ipairs(t or {}) do if (tostring(r.cap or ''):lower() == cap:lower()) then return r.item; end end
    return nil;
end
X.find_cap = find_cap;
-- (AH fix, 2026-12-09) iOS's number pad answers into the native bridge's queue whatever the Layout switches; env.nat
-- is set only with the native lists on, so the answer is read from xi_ui_native itself
local function pad_queue(env)
    local ok, N = pcall(require, 'xi_ui_native');
    if (ok and type(N) == 'table' and N.take) then return N; end
    return env and env.nat;
end
X.pad_queue = pad_queue;
function X.has_pad() return xi ~= nil and xi.ui ~= nil and type(xi.ui.nat_number) == 'function'; end
function X.has_number() return xi ~= nil and xi.ui ~= nil and type(xi.ui.number) == 'function'; end

local function item_name(env, id)
    local G = env.G;
    if (G and G.item_name) then local ok, n = pcall(G.item_name, id); if (ok and n) then return n; end end
    return id and ('Item ' .. id) or 'the item';
end
local function what(env, id, single) return item_name(env, id) .. ((single == false) and ' (stack)' or (single and ' (single)' or '')); end

function X.start(kind, info, now)
    X.flow = { kind = kind, id = info and info.id, single = info and info.single, price = info and info.price, at = now or os.clock() };
end
local function live(now) return X.flow ~= nil and (now - (X.flow.at or 0)) < X.FRESH; end

-- the game's number window: no rows, a name the safety net reads as a number (num / cnt / qty)
local function number_window(front)
    local okG, Gen = pcall(require, 'xi_ui_generic');
    local t = X.items();
    if (okG and Gen and Gen.classify and t) then return Gen.classify(t) == 'number'; end
    local n = X.short(front):lower();
    return n:find('num', 1, true) ~= nil or n:find('cnt', 1, true) ~= nil or n:find('qty', 1, true) ~= nil;
end

-- (review) the flow and a sale's ask live only at the auction house: X.LEFT seconds with none of its windows (nor
-- the number window it asked with) in front ends them, so no later number window or yes / no is taken for theirs
X.LEFT = 1.5;
function X.end_flow(E)
    X.flow, X.armed = nil, 0;
    if (E and E.auc) then E.auc.ask, E.auc.asking = nil, nil; end
end
local function at_house(front, s, now)
    if (s:sub(1, 3) == 'auc') then return true; end
    if (X.flow == nil or s == '' or not number_window(front)) then return false; end
    return (X.at_house ~= nil and now - X.at_house <= X.LEFT) or now - (X.flow.at or 0) <= X.LEFT;
end

function X.claims(front, E, now)
    local s = X.short(front);
    now = now or 0;
    if (at_house(front, s, now)) then X.at_house = now;
    elseif (X.at_house ~= nil and now - X.at_house > X.LEFT) then
        X.at_house = nil;
        if (X.flow ~= nil or (E and E.auc and (E.auc.ask or E.auc.asking))) then X.end_flow(E); end
    elseif (X.at_house == nil and X.flow ~= nil and now - (X.flow.at or 0) > X.LEFT) then X.end_flow(E); end
    if (s == 'aucyn') then
        -- (r17f integrator, real gil) ours only when the card can say the whole deal from what is known for sure: a sale
        -- whose price and fee are read from the packets (our 0x04E, the server's 0x04C), or a bid whose price the
        -- game's own number window read back the same (xi.ui.number). Else the game's question goes to the yes / no card
        -- with the game's own words.
        if (X.deal(E, now or 0)) then return 'aucyn'; end
        return nil;
    end
    X.armed = 0;   -- (the question gone: the next one starts asleep)
    if (s:sub(1, 3) == 'auc') then
        local c = X.contract();
        if (c and c.view == 'results') then return 'auc_results'; end
        if (c and c.view == 'item') then return 'auc_item'; end
    end
    if (live(now or 0) and s ~= '' and number_window(front)) then return 'auc_price'; end
    return nil;
end

---------------------------------------------------------------------------------------------------------------------
-- the frame every sheet shares
---------------------------------------------------------------------------------------------------------------------
local function sheet(dl, env, key, h, title)
    h = math.min(h, env.bottom - env.top);
    local x, w = env.x, env.w;
    local y = env.bottom - h;
    y = y + math.floor((1 - K.appear(key, true)) * 40);
    env.hit(x, y, w, h);
    local okPg_, Pg = pcall(require, 'xi_ui_page');
    local z, pg = Pg.sheet(dl, env, key, '##' .. key, env.page and title or nil, x, y, w, h);
    return x, y, w, h, z, pg;
end
local function sheet_end(dl, pg)
    if (not pg) then return false; end
    return require('xi_ui_page').sheet_end(dl, pg);
end

-- the price history in a line: the last sale, the middle of the last ten
function X.summary(hist, single)
    local ps = {};
    for _, h in ipairs(hist or {}) do if (single == nil or h.single == single) then ps[#ps + 1] = h.price; end if (#ps >= 10) then break; end end
    if (#ps == 0) then return nil; end
    local last = ps[1];
    table.sort(ps);
    local mid = ps[math.floor((#ps + 1) / 2)];
    return { last = last, mid = mid, n = #ps };
end

---------------------------------------------------------------------------------------------------------------------
-- the listings
---------------------------------------------------------------------------------------------------------------------
local function draw_results(dl, env, c)
    local C, Nat = K.C, env.nat;
    local rh = Nat and Nat.row_h(K.compact) or (K.compact and 36 or 38);
    local q = (X.query or ''):lower();
    local rows = {};
    for _, r in ipairs(c.rows or {}) do
        local nm = item_name(env, r.id);
        if (q == '' or nm:lower():find(q, 1, true)) then
            rows[#rows + 1] = { key = 'r' .. tostring(r.item), item = r.item, id = r.id, title = nm,
                trailing = ((r.stock or 0) > 0) and (fmt(r.stock) .. ' on sale') or 'None on sale', sub = r.single == false and 'Stack' or nil };
        end
    end
    local head, foot = 96, 60;
    local h = head + math.max(1, math.min(#rows, 10)) * rh + 12 + foot;
    local x, y, w, hh, z, pg = sheet(dl, env, 'fu_auc_results', h, c.title or 'Auction House');
    if (not pg) then K.text(dl, x + 18, y + 16, 18, C.label, K.fit(c.title or 'Auction House', 18, w - 36), 'semibold'); end
    K.text(dl, x + 18, y + 40, 12.5, C.label2, ('%d item%s. Tap one for its price history and Bid.'):format(#(c.rows or {}), #(c.rows or {}) == 1 and '' or 's'));
    -- iOS's search field (else a drawn one that shows the text)
    if (Nat) then
        for _, e in ipairs(Nat.take('auc_search')) do if (e.kind == 'text') then X.query = e[1] or ''; end end
        Nat.search('auc_search', x + 12, y + 58, w - 24, 32, 'Search these items', X.query or '', false);
    else
        K.rect(dl, x + 12, y + 60, w - 24, 30, C.fill, 10);
        K.glyph(dl, 'search', x + 28, y + 75, 15, C.label2, 1.6);
        K.text(dl, x + 42, K.vc(y + 60, 30, 14), 14, (q ~= '') and C.label or C.label3, (q ~= '') and X.query or 'Search these items');
    end
    local ly, lh = y + head, hh - head - foot;
    local tapped;
    if (#rows == 0) then
        K.text(dl, x + 22, ly + 8, 14, C.label3, 'Nothing matches.');
    elseif (Nat) then
        local nr, sig = {}, { q };
        for _, r in ipairs(rows) do nr[#nr + 1] = { key = r.key, title = r.title, sub = r.sub, trailing = r.trailing, image = Nat.item_image(r.id) }; sig[#sig + 1] = r.key .. r.trailing; end
        Nat.list('auc_results', x, ly, w, lh, 'rows', rh, false, table.concat(sig, '|'), { { key = 'res', title = '', rows = nr } });
        for _, ev in ipairs(Nat.take('auc_results')) do if (ev.kind == 'select') then for _, r in ipairs(rows) do if (r.key == ev[1]) then tapped = r; end end end end
    else
        local list = {};
        for _, r in ipairs(rows) do list[#list + 1] = { key = r.key, title = r.title, sub = r.sub, value = r.trailing, h = rh, chevron = true }; end
        local t = K.list(dl, z, K.scroll('fu_auc_results'), x, ly, w, lh, { { rows = list } }, { top = -6 });
        if (t) then for _, r in ipairs(rows) do if (r.key == t.key) then tapped = r; end end end
    end
    if (tapped) then env.flog('auction: listing ' .. tostring(tapped.title)); env.pick(tapped.item); K.haptic('light'); end
    local fy = y + hh - foot + 8;
    local cw = (w - 32 - 8) / 2;
    if (env.show_original_on and K.button(dl, z, x + 16, fy, cw, 44, 'Show original', 'gray', 15)) then env.show_original(); end   -- (r17f1) Show original gone (Onzozo: "it kind of wrecks the game")
    if (K.button(dl, z, x + 16 + cw + 8, fy, cw, 44, 'Back', 'filled', 15)) then env.press('escape'); end
    X.foot = { x + 16, fy, cw, 44, x + 16 + cw + 8 };
    if (sheet_end(dl, pg)) then env.press('escape'); end   -- (the frame's Close: as Back)
    return { rect = { x, y, w, hh }, list = { x, ly, w, lh }, rh = rh, rows = #rows };
end

---------------------------------------------------------------------------------------------------------------------
-- one item: its price history and Bid
---------------------------------------------------------------------------------------------------------------------
local function bid_price_asked(env, c, value)
    local v = tonumber((tostring(value or ''):gsub('[^%d]', '')));
    if (v == nil or v < 1) then return; end
    X.start('bid', { id = c.id, single = c.single, price = v }, env.now);
    local b = c.item_bid or find_cap(X.items(), 'Bid') or 2;
    env.flog(('auction: bid %d on %s: the game\'s Bid row %s'):format(v, tostring(c.id), tostring(b)));
    env.pick(b);
end

local function draw_item(dl, env, c)
    local C, Nat = K.C, env.nat;
    local rh = K.compact and 34 or 36;
    local hist = c.history or {};
    local sm = X.summary(hist, c.single);
    local shown = math.min(#hist, 8);
    local head, foot = 100, 60;
    local h = head + 24 + math.max(1, shown) * rh + 12 + foot;
    local nm = item_name(env, c.id);
    local x, y, w, hh, z, pg = sheet(dl, env, 'fu_auc_item', h, nm);
    if (Nat) then Nat.item_image(c.id); end
    if (not pg) then K.text(dl, x + 18, y + 16, 18, C.label, K.fit(nm, 18, w - 36), 'semibold'); end
    K.text(dl, x + 18, y + 40, 12.5, C.label2, ((c.single == false) and 'Stack' or 'Single') .. '  \194\183  ' .. (((c.stock or 0) > 0) and (fmt(c.stock) .. ' on sale') or 'none on sale'));
    -- the summary: last sold, the middle of the last ten
    local sx = x + 18;
    local function stat(label, v)
        K.text(dl, sx, y + 62, 11, C.label2, label:upper(), 'semibold');
        K.text(dl, sx, y + 76, 17, C.yellow, v and (fmt(v) .. ' g') or '-', 'semibold');
        sx = sx + (w - 36) / 2;
    end
    stat('Last sold', sm and sm.last);
    stat(sm and ('Middle of last ' .. sm.n) or 'Middle', sm and sm.mid);
    local ly = y + head;
    K.text(dl, x + 22, ly + 6, 11, C.label2, 'PRICE HISTORY', 'semibold');
    ly = ly + 24;
    local lh = hh - head - 24 - foot;
    if (shown == 0) then
        K.text(dl, x + 22, ly + 6, 14, C.label3, 'No sales on record.');
    else
        local list = {};
        for i = 1, shown do
            local hrow = hist[i];
            local when = hrow.when and os.date('%b %d', hrow.when) or '';
            list[#list + 1] = { key = 'h' .. i, title = fmt(hrow.price) .. ' g', title_col = C.label, value = when, h = rh,
                sub = (hrow.seller and hrow.buyer) and (tostring(hrow.seller) .. ' \226\134\146 ' .. tostring(hrow.buyer)) or nil };
        end
        K.list(dl, z, K.scroll('fu_auc_hist'), x, ly, w, lh, { { rows = list } }, { top = -6 });
    end
    -- the foot: Back, Bid (the price on iOS's number pad, else the game's own number window)
    local fy = y + hh - foot + 8;
    local cw = (w - 32 - 8) / 2;
    if (K.button(dl, z, x + 16, fy, cw, 44, 'Back', 'gray', 15)) then env.press('escape'); end
    if (K.button(dl, z, x + 16 + cw + 8, fy, cw, 44, 'Bid\226\128\166', 'filled', 15)) then
        if (X.has_pad()) then
            local hint = sm and ('Last sold for %s gil.'):format(fmt(sm.last)) or 'No sales on record.';
            pcall(xi.ui.nat_number, 'auc_bid', 'Bid on ' .. nm, hint, sm and tostring(sm.last) or '');
            X.pad_for = c;
        else
            X.start('bid', { id = c.id, single = c.single }, env.now);
            env.pick(c.item_bid or find_cap(X.items(), 'Bid') or 2);
        end
        K.haptic('light');
    end
    Nat = pad_queue(env);   -- (AH fix) the pad's answers, whatever the native lists switch
    if (Nat and X.pad_for) then
        for _, e in ipairs(Nat.take('auc_bid')) do if (e.kind == 'number') then bid_price_asked(env, X.pad_for, e[1]); X.pad_for = nil; elseif (e.kind == 'cancel') then X.pad_for = nil; end end
    end
    X.foot = { x + 16, fy, cw, 44, x + 16 + cw + 8 };
    if (sheet_end(dl, pg)) then env.press('escape'); end   -- (the frame's Close: as Back)
    return { rect = { x, y, w, hh }, rows = shown, last = sm and sm.last };
end
X.bid_price_asked = bid_price_asked;

---------------------------------------------------------------------------------------------------------------------
-- the price: the game's number window during a bid or a sale
---------------------------------------------------------------------------------------------------------------------
local function draw_price(dl, env)
    local C, Nat = K.C, env.nat;
    local f = X.flow;
    local h = 62 + 96 + 60;
    local title = (f.kind == 'bid') and ('Bid on ' .. what(env, f.id, f.single)) or 'Your asking price';
    local x, y, w, hh, z, pg = sheet(dl, env, 'fu_auc_price', h, title);
    if (not pg) then K.text(dl, x + 18, y + 16, 18, C.label, K.fit(title, 18, w - 36), 'semibold'); end
    local sub = (f.kind == 'bid') and 'Your bid goes to the game\'s own price window.' or 'The game asks yes or no next, with its fee.';
    K.text(dl, x + 18, y + 40, 12.5, C.label2, K.fit(sub, 12.5, w - 36));
    -- the price, big; Change (iOS's number pad)
    K.text(dl, x + 18, y + 72, 34, f.price and C.label or C.label3, f.price and (fmt(f.price) .. ' gil') or 'No price yet', 'semibold');
    if (X.has_pad()) then
        if (K.button(dl, z, x + w - 16 - 110, y + 72, 110, 40, f.price and 'Change' or 'Enter price', 'gray', 15)) then
            pcall(xi.ui.nat_number, 'auc_price', title, f.kind == 'bid' and 'How much to bid?' or 'How much to ask?', f.price and tostring(f.price) or '');
        end
        Nat = pad_queue(env);   -- (AH fix)
        if (Nat) then
            for _, e in ipairs(Nat.take('auc_price')) do
                if (e.kind == 'number') then local v = tonumber((tostring(e[1] or ''):gsub('[^%d]', ''))); if (v and v > 0) then f.price = v; f.set = nil; f.at = env.now; end end
            end
        end
    end
    local fy = y + hh - 60 + 8;
    local cw = (w - 32 - 8) / 2;
    if (K.button(dl, z, x + 16, fy, cw, 44, 'Cancel', 'gray', 15)) then X.flow = nil; env.press('escape'); end
    local can = f.price ~= nil and X.has_number();
    local nudge = not can and not (f.price == nil and X.has_pad() and X.has_number());   -- the game's own window then
    local label = (not X.has_number() or (f.price == nil and not X.has_pad())) and 'Enter it in the game' or (f.price and ((f.kind == 'bid') and ('Bid ' .. fmt(f.price) .. ' gil') or ('Ask ' .. fmt(f.price) .. ' gil')) or 'Enter a price first');
    if (K.button(dl, z, x + 16 + cw + 8, fy, cw, 44, label, (can or nudge) and 'filled' or 'gray', 14)) then
        if (can) then
            -- xi.ui.number(v) -> the value the game's window shows after (read back); only the same value goes on
            local ok, got = pcall(xi.ui.number, f.price);
            local same = ok and tonumber(got) == f.price;
            env.flog(('auction: %s price %d into the game\'s number window, read back %s'):format(f.kind, f.price, tostring(ok and got)));
            if (same) then f.set = f.price; env.press('enter'); K.haptic('medium'); else f.set = nil; env.show_original(true); end   -- (r17f1) the safety hand-off stays (no button)
        elseif (nudge) then env.show_original(true); end
    end
    X.foot = { x + 16, fy, cw, 44, x + 16 + cw + 8 };
    if (sheet_end(dl, pg)) then X.flow = nil; env.press('escape'); end   -- (the frame's Close: as Cancel)
    return { rect = { x, y, w, hh }, price = f.price, kind = f.kind };
end

---------------------------------------------------------------------------------------------------------------------
-- the game's yes / no: the deal in words
---------------------------------------------------------------------------------------------------------------------
-- the deal we can state in full, or nil: 'sell' (the packets give item, stack or single, price and fee) or 'bid' (the
-- price set in the game's number window and read back equal, the item and stack or single from the item sheet)
function X.deal(E, now)
    local A = E and E.auc;
    local k = A and A.ask;
    local f = X.flow;
    -- (review) a bid started after the sale was asked about: that sale was declined, this question is the bid's
    if (k and f and f.kind == 'bid' and (f.at or 0) > (k.at or 0)) then A.ask, A.asking = nil, nil; k = nil; end
    if (k and now - (k.at or 0) < X.FRESH and k.id and k.price and k.fee and k.single ~= nil) then return 'sell'; end
    if (f and live(now) and f.kind == 'bid' and f.id and f.single ~= nil and f.price and f.set == f.price) then return 'bid'; end
    return nil;
end

function X.question(env, E, now)
    local A = E and E.auc;
    X.deal(E, now);   -- (review: a declined sale's ask is dropped before the words are chosen)
    if (A and A.ask and now - (A.ask.at or 0) < X.FRESH) then
        local k = A.ask;
        local p = k.price;
        return ('Put up %s%s?'):format(what(env, k.id, k.single), p and (' for ' .. fmt(p) .. ' gil') or ''),
            ('The fee is %s gil, paid now.'):format(fmt(k.fee)), 'sell';
    end
    local f = X.flow;
    if (f and live(now) and f.kind == 'bid' and f.price and f.set == f.price) then
        return ('Bid %s on %s?'):format(fmt(f.price) .. ' gil', what(env, f.id, f.single)),
            'If it is enough you buy it at once; if not, nothing is spent.', 'bid';
    end
    local t = X.items();
    local q = t and t.question;
    return (q and q ~= '') and q or 'The auction house asks:', 'Yes goes ahead; No goes back.', nil;
end

local function draw_yesno(dl, env)
    local C = K.C;
    local title, sub, kind = X.question(env, env.E, env.now);
    local lines = K.wrap(title, 17, env.w - 36);
    local h = 30 + #lines * 23 + 40 + 60 + (env.page and 28 or 0);
    local x, y, w, hh, z, pg = sheet(dl, env, 'fu_aucyn', h, 'Auction House');
    local ty = y + (pg and 50 or 22);
    for _, l in ipairs(lines) do K.text(dl, x + 18, ty, 17, C.label, l, 'semibold'); ty = ty + 23; end
    for _, l in ipairs(K.wrap(sub, 13, w - 36)) do K.text(dl, x + 18, ty + 4, 13, C.label2, l); ty = ty + 17; end
    X.armed = (X.armed or 0) + 1;
    local live_ = X.armed > X.ARM;
    local fy = y + hh - 60 + 8;
    local cw = (w - 32 - 8) / 2;
    local t = X.items();
    if (K.button(dl, z, x + 16, fy, cw, 44, 'No', 'gray', 15)) then
        env.pick(find_cap(t, 'No') or 2); X.armed = 0;
        if (kind ~= nil) then X.end_flow(env.E); end   -- (review) declined: nothing of it is kept for the next question
    end
    local yes = (kind == 'sell') and 'Put it up' or (kind == 'bid') and 'Bid' or 'Yes';
    if (K.button(dl, z, x + 16 + cw + 8, fy, cw, 44, yes, live_ and 'filled' or 'gray', 15) and live_) then
        env.flog('auction: yes (' .. tostring(kind) .. ')');
        env.pick(find_cap(t, 'Yes') or 1); X.armed = 0; X.flow = nil; K.haptic('medium');
    end
    X.foot = { x + 16, fy, cw, 44, x + 16 + cw + 8 };
    if (sheet_end(dl, pg)) then env.pick(find_cap(t, 'No') or 2); X.armed = 0; end   -- (the frame's Close: as No)
    return { rect = { x, y, w, hh }, title = title, kind = kind, live = live_ };
end

function X.draw(dl, env, which)
    local r;
    if (which == 'auc_results') then local c = X.contract(); if (c) then r = draw_results(dl, env, c); end
    elseif (which == 'auc_item') then local c = X.contract(); if (c) then r = draw_item(dl, env, c); end
    elseif (which == 'auc_price' and X.flow) then r = draw_price(dl, env);
    elseif (which == 'aucyn') then r = draw_yesno(dl, env); end
    if (which ~= 'aucyn') then X.armed = 0; end
    if (r) then r.which = which; end
    X.last = r;
    return r;
end

return X;
