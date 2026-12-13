--[[ xi_pg_progress.lua: the Progress page - "where am I in the game". ONE page for what the stock UI spreads over
four windows: Missions, Quests, Key Items, Currencies. It sits in the one page frame (xi_ui_page): this module gives
the frame its spec and draws the body, nothing else (no title bar, no close of its own).

    local Pr = require('xi_pg_progress')
    local spec = Pr.spec(ctx)                     -- title, back, tabs, state, want_h
    local pg = Page.begin(dl, env, spec)
    if (pg.ready) then Pr.draw(ctx, dl, pg); end
    Page.finish(dl, pg)
    local go = Pr.handle(ctx, pg)                 -- nil: stay; 'menu': back to the Menu; 'close': the page shut

  ctx (all optional but now): now, flog(s), front (the game window in front, its 8-letter name or "menu    name"),
       press(key), pick(item) (default: xi.ui.press / xi.ui.pick), search (a string: only names holding it are
       listed), open_game(what, page) (opens the game's own window: the Currencies page's "Open in the game")

  Tabs       Missions | Quests | Key Items | Currencies
  Filters    Missions: Current / Completed.  Quests: Current / Completed, then All areas (grouped) or one area.
             Key Items: the category.
             Currencies: page 1 / page 2.  ctx.search narrows any of them by name.
  A row tap  the mission's / quest's / key item's own text, its state, and for the level-cap quests a line of ours on
             what is still needed. (r17n missions) Names and texts are the game's own log DATs (xi_pg_progress_dat):
             a storyline's row says where the player is in it (its current mission, "No mission under way", "Not
             begun" with the game's own "To begin" note), how many are done; where the game's data has no text the
             detail says "Details in the game's log" and its button opens the game's own window (missionm / quest00).

  The data and its routes: xi_pg_progress_data.lua (read only: host reads and the packets the game receives anyway).
  The game's own windows (quest*, mission*, evitem* / keyitem*, currenc*): Pr.claims(name) says when this page stands
  in for one (only while it has that window's facts, or the window's own captioned rows to mirror); Back and Close
  then press the game's Escape. A window it cannot fill is NOT claimed: it falls to the generic list (logged once).
  No packets are built or sent; the game is driven only through xi.ui.pick / xi.ui.press. --]]
local K = require('xi_ui_ios');
local D = require('xi_pg_progress_data');

local P = { D = D };
P.TABS = { 'Missions', 'Quests', 'Key Items', 'Currencies' };
P.tab = 2;         -- the tab shown
P.mkind = 1;       -- missions: 1 current, 2 completed
P.qkind = 1;       -- quests: 1 current, 2 completed
P.area = nil;      -- quests: the area (D.AREAS index); nil: the first with a current quest
P.kcat = nil;      -- key items: the category number; nil: all
P.cpage = 1;       -- currencies: 1 | 2
P.sel = nil;       -- the detail shown: { kind, title, ... }
P.sim = nil;       -- the previews: a window's items in place of the host's
P.last = nil;      -- what the last frame drew (the previews' checks)
P.WAIT = 3;        -- seconds a tab says "loading" before it says what is missing

-- GUESS: the game's windows by their names' start (xi_ui_float's FRIENDLY list has the same prefixes)
P.WINDOWS = { { 'quest', 2 }, { 'mission', 1 }, { 'evitem', 3 }, { 'keyitem', 3 }, { 'currenc', 4 } };

function P.short(front) return (tostring(front or ''):gsub('^menu%s+', ''):gsub('%s+$', '')); end
local function window_tab(name)
    name = P.short(name):lower();
    if (name == '') then return nil; end
    for _, w in ipairs(P.WINDOWS) do if (name:sub(1, #w[1]) == w[1]) then return w[2]; end end
    return nil;
end
P.window_tab = window_tab;

local function items()
    if (P.sim) then return P.sim; end
    if (not (xi and xi.ui and xi.ui.items)) then return nil; end
    local ok, t = pcall(xi.ui.items);
    return (ok and type(t) == 'table') and t or nil;
end
-- the window's rows that carry words (a row without a caption cannot be shown: the generic list's "Show original")
local function captioned(name)
    local t = items();
    if (t == nil or P.short(t.name) ~= P.short(name)) then return nil; end
    local rows = {};
    for _, r in ipairs(t) do if (tostring(r.cap or '') ~= '') then rows[#rows + 1] = r; end end
    if (#rows == 0 or #rows < #t) then return nil; end
    return rows, t;
end

local function tab_known(tab)
    if (tab == 1) then return D.missions_known(); end
    if (tab == 2) then return D.quests_known(); end
    if (tab == 3) then return true; end
    return D.currency_raw(P.cpage) ~= nil;
end

-- whether this page stands in for the game window `name` (xi_ui_float's claim_sync asks every frame)
local seen = { name = nil, at = 0 };
function P.claims(name)
    local tab = window_tab(name);
    if (tab == nil) then return false; end
    if (tab_known(tab)) then return true; end
    if (captioned(name)) then return true; end
    if (tab == 4) then   -- the reply to the window's own request is on its way: a moment of "loading", then let go
        local now = D.now();
        if (seen.name ~= name) then seen.name, seen.at = name, now; end
        if (now - seen.at < P.WAIT) then return true; end
    end
    D.say('unclaimed_' .. P.short(name), ('window %s: nothing read for it and no captioned rows: left to the generic list'):format(P.short(name)));
    return false;
end

function P.on_packet(dir, id, data) return D.on_packet(dir, id, data); end
P.handles = D.handles;

-------------------------------------------------------------------------------- building the body

local function match(name)
    local q = P.query;
    if (q == nil or q == '') then return true; end
    return tostring(name):lower():find(q, 1, true) ~= nil;
end

local asked = {};
local function waiting(key, now)
    if (asked[key] == nil) then asked[key] = now; end
    return now - asked[key] < P.WAIT;
end

local STATE = { done = { 'Completed', 'green' }, current = { 'Current', 'orange' }, none = { 'Not started', 'label3' } };

-- (12-11d quests) shown only when neither the game's log DATs nor the names generated from them (xi_pg_progress_names)
-- can be read: a broken install, not something a later build brings
local NAMES_LATER = 'The game\'s names for these could not be read.';
-- (r17n missions) a storyline as a row: where the player is in it, in the game's own names; a tap: its detail
local MSTATE = { current = { 'Current', 'orange' }, none = { 'No mission under way', 'label3' }, begin = { 'Not begun', 'label3' },
    unknown = { 'Current', 'orange' }, unread = { 'Not sent', 'label3' }, done = { 'Completed', 'green' } };
P.MSTATE = MSTATE;
local function storyline_sel(e)
    -- the mission's name when the game's log names it; else the storyline's (its state on the pill beside it)
    local named = e.state == 'current' and e.named;
    local title = named and e.name or e.label;
    return { kind = 'mission', key = e.key, id = e.current, title = title, where = named and e.label or nil, state = e.state, rank = e.rank,
        chapter = e.chapter, desc = e.desc, begin = (e.state == 'begin') and e.begin or nil, begin_head = e.begin_name, ndone = e.ndone, last = e.last,
        named = e.named, log = true };
end
P.storyline_sel = storyline_sel;
local function done_text(e)
    if (e.ndone == nil) then return nil; end
    return (e.ndone == 1) and '1 completed' or (e.ndone .. ' completed');
end
local function build_missions(b, now)
    local C = K.C;
    b.chips[1] = { id = 'mkind', sel = P.mkind, items = { { label = 'Current' }, { label = 'Completed' } } };
    local logs = D.missions_known() and D.missions() or nil;
    if (logs == nil) then
        local rows = captioned(b.front or '');
        if (rows) then b.mirror = rows; return; end
        if (D.port(D.PORT_MISSION_CUR) ~= nil or waiting('missions', now)) then b.state = 'loading'; return; end   -- (r17n: never half the log)
        b.state, b.empty = 'empty', { glyph = 'flag', title = 'Missions not read yet', sub = 'The game sends them when you change areas.' };
        return;
    end
    local secs = {};
    if (P.mkind == 1) then
        local going, notyet, unsent = {}, {}, {};
        local nameless = false;
        for _, e in ipairs(logs) do
            local sub = e.label;
            local dt = (e.ndone or 0) > 0 and done_text(e) or nil;   -- (the row: a count only once there is one)
            if (e.chapter) then sub = sub .. '  ·  ' .. e.chapter; end
            if (dt) then sub = sub .. '  ·  ' .. dt; end
            local sel = storyline_sel(e);
            local hay = e.label .. ' ' .. tostring(e.name or '') .. ' ' .. tostring(e.chapter or '');
            if (match(hay)) then
                if (e.state == 'current' and not e.named) then
                    nameless = true;   -- (review) no name for it: the storyline and that a mission is under way, never "Mission 325"
                    going[#going + 1] = { key = 'm:' .. e.key, title = 'A mission is under way', sub = sub, value = e.rank and ('Rank ' .. e.rank) or nil, h = 52,
                        icon = 'flag', icon_col = C.red, title_col = C.label2, chevron = true, sel = sel };
                elseif (e.state == 'current' or e.state == 'unknown') then
                    going[#going + 1] = { key = 'm:' .. e.key, title = (e.state == 'current') and e.name or 'A mission is under way', sub = sub,
                        value = e.rank and ('Rank ' .. e.rank) or nil, h = 52, chevron = true, icon = 'flag', icon_col = C.red,
                        title_col = (e.state == 'unknown') and C.label2 or nil, sel = sel };
                elseif (e.state == 'none') then
                    going[#going + 1] = { key = 'm:' .. e.key, title = 'No mission under way', sub = sub, value = e.rank and ('Rank ' .. e.rank) or nil,
                        h = 52, chevron = true, icon = 'flag', icon_col = C.label3, title_col = C.label2, sel = sel };
                elseif (e.state == 'begin') then
                    notyet[#notyet + 1] = { key = 'm:' .. e.key, title = e.label, value = 'Not begun', value_col = C.label3, chevron = true, sel = sel };
                else
                    unsent[#unsent + 1] = { title = e.label, value = 'Not sent', value_col = C.label3 };
                end
            end
        end
        if (#going > 0) then secs[#secs + 1] = { header = 'Under way', rows = going, footer = nameless and NAMES_LATER or nil }; end
        if (nameless) then D.say('mnames', 'mission names missing (the game\'s mission log DAT not readable): the storyline shown without one'); end
        if (#notyet > 0) then secs[#secs + 1] = { header = 'Not begun', rows = notyet }; end
        if (#unsent > 0) then secs[#secs + 1] = { header = 'Not sent by the server', rows = unsent }; end
    else
        for _, e in ipairs(logs) do
            local rows, more = {}, 0;
            for _, d in ipairs(e.done) do
                if (not d.named) then more = more + 1;
                elseif (match(d.name)) then
                    rows[#rows + 1] = { key = 'md:' .. e.key .. ':' .. d.id, title = d.name, chevron = true, icon = 'check', icon_col = C.green,
                        sel = { kind = 'mission', key = e.key, id = d.id, title = d.name, where = e.label, state = 'done', log = true } };
                end
            end
            if (more > 0 and match(e.label)) then rows[#rows + 1] = { title = (#rows > 0) and (more .. ' more completed') or (more .. ' completed'), title_col = C.label2 }; end
            if (#rows == 0 and (e.before or 0) > 0 and match(e.label)) then
                rows[1] = { title = 'Everything before mission ' .. e.before, title_col = C.label2 };
            end
            if (#rows > 0) then secs[#secs + 1] = { header = e.label .. ((e.ndone and e.ndone > 0) and (': ' .. e.ndone) or ''), rows = rows }; end
        end
    end
    if (#secs == 0) then b.state, b.empty = 'empty', { glyph = 'flag', title = (P.mkind == 1) and 'No current missions' or 'No completed missions' }; return; end
    b.secs = secs;
end

local function quest_rows(ai, kind, rows)
    local C = K.C;
    local a = D.AREAS[ai];
    local list = D.quests(ai, kind);
    local unnamed = 0;
    for _, q in ipairs(list or {}) do
        if (not q.named) then unnamed = unnamed + 1;   -- (review) never "Quest 20": counted, told once below
        elseif (match(q.name)) then
            rows[#rows + 1] = { key = 'q:' .. q.area .. ':' .. q.id, title = q.name, chevron = true, icon = (kind == 'done') and 'check' or 'book',
                icon_col = (kind == 'done') and C.green or C.orange,
                sel = { kind = 'quest', area = q.area, id = q.id, title = q.name, where = a.label, state = kind, log = true } };
        end
    end
    if (unnamed > 0 and (P.query or '') == '') then
        rows[#rows + 1] = { title = ((#rows > 0) and (unnamed .. ' more ') or (unnamed .. ' ')) .. ((kind == 'done') and 'completed' or 'under way'), title_col = C.label2 };
    end
    return list, unnamed;
end

local function build_quests(b, now)
    local C = K.C;
    if (not D.quests_known()) then
        local rows = captioned(b.front or '');
        if (rows) then b.mirror = rows; return; end
        -- (r17n) part of the log in, the rest on its way: the placeholder, never half of it shown as all of it
        if (D.last56 ~= nil or waiting('quests', now)) then b.state = 'loading'; return; end
        b.state, b.empty = 'empty', { glyph = 'book', title = 'Quests not read yet', sub = 'The game sends them when you change areas.' };
        return;
    end
    local kind = (P.qkind == 2) and 'done' or 'current';
    if (P.area == nil) then P.area = 0; end   -- (r17n) every area at once, grouped
    local ncur, ndone = 0, 0;
    local partial = false;
    local areas = { { label = 'All areas', ai = 0 } };
    local sel = 1;
    for ai, a in ipairs(D.AREAS) do
        -- (review) an area not read yet has no count (never a 0), and the totals say nothing until every area is read
        local c, d = D.quest_count(ai, 'current'), D.quest_count(ai, 'done');
        if (c == nil or d == nil) then partial = true; end
        ncur, ndone = ncur + (c or 0), ndone + (d or 0);
        -- (r17n) an area with nothing in it (or one the server never sent) has no chip; Jeuno keeps its own (the level cap)
        if ((c or 0) + (d or 0) > 0 or a.key == 'jeuno' or ai == P.area) then
            areas[#areas + 1] = { label = a.label, count = D.quest_count(ai, kind), ai = ai };
            if (ai == P.area) then sel = #areas; end
        end
    end
    if (sel == 1) then P.area = 0; end
    if (P.area == 0 and not partial) then areas[1].count = (kind == 'done') and ndone or ncur; end
    b.chips[1] = { id = 'qkind', sel = P.qkind, items = { { label = 'Current', count = (not partial) and ncur or nil }, { label = 'Completed', count = (not partial) and ndone or nil } } };
    b.chips[2] = { id = 'area', sel = sel, items = areas };
    local secs = {};
    local unnamed_all = 0;
    if (P.area == 0) then
        for ai, a in ipairs(D.AREAS) do
            local rows = {};
            local _, un = quest_rows(ai, kind, rows);
            unnamed_all = unnamed_all + un;
            if (#rows > 0) then secs[#secs + 1] = { header = a.label, rows = rows }; end
        end
        if (#secs == 0) then
            secs[1] = { header = (kind == 'done') and 'Completed' or 'Under way', rows = { { title = (kind == 'done') and 'None completed' or 'No quest under way', title_col = C.label2 } } };
        end
    else
        local a = D.AREAS[P.area];
        if (a.key == 'jeuno') then   -- the level-cap chain, whatever the filter: "is my limit break done"
            local rows = {};
            for _, q in ipairs(D.caps()) do
                local st = STATE[q.state or 'none'];
                if (match(q.name)) then
                    rows[#rows + 1] = { key = 'cap:' .. q.id, title = q.name, sub = 'Level cap ' .. q.cap, value = q.state and st[1] or 'Not read', value_col = C[st[2]], h = 48,
                        sel = { kind = 'quest', area = q.area, id = q.id, title = q.name, where = a.label, state = q.state or 'none', cap = q.cap, log = true } };
                end
            end
            if (#rows > 0) then secs[#secs + 1] = { header = 'Level cap', rows = rows }; end
        end
        local rows = {};
        local list, un = quest_rows(P.area, kind, rows);
        unnamed_all = un;
        if (list == nil) then rows[1] = { title = 'Not read yet', title_col = C.label2 };
        elseif (#rows == 0) then rows[1] = { title = (kind == 'done') and 'None completed here' or 'None under way here', title_col = C.label2 }; end
        secs[#secs + 1] = { header = a.label .. ((kind == 'done') and ': completed' or ': current'), rows = rows };
    end
    if (unnamed_all > 0) then
        secs[#secs].footer = NAMES_LATER;
        D.say('qnames', 'quest names missing (the game\'s quest log DAT not readable): counted, not listed');
    end
    b.secs = secs;
end

local function build_keyitems(b)
    local C = K.C;
    local ki = D.key_items();
    if (#ki.list == 0) then b.state, b.empty = 'empty', { glyph = 'key', title = 'No key items' }; return; end
    local chips, sel = { { label = 'All', count = #ki.list } }, 1;
    for i, c in ipairs(ki.cats) do
        chips[#chips + 1] = { label = c.label, count = c.n, cat = c.cat };
        if (P.kcat == c.cat) then sel = i + 1; end
    end
    if (sel == 1) then P.kcat = nil; end
    if (#ki.cats > 1) then b.chips[1] = { id = 'kcat', sel = sel, items = chips }; end
    local rows = {};
    for _, k in ipairs(ki.list) do
        if ((P.kcat == nil or k.cat == P.kcat) and match(k.name)) then
            rows[#rows + 1] = { key = 'ki:' .. k.id, title = k.name, icon = 'key', icon_col = C.yellow, chevron = true,
                sel = { kind = 'keyitem', id = k.id, title = k.name, where = D.ki_cat_name(k.cat), desc = k.desc, state = 'held' } };
        end
    end
    if (#rows == 0) then rows[1] = { title = 'None match', title_col = C.label2 }; end
    b.secs = { { header = (#rows == 1 and rows[1].key) and '1 key item' or (#rows .. ' key items'), rows = rows } };
end

local function build_currencies(b, now)
    local C = K.C;
    b.chips[1] = { id = 'cpage', sel = P.cpage, items = { { label = 'Currencies' }, { label = 'Currencies 2' } } };
    local secs = D.currencies(P.cpage);
    if (secs == nil) then
        if (waiting('cur' .. P.cpage, now) or (window_tab(b.front) == 4 and now - seen.at < P.WAIT)) then b.state = 'loading'; return; end
        b.state = 'empty';
        b.empty = { glyph = 'coin', title = 'Not read yet', sub = (P.cpage == 1) and 'Open Status > Currencies in the game once.' or 'Open Status > Currencies 2 in the game once.' };
        b.open_game = true;
        return;
    end
    local out = {};
    for _, s in ipairs(secs) do
        local rows = {};
        for _, r in ipairs(s.rows) do
            if (match(r.label)) then rows[#rows + 1] = { title = r.label, value = D.commas(r.value), value_col = (r.value == 0) and C.label3 or C.label }; end
        end
        if (#rows > 0) then out[#out + 1] = { header = s.header, rows = rows }; end
    end
    if (#out == 0) then b.state, b.empty = 'empty', { glyph = 'coin', title = 'None match' }; return; end
    b.secs = out;
end

-- the game's own rows, when they carry words and nothing better is read: a tap picks the row as the game would
local function build_mirror(b)
    local rows = {};
    for _, r in ipairs(b.mirror) do
        rows[#rows + 1] = { key = 'w:' .. tostring(r.item), title = tostring(r.cap), check = r.cursor == true, chevron = true, pick = r.item };
    end
    b.secs = { { header = 'In the game\'s window', rows = rows } };
    D.say('mirror_' .. P.short(b.front), ('window %s: mirrored by its %d captioned rows'):format(P.short(b.front), #rows));
end

local CHIP_H, CHIP_ROW = 30, 38;
local function list_h(secs)
    local total = -6 + 12;
    for _, sec in ipairs(secs) do
        total = total + (sec.header and 24 or 6) + (sec.footer and 22 or 0);
        for _, row in ipairs(sec.rows) do total = total + (row.h or K.T.row); end
    end
    return total;
end

P.LOG_NOTE = 'Details in the game\'s log.';
-- the game's own text, its lines joined into paragraphs (D.Q.paragraphs); plain text when the reader is not there
local function paras(desc)
    if (D.Q and D.Q.paragraphs) then return D.Q.paragraphs(desc); end
    return { tostring(desc) };
end
-- (r17n missions) the detail as lines to draw: { { s, size, col, weight, h } }; the same list sizes and draws it
local function detail_layout(sel, w)
    local C, T = K.C, K.T;
    local a = (sel.kind == 'quest') and D.AREAS[sel.area] or nil;
    local desc = sel.desc;
    if (desc == nil and sel.kind == 'quest') then desc = D.quest_desc(a, sel.id); end
    if (desc == nil and sel.kind == 'mission' and sel.id and (sel.state == 'current' or sel.state == 'done')) then desc = D.mission_desc(sel.key, sel.id); end
    local note;
    if (sel.kind == 'quest' and a and a.key == 'jeuno' and D.CAP_NOTE[sel.id]) then
        note = (sel.state == 'done') and D.CAP_NOTE[sel.id].done or D.CAP_NOTE[sel.id].open;
    end
    local out = { title = K.wrap(tostring(sel.title), T.title, w, 'semibold'), items = {}, has_desc = false };
    local function add(s, size, col, weight, gap) out.items[#out.items + 1] = { s = s, size = size, col = col, weight = weight, gap = gap or 0 }; end
    local function para(s, size, col, weight, gap)
        for i, line in ipairs(K.wrap(s, size, w, weight)) do add(line, size, col, weight, (i == 1) and (gap or 0) or 0); end
    end
    -- where the player is in the storyline: how many done, the last one (the server's bits / the game's own order)
    if (sel.kind == 'mission' and sel.state ~= 'done') then
        local bits = {};
        if (sel.ndone and (sel.ndone > 0 or sel.state ~= 'begin')) then bits[#bits + 1] = (sel.ndone == 1) and '1 completed' or (sel.ndone .. ' completed'); end
        if (sel.last) then bits[#bits + 1] = 'last: ' .. sel.last; end
        if (#bits > 0) then para(table.concat(bits, '  ·  '), T.sub, C.label2, nil, 0); end
    end
    if (desc ~= nil) then
        out.has_desc = true;
        local after_head = false;
        for i, p in ipairs(paras(desc)) do
            local gap = (after_head and 2) or ((i > 1 or #out.items > 0) and 8) or 0;
            if (p:match('[:\239\188\154]$')) then   -- (the game's own label lines: "Mission Orders:", "Summary:")
                para(p, T.footnote, C.label2, 'semibold', gap); after_head = true;
            else para(p, T.body, C.label, nil, gap); after_head = false; end
        end
    elseif (sel.begin) then   -- not begun: the game's own "To begin ..." note, under its own heading
        out.has_desc = true;
        para(tostring(sel.begin_head or 'To begin'), T.footnote, C.label2, 'semibold', (#out.items > 0) and 6 or 0);
        for _, p in ipairs(paras(sel.begin)) do para(p, T.body, C.label, nil, 4); end
    elseif (sel.kind == 'keyitem') then
        para('The game\'s own text for this is not in this build yet.', T.body, C.label3);
    else
        para(P.LOG_NOTE, T.body, C.label3, nil, (#out.items > 0) and 6 or 0);   -- (never our own words for what the game did not write)
    end
    out.note = note and K.wrap(note, T.sub, w - 20) or nil;
    return out;
end
local function detail_h(sel, w)
    local T = K.T;
    local L = detail_layout(sel, w - 32);
    local h = 12 + #L.title * (T.title + 4) + 26 + 12;
    for _, it in ipairs(L.items) do h = h + it.gap + it.size + 5; end
    if (L.note) then h = h + 20 + #L.note * (T.sub + 4) + 16; end
    return h + 16;
end

function P.build(ctx)
    ctx = ctx or {};
    D.flog = ctx.flog or D.flog;
    local now = ctx.now or D.now();
    P.query = (type(ctx.search) == 'string' and ctx.search ~= '') and ctx.search:lower() or nil;
    local b = { chips = {}, front = ctx.front, now = now };
    -- the game's own window in front: its tab (once per window, so the tabs still switch under it)
    local wt = window_tab(ctx.front);
    if (wt and P.front_was ~= ctx.front) then
        P.tab, P.sel = wt, nil;
        local n = P.short(ctx.front):lower();
        if (wt == 4) then P.cpage = (n:find('2', 1, true)) and 2 or 1; end   -- GUESS: the second page's name ends in 2
    end
    P.front_was = ctx.front;
    b.tab = P.tab;
    if (P.sel) then b.sel = P.sel; P.built = b; return b; end
    if (P.tab == 1) then build_missions(b, now);
    elseif (P.tab == 2) then build_quests(b, now);
    elseif (P.tab == 3) then build_keyitems(b);
    else build_currencies(b, now); end
    if (b.mirror) then build_mirror(b); end
    P.built = b;
    return b;
end

function P.want_h(ctx, w)
    local b = P.built or P.build(ctx);
    w = w or 300;
    if (b.sel) then return detail_h(b.sel, w); end
    local h = #b.chips * CHIP_ROW + (P.query and 20 or 0);
    if (b.secs) then return h + list_h(b.secs) + 4; end
    return h + 200;
end

function P.spec(ctx)
    local b = P.build(ctx);
    local spec = { id = 'progress', title = 'Progress', back = 'Menu', tabs = P.TABS, tab = P.tab };
    if (b.sel) then
        spec.title = (b.sel.kind == 'quest') and 'Quest' or (b.sel.kind == 'mission') and 'Mission' or 'Key Item';
        spec.back, spec.tabs = 'Progress', nil;
    elseif (#b.chips == 0) then
        spec.state, spec.empty = b.state, b.empty;   -- (with filters the body draws them over its own placeholder)
    end
    if (b.open_game and ctx and type(ctx.open_game) == 'function') then
        spec.actions = { { key = 'open_game', label = 'Open in the game', style = 'gray' } };
    end
    -- (r17n missions) a mission's / quest's detail: the game's own log window, for what the game's data here does not hold
    if (b.sel and b.sel.log and ctx and type(ctx.open_game) == 'function') then
        spec.actions = { { key = 'open_log', label = 'Open the game\'s log', style = 'gray' } };
    end
    -- (roe) Records of Eminence is the lower half of the game's Quests window: from the Quests tab, through its menus
    if (P.tab == 2 and not b.sel and ctx and type(ctx.open_driven) == 'function') then
        spec.actions = spec.actions or {};
        spec.actions[#spec.actions + 1] = { key = 'roe', label = 'Records of Eminence', style = 'gray' };
    end
    local env_w = ctx and ctx.page_w;
    spec.want_h = P.want_h(ctx, env_w);
    return spec;
end

-------------------------------------------------------------------------------- drawing

local function draw_detail(dl, pg, sel)
    local C, T = K.C, K.T;
    local x, w = pg.x + 16, pg.w - 32;
    local L = detail_layout(sel, w);
    local total = detail_h(sel, pg.w);
    local z = K.zone('##pgp_detail', pg.x, pg.y, pg.w, pg.h);
    local off = K.scroll_apply(K.scroll('pgp_detail'), z, 'y', total - pg.h);
    local y = pg.y + 12 - off;
    for _, s in ipairs(L.title) do K.text(dl, x, y, T.title, C.label, s, 'semibold'); y = y + T.title + 4; end
    local st = (sel.state == 'held') and { 'In your key items', 'green' } or (sel.kind == 'mission' and MSTATE[sel.state]) or STATE[sel.state] or STATE.none;
    local label = st[1];
    local pw = K.tw(label, T.footnote, 'semibold') + 20;
    K.rect(dl, x, y + 2, pw, 22, K.fade(C[st[2]], 0.22), 11);
    K.text_c(dl, x, y + 2 + (22 - T.footnote) * 0.5, pw, T.footnote, C[st[2]], label, 'semibold');
    local wl = {};
    if (sel.where and sel.where ~= '') then wl[#wl + 1] = tostring(sel.where); end
    if (sel.chapter) then wl[#wl + 1] = sel.chapter; end
    if (sel.cap) then wl[#wl + 1] = 'level cap ' .. sel.cap; end
    if (sel.rank) then wl[#wl + 1] = 'rank ' .. sel.rank; end
    local where = table.concat(wl, '  ·  ');
    K.text(dl, x + pw + 10, y + 2 + (22 - T.footnote) * 0.5, T.footnote, C.label2, K.fit(where, T.footnote, w - pw - 10));
    y = y + 26 + 12;
    for _, it in ipairs(L.items) do
        y = y + it.gap;
        K.text(dl, x, y, it.size, it.col, it.s, it.weight);
        y = y + it.size + 5;
    end
    if (L.note) then
        y = y + 8;
        local nh = #L.note * (T.sub + 4) + 16;
        K.rect(dl, x, y, w, nh, C.fill, 10);
        for i, s in ipairs(L.note) do K.text(dl, x + 10, y + 8 + (i - 1) * (T.sub + 4), T.sub, C.label2, s); end
    end
    K.scrollbar(dl, pg.x + pg.w - 4, pg.y, pg.h, off, total);
    P.last = { view = 'detail', sel = sel, described = L.has_desc, note = L.note ~= nil, state = sel.state, log_button = sel.log == true };
end

function P.draw(ctx, dl, pg)
    ctx = ctx or {};
    local C, T = K.C, K.T;
    local b = P.built or P.build(ctx);
    if (b.sel) then draw_detail(dl, pg, b.sel); return; end
    local y = pg.y + 2;
    local chip_rects = {};
    for i, row in ipairs(b.chips) do
        local z = K.zone('##pgp_chips_' .. row.id, pg.x, y, pg.w, CHIP_ROW);
        local t = K.chips(dl, z, K.scroll('pgp_chips_' .. row.id), pg.x + 12, y + (CHIP_ROW - CHIP_H) * 0.5, pg.w - 24, CHIP_H, row.items, row.sel, C.surface);
        chip_rects[i] = { id = row.id, x = pg.x + 12, y = y, w = pg.w - 24, h = CHIP_ROW, n = #row.items };
        if (t and t ~= row.sel) then
            if (row.id == 'mkind') then P.mkind = t;
            elseif (row.id == 'qkind') then P.qkind = t;
            elseif (row.id == 'area') then P.area = row.items[t].ai or t;
            elseif (row.id == 'kcat') then P.kcat = row.items[t].cat;
            elseif (row.id == 'cpage') then P.cpage = t; end
            K.scroll_reset('pgp_list');
        end
        y = y + CHIP_ROW;
    end
    if (P.query) then
        K.text(dl, pg.x + 22, y + 2, T.footnote, C.label2, K.fit('Names with "' .. P.query .. '"', T.footnote, pg.w - 44));
        y = y + 20;
    end
    local h = pg.y + pg.h - y;
    P.last = { view = 'list', tab = P.tab, chips = chip_rects, state = b.state, rows = 0, mirror = b.mirror ~= nil };
    if (b.secs == nil) then
        if (b.state == 'empty') then
            local e = b.empty or {};
            K.empty(dl, pg.x, y, pg.w, h, e.glyph, e.title or 'Nothing here', e.sub);
        else   -- loading: grey rows where the content will be (as the frame's own placeholder)
            for i = 0, math.min(4, math.floor(h / T.row)) - 1 do
                K.rect(dl, pg.x + 22, y + i * T.row + 12, (pg.w - 80) * (0.75 - (i % 3) * 0.15), 12, C.fill, 6);
            end
        end
        return;
    end
    local z = K.zone('##pgp_list', pg.x, y, pg.w, h);
    local row = K.list(dl, z, K.scroll('pgp_list'), pg.x, y, pg.w, h, b.secs, { top = -6 });
    local n = 0;
    for _, s in ipairs(b.secs) do n = n + #s.rows; end
    P.last.rows, P.last.secs, P.last.list = n, b.secs, { x = pg.x, y = y, w = pg.w, h = h };
    if (row) then
        if (row.pick) then
            if (ctx.pick) then ctx.pick(row.pick); elseif (xi and xi.ui and xi.ui.pick) then pcall(xi.ui.pick, row.pick); end
        elseif (row.sel) then
            P.sel = row.sel;
            K.scroll_reset('pgp_detail');
        end
    end
end

-- after Page.finish: the frame's Back / Close / tab / action. Returns nil (stay), 'menu' or 'close'.
function P.handle(ctx, pg)
    ctx = ctx or {};
    local function escape()   -- a game window of ours in front leaves by the game's own Cancel
        if (window_tab(ctx.front) == nil) then return; end
        if (ctx.press) then ctx.press('escape'); elseif (xi and xi.ui and xi.ui.press) then pcall(xi.ui.press, 'escape'); end
    end
    if (pg.tab and pg.tab ~= P.tab) then P.tab = pg.tab; K.scroll_reset('pgp_list'); end
    if (pg.action == 'open_game' and type(ctx.open_game) == 'function') then ctx.open_game('currencies', P.cpage); asked['cur' .. P.cpage] = nil; end
    -- (r17n missions) the game's own Missions / Quests window (missionm / quest00, the Menu's whitelisted names), drawn by
    -- the game as it is (no sheet of ours over it for a minute: the Menu's own "open the game's window"); our page shuts
    if (pg.action == 'open_log' and P.sel and type(ctx.open_game) == 'function') then
        local name = (P.sel.kind == 'quest') and 'quest00' or 'missionm';
        D.say('open_log_' .. name, 'the game\'s own log opened: ' .. name);
        ctx.open_game(name);
        ctx.classic_pass = D.now() + 60;
        P.sel = nil;
        return 'close';
    end
    if (pg.action == 'roe') then
        local okR, R = pcall(require, 'xi_ui_roe');
        if (okR and type(R) == 'table') then R.go(ctx); if (R.last_go == 'page') then P.sel = nil; return nil; end end   -- (roe2) our page while read (it is the popover now)
        P.sel = nil;
        return 'close';
    end
    if (pg.back) then
        if (P.sel) then P.sel = nil; return nil; end
        escape();
        return 'menu';
    end
    if (pg.close) then
        P.sel = nil;
        escape();
        return 'close';
    end
    return nil;
end

function P.reset()
    P.tab, P.mkind, P.qkind, P.area, P.kcat, P.cpage, P.sel, P.built, P.front_was, P.last = 2, 1, 1, nil, nil, 1, nil, nil, nil, nil;
    asked, seen = {}, { name = nil, at = 0 };
    for _, id in ipairs({ 'pgp_list', 'pgp_detail', 'pgp_chips_mkind', 'pgp_chips_qkind', 'pgp_chips_area', 'pgp_chips_kcat', 'pgp_chips_cpage' }) do K.scroll_reset(id); end
end

return P;
