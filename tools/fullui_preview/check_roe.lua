-- check_roe.lua (roe, Onzozo: "records of eminence is such a big thing ... I don't see that menu anywhere") - Records of
-- Eminence reached as a player reaches it, end to end on the REAL Full UI (run.lua's fake game, as check_corenpc):
--   the Menu has "Records of Eminence"; the Menu's search, Spotlight and the Progress page's Quests tab find it ("roe",
--     "eminence", "objectives");
--   a tap: the menu driver on for this one action, then the game's own menus - the pad's Main Menu, its second column,
--     "Quests" - each step held and checked; quest00 asked as the game's own, the cursor put (no Enter) on its
--     "Current n/30" row (row 3, never the quests' own "Current", row 1); the driver off again; nothing opened cold
--     (no menu_open), no packet;
--   the Quests window: the game's own with the docked cluster, nothing of ours on it, in 3 shapes; the cluster's Enter
--     opens RoE's list (a stand-in window: its real layout name is not known yet), Escape back to Quests, Escape closes;
--     the cluster gone;
--   no pad on the host (a controller, the Mac): nothing opened, the way by hand said; a failed step: Escape only on
--     windows the drive opened, the way by hand said.
--   (roe2) with the RoE packets read (roe_packets.lua stand-ins) the Menu, Spotlight and the Progress page open Full UI's
--     own page instead; Customize "the game's window" and a malformed 0x111 drive the game's window as above.
-- What a preview cannot prove: the game's real RoE window names (the phone's fullui.log "drive"/"learned" lines will),
-- and that the main menu's second column is one Right away (D.SEED's guess).
--   build/luajit -joff tools/fullui_preview/check_roe.lua [kraken-ui/ashita]
local STAGE = arg and arg[1] or 'kraken-ui/ashita';
local HERE = (arg and arg[0] or ''):match('^(.*)/') or 'tools/fullui_preview';
local f = assert(io.open(HERE .. '/run.lua', 'rb'));
local src = f:read('*a'); f:close();
local cut = src:find('\n%-+ scenarios\nlocal SC0');
assert(cut, 'check_roe: run.lua has no scenarios marker to cut at');
local body = [==[
local bad, checks = 0, 0;
local function ok(c, what) checks = checks + 1; if (not c) then bad = bad + 1; io.stdout:write('FAIL ', what, '\n'); end end
local Fl = require('xi_ui_float');
local GM = require('xi_ui_gamemenu');
local Menu = require('xi_ui_menu');
local Drive = require('xi_ui_drive');
local R = require('xi_ui_roe');
local Find = require('xi_ui_find');
local Pr = require('xi_pg_progress');
local LOG = {};
xi.log = function (s) LOG[#LOG + 1] = s; end
local function logged(pat) for _, l in ipairs(LOG) do if (l:find(pat)) then return true; end end return false; end
local ctx = F.ctx;
local O = { name = 'roe', drawer_model = true };
local function frames(scr, n) for _ = 1, n or 1 do MOCK.clock = MOCK.clock + 0.05; frame_float(scr, O); end end
local function tap(scr, x, y) frame_float(scr, { name = O.name, drawer_model = true, press = { x, y } }); frame_float(scr, { name = O.name, drawer_model = true, keep_touch = true }); end
local function over(a, b) return a and b and a[3] and b[3] and a[1] < b[1] + b[3] - 0.5 and b[1] < a[1] + a[3] - 0.5 and a[2] < b[2] + b[4] - 0.5 and b[2] < a[2] + a[4] - 0.5; end
local function cmds_since(n0, pre) local o = {}; for i = n0 + 1, #REG.cmds do if (pre == nil or tostring(REG.cmds[i]):sub(1, #pre) == pre) then o[#o + 1] = REG.cmds[i]; end end return o; end
local function entry() for _, e in ipairs(Menu.ENTRIES) do if (e.label == 'Records of Eminence') then return e; end end end

-------------------------------------------------------------------------------- finding it
local e = entry();
ok(e ~= nil and e.roe == true and e.menu == nil, 'the Menu has Records of Eminence (driven, no cold name)');
ok(e and e.sec == 'World', 'in the World section, beside Quests');
for _, q in ipairs({ 'roe', 'eminence', 'objectives', 'Records' }) do
    ok(R.matches(q), 'xi_ui_roe knows "' .. q .. '"');
    local inmenu = e and (e.label:lower():find(q:lower(), 1, true) or (e.also and e.also:find(q:lower(), 1, true)));
    ok(inmenu, 'the Menu\'s search finds it by "' .. q .. '"');
    local res = Find.results(ctx, q, 8);
    local top = nil; for i, r in ipairs(res) do if (r.k == 'roe') then top = i; break; end end
    ok(top ~= nil and top <= 3, ('Spotlight finds it by "%s" (place %s)'):format(q, tostring(top)));
end
ok(not R.matches('cure'), 'not by "cure"');
-- (roe2) the RoE page of ours (xi_pg_roe) is registered; the Menu reaches it only while its objectives are read (here:
-- no RoE packets, so the Menu still drives the game's window below; the routing with packets is checked at the end)
do
    local Mk = require('xi_pg_roe');
    ok(ctx.pages['Records of Eminence'] == Mk, 'the RoE page is registered as "Records of Eminence"');
    local RL = require('xi_ui_roelive');
    RL.reset();
    ok(RL.page_ok() == false, 'no RoE packets since login: the game\'s window');
end
Pr.tab = 2; Pr.sel = nil;
local spec = Pr.spec(ctx);
local has = false; for _, a in ipairs(spec.actions or {}) do if (a.key == 'roe') then has = true; end end
ok(has, 'the Progress page\'s Quests tab has Records of Eminence');
Pr.tab = 1;
spec = Pr.spec(ctx); has = false; for _, a in ipairs(spec.actions or {}) do if (a.key == 'roe') then has = true; end end
ok(not has, 'not on the Missions tab');
Pr.tab = 2;

-------------------------------------------------------------------------------- the way there
Drive.reset();
local path = Drive.plan('', 'quest00');
local steps = {}; for _, s in ipairs(path or {}) do steps[#steps + 1] = (s.pad and ('pad:' .. s.pad)) or (s.tap and ('tap:' .. s.tap)) or (s.key and ('key:' .. s.key)) or '?'; end
ok(table.concat(steps, ' ') == 'pad:menu key:right tap:Quests', 'the way to Quests: ' .. table.concat(steps, ' '));
local names_inc = io.open('generated/fullui_names.inc'):read('*a');
ok(names_inc:find('{ "socialme", 2, "Quests" }', 1, true), 'the main menu\'s second column has Quests (generated/fullui_names.inc)');
-- the phone's own quest00 rows (fullui.log 2026-12-09 09:14:14): the cursor goes to RoE's row, never the quests' "Current"
local PHONE = { { item = 1, text = 'Current' }, { item = 2, text = 'Completed' }, { item = 3, text = 'Current 19/30' }, { item = 4, text = 'Objective List' }, { item = 5, text = 'Vana\'Bout Plaudits: 0' } };
ok(Drive.row_match(PHONE, R.CURSOR) == 3, 'the cursor row is "Current 19/30" (row 3)');
ok(Drive.row_match({ PHONE[1], PHONE[2] }, R.CURSOR) == nil, 'no RoE row: no cursor move');

-------------------------------------------------------------------------------- the fake game's windows and keys
local MW, MH = 950, 668;
local WIN = {
    menuwind = { x0 = 384, y0 = 48, x1 = 496, y1 = 250, rows = { 'Status', 'Equipment', 'Magic', 'Items', 'Abilities', 'Party', 'Trade', 'Search', 'Linkshell', 'Synthesis', 'Region Info', 'Map' } },
    socialme = { x0 = 540, y0 = 48, x1 = 652, y1 = 250, rows = { 'Missions', 'Quests', 'Key Items', 'View House', 'Bazaar', 'Macros', 'Config', 'Help Desk', 'Communication' } },
    quest00 = { x0 = 16, y0 = 48, x1 = 382, y1 = 296, rows = { 'Current', 'Completed', 'Current 19/30', 'Objective List', 'Vana\'Bout Plaudits: 0' } },
    roelist = { x0 = 16, y0 = 48, x1 = 382, y1 = 296, rows = { '', '', '', '', '', '', '', '' } },   -- a stand-in: RoE's list (its real name not known yet)
};
local G = { stack = {}, cursor = 1, owned = {}, held = {}, pad = true, refuse = nil };
local function top() return G.stack[#G.stack]; end
local function items_of(n)
    local w = WIN[n];
    local t = { name = 'menu    ' .. n .. string.rep(' ', 8 - #n), kind = 0, pager = false, game_draws = G.owned[n] == true or n == 'roelist' and G.owned.quest00 == true or nil };
    local h = math.floor((w.y1 - w.y0 - 20) / #w.rows);
    for i, s in ipairs(w.rows) do t[i] = { item = i, text = s ~= '' and s or nil, cap = '', x0 = w.x0 + 8, y0 = w.y0 + 10 + (i - 1) * h, x1 = w.x1 - 8, y1 = w.y0 + 10 + i * h, cursor = i == G.cursor }; end
    return t;
end
local function sync()
    local n = top();
    REG.front = n or '';
    REG.items = n and items_of(n) or nil;
    local list = {};
    for i, s in ipairs(G.stack) do local w = WIN[s]; list[#list + 1] = { name = 'menu    ' .. s, x0 = w.x0, y0 = w.y0, x1 = w.x1, y1 = w.y1, front = i == #G.stack }; end
    REG.windows = list;
end
local function open(n) G.stack[#G.stack + 1] = n; G.cursor = 1; sync(); end
local function close() G.stack[#G.stack] = nil; G.cursor = 1; sync(); end
xi.ui.model = function () return { name = REG.front or '', cursor = G.cursor, n = 3 }; end
xi.ui.menu_map = function () return { x0 = 0, y0 = 0, x1 = 1, y1 = 1, u0 = 0, v0 = 0, u1 = 1, v1 = 1, mw = MW, mh = MH, seen = true }; end
xi.ui.fingers = function () return 0; end
xi.ui.pad = function (b) REG.cmds[#REG.cmds + 1] = 'pad:' .. b; if (not G.pad) then return false; end if (b == 'menu' and #G.stack == 0) then open('menuwind'); end return true; end
xi.ui.hold = function (n, s) REG.cmds[#REG.cmds + 1] = ('hold:%s:%s'):format(n, tostring(s)); G.held[n] = (s or 0) > 0 or nil; return true; end
xi.ui.own = function (n) REG.cmds[#REG.cmds + 1] = 'own:' .. n; G.owned[n] = true; sync(); return true; end
xi.ui.row_tap = function (n, item, only)
    REG.cmds[#REG.cmds + 1] = ('row_tap:%s:%d:%s'):format(n, item, only and 'cursor' or 'enter');
    if (top() ~= n) then return false; end
    G.cursor = item;
    if (not only) then
        local w = WIN[n]; local s = w.rows[item];
        if (n == 'socialme' and s == 'Quests') then open('quest00'); elseif (n == 'menuwind' and s == 'Status') then open('statuswi'); end
    end
    sync();
    return true;
end
xi.ui.press = function (k)
    REG.cmds[#REG.cmds + 1] = 'press:' .. k;
    local n = top();
    if (n == nil) then return; end
    if (k == 'right' and n == 'menuwind') then if (G.refuse ~= 'right') then G.stack[#G.stack] = 'socialme'; G.cursor = 1; end
    elseif (k == 'down') then G.cursor = math.min(#WIN[n].rows, G.cursor + 1);
    elseif (k == 'up') then G.cursor = math.max(1, G.cursor - 1);
    elseif (k == 'enter' and n == 'quest00' and (G.cursor == 3 or G.cursor == 4)) then open('roelist'); return;
    elseif (k == 'escape') then close(); return; end
    sync();
end
local function reset_game() G.stack, G.cursor, G.owned, G.held, G.pad, G.refuse = {}, 1, {}, {}, true, nil; sync(); Fl.pop = nil; end

-- run the drive to its end (the driver comes on the next frame, then one step a frame)
local function drive(scr)
    for _ = 1, 160 do frames(scr, 1); if (ctx.driven == nil and not Drive.busy()) then break; end end
end
local function clean(scr, what)
    -- (hot-flap) no cluster: the game's own window is the host's menu session's (the Touch Controller)
    ok(Fl.gm_rect == nil, what .. ': no arrow / OK / Back cluster');
    -- nothing of ours on the game's window: no zone but the cluster's own, the Back and the row taps (fu_gm_, fu_rowtap)
    local win = WIN[top()];
    local mm = xi.ui.menu_map();
    local sx, sy = scr.W / MW, scr.H / MH;
    local wr = { win.x0 * sx, win.y0 * sy, (win.x1 - win.x0) * sx, (win.y1 - win.y0) * sy };
    for _, c in ipairs(CMDS) do
        if (c[1] == 'zone') then
            local id = tostring(c[2]);
            local r = { c[3], c[4], c[5], c[6] };
            if (not (id:find('^##fu_gm_') or id:find('rowtap') or id:find('game_own') or id:find('##fu_back'))) and over(r, wr) then
                -- a full-screen catcher of the picture is not ours on the window (the picture's own taps)
                if (not (r[3] >= scr.W - 1 and r[4] >= scr.H - 1)) then ok(false, ('%s: %s over the game\'s window'):format(what, id)); end
            end
        end
    end
end
-- (hot-flap) the keys are the Touch Controller's now (the host's menu session): the player's pad press reaches the game
-- as the game's own key; nothing of ours presses one
local function key(scr, k, what)
    local n0 = #REG.cmds;
    xi.ui.press(k);
    frames(scr, 3);
    local p = cmds_since(n0, 'press:');
    ok(#p == 1 and p[1] == 'press:' .. k, ('%s: the pad\'s %s reaches the game once, nothing of ours added (%s)'):format(what, k, table.concat(p, ',')));
    Fl.release = nil;
end

local runs = 0;
for _, sn in ipairs({ 'cover', 'inner', 'inner_land' }) do
    local scr = SCREENS[sn];
    local what = sn;
    Fl.cfg.hinted = true;
    Fl.cfg.drive = false;
    reset_game();
    frames(scr, 3);
    ok(not Drive.enabled, what .. ': the driver off before');
    local n0 = #REG.cmds;
    Menu.activate(ctx, entry());
    ok(ctx.driven ~= nil and Drive.once_on(), what .. ': the tap turns the driver on for this one action');
    drive(scr);
    local all = cmds_since(n0);
    local seq = {};
    for _, c in ipairs(all) do if (c:find('^pad:') or c:find('^press:') or c:find('^row_tap:') or c:find('^own:') or c:find('^menu_open')) then seq[#seq + 1] = c; end end
    ok(table.concat(seq, ' ') == 'pad:menu press:right row_tap:socialme:2:enter own:quest00 row_tap:quest00:3:cursor',
        what .. ': the game\'s own menus, step by step: ' .. table.concat(seq, ' '));
    ok(#cmds_since(n0, 'menu_open') == 0, what .. ': nothing opened cold');
    ok(R.last and R.last.ok == true, what .. ': reached (' .. tostring(R.last and R.last.why) .. ')');
    ok(top() == 'quest00' and G.cursor == 3, what .. ': Quests in front, the cursor on "Current 19/30"');
    ok(not Drive.once_on(), what .. ': the driver off again');
    local holds = 0; for _ in pairs(G.held) do holds = holds + 1; end
    ok(holds == 0, what .. ': every hold given back');
    ok(logged('reached quest00'), what .. ': logged');
    frames(scr, 3);
    clean(scr, what .. ', Quests (Records of Eminence)');
    key(scr, 'enter', what .. ', Enter on Current n/30');
    ok(top() == 'roelist', what .. ': RoE\'s list opened by the game');
    clean(scr, what .. ', RoE\'s list');
    key(scr, 'escape', what .. ', Back to Quests');
    ok(top() == 'quest00', what .. ': Back went one level');
    key(scr, 'escape', what .. ', Back out of Quests');
    ok(top() == 'socialme', what .. ': Back from Quests is the game\'s main menu, as in the game (' .. tostring(top()) .. ')');
    xi.ui.press('escape');
    ok(top() == nil, what .. ': closed');
    frames(scr, 3);
    ok(Fl.gm_rect == nil, what .. ': no cluster');
    runs = runs + 1;
end

-- no pad on this host (a controller, the Mac): nothing pressed, nothing opened, the way by hand said
do
    local scr = SCREENS.inner;
    reset_game();
    local avail = Drive.available;
    Drive.available = function () return false; end
    local n0 = #REG.cmds;
    local Toast = package.loaded['xi_ui_toast'];
    local q0 = #((Toast and Toast.queue) or {});
    Menu.activate(ctx, entry());
    for _ = 1, 40 do frames(scr, 1); end
    Drive.available = avail;
    ok(ctx.driven == nil, 'no pad: the wait given up');
    ok(#cmds_since(n0, 'pad:') == 0 and #cmds_since(n0, 'press:') == 0 and #cmds_since(n0, 'menu_open') == 0, 'no pad: nothing pressed or opened');
    local said = false;
    for i = q0 + 1, #((Toast and Toast.queue) or {}) do if (tostring(Toast.queue[i].text):find('Quests', 1, true)) then said = true; end end
    ok(said, 'no pad: the way by hand said');
    ok(not Drive.once_on(), 'no pad: the driver off again');
end
-- a step that fails (the second column did not come): Escape only on what the drive opened, the way by hand said
do
    local scr = SCREENS.inner;
    reset_game();
    G.refuse = 'right';
    local n0 = #REG.cmds;
    Menu.activate(ctx, entry());
    for _ = 1, 400 do frames(scr, 1); if (ctx.driven == nil and not Drive.busy()) then break; end end
    ok(R.last and R.last.ok == false, 'a failed step: not reached (' .. tostring(R.last and R.last.why) .. ')');
    ok(top() == nil, 'a failed step: the main menu the drive opened closed again');
    ok(#cmds_since(n0, 'menu_open') == 0 and #cmds_since(n0, 'own:') == 0, 'a failed step: nothing cold, nothing owned');
    ok(not Drive.once_on(), 'a failed step: the driver off again');
    reset_game();
end
-- (roe2) the routing: with the RoE packets read the Menu, the search and the Progress page open our page (no drive);
-- Customize "the game's window" drives it; a malformed 0x111 drives it; the page's "The game's window" drives it
do
    local HP = dofile(HERE .. '/roe_packets.lua');
    local ST = dofile(HERE .. '/roe_states.lua')(HP);
    local RL = require('xi_ui_roelive');
    local Mk = require('xi_pg_roe');
    local Pm = require('xi_ui_parts');
    local scr = SCREENS.inner;
    local function with(st) xi.game.roe, xi.game.currencies = HP.host(st); RL.reset(); end
    local function close_all() Fl.pop = nil; reset_game(); ctx.driven = nil; if (Drive.once_end) then Drive.once_end(); end end
    with(ST.early);
    close_all();
    local n0 = #REG.cmds;
    Menu.activate(ctx, entry());
    frames(scr, 3);
    ok(Fl.pop == 'Records of Eminence' and ctx.driven == nil and R.last_go == 'page', 'read: the Menu opens our page (' .. tostring(Fl.pop) .. ')');
    ok(#cmds_since(n0, 'pad:') == 0 and #cmds_since(n0, 'menu_open') == 0, 'read: nothing of the game\'s driven');
    ok(Mk.last and Mk.last.tab == 'Active', 'read: the page drawn, Active');
    close_all();
    local res = Find.results(ctx, 'roe', 8);
    local hit = nil; for _, r in ipairs(res) do if (r.k == 'roe') then hit = r; end end
    ok(hit and Find.run(ctx, hit) == true and Fl.pop == 'Records of Eminence', 'read: Spotlight opens our page');
    close_all();
    Pr.tab = 2; Fl.open('Progress', ctx); frames(scr, 2);
    local act = Pr.handle(ctx, { action = 'roe' });
    ok(act == nil and Fl.pop == 'Records of Eminence', 'read: the Progress page\'s Records of Eminence opens our page (' .. tostring(act) .. ', ' .. tostring(Fl.pop) .. ')');
    close_all();
    -- Customize: the game's window
    ok(Pm.BY.pg_roe and Pm.set('pg_roe', false) == nil and Fl.cfg.roe_page == 'game', 'Customize: Records of Eminence, the game\'s window');
    Menu.activate(ctx, entry());
    ok(Fl.pop ~= 'Records of Eminence' and ctx.driven ~= nil and R.last_go == 'game', 'Customize game: the Menu drives the game\'s window');
    close_all();
    Pm.set('pg_roe', true);
    ok(Fl.cfg.roe_page == 'ours', 'Customize: back to our page');
    -- a malformed 0x111: the game's window by itself
    with(ST.bad);
    Menu.activate(ctx, entry());
    ok(Fl.pop ~= 'Records of Eminence' and ctx.driven ~= nil, 'a malformed 0x111: the Menu drives the game\'s window');
    ok(logged('roe: the Menu opens the game\'s window: ') or logged('over its goal'), 'a malformed 0x111: the reason in fullui.log');
    close_all();
    -- the page's own "The game's window"
    with(ST.late);
    Menu.activate(ctx, entry());
    frames(scr, 2);
    ok(Fl.pop == 'Records of Eminence', 'late: our page');
    local a2 = Mk.handle(ctx, { action = 'game' });
    ok(a2 == 'close' and ctx.driven ~= nil, 'the page\'s "The game\'s window": closes and drives the game\'s window');
    close_all();
    xi.game.roe, xi.game.currencies = nil, nil;
    RL.reset();
end
-- (roe3) the HUD tracker: off by default; on, in each shape: drawn clear of every other piece of this frame and of
-- iOS's status items, gone under a sheet, its one tap opens the RoE page
do
    local HP = dofile(HERE .. '/roe_packets.lua');
    local ST = dofile(HERE .. '/roe_states.lua')(HP);
    local RL = require('xi_ui_roelive');
    xi.game.roe, xi.game.currencies = HP.host(ST.early); RL.reset();
    reset_game(); Fl.pop = nil;
    local scr0 = SCREENS.inner;
    frames(scr0, 2);
    ok(Fl.roetrack_rect == nil, 'tracker: off by default, not drawn');
    Fl.cfg.roe_tracker, Fl.cfg.roe_pins = true, { 12, 488, 16 };
    for _, sn in ipairs({ 'cover', 'inner', 'inner_land' }) do
        local scr = SCREENS[sn];
        Fl.pop = nil;
        frames(scr, 3);
        local r = Fl.roetrack_rect;
        ok(r ~= nil, sn .. ': tracker drawn (' .. tostring(Fl.roetrack_why) .. ')');
        if (r == nil and os.getenv('RTDBG')) then for _, a in ipairs(Fl.roetrack_avoid or {}) do io.stdout:write(('  avoid %s %s %s %s\n'):format(a[1], a[2], a[3], a[4])); end io.stdout:write(scr.W .. 'x' .. scr.H .. '\n'); end
        if (r) then
            for k, o in pairs(Fl.frame_rects or {}) do
                if (k ~= 'roetrack' and type(o) == 'table' and o[3]) then ok(not over(r, o), sn .. ': tracker clear of ' .. tostring(k)); end
            end
            for _, kz in ipairs(Fl.keepout or {}) do ok(not over(r, kz), sn .. ': tracker clear of iOS\'s status items'); end
            ok(r[2] + r[4] <= scr.H * 0.7 + 1, sn .. ': tracker in the top part');
            tap(scr, r[1] + r[3] * 0.5, r[2] + r[4] * 0.5);
            frames(scr, 2);
            ok(Fl.pop == 'Records of Eminence', sn .. ': a tap on the tracker opens the RoE page (' .. tostring(Fl.pop) .. ')');
            ok(Fl.roetrack_rect == nil, sn .. ': under a sheet: not drawn');
        end
        Fl.pop = nil;
    end
    Fl.cfg.roe_tracker, Fl.cfg.roe_pins = false, {};
    Fl.pop = nil;
    frames(scr0, 2);
    ok(Fl.roetrack_rect == nil, 'tracker off again: not drawn');
    xi.game.roe, xi.game.currencies = nil, nil;
    RL.reset();
end
io.stdout:write(('check_roe: %d checks, %d failed (%d runs: 3 shapes)\n'):format(checks, bad, runs));
os.exit(bad == 0 and 0 or 1);
]==];
arg = { [0] = HERE .. '/run.lua', STAGE, (os.getenv('TMPDIR') or '/tmp') .. '/fullui_roe' };
local chunk = assert(loadstring(src:sub(1, cut) .. body, '=run.lua+check_roe'));
chunk();
