--[[ xi_ui_auction.lua: the Auction House's first window (`auc1`: Bid, Sell, Sales Status) as Full UI's own sheet.

The game's three choices as iOS rows, each picking the game's own row (xi.ui.pick 1, 2, 3, as host/fullui_names.inc
names them), so browsing, selling and the sales list stay the game's windows for now; under them, your sales as the
game last told you (0x04C Info / LotCheck for work slots 0-6, sent when the Sales Status window opens): each item's
picture, name, single or stack, price and status. Stat 3 is "On sale" (the only value LandSandBoat sends); any other
value shows as "Check Sales Status" until a capture from retail says what it means.

(packets lane, Onzozo's yes 2026-12-08) Buy and Sell are Full UI's own panels here (xi_ui_aucpk): a bid or a sale goes as
the client's own 0x04E (xi_auc_send), only while this window is in front, with a two-tap confirm. Browse and Sales
Status stay the game's rows. With /fullui packets off, Bid and Sell are the game's own rows again. Browsing the
listings needs the host's xi.ui.auction() (asked of the integrator): the AH's lists come over the search server.

  A.claims(front, E)   A.draw(dl, env)   A.sales(E)   env as xi_ui_trade's --]]
local K = require('xi_ui_ios');
local okPg_, Pg = pcall(require, 'xi_ui_page');
if (not okPg_) then Pg = nil; end
local A = {};
local okPk, AucPk = pcall(require, 'xi_ui_aucpk');   -- (packets lane)
if (not okPk or type(AucPk) ~= 'table') then AucPk = nil; end
local okSd, Send = pcall(require, 'xi_ui_send');
if (not okSd) then Send = nil; end
A.mode = nil;   -- (packets lane) 'buy' | 'sell' while our panel is up
local function packets_on() return AucPk ~= nil and Send ~= nil and not Send.off; end

A.last = nil;
A.sim = nil;
A.CHOICES = { { 'Bid', 'Browse the listings and buy', 'magnifyingglass' }, { 'Sell', 'Put an item up for sale', 'tag' },
    { 'Sales Status', 'Your sales: price history, stop a sale', 'list.bullet' } };
-- (packets lane) with packets on: the game's Bid row is Browse; Buy by name and Sell are ours (mode = our panel)
A.CHOICES_PK = { { 'Browse', 'The listings, as the game shows them', 'magnifyingglass', game = 'Bid', n = 1 },
    { 'Buy by name', 'Find an item, set your price, bid', 'cart', mode = 'buy' },
    { 'Sell', 'Put an item up for sale', 'tag', mode = 'sell' },
    { 'Sales Status', 'Your sales: price history, stop a sale', 'list.bullet', n = 3 } };
function A.reset() A.mode = nil; if (AucPk) then AucPk.reset(); AucPk.mode = nil; end end
A.STAT = { [3] = 'On sale' };

function A.short(front) return (tostring(front or ''):gsub('^menu%s+', ''):gsub('%s+$', '')); end
function A.claims(front, E) return A.short(front) == 'auc1'; end

local function fmt(n)
    local s = tostring(math.floor((n or 0) + 0.5));
    while true do local r, k = s:gsub('^(%d+)(%d%d%d)', '%1,%2'); s = r; if (k == 0) then break; end end
    return s;
end

function A.items()
    if (A.sim) then return A.sim; end
    if (xi and xi.ui and xi.ui.items) then local ok, t = pcall(xi.ui.items); if (ok and type(t) == 'table') then return t; end end
    return nil;
end
local function find_cap(t, cap)
    for _, r in ipairs(t or {}) do if (tostring(r.cap or ''):lower() == cap:lower()) then return r.item; end end
    return nil;
end

-- your sales as rows, by work slot
function A.sales(E)
    local out = {};
    for w = 0, 6 do
        local s = E.auc and E.auc.sales[w];
        if (s) then
            out[#out + 1] = { key = 'w' .. w, work = w, id = s.id, title = s.name or '?', trailing = fmt(s.price) .. ' g',
                sub = (s.single and 'Single' or 'Stack') .. '  \194\183  ' .. (A.STAT[s.stat] or 'Check Sales Status') };
        end
    end
    return out;
end

function A.draw(dl, env)
    local C = K.C;
    local E, Nat = env.E, env.nat;
    local rh = Nat and Nat.row_h(K.compact) or (K.compact and 36 or 38);
    local sales = A.sales(E);
    local x, w = env.x, env.w;
    local head, foot, sec_h = 50, 60, 24;
    local pk = packets_on();
    local CH = pk and A.CHOICES_PK or A.CHOICES;
    if (not pk) then A.mode = nil; end
    if (pk) then local okS2, AS = pcall(require, 'xi_auc_send'); if (okS2) then AS.seen(env.now); end end
    if (A.mode) then   -- our Buy / Sell panel fills the sheet
        local h = math.min(560, env.bottom - env.top);
        local y = env.bottom - h;
        env.hit(x, y, w, h);
        local z, pg = Pg.sheet(dl, env, 'auc', '##fu_auc', 'Auction House', x, y, w, h);
        local top = pg and (Pg.HEAD or 52) or 44;   -- under the frame's title bar (or the older sheet's title)
        local r = AucPk.draw(dl, env, z, x, y + top, w, h - top - 8, A.mode);
        if (r == 'back') then A.mode = nil; end
        if (Pg.sheet_end(dl, pg)) then A.mode = nil; env.press('escape'); end
        A.last = { rect = { x, y, w, h }, mode = A.mode };
        return A.last;
    end
    local ch = #CH * rh + 12;
    local sh = (#sales > 0) and (sec_h + #sales * rh + 12) or (sec_h + 22);
    local h = math.min(head + ch + 6 + sh + foot, env.bottom - env.top);
    local y = env.bottom - h;
    y = y + math.floor((1 - K.appear('fu_auc', true)) * 40);
    env.hit(x, y, w, h);
    local z, pg = Pg.sheet(dl, env, 'auc', '##fu_auc', 'Auction House', x, y, w, h);
    local ly = y + head;
    local chosen;
    -- the game's three choices
    local rows = {};
    for i, c in ipairs(CH) do rows[i] = { key = 'c' .. i, title = c[1], sub = c[2], sf = c[3], n = c.n or i, mode = c.mode, game = c.game }; end
    if (Nat) then
        local nr = {};
        for _, r in ipairs(rows) do nr[#nr + 1] = { key = r.key, title = r.title, trailing = '' }; end   -- (a native row's sub is badges)
        Nat.list('auc_choices', x, ly, w, ch, 'rows', rh, false, 'auc1', { { key = 'auc', title = '', rows = nr } });
        for _, ev in ipairs(Nat.take('auc_choices')) do if (ev.kind == 'select') then for _, r in ipairs(rows) do if (r.key == ev[1]) then chosen = r; end end end end
    else
        local list = {};
        for _, r in ipairs(rows) do list[#list + 1] = { key = r.key, title = r.title, sub = r.sub, h = rh, chevron = true }; end
        local t = K.list(dl, z, K.scroll('fu_auc_choices'), x, ly, w, ch, { { rows = list } }, { top = -6 });
        if (t) then for _, r in ipairs(rows) do if (r.key == t.key) then chosen = r; end end end
    end
    if (chosen and chosen.mode) then   -- (packets lane) our panel
        env.flog('auction: ' .. chosen.title .. ' (Full UI panel)');
        A.mode = chosen.mode; K.haptic('light');
        chosen = nil;
    end
    if (chosen) then
        local it = find_cap(A.items(), chosen.game or chosen.title) or chosen.n;
        env.flog(('auction: %s (game row %s)'):format(chosen.title, tostring(it)));
        if (chosen.n == 2) then local okF, Fl = pcall(require, 'xi_ui_aucflow'); if (okF and Fl) then Fl.start('sell', nil, env.now); end end
        env.pick(it); K.haptic('light');
    end
    -- your sales, as last seen
    local sy = ly + ch + 6;
    K.text(dl, x + 22, sy + 6, 11, C.label2, ('YOUR SALES (%d OF 7)'):format(#sales), 'semibold');
    sy = sy + sec_h;
    if (#sales == 0) then
        K.text(dl, x + 22, sy, 13, C.label3, K.fit('Open Sales Status once to see them here.', 13, w - 44));
    elseif (Nat) then
        local nr, sig = {}, {};
        for _, s in ipairs(sales) do nr[#nr + 1] = { key = s.key, title = s.title, sub = s.sub, trailing = s.trailing, image = Nat.item_image(s.id) }; sig[#sig + 1] = s.key .. s.title .. s.trailing .. s.sub; end
        Nat.list('auc_sales', x, sy, w, #sales * rh + 12, 'rows', rh, false, table.concat(sig, '|'), { { key = 'sales', title = '', rows = nr } });
        Nat.take('auc_sales');
    else
        local list = {};
        for _, s in ipairs(sales) do list[#list + 1] = { key = s.key, title = s.title, sub = s.sub, value = s.trailing, value_col = C.yellow, h = rh }; end
        K.list(dl, z, K.scroll('fu_auc_sales'), x, sy, w, #sales * rh + 12, { { rows = list } }, { top = -6 });
    end
    -- the foot: Show original, Done (Escape: the AH has no Cancel row)
    local fy = y + h - foot + 8;
    local cw = (w - 32 - 8) / 2;
    if (env.show_original_on and K.button(dl, z, x + 16, fy, cw, 44, 'Show original', 'gray', 15)) then env.show_original(); end   -- (r17f1) Show original gone (Onzozo: "it kind of wrecks the game")
    if (K.button(dl, z, x + 16 + cw + 8, fy, cw, 44, 'Done', 'filled', 15)) then env.press('escape'); end
    A.foot = { x + 16, fy, cw, 44, x + 16 + cw + 8 };
    if (Pg.sheet_end(dl, pg)) then env.press('escape'); end   -- (the frame's Close: as Done)
    A.last = { rect = { x, y, w, h }, list = { x, ly, w, ch }, rh = rh, sales = #sales, chosen = chosen and chosen.n or nil };
    return A.last;
end

return A;
