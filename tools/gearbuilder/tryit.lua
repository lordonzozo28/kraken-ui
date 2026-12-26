-- Gear Builder study: the Try-it pane's answer, from the real engine. Writes JSON for the mockups:
-- the rules data, plus one try: which rules fired (in order) and which rule put each slot on.
--   build/luajit tools/gearbuilder/tryit.lua <profiles dir> <rules file> <out.json>
package.path = 'tools/gearbuilder/?.lua;' .. package.path;
local M = require('mock');
local dir, rules, out = arg[1], arg[2], arg[3];
M.install();
local CD = 'C:\\A\\config\\addons\\luashitacast\\Rinna_100001\\';
local sw = os.tmpname(); local f = io.open(sw, 'w'); f:write('return { BLM = "builder" }'); f:close();
M.files[CD .. 'BLM.lua'] = dir .. '/BLM.lua';
M.files[CD .. 'builder\\switch.lua'] = sw;
M.files[CD .. 'builder\\BLM.rules.lua'] = rules;

local function json(v)
    local t = type(v);
    if (t == 'string') then return '"' .. v:gsub('[%c"\\]', function (c) return ('\\u%04x'):format(c:byte()); end) .. '"'; end
    if (t == 'number' or t == 'boolean') then return tostring(v); end
    if (t ~= 'table') then return 'null'; end
    local n = 0; for _ in pairs(v) do n = n + 1; end
    if (n == #v and n > 0) then local p = {}; for i = 1, #v do p[i] = json(v[i]); end return '[' .. table.concat(p, ',') .. ']'; end
    if (n == 0) then return '{}'; end
    local p = {};
    for k, x in pairs(v) do p[#p + 1] = json(tostring(k)) .. ':' .. json(x); end
    table.sort(p);
    return '{' .. table.concat(p, ',') .. '}';
end

local function try(sc)
    M.reset();
    M.player.SubJob = sc.sub or 'RDM';
    M.env.WeatherElement, M.env.DayElement = sc.weather or 'None', sc.day or 'None';
    M.target = { Distance = sc.dist or 10 };
    M.buffs['Mana Wall'] = sc.mw or nil;
    local P = assert(M.real_loadfile('tools/gearbuilder/GearBuilder.lua'))();
    gProfile = P;
    P.OnLoad();
    P.HandleCommand({ sc.stance or 'auto' });
    for _, t in ipairs(sc.toggles or {}) do P.HandleCommand({ t, 'on' }); end
    P.HandleDefault();
    local fired, src, cur = {}, {}, nil;
    P._gb.on_rule = function (r) fired[#fired + 1] = r.id; cur = r.id; end
    local eq = gFunc.EquipSet;
    gFunc.EquipSet = function (s)
        if (type(s) == 'table') then for k in pairs(s) do src[k] = cur; end end
        return eq(s);
    end
    M.action = { Name = sc.spell, Skill = sc.skill, Element = sc.element, Type = 'Spell' };
    if (sc.moment == 'precast') then P.HandlePrecast(); else P.HandlePrecast(); fired, src = {}, {}; P.HandleMidcast(); end
    gFunc.EquipSet = eq;
    local worn = {};
    for slot, v in pairs(M.worn) do worn[slot] = (type(v) == 'table') and { name = v.Name, aug = v.Augment } or { name = v }; end
    return { scenario = sc, fired = fired, source = src, worn = worn };
end

local data = assert(loadfile(rules))();
local res = {
    rules = data,
    tries = {
        try({ spell = 'Fire VI', skill = 'Elemental Magic', element = 'Fire', toggles = { 'mb' }, day = 'Fire', dist = 2, stance = 'auto' }),
        try({ spell = 'Aspir III', skill = 'Dark Magic', element = 'Dark', toggles = {}, stance = 'auto', mw = true }),
        try({ spell = 'Impact', skill = 'Elemental Magic', element = 'Dark', toggles = { 'mb' }, stance = 'kraken' }),
    },
};
local fo = assert(io.open(out, 'w')); fo:write(json(res)); fo:close();
os.remove(sw);
io.stdout:write('tries written: ', out, '\n');
