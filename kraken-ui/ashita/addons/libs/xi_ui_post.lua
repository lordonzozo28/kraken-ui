--[[ xi_ui_post.lua: the delivery box as Full UI's own sheet.

While the delivery box is open (xi_ui_econ: 0x04B DeliOpen / PostOpen .. PostClose) and the game's own box window is in
front (`delivery`: the box you receive into, box 1; `post`: the box you send from, box 2), this sheet stands in for it:
each of the box's eight slots that holds something, with the item's picture, name and count, who sent it ("From Aldo")
or who it goes to and whether it has gone ("To Bel - Sent"). The game does the rest:

  a row     picks the game's own row for that slot (xi.ui.pick(slot + 1): items 1-8 are the slots, 9 OK, 10 Cancel, as
            host/fullui_names.inc names the window's rows); the game then asks its own question (receive, return,
            drop), which the generic list shows with the game's captions. If the window has no such row the original
            window opens instead.
  Send ...  (the send box) the original window: choosing an item and typing a name are the game's.
  Done      the game's Cancel row (else Escape).

Full UI sends no packet. The row-to-slot order is the one capture this needs from a real session
(docs/fullui-capture-list.md): until then a row's tap is the game's own selection only, never an action by itself.

  P.claims(front, E)   P.draw(dl, env)   P.rows(E, box)   env as xi_ui_trade's --]]
local K = require('xi_ui_ios');
local okPg_, Pg = pcall(require, 'xi_ui_page');
if (not okPg_) then Pg = nil; end
local P = {};

P.last = nil;
P.sim = nil;   -- the previews: the game window's items in place of xi.ui.items()
P.WINDOWS = { delivery = 1, post = 2 };
P.STAT = { [1] = 'Ready to send', [3] = 'Sent', [5] = 'Not sent', [6] = 'Received', [7] = '' };

function P.short(front) return (tostring(front or ''):gsub('^menu%s+', ''):gsub('%s+$', '')); end
function P.claims(front, E)
    return E ~= nil and E.post ~= nil and E.post.open == true and P.WINDOWS[P.short(front)] ~= nil;
end

function P.items()
    if (P.sim) then return P.sim; end
    if (xi and xi.ui and xi.ui.items) then local ok, t = pcall(xi.ui.items); if (ok and type(t) == 'table') then return t; end end
    return nil;
end
local function find_item(t, n)
    for _, r in ipairs(t or {}) do if (r.item == n) then return r; end end
    return nil;
end
local function find_cap(t, cap)
    for _, r in ipairs(t or {}) do if (tostring(r.cap or ''):lower() == cap) then return r.item; end end
    return nil;
end

-- the box's filled slots as rows: { key, slot, id, title, trailing, sub }
function P.rows(E, box)
    local out = {};
    for _, it in ipairs(E.post_rows(box)) do
        local who = tostring(it.who or ''):gsub('%z.*$', '');
        local sub;
        if (box == 1) then sub = (who ~= '') and ('From ' .. who) or nil;
        else
            local st = P.STAT[it.stat or 0];
            sub = (who ~= '') and ('To ' .. who) or nil;
            if (st and st ~= '') then sub = sub and (sub .. '  \194\183  ' .. st) or st; end
        end
        out[#out + 1] = { key = 's' .. it.slot, slot = it.slot, id = it.id, title = it.name or '?', trailing = (it.count or 1) > 1 and ('x' .. it.count) or '', sub = sub };
    end
    return out;
end

function P.draw(dl, env)
    local C = K.C;
    local E, Nat = env.E, env.nat;
    local box = P.WINDOWS[P.short(env.name)] or ((E.post.mode == 'post') and 2 or 1);
    local rows = P.rows(E, box);
    local rh = Nat and Nat.row_h(K.compact) or (K.compact and 36 or 38);
    local x, w = env.x, env.w;
    local head, foot = 62, 60;
    local n = math.max(1, #rows);
    local lh = n * rh + 12;
    local h = math.min(head + lh + 8 + foot, env.bottom - env.top);
    lh = math.min(lh, h - head - 8 - foot);
    local y = env.bottom - h;
    local a = K.appear('fu_post', true);
    y = y + math.floor((1 - a) * 40);
    env.hit(x, y, w, h);
    local z, pg = Pg.sheet(dl, env, 'post', '##fu_post', box == 1 and 'Delivery Box' or 'Send', x, y, w, h);
    local sub = (box == 1) and ('%d of 8 slots hold something. Tap one to take it or send it back.') or ('%d of 8 slots in use. Tap one to change it.');
    K.text(dl, x + 18, y + 40, 12.5, C.label2, K.fit(sub:format(#rows), 12.5, w - 36));
    local ly = y + head;
    local tapped;
    if (#rows == 0) then
        K.rect(dl, x + 10, ly, w - 20, rh, C.fill, 12);
        K.text(dl, x + 22, K.vc(ly, rh, 14), 14, C.label3, box == 1 and 'Nothing has come for you.' or 'Nothing in the send box.');
    elseif (Nat) then
        local sig = { tostring(box) };
        local nrows = {};
        for _, r in ipairs(rows) do
            sig[#sig + 1] = r.key .. r.title .. r.trailing .. (r.sub or '');
            nrows[#nrows + 1] = { key = r.key, title = r.title, sub = r.sub, trailing = r.trailing, image = Nat.item_image(r.id) };
        end
        Nat.list('post_list', x, ly, w, lh, 'rows', rh, false, table.concat(sig, '|'), { { key = 'box', title = '', rows = nrows } });
        for _, ev in ipairs(Nat.take('post_list')) do
            if (ev.kind == 'select') then for _, r in ipairs(rows) do if (r.key == ev[1]) then tapped = r; end end end
        end
    else
        local list = {};
        for _, r in ipairs(rows) do list[#list + 1] = { key = r.key, title = r.title, sub = r.sub, value = r.trailing, h = rh, chevron = true }; end
        local t = K.list(dl, z, K.scroll('fu_post_list'), x, ly, w, lh, { { rows = list } }, { top = -6 });
        if (t) then for _, r in ipairs(rows) do if (r.key == t.key) then tapped = r; end end end
    end
    if (tapped) then
        local it = find_item(P.items(), tapped.slot + 1);
        env.flog(('post: slot %d (%s) %s'):format(tapped.slot, tostring(tapped.title), it and 'picked' or 'not in the window: the original'));
        if (it) then env.pick(it.item); K.haptic('light'); else env.show_original(true); end   -- (r17f1) the safety hand-off stays
    end
    -- the foot: Send an item (the send box: the item picker, or greyed with why), Done (the game's Cancel)
    local fy = y + h - foot + 8;
    local Pk = (box == 2) and package.loaded['xi_ui_itempick'] or nil;   -- (actions, E3) no dead Show original
    local cw = Pk and (w - 32 - 8) / 2 or (w - 32);
    local dx = Pk and (x + 16 + cw + 8) or (x + 16);
    if (Pk) then Pk.offer_button(dl, z, x + 16, fy, cw, 44, 'Send an item', 'post', env); end
    if (K.button(dl, z, dx, fy, cw, 44, 'Done', 'filled', 15)) then
        local c = find_cap(P.items(), 'cancel');
        if (c) then env.pick(c); else env.press('escape'); end
    end
    P.foot = { x + 16, fy, cw, 44, dx };
    if (Pg.sheet_end(dl, pg)) then   -- (the frame's Close: as Done)
        local c = find_cap(P.items(), 'cancel');
        if (c) then env.pick(c); else env.press('escape'); end
    end
    P.last = { rect = { x, y, w, h }, list = { x, ly, w, lh }, rh = rh, rows = #rows, box = box, tapped = tapped and tapped.slot or nil };
    return P.last;
end

return P;
