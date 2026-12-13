--[[
  xi_ui_equip -- Full UI's own Equipment page (addons/libs/xi_ui_equip.lua), round 10, in place of the game's
  equipment window: the sixteen slots as the game lays them out (4 x 4), each the worn item's picture and
  name; a tap on a slot: a picker of what that slot can take from the bags one equips from (Inventory and the
  Wardrobes), the main job's and level's only, the worn one ticked. A tap on an item: the game's own
  /equip <slot> "<name>" (never a packet). Reads Ashita's inventory and resources only.

    local E = require('xi_ui_equip')
    E.draw(ctx, w, h); E.want_h(ctx, w)
--]]

local imgui = require('imgui');
local K = require('xi_ui_ios');
local G = require('xi_ui_game');
-- (r17o) an item's own text and the compare card (the picker's stat lines, its (i))
local okI, Info = pcall(require, 'xi_item_info');
if (not okI) then Info = nil; end
local okC, Cmp = pcall(require, 'xi_ui_compare');
if (not okC) then Cmp = nil; end

local E = { slot = nil };
local C = K.C;

-- the game's layout: weapons, then head neck ears, body hands rings, back waist legs feet (G.SLOT_NAMES' indices)
local GRID = { 0, 1, 2, 3, 4, 9, 11, 12, 5, 6, 13, 14, 15, 10, 7, 8 };
local LABEL = { [0] = 'Main', 'Sub', 'Range', 'Ammo', 'Head', 'Body', 'Hands', 'Legs', 'Feet', 'Neck', 'Waist', 'Ear 1', 'Ear 2', 'Ring 1', 'Ring 2', 'Back' };
E.GRID, E.LABEL = GRID, LABEL;

-- (round 14) Onzozo: "a slim 4x4 grid without the names and not a full box with a lot of padding. Think of the normal
-- in game compactness and make contextual menu items when selecting a slot or little bubble underneath to save
-- equip sets". The sixteen pictures only (an empty slot: its short name, faint), 4 pt apart; a tap on one: a bubble
-- under the grid, the item's name, its slot, level and bag, its text (the stats), Change and Remove; under that the
-- game's equip sets and lockstyle sets as small numbered chips (/equipset N, /lockstyleset N: the game's own).
local SHORT = { [0] = 'Main', 'Sub', 'Rng', 'Ammo', 'Head', 'Body', 'Hand', 'Legs', 'Feet', 'Neck', 'Wst', 'Ear', 'Ear', 'Ring', 'Ring', 'Back' };
local GLYPH = { [0] = 'slot_main', 'slot_sub', 'slot_range', 'slot_ammo', 'slot_head', 'slot_body', 'slot_hands', 'slot_legs', 'slot_feet',
    'slot_neck', 'slot_waist', 'slot_ear', 'slot_ear', 'slot_ring', 'slot_ring', 'slot_back' };
local GAP = 4;
local function cell(w) return math.floor(math.max(36, math.min(54, (w - 2 * 8 - 3 * GAP) / 4))); end
E.sel = nil;   -- the slot whose bubble is open

local okc, Chat = pcall(require, 'xi_ui_chat');
if (not okc or type(Chat) ~= 'table') then Chat = nil; end
-- (round 15) the item's text as the game's: Shift-JIS's wave dash (0x81 0x60) as '~', the rest through the chat's
-- cleaner (Shift-JIS to UTF-8 on the phone, bytes that are not UTF-8 dropped: never a broken string to ImGui)
local function clean(s)
    s = s:gsub('\129\96', '~');
    if (Chat and Chat.clean) then local ok, r = pcall(Chat.clean, s); if (ok and type(r) == 'string') then return r; end end
    return (s:gsub('[\128-\255]', ''));
end
local function item_text(it)
    if (it == nil) then return {}; end
    local d = it.Description;
    local s = (type(d) == 'table') and (d[1] or d[0]) or (type(d) == 'string' and d) or nil;
    if (type(s) ~= 'string' or s == '') then return {}; end
    local out = {};
    for line in s:gmatch('[^\n]+') do local c = clean(line); if (c ~= '') then out[#out + 1] = c; end end
    return out;
end
-- (round 15) Onzozo's audit: the stats one group per line or two columns. A group: words up to one that holds a
-- number after a + - : (DEF:120, HP+50, Elemental "Magic Atk. Bonus"+11, Unity Ranking: INT+10~15)
-- (r17f1) worn enchanted gear (a Warp Ring): Use, the game's own /item (Onzozo: "with my warp ring equipped, I can't use warp")
local function worn_use(worn)
    local r = worn and worn.it;
    if (r == nil) then return nil; end
    local f = tonumber(r.Flags) or 0;
    if (math.floor(f / 0x0200) % 2 == 1 or (tonumber(r.MaxCharges) or 0) > 0) then return ('/item "%s" <me>'):format(worn.name); end
    return nil;
end
E.worn_use = worn_use;
local function slot_buttons(worn) local t = { 'Change' }; if (worn) then t[#t + 1] = 'Remove'; end if (worn_use(worn)) then t[#t + 1] = 'Use'; end return t; end
local function slot_press(k, lbl, slot, worn)
    if (lbl == 'Change') then return 'change'; end
    local cmd = (lbl == 'Use') and worn_use(worn) or ('/equip ' .. G.SLOT_NAMES[slot + 1]);   -- the game's own: no item, the slot emptied
    K.haptic('medium'); G.cmd(cmd);
    if (E.flog) then pcall(E.flog, 'equip: ' .. cmd); end
end

function E.groups(lines)
    local out = {};
    for _, l in ipairs(lines) do
        local cur = nil;
        for word in l:gmatch('%S+') do
            cur = cur and (cur .. ' ' .. word) or word;
            if (cur:find('[%+%-:]%d') or cur:find('%d%%$')) then out[#out + 1] = cur; cur = nil; end
        end
        if (cur) then out[#out + 1] = cur; end
    end
    return out;
end
-- the groups laid out: short ones two to a line, long ones a line each; { { a, b } ... }
local function stat_rows(groups, w)
    local half = (w - 8) * 0.5;
    local rows, pend = {}, nil;
    for _, g in ipairs(groups) do
        local tw = K.tw(g, 12);
        if (tw <= half - 6) then
            if (pend) then rows[#rows + 1] = { pend, g }; pend = nil; else pend = g; end
        else
            if (pend) then rows[#rows + 1] = { pend }; pend = nil; end
            for _, wl in ipairs(K.wrap(g, 12, w)) do rows[#rows + 1] = { wl }; end
        end
    end
    if (pend) then rows[#rows + 1] = { pend }; end
    return rows;
end
local function bubble_lines(w, worn)
    if (not worn) then return {}; end
    local lines = {};
    for _, l in ipairs(item_text(worn.it)) do for _, wl in ipairs(K.wrap(l, 11, w - 20)) do lines[#lines + 1] = wl; end end
    while (#lines > 6) do table.remove(lines); end
    return lines;
end
local function bubble_h(w, worn)
    if (E.sel == nil or E.outside) then return 0; end
    return 10 + 18 + 15 + #bubble_lines(w, worn) * 14 + 8 + 30 + 10;
end

local CHIP_H = 28;   -- (review: declared before E.want_h, which read it as a nil global and failed under its pcall)
function E.want_h(ctx, w)
    if (E.slot ~= nil) then
        if (E.card and Cmp) then
            local okL, _, total = pcall(Cmp.layout, E.card.a, E.card.b, w);
            return 44 + ((okL and total) or 400) + 56;
        end
        local list = G.gear_for(E.slot, true);
        return 44 + 12 + math.max(1, #list) * E.ROW_H + 40 + 30;
    end
    local c = cell(w);
    local gb = ctx and ctx.pages and ctx.pages['Gear Builder'];
    return 6 + 4 * (c + GAP) + 4 + bubble_h(w, E.sel and G.worn(E.sel)) + ((gb and gb.save_worn) and 3 or 2) * (CHIP_H + 4) + 4;
end

-- (round 15) one row each, its label leading and the numbered chips scrolling after it (the game keeps no set
-- names we can read: Ashita has no reader for the equipset or lockstyle set names, so the chips stay numbered)
-- (r17f) only whole chips: as many as the row holds, the last one "›" turning to the next numbers when there are more
-- (a chip cut by the panel's edge read as clipped on the cover turned); E.chip_rects for run.lua's check
E.chip_page = {};
E.chip_rects = {};
local function chips(dl, z, sid, x, y, w, label, n, cmd)
    local lw = 30;
    K.text(dl, x + 2, K.vc(y, CHIP_H, 10), 10, C.label2, label:upper(), 'semibold');
    local cx0, cw0 = x + lw + 2, w - lw - 2;
    local cw, gap = 28, 4;
    local fit = math.max(2, math.floor((cw0 + gap) / (cw + gap)));
    local per = (n > fit) and (fit - 1) or n;
    local first = E.chip_page[sid] or 1;
    if (first > n) then first = 1; end
    local slots = {};
    for i = first, math.min(n, first + per - 1) do slots[#slots + 1] = i; end
    if (n > fit) then slots[#slots + 1] = 'more'; end
    for k, i in ipairs(slots) do
        local cx = cx0 + (k - 1) * (cw + gap);
        local pr = K.hit(z, 'press', cx, y, cw, CHIP_H);
        K.rect(dl, cx, y + 1, cw, CHIP_H - 2, pr and C.fill2 or C.fill, 13);
        E.chip_rects[#E.chip_rects + 1] = { cx, y + 1, cw, CHIP_H - 2, sid };
        if (i == 'more') then
            K.glyph(dl, 'chevron_r', cx + cw * 0.5, y + CHIP_H * 0.5, 12, C.label2, 2);
            if (K.hit(z, 'tap', cx, y, cw, CHIP_H)) then
                local nf = first + per;
                E.chip_page[sid] = (nf > n) and 1 or nf;
                K.haptic('light');
            end
        else
            K.text_c(dl, cx, K.vc(y, CHIP_H, 12), cw, 12, C.label, tostring(i), 'semibold');
            if (K.hit(z, 'tap', cx, y, cw, CHIP_H)) then
                local c = cmd:format(i);
                K.haptic('medium'); G.cmd(c);
                if (E.flog) then pcall(E.flog, 'equip: ' .. c); end
            end
        end
    end
    E.chip_clip = E.chip_clip or {};
    E.chip_clip[sid] = { cx0, y, cw0, CHIP_H };
    return y + CHIP_H + 4;
end

-- (round 15) one slot's cell (the Equipment drawer's and the Status page's, the same component): the worn item's
-- picture, or for an empty slot its faint glyph (a sword, a ring, a helm...) and its short name under
function E.draw_cell(dl, slot, x, y, c, pressed, sel)
    local okw, worn = pcall(G.worn, slot);
    worn = okw and worn or nil;
    K.rect(dl, x, y, c, c, pressed and C.fill2 or K.fade(C.label, 14.5 / 255), 8);   -- (r17f panels: a token, the label at 14/255)
    if (sel) then K.stroke(dl, x, y, c, c, C.tint, 8, 2); end
    local icon = worn and G.item_icon(worn.id) or nil;
    if (icon) then
        local q = math.floor(c * 0.72);
        K.image(dl, icon, x + (c - q) * 0.5, y + (c - q) * 0.5, q, q);
    elseif (worn) then
        K.text_c(dl, x, K.vc(y, c, 13), c, 13, C.label, (function (c) return (c[1] or '?') .. (c[2] or '') end)(require('xi_text').chars(worn.name or '?')), 'bold');
    else
        K.glyph(dl, GLYPH[slot], x + c * 0.5, y + c * 0.42, c * 0.5, K.fade(C.label3, 0.7), 1.4);
        if (c >= 40) then K.text_c(dl, x, y + c - 14, c, 10, C.label3, SHORT[slot], 'semibold'); end   -- (polish: 10 pt, the full tertiary)
    end
end

local function draw_grid(ctx, dl, x0, y0, w, h)
    local c = cell(w);
    local gx = x0 + math.floor((w - (4 * c + 3 * GAP)) * 0.5);
    local gh = 6 + 4 * (c + GAP);
    local z = K.zone('##fu_equip', x0, y0, w, gh);
    for i, slot in ipairs(GRID) do
        local col, row = (i - 1) % 4, math.floor((i - 1) / 4);
        local x, y = gx + col * (c + GAP), y0 + 6 + row * (c + GAP);
        E.draw_cell(dl, slot, x, y, c, K.hit(z, 'press', x, y, c, c), E.sel == slot);
        if (E.sel == slot) then E.sel_rect = { x, y, c, c }; end
        if (K.hit(z, 'tap', x, y, c, c)) then E.sel = (E.sel == slot) and nil or slot; E.sel_rect = { x, y, c, c }; K.scroll_reset('fu_equip_stats'); K.haptic('light'); end
    end
    local y = y0 + gh + 4;
    -- the slot's bubble: a small tail up to its cell, the item, Change and Remove
    if (E.sel ~= nil and not E.outside) then
        local slot = E.sel;
        local worn = G.worn(slot);
        local bh = bubble_h(w, worn);
        local bx, bw = x0 + 4, w - 8;
        local i0 = 0; for i, s2 in ipairs(GRID) do if (s2 == slot) then i0 = i; end end
        local tx = gx + ((i0 - 1) % 4) * (c + GAP) + c * 0.5;
        K.rect(dl, bx, y + 4, bw, bh - 8, C.elevated, 12);
        dl:AddTriangleFilled({ tx - 7, y + 5 }, { tx + 7, y + 5 }, { tx, y - 2 }, C.elevated);
        local ty = y + 12;
        K.text(dl, bx + 10, ty, 14, worn and C.label or C.label2, K.fit(worn and worn.name or ('Nothing on ' .. LABEL[slot]), 14, bw - 20, 'semibold'), 'semibold');
        ty = ty + 18;
        local meta = LABEL[slot];
        if (worn and worn.it) then
            local lv = tonumber(worn.it.Level) or 0;
            if (lv > 0) then meta = meta .. '  ·  Lv ' .. lv; end
            for _, b in ipairs(G.BAGS or {}) do if (b.id == worn.bag) then meta = meta .. '  ·  ' .. b.name; end end
        end
        K.text(dl, bx + 10, ty, 11, C.label2, meta);
        ty = ty + 15;
        for _, l in ipairs(bubble_lines(w, worn)) do K.text(dl, bx + 10, ty, 11, C.label, l); ty = ty + 14; end
        ty = ty + 6;
        local zb = K.zone('##fu_equip_bubble', bx, ty, bw, 30);
        local btns = slot_buttons(worn);
        local half = (bw - 20 - 10 * (#btns - 1)) / #btns;
        for k, lbl in ipairs(btns) do
            local px = bx + 10 + (k - 1) * (half + 10);
            K.rect(dl, px, ty, half, 28, (lbl ~= 'Remove') and K.fade(C.tint, 0.9) or C.fill, 14);
            K.text_c(dl, px, K.vc(ty, 28, 13), half, 13, (lbl == 'Remove') and C.red or C.label, lbl, 'semibold');
            if (K.hit(zb, 'tap', px, ty, half, 30)) then
                if (slot_press(k, lbl, slot, worn) == 'change') then E.slot = slot; K.scroll_reset('fu_equip_pick'); end
            end
        end
        y = y + bh;
    end
    -- the game's sets
    E.chip_rects = {};
    local zs = K.zone('##fu_equip_sets', x0, y, w, CHIP_H);
    y = chips(dl, zs, 'fu_equip_sets', x0 + 6, y, w - 12, 'Set', 20, '/equipset %d');
    local zl = K.zone('##fu_equip_ls', x0, y, w, CHIP_H);
    y = chips(dl, zl, 'fu_equip_ls', x0 + 6, y, w - 12, 'Look', 20, '/lockstyleset %d');
    -- (Gear Builder) what is worn, saved as a new set there; its page opens on the set
    local gb = ctx and ctx.pages and ctx.pages['Gear Builder'];
    if (gb and gb.save_worn) then
        local zg = K.zone('##fu_equip_gb', x0, y, w, CHIP_H);
        if (K.button(dl, zg, x0 + 6, y, w - 12, CHIP_H, 'Save as a Gear Builder set', 'plain', 13)) then
            K.haptic('light');
            gb.save_worn(nil);
            local okf, Fl = pcall(require, 'xi_ui_float');
            if (okf and Fl and Fl.open) then Fl.open('Gear Builder', ctx); end
        end
    end
end

-- (r17o, Onzozo: "Need to know the equipment stats and need to be able to compare equipment") each row the item's first
-- stat line under its name (the game's own description, xi_item_info); what the job or level cannot wear listed after,
-- marked and why; the (i) at a row's end or a long press: the compare card, the item's whole text beside what is worn
-- in the slot now and what changes (xi_ui_compare), Equip there the same /equip as a tap on the row
E.card = nil;      -- { slot, a, b, gear } the compare card up in the picker
E.ROW_H = 50;
E.INFO_W = 40;     -- the (i) at a row's end: its finger width
local function me() if (Cmp) then return Cmp.me(); end return 0, 0; end
local function equip_now(slot, g)
    local cmd = ('/equip %s "%s"'):format(G.SLOT_NAMES[slot + 1], g.name);
    K.haptic('medium');
    G.cmd(cmd);
    if (E.flog) then pcall(E.flog, 'equip: ' .. cmd); end
    E.slot, E.card = nil, nil;
end
E.equip_now = equip_now;
function E.open_card(slot, g, worn)
    if (Cmp == nil) then return; end
    local a = Cmp.entry(g.id, g.it or G.item(g.id), Cmp.extra_at(g.bag, g.idx),
        { name = g.name, where = LABEL[slot] .. '  \194\183  ' .. (g.bag_name or ''), gear = g });
    local b = worn and Cmp.entry(worn.id, worn.it, Cmp.extra_at(worn.bag, worn.slot), { name = worn.name }) or nil;
    E.card = { slot = slot, a = a, b = b, gear = g };
    K.scroll_reset('fu_cmp');
    K.haptic('light');
end
-- a row's two lines: the name and its level / bag, the first stat line (or why it cannot be worn); the (i) at its end
local function row_draw(dl, tx, cy, tw, rh, row)
    local C, T = K.C, K.T;
    local g = row.gear;
    local ibx = tx + tw - E.INFO_W;
    row._ibx = ibx;
    K.glyph(dl, 'info', ibx + E.INFO_W * 0.5, cy + rh * 0.5, 20, C.tint, 1.6);
    local w1 = ibx - tx - 6;
    local meta = ((g.level or 0) > 0 and ('Lv.' .. g.level .. '  \194\183  ') or '') .. (g.bag_name or '');
    local mw = math.min(K.tw(meta, T.caption) + 8, w1 * 0.45);
    local l2, col = row.stat, C.label2;
    if (g.can == false) then l2, col = "Can't wear: " .. tostring(row.why or ''), C.orange; end
    local two = l2 ~= nil and l2 ~= '';
    local ty = two and (cy + 7) or K.vc(cy, rh, T.body);   -- (no stat line: the name centred)
    K.text(dl, tx, ty, T.body, g.can == false and C.label2 or C.label, K.fit(g.name, T.body, w1 - mw));
    K.text_r(dl, tx + w1, ty + (T.body - T.caption), T.caption, C.label2, K.fit(meta, T.caption, mw - 8));
    if (two) then K.text(dl, tx, ty + T.body + 4, T.footnote, col, K.fit(l2, T.footnote, w1)); end
end

local function pick_rows(slot)
    local list, worn = G.gear_for(slot, true);
    local job, lvl = me();
    local ok_rows, no_rows = {}, {};
    for _, g in ipairs(list) do
        local icon = G.item_icon(g.id);
        local r = { key = g.name, title = g.name, h = E.ROW_H, check = g.worn, icon = icon and { image = icon } or 'shield',
            icon_bg = (icon == nil) and K.C.fill or nil, gear = g, draw = row_draw };
        local it = g.it or G.item(g.id);
        r.stat = Info and Info.summary(it, 80) or nil;
        if (g.can == false) then
            local why; if (Info) then local _; _, why = Info.wear(it, job, lvl); end
            r.why = why or 'Not for this job or level';
            no_rows[#no_rows + 1] = r;
        else
            ok_rows[#ok_rows + 1] = r;
        end
    end
    return ok_rows, no_rows, worn;
end

local function draw_pick(ctx, dl, x0, y0, w, h)
    local slot = E.slot;
    local zn = K.zone('##fu_equip_nav', x0, y0, w, 44);
    if (E.card and Cmp) then
        local c = E.card;
        if (K.nav(dl, zn, x0 + 4, y0, w - 8, 44, 'Compare', LABEL[slot])) then E.card = nil; return; end
        local g = c.gear;
        local why, off;
        if (g.can == false) then
            local job, lvl = me();
            local wh; if (Info) then local _; _, wh = Info.wear(c.a.it, job, lvl); end
            why = "Can't wear: " .. tostring(wh or 'not for this job or level');
        elseif (g.worn) then off = true; end
        local res = Cmp.draw(dl, x0, y0 + 44, w, h - 44, c.a, c.b, { why = why, equip_off = off, equip = g.worn and 'Worn' or 'Equip' });
        if (res == 'equip' and g.can ~= false and not g.worn) then equip_now(slot, g);
        elseif (res == 'close') then E.card = nil; end
        return;
    end
    if (K.nav(dl, zn, x0 + 4, y0, w - 8, 44, LABEL[slot], 'Gear')) then E.slot = nil; return; end
    local rows, no_rows, worn = pick_rows(slot);
    if (#rows == 0) then rows[1] = { title = 'Nothing in your bags fits here', title_col = C.label2 }; end
    local z = K.zone('##fu_equip_pick', x0, y0 + 44, w, h - 44);
    if (z.swipe == 'right') then E.slot = nil; return; end
    local footer = worn and ('Worn: ' .. (worn.name or '?')) or 'Nothing worn here';
    local secs = { { rows = rows, footer = footer } };
    if (#no_rows > 0) then secs[2] = { header = "Can't wear now", rows = no_rows }; end
    local r = K.list(dl, z, K.scroll('fu_equip_pick'), x0, y0 + 44, w, h - 44, secs, { top = -6 });   -- (r17f: the first row clear of the title bar)
    -- a long press on a row: its card
    for _, sec in ipairs(secs) do
        for _, row in ipairs(sec.rows) do
            if (row.gear and row._y and row._y >= y0 + 44 and row._y + E.ROW_H <= y0 + h and K.long(z, x0, row._y, w, E.ROW_H)) then
                E.open_card(slot, row.gear, worn); return;
            end
        end
    end
    if (r and r.gear) then
        -- the (i), or a row of what cannot be worn: the card; else the game's own /equip, as before
        if ((r._ibx and z.tap and z.tap[1] >= r._ibx - 4) or r.gear.can == false) then E.open_card(slot, r.gear, worn);
        elseif (not r.gear.worn) then equip_now(slot, r.gear); end
    end
end

-- (round 15) Onzozo's audit: the slot bubble as a compact popover outside the slim drawer (xi_ui_float draws it after
-- the drawer, at its side or under it): the item's name, its slot, level and bag, its stats a group a line or two
-- to a line (scrolling when long), Change and Remove
E.outside = false;
E.BUBBLE_W = 272;
local function pop_parts(w)
    local slot = E.sel;
    local worn = slot and G.worn(slot) or nil;
    local rows = worn and stat_rows(E.groups(item_text(worn.it)), w - 20) or {};
    return slot, worn, rows;
end
function E.bubble_h(w, maxh)
    if (E.sel == nil) then return 0; end
    local _, _, rows = pop_parts(w);
    local h = 8 + 18 + 14 + 4 + #rows * 16 + 6 + 30 + 8;
    return math.min(h, maxh or h);
end
function E.draw_bubble(ctx, dl, x, y, w, h, tail)
    E.bubble_last = { x, y, w, h, tail = tail };   -- (r17f panels: where it was drawn, for run.lua's placement check)
    local slot, worn, rows = pop_parts(w);
    if (slot == nil) then return; end
    K.surface(dl, x, y, w, h, 14, 246, 2);
    -- (r17f panels) the tail in the bubble's own colour: Dark glass the surface as before, the other themes their glass
    local okT, Th = pcall(require, 'xi_ui_theme');
    local themed = okT and type(Th) == 'table' and Th.name and Th.name ~= 'dark' and Th.tok;
    local tcol = themed and Th.tok.glass_strong or K.fade(C.surface, 246.5 / 255);
    if (tail) then   -- the tail toward its cell: { side, at } ('right' edge or 'top' edge)
        if (tail[1] == 'right') then dl:AddTriangleFilled({ x + w - 1, tail[2] - 7 }, { x + w + 7, tail[2] }, { x + w - 1, tail[2] + 7 }, tcol);
        else dl:AddTriangleFilled({ tail[2] - 7, y + 1 }, { tail[2], y - 7 }, { tail[2] + 7, y + 1 }, tcol); end
    end
    local zb = K.zone('##fu_equip_bubble', x, y, w, h);
    local ty = y + 8;
    K.text(dl, x + 10, ty, 14, worn and C.label or C.label2, K.fit(worn and worn.name or ('Nothing on ' .. LABEL[slot]), 14, w - 20, 'semibold'), 'semibold');
    ty = ty + 18;
    local meta = LABEL[slot];
    if (worn and worn.it) then
        local lv = tonumber(worn.it.Level) or 0;
        if (lv > 0) then meta = meta .. '  ·  Lv ' .. lv; end
        for _, b in ipairs(G.BAGS or {}) do if (b.id == worn.bag) then meta = meta .. '  ·  ' .. b.name; end end
    end
    K.text(dl, x + 10, ty, 11, C.label2, K.fit(meta, 11, w - 20));
    ty = ty + 18;
    local foot = y + h - 8 - 30;
    local sh = foot - 6 - ty;
    if (#rows > 0 and sh > 8) then
        local s = K.scroll('fu_equip_stats');
        local off = K.scroll_apply(s, zb, 'y', #rows * 16 - sh);
        K.clip(dl, x + 4, ty, w - 8, sh);
        local half = (w - 20) * 0.5;
        for i, r in ipairs(rows) do
            local ry = ty + (i - 1) * 16 - off;
            if (ry + 16 > ty and ry < ty + sh) then
                K.text(dl, x + 10, ry, 12, C.label, r[1]);
                if (r[2]) then K.text(dl, x + 10 + half + 4, ry, 12, C.label, r[2]); end
            end
        end
        K.unclip(dl);
        if (off < #rows * 16 - sh - 1) then K.edge_fade(dl, x + 4, ty + sh - 12, w - 8, 12, 'bottom'); end
    end
    local btns = slot_buttons(worn);
    local half = (w - 20 - 10 * (#btns - 1)) / #btns;
    for k, lbl in ipairs(btns) do
        local px = x + 10 + (k - 1) * (half + 10);
        local pr = K.hit(zb, 'press', px, foot - 6, half, 40);
        K.rect(dl, px, foot, half, 28, (lbl ~= 'Remove') and K.fade(C.tint, pr and 0.7 or 0.9) or (pr and C.fill2 or C.fill), 14);
        K.text_c(dl, px, K.vc(foot, 28, 13), half, 13, (lbl == 'Remove') and C.red or C.label, lbl, 'semibold');
        if (K.hit(zb, 'tap', px, foot - 6, half, 40)) then   -- (40 pt through slop, not padding)
            if (slot_press(k, lbl, slot, worn) == 'change') then E.slot = slot; E.sel = nil; K.scroll_reset('fu_equip_pick'); end
        end
    end
end
-- the slim drawer's size (round 15: Onzozo, "hug the content, about 4 cells"): the grid and the two set rows
function E.slim_w() return 4 * 54 + 3 * GAP + 2 * 8 + 8; end
function E.slim_h()
    local gb = package.loaded['xi_ui_gearbuilder'];   -- (Gear Builder) its Save as set row
    return 6 + 4 * (54 + GAP) + 4 + ((type(gb) == 'table' and gb.save_worn) and 3 or 2) * (CHIP_H + 4) + 6;
end

E.sel_reset = function () E.sel = nil; E.card = nil; end
function E.draw(ctx, w, h)
    local dl = imgui.GetWindowDrawList();
    local x0, y0 = K.v2(imgui.GetCursorScreenPos());
    if (E.slot ~= nil) then draw_pick(ctx, dl, x0, y0, w, h); else draw_grid(ctx, dl, x0, y0, w, h); end
end

return E;
