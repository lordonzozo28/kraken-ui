--[[ xi_ui_generic.lua (r17f): Full UI's safety net - never stuck in a game window it has no page for.

A game window Full UI does not recognise (no page of ours replaced it), that takes the cursor and is not claimed by
anything else within about half a second, gets a generic list in its place: one row per item of the window, read from
the host (xi.ui.items: WINDOW_RECT's rows, each with its fixed caption from generated/fullui_names.inc when the layout has
one), a tap choosing it as the game would (xi.ui.pick: the cursor to it, then Enter), and two buttons that are always
there: "Show original" (the game's own window, lifted as it is, and the pad's drawer opened to drive it) and "Back"
(the game's cancel). A window with no items (a number's entry, a whole window) gets its keys instead: - and + (the
game's down / up on a number), OK and Back. Every window that ends up here is written to fullui.log once a session,
with its item count and how many captions are known - the coverage doc's "Generic list" rows come from those lines.

Kinds (Gen.classify):
  choice  - items, one or more without a short yes/no shape
  yesno   - two or three items, one of them a cancel (No, Cancel, Decline, ...)
  number  - no items, the layout named for a number (num / cnt / qty: the host's own test)
  whole   - no items otherwise (OK / Back, Show original)
(r17f2, Onzozo stuck in "Map / Choice 1..11") Never a "Choice N" row: a window with a row Full UI cannot name is routed by
xi_ui_router to the game's own window and our Back (draw_classic); the host does the same for its own tiles (modern.c). --]]
local K = require('xi_ui_ios');
local Gen = {};
local okP, Prompts = pcall(require, 'xi_ui_prompts');   -- (r17f, lane prompts) the cards: talk, alert, number
Gen.P = okP and Prompts or nil;

Gen.GRACE = 0.25;        -- seconds a window waits before the list (a page of ours that claims it opens first)
Gen.ROW = 38;            -- the rows' height (N.row_h: the compact 36 on the cover)
Gen.said = {};           -- name .. n: logged once a session
Gen.sim = nil;           -- the previews: { name =, kind =, pager =, { item =, cap =, cursor = }... } in place of the host's
Gen.last = nil;          -- what the last frame showed: { kind, name, rows, tappable, original } (the previews' checks)
Gen.since, Gen.key = nil, nil;

Gen.TITLES = { choice = 'Choose one', yesno = 'A question', number = 'How many?', whole = 'Game window' };
local CANCEL = { no = true, cancel = true, decline = true, quit = true, wait = true, ['never mind'] = true };

Gen.ARCH = { confirm = 'yesno', number = 'number', info = 'whole', list = 'choice', grid = 'choice', entry = 'whole' };

Gen.FALLBACK = { ['Choose one'] = true, ['A question'] = true, ['How many?'] = true, ['Game window'] = true };
for _, v in pairs(Gen.TITLES) do Gen.FALLBACK[v] = true; end
-- (r17n) true: a card that would carry only a fallback title (none, or one of Gen.FALLBACK) and no words of the game's
function Gen.fallback_empty(title, real)
    if (real) then return false; end
    return title == nil or title == '' or Gen.FALLBACK[title] == true;
end
Gen.handed = {};   -- once a session per window: the fallbacks log line
function Gen.handback(flog, name, why)
    local key = tostring(name or '?');
    if (Gen.handed[key]) then return; end
    Gen.handed[key] = true;
    if (type(flog) == 'function') then flog(('generic: %s handed back to the game (%s)'):format(key, why)); end
    local okF, Fb = pcall(require, 'xi_ui_fallback');
    if (okF and type(Fb) == 'table' and Fb.note) then pcall(Fb.note, 'handback', key, why); end
end

function Gen.items()
    if (Gen.sim) then return Gen.sim; end
    if (not (xi and xi.ui and xi.ui.items)) then return nil; end
    local ok, t = pcall(xi.ui.items);
    if (ok and type(t) == 'table') then return t; end
    return nil;
end

function Gen.classify(t, lifted_kind)
    local name = tostring((t and t.name) or ''):lower();
    local n = t and #t or 0;
    if (n == 0) then
        if (name:find('num', 1, true) or name:find('cnt', 1, true) or name:find('qty', 1, true)) then return 'number'; end
        return 'whole';
    end
    if (n <= 3) then
        for _, r in ipairs(t) do if (CANCEL[tostring(r.cap or ''):lower()]) then return 'yesno'; end end
    end
    return 'choice';
end

function Gen.rows(t)
    local rows = {};
    for k, r in ipairs(t or {}) do
        local cap = tostring(r.cap or '');
        rows[k] = { key = tostring(r.item), item = r.item, title = cap, cursor = r.cursor == true, known = cap ~= '',
            cancel = CANCEL[cap:lower()] == true };
    end
    return rows;
end

-- once a session a window and count: the log line the coverage doc counts
function Gen.log(flog, t, kind)
    local name = tostring((t and t.name) or '');
    local n = t and #t or 0;
    local key = name .. '#' .. n;
    if (Gen.said[key]) then return; end
    Gen.said[key] = true;
    local known = 0;
    for _, r in ipairs(t or {}) do if ((r.cap or '') ~= '') then known = known + 1; end end
    flog(('unknown window: %s, %d items (%d captions known), %s: the generic list%s'):format(name ~= '' and name or '?', n, known, kind,
        (t and t.question and t.question ~= '') and (', question "' .. t.question .. '"') or ''));
    -- (r17f, for the threads that wire windows from a play-through: each item's rect and caption, one line each)
    for i, r in ipairs(t or {}) do
        if (i > 40) then flog(('  ... %d more'):format(n - 40)); break; end
        flog(('  item %d: rect %s,%s-%s,%s, caption "%s"%s'):format(tonumber(r.item) or i, tostring(r.x0), tostring(r.y0), tostring(r.x1), tostring(r.y1),
            tostring(r.cap or ''), r.cursor and ' (cursor)' or ''));
    end
    if (t and t.menu) then flog('  menu id: ' .. tostring(t.menu)); end
end

-- whether the list is due: the window in front unclaimed for Gen.GRACE seconds (key: its name and item count)
function Gen.due(now, key)
    if (Gen.key ~= key) then Gen.key, Gen.since = key, now; end
    return now - (Gen.since or now) >= Gen.GRACE;
end
function Gen.clear() Gen.key, Gen.since, Gen.last = nil, nil, nil; end

--[[ draw: env = { x, y, w, bottom, top, material, flog, press, show_original, title, now, ctx } - the sheet rises from
     bottom, at most up to top; the list in it (iOS's own rows when the native lists are on, else drawn) --]]
function Gen.draw(dl, env)
    local C, T = K.C, K.T;
    -- (r17f, lane prompts) never a card with no room: a foot above the top (the drawer model turned on the cover
    -- can give a stale strip's top) is the screen's own foot; in a cutscene the Controls pill's row stays clear
    if (env.H and env.bottom - env.top < 160) then env.bottom = env.H - 22; end
    if (env.event) then env.top = env.top + 38; end
    local t = env.items or Gen.items() or { name = env.name or '' };
    -- (router) the archetype the router read from the window's structure names the kind (Confirm, Number, Info, List / Grid)
    local kind = (env.arch and Gen.ARCH[env.arch]) or Gen.classify(t);
    local title = env.title;
    if (title == nil or title == 'Game window') then title = Gen.TITLES[kind]; end
    Gen.log(env.flog, t, kind);
    local rows = Gen.rows(t);
    -- (r17f) the question it asks, never a bare list: the window's own words (xi.ui.items' question), else the NPC's
    -- line just before it (env.asked: its last line and the speaker), else what it is
    local sub, who = tostring(t.question or ''), nil;
    local said, by;
    if (env.asked) then said, by = env.asked(); end
    if (type(by) == 'string' and by ~= '') then who = by; end
    if (sub == '' and type(said) == 'string') then sub = said; end
    local real = sub ~= '';
    -- (r17n) a card titled by a fallback ("Choose one", "A question", "How many?", "Game window") with no words of
    -- the game's own under it is never drawn (Onzozo's empty "Choose one" after a disconnect): the window is handed back
    -- to the game (its own window and the cluster: the caller's draw_original), logged to fullui-fallbacks.log
    if (Gen.fallback_empty(title, real)) then
        Gen.handback(env.flog, t.name or env.name, ('a card titled "%s" with no words'):format(tostring(title)));
        Gen.last = { kind = kind, name = t.name or env.name or '', handback = true };
        return Gen.last;
    end
    if (sub == '') then
        sub = (kind == 'number') and 'Choose an amount.' or (kind == 'whole') and 'This screen has no list to show.' or
            (kind == 'yesno') and 'The game is asking you to choose. Show original reads its words.' or
            ((#rows == 1) and 'One choice.' or ('Choose one of ' .. #rows .. '.'));
    end
    Gen.question = sub;
    -- (r17f, lane prompts) a question / choice / number is a card (xi_ui_prompts): the talk card, the alert, the
    -- number's entry; a long list or a whole window stays this sheet
    if (Gen.P and not Gen.no_cards) then
        local shape = Gen.P.shape(kind, rows, real, env.event, t.name or env.name);
        if (shape) then
            local rec = Gen.P.draw(shape, dl, env, { kind = kind, name = t.name or env.name or '', rows = rows, question = sub, who = who,
                title = (shape == 'number') and 'How many?' or title, value = t.value });
            if (rec) then Gen.drawn = nil; Gen.original_rect = rec.original_rect; Gen.last = rec; return rec; end
        end
    end
    local rh = K.compact and 36 or Gen.ROW;
    -- the question in full (up to three lines, the last one ...)
    local qlines = K.wrap(sub, 13, env.w - 36);
    if (#qlines > 3) then qlines = { qlines[1], qlines[2], K.fit(table.concat(qlines, ' ', 3), 13, env.w - 36) }; end
    local head, foot = 46 + #qlines * 17, 60;
    -- (router) the List archetype on the one page frame (xi_ui_page): the title bar with Close, the question, the rows,
    -- Back in the action bar. Close and Back are the game's cancel.
    if (env.page and #rows > 0 and not env.nat) then
        local Pg = env.page;
        local qh = #qlines * 17 + 10;
        local x, w = env.x, env.w;
        local h2 = math.min(Pg.HEAD + qh + #rows * rh + 16 + Pg.FOOT + 6, env.bottom - env.top);
        local y = env.bottom - h2;
        env.hit(x, y, w, h2);
        local pg = Pg.begin(dl, env.penv or {}, { id = 'gen', title = title, rect = { x, y, w, h2 },
            actions = { { key = 'back', label = 'Back', style = 'gray' } } });
        for i, q in ipairs(qlines) do K.text(dl, x + 18, pg.y + 2 + (i - 1) * 17, 13, C.label2, q); end
        local ly, lh = pg.y + qh, pg.h - qh;
        local z = K.zone('##fu_generic', x, ly, w, lh);
        local list = {};
        for _, r in ipairs(rows) do list[#list + 1] = { key = r.key, title = r.title, h = rh, check = r.cursor }; end
        local tapped = K.list(dl, z, K.scroll('fu_generic'), x, ly, w, lh, { { rows = list } }, { top = -6 });
        Pg.finish(dl, pg);
        if (tapped) then for _, r in ipairs(rows) do if (r.key == tapped.key) then env.pick(r.item, r.title); end end end
        if (pg.action or pg.close or pg.back) then env.press('escape'); end
        Gen.drawn = { x = x, y = ly, w = w, h = lh, row = rh, rows = list };
        Gen.original_rect = nil;
        Gen.last = { shape = 'list', kind = kind, name = t.name or '', question = sub, rows = #rows, tappable = #list, original = false, rect = { x, y, w, h2 },
            back = { x + 12, y + h2 - Pg.FOOT + 9, w - 24, 42 }, original_style = 'gray', framed = true };
        return Gen.last;
    end
    local body = (#rows > 0) and (#rows * rh + 16) or 56;
    local h = math.min(head + body + foot, env.bottom - env.top);
    local x, w = env.x, env.w;
    local y = env.bottom - h;
    local a = K.appear('fu_generic', true);
    y = y + math.floor((1 - a) * 40);
    env.hit(x, y, w, h);
    env.material(dl, x, y, w, h, K.R.sheet, 248);
    local z = K.zone('##fu_generic', x, y, w, h);
    K.grabber(dl, x + w * 0.5, y + 6);
    K.text(dl, x + 18, y + 18, 18, C.label, K.fit(title, 18, w - 36, 'semibold'), 'semibold');
    for i, q in ipairs(qlines) do K.text(dl, x + 18, y + 40 + (i - 1) * 17, 13, C.label2, q); end
    local ly, lh = y + head, h - head - foot;
    local tappable = 0;
    local Nat = env.nat;
    if (#rows > 0 and Nat) then
        -- iOS's own rows: a tap is 'select' with the row's key
        local secs = { { key = 'choices', title = '', rows = {} } };
        local sig = { t.name or '' };
        for _, r in ipairs(rows) do
            secs[1].rows[#secs[1].rows + 1] = { key = r.key, title = r.title, flags = r.cursor and 'c' or '' };
            sig[#sig + 1] = r.key .. r.title .. (r.cursor and '*' or '');
        end
        Nat.list('generic', x, ly, w, lh, 'rows', Nat.row_h(K.compact), false, table.concat(sig, '|'), secs);
        for _, ev in ipairs(Nat.take('generic')) do
            if (ev.kind == 'select') then
                for _, r in ipairs(rows) do if (r.key == ev[1]) then env.pick(r.item, r.title); end end
            end
        end
        local L = Nat.layouts and Nat.layouts.generic;
        tappable = L and L.geo and #L.geo.cells or 0;
    elseif (#rows > 0) then
        local list = {};
        for _, r in ipairs(rows) do
            list[#list + 1] = { key = r.key, title = r.title, h = rh, check = r.cursor, title_col = r.known and nil or C.label2 };
        end
        local tapped = K.list(dl, z, K.scroll('fu_generic'), x, ly, w, lh, { { rows = list } }, { top = -6 });
        if (tapped) then for _, r in ipairs(rows) do if (r.key == tapped.key) then env.pick(r.item, r.title); end end end
        tappable = #list;
        Gen.drawn = { x = x, y = ly, w = w, h = lh, row = rh, rows = list };
    else
        -- no items: the game's keys
        local bw = (w - 32 - 3 * 8) / 4;
        local keys = (kind == 'number') and { { '-', 'down' }, { '+', 'up' }, { '-10', 'down', 10 }, { '+10', 'up', 10 } } or {};
        for i, k in ipairs(keys) do
            if (K.button(dl, z, x + 16 + (i - 1) * (bw + 8), ly + 6, bw, 44, k[1], 'gray', 17)) then
                for _ = 1, (k[3] or 1) do env.press(k[2]); end
            end
        end
    end
    -- the foot: Show original always; OK on a list-less window; Back (the game's cancel)
    local fy = y + h - foot + 8;
    local bw = w - 32;
    local nb = (#rows == 0) and 3 or 2;
    local cw = (bw - (nb - 1) * 8) / nb;
    local bx = x + 16;
    if (#rows == 0) then
        if (K.button(dl, z, bx, fy, cw, 44, 'OK', 'filled', 16)) then env.press('enter'); end
        bx = bx + cw + 8;
    end
    if (env.show_original_on and K.button(dl, z, bx, fy, cw, 44, 'Show original', 'gray', 15)) then env.show_original(); end   -- (r17f1) Show original gone (Onzozo: "it kind of wrecks the game")
    Gen.original_rect = env.show_original_on and { bx, fy, cw, 44 } or nil;
    bx = bx + cw + 8;
    if (K.button(dl, z, bx, fy, cw, 44, 'Back', 'gray', 15)) then env.press('escape'); end
    if (z.swipe == 'down') then env.press('escape'); end   -- (r17f) a swipe down closes, as the cards
    Gen.last = { shape = 'list', kind = kind, name = t.name or '', question = sub, rows = #rows, tappable = tappable, original = env.show_original_on == true, rect = { x, y, w, h },
        back = { bx, fy, cw, 44 }, original_style = 'gray' };
    return Gen.last;
end

return Gen;
