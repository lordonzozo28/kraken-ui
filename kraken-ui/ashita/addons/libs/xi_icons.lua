--[[
  xi_icons -- a picture for a band's tile (addons/libs/xi_icons.lua).

  The pictures are this project's own generated set: xi_icons/gen/<ma|ja|ws|ready|x>/<slug>.png,
  found by name through xi_icons_map.lua. A tier shares its family's picture (Fire VI: Fire), a set
  shares its first member's (Boost-DEX: Boost-STR). A name with no picture gives nil and the tile
  shows two letters.

  Optional fallback: XIVHotbar2's icons, if you copy them in yourself (they are not shipped here):
      ja/<ability id, 5 digits>.png   ma/<spell id, 5 digits>.png   wpn/<00..13>.png   x/<name>.png

    I.ja(name)  I.ma(name)  I.ws(name)  I.item(name)  I.x(name)  -> ImGui texture ref | nil
    I.gen(name, kind)          the generated picture for a name (kind 'ja'/'pet'/'sp': a blood pact
                               that shares a spell's name gets its ability picture)
    I.label(name)              a control tile's generated picture by label or key (map x table, gen/x/<slug>)
    I.for_tile(t, n, icon, item, label)   the picture for a band's tile spec (xi_band K.spec_tile)
--]]

local skin = require('xi_skin');
local U = require('xi_util');

local I = {};
local function file(rel) return skin.file ~= nil and skin.file('xi_icons/' .. rel) or nil; end
I.file = file;

local okm, MAP = pcall(require, 'xi_icons_map');
if (not okm or type(MAP) ~= 'table') then MAP = { def = {}, ja = {} }; end
MAP.x = MAP.x or {};
local function slug(name) return (name:lower():gsub('[^%w]+', '_'):gsub('^_+', ''):gsub('_+$', '')); end
-- A spell's tier shares its family's picture: 'Fire VI' -> 'Fire', 'Utsusemi: San' -> 'Utsusemi'.
local TIER_WORD = { Ichi = true, Ni = true, San = true };
local function family(name)
    local b = name:gsub('%s+[IVX]+$', '');
    if (b == name) then
        local h, w = name:match('^(.-):%s*(%a+)$');
        if (h ~= nil and TIER_WORD[w]) then b = h; end
    end
    if (b ~= name and b ~= '') then return b; end
    return nil;
end
local function lookup(name, kind)
    return ((kind == 'ja' or kind == 'pet' or kind == 'sp') and MAP.ja[name]) or MAP.def[name] or MAP.def[name:lower()];
end
-- A spell of a set shares the set's picture: Boost-DEX takes Boost-STR's, Barsleepra a Bar- spell's,
-- Teleport-Holla another Teleport's. The first name in the map with the same head.
local KIN = nil;
local function kin(name)
    local head = name:match('^(%a+%-)') or name:match('^(Bar)%l') or name:match('^(Recall%-)');
    if (head == nil) then return nil; end
    if (KIN == nil) then
        KIN = {};
        local names = {};
        for n in pairs(MAP.def) do names[#names + 1] = n; end
        table.sort(names);
        for _, n in ipairs(names) do
            local h = n:match('^(%a+%-)') or n:match('^(Bar)%l');
            if (h ~= nil and KIN[h] == nil) then KIN[h] = MAP.def[n]; end
        end
    end
    return KIN[head];
end
function I.gen(name, kind)
    if (type(name) ~= 'string' or name == '') then return nil; end
    local p = lookup(name, kind);
    if (p == nil) then local b = family(name); if (b ~= nil) then p = lookup(b, kind); end end
    if (p == nil) then p = kin(name); end
    return p and file(p) or nil;
end

function I.ja(name)
    local g = I.gen(name, 'ja');
    if (g ~= nil) then return g; end
    local a = name and U.ability(name) or nil;
    if (a == nil or a.id == nil or a.id < 512) then return nil; end
    return file(('ja/%05d'):format(a.id - 512));
end

function I.ma(name)
    local g = I.gen(name, 'ma');
    if (g ~= nil) then return g; end
    local id = name and U.spell_id(name) or nil;
    if (id == nil or id <= 0) then return nil; end
    return file(('ma/%05d'):format(id));
end

-- a weapon skill's weapon from its id (the game's ids run by weapon)
local WS_RANGE = { { 1, 15, 0 }, { 16, 31, 1 }, { 32, 47, 2 }, { 48, 63, 3 }, { 64, 79, 4 }, { 80, 95, 5 }, { 96, 111, 6 },
    { 112, 127, 7 }, { 128, 143, 8 }, { 144, 159, 9 }, { 160, 175, 10 }, { 176, 191, 11 }, { 192, 207, 12 }, { 208, 223, 13 },
    { 224, 224, 1 }, { 225, 255, 2 } };
function I.ws(name)
    local g = I.gen(name, 'ws');
    if (g ~= nil) then return g; end
    local a = name and U.ability(name) or nil;
    if (a == nil or a.id == nil or a.id >= 512) then return nil; end
    for _, r in ipairs(WS_RANGE) do
        if (a.id >= r[1] and a.id <= r[2]) then return file(('wpn/%02d'):format(r[3])); end
    end
    return nil;
end

local item_cache = {};
function I.item(name)
    if (type(name) ~= 'string' or name == '') then return nil; end
    local id = item_cache[name];
    if (id == nil) then
        local ok, r = pcall(function () return AshitaCore:GetResourceManager():GetItemByName(name, 0); end);
        id = (ok and r ~= nil and r.Id ~= nil and r.Id > 0) and r.Id or false;
        item_cache[name] = id;
    end
    return id and skin.item_icon(id) or nil;
end

function I.x(name)
    if (type(name) ~= 'string' or name == '') then return nil; end
    return file('gen/x/' .. slug(name)) or file('x/' .. name);
end
-- A control tile's picture by its label or key ('Warp', 'Vere', 'stance3', 'Songs: Melee'): the map's
-- x table (labels and keys -> gen pictures), then the generated set by name, then gen/x/<slug>.
-- Only generated pictures: nil when there is none, so a caller's own fallback still runs.
function I.label(name)
    if (type(name) ~= 'string' or name == '') then return nil; end
    local p = MAP.x[name] or MAP.x[name:lower()];
    if (p ~= nil) then local f = file(p); if (f ~= nil) then return f; end end
    return I.gen(name) or file('gen/x/' .. slug(name));
end
I.pet = I.ja;     -- pet commands, blood pacts and ready moves: by name, the ability picture first
I.ready = I.ja;

-- The picture for any tile spec (xi_band K.spec_tile): t its spec, n its resolved name (a 'top'
-- tile's first weapon skill), icon / item the spec's hints (already evaluated), label its name.
function I.for_tile(t, n, icon, item, label)
    local k = t and t.t;
    if (icon ~= nil) then return I.label(icon) or I.item(icon) or I.x(icon); end
    if (k == 'ja' or k == 'sp' or k == 'pet') then return I.ja(n); end
    if (k == 'ma') then return I.ma(n); end
    if (k == 'ws' or k == 'top') then return n and I.ws(n) or nil; end
    if (k == 'ra' or (k == 'fn' and t.ra)) then return I.x('ra'); end
    if (k == 'item') then return I.item(n) or I.x('item'); end
    if (k == 'fn' and t.ws ~= nil) then return I.ws(t.ws); end
    if (k == 'lockstyle') then return I.x('lockstyle'); end
    if (k == 'lac' or k == 'fn') then   -- a profile command: its item (a weapon stance), else a picture named like it (Warp, Unlock, Status)
        local key = type(t.key) == 'string' and t.key or nil;   -- (a ready move's tile: its full name)
        -- generated pictures first (key, label, the item's name); the game's item icon and XIVHotbar2's last
        return (key and I.label(key)) or I.label(label) or (item and I.label(item))
            or (item and I.item(item)) or I.item(label) or I.x(label);
    end
    return nil;
end

return I;
