-- xi_pg_history.lua (pg-macro): the History page in the one frame (xi_ui_page): this session's tells received, loot,
-- gil in and out and kills, newest first, with filter chips. Read only: no row does anything.
--   Data: only the chat / log lines the overlay already gets (fullui's text_in, the same entry Chat.add made), read by
--   the patterns below; kept in memory for the session (P.MAX at most), never written anywhere. Lines typed by the
--   player (own lines, tells sent) are not kept at all.
--   The message wordings are the game's English log lines as best known (a GUESS where marked): a line that fits no
--   pattern is simply not in the history.
local K = require('xi_ui_ios');
local C = K.C;

local P = { events = {}, filter = 1, gil = 0, seq = 0 };
P.MAX = 300;
P.FILTERS = { { key = nil, label = 'All' }, { key = 'tell', label = 'Tells' }, { key = 'loot', label = 'Loot' },
    { key = 'gil', label = 'Gil' }, { key = 'kill', label = 'Kills' } };

local function num(s) return tonumber((tostring(s or ''):gsub(',', ''))); end
local function strip_article(s) return (s:gsub('^an? ', ''):gsub('^the ', ''):gsub('^The ', '')); end

-- one cleaned log line (a Chat entry's text) -> an event { kind, title, sub, amount } or nil
function P.parse(e)
    if (type(e) ~= 'table' or e.own) then return nil; end
    if (e.ch == 'tell') then
        if (not e.who or e.who == '') then return nil; end
        return { kind = 'tell', title = e.who, sub = e.text or '' };
    end
    if (e.ch ~= 'battle' and e.ch ~= 'system') then return nil; end
    local s = tostring(e.text or ''):gsub('%s+$', '');
    -- gil in: "You obtain 120 gil." / "Name obtains 1,200 gil." / "You sell ... for 300 gil." (GUESS: the sale's wording)
    local who, n = s:match('^(.-) obtains? ([%d,]+) gil%.?$');
    if (n) then return { kind = 'gil', title = '+' .. n .. ' gil', sub = (who == 'You') and 'obtained' or (who .. ' obtained'), amount = (who == 'You') and num(n) or 0 }; end
    n = s:match('^You sell .- for ([%d,]+) gil%.?$') or s:match('^You sold .- for ([%d,]+) gil%.?$');
    if (n) then return { kind = 'gil', title = '+' .. n .. ' gil', sub = 'sold', amount = num(n) }; end
    -- gil out (GUESS: the shop's and the fee's wordings)
    n = s:match('^You buy .- for ([%d,]+) gil%.?$') or s:match('^You bought .- for ([%d,]+) gil%.?$') or s:match('^You paid ([%d,]+) gil') or s:match('^You pay ([%d,]+) gil');
    if (n) then return { kind = 'gil', title = '-' .. n .. ' gil', sub = 'spent', amount = -(num(n) or 0) }; end
    -- loot: "You obtain a Crawler Calculus." / "Name obtains a Bat Wing." / "You find a Bat Wing on the Bat." (the pool)
    local item;
    who, item = s:match('^(.-) obtains? (.+)%.$');
    if (item and who ~= '' and #who <= 20 and (who == 'You' or not who:find(' ', 1, true))) then
        return { kind = 'loot', title = strip_article(item), sub = (who == 'You') and 'obtained' or (who .. ' obtained') };
    end
    local found, from = s:match('^You find (.+) on (.+)%.$');
    if (found) then return { kind = 'loot', title = strip_article(found), sub = 'in the pool, from ' .. strip_article(from) }; end
    -- kills: "You defeat the Goblin Thug." / "Name defeats the Bat." / "The Bat falls to the ground."
    local mob;
    who, mob = s:match('^(.-) defeats? (.+)%.$');
    if (mob and who ~= '') then return { kind = 'kill', title = strip_article(mob), sub = (who == 'You') and 'defeated' or ('by ' .. who) }; end
    mob = s:match('^(.+) falls to the ground%.$');
    if (mob) then return { kind = 'kill', title = strip_article(mob), sub = 'fell' }; end
    return nil;
end

-- a line came in (fullui's on_text, after Chat.add): kept when it is one of ours
function P.on_line(e)
    local ev = P.parse(e);
    if (ev == nil) then return nil; end
    P.seq = P.seq + 1;
    ev.seq, ev.t = P.seq, (e.t or os.time());
    if (ev.kind == 'gil') then P.gil = P.gil + (ev.amount or 0); end
    local l = P.events;
    l[#l + 1] = ev;
    if (#l > P.MAX) then table.remove(l, 1); end
    return ev;
end
function P.clear() P.events, P.gil, P.seq = {}, 0, 0; end

local KIND = { tell = { 'chat', 'purple' }, loot = { 'bag', 'teal' }, gil = { 'coin', 'yellow' }, kill = { 'swords', 'red' } };

function P.counts()
    local c = { 0, 0, 0, 0, 0 };
    for _, ev in ipairs(P.events) do
        c[1] = c[1] + 1;
        for i, f in ipairs(P.FILTERS) do if (f.key == ev.kind) then c[i] = c[i] + 1; end end
    end
    return c;
end

function P.sections()
    local key = (P.FILTERS[P.filter] or P.FILTERS[1]).key;
    local rows = {};
    for i = #P.events, 1, -1 do
        local ev = P.events[i];
        if (key == nil or ev.kind == key) then
            local k = KIND[ev.kind] or { 'dot', 'gray' };
            local when = os.date('%H:%M', ev.t or 0);
            rows[#rows + 1] = { title = ev.title, sub = when .. '  ' .. (ev.sub or ''), h = 50, icon = k[1], icon_bg = C[k[2]] or C.tint,
                title_col = (ev.kind == 'gil' and (ev.amount or 0) < 0) and C.red or nil };
        end
    end
    local secs = {};
    if (key == 'gil' or key == nil) then
        local g = P.gil;
        if (g ~= 0) then secs[1] = { rows = { { title = 'Your gil this session', value = ((g > 0) and '+' or '') .. g, h = 40 } } }; end
    end
    secs[#secs + 1] = { rows = rows, footer = 'This session only; nothing is saved.' };
    return secs, #rows;
end

local CHIP_H = 44;

local function measure(secs)
    local total = 12 + CHIP_H;
    for _, s in ipairs(secs) do
        total = total + (s.header and 24 or 6) + (s.footer and 22 or 0);
        for _, r in ipairs(s.rows) do total = total + (r.h or K.T.row); end
    end
    return total;
end

function P.spec(ctx)
    if (#P.events == 0) then
        return { title = 'History', back = 'Menu', state = 'empty', want_h = 220,
            empty = { glyph = 'list', title = 'Nothing yet', sub = 'Tells, loot, gil and kills from this session show here' } };
    end
    return { title = 'History', back = 'Menu', want_h = measure((P.sections())) };
end

function P.draw(ctx, dl, pg)
    local c = P.counts();
    local items = {};
    for i, f in ipairs(P.FILTERS) do items[i] = { label = f.label, count = c[i] }; end
    local zc = K.zone('##pg_history_chips', pg.x, pg.y, pg.w, CHIP_H);
    local t = K.chips(dl, zc, K.scroll('pg_history_chips'), pg.x + K.T.margin, pg.y + 6, pg.w - 2 * K.T.margin, 32, items, P.filter);
    if (t) then P.filter = t; K.scroll_reset('pg_history'); end
    local secs, n = P.sections();
    local ly, lh = pg.y + CHIP_H, pg.h - CHIP_H;
    local z = K.zone('##pg_history_list', pg.x, ly, pg.w, lh);
    if (n == 0) then
        K.empty(dl, pg.x, ly, pg.w, lh, 'list', 'None of these yet', nil);
        return;
    end
    K.list(dl, z, K.scroll('pg_history'), pg.x, ly, pg.w, lh, secs, { top = -6 });   -- (read only: no row has a key)
end

function P.handle(ctx, pg)
    if (pg.close) then return 'close'; end
    if (pg.back) then return 'menu'; end
    return nil;
end

return P;
