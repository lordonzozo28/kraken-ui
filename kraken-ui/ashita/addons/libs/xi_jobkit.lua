--[[
  xi_jobkit -- what your job can do right now, read from the game, laid out as band pages
  (addons/libs/xi_jobkit.lua). Used by baseband; any band can use it.

  Nothing here is a hand-made list for a job. Every tile comes from the game:
    * weapon skills: the ones the weapon in hand gives you (Player:HasWeaponSkill)
    * job abilities, pet commands, blood pacts, Ready moves, rolls, dances, runes, stratagems: the
      ones you have at your main and sub job levels (Player:HasAbility)
    * spells: the ones you learned that your main job, or your subjob at its level, can cast now
      (xi_util can_cast: levels and job-point gifts)
  So a new job, a new level, a new spell or a new weapon changes the band by itself.

    J.scan(U) -> cat          the catalogue (U: xi_util). cat.ready is false until the game has sent
                              your abilities and spells.
    J.pages(cat, o) -> list    { name, tiles = { spec, ... }, kind } in order, before cutting into grids.
                              o.blue_set = { [spell id] = true } (BLU's set spells, from packet 0x044)
                              o.sky = true: elemental nukes go to one SKY page (xi_skygrid) and only the
                              rest of the elemental spells get tiles
    J.cut(pages, per) -> list  each page cut into pages of `per` tiles ("BUFF", "BUFF 2", ...)
    J.target(tg, kind) -> '<t>' | '<me>' | '<stpt>'   from a resource's Targets bits
    J.sky_name(el, layer, tier) -> name                 the SKY field's spell names (xi_skygrid's layout)

  A tile spec is xi_band's: { t = 'ja' | 'ma' | 'ws' | 'pet' | 'ra' | 'fn', n = name, tgt = ..., sp = true }.
--]]

local J = {};

local function rm() return AshitaCore:GetResourceManager(); end
local function mm() return AshitaCore:GetMemoryManager(); end
local function clean(s) if (s == nil) then return nil; end return (tostring(s):gsub('%z', '')); end
local function truthy(v) return v == true or v == 1; end

---------------------------------------------------------------------------
-- Ability resource types (the DAT's): which page an ability goes on
---------------------------------------------------------------------------
J.AB_PAGE = {
    [1] = 'ABILITY',
    [2] = 'PET',  [6] = 'PACTS', [10] = 'PACTS', [18] = 'READY',
    [8] = 'ROLLS', [9] = 'ROLLS',
    [11] = 'DANCE', [12] = 'DANCE', [13] = 'DANCE', [14] = 'DANCE', [16] = 'DANCE', [17] = 'DANCE', [19] = 'DANCE',
    [15] = 'ARTS',
    [21] = 'RUNES', [22] = 'RUNES', [23] = 'RUNES',
};
-- spell skill -> page
J.SKILL_PAGE = {
    [33] = 'HEAL', [32] = 'DIVINE', [34] = 'BUFF', [35] = 'DEBUFF', [36] = 'NUKE', [37] = 'DARK',
    [38] = 'AVATAR', [39] = 'NINJUTSU', [40] = 'SONGS', [41] = 'SONGS', [42] = 'SONGS', [43] = 'BLUE',
    [44] = 'GEO', [45] = 'GEO',
};
-- SP abilities: recast timer 0 (SP1) and 254 (SP2) take two presses
local SP_TIMER = { [0] = true, [254] = true };

---------------------------------------------------------------------------
-- Targets
---------------------------------------------------------------------------
local band = bit.band;
function J.target(tg, kind)
    tg = tonumber(tg) or 0;
    local self, party, enemy = band(tg, 1) ~= 0, band(tg, 2 + 4 + 8) ~= 0, band(tg, 32) ~= 0;
    if (kind == 'song') then return enemy and '<t>' or '<me>'; end
    if (self and party) then return '<stpt>'; end
    if (self) then return '<me>'; end
    if (enemy) then return '<t>'; end
    if (party) then return '<stpt>'; end
    return '<t>';
end

---------------------------------------------------------------------------
-- Families and tiers: 'Cure IV' -> 'Cure', 4; 'Utsusemi: Ni' -> 'Utsusemi', 2; 'Firaja' -> 'Firaja', 1
---------------------------------------------------------------------------
local ROMAN = { I = 1, II = 2, III = 3, IV = 4, V = 5, VI = 6, VII = 7, VIII = 8 };
local NIN = { Ichi = 1, Ni = 2, San = 3 };
function J.family(name)
    local b, r = name:match('^(.-)%s+([IVX]+)$');
    if (b ~= nil and ROMAN[r]) then return b, ROMAN[r]; end
    local h, w = name:match('^(.-):%s*(%a+)$');
    if (h ~= nil and NIN[w]) then return h, NIN[w]; end
    return name, 1;
end

---------------------------------------------------------------------------
-- The SKY field's names (xi_skygrid: el 1 Fire 2 Ice 3 Wind 4 Earth 5 Thunder 6 Water)
---------------------------------------------------------------------------
local G = { 'Fire', 'Blizzard', 'Aero', 'Stone', 'Thunder', 'Water' };
local GA = { 'Firaga', 'Blizzaga', 'Aeroga', 'Stonega', 'Thundaga', 'Waterga' };
local JA = { 'Firaja', 'Blizzaja', 'Aeroja', 'Stoneja', 'Thundaja', 'Waterja' };
local AM = { 'Flare', 'Freeze', 'Tornado', 'Quake', 'Burst', 'Flood' };
local TIER = { '', ' II', ' III', ' IV', ' V', ' VI' };
function J.sky_name(el, layer, tier)
    if (layer == 'g') then return G[el] .. TIER[tier]; end
    if (layer == 's') then return (tier >= 4) and JA[el] or (GA[el] .. TIER[tier]); end
    return AM[el] .. TIER[tier];
end
-- every name the SKY field holds: those spells get no tile while SKY shows
J.SKY = {};
for el = 1, 6 do
    for t = 1, 6 do J.SKY[J.sky_name(el, 'g', t)] = true; end
    for t = 1, 4 do J.SKY[J.sky_name(el, 's', t)] = true; end
    for t = 1, 2 do J.SKY[J.sky_name(el, 'u', t)] = true; end
end

---------------------------------------------------------------------------
-- The scan
---------------------------------------------------------------------------
local function has_data()
    local p = mm():GetPlayer();
    local okA, a = pcall(function () return p:HasAbilityData(); end);
    local okS, s = pcall(function () return p:HasSpellData(); end);
    -- an API without these (older hosts) answers nil: then go ahead and read
    return (not okA or a == nil or truthy(a)) and (not okS or s == nil or truthy(s));
end

function J.scan(U)
    local cat = { ready = false, ws = {}, ab = {}, sp = {}, at = os.clock() };
    local mj, sj, ml, sl = U.levels();
    cat.main, cat.sub, cat.ml, cat.sl, cat.mj, cat.sj = U.job_abbr(mj), U.job_abbr(sj), ml, sl, mj, sj;
    if (mj == nil or mj == 0 or not has_data()) then return cat; end
    local p = mm():GetPlayer();
    local res = rm();
    -- weapon skills (ids 1-255): the weapon in hand's
    for id = 1, 0xFF do
        local ok, has = pcall(function () return p:HasWeaponSkill(id); end);
        if (ok and truthy(has)) then
            local r = res:GetAbilityById(id);
            local n = r and clean(r.Name[1]);
            if (n ~= nil and n ~= '' and n ~= '.') then cat.ws[#cat.ws + 1] = { id = id, n = n, tg = r.Targets or 32 }; end
        end
    end
    -- job abilities, pet commands, blood pacts, Ready moves (0x200-0x5FF)
    for id = 0x200, 0x5FF do
        local ok, has = pcall(function () return p:HasAbility(id); end);
        if (ok and truthy(has)) then
            local r = res:GetAbilityById(id);
            local n = r and clean(r.Name[1]);
            local page = r and J.AB_PAGE[r.Type or 0];
            if (n ~= nil and n ~= '' and n ~= '.' and page ~= nil) then
                cat.ab[#cat.ab + 1] = { id = id, n = n, type = r.Type, page = page, rc = r.RecastTimerId or 0,
                    tg = r.Targets or 1, sp = (r.Type == 1) and SP_TIMER[r.RecastTimerId or -1] == true };
            end
        end
    end
    -- spells (1-1023, trusts left out: they have their own add-on)
    for id = 1, 1023 do
        local r = res:GetSpellById(id);
        if (r ~= nil and (r.Type or 0) ~= 0 and r.Type ~= 8) then
            local n = clean(r.Name[1]);
            if (n ~= nil and n ~= '' and n ~= '.') then
                local can, why = U.can_cast(id);
                if (can) then
                    local lv = r.LevelRequired or {};
                    local lm, ls = tonumber(lv[mj + 1]) or -1, tonumber(lv[sj + 1]) or -1;
                    cat.sp[#cat.sp + 1] = { id = id, n = n, type = r.Type, skill = r.Skill or 0, el = r.Element or 0,
                        tg = r.Targets or 32, mp = r.ManaCost or 0, main = lm > 0, lv = (lm > 0) and lm or ls };
                end
            end
        end
    end
    cat.ready = true;
    return cat;
end

-- a short fingerprint: the pages are built again only when it changes
function J.sig(cat, o)
    local t = { cat.main or '', cat.sub or '', cat.ml or 0, cat.sl or 0, #cat.ws, #cat.ab, #cat.sp };
    for _, w in ipairs(cat.ws) do t[#t + 1] = w.id; end
    if (o and o.blue_set) then local n = 0; for _ in pairs(o.blue_set) do n = n + 1; end t[#t + 1] = 'b' .. n; end
    t[#t + 1] = (o and o.sky) and 's' or '-';
    return table.concat(t, ',');
end

---------------------------------------------------------------------------
-- Pages
---------------------------------------------------------------------------
local KEEP = 2;   -- tiers kept a family (the best you can cast); every ninjutsu tier, one song
local KEEP_ALL = { NINJUTSU = true };
local FACTOR = { HEAL = 3, SONGS = 3, NINJUTSU = 3, AVATAR = 3, BLUE = 3, INDI = 3, GEO = 2.5, SKY = 1.5, DEBUFF = 1.2,
    DARK = 1, DIVINE = 1, BUFF = 0.6, NUKE = 0.5 };

-- spells of one page: families in game order, each family's best tiers first
local function spell_tiles(list, page)
    local fam, order = {}, {};
    for _, s in ipairs(list) do
        local b, t = J.family(s.n);
        if (fam[b] == nil) then fam[b] = { first = s.id, items = {} }; order[#order + 1] = b; end
        fam[b].items[#fam[b].items + 1] = { s = s, tier = t };
        if (s.id < fam[b].first) then fam[b].first = s.id; end
    end
    -- spells on you or the party before the ones on an enemy (a subjob's Utsusemi before its nukes),
    -- elemental spirits after the avatars, then game order
    local function rank(b)
        local s = fam[b].items[1].s;
        if (page == 'AVATAR' and b:match(' Spirit$')) then return 2; end
        return (band(tonumber(s.tg) or 0, 32) ~= 0 and band(tonumber(s.tg) or 0, 1) == 0) and 1 or 0;
    end
    table.sort(order, function (a, b)
        local ra, rb = rank(a), rank(b);
        if (ra ~= rb) then return ra < rb; end
        return fam[a].first < fam[b].first;
    end);
    local out = {};
    for _, b in ipairs(order) do
        local items = fam[b].items;
        table.sort(items, function (x, y) return x.tier > y.tier; end);
        local keep = KEEP_ALL[page] and #items or (page == 'SONGS' and 1 or KEEP);
        for i = 1, math.min(keep, #items) do
            local s = items[i].s;
            local kind = (s.type == 5) and 'song' or nil;
            out[#out + 1] = { t = 'ma', n = s.n, tgt = J.target(s.tg, kind), id = s.id, el = s.el };
        end
    end
    return out;
end

local function ability_tiles(list)
    table.sort(list, function (a, b)
        if (a.sp ~= b.sp) then return not a.sp; end   -- SP abilities last on the page (violet, two presses)
        return a.id < b.id;
    end);
    local out = {};
    for _, a in ipairs(list) do
        if (a.page == 'PET' or a.page == 'PACTS' or a.page == 'READY') then
            out[#out + 1] = { t = 'pet', n = a.n, tgt = J.target(a.tg), timer = a.rc, needs_pet = a.n ~= 'Call Beast' and a.n ~= 'Bestial Loyalty', id = a.id };
        else
            out[#out + 1] = { t = 'ja', n = a.n, tgt = J.target(a.tg), sp = a.sp, id = a.id };
        end
    end
    return out;
end

-- Pet commands that do not need a pet out are the job abilities that call one; everything typed
-- /pet needs it. (The game's own rule: /ja calls, /pet commands.)
local PET_JA = { ['Call Wyvern'] = true, ['Activate'] = true, ['Deus Ex Automata'] = true, ['Call Beast'] = true, ['Bestial Loyalty'] = true };

function J.pages(cat, o)
    o = o or {};
    local pages = {};
    local function add(name, tiles, kind, weight)
        if (#tiles == 0) then return; end
        pages[#pages + 1] = { name = name, tiles = tiles, kind = kind, weight = weight or 0 };
    end

    -- abilities by page
    local by = {};
    for _, a in ipairs(cat.ab) do
        local pg = a.page;
        if (PET_JA[a.n]) then pg = 'PET'; end
        by[pg] = by[pg] or {};
        by[pg][#by[pg] + 1] = a;
    end
    -- pet: the commands, then pacts / Ready moves on their own page
    local pet = {};
    for _, a in ipairs(by.PET or {}) do pet[#pet + 1] = a; end
    -- spells by page; main-job weight decides the order of the magic pages
    local sp_by, weight = {}, {};
    local blue_set = o.blue_set;
    for _, s in ipairs(cat.sp) do
        local pg = J.SKILL_PAGE[s.skill];
        if (s.type == 3) then pg = 'AVATAR'; end
        if (s.type == 5) then pg = 'SONGS'; end
        if (pg == 'GEO') then pg = s.n:match('^Indi%-') and 'INDI' or 'GEO'; end
        if (pg == 'BLUE' and blue_set ~= nil and next(blue_set) ~= nil and not blue_set[s.id]) then pg = nil; end
        if (pg == 'NUKE' and o.sky and J.SKY[s.n]) then pg = 'SKY'; end
        if (pg ~= nil) then
            sp_by[pg] = sp_by[pg] or {};
            sp_by[pg][#sp_by[pg] + 1] = s;
            if (s.main) then weight[pg] = (weight[pg] or 0) + 1; end
        end
    end
    -- BLU without the set known yet: the 20 highest-level spells you can cast, best guess until the
    -- game sends the set (it does on every zone and set change)
    if (sp_by.BLUE ~= nil and (blue_set == nil or next(blue_set) == nil)) then
        table.sort(sp_by.BLUE, function (a, b) return (a.lv or 0) > (b.lv or 0); end);
        for i = #sp_by.BLUE, 21, -1 do sp_by.BLUE[i] = nil; end
        table.sort(sp_by.BLUE, function (a, b) return a.id < b.id; end);
    end

    local main_magic = 0;
    for _, n in pairs(weight) do main_magic = main_magic + n; end
    local mage = main_magic >= 24;   -- a mage main: magic pages before weapon skills

    -- weapon skills: best first (later ids are the stronger skills of a weapon)
    local ws = {};
    for _, w in ipairs(cat.ws) do ws[#ws + 1] = w; end
    table.sort(ws, function (a, b) return a.id > b.id; end);
    local ws_tiles = {};
    if (o.shoot) then ws_tiles[1] = { t = 'ra', label = 'Shoot' }; end
    for _, w in ipairs(ws) do ws_tiles[#ws_tiles + 1] = { t = 'ws', n = w.n, id = w.id }; end

    -- order: melee mains open on WS then abilities; mage mains on their magic. Job pages (pets, rolls,
    -- dances, runes, stratagems) follow the abilities; magic pages heaviest-for-the-main-job first.
    local W = mage and 10 or 1000;
    add('WS', ws_tiles, 'ws', W + 500);
    add('ABILITY', ability_tiles(by.ABILITY or {}), 'ja', 900);
    for _, pg in ipairs({ 'PET', 'PACTS', 'READY', 'ROLLS', 'DANCE', 'RUNES', 'ARTS' }) do
        local list = (pg == 'PET') and pet or by[pg];
        if (list ~= nil) then add(pg, ability_tiles(list), 'ja', 800); end
    end
    -- a magic page's place: how many of its spells are the main job's, times how central that kind of
    -- magic is to a job that has much of it (a healer opens on HEAL before its many buffs)
    local function mw(pg) local w = weight[pg] or 0; return (w > 0) and (500 + w * (FACTOR[pg] or 1) * (mage and 10 or 1)) or 100; end
    if (sp_by.SKY ~= nil) then add('SKY', { { t = 'sky' } }, 'sky', mw('SKY')); end
    for _, pg in ipairs({ 'HEAL', 'BUFF', 'DEBUFF', 'NUKE', 'DARK', 'DIVINE', 'AVATAR', 'NINJUTSU', 'SONGS', 'BLUE', 'INDI', 'GEO' }) do
        if (sp_by[pg] ~= nil) then add(pg, spell_tiles(sp_by[pg], pg), 'ma', mw(pg)); end
    end
    -- stable by weight (ties keep the order above)
    for i, p in ipairs(pages) do p.seq = i; end
    table.sort(pages, function (a, b) if (a.weight ~= b.weight) then return a.weight > b.weight; end return a.seq < b.seq; end);
    -- SKY's leftovers keep the name NUKE: helixes, -ra, enfeebling elementals, Comet, Impact...
    return pages;
end

-- cut every page into pages of `per` tiles: BUFF, BUFF 2, BUFF 3
function J.cut(pages, per)
    local out = {};
    for _, p in ipairs(pages) do
        if (p.kind == 'sky' or #p.tiles <= per) then
            out[#out + 1] = p;
        else
            local n = math.ceil(#p.tiles / per);
            for k = 1, n do
                local t = {};
                for i = (k - 1) * per + 1, math.min(#p.tiles, k * per) do t[#t + 1] = p.tiles[i]; end
                out[#out + 1] = { name = (k == 1) and p.name or (p.name .. ' ' .. k), tiles = t, kind = p.kind, base = p.name };
            end
        end
    end
    return out;
end

return J;
