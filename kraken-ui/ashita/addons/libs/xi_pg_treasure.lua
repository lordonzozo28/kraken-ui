-- xi_pg_treasure.lua (group pack): the treasure pool in the one frame (xi_ui_page), Lot and Pass without the game's
-- treasure window. Data: memory (the pool, xi_ui_game.treasure); a Lot / Pass is the client's own packet (0x041 /
-- 0x042, what the game's window sends: xi_ui_group.lot / pass).
--   A row an item: its picture, name (x count), Rare / Ex, the best lot so far and who has it, your own (your roll, or
--   Passed), the time left before it goes (5 minutes from the drop) as a thin bar; Lot and Pass at its right.
--   A Rare item you already carry: no Lot ("You have one"), Pass only. A full inventory: a warning over the list.
--   The frame's actions: Lot all (items you have not acted on) and Pass all, each a second tap to confirm.
local K = require('xi_ui_ios');
local G = require('xi_ui_game');
local Grp = require('xi_ui_group');
local C = K.C;
local okArt, Art = pcall(require, 'xi_ui_art');
if (not okArt) then Art = nil; end

local P = { armed = nil };
local ROW = 66;

local function pool()
    local ok, p = pcall(Grp.pool);
    return (ok and type(p) == 'table') and p or {};
end

local function inv_full()
    local ok, bags = pcall(G.bags);
    if (not ok) then return false; end
    for _, b in ipairs(bags) do if (b.id == 0) then return b.count >= b.max; end end
    return false;
end

function P.spec(ctx)
    local items = pool();
    local acts = nil;
    if (#items > 0 and not P.LOT_OFF) then
        local la = P.armed and P.armed.key == 'lot_all' and G.now() < P.armed.t;
        local pa = P.armed and P.armed.key == 'pass_all' and G.now() < P.armed.t;
        acts = { { key = 'lot_all', label = la and 'Tap again' or 'Lot all', style = 'filled' },
            { key = 'pass_all', label = pa and 'Tap again' or 'Pass all', style = pa and 'red' or 'gray' } };
    end
    return { title = 'Treasure', back = 'Menu', actions = acts, want_h = P.want_h(ctx),
        state = (#items == 0) and 'empty' or nil, empty = { glyph = 'chest', title = 'The pool is empty', sub = 'Items your party finds show up here.' } };
end
-- (r17h) Lot / Pass live (Onzozo's yes): P.LOT_OFF true greys them with Grp.LOT_HINT and sends nothing
P.LOT_OFF = false;
--[[ P.send(kind, slot): the client's own Lot (0x041) / Pass (0x042), as the game's treasure window sends it and as
     Windower's packets/fields.lua has it: the 4-byte header (id, size 0x04 = 8 bytes, the sync the client fills), the
     pool slot at 0x04, padding to 8. Called only by xi_ui_group's send (the slot checked against the pool, once per tap).
     (r17k) sent through the one sender xi_ui_send (lane 'treasure'), the only outgoing-packet call site. --]]
function P.send(kind, slot)
    if (P.LOT_OFF or (kind ~= 'lot' and kind ~= 'pass') or type(slot) ~= 'number' or slot < 0 or slot > 9) then return false; end
    local id = (kind == 'lot') and 0x41 or 0x42;
    local bytes = { id, 0x04, 0x00, 0x00, slot, 0x00, 0x00, 0x00 };
    return (require('xi_ui_send').send_bytes('treasure', bytes));   -- (r17k) the one sender's treasure lane
end
Grp.sender = P.send;
function P.want_h(ctx) local n = #pool(); return 30 + math.max(1, n) * ROW + 40; end

local function draw_item(dl, x, y, w, h, row)
    local e = row.e;
    local T = K.T;
    local z = row.z;
    if (row.clip and (y < row.clip[1] - 1 or y + h > row.clip[2] + 1)) then z = {}; end
    -- the buttons at the right
    local bw, bh = 58, 32;
    local by = y + 10;
    local right = x + w;
    row.lot_r, row.pass_r = nil, nil;
    if (e.mine == 'pass') then
        K.text_r(dl, right, by + 8, T.footnote, C.label2, 'Passed');
        right = right - K.tw('Passed', T.footnote) - 10;
    elseif (P.LOT_OFF) then   -- (r17h) greyed, nothing to tap: the game's treasure menu lots and passes
        local s = (e.mine == 'lot') and ('Lot ' .. e.lot) or nil;
        local px = right - bw;
        K.rect(dl, px, by, bw, bh, C.fill, bh * 0.5);
        K.text_c(dl, px, K.vc(by, bh, T.footnote), bw, T.footnote, C.label3, 'Pass', 'semibold');
        right = px - 8;
        if (s) then K.text_r(dl, right, by + 8, T.footnote, C.tint, s, 'semibold'); right = right - K.tw(s, T.footnote, 'semibold') - 10;
        else
            local lx = right - bw;
            K.rect(dl, lx, by, bw, bh, C.fill, bh * 0.5);
            K.text_c(dl, lx, K.vc(by, bh, T.footnote), bw, T.footnote, C.label3, 'Lot', 'semibold');
            right = lx - 8;
        end
    else
        local px = right - bw;
        local pp = K.hit(z, 'press', px, by - 6, bw, bh + 12);
        K.rect(dl, px, by, bw, bh, pp and C.fill2 or C.fill, bh * 0.5);
        local parm = P.armed and P.armed.key == ('pass' .. e.i) and G.now() < P.armed.t;
        K.text_c(dl, px, K.vc(by, bh, T.footnote), bw, T.footnote, parm and C.red or C.label, parm and 'Sure?' or 'Pass', 'semibold');
        row.pass_r = { px, by - 6, bw, bh + 12 };
        right = px - 8;
        if (e.mine == 'lot') then
            local s = 'Lot ' .. e.lot;
            K.text_r(dl, right, by + 8, T.footnote, C.tint, s, 'semibold');
            right = right - K.tw(s, T.footnote, 'semibold') - 10;
        elseif (e.rare_have) then
            K.text_r(dl, right, by + 1, 11, C.orange, 'You have one', 'semibold');
            K.text_r(dl, right, by + 15, 11, C.label2, 'Rare');
            right = right - K.tw('You have one', 11, 'semibold') - 10;
        else
            local lx = right - bw;
            local lp = K.hit(z, 'press', lx, by - 6, bw, bh + 12);
            K.rect(dl, lx, by, bw, bh, lp and K.fade(C.accent_fill, 0.7) or C.accent_fill, bh * 0.5);
            K.text_c(dl, lx, K.vc(by, bh, T.footnote), bw, T.footnote, K.on(C.accent_fill), 'Lot', 'semibold');
            row.lot_r = { lx, by - 6, bw, bh + 12 };
            right = lx - 8;
        end
    end
    -- the item
    local isz = 32;
    local ref = G.item_icon(e.id);
    if (ref and Art) then Art.image(dl, ref, x, y + 10, isz, isz, 7);
    else K.rect(dl, x, y + 10, isz, isz, C.fill, 7); K.glyph(dl, 'chest', x + isz * 0.5, y + 10 + isz * 0.5, 20, C.label2, 1.6); end
    local tx = x + isz + 10;
    local tw = right - tx;
    local name = e.name .. ((e.count or 1) > 1 and (' x' .. e.count) or '');
    local tags = (e.rare and 'Rare ' or '') .. (e.ex and 'Ex' or '');
    local tagw = (tags ~= '') and (K.tw(tags, 11, 'semibold') + 8) or 0;
    K.text(dl, tx, y + 9, T.body, C.label, K.fit(name, T.body, tw - tagw, 'semibold'), 'semibold');
    if (tags ~= '') then K.text(dl, tx + math.min(tw - tagw, K.tw(K.fit(name, T.body, tw - tagw, 'semibold'), T.body, 'semibold')) + 8, y + 12, 11, C.orange, tags, 'semibold'); end
    local best = (e.winner and e.win_lot and e.win_lot > 0) and ('Best: ' .. e.winner .. ' ' .. e.win_lot) or 'No lots yet';
    K.text(dl, tx, y + 9 + T.body + 4, T.footnote, C.label2, K.fit(best, T.footnote, tw));
    -- the time left (5 minutes from the drop)
    if (e.left) then
        local frac = math.max(0, math.min(1, e.left / 300));
        local col = (e.left < 60) and C.red or ((e.left < 120) and C.orange or C.label3);
        K.bar(dl, tx, y + h - 9, x + w - tx, 3, frac, col);
        K.text_r(dl, x + w, y + h - 22, 10, col, G.fmt_secs(e.left));
    end
end

function P.draw(ctx, dl, pg)
    local items = pool();
    local z = K.zone('##pg_treasure', pg.x, pg.y, pg.w, pg.h);
    local rows = {};
    for _, e in ipairs(items) do rows[#rows + 1] = { key = 'i' .. e.i, e = e, z = z, clip = { pg.y, pg.y + pg.h }, h = ROW, draw = draw_item }; end
    local secs = { { header = #items .. ((#items == 1) and ' item' or ' items'), rows = rows,
        footer = (P.LOT_OFF and (Grp.LOT_HINT .. '. ') or '') .. (inv_full() and 'Your inventory is full: a won item would be lost.' or 'Unclaimed items go after 5 minutes.') } };
    local r = K.list(dl, z, K.scroll('pg_treasure'), pg.x, pg.y, pg.w, pg.h, secs, { top = -6 });
    if (r and r.e) then
        if (r.lot_r and K.inside(z.tap, r.lot_r[1], r.lot_r[2], r.lot_r[3], r.lot_r[4])) then Grp.lot(r.e.i); K.haptic('medium');
        elseif (r.pass_r and K.inside(z.tap, r.pass_r[1], r.pass_r[2], r.pass_r[3], r.pass_r[4])) then   -- (r17h) Pass: tap, then tap again in 3 s
            local k = 'pass' .. r.e.i;
            if (P.armed and P.armed.key == k and G.now() < P.armed.t) then P.armed = nil; Grp.pass(r.e.i); K.haptic('medium');
            else P.armed = { key = k, t = G.now() + 3 }; K.haptic('light'); end
        end
    end
end

function P.handle(ctx, pg)
    if (not P.LOT_OFF and (pg.action == 'lot_all' or pg.action == 'pass_all')) then
        if (P.armed and P.armed.key == pg.action and G.now() < P.armed.t) then
            P.armed = nil;
            if (pg.action == 'lot_all') then Grp.lot_all(); else Grp.pass_all(); end
            K.haptic('medium');
        else P.armed = { key = pg.action, t = G.now() + 3 }; end
    end
    if (pg.close) then P.armed = nil; return 'close'; end
    if (pg.back) then P.armed = nil; return 'menu'; end
    return nil;
end

return P;
