--[[
  GearBuilder -- one generic LuAshitacast profile for every job (Gear Builder, study build).

  It reads the character's per-job rules file, builder\<JOB>.rules.lua beside the job profiles
  (config\addons\luashitacast\<Name>_<id>\builder\BLM.rules.lua), and runs it:

    sets     reusable, tagged gear sets (items as LuAshitacast writes them: a name, or
             { Name, Augment } for capes and other items owned in several augmented copies)
    toggles  on/off switches (Magic Burst, Occult, DT...)
    modes    one value of a list (weapon stance...); a value may carry a weapon set, tags,
             what it needs (Dual Wield) and where it falls back to
    groups   named runs of rules; a 'first' group fires its first matching rule only
             (an if / elseif chain), an 'all' group layers every match; a group can be
             switched off from a band tile
    rules    the ordered list, read top to bottom like a firewall:
             WHEN (the moment) / MATCH (which action) / CONDITIONS / THEN (sets to put on,
             weapons to borrow for the cast)

  The job's own profile stays the default. builder\switch.lua says which jobs use the
  rules ({ BLM = 'builder' }); a job left out, a missing rules file or a file that does
  not check out loads the job's own profile instead, untouched (one chat line says why).
  The rules file is data only: it is loaded with no globals at all.

  Commands (/lac fwd ...):  <toggle cmd> [on|off]  |  <mode cmd> [value]  |  group <key> [on|off]
                            set <name> (equip a set now)  |  gbstatus  |  warp | unlock
--]]

local profile = {}
profile.Sets = {}
profile.Packer = {}

local R = nil              -- the rules data when the builder runs
local Fallback = nil       -- the job's own profile when it does not
local State = { toggles = {}, modes = {}, groups_off = {} }
local Borrowed = false     -- a cast moved the weapons: the next default puts the mode's back

---------------------------------------------------------------------------
-- Families: a spell or ability name to the family a rule can match
---------------------------------------------------------------------------
local FAMILY_PREFIX = {
    { 'Cure', 'Cure' }, { 'Cura', 'Cura' }, { 'Curaga', 'Curaga' }, { 'Aspir', 'Aspir' }, { 'Drain', 'Drain' },
    { 'Absorb', 'Absorb' }, { 'Utsusemi', 'Utsusemi' }, { 'Regen', 'Regen' }, { 'Refresh', 'Refresh' },
    { 'Protect', 'Protect' }, { 'Shell', 'Shell' }, { 'Bar', 'BarSpell' }, { 'En', 'Enspell' },
    { 'Indi-', 'Indi' }, { 'Geo-', 'Geo' }, { 'Helix', 'Helix' }, { 'Storm', 'Storm' },
    { 'Curing Waltz', 'Waltz' }, { 'Divine Waltz', 'Waltz' }, { 'Step', 'Step' },
}
local NUKE_ELEMENTS = { Fire = 1, Blizzard = 1, Aero = 1, Stone = 1, Thunder = 1, Water = 1 }

-- every family a name belongs to (a set of strings)
local function families(name)
    local f = {}
    if (name == nil) then return f; end
    for _, p in ipairs(FAMILY_PREFIX) do
        if (name:sub(1, #p[1]) == p[1]) then f[p[2]] = true; end
    end
    if (name:find('helix')) then f.Helix = true; end
    if (name:find(' Step$')) then f.Step = true; end
    local base = name:match('^(%a+)');
    if (base and NUKE_ELEMENTS[base]) then f.Nuke = true; f[base] = true; end
    if (base and (base:find('ga$') or base:find('ja$'))) then f.AoENuke = true; end
    return f;
end

---------------------------------------------------------------------------
-- The rules file
---------------------------------------------------------------------------
local SLOTS = { Main = 1, Sub = 1, Range = 1, Ammo = 1, Head = 1, Neck = 1, Ear1 = 1, Ear2 = 1, Body = 1, Hands = 1,
    Ring1 = 1, Ring2 = 1, Back = 1, Waist = 1, Legs = 1, Feet = 1 };
local WHEN = { idle = 1, engaged = 1, resting = 1, precast = 1, midcast = 1, ability = 1, weaponskill = 1,
    preshot = 1, midshot = 1, item = 1, pet = 1 };
local COND = { toggle = 1, mode = 1, mode_tag = 1, buff = 1, mpp = 1, hpp = 1, tp = 1, status = 1, subjob = 1,
    worn = 1, dist = 1, obi = 1, name = 1, family = 1, skill = 1, type = 1, element = 1, pet = 1,
    ['not'] = 1, any = 1, all = 1 };

local function char_dir()
    return ('%sconfig\\addons\\luashitacast\\%s_%u\\'):format(AshitaCore:GetInstallPath(), gState.PlayerName, gState.PlayerId);
end

-- data only: no globals, no calls out
local function load_data(path)
    if (not ashita.fs.exists(path)) then return nil, 'no file'; end
    local f, err = loadfile(path);
    if (not f) then return nil, err; end
    setfenv(f, {});
    local ok, t = pcall(f);
    if (not ok) then return nil, t; end
    if (type(t) ~= 'table') then return nil, 'the file returns no table'; end
    return t;
end

local function check_item(slot, v, where)
    if (type(v) == 'string') then return nil; end
    if (type(v) == 'table' and type(v.Name) == 'string') then
        if (v.Augment ~= nil and type(v.Augment) ~= 'string' and type(v.Augment) ~= 'table') then
            return where .. ': ' .. slot .. ' has an Augment that is not a string or a list';
        end
        return nil;
    end
    return where .. ': ' .. slot .. ' is not an item';
end

local function check_cond(c, where)
    if (type(c) ~= 'table' or not COND[c.k]) then return where .. ': unknown condition ' .. tostring(type(c) == 'table' and c.k or c); end
    if (c.k == 'not') then return check_cond(c.c, where); end
    if (c.k == 'any' or c.k == 'all') then
        for _, x in ipairs(c.c or {}) do local e = check_cond(x, where); if (e) then return e; end end
    end
    return nil;
end

-- the whole file checked before anything runs; the first problem is the answer
local function validate(t, job)
    if (t.format ~= 1) then return 'format is not 1'; end
    if (t.job ~= job) then return ('the file is for %s, not %s'):format(tostring(t.job), job); end
    if (type(t.sets) ~= 'table' or type(t.rules) ~= 'table') then return 'sets or rules missing'; end
    for name, s in pairs(t.sets) do
        if (type(s) ~= 'table' or type(s.items) ~= 'table') then return 'set ' .. tostring(name) .. ' has no items'; end
        for slot, v in pairs(s.items) do
            if (not SLOTS[slot]) then return 'set ' .. name .. ': no slot ' .. tostring(slot); end
            local e = check_item(slot, v, 'set ' .. name); if (e) then return e; end
        end
    end
    local groups = {};
    for _, g in ipairs(t.groups or {}) do groups[g.key] = g; end
    for i, r in ipairs(t.rules) do
        local where = ('rule %d (%s)'):format(i, tostring(r.label));
        if (type(r.when) ~= 'table' or #r.when == 0) then return where .. ': no WHEN'; end
        for _, w in ipairs(r.when) do if (not WHEN[w]) then return where .. ': unknown WHEN ' .. tostring(w); end end
        if (r.group and not groups[r.group]) then return where .. ': unknown group ' .. tostring(r.group); end
        for _, c in ipairs(r.cond or {}) do local e = check_cond(c, where); if (e) then return e; end end
        for _, c in ipairs(r.match or {}) do local e = check_cond(c, where); if (e) then return e; end end
        for _, s in ipairs(r.equip or {}) do
            if (type(s) == 'string' and t.sets[s] == nil) then return where .. ': no set ' .. s; end
        end
        if (r.weapons and r.weapons ~= 'mode' and t.sets[r.weapons] == nil) then return where .. ': no weapon set ' .. tostring(r.weapons); end
    end
    for _, m in ipairs(t.modes or {}) do
        for _, v in ipairs(m.values or {}) do
            if (v.set and t.sets[v.set] == nil) then return 'mode ' .. m.key .. ': no set ' .. v.set; end
        end
    end
    return nil;
end

---------------------------------------------------------------------------
-- Evaluating
---------------------------------------------------------------------------
local function buff(b) return gData.GetBuffCount(b) > 0; end
local function worn(slot) local i = gData.GetEquipment()[slot]; return i and i.Name or nil; end
local function cmp(a, op, b)
    if (a == nil) then return false; end
    if (op == '<') then return a < b; elseif (op == '<=') then return a <= b; elseif (op == '>') then return a > b;
    elseif (op == '>=') then return a >= b; end
    return a == b;
end
local function has(list, x) for _, v in ipairs(list or {}) do if (v == x) then return true; end end return false; end

local function mode_value(key)
    for _, m in ipairs(R.modes or {}) do
        if (m.key == key) then
            local cur = State.modes[key];
            for _, v in ipairs(m.values) do if (v.key == cur) then return v, m; end end
            return m.values[1], m;
        end
    end
    return nil;
end

local function test(c, X)
    local k = c.k;
    if (k == 'not') then return not test(c.c, X); end
    if (k == 'any') then for _, x in ipairs(c.c) do if (test(x, X)) then return true; end end return false; end
    if (k == 'all') then for _, x in ipairs(c.c) do if (not test(x, X)) then return false; end end return true; end
    if (k == 'toggle') then return (State.toggles[c.key] == true) == (c.is ~= false); end
    if (k == 'mode') then return State.modes[c.key] == c.is; end
    if (k == 'mode_tag') then local v = mode_value(c.key); return v ~= nil and has(v.tags, c.tag); end
    if (k == 'buff') then return buff(c.name) == (c.is ~= false); end
    local p = X.player;
    if (k == 'mpp') then return cmp(p.MPP, c.op, c.v); end
    if (k == 'hpp') then return cmp(p.HPP, c.op, c.v); end
    if (k == 'tp') then return cmp(p.TP, c.op, c.v); end
    if (k == 'status') then return p.Status == c.is; end
    if (k == 'subjob') then return has(c.any, p.SubJob); end
    if (k == 'worn') then
        if (c.slot == 'either') then return worn('Main') == c.item or worn('Sub') == c.item; end
        return worn(c.slot) == c.item;
    end
    local a = X.action;
    if (k == 'name') then return a ~= nil and (a.Name == c.is or has(c.any, a.Name)); end
    if (k == 'family') then return a ~= nil and families(a.Name)[c.is] == true; end
    if (k == 'skill') then return a ~= nil and a.Skill == c.is; end
    if (k == 'type') then return a ~= nil and a.Type ~= nil and tostring(a.Type):find(c.is, 1, true) ~= nil; end
    if (k == 'element') then return a ~= nil and a.Element == c.is; end
    if (k == 'dist') then
        local t = gData.GetActionTarget();
        return t ~= nil and cmp(t.Distance, c.op, c.v);
    end
    if (k == 'obi') then
        local el = a and a.Element;
        local env = gData.GetEnvironment();
        local w, d = el ~= nil and el == env.WeatherElement, el ~= nil and el == env.DayElement;
        if (c.is == 'both') then return w and d; end
        if (c.is == 'either') then return w or d; end
        if (c.is == 'one') then return w ~= d; end
        return not (w or d);
    end
    if (k == 'pet') then
        local pet = gData.GetPet();
        if (c.is == false) then return pet == nil; end
        return pet ~= nil and (c.name == nil or pet.Name == c.name);
    end
    return false;
end

local function set_items(s)
    if (type(s) == 'table') then return s; end
    return R.sets[s] and R.sets[s].items;
end

local Notes = {};

-- one pass: every rule whose WHEN has this moment, in order
local function run(moment, action)
    local X = { player = gData.GetPlayer(), action = action };
    local fired = {};
    for _, r in ipairs(R.rules) do
        local g = r.group and R.group_of[r.group];
        local live = r.off ~= true and not (g and State.groups_off[g.key]) and not (g and g.pick == 'first' and fired[g.key]);
        if (live and has(r.when, moment)) then
            local ok = true;
            for _, c in ipairs(r.match or {}) do if (not test(c, X)) then ok = false; break; end end
            if (ok) then for _, c in ipairs(r.cond or {}) do if (not test(c, X)) then ok = false; break; end end end
            if (ok) then
                if (g) then fired[g.key] = true; end
                if (profile._gb.on_rule) then profile._gb.on_rule(r); end
                if (r.weapons) then
                    local ws = (r.weapons == 'mode') and set_items((mode_value(r.mode or 'Stance') or {}).set) or set_items(r.weapons);
                    if (ws) then gFunc.EquipSet(ws); end
                    if (r.borrow) then Borrowed = true; end
                end
                for _, s in ipairs(r.equip or {}) do
                    local items = set_items(s);
                    if (items) then gFunc.EquipSet(items); end
                end
                if (r.note) then Notes[#Notes + 1] = r.note; end
            end
        end
    end
end

local function msg(text) print(chat.header('Builder'):append(chat.message(text))); end

local function report(action)
    if (R.notify ~= false and State.toggles.Notify ~= false and action and not action.Resend and #Notes > 0) then
        msg(action.Name .. ': ' .. table.concat(Notes, ' | '));
    end
    Notes = {};
end

---------------------------------------------------------------------------
-- Modes, toggles, groups (commands and band tiles)
---------------------------------------------------------------------------
local function set_mode(m, key, quiet)
    for _, v in ipairs(m.values) do
        if (v.key == key) then
            if (v.needs) then
                local X = { player = gData.GetPlayer() };
                if (not test(v.needs, X)) then
                    msg(('%s needs %s; kept %s.'):format(v.label or v.key, v.needs_text or 'something you lack', tostring(State.modes[m.key])));
                    return true;
                end
            end
            State.modes[m.key] = key;
            Borrowed = false;
            local items = v.set and set_items(v.set);
            if (items) then gFunc.ForceEquipSet(items); end
            if (not quiet) then msg(('%s: %s'):format(m.label or m.key, v.label or v.key)); end
            return true;
        end
    end
    return false;
end

local function on_off(arg, cur)
    if (arg == 'on') then return true; end
    if (arg == 'off') then return false; end
    return not cur;
end

---------------------------------------------------------------------------
-- The use-item guard (the same block every Rinna profile carries)
---------------------------------------------------------------------------
local UseItems = {};
for _, n in ipairs({
    'Warp Ring', 'Dim. Ring (Holla)', 'Dim. Ring (Dem)', 'Dim. Ring (Mea)',
    'Trizek Ring', 'Echad Ring', 'Facility Ring', 'Capacity Ring', 'Vocation Ring',
    'Caliber Ring', 'Emporox\'s Ring', 'Reraise Ring', 'Reraise Gorget', 'Warp Cudgel',
    'Nexus Cape', 'Duodec. Ring', 'Expertise Ring', 'Endorsement Ring', 'Resolution Ring',
}) do UseItems[n] = true; end
local UseSlots = { 'Main', 'Ring1', 'Ring2', 'Neck', 'Back' };
local UseLock, UseReleased = {}, {};
local function use_area() return gData.GetEnvironment().Area; end
local function use_lock(slot, name) gFunc.Disable(slot); UseLock[slot] = { Item = name, Area = use_area(), At = os.clock() }; end
local function use_unlock(slot, release)
    if (UseLock[slot]) then
        gFunc.Enable(slot);
        if (release) then UseReleased[slot] = UseLock[slot].Item; end
        UseLock[slot] = nil;
    end
end
local function guard()
    local eq, area = gData.GetEquipment(), use_area();
    for _, slot in ipairs(UseSlots) do
        local item = eq[slot];
        local name = item and item.Name or nil;
        if (UseReleased[slot] and UseReleased[slot] ~= name) then UseReleased[slot] = nil; end
        local lock = UseLock[slot];
        if (lock) then
            if (lock.Area ~= area) then use_unlock(slot, true);
            elseif (name ~= lock.Item and (os.clock() - lock.At) > 3) then use_unlock(slot, false); end
        elseif (name and UseItems[name] and UseReleased[slot] ~= name) then
            use_lock(slot, name);
        end
    end
end

---------------------------------------------------------------------------
-- Handlers
---------------------------------------------------------------------------
local function handlers()
    profile.HandleDefault = function()
        guard();
        -- a mode value that lost what it needs (subjob changed) drops to its fallback
        for _, m in ipairs(R.modes or {}) do
            local v = mode_value(m.key);
            if (v and v.needs and v.fallback and not test(v.needs, { player = gData.GetPlayer() })) then
                if (not State.warned) then
                    State.warned = true;
                    msg(('%s lost what it needs: %s.'):format(v.label or v.key, v.fallback));
                    set_mode(m, v.fallback, true);
                end
            else
                State.warned = false;
            end
        end
        if (Borrowed) then
            Borrowed = false;
            for _, m in ipairs(R.modes or {}) do
                local v = mode_value(m.key);
                local items = v and v.set and set_items(v.set);
                if (items) then gFunc.EquipSet(items); end
            end
        end
        local st = gData.GetPlayer().Status;
        run((st == 'Engaged') and 'engaged' or ((st == 'Resting') and 'resting' or 'idle'), nil);
        Notes = {};
    end
    profile.HandleAbility = function() run('ability', gData.GetAction()); Notes = {}; end
    profile.HandleItem = function() run('item', gData.GetAction()); Notes = {}; end
    profile.HandlePrecast = function() guard(); run('precast', gData.GetAction()); Notes = {}; end
    profile.HandleMidcast = function()
        guard();
        local a = gData.GetAction();
        Notes = {};
        run('midcast', a);
        report(a);
    end
    profile.HandlePreshot = function() run('preshot', gData.GetAction()); Notes = {}; end
    profile.HandleMidshot = function() run('midshot', gData.GetAction()); Notes = {}; end
    profile.HandleWeaponskill = function() run('weaponskill', gData.GetAction()); Notes = {}; end

    profile.HandleCommand = function(args)
        local cmd = args[1] and args[1]:lower() or '';
        local arg = args[2] and args[2]:lower() or nil;
        if (cmd == 'warp') then
            use_unlock('Ring2', false); UseReleased.Ring2 = nil;
            gFunc.ForceEquip('Ring2', 'Warp Ring'); use_lock('Ring2', 'Warp Ring');
            return;
        end
        if (cmd == 'unlock') then for slot in pairs(UseLock) do use_unlock(slot, true); end return; end
        for _, t in ipairs(R.toggles or {}) do
            if (has(t.cmd, cmd)) then
                State.toggles[t.key] = on_off(arg, State.toggles[t.key]);
                if (not t.silent) then msg(('%s: %s'):format(t.label or t.key, State.toggles[t.key] and 'ON' or 'off')); end
                return;
            end
            if (t.set_cmd and t.set_cmd[cmd] ~= nil) then State.toggles[t.key] = t.set_cmd[cmd]; return; end
        end
        for _, m in ipairs(R.modes or {}) do
            local key = m.alias and m.alias[cmd] or cmd;
            if (set_mode(m, key)) then return; end
            if (has(m.cmd, cmd)) then
                if (arg) then
                    if (not set_mode(m, m.alias and m.alias[arg] or arg)) then msg('No such value: ' .. arg); end
                else
                    -- the next value it can take
                    local cur = State.modes[m.key];
                    for i, v in ipairs(m.values) do
                        if (v.key == cur) then
                            for j = 1, #m.values do
                                local n = m.values[((i - 1 + j) % #m.values) + 1];
                                if (not n.needs or test(n.needs, { player = gData.GetPlayer() })) then set_mode(m, n.key); break; end
                            end
                            break;
                        end
                    end
                end
                return;
            end
        end
        if (cmd == 'group' and arg) then
            if (R.group_of[arg]) then
                State.groups_off[arg] = not on_off(args[3] and args[3]:lower(), not State.groups_off[arg]);
                msg(('Rules %s: %s'):format(R.group_of[arg].label or arg, State.groups_off[arg] and 'off' or 'ON'));
            end
            return;
        end
        if (cmd == 'set' and args[2] and R.sets[args[2]]) then gFunc.ForceEquipSet(R.sets[args[2]].items); return; end
        if (cmd == 'gbstatus' or cmd == 'status') then
            local parts = {};
            for _, m in ipairs(R.modes or {}) do parts[#parts + 1] = (m.label or m.key) .. ' ' .. tostring(State.modes[m.key]); end
            for _, t in ipairs(R.toggles or {}) do parts[#parts + 1] = (t.label or t.key) .. (State.toggles[t.key] and ' ON' or ' off'); end
            msg(table.concat(parts, '  '));
            return;
        end
    end
end

---------------------------------------------------------------------------
-- Load: the rules, or the job's own profile
---------------------------------------------------------------------------
local function job_abbr()
    local p = gData.GetPlayer();
    return p and p.MainJob or nil;
end

local function use_fallback(job, why)
    local path = char_dir() .. job .. '.lua';
    local f, err = loadfile(path);
    if (not f) then msg(('No rules (%s) and the job profile did not load: %s'):format(why, tostring(err))); return; end
    local ok, P = pcall(f);
    if (not ok or type(P) ~= 'table') then msg('The job profile did not load: ' .. tostring(P)); return; end
    Fallback = P;
    for k, v in pairs(P) do profile[k] = v; end
    if (why ~= 'switched off') then msg(('%s: the job profile is running (%s).'):format(job, why)); end
    if (type(P.OnLoad) == 'function') then P.OnLoad(); end
end

profile.OnLoad = function()
    local job = job_abbr();
    if (job == nil) then return; end
    local sw = load_data(char_dir() .. 'builder\\switch.lua') or {};
    if (sw[job] ~= 'builder') then return use_fallback(job, 'switched off'); end
    local t, err = load_data(char_dir() .. 'builder\\' .. job .. '.rules.lua');
    if (t == nil) then return use_fallback(job, 'rules file: ' .. tostring(err)); end
    local bad = validate(t, job);
    if (bad) then return use_fallback(job, bad); end
    R = t;
    R.group_of = {};
    for _, g in ipairs(R.groups or {}) do R.group_of[g.key] = g; end
    for name, s in pairs(R.sets) do profile.Sets[name] = s.items; end
    for _, tg in ipairs(R.toggles or {}) do State.toggles[tg.key] = tg.default == true; end
    for _, m in ipairs(R.modes or {}) do State.modes[m.key] = m.default or (m.values[1] and m.values[1].key); end
    for k, v in pairs(R.settings or {}) do gSettings[k] = v; end
    handlers();
    msg(('%s: %d rules, %d sets.'):format(job, #R.rules, (function () local n = 0; for _ in pairs(R.sets) do n = n + 1; end return n; end)()));
end

profile.OnUnload = function()
    if (Fallback and type(Fallback.OnUnload) == 'function') then Fallback.OnUnload(); end
end

-- (study build) the pieces the offline harness checks
profile._gb = { validate = validate, families = families, state = State, load_data = load_data };

return profile
