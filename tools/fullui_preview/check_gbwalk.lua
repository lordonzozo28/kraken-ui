-- check_gbwalk.lua (r17n gear sets): the whole first-use path of Gear Builder, headless, on fake LuAshitacast folders,
-- the way a player with no setup walks it from the page alone:
--   (a) WAR, a character folder with only its job profile (no builder/ folder, no engine)
--   (b) BST on a second character with NO LuAshitacast folder at all (Onzozo's Chocobogirl), the first character (Rinna)
--       having the bundle's imported BST rules
-- For each: open (no file), a set from what is worn, rename it, close and reopen (still there), rules for it at idle /
-- engaged / a weapon skill / pet abilities (Ready, Sic, Reward, Call Beast, a Ready move), switch the builder on from the
-- page (the engine copied in, switch.lua written, "/lac load GearBuilder" sent for the player), see it ACTIVE from
-- what the real engine prints, a job change loads it again by itself, switch back to the job's own profile.
-- LuAshitacast is a stand-in that answers the lines the page sends the way LuAshitacast does (its "Loaded profile" /
-- "Profile not found" lines, with its colour codes), and loads the REAL engine (addons/fullui/GearBuilder.lua) over the
-- files the page wrote, so the engine's own "[Builder] ..." line is what the page reads.
-- Also: nothing but GearBuilder.lua and builder/*.lua is ever written; the job profiles and the other character's
-- files are byte-identical after; the state is "not known" until LuAshitacast says something, and "did not answer"
-- when it never does.
--   ~/Git/xoa-fullui/build/luajit tools/fullui_preview/check_gbwalk.lua   (from the worktree root)
package.path = 'kraken-ui/ashita/addons/libs/?.lua;' .. package.path;
local zero = setmetatable({}, { __index = function () return 0; end });
local K = setmetatable({ C = zero, T = zero, R = zero, compact = true, frame_no = 1 }, { __index = function () return function () return nil; end end });
K.rgba = function () return 0; end
K.now = 0;
package.loaded['xi_ui_ios'] = K;
package.loaded['imgui'] = {};
local Chat = require('xi_ui_chat');
local P = require('xi_ui_gearbuilder');
local GB = P.GB;

local bad, n = 0, 0;
local function ok(c, what) n = n + 1; if (not c) then bad = bad + 1; print('FAIL ' .. what); end end
local function sh(s) return os.execute(s .. ' >/dev/null 2>&1'); end
local function read(p) local f = io.open(p, 'rb'); if (f == nil) then return nil; end local s = f:read('*a'); f:close(); return s; end
local function md5(p) local h = io.popen("md5 -q '" .. p .. "' 2>/dev/null"); local s = h:read('*l'); h:close(); return s; end
local function tree(d) local h = io.popen("cd '" .. d .. "' && find . -type f | sort"); local s = h:read('*a'); h:close(); return s; end

local ROOT = os.tmpname(); os.remove(ROOT); ROOT = ROOT .. '_gbwalk/';
local LAC = ROOT .. 'config/addons/luashitacast/';
sh("rm -rf '" .. ROOT .. "'; mkdir -p '" .. LAC .. "'");
-- the host's file calls as the phone has them (xi.fs: is_dir, mkdir, list)
xi = { info = { root = ROOT }, fs = {
    is_dir = function (p) return os.execute("test -d '" .. p .. "'") == 0 or os.execute("test -d '" .. p .. "'") == true; end,
    mkdir = function (p) return sh("mkdir -p '" .. p .. "'"); end,
    list = function (p, dirs) local out = {}; local h = io.popen("ls -1 '" .. p .. "' 2>/dev/null"); for l in h:lines() do if (not dirs or os.execute("test -d '" .. p .. l .. "'") == 0 or os.execute("test -d '" .. p .. l .. "'") == true) then out[#out + 1] = l; end end h:close(); return out; end,
} };
GB.ship = nil;   -- (the real ship path: <root>addons/fullui/GearBuilder.lua, a copy of the stage's)
sh("mkdir -p '" .. ROOT .. "addons/fullui'; cp kraken-ui/ashita/addons/fullui/GearBuilder.lua '" .. ROOT .. "addons/fullui/'");
ok(md5('kraken-ui/ashita/addons/fullui/GearBuilder.lua') == md5('tools/gearbuilder/jobs/Rinna_100001/GearBuilder.lua'),
    'the engine Full UI ships is the bundle engine byte for byte (install_part2 then says "already")');

-------------------------------------------------------------------------------- the LuAshitacast stand-in
local CH = {};   -- Ashita's chat lib: its colour codes, as the phone prints them
CH.color1 = function (c, s) return ('\30%c%s\30\1'):format(c, s); end
CH.header = function (s) return ('\30\81[\30\6%s\30\81]\30\1 '):format(s); end
CH.message = function (s) return CH.color1(106, s); end
CH.error = function (s) return CH.color1(68, s); end
string.append = string.append or function (a, b) return a .. b; end
local W = { char = nil, job = nil, worn = {}, lines = {}, profile = nil };
local function say(raw) W.lines[#W.lines + 1] = raw; P.on_line(Chat.clean(raw)); end
local function wpath(p) return (p:gsub('\\', '/')); end
local function run_engine(path)
    local f = assert(loadfile(path));
    local env;
    env = setmetatable({
        chat = CH, gSettings = {}, gState = { PlayerName = W.char:match('^(.-)_'), PlayerId = tonumber(W.char:match('_(%d+)$')) },
        AshitaCore = { GetInstallPath = function () return ROOT; end },
        ashita = { fs = { exists = function (p) return read(wpath(p)) ~= nil; end } },
        loadfile = function (p) return loadfile(wpath(p)); end,
        io = { open = function (p, m) return io.open(wpath(p), m); end },
        print = function (s) say(s); end,
        gFunc = setmetatable({}, { __index = function () return function () end; end }),
        gData = { GetPlayer = function () return { MainJob = W.job, SubJob = 'WAR', Status = 'Idle', HPP = 100, MPP = 100, TP = 0 }; end,
            GetCurrentSet = function () return W.worn; end, GetBuffCount = function () return 0; end, GetEquipment = function () return {}; end,
            GetPet = function () return nil; end, GetEnvironment = function () return {}; end },
    }, { __index = _G });
    setfenv(f, env);
    local prof = f();
    env.gProfile = prof;
    return prof;
end
-- what LuAshitacast does with a line the page sends
local function lac(line)
    local dir = LAC .. W.char .. '/';
    local arg = line:match('^/lac load%s+(%S+)$');
    if (line == '/lac load') then   -- AutoLoadProfile
        local p = dir .. W.job .. '.lua';
        if (read(p)) then W.profile = 'job'; say(CH.header('LuAshitacast') .. CH.message('Loaded profile: ') .. CH.color1(2, W.job .. '.lua'));
        else W.profile = nil; say(CH.header('LuAshitacast') .. CH.error('Profile not found matching: ') .. CH.color1(2, W.char:match('^(.-)_') .. '_' .. W.job)); end
    elseif (arg) then
        local p = dir .. arg .. '.lua';
        if (read(p)) then
            say(CH.header('LuAshitacast') .. CH.message('Loaded profile: ') .. CH.color1(2, arg .. '.lua'));
            W.profile = run_engine(p);
            W.profile.OnLoad();
        else W.profile = nil; say(CH.header('LuAshitacast') .. CH.error('Profile not found matching: ') .. CH.color1(2, arg)); end
    elseif (line:match('^/lac fwd ')) then
        local args = {};
        for a in line:sub(10):gmatch('%S+') do args[#args + 1] = a; end
        if (type(W.profile) == 'table' and W.profile.HandleCommand) then W.profile.HandleCommand(args); end
    end
end
local sent = {};
GB.cmd = function (s) sent[#sent + 1] = s; lac(s); end
local function last_sent() return sent[#sent]; end
local clock = 100;
local real_clock = os.clock;
os.clock = function () return clock; end
local function tick(sec) local t1 = clock + sec; while (clock < t1) do clock = clock + 0.25; P.tick({}); end end

-------------------------------------------------------------------------------- one walk
local GEAR = { [0] = { name = 'Ragnarok' }, [4] = { name = 'Sakpata\'s Helm' }, [5] = { name = 'Sakpata\'s Plate' }, [6] = { name = 'Sakpata\'s Gauntlets', aug = true } };
local function walk(tag, char, job, o)
    W.char, W.job, W.worn = char, job, { Main = 'Ragnarok', Head = 'Sakpata\'s Helm' };
    GB.lac = { seq = 0, profile = nil, prof_seq = 0, prof_at = nil, notfound = nil, run = nil };
    GB.pend, GB.tk, GB.cache = nil, { job = nil }, {};
    P.sim = { job = job, dir = LAC .. char .. '/', engine = nil, worn = function (g) return GEAR[g]; end };
    P.view, P.msg, P.live_sim, P.mode = nil, nil, nil, 'adv';
    local before = {};
    for _, f in ipairs(o.keep or {}) do before[f] = md5(f); end
    -- 0 nothing said yet: honest
    local t, j, err = P.data({});
    ok(t == nil and err == nil and j == job, tag .. ': no rules file yet, no error (' .. tostring(err) .. ')');
    ok(GB.live(job).state == 'unknown', tag .. ': nothing said by LuAshitacast yet: "not known" (' .. GB.live(job).state .. ')');
    -- the login: LuAshitacast's own load for the job
    lac('/lac load');
    local L0 = GB.live(job);
    ok(L0.state == o.login_state, tag .. ': after the login it says ' .. tostring(o.login_state) .. ' (' .. L0.state .. ': ' .. L0.text .. ')');
    if (o.copy_from) then
        local others = GB.others(job);
        ok(#others == 1 and others[1].who == o.copy_from, tag .. ': the other character\'s ' .. job .. ' rules offered (' .. #others .. ')');
        local okc, e = GB.copy_from(job, others[1] and others[1].path or '');
        ok(okc, tag .. ': copied ' .. tostring(o.copy_from) .. '\'s rules: ' .. tostring(e));
    end
    -- 1 a set from what is worn: the builder does not run, so the names at once (no 2 s wait, no line sent)
    local ns = #sent;
    P.save_worn(nil, job);
    ok(#sent == ns, tag .. ': Save from what you wear sends nothing while the builder does not run');
    t = P.data({});
    P.capture_step(t, job);
    t, j, err = P.data({});
    ok(t ~= nil and err == nil, tag .. ': saved a file (' .. tostring(err) .. ', ' .. tostring(P.msg and P.msg.text) .. ')');
    if (t == nil) then return; end
    local worn = 'Worn';
    if (o.copy_from) then worn = GB.free_name(GB.load(job), 'Worn'); worn = (t.sets['Worn'] and 'Worn') or worn; end
    ok(t.sets[worn] and t.sets[worn].items.Head == 'Sakpata\'s Helm' and t.sets[worn].items.Main == 'Ragnarok', tag .. ': the set has what is worn');
    ok(P.view and P.view.kind == 'set' and P.view.name == worn, tag .. ': the set opens');
    -- 2 name it (the bar's field; typed text handed back)
    local asked;
    P.ask_name({ compose = function (s) asked = s; end }, worn);
    ok(asked == '/fullui setname ', tag .. ': Rename opens the bar as the setname field');
    ok(P.named({}, '  Idle DT ') == true, tag .. ': renamed (' .. tostring(P.msg and P.msg.text) .. ')');
    -- 3 close and reopen: from the file
    GB.cache = {}; P.view = nil;
    t = P.data({});
    ok(t and t.sets['Idle DT'] and t.sets[worn] == nil, tag .. ': reopened, the set is there by its name');
    -- a second set
    W.worn = { Main = 'Ragnarok', Body = 'Sakpata\'s Plate' };
    P.save_worn(nil, job); P.capture_step(P.data({}), job);
    t = P.data({});
    local tp = P.view and P.view.name;
    P.ask_name({ compose = function () end }, tp);
    ok(P.named({}, 'TP') == true, tag .. ': second set named TP');
    -- 4 rules: idle, engaged, a weapon skill, the pet abilities
    local function rule(set, m, names)
        t = P.data({});
        local t2, i = GB.rule_for_set(t, set, m);
        if (names) then t2 = GB.set_match(t2, i, names); end
        local oks, e = GB.save(job, t2, 'test');
        ok(oks, tag .. ': rule ' .. set .. ' at ' .. m .. ' saved (' .. tostring(e) .. ')');
        return i;
    end
    rule('Idle DT', 'idle'); rule('TP', 'engaged');
    local wsi = rule('TP', 'weaponskill', { o.ws });
    for _, pa in ipairs(o.pet or {}) do rule('TP', pa[1], pa[2]); end
    t = P.data({});
    ok(t.rules[wsi].label == o.ws and GB.match_text(t.rules[wsi]) == 'It is ' .. o.ws, tag .. ': the WS rule is named after its weapon skill');
    ok(GB.check(t, job) == nil, tag .. ': the engine checks the file: ' .. tostring(GB.check(t, job)));
    -- 5 switch it on from the page: one tap
    local L1 = GB.live(job);
    ok(L1.act == 'on', tag .. ': the button offers Use Gear Builder (' .. tostring(L1.act) .. ')');
    local oka, why = GB.act('on', job, clock);
    ok(oka and why == '/lac load GearBuilder', tag .. ': on: ' .. tostring(why));
    ok(read(LAC .. char .. '/GearBuilder.lua') == read('kraken-ui/ashita/addons/fullui/GearBuilder.lua'), tag .. ': the engine was copied into the character\'s folder');
    ok(GB.switched(job), tag .. ': switch.lua says builder for ' .. job);
    ok(last_sent() == '/lac load GearBuilder', tag .. ': sent for the player: ' .. tostring(last_sent()));
    local L2 = GB.live(job, clock);
    ok(L2.state == 'builder' and L2.col == 'green', tag .. ': ACTIVE from the engine\'s own line (' .. L2.state .. ': ' .. L2.text .. ')');
    -- Equip now and the augment capture now go to the engine
    ns = #sent;
    GB.capture_request(os.time());
    ok(sent[ns + 1] == '/lac fwd gbcapture', tag .. ': with the builder running, Save from what you wear asks the engine');
    local got = GB.capture_poll();
    ok(got and got.items and got.items.Main == 'Ragnarok', tag .. ': the engine wrote worn.lua and it reads');
    ok(GB.equip_line('Idle DT') == '/lac fwd set "Idle DT"' and GB.equip_line('TP') == '/lac fwd set TP', tag .. ': Equip now line quotes a name with a space');
    -- 6 a job change and back: LuAshitacast loads the job's own, the page loads the builder again by itself
    tick(1);   -- (the page has seen this job a while: no load of its own while nothing changes)
    ns = #sent;
    tick(12);
    ok(#sent == ns, tag .. ': no job change: nothing sent by itself');
    W.job = ('WAR' == job) and 'NIN' or 'WAR'; P.sim.job = W.job;
    tick(1); lac('/lac load'); tick(2);
    W.job = job; P.sim.job = job;
    ns = #sent;
    tick(0.5); lac('/lac load'); tick(3);
    ok(sent[ns + 1] == '/lac load GearBuilder' and #sent == ns + 1, tag .. ': after the job change back, /lac load GearBuilder once (' .. table.concat(sent, ' | ', ns + 1) .. ')');
    ok(GB.live(job, clock).state == 'builder', tag .. ': active again after the job change (' .. GB.live(job, clock).text .. ')');
    -- 7 back to the job's own profile
    oka, why = GB.act('off', job, clock);
    ok(oka and last_sent() == '/lac load', tag .. ': off sends /lac load');
    ok(not GB.switched(job), tag .. ': switch.lua: off for ' .. job);
    local L3 = GB.live(job, clock);
    ok(L3.state == o.off_state, tag .. ': after off: ' .. tostring(o.off_state) .. ' (' .. L3.state .. ': ' .. L3.text .. ')');
    -- what was written: only GearBuilder.lua and builder/*.lua; the kept files unchanged
    for f, m in pairs(before) do ok(md5(f) == m, tag .. ': unchanged: ' .. f); end
    for f in tree(LAC .. char):gmatch('[^\n]+') do
        local rel = f:gsub('^%./', '');
        ok(rel == 'GearBuilder.lua' or rel:match('^builder/[^/]+%.lua$') or (o.own and o.own[rel]), tag .. ': a file the page may write: ' .. rel);
    end
end

-- (a) WAR: a character folder with only WAR.lua
sh("mkdir -p '" .. LAC .. "Solo_1'"); io.open(LAC .. 'Solo_1/WAR.lua', 'w'):write('return {}\n'):close();
walk('WAR (no rules)', 'Solo_1', 'WAR', { login_state = 'job', off_state = 'job', ws = 'Upheaval', keep = { LAC .. 'Solo_1/WAR.lua' }, own = { ['WAR.lua'] = true } });

-- (b) BST on a second character with no folder; Rinna has the bundle
sh("mkdir -p '" .. LAC .. "Rinna_100001'; cp -R tools/gearbuilder/jobs/Rinna_100001/. '" .. LAC .. "Rinna_100001/'");
local keep = {};
for f in tree(LAC .. 'Rinna_100001'):gmatch('[^\n]+') do keep[#keep + 1] = LAC .. 'Rinna_100001/' .. f:gsub('^%./', ''); end
walk('BST (imported)', 'Chocobogirl_785752', 'BST', { login_state = 'none', off_state = 'none', ws = 'Rampage', copy_from = 'Rinna', keep = keep,
    pet = { { 'ability', { 'Ready', 'Sic' } }, { 'ability', { 'Reward' } }, { 'ability', { 'Call Beast', 'Bestial Loyalty' } }, { 'pet', { 'Sweeping Gouge' } } } });
local tb = P.data({});
ok(tb and #tb.rules > 30, 'BST: the copied imported rules are there with the new ones (' .. tostring(tb and #tb.rules) .. ')');

-------------------------------------------------------------------------------- (c) the Simple view: a new player, BST, no folder at all
-- the cards one by one: put the gear on, Save; each makes its set AND its rule, the page stays on the cards; the
-- walkthrough's "seen" kept in builder/; on with one tap; nothing but builder/*.lua and GearBuilder.lua written
do
    local char, job = 'Newbie_3', 'BST';
    W.char, W.job = char, job;
    GB.lac = { seq = 0, profile = nil, prof_seq = 0, prof_at = nil, notfound = nil, run = nil };
    GB.pend, GB.tk, GB.cache, GB.easy_seen_mem = nil, { job = nil }, {}, nil;
    GB.cmd = function (s) sent[#sent + 1] = s; lac(s); end
    P.sim = { job = job, dir = LAC .. char .. '/', worn = function (g) return GEAR[g]; end };
    P.view, P.msg, P.mode = nil, nil, 'easy';
    local t0 = P.data({});
    ok(t0 == nil and not GB.easy_seen(), 'easy: no file, the walkthrough not seen yet');
    ok(GB.mark_easy_seen() and GB.easy_seen(), 'easy: the walkthrough marked seen');
    GB.easy_seen_mem = nil;
    ok(GB.easy_seen(), 'easy: seen read back from builder/fullui_easy.lua');
    lac('/lac load');
    local keys = GB.easy_keys(job);
    ok(table.concat(keys, ',') == 'idle,engaged,ws,pet', 'easy: BST asks for idle, fighting, weapon skills, pet moves (' .. table.concat(keys, ',') .. ')');
    for k_, key in ipairs(keys) do
        P.save_worn(GB.EASY[key].set, job, key);
        P.capture_step(P.data({}), job);
        local t = P.data({});
        local st = t and GB.easy_state(t, key);
        ok(st and st.saved and st.pieces >= 3, 'easy: ' .. key .. ' saved as its set and rule (' .. tostring(P.msg and P.msg.text) .. ')');
        ok(P.view == nil and P.mode == 'easy', 'easy: the page stays on the cards after ' .. key);
        ok(t and #t.rules == k_, 'easy: one rule per card (' .. tostring(t and #t.rules) .. ')');
    end
    local t = P.data({});
    ok(GB.check(t, job) == nil, 'easy: the engine checks the file: ' .. tostring(GB.check(t, job)));
    -- Save again: the set changes, no second rule
    W.worn = { Main = 'Ragnarok' };
    P.save_worn('Idle', job, 'idle'); P.capture_step(P.data({}), job);
    t = P.data({});
    ok(#t.rules == 4, 'easy: Save again adds no rule (' .. #t.rules .. ')');
    local oka, why = GB.act('on', job, clock);
    ok(oka and GB.live(job, clock).state == 'builder', 'easy: Turn on runs it (' .. tostring(why) .. ', ' .. GB.live(job, clock).text .. ')');
    for f in tree(LAC .. char):gmatch('[^\n]+') do
        local rel = f:gsub('^%./', '');
        ok(rel == 'GearBuilder.lua' or rel:match('^builder/[^/]+%.lua$'), 'easy: a file the page may write: ' .. rel);
    end
    P.mode = 'adv';
end

-------------------------------------------------------------------------------- honest when LuAshitacast is silent
W.char, W.job = 'Solo_1', 'WAR';
P.sim = { job = 'WAR', dir = LAC .. 'Solo_1/' };
P.data({});
GB.lac = { seq = 0, profile = nil, prof_seq = 0 };
GB.cmd = function (s) sent[#sent + 1] = s; end   -- (LuAshitacast not loaded: no answer)
GB.act('load', 'WAR', clock);
ok(GB.live('WAR', clock + 1).state == 'wait', 'silent: waiting right after the send');
local Ls = GB.live('WAR', clock + 7);
ok(Ls.state == 'silent' and Ls.act == 'load' and Ls.text:find('did not answer', 1, true), 'silent: says LuAshitacast did not answer, offers Send again (' .. Ls.text .. ')');
-- a broken switch file is never overwritten
io.open(LAC .. 'Solo_1/builder/switch.lua', 'w'):write('return { WAR = '):close();
local okb, wb = GB.set_switch('WAR', true);
ok(not okb and read(LAC .. 'Solo_1/builder/switch.lua') == 'return { WAR = ', 'a switch.lua that does not read is not changed (' .. tostring(wb) .. ')');
-- a name with a quote or nothing in it
local tr = P.data({});
ok(GB.rename_set(tr, 'TP', '   ') == nil and select(2, GB.rename_set(tr, 'TP', 'Idle DT')):find('already'), 'rename refuses an empty name and a taken one');

os.clock = real_clock;
sh("rm -rf '" .. ROOT .. "'");
print(('check_gbwalk: %d checks, %d failed'):format(n, bad));
os.exit(bad == 0 and 0 or 1);
