--[[
  geoband -- the Geomancer phone band (XI on Anything), built around the three bubbles.

  Pages (swipe across the band; tap the page name for Bubbles):
    BUBBLES  row 1: three slots. INDI (time left), GEO (the luopan's HP), ENTRUST (who has it).
                    Tap a slot to put that bubble back up. The Geo slot does the routine:
                    Blaze of Glory if it is ready, the Geo spell, then Ecliptic Attrition.
                    With a luopan already out it asks for a second tap, then Full Circles first.
             row 2: five sets. A tap loads the three slots and casts whatever is missing.
             row 3: luopan care: Full Circle, Life Cycle, Dematerialize, Radial Arcana, Bolster.
    BUFFS / DEBUFFS  the left column is where it goes (Indi, Geo, Entrust), the twelve tiles are
             effects. Tap one: it is cast there and becomes that slot's bubble.
    FIGHT    club/staff weapon skills (closers glow in place), Aspir/Drain/Sleep/Cure, abilities.
    GEAR     the LuAshitacast toggles, Warp, Unlock, Status, Lockstyle, auto Blaze/Ecliptic, Stop.

  Nukes are not on the band: when a skillchain lands, a one-row burst strip shows over the bottom
  of the game with the right elements' best nukes, and goes away with the window.

  Tiles never move. Expiring Indi, a low luopan and Life Cycle glow amber where they are.

  Commands: /geoband (or /geo)
    /geo sets                              list the sets
    /geo set <Name> <indi> <geo> [entrust] change a set (e.g. /geo set Melee Fury Frailty Haste)
    /geo entrust <name>                    who gets Entrust when no party member is targeted
    /geo blaze on|off    /geo ecliptic on|off     the Geo slot's automatic abilities
    /geo stop                              stop what is queued
    /geo reset                             forget tracked bubbles and chain windows
--]]

addon.name    = 'geoband';
addon.author  = 'Lord Onzozo';
addon.version = '0.4-phone';
addon.desc    = 'Phone band for GEO: bubble slots, one-tap sets, effect picker, burst strip.';
addon.link    = '';

require('common');
local chat  = require('chat');
local imgui = require('imgui');
local skin     = require('xi_skin');
-- the xi library set (addons/libs): chat and haptics, the 0x028 parser, skillchains, burst nodules
local U        = require('xi_util');
local XLD      = require('xi_land');   -- landscape: the band a small panel, its tiles a 4 by 4 grid
local KB       = require('xi_band');   -- (its round tile, for landscape's fans)
local okI, XI   = pcall(require, 'xi_icons');   -- pictures for weapon skills and abilities, where the set has one
if (not okI or type(XI) ~= 'table') then XI = nil; end
local XA       = require('xi_actions');
local XC       = require('xi_chain');
local NODULES  = require('xi_burst');
local XF       = require('xi_fx');
local XT       = require('xi_tp');
local XR       = require('xi_wsready');   -- WS tiles fill with TP; chain / burst countdowns; WS without engaging (xi_wsq)
local XL       = require('xi_lac');

local C, v2, rgba = skin.C, skin.v2, skin.rgba;
local PHONE = xi ~= nil and xi.panel ~= nil and xi.panel.page ~= nil;
local JOB_GEO = 21;

---------------------------------------------------------------------------
-- Geomancy
---------------------------------------------------------------------------
local BUFFS   = { 'Fury', 'Haste', 'Precision', 'Acumen', 'Focus', 'Refresh', 'Regen', 'Barrier', 'Fend', 'Attunement', 'Voidance', 'STR' };
local DEBUFFS = { 'Frailty', 'Malaise', 'Torpor', 'Languor', 'Wilt', 'Fade', 'Vex', 'Slip', 'Slow', 'Paralysis', 'Gravity', 'Poison' };
local IS_DEBUFF = {};
for _, n in ipairs(DEBUFFS) do IS_DEBUFF[n] = true; end
-- every effect the game has (for /geo set), lower case -> proper name
local EFFECTS = {};
for _, n in ipairs({ 'Poison', 'Voidance', 'Precision', 'Regen', 'Attunement', 'Focus', 'Barrier', 'Refresh', 'CHR', 'MND', 'Fury',
    'INT', 'AGI', 'Fend', 'VIT', 'DEX', 'Acumen', 'STR', 'Slow', 'Torpor', 'Slip', 'Languor', 'Paralysis', 'Vex', 'Frailty', 'Wilt',
    'Malaise', 'Gravity', 'Fade', 'Haste' }) do EFFECTS[n:lower()] = n; end
-- element (1 Fire 2 Ice 3 Wind 4 Earth 5 Thunder 6 Water 7 Light 8 Dark) when the game's own spell data cannot be read
local ELEMENT = { Fury = 1, STR = 1, Slip = 1, Acumen = 2, INT = 2, Paralysis = 2, Fade = 2, Haste = 3, AGI = 3, Voidance = 3,
    Frailty = 3, Gravity = 3, Barrier = 4, VIT = 4, Torpor = 4, Slow = 4, Precision = 5, DEX = 5, Malaise = 5, Fend = 6,
    Attunement = 6, MND = 6, Wilt = 6, Poison = 6, Refresh = 7, Regen = 7, CHR = 7, Vex = 7, Focus = 8, Languor = 8 };

local STATUS = { colure = 612, entrust = 584, amnesia = 16 };
local SP = { ['Bolster'] = true, ['Widened Compass'] = true };
local SHORT = { ['Dematerialize'] = 'Demat.', ['Radial Arcana'] = 'Radial', ['Widened Compass'] = 'W.Compass', ['Theurgic Focus'] = 'Theurgic',
    ['Collimated Fervor'] = 'Collimated', ['Concentric Pulse'] = 'Conc.Pulse', ['Mending Halation'] = 'Mending', ['Lasting Emanation'] = 'Lasting',
    ['Ecliptic Attrition'] = 'Ecliptic', ['Blaze of Glory'] = 'Blaze' };

local WS_ORDER = { 'Black Halo', 'Judgment', 'Exudation', 'Hexa Strike', 'Realmrazer', 'Flash Nova', 'True Strike', 'Moonlight',
    'Skullbreaker', 'Brainshaker', 'Seraph Strike', 'Shining Strike',
    'Cataclysm', 'Shattersoul', 'Retribution', 'Spirit Taker', 'Earth Crusher', 'Shell Crusher', 'Full Swing', 'Starburst', 'Sunburst', 'Rock Crusher', 'Heavy Swing' };
-- five fixed slots, each the best of its line you can cast now (dim, never moved, when none):
-- two Aspirs (their recasts are separate), Drain, Sleep, and a subjob slot (Cure from /WHM /RDM /SCH,
-- else Stoneskin or Dia II)
local FIGHT_SLOTS = { { 'Aspir III', 'Aspir II', 'Aspir' }, { 'Aspir II', 'Aspir' }, { 'Drain' }, { 'Sleep II', 'Sleep' },
    { 'Cure IV', 'Cure III', 'Stoneskin', 'Dia II' } };
local FIGHT_JA = { 'Dematerialize', 'Radial Arcana', 'Widened Compass', 'Theurgic Focus', 'Collimated Fervor', 'Concentric Pulse', 'Mending Halation', 'Lasting Emanation' };
local SPELL_ON_ME = { ['Stoneskin'] = true };
local SPELL_ON_PARTY = { ['Cure IV'] = true, ['Cure III'] = true };

---------------------------------------------------------------------------
-- Skillchains (weapon skill properties written from memory; the chart is the game's)
---------------------------------------------------------------------------
local PROPS = {
    ['Black Halo'] = { 'Fragmentation', 'Compression' }, ['Judgment'] = { 'Impaction' }, ['Realmrazer'] = { 'Fusion', 'Impaction' },
    ['Hexa Strike'] = { 'Fusion' }, ['Exudation'] = { 'Darkness', 'Fragmentation' }, ['Flash Nova'] = { 'Induration', 'Reverberation' },
    ['True Strike'] = { 'Detonation', 'Impaction' }, ['Skullbreaker'] = { 'Induration', 'Reverberation' }, ['Brainshaker'] = { 'Reverberation' },
    ['Seraph Strike'] = { 'Impaction' }, ['Shining Strike'] = { 'Impaction' },
    ['Cataclysm'] = { 'Compression', 'Reverberation' }, ['Shell Crusher'] = { 'Detonation' }, ['Full Swing'] = { 'Liquefaction', 'Impaction' },
    ['Retribution'] = { 'Gravitation', 'Reverberation' }, ['Shattersoul'] = { 'Gravitation', 'Induration' }, ['Earth Crusher'] = { 'Detonation', 'Impaction' },
    ['Rock Crusher'] = { 'Impaction' }, ['Starburst'] = { 'Compression', 'Reverberation' }, ['Sunburst'] = { 'Compression', 'Reverberation' },
    ['Heavy Swing'] = { 'Impaction' },
};
local CHART = {
    Transfixion   = { Compression = 'Compression', Scission = 'Distortion', Reverberation = 'Reverberation' },
    Compression   = { Transfixion = 'Transfixion', Detonation = 'Detonation' },
    Liquefaction  = { Scission = 'Scission', Impaction = 'Fusion' },
    Scission      = { Liquefaction = 'Liquefaction', Reverberation = 'Reverberation', Detonation = 'Detonation' },
    Reverberation = { Induration = 'Induration', Impaction = 'Impaction' },
    Detonation    = { Compression = 'Gravitation', Scission = 'Scission' },
    Induration    = { Compression = 'Compression', Reverberation = 'Fragmentation', Impaction = 'Impaction' },
    Impaction     = { Liquefaction = 'Liquefaction', Detonation = 'Detonation' },
    Gravitation   = { Distortion = 'Darkness', Fragmentation = 'Fragmentation' },
    Distortion    = { Gravitation = 'Darkness', Fusion = 'Fusion' },
    Fusion        = { Gravitation = 'Gravitation', Fragmentation = 'Light' },
    Fragmentation = { Distortion = 'Distortion', Fusion = 'Light' },
    Light         = { Light = 'Light' },
    Darkness      = { Darkness = 'Darkness' },
};
local LEVEL = { Light = 3, Darkness = 3, Radiance = 4, Umbra = 4, Gravitation = 2, Distortion = 2, Fusion = 2, Fragmentation = 2 };
local SC_NAMES = { 'Light', 'Darkness', 'Gravitation', 'Fragmentation', 'Distortion', 'Fusion', 'Compression',
    'Liquefaction', 'Induration', 'Reverberation', 'Transfixion', 'Scission', 'Detonation', 'Impaction' };
local SC_MSG = { [767] = 'Radiance', [768] = 'Umbra', [769] = 'Radiance', [770] = 'Umbra' };
for i, n in ipairs(SC_NAMES) do SC_MSG[287 + i] = n; SC_MSG[384 + i] = n; end
local SC_COLOR = {
    Light = { 248, 238, 190 }, Radiance = { 248, 238, 190 }, Darkness = { 150, 110, 200 }, Umbra = { 150, 110, 200 },
    Gravitation = { 170, 130, 90 }, Fragmentation = { 140, 200, 250 }, Distortion = { 110, 160, 250 }, Fusion = { 240, 120, 80 },
    Compression = { 150, 110, 200 }, Liquefaction = { 240, 96, 64 }, Induration = { 130, 210, 250 }, Reverberation = { 96, 150, 250 },
    Transfixion = { 240, 238, 210 }, Scission = { 214, 176, 100 }, Detonation = { 110, 214, 136 }, Impaction = { 196, 140, 250 },
};
-- the elements a skillchain lets you burst, GEO's strongest first (no light nukes; dark = Aspir)
local BURST = {
    Light = { 5, 1, 3 }, Radiance = { 5, 1, 3 }, Darkness = { 2, 6, 4 }, Umbra = { 2, 6, 4 },
    Gravitation = { 4, 8 }, Fragmentation = { 5, 3 }, Distortion = { 2, 6 }, Fusion = { 1 },
    Compression = { 8 }, Liquefaction = { 1 }, Induration = { 2 }, Reverberation = { 6 }, Transfixion = {},
    Scission = { 4 }, Detonation = { 3 }, Impaction = { 5 },
};
local ELEMENT_NAME = { 'Fire', 'Ice', 'Wind', 'Earth', 'Thunder', 'Water', 'Light', 'Dark' };
local NUKE = { { 'Fire', 'Fira' }, { 'Blizzard', 'Blizzara' }, { 'Aero', 'Aera' }, { 'Stone', 'Stonera' }, { 'Thunder', 'Thundara' }, { 'Water', 'Watera' } };
local TIERS, RA_TIERS = { ' V', ' IV', ' III', ' II', '' }, { ' III', ' II', '' };

-- every weapon skill, chain spell, trust / monster TP move and pet ability by action id, and the
-- game's chain rules (addons/libs/xi_skillchains.lua, from Windower's SkillChains data)
local okx, SCX = pcall(function () return XC.SCX; end);
if (not okx or type(SCX) ~= 'table') then SCX = nil; end

local function chain_result(open_props, close_name)
    local cp = (SCX and SCX.by_name[close_name]) or PROPS[close_name];
    if (cp == nil) then return nil; end
    if (SCX ~= nil) then return (SCX.result(open_props, cp)); end
    local best, best_lv = nil, 0;
    for _, o in ipairs(open_props) do
        local r0 = CHART[o];
        if (r0 ~= nil) then
            for _, c in ipairs(cp) do
                local r = r0[c];
                if (r ~= nil and (LEVEL[r] or 1) > best_lv) then best, best_lv = r, LEVEL[r] or 1; end
            end
        end
    end
    return best;
end

---------------------------------------------------------------------------
-- Settings
---------------------------------------------------------------------------
local defaults = {
    sets = {
        { name = 'Melee',    indi = 'Fury',      geo = 'Frailty', ent = 'Haste' },
        { name = 'Magic',    indi = 'Acumen',    geo = 'Malaise', ent = 'Focus' },
        { name = 'Accuracy', indi = 'Precision', geo = 'Torpor',  ent = 'Haste' },
        { name = 'Tank',     indi = 'Barrier',   geo = 'Wilt',    ent = 'Fend' },
    },
    custom   = { indi = 'Refresh', geo = 'Frailty', ent = 'Haste' },
    active   = 'Melee',                 -- the lit set ('Custom' for hand picks)
    slots    = { indi = 'Fury', geo = 'Frailty', ent = 'Haste' },
    entrust  = '',                      -- who had Entrust last
    blaze    = true,                    -- Geo slot: Blaze of Glory first when it is ready
    ecliptic = true,                    -- Geo slot: Ecliptic Attrition after the luopan is down
    indi_dur = 180,                     -- seconds an Indi lasts (learned from the game's own timer)
    gap      = 2.8,                     -- seconds after a cast before the game takes the next one
    last     = { indi = '', geo = '', ent = '', ent_name = '' },
    lac      = {},                      -- the profile toggles you set, per job (xi_lac), sent again after it loads
};
local cfg = defaults;
local settings_lib = nil;
do
    local ok, lib = pcall(require, 'settings');
    if (ok and type(lib) == 'table' and lib.load ~= nil) then
        local ok2, loaded = pcall(lib.load, defaults);
        if (ok2 and type(loaded) == 'table') then
            cfg, settings_lib = loaded, lib;
            pcall(lib.register, 'settings', 'geoband_settings_update', function (s)
                if (s ~= nil) then cfg = s; for k, v in pairs(defaults) do if (cfg[k] == nil) then cfg[k] = v; end end end
            end);
        end
    end
end
for k, v in pairs(defaults) do if (cfg[k] == nil) then cfg[k] = v; end end
local function save() if (settings_lib ~= nil) then pcall(settings_lib.save); end end

---------------------------------------------------------------------------
-- State
---------------------------------------------------------------------------
local state = {
    is_geo = false, last_job = 0, recast = {}, scan_at = 0,
    indi = { effect = nil, at = nil }, geo = { effect = nil }, ent = { effect = nil, name = nil, id = nil, at = nil },
    colure_seen = false,
    casting = false, cast_at = 0, finish_at = 0, act_at = 0, ja_seen = {},
    chains = {}, arm = {}, note = nil, note_till = 0,
    dest = { 'indi', 'geo' },            -- armed destination on the Buffs / Debuffs page

    pos = nil, moved_at = nil, phone_s = nil, burst = nil,
};
local Q = nil;
local P = { page = 1, shown = false, swiping = false, off = 0 };
local PAGES = { 'BUBBLES', 'BUFFS', 'DEBUFFS', 'FIGHT', 'GEAR' };

local function msg(text) U.msg(addon.name, text); end
local send, clean, haptic = U.send, U.clean, U.haptic;
local function note(text, secs) state.note, state.note_till = text, os.clock() + (secs or 4); end

local function party() return AshitaCore:GetMemoryManager():GetParty(); end
local function my_id() return party():GetMemberServerId(0); end
local function my_index() return party():GetMemberTargetIndex(0); end

local function is_monster(idx)
    if (idx == nil) then return false; end
    return bit.band(AshitaCore:GetMemoryManager():GetEntity():GetSpawnFlags(idx) or 0, 0x10) ~= 0;
end
local function entity_by_id(id)
    if (id == nil or id == 0) then return nil; end
    local ent = AshitaCore:GetMemoryManager():GetEntity();
    local idx = bit.band(id, 0xFFF);
    if (ent:GetServerId(idx) == id) then return idx; end
    return nil;
end
local function target_info()
    local tm = AshitaCore:GetMemoryManager():GetTarget();
    local slot = ((tm:GetIsSubTargetActive() or 0) > 0) and 1 or 0;
    local idx = tm:GetTargetIndex(slot);
    if (idx == nil or idx == 0) then return nil; end
    local ent = AshitaCore:GetMemoryManager():GetEntity();
    local id = ent:GetServerId(idx);
    if (id == nil or id == 0) then return nil; end
    return { id = id, index = idx, name = clean(ent:GetName(idx)) or '?', monster = is_monster(idx) };
end

-- party members in slot order: { slot, id, index, name, here, dist }
local function read_party()
    local out = {};
    local p = party();
    local ent = AshitaCore:GetMemoryManager():GetEntity();
    local zone = p:GetMemberZone(0);
    for i = 0, 5 do
        local ok, active = pcall(function () return p:GetMemberIsActive(i); end);
        if (ok and active ~= nil and active ~= 0 and active ~= false) then
            local id = p:GetMemberServerId(i);
            if (id ~= nil and id ~= 0) then
                local idx = p:GetMemberTargetIndex(i) or 0;
                local m = { slot = i, id = id, index = idx, name = clean(p:GetMemberName(i)) or '?',
                    here = (i == 0) or (p:GetMemberZone(i) == zone and idx ~= 0), dist = nil };
                if (m.here and i ~= 0) then
                    if (ent:GetServerId(idx) ~= id) then
                        m.here = false;
                    else
                        local okd, d = pcall(function () return ent:GetDistance(idx); end);
                        if (okd and d ~= nil and d >= 0) then m.dist = math.sqrt(d); end
                    end
                end
                out[#out + 1] = m;
            end
        end
    end
    return out;
end

-- the luopan: { index, hp } or nil
local function read_luopan()
    local ok, r = pcall(function ()
        local ent = AshitaCore:GetMemoryManager():GetEntity();
        local pidx = ent:GetPetTargetIndex(my_index());
        if (pidx == nil or pidx <= 0) then return nil; end
        local hp = ent:GetHPPercent(pidx);
        if (hp == nil or hp <= 0) then return nil; end
        return { index = pidx, hp = hp };
    end);
    return ok and r or nil;
end

-- abilities and spells by name (looked up once)
local ab_cache = {};
local function ability(name)
    local a = ab_cache[name];
    if (a == nil) then
        local ok, r = pcall(function () return AshitaCore:GetResourceManager():GetAbilityByName(name, 0); end);
        a = (ok and r ~= nil and r.Id ~= nil) and { id = r.Id, timer = r.RecastTimerId or -1 } or false;
        ab_cache[name] = a;
    end
    return a or nil;
end
local function knows(name)
    local a = ability(name);
    if (a == nil) then return false; end
    local ok, has = pcall(function () return AshitaCore:GetMemoryManager():GetPlayer():HasAbility(a.id); end);
    return ok and (has == true or has == 1);
end
local function has_ws(name)
    local a = ability(name);
    if (a == nil) then return false; end
    local ok, has = pcall(function () return AshitaCore:GetMemoryManager():GetPlayer():HasWeaponSkill(a.id); end);
    return ok and (has == true or has == 1);
end
local function recast(name)
    local a = ability(name);
    if (a == nil) then return 0; end
    return state.recast[a.timer] or 0;
end
local sp_cache, sp_by_id = {}, {};
local function spell(name)
    local s = sp_cache[name];
    if (s == nil) then
        local ok, r = pcall(function () return AshitaCore:GetResourceManager():GetSpellByName(name, 0); end);
        local id = ok and r ~= nil and (r.Index or r.Id) or nil;
        if (id ~= nil and id ~= 0) then
            local el = nil;
            pcall(function () if (type(r.Element) == 'number' and r.Element >= 0 and r.Element <= 7) then el = r.Element + 1; end end);
            s = { id = id, element = el };
            sp_by_id[id] = name;
        else
            s = false;
        end
        sp_cache[name] = s;
    end
    return s or nil;
end
local function spell_name(id)
    local n = sp_by_id[id];
    if (n == nil) then
        local ok, r = pcall(function () return AshitaCore:GetResourceManager():GetSpellById(id); end);
        n = (ok and r ~= nil and r.Name ~= nil and clean(r.Name[1])) or false;
        sp_by_id[id] = n;
    end
    return n or nil;
end
-- learned, and GEO or the subjob is high enough for it (xi_util.can_cast)
local function knows_spell(name)
    if (spell(name) == nil) then return false; end
    return (U.can_cast(name));
end
local function spell_cd(name)
    local s = spell(name);
    if (s == nil) then return 0; end
    local ok, t = pcall(function () return AshitaCore:GetMemoryManager():GetRecast():GetSpellTimer(s.id); end);
    if (not ok or t == nil or t <= 0) then return 0; end
    return math.ceil(t / 60);
end
local function effect_color(effect)
    local s = spell('Indi-' .. effect);
    local el = (s and s.element) or ELEMENT[effect] or 7;
    return skin.ELEMENT_COLOR[el] or skin.ELEMENT_COLOR[7];
end

local function armed(key) local t = state.arm[key]; return t ~= nil and (os.clock() - t) < 4.0; end
local function arm(key) state.arm[key] = os.clock(); haptic('armed'); end

-- buffs: [status id] = seconds left (-1 when the game gives no time)
local VANA_BASE = 0x3C307D70;
local function buff_seconds(raw)
    if (raw == nil or raw == 0x7FFFFFFF) then return nil; end
    local remain = raw - ((os.time() - VANA_BASE) * 60);
    while (remain < -2147483648) do remain = remain + 0xFFFFFFFF; end
    if (remain < 1) then return nil; end
    return remain / 60;
end
local function read_buffs()
    local out = {};
    pcall(function ()
        local p = AshitaCore:GetMemoryManager():GetPlayer();
        local ids, timers = p:GetBuffs(), nil;
        pcall(function () timers = p:GetStatusTimers(); end);
        for k, id in pairs(ids) do
            if (id ~= nil and id ~= 255 and id ~= -1 and id > 0) then
                out[id] = buff_seconds(timers and timers[k]) or -1;
            end
        end
    end);
    return out;
end

---------------------------------------------------------------------------
-- What is up
---------------------------------------------------------------------------
-- seconds of Indi left on you (nil = not up, -1 = up, time unknown)
local function indi_left(s)
    local b = s.buffs[STATUS.colure];
    local est = state.indi.at and (state.indi.at + cfg.indi_dur - s.now) or nil;
    if (b ~= nil) then
        state.colure_seen = true;
        if (b > 0) then
            if (state.indi.at ~= nil and s.now - state.indi.at < 3 and math.abs(b - cfg.indi_dur) > 5) then cfg.indi_dur = math.floor(b); save(); end
            return b;
        end
        return (est ~= nil and est > 0) and est or -1;
    end
    if (state.colure_seen) then
        if (state.indi.at ~= nil and s.now - state.indi.at < 2.5) then return est; end   -- the icon is a moment behind the cast
        return nil;
    end
    if (est ~= nil and est > 0) then return est; end
    return nil;
end
local function ent_left(s)
    local e = state.ent;
    if (e.effect == nil or e.at == nil) then return nil; end
    local left = e.at + cfg.indi_dur - s.now;
    if (left <= 0) then state.ent = { }; return nil; end
    return left;
end

local function member_by(members, key, value)
    for _, m in ipairs(members) do if (m[key] == value) then return m; end end
    return nil;
end
-- who gets Entrust: the party member you have targeted, else whoever had it last, else the first other member here
local function entrust_member(s)
    if (s.target ~= nil) then
        local m = member_by(s.members, 'id', s.target.id);
        if (m ~= nil and m.slot ~= 0 and m.here) then return m; end
    end
    if (cfg.entrust ~= nil and cfg.entrust ~= '') then
        for _, m in ipairs(s.members) do
            if (m.slot ~= 0 and m.here and m.name:lower() == cfg.entrust:lower()) then return m; end
        end
    end
    for _, m in ipairs(s.members) do if (m.slot ~= 0 and m.here) then return m; end end
    return nil;
end

---------------------------------------------------------------------------
-- The queue: abilities and spells, one after another, each sent only when the game will take it
---------------------------------------------------------------------------
local function queue_start(items, title)
    if (#items == 0) then return; end
    Q = { items = items, i = 1, title = title, phase = 'idle', t = 0, tries = 0, ready_at = 0 };
    haptic('tick');
end
local function queue_stop(why)
    if (Q ~= nil and why ~= nil) then note(why, 5); haptic('error'); end
    Q = nil;
end

local BLOCK = { [2] = 'asleep', [19] = 'asleep', [7] = 'petrified', [10] = 'stunned', [14] = 'charmed', [17] = 'charmed', [28] = 'terror' };
local NO_MAGIC = { [6] = 'silenced', [29] = 'muted' };
local function moving(now)
    local ok, x, y, z = pcall(function ()
        local ent = AshitaCore:GetMemoryManager():GetEntity();
        local idx = my_index();
        return ent:GetLocalPositionX(idx), ent:GetLocalPositionY(idx), ent:GetLocalPositionZ(idx);
    end);
    if (not ok or type(x) ~= 'number') then return false; end
    y, z = tonumber(y) or 0, tonumber(z) or 0;
    local p = state.pos;
    if (p ~= nil and (math.abs(x - p[1]) + math.abs(y - p[2]) + math.abs(z - p[3])) > 0.03) then state.moved_at = now; end
    state.pos = { x, y, z };
    return state.moved_at ~= nil and now - state.moved_at < 0.6;
end
local function blocked(s, magic)
    for id, word in pairs(BLOCK) do if (s.buffs[id] ~= nil) then return word; end end
    if (magic) then
        for id, word in pairs(NO_MAGIC) do if (s.buffs[id] ~= nil) then return word; end end
        if (moving(s.now)) then return 'moving'; end
    elseif (s.buffs[STATUS.amnesia] ~= nil) then
        return 'amnesia';
    end
    return nil;
end

local function queue_next(now, pause)
    Q.i, Q.phase, Q.tries, Q.ready_at, Q.seen = Q.i + 1, 'idle', 0, now + (pause or 0), nil;
end

local function queue_step(s)
    if (Q == nil) then return; end
    local it = Q.items[Q.i];
    if (it == nil) then Q = nil; haptic('fire'); return; end
    local now = s.now;
    if (Q.seen ~= Q.i) then Q.seen, Q.item_at = Q.i, now; end
    Q.wait = nil;
    if (it.ja ~= nil) then
        if (Q.phase == 'sent') then
            if (recast(it.ja) > 0 or (state.ja_seen[it.ja] or 0) >= Q.t) then queue_next(now, 1.3); return; end
            if (now - Q.t > 2.0) then
                Q.tries = Q.tries + 1;
                if (Q.tries >= 3) then
                    if (it.optional) then queue_next(now, 0); else queue_stop(('Could not use %s.'):format(it.ja)); end
                    return;
                end
                Q.phase = 'idle';
            end
            return;
        end
        if (not knows(it.ja)) then
            if (it.optional) then queue_next(now, 0); else queue_stop(('%s is not available.'):format(it.ja)); end
            return;
        end
        if (it.need_pet and s.luopan == nil) then
            if (now - Q.item_at > 4) then queue_next(now, 0); end   -- no luopan came out: nothing to use it on
            return;
        end
        local cd = recast(it.ja);
        if (cd > 0) then
            if (it.optional) then queue_next(now, 0); else Q.wait = ('%s %s'):format(SHORT[it.ja] or it.ja, skin.fmt_cd(cd)); end
            return;
        end
        if (state.casting or now < Q.ready_at or now - state.act_at < 1.3) then return; end
        local why = blocked(s, false);
        if (why ~= nil) then Q.wait = why; return; end
        send(('/ja "%s" <me>'):format(it.ja));
        Q.phase, Q.t = 'sent', now;
        return;
    end
    -- a spell
    if (Q.phase == 'sent') then
        if (state.casting) then
            Q.phase = 'casting';
        elseif (now - Q.t > 1.6) then
            if (Q.t - state.finish_at < cfg.gap + 1.0 and cfg.gap < 4.5) then cfg.gap = cfg.gap + 0.3; state.dirty = true; end
            Q.phase, Q.ready_at = 'idle', now + 1.0;
            if (now - Q.item_at > (it.patience or 25)) then queue_stop(('Could not cast %s.'):format(it.ma)); end
        end
        return;
    elseif (Q.phase == 'casting') then
        if (not state.casting and now - state.cast_at > 12) then Q.phase = 'idle'; end
        return;
    end
    if (state.casting or now < Q.ready_at or now - state.finish_at < cfg.gap or now - state.act_at < 1.3) then return; end
    local why = blocked(s, true);
    if (why ~= nil) then Q.wait = why; return; end
    if (it.no_pet and s.luopan ~= nil) then
        if (now - Q.item_at > 6) then queue_stop('The old luopan is still out.'); end
        return;
    end
    if (it.need_entrust and s.buffs[STATUS.entrust] == nil) then
        if (now - Q.item_at > 4) then queue_stop('Entrust did not go up.'); end
        return;
    end
    local cd = spell_cd(it.ma);
    if (cd > 0) then Q.wait = ('recast %ds'):format(cd); return; end
    local target = it.target;
    if (it.member_id ~= nil) then
        local m = member_by(s.members, 'id', it.member_id);
        if (m == nil or not m.here) then queue_stop('They are not here.'); return; end
        if (m.dist ~= nil and m.dist > 20.5) then Q.wait = m.name .. ' is too far'; return; end
        target = ('<p%d>'):format(m.slot);
    end
    send(('/ma "%s" %s'):format(it.ma, target));
    Q.phase, Q.t = 'sent', now;
end

---------------------------------------------------------------------------
-- The bubble routines
---------------------------------------------------------------------------
local function indi_items(effect)
    return { { ma = 'Indi-' .. effect, target = '<me>', slot = 'indi' } };
end

-- where a Geo spell goes: debuffs on the enemy, buffs on you or the party member you have targeted
local function geo_target(effect, s)
    if (IS_DEBUFF[effect]) then
        if (s.target ~= nil and s.target.monster) then return '<t>'; end
        return '<bt>';
    end
    if (s.target ~= nil) then
        local m = member_by(s.members, 'id', s.target.id);
        if (m ~= nil and m.slot ~= 0 and m.here) then return ('<p%d>'):format(m.slot); end
    end
    return '<me>';
end
local function geo_items(effect, s)
    local items = {};
    if (s.luopan ~= nil) then items[#items + 1] = { ja = 'Full Circle' }; end
    if (cfg.blaze) then items[#items + 1] = { ja = 'Blaze of Glory', optional = true }; end
    items[#items + 1] = { ma = 'Geo-' .. effect, target = geo_target(effect, s), slot = 'geo', no_pet = true, patience = 12 };
    if (cfg.ecliptic) then items[#items + 1] = { ja = 'Ecliptic Attrition', optional = true, need_pet = true }; end
    return items;
end
-- Entrust + Indi on a party member; nil and a reason when it cannot be done now
local function ent_items(effect, s)
    if (not knows('Entrust')) then return nil, 'Entrust is not available.'; end
    local m = entrust_member(s);
    if (m == nil) then return nil, 'No one here to Entrust.'; end
    local cd = recast('Entrust');
    if (cd > 0 and s.buffs[STATUS.entrust] == nil) then return nil, ('Entrust ready in %s.'):format(skin.fmt_cd(cd)); end
    local items = {};
    if (s.buffs[STATUS.entrust] == nil) then items[#items + 1] = { ja = 'Entrust' }; end
    items[#items + 1] = { ma = 'Indi-' .. effect, member_id = m.id, member_name = m.name, slot = 'ent', need_entrust = true };
    return items, nil;
end
local function append(a, b) for _, v in ipairs(b) do a[#a + 1] = v; end return a; end

local function set_by_name(name)
    if (name == 'Custom') then return cfg.custom; end
    for _, st in ipairs(cfg.sets) do if (st.name == name) then return st; end end
    return nil;
end

-- a set tile: load the slots, then cast whatever is missing
local function run_set(name, s)
    local st = set_by_name(name);
    if (st == nil) then return; end
    cfg.active = name;
    cfg.slots = { indi = st.indi, geo = st.geo, ent = st.ent };
    save();
    local items = {};
    local left = s.indi_left;
    if (left == nil or state.indi.effect ~= st.indi or (left >= 0 and left < 30)) then append(items, indi_items(st.indi)); end
    local held = false;
    if (s.luopan == nil) then
        append(items, geo_items(st.geo, s));
    elseif (state.geo.effect ~= nil and state.geo.effect ~= st.geo) then
        held = true;
    end
    if (st.ent ~= nil and st.ent ~= '') then
        local m = entrust_member(s);
        local same = m ~= nil and state.ent.effect == st.ent and state.ent.id == m.id and (s.ent_left or 0) > 30;
        if (not same) then
            local e = ent_items(st.ent, s);
            if (e ~= nil) then append(items, e); end
        end
    end
    if (held) then note(('Luopan is %s: tap Geo twice to replace.'):format(state.geo.effect), 6); end
    if (#items == 0) then
        if (not held) then note(name .. ': all up.', 3); end
        haptic('tick');
        return;
    end
    queue_start(items, name);
end

local function tap_slot(slot, s)
    local effect = cfg.slots[slot];
    if (effect == nil or effect == '') then note('Pick an effect on the Buffs or Debuffs page.'); return; end
    if (slot == 'indi') then
        queue_start(indi_items(effect), 'Indi-' .. effect);
    elseif (slot == 'geo') then
        if (s.luopan ~= nil and not armed('geo')) then arm('geo'); return; end
        state.arm.geo = nil;
        queue_start(geo_items(effect, s), 'Geo-' .. effect);
    else
        local items, why = ent_items(effect, s);
        if (items == nil) then note(why); haptic('error'); return; end
        queue_start(items, 'Entrust ' .. effect);
    end
end

-- an effect tile on the Buffs / Debuffs page: it becomes that slot's bubble and is cast there
local function pick(effect, slot, s)
    cfg.slots[slot] = effect;
    cfg.custom = { indi = cfg.slots.indi, geo = cfg.slots.geo, ent = cfg.slots.ent };
    cfg.active = 'Custom';
    save();
    if (slot == 'geo' and s.luopan ~= nil) then
        note(('Luopan is out: tap Geo twice for %s.'):format(effect), 6);
    else
        tap_slot(slot, s);
    end
    P.page, P.off = 1, 0;
end

---------------------------------------------------------------------------
-- LuAshitacast
---------------------------------------------------------------------------
-- the profile's toggles (xi_lac): explicit on/off, saved, re-applied after the profile loads;
-- Magic Burst is the burst window's alone (on while it is open, off after)
local LT = XL.new({ store = function () return cfg.lac; end, save = function () save(); end, send = function (c) send(c); end,
    defs = { GEO = {
        { key = 'MagicBurst', cmd = 'toggle MagicBurst', echo = 'MagicBurst', auto = true },
        { key = 'FreeNuke', cmd = 'toggle FreeNuke', echo = 'FreeNuke' },
        { key = 'OccultAcumen', cmd = 'toggle OccultAcumen', echo = 'OccultAcumen' } } } });
local function mirror_lac(args) LT.command(args); end
local function lac_send(command)
    send('/lac fwd ' .. command);
    local args = { '/lac', 'fwd' };
    for w in command:gmatch('%S+') do args[#args + 1] = w; end
    mirror_lac(args);
end

---------------------------------------------------------------------------
-- Packets: your casts and abilities, weapon skills and skillchains
---------------------------------------------------------------------------
local parse_action = XA.parse;

local WS_MISS = { [188] = true, [31] = true };
local NO_EFFECT = { [75] = true, [283] = true, [284] = true, [653] = true, [654] = true, [655] = true, [656] = true };

local function on_my_action(act, now)
    if (act.category == 8) then
        if (act.param == 24931) then
            state.casting, state.cast_at = true, now;
        elseif (act.param == 28787) then
            state.casting, state.finish_at = false, now;
            if (Q ~= nil and Q.items[Q.i] ~= nil and Q.items[Q.i].ma ~= nil and (Q.phase == 'casting' or Q.phase == 'sent')) then
                Q.phase, Q.ready_at = 'idle', now + cfg.gap;   -- interrupted: it is cast again
            end
        end
        return;
    end
    if (act.category == 6) then
        state.act_at = now;
        local ok, r = pcall(function () return AshitaCore:GetResourceManager():GetAbilityById(act.param + 512); end);
        local name = ok and r and r.Name and clean(r.Name[1]) or nil;
        if (name ~= nil) then state.ja_seen[name] = now; end
        if (name == 'Full Circle') then state.geo.effect = nil; cfg.last.geo = ''; end
        return;
    end
    if (act.category ~= 4) then return; end
    state.casting, state.finish_at = false, now;
    local name = spell_name(act.param);
    if (name == nil) then return; end
    local kind, effect = name:match('^(%a+)%-(.+)$');
    local a = act.targets[1] and act.targets[1].actions[1] or nil;
    local landed = a == nil or not NO_EFFECT[a.message];
    if (kind == 'Geo' and landed) then
        state.geo.effect = effect;
        cfg.last.geo = effect;
        save();
    elseif (kind == 'Indi' and landed) then
        local tid = act.targets[1] and act.targets[1].id or act.actor;
        if (tid == act.actor) then
            state.indi = { effect = effect, at = now };
            cfg.last.indi = effect;
        else
            local nm = nil;
            local s = state.phone_s;
            if (s ~= nil) then local m = member_by(s.members, 'id', tid); nm = m and m.name or nil; end
            state.ent = { effect = effect, id = tid, name = nm or '?', at = now };
            if (nm ~= nil) then cfg.entrust = nm; end
            cfg.last.ent, cfg.last.ent_name = effect, nm or '';
        end
        save();
    end
    if (Q ~= nil and Q.items[Q.i] ~= nil and Q.items[Q.i].ma == name) then queue_next(now, cfg.gap); end
end

local function on_action(e)
    local me = my_id();
    if (me == nil or me == 0 or not state.is_geo) then return; end
    local act = parse_action(e);
    local now = os.clock();
    if (act.actor == me and (act.category == 4 or act.category == 6 or act.category == 8)) then
        on_my_action(act, now);
        return;
    end
    -- skillchains from anyone's resolution, every target and every action (xi_skillchains):
    -- a skillchain message makes the chain (and the burst window); a landed weapon skill or TP
    -- move with properties opens a new one; one without properties resets it
    if (SCX ~= nil) then
        local landed = SCX.on_action(act, now, state.chains, function (id) local idx = entity_by_id(id); return idx ~= nil and is_monster(idx); end);
        if (landed ~= nil) then haptic('tick'); end
        return;
    end
    if (act.category ~= 3 and act.category ~= 11) then return; end
    local t = act.targets[1];
    local a = t and t.actions[1];
    if (a == nil) then return; end
    local idx = entity_by_id(t.id);
    if (idx == nil or not is_monster(idx)) then return; end
    local sc = a.add_message and SC_MSG[a.add_message] or nil;
    local prev = state.chains[t.id];
    if (sc ~= nil) then
        local step = (prev and prev.step or 1) + 1;
        state.chains[t.id] = { name = sc, props = { sc }, sc = sc, step = step, at = now, till = now + math.max(4, 10 - step) };
        haptic('tick');
    elseif (not WS_MISS[a.message] and act.category == 3) then
        local ok, r = pcall(function () return AshitaCore:GetResourceManager():GetAbilityById(act.param); end);
        local name = ok and r and clean(r.Name[1]) or nil;
        local props = name and PROPS[name] or nil;
        if (props ~= nil) then
            state.chains[t.id] = { name = name, props = props, sc = nil, step = 1, at = now, till = now + 9 };
        end
    end
end

local DEATH_MSG = { [6] = true, [20] = true, [113] = true, [406] = true, [605] = true, [646] = true };
local function on_message(e)
    local target = struct.unpack('I', e.data, 0x08 + 1);
    local message = struct.unpack('H', e.data, 0x18 + 1) % 32768;
    if (DEATH_MSG[message]) then
        state.chains[target] = nil;
        if (state.ent.id == target) then state.ent = {}; end
    end
end

-- the chain you can close (on your target) and the skillchain you can burst (your target's, else the newest)
local function active_chains(s)
    for id, c in pairs(state.chains) do
        if (s.now >= c.till) then state.chains[id] = nil; end
    end
    local mine = s.target and state.chains[s.target.id] or nil;
    local close = (mine ~= nil and (SCX ~= nil and s.now >= mine.at or (SCX == nil and mine.at + 1.0 <= s.now))) and mine or nil;
    local burst, on_target = nil, false;
    if (mine ~= nil and mine.sc ~= nil) then
        burst, on_target = mine, true;
    else
        for _, c in pairs(state.chains) do
            if (c.sc ~= nil and (burst == nil or (c.hit or c.at) > (burst.hit or burst.at))) then burst = c; end
        end
    end
    return close, burst, on_target;
end

-- the burst strip's five spells for a skillchain, fixed for the window (tiles never move)
local function burst_spells(sc)
    local elems = BURST[sc] or {};
    local function tiers(base, list, n)
        local out = {};
        for _, t in ipairs(list) do
            if (#out >= n) then break; end
            if (knows_spell(base .. t)) then out[#out + 1] = base .. t; end
        end
        return out;
    end
    local out = {};
    local function add(el, single, ra)
        if (el == 8) then
            for _, n in ipairs({ 'Aspir III', 'Aspir II', 'Drain' }) do
                if (single > 0 and knows_spell(n)) then out[#out + 1] = { name = n, el = 8 }; single = single - 1; end
            end
            return;
        end
        local nk = NUKE[el];
        if (nk == nil) then return; end
        for _, n in ipairs(tiers(nk[1], TIERS, single)) do out[#out + 1] = { name = n, el = el }; end
        for _, n in ipairs(tiers(nk[2], RA_TIERS, ra)) do out[#out + 1] = { name = n, el = el }; end
    end
    if (#elems == 1) then add(elems[1], 3, 2);
    elseif (#elems == 2) then add(elems[1], 2, 1); add(elems[2], 2, 0);
    elseif (#elems >= 3) then add(elems[1], 2, 0); add(elems[2], 2, 0); add(elems[3], 1, 0); end
    while (#out > 5) do out[#out] = nil; end
    return out, elems;
end

---------------------------------------------------------------------------
-- Scans
---------------------------------------------------------------------------
local function scan()
    local rc = AshitaCore:GetMemoryManager():GetRecast();
    local t = {};
    for i = 0, 31 do
        local id, timer = rc:GetAbilityTimerId(i), rc:GetAbilityTimer(i);
        if (timer ~= nil and timer > 0 and (id ~= 0 or i == 0)) then t[id] = math.ceil(timer / 60); end
    end
    state.recast = t;
    if (state.dirty) then state.dirty = false; save(); end
end

---------------------------------------------------------------------------
-- Drawing
---------------------------------------------------------------------------
local ART, ART_GEN = nil, nil;
local function art()
    local sp = xi and xi.panel;   -- jobskin: a new skin (xi.panel.set_skin) lets the old pictures go: make them again
    local sg = (sp ~= nil and sp.skin ~= nil) and select(2, sp.skin()) or nil;
    if (sg ~= ART_GEN) then ART, ART_GEN = nil, sg; end
    if (ART == nil) then
        ART = {};
        local okc, crystal = pcall(require, 'xi.crystal');
        local shared = okc and crystal ~= nil and crystal.available ~= nil and crystal.available();
        for _, n in ipairs({ 'tile_normal', 'tile_ready', 'tile_lit', 'tile_dim', 'dot', 'dot_off' }) do
            local ref = nil;
            if (shared) then ref = crystal.art(n); end
            if (ref == nil) then
                local ok, r = pcall(skin.asset, n);
                ref = ok and r or nil;
            end
            ART[n] = ref;
        end
    end
    return ART;
end

local NINE_UV = 36 / 167;
local function nine(dl, ref, x, y, w, h, corner)
    local c = corner or math.floor(math.max(8, math.min(14, h * 0.24)));
    local xs = { x, x + c, x + w - c, x + w };
    local ys = { y, y + c, y + h - c, y + h };
    local us = { 0, NINE_UV, 1 - NINE_UV, 1 };
    for j = 1, 3 do
        for i = 1, 3 do
            dl:AddImage(ref, { xs[i], ys[j] }, { xs[i + 1], ys[j + 1] }, { us[i], us[j] }, { us[i + 1], us[j + 1] }, rgba(255, 255, 255, 255));
        end
    end
end

local OUTLINE = 1;   -- outline thickness; the burst strip raises it on the fine-grained game picture
local function otext(dl, x, y, color, str)
    local k = rgba(0, 0, 0, 210);
    for _, d in ipairs({ { -1, -1 }, { 0, -1 }, { 1, -1 }, { -1, 0 }, { 1, 0 }, { -1, 1 }, { 0, 1 }, { 1, 1 } }) do
        dl:AddText({ x + d[1] * OUTLINE, y + d[2] * OUTLINE }, k, str);
    end
    dl:AddText({ x, y }, skin.with_alpha(color, 255), str);
end
local function otext_center(dl, x, y, w, color, str) otext(dl, x + math.floor((w - skin.text_w(str)) / 2), y, color, str); end
local function otext_right(dl, xr, y, color, str) otext(dl, xr - skin.text_w(str), y, color, str); end

local function orb(dl, cx, cy, r, c)
    dl:AddCircleFilled({ cx, cy }, r + 1, rgba(0, 0, 0, 150));
    dl:AddCircleFilled({ cx, cy }, r, rgba(c[1], c[2], c[3], 255));
    dl:AddCircleFilled({ cx - r * 0.3, cy - r * 0.3 }, r * 0.35, rgba(255, 255, 255, 140));
end

-- shortens a spell name but keeps its tier: "Blizz. IV", never "Blizzard ."
local function fit_tier(str, w)
    if (skin.text_w(str) <= w) then return str; end
    local head, tier = str:match('^(.-)( [IVX]+)$');
    if (head == nil) then return skin.fit(str, w); end
    while (#head > 2 and skin.text_w(head .. '.' .. tier) > w) do head = head:sub(1, #head - 1); end
    return head .. '.' .. tier;
end

-- A recast as a dark sweep that shrinks clockwise from the top (the tile's longest recast seen is the whole turn).
local CDMAX = {};
local function sweep(dl, id, x, y, w, h, cd)
    local m = CDMAX[id];
    if (m == nil or cd > m) then m = cd; CDMAX[id] = m; end
    local frac = (m > 0) and math.min(1, cd / m) or 0;
    if (frac <= 0) then return; end
    local cx, cy, r = x + w / 2, y + h / 2, math.min(w, h) / 2 - 2;
    local n = math.max(2, math.ceil(28 * frac));
    local a0, a1 = -math.pi / 2, -math.pi / 2 + 2 * math.pi * frac;
    local col = rgba(2, 3, 14, 150);
    local px, py = cx + r * math.cos(a0), cy + r * math.sin(a0);
    for i = 1, n do
        local a = a0 + (a1 - a0) * i / n;
        local qx, qy = cx + r * math.cos(a), cy + r * math.sin(a);
        dl:AddTriangleFilled({ cx, cy }, { px, py }, { qx, qy }, col);
        px, py = qx, qy;
    end
end

--[[ A tile.
  o.label, o.sub (wide), o.right (wide), o.orb {r,g,b}, o.fallback (letters when no orb)
  o.wide   icon left, text beside it; otherwise icon above the label
  o.on     green (active)   o.tone 'gold' | 'violet' | 'armed'   o.dim   o.cd seconds
  o.bar    { frac, {r,g,b} } thin gauge along the bottom
  o.warn   amber pulsing ring (0..1)   o.glow {r,g,b} pulsing ring in that colour (chain closer)
  o.mark   small green tag bottom right   o.badge text top right
  o.center icon in the middle, name under it; o.kind small heading top left, o.right value top right (bigger),
           o.orb2 a second orb beside the first, o.icon a picture instead of the orb, o.sub a line under the name
--]]
local function ptile(dl, id, x, y, w, h, o, swiping)
    if (KB.pic ~= nil) then KB.pic(o); end   -- (icon audit) a picture for a tile that names none: its pic / label's generated one
    do   -- landscape (xi_land): the page's next cell; past the 16th, not drawn
        local lx, ly, lw, lh = XLD.cell();
        if (lx == false) then return false; end
        if (lx ~= nil and KB.MT ~= nil and XLD.matte()) then return KB.MT.tile(dl, id, lx, ly, lw, o) and not P.swiping; end   -- the Matte black look
        if (lx ~= nil and XLD.round ~= nil and XLD.round()) then   -- landscape's fans: the shared round tile, its name arched over it
            return KB.round_tile(dl, id, lx, ly, lw, lh, o) and not P.swiping;
        end
        if (lx ~= nil) then x, y, w, h = lx, ly, lw, lh; o.sub, o.right, o.wide, o.center, o.kind = nil, nil, nil, nil, nil; o.label = XLD.fit(o.label, lw); end
    end
    imgui.SetCursorScreenPos({ x, y });
    local clicked = imgui.InvisibleButton(id, { w, h });
    local down = imgui.IsItemActive();
    local fs = imgui.GetFontSize();
    local ios = (KB.ios_face ~= nil and KB.ios());   -- (fullui iOS: no crystal faces)
    local A = ios and {} or art();
    local face = A.tile_normal;
    if (o.on) then face = A.tile_lit or face; end
    if ((o.tone == 'gold' or o.tone == 'armed') and not o.dim) then face = A.tile_ready or face; end
    if (o.dim or (o.cd ~= nil and o.cd > 0)) then face = A.tile_dim or face; end
    local T, TC, TR = skin.text, skin.text_center, skin.text_right;
    if (ios) then
        KB.ios_face(dl, x, y, w, h, o, down);
    elseif (face ~= nil) then
        nine(dl, face, x, y, w, h);
        if (o.tone == 'violet') then dl:AddRectFilled({ x + 3, y + 3 }, { x + w - 3, y + h - 3 }, rgba(120, 70, 220, 70), 4); end
        if (down) then dl:AddRectFilled({ x + 2, y + 2 }, { x + w - 2, y + h - 2 }, rgba(255, 255, 255, 40), 4); end
        T, TC, TR = otext, otext_center, otext_right;
    else
        local top, bot = { 58, 70, 124 }, { 20, 26, 62 };
        if (o.on) then top, bot = { 54, 132, 100 }, { 16, 60, 44 }; end
        if (o.tone == 'gold' or o.tone == 'armed') then top, bot = { 150, 104, 40 }, { 66, 40, 12 }; end
        if (o.tone == 'violet') then top, bot = { 92, 66, 170 }, { 34, 22, 80 }; end
        skin.gradient(dl, x, y, w, h, top, bot, 255);
        dl:AddRect({ x, y }, { x + w, y + h }, skin.with_alpha(o.on and { 170, 245, 205 } or skin.GILT, down and 255 or 190), 5, 0, down and 2 or 1);
    end
    local fill = o.icon ~= nil and not o.wide and o.pics == nil and KB.icon_fill ~= nil;   -- (icons) the picture fills the tile, the name on its dark foot
    if (fill) then KB.icon_fill(dl, o.icon, x, y, w, h, { dim = o.dim, cd = o.cd, on = o.on, tone = (o.tone == 'armed') and 'gold' or o.tone }, down); T, TC, TR = otext, otext_center, otext_right; end
    if (o.glow ~= nil) then
        local c = o.glow;
        dl:AddRectFilled({ x + 2, y + 2 }, { x + w - 2, y + h - 2 }, rgba(c[1], c[2], c[3], 60), 4);
        if (o.fx ~= nil) then XF.fx(dl, o.fx, x + 2, y + 2, w - 4, h - 4, os.clock(), 1.4); end   -- the skillchain's element (xi_fx)
        dl:AddRect({ x, y }, { x + w, y + h }, rgba(c[1], c[2], c[3], math.floor(170 + 85 * math.sin(os.clock() * 5))), 6, 0, 2);
    end
    XR.under(dl, x, y, w, h, o);   -- a WS: fills with TP under its name, rim and tier dots at 1000
    if (KB.VFX ~= nil and not o.wide) then pcall(KB.VFX.tile, dl, id, x, y, w, h, o, clicked and not swiping); end   -- (vfx) over the icon, under the name
    local bar_h = o.bar and 4 or 0;
    if (o.wide) then
        local tx = x + 7;
        local ih = h - bar_h;
        if (o.icon ~= nil) then   -- (icon audit) its picture at the left
            local isz = math.min(ih - 6, 30);
            skin.image(dl, o.icon, x + 6, y + math.floor((ih - isz) / 2), isz, isz); tx = x + 12 + isz;
        elseif (o.orb ~= nil) then
            local r = math.floor(math.min(ih - 10, 20) / 2);
            orb(dl, x + 7 + r, y + math.floor(ih / 2), r, o.orb);
            tx = x + 7 + r * 2 + 6;
        end
        local right_w = o.right and (skin.text_w(o.right) + 8) or 0;
        local room = x + w - tx - 5 - right_w;
        local y1, y2 = y + math.floor(ih / 2) - fs + 1, y + math.floor(ih / 2);
        if (o.sub ~= nil and o.sub_below) then      -- name on top, detail under it
            T(dl, tx, y1, o.label_color or C.white, skin.fit(o.label or '', x + w - tx - 5));
            T(dl, tx, y2, o.sub_color or C.dim, skin.fit(o.sub, room));
            if (o.right ~= nil) then TR(dl, x + w - 6, y2, o.right_color or C.gold, o.right); end
        elseif (o.sub ~= nil) then                  -- small heading on top, name and value under it
            T(dl, tx, y1, o.sub_color or C.dim, skin.fit(o.sub, x + w - tx - 5));
            T(dl, tx, y2, o.label_color or C.white, skin.fit(o.label or '', room));
            if (o.right ~= nil) then TR(dl, x + w - 6, y2, o.right_color or C.gold, o.right); end
        else
            if (o.label ~= nil) then T(dl, tx, y + math.floor((ih - fs) / 2), o.label_color or C.white, skin.fit(o.label, room)); end
            if (o.right ~= nil) then TR(dl, x + w - 6, y + math.floor((ih - fs) / 2), o.right_color or C.gold, o.right); end
        end
    elseif (o.center) then
        local ih = h - bar_h - 1;
        local top = (o.kind ~= nil or o.right ~= nil);
        local lines = (o.label ~= nil and 1 or 0) + (o.sub ~= nil and 1 or 0);
        local ly = y + ih - lines * fs - 1;
        local iy0 = y + 2 + (top and (fs - 2) or 0);
        local room = ly - iy0;
        local r = math.floor(math.min(room - 2, w * 0.3, 26) / 2);
        local cx, cy = x + math.floor(w / 2), iy0 + math.floor(room / 2);
        local rw = 0;
        if (o.right ~= nil) then   -- the timer, a size up
            imgui.SetWindowFontScale(0.74);
            rw = skin.text_w(o.right) + 4;
            TR(dl, x + w - 5, y + 1, o.right_color or C.gold, o.right);
            imgui.SetWindowFontScale(0.62);
        end
        if (o.kind ~= nil) then   -- the heading: whole when it fits beside the timer, else its first letter
            local kind = o.kind;
            if (skin.text_w(kind) > w - 10 - rw) then kind = kind:sub(1, 1); end
            T(dl, x + 5, y + 2, o.kind_color or C.dim, kind);
        end
        if (not fill and r >= 3 and (o.cd == nil or o.cd <= 0 or o.icon ~= nil)) then
            if (o.pics ~= nil and o.pics[1] ~= nil and o.pics[2] ~= nil) then   -- (icon audit) a set: its two bubbles' pictures
                skin.image(dl, o.pics[1], cx - r * 2 - 1, cy - r, r * 2, r * 2); skin.image(dl, o.pics[2], cx + 1, cy - r, r * 2, r * 2);
            elseif (o.icon ~= nil) then skin.image(dl, o.icon, cx - r, cy - r, r * 2, r * 2);
            elseif (o.orb ~= nil and o.orb2 ~= nil) then orb(dl, cx - r - 1, cy, r, o.orb); orb(dl, cx + r + 1, cy, r, o.orb2);
            elseif (o.orb ~= nil) then orb(dl, cx, cy, r, o.orb);
            elseif (o.fallback ~= nil) then
                dl:AddCircleFilled({ cx, cy }, r + 1, rgba(0, 0, 0, 150));
                dl:AddCircleFilled({ cx, cy }, r, rgba(52, 96, 190, 255));
                if (r * 2 >= fs) then TC(dl, x, cy - math.floor(fs / 2), w, o.fallback_color or C.white, o.fallback); end
            end
        end
        if (o.label ~= nil) then TC(dl, x, ly, w, o.label_color or C.white, fit_tier(o.label, w - 4)); end
        if (o.sub ~= nil) then TC(dl, x, ly + fs, w, o.sub_color or C.dim, skin.fit(o.sub, w - 4)); end
    else
        local room = h - ((o.label ~= nil) and (fs + 2) or 4);
        local isz = math.max(8, math.min(room - 4, w - 8, 22));
        local cy = y + 2 + math.floor(room / 2);
        if (not fill and (o.cd == nil or o.cd <= 0)) then
            if (o.orb ~= nil) then orb(dl, x + math.floor(w / 2), cy, math.floor(isz / 2), o.orb);
            elseif (o.fallback ~= nil) then TC(dl, x, cy - math.floor(fs / 2), w, o.fallback_color or C.gold, o.fallback); end
        end
        if (o.label ~= nil) then TC(dl, x, y + h - fs - 1, w, o.label_color or C.white, fit_tier(o.label, w - 4)); end
    end
    if (o.bar ~= nil) then
        local c = o.bar[2] or C.green;
        skin.strip(dl, x + 5, y + h - 7, w - 10, 3, o.bar[1], c, { math.floor(c[1] * 0.6), math.floor(c[2] * 0.6), math.floor(c[3] * 0.6) });
    end
    if (o.dim and face == nil) then
        if (ios) then KB.ios_shade(dl, x, y, w, h, 130);
        else dl:AddRectFilled({ x + 1, y + 1 }, { x + w - 1, y + h - 1 }, rgba(6, 6, 22, 150), 5); end
    end
    if (o.cd ~= nil and o.cd > 0) then
        if (ios) then KB.ios_shade(dl, x, y, w, h, 150);
        else dl:AddRectFilled({ x + 1, y + 1 }, { x + w - 1, y + h - 1 }, rgba(4, 4, 16, face and 50 or 140), 5); end
        sweep(dl, id, x, y, w, h, o.cd);
        local room = h - ((o.label ~= nil and not o.wide) and (fs + 2) or 0);
        TC(dl, x, y + math.floor((room - fs) / 2), w, C.white, skin.fmt_cd(o.cd));
    else
        CDMAX[id] = nil;
    end
    if (o.badge ~= nil) then TR(dl, x + w - 3, y + 2, o.badge_color or C.white, o.badge); end
    if (o.mark ~= nil) then
        local mw = skin.text_w(o.mark) + 6;
        dl:AddRectFilled({ x + w - mw - 2, y + 2 }, { x + w - 2, y + fs + 3 }, rgba(150, 232, 196, 235), 3);
        dl:AddText({ x + w - mw + 1, y + 2 }, rgba(8, 40, 28, 255), o.mark);
    end
    if (o.tone == 'armed') then dl:AddRect({ x, y }, { x + w, y + h }, rgba(255, 207, 107, 255), 6, 0, 2); end
    XR.over(dl, x, y, w, h, o, o.glow);   -- a closer: time left; not engaged: the queue's step
    if (o.warn ~= nil and o.warn > 0) then
        dl:AddRect({ x - 1, y - 1 }, { x + w + 1, y + h + 1 }, rgba(255, 176, 87, math.floor(120 + 135 * o.warn)), 7, 0, 2);
    end
    return clicked and not swiping;
end

local function row(x, w, n, gap)
    local cw = (w - gap * (n - 1)) / n;
    return function (i) return math.floor(x + (i - 1) * (cw + gap)), math.floor(cw); end;
end
local function letters(name)
    local s = name:gsub('[^%a ]', '');
    local a, b = s:match('^(%a)%a*%s+(%a)');
    if (a ~= nil) then return (a .. b):upper(); end
    return s:sub(1, 2);
end
local function left_text(sec)
    if (sec == nil) then return nil; end
    if (sec < 0) then return 'up'; end
    return skin.fmt_cd(math.floor(sec));
end

local function ja_tile(dl, id, x, y, w, h, name, s, extra)
    local sure = SP[name] and armed(name);
    local o = { label = sure and 'Sure?' or (SHORT[name] or name), label_color = sure and C.amber or nil, fallback = letters(name),
        center = true, icon = XI and XI.ja(name) or nil,
        cd = recast(name), tone = SP[name] and 'violet' or nil, warn = sure and s.pulse or nil, dim = not knows(name) };
    if (extra) then for k, v in pairs(extra) do o[k] = v; end end
    if (ptile(dl, id, x, y, w, h, o, P.swiping) and knows(name)) then
        if (SP[name] and not armed(name)) then arm(name);
        else state.arm[name] = nil; send(('/ja "%s" <me>'):format(name)); end
    end
end

local function phone_header(dl, x, y, w, s)
    local fs = imgui.GetFontSize();
    imgui.SetCursorScreenPos({ x, y });
    if (imgui.InvisibleButton('##geo_name', { 74, fs + 2 }) and not P.swiping) then P.page, P.off = 1, 0; end
    skin.text(dl, x, y, C.gold, PAGES[P.page]);
    local dx = x + skin.text_w(PAGES[P.page]) + 8;
    local A = (KB.ios_face ~= nil and KB.ios()) and {} or art();   -- (fullui iOS: plain page dots)
    for i = 1, #PAGES do
        local on = i == P.page;
        local dot = on and A.dot or A.dot_off;
        if (dot ~= nil) then
            local d = math.floor(fs * 0.8);
            dl:AddImage(dot, { dx, y + math.floor((fs - d) / 2) }, { dx + d, y + math.floor((fs - d) / 2) + d }, { 0, 0 }, { 1, 1 }, rgba(255, 255, 255, 255));
            dx = dx + d + 3;
        else
            dl:AddRectFilled({ dx, y + fs / 2 - 2 }, { dx + (on and 10 or 4), y + fs / 2 + 2 }, on and rgba(255, 207, 107, 255) or rgba(86, 102, 156, 255), 2);
            dx = dx + (on and 13 or 7);
        end
    end
    -- what the band is doing, else a warning, else the open chain
    local text, color = nil, C.cyan;
    if (Q ~= nil) then
        local it = Q.items[Q.i];
        local what = it and (it.ja and (SHORT[it.ja] or it.ja) or it.ma) or '';
        text, color = Q.wait and (what .. ': ' .. Q.wait) or (what .. ' ...'), C.green;
    elseif (state.note ~= nil and s.now < state.note_till) then
        text, color = state.note, C.amber;
    elseif (s.chain_any ~= nil) then   -- seconds until it closes (amber: until a closer can land; red: the last 2)
        text, color = XR.note(s.chain_any, s.now, SC_COLOR[s.chain_any.props[1]] or C.cyan);
    elseif (P.page == 1) then
        local parts = {};
        if (knows('Blaze of Glory')) then local cd = recast('Blaze of Glory'); parts[#parts + 1] = cd > 0 and ('Blaze ' .. skin.fmt_cd(cd)) or 'Blaze ready'; end
        if (knows('Ecliptic Attrition')) then local cd = recast('Ecliptic Attrition'); parts[#parts + 1] = cd > 0 and ('Ecliptic ' .. skin.fmt_cd(cd)) or 'Ecliptic ready'; end
        text, color = table.concat(parts, '  '), C.dim;
    end
    local right = ('MP %d'):format(s.mp);
    local bx = dx + 8;
    local bw = 46;
    skin.strip(dl, bx, y + math.floor(fs / 2) - 3, bw, 6, s.mpp / 100, C.mp_a, C.mp_b);
    skin.text(dl, bx + bw + 5, y, C.cyan, right);
    local used = bx + bw + 5 + skin.text_w(right) + 8;
    -- TP: a small bar with the weapons' TP bonus striped (xi_tp), alive with the open chain's element
    do
        local tb = 46;
        local tby = y + math.floor(fs / 2) - 3;
        local ready = s.tp >= 1000;
        local tright = XT.text(s.tp, s.tp_bonus);
        skin.strip(dl, used, tby, tb, 6, math.min(1, s.tp / 3000), ready and C.tpws_a or C.tp_a, ready and C.tpws_b or C.tp_b);
        XT.stripe(dl, used, tby, tb, s.tp, s.tp_bonus, s.now);
        local fxk = (s.chain and XF.FX_OF[s.chain.props[1]]) or (ready and 'tp' or nil);
        if (fxk ~= nil) then XF.fx(dl, fxk, used - 2, y - 1, tb + 4, fs + 3, s.now, 1); end
        skin.text(dl, used + tb + 5, y, ready and C.gold or C.dim, tright);
        used = used + tb + 5 + skin.text_w(tright) + 8;
    end
    if (text ~= nil and text ~= '') then skin.text_right(dl, x + w, y, color or C.cyan, skin.fit(text, x + w - used)); end
    if (s.chain_any ~= nil) then XR.bar(dl, x, y + fs + 1, w, XR.window(s.chain_any, s.now), SC_COLOR[s.chain_any.props[1]] or C.green, 2); end   -- the chain's time, the whole width
    return y + fs + 4;
end

-- Bubbles: the three slots, the sets, luopan care
local WS_SHORT = { ['Black Halo'] = 'B.Halo', ['Hexa Strike'] = 'Hexa', ['Realmrazer'] = 'Realmrz.', ['Flash Nova'] = 'F.Nova',
    ['Exudation'] = 'Exudat.', ['True Strike'] = 'True Str.', ['Skullbreaker'] = 'Skullbr.', ['Brainshaker'] = 'Brainsh.',
    ['Seraph Strike'] = 'Seraph', ['Shining Strike'] = 'Shining', ['Shattersoul'] = 'Shatter.', ['Retribution'] = 'Retrib.',
    ['Spirit Taker'] = 'Sp.Taker', ['Earth Crusher'] = 'E.Crush.', ['Shell Crusher'] = 'Sh.Crush.', ['Cataclysm'] = 'Catacl.' };
local function ws_list(max)
    local out = {};
    for _, n in ipairs(WS_ORDER) do
        if (has_ws(n)) then out[#out + 1] = n; end
        if (#out >= max) then break; end
    end
    return out;
end
-- the three on the Bubbles page: the ones chosen with /geo ws, else the first three the weapon has
local function main_ws()
    local out, seen = {}, {};
    for _, n in ipairs(cfg.ws or {}) do
        if (#out < 3 and has_ws(n)) then out[#out + 1] = n; seen[n] = true; end
    end
    for _, n in ipairs(ws_list(8)) do
        if (#out >= 3) then break; end
        if (not seen[n]) then out[#out + 1] = n; end
    end
    return out;
end
local function ws_tile(dl, id, x, y, w, h, n, s, short)
    if (n == nil) then
        ptile(dl, id, x, y, w, h, { label = 'WS', fallback = '-', dim = true, center = true }, P.swiping);
        return;
    end
    local ready = s.tp >= 1000;
    local res = s.chain and chain_result(s.chain.props, n) or nil;
    local label = n;
    if (skin.text_w(label) > w - 4) then label = WS_SHORT[n] or n; end
    if (ptile(dl, id, x, y, w, h, XR.ws_opts({ label = label, fallback = letters(n), tone = ready and 'gold' or nil, center = true, icon = XI and XI.ws(n) or nil,
            badge = res and res:sub(1, 4) or nil, badge_color = C.green, glow = res and SC_COLOR[res] or nil, fx = res and XF.FX_OF[res] or nil },
            s.tp, s.tp_bonus, res and XR.window(s.chain, s.now) or nil, n), P.swiping)) then
        if (ready) then XR.fire(n, send); else haptic('error'); end   -- engaged: /ws; not engaged on a monster: the packet, then /attack (xi_wsq)
    end
end

local function page_bubbles(dl, x, y, w, rh, s)
    -- five across on every row (Onzozo 2026-12-04): Indi, Geo, Entrust, Full Circle, Life Cycle / the sets /
    -- three weapon skills, Bolster, Ecliptic Attrition. Icon in the middle, name under it, timer top right.
    local at5 = row(x, w, 5, 4);
    local low = { 255, 106, 90 };
    local function care(i, name, id)
        local tx, tw = at5(i);
        local extra = nil;
        if (name == 'Life Cycle' and s.luopan ~= nil and s.luopan.hp <= 40 and recast(name) == 0 and knows(name)) then
            extra = { warn = s.pulse, tone = 'gold', badge = 'low', badge_color = C.amber };
        elseif (name ~= 'Bolster' and s.luopan == nil) then
            extra = { dim = true };
        end
        ja_tile(dl, id, tx, y, tw, rh, name, s, extra);
    end
    do  -- Indi
        local tx, tw = at5(1);
        local effect = cfg.slots.indi;
        local up = s.indi_left ~= nil and state.indi.effect == effect;
        local other = s.indi_left ~= nil and state.indi.effect ~= nil and state.indi.effect ~= effect;
        local left = up and s.indi_left or nil;
        local soon = left ~= nil and left >= 0 and left < 20;
        if (ptile(dl, '##geo_slot_indi', tx, y, tw, rh, { center = true, label = other and ('now ' .. state.indi.effect) or effect, pic = 'Indi-' .. ((other and state.indi.effect) or effect), orb = effect_color(effect),
                kind = 'INDI', kind_color = (soon or other) and C.amber or nil, label_color = other and C.amber or nil,
                right = left_text(left), right_color = soon and C.amber or C.gold,
                bar = left and { left < 0 and 1 or math.min(1, left / math.max(1, cfg.indi_dur)), soon and C.amber or C.green } or nil,
                warn = soon and s.pulse or nil, on = up and not soon }, P.swiping)) then
            tap_slot('indi', s);
        end
    end
    do  -- Geo
        local tx, tw = at5(2);
        local effect = cfg.slots.geo;
        local lp = s.luopan;
        local cur = state.geo.effect;
        local same = lp ~= nil and (cur == nil or cur == effect);
        local weak = lp ~= nil and lp.hp <= 30;
        local sure = armed('geo');
        local label, lc = effect, nil;
        if (sure) then label, lc = 'Replace?', C.amber;
        elseif (lp ~= nil and not same) then label, lc = 'now ' .. cur, C.amber; end
        if (ptile(dl, '##geo_slot_geo', tx, y, tw, rh, { center = true, label = label, pic = 'Geo-' .. ((lp ~= nil and not same and not sure and cur) or effect), label_color = lc, orb = effect_color(effect),
                kind = 'GEO', kind_color = (sure or weak or (lp ~= nil and not same)) and C.amber or nil,
                right = lp and ('%d%%'):format(lp.hp) or nil, right_color = weak and C.red or C.gold,
                bar = lp and { lp.hp / 100, weak and low or C.green } or nil,
                warn = (sure or weak) and s.pulse or nil, on = same and not weak, tone = sure and 'armed' or nil }, P.swiping)) then
            tap_slot('geo', s);
        end
    end
    do  -- Entrust
        local tx, tw = at5(3);
        local effect = cfg.slots.ent;
        local left = s.ent_left;
        local up = left ~= nil and state.ent.effect == effect;
        local m = entrust_member(s);
        local who = up and state.ent.name or (m and m.name or nil);
        local cd = (not up) and recast('Entrust') or 0;
        if (ptile(dl, '##geo_slot_ent', tx, y, tw, rh, { center = true, label = who and effect or 'No target', pic = who and ('Indi-' .. effect) or 'Entrust', label_color = (not who) and C.dim or nil,
                orb = effect_color(effect), kind = who and skin.fit('ENT ' .. who, tw - 10) or 'ENT',
                right = up and left_text(left) or (cd > 0 and skin.fmt_cd(cd) or nil),
                right_color = up and C.gold or C.dim, bar = up and { math.min(1, left / math.max(1, cfg.indi_dur)), C.green } or nil,
                on = up, dim = (not up) and (cd > 0 or m == nil) }, P.swiping)) then
            tap_slot('ent', s);
        end
    end
    care(4, 'Full Circle', '##geo_care1');
    care(5, 'Life Cycle', '##geo_care2');
    y = y + rh + 4;
    -- sets
    local names = {};
    for i = 1, math.min(4, #cfg.sets) do names[#names + 1] = cfg.sets[i].name; end
    names[#names + 1] = 'Custom';
    for i, name in ipairs(names) do
        local tx, tw = at5(i);
        local st = set_by_name(name);
        local sub = st.indi .. '+' .. st.geo;
        if (skin.text_w(sub) > tw - 6) then sub = st.indi:sub(1, 4) .. '+' .. st.geo:sub(1, 4); end
        if (ptile(dl, '##geo_set' .. i, tx, y, tw, rh, { center = true, label = name, sub = sub, orb = effect_color(st.indi), orb2 = effect_color(st.geo),
                pic = 'Geo-' .. st.geo, pics = XI and { XI.ma('Indi-' .. st.indi), XI.ma('Geo-' .. st.geo) } or nil,   -- (icon audit) the set's two bubbles
                on = cfg.active == name }, P.swiping)) then
            run_set(name, s);
        end
    end
    y = y + rh + 4;
    -- three weapon skills (fixed places: a missing one leaves a dim tile), Bolster, Ecliptic Attrition
    local ws = main_ws();
    for i = 1, 3 do
        local tx, tw = at5(i);
        ws_tile(dl, '##geo_bws' .. i, tx, y, tw, rh, ws[i], s);
    end
    care(4, 'Bolster', '##geo_care3');
    care(5, 'Ecliptic Attrition', '##geo_care4');
end

-- Buffs / Debuffs: where it goes on the left, twelve effects
local DEST = { { 'indi', 'INDI', 'on you' }, { 'geo', 'GEO', 'luopan' }, { 'ent', 'ENTRUST', nil } };
local function page_pick(dl, x, y, w, rh, s, which)
    local list = which == 1 and BUFFS or DEBUFFS;
    local at = row(x, w, 5, 4);
    local dest = state.dest[which];
    local dx, dw = at(1);
    for r, d in ipairs(DEST) do
        local sub = d[3];
        if (d[1] == 'ent') then local m = entrust_member(s); sub = m and m.name or 'no one'; end
        if (ptile(dl, '##geo_dest' .. which .. r, dx, y + (r - 1) * (rh + 4), dw, rh, { wide = true, label = d[2], sub = sub, sub_below = true,
                tone = dest == d[1] and 'armed' or nil, label_color = dest == d[1] and C.gold or nil }, P.swiping)) then
            state.dest[which] = d[1];
            haptic('tick');
        end
    end
    local luopan_effect = s.luopan and state.geo.effect or nil;
    local indi_effect = s.indi_left and state.indi.effect or nil;
    local ent_effect = s.ent_left and state.ent.effect or nil;
    for i, effect in ipairs(list) do
        local r, c = math.floor((i - 1) / 4), (i - 1) % 4 + 2;
        local tx, tw = at(c);
        local mark = (indi_effect == effect and 'INDI') or (luopan_effect == effect and 'GEO') or (ent_effect == effect and 'ENT') or nil;
        local kind = dest == 'geo' and 'Geo-' or 'Indi-';
        if (ptile(dl, '##geo_fx' .. which .. '_' .. i, tx, y + r * (rh + 4), tw, rh, { label = effect, orb = effect_color(effect), mark = mark, icon = XI and XI.ma(kind .. effect) or nil,
                dim = not knows_spell(kind .. effect) }, P.swiping)) then
            pick(effect, dest, s);
        end
    end
end

local function page_fight(dl, x, y, w, rh, s)
    local at = row(x, w, 5, 4);
    local ws = ws_list(5);
    if (#ws == 0) then
        skin.text(dl, x + 4, y + math.floor((rh - imgui.GetFontSize()) / 2), C.dim, 'No weapon skills for the weapon in hand.');
    end
    for i, n in ipairs(ws) do
        local tx, tw = at(i);
        ws_tile(dl, '##geo_ws' .. i, tx, y, tw, rh, n, s);
    end
    y = y + rh + 4;
    local used = {};
    for n, line in ipairs(FIGHT_SLOTS) do
        local name;
        for _, c in ipairs(line) do if (not used[c] and knows_spell(c)) then name = c; break; end end
        local dim = name == nil;
        name = name or line[1];
        used[name] = true;
        local tx, tw = at(n);
        local sp = spell(name);
        local c = skin.ELEMENT_COLOR[(sp and sp.element) or (name:find('Cure') and 7 or 8)] or skin.ELEMENT_COLOR[8];
        if (ptile(dl, '##geo_sp' .. n, tx, y, tw, rh, { label = name, orb = c, cd = spell_cd(name), dim = dim, icon = XI and XI.ma(name) or nil }, P.swiping) and not dim) then
            local tgt = SPELL_ON_ME[name] and '<me>' or (SPELL_ON_PARTY[name] and '<stpt>' or '<t>');
            send(('/ma "%s" %s'):format(name, tgt));
        end
    end
    y = y + rh + 4;
    for n = 1, 5 do   -- fixed: a JA you lack is dimmed in place (ja_tile)
        local tx, tw = at(n);
        ja_tile(dl, '##geo_fja' .. n, tx, y, tw, rh, FIGHT_JA[n], s, nil);
    end
end

local function page_gear(dl, x, y, w, rh, s)
    local at = row(x, w, 5, 4);
    local r1 = {
        -- burst gear goes on by itself for the burst window: lit while it is on, nothing to press
        { label = 'Auto burst', on = LT.on('MagicBurst'), dim = not LT.on('MagicBurst'), fn = function () note('Burst gear goes on by itself while a burst window is open.', 3); end },
        { label = 'Free nuke', on = LT.on('FreeNuke'), fn = function () LT.flip('FreeNuke'); end },
        { label = 'Occult Ac.', on = LT.on('OccultAcumen'), fn = function () LT.flip('OccultAcumen'); end },
        { label = 'Auto Blaze', on = cfg.blaze, fn = function () cfg.blaze = not cfg.blaze; save(); end },
        { label = 'Auto Eclip.', on = cfg.ecliptic, fn = function () cfg.ecliptic = not cfg.ecliptic; save(); end },
    };
    for i, it in ipairs(r1) do
        local tx, tw = at(i);
        if (ptile(dl, '##geo_g1' .. i, tx, y, tw, rh, { label = it.label, on = it.on, fallback = it.on and 'ON' or 'off',
                fallback_color = it.on and C.green or C.dim, dim = it.dim }, P.swiping)) then it.fn(); end
    end
    y = y + rh + 4;
    local r2 = {
        { label = 'Warp', fn = function () lac_send('warp'); end },
        { label = 'Unlock', fn = function () lac_send('unlock'); end },
        { label = 'Gear status', fn = function () lac_send('status'); end },
        { label = 'Stop', dim = Q == nil, fn = function () queue_stop(nil); note('Stopped.', 2); end },
    };
    local n = 0;
    for i, it in ipairs(r2) do
        n = i;
        local tx, tw = at(i);
        if (ptile(dl, '##geo_g2' .. i, tx, y, tw, rh, { label = it.label, dim = it.dim, fallback = letters(it.label) }, P.swiping)) then it.fn(); end
    end
    local okl, lockstyle = pcall(require, 'lockstyle');
    if (okl and type(lockstyle) == 'table' and lockstyle.tile ~= nil) then
        local tx, tw = at(n + 1);
        local px, py, pw, ph = XLD.place(tx, y, tw, rh);
        if (px ~= nil) then lockstyle.tile('##geo_lockstyle', px, py, pw, ph, { swiping = P.swiping }); end
    end
end

-- Burst nodules: while a skillchain can be burst, five half-circles rise out of the band's top
-- edge (the bottom of the game picture) and sink back when the window closes. Always the same
-- five places. The game picture counts in finer units than the band, so every size here is
-- multiplied by k (game picture width / 466, the band's width in points).
local SLIDE = { v = 0, b = nil };
local function burst_body(dl, x, y, w, h, s, k, b, rise, live)
    b = b or state.burst;
    if (b == nil) then return; end
    local items = {};
    for i, sp in ipairs(b.spells) do
        local name, tier = sp.name:match('^(.-)%s+([IVX]+)$');
        if (name == nil) then name, tier = sp.name, ''; end
        local cd = spell_cd(sp.name);
        items[i] = { name = name, tier = tier, el = sp.el, cd = (cd ~= nil and cd > 0) and cd or 0, tap = function ()
            LT.burst(true);
            send(('/ma "%s" %s'):format(sp.name, b.on_target and '<t>' or '<bt>'));
        end };
    end
    -- xi_burst draws them: five fixed places, the game picture's scale
    local bc = b.chain or {};
    NODULES.body(dl, x, y, w, h, k or 1, items, rise or 1, live, { phone = PHONE, slots = 5, id = '##geo_mb',
        win = b.till and { left = b.till - os.clock(), span = b.till - (bc.hit or bc.at or os.clock()) } or nil,   -- the burst window's time left
        refuse = function () haptic('error'); end });
end

local WIN_FLAGS = nil;
local function burst_window(s)
    local want = state.burst ~= nil and #state.burst.spells > 0;
    SLIDE.v = SLIDE.v + ((want and 1 or 0) - SLIDE.v) * 0.25;
    if (want) then SLIDE.b = state.burst; end
    if (SLIDE.b == nil or SLIDE.v < 0.03) then
        if (not want) then SLIDE.b = nil; SLIDE.v = 0; end
        return;
    end
    local ok, err = pcall(function ()
        if (WIN_FLAGS == nil) then
            WIN_FLAGS = bit.bor(ImGuiWindowFlags_NoTitleBar or 0, ImGuiWindowFlags_NoResize or 0, ImGuiWindowFlags_NoMove or 0,
                ImGuiWindowFlags_NoScrollbar or 0, ImGuiWindowFlags_NoSavedSettings or 0, ImGuiWindowFlags_NoBackground or 0,
                ImGuiWindowFlags_NoFocusOnAppearing or 0, ImGuiWindowFlags_NoNav or 0);
        end
        local io = imgui.GetIO();
        local ds = io.DisplaySize;
        local dw, dh = (ds.x or ds[1] or 640), (ds.y or ds[2] or 480);
        -- only the top half of each circle is inside the window: the picture's foot, or in landscape
        -- above the band's bar (xi_land)
        local wx, wy, w, h, k = XLD.nodules(dw, dh, PHONE);
        imgui.SetNextWindowPos({ wx, wy }, ImGuiCond_Always or 0);
        imgui.SetNextWindowSize({ w, h }, ImGuiCond_Always or 0);
        imgui.PushStyleVar(ImGuiStyleVar_WindowPadding, { 0, 0 });
        if (imgui.Begin('##geoband_burst', true, WIN_FLAGS)) then
            local x, y = v2(imgui.GetCursorScreenPos());
            burst_body(imgui.GetWindowDrawList(), x, y, w, h, s, k, SLIDE.b, SLIDE.v, want);
        end
        imgui.End();
        imgui.PopStyleVar(1);
    end);
    if (not ok and state.burst_err ~= tostring(err)) then state.burst_err = tostring(err); msg('burst nodules: ' .. tostring(err)); end
end

local function phone_draw(w, h)
    local s = state.phone_s;
    imgui.SetWindowFontScale(0.62);
    if (s == nil or not state.is_geo) then
        imgui.TextDisabled('geoband: waiting for the game.');
        return;
    end
    if (KB.level_page(w, h, 'GEO')) then return; end   -- leveling: only what works now (xi_usable)
    if (KB.matte()) then   -- the Matte black look (xi_matte): the five tabs (xi_tabs), its own pages in them
        local c = s.chain_any;
        local win = c and XR.window(c, s.now) or nil;
        local wc = win and XR.col(win, SC_COLOR[c.props[1]] or C.cyan) or nil;
        local o = { tp = s.tp, tp_bonus = s.tp_bonus, chain = c, win = win, win_color = wc };
        if (Q ~= nil) then
            local it = Q.items[Q.i];
            local what = it and (it.ja and (SHORT[it.ja] or it.ja) or it.ma) or '';
            o.note, o.note_color = Q.wait and (what .. ': ' .. Q.wait) or (what .. ' ...'), C.green;
        elseif (state.note ~= nil and s.now < state.note_till) then o.note, o.note_color = state.note, C.amber;
        elseif (win ~= nil) then o.note, o.note_color = XR.note(c, s.now, wc); end
        local function own(f, n) return function (dl, x, y, pw, rh) f(dl, x, y, pw, rh, state.phone_s, n); end; end
        if (KB.own_tabs(w, h, 'GEO', P, { fight = own(page_bubbles), gear = own(page_gear),
                menus = { { name = 'BUFFS', label = 'Buffs', pic = 'Indi-Fury', draw = own(page_pick, 1) }, { name = 'DEBUFFS', label = 'Debuffs', pic = 'Geo-Frailty', draw = own(page_pick, 2) },
                    { name = 'SPELLS', label = 'Nukes, cures', pic = 'Thunder V', draw = own(page_fight) } } }, o)) then return; end
    end
    local ok, err = pcall(function ()
        local dl = imgui.GetWindowDrawList();
        local x, y = v2(imgui.GetCursorScreenPos());
        local dx = 0;
        local held = imgui.IsMouseDown(0);
        if (held or imgui.IsMouseReleased(0)) then dx = v2(imgui.GetMouseDragDelta(0, 0)); end
        P.swiping = math.abs(dx) > 22;
        local span = w + 12;
        if (imgui.IsMouseReleased(0) and math.abs(dx) > 50) then
            P.page = ((P.page - 1 + (dx < 0 and 1 or -1)) % #PAGES) + 1;
            P.off = dx - (dx > 0 and 22 or -22) + (dx < 0 and span or -span);
        elseif (held and P.swiping) then
            P.off = dx - (dx > 0 and 22 or -22);
        elseif (imgui.IsMouseReleased(0)) then
            P.off = P.swiping and (dx - (dx > 0 and 22 or -22)) or (P.off or 0);
        else
            P.off = (P.off or 0) * 0.72;
            if (math.abs(P.off) < 0.5) then P.off = 0; end
        end
        local fsub = KB.fan_step(P, #PAGES, dx);   -- (fan paging) landscape's fans: the page's tens
        local npg, cpg = #PAGES, P.page;
        if (fsub ~= nil) then npg, cpg = KB.fan_dots(P, #PAGES); end
        local land = XLD.on();
        if (land) then imgui.SetWindowFontScale(XLD.FONT); end   -- landscape's narrow tiles
        local avail;
        if (land) then   -- landscape: the bar (dots, TP and its bonus) and a 4 by 4 page; no header strip
            y = XLD.bar(dl, x, y, w, npg, cpg, s.tp, s.tp_bonus, s.chain_any and XR.chain_info(s.chain_any, s.now, SC_COLOR[s.chain_any.props[1]] or C.green) or nil);
            avail = h - XLD.BAR - 2;
        else
            y = phone_header(dl, x, y, w, s);
            avail = h - (imgui.GetFontSize() + 4) - 2;
        end
        if (not land and KB.equip ~= nil) then w = KB.equip(dl, x, y, w, avail); end   -- worn gear: stays while the pages swipe
        local rh = math.max(24, math.floor((avail - 8) / 3));
        local function draw_page(i, px)
            imgui.PushID('geo_page' .. i);
            if (land) then XLD.begin(px, y, w, avail, i, fsub); end
            if (i == 1) then page_bubbles(dl, px, y, w, rh, s);
            elseif (i == 2) then page_pick(dl, px, y, w, rh, s, 1);
            elseif (i == 3) then page_pick(dl, px, y, w, rh, s, 2);
            elseif (i == 4) then page_fight(dl, px, y, w, rh, s);
            else page_gear(dl, px, y, w, rh, s); end
            XLD.finish();
            imgui.PopID();
        end
        local off = math.floor(P.off or 0);
        imgui.PushClipRect({ x - 2, y - 2 }, { x + w + 2, y + avail + 2 }, true);
        draw_page(P.page, x + off);
        if (off < 0) then draw_page(P.page % #PAGES + 1, x + off + span); end
        if (off > 0) then draw_page((P.page - 2) % #PAGES + 1, x + off - span); end
        imgui.PopClipRect();
        imgui.SetCursorScreenPos({ x, y });
        imgui.Dummy({ w, 1 });
    end);
    if (not ok) then imgui.TextColored({ 1, 0.5, 0.4, 1 }, 'geoband: ' .. tostring(err)); end
end

local function phone_sync(on)
    if (not PHONE) then return; end
    if (on and not P.shown) then
        P.shown = xi.panel.page('GEO', phone_draw, 5) and true or false;
    elseif (not on and P.shown) then
        xi.panel.remove('GEO');
        P.shown = false;
    end
end

---------------------------------------------------------------------------
-- Events
---------------------------------------------------------------------------
ashita.events.register('d3d_present', 'geoband_present', function ()
    local me = my_id();
    if (me == nil or me == 0) then phone_sync(false); return; end
    local pm = AshitaCore:GetMemoryManager():GetPlayer();
    local jid = pm:GetMainJob();
    if (jid ~= state.last_job) then
        state.last_job = jid;
        state.arm, state.chains, state.burst = {}, {}, nil;
        Q = nil;
        P.page, P.off = 1, 0;
        -- what was up when the addon last saw it (a reload or a job change back)
        if (cfg.last.indi ~= '') then state.indi.effect = cfg.last.indi; end
        if (cfg.last.geo ~= '') then state.geo.effect = cfg.last.geo; end
    end
    pcall(LT.tick, jid == JOB_GEO and 'GEO' or nil);   -- the profile's toggles: a job change, a pending re-apply
    state.is_geo = jid == JOB_GEO;
    phone_sync(state.is_geo);
    if (not state.is_geo) then state.phone_s = nil; return; end

    local now = os.clock();
    if (now - state.scan_at >= 0.2) then
        state.scan_at = now;
        pcall(scan);
    end
    local p = party();
    local s = { now = now, pulse = 0.5 + 0.5 * math.sin(now * 8), me = me, buffs = read_buffs(), target = target_info(), members = {} };
    pcall(function () s.members = read_party(); end);
    s.tp = p:GetMemberTP(0) or 0;
    s.tp_bonus = XT.bonus(U.item_name(U.equipped(0)), U.item_name(U.equipped(1)), U.item_name(U.equipped(2)), true);
    local okm, mp, mpp = pcall(function () return p:GetMemberMP(0), p:GetMemberMPPercent(0); end);
    s.mp, s.mpp = okm and mp or 0, okm and mpp or 0;
    s.luopan = read_luopan();
    if (s.luopan == nil and state.geo.effect ~= nil and now - state.finish_at > 3) then state.geo.effect = nil; end
    s.indi_left = indi_left(s);
    s.ent_left = ent_left(s);
    local close, burst, on_target = active_chains(s);
    s.chain = close;
    s.chain_any = s.target and state.chains[s.target.id] or nil;   -- closable or not yet (the countdowns)
    if (burst ~= nil) then
        if (state.burst == nil or state.burst.chain ~= burst) then
            local spells, elems = burst_spells(burst.sc);
            state.burst = { chain = burst, sc = burst.sc, till = burst.till, spells = spells, elems = elems };
        end
        state.burst.on_target = on_target;
        LT.burst(true);   -- burst gear on for the window, by itself
    else
        state.burst = nil;
        if (not state.casting and now - state.finish_at > 1.0) then LT.burst(false); end
    end
    state.phone_s = s;
    local ok, err = pcall(queue_step, s);
    if (not ok) then Q = nil; note('queue: ' .. tostring(err), 8); end
    burst_window(s);
end);

ashita.events.register('packet_in', 'geoband_packet_in', function (e)
    pcall(KB.level_packet, e);
    if (e.id == 0x028) then
        pcall(on_action, e);
    elseif (e.id == 0x029) then
        pcall(on_message, e);
    elseif (e.id == 0x00A) then
        state.chains, state.burst = {}, nil;
        state.ent = {};
        Q = nil;
    end
end);

local function effect_arg(a)
    if (a == nil) then return nil; end
    a = a:lower():gsub('^indi%-', ''):gsub('^geo%-', '');
    return EFFECTS[a];
end

-- the profile's echoes ('FreeNuke: on') and 'Loaded profile' (its toggles then sent again)
ashita.events.register('text_in', 'geoband_text_in', function (e)
    if (e ~= nil and type(e.message) == 'string') then pcall(LT.text, e.message); end
end);

ashita.events.register('command', 'geoband_command', function (e)
    local args = e.command:args();
    if (#args == 0) then return; end
    local c = args[1]:lower();
    if (c == '/lac' and args[2] and args[2]:lower() == 'fwd') then
        mirror_lac(args);   -- not blocked: LuAshitacast still gets it
        return;
    end
    if (c ~= '/geoband' and c ~= '/geo') then return; end
    e.blocked = true;
    local sub = args[2] and args[2]:lower() or '';
    if (sub == 'sets') then
        for _, st in ipairs(cfg.sets) do msg(('%s: Indi-%s, Geo-%s, Entrust %s'):format(st.name, st.indi, st.geo, st.ent or '-')); end
        msg(('Custom: Indi-%s, Geo-%s, Entrust %s'):format(cfg.custom.indi, cfg.custom.geo, cfg.custom.ent or '-'));
    elseif (sub == 'set' and args[3] ~= nil) then
        local indi, geo, ent = effect_arg(args[4]), effect_arg(args[5]), effect_arg(args[6]);
        if (indi == nil or geo == nil or (args[6] ~= nil and ent == nil)) then
            msg('Use: /geo set <Name> <indi> <geo> [entrust], e.g. /geo set Melee Fury Frailty Haste');
            return;
        end
        local found = nil;
        for _, st in ipairs(cfg.sets) do if (st.name:lower() == args[3]:lower()) then found = st; end end
        if (found == nil) then
            if (#cfg.sets >= 4) then msg('There are four sets: change one of them by name (/geo sets).'); return; end
            found = { name = args[3] };
            cfg.sets[#cfg.sets + 1] = found;
        end
        found.indi, found.geo, found.ent = indi, geo, ent or found.ent;
        save();
        msg(('%s: Indi-%s, Geo-%s, Entrust %s'):format(found.name, found.indi, found.geo, found.ent or '-'));
    elseif (sub == 'ws') then
        local rest = table.concat(args, ' ', 3);
        cfg.ws = {};
        for name in rest:gmatch('[^,]+') do
            local want = (name:gsub('^%s+', ''):gsub('%s+$', '')):lower();
            for _, n in ipairs(WS_ORDER) do
                if (n:lower() == want and #cfg.ws < 3) then cfg.ws[#cfg.ws + 1] = n; end
            end
        end
        save();
        msg(#cfg.ws > 0 and ('Bubbles page weapon skills: ' .. table.concat(cfg.ws, ', ')) or 'Bubbles page weapon skills: automatic (first three the weapon has).');
    elseif (sub == 'entrust' and args[3] ~= nil) then
        cfg.entrust = args[3];
        save();
        msg('Entrust goes to ' .. cfg.entrust .. ' when no party member is targeted.');
    elseif (sub == 'blaze' or sub == 'ecliptic') then
        local a = args[3] and args[3]:lower() or nil;
        if (a == 'on') then cfg[sub] = true; elseif (a == 'off') then cfg[sub] = false; else cfg[sub] = not cfg[sub]; end
        save();
        msg(('Auto %s: %s'):format(sub, cfg[sub] and 'on' or 'off'));
    elseif (sub == 'stop') then
        queue_stop(nil);
        msg('Stopped.');
    elseif (sub == 'reset') then
        state.chains, state.burst, state.ent, state.indi, state.geo = {}, nil, {}, { }, { };
        cfg.last = { indi = '', geo = '', ent = '', ent_name = '' };
        Q = nil;
        save();
        msg('Tracked bubbles and chain windows cleared.');
    else
        msg('geoband ' .. addon.version .. '. /geo sets | set <Name> <indi> <geo> [entrust] | entrust <name> | ws <a>, <b>, <c> | blaze on|off | ecliptic on|off | stop | reset');
    end
end);

ashita.events.register('load', 'geoband_load', function ()
    msg('geoband ' .. addon.version .. ' loaded.');
end);

ashita.events.register('unload', 'geoband_unload', function ()
    if (PHONE and P.shown) then xi.panel.remove('GEO'); end
    skin.release();
end);

if (GEOBAND_TEST) then GEOBAND_TEST = { burst_body = burst_body, state = state, cfg = cfg, queue = function () return Q; end }; end

KB.own_shown = function () return P.shown ~= nil and P.shown ~= false; end   -- (/bands answers in the band on screen)
