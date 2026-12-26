--[[
  xi_usable -- what the character in front of you can use right now (addons/libs/xi_usable.lua; Onzozo 2026-12-25:
  "make the job bands more friendly for leveling up. Like so many buttons that are useless"). xi_band asks it for
  every page, so all the bands show the same thing: only what works at this level, and more as you level.

    V.pages(K, pages, st) -> pages    a band's spec pages (K.spec_page) with what you cannot use taken out:
        abilities, spells and weapon skills you do not have; a spell or ability whose tier is still too high
        becomes the best tier you have (Cure IV -> Cure II); LuAshitacast tiles when this character has no
        profile for the job, or does not own the tile's item. What is left closes up, no holes. While leveling,
        short pages share one page, and the main and sub job's other abilities and spells follow in a MORE page.
        A page you edited yourself (xi_layout), and a page a band draws by hand, are left as they are.
    V.row(K, specs, st) -> specs      the same for one row, for a band that draws its own page
    V.leveling() -> bool              under level 99 (level sync too), or no LuAshitacast profile for this job
    V.other_ws(have, max)             adds the weapon skills in hand that a band's list does not name
    V.cfg.status / V.cfg.all          the switches back, saved per character:
        /bands status on | off        the Status box beside the tiles (off)
        /bands all on | off           every button, usable or not, as before (off)
        /bands gear on | off          the worn gear beside the tiles in the Matte black look (off there)

  Specs may say: prof = true (needs the LuAshitacast profile), own = 'Naegling' (or a lac tile's item: owned),
  hint = true (a message, not a button: not while leveling), always = true (never taken out).
  Nothing moves under a finger: answers are kept while the screen is touched. Until the game has told the level,
  everything counts as usable.
--]]

require('common');
local imgui = require('imgui');
local U = require('xi_util');

local V = { cfg = { status = false, all = false, gear = false } };

---------------------------------------------------------------------------
-- The switches, saved per character by Ashita's settings library
---------------------------------------------------------------------------
local okset, settings = pcall(require, 'settings');
if (not okset or type(settings) ~= 'table') then settings = nil; end
if (settings ~= nil) then
    local ok, s = pcall(settings.load, { status = false, all = false, gear = false }, 'bands');
    if (ok and type(s) == 'table') then V.cfg = s; end
    pcall(settings.register, 'bands', 'xi_usable_update', function (s) if (type(s) == 'table') then V.cfg = s; end end);
end
function V.set(key, on)
    V.cfg[key] = on == true;
    if (settings ~= nil) then pcall(settings.save, 'bands'); end
end

---------------------------------------------------------------------------
-- The game's answers, asked about once a second and never while the screen is touched
---------------------------------------------------------------------------
local memo, memo_at, memo_key, quiet_since = {}, -10, nil, nil;
local info = { job = 0, sub = 0, level = 0, sublevel = 0 };

local function ask(kind, name)
    if (kind == 'ja') then return U.knows(name); end
    if (kind == 'ma') then return U.can_cast(name) == true; end
    if (kind == 'ws') then return U.has_ws(name); end
    return true;
end
local function count_true(m) local n = 0; for k, v in pairs(m) do if (v and k:sub(1, 3) == 'ja|') then n = n + 1; end end return n; end

local function refresh()
    local now = os.clock();
    if (now - memo_at < 1.0) then return; end
    if (memo_at > 0 and (imgui.IsMouseDown(0) == true or imgui.IsMouseReleased(0) == true)) then return; end
    memo_at = now;
    local mj, sj, ml, sl = U.levels();
    if (ml <= 0 or mj <= 0) then return; end   -- zoning, or not in yet: what we had
    info.job, info.sub, info.level, info.sublevel = mj, sj, ml, sl;
    local key = ('%d/%d/%d/%d'):format(mj, sj, ml, sl);
    local new = {};
    for k in pairs(memo) do
        local kind, name = k:match('^(%a+)|(.*)$');
        new[k] = ask(kind, name);
    end
    -- the same job and level, and every ability gone at once: the game is between zones. Keep the old answers a while.
    if (key == memo_key and count_true(memo) > 0 and count_true(new) == 0) then
        quiet_since = quiet_since or now;
        if (now - quiet_since < 30) then return; end
    else
        quiet_since = nil;
    end
    memo, memo_key = new, key;
    V.ws_cache = nil;
end
function V.can(kind, name)
    if (info.level <= 0) then return true; end
    local k = kind .. '|' .. name;
    if (memo[k] == nil) then memo[k] = ask(kind, name) == true; end
    return memo[k];
end
function V.forget() memo, memo_at, memo_key, quiet_since, V.ws_cache = {}, -10, nil, nil, nil; info.level = 0; V.prof, V.bag = nil, nil; end
function V.info() refresh(); return info; end

---------------------------------------------------------------------------
-- LuAshitacast: is there a profile for this character and job? Is the item anywhere in the bags?
---------------------------------------------------------------------------
local function exists(path)
    local ok, r = pcall(function () return ashita.fs.exists(path); end);
    if (ok and r == true) then return true; end
    local f = io.open(path, 'rb');
    if (f ~= nil) then f:close(); return true; end
    return false;
end
-- true / false, or nil when it cannot be told (then the tiles stay)
function V.profile()
    local now = os.clock();
    local job = U.job_abbr(info.job);
    if (V.prof ~= nil and V.prof.job == job and now - V.prof.at < 10) then return V.prof.has; end
    local has = nil;
    pcall(function ()
        local party = AshitaCore:GetMemoryManager():GetParty();
        local name, id = U.clean(party:GetMemberName(0)), party:GetMemberServerId(0);
        local root = AshitaCore:GetInstallPath();
        if (job == nil or type(root) ~= 'string' or name == nil or name == '' or (id or 0) == 0) then return; end
        if (not root:match('[/\\]$')) then root = root .. '/'; end
        has = exists(('%sconfig/addons/luashitacast/%s_%d/%s.lua'):format(root, name, id, job));
    end);
    if (has == nil and V.prof ~= nil and V.prof.job == job) then has = V.prof.has; end
    V.prof = { job = job, at = now, has = has };
    return has;
end

-- every bag (0 to 16), read every 10 seconds; an empty reading tells nothing
function V.owns(name)
    local now = os.clock();
    if (V.bag == nil or now - V.bag.at > 10) then
        local have, n = {}, 0;
        pcall(function ()
            local inv = AshitaCore:GetMemoryManager():GetInventory();
            for bag = 0, 16 do
                for i = 1, inv:GetContainerCountMax(bag) or 0 do
                    local it = inv:GetContainerItem(bag, i);
                    if (it ~= nil and it.Id ~= 0 and it.Id ~= 65535) then
                        local nm = U.item_name(it.Id);
                        if (nm ~= nil) then have[nm] = true; n = n + 1; end
                    end
                end
            end
        end);
        V.bag = { at = now, have = have, n = n };
    end
    if (V.bag.n == 0) then return true; end
    return V.bag.have[name] == true;
end

function V.leveling()
    refresh();
    if (V.cfg.all or info.level <= 0) then return false; end
    return info.level < 99 or V.profile() == false;
end

---------------------------------------------------------------------------
-- Tiers: the best one you have under a tile's own
---------------------------------------------------------------------------
local ROMAN = { 'I', 'II', 'III', 'IV', 'V', 'VI', 'VII', 'VIII' };
local RANK = {}; for i, r in ipairs(ROMAN) do RANK[r] = i; end
local NIN = { San = 'Ni', Ni = 'Ichi' };
-- the next tier down by name, or nil: 'Cure IV' -> 'Cure III', 'Utsusemi: Ni' -> 'Utsusemi: Ichi'
function V.lower(name)
    local base, tier = name:match('^(.-) ([IVX]+)$');
    if (base ~= nil and RANK[tier] ~= nil and RANK[tier] > 1) then
        return RANK[tier] == 2 and base or (base .. ' ' .. ROMAN[RANK[tier] - 1]);
    end
    local nb, nt = name:match('^(.-: )(%a+)$');
    if (nb ~= nil and NIN[nt] ~= nil) then return nb .. NIN[nt]; end
    if (name == 'Arise') then return 'Raise III'; end
    if (name == 'Blade Madrigal') then return 'Sword Madrigal'; end
    if (name == 'Victory March') then return 'Advancing March'; end
    if (name == 'Carnage Elegy') then return 'Battlefield Elegy'; end
    return nil;
end

-- pet commands by the level the job learns them (the game's own ability flags do not cover them)
local PET_LEVEL = { Fight = 1, Heel = 10, Stay = 15, Sic = 25, Leave = 35, Snarl = 45, Deploy = 1, Retrieve = 10,
    Assault = 1, Retreat = 1, Release = 1 };

local function kind_of(t)
    if (t.t == 'ja' or t.t == 'sp') then return 'ja'; end
    if (t.t == 'ma' or t.t == 'ws') then return t.t; end
    return nil;
end
-- ninjutsu by its number, as the dense RNG page writes it: 'Utsu 1', 'Katon 2'
local NUM = { Ichi = '1', Ni = '2', San = '3' };
local function short(K, name)
    local nb, nt = name:match('^(.-): (%a+)$');
    if (nb ~= nil and NUM[nt] ~= nil) then return K.short((nb:gsub('^Utsusemi$', 'Utsu')) .. ' ' .. NUM[nt], 10); end
    return K.short(name, 10);
end
local function with_name(K, t, name)
    local label = short(K, name);
    return setmetatable({ n = name, label = label, full = name }, { __index = t });
end

-- one spec: itself, a lower tier of it, or nil. used: names already on a page ('ja|Provoke')
local function resolve(K, t, st, used, lv)
    if (t.always) then return t; end
    if (t.t == 'blank') then return nil; end
    if (lv and t.hint) then return nil; end
    local kind = kind_of(t);
    if (kind ~= nil) then
        if (V.can(kind, t.n)) then
            local k = kind .. '|' .. t.n;
            if (lv and used[k] == 'shown') then return nil; end   -- (leveling: a button once)
            used[k] = 'shown';
            return t;
        end
        if (kind == 'ws') then return nil; end
        local n = V.lower(t.n);
        while (n ~= nil) do
            local k = kind .. '|' .. n;
            if (used[k] == nil and V.can(kind, n)) then used[k] = 'shown'; return with_name(K, t, n); end
            n = V.lower(n);
        end
        return nil;
    end
    if (t.t == 'top') then   -- (the first weapon skill again, two wide)
        if (lv) then return nil; end
        return t;
    end
    if (t.t == 'pet') then
        local need = PET_LEVEL[t.n];
        if (need ~= nil and info.level > 0 and info.level < need) then return nil; end
        return t;
    end
    if (t.t == 'lac' or t.prof) then
        if (V.profile() == false) then return nil; end
        local item = t.own or t.item;
        if (type(item) == 'string' and not V.owns(item)) then return nil; end
        return t;
    end
    if (t.t == 'item' and st and st.items and st.items[t.n] == 0) then return nil; end
    if (lv and t.t == 'fn' and type(t.label) == 'string') then   -- (one button on two pages, now sharing one)
        if (used['fn|' .. t.label]) then return nil; end
        used['fn|' .. t.label] = 'shown';
    end
    return t;
end

-- the names a list can already use as they stand: a lower tier never doubles one of them
local function mark(list, used)
    for _, t in ipairs(list) do
        local kind = kind_of(t);
        if (kind ~= nil and V.can(kind, t.n)) then used[kind .. '|' .. t.n] = used[kind .. '|' .. t.n] or 'listed'; end
    end
end

function V.row(K, specs, st)
    if (V.cfg.all) then return specs; end
    refresh();
    local used, out, lv = {}, {}, V.leveling();
    mark(specs, used);
    for _, t in ipairs(specs) do local r = resolve(K, t, st, used, lv); if (r ~= nil) then out[#out + 1] = r; end end
    return out;
end

---------------------------------------------------------------------------
-- Leveling: what the main and sub job have that a band's pages do not name, best first. Only what you have
-- shows; a spell stands for the best tier of it you have.
---------------------------------------------------------------------------
local T, S = '<t>', '<stpt>';
local JA = {
    WAR = { { 'Provoke', T }, 'Berserk', 'Defender', 'Warcry', 'Aggressor', 'Retaliation', 'Restraint', 'Blood Rage', 'Warrior\'s Charge', { 'Tomahawk', T } },
    MNK = { 'Boost', 'Dodge', 'Focus', 'Chakra', { 'Chi Blast', T }, 'Counterstance', 'Footwork', 'Mantra', 'Impetus', 'Perfect Counter', 'Formless Strikes' },
    WHM = { 'Divine Seal', 'Afflatus Solace', 'Afflatus Misery', 'Divine Caress', 'Sacrosanctity', { 'Devotion', S }, { 'Martyr', S } },
    BLM = { 'Elemental Seal', 'Mana Wall', 'Cascade', 'Manawell', 'Enmity Douse' },
    RDM = { 'Convert', 'Composure', 'Saboteur', 'Spontaneity' },
    THF = { { 'Sneak Attack' }, { 'Trick Attack' }, { 'Steal', T }, 'Flee', { 'Mug', T }, 'Hide', { 'Bully', T }, 'Feint', 'Conspirator', 'Assassin\'s Charge',
            { 'Despoil', T }, { 'Accomplice', S }, { 'Collaborator', S } },
    PLD = { 'Holy Circle', { 'Shield Bash', T }, 'Sentinel', { 'Cover', S }, 'Rampart', 'Majesty', 'Chivalry', 'Divine Emblem', 'Palisade', { 'Sepulcher', T }, 'Fealty' },
    DRK = { 'Arcane Circle', 'Last Resort', { 'Weapon Bash', T }, 'Souleater', 'Consume Mana', 'Dark Seal', 'Diabolic Eye', 'Nether Void', { 'Arcane Crest', T }, 'Scarlet Delirium' },
    BST = { { 'Charm', T }, { 'Gauge', T }, { 'Tame', T }, 'Reward', 'Call Beast', 'Bestial Loyalty', 'Killer Instinct', { 'Feral Howl', T } },
    BRD = { 'Pianissimo', 'Nightingale', 'Troubadour', 'Tenuto', 'Marcato' },
    RNG = { 'Sharpshot', 'Scavenge', 'Camouflage', 'Barrage', { 'Shadowbind', T }, 'Velocity Shot', 'Unlimited Shot', 'Double Shot', { 'Bounty Shot', T }, 'Decoy Shot',
            'Hover Shot', 'Flashy Shot', 'Stealth Shot' },
    SAM = { 'Hasso', 'Third Eye', 'Meditate', 'Seigan', 'Sekkanoki', 'Warding Circle', { 'Konzen-ittai', T }, 'Sengikori', { 'Hamanoha', T }, { 'Shikikoyo', S }, 'Hagakure', { 'Blade Bash', T } },
    NIN = { 'Yonin', 'Innin', 'Futae', 'Issekigan', 'Sange' },
    DRG = { { 'Jump', T }, { 'High Jump', T }, 'Call Wyvern', 'Spirit Link', 'Ancient Circle', { 'Super Jump', T }, { 'Spirit Jump', T }, { 'Soul Jump', T },
            { 'Angon', T }, 'Deep Breathing', 'Spirit Bond', { 'Dragon Breaker', T } },
    SMN = { 'Elemental Siphon', 'Avatar\'s Favor', 'Apogee', 'Mana Cede' },
    BLU = { 'Burst Affinity', 'Chain Affinity', 'Efflux', 'Unbridled Learning', 'Convergence', 'Diffusion' },
    COR = { 'Chaos Roll', 'Samurai Roll', 'Corsair\'s Roll', 'Hunter\'s Roll', 'Evoker\'s Roll', 'Healer\'s Roll', 'Monk\'s Roll', 'Rogue\'s Roll', 'Fighter\'s Roll', 'Warlock\'s Roll',
            'Magus\'s Roll', 'Drachen Roll', 'Beast Roll', 'Choral Roll', 'Ninja Roll', 'Double-Up', 'Random Deal', 'Triple Shot', 'Crooked Cards', 'Fold', 'Snake Eye' },
    PUP = { 'Activate', 'Deus Ex Automata', 'Repair', 'Maintenance', 'Deactivate', 'Cooldown', 'Role Reversal', { 'Ventriloquy', T }, 'Tactical Switch' },
    DNC = { { 'Curing Waltz V', S }, { 'Curing Waltz III', S }, { 'Healing Waltz', S }, 'Divine Waltz II', 'Drain Samba III', 'Haste Samba', 'Aspir Samba II',
            { 'Box Step', T }, { 'Quickstep', T }, { 'Stutter Step', T }, { 'Feather Step', T }, { 'Violent Flourish', T }, { 'Animated Flourish', T }, { 'Desperate Flourish', T },
            'Reverse Flourish', 'Building Flourish', { 'Wild Flourish', T }, 'Climactic Flourish', 'Striking Flourish', 'Ternary Flourish', 'Contradance', 'Presto', 'Fan Dance', 'Saber Dance',
            'No Foot Rise', 'Spectral Jig', 'Chocobo Jig II' },
    SCH = { 'Light Arts', 'Dark Arts', 'Sublimation', 'Addendum: White', 'Addendum: Black', { 'Modus Veritas', T }, { 'Libra', T }, 'Enlightenment' },
    GEO = { 'Full Circle', 'Lasting Emanation', 'Ecliptic Attrition', 'Life Cycle', 'Entrust', 'Blaze of Glory', 'Collimated Fervor', 'Dematerialize', 'Theurgic Focus',
            'Concentric Pulse', 'Mending Halation', 'Radial Arcana' },
    RUN = { 'Ignis', 'Gelus', 'Flabra', 'Tellus', 'Sulpor', 'Unda', 'Lux', 'Tenebrae', 'Vallation', { 'Swipe', T }, { 'Lunge', T }, 'Pflug', 'Swordplay',
            'Valiance', 'Embolden', 'Vivacious Pulse', { 'Gambit', T }, 'Liement', 'One for All', 'Battuta', { 'Rayke', T } },
};
local M = '<me>';
local MA = {
    WHM = { { 'Cure VI', S }, { 'Cure V', S }, { 'Cure IV', S }, { 'Curaga III', S }, { 'Dia II', T }, { 'Banish III', T }, { 'Paralyze', T }, { 'Slow', T },
            { 'Regen IV', S }, { 'Protectra V', M }, { 'Shellra V', M }, { 'Erase', S }, { 'Poisona', S }, { 'Paralyna', S }, { 'Blindna', S },
            { 'Raise III', S }, { 'Sneak', S }, { 'Invisible', S } },
    BLM = { { 'Fire VI', T }, { 'Blizzard VI', T }, { 'Thunder VI', T }, { 'Sleep II', T }, { 'Drain', T }, { 'Aspir', T }, { 'Bind', T }, { 'Stun', T },
            { 'Escape', M }, { 'Warp II', S }, { 'Warp', M } },
    RDM = { { 'Cure IV', S }, { 'Dia III', T }, { 'Bio II', T }, { 'Slow II', T }, { 'Paralyze II', T }, { 'Blind II', T }, { 'Gravity II', T }, { 'Bind', T },
            { 'Dispel', T }, { 'Sleep II', T }, { 'Phalanx', M }, { 'Stoneskin', M }, { 'Blink', M }, { 'Refresh III', S }, { 'Haste II', S },
            { 'Protect V', S }, { 'Shell V', S }, { 'Sneak', S }, { 'Invisible', S } },
    PLD = { { 'Flash', T }, { 'Cure IV', S }, { 'Cure III', S }, { 'Banish II', T }, { 'Protect V', S }, { 'Shell IV', S } },
    DRK = { { 'Drain II', T }, { 'Aspir II', T }, { 'Stun', T }, { 'Bio II', T }, { 'Poison II', T }, { 'Absorb-STR', T }, { 'Bind', T } },
    BRD = { { 'Valor Minuet V', M }, { 'Victory March', M }, { 'Mage\'s Ballad III', M }, { 'Army\'s Paeon VI', M }, { 'Foe Requiem VII', T }, { 'Foe Lullaby II', T } },
    NIN = { { 'Utsusemi: Ni', M }, { 'Utsusemi: Ichi', M }, { 'Kurayami: Ni', T }, { 'Hojo: Ni', T }, { 'Tonko: Ni', M }, { 'Monomi: Ichi', M },
            { 'Katon: San', T }, { 'Hyoton: San', T }, { 'Raiton: San', T }, { 'Suiton: San', T }, { 'Doton: San', T }, { 'Huton: San', T } },
    SMN = { { 'Carbuncle', M }, { 'Light Spirit', M } },
    SCH = { { 'Regen V', S }, { 'Klimaform', M }, { 'Sneak', S }, { 'Invisible', S } },
    GEO = { { 'Indi-Regen', M }, { 'Indi-Refresh', M }, { 'Indi-Fury', M }, { 'Geo-Frailty', '<bt>' } },
    RUN = { { 'Flash', T }, { 'Foil', M }, { 'Phalanx', M }, { 'Regen IV', S }, { 'Refresh', S }, { 'Stoneskin', M }, { 'Protect IV', S }, { 'Shell V', S } },
};
V.JA, V.MA = JA, MA;
-- (a subjob's spells: the first eight you have; more would only fill pages)
V.SUB_SPELLS = 8;
function V.extras(K)
    local out = {};
    local main, sub = U.job_abbr(info.job), U.job_abbr(info.sub);
    for which, j in ipairs({ main or '', sub or '' }) do
        local got = 0;
        for _, a in ipairs(JA[j] or {}) do
            if (type(a) == 'string') then a = { a }; end
            out[#out + 1] = { t = 'ja', n = a[1], tgt = a[2] or M };
        end
        for _, a in ipairs(MA[j] or {}) do
            if (which == 1 or got < V.SUB_SPELLS) then
                local n = a[1];
                while (n ~= nil and not V.can('ma', n)) do n = V.lower(n); end
                if (n ~= nil) then got = got + 1; end
                out[#out + 1] = { t = 'ma', n = a[1], tgt = a[2], label = a[1]:find(': ', 1, true) and short(K, a[1]) or nil };
            end
        end
    end
    return out;
end

-- the weapon skills in hand a band's list does not name, the latest learned first (their ids run by skill)
function V.other_ws(have, max)
    if (not V.leveling()) then return have; end
    if (V.ws_cache == nil) then
        local all = {};
        for id = 255, 1, -1 do
            pcall(function ()
                local has = AshitaCore:GetMemoryManager():GetPlayer():HasWeaponSkill(id);
                if (has == true or has == 1) then
                    local r = AshitaCore:GetResourceManager():GetAbilityById(id);
                    local n = r and r.Name and U.clean(r.Name[1]) or nil;
                    if (n ~= nil and n ~= '' and n ~= '.') then all[#all + 1] = n; end
                end
            end);
        end
        V.ws_cache = all;
    end
    local seen = {}; for _, n in ipairs(have) do seen[n] = true; end
    for _, n in ipairs(V.ws_cache) do
        if (#have >= max) then break; end
        if (not seen[n]) then seen[n] = true; have[#have + 1] = n; end
    end
    return have;
end

---------------------------------------------------------------------------
-- A band's pages
---------------------------------------------------------------------------
local function rows_of(p, st)
    local out = {};
    for r = 1, 3 do
        local specs = p.rows[r];
        if (type(specs) == 'function') then specs = specs(st); end
        for _, t in ipairs(specs or {}) do out[#out + 1] = t; end
    end
    return out;
end
-- What a fight page's empty places take first (xi_tabs): a cure and Flash, then abilities, Protect and Shell, the other
-- spells. Nothing for the road (Onzozo's screenshot, 25 Dec: nine and three holes)
local ROAD = { Warp = true, Escape = true, Sneak = true, Invisible = true, Raise = true, Reraise = true, Tractor = true, Tonko = true, Monomi = true };
local function rank(t)
    if (t.t == 'ja') then return 3; end
    if (t.t ~= 'ma' or type(t.n) ~= 'string') then return nil; end
    local f = t.n:match('^%a+');
    if (ROAD[f] or t.n:find('Mazurka', 1, true)) then return nil; end
    return (f == 'Cure' and 1) or (f == 'Flash' and 2) or ((f == 'Protect' or f == 'Shell') and 4) or 5;
end
local function span(t, cols) return math.min(t.span or 1, cols); end
local function size(list, cols) local n = 0; for _, t in ipairs(list) do n = n + span(t, cols); end return n; end

-- a list laid out in rows of cols, three to a page
local function lay(K, name, list, cols, out)
    local rows, col, page = { {} }, 1, 1;
    local function put() out[#out + 1] = K.spec_page(page == 1 and name or (name .. ' ' .. page), rows); page = page + 1; end
    for _, t in ipairs(list) do
        local s = span(t, cols);
        if (col + s - 1 > cols) then
            if (#rows == 3) then put(); rows = {}; end
            rows[#rows + 1] = {}; col = 1;
        end
        local row = rows[#rows];
        row[#row + 1] = t;
        col = col + s;
    end
    if (#rows[1] > 0) then put(); end
end

function V.pages(K, pages, st)
    refresh();
    if (V.cfg.all or info.level <= 0) then return pages; end
    local lv, cols = V.leveling(), 5;
    local full = cols * 3;
    local used, lists = {}, {};
    for i, p in ipairs(pages) do
        if (p.rows ~= nil and p.slots == nil) then lists[i] = rows_of(p, st); mark(lists[i], used); end
    end
    local kept, changed = {}, false;   -- { page } as it was, or { name, list }
    for i, p in ipairs(pages) do
        if (lists[i] == nil) then
            kept[#kept + 1] = { page = p };
        else
            local list, cut = {}, false;
            for _, t in ipairs(lists[i]) do
                local r = resolve(K, t, st, used, lv);
                if (r ~= nil) then list[#list + 1] = r; end
                if (r ~= t or p.flow) then cut = true; end   -- (flow: a list, not rows)
            end
            if (not cut) then kept[#kept + 1] = { page = p, name = p.name, list = list };
            elseif (#list > 0) then kept[#kept + 1] = { name = p.name, list = list }; changed = true;
            else changed = true; end
        end
    end
    if (lv) then
        local more = {};
        for _, t in ipairs(V.extras(K)) do
            -- its best tier is on a page already: no weaker one beside it (a cheaper Cure is worth a button)
            local top = t.n;
            while (t.t == 'ma' and top ~= nil and not V.can('ma', top)) do top = V.lower(top); end
            local again = t.t == 'ma' and top ~= nil and used['ma|' .. top] ~= nil and not t.n:match('^Cure ');
            local r = (#more < full - 1 and not again) and resolve(K, t, st, used, true) or nil;   -- (one left for the lockstyle tile)
            if (r ~= nil) then more[#more + 1] = r; end
        end
        if (#more > 0) then kept[#kept + 1] = { name = 'MORE', list = more }; changed = true; end
        -- the lockstyle tile last of all
        local style = nil;
        for _, k in ipairs(kept) do
            for i = #(k.list or {}), 1, -1 do if (k.list[i].t == 'lockstyle') then style = table.remove(k.list, i); changed = true; k.page = nil; end end
        end
        for i = #kept, 1, -1 do if (kept[i].list ~= nil and #kept[i].list == 0) then table.remove(kept, i); end end
        if (style ~= nil) then
            local last = kept[#kept];
            if (last ~= nil and last.list ~= nil and size(last.list, cols) < full) then last.list[#last.list + 1] = style; last.page = nil;
            else kept[#kept + 1] = { name = 'GEAR', list = { style } }; end
        end
        -- a page too full for its fifteen passes the rest to the next, so no page holds one lone button
        local at = 1;
        while (at <= #kept) do
            local k = kept[at];
            if (k.list ~= nil and size(k.list, cols) > full and size(k.list, cols) == #k.list) then
                local rest = {};
                while (#k.list > full) do table.insert(rest, 1, table.remove(k.list)); end
                local nx = kept[at + 1];
                if (nx ~= nil and nx.list ~= nil) then
                    for i = #rest, 1, -1 do table.insert(nx.list, 1, rest[i]); end
                    nx.page = nil;
                else
                    table.insert(kept, at + 1, { name = 'MORE', list = rest });
                end
                k.page = nil; changed = true;
            end
            at = at + 1;
        end
        -- short pages share one
        local i = 1;
        while (i < #kept) do
            local a, b = kept[i], kept[i + 1];
            if (a.list ~= nil and b.list ~= nil and size(a.list, cols) + size(b.list, cols) <= full) then
                local list = {};
                for _, t in ipairs(a.list) do list[#list + 1] = t; end
                for _, t in ipairs(b.list) do list[#list + 1] = t; end
                kept[i] = { name = a.name == 'MORE' and b.name or a.name, list = list };
                table.remove(kept, i + 1);
                changed = true;
            else
                i = i + 1;
            end
        end
    end
    if (not changed) then return pages; end
    local out = {};
    for _, k in ipairs(kept) do
        if (k.page ~= nil) then out[#out + 1] = k.page; else lay(K, k.name, k.list, cols, out); end
    end
    if (#out == 0) then   -- nothing yet: say so rather than an empty band
        out[1] = K.spec_page('FIGHT', { { { t = 'fn', label = 'Nothing yet', dim = true, fn = function () end } } });
    end
    return out;
end

---------------------------------------------------------------------------
-- Whole pages while leveling, for the jobs whose band draws its own (WAR MNK THF DRG BLM BRD GEO); and RUN,
-- which has no other. The rest of what the job has follows from the lists above.
---------------------------------------------------------------------------
local SP_OF = { WAR = { 'Mighty Strikes', 'Brazen Rush' }, MNK = { 'Hundred Fists', 'Inner Strength' }, WHM = { 'Benediction', 'Asylum' }, BLM = { 'Manafont', 'Subtle Sorcery' },
    RDM = { 'Chainspell', 'Stymie' }, THF = { 'Perfect Dodge', 'Larceny' }, PLD = { 'Invincible', 'Intervene' }, DRK = { 'Blood Weapon', 'Soul Enslavement' },
    BST = { 'Familiar', 'Unleash' }, BRD = { 'Soul Voice', 'Clarion Call' }, RNG = { 'Eagle Eye Shot', 'Overkill' }, SAM = { 'Meikyo Shisui', 'Yaegasumi' },
    NIN = { 'Mijin Gakure', 'Mikage' }, DRG = { 'Spirit Surge', 'Fly High' }, SMN = { 'Astral Flow', 'Astral Conduit' }, BLU = { 'Azure Lore', 'Unbridled Wisdom' },
    COR = { 'Wild Card', 'Cutting Cards' }, PUP = { 'Overdrive', 'Heady Artifice' }, DNC = { 'Trance', 'Grand Pas' }, SCH = { 'Tabula Rasa', 'Caper Emissarius' },
    GEO = { 'Bolster', 'Widened Compass' }, RUN = { 'Elemental Sforzo', 'Odyllic Subterfuge' } };
local SP_T = { Intervene = T, ['Eagle Eye Shot'] = T, ['Mijin Gakure'] = T, Larceny = T, ['Caper Emissarius'] = S };
V.SP_OF = SP_OF;
local LISTS = {
    BLM = { 'MAGIC', { { 'Fire VI', T }, { 'Blizzard VI', T }, { 'Thunder VI', T }, { 'Stone VI', T }, { 'Water VI', T }, { 'Aero VI', T }, { 'Firaga III', T }, { 'Blizzaga III', T },
            { 'Thundaga III', T }, { 'Stonega III', T }, { 'Sleepga II', T }, { 'Sleep II', T }, { 'Drain III', T }, { 'Aspir III', T }, { 'Stun', T } } },
    BRD = { 'SONGS', { { 'Valor Minuet V', M }, { 'Valor Minuet IV', M }, { 'Victory March', M }, { 'Advancing March', M }, { 'Blade Madrigal', M }, { 'Mage\'s Ballad III', M },
            { 'Mage\'s Ballad II', M }, { 'Army\'s Paeon VI', M }, { 'Knight\'s Minne V', M }, { 'Foe Requiem VII', T }, { 'Foe Lullaby II', T }, { 'Horde Lullaby II', T },
            { 'Carnage Elegy', T }, { 'Magic Finale', T }, { 'Raptor Mazurka', M } } },
    GEO = { 'MAGIC', { { 'Indi-Regen', M }, { 'Indi-Refresh', M }, { 'Indi-Fury', M }, { 'Indi-Precision', M }, { 'Indi-Barrier', M }, { 'Geo-Frailty', '<bt>' }, { 'Geo-Torpor', '<bt>' },
            { 'Geo-Poison', '<bt>' }, { 'Fire V', T }, { 'Blizzard V', T }, { 'Thunder V', T }, { 'Stone V', T }, { 'Drain', T }, { 'Aspir III', T }, { 'Sleep II', T } } },
};
---------------------------------------------------------------------------
-- For the five tabs (xi_tabs): one button as this character can use it, and a job's own lists
---------------------------------------------------------------------------
function V.mark(list, used) mark(list, used); end
function V.rank(t) return rank(t); end
function V.resolve(K, t, st, used) if (V.cfg.all or info.level <= 0) then return t; end return resolve(K, t, st, used, true); end
-- as a support job: the stratagems of the Arts that are up as well, and none of the main job's one-hour abilities
local STRAT = { { 358, 401, { 'Penury', 'Celerity', 'Accession' } }, { 359, 402, { 'Parsimony', 'Alacrity', 'Manifestation' } } };
function V.job_ja(job, as_sub, st)
    local out = {};
    for _, a in ipairs(JA[job] or {}) do
        if (type(a) == 'string') then a = { a }; end
        out[#out + 1] = { t = 'ja', n = a[1], tgt = a[2] or M };
    end
    if (not as_sub) then for _, n in ipairs(SP_OF[job] or {}) do out[#out + 1] = { t = 'ja', n = n, tgt = SP_T[n] or M, sp = true }; end end
    if (as_sub and job == 'SCH' and st ~= nil and st.buffs ~= nil) then
        for _, g in ipairs(STRAT) do if (st.buffs[g[1]] or st.buffs[g[2]]) then for _, n in ipairs(g[3]) do out[#out + 1] = { t = 'ja', n = n, tgt = M }; end end end
    end
    return out;
end
-- a job's spells, each as the best tier you have (Cure keeps its cheaper ones)
function V.job_ma(K, job)
    local out = {};
    for _, a in ipairs(MA[job] or {}) do
        local n = a[1];
        if (not n:match('^Cure ')) then while (n ~= nil and not V.can('ma', n)) do n = V.lower(n); end end
        if (n ~= nil) then out[#out + 1] = { t = 'ma', n = n, tgt = a[2], label = short(K, n), full = n:find(': ', 1, true) == nil and n or nil }; end
    end
    return out;
end

local OWN = {};
function V.job_pages(K, job)
    if (OWN[job] ~= nil) then return OWN[job]; end
    local magic = LISTS[job];
    local ja, sp = {}, {};
    for _, a in ipairs(JA[job] or {}) do
        if (type(a) == 'string') then a = { a }; end
        ja[#ja + 1] = { t = 'ja', n = a[1], tgt = a[2] or M };
    end
    for _, n in ipairs(SP_OF[job] or {}) do sp[#sp + 1] = { t = 'ja', n = n, tgt = SP_T[n] or M, sp = true }; end
    local ws = function () return K.ws_specs(K.ws_known({}, 5)); end;
    local fight = K.spec_page('FIGHT', { ws, ja, sp });
    fight.flow = true;
    local style = K.spec_page('GEAR', { { { t = 'lockstyle' } } });
    if (magic ~= nil) then
        local list = {};
        for _, a in ipairs(magic[2]) do list[#list + 1] = { t = 'ma', n = a[1], tgt = a[2] }; end
        local page = K.spec_page(magic[1], { list });
        page.flow = true;
        OWN[job] = { page, fight, style };
    else
        OWN[job] = { fight, style };
    end
    return OWN[job];
end

---------------------------------------------------------------------------
-- /bands: the switches. Every band hears it and saves its own; the one on screen answers.
---------------------------------------------------------------------------
pcall(function ()
    ashita.events.register('command', 'xi_usable_cmd_' .. tostring(addon and addon.name or 'band'), function (e)
        local args = e.command:args();
        if (#args == 0 or args[1]:lower() ~= '/bands') then return; end
        e.blocked = true;
        local key, v = (args[2] or ''):lower(), (args[3] or ''):lower();
        local shown = V.shown ~= nil and V.shown();
        if ((key == 'status' or key == 'all') and (v == 'on' or v == 'off')) then
            V.set(key, v == 'on');
            if (shown) then U.msg('bands', key == 'status' and ('Status box ' .. v .. '.') or (v == 'on' and 'Every button shows, usable or not.' or 'Only the buttons you can use show.')); end
        elseif (key == 'gear' and (v == 'on' or v == 'off')) then
            V.set(key, v == 'on');
            if (shown) then U.msg('bands', 'Worn gear ' .. v .. ' in the Matte black look.'); end
        elseif (shown) then
            U.msg('bands', ('/bands status on|off (now %s): the Status box. /bands all on|off (now %s): every button, usable or not.'):format(
                V.cfg.status and 'on' or 'off', V.cfg.all and 'on' or 'off'));
        end
    end);
end);

return V;
