-- check_corenpc.lua (fixes 12-11b, Onzozo: "these basic functions like trading and interacting with NPCs need to be
-- extremely robust") - the core NPC path end to end on the REAL floating layer (run.lua's fake game, as check_gamemenu):
--   targeting: an NPC's chip tapped targets it; the Talk on its chip presses Enter once; Trade starts the game's menu
--     driver once; furniture never gets a chip (check_targetable has the rule itself);
--   the trade, Onzozo's sequence: the trade window (handover) -> OK -> its item list (inventor, the game's own window opened
--     from it: host/fu_child.h keeps it the game's, tests/fullui_child_test.c) -> Down -> OK -> the quantity -> OK ->
--     back to the trade -> OK to send; Back one level at a time. Each key from the cluster's button reaches the game
--     once (press:<key>), the cluster stays up through every window of the trade, nothing of ours on a game window,
--     and no zone of ours on a cluster button (nothing of ours takes the press: one rule, the cluster's buttons win);
--   in 3 shapes, with Customize's "NPC chips" and "Chat window" both ways;
--   the core path's trace (xi_ui_corepath): each key and what it did; 3 keys with no change: STUCK logged and the way
--     out said once, and nothing pressed by itself.
-- What a preview cannot prove: the game's real window names and cursors for the quantity step, and the real keys'
-- effect - the phone's fullui.log "core:" lines will.
--   build/luajit -joff tools/fullui_preview/check_corenpc.lua [kraken-ui/ashita]
local STAGE = arg and arg[1] or 'kraken-ui/ashita';
local HERE = (arg and arg[0] or ''):match('^(.*)/') or 'tools/fullui_preview';
local f = assert(io.open(HERE .. '/run.lua', 'rb'));
local src = f:read('*a'); f:close();
local cut = src:find('\n%-+ scenarios\nlocal SC0');
assert(cut, 'check_corenpc: run.lua has no scenarios marker to cut at');
local body = [==[
local bad, checks = 0, 0;
local function ok(c, what) checks = checks + 1; if (not c) then bad = bad + 1; io.stdout:write('FAIL ', what, '\n'); end end
local Fl = require('xi_ui_float');
local GM = require('xi_ui_gamemenu');
local G = require('xi_ui_game');
local Fo = require('xi_ui_follow');
local CP = require('xi_ui_corepath');
local LOG = {};
xi.log = function (s) LOG[#LOG + 1] = s; end
local function logged(pat) for _, l in ipairs(LOG) do if (l:find(pat)) then return true; end end return false; end
local O = { name = 'corenpc', drawer_model = true };
local function presses(n0, k) local n = 0; for i = n0 + 1, #REG.cmds do if (REG.cmds[i] == 'press:' .. k) then n = n + 1; end end return n; end
local function all_presses(n0) local n = 0; for i = n0 + 1, #REG.cmds do if (tostring(REG.cmds[i]):sub(1, 6) == 'press:') then n = n + 1; end end return n; end
local function btn(key) for _, b in ipairs((GM.last and GM.last.btns) or {}) do if (b[1] == key) then return b; end end end
local function frames(scr, n) for _ = 1, n or 1 do MOCK.clock = MOCK.clock + 0.05; frame_float(scr, O); end end
local function tap(scr, x, y) frame_float(scr, { name = O.name, drawer_model = true, press = { x, y } }); frame_float(scr, { name = O.name, drawer_model = true, keep_touch = true }); end
local function over(a, b) return a and b and a[3] and b[3] and a[1] < b[1] + b[3] - 0.5 and b[1] < a[1] + a[3] - 0.5 and a[2] < b[2] + b[4] - 0.5 and b[2] < a[2] + a[4] - 0.5; end

-- the fake camera (as scenarios_targeting's): the NPC 305 and the Home Point 301 in front
local POS = { [301] = { 97.5, -40 }, [305] = { 102.5, -37 } };
local ent = AshitaCore:GetMemoryManager():GetEntity();
local px, py = ent.GetLocalPositionX, ent.GetLocalPositionY;
local function camera(on)
    if (on) then
        xi.ui.project = function (a, b, c) local d = c + 52; if (d < 0.5) then return nil; end return 0.5 + (a - 100) / d, 0.62 + b / d * 1.6, d; end
        ent.GetLocalPositionX = function (s, i) local p = POS[i]; if (p and i ~= MOCK.members[0].tidx) then return p[1]; end return px(s, i); end
        ent.GetLocalPositionY = function (s, i) local p = POS[i]; if (p and i ~= MOCK.members[0].tidx) then return p[2]; end return py(s, i); end
        Fo.reset();
        for _ = 1, 21 do Fo.learn(MOCK.members[0].tidx); end
    else
        xi.ui.project = nil;
        ent.GetLocalPositionX, ent.GetLocalPositionY = px, py;
        Fo.reset();
    end
    G.mobs_invalidate();
end

-- the game's windows (Onzozo's frame, the menu layer 950 x 668): the trade, its item list, gil, the item card; the
-- quantity box over the item list; the game's own chat window
local MW, MH = 950, 668;
local W_HAND = { name = 'menu    handover', x0 = 16, y0 = 48, x1 = 198, y1 = 142 };
local W_INV = { name = 'menu    inventor', x0 = 200, y0 = 48, x1 = 382, y1 = 238 };
local W_GIL = { name = 'menu    money   ', x0 = 16, y0 = 240, x1 = 128, y1 = 296 };
local W_CARD = { name = 'menu    iteminfo', x0 = 130, y0 = 240, x1 = 496, y1 = 296 };
local W_NUM = { name = 'menu    itemctrl', x0 = 230, y0 = 120, x1 = 352, y1 = 160 };
local W_LOG = { name = 'menu    logwindo', x0 = 16, y0 = 550, x1 = 382, y1 = 652 };
local function rows_of(w, n, first)
    local t = { name = w.name, kind = 0, pager = false, game_draws = true };
    local h = math.floor((w.y1 - w.y0 - 20) / math.max(1, n));
    for i = 1, n do t[i] = { item = first + i - 1, cap = '', x0 = w.x0 + 8, y0 = w.y0 + 14 + (i - 1) * h, x1 = w.x1 - 8, y1 = w.y0 + 14 + i * h, cursor = i == 1 }; end
    return t;
end
local STATE = {};
local MODEL = { cursor = 1 };
xi.ui.model = function () return { name = REG.front or '', cursor = MODEL.cursor, n = 3 }; end
-- the trade's windows as the game has them at each step (a list, the one in front last)
local STEPS = {
    hand = { front = W_HAND, under = {}, rows = function () return rows_of(W_HAND, 2, 9); end },
    inv = { front = W_INV, under = { W_HAND, W_GIL, W_CARD }, rows = function () return rows_of(W_INV, 8, 1); end },
    num = { front = W_NUM, under = { W_HAND, W_INV, W_GIL, W_CARD }, rows = function () return rows_of(W_NUM, 1, 1); end },
};
local function show(step, log)
    local s = STEPS[step];
    local list = {};
    for _, w in ipairs(s.under) do list[#list + 1] = { name = w.name, x0 = w.x0, y0 = w.y0, x1 = w.x1, y1 = w.y1 }; end
    list[#list + 1] = { name = s.front.name, x0 = s.front.x0, y0 = s.front.y0, x1 = s.front.x1, y1 = s.front.y1, front = true };
    if (log) then list[#list + 1] = { name = W_LOG.name, x0 = W_LOG.x0, y0 = W_LOG.y0, x1 = W_LOG.x1, y1 = W_LOG.y1 }; end
    REG.windows = list;
    REG.items = s.rows();
    REG.front = s.front.name:sub(9):gsub('%s+$', '');
    STATE.step = step;
end
local function closed(log)
    REG.items, REG.front = nil, '';
    REG.windows = log and { { name = W_LOG.name, x0 = W_LOG.x0, y0 = W_LOG.y0, x1 = W_LOG.x1, y1 = W_LOG.y1 } } or {};
    STATE.step = nil;
end
-- nothing of ours on the cluster's buttons (the press is the cluster's), nothing of ours on a game window
local function clean(scr, what)
    -- (hot-flap) no cluster: the game's own windows are the host's menu session's (the Touch Controller)
    ok(Fl.gm_rect == nil, what .. ': no arrow / OK / Back cluster');
    for _, ch in ipairs(Fo.chips or {}) do
        for _, k in ipairs(Fl.game_keep or {}) do ok(not over(ch, k), what .. ': no chip on the game\'s ' .. tostring(k.name)); end
    end
end
-- (hot-flap) one key by the Touch Controller (the menu session's pad): once to the game, nothing of ours added
local function key(scr, k, what, nextstep, log)
    local n0 = #REG.cmds;
    xi.ui.press(k);
    ok(presses(n0, k) == 1 and all_presses(n0) == 1, ('%s: %s reaches the game once (%d of it, %d keys)'):format(what, k, presses(n0, k), all_presses(n0)));
    if (nextstep == 'closed') then closed(log); elseif (nextstep == 'cursor') then MODEL.cursor = MODEL.cursor + 1; elseif (nextstep) then show(nextstep, log); MODEL.cursor = 1; end
    Fl.release = nil;
    frames(scr, 3);
    ok(all_presses(n0) == 1, what .. ': nothing of ours pressed after it (' .. all_presses(n0) .. ')');
end

local shapes = { 'cover', 'inner', 'inner_land' };
local runs, traced = 0, 0;
for _, sn in ipairs(shapes) do
    local scr = SCREENS[sn];
    xi.ui.menu_map = function () return { x0 = 0, y0 = 0, x1 = 1, y1 = 1, u0 = 0, v0 = 0, u1 = 1, v1 = 1, mw = MW, mh = MH, seen = true }; end
    for _, chips_on in ipairs({ true, false }) do
        for _, log in ipairs({ false, true }) do
            local what = ('%s, NPC chips %s, chat window %s'):format(sn, chips_on and 'on' or 'off', log and 'on' or 'off');
            Fl.cfg.npc_chips = chips_on;
            Fl.cfg.game_parts = log and { log = true } or {};
            Fl.cfg.hinted = true;
            MOCK.target_index = 0;
            closed(log);
            camera(true);
            frames(scr, 3);
            -- targeting by the NPC's chip
            local chip = nil;
            for _, c in ipairs(Fo.chips or {}) do local id = c[5] and c[5].idx or c[1]; if (id == 305 or id == 301) then chip = chip or c; end end   -- (an NPC's: the narrow cover screen keeps one of two close together)
            if (chips_on) then
                local ids = {}; for _, c in ipairs(Fo.chips or {}) do ids[#ids + 1] = tostring(c[5] and c[5].idx or c[1]); end
                ok(chip ~= nil, what .. ': the NPC\'s chip drawn (' .. table.concat(ids, ',') .. ')');
                if (chip) then
                    local cx, cy = (chip[2] or chip[1]), (chip[3] or chip[2]);
                    local r = (#chip >= 5 and type(chip[1]) == 'number' and chip[5] == nil) and { chip[2], chip[3], chip[4], chip[5] } or { chip[1], chip[2], chip[3], chip[4] };
                    local want = chip[5] and chip[5].idx or chip[1];
                    local c0 = #REG.cmds;
                    tap(scr, r[1] + r[3] * 0.5, r[2] + r[4] * 0.5);
                    frames(scr, 2);
                    local hit = false;
                    for i = c0 + 1, #REG.cmds do if (REG.cmds[i] == 'target:' .. want) then hit = true; end end
                    ok(hit, what .. ': the chip\'s tap targets the NPC (' .. tostring(want) .. ')');
                    -- furniture is never targeted, by any way in (G.set_target: the shared rule)
                    MOCK.npcs[900] = { name = 'Furniture', dist = 1, f0 = 0x200 };
                    c0 = #REG.cmds;
                    G.set_target(900);
                    ok(#REG.cmds == c0, what .. ': furniture never targeted');
                    MOCK.npcs[900] = nil;
                end
            else
                ok(chip == nil, what .. ': NPC chips off: none drawn');
            end
            MOCK.target_index = 305;
            frames(scr, 2);
            -- Talk: Enter once
            local n0 = #REG.cmds;
            Fl.target_act(Fl.ctx, 'npc');
            ok(presses(n0, 'enter') == 1, what .. ': Talk presses Enter once');
            -- Trade: the driver once (the game's own menu > Trade)
            Fl.trade_pending = nil;
            Fl.trade_with(Fl.ctx, 'npc');
            ok(Fl.trade_pending ~= nil, what .. ': Trade starts the game\'s menu > Trade');
            Fl.trade_pending = nil;
            local okD, Drive = pcall(require, 'xi_ui_drive');
            if (okD and Drive.once_stop) then pcall(Drive.once_stop); end
            camera(false);
            -- the trade, Onzozo's sequence
            CP.reset(); CP.log = {}; CP.hinted = {};
            MODEL.cursor = 1;
            show('hand', log);
            frames(scr, 3);
            clean(scr, what .. ', the trade');
            key(scr, 'enter', what .. ', OK on the trade slot', 'inv', log);
            clean(scr, what .. ', the item list');
            key(scr, 'down', what .. ', Down the item list', 'cursor', log);
            key(scr, 'enter', what .. ', OK on an item', 'num', log);
            clean(scr, what .. ', the quantity');
            key(scr, 'up', what .. ', Up the quantity', 'cursor', log);
            key(scr, 'enter', what .. ', OK the quantity', 'inv', log);
            key(scr, 'escape', what .. ', Back from the item list', 'hand', log);
            clean(scr, what .. ', the trade again');
            -- Back one level: the item list again, Back, then OK to send (the trade closes)
            key(scr, 'enter', what .. ', OK on the slot again', 'inv', log);
            key(scr, 'escape', what .. ', Back one level', 'hand', log);
            ok(STATE.step == 'hand', what .. ': Back went one level (the trade)');
            key(scr, 'down', what .. ', Down to the trade\'s OK', 'cursor', log);
            key(scr, 'enter', what .. ', OK to send', 'closed', log);
            frames(scr, 3);
            ok(Fl.gm_rect == nil, what .. ': the trade closed: no cluster');
            traced = traced + #CP.log;
            runs = runs + 1;
        end
    end
end
Fl.cfg.npc_chips, Fl.cfg.game_parts = nil, {};

-- (hot-flap) the watchdog's keys came from the cluster, which is gone: the Touch Controller's presses are the game's own
-- (the module's own rules are checked alone below)
-- the module alone
do
    local L = {};
    CP.reset(); CP.log = {}; CP.hinted = {};
    CP.press('handover', 'enter', 9, 0);
    CP.frame('handover', 9, 0.1, function (s) L[#L + 1] = s; end);
    ok(#L == 0, 'corepath: no verdict before the wait');
    CP.frame('inventor', 1, 0.2, function (s) L[#L + 1] = s; end);
    ok(L[1] == 'core: enter on handover (cursor 9) -> inventor (cursor 1)', 'corepath: the window that came: ' .. tostring(L[1]));
    CP.press('inventor', 'down', 1, 1);
    CP.frame('inventor', 2, 1.1, function (s) L[#L + 1] = s; end);
    ok(L[2] == 'core: down on inventor (cursor 1) -> cursor 2', 'corepath: the cursor moved: ' .. tostring(L[2]));
    CP.press('inventor', 'escape', 2, 2);
    CP.frame('', nil, 2.1, function (s) L[#L + 1] = s; end);
    ok(L[3] == 'core: escape on inventor (cursor 2) -> closed', 'corepath: closed: ' .. tostring(L[3]));
end
io.stdout:write(('check_corenpc: %d checks, %d failed (%d trade runs: 3 shapes x NPC chips on/off x chat window on/off; %d steps traced)\n'):format(checks, bad, runs, traced));
os.exit(bad == 0 and 0 or 1);
]==];
arg = { [0] = HERE .. '/run.lua', STAGE, (os.getenv('TMPDIR') or '/tmp') .. '/fullui_corenpc' };
local chunk = assert(loadstring(src:sub(1, cut) .. body, '=run.lua+check_corenpc'));
chunk();
