--[[ xi_pages.lua (fullui-tray): the one page / slot model for the tray, the band and the search (a shared library:
pure Lua, no drawing, no game reads; its callers give it what it needs).

Onzozo (r17h): "I love rearranging the Frequent tray ... multiple pages I make and swipe between (page 2 = heals) ... any
action in a slot: a spell, an ability, a weapon skill, an item, a macro or a command line". It takes the place of the
game's macro palettes and the band pages.

  A book is a character and job's pages:  { cur = 1, pages = { page, ... } }
  A page:                                 { name = 'Frequent', own = true|nil, [1..n] = slot, ... }
                                          (its slots are its array part: the tray's old favourites list is a page as it
                                          was, so a saved tray is page 1 unchanged; own: the player arranged it, so
                                          nothing is filled in for them, empty included)
  A slot:                                 { k, name, p, line?, label? }
      k     'ma' spell | 'ja' ability | 'ws' weapon skill | 'pet' pet command | 'item' an item by name |
            'cmd' a command line (a macro: several lines, ';' between lines that each start with '/'; '/wait n' waits)
      p     its place in the grid (1 .. rows x cols, row by row, gaps allowed)
      line  (cmd) the line(s) as typed       label (cmd) the name shown (else the first command's word)

    local P = require('xi_pages')
    P.book(books, key, legacy)   the book for a key (made on first use; legacy: an old favourites list becomes page 1)
    P.page(book [, i])           a page (the current one)          P.go(book, i)      to a page (wraps: a swipe)
    P.add(book [, name])         a new page after the last, current -> its index (nil, why at P.MAX_PAGES)
    P.rename(book, i, name)      P.move(book, i, to)       P.remove(book, i)   (the last page stays: false, why)
    P.cmd_slot(text [, label])   a command slot from a typed line -> slot | nil, why (a line not starting with '/' is
                                 refused: nothing typed for a slot is ever said aloud)
    P.lines(slot)                a command slot's lines
    P.Run.start(lines, send, now), P.Run.tick(now)   a macro's lines in order, '/wait n' between them, fail fast
    P.score(name, q)             how well a name matches a query (0: not at all); P.search(entries, q, max)
--]]
local P = {};

P.MAX_PAGES = 10;
P.FIRST = 'Frequent';
P.KIND = { ma = 'Spell', ja = 'Ability', ws = 'Weapon skill', pet = 'Pet command', item = 'Item', cmd = 'Command' };

local function trim(s) return (tostring(s or ''):gsub('^%s+', ''):gsub('%s+$', '')); end
P.trim = trim;

-------------------------------------------------------------------------------- books and pages

function P.new_book(first)
    local pg = first or {};
    pg.name = (type(pg.name) == 'string' and pg.name ~= '') and pg.name or P.FIRST;
    return { cur = 1, pages = { pg } };
end

-- a book whose shape went wrong (a hand-edited save, an old version) is mended, never thrown away
local function mend(b)
    if (type(b.pages) ~= 'table' or #b.pages == 0) then b.pages = { { name = P.FIRST } }; end
    for i = #b.pages, 1, -1 do if (type(b.pages[i]) ~= 'table') then table.remove(b.pages, i); end end
    if (#b.pages == 0) then b.pages = { { name = P.FIRST } }; end
    for i, pg in ipairs(b.pages) do if (type(pg.name) ~= 'string' or pg.name == '') then pg.name = (i == 1) and P.FIRST or ('Page ' .. i); end end
    b.cur = math.max(1, math.min(#b.pages, math.floor(tonumber(b.cur) or 1)));
    return b;
end
P.mend = mend;

function P.book(books, key, legacy)
    local b = books[key];
    if (type(b) ~= 'table') then
        b = P.new_book(type(legacy) == 'table' and legacy or nil);
        books[key] = b;
    end
    return mend(b);
end

function P.page(book, i) return book.pages[i or book.cur]; end
function P.count(book) return #book.pages; end

function P.go(book, i)
    local n = #book.pages;
    i = math.floor(tonumber(i) or 1);
    if (i < 1) then i = n; elseif (i > n) then i = 1; end
    book.cur = i;
    return i;
end

-- a name not used yet: 'Page 2', 'Page 3' ...
function P.free_name(book, base)
    local used = {};
    for _, pg in ipairs(book.pages) do used[pg.name:lower()] = true; end
    base = trim(base);
    if (base ~= '' and not used[base:lower()]) then return base; end
    local stem = (base ~= '') and base or 'Page';
    for n = 2, 99 do local c = stem .. ' ' .. n; if (not used[c:lower()]) then return c; end end
    return stem;
end

function P.add(book, name)
    if (#book.pages >= P.MAX_PAGES) then return nil, ('%d pages at most'):format(P.MAX_PAGES); end
    book.pages[#book.pages + 1] = { name = P.free_name(book, name), own = true };
    book.cur = #book.pages;
    return book.cur;
end

function P.rename(book, i, name)
    local pg = book.pages[i];
    name = trim(name):gsub('[%c]', '');
    if (pg == nil) then return false, 'no such page'; end
    if (name == '') then return false, 'a page needs a name'; end
    if (#name > 24) then name = name:sub(1, 24); end
    pg.name = name;
    return true;
end

-- the page at i to the place `to` (1 .. n); the current page stays the one the player is on
function P.move(book, i, to)
    local n = #book.pages;
    if (book.pages[i] == nil) then return false, 'no such page'; end
    to = math.max(1, math.min(n, math.floor(tonumber(to) or i)));
    if (to == i) then return true; end
    local cur = book.pages[book.cur];
    local pg = table.remove(book.pages, i);
    table.insert(book.pages, to, pg);
    for j, q in ipairs(book.pages) do if (q == cur) then book.cur = j; end end
    return true;
end

function P.remove(book, i)
    if (#book.pages <= 1) then return false, 'the last page stays'; end
    if (book.pages[i] == nil) then return false, 'no such page'; end
    local cur = book.pages[book.cur];
    table.remove(book.pages, i);
    book.cur = 1;
    for j, q in ipairs(book.pages) do if (q == cur) then book.cur = j; end end
    if (cur == nil or book.pages[book.cur] ~= cur) then book.cur = math.max(1, math.min(#book.pages, i)); end
    return true;
end

-- every slot of every page: { slot, page index, page name }
function P.all_slots(book)
    local out = {};
    for i, pg in ipairs(book.pages) do for _, s in ipairs(pg) do out[#out + 1] = { s, i, pg.name }; end end
    return out;
end

-------------------------------------------------------------------------------- command slots (macros)

-- the lines of a command slot: split at ';' only where every part starts with '/' ("/ja Provoke <t>; /wait 1; /ma
-- Flash <t>"), so a chat line with a ';' in it ("/p pull; then rest") stays one line
function P.split(text)
    text = trim(text);
    local parts = {};
    for part in (text .. ';'):gmatch('(.-);') do parts[#parts + 1] = trim(part); end
    if (#parts > 1) then
        for _, p in ipairs(parts) do if (p:sub(1, 1) ~= '/') then return { text }; end end
        local out = {};
        for _, p in ipairs(parts) do if (p ~= '') then out[#out + 1] = p; end end
        return out;
    end
    return { text };
end

function P.lines(slot)
    if (slot == nil or slot.k ~= 'cmd') then return {}; end
    return P.split(slot.line or '');
end

-- a command slot from a typed line: every line must be a command ('/...'): a slot never says plain text aloud
function P.cmd_slot(text, label)
    local lines = P.split(text);
    if (#lines == 0 or (#lines == 1 and lines[1] == '')) then return nil, 'Type a command, like /heal'; end
    for _, l in ipairs(lines) do
        if (l:sub(1, 1) ~= '/') then return nil, 'A command starts with /'; end
        if (#l > 120) then return nil, 'That line is too long'; end
    end
    if (#lines > 8) then return nil, '8 lines at most'; end
    local name = trim(label);
    if (name == '') then
        -- the first line that is not a /wait: its command's word and its first quoted name ('/ma "Cure IV" <me>' -> Cure IV)
        for _, l in ipairs(lines) do
            if (not l:lower():match('^/wait')) then
                name = l:match('"([^"]+)"') or l:match('^/(%S+)') or l;
                break;
            end
        end
    end
    return { k = 'cmd', name = name:sub(1, 24), line = table.concat(lines, '; ') };
end

-- a macro's lines run in order; '/wait n' (seconds, at most 30) holds the next. One at a time: a new one replaces it.
-- A line the sender refuses (an error) stops the rest (fail fast) and says which.
P.Run = { q = nil };
function P.Run.start(lines, send, now)
    P.Run.q = { lines = lines, i = 1, at = now or 0, send = send };
    return P.Run.tick(now);
end
function P.Run.tick(now)
    local q = P.Run.q;
    if (q == nil) then return nil; end
    while (q.i <= #q.lines and (now or 0) >= q.at) do
        local l = q.lines[q.i];
        q.i = q.i + 1;
        local w = l:lower():match('^/wait%s*([%d%.]*)');
        if (w) then q.at = (now or 0) + math.min(30, tonumber(w) or 1);
        else
            local ok, err = pcall(q.send, l);
            if (not ok) then P.Run.q = nil; return 'failed', ('line %d: %s'):format(q.i - 1, tostring(err)); end
        end
    end
    if (q.i > #q.lines) then P.Run.q = nil; return 'done'; end
    return 'waiting';
end

-------------------------------------------------------------------------------- search

-- "cure 4" finds Cure IV: a number at a word's end also matches as a Roman numeral
local ROMAN = { '', 'II', 'III', 'IV', 'V', 'VI', 'VII', 'VIII', 'IX', 'X' };
local function roman(q)
    return (q:gsub('(%s)(%d+)$', function (sp, d) local n = tonumber(d); if (n and n >= 2 and n <= 10) then return sp .. ROMAN[n]:lower(); end end));
end

-- a name against a query (both any case): 0 none; the whole name 100, its start 80, a word's start 60, the words of the
-- query each a word's start in order ("ab ii" Absorb-... no; "cu iv" Cure IV) 50, inside it 30
function P.score(name, q)
    name = tostring(name or ''):lower();
    q = trim(q):lower();
    if (q == '' or name == '') then return 0; end
    local best = 0;
    for _, qq in ipairs({ q, roman(q) }) do
        local s = 0;
        if (name == qq) then s = 100;
        elseif (name:sub(1, #qq) == qq) then s = 80;
        elseif (name:find('[%s%-:\'"%(]' .. qq:gsub('%p', '%%%0'))) then s = 60;
        else
            -- each word of the query starts a word of the name, in order
            local at, all = 1, true;
            for w in qq:gmatch('%S+') do
                local wp = w:gsub('%p', '%%%0');
                local i = name:find('^' .. wp, at) or name:find('[%s%-:]' .. wp, at);
                if (i == nil) then all = false; break; end
                at = i + 1;
            end
            if (all and qq:find('%s')) then s = 50;
            elseif (name:find(qq, 1, true)) then s = 30; end
        end
        if (s > best) then best = s; end
    end
    return best;
end

-- entries: { name, rank? (a small bonus: on a page, used often), ... } -> the matches, best first (ties: rank, then a
-- shorter name, then A-Z); max results
function P.search(entries, q, max)
    local out = {};
    for _, e in ipairs(entries) do
        local s = P.score(e.name, q);
        if (e.also) then local s2 = P.score(e.also, q) - 10; if (s2 > s) then s = s2; end end   -- (roe) the words it is also known by
        if (s > 0) then out[#out + 1] = { e = e, s = s + (e.rank or 0) }; end
    end
    table.sort(out, function (a, b)
        if (a.s ~= b.s) then return a.s > b.s; end
        local an, bn = a.e.name or '', b.e.name or '';
        if (#an ~= #bn) then return #an < #bn; end
        return an < bn;
    end);
    local res = {};
    for i = 1, math.min(#out, max or 50) do res[i] = out[i].e; end
    return res;
end

return P;
