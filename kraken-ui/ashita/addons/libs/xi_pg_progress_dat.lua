--[[ xi_pg_progress_dat.lua (r17n missions): the game's own quest and mission log text, read from the client's DAT files
the game itself reads for its Quests / Missions windows. READ ONLY: a file is opened, read and closed; nothing is sent.

  Where it is: one d_msg string file a log (ROM/.../*.DAT, found through VTABLE / FTABLE by the host's
  xi.res.file_path(file id)). Each entry is { the id the 0x056 log uses, the name, the game's text }:
    quests    "Client: <who> (<where>)\nSummary:\n <what they want>"           (every quest)
    missions  "Mission Orders:\n <what to do>"                                    (most missions)
  Storylines told in chapters (Promathia, Adoulin, Rhapsodies, Voracious Resurgence) mark a mission with "__" (one
  "__" a level of nesting); an entry without it is the chapter's title and has no orders. Every storyline file but the
  nations' has an entry 1000: the game's own "To begin ..." text (where its first scene is). Placeholder entries
  (names in Japanese in the English file, "FR Quest 0") are the game's unused ids and are never shown.
  English file ids (checked on the 2026-12 client); the Japanese file of each is 120 before it.

    local Q = require('xi_pg_progress_dat')
    Q.log('missions', 'zilart')  -> L or nil (neither the file nor the generated names table readable)
      L.list   the entries in the file's order: { id, name, desc, header, depth, chapter, begin, junk }
      L.by     [id] = the entry the game's log shows for that id (a mission before a chapter title of the same id)
      L.first  the lowest id of a mission;  L.begin  the "To begin" entry (id 1000) or nil
      L.from   'file' (the DAT itself), 'names' (12-11d: the file not readable here, so the generated English names of
               xi_pg_progress_names, no descriptions) or 'sim' (the previews)
    Q.paragraphs(desc) -> { "Client: ...", "Summary:", "..." }: the game's lines joined into paragraphs

  Previews: Q.sim = { [file id] = { { id, name, desc }, ... } } stands in for the files (raw, as the file holds them).
  Q.path(fid) may be replaced (the checks point it at a local install). --]]
local okT, Tx = pcall(require, 'xi_text');
if (not okT) then Tx = nil; end

local Q = { cache = {}, sim = nil };

Q.JA_OFFSET = 120;
Q.FILES = {
    quests = { sandoria = 55706, bastok = 55707, windurst = 55708, jeuno = 55709, other = 55710, outlands = 55711,
        ahturhgan = 55712, abyssea = 55713, crystalwar = 55722, adoulin = 55739, coalition = 55740 },
    missions = { sandoria = 55715, bastok = 55716, windurst = 55717, zilart = 55718, promathia = 55719, ahturhgan = 55721,
        wotg = 55723, acp = 55735, amk = 55736, asa = 55737, adoulin = 55738, rhapsodies = 55741, tvr = 55742 },
};
-- the files whose entry 0 is the storyline's own title and blurb (not a mission)
Q.TITLE0 = { acp = true, amk = true, asa = true, rhapsodies = true, tvr = true };

-------------------------------------------------------------------------------- reading a file

function Q.path(fid)
    if (xi and xi.res and type(xi.res.file_path) == 'function') then
        local ok, p = pcall(xi.res.file_path, fid);
        if (ok and type(p) == 'string' and p ~= '') then return p; end
    end
    return nil;
end

local byte, char, sub, concat = string.byte, string.char, string.sub, table.concat;
local bxor = (bit and bit.bxor) or function (a, b)
    local r, m = 0, 1;
    for _ = 1, 8 do
        local x, y = a % 2, b % 2;
        if (x ~= y) then r = r + m; end
        a, b, m = (a - x) / 2, (b - y) / 2, m * 2;
    end
    return r;
end

-- the entries of a d_msg file: { { sub1, sub2, ... } } (a number sub as a number, a text sub as its raw bytes)
local function parse(d)
    if (type(d) ~= 'string' or #d < 0x40 or sub(d, 1, 5) ~= 'd_msg') then return nil; end
    local xr = (byte(d, 0x0B) or 0) + (byte(d, 0x0C) or 0) * 256 == 1;
    local function b(o) local v = byte(d, o + 1) or 0; if (xr and o >= 0x40) then v = bxor(v, 0xFF); end return v; end
    local function u32(o) return b(o) + b(o + 1) * 256 + b(o + 2) * 65536 + b(o + 3) * 16777216; end
    local function text(o, lim)
        local t, i = {}, o;
        while (i < lim) do
            local c = b(i);
            if (c == 0) then break; end
            t[#t + 1] = char(c);
            i = i + 1;
        end
        return concat(t);
    end
    local idx, stride, cnt = u32(0x1C), u32(0x20), u32(0x28);
    if (cnt > #d / 4) then return nil; end
    local out = {};
    for i = 0, cnt - 1 do
        local o, s;
        if (idx ~= 0) then o, s = u32(0x40 + i * 8) + 0x40 + idx, u32(0x44 + i * 8);
        else o, s = 0x40 + i * stride, stride; end
        local lim = math.min(o + s, #d);
        local n = (o + 4 <= lim) and u32(o) or 0;
        local e = {};
        for k = 0, math.min(n, 32) - 1 do
            local so, kind = u32(o + 4 + k * 8), u32(o + 8 + k * 8);
            if (kind == 1) then e[#e + 1] = (o + so + 4 <= lim) and u32(o + so) or 0;
            else e[#e + 1] = (o + so + 0x1C <= lim) and text(o + so + 0x1C, lim) or ''; end
        end
        out[#out + 1] = e;
    end
    return out;
end
Q.parse = parse;

-- (12-11d quests) the names the game's English files hold, generated from them (xi_pg_progress_names): for a host that
-- cannot open the files at run time. Names only, so a log from it has no description (the page shows none).
function Q.names_table()
    if (Q.names == nil) then
        local ok, N = pcall(require, 'xi_pg_progress_names');
        Q.names = (ok and type(N) == 'table') and N or false;
    end
    return Q.names or nil;
end

-- the raw entries of a file and where they came from: 'sim' | 'file' | 'names'
local function raw_entries(fid)
    if (Q.sim) then return Q.sim[fid], 'sim'; end
    local p = Q.path(fid);
    local f = p and io.open(p, 'rb');
    if (f) then
        local d = f:read('*a');
        f:close();
        local r = parse(d);
        if (r and #r > 0) then return r, 'file'; end
    end
    local N = Q.names_table();
    local t = N and N[fid];
    if (type(t) ~= 'table') then return nil; end
    local out = {};
    for i, e in ipairs(t) do out[i] = { e[1], e[2] }; end
    return out, 'names';
end

-------------------------------------------------------------------------------- text

-- the language the game's names are read in: Japanese when the host's default reads Japanese ('ja' | 'en')
function Q.lang()
    if (Q.force_lang) then return Q.force_lang; end
    if (Q.lang_was) then return Q.lang_was; end
    local l = 'en';
    if (xi and xi.res and type(xi.res.string) == 'function') then
        local ok0, d = pcall(xi.res.string, 'jobs.names', 1, 0);
        local ok1, j = pcall(xi.res.string, 'jobs.names', 1, 1);
        local ok2, e = pcall(xi.res.string, 'jobs.names', 1, 2);
        if (ok0 and ok1 and ok2 and type(d) == 'string' and d ~= '' and d == j and d ~= e) then l = 'ja'; end
    end
    Q.lang_was = l;
    return l;
end

-- raw game text to UTF-8 (the English files' two full-width marks first, so plain English stays plain ASCII)
local function clean(s)
    s = tostring(s or '');
    s = s:gsub('\129@', ' '):gsub('\129F', ':');
    if (Tx and Tx.game) then local ok, r = pcall(Tx.game, s); if (ok and type(r) == 'string') then s = r; end end
    s = s:gsub('\r', ''):gsub('\227\128\128', ' ');   -- (U+3000, the ideographic space)
    return s;
end
Q.clean = clean;

local LABEL = { Client = true, Clients = true, Summary = true, ['Mission Orders'] = true, Area = true, Objective = true,
    Recruitment = true, Assignment = true, Reward = true, Rewards = true, Requirement = true, Requirements = true };
-- the game's lines (cut to its window's width) joined into paragraphs: a label line ("Summary:") or a line that starts
-- with a label ("Client: ...") begins one
function Q.paragraphs(desc)
    local out, cur = {}, nil;
    local function flush() if (cur and cur ~= '') then out[#out + 1] = cur; end cur = nil; end
    for line in (tostring(desc or '') .. '\n'):gmatch('([^\n]*)\n') do
        local t = line:gsub('^%s+', ''):gsub('%s+$', '');
        local lab = t:match('^([%a ]+):');
        if (t == '') then flush();
        elseif (lab and LABEL[lab]) or t:match('[:\239\188\154]$') then   -- (U+FF1A, the full-width colon)
            flush();
            cur = t;
            if (t:match('[:\239\188\154]$')) then flush(); end
        else
            cur = (cur and (cur .. ' ') or '') .. t;
        end
    end
    flush();
    return out;
end

-------------------------------------------------------------------------------- one log

local function is_junk(name, id)
    if (name == nil or name == '') then return true; end
    if (name:find('[\128-\255]')) then return true; end           -- (English file: a Japanese placeholder)
    if (name:match('^%u%u ?Quest ?%d+$') or name:match('^%u%u ?Mission ?%d+$')) then return true; end
    return false;
end

local function build(kind, key, fid, en)
    local raw, from = raw_entries(fid);
    if (raw == nil or #raw == 0) then return nil; end
    local tree = false;
    for _, e in ipairs(raw) do if (type(e[2]) == 'string' and e[2]:sub(1, 2) == '__') then tree = true; break; end end
    local L = { kind = kind, key = key, fid = fid, from = from, list = {}, by = {}, first = nil, begin = nil };
    local chapter = nil;
    for i, e in ipairs(raw) do
        local id, rawname, rawdesc = tonumber(e[1]), tostring(e[2] or ''), tostring(e[3] or '');
        if (id ~= nil) then
            local depth, name = 0, rawname;
            while (name:sub(1, 2) == '__') do depth, name = depth + 1, name:sub(3); end
            name = name:gsub('^%+', '');
            local x = { id = id, n = i, depth = depth };
            if (en) then   -- (Japanese: an id the English file shows, else a placeholder)
                x.junk = ((id == 1000) and en.begin or en.by[id]) == nil;
            else
                x.junk = is_junk(name, id);
            end
            x.name = clean(name);
            x.desc = clean(rawdesc):gsub('^%s+', ''):gsub('%s+$', '');
            if (x.desc == '') then x.desc = nil; end
            x.begin = (id == 1000);
            x.header = (not x.begin) and ((tree and depth == 0) or (id == 0 and Q.TITLE0[key] == true));
            -- (the storyline's own title entry is no chapter: "A Moogle Kupo d'Etat" under "A Moogle Kupo d'Etat")
            if (x.header and not (id == 0 and Q.TITLE0[key])) then chapter = x.name; elseif (not x.header) then x.chapter = chapter; end
            L.list[#L.list + 1] = x;
            if (x.begin) then if (not x.junk and L.begin == nil) then L.begin = x; end
            elseif (not x.junk) then
                local have = L.by[id];
                if (have == nil or (have.header and not x.header)) then L.by[id] = x; end   -- (a mission before a chapter title of its id)
                if (not x.header and (L.first == nil or id < L.first)) then L.first = id; end
            end
        end
    end
    return L;
end

-- the log of a storyline / an area, in the game's language; nil: its file not readable here
function Q.log(kind, key)
    local en_fid = Q.FILES[kind] and Q.FILES[kind][key];
    if (en_fid == nil) then return nil; end
    local lang = Q.lang();
    local ck = kind .. '.' .. key .. '.' .. lang;
    local c = Q.cache[ck];
    if (c ~= nil) then return c or nil; end
    local L = build(kind, key, en_fid, nil);
    if (L and lang == 'ja') then
        local J = build(kind, key, en_fid - Q.JA_OFFSET, L);   -- (placeholders known from the English file's names)
        if (J) then L = J; end
    end
    Q.cache[ck] = L or false;
    return L;
end

-- the entries of a log a player can see, in the file's order (no placeholders, no "To begin"), headers included
function Q.entries(L)
    local out = {};
    for _, x in ipairs((L and L.list) or {}) do
        if (not x.junk and not x.begin and L.by[x.id] == x) then out[#out + 1] = x; end
    end
    return out;
end

function Q.reset() Q.cache, Q.lang_was = {}, nil; end

return Q;
