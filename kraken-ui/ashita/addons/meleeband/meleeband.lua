--[[
  meleeband -- the phone band for Rinna's melee jobs: Monk, Warrior, Thief and
  Dragoon. Sibling of archmage (BLM): same three-row band above XI on
  Anything's touch pad, same swipeable pages, same tiles.

  Pages (swipe across the band; tap the page name for the first page):
    FIGHT    row 1: the weapon skills of the weapon in hand (gold at 1000 TP)
             row 2: the job's main abilities with their recasts
             row 3: the job's go-to (THF Sneak Attack + weapon skill, DRG the
                    next ready jump, MNK/WAR the top weapon skill) and the two
                    SP abilities (press twice) and the best subjob ability
    ABILITY  every ability you have right now, main job and subjob
    GEAR     weapon stances and modes of the LuAshitacast profile (/lac fwd),
             Warp and Unlock

  A weapon skill landing on your target (anyone's: party, trusts, you) or a
  skillchain opens a chain window: the band turns into a banner naming it, the
  seconds left, and your weapon skills that would close it and what they make.

  Every tile does something. Nothing here only shows a buff: the game does that.
  Nothing acts by itself: every action is a tap.

  Commands: /meleeband (or /mb)
    /mb reset     clear the chain windows and the TH log
--]]

addon.name    = 'meleeband';
addon.author  = 'Lord Onzozo';
addon.version = '0.3-phone (no chain takeover)';
addon.desc    = 'Phone band for MNK, WAR, THF, DRG: weapon skills, ability recasts, skillchain closers, gear stances.';
addon.link    = '';

require('common');
local chat     = require('chat');
local imgui    = require('imgui');
local skin     = require('xi_skin');
-- the xi library set (addons/libs): game reads, the 0x028 parser, skillchains by action id
local U        = require('xi_util');
local XL       = require('xi_land');   -- landscape: the band a small panel, its tiles a 4 by 4 grid
local KB       = require('xi_band');   -- (its round tile, for landscape's fans)
local okI, XI   = pcall(require, 'xi_icons');   -- (icons) every tile's picture
if (not okI or type(XI) ~= 'table') then XI = nil; end
local XA       = require('xi_actions');
local XC       = require('xi_chain');
local XM       = require('xi_mb');
local XB       = require('xi_burst');
local XT       = require('xi_tp');
local XR       = require('xi_wsready');   -- WS tiles fill with TP; chain / burst countdowns; WS without engaging (xi_wsq)

local C, v2, rgba = skin.C, skin.v2, skin.rgba;

local PHONE = xi ~= nil and xi.panel ~= nil and xi.panel.page ~= nil;

---------------------------------------------------------------------------
-- Jobs
---------------------------------------------------------------------------
local JOB = { [1] = 'WAR', [2] = 'MNK', [6] = 'THF', [14] = 'DRG' };

-- Abilities that take the enemy as target (the rest go on <me>, a few on <stpt>)
local ON_TARGET = {
    ['Provoke'] = true, ['Tomahawk'] = true, ['Chi Blast'] = true, ['Steal'] = true, ['Mug'] = true,
    ['Despoil'] = true, ['Bully'] = true, ['Jump'] = true, ['High Jump'] = true, ['Super Jump'] = true,
    ['Spirit Jump'] = true, ['Soul Jump'] = true, ['Angon'] = true, ['Box Step'] = true, ['Quickstep'] = true,
    ['Stutter Step'] = true, ['Violent Flourish'] = true, ['Animated Flourish'] = true, ['Dragon Breaker'] = true,
};
local ON_PARTY = { ['Collaborator'] = true, ['Accomplice'] = true, ['Curing Waltz III'] = true, ['Healing Waltz'] = true };
local SP = { ['Mighty Strikes'] = true, ['Brazen Rush'] = true, ['Hundred Fists'] = true, ['Inner Strength'] = true,
    ['Perfect Dodge'] = true, ['Larceny'] = true, ['Spirit Surge'] = true, ['Fly High'] = true };

-- Status icon for the effect an ability gives (only ids we are sure of; others get letters)
local ICON = {
    ['Berserk'] = 56, ['Defender'] = 57, ['Aggressor'] = 58, ['Focus'] = 59, ['Dodge'] = 60, ['Counterstance'] = 61,
    ['Warcry'] = 68, ['Sneak Attack'] = 65, ['Trick Attack'] = 87, ['Flee'] = 32, ['Boost'] = 45,
    ['Mighty Strikes'] = 44, ['Hundred Fists'] = 46, ['Spirit Surge'] = 126, ['Retaliation'] = 405,
    ['Footwork'] = 406, ['Assassin\'s Charge'] = 342, ['Restraint'] = 435, ['Blood Rage'] = 460,
    ['Impetus'] = 461, ['Conspirator'] = 462, ['Formless Strikes'] = 446, ['Hasso'] = 353, ['Seigan'] = 354,
    ['Third Eye'] = 67,
};

-- Short labels for the tiles
local SHORT = {
    ['Assassin\'s Charge'] = 'Assassin', ['Trick Attack'] = 'Trick', ['Sneak Attack'] = 'Sneak',
    ['Formless Strikes'] = 'Formless', ['Perfect Counter'] = 'P.Counter', ['Counterstance'] = 'Counter',
    ['Warrior\'s Charge'] = 'W.Charge', ['Mighty Strikes'] = 'Mighty', ['Hundred Fists'] = 'H.Fists',
    ['Inner Strength'] = 'Inner Str', ['Perfect Dodge'] = 'P.Dodge', ['Deep Breathing'] = 'Deep Br.',
    ['Ancient Circle'] = 'Anc.Circle', ['Spirit Link'] = 'Sp.Link', ['Spirit Jump'] = 'Sp.Jump',
    ['Soul Jump'] = 'Soul Jump', ['Super Jump'] = 'Super J.', ['Call Wyvern'] = 'Wyvern',
    ['Dragon Breaker'] = 'Breaker', ['Steady Wing'] = 'St.Wing', ['Spirit Surge'] = 'Surge',
    ['Curing Waltz III'] = 'Waltz III', ['Healing Waltz'] = 'H.Waltz', ['Violent Flourish'] = 'Violent',
    ['Haste Samba'] = 'H.Samba', ['Drain Samba II'] = 'D.Samba', ['Collaborator'] = 'Collab.',
    ['Spirit Bond'] = 'Sp.Bond', ['Brazen Rush'] = 'Brazen', ['Blood Rage'] = 'Blood Rage',
};

local DEF = {
    WAR = {
        main = { 'Berserk', 'Warcry', 'Aggressor', 'Restraint', 'Blood Rage', 'Retaliation' },
        more = { 'Defender', 'Provoke', 'Tomahawk', 'Warrior\'s Charge' },
        sp   = { 'Mighty Strikes', 'Brazen Rush' },
        ws   = { 'Ukko\'s Fury', 'Upheaval', 'King\'s Justice', 'Fell Cleave', 'Steel Cyclone', 'Full Break',
                 'Armor Break', 'Weapon Break', 'Shield Break', 'Raging Rush', 'Metatron Torment', 'Keen Edge',
                 'Savage Blade', 'Requiescat', 'Sanguine Blade', 'Circle Blade', 'Vorpal Blade', 'Red Lotus Blade',
                 'Seraph Blade', 'Cloudsplitter', 'Decimation', 'Ruinator', 'Mistral Axe', 'Calamity', 'Rampage',
                 'Bora Axe', 'Primal Rend', 'Black Halo', 'Judgment' },
        stances = { { key = 'ukon', label = 'Ukonvasara', main = 'Ukonvasara' }, { key = 'chango', label = 'Chango', main = 'Chango' },
                    { key = 'naegling', label = 'Naegling', main = 'Naegling' }, { key = 'axes', label = 'Axes', main = 'Dolichenus' } },
    },
    MNK = {
        -- Onzozo's first-page five (Berserk/Warcry from /WAR), then the rest while they fit
        main = { 'Footwork', 'Berserk', 'Impetus', 'Warcry', 'Chakra', 'Focus', 'Boost', 'Counterstance' },
        more = { 'Focus', 'Boost', 'Counterstance', 'Dodge', 'Chi Blast', 'Mantra', 'Formless Strikes', 'Perfect Counter' },
        sp   = { 'Hundred Fists', 'Inner Strength' },
        ws   = { 'Victory Smite', 'Ascetic\'s Fury', 'Shijin Spiral', 'Howling Fist', 'Raging Fists', 'Asuran Fists',
                 'Dragon Kick', 'Tornado Kick', 'Final Heaven', 'Spinning Attack', 'Backhand Blow', 'Shoulder Tackle',
                 'One Inch Punch', 'Combo',
                 -- staff stance (/WAR defense-down and Cataclysm spam)
                 'Cataclysm', 'Shell Crusher', 'Full Swing', 'Retribution', 'Shattersoul', 'Earth Crusher', 'Rock Crusher',
                 'Starburst', 'Sunburst', 'Heavy Swing', 'Spirit Taker' },
        stances = { { key = 'vere', label = 'Verethragna', main = 'Verethragna' }, { key = 'godhands', label = 'Godhands', main = 'Godhands' },
                    { key = 'staff', label = 'Staff', main = 'Xoanon' } },
        ampulla = true,
    },
    THF = {
        main = { 'Sneak Attack', 'Trick Attack', 'Feint', 'Conspirator', 'Assassin\'s Charge', 'Bully' },
        more = { 'Steal', 'Despoil', 'Mug', 'Flee', 'Hide', 'Collaborator', 'Accomplice' },
        sp   = { 'Perfect Dodge', 'Larceny' },
        ws   = { 'Rudra\'s Storm', 'Evisceration', 'Exenterator', 'Mandalic Stab', 'Aeolian Edge', 'Shark Bite',
                 'Dancing Edge', 'Pyrrhic Kleos', 'Mercy Stroke', 'Savage Blade', 'Black Halo', 'Cyclone',
                 'Gust Slash', 'Viper Bite', 'Energy Drain', 'Wasp Sting' },
        modes = { 'Normal', 'TH', 'KCLUB' },
    },
    DRG = {
        main = { 'Jump', 'High Jump', 'Spirit Jump', 'Soul Jump', 'Angon', 'Call Wyvern' },
        more = { 'Super Jump', 'Spirit Link', 'Deep Breathing', 'Ancient Circle', 'Spirit Bond', 'Dragon Breaker', 'Steady Wing' },
        sp   = { 'Spirit Surge', 'Fly High' },
        ws   = { 'Stardiver', 'Camlann\'s Torment', 'Drakesbane', 'Impulse Drive', 'Sonic Thrust', 'Geirskogul',
                 'Wheeling Thrust', 'Penta Thrust', 'Raiden Thrust', 'Skewer', 'Vorpal Thrust', 'Leg Sweep',
                 'Double Thrust', 'Savage Blade', 'Requiescat', 'Circle Blade', 'Black Halo' },
        stances = { { key = 'polearm', label = 'Ikenga\'s', main = 'Ikenga\'s Lance' }, { key = 'savage', label = 'Naegling', main = 'Naegling' },
                    { key = 'impulse', label = 'Shining One', main = 'Shining One' } },
        th = true,
    },
};

-- Subjob abilities worth a tile, best first (only the ones you have show)
local SUB = {
    WAR = { 'Berserk', 'Warcry', 'Aggressor', 'Provoke', 'Defender' },
    SAM = { 'Hasso', 'Meditate', 'Sekkanoki', 'Third Eye', 'Seigan' },
    DNC = { 'Haste Samba', 'Curing Waltz III', 'Box Step', 'Violent Flourish', 'Drain Samba II', 'Healing Waltz' },
    DRG = { 'Jump', 'High Jump', 'Ancient Circle' },
    THF = { 'Sneak Attack', 'Trick Attack', 'Steal', 'Flee' },
    MNK = { 'Boost', 'Focus', 'Dodge', 'Chakra' },
};

---------------------------------------------------------------------------
-- Skillchains: weapon skill properties, the chart, burst elements
---------------------------------------------------------------------------
local PROPS = {
    -- hand-to-hand
    ['Victory Smite'] = { 'Light', 'Fragmentation' }, ['Ascetic\'s Fury'] = { 'Fusion', 'Transfixion' },
    ['Shijin Spiral'] = { 'Fusion', 'Reverberation' }, ['Howling Fist'] = { 'Transfixion', 'Impaction' },
    ['Raging Fists'] = { 'Impaction' }, ['Asuran Fists'] = { 'Gravitation', 'Liquefaction' },
    ['Dragon Kick'] = { 'Fragmentation' }, ['Tornado Kick'] = { 'Induration', 'Impaction', 'Detonation' },
    ['Final Heaven'] = { 'Light', 'Fusion' }, ['Spinning Attack'] = { 'Liquefaction', 'Impaction' },
    ['Backhand Blow'] = { 'Detonation' }, ['Shoulder Tackle'] = { 'Reverberation', 'Impaction' },
    ['One Inch Punch'] = { 'Compression' }, ['Combo'] = { 'Impaction' },
    -- staff
    ['Cataclysm'] = { 'Compression', 'Reverberation' }, ['Shell Crusher'] = { 'Detonation' },
    ['Full Swing'] = { 'Liquefaction', 'Impaction' }, ['Retribution'] = { 'Gravitation', 'Reverberation' },
    ['Shattersoul'] = { 'Gravitation', 'Induration' }, ['Earth Crusher'] = { 'Detonation', 'Impaction' },
    ['Rock Crusher'] = { 'Impaction' }, ['Starburst'] = { 'Compression', 'Reverberation' },
    ['Sunburst'] = { 'Compression', 'Reverberation' }, ['Heavy Swing'] = { 'Impaction' },
    -- great axe
    ['Ukko\'s Fury'] = { 'Light', 'Fragmentation' }, ['Upheaval'] = { 'Fusion', 'Compression' },
    ['King\'s Justice'] = { 'Fragmentation', 'Scission' }, ['Fell Cleave'] = { 'Scission', 'Detonation' },
    ['Steel Cyclone'] = { 'Distortion', 'Detonation' }, ['Full Break'] = { 'Distortion' },
    ['Armor Break'] = { 'Impaction' }, ['Weapon Break'] = { 'Impaction' }, ['Shield Break'] = { 'Impaction' },
    ['Raging Rush'] = { 'Induration', 'Reverberation' }, ['Metatron Torment'] = { 'Light', 'Fusion' },
    ['Keen Edge'] = { 'Compression' },
    -- sword
    ['Savage Blade'] = { 'Fragmentation', 'Scission' }, ['Requiescat'] = { 'Gravitation', 'Scission' },
    ['Circle Blade'] = { 'Reverberation', 'Impaction' }, ['Vorpal Blade'] = { 'Scission', 'Impaction' },
    ['Red Lotus Blade'] = { 'Liquefaction', 'Detonation' }, ['Seraph Blade'] = { 'Scission' },
    -- axe
    ['Cloudsplitter'] = { 'Darkness', 'Fragmentation' }, ['Decimation'] = { 'Fusion', 'Reverberation' },
    ['Ruinator'] = { 'Distortion', 'Detonation' }, ['Mistral Axe'] = { 'Fusion' },
    ['Calamity'] = { 'Scission', 'Impaction' }, ['Rampage'] = { 'Scission' }, ['Bora Axe'] = { 'Scission', 'Impaction' },
    ['Primal Rend'] = { 'Gravitation', 'Reverberation' },
    -- club
    ['Black Halo'] = { 'Fragmentation', 'Compression' }, ['Judgment'] = { 'Impaction' },
    -- dagger
    ['Rudra\'s Storm'] = { 'Darkness', 'Distortion' }, ['Evisceration'] = { 'Gravitation', 'Transfixion' },
    ['Exenterator'] = { 'Fragmentation', 'Scission' }, ['Mandalic Stab'] = { 'Fusion', 'Compression' },
    ['Aeolian Edge'] = { 'Impaction', 'Scission', 'Detonation' }, ['Shark Bite'] = { 'Fragmentation' },
    ['Dancing Edge'] = { 'Scission', 'Detonation' }, ['Pyrrhic Kleos'] = { 'Distortion', 'Scission' },
    ['Mercy Stroke'] = { 'Darkness', 'Gravitation' }, ['Cyclone'] = { 'Detonation', 'Impaction' },
    ['Gust Slash'] = { 'Detonation' }, ['Viper Bite'] = { 'Scission' }, ['Wasp Sting'] = { 'Scission' },
    -- polearm
    ['Stardiver'] = { 'Gravitation', 'Transfixion' }, ['Camlann\'s Torment'] = { 'Light', 'Fragmentation' },
    ['Drakesbane'] = { 'Fusion', 'Transfixion' }, ['Impulse Drive'] = { 'Gravitation', 'Induration' },
    ['Sonic Thrust'] = { 'Transfixion', 'Scission' }, ['Geirskogul'] = { 'Light', 'Distortion' },
    ['Wheeling Thrust'] = { 'Fusion' }, ['Penta Thrust'] = { 'Compression' }, ['Raiden Thrust'] = { 'Transfixion', 'Impaction' },
    ['Skewer'] = { 'Transfixion', 'Impaction' }, ['Vorpal Thrust'] = { 'Reverberation', 'Transfixion' },
    ['Leg Sweep'] = { 'Impaction' }, ['Double Thrust'] = { 'Transfixion' },
};

-- [open][close] = result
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

-- Skillchain add-effect message ids -> name (same table as archmage)
local SC_NAMES = {
    'Light', 'Darkness', 'Gravitation', 'Fragmentation', 'Distortion', 'Fusion', 'Compression',
    'Liquefaction', 'Induration', 'Reverberation', 'Transfixion', 'Scission', 'Detonation', 'Impaction',
};
local SC_MSG = { [767] = 'Radiance', [768] = 'Umbra', [769] = 'Radiance', [770] = 'Umbra' };
for i, n in ipairs(SC_NAMES) do SC_MSG[287 + i] = n; SC_MSG[384 + i] = n; end
local SC_COLOR = {
    Light = { 248, 238, 190 }, Radiance = { 248, 238, 190 }, Darkness = { 150, 110, 200 }, Umbra = { 150, 110, 200 },
    Gravitation = { 170, 130, 90 }, Fragmentation = { 140, 200, 250 }, Distortion = { 110, 160, 250 }, Fusion = { 240, 120, 80 },
    Compression = { 150, 110, 200 }, Liquefaction = { 240, 96, 64 }, Induration = { 130, 210, 250 }, Reverberation = { 96, 150, 250 },
    Transfixion = { 240, 238, 210 }, Scission = { 214, 176, 100 }, Detonation = { 110, 214, 136 }, Impaction = { 196, 140, 250 },
};

-- TP Bonus of the weapons in hand (weapon skills count TP + this). Moonshade Earring's +250
-- is in these jobs' weapon skill sets, so it is added too.
local TP_BONUS = XT.BONUS;   -- xi_tp: the same table every band uses
local MOONSHADE = { MNK = true, WAR = true, DRG = true, THF = true };

-- The element look of a skillchain property (its first element)
local FX_OF = {
    Liquefaction = 'fire', Fusion = 'fire', Reverberation = 'water', Distortion = 'water',
    Detonation = 'wind', Fragmentation = 'wind', Impaction = 'thunder', Induration = 'ice',
    Scission = 'earth', Gravitation = 'earth', Transfixion = 'light', Light = 'light', Radiance = 'light',
    Compression = 'dark', Darkness = 'dark', Umbra = 'dark',
};

-- What a closer makes on an open chain: result name or nil (the strongest pairing wins)
local function chain_result(open_props, close_name)
    return (XC.result(open_props, XC.props_ws(close_name) or PROPS[close_name]));
end

---------------------------------------------------------------------------
-- State
---------------------------------------------------------------------------
local state = {
    job = nil, last_job = 0, subjob = nil, main = nil, sub = nil, ammo = nil,
    recast = {}, scan_at = 0,
    chains = {},          -- [target id] = { name, props, sc (closed name or nil), step, at, till, by_me }
    th = {},              -- [target id] = treasure hunter level
    mode = { THF = 'Normal' }, th_tag = true,   -- mirrors of the profile's settings (reset on job change)
    pending = nil,        -- { at, command }
    arm = {},             -- two-press guards
    tp_was = 0,
    ampulla = false,      -- MNK profile's Ampulla mode (mirrored)
    gil_last = nil, gil_fight = 0, gil_engaged = false,
    footwork = false,
    phone_s = nil,
};
local P = { page = 1, shown = nil, swiping = false, off = 0 };
local NODULES = XB.new('##meleeband_burst');
local PAGES = { 'FIGHT', 'ABILITY', 'GEAR' };

local function msg(text) U.msg(addon.name, text); end
local send, clean, haptic = U.send, U.clean, U.haptic;

local my_id, my_index, entity_by_id, is_monster, target_info = U.my_id, U.my_index, U.entity_by_id, U.is_monster, U.target_info;

local function has_pet()
    local ok, pidx = pcall(function () return AshitaCore:GetMemoryManager():GetEntity():GetPetTargetIndex(my_index()); end);
    return ok and pidx ~= nil and pidx > 0;
end

local item_name, equipped = U.item_name, U.equipped;

local function subjob_name()
    local ok, id = pcall(function () return AshitaCore:GetMemoryManager():GetPlayer():GetSubJob(); end);
    if (not ok or id == nil or id == 0) then return nil; end
    local ok2, s = pcall(function () return AshitaCore:GetResourceManager():GetString('jobs.names_abbr', id); end);
    if (ok2 and type(s) == 'string') then return clean(s); end
    return nil;
end

-- Abilities by name: resource id, recast timer id (looked up once)
local ability, knows, has_ws = U.ability, U.knows, U.has_ws;

local function recast(name)
    local a = ability(name);
    if (a == nil) then return 0; end
    return state.recast[a.timer] or 0;
end

local function armed(key) local t = state.arm[key]; return t ~= nil and (os.clock() - t) < 4.0; end
local function two_press(key, command)
    if (armed(key)) then state.arm[key] = nil; send(command); else state.arm[key] = os.clock(); haptic('armed'); end
end

local function ja_command(name)
    local tgt = ON_TARGET[name] and '<t>' or (ON_PARTY[name] and '<stpt>' or '<me>');
    return ('/ja "%s" %s'):format(name, tgt);
end

local function use_ja(name)
    if (SP[name]) then two_press(name, ja_command(name)); else send(ja_command(name)); end
end

-- an ability then a follow-up (a weapon skill) once the first has gone off
local function then_send(first, second)
    send(first);
    state.pending = { at = os.clock() + 1.3, command = second };
end

local function ws_command(name) return ('/ws "%s" %s'):format(name, (U.ws_target and U.ws_target(name) or '<t>')); end   -- engaged or not
local function ws_send(name) XR.fire(name, send); end   -- engaged: /ws; not engaged on a monster: the packet, then /attack (xi_wsq)

-- Weapon skills of the weapon in hand, in the job's order
local KICKS_FIRST = { 'Tornado Kick', 'Dragon Kick' };
local function weapon_skills(job, max)
    local out = {};
    local order = DEF[job].ws;
    if (job == 'MNK' and state.footwork) then   -- Footwork up: the kicks lead
        order = {};
        for _, n in ipairs(KICKS_FIRST) do order[#order + 1] = n; end
        for _, n in ipairs(DEF[job].ws) do if (n ~= 'Tornado Kick' and n ~= 'Dragon Kick') then order[#order + 1] = n; end end
    end
    for _, n in ipairs(order) do
        if (has_ws(n)) then out[#out + 1] = n; end
        if (#out >= (max or 99)) then break; end
    end
    return out;
end

---------------------------------------------------------------------------
-- Packets: weapon skills, skillchains, treasure hunter
---------------------------------------------------------------------------
local parse_action = XA.parse;

local WS_MISS = { [188] = true, [31] = true };

local function on_action(e)
    local me = my_id();
    if (me == nil or me == 0 or state.job == nil) then return; end
    local act = parse_action(e);
    -- skillchains from anyone's resolution, every target and every action: a skillchain message
    -- makes the chain; a landed weapon skill or TP move (trusts' too) with properties opens one;
    -- one without properties resets it (xi_skillchains: by action id, as the game reports it)
    local landed = XC.SCX.on_action(act, os.clock(), state.chains, function (id) local idx = entity_by_id(id); return idx ~= nil and is_monster(idx); end);
    if (landed ~= nil and landed.by == me) then haptic('fire'); end
end

-- 0x029: TH upgrades (message 603) and deaths
local DEATH_MSG = { [6] = true, [20] = true, [113] = true, [406] = true, [605] = true, [646] = true };
local function on_message(e)
    local target = struct.unpack('I', e.data, 0x08 + 1);
    local param  = struct.unpack('I', e.data, 0x0C + 1);
    local message = struct.unpack('H', e.data, 0x18 + 1) % 32768;
    if (message == 603) then
        state.th[target] = param;
    elseif (DEATH_MSG[message]) then
        state.chains[target] = nil;
        state.th[target] = nil;
    end
end

-- the chain window worth showing: on your target only (you can only close it there)
local function active_chain(s)
    for id, c in pairs(state.chains) do
        if (s.now >= c.till) then state.chains[id] = nil; end
    end
    if (s.target == nil) then return nil; end
    local c = state.chains[s.target.id];
    if (c ~= nil and s.now >= (c.at or 0)) then return c; end   -- closable from about 3 s after the hit
    return nil;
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
    state.main = item_name(equipped(0));
    state.sub  = item_name(equipped(1));
    state.ammo = item_name(equipped(3));
    state.subjob = subjob_name();
end

-- mirror the profile modes we send (and ones typed or from macros)
local function mirror_lac(args)
    local c = args[3] and args[3]:lower() or '';
    local a = args[4] and args[4]:lower() or nil;
    if (state.job == 'THF' and c == 'mode') then
        local list = DEF.THF.modes;
        for i, m in ipairs(list) do
            if (a ~= nil and m:lower() == a) then state.mode.THF = m; return; end
        end
        if (a == nil) then
            for i, m in ipairs(list) do
                if (m == state.mode.THF) then state.mode.THF = list[i % #list + 1]; return; end
            end
        end
    elseif (state.job == 'MNK' and c == 'ampulla') then
        if (a == 'on') then state.ampulla = true; elseif (a == 'off') then state.ampulla = false; else state.ampulla = not state.ampulla; end
        if (not state.ampulla) then state.amp_off_at = os.clock(); end
    elseif (state.job == 'DRG' and c == 'th') then
        if (a == 'on') then state.th_tag = true; elseif (a == 'off') then state.th_tag = false; else state.th_tag = not state.th_tag; end
    end
end

local function lac_send(command)
    send('/lac fwd ' .. command);
    local args = { '/lac', 'fwd' };
    for w in command:gmatch('%S+') do args[#args + 1] = w; end
    mirror_lac(args);
end

---------------------------------------------------------------------------
-- Phone drawing
---------------------------------------------------------------------------
-- Crystal & mythril art (assets/tile_*.png, dot*.png from the OpenAI set). Square tiles with
-- ornate corners: drawn nine-slice so the corners keep their shape on wide tiles. When a PNG
-- is missing the tile falls back to the drawn gradient look.
-- The pictures come from the app (require('xi.crystal'), phone-all 75056b1+), so every band shares
-- one copy; an addon-local assets/ folder is only a fallback for builds without it.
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

local NINE_UV = 36 / 167;   -- corner ornament size in the source tiles
local function nine(dl, ref, x, y, w, h)
    local c = math.floor(math.max(8, math.min(14, h * 0.24)));
    local xs = { x, x + c, x + w - c, x + w };
    local ys = { y, y + c, y + h - c, y + h };
    local us = { 0, NINE_UV, 1 - NINE_UV, 1 };
    for j = 1, 3 do
        for i = 1, 3 do
            dl:AddImage(ref, { xs[i], ys[j] }, { xs[i + 1], ys[j + 1] }, { us[i], us[j] }, { us[i + 1], us[j + 1] }, rgba(255, 255, 255, 255));
        end
    end
end

-- white label with a dark outline (the art's label style)
local function otext(dl, x, y, color, str)
    local k = rgba(0, 0, 0, 210);
    for _, d in ipairs({ { -1, -1 }, { 0, -1 }, { 1, -1 }, { -1, 0 }, { 1, 0 }, { -1, 1 }, { 0, 1 }, { 1, 1 } }) do
        dl:AddText({ x + d[1], y + d[2] }, k, str);
    end
    dl:AddText({ x, y }, skin.with_alpha(color, 255), str);
end
local function otext_center(dl, x, y, w, color, str) otext(dl, x + math.floor((w - skin.text_w(str)) / 2), y, color, str); end
local function otext_right(dl, xr, y, color, str) otext(dl, xr - skin.text_w(str), y, color, str); end

-- A tile in the game's blue-window look (archmage's ptile, with letters for icon-less abilities).
local fx;   -- element effects, defined below (ptile overlays them on chain-ready weapon skills)

local function ptile(dl, id, x, y, w, h, o)
    if (KB.pic ~= nil) then KB.pic(o); end   -- (icon audit) a picture for a tile that names none: its pic / label's generated one
    do   -- landscape (xi_land): the page's next cell; past the 16th, not drawn
        local lx, ly, lw, lh = XL.cell();
        if (lx == false) then return false; end
        if (lx ~= nil and KB.MT ~= nil and XL.matte()) then return KB.MT.tile(dl, id, lx, ly, lw, o) and not P.swiping; end   -- the Matte black look
        if (lx ~= nil and XL.round ~= nil and XL.round()) then   -- landscape's fans: the shared round tile, its name arched over it
            return KB.round_tile(dl, id, lx, ly, lw, lh, o) and not P.swiping;
        end
        if (lx ~= nil) then x, y, w, h = lx, ly, lw, lh; o.sub, o.right, o.wide = nil, nil, nil; o.label = XL.fit(o.label, lw); end
    end
    imgui.SetCursorScreenPos({ x, y });
    local clicked = imgui.InvisibleButton(id, { w, h });
    local down = imgui.IsItemActive();
    local fs = imgui.GetFontSize();
    local top, bot = { 58, 70, 124 }, { 20, 26, 62 };
    if (o.on) then top, bot = { 54, 132, 100 }, { 16, 60, 44 }; end
    if (o.tone == 'gold') then top, bot = { 150, 104, 40 }, { 66, 40, 12 }; end
    if (o.tone == 'violet') then top, bot = { 92, 66, 170 }, { 34, 22, 80 }; end
    if (o.tone == 'red') then top, bot = { 150, 52, 48 }, { 60, 16, 20 }; end
    local ios = (KB.ios_face ~= nil and KB.ios());   -- (fullui iOS: no crystal faces)
    local A = ios and {} or art();
    local face = A.tile_normal;
    if (o.on or o.lit) then face = A.tile_lit or face; end
    if (o.tone == 'gold' and not o.dim) then face = A.tile_ready or face; end
    if (o.dim or (o.cd ~= nil and o.cd > 0)) then face = A.tile_dim or face; end
    local T, TC, TR = skin.text, skin.text_center, skin.text_right;
    if (ios) then
        KB.ios_face(dl, x, y, w, h, o, down);
    elseif (face ~= nil) then
        nine(dl, face, x, y, w, h);
        if (o.tone == 'violet') then dl:AddRectFilled({ x + 3, y + 3 }, { x + w - 3, y + h - 3 }, rgba(120, 70, 220, 70), 4); end
        if (o.tone == 'red') then dl:AddRectFilled({ x + 3, y + 3 }, { x + w - 3, y + h - 3 }, rgba(220, 60, 50, 70), 4); end
        if (down) then dl:AddRectFilled({ x + 2, y + 2 }, { x + w - 2, y + h - 2 }, rgba(255, 255, 255, 40), 4); end
        T, TC, TR = otext, otext_center, otext_right;
    else
        skin.gradient(dl, x, y, w, h, top, bot, 255);
        dl:AddRectFilled({ x + 2, y + 1 }, { x + w - 2, y + 2 }, rgba(255, 255, 255, 60), 0);
        dl:AddRect({ x, y }, { x + w, y + h }, skin.with_alpha(o.on and { 170, 245, 205 } or skin.GILT, down and 255 or 190), 5, 0, down and 2 or 1);
    end
    local fill = o.icon ~= nil and not o.wide and KB.icon_fill ~= nil;   -- (icons) the picture fills the tile
    if (fill) then KB.icon_fill(dl, o.icon, x, y, w, h, o, down); T, TC, TR = otext, otext_center, otext_right; end
    if (o.fx ~= nil) then   -- this WS would close the open chain: show that skillchain's element on the tile
        local c = SC_COLOR[o.fx_sc or ''];
        if (c ~= nil) then dl:AddRectFilled({ x + 2, y + 2 }, { x + w - 2, y + h - 2 }, rgba(c[1], c[2], c[3], 55), 4); end
        fx(dl, o.fx, x + 2, y + 2, w - 4, h - 4, os.clock(), o.fx_amount or 1.4);
        if (c ~= nil) then dl:AddRect({ x, y }, { x + w, y + h }, rgba(c[1], c[2], c[3], math.floor(170 + 85 * math.sin(os.clock() * 5))), 6, 0, 2); end
    end
    XR.under(dl, x, y, w, h, o);   -- a WS: fills with TP under its name, rim and tier dots at 1000
    if (KB.VFX ~= nil and not o.wide) then pcall(KB.VFX.tile, dl, id, x, y, w, h, o, clicked and not P.swiping); end   -- (vfx) over the icon, under the name
    local label = o.label;
    if (o.wide) then
        local isz = math.min(h - 6, 30);
        local ix, iy = x + 6, y + math.floor((h - isz) / 2);
        local tx = x + 8;
        local wref = o.icon or o.ref;   -- (icon audit) the generated picture first
        if (wref ~= nil) then skin.image(dl, wref, ix, iy, isz, isz); tx = ix + isz + 6; end
        local right_w = o.right and (skin.text_w(o.right) + 10) or 0;
        if (o.sub ~= nil) then
            T(dl, tx, y + math.floor(h / 2) - fs, C.white, skin.fit(label or '', x + w - tx - 6 - right_w));
            T(dl, tx, y + math.floor(h / 2), o.sub_color or C.dim, skin.fit(o.sub, x + w - tx - 6 - right_w));
        elseif (label ~= nil) then
            T(dl, tx, y + math.floor((h - fs) / 2), C.white, skin.fit(label, x + w - tx - 6 - right_w));
        end
        if (o.right ~= nil) then TR(dl, x + w - 6, y + math.floor((h - fs) / 2), o.right_color or C.gold, o.right); end
    else
        local room = h - ((label ~= nil) and (fs + 2) or 4);
        local isz = math.max(8, math.min(room - 2, w - 8, 34));
        local ix, iy = x + math.floor((w - isz) / 2), y + 2 + math.floor((room - isz) / 2);
        if (fill) then   -- (icons) the status icon only as a small badge while its buff is on
            if (o.ref ~= nil and o.lit) then local b = math.max(8, math.floor(math.min(w, h) * 0.26)); skin.image(dl, o.ref, x + 5, y + 5, b, b); end
        elseif (o.ref ~= nil) then skin.image(dl, o.ref, ix, iy, isz, isz);
        elseif (o.fallback ~= nil and not (o.cd ~= nil and o.cd > 0)) then TC(dl, x, iy + math.floor((isz - fs) / 2), w, o.fallback_color or C.gold, o.fallback); end
        if (label ~= nil) then TC(dl, x, y + h - fs - 1, w, o.label_color or C.white, skin.fit(label, w - 4)); end
    end
    if (o.dim and face == nil) then
        if (ios) then KB.ios_shade(dl, x, y, w, h, 130);
        else dl:AddRectFilled({ x + 1, y + 1 }, { x + w - 1, y + h - 1 }, rgba(6, 6, 22, 150), 5); end
    end
    if (o.cd ~= nil and o.cd > 0) then
        if (ios) then KB.ios_shade(dl, x, y, w, h, 150);
        else dl:AddRectFilled({ x + 1, y + 1 }, { x + w - 1, y + h - 1 }, rgba(4, 4, 16, face and 90 or 175), 5); end
        TC(dl, x, y + math.floor((h - fs) / 2), w, C.white, skin.fmt_cd(o.cd));
    end
    if (o.badge ~= nil) then TR(dl, x + w - 3, y + 2, o.badge_color or C.white, o.badge); end
    if (o.lit and face == nil) then
        if (ios) then dl:AddRect({ x, y }, { x + w, y + h }, skin.with_alpha(KB.IOS.blue, 255), 10, 0, 2);
        else dl:AddRect({ x, y }, { x + w, y + h }, rgba(255, 226, 130, 255), 6, 0, 2); end
    end
    if (o.alert ~= nil and o.alert > 0) then
        dl:AddRect({ x - 1, y - 1 }, { x + w + 1, y + h + 1 }, rgba(255, 90, 70, math.floor(255 * o.alert)), 7, 0, 2);
    end
    XR.over(dl, x, y, w, h, o, SC_COLOR[o.fx_sc or '']);   -- a closer: time left; not engaged: the queue's step
    return clicked and not P.swiping;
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

-- a job ability tile
local function ja_tile(dl, id, x, y, w, h, name, s, extra)
    local cd = recast(name);
    local sp_armed = SP[name] and armed(name);
    local icon = ICON[name];
    local o = {
        label = sp_armed and 'Sure?' or (SHORT[name] or name), label_color = sp_armed and C.amber or nil,
        ref = icon and skin.status_icon(icon) or nil, fallback = letters(name), cd = cd,
        lit = icon ~= nil and s.buffs[icon] ~= nil, alert = sp_armed and s.pulse or nil,
        tone = SP[name] and 'violet' or nil, icon = XI and XI.ja(name) or nil,
    };
    if (extra) then for k, v in pairs(extra) do o[k] = v; end end
    if (ptile(dl, id, x, y, w, h, o)) then use_ja(name); end
end

-- the job's abilities you have, main list first
local function ability_list(job, which)
    local out = {};
    local d = DEF[job];
    local lists = which == 'main' and { d.main } or { d.main, d.more, d.sp, SUB[state.subjob or ''] or {} };
    local seen = {};
    for _, l in ipairs(lists) do
        for _, n in ipairs(l) do
            if (not seen[n] and knows(n)) then out[#out + 1] = n; seen[n] = true; end
        end
    end
    return out;
end

local function sub_best(shown)
    for _, n in ipairs(SUB[state.subjob or ''] or {}) do
        if (knows(n) and not (shown and shown[n])) then return n; end
    end
    return nil;
end


---------------------------------------------------------------------------
-- Element effects: drawn over the TP bar when TP is ready and over the chain banner (and the
-- bar) while a skillchain is open, themed by the chain's property. Plain draw-list shapes from
-- a fixed pseudo-random field, so they animate with time and cost nothing to load.
---------------------------------------------------------------------------
local function rnd(i, k)
    local v = math.sin(i * 12.9898 + k * 78.233) * 43758.5453;
    return v - math.floor(v);
end

local FX = {};

FX.fire = function (dl, x, y, w, h, t, n)
    dl:AddRectFilledMultiColor({ x, y + h * 0.45 }, { x + w, y + h }, rgba(255, 90, 20, 0), rgba(255, 90, 20, 0), rgba(255, 120, 30, 120), rgba(255, 120, 30, 120));
    for i = 1, n do
        local life = (t * (0.7 + rnd(i, 3) * 0.6) + rnd(i, 2)) % 1;
        local px = x + rnd(i, 1) * w + math.sin(t * 6 + i) * 2;
        local py = y + h - life * (h + 4);
        local sz = (1 - life) * h * 0.5 + 2;
        local a = math.floor((1 - life) * 230);
        dl:AddCircleFilled({ px, py + sz * 0.45 }, sz * 0.45, rgba(255, 90 + math.floor(life * 60), 20, a));
        dl:AddTriangleFilled({ px - sz * 0.45, py + sz * 0.5 }, { px, py - sz }, { px + sz * 0.45, py + sz * 0.5 }, rgba(255, 110 + math.floor(life * 80), 30, a));
        dl:AddTriangleFilled({ px - sz * 0.2, py + sz * 0.4 }, { px, py - sz * 0.4 }, { px + sz * 0.2, py + sz * 0.4 }, rgba(255, 230, 120, a));
    end
end

FX.water = function (dl, x, y, w, h, t, n)
    for i = 1, n do
        local life = (t * (0.35 + rnd(i, 3) * 0.4) + rnd(i, 2)) % 1;
        local r = 1.5 + rnd(i, 4) * math.max(2, h * 0.22);
        local px = x + rnd(i, 1) * w + math.sin(t * 3 + i * 1.7) * 3;
        local py = y + h + r - life * (h + r * 2);
        local a = math.floor(math.min(1, (1 - life) * 1.6) * 220);
        dl:AddCircle({ px, py }, r, rgba(170, 220, 255, a), 12, 1.2);
        dl:AddCircleFilled({ px - r * 0.35, py - r * 0.35 }, math.max(0.8, r * 0.25), rgba(255, 255, 255, a));
    end
end

FX.wind = function (dl, x, y, w, h, t, n)
    for i = 1, n do
        local life = (t * (0.5 + rnd(i, 3) * 0.5) + rnd(i, 2)) % 1;
        local px = x - 20 + life * (w + 40);
        local py = y + rnd(i, 1) * h + math.sin(t * 4 + i) * h * 0.15;
        local len = 8 + rnd(i, 4) * 16;
        local a = math.floor(math.sin(life * math.pi) * 200);
        dl:AddLine({ px, py }, { px + len, py - len * 0.18 }, rgba(190, 255, 210, a), 1.5);
        dl:AddLine({ px + len * 0.3, py + 2 }, { px + len * 0.9, py + 1 }, rgba(120, 230, 160, math.floor(a * 0.6)), 1);
    end
end

FX.thunder = function (dl, x, y, w, h, t, n)
    local f = math.floor(t * 7);
    local bolts = math.max(1, math.floor(n / 5));
    for b = 1, bolts do
        if (rnd(f, b) > 0.35) then
            local px = x + rnd(f, b + 10) * w;
            local py = y;
            local segs = 4;
            for k = 1, segs do
                local nx = px + (rnd(f * 3 + k, b) - 0.5) * h * 0.9;
                local ny = y + h * k / segs;
                dl:AddLine({ px, py }, { nx, ny }, rgba(210, 180, 255, 230), 2);
                dl:AddLine({ px, py }, { nx, ny }, rgba(255, 255, 255, 200), 1);
                px, py = nx, ny;
            end
        end
    end
    if (rnd(f, 99) > 0.7) then dl:AddRectFilled({ x, y }, { x + w, y + h }, rgba(200, 170, 255, 40)); end
end

FX.ice = function (dl, x, y, w, h, t, n)
    for i = 1, n do
        local a = math.sin(t * (2 + rnd(i, 3) * 3) + i) ;
        a = math.floor(a * a * 230);
        local px, py = x + rnd(i, 1) * w, y + rnd(i, 2) * h;
        local r = 1.5 + rnd(i, 4) * math.max(2, h * 0.2);
        local col = rgba(200, 240, 255, a);
        dl:AddTriangleFilled({ px - r * 0.6, py }, { px, py - r }, { px + r * 0.6, py }, col);
        dl:AddTriangleFilled({ px - r * 0.6, py }, { px, py + r }, { px + r * 0.6, py }, col);
    end
end

FX.earth = function (dl, x, y, w, h, t, n)
    local shake = math.sin(t * 40) * 0.8;
    for i = 1, n do
        local life = (t * (0.3 + rnd(i, 3) * 0.4) + rnd(i, 2)) % 1;
        local px = x + rnd(i, 1) * w - life * 10 + shake;
        local py = y - 2 + life * (h + 4);
        local r = 1 + rnd(i, 4) * math.max(1.5, h * 0.12);
        local a = math.floor(math.sin(life * math.pi) * 220);
        dl:AddRectFilled({ px - r, py - r }, { px + r, py + r }, rgba(214, 170, 100, a), 1);
    end
end

FX.light = function (dl, x, y, w, h, t, n)
    local rays = math.max(2, math.floor(n / 4));
    for i = 1, rays do
        local px = x + ((rnd(i, 1) + t * 0.15) % 1) * w;
        local a = math.floor((0.5 + 0.5 * math.sin(t * 3 + i * 2)) * 110);
        dl:AddLine({ px, y }, { px - h * 0.6, y + h }, rgba(255, 250, 210, a), 3);
    end
    for i = 1, n do
        local a = math.sin(t * (3 + rnd(i, 3) * 3) + i);
        a = math.floor(a * a * 240);
        local px, py = x + rnd(i, 1) * w, y + rnd(i, 2) * h;
        local r = 1.5 + rnd(i, 4) * math.max(2, h * 0.18);
        dl:AddLine({ px - r, py }, { px + r, py }, rgba(255, 255, 230, a), 1);
        dl:AddLine({ px, py - r }, { px, py + r }, rgba(255, 255, 230, a), 1);
    end
end

FX.dark = function (dl, x, y, w, h, t, n)
    local cx, cy = x + w / 2, y + h / 2;
    for i = 1, n do
        local life = (t * (0.3 + rnd(i, 3) * 0.3) + rnd(i, 2)) % 1;
        local ang = rnd(i, 1) * 6.283 + life * 2.5;
        local rx, ry = (1 - life) * w * 0.55, (1 - life) * h * 0.7;
        local px, py = cx + math.cos(ang) * rx, cy + math.sin(ang) * ry;
        local a = math.floor(math.sin(life * math.pi) * 220);
        dl:AddCircleFilled({ px, py }, 1 + rnd(i, 4) * math.max(1.5, h * 0.12), rgba(170, 110, 240, a));
    end
end

-- TP ready: a gold shimmer sweeping the bar and sparks rising off it (more at 3000)
FX.tp = function (dl, x, y, w, h, t, n)
    local sw = w * 0.18;
    local sx = x - sw + ((t * 0.6) % 1) * (w + sw * 2);
    dl:AddRectFilledMultiColor({ sx - sw / 2, y }, { sx, y + h }, rgba(255, 240, 180, 0), rgba(255, 240, 180, 150), rgba(255, 240, 180, 150), rgba(255, 240, 180, 0));
    dl:AddRectFilledMultiColor({ sx, y }, { sx + sw / 2, y + h }, rgba(255, 240, 180, 150), rgba(255, 240, 180, 0), rgba(255, 240, 180, 0), rgba(255, 240, 180, 150));
    for i = 1, n do
        local life = (t * (0.6 + rnd(i, 3) * 0.6) + rnd(i, 2)) % 1;
        local px = x + rnd(i, 1) * w;
        local py = y + h - life * (h + 6);
        dl:AddCircleFilled({ px, py }, 1.2 + (1 - life) * 1.3, rgba(255, 214, 120, math.floor((1 - life) * 230)));
    end
end

fx = function (dl, kind, x, y, w, h, t, amount)
    local f = FX[kind];
    if (f == nil or w <= 2 or h <= 2) then return; end
    local n = math.floor(math.max(3, w / 14) * (amount or 1));
    imgui.PushClipRect({ x, y }, { x + w, y + h }, true);
    pcall(f, dl, x, y, w, h, t, n);
    imgui.PopClipRect();
end

local function phone_header(dl, x, y, w, s)
    local fs = imgui.GetFontSize();
    imgui.SetCursorScreenPos({ x, y });
    if (imgui.InvisibleButton('##mb_name', { 74, fs + 2 }) and not P.swiping) then P.page = 1; end
    skin.text(dl, x, y, C.gold, PAGES[P.page]);
    local dx = x + skin.text_w(PAGES[P.page]) + 8;
    for i = 1, #PAGES do
        local on = i == P.page;
        local A = (KB.ios_face ~= nil and KB.ios()) and {} or art();   -- (fullui iOS: plain page dots)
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
    -- TP bar with 1000 / 2000 / 3000 notches
    local bonus = s.tp_bonus or 0;
    local right = (bonus > 0) and ('TP %d+%d'):format(s.tp, bonus) or ('TP %d'):format(s.tp);
    local note = nil;
    if (state.job == 'THF' and s.target ~= nil and s.target.monster) then note = ('TH %d'):format(state.th[s.target.id] or 0); end
    local note_color = C.green;
    if (s.chain_any ~= nil) then   -- the chain on your target: seconds until it closes (amber: until a closer can land; red: the last 2)
        local left, lc = XR.note(s.chain_any, s.now, SC_COLOR[s.chain_any.props[1]] or C.green);
        if (left ~= nil) then note = note and (left .. '  ' .. note) or left; note_color = lc; end
    end
    local rw = skin.text_w(right) + 8 + (note and (skin.text_w(note) + 10) or 0);
    local bx = x + 120;
    local bw = math.max(40, w - 120 - rw);
    local by = y + math.floor(fs / 2) - 3;
    local frac = math.min(1, s.tp / 3000);
    local ready = s.tp >= 1000;
    skin.strip(dl, bx, by, bw, 6, frac, ready and C.tpws_a or C.tp_a, ready and C.tpws_b or C.tp_b);
    if (bonus > 0 and s.tp < 3000) then   -- the weapon's TP Bonus: an extension past your TP, striped
        local x0 = bx + math.floor(bw * frac);
        local x1 = bx + math.floor(bw * math.min(1, (s.tp + bonus) / 3000));
        dl:AddRectFilled({ x0, by }, { x1, by + 6 }, rgba(255, 226, 140, 110), 0);
        imgui.PushClipRect({ x0, by }, { x1, by + 6 }, true);
        local off = (s.now * 12) % 6;
        for sx = x0 - 6 + off, x1, 6 do dl:AddLine({ sx, by + 6 }, { sx + 6, by }, rgba(255, 250, 220, 200), 1.5); end
        imgui.PopClipRect();
    end
    -- the bar comes alive: the open skillchain's element, else gold once TP is ready
    local fxk = s.chain and FX_OF[s.chain.props[1]] or (ready and 'tp' or nil);
    if (fxk ~= nil) then fx(dl, fxk, bx - 2, y - 1, bw + 4, fs + 3, s.now, (s.chain or s.tp >= 3000) and 1.6 or 1); end
    for k = 1, 2 do
        local nx = bx + math.floor(bw * k / 3);
        dl:AddLine({ nx, by - 1 }, { nx, by + 7 }, rgba(255, 255, 255, 150), 1);
    end
    skin.text_right(dl, x + w, y, ready and C.gold or C.dim, right);
    if (note ~= nil) then skin.text_right(dl, x + w - skin.text_w(right) - 10, y, note_color, note); end
    if (s.chain_any ~= nil) then XR.bar(dl, x, y + fs + 1, w, XR.window(s.chain_any, s.now), SC_COLOR[s.chain_any.props[1]] or C.green, 2); end   -- the chain's time, the whole width
    return y + fs + 4;
end

-- Row 3's wide go-to tile for the job
local function goto_tile(dl, x, y, w, h, s, ws)
    local job = state.job;
    local top = ws[1];
    local ready = s.tp >= 1000;
    if (job == 'DRG') then
        -- the next jump: with the wyvern out Spirit/Soul Jump, then Jump, High Jump
        local order = s.pet and { 'Spirit Jump', 'Soul Jump', 'Jump', 'High Jump' } or { 'Jump', 'High Jump', 'Spirit Jump', 'Soul Jump' };
        local pick, wait = nil, nil;
        for _, n in ipairs(order) do
            if (knows(n)) then
                local cd = recast(n);
                if (cd == 0) then pick = n; break; end
                if (wait == nil or cd < wait[2]) then wait = { n, cd }; end
            end
        end
        local label = pick or (wait and wait[1]) or 'Jump';
        if (ptile(dl, '##mb_goto', x, y, w, h, { wide = true, label = 'Next: ' .. label, pic = label, sub = pick and 'TP and a hit' or ('ready in ' .. skin.fmt_cd(wait and wait[2] or 0)),
                tone = pick and 'gold' or nil, dim = pick == nil, right = s.pet and 'wyvern' or nil, right_color = C.green })) then
            if (pick ~= nil) then send(ja_command(pick)); end
        end
        return;
    end
    if (job == 'THF' and top ~= nil and knows('Sneak Attack') and recast('Sneak Attack') == 0) then
        if (ptile(dl, '##mb_goto', x, y, w, h, XR.ws_opts({ wide = true, label = 'Sneak + ' .. top, pic = 'Sneak Attack', sub = ready and 'SA then WS' or 'needs 1000 TP',
                tone = ready and 'gold' or nil, lit = ready, ref = skin.status_icon(65) }, s.tp, s.tp_bonus, nil, top))) then
            if (ready) then then_send(ja_command('Sneak Attack'), function () ws_send(top); end); end
        end
        return;
    end
    if (top == nil) then
        ptile(dl, '##mb_goto', x, y, w, h, { wide = true, label = 'No weapon skill', sub = 'for the weapon in hand', dim = true });
        return;
    end
    local res = s.chain and chain_result(s.chain.props, top) or nil;
    if (ptile(dl, '##mb_goto', x, y, w, h, XR.ws_opts({ wide = true, label = top, sub = res and ('closes ' .. res) or (ready and 'ready' or 'needs 1000 TP'),
            sub_color = res and C.green or nil, tone = ready and 'gold' or nil, lit = ready, right = ready and ('%d'):format(s.tp) or nil,
            fx = res and FX_OF[res] or nil, fx_sc = res }, s.tp, s.tp_bonus, res and XR.window(s.chain, s.now) or nil, top))) then
        if (ready) then ws_send(top); end
    end
end

local function page_fight(dl, x, y, w, rh, s)
    local job = state.job;
    -- row 1: weapon skills of the weapon in hand
    local ws = weapon_skills(job, 5);
    -- chain open: tiles stay where they are (eyes-up play); closers just animate in place
    local ready = s.tp >= 1000;
    if (#ws == 0) then
        skin.text(dl, x + 4, y + math.floor((rh - imgui.GetFontSize()) / 2), C.dim, 'No weapon skills for the weapon in hand.');
    else
        local at = row(x, w, #ws, 4);
        for i, n in ipairs(ws) do
            local tx, tw = at(i);
            local res = s.chain and chain_result(s.chain.props, n) or nil;
            if (ptile(dl, '##mb_ws' .. i, tx, y, tw, rh, XR.ws_opts({ label = n, fallback = letters(n), tone = ready and 'gold' or nil, lit = ready and res ~= nil, icon = XI and XI.ws(n) or nil,
                    badge = res and res:sub(1, 4) or nil, badge_color = C.green, fx = res and FX_OF[res] or nil, fx_sc = res },
                    s.tp, s.tp_bonus, res and XR.window(s.chain, s.now) or nil, n))) then
                if (ready) then ws_send(n); else haptic('error'); end
            end
        end
    end
    y = y + rh + 4;
    -- row 2: the job's main abilities
    local main = ability_list(job, 'main');
    local n2 = math.max(1, math.min(6, #main));
    local at = row(x, w, n2, 4);
    for i = 1, math.min(6, #main) do
        local tx, tw = at(i);
        local extra = nil;
        if (main[i] == 'Angon' and state.ammo ~= 'Angon') then extra = { dim = true, badge = 'no ammo', badge_color = C.amber }; end
        if ((main[i] == 'Spirit Jump' or main[i] == 'Soul Jump') and not s.pet) then extra = { dim = true }; end
        ja_tile(dl, '##mb_ja' .. i, tx, y, tw, rh, main[i], s, extra);
    end
    y = y + rh + 4;
    -- row 3: go-to, SP abilities, best subjob ability
    local gw = math.floor(w * 0.42);
    goto_tile(dl, x, y, gw, rh, s, ws);
    local rest = {};
    for _, n in ipairs(DEF[job].sp) do if (knows(n)) then rest[#rest + 1] = n; end end
    local shown = {};
    for i = 1, math.min(6, #main) do shown[main[i]] = true; end
    local sb = sub_best(shown);
    if (sb ~= nil) then rest[#rest + 1] = sb; end
    if (#rest > 0) then
        local at3 = row(x + gw + 4, w - gw - 4, #rest, 4);
        for i, n in ipairs(rest) do
            local tx, tw = at3(i);
            ja_tile(dl, '##mb_r3' .. i, tx, y, tw, rh, n, s, nil);
        end
    end
end

local function page_ability(dl, x, y, w, rh, rh2, s)
    local list = ability_list(state.job, 'all');
    if (#list == 0) then
        skin.text(dl, x, y + 4, C.dim, 'No abilities yet.');
        return;
    end
    -- two rows while they fit, three when there are many (main job, SP, subjob)
    local rows = (#list > 12) and 3 or 2;
    local th = (rows == 3) and rh or rh2;
    local n = math.max(1, math.ceil(#list / rows));
    local at = row(x, w, n, 4);
    for i, name in ipairs(list) do
        local r, c = math.floor((i - 1) / n), (i - 1) % n + 1;
        local tx, tw = at(c);
        ja_tile(dl, '##mb_ab' .. i, tx, y + r * (th + 4), tw, th, name, s, nil);
    end
end

local function page_gear(dl, x, y, w, rh, s)
    local job = state.job;
    local d = DEF[job];
    local fs = imgui.GetFontSize();
    local lw = 54;
    local function tiles(yy, title, list)
        skin.text(dl, x, yy + math.floor((rh - fs) / 2), C.dim, title);
        local at = row(x + lw, w - lw, #list, 4);
        for i, it in ipairs(list) do
            local tx, tw = at(i);
            if (it.draw ~= nil) then
                it.draw(tx, yy, tw, rh);
            elseif (ptile(dl, it.id, tx, yy, tw, rh, { label = it.label, on = it.on, dim = it.dim, badge = it.badge, badge_color = C.amber })) then
                it.fn();
            end
        end
    end
    local yy = y;
    if (d.stances ~= nil) then
        local list = {};
        for _, st in ipairs(d.stances) do
            list[#list + 1] = { id = '##mb_st_' .. st.key, label = st.label, on = state.main == st.main, fn = function () lac_send(st.key); end };
        end
        tiles(yy, 'Weapon', list);
        yy = yy + rh + 4;
    end
    local modes = {};
    if (d.modes ~= nil) then
        local kraken = state.main == 'Kraken Club' or state.sub == 'Kraken Club';
        for _, m in ipairs(d.modes) do
            modes[#modes + 1] = { id = '##mb_md_' .. m, label = m, on = state.mode.THF == m or (kraken and m == 'KCLUB'),
                badge = (kraken and m == 'KCLUB') and 'auto' or nil, fn = function () lac_send('mode ' .. m:lower()); end };
        end
    end
    if (d.ampulla) then
        local burned = state.gil_fight > 0 and (state.gil_fight >= 1000 and ('%dk'):format(math.floor(state.gil_fight / 1000)) or tostring(state.gil_fight)) or nil;
        modes[#modes + 1] = { id = '##mb_amp', label = 'Ampulla', on = state.ampulla, badge = burned,
            fn = function () lac_send('ampulla ' .. (state.ampulla and 'off' or 'on')); end };
        modes[#modes + 1] = { id = '##mb_ampuse', label = 'Use Ampulla', dim = state.ammo ~= 'Hoxne Ampulla',
            fn = function () send('/item "Hoxne Ampulla" <me>'); end };
    end
    if (d.th) then
        modes[#modes + 1] = { id = '##mb_th', label = 'TH tag', on = state.th_tag, fn = function () lac_send('th ' .. (state.th_tag and 'off' or 'on')); end };
    end
    if (#modes > 0) then
        tiles(yy, 'Mode', modes);
        yy = yy + rh + 4;
    end
    local tools = {
        { id = '##mb_warp', label = 'Warp', fn = function () lac_send('warp'); end },
        { id = '##mb_unlock', label = 'Unlock', fn = function () lac_send('unlock'); end },
        { id = '##mb_status', label = 'Gear status', fn = function () lac_send('status'); end },
    };
    -- Lockstyle (steadyform 1.2's libs/lockstyle.lua): tap locks this job's style, hold picks 1-20 or Off
    local okl, lockstyle = pcall(require, 'lockstyle');
    if (okl and type(lockstyle) == 'table' and lockstyle.tile ~= nil) then
        tools[#tools + 1] = { draw = function (tx, ty, tw, th) local px, py, pw, ph = XL.place(tx, ty, tw, th); if (px ~= nil) then lockstyle.tile('##mb_lockstyle', px, py, pw, ph, { swiping = P.swiping }); end end };
    end
    tiles(yy, 'Tools', tools);
end

-- The chain window on your target: banner, then your closers, big
local function page_chain(dl, x, y, w, rh, s)
    local c = s.chain;
    local fs = imgui.GetFontSize();
    local left = math.max(0, c.till - s.now);
    local frac = left / math.max(1, c.till - c.at);
    local col = SC_COLOR[c.props[1]] or { 70, 190, 138 };
    dl:AddRectFilled({ x, y }, { x + w, y + rh }, skin.with_alpha(skin.INK, 255), 6);
    skin.gradient(dl, x + 2, y + 2, math.floor((w - 4) * frac), rh - 4, col, { math.floor(col[1] * 0.35), math.floor(col[2] * 0.35), math.floor(col[3] * 0.35) });
    fx(dl, FX_OF[c.props[1]] or 'light', x + 2, y + 2, math.floor((w - 4) * frac), rh - 4, s.now, 2.2);
    dl:AddRect({ x, y }, { x + w, y + rh }, rgba(255, 255, 240, math.floor(150 + 105 * s.pulse)), 6, 0, 2);
    local title = c.sc and (c.sc:upper() .. ' (step ' .. c.step .. ')') or (c.name:upper() .. ' OPEN');
    otext(dl, x + 10, y + math.floor((rh - fs) / 2), C.white, title);
    local sub = c.sc and '' or table.concat(c.props, ' / ');
    otext(dl, x + 18 + skin.text_w(title), y + math.floor((rh - fs) / 2), { 220, 226, 255 }, skin.fit(sub, w - 80 - skin.text_w(title)));
    otext_right(dl, x + w - 10, y + math.floor((rh - fs) / 2), C.white, ('%.1fs'):format(left));
    y = y + rh + 4;
    local ready = s.tp >= 1000;
    local closers, others = {}, {};
    for _, n in ipairs(weapon_skills(state.job, 8)) do
        local r = chain_result(c.props, n);
        if (r ~= nil) then closers[#closers + 1] = { n, r }; else others[#others + 1] = n; end
    end
    table.sort(closers, function (a, b) return (LEVEL[a[2]] or 1) > (LEVEL[b[2]] or 1); end);
    local list = {};
    for i = 1, math.min(3, #closers) do list[#list + 1] = closers[i]; end
    if (#list == 0) then
        skin.text(dl, x + 4, y + 4, C.dim, 'Nothing in hand closes it.' .. (others[1] and (' ' .. others[1] .. ' would start a new chain.') or ''));
        return;
    end
    local at = row(x, w, #list, 5);
    for i, it in ipairs(list) do
        local tx, tw = at(i);
        if (ptile(dl, '##mb_cl' .. i, tx, y, tw, rh * 2 + 4, { wide = true, label = it[1], sub = '-> ' .. it[2], sub_color = C.green,
                tone = i == 1 and 'gold' or nil, dim = not ready, lit = ready and i == 1, right = (not ready) and 'TP' or nil,
                fx = FX_OF[it[2]], fx_sc = it[2], fx_amount = 2 })) then
            if (ready) then ws_send(it[1]); else haptic('error'); end
        end
    end
end

local function phone_draw(w, h)
    local s = state.phone_s;
    imgui.SetWindowFontScale(0.62);
    if (s == nil or state.job == nil) then
        imgui.TextDisabled('meleeband: waiting for the game.');
        return;
    end
    if (KB.level_page(w, h, state.job)) then return; end   -- leveling: only what works now (xi_usable)
    if (KB.matte()) then   -- the Matte black look (xi_matte): the five tabs (xi_tabs), its own pages in them
        local c = s.chain_any;
        local win = c and XR.window(c, s.now) or nil;
        local wc = win and XR.col(win, SC_COLOR[c.props[1]] or C.green) or nil;
        local o = { tp = s.tp, tp_bonus = s.tp_bonus, chain = c, win = win, win_color = wc };
        if (win ~= nil) then o.note, o.note_color = XR.note(c, s.now, wc); end
        if (state.job == 'THF' and s.target ~= nil and s.target.monster) then o.extra, o.extra_color = ('TH %d'):format(state.th[s.target.id] or 0), C.green; end
        for n, id in pairs(ICON) do KB.ICON[n] = id; end   -- (its buffs light the shared tiles)
        if (KB.own_tabs(w, h, state.job, P, { fight = function (dl, x, y, pw, rh) page_fight(dl, x, y, pw, rh, state.phone_s); end,
                gear = function (dl, x, y, pw, rh) page_gear(dl, x, y, pw, rh, state.phone_s); end }, o)) then return; end
    end
    local ok, err = pcall(function ()
        local dl = imgui.GetWindowDrawList();
        local x, y = v2(imgui.GetCursorScreenPos());
        -- the swipe (archmage's): pages side by side, the finger drags them, they ease home
        local dx = 0;
        local held = imgui.IsMouseDown(0);
        if (held or imgui.IsMouseReleased(0)) then dx = v2(imgui.GetMouseDragDelta(0, 0)); end
        P.swiping = math.abs(dx) > 22;
        local span = w + 12;
        local takeover = false;   -- Onzozo: a chain never takes the band over; the WS tiles animate in place
        if (takeover) then
            P.off = 0;
        elseif (imgui.IsMouseReleased(0) and math.abs(dx) > 50) then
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
        local land = XL.on();
        if (land) then imgui.SetWindowFontScale(XL.FONT); end   -- landscape's narrow tiles
        local avail;
        if (land) then   -- landscape: the bar (dots, TP and its bonus) and a 4 by 4 page; no header strip
            y = XL.bar(dl, x, y, w, npg, cpg, s.tp, s.tp_bonus, s.chain_any and XR.chain_info(s.chain_any, s.now, SC_COLOR[s.chain_any.props[1]] or C.green) or nil);
            avail = h - XL.BAR - 2;
        else
            y = phone_header(dl, x, y, w, s);
            avail = h - (imgui.GetFontSize() + 4) - 2;
        end
        if (not land and KB.equip ~= nil) then w = KB.equip(dl, x, y, w, avail); end   -- worn gear: stays while the pages swipe
        local rh = math.max(24, math.floor((avail - 8) / 3));
        local rh2 = math.max(30, math.floor((avail - 4) / 2));
        local function draw_page(i, px)
            imgui.PushID('mb_page' .. i);
            if (land) then XL.begin(px, y, w, avail, i, fsub); end
            if (i == 1) then page_fight(dl, px, y, w, rh, s);
            elseif (i == 2) then page_ability(dl, px, y, w, rh, rh2, s);
            else page_gear(dl, px, y, w, rh, s); end
            XL.finish();
            imgui.PopID();
        end
        if (takeover) then
            if (land) then XL.begin(x, y, w, avail, 'takeover'); end
            page_chain(dl, x, y, w, rh, s);
            XL.finish();
        else
            local off = math.floor(P.off or 0);
            imgui.PushClipRect({ x - 2, y - 2 }, { x + w + 2, y + avail + 2 }, true);
            draw_page(P.page, x + off);
            if (off < 0) then draw_page(P.page % #PAGES + 1, x + off + span); end
            if (off > 0) then draw_page((P.page - 2) % #PAGES + 1, x + off - span); end
            imgui.PopClipRect();
        end
        imgui.SetCursorScreenPos({ x, y });
        imgui.Dummy({ w, 1 });
    end);
    if (not ok) then imgui.TextColored({ 1, 0.5, 0.4, 1 }, 'meleeband: ' .. tostring(err)); end
end

-- One page in the band, named for the job, while you are one of these jobs
local function phone_sync(job)
    if (not PHONE) then return; end
    if (P.shown ~= nil and P.shown ~= job) then
        xi.panel.remove(P.shown);
        P.shown = nil;
    end
    if (job ~= nil and P.shown == nil) then
        if (xi.panel.page(job, phone_draw, 5)) then P.shown = job; end
    end
end

---------------------------------------------------------------------------
-- Events
---------------------------------------------------------------------------
local function read_buffs()
    local out = {};
    local ok, ids = pcall(function () return AshitaCore:GetMemoryManager():GetPlayer():GetBuffs(); end);
    if (not ok or ids == nil) then return out; end
    for _, id in pairs(ids) do
        if (id ~= nil and id > 0 and id ~= 255) then out[id] = true; end
    end
    return out;
end

ashita.events.register('d3d_present', 'meleeband_present', function ()
    local me = my_id();
    if (me == nil or me == 0) then phone_sync(nil); return; end
    local pm = AshitaCore:GetMemoryManager():GetPlayer();
    local jid = pm:GetMainJob();
    if (jid ~= state.last_job) then
        state.last_job = jid;
        state.mode.THF, state.th_tag, state.ampulla = 'Normal', true, false;   -- the profile reloads with its defaults
        state.gil_fight, state.gil_last = 0, nil;
        state.chains, state.arm, state.pending = {}, {}, nil;
        P.page, P.off = 1, 0;
    end
    state.job = JOB[jid];
    phone_sync(state.job);
    if (state.job == nil) then state.phone_s = nil; return; end

    local now = os.clock();
    if (now - state.scan_at >= 0.2) then
        state.scan_at = now;
        pcall(scan);
    end
    if (state.pending ~= nil and now >= state.pending.at) then
        local cmd = state.pending.command;
        state.pending = nil;
        if (type(cmd) == 'function') then cmd(); else send(cmd); end
    end
    local party = AshitaCore:GetMemoryManager():GetParty();
    local idx = my_index();
    local engaged = idx ~= nil and idx ~= 0 and AshitaCore:GetMemoryManager():GetEntity():GetStatus(idx) == 1;
    local s = {
        now = now,
        pulse = 0.5 + 0.5 * math.sin(now * 8),
        tp = party:GetMemberTP(0) or 0,
        buffs = read_buffs(),
        target = target_info(),
        engaged = engaged,
        pet = state.job == 'DRG' and has_pet() or false,
    };
    s.chain = active_chain(s);
    s.chain_any = s.target and state.chains[s.target.id] or nil;   -- closable or not yet (the countdowns)
    s.tp_bonus = (TP_BONUS[state.main or ''] or 0) + (TP_BONUS[state.sub or ''] or 0) + (MOONSHADE[state.job] and 250 or 0);
    state.footwork = s.buffs[406] ~= nil;
    -- the profile turns Ampulla mode on when the ampulla is worn by hand; follow it
    if (state.job == 'MNK' and not state.ampulla and state.ammo == 'Hoxne Ampulla' and now - (state.amp_off_at or 0) > 5) then state.ampulla = true; end
    -- Ampulla gil burn (MNK, Ampulla mode): only drops in gil count, sampled each second while engaged
    if (state.ampulla and now - (state.gil_at or 0) >= 1.0) then
        state.gil_at = now;
        local okg, g = pcall(function () return AshitaCore:GetMemoryManager():GetInventory():GetContainerItem(0, 0).Count; end);
        if (okg and g ~= nil) then
            if (engaged and not state.gil_engaged) then state.gil_fight = 0; end
            if (engaged and state.gil_last ~= nil and g < state.gil_last) then state.gil_fight = state.gil_fight + (state.gil_last - g); end
            state.gil_last, state.gil_engaged = g, engaged;
        end
    end
    if (s.tp >= 1000 and state.tp_was < 1000) then haptic('tick'); end
    if (s.tp >= 3000 and state.tp_was < 3000) then haptic('fire'); end
    state.tp_was = s.tp;
    state.phone_s = s;
    -- magic burst nodules whenever the subjob can burst the skillchain on your target (xi_mb)
    pcall(function ()
        local c = s.target and state.chains[s.target.id] or nil;
        local items = (c ~= nil and c.sc ~= nil and now < c.till) and XM.options(c.sc, {}) or nil;
        if (items ~= nil and #items == 0) then items = nil; end
        for _, it in ipairs(items or NODULES.items or {}) do
            it.cd = XM.cd(it);
            it.tap = it.tap or function (item) send(item.cmd); haptic('tick'); end;
        end
        NODULES:draw(items ~= nil, items, { pulse = s.pulse, refuse = function () haptic('error'); end,
            win = items ~= nil and { left = c.till - now, span = c.till - (c.hit or c.at or now) } or nil,   -- the burst window's time left
            on_error = function (e) msg('burst nodules: ' .. e); end });
    end);
end);

ashita.events.register('packet_in', 'meleeband_packet_in', function (e)
    pcall(KB.level_packet, e);
    if (e.id == 0x028) then
        pcall(on_action, e);
    elseif (e.id == 0x029) then
        pcall(on_message, e);
    elseif (e.id == 0x00A) then
        state.chains, state.th = {}, {};
    end
end);

ashita.events.register('command', 'meleeband_command', function (e)
    local args = e.command:args();
    if (#args == 0) then return; end
    local c = args[1]:lower();
    if (c == '/lac' and args[2] and args[2]:lower() == 'fwd') then
        mirror_lac(args);   -- not blocked: LuAshitacast still gets it
        return;
    end
    if (c ~= '/meleeband' and c ~= '/mb') then return; end
    e.blocked = true;
    local sub = args[2] and args[2]:lower() or '';
    if (sub == 'reset') then
        state.chains, state.th = {}, {};
        msg('Chain windows and TH log cleared.');
    else
        msg('meleeband ' .. addon.version .. '. Phone band for MNK WAR THF DRG. /mb reset clears chain windows.');
    end
end);

ashita.events.register('load', 'meleeband_load', function ()
    msg('meleeband ' .. addon.version .. ' loaded.');
end);

ashita.events.register('unload', 'meleeband_unload', function ()
    if (PHONE and P.shown ~= nil) then xi.panel.remove(P.shown); end
    skin.release();
end);

KB.own_shown = function () return P.shown ~= nil and P.shown ~= false; end   -- (/bands answers in the band on screen)
