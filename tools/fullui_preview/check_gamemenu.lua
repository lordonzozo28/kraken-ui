-- check_gamemenu.lua (r17j): the game-menu control cluster (xi_ui_gamemenu) over a window Full UI leaves to the game
-- (xi.ui.items().game_draws): Onzozo's r17i query menu (landscape inner, the window 16,460-382,548, 3 rows of 9). Drives
-- the REAL floating layer on the preview's fake game (run.lua's setup, as check_leak): the cluster up only with such a
-- window; in the four shapes off the window, the vitals capsule, the target bar, the clock / status corner and the home
-- capsule / pad handle, every button >= 44 pt; Up / Down / OK / Back send the guarded presses; a held Down repeats; a
-- drag of three row heights steps three rows and never confirms; the window in front changing stops the drag.
--   build/luajit tools/fullui_preview/check_gamemenu.lua [kraken-ui/ashita]
local STAGE = arg and arg[1] or 'kraken-ui/ashita';
local HERE = (arg and arg[0] or ''):match('^(.*)/') or 'tools/fullui_preview';
local f = assert(io.open(HERE .. '/run.lua', 'rb'));
local src = f:read('*a'); f:close();
local cut = src:find('\n%-+ scenarios\nlocal SC0');
assert(cut, 'check_gamemenu: run.lua has no scenarios marker to cut at');
local body = [==[
local bad, checks = 0, 0;
local function ok(c, what) checks = checks + 1; if (not c) then bad = bad + 1; io.stdout:write('FAIL ', what, '\n'); end end
local Fl = require('xi_ui_float');
local GM = require('xi_ui_gamemenu');
local LOG = {};
xi.log = function (s) LOG[#LOG + 1] = s; end
local TAPS = {};
xi.ui.row_tap = function (name, item, only) TAPS[#TAPS + 1] = { name, item, only }; return true; end
-- the r17i query window in Onzozo's landscape inner frame (951 x 669), scaled to each shape; the layer = the picture
local WIN0 = { 16, 460, 382 - 16, 548 - 460 };
local function query(scr, name)
    local sx, sy = scr.W / 951, scr.H / 669;
    local t = { name = 'menu    ' .. (name or 'query'), kind = 0, pager = false, game_draws = true };
    for i = 1, 3 do
        local y0 = 470 + (i - 1) * 25;
        t[i] = { item = i, cap = '', x0 = math.floor(30 * sx), y0 = math.floor(y0 * sy), x1 = math.floor(370 * sx), y1 = math.floor((y0 + 25) * sy), cursor = i == 1 };
    end
    return t, { WIN0[1] * sx, WIN0[2] * sy, WIN0[3] * sx, WIN0[4] * sy };
end
local function over(a, b) return a and b and a[3] and b[3] and a[1] < b[1] + b[3] and b[1] < a[1] + a[3] and a[2] < b[2] + b[4] and b[2] < a[2] + a[4]; end
local O = { name = 'gamemenu', drawer_model = true };
local function zones(prefix)
    local n = 0;
    for _, c in ipairs(CMDS) do if (c[1] == 'zone' and tostring(c[2]):sub(1, #prefix) == prefix) then n = n + 1; end end
    return n;
end
local function presses(n0, k) local n = 0; for i = n0 + 1, #REG.cmds do if (REG.cmds[i] == 'press:' .. k) then n = n + 1; end end return n; end
local function btn(key) for _, b in ipairs((GM.last and GM.last.btns) or {}) do if (b[1] == key) then return b; end end end
local function frames(scr, n, o) for _ = 1, n or 1 do frame_float(scr, o or O); end end
local function tap(scr, x, y) frame_float(scr, { name = O.name, drawer_model = true, press = { x, y } }); frame_float(scr, { name = O.name, drawer_model = true, keep_touch = true }); end

for _, sn in ipairs({ 'cover', 'cover_land', 'inner', 'inner_land' }) do
    local scr = SCREENS[sn];
    REG.items = nil; REG.front = '';
    xi.ui.menu_map = function () return { x0 = 0, y0 = 0, x1 = 1, y1 = 1, u0 = 0, v0 = 0, u1 = 1, v1 = 1, mw = scr.W, mh = scr.H, seen = true }; end
    frames(scr, 3);
    ok(not Fl.gm_on() and zones('##fu_gm_') == 0, sn .. ': no game window, no cluster');
    local t, win = query(scr);
    REG.items = t; REG.front = 'query';
    frames(scr, 3);
    ok(Fl.gm_on() and zones('##fu_gm_') >= 5, sn .. ': the query window up: the cluster up (' .. zones('##fu_gm_') .. ' zones)');
    local L = GM.last;
    ok(L ~= nil and #L.btns == 6, sn .. ': Up, Down, Left, Right, OK, Back (fixes 12-11: Left / Right always)');
    if (L) then
        local R = L.rect;
        ok(R[1] >= 0 and R[2] >= 0 and R[1] + R[3] <= scr.W and R[2] + R[4] <= scr.H, sn .. ': on the screen');
        ok(not over(R, win), sn .. (': not on the game window (%d,%d %dx%d vs %d,%d %dx%d)'):format(R[1], R[2], R[3], R[4], win[1], win[2], win[3], win[4]));
        ok(L.side == 'right', sn .. ': docked on the side away from the bottom-left window');
        local fr = Fl.frame_rects or {};
        ok(not over(R, fr.vitals), sn .. ': off the vitals capsule');
        ok(not over(R, Fl.plate_rect), sn .. ': off the target bar');
        ok(not over(R, Fl.gm_hard and Fl.gm_hard[1]), sn .. ': off the clock / status corner');
        local hx, hy, hw, hh = Fl.home_rect_of();
        ok(not over(R, { hx, hy, hw, hh }) and not over(R, Fl.pad_handle), sn .. ': off the home capsule and the pad handle');
        for _, b in ipairs(L.btns) do ok(b[4] >= 44 and b[5] >= 44, sn .. ': ' .. b[1] .. ' >= 44 pt'); end
        for _, b in ipairs(L.btns) do
            for _, c in ipairs(L.btns) do if (b ~= c) then ok(not over({ b[2], b[3], b[4], b[5] }, { c[2], c[3], c[4], c[5] }), sn .. ': ' .. b[1] .. ' clear of ' .. c[1]); end end
        end
    end
    -- our chat button / grip and the fan are not on the window
    do local c = CHAT_KEY(); if (c) then ok(not over({ c[1] - c[3], c[2] - c[3], 2 * c[3], 2 * c[3] }, win), sn .. ': the chat button off the window'); end end
    local Lg = package.loaded['xi_ui_log'];
    if (Lg and Lg.grip) then ok(not over(Lg.grip, win), sn .. ': the log grip off the window'); end
    ok(Fl.fan_rect == nil, sn .. ': the target fan put away');
    ok(not Fl.cfg.drawer_open, sn .. ': the pad drawer not opened for it');
    -- the buttons
    for _, k in ipairs({ 'up', 'down', 'left', 'right', 'enter', 'escape' }) do
        local b = btn(k);
        local n0 = #REG.cmds;
        if (b) then tap(scr, b[2] + b[4] * 0.5, b[3] + b[5] * 0.5); end
        ok(b and presses(n0, k) == 1, sn .. ': ' .. k .. ' sends press:' .. k .. ' once (' .. presses(n0, k) .. ')');
        Fl.release = nil;
        frames(scr, 2);
    end
    REG.items = nil; REG.front = '';
    frames(scr, 3);
    ok(not Fl.gm_on() and zones('##fu_gm_') == 0, sn .. ': the window gone: the cluster gone');
end

-- held Down repeats (~6/s after 0.4 s)
do
    local scr = SCREENS.inner_land;
    xi.ui.menu_map = function () return { x0 = 0, y0 = 0, x1 = 1, y1 = 1, u0 = 0, v0 = 0, u1 = 1, v1 = 1, mw = scr.W, mh = scr.H, seen = true }; end
    local t, win = query(scr);
    REG.items = t; REG.front = 'query';
    frames(scr, 3);
    local b = btn('down');
    local n0 = #REG.cmds;
    local p = { b[2] + b[4] * 0.5, b[3] + b[5] * 0.5 };
    frame_float(scr, { name = O.name, drawer_model = true, press = p });
    local after1 = presses(n0, 'down');
    for _ = 1, 30 do MOCK.clock = MOCK.clock + 0.03; frame_float(scr, { name = O.name, drawer_model = true, press = p, keep_touch = true }); end   -- (~1.5 s held)
    local n = presses(n0, 'down');
    ok(after1 == 1, 'hold: one Down at the touch (' .. after1 .. ')');
    ok(n >= 6 and n <= 10, 'hold: Down repeats while held (' .. n .. ' in ~1.5 s)');
    frame_float(scr, { name = O.name, drawer_model = true, keep_touch = true });
    local n2 = presses(n0, 'down');
    frames(scr, 5);
    ok(presses(n0, 'down') == n2, 'hold: the lift stops it');

    -- (fixes 12-11) held Right repeats as Down does
    do
        local br = btn('right');
        local r0 = #REG.cmds;
        local pr = { br[2] + br[4] * 0.5, br[3] + br[5] * 0.5 };
        frame_float(scr, { name = O.name, drawer_model = true, press = pr });
        for _ = 1, 30 do MOCK.clock = MOCK.clock + 0.03; frame_float(scr, { name = O.name, drawer_model = true, press = pr, keep_touch = true }); end
        frame_float(scr, { name = O.name, drawer_model = true, keep_touch = true });
        local nr = presses(r0, 'right');
        ok(nr >= 6 and nr <= 10, 'hold: Right repeats while held (' .. nr .. ' in ~1.5 s)');
        ok(presses(r0, 'left') == 0 and presses(r0, 'enter') == 0, 'hold Right: nothing else pressed');
        frames(scr, 3);
    end
    -- a drag of three row heights on the window: three Downs, no confirm, no row tap
    local rows = Fl.orig_rows;
    ok(rows and #rows == 3, 'drag: the rows placed');
    local rh = rows[1].h;
    local x, y0 = rows[1].x + 40, rows[1].y + 2;
    local c0, t0, l0 = #REG.cmds, #TAPS, #LOG;
    frame_float(scr, { name = O.name, drawer_model = true, press = { x, y0 } });
    for i = 1, 12 do frame_float(scr, { name = O.name, drawer_model = true, press = { x, y0 + i * (3 * rh + 2) / 12 }, keep_touch = true }); end
    frame_float(scr, { name = O.name, drawer_model = true, keep_touch = true });
    ok(presses(c0, 'down') == 3, 'drag: three row heights, three Downs (' .. presses(c0, 'down') .. ')');
    ok(presses(c0, 'enter') == 0 and #TAPS == t0, 'drag: never a confirm or a row tap');
    local logged = false;
    for i = l0 + 1, #LOG do if (LOG[i]:find('rowscroll: query, 1, 2', 1, true)) then logged = true; end end
    ok(logged, 'drag: logged "rowscroll: query, 1, 2"');
    -- upward: Ups
    c0 = #REG.cmds;
    frame_float(scr, { name = O.name, drawer_model = true, press = { x, y0 + 2 * rh } });
    for i = 1, 8 do frame_float(scr, { name = O.name, drawer_model = true, press = { x, y0 + 2 * rh - i * (2 * rh + 2) / 8 }, keep_touch = true }); end
    frame_float(scr, { name = O.name, drawer_model = true, keep_touch = true });
    ok(presses(c0, 'up') == 2 and presses(c0, 'down') == 0, 'drag up two rows: two Ups (' .. presses(c0, 'up') .. ')');
    -- the window in front changes mid-drag: no more steps
    c0 = #REG.cmds;
    frame_float(scr, { name = O.name, drawer_model = true, press = { x, y0 } });
    for i = 1, 4 do frame_float(scr, { name = O.name, drawer_model = true, press = { x, y0 + i * (rh + 1) / 4 }, keep_touch = true }); end
    local mid = presses(c0, 'down');
    local t2 = query(scr, 'other'); REG.items = t2; REG.front = 'other';
    for i = 5, 16 do frame_float(scr, { name = O.name, drawer_model = true, press = { x, y0 + i * (rh + 1) / 4 }, keep_touch = true }); end
    frame_float(scr, { name = O.name, drawer_model = true, keep_touch = true });
    ok(mid == 1 and presses(c0, 'down') == 1, 'drag: the window changing stops it (' .. mid .. ' then ' .. presses(c0, 'down') .. ')');
    REG.items = t; REG.front = 'query';
    frames(scr, 2);
    -- a tap on a row: the direct row tap still (the cursor first); just under the last row: one Down
    t0 = #TAPS;
    tap(scr, rows[2].x + 20, rows[2].y + rows[2].h * 0.5);
    ok(#TAPS == t0 + 1 and TAPS[#TAPS][2] == 2 and TAPS[#TAPS][3] == true, 'a tap on row 2: the row tap, the cursor only');
    c0 = #REG.cmds;
    tap(scr, rows[3].x + 20, rows[3].y + rows[3].h * 1.5);
    ok(presses(c0, 'down') == 1, 'a tap just under the last row: one Down');
    c0 = #REG.cmds;
    tap(scr, rows[1].x + 20, rows[1].y - rows[1].h * 0.5);
    ok(presses(c0, 'up') == 1, 'a tap just over the first row: one Up');
    REG.items = nil; REG.front = '';
    frames(scr, 2);
end

-- the module alone: Left / Right only for a pager or columns; layout on a crowded screen keeps off the window
do
    ok(GM.wants_lr({}, { { x = 10 }, { x = 10 } }), 'Left / Right always (fixes 12-11)');
    GM.ALWAYS_LR = false;
    ok(GM.wants_lr({ pager = true }, {}) and not GM.wants_lr({}, { { x = 10 }, { x = 10 } }) and GM.wants_lr({}, { { x = 10 }, { x = 200 } }), 'the old guess: a pager or columns only');
    GM.ALWAYS_LR = true;
    local L = GM.layout({ W = 951, H = 669, M = 8, top = 29, foot = 600, win = WIN0, lr = true, hard = { { 0, 0, 951, 29 } }, soft = {} });
    ok(#L.btns == 6 and not over(L.rect, WIN0), 'with Left / Right: six buttons, off the window');
    local st = {};
    ok(GM.drag(st, 'a', 30, 25) == 1 and GM.drag(st, 'a', 20, 25) == 1 and GM.drag(st, 'b', 50, 25) == 0 and GM.drag(st, 'a', 50, 25) == 0, 'drag: a window change ends the drag');
    GM.drag_end(st);
    ok(GM.drag(st, 'b', -51, 25) == -2, 'drag: a new drag after the lift');
end
io.stdout:write(('check_gamemenu: %d checks, %d failed\n'):format(checks, bad));
os.exit(bad == 0 and 0 or 1);
]==];
arg = { [0] = HERE .. '/run.lua', STAGE, (os.getenv('TMPDIR') or '/tmp') .. '/fullui_gamemenu' };
local chunk = assert(loadstring(src:sub(1, cut) .. body, '=run.lua+check_gamemenu'));
chunk();
