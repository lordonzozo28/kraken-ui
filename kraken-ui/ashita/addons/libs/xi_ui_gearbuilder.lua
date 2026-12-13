--[[ xi_ui_gearbuilder.lua (Gear Builder, phase 2): Full UI's page for LuAshitacast gear, on the phone with no computer.

Four tabs over one rules file (builder/<JOB>.rules.lua, xi_gb.lua reads, checks and writes it):
  Sets     tagged gear sets as cards (tag chips filter; each card its 16-slot strip and how many rules use it). A tap:
           the set editor: its tags (tap to add / remove), the 4 x 4 in the equipment screen's order (an augmented item
           shows its augment; a slot left out "keeps what's on"), a slot's picker (what the bags hold for that slot),
           Fill from what you wear, Equip now, Duplicate, Delete (only while no rule uses it), the rules that use it.
  Rules    the ordered list by moment, read top to bottom like a firewall: number, name, what it matches, its
           conditions, the sets it puts on, a group's colour bar, an on / off switch. A tap: the rule sheet (moments,
           conditions + add / remove, sets in order + add / move / remove, group, move up / down, delete, Try it).
  Flow     the same rules as a node editor: lanes top to bottom (a spell: Precast, Midcast, Aftercast; idle and fight;
           abilities and weapon skills), each rule a card with its sentence and condition chips, its sets as end
           cards, smooth curves port to port; drag to pan, - / + / Fit. A tap on a card opens its sheet.
  Try it   an action and a situation (moment, spell, toggles, weapons, day / weather, sub job, buffs, MP): the
           ENGINE's own answer (xi_gb runs GearBuilder.lua in a sandbox): what you'd wear, each slot coloured by
           the rule that put it on, the rules that fired in order and the ones that didn't, with why.
Every edit is checked by the engine's own check, saved at once with the old file kept (Undo in the bar), and the
engine reloads it when it is running. Save as set (the Equipment drawer): /lac fwd gbcapture has the engine write
what is worn with LuAshitacast's own augment strings; without it, the names (an augmented slot flagged).
Colours are theme tokens only (K.C). Never a packet; never a job profile written. --]]
local imgui = require('imgui');
local K = require('xi_ui_ios');
-- a tap target cut to its zone: a row half under a list's edge is hit only in the part inside the zone (its middle
-- must be where the finger reaches the zone, not under the drawer's edge)
local function cut_hit(kh, z, what, x, y, w, h)
    if (z ~= nil and z.y and z.h) then
        local y1 = math.min(y + h, z.y + z.h);
        local x1 = math.min(x + w, z.x + z.w);
        x, y = math.max(x, z.x), math.max(y, z.y);
        w, h = x1 - x, y1 - y;
        if (w < 1 or h < 1) then return false; end
    end
    return kh(z, what, x, y, w, h);
end
local function hit(z, what, x, y, w, h) return cut_hit(K.hit, z, what, x, y, w, h); end
-- K.chips the same way (a chip half past the row's end is hit in its seen part)
local function chips(...)
    local kh = K.hit;
    K.hit = function (z, what, x, y, w, h) return cut_hit(kh, z, what, x, y, w, h); end
    local ok, r = pcall(K.chips, ...);
    K.hit = kh;
    if (not ok) then error(r, 0); end
    return r;
end
local G = require('xi_ui_game');
local GB = require('xi_gb');

local P = { tab = 1, view = nil, tag = 1, flow = 1, zoom = nil };
P.GB = GB;
P.try = { moment = 2, spell = 1, toggles = {}, mode = nil, sky = 3, sub = 1, buffs = {}, low_mp = false };
P.msg = nil;          -- { text, t, kind } the bar's last word (saved, refused ...)
P.sim = nil;          -- (previews) { job =, dir =, engine = }
P.pending_capture = nil;   -- { at, job } Save as set waiting for the engine's worn.lua
P.confirm = nil;      -- { key, t } a destructive tap waiting for its second
local function flog(s) if (P.flog) then pcall(P.flog, s); end end

local TABS = { 'Sets', 'Rules', 'Flow', 'Try it' };
local SUBS = { 'RDM', 'NIN', 'SCH', 'WHM', 'DNC' };
local SKIES = { 'Day and weather', 'Day only', 'Neither' };
local FLOWS = {
    { 'Cast a spell', { { 'precast', 'Precast', 'you press cast' }, { 'midcast', 'Midcast', 'while it casts' }, { 'idle', 'Aftercast', 'when it lands' } } },
    { 'Idle and fight', { { 'idle', 'Idle', 'standing' }, { 'resting', 'Resting', 'when you /heal' }, { 'engaged', 'Engaged', 'weapons out' } } },
    { 'Abilities, WS', { { 'ability', 'Job abilities', 'you use one' }, { 'weaponskill', 'Weapon skills', 'you use one' } } },
};

local function C() return K.C; end
local function rule_cols() local c = K.C; return { c.orange, c.tint, c.pink, c.yellow, c.green, c.purple, c.teal, c.indigo }; end
local function lane_col(m)
    local c = K.C;
    return ({ precast = c.green, midcast = c.orange, idle = c.teal, resting = c.indigo, engaged = c.red, ability = c.yellow,
        weaponskill = c.purple })[m] or c.tint;
end

-------------------------------------------------------------------------------- the job, the folder, the data
local function job_now(ctx)
    if (P.sim) then return P.sim.job; end
    local ok, p = pcall(G.player);
    return ok and p and p.job ~= '' and p.job or nil;
end
local function locate(ctx)
    if (P.sim) then GB.dir, GB.engine_path = P.sim.dir, P.sim.engine; return true; end
    local me = ctx and ctx.party and ctx.party[1];
    if (me and me.name and me.sid and me.sid ~= 0) then
        if (GB.locate(me.name, me.sid)) then return true; end
    end
    return GB.dir ~= nil;
end
P.data = function (ctx)
    local job = job_now(ctx);
    if (job == nil or not locate(ctx)) then return nil, nil, 'no character yet'; end
    local t, err = GB.load(job);
    if (err == 'no file') then err = nil; end   -- (none yet: the empty state offers to start one)
    return t, job, err;
end

local function say(text, kind) P.msg = { text = text, t = K.now or os.clock(), kind = kind or 'ok' }; flog(text); end
local function save(t, job, why)
    local ok, err = GB.save(job, t, why);
    if (ok) then say('Saved: ' .. why .. '.', 'ok'); else say('Not saved: ' .. tostring(err), 'bad'); GB.load(job, true); end
    return ok;
end
-- a two-tap confirm for destructive taps (the second within 3 s)
local function armed(key)
    local now = K.now or os.clock();
    if (P.confirm and P.confirm.key == key and now - P.confirm.t < 3) then P.confirm = nil; return true; end
    P.confirm = { key = key, t = now };
    return false;
end
local function is_armed(key) return P.confirm and P.confirm.key == key and (K.now or os.clock()) - P.confirm.t < 3; end

-------------------------------------------------------------------------------- small drawing pieces
local function chip(dl, x, y, s, col, size, h, solid)
    size = size or 11;
    h = h or (size + 9);
    local w = K.tw(s, size, 'semibold') + 14;
    if (solid) then K.rect(dl, x, y, w, h, col, h * 0.5); K.text_c(dl, x, K.vc(y, h, size), w, size, K.on(col), s, 'semibold');
    else K.rect(dl, x, y, w, h, K.fade(col, 0.2), h * 0.5); K.text_c(dl, x, K.vc(y, h, size), w, size, col, s, 'semibold'); end
    return w;
end
local function chip_w(s, size) return K.tw(s, size or 11, 'semibold') + 14; end
-- chips in rows inside w; returns the height used (draw = false: measure only)
local function chip_rows(dl, x, y, w, items, size, h, draw)
    size, h = size or 11, h or 20;
    local cx, cy = 0, 0;
    for _, it in ipairs(items) do
        local cw = chip_w(it[1], size);
        if (cx > 0 and cx + cw > w) then cx, cy = 0, cy + h + 4; end
        if (draw ~= false) then chip(dl, x + cx, y + cy, it[1], it[2], size, h, it[3]); end
        cx = cx + cw + 4;
    end
    return (#items > 0) and (cy + h) or 0;
end
local function card(dl, x, y, w, h, r) K.rect(dl, x, y, w, h, K.C.grouped, r or 12); end
local function hair(dl, x1, y, x2) K.hairline(dl, x1, y, x2, K.C.sep); end
local function bez(x0, y0, dx0, dy0, x3, y3, dx3, dy3, k0, k3)
    local dist = math.sqrt((x3 - x0) ^ 2 + (y3 - y0) ^ 2);
    k0 = k0 or math.max(24, dist * 0.42);
    k3 = k3 or math.max(24, dist * 0.42);
    local x1, y1 = x0 + dx0 * k0, y0 + dy0 * k0;
    local x2, y2 = x3 - dx3 * k3, y3 - dy3 * k3;
    local pts = {};
    for i = 0, 24 do
        local t = i / 24;
        local a, b, c, d = (1 - t) ^ 3, 3 * (1 - t) ^ 2 * t, 3 * (1 - t) * t * t, t ^ 3;
        pts[#pts + 1] = { a * x0 + b * x1 + c * x2 + d * x3, a * y0 + b * y1 + c * y2 + d * y3 };
    end
    return pts;
end
local function curve(dl, pts, col, t)
    for i = 1, #pts - 1 do dl:AddLine({ pts[i][1], pts[i][2] }, { pts[i + 1][1], pts[i + 1][2] }, col, t or 2); end
end
local function port(dl, x, y, col, r) K.circle(dl, x, y, (r or 4.5) + 1.5, K.C.surface); K.circle(dl, x, y, r or 4.5, col); end

-------------------------------------------------------------------------------- the bar: job, state, Undo
local BAR = 34;
local function bar(dl, z, x, y, w, t, job, err)
    local c = K.C;
    local jw = chip(dl, x, y + 7, job or '-', c.orange, 12, 20, true);
    local line;
    if (P.msg and (K.now or os.clock()) - P.msg.t < 6) then line = { P.msg.text, P.msg.kind == 'bad' and c.red or c.green };
    elseif (err) then line = { 'File problem: ' .. GB.plain(err), c.red };
    elseif (P.mode == 'easy' and P.view == nil) then
        line = { 'Put the gear on, tap Save. One card per situation.', c.label2 };
    elseif (t) then
        line = { ('%d rules, %d sets.'):format(#t.rules, #GB.set_names(t)), c.label2 };   -- (r17n: what runs is the row under, from LuAshitacast's own lines)
    else line = { 'No rules file for ' .. tostring(job or 'this job') .. ' yet.', c.label2 }; end
    local right = x + w;
    if (t and GB.has_prev(job)) then
        local uw = K.tw('Undo save', 13, 'semibold') + 20;
        right = right - uw;
        if (K.button(dl, z, right, y + 3, uw, 28, 'Undo save', 'gray', 13)) then
            local ok, e = GB.revert(job);
            say(ok and 'Went back to the file before the last save.' or ('Undo: ' .. tostring(e)), ok and 'ok' or 'bad');
        end
        right = right - 6;
    end
    K.text(dl, x + jw + 8, K.vc(y, BAR, 12), 12, line[2], K.fit(line[1], 12, right - x - jw - 12));
end

-------------------------------------------------------------------------------- (r17n) what runs for this job, and the one button
-- From what LuAshitacast and the engine said (GB.live), never from the switch file alone. The button sends the line
-- for the player (/lac load GearBuilder, /lac load) through the command queue, as if typed; nothing to type.
local LIVE_H = 40;
P.live_sim = nil;   -- (previews) a GB.live answer to draw
local function live_row(dl, x, y, w, t, job)
    local c = K.C;
    local now = K.now or os.clock();
    local L = P.live_sim or GB.live(job, G.now());
    local col = ({ green = c.green, orange = c.orange, red = c.red })[L.col] or c.label2;
    card(dl, x, y, w, LIVE_H - 4, 10);
    K.circle(dl, x + 14, y + (LIVE_H - 4) * 0.5, 5, col);
    local bw = 0;
    local act = L.act;
    if (act == 'on' and t == nil) then act = nil; end   -- (nothing to run yet: the empty state's Start comes first)
    if (act) then
        local lab = L.act_label or 'Use Gear Builder';
        if (act == 'on') then lab = 'Use Gear Builder for ' .. tostring(job); end
        bw = math.min(K.tw(lab, 13, 'semibold') + 24, w * 0.45);
        local zb = K.zone('##gb_live', x + w - bw - 4, y, bw + 4, LIVE_H - 4);
        if (K.button(dl, zb, x + w - bw - 4, y + 3, bw, LIVE_H - 10, K.fit(lab, 13, bw - 12, 'semibold'), (act == 'on' or act == 'load') and 'filled' or 'gray', 13)) then
            local ok, why = GB.act(act, job, G.now());
            if (ok) then say('Sent: ' .. tostring(why), 'ok'); else say('Not done: ' .. tostring(why), 'bad'); end
        end
        bw = bw + 8;
    end
    local lines = K.wrap(L.text or '', 12, w - bw - 34);
    if (#lines <= 1) then K.text(dl, x + 26, K.vc(y, LIVE_H - 4, 12), 12, L.col == 'gray' and c.label2 or c.label, lines[1] or '');
    else
        K.text(dl, x + 26, y + 3, 12, L.col == 'gray' and c.label2 or c.label, lines[1]);
        K.text(dl, x + 26, y + 18, 12, L.col == 'gray' and c.label2 or c.label, K.fit(table.concat(lines, ' ', 2), 12, w - bw - 34));
    end
    return now;
end

-------------------------------------------------------------------------------- Sets
local SET_H = 84;
local function slot_strip(dl, x, y, w, s)
    local c = K.C;
    local cw = (w - 15 * 2) / 16;
    for i, slot in ipairs(GB.SLOTS) do
        local on = s.items[slot] ~= nil;
        K.rect(dl, x + (i - 1) * (cw + 2), y, cw, 8, on and K.fade(c.tint, 0.85) or c.fill, 2);
    end
end
local function tag_col(tg)
    local c = K.C;
    local M = { nuke = c.orange, elemental = c.orange, burst = c.pink, idle = c.teal, defense = c.teal, refresh = c.teal,
        engaged = c.red, tp = c.red, ws = c.purple, precast = c.green, ['fast cast'] = c.green, healing = c.green,
        enhancing = c.green, dark = c.indigo, mp = c.indigo, enfeebling = c.indigo, weapons = c.tint, waist = c.yellow, ja = c.yellow };
    return M[tg] or c.label2;
end

local function sets_tab(dl, z, x, y, w, h, t, job)
    local c = K.C;
    local tags = GB.all_tags(t);
    local items = { { label = 'All' } };
    for _, tg in ipairs(tags) do items[#items + 1] = { label = tg }; end
    if (P.tag > #items) then P.tag = 1; end
    local zc = K.zone('##gb_tags', x, y, w, 40);
    local tp = chips(dl, zc, K.scroll('gb_tags'), x, y + 5, w, 30, items, P.tag);
    if (tp) then P.tag = tp; K.scroll_reset('gb_sets'); end
    local want = P.tag > 1 and items[P.tag].label or nil;
    local names = {};
    for _, n in ipairs(GB.set_names(t)) do
        local hit = want == nil;
        for _, tg in ipairs(t.sets[n].tags or {}) do if (tg == want) then hit = true; end end
        if (hit) then names[#names + 1] = n; end
    end
    local ty = y + 42;
    -- Save what you wear as a new set
    local bh = 34;
    local zb = K.zone('##gb_sets_new', x, ty, w, bh);
    local busy = P.pending_capture ~= nil;
    if (K.button(dl, zb, x, ty, w, bh, busy and 'Reading what you wear...' or 'New set from what you wear', busy and 'gray' or 'filled', 14) and not busy) then
        P.save_worn(nil, job);
    end
    ty = ty + bh + 8;
    -- (always wear) the sets that take off a piece their tag must keep (Onzozo: every idle set wears the Shneddick Ring)
    local miss = GB.always_misses(t);
    if (#miss > 0) then
        local nm = {};
        for _, ms in ipairs(miss) do nm[#nm + 1] = ms.set; end
        local line = ('%s takes off the %s (every %s set wears it)'):format(GB.short_list(nm), miss[1].piece, miss[1].tag);
        -- (Fix: two taps; the first says what it changes. Only the rules file is saved, never the job profile)
        local sure = is_armed('gb_always');
        if (sure) then line = ('Tap Sure to put the %s back in %s (rules file only)'):format(miss[1].piece, GB.short_list(nm)); end
        local bl = sure and 'Sure?' or 'Fix';
        local fw = K.tw(bl, 13, 'semibold') + 24;
        local zf = K.zone('##gb_always', x, ty, w, 34);
        card(dl, x, ty, w, 34, 10);
        K.glyph(dl, 'slot_ring', x + 16, ty + 17, 16, c.orange);
        K.text(dl, x + 30, K.vc(ty, 34, 12), 12, c.label, K.fit(line, 12, w - fw - 44));
        if (K.button(dl, zf, x + w - fw - 4, ty + 3, fw, 28, bl, sure and 'filled' or 'gray', 13) and armed('gb_always')) then
            save(GB.always_fix(t, miss), job, 'always wear ' .. miss[1].piece);
        end
        ty = ty + 34 + 8;
    end
    local cols = math.max(1, math.floor((w + 8) / 200));
    local cw = (w - (cols - 1) * 8) / cols;
    local rows = math.ceil(#names / cols);
    local total = rows * (SET_H + 8);
    local zs = K.zone('##gb_sets', x, ty, w, y + h - ty);
    local s = K.scroll('gb_sets');
    local off = K.scroll_apply(s, zs, 'y', total - (y + h - ty));
    K.clip(dl, x, ty, w, y + h - ty);
    P.set_rects = {};
    for i, n in ipairs(names) do
        local col, row = (i - 1) % cols, math.floor((i - 1) / cols);
        local cx, cy = x + col * (cw + 8), ty + row * (SET_H + 8) - off;
        if (cy + SET_H > ty and cy < y + h) then
            local st = t.sets[n];
            local pressed = hit(zs, 'press', cx, cy, cw, SET_H);
            card(dl, cx, cy, cw, SET_H);
            if (pressed) then K.rect(dl, cx, cy, cw, SET_H, c.fill, 12); end
            K.text(dl, cx + 12, cy + 9, 15, c.label, K.fit(n, 15, cw - 24, 'semibold'), 'semibold');
            local tg = {};
            for _, x_ in ipairs(st.tags or {}) do tg[#tg + 1] = { x_, tag_col(x_) }; end
            K.clip(dl, cx + 12, cy + 30, cw - 24, 20);
            chip_rows(dl, cx + 12, cy + 31, 4000, tg, 10, 17);
            K.unclip(dl);
            slot_strip(dl, cx + 12, cy + 56, cw - 24, st);
            local u = #GB.uses(t, n);
            K.text(dl, cx + 12, cy + 67, 11, c.label2, ('%d of 16 slots'):format(GB.slot_count(st)));
            K.text_r(dl, cx + cw - 12, cy + 67, 11, u > 0 and c.label2 or c.label3, u == 0 and 'no rule uses it' or (u == 1 and '1 rule' or (u .. ' rules')));
            P.set_rects[n] = { cx, cy, cw, SET_H };
            if (hit(zs, 'tap', cx, cy, cw, SET_H) and K.inside(zs.tap, x, ty, w, y + h - ty)) then
                P.view = { kind = 'set', name = n };
                K.scroll_reset('gb_set');
            end
        end
    end
    if (#names == 0) then K.empty(dl, x, ty, w, 120, 'shield', 'No sets here', 'Save what you wear, or pick another tag.'); end
    K.unclip(dl);
    K.scrollbar(dl, x + w - 3, ty, y + h - ty, off, total);
end

-------------------------------------------------------------------------------- the set editor
-- (r17i, the page frame) a sub-view's Back and title live in the frame's title bar: nav() only says what they are
-- (P.navinfo, read by P.spec next frame); the frame's Back comes to P.handle, which goes to P.navinfo.to
local function nav(dl, z, x, y, w, back, title, to)
    P.navinfo = { back = back, title = title, to = to };
    return false;
end

local CELL_H = 54;
local function set_editor(dl, z, x, y, w, h, t, job)
    local c = K.C;
    local name = P.view.name;
    local st = t.sets[name];
    if (st == nil) then P.view = nil; return; end
    nav(dl, z, x, y, w, P.mode == 'easy' and 'Gear Builder' or 'Sets', name, false);
    local top = y + 42;
    local zs = K.zone('##gb_set', x, top, w, y + h - top);
    local s = K.scroll('gb_set');
    local off = K.scroll_apply(s, zs, 'y', (P.set_total or 0) - (y + h - top));
    K.clip(dl, x, top, w, y + h - top);
    local cy = top - off;
    -- tags: every tag the file knows, the set's lit; a tap adds or removes
    K.section_header(dl, x + 4, cy + 2, 'Tags');
    cy = cy + 20;
    local all = GB.all_tags(t);
    local have = {};
    for _, tg in ipairs(st.tags or {}) do have[tg] = true; end
    local cx, rowh = 0, 26;
    for _, tg in ipairs(all) do
        local cw = chip_w(tg, 12) + 4;
        if (cx > 0 and cx + cw > w) then cx, cy = 0, cy + rowh + 4; end
        local on = have[tg];
        local col = tag_col(tg);
        if (on) then chip(dl, x + cx, cy, tg, col, 12, rowh, true);
        else K.stroke(dl, x + cx, cy, cw - 4, rowh, K.fade(col, 0.6), rowh * 0.5, 1); K.text_c(dl, x + cx, K.vc(cy, rowh, 12), cw - 4, 12, col, tg, 'semibold'); end
        if (hit(zs, 'tap', x + cx, cy - 4, cw - 4, rowh + 8)) then
            local t2 = GB.copy(t);
            local list = t2.sets[name].tags or {};
            if (on) then for i = #list, 1, -1 do if (list[i] == tg) then table.remove(list, i); end end else list[#list + 1] = tg; end
            t2.sets[name].tags = list;
            save(t2, job, (on and 'removed ' or 'added ') .. tg .. ' on ' .. name);
        end
        cx = cx + cw;
    end
    cy = cy + rowh + 12;
    -- the 4 x 4
    K.section_header(dl, x + 4, cy, 'Gear');
    K.text_r(dl, x + w - 4, cy, 11, c.label3, 'a tap: change it');
    cy = cy + 18;
    local gw = (w - 3 * 6) / 4;
    for i, slot in ipairs(GB.SLOTS) do
        local col, row = (i - 1) % 4, math.floor((i - 1) / 4);
        local gx, gy = x + col * (gw + 6), cy + row * (CELL_H + 6);
        local v = st.items[slot];
        local pressed = hit(zs, 'press', gx, gy, gw, CELL_H);
        K.rect(dl, gx, gy, gw, CELL_H, pressed and c.fill or c.grouped, 10);
        K.text(dl, gx + 8, gy + 5, 10, c.label3, GB.SLOT_LABEL[slot]:upper(), 'semibold');
        if (v) then
            local lines = K.wrap(GB.item_name(v), 12, gw - 14, 'semibold');
            K.text(dl, gx + 8, gy + 19, 12, c.label, K.fit(lines[1], 12, gw - 14, 'semibold'), 'semibold');
            local aug = GB.item_aug(v);
            if (aug) then K.text(dl, gx + 8, gy + 35, 10, c.tint, K.fit(aug, 10, gw - 14));
            elseif (lines[2]) then K.text(dl, gx + 8, gy + 34, 12, c.label, K.fit(table.concat(lines, ' ', 2), 12, gw - 14, 'semibold'), 'semibold'); end
        else
            K.text(dl, gx + 8, gy + 22, 11, c.label3, K.fit("keeps what's on", 11, gw - 14));
        end
        if (hit(zs, 'tap', gx, gy, gw, CELL_H) and K.inside(zs.tap, x, top, w, y + h - top)) then
            P.view = { kind = 'item', name = name, slot = slot, back = P.view };
            K.scroll_reset('gb_pick');
        end
    end
    cy = cy + 4 * (CELL_H + 6) + 6;
    -- (r17n) wear it when: one tap makes the rule (at the end: later rules go over earlier ones) and opens it
    K.section_header(dl, x + 4, cy, 'Wear it when');
    cy = cy + 20;
    local WHEN_BTN = { { 'idle', 'Idle' }, { 'engaged', 'Engaged' }, { 'weaponskill', 'Weapon skill' }, { 'ability', 'Job ability' }, { 'pet', 'Pet move' } };
    local per = (w >= 420) and 5 or 3;
    local ww = (w - (per - 1) * 6) / per;
    for k, wb in ipairs(WHEN_BTN) do
        local col, row = (k - 1) % per, math.floor((k - 1) / per);
        if (K.button(dl, zs, x + col * (ww + 6), cy + row * 40, ww, 34, wb[2], 'gray', 13)) then
            local t2, n = GB.rule_for_set(t, name, wb[1]);
            if (save(t2, job, name .. ' at ' .. GB.MOMENT_LABEL[wb[1]])) then
                -- (a weapon skill, an ability, a pet move: which one is picked next; anything until then)
                if (wb[1] == 'idle' or wb[1] == 'engaged') then P.view = { kind = 'rule', i = n, back = P.view };
                else P.view = { kind = 'match', i = n, back = { kind = 'rule', i = n, back = P.view } }; end
                K.scroll_reset('gb_rule'); K.scroll_reset('gb_pick');
            end
        end
    end
    cy = cy + math.ceil(#WHEN_BTN / per) * 40 + 6;
    -- actions
    local bw = (w - 8) / 2;
    if (K.button(dl, zs, x, cy, bw, 36, 'Fill from what you wear', 'gray', 13)) then P.save_worn(name, job); end
    if (K.button(dl, zs, x + bw + 8, cy, bw, 36, 'Equip now', 'filled', 13)) then
        local L = GB.live(job, G.now());
        if (GB.cmd and L.state == 'builder') then pcall(GB.cmd, GB.equip_line(name)); say('Sent: equip ' .. name .. '.');
        else say('Equip now needs Gear Builder running for ' .. tostring(job) .. ': tap Use Gear Builder above.', 'bad'); end
    end
    cy = cy + 44;
    if (K.button(dl, zs, x, cy, bw, 36, 'Rename', 'gray', 13)) then P.ask_name(P.ctx, name); end
    if (K.button(dl, zs, x + bw + 8, cy, bw, 36, 'Duplicate', 'gray', 13)) then
        local t2 = GB.copy(t);
        local nn = GB.free_name(t2, name .. ' copy');
        t2.sets[nn] = GB.copy(st);
        if (save(t2, job, 'duplicated ' .. name)) then P.view = { kind = 'set', name = nn }; end
    end
    cy = cy + 44;
    local uses = GB.uses(t, name);
    local key = 'del_set_' .. name;
    if (#uses == 0) then
        if (K.button(dl, zs, x, cy, w, 36, is_armed(key) and 'Tap again to delete' or 'Delete set', is_armed(key) and 'red' or 'red_plain', 13)) then
            if (armed(key)) then local t2 = GB.copy(t); t2.sets[name] = nil; if (save(t2, job, 'deleted ' .. name)) then P.view = nil; return; end end
        end
    else
        K.text_c(dl, x, K.vc(cy, 36, 11), w, 11, c.label3, 'In use by a rule: no delete');
    end
    cy = cy + 48;
    -- the rules that use it
    K.section_header(dl, x + 4, cy, (#uses == 0) and 'No rule uses it' or 'Used by');
    cy = cy + 20;
    for _, i in ipairs(uses) do
        local r = t.rules[i];
        local pressed = hit(zs, 'press', x, cy, w, 34);
        K.rect(dl, x, cy, w, 34, pressed and c.fill or c.grouped, 10);
        K.text(dl, x + 10, K.vc(cy, 34, 13), 13, c.label2, tostring(i), 'semibold');
        K.text(dl, x + 34, K.vc(cy, 34, 13), 13, c.label, K.fit(r.label or r.id, 13, w - 140, 'semibold'), 'semibold');
        K.text_r(dl, x + w - 26, K.vc(cy, 34, 11), 11, c.label2, K.fit(GB.MOMENT_LABEL[r.when[1]] or r.when[1], 11, 90));
        K.glyph(dl, 'chevron_r', x + w - 12, cy + 17, 22, c.label3, 2);
        if (hit(zs, 'tap', x, cy, w, 34)) then P.view = { kind = 'rule', i = i, back = P.view }; K.scroll_reset('gb_rule'); end
        cy = cy + 38;
    end
    P.set_total = cy + off - top + 12;
    K.unclip(dl);
end

-- a slot's picker: leave it out, or what the bags hold for it (the job's, its level's)
-- (r17o) each row its first stat line (the game's text, xi_item_info); the (i) at its end or a long press: the compare
-- card, the item beside the set's piece for the slot (or, with none, what is worn there); "Use in set" there = a tap
local okI, Info = pcall(require, 'xi_item_info');
if (not okI) then Info = nil; end
local okC, Cmp = pcall(require, 'xi_ui_compare');
if (not okC) then Cmp = nil; end
P.PICK_H, P.INFO_W = 48, 40;
local function pick_row_draw(dl, tx, cy, tw, rh, row)
    local c, T = K.C, K.T;
    local e = row.item;
    local ibx = tx + tw - P.INFO_W;
    row._ibx = ibx;
    K.glyph(dl, 'info', ibx + P.INFO_W * 0.5, cy + rh * 0.5, 20, c.tint, 1.6);
    local w1 = ibx - tx - 6;
    local vw = math.min(K.tw(e.bag_name or '', T.caption) + 8, w1 * 0.42);
    local two = row.stat ~= nil and row.stat ~= '';
    local ty = two and (cy + 6) or K.vc(cy, rh, T.body);   -- (no stat line: the name centred)
    K.text(dl, tx, ty, T.body, c.label, K.fit(e.name, T.body, w1 - vw));
    K.text_r(dl, tx + w1, ty + (T.body - T.caption), T.caption, c.label2, K.fit(e.bag_name or '', T.caption, vw - 8));
    if (two) then K.text(dl, tx, ty + T.body + 4, T.footnote, c.label2, K.fit(row.stat, T.footnote, w1)); end
end
local function gb_entry(e)
    if (e == nil or Cmp == nil) then return nil; end
    return Cmp.entry(e.id, e.it or G.item(e.id), Cmp.extra_at(e.bag, e.idx), { name = e.name, where = e.bag_name, item = e });
end
local function open_compare(v, e, list, gidx, cur)
    if (Cmp == nil) then return; end
    local b, tb;
    if (cur) then
        local cn = GB.item_name(cur);
        for _, x in ipairs(list or {}) do if (x.name == cn) then b = gb_entry(x); end end
        tb = 'In the set';
    end
    if (b == nil) then
        local okw, w = pcall(G.worn, gidx);
        w = okw and w or nil;
        if (w) then b = Cmp.entry(w.id, w.it, Cmp.extra_at(w.bag, w.slot), { name = w.name }); end
        tb = 'Worn now';
    end
    P.view = { kind = 'compare', name = v.name, slot = v.slot, a = gb_entry(e), b = b, title_b = tb, item = e, back = v };
    K.scroll_reset('gb_cmp');
    K.haptic('light');
end
P.open_compare = open_compare;   -- (the previews open it as the (i) does)
local function item_picker(dl, z, x, y, w, h, t, job)
    local c = K.C;
    local v = P.view;
    local st = t.sets[v.name];
    if (st == nil) then P.view = nil; return; end
    nav(dl, z, x, y, w, v.name, GB.SLOT_LABEL[v.slot], v.back or false);
    local cur = st.items[v.slot];
    local rows = { { title = "Leave it out (keeps what's on)", check = cur == nil, key = 'none' } };
    if (cur) then rows[#rows + 1] = { title = GB.item_name(cur), sub = GB.item_aug(cur), check = true, key = 'keep' }; end
    local gidx;
    for g, s in pairs(GB.FROM_GAME) do if (s == v.slot) then gidx = g; end end
    local ok, list = pcall(G.gear_for, gidx);
    if (P.sim and P.sim.gear) then ok, list = true, P.sim.gear[v.slot] or {}; end
    local seen = { [GB.item_name(cur or '') or ''] = true };
    if (ok and type(list) == 'table') then
        for _, e in ipairs(list) do
            if (not seen[e.name]) then
                seen[e.name] = true;
                local it = e.it or G.item(e.id);
                rows[#rows + 1] = { title = e.name, value = e.bag_name, key = 'item', item = e, h = P.PICK_H, draw = pick_row_draw,
                    stat = Info and Info.summary(it, 80) or nil };
            end
        end
    end
    local zl = K.zone('##gb_pick', x, y + 42, w, h - 42);
    local tapped = K.list(dl, zl, K.scroll('gb_pick'), x - 10, y + 42, w + 20, h - 42,
        { { header = 'In your bags, for ' .. job, rows = rows, footer = 'An augmented item keeps its augment only when saved from what you wear.' } });
    for _, row in ipairs(rows) do
        if (row.item and row._y and row._y >= y + 42 and row._y + P.PICK_H <= y + h and K.long(zl, x - 10, row._y, w + 20, P.PICK_H)) then
            open_compare(v, row.item, ok and list or {}, gidx, cur); return;
        end
    end
    if (tapped and tapped.item and tapped._ibx and zl.tap and zl.tap[1] >= tapped._ibx - 4) then open_compare(v, tapped.item, ok and list or {}, gidx, cur); return; end
    if (tapped and tapped.key ~= 'keep') then
        local t2 = GB.copy(t);
        if (tapped.key == 'none') then t2.sets[v.name].items[v.slot] = nil;
        else t2.sets[v.name].items[v.slot] = tapped.item.name; end
        if (save(t2, job, v.slot .. ' of ' .. v.name)) then P.view = v.back; end
    elseif (tapped) then P.view = v.back; end
end
-- (r17o) the compare card: "Use in set" puts it in the slot (as a tap on its row), Close back to the picker
local function compare_view(dl, z, x, y, w, h, t, job)
    local v = P.view;
    local st = t.sets[v.name];
    if (st == nil or Cmp == nil or v.a == nil) then P.view = v.back; return; end
    nav(dl, z, x, y, w, GB.SLOT_LABEL[v.slot], 'Compare', v.back or false);
    local res = Cmp.draw(dl, x - 10, y + 42, w + 20, h - 42, v.a, v.b, { title_b = v.title_b, tag_b = (v.title_b == 'In the set') and 'set only' or nil, equip = 'Use in set', zone = '##gb_cmp', scroll = 'gb_cmp' });
    if (res == 'equip') then
        local t2 = GB.copy(t);
        t2.sets[v.name].items[v.slot] = v.item.name;
        if (save(t2, job, v.slot .. ' of ' .. v.name)) then P.view = v.back and v.back.back; end
    elseif (res == 'close') then P.view = v.back; end
end

-------------------------------------------------------------------------------- Rules
local RULE_H = 52;
local function group_bar(t, r)
    local g = r.group and GB.group(t, r.group);
    if (g == nil) then return nil; end
    local cols = rule_cols();
    for i, x in ipairs(t.groups or {}) do if (x.key == g.key) then return cols[(i - 1) % #cols + 1], g; end end
    return nil;
end
local function rule_line(t, r)
    local m = GB.match_text(r);
    local cs = {};
    for _, cnd in ipairs(r.cond or {}) do cs[#cs + 1] = GB.cond_text(cnd, t); end
    return m .. ((#cs > 0) and ('  if ' .. table.concat(cs, ', ')) or '');
end
local function rule_sets(r)
    local s = {};
    if (r.weapons) then s[#s + 1] = (r.weapons == 'mode') and 'stance weapons' or r.weapons; end
    for _, x in ipairs(r.equip or {}) do s[#s + 1] = x; end
    return table.concat(s, ', ');
end

local function rules_tab(dl, z, x, y, w, h, t, job)
    local c = K.C;
    -- sections by moment, each rule once under its first moment, in file order
    local secs, by = {}, {};
    for _, m in ipairs(GB.MOMENTS) do by[m] = {}; end
    for i, r in ipairs(t.rules) do local m = r.when[1]; if (by[m]) then table.insert(by[m], i); end end
    local total = 0;
    for _, m in ipairs(GB.MOMENTS) do if (#by[m] > 0) then secs[#secs + 1] = m; total = total + 26 + #by[m] * (RULE_H + 2); end end
    total = total + 50;
    local zr = K.zone('##gb_rules', x, y, w, h);
    local s = K.scroll('gb_rules');
    local off = K.scroll_apply(s, zr, 'y', total - h);
    K.clip(dl, x, y, w, h);
    local cy = y - off;
    P.rule_rects = {};
    for _, m in ipairs(secs) do
        K.section_header(dl, x + 4, cy + 6, GB.MOMENT_LABEL[m]);
        cy = cy + 26;
        local list = by[m];
        local gy = cy;
        if (cy + #list * (RULE_H + 2) > y and cy < y + h) then K.rect(dl, x, gy, w, #list * (RULE_H + 2) - 2, c.grouped, 12); end
        for k, i in ipairs(list) do
            local r = t.rules[i];
            if (cy + RULE_H > y and cy < y + h) then
                local sx = x + w - 60;
                local pressed = hit(zr, 'press', x, cy, sx - x, RULE_H);
                if (pressed) then K.rect(dl, x, cy, w, RULE_H, c.fill, 12); end
                local gc = group_bar(t, r);
                if (gc) then K.rect(dl, x + 3, cy + 8, 3, RULE_H - 16, gc, 1.5); end
                local dim = r.off == true;
                K.text_c(dl, x + 6, cy + 9, 26, 13, c.label3, tostring(i), 'semibold');
                K.text(dl, x + 34, cy + 8, 14, dim and c.label3 or c.label, K.fit(r.label or r.id, 14, sx - x - 44, 'semibold'), 'semibold');
                K.text(dl, x + 34, cy + 28, 11, c.label2, K.fit(rule_line(t, r) .. '  >  ' .. rule_sets(r), 11, sx - x - 44));
                K.switch(dl, 'gb_r' .. i, sx + 4, cy + (RULE_H - 31) * 0.5, not dim);
                if (hit(zr, 'tap', sx, cy, 60, RULE_H) and K.inside(zr.tap, x, y, w, h)) then
                    local t2 = GB.copy(t);
                    t2.rules[i].off = (not dim) and true or nil;
                    save(t2, job, (dim and 'on: ' or 'off: ') .. (r.label or r.id));
                elseif (hit(zr, 'tap', x, cy, sx - x, RULE_H) and K.inside(zr.tap, x, y, w, h)) then
                    P.view = { kind = 'rule', i = i }; K.scroll_reset('gb_rule');
                end
                P.rule_rects[i] = { x, cy, w, RULE_H };
                if (k < #list) then hair(dl, x + 34, cy + RULE_H + 0.5, x + w); end
            end
            cy = cy + RULE_H + 2;
        end
    end
    -- a new rule (at the end of the list; its sheet then moves it)
    local zb = zr;
    if (K.button(dl, zb, x, cy + 8, w, 36, '+ Add a rule', 'gray', 14)) then
        local t2 = GB.copy(t);
        local n = #t2.rules + 1;
        t2.rules[n] = { id = 'u' .. os.time(), label = 'New rule', when = { 'midcast' }, equip = {} };
        if (save(t2, job, 'added a rule')) then P.view = { kind = 'rule', i = n }; end
    end
    K.unclip(dl);
    K.scrollbar(dl, x + w - 3, y, h, off, total);
end

-------------------------------------------------------------------------------- the rule sheet
local function moved(t, i, d)
    local j = i + d;
    if (j < 1 or j > #t.rules) then return nil; end
    local t2 = GB.copy(t);
    t2.rules[i], t2.rules[j] = t2.rules[j], t2.rules[i];
    return t2, j;
end

local function rule_sheet(dl, z, x, y, w, h, t, job)
    local c = K.C;
    local i = P.view.i;
    local r = t.rules[i];
    if (r == nil) then P.view = nil; return; end
    local back = P.view.back;
    nav(dl, z, x, y, w, back and (back.kind == 'set' and back.name or 'Back') or TABS[P.tab], ('%d. %s'):format(i, r.label or r.id), back or false);
    local top = y + 42;
    local zs = K.zone('##gb_rule', x, top, w, y + h - top);
    local s = K.scroll('gb_rule');
    local off = K.scroll_apply(s, zs, 'y', (P.rule_total or 0) - (y + h - top));
    K.clip(dl, x, top, w, y + h - top);
    local cy = top - off;
    local function edit(fn, why)
        local t2 = GB.copy(t);
        fn(t2.rules[i], t2);
        if (GB.is_auto_label(r)) then t2.rules[i].label = GB.auto_label(t2.rules[i]); end   -- (r17n) the page's own name follows
        return save(t2, job, why .. ' (' .. (r.label or r.id) .. ')');
    end
    -- on, group
    card(dl, x, cy, w, 40);
    K.text(dl, x + 12, K.vc(cy, 40, 14), 14, c.label, 'On');
    K.switch(dl, 'gb_rs_on', x + w - 61, cy + 4.5, r.off ~= true);
    if (hit(zs, 'tap', x, cy, w, 40)) then edit(function (rr) rr.off = (r.off ~= true) and true or nil; end, r.off and 'on' or 'off'); end
    cy = cy + 44;
    local gc, g = group_bar(t, r);
    if (g) then
        card(dl, x, cy, w, 40);
        K.rect(dl, x + 3, cy + 10, 3, 20, gc, 1.5);
        K.text(dl, x + 12, K.vc(cy, 40, 14), 14, c.label, 'Group');
        K.text_r(dl, x + w - 12, K.vc(cy, 40, 13), 13, c.label2, (g.label or g.key) .. ((g.pick == 'first') and ': first match wins' or ': every match'));
        cy = cy + 44;
    end
    -- WHEN: the moments (at least one)
    K.section_header(dl, x + 4, cy + 4, 'When');
    cy = cy + 22;
    local cx = 0;
    local on = {};
    for _, m in ipairs(r.when) do on[m] = true; end
    for _, m in ipairs(GB.MOMENTS) do
        local lab = GB.MOMENT_LABEL[m];
        local cw = chip_w(lab, 12) + 4;
        if (cx > 0 and cx + cw > w) then cx, cy = 0, cy + 30; end
        if (on[m]) then chip(dl, x + cx, cy, lab, lane_col(m), 12, 26, true);
        else K.stroke(dl, x + cx, cy, cw - 4, 26, c.sep, 13, 1); K.text_c(dl, x + cx, K.vc(cy, 26, 12), cw - 4, 12, c.label2, lab, 'semibold'); end
        if (hit(zs, 'tap', x + cx, cy - 4, cw - 4, 34)) then
            if (on[m] and #r.when == 1) then say('A rule needs at least one moment.', 'bad');
            else edit(function (rr)
                if (on[m]) then for k = #rr.when, 1, -1 do if (rr.when[k] == m) then table.remove(rr.when, k); end end
                else rr.when[#rr.when + 1] = m; end
            end, (on[m] and 'not ' or '') .. lab); end
        end
        cx = cx + cw;
    end
    cy = cy + 36;
    -- MATCH: a tap picks the names (r17n: a weapon skill, an ability, a pet move; anything)
    K.section_header(dl, x + 4, cy, 'Match');
    cy = cy + 20;
    local mpress = hit(zs, 'press', x, cy, w, 36);
    K.rect(dl, x, cy, w, 36, mpress and c.fill or c.grouped, 12);
    local mt, kind = GB.match_text(r);
    K.text(dl, x + 12, K.vc(cy, 36, 14), 14, c.label, K.fit(mt, 14, w - 110));
    K.text_r(dl, x + w - 26, K.vc(cy, 36, 11), 11, c.label3, kind);
    K.glyph(dl, 'chevron_r', x + w - 12, cy + 18, 22, c.label3, 2);
    if (hit(zs, 'tap', x, cy, w, 36)) then P.view = { kind = 'match', i = i, back = P.view }; K.scroll_reset('gb_pick'); end
    cy = cy + 44;
    -- CONDITIONS: each with a remove; + Add a condition
    K.section_header(dl, x + 4, cy, 'And if (all must hold)');
    cy = cy + 20;
    for k, cnd in ipairs(r.cond or {}) do
        card(dl, x, cy, w, 36);
        K.text(dl, x + 12, K.vc(cy, 36, 14), 14, c.label, K.fit(GB.cond_text(cnd, t), 14, w - 60));
        local key = 'rmcond' .. i .. '_' .. k;
        K.glyph(dl, 'xmark', x + w - 20, cy + 18, 20, is_armed(key) and c.red or c.label3, 2);
        if (hit(zs, 'tap', x + w - 44, cy, 44, 36)) then
            if (armed(key)) then edit(function (rr) table.remove(rr.cond, k); if (#rr.cond == 0) then rr.cond = nil; end end, 'removed a condition'); end
        end
        cy = cy + 40;
    end
    if (K.button(dl, zs, x, cy, w, 34, '+ Add a condition', 'plain', 14)) then P.view = { kind = 'add_cond', i = i, back = P.view }; K.scroll_reset('gb_pick'); end
    cy = cy + 42;
    -- THEN: the sets in order (later over earlier)
    K.section_header(dl, x + 4, cy, 'Then put on (in order, later over earlier)');
    cy = cy + 20;
    if (r.weapons) then
        card(dl, x, cy, w, 36);
        K.text(dl, x + 12, K.vc(cy, 36, 14), 14, c.label, (r.weapons == 'mode') and 'The stance\'s weapons' or ('Weapons: ' .. r.weapons));
        K.text_r(dl, x + w - 12, K.vc(cy, 36, 11), 11, c.label3, r.borrow and 'for the cast' or '');
        cy = cy + 40;
    end
    local eq = r.equip or {};
    for k, sname in ipairs(eq) do
        card(dl, x, cy, w, 36);
        K.text(dl, x + 12, K.vc(cy, 36, 14), 14, c.label, K.fit(tostring(sname), 14, w - 150), 'semibold');
        local bx = x + w - 132;
        if (k > 1 and hit(zs, 'tap', bx, cy, 44, 36)) then edit(function (rr) rr.equip[k], rr.equip[k - 1] = rr.equip[k - 1], rr.equip[k]; end, 'moved ' .. sname .. ' up'); end
        K.glyph(dl, 'chevron_u', bx + 22, cy + 18, 22, k > 1 and c.tint or c.label3, 2);
        if (k < #eq and hit(zs, 'tap', bx + 44, cy, 44, 36)) then edit(function (rr) rr.equip[k], rr.equip[k + 1] = rr.equip[k + 1], rr.equip[k]; end, 'moved ' .. sname .. ' down'); end
        K.glyph(dl, 'chevron_d', bx + 66, cy + 18, 22, k < #eq and c.tint or c.label3, 2);
        local key = 'rmset' .. i .. '_' .. k;
        K.glyph(dl, 'xmark', x + w - 20, cy + 18, 20, is_armed(key) and c.red or c.label3, 2);
        if (hit(zs, 'tap', x + w - 44, cy, 44, 36) and armed(key)) then edit(function (rr) table.remove(rr.equip, k); end, 'took ' .. sname .. ' off'); end
        cy = cy + 40;
    end
    if (K.button(dl, zs, x, cy, w, 34, '+ Add a set', 'plain', 14)) then P.view = { kind = 'add_set', i = i, back = P.view }; K.scroll_reset('gb_pick'); end
    cy = cy + 46;
    -- order, try, delete
    local bw = (w - 16) / 3;
    if (K.button(dl, zs, x, cy, bw, 36, 'Move up', 'gray', 13)) then local t2, j = moved(t, i, -1); if (t2 and save(t2, job, 'moved up')) then P.view.i = j; end end
    if (K.button(dl, zs, x + bw + 8, cy, bw, 36, 'Move down', 'gray', 13)) then local t2, j = moved(t, i, 1); if (t2 and save(t2, job, 'moved down')) then P.view.i = j; end end
    if (K.button(dl, zs, x + 2 * (bw + 8), cy, bw, 36, 'Try it', 'filled', 13)) then
        local m = r.when[1];
        P.try.moment = (m == 'precast') and 1 or ((m == 'midcast') and 2 or ((m == 'engaged') and 4 or 3));
        P.view = nil; P.tab = 4;
    end
    cy = cy + 44;
    local key = 'delrule' .. i;
    if (K.button(dl, zs, x, cy, w, 36, is_armed(key) and 'Tap again to delete this rule' or 'Delete rule', is_armed(key) and 'red' or 'red_plain', 14)) then
        if (armed(key)) then local t2 = GB.copy(t); table.remove(t2.rules, i); if (save(t2, job, 'deleted ' .. (r.label or r.id))) then P.view = back; end end
    end
    cy = cy + 48;
    P.rule_total = cy + off - top;
    K.unclip(dl);
end

-- + Add a condition: the kinds that need no typing (the file's toggles and modes, MP, Mana Wall and the buffs the
-- file already tests)
local function add_cond(dl, z, x, y, w, h, t, job)
    local v = P.view;
    local r = t.rules[v.i];
    if (r == nil) then P.view = nil; return; end
    nav(dl, z, x, y, w, r.label or 'Rule', 'Add a condition', v.back or false);
    local secs = {};
    local rows = {};
    for _, tg in ipairs(t.toggles or {}) do
        rows[#rows + 1] = { title = (tg.label or tg.key) .. ' on', key = 'c', c = { k = 'toggle', key = tg.key } };
        rows[#rows + 1] = { title = (tg.label or tg.key) .. ' off', key = 'c', c = { k = 'toggle', key = tg.key, is = false } };
    end
    if (#rows > 0) then secs[#secs + 1] = { header = 'Toggles', rows = rows }; end
    rows = {};
    for _, m in ipairs(t.modes or {}) do
        for _, mv in ipairs(m.values or {}) do rows[#rows + 1] = { title = (m.label or m.key) .. ': ' .. (mv.label or mv.key), key = 'c', c = { k = 'mode', key = m.key, is = mv.key } }; end
    end
    if (#rows > 0) then secs[#secs + 1] = { header = 'Weapons and modes', rows = rows }; end
    local buffs, seen = {}, {};
    local function scan(list) for _, cnd in ipairs(list or {}) do if (cnd.k == 'buff' and not seen[cnd.name]) then seen[cnd.name] = true; buffs[#buffs + 1] = cnd.name; end if (cnd.c) then scan(type(cnd.c) == 'table' and cnd.c.k and { cnd.c } or cnd.c); end end end
    for _, rr in ipairs(t.rules) do scan(rr.cond); end
    rows = {};
    for _, b in ipairs(buffs) do
        rows[#rows + 1] = { title = b .. ' up', key = 'c', c = { k = 'buff', name = b } };
        rows[#rows + 1] = { title = b .. ' down', key = 'c', c = { k = 'buff', name = b, is = false } };
    end
    for _, p in ipairs({ 25, 51, 75 }) do rows[#rows + 1] = { title = 'MP under ' .. p .. '%', key = 'c', c = { k = 'mpp', op = '<', v = p } }; end
    rows[#rows + 1] = { title = 'TP 1000 or more', key = 'c', c = { k = 'tp', op = '>=', v = 1000 } };
    secs[#secs + 1] = { header = 'You', rows = rows };
    local zl = K.zone('##gb_pick', x, y + 42, w, h - 42);
    local tapped = K.list(dl, zl, K.scroll('gb_pick'), x - 10, y + 42, w + 20, h - 42, secs);
    if (tapped) then
        local t2 = GB.copy(t);
        local rr = t2.rules[v.i];
        rr.cond = rr.cond or {};
        rr.cond[#rr.cond + 1] = tapped.c;
        if (save(t2, job, 'added "' .. tapped.title .. '"')) then P.view = v.back; end
    end
end

-- + Add a set: every set, the tag's colour, how many slots
local function add_set(dl, z, x, y, w, h, t, job)
    local v = P.view;
    local r = t.rules[v.i];
    if (r == nil) then P.view = nil; return; end
    nav(dl, z, x, y, w, r.label or 'Rule', 'Add a set', v.back or false);
    local rows = {};
    local has = {};
    for _, s in ipairs(r.equip or {}) do has[s] = true; end
    for _, n in ipairs(GB.set_names(t)) do
        local st = t.sets[n];
        rows[#rows + 1] = { title = n, sub = table.concat(st.tags or {}, ', '), value = GB.slot_count(st) .. (GB.slot_count(st) == 1 and ' slot' or ' slots'), key = 'set', check = has[n], name = n, h = 44 };
    end
    local zl = K.zone('##gb_pick', x, y + 42, w, h - 42);
    local tapped = K.list(dl, zl, K.scroll('gb_pick'), x - 10, y + 42, w + 20, h - 42, { { rows = rows } });
    if (tapped and not has[tapped.name]) then
        local t2 = GB.copy(t);
        local rr = t2.rules[v.i];
        rr.equip = rr.equip or {};
        rr.equip[#rr.equip + 1] = tapped.name;
        if (save(t2, job, 'put ' .. tapped.name .. ' on')) then P.view = v.back; end
    elseif (tapped) then P.view = v.back; end
end

-- (r17n) MATCH: Anything, or names: what the player can use now (the game's lists: weapon skills, job abilities,
-- pet commands) and the names the file already matches; a tap adds or removes a name (Done goes back)
P.names_sim = nil;   -- (previews) { ws = {}, ja = {}, pet = {} }
local function usable()
    if (P.names_sim) then return P.names_sim; end
    local okA, A = pcall(require, 'xi_ui_actions');
    if (okA and type(A) == 'table' and A.abilities) then
        local ok, ab = pcall(A.abilities);
        if (ok and type(ab) == 'table') then
            local out = { ws = {}, ja = {}, pet = {} };
            for k in pairs(out) do for _, a in ipairs(ab[k] or {}) do out[k][#out[k] + 1] = a.name; end end
            return out;
        end
    end
    return { ws = {}, ja = {}, pet = {} };
end
local function match_pick(dl, z, x, y, w, h, t, job)
    local v = P.view;
    local r = t.rules[v.i];
    if (r == nil) then P.view = nil; return; end
    nav(dl, z, x, y, w, r.label or 'Rule', 'Match', v.back or false);
    local have = {};
    local names = GB.match_names(r);
    for _, n in ipairs(names) do have[n] = true; end
    local u = usable();
    local moment = {};
    for _, m in ipairs(r.when or {}) do moment[m] = true; end
    local secs = { { rows = { { title = 'Anything', sub = 'no name picked: ' .. GB.auto_label({ when = r.when }):lower() .. ', every one', check = #names == 0, key = 'any' } } } };
    local seen = {};
    local function sec(head, list, foot)
        local rows = {};
        for _, n in ipairs(list or {}) do
            if (not seen[n]) then seen[n] = true; rows[#rows + 1] = { title = n, check = have[n] == true, key = 'name', name = n }; end
        end
        if (#rows > 0) then secs[#secs + 1] = { header = head, rows = rows, footer = foot }; end
    end
    sec('Chosen', names);
    -- what the moment uses first, then the rest
    -- (only what the moment can match: a weapon skill rule offers weapon skills, an ability rule abilities and pet
    -- commands, a pet move rule the pet's; another moment, all of them)
    local ws, ja, pet = { 'Weapon skills', u.ws }, { 'Job abilities', u.ja }, { 'Pet commands', u.pet };
    local order;
    if (moment.weaponskill and not (moment.ability or moment.pet)) then order = { ws };
    elseif ((moment.ability or moment.pet) and not moment.weaponskill) then order = { ja, pet };
    else order = { ws, ja, pet }; end
    for _, o in ipairs(order) do sec(o[1] .. ' you have now', o[2]); end
    local infile = {};
    for _, rr in ipairs(t.rules) do for _, n in ipairs(GB.match_names(rr)) do infile[#infile + 1] = n; end end
    table.sort(infile);
    sec('Named in this file', infile, (#secs == 1) and 'The game lists what you can use now: none read. Names already in the file are here.' or nil);
    local zl = K.zone('##gb_pick', x, y + 42, w, h - 42);
    local tapped = K.list(dl, zl, K.scroll('gb_pick'), x - 10, y + 42, w + 20, h - 42, secs);
    if (tapped) then
        local nn;
        if (tapped.key == 'any') then nn = {};
        else
            nn = {};
            for _, n in ipairs(names) do if (n ~= tapped.name) then nn[#nn + 1] = n; end end
            if (not have[tapped.name]) then nn[#nn + 1] = tapped.name; end
        end
        local t2 = GB.set_match(t, v.i, nn);
        if (t2 and save(t2, job, (#nn == 0) and 'matches anything' or ('matches ' .. GB.short_list(nn)))) then
            if (tapped.key == 'any') then P.view = v.back; end
        end
    end
end

-------------------------------------------------------------------------------- Flow: the node editor
local RW, SETW, SGAP, IND, STW = 200, 112, 70, 40, 150;

-- the world: cards { kind, x, y, w, h, ... } and edges { pts, col, label }, in points at zoom 1
local function flow_layout(t, lanes, land)
    local cards, edges = {}, {};
    local function add(c) cards[#cards + 1] = c; return c; end
    local function rule_card(x, y, i, r, col)
        local lines = K.wrap(GB.match_text(r), 13, RW - 24, 'semibold');
        if (#lines > 2) then lines = { lines[1], K.fit(table.concat(lines, ' ', 2), 13, RW - 24, 'semibold') }; end
        local conds = {};
        for _, cnd in ipairs(r.cond or {}) do conds[#conds + 1] = GB.cond_text(cnd, t); end
        local h = 30 + 18 * #lines + (#conds > 0 and 26 or 0) + 8;
        local c = add({ kind = 'rule', x = x, y = y, w = RW, h = h, col = col, i = i, r = r, lines = lines, conds = conds });
        return c;
    end
    local LX = 24;
    local trig = add({ kind = 'trigger', x = LX, y = 16, w = 220, h = 50, text = (lanes[1][1] == 'precast') and 'You cast a spell' or ((lanes[1][1] == 'ability') and 'You use an ability' or 'You stand, rest or fight') });
    local prev, prev_bottom = trig, nil;
    local y0 = 66 + 44;
    local colw = IND + RW + SGAP + SETW;
    local ww, wh = 0, 0;
    for li, ln in ipairs(lanes) do
        local key, title, sub = ln[1], ln[2], ln[3];
        local col = lane_col(key);
        local ox = land and (LX + (li - 1) * (colw + 40)) or LX;
        local oy = land and y0 or (prev_bottom and (prev_bottom + 52) or y0);
        local st = add({ kind = 'stage', x = ox, y = oy, w = STW, h = 44, col = col, title = title, sub = sub, key = key });
        -- the chain into this stage
        if (prev == trig) then
            edges[#edges + 1] = { pts = bez(LX + 18, 66, 0, 1, ox + 18, oy, 0, 1), col = col, label = sub, chain = true, lab = { LX + 18, 66 + 22 } };
        elseif (land) then
            edges[#edges + 1] = { pts = bez(prev.x + STW, prev.y + 22, 1, 0, ox, oy + 22, 1, 0), col = col, label = sub, chain = true, lab_at = 0.5 };
        else
            local pts = bez(prev.x, prev.y + 30, -1, 0, ox, oy + 14, 1, 0, 34, 34);
            local lx = 1e9; for _, p in ipairs(pts) do if (p[1] < lx) then lx = p[1]; end end
            edges[#edges + 1] = { pts = pts, col = col, label = sub, chain = true, lab = { lx, prev_bottom + (oy - prev_bottom) * 0.5 } };
        end
        local y = oy + 44 + 16;
        local set_bottom = oy + 44;
        local sx = ox + IND + RW + SGAP;
        local px, py = ox + 18, oy + 44;
        for i, r in ipairs(t.rules) do
            local hit = false;
            for _, m in ipairs(r.when) do if (m == key) then hit = true; end end
            if (hit) then
                local rc = rule_card(ox + IND, y, i, r, col);
                edges[#edges + 1] = { pts = bez(px, py, 0, 1, rc.x, rc.y + 19, 1, 0, math.min(60, (rc.y + 19 - py) * 0.7), 18), col = r.off and K.C.label3 or col };
                local names = {};
                if (r.weapons) then names[#names + 1] = (r.weapons == 'mode') and 'stance weapons' or r.weapons; end
                for _, s in ipairs(r.equip or {}) do names[#names + 1] = s; end
                local n = #names;
                local pyr = rc.y + 19;
                for k, nm in ipairs(names) do
                    local want = pyr - 15 + (k - 1 - (n - 1) / 2) * 34;
                    local sy = math.max(want, set_bottom + 4);
                    add({ kind = 'set', x = sx, y = sy, w = SETW, h = 28, name = nm, col = col });
                    set_bottom = sy + 28;
                    edges[#edges + 1] = { pts = bez(rc.x + RW, pyr, 1, 0, sx, sy + 14, 1, 0), col = col, dim = r.off, label = (#(r.cond or {}) > 0 and k == 1) and 'if' or nil, lab_at = 0.5 };
                end
                y = math.max(y + rc.h + 12, set_bottom + 6);
            end
        end
        local gy = math.max(y, set_bottom + 8);
        local g = add({ kind = 'ghost', x = ox + IND, y = gy, w = 120, h = 28, col = col, moment = key });
        edges[#edges + 1] = { pts = bez(px, py, 0, 1, g.x, gy + 14, 1, 0, math.min(60, (gy + 14 - py) * 0.7), 18), col = K.C.label3 };
        prev, prev_bottom = st, gy + 28;
        ww = math.max(ww, ox + colw + 24);
        wh = math.max(wh, gy + 28 + 24);
    end
    return cards, edges, ww, wh;
end

local function flow_tab(dl, z, x, y, w, h, t, job)
    local c = K.C;
    -- which lanes: a spell, idle and fight, abilities
    local zf = K.zone('##gb_flowpick', x, y, w - 150, 40);
    local items = {};
    for i, f in ipairs(FLOWS) do items[i] = f[1]; end
    local tp = K.segmented(dl, zf, x, y + 5, w - 150, 30, items, P.flow);
    if (tp and tp ~= P.flow) then P.flow = tp; P.zoom = nil; P.pan = nil; end
    local land = w > 760;
    local cards, edges, ww, wh = flow_layout(t, FLOWS[P.flow][2], land);
    local cy0 = y + 44;
    local ch = h - 44;
    local fit = math.min(1, math.min(w / ww, ch / wh));
    P.zoom = P.zoom or math.max(fit, math.min(1, w / ww));
    local zm = P.zoom;
    -- - / + / Fit
    local zb = K.zone('##gb_flowzoom', x + w - 146, y, 146, 40);
    local bx = x + w - 146;
    if (K.button(dl, zb, bx, y + 5, 34, 30, '-', 'gray', 16)) then P.zoom = math.max(0.4, zm - 0.15); end
    if (K.button(dl, zb, bx + 38, y + 5, 34, 30, '+', 'gray', 16)) then P.zoom = math.min(1.6, zm + 0.15); end
    if (K.button(dl, zb, bx + 76, y + 5, 70, 30, ('Fit %d%%'):format(math.floor(zm * 100 + 0.5)), 'plain', 13)) then P.zoom = fit; P.pan = { 0, 0 }; end
    zm = P.zoom;
    -- the canvas: pan by dragging (both ways)
    K.rect(dl, x, cy0, w, ch, c.grouped, 14);
    local zc = K.zone('##gb_flow', x, cy0, w, ch);
    P.pan = P.pan or { 0, 0 };
    if (zc.active and zc.moved) then P.pan[1] = P.pan[1] - zc.dx; P.pan[2] = P.pan[2] - zc.dy; end
    local maxx, maxy = math.max(0, ww * zm - w), math.max(0, wh * zm - ch);
    P.pan[1] = math.max(math.min(P.pan[1], maxx), 0);
    P.pan[2] = math.max(math.min(P.pan[2], maxy), 0);
    local ox = x + ((ww * zm < w) and (w - ww * zm) * 0.5 or -P.pan[1]);
    local oy = cy0 + ((wh * zm < ch) and 8 or -P.pan[2]);
    local function X(v) return ox + v * zm; end
    local function Y(v) return oy + v * zm; end
    K.clip(dl, x, cy0, w, ch);
    -- the dot grid
    local step = 20 * zm;
    if (step >= 8) then
        local gx0 = ox % step;
        for gx = x + gx0, x + w, step do for gy = cy0 + (oy - cy0) % step, cy0 + ch, step do K.rect(dl, gx, gy, 1.5, 1.5, c.sep, 0); end end
    end
    -- curves under the cards
    for _, e in ipairs(edges) do
        local pts = {};
        for k, p in ipairs(e.pts) do pts[k] = { X(p[1]), Y(p[2]) }; end
        curve(dl, pts, e.dim and K.fade(e.col, 0.45) or e.col, (e.chain and 2.4 or 1.8) * math.max(0.7, zm));
    end
    P.flow_rects = {};
    local fs = function (s) return math.max(6, s * zm); end
    for _, cd in ipairs(cards) do
        local cx, cy, cw, chh = X(cd.x), Y(cd.y), cd.w * zm, cd.h * zm;
        if (cx + cw > x and cx < x + w and cy + chh > cy0 and cy < cy0 + ch) then
            if (cd.kind == 'trigger') then
                K.rect(dl, cx, cy, cw, chh, K.fade(c.tint, 0.2), 14 * zm);
                K.stroke(dl, cx, cy, cw, chh, c.tint, 14 * zm, 1.5);
                K.text(dl, cx + 14 * zm, cy + 8 * zm, fs(10), c.tint, 'WHEN', 'bold');
                K.text(dl, cx + 14 * zm, cy + 22 * zm, fs(15), c.label, cd.text, 'semibold');
                port(dl, cx + 18 * zm, cy + chh, c.tint, 4 * zm);
            elseif (cd.kind == 'stage') then
                K.rect(dl, cx, cy, cw, chh, K.fade(cd.col, 0.22), 12 * zm);
                K.stroke(dl, cx, cy, cw, chh, cd.col, 12 * zm, 1.5);
                K.circle(dl, cx + 16 * zm, cy + 16 * zm, 5 * zm, cd.col);
                K.text(dl, cx + 30 * zm, cy + 7 * zm, fs(15), c.label, cd.title, 'bold');
                K.text(dl, cx + 30 * zm, cy + 26 * zm, fs(10), c.label2, K.fit(cd.sub, fs(10), cw - 36 * zm));
                port(dl, cx + 18 * zm, cy + chh, cd.col, 4 * zm);
            elseif (cd.kind == 'rule') then
                local r = cd.r;
                local pressed = hit(zc, 'press', cx, cy, cw, chh);
                K.rect(dl, cx, cy, cw, chh, pressed and c.fill or c.elevated, 12 * zm);
                K.stroke(dl, cx, cy, cw, chh, c.sep, 12 * zm, 1);
                K.rect(dl, cx, cy + 10 * zm, 3, 18 * zm, r.off and c.label3 or cd.col, 1.5);
                local _, kind = GB.match_text(r);
                K.text(dl, cx + 12 * zm, cy + 8 * zm, fs(10), c.label2, ('%d  %s'):format(cd.i, kind), 'bold');
                local gcol, g = group_bar(t, r);
                if (g) then local gl = K.fit(g.label or g.key, fs(9), cw * 0.45, 'semibold'); local gw = K.tw(gl, fs(9), 'semibold') + 12 * zm;
                    K.rect(dl, cx + cw - gw - 8 * zm, cy + 6 * zm, gw, 15 * zm, K.fade(gcol, 0.2), 7 * zm); K.text_c(dl, cx + cw - gw - 8 * zm, cy + 8 * zm, gw, fs(9), gcol, gl, 'semibold'); end
                local yy = cy + 24 * zm;
                for _, ln in ipairs(cd.lines) do K.text(dl, cx + 12 * zm, yy, fs(13), r.off and c.label3 or c.label, ln, 'semibold'); yy = yy + 18 * zm; end
                if (#cd.conds > 0) then
                    yy = yy + 4 * zm;
                    K.text(dl, cx + 12 * zm, yy + 3 * zm, fs(10), c.label2, 'and if');
                    local s = K.fit(table.concat(cd.conds, ', '), fs(10), cw - 60 * zm, 'semibold');
                    local sw = K.tw(s, fs(10), 'semibold') + 14 * zm;
                    K.rect(dl, cx + 44 * zm, yy, sw, 18 * zm, K.fade(c.orange, 0.2), 9 * zm);
                    K.text(dl, cx + 51 * zm, yy + 3 * zm, fs(10), c.orange, s, 'semibold');
                end
                port(dl, cx, cy + 19 * zm, cd.col, 4 * zm);
                if (#(r.equip or {}) > 0 or r.weapons) then port(dl, cx + cw, cy + 19 * zm, cd.col, 4 * zm); end
                P.flow_rects[cd.i] = { cx, cy, cw, chh };
                if (hit(zc, 'tap', cx, cy, cw, chh) and K.inside(zc.tap, x, cy0, w, ch)) then P.view = { kind = 'rule', i = cd.i }; K.scroll_reset('gb_rule'); end
            elseif (cd.kind == 'set') then
                K.rect(dl, cx, cy, cw, chh, K.fade(c.green, 0.18), chh * 0.5);
                K.stroke(dl, cx, cy, cw, chh, c.green, chh * 0.5, 1.2);
                K.text(dl, cx + 12 * zm, cy + (chh - fs(12)) * 0.5, fs(12), c.label, K.fit(cd.name, fs(12), cw - 20 * zm, 'semibold'), 'semibold');
                port(dl, cx, cy + chh * 0.5, c.green, 3.5 * zm);
                if (hit(zc, 'tap', cx, cy, cw, chh) and t.sets[cd.name]) then P.view = { kind = 'set', name = cd.name }; K.scroll_reset('gb_set'); end
            elseif (cd.kind == 'ghost') then
                K.stroke(dl, cx, cy, cw, chh, c.label3, chh * 0.5, 1.2);
                K.circle(dl, cx + 15 * zm, cy + chh * 0.5, 8 * zm, c.fill);
                K.glyph(dl, 'plus', cx + 15 * zm, cy + chh * 0.5, 16 * zm, c.label, 1.6);
                K.text(dl, cx + 30 * zm, cy + (chh - fs(12)) * 0.5, fs(12), c.label2, 'Add a rule', 'medium');
                if (hit(zc, 'tap', cx, cy, cw, chh)) then
                    local t2 = GB.copy(t);
                    local n = #t2.rules + 1;
                    t2.rules[n] = { id = 'u' .. os.time(), label = 'New rule', when = { cd.moment }, equip = {} };
                    if (save(t2, job, 'added a rule')) then P.view = { kind = 'rule', i = n }; end
                end
            end
        end
    end
    -- the labels on pills
    for _, e in ipairs(edges) do
        if (e.label) then
            local lx, ly;
            if (e.lab) then lx, ly = e.lab[1], e.lab[2]; else local p = e.pts[math.floor(#e.pts * (e.lab_at or 0.5)) + 1] or e.pts[#e.pts]; lx, ly = p[1], p[2]; end
            local s = e.label;
            local pw = K.tw(s, fs(11), 'semibold') + 14 * zm;
            K.rect(dl, X(lx) - pw * 0.5, Y(ly) - 10 * zm, pw, 20 * zm, c.grouped, 10 * zm);
            K.stroke(dl, X(lx) - pw * 0.5, Y(ly) - 10 * zm, pw, 20 * zm, K.fade(e.col, 0.6), 10 * zm, 1);
            K.text_c(dl, X(lx) - pw * 0.5, Y(ly) - fs(11) * 0.5, pw, fs(11), e.col, s, 'semibold');
        end
    end
    K.unclip(dl);
    P.flow_world = { ww = ww, wh = wh, zoom = zm, cards = cards };
end

-------------------------------------------------------------------------------- Try it
local function try_tab(dl, z, x, y, w, h, t, job)
    local c = K.C;
    local T = P.try;
    -- (no zone over another: ImGui gives a press to the first item under the finger. Each row has its own zone, cut
    -- to the visible list; a drag up or down on any of them scrolls the list, the frame after; the results below
    -- the controls have the list's zone)
    local s = K.scroll('gb_try');
    local off = math.max(0, math.min(s.y or 0, math.max(0, (P.try_total or 0) - h)));
    local zl = {};
    local function czone(id, zx, zy, zw, zh)
        local t0, t1 = math.max(zy, y), math.min(zy + zh, y + h);
        local z = K.zone(id, zx, t0, zw, math.max(0, t1 - t0));
        zl[#zl + 1] = z;
        return z;
    end
    local fired_rows = {};
    local ctl_foot;
    K.clip(dl, x, y, w, h);
    local cy = y - off;
    -- the action
    local zm = czone('##gb_try_m', x, cy, w, 38);
    local mt = K.segmented(dl, zm, x, cy + 4, w, 30, { 'Precast', 'Midcast', 'Idle', 'Engaged' }, T.moment);
    if (mt) then T.moment = mt; end
    cy = cy + 40;
    local function row(label, id, items, sel)
        K.text(dl, x + 2, K.vc(cy + 3, 28, 11), 11, c.label2, label, 'semibold');
        local lw = 70;
        local zr = czone('##gb_try_' .. id, x + lw, cy, w - lw, 34);
        local tp = chips(dl, zr, K.scroll('gb_try_' .. id), x + lw, cy + 3, w - lw, 28, items, sel, c.surface);
        cy = cy + 36;
        return tp;
    end
    local casting = T.moment <= 2;
    if (casting) then
        local sp = {};
        for i, x_ in ipairs(GB.SPELLS) do sp[i] = { label = x_[1] }; end
        local tp = row('Spell', 'spell', sp, T.spell);
        if (tp) then T.spell = tp; end
        local tp2 = row('Sky', 'sky', { { label = SKIES[1] }, { label = SKIES[2] }, { label = SKIES[3] } }, T.sky);
        if (tp2) then T.sky = tp2; end
    end
    -- toggles: each a chip that lights (several at once)
    local tg = {};
    for i, x_ in ipairs(t.toggles or {}) do tg[i] = { label = x_.label or x_.key, col = T.toggles[x_.key] and c.green or nil }; end
    if (#tg > 0) then
        K.text(dl, x + 2, cy + 8, 11, c.label2, 'Toggles', 'semibold');
        local zr = czone('##gb_try_tg', x + 70, cy, w - 70, 34);
        local cx = x + 70;
        local cxs = 0;
        local ztp = chips(dl, zr, K.scroll('gb_try_tg'), x + 70, cy + 3, w - 70, 28, (function ()
            local out = {};
            for i, x_ in ipairs(t.toggles) do out[i] = { label = (T.toggles[x_.key] and '* ' or '') .. (x_.label or x_.key) }; end
            return out;
        end)(), nil);
        if (ztp) then local k = t.toggles[ztp].key; T.toggles[k] = not T.toggles[k] or nil; end
        cy = cy + 36;
    end
    local mode = (t.modes or {})[1];
    if (mode) then
        local mv, sel = {}, 1;
        for i, v in ipairs(mode.values) do mv[i] = { label = v.label or v.key }; if (v.key == (T.mode or mode.default)) then sel = i; end end
        local tp = row(mode.label or mode.key, 'mode', mv, sel);
        if (tp) then T.mode = mode.values[tp].key; end
    end
    local sb = {};
    for i, j in ipairs(SUBS) do sb[i] = { label = j }; end
    local tps = row('Sub job', 'sub', sb, T.sub);
    if (tps) then T.sub = tps; end
    -- buffs the file tests, and MP
    local buffs, seen = {}, {};
    local function scan(list) for _, cnd in ipairs(list or {}) do if (cnd.k == 'buff' and not seen[cnd.name]) then seen[cnd.name] = true; buffs[#buffs + 1] = cnd.name; end if (cnd.c) then scan(type(cnd.c) == 'table' and cnd.c.k and { cnd.c } or cnd.c); end end end
    for _, rr in ipairs(t.rules) do scan(rr.cond); scan(rr.match); end
    local bi = {};
    for i, b in ipairs(buffs) do bi[i] = { label = (T.buffs[b] and '* ' or '') .. b }; end
    bi[#bi + 1] = { label = (T.low_mp and '* ' or '') .. 'MP under 50%' };
    local tpb = row('You', 'buffs', bi, nil);
    if (tpb) then if (tpb > #buffs) then T.low_mp = not T.low_mp; else local b = buffs[tpb]; T.buffs[b] = not T.buffs[b] or nil; end end
    -- the engine's answer
    local sp = GB.SPELLS[T.spell] or GB.SPELLS[1];
    local el = sp[3];
    local moments = { 'precast', 'midcast', 'idle', 'engaged' };
    local modes = {};
    if (mode) then modes[mode.key] = T.mode or mode.default; end
    local R = GB.try(t, { job = job, sub = SUBS[T.sub], spell = sp, moment = moments[T.moment], toggles = T.toggles, modes = modes,
        day = (T.sky <= 2) and el or 'None', weather = (T.sky == 1) and el or 'None', dist = 4, mpp = T.low_mp and 40 or 80, buffs = T.buffs });
    P.last_try = R;
    ctl_foot = cy;
    cy = cy + 6;
    if (R.err) then K.text(dl, x + 4, cy, 13, c.red, K.fit('The engine said: ' .. R.err, 13, w - 8)); cy = cy + 24; end
    local fcol = {};
    local cols = rule_cols();
    for k, f in ipairs(R.fired or {}) do fcol[f[1]] = cols[(k - 1) % #cols + 1]; end
    K.section_header(dl, x + 4, cy, "What you'd wear");
    K.text_r(dl, x + w - 4, cy, 11, c.label3, K.fit('colour: the rule that put it on', 11, w * 0.5));
    cy = cy + 18;
    local gw = (w - 3 * 6) / 4;
    for i, slot in ipairs(GB.SLOTS) do
        local col, row_ = (i - 1) % 4, math.floor((i - 1) / 4);
        local gx, gy = x + col * (gw + 6), cy + row_ * 46;
        local v = R.worn and R.worn[slot];
        local src = R.src and R.src[slot];
        local sc = src and fcol[src] or nil;
        K.rect(dl, gx, gy, gw, 40, sc and K.fade(sc, 0.16) or c.grouped, 9);
        if (sc) then K.rect(dl, gx, gy + 6, 3, 28, sc, 1.5); end
        K.text(dl, gx + 8, gy + 4, 9, c.label3, GB.SLOT_LABEL[slot]:upper(), 'semibold');
        K.text(dl, gx + 8, gy + 19, 11, v and c.label or c.label3, K.fit(v and GB.item_name(v) or '-', 11, gw - 14, 'semibold'), 'semibold');
        if (src) then K.text_r(dl, gx + gw - 6, gy + 4, 9, sc or c.label2, tostring(src), 'semibold'); end
    end
    cy = cy + 4 * 46 + 8;
    K.section_header(dl, x + 4, cy, ('Fired, in order (%d)'):format(#(R.fired or {})));
    cy = cy + 20;
    for k, f in ipairs(R.fired or {}) do
        local i, r = f[1], f[2];
        local fc = fcol[i];
        K.rect(dl, x, cy, w, 34, c.grouped, 10);
        K.circle(dl, x + 16, cy + 17, 9, fc);
        K.text_c(dl, x + 7, K.vc(cy, 34, 10) - 0.5, 18, 10, K.on(fc), tostring(i), 'bold');
        K.text(dl, x + 32, K.vc(cy, 34, 13), 13, c.label, K.fit(r.label or r.id, 13, w * 0.5, 'semibold'), 'semibold');
        K.text_r(dl, x + w - 10, K.vc(cy, 34, 11), 11, c.label2, K.fit(rule_sets(r), 11, w * 0.42));
        fired_rows[#fired_rows + 1] = { i, cy };
        cy = cy + 38;
    end
    K.section_header(dl, x + 4, cy + 4, ("Didn't fire (%d)"):format(#(R.skipped or {})));
    cy = cy + 24;
    for _, sk in ipairs(R.skipped or {}) do
        local i, r, why = sk[1], sk[2], sk[3];
        K.rect(dl, x, cy, w, 32, c.grouped, 10);
        K.text(dl, x + 10, K.vc(cy, 32, 12), 12, c.label3, tostring(i), 'semibold');
        K.text(dl, x + 32, K.vc(cy, 32, 12), 12, c.label2, K.fit(r.label or r.id, 12, w * 0.42, 'semibold'), 'semibold');
        K.text_r(dl, x + w - 10, K.vc(cy, 32, 11), 11, c.label3, K.fit(GB.why_text(t, r, why), 11, w * 0.5));
        cy = cy + 35;
    end
    P.try_total = cy + off - y + 10;
    K.unclip(dl);
    local zs = czone('##gb_try', x, ctl_foot, w, y + h - ctl_foot);
    local zd = zs;
    for _, z in ipairs(zl) do if ((z.active or z.released) and z.axis == 'y') then zd = z; end end
    K.scroll_apply(s, zd, 'y', P.try_total - h);
    for _, fr in ipairs(fired_rows) do
        if (hit(zs, 'tap', x, fr[2], w, 34)) then P.view = { kind = 'rule', i = fr[1] }; K.scroll_reset('gb_rule'); end
    end
end

-------------------------------------------------------------------------------- Save as set (from the Equipment drawer, or the Sets tab)
-- into: a set to fill (nil: a new one). Asks the engine; after 2 s without its answer, the names (augments flagged).
function P.save_worn(into, job, easy)
    job = job or job_now(nil);
    P.pending_capture = { at = K.now or os.clock(), into = into, job = job, easy = easy };
    if (not GB.capture_request(os.time())) then P.pending_capture.at = P.pending_capture.at - 3; end   -- (r17n: nothing to ask: the names now)
    P.tab = 1;
    say('Reading what you wear...');
end
local function capture_step(t, job)
    local pc = P.pending_capture;
    if (pc == nil) then return; end
    local got = GB.capture_poll();
    local unsure = {};
    if (got == nil and (K.now or os.clock()) - pc.at > 2) then
        local by = GB.worn_by_name(P.sim and P.sim.worn or function (g) local ok, w = pcall(G.worn, g); if (ok and w) then return { name = w.name, aug = w.it and w.it.aug }; end end);
        got, unsure = { items = by.items }, by.unsure;
        GB.capture_at = nil;
    end
    if (got == nil) then return; end
    P.pending_capture = nil;
    local n_ = 0; for _ in pairs(unsure) do n_ = n_ + 1; end
    if (pc.easy) then
        -- (the Simple view: the set and its rule in one save; the page stays where it is)
        local e = GB.EASY[pc.easy];
        local pieces = 0; for _ in pairs(got.items or {}) do pieces = pieces + 1; end
        if (save(GB.easy_put(t, pc.easy, got.items, job), job, e.title:lower() .. ' set')) then
            if (n_ > 0) then say(n_ .. ' augmented item(s) saved by name only: turn gear swaps on, then Save again to keep their augments.', 'bad');
            else say(('Saved %s: %d pieces.'):format(e.title:lower(), pieces), 'ok'); end
            K.haptic('medium');
        end
        return;
    end
    if (t == nil) then t = { format = 1, job = job, sets = {}, rules = {} }; end
    local t2 = GB.copy(t);
    local name = pc.into or GB.free_name(t2, 'Worn');
    local old = t2.sets[name];
    t2.sets[name] = { tags = old and old.tags or {}, items = got.items };
    local n = 0; for _ in pairs(unsure) do n = n + 1; end
    if (save(t2, job, (pc.into and 'filled ' or 'new set ') .. name)) then
        P.view = { kind = 'set', name = name };
        if (n > 0) then say(n .. ' augmented item(s) saved by name only: the builder was not running to read their augments.', 'bad');
        elseif (pc.into == nil) then say('Saved as ' .. name .. '. Rename it, then pick when to wear it.', 'ok'); end
    end
end

P.capture_step = capture_step;   -- (r17n: tools/fullui_preview/check_gbwalk.lua walks it headless)

-------------------------------------------------------------------------------- (easy) the Simple view: the first screen
-- One card per situation the job needs (GB.EASY_JOB): "put the gear on, tap Save". Save makes the set from what is
-- worn and the rule that puts it on (GB.easy_put); the switch at the top turns Gear Builder on and off; a short
-- walkthrough the first time; Advanced (the four tabs) at the bottom.
P.mode = 'easy';      -- 'easy' | 'adv'
P.easy_all = false;   -- More situations shown
P.tut = nil;          -- the walkthrough's page (nil: shown when not seen; false: closed)
local TUT = {
    { 'shield', 'Gear Builder swaps your gear for you',
      'Fight, and it puts on your fighting gear. Stop, and your idle gear comes back. You set it up once.' },
    { 'slot_body', 'Put it on, then tap Save',
      'Each card is one situation. Put on what you want for it (Equipment), come back, tap Save on that card. That is all.' },
    { 'power', 'Then turn it on',
      'When your sets are saved, tap Turn on at the top. Turn off gives you back your own %s.lua, untouched.' },
    { 'sync', 'Change it any time',
      'Save again to replace a set. Undo takes back the last save. Advanced, at the bottom, has every detail.' },
};
local function tut_close()
    P.tut = false;
    if (P.sim == nil) then GB.mark_easy_seen(); else GB.easy_seen_mem = true; end
    K.haptic('light');
end
local function easy_tutorial(dl, x, y, w, h, job)
    local c = K.C;
    local i = math.max(1, math.min(#TUT, P.tut or 1));
    local s = TUT[i];
    local body = s[3]:find('%%s') and s[3]:format(job or 'job') or s[3];
    local tl = K.wrap(s[2], 17, w - 40, 'semibold');
    local bl = K.wrap(body, 13, w - 40);
    local need = 106 + #tl * 22 + 6 + #bl * 18 + 80;   -- (the card hugs its words)
    local ch = math.max(170, math.min(h - 8, need));
    local cy = y + 6;
    card(dl, x, cy, w, ch, 16);
    local small = ch < need;
    K.text(dl, x + 16, cy + 12, 12, c.label2, ('Quick tour, %d of %d'):format(i, #TUT), 'semibold');
    local gy = cy + (small and 46 or 62);
    if (not small) then K.circle(dl, x + w * 0.5, gy, 30, K.fade(c.tint, 0.16)); K.glyph(dl, s[1], x + w * 0.5, gy, 34, c.tint); end
    local ty = small and (cy + 36) or (gy + 44);
    for k, l in ipairs(tl) do K.text_c(dl, x, ty + (k - 1) * 22, w, 17, c.label, l, 'semibold'); end
    ty = ty + #tl * 22 + 6;
    local room = math.max(1, math.floor((cy + ch - 56 - ty) / 18));
    for k = 1, math.min(#bl, room) do K.text_c(dl, x, ty + (k - 1) * 18, w, 13, c.label2, bl[k]); end
    -- dots, then Skip and Next
    local by = cy + ch - 46;
    for k = 1, #TUT do K.circle(dl, x + w * 0.5 + (k - (#TUT + 1) * 0.5) * 14, by - 10, 3.5, k == i and c.tint or c.fill); end
    local zb = K.zone('##gb_tut', x, by, w, 42);
    local bw = (w - 40) / 2;
    if (i < #TUT and K.button(dl, zb, x + 14, by + 2, bw, 36, 'Skip', 'gray', 14)) then tut_close(); end
    if (i > 1 and i == #TUT and K.button(dl, zb, x + 14, by + 2, bw, 36, 'Back', 'gray', 14)) then P.tut = i - 1; end
    if (K.button(dl, zb, x + w - 14 - bw, by + 2, bw, 36, i < #TUT and 'Next' or 'Got it', 'filled', 14)) then
        if (i < #TUT) then P.tut = i + 1; K.haptic('light'); else tut_close(); end
    end
end

-- the switch: one card, one button, plain words (GB.live underneath)
local SW_H = 60;
local function easy_switch(dl, x, y, w, t, job, nsaved)
    local c = K.C;
    local L = P.live_sim or GB.live(job, G.now());
    local st, col, title, sub, lab, act, style;
    if (L.state == 'builder') then
        st, col, title, sub, lab, act, style = 'on', c.green, 'Gear swaps are on', 'Gear Builder changes your ' .. job .. ' gear for you.', 'Turn off', 'off', 'gray';
    elseif (L.state == 'wait') then
        st, col, title, sub = 'wait', c.label3, 'One moment...', (L.state == 'wait' and L.text) or '';
    elseif (nsaved == 0) then
        st, col, title, sub, lab, act, style = 'none', c.label3, 'Gear swaps are off', 'Save a set below first, then turn it on.', 'Turn on', 'first', 'gray';
    elseif (L.col == 'red') then
        st, col, title, sub, lab, act, style = 'bad', c.red, 'Gear swaps need a look', L.text or '', L.act_label or 'Try again', L.act or 'load', 'filled';
    else
        local sw = GB.switched(job);
        st, col, title = 'off', c.orange, 'Gear swaps are off';
        sub = sw and 'Set to on, but not running yet.' or 'Your gear does not change by itself yet.';
        lab, act, style = 'Turn on', sw and 'load' or 'on', 'filled';
    end
    card(dl, x, y, w, SW_H - 6, 14);
    K.circle(dl, x + 18, y + (SW_H - 6) * 0.5, 6, col);
    local bw = lab and math.min(K.tw(lab, 14, 'semibold') + 28, w * 0.4) or 0;
    local tw = w - 34 - (bw > 0 and bw + 12 or 0);
    K.text(dl, x + 32, y + 9, 15, c.label, K.fit(title, 15, tw, 'semibold'), 'semibold');
    K.text(dl, x + 32, y + 30, 12, c.label2, K.fit(sub, 12, tw));
    if (lab) then
        local zb = K.zone('##gb_switch', x + w - bw - 8, y, bw + 8, SW_H - 6);
        if (K.button(dl, zb, x + w - bw - 8, y + 9, bw, SW_H - 24, K.fit(lab, 14, bw - 12, 'semibold'), style, 14)) then
            if (act == 'first') then say('Save at least one set first: put the gear on, then tap Save on its card.', 'bad');
            else
                local ok, why = GB.act(act, job, G.now());
                if (ok) then say(act == 'off' and ('Turning off: your own ' .. job .. '.lua comes back.') or 'Turning on...', 'ok');
                else say('Not done: ' .. tostring(why), 'bad'); end
            end
        end
    end
    return st;
end

local EC_H = 104;
local function easy_card(dl, zs, x, cy, w, key, s, num, next_one, t, job, clip_y, clip_h)
    local c = K.C;
    local e = GB.EASY[key];
    local ch = EC_H - 8;
    card(dl, x, cy, w, ch, 14);
    if (next_one) then K.stroke(dl, x + 0.5, cy + 0.5, w - 1, ch - 1, c.tint, 14, 1.5); end
    local ncx, ncy = x + 24, cy + 25;
    local covered = (not s.saved) and #s.others > 0;   -- (the player's own rules already do it: that counts as set up)
    if (s.saved) then K.circle(dl, ncx, ncy, 13, c.green); K.glyph(dl, 'check', ncx, ncy, 24, K.on(c.green), 2.4);
    elseif (covered) then K.circle(dl, ncx, ncy, 13, K.fade(c.green, 0.25)); K.glyph(dl, 'check', ncx, ncy, 24, c.green, 2.4);
    else K.circle(dl, ncx, ncy, 13, next_one and c.tint or c.fill); K.text_c(dl, ncx - 13, K.vc(ncy - 13, 26, 14), 26, 14, next_one and K.on(c.tint) or c.label, tostring(num), 'semibold'); end
    local bw = math.min(104, w * 0.3);
    local tx = x + 46;
    local tw = w - 46 - bw - 20;
    K.text(dl, tx, cy + 12, 15, c.label, K.fit(e.title, 15, tw, 'semibold'), 'semibold');
    local lines = K.wrap(e.hint, 12, tw);
    K.text(dl, tx, cy + 33, 12, c.label2, lines[1] or '');
    if (lines[2]) then K.text(dl, tx, cy + 48, 12, c.label2, K.fit(table.concat(lines, ' ', 2), 12, tw)); end
    local stat, scol;
    if (s.saved) then stat, scol = ('Saved: %d pieces. Tap to see them.'):format(s.pieces), c.green;
    elseif (covered) then stat, scol = 'Set up by your own rules (' .. GB.short_list(s.others) .. ').', c.green;
    elseif (s.set_only) then stat, scol = 'Set saved, not worn yet: tap Save.', c.orange;
    else stat, scol = next_one and 'Put the gear on, then tap Save.' or 'Not saved yet.', next_one and c.tint or c.label3; end
    K.text(dl, tx, cy + 70, 12, scol, K.fit(stat, 12, w - 46 - 12, s.saved and 'semibold' or nil), s.saved and 'semibold' or nil);
    -- Save (and Try on once saved)
    local busy = P.pending_capture ~= nil;
    local mine = busy and P.pending_capture.easy == key;
    local bx = x + w - bw - 10;
    local cover = covered;
    local ak = 'gb_easy_' .. key;
    local lab = mine and 'Reading...' or (cover and (is_armed(ak) and 'Sure?' or 'Replace')) or (s.saved and 'Save again' or 'Save');
    if (K.button(dl, zs, bx, cy + 12, bw, 36, lab, (next_one and not busy) and 'filled' or 'gray', 14) and not busy) then
        if (not cover or armed(ak)) then P.save_worn(e.set, job, key);
        else say('Tap Sure? to save what you wear now: it goes over your own rules for ' .. e.title:lower() .. '.', 'ok'); end
    end
    if (s.saved and K.button(dl, zs, bx, cy + 54, bw, 30, 'Try on', 'gray', 13)) then
        local L = P.live_sim or GB.live(job, G.now());
        if (GB.cmd and L.state == 'builder') then pcall(GB.cmd, GB.equip_line(e.set)); say('Putting on ' .. e.set .. '.');
        else say('Turn gear swaps on first (top of this page), then Try on.', 'bad'); end
    end
    -- the card itself (left of the buttons): a saved set opens in the set editor
    if (s.saved and hit(zs, 'tap', x, cy, w - bw - 20, ch) and K.inside(zs.tap, x, clip_y, w, clip_h)) then
        P.view = { kind = 'set', name = e.set };
        K.scroll_reset('gb_set');
    end
end

local function easy_view(dl, x, top, w, h, t, job, err)
    local c = K.C;
    local y1 = top + h;
    -- the walkthrough, the first time (per character), or from How it works
    if (P.tut == nil and not GB.easy_seen()) then P.tut = 1; end
    if (P.tut) then easy_tutorial(dl, x, top, w, h, job); return; end
    if (err) then
        local zb = K.zone('##gb_easy_err', x, top, w, 150);
        card(dl, x, top + 6, w, 96, 14);
        K.glyph(dl, 'info', x + 22, top + 30, 20, c.red);
        K.text(dl, x + 42, top + 18, 15, c.label, 'This file has a problem', 'semibold');
        local l = K.wrap(GB.plain(err), 12, w - 56);
        for k = 1, math.min(3, #l) do K.text(dl, x + 42, top + 40 + (k - 1) * 16, 12, c.label2, l[k]); end
        local bw = (w - 8) / 2;
        if (GB.has_prev(job) and K.button(dl, zb, x, top + 110, bw, 36, 'Undo last save', 'filled', 14)) then
            local ok, e = GB.revert(job); say(ok and 'Went back to the file before the last save.' or ('Undo: ' .. tostring(e)), ok and 'ok' or 'bad');
        end
        if (K.button(dl, zb, x + bw + 8, top + 110, bw, 36, 'Advanced', 'gray', 14)) then P.mode = 'adv'; end
        return;
    end
    local keys = GB.easy_keys(job, P.easy_all);
    local states, nsaved, nxt = {}, 0, nil;
    for i, k in ipairs(keys) do
        states[i] = GB.easy_state(t, k);
        if (states[i].saved or #states[i].others > 0) then nsaved = nsaved + 1; elseif (nxt == nil) then nxt = i; end
    end
    easy_switch(dl, x, top + 4, w, t, job, nsaved);
    local ly = top + 4 + SW_H + 2;
    -- (an empty file) another character's rules for this job as a start
    local others = (t == nil) and (GB.others(job) or {}) or {};
    if (P.others_sim and t == nil) then others = P.others_sim; end
    local pre = (#others > 0) and 44 or 0;
    if (pre > 0) then
        local o = others[1];
        local zo = K.zone('##gb_easy_copy', x, ly, w, 40);
        if (K.button(dl, zo, x, ly, w, 36, K.fit(('Copy %s\'s %s sets as a start'):format(o.who, job), 14, w - 20, 'semibold'), 'gray', 14)) then
            local ok, e = GB.copy_from(job, o.path);
            if (ok) then say(('Copied %s\'s %s rules. Their gear may not be yours: check each card.'):format(o.who, job), 'ok'); else say('Not copied: ' .. tostring(e), 'bad'); GB.load(job, true); end
        end
        ly = ly + pre;
    end
    K.section_header(dl, x + 4, ly + 2, ('Your %s sets'):format(job));
    local prog = ('%d of %d set up'):format(nsaved, #keys);
    K.text_r(dl, x + w - 4, ly + 4, 12, nsaved == #keys and c.green or c.label2, prog, 'semibold');
    ly = ly + 24;
    local foot = 44 + 52;
    local total = #keys * EC_H + foot;
    local vh = y1 - ly;
    local zs = K.zone('##gb_easy', x, ly, w, vh);
    local sc = K.scroll('gb_easy');
    local off = K.scroll_apply(sc, zs, 'y', total - vh);
    K.clip(dl, x - 2, ly, w + 4, vh);
    for i, k in ipairs(keys) do
        local cy = ly + (i - 1) * EC_H - off;
        if (cy + EC_H > ly and cy < y1) then easy_card(dl, zs, x, cy, w, k, states[i], i, i == nxt, t, job, ly, vh); end
    end
    local fy = ly + #keys * EC_H - off;
    if (fy < y1) then
        local more = P.easy_all and 'Fewer situations' or 'More situations';
        if (K.button(dl, zs, x, fy, w, 36, more, 'gray', 14)) then P.easy_all = not P.easy_all; end
        local bw = (w - 8) / 2;
        if (K.button(dl, zs, x, fy + 44, bw, 36, 'How it works', 'gray', 14)) then P.tut = 1; end
        if (K.button(dl, zs, x + bw + 8, fy + 44, bw, 36, 'Advanced', 'gray', 14)) then P.mode = 'adv'; P.view = nil; K.haptic('light'); end
    end
    K.unclip(dl);
end

-------------------------------------------------------------------------------- the page (r17i: on the one page frame)
-- spec: the frame's title bar is the page's nav (a sub-view's Back and title), its tabs the four tabs (none in a
-- sub-view); draw: the bar (job, state, Undo) and the tab or sub-view in the body; handle: Back pops a sub-view
local NAV = 42;   -- (the sub-views' old in-page nav row: they are drawn that much higher, the frame has their Back)
function P.spec(ctx)
    local v, ni = P.view, P.navinfo;
    if (v and ni) then return { title = ni.title or 'Gear Builder', back = ni.back or 'Back', want_h = 9999 }; end
    if (P.mode == 'easy') then return { title = 'Gear Builder', back = 'Menu', want_h = 9999 }; end
    return { title = 'Advanced', back = 'Gear Builder', tabs = TABS, tab = P.tab, want_h = 9999 };
end

function P.handle(ctx, pg)
    if (pg.close) then return 'close'; end
    if (pg.tab and pg.tab ~= P.tab and P.view == nil and P.mode ~= 'easy') then P.tab = pg.tab; end
    if (pg.back) then
        if (P.view ~= nil) then
            local to = P.navinfo and P.navinfo.to;
            P.view = to or nil;
            P.navinfo = nil;
            K.haptic('light');
            return nil;
        end
        if (P.mode ~= 'easy') then P.mode = 'easy'; K.haptic('light'); return nil; end   -- (Advanced: Back is the Simple view)
        return 'menu';
    end
    return nil;
end

-- (r17n) a set's name: typed in iOS's bar as a field (xi_ui_compose 'setname': handed back here, never sent)
function P.ask_name(ctx, name)
    P.renaming = name;
    if (ctx and ctx.compose) then ctx.compose('/fullui setname '); else say('Typing is not available here.', 'bad'); end
end
function P.named(ctx, text)
    local old = P.renaming;
    P.renaming = nil;
    local t, job = P.data(ctx);
    if (old == nil or t == nil) then return false; end
    local t2, new = GB.rename_set(t, old, text);
    if (t2 == nil) then say('Not renamed: ' .. tostring(new), 'bad'); return false; end
    if (save(t2, job, 'renamed ' .. old .. ' to ' .. new)) then
        if (P.view and P.view.kind == 'set' and P.view.name == old) then P.view.name = new; end
        return true;
    end
    return false;
end
-- (r17n) every frame from fullui's refresh, the page open or not: a job switched on gets its /lac load GearBuilder
-- after a job change (GB.tick); and every chat line: what LuAshitacast and the engine say (GB.on_line)
local tick_at = -1;
function P.tick(ctx)
    local now = G.now();   -- (wall time: os.clock is CPU time on the phone)
    if (now - tick_at < 0.25 and now >= tick_at) then return; end   -- (four times a second is enough; GB.tick keeps its own pace)
    tick_at = now;
    GB.cmd = GB.cmd or function (s) if (G.cmd) then G.cmd(s); end end;
    -- (the party read fullui's refresh already made: no player read of its own every frame)
    local me = ctx and ctx.party and ctx.party[1];
    local job = P.sim and P.sim.job or (me and me.job ~= '' and me.job) or nil;
    if (job) then locate(ctx); end
    GB.tick(job, now);
end
function P.on_line(text) return GB.on_line(text, G.now()); end

local function draw_body(ctx, dl, pg)
    GB.cmd = GB.cmd or function (s) if (G.cmd) then G.cmd(s); end end;
    P.ctx = ctx;
    local m = 10;
    local x, wd = pg.x + m, pg.w - 2 * m;
    local y0, h = pg.y, pg.h;
    local t, job, err = P.data(ctx);
    capture_step(t, job);
    t, job, err = P.data(ctx);
    -- (no page-wide zone: ImGui gives a press to the first item under the finger. Each region makes its own.)
    local z = K.zone('##gb_bar', x, y0, wd, BAR);
    bar(dl, z, x, y0, wd, t, job, err);
    local top = y0 + BAR + 2;
    if (P.mode == 'easy' and P.view == nil) then
        P.navinfo = nil;
        if (job == nil) then K.empty(dl, x, top + 10, wd, 160, 'shield', 'Gear Builder', 'Log in with a character to set up gear.'); return; end
        easy_view(dl, x, top, wd, y0 + h - top - 4, t, job, err);
        return;
    end
    -- (r17n) what runs for this job now, and its one button: on the tabs and the empty state (a sub-view has its room)
    if (job and (t == nil or P.view == nil)) then live_row(dl, x, top, wd, t, job); top = top + LIVE_H; end
    if (t == nil) then
        P.view, P.navinfo = nil, nil;
        -- (a short body, the keyboard up: the card and its button closer together, the button always inside the body)
        local others = (job and not err) and GB.others(job) or {};
        if (P.others_sim) then others = P.others_sim; end
        local eh = math.max(90, math.min(160, y0 + h - top - 70 - #others * 44));
        K.empty(dl, x, top + 10, wd, eh, 'shield', job and ('No Gear Builder rules for ' .. job) or 'Gear Builder',
            err and ('The file does not check out: ' .. GB.plain(err)) or 'Save what you wear as your first set, then pick when to wear it.');
        local nb = (job and not err) and (2 + #others) or 0;
        local byb = math.min(top + eh + 20, y0 + h - 42 - math.max(0, nb - 1) * 44);
        local zb = K.zone('##gb_start', x, byb, wd, 40 + math.max(0, nb - 1) * 44);
        -- (r17n) the first set straight from what is worn (the file is made with it); an empty file; another character's
        local busy = P.pending_capture ~= nil;
        if (job and not err and byb >= top and K.button(dl, zb, x + wd * 0.2, byb, wd * 0.6, 38, busy and 'Reading what you wear...' or 'New set from what you wear', busy and 'gray' or 'filled', 14) and not busy) then
            P.save_worn(nil, job);
        end
        if (job and not err and byb + 44 >= top and K.button(dl, zb, x + wd * 0.2, byb + 44, wd * 0.6, 38, 'Start an empty file', 'gray', 14)) then
            save({ format = 1, job = job, char = '', source = "started in Full UI's Gear Builder", sets = {}, rules = {} }, job, 'started ' .. job);
        end
        -- (r17n) another character's rules for this job as a start (a copy here; theirs untouched)
        for k, o in ipairs(others) do
            local oy = byb + (k + 1) * 44;
            if (oy >= top and K.button(dl, zb, x + wd * 0.2, oy, wd * 0.6, 38, K.fit(('Copy %s\'s %s rules'):format(o.who, job), 14, wd * 0.6 - 16, 'semibold'), 'gray', 14)) then
                local ok, e = GB.copy_from(job, o.path);
                if (ok) then say(('Copied %s\'s %s rules. Their gear may not be yours: check the sets.'):format(o.who, job), 'ok'); else say('Not copied: ' .. tostring(e), 'bad'); GB.load(job, true); end
            end
        end
        return;
    end
    local bh = y0 + h - top - 4;
    local v = P.view;
    if (v) then
        local fn = ({ set = set_editor, item = item_picker, compare = compare_view, rule = rule_sheet, add_cond = add_cond, add_set = add_set, match = match_pick })[v.kind];
        if (fn) then
            -- (the sub-view keeps its own y + 42 offsets: it starts NAV higher, its nav row is the frame's title bar)
            K.clip(dl, x - m, top, wd + 2 * m, bh + 4);
            fn(dl, z, x, top - NAV, wd, bh + NAV, t, job);
            K.unclip(dl);
            return;
        end
        P.view = nil;
    end
    P.navinfo = nil;
    if (P.tab == 1) then sets_tab(dl, z, x, top, wd, bh, t, job);
    elseif (P.tab == 2) then rules_tab(dl, z, x, top, wd, bh, t, job);
    elseif (P.tab == 3) then flow_tab(dl, z, x, top, wd, bh, t, job);
    else try_tab(dl, z, x, top, wd, bh, t, job); end
end

-- every tap target on the page cut to its zone while it draws (K.button, K.list ... too): on the frame the page draws
-- in the drawer's own draw list, no child window clips it, and a row half under the body's edge must not be hit there
function P.draw(ctx, dl, pg)
    local kh = K.hit;
    K.hit = function (z, what, x, y, w, h) return cut_hit(kh, z, what, x, y, w, h); end
    local ok, err = pcall(draw_body, ctx, dl, pg);
    K.hit = kh;
    if (not ok) then error(err, 0); end
end

return P;
