--[[
  bardband -- the phone band for Rinna's Bard. Sibling of archmage (BLM) and
  meleeband: same three-row band above XI on Anything's touch pad, same
  swipeable pages, same crystal tiles.

  Pages (swipe across the band; tap the page name for the first page):
    SONGS   row 1: the party. One chip per member: a pip per song of yours on
                   them, time to their first song running out. Gold = missing
                   songs. Tap a chip to sing on that member with Pianissimo:
                   rows 2-3 become "sing this on <name>".
            row 2: song sets. One tap sings the whole set in order (its own songs
                   on Daurdabla first to open slots, then again without it).
            row 3: the go-to tile (the next thing worth doing), the Harp mode
                   (auto / on / off), NiTro, Marcato, Soul Voice, Clarion Call.
    SING    every buff song by itself (on the party, or on the picked member)
    FIGHT   weapon skills of the weapon in hand, enemy songs, abilities
    GEAR    weapon stances of the LuAshitacast profile, song settings

  What it tracks: every song of yours that lands (action packets), on every
  member. Your own songs take their time left from the game's status timers,
  and everyone hit by the same cast shares that time. Songs sung on one member
  (Pianissimo) take the time learned from your own casts of that song. A song
  a party member no longer shows (party status icons) is dropped.

  Nothing here sings by itself: a set or a go-to is one tap, then it runs the
  queue; a tap on the go-to tile stops it.

  Needs the BRD LuAshitacast profile that takes "/lac fwd extrasongs on|off".

  Commands: /bardband (or /bb)
    /bb sets                          list the song sets
    /bb set <Name> = song, song, ...  define or change a set (max 5 sets)
    /bb del <Name>                    remove a set
    /bb stop                          stop the queue
    /bb max <2-5>                     how many songs you can hold (Daurdabla: 4)
    /bb harp auto|on|off              Daurdabla mode
    /bb reset                         forget tracked songs
--]]

addon.name    = 'bardband';
addon.author  = 'Lord Onzozo';
addon.version = '0.1-phone';
addon.desc    = 'Phone band for BRD: party song tracking, song sets, Pianissimo, Daurdabla handling.';
addon.link    = '';

require('common');
local chat     = require('chat');
local imgui    = require('imgui');
local skin     = require('xi_skin');
-- the xi library set (addons/libs): game reads, resources, the 0x028 parser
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
local XF       = require('xi_fx');
local XR       = require('xi_wsready');   -- WS tiles fill with TP; chain / burst countdowns; WS without engaging (xi_wsq)
local CHAINS   = {};                       -- [monster id] = chain (xi_chain / xi_skillchains, from the game's events)
local NODULES  = XB.new('##bardband_burst');

local C, v2, rgba = skin.C, skin.v2, skin.rgba;
local PHONE = xi ~= nil and xi.panel ~= nil and xi.panel.page ~= nil;
local BRD = 10;

---------------------------------------------------------------------------
-- Settings (kept by Ashita's settings library when it is there)
---------------------------------------------------------------------------
local defaults = {
    sets = {
        { name = 'Melee',    songs = { 'Honor March', 'Victory March', 'Valor Minuet V', 'Valor Minuet IV' } },
        { name = 'Accuracy', songs = { 'Honor March', 'Victory March', 'Valor Minuet V', 'Blade Madrigal' } },
        { name = 'Mage',     songs = { 'Mage\'s Ballad III', 'Mage\'s Ballad II' } },
        { name = 'Hybrid',   songs = { 'Honor March', 'Victory March', 'Mage\'s Ballad III', 'Mage\'s Ballad II' } },
        { name = 'Survive',  songs = { 'Honor March', 'Sentinel\'s Scherzo', 'Knight\'s Minne V', 'Mage\'s Ballad III' } },
    },
    party_set  = 'Melee',   -- the set last sung on the whole party
    harp       = 'auto',    -- auto | on | off
    max_songs  = 4,         -- 2 base, 3-4 with Daurdabla
    mage_auto  = true,      -- casters are expected to carry the Mage set
    learned    = {},        -- [song .. flags] = seconds a cast lasted
    ratio      = 2.5,       -- learned length of a song over the base 120 s
    gap        = 3.0,       -- seconds after a cast before the game takes the next one (grows if refused)
    resing     = 13,        -- seconds before the same song can be sung again (used when the game's timer cannot be read)
};
local cfg = defaults;
local settings_lib = nil;
do
    local ok, lib = pcall(require, 'settings');
    if (ok and type(lib) == 'table' and lib.load ~= nil) then
        local ok2, loaded = pcall(lib.load, defaults);
        if (ok2 and type(loaded) == 'table') then
            cfg, settings_lib = loaded, lib;
            pcall(lib.register, 'settings', 'bardband_settings_update', function (s) if (s ~= nil) then cfg = s; for k, v in pairs(defaults) do if (cfg[k] == nil) then cfg[k] = v; end end end end);
        end
    end
end
local function fill_defaults()
    for k, v in pairs(defaults) do
        if (cfg[k] == nil) then cfg[k] = v; end
    end
end
fill_defaults();
local function save() if (settings_lib ~= nil) then pcall(settings_lib.save); end end

---------------------------------------------------------------------------
-- Songs
---------------------------------------------------------------------------
-- family word in the spell name -> the status it gives
local FAMILY = {
    Paeon = 195, Ballad = 196, Minne = 197, Minuet = 198, Madrigal = 199, Prelude = 200, Mambo = 201,
    Aubade = 202, Pastoral = 203, Hum = 204, Fantasia = 205, Operetta = 206, Capriccio = 207, Serenade = 208,
    Round = 209, Gavotte = 210, Fugue = 211, Rhapsody = 212, Aria = 213, March = 214, Etude = 215, Carol = 216,
    Hymnus = 218, Mazurka = 219, Sirvente = 220, Dirge = 221, Scherzo = 222,
};
local FOE_FAMILY = { Lullaby = true, Elegy = true, Requiem = true, Threnody = true, Nocturne = true, Finale = true };

local function family_of(name)
    for word, id in pairs(FAMILY) do
        if (name:find(word, 1, true)) then return id, word; end
    end
    return nil, nil;
end
local function is_foe_song(name)
    for word in pairs(FOE_FAMILY) do
        if (name:find(word, 1, true)) then return true; end
    end
    return false;
end

-- SING page, row by row ('>' opens a list)
local SINGLES = {
    { 'Honor March', 'Victory March', 'Advancing March', 'Valor Minuet V', 'Valor Minuet IV' },
    { 'Blade Madrigal', 'Sword Madrigal', 'Mage\'s Ballad III', 'Mage\'s Ballad II', 'Sentinel\'s Scherzo' },
    { 'Knight\'s Minne V', 'Dragonfoe Mambo', 'Army\'s Paeon VI', '>Carol', '>Etude', 'Chocobo Mazurka' },
};
local CHOICES = {
    Carol = { target = 'buff', list = { 'Fire Carol II', 'Ice Carol II', 'Wind Carol II', 'Earth Carol II', 'Lightning Carol II',
        'Water Carol II', 'Light Carol II', 'Dark Carol II', 'Fire Carol', 'Ice Carol', 'Wind Carol', 'Earth Carol',
        'Lightning Carol', 'Water Carol', 'Light Carol', 'Dark Carol' } },
    Etude = { target = 'buff', list = { 'Herculean Etude', 'Uncanny Etude', 'Vital Etude', 'Swift Etude', 'Sage Etude',
        'Logical Etude', 'Bewitching Etude', 'Sinewy Etude', 'Dextrous Etude', 'Vivacious Etude', 'Quick Etude',
        'Learned Etude', 'Spirited Etude', 'Enchanting Etude' } },
    Threnody = { target = 'foe', list = { 'Fire Threnody II', 'Ice Threnody II', 'Wind Threnody II', 'Earth Threnody II',
        'Ltng. Threnody II', 'Water Threnody II', 'Light Threnody II', 'Dark Threnody II' } },
};
local FOE_SONGS = { 'Horde Lullaby II', 'Foe Lullaby II', 'Carnage Elegy', 'Magic Finale', 'Pining Nocturne', '>Threnody' };
local PIAN_SINGLES = { 'Mage\'s Ballad III', 'Mage\'s Ballad II', 'Honor March', 'Sentinel\'s Scherzo' };
-- songs nobody wants: sung on Daurdabla to open a slot, then sung over

local SHORT = {
    ['Honor March'] = 'Honor M.', ['Victory March'] = 'Victory M.', ['Advancing March'] = 'Adv. March',
    ['Valor Minuet V'] = 'Minuet V', ['Valor Minuet IV'] = 'Minuet IV', ['Valor Minuet III'] = 'Minuet III',
    ['Blade Madrigal'] = 'Blade Mad.', ['Sword Madrigal'] = 'Sword Mad.', ['Mage\'s Ballad III'] = 'Ballad III',
    ['Mage\'s Ballad II'] = 'Ballad II', ['Mage\'s Ballad'] = 'Ballad', ['Sentinel\'s Scherzo'] = 'Scherzo',
    ['Knight\'s Minne V'] = 'Minne V', ['Dragonfoe Mambo'] = 'Mambo', ['Sheepfoe Mambo'] = 'Mambo I',
    ['Army\'s Paeon VI'] = 'Paeon VI', ['Chocobo Mazurka'] = 'Mazurka', ['Horde Lullaby II'] = 'Horde L.',
    ['Foe Lullaby II'] = 'Foe Lull.', ['Carnage Elegy'] = 'Elegy', ['Magic Finale'] = 'Finale',
    ['Pining Nocturne'] = 'Nocturne', ['Archer\'s Prelude'] = 'Prelude', ['Adventurer\'s Dirge'] = 'Dirge',
    ['Nightingale'] = 'Nighting.', ['Troubadour'] = 'Troubad.', ['Soul Voice'] = 'Soul V.', ['Clarion Call'] = 'Clarion',
    ['Curing Waltz III'] = 'Waltz III', ['Haste Samba'] = 'Haste S.', ['Healing Waltz'] = 'H.Waltz',
};
local function short(name)
    if (SHORT[name]) then return SHORT[name]; end
    return (name:gsub(' Carol', ''):gsub(' Etude', ''):gsub(' Threnody', ''):gsub('Lightning', 'Ltng.'));
end

-- the shortest names, for the one-line list of what a member has
local TINY = { ['Honor March'] = 'Honor', ['Victory March'] = 'Victory', ['Advancing March'] = 'Adv',
    ['Valor Minuet V'] = 'Min5', ['Valor Minuet IV'] = 'Min4', ['Valor Minuet III'] = 'Min3', ['Blade Madrigal'] = 'Blade',
    ['Sword Madrigal'] = 'Sword', ['Mage\'s Ballad III'] = 'Bal3', ['Mage\'s Ballad II'] = 'Bal2', ['Mage\'s Ballad'] = 'Bal1',
    ['Sentinel\'s Scherzo'] = 'Scherzo', ['Knight\'s Minne V'] = 'Minne', ['Dragonfoe Mambo'] = 'Mambo',
    ['Army\'s Paeon VI'] = 'Paeon', ['Chocobo Mazurka'] = 'Mazurka' };
local function tiny(name) return TINY[name] or (short(name):match('^(%S+)')) or name; end
local function rough(secs)
    if (secs >= 60) then return ('%dm'):format(math.floor(secs / 60)); end
    return ('%ds'):format(math.floor(secs));
end
local ROMAN = { I = 1, II = 2, III = 3, IV = 4, V = 5, VI = 6, VII = 7 };

-- Job abilities
local BUFF = { ['Soul Voice'] = 52, ['Marcato'] = 231, ['Nightingale'] = 347, ['Troubadour'] = 348, ['Pianissimo'] = 409,
    ['Tenuto'] = 455, ['Clarion Call'] = 499, ['Haste Samba'] = 370, ['Hasso'] = 353, ['Seigan'] = 354, ['Berserk'] = 56,
    ['Warcry'] = 68, ['Aggressor'] = 58, ['Defender'] = 57, ['Third Eye'] = 67 };
local SP = { ['Soul Voice'] = true, ['Clarion Call'] = true };
local ON_TARGET = { ['Provoke'] = true, ['Box Step'] = true, ['Quickstep'] = true, ['Violent Flourish'] = true, ['Animated Flourish'] = true };
local ON_PARTY = { ['Curing Waltz III'] = true, ['Healing Waltz'] = true, ['Divine Waltz'] = true };
local SUB = {
    DNC = { 'Haste Samba', 'Curing Waltz III', 'Healing Waltz', 'Box Step', 'Violent Flourish' },
    WHM = { 'Divine Seal' }, RDM = { 'Convert' }, SCH = { 'Sublimation', 'Light Arts' },
    WAR = { 'Berserk', 'Warcry', 'Aggressor', 'Provoke' }, SAM = { 'Hasso', 'Meditate', 'Third Eye' },
    PLD = { 'Sentinel' }, DRG = { 'Jump', 'High Jump' },
};
local WS = { 'Savage Blade', 'Mordant Rime', 'Rudra\'s Storm', 'Evisceration', 'Exenterator', 'Aeolian Edge', 'Sanguine Blade',
    'Circle Blade', 'Red Lotus Blade', 'Seraph Blade', 'Shark Bite', 'Dancing Edge', 'Cyclone', 'Gust Slash', 'Black Halo',
    'Flat Blade', 'Burning Blade', 'Shining Blade', 'Fast Blade', 'Viper Bite', 'Wasp Sting' };
local STANCES = { { key = 'naegling', label = 'Naegling', main = 'Naegling' }, { key = 'twashtar', label = 'Twashtar', main = 'Twashtar' },
    { key = 'aeneas', label = 'Aeneas', main = 'Aeneas' }, { key = 'carnwenhan', label = 'Carnwenhan', main = 'Carnwenhan' },
    { key = 'daybreak', label = 'Daybreak', main = 'Daybreak' } };
local SUBS = { { key = 'kraken', label = 'Kraken Club', sub = 'Kraken Club' }, { key = 'fusetto', label = 'Fusetto', sub = 'Fusetto +2' },
    { key = 'ammurapi', label = 'Ammurapi', sub = 'Ammurapi Shield' } };
local MAGE_JOB = { WHM = true, BLM = true, RDM = true, SMN = true, SCH = true, GEO = true };

---------------------------------------------------------------------------
-- State
---------------------------------------------------------------------------
local state = {
    is_brd = false, last_job = 0, subjob = nil, main = nil, sub = nil,
    recast = {}, scan_at = 0,
    songs = {},            -- [server id] = { { name, buff, at, exp, cast, synced } ... } your songs on them
    foe = {},              -- [target id] = { [song name] = landed at }
    cast_no = 0,
    casting = false, cast_at = 0, finish_at = 0, sung = {},
    extra = nil,           -- the profile's Daurdabla flag as last told (nil = not told yet)
    extra_at = 0,
    assign = {},           -- [member name] = set name sung on them with Pianissimo
    armed = nil,           -- { id, name } the member picked for Pianissimo
    chooser = nil,         -- { key } Carol / Etude / Threnody list open
    pending = nil,         -- { at, command }
    arm = {},              -- two-press guards
    icons = {},            -- [server id] = { [buff id] = count } from the party status packet
    phone_s = nil,
    note = nil, note_till = 0,
    learn_dirty = false,
};
local Q = nil;             -- the queue: { items, i, title, phase, t, tries, ready_at, pian_at }
local P = { page = 1, shown = false, swiping = false, off = 0 };
local PAGES = { 'SONGS', 'SING', 'FIGHT', 'GEAR' };

local function msg(text) U.msg(addon.name, text); end
local send, clean, haptic = U.send, U.clean, U.haptic;
local function note(text, secs) state.note, state.note_till = text, os.clock() + (secs or 4); end

local function party() return AshitaCore:GetMemoryManager():GetParty(); end
local function my_id() return party():GetMemberServerId(0); end

local is_monster, target_info, item_name, equipped = U.is_monster, U.target_info, U.item_name, U.equipped;

local job_abbr = {};
local function job_name(id)
    if (id == nil or id == 0) then return nil; end
    local n = job_abbr[id];
    if (n == nil) then
        local ok, s = pcall(function () return AshitaCore:GetResourceManager():GetString('jobs.names_abbr', id); end);
        n = (ok and type(s) == 'string') and clean(s) or false;
        job_abbr[id] = n;
    end
    return n or nil;
end

-- Abilities by name: resource id, recast timer id (looked up once)
local ability, knows, has_ws = U.ability, U.knows, U.has_ws;
local function recast(name)
    local a = ability(name);
    if (a == nil) then return 0; end
    return state.recast[a.timer] or 0;
end

-- Spells by name: id (looked up once), and the other way round for the packets
local spell_id, spell_name = U.spell_id, U.spell_name;
-- Songs the game only lists while their instrument is on: always offered, and the gear profile
-- puts the instrument on first (`/lac fwd honor`) when it is not.
local EQUIP_SONG = { ['Honor March'] = 'honor' };
local function castable_now(name)
    local id = spell_id(name);
    if (id == nil) then return false; end
    local ok, has = pcall(function () return AshitaCore:GetMemoryManager():GetPlayer():HasSpell(id); end);
    if (not ok) then return true; end
    return has == true or has == 1;
end
local function knows_spell(name)
    if (EQUIP_SONG[name] ~= nil) then return true; end
    local id = spell_id(name);
    if (id == nil) then return false; end
    return (U.can_cast(id));
end
local spell_cd = U.spell_cd;

local function armed2(key) local t = state.arm[key]; return t ~= nil and (os.clock() - t) < 4.0; end
local function two_press(key, command)
    if (armed2(key)) then state.arm[key] = nil; send(command); else state.arm[key] = os.clock(); haptic('armed'); end
end
local function ja_command(name)
    local tgt = ON_TARGET[name] and '<t>' or (ON_PARTY[name] and '<stpt>' or '<me>');
    return ('/ja "%s" %s'):format(name, tgt);
end
local function use_ja(name)
    if (SP[name]) then two_press(name, ja_command(name)); else send(ja_command(name)); end
end

-- Buffs: [status id] = { seconds left ... } (a status can be up more than once: two Minuets)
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
        local ids, timers = p:GetBuffs(), p:GetStatusTimers();
        for k, id in pairs(ids) do
            if (id ~= nil and id ~= 255 and id ~= -1 and id > 0) then
                local l = out[id] or {};
                l[#l + 1] = buff_seconds(timers and timers[k]) or -1;
                out[id] = l;
            end
        end
    end);
    return out;
end

---------------------------------------------------------------------------
-- The party
---------------------------------------------------------------------------
-- Members in slot order: { slot, id, index, name, job, here, dist }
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
                    job = job_name(p:GetMemberMainJob(i)), here = (i == 0) or (p:GetMemberZone(i) == zone and idx ~= 0), dist = nil };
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

local function max_songs(buffs)
    local m = math.max(2, math.min(5, cfg.max_songs or 4));
    if (buffs ~= nil and buffs[BUFF['Clarion Call']] ~= nil) then m = m + 1; end
    return m;
end

---------------------------------------------------------------------------
-- Song tracking
---------------------------------------------------------------------------
local function songs_on(id, now)
    local l = state.songs[id];
    if (l == nil) then return {}; end
    now = now or os.clock();
    for i = #l, 1, -1 do
        if (l[i].exp <= now) then table.remove(l, i); end
    end
    return l;
end
local function has_song(id, name, now)
    for _, e in ipairs(songs_on(id, now)) do
        if (e.name == name) then return e; end
    end
    return nil;
end
local function shortest(l)
    local k, best = nil, nil;
    for i, e in ipairs(l) do
        if (best == nil or e.exp < best) then k, best = i, e.exp; end
    end
    return k;
end

local function flags_key(name, troub, marc, harp)
    return name .. (troub and '+T' or '') .. (marc and '+M' or '') .. (harp and '+H' or '');
end
-- how long a cast will last: what this song lasted the last time, else the game's rule from the
-- learned gear multiplier (base 120 s; Troubadour doubles it, Marcato adds half)
local function estimate(name, troub, marc, harp)
    local known = cfg.learned[flags_key(name, troub, marc, harp)];
    if (known ~= nil) then return known; end
    local base = cfg.learned[flags_key(name, false, false, harp)] or (120 * (cfg.ratio or 2.5) * (harp and 0.8 or 1));
    return base * (troub and 2 or 1) * (marc and 1.5 or 1);
end

-- a song of yours landed on a target
local function song_landed(tid, name, buff, cast, now, harp, dur, cap)
    local l = state.songs[tid] or {};
    state.songs[tid] = l;
    songs_on(tid, now);
    local e = { name = name, buff = buff, at = now, exp = now + dur, cast = cast };
    for i, old in ipairs(l) do
        if (old.name == name) then l[i] = e; return e; end
    end
    for i, old in ipairs(l) do
        if (old.generic and old.buff == buff) then l[i] = e; return e; end
    end
    if ((harp and #l < cap) or #l < 2) then
        l[#l + 1] = e;
    else
        l[shortest(l)] = e;
    end
    return e;
end

-- your own songs against the game's status list: drop what is gone, take the real time left,
-- and hand that time to everyone the same cast landed on
local function sync_self(buffs, now)
    local me = my_id();
    if (me == nil or me == 0) then return; end
    local l = songs_on(me, now);
    state.songs[me] = l;
    -- the game is the truth for my own songs: a song icon we have no record of (sung before the
    -- band loaded, or one we lost track of) becomes an entry named after its family
    local have = {};
    for _, e in ipairs(l) do have[e.buff] = (have[e.buff] or 0) + 1; end
    local settled = not state.casting and now - (state.finish_at or 0) > 3.0;
    for word, buff in pairs(FAMILY) do
        local real = buffs[buff];
        if (settled and real ~= nil and #real > (have[buff] or 0)) then
            local secs = {};
            for _, v in ipairs(real) do secs[#secs + 1] = v; end
            table.sort(secs);
            for i = 1, #real - (have[buff] or 0) do
                local left = secs[i];
                l[#l + 1] = { name = word, buff = buff, at = now - 30, exp = now + ((left ~= nil and left > 0) and left or 30),
                    cast = 0, synced = true, generic = true };
            end
        end
    end
    if (#l == 0) then return; end
    local by_buff = {};
    for _, e in ipairs(l) do
        by_buff[e.buff] = by_buff[e.buff] or {};
        table.insert(by_buff[e.buff], e);
    end
    for buff, entries in pairs(by_buff) do
        local real = {};
        for _, secs in ipairs(buffs[buff] or {}) do real[#real + 1] = secs; end
        table.sort(real);
        table.sort(entries, function (a, b) return a.exp < b.exp; end);
        -- the game shows fewer than we think: the soonest of ours are gone (a fresh cast gets a moment)
        while (#entries > #real) do
            local e = entries[1];
            if (now - e.at < 3.0) then break; end
            table.remove(entries, 1);
            for i, x in ipairs(l) do if (x == e) then table.remove(l, i); break; end end
        end
        -- pair from the longest down: the newest cast is the longest timer
        local ri = #real;
        for i = #entries, 1, -1 do
            local e, secs = entries[i], real[ri];
            ri = ri - 1;
            -- a timer of a few seconds on a song just sung is a misread, not the song ending
            if (secs ~= nil and secs > 0 and not (secs < 5 and now - e.at < 30)) then
                local exp = now + secs;
                if (not e.synced or math.abs(exp - e.exp) > 3) then
                    local delta = exp - e.exp;
                    if (not e.synced and now - e.at < 6) then
                        -- learn how long this song really lasts
                        local dur = secs + (now - e.at);
                        cfg.learned[e.key or e.name] = math.floor(dur + 0.5);
                        if (e.base_mult ~= nil and e.base_mult > 0) then
                            cfg.ratio = math.floor((dur / (120 * e.base_mult)) * 100 + 0.5) / 100;
                        end
                        state.learn_dirty = true;
                    end
                    local first = not e.synced;
                    e.exp, e.synced = exp, true;
                    if (first) then
                        for tid, ol in pairs(state.songs) do
                            if (tid ~= me) then
                                for _, o in ipairs(ol) do
                                    if (o.cast == e.cast and not o.synced) then o.exp, o.synced = o.exp + delta, true; end
                                end
                            end
                        end
                    end
                end
            end
        end
    end
end

-- other players against the party status icons: a song they no longer show is dropped
local function sync_party(members, now)
    for _, m in ipairs(members) do
        local icons = state.icons[m.id];
        if (m.slot ~= 0 and icons ~= nil) then
            local l = songs_on(m.id, now);
            local count = {};
            for _, e in ipairs(l) do count[e.buff] = (count[e.buff] or 0) + 1; end
            for buff, n in pairs(count) do
                local have = icons[buff] or 0;
                while (n > have) do
                    local k, best = nil, nil;
                    for i, e in ipairs(l) do
                        if (e.buff == buff and now - e.at > 4.0 and (best == nil or e.exp < best)) then k, best = i, e.exp; end
                    end
                    if (k == nil) then break; end
                    table.remove(l, k);
                    n = n - 1;
                end
            end
        end
    end
end

-- 0x076: the party's status icons (other players only; trusts never appear)
local function on_party_icons(e)
    local d = e.data;
    local out = {};
    for i = 0, 4 do
        local base = 0x04 + i * 0x30;
        local id = struct.unpack('I', d, base + 1);
        if (id ~= nil and id ~= 0) then
            local t = {};
            for k = 0, 31 do
                local lo = struct.unpack('B', d, base + 0x10 + k + 1);
                local mb = struct.unpack('B', d, base + 0x08 + math.floor(k / 4) + 1);
                local hi = math.floor(mb / (4 ^ (k % 4))) % 4;
                if (not (lo == 255 and hi == 0)) then
                    local buff = lo + 256 * hi;
                    t[buff] = (t[buff] or 0) + 1;
                end
            end
            out[id] = t;
        end
    end
    state.icons = out;
end

---------------------------------------------------------------------------
-- The profile's Daurdabla flag (/lac fwd extrasongs on|off)
---------------------------------------------------------------------------
local function set_extra(on)
    if (state.extra == on) then return false; end
    send('/lac fwd extrasongs ' .. (on and 'on' or 'off'));
    state.extra, state.extra_at = on, os.clock();
    return true;
end

-- should a song go out on the harp right now (outside the queue's own dummies)
local function harp_wanted(count, max, already_up)
    if (cfg.harp == 'on') then return true; end
    if (cfg.harp == 'off') then return false; end
    return count >= 2 and count < max and not already_up;
end

---------------------------------------------------------------------------
-- The queue: one song after another, each waited for
---------------------------------------------------------------------------
local function member_by_id(members, id)
    for _, m in ipairs(members or {}) do
        if (m.id == id) then return m; end
    end
    return nil;
end

-- The casts that put a list of songs on a target. No throwaway songs: the first two go out on the
-- normal instrument, the songs past two are sung once on the harp to open their slots and then
-- sung again without it at full strength. Songs already up are simply sung again.
local function plan(songs, tid, pian, max, now)
    local cur = songs_on(tid, now);
    local up, n = {}, #cur;
    for _, e in ipairs(cur) do up[e.name] = true; end
    local always, auto = cfg.harp == 'on', cfg.harp == 'auto';
    local items = {};
    local function add(s, harp, opener)
        items[#items + 1] = { song = s, tid = tid, pian = pian, harp = harp, opener = opener };
    end
    local want = {};
    for _, s in ipairs(songs) do
        if (knows_spell(s)) then want[#want + 1] = s; end
    end
    -- a song the game shows on me that the band never saw cast stands in for a wanted song of
    -- its family (singing that one again then just refreshes it)
    local stands, taken = {}, {};
    for _, s in ipairs(want) do
        if (not up[s]) then
            local fam = family_of(s);
            for _, e in ipairs(cur) do
                if (e.generic and e.buff == fam and not taken[e]) then
                    taken[e], stands[e] = true, s;
                    up[s] = true;
                    break;
                end
            end
        end
    end
    -- a song tied to its own instrument cannot go on the harp: it goes first, and with two or
    -- more songs up it takes the place of the one with the least time left
    local gone = {};
    for _, s in ipairs(want) do
        if (EQUIP_SONG[s] ~= nil and not up[s]) then
            add(s, false);
            if (n >= 2) then
                local k = nil;
                for _, e in ipairs(cur) do
                    local nm = stands[e] or e.name;
                    if (not gone[e] and (k == nil or e.exp < k.exp)) then k = e; end
                end
                if (k ~= nil) then gone[k] = true; up[stands[k] or k.name] = nil; end
            else
                n = n + 1;
            end
            up[s] = 'new';
        end
    end
    for _, s in ipairs(want) do
        if (up[s] == true) then add(s, always); end
    end
    local again = {};
    for _, s in ipairs(want) do
        if (not up[s]) then
            if (n < 2) then
                n = n + 1; add(s, always);
            elseif (n < max and always) then
                n = n + 1; add(s, true);
            elseif (n < max and auto) then
                n = n + 1; add(s, true, true);
                again[#again + 1] = s;
            else
                add(s, always);
            end
        end
    end
    for _, s in ipairs(again) do add(s, false); end
    return items;
end

local function queue_start(items, title)
    if (#items == 0) then note('Nothing to sing.'); haptic('error'); return; end
    Q = { items = items, i = 1, title = title, phase = 'idle', t = 0, tries = 0, ready_at = 0, pian_at = 0 };
    haptic('tick');
end
local function queue_stop(why)
    if (Q ~= nil and why ~= nil) then note(why, 5); haptic('error'); end
    Q = nil;
end

-- What stops a cast right now, as a short word for the header, or nil
local BLOCK = { [2] = 'asleep', [19] = 'asleep', [7] = 'petrified', [10] = 'stunned', [14] = 'charmed', [17] = 'charmed',
    [28] = 'terror', [6] = 'silenced', [29] = 'muted' };
local function moving(now)
    local ok, x, y, z = pcall(function ()
        local ent = AshitaCore:GetMemoryManager():GetEntity();
        local idx = party():GetMemberTargetIndex(0);
        return ent:GetLocalPositionX(idx), ent:GetLocalPositionY(idx), ent:GetLocalPositionZ(idx);
    end);
    if (not ok or type(x) ~= 'number') then return false; end
    y, z = tonumber(y) or 0, tonumber(z) or 0;
    local p = state.pos;
    if (p ~= nil and (math.abs(x - p[1]) + math.abs(y - p[2]) + math.abs(z - p[3])) > 0.03) then state.moved_at = now; end
    state.pos = { x, y, z };
    return state.moved_at ~= nil and now - state.moved_at < 0.6;
end
local function blocked(s, now)
    for id, word in pairs(BLOCK) do
        if (s.buffs[id] ~= nil) then return word; end
    end
    local ok, st = pcall(function ()
        return AshitaCore:GetMemoryManager():GetEntity():GetStatus(party():GetMemberTargetIndex(0));
    end);
    if (ok and type(st) == 'number' and st ~= 0 and st ~= 1) then return 'busy'; end
    if (moving(now)) then return 'moving'; end
    return nil;
end

-- Seconds until this song can be sung again. The game's own timer when it can be read (checked
-- after every cast: the song just sung must show one), else the learned time since it was last sung.
local function song_wait(name, now)
    local cd = spell_cd(name);
    if (cd > 0) then state.mem_ok = true; return cd; end
    if (state.mem_ok) then return 0; end
    local last = state.sung[name];
    if (last == nil) then return 0; end
    local need = cfg.resing * (last.night and 0.5 or 1);
    return math.max(0, last.t + need - now);
end

local function queue_step(s)
    if (Q == nil) then return; end
    local it = Q.items[Q.i];
    if (it == nil) then
        Q = nil;
        haptic('fire');
        return;
    end
    local now = s.now;
    if (Q.seen ~= Q.i) then Q.seen, Q.item_at = Q.i, now; end
    -- does the game's recast timer work here? the song just sung must be on recast
    if (state.last_song ~= nil and now - state.finish_at > 0.8 and now - state.finish_at < 2.0) then
        state.mem_ok = spell_cd(state.last_song) > 0;
    end
    if (Q.phase == 'sent') then
        if (state.casting) then
            Q.phase = 'casting';
        elseif (now - Q.t > 1.6) then
            -- the game did not take it: learn why, wait, and try again
            local last = state.sung[it.song];
            if (not state.mem_ok and last ~= nil and Q.t - last.t < 45) then
                local e = (Q.t - last.t) / (last.night and 0.5 or 1);
                if (e >= cfg.resing - 0.5) then cfg.resing = math.min(30, math.floor(e + 2.5)); state.learn_dirty = true; end
            elseif (Q.t - state.finish_at < cfg.gap + 1.0) then
                cfg.gap = math.min(5.0, cfg.gap + 0.4); state.learn_dirty = true;
            end
            Q.phase, Q.ready_at = 'idle', now + 1.0;
            if (now - Q.item_at > 90) then queue_stop(('Could not sing %s.'):format(short(it.song))); end
        end
        return;
    elseif (Q.phase == 'casting') then
        if (not state.casting and now - state.cast_at > 12) then Q.phase = 'idle'; end   -- lost the end of the cast
        return;
    end
    -- idle: is the game ready for the next cast?
    Q.wait = nil;
    if (state.casting or now < Q.ready_at or now - state.finish_at < cfg.gap) then return; end
    local why = blocked(s, now);
    if (why ~= nil) then Q.wait = why; return; end
    local cd = song_wait(it.song, now);
    if (cd > 0) then Q.wait = ('recast %ds'):format(math.ceil(cd)); return; end
    local target = '<me>';
    if (it.pian) then
        local m = member_by_id(s.members, it.tid);
        if (m == nil or not m.here) then queue_stop(('%s is not here.'):format(Q.title)); return; end
        if (m.dist ~= nil and m.dist > 20.5) then Q.wait = m.name .. ' is too far'; return; end
        target = ('<p%d>'):format(m.slot);
    end
    if (set_extra(it.harp == true)) then Q.ready_at = now + 0.5; return; end
    if (now - state.extra_at < 0.4) then return; end
    if (it.pian and s.buffs[BUFF['Pianissimo']] == nil) then
        if (s.buffs[16] ~= nil) then Q.wait = 'amnesia'; return; end
        local pr = recast('Pianissimo');
        if (pr > 0) then Q.wait = ('Pianissimo %ds'):format(pr); return; end
        if (now - Q.pian_at < 2.5) then return; end
        send('/ja "Pianissimo" <me>');
        Q.pian_at = now;
        Q.ready_at = now + 1.2;
        return;
    end
    local prep = EQUIP_SONG[it.song];
    if (prep ~= nil and not castable_now(it.song)) then
        if (Q.prep_at == nil or now - Q.prep_at > 3.0) then
            send('/lac fwd ' .. prep);
            Q.prep_at = now;
            return;
        end
        if (now - Q.prep_at < 1.5) then return; end   -- give the swap time, then try anyway
    end
    Q.prep_at = nil;
    send(('/ma "%s" %s'):format(it.song, target));
    Q.phase, Q.t = 'sent', now;
end

-- sing one song now: on the picked member (Pianissimo) or the party
local function sing_one(name, s)
    local tid, pian, title = s.me, false, short(name);
    if (state.armed ~= nil) then tid, pian, title = state.armed.id, true, state.armed.name; end
    local cur = songs_on(tid, s.now);
    local harp = harp_wanted(#cur, s.max, has_song(tid, name, s.now) ~= nil);
    local items = { { song = name, tid = tid, pian = pian, harp = harp, opener = (harp and cfg.harp == 'auto') or nil } };
    -- harp on auto: the harp cast only opens the slot, so sing it again at full strength
    if (harp and cfg.harp == 'auto') then items[2] = { song = name, tid = tid, pian = pian, harp = false }; end
    queue_start(items, title);
    state.armed = nil;
end

local function set_by_name(name)
    for _, st in ipairs(cfg.sets) do
        if (st.name == name) then return st; end
    end
    return nil;
end

local function sing_set(st, s)
    if (state.armed ~= nil) then
        local a = state.armed;
        queue_start(plan(st.songs, a.id, true, s.max, s.now), a.name);
        state.assign[a.name] = st.name;
        state.armed = nil;
    else
        queue_start(plan(st.songs, s.me, false, s.max, s.now), st.name);
        if (cfg.party_set ~= st.name) then cfg.party_set = st.name; save(); end
    end
end

---------------------------------------------------------------------------
-- Who should have what
---------------------------------------------------------------------------
local function expected_set(m)
    if (m.slot ~= 0) then
        local a = state.assign[m.name];
        if (a ~= nil and set_by_name(a) ~= nil) then return set_by_name(a); end
        if (cfg.mage_auto and m.job ~= nil and MAGE_JOB[m.job] and set_by_name('Mage') ~= nil) then
            return set_by_name('Mage');
        end
    end
    return set_by_name(cfg.party_set) or cfg.sets[1];
end

-- { missing = n, low = seconds of the soonest expected song, first = seconds of their soonest song, count }
local function member_status(m, now)
    local st = expected_set(m);
    local l = songs_on(m.id, now);
    local missing, low, first = 0, nil, nil;
    local used = {};
    for _, e in ipairs(l) do
        local left = e.exp - now;
        if (first == nil or left < first) then first = left; end
    end
    if (st ~= nil) then
        for _, name in ipairs(st.songs) do
            local e = has_song(m.id, name, now);
            if (e == nil) then
                -- an unnamed song of the same family stands in for it (once)
                local fam = family_of(name);
                for _, g in ipairs(l) do
                    if (g.generic and g.buff == fam and not used[g]) then e = g; used[g] = true; break; end
                end
            end
            if (e == nil) then missing = missing + 1;
            elseif (low == nil or e.exp - now < low) then low = e.exp - now; end
        end
    end
    return { missing = missing, low = low, first = first, count = #l, set = st };
end

---------------------------------------------------------------------------
-- Packets
---------------------------------------------------------------------------
local parse_action = XA.parse;

-- no effect, resisted, immune
local NO_EFFECT = { [75] = true, [85] = true, [284] = true, [283] = true, [653] = true, [654] = true, [655] = true, [656] = true };

local function on_action(e)
    local me = my_id();
    if (me == nil or me == 0 or not state.is_brd) then return; end
    local act = parse_action(e);
    -- skillchains from anyone's resolution, every target (trusts too): the WS row's closer glow and the nodules
    XC.SCX.on_action(act, os.clock(), CHAINS, function (id) local idx = U.entity_by_id(id); return idx ~= nil and is_monster(idx); end);
    if (act.actor ~= me) then return; end
    local now = os.clock();
    if (act.category == 8) then
        if (act.param == 24931) then
            state.casting, state.cast_at = true, now;
        elseif (act.param == 28787) then
            state.casting, state.finish_at = false, now;
            if (Q ~= nil and (Q.phase == 'casting' or Q.phase == 'sent')) then
                Q.phase, Q.ready_at = 'idle', now + cfg.gap;   -- interrupted: it is sung again
            end
        end
        return;
    end
    if (act.category ~= 4) then return; end
    state.casting, state.finish_at = false, now;
    local name = spell_name(act.param);
    if (name == nil) then return; end
    state.last_song = name;
    do
        local b = state.phone_s and state.phone_s.buffs or nil;
        state.sung[name] = { t = now, night = b ~= nil and b[BUFF['Nightingale']] ~= nil };
    end
    local buff = family_of(name);
    if (buff ~= nil) then
        local buffs = state.phone_s and state.phone_s.buffs or read_buffs();
        local troub = buffs[BUFF['Troubadour']] ~= nil;
        local marc = buffs[BUFF['Marcato']] ~= nil;
        local harp = state.extra == true and name ~= 'Honor March';
        local dur = estimate(name, troub, marc, harp);
        local cap = max_songs(buffs);
        state.cast_no = state.cast_no + 1;
        for _, t in ipairs(act.targets) do
            local a = t.actions[1];
            if (a ~= nil and not NO_EFFECT[a.message]) then
                local ent = song_landed(t.id, name, buff, state.cast_no, now, harp, dur, cap);
                if (t.id == me) then
                    ent.key = flags_key(name, troub, marc, harp);
                    ent.base_mult = (not harp) and ((troub and 2 or 1) * (marc and 1.5 or 1)) or nil;
                end
            end
        end
    elseif (is_foe_song(name) and not name:find('Finale', 1, true)) then
        for _, t in ipairs(act.targets) do
            local a = t.actions[1];
            if (a ~= nil and not NO_EFFECT[a.message]) then
                state.foe[t.id] = state.foe[t.id] or {};
                state.foe[t.id][name] = now;
            end
        end
    end
    -- the queue moves on when its song went off
    if (Q ~= nil and Q.items[Q.i] ~= nil and Q.items[Q.i].song == name) then
        Q.i, Q.phase, Q.tries, Q.ready_at = Q.i + 1, 'idle', 0, now + cfg.gap;
    end
end

local WEAR_MSG  = { [64] = true, [204] = true, [206] = true, [350] = true, [531] = true };
local DEATH_MSG = { [6] = true, [20] = true, [113] = true, [406] = true, [605] = true, [646] = true };
local function on_message(e)
    local target = struct.unpack('I', e.data, 0x08 + 1);
    local message = struct.unpack('H', e.data, 0x18 + 1) % 32768;
    if (DEATH_MSG[message]) then
        state.foe[target] = nil;
        CHAINS[target] = nil;
        if (target ~= my_id()) then state.songs[target] = nil; end
    elseif (WEAR_MSG[message]) then
        state.foe[target] = nil;   -- something of ours wore off the enemy: stop lighting its tiles
    end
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
    local ok, sj = pcall(function () return AshitaCore:GetMemoryManager():GetPlayer():GetSubJob(); end);
    state.subjob = ok and job_name(sj) or nil;
    if (state.learn_dirty) then state.learn_dirty = false; save(); end
end

local function lac_send(command) send('/lac fwd ' .. command); end

---------------------------------------------------------------------------
-- Phone drawing (the tile look is meleeband's)
---------------------------------------------------------------------------
local ART, ART_GEN = nil, nil;
local function art()
    local sp = xi and xi.panel;   -- jobskin: a new skin (xi.panel.set_skin) lets the old pictures go: make them again
    local sg = (sp ~= nil and sp.skin ~= nil) and select(2, sp.skin()) or nil;
    if (sg ~= ART_GEN) then ART, ART_GEN = nil, sg; end
    if (ART == nil) then
        ART = {};
        local okc, crystal = pcall(require, 'xi.crystal');
        local shared = okc and type(crystal) == 'table' and crystal.available ~= nil and crystal.available();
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

local function otext(dl, x, y, color, str)
    local k = rgba(0, 0, 0, 210);
    for _, d in ipairs({ { -1, -1 }, { 0, -1 }, { 1, -1 }, { -1, 0 }, { 1, 0 }, { -1, 1 }, { 0, 1 }, { 1, 1 } }) do
        dl:AddText({ x + d[1], y + d[2] }, k, str);
    end
    dl:AddText({ x, y }, skin.with_alpha(color, 255), str);
end
local function otext_center(dl, x, y, w, color, str) otext(dl, x + math.floor((w - skin.text_w(str)) / 2), y, color, str); end
local function otext_right(dl, xr, y, color, str) otext(dl, xr - skin.text_w(str), y, color, str); end

-- the tile's face for a look: 'ready' gold, 'lit' cyan, 'dim', else normal
local function face(dl, x, y, w, h, look, down)
    if (KB.ios_face ~= nil and KB.ios()) then   -- (fullui iOS: the system's rounded button, no crystal)
        KB.ios_face(dl, x, y, w, h, { on = look == 'lit', tone = (look == 'ready') and 'gold' or nil, dim = look == 'dim' }, down);
        if (look == 'dim') then KB.ios_shade(dl, x, y, w, h, 110); end
        return;
    end
    local A = art();
    local ref = A['tile_' .. look] or A.tile_normal;
    if (ref ~= nil) then
        nine(dl, ref, x, y, w, h);
        if (down) then dl:AddRectFilled({ x + 2, y + 2 }, { x + w - 2, y + h - 2 }, rgba(255, 255, 255, 40), 4); end
        return;
    end
    local top, bot = { 58, 70, 124 }, { 20, 26, 62 };
    if (look == 'ready') then top, bot = { 150, 104, 40 }, { 66, 40, 12 }; end
    if (look == 'lit') then top, bot = { 54, 132, 170 }, { 16, 60, 90 }; end
    if (look == 'dim') then top, bot = { 26, 30, 50 }, { 8, 10, 22 }; end
    skin.gradient(dl, x, y, w, h, top, bot, 255);
    dl:AddRect({ x, y }, { x + w, y + h }, skin.with_alpha(skin.GILT, down and 255 or 190), 5, 0, down and 2 or 1);
end

--[[
  A tile. Returns true on a tap (never on a swipe).
    o.label   bottom line           o.top   top line (letters, a timer, a count); o.top_color
    o.look    'ready' | 'lit' | 'dim' (a recast makes it dim)
    o.cd      seconds of recast     o.ref   status icon instead of the top line
    o.wide    two lines left-aligned (label, sub) with o.right at the right edge
    o.alert   0..1 pulsing red ring
--]]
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
    local look = o.look or 'normal';
    if (o.cd ~= nil and o.cd > 0) then look = 'dim'; end
    face(dl, x, y, w, h, look, down);
    local fill = o.icon ~= nil and not o.wide and KB.icon_fill ~= nil;   -- (icons) the picture fills the tile
    if (fill) then KB.icon_fill(dl, o.icon, x, y, w, h, { dim = look == 'dim' and not (o.cd ~= nil and o.cd > 0), cd = o.cd, tone = look == 'ready' and 'gold' or nil, lit = look == 'lit' }, down); end
    XR.under(dl, x, y, w, h, o);   -- a WS: fills with TP under its name, rim and tier dots at 1000
    if (KB.VFX ~= nil and not o.wide) then pcall(KB.VFX.tile, dl, id, x, y, w, h, (look == 'lit' and not o.lit) and setmetatable({ lit = true }, { __index = o }) or o, clicked and not P.swiping); end   -- (vfx) over the icon, under the name
    local dimmed = look == 'dim';
    if (o.wide) then
        local tx = x + 8;
        if (o.icon ~= nil) then   -- (icon audit) its picture at the left
            local isz = math.min(h - 6, 30);
            skin.image(dl, o.icon, x + 6, y + math.floor((h - isz) / 2), isz, isz); tx = x + 12 + isz;
        end
        local right_w = o.right and (skin.text_w(o.right) + 10) or 0;
        otext(dl, tx, y + math.floor(h / 2) - fs, dimmed and C.dim or C.white, skin.fit(o.label or '', w - 14 - right_w));
        if (o.sub ~= nil) then otext(dl, tx, y + math.floor(h / 2), o.sub_color or C.dim, skin.fit(o.sub, w - 14)); end
        if (o.right ~= nil) then otext_right(dl, x + w - 7, y + math.floor(h / 2) - fs, o.right_color or C.gold, o.right); end
    else
        local room = h - fs - 2;
        if (o.cd ~= nil and o.cd > 0) then
            if (fill) then dl:AddRectFilled({ x + 3, y + 3 }, { x + w - 3, y + h - 3 }, rgba(4, 4, 16, 110), 5); end
            otext_center(dl, x, y + 2 + math.floor((room - fs) / 2), w, C.white, skin.fmt_cd(o.cd));
        elseif (fill) then   -- (icons) over the picture only what is news: a timer, 'on', a count (not the letters)
            if (o.top ~= nil and o.top_color ~= nil) then otext_center(dl, x, y + 2 + math.floor((room - fs) / 2), w, o.top_color, skin.fit(o.top, w - 4)); end
        elseif (o.ref ~= nil) then
            local isz = math.max(8, math.min(room - 2, w - 8, 34));
            skin.image(dl, o.ref, x + math.floor((w - isz) / 2), y + 2 + math.floor((room - isz) / 2), isz, isz);
        elseif (o.top ~= nil) then
            otext_center(dl, x, y + 2 + math.floor((room - fs) / 2), w, o.top_color or (dimmed and C.dim or C.gold), skin.fit(o.top, w - 4));
        end
        if (o.label ~= nil) then otext_center(dl, x, y + h - fs - 2, w, o.label_color or (dimmed and C.dim or C.white), skin.fit(o.label, w - 4)); end
    end
    if (o.alert ~= nil and o.alert > 0) then
        dl:AddRect({ x - 1, y - 1 }, { x + w + 1, y + h + 1 }, rgba(255, 90, 70, math.floor(255 * o.alert)), 7, 0, 2);
    end
    XR.over(dl, x, y, w, h, o, XF.SC_COLOR[o.fx_sc or '']);   -- a closer: time left; not engaged: the queue's step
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

-- two characters for a song: its family's letter and its tier (B3, M5), else its initials
local function song_letters(name)
    local sh = short(name);
    local word, tier = sh:match('^(%a)%a*%.?%s+([IV]+)$');
    if (word ~= nil and ROMAN[tier] ~= nil) then return word .. ROMAN[tier]; end
    return letters(sh);
end

local function ja_tile(dl, id, x, y, w, h, name, s)
    local sp_armed = SP[name] and armed2(name);
    local icon = BUFF[name];
    local on = icon ~= nil and s.buffs[icon] ~= nil;
    if (ptile(dl, id, x, y, w, h, { label = sp_armed and 'Sure?' or short(name), label_color = sp_armed and C.amber or nil,
            ref = icon and skin.status_icon(icon) or nil, top = letters(name), cd = recast(name), icon = XI and XI.ja(name) or nil,
            look = on and 'lit' or nil, alert = sp_armed and s.pulse or nil })) then
        use_ja(name);
    end
end

local function secs_color(left)
    if (left < 10) then return C.red; end
    if (left < 30) then return C.amber; end
    return C.green;
end

-- A party member: name, job, a pip per song slot, the time to their first song running out
local function chip(dl, id, x, y, w, h, m, st, s)
    do   -- landscape (xi_land): the page's next cell
        local lx, ly, lw, lh = XL.cell();
        if (lx == false) then return false; end
        if (lx ~= nil and KB.MT ~= nil and XL.matte()) then   -- the Matte black look: the job's letters, the name, a dot per song, the time
            local away = (not m.here) or (m.dist ~= nil and m.dist > 20.5);
            local armed = state.armed ~= nil and state.armed.id == m.id;
            local on, pips = songs_on(m.id, s.now), {};
            table.sort(on, function (a, b) return a.exp > b.exp; end);
            for i = 1, s.max do pips[i] = on[i] and { secs_color(on[i].exp - s.now), true } or { C.dim, false }; end
            local top, tc = nil, nil;
            if (away) then top, tc = m.here and 'far' or 'away', C.dim;
            elseif (st.missing > 0) then top, tc = ('-%d'):format(st.missing), C.amber;
            elseif (st.first ~= nil) then top, tc = skin.fmt_cd(math.floor(st.first)), secs_color(st.first); end
            return KB.MT.tile(dl, id, lx, ly, lw, { label = m.name, fallback = m.job or '', top = top, top_color = tc, pips = pips, dim = away,
                look = (armed or st.missing > 0 or (st.low ~= nil and st.low < 30)) and 'ready' or nil }) and not P.swiping;
        end
        if (lx ~= nil) then x, y, w, h = lx, ly, lw, lh; end
    end
    imgui.SetCursorScreenPos({ x, y });
    local clicked = imgui.InvisibleButton(id, { w, h });
    local down = imgui.IsItemActive();
    local fs = imgui.GetFontSize();
    local far = (not m.here) or (m.dist ~= nil and m.dist > 20.5);
    local is_armed = state.armed ~= nil and state.armed.id == m.id;
    local needs = (st.missing > 0) or (st.low ~= nil and st.low < 30);
    local look = far and 'dim' or (is_armed and 'lit' or (needs and 'ready' or 'normal'));
    face(dl, x, y, w, h, look, down);
    -- the name first; the job beside it only where both fit
    local jw = m.job and (skin.text_w(m.job) + 4) or 0;
    local both = m.job ~= nil and (skin.text_w(m.name) + jw <= w - 10);
    otext(dl, x + 5, y + 3, far and C.dim or C.white, skin.fit(m.name, w - 10));
    if (both) then otext_right(dl, x + w - 5, y + 3, far and C.faint or C.gold, m.job); end
    local l = songs_on(m.id, s.now);
    local sorted = {};
    for _, e in ipairs(l) do sorted[#sorted + 1] = e; end
    table.sort(sorted, function (a, b) return a.exp > b.exp; end);
    local ps = math.max(4, math.min(6, math.floor(h * 0.15)));
    local py = y + h - ps - 5;
    local px = x + 6;
    for i = 1, s.max do
        local e = sorted[i];
        if (e ~= nil) then
            dl:AddRectFilled({ px - 1, py - 1 }, { px + ps + 1, py + ps + 1 }, rgba(0, 0, 0, 255), 2);
            dl:AddRectFilled({ px, py }, { px + ps, py + ps }, skin.with_alpha(secs_color(e.exp - s.now), 255), 1);
        else
            dl:AddRect({ px, py }, { px + ps, py + ps }, rgba(120, 130, 170, far and 110 or 255), 1, 0, 1);
        end
        px = px + ps + 2;
    end
    local right, rc = nil, C.white;
    if (far) then right, rc = (m.here and 'far' or 'away'), C.faint;
    elseif (st.missing > 0) then right, rc = ('-%d'):format(st.missing), C.amber;
    elseif (st.first ~= nil) then right, rc = skin.fmt_cd(math.floor(st.first)), (st.first < 30) and secs_color(st.first) or C.white; end
    if (right ~= nil) then otext_right(dl, x + w - 5, y + h - fs - 3, rc, right); end
    return clicked and not P.swiping;
end

local function phone_header(dl, x, y, w, s)
    local fs = imgui.GetFontSize();
    imgui.SetCursorScreenPos({ x, y });
    if (imgui.InvisibleButton('##bb_name', { 74, fs + 2 }) and not P.swiping) then P.page = 1; state.chooser = nil; end
    local title = state.chooser and state.chooser.key:upper() or PAGES[P.page];
    skin.text(dl, x, y, C.gold, title);
    local dx = x + skin.text_w(title) + 8;
    local A = art();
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
    dx = dx + 8;
    local room = x + w - dx;
    local noted = state.note ~= nil and s.now < state.note_till;
    if (P.page == 3 and state.armed == nil and Q == nil and not noted and state.chooser == nil) then
        -- TP bar with 1000 / 2000 notches
        local right = XT.text(s.tp, s.tp_bonus);
        local cn, cc = nil, nil;   -- the chain on your target: "Fragmentation 4.2s" / "... in 1.4s" left of TP
        if (s.chain ~= nil) then cn, cc = XR.note(s.chain, s.now, XF.SC_COLOR[s.chain.props[1]] or C.green); end
        local nw = cn and (skin.text_w(cn) + 10) or 0;
        if (cn ~= nil) then skin.text_right(dl, x + w - skin.text_w(right) - 10, y, cc, cn); end
        local bw = math.max(40, room - skin.text_w(right) - 10 - nw);
        local by = y + math.floor(fs / 2) - 3;
        local ready = s.tp >= 1000;
        skin.strip(dl, dx, by, bw, 6, math.min(1, s.tp / 3000), ready and C.tpws_a or C.tp_a, ready and C.tpws_b or C.tp_b);
        XT.stripe(dl, dx, by, bw, s.tp, s.tp_bonus, s.now);
        local fxk = s.chain and s.chain.closable and XF.FX_OF[s.chain.props[1]] or (ready and 'tp' or nil);
        if (fxk ~= nil) then XF.fx(dl, fxk, dx - 2, y - 1, bw + 4, fs + 3, s.now, s.chain and 1.6 or 1); end
        for k = 1, 2 do
            local nx = dx + math.floor(bw * k / 3);
            dl:AddLine({ nx, by - 1 }, { nx, by + 7 }, rgba(255, 255, 255, 150), 1);
        end
        skin.text_right(dl, x + w, y, ready and C.gold or C.dim, right);
        if (s.chain ~= nil) then XR.bar(dl, x, y + fs + 1, w, XR.window(s.chain, s.now), XF.SC_COLOR[s.chain.props[1]] or C.green, 2); end   -- the chain's time, the whole width
        return y + fs + 4;
    end
    local text, col, left = nil, C.dim, false;
    local cnote, ccol = nil, nil;
    if (s.chain ~= nil) then cnote, ccol = XR.note(s.chain, s.now, XF.SC_COLOR[s.chain.props[1]] or C.green); end
    if (noted) then
        text, col = state.note, C.amber;
    elseif (state.armed ~= nil) then
        local parts, l = {}, {};
        for _, e in ipairs(songs_on(state.armed.id, s.now)) do l[#l + 1] = e; end
        table.sort(l, function (a, b) return a.exp < b.exp; end);
        for _, e in ipairs(l) do parts[#parts + 1] = ('%s %s'):format(tiny(e.name), rough(e.exp - s.now)); end
        local free = s.max - #l;
        if (free > 0) then parts[#parts + 1] = ('%d free'):format(free); end
        text, col, left = ('%s: %s'):format(state.armed.name, table.concat(parts, ' ')), C.cyan, true;
    elseif (Q ~= nil) then
        if (Q.wait ~= nil) then text, col = ('%d/%d wait: %s'):format(math.min(Q.i, #Q.items), #Q.items, Q.wait), C.amber;
        else text, col = ('singing %d/%d'):format(math.min(Q.i, #Q.items), #Q.items), C.cyan; end
    else
        local first = nil;
        for _, e in ipairs(songs_on(s.me, s.now)) do
            if (first == nil or e.exp - s.now < first) then first = e.exp - s.now; end
        end
        if (first ~= nil) then text, col = 'next ' .. skin.fmt_cd(math.floor(first)), (first < 30) and C.amber or C.gold;
        else text = 'no songs up'; end
        if (cnote ~= nil) then text, col = cnote, ccol; end   -- the chain on your target: seconds until it closes
    end
    if (text ~= nil) then
        if (left) then skin.text(dl, dx, y, col, skin.fit(text, room));
        else skin.text_right(dl, x + w, y, col, skin.fit(text, room)); end
    end
    if (s.chain ~= nil) then XR.bar(dl, x, y + fs + 1, w, XR.window(s.chain, s.now), XF.SC_COLOR[s.chain.props[1]] or C.green, 2); end   -- the chain's time, the whole width
    return y + fs + 4;
end

-- The next thing worth doing, as { label, sub, look, fn, right }
local function go_to(s)
    if (Q ~= nil) then
        local it = Q.items[Q.i];
        local label = it and short(it.song) or 'Done';
        local who = (it and it.pian) and Q.title or nil;
        return { label = (it and it.opener) and ('Harp: ' .. label) or label, pic = (it and it.opener) and 'Harp' or (it and it.song) or 'Done', sub = ('%d of %d. Tap = stop'):format(math.min(Q.i, #Q.items), #Q.items),
            sub_color = C.cyan, look = 'lit', right = who, fn = function () queue_stop(nil); note('Stopped.', 2); end };
    end
    local set = set_by_name(cfg.party_set) or cfg.sets[1];
    local self = s.status[s.me];
    if (set ~= nil and self ~= nil and (self.missing > 0 or (self.low ~= nil and self.low < 45))) then
        local sub = self.missing > 0 and ('missing %d of %d'):format(self.missing, #set.songs) or ('first out in ' .. skin.fmt_cd(math.floor(self.low)));
        return { label = (self.count == 0 and 'Sing ' or 'Refresh ') .. set.name, pic = 'Songs: ' .. set.name, sub = sub, sub_color = C.amber, look = 'ready',
            fn = function () sing_set(set, s); end };
    end
    for _, m in ipairs(s.members) do
        local st = s.status[m.id];
        local near = m.here and (m.dist == nil or m.dist <= 20.5);
        if (m.slot ~= 0 and near and st.set ~= nil and (st.missing > 0 or (st.low ~= nil and st.low < 30))) then
            local sub = st.missing > 0 and ('needs %d from %s'):format(st.missing, st.set.name) or ('%s out in %s'):format(st.set.name, skin.fmt_cd(math.floor(st.low)));
            return { label = m.name, pic = 'Pianissimo', sub = sub, sub_color = C.amber, look = 'ready', right = 'Pian.',
                fn = function () queue_start(plan(st.set.songs, m.id, true, s.max, s.now), m.name); end };
        end
    end
    local first = self and self.first or nil;
    return { label = 'All songs up', sub = first and ('next out in ' .. skin.fmt_cd(math.floor(first))) or ('tap to sing ' .. (set and set.name or '')),
        fn = function () if (set ~= nil) then sing_set(set, s); end end };
end

local function set_tile(dl, id, x, y, w, h, st, s)
    local o = { label = st.name, pic = 'Songs: ' .. st.name };   -- (icon audit) the set's picture: xi_icons_map x
    if (state.armed ~= nil) then
        local m = member_by_id(s.members, state.armed.id);
        local ms = m and s.status[m.id] or nil;
        local names = {};
        for _, n in ipairs(st.songs) do names[#names + 1] = tiny(n); end
        o.top = (#st.songs <= 2) and table.concat(names, '+') or ('%d songs'):format(#st.songs);
        o.top_color = C.white;
        if (ms ~= nil and ms.set == st and ms.missing > 0) then o.look = 'ready'; end
    elseif (Q ~= nil and Q.title == st.name) then
        o.top, o.top_color, o.look = ('singing %d/%d'):format(math.min(Q.i, #Q.items), #Q.items), C.cyan, 'lit';
    elseif (st.name == cfg.party_set) then
        local self = s.status[s.me];
        local up = #st.songs - (self and self.missing or #st.songs);
        o.top = ('%d/%d'):format(up, #st.songs);
        if (self ~= nil and self.low ~= nil) then o.top = o.top .. '  ' .. skin.fmt_cd(math.floor(self.low)); end
        o.top_color = C.white;
        o.look = (up < #st.songs or (self ~= nil and self.low ~= nil and self.low < 45)) and 'ready' or 'lit';
    else
        o.top, o.top_color = ('%d songs'):format(#st.songs), C.dim;
        if (st.name == 'Accuracy' and state.sub == 'Kraken Club') then o.top, o.top_color = 'Kraken on', C.amber; end
    end
    if (ptile(dl, id, x, y, w, h, o)) then sing_set(st, s); end
end

local function song_tile(dl, id, x, y, w, h, name, s, foe)
    if (name:sub(1, 1) == '>') then
        local key = name:sub(2);
        if (ptile(dl, id, x, y, w, h, { label = (key == 'Threnody' and 'Thren.' or key) .. ' >', pic = key, top = letters(key) })) then state.chooser = { key = key }; end
        return false;
    end
    local known = knows_spell(name);
    local o = { label = short(name), top = song_letters(name), cd = spell_cd(name), look = (not known) and 'dim' or nil, icon = XI and XI.ma(name) or nil };
    local fam = family_of(name);
    if (fam ~= nil) then o.ref = skin.status_icon(fam); end
    if (foe) then
        local f = s.target and state.foe[s.target.id];
        if (f ~= nil and f[name] ~= nil) then o.look, o.top, o.top_color, o.ref = 'lit', 'on', C.cyan, nil; end
    else
        local tid = state.armed and state.armed.id or s.me;
        local e = has_song(tid, name, s.now);
        if (e ~= nil) then o.look, o.top, o.top_color, o.ref = 'lit', skin.fmt_cd(math.floor(e.exp - s.now)), C.cyan, nil; end
    end
    if (ptile(dl, id, x, y, w, h, o)) then
        if (not known) then
            haptic('error');
            note('You do not know ' .. name .. '.');
            return false;
        end
        if (foe) then
            if (name:find('Horde', 1, true) == nil) then set_extra(false); end
            send(('/ma "%s" <t>'):format(name));
        else
            sing_one(name, s);
        end
        return true;
    end
    return false;
end

local function harp_tile(dl, id, x, y, w, h, s)
    local mode = cfg.harp or 'auto';
    if (ptile(dl, id, x, y, w, h, { label = 'Harp', top = mode, top_color = (mode == 'off') and C.dim or C.cyan,
            look = (mode == 'on' or (mode == 'auto' and state.extra == true)) and 'lit' or nil })) then
        cfg.harp = (mode == 'auto') and 'on' or ((mode == 'on') and 'off' or 'auto');
        save();
    end
end

local function page_songs(dl, x, y, w, rh, s)
    -- row 1: the party
    local at = row(x, w, math.max(#s.members, 3), 4);
    for i, m in ipairs(s.members) do
        local tx, tw = at(i);
        if (chip(dl, '##bb_m' .. m.slot, tx, y, tw, rh, m, s.status[m.id], s)) then
            if (m.slot == 0 or (state.armed ~= nil and state.armed.id == m.id)) then
                state.armed = nil;
            elseif (m.here) then
                state.armed = { id = m.id, name = m.name };
                haptic('tick');
            else
                haptic('error');
            end
        end
    end
    y = y + rh + 4;
    -- row 2: the sets (on the party, or on the picked member)
    local ns = math.min(5, #cfg.sets);
    local at2 = row(x, w, math.max(1, ns), 4);
    for i = 1, ns do
        local tx, tw = at2(i);
        set_tile(dl, '##bb_set' .. i, tx, y, tw, rh, cfg.sets[i], s);
    end
    y = y + rh + 4;
    if (state.armed ~= nil) then
        -- row 3: single songs for the picked member, and a way out
        local at3 = row(x, w, #PIAN_SINGLES + 1, 4);
        for i, name in ipairs(PIAN_SINGLES) do
            local tx, tw = at3(i);
            if (song_tile(dl, '##bb_ps' .. i, tx, y, tw, rh, name, s, false)) then return; end
        end
        local tx, tw = at3(#PIAN_SINGLES + 1);
        if (ptile(dl, '##bb_cancel', tx, y, tw, rh, { label = 'Cancel', top = 'X', top_color = C.red })) then state.armed = nil; end
        return;
    end
    -- row 3: go-to, harp, abilities
    local gw = math.floor(w * 0.30);
    local g = go_to(s);
    if (ptile(dl, '##bb_goto', x, y, gw, rh, { wide = true, label = g.label, pic = g.pic, sub = g.sub, sub_color = g.sub_color, look = g.look, right = g.right })) then
        g.fn();
    end
    local at3 = row(x + gw + 4, w - gw - 4, 5, 4);
    local tx, tw = at3(1);
    harp_tile(dl, '##bb_harp', tx, y, tw, rh, s);
    tx, tw = at3(2);
    local n_cd, t_cd = recast('Nightingale'), recast('Troubadour');
    local both = s.buffs[BUFF['Nightingale']] ~= nil and s.buffs[BUFF['Troubadour']] ~= nil;
    if (ptile(dl, '##bb_nitro', tx, y, tw, rh, { label = 'NiTro', top = 'NT', cd = math.max(n_cd, t_cd), look = both and 'lit' or nil })) then
        if (n_cd == 0) then send(ja_command('Nightingale')); end
        if (t_cd == 0) then state.pending = { at = os.clock() + (n_cd == 0 and 1.3 or 0), command = ja_command('Troubadour') }; end
    end
    for i, name in ipairs({ 'Marcato', 'Soul Voice', 'Clarion Call' }) do
        tx, tw = at3(2 + i);
        ja_tile(dl, '##bb_j' .. i, tx, y, tw, rh, name, s);
    end
end

local function page_sing(dl, x, y, w, rh, s)
    for r, list in ipairs(SINGLES) do
        local at = row(x, w, #list, 4);
        for i, name in ipairs(list) do
            local tx, tw = at(i);
            song_tile(dl, ('##bb_s%d_%d'):format(r, i), tx, y + (r - 1) * (rh + 4), tw, rh, name, s, false);
        end
    end
end

local function page_fight(dl, x, y, w, rh, s)
    local ws = {};
    for _, n in ipairs(WS) do
        if (#ws >= 5) then break; end
        if (has_ws(n)) then ws[#ws + 1] = n; end
    end
    local ready = s.tp >= 1000;
    if (#ws == 0) then
        skin.text(dl, x + 4, y + math.floor((rh - imgui.GetFontSize()) / 2), C.dim, 'No weapon skills for the weapon in hand.');
    else
        local at = row(x, w, #ws, 4);
        for i, n in ipairs(ws) do
            local tx, tw = at(i);
            local lab = n:gsub(' Blade$', '');
            local res = s.chain and s.chain.closable and XC.result_ws(s.chain.props, n) or nil;
            if (ptile(dl, '##bb_ws' .. i, tx, y, tw, rh, XR.ws_opts({ label = lab, top = lab:sub(1, 3), look = ready and 'ready' or 'normal', badge = res and res:sub(1, 4) or nil, fx_sc = res, icon = XI and XI.ws(n) or nil },
                    s.tp, s.tp_bonus, res and XR.window(s.chain, s.now) or nil, n))) then
                if (ready) then XR.fire(n, send); else haptic('error'); end   -- engaged: /ws; not engaged on a monster: the packet, then /attack (xi_wsq)
            end
            if (res ~= nil) then   -- it would close the chain on your target: that skillchain's element, in place
                local c = XF.SC_COLOR[res] or { 140, 230, 170 };
                dl:AddRectFilled({ tx + 2, y + 2 }, { tx + tw - 2, y + rh - 2 }, rgba(c[1], c[2], c[3], 55), 4);
                XF.fx(dl, XF.FX_OF[res], tx + 2, y + 2, tw - 4, rh - 4, s.now, 1.4);
                dl:AddRect({ tx, y }, { tx + tw, y + rh }, rgba(c[1], c[2], c[3], math.floor(170 + 85 * math.sin(s.now * 5))), 6, 0, 2);
            end
        end
    end
    y = y + rh + 4;
    local at2 = row(x, w, #FOE_SONGS, 4);
    for i, name in ipairs(FOE_SONGS) do
        local tx, tw = at2(i);
        song_tile(dl, '##bb_f' .. i, tx, y, tw, rh, name, s, true);
    end
    y = y + rh + 4;
    local list = {};
    for _, n in ipairs({ 'Nightingale', 'Troubadour', 'Marcato', 'Tenuto' }) do
        if (knows(n)) then list[#list + 1] = n; end
    end
    for _, n in ipairs(SUB[state.subjob or ''] or {}) do
        if (#list < 6 and knows(n)) then list[#list + 1] = n; end
    end
    if (#list > 0) then
        local at3 = row(x, w, math.max(4, #list), 4);
        for i, n in ipairs(list) do
            local tx, tw = at3(i);
            ja_tile(dl, '##bb_a' .. i, tx, y, tw, rh, n, s);
        end
    end
end

local function page_gear(dl, x, y, w, rh, s)
    local at = row(x, w, #STANCES, 4);
    for i, st in ipairs(STANCES) do
        local tx, tw = at(i);
        if (ptile(dl, '##bb_st' .. i, tx, y, tw, rh, { label = st.label, top = letters(st.label), look = state.main == st.main and 'lit' or nil })) then
            lac_send(st.key);
        end
    end
    y = y + rh + 4;
    local at2 = row(x, w, 5, 4);
    for i, sb in ipairs(SUBS) do
        local tx, tw = at2(i);
        if (ptile(dl, '##bb_sb' .. i, tx, y, tw, rh, { label = sb.label, top = letters(sb.label), look = state.sub == sb.sub and 'lit' or nil })) then
            lac_send('sub ' .. sb.key);
        end
    end
    local tx, tw = at2(4);
    if (ptile(dl, '##bb_max', tx, y, tw, rh, { label = 'Max songs', top = tostring(cfg.max_songs or 4), top_color = C.white })) then
        cfg.max_songs = ((cfg.max_songs or 4) >= 4) and 2 or ((cfg.max_songs or 4) + 1);
        save();
    end
    tx, tw = at2(5);
    harp_tile(dl, '##bb_harp2', tx, y, tw, rh, s);
    y = y + rh + 4;
    local at3 = row(x, w, 3, 4);
    tx, tw = at3(1);
    if (ptile(dl, '##bb_mage', tx, y, tw, rh, { label = 'Ballads for casters', top = cfg.mage_auto and 'expected' or 'not expected',
            top_color = cfg.mage_auto and C.cyan or C.dim, look = cfg.mage_auto and 'lit' or nil })) then
        cfg.mage_auto = not cfg.mage_auto;
        save();
    end
    tx, tw = at3(2);
    if (ptile(dl, '##bb_forget', tx, y, tw, rh, { label = 'Forget who has what', top = 'reset', top_color = C.dim })) then
        state.songs, state.assign, state.foe = {}, {}, {};
        note('Tracked songs cleared.', 3);
    end
    tx, tw = at3(3);
    if (ptile(dl, '##bb_status', tx, y, tw, rh, { label = 'Gear status', top = 'to chat', top_color = C.dim })) then lac_send('status'); end
end

-- Carol / Etude / Threnody: the ones you know, and a way back
local function page_chooser(dl, x, y, w, rh, s)
    local c = CHOICES[state.chooser.key];
    local list = {};
    for _, n in ipairs(c.list) do
        if (#list < 14 and knows_spell(n)) then list[#list + 1] = n; end
    end
    local per = 5;
    local at = row(x, w, per, 4);
    for i, n in ipairs(list) do
        local r, col = math.floor((i - 1) / per), (i - 1) % per + 1;
        local tx, tw = at(col);
        if (song_tile(dl, '##bb_c' .. i, tx, y + r * (rh + 4), tw, rh, n, s, c.target == 'foe')) then
            state.chooser = nil;
            return;
        end
    end
    local tx, tw = at(per);
    if (ptile(dl, '##bb_back', tx, y + 2 * (rh + 4), tw, rh, { label = 'Back', top = '<', top_color = C.white })) then state.chooser = nil; end
    if (#list == 0) then skin.text(dl, x + 4, y + 4, C.dim, 'None of these songs are known.'); end
end

local function phone_draw(w, h)
    local s = state.phone_s;
    imgui.SetWindowFontScale(0.62);
    if (s == nil or not state.is_brd) then
        imgui.TextDisabled('bardband: waiting for the game.');
        return;
    end
    if (KB.level_page(w, h, 'BRD')) then return; end   -- leveling: only what works now (xi_usable)
    if (KB.matte()) then   -- the Matte black look (xi_matte): the five tabs (xi_tabs), its own pages in them
        local c = s.chain;
        local win = c and XR.window(c, s.now) or nil;
        local wc = win and XR.col(win, XF.SC_COLOR[c.props[1]] or C.green) or nil;
        local o = { tp = s.tp, tp_bonus = s.tp_bonus, chain = c, win = win, win_color = wc };
        if (state.note ~= nil and s.now < state.note_till) then o.note, o.note_color = state.note, C.amber;
        elseif (state.armed ~= nil) then
            o.note, o.note_color = ('%s: %d of %d songs'):format(state.armed.name, #songs_on(state.armed.id, s.now), s.max), C.cyan;
        elseif (Q ~= nil) then
            o.note = ('%s %d/%d%s'):format(Q.wait and 'wait' or 'singing', math.min(Q.i, #Q.items), #Q.items, Q.wait and (': ' .. Q.wait) or '');
            o.note_color = Q.wait and C.amber or C.cyan;
        elseif (win ~= nil) then o.note, o.note_color = XR.note(c, s.now, wc);
        else
            local first = nil;
            for _, e in ipairs(songs_on(s.me, s.now)) do if (first == nil or e.exp - s.now < first) then first = e.exp - s.now; end end
            if (first ~= nil) then o.extra, o.extra_color = 'next ' .. skin.fmt_cd(math.floor(first)), (first < 30) and C.amber or nil; end
        end
        if (state.chooser ~= nil) then   -- one kind of song picked: its list, till one is sung or Back
            local PC = state.chooser.P or { page = 1 };
            state.chooser.P = PC;
            if (KB.matte_pages(w, h, PC, { { name = state.chooser.key, draw = function (dl, x, y, pw, rh) page_chooser(dl, x, y, pw, rh, s); end } }, s, o)) then
                P.swiping = PC.swiping; return;
            end
        end
        local function own(f) return function (dl, x, y, pw, rh) f(dl, x, y, pw, rh, state.phone_s); end; end
        if (KB.own_tabs(w, h, 'BRD', P, { fight = own(page_fight), gear = own(page_gear),
                menus = { { name = 'SONG SETS', label = 'Song sets', pic = 'Victory March', draw = own(page_songs) }, { name = 'SONGS', label = 'Songs', pic = 'Valor Minuet V', draw = own(page_sing) } } }, o)) then return; end
    end
    local ok, err = pcall(function ()
        local dl = imgui.GetWindowDrawList();
        local x, y = v2(imgui.GetCursorScreenPos());
        local dx = 0;
        local held = imgui.IsMouseDown(0);
        if (held or imgui.IsMouseReleased(0)) then dx = v2(imgui.GetMouseDragDelta(0, 0)); end
        P.swiping = math.abs(dx) > 22;
        local span = w + 12;
        local takeover = state.chooser ~= nil;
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
        local fsub = (not takeover) and KB.fan_step(P, #PAGES, dx) or nil;   -- (fan paging) landscape's fans: the page's tens
        local npg, cpg = #PAGES, P.page;
        if (fsub ~= nil) then npg, cpg = KB.fan_dots(P, #PAGES); end
        local land = XL.on();
        if (land) then imgui.SetWindowFontScale(XL.FONT); end   -- landscape's narrow tiles
        local avail;
        if (land) then   -- landscape: the bar (dots, TP and its bonus) and a 4 by 4 page; no header strip
            y = XL.bar(dl, x, y, w, npg, cpg, s.tp, s.tp_bonus, s.chain and XR.chain_info(s.chain, s.now, XF.SC_COLOR[s.chain.props[1]] or C.green) or nil);
            avail = h - XL.BAR - 2;
        else
            y = phone_header(dl, x, y, w, s);
            avail = h - (imgui.GetFontSize() + 4) - 2;
        end
        if (not land and KB.equip ~= nil) then w = KB.equip(dl, x, y, w, avail); end   -- worn gear: stays while the pages swipe
        local rh = math.max(24, math.floor((avail - 8) / 3));
        local function draw_page(i, px)
            imgui.PushID('bb_page' .. i);
            if (land) then XL.begin(px, y, w, avail, i, fsub); end
            if (i == 1) then page_songs(dl, px, y, w, rh, s);
            elseif (i == 2) then page_sing(dl, px, y, w, rh, s);
            elseif (i == 3) then page_fight(dl, px, y, w, rh, s);
            else page_gear(dl, px, y, w, rh, s); end
            XL.finish();
            imgui.PopID();
        end
        if (takeover) then
            if (land) then XL.begin(x, y, w, avail, 'takeover'); end
            page_chooser(dl, x, y, w, rh, s);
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
    if (not ok) then imgui.TextColored({ 1, 0.5, 0.4, 1 }, 'bardband: ' .. tostring(err)); end
end

local function phone_sync(on)
    if (not PHONE) then return; end
    if (on and not P.shown) then
        P.shown = xi.panel.page('BRD', phone_draw, 5) and true or false;
    elseif (not on and P.shown) then
        xi.panel.remove('BRD');
        P.shown = false;
    end
end

---------------------------------------------------------------------------
-- Events
---------------------------------------------------------------------------
ashita.events.register('d3d_present', 'bardband_present', function ()
    local me = my_id();
    if (me == nil or me == 0) then phone_sync(false); return; end
    local pm = AshitaCore:GetMemoryManager():GetPlayer();
    local jid = pm:GetMainJob();
    if (jid ~= state.last_job) then
        state.last_job = jid;
        state.arm, state.pending, state.armed, state.chooser = {}, nil, nil, nil;
        state.extra = nil;   -- the profile reloads with its flag off: say it again
        Q = nil;
        P.page, P.off = 1, 0;
    end
    state.is_brd = jid == BRD;
    phone_sync(state.is_brd);
    if (not state.is_brd) then state.phone_s = nil; return; end

    local now = os.clock();
    if (now - state.scan_at >= 0.2) then
        state.scan_at = now;
        pcall(scan);
    end
    if (state.pending ~= nil and now >= state.pending.at) then
        send(state.pending.command);
        state.pending = nil;
    end
    if (state.casting and now - state.cast_at > 15) then state.casting = false; end
    local buffs = read_buffs();
    local members = read_party();
    local s = {
        now = now, me = me,
        pulse = 0.5 + 0.5 * math.sin(now * 8),
        tp = party():GetMemberTP(0) or 0,
        buffs = buffs,
        members = members,
        target = target_info(),
        max = max_songs(buffs),
        status = {},
    };
    -- the chain on your target (closable ~3 s after the hit), and the weapons' TP bonus (xi_tp)
    for id, c in pairs(CHAINS) do if (now >= c.till) then CHAINS[id] = nil; end end
    s.chain = s.target and CHAINS[s.target.id] or nil;
    if (s.chain ~= nil) then s.chain.closable = now >= (s.chain.at or 0); end
    s.tp_bonus = XT.bonus(item_name(equipped(0)), item_name(equipped(1)), item_name(equipped(2)), true);
    pcall(function ()   -- magic burst nodules whenever the subjob can burst (xi_mb); BRD's songs never do
        local c = s.chain;
        local items = (c ~= nil and c.sc ~= nil) and XM.options(c.sc, {}) or nil;
        if (items ~= nil and #items == 0) then items = nil; end
        for _, it in ipairs(items or NODULES.items or {}) do
            it.cd = XM.cd(it);
            it.tap = it.tap or function (item) if (state.casting) then return false, 'casting'; end send(item.cmd); haptic('tick'); end;   -- (casting: xi_burstq asks again)
        end
        NODULES:draw(items ~= nil, items, { pulse = s.pulse, refuse = function () haptic('error'); end, on_error = function (e) msg('burst nodules: ' .. e); end,
            win = items ~= nil and { left = c.till - now, span = c.till - (c.hit or c.at or now) } or nil });   -- the burst window's time left
    end);
    pcall(sync_self, buffs, now);
    pcall(sync_party, members, now);
    for _, m in ipairs(members) do s.status[m.id] = member_status(m, now); end
    if (state.armed ~= nil and member_by_id(members, state.armed.id) == nil) then state.armed = nil; end
    state.phone_s = s;
    if (Q ~= nil) then
        local ok, err = pcall(queue_step, s);
        if (not ok) then Q = nil; note('Queue error: ' .. tostring(err), 6); end
    elseif (not state.casting and now - state.extra_at > 1.0 and now - state.finish_at > 0.6) then
        -- keep the profile's harp flag right for songs cast by hand (menu, macros)
        set_extra(harp_wanted(#songs_on(me, now), s.max, false));
    end
end);

ashita.events.register('packet_in', 'bardband_packet_in', function (e)
    pcall(KB.level_packet, e);
    if (e.id == 0x028) then
        pcall(on_action, e);
    elseif (e.id == 0x029) then
        pcall(on_message, e);
    elseif (e.id == 0x076) then
        pcall(on_party_icons, e);
    elseif (e.id == 0x00A) then
        state.foe = {};
        state.casting = false;
        CHAINS = {};
    end
end);

local function list_sets()
    for i, st in ipairs(cfg.sets) do
        msg(('%d. %s%s: %s'):format(i, st.name, st.name == cfg.party_set and ' (party)' or '', table.concat(st.songs, ', ')));
    end
end

ashita.events.register('command', 'bardband_command', function (e)
    local args = e.command:args();
    if (#args == 0) then return; end
    local c = args[1]:lower();
    if (c == '/lac' and args[2] and args[2]:lower() == 'fwd' and args[3] and args[3]:lower() == 'extrasongs') then
        -- typed or F10: follow it (not blocked: LuAshitacast still gets it)
        local a = args[4] and args[4]:lower() or nil;
        if (a == 'on') then state.extra = true; elseif (a == 'off') then state.extra = false;
        else
            state.extra = not (state.extra == true);
            cfg.harp = state.extra and 'on' or 'off';   -- a toggle by hand is a choice: leave auto
        end
        state.extra_at = os.clock();
        return;
    end
    if (c ~= '/bardband' and c ~= '/bb') then return; end
    e.blocked = true;
    local sub = args[2] and args[2]:lower() or '';
    if (sub == 'sets') then
        list_sets();
    elseif (sub == 'set') then
        local name, songs = e.command:match('^%S+%s+%S+%s+(.-)%s*=%s*(.+)$');
        if (name == nil or name == '') then msg('Usage: /bb set Name = Honor March, Victory March, Valor Minuet V'); return; end
        local list = {};
        for part in songs:gmatch('[^,]+') do
            local song = part:gsub('^%s+', ''):gsub('%s+$', '');
            if (song ~= '') then
                if (spell_id(song) == nil) then msg('Unknown song: ' .. song); return; end
                list[#list + 1] = song;
            end
        end
        if (#list == 0 or #list > 5) then msg('A set holds 1 to 5 songs.'); return; end
        local st = set_by_name(name);
        if (st ~= nil) then st.songs = list;
        elseif (#cfg.sets >= 5) then msg('Five sets is the limit. /bb del <Name> first.'); return;
        else cfg.sets[#cfg.sets + 1] = { name = name, songs = list }; end
        save();
        msg(('Set %s: %s'):format(name, table.concat(list, ', ')));
    elseif (sub == 'del') then
        local name = e.command:match('^%S+%s+%S+%s+(.-)%s*$');
        for i, st in ipairs(cfg.sets) do
            if (st.name:lower() == (name or ''):lower()) then
                table.remove(cfg.sets, i);
                save();
                msg('Removed ' .. st.name .. '.');
                return;
            end
        end
        msg('No such set.');
    elseif (sub == 'stop') then
        queue_stop(nil);
        msg('Queue stopped.');
    elseif (sub == 'max') then
        local n = tonumber(args[3] or '');
        if (n == nil or n < 2 or n > 5) then msg('Usage: /bb max 2-5'); return; end
        cfg.max_songs = math.floor(n);
        save();
        msg('Max songs: ' .. cfg.max_songs);
    elseif (sub == 'harp') then
        local m = args[3] and args[3]:lower() or '';
        if (m ~= 'auto' and m ~= 'on' and m ~= 'off') then msg('Usage: /bb harp auto|on|off'); return; end
        cfg.harp = m;
        save();
        msg('Harp: ' .. m);
    elseif (sub == 'debug') then
        local now, parts = os.clock(), {};
        for id, list in pairs(read_buffs()) do
            if (id >= 195 and id <= 222) then
                for _, secs in ipairs(list) do parts[#parts + 1] = ('%d:%ds'):format(id, math.floor(secs)); end
            end
        end
        msg('Game song icons on me: ' .. (#parts > 0 and table.concat(parts, ' ') or 'none'));
        parts = {};
        for _, e in ipairs(songs_on(my_id(), now)) do
            parts[#parts + 1] = ('%s(%d) %ds%s'):format(e.name, e.buff, math.floor(e.exp - now), e.generic and '*' or '');
        end
        msg('Band thinks: ' .. (#parts > 0 and table.concat(parts, ', ') or 'none'));
    elseif (sub == 'reset') then
        state.songs, state.assign, state.foe = {}, {}, {};
        msg('Tracked songs cleared.');
    else
        msg('Phone band for BRD. /bb sets | set Name = songs | del Name | stop | max N | harp auto|on|off | reset | debug');
    end
end);

ashita.events.register('unload', 'bardband_unload', function ()
    if (PHONE and P.shown) then xi.panel.remove('BRD'); end
    save();
    skin.release();
end);

KB.own_shown = function () return P.shown ~= nil and P.shown ~= false; end   -- (/bands answers in the band on screen)
