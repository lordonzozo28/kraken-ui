-- xi_pg_macro.lua (pg-macro): the Macros page in the one frame (xi_ui_page): the game's macro books, their sets and
-- the macros in a set, and a macro run on one clear tap on its named row.
--   Data: the client's own files, USER/<character>/mcr*.dat (one file a set: mcr.dat is book 1 set 1, mcrN.dat is
--   book N // 10 + 1, set N % 10 + 1; 24 bytes of header, then 20 macros of 380 bytes: 4, six lines of 61, the name in
--   9, 1 -- the layout host/touch.c already reads for the pad's macro row). Book names: mcr.ttl (a GUESS at its
--   layout: 24 bytes then 20 names of 16; anything else and the books are "Book N").
--   Where USER is: the host does not tell Lua (touch.c knows the file the game last opened, k32_last_macro_file, but
--   it is not exposed). The page looks in a few places (xi.macro_dir if a host ever sets it, then folders near the
--   install); one character folder with an mcr.dat found is used, anything else (none, or several and no way to tell
--   whose) and the page degrades: books and sets only, switched with the game's own /macro book N, /macro set N, and
--   editing in the game's Macros window (ctx.open_menu('macro'), the Menu tile's old path).
--   Running: /macro book N, /macro set N, then the macro's lines through the command queue (G.cmd), one line a step,
--   never faster than GAP seconds apart, a /wait n line holding the next n seconds (at most 30). A macro the page cannot
--   read whole (a line with auto-translate or other non-ASCII bytes, a line that is plain text and would be said
--   aloud, a /say /shout /yell line) does not run from here: its row offers the set instead (press it on the pad).
--   Nothing runs by itself: only a tap on a named macro row; a new tap replaces a run in progress; Stop stops it.
local K = require('xi_ui_ios');
local G = require('xi_ui_game');
local C = K.C;

local P = { view = 'books', book = nil, set = nil, run = nil, last = nil };
P.GAP = 0.6;          -- seconds between two lines (the game's own pace for a macro is a line a few frames apart; never a burst)
P.BOOKS, P.SETS = 20, 10;
P.MCR_SIZE, P.MCR_HEAD, P.MCR_EACH = 7624, 24, 380;

-------------------------------------------------------------------------------- the files

-- the file a set lives in: book 1 set 1 is mcr.dat; else mcr<n>.dat with n = (book - 1) * 10 + set - 1
function P.file_of(book, set)
    local n = (book - 1) * 10 + (set - 1);
    return (n == 0) and 'mcr.dat' or ('mcr' .. n .. '.dat');
end

local function cstr(s, i, n)   -- the bytes s[i .. i + n - 1] up to the first NUL
    local raw = s:sub(i, i + n - 1);
    local z = raw:find('\0', 1, true);
    if (z) then raw = raw:sub(1, z - 1); end
    return raw;
end

-- printable ASCII only; anything else (Shift-JIS, auto-translate's 0xFD ... 0xFD) makes the line "unreadable"
local function ascii(s) return not s:find('[^\32-\126]'); end
local function trim(s) return (tostring(s or ''):gsub('^%s+', ''):gsub('%s+$', '')); end

-- one set's 20 macros from the file's bytes: { name, lines = {..}, readable }, 1-10 Ctrl 1-0, 11-20 Alt 1-0.
-- nil when the bytes are not a macro file (the size)
function P.parse(bytes)
    if (type(bytes) ~= 'string' or #bytes < P.MCR_SIZE) then return nil; end
    local out = {};
    for m = 0, 19 do
        local base = P.MCR_HEAD + m * P.MCR_EACH + 1;
        local lines, readable = {}, true;
        for l = 0, 5 do
            local raw = cstr(bytes, base + 4 + l * 61, 61);
            if (not ascii(raw)) then readable = false; raw = raw:gsub('[^\32-\126]', '?'); end
            raw = trim(raw);
            if (raw ~= '') then lines[#lines + 1] = raw; end
        end
        local name = cstr(bytes, base + 4 + 6 * 61, 9);
        if (not ascii(name)) then name = name:gsub('[^\32-\126]', '?'); end
        out[m + 1] = { name = trim(name), lines = lines, readable = readable };
    end
    return out;
end

-- book names from mcr.ttl (a GUESS: 24 bytes then 20 names of 16); nil when the size is not that
function P.parse_titles(bytes)
    if (type(bytes) ~= 'string' or #bytes ~= 24 + 20 * 16) then return nil; end
    local out = {};
    for b = 0, 19 do
        local n = cstr(bytes, 25 + b * 16, 16);
        out[b + 1] = (ascii(n) and trim(n) ~= '') and trim(n) or nil;
    end
    return out;
end

-- why a macro does not run from here (nil: it can): the lines must all be commands the page may send
local SAID = { ['/s'] = true, ['/say'] = true, ['/sh'] = true, ['/shout'] = true, ['/y'] = true, ['/yell'] = true };
function P.why_not(mac)
    if (mac == nil or #mac.lines == 0) then return 'empty'; end
    if (not mac.readable) then return 'auto-translate text'; end
    for _, l in ipairs(mac.lines) do
        if (l:sub(1, 1) ~= '/') then return 'a line of plain text'; end
        if (SAID[(l:match('^(/%S+)') or ''):lower()]) then return 'a line said aloud'; end
    end
    return nil;
end

-- (tests) the reader: a whole file's bytes, nil when it cannot be read
function P.read_file(path)
    local f = io.open(path, 'rb');
    if (f == nil) then return nil; end
    local s = f:read('*a');
    f:close();
    return s;
end

local function list_dirs(dir)
    if (not (xi and xi.fs and xi.fs.list)) then return {}; end
    local ok, t = pcall(xi.fs.list, dir, true);
    return (ok and type(t) == 'table') and t or {};
end

-- the character's macro folder: one found, else nil and why
function P.find_dir()
    if (P.dir_tried) then return P.dir, P.dir_why; end
    P.dir_tried = true;
    local roots = {};
    if (xi and type(xi.macro_dir) == 'string') then roots[#roots + 1] = { xi.macro_dir, true }; end   -- (a host that tells us: the folder itself)
    local okI, inst = pcall(function () return AshitaCore:GetInstallPath(); end);
    if (okI and type(inst) == 'string') then
        for _, rel in ipairs({ '/../USER', '/../../USER', '/../FINAL FANTASY XI/USER', '/../SquareEnix/FINAL FANTASY XI/USER' }) do
            roots[#roots + 1] = { inst .. rel, false };
        end
    end
    local found = {};
    for _, r in ipairs(roots) do
        if (r[2]) then
            if (P.read_file(r[1] .. '/mcr.dat')) then P.dir = r[1]; return P.dir; end
        else
            for _, d in ipairs(list_dirs(r[1])) do
                local full = r[1] .. '/' .. d;
                local f = io.open(full .. '/mcr.dat', 'rb');
                if (f) then f:close(); found[#found + 1] = full; end
            end
            if (#found > 0) then break; end
        end
    end
    if (#found == 1) then P.dir = found[1]; return P.dir; end
    P.dir_why = (#found == 0) and 'The macro files were not found.' or ('Macro files for ' .. #found .. ' characters: not sure whose.');
    return nil, P.dir_why;
end
function P.reset_files() P.dir_tried, P.dir, P.dir_why, P.cache, P.titles = nil, nil, nil, {}, nil; end
P.cache = {};

function P.load_set(book, set)
    local dir = P.find_dir();
    if (dir == nil) then return nil; end
    local k = book .. ':' .. set;
    if (P.cache[k] == nil) then P.cache[k] = P.parse(P.read_file(dir .. '/' .. P.file_of(book, set))) or false; end
    return P.cache[k] or nil;
end
function P.book_name(book)
    if (P.titles == nil) then
        local dir = P.find_dir();
        P.titles = (dir and P.parse_titles(P.read_file(dir .. '/mcr.ttl'))) or false;
    end
    return (P.titles and P.titles[book]) or ('Book ' .. book);
end

-------------------------------------------------------------------------------- running

-- the lines to send: the game's palette onto the macro's set first, then its own lines
function P.plan(book, set, mac)
    local out = { '/macro book ' .. book, '/macro set ' .. set };
    if (mac) then for _, l in ipairs(mac.lines) do out[#out + 1] = l; end end
    return out;
end

-- start: one line now; the rest from P.tick (the page shut or not: fullui's refresh ticks it)
function P.start(lines, label, now)
    P.run = { lines = lines, i = 1, at = now or G.now(), label = label };
    P.tick(now);
end
function P.stop() P.run = nil; end
function P.tick(now)
    local r = P.run;
    if (r == nil) then return nil; end
    now = now or G.now();
    if (now < r.at) then return 'waiting'; end
    local l = r.lines[r.i];
    if (l == nil) then P.run = nil; P.last = r.label; return 'done'; end
    r.i = r.i + 1;
    local w = l:lower():match('^/wait%s*([%d%.]*)');
    if (w) then r.at = now + math.min(30, tonumber(w) or 1);
    else
        P.send(l);
        r.at = now + P.GAP;
    end
    if (r.i > #r.lines) then P.run = nil; P.last = r.label; return 'done'; end
    return 'waiting';
end
function P.send(l) G.cmd(l); end   -- (the command queue; tests replace it)

-------------------------------------------------------------------------------- the page

local SLOT = { 'Ctrl 1', 'Ctrl 2', 'Ctrl 3', 'Ctrl 4', 'Ctrl 5', 'Ctrl 6', 'Ctrl 7', 'Ctrl 8', 'Ctrl 9', 'Ctrl 0',
    'Alt 1', 'Alt 2', 'Alt 3', 'Alt 4', 'Alt 5', 'Alt 6', 'Alt 7', 'Alt 8', 'Alt 9', 'Alt 0' };
P.SLOT = SLOT;

local function running_sec()
    local r = P.run;
    if (r == nil) then return nil; end
    return { header = 'Running', rows = { { key = 'stop', title = 'Stop ' .. tostring(r.label), sub = ('line %d of %d'):format(math.min(r.i, #r.lines), #r.lines),
        h = 50, icon = 'xmark', icon_bg = C.red, stop = true } } };
end

local function edit_row() return { key = 'edit', title = 'Edit in the game\'s window', icon = 'pencil', icon_bg = C.gray, chevron = true, edit = true }; end

function P.sections(ctx)
    local secs = {};
    local rs = running_sec();
    if (rs) then secs[#secs + 1] = rs; end
    if (P.view == 'set' and P.book and P.set) then
        local set = P.load_set(P.book, P.set);
        if (set == nil) then
            secs[#secs + 1] = { header = P.book_name(P.book) .. ', set ' .. P.set, rows = {
                { key = 'use', title = 'Use this set', sub = 'The game\'s palette on it: press its macros on the pad', h = 50, icon = 'gamepad', icon_bg = C.tint, use = true } },
                footer = P.dir_why or 'This set could not be read.' };
        else
            for half = 0, 1 do
                local rows = {};
                for i = 1, 10 do
                    local n = half * 10 + i;
                    local mac = set[n];
                    if (mac.name ~= '' or #mac.lines > 0) then
                        local why = P.why_not(mac);
                        local named = mac.name ~= '';
                        rows[#rows + 1] = { key = named and ('mac:' .. n) or nil, mac = mac, n = n, h = 50,
                            title = named and mac.name or '(no name)', title_col = (not named) and C.label3 or nil,
                            sub = SLOT[n] .. '  ' .. (why and ('press on the pad: ' .. why) or (mac.lines[1] or '')),
                            value = why and nil or (#mac.lines .. (#mac.lines == 1 and ' line' or ' lines')),
                            icon = why and 'list' or 'bolt', icon_bg = why and C.gray or C.orange, why = why };
                    end
                end
                if (#rows > 0) then secs[#secs + 1] = { header = (half == 0) and 'Ctrl' or 'Alt', rows = rows }; end
            end
            if (#secs == (rs and 1 or 0)) then secs[#secs + 1] = { rows = { { title = 'No macros in this set', title_col = C.label2 } } }; end
            secs[#secs + 1] = { rows = { { key = 'use', title = 'Use this set', icon = 'gamepad', icon_bg = C.tint, use = true }, edit_row() },
                footer = 'A tap on a named macro runs it: the set, then its lines.' };
        end
        return secs;
    end
    if (P.view == 'book' and P.book) then
        local rows = {};
        for s = 1, P.SETS do
            rows[#rows + 1] = { key = 'set:' .. s, set = s, title = 'Set ' .. s, chevron = true, icon = 'list', icon_bg = C.indigo };
        end
        secs[#secs + 1] = { header = P.book_name(P.book), rows = rows };
        return secs;
    end
    local rows = {};
    for b = 1, P.BOOKS do rows[#rows + 1] = { key = 'book:' .. b, book = b, title = P.book_name(b), chevron = true, icon = 'book', icon_bg = C.orange }; end
    local _, why = P.find_dir();
    secs[#secs + 1] = { header = 'Macro books', rows = rows, footer = why and (why .. ' Sets switch; macros press on the pad.') or nil };
    secs[#secs + 1] = { rows = { edit_row() } };
    return secs;
end

local function measure(secs)
    local total = 12;
    for _, s in ipairs(secs) do
        total = total + (s.header and 24 or 6) + (s.footer and 22 or 0);
        for _, r in ipairs(s.rows) do total = total + (r.h or K.T.row); end
    end
    return total;
end

function P.spec(ctx)
    local title, back = 'Macros', 'Menu';
    if (P.view == 'book' and P.book) then title, back = P.book_name(P.book), 'Macros';
    elseif (P.view == 'set' and P.book and P.set) then title, back = 'Set ' .. P.set, P.book_name(P.book); end
    return { title = title, back = back, want_h = measure(P.sections(ctx)) };
end

local function go(v) P.view = v; K.scroll_reset('pg_macro_' .. v); end

function P.draw(ctx, dl, pg)
    local z = K.zone('##pg_macro_list', pg.x, pg.y, pg.w, pg.h);
    local secs = P.sections(ctx);
    P.secs = secs;
    local r = K.list(dl, z, K.scroll('pg_macro_' .. tostring(P.view)), pg.x, pg.y, pg.w, pg.h, secs, { top = -6 });
    if (r == nil) then return; end
    if (r.stop) then P.stop();
    elseif (r.book) then P.book = r.book; go('book');
    elseif (r.set) then P.set = r.set; go('set');
    elseif (r.use and P.book and P.set) then
        P.start(P.plan(P.book, P.set, nil), P.book_name(P.book) .. ' set ' .. P.set, G.now()); K.haptic('medium');
    elseif (r.edit) then P.open_edit = true;
    elseif (r.mac and P.book and P.set) then
        if (r.why) then P.start(P.plan(P.book, P.set, nil), 'set ' .. P.set, G.now());   -- (not runnable here: the set, the pad presses it)
        else P.start(P.plan(P.book, P.set, r.mac), r.mac.name, G.now()); end
        K.haptic('medium');
    end
end

function P.handle(ctx, pg)
    if (P.open_edit) then
        P.open_edit = nil;
        if (ctx.open_menu) then ctx.open_menu('macro', 'Macros'); end   -- (the host's whitelist has 'macro'; the driver takes it there)
        return 'close';
    end
    if (pg.close) then P.view = 'books'; return 'close'; end
    if (pg.back) then
        if (P.view == 'set') then go('book'); return nil; end
        if (P.view == 'book') then go('books'); return nil; end
        return 'menu';
    end
    return nil;
end

return P;
