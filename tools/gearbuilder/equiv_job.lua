-- Gear Builder: does the generic profile + an imported rules file wear what the job's own profile wears?
--   build/luajit tools/gearbuilder/equiv_job.lua <profiles dir (read only)> <JOB> <rules file>
-- Both profiles are loaded fresh for every scenario and driven through the same commands (every mode value, every
-- toggle combination, every stance), idle / resting / engaged, the spells the profile has sets for plus a broad
-- list (each as precast, midcast and the default after, idle and engaged), every ability and weapon skill it names,
-- ranged; what is worn (every slot, augments included) is compared after every step. Then the five fallbacks.
package.path = 'tools/gearbuilder/?.lua;' .. package.path;
local M = require('mock');
local dir, JOB, rules = arg[1], arg[2], arg[3];
M.install();
M.player.MainJob = JOB;
local CD = 'C:\\A\\config\\addons\\luashitacast\\Rinna_100001\\';
local tmp = os.tmpname();
local function write_switch(text) local f = io.open(tmp, 'w'); f:write(text); f:close(); end
M.files[CD .. JOB .. '.lua'] = dir .. '/' .. JOB .. '.lua';
M.files[CD .. 'builder\\switch.lua'] = tmp;
M.files[CD .. 'builder\\' .. JOB .. '.rules.lua'] = rules;
local GBP = 'tools/gearbuilder/GearBuilder.lua';
local pet = nil;
gData.GetPet = function () return pet; end

local function load(which)
    local f = assert(M.real_loadfile(which == 'old' and (dir .. '/' .. JOB .. '.lua') or GBP));
    local P = f();
    gProfile = P;
    if (P.OnLoad) then P.OnLoad(); end
    return P;
end

-- what the profile names (read once from its own tree)
local P0 = load('old');
local G = P0.Sets;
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
local Cfg = find_up(P0.HandleMidcast, 'Cfg') or find_up(P0.HandleDefault, 'Cfg') or {};
local SpellMaps = find_up(P0.HandleMidcast, 'SpellMaps') or {};
local SLOT = { Main = 1, Sub = 1, Range = 1, Ammo = 1, Head = 1, Neck = 1, Ear1 = 1, Ear2 = 1, Body = 1, Hands = 1,
    Ring1 = 1, Ring2 = 1, Back = 1, Waist = 1, Legs = 1, Feet = 1 };
local function keys(n) local t = {}; for k, v in pairs(n or {}) do if (type(k) == 'string' and not SLOT[k] and type(v) == 'table') then t[#t + 1] = k; end end table.sort(t); return t; end

local KNOWN = {
    { 'Cure IV', 'Healing Magic', 'Light' }, { 'Curaga II', 'Healing Magic', 'Light' }, { 'Cursna', 'Healing Magic', 'Light' },
    { 'Raise II', 'Healing Magic', 'Light' }, { 'Erase', 'Healing Magic', 'Light' },
    { 'Regen III', 'Enhancing Magic', 'Light' }, { 'Refresh', 'Enhancing Magic', 'Earth' }, { 'Protect V', 'Enhancing Magic', 'Light' },
    { 'Shell V', 'Enhancing Magic', 'Light' }, { 'Barfira', 'Enhancing Magic', 'Fire' }, { 'Stoneskin', 'Enhancing Magic', 'Earth' },
    { 'Phalanx', 'Enhancing Magic', 'Light' }, { 'Haste', 'Enhancing Magic', 'Wind' }, { 'Aquaveil', 'Enhancing Magic', 'Water' },
    { 'Firestorm', 'Enhancing Magic', 'Fire' }, { 'Klimaform', 'Elemental Magic', 'None' },
    { 'Fire V', 'Elemental Magic', 'Fire' }, { 'Thundaja', 'Elemental Magic', 'Thunder' }, { 'Stone III', 'Elemental Magic', 'Earth' },
    { 'Pyrohelix', 'Elemental Magic', 'Fire' }, { 'Noctohelix II', 'Elemental Magic', 'Dark' }, { 'Luminohelix', 'Elemental Magic', 'Light' },
    { 'Kaustra', 'Dark Magic', 'Dark' }, { 'Impact', 'Elemental Magic', 'Dark' }, { 'Burn', 'Elemental Magic', 'Fire' },
    { 'Aspir II', 'Dark Magic', 'Dark' }, { 'Drain III', 'Dark Magic', 'Dark' }, { 'Absorb-STR', 'Dark Magic', 'Dark' },
    { 'Stun', 'Dark Magic', 'Thunder' }, { 'Bio II', 'Dark Magic', 'Dark' }, { 'Endark II', 'Dark Magic', 'Dark' },
    { 'Dread Spikes', 'Dark Magic', 'Dark' },
    { 'Dia II', 'Enfeebling Magic', 'Light' }, { 'Paralyze', 'Enfeebling Magic', 'Ice' }, { 'Slow', 'Enfeebling Magic', 'Earth' },
    { 'Silence', 'Enfeebling Magic', 'Wind' }, { 'Sleep II', 'Enfeebling Magic', 'Dark' }, { 'Distract', 'Enfeebling Magic', 'Ice' },
    { 'Flash', 'Divine Magic', 'Light' }, { 'Banish II', 'Divine Magic', 'Light' }, { 'Holy', 'Divine Magic', 'Light' },
    { 'Enlight', 'Divine Magic', 'Light' },
    { 'Utsusemi: Ni', 'Ninjutsu', 'None' }, { 'Monomi: Ichi', 'Ninjutsu', 'None' },
    { 'Indi-Fury', 'Geomancy', 'Fire' }, { 'Geo-Frailty', 'Geomancy', 'Wind' }, { 'Geo-Malaise', 'Geomancy', 'Ice' },
    { 'Foe Requiem', 'Singing', 'Light' }, { 'Teleport-Holla', 'Enhancing Magic', 'Light' },
};
local SPELLS, seen = {}, {};
local by_name = {};
for _, s in ipairs(KNOWN) do by_name[s[1]] = s; end
local function spell(name)
    if (seen[name]) then return; end
    seen[name] = true;
    local k = by_name[name] or { name, 'Enhancing Magic', 'None' };
    SPELLS[#SPELLS + 1] = { Name = name, Skill = k[2], Element = k[3] };
end
for _, s in ipairs(KNOWN) do spell(s[1]); end
local STRUCT = { Pet = 1, FastRecast = 1, OccultAcumen = 1, RA = 1, MagicBurst = 1 };   -- (the tree's own keys: no spell has these names)
for _, k in ipairs(keys(G.midcast)) do if (not STRUCT[k]) then spell(k); end end
for _, k in ipairs(keys((G.precast or {}).FC)) do spell(k); end
local maps = {};
for name, map in pairs(SpellMaps) do maps[map] = maps[map] or {}; table.insert(maps[map], name); end
for _, l in pairs(maps) do table.sort(l); spell(l[1]); spell(l[#l]); end
table.sort(SPELLS, function (a, b) return a.Name < b.Name; end);
local ABIL = { 'Provoke', 'Curing Waltz III', 'Healing Waltz', 'Box Step', 'Quickstep', 'Sublimation' };
for _, k in ipairs(keys((G.precast or {}).JA)) do ABIL[#ABIL + 1] = k; end
for _, k in ipairs(keys((G.precast or {}).Waltz)) do ABIL[#ABIL + 1] = k; end
local WSS = { 'Savage Blade', 'Judgment', 'Cross Reaper', 'Resolution', 'Black Halo' };
for _, k in ipairs(keys((G.precast or {}).WS)) do WSS[#WSS + 1] = k; end

-- the scenarios: a product of dimensions, each a list of alternatives (a table of scenario fields). A Mote profile's
-- come from its Cfg (stances, every mode value one at a time, every toggle mask); a hand-imported job's spec
-- (hand/<JOB>.lua, its equiv) names its own: commands, buffs, what is held, time of day ...
local SPEC;
do local f = io.open('tools/gearbuilder/hand/' .. JOB .. '.lua'); if (f) then f:close(); SPEC = dofile('tools/gearbuilder/hand/' .. JOB .. '.lua'); end end
local DIMS = {};
local PETACT = {};   -- (the pet's own moves, each as a default while the pet acts)
local function dim(name, alts) DIMS[#DIMS + 1] = { name, alts }; end
if (SPEC and SPEC.equiv) then
    local e = SPEC.equiv;
    for _, d in ipairs(e.dims or {}) do dim(d[1], d[2]); end
    for _, x in ipairs(e.spells or {}) do by_name[x[1]] = x; spell(x[1]); end
    for _, x in ipairs(e.abilities or {}) do ABIL[#ABIL + 1] = x; end
    for _, x in ipairs(e.ws or {}) do WSS[#WSS + 1] = x; end
    for _, x in ipairs(e.pet_actions or {}) do PETACT[#PETACT + 1] = x; end
else
    local STANCES = { false };
    for k in pairs(Cfg.Stances or {}) do STANCES[#STANCES + 1] = k; end
    table.sort(STANCES, function (a, b) return tostring(a) < tostring(b); end);
    local MODES = { false };
    for g, list in pairs(Cfg.Modes or {}) do for _, v in ipairs(list) do MODES[#MODES + 1] = { g, v }; end end
    table.sort(MODES, function (a, b) return (a and (a[1] .. a[2]) or '') < (b and (b[1] .. b[2]) or ''); end);
    local TOG = {};
    for k in pairs(Cfg.Toggles or {}) do TOG[#TOG + 1] = k; end
    table.sort(TOG);
    local cmds = {};
    for _, st in ipairs(STANCES) do for _, m in ipairs(MODES) do for mask = 0, 2 ^ #TOG - 1 do
        local c = {};
        if (st) then c[#c + 1] = { st }; end
        if (m) then c[#c + 1] = { 'mode', m[1]:lower(), m[2]:lower() }; end
        for i, t in ipairs(TOG) do if (math.floor(mask / 2 ^ (i - 1)) % 2 == 1) then c[#c + 1] = { 'toggle', t:lower(), 'on' }; end end
        c[#c + 1] = { 'mode', 'nosuch' }; c[#c + 1] = { 'status' };
        cmds[#cmds + 1] = { cmds = c };
    end end end
    dim('cmds', cmds);
    dim('pet', { { pet = false }, { pet = true } });
end
local function has_dim(n) for _, d in ipairs(DIMS) do if (d[1] == n) then return true; end end return false; end
if (not has_dim('env')) then dim('env', { { env = { 'None', 'None' } }, { env = { 'Fire', 'None' } }, { env = { 'Dark', 'Light' } } }); end
if (not has_dim('sub')) then dim('sub', { { sub = 'NIN' }, { sub = 'WHM' } }); end
if (not has_dim('mpp')) then dim('mpp', { { mpp = 80 }, { mpp = 40 } }); end
if (not has_dim('worn')) then dim('worn', { { worn = false }, { worn = { Sub = 'Kraken Club' } } }); end
table.sort(SPELLS, function (a, b) return a.Name < b.Name; end);

local function each(fn)
    local sc = {};
    local function go(i, text)
        if (i > #DIMS) then sc.text = text; fn(sc); return; end
        for k, alt in ipairs(DIMS[i][2]) do
            for f, v in pairs(alt) do sc[f] = v; end
            go(i + 1, text .. ' ' .. DIMS[i][1] .. '=' .. k);
            for f in pairs(alt) do sc[f] = nil; end
        end
    end
    go(1, '');
end

local function play(which, sc)
    M.reset();
    M.player.SubJob = sc.sub or 'NIN';
    M.player.MPP = sc.mpp or 80;
    pet = sc.pet and { Name = sc.pet_name or 'Luopan', Status = sc.pet_status or 'Idle' } or nil;
    local env = sc.env or { 'None', 'None' };
    M.env.WeatherElement, M.env.DayElement = env[1], env[2];
    if (sc.time) then M.env.Time = sc.time; end
    if (sc.target_index) then M.target.Index = sc.target_index; end
    if (sc.buffs) then for k, v in pairs(sc.buffs) do M.buffs[k] = v; end end
    if (sc.worn) then for k, v in pairs(sc.worn) do M.worn[k] = v; end end
    local P = load(which);
    local trace = {};
    -- (what was worn, and any /ja the profile queued since the last step: PUP's one-press maneuver)
    local function step(tag)
        local ja = {};
        for _, c in ipairs(M.queued) do if (c:find('^/ja ')) then ja[#ja + 1] = c; end end
        for i = #M.queued, 1, -1 do M.queued[i] = nil; end
        trace[#trace + 1] = tag .. ': ' .. M.snapshot() .. ((#ja > 0) and (' | ' .. table.concat(ja, ' ; ')) or '');
    end
    for _, c in ipairs(sc.cmds or {}) do P.HandleCommand(c); step('command ' .. table.concat(c, ' ')); end
    step('commands');
    for _, st in ipairs({ 'Idle', 'Resting', 'Engaged' }) do
        M.player.Status = st;
        P.HandleDefault(); step(st);
        for _, sp in ipairs(SPELLS) do
            M.action = { Name = sp.Name, Skill = sp.Skill, Element = sp.Element, Type = 'Spell' };
            P.HandlePrecast(); step(st .. ' precast ' .. sp.Name);
            P.HandleMidcast(); step(st .. ' midcast ' .. sp.Name);
            M.action = nil;
            P.HandleDefault(); step(st .. ' after ' .. sp.Name);
        end
        if (st ~= 'Resting') then
            for _, a in ipairs(ABIL) do M.action = { Name = a, Type = 'Job Ability' }; P.HandleAbility(); step(st .. ' ability ' .. a); M.action = nil; P.HandleDefault(); step(st .. ' after ' .. a); end
            for _, w in ipairs(WSS) do M.action = { Name = w, Type = 'Weaponskill' }; P.HandleWeaponskill(); step(st .. ' ws ' .. w); M.action = nil; P.HandleDefault(); step(st .. ' after ' .. w); end
            for _, pa in ipairs(PETACT) do
                M.pet_action = { Name = pa }; P.HandleDefault(); step(st .. ' pet ' .. pa);
                M.pet_action = nil; P.HandleDefault(); step(st .. ' after pet ' .. pa);
            end
            M.action = { Name = 'Ranged', Type = 'Ranged' };
            P.HandlePreshot(); step(st .. ' preshot'); P.HandleMidshot(); step(st .. ' midshot');
            M.action = nil; P.HandleDefault(); step(st .. ' after');
        end
    end
    return trace;
end

write_switch(('return { %s = "builder" }'):format(JOB));
local n, steps, bad, first = 0, 0, 0, nil;
local function run(sc)
    local a, b = play('old', sc), play('new', sc);
    n = n + 1;
    for i = 1, math.max(#a, #b) do
        steps = steps + 1;
        if (a[i] ~= b[i]) then
            bad = bad + 1;
            if (first == nil) then first = ('%s\n  old %s\n  new %s'):format(sc.text, tostring(a[i]), tostring(b[i])); end
        end
    end
end
-- MUTATE=1: every rule turned off in turn; a rule whose loss the run cannot see is listed (the harness's reach)
if (os.getenv('MUTATE')) then
    local S = require('serial');
    local data = setfenv(assert(M.real_loadfile(rules)), {})();
    local unseen = {};
    for i, r in ipairs(data.rules) do
        local p = os.tmpname();
        r.off = true;
        local fh = io.open(p, 'w'); fh:write(S.dump(data), '\n'); fh:close();
        r.off = nil;
        M.files[CD .. 'builder\\' .. JOB .. '.rules.lua'] = p;
        local b0 = bad;
        -- (a rule is seen once one step differs: stop there; MUTATE_ONLY=a-b checks rules a..b, for parallel runs)
        local lo, hi = (os.getenv('MUTATE_ONLY') or ''):match('^(%d+)-(%d+)$');
        if (lo and (i < tonumber(lo) or i > tonumber(hi))) then b0 = bad - 1; else
            pcall(each, function (sc) run(sc); if (bad > b0) then error('seen'); end end);
        end
        if (bad == b0) then unseen[#unseen + 1] = ('%d %s'):format(i, tostring(r.label)); end
        os.remove(p);
    end
    io.stdout:write(('%s mutation: %d rules turned off one at a time, %d unseen%s\n'):format(JOB, #data.rules, #unseen, (#unseen > 0) and (': ' .. table.concat(unseen, '; ')) or ''));
    os.exit(0);
end
each(run);
io.stdout:write(('%s equivalence: %d scenarios, %d steps compared, %d differ (%d spells, %d abilities, %d weapon skills)\n'):format(JOB, n, steps, bad, #SPELLS, #ABIL, #WSS));
if (first) then io.stdout:write('first difference: ', first, '\n'); end

local function fallback_case(label, switch, rules_path)
    write_switch(switch);
    M.files[CD .. 'builder\\' .. JOB .. '.rules.lua'] = rules_path;
    local sc = { env = { 'Fire', 'None' }, sub = 'NIN', mpp = 80, text = label };
    local a, b = play('old', sc), play('new', sc);
    local same = table.concat(a, '\n') == table.concat(b, '\n');
    io.stdout:write(('fallback (%s): %s\n'):format(label, same and ('wears what ' .. JOB .. '.lua wears') or 'DIFFERS'));
    return same;
end
local broken = os.tmpname();
local f = io.open(broken, 'w'); f:write(('return { format = 1, job = "%s", sets = { X = { items = { Hed = "Nyame Helm" } } }, rules = {} }'):format(JOB)); f:close();
local evil = os.tmpname();
f = io.open(evil, 'w'); f:write('os.remove("x"); return {}'); f:close();
local ok = true;
ok = fallback_case('switched off', 'return {}', rules) and ok;
ok = fallback_case('no rules file', ('return { %s = "builder" }'):format(JOB), nil) and ok;
ok = fallback_case('bad slot in a set', ('return { %s = "builder" }'):format(JOB), broken) and ok;
ok = fallback_case('file calls code', ('return { %s = "builder" }'):format(JOB), evil) and ok;
ok = fallback_case('switch file broken', 'return {', rules) and ok;
os.remove(tmp); os.remove(broken); os.remove(evil);
os.exit((bad == 0 and ok) and 0 or 1);
