--[[
  xi_item_info -- what an item says about itself, for the Equipment picker, Items and Gear Builder (r17o, Onzozo: "Need to
  know the equipment stats and need to be able to compare equipment"). Pure logic, nothing drawn.

  Where it comes from (the phone):
    the description   IResourceManager:GetItemById(id).Description[1] (host/addons/lua/ashita_core.lua item_of ->
                      xi.res.item, host/addons/res_lua.c, read from the client's item DATs by host/addons/res.c:
                      the game's own text, Shift-JIS with its codes) -> xi_text T.game (UTF-8, element icons named)
    level and jobs    the same record's Level and Jobs (a bit per job id); the game's own "Lv.75 BST" line is
                      drawn by the client from these two fields, not stored as text, so it is built here the same way
    augments          the item's own 28 extra bytes (IInventory:GetContainerItem(bag, i).Extra, host/addons/game.c's
                      item_t at +0x10, a Lua string), decoded here: the bytes' layout and the augment ids' stats as
                      Windower's extdata.lua reads them (xi_augment_data.lua, generated). An id the table lacks is
                      shown as its number and value, never guessed.

    local I = require('xi_item_info')
    I.desc(it)                  the description, UTF-8 lines
    I.summary(it, n)            its first line, cut to n bytes at a character boundary
    I.jobs_text(it)             'Lv.75 BST DRG' / 'Lv.1 All Jobs' (nil when the record has neither)
    I.wear(it, job, lvl)        true, or false and why ('Not for BST', 'Needs Lv.80 (BST is 75)')
    I.augments(it, extra)       { 'Accuracy+5', ... } or nil (not augmented / no bytes)
    I.parse(lines, opts)        { stats = { { key, name, scope, v, pct, src } }, text = { lines shown as they are },
                                  cond = { conditional lines: latent, set, enchantment ... } }
    I.diff(a, b)                rows { key, label, a, b, d, pct, only = 'a' | 'b' | nil } (a, b: I.parse results)
    I.fmt(v, pct)               '+5', '-3%', '0'
--]]

local I = {};
local T = require('xi_text');
local floor = math.floor;

-------------------------------------------------------------------------------- text

-- the game's text as UTF-8; the wave dash a range is written with ('1~5') as '~' whichever way it came (Shift-JIS 0x8160,
-- U+301C, U+FF5E)
function I.text(s)
    if (type(s) ~= 'string' or s == '') then return ''; end
    s = s:gsub('\129\96', '~');
    s = T.game(s);
    s = s:gsub('\227\128\156', '~'):gsub('\239\189\158', '~');
    return s;
end

local function field(r, k)
    if (r == nil) then return nil; end
    local ok, v = pcall(function () return r[k]; end);
    return ok and v or nil;
end
local function num(r, k) return tonumber(field(r, k)) or 0; end

-- the record's text in the language Full UI reads (index 1, as G.item_name: the host's shim has [0] [1] [3] the
-- client's default, [2] Japanese)
local function res_text(r, k)
    local t = field(r, k);
    if (type(t) == 'string') then return t; end
    if (type(t) ~= 'table') then return nil; end
    local s = t[1] or t[0];
    return (type(s) == 'string') and s or nil;
end

local cache = setmetatable({}, { __mode = 'k' });
function I.desc(it)
    if (it == nil) then return {}; end
    local c = cache[it];
    if (c) then return c; end
    local s = res_text(it, 'Description');
    local out = {};
    if (s and s ~= '') then
        s = I.text(s);
        for line in s:gmatch('[^\n]+') do
            line = line:gsub('^%s+', ''):gsub('%s+$', ''):gsub('%s%s+', ' ');
            if (line:find('[%w\128-\255]')) then out[#out + 1] = line; end   -- (a "." placeholder: no text)
        end
    end
    if (type(it) == 'table') then cache[it] = out; end
    return out;
end

function I.summary(it, n)
    local l = I.desc(it)[1];
    if (l == nil) then return nil; end
    return T.cut(l, n or 60);
end

-------------------------------------------------------------------------------- level, jobs, who can wear it

local okG, G = pcall(require, 'xi_ui_game');
if (not okG) then G = nil; end
local function job_abbr(j)
    local s = G and G.job and G.job(j) or nil;
    if (s == nil or s == '') then s = (G and G.JOBS and G.JOBS[j]) or ('Job ' .. j); end
    return s;
end
I.NJOBS = 22;

function I.has_job(jobs, j) return floor(jobs / (2 ^ j)) % 2 == 1; end

function I.jobs_text(it)
    if (it == nil) then return nil; end
    local lv, jobs = num(it, 'Level'), num(it, 'Jobs');
    local parts = {};
    if (lv > 0) then parts[#parts + 1] = 'Lv.' .. lv; end
    if (jobs ~= 0) then
        local all, names = true, {};
        for j = 1, I.NJOBS do
            if (I.has_job(jobs, j)) then names[#names + 1] = job_abbr(j); else all = false; end
        end
        if (all) then parts[#parts + 1] = 'All Jobs'; elseif (#names > 0) then parts[#parts + 1] = table.concat(names, ' '); end
    end
    if (#parts == 0) then return nil; end
    return table.concat(parts, ' ');
end

-- the main job (id) and its level wear it? false and why
function I.wear(it, job, lvl)
    if (it == nil) then return true; end
    job, lvl = tonumber(job) or 0, tonumber(lvl) or 0;
    local jobs, need = num(it, 'Jobs'), num(it, 'Level');
    if (job > 0 and jobs ~= 0 and not I.has_job(jobs, job)) then return false, 'Not for ' .. job_abbr(job); end
    if (lvl > 0 and need > lvl) then return false, ('Needs Lv.%d (%s is %d)'):format(need, job > 0 and job_abbr(job) or 'you', lvl); end
    return true;
end

-------------------------------------------------------------------------------- augments (the item's extra bytes)

local okA, AD = pcall(require, 'xi_augment_data');
if (not okA or type(AD) ~= 'table') then AD = nil; end
I.have_table = AD ~= nil;

local function pair(sys, b1, b2)
    if (sys == 1) then return b1 + (b2 % 8) * 256, floor(b2 / 8);
    elseif (sys == 3) then return b1 + (b2 % 8) * 256, floor((b2 % 128) / 8); end
    return b1, b2;
end
local function signed(v) if (v > 0) then return '+' .. v; end if (v < 0) then return tostring(v); end return ''; end
local function one(sys, id, val)
    if (id == 0) then return nil; end   -- an empty augment slot
    local e = AD and AD.sys[sys] and AD.sys[sys][id];
    if (e == true and AD.sp390) then   -- system 1's 0x390-0x392: a fixed list by value
        local s = AD.sp390[(id - 0x390) * 16 + 545 + val];
        if (s) then return { s }; end
        e = nil;
    end
    if (type(e) ~= 'table') then return { ('Augment %d (value %d)'):format(id, val) }; end
    if (sys == 3) then
        local p = AD.pot[e[2]] or AD.pot.zeros;
        return { e[1] .. signed(p[val] or 0) };
    end
    local out = {};
    for _, v in ipairs(e) do
        if (v[1] ~= 'none') then
            local pot = (val + v[2]) * v[3];
            out[#out + 1] = v[1] .. signed(pot) .. ((v[4] and pot ~= 0) and '%' or '');
        end
    end
    return out;
end
local function list(sys, s, a, b, out)
    for i = a, b - 1, 2 do
        local b1, b2 = s:byte(i), s:byte(i + 1);
        if (b1 == nil or b2 == nil) then break; end
        local id, val = pair(sys, b1, b2);
        for _, x in ipairs(one(sys, id, val) or {}) do out[#out + 1] = x; end
    end
    return out;
end

-- extra: the 28 bytes (a string; Ashita's byte array as a table also read). nil: not augmented, or no bytes
function I.augments(it, extra)
    local t = num(it, 'Type');
    if (it ~= nil and t ~= 4 and t ~= 5) then return nil; end
    if (type(extra) == 'table') then
        local b = {};
        for i = 0, 27 do local v = tonumber(extra[i]); if (v == nil) then break; end b[#b + 1] = string.char(v % 256); end
        extra = table.concat(b);
    end
    if (type(extra) ~= 'string' or #extra < 12) then return nil; end
    local b0, f2 = extra:byte(1), extra:byte(2);
    if (b0 ~= 2 and b0 ~= 3) then return nil; end
    local out = {};
    local trial = f2 % 128 >= 64;
    if (f2 % 16 >= 8) then return nil;   -- a crafting shield's progress: no augments
    elseif (f2 % 64 >= 32) then
        local rank = floor((extra:byte(3) % 128) / 4);
        out[#out + 1] = 'Path: ' .. ({ [0] = 'A', 'B', 'C', 'D' })[extra:byte(3) % 4] .. '  Rank: ' .. rank;
        list(2, extra, 7, 13, out);
    elseif (f2 == 131) then
        out[#out + 1] = 'Path: ' .. ({ [0] = 'A', 'B', 'C', 'D' })[extra:byte(5) % 4];
    elseif (f2 >= 128) then
        list(3, extra, 3, 9, out);
    else
        list(1, extra, 3, trial and 11 or 13, out);
    end
    if (trial) then
        local n = (extra:byte(12) % 128) * 256 + extra:byte(11);
        out[#out + 1] = ('Trial %d%s'):format(n, (extra:byte(12) >= 128) and ' (complete)' or '');
    end
    return (#out > 0) and out or nil;
end

-------------------------------------------------------------------------------- stat lines

-- a line's leading "Words:" (not "DEF:12"): its own scope for these (a pet's stats, apart from the player's), a
-- condition for any other (Latent effect:, Set:, Enchantment:, Unity Ranking:, Daytime:, Dynamis (D): ...)
I.SCOPES = { Pet = 'Pet', Avatar = 'Avatar', Wyvern = 'Wyvern', Automaton = 'Automaton', Luopan = 'Luopan',
    ['Avatar & Wyvern'] = 'Avatar & Wyvern', ['\227\131\154\227\131\131\227\131\136'] = 'Pet' };   -- (ペット: the Japanese client's Pet)
local function prefix(line)
    local p, rest = line:match('^([^:]+):%s*(.*)$');
    if (p == nil) then return nil; end
    if (p:find('%d') or not p:find('[%a\128-\255]')) then return nil; end   -- (a number before the colon: not a heading)
    if (rest:match('^[%+%-]?%d')) then return nil; end           -- DEF:12, Delay:240, DMG:+5
    if (#p > 48) then return nil; end
    return p, rest;
end
I.prefix = prefix;

-- one group of words ending in a value: { name, v, pct } or nil
local MAXW = 5;
I.VERBS = { Enhances = true, Adds = true, Cannot = true, Increases = true, Reduces = true, Converts = true, Occasionally = true,
    Augments = true, Absorbs = true, Grants = true, Removes = true, Allows = true, Prevents = true, Improves = true, Gives = true,
    Decreases = true, Lowers = true, Raises = true, Boosts = true, Enables = true, Makes = true };
local function stat(g)
    local name, sign, n, pct = g:match('^(.-)%s*([%+%-])(%d+)(%%?)$');
    local colon = false;
    if (name and name:sub(-1) == ':') then name, colon = name:sub(1, -2):gsub('%s+$', ''), true; end   -- DMG:+5, Delay:-10
    if (name == nil) then
        -- "Spell interruption rate down 10%": the word says which way
        local nm, n2, p2 = g:match('^(.-%s[Dd]own)%s+(%d+)(%%?)$');
        if (nm == nil) then nm, n2, p2 = g:match('^(.-%s[Uu]p)%s+(%d+)(%%?)$'); end
        if (nm) then name, sign, n, pct = nm, '+', n2, p2; end
    end
    if (name == nil) then
        name, n, pct = g:match('^(.-):%s*(%d+)(%%?)$');
        sign, colon = '+', true;
        if (name == nil) then name, sign, n, pct = g:match('^(.-):%s*([%+%-])(%d+)(%%?)$'); colon = true; end
    end
    if (name == nil or name == '' or not name:find('[%a\128-\255]') or name:find('%d') or name:find('~', 1, true)) then return nil; end
    if (name:find(':', 1, true)) then return nil; end
    -- (the game's sentences run into a stat on one line: 'Enhances "Fast Cast" effect Enmity-3') a sentence ending
    -- in "effect" before a capitalised name: the sentence is text, the name after it the stat
    local pre;
    local a, b = name:find('^.-%f[%w]effects?"?%s+');
    while (a) do
        local rest = name:sub(b + 1);
        if (rest:match('^["%u\128-\255]')) then pre, name = name:sub(1, b):gsub('%s+$', ''), rest; break; end
        local a2, b2 = rest:find('^.-%f[%w]effects?"?%s+');
        if (a2 == nil) then break; end
        b = b + b2;
    end
    -- a sentence otherwise ("Increases attack and Haste+5", "Cannot equip headgear DEF+3") is not a name: text
    if (I.VERBS[name:match('^(%a+)') or '']) then return nil; end
    -- nor the end of the line before ("received+5", "abilities used on self by +5")
    if (not name:match('^["%u\128-\255]')) then return nil; end   -- (Japanese: any character)
    local _, words = name:gsub('%S+', '');
    if (words > MAXW) then return nil; end
    local q = select(2, name:gsub('"', ''));
    if (q % 2 == 1) then return nil; end                          -- a quote left open: not one name
    local v = tonumber(n);
    if (sign == '-') then v = -v; end
    return { name = name, v = v, pct = pct == '%', colon = colon }, pre;
end
I.stat = stat;

-- a line's groups: words up to one that ends a value ('+5', '-3%', ':12'); a value as its own word joins the words
-- before it ("Parrying skill +3")
local function groups(s)
    local out, cur = {}, nil;
    for word in s:gmatch('%S+') do
        cur = cur and (cur .. ' ' .. word) or word;
        if (word:find('[%+%-:]%d+%%?$') or word:find('^[%+%-]%d+%%?$') or (word:find('^%d+%%?$') and cur:find('%s[DdUu][op]w?n?%s%d+%%?$'))) then
            local q = select(2, cur:gsub('"', ''));
            if (q % 2 == 0) then out[#out + 1] = cur; cur = nil; end
        end
    end
    if (cur) then out[#out + 1] = cur; end
    return out;
end
I.groups = groups;

local function key_of(scope, name, pct)
    local k = name:lower():gsub('%s+', ' '):gsub('^%s', ''):gsub('%s$', '');
    return (scope or '') .. '|' .. k .. (pct and '%' or '');
end

-- lines: the description's lines (and, apart, the augments': opts.each = true, every line on its own, no scope carried)
function I.parse(lines, opts)
    opts = opts or {};
    local r = { stats = {}, text = {}, cond = {}, n_lines = 0, n_ok = 0 };
    local scope, cond = nil, false;
    for _, line in ipairs(lines or {}) do
        r.n_lines = r.n_lines + 1;
        if (opts.each) then scope, cond = nil, false; end
        local rest = line;
        local guard = 0;
        while (true) do   -- "Pet: Latent effect: ..." : one heading after another
            local p, r2 = prefix(rest);
            if (p == nil or guard > 3) then break; end
            guard = guard + 1;
            if (I.SCOPES[p] and not cond) then scope = I.SCOPES[p]; else cond = true; end
            rest = r2;
        end
        if (cond) then
            -- (a condition holds the rest of the text: the game writes what follows it under it) shown, never totalled
            r.cond[#r.cond + 1] = line;
        elseif (rest == '') then
            r.n_ok = r.n_ok + 1;   -- "Pet:" alone: its stats on the lines that follow
        else
            local got, left = {}, {};
            for _, g in ipairs(groups(rest)) do
                local s, pre = stat(g);
                if (pre) then left[#left + 1] = pre; end
                if (s) then got[#got + 1] = s; else left[#left + 1] = g; end
            end
            for _, s in ipairs(got) do
                s.scope = scope;
                s.key = key_of(scope, s.name, s.pct);
                s.src = opts.src;
                r.stats[#r.stats + 1] = s;
            end
            if (#left > 0) then
                -- what it does not read stays on the screen as the game wrote it: the whole line when nothing in it read
                r.text[#r.text + 1] = (#got == 0) and line or ((scope and (scope .. ': ') or '') .. table.concat(left, ' '));
            else
                r.n_ok = r.n_ok + 1;
            end
        end
    end
    return r;
end

-- the same stat twice in one item adds up (two lines, or a line and an augment); first seen order kept
local function totals(p)
    local by, order = {}, {};
    for _, s in ipairs(p and p.stats or {}) do
        local t = by[s.key];
        if (t == nil) then
            t = { key = s.key, name = s.name, scope = s.scope, pct = s.pct, v = 0 };
            by[s.key] = t; order[#order + 1] = t;
        end
        t.v = t.v + s.v;
    end
    return by, order;
end
I.totals = totals;

function I.label(t) return (t.scope and (t.scope .. ': ') or '') .. t.name; end
function I.fmt(v, pct)
    local s = (v > 0) and ('+' .. v) or tostring(v);
    return s .. (pct and '%' or '');
end

-- a (the candidate) against b (what it would replace): every stat either has, a's order first
function I.diff(a, b)
    local ba, oa = totals(a);
    local bb, ob = totals(b);
    local rows = {};
    local function add(t, va, vb, only)
        rows[#rows + 1] = { key = t.key, label = I.label(t), a = va, b = vb, d = (va or 0) - (vb or 0), pct = t.pct, only = only };
    end
    for _, t in ipairs(oa) do
        local o = bb[t.key];
        add(t, t.v, o and o.v or nil, (o == nil) and 'a' or nil);
    end
    for _, t in ipairs(ob) do if (ba[t.key] == nil) then add(t, nil, t.v, 'b'); end end
    return rows;
end

-- an item's whole reading: { lines, jobs, augs, parsed (description and augments together), wear_ok, wear_why }
function I.read(it, extra, job, lvl)
    local d = I.desc(it);
    local augs = I.augments(it, extra);
    local p = I.parse(d);
    if (augs) then
        local pa = I.parse(augs, { each = true, src = 'aug' });
        for _, s in ipairs(pa.stats) do p.stats[#p.stats + 1] = s; end
        for _, l in ipairs(pa.text) do p.text[#p.text + 1] = l; end
        for _, l in ipairs(pa.cond) do p.cond[#p.cond + 1] = l; end
    end
    local ok, why = I.wear(it, job, lvl);
    return { lines = d, jobs = I.jobs_text(it), augs = augs, parsed = p, wear_ok = ok, wear_why = why };
end

return I;
