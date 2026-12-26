--[[ xi_pg_roe.lua (12-11e roe2): Full UI's own Records of Eminence page, on the one page frame (xi_ui_page's protocol:
spec / draw / handle), reached from the Menu's "Records of Eminence" (Customize: "Records of Eminence: Full UI page /
the game's window"; our page by default, the game's window whenever its objectives are not read). The game's own
window (xi_ui_roe, Step 0: its menus, driven) is always one tap away: the action bar's "The game's window".

  Active     the limited-time objective on top (it changes every 4 hours, JST); Sparks and Unity Accolades against
             their caps (a warning near the cap); the set objectives (up to 30): name, category chip, progress n / goal,
             the reward; Remove asks first (a card: Remove / Cancel), always.
  Browse     the game's own category tree (top level as chips, its sub-categories as sections), each row: a tick when
             done, a repeat mark, the reward, Set (greyed with the reason: the slots full, set already, done and not
             repeatable, a prerequisite not done); one that counts in another zone is shown and marked so.
             Filters: Not done, Repeatable, Sparks, EXP, CP.
  Suggested  (on Browse) from the game's data only: one-time objectives not done whose prerequisites are done, best
             reward first. Never a walkthrough of ours.

Data: xi_ui_roelive (the server's own packets, checked hard) and xi_pg_roe_dat (the game's DATs). A part that is not
read says "Not read on this build" with a button to the game's window; never a number of ours.
Set / Remove: xi_ui_roelive.set / .remove (one packet a confirmed tap, the one sender's 'roe' lane, validated against
the live state; /fullui roe packets off: the game's window instead). --]]
local K = require('xi_ui_ios');
local function opt(name) local ok, m = pcall(require, name); if (ok and type(m) == 'table') then return m; end return nil; end
local RL = require('xi_ui_roelive');
local RT = require('xi_ui_roetrack');

local M = { tab = 1, top = 1, filters = {}, confirm = nil, asked = {}, last = nil, go_game = false, go_close = false, note = nil };
M.TABS = { 'Active', 'Browse' };
M.SLOTS = RL.SLOTS;
M.SPARKS_CAP, M.ACCOLADES_CAP = 99999, 99999;
M.NEAR = 0.9;
M.NOT_READ = 'Not read on this build \226\128\147 the game\'s window';
M.FILTERS = { { key = 'notdone', label = 'Not done' }, { key = 'rep', label = 'Repeatable' }, { key = 'sparks', label = 'Sparks' },
    { key = 'exp', label = 'EXP' }, { key = 'cp', label = 'CP' } };
M.src, M.DB, M.TOP = nil, {}, {};

local function commas(n) local s = tostring(math.floor(n or 0)); local r; repeat s, r = s:gsub('^(%d+)(%d%d%d)', '%1,%2'); until r == 0; return s; end
M.commas = commas;
local function rec(id) return M.DB[id]; end
local function active_set() local s = {}; for _, a in ipairs((M.src and M.src.active) or {}) do s[a.id] = a; end return s; end

-- the live state into M.src / M.DB (each frame: RL keeps it, nothing is decoded twice)
function M.refresh()
    local DB = RL.db();
    if (DB == nil) then M.src, M.DB, M.TOP = nil, {}, {}; return; end
    if (M.db_was ~= DB) then M.db_was, M.ids_by_top, M.sug = DB, nil, nil; end
    M.DB, M.TOP = DB.obj, DB.top;
    local s = RL.state();
    M.src = { active = s.active, timed = s.timed, done = s.done, sparks = s.sparks, accolades = s.accolades, parts = s.parts, state = s };
end

function M.my_zone()
    local G = opt('xi_ui_game');
    if (G and G.party) then
        local ok, p = pcall(G.party);
        local z = ok and type(p) == 'table' and p[1] and tonumber(p[1].zone) or nil;
        if (z and z > 0) then return z; end
    end
    return nil;
end
function M.elsewhere(r)
    if (r == nil or r.zone == nil) then return false; end
    local z = M.my_zone();
    return z ~= nil and z ~= r.zone;
end

function M.reward(r)
    if (r == nil) then return ''; end
    local n, t = r.nums, {};
    if ((n[3] or 0) > 0) then t[#t + 1] = commas(n[3]) .. ' sparks'; end
    if ((n[4] or 0) > 0) then t[#t + 1] = commas(n[4]) .. ' EXP'; end
    if ((n[5] or 0) > 0) then t[#t + 1] = commas(n[5]) .. ' CP'; end
    if ((n[6] or 0) > 0) then t[#t + 1] = commas(n[6]) .. ' accolades'; end
    return table.concat(t, '  \194\183  ');
end

function M.why_not(id) return RL.why_not_set(id); end

-- (roe3) Pin / Unpin a set objective for the HUD tracker (cfg.roe_pins, saved; the tracker itself: Customize)
function M.toggle_pin(ctx, id)
    local F = package.loaded['xi_ui_float'];
    local cfg = F and F.cfg;
    if (cfg == nil) then return false; end
    local ok, why = true, nil;
    if (RT.pinned(cfg, id)) then RT.unpin(cfg, id); else ok, why = RT.pin(cfg, id); end
    if (not ok) then RL.toast(tostring(why));
    elseif (cfg.roe_tracker ~= true and RT.pinned(cfg, id)) then RL.toast('Pinned. The tracker shows with Customize: Records of Eminence tracker.'); end
    if (F.save) then pcall(F.save, ctx); end
    return ok, why;
end

-- Suggested: one-time, not done, its prerequisites done, Set allowed now; best reward first (cached per state)
function M.suggest(max)
    local s = M.src;
    if (s == nil or not (s.parts and s.parts.done.ok and s.parts.active.ok)) then return {}; end
    local key = tostring(s.state) .. ':' .. tostring(M.my_zone()) .. ':' .. (max or 3);
    if (M.sug and M.sug.key == key) then return M.sug.list; end
    local out = {};
    for id, r in pairs(M.DB) do
        if (not (s.done or {})[id] and (r.nums[1] or 0) == 0 and #(r.cat or {}) > 0 and not M.elsewhere(r) and not r.unity
            and M.why_not(id) == nil) then
            out[#out + 1] = { id = id, r = r, score = (r.nums[3] or 0) + (r.nums[4] or 0) * 0.2 + (r.nums[5] or 0) * 0.5 };
        end
    end
    table.sort(out, function (a, b) if (a.score ~= b.score) then return a.score > b.score; end return a.id < b.id; end);
    while (#out > (max or 3)) do out[#out] = nil; end
    M.sug = { key = key, list = out };
    return out;
end

function M.countdown(secs)
    secs = math.max(0, math.floor(secs or 0));
    local h, m = math.floor(secs / 3600), math.floor(secs % 3600 / 60);
    if (h > 0) then return ('%dh %02dm left'):format(h, m); end
    return ('%dm left'):format(m);
end

-------------------------------------------------------------------------------- the frame

function M.spec(ctx)
    M.refresh();
    local spec = { id = 'roe', title = 'Records of Eminence', back = 'Menu', tabs = M.TABS, tab = M.tab };
    if (M.confirm) then spec.tabs = nil; end
    spec.actions = { { key = 'game', label = 'The game\'s window', style = 'gray' } };
    if (M.src == nil) then spec.state, spec.empty = 'empty', { glyph = 'trophy', title = 'Not read on this build', sub = 'The game\'s own window has it all.' }; end
    return spec;
end

local C, T;
local function chip(dl, x, y, label, col)
    local w = K.tw(label, T.caption, 'semibold') + 14;
    K.rect(dl, x, y, w, 18, K.fade(col, 0.22), 9);
    K.text(dl, x + 7, y + (18 - T.caption) * 0.5, T.caption, col, label, 'semibold');
    return w;
end
local CAT_COL = { ['Tutorial'] = 'teal', ['Combat (Wide Area)'] = 'red', ['Combat (Region)'] = 'orange', ['Content'] = 'purple',
    ['Unity'] = 'indigo', ['Achievements'] = 'yellow', ['Crafting'] = 'green', ['Harvesting'] = 'green', ['Fishing'] = 'teal', ['Other'] = 'gray' };
local function cat_col(r) return C[CAT_COL[r and r.cat and r.cat[1] or ''] or 'gray'] or C.gray; end

-- a part not read: the words and a button to the game's window
local BOTTOM = 0;   -- this frame's body foot: nothing of ours (no zone) below it (the keyboard up: a short body)
local function fits(y, h) return y + h <= BOTTOM; end
local function notice(dl, x, y, w, why)
    local h = 112;
    if (not fits(y, h - 6)) then return h; end
    K.rect(dl, x, y, w, h - 6, K.fade(C.orange, 0.14), 12);
    local t1, sz = K.fit_shrink(M.NOT_READ, T.footnote, w - 24, 'semibold', T.caption);
    K.text(dl, x + 12, y + 10, sz, C.orange, t1, 'semibold');
    K.text(dl, x + 12, y + 32, T.caption, C.label2, K.fit(why or '', T.caption, w - 24));
    local zb = K.zone('##roe_notice' .. math.floor(y), x + 12, y + 54, w - 24, 44);
    if (K.button(dl, zb, x + 12, y + 54, w - 24, 44, 'The game\'s window', 'gray', T.footnote)) then M.go_game = true; end
    return h;
end

-- one objective row -> tapped control, its height
local function obj_row(dl, z, x, y, w, id, prog, ctl, ctl_style, dim, why, done, ctl2, ctl2_style)
    local r = rec(id);
    local name = r and r.name or ('Objective ' .. id);
    local rh = 74;
    K.rect(dl, x, y, w, rh - 6, C.grouped, 12);
    local tx, tw = x + 12, w - 24 - (ctl and 84 or 0);
    local nx = tx;
    if (done) then K.glyph(dl, 'check', tx + 8, y + 8 + T.body * 0.55, 18, C.green, 2.2); nx = tx + 20; end
    K.text(dl, nx, y + 8, T.body, dim and C.label3 or C.label, K.fit(name, T.body, tw - 4 - (nx - tx), 'semibold'), 'semibold');
    local cx = tx;
    if (r and r.cat and r.cat[1]) then cx = cx + chip(dl, cx, y + 28, r.cat[#r.cat], cat_col(r)) + 6; end
    local goal = r and r.nums[2] or 0;
    local cnt_w = (prog ~= nil and goal > 0) and (K.tw(('%s / %s'):format(commas(prog), commas(goal)), T.caption) + 10) or 0;
    -- (roe3) the Repeatable chip only where it ends before the count (a long category name: no overlap)
    if (r and (r.nums[1] or 0) == 1 and cx + K.tw('Repeatable', T.caption, 'semibold') + 14 <= tx + tw - cnt_w) then cx = cx + chip(dl, cx, y + 28, 'Repeatable', C.tint) + 6; end
    if (prog ~= nil and goal > 0) then
        local cnt = ('%s / %s'):format(commas(prog), commas(goal));
        local cw = K.tw(cnt, T.caption);
        K.text(dl, tx + tw - cw, y + 30, T.caption, (prog >= goal) and C.green or C.label2, cnt);
        local bx, bw = cx + 2, tx + tw - cw - 10 - (cx + 2);
        if (bw >= 36) then K.bar(dl, bx, y + 34, bw, 6, prog / goal, (prog >= goal) and C.green or C.tint);
        else K.bar(dl, x + 12, y + rh - 12, ctl2 and tw or (w - 24), 3, prog / goal, (prog >= goal) and C.green or C.tint); end   -- (roe3: not under the Pin)
    end
    local line = why or M.reward(r);
    if (not why and M.elsewhere(r)) then line = 'In another zone  \194\183  ' .. line; end
    K.text(dl, tx, y + 50, T.caption, (why or M.elsewhere(r)) and C.orange or C.label2, K.fit(line, T.caption, tw));
    local tapped, tapped2 = false, false;
    if (ctl) then
        local bw2 = 76;
        local by = ctl2 and (y + 4) or (y + 20);
        if (ctl_style == 'off') then
            K.rect(dl, x + w - bw2 - 10, by, bw2, 28, C.fill, 14);
            K.text_c(dl, x + w - bw2 - 10, by + (28 - T.footnote) * 0.5, bw2, T.footnote, C.label3, ctl);
        else
            tapped = K.button(dl, z, x + w - bw2 - 10, by, bw2, 28, ctl, ctl_style, T.footnote);
        end
        if (ctl2) then tapped2 = K.button(dl, z, x + w - bw2 - 10, y + 36, bw2, 28, ctl2, ctl2_style, T.footnote); end   -- (roe3) Pin / Unpin
    end
    return tapped, rh, tapped2;
end

local function cap_card(dl, x, y, w, label, v, cap, col, why)
    local h = 58;
    if (not fits(y, h)) then return h; end
    K.rect(dl, x, y, w, h, C.grouped, 12);
    K.text(dl, x + 12, y + 8, T.caption, C.label2, K.fit(label, T.caption, w - 24), 'semibold');
    if (v == nil) then
        K.text(dl, x + 12, y + 28, T.footnote, C.orange, K.fit('Not read on this build', T.footnote, w - 24), 'semibold');
        local zb = K.zone('##roe_cap' .. math.floor(x), x, y, w, h);
        if (K.hit(zb, 'tap', x, y, w, h)) then M.go_game = true; end
        K.text(dl, x + 12, y + 42, T.caption, C.tint, K.fit('The game\'s window', T.caption, w - 24));
        return h;
    end
    local near = v >= cap * M.NEAR;
    K.text(dl, x + 12, y + 24, T.headline, (v >= cap) and C.red or (near and C.orange or C.label), commas(v), 'semibold');
    K.text_r(dl, x + w - 12, y + 28, T.caption, C.label3, 'of ' .. commas(cap));
    K.bar(dl, x + 12, y + 46, w - 24, 4, v / cap, (v >= cap) and C.red or (near and C.orange or col));
    return h;
end

local function do_set(ctx, id)
    local r, why = RL.set(id, ctx);
    M.asked[#M.asked + 1] = { 'set', id, r == true and 'sent' or (r == 'game' and 'game' or tostring(why)) };
    if (r == 'game') then M.go_close = true;
    elseif (r == true) then M.note = 'Sent: waiting for the game';
    else RL.toast(('Not set: %s'):format(tostring(why))); end
end

local function draw_active(ctx, dl, z, pg, y)
    local s = M.src;
    local x, w = pg.x + 12, pg.w - 24;
    local half = (w - 8) * 0.5;
    cap_card(dl, x, y, half, 'SPARKS OF EMINENCE', s.sparks, M.SPARKS_CAP, C.yellow);
    cap_card(dl, x + half + 8, y, half, 'UNITY ACCOLADES', s.accolades, M.ACCOLADES_CAP, C.purple);
    y = y + 66;
    if (s.sparks and s.sparks >= M.SPARKS_CAP * M.NEAR) then
        K.text(dl, x + 4, y, T.caption, (s.sparks >= M.SPARKS_CAP) and C.red or C.orange,
            K.fit((s.sparks >= M.SPARKS_CAP) and 'Sparks at the cap: sparks from objectives are lost until you spend some.' or 'Sparks near the cap.', T.caption, w - 8), 'semibold');
        y = y + 20;
    end
    if (not s.parts.active.ok) then
        y = y + notice(dl, x, y, w, s.parts.active.why);
        return;
    end
    if (s.timed and fits(y, 96)) then
        K.section_header(dl, x + 12, y + 2, 'LIMITED TIME');
        local t = RL.epoch();
        K.text_r(dl, x + w - 4, y + 2, T.footnote, C.orange, M.countdown(RL.timed_ends(t) - t), 'semibold');
        y = y + 22;
        local _, rh = obj_row(dl, z, x, y, w, s.timed.id, s.timed.progress, nil, nil, false, nil);
        y = y + rh;
    end
    local n = #(s.active or {});
    K.section_header(dl, x + 12, y + 2, 'SET');
    K.text_r(dl, x + w - 4, y + 2, T.footnote, (n >= M.SLOTS) and C.red or C.label2, M.note or ('%d of %d slots, %d free'):format(n, M.SLOTS, M.SLOTS - n));
    y = y + 22;
    local list_y, list_h = y, pg.y + pg.h - y;
    if (list_h < 74) then return; end
    local zl = K.zone('##roe_active', x, list_y, w, list_h);
    local total = n * 74 + 8;
    local off = K.scroll_apply(K.scroll('roe_active'), zl, 'y', total - list_h);
    K.clip(dl, x, list_y, w, list_h);
    local yy = list_y - off;
    local wait = RL.busy();
    if (n == 0) then K.text_c(dl, x, list_y + 20, w, T.footnote, C.label3, 'Nothing set: Browse to set objectives'); end
    for _, a in ipairs(s.active or {}) do
        if (yy + 74 > list_y and yy < list_y + list_h) then
            local pinned = RT.pinned(nil, a.id);
            local t1, _, t2 = obj_row(dl, zl, x, yy, w, a.id, a.progress, wait and 'Wait' or 'Remove', wait and 'off' or 'red_plain', false, nil, nil,
                pinned and 'Unpin' or 'Pin', pinned and 'filled' or 'gray');
            if (t1) then M.confirm = { id = a.id }; end
            if (t2) then M.toggle_pin(ctx, a.id); end
        end
        yy = yy + 74;
    end
    K.unclip(dl);
    K.scroll_edges(dl, x, list_y, w, list_h, off, total);
end

local function pass(id, r)
    local s, f = M.src, M.filters;
    if (f.notdone and (s.done or {})[id] and (r.nums[1] or 0) == 0) then return false; end
    if (f.rep and (r.nums[1] or 0) == 0) then return false; end
    if (f.sparks and (r.nums[3] or 0) == 0) then return false; end
    if (f.exp and (r.nums[4] or 0) == 0) then return false; end
    if (f.cp and (r.nums[5] or 0) == 0) then return false; end
    return true;
end

-- each top category's objective ids in id order (the DB is fixed for the session)
local function ids_of(top)
    M.ids_by_top = M.ids_by_top or {};
    local l = M.ids_by_top[top];
    if (l) then return l; end
    l = {};
    for id, r in pairs(M.DB) do if (r.cat and r.cat[1] == top) then l[#l + 1] = id; end end
    table.sort(l);
    M.ids_by_top[top] = l;
    return l;
end

local function draw_browse(ctx, dl, z, pg, y)
    local s = M.src;
    local x, w = pg.x + 12, pg.w - 24;
    local read = s.parts.active.ok and s.parts.done.ok;
    if (not read) then
        y = y + notice(dl, x, y, w, (not s.parts.done.ok) and s.parts.done.why or s.parts.active.why);
    else
        local sug = M.suggest(math.max(1, math.min(3, math.floor((w + 8) / 168))));
        if (#sug > 0 and fits(y, 88)) then
            K.section_header(dl, x + 12, y + 2, 'SUGGESTED  \194\183  NOT DONE YET, BEST REWARD');
            y = y + 22;
            local cw = math.min(260, (w - 8 * (#sug - 1)) / #sug);
            for i, e in ipairs(sug) do
                local cx = x + (i - 1) * (cw + 8);
                K.rect(dl, cx, y, cw, 58, K.fade(C.yellow, 0.12), 12);
                K.text(dl, cx + 10, y + 8, T.footnote, C.label, K.fit(e.r.name, T.footnote, cw - 20, 'semibold'), 'semibold');
                K.text(dl, cx + 10, y + 26, T.caption, C.label2, K.fit(e.r.cat[#e.r.cat] or '', T.caption, cw - 20));
                K.text(dl, cx + 10, y + 40, T.caption, C.yellow, K.fit(M.reward(e.r), T.caption, cw - 20));
            end
            y = y + 66;
        end
    end
    if (not fits(y, 74 + 40)) then return; end
    local tops = {};
    for i, t in ipairs(M.TOP) do tops[i] = { label = t }; end
    local zc = K.zone('##roe_tops', x, y, w, 32);
    local sel = K.chips(dl, zc, K.scroll('roe_tops'), x, y, w, 32, tops, M.top);
    if (sel and sel ~= M.top) then M.top = sel; K.scroll_reset('roe_browse'); end
    y = y + 38;
    local fl = {};
    for i, f in ipairs(M.FILTERS) do fl[i] = { label = (M.filters[f.key] and '\226\156\147 ' or '') .. f.label }; end
    local zf = K.zone('##roe_filters', x, y, w, 30);
    local fsel = K.chips(dl, zf, K.scroll('roe_filters'), x, y, w, 30, fl, 0);
    if (fsel and M.FILTERS[fsel]) then local k = M.FILTERS[fsel].key; M.filters[k] = not M.filters[k] or nil; end
    y = y + 36;
    local top = M.TOP[M.top];
    local subs, order = {}, {};
    for _, id in ipairs(ids_of(top)) do
        local r = rec(id);
        if (pass(id, r)) then
            local sub = r.cat[#r.cat];
            if (subs[sub] == nil) then subs[sub] = {}; order[#order + 1] = sub; end
            subs[sub][#subs[sub] + 1] = id;
        end
    end
    local list_y, list_h = y, pg.y + pg.h - y;
    if (list_h < 74) then return; end
    local zl = K.zone('##roe_browse', x, list_y, w, list_h);
    local total = 8;
    for _, sub in ipairs(order) do total = total + 24 + #subs[sub] * 74; end
    local off = K.scroll_apply(K.scroll('roe_browse'), zl, 'y', total - list_h);
    K.clip(dl, x, list_y, w, list_h);
    local yy = list_y - off;
    local act = active_set();
    local wait = RL.busy();
    if (#order == 0) then K.text_c(dl, x, list_y + 20, w, T.footnote, C.label3, 'Nothing here with these filters'); end
    for _, sub in ipairs(order) do
        if (yy + 24 > list_y and yy < list_y + list_h) then K.section_header(dl, x + 12, yy + 4, sub:upper()); end
        yy = yy + 24;
        for _, id in ipairs(subs[sub]) do
            if (yy + 74 > list_y and yy < list_y + list_h) then
                local done = (s.done or {})[id];
                local why = M.why_not(id);
                local a = act[id];
                local label = (why == 'Set already') and 'In use' or (why == 'Done') and 'Done' or (wait and not why) and 'Wait' or 'Set';
                local tapped = obj_row(dl, zl, x, yy, w, id, a and a.progress or nil, label, (why or wait) and 'off' or 'filled',
                    why == 'Done', why and why ~= 'Set already' and why ~= 'Done' and why or nil, done);
                if (tapped and not why and not wait) then do_set(ctx, id); end
            end
            yy = yy + 74;
        end
    end
    K.unclip(dl);
    K.scroll_edges(dl, x, list_y, w, list_h, off, total);
end

local function draw_confirm(ctx, dl, z, pg, y0)
    local r = rec(M.confirm.id);
    local x, w = pg.x + 16, pg.w - 32;
    local y = (y0 or pg.y) + 8;
    K.rect(dl, x, y, w, 168, C.grouped, 14);
    K.text_c(dl, x, y + 16, w, T.headline, C.label, 'Remove this objective?', 'semibold');
    K.text_c(dl, x, y + 42, w, T.body, C.label, K.fit(r and r.name or '', T.body, w - 24));
    K.text_c(dl, x, y + 66, w, T.footnote, C.label2, K.fit('Its progress so far is lost.', T.footnote, w - 24));
    local bw = (w - 36) * 0.5;
    if (K.button(dl, z, x + 12, y + 108, bw, 40, 'Cancel', 'gray')) then M.confirm = nil; return; end
    if (K.button(dl, z, x + 24 + bw, y + 108, bw, 40, 'Remove', 'red')) then
        local id = M.confirm.id;
        M.confirm = nil;
        local res, why = RL.remove(id, true, ctx);
        M.asked[#M.asked + 1] = { 'remove', id, res == true and 'sent' or (res == 'game' and 'game' or tostring(why)) };
        if (res == 'game') then M.go_close = true;
        elseif (res == true) then M.note = 'Sent: waiting for the game';
        else RL.toast(('Not removed: %s'):format(tostring(why))); end
    end
end

function M.draw(ctx, dl, pg)
    C, T = K.C, K.T;
    BOTTOM = pg.y + pg.h;
    if (M.src == nil) then return; end
    if (M.note and not RL.pending) then M.note = nil; end
    local z = nil;
    local y = pg.y + 4;
    if (M.confirm) then local zc = K.zone('##roe_confirm', pg.x, pg.y, pg.w, pg.h); draw_confirm(ctx, dl, zc, pg, y); M.last = { tab = 'confirm' }; return; end
    if (M.tab == 1) then draw_active(ctx, dl, z, pg, y); else draw_browse(ctx, dl, z, pg, y); end
    M.last = { tab = M.TABS[M.tab] };
end

function M.handle(ctx, pg)
    if (pg.tab and pg.tab ~= M.tab) then M.tab = pg.tab; end
    if (pg.back) then if (M.confirm) then M.confirm = nil; return nil; end return 'menu'; end
    if (pg.close) then M.confirm = nil; return 'close'; end
    if (M.go_close) then M.go_close = false; return 'close'; end
    if (pg.action == 'game' or M.go_game) then
        M.go_game = false;
        local R = opt('xi_ui_roe');
        if (R) then pcall(R.open, ctx); end
        return 'close';
    end
    return nil;
end

function M.reset()
    M.tab, M.top, M.filters, M.confirm, M.asked, M.go_game, M.go_close, M.note = 1, 1, {}, nil, {}, false, false, nil;
    M.sug = nil;
    for _, s in ipairs({ 'roe_active', 'roe_browse', 'roe_tops', 'roe_filters' }) do K.scroll_reset(s); end
end

return M;
