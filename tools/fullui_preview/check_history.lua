-- check_history.lua (pg-macro): the History page's reader (xi_pg_history): which log lines become history, which never
-- do (the player's own lines, tells sent, chat), the gil total, the cap, the filters; nothing written to disk.
--   build/luajit tools/fullui_preview/check_history.lua
package.path = 'kraken-ui/ashita/addons/libs/?.lua;' .. package.path;
package.preload.imgui = function ()
    return setmetatable({}, { __index = function () return function () return 0, 0; end; end });
end
local Chat = require('xi_ui_chat');
local H = require('xi_pg_history');
local bad, checks = 0, 0;
local function ok(c, what) checks = checks + 1; if (not c) then bad = bad + 1; print('FAIL ' .. what); end end

-- through the real Chat.add (the entry fullui hands on), modes as the client sends them
local function line(mode, text, me) return H.on_line(Chat.add(mode, text, me or 'Onzozo', 1000)); end

ok(line(12, 'Torvin>> are you coming?') and H.events[1].kind == 'tell' and H.events[1].title == 'Torvin', 'a tell received');
ok(line(4, '>>Torvin : yes') == nil, 'a tell sent (typed by Onzozo): not kept');
ok(line(1, 'Onzozo : hello') == nil and line(9, 'Torvin : hi') == nil, 'say lines: not kept');
ok(line(5, '(Onzozo) pulling') == nil, 'own party line: not kept');
local ev = line(121, 'You obtain 120 gil.');
ok(ev and ev.kind == 'gil' and ev.amount == 120, 'gil in');
ev = line(121, 'Torvin obtains 1,200 gil.');
ok(ev and ev.kind == 'gil' and ev.amount == 0, 'another\'s gil: listed, not in your total');
ev = line(121, 'You buy a Hi-Potion for 1,500 gil.');
ok(ev and ev.kind == 'gil' and ev.amount == -1500 and ev.title == '-1,500 gil', 'gil out (a GUESSed wording)');
ok(H.gil == 120 - 1500, 'the session\'s total (' .. H.gil .. ')');
ev = line(121, 'You obtain a Crawler Calculus.');
ok(ev and ev.kind == 'loot' and ev.title == 'Crawler Calculus', 'loot, the article off');
ev = line(121, 'Torvin obtains an Eye of the Giant.');
ok(ev and ev.kind == 'loot' and ev.sub == 'Torvin obtained', 'loot by another');
ev = line(121, 'You find a Bat Wing on the Ancient Bat.');
ok(ev and ev.kind == 'loot' and ev.sub:find('Ancient Bat'), 'a find in the pool');
ev = line(36, 'You defeat the Goblin Thug.');
ok(ev and ev.kind == 'kill' and ev.title == 'Goblin Thug', 'a kill');
ev = line(36, 'Torvin defeats the Bat.');
ok(ev and ev.kind == 'kill' and ev.sub == 'by Torvin', 'a kill by another');
ev = line(36, 'The Treant falls to the ground.');
ok(ev and ev.kind == 'kill' and ev.title == 'Treant', 'falls to the ground');
ok(line(36, 'Onzozo hits the Bat for 12 points of damage.') == nil, 'a hit: not history');

local c = H.counts();
ok(c[1] == #H.events and c[2] == 1 and c[3] == 3 and c[4] == 3 and c[5] == 3, 'counts by filter (' .. table.concat(c, ',') .. ')');
H.filter = 5;
local secs, n = H.sections();
ok(n == 3 and secs[#secs].rows[1].title == 'Treant', 'Kills, newest first');
local keyed = false;
H.filter = 1;
for _, s in ipairs((H.sections())) do for _, r in ipairs(s.rows) do if (r.key ~= nil) then keyed = true; end end end
ok(not keyed, 'read only: no row takes a tap');

for i = 1, H.MAX + 20 do H.on_line({ ch = 'battle', text = 'You defeat the Bat ' .. i .. '.' }); end
ok(#H.events == H.MAX, 'at most MAX kept');
H.clear();
ok(#H.events == 0 and H.gil == 0 and H.spec({}).state == 'empty', 'empty: the frame\'s empty state');

local src = io.open('kraken-ui/ashita/addons/libs/xi_pg_history.lua'):read('*a');
ok(not src:find('io.open', 1, true) and not src:find('xi.fs', 1, true), 'nothing written: no file calls');

print(('check_history: %d checks, %d failed'):format(checks, bad));
os.exit(bad == 0 and 0 or 1);
