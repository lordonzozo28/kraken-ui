-- Gear Builder: a hand-written Rinna profile -> builder\<JOB>.rules.lua, by its spec (tools/gearbuilder/hand/<JOB>.lua).
--   build/luajit tools/gearbuilder/import_hand.lua <profiles dir (read only)> <JOB> <out file>
-- The profile is loaded as LuAshitacast loads it. Its sets come from the live profile (profile.Sets, nested tables
-- such as WSByName or JA flattened to "WS Savage Blade", "JA Warcry"); the spec writes the handlers' if / elseif
-- chains as rules, the way import_blm.lua did for BLM, and names what equiv_job.lua drives.
package.path = 'tools/gearbuilder/?.lua;' .. package.path;
local M = require('mock');
local S = require('serial');
local dir, JOB, out = arg[1], arg[2], arg[3];
M.install();
M.player.MainJob = JOB;
local P = assert(M.real_loadfile(dir .. '/' .. JOB .. '.lua'))();
local SPEC = dofile('tools/gearbuilder/hand/' .. JOB .. '.lua');

local function find_up(fn, want, depth, seen)
    depth, seen = depth or 0, seen or {};
    if (depth > 4 or type(fn) ~= 'function' or seen[fn]) then return nil; end
    seen[fn] = true;
    for i = 1, 160 do
        local n, v = debug.getupvalue(fn, i);
        if (n == nil) then break; end
        if (n == want) then return v; end
        if (type(v) == 'function') then local r = find_up(v, want, depth + 1, seen); if (r) then return r; end end
    end
    return nil;
end
local HANDLERS = { 'HandleCommand', 'HandleDefault', 'HandlePrecast', 'HandleMidcast', 'HandleWeaponskill', 'HandleAbility', 'OnLoad', 'OnUnload' };
local function up(name)
    for _, h in ipairs(HANDLERS) do local v = find_up(P[h], name); if (v ~= nil) then return v; end end
    return nil;
end

local SLOT = { Main = 1, Sub = 1, Range = 1, Ammo = 1, Head = 1, Neck = 1, Ear1 = 1, Ear2 = 1, Body = 1, Hands = 1,
    Ring1 = 1, Ring2 = 1, Back = 1, Waist = 1, Legs = 1, Feet = 1 };
local function has_slots(n) if (type(n) ~= 'table') then return false; end for k in pairs(n) do if (SLOT[k]) then return true; end end return false; end
local sets, name_of = {}, {};
local function tags_for(name)
    local t, l = {}, name:lower();
    local function add(x) t[#t + 1] = x; end
    if (l:find('idle')) then add('idle'); end
    if (l:find('engaged')) then add('engaged'); end
    if (l:find('^ws') or l:find('weapon skill')) then add('ws'); end
    if (l:find('precast')) then add('precast'); end
    if (l:find('^ja ')) then add('ja'); end
    if (l:find('kraken')) then add('accuracy'); end
    if (l:find('overlay')) then add('overlay'); end
    if (l:find('^stance')) then add('weapons'); end
    return t;
end
local function add_set(name, items, tags)
    local it = {};
    for k, v in pairs(items) do if (SLOT[k]) then it[k] = v; end end
    sets[name] = { tags = tags or tags_for(name), items = it };
    if (name_of[items] == nil) then name_of[items] = name; end
    return name;
end
local names = {};
for k in pairs(P.Sets) do names[#names + 1] = k; end
table.sort(names);
-- top-level sets first, so a table the profile reuses (PUP's JA Repair = PetTank) keeps its own name
for _, k in ipairs(names) do if (has_slots(P.Sets[k])) then add_set(k, P.Sets[k]); end end
for _, k in ipairs(names) do
    local v = P.Sets[k];
    if (has_slots(v)) then -- (done above)
    elseif (type(v) == 'table') then
        local prefix = (SPEC.prefix and SPEC.prefix[k]) or k:gsub('ByName$', ''):gsub('Overlay$', '');
        local ks = {};
        for c in pairs(v) do ks[#ks + 1] = c; end
        table.sort(ks);
        for _, c in ipairs(ks) do if (has_slots(v[c])) then add_set(prefix .. ' ' .. c, v[c]); end end
    end
end
local ctx = {
    P = P, Sets = P.Sets, up = up, sets = sets,
    set = add_set,
    eq = function (...)
        local t = {};
        for _, x in ipairs({ ... }) do
            local nm = (type(x) == 'string') and x or name_of[x];
            assert(nm and sets[nm], JOB .. ': a set the spec names is not in the profile');
            t[#t + 1] = nm;
        end
        return t;
    end,
    -- stances as a Weapons mode: a "keep" value first (the profile never forces weapons by itself)
    stances = function (tbl, alias, label)
        local vals = { { key = 'keep', label = 'Keep what you hold' } };
        local ks = {};
        for k in pairs(tbl) do ks[#ks + 1] = k; end
        table.sort(ks);
        for _, k in ipairs(ks) do vals[#vals + 1] = { key = k, label = k, set = add_set('Stance ' .. k, tbl[k], { 'weapons' }) }; end
        return { key = 'Stance', label = label or 'Weapons', default = 'keep', alias = alias, values = vals };
    end,
};
local data = SPEC.build(ctx);
data.format, data.job, data.char = 1, JOB, 'Rinna_100001';
data.source = 'imported from ' .. JOB .. '.lua (read only) by tools/gearbuilder/import_hand.lua';
data.sets = sets;
for i, r in ipairs(data.rules) do r.id = ('r%02d'):format(i); end
local fh = assert(io.open(out, 'w'));
fh:write(S.dump(data), '\n');
fh:close();
local ns = 0; for _ in pairs(sets) do ns = ns + 1; end
io.stdout:write(('%s: %d sets, %d rules in %d groups, %d toggles, %d modes -> %s\n'):format(JOB, ns, #data.rules, #(data.groups or {}), #(data.toggles or {}), #(data.modes or {}), out));
