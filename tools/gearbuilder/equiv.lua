-- Gear Builder study: does the generic profile + the imported BLM rules wear what BLM.lua wears?
--   build/luajit tools/gearbuilder/equiv.lua <profiles dir (read only)> <rules file>
-- Both profiles are loaded fresh for every scenario and driven through the same commands, casts, abilities and
-- weapon skills; what is worn (every slot, augments included) is compared after every handler.
package.path = 'tools/gearbuilder/?.lua;' .. package.path;
local M = require('mock');
local dir, rules = arg[1], arg[2];
M.install();
local CD = 'C:\\A\\config\\addons\\luashitacast\\Rinna_100001\\';
local tmp = os.tmpname();
local function write_switch(text) local f = io.open(tmp, 'w'); f:write(text); f:close(); end
M.files[CD .. 'BLM.lua'] = dir .. '/BLM.lua';
M.files[CD .. 'builder\\switch.lua'] = tmp;
M.files[CD .. 'builder\\BLM.rules.lua'] = rules;
local GB = 'tools/gearbuilder/GearBuilder.lua';

local function load(which)
    local f = assert(M.real_loadfile(which == 'old' and (dir .. '/BLM.lua') or GB));
    local P = f();
    gProfile = P;
    if (P.OnLoad) then P.OnLoad(); end
    return P;
end

local STANCES = { 'auto', 'laev', 'hverg', 'khat', 'bunzi', 'kaumo', 'raetic', 'kraken', 'daybreakkc', 'maxkc' };
local TOGGLES = { 'mb', 'occult', 'spaekona', 'relicmb', 'dt' };
local SPELLS = {
    { Name = 'Fire VI', Skill = 'Elemental Magic', Element = 'Fire' },
    { Name = 'Thundaja', Skill = 'Elemental Magic', Element = 'Thunder' },
    { Name = 'Impact', Skill = 'Elemental Magic', Element = 'Dark' },
    { Name = 'Stun', Skill = 'Dark Magic', Element = 'Thunder' },
    { Name = 'Aspir III', Skill = 'Dark Magic', Element = 'Dark' },
    { Name = 'Drain', Skill = 'Dark Magic', Element = 'Dark' },
    { Name = 'Death', Skill = 'Dark Magic', Element = 'Dark' },
    { Name = 'Cure IV', Skill = 'Healing Magic', Element = 'Light' },
    { Name = 'Haste', Skill = 'Enhancing Magic', Element = 'Wind' },
    { Name = 'Sleep II', Skill = 'Enfeebling Magic', Element = 'Dark' },
    { Name = 'Utsusemi: Ni', Skill = 'Ninjutsu', Element = 'None' },
    { Name = 'Monomi: Ichi', Skill = 'Ninjutsu', Element = 'None' },
};
local ABILITIES = { 'Manafont', 'Mana Wall', 'Elemental Seal', 'Provoke' };
local WSS = { 'Myrkr', 'Black Halo', 'Vidohunir', 'Cataclysm', 'Shattersoul' };
local ENVS = {
    { 'None', 'None', 10 }, { 'Fire', 'Fire', 10 }, { 'None', 'Fire', 2 }, { 'Fire', 'None', 10 }, { 'None', 'None', 2 },
};

-- one scenario on one profile: the worn gear after every step
local function play(which, sc)
    M.reset();
    M.player.SubJob = sc.sub;
    M.player.MPP = sc.mpp;
    M.buffs['Mana Wall'] = sc.mw or nil;
    M.env.WeatherElement, M.env.DayElement = sc.env[1], sc.env[2];
    M.target = { Distance = sc.env[3] };
    local P = load(which);
    local trace = {};
    local function step(tag) trace[#trace + 1] = tag .. ': ' .. M.snapshot(); end
    P.HandleCommand({ sc.stance });
    for i, t in ipairs(TOGGLES) do if (sc.toggles[i]) then P.HandleCommand({ t, 'on' }); end end
    step('commands');
    M.player.Status = 'Idle';
    P.HandleDefault(); step('idle');
    for _, sp in ipairs(SPELLS) do
        M.action = { Name = sp.Name, Skill = sp.Skill, Element = sp.Element, Type = 'Spell' };
        P.HandlePrecast(); step('precast ' .. sp.Name);
        P.HandleMidcast(); step('midcast ' .. sp.Name);
        M.action = nil;
        P.HandleDefault(); step('after ' .. sp.Name);
    end
    M.player.Status = 'Engaged';
    P.HandleDefault(); step('engaged');
    for _, a in ipairs(ABILITIES) do M.action = { Name = a, Type = 'Ability' }; P.HandleAbility(); step('ability ' .. a); end
    for _, w in ipairs(WSS) do M.action = { Name = w, Type = 'Weaponskill' }; P.HandleWeaponskill(); step('ws ' .. w); M.action = nil; P.HandleDefault(); step('after ' .. w); end
    -- a subjob change under a Dual Wield stance
    M.player.SubJob = 'WHM';
    P.HandleDefault(); step('subjob WHM');
    return trace;
end

write_switch('return { BLM = "builder" }');
local n, steps, bad = 0, 0, 0;
local first;
for _, stance in ipairs(os.getenv("QUICK") and { "auto", "kraken" } or STANCES) do
    for mask = 0, 31 do
        local toggles = {};
        for i = 1, 5 do toggles[i] = math.floor(mask / 2 ^ (i - 1)) % 2 == 1; end
        for _, env in ipairs(ENVS) do
            for _, mw in ipairs({ false, true }) do
                for _, sub in ipairs({ 'RDM', 'NIN' }) do
                    for _, mpp in ipairs({ 80, 40 }) do
                        local sc = { stance = stance, toggles = toggles, env = env, mw = mw, sub = sub, mpp = mpp };
                        local a, b = play('old', sc), play('new', sc);
                        n = n + 1;
                        for i = 1, math.max(#a, #b) do
                            steps = steps + 1;
                            if (a[i] ~= b[i]) then
                                bad = bad + 1;
                                if (first == nil) then
                                    first = ('%s mask=%d env=%s/%s/%d mw=%s sub=%s mpp=%d\n  old %s\n  new %s'):format(stance, mask, env[1], env[2], env[3], tostring(mw), sub, mpp, tostring(a[i]), tostring(b[i]));
                                end
                            end
                        end
                    end
                end
            end
        end
    end
end
io.stdout:write(('equivalence: %d scenarios, %d steps compared, %d differ\n'):format(n, steps, bad));
if (first) then io.stdout:write('first difference: ', first, '\n'); end

-- the fallbacks: switch off, no file, a broken file -> the job profile runs, wearing what it wears
local function fallback_case(label, switch, rules_path)
    write_switch(switch);
    M.files[CD .. 'builder\\BLM.rules.lua'] = rules_path;
    local sc = { stance = 'auto', toggles = { true, false, false, false, false }, env = ENVS[2], mw = false, sub = 'RDM', mpp = 80 };
    local a, b = play('old', sc), play('new', sc);
    local same = table.concat(a, '\n') == table.concat(b, '\n');
    local said = '';
    for _, p in ipairs(M.printed) do if (tostring(p):find('job profile')) then said = tostring(p); end end
    io.stdout:write(('fallback (%s): %s%s\n'):format(label, same and 'wears what BLM.lua wears' or 'DIFFERS', said ~= '' and (' -- "' .. said .. '"') or ''));
    return same;
end
local broken = os.tmpname();
local f = io.open(broken, 'w'); f:write('return { format = 1, job = "BLM", sets = { X = { items = { Hed = "Volte Beret" } } }, rules = {} }'); f:close();
local evil = os.tmpname();
f = io.open(evil, 'w'); f:write('os.remove("x"); return {}'); f:close();
local ok = true;
ok = fallback_case('switched off', 'return {}', rules) and ok;
ok = fallback_case('no rules file', 'return { BLM = "builder" }', nil) and ok;
ok = fallback_case('bad slot in a set', 'return { BLM = "builder" }', broken) and ok;
ok = fallback_case('file calls code', 'return { BLM = "builder" }', evil) and ok;
ok = fallback_case('switch file broken', 'return {', rules) and ok;
os.remove(tmp); os.remove(broken); os.remove(evil);
os.exit((bad == 0 and ok) and 0 or 1);
