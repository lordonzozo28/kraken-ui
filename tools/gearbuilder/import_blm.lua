-- Gear Builder study: BLM.lua -> builder\BLM.rules.lua (the worked import).
--   build/luajit tools/gearbuilder/import_blm.lua <profiles dir (read only)> <out file>
-- The sets and the stances are read from the profile as LuAshitacast loads it (nothing is parsed by hand);
-- the rules are the profile's handlers written out as WHEN / MATCH / CONDITIONS / THEN rows, in its order.
package.path = 'tools/gearbuilder/?.lua;' .. package.path;
local M = require('mock');
local S = require('serial');
local dir, out = arg[1], arg[2];
M.install();
M.player.MainJob = 'BLM';
local f = assert(M.real_loadfile(dir .. '/BLM.lua'));
local P = f();

-- the stances (a local of the profile, reached the way a debugger would)
local Stances, Alias;
local function find_up(fn, want, depth)
    depth = depth or 0;
    if (depth > 4 or type(fn) ~= 'function') then return nil; end
    for i = 1, 80 do
        local n, v = debug.getupvalue(fn, i);
        if (n == nil) then break; end
        if (n == want) then return v; end
        if (type(v) == 'function') then local r = find_up(v, want, depth + 1); if (r) then return r; end end
    end
    return nil;
end
Stances = find_up(P.HandleCommand, 'Stances');
Alias = find_up(P.HandleCommand, 'StanceAlias');
assert(Stances, 'no Stances in BLM.lua');

-- sets: every profile set, tagged by what it is for
local TAGS = {
    Idle = { 'idle', 'defense' }, RefreshIdle = { 'idle', 'refresh', 'overlay' }, DT = { 'defense', 'overlay' },
    Engaged = { 'engaged', 'tp' }, EngagedKraken = { 'engaged', 'accuracy', 'overlay' }, EngagedDW = { 'engaged', 'overlay' },
    Manafont = { 'ja' }, ManaWall = { 'ja', 'overlay' }, ElementalSeal = { 'ja' },
    Precast = { 'precast', 'fast cast' }, PrecastStun = { 'precast', 'overlay' }, PrecastImpact = { 'precast', 'overlay' },
    WS = { 'ws' }, MagicWS = { 'ws', 'magic', 'overlay' }, BlackHalo = { 'ws' }, Myrkr = { 'ws', 'mp' },
    Nuke = { 'nuke', 'elemental' }, Burst = { 'nuke', 'burst', 'overlay' }, BurstRelic = { 'nuke', 'burst', 'overlay' },
    Occult = { 'nuke', 'tp', 'overlay' }, Spaekona = { 'nuke', 'mp', 'overlay' }, Obi = { 'waist', 'overlay' },
    Orpheus = { 'waist', 'overlay' }, Impact = { 'nuke' }, ImpactBurst = { 'nuke', 'burst', 'overlay' },
    Dark = { 'dark' }, Aspir = { 'dark', 'mp', 'overlay' }, Enfeebling = { 'enfeebling' }, Stun = { 'dark', 'overlay' },
    Cure = { 'healing' }, Enhancing = { 'enhancing' }, Utsusemi = { 'ninjutsu', 'overlay' },
};
local sets = {};
for name, s in pairs(P.Sets) do
    if (type(s) == 'table') then sets[name] = { tags = TAGS[name] or {}, items = s }; end
end
-- the stances' weapons as sets of their own (a mode value points at one)
local values = {};
for _, s in ipairs(Stances) do
    local key = 'W_' .. s.Key;
    sets[key] = { tags = { 'weapons' }, items = s.Set };
    local tags = {};
    if (s.Key == 'auto') then tags[#tags + 1] = 'auto'; end
    if (s.Melee) then tags[#tags + 1] = 'melee'; end
    if (s.DW) then tags[#tags + 1] = 'dw'; end
    if (s.KeepWeapons) then tags[#tags + 1] = 'keep'; end
    values[#values + 1] = { key = s.Key, label = s.Label, set = key, tags = tags,
        needs = s.DW and { k = 'subjob', any = { 'NIN', 'DNC' } } or nil, needs_text = s.DW and 'Dual Wield (/NIN or /DNC)' or nil,
        fallback = s.DW and 'kraken' or nil };
end
-- the cast-only weapons (CastingWeapons: the staff with Khonsu)
sets.W_cast_hverg = { tags = { 'weapons', 'cast' }, items = { Main = 'Hvergelmir', Sub = 'Khonsu' } };
sets.W_cast_laev = { tags = { 'weapons', 'cast' }, items = { Main = 'Laevateinn', Sub = 'Khonsu' } };

local ELEM = { k = 'all', c = { { k = 'skill', is = 'Elemental Magic' }, { k = 'not', c = { k = 'name', is = 'Impact' } } } };
local MB, OCC = { k = 'toggle', key = 'MagicBurst' }, { k = 'toggle', key = 'Occult' };
-- BorrowsStaff: a club stance that lends the staff to elemental casts (Occult keeps the club unless bursting)
local BORROW = { k = 'any', c = {
    { k = 'mode', key = 'Stance', is = 'auto' },
    { k = 'all', c = { { k = 'mode_tag', key = 'Stance', tag = 'melee' }, { k = 'not', c = { k = 'mode_tag', key = 'Stance', tag = 'keep' } },
        { k = 'skill', is = 'Elemental Magic' }, { k = 'any', c = { MB, { k = 'not', c = OCC } } } } },
} };
local MW = { k = 'buff', name = 'Mana Wall' };
local DEFAULT = { 'idle', 'resting' };

local rules = {
    -- idle / engaged
    { label = 'Idle', when = DEFAULT, equip = { 'Idle' } },
    { label = 'Refresh under 51% MP', when = DEFAULT, cond = { { k = 'mpp', op = '<', v = 51 } }, equip = { 'RefreshIdle' } },
    { label = 'Engaged', when = { 'engaged' }, equip = { 'Engaged' } },
    { label = 'Kraken accuracy', when = { 'engaged' }, cond = { { k = 'any', c = { { k = 'mode_tag', key = 'Stance', tag = 'melee' }, { k = 'worn', slot = 'either', item = 'Kraken Club' } } } }, equip = { 'EngagedKraken' } },
    { label = 'Dual Wield ear', when = { 'engaged' }, cond = { { k = 'subjob', any = { 'NIN', 'DNC' } }, { k = 'any', c = { { k = 'worn', slot = 'Sub', item = 'Kraken Club' }, { k = 'mode_tag', key = 'Stance', tag = 'dw' } } } }, equip = { 'EngagedDW' } },
    { label = 'DT', when = { 'idle', 'resting', 'engaged' }, cond = { { k = 'toggle', key = 'DT' } }, equip = { 'DT' } },
    -- job abilities
    { label = 'Manafont', group = 'ja', when = { 'ability' }, match = { { k = 'name', is = 'Manafont' } }, equip = { 'Manafont' } },
    { label = 'Mana Wall', group = 'ja', when = { 'ability' }, match = { { k = 'name', is = 'Mana Wall' } }, equip = { 'ManaWall' } },
    { label = 'Elemental Seal', group = 'ja', when = { 'ability' }, match = { { k = 'name', is = 'Elemental Seal' } }, equip = { 'ElementalSeal' } },
    -- precast
    { label = 'Fast Cast', when = { 'precast' }, equip = { 'Precast' } },
    { label = 'Impact: Twilight Cloak', group = 'precast_extra', when = { 'precast' }, match = { { k = 'name', is = 'Impact' } }, equip = { 'PrecastImpact' } },
    { label = 'Stun', group = 'precast_extra', when = { 'precast' }, match = { { k = 'name', is = 'Stun' } }, equip = { 'PrecastStun' } },
    { label = 'Hvergelmir for the cast', when = { 'precast' }, cond = { BORROW }, weapons = 'W_cast_hverg', borrow = true },
    -- midcast: one row per kind of spell, the first that matches (the profile's if / elseif)
    { label = 'Stun', group = 'midcast', when = { 'midcast' }, match = { { k = 'name', is = 'Stun' } }, equip = { 'Enfeebling', 'Stun' } },
    { label = 'Impact', group = 'midcast', when = { 'midcast' }, match = { { k = 'name', is = 'Impact' } }, equip = { 'Impact' }, note = 'Twilight Cloak' },
    { label = 'Utsusemi', group = 'midcast', when = { 'midcast' }, match = { { k = 'family', is = 'Utsusemi' } }, equip = { 'Precast', 'Utsusemi' } },
    { label = 'Ninjutsu', group = 'midcast', when = { 'midcast' }, match = { { k = 'skill', is = 'Ninjutsu' } }, equip = { 'Precast' } },
    { label = 'Aspir', group = 'midcast', when = { 'midcast' }, match = { { k = 'family', is = 'Aspir' } }, equip = { 'Dark', 'Aspir' } },
    { label = 'Dark magic', group = 'midcast', when = { 'midcast' }, match = { { k = 'skill', is = 'Dark Magic' } }, equip = { 'Dark' } },
    { label = 'Cures', group = 'midcast', when = { 'midcast' }, match = { { k = 'skill', is = 'Healing Magic' } }, equip = { 'Cure' } },
    { label = 'Enhancing', group = 'midcast', when = { 'midcast' }, match = { { k = 'skill', is = 'Enhancing Magic' } }, equip = { 'Enhancing' } },
    { label = 'Enfeebling', group = 'midcast', when = { 'midcast' }, match = { { k = 'skill', is = 'Enfeebling Magic' } }, equip = { 'Enfeebling' } },
    { label = 'Nuke', group = 'midcast', when = { 'midcast' }, match = { { k = 'skill', is = 'Elemental Magic' } }, equip = { 'Nuke' } },
    -- the nuke's layers
    { label = 'Laevateinn for the cast', when = { 'midcast' }, match = { { k = 'skill', is = 'Elemental Magic' } }, cond = { BORROW }, weapons = 'W_cast_laev', borrow = true },
    { label = 'Burst (relic 5/5)', group = 'burst', when = { 'midcast' }, match = { ELEM }, cond = { MB, { k = 'toggle', key = 'RelicMB' } }, equip = { 'BurstRelic' }, note = 'BURST (relic 5/5)' },
    { label = 'Burst', group = 'burst', when = { 'midcast' }, match = { ELEM }, cond = { MB }, equip = { 'Burst' }, note = 'BURST' },
    { label = 'Occult Acumen', group = 'burst', when = { 'midcast' }, match = { ELEM }, cond = { OCC }, equip = { 'Occult' }, note = 'Occult' },
    { label = 'Spaekona', when = { 'midcast' }, match = { ELEM }, cond = { { k = 'toggle', key = 'Spaekona' }, { k = 'not', c = { k = 'all', c = { MB, { k = 'toggle', key = 'RelicMB' } } } } }, equip = { 'Spaekona' }, note = 'Spaekona' },
    { label = 'Obi: day and weather', group = 'waist', when = { 'midcast' }, match = { ELEM }, cond = { { k = 'obi', is = 'both' } }, equip = { 'Obi' }, note = 'obi x2' },
    { label = 'Orpheus within 3', group = 'waist', when = { 'midcast' }, match = { ELEM }, cond = { { k = 'dist', op = '<=', v = 3 } }, equip = { 'Orpheus' }, note = 'Orpheus' },
    { label = 'Obi: day or weather', group = 'waist', when = { 'midcast' }, match = { ELEM }, cond = { { k = 'obi', is = 'either' } }, equip = { 'Obi' }, note = 'obi' },
    { label = 'Impact burst', when = { 'midcast' }, match = { { k = 'name', is = 'Impact' } }, cond = { MB }, equip = { 'ImpactBurst' }, note = 'BURST' },
    -- weapon skills
    { label = 'Myrkr', group = 'ws', when = { 'weaponskill' }, match = { { k = 'name', is = 'Myrkr' } }, equip = { 'Myrkr' } },
    { label = 'Black Halo', group = 'ws', when = { 'weaponskill' }, match = { { k = 'name', is = 'Black Halo' } }, equip = { 'BlackHalo' } },
    { label = 'Weapon skill', group = 'ws', when = { 'weaponskill' }, equip = { 'WS' } },
    { label = 'Magic weapon skill', when = { 'weaponskill' }, match = { { k = 'name', any = { 'Vidohunir', 'Cataclysm' } } }, equip = { 'MagicWS' } },
    -- last everywhere: Mana Wall's boots for as long as the buff is up
    { label = 'Mana Wall feet', when = { 'idle', 'resting', 'engaged', 'precast', 'midcast', 'weaponskill' }, cond = { MW }, equip = { 'ManaWall' }, note = 'Mana Wall feet' },
};
for i, r in ipairs(rules) do r.id = ('r%02d'):format(i); end

local data = {
    format = 1, job = 'BLM', char = 'Rinna_100001',
    source = 'imported from BLM.lua (read only) by tools/gearbuilder/import_blm.lua',
    settings = { FastCast = 80, AllowAddSet = true },
    toggles = {
        { key = 'MagicBurst', label = 'Magic Burst', cmd = { 'mb', 'burst' }, set_cmd = { bursting = true, notbursting = false }, default = false },
        { key = 'Occult', label = 'Occult Acumen', cmd = { 'occult' }, default = false },
        { key = 'Spaekona', label = 'Spaekona', cmd = { 'spaekona' }, default = false },
        { key = 'RelicMB', label = 'Relic burst', cmd = { 'relicmb', 'relic' }, default = false },
        { key = 'DT', label = 'Damage taken', cmd = { 'dt' }, default = false },
        { key = 'Notify', label = 'Cast notes', cmd = { 'notify' }, default = true },
    },
    modes = { { key = 'Stance', label = 'Weapons', cmd = { 'weapon', 'weapons', 'stance' }, alias = Alias, default = 'auto', values = values } },
    groups = {
        { key = 'ja', label = 'Job abilities', pick = 'first' },
        { key = 'precast_extra', label = 'Precast extras', pick = 'first' },
        { key = 'midcast', label = 'Midcast by spell', pick = 'first' },
        { key = 'burst', label = 'Burst / Occult', pick = 'first' },
        { key = 'waist', label = 'Waist', pick = 'first' },
        { key = 'ws', label = 'Weapon skills', pick = 'first' },
    },
    sets = sets,
    rules = rules,
};
local fh = assert(io.open(out, 'w'));
fh:write('-- Gear Builder rules: BLM (Rinna). Data only: no code runs from this file.\n');
fh:write(S.dump(data), '\n');
fh:close();
local ns = 0; for _ in pairs(sets) do ns = ns + 1; end
io.stdout:write(('BLM: %d sets (%d stances), %d rules, %d toggles -> %s\n'):format(ns, #values, #rules, #data.toggles, out));
