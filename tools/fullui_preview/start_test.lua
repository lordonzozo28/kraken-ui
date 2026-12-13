-- start_test.lua (r17d1): Full UI on by itself after login, the saved choice, the fallbacks (xi_ui_start).
-- build/luajit tools/fullui_preview/start_test.lua kraken-ui/ashita
local stage = arg[1] or 'kraken-ui/ashita';
package.path = stage .. '/addons/libs/?.lua;' .. package.path;
local S = require('xi_ui_start');
local path = os.tmpname();
os.remove(path);
local fails, checks = 0, 0;
local function ok(c, what) checks = checks + 1; if (not c) then fails = fails + 1; io.stderr:write('FAIL: ', what, '\n'); end end
local xi_full = { ui = { fullui = function () end }, panel = { strip = function () end, floating = function () end, hits = function () end } };

-- one launch: frames through sign-in (not in game), the lobby, then the game; mode follows the commands run
local function launch(opts)
    local st = S.new(S.read(path));
    local mode, t, log = 0, 0, {};
    local function frame(in_game, failed, away)
        t = t + 0.1;
        local a = S.step(st, { now = t, mode = mode, away = away, in_game = in_game, missing = S.missing(opts.xi or xi_full), failed = failed });
        if (a.save) then S.write(path, a.save == 'on'); end
        if (a.cmd == '/fullui on') then mode = 1; elseif (a.cmd == '/fullui off') then mode = 0; end
        if (a.say) then log[#log + 1] = a.say; end
        return a;
    end
    for _ = 1, 50 do frame(false); end
    local on_in_lobby = mode > 0;
    for _ = 1, 20 do frame(true); end            -- 2 s in game: not yet
    local early = mode > 0;
    for _ = 1, 20 do frame(true); end            -- 4 s: on
    return { st = st, frame = frame, set = function (m) mode = m; end, mode = function () return mode; end,
        on_in_lobby = on_in_lobby, early = early, log = log };
end

-- 1. a first launch (no file): on after login without a command, never during sign-in / the lobby
local L = launch({});
ok(not L.on_in_lobby, 'Full UI came on before the character was in the game');
ok(not L.early, 'Full UI came on before 3 s in the game');
ok(L.mode() == 1, 'Full UI not on after login');
-- 2. the player turns it off (any switch: the mode just changes): saved off; a relaunch keeps it off
L.set(0); L.frame(true);
ok(S.read(path) == false, 'the player\'s off was not saved');
L = launch({});
ok(L.mode() == 0, 'off did not persist across a relaunch');
-- 3. the player turns it on again: saved on; the next launch comes on by itself
L.set(1); L.frame(true);
ok(S.read(path) == true, 'the player\'s on was not saved');
L = launch({});
ok(L.mode() == 1, 'on did not persist across a relaunch');
-- 4. a self-check failure (a needed host call missing): stays classic, one chat line, the choice kept
L = launch({ xi = { ui = {}, panel = {} } });
ok(L.mode() == 0, 'came on with host calls missing');
ok(#L.log == 1 and L.log[1]:find('classic', 1, true), 'no single chat line for the missing calls');
ok(S.read(path) == true, 'a failed check changed the saved choice');
-- 5. the layer failing just after it came on by itself: off this session, one line, the choice kept (that off is ours)
L = launch({});
ok(L.mode() == 1, 'not on before the failure test');
L.frame(true, true); L.frame(true, true);
ok(L.mode() == 0, 'a failing layer left Full UI on');
ok(#L.log == 1, 'not one chat line for the fallback');
ok(S.read(path) == true, 'our own fallback off was saved as the player\'s');
for _ = 1, 100 do L.frame(true, true); end
ok(L.mode() == 0, 'it came back on by itself after the fallback');
-- 6. (r17o) logging out to the title: the host puts Full UI aside (mode 0, away 1): not the player's off, nothing
-- saved, no command of ours at the title / character list; back in a zone the host restores it: not the player's on
os.remove(path);
L = launch({});
ok(L.mode() == 1, 'not on before the logout test');
L.set(0);
local cmds = 0;
for _ = 1, 100 do local a = L.frame(false, false, 1); if (a.cmd or a.save or a.say) then cmds = cmds + 1; end end
ok(cmds == 0, 'the title screen (Full UI put aside) got a command, a save or a chat line');
ok(S.read(path) == true, 'putting Full UI aside before the game was saved as the player\'s off');
L.set(1);
for _ = 1, 50 do local a = L.frame(true, false, 0); if (a.cmd or a.save or a.say) then cmds = cmds + 1; end end
ok(cmds == 0 and L.mode() == 1, 'the host bringing it back in a zone was taken as the player\'s (or a command sent)');
ok(S.read(path) == true, 'the choice changed across a logout');
-- and the player's own off after that is still the player's
L.set(0); L.frame(true);
ok(S.read(path) == false, 'the player\'s off after a logout round was not saved');
-- (heal) after the watchdog's restart: a note the first time, safe mode from the second; nothing on a normal start
ok(S.after_restart(0) == nil and S.after_restart(nil) == nil, 'a normal start treated as a restart');
local r1 = S.after_restart(1, 'native fault');
ok(r1 and not r1.safe and r1.toast and r1.log:find('native fault', 1, true), 'the first restart: a note, the layer as it was');
local r2 = S.after_restart(2, 'kept failing: x');
ok(r2 and r2.safe and r2.toast:find('safe mode', 1, true), 'a second restart did not come up in safe mode');
os.remove(path);
io.stderr:write(('start test: %d checks, %d failed\n'):format(checks, fails));
os.exit(fails == 0 and 0 or 1);
