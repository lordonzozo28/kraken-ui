-- mock.lua: a made-up game for the Full UI preview (party, alliance, buffs, monsters, bags, pool).
local M = { clock = 100 };

local JOBS = { [1] = 'WAR', [2] = 'MNK', [3] = 'WHM', [4] = 'BLM', [5] = 'RDM', [6] = 'THF', [7] = 'PLD', [8] = 'DRK', [9] = 'BST',
    [10] = 'BRD', [11] = 'RNG', [12] = 'SAM', [13] = 'NIN', [14] = 'DRG', [15] = 'SMN', [16] = 'BLU', [17] = 'COR', [18] = 'PUP',
    [19] = 'DNC', [20] = 'SCH', [21] = 'GEO', [22] = 'RUN' };

-- the party: slot 0..17
M.members = {
    [0] = { name = 'Rinna', job = 4, lvl = 99, sub = 5, slvl = 49, hp = 1840, hpp = 92, mp = 1712, mpp = 81, tp = 640, zone = 133, sid = 0x10001, tidx = 1024 },
    [1] = { name = 'Lyralinde', job = 3, lvl = 99, sub = 20, slvl = 49, hp = 2210, hpp = 100, mp = 1300, mpp = 64, tp = 230, zone = 133, sid = 0x10002, tidx = 1025 },
    [2] = { name = 'Torvin', job = 7, lvl = 99, sub = 22, slvl = 49, hp = 3105, hpp = 41, mp = 640, mpp = 55, tp = 1210, zone = 133, sid = 0x10003, tidx = 1026 },
    [3] = { name = 'Kaito', job = 12, lvl = 99, sub = 1, slvl = 49, hp = 2480, hpp = 18, mp = 0, mpp = 0, tp = 2950, zone = 133, sid = 0x10004, tidx = 1027 },
    [4] = { name = 'Mirabelle', job = 17, lvl = 99, sub = 13, slvl = 49, hp = 2020, hpp = 100, mp = 420, mpp = 100, tp = 0, zone = 230, sid = 0x10005, tidx = 0 },
    [5] = { name = 'Brakk', job = 1, lvl = 99, sub = 19, slvl = 49, hp = 2990, hpp = 77, mp = 0, mpp = 0, tp = 980, zone = 133, sid = 0x10006, tidx = 1029 },
};
M.alliance_on = false;

-- (step B) spells and abilities for the Magic / Abilities pages: a BLM 99 / RDM 49 (job ids 4 / 5: LevelRequired[5] / [6])
local function sp(name, typ, mp, targets, blm, rdm, index)
    local lv = {}; for j = 1, 24 do lv[j] = -1; end
    lv[5], lv[6] = blm or -1, rdm or -1;
    return { Name = { name, name }, Type = typ, ManaCost = mp, Targets = targets, LevelRequired = lv, Index = index };
end
M.SPELLS = {
    [1] = sp('Cure', 1, 8, 31, -1, 3, 1), [2] = sp('Cure II', 1, 24, 31, -1, 14, 2), [23] = sp('Dia', 1, 7, 32, -1, 1, 23),
    [43] = sp('Protect', 1, 9, 31, -1, 7, 43), [57] = sp('Haste', 1, 40, 31, -1, 48, 57), [108] = sp('Regen', 1, 15, 31, -1, 21, 108),
    [144] = sp('Fire', 2, 7, 32, 13, 19, 144), [146] = sp('Fire III', 2, 63, 32, 62, -1, 146), [148] = sp('Fire V', 2, 228, 32, 87, -1, 148),
    [149] = sp('Blizzard', 2, 8, 32, 17, 24, 149), [153] = sp('Blizzard V', 2, 255, 32, 89, -1, 153),
    [164] = sp('Thunder VI', 2, 337, 32, 99, -1, 164), [176] = sp('Firaga III', 2, 312, 32, 81, -1, 176),
    [204] = sp('Flare II', 2, 280, 32, 98, -1, 204), [219] = sp('Comet', 2, 315, 32, 94, -1, 219),
    [253] = sp('Sleep', 2, 19, 32, 20, 25, 253), [258] = sp('Bind', 2, 8, 32, 7, 11, 258),
    [260] = sp('Dispel', 2, 25, 32, -1, 32, 260),
    [356] = sp('Death', 2, 666, 32, 99, -1, 356), [361] = sp('Blink', 1, 20, 1, 19, 23, 361),
    [896] = sp('Shantotto', 8, 0, 1, -1, -1, 896), [898] = sp('Kupipi', 8, 0, 1, -1, -1, 898), [952] = sp('Joachim', 8, 0, 1, -1, -1, 952),
    [218] = sp('Meteor', 2, 418, 32, 99, -1, 218),
};
M.SPELLS[218].known = false;   -- (not learned: never listed)
M.spell_cd = { [148] = 9, [219] = 74, [253] = 3 };
local function ab(name, tp, targets, timer, mp)
    return { Name = { name, name }, TPCost = tp or 0, ManaCost = mp or 0, Targets = targets or 1, RecastTimerId = timer or -1 };
end
M.ABILS = {
    [0x200 + 38] = ab('Elemental Seal', 0, 1, 38), [0x200 + 35] = ab('Mana Wall', 0, 1, 39), [0x200 + 59] = ab('Manawell', 0, 5, 35),
    [0x200 + 45] = ab('Cascade', 0, 1, 12), [0x200 + 37] = ab('Enmity Douse', 0, 32, 34), [0x200 + 98] = ab('Convert', 0, 1, 49),
    [0x200 + 0] = ab('Manafont', 0, 1, 0),
    [0x5c] = ab('Myrkr', 0, 1), [0x5a] = ab('Shattersoul', 0, 32), [0x63] = ab('Retribution', 0, 32), [0x64] = ab('Spirit Taker', 0, 32),
};
M.abil_cd = { { 38, 412 }, { 34, 21 } };
local ALLY = {
    [6] = 'Selene', [7] = 'Osric', [8] = 'Pippa', [9] = 'Rho', [10] = 'Vantablack', [11] = 'Quill',
    [12] = 'Ilsabet', [13] = 'Garm', [14] = 'Nox',
};
local ally_cache = {};
M.solo = false;   -- layout V2 states: the player alone (no party cards)
local function mem(i)
    if (M.solo and i > 0) then return nil; end
    local m = M.members[i];
    if (m == nil and M.alliance_on and ALLY[i]) then
        if (ally_cache[i]) then return ally_cache[i]; end
        m = { name = ALLY[i], job = (i % 22) + 1, lvl = 99, sub = 1, slvl = 49, hp = 1500 + i * 40, hpp = 100 - (i * 13) % 90, mp = 500, mpp = 60, tp = (i * 397) % 3000,
            zone = (i == 13) and 230 or 133, sid = 0x20000 + i, tidx = 1100 + i };
        ally_cache[i] = m;
    end
    return m;
end
M.mem = mem;

M.target_index = 1026;   -- Torvin
M.buffs = { 33, 40, 41, 43, 251, 4, 13, 116 };
M.buff_secs = { [33] = 178, [40] = 1720, [41] = 1690, [43] = 84, [251] = 3400, [4] = 22, [13] = 61, [116] = 412 };
local BUFF_NAMES = { [33] = 'Haste', [40] = 'Protect', [41] = 'Shell', [43] = 'Refresh', [251] = 'Food', [4] = 'Paralysis', [13] = 'Slow',
    [116] = 'Phalanx', [42] = 'Regen', [39] = 'Aquaveil', [36] = 'Blink', [37] = 'Stoneskin', [94] = 'Enfire', [3] = 'Poison', [6] = 'Silence',
    [71] = 'Sneak', [612] = 'Colure Active' };   -- (round 15: two effects with no picture and a name: their initials; 580 has neither)
M.party_icons = { [0x10002] = { 33, 40, 41, 42 }, [0x10003] = { 40, 41, 37, 36, 116, 33, 3 }, [0x10004] = { 33, 6 }, [0x10006] = { 40, 41 } };

-- monsters (entity index -> data)
M.mobs = {
    [210] = { name = 'Apex Toad', dist = 4.2, hpp = 72, claim = 0x10001 },
    [214] = { name = 'Apex Bat', dist = 8.9, hpp = 100, claim = 0 },
    [233] = { name = 'Locus Ghost Crab', dist = 14.1, hpp = 46, claim = 0x99999 },
    [251] = { name = 'Craklaw', dist = 22.5, hpp = 100, claim = 0 },
    [262] = { name = 'Apex Eft', dist = 27.8, hpp = 9, claim = 0x10003 },
};
-- NPCs and other players (layout V2's situations); the player's own status (0 idle, 1 engaged, 2 KO)
M.npcs = { [301] = { name = 'Home Point #2', dist = 3.4 }, [305] = { name = 'Rhea Myuliah', dist = 4.8 } };
M.pcs = { [1300] = { name = 'Vantablack', dist = 5.2, sid = 0x30001 } };
M.my_status = 0;
function M.dist2(i) local m = M.mobs[i] or M.npcs[i] or M.pcs[i]; if (m) then return m.dist * m.dist; end return 9 + (i % 7) * 4; end
function M.index_of_sid(sid)
    if (sid >= 0x01000000) then return sid % 4096; end
    for i, m in pairs(M.members) do if (m.sid == sid) then return m.tidx; end end
    return 0;
end

-- the game's own names and item data (res/realres.lua, dumped from the install by resdump/resdump.lua; see
-- run_all.sh), else the stand-ins below
local HERE = (arg and arg[0] and arg[0]:match('^(.*)/')) or '.';
local okr, REAL = pcall(dofile, HERE .. '/res/realres.lua');
if (not okr or type(REAL) ~= 'table') then REAL = nil; end
M.real = REAL ~= nil;

-- bags: [bag] = { { id, count, flags } } (real item ids)
M.items = {
    [0] = {
        { 4116, 12 }, { 4132, 8 }, { 4151, 3 }, { 4144, 1 }, { 6468, 4 }, { 4096, 45 }, { 4097, 12 }, { 4102, 7 },
        { 23468, 1, 5 }, { 23423, 1 }, { 28420, 1 }, { 11362, 1 }, { 2488, 99 }, { 1455, 51 }, { 4155, 2 }, { 4154, 6 },
        { 4181, 1 }, { 28540, 1 }, { 4365, 3 }, { 17040, 1 }, { 21160, 1, 5 }, { 26419, 1 }, { 4175, 1 },
    },
    [5] = { { 4112, 30 }, { 2184, 4 }, { 4096, 12 }, { 4128, 20 } },
    [6] = { { 4151, 20 } },
    [8] = { { 23490, 1 }, { 23775, 1 }, { 23759, 1 }, { 26419, 1 } },
    [10] = {},
};
M.equipped = { [0] = 21, [1] = 22, [4] = 10, [5] = 9, [10] = 11, [6] = 8 * 256 + 1 };   -- staff, shield, hat, coat, belt; gauntlets (Wardrobe)
M.bag_max = { [0] = 81, [5] = 80, [6] = 80, [7] = 80, [8] = 80, [10] = 80, [11] = 80, [12] = 80, [13] = 0, [14] = 0, [15] = 0, [16] = 0, [1] = 80, [9] = 80, [2] = 80, [4] = 80, [3] = 0 };
local ITEMS = {
    [4116] = { 'Hi-Potion', 7, 1 }, [4132] = { 'Hi-Ether', 7, 1 }, [4151] = { 'Echo Drops', 7, 1 }, [4144] = { 'Hi-Elixir', 7, 1 },
    [6468] = { 'Sublime Sushi', 1, 1 }, [4096] = { 'Fire Crystal', 8, 0 }, [4097] = { 'Ice Crystal', 8, 0 }, [4102] = { 'Light Crystal', 8, 0 },
    [23468] = { 'Arch. Coat +3', 5, 0, 0x20 }, [23423] = { 'Wicce Petasos +3', 5, 0, 0x10 }, [28420] = { 'Fotia Belt', 5, 0, 0x400 },
    [11362] = { 'Twilight Mail', 5, 0, 0x20 }, [2488] = { 'Alexandrite', 1, 0 }, [1455] = { '1 Byne Bill', 1, 0 }, [4155] = { 'Remedy', 7, 1 },
    [4154] = { 'Holy Water', 7, 1 }, [4181] = { 'Instant Warp', 7, 1 }, [28540] = { 'Warp Ring', 5, 1, 0x6000 }, [4365] = { 'Rolanberry', 7, 1 },
    [17040] = { 'Warp Cudgel', 4, 1, 0x03 }, [21160] = { 'Marin Staff +1', 4, 0, 0x01 }, [26419] = { 'Ammurapi Shield', 5, 0, 0x02 },
    [4112] = { 'Potion', 7, 1 }, [2184] = { 'Imp. Brz. Piece', 1, 0 }, [786] = { 'Ruby', 1, 0 }, [16602] = { 'Perdu Sword', 4, 0, 1 },
    [23490] = { 'Wicce Coat +3', 5, 0, 0x20 }, [23775] = { 'Nyame Gauntlets', 5, 0, 0x40 }, [23759] = { 'Agwu\'s Cap', 5, 0, 0x10 },
    [4128] = { 'Ether', 7, 1 }, [4175] = { 'Vile Elixir +1', 7, 1 },
};
local DESC = { [4116] = 'This potion instantly restores some HP.' };
if (REAL) then
    for id, r in pairs(REAL.items or {}) do
        ITEMS[id] = { r.name, r.type, r.targets, r.slots };
        DESC[id] = r.desc or '';   -- (r17o) its lines as the host gives them (the description's own line breaks)
    end
end

M.pool = { { 786, 1, 0, 'Kaito', 842 }, { 16602, 1, 0, nil, 0 }, { 4116, 2, 0, 'Rinna', 312 } };
M.pool_on = true;
-- (round 14) the lists' flags: Rare / Ex on the resource, Aug in the item's extra bytes
M.rflags = { [28540] = 0xC000, [4181] = 0x4000, [21160] = 0xC000, [23468] = 0x4000, [4175] = 0x8000 };
M.extra = { [26419] = string.char(2, 0, 0, 0), [11362] = string.char(3, 0, 0, 0) };
-- (items parity: scenarios_items.lua) what the game's Items window shows of an item beyond its name: level, jobs (a bit
-- per job id), charges, recast, use time, item level, and the name its questions use (the log name)
M.item_more = {
    [28540] = { Level = 1, Jobs = 0x7FFFFE, MaxCharges = 1, RecastDelay = 600, CastTime = 8, LogNameSingular = { 'warp ring', '' } },
    [23468] = { Level = 99, ItemLevel = 119, Jobs = 0x10, LogNameSingular = { "archmage's coat +3", '' } },
    [4181] = { MaxCharges = 1, CastTime = 3 },
    [4116] = { LogNameSingular = { 'hi-potion', '' } },
};
M.key_items = { 2972, 3072, 3073, 3074, 1, 2, 3, 4, 5, 6, 7, 8, 9, 10 };
local KI = { [2972] = 'Founder king\'s orb', [3072] = '♪Chocobo companion', [3073] = '♪Raptor companion', [3074] = '♪Tiger companion',
    [1] = 'Zeruhn report', [2] = 'Magicite: Optistone', [3] = 'Magicite: Aurastone', [4] = 'Magicite: Orastone', [5] = 'Airship pass',
    [6] = 'Map of the Jeuno area', [7] = 'Tenshodo invitation', [8] = 'Rhapsody in white', [9] = 'Rhapsody in umber', [10] = 'Prismatic hourglass' };
if (REAL) then for id, n in pairs(REAL.ki or {}) do if (id < 3000) then KI[id] = n; end end end
if (REAL) then for id, n in pairs(REAL.buffs or {}) do BUFF_NAMES[id] = n; end end

-------------------------------------------------------------------------- the managers
local function obj(t) return setmetatable(t, { __index = function () return function () return 0; end; end }); end

function M.core(REG)
    local party = obj({
        GetMemberIsActive = function (_, i) return mem(i) and 1 or 0; end,
        GetMemberName = function (_, i) local m = mem(i); return m and m.name or ''; end,
        GetMemberMainJob = function (_, i) local m = mem(i); return m and m.job or 0; end,
        GetMemberMainJobLevel = function (_, i) local m = mem(i); return m and m.lvl or 0; end,
        GetMemberSubJob = function (_, i) local m = mem(i); return m and m.sub or 0; end,
        GetMemberSubJobLevel = function (_, i) local m = mem(i); return m and m.slvl or 0; end,
        GetMemberHP = function (_, i) local m = mem(i); return m and m.hp or 0; end,
        GetMemberMP = function (_, i) local m = mem(i); return m and m.mp or 0; end,
        GetMemberTP = function (_, i) local m = mem(i); return m and m.tp or 0; end,
        GetMemberHPPercent = function (_, i) local m = mem(i); return m and m.hpp or 0; end,
        GetMemberMPPercent = function (_, i) local m = mem(i); return m and m.mpp or 0; end,
        GetMemberZone = function (_, i) local m = mem(i); return m and m.zone or 0; end,
        GetMemberServerId = function (_, i) local m = mem(i); return m and m.sid or 0; end,
        GetMemberTargetIndex = function (_, i) local m = mem(i); return m and m.tidx or 0; end,
        GetStatusIconsServerId = function (_, i) local m = mem(i + 1); return m and m.sid or 0; end,
        GetStatusIcons = function (_, i) local m = mem(i + 1); local t = {}; local l = m and M.party_icons[m.sid] or {};
            for k = 1, 32 do t[k] = l[k] or 255; end return t; end,
    });
    local player = obj({
        GetBuffs = function () local t = {}; for k = 0, 31 do t[k] = M.buffs[k + 1] or 255; end return t; end,
        GetStatusTimers = function ()
            local t = {};
            local base = (os.time() - 0x3C307D70) * 60;
            for k = 0, 31 do local id = M.buffs[k + 1]; t[k] = id and (base + (M.buff_secs[id] or 0) * 60) or 0x7FFFFFFF; end
            return t;
        end,
        GetMainJob = function () return M.main_job or 4; end, GetMainJobLevel = function () return 99; end, GetSubJob = function () return M.sub_job or 5; end,
        GetJobLevel = function (_, j) return ({ 99, 75, 99, 99, 99, 99, 62, 30, 0, 99, 45, 99, 99, 18, 99, 0, 37, 0, 99, 99, 99, 50 })[j] or 0; end,
        GetSubJobLevel = function () return 49; end, GetHPMax = function () return 2000; end, GetMPMax = function () return 2110; end,
        GetStat = function (_, i) return ({ 99, 104, 96, 101, 148, 120, 110 })[i + 1]; end,
        GetStatModifier = function (_, i) return ({ 12, 30, 18, 22, 118, 74, 40 })[i + 1]; end,
        GetAttack = function () return 612; end, GetDefense = function () return 880; end, GetNation = function () return 2; end,
        GetRank = function () return 10; end, GetExpCurrent = function () return 31200; end, GetExpNeeded = function () return 43999; end,
        GetMeritPoints = function () return 12; end, GetLimitPoints = function () return 8200; end, GetItemLevel = function () return 119; end,
        GetJobPointsSpent = function () return M.jp or 2100; end,
        GetLoginStatus = function () return M.login_status or 2; end,   -- (r17j-items) 2: in a zone
        HasSpell = function (_, id) return M.SPELLS[id] ~= nil and M.SPELLS[id].known ~= false; end,
        -- (round 15) an ability or weapon skill tagged with a job (.job) is known only on that main job; untagged: BLM's
        HasAbility = function (_, id) local a = M.ABILS[id]; return a ~= nil and id >= 0x200 and id < 0x600 and (a.job or 4) == (M.main_job or 4); end,
        HasWeaponSkill = function (_, id) local a = M.ABILS[id]; return a ~= nil and id < 0x200 and (a.job or 4) == (M.main_job or 4); end,
        HasPetCommand = function (_, id) return M.ABILS[id] ~= nil and id >= 0x700; end,
        HasKeyItem = function (_, id) for _, k in ipairs(M.key_items) do if (k == id) then return true; end end return false; end,
    });
    local ent = obj({
        GetSpawnFlags = function (_, i)
            if (M.mobs[i]) then return 0x10; end
            if (M.npcs[i]) then return 0x02; end
            if (M.pcs[i]) then return 0x01; end
            for _, m in pairs(M.members) do if (m.tidx == i) then return 0x01; end end
            return 0;
        end,
        GetHPPercent = function (_, i) return M.mobs[i] and M.mobs[i].hpp or 100; end,
        GetStatus = function (_, i)
            if (i == M.members[0].tidx) then return M.my_status; end
            local o = M.mobs[i] or M.npcs[i] or M.pcs[i]; if (o and o.status) then return o.status; end
            return M.mobs[i] and 1 or 0;
        end,
        -- (fixes 12-11) drawn and targetable (0x200 + 0x2000) unless an entry says otherwise (.f0, .f2, .f4: Mog House
        -- furniture is drawn only, 0x200)
        GetRenderFlags0 = function (_, i) local o = M.mobs[i] or M.npcs[i] or M.pcs[i]; return o and o.f0 or 0x2200; end,
        GetRenderFlags2 = function (_, i) local o = M.mobs[i] or M.npcs[i] or M.pcs[i]; if (M.f2set and M.f2set[i]) then return M.f2set[i]; end return o and o.f2 or 0; end,
        SetRenderFlags2 = function (_, i, v) M.f2set = M.f2set or {}; M.f2set[i] = v; end,   -- (12-11d) xi_ui_names
        GetRenderFlags4 = function (_, i) local o = M.mobs[i] or M.npcs[i] or M.pcs[i]; return o and o.f4 or 0; end,
        GetDistance = function (_, i) return M.dist2(i); end,
        GetClaimStatus = function (_, i) return M.mobs[i] and M.mobs[i].claim or 0; end,
        -- (round 11) a place on the ground for each (the Map page's radar): at its distance, a fixed bearing by index
        GetLocalPositionX = function (_, i) if (i == M.members[0].tidx) then return 100; end local d = math.sqrt(M.dist2(i)); return 100 + d * math.cos(i * 2.39996); end,
        GetLocalPositionY = function (_, i) if (i == M.members[0].tidx) then return -40; end local d = math.sqrt(M.dist2(i)); return -40 + d * math.sin(i * 2.39996); end,
        GetName = function (_, i) local o = M.mobs[i] or M.npcs[i] or M.pcs[i]; if (o) then return o.name; end for _, m in pairs(M.members) do if (m.tidx == i) then return m.name; end end return nil; end,
        GetServerId = function (_, i) if (M.mobs[i]) then return 0x01000000 + 0x85000 + i; end
            if (M.npcs[i]) then return 0x01000000 + 0x86000 + i; end if (M.pcs[i]) then return M.pcs[i].sid; end for _, m in pairs(M.members) do if (m.tidx == i) then return m.sid; end end return 0; end,
    });
    -- (r17f petbar) the player's pet: M.pet = { idx, name, hpp, mpp, tp, dist, target } (nil: none out)
    do
        local base = { GetName = ent.GetName, GetHPPercent = ent.GetHPPercent, GetDistance = ent.GetDistance };
        local function pet(i) return M.pet and i == M.pet.idx and M.pet or nil; end
        ent.GetPetTargetIndex = function (_, i) return (M.pet and i == M.members[0].tidx) and M.pet.idx or 0; end
        -- (actions, K4) the player's own: M.battle_index, the monster you fight (0 / nil: none, or not read)
        ent.GetTargetedIndex = function (_, i) if (i == M.members[0].tidx) then return M.battle_index or 0; end if (M.mobs[i]) then return M.mobs[i].target or 0; end local p = pet(i); return p and p.target or 0; end   -- (hotfix tgt) a monster's own target: .target
        ent.GetName = function (s, i) local p = pet(i); if (p) then return p.name; end return base.GetName(s, i); end
        ent.GetHPPercent = function (s, i) local p = pet(i); if (p) then return p.hpp; end return base.GetHPPercent(s, i); end
        ent.GetDistance = function (s, i) local p = pet(i); if (p) then return (p.dist or 3) ^ 2; end return base.GetDistance(s, i); end
        player.GetPetTP = function () return M.pet and M.pet.tp or 0; end
        player.GetPetMPPercent = function () return M.pet and M.pet.mpp or 0; end
        player.GetMainJobLevel = function () return M.main_lvl or 99; end
        player.GetSubJobLevel = function () return M.sub_lvl or 49; end
    end
    -- (r17n caps) the skill words as the host returns them (host/addons/lua/ashita_memory.lua: Player:GetCombatSkill(i) /
    -- GetCraftSkill(i) = setmetatable({ Raw = word }, ...) with GetSkill (combat: Raw & 0x7FFF; craft: (Raw & 0x1FE0) >> 5),
    -- GetRank (craft: Raw & 0x1F), IsCapped (Raw & 0x8000)). M.skills[i] / M.crafts[i]: the raw word; nil: 0, as with no data.
    -- M.merit_max: MeritPointsMax (nil: 0, not read); M.merits: merit points (nil: 12, as before)
    do
        local cs = { __index = { GetSkill = function (t) return t.Raw % 32768; end, IsCapped = function (t) return t.Raw >= 32768; end } };
        local cr = { __index = { GetSkill = function (t) return math.floor((t.Raw % 8192) / 32); end, GetRank = function (t) return t.Raw % 32; end,
            IsCapped = function (t) return t.Raw >= 32768; end } };
        player.GetCombatSkill = function (_, i) return setmetatable({ Raw = (M.skills and M.skills[tonumber(i) or -1]) or 0 }, cs); end
        player.GetCraftSkill = function (_, i) return setmetatable({ Raw = (M.crafts and M.crafts[tonumber(i) or -1]) or 0 }, cr); end
        player.GetMeritPointsMax = function () return M.merit_max or 0; end
        player.GetMeritPoints = function () return M.merits or 12; end
    end
    local target = obj({
        GetIsSubTargetActive = function () return 0; end,
        GetTargetIndex = function () return M.target_index; end,
        GetServerId = function ()
            local i = M.target_index;
            if (M.mobs[i]) then return 0x01000000 + 0x85000 + i; end
            for _, m in pairs(M.members) do if (m.tidx == i) then return m.sid; end end
            return 0;
        end,
    });
    local inv = obj({
        GetContainerCountMax = function (_, b) return M.bag_max[b] or 0; end,
        GetContainerCount = function (_, b) return #(M.items[b] or {}); end,
        GetContainerItem = function (_, b, i)
            if (b == 0 and i == 0) then return { Id = 65535, Count = 1284520, Flags = 0 }; end
            local l = M.items[b] or {};
            local e = l[(b == 0) and i or (i + 1)];
            if (e == nil) then return { Id = 0, Count = 0, Flags = 0 }; end
            -- (r17o) Extra as the host reads it: item_t's 28 bytes at +0x10, a Lua string (host/addons/game.c, game_fields.inc)
            local x = M.extra and M.extra[e[1]] or '';
            return { Id = e[1], Count = e[2], Flags = e[3] or 0, Extra = (x .. ('\0'):rep(28)):sub(1, 28) };
        end,
        -- (round 10) what is worn: [slot] = bag * 256 + index (the Equipment page)
        GetEquippedItem = function (_, slot) return { Index = (M.equipped or {})[slot] or 0 }; end,
        GetTreasurePoolItem = function (_, i)
            local p = M.pool_on and M.pool[i + 1];
            if (not p) then return { ItemId = 0 }; end
            return { ItemId = p[1], Count = p[2], Lot = p[3], WinningEntityName = p[4] or '', WinningLot = p[5], DropTime = p[6] and (os.time() - p[6]) or 0 };   -- (group pack: p[6] the age in seconds)
        end,
    });
    local recast = obj({
        GetSpellTimer = function (_, id) return (M.spell_cd[id] or 0) * 60; end,
        GetAbilityTimerId = function (_, i) local e = M.abil_cd[i + 1]; return e and e[1] or 0; end,
        GetAbilityTimer = function (_, i) local e = M.abil_cd[i + 1]; return e and e[2] * 60 or 0; end,
    });
    local castbar = obj({ GetPercent = function () return M.castpct or 0; end });
    local MMgr = obj({ GetParty = function () return party; end, GetPlayer = function () return player; end, GetEntity = function () return ent; end,
        GetTarget = function () return target; end, GetInventory = function () return inv; end, GetCastBar = function () return castbar; end,
        GetRecast = function () return recast; end });
    local RM = obj({
        GetString = function (_, tbl, id)
            if (tbl == 'jobs.names_abbr') then return JOBS[id]; end
            if (tbl == 'buffs.names') then return BUFF_NAMES[id]; end
            if (tbl == 'keyitems.names') then return KI[id]; end
            if (M.progress and M.progress.on and M.progress.strings[tbl]) then return M.progress.strings[tbl][id]; end   -- (progress page fixtures)
            if (tbl == 'zones.names') then return ({ [133] = 'Outer Ra\'Kaznar', [230] = 'Southern San d\'Oria' })[id]; end
            if (tbl == 'monsters.abilities') then return ({ [10] = 'Frog Chorus' })[id]; end
            return nil;
        end,
        GetItemById = function (_, id)
            local r = ITEMS[id] or (M.more_items and M.more_items[id]);   -- (economy) a state's own goods
            if (not r) then return nil; end
            -- (r17o) Name and Description as the host's shim gives them (ashita_core.lua names(): [0] [1] [3] the client's
            -- default language, [2] Japanese; the game's own bytes, Shift-JIS with its codes, newlines kept); Level and Jobs
            -- from a record that has them (M.more_items: lv, jobs, d, nj, dj)
            local d = DESC[id] or r.desc or r.d or '';
            local it = { Id = id, Name = { [0] = r[1], r[1], r.nj or '', r[1] }, Type = r[2], Targets = r[3] or 0, Slots = r[4] or 0,
                Flags = (M.rflags and M.rflags[id]) or r.flags or 0, Description = { [0] = d, d, r.dj or '', d },
                StackSize = (M.stacks and M.stacks[id]) or 1, Level = r.lv, Jobs = r.jobs };
            for k, v in pairs((M.item_more and M.item_more[id]) or {}) do it[k] = v; end   -- (items parity) Level, Jobs, MaxCharges, RecastDelay, CastTime, ItemLevel, LogNameSingular
            return it;
        end,
        GetSpellById = function (_, id) return M.SPELLS[id]; end,
        GetSpellByName = function (_, n) for _, s in pairs(M.SPELLS) do if (s.Name[1] == n) then return s; end end return nil; end,
        GetAbilityById = function (_, id) return M.ABILS[id]; end,
    });
    local CM = obj({ QueueCommand = function (_, m, c) REG.cmds[#REG.cmds + 1] = c; end });
    -- (r17j-items) outgoing packets are recorded, never sent anywhere: REG.pkts = { { id, bytes } }
    local PM = obj({ AddOutgoingPacket = function (_, id, b) REG.pkts = REG.pkts or {}; local c = {}; for i, v in ipairs(b) do c[i] = v; end REG.pkts[#REG.pkts + 1] = { id = id, b = c }; end });
    return obj({ GetMemoryManager = function () return MMgr; end, GetResourceManager = function () return RM; end,
        GetChatManager = function () return CM; end, GetPacketManager = function () return PM; end });
end

-- ==================================================================== progress page fixtures (xi_pg_progress) ====
-- The quest / mission log as the server sends it at a zone-in (packet 0x056, one per port), the two Currencies replies
-- (0x113, 0x118), the host's name tables asked for (quests.<area>, missions.<log>: served only while M.progress.on),
-- key item categories and descriptions. A level 75 Beastmaster of Windurst, rank 10.
do
    local function le(v, n) local t = {}; for i = 1, n do t[i] = string.char(v % 256); v = math.floor(v / 256); end return table.concat(t); end
    local function bits(ids)
        local b = {}; for i = 1, 32 do b[i] = 0; end
        for _, id in ipairs(ids) do local k = math.floor(id / 8) + 1; b[k] = b[k] + 2 ^ (id % 8); end
        local t = {}; for i = 1, 32 do t[i] = string.char(b[i]); end
        return table.concat(t);
    end
    local function words(t) local o = {}; for i = 1, 8 do o[i] = le(t[i] or 0, 4); end return table.concat(o); end
    local function p56(port, data) return { id = 0x056, data = le(0x56, 4) .. data .. le(port, 2) .. le(0, 2) }; end
    local function range(a, b, extra) local t = {}; for i = a, b do t[#t + 1] = i; end for _, v in ipairs(extra or {}) do t[#t + 1] = v; end return t; end
    local function blob(n, fields)
        local b = {}; for i = 1, n do b[i] = 0; end
        for _, f in ipairs(fields) do local v = f[3]; for k = 0, f[2] - 1 do b[f[1] + k + 1] = v % 256; v = math.floor(v / 256); end end
        local t = {}; for i = 1, n do t[i] = string.char(b[i]); end
        return table.concat(t);
    end
    M.progress = { on = false };
    -- the log: limit_done (Shattering Stars completed, New Worlds Await under way) or not (Shattering Stars under way)
    function M.progress.packets(limit_done)
        local jeuno_done = limit_done and range(128, 132, { 3, 9, 14 }) or range(128, 131, { 3, 9, 14 });
        local jeuno_cur = limit_done and { 133, 20 } or { 132, 20 };
        return {
            p56(0x0050, bits({ 1, 5 })), p56(0x0090, bits({ 0, 2, 3 })),
            p56(0x0058, bits({})), p56(0x0098, bits({ 4 })),
            p56(0x0060, bits({ 7, 30, 61 })), p56(0x00A0, bits(range(0, 24))),
            p56(0x0068, bits(jeuno_cur)), p56(0x00A8, bits(jeuno_done)),
            p56(0x0070, bits({ 2 })), p56(0x00B0, bits({})),
            p56(0x0078, bits({})), p56(0x00B8, bits({ 11 })),
            p56(0x0080, bits({ 3 })), p56(0x00C0, bits({})),
            p56(0x00D0, bits(range(128, 149, range(192, 206)))),          -- Windurst 0..21, Zilart 0..14 completed
            p56(0x00D8, bits(range(0, 12, range(64, 68)))),               -- Aht Urhgan 0..12, Wings 0..4
            p56(0xFFFE, words({ 13, 5 })),
            p56(0xFFFF, words({ 2, 22, 16, 325, 0, 3 + 0 * 16 + 2 * 256, 12, 40 })),
        };
    end
    M.progress.cur1 = { id = 0x113, data = blob(0xF8, { { 0x0C, 4, 48210 }, { 0x10, 2, 212 }, { 0x12, 2, 87 }, { 0x1A, 2, 14 }, { 0x1C, 2, 930 },
        { 0x40, 4, 1200 }, { 0x74, 4, 99999 }, { 0x7C, 4, 31400 }, { 0x98, 4, 2750 }, { 0xA4, 4, 18340 }, { 0xAC, 4, 512004 }, { 0xE4, 4, 6200 } }) };
    M.progress.cur2 = { id = 0x118, data = blob(0x70, { { 0x04, 4, 734500 }, { 0x08, 2, 300 }, { 0x0A, 1, 3 }, { 0x0B, 1, 2 }, { 0x14, 4, 41000 },
        { 0x4A, 2, 21000 }, { 0x4C, 4, 180000 }, { 0x54, 4, 1300 }, { 0x5C, 4, 2100 } }) };
    M.progress.strings = {
        ['quests.sandoria'] = { [0] = 'A Sentry\'s Peril', [1] = 'Water of the Cheval', [2] = 'Rosel the Armorer', [3] = 'The Pickpocket', [5] = 'Father and Son' },
        ['quests.windurst'] = { [7] = 'Making Amends', [30] = 'Blast from the Past', [61] = 'Curses, Foiled A-Golem!?' },
        ['quests.jeuno'] = { [3] = 'Save My Sister', [9] = 'The Wonder Magic Set', [14] = 'Chocobo\'s Wounds', [20] = 'The Gobbiebag Part III',
            [128] = 'In Defiant Challenge', [129] = 'Atop the Highest Mountains', [130] = 'Whence Blows the Wind', [131] = 'Riding on the Clouds',
            [132] = 'Shattering Stars', [133] = 'New Worlds Await' },
        ['quests.jeuno.descriptions'] = {
            [132] = 'Maat wants to see how strong you have become. Bring him the testimony of your job and face him in single combat.',
            [133] = 'Nomad moogles are said to know a way past your limits. Bring one a kindred crest and a seasoning stone.' },
        ['missions.windurst'] = { [22] = 'Moon Reading', [21] = 'Doll of the Dead', [20] = 'Saintly Invitation' },
        ['missions.windurst.descriptions'] = { [22] = 'The Star Sibyl has summoned you to Heavens Tower. Speak with the gate guard for your orders.' },
        ['missions.zilart'] = { [16] = 'The Sealed Shrine' },
        ['keyitems.descriptions'] = { [5] = 'A pass that lets you board the airships between Jeuno and the three nations.',
            [6] = 'A map of the Jeuno area.', [10] = 'An hourglass that lets you enter Dynamis.' },
    };
    M.progress.ki_cat = { [1] = 1, [2] = 1, [3] = 1, [4] = 1, [5] = 1, [6] = 3, [7] = 1, [8] = 1, [9] = 1, [10] = 2, [2972] = 2, [3072] = 4, [3073] = 4, [3074] = 4 };
    -- (r17n missions) the game's own quest / mission log DATs (xi_pg_progress_dat's Q.sim): the game's ids, names and order,
    -- the fixture's own description lines (progress_dat_fixture.py)
    do local okd, dat = pcall(dofile, HERE .. '/progress_dat_fixture.lua'); M.progress.dat = okd and dat or nil; end
    local function hexs(h) return (h:gsub('%x%x', function (c) return string.char(tonumber(c, 16)); end)); end
    -- (r17n) the level 75 Beastmaster with few unlocks, as the phone logged it (r17m host64.log, every 0x056 port, verbatim):
    -- Windurst, no nation mission under way (rank 6 by its completed ids), Zilart "Welcome t'Norg", Promathia 0, Adoulin
    -- 110, Rhapsodies 140; quests: Jeuno's limit breaks through Shattering Stars, Beastmaster's own, Abyssea's first two
    M.progress.BST = {
        [0x0050] = '0000000000000000000000000000800000000000000000000000000000000000',
        [0x0058] = '0000000000000010000000000000000000000000000000000000000000000000',
        [0x0060] = '0000000000000000000000000100000000000000000000000000000000000000',
        [0x0068] = '0000000800000000000000100000000000000000000008000000000000000000',
        [0x0070] = '0004080000000000000000000004000000000000000000000000000000000000',
        [0x0078] = '0000000000000000000000000000000000000000000000000000000000000000',
        [0x0080] = '0000000000000000000000000000000000000000000000000000000000000000',
        [0x0088] = '0000000000000000000000000000000010000e00000000000000000000000000',
        [0x0090] = '0000000000000000000000000000000000000000000000000000000000000000',
        [0x0098] = '0000000000000010000000000000000000000000000000000000000000000000',
        [0x00A0] = '0000000000000000000000000100000000000000000000000000000000000000',
        [0x00A8] = '31000a800100107000000000000000001f000000000008000000000000000000',
        [0x00B0] = '00040000000000000000000000c0000000000000000000000000000000000000',
        [0x00B8] = '0000000000000000000000000000000000000000000000000000000000000000',
        [0x00C0] = '0000000000000000000000000000000000000000000000000000000000000000',
        [0x00C8] = '0000000000000000000000000000000000000000000000000000000000000000',
        [0x00D0] = '00000000000000000000000000000000aff50000000000000100000000000000',
        [0x00D8] = '0000000000000000000000000000000000000000000000000000000000000000',
        [0x0030] = '0000000000000000000000000000000000000000000000000000000000000000',
        [0x0038] = '0000000000000000000000000000000000000000000000000000000000000000',
        [0x00E0] = '0000000000000000000000000000000000000000030000000000000000000000',
        [0x00E8] = '0000000000000000000000000000000000000000010000000000000000000000',
        [0x00F0] = '0000000000000000000000000000000000000000000000000000000000000000',
        [0x00F8] = '0000000000000000000000000000000000000000000000000000000000000000',
        [0x0100] = '0000000000000000000000000000000000000000000000000000000000000000',
        [0x0108] = '0000000000000000000000000000000000000000000000000000000000000000',
        [0xFFFF] = '02000000ffff000004000000000000000000000010000e006e0000008c000000',
        [0xFFFE] = '0000000000000000000000000000000000000000000000000000000000000000',
    };
    function M.progress.bst_packets()
        local t = {};
        for port, h in pairs(M.progress.BST) do t[#t + 1] = p56(port, hexs(h)); end
        table.sort(t, function (a, b) return a.data < b.data; end);
        return t;
    end
    -- (r17n) Onzozo's main-like state: Windurst rank 10 on "Moon Reading", Zilart and Promathia through, Aht Urhgan on its
    -- last mission, Wings partway, the three add-ons begun, Adoulin and Rhapsodies in their middle chapters
    function M.progress.main_packets()
        return {
            p56(0x0050, bits({ 1, 5 })), p56(0x0090, bits({ 0, 2, 3 })),
            p56(0x0058, bits({})), p56(0x0098, bits({ 4 })),
            p56(0x0060, bits({ 7 })), p56(0x00A0, bits(range(0, 24))),
            p56(0x0068, bits({ 133, 20 })), p56(0x00A8, bits(range(128, 132, { 3, 9, 14 }))),
            p56(0x0070, bits({ 2 })), p56(0x00B0, bits({})),
            p56(0x0078, bits({})), p56(0x00B8, bits({ 11 })),
            p56(0x0080, bits({ 3 })), p56(0x00C0, bits({})),
            p56(0x0088, bits({})), p56(0x00C8, bits({})),
            p56(0x00E0, bits({ 161 })), p56(0x00E8, bits({ 160 })),
            p56(0x00F0, bits({})), p56(0x00F8, bits({})), p56(0x0100, bits({})), p56(0x0108, bits({})),
            p56(0x00D0, bits(range(128, 150, range(192, 223)))),          -- Windurst 0..22, Zilart 0..30 completed
            p56(0x00D8, bits(range(0, 46, range(64, 84)))),               -- Aht Urhgan 0..46, Wings 0..20
            p56(0xFFFE, words({ 47, 21 })),
            p56(0xFFFF, words({ 2, 23, 0xFFFF, 850, 0, 4 + 5 * 16 + 3 * 256, 252, 228 })),
        };
    end
    -- the game's own windows as xi.ui.items() gives them: no fixed captions (quest00), and with captions (as request B fills)
    function M.progress.window(name, caps)
        local t = { name = name, kind = 1, pager = false, question = '' };
        for i = 1, #caps do t[i] = { item = i, cap = caps[i], x0 = 10, y0 = 10 + i * 16, x1 = 200, y1 = 26 + i * 16, cursor = i == 1 }; end
        return t;
    end
end
-- ==================================================================== (end progress page fixtures) ====

return M;
