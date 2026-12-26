-- Gear Builder gates (r17l): the gear-mode tiles show only while builder/switch.lua turns the builder on for the job,
-- in both places that offer them (the tray's Gear modes section, Spotlight); the always-wear Fix takes two taps.
--   build/luajit tools/fullui_preview/check_gbgate.lua
package.path = 'kraken-ui/ashita/addons/libs/?.lua;' .. package.path;
local GB = require('xi_gb');
local fails, n = 0, 0;
local function check(ok, what) n = n + 1; if (not ok) then fails = fails + 1; print('FAIL ' .. what); end end
local tmp = os.tmpname(); os.remove(tmp);
os.execute("mkdir -p '" .. tmp .. "/builder'");
os.execute("cp tools/gearbuilder/jobs/Rinna_100001/builder/BLM.rules.lua '" .. tmp .. "/builder/'");
GB.dir, GB.cache = tmp .. '/', {};
check(#GB.gear_slots('BLM') == 0, 'builder off, no BLM profile: no builder words offered (12-11l)');
check(GB.switched('BLM') == false, 'no switch.lua: builder off');
local f = io.open(tmp .. '/builder/switch.lua', 'w'); f:write("return { BLM = 'job' }\n"); f:close();
check(GB.switched('BLM') == false, "switch BLM = 'job': builder off");
f = io.open(tmp .. '/builder/switch.lua', 'w'); f:write("return { BLM = 'builder' }\n"); f:close();
check(GB.switched('BLM') == true, "switch BLM = 'builder': builder on");
check(#GB.gear_slots('BLM') > 0, 'builder on: BLM rules offer gear slots');
check(GB.switched('WAR') == false, 'another job stays off');
os.execute("rm -rf '" .. tmp .. "'");
-- every file this gate touches must still load (r17l: a trailing comment once swallowed an end and blanked the Tray page)
for _, f in ipairs({ 'xi_pg_tray', 'xi_ui_find', 'xi_ui_gearbuilder', 'xi_gb', 'xi_warp', 'xi_ui_send' }) do
    local fn, e = loadfile('kraken-ui/ashita/addons/libs/' .. f .. '.lua');
    check(fn ~= nil, f .. '.lua loads: ' .. tostring(e));
end
local function src(p) local h = io.open(p, 'rb'); local s = h:read('*a'); h:close(); return s; end
local tray, find, ui = src('kraken-ui/ashita/addons/libs/xi_pg_tray.lua'), src('kraken-ui/ashita/addons/libs/xi_ui_find.lua'), src('kraken-ui/ashita/addons/libs/xi_ui_gearbuilder.lua');
-- (12-11l) the gate moved into GB.gear_table: the builder's rules only while it runs the job, else the profile's own modes
local gsrc = src('kraken-ui/ashita/addons/libs/xi_gb.lua');
check(gsrc:find("if (GB.switched(job)) then return (GB.load(job)); end\n    return GB.profile_gear(job);", 1, true) ~= nil, 'gear_table: rules only while switched');
check(gsrc:find("local t = GB.gear_table(job);", 1, true) ~= nil, 'gear_slots / gear_of read gear_table');
check(ui:find("and armed('gb_always')) then", 1, true) ~= nil, 'Fix needs the second tap');
local _, saves = ui:gsub('GB%.always_fix%(', '');
check(saves == 1, 'one Fix save site');
print(('check_gbgate: %d checks, %d failed'):format(n, fails));
os.exit(fails == 0 and 0 or 1);
