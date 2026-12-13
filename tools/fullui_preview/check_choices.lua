-- check_choices.lua - (fullui-choices) xi_ui_choices: the text of each option, when a menu is ours, and the walk to an
-- option off the game's window (Down / Up only once the cursor moved, Enter on it, given up after 3 s).
--   build/luajit tools/fullui_preview/check_choices.lua kraken-ui/ashita
local stage = arg[1] or 'kraken-ui/ashita';
package.path = stage .. '/addons/libs/?.lua;' .. package.path;
local C = require('xi_ui_choices');
local ok, fails = 0, 0;
local function check(c, what) if (c) then ok = ok + 1; else fails = fails + 1; print('FAIL: ' .. what); end end
local NINE = {};
for i = 1, 9 do NINE[i] = { text = 'Option ' .. i, known = true }; end
local m = { title = 'Please select a category.', first = 2, cursor = 3, options = NINE };
local rows = { { item = 0, text = 'Option 2' }, { item = 1, text = 'Option 3' }, { item = 2, text = 'Option 4' } };
check(C.complete(m, rows), 'every option known: ours');
local hp = { title = 'Teleport where?', first = 1, cursor = 1, options = { { text = 'Nowhere.', known = true }, { text = 'Home Point #1 \1.', known = false },
    { text = 'Home Point #2 \1.', known = false } } };
check(C.complete(hp, { { item = 0, text = 'Nowhere.' }, { item = 1, text = 'Home Point #1 (M).' }, { item = 2, text = 'Home Point #2 (A).' } }), 'unknown options read on screen: ours');
check(C.text(hp, 2, { {}, { text = 'Home Point #1 (M).' } }) == 'Home Point #1 (M).', 'the letters read stand for an option the event fills');
check(not C.complete(hp, { { item = 0, text = 'Nowhere.' }, { item = 1, text = 'Home Point #1 (M\239\191\189' }, {} }), 'a letter not read: not ours');
check(not C.complete(nil, rows), 'no menu: not ours');
local t = C.items(m, rows, 'menu    query');
check(#t == 9 and t[3].cursor and t[3].cap == 'Option 3' and t.question == m.title, 'the generic list made of the whole menu');
-- the walk: option 7 from the cursor on 3
local keys, picks, logs = {}, {}, {};
local now = 0;
local env = { now = 0, rows = rows, press = function (k) keys[#keys + 1] = k; end, pick = function (i) picks[#picks + 1] = i; end, flog = function (s) logs[#logs + 1] = s; end };
C.sim = m;
C.choose(7, env);
check(#keys == 1 and keys[1] == 'down', 'option 7: Down first');
env.now = 0.05; C.step(env);
check(#keys == 1, 'no second key before the cursor moved');
env.now = 0.2; m.cursor = 4; C.step(env);
check(#keys == 2 and keys[2] == 'down', 'the cursor moved: Down again');
env.now = 0.25; C.step(env);
check(#keys == 2, 'a key at most every 0.12 s');
-- (r17h) the window scrolls with the cursor (it the last row): option 7 shows on row 3 once the cursor is on it
for c = 5, 7 do env.now = env.now + 0.2; m.cursor = c; m.first = c - 2; C.step(env); end
check(C.walk == nil and #picks == 1 and picks[1] == 2, 'option 7 shown on row 3: picked there (' .. table.concat(keys, ' ') .. ')');
local en = 0; for _, k in ipairs(keys) do if (k == 'enter') then en = en + 1; end end
check(en == 0, 'never Enter: the choice is the instance-bound pick');
m.first = 2;
-- shown in the window: its row picked at once
m.cursor = 3;
keys, picks = {}, {};
env.now = 10; C.choose(4, env);
check(#picks == 1 and picks[1] == 2 and #keys == 0 and C.walk == nil, 'option 4 on row 3: picked (item 2)');
-- up
keys = {};
env.now = 20; m.first = 4; m.cursor = 5; rows = { { item = 0 }, { item = 1 }, { item = 2 } }; env.rows = rows;
C.choose(1, env);
check(keys[1] == 'up', 'option 1 above: Up');
-- a cursor that never moves: given up after 3 s, nothing chosen
for i = 1, 40 do env.now = 20 + i * 0.1; C.step(env); end
check(C.walk == nil, 'stuck: given up');
local enters = 0; for _, k in ipairs(keys) do if (k == 'enter') then enters = enters + 1; end end
check(enters == 0, 'stuck: never Enter');
check(#keys <= 10, 'stuck: a key only once it moved or 0.35 s passed (' .. #keys .. ' keys)');
-- the menu gone mid-walk: stopped
C.sim = m; m.cursor = 5; C.choose(1, env); C.sim = nil; C.step(env);
check(C.walk == nil, 'the menu gone: stopped');
-- (r17h) bound to the window instance: another window in front stops the walk, nothing picked
C.sim = m; m.win = 111; m.entry = 50; m.first = 2; m.cursor = 3; keys, picks = {}, {}; env.rows = { { item = 0 }, { item = 1 }, { item = 2 } };
env.now = 40; C.choose(8, env); m.win = 222; env.now = 40.5; C.step(env);
check(C.walk == nil and #picks == 0, 'another window in front: stopped, nothing picked');
m.win = 111; m.entry = 50; C.choose(8, env); m.entry = 51; env.now = 41; C.step(env);
check(C.walk == nil and #picks == 0, 'another menu in the same window: stopped');
-- (r17h) an option that spends or leaves: the first tap only arms it
local gm = { title = 'Buy a Chocobo license for 100 gil?', win = 7, entry = 9, first = 1, options = { { text = 'Yes.', known = true }, { text = 'No.', known = true } } };
check(C.confirm(gm, 1, 50) == false, 'gil: the first tap arms');
check(C.confirm(gm, 1, 51) == true, 'gil: the second tap within 4 s chooses');
check(C.confirm(gm, 1, 60) == false and C.confirm(gm, 1, 65) == false, 'gil: a second tap after 4 s arms again');
gm.win = 8; check(C.confirm(gm, 1, 65.5) == false, 'gil: armed on another window is not a confirm');
check(C.confirm(m, 3, 70) == true, 'a plain option: one tap');
print(('%d ok, %d failed'):format(ok, fails));
os.exit(fails == 0 and 0 or 1);
