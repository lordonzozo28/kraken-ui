-- Gear Builder: a Mote-generated Rinna profile (DRK GEO PLD SAM SCH) -> builder\<JOB>.rules.lua.
--   build/luajit tools/gearbuilder/import_mote.lua <profiles dir (read only)> <JOB> <out file>
-- The profile is loaded as LuAshitacast loads it; its set tree (G), Cfg and SpellMaps are read from the live
-- profile. Its runtime picks sets the GearSwap/Mote way (the spell's name, then its spell map, then its skill,
-- then the base set, with mode children), and that is written out as first-match groups, one row per child the
-- profile really has, most specific first. Nothing here is guessed per spell: equiv_mote.lua checks the result.
package.path = 'tools/gearbuilder/?.lua;' .. package.path;
local M = require('mock');
local S = require('serial');
local dir, JOB, out = arg[1], arg[2], arg[3];
M.install();
M.player.MainJob = JOB;
local src = assert(io.open(dir .. '/' .. JOB .. '.lua')):read('*a');
assert(src:find('Mote-style runtime', 1, true), JOB .. '.lua is not a Mote-generated profile');
local P = assert(M.real_loadfile(dir .. '/' .. JOB .. '.lua'))();

local function find_up(fn, want, depth, seen)
    depth, seen = depth or 0, seen or {};
    if (depth > 4 or type(fn) ~= 'function' or seen[fn]) then return nil; end
    seen[fn] = true;
    for i = 1, 120 do
        local n, v = debug.getupvalue(fn, i);
        if (n == nil) then break; end
        if (n == want) then return v; end
        if (type(v) == 'function') then local r = find_up(v, want, depth + 1, seen); if (r) then return r; end end
    end
    return nil;
end
local function up(name) return find_up(P.HandleMidcast, name) or find_up(P.HandleDefault, name) or find_up(P.HandleCommand, name); end
local G = P.Sets;
local Cfg = assert(up('Cfg'), 'no Cfg');
local SpellMaps = assert(up('SpellMaps'), 'no SpellMaps');
local KEEP = src:find('local KeepWeapons = false', 1, true) ~= nil;            -- GEO: casts keep the weapons while engaged
local DUAL_SUB = src:find("canDual = player.SubJob == 'NIN' or player.SubJob == 'DNC'", 1, true) ~= nil;   -- GEO
local IDLE_PET = src:find("if pet and pet.Name then Equip(Child(G.idle, 'Pet')) end", 1, true) ~= nil;      -- GEO
assert(Cfg.PetMap == nil and Cfg.Avatars == nil and Cfg.HasteGroups == nil and Cfg.SpellMap == nil,
    JOB .. ': pets, haste groups or a custom spell map need a hand row (not one of the five table jobs)');

local SLOT = { Main = 1, Sub = 1, Range = 1, Ammo = 1, Head = 1, Neck = 1, Ear1 = 1, Ear2 = 1, Body = 1, Hands = 1,
    Ring1 = 1, Ring2 = 1, Back = 1, Waist = 1, Legs = 1, Feet = 1 };
local function has_slots(n) if (type(n) ~= 'table') then return false; end for k in pairs(n) do if (SLOT[k]) then return true; end end return false; end
local function child(n, k) if (type(n) == 'table' and k ~= nil and type(n[k]) == 'table') then return n[k]; end return nil; end
local function keys(n)
    local t = {};
    for k, v in pairs(n or {}) do if (type(k) == 'string' and not SLOT[k] and type(v) == 'table') then t[#t + 1] = k; end end
    table.sort(t);
    return t;
end

---------------------------------------------------------------------------- sets: every node with gear, named by its path
local sets, name_of = {}, {};
local ROOT = { precast = 'Precast', midcast = '', idle = 'Idle', engaged = 'Engaged' };
local SUB = { FC = '', WS = 'WS', JA = '', Waltz = 'Waltz', Step = 'Step', RA = 'Preshot' };
local function tags_for(path)
    local t, r = {}, path[1];
    local add = function (x) for _, y in ipairs(t) do if (y == x) then return; end end t[#t + 1] = x; end
    if (r == 'precast') then
        local s = path[2];
        if (s == 'WS') then add('ws'); elseif (s == 'JA' or s == 'Waltz' or s == 'Step') then add('ja');
        elseif (s == 'RA') then add('ranged'); else add('precast'); add('fast cast'); end
    elseif (r == 'midcast') then add('midcast'); if (path[2] == 'RA') then add('ranged'); end
    elseif (r == 'idle') then add('idle'); elseif (r == 'engaged') then add('engaged');
    else add(r:lower()); end
    for i = 2, #path do
        local p = path[i];
        if (p == 'MagicBurst') then add('burst'); add('overlay'); end
        if (p == 'Kraken') then add('accuracy'); end
        if (p == 'DT' or p == 'PDT' or p == 'MDT') then add('defense'); end
    end
    return t;
end
local function walk(n, path)
    if (has_slots(n)) then
        local parts = {};
        local r = ROOT[path[1]];
        if (r == nil) then r = path[1]:gsub('_(%a)', function (c) return ' ' .. c:upper(); end):gsub('^%a', string.upper); end
        if (r ~= '') then parts[#parts + 1] = r; end
        for i = 2, #path do
            local p = path[i];
            if (i == 2 and path[1] == 'precast' and SUB[p] ~= nil) then
                if (SUB[p] ~= '') then parts[#parts + 1] = SUB[p]; end
            elseif (i == 2 and path[1] == 'midcast' and p == 'RA') then parts[#parts + 1] = 'Ranged';
            else parts[#parts + 1] = p; end
        end
        local name = table.concat(parts, ' ');
        if (name == '') then name = 'Midcast'; end
        if (sets[name]) then name = table.concat(path, '.'); end
        local items = {};
        for k, v in pairs(n) do if (SLOT[k]) then items[k] = v; end end
        sets[name] = { tags = tags_for(path), items = items };
        name_of[n] = name;
    end
    for _, k in ipairs(keys(n)) do local p = {}; for i, x in ipairs(path) do p[i] = x; end p[#p + 1] = k; walk(n[k], p); end
end
for _, k in ipairs(keys(G)) do walk(G[k], { k }); end
local function eq(n) local s = n and name_of[n]; return s and { s } or {}; end

---------------------------------------------------------------------------- the spell map as conditions
local map_names = {};
for name, map in pairs(SpellMaps) do map_names[map] = map_names[map] or {}; table.insert(map_names[map], name); end
for _, l in pairs(map_names) do table.sort(l); end
local PREFIX_MAP = { Utsusemi = 1, Absorb = 1, Drain = 1, Aspir = 1, Regen = 1, Helix = 1 };   -- the runtime's own overrides (engine families)
local function map_cond(k)
    local c = {};
    if (map_names[k]) then c[#c + 1] = { k = 'name', any = map_names[k] }; end
    if (PREFIX_MAP[k]) then c[#c + 1] = { k = 'family', is = k }; end
    if (#c == 0) then return nil; end
    return (#c == 1) and c[1] or { k = 'any', c = c };
end
local SKILLS = { ['Elemental Magic'] = 1, ['Dark Magic'] = 1, ['Enhancing Magic'] = 1, ['Enfeebling Magic'] = 1, ['Healing Magic'] = 1,
    ['Divine Magic'] = 1, Ninjutsu = 1, Singing = 1, ['Summoning Magic'] = 1, ['Blue Magic'] = 1, Geomancy = 1, Handbell = 1,
    ['Wind Instrument'] = 1, ['String Instrument'] = 1 };
-- a picking node's children as (match, child) in the order the runtime's Pick tries them: name, map, skill
local function tiers(base, skip)
    local out = {};
    local ks = {};
    for _, k in ipairs(keys(base)) do if (not (skip and skip[k])) then ks[#ks + 1] = k; end end
    -- a key that is also a spell map takes its own name into the map's row (one row: "Cure" by name or by map), unless
    -- a spell of that name maps to another key here (then the runtime's order needs both rows, as it reads them)
    local function conflict(k) local m = SpellMaps[k]; return m ~= nil and m ~= k and base[m] ~= nil; end
    for _, k in ipairs(ks) do
        if (map_cond(k) == nil or conflict(k)) then out[#out + 1] = { label = k, match = { { k = 'name', is = k } }, node = base[k] }; end
    end
    for _, k in ipairs(ks) do
        local c = map_cond(k);
        if (c) then
            if (not conflict(k)) then c = { k = 'any', c = { { k = 'name', is = k }, c } }; end
            out[#out + 1] = { label = k, match = { c }, node = base[k] };
        end
    end
    for _, k in ipairs(ks) do if (SKILLS[k]) then out[#out + 1] = { label = k, match = { { k = 'skill', is = k } }, node = base[k] }; end end
    return out;
end

---------------------------------------------------------------------------- toggles, modes, stances
local toggles, modes = {}, {};
local tnames = {};
for k in pairs(Cfg.Toggles or {}) do tnames[#tnames + 1] = k; end
table.sort(tnames);
local TLABEL = { MagicBurst = 'Magic Burst', FreeNuke = 'Free nuke', OccultAcumen = 'Occult Acumen' };
for _, k in ipairs(tnames) do toggles[#toggles + 1] = { key = k, label = TLABEL[k] or k, default = Cfg.Toggles[k] == true }; end
local mnames = {};
for k in pairs(Cfg.Modes or {}) do mnames[#mnames + 1] = k; end
table.sort(mnames);
local mode_list = {};
for _, k in ipairs(mnames) do
    local vals = {};
    for _, v in ipairs(Cfg.Modes[k]) do vals[#vals + 1] = { key = v, label = v }; end
    modes[#modes + 1] = { key = k, label = k, default = Cfg.Modes[k][1], values = vals };
    mode_list[k] = Cfg.Modes[k];
end
if (Cfg.Stances) then
    local vals = { { key = 'keep', label = 'Keep what you hold' } };
    local sk = {};
    for k in pairs(Cfg.Stances) do sk[#sk + 1] = k; end
    table.sort(sk);
    for _, k in ipairs(sk) do
        local nm = 'Stance ' .. k;
        sets[nm] = { tags = { 'weapons' }, items = Cfg.Stances[k] };
        vals[#vals + 1] = { key = k, label = k, set = nm };
    end
    modes[#modes + 1] = { key = 'Stance', label = 'Weapons', default = 'keep', values = vals };
end
local function mode_is(k, v) return { k = 'mode', key = k, is = v }; end
local function toggle_on(k) return { k = 'toggle', key = k }; end

---------------------------------------------------------------------------- rules
local rules, groups = {}, {};
local function group(key, label, pick) groups[#groups + 1] = { key = key, label = label, pick = pick }; return key; end
local function add(r) rules[#rules + 1] = r; end
local function cat(a, b) local t = {}; for _, x in ipairs(a or {}) do t[#t + 1] = x; end for _, x in ipairs(b or {}) do t[#t + 1] = x; end return t; end

-- default: engaged, or idle (also while engaged with Offense None, or with no engaged sets)
local off_none = false;
for _, v in ipairs(mode_list.Offense or {}) do if (v == 'None') then off_none = true; end end
local idle_when, idle_cond = { 'idle', 'resting' }, nil;
if (G.engaged == nil) then idle_when = { 'idle', 'resting', 'engaged' };
elseif (off_none) then
    idle_when = { 'idle', 'resting', 'engaged' };
    idle_cond = { { k = 'any', c = { { k = 'not', c = { k = 'status', is = 'Engaged' } }, mode_is('Offense', 'None') } } };
end
local gi = group('idle', 'Idle', 'first');
for _, v in ipairs(mode_list.Idle or {}) do
    if (v ~= 'Normal' and child(G.idle, v)) then add({ label = 'Idle: ' .. v, group = gi, when = idle_when, cond = cat(idle_cond, { mode_is('Idle', v) }), equip = eq(child(G.idle, v)) }); end
end
if (G.idle) then add({ label = 'Idle', group = gi, when = idle_when, cond = idle_cond, equip = eq(G.idle) }); end
if (IDLE_PET and child(G.idle, 'Pet')) then add({ label = 'A pet out', when = idle_when, cond = cat(idle_cond, { { k = 'pet' } }), equip = eq(child(G.idle, 'Pet')) }); end
if (Cfg.LatentRefresh and G.latent_refresh) then
    add({ label = 'Refresh under 51% MP', when = idle_when, cond = cat(idle_cond, { { k = 'mpp', op = '<', v = 51 } }), equip = eq(G.latent_refresh) });
end
if (G.engaged) then
    local ge = group('engaged', 'Engaged', 'first');
    local base_c = off_none and { { k = 'not', c = mode_is('Offense', 'None') } } or nil;
    local KR = { k = 'worn', slot = 'Sub', item = 'Kraken Club' };
    for _, v in ipairs(mode_list.Offense or {}) do
        local n = child(G.engaged, v);
        if (v ~= 'None' and n) then
            local c = cat(base_c, { mode_is('Offense', v) });
            if (DUAL_SUB and v == 'Dual') then c[#c + 1] = { k = 'subjob', any = { 'NIN', 'DNC' } }; end
            if (child(n, 'Kraken')) then add({ label = 'Engaged: ' .. v .. ', Kraken Club', group = ge, when = { 'engaged' }, cond = cat(c, { KR }), equip = eq(child(n, 'Kraken')) }); end
            add({ label = 'Engaged: ' .. v, group = ge, when = { 'engaged' }, cond = c, equip = eq(n) });
        end
    end
    if (child(G.engaged, 'Kraken')) then add({ label = 'Engaged: Kraken Club', group = ge, when = { 'engaged' }, cond = cat(base_c, { KR }), equip = eq(child(G.engaged, 'Kraken')) }); end
    add({ label = 'Engaged', group = ge, when = { 'engaged' }, cond = base_c, equip = eq(G.engaged) });
end

-- abilities: by name, then a Waltz, then a Step
local ja = child(G.precast, 'JA');
local waltz, step = child(G.precast, 'Waltz'), child(G.precast, 'Step');
if (ja or waltz or step) then
    local gj = group('ja', 'Job abilities', 'first');
    for _, k in ipairs(keys(ja)) do add({ label = k, group = gj, when = { 'ability' }, match = { { k = 'name', is = k } }, equip = eq(ja[k]) }); end
    if (waltz) then
        for _, k in ipairs(keys(waltz)) do add({ label = k, group = gj, when = { 'ability' }, match = { { k = 'name_has', is = 'Waltz' }, { k = 'name', is = k } }, equip = eq(waltz[k]) }); end
        add({ label = 'Waltz', group = gj, when = { 'ability' }, match = { { k = 'name_has', is = 'Waltz' } }, equip = eq(waltz) });
    end
    if (step) then add({ label = 'Step', group = gj, when = { 'ability' }, match = { { k = 'name_has', is = 'Step' } }, equip = eq(step) }); end
end

-- precast: the FC tree, picked
local fc = child(G.precast, 'FC');
if (fc) then
    local gp = group('precast', 'Precast', 'first');
    for _, t in ipairs(tiers(fc)) do add({ label = t.label, group = gp, when = { 'precast' }, match = t.match, equip = eq(t.node) }); end
    add({ label = 'Fast cast', group = gp, when = { 'precast' }, equip = eq(fc) });
end

-- midcast: picked, mode children, the burst child; then the nuke's layers
local MC = G.midcast;
local STRUCT = { Pet = 1, FastRecast = 1, OccultAcumen = 1, RA = 1, MagicBurst = 1 };
local function eff(n) if (not has_slots(n) and has_slots(MC)) then return MC; end return n; end
local REGEN = map_cond('Regen');
local gm = group('midcast', 'Midcast', 'first');
local function midcast_rows(label, match, n)
    n = eff(n);
    if (n == nil) then return; end
    -- (conds, node, label) most specific first: Regen mode child, then Casting mode child of that
    local variants = {};
    local rv = {};
    if (mode_list.Regen) then for _, v in ipairs(mode_list.Regen) do if (child(n, v)) then rv[#rv + 1] = v; end end end
    local cv = {};
    local function casting_for(node) local t = {}; for _, v in ipairs(mode_list.Casting or {}) do if (v ~= 'Normal' and child(node, v)) then t[#t + 1] = v; end end return t; end
    for _, r in ipairs(rv) do
        local nr = child(n, r);
        for _, c in ipairs(casting_for(nr)) do variants[#variants + 1] = { { REGEN, mode_is('Regen', r), mode_is('Casting', c) }, child(nr, c), r .. ', ' .. c }; end
        variants[#variants + 1] = { { REGEN, mode_is('Regen', r) }, nr, r };
    end
    for _, c in ipairs(casting_for(n)) do variants[#variants + 1] = { { mode_is('Casting', c) }, child(n, c), c }; end
    variants[#variants + 1] = { {}, n, nil };
    for _, v in ipairs(variants) do
        local node, lb = v[2], label .. (v[3] and (': ' .. v[3]) or '');
        if (toggle_on and (Cfg.Toggles or {}).MagicBurst ~= nil and child(node, 'MagicBurst')) then
            add({ label = lb .. ', burst', group = gm, when = { 'midcast' }, match = match,
                cond = cat(v[1], { { k = 'skill', is = 'Elemental Magic' }, toggle_on('MagicBurst') }), equip = cat(eq(node), eq(child(node, 'MagicBurst'))) });
        end
        add({ label = lb, group = gm, when = { 'midcast' }, match = match, cond = (#v[1] > 0) and v[1] or nil, equip = eq(node) });
    end
end
if (MC) then
    for _, t in ipairs(tiers(MC, STRUCT)) do midcast_rows(t.label, t.match, t.node); end
    midcast_rows('Fast recast', nil, child(MC, 'FastRecast'));
end
local EM = { k = 'skill', is = 'Elemental Magic' };
if ((Cfg.Toggles or {}).FreeNuke ~= nil and child(G.nuking, 'FreeNuke')) then
    add({ label = 'Free nuke', when = { 'midcast' }, match = { EM }, cond = { toggle_on('FreeNuke') }, equip = eq(child(G.nuking, 'FreeNuke')) });
end
if ((Cfg.Toggles or {}).OccultAcumen ~= nil and child(MC, 'OccultAcumen')) then
    add({ label = 'Occult Acumen', when = { 'midcast' }, match = { EM }, cond = { toggle_on('OccultAcumen') }, equip = eq(child(MC, 'OccultAcumen')) });
end
if (G.obi) then add({ label = 'Obi: day or weather', when = { 'midcast' }, match = { EM }, cond = { { k = 'obi', is = 'either' } }, equip = eq(G.obi) }); end
if (Cfg.PostMidcast) then
    -- (SCH) dark helixes and Kaustra: the dark affinity pieces last
    assert(JOB == 'SCH', JOB .. ': a PostMidcast needs a hand row');
    add({ label = 'Dark affinity', when = { 'midcast' }, match = { { k = 'any', c = {
        { k = 'all', c = { { k = 'family', is = 'Helix' }, { k = 'any', c = { { k = 'element', is = 'Dark' }, { k = 'name_has', is = 'octohelix' } } } } },
        { k = 'name', is = 'Kaustra' } } } }, equip = eq(G.magic_affinity_dark) });
end

-- weapon skills, ranged
local ws = child(G.precast, 'WS');
if (ws) then
    local gw = group('ws', 'Weapon skills', 'first');
    for _, k in ipairs(keys(ws)) do add({ label = k, group = gw, when = { 'weaponskill' }, match = { { k = 'name', is = k } }, equip = eq(ws[k]) }); end
    add({ label = 'Weapon skill', group = gw, when = { 'weaponskill' }, equip = eq(ws) });
end
if (child(G.precast, 'RA')) then add({ label = 'Ranged: before', when = { 'preshot' }, equip = eq(child(G.precast, 'RA')) }); end
if (child(MC, 'RA')) then add({ label = 'Ranged: the shot', when = { 'midshot' }, equip = eq(child(MC, 'RA')) }); end

for _, r in ipairs(rules) do if (r.equip and #r.equip == 0) then r.equip = nil; end end
-- a group's last row that puts nothing on blocks nothing after it: dropped
for i = #rules, 1, -1 do
    local r = rules[i];
    if (r.equip == nil and r.group == nil) then table.remove(rules, i);
    elseif (r.equip == nil and r.group) then
        local last = true;
        for j = i + 1, #rules do if (rules[j].group == r.group) then last = false; end end
        if (last) then table.remove(rules, i); end
    end
end
for i, r in ipairs(rules) do r.id = ('r%02d'):format(i); end
-- groups no rule uses are dropped
local used = {};
for _, r in ipairs(rules) do if (r.group) then used[r.group] = true; end end
local g2 = {};
for _, g in ipairs(groups) do if (used[g.key]) then g2[#g2 + 1] = g; end end

local data = {
    format = 1, job = JOB, char = 'Rinna_100001',
    source = 'imported from ' .. JOB .. '.lua (read only) by tools/gearbuilder/import_mote.lua',
    settings = { AllowAddSet = false },
    options = KEEP and { keep_weapons_engaged = true } or nil,
    toggles = toggles, modes = modes, groups = g2, sets = sets, rules = rules,
};
local fh = assert(io.open(out, 'w'));
fh:write('-- Gear Builder rules for ', JOB, ': ', data.source, '.\n');
fh:write(S.dump(data), '\n');
fh:close();
local ns = 0; for _ in pairs(sets) do ns = ns + 1; end
io.stdout:write(('%s: %d sets, %d rules in %d groups, %d toggles, %d modes -> %s\n'):format(JOB, ns, #rules, #g2, #toggles, #modes, out));
