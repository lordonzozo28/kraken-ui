--[[ xi_ui_shop.lua: an NPC shop as Full UI's own sheet (Buy / Sell), over the game's shop windows.

While a vendor's list is fresh (xi_ui_econ: 0x03C) and the game's window in front is one of the shop's, this sheet
stands in for it. iOS's own rows (Nat.list: the item's picture, its name, Rare / Ex badges, the price trailing), or the
drawn list off iOS.

  Buy   the vendor's goods in the game's order. A tap opens the item's record (Nat.record, an iOS sheet) with how
        many to buy: 1, 12, a stack, as many as gil and bag allow. Each asks first ("Buy 12 Distilled Water for 192
        gil?"); only that second tap buys, as /sell shopbuy <shop index> <count> to sellband (0.5.2), whose own
        code (xi_shop) buys a stack at a time, each waiting for the vendor's answer. Full UI sends no packet.
  Sell  what you carry in the main inventory, one row per item (its stacks together), what a vendor pays: the price
        a vendor quoted this session, else ~ the item table's (xi_sellprice). A tap opens its record: Sell all (asks
        first) or Check the price (appraises only, sells nothing). Selling is sellband's (0.5.2's /sell slots and
        /sell checkslots); items vendors refuse (No Sale), worn ones and ones in your bazaar show why, never a button.
  Foot  Show original (the game's own window) and Done (the game's cancel: the shop closes).

  S.claims(front, E, now)   S.draw(dl, env)   S.buy_actions(g, gil, max)   S.sell_rows(items, E, DB)
  env = { x, w, bottom, top, material, hit, flog, nat, press, show_original, cmd, E, G, DB, now } --]]
local K = require('xi_ui_ios');
local okPg_, Pg = pcall(require, 'xi_ui_page');
if (not okPg_) then Pg = nil; end
local S = {};
-- r17f: buying and selling here need sellband 0.5.2 md5 6b6f06ad (reviewed by the sell thread, tested by the integrator:
-- the count asked is the count sold, No Sale skipped, a closed shop refuses). Every buy and sell asks first (two taps).
-- S.TRADE = false turns them off: every buy / sell / check button greyed with S.OFF_WHY, nothing sent. Ship false with
-- any older sellband (0.5.1 has none of these commands).
S.TRADE = true;
S.OFF_WHY = 'Not yet: use Show original to buy or sell';
local function gate(acts)
    if (S.TRADE) then return acts; end
    for _, a in ipairs(acts) do a[3], a[4], a.cmd = 'x', S.OFF_WHY, nil; end
    return acts;
end

S.tab = 1;              -- 1 Buy, 2 Sell
S.FRESH = 600;          -- seconds a vendor's list counts as the open shop (the zone change clears it anyway)
S.last = nil;           -- what the last frame drew (the previews' checks)
S.open_key = nil;       -- the previews' way to open a row's record as a tap would ('g<index>' / 'i<item id>')

local NO_SALE, EX, RARE = 0x1000, 0x4000, 0x8000;
local function bit(v, b) return math.floor((v or 0) / b) % 2 == 1; end

function S.fmt(n)
    local s = tostring(math.floor((n or 0) + 0.5));
    while true do local r, k = s:gsub('^(%d+)(%d%d%d)', '%1,%2'); s = r; if (k == 0) then break; end end
    return s;
end
local fmt = S.fmt;

function S.short(front) return (tostring(front or ''):gsub('^menu%s+', ''):gsub('%s+$', '')); end
-- the game's shop windows (host/fullui_names.inc): the shop's own, a guild's, and the number / yes-no it asks with
-- (review) not the guild's: a guild shop sends no 0x03C list, so the goods held would be the last vendor's
S.WINDOWS = { shopmain = true, shopbuy = true, shopsell = true };
function S.claims(front, E, now)
    if (E == nil or E.shop == nil or not E.shop.open or #E.shop.goods == 0) then return false; end
    if (now and now - (E.shop.at or 0) > S.FRESH) then return false; end
    local s = S.short(front);
    return S.WINDOWS[s] == true or s:sub(1, 4) == 'shop';
end

---------------------------------------------------------------------------------------------------------------------
-- Buy: how many, and what stops more
---------------------------------------------------------------------------------------------------------------------
-- room: { free = free inventory slots, room = space left on part stacks of this item }
function S.max_of(g, gil, stack, room)
    local space = (room.free or 0) * stack + (room.part or 0);
    local afford = (g.price > 0) and math.floor(gil / g.price) or space;
    if (afford < space) then return afford, 'gil'; end
    return space, 'bag';
end

-- the record's actions for a good: { title, sf, flags, reason, confirm, qty }
function S.buy_actions(g, gil, stack, room)
    local acts = {};
    local mx, by = S.max_of(g, gil, stack, room);
    local why = (by == 'gil') and 'Not enough gil' or 'No room in your inventory';
    local seen = {};
    local function add(q, label)
        if (q == nil or q <= 0 or seen[q]) then return; end
        seen[q] = true;
        local ok = q <= mx;
        acts[#acts + 1] = { ('%s  \194\183  %s gil'):format(label, fmt(q * g.price)), 'cart', ok and 'k' or 'x', ok and '' or why,
            ('Buy %d %s for %s gil?'):format(q, g.name or 'of this', fmt(q * g.price)), qty = q };
    end
    add(1, 'Buy 1');
    if (stack >= 12) then add(12, 'Buy 12'); end
    if (stack > 1) then add(stack, ('Buy a stack (%d)'):format(stack)); end
    if (mx > stack) then add(mx, ('Buy %d (all you can)'):format(mx)); end
    if (mx <= 0) then acts[1][3], acts[1][4] = 'x', why; end
    return gate(acts), mx, by;
end

---------------------------------------------------------------------------------------------------------------------
-- Sell: one row an item, its stacks together
---------------------------------------------------------------------------------------------------------------------
-- items: G.bag_items(0) rows ({ slot, id, name, count, equipped, it }); returns rows sorted: sellable first, then by value
function S.sell_rows(items, E, DB)
    local by, out = {}, {};
    for _, e in ipairs(items or {}) do
        local r = by[e.id];
        if (r == nil) then
            local flags = e.it and tonumber(e.it.Flags) or 0;
            r = { id = e.id, name = e.name, count = 0, stacks = {}, rare = bit(flags, RARE), ex = bit(flags, EX), why = nil };
            if (bit(flags, NO_SALE)) then r.why = 'Vendors won\'t take it'; end
            by[e.id] = r; out[#out + 1] = r;
        end
        if (e.equipped) then r.worn = true;
        elseif (e.bazaar) then r.bazaar = true;
        else r.count = r.count + (e.count or 1); r.stacks[#r.stacks + 1] = { slot = e.slot, id = e.id, count = e.count or 1 }; end
    end
    for _, r in ipairs(out) do
        if (r.why == nil and r.count == 0) then r.why = r.worn and 'Worn, or in your bazaar' or 'None to sell'; end
        local q = E and E.shop and E.shop.quotes and E.shop.quotes[r.id];
        if (q) then r.unit, r.quoted = q, true;
        elseif (DB and DB.get) then local ok, v = pcall(DB.get, r.id); if (ok and v) then r.unit = v; end end
        r.total = r.unit and r.unit * r.count or nil;
    end
    table.sort(out, function (a, b)
        if ((a.why == nil) ~= (b.why == nil)) then return a.why == nil; end
        local av, bv = a.total or -1, b.total or -1;
        if (av ~= bv) then return av > bv; end
        return (a.name or '') < (b.name or '');
    end);
    return out;
end

-- the command for sellband: /sell slots 5:640:12,7:640:3
function S.slots_arg(stacks, one)
    local t = {};
    for k, s in ipairs(stacks) do if (k == 1 or not one) then t[#t + 1] = ('%d:%d:%d'):format(s.slot, s.id, s.count); end end
    return table.concat(t, ',');
end

function S.price_text(r)
    if (r.total == nil) then return '?'; end
    return (r.quoted and '' or '~') .. fmt(r.total) .. ' g';
end

-- q of an item's count, from its stacks in order (the last one in part): the action that asks first
function S.sell_some(r, q)
    local parts, left = {}, q;
    for _, st in ipairs(r.stacks) do
        if (left <= 0) then break; end
        local c = math.min(st.count, left);
        parts[#parts + 1] = ('%d:%d:%d'):format(st.slot, st.id, c);
        left = left - c;
    end
    local gil = r.unit and ((r.quoted and '' or '~') .. fmt(r.unit * q) .. ' gil') or nil;
    return { ('Sell %d%s'):format(q, gil and ('  \194\183  ' .. gil) or ''), 'dollarsign.circle', 'k', '',
        ('Sell %d %s%s?'):format(q, r.name or 'of this', gil and (' for ' .. gil) or ''),
        cmd = '/sell slots ' .. table.concat(parts, ','), what = ('sell %d of %d %s'):format(q, r.count, r.name or '?') };
end

function S.sell_actions(r)
    if (r.why) then return { { r.why, 'nosign', 'x', r.why, '' } }; end
    local n = #r.stacks;
    return gate {
        { ('Sell all %d  \194\183  %s'):format(r.count, S.price_text(r)), 'dollarsign.circle', 'k', '',
          ('Sell %d %s%s?'):format(r.count, r.name or 'of this', r.total and (' for ' .. S.price_text(r):gsub(' g$', ' gil')) or ''),
          cmd = '/sell slots ' .. S.slots_arg(r.stacks), what = ('sell %d %s in %d stack%s'):format(r.count, r.name or '?', n, n == 1 and '' or 's') },
        { 'Check the price (sells nothing)', 'tag', '', '', '', cmd = '/sell checkslots ' .. S.slots_arg(r.stacks, true), what = 'check ' .. (r.name or '?') },
    };
end

---------------------------------------------------------------------------------------------------------------------
-- the sheet
---------------------------------------------------------------------------------------------------------------------
local function bag_room(G, id, stack)
    local free, part = 0, 0;
    if (G and G.bags and G.bag_items) then
        for _, b in ipairs(G.bags()) do if (b.id == 0) then free = math.max(0, (b.max or 0) - (b.count or 0)); end end
        for _, e in ipairs(G.bag_items(0)) do if (e.id == id and not e.equipped) then part = part + math.max(0, stack - (e.count or 1)); end end
    end
    return { free = free, part = part };
end
local function stack_of(G, id)
    local it = G and G.item and G.item(id);
    local s = it and tonumber(it.StackSize) or 1;
    return (s and s > 0) and s or 1;
end

function S.have(G, id)
    local n = 0;
    if (G and G.bag_items) then for _, e in ipairs(G.bag_items(0)) do if (e.id == id) then n = n + (e.count or 1); end end end
    return n;
end

-- the line under the title: an order in flight (counted from what has landed in the bag), a sale just made, else nil
function S.status(env)
    local E, G = env.E, env.G;
    local b = S.buying;
    if (b) then
        local got = math.max(0, S.have(G, b.g.id) - b.base);
        local lb = E.shop.last_buy;
        if (got >= b.want) then S.buying = nil; S.bought = { n = got, name = b.g.name, at = env.now };
        elseif (env.now - b.at > 8 and (lb == nil or env.now - lb.at > 3)) then
            S.buying = nil; S.bought = { n = got, name = b.g.name, at = env.now, why = (got == 0) and 'No answer from sellband or the vendor.' or 'Stopped.' };
        else return ('Buying %d / %d %s'):format(got, b.want, b.g.name or ''), K.C.yellow; end
    end
    local l = S.bought;
    if (l and env.now - l.at < 6) then return (l.why and (l.why .. ' ') or '') .. ('Bought %d %s.'):format(l.n, l.name or ''), l.why and K.C.red or K.C.green; end
    local sale = E.shop.last_sale;
    if (sale and env.now - (sale.at or 0) < 4) then return ('Sold %d stack%s this visit.'):format(E.shop.sold or 1, (E.shop.sold or 1) == 1 and '' or 's'), K.C.green; end
    return nil;
end

-- an item's record: iOS's own sheet (Nat.record: each action asks first where its flags say 'k'), else the drawn one
-- inside this sheet (S.rec: its actions as buttons; one that asks first shows its question with Cancel and the action)
function S.present(env, rec)
    local Nat = env.nat;
    S.rec, S.confirm, S.qty = nil, nil, 1;
    if (Nat) then
        Nat.record('shop_record', { title = rec.title, sub = rec.sub, image = Nat.item_image(rec.id), body = rec.body or '', badges = '' }, rec.acts,
            function (i) local act = rec.acts[i or 0]; if (act and not act[3]:find('x')) then rec.run(act); end end);
    else
        S.rec = rec;
    end
end

S.STEP_H = 96;   -- (the stepper's two rows)
local function draw_rec(dl, z, env, x, y, w, h)
    local C = K.C;
    local rec = S.rec;
    K.text(dl, x + 18, y + 4, 16, C.label, K.fit(rec.title, 16, w - 36, 'semibold'), 'semibold');
    K.text(dl, x + 18, y + 26, 12.5, C.label2, K.fit(rec.sub or '', 12.5, w - 36));
    local by = y + 50;
    if (S.confirm_first) then   -- (the previews: the question as a tap on the first action would ask it)
        S.confirm_first = nil;
        for _, act in ipairs(rec.acts) do if (S.confirm == nil and act[3]:find('k') and not act[3]:find('x')) then S.confirm = act; end end
    end
    if (S.confirm) then
        local act = S.confirm;
        K.text(dl, x + 18, by, 14, C.label, K.fit(act[5] ~= '' and act[5] or act[1], 14, w - 36), 'semibold');
        local cw = (w - 32 - 8) / 2;
        if (K.button(dl, z, x + 16, by + 30, cw, 44, 'Cancel', 'gray', 15)) then S.confirm = nil; end
        if (K.button(dl, z, x + 16 + cw + 8, by + 30, cw, 44, act.qty and 'Buy' or 'Sell', 'filled', 15)) then
            S.confirm, S.rec = nil, nil;
            rec.run(act);
        end
        S.drawn_rec = { confirm = true, y = by + 30 };
        return;
    end
    S.drawn_rec = { rows = {} };
    for i, act in ipairs(rec.acts) do
        local off = act[3]:find('x') ~= nil;
        if (by + 44 > y + h) then break; end
        if (K.button(dl, z, x + 16, by, w - 32, 40, K.fit(act[1], 14, w - 56), (off or not act[3]:find('k')) and 'gray' or 'filled', 14) and not off) then
            if (act[3]:find('k')) then S.confirm = act; else S.rec = nil; rec.run(act); end
            K.haptic('light');
        end
        S.drawn_rec.rows[i] = { x + 16, by, w - 32, 40, off };
        by = by + 44;
        if (off and act[4] ~= '' and act[4] ~= act[1]) then K.text(dl, x + 22, by - 3, 11, C.label3, K.fit(act[4], 11, w - 44)); by = by + 12; end
    end
    -- (review E7) any amount: -10 - n + +10, then the one button that asks first (5 Echo Drops is one purchase)
    local st = rec.step;
    if (st and S.TRADE and st.max > 1 and by + S.STEP_H <= y + h + 0.5) then
        S.qty = math.max(1, math.min(st.max, S.qty or 1));
        local bw = 50;
        local keys = { { '-10', -10 }, { '-', -1 }, { '+', 1 }, { '+10', 10 } };
        local mid = w - 32 - 4 * bw - 3 * 6;
        S.drawn_rec.step = {};
        for i, k in ipairs(keys) do
            local bx = x + 16 + (i - 1) * (bw + 6) + ((i > 2) and mid or 0);
            if (K.button(dl, z, bx, by + 4, bw, 40, k[1], 'gray', 16)) then S.qty = math.max(1, math.min(st.max, S.qty + k[2])); K.haptic('light'); end
            S.drawn_rec.step[i] = { bx, by + 4, bw, 40 };
        end
        K.text_c(dl, x + 16 + 2 * (bw + 6), by + 6, mid - 6, 20, C.label, tostring(S.qty), 'semibold');
        K.text_c(dl, x + 16 + 2 * (bw + 6), by + 30, mid - 6, 11, C.label2, 'of ' .. st.max);
        local act = st.make(S.qty);
        if (K.button(dl, z, x + 16, by + 50, w - 32, 40, K.fit(act[1], 14, w - 56), 'filled', 14)) then S.confirm = act; K.haptic('light'); end
        S.drawn_rec.go = { x + 16, by + 50, w - 32, 40 };
    end
end

-- (review) the sheet starts clean: no record, no question, no purchase being counted (xi_ui_market calls it when
-- the sheet was away; S.draw when the vendor's list is a new one)
function S.reset()
    S.rec, S.confirm, S.buying, S.record = nil, nil, nil, nil;
    local okN, Nat = pcall(require, 'xi_ui_native');
    if (okN and Nat and Nat.forget) then pcall(Nat.forget, 'shop_record'); end
end
-- the goods a record was opened on are still what the vendor sells at that place in its list
function S.same_goods(E, g)
    local now = E and E.shop and E.shop.by_index and E.shop.by_index[g.index];
    return now ~= nil and now.id == g.id and now.price == g.price;
end

function S.draw(dl, env)
    local C, T = K.C, K.T;
    local E, G, Nat = env.E, env.G, env.nat;
    if (S.serial ~= E.shop.serial) then S.serial = E.shop.serial; S.reset(); end   -- (review) another vendor's list: nothing carried over
    local gil = (G and G.gil and G.gil()) or 0;
    local x, w = env.x, env.w;
    local head, foot = 96, 60;
    local rh = Nat and Nat.row_h(K.compact) or (K.compact and 36 or 38);
    local goods = E.shop.goods;
    local srows = (S.tab == 2) and S.sell_rows(G and G.bag_items and G.bag_items(0) or {}, E, env.DB) or nil;
    local n = (S.tab == 1) and #goods or #srows;
    local body = math.max(1, n) * rh + 16;
    if (S.rec and not Nat) then   -- (a drawn record hugs its buttons: title, sub, one 44 pt row an action, or the question)
        local extra = 0;
        for _, act in ipairs(S.rec.acts) do if (act[3]:find('x') and act[4] ~= '' and act[4] ~= act[1]) then extra = extra + 12; end end
        body = S.confirm and (50 + 30 + 44 + 12) or (50 + #S.rec.acts * 44 + extra + 8 + ((S.rec.step and S.TRADE and S.rec.step.max > 1) and S.STEP_H or 0));
    end
    local h = math.min(head + body + foot, env.bottom - env.top);
    local y = env.bottom - h;
    local a = K.appear('fu_shop', true);
    y = y + math.floor((1 - a) * 40);
    env.hit(x, y, w, h);
    -- the panel in the theme: Dark glass keeps the layer's own sheet (as the generic list's); FFXI blue and Light glass
    -- their strong glass (docs/fullui-theme-spec.md: no live blur in ImGui, so the strong fill)
    local z, pg = Pg.sheet(dl, env, 'shop', '##fu_shop', 'Shop', x, y, w, h);
    K.text_r(dl, x + w - (pg and 56 or 18), y + (pg and 14 or 19), 14, C.yellow, fmt(gil) .. ' gil', 'semibold');
    -- the status line: a purchase running, what just happened, else what to do
    local st, sc = S.status(env);
    K.text(dl, x + 18, y + 40, 12.5, sc or C.label2, K.fit(st or ((S.tab == 1) and 'Tap an item to buy it.' or 'Tap an item to sell it or check its price.'), 12.5, w - 36));
    -- Buy / Sell: a segmented control (drawn as the job change's; its own hit boxes, the sheet's zone is shared)
    local sy, sw = y + 58, w - 32;
    K.rect(dl, x + 16, sy, sw, 30, C.track, 9);
    local hw = sw * 0.5;
    K.rect(dl, x + 16 + 2 + (S.tab - 1) * hw, sy + 2, hw - 4, 26, C.seg_on, 7);
    for i, lab in ipairs({ 'Buy', 'Sell' }) do
        K.text_c(dl, x + 16 + (i - 1) * hw, K.vc(sy, 30, 13), hw, 13, C.label, lab, S.tab == i and 'semibold' or nil);
        if (K.hit(z, 'tap', x + 16 + (i - 1) * hw, sy, hw, 30) and S.tab ~= i) then S.tab = i; S.rec, S.confirm = nil, nil; K.haptic('light'); if (Nat) then Nat.forget('shop_list'); end end
    end
    local ly, lh = y + head, h - head - foot;
    local acted = nil;
    if (S.rec and not Nat) then
        draw_rec(dl, z, env, x, ly, w, lh);
    elseif (S.tab == 1) then
        local rows, sig, by = {}, { 'buy', tostring(#goods), tostring(gil) }, {};
        for _, g in ipairs(goods) do
            local key = 'g' .. g.index;
            by[key] = g;
            local poor = g.price > gil;
            local it = G and G.item and G.item(g.id);
            local fl = it and tonumber(it.Flags) or 0;
            local badges = {};
            if (bit(fl, RARE)) then badges[#badges + 1] = 'Rare'; end
            if (bit(fl, EX)) then badges[#badges + 1] = 'Ex'; end
            rows[#rows + 1] = { key = key, title = g.name or '?', sub = table.concat(badges, ','), trailing = fmt(g.price) .. ' g', image = Nat and Nat.item_image(g.id) or nil,
                value_col = poor and C.red or C.label2, poor = poor };
            sig[#sig + 1] = key .. g.id .. ':' .. g.price .. (poor and '!' or '');
        end
        local function open(g)
            local stack = stack_of(G, g.id);
            local acts, mx = S.buy_actions(g, gil, stack, bag_room(G, g.id, stack));
            local desc = '';
            local it = G and G.item and G.item(g.id);
            if (it and it.Description) then desc = it.Description[1] or it.Description[0] or ''; end
            S.record = { kind = 'buy', g = g, acts = acts, max = mx };
            S.present(env, { id = g.id, title = g.name or '?', sub = fmt(g.price) .. ' gil each \194\183 up to ' .. mx, body = desc, acts = acts,
                step = { max = mx, make = function (q)
                    return { ('Buy %d  \194\183  %s gil'):format(q, fmt(q * g.price)), 'cart', 'k', '', ('Buy %d %s for %s gil?'):format(q, g.name or 'of this', fmt(q * g.price)), qty = q };
                end },
                run = function (act)
                    if (not S.TRADE) then return; end   -- r17f: off (see S.TRADE)
                    if (not S.same_goods(E, g)) then   -- (review) never an index of a list that has changed since
                        env.flog(('shop: buy %s refused: the vendor\'s list changed'):format(g.name or '?'));
                        S.bought = { n = 0, name = g.name, at = env.now, why = 'The shop changed. Pick it again.' };
                        return;
                    end
                    env.flog(('shop: buy %d %s (%d gil each)'):format(act.qty, g.name or '?', g.price));
                    S.buying = { g = g, want = act.qty, at = env.now, base = S.have(G, g.id) };
                    env.cmd(('/sell shopbuy %d %d'):format(g.index, act.qty));
                    K.haptic('medium');
                end });
        end
        if (S.open_key and by[S.open_key]) then local k = S.open_key; S.open_key = nil; open(by[k]); acted = k; end
        if (S.rec and not Nat) then draw_rec(dl, z, env, x, ly, w, lh);
        elseif (n == 0) then K.empty(dl, x, ly, w, lh, 'bag', 'Waiting for the vendor', 'Its goods come with the window.');
        elseif (Nat) then
            for _, r in ipairs(rows) do r.value_col, r.poor = nil, nil; end
            Nat.list('shop_list', x, ly, w, lh, 'rows', rh, false, table.concat(sig, '|'), { { key = 'goods', title = '', rows = rows } });
            for _, ev in ipairs(Nat.take('shop_list')) do if (ev.kind == 'select' and by[ev[1] or '']) then open(by[ev[1]]); acted = ev[1]; end end
        else
            local list = {};
            for _, r in ipairs(rows) do list[#list + 1] = { key = r.key, title = r.title, value = r.trailing, value_col = r.value_col, h = rh, sub = (r.sub ~= '') and r.sub or nil }; end
            local tapped = K.list(dl, z, K.scroll('fu_shop_buy'), x, ly, w, lh, { { rows = list } }, { top = -6 });
            if (tapped and by[tapped.key]) then open(by[tapped.key]); acted = tapped.key; end
        end
    else
        local rows, sig, by = {}, { 'sell', tostring(#srows) }, {};
        for _, r in ipairs(srows) do
            local key = 'i' .. r.id;
            by[key] = r;
            local badges = {};
            if (r.rare) then badges[#badges + 1] = 'Rare'; end
            if (r.ex) then badges[#badges + 1] = 'Ex'; end
            if (r.worn) then badges[#badges + 1] = 'E'; end
            local sub = table.concat(badges, ',');
            rows[#rows + 1] = { key = key, title = (r.count > 1) and (r.name .. '  x' .. r.count) or r.name, sub = sub,
                trailing = r.why and 'No sale' or S.price_text(r), image = Nat and Nat.item_image(r.id) or nil, why = r.why };
            sig[#sig + 1] = key .. r.count .. S.price_text(r) .. (r.why or '');
        end
        local function open(r)
            local acts = S.sell_actions(r);
            S.record = { kind = 'sell', r = r, acts = acts };
            S.present(env, { id = r.id, title = r.name or '?', sub = r.why or ((r.quoted and 'A vendor quoted ' or 'About ') .. fmt(r.unit or 0) .. ' gil each'),
                body = '', acts = acts,
                step = (not r.why) and { max = r.count, make = function (q) return S.sell_some(r, q); end } or nil,
                run = function (act) if (not S.TRADE or act.cmd == nil) then return; end env.flog('shop: ' .. act.what); env.cmd(act.cmd); K.haptic('medium'); end });
        end
        if (S.open_key and by[S.open_key]) then local k = S.open_key; S.open_key = nil; open(by[k]); acted = k; end
        if (S.rec and not Nat) then draw_rec(dl, z, env, x, ly, w, lh);
        elseif (n == 0) then K.empty(dl, x, ly, w, lh, 'bag', 'Nothing to sell', 'Your inventory is empty.');
        elseif (Nat) then
            for _, r in ipairs(rows) do r.why = nil; end
            Nat.list('shop_list', x, ly, w, lh, 'rows', rh, false, table.concat(sig, '|'), { { key = 'stock', title = '', rows = rows } });
            for _, ev in ipairs(Nat.take('shop_list')) do if (ev.kind == 'select' and by[ev[1] or '']) then open(by[ev[1]]); acted = ev[1]; end end
        else
            local list = {};
            for _, r in ipairs(rows) do list[#list + 1] = { key = r.key, title = r.title, value = r.trailing, value_col = r.why and C.label3 or nil, h = rh, sub = (r.sub ~= '') and r.sub or nil }; end
            local tapped = K.list(dl, z, K.scroll('fu_shop_sell'), x, ly, w, lh, { { rows = list } }, { top = -6 });
            if (tapped and by[tapped.key]) then open(by[tapped.key]); acted = tapped.key; end
        end
    end
    -- the foot: Show original, Done (the game's cancel)
    local fy = y + h - foot + 8;
    local cw = (w - 32 - 8) / 2;
    if (S.rec and not Nat) then
        if (K.button(dl, z, x + 16, fy, w - 32, 44, 'Back to the list', 'gray', 15)) then S.rec, S.confirm = nil, nil; end
    else
        -- (actions, E3) the dead Show original is gone (as the other sheets'): Done the foot's whole width
        if (K.button(dl, z, x + 16, fy, w - 32, 44, 'Done', 'gray', 15)) then env.press('escape'); end
        S.foot = { x + 16, fy, w - 32, 44, x + 16 };
    end
    if (Pg.sheet_end(dl, pg)) then   -- (the frame's Close: the record back to its list, else the game's cancel, as Done)
        if (S.rec and not Nat) then S.rec, S.confirm = nil, nil; else env.press('escape'); end
    end
    S.last = { tab = S.tab, rows = n, rect = { x, y, w, h }, list = { x, ly, w, lh }, acted = acted, status = st, framed = pg ~= nil };
    return S.last;
end

return S;
