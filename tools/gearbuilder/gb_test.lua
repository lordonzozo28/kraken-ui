-- Gear Builder phase 2: xi_gb.lua (Full UI's data layer) checked offline against the engine and the BLM import.
--   build/luajit tools/gearbuilder/gb_test.lua <profiles dir> <rules file>
-- Try it through xi_gb must equal the engine run the offline harness way (mock.lua), save / revert must round-trip,
-- a broken edit must be refused, the capture file must read back.
package.path = 'kraken-ui/ashita/addons/libs/?.lua;tools/gearbuilder/?.lua;' .. package.path;
local dir, rules = arg[1], arg[2];
local GB = require('xi_gb');
local fails = 0;
local print = print;   -- (mock.lua takes the global print)
local function check(ok, what) if (not ok) then fails = fails + 1; print('FAIL ' .. what); end end

-- a scratch character folder
local tmp = os.tmpname(); os.remove(tmp);
os.execute('mkdir -p ' .. tmp .. '/builder');
GB.dir = tmp .. '/';
GB.engine_path = 'tools/gearbuilder/GearBuilder.lua';
local src = io.open(rules, 'rb'):read('*a');
io.open(tmp .. '/builder/BLM.rules.lua', 'wb'):write(src):close();
io.open(tmp .. '/builder/switch.lua', 'wb'):write("return { BLM = 'builder' }"):close();
local sent = {};
GB.cmd = function (s) sent[#sent + 1] = s; end

-- load and check
local t, err = GB.load('BLM');
check(t ~= nil and err == nil, 'BLM rules load and check: ' .. tostring(err));
local nsets = #GB.set_names(t);
check(nsets == 44, 'sets: ' .. nsets);
check(#t.rules == 37, 'rules: ' .. #t.rules);

-- the writer: what it writes reads back equal
local function same(a, b, path)
    if (type(a) ~= type(b)) then return false, path; end
    if (type(a) ~= 'table') then return a == b, path; end
    for k, v in pairs(a) do local ok, p = same(v, b[k], path .. '.' .. tostring(k)); if (not ok) then return false, p; end end
    for k in pairs(b) do if (a[k] == nil) then return false, path .. '.' .. tostring(k); end end
    return true;
end
local back = GB.load_table(GB.dump(t));
local ok, p = same(t, back, 'rules');
check(ok, 'dump round trip differs at ' .. tostring(p));

-- Try it == the engine run the harness way
local M = dofile('tools/gearbuilder/mock.lua');
local function harness(sc)
    M.install();
    local CD = 'C:\\A\\config\\addons\\luashitacast\\Rinna_100001\\';
    local sw = os.tmpname(); local f = io.open(sw, 'w'); f:write('return { BLM = "builder" }'); f:close();
    M.files = {};
    M.files[CD .. 'BLM.lua'] = dir .. '/BLM.lua';
    M.files[CD .. 'builder\\switch.lua'] = sw;
    M.files[CD .. 'builder\\BLM.rules.lua'] = rules;
    M.reset();
    M.player.SubJob = sc.sub or 'RDM';
    M.env.WeatherElement, M.env.DayElement = sc.weather or 'None', sc.day or 'None';
    M.target = { Distance = sc.dist or 10 };
    M.buffs['Mana Wall'] = sc.mw or nil;
    local P = assert(M.real_loadfile('tools/gearbuilder/GearBuilder.lua'))();
    gProfile = P;
    P.OnLoad();
    P.HandleCommand({ sc.stance or 'auto' });
    for _, tg in ipairs(sc.toggles or {}) do P.HandleCommand({ tg, 'on' }); end
    P.HandleDefault();
    M.action = { Name = sc.spell[1], Skill = sc.spell[2], Element = sc.spell[3], Type = 'Black Magic' };
    P.HandlePrecast();
    if (sc.moment == 'midcast') then P.HandleMidcast(); end
    os.remove(sw);
    return M.snapshot();
end
local function snap(worn)
    local out = {};
    for _, slot in ipairs(GB.SLOTS) do
        local v = worn[slot];
        if (v ~= nil) then
            local s = (type(v) == 'table') and (v.Name .. (v.Augment and ('{' .. (type(v.Augment) == 'table' and table.concat(v.Augment, '|') or v.Augment) .. '}') or '')) or v;
            out[#out + 1] = slot .. '=' .. s;
        end
    end
    return table.concat(out, ' ');
end
local TOG = { mb = 'MagicBurst', occult = 'Occult', spaekona = 'Spaekona', relicmb = 'RelicMB', dt = 'DT' };
local cases = {
    { spell = { 'Fire VI', 'Elemental Magic', 'Fire' }, toggles = { 'mb' }, day = 'Fire', dist = 2, moment = 'midcast' },
    { spell = { 'Fire VI', 'Elemental Magic', 'Fire' }, toggles = {}, weather = 'Fire', day = 'Fire', moment = 'midcast' },
    { spell = { 'Aspir III', 'Dark Magic', 'Dark' }, mw = true, moment = 'midcast' },
    { spell = { 'Impact', 'Elemental Magic', 'Dark' }, toggles = { 'mb', 'occult' }, stance = 'kraken', moment = 'midcast' },
    { spell = { 'Impact', 'Elemental Magic', 'Dark' }, moment = 'precast' },
    { spell = { 'Stun', 'Dark Magic', 'Thunder' }, sub = 'NIN', stance = 'daybreakkc', moment = 'midcast' },
    { spell = { 'Cure IV', 'Healing Magic', 'Light' }, toggles = { 'dt' }, moment = 'midcast' },
};
for i, sc in ipairs(cases) do
    local want = harness(sc);
    local tg = {};
    for _, x in ipairs(sc.toggles or {}) do tg[TOG[x]] = true; end
    local r = GB.try(t, { job = 'BLM', sub = sc.sub, spell = sc.spell, moment = sc.moment, toggles = tg,
        modes = { Stance = sc.stance or 'auto' }, day = sc.day, weather = sc.weather, dist = sc.dist,
        buffs = sc.mw and { ['Mana Wall'] = true } or {} });
    check(r.err == nil, 'try ' .. i .. ' error: ' .. tostring(r.err));
    local got = snap(r.worn or {});
    check(got == want, ('try %d (%s %s) differs:\n  engine %s\n  xi_gb  %s'):format(i, sc.spell[1], sc.moment, want, got));
    check(#r.fired > 0, 'try ' .. i .. ': nothing fired');
    for slot in pairs(r.src) do check(r.worn[slot] ~= nil, 'try ' .. i .. ': a source for an empty slot ' .. slot); end
end
-- the reasons read as words
local r = GB.try(t, { job = 'BLM', spell = GB.SPELLS[1], moment = 'midcast', modes = { Stance = 'auto' } });
local why = {};
for _, s in ipairs(r.skipped) do why[#why + 1] = GB.why_text(t, s[2], s[3]); end
check(#why > 0, 'no skipped rules with reasons');
print(('try it: %d cases equal the engine; Fire VI midcast fired %d rules, %d skipped (e.g. "%s")'):format(#cases, #r.fired, #r.skipped, why[1] or '-'));

-- save / revert
local t2 = GB.copy(t);
t2.sets.Burst.tags[#t2.sets.Burst.tags + 1] = 'test';
local oks, e = GB.save('BLM', t2, 'test');
check(oks, 'save: ' .. tostring(e));
check(GB.has_prev('BLM'), 'no .prev kept');
check(sent[#sent] == '/lac fwd gbreload', 'no reload sent');
local t3 = GB.load('BLM', true);
check(t3 and t3.sets.Burst.tags[#t3.sets.Burst.tags] == 'test', 'save did not land');
check(GB.revert('BLM'), 'revert');
local t4 = GB.load('BLM', true);
check(same(t, t4, 'r'), 'revert did not give the old file back');
-- a broken edit is refused and leaves the file alone
local bad = GB.copy(t);
bad.rules[1].equip = { 'NoSuchSet' };
local okb, eb = GB.save('BLM', bad, 'bad');
check(not okb and tostring(eb):find('NoSuchSet'), 'a broken edit was not refused: ' .. tostring(eb));
local t5 = GB.load('BLM', true);
check(same(t, t5, 'r'), 'a refused save changed the file');
print('save: checked, .prev kept, reload sent, revert round-trips, a broken edit refused (' .. tostring(eb) .. ')');

-- capture: the engine's worn.lua reads back; without it, names and unsure slots
io.open(tmp .. '/builder/worn.lua', 'wb'):write("return { at = " .. (os.time() + 1) .. ", job = 'BLM', items = {\n  Back = { Name = 'Taranus\\'s Cape', Augment = { 'INT+20', 'Mag. Acc+20' } },\n  Head = 'Ea Hat +1',\n} }\n"):close();
GB.capture_request(os.time());
local cap = GB.capture_poll();
check(cap and cap.items.Back.Name == "Taranus's Cape" and #cap.items.Back.Augment == 2, 'capture did not read back');
check(sent[#sent] == '/lac fwd gbcapture', 'capture not asked');
local byname = GB.worn_by_name(function (g) if (g == 15) then return { name = "Taranus's Cape", aug = true }; elseif (g == 4) then return { name = 'Ea Hat +1' }; end end);
check(byname.items.Back == "Taranus's Cape" and byname.unsure.Back and byname.items.Head == 'Ea Hat +1', 'worn by name');
print('capture: the engine file reads back with its augments; by name flags the augmented slot');

os.execute('rm -rf ' .. tmp);
if (fails > 0) then print(fails .. ' FAILED'); os.exit(1); end
print('gb_test: all good');
