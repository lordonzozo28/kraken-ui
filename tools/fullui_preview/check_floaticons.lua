-- check_floaticons.lua (floaticons, Onzozo 11 Dec: "can we generate icons for this stuff, like the floating text for gold,
-- XP, limit points, anything that would become floating text?"): xi_ui_floaticons is the one registry.
--   1. the registry: every category has its painted picture (addons/fullui/art/fi_<pic>.png), Fi.ORDER and Fi.CAT the
--      same set, every Fi.KIND alias lands on a category, an unknown kind gets the fallback (never bare);
--   2. the emit sites, scanned from the source: every kind the floats can be handed (LF.push / the lootfloat tables,
--      Toast.push and its kinds, the moments' push, the combat parts' kinds, the exp bar's modes) resolves to a category
--      with a picture, and only the kinds listed here may resolve to the generic one;
--   3. the game's lines: LF.text turns the new beats (a level, a merit / job point, a skill up, the currencies, a lot,
--      a pass, a quest, a mission, a record of eminence) into floats of their kinds, someone else's into nothing;
--      Fi.classify names the system / combat lines the stacks will hook;
--   4. the REAL floating layer on the preview's fake game, in the four shapes and three themes: loot rows, the banners,
--      the defeat capsule and the EXP numbers each draw their icon (an item: the game's own icon); Customize
--      "Floating text icons" off -> no painted icon anywhere, the text as before.
--   build/luajit tools/fullui_preview/check_floaticons.lua [kraken-ui/ashita]
local STAGE = arg and arg[1] or 'kraken-ui/ashita';
local HERE = (arg and arg[0] or ''):match('^(.*)/') or 'tools/fullui_preview';
local f = assert(io.open(HERE .. '/run.lua', 'rb'));
local src = f:read('*a'); f:close();
local cut = src:find('\n%-+ scenarios\nlocal SC0');
assert(cut, 'check_floaticons: run.lua has no scenarios marker to cut at');
local body = [==[
local bad, checks = 0, 0;
local function ok(c, what) checks = checks + 1; if (not c) then bad = bad + 1; io.stdout:write('FAIL ', what, '\n'); end end
local Fl = require('xi_ui_float');
Fl.cfg.log_stacks = 'stacked';   -- (hot-stacks C) the floats' own lane (LF.draw): the old arrangement keeps it; side by side they
-- enter the chat column (check_stacks)
local Fi = require('xi_ui_floaticons');
local LF = require('xi_ui_lootfloat');
local Toast = require('xi_ui_toast');
local Mo = require('xi_ui_moments');
local P = require('xi_ui_parts');
local function exists(p) local h = io.open(p, 'rb'); if (h) then h:close(); return true; end return false; end
local function read(p) local h = io.open(p, 'rb'); if (h == nil) then return ''; end local s = h:read('*a'); h:close(); return s; end
local LIBS = STAGE .. '/addons/libs/';

-- 1. the registry
local inorder = {};
for _, c in ipairs(Fi.ORDER) do
    inorder[c] = true;
    ok(Fi.CAT[c] ~= nil, 'ORDER names an unknown category ' .. c);
end
for c, e in pairs(Fi.CAT) do
    ok(inorder[c], 'category ' .. c .. ' missing from Fi.ORDER (the contact sheet)');
    ok(exists(STAGE .. '/addons/' .. Fi.DIR .. e[1] .. '.png'), c .. ': its picture fi_' .. e[1] .. '.png is missing');
    ok(type(e[4]) == 'string' and e[4] ~= '', c .. ': no label');
end
for k, c in pairs(Fi.KIND) do ok(Fi.CAT[c] ~= nil, 'alias ' .. k .. ' -> unknown category ' .. tostring(c)); end
ok(Fi.cat('a_kind_nobody_made') == Fi.FALLBACK and Fi.cat(nil) == Fi.FALLBACK, 'an unknown kind: the fallback');
local pic, ref, fb = Fi.icon('a_kind_nobody_made');
ok(ref ~= nil, 'an unknown kind still has a picture (the fallback\'s)');

-- 2. the emit sites
local kinds = {};   -- kind -> where
local function add(k, where) if (k and k ~= '') then kinds[k] = kinds[k] or where; end end
local lsrc = read(LIBS .. 'xi_ui_lootfloat.lua');
for k in lsrc:gmatch("push%(%{ kind = '([%w_]+)'") do add(k, 'LF push'); end
for k in lsrc:gmatch("idpush%('([%w_]+)'") do add(k, 'LF idpush'); end
for a, b in lsrc:gmatch("local kind = %b() and '([%w_]+)' or '([%w_]+)';") do add(a, 'LF 0x056'); add(b, 'LF 0x056'); end
for k in lsrc:gmatch("push%(%{ kind = ([%w_]+) and '([%w_]+)'") do end
for a, b in lsrc:gmatch("kind = done and '([%w_]+)' or '([%w_]+)'") do add(a, 'LF roe'); add(b, 'LF roe'); end
for k in lsrc:gmatch("%[%d+%] = %{ '([%w_]+)'") do add(k, 'LF.MSG'); end
for k in lsrc:gmatch("%{ '[^']+', '([%w_]+)' %}") do add(k, 'LF word tables'); end
for k in lsrc:gmatch("%{ '[^']+', '([%w_]+)', '[^']+' %}") do add(k, 'LF.CUR_WORDS'); end
for _, t in ipairs({ { 'merit point', 'merit' }, { 'job point', 'jp' } }) do add(t[2], 'LF notes'); end
local srcs = { 'xi_ui_float.lua', 'xi_ui_toast.lua', 'xi_ui_moments.lua', 'xi_ui_itempick.lua', 'xi_ui_menu.lua', 'xi_pg_travel.lua', 'xi_ui_log.lua' };
local all = {};
for _, n in ipairs(srcs) do all[n] = read(LIBS .. n); end
all['fullui.lua'] = read(STAGE .. '/addons/fullui/fullui.lua');
for n, s in pairs(all) do
    for k in s:gmatch("Toast%.push,? ?%(?%{ kind = '([%w_]+)'") do add(k, n .. ' Toast.push'); end
    for k in s:gmatch("LootFloat%.push%(%{ kind = '([%w_]+)'") do add(k, n .. ' LootFloat.push'); end
end
for k in all['xi_ui_toast.lua']:gmatch("t%.kind == '([%w_]+)'") do add(k, 'Toast kinds'); end
for k in (all['xi_ui_toast.lua']:match('local TTL = (%b{})') or ''):gmatch("([%w_]+) = %d+") do add(k, 'Toast.TTL'); end
for k in all['xi_ui_moments.lua']:gmatch("push%('([%w_]+)'") do add(k, 'moments'); end
-- the combat parts (xi_ui_float's F.combat_parts, xi_ui_log's own: exp, drop)
local cp = all['xi_ui_float.lua']:match('function F%.combat_parts.-\nend');
ok(cp ~= nil, 'F.combat_parts found');
for k in (cp or ''):gmatch("'([%w_]+)'") do
    if (({ hit = 1, hurt = 1, miss = 1, kill = 1, heal = 1, chain = 1, other = 1 })[k]) then add(k, 'combat parts'); end
end
for k in all['xi_ui_log.lua']:gmatch("kind = '([%w_]+)', unit") do add(k, 'log parts'); end
for k in all['xi_ui_log.lua']:gmatch("kind = '(drop)'") do add(k, 'log parts'); end
for k in pairs(require('xi_ui_expbar').UNIT) do add(k, 'expbar modes'); end
local n = 0;
for _ in pairs(kinds) do n = n + 1; end
ok(n >= 30, 'the scan found the emit sites (' .. n .. ' kinds)');
for _, must in ipairs({ 'obtain', 'pool', 'won', 'lost', 'key', 'gil', 'exp', 'limit', 'cp', 'ep', 'level', 'level_down',
    'merit', 'jp', 'skill', 'sparks', 'accolades', 'conquest', 'imperial', 'allied', 'currency', 'lot', 'pass', 'quest',
    'quest_done', 'mission', 'roe', 'roe_done', 'ko', 'tell', 'invite', 'treasure', 'info', 'defeat', 'zone', 'hit', 'hurt',
    'miss', 'kill', 'heal', 'chain', 'drop' }) do
    ok(kinds[must] ~= nil, 'the scan sees the kind ' .. must);
end
-- the kinds allowed the generic icon: a notice, a zone title (its own ornament), a line we cannot name
local GENERIC = { info = true, other = true, zone = true, engage = true };
for k, where in pairs(kinds) do
    local c = Fi.cat(k);
    local _, r, fell = Fi.icon(c);
    ok(r ~= nil and not fell, k .. ' (' .. where .. '): its category ' .. c .. ' has a picture');
    if (not GENERIC[k]) then ok(c ~= Fi.FALLBACK, k .. ' (' .. where .. '): a category of its own, not the generic icon'); end
end

-- 3. the game's lines
local me = 'Rinna';
local function one(line, kind, name)
    LF.clear();
    local r = LF.text(line, me);
    local e = LF.queue[1];
    ok(r and e ~= nil and e.kind == kind and (name == nil or e.name == name),
        ('%q -> %s%s (got %s %s)'):format(line, kind, name and (' ' .. name) or '', e and e.kind or 'nothing', e and tostring(e.name) or ''));
end
one('Rinna attains level 76!', 'level', 'Level 76!');
one('Rinna falls to level 74.', 'level_down', 'Level 74');
one('Rinna earns a merit point! (Total: 3)', 'merit', '+1 merit point (3)');
one('Rinna earns a job point! (Total: 12)', 'jp', '+1 job point (12)');
one("Rinna's sword skill rises 0.1 points.", 'skill', 'Sword skill +0.1');
one("Rinna's great axe skill reaches level 212.", 'skill', 'Great axe skill 212');
one('Rinna obtains 1,000 sparks of eminence.', 'sparks');
one('Rinna receives 150 unity accolades.', 'accolades');
one('Rinna obtains 300 conquest points.', 'conquest');
one('Rinna obtains 50 allied notes.', 'allied');
one('Rinna obtains 12 imperial standing.', 'imperial');
one('Rinna obtains 40 bayld.', 'currency');
one('Records of Eminence: Vanquish Multiple Enemies I. Progress: 3/10.', 'roe', 'Vanquish Multiple Enemies I 3/10');
one('Records of Eminence objective "Vanquish Multiple Enemies I" complete!', 'roe_done');
one("Rinna's lot for Beehive Chip: 523 points.", 'lot', 'Beehive Chip 523');
one('Rinna passes on the Beehive Chip.', 'pass', 'Beehive Chip');
one('Quest accepted: The Rumor.', 'quest', 'The Rumor');
one('Quest completed: The Rumor.', 'quest_done', 'The Rumor');
one('Mission complete: The Zilart Mission.', 'mission');
one('Obtained key item: Airship pass.', 'key');
one('Rinna obtains 1,500 gil.', 'gil');
local function none(line) LF.clear(); LF.text(line, me); ok(#LF.queue == 0, ('%q: someone else\'s, no float'):format(line)); end
none('Kolo attains level 76!');
none('Kolo earns a merit point! (Total: 3)');
none("Kolo's sword skill rises 0.1 points.");
none("Kolo's lot for Beehive Chip: 523 points.");
none('Kolo obtains 1,000 sparks of eminence.');
LF.clear();
local function cls(line, cat) local c = Fi.classify(line); ok(c == cat, ('classify %q -> %s (got %s)'):format(line, cat, tostring(c))); end
cls('Rinna gains the effect of Protect.', 'status_on');
cls("Rinna's Protect effect wears off.", 'status_off');
cls('Skillchain: Fragmentation. The Scarab Beetle takes 820 points of damage.', 'skillchain');
cls('Magic Burst! The Scarab Beetle takes 1,200 points of damage.', 'burst');
cls('Rinna scores a critical hit! The Scarab Beetle takes 300 points of damage.', 'crit');
cls('Rinna misses the Scarab Beetle.', 'miss');
cls('The Scarab Beetle parries Rinna\'s attack.', 'guard');
cls('Rinna uses Savage Blade. The Scarab Beetle takes 2,400 points of damage.', 'ws');
cls('Rinna casts Fire IV. The Scarab Beetle takes 900 points of damage.', 'magic');
cls('Rinna casts Cure IV. Kolo recovers 600 HP.', 'heal');
cls('Rinna hits the Scarab Beetle for 120 points of damage.', 'hit');
cls('Rinna defeats the Scarab Beetle.', 'defeat');
cls('Kolo joins the party.', 'party_join');
cls('Kolo has left the party.', 'party_leave');
cls('Rinna was defeated by the Scarab Beetle.', 'ko');
ok(Fi.classify('Rinna falls to the ground.', 'Rinna') == 'ko' and Fi.classify('Rinna was defeated by Fafnir.', 'Rinna') == 'ko', 'classify with your name: your KO');
cls('Rinna earns a merit point! (Total: 3)', 'merit');
cls('Rinna gains 640 experience points.', 'exp');
local st = select(2, Fi.classify('Rinna gains the effect of Protect.'));
ok(st == 'Protect' and Fi.status_id(st) ~= nil, 'a status line\'s name -> its id (the game\'s own icon)');

-- 3b. (fi2) the beats by the game's ids first, the text the fallback, the gaps to fullui.log
do
    local logs = {};
    local log0 = LF.log;
    LF.log = function (l) logs[#logs + 1] = l; end
    LF.reset_log(); LF.LOG_GAP = 0;
    local ME = 0x10001;
    local function le(v, k) local t = {}; for i = 1, k do t[i] = string.char(v % 256); v = math.floor(v / 256); end return table.concat(t); end
    local function m29(actor, target, p1, p2, msg) return ('\0'):rep(4) .. le(actor, 4) .. le(target, 4) .. le(p1, 4) .. le(p2, 4) .. le(0, 4) .. le(msg, 2) .. '\0\0'; end
    local function got(kind, name) local e = LF.queue[#LF.queue]; return e and e.kind == kind and (name == nil or e.name == name); end
    LF.clear();
    ok(LF.packet29(m29(ME, ME, 76, 0, 9), ME) and got('level', 'Level 76!'), '0x029 message 9 for you: Level 76!');
    LF.text('Rinna attains level 76!', me, 121);
    ok(#LF.queue == 1, '... its line after it: no second float');
    LF.clear();
    ok(LF.packet29(m29(ME, ME, 74, 0, 11), ME) and got('level_down', 'Level 74'), '0x029 message 11: Level 74');
    LF.clear();
    ok(LF.packet29(m29(ME, ME, 3, 2, 38), ME) and got('skill', 'Sword skill +0.2'), '0x029 message 38 (skill 3, 2): Sword skill +0.2');
    LF.text("Rinna's sword skill rises 0.2 points.", me, 129);
    ok(#LF.queue == 1, '... its line after it: no second float');
    LF.clear();
    ok(LF.packet29(m29(ME, ME, 12, 212, 53), ME) and got('skill', 'Staff skill 212'), '0x029 message 53: Staff skill 212');
    LF.clear();
    ok(LF.packet29(m29(0x01000123, ME, 0, 0, 6), ME) and got('ko'), '0x029 message 6, you the target: You were KO\'d');
    LF.clear();
    ok(not LF.packet29(m29(ME, 0x01000123, 0, 0, 6), ME) and #LF.queue == 0, '0x029 message 6, you defeating a monster: no KO');
    ok(not LF.packet29(m29(0x10002, 0x10002, 76, 0, 9), ME) and #LF.queue == 0, '0x029 for a party member: nothing');
    LF.text('Rinna was defeated by the Scarab Beetle.', me, 36);
    ok(got('ko'), 'the KO line alone (no packet): the text fallback floats it');
    LF.clear();
    local n0 = #logs;
    LF.packet29(m29(ME, ME, 5, 0, 999), ME);
    LF.packet29(m29(ME, ME, 6, 0, 999), ME);
    ok(#logs == n0 + 1 and logs[#logs]:find('0x029 message 999', 1, true), 'an unknown id about you: fullui.log once (' .. tostring(logs[#logs]) .. ')');
    n0 = #logs;
    LF.packet29(m29(ME, ME, 33, 0, 204), ME);
    ok(#logs == n0, 'a status worn-off id (the stacks\' own): not logged as a gap');
    n0 = #logs;
    LF.text('Rinna does a strange thing 12 times.', me, 121);
    LF.text('Rinna does a strange thing 40 times.', me, 121);
    LF.text('Kolo waves.', me, 121);
    ok(#logs == n0 + 1 and logs[#logs]:find('<me> does a strange thing # times', 1, true), 'an unmatched beat-like line: logged once by its shape, your name and the digits out');
    -- rate-limited: one a second, LF.LOG_MAX in all
    LF.reset_log(); LF.LOG_GAP = 1;
    n0 = #logs;
    LF.packet29(m29(ME, ME, 1, 0, 900), ME); LF.packet29(m29(ME, ME, 1, 0, 901), ME);
    ok(#logs == n0 + 1, 'two new ids in the same second: one line (rate-limited)');
    LF.reset_log(); LF.LOG_GAP = 0; LF.LOG_MAX = 3; n0 = #logs;
    for i = 1, 6 do LF.packet29(m29(ME, ME, 1, 0, 910 + i), ME); end
    ok(#logs == n0 + 3, 'at most LF.LOG_MAX lines a session');
    LF.LOG_MAX, LF.LOG_GAP = 60, 1;
    ok(LF.log ~= nil and not read(LIBS .. 'xi_ui_lootfloat.lua'):find('%f[%w_]print%s*%('), 'the gaps go to fullui.log (xi.log), never print');
    -- 0x0D3: your lot / pass on pool slot 0 (the mock's item 786)
    LF.clear(); LF.reset_log(); LF.LOG_GAP = 0;
    local function d3(lotter, lot, idx, drop) return ('\0'):rep(4) .. le(0, 4) .. le(lotter, 4) .. le(0, 2) .. le(0, 2) .. le(0, 2) .. le(lot, 2) .. string.char(idx, drop) .. ('\0'):rep(32); end
    ok(LF.lot_packet(d3(ME, 523, 0, 0), ME) and LF.queue[1] and LF.queue[1].kind == 'lot' and LF.queue[1].id == 786 and LF.queue[1].name:find(' 523$'), '0x0D3 your lot 523: a lot float with the item\'s icon');
    LF.text("Rinna's lot for " .. tostring(LF.queue[1] and LF.queue[1].name or ''):gsub(' 523$', '') .. ': 523 points.', me, 121);
    ok(#LF.queue == 1, '... its line after it: no second float');
    LF.clear();
    ok(LF.lot_packet(d3(ME, 65535, 0, 0), ME) and LF.queue[1] and LF.queue[1].kind == 'pass', '0x0D3 lot 65535: a pass');
    LF.clear();
    ok(not LF.lot_packet(d3(0x10002, 400, 0, 0), ME) and #LF.queue == 0, '0x0D3 someone else\'s lot: nothing');
    ok(not LF.lot_packet(d3(ME, 400, 0, 1), ME), '0x0D3 the item leaving the pool: not a lot');
    -- 0x056: a quest bit newly set / completed, a mission changed (a stand-in of xi_pg_progress_data)
    LF.clear(); LF.qsnap, LF.msnap = {}, nil;
    local ms = { { key = 'zilart', raw = 1, ndone = 0, name = 'The New Frontier', state = 'current', named = true, label = 'Zilart' } };
    local D = { AREAS = { { key = 'sandoria', cur = 0x50, done = 0x90 } }, ports = {},
        quest_name = function (a, q) return 'Quest #' .. q; end, missions = function () return ms; end };
    local z = ('\0'):rep(32);
    D.ports[0x50], D.ports[0x90] = z, z;
    LF.progress_packet(0x056, D);
    ok(#LF.queue == 0, '0x056 the first copy (a zone-in): no float');
    D.ports[0x50] = string.char(4) .. z:sub(2);
    LF.progress_packet(0x056, D);
    ok(got('quest', 'Quest #2'), '0x056 a current bit newly set: quest accepted (its name)');
    LF.text('Quest accepted: Quest #2.', me, 121);
    ok(#LF.queue == 1, '... a line about it after: no second float');
    D.ports[0x50], D.ports[0x90] = z, string.char(4) .. z:sub(2);
    LF.progress_packet(0x056, D);
    ok(got('quest_done', 'Quest #2'), '0x056 a completed bit newly set: quest complete');
    ms = { { key = 'zilart', raw = 2, ndone = 1, last = 'The New Frontier', name = 'The Temple of Uggalepih', state = 'current', named = true } };
    LF.progress_packet(0x056, D);
    ok(got('mission', 'The New Frontier complete'), '0x056 a storyline\'s completed count up: mission complete');
    LF.clear(); LF.qsnap, LF.msnap = {}, nil; LF.reset_log(); LF.LOG_GAP = 1;
    LF.log = log0;
end

-- 4. the real layer: each float draws its icon
local drawn = {};
local draw0 = Fi.draw;
Fi.draw = function (dl, cat, x, y, s, o)
    local r = draw0(dl, cat, x, y, s, o);
    drawn[#drawn + 1] = { cat = cat, ok = r, s = s, id = o and o.id };
    return r;
end
local function has(cat) for _, d in ipairs(drawn) do if (d.cat == cat and d.ok) then return d; end end return nil; end
local O = { name = 'floaticons', drawer_model = true };
local function frames(scr, k) for _ = 1, k or 1 do frame_float(scr, O); end end
for _, theme in ipairs({ 'dark', 'ffxi', 'light' }) do
    Fl.cfg.theme = theme; if (Fl.Theme) then Fl.Theme.apply(theme); end
    for _, sn in ipairs({ 'cover', 'inner', 'cover_land', 'inner_land' }) do
        local scr = SCREENS[sn];
        local tag = theme .. '/' .. sn;
        Fl.bubbles = {}; Fl.pins = {}; Fl.pop = nil; Fl.cfg.drawer_open = false; Fl.cfg.float_icons = true;
        MOCK.target_index, MOCK.my_status = 0, 0;
        LF.clear(); Toast.queue = {}; Mo.clear();
        frames(scr, 2);
        drawn = {};
        LF.push({ kind = 'gil', name = 'Gil', count = 1500 });
        LF.push({ kind = 'exp', name = 'exp', count = 640, chain = 2 });
        LF.push({ kind = 'obtain', name = 'Beehive Chip', id = 912 });
        LF.push({ kind = 'level', name = 'Level 76!' });
        LF.push({ kind = 'sparks', name = 'sparks', unit = 'sparks', count = 1000 });
        frames(scr, 2);
        ok(has('gil') and has('exp') and has('level_up') and has('sparks'), tag .. ': the loot rows draw their icons');
        local it = has('item');
        ok(it and it.id == 912, tag .. ': an item row asks for the game\'s own icon (id 912)');
        ok(it and it.s >= 18 and it.s <= 22, tag .. ': the icon sized to the text (' .. tostring(it and it.s) .. ')');
        drawn = {};
        Toast.push({ kind = 'tell', who = 'Kolo', text = 'hi' });
        frames(scr, 2);
        ok(has('tell'), tag .. ': the tell banner draws its icon');
        Toast.queue = {};
        drawn = {};
        Mo.hold('defeat', { name = 'Scarab Beetle' });
        frames(scr, 1);
        ok(has('defeat'), tag .. ': the defeat capsule draws its icon');
        Mo.clear();
        -- off: no painted icon at all, the floats still drawn
        drawn = {};
        Fl.cfg.float_icons = false;
        LF.push({ kind = 'gil', name = 'Gil', count = 7 });
        Toast.push({ kind = 'tell', who = 'Kolo', text = 'hi' });
        Mo.hold('defeat', { name = 'Scarab Beetle' });
        frames(scr, 2);
        local any = false; for _, d in ipairs(drawn) do if (d.ok) then any = true; end end
        ok(not any, tag .. ': Floating text icons off -> none drawn');
        ok(#LF.rects > 0, tag .. ': ... and the loot rows still drawn (text)');
        Fl.cfg.float_icons = true;
        LF.clear(); Toast.queue = {}; Mo.clear();
    end
end
Fl.cfg.theme = 'dark'; if (Fl.Theme) then Fl.Theme.apply('dark'); end
-- the EXP numbers: its mode's icon
do
    drawn = {};
    Fl.exp_mock = { mode = 'limit', cur = 4200, need = 10000, lvl = 99, job = 'WAR', jobid = 1, merits = 3, merit_max = 30 };
    Fl.exp_pop_until = 1e12;
    frames(SCREENS.inner, 2);
    ok(has('limit') ~= nil, 'the EXP bar\'s numbers: the limit icon');
    Fl.exp_mock, Fl.exp_pop_until = nil, nil;
end
-- the Customize row
local row = P.BY.float_icons;
ok(row ~= nil and row.group == 'Look and feel', 'Customize has "Floating text icons"');
if (row) then
    local c = { float_icons = true };
    ok(row.get(c) == true, 'on by default');
    row.set(c, false); ok(c.float_icons == false and Fi.on() == true, 'off sets float_icons = false');
    ok(row.get({}) == true, 'a file without it: on');
end
ok(read(LIBS .. 'xi_ui_float.lua'):find('float_icons = true', 1, true) ~= nil, 'the default is in xi_ui_float\'s cfg');
Fi.draw = draw0;
io.stdout:write(('check_floaticons: %d checks, %d failed\n'):format(checks, bad));
os.exit(bad == 0 and 0 or 1);
]==];
arg = { [0] = HERE .. '/run.lua', STAGE, (os.getenv('TMPDIR') or '/tmp') .. '/fullui_floaticons' };
local chunk = assert(loadstring(src:sub(1, cut) .. body, '=run.lua+check_floaticons'));
chunk();
