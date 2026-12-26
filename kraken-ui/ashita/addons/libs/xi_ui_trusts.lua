-- xi_ui_trusts.lua: Full UI's own Trusts page (round 10), a page of the floating popover.
-- Built from trustsets' own data and sets (its data.lua, its saved sets.lua; read only).
-- (pg-social) A v2 page in the one frame (spec / draw / handle), back on the Menu after the r17f2 "Not rebuilt yet"
-- card. Every command is the game's own, through the command queue (G.cmd): a trust is /ma "Name" <me>; Release
-- all is /refa all (armed, then a second tap within 3 s); a saved party is summoned by OUR queue (T.start / T.tick):
-- one /ma at a time, the next only once the last one joined the party or failed (no cast bar within 4 s, no join
-- 8 s after the cast bar ended, 25 s at most); two refusals in a row stop it. Save party is trustsets' /trusts save
-- (its own store; the page reads it back). Nothing here changes trustsets; it needs no addon to summon.
local K = require('xi_ui_ios');
local G = require('xi_ui_game');

local T = { set = 1, role = 'all', armed = nil };
local TRUST_SID = 16777216;   -- (2^24) a trust's server id is at or over it

local ROLES = { 'tank', 'healer', 'support', 'melee', 'ranged', 'nuker', 'other' };
local ROLE_LABEL = { tank = 'Tank', healer = 'Healer', support = 'Support', melee = 'Melee', ranged = 'Ranged', nuker = 'Nuker', other = 'Other' };
local ROLE_GLYPH = { tank = 'shield', healer = 'plus', support = 'sparkle', melee = 'sword', ranged = 'target', nuker = 'bolt', other = 'person' };
T.ROLES = ROLES;

local function install()
    local ok, p = pcall(function () return AshitaCore:GetInstallPath(); end);
    return ok and p or nil;
end
local function load_table(path)
    if (path == nil) then return nil; end
    local f = loadfile(path);
    if (f == nil) then f = loadfile((path:gsub('\\', '/'))); end
    if (f == nil) then return nil; end
    setfenv(f, {});
    local ok, t = pcall(f);
    return ok and type(t) == 'table' and t or nil;
end

-- trustsets' list of trusts (its data.lua) and the sets it saved (config/addons/trustsets/sets.lua, else its defaults)
local cache = { at = -100 };
function T.data()
    local now = G.now();
    if (now - cache.at < 5 and cache.list) then return cache; end
    cache.at = now;
    local root = install();
    local data = T.DATA or (root and load_table(('%s\\addons\\trustsets\\data.lua'):format(root))) or { trusts = {}, default_sets = {} };
    local store = T.STORE or (root and load_table(('%s\\config\\addons\\trustsets\\sets.lua'):format(root)));
    local raw = (store and type(store.sets) == 'table' and #store.sets > 0) and store.sets or (type(data.default_sets) == 'table' and data.default_sets or {});
    local sets = {};
    for _, st in ipairs(raw) do   -- (pg-social) only well-formed sets: a name and a list of names
        if (type(st) == 'table' and type(st.name) == 'string' and st.name ~= '') then
            local tl = {};
            for _, n in ipairs(type(st.trusts) == 'table' and st.trusts or {}) do if (type(n) == 'string' and n ~= '') then tl[#tl + 1] = n; end end
            local ask = nil;   -- (r17r1) a slot trustsets' save could not tell: its choices, one tap here picks
            for _, q in ipairs(type(st.ask) == 'table' and st.ask or {}) do
                if (type(q) == 'table' and type(q.from) == 'table' and #q.from > 1) then ask = ask or {}; ask[#ask + 1] = q.from; end
            end
            sets[#sets + 1] = { name = st.name, trusts = tl, ask = ask };
        end
    end
    local by = {};
    local list = {};
    for _, t in ipairs(type(data.trusts) == 'table' and data.trusts or {}) do
        if (type(t) == 'table' and type(t.name) == 'string' and t.name ~= '') then   -- (pg-social) a bad entry is skipped, never an error
            local e = { name = t.name, job = t.job, role = ROLE_LABEL[t.role or ''] and t.role or 'other', base = t.base, party = t.party, note = t.note, icon = t.icon };
            e.pkey = ((type(t.party) == 'string' and t.party or t.name:gsub('%s*%b()', ''))):gsub('[^%w]', ''):lower();
            local oks, sp = pcall(function ()
                local rm = AshitaCore and AshitaCore:GetResourceManager();
                return rm and (rm:GetSpellByName(t.name, 2) or rm:GetSpellByName(t.name, 0));
            end);
            e.id = (oks and sp) and tonumber(sp.Index) or nil;
            e.type = (oks and sp) and tonumber(sp.Type) or nil;
            list[#list + 1] = e;
            by[t.name:lower()] = e;
        end
    end
    -- (r17r, Onzozo: "You're also missing trusts in the trust list, and it's not being able to distinguish the alternative
    -- versions") the list was trustsets' hand-kept data.lua alone (124 names; newer trusts missing). Now every spell of
    -- the trust magic type in the client's own resources is a row, one per spell id, labelled with the spell's own full
    -- name ("Shantotto II", "Ayame (UC)"); data.lua only adds a job, role and portrait where its name is the same.
    list, by = T.from_resources(list), {};
    for _, e in ipairs(list) do by[e.name:lower()] = e; end
    cache.list, cache.by, cache.sets = list, by, sets;
    return cache;
end

function T.flush() cache.at = -100; cache.list = nil; end

T.ID_LO, T.ID_HI = 850, 1400;   -- (the trust spells sit at 896 and up in the client's spell table)
-- the client's trust spells (by spell id; a name once), dressed from the hand-kept entries with the same name
function T.from_resources(hand)
    local ok, rm = pcall(function () return AshitaCore and AshitaCore:GetResourceManager(); end);
    if (not ok or rm == nil) then return hand; end
    local function res_name(sp)
        local n = sp and sp.Name;
        if (type(n) == 'table') then n = n[1]; end
        return (type(n) == 'string') and n or '';
    end
    -- the trust magic type: the one most of the hand-kept names have, else spell 896's (Shantotto, the first trust)
    local votes, ty, best = {}, nil, 0;
    for _, e in ipairs(hand) do if (e.type) then votes[e.type] = (votes[e.type] or 0) + 1; end end
    for t, n in pairs(votes) do if (n > best) then ty, best = t, n; end end
    if (ty == nil) then local okf, sp = pcall(function () return rm:GetSpellById(896); end); ty = (okf and sp) and tonumber(sp.Type) or nil; end
    if (ty == nil) then return hand; end
    local dress = {};
    for _, e in ipairs(hand) do dress[e.name:lower()] = e; end
    local out, seen_id, seen_name = {}, {}, {};
    for id = T.ID_LO, T.ID_HI do
        local okg, sp = pcall(function () return rm:GetSpellById(id); end);
        local nm = (okg and sp and tonumber(sp.Type) == ty) and res_name(sp) or '';
        if (nm ~= '' and not seen_id[id] and not seen_name[nm:lower()]) then
            seen_id[id], seen_name[nm:lower()] = true, true;
            local h = dress[nm:lower()];
            local e = { id = id, name = nm, job = h and h.job or nil, role = h and h.role or 'other', base = h and h.base, party = h and h.party,
                note = h and h.note, icon = h and h.icon };
            e.pkey = ((type(e.party) == 'string' and e.party or nm:gsub('%s*%b()', ''))):gsub('[^%w]', ''):lower();
            e.dkey = ((nm:gsub('%s*%b()', '')):gsub('%s+I+$', '')):gsub('^%a%.%s*', ''):gsub('[^%w]', ''):lower();   -- (the person: "D. Shantotto", "Shantotto II" -> shantotto)
            out[#out + 1] = e;
        end
    end
    if (#out == 0) then return hand; end
    return out;
end

-- (r17r) the trusts this page cast, newest last: which of two selves with one party name is out
T.cast_at = {};
function T.note_cast(e) if (e and e.id) then T.cast_at[e.id] = G.now(); end end

-- (as trustsets matches a party member's name to a trust: the first letters, 3 to 7)
local function norm(s) return (s or ''):gsub('[^%w]', ''):lower(); end
local function prefix(a, b) local L = math.min(#a, #b, 7); return L >= 3 and a:sub(1, L) == b:sub(1, L); end
local owned;
-- (r17r2) the full id map, as trustsets keeps it (r17r1): which spell called which party member. Our own finished cast
-- of a trust spell (0x028 category 4, read by fullui.lua -> T.on_cast) joins the one trust that came into the
-- party within 5 s before it, else the next one to come in within 20 s. A member that leaves is forgotten.
T.ident = { by_sid = {}, pending = nil, seen = {} };
local function trust_entry_by_id(id)
    local d = cache.list and cache or T.data();
    for _, e in ipairs(d.list or {}) do if (e.id == id) then return e; end end
    return nil;
end
T.entry_by_id = trust_entry_by_id;
function T.on_cast(id, now)
    id = tonumber(id); now = now or G.now();
    if (id == nil or trust_entry_by_id(id) == nil) then return; end
    local I = T.ident;
    local fresh = {};
    for sid, t in pairs(I.seen) do if (I.by_sid[sid] == nil and now - t <= 5) then fresh[#fresh + 1] = sid; end end
    if (#fresh == 1) then I.by_sid[fresh[1]] = id; I.pending = nil; else I.pending = { id = id, t = now }; end
end
function T.ident_scan(sids, now)
    local I = T.ident;
    now = now or G.now();
    local here = {};
    for _, sid in ipairs(sids) do
        here[sid] = true;
        if (I.seen[sid] == nil) then
            I.seen[sid] = now;
            local pd = I.pending;
            if (I.by_sid[sid] == nil and pd and now - pd.t <= 20) then I.by_sid[sid] = pd.id; I.pending = nil; end
        end
    end
    for sid in pairs(I.seen) do if (not here[sid]) then I.seen[sid] = nil; I.by_sid[sid] = nil; end end
end
-- (r17r) the trusts out, each party member to ONE spell where it can be told: the trust whose party name is the
-- member's exactly, else by its first letters; of two or more (Shantotto / Shantotto II / D. Shantotto share one
-- party name) the one this page cast last, else the only one learned; else every one of them 'maybe'
local function out_names()
    local names = { res = {} };
    local d = cache.list and cache or T.data();
    local party, sids = G.party(), {};
    for i, m in ipairs(party) do if (i > 1 and (m.sid or 0) >= TRUST_SID) then sids[#sids + 1] = m.sid; end end
    pcall(T.ident_scan, sids);
    for i, m in ipairs(party) do
        local known = (i > 1 and (m.sid or 0) >= TRUST_SID) and T.ident.by_sid[m.sid] or nil;
        local ke = known and trust_entry_by_id(known) or nil;
        if (ke) then   -- (r17r2) this member's spell is known: exactly that trust is out
            names[#names + 1] = norm(m.name);
            names.res[ke.name] = true;
        elseif (i > 1 and (m.sid or 0) >= TRUST_SID) then
            local n = norm(m.name);
            names[#names + 1] = n;
            local exact, pre = {}, {};
            for _, e in ipairs(d.list or {}) do
                if (e.pkey == n) then exact[#exact + 1] = e; elseif (e.pkey and prefix(e.pkey, n)) then pre[#pre + 1] = e; end
            end
            local c = (#exact > 0) and exact or pre;
            if (#c == 1) then names.res[c[1].name] = true;
            elseif (#c > 1) then
                local pick, at = nil, -1;
                for _, e in ipairs(c) do local t = T.cast_at[e.id or -1]; if (t and t > at) then pick, at = e, t; end end
                if (pick == nil) then
                    local learned = {};
                    for _, e in ipairs(c) do if (owned(e)) then learned[#learned + 1] = e; end end
                    if (#learned == 1) then pick = learned[1]; end
                end
                if (pick) then names.res[pick.name] = true; else for _, e in ipairs(c) do names.res[e.name] = 'maybe'; end end
            end
        end
    end
    return names;
end
T.out_names = out_names;
-- (r17r2) a party trust's job (its party data has none): the one job every listed trust of that party name has, else nil
function T.job_of(pname)
    local n = norm(pname);
    if (n == '') then return nil; end
    local d = cache.list and cache or T.data();
    local job;
    for _, e in ipairs(d.list or {}) do
        if (e.pkey == n) then
            local j = (type(e.job) == 'string') and e.job:upper():match('^(%u%u%u)') or nil;
            if (j == nil) then return nil; end
            if (job and job ~= j) then return nil; end
            job = j;
        end
    end
    return job;
end
local function is_out(e, names)
    if (names.res) then
        local r = names.res[e.name or ''];
        if (r ~= nil) then return true, r; end
        if (e.id ~= nil) then return false; end   -- (a trust of the list: resolved above)
    end
    for _, n in ipairs(names) do if (prefix(e.pkey or '', n)) then return true; end end   -- (a saved name the list lacks)
    return false;
end
T.is_out = is_out;
function owned(e)
    if (e.id == nil) then return false; end
    local ok, has = pcall(function () return AshitaCore:GetMemoryManager():GetPlayer():HasSpell(e.id); end);
    return ok and has == true;
end
local function recast(e)
    if (e.id == nil) then return 0; end
    local ok, t = pcall(function () return AshitaCore:GetMemoryManager():GetRecast():GetSpellTimer(e.id); end);
    return (ok and t) and math.floor(t / 60) or 0;
end
local function secs(s) return (s >= 60) and ('%d:%02d'):format(math.floor(s / 60), s % 60) or (s .. 's'); end

-------------------------------------------------------------------------------- (pg-social) the summoning queue
-- One trust at a time, as the game paces it: /ma "Name" <me>, then wait for that trust in the party (joined) or for
-- the cast to fail; only then the next. Skipped: out already, not learned, on recast, the party full.
T.q = nil;      -- { set, names, i, state = 'next' | 'cast' | 'gap', cur, t, seen, cast_end, sent, joined, failed = {}, refused }
T.last = nil;   -- the last run's summary line (the page shows it a while)
T.FAIL_NO_CAST, T.FAIL_NO_JOIN, T.FAIL_MAX, T.GAP = 4, 8, 25, 1.5;

local function entry(d, n) return d.by[n:lower()] or { name = n, role = 'other', pkey = norm(n) }; end

function T.start(set)
    if (type(set) ~= 'table' or type(set.trusts) ~= 'table' or #set.trusts == 0) then return false; end
    local names = {};
    for i, n in ipairs(set.trusts) do names[i] = n; end
    T.q = { set = set.name, names = names, i = 1, state = 'next', t = G.now(), sent = 0, joined = 0, failed = {}, refused = 0 };
    T.last = nil;
    if (T.flog) then T.flog('summon ' .. tostring(set.name) .. ': ' .. table.concat(names, ', ')); end
    return true;
end

local function finish(why)
    local q = T.q;
    if (q == nil) then return; end
    local line = (q.joined > 0) and (q.joined .. ((q.joined == 1) and ' trust joined' or ' trusts joined')) or 'No trust joined';
    if (#q.failed > 0) then line = line .. '; failed: ' .. table.concat(q.failed, ', '); end
    if (why) then line = line .. ' (' .. why .. ')'; end
    T.last = { text = line, t = G.now() };
    if (T.flog) then T.flog('summon done: ' .. line); end
    T.q = nil;
end

function T.stop() if (T.q) then finish('stopped'); end end
-- (curate 2) a saved set by its name (case aside): the tray's command /fullui trustset <name>. -> true when it started
function T.set_by_name(name)
    name = tostring(name or ''):lower():gsub('^%s+', ''):gsub('%s+$', '');
    local ok, d = pcall(T.data);
    for _, st in ipairs((ok and type(d) == 'table' and d.sets) or {}) do if (tostring(st.name):lower() == name) then return st; end end
    return nil;
end
function T.summon_named(name)
    local st = T.set_by_name(name);
    if (st == nil) then return false, 'no saved set "' .. tostring(name) .. '"'; end
    if (T.q) then return false, 'already summoning ' .. tostring(T.q.set); end
    return T.start(st), nil;
end
function T.busy() return T.q ~= nil; end

function T.tick()
    local q = T.q;
    if (q == nil) then return; end
    local now = G.now();
    local names = out_names();
    if (q.state == 'cast') then
        if (is_out(q.cur, names)) then
            q.joined, q.refused, q.state, q.t = q.joined + 1, 0, 'gap', now;
            return;
        end
        if (G.castbar()) then q.seen, q.cast_end = true, nil;
        elseif (q.seen and q.cast_end == nil) then q.cast_end = now; end
        local refused = (not q.seen) and now - q.t > T.FAIL_NO_CAST;
        if (refused or (q.cast_end and now - q.cast_end > T.FAIL_NO_JOIN) or now - q.t > T.FAIL_MAX) then
            q.failed[#q.failed + 1] = q.cur.name;
            q.refused = refused and (q.refused + 1) or 0;
            q.state, q.t = 'gap', now;
            if (q.refused >= 2) then finish('the game refused'); end
        end
        return;
    end
    if (q.state == 'gap') then
        if (now - q.t < T.GAP) then return; end
        q.state = 'next';
    end
    if (#G.party() >= 6) then finish('the party is full'); return; end
    if (G.castbar()) then return; end   -- (busy with a cast of the player's own: wait)
    local d = T.data();
    while (q.i <= #q.names) do
        local e = entry(d, q.names[q.i]);
        q.i = q.i + 1;
        if (not is_out(e, names) and owned(e) and recast(e) == 0) then
            G.cmd(('/ma "%s" <me>'):format(e.name)); T.note_cast(e);
            q.cur, q.state, q.t, q.seen, q.cast_end, q.sent = e, 'cast', now, false, nil, q.sent + 1;
            return;
        end
    end
    finish();
end

-- how many of a set would be called now (out already, not learned and on recast left out)
local function callable(d, set, names)
    local n = 0;
    for _, nm in ipairs(set and set.trusts or {}) do
        local e = entry(d, nm);
        if (not is_out(e, names) and owned(e) and recast(e) == 0) then n = n + 1; end
    end
    return n;
end
T.callable = callable;

local function trust_row(e, names, why)
    local C = K.C;
    local out = is_out(e, names);
    local has = owned(e);
    local cd = recast(e);
    local value, vcol = '', nil;
    if (out) then value, vcol = 'Out', C.green;
    elseif (not has) then value, vcol = 'Not learned', C.red;
    elseif (cd > 0) then value, vcol = secs(cd), C.orange; end
    return { key = why .. e.name, title = e.name, sub = (e.job or '?') .. ' · ' .. (ROLE_LABEL[e.role] or e.role), value = value, value_col = vcol,
        icon = ROLE_GLYPH[e.role] or 'person', icon_bg = out and C.green or (has and C.indigo or C.gray), h = 52,
        title_col = (not has) and C.label2 or nil, trust = e, out = out };
end

--[[ (round 11) The page as a remaster draws it: the saved parties a row of cards across (a swipe through them, a tap
     picks one; each with its trusts' faces), Summon the one big button under them, Stop / Release / Save small
     beside each other, then every trust a card with its portrait (trustsets' own pictures), grouped by role: a green
     ring when out, dimmed when not learned, the recast on a chip. One scroll for it all; the carousel and the role
     chips take a sideways drag that starts on them. --]]
local Art = nil;
local function art() if (Art == nil) then local ok, a = pcall(require, 'xi_ui_art'); Art = ok and a or false; end return Art or nil; end

-- (1211d polish) a trust spell's portrait file by its name, as trustsets names them: "Selh'teus" -> selh_teus,
-- "Aldo (UC)" -> aldo_uc, "D. Shantotto" -> d_shantotto, "Excenmille [S]" -> excenmille_s
function T.file_key(name)
    if (type(name) ~= 'string' or name == '') then return nil; end
    local k = name:lower():gsub('%.', ' '):gsub('[^%w]+', '_'):gsub('^_+', ''):gsub('_+$', '');
    return (k ~= '') and k or nil;
end
local PORT = 'trustsets/assets/portraits/';
-- a trust's own picture: data.lua's icon, else the file named after the spell, else (a second self, "Shantotto II"
-- with no picture of its own) the person's -> texture ref | nil (then the caller draws the role's or a job badge)
function T.portrait(e_or_name)
    local A = art();
    if (A == nil) then return nil; end
    local e = e_or_name;
    if (type(e) == 'string') then local d = T.data(); e = (d.by and d.by[e:lower()]) or { name = e_or_name }; end
    local ref = e.icon and A.png(PORT .. e.icon) or nil;
    if (ref == nil and e.name) then local k = T.file_key(e.name); ref = k and A.png(PORT .. k) or nil; end
    if (ref == nil and e.dkey and e.dkey ~= '') then ref = A.png(PORT .. e.dkey); end
    return ref, e;
end

-- a trust spell's own portrait by its name, nil for a name that is no trust (Art.action: a trust in the tray, in search)
function T.trust_portrait(name)
    if (type(name) ~= 'string' or name == '') then return nil; end
    local ok, d = pcall(T.data);
    local e = ok and d and d.by and d.by[name:lower()] or nil;
    if (e == nil) then return nil; end
    return (T.portrait(e));
end

-- a trust's face in a circle (its portrait, else its role's, else a job badge)
local function face(dl, e, cx, cy, r, dim)
    local A = art();
    local ref = A and T.portrait(e) or nil;
    if (ref == nil and A) then ref = A.png(PORT .. '_role_' .. (e.role or 'other')); end
    if (ref ~= nil) then
        K.circle(dl, cx, cy, r, K.C.fill);
        A.image(dl, ref, cx - r, cy - r, 2 * r, 2 * r, r, dim and K.rgba(255, 255, 255, 96) or nil);
        return;
    end
    if (A) then A.job(dl, e.job, cx - r, cy - r, 2 * r); return; end
    K.circle(dl, cx, cy, r, K.C.indigo);
    K.glyph(dl, ROLE_GLYPH[e.role] or 'person', cx, cy, r * 1.1, K.C.label, 1.6);
end

-- (1211d polish) the Magic page's Trusts tab: a trust's picture in a rounded square of side s at (x, y): its portrait,
-- else its job's badge (data.lua's job), else its role's picture; dim: not castable now
function T.tile(dl, name, x, y, s, dim)
    local A = art();
    if (A == nil) then return false; end
    local ref, e = T.portrait(name);
    if (ref == nil and e and e.job) then A.job(dl, e.job, x, y, s); return true; end
    if (ref == nil) then ref = A.png(PORT .. '_role_' .. ((e and e.role) or 'other')); end
    if (ref == nil) then return false; end
    K.rect(dl, x, y, s, s, K.C.fill, s * 0.24);
    A.image(dl, ref, x, y, s, s, s * 0.24, dim and K.alpha(K.C.on_color, 105) or nil);   -- (dim: the picture at 41%)
    return true;
end

local CARD_W, CARD_H, CELL_H = 164, 92, 124;
local function cols_of(w) return math.max(3, math.floor((w - 2 * K.T.margin + 10) / (98 + 10))); end

-- the layout once: { parties y, actions y, chips y, grid sections { header, y, items } }, total height
local function layout(w, list)
    local m = K.T.margin;
    local L = { car = 34, act = 34 + CARD_H + 14 };
    L.sec2 = L.act + 52 + 10 + 40 + 14;
    L.chips = L.sec2;
    local y = L.chips + 32 + 14;
    local cols = cols_of(w);
    L.cols = cols;
    L.secs = {};
    local by = {};
    for _, it in ipairs(list) do
        local r = (T.role == 'all' or T.role == 'unlearned') and (it.e.role or 'other') or T.role;
        if (by[r] == nil) then by[r] = { header = ROLE_LABEL[r] or r, items = {} }; end
        table.insert(by[r].items, it);
    end
    for _, r in ipairs(ROLES) do
        local sec = by[r];
        if (sec) then
            sec.y = y;
            y = y + ((T.role == 'all' or T.role == 'unlearned') and 28 or 0);
            sec.gy = y;
            y = y + math.ceil(#sec.items / cols) * CELL_H + 12;
            L.secs[#L.secs + 1] = sec;
        end
    end
    if (#L.secs == 0) then L.empty = y; y = y + 80; end
    L.total = y + 8;
    return L;
end

local function every(d, names)
    local all = {};
    for _, e in ipairs(d.list) do
        local has = owned(e);
        -- (r17r) the learned ones; the 'Not learned' chip shows the rest
        if ((T.role == 'unlearned') == (not has) and (T.role == 'all' or T.role == 'unlearned' or e.role == T.role)) then
            local out, how = is_out(e, names);
            all[#all + 1] = { e = e, out = out, maybe = how == 'maybe', has = has, cd = has and recast(e) or 0 };
        end
    end
    table.sort(all, function (a, b)
        if (a.has ~= b.has) then return a.has; end
        return (a.e.name or '') < (b.e.name or '');
    end);
    return all;
end

function T.want_h(ctx, w)
    local d = T.data();
    return layout(w or 360, every(d, out_names())).total;
end

-- the press that began this drag (for the strips that scroll sideways)
local start = nil;
local function sub(z, x, y, w, h)
    if (z.active and z.gest) then start = { z.gest.sx, z.gest.sy }; end
    local p = z.tap or z.press or start;
    if (z.released and not z.tap) then p = start; end
    if (K.inside(p, x, y, w, h)) then return z; end
    return { inert = true, x = x, y = y, w = w, h = h };
end

-- (pg-social) the page in the one frame (xi_ui_page): the body is pg.x, pg.y, pg.w, pg.h
function T.spec(ctx)
    return { title = 'Trusts', back = 'Menu' };
end

function T.draw(ctx, dl, pg)
    local C = K.C;
    local x0, y0, w, h = pg.x, pg.y, pg.w, pg.h;
    local d = T.data();
    local sets = d.sets;
    if (T.set > #sets) then T.set = math.max(1, #sets); end
    local set = sets[T.set];
    local names = out_names();
    local list = every(d, names);
    local L = layout(w, list);
    local m = K.T.margin;
    local z = K.zone('##fu_trusts', x0, y0, w, h);
    -- the page's vertical drag (not one that began across a sideways strip)
    local s = K.scroll('fu_trusts');
    local off = K.scroll_apply(s, z, 'y', L.total - h);
    local top = y0 - off;
    local cmd, confirm, summon, stop, cast_e;
    -- (pg-social) a control takes a tap only while its middle is in the body (a scrolled-off one is not a target)
    local INERT = { inert = true };
    local bot = y0 + h + 1;   -- (pg-social) nothing is drawn past the body's foot: a part-shown card waits until it fits
    local function zv(zz, x, y, w_, h_)
        local cx, cy = x + w_ * 0.5, y + h_ * 0.5;
        if (cx >= x0 and cx <= x0 + w and cy >= y0 and cy <= y0 + h) then return zz; end
        return INERT;
    end
    K.clip(dl, x0, y0, w, h);

    -- parties: the cards across
    K.text(dl, x0 + m + 4, top + 10, 13, C.label2, 'PARTIES', 'semibold');
    if (#sets > 0) then K.text_r(dl, x0 + w - m - 4, top + 10, 13, C.label3, #sets .. ' saved'); end
    local cy = top + L.car;
    local cs = K.scroll('fu_trusts_sets');
    local zc = sub(z, x0, cy, w, CARD_H);
    local cw = math.min(CARD_W, (w - 2 * m - 12) * 0.62);
    local span = #sets * (cw + 10) - 10 + 2 * m;
    if (T._shown ~= T.set and not z.active) then   -- (the chosen one in view)
        local want = (T.set - 1) * (cw + 10) - (w - cw) * 0.5 + m;
        cs.x = math.max(0, math.min(span - w, want));
        T._shown = T.set;
    end
    local cx_off = K.scroll_apply(cs, zc, 'x', span - w);
    for i, st in ipairs(sets) do
        local cx = x0 + m + (i - 1) * (cw + 10) - cx_off;
        if (cx + cw > x0 and cx < x0 + w and cy + CARD_H <= bot) then
            local on = (i == T.set);
            local zcv = zv(zc, cx, cy, cw, CARD_H);
            local pressed = K.hit(zcv, 'press', cx, cy, cw, CARD_H);
            K.surface(dl, cx, cy, cw, CARD_H, 16, on and 236 or 200, 1);
            if (on) then
                K.rect(dl, cx, cy, cw, CARD_H, K.fade(C.tint, 0.16), 16);
                K.stroke(dl, cx, cy, cw, CARD_H, C.tint, 16, 2);
            end
            if (pressed) then K.rect(dl, cx, cy, cw, CARD_H, K.rgba(0, 0, 0, 50), 16); end
            K.text(dl, cx + 12, cy + 10, 15, C.label, K.fit(st.name or '?', 15, cw - 24, 'semibold'), 'semibold');
            local n, nout = 0, 0;
            local fr = 13;
            for j, nm in ipairs(st.trusts or {}) do
                local e = d.by[nm:lower()] or { name = nm, role = 'other', pkey = norm(nm) };
                local out = is_out(e, names);
                n = n + 1; if (out) then nout = nout + 1; end
                if (j <= 6) then
                    local fx = cx + 12 + fr + (j - 1) * (fr * 2 - 5);
                    if (fx + fr < cx + cw - 6) then
                        K.circle(dl, fx, cy + 50, fr + 1.5, C.elevated);
                        face(dl, e, fx, cy + 50, fr, false);
                        if (out) then K.circle(dl, fx, cy + 50, fr + 1, C.green, false, 2); end
                    end
                end
            end
            local foot = (nout > 0) and (nout .. ' of ' .. n .. ' out') or (n .. ((n == 1) and ' trust' or ' trusts'));
            K.text(dl, cx + 12, cy + CARD_H - 22, 12, (nout > 0) and C.green or C.label2, foot, (nout > 0) and 'semibold' or 'regular');
            if (K.hit(zcv, 'tap', cx, cy, cw, CARD_H) and K.inside(zc.tap, x0, y0, w, h)) then
                T.set = i; K.haptic('light');
            end
        end
    end
    if (#sets == 0 and cy + 50 <= bot) then
        K.text(dl, x0 + m + 4, cy + 30, 15, C.label2, 'No saved parties yet');
    end

    -- Summon (the one big button), then Stop / Release / Save
    local ay = top + L.act;
    local missing = callable(d, set, names);
    local room = 6 - #G.party();
    local q = T.q;
    local can = set ~= nil and missing > 0 and room > 0 and q == nil;
    local label;
    if (q) then label = ('Summoning %d of %d'):format(math.min(q.i - 1, #q.names), #q.names) .. ((q.cur and q.state == 'cast') and (': ' .. q.cur.name) or '');
    elseif (T.last and G.now() - T.last.t < 8) then label = T.last.text;
    else
        label = (set == nil) and 'No party chosen' or (room <= 0 and 'The party is full')
            or (missing > 0 and ('Summon ' .. missing .. ((missing == 1) and ' trust' or ' trusts')) or 'Everyone is out or resting');
    end
    local bw = w - 2 * m;
    local ask = (set and set.ask and q == nil) and set.ask[1] or nil;
    T.ask_rects = nil;
    if (ask and ay + 52 <= bot) then   -- (r17r1) "Which one?": the save could not tell this member; a tap picks it, nothing guessed
        K.rect(dl, x0 + m, ay, bw, 52, C.fill, 26);
        local lw = K.tw('Which one?', 15, 'semibold');
        K.text(dl, x0 + m + 16, K.vc(ay, 52, 15), 15, C.orange, 'Which one?', 'semibold');
        local cx = x0 + m + 16 + lw + 12;
        T.ask_rects = {};
        for _, n in ipairs(ask) do
            local cw = K.tw(n, 14, 'semibold') + 24;
            if (cx + cw > x0 + m + bw - 8) then break; end
            if (K.button(dl, zv(z, cx, ay + 8, cw, 36), cx, ay + 8, cw, 36, n, 'gray', 14)) then cmd = '/trusts pick ' .. n; T.flush(); end
            T.ask_rects[#T.ask_rects + 1] = { cx, ay + 8, cw, 36, name = n };
            cx = cx + cw + 8;
        end
    elseif (ay + 52 > bot) then   -- (out of sight below: not drawn)
    elseif (can and not (T.last and G.now() - T.last.t < 8)) then
        if (K.button(dl, zv(z, x0 + m, ay, bw, 52), x0 + m, ay, bw, 52, label, 'filled', 17)) then summon = set; end
    else
        K.rect(dl, x0 + m, ay, bw, 52, C.fill, 26);
        K.text_c(dl, x0 + m, K.vc(ay, 52, 15), bw, 15, q and C.tint or C.label2, K.fit(label, 15, bw - 24, 'semibold'), 'semibold');
        if (T.last and not q and K.hit(zv(z, x0 + m, ay, bw, 52), 'tap', x0 + m, ay, bw, 52)) then T.last = nil; end   -- (a tap clears the summary: Summon again)
    end
    local by_ = ay + 62;
    local pw = (bw - 16) / 3;
    local armed = T.armed and T.armed.key == 'release' and G.now() < T.armed.t;
    if (by_ + 40 > bot) then
    elseif (q) then
        if (K.button(dl, zv(z, x0 + m, by_, pw, 40), x0 + m, by_, pw, 40, 'Stop', 'red', 15)) then stop = true; end
    else
        K.rect(dl, x0 + m, by_, pw, 40, C.fill, 20);
        K.text_c(dl, x0 + m, K.vc(by_, 40, 15), pw, 15, C.label3, 'Stop', 'semibold');
    end
    if (by_ + 40 <= bot and K.button(dl, zv(z, x0 + m + pw + 8, by_, pw, 40), x0 + m + pw + 8, by_, pw, 40, armed and 'Release all?' or 'Release all', armed and 'red' or 'gray', 15)) then
        cmd = '/returnfaith all'; confirm = 'release';
    end
    if (by_ + 40 <= bot and K.button(dl, zv(z, x0 + m + 2 * (pw + 8), by_, pw, 40), x0 + m + 2 * (pw + 8), by_, pw, 40, 'Save party', 'gray', 15)) then cmd = '/trusts save'; T.flush(); end

    -- the roles
    local chy = top + L.chips;
    local chips = { { label = 'All' } };
    local keys = { 'all' };
    for _, r in ipairs(ROLES) do chips[#chips + 1] = { label = ROLE_LABEL[r] }; keys[#keys + 1] = r; end
    chips[#chips + 1] = { label = 'Not learned' }; keys[#keys + 1] = 'unlearned';
    local sel = 1;
    for i, k in ipairs(keys) do if (k == T.role) then sel = i; end end
    local zr = sub(zv(z, x0, chy, w, 32), x0, chy - 6, w, 44);
    local t = (chy + 32 <= bot) and K.chips(dl, zr, K.scroll('##fu_trusts_roles'), x0 + m, chy, w - m * 2, 32, chips, sel) or nil;
    if (t) then T.role = keys[t]; end

    -- every trust, a card each
    local cols = L.cols;
    local gw = (w - 2 * m - (cols - 1) * 10) / cols;
    for _, sec in ipairs(L.secs) do
        local hy = top + sec.y + 6;   -- (pg-social) only in sight: nothing drawn past the body (the keyboard check)
        if ((T.role == 'all' or T.role == 'unlearned') and hy + 13 > y0 and hy + 13 <= bot) then K.text(dl, x0 + m + 4, hy, 13, C.label2, sec.header:upper(), 'semibold'); end
        for i, it in ipairs(sec.items) do
            local c, r = (i - 1) % cols, math.floor((i - 1) / cols);
            local gx, gy = x0 + m + c * (gw + 10), top + sec.gy + r * CELL_H;
            if (gy + CELL_H > y0 and gy + CELL_H - 8 <= bot) then
                local e = it.e;
                local zg = zv(z, gx, gy, gw, CELL_H - 8);
                local pressed = K.hit(zg, 'press', gx, gy, gw, CELL_H - 8) and K.inside(z.press, x0, y0, w, h);
                K.rect(dl, gx, gy, gw, CELL_H - 8, pressed and C.fill2 or C.grouped, 14);
                local fr = math.min(30, gw * 0.3);
                local fx, fy = gx + gw * 0.5, gy + 12 + fr;
                face(dl, e, fx, fy, fr, not it.has);
                if (it.out) then
                    K.circle(dl, fx, fy, fr + 2.5, C.green, false, 3);
                    local ot = it.maybe and 'OUT?' or 'OUT';
                    local tw_ = K.tw(ot, 10, 'bold') + 10;
                    -- (at the face's top: the portraits carry their job's ribbon at the foot, which stays in sight)
                    K.rect(dl, fx - tw_ * 0.5, fy - fr - 9, tw_, 15, C.green, 7.5);
                    K.text_c(dl, fx - tw_ * 0.5, fy - fr - 8, tw_, 10, C.on_green or C.label, ot, 'bold');
                elseif (it.cd > 0) then
                    K.circle(dl, fx, fy, fr, K.rgba(0, 0, 0, 120));
                    K.text_c(dl, fx - fr, K.vc(fy - fr, 2 * fr, 13), 2 * fr, 13, C.orange, secs(it.cd), 'semibold');
                end
                local ny = gy + 18 + 2 * fr;
                K.text_c(dl, gx + 4, ny, gw - 8, 13, it.has and C.label or C.label3, K.fit(e.name or '?', 13, gw - 10, 'semibold'), 'semibold');
                local sub_ = it.has and (e.job or '') or 'Not learned';
                K.text_c(dl, gx + 4, ny + 17, gw - 8, 11, it.has and C.label2 or C.label3, K.fit(sub_, 11, gw - 10));
                if (K.hit(zg, 'tap', gx, gy, gw, CELL_H - 8) and K.inside(z.tap, x0, y0, w, h)) then
                    if (it.out) then K.haptic('light');
                    elseif (not it.has) then K.haptic('warning');
                    elseif (it.cd > 0) then K.haptic('warning');
                    else cmd = ('/ma "%s" <me>'):format(e.name); cast_e = e; end
                end
            end
        end
    end
    if (L.empty and top + L.empty + 35 < y0 + h) then K.text_c(dl, x0, top + L.empty + 20, w, 15, C.label2, 'No trusts known'); end
    K.unclip(dl);
    K.scrollbar(dl, x0 + w - 4, y0, h, off, L.total);
    if (stop) then T.stop(); K.haptic('light'); return; end
    if (summon) then if (T.start(summon)) then K.haptic('medium'); T.tick(); end return; end
    if (cmd == nil) then return; end
    if (confirm) then
        if (T.armed and T.armed.key == confirm and G.now() < T.armed.t) then T.armed = nil;
        else T.armed = { key = confirm, t = G.now() + 3 }; return; end
    end
    if (cmd:find('^/ma ') and T.q) then K.haptic('warning'); return; end   -- (one cast at a time: not while the queue runs)
    K.haptic('medium');
    if (T.flog) then T.flog('trusts: ' .. cmd); end
    G.cmd(cmd);
    if (cast_e) then T.note_cast(cast_e); end
end

function T.handle(ctx, pg)
    if (pg.close) then return 'close'; end
    if (pg.back) then return 'menu'; end
    return nil;
end

return T;
