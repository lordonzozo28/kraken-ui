-- baseband preview: every job's pages from the real resource tables (a dump made by the addon
-- host from your game install) and fixture.lua, as JSON for render.py. Preview tooling only.
-- luajit tools/fullui_preview/baseband/pages.lua <res dump> <out.json>
local RES, OUT = arg[1], arg[2];
package.path = 'kraken-ui/ashita/addons/libs/?.lua;' .. package.path;
bit = require('bit');
local R = dofile(RES);
local FIX = dofile('tools/fullui_preview/baseband/fixture.lua');
local JOBS = { 'WAR', 'MNK', 'WHM', 'BLM', 'RDM', 'THF', 'PLD', 'DRK', 'BST', 'BRD', 'RNG', 'SAM', 'NIN', 'DRG', 'SMN', 'BLU', 'COR', 'PUP', 'DNC', 'SCH', 'GEO', 'RUN' };
local JID = {}; for i, j in ipairs(JOBS) do JID[j] = i; end
local ab_id, sp_id = {}, {};
for id, a in pairs(R.ab) do if (id < 0x600 and (ab_id[a.n] == nil or id < ab_id[a.n])) then ab_id[a.n] = id; end end
for id, s in pairs(R.sp) do if (sp_id[s.n] == nil) then sp_id[s.n] = id; end end
package.loaded['common'] = true;
package.loaded['chat'] = { header = function () return { append = function (s) return s; end }; end, message = function (s) return s; end, error = function (s) return s; end };
local cur = {};
local function ab_res(id) local a = R.ab[id]; if (a == nil) then return nil; end
    return { Id = id, Name = { a.n }, Type = a.t, RecastTimerId = a.rc, Targets = a.tg, TPCost = a.tp }; end
local function sp_res(id) local s = R.sp[id]; if (s == nil) then return nil; end
    local lv = {}; for j = 1, 24 do lv[j] = s.lv[j]; end
    return { Index = id, Id = id, Name = { s.n }, Type = s.t, Skill = s.sk, Element = s.el, Targets = s.tg, ManaCost = s.mp, LevelRequired = lv }; end
local player = {
    GetMainJob = function () return cur.mj; end, GetSubJob = function () return cur.sj; end,
    GetMainJobLevel = function () return 99; end, GetSubJobLevel = function () return 49; end,
    GetJobPointsSpent = function () return 2100; end,
    HasAbilityData = function () return true; end, HasSpellData = function () return true; end,
    HasAbility = function (_, id) return cur.ab[id] == true; end,
    HasWeaponSkill = function (_, id) return cur.ws[id] == true; end,
    HasSpell = function (_, id) return true; end,
};
local resm = {
    GetAbilityById = function (_, id) return ab_res(id); end,
    GetAbilityByName = function (_, n) return ab_id[n] and ab_res(ab_id[n]) or nil; end,
    GetSpellById = function (_, id) return sp_res(id); end,
    GetSpellByName = function (_, n) return sp_id[n] and sp_res(sp_id[n]) or nil; end,
    GetString = function (_, t, id) return JOBS[id]; end,
};
AshitaCore = { GetMemoryManager = function () return { GetPlayer = function () return player; end, GetParty = function () return {}; end }; end,
    GetResourceManager = function () return resm; end };
local U = require('xi_util');
local J = require('xi_jobkit');
local function q(s) return '"' .. tostring(s):gsub('\\', '\\\\'):gsub('"', '\\"') .. '"'; end
local out = { '{' };
local miss = {};
for ji, job in ipairs(JOBS) do
    local f = FIX[job];
    cur = { mj = JID[job], sj = JID[f.sub], ab = {}, ws = {} };
    for _, n in ipairs(f.ja) do local id = ab_id[n]; if (id and id >= 0x200) then cur.ab[id] = true; else miss[#miss + 1] = job .. ' ja ' .. n; end end
    for _, n in ipairs(f.ws) do local id = ab_id[n]; if (id and id < 0x100) then cur.ws[id] = true; else miss[#miss + 1] = job .. ' ws ' .. n; end end
    local cat = J.scan(U);
    local blue;
    if (f.blue) then blue = {}; for _, n in ipairs(f.blue) do if (sp_id[n]) then blue[sp_id[n]] = true; else miss[#miss + 1] = job .. ' blue ' .. n; end end end
    local pages = J.cut(J.pages(cat, { blue_set = blue, sky = true, shoot = f.shoot }), 18);
    out[#out + 1] = (ji > 1 and ',' or '') .. q(job) .. ':{"sub":' .. q(f.sub) .. ',"counts":[' .. #cat.ws .. ',' .. #cat.ab .. ',' .. #cat.sp .. '],"pages":[';
    for pi, p in ipairs(pages) do
        local t = {};
        for _, x in ipairs(p.tiles) do t[#t + 1] = '{"t":' .. q(x.t) .. ',"n":' .. q(x.n or x.label or x.t) .. ',"tgt":' .. q(x.tgt or '') .. ',"sp":' .. tostring(x.sp == true) .. '}'; end
        out[#out + 1] = (pi > 1 and ',' or '') .. '{"name":' .. q(p.name) .. ',"kind":' .. q(p.kind) .. ',"tiles":[' .. table.concat(t, ',') .. ']}';
    end
    out[#out + 1] = ']}';
end
out[#out + 1] = '}';
local fh = io.open(OUT, 'w'); fh:write(table.concat(out, '\n')); fh:close();
for _, m in ipairs(miss) do io.stderr:write('fixture name not in the game: ' .. m .. '\n'); end
