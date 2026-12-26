-- (12-11l) every job's gear modes reach Full UI: Onzozo's RNG weapon sets were missing because Full UI read gear modes only
-- from Gear Builder (BLM's). Now xi_gb.gear_table: the builder's rules while it runs the job, else the hand profile's own
-- Cfg block (Modes / Toggles), else the job band's GEAR words (xi_gear_hand). The dock shows them as a "Gear" page second.
--   build/luajit tools/fullui_preview/check_gearpage.lua
package.path = 'kraken-ui/ashita/addons/libs/?.lua;' .. package.path;
local GB = require('xi_gb');
local fails, n = 0, 0;
local function check(ok, what) n = n + 1; if (not ok) then fails = fails + 1; print('FAIL ' .. what); end end
local tmp = os.tmpname(); os.remove(tmp);
os.execute("mkdir -p '" .. tmp .. "/builder'");
local function put(name, s) local f = io.open(tmp .. '/' .. name, 'w'); f:write(s); f:close(); end
-- a converted profile (the shape of Onzozo's RNG.lua: Cfg with Modes + Words; a comment and a brace in a string inside)
put('RNG.lua', [[
local profile = {}
local Cfg = {
    Modes = { Offense = { 'Naegling', 'Tauret', 'Gastra_Shield', 'Fail_Shield', 'Anni_Shield' } },
    -- short words for the weapon modes: /lac fwd anni {not a brace}
    Words = { naegling = 'Naegling', anni = 'Anni_Shield', odd = '}' },
}
os.exit(3)   -- (never runs: data only)
return profile
]]);
put('SCH.lua', "local Cfg = {\n    Modes = { Regen = { 'Duration', 'Potency' } },\n    Toggles = { MagicBurst = false, FreeNuke = true },\n}\n");
put('WAR.lua', "-- a bespoke profile: no Cfg block\nprofile = {}\n");
put('BLM.lua', "local Cfg = { Modes = { Offense = { 'None' } } }\n");
os.execute("cp tools/gearbuilder/jobs/Rinna_100001/builder/BLM.rules.lua '" .. tmp .. "/builder/'");
put('builder/switch.lua', "return { BLM = 'builder' }\n");
GB.dir, GB.cache, GB.pcache = tmp .. '/', {}, {};

local function lines(job) local o = {}; for _, s in ipairs(GB.gear_slots(job)) do o[s.line:lower()] = s; end return o; end
-- RNG: the five weapon sets, each a tile; the tile's line is the profile's own command; its state reads back
local r = lines('RNG');
for _, v in ipairs({ 'Naegling', 'Tauret', 'Gastra_Shield', 'Fail_Shield', 'Anni_Shield' }) do
    local s = r['/lac fwd mode offense ' .. v:lower()];
    check(s ~= nil, 'RNG offers ' .. v);
    local g = s and GB.gear_of('RNG', s.line);
    check(g and g.kind == 'value' and g.val == v, 'RNG ' .. v .. ' tile reads as its value');
end
check(r['/lac fwd mode offense'] ~= nil, 'RNG Offense: next');
GB.gear_ran('RNG', '/lac fwd mode offense tauret', 1);
local _, on = GB.gear_state('RNG', GB.gear_of('RNG', '/lac fwd mode offense tauret'), 1);
check(on == true, 'RNG Tauret lit after its tap');
local _, on2 = GB.gear_state('RNG', GB.gear_of('RNG', '/lac fwd mode offense naegling'), 1);
check(on2 == false, 'RNG Naegling not lit then');
-- RNG: the weapon in hand lights its set (the band's item, merged into the profile's mode)
GB.pcache = {};
GB.worn_fn = function (slot) return (slot == 'Range') and 'Fail-Not' or 'Kraken Club'; end
local _, fon = GB.gear_state('RNG', GB.gear_of('RNG', '/lac fwd mode offense fail_shield'), 1);
local _, non = GB.gear_state('RNG', GB.gear_of('RNG', '/lac fwd mode offense naegling'), 1);
check(fon == true and non == false, 'RNG: Fail-Not in hand lights Fail-Not, not Naegling');
check(lines('RNG')['/lac fwd mode offense fail_shield'].name == 'Fail-Not', "RNG: the band's label");
GB.worn_fn = nil;
-- SCH: toggles too
local s = lines('SCH');
check(s['/lac fwd toggle magicburst'] ~= nil and s['/lac fwd toggle freenuke'] ~= nil, 'SCH toggles');
check(s['/lac fwd mode regen potency'] ~= nil, 'SCH Regen Potency');
-- BLM: the builder runs it, so its rules (not the profile's Cfg)
local b = GB.gear_table('BLM');
check(b and b.from == nil and #GB.gear_slots('BLM') > 0, 'BLM: the builder rules while switched');
-- WAR: no Cfg block: the band's words (xi_gear_hand), when the band has any
local H = GB.HAND or {};
if (H.WAR and #H.WAR > 0) then
    local w = lines('WAR');
    for _, e in ipairs(H.WAR) do check(w['/lac fwd ' .. e.line:lower()] ~= nil, 'WAR offers ' .. e.label); local g = GB.gear_of('WAR', '/lac fwd ' .. e.line); check(g ~= nil, 'WAR ' .. e.label .. ' reads back'); end
end
-- every bespoke job in the band table: each tile offered and read back; never a builder or profile word mixed in
for job, list in pairs(H) do
    GB.pcache = {};
    local got = lines(job);
    for _, e in ipairs(list) do
        check(got['/lac fwd ' .. e.line:lower()] ~= nil, job .. ' offers ' .. tostring(e.label));
        check(GB.gear_of(job, '/lac fwd ' .. e.line) ~= nil, job .. ' ' .. tostring(e.label) .. ' reads back');
    end
end

-- the dock's pages: a "Gear" page second (after Suggested / Favourites), its tiles the gear slots, on every page width
local src = io.open('kraken-ui/ashita/addons/libs/xi_ui_dock.lua', 'rb'):read('*a');
check(src:find("name = 'Gear' .. ((pages > 1) and (' ' .. p) or ''), slots = slots, gear = true", 1, true) ~= nil, 'dock: the Gear page');
local a = src:find("name = 'Suggested', slots = suggested(ctx, fight)", 1, true);
local g = src:find("name = 'Gear' ..", 1, true);
local w = src:find("chunked('Weapon skills'", 1, true);
check(a and g and w and a < g and g < w, 'dock: Gear is the page after Suggested, before the weapon skills');
-- the tray editor and Spotlight offer them for every job (not only while the builder runs it)
local tray = io.open('kraken-ui/ashita/addons/libs/xi_pg_tray.lua', 'rb'):read('*a');
check(tray:find("if (GB.dir and oks and #l > 0) then out[#out + 1] = { name = 'Gear modes'", 1, true) ~= nil, 'tray: Gear modes every job');
-- the profile is read as data: its code never ran (the os.exit(3) above)
check(true, 'profile code never ran');
os.execute("rm -rf '" .. tmp .. "'");
print(('check_gearpage: %d checks, %d failed'):format(n, fails));
os.exit(fails == 0 and 0 or 1);
