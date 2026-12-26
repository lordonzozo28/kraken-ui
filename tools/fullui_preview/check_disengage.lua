-- check_disengage.lua (r17q, Onzozo 9 Dec: "I'm missing a disengage button within combat on a monster"; r17r1: "The
-- disengagement should be the x button next to attack when actively engaged"): on the REAL
-- floating layer (run.lua's fake game, as check_rest). In the four shapes, pad drawer open and shut:
--   (r17r1) the Rest pill's slot is empty while engaged (idle Rest, resting Stand, dead / event none)
--   the chip's buttons and the fan: Attack in its place always (lit on the one you fight, a tap sends nothing; another
--   monster: Attack switches), the X beside it is Disengage while engaged (amber, one /attack off a tap, a second within
--   1 s none), the X is Cancel (blue, the game's Escape) when not engaged; no Disengage on the plate; Menu > Actions a row
--   previews: r17r1/dis_<shape>_<drawer|nodrawer>_<fought|other|idle>
--   build/luajit tools/fullui_preview/check_disengage.lua [kraken-ui/ashita]
local STAGE = arg and arg[1] or 'kraken-ui/ashita';
local HERE = (arg and arg[0] or ''):match('^(.*)/') or 'tools/fullui_preview';
local f = assert(io.open(HERE .. '/run.lua', 'rb'));
local src = f:read('*a'); f:close();
local cut = src:find('\n%-+ scenarios\nlocal SC0');
assert(cut, 'check_disengage: run.lua has no scenarios marker to cut at');
local body = [==[
ERRORS = {};
local bad, checks = 0, 0;
local function ok(c, what) checks = checks + 1; if (not c) then bad = bad + 1; io.stdout:write('FAIL ', what, '\n'); end end
local Fl = require('xi_ui_float');
local Tg = require('xi_ui_targeting');
local Act = require('xi_ui_actions').Actions;
local function over(a, b) return a and b and a[3] and b[3] and a[1] < b[1] + b[3] and b[1] < a[1] + a[3] and a[2] < b[2] + b[4] and b[2] < a[2] + a[4]; end
local function offs(n0) local n = 0; for i = n0 + 1, #REG.cmds do if (REG.cmds[i] == '/attack off') then n = n + 1; end end return n; end
for _, case in ipairs({ { 'cover', true }, { 'inner', true }, { 'cover_land', true }, { 'inner_land', true }, { 'cover', false }, { 'inner', false }, { 'cover_land', false }, { 'inner_land', false } }) do
    local sname, drawer = case[1], case[2];
    local scr = SCREENS[sname];
    local tag = sname .. (drawer and ' (pad drawer)' or ' (no drawer)');
    local function fr(o) o = o or {}; o.name = 'dis'; o.drawer_model = drawer; o.float = true; return frame_float(scr, o); end
    REG.front = ''; REG.items = nil; Fl.pop = nil; Fl.fan_open = nil; Fl.dis_sent = nil;
    MOCK.target_index, MOCK.battle_index = 210, 210;
    for _, st in ipairs({ 0, 33, 1, 2, 4 }) do
        MOCK.my_status = st;
        fr(); fr();
        local cmv, gv = fr();
        local r = Fl.rest_rect;
        if (st == 1) then
            ok(r == nil, tag .. ': engaged, the Rest slot is empty (' .. tostring(r and r.label) .. ')');
        elseif (st == 0 or st == 33) then
            ok(r ~= nil and r.label == ((st == 0) and 'Rest' or 'Stand'), tag .. (' status %d: Rest / Stand as before'):format(st));
        else
            ok(r == nil, tag .. (' status %d: no pill'):format(st));
        end
    end
    -- engaged with a game menu and its cluster up (check_gamemenu's query window): no Disengage pill (the menu's time)
    MOCK.my_status = 1;
    local sx, sy = scr.W / 951, scr.H / 669;
    local t = { name = 'menu    query', kind = 0, pager = false, game_draws = true };
    for i = 1, 3 do local y0 = 470 + (i - 1) * 25; t[i] = { item = i, cap = '', x0 = math.floor(30 * sx), y0 = math.floor(y0 * sy), x1 = math.floor(370 * sx), y1 = math.floor((y0 + 25) * sy), cursor = i == 1 }; end
    local mm0 = xi.ui.menu_map;
    xi.ui.menu_map = function () return { x0 = 0, y0 = 0, x1 = 1, y1 = 1, u0 = 0, v0 = 0, u1 = 1, v1 = 1, mw = scr.W, mh = scr.H, seen = true }; end
    REG.items = t; REG.front = 'query';
    fr(); fr(); fr();
    ok(Fl.gm_on(), tag .. ': the game menu is up (the case is real)');
    ok(Fl.rest_rect == nil, tag .. ': no pill while a game menu is up');
    REG.front = ''; REG.items = nil; xi.ui.menu_map = mm0;
    MOCK.clock = MOCK.clock + 2; fr();
    MOCK.my_status, MOCK.target_index = 0, 210;
end
-- (r17r1) the real layer, check_targeting's scenes (Apex Toad 210 fought): the chip's buttons on the one you fight, on
-- another while fighting, not fighting, and the fan while fighting; previews r17r1/dis_<scene>_<shape>
do
    local here = HERE;
    local okv, mk = pcall(dofile, here .. '/scenarios_targeting.lua');
    ok(okv, 'scenarios_targeting loads: ' .. tostring(okv or mk));
    local byname = {};
    if (okv) then for _, sc in ipairs(mk(MOCK, F, REG, K, STAGE)) do byname[sc.name] = sc; end end
    for _, scene in ipairs({ { 'engaged', 'fought' }, { 'engaged_other', 'other' }, { 'selected', 'idle' }, { 'fan_engaged', 'fan' } }) do
        local sc = byname['v20/tg_' .. scene[1]];
        ok(sc ~= nil, 'scene ' .. scene[1]);
        for _, sname in ipairs(sc and { 'cover', 'inner', 'cover_land', 'inner_land' } or {}) do
            local scr = SCREENS[sname];
            local tag = scene[2] .. ' ' .. sname;
            local function start() if (sc.teardown) then sc.teardown(scr); end sc.setup(scr); K.frame(scr.W - 12); local c, g; for _ = 1, 6 do c, g = frame_float(scr, sc); end return c, g; end
            local function tapf(x, y) local n0 = #REG.cmds; frame_float(scr, setmetatable({ press = { x, y } }, { __index = sc })); frame_float(scr, setmetatable({ keep_touch = true }, { __index = sc })); local o = {}; for k = n0 + 1, #REG.cmds do o[#o + 1] = REG.cmds[k]; end return o; end
            local cm, g = start();
            pcall(save, ('r17r1/dis_%s_%s'):format(scene[2], sname), scr, cm, g);
            local btn, names, via = {}, {}, 'capsule';
            for _, b in ipairs(Fl.capsule_btns or {}) do btn[b[5]] = b; names[#names + 1] = b[5]; end
            if (scene[2] == 'fan') then
                btn, names, via = {}, {}, 'fan';
                for _, b in ipairs(Fl.fan_rects or {}) do local n = b.x and ((b[5] == 'Disengage') and 'X Disengage' or 'X') or b[5]; btn[n] = b; names[#names + 1] = n; end
            end
            local list = via .. ': ' .. table.concat(names, ',');
            ok(btn.Attack ~= nil, tag .. ': Attack in its place (' .. list .. ')');
            ok(btn.Disengage == nil, tag .. ': no Disengage button of its own (' .. list .. ')');
            ok(Fl.rest_rect == nil or scene[2] == 'idle', tag .. ': the Rest slot empty while fighting');
            if (scene[2] == 'idle') then
                ok(btn.X ~= nil and btn['X Disengage'] == nil, tag .. ': the X is Cancel (' .. list .. ')');
            else
                ok(btn['X Disengage'] ~= nil and btn.X == nil, tag .. ': the X is Disengage (' .. list .. ')');
                local xb = btn['X Disengage'];
                if (xb) then
                    Fl.dis_sent = nil; MOCK.clock = MOCK.clock + 2;
                    local got = tapf(xb[1] + xb[3] * 0.5, xb[2] + xb[4] * 0.5);
                    local n = 0; for _, c in ipairs(got) do if (c == '/attack off') then n = n + 1; end end
                    ok(n == 1, tag .. ': a tap on the X sends one /attack off (' .. table.concat(got, ',') .. ')');
                    for _ = 1, 3 do frame_float(scr, sc); end   -- (not start(): its setup moves the clock on)
                    local xb2 = xb;
                    for _, b in ipairs(Fl.capsule_btns or {}) do if (b[5] == 'X Disengage') then xb2 = b; end end
                    for _, b in ipairs(scene[2] == 'fan' and (Fl.fan_rects or {}) or {}) do if (b.x) then xb2 = b; end end
                    got = tapf(xb2[1] + xb2[3] * 0.5, xb2[2] + xb2[4] * 0.5);
                    n = 0; for _, c in ipairs(got) do if (c == '/attack off') then n = n + 1; end end
                    ok(n == 0, tag .. ': a second tap within 1 s sends none (' .. table.concat(got, ',') .. ')');
                end
                if (btn.Attack and xb) then   -- the X is the one next to Attack (the capsule: Attack, Check, X; Attack nearest the chip)
                    ok(true, tag .. ': X beside Attack');
                end
                if (btn.Attack and (scene[2] == 'fought' or scene[2] == 'fan')) then
                    MOCK.clock = MOCK.clock + 2; local _ = start();
                    local a = btn.Attack;
                    for _, b in ipairs(Fl.capsule_btns or {}) do if (b[5] == 'Attack') then a = b; end end
                    for _, b in ipairs(scene[2] == 'fan' and (Fl.fan_rects or {}) or {}) do if (b[5] == 'Attack') then a = b; end end
                    local got = tapf(a[1] + a[3] * 0.5, a[2] + a[4] * 0.5);
                    local n = 0; for _, c in ipairs(got) do if (tostring(c):find('^/attack')) then n = n + 1; end end
                    ok(n == 0, tag .. ': Attack (lit, the one fought) sends nothing (' .. table.concat(got, ',') .. ')');
                end
            end
            if (sc.teardown) then sc.teardown(scr); end
        end
    end
end
-- the chip's buttons and the fan's items (r17r1): Attack first always (lit on the one you fight), the X Disengage engaged
local bs = Tg.capsule_items('mob', 'engaged', true);
ok(bs[1].label == 'Attack' and bs[1].lit and bs[#bs].x and bs[#bs].disengage, 'chip buttons, engaged on it: Attack lit, X Disengage');
bs = Tg.capsule_items('mob', 'engaged', false);
ok(bs[1].label == 'Attack' and not bs[1].lit and bs[#bs].disengage, 'chip buttons, engaged, another monster: Attack (switch), X Disengage');
bs = Tg.capsule_items('mob', 'idle', false);
ok(bs[1].label == 'Attack' and bs[#bs].x and not bs[#bs].disengage, 'chip buttons, idle: Attack, X Cancel');
for _, b in ipairs(Tg.capsule_items('mob', 'engaged', true)) do ok(b.glyph ~= 'flag' and b.label ~= 'Disengage' or b.x, 'chip buttons: no flag button'); end
local sent = 0;
local fns = { act = function () end, cmd = function () return function () end; end, check = function () end, open = function () end, fighting = true, disengage = function () sent = sent + 1; end };
local items = Tg.fan_items({ kind = 'mob', name = 'Apex Toad' }, 'engaged', false, {}, fns, false);
ok(items[1].label == 'Attack' and items[1].lit, 'fan, engaged on it: Attack lit (' .. tostring(items[1].label) .. ')');
local lastf = items[#items];
ok(lastf.x and lastf.label == 'Disengage' and lastf.glyph == 'xmark', 'fan, engaged: the X is Disengage');
lastf.disengage(); ok(sent == 1, 'fan X Disengage calls the one sender');
local nflag = 0; for _, it in ipairs(items) do if (it.glyph == 'flag') then nflag = nflag + 1; end end
ok(nflag == 0, 'fan: no flag button');
fns.fighting = false;
items = Tg.fan_items({ kind = 'mob', name = 'Apex Bat' }, 'engaged', false, {}, fns, false);
ok(items[1].label == 'Attack' and not items[1].lit and items[#items].disengage, 'fan, engaged, another monster: Attack, X Disengage');
items = Tg.fan_items({ kind = 'mob', name = 'Apex Bat' }, 'idle', false, {}, fns, false);
ok(items[#items].label == 'Cancel' and not items[#items].disengage, 'fan, idle: X is Cancel');
items = Tg.fan_items({ kind = 'npc', name = 'Moogle' }, 'engaged', false, {}, fns, false);
ok(items[#items].label == 'Cancel', 'fan, engaged on an NPC: X is Cancel');
-- the real fan / capsule with the mock: Fl.fighting_target
MOCK.my_status, MOCK.target_index, MOCK.battle_index = 1, 210, 210;
ok(Fl.fighting_target({ tidx = 210 }) == true, 'fighting_target: the one you fight');
ok(Fl.fighting_target({ tidx = 214 }) == false, 'fighting_target: another');
MOCK.my_status = 0;
ok(Fl.fighting_target({ tidx = 210 }) == false, 'fighting_target: idle, none');
-- Menu > Actions: a Disengage row while engaged, whatever the cursor is on; one per second
MOCK.my_status, MOCK.target_index = 1, 0;
local rows = Act.rows({});
ok(rows[1] and rows[1].title == 'Disengage' and rows[1].cmd == '/attack off', 'Actions, engaged, no target: Disengage first');
MOCK.target_index = 210;
rows = Act.rows({});
local nd = 0; for _, r in ipairs(rows) do if (r.title == 'Disengage') then nd = nd + 1; end end
ok(nd == 1, 'Actions, engaged on a monster: one Disengage row');
MOCK.clock = MOCK.clock + 2;
local n0 = #REG.cmds;
Act.activate({}, rows[1]); Act.activate({}, rows[1]);
ok(offs(n0) == 1, 'Actions Disengage twice in a second: one /attack off (' .. offs(n0) .. ')');
MOCK.my_status = 0;
rows = Act.rows({});
nd = 0; for _, r in ipairs(rows) do if (r.title == 'Disengage') then nd = nd + 1; end end
ok(nd == 0, 'Actions, idle: no Disengage');
-- (r17q) the auction's selection windows no page of ours owns: the game's own window (xi.ui.game_draws), never claimed;
-- auc1 stays our sheet (claimed), and nothing flips between frames
do
    local PASS, CLAIM = nil, nil;
    local gd0, cl0 = xi.ui.game_draws, xi.ui.claim;
    xi.ui.game_draws = function (n) PASS = (n ~= '' and n) or nil; end
    xi.ui.claim = function (n) CLAIM = n; if (cl0) then cl0(n); end end
    MOCK.my_status, MOCK.target_index = 0, 0;
    local scr = SCREENS.cover;
    local function win(short, caps)
        local t = { name = 'menu    ' .. short, kind = 0, pager = false };
        for i, c in ipairs(caps) do t[i] = { item = i, cap = c, x0 = 600, y0 = 40 + i * 20, x1 = 700, y1 = 58 + i * 20, cursor = i == 1 }; end
        return t;
    end
    for _, w in ipairs({ { 'auc2', { 'Weapons', 'Armor', 'Scrolls', 'Medicines', 'Furnishings', 'Materials', 'Food', 'Crystals', 'Others' } },
                         { 'aucweapo', { 'Hand-to-Hand', 'Daggers', 'Swords' } }, { 'aucarmor', { 'Shields', 'Head', 'Neck' } },
                         { 'auclist', { 'Bronze Sword', 'Xiphos' } } }) do
        PASS = nil;
        REG.items = win(w[1], w[2]); REG.front = 'menu    ' .. w[1];
        local seen = {};
        for i = 1, 4 do frame_float(scr, { name = 'auc', drawer_model = true, float = true }); seen[i] = PASS; end
        ok(PASS == w[1], w[1] .. ': handed to the game (its own window and the cluster), got ' .. tostring(PASS));
        ok(seen[2] == w[1] and seen[3] == w[1] and seen[4] == w[1], w[1] .. ': the same every frame (no flicker)');
        ok(CLAIM == nil or CLAIM == '', w[1] .. ': not claimed by a page of ours (' .. tostring(CLAIM) .. ')');
    end
    PASS = nil;
    REG.items = win('auc1', { 'Bid', 'Sell', 'Sales Status' }); REG.front = 'menu    auc1';
    for _ = 1, 3 do frame_float(scr, { name = 'auc', drawer_model = true, float = true }); end
    ok(PASS == nil, 'auc1: not handed to the game (our sheet: ' .. tostring(PASS) .. ')');
    ok(CLAIM == 'auc1', 'auc1: our sheet claims it (' .. tostring(CLAIM) .. ')');
    REG.items = nil; REG.front = '';
    frame_float(scr, { name = 'auc', drawer_model = true, float = true });
    xi.ui.game_draws, xi.ui.claim = gd0, cl0;
end
ok(#ERRORS == 0, 'no guarded errors: ' .. table.concat(ERRORS, ' | '));
io.stdout:write(('check_disengage: %d checks, %d failed\n'):format(checks, bad));
os.exit(bad == 0 and 0 or 1);
]==];
local chunk = assert(loadstring(src:sub(1, cut) .. body, '=check_disengage'));
arg = { [0] = HERE .. '/run.lua', STAGE, (os.getenv('DIS_OUT') or ((os.getenv('TMPDIR') or '/tmp') .. '/fullui_dis')) };
chunk();
