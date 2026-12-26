--[[
  xi_ui_petbar -- Full UI's pet bar (addons/libs/xi_ui_petbar.lua), r17f lane 7. Onzozo: "For jobs with pet jobs that have
  like the equivalent of attack, return, stay, release, can we put those as static buttons on the ability bar so you
  don't have to favorite those because they should just always be there? I think World of Warcraft kind of does this
  really well."

  A fixed group of pet commands on the action band (the drawer model's one-row band), always there without
  favouriting, in the spirit of WoW's pet bar. The player's favourites stay as they are; none of these take a slot.

    pet out     a capsule: a small plate (the pet's name, HP, MP / TP where the game gives them, its distance and its
                target when readable), then the job's commands as band-sized icons:
                  BST  Fight, Heel, Stay, Leave, Ready (a popover of the pet's Ready moves with their charge costs)
                  SMN  Assault, Retreat, Release, Blood Pact: Rage, Blood Pact: Ward (each a popover of the avatar's
                       pacts, the pact timer on the button)
                  PUP  Deploy, Retrieve, Deactivate, Maneuvers (a popover of the eight, with how many run and the heat
                       estimate; overloaded the button is Cooldown, red, as pupband does it)
                  DRG  Spirit Link, Steady Wing, Restoring Breath, Smiting Breath, Dismiss
                  GEO  Full Circle, Ecliptic Attrition, Lasting Emanation, Life Cycle, Radial Arcana
    no pet      the job can have one: one compact call button in the same place (BST Call Beast / Bestial Loyalty and
                the jug choice; SMN an avatar picker; PUP Activate / Deus Ex Automata; DRG Call Wyvern main only);
                GEO shows nothing until a luopan exists. Jobs with no pet: nothing at all (the band as before).
    Each command by the main job's or the subjob's level (what the subjob can really use); a hold shows the band's
    callout; a tap sends the game's own command (/pet, /ja, /ma, /equip): never a packet.

    Layout (xi_ui_float's board_rect asks P.place): inline at the band row's left end (the right end with Controls on the
    left) when both fit, the two centred together; else a short second row above the band, centred (the cover screen
    upright). Its own Layout switch: Controls > Pet bar (cfg.petbar, on by default).

    local P = require('xi_ui_petbar')
    P.place(ctx, x, y, w, h, env)   -> the band's new x, and P.rect / P.stacked for this frame (pure: asked twice a frame)
    P.draw(ctx, dl, env)            the capsule (in draw_board, after the band)
    P.block()                       the open popover's rect (K.block before anything is drawn)
    P.flush(ctx, dl)                the popover (late: over the stacks) and the slot claims
--]]

local K = require('xi_ui_ios');
local G = require('xi_ui_game');
local okA, A = pcall(require, 'xi_ui_actions');
if (not okA or type(A) ~= 'table') then A = nil; end
local okArt, Art = pcall(require, 'xi_ui_art');
if (not okArt or type(Art) ~= 'table') then Art = nil; end
-- the phone's own pet data (bstband / pupband's xi_pets: the jugs' Ready moves and their charges), when installed
local okPets, Pets = pcall(require, 'xi_pets');
if (not okPets or type(Pets) ~= 'table') then Pets = nil; end

local P = { pop = nil, rect = nil, stacked = false, hold = nil, flash = nil, items = {}, pop_items = {}, heat = { 0, 0, 0, 0, 0, 0, 0, 0 }, heat_at = 0 };
local C = K.C;

local function Fm() return package.loaded['xi_ui_float']; end
local function flog(s) local f = Fm(); if (f and f.flog) then pcall(f.flog, 'petbar: ' .. s); end end
local function on_accent() local f = Fm(); return (f and f.Theme and f.Theme.tok and f.Theme.tok.on_accent) or C.white or C.label; end
-- a panel in the theme (xi_ui_theme's glass: FFXI blue's double frame, Light glass), else the band's own
local function glass(dl, x, y, w, h, r, strong)
    local f = Fm();
    if (f and f.Theme and f.Theme.glass) then f.Theme.glass(dl, x, y, w, h, r, strong); return; end
    K.glass(dl, x, y, w, h, r, strong and 'thick' or 'thin', 2);
end

-------------------------------------------------------------------------------- data

local BST, DRG, SMN, PUP, GEO = 9, 14, 15, 18, 21;
local FAMILY = { [BST] = 'BST', [DRG] = 'DRG', [SMN] = 'SMN', [PUP] = 'PUP', [GEO] = 'GEO' };
P.FAMILY = FAMILY;
-- the subjob can call it (Call Wyvern is the main job's only)
local SUB_OK = { BST = true, SMN = true, PUP = true, DRG = false, GEO = true };

-- the commands with the pet out: n the name, k 'pet' (/pet) or 'ja' (/ja), t the target, lv the level, timer the
-- recast id (Windower's / Ashita's ability timers), pop a popover it opens
local CMDS = {
    -- (actions, K10) Sic: the pet's own pick of its moves, one Ready charge (Sic and Ready share them); Reward: feeds the
    -- pet the food the popover's tap equips (its own recast, 103, read before the popover opens)
    BST = { { n = 'Fight', k = 'pet', t = '<t>', lv = 1 }, { n = 'Heel', k = 'pet', t = '<me>', lv = 10 },
            { n = 'Stay', k = 'pet', t = '<me>', lv = 15 }, { n = 'Sic', k = 'pet', t = '<t>', lv = 25, cost = 1, art = 'Ready' },
            { n = 'Ready', k = 'ja', lv = 25, timer = 102, pop = 'ready' },
            { n = 'Reward', k = 'ja', t = '<me>', lv = 12, timer = 103, pop = 'food', pop_gate = true },
            { n = 'Leave', arm = true, k = 'pet', t = '<me>', lv = 35 } },
    SMN = { { n = 'Assault', k = 'pet', t = '<t>', lv = 1 }, { n = 'Retreat', k = 'pet', t = '<me>', lv = 1 },
            { n = 'Release', arm = true, k = 'pet', t = '<me>', lv = 1 },
            { n = 'Blood Pact: Rage', k = 'ja', lv = 1, timer = 173, pop = 'rage' }, { n = 'Blood Pact: Ward', k = 'ja', lv = 1, timer = 174, pop = 'ward' } },
    PUP = { { n = 'Deploy', k = 'pet', t = '<t>', lv = 1, timer = 207 }, { n = 'Retrieve', k = 'pet', t = '<me>', lv = 10, timer = 209 },
            { n = 'Deactivate', arm = true, k = 'ja', t = '<me>', lv = 1, timer = 208 }, { n = 'Maneuvers', k = 'ja', lv = 1, timer = 210, pop = 'man' } },
    DRG = { { n = 'Spirit Link', k = 'ja', t = '<me>', lv = 25, timer = 162 }, { n = 'Steady Wing', k = 'ja', t = '<me>', lv = 95, timer = 70 },
            { n = 'Restoring Breath', k = 'ja', t = '<me>', lv = 90, timer = 239 }, { n = 'Smiting Breath', k = 'ja', t = '<t>', lv = 90, timer = 238 },
            { n = 'Dismiss', arm = true, k = 'ja', t = '<me>', lv = 1 } },
    GEO = { { n = 'Full Circle', arm = true, k = 'ja', t = '<me>', lv = 5, timer = 243 }, { n = 'Ecliptic Attrition', k = 'ja', t = '<me>', lv = 25, timer = 244 },
            { n = 'Lasting Emanation', k = 'ja', t = '<me>', lv = 25, timer = 244 }, { n = 'Life Cycle', k = 'ja', t = '<me>', lv = 50, timer = 246 },
            { n = 'Radial Arcana', k = 'ja', t = '<me>', lv = 75, timer = 252 } },
};
P.CMDS = CMDS;
-- no pet out: the call button (alternatives in order: the first ready one the level allows)
local CALL = {
    BST = { { { n = 'Bestial Loyalty', k = 'ja', t = '<me>', lv = 23, timer = 94 }, { n = 'Call Beast', k = 'ja', t = '<me>', lv = 23, timer = 104 } },
            { { n = 'Jugs', k = 'ja', lv = 23, pop = 'jug', glyph = 'paw' } } },
    SMN = { { { n = 'Summon', k = 'ma', lv = 1, pop = 'avatar', glyph = 'sparkle' } } },
    PUP = { { { n = 'Activate', k = 'ja', t = '<me>', lv = 1, timer = 205 }, { n = 'Deus Ex Automata', k = 'ja', t = '<me>', lv = 5, timer = 115 } } },
    DRG = { { { n = 'Call Wyvern', k = 'ja', t = '<me>', lv = 1, timer = 163 } } },
};
P.CALL = CALL;

-- the avatars' pacts (BG-wiki's lists as remembered: levels approximate; the game's own list, HasAbility, wins when it
-- reads): { name, level, target }
local PACTS = {
    Carbuncle = { rage = { { 'Poison Nails', 5 }, { 'Meteorite', 55 }, { 'Holy Mist', 76 } },
                  ward = { { 'Healing Ruby', 1, '<stpc>' }, { 'Shining Ruby', 24 }, { 'Glittering Ruby', 44 }, { 'Healing Ruby II', 65 }, { 'Soothing Ruby', 94 } } },
    Ifrit = { rage = { { 'Punch', 1 }, { 'Fire II', 10 }, { 'Burning Strike', 23 }, { 'Double Punch', 30 }, { 'Fire IV', 60 }, { 'Flaming Crush', 70 }, { 'Meteor Strike', 75 }, { 'Conflag Strike', 97 } },
              ward = { { 'Crimson Howl', 38 }, { 'Inferno Howl', 88 } } },
    Shiva = { rage = { { 'Axe Kick', 1 }, { 'Blizzard II', 10 }, { 'Double Slap', 50 }, { 'Blizzard IV', 60 }, { 'Rush', 70 }, { 'Heavenly Strike', 75 } },
              ward = { { 'Frost Armor', 28 }, { 'Sleepga', 39, '<t>' }, { 'Diamond Storm', 90, '<t>' }, { 'Crystal Blessing', 99 } } },
    Garuda = { rage = { { 'Claw', 1 }, { 'Aero II', 10 }, { 'Aero IV', 60 }, { 'Predator Claws', 70 }, { 'Wind Blade', 75 } },
               ward = { { 'Aerial Armor', 25 }, { 'Whispering Wind', 36 }, { 'Hastega', 48 }, { 'Fleet Wind', 86 }, { 'Hastega II', 99 } } },
    Titan = { rage = { { 'Rock Throw', 1 }, { 'Stone II', 10 }, { 'Rock Buster', 21 }, { 'Megalith Throw', 35 }, { 'Stone IV', 60 }, { 'Mountain Buster', 70 }, { 'Geocrush', 75 }, { 'Crag Throw', 99 } },
              ward = { { 'Earthen Ward', 46 }, { 'Earthen Armor', 82 } } },
    Ramuh = { rage = { { 'Shock Strike', 1 }, { 'Thunder II', 10 }, { 'Thunderspark', 19 }, { 'Thunder IV', 60 }, { 'Chaotic Strike', 70 }, { 'Thunderstorm', 75 }, { 'Volt Strike', 99 } },
              ward = { { 'Rolling Thunder', 31 }, { 'Lightning Armor', 42 } } },
    Leviathan = { rage = { { 'Barracuda Dive', 1 }, { 'Water II', 10 }, { 'Tail Whip', 26 }, { 'Water IV', 60 }, { 'Spinning Dive', 70 }, { 'Grand Fall', 75 } },
                  ward = { { 'Slowga', 33, '<t>' }, { 'Spring Water', 47 }, { 'Tidal Roar', 84, '<t>' }, { 'Soothing Current', 99 } } },
    Fenrir = { rage = { { 'Moonlit Charge', 5 }, { 'Crescent Fang', 10 }, { 'Eclipse Bite', 65 }, { 'Lunar Bay', 78 }, { 'Impact', 99 } },
               ward = { { 'Lunar Cry', 21, '<t>' }, { 'Lunar Roar', 32, '<t>' }, { 'Ecliptic Growl', 43 }, { 'Ecliptic Howl', 54 }, { 'Heavenward Howl', 96 } } },
    Diabolos = { rage = { { 'Camisado', 1 }, { 'Somnolence', 20 }, { 'Nether Blast', 65 }, { 'Night Terror', 85 }, { 'Blindside', 99 } },
                 ward = { { 'Nightmare', 29, '<t>' }, { 'Ultimate Terror', 37, '<t>' }, { 'Noctoshield', 49 }, { 'Dream Shroud', 56 }, { 'Pavor Nocturnus', 98, '<t>' } } },
    ['Cait Sith'] = { rage = { { 'Regal Scratch', 1 }, { 'Regal Gash', 90 } },
                      ward = { { 'Mewing Lullaby', 25, '<t>' }, { 'Eerie Eye', 55, '<t>' }, { 'Reraise II', 65 } } },
    Siren = { rage = { { 'Welt', 1 }, { 'Roundhouse', 30 }, { 'Sonic Buffet', 70 }, { 'Tornado II', 90 }, { 'Hysteric Assault', 99 } },
              ward = { { 'Katabatic Blades', 25 }, { 'Lunatic Voice', 40, '<t>' }, { 'Chinook', 50 }, { 'Bitter Elegy', 70, '<t>' }, { 'Wind\'s Blessing', 90 } } },
};
P.PACTS = PACTS;
local AVATARS = { 'Carbuncle', 'Ifrit', 'Shiva', 'Garuda', 'Titan', 'Ramuh', 'Leviathan', 'Fenrir', 'Diabolos', 'Cait Sith', 'Siren',
    'Fire Spirit', 'Ice Spirit', 'Air Spirit', 'Earth Spirit', 'Thunder Spirit', 'Water Spirit', 'Light Spirit', 'Dark Spirit' };
local IS_AVATAR = {};
for _, a in ipairs(AVATARS) do IS_AVATAR[a] = true; end
P.AVATARS = AVATARS;

local ELEMENTS = { 'Fire', 'Ice', 'Wind', 'Earth', 'Thunder', 'Water', 'Light', 'Dark' };
local EL_COL = { 'red', 'teal', 'green', 'orange', 'purple', 'blue', 'yellow', 'indigo' };
local BUFF_OVERLOAD, BUFF_MANEUVER = 299, 300;
-- pupband's heat model: +15 a maneuver to its element, 1 shed every 3 s, Cooldown halves it; threshold 30 + gear
local THRESHOLD_GEAR = { { 'Kara. Farsetto', 40 }, { 'Cirque Farsetto +2', 40 }, { 'Cirque Farsetto +1', 20 }, { 'Midnights', 40 },
    { 'Visucius\'s Mantle', 10 }, { 'Buffoon\'s Collar', 5 }, { 'Pup. Dastanas', 5 }, { 'Foire Dastanas', 5 }, { 'Dispersal Mantle', 5 } };
-- Ready: three charges, one back every 30 s (learnt by bstband; 30 without merits)
local READY_TIMER, READY_MAX, READY_CHARGE = 102, 3, 30;

-------------------------------------------------------------------------------- the game

local function mm() return AshitaCore and AshitaCore:GetMemoryManager() or nil; end
local call = G.call;
local function num(v) return tonumber(v) or 0; end

-- main, main level, sub, sub level
local function jobs()
    local p = call(mm(), 'GetPlayer');
    return num(call(p, 'GetMainJob')), num(call(p, 'GetMainJobLevel')), num(call(p, 'GetSubJob')), num(call(p, 'GetSubJobLevel'));
end
P.jobs = jobs;

-- the pet: { idx, name, hpp, mpp, tp, dist, target } or nil
function P.pet()
    local m = mm();
    local ent, pl = call(m, 'GetEntity'), call(m, 'GetPlayer');
    if (ent == nil) then return nil; end
    local me = G.party()[1];
    local mi = me and me.tidx or 0;
    if (mi == 0) then return nil; end
    local pi = num(call(ent, 'GetPetTargetIndex', mi));
    if (pi <= 0) then return nil; end
    local name = call(ent, 'GetName', pi);
    if (type(name) ~= 'string' or name == '') then return nil; end
    local hpp = num(call(ent, 'GetHPPercent', pi));
    if (hpp <= 0) then return nil; end
    local ti = num(call(ent, 'GetTargetedIndex', pi));
    local tname = (ti > 0 and ti ~= pi) and call(ent, 'GetName', ti) or nil;
    return { idx = pi, name = name, hpp = hpp, mpp = call(pl, 'GetPetMPPercent'), tp = call(pl, 'GetPetTP'),
        dist = math.sqrt(math.max(0, num(call(ent, 'GetDistance', pi)))), target = (type(tname) == 'string' and tname ~= '') and tname or nil };
end

local function buffs()
    local p = call(mm(), 'GetPlayer');
    local ids = p and call(p, 'GetBuffs');
    local out = {};
    if (type(ids) == 'table') then for k = 0, 31 do local id = ids[k]; if (id and id > 0 and id ~= 255) then out[id] = (out[id] or 0) + 1; end end end
    return out;
end

local cd_max = {};
local function recast(timer, key)
    if (A == nil or timer == nil) then return 0, 0; end
    local left = A.ability_recast(timer) or 0;
    if (left > 0) then cd_max[key] = math.max(cd_max[key] or 0, left); else cd_max[key] = nil; end
    return left, (left > 0) and (left / math.max(1, cd_max[key] or left)) or 0;
end

local function ready_charges()
    local left = (A and A.ability_recast(READY_TIMER)) or 0;
    if (left <= 0) then return READY_MAX, 0; end
    return math.max(0, READY_MAX - math.ceil(left / READY_CHARGE)), left - (math.ceil(left / READY_CHARGE) - 1) * READY_CHARGE;
end
P.ready_charges = ready_charges;

local function target_token(t)
    if (t ~= '<t>') then return t or '<me>'; end
    local idx = G.target();
    if (not (idx and idx > 0)) then return '<bt>'; end
    local e = G.entity and G.entity(idx) or nil;   -- (review) the cursor on a party member or an NPC: the monster being fought
    return (e and e.kind ~= 'mob') and '<bt>' or '<t>';
end

-------------------------------------------------------------------------------- what to show

-- the family the pet bar serves now, and the level it is used at: the pet's own kind first (an avatar is SMN's, a
-- luopan GEO's), else the main job's, else the subjob's
function P.family(pet)
    local mj, ml, sj, sl = jobs();
    local fm, fs = FAMILY[mj], FAMILY[sj];
    if (fs and not SUB_OK[fs]) then fs = nil; end
    local function lvl(f) if (f == fm) then return ml; end return sl; end
    if (pet) then
        if (IS_AVATAR[pet.name] and (fm == 'SMN' or fs == 'SMN')) then return 'SMN', lvl('SMN'); end
        if (pet.name == 'Luopan' and (fm == 'GEO' or fs == 'GEO')) then return 'GEO', lvl('GEO'); end
        if (fm == 'GEO' and pet.name ~= 'Luopan') then fm = nil; end
        if (fs == 'GEO' and pet.name ~= 'Luopan') then fs = nil; end
        if (fm == 'SMN' and not IS_AVATAR[pet.name]) then fm = nil; end
        if (fs == 'SMN' and not IS_AVATAR[pet.name]) then fs = nil; end
    end
    if (fm) then return fm, ml; end
    if (fs) then return fs, sl; end
    return nil, 0;
end

local function avatar_spells(lvl)
    local out = {};
    if (A and A.spells) then
        local ok, sp = pcall(A.spells);
        for _, s in ipairs((ok and sp and sp[3]) or {}) do out[#out + 1] = { n = s.name, k = 'ma', t = '<me>', cmd = ('/ma "%s" <me>'):format(s.name), mp = s.mp }; end
    end
    return out;
end

-- (actions, K10) pet food in the inventory, by item id (the Pet Food biscuits Alpha .. Theta, 17016-17023; Pet Roborant
-- 19251, Pet Poultice 19252), else by its data: an ammo-slot item whose name says pet food. Each: equip it, then Reward.
local PET_FOOD = { [17016] = true, [17017] = true, [17018] = true, [17019] = true, [17020] = true, [17021] = true,
    [17022] = true, [17023] = true, [19251] = true, [19252] = true };
P.PET_FOOD = PET_FOOD;
local function is_food(e)
    if (PET_FOOD[e.id]) then return true; end
    local n = e.name or '';
    local slots = e.it and tonumber(e.it.Slots) or 0;
    return math.floor(slots / 8) % 2 == 1 and (n:find('^Pet F') ~= nil or n:find('^Pet Food') ~= nil);
end
local function foods()
    local out, seen = {}, {};
    for _, e in ipairs(G.bag_items(0) or {}) do
        if (is_food(e) and not seen[e.id]) then
            seen[e.id] = true;
            -- (the name under its icon: the biscuit's letter, "Alpha" .. "Theta"; a Roborant / Poultice as it is)
            local short = (e.name or ''):gsub('^Pet Food%s+', ''):gsub('^Pet Fd%.%s*', ''):gsub('%s+Biscuit$', '');
            out[#out + 1] = { n = e.name, label = (short ~= '') and short or e.name, k = 'item', food = true, id = e.id, count = e.count, equipped = e.equipped,
                cmd = ('/equip ammo "%s"'):format(e.name) };
        elseif (seen[e.id]) then
            for _, f in ipairs(out) do if (f.id == e.id) then f.count = f.count + e.count; f.equipped = f.equipped or e.equipped; end end
        end
    end
    return out;
end
P.foods = foods;

local function jugs()
    local out = {};
    for _, e in ipairs(G.bag_items(0) or {}) do
        local n = e.name or '';
        if (n:find('Broth$') or n:find(' Sap$') or n:find('Greens$') or n:find('Soil$') or n:find('Humus$')) then
            out[#out + 1] = { n = n, k = 'item', count = e.count, cmd = ('/equip ammo "%s"'):format(n), equipped = e.equipped };
        end
    end
    return out;
end

local function ready_moves(pet)
    local out, seen = {}, {};
    local fixed = {};
    for _, c in ipairs(CMDS.BST) do fixed[c.n] = true; end
    local function add(n)
        if (seen[n] or fixed[n]) then return; end
        seen[n] = true;
        local r = Pets and Pets.ready and Pets.ready[n] or nil;
        local cost = (r and r.charges) or 1;
        local buff = r and r.kind == 'buff';
        out[#out + 1] = { n = n, k = 'pet', t = buff and '<me>' or '<t>', cost = cost, cmd_name = n };
    end
    -- the game's own list (the pet's commands), else the jug's moves from the phone's data
    if (A and A.abilities) then
        local ok, ab = pcall(A.abilities);
        for _, a in ipairs((ok and ab and ab.pet) or {}) do add(a.name); end
    end
    if (#out == 0 and Pets and Pets.jugs and pet) then
        for _, j in ipairs(Pets.jugs) do if (j.pet == pet.name) then for _, m in ipairs(j.moves or {}) do add(m); end end end
    end
    return out;
end

local function pacts(pet, kind, lvl)
    local d = pet and PACTS[pet.name];
    if (d == nil) then return {}; end
    local known = nil;   -- the game's own: the job abilities the player has (HasAbility) that are this avatar's pacts
    if (A and A.abilities) then
        local ok, ab = pcall(A.abilities);
        if (ok and ab) then
            local have = {};
            for _, a in ipairs(ab.ja or {}) do have[a.name] = true; end
            for _, p in ipairs(d[kind]) do if (have[p[1]]) then known = known or {}; known[p[1]] = true; end end
        end
    end
    local out = {};
    for _, p in ipairs(d[kind]) do
        if ((known and known[p[1]]) or (known == nil and p[2] <= lvl)) then
            out[#out + 1] = { n = p[1], k = 'pet', t = p[3] or ((kind == 'rage') and '<t>' or '<me>'), lv = p[2] };
        end
    end
    return out;
end

local function heat_tick()
    local now = G.now();
    if (now - P.heat_at >= 3) then
        local steps = math.floor((now - P.heat_at) / 3);
        if (P.heat_at == 0) then steps = 0; end
        P.heat_at = now;
        for i = 1, 8 do P.heat[i] = math.max(0, P.heat[i] - steps); end
    end
end
local function threshold()
    local t = 30;
    for slot = 0, 15 do
        local w = G.worn(slot);
        local n = w and w.name;
        if (n) then for _, g in ipairs(THRESHOLD_GEAR) do if (n:find(g[1], 1, true) == 1) then t = t + g[2]; break; end end end
    end
    return t;
end

local function maneuvers(b)
    local out = {};
    local th = threshold();
    for i, el in ipairs(ELEMENTS) do
        out[#out + 1] = { n = el .. ' Maneuver', k = 'ja', t = '<me>', timer = 210, el = i, count = b[BUFF_MANEUVER + i - 1] or 0,
            heat = P.heat[i], th = th };
    end
    return out;
end

-- this frame's state: nil (nothing to show), or { fam, lvl, pet, items, call }
function P.state(ctx)
    local f = Fm();
    if (f == nil or (f.cfg and f.cfg.petbar == false)) then return nil; end
    if (f.safe and f.safe()) then return nil; end
    local pet = P.pet();
    local fam, lvl = P.family(pet);
    if (fam == nil) then return nil; end
    local items = {};
    if (pet) then
        for _, c in ipairs(CMDS[fam]) do if (c.lv <= lvl) then items[#items + 1] = c; end end
        if (#items == 0) then return nil; end
    else
        if (fam == 'GEO' or CALL[fam] == nil) then return nil; end
        for _, alts in ipairs(CALL[fam]) do
            local pick, first = nil, nil;
            for _, c in ipairs(alts) do
                if (c.lv <= lvl) then
                    first = first or c;
                    if (pick == nil and (c.timer == nil or (A and A.ability_recast(c.timer) or 0) <= 0)) then pick = c; end
                end
            end
            if (pick or first) then items[#items + 1] = pick or first; end
        end
        if (#items == 0) then return nil; end
    end
    return { fam = fam, lvl = lvl, pet = pet, items = items, call = pet == nil };
end

-------------------------------------------------------------------------------- layout

local function geo(env)
    local D = env and env.Dock or package.loaded['xi_ui_dock'];
    local r, cw, ch = 18, 46, 46;
    if (D and D.board_geo) then r, cw, ch = D.board_geo(K.compact, env and env.land, env and env.labels); end
    return r, cw, ch;
end
local function plate_w() return K.compact and 86 or 100; end

-- the band row's rect in, its new x out; P.want / P.stacked set (pure: the same answer each time in a frame; xi_ui_float's
-- draw_board makes it P.rect when it draws the capsule)
function P.place(ctx, bx, by, bw, bh, env)
    P.want, P.stacked = nil, false;
    local st = P.state(ctx);
    P.st = st;
    if (st == nil) then return bx; end
    local _, cw = geo(env);
    local n = #st.items;
    local w = 6 + (st.call and 0 or (plate_w() + 4)) + n * cw + 6;
    local W, M = env.W, env.M;
    local gap = 8;
    local left = env.left == true;
    local avail = W - 2 * M;
    if (env.land) then avail = math.min(avail, (env.cap or 640) + w + gap); end
    if (not K.compact or env.land) and (bw + gap + w <= avail) then
        local x0 = math.floor((W - (bw + gap + w)) * 0.5);
        if (left) then P.want = { x0 + bw + gap, by, w, bh }; return x0;
        else P.want = { x0, by, w, bh }; return x0 + w + gap; end
    end
    -- a short second row above the band, centred
    P.stacked = true;
    P.want = { math.floor((W - w) * 0.5), by - 6 - bh, w, bh };
    return bx;
end

-------------------------------------------------------------------------------- drawing

local function cmd_of(it)
    if (it.cmd) then return it.cmd; end
    local name = it.cmd_name or it.n;
    if (it.k == 'pet') then return ('/pet "%s" %s'):format(name, target_token(it.t)); end
    if (it.k == 'ma') then return ('/ma "%s" %s'):format(name, it.t or '<me>'); end
    return ('/ja "%s" %s'):format(name, target_token(it.t));
end
P.cmd_of = cmd_of;

local function say(text, col) P.flash = { text = text, col = col or C.orange, till = G.now() + 1.6 }; end

-- a tap: its popover, or its command (refused with a word when it cannot go now)
-- (actions, K10) why Reward cannot be used now, or nil: its recast, no food (no pet: the bar is the call button then)
function P.reward_why()
    local left = recast(103, 'Reward');
    if (left > 0) then return 'Reward · ' .. left .. 's'; end
    if (#foods() == 0) then return 'No pet food in your bags'; end
    return nil;
end
-- Reward after its food: the food equipped first (/equip ammo), Reward sent once the ammo slot holds it (4 s at most)
local REWARD = '/ja "Reward" <me>';
P.REWARD = REWARD;
function P.tick()
    local q = P.pending;
    if (q == nil) then return; end
    local now = G.now();
    if (P.pet() == nil) then P.pending = nil; return; end
    local w = G.worn(3);
    if (w and w.id == q.id) then P.pending = nil; K.haptic('medium'); G.cmd(REWARD); flog('sends ' .. REWARD); return; end
    if (now > q.till) then P.pending = nil; say(q.name .. ' not equipped', C.red); K.haptic('warning'); flog('reward: the food never reached the ammo slot'); end
end

local function run(ctx, st, it, from_pop)
    if (it.pop and it.pop_gate) then
        local why = (it.pop == 'food') and P.reward_why() or nil;
        if (why and not (P.pop and P.pop.kind == it.pop)) then say(why); K.haptic('warning'); flog('refused ' .. it.n .. ': ' .. why); return; end
    end
    if (it.food) then   -- a pet food tapped in Reward's popover: equip it, Reward follows (P.tick)
        local w = G.worn(3);
        P.pop = nil;
        if (w and w.id == it.id) then K.haptic('medium'); G.cmd(REWARD); flog('sends ' .. REWARD); return; end
        K.haptic('light');
        G.cmd(it.cmd); flog('sends ' .. it.cmd);
        P.pending = { id = it.id, name = it.n, till = G.now() + 4 };
        return;
    end
    if (it.pop) then
        if (P.pop and P.pop.kind == it.pop) then P.pop = nil; else P.pop = { kind = it.pop, from = it.n }; P.flash = nil; end
        K.haptic('light');
        flog((P.pop and 'open ' or 'close ') .. it.pop);
        return;
    end
    if (it.timer) then
        local left = recast(it.timer, it.n);
        if (left > 0) then say(it.n .. ' · ' .. left .. 's'); K.haptic('warning'); return; end
    end
    if (it.cost and it.cost > ready_charges()) then say(('%s needs %d charge%s'):format(it.n, it.cost, it.cost == 1 and '' or 's')); K.haptic('warning'); return; end
    if (it.el and buffs()[BUFF_OVERLOAD]) then say('Overloaded: Cooldown first', C.red); K.haptic('warning'); return; end
    -- (review) a command that sends the pet away (it.arm: Leave, Release, Dismiss, Deactivate, Full Circle) asks
    -- twice, as Trusts' Release all: the first tap arms it for 3 s and says so, the second sends it
    if (it.arm) then
        local now = G.now();
        if (not (P.armed and P.armed.n == it.n and now < P.armed.till)) then
            P.armed = { n = it.n, till = now + 3 };
            say('Tap again: ' .. it.n, C.red); P.flash.till = now + 3;
            K.haptic('warning');
            flog('armed ' .. it.n);
            return;
        end
        P.armed = nil;
    end
    local c = cmd_of(it);
    K.haptic('medium');
    G.cmd(c);
    flog('sends ' .. c);
    if (it.el) then heat_tick(); P.heat[it.el] = P.heat[it.el] + 15; end
    if (it.n == 'Cooldown') then for i = 1, 8 do P.heat[i] = P.heat[i] / 2; end end
    if (it.n == 'Deactivate') then for i = 1, 8 do P.heat[i] = 0; end end
    if (from_pop) then P.pop = nil; end
end
P.run = run;

local function icon(dl, it, cx, cy, r, labels, cw, down, extra)
    local left, frac = 0, 0;
    if (it.timer) then left, frac = recast(it.timer, it.n); end
    local dim = left > 0 or (extra and extra.dim);
    local pr = down and (r - 2) or r;
    K.circle(dl, cx, cy + 1, pr + 0.5, K.fade(C.bg, 0.24));
    local kind = (it.k == 'ma' or it.k == 'item') and it.k or (it.k == 'pet' and 'pet' or 'ja');
    if (it.glyph) then
        K.circle(dl, cx, cy, pr, C.elevated);
        K.glyph(dl, it.glyph, cx, cy, pr * 1.2, C.label, 1.6);
    elseif (Art) then
        local D = package.loaded['xi_ui_dock'];
        Art.disc(dl, kind, it.art or it.n, cx, cy, pr, (left > 0) and ((D and D.COOL_A) or 140) or (dim and true or nil));
    else K.circle(dl, cx, cy, pr, C.elevated); K.glyph(dl, 'paw', cx, cy, pr, C.label, 1.6); end
    if (down) then K.circle(dl, cx, cy, pr, K.fade(C.bg, 0.28)); end
    if (left > 0) then
        local D = package.loaded['xi_ui_dock'];
        if (D and D.cooldown) then D.cooldown(dl, cx, cy, r, frac, left, K.hud(12)); end
    end
    if (it.pop) then   -- it opens a popover: a small chevron badge at its top
        K.circle(dl, cx + r * 0.72, cy - r * 0.72, 6.5, (P.pop and P.pop.kind == it.pop) and C.tint or C.elevated);
        K.glyph(dl, 'chevron_u', cx + r * 0.72, cy - r * 0.72 + 1, 11, (P.pop and P.pop.kind == it.pop) and on_accent() or C.label, 1.6);
    end
    if (extra and extra.ring) then K.circle(dl, cx, cy, r + 2.5, extra.ring, false, 2); end
    if (extra and extra.pips) then   -- Ready's charges: a dot each, lit while there
        local n = extra.pips[2];
        for i = 1, n do
            local px = cx + (i - (n + 1) * 0.5) * 7;
            K.circle(dl, px, cy + r - 1, 2.6, (i <= extra.pips[1]) and C.yellow or K.fade(C.label3, 0.9));
        end
    end
    if (extra and extra.badge) then
        K.circle(dl, cx + r * 0.72, cy + r * 0.62, 7.5, extra.badge_col or C.green);
        K.text_c(dl, cx + r * 0.72 - 8, K.vc(cy + r * 0.62 - 6, 12, 9), 16, 9, on_accent(), extra.badge, 'bold');
    end
    if (labels) then
        local D = package.loaded['xi_ui_dock'];   -- (hud review) as the tray's: the whole name, on two lines where it needs them
        local nm, ls, sz = it.label or it.n or '?', nil, K.hud(9);
        if (D and D.label) then ls, sz = D.label(nm, nil, sz, cw - 2); else ls = { K.fit(nm, sz, cw - 2, 'semibold') }; end
        for li, l in ipairs(ls) do K.text_c(dl, cx - cw * 0.5, cy + r + 3 + (li - 1) * (sz + 1), cw, sz, dim and C.label2 or C.label, l, 'semibold'); end
    end
end

local function man_extra(st, it, b)
    if (it.pop ~= 'man') then return nil; end
    local hot = 0;
    for i = 1, 8 do hot = math.max(hot, P.heat[i]); end
    local th = threshold();
    if (b[BUFF_OVERLOAD]) then return { ring = C.red }; end
    if (hot >= th - 15) then return { ring = C.orange }; end
    return nil;
end

-- the pet's plate: its name, HP bar, MP / TP, distance, its target (or a word for a refused tap)
local function plate(dl, st, x, y, w, h)
    local p = st.pet;
    local lines = 12 + 4 + 3 + 4 + 10 + 2 + 10;
    local y0 = y + math.floor((h - lines) * 0.5);
    K.text(dl, x, y0, 12, C.label, K.fit(p.name, 12, w, 'semibold'), 'semibold');
    local by = y0 + 16;
    K.rect(dl, x, by, w, 3, K.fade(C.label3, 0.8), 1.5);
    K.rect(dl, x, by, math.max(2, w * math.min(1, p.hpp / 100)), 3, K.hp_col(p.hpp / 100), 1.5);
    local parts = { ('%d%%'):format(p.hpp) };
    if (st.fam ~= 'GEO' and st.fam ~= 'DRG' and p.mpp and p.mpp > 0) then parts[#parts + 1] = ('MP %d'):format(p.mpp); end
    if (st.fam ~= 'GEO' and p.tp) then parts[#parts + 1] = ('TP %d'):format(p.tp); end
    local ly = by + 7;
    local ds = (p.dist and p.dist > 0) and (('%.1f'):format(p.dist) .. "'") or '';
    local dw = (ds ~= '') and K.tw(ds, 10, 'semibold') or 0;
    K.text(dl, x, ly, 10, (p.tp or 0) >= 1000 and C.yellow or C.label2, K.fit(table.concat(parts, ' '), 10, w - dw - 4, 'semibold'), 'semibold');
    if (ds ~= '') then K.text(dl, x + w - dw, ly, 10, (p.dist > 20) and C.orange or C.label2, ds, 'semibold'); end
    local fl = P.flash;
    if (fl and G.now() < fl.till) then K.text(dl, x, ly + 12, 10, fl.col, K.fit(fl.text, 10, w, 'semibold'), 'semibold');
    elseif (p.target) then K.text(dl, x, ly + 12, 10, C.label3, K.fit('> ' .. p.target, 10, w, 'semibold'), 'semibold'); end
end

-- the capsule (drawn by xi_ui_float's draw_board after the band row; env: { Dock, land, labels, W, H, left })
function P.draw(ctx, dl, env)
    local st, R = P.st, P.rect;
    P.items = {};
    P.env = env;
    P.tick();
    if (st == nil or R == nil) then P.pop = nil; return; end
    local x, y, w, h = R[1], R[2], R[3], R[4];
    local r, cw = geo(env);
    local labels = env.labels;
    glass(dl, x, y, w, h, K.R.sheet, true);
    -- distinct from the band: a hairline in the pet's colour round it
    dl:AddRect({ x + 0.5, y + 0.5 }, { x + w - 0.5, y + h - 0.5 }, K.fade(C.teal, 0.55), math.min(K.R.sheet, h * 0.5), 0, 1.5);
    local z = K.zone('##fu_pet_row', x, y, w, h);
    local hit = env.hit;
    if (hit) then hit(x, y, w, h); end
    if (P.hold and not z.active) then P.hold = nil; end
    local left = env.left == true;
    local gx = x + 6;
    if (not st.call) then
        local pw = plate_w();
        local px = left and (x + w - 6 - pw) or (x + 8);
        plate(dl, st, px, y, pw - 4, labels and (h - 10) or h);
        if (not left) then gx = x + 6 + pw + 4; end
    end
    local cy = labels and (y + 6 + r) or (y + h * 0.5);
    local b = buffs();
    local now = G.now();
    for i, it0 in ipairs(st.items) do
        local it = it0;
        -- PUP overloaded: the Maneuvers button is Cooldown (red), as pupband's Next tile
        if (it.pop == 'man' and b[BUFF_OVERLOAD]) then it = { n = 'Cooldown', k = 'ja', t = '<me>', lv = 1, timer = 114 }; end
        local cx = gx + (i - 0.5) * cw;
        local tx, tw = cx - cw * 0.5, cw;
        local extra = man_extra(st, it, b);
        if (it.n == 'Cooldown') then extra = { ring = K.fade(C.red, 0.6 + 0.4 * math.sin(now * 6)) }; end
        if (it.pop == 'ready') then local n = ready_charges(); extra = { pips = { n, READY_MAX }, dim = n == 0 }; end
        if (it.cost and not it.pop) then extra = { dim = ready_charges() < it.cost }; end   -- (K10) Sic: a Ready charge
        if (it.pop == 'food' and P.reward_why() == 'No pet food in your bags') then extra = { dim = true }; end
        icon(dl, it, cx, cy, r, labels, cw, K.hit(z, 'press', tx, y, tw, h), extra);
        P.items[#P.items + 1] = { tx, y, tw, h, it = it, cx = cx, cy = cy };
        if (K.long(z, tx, y, tw, h)) then P.hold = it.n; end
        if (P.hold == it.n and z.active) or (P.preview_callout == i) then
            local D = env.Dock;
            if (D and D.draw_callout) then
                local me = ctx.party and ctx.party[1] or {};
                D.draw_callout(ctx, dl, { k = (it.k == 'pet') and 'pet' or ((it.k == 'ma') and 'util' or 'ja'), name = it.n, timer = it.timer, glyph = it.glyph or 'paw' },
                    cx, cy, r, env.M or 8, (env.W or (x + w)) - (env.M or 8), me.tp or 0, me.mp or 0);
            end
        end
        if (K.hit(z, 'tap', tx, y, tw, h)) then run(ctx, st, it, false); end
    end
end

-------------------------------------------------------------------------------- the popover

local POP_TITLE = { ready = 'Ready', rage = 'Blood Pact: Rage', ward = 'Blood Pact: Ward', man = 'Maneuvers', jug = 'Jugs', avatar = 'Summon', food = 'Reward' };
local function pop_items(st)
    local kind = P.pop and P.pop.kind;
    if (kind == 'ready') then return ready_moves(st.pet); end
    if (kind == 'rage' or kind == 'ward') then return pacts(st.pet, kind, st.lvl); end
    if (kind == 'man') then return maneuvers(buffs()); end
    if (kind == 'jug') then return jugs(); end
    if (kind == 'food') then return foods(); end
    if (kind == 'avatar') then return avatar_spells(st.lvl); end
    return {};
end
P.pop_list = pop_items;

local HEAD = 28;
local function pop_geo(n, env, cw, ch)
    local R = P.rect;
    local W, M = env.W, env.M;
    local cols = math.max(1, math.min(n, 6, math.floor((W - 2 * M - 16) / cw)));
    local rows = math.max(1, math.ceil(n / cols));
    local ih = ch + 12;   -- (names always under the icons here)
    local w = math.max(200, 16 + cols * cw);
    local h = HEAD + rows * ih + 8;
    local x = math.max(M, math.min(W - M - w, R[1] + (env.left and (R[3] - w) or 0)));
    local y = R[2] - 8 - h;
    return x, y, w, h, cols, ih;
end

-- the open popover's rect from the last frame (xi_ui_float blocks it before anything is drawn: its taps are its own)
function P.block() if (P.pop and P.pop_rect and P.rect) then return P.pop_rect; end return nil; end

function P.flush(ctx, dl)
    local f = Fm();
    local Sl = f and f.Slots;
    local st, R = P.st, P.rect;
    if (st == nil or R == nil) then P.pop, P.pop_rect = nil, nil; return; end
    if (Sl) then Sl.claim('petbar', R[1], R[2], R[3], R[4]); end
    if (P.pop == nil) then P.pop_rect = nil; return; end
    local env = P.env or { W = 0, M = 8 };
    local r, cw, ch = geo(env);
    local list = pop_items(st);
    P.pop_items = list;
    local x, y, w, h, cols, ih = pop_geo(math.max(1, #list), env, cw, ch);
    P.pop_rect = { x, y, w, h };
    if (Sl) then Sl.claim('sheet', x, y, w, h); end
    K.layer = 'petpop';
    local hits = f and f.hits and f.hits();
    if (hits) then hits[#hits + 1] = { x, y, w, h }; end
    glass(dl, x, y, w, h, 18, true);
    dl:AddRect({ x + 0.5, y + 0.5 }, { x + w - 0.5, y + h - 0.5 }, K.fade(C.teal, 0.55), 18, 0, 1.5);
    -- the title, what it waits on (charges, the pact timer, heat), and an X
    local title = POP_TITLE[P.pop.kind] or '';
    local sub = nil;
    if (P.pop.kind == 'ready') then local n, nxt = ready_charges(); sub = ('%d / %d charges'):format(n, READY_MAX) .. ((n < READY_MAX) and (' · next ' .. math.ceil(nxt) .. 's') or ''); end
    if (P.pop.kind == 'rage' or P.pop.kind == 'ward') then
        local left = recast(P.pop.kind == 'rage' and 173 or 174, title);
        sub = (left > 0) and ('ready in ' .. left .. 's') or 'ready';
        if (st.pet) then title = st.pet.name .. ' · ' .. ((P.pop.kind == 'rage') and 'Rage' or 'Ward'); end
    end
    if (P.pop.kind == 'man') then
        local hot = 0; for i = 1, 8 do hot = math.max(hot, P.heat[i]); end
        sub = buffs()[BUFF_OVERLOAD] and 'Overloaded' or ('heat ' .. math.floor(hot) .. ' / ' .. threshold());
    end
    K.text(dl, x + 12, y + 8, 13, C.label, K.fit(title, 13, w - 120, 'semibold'), 'semibold');
    if (sub) then local sw = K.tw(sub, 10, 'semibold'); K.text(dl, x + w - 44 - sw, y + 10, 10, (sub == 'Overloaded') and C.red or C.label2, sub, 'semibold'); end
    local z = K.zone('##fu_pet_pop', x, y, w, h);
    K.glyph(dl, 'xmark', x + w - 20, y + 15, 14, C.label2, 1.8);
    if (K.hit(z, 'tap', x + w - 40, y, 40, HEAD + 4)) then P.pop = nil; K.haptic('light'); flog('popover closed'); K.layer = nil; return; end
    if (#list == 0) then
        local word = ({ ready = 'No Ready moves read yet', rage = 'No pacts for this avatar', ward = 'No pacts for this avatar', jug = 'No jugs in your bag', avatar = 'No avatars known', food = 'No pet food in your bags' })[P.pop.kind] or '';
        K.text_c(dl, x, y + HEAD + (ih - 12) * 0.5, w, 12, C.label3, word, 'semibold');
    end
    P.pop_hits = {};
    local nch, b = ready_charges(), buffs();
    local bp_left = (P.pop.kind == 'rage' or P.pop.kind == 'ward') and recast(P.pop.kind == 'rage' and 173 or 174, title) or 0;
    for i, it in ipairs(list) do
        local col, row = (i - 1) % cols, math.floor((i - 1) / cols);
        local tx, ty = x + 8 + col * cw, y + HEAD + row * ih;
        local cx, cy = tx + cw * 0.5, ty + 4 + r;
        local extra = {};
        if (it.cost) then extra = { badge = tostring(it.cost), badge_col = (it.cost <= nch) and C.green or C.red, dim = it.cost > nch }; end
        if (it.el) then
            extra = { badge = (it.count > 0) and ('x' .. it.count) or nil, badge_col = C.green, dim = b[BUFF_OVERLOAD] ~= nil,
                ring = (it.heat >= it.th - 15) and C.orange or nil };
        end
        if (it.count and it.k == 'item') then extra = { badge = tostring(it.count), badge_col = it.equipped and C.tint or C.elevated }; end
        if (bp_left > 0) then extra.dim = true; end
        local shown = it;
        if (bp_left > 0) then shown = { n = it.n, k = it.k, timer = (P.pop.kind == 'rage') and 173 or 174, label = it.label }; end
        icon(dl, shown, cx, cy, r, true, cw, K.hit(z, 'press', tx, ty, cw, ih), extra);
        if (it.el and it.heat > 0) then   -- the element's heat: a short bar under the name
            local fr = math.min(1, it.heat / math.max(1, it.th));
            K.rect(dl, tx + 8, ty + ih - 4, cw - 16, 2, K.fade(C.label3, 0.8), 1);
            K.rect(dl, tx + 8, ty + ih - 4, (cw - 16) * fr, 2, (it.heat >= it.th - 15) and C.red or (C[EL_COL[it.el]] or C.tint), 1);
        end
        P.pop_hits[#P.pop_hits + 1] = { tx, ty, cw, ih, it = it };
        if (K.hit(z, 'tap', tx, ty, cw, ih)) then
            if (bp_left > 0) then say(title .. ' · ' .. bp_left .. 's'); K.haptic('warning');
            else run(ctx, st, it, true); end
        end
    end
    K.layer = nil;
end

return P;
