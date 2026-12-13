-- xi_pg_tray.lua (the base): the tray editor, a page in the one frame (xi_ui_page). Onzozo: "2 panes, like one is the top
-- and then you drag them down ... the iOS jiggle makes sense if you're doing the drag, but not when it's just a plus
-- or minus. If you're editing, it should default pop up the names on the bottom ... if you remove everything, they all
-- come back. We should be able to have that be empty."
--   Top pane: the tray, 3 rows of 8 places, gaps allowed (xi_ui_dock D.layout / tray_put / tray_remove).
--   Bottom pane: every action, a section at a time (chips), pages across (a swipe sideways, or the arrows).
--   A drag: from the list onto a place puts it there; within the tray moves it (the two swap); off the tray takes it
--   out. The icons jiggle only while a drag is on. A tap: on a listed action adds it at the first free place (its
--   plus), on a tray action takes it out (its minus). Names always show here.
--   The frame's actions: Suggested (the job's starter set back) and Clear (an empty tray, which stays empty).
-- (fullui-tray, Onzozo r17h: "multiple pages I make and swipe between, page 2 = heals ... any action: spell, ability, WS,
-- item, macro / command line") Along the top: your pages as chips (a tap: that page; "+": a new one); a tap on the page
-- you are on shows its tools (Rename, move left / right, Delete: asked twice). The list below has two more sections:
-- Items (what you carry that can be used, and gear used while worn) and Commands ("New command" types a line or a
-- macro: '/ja "Provoke" <t>; /wait 1; /ma "Flash" <t>'; the game's everyday ones). The model: xi_pages.
local K = require('xi_ui_ios');
local G = require('xi_ui_game');
local okD, D = pcall(require, 'xi_ui_dock');
if (not okD) then D = nil; end

local T = { sec = 1, page = 1, drag = nil, tools = false, del_at = nil };
local P = require('xi_pages');
local okF, Find = pcall(require, 'xi_ui_find');
if (not okF or type(Find) ~= 'table') then Find = nil; end
local C = K.C;
local LABEL = 22;   -- (1211d polish) the name under an icon: two lines, never cut

local function geo(w)
    local cw = math.floor(math.min(46, (w - 16) / D.COLS));
    return cw, cw + LABEL, math.floor(cw * 0.39);   -- the cell's width, its height (the name under it), the icon's radius
end
-- the list's sections: every action by kind, then Items and Commands (your pages are the tray itself, not listed)
local function items_section()
    local out, seen = {}, {};
    local G_ = G;
    if (G_.bag_items == nil) then return out; end
    local bags = { 0 };
    for b in pairs(G_.EQUIP_BAGS or {}) do if (b ~= 0) then bags[#bags + 1] = b; end end   -- (1211d polish: G.EQUIP_BAGS is a set, bag id -> true; ipairs read none of the wardrobes)
    table.sort(bags);
    for _, b in ipairs(bags) do
        local ok, l = pcall(G_.bag_items, b);
        for _, e in ipairs(ok and l or {}) do
            if (not seen[e.name] and G_.use_command(e)) then seen[e.name] = true; out[#out + 1] = { k = 'item', name = e.name, id = e.id }; end
        end
    end
    table.sort(out, function (a, b) return a.name < b.name; end);
    return out;
end
local function commands_section(ctx)
    local out = { { k = 'cmd', name = 'New command', new = true } };
    local seen = {};
    local okb, book = pcall(D.book, ctx);
    for _, row in ipairs(okb and P.all_slots(book) or {}) do
        local f = row[1];
        if (f.k == 'cmd' and not seen[f.name]) then seen[f.name] = true; out[#out + 1] = { k = 'cmd', name = f.name, line = f.line }; end
    end
    -- (curate 2) the trust sets as tray commands: summon each saved set, save the party's trusts out as a new one
    do
        local okT, Tr = pcall(require, 'xi_ui_trusts');
        local okd, d = false, nil;
        if (okT and type(Tr) == 'table' and Tr.data) then okd, d = pcall(Tr.data); end
        for _, st in ipairs((okd and type(d) == 'table' and d.sets) or {}) do
            local nm = 'Summon ' .. tostring(st.name);
            if (not seen[nm]) then seen[nm] = true; out[#out + 1] = { k = 'cmd', name = nm, line = '/fullui trustset ' .. tostring(st.name) }; end
        end
        if (okT and not seen['Save trust set']) then seen['Save trust set'] = true; out[#out + 1] = { k = 'cmd', name = 'Save trust set', line = '/trusts save' }; end
    end
    for _, c in ipairs(Find and Find.COMMANDS or {}) do
        if (not seen[c[1]]) then seen[c[1]] = true; out[#out + 1] = { k = 'cmd', name = c[1], line = c[2] }; end
    end
    return out;
end
local function sections(ctx)
    local out = {};
    local ok, secs = pcall(D.board_sections, ctx);
    for _, s in ipairs(ok and secs or {}) do if (not s.page and #s.items > 0 and s.name ~= 'Utility') then out[#out + 1] = s; end end
    local its = items_section();
    if (#its > 0) then out[#out + 1] = { name = 'Items', items = its }; end
    -- (Gear Builder tiles) the job's gear toggles and modes (its rules file's words through /lac fwd): a tile shows its state
    -- (12-11l) every job: the builder's while it runs the job, else the profile's own modes or the band's GEAR words.
    do
        local okg, GB = pcall(require, 'xi_gb');
        local me = ctx.party and ctx.party[1];
        if (okg and type(GB) == 'table' and me and me.job and me.job ~= '') then
            if (GB.dir == nil and me.name and me.sid and me.sid ~= 0) then GB.locate(me.name, me.sid); end
            local oks, l = pcall(GB.gear_slots, me.job);
            if (GB.dir and oks and #l > 0) then out[#out + 1] = { name = 'Gear modes', items = l }; end   -- (12-11l: the builder's, else the job profile's or band's)
        end
    end
    out[#out + 1] = { name = 'Commands', items = commands_section(ctx) };
    return out;
end
T.sections = sections;   -- (the previews read it)

-- the typed fields (xi_ui_compose 'pagename' / 'slotcmd'): a page's new name, a command slot's line
function T.named(ctx, text)
    if (D == nil) then return; end
    local book = D.book(ctx);
    local i = T.renaming or book.cur;
    T.renaming = nil;
    D.page_rename(ctx, i, text);
end
function T.command_typed(ctx, text)
    if (D == nil) then return; end
    local slot, why = P.cmd_slot(text);
    if (not slot) then T.note = { text = why, till = G.now() + 3 }; K.haptic('warning'); return; end
    local lay = D.layout(ctx);
    if (not lay.own) then for p, c in pairs(lay.cells) do D.tray_put(ctx, c, p); end end
    if (D.tray_put(ctx, slot, nil)) then T.note = { text = 'Added ' .. slot.name, till = G.now() + 2 }; end
end
local function ask(ctx, kind)
    if (ctx.compose) then ctx.compose('/fullui ' .. kind .. ' '); end
end

function T.spec(ctx)
    return { title = 'Edit tray', back = 'Menu', want_h = T.want_h(ctx, ctx.page_w or 320),
        actions = { { key = 'reset', label = 'Suggested', style = 'gray' }, { key = 'clear', label = 'Clear', style = 'red_plain' } } };
end
T.TOP = 76;   -- the pages' chips (40) and the row under them (the tray's label, or the page's tools: 36)
function T.want_h(ctx, w)
    local _, ch = geo(w);
    return T.TOP + D.ROWS * ch + 14 + 44 + 4 * ch + 30;
end

local function badge(dl, cx, cy, r, plus)
    local bx, by = cx - r * 0.72, cy - r * 0.72;
    K.circle(dl, bx, by, 7, plus and C.green or C.red);
    dl:AddLine({ bx - 3.5, by }, { bx + 3.5, by }, C.on_color or C.label, 1.6);
    if (plus) then dl:AddLine({ bx, by - 3.5 }, { bx, by + 3.5 }, C.on_color or C.label, 1.6); end
end

function T.draw(ctx, dl, pg)
    if (D == nil) then K.empty(dl, pg.x, pg.y, pg.w, pg.h, 'dots_grid', 'The tray is not here', nil); return; end
    local x, y, w, h = pg.x, pg.y, pg.w, pg.h;
    local cw, ch, r = geo(w);
    local gx = x + math.floor((w - D.COLS * cw) * 0.5);
    local now = G.now();
    local lay = D.layout(ctx);
    local book = D.book(ctx);
    if (not lay.own) then   -- what the tray shows now (the job's suggested set), placed in order, not yet the player's
        local ok, secs = pcall(D.board_sections, ctx);
        local cs = ok and D.cur_section(ctx, secs) or nil;
        for i, it in ipairs(cs and cs.items or {}) do if (i <= D.COLS * D.ROWS) then lay.cells[i] = it; end end
    end
    -- the pages' chips (their zone first: the first made takes the finger)
    do
        local items_p = {};
        for i, pg in ipairs(book.pages) do items_p[i] = { label = pg.name }; end
        items_p[#items_p + 1] = { label = '+ Page' };
        local zp = K.zone('##pgt_pages_chips', x, y, w, 40);
        local t = K.chips(dl, zp, K.scroll('pgt_pages_chips'), x + 8, y + 4, w - 16, 32, items_p, book.cur);
        if (t == #items_p) then
            if (D.page_add(ctx)) then T.tools = false; K.haptic('success'); end
        elseif (t == book.cur) then T.tools = not T.tools; T.del_at = nil;
        elseif (t) then D.page_go(ctx, t); T.tools = false; T.del_at = nil; end
    end
    local ty = y + T.TOP;
    if (T.tools) then   -- the page's tools
        local zt0 = K.zone('##pgt_tools', x, y + 40, w, 32);   -- (r17j: its buttons' 30, clear of the tray's zone 4 over the tray)
        local bw = math.floor((w - 16 - 3 * 6) / 4);
        local bx, by = x + 8, y + 42;
        local n = #book.pages;
        if (K.button(dl, zt0, bx, by, bw, 30, 'Rename', 'gray', 13)) then T.renaming = book.cur; ask(ctx, 'pagename'); end
        if (K.button(dl, zt0, bx + (bw + 6), by, bw, 30, 'Move left', (book.cur > 1) and 'gray' or 'plain', 13) and book.cur > 1) then D.page_move(ctx, book.cur, book.cur - 1); end
        if (K.button(dl, zt0, bx + 2 * (bw + 6), by, bw, 30, 'Move right', (book.cur < n) and 'gray' or 'plain', 13) and book.cur < n) then D.page_move(ctx, book.cur, book.cur + 1); end
        local sure = T.del_at and G.now() - T.del_at < 3;
        if (K.button(dl, zt0, bx + 3 * (bw + 6), by, bw, 30, sure and 'Delete?' or 'Delete', sure and 'red' or 'red_plain', 13)) then
            if (n <= 1) then T.note = { text = 'The last page stays', till = G.now() + 2 }; K.haptic('warning');
            elseif (sure) then D.page_remove(ctx, book.cur); T.del_at = nil; T.tools = false; K.haptic('warning');
            else T.del_at = G.now(); end
        end
    end
    -- a short page (the keyboard up): the tray's rows that fit, the list only with room for a row
    local ROWS = math.max(1, math.min(D.ROWS, math.floor((h - T.TOP - 4) / ch)));
    local py = ty + ROWS * ch + 14;
    local room = (py + 44 + ch) <= (y + h);
    local secs = sections(ctx);
    if (T.sec > #secs) then T.sec = 1; end
    local items_c = {};
    for i, s in ipairs(secs) do items_c[i] = { label = s.name }; end
    if (#secs > 0 and room) then
        local zc = K.zone('##pgt_secs', x, py, w, 40);
        local t = K.chips(dl, zc, K.scroll('pgt_secs'), x + 8, py + 4, w - 16, 32, items_c, T.sec);
        if (t) then T.sec = t; T.page = 1; end
    end
    local ly = py + 44;
    local rows_fit = math.max(1, math.floor((y + h - 30 - ly) / ch));
    local per = rows_fit * D.COLS;
    local list = secs[T.sec] and secs[T.sec].items or {};
    local pages = math.max(1, math.ceil(#list / per));
    if (T.page > pages) then T.page = pages; end
    -- the pages' arrows (their zone before the page's too)
    if (pages > 1 and room) then
        local zy = y + h - 30;
        local zp = K.zone('##pgt_pages', x, zy, w, 30);
        K.text_c(dl, x, K.vc(zy, 30, 12), w, 12, C.label2, T.page .. ' of ' .. pages);
        K.glyph(dl, 'chevron_l', x + w * 0.5 - 44, zy + 15, 16, (T.page > 1) and C.tint or C.label3, 2);
        K.glyph(dl, 'chevron_r', x + w * 0.5 + 44, zy + 15, 16, (T.page < pages) and C.tint or C.label3, 2);
        if (K.hit(zp, 'tap', x, zy, w * 0.5, 30) and T.page > 1) then T.page = T.page - 1; end
        if (K.hit(zp, 'tap', x + w * 0.5, zy, w * 0.5, 30) and T.page < pages) then T.page = T.page + 1; end
    end

        -- a zone a pane (the chips between them have their own): the one a finger went down in keeps it across the other
    local zt = K.zone('##pgt_tray', x, ty - 4, w, math.min(ROWS * ch + 8, y + h - ty + 4));
    local zl = room and K.zone('##pgt_list', x, ly, w, (y + h - (pages > 1 and 30 or 0)) - ly) or { inert = true };
    local z = (zl.active or zl.released or zl.tap or zl.swipe) and zl or zt;
    local function tray_at(px, py_)
        if (px < gx or px >= gx + D.COLS * cw or py_ < ty or py_ >= ty + ROWS * ch) then return nil; end
        return math.floor((py_ - ty) / ch) * D.COLS + math.floor((px - gx) / cw) + 1;
    end
    local function list_at(px, py_)
        if (px < gx or px >= gx + D.COLS * cw or py_ < ly or py_ >= ly + rows_fit * ch) then return nil; end
        local i = (T.page - 1) * per + math.floor((py_ - ly) / ch) * D.COLS + math.floor((px - gx) / cw) + 1;
        return list[i];
    end
    -- a drag starts where the finger went down: a tray action, or a listed one moved up or down (sideways: the pages)
    local g = z.gest;
    if (z.active and z.moved and T.drag == nil and g) then
        local p = tray_at(g.sx, g.sy);
        if (p and lay.cells[p]) then T.drag = { it = lay.cells[p], from = p };
        elseif (z.axis == 'y') then local it = list_at(g.sx, g.sy); if (it and not it.new) then T.drag = { it = it }; end end
        if (T.drag) then K.haptic('light'); end
    end
    if (z.active and T.drag and g) then T.drag.x, T.drag.y = g.sx + (z.tx or 0), g.sy + (z.ty or 0); end
    local over = T.drag and T.drag.x and tray_at(T.drag.x, T.drag.y) or nil;
    if (z.released and T.drag) then
        local d = T.drag; T.drag = nil;
        if (over) then D.tray_put(ctx, d.it, over);
        elseif (d.from) then if (not lay.own) then D.tray_put(ctx, d.it, d.from); end D.tray_remove(ctx, d.from); end
        return;
    elseif (not z.active and T.drag) then T.drag = nil; end
    if (z.swipe == 'left' and T.page < pages) then T.page = T.page + 1; elseif (z.swipe == 'right' and T.page > 1) then T.page = T.page - 1; end

    -- the top pane: the tray's places
    if (not T.tools) then
        local note = T.note and G.now() < T.note.till and T.note.text or nil;
        K.text(dl, x + 12, y + 52, 12, C.label2, K.fit(book.pages[book.cur].name:upper(), 12, w * 0.5, 'semibold'), 'semibold');
        K.text_r(dl, x + w - 12, y + 52, 12, note and C.orange or C.label3, note or (T.drag and 'Drop on a place' or 'Drag to place'));
    end
    K.rect(dl, gx - 4, ty - 4, D.COLS * cw + 8, ROWS * ch + 8, C.fill, 12);
    for p = 1, D.COLS * ROWS do
        local col, row = (p - 1) % D.COLS, math.floor((p - 1) / D.COLS);
        local cx, cy = gx + (col + 0.5) * cw, ty + row * ch + cw * 0.5;
        local it = lay.cells[p];
        local lifted = T.drag and T.drag.from == p;
        if (over == p) then K.circle(dl, cx, cy, r + 4, K.fade(C.tint, 0.35)); K.circle(dl, cx, cy, r + 4, C.tint, false, 1.5);
        elseif (not it or lifted) then K.circle(dl, cx, cy, r, C.sep, false, 1); end
        if (it and not lifted) then
            local jx, jy = 0, 0;
            if (T.drag) then jx, jy = math.sin(now * 18 + p * 1.7) * 1.2, math.cos(now * 15 + p) * 0.8; end   -- (the jiggle: only while a drag is on)
            D.icon(ctx, dl, it, cx + jx, cy + jy, r, cw, K.hit(zt, 'press', cx - cw * 0.5, ty + row * ch, cw, ch), p, 2);
            if (not T.drag) then badge(dl, cx, cy, r, false); end
            if (K.hit(zt, 'tap', cx - cw * 0.5, ty + row * ch, cw, ch)) then
                if (not lay.own) then D.tray_put(ctx, it, p); end   -- (the suggested set becomes the player's as it stands)
                D.tray_remove(ctx, p);
            end
        end
    end
    -- the bottom pane: the section's actions, a page of them
    if (not room) then list = {}; elseif (#secs == 0) then K.empty(dl, x, ly, w, y + h - ly, 'bolt', 'No actions yet', 'Your job\'s abilities and spells show here'); end
    for i = (T.page - 1) * per + 1, math.min(#list, T.page * per) do
        local it = list[i];
        local n = i - (T.page - 1) * per;
        local col, row = (n - 1) % D.COLS, math.floor((n - 1) / D.COLS);
        local cx, cy = gx + (col + 0.5) * cw, ly + row * ch + cw * 0.5;
        local has = false;
        for _, c in pairs(lay.cells) do if (c.k == it.k and c.name == it.name) then has = true; end end
        if (it.new) then   -- "New command": types a line (a macro) for a slot
            local dn = K.hit(zl, 'press', cx - cw * 0.5, ly + row * ch, cw, ch);
            K.circle(dl, cx, cy, r, dn and C.fill or C.fill_b);
            K.glyph(dl, 'plus', cx, cy, r * 1.1, C.tint, 2);
            K.text_c(dl, cx - cw * 0.5, cy + r + 3, cw, 9, C.tint, K.fit('New', 9, cw - 2, 'semibold'), 'semibold');
            if (K.hit(zl, 'tap', cx - cw * 0.5, ly + row * ch, cw, ch)) then ask(ctx, 'slotcmd'); end
            goto next_item;
        end
        D.icon(ctx, dl, it, cx, cy, r, cw, K.hit(zl, 'press', cx - cw * 0.5, ly + row * ch, cw, ch), i, 2);
        if (has) then K.circle(dl, cx, cy, r, K.alpha(C.shade, 110)); K.glyph(dl, 'check', cx, cy, r, C.label, 2);
        elseif (not T.drag) then badge(dl, cx, cy, r, true); end
        if (not has and K.hit(zl, 'tap', cx - cw * 0.5, ly + row * ch, cw, ch)) then
            if (not lay.own) then for p, c in pairs(lay.cells) do D.tray_put(ctx, c, p); end end
            D.tray_put(ctx, it, nil);
        end
        ::next_item::
    end
    -- the action in the finger
    if (T.drag and T.drag.x) then
        K.circle(dl, T.drag.x, T.drag.y - 8, r + 6, K.alpha(C.shade, 90));
        D.icon(ctx, dl, T.drag.it, T.drag.x, T.drag.y - 10, r + 3, cw, false, 1, false);
    end
end

function T.handle(ctx, pg)
    if (pg.action == 'clear' and D) then D.tray_clear(ctx); K.haptic('warning'); end
    if (pg.action == 'reset' and D) then D.tray_reset(ctx); K.haptic('light'); end
    if (pg.close) then T.drag = nil; T.tools = false; return 'close'; end
    if (pg.back) then T.drag = nil; T.tools = false; return 'menu'; end
    return nil;
end

return T;
