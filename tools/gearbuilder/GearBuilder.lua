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
local State = { toggles = {}, modes = {}, texts = {}, groups_off = {}, tag = {}, until_ = {} }
local Borrowed = false     -- a cast moved the weapons: the next default puts the mode's back
local Saved = nil          -- (a rule with save_weapons) the weapons held before it: the next default puts them back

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
    preshot = 1, midshot = 1, item = 1, pet = 1, command = 1 };   -- (command: run by a mode / toggle / text's apply group)
local COND = { toggle = 1, mode = 1, mode_tag = 1, buff = 1, mpp = 1, hpp = 1, tp = 1, status = 1, subjob = 1,
    worn = 1, dist = 1, obi = 1, name = 1, name_has = 1, new_target = 1, family = 1, skill = 1, type = 1, element = 1, pet = 1,
    text = 1, buff_sum = 1, time = 1, target = 1,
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
    if (type(v) == 'table' and type(v.text) == 'string') then return nil; end   -- (the item a text value names, e.g. the jug)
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
    if (k == 'toggle') then
        -- (a timed toggle, the Honor March hold: on for its seconds, then off by itself)
        if (State.until_[c.key] and os.clock() >= State.until_[c.key]) then State.toggles[c.key] = false; State.until_[c.key] = nil; end
        return (State.toggles[c.key] == true) == (c.is ~= false);
    end
    if (k == 'mode') then return State.modes[c.key] == c.is; end
    if (k == 'text') then local v = State.texts[c.key]; return (c.is == nil and v ~= nil) or (c.is ~= nil and v == c.is) or (c.is == false and v == nil); end
    if (k == 'mode_tag') then local v = mode_value(c.key); return v ~= nil and has(v.tags, c.tag); end
    if (k == 'buff') then return buff(c.name) == (c.is ~= false); end
    if (k == 'buff_sum') then
        -- an estimate from buffs, e.g. magic haste: Haste 15, Embrava 10, Haste Samba 5, 7 a March
        local n = 0;
        for _, x in ipairs(c.parts or {}) do
            local cnt = gData.GetBuffCount(x.name);
            if (x.each) then n = n + x.v * cnt; elseif (cnt > 0) then n = n + x.v; end
        end
        return cmp(n, c.op, c.v);
    end
    if (k == 'time') then
        -- the game hour in [from, to); a span past midnight (17 to 7) wraps
        local t = gData.GetEnvironment().Time;
        if (t == nil) then return false; end
        if (c.from <= c.to) then return t >= c.from and t < c.to; end
        return t >= c.from or t < c.to;
    end
    local p = X.player;
    if (k == 'mpp') then return cmp(p.MPP, c.op, c.v); end
    if (k == 'hpp') then return cmp(p.HPP, c.op, c.v); end
    if (k == 'tp') then return cmp(p.TP, c.op, c.v); end
    if (k == 'status') then return p.Status == c.is; end
    if (k == 'subjob') then return has(c.any, p.SubJob); end
    if (k == 'worn') then
        if (c.slot == 'either') then return worn('Main') == c.item or worn('Sub') == c.item; end
        if (c.item == false) then return worn(c.slot) == nil; end   -- (the slot is empty)
        if (c.any) then return has(c.any, worn(c.slot)); end        -- (one of a list: any shield)
        return worn(c.slot) == c.item;
    end
    if (k == 'target') then
        -- (Composure's bonus) the spell's target is another player, not you
        local t = gData.GetActionTarget();
        if (t == nil) then return false; end
        local me;
        if (AshitaCore.GetMemoryManager) then me = AshitaCore:GetMemoryManager():GetParty():GetMemberTargetIndex(0); end
        return (t.Index ~= me) == (c.is ~= 'self');
    end
    local a = X.action;
    if (k == 'name') then return a ~= nil and (a.Name == c.is or has(c.any, a.Name)); end
    if (k == 'new_target') then
        -- (Treasure Hunter tag) the first c.v seconds on a target: a new target starts the clock; idle clears it
        local t = gData.GetTarget and gData.GetTarget();
        if (t == nil) then return false; end
        local id = t.Id or t.Index or t.Name;
        if (State.tag.target ~= id) then State.tag.target = id; State.tag.since = os.clock(); end
        return (os.clock() - State.tag.since) < (c.v or 6);
    end
    if (k == 'name_has') then
        if (a == nil or a.Name == nil) then return false; end
        local nm = tostring(a.Name);
        if (c.at == 'start') then return nm:sub(1, #c.is) == c.is; end
        if (c.at == 'end') then return #nm >= #c.is and nm:sub(-#c.is) == c.is; end
        return nm:find(c.is, 1, true) ~= nil;
    end
    if (k == 'family') then return a ~= nil and families(a.Name)[c.is] == true; end
    if (k == 'skill') then return a ~= nil and a.Skill == c.is; end
    if (k == 'type') then return a ~= nil and a.Type ~= nil and tostring(a.Type):find(c.is, 1, true) ~= nil; end
    if (k == 'element') then return a ~= nil and a.Element == c.is; end
    if (k == 'dist') then
        local t = gData.GetActionTarget();
        return t ~= nil and cmp(t.Distance, c.op, c.v);
    end
    if (k == 'obi') then
        local el = c.el or (a and a.Element);   -- (el: a fixed element, the enspell's or a weapon skill's)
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
        return pet ~= nil and (c.name == nil or pet.Name == c.name) and (c.status == nil or pet.Status == c.status);
    end
    return false;
end

local function set_items(s)
    local items = (type(s) == 'table') and s or (R.sets[s] and R.sets[s].items);
    if (items == nil) then return nil; end
    -- an item named by a text value (the jug): the value now, or the slot left alone while it is empty
    local out;
    for slot, v in pairs(items) do
        if (type(v) == 'table' and v.text) then
            if (out == nil) then out = {}; for k, x in pairs(items) do out[k] = x; end end
            out[slot] = State.texts[v.text];
        end
    end
    return out or items;
end

local Notes = {};

-- one pass: every rule whose WHEN has this moment, in order
local WEAPON_SLOTS = { Main = 1, Sub = 1, Range = 1 };
-- slots a toggle holds (Hoxne Ampulla): while it is on, or its item is in the slot, no set swaps that slot
local function held_slots()
    local h;
    for _, t in ipairs(R.toggles or {}) do
        if (t.lock) then
            for slot, item in pairs(t.lock) do
                if (State.toggles[t.key] or (t.worn_on and worn(slot) == item)) then h = h or {}; h[slot] = true; end
            end
        end
    end
    return h;
end
local function equip_items(items, keep, force)
    local h = held_slots();
    if (h) then
        local s, any = {}, false;
        for k, v in pairs(items) do if (not h[k]) then s[k] = v; any = true; end end
        if (not any) then return; end
        items = s;
    end
    if (force) then gFunc.ForceEquipSet(items); return; end
    if (not keep) then gFunc.EquipSet(items); return; end
    local s, any = {}, false;
    for k, v in pairs(items) do if (not WEAPON_SLOTS[k]) then s[k] = v; any = true; end end
    if (any) then gFunc.EquipSet(s); end
end
local lock_guard;
local keeper_cmd;
local function run(moment, action, only)   -- (only: a group's rules, forced on: a mode / toggle / text's apply)
    if (only == nil) then lock_guard(); end
    local X = { player = gData.GetPlayer(), action = action };
    -- (options.keep_weapons_engaged) while engaged, a cast's sets never change the weapons (a Cure would drop TP)
    local keep = R.options ~= nil and R.options.keep_weapons_engaged == true and (moment == 'precast' or moment == 'midcast')
        and X.player ~= nil and X.player.Status == 'Engaged';
    local fired = {};
    local skip = profile._gb.on_skip;   -- (Try it) why a rule of this moment did not fire; nil in play
    for _, r in ipairs(R.rules) do
        local g = r.group and R.group_of[r.group];
        local live = r.off ~= true and not (g and State.groups_off[g.key]) and not (g and g.pick == 'first' and fired[g.key])
            and (only == nil or r.group == only);
        if (skip and not live and has(r.when, moment)) then
            skip(r, (r.off == true) and { 'off' } or ((g and State.groups_off[g.key]) and { 'group_off', g.key } or { 'group_done', g.key }));
        end
        if (live and has(r.when, moment)) then
            local ok = true;
            for i, c in ipairs(r.match or {}) do if (not test(c, X)) then ok = false; if (skip) then skip(r, { 'match', i }); end break; end end
            if (ok) then for i, c in ipairs(r.cond or {}) do if (not test(c, X)) then ok = false; if (skip) then skip(r, { 'cond', i }); end break; end end end
            if (ok) then
                if (g) then fired[g.key] = true; end
                if (profile._gb.on_rule) then profile._gb.on_rule(r); end
                if (r.save_weapons and Saved == nil) then
                    -- what is held now, augment paths taken from the weapon sets (GetEquipment gives names only)
                    Saved = {};
                    for _, slot in ipairs({ 'Main', 'Sub' }) do
                        local nm = worn(slot);
                        local it = nm;
                        for _, m in ipairs(R.modes or {}) do for _, v in ipairs(m.values) do
                            local si = v.set and R.sets[v.set] and R.sets[v.set].items[slot];
                            if (type(si) == 'table' and si.Name == nm) then it = si; end
                        end end
                        Saved[slot] = it;
                    end
                end
                if (r.weapons) then
                    local ws = (r.weapons == 'mode') and set_items((mode_value(r.mode or 'Stance') or {}).set) or set_items(r.weapons);
                    if (ws) then equip_items(ws, false, only ~= nil); end
                    if (r.borrow) then Borrowed = true; end
                end
                for _, s in ipairs(r.equip or {}) do
                    local items = set_items(s);
                    if (items) then equip_items(items, keep, only ~= nil); end
                end
                if (r.note) then Notes[#Notes + 1] = r.note; end
            end
        end
    end
end

local function msg(text) print(chat.header('Builder'):append(chat.message(text))); end

local function job_abbr()
    local p = gData.GetPlayer();
    return p and p.MainJob or nil;
end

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
            if (m.apply) then run('command', nil, m.apply); end
            if (not quiet) then msg(('%s: %s'):format(m.label or m.key, v.label or v.key)); end
            return true;
        end
    end
    return false;
end

---------------------------------------------------------------------------
-- Keepers (PUP maneuvers): one press casts the first ability on the current list whose buff is short; the list,
-- one per value of a mode, can be retuned by command for the session
---------------------------------------------------------------------------
local function keeper_list(kp)
    State.keep = State.keep or {};
    local m = kp.mode and State.modes[kp.mode] or 'all';
    if (State.keep[kp.key .. '/' .. m] == nil) then
        local l = {};
        for _, e in ipairs((kp.lists or {})[m] or {}) do l[#l + 1] = { e[1], e[2] }; end
        State.keep[kp.key .. '/' .. m] = l;
    end
    return State.keep[kp.key .. '/' .. m], m;
end
local function keeper_text(l)
    if (#l == 0) then return 'none'; end
    local p = {};
    for _, e in ipairs(l) do p[#p + 1] = e[1] .. ' x' .. e[2]; end
    return table.concat(p, ', ');
end
keeper_cmd = function (kp, args)
    local l, m = keeper_list(kp);
    local arg = args[2] and args[2]:lower();
    if (arg == nil) then
        if (kp.blocked and gData.GetBuffCount(kp.blocked.buff) > 0) then msg(kp.blocked.text or 'Blocked.'); return; end
        for _, e in ipairs(l) do
            local n = kp.names[e[1]];
            if (n and gData.GetBuffCount(n.buff) < e[2]) then
                local ja = tostring(n.ja):gsub('["<>]', '');
                AshitaCore:GetChatManager():QueueCommand(1, '/ja "' .. ja .. '" <me>');
                return;
            end
        end
        msg(('%s already match %s: %s'):format(kp.label or kp.key, m, keeper_text(l)));
        return;
    end
    if (arg == 'show') then msg(('%s %s: %s'):format(m, kp.label or kp.key, keeper_text(l))); return; end
    local el = kp.alias and kp.alias[arg];
    for k in pairs(kp.names) do if (k:lower() == arg) then el = k; end end
    local n = tonumber(args[3]);
    if (args[3] and args[3]:lower() == 'off') then n = 0; end
    if (not el or not n or n < 0 or n > (kp.max or 3)) then msg(('%s <name> <0-%d>'):format(kp.cmd[1], kp.max or 3)); return; end
    local others = 0;
    for _, e in ipairs(l) do if (e[1] ~= el) then others = others + e[2]; end end
    if (others + n > (kp.max or 3)) then msg(('%s x%d would need %d; only %d can be held.'):format(el, n, others + n, kp.max or 3)); return; end
    local done = false;
    for i, e in ipairs(l) do
        if (e[1] == el) then if (n == 0) then table.remove(l, i); else e[2] = n; end done = true; break; end
    end
    if (not done and n > 0) then l[#l + 1] = { el, n }; end
    msg(('%s %s: %s'):format(m, kp.label or kp.key, keeper_text(l)));
end

local function on_off(arg, cur, words)
    if (arg == 'on') then return true; end
    if (arg == 'off') then return false; end
    if (words and arg and words[arg] ~= nil) then return words[arg]; end   -- (a toggle's own words: hybrid dt / normal)
    return not cur;
end

-- a toggle changed: its slot lock (Ampulla: put on once, never again, since a fresh equip ends its enchant; the slot
-- shut), off opens it and puts unlock_to on
local LockOffAt = {};
local function toggled(t, was)
    local now = State.toggles[t.key];
    if (t.lock and (now ~= was or t.each_time)) then   -- (each_time: off again still puts unlock_to on)
        for slot, item in pairs(t.lock) do
            if (now) then
                if (worn(slot) ~= item) then gFunc.Enable(slot); gFunc.ForceEquip(slot, item); end
                gFunc.Disable(slot);
            else
                gFunc.Enable(slot);
            end
        end
        if (not now) then
            LockOffAt[t.key] = os.time();
            for slot, item in pairs(t.unlock_to or {}) do gFunc.ForceEquip(slot, item); end
        end
    end
    if (t.apply and now ~= was) then run('command', nil, t.apply); end
    if (not t.silent) then msg(('%s: %s'):format(t.label or t.key, now and 'ON' or 'off')); end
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
-- every event: a lock toggle that is on keeps its slot shut (a reload or /lac enable could open it); with worn_on,
-- its item found in the slot turns it on (not within worn_on seconds of turning it off)
lock_guard = function ()
    for _, t in ipairs(R.toggles or {}) do
        if (t.lock) then
            if (not State.toggles[t.key] and t.worn_on) then
                local all = true;
                for slot, item in pairs(t.lock) do if (worn(slot) ~= item) then all = false; end end
                if (all and (os.time() - (LockOffAt[t.key] or 0)) > t.worn_on) then
                    State.toggles[t.key] = true;
                    msg(('%s: ON (found worn)'):format(t.label or t.key));
                end
            end
            if (State.toggles[t.key]) then for slot in pairs(t.lock) do gFunc.Disable(slot); end end
        end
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
-- What is worn, as LuAshitacast writes it (augments exact), for Full UI's "Save as set" (/lac fwd gbcapture):
-- builder\worn.lua, data only. Full UI reads it and asks for a name and tags.
---------------------------------------------------------------------------
local function q(s) return "'" .. tostring(s):gsub('\\', '\\\\'):gsub("'", "\\'") .. "'"; end
-- (tray tiles) the toggles' and modes' state for Full UI's tiles: builder\state.lua, written on /lac fwd gbstate only
-- (the tiles ask after a tap: a file write per command otherwise)
local function write_state()
    local out = { 'return { at = ' .. os.time() .. ', job = ' .. q(job_abbr() or '') .. ', toggles = {' };
    for _, t in ipairs(R and R.toggles or {}) do out[#out + 1] = ('  [%s] = %s,'):format(q(t.key), State.toggles[t.key] and 'true' or 'false'); end
    out[#out + 1] = '}, modes = {';
    for _, m in ipairs(R and R.modes or {}) do
        if (State.modes[m.key] ~= nil) then out[#out + 1] = ('  [%s] = %s,'):format(q(m.key), q(tostring(State.modes[m.key]))); end
    end
    out[#out + 1] = '} }';
    local f = io.open(char_dir() .. 'builder\\state.lua', 'w');
    if (f == nil) then return; end
    f:write(table.concat(out, '\n'), '\n');
    f:close();
end

local function capture()
    if (gData.GetCurrentSet == nil) then return msg('This LuAshitacast cannot read what is worn.'); end
    local ok, set = pcall(gData.GetCurrentSet);
    if (not ok or type(set) ~= 'table') then return msg('Could not read what is worn.'); end
    local out = { 'return { at = ' .. os.time() .. ', job = ' .. q(job_abbr() or '') .. ', items = {' };
    for slot, v in pairs(set) do
        if (type(v) == 'string') then out[#out + 1] = ('  %s = %s,'):format(slot, q(v));
        elseif (type(v) == 'table' and v.Name) then
            local aug = '';
            if (type(v.Augment) == 'string') then aug = ', Augment = ' .. q(v.Augment);
            elseif (type(v.Augment) == 'table') then
                local a = {};
                for _, x in ipairs(v.Augment) do a[#a + 1] = q(x); end
                aug = ', Augment = { ' .. table.concat(a, ', ') .. ' }';
            end
            out[#out + 1] = ('  %s = { Name = %s%s },'):format(slot, q(v.Name), aug);
        end
    end
    out[#out + 1] = '} }';
    local f = io.open(char_dir() .. 'builder\\worn.lua', 'w');
    if (f == nil) then return msg('Could not write builder\\worn.lua.'); end
    f:write(table.concat(out, '\n'), '\n');
    f:close();
    msg('What you wear is ready to save as a set.');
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
        if (Saved) then local s = Saved; Saved = nil; gFunc.ForceEquipSet(s); end
        if (Borrowed) then
            Borrowed = false;
            for _, m in ipairs(R.modes or {}) do
                local v = mode_value(m.key);
                local items = v and v.set and set_items(v.set);
                if (items) then gFunc.EquipSet(items); end
            end
        end
        -- the pet is acting (a Ready move): the pet rules alone, when the file has any
        local pa = R.has_pet and gData.GetPetAction and gData.GetPetAction();
        if (pa) then run('pet', pa); Notes = {}; return; end
        local st = gData.GetPlayer().Status;
        if (st ~= 'Engaged') then State.tag.target = nil; end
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
                local was = State.toggles[t.key];
                if (t.timer) then
                    -- a hold: every use turns it on for t.timer seconds (again from now)
                    State.toggles[t.key] = true; State.until_[t.key] = os.clock() + t.timer;
                    if (t.apply) then run('command', nil, t.apply); end
                    return;
                end
                State.toggles[t.key] = on_off((t.args ~= false) and arg or nil, was, t.words);   -- (args = false: every use flips it)
                toggled(t, was);
                return;
            end
            if (t.set_cmd and t.set_cmd[cmd] ~= nil) then State.toggles[t.key] = t.set_cmd[cmd]; return; end
        end
        for _, kp in ipairs(R.keepers or {}) do
            if (has(kp.cmd, cmd)) then return keeper_cmd(kp, args); end
        end
        for _, x in ipairs(R.texts or {}) do
            if (has(x.cmd, cmd)) then
                local v = table.concat(args, ' ', 2);
                if (v == '') then msg(('%s: %s'):format(x.label or x.key, tostring(State.texts[x.key] or 'none'))); return; end
                if (has(x.clear, v:lower())) then v = nil; end
                State.texts[x.key] = v;
                if (v and x.apply) then run('command', nil, x.apply); end
                msg(('%s: %s'):format(x.label or x.key, tostring(v or 'none')));
                return;
            end
        end
        for _, m in ipairs(R.modes or {}) do
            local key = m.alias and m.alias[cmd] or cmd;
            if (m.bare ~= false and set_mode(m, key)) then
                -- (a value's arg_cmd: its second word runs as that command, "tauret kraken" as "sub kraken")
                for _, v in ipairs(m.values) do
                    if (v.key == key and v.arg_cmd and args[2]) then
                        local rest = { v.arg_cmd };
                        for i = 2, #args do rest[#rest + 1] = args[i]; end
                        profile.HandleCommand(rest);
                    end
                end
                return;
            end   -- (bare = false: a value is not a command of its own)
            if (has(m.cmd, cmd)) then
                local known = false;
                if (arg) then
                    local want = m.alias and m.alias[arg] or arg;
                    for _, v in ipairs(m.values) do if (v.key:lower() == want:lower()) then want = v.key; known = true; end end
                    if (known) then set_mode(m, want); elseif (m.loose ~= 'next') then msg('No such value: ' .. arg); end
                end
                if (not arg and m.cycle == false) then
                    msg(('%s: %s'):format(m.label or m.key, tostring(State.modes[m.key])));
                elseif (not known and (arg == nil or m.loose == 'next')) then
                    -- the next value it can take (none yet: the first)
                    local cur = State.modes[m.key];
                    local found = false;
                    for _, v in ipairs(m.values) do if (v.key == cur) then found = true; end end
                    if (not found) then cur = nil; set_mode(m, m.values[1].key); end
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
        if (cmd == 'mode' and arg) then
            for _, m in ipairs(R.modes or {}) do
                if (m.key:lower() == arg) then
                    local want = args[3] and args[3]:lower();
                    local cur = State.modes[m.key];
                    for i, v in ipairs(m.values) do
                        if (want and v.key:lower() == want) then set_mode(m, v.key); return; end
                        if (not want and v.key == cur) then set_mode(m, m.values[i % #m.values + 1].key); return; end
                    end
                    return;
                end
            end
            return;
        end
        if (cmd == 'toggle' and arg) then
            for _, t in ipairs(R.toggles or {}) do
                if (t.key:lower() == arg) then
                    local was = State.toggles[t.key];
                    State.toggles[t.key] = on_off(args[3] and args[3]:lower(), was, t.words);
                    toggled(t, was);
                    return;
                end
            end
            return;
        end
        if (cmd == 'group' and arg) then
            if (R.group_of[arg]) then
                State.groups_off[arg] = not on_off(args[3] and args[3]:lower(), not State.groups_off[arg]);
                msg(('Rules %s: %s'):format(R.group_of[arg].label or arg, State.groups_off[arg] and 'off' or 'ON'));
            end
            return;
        end
        if (cmd == 'set' and args[2] and R.sets[args[2]]) then gFunc.ForceEquipSet(R.sets[args[2]].items); return; end
        if (cmd == 'gbcapture') then return capture(); end
        if (cmd == 'gbstate') then return write_state(); end
        if (cmd == 'gbreload') then return profile.OnLoad(); end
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
    for _, tg in ipairs(R.toggles or {}) do
        State.toggles[tg.key] = tg.default == true;
        if (tg.lock and tg.default == true) then for slot, item in pairs(tg.lock) do gFunc.ForceEquip(slot, item); gFunc.Disable(slot); end end
    end
    for _, x in ipairs(R.texts or {}) do State.texts[x.key] = x.default; end
    for _, r in ipairs(R.rules) do if (has(r.when, 'pet')) then R.has_pet = true; end end
    for _, m in ipairs(R.modes or {}) do State.modes[m.key] = m.default or (m.values[1] and m.values[1].key); end
    for k, v in pairs(R.settings or {}) do gSettings[k] = v; end
    -- key binds the job wants while it runs (only /bind and /unbind: a rules file sends nothing else)
    for _, b in ipairs(R.binds or {}) do
        if (type(b) == 'string' and (b:find('^/bind ') or b:find('^/unbind ')) and AshitaCore.GetChatManager) then AshitaCore:GetChatManager():QueueCommand(1, b); end
    end
    handlers();
    msg(('%s: %d rules, %d sets.'):format(job, #R.rules, (function () local n = 0; for _ in pairs(R.sets) do n = n + 1; end return n; end)()));
end

profile.OnUnload = function()
    for _, b in ipairs(R and R.unbinds or {}) do
        if (type(b) == 'string' and b:find('^/unbind ') and AshitaCore.GetChatManager) then AshitaCore:GetChatManager():QueueCommand(1, b); end
    end
    for _, t in ipairs(R and R.toggles or {}) do for slot in pairs(t.lock or {}) do gFunc.Enable(slot); end end
    if (Fallback and type(Fallback.OnUnload) == 'function') then Fallback.OnUnload(); end
end

-- (study build) the pieces the offline harness checks
profile._gb = { validate = validate, families = families, state = State, load_data = load_data };

return profile
