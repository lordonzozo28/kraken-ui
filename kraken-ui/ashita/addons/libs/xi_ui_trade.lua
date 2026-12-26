--[[ xi_ui_trade.lua: the trade window between two players as Full UI's own sheet.

While a trade is open (xi_ui_econ: 0x022 start .. end / cancel) and the game's `trade` window is in front, this sheet
stands in for it: who you trade with, what they offer and what you offer (each item's picture, name and count, gil
first), whether each side has pressed OK, and their free bag slots. The game drives the trade itself:

  OK       the game's own OK (xi.ui.pick on the `trade` window's OK row), only after the sheet's question: "Trade with
           Aldo? You give 5,000 gil. You get 12 Fire Crystal." Any change on either side takes both OKs back (the game's
           rule, mirrored from 0x023 / 0x025).
  Cancel   the game's own Cancel row (else Escape): the trade ends for both.
  Add or change items: the game's own window (Show original), where its inventory list is.

Full UI sends no packet: OK and Cancel are the game's own rows.

  Tr.claims(front, E)   Tr.draw(dl, env)   Tr.summary(E)   Tr.find_row(items, cap)
  env as xi_ui_shop's (x, w, bottom, top, material, hit, flog, nat, press, show_original, E, G, now) plus pick --]]
local K = require('xi_ui_ios');
local okPg_, Pg = pcall(require, 'xi_ui_page');
if (not okPg_) then Pg = nil; end
local Tr = {};

Tr.last = nil;
Tr.confirm = nil;       -- the question is up (the drawn one)
Tr.ARM = 15;            -- (r17f) draws before the question's Trade wakes
Tr.sim = nil;           -- the previews: the game window's items in place of xi.ui.items()

function Tr.short(front) return (tostring(front or ''):gsub('^menu%s+', ''):gsub('%s+$', '')); end
function Tr.claims(front, E)
    return E ~= nil and E.trade ~= nil and E.trade.open == true and Tr.short(front) == 'trade';
end

local function fmt(n)
    local s = tostring(math.floor((n or 0) + 0.5));
    while true do local r, k = s:gsub('^(%d+)(%d%d%d)', '%1,%2'); s = r; if (k == 0) then break; end end
    return s;
end
Tr.fmt = fmt;

-- one side in words: "5,000 gil and 12 Fire Crystal", or "nothing"
local function words(list)
    local t = {};
    for _, it in ipairs(list) do
        if (it.gil) then t[#t + 1] = fmt(it.count) .. ' gil';
        else t[#t + 1] = ((it.count > 1) and (it.count .. ' ') or '') .. (it.name or '?'); end
    end
    if (#t == 0) then return 'nothing'; end
    if (#t == 1) then return t[1]; end
    return table.concat(t, ', ', 1, #t - 1) .. ' and ' .. t[#t];
end
Tr.words = words;

function Tr.summary(E)
    local T = E.trade;
    local theirs, mine = E.side_list(T.theirs), E.side_list(T.mine);
    return ('Trade with %s? You give %s. You get %s.'):format(T.with or 'them', words(mine), words(theirs)), theirs, mine;
end

-- the game window's row by its caption ('OK', 'Cancel'): its item, or nil
function Tr.items()
    if (Tr.sim) then return Tr.sim; end
    if (xi and xi.ui and xi.ui.items) then local ok, t = pcall(xi.ui.items); if (ok and type(t) == 'table') then return t; end end
    return nil;
end
function Tr.find_row(t, cap)
    for _, r in ipairs(t or {}) do if (tostring(r.cap or ''):lower() == cap:lower()) then return r.item; end end
    return nil;
end

local function side_rows(list, Nat, prefix)
    local rows = {};
    for _, it in ipairs(list) do
        rows[#rows + 1] = { key = prefix .. it.slot, title = it.gil and 'Gil' or (it.name or '?'), trailing = it.gil and fmt(it.count) or ('x' .. (it.count or 1)),
            image = (Nat and not it.gil) and Nat.item_image(it.id) or nil, gil = it.gil };
    end
    return rows;
end

-- (review) the question is about one offer with one player: what its words were when OK was tapped
function Tr.reset() Tr.confirm, Tr.armed, Tr.sig, Tr.changed = nil, 0, nil, nil; end
local function offer_sig(T, question) return tostring(T.with) .. '|' .. tostring(T.with_idx) .. '|' .. tostring(question); end

function Tr.draw(dl, env)
    local C = K.C;
    local E, Nat = env.E, env.nat;
    local T = E.trade;
    local question, theirs, mine = Tr.summary(E);
    -- (review) either side changed while the question was up: it goes away asleep, and the sheet says so
    if (Tr.confirm and Tr.sig == nil) then Tr.sig = offer_sig(T, question); end   -- (a question put up without the OK tap: about this offer)
    if (Tr.confirm and Tr.sig ~= offer_sig(T, question)) then
        Tr.reset(); Tr.changed = env.now;
        env.flog('trade: the offer changed under the question: back to the list');
    end
    local rh = Nat and Nat.row_h(K.compact) or (K.compact and 36 or 38);
    local x, w = env.x, env.w;
    local head, foot = 62, 60;
    local sec_h = 24;
    local n1, n2 = math.max(1, #theirs), math.max(1, #mine);
    -- the question: what you give and what you get, a line or two each, then Not yet / Trade
    local give = K.wrap('You give ' .. words(mine) .. '.', 15, w - 36);
    local get = K.wrap('You get ' .. words(theirs) .. '.', 15, w - 36);
    local body = Tr.confirm and ((#give + #get) * 20 + 14 + 52) or (2 * sec_h + (n1 + n2) * rh + 2 * 12 + 6 + 2);
    if (Tr.confirm) then foot = 8; end
    local h = math.min(head + body + foot, env.bottom - env.top);
    local y = env.bottom - h;
    local a = K.appear('fu_trade', true);
    y = y + math.floor((1 - a) * 40);
    env.hit(x, y, w, h);
    local z, pg = Pg.sheet(dl, env, 'trade', '##fu_trade', 'Trade with ' .. (T.with or '?'), x, y, w, h, w - 140);
    -- the OKs: theirs and yours, as small capsules at the right
    local function pill(px, label, on)
        local pw = K.tw(label, 11, 'semibold') + 18;
        local py = y + (pg and 37 or 18);   -- (in the frame: on the line under the title bar, at the right)
        K.rect(dl, px - pw, py, pw, 20, on and C.green or C.fill, 10);
        K.text_c(dl, px - pw, py + 3.5, pw, 11, on and C.bg or C.label2, label, 'semibold');
        return px - pw - 6;
    end
    local px = x + w - 16;
    px = pill(px, T.me_ok and 'You: OK' or 'You: not yet', T.me_ok);
    px = pill(px, T.they_ok and 'They: OK' or 'They: not yet', T.they_ok);
    local sub = (Tr.changed and env.now - Tr.changed < 6) and 'The offer changed. Check it, then press OK again.' or (T.free ~= nil) and (('%s has %d free slot%s.'):format(T.with or 'They', T.free, T.free == 1 and '' or 's')) or 'Both sides press OK to trade.';
    K.text(dl, x + 18, y + 40, 12.5, C.label2, K.fit(sub, 12.5, pg and (px - x - 24) or (w - 36)));
    local ly = y + head;
    local acted;
    if (Tr.confirm) then
        -- the question: the whole trade in words, Cancel / Trade
        local qy = ly + 2;
        for _, l in ipairs(give) do K.text(dl, x + 18, qy, 15, C.label, l); qy = qy + 20; end
        qy = qy + 4;
        for _, l in ipairs(get) do K.text(dl, x + 18, qy, 15, C.label, l, 'semibold'); qy = qy + 20; end
        -- (r17f integrator) three buttons, the foot's columns: Cancel trade (the game's Cancel, always here), Not yet,
        -- Trade. Trade wakes only after Tr.ARM draws of the question (~1/4 s), so a double tap on OK never trades.
        local cw = (w - 32 - 16) / 3;
        local by = ly + body - 52;
        Tr.armed = (Tr.armed or 0) + 1;
        local live = Tr.armed > Tr.ARM;
        if (K.button(dl, z, x + 16, by, cw, 44, 'Cancel trade', 'red', 14)) then
            Tr.confirm = nil;
            local c = Tr.find_row(Tr.items(), 'Cancel');
            env.flog('trade: cancel with ' .. tostring(T.with) .. ' (from the question)');
            if (c) then env.pick(c); else env.press('escape'); end
            acted = 'cancel';
        end
        Tr.q_cancel = { x + 16, by, cw, 44 };
        if (K.button(dl, z, x + 16 + cw + 8, by, cw, 44, 'Not yet', 'gray', 15)) then Tr.confirm = nil; end
        if (K.button(dl, z, x + 16 + 2 * (cw + 8), by, cw, 44, 'Trade', live and 'filled' or 'gray', 15) and live) then
            Tr.confirm = nil;
            local ok = Tr.find_row(Tr.items(), 'OK');
            env.flog('trade: OK with ' .. tostring(T.with) .. (ok and '' or ' (no OK row: the original window)'));
            if (ok) then env.pick(ok); K.haptic('medium'); else env.show_original(); end
            acted = 'ok';
        end
        Tr.q_rect = { x + 16 + 2 * (cw + 8), by, cw, 44, x + 16 };
    else
        local function section(label, list, prefix, sy)
            K.text(dl, x + 22, sy + 6, 11, C.label2, label:upper(), 'semibold');
            sy = sy + sec_h;
            local rows = side_rows(list, Nat, prefix);
            if (#rows == 0) then
                K.rect(dl, x + 10, sy, w - 20, rh, C.fill, 12);
                K.text(dl, x + 22, K.vc(sy, rh, 14), 14, C.label3, 'Nothing yet');
                return sy + rh + 12;
            end
            if (Nat) then
                local sig = { prefix, tostring(#rows) };
                for _, r in ipairs(rows) do sig[#sig + 1] = r.key .. r.title .. r.trailing; r.gil = nil; end
                Nat.list('trade_' .. prefix, x, sy, w, #rows * rh + 12, 'rows', rh, false, table.concat(sig, '|'), { { key = prefix, title = '', rows = rows } });
                Nat.take('trade_' .. prefix);
            else
                local list2 = {};
                for _, r in ipairs(rows) do list2[#list2 + 1] = { title = r.title, value = r.trailing, value_col = r.gil and C.yellow or nil, h = rh }; end
                K.list(dl, z, K.scroll('fu_trade_' .. prefix), x, sy, w, #rows * rh + 12, { { rows = list2 } }, { top = -6 });
            end
            return sy + #rows * rh + 12;
        end
        local sy = section((T.with or 'They') .. ' offers', theirs, 't', ly);
        section('You offer', mine, 'm', sy + 6);
    end
    -- the foot: Cancel (the game's), Change items (the game's own window), OK (asks first)
    local fy = y + h - foot + 8;
    if (not Tr.confirm) then
        local cw = (w - 32 - 16) / 3;
        if (K.button(dl, z, x + 16, fy, cw, 44, 'Cancel', 'red', 15)) then
            local c = Tr.find_row(Tr.items(), 'Cancel');
            env.flog('trade: cancel with ' .. tostring(T.with));
            if (c) then env.pick(c); else env.press('escape'); end
            acted = 'cancel';
        end
        local Pk = package.loaded['xi_ui_itempick'];   -- (actions, E3) the one item picker, or greyed with why
        if (Pk) then Pk.offer_button(dl, z, x + 16 + cw + 8, fy, cw, 44, 'Change items', 'trade', env); end
        local can = (#theirs + #mine) > 0 and not T.me_ok;
        if (K.button(dl, z, x + 16 + 2 * (cw + 8), fy, cw, 44, T.me_ok and 'OK sent' or 'OK', can and 'filled' or 'gray', 15) and can) then Tr.confirm = true; Tr.armed = 0; Tr.sig = offer_sig(T, question); Tr.changed = nil; K.haptic('light'); end
        Tr.foot = { x + 16, fy, cw, 44, x + 16 + 2 * (cw + 8) };
    end
    if (Pg.sheet_end(dl, pg)) then   -- (the frame's Close: the question put away, else the trade's own Cancel)
        if (Tr.confirm) then Tr.confirm = nil;
        else
            local c = Tr.find_row(Tr.items(), 'Cancel');
            env.flog('trade: cancel with ' .. tostring(T.with) .. ' (Close)');
            if (c) then env.pick(c); else env.press('escape'); end
            acted = 'cancel';
        end
    end
    Tr.last = { rect = { x, y, w, h }, theirs = #theirs, mine = #mine, question = Tr.confirm and question or nil, acted = acted, framed = pg ~= nil };
    return Tr.last;
end

return Tr;
