--[[
  archmage -- Rinna's Black Mage panel for Ashita v4. Sibling of duelist (RDM),
  ankusa (BST), animator (PUP) and shinobi (NIN).

  Display + one-press helpers. Every spell, ability and weapon change happens
  because you clicked a button or typed a command. The one thing that acts on
  its own is "Auto MB": when a skillchain lands on your target the addon turns
  the LuAshitacast Magic Burst gear layer on for the burst window and off again
  afterwards. It only flips a gear mode (it never casts), it is a chip you can
  switch off, and the choice is remembered.

    * Vitals: MP gauge (the one you steer by) with an HP strip above it, and TP
      (lit at 1000; Myrkr is offered when Hvergelmir is in hand).
    * Elements: six element crystals. Pick one and the tier row (I..VI, -ja,
      Ancient Magic II) shows each spell's recast and casts it on click; "Cast"
      sends the highest ready tier and tells you how many of those your MP buys.
    * Magic Burst helper: when a skillchain closes, a banner names it, counts the
      window down, lights the crystals that burst it and offers your best ready
      nuke for each of those elements.
    * Utility: Stun, Impact, Death, best Aspir, best Drain, Sleepga II, Breakga,
      Comet, and Myrkr when Hvergelmir is out.
    * Emergency abilities: Manafont, Mana Wall, Elemental Seal, Manawell,
      Cascade, Enmity Douse, Subtle Sorcery, Convert (/RDM). The SP abilities and
      Convert take two presses. Mana Wall can take Kaumodaki first (the GearSwap
      macro did), skipped when you have TP banked.
    * Buffs: the self-buffs your subjob can cast (Refresh, Haste, Phalanx,
      Stoneskin, Blink, Aquaveil, Utsusemi, Sublimation) plus Laevateinn's
      aftermath, as the game's own status icons. A missing one is greyed; click
      it to cast it.
    * Crowd control: sleeps, binds and breaks you landed, with estimated time
      left, on every monster, so adds do not wake up unnoticed.
    * Action feed: your spells as they start and as they land (damage, bursts,
      resists, MP drained), abilities, weapon skills and skillchains.
    * Gear modes: weapon stance, Burst, Occult, Spaekona, Relic burst, DT and cast
      notes, through the LuAshitacast profile (/lac fwd ...), so the sets
      themselves live in one place: BLM.lua.
    * Kraken Club advisor: rolling melee hit rate while a club stance is out.

  Commands: /archmage (or /blm)
    /blm                 toggle the window
    /blm full | compact | mini     pick a view
    /blm burst [on|off]  Auto MB gear
    /blm element <name>  pick the element crystal (fire ice wind earth thunder water)
    /blm nuke            cast the highest ready tier of the picked element
    /blm reset           clear timers, hit-rate samples and the feed
    /blm retry           re-enable drawing after an error
--]]

addon.name    = 'archmage';
addon.author  = 'Lord Onzozo';
addon.version = '1.0-phone';
addon.desc    = 'Black Mage panel: element tiers, magic burst helper, Mana Wall / Manafont, crowd control timers, action feed, gear modes, Kraken Club advisor.';
addon.link    = '';

require('common');
local chat     = require('chat');
local imgui    = require('imgui');
local settings = require('settings');
local skin     = require('xi_skin');
-- the xi library set (addons/libs): chat, the 0x028 parser, skillchain messages
local U        = require('xi_util');
-- (r17f1) tier VI (Fire VI .. Water VI: 100 job points), Aspir III (550), Death (1200) are job-point gifts: xi_util's
-- can_cast wants GetJobPointsSpent >= the need, and that reads 0 until the game holds the job point totals, so a BLM 99
-- that knows them lost every one from the band. A gift is learned by spending the points, so with the count unread
-- knowing the spell (HasSpell, already checked) is enough. Before xi_band loads: its K.can_cast is this one.
do
    local cc = U.can_cast;
    if (type(cc) == 'function' and not U.jp_unread_ok) then
        U.jp_unread_ok = true;
        U.can_cast = function (name)
            local ok, why = cc(name);
            if (ok or why ~= 'job points') then return ok, why; end
            local okp, spent = pcall(function () local p = AshitaCore:GetMemoryManager():GetPlayer(); return p:GetJobPointsSpent(p:GetMainJob()); end);
            if (okp and (tonumber(spent) or 0) <= 0) then return true; end
            return ok, why;
        end
    end
end
local XL       = require('xi_land');   -- landscape: the band a small panel, its tiles a 4 by 4 grid
local KB       = require('xi_band');   -- (its round tile, for landscape's fans; KB.XR: xi_wsready, the WS fill / countdowns / xi_wsq)
local XA       = require('xi_actions');
local XC       = require('xi_chain');
local XB       = require('xi_burst');
local XT       = require('xi_tp');
local XF       = require('xi_fx');
local CHAINS   = {};                         -- [monster id] = chain (xi_chain, from the game's events): the WS closers
local NODULES  = XB.new('##archmage_burst');

local C, v2, rgba = skin.C, skin.v2, skin.rgba;

---------------------------------------------------------------------------
-- Constants
---------------------------------------------------------------------------
local W  = 360;   -- content width, full and compact
local WM = 244;   -- content width, mini

local JOB_BLM = 4;

-- Element order: Fire Ice Wind Earth Thunder Water Light Dark
local EL = { 'Fire', 'Ice', 'Wind', 'Earth', 'Thunder', 'Water', 'Light', 'Dark' };
local EL_KEY = { fire = 1, ice = 2, blizzard = 2, wind = 3, aero = 3, earth = 4, stone = 4, thunder = 5, lightning = 5, water = 6 };

-- Nuke lines per element: tier I..V run base..base+4, VI has its own id; the
-- -ja and the Ancient Magic II spell of the same element.
local LINES = {
    [1] = { name = 'Fire',     base = 144, six = 849, ja = { 496, 'Firaja' },   am = { 205, 'Flare II' } },
    [2] = { name = 'Blizzard', base = 149, six = 850, ja = { 497, 'Blizzaja' }, am = { 207, 'Freeze II' } },
    [3] = { name = 'Aero',     base = 154, six = 851, ja = { 498, 'Aeroja' },   am = { 209, 'Tornado II' } },
    [4] = { name = 'Stone',    base = 159, six = 852, ja = { 499, 'Stoneja' },  am = { 211, 'Quake II' } },
    [5] = { name = 'Thunder',  base = 164, six = 853, ja = { 500, 'Thundaja' }, am = { 213, 'Burst II' } },
    [6] = { name = 'Water',    base = 169, six = 854, ja = { 501, 'Waterja' },  am = { 215, 'Flood II' } },
};
local TIER = { '', ' II', ' III', ' IV', ' V', ' VI' };
local TIER_LABEL = { 'I', 'II', 'III', 'IV', 'V', 'VI' };
local NUKE_ORDER = { 5, 2, 1, 3, 6, 4 };   -- offer the stronger lines first

local function tier_id(el, tier)
    local l = LINES[el];
    if (tier == 6) then return l.six; end
    return l.base + tier - 1;
end

-- Ability recast timer ids
local RC = { manafont = 0, cascade = 12, douse = 34, manawell = 35, seal = 38, manawall = 39, convert = 49, subtle = 254 };

-- Status ids
local ST = {
    manafont = 47, seal = 79, manawell = 229, manawall = 437, subtle = 493, cascade = 598,
    haste = 33, blink = 36, stoneskin = 37, aquaveil = 39, refresh = 43, reraise = 113, phalanx = 116,
    sublimation = 187, sublimation_done = 188,
};

-- Self-buffs per subjob: key, label, status id, command. Shown when the subjob is on.
local SUB_BUFFS = {
    RDM = { { 'refresh', 'Refresh', ST.refresh, '/ma "Refresh" <me>' }, { 'haste', 'Haste', ST.haste, '/ma "Haste" <me>' },
            { 'phalanx', 'Phalanx', ST.phalanx, '/ma "Phalanx" <me>' }, { 'stoneskin', 'Stoneskin', ST.stoneskin, '/ma "Stoneskin" <me>' },
            { 'blink', 'Blink', ST.blink, '/ma "Blink" <me>' }, { 'aquaveil', 'Aquaveil', ST.aquaveil, '/ma "Aquaveil" <me>' } },
    WHM = { { 'haste', 'Haste', ST.haste, '/ma "Haste" <me>' }, { 'stoneskin', 'Stoneskin', ST.stoneskin, '/ma "Stoneskin" <me>' },
            { 'blink', 'Blink', ST.blink, '/ma "Blink" <me>' }, { 'aquaveil', 'Aquaveil', ST.aquaveil, '/ma "Aquaveil" <me>' },
            { 'reraise', 'Reraise', ST.reraise, '/ma "Reraise" <me>' } },
    SCH = { { 'sublimation', 'Sublimation', ST.sublimation, '/ja "Sublimation" <me>' }, { 'stoneskin', 'Stoneskin', ST.stoneskin, '/ma "Stoneskin" <me>' },
            { 'blink', 'Blink', ST.blink, '/ma "Blink" <me>' }, { 'aquaveil', 'Aquaveil', ST.aquaveil, '/ma "Aquaveil" <me>' } },
    NIN = { { 'utsusemi', 'Utsusemi', 66, '/ma "Utsusemi: Ni" <me>' } },
};

-- Crowd control you land: [spell id] = { name, base seconds, status id, element }
local CC = {
    [253] = { 'Sleep', 60, 2, 8 }, [259] = { 'Sleep II', 90, 2, 8 },
    [273] = { 'Sleepga', 60, 2, 8 }, [274] = { 'Sleepga II', 90, 2, 8 },
    [363] = { 'Sleepga', 60, 2, 8 }, [364] = { 'Sleepga II', 90, 2, 8 },
    [258] = { 'Bind', 60, 11, 2 }, [255] = { 'Break', 30, 7, 4 }, [365] = { 'Breakga', 30, 7, 4 },
};

-- Skillchain add-effect message ids -> name; name -> burst elements.
local SC_NAMES = {
    'Light', 'Darkness', 'Gravitation', 'Fragmentation', 'Distortion', 'Fusion', 'Compression',
    'Liquefaction', 'Induration', 'Reverberation', 'Transfixion', 'Scission', 'Detonation', 'Impaction',
};
local SC_MSG = { [767] = 'Radiance', [768] = 'Umbra', [769] = 'Radiance', [770] = 'Umbra' };
for i, n in ipairs(SC_NAMES) do SC_MSG[287 + i] = n; SC_MSG[384 + i] = n; end
local SC_ELEMENTS = {
    Light = { 1, 3, 5, 7 }, Radiance = { 1, 3, 5, 7 }, Darkness = { 4, 2, 6, 8 }, Umbra = { 4, 2, 6, 8 },
    Gravitation = { 4, 8 }, Fragmentation = { 3, 5 }, Distortion = { 2, 6 }, Fusion = { 1, 7 },
    Compression = { 8 }, Liquefaction = { 1 }, Induration = { 2 }, Reverberation = { 6 },
    Transfixion = { 7 }, Scission = { 4 }, Detonation = { 3 }, Impaction = { 5 },
};

-- Weapon stances (the LuAshitacast profile's command words).
local STANCES = {
    { key = 'auto',       label = 'Auto',   tip = 'Auto: Hvergelmir for precast, Laevateinn for the nuke, every cast.\nA weapon change zeroes TP.' },
    { key = 'laev',       label = 'Laev',   tip = 'Laevateinn + Khonsu held. Vidohunir aftermath 3 is the point: multi-attacks\nto build your own skillchain.' },
    { key = 'hverg',      label = 'Hverg',  tip = 'Hvergelmir + Khonsu held (Fast Cast+50, Myrkr).' },
    { key = 'khat',       label = 'Khat',   tip = 'Khatvanga + Khonsu held: Shattersoul opens Umbra / Radiance chains.' },
    { key = 'bunzi',      label = 'Bunzi',  tip = 'Bunzi\'s Rod + Ammurapi Shield (Magic Burst+10).' },
    { key = 'kaumo',      label = 'Kaumo',  tip = 'Kaumodaki + Khonsu: "Mana Wall"+25%, DT-15%. The Mana Wall stick.' },
    { key = 'raetic',     label = 'Raetic', tip = 'Raetic Scythe +1 + Khonsu.' },
    { key = 'kraken',     label = 'Kraken', tip = 'Kraken Club + Ammurapi Shield: TP stance. Nukes borrow Laevateinn and\nthe club comes back after the cast.', melee = true },
    { key = 'daybreakkc', label = 'DayKC',  tip = 'Daybreak + Kraken Club offhand: TP stance, needs /NIN or /DNC.', melee = true, dw = true },
    { key = 'maxkc',      label = 'MaxKC',  tip = 'Maxentius + Kraken Club offhand: Black Halo spam, needs /NIN or /DNC.\nNukes keep the clubs (no staff swap), so TP is kept.', melee = true, dw = true },
};
local STANCE_OF = {};
for _, s in ipairs(STANCES) do STANCE_OF[s.key] = s; end
local STANCE_ALIAS = {
    laevateinn = 'laev', hvergelmir = 'hverg', khatvanga = 'khat', kaumodaki = 'kaumo', manawall = 'kaumo',
    daybreak = 'daybreakkc', kc = 'kraken',
    maxentius = 'maxkc', max = 'maxkc', halo = 'maxkc', blackhalo = 'maxkc',
};
local DW_SUBS = { NIN = true, DNC = true };

---------------------------------------------------------------------------
-- Settings
---------------------------------------------------------------------------
local defaults = T{
    visible       = true,
    compact       = false,
    mini          = false,
    window_x      = 640,
    window_y      = 260,
    chat_alerts   = true,
    auto_mb       = true,    -- flip the LuAshitacast burst layer for the skillchain window
    mb_window     = 9,       -- seconds a burst window is shown after a skillchain
    nuke_tier     = 6,       -- highest tier offered by Cast and the burst buttons
    burst_ja      = true,    -- offer the -ja as a burst choice when it is ready
    element       = 5,       -- picked crystal (5 = Thunder)
    cc_bonus      = 0,       -- % sleep / bind duration from gear and job points, for the timer estimate
    mw_kaumo      = true,    -- Mana Wall button takes Kaumodaki first
    mw_tp_guard   = 1000,    -- ... unless you have at least this much TP banked
    low_mp        = 25,      -- MP % that lights the MP tools
    kraken_keep   = 80,      -- with Kraken: warn when hit rate falls below this %
    window_swings = 60,
    min_samples   = 20,
    show_modes    = true,
    show_melee    = true,
    show_feed     = true,
    show_abilities = true,
};

local cfg = settings.load(defaults);
cfg.auto_mb = true;   -- burst gear for the window is always automatic (Onzozo: every nuking job)
cfg.lac_saved = cfg.lac_saved or {};   -- the profile modes you set (Occult, Spaekona, Relic MB, DT, Notes), sent again after it loads

settings.register('settings', 'archmage_settings_update', function (s)
    if (s ~= nil) then cfg = s; end
    settings.save();
end);

---------------------------------------------------------------------------
-- State
---------------------------------------------------------------------------
local ui = {
    open     = { cfg.visible },
    show_cfg = false,
    drag     = nil,
    want_pos = nil,
    pos_set  = false,
    arm      = {},     -- two-press guards: key -> clock when armed
    pending  = nil,    -- { at = clock, command = string }: a command waiting on a weapon swap
    error    = nil,    -- draw error text (drawing stops until /blm retry)
};

-- What the LuAshitacast profile is set to, mirrored from the /lac fwd commands
-- that pass through (from these chips or from your own macros and binds).
local lac = { stance = 'auto', mb = false, occult = false, spaekona = false, relicmb = false, dt = false, notify = true, seen = false };

local state = {
    recast    = {},
    scan_at   = 0,
    last_job  = 0,
    main      = nil,
    sub       = nil,
    last_sub  = nil,
    subjob    = nil,

    debuffs   = {},     -- [target id] = { name = mob name, list = { [status id] = { spell, el, at, dur } } }
    last_foe  = 0,      -- last monster one of my spells or weapon skills hit

    bursts    = {},     -- [target id] = { name, sc, elements, at, till }
    mb_auto   = false,  -- burst layer is on because Auto MB turned it on

    feed      = {},     -- newest first: { at, kind, name, detail }
    swings    = {},     -- rolling list of { hand, hit }
    fight     = { target = 0, hits = 0, swings = 0 },
    acc_alerted = false,
    mp_alerted  = false,
    mw_was_up   = false,
};

---------------------------------------------------------------------------
-- Helpers
---------------------------------------------------------------------------
local function msg(text) U.msg(addon.name, text); end
local function warn(text) U.warn(addon.name, text); end
local clean, send = U.clean, U.send;

local function fmt_time(sec)
    if (sec == nil) then return ''; end
    if (sec < 0) then sec = 0; end
    sec = math.floor(sec);
    if (sec >= 3600) then return ('%d:%02d:%02d'):format(math.floor(sec / 3600), math.floor(sec / 60) % 60, sec % 60); end
    return ('%d:%02d'):format(math.floor(sec / 60), sec % 60);
end

local function my_id()
    return AshitaCore:GetMemoryManager():GetParty():GetMemberServerId(0);
end

local function my_index()
    return AshitaCore:GetMemoryManager():GetParty():GetMemberTargetIndex(0);
end

local function is_engaged()
    local idx = my_index();
    if (idx == nil or idx == 0) then return false; end
    return AshitaCore:GetMemoryManager():GetEntity():GetStatus(idx) == 1;
end

-- Buffs (same reader as duelist, shinobi and animator)
local VANA_BASE = 0x3C307D70;
local function buff_seconds(raw)
    if (raw == nil or raw == 0x7FFFFFFF) then return nil; end
    local remain = raw - ((os.time() - VANA_BASE) * 60);
    while (remain < -2147483648) do remain = remain + 0xFFFFFFFF; end
    if (remain < 1) then return nil; end
    return math.ceil(remain / 60);
end

-- [status id] = seconds left, or true when the game gives no timer
local function read_buffs()
    local p = AshitaCore:GetMemoryManager():GetPlayer();
    local ids, timers = p:GetBuffs(), p:GetStatusTimers();
    local out = {};
    for k, id in pairs(ids) do
        if (id ~= nil and id ~= 255 and id ~= -1 and id > 0) then
            out[id] = buff_seconds(timers and timers[k]) or true;
        end
    end
    return out;
end

-- First of the ids that is up: id, seconds (nil when untimed)
local function buff_of(buffs, first, last)
    for id = first, last or first do
        local v = buffs[id];
        if (v ~= nil) then return id, (v ~= true) and v or nil; end
    end
    return nil, nil;
end

local function buff_secs(buffs, id)
    local v = buffs[id];
    if (v == nil) then return nil; end
    return (v ~= true) and v or nil;
end

local name_cache = { item = {}, spell = {}, ability = {}, status = {}, cost = {} };

local function item_name(id)
    if (id == nil or id == 0 or id == 65535) then return nil; end
    local n = name_cache.item[id];
    if (n == nil) then
        local it = AshitaCore:GetResourceManager():GetItemById(id);
        n = (it ~= nil and clean(it.Name[1])) or false;
        name_cache.item[id] = n;
    end
    return n or nil;
end

local function spell_name(id)
    local n = name_cache.spell[id];
    if (n == nil) then
        n = false;
        local ok, sp = pcall(function () return AshitaCore:GetResourceManager():GetSpellById(id); end);
        if (ok and sp ~= nil and sp.Name ~= nil) then
            local s = clean(sp.Name[1]);
            if (s ~= nil and s ~= '') then n = s; end
        end
        name_cache.spell[id] = n;
    end
    return n or ('Spell ' .. tostring(id));
end

local function spell_cost(id)
    local n = name_cache.cost[id];
    if (n == nil) then
        n = false;
        local ok, sp = pcall(function () return AshitaCore:GetResourceManager():GetSpellById(id); end);
        if (ok and sp ~= nil and type(sp.ManaCost) == 'number') then n = sp.ManaCost; end
        name_cache.cost[id] = n;
    end
    return n or nil;
end

-- Job abilities sit at id + 0x200 in the ability table; weapon skills at their own id.
local function ability_name(id)
    local n = name_cache.ability[id];
    if (n == nil) then
        n = false;
        local ok, ab = pcall(function () return AshitaCore:GetResourceManager():GetAbilityById(id); end);
        if (ok and ab ~= nil and ab.Name ~= nil) then
            local s = clean(ab.Name[1]);
            if (s ~= nil and s ~= '') then n = s; end
        end
        name_cache.ability[id] = n;
    end
    return n or ('Ability ' .. tostring(id));
end

local function status_name(id)
    local n = name_cache.status[id];
    if (n == nil) then
        n = false;
        local ok, s = pcall(function () return AshitaCore:GetResourceManager():GetString('buffs.names', id); end);
        if (ok and type(s) == 'string') then
            s = clean(s);
            if (s ~= nil and s ~= '') then n = s; end
        end
        name_cache.status[id] = n;
    end
    return n or ('Status ' .. tostring(id));
end

local function equipped(slot)
    local inv = AshitaCore:GetMemoryManager():GetInventory();
    local e = inv:GetEquippedItem(slot);
    if (e == nil or e.Index == 0) then return nil, 0; end
    local it = inv:GetContainerItem(bit.band(e.Index, 0xFF00) / 0x0100, e.Index % 0x0100);
    if (it == nil or it.Id == 0 or it.Id == 65535) then return nil, 0; end
    return it.Id, it.Count;
end

-- Entity for a server id: index and name, or nil when it is not in range.
local function entity_by_id(id)
    if (id == nil or id == 0) then return nil, nil; end
    local ent = AshitaCore:GetMemoryManager():GetEntity();
    local idx = bit.band(id, 0xFFF);
    if (ent:GetServerId(idx) == id) then return idx, clean(ent:GetName(idx)); end
    return nil, nil;
end

local function is_monster(idx)
    if (idx == nil) then return false; end
    local ent = AshitaCore:GetMemoryManager():GetEntity();
    return bit.band(ent:GetSpawnFlags(idx) or 0, 0x10) ~= 0;
end

-- Current target (the real one while a sub-target cursor is up): { id, index, name, hpp, monster } or nil
local function target_info()
    local tm = AshitaCore:GetMemoryManager():GetTarget();
    local slot = ((tm:GetIsSubTargetActive() or 0) > 0) and 1 or 0;
    local idx = tm:GetTargetIndex(slot);
    if (idx == nil or idx == 0) then return nil; end
    local ent = AshitaCore:GetMemoryManager():GetEntity();
    local id = ent:GetServerId(idx);
    if (id == nil or id == 0) then return nil; end
    return { id = id, index = idx, name = clean(ent:GetName(idx)) or '?', hpp = ent:GetHPPercent(idx) or 0, monster = is_monster(idx) };
end

local function subjob_name()
    local ok, id = pcall(function () return AshitaCore:GetMemoryManager():GetPlayer():GetSubJob(); end);
    if (not ok or id == nil or id == 0) then return nil; end
    local ok2, s = pcall(function () return AshitaCore:GetResourceManager():GetString('jobs.names_abbr', id); end);
    if (ok2 and type(s) == 'string') then return clean(s); end
    return nil;
end

---------------------------------------------------------------------------
-- LuAshitacast bridge
---------------------------------------------------------------------------
local mirror_lac;
-- the modes saved and sent again after the profile loads (its defaults: all off, Notes on)
local SAVED_MODES = { occult = false, spaekona = false, relicmb = false, dt = false, notify = true };

-- Mode commands sent from here are explicit (mb on, occult off), so mirroring
-- them now and again when the command event comes round lands on the same state.
local function lac_send(command)
    send('/lac fwd ' .. command);
    local args = { '/lac', 'fwd' };
    for w in command:gmatch('%S+') do args[#args + 1] = w; end
    mirror_lac(args);
end

local function on_off(arg, current)
    if (arg == 'on') then return true; end
    if (arg == 'off') then return false; end
    return not current;
end

-- Mirrors BLM.lua's HandleCommand so the chips track macros as well as clicks.
mirror_lac = function (args)
    local c = args[3] and args[3]:lower() or '';
    local a = args[4] and args[4]:lower() or nil;
    c = STANCE_ALIAS[c] or c;
    if (STANCE_OF[c] ~= nil) then
        if (not (STANCE_OF[c].dw and not DW_SUBS[state.subjob or ''])) then lac.stance = c; end
    elseif (c == 'weapon' or c == 'weapons' or c == 'stance') then
        local key = a and (STANCE_ALIAS[a] or a) or nil;
        if (key ~= nil and STANCE_OF[key] ~= nil) then
            if (not (STANCE_OF[key].dw and not DW_SUBS[state.subjob or ''])) then lac.stance = key; end
        elseif (key == nil) then
            for i, s in ipairs(STANCES) do
                if (s.key == lac.stance) then
                    local n = i;
                    repeat n = (n % #STANCES) + 1; until not (STANCES[n].dw and not DW_SUBS[state.subjob or '']);
                    local nxt = STANCES[n];
                    lac.stance = nxt.key;
                    break;
                end
            end
        end
    elseif (c == 'mb' or c == 'burst') then
        lac.mb = on_off(a, lac.mb);
        if (not lac.mb) then state.mb_auto = false; end
        lac.seen = true;
    elseif (c == 'bursting') then
        lac.mb = true;
    elseif (c == 'notbursting') then
        lac.mb = false;
        state.mb_auto = false;
    elseif (c == 'occult') then
        lac.occult = on_off(a, lac.occult); lac.seen = true;
    elseif (c == 'spaekona') then
        lac.spaekona = on_off(a, lac.spaekona); lac.seen = true;
    elseif (c == 'relicmb' or c == 'relic') then
        c = 'relicmb';
        lac.relicmb = on_off(a, lac.relicmb); lac.seen = true;
    elseif (c == 'dt') then
        lac.dt = on_off(a, lac.dt); lac.seen = true;
    elseif (c == 'notify') then
        lac.notify = on_off(a, lac.notify);
    end
    if (SAVED_MODES[c] ~= nil and cfg.lac_saved ~= nil and cfg.lac_saved[c] ~= lac[c]) then cfg.lac_saved[c] = lac[c]; settings.save(); end
end

local function reset_lac()
    lac.stance, lac.mb, lac.occult, lac.spaekona, lac.relicmb, lac.dt, lac.notify, lac.seen =
        'auto', false, false, false, false, false, true, false;
    state.mb_auto = false;
    state.lac_due = os.clock() + 4;   -- the profile loads with its defaults: the saved modes again then
end
-- the saved modes that differ from the profile's defaults, sent explicit (on / off)
local function reapply_lac()
    state.lac_due = nil;
    for k, def in pairs(SAVED_MODES) do
        local v = (cfg.lac_saved or {})[k];
        if (v ~= nil and v ~= def) then lac_send(k .. (v and ' on' or ' off')); end
    end
end

---------------------------------------------------------------------------
-- Feed
---------------------------------------------------------------------------
local FEED_MAX = 6;

-- kind: 'cast' | 'magic' | 'burst' | 'resist' | 'ws' | 'ja' | 'sc' | 'stop'
local function feed_push(kind, name, detail)
    local f = state.feed;
    local top = f[1];
    if (top ~= nil and top.kind == 'cast' and top.name == name and kind ~= 'cast') then
        table.remove(f, 1);
    end
    table.insert(f, 1, { at = os.clock(), kind = kind, name = name, detail = detail });
    while (#f > FEED_MAX) do table.remove(f); end
end

---------------------------------------------------------------------------
-- Crowd-control timers
---------------------------------------------------------------------------
local function debuff_set(target, mob, status, spell, el, base)
    local d = state.debuffs[target];
    if (d == nil) then
        d = { name = mob or '?', list = {} };
        state.debuffs[target] = d;
    end
    if (mob ~= nil) then d.name = mob; end
    d.list[status] = { spell = spell, el = el, at = os.clock(), dur = base * (1 + (cfg.cc_bonus or 0) / 100) };
end

local function debuff_clear(target, status)
    local d = state.debuffs[target];
    if (d == nil) then return; end
    if (status == nil) then
        state.debuffs[target] = nil;
        return;
    end
    d.list[status] = nil;
    if (status == 2) then d.list[19] = nil; elseif (status == 19) then d.list[2] = nil; end
    if (next(d.list) == nil) then state.debuffs[target] = nil; end
end

local function debuff_left(e, now)
    if (e.dur == nil or e.dur <= 0) then return nil; end
    return e.dur - (now - e.at);
end

local function debuff_sweep(now)
    for target, d in pairs(state.debuffs) do
        for status, e in pairs(d.list) do
            local left = debuff_left(e, now);
            if (left == nil or left < -45) then d.list[status] = nil; end
        end
        if (next(d.list) == nil) then state.debuffs[target] = nil; end
    end
end

---------------------------------------------------------------------------
-- Hit rate (same method as shinobi and duelist)
---------------------------------------------------------------------------
local function record_swing(hand, hit, target)
    local s = state.swings;
    s[#s + 1] = { hand = hand, hit = hit };
    local cap = math.max(10, cfg.window_swings);
    while (#s > cap) do table.remove(s, 1); end
    if (state.fight.target ~= target) then
        state.fight = { target = target, hits = 0, swings = 0 };
        state.acc_alerted = false;
        state.mp_alerted = false;
    end
    state.fight.swings = state.fight.swings + 1;
    if (hit) then state.fight.hits = state.fight.hits + 1; end
end

local function rates()
    local r = { all = { 0, 0 }, main = { 0, 0 }, off = { 0, 0 } };
    for _, s in ipairs(state.swings) do
        local h = s.hit and 1 or 0;
        r.all[1] = r.all[1] + h; r.all[2] = r.all[2] + 1;
        if (r[s.hand]) then
            r[s.hand][1] = r[s.hand][1] + h; r[s.hand][2] = r[s.hand][2] + 1;
        end
    end
    return r;
end

local function pct(pair)
    if (pair[2] == 0) then return nil; end
    return math.floor(100 * pair[1] / pair[2] + 0.5);
end

local function reset_swings()
    state.swings = {};
    state.acc_alerted = false;
end

---------------------------------------------------------------------------
-- Action packet (0x028)
--   category 1   melee round                    hit-rate samples
--   category 3   weapon skill lands             (packet param = skill id)
--   category 4   spell lands                    (packet param = spell id)
--   category 6   job ability                    (packet param = ability id)
--   category 8   casting begins (24931) or is interrupted (28787); the spell id
--                rides in the first target's action param
-- A skillchain shows up as the "additional effect" message on whatever closed it.
---------------------------------------------------------------------------
local HIT_MSG    = { [1] = true, [67] = true };
local MISS_MSG   = { [15] = true, [63] = true };
local LAND_MSG   = { [236] = true, [237] = true, [268] = true, [271] = true, [266] = true, [270] = true, [277] = true };
local DMG_MSG    = { [2] = true, [252] = true, [264] = true, [265] = true };
local BURST_MSG  = { [252] = true, [265] = true, [268] = true, [271] = true, [274] = true, [275] = true, [379] = true };
local RESIST_MSG = { [85] = 'resisted', [284] = 'resisted', [653] = 'resisted', [654] = 'resisted', [655] = 'resisted', [656] = 'resisted' };
local NOFX_MSG   = { [75] = 'no effect', [283] = 'no effect', [156] = 'no effect', [423] = 'no effect' };
local HEAL_MSG   = { [7] = true, [24] = true, [263] = true, [367] = true };
local DRAIN_MSG  = { [227] = 'HP', [228] = 'MP', [274] = 'HP', [275] = 'MP' };

local parse_action = XA.parse;   -- every target and action, add-effect param and message

local function first_result(act)
    local t = act.targets[1];
    if (t == nil) then return nil, nil; end
    return t, t.actions[1];
end

-- a skillchain on any target of the packet (AoE included) opens that monster's burst window
local function note_skillchain(act)
    local now = os.clock();
    for _, l in ipairs(XC.landed(act)) do
        local idx, name = entity_by_id(l.target);
        if (idx == nil or is_monster(idx)) then
            state.bursts[l.target] = { name = name or '?', sc = l.sc, elements = SC_ELEMENTS[l.sc] or {}, at = now, till = now + (cfg.mb_window or 9) };
            if (act.actor == my_id()) then
                feed_push('sc', l.sc, l.add_param and l.add_param > 0 and tostring(l.add_param) or nil);
            end
        end
    end
end

local function my_spell_landed(act)
    local id = act.param;
    local name = spell_name(id);
    local cc = CC[id];
    local t, a = first_result(act);
    if (a == nil) then
        feed_push('magic', name, nil);
        return;
    end
    local me = my_id();
    local idx, mob = entity_by_id(t.id);
    local foe = idx ~= nil and is_monster(idx);
    if (foe) then state.last_foe = t.id; end

    -- Crowd control bookkeeping, per target (Sleepga and Breakga hit several).
    if (cc ~= nil) then
        for _, tg in ipairs(act.targets) do
            local x = tg.actions[1];
            if (x ~= nil and (LAND_MSG[x.message] or DMG_MSG[x.message])) then
                local _, tname = entity_by_id(tg.id);
                debuff_set(tg.id, tname, cc[3], cc[1], cc[4], cc[2]);
            end
        end
    end

    local m, p = a.message, a.param;
    local who = (t.id ~= me and not foe and mob ~= nil) and (' on ' .. mob) or '';
    local extra = (#act.targets > 1) and (' (+' .. (#act.targets - 1) .. ')') or '';
    if (RESIST_MSG[m]) then
        feed_push('resist', name, RESIST_MSG[m] .. extra);
    elseif (NOFX_MSG[m]) then
        feed_push('resist', name, NOFX_MSG[m] .. extra);
    elseif (BURST_MSG[m]) then
        local what = DRAIN_MSG[m] and (tostring(p) .. ' ' .. DRAIN_MSG[m]) or tostring(p);
        feed_push('burst', name, ((DMG_MSG[m] or DRAIN_MSG[m]) and ('BURST ' .. what) or 'BURST landed') .. extra);
    elseif (DMG_MSG[m]) then
        feed_push('magic', name, tostring(p) .. extra);
    elseif (HEAL_MSG[m]) then
        feed_push('magic', name, '+' .. tostring(p) .. who .. extra);
    elseif (DRAIN_MSG[m]) then
        feed_push('magic', name, tostring(p) .. ' ' .. DRAIN_MSG[m] .. ' drained');
    elseif (LAND_MSG[m]) then
        feed_push('magic', name, 'landed' .. extra);
    else
        feed_push('magic', name, (who ~= '' and who:sub(2) or nil));
    end
end

local function on_action(e)
    local me = my_id();
    if (me == nil or me == 0) then return; end
    local act = parse_action(e);

    -- every resolution, every target (trusts too): the chain your weapon skills could close
    XC.SCX.on_action(act, os.clock(), CHAINS, function (id) local idx = entity_by_id(id); return idx ~= nil and is_monster(idx); end);
    -- Skillchains closed by anyone (party, trusts, you) open a burst window.
    if (act.category == 3 or act.category == 4 or act.category == 11 or act.category == 13 or act.category == 6 or act.category == 14) then
        note_skillchain(act);
    end
    if (act.actor ~= me) then return; end

    if (act.category == 1) then
        for _, t in ipairs(act.targets) do
            for _, a in ipairs(t.actions) do
                -- animation 0 = main hand, 1 = off hand
                local hand = (a.animation == 0 and 'main') or (a.animation == 1 and 'off') or nil;
                if (hand ~= nil) then
                    if (HIT_MSG[a.message]) then
                        record_swing(hand, true, t.id);
                    elseif (MISS_MSG[a.message]) then
                        record_swing(hand, false, t.id);
                    end
                end
            end
        end
    elseif (act.category == 8) then
        local _, a = first_result(act);
        if (a ~= nil) then
            if (act.param == 24931) then
                feed_push('cast', spell_name(a.param), nil);
            elseif (act.param == 28787) then
                feed_push('stop', spell_name(a.param), 'interrupted');
            end
        end
    elseif (act.category == 4) then
        my_spell_landed(act);
    elseif (act.category == 6) then
        feed_push('ja', ability_name(act.param + 0x200), nil);
    elseif (act.category == 3) then
        local t, a = first_result(act);
        local detail = nil;
        if (a ~= nil) then
            local idx = entity_by_id(t.id);
            if (idx ~= nil and is_monster(idx)) then state.last_foe = t.id; end
            if (a.message == 188 or a.message == 31) then detail = 'miss'; elseif (a.param > 0) then detail = tostring(a.param); end
        end
        feed_push('ws', ability_name(act.param), detail);
    end
end

-- Action message packet (0x029): effects wearing off and monsters dying.
local WEAR_MSG  = { [64] = true, [204] = true, [206] = true, [350] = true, [531] = true };
local DEATH_MSG = { [6] = true, [20] = true, [113] = true, [406] = true, [605] = true, [646] = true };

local function on_message(e)
    local target = struct.unpack('I', e.data, 0x08 + 1);
    local param  = struct.unpack('I', e.data, 0x0C + 1);
    local message = struct.unpack('H', e.data, 0x18 + 1) % 32768;
    if (WEAR_MSG[message]) then
        debuff_clear(target, param);
    elseif (DEATH_MSG[message]) then
        debuff_clear(target, nil);
        state.bursts[target] = nil;
        CHAINS[target] = nil;
    end
end

---------------------------------------------------------------------------
-- Scans
---------------------------------------------------------------------------
local function scan(now)
    local rc = AshitaCore:GetMemoryManager():GetRecast();
    local t = {};
    for i = 0, 31 do
        local id, timer = rc:GetAbilityTimerId(i), rc:GetAbilityTimer(i);
        if (timer ~= nil and timer > 0 and (id ~= 0 or i == 0)) then
            t[id] = math.ceil(timer / 60);
        end
    end
    state.recast = t;
    state.main = item_name((equipped(0)));
    state.sub  = item_name((equipped(1)));
    state.subjob = subjob_name();
    if (state.sub ~= state.last_sub) then
        -- New offhand: old samples describe a different setup.
        if (state.last_sub ~= nil) then reset_swings(); end
        state.last_sub = state.sub;
    end
    debuff_sweep(now);
end

local function spell_cd(id)
    local t = AshitaCore:GetMemoryManager():GetRecast():GetSpellTimer(id) or 0;
    if (t <= 0) then return 0; end
    return math.ceil(t / 60);
end

-- learned, and the main job or subjob is high enough for it (xi_util.can_cast)
local function knows_spell(id) return (U.can_cast(id)); end

-- Best nuke for an element: the highest known tier (up to the cap) that is
-- ready, else the highest known tier with its recast. Returns name, recast, id.
local function best_nuke(el, cap)
    local line = LINES[el];
    if (line == nil) then return nil, nil, nil; end
    local fallback, fallback_cd, fallback_id = nil, nil, nil;
    for tier = math.max(1, math.min(6, cap or cfg.nuke_tier or 6)), 1, -1 do
        local id = tier_id(el, tier);
        if (knows_spell(id)) then
            local cd = spell_cd(id);
            if (cd == 0) then return line.name .. TIER[tier], 0, id; end
            if (fallback == nil) then fallback, fallback_cd, fallback_id = line.name .. TIER[tier], cd, id; end
        end
    end
    return fallback, fallback_cd, fallback_id;
end

-- First known, ready spell of a list { {id, name}, ... }; else the first known with its recast.
local function best_of(list)
    local fb, fbcd = nil, nil;
    for _, sp in ipairs(list) do
        if (knows_spell(sp[1])) then
            local cd = spell_cd(sp[1]);
            if (cd == 0) then return sp[2], 0, sp[1]; end
            if (fb == nil) then fb, fbcd = sp, cd; end
        end
    end
    if (fb ~= nil) then return fb[2], fbcd, fb[1]; end
    return list[#list][2], spell_cd(list[#list][1]), list[#list][1];
end

-- The burst window worth showing: the one on your target, else the newest one.
local function active_burst(s)
    local best = nil;
    for id, b in pairs(state.bursts) do
        if (s.now >= b.till) then
            state.bursts[id] = nil;
        else
            b.id = id;
            if (s.target ~= nil and s.target.id == id) then return b; end
            if (best == nil or b.at > best.at) then best = b; end
        end
    end
    return best;
end

-- Auto MB: burst layer on while a window is open on your target (or the last
-- monster you hit), off again when it closes. Only ever touches the gear mode.
local function auto_mb_tick(s)
    local b = s.burst;
    local mine = b ~= nil and ((s.target ~= nil and s.target.id == b.id) or state.last_foe == b.id);
    if (cfg.auto_mb and mine) then
        if (not lac.mb) then
            lac_send('mb on');
            state.mb_auto = true;
        end
    elseif (state.mb_auto) then
        lac_send('mb off');
    end
end

-- Two-press guard for the SP abilities and Convert: first press arms, second confirms.
local function armed(key, now)
    local t = ui.arm[key];
    return t ~= nil and (now - t) < 4.0;
end

local function two_press(key, command)
    if (armed(key, os.clock())) then
        ui.arm[key] = nil;
        send(command);
    else
        ui.arm[key] = os.clock();
    end
end

-- Mana Wall: Kaumodaki first when asked (and no TP worth keeping), then the ability.
local function mana_wall(s)
    local want_kaumo = cfg.mw_kaumo and state.main ~= 'Kaumodaki' and (s.player.tp < (cfg.mw_tp_guard or 1000));
    if (want_kaumo) then
        lac_send('kaumo');
        ui.pending = { at = os.clock() + 1.3, command = '/ja "Mana Wall" <me>' };
    else
        send('/ja "Mana Wall" <me>');
    end
end

---------------------------------------------------------------------------
-- Drawing: title, vitals
---------------------------------------------------------------------------
local function drag_handle(x, y, w, h)
    imgui.SetCursorScreenPos({ x, y });
    imgui.InvisibleButton('##drag', { w, h });
    if (imgui.IsItemActive()) then
        local mx, my = v2(imgui.GetMousePos());
        if (ui.drag == nil) then
            local wx, wy = v2(imgui.GetWindowPos());
            ui.drag = { mx - wx, my - wy };
        end
        ui.want_pos = { mx - ui.drag[1], my - ui.drag[2] };
    else
        ui.drag = nil;
    end
end

-- One-line read of the state that matters most right now: text, colour.
local function headline(s)
    local b = s.buffs;
    if (b[ST.manafont] ~= nil) then
        local v = buff_secs(b, ST.manafont);
        return 'MANAFONT ' .. (v and fmt_time(v) or ''), C.amber;
    elseif (b[ST.subtle] ~= nil) then
        return 'SUBTLE SORCERY', C.amber;
    elseif (s.burst ~= nil) then
        return s.burst.sc:upper() .. ' ' .. ('%.0fs'):format(math.max(0, s.burst.till - s.now)), C.green;
    elseif (b[ST.manawall] ~= nil) then
        local v = buff_secs(b, ST.manawall);
        return 'MANA WALL ' .. (v and fmt_time(v) or ''), C.cyan;
    elseif (s.player.mpp < (cfg.low_mp or 25)) then
        return 'MP low', C.red;
    elseif (s.engaged) then
        return 'Engaged', C.red;
    end
    return 'Ready', C.silver;
end

local function draw_title(dl, x, y, s)
    local fs = imgui.GetFontSize();
    local h = math.max(22, fs + 8);
    local bw = 20;
    local bx = x + W - bw;

    if (skin.chip(dl, '##close', 'x', bx, y, bw, h - 2, { tip = 'Hide (/blm)' })) then ui.open[1] = false; end
    bx = bx - bw - 3;
    if (skin.chip(dl, '##shrink', '-', bx, y, bw, h - 2, { tip = cfg.compact and 'Mini view (/blm mini)' or 'Compact view (/blm compact)' })) then
        if (cfg.compact) then cfg.mini = true; else cfg.compact = true; end
        settings.save();
    end
    bx = bx - bw - 3;
    if (cfg.compact) then
        if (skin.chip(dl, '##grow', '+', bx, y, bw, h - 2, { tip = 'Full view (/blm full)' })) then
            cfg.compact = false;
            settings.save();
        end
        bx = bx - bw - 3;
    end
    local cog = skin.asset('ui_cog');
    if (cog ~= nil) then
        if (skin.icon_button(dl, '##cog', cog, bx, y, h - 2, { lit = ui.show_cfg, tip = 'Settings' })) then ui.show_cfg = not ui.show_cfg; end
    elseif (skin.chip(dl, '##cog', '*', bx, y, bw, h - 2, { active = ui.show_cfg, tip = 'Settings' })) then
        ui.show_cfg = not ui.show_cfg;
    end

    drag_handle(x, y, bx - x - 4, h);

    local emblem = skin.asset('emblem');
    local tx = x;
    if (emblem ~= nil) then
        skin.image(dl, emblem, x, y - 1, h, h);
        tx = x + h + 4;
    end
    local ty = y + math.floor((h - 2 - fs) / 2);
    skin.text(dl, tx, ty, C.silver, 'ARCHMAGE');
    tx = tx + skin.text_w('ARCHMAGE') + 10;
    local text, col = headline(s);
    skin.text(dl, tx, ty, col, text);

    y = y + h;
    local div = skin.asset('divider');
    if (div ~= nil) then
        skin.image(dl, div, x + math.floor((W - 256) / 2), y, 256, 8);
    else
        dl:AddLine({ x, y + 4 }, { x + W, y + 4 }, rgba(196, 190, 240, 160), 1);
    end
    return y + 11;
end

local function draw_vitals(dl, x, y, w, s, slim)
    local fs = imgui.GetFontSize();
    local bh = slim and (fs + 2) or (fs + 4);
    local p = s.player;

    if (not slim) then
        skin.strip(dl, x, y, w, 4, p.hpp / 100, C.hp_a, C.hp_b);
        if (p.hpp > 0 and p.hpp < 40) then
            dl:AddRect({ x - 1, y - 1 }, { x + w + 1, y + 5 }, rgba(255, 80, 70, math.floor(255 * s.pulse)), 2, 0, 1);
        end
        y = y + 6;
    end
    skin.bar(dl, x, y, w, bh, p.mpp / 100, C.mp_a, C.mp_b, ('MP %d%%'):format(p.mpp), ('%d / %d'):format(p.mp, p.mp_max));
    if (p.mpp < (cfg.low_mp or 25)) then
        dl:AddRect({ x - 1, y - 1 }, { x + w + 1, y + bh + 1 }, rgba(255, 90, 70, math.floor(220 * s.pulse)), 3, 0, 1);
    elseif (s.buffs[ST.manafont] ~= nil) then
        dl:AddRect({ x - 1, y - 1 }, { x + w + 1, y + bh + 1 }, rgba(255, 190, 110, math.floor(220 * s.pulse)), 3, 0, 1);
    end
    y = y + bh + 3;

    local ws = p.tp >= 1000;
    if (slim) then
        skin.strip(dl, x, y, w, 4, p.tp / 3000, ws and C.tpws_a or C.tp_a, ws and C.tpws_b or C.tp_b);
        return y + 7;
    end
    -- TP matters on a club stance or for Myrkr; otherwise a strip is enough.
    if (not s.melee and not ws) then
        skin.strip(dl, x, y, w, 4, p.tp / 3000, C.tp_a, C.tp_b);
        return y + 8;
    end
    local right = tostring(p.tp);
    if (ws and state.main == 'Hvergelmir') then right = 'Myrkr ready  ' .. right; end
    skin.bar(dl, x, y, w, bh, p.tp / 3000, ws and C.tpws_a or C.tp_a, ws and C.tpws_b or C.tp_b, 'TP', right, { 1 / 3, 2 / 3 });
    if (ws and s.engaged) then
        dl:AddRect({ x - 1, y - 1 }, { x + w + 1, y + bh + 1 }, rgba(150, 255, 200, math.floor(200 * s.pulse)), 3, 0, 1);
    end
    return y + bh + 7;
end

---------------------------------------------------------------------------
-- Drawing: buff icons
---------------------------------------------------------------------------
local function buff_entries(s)
    local b = s.buffs;
    local list = {};
    -- Laevateinn's aftermath: level 3 is the one the GearSwap notes ask for.
    local am_id, am_secs = buff_of(b, 270, 273);
    list[#list + 1] = { key = 'am', label = am_id and status_name(am_id) or 'Aftermath', icon = am_id or 272, up = am_id ~= nil,
        secs = am_secs, cast = nil, want = state.main == 'Laevateinn' and am_id ~= 272 };
    for _, e in ipairs(SUB_BUFFS[state.subjob or ''] or {}) do
        local up_id, secs = buff_of(b, e[3]);
        if (up_id == nil and e[1] == 'haste') then up_id, secs = buff_of(b, 580); end
        if (up_id == nil and e[1] == 'refresh') then up_id, secs = buff_of(b, 541); end
        if (up_id == nil and e[1] == 'utsusemi') then up_id, secs = buff_of(b, 444, 446); end
        if (up_id == nil and e[1] == 'sublimation') then up_id, secs = buff_of(b, ST.sublimation_done); end
        list[#list + 1] = { key = e[1], label = e[2], icon = up_id or e[3], up = up_id ~= nil, secs = secs, cast = e[4] };
    end
    return list;
end

local function buff_badge(secs)
    if (secs == nil) then return nil; end
    if (secs >= 3600) then return ('%dh'):format(math.floor(secs / 3600)); end
    if (secs >= 100) then return ('%dm'):format(math.floor(secs / 60)); end
    return tostring(secs);
end

local function draw_buffs(dl, x, y, w, s, size, count)
    local list = buff_entries(s);
    count = math.min(count or #list, #list);
    if (count == 0) then return y; end
    local step = math.min(size + 8, (count > 1) and ((w - size) / (count - 1)) or 0);
    for i = 1, count do
        local it = list[i];
        local sx = math.floor(x + (i - 1) * step);
        local low = it.up and it.secs ~= nil and it.secs <= 30;
        local tip;
        if (it.key == 'am') then
            tip = it.up and ('%s%s\nAftermath 3 doubles and triples Laevateinn\'s swings.'):format(it.label, it.secs and (', ' .. fmt_time(it.secs) .. ' left') or '')
                or 'No aftermath. Vidohunir at 3000 TP with Laevateinn gives Aftermath 3.';
        elseif (it.up) then
            tip = ('%s%s\nClick to recast.'):format(it.label, it.secs and (', ' .. fmt_time(it.secs) .. ' left') or '');
        else
            tip = ('%s is down.\nClick: %s'):format(it.label, it.cast);
        end
        if (skin.icon_button(dl, '##buff_' .. it.key, skin.status_icon(it.icon), sx, y, size, {
                socket = true, dim = not it.up, fallback = it.label:sub(1, 3), tip = tip,
                badge = it.up and buff_badge(it.secs) or nil, badge_color = low and C.amber or C.white,
                alert = low and s.pulse or nil })) then
            if (it.cast ~= nil) then send(it.cast); end
        end
    end
    return y + size + 5;
end

---------------------------------------------------------------------------
-- Drawing: element crystals and tiers
---------------------------------------------------------------------------
local function crystal(dl, cx, cy, r, el, lit, glow)
    local col = skin.ELEMENT_COLOR[el];
    if (glow ~= nil and glow > 0) then
        skin.lozenge(dl, cx, cy, r + 4, skin.with_alpha({ 140, 240, 180 }, math.floor(200 * glow)));
    end
    skin.lozenge(dl, cx, cy, r + 2, skin.with_alpha(skin.INK, 255));
    if (lit) then skin.lozenge(dl, cx, cy, r + 1, skin.with_alpha(skin.GILT, 255)); end
    skin.lozenge(dl, cx, cy, r, skin.with_alpha(col, lit and 255 or 150));
    -- facet: lighter upper-left half
    local hi = { math.min(255, col[1] + 70), math.min(255, col[2] + 70), math.min(255, col[3] + 70) };
    dl:AddTriangleFilled({ cx - r, cy }, { cx, cy - r }, { cx, cy }, skin.with_alpha(hi, lit and 230 or 110));
    skin.lozenge(dl, cx - math.floor(r / 3), cy - math.floor(r / 3), math.max(1, math.floor(r / 5)), rgba(255, 255, 255, lit and 220 or 90));
end

-- Burstable elements in the current window: [el] = true
local function burst_set(s)
    local out = {};
    if (s.burst ~= nil) then for _, e in ipairs(s.burst.elements) do out[e] = true; end end
    return out;
end

local function draw_crystals(dl, x, y, w, s, r, labels)
    local fs = imgui.GetFontSize();
    local cell = w / 6;
    local bset = burst_set(s);
    local h = r * 2 + 6;
    for el = 1, 6 do
        local cx = math.floor(x + (el - 1) * cell + cell / 2);
        local cy = y + r + 3;
        imgui.SetCursorScreenPos({ math.floor(x + (el - 1) * cell), y });
        local clicked = imgui.InvisibleButton('##el' .. el, { math.floor(cell), h + (labels and fs or 0) });
        local hovered = imgui.IsItemHovered();
        local sel = (cfg.element == el);
        crystal(dl, cx, cy, hovered and r + 1 or r, el, sel or hovered, bset[el] and s.pulse or nil);
        if (labels) then
            skin.text_center(dl, math.floor(x + (el - 1) * cell), y + h, math.floor(cell), sel and C.white or C.faint, EL[el]);
        end
        if (hovered) then
            local name = best_nuke(el);
            imgui.SetTooltip(('%s%s\nClick to pick; then Cast or a tier below.'):format(EL[el], name and (': best is ' .. name) or ''));
        end
        if (clicked) then cfg.element = el; settings.save(); end
    end
    return y + h + (labels and (fs + 4) or 2);
end

local function draw_tiers(dl, x, y, w, s)
    local fs = imgui.GetFontSize();
    local el = cfg.element or 5;
    local line = LINES[el];
    local items = {};
    for tier = 1, 6 do
        local id = tier_id(el, tier);
        items[#items + 1] = { id = id, label = TIER_LABEL[tier], name = line.name .. TIER[tier] };
    end
    items[#items + 1] = { id = line.ja[1], label = 'ja', name = line.ja[2] };
    items[#items + 1] = { id = line.am[1], label = 'AM', name = line.am[2] };

    local gap = 3;
    local cw = math.floor((w - gap * (#items - 1)) / #items);
    local ch = fs + 9;
    for i, it in ipairs(items) do
        local known = knows_spell(it.id);
        local cd = known and spell_cd(it.id) or 0;
        local cost = spell_cost(it.id);
        local label = (cd > 0) and skin.fmt_cd(cd) or it.label;
        local afford = cost == nil or cost <= s.player.mp or s.buffs[ST.manafont] ~= nil;
        local tip = ('%s%s%s\nClick: /ma "%s" <t>'):format(it.name, cost and ('  (%d MP)'):format(cost) or '',
            (not known) and '\nNot learned.' or (cd > 0 and ('\nRecast ' .. fmt_time(cd)) or ''), it.name);
        if (skin.chip(dl, '##tier' .. i, label, x + (i - 1) * (cw + gap), y, cw, ch, {
                active = known and cd == 0 and afford, dim = not known, tone = (i >= 7) and 'violet' or 'gold', tip = tip })) then
            send(('/ma "%s" <t>'):format(it.name));
        end
    end
    y = y + ch + 4;

    -- Cast: the best ready tier, with how many of it the current MP buys.
    local name, cd, id = best_nuke(el);
    if (name ~= nil) then
        local cost = id and spell_cost(id) or nil;
        local casts = (cost and cost > 0) and math.floor(s.player.mp / cost) or nil;
        local label = ('Cast %s'):format(name);
        if (cd and cd > 0) then label = label .. '  ' .. fmt_time(cd); end
        local right = cost and (('%d MP'):format(cost) .. (casts and ('  x%d'):format(casts) or '')) or nil;
        if (s.buffs[ST.manafont] ~= nil) then right = 'Manafont: free'; end
        local bw = w;
        if (skin.chip(dl, '##castbest', '', x, y, bw, ch, { active = cd == 0, tone = 'gold',
                tip = ('/ma "%s" <t>\nHighest ready tier of %s (cap %s in settings).'):format(name, EL[el], TIER_LABEL[cfg.nuke_tier or 6]) })) then
            send(('/ma "%s" <t>'):format(name));
        end
        local tcol = (cd == 0) and { 44, 14, 6 } or C.dim;
        dl:AddText({ x + 10, y + math.floor((ch - fs) / 2) }, skin.with_alpha(tcol, 255), label);
        if (right ~= nil) then
            local rcol = (casts ~= nil and casts < 2 and s.buffs[ST.manafont] == nil) and { 150, 20, 20 } or tcol;
            dl:AddText({ x + bw - 10 - skin.text_w(right), y + math.floor((ch - fs) / 2) }, skin.with_alpha(rcol, 255), right);
        end
        y = y + ch + 4;
    end
    return y;
end

local function draw_elements(dl, x, y, s)
    local _, hh = skin.header(dl, '##h_el', 'ELEMENTS', x, y, W - 110, nil, C.silver);
    local t = s.target;
    local label = (t ~= nil and t.monster) and ('%s  %d%%'):format(skin.fit(t.name, 100), t.hpp) or 'no target';
    skin.text_right(dl, x + W, y + 2, (t ~= nil and t.monster) and C.white or C.faint, label);
    y = y + hh + 2;
    y = draw_crystals(dl, x, y, W, s, 11, not cfg.compact);
    y = draw_tiers(dl, x, y, W, s);
    return y + 2;
end

---------------------------------------------------------------------------
-- Drawing: magic burst banner
---------------------------------------------------------------------------
local function burst_nukes(b)
    local out = {};
    for _, el in ipairs(NUKE_ORDER) do
        for _, e in ipairs(b.elements) do
            if (e == el) then
                local name, cd = best_nuke(el);
                if (name ~= nil) then out[#out + 1] = { el = el, name = name, cd = cd or 0 }; end
                if (cfg.burst_ja) then
                    local ja = LINES[el].ja;
                    if (knows_spell(ja[1]) and spell_cd(ja[1]) == 0) then out[#out + 1] = { el = el, name = ja[2], cd = 0, ja = true }; end
                end
            end
        end
    end
    -- ready ones first, keeping the element order
    table.sort(out, function (a, b)
        if ((a.cd == 0) ~= (b.cd == 0)) then return a.cd == 0; end
        return false;
    end);
    return out;
end

local function short_nuke(name)
    return (name:gsub('Blizzard', 'Bliz'):gsub('Thunder', 'Thun'));
end

local function draw_burst(dl, x, y, w, s, mini)
    local b = s.burst;
    if (b == nil) then return y; end
    local fs = imgui.GetFontSize();
    local left = math.max(0, b.till - s.now);
    local frac = left / math.max(1, cfg.mb_window or 9);
    local elsewhere = s.target ~= nil and s.target.id ~= b.id;
    local h = fs + 8;

    dl:AddRectFilled({ x, y }, { x + w, y + h }, skin.with_alpha(skin.INK, 255), 4);
    local fw = math.floor((w - 4) * frac);
    if (fw > 0) then skin.gradient(dl, x + 2, y + 2, fw, h - 4, { 70, 176, 128 }, { 24, 100, 76 }); end
    dl:AddRect({ x, y }, { x + w, y + h }, rgba(230, 226, 255, math.floor(150 + 105 * s.pulse)), 4, 0, 1.5);
    local tx = x + 8;
    skin.text(dl, tx, y + 4, C.white, b.sc:upper());
    tx = tx + skin.text_w(b.sc:upper()) + 8;
    for _, el in ipairs(b.elements) do
        skin.lozenge(dl, tx + 4, y + math.floor(h / 2), 5, skin.with_alpha(skin.INK, 255));
        skin.lozenge(dl, tx + 4, y + math.floor(h / 2), 4, skin.with_alpha(skin.ELEMENT_COLOR[el], 255));
        tx = tx + 12;
    end
    local right = ('%.1fs'):format(left);
    if (elsewhere and not mini) then right = skin.fit(b.name, 110) .. '  ' .. right; end
    skin.text_right(dl, x + w - 8, y + 4, C.white, right);
    imgui.SetCursorScreenPos({ x, y });
    imgui.InvisibleButton('##burst_tip', { w, h });
    if (imgui.IsItemHovered()) then
        local names = {};
        for _, el in ipairs(b.elements) do names[#names + 1] = EL[el]; end
        imgui.SetTooltip(('%s on %s\nBursts: %s\nBurst gear is %s.'):format(b.sc, b.name, table.concat(names, ', '), lac.mb and 'ON' or 'off'));
    end
    y = y + h + 3;

    local nukes = burst_nukes(b);
    local n = math.min(#nukes, mini and 3 or 4);
    if (n > 0) then
        local gap = 4;
        local cw = math.floor((w - gap * (n - 1)) / n);
        local ch = fs + 9;
        for i = 1, n do
            local nk = nukes[i];
            local label = mini and short_nuke(nk.name) or nk.name;
            if (nk.cd > 0) then label = label .. ' ' .. nk.cd; end
            if (skin.chip(dl, '##nuke' .. i, skin.fit(label, cw - 6), x + (i - 1) * (cw + gap), y, cw, ch, {
                    active = nk.cd == 0, tone = nk.ja and 'violet' or ((i == 1) and 'gold' or 'blue'),
                    tip = ('%s burst: /ma "%s" <t>'):format(EL[nk.el], nk.name) })) then
                send(('/ma "%s" <t>'):format(nk.name));
            end
        end
        y = y + ch + 3;
    elseif (not mini) then
        skin.text(dl, x + 4, y, C.faint, 'Light and Dark only: try Impact or Death.');
        y = y + fs + 4;
    end
    return y + 3;
end

---------------------------------------------------------------------------
-- Drawing: utility spells
---------------------------------------------------------------------------
local ASPIR = { { 881, 'Aspir III' }, { 248, 'Aspir II' }, { 247, 'Aspir' } };
local DRAIN = { { 880, 'Drain III' }, { 246, 'Drain II' }, { 245, 'Drain' } };

local function utility_items(s)
    local low = s.player.mpp < (cfg.low_mp or 25);
    local aspir, aspir_cd = best_of(ASPIR);
    local drain, drain_cd = best_of(DRAIN);
    local items = {
        { name = 'Stun', label = 'Stun', cd = spell_cd(252), tone = 'violet', tip = 'Stun: interrupts a monster\'s TP move or spell.' },
        { name = 'Impact', label = 'Impact', cd = spell_cd(503), tone = 'violet', tip = 'Impact: Twilight Cloak goes on by itself (BLM.lua precast).' },
        { name = 'Death', label = 'Death', cd = spell_cd(367), tone = 'violet', tip = 'Death: damage from your current MP.' },
        { name = aspir, label = 'Aspir', cd = aspir_cd or 0, tone = 'blue', alert = low,
          tip = aspir .. ': MP back (Arch. Sabots +4 absorption).' },
        { name = drain, label = 'Drain', cd = drain_cd or 0, tone = 'red', tip = drain .. ': HP back.' },
        { name = 'Sleepga II', label = 'Slpga', cd = spell_cd(274), tone = 'blue', tip = 'Sleepga II: area sleep (timers below).' },
        { name = 'Breakga', label = 'Brkga', cd = spell_cd(365), tone = 'blue', tip = 'Breakga: area petrify.' },
    };
    if (state.main == 'Hvergelmir') then
        items[#items + 1] = { ws = 'Myrkr', label = 'Myrkr', cd = 0, tone = 'gold', ready = s.player.tp >= 1000, alert = low and s.player.tp >= 1000,
            tip = 'Myrkr: MP back from TP (Hvergelmir). Needs 1000 TP.' };
    else
        items[#items + 1] = { name = 'Comet', label = 'Comet', cd = spell_cd(219), tone = 'violet', tip = 'Comet: dark nuke, cost and damage climb on repeat.' };
    end
    return items;
end

local function draw_utility(dl, x, y, w, s)
    local fs = imgui.GetFontSize();
    local items = utility_items(s);
    local gap = 3;
    local cw = math.floor((w - gap * (#items - 1)) / #items);
    local ch = fs + 9;
    for i, it in ipairs(items) do
        local ready = it.ready;
        if (ready == nil) then ready = (it.cd or 0) == 0; end
        local label = ((it.cd or 0) > 0) and skin.fmt_cd(it.cd) or it.label;
        local cx = x + (i - 1) * (cw + gap);
        local cmd = it.ws and ('/ws "%s" <me>'):format(it.ws) or ('/ma "%s" <t>'):format(it.name);
        if (skin.chip(dl, '##util' .. i, skin.fit(label, cw - 4), cx, y, cw, ch, { active = ready, tone = it.tone, tip = it.tip .. '\n' .. cmd })) then
            send(cmd);
        end
        if (it.alert and ready) then
            dl:AddRect({ cx - 1, y - 1 }, { cx + cw + 1, y + ch + 1 }, rgba(255, 90, 70, math.floor(255 * s.pulse)), 5, 0, 1.5);
        end
    end
    return y + ch + 5;
end

---------------------------------------------------------------------------
-- Drawing: crowd control
---------------------------------------------------------------------------
local function draw_cc(dl, x, y, w, s, max)
    local fs = imgui.GetFontSize();
    local rows = {};
    for id, od in pairs(state.debuffs) do
        for status, e in pairs(od.list) do
            local left = debuff_left(e, s.now);
            rows[#rows + 1] = { spell = e.spell, mob = od.name, left = left, sort = left or 9999, mine = s.target ~= nil and s.target.id == id };
        end
    end
    if (#rows == 0) then return y; end
    table.sort(rows, function (a, b) return a.sort < b.sort; end);
    for i = 1, math.min(max or 4, #rows) do
        local r = rows[i];
        local soon = r.left ~= nil and r.left <= 12;
        local col = soon and C.red or (r.mine and C.green or C.cyan);
        skin.lozenge(dl, x + 5, y + math.floor(fs / 2) + 1, 3, skin.with_alpha(col, soon and math.floor(140 + 115 * s.pulse) or 255));
        skin.text(dl, x + 13, y, col, skin.fit(('%s  %s'):format(r.spell, r.mob), w - 70));
        skin.text_right(dl, x + w, y, soon and C.red or C.white, r.left == nil and 'on' or (r.left <= 0 and 'waking?' or fmt_time(r.left)));
        y = y + fs + 3;
    end
    return y + 3;
end

---------------------------------------------------------------------------
-- Drawing: feed
---------------------------------------------------------------------------
local FEED_STYLE = {
    cast   = { 'cyan',  'Casting ' },
    magic  = { 'white', '' },
    burst  = { 'gold',  '' },
    resist = { 'dim',   '' },
    ws     = { 'gold',  '' },
    ja     = { 'amber', '' },
    sc     = { 'green', 'Skillchain: ' },
    stop   = { 'faint', '' },
};

local function feed_line(dl, x, y, w, it, now)
    local st = FEED_STYLE[it.kind] or FEED_STYLE.magic;
    local age = now - it.at;
    local alpha = 255;
    if (age > 12) then alpha = math.max(90, math.floor(255 - (age - 12) * 14)); end
    if (it.kind == 'cast' and age < 8) then alpha = math.floor(190 + 65 * math.sin(now * 9)); end
    local col = C[st[1]];
    skin.lozenge(dl, x + 4, y + math.floor(imgui.GetFontSize() / 2) + 1, 3, skin.with_alpha(col, alpha));
    local detail = it.detail;
    local room = w - 12 - (detail and (skin.text_w(detail) + 10) or 0);
    skin.text(dl, x + 12, y, col, skin.fit(st[2] .. it.name, room), alpha);
    if (detail ~= nil) then
        local dcol = C.white;
        if (it.kind == 'resist' or it.kind == 'stop') then dcol = C.red; elseif (it.kind == 'burst') then dcol = C.gold; end
        skin.text_right(dl, x + w, y, dcol, detail, alpha);
    end
end

local function draw_feed(dl, x, y, s)
    local fs = imgui.GetFontSize();
    local clicked, hh = skin.header(dl, '##h_feed', 'ACTIONS', x, y, W, cfg.show_feed, C.silver);
    if (clicked) then cfg.show_feed = not cfg.show_feed; settings.save(); end
    y = y + hh + 3;
    if (not cfg.show_feed) then return y; end
    for i = 1, 4 do
        local it = state.feed[i];
        if (it ~= nil) then
            feed_line(dl, x, y, W, it, s.now);
        elseif (i == 1) then
            skin.text(dl, x + 12, y, C.faint, 'Your spells, abilities and weapon skills show here.');
        end
        y = y + fs + 3;
    end
    return y + 4;
end

---------------------------------------------------------------------------
-- Drawing: abilities
---------------------------------------------------------------------------
local function ability_items(s)
    local rc, b = s.recast, s.buffs;
    local low = s.player.mpp < (cfg.low_mp or 25);
    local mf_armed, ss_armed, cv_armed = armed('manafont', s.now), armed('subtle', s.now), armed('convert', s.now);
    local kaumo_note = (cfg.mw_kaumo and state.main ~= 'Kaumodaki')
        and ((s.player.tp < (cfg.mw_tp_guard or 1000)) and '\nTakes Kaumodaki first ("Mana Wall"+25%), then fires.' or '\nKaumodaki skipped: you have TP banked.')
        or '';
    local items = {
        { id = '##a_mf', label = mf_armed and 'Sure?' or 'Font', icon = ST.manafont, cd = rc[RC.manafont], lit = b[ST.manafont] ~= nil, fallback = 'MF',
          label_color = mf_armed and C.amber or nil, alert = (mf_armed or (low and (rc[RC.manafont] or 0) == 0)) and s.pulse or nil,
          tip = mf_armed and 'Press again to use Manafont.' or 'Manafont: no MP cost for 60s (+30s with Arch. Coat +3). Press twice.',
          fn = function () two_press('manafont', '/ja "Manafont" <me>'); end },
        { id = '##a_mw', label = 'Wall', icon = ST.manawall, cd = rc[RC.manawall], lit = b[ST.manawall] ~= nil, fallback = 'MW',
          alert = (s.player.hpp > 0 and s.player.hpp < 50 and b[ST.manawall] == nil and (rc[RC.manawall] or 0) == 0) and s.pulse or nil,
          tip = 'Mana Wall: damage taken comes out of MP. Wicce Sabots +3 stay on while it lasts.' .. kaumo_note,
          fn = function () mana_wall(s); end },
        { id = '##a_es', label = 'Seal', icon = ST.seal, cd = rc[RC.seal], lit = b[ST.seal] ~= nil, fallback = 'ES',
          tip = 'Elemental Seal: the next spell\'s accuracy is raised.', fn = function () send('/ja "Elemental Seal" <me>'); end },
        { id = '##a_mwl', label = 'Well', icon = ST.manawell, cd = rc[RC.manawell], lit = b[ST.manawell] ~= nil, fallback = 'Mwl',
          tip = 'Manawell: the next spell costs no MP.', fn = function () send('/ja "Manawell" <me>'); end },
        { id = '##a_cas', label = 'Casc.', icon = ST.cascade, cd = rc[RC.cascade], lit = b[ST.cascade] ~= nil, fallback = 'Cas',
          tip = 'Cascade: TP adds to the next nuke\'s damage.', fn = function () send('/ja "Cascade" <me>'); end },
        { id = '##a_ed', label = 'Douse', icon = nil, cd = rc[RC.douse], fallback = 'ED',
          tip = 'Enmity Douse: wipe the target\'s enmity for you.', fn = function () send('/ja "Enmity Douse" <t>'); end },
        { id = '##a_ss', label = ss_armed and 'Sure?' or 'Subtle', icon = ST.subtle, cd = rc[RC.subtle], lit = b[ST.subtle] ~= nil, fallback = 'SS',
          label_color = ss_armed and C.amber or nil, alert = ss_armed and s.pulse or nil,
          tip = ss_armed and 'Press again to use Subtle Sorcery.' or 'Subtle Sorcery: no enmity, more magic accuracy. Press twice.',
          fn = function () two_press('subtle', '/ja "Subtle Sorcery" <me>'); end },
    };
    if (state.subjob == 'RDM') then
        items[#items + 1] = { id = '##a_cv', label = cv_armed and 'Sure?' or 'Conv.', icon = nil, cd = rc[RC.convert], fallback = 'Cnv',
            label_color = cv_armed and C.amber or nil, alert = (cv_armed or (low and (rc[RC.convert] or 0) == 0)) and s.pulse or nil,
            tip = cv_armed and 'Press again to Convert (swaps HP and MP).' or 'Convert (press twice: arm, then confirm).',
            fn = function () two_press('convert', '/ja "Convert" <me>'); end };
    end
    local AB = { ['##a_mf'] = 'Manafont', ['##a_mw'] = 'Mana Wall', ['##a_es'] = 'Elemental Seal', ['##a_mwl'] = 'Manawell',
        ['##a_cas'] = 'Cascade', ['##a_ed'] = 'Enmity Douse', ['##a_ss'] = 'Subtle Sorcery', ['##a_cv'] = 'Convert' };
    for _, it in ipairs(items) do it.pic = KB.icon_ja and KB.icon_ja(AB[it.id]) or nil; end   -- (icons) each ability's picture
    return items;
end

local function draw_abilities(dl, x, y, w, s, size, labels)
    local fs = imgui.GetFontSize();
    local items = ability_items(s);
    local cell = w / #items;
    size = math.min(size, math.floor(cell) - 4);
    for i, it in ipairs(items) do
        local cx = math.floor(x + (i - 1) * cell + (cell - size) / 2);
        it.socket = true;
        if (skin.icon_button(dl, it.id, it.icon and skin.status_icon(it.icon) or nil, cx, y, size, it)) then it.fn(); end
        if (labels) then
            skin.text_center(dl, math.floor(x + (i - 1) * cell), y + size + 2, math.floor(cell), it.label_color or C.dim, skin.fit(it.label, math.floor(cell)));
        end
    end
    return y + size + (labels and (fs + 7) or 5);
end

---------------------------------------------------------------------------
-- Drawing: gear modes and the melee advisor
---------------------------------------------------------------------------
local function chip_row(dl, x, y, label, items)
    local fs = imgui.GetFontSize();
    local lw, gap = 52, 4;
    local ch = fs + 9;
    skin.text(dl, x, y + 4, C.dim, label);
    local total = W - lw;
    local cw = math.floor((total - gap * (#items - 1)) / #items);
    for i, it in ipairs(items) do
        if (skin.chip(dl, it.id, skin.fit(it.label, cw - 4), x + lw + (i - 1) * (cw + gap), y, cw, ch, it)) then it.fn(); end
    end
    return y + ch + 4;
end

local function stance_chip(st)
    local blocked = st.dw and not DW_SUBS[state.subjob or ''];
    return { id = '##st_' .. st.key, label = st.label, active = lac.stance == st.key, dim = blocked,
        tone = st.melee and 'red' or (st.key == 'auto' and 'violet' or 'gold'),
        tip = st.tip .. (blocked and '\nNeeds /NIN or /DNC.' or '') .. '\n/lac fwd ' .. st.key,
        fn = function () if (not blocked) then lac_send(st.key); end end };
end

local function draw_modes(dl, x, y, s)
    local clicked, hh = skin.header(dl, '##h_modes', 'GEAR MODES', x, y, W, cfg.show_modes, C.silver);
    if (clicked) then cfg.show_modes = not cfg.show_modes; settings.save(); end
    y = y + hh + 3;
    if (not cfg.show_modes) then return y; end

    local row1, row2 = {}, {};
    for i, st in ipairs(STANCES) do
        if (i <= 5) then row1[#row1 + 1] = stance_chip(st); else row2[#row2 + 1] = stance_chip(st); end
    end
    y = chip_row(dl, x, y, 'Staff', row1);
    y = chip_row(dl, x, y, '', row2);

    y = chip_row(dl, x, y, 'Nuke', {
        { id = '##m_mb', label = 'Auto burst', active = lac.mb, tone = 'green',
          tip = 'Magic Burst layer (Ea Hat, Agwu\'s Gages, Src. Stole, Mujin Band): on by itself while a\nskillchain window is open on your target, off again after. Nothing to press.',
          fn = function () end },
        { id = '##m_occ', label = 'Occult', active = lac.occult, tone = 'blue',
          tip = 'Occult Acumen layer: TP per nuke. Never touches weapons.\nIn Auto every cast still swaps staves and zeroes TP: pick a stance.',
          fn = function () lac_send('occult ' .. (lac.occult and 'off' or 'on')); end },
        { id = '##m_spae', label = 'Spaekona', active = lac.spaekona, tone = 'blue',
          tip = 'Spae. Coat +4 over every nuke, bursts included: 2% of damage back as MP.',
          fn = function () lac_send('spaekona ' .. (lac.spaekona and 'off' or 'on')); end },
    });

    y = chip_row(dl, x, y, 'Other', {
        { id = '##m_relic', label = 'Relic MB', active = lac.relicmb, tone = 'gold',
          tip = '5/5 Archmage\'s for bursts. No set bonus and MBI 30 vs 40: measures worse. Off by default.',
          fn = function () lac_send('relicmb ' .. (lac.relicmb and 'off' or 'on')); end },
        { id = '##m_dt', label = 'DT', active = lac.dt, tone = 'red',
          tip = 'Nyame damage-taken set over idle and engaged.',
          fn = function () lac_send('dt ' .. (lac.dt and 'off' or 'on')); end },
        { id = '##m_mwk', label = 'MW Kaumo', active = cfg.mw_kaumo, tone = 'gold',
          tip = 'The Mana Wall button takes Kaumodaki first (skipped with TP banked).',
          fn = function () cfg.mw_kaumo = not cfg.mw_kaumo; settings.save(); end },
        { id = '##m_note', label = 'Notes', active = lac.notify, tone = 'gold',
          tip = 'Print which layers each cast used in chat.',
          fn = function () lac_send('notify ' .. (lac.notify and 'off' or 'on')); end },
    });
    if (not lac.seen) then
        skin.text(dl, x, y, C.faint, 'Modes show the profile defaults until one is pressed.');
        y = y + imgui.GetFontSize() + 4;
    end
    return y + 2;
end

-- Kraken advice: text, colour, and whether it is a warning worth a chat line.
local function melee_advice(r)
    local all = pct(r.all);
    local kraken = (state.sub == 'Kraken Club' or state.main == 'Kraken Club');
    if (r.all[2] < cfg.min_samples) then
        return ('Gathering swings (%d/%d)'):format(r.all[2], cfg.min_samples), C.faint, false;
    elseif (kraken) then
        if (all >= cfg.kraken_keep) then return 'Kraken Club: keep swinging', C.green, false; end
        return ('Accuracy low (%d%%): the Kraken set is already maxed'):format(all), C.red, true;
    end
    return ('Hitting %d%%'):format(all), (all >= cfg.kraken_keep) and C.green or C.amber, false;
end

local function draw_melee(dl, x, y, s)
    local fs = imgui.GetFontSize();
    local clicked, hh = skin.header(dl, '##h_melee', 'MELEE', x, y, W, cfg.show_melee, C.silver);
    if (clicked) then cfg.show_melee = not cfg.show_melee; settings.save(); end
    y = y + hh + 3;
    if (not cfg.show_melee) then return y; end

    local r = rates();
    local all, m, o = pct(r.all), pct(r.main), pct(r.off);
    local bh = fs + 4;
    local top, bot = C.tpws_a, C.tpws_b;
    if (all ~= nil and all < cfg.kraken_keep) then top, bot = C.hp_a, C.hp_b; end
    skin.bar(dl, x, y, W, bh, (all or 0) / 100, top, bot,
        all and ('Hit rate %d%%'):format(all) or 'Hit rate',
        all and ('main %s  off %s'):format(m and (m .. '%') or '-', o and (o .. '%') or '-') or 'no swings yet',
        { cfg.kraken_keep / 100 });
    y = y + bh + 4;

    local text, col = melee_advice(r);
    skin.text(dl, x, y, col, text);
    local weapons = ('%s / %s'):format(state.main or '-', state.sub or '-');
    local room = W - skin.text_w(text) - 12;
    if (room > 60) then skin.text_right(dl, x + W, y, C.faint, skin.fit(weapons, room)); end
    return y + fs + 6;
end

---------------------------------------------------------------------------
-- Settings (plain ImGui widgets)
---------------------------------------------------------------------------
local function slider(label, key, lo, hi)
    local v = { cfg[key] };
    if (imgui.SliderInt(label, v, lo, hi)) then
        cfg[key] = v[1];
        settings.save();
    end
end

local function draw_settings()
    local head = { 0.85, 0.82, 1.0, 1.0 };
    imgui.Separator();
    imgui.TextColored(head, 'Settings');
    imgui.PushItemWidth(150);
    slider('Highest nuke tier offered', 'nuke_tier', 1, 6);
    slider('Burst window seconds', 'mb_window', 5, 12);
    slider('Low MP warning %', 'low_mp', 5, 60);
    slider('Mana Wall: keep weapon at TP', 'mw_tp_guard', 100, 3000);
    slider('Sleep / bind duration bonus %', 'cc_bonus', 0, 100);
    slider('Kraken: warn below %', 'kraken_keep', 50, 99);
    slider('Rolling swings', 'window_swings', 20, 200);
    slider('Min swings before advice', 'min_samples', 5, 60);
    imgui.PopItemWidth();

    local ca = { cfg.chat_alerts };
    if (imgui.Checkbox('Chat alerts (MP low, Mana Wall worn off, Kraken accuracy)', ca)) then cfg.chat_alerts = ca[1]; settings.save(); end
    local am = { cfg.auto_mb };
    if (imgui.Checkbox('Auto MB: burst gear on during skillchain windows', am)) then cfg.auto_mb = am[1]; settings.save(); end
    local bj = { cfg.burst_ja };
    if (imgui.Checkbox('Offer the -ja spell on bursts', bj)) then cfg.burst_ja = bj[1]; settings.save(); end
    local mk = { cfg.mw_kaumo };
    if (imgui.Checkbox('Mana Wall button takes Kaumodaki first', mk)) then cfg.mw_kaumo = mk[1]; settings.save(); end

    if (imgui.Button('Reset timers and counters')) then
        state.debuffs, state.bursts, state.feed = {}, {}, {};
        state.fight = { target = 0, hits = 0, swings = 0 };
        reset_swings();
    end
end

---------------------------------------------------------------------------
-- Mini view
---------------------------------------------------------------------------
local function draw_mini(dl, x, y, s)
    local fs = imgui.GetFontSize();
    local hh = fs + 4;
    if (skin.chip(dl, '##mini_grow', '+', x + WM - 18, y - 1, 18, hh, { tip = 'Full view (/blm full)' })) then
        cfg.mini, cfg.compact = false, false;
        settings.save();
    end
    drag_handle(x, y, WM - 22, hh);
    skin.text(dl, x, y, C.silver, 'ARCHMAGE');
    local text, col = headline(s);
    skin.text_right(dl, x + WM - 24, y, col, text);
    y = y + hh + 2;

    y = draw_vitals(dl, x, y, WM, s, true);
    y = draw_burst(dl, x, y, WM, s, true);

    -- crystals on the left, the Cast button on the right
    local cw = 6 * 18;
    y = draw_crystals(dl, x, y, cw, s, 7, false) - 2 - 20;
    local name, cd = best_nuke(cfg.element or 5);
    if (name ~= nil) then
        local label = short_nuke(name) .. ((cd and cd > 0) and (' ' .. cd) or '');
        if (skin.chip(dl, '##mini_cast', skin.fit(label, WM - cw - 12), x + cw + 6, y, WM - cw - 6, fs + 6,
                { active = cd == 0, tone = 'gold', tip = ('/ma "%s" <t>'):format(name) })) then
            send(('/ma "%s" <t>'):format(name));
        end
    end
    y = y + 22;
    y = draw_cc(dl, x, y, WM, s, 3);
    y = draw_abilities(dl, x, y, WM, s, 26, false);

    local latest = state.feed[1];
    if (latest ~= nil and s.now - latest.at < 10) then
        feed_line(dl, x, y + 1, WM, latest, s.now);
        y = y + fs + 4;
    end
    return y;
end

---------------------------------------------------------------------------
-- Frame
---------------------------------------------------------------------------
local function draw_window(s)
    local dl = imgui.GetWindowDrawList();
    local wx, wy = v2(imgui.GetWindowPos());
    local ww, wh = v2(imgui.GetWindowSize());

    local pulse, glow = nil, nil;
    if (s.buffs[ST.manafont] ~= nil) then
        pulse = 0.55 + 0.45 * math.sin(s.now * 5);
    elseif (s.burst ~= nil) then
        pulse, glow = 0.45 + 0.4 * math.sin(s.now * 7), { 140, 240, 180 };
    elseif (s.buffs[ST.manawall] ~= nil) then
        pulse, glow = 0.25 + 0.15 * math.sin(s.now * 3), { 150, 200, 255 };
    end
    skin.frame(dl, wx, wy, ww, wh, nil, pulse, glow);

    local x, y0 = v2(imgui.GetCursorScreenPos());
    local y = y0;
    if (cfg.mini) then
        y = draw_mini(dl, x, y, s);
        imgui.SetCursorScreenPos({ x, y0 });
        imgui.Dummy({ WM, y - y0 });
    else
        y = draw_title(dl, x, y, s);
        y = draw_vitals(dl, x, y, W, s, false);
        y = draw_buffs(dl, x, y, W, s, 32, 7);
        y = draw_burst(dl, x, y, W, s, false);
        y = draw_elements(dl, x, y, s);
        y = draw_utility(dl, x, y, W, s);
        y = draw_cc(dl, x, y, W, s, cfg.compact and 2 or 4);
        if (not cfg.compact) then
            y = draw_feed(dl, x, y, s);
            local clicked, hh = skin.header(dl, '##h_abil', 'ABILITIES', x, y, W, cfg.show_abilities, C.silver);
            if (clicked) then cfg.show_abilities = not cfg.show_abilities; settings.save(); end
            y = y + hh + 4;
            if (cfg.show_abilities) then y = draw_abilities(dl, x, y, W, s, 38, true); end
            y = draw_modes(dl, x, y, s);
            if (s.melee) then y = draw_melee(dl, x, y, s); end
        else
            y = draw_abilities(dl, x, y, W, s, 32, false);
        end
        imgui.SetCursorScreenPos({ x, y0 });
        imgui.Dummy({ W, y - y0 });
        if (ui.show_cfg) then draw_settings(); end
    end

    if (wx ~= cfg.window_x or wy ~= cfg.window_y) then
        cfg.window_x, cfg.window_y = wx, wy;
    end
end

local function alerts(s)
    local mw_up = s.buffs[ST.manawall] ~= nil;
    if (state.mw_was_up and not mw_up and cfg.chat_alerts and s.engaged) then
        warn('Mana Wall has worn off.');
    end
    state.mw_was_up = mw_up;

    if (not cfg.chat_alerts) then return; end
    if (s.player.mpp < (cfg.low_mp or 25) and s.player.mp_max > 0) then
        if (not state.mp_alerted) then
            state.mp_alerted = true;
            local tools = {};
            if ((s.recast[RC.manafont] or 0) == 0) then tools[#tools + 1] = 'Manafont'; end
            if (state.main == 'Hvergelmir' and s.player.tp >= 1000) then tools[#tools + 1] = 'Myrkr'; end
            if (state.subjob == 'RDM' and (s.recast[RC.convert] or 0) == 0) then tools[#tools + 1] = 'Convert'; end
            tools[#tools + 1] = 'Aspir';
            warn(('MP %d%%. Ready: %s.'):format(s.player.mpp, table.concat(tools, ', ')));
        end
    elseif (s.player.mpp >= (cfg.low_mp or 25) + 15) then
        state.mp_alerted = false;
    end
    if (s.engaged and s.melee and state.fight.swings >= 3) then
        local r = rates();
        local _, _, bad = melee_advice(r);
        if (bad and not state.acc_alerted) then
            state.acc_alerted = true;
            warn(('Hit rate %d%% with Kraken Club (below %d%%).'):format(pct(r.all), cfg.kraken_keep));
        elseif (not bad and r.all[2] >= cfg.min_samples) then
            state.acc_alerted = false;
        end
    end
end

---------------------------------------------------------------------------
-- Events
---------------------------------------------------------------------------
ashita.events.register('load', 'archmage_load', function ()
    msg('Loaded. /blm toggles the window; /blm help lists commands.');
end);

ashita.events.register('unload', 'archmage_unload', function ()
    if (state.mb_auto) then send('/lac fwd mb off'); end
    settings.save();
    skin.release();
end);

ashita.events.register('packet_in', 'archmage_packet_in', function (e)
    pcall(KB.level_packet, e);
    if (e.id == 0x028) then
        pcall(on_action, e);
    elseif (e.id == 0x029) then
        pcall(on_message, e);
    elseif (e.id == 0x00A) then
        -- Zoned: nothing here survives it.
        state.debuffs, state.bursts = {}, {};
        CHAINS = {};
        state.fight = { target = 0, hits = 0, swings = 0 };
        state.last_foe = 0;
    end
end);

-- 'Loaded profile': the profile starts from its defaults; the saved modes go again
ashita.events.register('text_in', 'archmage_text_in', function (e)
    if (e ~= nil and type(e.message) == 'string' and e.message:find('Loaded profile', 1, true)) then
        reset_lac(); state.lac_due = os.clock() + 0.5;
    end
end);

ashita.events.register('command', 'archmage_command', function (e)
    local args = e.command:args();
    if (#args == 0) then return; end
    local c = args[1]:lower();

    -- Watch the LuAshitacast commands go by so the mode chips stay truthful.
    if (c == '/lac' and args[2] ~= nil) then
        local sub = args[2]:lower();
        if (sub == 'fwd') then
            pcall(mirror_lac, args);
        elseif (sub == 'load' or sub == 'reload' or sub == 'unload') then
            reset_lac();
        end
        return;
    end

    if (c ~= '/archmage' and c ~= '/blm') then return; end
    e.blocked = true;

    local sub = args[2] and args[2]:lower() or '';
    if (sub == '') then
        ui.open[1] = not ui.open[1];
    elseif (sub == 'mini') then
        cfg.mini = not cfg.mini;
        settings.save();
    elseif (sub == 'full') then
        cfg.mini, cfg.compact = false, false;
        settings.save();
    elseif (sub == 'compact') then
        cfg.mini = false;
        cfg.compact = not cfg.compact;
        settings.save();
    elseif (sub == 'burst' or sub == 'automb') then
        local a = args[3] and args[3]:lower() or '';
        if (a == 'on') then cfg.auto_mb = true; elseif (a == 'off') then cfg.auto_mb = false; else cfg.auto_mb = not cfg.auto_mb; end
        settings.save();
        msg('Auto MB gear: ' .. (cfg.auto_mb and 'ON' or 'off'));
    elseif (sub == 'element' or sub == 'el') then
        local el = EL_KEY[args[3] and args[3]:lower() or ''];
        if (el ~= nil) then
            cfg.element = el;
            settings.save();
            msg('Element: ' .. EL[el]);
        else
            msg('Elements: fire ice wind earth thunder water');
        end
    elseif (sub == 'nuke' or sub == 'cast') then
        local name = best_nuke(cfg.element or 5);
        if (name ~= nil) then send(('/ma "%s" <t>'):format(name)); else warn('No known nuke for ' .. EL[cfg.element or 5] .. '.'); end
    elseif (sub == 'reset') then
        state.debuffs, state.bursts, state.feed = {}, {}, {};
        state.fight = { target = 0, hits = 0, swings = 0 };
        reset_swings();
        msg('Timers, counters and feed cleared.');
    elseif (sub == 'retry') then
        ui.error = nil;
        msg('Drawing re-enabled.');
    else
        msg('/blm  toggle window | full | compact | mini | burst [on|off] | element <name> | nuke | reset | retry');
    end
end);

---------------------------------------------------------------------------
-- Phone: the band above XI on Anything's touch pad (xi.panel). Three rows of
-- tiles in a page you swipe: Nuke, Utility, Abilities, Buffs, Gear. A
-- skillchain on your target turns the band into the burst banner for the
-- window. Icons are the game's own status icons where it has one (Manafont,
-- Mana Wall, buffs, Stun, Sleep, Break); spells without one get a drawn glyph.
-- The desktop window stays hidden on the phone (/blm still opens it).
---------------------------------------------------------------------------
local PHONE = xi ~= nil and xi.panel ~= nil and xi.panel.page ~= nil;
local editor_open; -- the Gear Sets view (below)
local P = { page = 1, shown = false, swiping = false, aoe = false };
P.SG = (function () local ok, m = pcall(require, 'xi_skygrid'); return (ok and type(m) == 'table') and m or nil; end)();   -- (skygrid) the SKY page
-- Area nukes per element: -ga I..III (Fire 174.. Water 199..), with the -ja from LINES
local GA = {
    [1] = { base = 174, name = 'Firaga' }, [2] = { base = 179, name = 'Blizzaga' }, [3] = { base = 184, name = 'Aeroga' },
    [4] = { base = 189, name = 'Stonega' }, [5] = { base = 194, name = 'Thundaga' }, [6] = { base = 199, name = 'Waterga' },
};

-- Best area nuke for an element: the -ja when known and ready, else the highest ready -ga
local function best_aoe(el)
    local ja = LINES[el].ja;
    if (knows_spell(ja[1]) and spell_cd(ja[1]) == 0) then return ja[2], 0, ja[1]; end
    local g = GA[el];
    local fb, fbcd, fbid = nil, nil, nil;
    for tier = 3, 1, -1 do
        local id = g.base + tier - 1;
        if (knows_spell(id)) then
            local cd = spell_cd(id);
            local name = g.name .. TIER[tier];
            if (cd == 0) then return name, 0, id; end
            if (fb == nil) then fb, fbcd, fbid = name, cd, id; end
        end
    end
    return fb, fbcd, fbid;
end
local PAGES = { 'NUKE', 'NUKE II', 'AREA', 'ANCIENT', 'ENF·DARK', 'ABILITY', 'GEAR' };
local STATUS_ICON = { Stun = 10, Slpga = 2, Brkga = 7, Death = 0 };

-- Drawn glyphs for spells the status icons do not cover, in a box of side sz
local function glyph(dl, kind, x, y, sz)
    local cx, cy, r = x + sz / 2, y + sz / 2, sz * 0.36;
    if (kind == 'drop_blue' or kind == 'drop_red') then
        local col = kind == 'drop_blue' and rgba(110, 160, 255, 255) or rgba(230, 86, 104, 255);
        dl:AddCircleFilled({ cx, cy + r * 0.35 }, r * 0.72, col);
        dl:AddTriangleFilled({ cx - r * 0.62, cy + r * 0.05 }, { cx, cy - r * 1.05 }, { cx + r * 0.62, cy + r * 0.05 }, col);
    elseif (kind == 'star' or kind == 'myrkr') then
        local col = kind == 'star' and rgba(230, 120, 220, 255) or rgba(130, 224, 255, 255);
        dl:AddTriangleFilled({ cx, cy - r }, { cx - r * 0.85, cy + r * 0.6 }, { cx + r * 0.85, cy + r * 0.6 }, col);
        dl:AddTriangleFilled({ cx, cy + r }, { cx - r * 0.85, cy - r * 0.6 }, { cx + r * 0.85, cy - r * 0.6 }, col);
    elseif (kind == 'comet') then
        local col = rgba(186, 156, 255, 255);
        dl:AddCircleFilled({ cx + r * 0.3, cy - r * 0.3 }, r * 0.55, col);
        dl:AddLine({ cx - r, cy + r }, { cx + r * 0.1, cy - r * 0.1 }, col, 2);
        dl:AddLine({ cx - r * 0.4, cy + r * 1.0 }, { cx + r * 0.3, cy + r * 0.2 }, col, 2);
    elseif (kind == 'bolt') then
        local col = rgba(245, 215, 110, 255);
        dl:AddTriangleFilled({ cx + r * 0.2, cy - r }, { cx - r * 0.6, cy + r * 0.15 }, { cx + r * 0.1, cy + r * 0.15 }, col);
        dl:AddTriangleFilled({ cx - r * 0.1, cy - r * 0.15 }, { cx + r * 0.6, cy - r * 0.15 }, { cx - r * 0.2, cy + r }, col);
    else
        dl:AddCircleFilled({ cx, cy }, r * 0.6, rgba(200, 196, 240, 255));
    end
end

local GLYPH = { Aspir = 'drop_blue', Drain = 'drop_red', Impact = 'star', Comet = 'comet', Myrkr = 'myrkr', Stun = 'bolt' };

-- The band's tiles in XI on Anything's crystal & mythril look (require('xi.crystal'), the app's own
-- pictures, the same as the pad's); the old drawn look where the app has none.
local lockstyle; -- the Lockstyle tile (addons/libs/lockstyle.lua)
if (PHONE) then
    local ok, m = pcall(require, 'lockstyle');
    if (ok and type(m) == 'table') then lockstyle = m; end
end
local xtal;
if (PHONE) then
    local ok, m = pcall(require, 'xi.crystal');
    if (ok and m ~= nil and m.available()) then xtal = m; end
end
-- A tile's crystal state: dim (can't), ready (gold: the cast, a weapon skill at 1000 TP, an alert),
-- lit (cyan: on, active, the -ja and area picks), else normal
local function ptile_state(o)
    if (o.dim) then return 'dim'; end
    if (o.tone == 'gold' or (o.alert ~= nil and o.alert > 0)) then return 'ready'; end
    if (o.on or o.lit or o.tone == 'violet') then return 'lit'; end
    return 'normal';
end

-- A tile: the game's window look, an icon (status icon ref, element crystal or glyph),
-- a label, recast shading. Returns true on a tap (not on a swipe).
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
    local text, text_center = skin.text, skin.text_center;
    local ios = (KB.ios_face ~= nil and KB.ios());   -- (fullui iOS: the system's rounded button, no crystal)
    if (ios) then
        KB.ios_face(dl, x, y, w, h, o, down);
    elseif (xtal ~= nil) then
        xtal.frame(dl, x, y, w, h, ptile_state(o), down);
        -- labels white (or their colour) with a dark outline: read at a glance
        text = function (d, tx, ty, c, str) xtal.text(d, tx, ty, str, skin.with_alpha(c, 255)); end
        text_center = function (d, tx, ty, tw, c, str) text(d, tx + math.floor((tw - skin.text_w(str)) / 2), ty, c, str); end
    else
        local top, bot = { 58, 70, 124 }, { 20, 26, 62 };
        if (o.on) then top, bot = { 54, 132, 100 }, { 16, 60, 44 }; end
        if (o.tone == 'gold') then top, bot = { 150, 104, 40 }, { 66, 40, 12 }; end
        if (o.tone == 'violet') then top, bot = { 92, 66, 170 }, { 34, 22, 80 }; end
        skin.gradient(dl, x, y, w, h, top, bot, 255);
        dl:AddRectFilled({ x + 2, y + 1 }, { x + w - 2, y + 2 }, rgba(255, 255, 255, 60), 0);
        dl:AddRect({ x, y }, { x + w, y + h }, skin.with_alpha(o.on and { 170, 245, 205 } or skin.GILT, down and 255 or 190), 5, 0, down and 2 or 1);
    end
    local fill = o.icon ~= nil and not o.wide and KB.icon_fill ~= nil;   -- (icons) the picture fills the tile
    if (fill) then KB.icon_fill(dl, o.icon, x, y, w, h, o, down); end
    KB.XR.under(dl, x, y, w, h, o);   -- a WS: fills with TP under its name, rim and tier dots at 1000
    if (KB.VFX ~= nil and not o.wide) then pcall(KB.VFX.tile, dl, id, x, y, w, h, o, clicked and not P.swiping); end   -- (vfx) over the icon, under the name
    local pad = xtal ~= nil and math.floor(math.min(w, h) * 0.1) or 2;
    local label = o.label;
    local isz;
    if (o.wide) then
        isz = math.min(h - 2 * pad - 2, 30);
        local ix, iy = x + pad + 4, y + math.floor((h - isz) / 2);
        if ((o.icon or o.ref) ~= nil) then skin.image(dl, o.icon or o.ref, ix, iy, isz, isz);   -- (icon audit) the generated picture first
        elseif (o.el ~= nil) then crystal(dl, ix + isz / 2, iy + isz / 2, math.floor(isz * 0.4), o.el, true, nil);
        elseif (o.glyph ~= nil) then glyph(dl, o.glyph, ix, iy, isz); end
        if (label ~= nil) then text(dl, ix + isz + 6, y + math.floor((h - fs) / 2), C.white, skin.fit(label, w - isz - 18 - pad)); end
        if (o.right ~= nil) then
            local rw = skin.text_w(o.right);
            text(dl, x + w - 6 - pad - rw, y + math.floor((h - fs) / 2), C.gold, o.right);
        end
    else
        local room = h - ((label ~= nil) and (fs + 2) or 4) - pad;
        isz = math.max(8, math.min(room - 2 - pad, w - 8 - 2 * pad, 34));
        local ix, iy = x + math.floor((w - isz) / 2), y + pad + 1 + math.floor((room - pad - isz) / 2);
        if (fill) then   -- (icons) the status icon only as a small badge while its buff is on
            if (o.ref ~= nil and (o.lit or o.on)) then local b = math.max(8, math.floor(math.min(w, h) * 0.26)); skin.image(dl, o.ref, x + pad + 2, y + pad + 2, b, b); end
        elseif (o.ref ~= nil) then skin.image(dl, o.ref, ix, iy, isz, isz);
        elseif (o.el ~= nil) then crystal(dl, ix + isz / 2, iy + isz / 2, math.floor(isz * 0.4), o.el, true, nil);
        elseif (o.glyph ~= nil) then glyph(dl, o.glyph, ix, iy, isz);
        elseif (o.fallback ~= nil) then text_center(dl, x, iy + math.floor((isz - fs) / 2), w, C.white, o.fallback); end
        if (label ~= nil) then text_center(dl, x, y + h - fs - pad, w, o.label_color or C.white, skin.fit(label, w - 4 - pad)); end
    end
    if (o.dim and (ios or xtal == nil)) then
        if (ios) then KB.ios_shade(dl, x, y, w, h, 130);
        else dl:AddRectFilled({ x + 1, y + 1 }, { x + w - 1, y + h - 1 }, rgba(6, 6, 22, 150), 5); end
    end
    if (o.cd ~= nil and o.cd > 0) then
        local i = xtal ~= nil and pad or 1;
        if (ios) then KB.ios_shade(dl, x, y, w, h, 150);
        else dl:AddRectFilled({ x + i, y + i }, { x + w - i, y + h - i }, rgba(4, 4, 16, 175), 5); end
        text_center(dl, x, y + math.floor((h - fs) / 2), w, C.white, skin.fmt_cd and skin.fmt_cd(o.cd) or tostring(o.cd));
    end
    if (o.badge ~= nil) then
        local bw = skin.text_w(o.badge);
        text(dl, x + w - 3 - pad - bw, y + 2 + pad * 0.5, o.badge_color or C.white, o.badge);
    end
    if (o.lit and (ios or xtal == nil)) then
        if (ios) then dl:AddRect({ x, y }, { x + w, y + h }, skin.with_alpha(KB.IOS.blue, 255), 10, 0, 2);
        else dl:AddRect({ x, y }, { x + w, y + h }, rgba(255, 226, 130, 255), 6, 0, 2); end
    end
    if (o.alert ~= nil and o.alert > 0) then
        dl:AddRect({ x - 1, y - 1 }, { x + w + 1, y + h + 1 }, rgba(255, 90, 70, math.floor(255 * o.alert)), 7, 0, 2);
    end
    KB.XR.over(dl, x, y, w, h, o, XF.SC_COLOR[o.fx_sc or '']);   -- a closer: time left; not engaged: the queue's step
    return clicked and not P.swiping;
end

-- n tiles across a row
local function row(x, w, n, gap)
    local cw = (w - gap * (n - 1)) / n;
    return function (i) return math.floor(x + (i - 1) * (cw + gap)), math.floor(cw); end;
end

local function phone_header(dl, x, y, w, s, pages)
    local fs = imgui.GetFontSize();
    imgui.SetCursorScreenPos({ x, y });
    if (imgui.InvisibleButton('##ph_name', { 74, fs + 2 }) and not P.swiping) then P.page = 1; end
    if (KB.LY ~= nil) then pcall(KB.LY.hold_name, KB); end   -- hold the page name: the page editor
    local dx = x + skin.text_w(pages[P.page].name) + 8;
    if (xtal ~= nil and not (KB.ios_face ~= nil and KB.ios())) then -- the page's name outlined, the app's page dots (fullui iOS: plain)
        xtal.text(dl, x, y, pages[P.page].name, xtal.GOLD);
        local ds = math.max(7, math.floor(fs * 0.8));
        xtal.dots(dl, dx + (#pages * ds * 1.45) / 2, y + fs / 2, #pages, P.page, ds);
    else
        skin.text(dl, x, y, C.gold, pages[P.page].name);
        for i = 1, #pages do
            local on = i == P.page;
            dl:AddRectFilled({ dx, y + fs / 2 - 2 }, { dx + (on and 10 or 4), y + fs / 2 + 2 }, on and rgba(255, 207, 107, 255) or rgba(86, 102, 156, 255), 2);
            dx = dx + (on and 13 or 7);
        end
    end
    local tp = s.player.tp or 0;
    local tps = XT.text(tp, s.tp_bonus or 0);
    local tpw = skin.text_w(tps) + 10;
    local bx = x + 150;
    local bw = w - 150 - 70 - tpw;
    local cn, cc = nil, nil;   -- the chain on your target: "Fragmentation 4.2s" / "... in 1.4s" (amber), red its last 2 s
    if (s.chain ~= nil) then cn, cc = KB.XR.note(s.chain, s.now, XF.SC_COLOR[s.chain.props[1]] or C.green); end
    if (cn ~= nil) then
        local nw = skin.text_w(cn) + 10;
        bw = math.max(30, bw - nw);
        skin.text(dl, bx + bw + 6, y, cc, cn);
    end
    skin.strip(dl, bx, y + math.floor(fs / 2) - 3, bw, 6, s.player.mp_max > 0 and (s.player.mp / s.player.mp_max) or 0, C.mp_a, C.mp_b);
    skin.text_right(dl, x + w - tpw, y, C.cyan, ('MP %d'):format(s.player.mp));
    skin.text_right(dl, x + w, y, tp >= 1000 and C.gold or C.dim, tps);
    if (s.chain ~= nil) then KB.XR.bar(dl, x, y + fs + 1, w, KB.XR.window(s.chain, s.now), XF.SC_COLOR[s.chain.props[1]] or C.green, 2); end   -- the chain's time, the whole width
    return y + fs + 4;
end

local function page_nuke(dl, x, y, w, rh, s)
    local el = cfg.element or 5;
    local line = LINES[el];
    -- elements
    local at = row(x, w, 6, 5);
    for e = 1, 6 do
        local tx, tw = at(e);
        if (ptile(dl, '##ph_el' .. e, tx, y, tw, rh, { el = e, label = EL[e], on = (e == el), label_color = (e == el) and C.white or C.dim })) then
            cfg.element = e;
            settings.save();
        end
    end
    y = y + rh + 4;
    -- tiers, -ja, Ancient Magic
    local items = {};
    if (P.aoe) then -- the area row: -ga I..III and the -ja
        local g = GA[el];
        for tier = 1, 3 do items[#items + 1] = { id = g.base + tier - 1, label = 'ga ' .. TIER_LABEL[tier], name = g.name .. TIER[tier], tone = 'violet' }; end
        items[#items + 1] = { id = line.ja[1], label = 'ja', name = line.ja[2], tone = 'violet' };
    else
        for tier = 1, 6 do items[#items + 1] = { id = tier_id(el, tier), label = TIER_LABEL[tier], name = line.name .. TIER[tier] }; end
        items[#items + 1] = { id = line.ja[1], label = 'ja', name = line.ja[2], tone = 'violet' };
        items[#items + 1] = { id = line.am[1], label = line.am[2], name = line.am[2], tone = 'violet', am = true };
    end
    at = row(x, w, #items, 4);
    for i, it in ipairs(items) do
        local tx, tw = at(i);
        local known = knows_spell(it.id);
        local cd = known and spell_cd(it.id) or 0;
        local cost = spell_cost(it.id);
        local afford = cost == nil or cost <= s.player.mp or s.buffs[ST.manafont] ~= nil;
        local o = { el = el, label = it.label, cd = cd, dim = not known or not afford, tone = it.tone,
            icon = it.label == 'ja' and (KB.icon_ja and KB.icon_ja(it.name) or nil) or (KB.icon_ma and KB.icon_ma(it.name) or nil) };
        if (it.am) then -- the name stays readable: the recast in the corner, the tile dimmed until castable
            o.cd = nil;
            o.dim = o.dim or cd > 0;
            if (cd > 0) then o.badge, o.badge_color = skin.fmt_cd(cd), C.amber; end
        end
        if (ptile(dl, '##ph_t' .. i, tx, y, tw, rh, o)) then
            send(('/ma "%s" <t>'):format(it.name));
        end
    end
    y = y + rh + 4;
    -- cast the best (area or single), the go-to spells, and the area toggle
    local name, cd, id;
    if (P.aoe) then name, cd, id = best_aoe(el); else name, cd, id = best_nuke(el); end
    local cost = id and spell_cost(id) or nil;
    local casts = (cost and cost > 0) and math.floor(s.player.mp / cost) or nil;
    local cw = math.floor(w * 0.34);
    if (name ~= nil and ptile(dl, '##ph_cast', x, y, cw, rh, { wide = true, el = el, label = name, tone = P.aoe and 'violet' or 'gold', cd = cd,
            right = (s.buffs[ST.manafont] ~= nil) and 'free' or (casts and ('x%d'):format(casts) or nil) })) then
        send(('/ma "%s" <t>'):format(name));
    end
    local util = utility_items(s);
    local pick = {};
    for _, it in ipairs(util) do
        if (it.label == 'Stun' or it.label == 'Aspir' or it.label == 'Drain' or it.label == 'Slpga' or it.label == 'Brkga') then pick[#pick + 1] = it; end
    end
    at = row(x + cw + 4, w - cw - 4, #pick + 1, 4);
    for i, it in ipairs(pick) do
        local tx, tw = at(i);
        local icon = STATUS_ICON[it.label];
        if (ptile(dl, '##ph_u' .. i, tx, y, tw, rh, { label = it.label, cd = it.cd, ref = icon and skin.status_icon(icon) or nil, glyph = GLYPH[it.label], icon = (KB.icon_ma and KB.icon_ma(it.name) or nil),
                alert = it.alert and s.pulse or nil })) then
            send(('/ma "%s" <t>'):format(it.name));
        end
    end
    local tx, tw = at(#pick + 1);
    -- the area toggle: the tier row and Cast turn into the -ga / -ja versions
    if (ptile(dl, '##ph_aoe', tx, y, tw, rh, { label = 'AoE', glyph = 'star', on = P.aoe, lit = P.aoe })) then
        P.aoe = not P.aoe;
    end
end

-- Weapon skills a Black Mage reaches, best first. The row shows the ones the game
-- lists for the weapon in hand (Player:HasWeaponSkill: packet 0x0AC's list), lit at 1000 TP.
local PHONE_WS = {
    'Vidohunir', 'Myrkr', 'Cataclysm', 'Shattersoul', 'Retribution', 'Omniscience', 'Spirit Taker',
    'Earth Crusher', 'Rock Crusher', 'Starburst', 'Sunburst', 'Full Swing', 'Shell Crusher', 'Heavy Swing',
    'Black Halo', 'Realmrazer', 'Hexa Strike', 'Judgment', 'True Strike', 'Skullbreaker', 'Brainshaker',
    'Flash Nova', 'Seraph Strike', 'Shining Strike',
    'Cross Reaper', 'Entropy', 'Infernal Scythe', 'Shadow of Death', 'Spiral Hell', 'Nightmare Scythe', 'Vorpal Scythe', 'Dark Harvest', 'Slice',
    'Energy Drain', 'Energy Steal', 'Cyclone', 'Gust Slash', 'Viper Bite', 'Wasp Sting',
};
local SELF_WS = U.SELF_WS or { Myrkr = true };   -- aimed at yourself: Myrkr, Dagan, Starlight, Moonlight (xi_util)
local ws_ids = nil; -- name -> ability id, looked up once
local function phone_ws(max)
    if (ws_ids == nil) then
        ws_ids = {};
        for _, n in ipairs(PHONE_WS) do
            local ok, ab = pcall(function () return AshitaCore:GetResourceManager():GetAbilityByName(n, 0); end);
            if (ok and ab ~= nil and ab.Id ~= nil) then ws_ids[n] = ab.Id; end
        end
    end
    local pl = AshitaCore:GetMemoryManager():GetPlayer();
    local out = {};
    for _, n in ipairs(PHONE_WS) do
        local id = ws_ids[n];
        if (id ~= nil) then
            local ok, has = pcall(function () return pl:HasWeaponSkill(id); end);
            if (ok and has) then out[#out + 1] = n; end
        end
        if (#out >= max) then break; end
    end
    return out;
end

local function page_utility(dl, x, y, w, rh, s)
    -- two rows of four spells (Myrkr moved to the weapon skill row; Comet always)
    local items = {};
    local comet = false;
    for _, it in ipairs(utility_items(s)) do
        if (it.ws == nil) then items[#items + 1] = it; end
        if (it.label == 'Comet') then comet = true; end
    end
    if (not comet) then items[#items + 1] = { name = 'Comet', label = 'Comet', cd = spell_cd(219), tone = 'violet' }; end
    local at = row(x, w, 4, 5);
    for i, it in ipairs(items) do
        if (i > 8) then break; end
        local r, c = math.floor((i - 1) / 4), (i - 1) % 4 + 1;
        local tx, tw = at(c);
        local nm = it.name or it.ws or it.label;
        local icon = STATUS_ICON[it.label];
        local ready = it.ready;
        if (ready == nil) then ready = (it.cd or 0) == 0; end
        if (ptile(dl, '##ph_ut' .. i, tx, y + r * (rh + 4), tw, rh, { wide = true, label = nm, cd = it.cd, dim = not ready,
                ref = icon and skin.status_icon(icon) or nil, glyph = GLYPH[it.label] or 'dot', alert = (it.alert and ready) and s.pulse or nil })) then
            send(it.ws and ('/ws "%s" <me>'):format(it.ws) or ('/ma "%s" <t>'):format(it.name));
        end
    end
    -- the weapon skills of the weapon in hand, lit at 1000 TP
    local wy = y + 2 * (rh + 4);
    local ws = phone_ws(5);
    local fs = imgui.GetFontSize();
    local tp = s.player.tp or 0;
    local tpw = 52;
    skin.text(dl, x, wy + math.floor((rh - fs) / 2), tp >= 1000 and C.gold or C.dim, ('TP %d'):format(tp));
    if ((s.tp_bonus or 0) > 0) then skin.text(dl, x, wy + math.floor((rh - fs) / 2) + fs, C.gold, ('+%d'):format(s.tp_bonus)); end
    if (#ws == 0) then
        skin.text(dl, x + tpw, wy + math.floor((rh - fs) / 2), C.dim, 'No weapon skills for the weapon in hand.');
        return;
    end
    local wat = row(x + tpw, w - tpw, #ws, 4);
    for i, n in ipairs(ws) do
        local tx, tw = wat(i);
        local ready = tp >= 1000;
        local res = s.chain and s.chain.closable and XC.result_ws(s.chain.props, n) or nil;
        if (ptile(dl, '##ph_ws' .. i, tx, wy, tw, rh, KB.XR.ws_opts({ wide = true, label = n, glyph = (n == 'Myrkr') and 'myrkr' or 'star', tone = ready and 'gold' or nil,
                lit = ready, fx_sc = res }, tp, s.tp_bonus, res and KB.XR.window(s.chain, s.now) or nil, n))) then
            if (ready) then KB.XR.fire(n, send); else U.haptic('error'); end   -- engaged / Myrkr: /ws; not engaged on a monster: the packet, then /attack (xi_wsq)
        end
        if (res ~= nil) then   -- it would close the chain on your target: that skillchain's element, in place
            local c = XF.SC_COLOR[res] or { 140, 230, 170 };
            dl:AddRectFilled({ tx + 2, wy + 2 }, { tx + tw - 2, wy + rh - 2 }, rgba(c[1], c[2], c[3], 55), 4);
            XF.fx(dl, XF.FX_OF[res], tx + 2, wy + 2, tw - 4, rh - 4, s.now, 1.4);
            dl:AddRect({ tx, wy }, { tx + tw, wy + rh }, rgba(c[1], c[2], c[3], math.floor(170 + 85 * math.sin(s.now * 5))), 6, 0, 2);
        end
    end
end

local function page_two_rows(dl, x, y, w, rh2, list, prefix, draw_one)
    local n = math.max(1, math.ceil(#list / 2));
    local at = row(x, w, n, 5);
    for i, it in ipairs(list) do
        local r, c = (i <= n) and 0 or 1, (i <= n) and i or (i - n);
        local tx, tw = at(c);
        draw_one(prefix .. i, tx, y + r * (rh2 + 4), tw, rh2, it);
    end
end

local function page_abilities(dl, x, y, w, rh2, s)
    page_two_rows(dl, x, y, w, rh2, ability_items(s), '##ph_ab', function (id, tx, ty, tw, th, it)
        if (ptile(dl, id, tx, ty, tw, th, { label = it.label, ref = it.icon and skin.status_icon(it.icon) or nil, fallback = it.fallback, icon = it.pic,
                cd = it.cd, lit = it.lit, label_color = it.label_color, alert = it.alert })) then
            it.fn();
        end
    end);
end

local function page_buffs(dl, x, y, w, rh2, s)
    -- every tile casts something: Laevateinn's aftermath (a status you can't cast) stays off the phone
    local list = {};
    for _, it in ipairs(buff_entries(s)) do
        if (it.cast ~= nil) then list[#list + 1] = it; end
    end
    if (#list == 0) then
        skin.text(dl, x, y + 4, C.dim, 'No self-buffs for this subjob.');
        return;
    end
    page_two_rows(dl, x, y, w, rh2, list, '##ph_bf', function (id, tx, ty, tw, th, it)
        local low = it.up and it.secs ~= nil and it.secs <= 30;
        if (ptile(dl, id, tx, ty, tw, th, { label = it.label, ref = skin.status_icon(it.icon), fallback = it.label:sub(1, 3), dim = not it.up, icon = (KB.icon_cast and KB.icon_cast(it.cast) or nil),
                badge = it.up and buff_badge(it.secs) or nil, badge_color = low and C.amber or C.white, alert = low and s.pulse or nil, on = it.up })) then
            if (it.cast ~= nil) then send(it.cast); end
        end
    end);
end

local page_dense = (function ()   -- (its own function: the file's main chunk is at Lua's 200 locals)
local DENSE_PAGE;
---------------------------------------------------------------------------
-- The dense pages (Onzozo: every spell on a tile, no menus, no big buttons): each page an even 8 by 3
-- grid, the same size tiles, in the groups below. A spell you can't cast (xi_util.can_cast: level,
-- job points) leaves its cell empty, so nothing ever moves.
---------------------------------------------------------------------------
local EL_SHORT = { 'Fire', 'Blizz', 'Aero', 'Stone', 'Thund', 'Water' };
local SICON = { Stun = 10, ['Sleepga II'] = 2, Sleepga = 2, Sleep = 2, ['Sleep II'] = 2, Breakga = 7, Break = 7, Bindga = 11, Bind = 11,
    Blindga = 5, Blind = 5, Poison = 3, ['Poison II'] = 3, ['Poisonga II'] = 3, Bio = 135, ['Bio II'] = 135, Burn = 128, Frost = 129,
    Choke = 130, Rasp = 131, Shock = 132, Drown = 133, ['Blaze Spikes'] = 34, ['Ice Spikes'] = 35, ['Shock Spikes'] = 38, Death = 0 };
local SGLYPH = { Aspir = 'drop_blue', ['Aspir II'] = 'drop_blue', ['Aspir III'] = 'drop_blue', Drain = 'drop_red', Impact = 'star',
    Comet = 'comet', Meteor = 'comet', ['Meteor II'] = 'comet', Dispelga = 'dot', Stun = 'bolt' };
local SLABEL = { ['Sleepga II'] = 'Slpga II', Sleepga = 'Slpga', Breakga = 'Brkga', ['Poisonga II'] = 'Psnga II', ['Blaze Spikes'] = 'Blz Spk',
    ['Ice Spikes'] = 'Ice Spk', ['Shock Spikes'] = 'Shk Spk', ['Meteor II'] = 'Meteor II', ['Aspir III'] = 'Aspir III', Dispelga = 'Dispga' };
local SELF_SPELL = { ['Blaze Spikes'] = true, ['Ice Spikes'] = true, ['Shock Spikes'] = true, Warp = true, ['Warp II'] = false, Escape = true,
    Retrace = true };

local function ma(name, o) o = o or {}; o.ma = name; return o; end
local function nuke(el, tier) return ma(LINES[el].name .. TIER[tier], { el = el, label = EL_SHORT[el] .. ' ' .. TIER_LABEL[tier] }); end
local function area(el, tier) return ma(GA[el].name .. TIER[tier], { el = el, label = EL_SHORT[el]:sub(1, 4) .. 'ga ' .. TIER_LABEL[tier] }); end
local function ja_of(el) return ma(LINES[el].ja[2], { el = el, label = LINES[el].ja[2] }); end
local AM1 = { 'Flare', 'Freeze', 'Tornado', 'Quake', 'Burst', 'Flood' };
local function am(el, two) return ma(two and LINES[el].am[2] or AM1[el], { el = el, label = two and (AM1[el] .. ' II') or AM1[el] }); end

-- the seven pages: rows of eight (nil: an empty cell)
local DENSE = {};
do
    local function grid(rowfn, side)
        local rows = {};
        for r = 1, 3 do
            local t = {};
            for el = 1, 6 do t[el] = rowfn(r, el); end
            t[7], t[8] = side[r][1], side[r][2];
            rows[r] = t;
        end
        return rows;
    end
    DENSE[1] = grid(function (r, el) return nuke(el, 7 - r); end,
        { { ma('Stun'), ma('Aspir III') }, { ma('Impact'), ma('Aspir II') }, { ma('Death'), ma('Drain') } });
    DENSE[2] = grid(function (r, el) return nuke(el, 4 - r); end,
        { { ma('Comet'), ma('Meteor') }, { ma('Meteor II'), ma('Aspir') }, { ma('Dispelga'), ma('Stun') } });
    DENSE[3] = grid(function (r, el) if (r == 1) then return ja_of(el); end return area(el, r == 2 and 3 or 2); end,
        { { ma('Sleepga II'), ma('Breakga') }, { ma('Sleepga'), ma('Bindga') }, { ma('Blindga'), ma('Poisonga II') } });
    DENSE[4] = grid(function (r, el) if (r == 3) then return area(el, 1); end return am(el, r == 1); end,
        { { ma('Comet'), ma('Meteor II') }, { ma('Impact'), ma('Death') }, { ma('Meteor'), { best = true, label = 'Best' } } });
    DENSE[5] = {
        { ma('Sleep'), ma('Sleep II'), ma('Bind'), ma('Break'), ma('Blind'), ma('Poison'), ma('Poison II'), ma('Dispelga') },
        { ma('Burn'), ma('Frost'), ma('Choke'), ma('Rasp'), ma('Shock'), ma('Drown'), ma('Bio'), ma('Bio II') },
        { ma('Stun'), ma('Aspir III'), ma('Aspir II'), ma('Drain'), ma('Blaze Spikes'), ma('Ice Spikes'), ma('Shock Spikes'), ma('Tractor') },
    };
end

local DSHORT = { Font = 'Manafont', Wall = 'Mana Wall', Seal = 'Ele. Seal', Well = 'Manawell', ['Casc.'] = 'Cascade', Douse = 'Enm. Douse',
    Subtle = 'Subtle Sorc.', ['Conv.'] = 'Convert' };

-- a page's 24 cells, live: the ABILITY page and GEAR from today's lists
local function dense_rows(i, s)
    if (DENSE[i] ~= nil) then return DENSE[i]; end
    local rows = { {}, {}, {} };
    if (i == 6) then
        for k, it in ipairs(ability_items(s)) do if (k <= 8) then rows[1][k] = { ab = it }; end end
        local n = 0;
        for _, it in ipairs(buff_entries(s)) do
            if (it.cast ~= nil and n < 7) then n = n + 1; rows[2][n] = { buff = it }; end
        end
        if (state.main == 'Hvergelmir') then rows[2][8] = { ws = 'Myrkr', label = 'Myrkr', glyph = 'myrkr' }; end
        for k, n2 in ipairs(phone_ws(5)) do rows[3][k] = { ws = n2, label = n2 }; end
        rows[3][6], rows[3][7], rows[3][8] = ma('Warp'), ma('Escape'), ma('Retrace');
    else   -- GEAR: today's chips, eight to a row, the rest blank
        local list = {};
        for k = 1, 7 do list[#list + 1] = stance_chip(STANCES[k]); end
        list[#list + 1] = false;
        list[#list + 1] = { id = '##ph_mb', label = 'Auto burst', active = lac.mb, fn = function () msg('Burst gear goes on by itself while a burst window is open.'); end };
        list[#list + 1] = { id = '##ph_note', label = 'Notes', active = lac.notify, fn = function () lac_send('notify ' .. (lac.notify and 'off' or 'on')); end };
        list[#list + 1] = { id = '##ph_occ', label = 'Occult', active = lac.occult, fn = function () lac_send('occult ' .. (lac.occult and 'off' or 'on')); end };
        list[#list + 1] = { id = '##ph_spa', label = 'Spaekona', active = lac.spaekona, fn = function () lac_send('spaekona ' .. (lac.spaekona and 'off' or 'on')); end };
        list[#list + 1] = lockstyle ~= nil and { lockstyle = true } or false;
        list[#list + 1] = false; list[#list + 1] = false; list[#list + 1] = false;
        list[#list + 1] = { id = '##ph_rel', label = 'Relic MB', active = lac.relicmb, fn = function () lac_send('relicmb ' .. (lac.relicmb and 'off' or 'on')); end };
        list[#list + 1] = { id = '##ph_dt', label = 'DT', active = lac.dt, fn = function () lac_send('dt ' .. (lac.dt and 'off' or 'on')); end };
        list[#list + 1] = { id = '##ph_mwk', label = 'MW Kaumo', active = cfg.mw_kaumo, fn = function () cfg.mw_kaumo = not cfg.mw_kaumo; settings.save(); end };
        for k = 8, #STANCES do list[#list + 1] = stance_chip(STANCES[k]); end
        while (#list < 23) do list[#list + 1] = false; end
        list[#list + 1] = { id = '##ph_sets', label = 'Gear Sets', active = true, fn = function () editor_open(); end };
        for k = 1, 24 do local it = list[k]; if (it) then rows[math.floor((k - 1) / 8) + 1][(k - 1) % 8 + 1] = { chip = it }; end end
    end
    return rows;
end

-- the burst window's best nukes, glowing where they are
local function burst_names(s)
    local set = {};
    if (s.burst ~= nil and s.burst.elements ~= nil) then
        for _, nk in ipairs(burst_nukes(s.burst)) do set[nk.name] = true; end
    end
    return set;
end

local function dense_cell(dl, id, x, y, w, h, c, s, hot)
    if (c.ma ~= nil) then
        if (not U.can_cast(c.ma)) then return false; end   -- can't: the cell stays empty (nothing moves)
        local sid = U.spell_id(c.ma);
        local cd = sid and spell_cd(sid) or 0;
        local cost = sid and spell_cost(sid) or nil;
        local afford = cost == nil or cost <= s.player.mp or s.buffs[ST.manafont] ~= nil;
        local icon = SICON[c.ma];
        local o = { label = c.label or SLABEL[c.ma] or c.ma, el = c.el, cd = cd, dim = not afford, icon = (KB.icon_ma and KB.icon_ma(c.ma) or nil),
            ref = (c.el == nil and icon) and skin.status_icon(icon) or nil, glyph = (c.el == nil and icon == nil) and (SGLYPH[c.ma] or 'dot') or nil };
        if (hot[c.ma]) then o.tone, o.lit = 'gold', true; end
        if (ptile(dl, id, x, y, w, h, o)) then send(('/ma "%s" %s'):format(c.ma, SELF_SPELL[c.ma] and '<me>' or '<t>')); end
    elseif (c.best) then
        local el = cfg.element or 5;
        local name, cd = best_nuke(el);
        if (ptile(dl, id, x, y, w, h, { label = 'Best ' .. EL_SHORT[el], el = el, tone = 'gold', cd = cd, dim = name == nil, icon = (KB.icon_ma and KB.icon_ma(name) or nil) }) and name ~= nil) then
            send(('/ma "%s" <t>'):format(name));
        end
    elseif (c.ab ~= nil) then
        local it = c.ab;
        local label = it.label == 'Sure?' and it.label or (DSHORT[it.label] or it.label);
        if (ptile(dl, id, x, y, w, h, { label = label, ref = it.icon and skin.status_icon(it.icon) or nil, fallback = it.fallback, icon = it.pic,
                cd = it.cd, lit = it.lit, label_color = it.label_color, alert = it.alert })) then it.fn(); end
    elseif (c.buff ~= nil) then
        local it = c.buff;
        local low = it.up and it.secs ~= nil and it.secs <= 30;
        if (ptile(dl, id, x, y, w, h, { label = it.label, ref = skin.status_icon(it.icon), fallback = it.label:sub(1, 3), dim = not it.up, icon = (KB.icon_cast and KB.icon_cast(it.cast) or nil),
                badge = it.up and buff_badge(it.secs) or nil, badge_color = low and C.amber or C.white, alert = low and s.pulse or nil, on = it.up })) then
            send(it.cast);
        end
    elseif (c.ws ~= nil) then
        local tp = s.player.tp or 0;
        local ready = tp >= 1000;
        local res = s.chain and s.chain.closable and XC.result_ws(s.chain.props, c.ws) or nil;
        if (ptile(dl, id, x, y, w, h, KB.XR.ws_opts({ label = c.label, glyph = c.glyph or ((c.ws == 'Myrkr') and 'myrkr' or 'star'), tone = ready and 'gold' or nil, lit = ready, fx_sc = res, icon = (KB.icon_ws and KB.icon_ws(c.ws) or nil) },
                tp, s.tp_bonus, res and KB.XR.window(s.chain, s.now) or nil, c.ws))) then
            if (ready) then KB.XR.fire(c.ws, send); else U.haptic('error'); end   -- engaged / Myrkr: /ws; not engaged on a monster: the packet, then /attack (xi_wsq)
        end
        if (res ~= nil) then   -- it would close the chain on your target: that skillchain's element, in place
            local col = XF.SC_COLOR[res] or { 140, 230, 170 };
            dl:AddRectFilled({ x + 2, y + 2 }, { x + w - 2, y + h - 2 }, rgba(col[1], col[2], col[3], 55), 4);
            XF.fx(dl, XF.FX_OF[res], x + 2, y + 2, w - 4, h - 4, s.now, 1.4);
            dl:AddRect({ x, y }, { x + w, y + h }, rgba(col[1], col[2], col[3], math.floor(170 + 85 * math.sin(s.now * 5))), 6, 0, 2);
        end
    elseif (c.chip ~= nil) then
        local it = c.chip;
        if (it.lockstyle) then
            local px, py, pw, ph = XL.place(x, y, w, h);
            if (px ~= nil) then lockstyle.tile('##ph_ls', px, py, pw, ph, { swiping = P.swiping }); end
            return false;
        end
        if (ptile(dl, it.id, x, y, w, h, { label = it.label, on = it.active, dim = it.dim })) then it.fn(); end
    end
    return false;
end

DENSE_PAGE = function (dl, i, x, y, w, rh, s)
    local gap = 3;
    local at = row(x, w, 8, gap);
    local hot = burst_names(s);
    local rows = dense_rows(i, s);
    -- A screen of its own: each row of eight as two rows of four, so a tile is wide and short.
    local dual = KB.dual ~= nil and KB.dual();
    local dh = math.floor((3 * rh + 2 * gap - 5 * 6) / 6);
    if (dual) then at = row(x, w, 4, 6); end
    for r = 1, 3 do
        for c = 1, 8 do
            local cell = rows[r] and rows[r][c] or nil;
            local tx, tw = at(c);
            local ty = y + (r - 1) * (rh + gap);
            local rh = rh;
            if (dual) then
                tx, tw = at((c - 1) % 4 + 1);
                ty = y + ((r - 1) * 2 + (c > 4 and 1 or 0)) * (dh + 6);
                rh = dh;
            end
            if (cell == nil or (cell.ma ~= nil and not U.can_cast(cell.ma))) then
                if (XL.active() and not XL.matte()) then XL.cell(); end   -- landscape: the empty cell keeps its place too
            else
                dense_cell(dl, ('##ph_d%d_%d_%d'):format(i, r, c), tx, ty, tw, rh, cell, s, hot);
            end
        end
    end
end
P.dense_rows, P.dense_cell, P.dense_hot = dense_rows, dense_cell, burst_names;   -- (layout) the page editor's tiles
return DENSE_PAGE;
end)();

-- (skygrid) SKY: the nukes as one field (xi_skygrid): element columns, tiers I..VI up the ground, the
-- area nukes above the clouds, Ancient Magic under the rock floor; CAST sends the pick. Landscape: NUKE.
P.SKY_AM1 = { 'Flare', 'Freeze', 'Tornado', 'Quake', 'Burst', 'Flood' };
P.MENU = { ['NUKE II'] = { 'Lower nukes', 'Fire III' }, AREA = { 'Area', 'Firaga III' }, ANCIENT = { 'Ancient', 'Flare' }, ['ENF·DARK'] = { 'Enfeebling, dark', 'Sleep II' },
    ABILITY = { 'Buffs, warp', 'Stoneskin' }, NUKE = { 'Nukes', 'Fire V' } };   -- (the Matte black look's buttons on MAGIC)
P.SKY_PAGES = { 'NUKE', 'NUKE II', 'AREA', 'ANCIENT' };   -- the tile nuke pages: hidden in portrait unless shown from SKY's menu
P.SKY_HIDE = { NUKE = true, ['NUKE II'] = true, AREA = true, ANCIENT = true };
P.sky_hidden = function (nm, land)
    if (land) then return nm == 'SKY'; end
    return P.SKY_HIDE[nm] == true and not (type(cfg.sky_show) == 'table' and cfg.sky_show[nm] == true);
end;
P.sky_draw = function (dl, x, y, w, rh, s)
    if (XL.on() or P.SG == nil or not P.SG.on) then page_dense(dl, 1, x, y, w, rh, s); return; end
    local burst = nil;
    if (s.burst ~= nil and s.burst.elements ~= nil) then burst = {}; for _, e in ipairs(s.burst.elements) do burst[e] = true; end end
    P.SG.draw(dl, '##ph_sky', x, y, w, rh * 3 + 6, {
        now = s.now or os.clock(), mp = (s.player and s.player.mp) or 0, free = s.buffs ~= nil and s.buffs[ST.manafont] ~= nil,
        burst = burst, swiping = P.swiping,
        spell = function (el, layer, tier)
            if (layer == 'g') then return LINES[el].name .. TIER[tier]; end
            if (layer == 's') then return (tier >= 4) and LINES[el].ja[2] or (GA[el].name .. TIER[tier]); end
            return (tier >= 2) and LINES[el].am[2] or P.SKY_AM1[el];
        end,
        info = function (name)
            local sid = U.spell_id(name);
            return U.can_cast(name) and true or false, sid and spell_cd(sid) or 0, sid and spell_cost(sid) or nil;
        end,
        cast = function (name) send(('/ma "%s" <t>'):format(name)); end,
        refuse = function () if (U.haptic ~= nil) then U.haptic('error'); end end,
        icon = function (name) return KB.icon_ma and KB.icon_ma(name) or nil; end,
        menu = { title = 'Show nuke pages', items = (function ()
            local t = {};
            for _, nm in ipairs(P.SKY_PAGES) do
                t[#t + 1] = { label = nm, on = type(cfg.sky_show) == 'table' and cfg.sky_show[nm] == true,
                    toggle = function ()
                        if (type(cfg.sky_show) ~= 'table') then cfg.sky_show = {}; end
                        cfg.sky_show[nm] = not cfg.sky_show[nm];
                        settings.save();
                    end };
            end
            return t;
        end)() },
    });
end;

-- (layout) one cell of a page laid out in the page editor (xi_layout): archmage's own tiles; an editor tile (fixed / smart) the band's
P.ly_cell = function (dl, id, x, y, w, h, cell, s)
    if (cell == nil or (cell.ma ~= nil and not U.can_cast(cell.ma))) then if (XL.active() and not XL.matte()) then XL.cell(); end return; end
    if (cell.t ~= nil) then   -- an editor tile (fixed / smart): archmage's own look for spells and WS
        if (cell.t == 'ma') then cell = { ma = cell.n };
        elseif (cell.t == 'ws') then cell = { ws = cell.n, label = cell.n };
        else
            local kst = { tp = (s.player and s.player.tp) or 0, tp_bonus = s.tp_bonus, buffs = s.buffs or {}, chain = s.chain, now = s.now or os.clock(), pulse = s.pulse or 0, items = {} };
            KB.spec_tile(dl, id, x, y, w, h, cell, kst); return;
        end
    end
    P.dense_cell(dl, id, x, y, w, h, cell, s, P.dense_hot(s));
end;

local function page_gear(dl, x, y, w, rh, s)
    local fs = imgui.GetFontSize();
    local lw = 42;
    local function chips(yy, title, list)
        skin.text(dl, x, yy + math.floor((rh - fs) / 2), C.dim, title);
        local at = row(x + lw, w - lw, #list, 4);
        for i, it in ipairs(list) do
            local tx, tw = at(i);
            if (it.tile ~= nil) then it.tile(tx, yy, tw, rh);
            elseif (ptile(dl, it.id, tx, yy, tw, rh, { label = it.label, on = it.active, dim = it.dim })) then it.fn(); end
        end
    end
    local staff = {};
    for i = 1, 5 do staff[#staff + 1] = stance_chip(STANCES[i]); end
    chips(y, 'Staff', staff);
    chips(y + rh + 4, 'Nuke', {
        -- burst gear goes on by itself for the window: lit while it is on, nothing to press
        { id = '##ph_mb', label = 'Auto burst', active = lac.mb, fn = function () msg('Burst gear goes on by itself while a burst window is open.'); end },
        { id = '##ph_note', label = 'Notes', active = lac.notify, fn = function () lac_send('notify ' .. (lac.notify and 'off' or 'on')); end },
        { id = '##ph_occ', label = 'Occult', active = lac.occult, fn = function () lac_send('occult ' .. (lac.occult and 'off' or 'on')); end },
        { id = '##ph_spa', label = 'Spaekona', active = lac.spaekona, fn = function () lac_send('spaekona ' .. (lac.spaekona and 'off' or 'on')); end },
        -- Lockstyle (steadyform's, shared by every band): tap locks now, hold picks the set
        lockstyle ~= nil and { id = '##ph_ls', tile = function (tx, ty, tw, th) local px, py, pw, ph = XL.place(tx, ty, tw, th); if (px ~= nil) then lockstyle.tile('##ph_ls', px, py, pw, ph, { swiping = P.swiping }); end end } or nil,
    });
    local other = {
        { id = '##ph_rel', label = 'Relic MB', active = lac.relicmb, fn = function () lac_send('relicmb ' .. (lac.relicmb and 'off' or 'on')); end },
        { id = '##ph_dt', label = 'DT', active = lac.dt, fn = function () lac_send('dt ' .. (lac.dt and 'off' or 'on')); end },
        { id = '##ph_mwk', label = 'MW Kaumo', active = cfg.mw_kaumo, fn = function () cfg.mw_kaumo = not cfg.mw_kaumo; settings.save(); end },
    };
    for i = 6, #STANCES do other[#other + 1] = stance_chip(STANCES[i]); end
    other[#other + 1] = { id = '##ph_sets', label = 'Gear Sets', active = true, fn = function () editor_open(); end };
    chips(y + 2 * (rh + 4), 'Other', other);
end


---------------------------------------------------------------------------
-- Phone: Gear Sets, a full view over the game (xi.panel.expand) from the Gear
-- page. The sets come from LuAshitacast as it has them (BLM.lua's phone hook
-- writes BLM_phone_dump.lua on /lac fwd phonesets dump); a set saved here goes
-- to BLM_phone_sets.lua and replaces the one of the same name; Revert drops it.
---------------------------------------------------------------------------
local SLOT_ORDER = { 'Main', 'Sub', 'Range', 'Ammo', 'Head', 'Neck', 'Ear1', 'Ear2', 'Body', 'Hands', 'Ring1', 'Ring2', 'Back', 'Waist', 'Legs', 'Feet' };
local SLOT_BIT = {
    Main = 0x1, Sub = 0x2, Range = 0x4, Ammo = 0x8, Head = 0x10, Body = 0x20, Hands = 0x40, Legs = 0x80, Feet = 0x100,
    Neck = 0x200, Waist = 0x400, Ear1 = 0x1800, Ear2 = 0x1800, Ring1 = 0x6000, Ring2 = 0x6000, Back = 0x8000,
};
local BAGS = { { 0, 'Inv' }, { 8, 'W1' }, { 10, 'W2' }, { 11, 'W3' }, { 12, 'W4' }, { 13, 'W5' }, { 14, 'W6' }, { 15, 'W7' }, { 16, 'W8' } };
local SET_FIRST = { 'Idle', 'DT', 'Engaged', 'Precast', 'Nuke', 'Burst', 'Occult', 'Spaekona', 'Impact', 'Dark', 'Aspir', 'Enfeebling', 'Stun', 'Myrkr', 'WS' };
local SET_BASE = { Burst = 'Nuke', BurstRelic = 'Nuke', Occult = 'Nuke', Spaekona = 'Nuke', Obi = 'Nuke', Orpheus = 'Nuke', ImpactBurst = 'Impact',
    DT = 'Idle', RefreshIdle = 'Idle', EngagedKraken = 'Engaged', EngagedDW = 'Engaged', Aspir = 'Dark', Stun = 'Precast', Utsusemi = 'Precast' };

local E = { open = false, dump = nil, wait = nil, set = nil, edit = nil, slot = 'Head', drag = nil, items = nil, items_for = nil,
    scroll = 0, msg = nil, msg_at = 0, rects = {}, armed = nil };

local function lac_dir()
    local party = AshitaCore:GetMemoryManager():GetParty();
    return ('%sconfig\\addons\\luashitacast\\%s_%u\\'):format(AshitaCore:GetInstallPath(), party:GetMemberName(0) or '', my_id() or 0);
end

local function load_lua(path)
    if (not ashita.fs.exists(path)) then return nil; end
    local f = loadfile(path);
    if (f == nil) then return nil; end
    local ok, t = pcall(f);
    return ok and type(t) == 'table' and t or nil;
end

local function ser(v, out)
    local t = type(v);
    if (t == 'string') then out[#out + 1] = ('%q'):format(v);
    elseif (t == 'number' or t == 'boolean') then out[#out + 1] = tostring(v);
    elseif (t == 'table') then
        out[#out + 1] = '{ ';
        for k, x in pairs(v) do
            if (type(k) == 'string') then out[#out + 1] = ('[%q] = '):format(k); else out[#out + 1] = ('[%d] = '):format(k); end
            ser(x, out);
            out[#out + 1] = ', ';
        end
        out[#out + 1] = '}';
    else out[#out + 1] = 'nil'; end
end

local function item_label(it)
    if (type(it) == 'table') then return it.Name; end
    return it;
end

local name_ids = {};
local function item_id_of(name)
    if (name == nil or name == '' or name == 'remove' or name == 'displaced') then return nil; end
    local id = name_ids[name];
    if (id == nil) then
        id = false;
        local ok, it = pcall(function () return AshitaCore:GetResourceManager():GetItemByName(name, 0); end);
        if (ok and it ~= nil and it.Id ~= nil and it.Id > 0) then id = it.Id; end
        name_ids[name] = id;
    end
    return id or nil;
end

local function editor_message(text) E.msg, E.msg_at = text, os.clock(); end

local function editor_refresh()
    send('/lac fwd phonesets dump');
    E.wait = os.clock() + 1.0;
end

editor_open = function ()
    E.open = true;
    xi.panel.expand(true);
    editor_refresh();
end

local function editor_close()
    E.open, E.drag, E.edit = false, nil, nil;
    xi.panel.expand(false);
end

-- The set names in a friendly order: the usual ones first, the rest by name
local function set_names()
    local list, seen = {}, {};
    local sets = E.dump and E.dump.sets or {};
    for _, n in ipairs(SET_FIRST) do if (sets[n] ~= nil) then list[#list + 1] = n; seen[n] = true; end end
    local rest = {};
    for n in pairs(sets) do if (not seen[n]) then rest[#rest + 1] = n; end end
    table.sort(rest);
    for _, n in ipairs(rest) do list[#list + 1] = n; end
    return list;
end

local function pick_set(name)
    E.set = name;
    E.edit = {};
    for slot, it in pairs(E.dump.sets[name] or {}) do E.edit[slot] = it; end
    E.dirty = false;
end

-- What you own that fits a slot and a Black Mage can wear: name, id, bag, count
local function owned_for(slot)
    if (E.items_for == slot and E.items ~= nil) then return E.items; end
    local inv = AshitaCore:GetMemoryManager():GetInventory();
    local res = AshitaCore:GetResourceManager();
    local bit_need = SLOT_BIT[slot] or 0;
    local list, seen = {}, {};
    for _, bag in ipairs(BAGS) do
        local max = inv:GetContainerCountMax(bag[1]) or 0;
        for i = 1, max do
            local e = inv:GetContainerItem(bag[1], i);
            if (e ~= nil and e.Id ~= nil and e.Id > 0 and e.Id ~= 65535) then
                local it = res:GetItemById(e.Id);
                if (it ~= nil and bit.band(it.Slots or 0, bit_need) ~= 0 and bit.band(it.Jobs or 0, 0x10) ~= 0) then
                    local name = clean(it.Name[1]) or ('#' .. e.Id);
                    if (not seen[name]) then
                        seen[name] = true;
                        list[#list + 1] = { name = name, id = e.Id, bag = bag[2], level = it.Level or 0 };
                    end
                end
            end
        end
    end
    table.sort(list, function (a, b) if (a.level ~= b.level) then return a.level > b.level; end return a.name < b.name; end);
    E.items, E.items_for = list, slot;
    return list;
end

local function write_phone(sets)
    local out = { 'return ' };
    ser(sets, out);
    local f = io.open(lac_dir() .. 'BLM_phone_sets.lua', 'w');
    if (f == nil) then return false; end
    f:write(table.concat(out));
    f:write('\n');
    f:close();
    return true;
end

local function editor_save()
    local phone = load_lua(lac_dir() .. 'BLM_phone_sets.lua') or {};
    phone[E.set] = E.edit;
    if (write_phone(phone)) then
        send('/lac fwd phonesets reload');
        editor_message(('Saved %s. LuAshitacast uses it now.'):format(E.set));
        E.dirty = false;
        E.wait = os.clock() + 1.0;
    else
        editor_message('Could not write BLM_phone_sets.lua.');
    end
end

local function editor_revert()
    local phone = load_lua(lac_dir() .. 'BLM_phone_sets.lua') or {};
    phone[E.set] = nil;
    write_phone(phone);
    send('/lac fwd phonesets reload');
    editor_message(('%s is back as BLM.lua has it.'):format(E.set));
    E.wait, E.revert_pick = os.clock() + 1.0, E.set;
end

local function editor_try_on()
    local args = {};
    for _, slot in ipairs(SLOT_ORDER) do
        local name = item_label(E.edit[slot]);
        if (name ~= nil and name ~= 'displaced') then args[#args + 1] = ('%s "%s"'):format(slot:lower(), name); end
    end
    if (#args > 0) then send('/lac equip ' .. table.concat(args, ' ')); end
    editor_message('Trying on ' .. E.set .. ' (until the next swap).');
end

-- An icon square: the item's own picture, or its name when the game has none
local function item_square(dl, x, y, sz, name, id, faint)
    dl:AddRectFilled({ x, y }, { x + sz, y + sz }, rgba(8, 12, 34, 255), 5);
    local ref = id and skin.item_icon(id) or nil;
    if (ref ~= nil) then
        local pad = math.floor(sz * 0.1);
        skin.image(dl, ref, x + pad, y + pad, sz - pad * 2, sz - pad * 2, faint and rgba(255, 255, 255, 110) or nil);
    elseif (name ~= nil) then
        skin.text_center(dl, x, y + sz / 2 - imgui.GetFontSize() / 2, sz, faint and C.faint or C.white, skin.fit(name, sz - 4));
    end
end

local function in_rect(r, mx, my) return r ~= nil and mx >= r[1] and mx <= r[1] + r[3] and my >= r[2] and my <= r[2] + r[4]; end

local function editor_draw(w, h, s)
    local dl = imgui.GetWindowDrawList();
    local x0, y0 = v2(imgui.GetCursorScreenPos());
    local fs = imgui.GetFontSize();
    local mx, my = v2(imgui.GetMousePos());

    -- the dump, after a refresh asked for it
    if (E.wait ~= nil and os.clock() >= E.wait) then
        E.wait = nil;
        local d = load_lua(lac_dir() .. 'BLM_phone_dump.lua');
        if (d ~= nil and type(d.sets) == 'table') then
            E.dump = d;
            local want = E.revert_pick or E.set;
            E.revert_pick = nil;
            if (want == nil or d.sets[want] == nil) then want = set_names()[1]; end
            if (want ~= nil and (E.edit == nil or not E.dirty or E.set ~= want)) then pick_set(want); end
        else
            editor_message('No sets yet: is LuAshitacast loaded with BLM.lua (and its phone hook)?');
        end
    end

    -- header
    skin.text(dl, x0, y0 + 4, C.gold, 'GEAR SETS');
    skin.text(dl, x0 + skin.text_w('GEAR SETS') + 10, y0 + 4, C.faint, 'BLM.lua');
    if (ptile(dl, '##ge_done', x0 + w - 70, y0, 70, fs + 10, { label = 'Done', on = true })) then editor_close(); return; end
    local y = y0 + fs + 16;
    if (E.dump == nil) then
        skin.text(dl, x0, y, C.dim, E.msg or 'Reading your sets...');
        return;
    end

    -- the sets: a row of chips you drag sideways
    local names = set_names();
    local ch = fs + 12;
    local row_y = y;
    if (imgui.IsMouseDown(0) and E.scroll_from ~= nil) then
        local dx = v2(imgui.GetMouseDragDelta(0, 0));
        E.scroll = math.min(0, E.scroll_from + dx);
    end
    if (imgui.IsMouseClicked(0) and my >= row_y and my <= row_y + ch) then E.scroll_from = E.scroll; end
    if (not imgui.IsMouseDown(0)) then E.scroll_from = nil; end
    local cx = x0 + E.scroll;
    imgui.PushClipRect({ x0, row_y }, { x0 + w, row_y + ch }, true);
    for i, n in ipairs(names) do
        local cw = skin.text_w(n) + 20;
        local phone = E.dump.phone and E.dump.phone[n];
        if (cx + cw > x0 - 4 and cx < x0 + w + 4) then
            if (ptile(dl, '##ge_set' .. i, math.floor(cx), row_y, math.floor(cw), ch, { label = n, tone = (n == E.set) and 'gold' or nil })
                    and math.abs(v2(imgui.GetMouseDragDelta(0, 0))) <= 8) then
                if (not E.dirty or E.set == n or (E.armed == n and os.clock() - (E.armed_at or 0) < 3)) then
                    pick_set(n);
                    E.armed = nil;
                else
                    E.armed, E.armed_at = n, os.clock();
                    editor_message(('Unsaved changes in %s: tap %s again to drop them.'):format(E.set, n));
                end
            end
            if (phone) then dl:AddCircleFilled({ cx + cw - 6, row_y + 6 }, 3, rgba(126, 224, 176, 255)); end
        end
        cx = cx + cw + 5;
    end
    imgui.PopClipRect();
    y = row_y + ch + 8;

    -- the 16 slots, the game's order, and the chosen slot's item beside them
    local sz = math.floor(math.min(54, (w * 0.5 - 18) / 4, (h - (y - y0) - fs * 4 - 90) / 4));
    local gap = 6;
    local base_name = SET_BASE[E.set or ''];
    local base = base_name and E.dump.sets[base_name] or nil;
    E.rects = {};
    for i, slot in ipairs(SLOT_ORDER) do
        local col, rowi = (i - 1) % 4, math.floor((i - 1) / 4);
        local sx, sy = x0 + col * (sz + gap), y + rowi * (sz + gap);
        local own = E.edit[slot];
        local inh = own == nil and base ~= nil and base[slot] or nil;
        local name = item_label(own or inh);
        imgui.SetCursorScreenPos({ sx, sy });
        if (imgui.InvisibleButton('##ge_slot' .. i, { sz, sz }) and E.drag == nil) then
            if (E.pick ~= nil) then
                local it = AshitaCore:GetResourceManager():GetItemById(E.pick.id);
                if (it ~= nil and bit.band(SLOT_BIT[slot] or 0, it.Slots or 0) ~= 0) then
                    E.edit[slot] = E.pick.name; E.dirty = true;
                else
                    editor_message(E.pick.name .. ' does not go in ' .. slot .. '.');
                end
                E.pick = nil;
            end
            E.slot = slot;
        end
        item_square(dl, sx, sy, sz, name, item_id_of(name), own == nil);
        local sel = E.slot == slot;
        local hot = E.drag ~= nil and in_rect({ sx, sy, sz, sz }, mx, my);
        dl:AddRect({ sx, sy }, { sx + sz, sy + sz }, (sel or hot) and rgba(255, 207, 107, 255) or skin.with_alpha(own and { 124, 143, 204 } or { 74, 90, 140 }, 255), 5, 0, (sel or hot) and 2 or 1);
        imgui.SetWindowFontScale(0.45);
        skin.text(dl, sx + 3, sy + 2, C.faint, slot:upper());
        imgui.SetWindowFontScale(0.62);
        E.rects[slot] = { sx, sy, sz, sz };
    end
    local gx = x0 + 4 * (sz + gap) + 6;
    local gw = w - (gx - x0);
    local gh = 4 * (sz + gap) - gap;
    dl:AddRectFilled({ gx, y }, { gx + gw, y + gh }, rgba(6, 10, 28, 150), 8);
    local own = E.edit[E.slot];
    local inh = own == nil and base ~= nil and base[E.slot] or nil;
    local cur = item_label(own or inh);
    skin.text(dl, gx + 8, y + 6, C.faint, ('%s  %s'):format(E.slot:upper(), own and ('set by ' .. E.set) or (inh and ('from ' .. base_name) or 'empty')));
    if (cur ~= nil) then
        item_square(dl, gx + 8, y + fs + 12, 36, cur, item_id_of(cur), own == nil);
        skin.text(dl, gx + 52, y + fs + 20, C.white, skin.fit(cur, gw - 60));
        local aug = type(own or inh) == 'table' and (own or inh).Augment or nil;
        if (aug ~= nil) then
            skin.text(dl, gx + 52, y + fs * 2 + 22, C.cyan, skin.fit(type(aug) == 'table' and table.concat(aug, ', ') or tostring(aug), gw - 60));
        end
    end
    local by = y + gh - (fs + 10) * 2 - 4;
    local half = math.floor((gw - 22) / 2);
    if (ptile(dl, '##ge_clear', gx + 8, by, half, fs + 10, { label = base_name and ('Use ' .. base_name .. '\'s') or 'Clear slot' })) then
        E.edit[E.slot] = nil; E.dirty = true;
    end
    if (ptile(dl, '##ge_try', gx + 14 + half, by, half, fs + 10, { label = 'Try on' })) then editor_try_on(); end
    by = by + fs + 14;
    if (ptile(dl, '##ge_revert', gx + 8, by, half, fs + 10, { label = 'Revert', dim = not (E.dump.phone and E.dump.phone[E.set]) })) then
        if (E.dump.phone and E.dump.phone[E.set]) then editor_revert(); end
    end
    if (ptile(dl, '##ge_save', gx + 14 + half, by, half, fs + 10, { label = E.dirty and 'Save *' or 'Save', tone = 'gold' })) then editor_save(); end
    y = y + gh + 10;

    -- what you own for the chosen slot: drag one onto a slot, or tap it then a slot
    skin.text(dl, x0, y, C.gold, E.slot:upper() .. ' · YOURS');
    if (E.msg ~= nil and os.clock() - E.msg_at < 5) then skin.text_right(dl, x0 + w, y, C.green, E.msg); end
    y = y + fs + 6;
    local items = owned_for(E.slot);
    local isz = 42;
    local per = math.max(1, math.floor((w + 6) / (isz + 6)));
    local rows = math.max(1, math.floor((h - (y - y0) - 4) / (isz + 6)));
    for i, it in ipairs(items) do
        if (i > per * rows) then break; end
        local col, rowi = (i - 1) % per, math.floor((i - 1) / per);
        local ix, iy = x0 + col * (isz + 6), y + rowi * (isz + 6);
        imgui.SetCursorScreenPos({ ix, iy });
        imgui.InvisibleButton('##ge_it' .. i, { isz, isz });
        if (imgui.IsItemActive() and E.drag == nil) then
            local ddx, ddy = v2(imgui.GetMouseDragDelta(0, 0));
            if (math.abs(ddx) + math.abs(ddy) > 10) then E.drag = it; end
        end
        if (imgui.IsItemDeactivated() and E.drag == nil) then E.pick = it; editor_message('Now tap a slot for ' .. it.name .. '.'); end
        item_square(dl, ix, iy, isz, it.name, it.id, false);
        local picked = E.pick ~= nil and E.pick.name == it.name;
        dl:AddRect({ ix, iy }, { ix + isz, iy + isz }, picked and rgba(255, 207, 107, 255) or rgba(86, 102, 156, 255), 5, 0, picked and 2 or 1);
        imgui.SetWindowFontScale(0.45);
        skin.text_right(dl, ix + isz - 2, iy + isz - imgui.GetFontSize() - 1, C.dim, it.bag);
        imgui.SetWindowFontScale(0.62);
    end
    if (#items == 0) then skin.text(dl, x0, y, C.faint, 'Nothing you carry fits this slot.'); end

    -- a drag in flight: the icon under the finger; let go over a slot to put it there
    if (E.drag ~= nil) then
        item_square(dl, mx - 22, my - 22, 44, E.drag.name, E.drag.id, false);
        dl:AddRect({ mx - 22, my - 22 }, { mx + 22, my + 22 }, rgba(255, 207, 107, 255), 6, 0, 2);
        if (not imgui.IsMouseDown(0)) then
            for slot, r in pairs(E.rects) do
                if (in_rect(r, mx, my)) then
                    local fits = bit.band(SLOT_BIT[slot] or 0, (AshitaCore:GetResourceManager():GetItemById(E.drag.id) or {}).Slots or 0) ~= 0;
                    if (fits) then
                        E.edit[slot] = E.drag.name; E.dirty = true; E.slot = slot;
                    else
                        editor_message(E.drag.name .. ' does not go in ' .. slot .. '.');
                    end
                end
            end
            E.drag = nil;
        end
    end
end

local function phone_draw(w, h)
    local s = state.phone_s;
    imgui.SetWindowFontScale(0.62);
    if (s == nil) then
        imgui.TextDisabled('Archmage: waiting for the game.');
        return;
    end
    if (not E.open and KB.level_page(w, h, 'BLM')) then return; end   -- leveling: only what works now (xi_usable)
    if (P.ly_base == nil) then   -- (layout) the band's pages for the page editor, built once
        P.ly_base = {};
        for i, nm in ipairs(PAGES) do
            P.ly_base[i] = { name = nm, cols = 8,
                rows = { function (s) return P.dense_rows(i, s)[1]; end, function (s) return P.dense_rows(i, s)[2]; end, function (s) return P.dense_rows(i, s)[3]; end },
                draw = function (dl, px, y, w, rh, s) page_dense(dl, i, px, y, w, rh, s); end };
        end
        if (P.SG ~= nil) then table.insert(P.ly_base, 1, { name = 'SKY', draw = function (dl, px, y, w, rh, s) P.sky_draw(dl, px, y, w, rh, s); end }); end   -- (skygrid)
    end
    local ok, err = pcall(function ()
        local dl = imgui.GetWindowDrawList();
        local x, y = v2(imgui.GetCursorScreenPos());
        if (E.open) then -- the gear editor, over the game
            P.swiping = false;
            editor_draw(w, h, s);
            return;
        end
        if (KB.LY ~= nil and KB.LY.editing) then   -- (layout) the page editor, over the band
            local okE, errE = pcall(KB.LY.draw_editor, KB, w, h, s, P.ly_base);
            if (not okE) then KB.LY.editing = false; msg('page editor: ' .. tostring(errE)); end
            return;
        end
        local pages = P.ly_base;   -- (layout) your layout of the pages (order, hidden, tiles), else the band's
        if (KB.LY ~= nil) then
            local okL, lp = pcall(KB.LY.pages, KB, P.ly_base, s, { cols = 8, cell_draw = P.ly_cell, P = P, shown = function () return P.shown; end });
            if (okL and type(lp) == 'table' and #lp > 0) then pages = lp; end
        end
        if (P.SG ~= nil) then   -- (skygrid) landscape: no SKY (its fans keep NUKE); portrait: the nuke pages you hid
            local land0 = XL.on();
            local f = {}; for _, q in ipairs(pages) do if (not P.sky_hidden(q.name, land0 or KB.matte())) then f[#f + 1] = q; end end
            if (#f > 0) then pages = f; end
        end
        if (P.page > #pages) then P.page = 1; end
        if (KB.matte()) then   -- the Matte black look (xi_matte): the five tabs (xi_tabs), its own pages in them
            local c = s.chain;
            local win = c and KB.XR.window(c, s.now) or nil;
            local wc = win and KB.XR.col(win, XF.SC_COLOR[c.props[1]] or C.green) or nil;
            local o = { tp = s.player.tp or 0, tp_bonus = s.tp_bonus, chain = c, win = win, win_color = wc,
                on_name = KB.LY ~= nil and function () KB.LY.hold_name(KB); end or nil };
            if (win ~= nil) then o.note, o.note_color = KB.XR.note(c, s.now, wc); end
            -- its first page is FIGHT, GEAR goes with the items, the others open from MAGIC
            local own = { menus = {} };
            for _, q in ipairs(pages) do
                local function draw(dl, px, y, w, rh) q.draw(dl, px, y, w, rh, state.phone_s); end
                if (q.name == 'GEAR') then own.gear = draw;
                elseif (own.fight == nil and q.name ~= 'ABILITY') then own.fight = draw;
                else own.menus[#own.menus + 1] = { name = q.name, label = P.MENU[q.name] and P.MENU[q.name][1], pic = P.MENU[q.name] and P.MENU[q.name][2], draw = draw }; end
            end
            if (KB.own_tabs(w, h, 'BLM', P, own, o)) then return; end
        end
        -- a swipe across the band changes page; it never counts as a tap. The pages sit side by side:
        -- the finger drags them, the neighbour comes in beside, and let go they slide home (P.off eases
        -- to 0 each frame); past 50 the next page is home.
        local dx = 0;
        local held = imgui.IsMouseDown(0);
        if (held or imgui.IsMouseReleased(0)) then dx = v2(imgui.GetMouseDragDelta(0, 0)); end
        if (P.SG ~= nil and P.SG.filter_dx ~= nil) then dx = P.SG.filter_dx(dx); end   -- (skygrid) a drag on the field picks; a flick swipes
        P.swiping = math.abs(dx) > 22;
        local span = w + 12;
        if (imgui.IsMouseReleased(0) and math.abs(dx) > 50) then
            P.page = ((P.page - 1 + (dx < 0 and 1 or -1)) % #pages) + 1;
            P.off = dx - (dx > 0 and 22 or -22) + (dx < 0 and span or -span); -- the new page from where it was
        elseif (held and P.swiping) then
            P.off = dx - (dx > 0 and 22 or -22);   -- follows the finger past the tap slop
        elseif (imgui.IsMouseReleased(0)) then
            P.off = P.swiping and (dx - (dx > 0 and 22 or -22)) or (P.off or 0);
        else
            P.off = (P.off or 0) * 0.72;
            if (math.abs(P.off) < 0.5) then P.off = 0; end
        end
        local fsub = KB.fan_step(P, #pages, dx);   -- (fan paging) landscape's fans: the page's tens
        local npg, cpg = #pages, P.page;
        if (fsub ~= nil) then npg, cpg = KB.fan_dots(P, #pages); end
        local land = XL.on();
        if (land) then imgui.SetWindowFontScale(XL.FONT); end   -- landscape's narrow tiles
        local avail;
        if (land) then   -- landscape: the bar (dots, TP and its bonus) and a 4 by 4 page; no header strip
            y = XL.bar(dl, x, y, w, npg, cpg, (s.player and s.player.tp) or 0, s.tp_bonus, s.chain and KB.XR.chain_info(s.chain, s.now, XF.SC_COLOR[s.chain.props[1]] or C.green) or nil);
            avail = h - XL.BAR - 2;
        else
            y = phone_header(dl, x, y, w, s, pages);
            avail = h - (imgui.GetFontSize() + 4) - 2;
        end
        if (not land and KB.equip ~= nil) then w = KB.equip(dl, x, y, w, avail); end   -- worn gear: stays while the pages swipe
        local rh = math.max(20, math.floor((avail - 6) / 3));
        local function draw_page(i, px)
            imgui.PushID('ph_page' .. i);
            if (land) then XL.begin(px, y, w, avail, i, fsub); end
            pages[i].draw(dl, px, y, w, rh, s);   -- every page an even 8 by 3 (Onzozo: no menus, no big buttons); (layout) as laid out
            XL.finish();
            imgui.PopID();
        end
        -- a skillchain never takes the band over: the burst is the nodules over the game (below)
        local off = math.floor(P.off or 0);
        imgui.PushClipRect({ x - 2, y - 2 }, { x + w + 2, y + avail + 2 }, true);
        draw_page(P.page, x + off);
        if (off < 0) then draw_page(P.page % #pages + 1, x + off + span); end
        if (off > 0) then draw_page((P.page - 2) % #pages + 1, x + off - span); end
        imgui.PopClipRect();
        imgui.SetCursorScreenPos({ x, y });
        imgui.Dummy({ w, 1 });
    end);
    if (not ok) then imgui.TextColored({ 1, 0.5, 0.4, 1 }, 'archmage: ' .. tostring(err)); end
end

-- The page while you are a Black Mage
local function phone_sync(blm)
    if (not PHONE) then return; end
    if (blm and not P.shown) then
        P.shown = xi.panel.page('BLM', phone_draw, 5) and true or false;
    elseif (not blm and P.shown) then
        xi.panel.remove('BLM');
        P.shown = false;
    end
end
if (PHONE) then ui.open[1] = false; end

ashita.events.register('d3d_present', 'archmage_present', function ()
    if (my_id() == 0) then return; end   -- not logged in

    local now = os.clock();
    local pm = AshitaCore:GetMemoryManager():GetPlayer();
    local job = pm:GetMainJob();
    if (job ~= state.last_job) then
        -- Job change: the profile reloads with its defaults.
        if (state.last_job ~= 0) then reset_lac(); else state.lac_due = os.clock() + 2; end
        state.last_job = job;
    end
    if (state.lac_due ~= nil and os.clock() >= state.lac_due) then
        if (job == JOB_BLM) then pcall(reapply_lac); else state.lac_due = nil; end
    end
    phone_sync(job == JOB_BLM);
    if (job ~= JOB_BLM) then return; end

    if (ui.pending ~= nil and now >= ui.pending.at) then
        send(ui.pending.command);
        ui.pending = nil;
    end

    if (now - state.scan_at >= 0.2) then
        state.scan_at = now;
        pcall(scan, now);
    end

    local party = AshitaCore:GetMemoryManager():GetParty();
    local s = {
        now = now,
        pulse = 0.5 + 0.5 * math.sin(now * 8),
        buffs = read_buffs(),
        recast = state.recast,
        engaged = is_engaged(),
        target = target_info(),
        player = {
            hpp = party:GetMemberHPPercent(0) or 0,
            mpp = party:GetMemberMPPercent(0) or 0,
            mp = party:GetMemberMP(0) or 0,
            mp_max = pm:GetMPMax() or 0,
            tp = party:GetMemberTP(0) or 0,
        },
    };
    s.melee = (STANCE_OF[lac.stance] ~= nil and STANCE_OF[lac.stance].melee) or state.main == 'Kraken Club' or state.sub == 'Kraken Club';
    s.burst = active_burst(s);
    -- the chain on your target for the WS closers, and the weapons' TP bonus (xi_tp)
    for id, c in pairs(CHAINS) do if (s.now >= c.till) then CHAINS[id] = nil; end end
    s.chain = s.target and CHAINS[s.target.id] or nil;
    if (s.chain ~= nil) then s.chain.closable = s.now >= (s.chain.at or 0); end
    s.tp_bonus = XT.bonus(item_name(equipped(0)), item_name(equipped(1)), item_name(equipped(2)), true);
    -- magic burst nodules (xi_burst) with archmage's own picks: the highest ready tier per element
    -- (capped in settings), the -ja when offered, ready ones first. Auto MB keeps the gear.
    if (PHONE) then pcall(function ()
        local items = nil;
        if (s.burst ~= nil) then
            items = {};
            for i, nk in ipairs(burst_nukes(s.burst)) do
                if (i > 6) then break; end
                local base, tier = nk.name:match('^(.-)%s+([IVX]+)$');
                if (base == nil) then base, tier = nk.name, nk.ja and '-ja' or ''; end
                items[#items + 1] = { name = short_nuke(base), tier = tier, el = nk.el, cd = nk.cd or 0, spell = nk.name,
                    tap = function (it) send(('/ma "%s" <t>'):format(it.spell)); end };
            end
            if (#items == 0) then items = nil; end
        end
        NODULES:draw(items ~= nil, items, { pulse = s.pulse, refuse = function () U.haptic('error'); end, on_error = function (e) msg('burst nodules: ' .. e); end,
            win = (items ~= nil and s.burst.till ~= nil) and { left = s.burst.till - s.now, span = s.burst.till - (s.burst.hit or s.burst.at or s.now) } or nil });   -- the burst window's time left
    end); end
    auto_mb_tick(s);
    alerts(s);
    state.phone_s = s; -- the phone's band draws from it (phone_draw)

    if (not ui.open[1]) then
        if (cfg.visible) then cfg.visible = false; settings.save(); end
        return;
    end
    if (not cfg.visible) then cfg.visible = true; settings.save(); end
    if (ui.error ~= nil) then return; end

    if (ui.want_pos ~= nil) then
        imgui.SetNextWindowPos(ui.want_pos, ImGuiCond_Always);
        ui.want_pos = nil;
    elseif (not ui.pos_set) then
        imgui.SetNextWindowPos({ cfg.window_x, cfg.window_y }, ImGuiCond_FirstUseEver);
    end
    ui.pos_set = true;

    imgui.PushStyleColor(ImGuiCol_WindowBg, { 0, 0, 0, 0 });
    imgui.PushStyleColor(ImGuiCol_Border, { 0, 0, 0, 0 });
    imgui.PushStyleVar(ImGuiStyleVar_WindowPadding, { 15, 14 });
    imgui.PushStyleVar(ImGuiStyleVar_WindowBorderSize, 0);
    local flags = bit.bor(ImGuiWindowFlags_NoTitleBar, ImGuiWindowFlags_AlwaysAutoResize, ImGuiWindowFlags_NoScrollbar,
        ImGuiWindowFlags_NoCollapse, ImGuiWindowFlags_NoFocusOnAppearing, ImGuiWindowFlags_NoNav);
    if (imgui.Begin('Archmage##rinna', ui.open, flags)) then
        local ok, err = pcall(draw_window, s);
        if (not ok) then
            ui.error = tostring(err);
            warn('Draw error, window disabled: ' .. ui.error);
            warn('Fix or report it, then /blm retry.');
        end
    end
    imgui.End();
    imgui.PopStyleVar(2);
    imgui.PopStyleColor(2);
end);

KB.own_shown = function () return P.shown ~= nil and P.shown ~= false; end   -- (/bands answers in the band on screen)
