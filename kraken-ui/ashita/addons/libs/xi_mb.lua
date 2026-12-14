--[[
  xi_mb -- what you can magic burst right now (addons/libs/xi_mb.lua), from your main job and your
  subjob, for the burst nodules (xi_burst). Every band asks it the same way, so every job gets
  nodules whenever its main/sub combination has something that can burst, and none when it has
  nothing.

    M.options(sc, o) -> items     items for xi_burst, for a skillchain that landed:
        { name, tier, el (xi_skin element index), spell or pact, cmd = '/ma "X" <t>', timer (pacts) }
      o = { avatar = name of the out avatar (SMN), max = 8 }
    M.castable(name) -> bool      known, and your main or sub job is high enough for it

  Counted: elemental nukes (the best tier you can cast), helixes (SCH), elemental ninjutsu
  (San / Ni / Ichi; Utsusemi never), Banish and Holy (Light), Noctohelix, Kaustra and Comet (Dark),
  and on SMN the out avatar's magical blood pacts of the burst's element. One or two per element.
--]]

require('common');
local U = require('xi_util');
local XC = require('xi_chain');
local okw, WS = pcall(require, 'xi_ws');

local M = {};
local EL_INDEX = { Fire = 1, Ice = 2, Wind = 3, Earth = 4, Thunder = 5, Water = 6, Light = 7, Dark = 8 };

local NUKE = { Fire = 'Fire', Ice = 'Blizzard', Wind = 'Aero', Earth = 'Stone', Thunder = 'Thunder', Water = 'Water' };
local TIERS = { ' VI', ' V', ' IV', ' III', ' II', '' };
local HELIX = { Fire = 'Pyrohelix', Ice = 'Cryohelix', Wind = 'Anemohelix', Earth = 'Geohelix', Thunder = 'Ionohelix',
    Water = 'Hydrohelix', Light = 'Luminohelix', Dark = 'Noctohelix' };
local NINJ = { Fire = 'Katon', Ice = 'Hyoton', Wind = 'Huton', Earth = 'Doton', Thunder = 'Raiton', Water = 'Suiton' };
local LIGHT = { { 'Holy II', 'Holy' }, { 'Banish III', 'Banish II', 'Banish' } };
local DARK = { { 'Kaustra' }, { 'Comet' } };
local AVATAR_EL = { Ifrit = 'Fire', Shiva = 'Ice', Garuda = 'Wind', Siren = 'Wind', Titan = 'Earth', Ramuh = 'Thunder',
    Leviathan = 'Water', Carbuncle = 'Light', ['Cait Sith'] = 'Light', Fenrir = 'Dark', Diabolos = 'Dark' };

function M.castable(name) return (U.can_cast(name)); end

local function first(list)
    for _, n in ipairs(list) do if (M.castable(n)) then return n; end end
    return nil;
end

local function split(name)
    local base, tier = name:match('^(.-)%s+([IVX]+)$');
    if (base == nil) then base, tier = name:match('^(.-):%s+(%a+)$'); end
    if (base == nil) then return name, ''; end
    return base, tier;
end

local function spell_item(el, name)
    local base, tier = split(name);
    return { name = base, tier = tier, el = EL_INDEX[el], spell = name, cmd = ('/ma "%s" <t>'):format(name) };
end

function M.options(sc, o)
    o = o or {};
    local out = {};
    for _, el in ipairs(XC.burst[sc] or {}) do
        local here = {};
        if (NUKE[el]) then
            local list = {};
            for _, t in ipairs(TIERS) do list[#list + 1] = NUKE[el] .. t; end
            local n = first(list); if (n) then here[#here + 1] = spell_item(el, n); end
            local nj = first({ NINJ[el] .. ': San', NINJ[el] .. ': Ni', NINJ[el] .. ': Ichi' });
            if (nj) then here[#here + 1] = spell_item(el, nj); end
        elseif (el == 'Light') then
            for _, l in ipairs(LIGHT) do local n = first(l); if (n) then here[#here + 1] = spell_item(el, n); end end
        elseif (el == 'Dark') then
            for _, l in ipairs(DARK) do local n = first(l); if (n) then here[#here + 1] = spell_item(el, n); end end
        end
        if (HELIX[el]) then
            local h = first({ HELIX[el] .. ' II', HELIX[el] });
            if (h) then here[#here + 1] = spell_item(el, h); end
        end
        -- SMN: the out avatar's magical blood pacts, when its element bursts
        if (o.avatar and AVATAR_EL[o.avatar] == el and okw and WS and WS.pacts and WS.pacts[o.avatar]) then
            local mag = {};
            for _, p in ipairs(WS.pacts[o.avatar]) do
                if (p.type == 'rage' and p.kind == 'magic' and not (p.effect or ''):find('astral flow', 1, true)) then mag[#mag + 1] = p.name; end
            end
            for i = math.max(1, #mag - 1), #mag do
                if (mag[i]) then
                    local base, tier = split(mag[i]);
                    here[#here + 1] = { name = base, tier = tier ~= '' and tier or 'Pact', el = EL_INDEX[el], pact = mag[i], timer = 173,
                        cmd = ('/pet "%s" <t>'):format(mag[i]) };
                end
            end
        end
        for i = 1, math.min(2, #here) do out[#out + 1] = here[i]; end
        if (#out >= (o.max or 8)) then break; end
    end
    while (#out > (o.max or 8)) do table.remove(out); end
    return out;
end

-- seconds until an item can go: its spell's recast, or the pact timer
function M.cd(item, recast_timer)
    if (item.spell) then return U.spell_cd(item.spell); end
    if (item.timer and recast_timer) then return recast_timer(item.timer) or 0; end
    return 0;
end

return M;
