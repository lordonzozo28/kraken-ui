-- check_playermo.lua (hotfix fix2, Onzozo's 13:55-13:57 phone log, inner screen turned 951 x 647, idle in town with nothing
-- targeted, the Curated preset): the game's own player menu (playermo, 5 rows at 16,460-128,548) opened by a tap,
-- "replaced: playermo -> our Actions page" AND, the same frame, "gamemenu: playermo in front ... the cluster" and "keep off
-- the game's windows: logwindo,playermo"; next frame "playermo gone" with the keep-off left on; the fan closed by a tap
-- outside; the next tap opened playermo again - seven times, the right edge flipping fan / nothing / cluster, the bottom
-- bar and the chat tab jumping. Replayed on the REAL floating layer (run.lua's fake game, as check_gm_sweep), asserting:
--   * one owner: a window our fan replaced never brings the cluster, rowtap or a keep-off; none after "gone"
--   * no side pair or chat tab move through the whole sequence and 600 idle frames after (a Mog House)
--   * the fan only after the open; the closing tap on our layer (the host's hit test) and swallowed by the mouse guard
--   * the tray (the action bar) up by default under Curated; the fan for self has no Menu (the bar's is the one)
--   * the world taps (xi_ui_worldtap, the mouse hook): 50 taps on empty ground nothing of ours (12-11h: passed to the game, no window, no
--     buttons, no layout shift); a tap on yourself the game's (its menu: our fan once, no cluster); a tap outside closes
--     the fan and nothing reopens; empty ground with a target: blocked, the target cleared (the game's Escape)
--   build/luajit tools/fullui_preview/check_playermo.lua [kraken-ui/ashita]
local STAGE = arg and arg[1] or 'kraken-ui/ashita';
local HERE = (arg and arg[0] or ''):match('^(.*)/') or 'tools/fullui_preview';
local f = assert(io.open(HERE .. '/run.lua', 'rb'));
local src = f:read('*a'); f:close();
local cut = src:find('\n%-+ scenarios\nlocal SC0');
assert(cut, 'check_playermo: run.lua has no scenarios marker to cut at');
local body = [==[
ERRORS = {};
local bad, checks = 0, 0;
local function ok(c, what) checks = checks + 1; if (not c) then bad = bad + 1; if (bad <= 40) then io.stdout:write('FAIL ', what, '\n'); end end end
local Fl = require('xi_ui_float');
local Wt = require('xi_ui_worldtap');
local Tg = require('xi_ui_targeting');
local LOG = {};
xi.log = function (s) LOG[#LOG + 1] = tostring(s); end
local MW, MH = 950, 668;
local MM = { x0 = 0, y0 = 0, x1 = 1, y1 = 1, u0 = 0, v0 = 0, u1 = 1, v1 = 1, mw = MW, mh = MH, seen = true };
xi.ui.menu_map = function () return MM; end
xi.ui.screen = function () return 951, 647; end
-- the phone's own "hud windows:" line (13:55:47)
local HUD = {
    { name = 'menu    helpwind', x0 = 130, y0 = 16, x1 = 544, y1 = 46 }, { name = 'menu    titlewin', x0 = 16, y0 = 16, x1 = 128, y1 = 46 },
    { name = 'menu    partywin', x0 = 546, y0 = 430, x1 = 658, y1 = 464 }, { name = 'menu    netstat ', x0 = 546, y0 = 16, x1 = 658, y1 = 46 },
    { name = 'menu    buff    ', x0 = 142, y0 = 48, x1 = 382, y1 = 52 }, { name = 'menu    logwindo', x0 = 16, y0 = 362, x1 = 382, y1 = 464 } };
local PM = { name = 'menu    playermo', x0 = 16, y0 = 460, x1 = 128, y1 = 548, front = true };
local function wins(with_pm) local w = {}; for _, h in ipairs(HUD) do w[#w + 1] = h; end if (with_pm) then w[#w + 1] = PM; end return w; end
local function pm_items() local t = { name = 'menu    playermo', kind = 0, pager = false }; for i = 1, 5 do t[i] = { item = i, cap = '', x0 = 37, y0 = 465 + (i - 1) * 16, x1 = 125, y1 = 481 + (i - 1) * 16, cursor = i == 1 }; end return t; end
-- a simple camera for the world taps: x across, the height up (the player at 100, -40 in the middle of the picture)
xi.ui.project = function (a, b, c) return 0.5 + (a - 100) / 40, 0.66 + (b or 0) * 0.07, 10, 0; end
local scr = SCREENS.inner_land;
local O = { name = 'playermo', drawer_model = true };
MOCK.solo, MOCK.alliance_on, MOCK.my_status, MOCK.target_index, MOCK.battle_index = true, false, 0, 0, 0;
MOCK.pool_on = false;   -- (the Mog House: no treasure pool)
MOCK.npcs[320] = { name = 'Moogle', dist = 3 };   -- (the Mog House's Moogle)
Fl.cfg.menu_curated = true; Fl.cfg.hinted = true; Fl.cfg.fan_icons = 'painted';
Fl.pop, Fl.job_up, Fl.fan_open = nil, false, nil;
REG.windows, REG.front, REG.items = wins(false), '', nil;
if (Fl.Follow) then Fl.Follow.order, Fl.Follow.votes = { 1, 3, 2, 1 }, 99; end
local frames, cluster_frames, stale_keep, fan_before, bar_moves, tab_moves = 0, 0, 0, 0, 0, 0;
local bar0, tab0;
local opened = false;
local function same(a, b) if (a == nil or b == nil) then return a == b; end for i = 1, 4 do if (math.abs((a[i] or 0) - (b[i] or 0)) > 0.5) then return false; end end return true; end
local function tab() local L = Fl.Log; return L and L.controls and L.controls[1] and { L.controls[1][1], L.controls[1][2], L.controls[1][3], L.controls[1][4] } or nil; end
-- (fix2, Onzozo 19:18Z "blips where the ui goes away inbetween functions") the blink detector: a piece of ours up, then
-- gone for 1..BLINK_N frames, then up again is a blip (every piece: Fl.frame_rects, the side pair, the target bar)
local BLINK_N = 3;
local seen, blinks = {}, {};
local function vis_now()
    local t = {};
    for id, r in pairs(Fl.frame_rects or {}) do if (type(id) == 'string' and type(r) == 'table' and r[3] and id ~= 'follow') then t[id] = true; end end
    if (Fl.side_rect) then t.side = true; end
    if (Fl.plate_rect) then t.plate = true; end
    return t;
end
local function blink_step(tag)
    local v = vis_now();
    for id in pairs(v) do
        local s = seen[id];
        if (s and s.gone and not s.repl and frames - s.last - 1 >= 1 and frames - s.last - 1 <= BLINK_N) then blinks[#blinks + 1] = ('%s: %s gone %d frame(s)'):format(tag or 'run', id, frames - s.last - 1); end
        seen[id] = { last = frames, gone = false };
    end
    for id, s in pairs(seen) do if (not v[id]) then s.gone = true; if (Fl.fan_open or Fl.pop) then s.repl = true; end end end
end
local function blink_reset() seen = {}; end
local function frame(o)
    frame_float(scr, o or O);
    frames = frames + 1;
    blink_step(BLINK_TAG);
    if (Fl.gm_on() or Fl.gm_front ~= nil or Fl.game_own ~= nil) then cluster_frames = cluster_frames + 1; end
    local front = REG.front or '';
    for _, k in ipairs(Fl.game_keep or {}) do if (k.name == 'playermo' and not front:find('playermo')) then stale_keep = stale_keep + 1; end end
    if (#(Fl.gm_keep or {}) > 0) then stale_keep = stale_keep + 1; end
    if (not opened and (Fl.fan_open or Fl.fan_rect)) then fan_before = fan_before + 1; end
    local b = Fl.side_rect and { Fl.side_rect[1], Fl.side_rect[2], Fl.side_rect[3], Fl.side_rect[4] } or nil;
    if (bar0 == nil) then bar0 = b; elseif (not same(b, bar0)) then bar_moves = bar_moves + 1; end
    local t = tab();
    if (tab0 == nil) then tab0 = t; elseif (t and not same(t, tab0)) then tab_moves = tab_moves + 1; end
end
local function on_hits(x, y) for _, h in ipairs(Fl.hits() or {}) do if (x >= h[1] and x <= h[1] + h[3] and y >= h[2] and y <= h[2] + h[4]) then return true; end end return false; end
local function tap(x, y)   -- our layer's tap: the host gives it to us only when it lands on last frame's hits
    local ours = on_hits(x, y);
    frame(setmetatable({ press = { x, y } }, { __index = O }));
    frame(setmetatable({ keep_touch = true }, { __index = O }));
    return ours;
end
local function mouse(x, y) local e = { message = 0x201, x = x * 951 / scr.W, y = y * 647 / scr.H, blocked = false }; local act, why = Fl.on_mouse(e); return e.blocked, act, why; end
-- the game opens playermo (a tap reached it): the host replaces it with our Actions page and closes it next frame
local function playermo_opens()
    REG.windows, REG.front, REG.items, REG.replace = wins(true), 'menu    playermo', pm_items(), 'Actions';
    opened = true;
    frame();
    ok(Fl.fan_open == true, 'the game opened playermo: our fan instead');
    REG.windows, REG.front, REG.items = wins(false), '', nil;
    frame();
end
-- settle
for _ = 1, 20 do frame(); end
bar0, tab0 = Fl.side_rect and { Fl.side_rect[1], Fl.side_rect[2], Fl.side_rect[3], Fl.side_rect[4] } or nil, tab();
ok(bar0 ~= nil and Fl.bar_rect == nil, 'the side pair is up, no bottom bar (Curated; Onzozo 19:18Z)');
ok(Fl.mem_rects.job ~= nil and Fl.tray_default(), 'the tray (the action bar) is up by default under Curated');
ok(fan_before == 0, 'no fan before the game\'s menu opened');
-- the log's seven cycles: open (replaced), gone, idle, a tap outside the fan, the next opens it again
for cyc = 1, 7 do
    playermo_opens();
    for _ = 1, 8 do frame(); end
    ok(Fl.fan_rect ~= nil, cyc .. ': the fan is up');
    local items = Fl.fan_items(Fl.ctx or {}, 'idle');
    local labels = {};
    for _, it in ipairs(items) do labels[#labels + 1] = it.label; if (it.label == 'Menu') then ok(false, cyc .. ': no Menu (compass) on the fan under Curated'); end end
    ok(table.concat(labels, ',') == 'Magic,Abilities,Cancel', cyc .. ': the fan for self: ' .. table.concat(labels, ','));
    -- a tap outside the fan, in the middle of the picture: ours (the catcher), swallowed by the guard
    local x, y = scr.W * 0.45, scr.H * 0.35;
    local ours = tap(x, y);
    ok(ours, cyc .. ': the closing tap lands on our layer (the host keeps it from the game)');
    ok(Fl.fan_open == nil, cyc .. ': the fan closed by the tap outside');
    local blocked = mouse(x, y);
    ok(blocked, cyc .. ': a click from the closing tap never reaches the game');
    for _ = 1, 6 do frame(); end
    ok(Fl.fan_open == nil and REG.front == '', cyc .. ': nothing reopened');
end
-- idle in a Mog House for 600 frames: nothing moves, nothing flickers
local mobs_keep = MOCK.mobs; MOCK.mobs = {}; require('xi_ui_game').mobs_invalidate();
MOCK.clock = MOCK.clock + 1; bar0 = nil; frame(); frame(); bar0 = nil;   -- (into the Mog House: Run and Mount go, once; the bar settles there)
for _ = 1, 600 do frame(); end
ok(Fl.mem_rects.job ~= nil, 'the tray still up after 600 idle frames');
do local k = {}; for _, r in ipairs(Fl.side_rows(Fl.ctx, 'idle')) do if (r.group == 'moves') then k[#k + 1] = r.key; end end
   ok(Fl.in_mh == true, 'a Mog House seen (the Moogle near)');
   ok(table.concat(k, ',') == 'rest', 'the Mog House\'s Kraken card: Rest, no Run, no Mount (' .. table.concat(k, ',') .. ')'); end
MOCK.mobs = mobs_keep; require('xi_ui_game').mobs_invalidate();
MOCK.clock = MOCK.clock + 1; bar0 = nil; frame(); frame(); bar0 = nil; frame();
-- (fix2 item 10) the world taps
MOCK.clock = MOCK.clock + 1;
local empty, blocked_n = 0, 0;
local bar_b, n0 = Fl.side_rect and { Fl.side_rect[1], Fl.side_rect[2], Fl.side_rect[3], Fl.side_rect[4] }, #REG.cmds;
for gx = 1, 12 do
    for gy = 1, 8 do
        if (empty < 50) then
            local x, y = scr.W * (0.18 + gx * 0.05), scr.H * (0.12 + gy * 0.07);
            if (not on_hits(x, y)) then
                local e = { message = 0x201, x = x * 951 / scr.W, y = y * 647 / scr.H, blocked = false };
                local s = Fl.world_tap_env(e);
                local hit = s.me and Wt.on_body(s.me, s.u, s.v);
                for _, t in ipairs(s.ents or {}) do if (Wt.on_body(t, s.u, s.v)) then hit = true; end end
                if (not hit) then
                    empty = empty + 1;
                    local b, act = mouse(x, y);
                    if ((not b) and act == 'pass') then blocked_n = blocked_n + 1; end   -- (12-11h) counted: passed to the game
                    frame();
                end
            end
        end
    end
end
ok(empty == 50, '50 empty-ground spots found (' .. empty .. ')');
ok(blocked_n == empty, '(12-11h) every empty-ground tap goes to the game unchanged (' .. blocked_n .. ' of ' .. empty .. ')');
ok(Fl.fan_open == nil and Fl.fan_rect == nil and Fl.pop == nil and REG.front == '', 'empty ground: no window, no buttons');
ok(same(Fl.side_rect, bar_b), 'empty ground: no layout shift');
local esc = 0; for k = n0 + 1, #REG.cmds do if (REG.cmds[k] == 'press:escape') then esc = esc + 1; end end
ok(esc == 0, 'empty ground with nothing targeted: nothing sent (' .. esc .. ')');
-- a tap on yourself: the game's (its menu on you: our fan, once, no cluster)
local me = Fl.ctx and Fl.ctx.party and Fl.ctx.party[1] and Fl.ctx.party[1].tidx or 0;
local s0 = Fl.world_tap_env({ message = 0x201, x = 0, y = 0 });
ok(s0.me ~= nil, 'the player projected');
if (s0.me) then
    local u, v = s0.me[1], (s0.me[2] + s0.me[4]) * 0.5;
    local b, act, why = (function () local e = { message = 0x201, x = u * 951, y = v * 647, blocked = false }; local a, w = Fl.on_mouse(e); return e.blocked, a, w; end)();
    ok(not b and act == 'pass' and why == 'on yourself', 'a tap on yourself goes to the game (' .. tostring(act) .. ', ' .. tostring(why) .. ')');
    local cf = cluster_frames;
    playermo_opens();
    for _ = 1, 6 do frame(); end
    ok(Fl.fan_open == true and Fl.fan_rect ~= nil, 'a tap on yourself: the self buttons');
    ok(cluster_frames == cf, 'a tap on yourself: no cluster');
    local ours = tap(scr.W * 0.45, scr.H * 0.3);
    ok(ours and Fl.fan_open == nil, 'a tap outside closes them');
    for _ = 1, 10 do frame(); end
    ok(Fl.fan_open == nil and Fl.fan_rect == nil, 'and nothing reopens');
end
-- (12-11h) empty ground with a target: the game's click, unchanged (no Escape of ours: the game decides)
MOCK.target_index = 1030;
for _ = 1, 3 do frame(); end
MOCK.clock = MOCK.clock + 1;
local n1 = #REG.cmds;
local tgt_tidx = Fl.ctx and Fl.ctx.tidx or 0;
local b2, act2 = mouse(scr.W * 0.25, scr.H * 0.2);
local esc2 = 0; for k = n1 + 1, #REG.cmds do if (REG.cmds[k] == 'press:escape') then esc2 = esc2 + 1; end end
ok(tgt_tidx ~= 0, 'a target selected (' .. tostring(tgt_tidx) .. ')');
ok((not b2) and act2 == 'pass' and esc2 == 0, 'empty ground with a target: passed to the game, nothing sent (' .. tostring(act2) .. ', ' .. esc2 .. ' Escape)');
-- (12-11h, Onzozo's 15:20 phone: sit=npc, an NPC at tidx 8 our projection does not know) a tap beside an NPC we cannot
-- hit-test reaches the game (it targets the NPC)
do
    local ents_keep = Fl.world_tap_env;
    local b3, act3 = (function () local e = { message = 0x201, x = 0.43 * 951, y = 0.39 * 647, blocked = false }; local a = Fl.on_mouse(e); return e.blocked, a; end)();
    ok((not b3) and act3 == 'pass', 'a tap near an NPC we cannot hit-test (0.43,0.39) reaches the game (' .. tostring(act3) .. ')');
    ok(Wt.decide({ msg = 0x201, on = true, u = 0.43, v = 0.39, tidx = 8, me = { 0.5, 0.66, 0.5, 0.53 }, ents = {} }) == 'pass', 'Wt: an NPC not projected: the game\'s');
    local _ = ents_keep;
end
MOCK.target_index = 0;
-- the module alone
ok(Wt.decide({ msg = 0x201, on = false, u = 0.2, v = 0.2 }) == 'pass', 'Wt: not curated, the game\'s');
ok(Wt.decide({ msg = 0x202, on = true, u = 0.2, v = 0.2 }) == 'pass', 'Wt: only the left press');
ok(Wt.decide({ msg = 0x201, on = true, window = true, u = 0.2, v = 0.2 }) == 'pass', 'Wt: a window in front takes its clicks');
ok(Wt.decide({ msg = 0x201, on = true, on_game = true, u = 0.2, v = 0.2 }) == 'pass', 'Wt: the game\'s own windows');
ok(Wt.decide({ msg = 0x201, on = true, u = 0.2, v = 0.2, me = { 0.5, 0.66, 0.5, 0.53 } }) == 'pass', 'Wt: empty ground goes to the game (12-11h)');
ok(Wt.decide({ msg = 0x201, on = true, u = 0.5, v = 0.6, me = { 0.5, 0.66, 0.5, 0.53 } }) == 'pass', 'Wt: on yourself');
ok(Wt.decide({ msg = 0x201, on = true, u = 0.7, v = 0.6, me = { 0.5, 0.66, 0.5, 0.53 }, ents = { { 0.7, 0.65, 0.7, 0.55 } } }) == 'pass', 'Wt: on someone');
ok(Wt.decide({ msg = 0x201, on = true, u = 0.2, v = 0.2, tidx = 5, me = { 0.5, 0.66, 0.5, 0.53 } }) == 'pass', 'Wt: empty ground with a target goes to the game (12-11h)');
ok(Wt.decide({ msg = 0x201, on = true, quiet = true, u = 0.5, v = 0.6 }) == 'block', 'Wt: our closing tap');
-- the whole run
ok(cluster_frames == 0, 'no cluster frame (' .. cluster_frames .. ' of ' .. frames .. ')');
ok(stale_keep == 0, 'no stale keep-off (' .. stale_keep .. ' frames)');
ok(fan_before == 0, 'the fan only after the open');
ok(bar_moves == 0, 'the bottom bar never moved (' .. bar_moves .. ' frames)');
ok(tab_moves == 0, 'the chat tab never moved (' .. tab_moves .. ' frames)');
local seen = {};
for _, l in ipairs(LOG) do
    if (l:find('gamemenu: playermo') or l:find('rowtap: playermo') or l:find('keep off the game\'s windows:.*playermo')) then seen[#seen + 1] = l; end
end
ok(#seen == 0, 'no cluster / rowtap / keep-off line for playermo: ' .. table.concat(seen, ' | '):sub(1, 300));
ok(#ERRORS == 0, 'no guarded errors: ' .. table.concat(ERRORS, ' | '));
Fl.cfg.menu_curated = false;
-- (fix2) blips: no piece absent for 1..3 frames between two frames it is up, over everything above (the playermo
-- cycles, the world taps, 600 Mog House frames) and over synthetic sequences: a window lifted for 1, 2, 3 frames (no
-- page of ours for it), a replaced playermo for 1 frame, a game window in front for 1 frame, a page of ours opened and
-- shut, the fan opened and shut. And the hold never keeps a piece over a real change: lifted for 30 frames with
-- nothing in its place, the pieces go after the grace (F.HIDE_GRACE) and come back the frame it ends
ok(#blinks == 0, 'no blips over the playermo sequence and the Mog House (' .. table.concat(blinks, '; ', 1, math.min(#blinks, 6)) .. ')');
blinks = {};
Fl.pop, Fl.fan_open = nil, nil;
REG.windows, REG.front, REG.items, REG.replace = wins(false), '', nil, nil;
for _ = 1, 10 do frame(); end
local LIFT = { kind = 1, items = { { cap = 'One' }, { cap = 'Two' } } };
local function seq(tag, n, set, unset)
    BLINK_TAG = tag;
    for _ = 1, n do set(); frame(); end
    unset();
    for _ = 1, 8 do frame(); end
end
for n = 1, 3 do
    seq('lifted ' .. n, n, function () O.lifted = LIFT; REG.front = 'menu    mcresult'; end, function () O.lifted = nil; REG.front = ''; end);
end
seq('replaced playermo 1', 1, function () REG.windows, REG.front, REG.items, REG.replace = wins(true), 'menu    playermo', pm_items(), 'Actions'; end,
    function () REG.windows, REG.front, REG.items, REG.replace = wins(false), '', nil, nil; Fl.fan_open = nil; end);
seq('a game window 1', 1, function () REG.windows = { { name = 'menu    quest01', x0 = 12, y0 = 48, x1 = 380, y1 = 300, front = true } }; REG.front = 'menu    quest01'; REG.items = { name = 'quest01', kind = 0, pager = false, game_draws = true, { item = 1, cap = 'A', x0 = 20, y0 = 60, x1 = 300, y1 = 76, cursor = true } }; end,
    function () REG.windows, REG.front, REG.items = wins(false), '', nil; end);
seq('a page opened and shut', 6, function () Fl.open('Menu', Fl.ctx); end, function () Fl.pop = nil; end);
seq('the fan opened and shut', 2, function () Fl.fan_open = true; end, function () Fl.fan_open = nil; end);
-- the detector itself: with no hold (every hide at once) a one-frame lift is a blip it sees
do
    local keep_hold = Fl.hold;
    local was = #blinks;
    Fl.hold = function (_, hide) return hide; end
    seq('no hold, lifted 1', 1, function () O.lifted = LIFT; REG.front = 'menu    mcresult'; end, function () O.lifted = nil; REG.front = ''; end);
    Fl.hold = keep_hold;
    for _ = 1, 4 do frame(); end
    ok(#blinks > was, 'the detector sees a blip with the hold off (' .. (#blinks - was) .. ')');
    for i = #blinks, was + 1, -1 do table.remove(blinks, i); end
end
ok(#blinks == 0, 'no blips over the synthetic sequences (' .. table.concat(blinks, '; ', 1, math.min(#blinks, 6)) .. ')');
-- the hold is a hold, not a lock: a long lift with nothing of ours for it takes the pieces after the grace
do
    BLINK_TAG = 'long lift';
    local gone_at, back_at = nil, nil;
    local had = Fl.frame_rects and Fl.frame_rects.vitals ~= nil;
    O.lifted = LIFT; REG.front = 'menu    mcresult';
    for i = 1, 30 do frame(); if (gone_at == nil and not (Fl.frame_rects and Fl.frame_rects.vitals)) then gone_at = i; end end
    O.lifted = nil; REG.front = '';
    frame(); if (Fl.frame_rects and Fl.frame_rects.vitals) then back_at = 1; end
    ok(had and gone_at ~= nil and gone_at > Fl.HIDE_FRAMES and gone_at <= 20, 'a long lift: our vitals held, then gone after the grace (frame ' .. tostring(gone_at) .. ')');
    ok(back_at == 1, 'the lift over: our vitals back the next frame');
    local vl = {}; for i = math.max(1, #Fl.vis_log - 3), #Fl.vis_log do vl[#vl + 1] = Fl.vis_log[i]; end
    ok(#Fl.vis_log > 0, 'visibility changes logged (debug level): ' .. table.concat(vl, ' | '));
end
io.stdout:write(('check_playermo: %d frames, %d checks, %d failed\n'):format(frames, checks, bad));
os.exit(bad == 0 and 0 or 1);
]==];
arg = { [0] = HERE .. '/run.lua', STAGE, (os.getenv('TMPDIR') or '/tmp') .. '/fullui_playermo' };
local chunk = assert(loadstring(src:sub(1, cut) .. body, '=run.lua+check_playermo'));
chunk();
