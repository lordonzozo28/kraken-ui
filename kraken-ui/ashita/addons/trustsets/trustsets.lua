--[[
  trustsets -- build, save and one-click summon sets of Trusts (Ashita v4).

    * A picker window with a portrait for every Trust, its job and role, a
      note on what it does, the game's own description, cast and recast
      times, and whether you have learned it.
    * Named sets (as many as you like). Click portraits to add or remove them,
      reorder with the arrows, rename in place.
    * One button summons the set: trusts are cast one at a time, waiting for
      each cast to finish (or fail) and for the trust to join before the next.
      Trusts already out, not learned, on recast, or a second copy of the
      same character are skipped, and the queue is cut to the room left in
      the party (party of six, your trust limit).
    * Compact mode: a small strip with the current set, status rings, and
      Summon / Release buttons.
    * Stats: set make-up by role, collection progress, and your summon history
      (runs, success rate, fastest full summon, most-called trusts).

  Commands: /trusts (or /tsets)
    /trusts                 toggle the window
    /trusts compact         toggle compact mode (also: mini)
    /trusts summon [set]    summon the current set, or the named one
    /trusts stop            stop summoning
    /trusts release         release all trusts (/refa all)
    /trusts set <name>      switch the current set
    /trusts save <name>     save the trusts in your party right now as a new set
    /trusts list            list your sets
    /trusts retry           re-enable drawing after an error
--]]

addon.name    = 'trustsets';
addon.author  = 'Lord Onzozo';
addon.version = '1.0';
addon.desc    = 'Trust set builder: portraits, details, saved sets, one-click queued summoning, compact mode and stats.';
addon.link    = '';

require('common');
local chat     = require('chat');
local imgui    = require('imgui');
local settings = require('settings');
local ffi      = require('ffi');
local data     = require('data');

-- Not every ImGui call is bound in every Ashita build; optional ones go through opt().
local function has(n)
    local ok, f = pcall(function () return imgui[n]; end);
    return ok and type(f) == 'function';
end
local function opt(n, ...)
    if (has(n)) then return imgui[n](...); end
    return nil;
end

---------------------------------------------------------------------------
-- Settings (scalars). Sets and history live in their own file (see store).
---------------------------------------------------------------------------
local defaults = T{
    visible       = true,
    compact       = false,
    active        = 1,
    max_trusts    = 5,     -- your trust limit (3 base, up to 5 with the key items)
    gap           = 3.0,   -- seconds after a cast lands before the next one
    learned_only  = false,
    announce      = true,
    compact_after = false, -- drop to compact mode after a summon starts
    tab           = 'browse',
    role_filter   = 'all',
};

local cfg = settings.load(defaults);
settings.register('settings', 'trustsets_settings_update', function (s)
    if (s ~= nil) then cfg = s; end
    settings.save();
end);

---------------------------------------------------------------------------
-- Helpers
---------------------------------------------------------------------------
local function msg(text)  print(chat.header(addon.name):append(chat.message(text))); end
local function warn(text) print(chat.header(addon.name):append(chat.error(text))); end

local function rgba(r, g, b, a)
    a = a or 255;
    return math.floor(a) * 16777216 + math.floor(b) * 65536 + math.floor(g) * 256 + math.floor(r);
end
local function col(c, a) return rgba(c[1], c[2], c[3], a or 255); end
local function v4(c, a) return { c[1] / 255, c[2] / 255, c[3] / 255, a or 1.0 }; end

local function v2(a, b)
    if (type(a) == 'table') then return a[1] or a.x or 0, a[2] or a.y or 0; end
    return a or 0, b or 0;
end

-- Bigger text: SetWindowFontScale where it exists, else ImGui 1.92's PushFont(nil, size).
local font_pushed = false;
local function font_scale(k)
    if (has('SetWindowFontScale')) then imgui.SetWindowFontScale(k); return; end
    if (font_pushed) then imgui.PopFont(); font_pushed = false; end
    if (k ~= 1.0) then
        local base = imgui.GetFontSize();
        if (pcall(imgui.PushFont, nil, base * k)) then font_pushed = true; end
    end
end

local function avail()
    if (has('GetContentRegionAvail')) then return v2(imgui.GetContentRegionAvail()); end
    local wx, wy = v2(imgui.GetWindowPos());
    local sx, sy = v2(imgui.GetWindowSize());
    local cx, cy = v2(imgui.GetCursorScreenPos());
    return wx + sx - cx - 10, wy + sy - cy - 10;
end

local function text_w(s) local w = v2(imgui.CalcTextSize(s)); return w; end

local function fit(s, w)
    if (text_w(s) <= w) then return s; end
    while (#s > 1 and text_w(s .. '..') > w) do s = s:sub(1, -2); end
    return s .. '..';
end

local function norm(s)
    return (tostring(s or ''):lower():gsub('[^a-z0-9]', ''));
end

local function strip_variant(name)
    local n = name:gsub('%s*%(UC%)', ''):gsub('%s*%[S%]', ''):gsub('%s+II$', ''):gsub('^D%. ', '');
    return n;
end

local function fmt_secs(s)
    s = math.max(0, math.floor(s + 0.5));
    if (s >= 3600) then return ('%dh%02dm'):format(math.floor(s / 3600), math.floor(s % 3600 / 60)); end
    if (s >= 60) then return ('%dm%02ds'):format(math.floor(s / 60), s % 60); end
    return ('%ds'):format(s);
end

local function fmt_ago(t)
    if (t == nil or t == 0) then return 'never'; end
    local d = os.time() - t;
    if (d < 60) then return 'just now'; end
    if (d < 3600) then return ('%d min ago'):format(math.floor(d / 60)); end
    if (d < 86400) then return ('%d h ago'):format(math.floor(d / 3600)); end
    return ('%d days ago'):format(math.floor(d / 86400));
end

local function send(command)
    AshitaCore:GetChatManager():QueueCommand(1, command);
end

---------------------------------------------------------------------------
-- Palette
---------------------------------------------------------------------------
local C = {
    white = { 236, 240, 255 }, dim = { 150, 160, 196 }, faint = { 98, 108, 146 },
    gold = { 246, 222, 150 }, amber = { 255, 190, 90 }, red = { 255, 104, 104 },
    green = { 120, 236, 150 }, cyan = { 130, 214, 255 }, panel = { 14, 16, 32 },
};

local ROLES = { 'tank', 'healer', 'support', 'melee', 'ranged', 'nuker', 'other' };
local ROLE_INFO = {
    tank    = { label = 'Tank',    color = { 96, 150, 240 } },
    healer  = { label = 'Healer',  color = { 104, 222, 150 } },
    support = { label = 'Support', color = { 190, 136, 250 } },
    melee   = { label = 'Melee',   color = { 246, 104, 88 } },
    ranged  = { label = 'Ranged',  color = { 246, 192, 84 } },
    nuker   = { label = 'Nuker',   color = { 246, 110, 200 } },
    other   = { label = 'Other',   color = { 160, 168, 196 } },
};

---------------------------------------------------------------------------
-- Textures
---------------------------------------------------------------------------
local tex = { cache = {} };
local d3d, d3d8dev;
do
    local ok, lib = pcall(require, 'd3d8');
    if (ok and lib ~= nil) then
        d3d = lib;
        local ok2, dev = pcall(lib.get_device);
        if (ok2) then d3d8dev = dev; end
    end
end

function tex.get(rel)
    local t = tex.cache[rel];
    if (t ~= nil) then return t and t.ref or nil; end
    tex.cache[rel] = false;
    if (d3d8dev == nil) then return nil; end
    local ok, res = pcall(function ()
        local path = ('%s\\addons\\%s\\assets\\%s.png'):format(AshitaCore:GetInstallPath(), addon.name, rel);
        if (not ashita.fs.exists(path)) then return nil; end
        local ptr = ffi.new('IDirect3DTexture8*[1]');
        if (ffi.C.D3DXCreateTextureFromFileA(d3d8dev, path, ptr) ~= ffi.C.S_OK) then return nil; end
        local texture = d3d.gc_safe_release(ffi.cast('IDirect3DTexture8*', ptr[0]));
        return { texture = texture, ref = tonumber(ffi.cast('uint32_t', texture)) };
    end);
    if (ok and res ~= nil) then
        tex.cache[rel] = res;
        return res.ref;
    end
    return nil;
end

---------------------------------------------------------------------------
-- Store: sets + history, in config\addons\trustsets\sets.lua
---------------------------------------------------------------------------
local function store_path()
    return ('%s\\config\\addons\\%s\\sets.lua'):format(AshitaCore:GetInstallPath(), addon.name);
end

local function serialize(v, indent)
    indent = indent or '';
    local t = type(v);
    if (t == 'string') then return ('%q'):format(v); end
    if (t == 'number' or t == 'boolean') then return tostring(v); end
    if (t ~= 'table') then return 'nil'; end
    local inner = indent .. '    ';
    local parts = {};
    for _, x in ipairs(v) do parts[#parts + 1] = inner .. serialize(x, inner); end
    local keys = {};
    for k in pairs(v) do if (type(k) == 'string') then keys[#keys + 1] = k; end end
    table.sort(keys);
    for _, k in ipairs(keys) do
        parts[#parts + 1] = ('%s[%q] = %s'):format(inner, k, serialize(v[k], inner));
    end
    if (#parts == 0) then return '{}'; end
    return '{\n' .. table.concat(parts, ',\n') .. '\n' .. indent .. '}';
end

local store = { sets = {}, stats = {} };
local dirty_at = nil;

local function default_store()
    local s = { sets = {}, stats = {} };
    for _, d in ipairs(data.default_sets) do
        local copy = {};
        for i, n in ipairs(d.trusts) do copy[i] = n; end
        s.sets[#s.sets + 1] = { name = d.name, trusts = copy };
    end
    return s;
end

local function clean_store(raw)
    local s = { sets = {}, stats = { trusts = {}, sets = {}, runs = 0, casts = 0, fails = 0 } };
    if (type(raw) ~= 'table') then return nil; end
    if (type(raw.sets) == 'table') then
        for _, st in ipairs(raw.sets) do
            if (type(st) == 'table' and type(st.name) == 'string' and st.name ~= '') then
                local t = {};
                if (type(st.trusts) == 'table') then
                    for _, n in ipairs(st.trusts) do
                        if (type(n) == 'string' and #t < 5) then t[#t + 1] = n; end
                    end
                end
                -- (r17r1) a saved slot the save could not tell (two learned trusts share the member's name): its
                -- choices, kept until a pick (/trusts pick <name>, or a tap in Full UI's Trusts page)
                local ask = nil;
                if (type(st.ask) == 'table') then
                    for _, a in ipairs(st.ask) do
                        if (type(a) == 'table' and type(a.from) == 'table') then
                            local fr = {};
                            for _, n in ipairs(a.from) do if (type(n) == 'string') then fr[#fr + 1] = n; end end
                            if (#fr > 1) then ask = ask or {}; ask[#ask + 1] = { from = fr }; end
                        end
                    end
                end
                s.sets[#s.sets + 1] = { name = st.name, trusts = t, ask = ask };
            end
        end
    end
    local r = raw.stats;
    if (type(r) == 'table') then
        if (type(r.trusts) == 'table') then
            for k, v in pairs(r.trusts) do
                if (type(k) == 'string' and type(v) == 'table') then
                    s.stats.trusts[k] = { casts = tonumber(v.casts) or 0, fails = tonumber(v.fails) or 0, last = tonumber(v.last) or 0 };
                end
            end
        end
        if (type(r.sets) == 'table') then
            for k, v in pairs(r.sets) do
                if (type(k) == 'string' and type(v) == 'table') then
                    s.stats.sets[k] = { runs = tonumber(v.runs) or 0, full = tonumber(v.full) or 0,
                        best = tonumber(v.best), total = tonumber(v.total) or 0, last = tonumber(v.last) or 0 };
                end
            end
        end
        s.stats.runs  = tonumber(r.runs) or 0;
        s.stats.casts = tonumber(r.casts) or 0;
        s.stats.fails = tonumber(r.fails) or 0;
    end
    return s;
end

local function load_store()
    local ok, raw = pcall(function ()
        local f = loadfile(store_path());
        if (f == nil) then return nil; end
        return f();
    end);
    local s = ok and clean_store(raw) or nil;
    if (s == nil or #s.sets == 0) then
        local d = default_store();
        s = s or clean_store(d);
        s.sets = d.sets;
    end
    return s;
end

local function save_store()
    dirty_at = nil;
    pcall(function ()
        local dir = ('%s\\config\\addons\\%s\\'):format(AshitaCore:GetInstallPath(), addon.name);
        if (not ashita.fs.exists(dir)) then ashita.fs.create_dir(dir); end
        local f = io.open(store_path(), 'w+');
        if (f == nil) then return; end
        f:write('-- trustsets: your sets and summon history. Safe to edit while the addon is unloaded.\nreturn ' .. serialize(store) .. '\n');
        f:close();
    end);
end

local function mark_dirty() dirty_at = dirty_at or os.clock(); end

local function active_set()
    if (#store.sets == 0) then store.sets[1] = { name = 'New set', trusts = {} }; end
    if (cfg.active == nil or store.sets[cfg.active] == nil) then cfg.active = 1; end
    return store.sets[cfg.active], cfg.active;
end

local function find_set(name)
    if (name == nil or name == '') then return nil; end
    local n = name:lower();
    for i, s in ipairs(store.sets) do if (s.name:lower() == n) then return i, s; end end
    for i, s in ipairs(store.sets) do if (s.name:lower():sub(1, #n) == n) then return i, s; end end
    return nil;
end

---------------------------------------------------------------------------
-- Catalog: the trust table merged with the game's spell data
---------------------------------------------------------------------------
local catalog = { list = {}, by_name = {}, by_id = {}, built = false, owned_at = -10, total = 0, owned = 0 };

local function res_str(arr)
    if (arr == nil) then return ''; end
    for _, i in ipairs({ 1, 3, 0, 2 }) do
        local ok, v = pcall(function () return arr[i]; end);
        if (ok and type(v) == 'string' and v ~= '') then return v; end
    end
    return '';
end

local function clean_desc(s)
    s = s:gsub('[%z\1-\31]', ' '):gsub('%s+', ' ');
    return (s:gsub('^%s+', ''):gsub('%s+$', ''));
end

local function add_entry(e)
    e.key = e.name:lower();
    e.pkey = norm(e.party or strip_variant(e.name));
    e.base = e.base or norm(strip_variant(e.name));
    catalog.list[#catalog.list + 1] = e;
    catalog.by_name[e.key] = e;
    if (e.id) then catalog.by_id[e.id] = e; end
end

local function build_catalog()
    catalog.list, catalog.by_name, catalog.by_id = {}, {}, {};
    local rm = AshitaCore:GetResourceManager();
    local types = {};
    for _, t in ipairs(data.trusts) do
        local e = { name = t.name, job = t.job, role = t.role, icon = t.icon, base = t.base, party = t.party, note = t.note, listed = true };
        local sp = rm:GetSpellByName(t.name, 2) or rm:GetSpellByName(t.name, 0);
        if (sp ~= nil) then
            e.id     = sp.Index;
            e.cast   = (sp.CastTime or 0) / 4;
            e.recast = (sp.RecastDelay or 0) / 4;
            e.desc   = clean_desc(res_str(sp.Description));
            types[sp.Type] = (types[sp.Type] or 0) + 1;
        end
        add_entry(e);
    end
    -- Anything in the game's trust range not listed above (new trusts etc.).
    local trust_type, best = nil, 0;
    for ty, n in pairs(types) do if (n > best) then trust_type, best = ty, n; end end
    local seen = {};
    for _, e in ipairs(catalog.list) do if (e.id) then seen[e.id] = true; end end
    if (trust_type ~= nil) then
        for id = 850, 1300 do
            if (not seen[id]) then
                local sp = rm:GetSpellById(id);
                if (sp ~= nil and sp.Type == trust_type) then
                    local name = res_str(sp.Name);
                    if (name ~= '' and catalog.by_name[name:lower()] == nil) then
                        add_entry({ name = name, job = '?', role = 'other', note = '', id = sp.Index,
                            cast = (sp.CastTime or 0) / 4, recast = (sp.RecastDelay or 0) / 4,
                            desc = clean_desc(res_str(sp.Description)) });
                    end
                end
            end
        end
    end
    table.sort(catalog.list, function (a, b) return a.name:lower() < b.name:lower(); end);
    catalog.built = true;
    catalog.owned_at = -10;
end

local function refresh_owned(now, force)
    if (not force and now - catalog.owned_at < 2.0) then return; end
    catalog.owned_at = now;
    local pl = AshitaCore:GetMemoryManager():GetPlayer();
    local total, owned = 0, 0;
    for _, e in ipairs(catalog.list) do
        if (e.id ~= nil) then
            total = total + 1;
            local ok, has = pcall(function () return pl:HasSpell(e.id); end);
            e.owned = ok and has == true;
            if (e.owned) then owned = owned + 1; end
        else
            e.owned = false;
        end
    end
    catalog.total, catalog.owned = total, owned;
end

local function entry(name)
    if (name == nil) then return nil; end
    return catalog.by_name[name:lower()];
end

local function recast_left(e)
    if (e == nil or e.id == nil) then return 0; end
    local ok, t = pcall(function () return AshitaCore:GetMemoryManager():GetRecast():GetSpellTimer(e.id); end);
    if (not ok or t == nil) then return 0; end
    return t / 60;
end

---------------------------------------------------------------------------
-- Party scan
---------------------------------------------------------------------------
local party = { players = 1, trusts = 0, names = {}, sids = {}, me = 0, leader = 0, at = -10 };

-- (r17r1, Onzozo: "in the original party that I saved Shantotto number 2, and when it gets recast I get D Shantotto")
-- Which trust a party member IS: the spell that summoned it. The game's party list gives every variant one name
-- ("Shantotto" for Shantotto, Shantotto II and D. Shantotto), so a name says nothing; our own cast does. When the
-- player's cast of a trust spell finishes (0x028 category 4 by the player, its spell id), the trust that joins next
-- (a new party member with a trust's server id, within 20 s) is that spell; one that joined in the 5 s before the
-- packet is matched the same way. Kept while it stays in the party (trusts go at a zone change anyway).
local ident = { by_sid = {}, pending = nil, seen = {} };
local function ident_join(sid, id)
    ident.by_sid[sid] = id;
    ident.pending = nil;
end
local function ident_cast(id, now)
    if (catalog.by_id[id] == nil) then return; end
    local fresh = {};
    for sid, t in pairs(ident.seen) do if (ident.by_sid[sid] == nil and now - t <= 5) then fresh[#fresh + 1] = sid; end end
    if (#fresh == 1) then ident_join(fresh[1], id); else ident.pending = { id = id, t = now }; end
end
local function ident_scan(sids, now)
    local here = {};
    for _, sid in ipairs(sids) do
        here[sid] = true;
        if (ident.seen[sid] == nil) then
            ident.seen[sid] = now;
            local pd = ident.pending;
            if (ident.by_sid[sid] == nil and pd and now - pd.t <= 20) then ident_join(sid, pd.id); end
        end
    end
    for sid in pairs(ident.seen) do if (not here[sid]) then ident.seen[sid] = nil; ident.by_sid[sid] = nil; end end
end
-- a party member's trust: its spell's entry when we saw it cast; else the ONE learned trust whose party name is the
-- member's exactly; else nil and the candidates (two or more: which one is not guessed)
local function member_trust(sid, pname)
    local id = ident.by_sid[sid];
    if (id and catalog.by_id[id]) then return catalog.by_id[id]; end
    local c = {};
    for _, en in ipairs(catalog.list) do if (en.id and en.pkey == pname and en.owned ~= false) then c[#c + 1] = en; end end
    if (#c == 0) then for _, en in ipairs(catalog.list) do if (en.id and en.owned ~= false and en.pkey and #en.pkey >= 3 and #pname >= 3 and (en.pkey:sub(1, #pname) == pname or pname:sub(1, #en.pkey) == en.pkey)) then c[#c + 1] = en; end end end
    if (#c == 1) then return c[1]; end
    return nil, c;
end

local function scan_party(now)
    if (now ~= nil and now - party.at < 0.25) then return party; end
    local p = AshitaCore:GetMemoryManager():GetParty();
    local out = { players = 0, trusts = 0, names = {}, sids = {}, at = now or os.clock() };
    out.me = p:GetMemberServerId(0);
    for i = 0, 5 do
        if (p:GetMemberIsActive(i) ~= 0) then
            local id = p:GetMemberServerId(i);
            if (i > 0 and id >= 0x01000000) then
                out.trusts = out.trusts + 1;
                out.names[#out.names + 1] = norm(p:GetMemberName(i));
                out.sids[#out.sids + 1] = id;
            else
                out.players = out.players + 1;
            end
        end
    end
    if (out.players == 0) then out.players = 1; end
    out.leader = p:GetAlliancePartyLeaderServerId1();
    pcall(ident_scan, out.sids, os.clock());
    party = out;
    return out;
end

local function name_match(pkey, n)
    local L = math.min(#pkey, #n, 7);
    return L >= 3 and pkey:sub(1, L) == n:sub(1, L);
end

local function is_out(e, p)
    if (e == nil or e.pkey == nil) then return false; end
    p = p or party;
    for i, n in ipairs(p.names) do
        local sid = p.sids and p.sids[i];
        local known = sid and ident.by_sid[sid];
        if (known) then   -- (r17r1) this member's spell is known: out only if it is this one
            if (known == e.id) then return true; end
        elseif (name_match(e.pkey, n)) then return true; end
    end
    return false;
end

local function free_slots(p)
    p = p or party;
    return math.max(0, math.min(cfg.max_trusts - p.trusts, 6 - p.players - p.trusts));
end

---------------------------------------------------------------------------
-- Summon engine
---------------------------------------------------------------------------
local eng = { active = false, queue = {}, pos = 0, phase = 'idle', t = 0, status = {}, set = nil };

local function stat_trust(name)
    local s = store.stats.trusts[name];
    if (s == nil) then
        s = { casts = 0, fails = 0, last = 0 };
        store.stats.trusts[name] = s;
    end
    return s;
end

local function finish(reason)
    if (not eng.active) then return; end
    eng.active = false;
    eng.phase = 'idle';
    local secs = os.clock() - eng.started;
    local ok, failed = eng.ok, eng.fail;
    if (not eng.single) then
        local st = store.stats.sets[eng.set] or { runs = 0, full = 0, total = 0, last = 0 };
        st.runs = st.runs + 1;
        st.last = os.time();
        if (failed == 0 and ok > 0 and reason == nil) then
            st.full = st.full + 1;
            st.total = (st.total or 0) + secs;
            if (st.best == nil or secs < st.best) then st.best = secs; end
        end
        store.stats.sets[eng.set] = st;
        store.stats.runs = store.stats.runs + 1;
    end
    eng.last_result = { ok = ok, fail = failed, secs = secs, reason = reason, at = os.clock() };
    mark_dirty();
    if (cfg.announce) then
        local m = ('%s: %d summoned'):format(eng.set, ok);
        if (failed > 0) then m = m .. (', %d failed'):format(failed); end
        m = m .. (' in %s.'):format(fmt_secs(secs));
        if (reason) then m = m .. ' (' .. reason .. ')'; end
        msg(m);
    end
end

local function stop(reason)
    if (eng.active) then finish(reason or 'stopped'); end
end

-- Works out what to cast for a set right now. Returns queue, skipped list.
local function plan(set)
    local p = scan_party();
    local queue, skipped = {}, {};
    local bases = {};
    for _, n in ipairs(p.names) do bases[#bases + 1] = n; end
    local room = free_slots(p);
    local used = {};
    for _, name in ipairs(set.trusts) do
        local e = entry(name);
        local why = nil;
        if (e == nil or e.id == nil) then
            why = 'not found in the spell list';
        elseif (not e.owned) then
            why = 'not learned';
        elseif (is_out(e, p)) then
            why = 'already out';
        elseif (used[e.base]) then
            why = 'same character as ' .. used[e.base];
        elseif (#queue >= room) then
            why = 'no room in party';
        end
        if (why) then
            skipped[#skipped + 1] = { name = name, why = why };
        else
            queue[#queue + 1] = e;
            used[e.base] = e.name;
        end
    end
    return queue, skipped, room;
end

local function start(set, single)
    if (eng.active) then warn('Already summoning. /trusts stop to cancel.'); return; end
    refresh_owned(os.clock(), true);
    local p = scan_party();
    if (p.players > 1 and p.leader ~= 0 and p.leader ~= p.me) then
        warn('Only the party leader can call trusts.');
        return;
    end
    local queue, skipped = plan(set);
    eng.status = {};
    for _, s in ipairs(skipped) do
        eng.status[s.name] = (s.why == 'already out') and 'out' or 'skip';
        if (s.why ~= 'already out' and cfg.announce) then msg(('Skipping %s: %s.'):format(s.name, s.why)); end
    end
    if (#queue == 0) then
        msg(free_slots(p) == 0 and 'No room for more trusts.' or 'Nothing to summon for ' .. set.name .. '.');
        return;
    end
    eng.active, eng.queue, eng.pos, eng.phase = true, queue, 0, 'next';
    eng.started, eng.ok, eng.fail, eng.set, eng.single = os.clock(), 0, 0, set.name, single == true;
    eng.last_result = nil;
    for _, e in ipairs(queue) do eng.status[e.name] = 'queued'; end
    if (cfg.announce) then
        local names = {};
        for _, e in ipairs(queue) do names[#names + 1] = e.name; end
        msg(('Summoning %s: %s'):format(set.name, table.concat(names, ', ')));
    end
    if (cfg.compact_after) then cfg.compact = true; settings.save(); end
end

local function cast_one(e)
    if (eng.active) then warn('Already summoning.'); return; end
    eng.status = {};
    start({ name = e.name, trusts = { e.name } }, true);
end

local function fail_current(why)
    local e = eng.cur;
    eng.fail = eng.fail + 1;
    store.stats.fails = store.stats.fails + 1;
    stat_trust(e.name).fails = stat_trust(e.name).fails + 1;
    eng.status[e.name] = 'fail';
    if (cfg.announce) then warn(('%s: %s.'):format(e.name, why)); end
    mark_dirty();
end

local function engine_tick(now)
    if (not eng.active) then return; end
    local p = scan_party(now);

    if (eng.phase == 'next') then
        eng.pos = eng.pos + 1;
        local e = eng.queue[eng.pos];
        if (e == nil) then finish(); return; end
        eng.cur = e;
        if (is_out(e, p)) then
            eng.status[e.name] = 'out';
            eng.phase = 'next';
            return;
        end
        if (free_slots(p) == 0) then
            for i = eng.pos, #eng.queue do eng.status[eng.queue[i].name] = 'skip'; end
            finish('party full');
            return;
        end
        local rc = recast_left(e);
        if (rc > 0) then
            eng.status[e.name] = 'skip';
            if (cfg.announce) then msg(('Skipping %s: recast %s.'):format(e.name, fmt_secs(rc))); end
            return;
        end
        eng.evt, eng.got_start = nil, false;
        eng.before = p.trusts;
        eng.status[e.name] = 'casting';
        eng.phase, eng.t = 'casting', now;
        send(('/ma "%s" <me>'):format(e.name));
    elseif (eng.phase == 'casting') then
        local e = eng.cur;
        if (eng.evt == 'finish') then
            eng.ok = eng.ok + 1;
            store.stats.casts = store.stats.casts + 1;
            local s = stat_trust(e.name);
            s.casts, s.last = s.casts + 1, os.time();
            eng.status[e.name] = 'out';
            eng.phase, eng.t = 'after', now;
            mark_dirty();
        elseif (eng.evt == 'interrupt') then
            fail_current('interrupted');
            eng.phase, eng.t = 'after', now;
        elseif (not eng.got_start and now - eng.t > 3.0) then
            fail_current('the cast did not start');
            eng.phase, eng.t = 'after', now - math.max(0, cfg.gap - 1.0);
        elseif (now - eng.t > (e.cast or 5) + 6) then
            fail_current('timed out');
            eng.phase, eng.t = 'after', now;
        end
    elseif (eng.phase == 'after') then
        local joined = p.trusts > (eng.before or 0);
        if (now - eng.t >= cfg.gap and (joined or now - eng.t >= 5 or eng.status[eng.cur.name] ~= 'out')) then
            eng.phase = 'next';
        end
    end
end

local function on_action(e)
    local data_raw = e.data_raw;
    local function rd(off, len) return ashita.bits.unpack_be(data_raw, 0, off, len); end
    local me = AshitaCore:GetMemoryManager():GetParty():GetMemberServerId(0);
    if (rd(40, 32) ~= me) then return; end
    local cat, param = rd(82, 4), rd(86, 16);
    if (cat == 4) then pcall(ident_cast, param, os.clock()); end   -- (r17r1) a trust's identity: the spell that called it
    if (not eng.active or eng.phase ~= 'casting') then return; end
    if (cat == 8) then
        if (param == 24931) then eng.got_start = true;
        elseif (param == 28787) then eng.evt = 'interrupt'; end
    elseif (cat == 4) then
        eng.got_start = true;
        if (eng.cur ~= nil and param == eng.cur.id) then eng.evt = 'finish'; end
    end
end

---------------------------------------------------------------------------
-- Set editing
---------------------------------------------------------------------------
local ui = {
    open = { cfg.visible }, sel = nil, hover = nil, search = { '' }, name_buf = { '' }, name_for = nil,
    confirm_delete = nil, error = nil, toast = nil,
};

local function toast(s) ui.toast = { text = s, at = os.clock() }; end

local function in_set(set, name)
    for i, n in ipairs(set.trusts) do if (n:lower() == name:lower()) then return i; end end
    return nil;
end

local function toggle_in_set(set, e)
    local i = in_set(set, e.name);
    if (i) then
        table.remove(set.trusts, i);
    else
        if (#set.trusts >= 5) then toast('A set holds five trusts. Remove one first.'); return; end
        for _, n in ipairs(set.trusts) do
            local o = entry(n);
            if (o and o.base == e.base) then toast(('%s and %s are the same character.'):format(o.name, e.name)); return; end
        end
        set.trusts[#set.trusts + 1] = e.name;
    end
    mark_dirty();
end

local function new_set_name(base)
    local n, k = base, 2;
    while (find_set(n) and select(2, find_set(n)).name:lower() == n:lower()) do n = ('%s %d'):format(base, k); k = k + 1; end
    return n;
end

---------------------------------------------------------------------------
-- Drawing primitives
---------------------------------------------------------------------------
local function dtext(dl, x, y, c, s, a)
    dl:AddText({ x + 1, y + 1 }, rgba(0, 0, 0, math.floor((a or 255) * 0.8)), s);
    dl:AddText({ x, y }, col(c, a), s);
end

local function dtext_c(dl, x, y, w, c, s, a) dtext(dl, x + math.floor((w - text_w(s)) / 2), y, c, s, a); end

local function initials(name)
    local n = strip_variant(name);
    local a, b = n:match('^(%a)%a*[%s%-]+(%u)');
    if (a) then return a .. b; end
    return n:sub(1, 2);
end

-- A trust portrait with status decoration.
-- o.status: 'out' | 'casting' | 'queued' | 'fail' | 'skip' | nil ; o.dim ; o.recast ; o.check
local function portrait(dl, e, x, y, size, o)
    o = o or {};
    local r = size / 2;
    local cx, cy = x + r, y + r;
    local ref = (e and e.icon) and tex.get('portraits\\' .. e.icon) or nil;
    if (ref == nil and e ~= nil) then ref = tex.get('portraits\\_role_' .. (e.role or 'other')); end
    if (ref ~= nil) then
        dl:AddImage(ref, { x, y }, { x + size, y + size }, { 0, 0 }, { 1, 1 }, rgba(255, 255, 255, 255));
        if (e and not e.icon) then
            local s = initials(e.name);
            dtext_c(dl, x, cy - 10, size, C.white, s);
        end
    else
        local rc = e and ROLE_INFO[e.role or 'other'].color or C.faint;
        dl:AddCircleFilled({ cx, cy }, r - 1, col(rc, 255), 32);
        dl:AddCircle({ cx, cy }, r - 1, col(C.gold), 32, 2);
        if (e) then dtext_c(dl, x, cy - 7, size, C.white, initials(e.name)); end
    end
    if (o.dim) then dl:AddCircleFilled({ cx, cy }, r - 2, rgba(6, 8, 20, 165), 32); end
    if (o.recast and o.recast > 0) then
        dl:AddCircleFilled({ cx, cy }, r - 2, rgba(4, 6, 16, 180), 32);
        dtext_c(dl, x, cy - 7, size, C.white, fmt_secs(o.recast));
    end
    local st = o.status;
    local t = os.clock();
    if (st == 'out') then
        dl:AddCircle({ cx, cy }, r + 1, col(C.green, 255), 40, 3);
    elseif (st == 'casting') then
        local pulse = 0.5 + 0.5 * math.sin(t * 7);
        dl:AddCircle({ cx, cy }, r + 1, col(C.amber, math.floor(150 + 105 * pulse)), 40, 3);
        dl:AddCircle({ cx, cy }, r + 4 + pulse * 3, col(C.amber, math.floor(110 * (1 - pulse))), 40, 2);
    elseif (st == 'queued') then
        dl:AddCircle({ cx, cy }, r + 1, col(C.gold, 150), 40, 2);
    elseif (st == 'fail') then
        dl:AddCircle({ cx, cy }, r + 1, col(C.red, 255), 40, 3);
    elseif (st == 'skip') then
        dl:AddCircle({ cx, cy }, r + 1, col(C.faint, 255), 40, 2);
    end
    if (o.check) then
        local bx, by = x + size - 9, y + 9;
        dl:AddCircleFilled({ bx, by }, 8, col(C.gold), 16);
        dl:AddLine({ bx - 4, by }, { bx - 1, by + 3 }, rgba(30, 20, 10, 255), 2);
        dl:AddLine({ bx - 1, by + 3 }, { bx + 4, by - 3 }, rgba(30, 20, 10, 255), 2);
    end
end

local function role_icon(dl, role, x, y, size)
    local ref = tex.get('role_' .. role);
    if (ref ~= nil) then
        dl:AddImage(ref, { x, y }, { x + size, y + size }, { 0, 0 }, { 1, 1 }, rgba(255, 255, 255, 255));
    else
        dl:AddRectFilled({ x, y }, { x + size, y + size }, col(ROLE_INFO[role].color), 4);
    end
end

-- Pill button drawn on the draw list. Returns clicked.
local function chip(dl, id, label, x, y, w, h, active, tone)
    imgui.SetCursorScreenPos({ x, y });
    local clicked = imgui.InvisibleButton(id, { w, h });
    local hov, down = imgui.IsItemHovered(), imgui.IsItemActive();
    local c = tone or { 78, 108, 206 };
    if (active) then
        local d = rgba(c[1] * 0.4, c[2] * 0.4, c[3] * 0.4, 255);
        dl:AddRectFilledMultiColor({ x, y }, { x + w, y + h }, col(c), col(c), d, d);
        dl:AddRect({ x, y }, { x + w, y + h }, col(C.gold), 4, 0, 1.5);
    else
        dl:AddRectFilled({ x, y }, { x + w, y + h }, rgba(22, 26, 52, 255), 4);
        dl:AddRect({ x, y }, { x + w, y + h }, rgba(84, 96, 142, 255), 4, 0, 1);
    end
    if (hov) then dl:AddRect({ x, y }, { x + w, y + h }, rgba(255, 255, 255, 200), 4, 0, 1); end
    local fs = imgui.GetFontSize();
    dtext_c(dl, x, y + math.floor((h - fs) / 2) + (down and 1 or 0), w, active and { 255, 255, 255 } or C.dim, label);
    return clicked;
end

-- Big gradient action button.
local function big_button(dl, id, label, x, y, w, h, top, bottom, enabled)
    imgui.SetCursorScreenPos({ x, y });
    local clicked = imgui.InvisibleButton(id, { w, h });
    local hov, down = imgui.IsItemHovered(), imgui.IsItemActive();
    if (enabled == false) then top, bottom = { 60, 64, 84 }, { 30, 32, 44 }; end
    local dy = down and 1 or 0;
    dl:AddRectFilled({ x, y + 2 }, { x + w, y + h + 2 }, rgba(0, 0, 0, 120), 7);
    dl:AddRectFilledMultiColor({ x, y + dy }, { x + w, y + h + dy }, col(top), col(top), col(bottom), col(bottom));
    dl:AddLine({ x + 4, y + 1 + dy }, { x + w - 4, y + 1 + dy }, rgba(255, 255, 255, 110), 1);
    dl:AddRect({ x, y + dy }, { x + w, y + h + dy }, hov and col(C.gold) or rgba(255, 236, 190, 150), 6, 0, hov and 2 or 1);
    local fs = imgui.GetFontSize();
    dtext_c(dl, x, y + dy + math.floor((h - fs) / 2), w, { 255, 255, 255 }, label);
    return clicked and enabled ~= false;
end

local function section(dl, title, x, y, w)
    dtext(dl, x, y, C.gold, title);
    local tw = text_w(title);
    dl:AddLine({ x + tw + 8, y + 8 }, { x + w, y + 8 }, rgba(246, 222, 150, 70), 1);
end

local function bar(dl, x, y, w, h, frac, c)
    dl:AddRectFilled({ x, y }, { x + w, y + h }, rgba(10, 12, 26, 255), 3);
    if (frac > 0) then
        local fw = math.max(3, w * math.min(1, frac));
        dl:AddRectFilledMultiColor({ x, y }, { x + fw, y + h }, col(c), col(c), rgba(c[1] * 0.5, c[2] * 0.5, c[3] * 0.5, 255), rgba(c[1] * 0.5, c[2] * 0.5, c[3] * 0.5, 255));
    end
    dl:AddRect({ x, y }, { x + w, y + h }, rgba(84, 96, 142, 200), 3, 0, 1);
end

local function trust_status(e)
    if (e == nil) then return nil; end
    local s = eng.status[e.name];
    if (eng.active and s) then return s; end
    if (is_out(e)) then return 'out'; end
    if (not eng.active and s == 'fail' and eng.last_result and os.clock() - eng.last_result.at < 20) then return 'fail'; end
    return nil;
end

-- BeginChild/EndChild that always closes, even if fn errors (re-raised after).
-- Newer ImGui takes child flags (1 = border) instead of a bool; try both.
local child_style = nil;
local function begin_child(id, size, border)
    if (child_style ~= 'bool') then
        local ok = pcall(imgui.BeginChild, id, size, border and 1 or 0, 0);
        if (ok) then child_style = 'flags'; return; end
    end
    local ok = pcall(imgui.BeginChild, id, size, border == true);
    if (ok) then child_style = 'bool'; return; end
    imgui.BeginChild(id, size);
end

local function child(id, size, border, fn)
    begin_child(id, size, border);
    local ok, err = pcall(fn);
    imgui.EndChild();
    if (not ok) then error(err, 0); end
end

---------------------------------------------------------------------------
-- Tooltip / details
---------------------------------------------------------------------------
local function tooltip(e)
    if (not has('BeginTooltip')) then
        imgui.SetTooltip(('%s\n%s - %s%s\n%s'):format(e.name, ROLE_INFO[e.role].label, e.job or '?',
            e.owned and '' or '\nNot learned', e.note or ''));
        return;
    end
    imgui.BeginTooltip();
    opt('PushTextWrapPos', 300);
    imgui.TextColored(v4(C.gold), e.name);
    imgui.TextColored(v4(ROLE_INFO[e.role].color), ('%s  -  %s'):format(ROLE_INFO[e.role].label, e.job or '?'));
    if (not e.owned) then imgui.TextColored(v4(C.red), 'Not learned'); end
    if (e.note and e.note ~= '') then imgui.TextColored(v4(C.white), e.note); end
    imgui.TextColored(v4(C.faint), 'Click: add/remove   Right-click: pin details');
    opt('PopTextWrapPos');
    imgui.EndTooltip();
end

local function draw_details(set, w)
    local dl = imgui.GetWindowDrawList();
    local e = ui.hover or ui.sel;
    local x, y = v2(imgui.GetCursorScreenPos());
    if (e == nil) then
        section(dl, 'DETAILS', x, y, w - 8);
        imgui.Dummy({ w - 8, 22 });
        opt('PushTextWrapPos', 0);
        imgui.TextColored(v4(C.dim), 'Hover a trust to see its details here. Right-click one to pin it.');
        opt('PopTextWrapPos');
        return;
    end
    section(dl, ui.hover and 'DETAILS' or 'DETAILS (pinned)', x, y, w - 8);
    y = y + 24;
    local ps = 108;
    local px = x + math.floor((w - 8 - ps) / 2);
    dl:AddCircleFilled({ px + ps / 2, y + ps / 2 + 4 }, ps / 2 + 14, col(ROLE_INFO[e.role].color, 40), 48);
    portrait(dl, e, px, y, ps, { status = trust_status(e), dim = not e.owned });
    y = y + ps + 8;
    font_scale(1.25);
    dtext_c(dl, x, y, w - 8, C.white, e.name);
    font_scale(1.0);
    y = y + 22;
    local tag = ('%s  -  %s'):format(ROLE_INFO[e.role].label, e.job or '?');
    local tw = text_w(tag) + 34;
    local tx = x + math.floor((w - 8 - tw) / 2);
    dl:AddRectFilled({ tx, y }, { tx + tw, y + 20 }, col(ROLE_INFO[e.role].color, 60), 10);
    dl:AddRect({ tx, y }, { tx + tw, y + 20 }, col(ROLE_INFO[e.role].color, 200), 10, 0, 1);
    role_icon(dl, e.role, tx + 4, y + 2, 16);
    dtext(dl, tx + 26, y + 3, C.white, tag);
    y = y + 28;
    imgui.SetCursorScreenPos({ x, y });

    local function row(label, value, c)
        imgui.TextColored(v4(C.faint), label);
        imgui.SameLine(96);
        imgui.TextColored(v4(c or C.white), value);
    end
    row('Learned', e.id == nil and 'not in spell list' or (e.owned and 'yes' or 'no'), e.owned and C.green or C.red);
    if (e.id) then
        row('Cast time', ('%.1fs'):format(e.cast or 0));
        local rc = recast_left(e);
        row('Recast', rc > 0 and ('%s left'):format(fmt_secs(rc)) or ('%s, ready'):format(fmt_secs(e.recast or 0)), rc > 0 and C.amber or C.white);
    end
    local st = trust_status(e);
    row('Status', st == 'out' and 'in your party' or (st or 'not out'), st == 'out' and C.green or C.dim);
    local hs = store.stats.trusts[e.name];
    row('Summoned', hs and ('%d times, %s'):format(hs.casts, fmt_ago(hs.last)) or 'never');
    if (hs and hs.fails > 0) then row('Failed', tostring(hs.fails), C.red); end

    opt('Spacing');
    opt('PushTextWrapPos', 0);
    if (e.note and e.note ~= '') then
        imgui.TextColored(v4(C.gold), 'About');
        imgui.TextColored(v4(C.white), e.note);
    end
    if (e.desc and e.desc ~= '') then
        opt('Spacing');
        imgui.TextColored(v4(C.gold), 'In-game description');
        imgui.TextColored(v4(C.dim), e.desc);
    end
    opt('PopTextWrapPos');
    opt('Spacing');

    local idx = in_set(set, e.name);
    if (imgui.Button(idx and 'Remove from set##det' or 'Add to set##det', { (w - 16) / 2, 0 })) then toggle_in_set(set, e); end
    imgui.SameLine();
    if (imgui.Button('Cast now##det', { (w - 16) / 2, 0 })) then
        if (e.owned) then cast_one(e); else toast(e.name .. ' is not learned.'); end
    end
    if (st == 'out' and imgui.Button('Release##det', { w - 12, 0 })) then
        send(('/refa "%s"'):format(e.name));
    end
end

---------------------------------------------------------------------------
-- Full window parts
---------------------------------------------------------------------------
local function draw_sets(w)
    local dl = imgui.GetWindowDrawList();
    local x, y = v2(imgui.GetCursorScreenPos());
    section(dl, 'SETS', x, y, w - 10);
    y = y + 24;
    for i, s in ipairs(store.sets) do
        local h = 50;
        imgui.SetCursorScreenPos({ x, y });
        if (imgui.InvisibleButton('##setrow' .. i, { w - 10, h })) then
            cfg.active = i;
            ui.confirm_delete = nil;
            settings.save();
        end
        local hov = imgui.IsItemHovered();
        local act = (i == cfg.active);
        if (act) then
            dl:AddRectFilledMultiColor({ x, y }, { x + w - 10, y + h }, rgba(60, 70, 140, 220), rgba(30, 36, 80, 120), rgba(30, 36, 80, 120), rgba(60, 70, 140, 220));
            dl:AddRect({ x, y }, { x + w - 10, y + h }, col(C.gold, 200), 6, 0, 1.5);
        elseif (hov) then
            dl:AddRectFilled({ x, y }, { x + w - 10, y + h }, rgba(40, 46, 90, 140), 6);
        end
        dtext(dl, x + 8, y + 4, act and C.white or C.dim, fit(s.name, w - 50));
        local cnt = ('%d'):format(#s.trusts);
        dtext(dl, x + w - 20 - text_w(cnt), y + 4, C.faint, cnt);
        for k, n in ipairs(s.trusts) do
            portrait(dl, entry(n) or { name = n, role = 'other' }, x + 8 + (k - 1) * 24, y + 24, 22, {});
        end
        y = y + h + 4;
    end
    imgui.SetCursorScreenPos({ x, y + 4 });
    local bw = math.floor((w - 18) / 3);
    if (imgui.Button('New##set', { bw, 0 })) then
        store.sets[#store.sets + 1] = { name = new_set_name('New set'), trusts = {} };
        cfg.active = #store.sets;
        mark_dirty(); settings.save();
    end
    imgui.SameLine();
    if (imgui.Button('Copy##set', { bw, 0 })) then
        local s = active_set();
        local copy = {};
        for k, n in ipairs(s.trusts) do copy[k] = n; end
        store.sets[#store.sets + 1] = { name = new_set_name(s.name .. ' copy'), trusts = copy };
        cfg.active = #store.sets;
        mark_dirty(); settings.save();
    end
    imgui.SameLine();
    local armed = ui.confirm_delete == cfg.active;
    if (armed) then imgui.PushStyleColor(ImGuiCol_Button, { 0.6, 0.15, 0.15, 1 }); end
    if (imgui.Button(armed and 'Sure?##set' or 'Delete##set', { bw, 0 })) then
        if (armed) then
            table.remove(store.sets, cfg.active);
            cfg.active = math.max(1, math.min(cfg.active, #store.sets));
            ui.confirm_delete = nil;
            mark_dirty(); settings.save();
        else
            ui.confirm_delete = cfg.active;
        end
    end
    if (armed) then imgui.PopStyleColor(1); end
    local i = cfg.active;
    if (imgui.Button('Move up##set', { (w - 14) / 2, 0 }) and i > 1) then
        store.sets[i], store.sets[i - 1] = store.sets[i - 1], store.sets[i];
        cfg.active = i - 1; mark_dirty(); settings.save();
    end
    imgui.SameLine();
    if (imgui.Button('Move down##set', { (w - 14) / 2, 0 }) and i < #store.sets) then
        store.sets[i], store.sets[i + 1] = store.sets[i + 1], store.sets[i];
        cfg.active = i + 1; mark_dirty(); settings.save();
    end
    if (imgui.Button('Save party as set##set', { w - 10, 0 })) then
        AshitaCore:GetChatManager():QueueCommand(-1, '/trusts save');
    end
    if (imgui.IsItemHovered()) then imgui.SetTooltip('Makes a new set from the trusts in your party right now.'); end
end

local function composition(set)
    local counts, warn_list = {}, {};
    for _, r in ipairs(ROLES) do counts[r] = 0; end
    local bases, cast = {}, 0;
    for _, n in ipairs(set.trusts) do
        local e = entry(n);
        local r = e and e.role or 'other';
        counts[r] = counts[r] + 1;
        if (e) then
            cast = cast + (e.cast or 0);
            if (bases[e.base]) then warn_list[#warn_list + 1] = ('%s and %s are the same character'):format(bases[e.base], e.name); end
            bases[e.base] = e.name;
            if (e.id and not e.owned) then warn_list[#warn_list + 1] = e.name .. ' is not learned'; end
        else
            warn_list[#warn_list + 1] = n .. ' is not a known trust';
        end
    end
    if (#set.trusts > 0) then
        if (counts.healer == 0) then warn_list[#warn_list + 1] = 'no healer'; end
        if (counts.tank == 0) then warn_list[#warn_list + 1] = 'no tank'; end
    end
    if (#set.trusts > cfg.max_trusts) then
        warn_list[#warn_list + 1] = ('only %d fit with your trust limit'):format(cfg.max_trusts);
    end
    return counts, warn_list, cast;
end

local function draw_slots(set, w)
    local dl = imgui.GetWindowDrawList();
    local x, y = v2(imgui.GetCursorScreenPos());
    local size = 76;
    local gap = math.max(14, math.floor((w - 5 * size) / 5));
    for k = 1, 5 do
        local sx = x + (k - 1) * (size + gap) + math.floor(gap / 2);
        local name = set.trusts[k];
        local e = name and (entry(name) or { name = name, role = 'other' }) or nil;
        imgui.SetCursorScreenPos({ sx, y });
        local clicked = imgui.InvisibleButton('##slot' .. k, { size, size });
        local hov = imgui.IsItemHovered();
        if (e) then
            if (hov) then ui.hover = e.id and e or nil; end
            if (clicked) then ui.sel = e; end
            if (opt('IsItemClicked', 1)) then table.remove(set.trusts, k); mark_dirty(); end
            portrait(dl, e, sx, y, size, { status = trust_status(e), dim = (e.id ~= nil and not e.owned), recast = (not eng.active) and recast_left(e) or 0 });
            if (k > cfg.max_trusts) then
                dl:AddCircleFilled({ sx + size / 2, y + size / 2 }, size / 2 - 2, rgba(0, 0, 0, 150), 32);
                dtext_c(dl, sx, y + size / 2 - 7, size, C.red, 'no room');
            end
            dtext_c(dl, sx - gap / 2 + 2, y + size + 4, size + gap - 4, C.white, fit(e.name, size + gap - 6));
            -- arrows + remove
            local by = y + size + 22;
            local bw = math.floor(size / 3);
            if (chip(dl, '##l' .. k, '<', sx, by, bw - 2, 18, false) and k > 1) then
                set.trusts[k], set.trusts[k - 1] = set.trusts[k - 1], set.trusts[k]; mark_dirty();
            end
            if (chip(dl, '##x' .. k, 'x', sx + bw, by, bw - 2, 18, false, { 200, 70, 70 })) then
                table.remove(set.trusts, k); mark_dirty();
            end
            if (chip(dl, '##r' .. k, '>', sx + 2 * bw, by, bw - 2, 18, false) and k < #set.trusts) then
                set.trusts[k], set.trusts[k + 1] = set.trusts[k + 1], set.trusts[k]; mark_dirty();
            end
        else
            local cx, cy = sx + size / 2, y + size / 2;
            for a = 0, 23 do
                local a0, a1 = a * math.pi / 12, a * math.pi / 12 + math.pi / 24;
                dl:AddLine({ cx + math.cos(a0) * (size / 2 - 2), cy + math.sin(a0) * (size / 2 - 2) },
                           { cx + math.cos(a1) * (size / 2 - 2), cy + math.sin(a1) * (size / 2 - 2) }, rgba(120, 132, 176, hov and 255 or 150), 2);
            end
            dtext_c(dl, sx, cy - 8, size, hov and C.gold or C.faint, '+');
            dtext_c(dl, sx - gap / 2, y + size + 4, size + gap, C.faint, k <= cfg.max_trusts and 'empty' or 'over limit');
            if (hov) then imgui.SetTooltip('Click a trust below to add it.'); end
        end
    end
    imgui.SetCursorScreenPos({ x, y + size + 46 });
end

local function draw_action_row(set, w)
    local dl = imgui.GetWindowDrawList();
    local x, y = v2(imgui.GetCursorScreenPos());
    local queue, skipped, room = plan(set);
    if (not eng.active) then
        local label = #queue > 0 and ('Summon %d trust%s'):format(#queue, #queue == 1 and '' or 's') or 'Nothing to summon';
        if (big_button(dl, '##summon', label, x, y, 210, 36, { 70, 190, 120 }, { 20, 90, 54 }, #queue > 0)) then start(set); end
        if (imgui.IsItemHovered()) then
            local lines = {};
            for _, e in ipairs(queue) do lines[#lines + 1] = 'cast  ' .. e.name; end
            for _, s in ipairs(skipped) do lines[#lines + 1] = ('skip  %s (%s)'):format(s.name, s.why); end
            lines[#lines + 1] = ('room in party: %d'):format(room);
            imgui.SetTooltip(table.concat(lines, '\n'));
        end
    else
        if (big_button(dl, '##stop', 'Stop', x, y, 210, 36, { 210, 90, 80 }, { 110, 30, 30 }, true)) then stop(); end
    end
    if (big_button(dl, '##release', 'Release all', x + 220, y, 120, 36, { 90, 100, 170 }, { 34, 40, 90 }, party.trusts > 0)) then
        send('/refa all');
    end
    -- Status / progress
    local sx = x + 352;
    local sw = w - 360;
    if (eng.active) then
        local n = #eng.queue;
        local done = eng.pos - ((eng.phase == 'casting') and 1 or 0);
        local frac = n > 0 and math.max(0, done) / n or 0;
        if (eng.phase == 'casting' and eng.cur) then
            frac = frac + math.min(1, (os.clock() - eng.t) / math.max(1, (eng.cur.cast or 3))) / n * 0.9;
        end
        local what = eng.cur and (eng.phase == 'casting' and ('Casting %s'):format(eng.cur.name) or 'Waiting...') or 'Starting...';
        dtext(dl, sx, y, C.white, ('%s  (%d/%d)'):format(what, math.min(eng.pos, n), n));
        bar(dl, sx, y + 20, sw, 12, frac, C.amber);
    else
        local r = eng.last_result;
        local line = ('Party: %d player%s, %d trust%s  -  room for %d'):format(party.players, party.players == 1 and '' or 's',
            party.trusts, party.trusts == 1 and '' or 's', free_slots());
        dtext(dl, sx, y + 2, C.dim, line);
        if (r and os.clock() - r.at < 30) then
            local t = ('Last: %d summoned%s in %s'):format(r.ok, r.fail > 0 and (', %d failed'):format(r.fail) or '', fmt_secs(r.secs));
            dtext(dl, sx, y + 20, r.fail > 0 and C.amber or C.green, t);
        else
            local _, _, cast = composition(set);
            local est = cast + #queue * cfg.gap;
            if (#queue > 0) then dtext(dl, sx, y + 20, C.faint, ('About %s to summon'):format(fmt_secs(est))); end
        end
    end
    imgui.SetCursorScreenPos({ x, y + 46 });
end

local function draw_comp_strip(set, w)
    local dl = imgui.GetWindowDrawList();
    local x, y = v2(imgui.GetCursorScreenPos());
    local counts, warns = composition(set);
    local cx = x;
    for _, r in ipairs(ROLES) do
        if (counts[r] > 0) then
            role_icon(dl, r, cx, y, 18);
            dtext(dl, cx + 22, y + 1, ROLE_INFO[r].color, ('%d %s'):format(counts[r], ROLE_INFO[r].label));
            cx = cx + 30 + text_w(('%d %s'):format(counts[r], ROLE_INFO[r].label)) + 10;
        end
    end
    if (#warns > 0) then
        local t = '! ' .. table.concat(warns, ', ');
        dtext(dl, cx + 6, y + 1, C.amber, fit(t, math.max(40, x + w - cx - 10)));
        imgui.SetCursorScreenPos({ cx + 6, y });
        imgui.InvisibleButton('##warns', { math.max(10, x + w - cx - 10), 18 });
        if (imgui.IsItemHovered()) then imgui.SetTooltip(table.concat(warns, '\n')); end
    end
    imgui.SetCursorScreenPos({ x, y + 26 });
end

local function draw_browse(set, w, h)
    local dl = imgui.GetWindowDrawList();
    imgui.PushItemWidth(180);
    imgui.InputText('##search', ui.search, 32);
    imgui.PopItemWidth();
    if (ui.search[1] == '' and not imgui.IsItemActive()) then
        local ix, iy = v2(opt('GetItemRectMin'));
        if (has('GetItemRectMin')) then dl:AddText({ ix + 6, iy + 3 }, col(C.faint), 'Search trusts...'); end
    end
    imgui.SameLine();
    local lo = { cfg.learned_only };
    if (imgui.Checkbox('Learned only', lo)) then cfg.learned_only = lo[1]; settings.save(); end
    imgui.SameLine();
    imgui.TextColored(v4(C.faint), ('  %d / %d learned'):format(catalog.owned, catalog.total));

    local x, y = v2(imgui.GetCursorScreenPos());
    local cx = x;
    local filters = { 'all', 'tank', 'healer', 'support', 'melee', 'ranged', 'nuker' };
    for _, r in ipairs(filters) do
        local label = r == 'all' and 'All' or ROLE_INFO[r].label;
        local cw = text_w(label) + (r == 'all' and 18 or 36);
        if (chip(dl, '##rf' .. r, '', cx, y, cw, 22, cfg.role_filter == r, r ~= 'all' and ROLE_INFO[r].color or nil)) then
            cfg.role_filter = r; settings.save();
        end
        if (r ~= 'all') then
            role_icon(dl, r, cx + 4, y + 3, 16);
            dtext(dl, cx + 24, y + 4, cfg.role_filter == r and { 255, 255, 255 } or C.dim, label);
        else
            dtext_c(dl, cx, y + 4, cw, cfg.role_filter == r and { 255, 255, 255 } or C.dim, label);
        end
        cx = cx + cw + 6;
    end
    imgui.SetCursorScreenPos({ x, y + 30 });

    local _, avail_h = v2(avail());
    child('##grid', { w, math.max(120, avail_h) }, false, function ()
    local gdl = imgui.GetWindowDrawList();
    local gx, gy = v2(imgui.GetCursorScreenPos());
    local tile_w, tile_h, ps = 86, 92, 58;
    local cw = v2(avail());
    local cols = math.max(1, math.floor(cw / tile_w));
    local q = ui.search[1]:lower();
    local k = 0;
    for _, e in ipairs(catalog.list) do
        local show = (cfg.role_filter == 'all' or e.role == cfg.role_filter)
            and (not cfg.learned_only or e.owned)
            and (q == '' or e.key:find(q, 1, true) ~= nil or (e.job or ''):lower() == q);
        if (show) then
            local tx = gx + (k % cols) * tile_w;
            local ty = gy + math.floor(k / cols) * tile_h;
            imgui.SetCursorScreenPos({ tx, ty });
            local clicked = imgui.InvisibleButton('##t' .. e.key, { tile_w - 4, tile_h - 4 });
            local hov = imgui.IsItemHovered();
            local chosen = in_set(set, e.name) ~= nil;
            if (hov) then
                gdl:AddRectFilled({ tx, ty }, { tx + tile_w - 4, ty + tile_h - 4 }, rgba(50, 60, 120, 120), 8);
                ui.hover = e;
                tooltip(e);
            end
            if (chosen) then
                gdl:AddRect({ tx, ty }, { tx + tile_w - 4, ty + tile_h - 4 }, col(C.gold, 160), 8, 0, 1.5);
            end
            if (clicked) then toggle_in_set(set, e); end
            if (opt('IsItemClicked', 1)) then ui.sel = e; end
            portrait(gdl, e, tx + math.floor((tile_w - 4 - ps) / 2), ty + 4, ps,
                { status = trust_status(e), dim = not e.owned, check = chosen });
            dtext_c(gdl, tx, ty + ps + 8, tile_w - 4, e.owned and C.white or C.faint, fit(e.name, tile_w - 8));
            k = k + 1;
        end
    end
    imgui.SetCursorScreenPos({ gx, gy + math.ceil(k / cols) * tile_h });
    imgui.Dummy({ 1, 4 });
    if (k == 0) then imgui.TextColored(v4(C.dim), 'No trusts match.'); end
    end);
end

local function draw_stats(set, w)
    local dl = imgui.GetWindowDrawList();
    local _, avail_h = v2(avail());
    child('##stats', { w, math.max(120, avail_h) }, false, function ()
    dl = imgui.GetWindowDrawList();
    local x, y = v2(imgui.GetCursorScreenPos());
    local half = math.floor((w - 24) / 2);

    -- This set
    section(dl, 'THIS SET', x, y, half);
    local counts, warns, cast = composition(set);
    local yy = y + 24;
    for _, r in ipairs(ROLES) do
        if (r ~= 'other' or counts.other > 0) then
            role_icon(dl, r, x, yy, 18);
            dtext(dl, x + 24, yy + 1, C.dim, ROLE_INFO[r].label);
            for s = 0, 4 do
                local bx = x + 92 + s * 22;
                local lit = s < counts[r];
                dl:AddRectFilled({ bx, yy + 3 }, { bx + 18, yy + 15 }, lit and col(ROLE_INFO[r].color) or rgba(24, 28, 52, 255), 3);
                dl:AddRect({ bx, yy + 3 }, { bx + 18, yy + 15 }, rgba(84, 96, 142, 200), 3, 0, 1);
            end
            yy = yy + 22;
        end
    end
    yy = yy + 4;
    local learned = 0;
    for _, n in ipairs(set.trusts) do local e = entry(n); if (e and e.owned) then learned = learned + 1; end end
    dtext(dl, x, yy, C.dim, ('Learned: %d of %d'):format(learned, #set.trusts)); yy = yy + 18;
    dtext(dl, x, yy, C.dim, ('Total cast time: %s'):format(fmt_secs(cast))); yy = yy + 18;
    dtext(dl, x, yy, C.dim, ('Est. summon time: %s'):format(fmt_secs(cast + #set.trusts * cfg.gap))); yy = yy + 18;
    local ss = store.stats.sets[set.name];
    if (ss) then
        dtext(dl, x, yy, C.dim, ('Summoned %d times (%d full)'):format(ss.runs, ss.full)); yy = yy + 18;
        if (ss.best) then
            dtext(dl, x, yy, C.green, ('Fastest full: %s   average: %s'):format(fmt_secs(ss.best), fmt_secs((ss.total or 0) / math.max(1, ss.full)))); yy = yy + 18;
        end
        dtext(dl, x, yy, C.faint, 'Last used ' .. fmt_ago(ss.last)); yy = yy + 18;
    end
    for _, wtxt in ipairs(warns) do dtext(dl, x, yy, C.amber, '! ' .. fit(wtxt, half - 12)); yy = yy + 18; end
    local left_end = yy;

    -- Collection
    local rx = x + half + 24;
    section(dl, 'COLLECTION', rx, y, half);
    yy = y + 24;
    dtext(dl, rx, yy, C.white, ('%d of %d trusts learned'):format(catalog.owned, catalog.total));
    yy = yy + 20;
    bar(dl, rx, yy, half, 12, catalog.total > 0 and catalog.owned / catalog.total or 0, C.gold);
    yy = yy + 20;
    for _, r in ipairs(ROLES) do
        local tot, own = 0, 0;
        for _, e in ipairs(catalog.list) do
            if (e.role == r and e.id) then tot = tot + 1; if (e.owned) then own = own + 1; end end
        end
        if (tot > 0) then
            role_icon(dl, r, rx, yy, 16);
            dtext(dl, rx + 22, yy, C.dim, ROLE_INFO[r].label);
            bar(dl, rx + 88, yy + 3, half - 140, 10, own / tot, ROLE_INFO[r].color);
            dtext(dl, rx + half - 46, yy, C.faint, ('%d/%d'):format(own, tot));
            yy = yy + 20;
        end
    end
    yy = math.max(yy, left_end) + 10;

    -- History
    section(dl, 'HISTORY', x, yy, w - 16);
    yy = yy + 24;
    local st = store.stats;
    local rate = (st.casts + st.fails) > 0 and math.floor(100 * st.casts / (st.casts + st.fails) + 0.5) or 0;
    local tiles = {
        { 'Set summons', tostring(st.runs) }, { 'Trusts called', tostring(st.casts) },
        { 'Success rate', (st.casts + st.fails) > 0 and (rate .. '%') or '-' }, { 'Failed casts', tostring(st.fails) },
    };
    local tw = math.floor((w - 16 - 3 * 10) / 4);
    for i, t in ipairs(tiles) do
        local tx = x + (i - 1) * (tw + 10);
        dl:AddRectFilledMultiColor({ tx, yy }, { tx + tw, yy + 50 }, rgba(36, 42, 86, 255), rgba(36, 42, 86, 255), rgba(16, 18, 40, 255), rgba(16, 18, 40, 255));
        dl:AddRect({ tx, yy }, { tx + tw, yy + 50 }, rgba(246, 222, 150, 90), 6, 0, 1);
        font_scale(1.4);
        dtext_c(dl, tx, yy + 6, tw, C.white, t[2]);
        font_scale(1.0);
        dtext_c(dl, tx, yy + 31, tw, C.faint, t[1]);
    end
    yy = yy + 62;

    dtext(dl, x, yy, C.gold, 'Most called');
    yy = yy + 22;
    local top = {};
    for name, s in pairs(st.trusts) do if (s.casts > 0) then top[#top + 1] = { name = name, n = s.casts }; end end
    table.sort(top, function (a, b) return a.n > b.n; end);
    local maxn = top[1] and top[1].n or 1;
    if (#top == 0) then
        dtext(dl, x, yy, C.faint, 'Nothing yet. Summon a set and your favourites show up here.');
        yy = yy + 20;
    end
    for i = 1, math.min(8, #top) do
        local t = top[i];
        local e = entry(t.name) or { name = t.name, role = 'other' };
        portrait(dl, e, x, yy, 24, {});
        dtext(dl, x + 32, yy + 4, C.white, fit(t.name, 130));
        bar(dl, x + 170, yy + 7, w - 250, 10, t.n / maxn, ROLE_INFO[e.role or 'other'].color);
        dtext(dl, x + w - 70, yy + 4, C.dim, tostring(t.n));
        yy = yy + 28;
    end
    imgui.SetCursorScreenPos({ x, yy });
    imgui.Dummy({ 1, 8 });
    end);
end

local function draw_settings(w)
    imgui.PushItemWidth(200);
    local mt = { cfg.max_trusts };
    if (imgui.SliderInt('Trust limit', mt, 3, 5)) then cfg.max_trusts = mt[1]; settings.save(); end
    if (imgui.IsItemHovered()) then imgui.SetTooltip('How many trusts you can have out at once (3 base, more with the key items).'); end
    local g = { cfg.gap };
    if (imgui.SliderFloat('Seconds between casts', g, 1.0, 8.0, '%.1f')) then cfg.gap = g[1]; settings.save(); end
    if (imgui.IsItemHovered()) then imgui.SetTooltip('Pause after each trust lands before casting the next. Raise it if casts get "unable to cast" errors.'); end
    imgui.PopItemWidth();
    local a = { cfg.announce };
    if (imgui.Checkbox('Chat messages while summoning', a)) then cfg.announce = a[1]; settings.save(); end
    local c = { cfg.compact_after };
    if (imgui.Checkbox('Switch to compact mode when a summon starts', c)) then cfg.compact_after = c[1]; settings.save(); end
    opt('Spacing');
    imgui.TextColored(v4(C.faint), ('Sets and history are saved in config\\addons\\%s\\sets.lua'):format(addon.name));
    if (imgui.Button('Reset summon history')) then
        if (ui.confirm_reset) then
            store.stats = { trusts = {}, sets = {}, runs = 0, casts = 0, fails = 0 };
            mark_dirty(); ui.confirm_reset = nil; toast('History cleared.');
        else
            ui.confirm_reset = true; toast('Click again to clear all history.');
        end
    end
end

local function draw_full()
    local set = active_set();
    ui.hover = nil;
    local dl = imgui.GetWindowDrawList();
    local x, y = v2(imgui.GetCursorScreenPos());
    local ww = v2(avail());

    -- Header
    local em = tex.get('emblem');
    if (em) then dl:AddImage(em, { x, y - 2 }, { x + 34, y + 32 }, { 0, 0 }, { 1, 1 }, rgba(255, 255, 255, 255)); end
    font_scale(1.45);
    dtext(dl, x + 42, y, C.gold, 'Trust Sets');
    font_scale(1.0);
    dtext(dl, x + 44, y + 20, C.faint, ('%d sets  -  %d of %d trusts learned'):format(#store.sets, catalog.owned, catalog.total));
    if (chip(dl, '##tocompact', 'Compact', x + ww - 90, y + 2, 86, 24, false)) then cfg.compact = true; settings.save(); end
    if (ui.toast and os.clock() - ui.toast.at < 4) then
        local tw = text_w(ui.toast.text);
        dtext(dl, x + ww - 104 - tw, y + 7, C.amber, ui.toast.text);
    end
    imgui.SetCursorScreenPos({ x, y + 40 });

    local _, avail_h = v2(avail());
    local left_w, right_w = 200, 280;
    local mid_w = ww - left_w - right_w - 16;

    child('##left', { left_w, avail_h }, true, function () draw_sets(left_w); end);
    imgui.SameLine();

    child('##mid', { mid_w, avail_h }, false, function ()
    -- set name
    if (ui.name_for ~= set) then ui.name_buf = { set.name }; ui.name_for = set; end
    imgui.PushItemWidth(240);
    if (imgui.InputText('##setname', ui.name_buf, 32)) then
        local n = (ui.name_buf[1] or ''):gsub('^%s+', ''):gsub('%s+$', '');
        if (n ~= '') then
            if (store.stats.sets[set.name] and not store.stats.sets[n]) then
                store.stats.sets[n] = store.stats.sets[set.name];
                store.stats.sets[set.name] = nil;
            end
            set.name = n; mark_dirty();
        end
    end
    imgui.PopItemWidth();
    imgui.SameLine();
    imgui.TextColored(v4(C.faint), ('%d / %d trusts   (right-click a slot to remove)'):format(#set.trusts, math.min(5, cfg.max_trusts)));
    opt('Spacing');
    draw_slots(set, mid_w - 8);
    draw_action_row(set, mid_w - 8);
    draw_comp_strip(set, mid_w - 8);

    -- tabs
    local tx, ty = v2(imgui.GetCursorScreenPos());
    local mdl = imgui.GetWindowDrawList();
    local tabs = { { 'browse', 'Browse trusts' }, { 'stats', 'Stats' }, { 'settings', 'Settings' } };
    local cx = tx;
    for _, t in ipairs(tabs) do
        local tw = text_w(t[2]) + 26;
        if (chip(mdl, '##tab' .. t[1], t[2], cx, ty, tw, 24, cfg.tab == t[1])) then cfg.tab = t[1]; settings.save(); end
        cx = cx + tw + 6;
    end
    mdl:AddLine({ tx, ty + 27 }, { tx + mid_w - 8, ty + 27 }, rgba(246, 222, 150, 70), 1);
    imgui.SetCursorScreenPos({ tx, ty + 34 });
    if (cfg.tab == 'stats') then
        draw_stats(set, mid_w - 8);
    elseif (cfg.tab == 'settings') then
        draw_settings(mid_w - 8);
    else
        draw_browse(set, mid_w - 8);
    end
    end);
    imgui.SameLine();

    child('##right', { right_w, avail_h }, true, function () draw_details(set, right_w); end);
end

---------------------------------------------------------------------------
-- Compact window
---------------------------------------------------------------------------
local function draw_compact()
    local set, idx = active_set();
    local dl = imgui.GetWindowDrawList();
    local x, y = v2(imgui.GetCursorScreenPos());
    local ps, gap = 40, 8;
    local w = math.max(5, #set.trusts) * (ps + gap) - gap;
    w = math.max(w, 250);

    -- Title row: < name >  [full]
    if (chip(dl, '##cprev', '<', x, y, 20, 20, false)) then cfg.active = idx > 1 and idx - 1 or #store.sets; settings.save(); end
    local name = fit(set.name, w - 100);
    dtext(dl, x + 28, y + 2, C.gold, name);
    if (chip(dl, '##cnext', '>', x + 34 + text_w(name), y, 20, 20, false)) then cfg.active = idx < #store.sets and idx + 1 or 1; settings.save(); end
    if (chip(dl, '##cfull', 'Full', x + w - 44, y, 44, 20, false)) then cfg.compact = false; settings.save(); end
    y = y + 28;

    for k = 1, math.max(#set.trusts, 1) do
        local n = set.trusts[k];
        local px = x + (k - 1) * (ps + gap);
        if (n) then
            local e = entry(n) or { name = n, role = 'other' };
            imgui.SetCursorScreenPos({ px, y });
            imgui.InvisibleButton('##cp' .. k, { ps, ps });
            if (imgui.IsItemHovered()) then
                local st = trust_status(e);
                imgui.SetTooltip(('%s  (%s %s)%s'):format(e.name, e.job or '?', ROLE_INFO[e.role or 'other'].label,
                    st == 'out' and '\nIn party. Right-click to release.' or ''));
            end
            if (opt('IsItemClicked', 1) and trust_status(e) == 'out') then send(('/refa "%s"'):format(e.name)); end
            portrait(dl, e, px, y, ps, { status = trust_status(e), dim = (e.id ~= nil and not e.owned), recast = (not eng.active) and recast_left(e) or 0 });
        else
            dtext(dl, px, y + 12, C.faint, 'Empty set. Open Full to add trusts.');
        end
    end
    y = y + ps + 8;

    if (eng.active) then
        local n = #eng.queue;
        local what = eng.cur and eng.phase == 'casting' and eng.cur.name or 'waiting';
        bar(dl, x, y, w, 6, n > 0 and math.max(0, eng.pos - 1) / n or 0, C.amber);
        dtext(dl, x, y + 10, C.white, fit(('%s  %d/%d'):format(what, math.min(eng.pos, n), n), w - 70));
        if (chip(dl, '##cstop', 'Stop', x + w - 60, y + 8, 60, 22, false, { 210, 90, 80 })) then stop(); end
        y = y + 34;
    else
        local queue = plan(set);
        local label = #queue > 0 and ('Summon (%d)'):format(#queue) or 'All out';
        if (big_button(dl, '##csum', label, x, y, w - 94, 28, { 70, 190, 120 }, { 20, 90, 54 }, #queue > 0)) then start(set); end
        if (big_button(dl, '##crel', 'Release', x + w - 88, y, 88, 28, { 90, 100, 170 }, { 34, 40, 90 }, party.trusts > 0)) then send('/refa all'); end
        y = y + 34;
    end
    imgui.SetCursorScreenPos({ x, y });
    imgui.Dummy({ w, 1 });
end

---------------------------------------------------------------------------
-- Phone: the Trusts view in XI on Anything's band (xi.panel), the band
-- between the game and the touch pad. The pad's Trusts button (R1's place)
-- turns it on and off: on, the whole band is this page whatever job you
-- are; off, the job's page comes back. The summon queue runs either way.
--   * the current set's portraits: a green ring when out, gold while being
--     called, dim not yet; the job under each. Tap one to call just it.
--   * Summon / Stop / Release / Save party.
--   * swipe across the band for the next or previous set (the dots).
-- The big window stays hidden on the phone (/trusts still opens it, to
-- build and edit sets).
---------------------------------------------------------------------------
local PHONE = xi ~= nil and xi.panel ~= nil and xi.panel.page ~= nil;
local PH = { shown = false, swiping = false };
if (PHONE) then ui.open[1] = false; end
-- XI on Anything's crystal & mythril look for the band (require('xi.crystal'): the app's pictures, the
-- pad's): a tile under each trust, the buttons as tiles, the page dots; the old look where it has none
local xtal;
if (PHONE) then
    local ok, m = pcall(require, 'xi.crystal');
    if (ok and m ~= nil and m.available()) then xtal = m; end
end

-- A band button: a crystal tile (state: ready gold, lit cyan, normal; dim when it can't), else the old one
-- (icon audit) a wide crystal button's picture at its left, the name(s) beside it, outlined as the
-- crystal tile draws them (crystal.tile itself stacks a picture over the name: right for square tiles)
local function crystal_wide_pic(xc, dl, icon, x, y, w, h, label, label2, dim)
    local _, fh = xc.text_size('Ag');
    local pad = math.floor(math.min(w, h) * 0.12);
    local isz = h - pad * 2;
    dl:AddImage(icon, { x + pad, y + pad }, { x + pad + isz, y + pad + isz }, { 0, 0 }, { 1, 1 }, dim and xc.rgba(150, 150, 170) or xc.WHITE);
    local tx = x + pad + isz + 5;
    local tw = x + w - pad - tx;
    local ty = y + math.floor((h - (label2 and 2 or 1) * fh) / 2);
    if (label ~= nil) then xc.text(dl, tx, ty, xc.fit(label, tw)); end
    if (label2 ~= nil) then xc.text(dl, tx, ty + fh, xc.fit(label2, tw), xc.FAINT); end
end
-- (icon audit) each button's generated picture (xi_icons_map x: Summon, Stop, Release, Save party)
local okXI, XI = pcall(require, 'xi_icons');
if (not okXI or type(XI) ~= 'table' or XI.label == nil) then XI = nil; end
local PH_PIC = { ['##phsum'] = 'Summon', ['##phstop'] = 'Stop', ['##phrel'] = 'Release', ['##phsave'] = 'Save party' };
local function ph_button(dl, id, label, x, y, w, h, top, bottom, enabled, state)
    if (xtal == nil) then return big_button(dl, id, label, x, y, w, h, top, bottom, enabled); end
    local icon = (XI ~= nil and PH_PIC[id] ~= nil) and XI.label(PH_PIC[id]) or nil;
    local wide = icon ~= nil and w > h * 1.6 and xtal.text_size ~= nil and xtal.fit ~= nil;
    local tapped = xtal.button(id, x, y, w, h, enabled == false and 'dim' or (state or 'normal'), wide and {} or { label = label, icon = icon });
    if (wide) then crystal_wide_pic(xtal, dl, icon, x, y, w, h, label, nil, enabled == false); end
    return tapped and enabled ~= false;
end

local function ph_badge(dl, x, y, w, text)
    local fs = imgui.GetFontSize();
    local tw = text_w(text) + 6;
    local bx = x + math.floor((w - tw) / 2);
    dl:AddRectFilled({ bx, y }, { bx + tw, y + fs + 1 }, rgba(11, 16, 40, 255), 4);
    dl:AddRect({ bx, y }, { bx + tw, y + fs + 1 }, rgba(124, 143, 204, 255), 4, 0, 1);
    dl:AddText({ bx + 3, y }, col(C.white), text);
end

local function phone_page(w, h)
    local set, idx = active_set();
    local dl = imgui.GetWindowDrawList();
    local x, y = v2(imgui.GetCursorScreenPos());
    local fs = imgui.GetFontSize();
    -- a swipe across the band changes set; it never counts as a tap
    -- the sets sit side by side: the finger drags the portraits, the next set's come in beside, and
    -- let go they slide home (PH.off eases to 0 each frame)
    local dx = 0;
    local held = imgui.IsMouseDown(0);
    if (held or imgui.IsMouseReleased(0)) then dx = v2(imgui.GetMouseDragDelta(0, 0)); end
    PH.swiping = math.abs(dx) > 22;
    local drag = PH.swiping and (dx - (dx > 0 and 22 or -22)) or 0;
    local span = w + 12;
    local nsets = #store.sets;
    if (nsets < 2) then
        PH.off = (held and PH.swiping) and drag * 0.25 or (PH.off or 0) * 0.72; -- one set: a little give, no more
    elseif (imgui.IsMouseReleased(0) and math.abs(dx) > 50) then
        cfg.active = ((idx - 1 + (dx < 0 and 1 or -1)) % nsets) + 1;
        settings.save();
        set, idx = active_set();
        PH.off = drag + (dx < 0 and span or -span);
    elseif ((held or imgui.IsMouseReleased(0)) and PH.swiping) then
        PH.off = drag;
    else
        PH.off = (PH.off or 0) * 0.72;
    end
    if (math.abs(PH.off) < 0.5 and not held) then PH.off = 0; end

    -- header: TRUSTS, the set, its dots, the queue's progress, how many are out
    local hx = x + text_w('TRUSTS') + 8;
    local name = fit(set.name, math.floor(w * 0.3));
    if (xtal ~= nil) then -- outlined, and the app's page dots
        xtal.text(dl, x, y, 'TRUSTS', xtal.CYAN);
        xtal.text(dl, hx, y, name, xtal.WHITE);
        hx = hx + text_w(name) + 8;
        local ds = math.max(7, math.floor(fs * 0.8));
        local dw = #store.sets * ds * 1.45;
        xtal.dots(dl, hx + dw / 2, y + fs / 2, #store.sets, idx, ds);
        hx = hx + dw;
    else
        dtext(dl, x, y, { 158, 230, 196 }, 'TRUSTS');
        dtext(dl, hx, y, C.white, name);
        hx = hx + text_w(name) + 8;
        for i = 1, #store.sets do
            local on = i == idx;
            dl:AddRectFilled({ hx, y + fs / 2 - 2 }, { hx + (on and 10 or 4), y + fs / 2 + 2 }, on and rgba(158, 230, 196, 255) or rgba(86, 102, 156, 255), 2);
            hx = hx + (on and 13 or 7);
        end
    end
    local right = ('%d out / %d max'):format(party.trusts, cfg.max_trusts);
    local rw = text_w(right);
    dtext(dl, x + w - rw, y, { 207, 224, 255 }, right);
    if (eng.active) then
        local n = #eng.queue;
        local bx, bw = hx + 6, x + w - rw - 8 - (hx + 6);
        if (bw > 20) then bar(dl, bx, y + math.floor(fs / 2) - 3, bw, 6, n > 0 and math.max(0, eng.pos - 1) / n or 0, C.amber); end
    end
    y = y + fs + 4;

    -- the portraits, five cells across
    local avail_h = h - (fs + 4) - 2;
    local bh = math.max(24, math.floor(avail_h * 0.27));
    local area = avail_h - bh - 6;
    local gap = 6;
    local cw = math.floor((w - gap * 4) / 5);
    local inset = xtal ~= nil and math.floor(cw * 0.1) or 0; -- inside the tile's silver frame
    local ps = math.max(20, math.min(area - fs - 6 - 2 * inset, cw - 6 - 2 * inset));
    local function cells(set, x, prefix)
    if (#set.trusts == 0) then
        dtext(dl, x + 4, y + math.floor(area / 2) - fs, C.dim, 'Empty set. /trusts opens the big window to add trusts.');
    end
    for k = 1, math.min(5, #set.trusts) do
        local n = set.trusts[k];
        local e = entry(n) or { name = n, role = 'other' };
        local cx = x + (k - 1) * (cw + gap);
        local px = cx + math.floor((cw - ps) / 2);
        local st = trust_status(e);
        local learned = e.id == nil or e.owned;
        imgui.SetCursorScreenPos({ cx, y });
        if (imgui.InvisibleButton(prefix .. k, { cw, area }) and not PH.swiping) then
            if (not eng.active and learned and st ~= 'out' and e.id ~= nil) then cast_one(e); end
        end
        if (xtal ~= nil) then -- out: lit; being called: ready (gold); not learned: dim
            xtal.frame(dl, cx, y, cw, area, (not learned) and 'dim' or (st == 'out' and 'lit') or (st == 'casting' and 'ready') or 'normal',
                imgui.IsItemActive());
        end
        local py = y + 2 + inset;
        portrait(dl, e, px, py, ps, { status = st, dim = (not learned) or (st ~= 'out' and st ~= 'casting'),
            recast = (not eng.active and st ~= 'out') and recast_left(e) or 0 });
        if (e.job ~= nil and e.job ~= '?') then ph_badge(dl, cx, py + ps - math.floor(fs * 0.6), cw, e.job); end
        local nm = fit(strip_variant(e.name), cw - 2 * inset);
        if (xtal ~= nil) then
            xtal.text(dl, cx + math.floor((cw - text_w(nm)) / 2), py + ps + 4, nm, learned and xtal.WHITE or xtal.FAINT);
        else
            dtext_c(dl, cx, y + ps + 6, cw, learned and C.white or C.faint, nm);
        end
    end
    end
    local off = math.floor(PH.off or 0);
    imgui.PushClipRect({ x - 2, y - 2 }, { x + w + 2, y + area + 2 }, true);
    cells(set, x + off, '##phtr');
    if (nsets > 1 and off < 0) then cells(store.sets[idx % nsets + 1], x + off + span, '##phtn'); end
    if (nsets > 1 and off > 0) then cells(store.sets[(idx - 2) % nsets + 1], x + off - span, '##phtp'); end
    imgui.PopClipRect();
    y = y + area + 6;

    -- the buttons: Summon, Stop, Release, Save party (widths as 1.4 : 1 : 1 : 1.1)
    local unit = (w - 3 * 5) / 4.5;
    local bx = x;
    local function nextw(f) local bw = math.floor(unit * f); local r = bx; bx = bx + bw + 5; return r, bw; end
    local sx, sw = nextw(1.4);
    if (eng.active) then
        local n = #eng.queue;
        local what = eng.cur and eng.phase == 'casting' and strip_variant(eng.cur.name) or 'Next';
        ph_button(dl, '##phsum', fit(('%s %d/%d'):format(what, math.min(eng.pos, n), n), sw - 8), sx, y, sw, bh, { 150, 104, 40 }, { 66, 40, 12 }, true, 'ready');
    else
        local queue = plan(set);
        local label = #queue > 0 and ('Summon %d'):format(#queue) or 'All out';
        if (ph_button(dl, '##phsum', label, sx, y, sw, bh, { 44, 106, 76 }, { 22, 58, 41 }, #queue > 0, 'ready') and not PH.swiping) then start(set); end
    end
    local tx, tw = nextw(1.0);
    if (ph_button(dl, '##phstop', 'Stop', tx, y, tw, bh, { 120, 60, 56 }, { 60, 24, 22 }, eng.active, 'lit') and not PH.swiping) then stop(); end
    tx, tw = nextw(1.0);
    if (ph_button(dl, '##phrel', 'Release', tx, y, tw, bh, { 52, 68, 122 }, { 24, 33, 74 }, party.trusts > 0) and not PH.swiping) then send('/refa all'); end
    tx, tw = nextw(1.1);
    if (ph_button(dl, '##phsave', 'Save party', tx, y, tw, bh, { 52, 68, 122 }, { 24, 33, 74 }, party.trusts > 0) and not PH.swiping) then send('/trusts save'); end
    y = y + bh;
    imgui.SetCursorScreenPos({ x, y });
    imgui.Dummy({ w, 1 });
end

-- (fullui round 8) Full UI's iOS look (xi.ui.fullui_ios): the same page as phone_page - its swipes, taps, sets and
-- labels - drawn as iOS draws: a grouped dark card, round portraits (a thin green ring when out), the system
-- font, capsule buttons and plain page dots. Off (or an older host): phone_page, as before.
local function ios_on()
    local f = xi and xi.ui and xi.ui.fullui_ios;
    if (f == nil) then return false; end
    local ok, on = pcall(f);
    return ok and on == true;
end
local IOSC = { card = { 28, 28, 30 }, fill = { 58, 58, 60 }, label = { 255, 255, 255 }, label2 = { 235, 235, 245 }, label3 = { 150, 150, 158 },
    blue = { 10, 132, 255 }, green = { 48, 209, 88 }, orange = { 255, 159, 10 }, red = { 255, 69, 58 } };
local function ifont(wt)
    if (not (xi and xi.panel and xi.panel.font)) then return nil; end
    local ok, f = pcall(xi.panel.font, wt);
    return ok and f or nil;
end
local function itw(f, size, str)
    if (f == nil or f.CalcTextSizeA == nil) then return text_w(str); end
    -- (round 9) the font's measure: an ImVec2 (a userdata on the phone, a table elsewhere) or two numbers
    local ok, a = pcall(f.CalcTextSizeA, f, size, 1e9, 0, str);
    if (not ok) then return 0; end
    if (type(a) == 'number') then return a; end
    if (type(a) == 'table' or type(a) == 'userdata') then return tonumber(a.x or a[1]) or 0; end
    return 0;
end
local function itext(dl, f, size, x, y, c, str, a)
    local cc = rgba(c[1], c[2], c[3], a or 255);
    if (f ~= nil) then dl:AddText(f, size, { math.floor(x + 0.5), math.floor(y + 0.5) }, cc, str);
    else dl:AddText({ math.floor(x + 0.5), math.floor(y + 0.5) }, cc, str); end
end
local function ifit(f, size, str, room)
    if (itw(f, size, str) <= room) then return str; end
    while (#str > 1 and itw(f, size, str .. '.') > room) do str = str:sub(1, -2); end
    return str .. '.';
end
-- a round portrait (the picture clipped to a circle where the host can), its state as iOS marks it
local function ios_portrait(dl, e, x, y, size, o)
    local r = size / 2;
    local cx, cy = x + r, y + r;
    local ref = (e and e.icon) and tex.get('portraits\\' .. e.icon) or nil;
    if (ref == nil and e ~= nil) then ref = tex.get('portraits\\_role_' .. (e.role or 'other')); end
    dl:AddCircleFilled({ cx, cy }, r, col(IOSC.fill), 40);
    if (ref ~= nil) then
        local ok = pcall(function () dl:AddImageRounded(ref, { x, y }, { x + size, y + size }, { 0, 0 }, { 1, 1 }, rgba(255, 255, 255, 255), r); end);
        if (not ok) then dl:AddImage(ref, { x, y }, { x + size, y + size }, { 0, 0 }, { 1, 1 }, rgba(255, 255, 255, 255)); end
    end
    if (ref == nil or (e and not e.icon)) then
        local f = ifont('semibold');
        local s = e and initials(e.name) or '?';
        itext(dl, f, 15, cx - itw(f, 15, s) / 2, cy - 8, IOSC.label, s);
    end
    if (o.dim) then dl:AddCircleFilled({ cx, cy }, r, rgba(0, 0, 0, 140), 40); end
    if (o.recast and o.recast > 0) then
        dl:AddCircleFilled({ cx, cy }, r, rgba(0, 0, 0, 160), 40);
        local f = ifont('semibold');
        local s = fmt_secs(o.recast);
        itext(dl, f, 15, cx - itw(f, 15, s) / 2, cy - 8, IOSC.label, s);
    end
    local st = o.status;
    if (st == 'out') then dl:AddCircle({ cx, cy }, r + 2, col(IOSC.green), 48, 2);
    elseif (st == 'casting') then dl:AddCircle({ cx, cy }, r + 2, col(IOSC.orange, math.floor(150 + 105 * (0.5 + 0.5 * math.sin(os.clock() * 7)))), 48, 2);
    elseif (st == 'queued') then dl:AddCircle({ cx, cy }, r + 2, col(IOSC.label3, 200), 48, 1.5);
    elseif (st == 'fail') then dl:AddCircle({ cx, cy }, r + 2, col(IOSC.red), 48, 2); end
end
-- a capsule button: filled in its colour (grey when it can't), the label semibold and centred
local function ios_button(dl, id, label, x, y, w, h, c, enabled, short)
    imgui.SetCursorScreenPos({ x, y });
    local clicked = imgui.InvisibleButton(id, { w, h });
    local down = imgui.IsItemActive();
    local on = enabled ~= false;
    local fc = on and c or IOSC.fill;
    dl:AddRectFilled({ x, y }, { x + w, y + h }, col(fc, on and (down and 170 or 255) or 140), h / 2);
    local f = ifont('semibold');
    local size = math.min(17, math.floor(h * 0.42));
    if (short ~= nil and itw(f, size, label) > w - 12) then label = short; end   -- too wide: its short name (Rel., Save)
    local s = ifit(f, size, label, w - 12);
    itext(dl, f, size, x + (w - itw(f, size, s)) / 2, y + (h - size) / 2 - 1, on and IOSC.label or IOSC.label3, s);
    return clicked and on;
end

local function phone_page_ios(w, h)
    local set, idx = active_set();
    local dl = imgui.GetWindowDrawList();
    local x, y = v2(imgui.GetCursorScreenPos());
    -- the swipe, as phone_page's
    local dx = 0;
    local held = imgui.IsMouseDown(0);
    if (held or imgui.IsMouseReleased(0)) then dx = v2(imgui.GetMouseDragDelta(0, 0)); end
    PH.swiping = math.abs(dx) > 22;
    local drag = PH.swiping and (dx - (dx > 0 and 22 or -22)) or 0;
    local span = w + 12;
    local nsets = #store.sets;
    if (nsets < 2) then
        PH.off = (held and PH.swiping) and drag * 0.25 or (PH.off or 0) * 0.72;
    elseif (imgui.IsMouseReleased(0) and math.abs(dx) > 50) then
        cfg.active = ((idx - 1 + (dx < 0 and 1 or -1)) % nsets) + 1;
        settings.save();
        set, idx = active_set();
        PH.off = drag + (dx < 0 and span or -span);
    elseif ((held or imgui.IsMouseReleased(0)) and PH.swiping) then
        PH.off = drag;
    else
        PH.off = (PH.off or 0) * 0.72;
    end
    if (math.abs(PH.off) < 0.5 and not held) then PH.off = 0; end

    local fs_, fr = ifont('semibold'), ifont('regular');
    -- the grouped card
    dl:AddRectFilled({ x - 4, y - 4 }, { x + w + 4, y + h + 2 }, col(IOSC.card, 245), 14);
    -- header: Trusts, the set's name, its dots; how many are out at the right
    local hh = 22;
    itext(dl, fs_, 17, x + 6, y, IOSC.label, 'Trusts');
    local hx = x + 6 + itw(fs_, 17, 'Trusts') + 8;
    local name = ifit(fr, 15, set.name or '', math.floor(w * 0.3));
    itext(dl, fr, 15, hx, y + 2, IOSC.label2, name);
    hx = hx + itw(fr, 15, name) + 10;
    if (nsets > 1) then
        for i = 1, nsets do
            dl:AddCircleFilled({ hx + 3, y + hh / 2 }, 3, col(IOSC.label, i == idx and 235 or 75), 12);
            hx = hx + 10;
        end
    end
    local right = ('%d out / %d max'):format(party.trusts, cfg.max_trusts);
    local rw = itw(fr, 13, right);
    itext(dl, fr, 13, x + w - 6 - rw, y + 3, IOSC.label3, right);
    if (eng.active) then
        local n = #eng.queue;
        local bx, bw = hx + 6, x + w - 6 - rw - 8 - (hx + 6);
        if (bw > 20) then
            dl:AddRectFilled({ bx, y + hh / 2 - 2 }, { bx + bw, y + hh / 2 + 2 }, col(IOSC.fill), 2);
            local fr_ = n > 0 and math.max(0, eng.pos - 1) / n or 0;
            if (fr_ > 0) then dl:AddRectFilled({ bx, y + hh / 2 - 2 }, { bx + math.max(4, bw * fr_), y + hh / 2 + 2 }, col(IOSC.blue), 2); end
        end
    end
    y = y + hh + 4;

    -- the portraits, five across; the name under each, the job under it
    local avail_h = h - hh - 4 - 2;
    local bh = math.max(30, math.min(44, math.floor(avail_h * 0.27)));
    local area = avail_h - bh - 8;
    local gap = 6;
    local cw = math.floor((w - gap * 4) / 5);
    local ps = math.max(20, math.min(area - 36, cw - 10));
    local function cells(set, x, prefix)
        if (#set.trusts == 0) then
            itext(dl, fr, 13, x + 6, y + math.floor(area / 2) - 8, IOSC.label3, 'Empty set. /trusts opens the big window to add trusts.');
        end
        for k = 1, math.min(5, #set.trusts) do
            local n = set.trusts[k];
            local e = entry(n) or { name = n, role = 'other' };
            local cx = x + (k - 1) * (cw + gap);
            local px = cx + math.floor((cw - ps) / 2);
            local st = trust_status(e);
            local learned = e.id == nil or e.owned;
            imgui.SetCursorScreenPos({ cx, y });
            if (imgui.InvisibleButton(prefix .. k, { cw, area }) and not PH.swiping) then
                if (not eng.active and learned and st ~= 'out' and e.id ~= nil) then cast_one(e); end
            end
            local py = y + 3;
            ios_portrait(dl, e, px, py, ps, { status = st, dim = (not learned) or (st ~= 'out' and st ~= 'casting'),
                recast = (not eng.active and st ~= 'out') and recast_left(e) or 0 });
            local nm = ifit(fr, 13, strip_variant(e.name), cw - 2);
            itext(dl, fr, 13, cx + (cw - itw(fr, 13, nm)) / 2, py + ps + 5, learned and IOSC.label or IOSC.label3, nm);
            if (e.job ~= nil and e.job ~= '?') then
                itext(dl, fr, 11, cx + (cw - itw(fr, 11, e.job)) / 2, py + ps + 20, IOSC.label3, e.job);
            end
        end
    end
    local off = math.floor(PH.off or 0);
    imgui.PushClipRect({ x - 2, y - 2 }, { x + w + 2, y + area + 2 }, true);
    cells(set, x + off, '##phtr');
    if (nsets > 1 and off < 0) then cells(store.sets[idx % nsets + 1], x + off + span, '##phtn'); end
    if (nsets > 1 and off > 0) then cells(store.sets[(idx - 2) % nsets + 1], x + off - span, '##phtp'); end
    imgui.PopClipRect();
    y = y + area + 8;

    -- the buttons: Summon, Stop, Release, Save party (as phone_page's: widths 1.4 : 1 : 1 : 1.1), capsules
    local unit = (w - 3 * 6) / 4.5;
    local bx = x;
    local function nextw(f) local bw = math.floor(unit * f); local r = bx; bx = bx + bw + 6; return r, bw; end
    local sx, sw = nextw(1.4);
    if (eng.active) then
        local n = #eng.queue;
        local what = eng.cur and eng.phase == 'casting' and strip_variant(eng.cur.name) or 'Next';
        ios_button(dl, '##phsum', ('%s %d/%d'):format(what, math.min(eng.pos, n), n), sx, y, sw, bh, IOSC.orange, true);
    else
        local queue = plan(set);
        local label = #queue > 0 and ('Summon %d'):format(#queue) or 'All out';
        if (ios_button(dl, '##phsum', label, sx, y, sw, bh, IOSC.blue, #queue > 0) and not PH.swiping) then start(set); end
    end
    local tx, tw = nextw(1.0);
    if (ios_button(dl, '##phstop', 'Stop', tx, y, tw, bh, IOSC.red, eng.active) and not PH.swiping) then stop(); end
    tx, tw = nextw(1.0);
    if (ios_button(dl, '##phrel', 'Release', tx, y, tw, bh, IOSC.fill, party.trusts > 0, 'Rel.') and not PH.swiping) then send('/refa all'); end
    tx, tw = nextw(1.1);
    if (ios_button(dl, '##phsave', 'Save party', tx, y, tw, bh, IOSC.fill, party.trusts > 0, 'Save') and not PH.swiping) then send('/trusts save'); end
    y = y + bh;
    imgui.SetCursorScreenPos({ x, y });
    imgui.Dummy({ w, 1 });
end

local function phone_draw(w, h)
    font_scale(0.62);
    if (not catalog.built) then
        imgui.TextDisabled('Trusts: waiting for the game.');
        return;
    end
    local ios = ios_on() and not PH.ios_broken;
    local x0, y0 = v2(imgui.GetCursorScreenPos());
    local ok, err = pcall(ios and phone_page_ios or phone_page, w, h);   -- (fullui round 8: the iOS look when it is on)
    if (not ok and ios) then
        -- (round 9) fail safe: log once, then the classic page for the rest of the session
        PH.ios_broken = true;
        local msg = 'trustsets: the iOS page failed, using the classic page: ' .. tostring(err);
        if (xi.log) then pcall(xi.log, msg); end
        print('[trustsets] ' .. msg);
        if (type(x0) == 'number') then pcall(imgui.SetCursorScreenPos, { x0, y0 }); end
        ok, err = pcall(phone_page, w, h);
    end
    if (not ok) then imgui.TextColored({ 1, 0.5, 0.4, 1 }, 'trustsets: ' .. tostring(err)); end
end

-- The page while you are in the game (any job): XI on Anything's Trusts button shows it
local function phone_sync()
    if (not PHONE) then return; end
    local inside = AshitaCore:GetMemoryManager():GetParty():GetMemberServerId(0) ~= 0;
    if (inside and not PH.shown) then
        PH.shown = xi.panel.page('Trusts', phone_draw, 1) and true or false;
    elseif (not inside and PH.shown) then
        xi.panel.remove('Trusts');
        PH.shown = false;
    end
end

---------------------------------------------------------------------------
-- Style
---------------------------------------------------------------------------
local STYLE_COLORS = {
    { ImGuiCol_WindowBg,         { 0.05, 0.06, 0.11, 0.95 } },
    { ImGuiCol_ChildBg,          { 0.07, 0.08, 0.15, 0.55 } },
    { ImGuiCol_PopupBg,          { 0.06, 0.07, 0.13, 0.97 } },
    { ImGuiCol_Border,           { 0.60, 0.50, 0.28, 0.45 } },
    { ImGuiCol_TitleBg,          { 0.08, 0.09, 0.18, 1.00 } },
    { ImGuiCol_TitleBgActive,    { 0.12, 0.13, 0.28, 1.00 } },
    { ImGuiCol_TitleBgCollapsed, { 0.08, 0.09, 0.18, 0.80 } },
    { ImGuiCol_FrameBg,          { 0.10, 0.12, 0.24, 1.00 } },
    { ImGuiCol_FrameBgHovered,   { 0.16, 0.19, 0.36, 1.00 } },
    { ImGuiCol_FrameBgActive,    { 0.20, 0.24, 0.44, 1.00 } },
    { ImGuiCol_Button,           { 0.16, 0.20, 0.40, 1.00 } },
    { ImGuiCol_ButtonHovered,    { 0.24, 0.30, 0.58, 1.00 } },
    { ImGuiCol_ButtonActive,     { 0.32, 0.38, 0.70, 1.00 } },
    { ImGuiCol_CheckMark,        { 0.96, 0.87, 0.59, 1.00 } },
    { ImGuiCol_SliderGrab,       { 0.86, 0.72, 0.40, 1.00 } },
    { ImGuiCol_SliderGrabActive, { 0.96, 0.87, 0.59, 1.00 } },
    { ImGuiCol_ScrollbarBg,      { 0.04, 0.05, 0.10, 0.60 } },
    { ImGuiCol_ScrollbarGrab,    { 0.26, 0.30, 0.52, 1.00 } },
    { ImGuiCol_Text,             { 0.92, 0.93, 0.98, 1.00 } },
};

local function push_style()
    for _, c in ipairs(STYLE_COLORS) do imgui.PushStyleColor(c[1], c[2]); end
    imgui.PushStyleVar(ImGuiStyleVar_WindowRounding, 8);
    imgui.PushStyleVar(ImGuiStyleVar_ChildRounding, 6);
    imgui.PushStyleVar(ImGuiStyleVar_FrameRounding, 5);
end

local function pop_style()
    imgui.PopStyleVar(3);
    imgui.PopStyleColor(#STYLE_COLORS);
end

---------------------------------------------------------------------------
-- Events
---------------------------------------------------------------------------
ashita.events.register('load', 'trustsets_load', function ()
    store = load_store();
    local ok, err = pcall(build_catalog);
    if (not ok) then warn('Could not read the spell table: ' .. tostring(err)); end
    msg('Loaded. /trusts opens the window, /trusts help lists commands.');
end);

ashita.events.register('unload', 'trustsets_unload', function ()
    save_store();
    settings.save();
    tex.cache = {};
end);

ashita.events.register('packet_in', 'trustsets_packet_in', function (e)
    if (e.id == 0x028) then
        pcall(on_action, e);
    elseif (e.id == 0x00A) then
        stop('zoned');
        party.at = -10;
    end
end);

local HELP = '/trusts  toggle | compact | summon [set] | stop | release | set <name> | save <name> | pick <trust> | list | retry';

ashita.events.register('command', 'trustsets_command', function (e)
    local args = e.command:args();
    if (#args == 0) then return; end
    local c = args[1]:lower();
    if (c ~= '/trusts' and c ~= '/tsets' and c ~= '/trustsets') then return; end
    e.blocked = true;
    local sub = args[2] and args[2]:lower() or '';
    local rest = table.concat(args, ' ', 3);

    if (sub == '') then
        ui.open[1] = not ui.open[1];
    elseif (sub == 'compact' or sub == 'mini') then
        ui.open[1] = true;
        cfg.compact = not cfg.compact; settings.save();
    elseif (sub == 'full') then
        ui.open[1] = true;
        cfg.compact = false; settings.save();
    elseif (sub == 'summon' or sub == 'go' or sub == 'call') then
        local s = active_set();
        if (rest ~= '') then
            local i, found = find_set(rest);
            if (not i) then warn('No set named ' .. rest); return; end
            cfg.active = i; settings.save(); s = found;
        end
        start(s);
    elseif (sub == 'stop' or sub == 'cancel') then
        if (eng.active) then stop(); else msg('Not summoning.'); end
    elseif (sub == 'release' or sub == 'refa') then
        send('/refa all');
    elseif (sub == 'set' or sub == 'use') then
        local i, s = find_set(rest);
        if (i) then cfg.active = i; settings.save(); msg('Current set: ' .. s.name); else warn('No set named ' .. rest); end
    elseif (sub == 'list') then
        for i, s in ipairs(store.sets) do
            msg(('%s%d. %s: %s'):format(i == cfg.active and '*' or ' ', i, s.name, table.concat(s.trusts, ', ')));
        end
    elseif (sub == 'save') then
        -- (r17r1) each member by the spell that called it (member_trust), never by its first letters: before, the
        -- first trust in A-Z order whose name began like the member's was saved ("D. Shantotto" for Shantotto II)
        local p = scan_party();
        refresh_owned(os.clock(), true);
        local found, ask = {}, nil;
        for i, n in ipairs(p.names) do
            local en, cands = member_trust(p.sids[i], n);
            if (en) then found[#found + 1] = en.name;
            elseif (cands and #cands > 1) then
                local fr = {}; for _, c in ipairs(cands) do fr[#fr + 1] = c.name; end
                ask = ask or {}; ask[#ask + 1] = { from = fr };
            end
        end
        if (#found == 0 and ask == nil) then warn('No trusts in your party to save.'); return; end
        local name = rest ~= '' and rest or new_set_name('Party');
        local i, existing = find_set(name);
        if (i and existing.name:lower() == name:lower()) then
            existing.trusts = found; existing.ask = ask; cfg.active = i;
        else
            store.sets[#store.sets + 1] = { name = name, trusts = found, ask = ask };
            cfg.active = #store.sets;
        end
        mark_dirty(); settings.save();
        msg(('Saved %s: %s'):format(name, table.concat(found, ', ')));
        for _, a in ipairs(ask or {}) do warn(('Which one? %s  (/trusts pick <name>)'):format(table.concat(a.from, ' / '))); end
    elseif (sub == 'pick') then   -- (r17r1) the current set's open choice: the trust named exactly
        local pick = rest:lower();
        local done = false;
        local order = { cfg.active };   -- (the current set's first, then any set with that choice open)
        for k = 1, #store.sets do if (k ~= cfg.active) then order[#order + 1] = k; end end
        for _, si in ipairs(order) do
        local s0 = store.sets[si];
        if (done) then break; end
        for k, a in ipairs((s0 and s0.ask) or {}) do
            for _, n in ipairs(a.from) do
                if (n:lower() == pick and not done) then
                    if (#s0.trusts < 5 and in_set(s0, n) == nil) then s0.trusts[#s0.trusts + 1] = n; end
                    table.remove(s0.ask, k); if (#s0.ask == 0) then s0.ask = nil; end
                    done = true; mark_dirty(); msg(('%s: %s added'):format(s0.name, n));
                end
            end
            if (done) then break; end
        end
        end
        if (not done) then warn('No open choice for ' .. rest); end
    elseif (sub == 'retry') then
        ui.error = nil; msg('Drawing re-enabled.');
    elseif (sub == 'rebuild') then
        build_catalog(); msg(('Catalog rebuilt: %d trusts.'):format(#catalog.list));
    else
        msg(HELP);
    end
end);

ashita.events.register('d3d_present', 'trustsets_present', function ()
    local now = os.clock();
    pcall(phone_sync);
    if (dirty_at ~= nil and now - dirty_at > 1.5) then save_store(); end
    if (not catalog.built) then pcall(build_catalog); end
    refresh_owned(now);
    scan_party(now);
    local ok, err = pcall(engine_tick, now);
    if (not ok) then warn('Summon error: ' .. tostring(err)); eng.active = false; end

    if (not ui.open[1]) then
        if (cfg.visible) then cfg.visible = false; settings.save(); end
        return;
    end
    if (not cfg.visible) then cfg.visible = true; settings.save(); end
    if (ui.error ~= nil) then return; end

    push_style();
    if (cfg.compact) then
        imgui.SetNextWindowPos({ 900, 140 }, ImGuiCond_FirstUseEver);
        imgui.PushStyleVar(ImGuiStyleVar_WindowPadding, { 10, 9 });
        local flags = bit.bor(ImGuiWindowFlags_NoTitleBar, ImGuiWindowFlags_AlwaysAutoResize, ImGuiWindowFlags_NoScrollbar,
            ImGuiWindowFlags_NoCollapse, ImGuiWindowFlags_NoFocusOnAppearing, ImGuiWindowFlags_NoNav);
        if (imgui.Begin('Trust Sets##compact', ui.open, flags)) then
            local ok2, err2 = pcall(draw_compact);
            if (not ok2) then ui.error = tostring(err2); warn('Draw error, window disabled: ' .. ui.error); warn('/trusts retry to try again.'); end
        end
        imgui.End();
        imgui.PopStyleVar(1);
    else
        opt('SetNextWindowSize', { 1060, 680 }, ImGuiCond_FirstUseEver);
        imgui.SetNextWindowPos({ 300, 120 }, ImGuiCond_FirstUseEver);
        imgui.PushStyleVar(ImGuiStyleVar_WindowPadding, { 12, 10 });
        if (imgui.Begin('Trust Sets##full', ui.open, ImGuiWindowFlags_NoCollapse)) then
            local ok2, err2 = pcall(draw_full);
            if (not ok2) then ui.error = tostring(err2); warn('Draw error, window disabled: ' .. ui.error); warn('/trusts retry to try again.'); end
        end
        imgui.End();
        imgui.PopStyleVar(1);
    end
    pop_style();
end);
