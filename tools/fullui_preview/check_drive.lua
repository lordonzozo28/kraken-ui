-- check_drive.lua - (fullui-driver) the menu driver (xi_ui_drive), the fallback telemetry (xi_ui_fallback) and the Items
-- drives that ride on them (xi_ui_bags), against a fake game: a stack of windows the pad, row taps and keys open and close
-- as the game's would (a frame late), holds that say yes, a clock the check moves.
--   build/luajit tools/fullui_preview/check_drive.lua kraken-ui/ashita
local stage = arg[1] or 'kraken-ui/ashita';
package.path = stage .. '/addons/libs/?.lua;' .. package.path;
local ok_n, fails = 0, 0;
local function check(c, what) if (c) then ok_n = ok_n + 1; else fails = fails + 1; print('FAIL: ' .. what); end end

-------------------------------------------------------------------------------- the fake game
local clock = 0;
local CAPS = {
    menuwind = { 'Status', 'Equipment', 'Magic', 'Items', 'Abilities', 'Party', 'Trade', 'Search', 'Linkshell', 'Synthesis', 'Region Info', 'Map' },
    socialme = { 'Missions', 'Quests', 'Key Items', 'View House', 'Bazaar', 'Macros', 'Config' },
    inventor = { 'Crab Meat', 'Potion', 'Hi-Potion' },
    iuse = { 'Use', 'Drop' }, itmsortw = { 'Auto', 'Manual', 'Switch' }, sortyn = { 'Yes', 'No' }, dropyn = { 'Yes', 'No' },
};
-- what a row opens (window > caption > child), and the keys / pad
local OPENS = { menuwind = { Items = 'inventor', Equipment = 'equip', Magic = 'mgcmenu', Party = 'party1' },
    socialme = { Missions = 'missionm' }, inventor = { ['Potion'] = 'iuse', ['Crab Meat'] = 'iuse' },
    iuse = { Drop = 'dropyn' }, itmsortw = { Auto = 'sortyn' } };
local game = { stack = {}, queue = {}, held = {}, own = nil, pad_ok = true, right_opens = 'socialme', window_opens = 'itmsortw',
    shown = nil, cursor = {}, log = {}, pads = 0 };
local function top() return game.stack[#game.stack] or ''; end
local function later(f) game.queue[#game.queue + 1] = f; end
local function frame()   -- the game's frame: what was asked last frame happens now
    local q = game.queue; game.queue = {};
    for _, f in ipairs(q) do f(); end
end
local function push(n) game.stack[#game.stack + 1] = n; game.cursor[n] = 1; end
xi = { clock = function () return clock; end, log = function (s) game.log[#game.log + 1] = s; end, info = { root = '/tmp/' },
    ui = {
        pad = function (k)
            game.pads = game.pads + 1;
            if (not game.pad_ok) then return false; end
            if (k == 'menu' and top() == '') then later(function () push('menuwind'); end); end
            if (k == 'window' and top() == 'inventor' and game.window_opens) then later(function () push(game.window_opens); end); end
            return true;
        end,
        fingers = function () return game.fingers or 0; end,
        press = function (k)
            later(function ()
                if (k == 'escape') then table.remove(game.stack);
                elseif (k == 'right' and top() == 'menuwind' and game.right_opens) then game.stack[#game.stack] = game.right_opens;
                elseif (k == 'down') then game.cursor[top()] = (game.cursor[top()] or 1) + 1;
                elseif (k == 'enter') then local f = top(); local c = (CAPS[f] or {})[game.cursor[f] or 1]; local to = OPENS[f] and OPENS[f][c]; if (to) then push(to); end end
            end);
        end,
        row_tap = function (from, item, only)
            if (top() ~= from) then return false; end
            later(function () game.cursor[from] = item; if (not only) then local c = (CAPS[from] or {})[item]; local to = OPENS[from] and OPENS[from][c]; if (to) then push(to); end end end);
            return true;
        end,
        pick = function (item) local f = top(); later(function () local c = (CAPS[f] or {})[item]; local to = OPENS[f] and OPENS[f][c];
            if (c == 'Yes') then game.stack = {}; game.done = f; elseif (to) then push(to); end end); return true; end,
        hold = function (n, s) if (s and s > 0) then game.held[n] = true; else game.held[n] = nil; end return true; end,
        own = function (n) game.own = n; return true; end,
        items = function ()
            local f = top();
            if (f == '') then return { name = '' }; end
            local t = { name = 'menu    ' .. f };
            for i, c in ipairs(CAPS[f] or {}) do t[i] = { item = i, cap = c, cursor = (game.cursor[f] == i) }; end
            if (f == 'dropyn') then t.question = 'Drop the Potion?'; end
            return t;
        end,
        windows = function () local l = {}; for _, n in ipairs(game.stack) do l[#l + 1] = { name = 'menu    ' .. n }; end return l; end,
        lifted = function () return 0, 0, 0, 0, 0, top(), nil; end,
        game_shown = function () if (game.shown) then return game.shown, top(); end return nil; end,
    } };
local function run(seconds, step)
    local t_end = clock + seconds;
    while (clock < t_end) do clock = clock + 1 / 30; frame(); step(); end
end

-------------------------------------------------------------------------------- the driver
local FB = require('xi_ui_fallback');
local lines = {};
FB.sim = { write = function (l) lines[#lines + 1] = l; end };
local D = require('xi_ui_drive');
D.enabled = true;   -- (r17h) the master switch on for the check (/fullui drive on)
check(D.available(), 'available with pad, row_tap, items, hold, press');
local p = D.plan('', 'inventor');
check(p and #p == 2 and p[1].pad == 'menu' and p[2].tap == 'Items', 'plan: pad menu, then Items');
check(D.plan('', 'missionm') and #D.plan('', 'missionm') == 3, 'plan to Missions through the second page');
check(D.plan('', 'nosuch') == nil, 'no plan to an unknown window');
check(D.plan('inventor', 'itmsortw') and #D.plan('inventor', 'itmsortw') == 1, 'plan from the Items window to its sort menu');

-- 1: Items as the game's own
local done_ok;
check(D.open('inventor', { own = true, done = function (ok) done_ok = ok; end }) == true, 'open inventor starts');
run(4, D.step);
check(done_ok == true and top() == 'inventor' and game.own == 'inventor', 'inventor reached, shown as the game\'s own');
check(next(game.held) == nil, 'every hold given back');
check(game.stack[1] == 'menuwind', 'reached through the main menu (a player\'s way)');

-- 2: another window open: refused, nothing pressed
local pads = game.pads;
game.stack = { 'rem4li2' };
local started, why = D.open('equip');
check(started == false and why:find('another game window', 1, true) and game.pads == pads, 'a talk window in front: not driven');
game.stack = {};

-- 3: a guessed edge that is wrong: the window that came is learned, the drive escapes what it opened
game.right_opens = 'synthesi';
done_ok = nil;
D.open('missionm', { done = function (ok) done_ok = ok; end });
run(5, D.step);
-- (r17h) a window the drive did not expect may be the game's own (a trade request, an NPC): stopped with it showing,
-- never Escaped, never learned
check(done_ok == false and top() == 'synthesi', 'wrong guess: stopped with the unexpected window showing, no Escape');
local learned = false;
for _, e in ipairs(D.EDGES.menuwind) do if (e.to == 'synthesi' and e.seen) then learned = true; end end
check(not learned, 'an unexpected window is not learned as an edge');
local drive_rec = false;
for _, l in ipairs(lines) do if (l:find('"kind":"drive"', 1, true) and l:find('"name":"missionm"', 1, true)) then drive_rec = true; end end
check(drive_rec, 'the failed drive is in the fallback log');
game.right_opens = 'socialme';
game.stack = {};

-- (r17h) the player's finger on the controls mid-drive: stopped at once, nothing more pressed (not even Escape)
done_ok = nil;
D.open('inventor', { done = function (ok, w) done_ok = ok; why = w; end });
run(0.1, D.step);
game.fingers = 1;
local pads_f, keys_f = game.pads, #game.log;
run(3, D.step);
check(done_ok == false and tostring(why):find('finger', 1, true) and game.pads == pads_f and D.cur == nil, 'a finger on the controls: stopped (' .. tostring(why) .. ')');
check(next(game.held) == nil, 'a finger on the controls: no hold left');
game.fingers = nil; game.stack = {};

-- 4: the pad cannot be pressed: fails fast, nothing left held
game.pad_ok = false;
done_ok = nil;
D.open('equip', { done = function (ok, w) done_ok = ok; why = w; end });
run(1, D.step);
check(done_ok == false and tostring(why):find('pad', 1, true), 'no pad: failed at once (' .. tostring(why) .. ')');
check(next(game.held) == nil, 'no pad: no hold left');
game.pad_ok = true;

-- 5: a step that never answers: the step's wait, then failed
OPENS.menuwind.Equipment = nil;
done_ok = nil;
local t0 = clock;
D.open('equip', { done = function (ok) done_ok = ok; end });
run(5, D.step);
check(done_ok == false and clock - t0 >= D.STEP_WAIT and top() == '', 'a window that never opens: failed after the wait, backed out');
OPENS.menuwind.Equipment = 'equip';

-- 6: learning by watching the player: Party opened from the main menu
game.stack = {}; D.watch = { front = '' };
local function obs() D.observe((function () local l = {}; for _, n in ipairs(game.stack) do l[#l + 1] = n; end return l; end)()); end
push('menuwind'); run(0.3, obs);
game.cursor.menuwind = 6; run(0.3, obs);
push('party1'); run(0.3, obs);
check(D.plan('', 'party1') and #D.plan('', 'party1') == 2 and D.plan('', 'party1')[2].tap == 'Party', 'the player\'s own way to Party learned');
game.stack = {};

-------------------------------------------------------------------------------- the telemetry
lines = {};
game.stack = { 'loot' }; game.shown = 'raw';
run(1.0, function () FB.tick({ zone = function () return 'Port Jeuno'; end }); end);
game.stack = {}; game.shown = nil;
run(0.2, function () FB.tick({}); end);
check(#lines == 1 and lines[1]:find('"kind":"window"', 1, true) and lines[1]:find('"name":"loot"', 1, true) and lines[1]:find('"level":"raw"', 1, true)
    and lines[1]:find('"zone":"Port Jeuno"', 1, true) and lines[1]:find('"dur":1', 1, true), 'a raw window episode, one line: ' .. tostring(lines[1]));
-- a flash shorter than MIN_S is not one
lines = {};
game.stack = { 'query' }; game.shown = 'lifted';
run(0.1, function () FB.tick({}); end);
game.stack = {}; game.shown = nil; run(0.1, function () FB.tick({}); end);
check(#lines == 0, 'a flash is not an episode');
-- origin: ours, when a page asked for it just before
lines = {};
FB.mark('ours', 'equip');
game.stack = { 'equip' }; game.shown = 'raw';
run(0.5, function () FB.tick({}); end);
game.stack = {}; game.shown = nil; run(0.1, function () FB.tick({}); end);
check(lines[1] and lines[1]:find('"origin":"ours"', 1, true), 'origin ours: ' .. tostring(lines[1]));
check(FB.json({ a = 'x"y\n', b = { 'p', 'q' }, c = 1.5 }) == '{"a":"x\\"y\\n","b":["p","q"],"c":1.50}', 'json: ' .. FB.json({ a = 'x"y\n', b = { 'p', 'q' }, c = 1.5 }));

-------------------------------------------------------------------------------- the Items drives
package.preload['imgui'] = package.preload['imgui'] or function ()   -- (the page library's drawing: never run here)
    return setmetatable({}, { __index = function () return function () return 0; end; end });
end;
local okK, errK = pcall(require, 'xi_ui_ios');
if (not okK) then print('(xi_ui_ios not loaded here: ' .. tostring(errK) .. ')'); end
if (okK) then
    -- (the page library: the Bags module loads under the fake host; its drawing is not run here)
    local okB, Bags = pcall(require, 'xi_ui_bags');
    if (okB and Bags and Bags.drive_start) then
        check(Bags.drives() == true, 'Bags drives again where the driver can');
        game.stack = {}; game.held = {}; game.done = nil;
        Bags.drive_start('sort', { bag = 0, name = 'Inventory' });
        run(8, function () Bags.step(clock); if (D.busy()) then D.step(); end end);
        check(game.done == 'sortyn', 'Sort: main menu, Items, its options, Auto, Yes (' .. tostring(Bags.notice and Bags.notice.text) .. ')');
        check(next(game.held) == nil and top() == '', 'Sort: every hold back, nothing left open');
    else print('(Bags not loaded here: ' .. tostring(Bags) .. ')'); end
end

print(('check_drive: %d ok, %d failed'):format(ok_n, fails));
os.exit(fails == 0 and 0 or 1);
