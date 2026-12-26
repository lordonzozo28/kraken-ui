-- check_modes.lua (r17r3, Onzozo 9 Dec: "I think we should have 3 modes for this UI"): the three modes' Lua half, on the
-- real fullui.lua in run.lua's fake game:
--   xi_ui_mode: parse, read (no file: from start.txt's choice), write, plan, follow
--   /ui touch | pad | game: the saved file, start.txt in step, the one /fullui command when the state differs, never
--     one before the game; Game refused (nothing changed) on an app without xi.panel.game_mode, taken where it has it
--     (game_mode(true) once in the game, false again for the others); /ui alone lists them; nothing else sent
--   the player's own /fullui on | off (xi_ui_start saves it): the mode follows (off: Touch Controller; Game stays Game)
--   relaunch: the mode read back from the file
--   reachable: Menu > Layout's first section is Mode (three rows, each with its line, the current one checked, a tap
--     runs /ui <mode>); the search finds "mode"; in Touch Controller the Utility menu's Full UI switch (the host's) and
--     /ui (every mode)
--   build/luajit tools/fullui_preview/check_modes.lua [kraken-ui/ashita]
local STAGE = arg and arg[1] or 'kraken-ui/ashita';
local HERE = (arg and arg[0] or ''):match('^(.*)/') or 'tools/fullui_preview';
local f = assert(io.open(HERE .. '/run.lua', 'rb'));
local src = f:read('*a'); f:close();
local cut = src:find('\n%-+ scenarios\nlocal SC0');
assert(cut, 'check_modes: run.lua has no scenarios marker to cut at');
local body = [==[
ERRORS = {};
local bad, checks = 0, 0;
local function ok(c, what) checks = checks + 1; if (not c) then bad = bad + 1; io.stdout:write('FAIL ', what, '\n'); end end
local M = require('xi_ui_mode');
local TMP = (os.getenv('TMPDIR') or '/tmp/') .. 'fullui_modes_' .. os.time() .. '/';
os.execute('mkdir -p "' .. TMP .. 'config/addons/fullui"');
local function slurp(p) local h = io.open(p, 'rb'); if (h == nil) then return nil; end local s = h:read('*a'); h:close(); return s; end
-- the pure part
ok(M.parse('touch') == 'touch' and M.parse('Touch Controller') == 'pad' and M.parse('pad') == 'pad' and M.parse('game') == 'game' and M.parse('x') == nil, 'parse');
ok(M.read(TMP .. 'none.txt', true) == 'touch' and M.read(TMP .. 'none.txt', false) == 'pad', 'read: no file -> from the Full UI choice');
ok(M.write(TMP .. 'm.txt', 'game') and M.read(TMP .. 'm.txt', true) == 'game', 'write / read');
ok(not M.write(TMP .. 'm.txt', 'bogus'), 'write refuses a bogus mode');
local p = M.plan('touch', 'pad', { fullui = 1, away = 0, game_ok = false });
ok(p.cmd == '/fullui off' and p.save == 'pad' and p.start == 'off', 'plan touch -> pad: /fullui off');
p = M.plan('pad', 'touch', { fullui = 0, away = 1 });
ok(p.cmd == nil and p.save == 'touch' and p.start == 'on', 'plan before the game: saved, no command');
p = M.plan('pad', 'game', { fullui = 0, game_ok = false });
ok(p.refused and p.save == nil, 'plan game without the app: refused');
p = M.plan('pad', 'game', { fullui = 0, game_ok = true });
ok(p.game == true and p.save == 'game' and p.cmd == nil, 'plan game with the app');
ok(M.follow('touch', 'off') == 'pad' and M.follow('game', 'off') == 'game' and M.follow('game', 'on') == 'touch' and M.follow('pad', 'on') == 'touch', 'follow');
-- the real addon
local ui, now_mode, relaunch = _G.fullui_ui_command, _G.fullui_ui_mode, _G.fullui_ui_relaunch;
ok(ui and now_mode and relaunch, 'fullui.lua exposes the mode');
if (ui) then
    ok(relaunch(TMP) == 'touch', 'a first start with no files: Touch');
    local function cmds(fn) local n0 = #REG.cmds; fn(); local o = {}; for k = n0 + 1, #REG.cmds do o[#o + 1] = tostring(REG.cmds[k]); end return o; end
    local function is_off() return REG.fullui_off == true; end
    FULLUI = 1; REG.fullui_off = nil;
    local c = cmds(function () ui('pad'); end);
    ok(#c == 1 and c[1] == '/fullui off', '/ui pad from Touch: one /fullui off (' .. table.concat(c, ',') .. ')');
    ok(now_mode() == 'pad' and (slurp(TMP .. 'config/addons/fullui/mode.txt') or ''):match('^pad'), '/ui pad saved');
    ok((slurp(TMP .. 'config/addons/fullui/start.txt') or ''):match('^off'), 'start.txt in step: off');
    REG.fullui_off = true;
    c = cmds(function () ui('pad'); end);
    ok(#c == 0, '/ui pad again: nothing sent');
    -- Game on an app without game_mode
    local gm = xi.panel.game_mode; xi.panel.game_mode = nil;
    c = cmds(function () ui('game'); end);
    ok(#c == 0 and now_mode() == 'pad', 'Game without the app: refused, still Touch Controller');
    -- with it
    local calls = {};
    xi.panel.game_mode = function (on) calls[#calls + 1] = on; end;
    c = cmds(function () ui('game'); end);
    ok(#c == 0 and now_mode() == 'game' and calls[#calls] == true, 'Game with the app: game_mode(true), no command');
    ok(relaunch(TMP) == 'game', 'relaunch: Game read back');
    for _ = 1, 3 do fire('d3d_present'); end
    ok(calls[#calls] == true, 'after a relaunch in the game: game_mode(true) again');
    REG.fullui_off = true;
    c = cmds(function () ui('touch'); end);
    ok(#c == 1 and c[1] == '/fullui on' and calls[#calls] == false, '/ui touch from Game: game_mode(false), /fullui on');
    ok((slurp(TMP .. 'config/addons/fullui/start.txt') or ''):match('^on'), 'start.txt in step: on');
    REG.fullui_off = nil;
    for _ = 1, 3 do fire('d3d_present'); end
    ok(relaunch(TMP) == 'touch', 'relaunch: Touch read back');
    xi.panel.game_mode = gm;
    -- the player's own /fullui off (the Utility switch): Start saves it, the mode follows
    for _ = 1, 3 do fire('d3d_present'); end
    REG.fullui_off = true;
    for _ = 1, 3 do fire('d3d_present'); end
    ok(now_mode() == 'pad', 'Full UI turned off by the player: Touch Controller (' .. tostring(now_mode()) .. ')');
    REG.fullui_off = nil;
    for _ = 1, 3 do fire('d3d_present'); end
    ok(now_mode() == 'touch', 'Full UI turned on by the player: Touch');
    -- (modes app) the app's own sheet picked a mode (three fingers / a controller): kept as if typed, once
    local gm2, pend = xi.panel.game_mode, 'game';
    local gcalls = {};
    xi.panel.game_mode = function (on) gcalls[#gcalls + 1] = on; end
    xi.panel.ui_mode_pending = function () local m = pend; pend = nil; return m; end
    fire('d3d_present');
    ok(now_mode() == 'game' and (slurp(TMP .. 'config/addons/fullui/mode.txt') or ''):match('^game'), 'the app picked Game: saved');
    ok(gcalls[#gcalls] == true, 'the app picked Game: game_mode(true) kept in step');
    fire('d3d_present');
    ok(now_mode() == 'game', 'nothing pending: nothing changed');
    pend = 'pad';
    fire('d3d_present');
    ok(now_mode() == 'pad' and gcalls[#gcalls] == false, 'the app picked Touch Controller: saved, game_mode(false)');
    pend = 'touch'; REG.fullui_off = true;
    fire('d3d_present'); REG.fullui_off = nil; fire('d3d_present');
    ok(now_mode() == 'touch', 'the app picked Touch: saved');
    xi.panel.ui_mode_pending = nil; xi.panel.game_mode = gm2;
    -- /ui alone, and the command event
    local said = {};
    local pr = _G.print; _G.print = function (s) said[#said + 1] = tostring(s); end
    local e = { command = '/ui', blocked = false };
    for _, fn in pairs(REG.events.command or {}) do fn(e); end
    _G.print = pr;
    ok(e.blocked and #said >= 3 and table.concat(said, '\n'):find('Touch Controller', 1, true), '/ui alone: the three listed, blocked');
    local e2 = { command = '/uisomething', blocked = false };
    for _, fn in pairs(REG.events.command or {}) do pcall(fn, e2); end
    ok(not e2.blocked, '/uisomething is not ours');
    -- (strip) /ui land strip | classic, /ui strip: the app's choice (xi.panel.land_style), any mode, nothing sent
    ok(M.land_word('land classic') == 'classic' and M.land_word(' Land  Strip ') == 'strip' and M.land_word('strip') == 'strip'
        and M.land_word('land') == 'ask' and M.land_word('landscape discs') == 'classic' and M.land_word('land what') == 'ask'
        and M.land_word('classic') == nil and M.land_word('pad') == nil, 'land_word');
    ok(M.parse('classic') == 'pad', '/ui classic is still Touch Controller (the mode), not the landscape style');
    local lsf, style, asked = xi.panel.land_style, 'strip', {};
    xi.panel.land_style = function (w) asked[#asked + 1] = w or 'ask'; if (w) then style = w; end return style; end
    local mode0 = now_mode();
    local said2 = {};
    local pr2 = _G.print; _G.print = function (s) said2[#said2 + 1] = tostring(s); end
    c = cmds(function () ui('land classic'); end);
    ok(#c == 0 and style == 'classic' and asked[#asked] == 'classic' and now_mode() == mode0, '/ui land classic: the app told, the mode as it was, nothing sent');
    ok(said2[#said2]:find('discs and fans', 1, true), '/ui land classic: says so (' .. tostring(said2[#said2]) .. ')');
    c = cmds(function () ui('strip'); end);
    ok(#c == 0 and style == 'strip' and said2[#said2]:find('strip along the foot', 1, true), '/ui strip: back to the strip');
    ui('land');
    ok(asked[#asked] == 'ask' and style == 'strip', '/ui land: asked, unchanged');
    said2 = {};
    local e3 = { command = '/ui', blocked = false };
    for _, fn in pairs(REG.events.command or {}) do fn(e3); end
    ok(table.concat(said2, '\n'):find('Touch Controller turned', 1, true), '/ui alone: the landscape style listed too');
    xi.panel.land_style = nil;
    said2 = {};
    ui('land classic');
    ok(said2[#said2] and said2[#said2]:find('next app update', 1, true) and style == 'strip', 'an app without land_style: refused, nothing changed');
    _G.print = pr2;
    xi.panel.land_style = lsf;
end
-- (modes app) iOS's status bar frame from the app in place of the hand-set column
do
    local Fl = require('xi_ui_float');
    local ko = Fl.keepout_for(951, 669, true, { 867, 0, 84, 120 });
    ok(ko and ko[1][1] == 861 and ko[1][3] == 90 and ko[1][4] == 126, 'status bar: a column kept clear from the app\'s frame (+6 pt)');
    -- (hot-edges) a strip across the top: upright the safe area's (nothing kept); turned, iOS's statusBarFrame is a strip
    -- while its items are a column at the top right: the inner screen's hand-set column (130 x 210), else nothing
    ok(Fl.keepout_for(669, 951, false, { 0, 0, 669, 50 }) == nil, 'status bar: upright, a strip across the top is the safe area\'s (nothing kept)');
    local ks = Fl.keepout_for(951, 669, true, { 0, 0, 951, 24 });
    ok(ks and ks[1][1] == 951 - 130 and ks[1][3] == 130 and ks[1][4] == 210, 'status bar: turned on the inner screen, a strip: the status column kept (130 x 210)');
    ok(Fl.keepout_for(678, 466, true, { 0, 0, 678, 24 }) == nil, 'status bar: the cover turned, a strip: nothing kept');
    ok(Fl.keepout_for(951, 669, true) ~= nil, 'no frame from the app: the hand-set column as before');
    ok(Fl.keepout_for(402, 874, false) == nil, 'upright with no frame: nothing');
    local sbf = xi.panel.status_bar; xi.panel.status_bar = function () return 800, 0, 151, 100; end
    local k2 = Fl.keepout_for(951, 669, true);
    ok(k2 and k2[1][1] == 794, 'status bar read from xi.panel.status_bar');
    xi.panel.status_bar = sbf;
end
-- reachable: Layout's Mode section
local Lay = require('xi_ui_layout');
local secs = Lay.sections({});
-- (Kraken UI, Onzozo 13 Dec: "only one menu to control it") Layout has no Mode section: the Kraken button's menu is the one place
local any_mode = false;
for _, sc in ipairs(secs) do if (sc.header == 'Mode') then any_mode = true; end for _, r in ipairs(sc.rows or {}) do if (tostring(r.key):match('^mode_')) then any_mode = true; end end end
ok(not any_mode, 'Layout: no mode switch of its own (one menu)');
local Find = require('xi_ui_find');
local hits = 0; for _, c in ipairs(Find.COMMANDS) do if (c[1]:lower():find('mode', 1, true)) then hits = hits + 1; end end
ok(hits == 1, 'search: "mode" finds the one menu');
ok(#ERRORS == 0, 'no guarded errors: ' .. table.concat(ERRORS, ' | '));
os.execute('rm -rf "' .. TMP .. '"');
io.stdout:write(('check_modes: %d checks, %d failed\n'):format(checks, bad));
os.exit(bad == 0 and 0 or 1);
]==];
local chunk = assert(loadstring(src:sub(1, cut) .. body, '=check_modes'));
arg = { [0] = HERE .. '/run.lua', STAGE, (os.getenv('TMPDIR') or '/tmp') .. '/fullui_modes_out' };
chunk();
