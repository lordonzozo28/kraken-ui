-- check_progress_dat.lua (r17n missions): the Progress page's names and texts read from the game's OWN quest / mission
-- log DATs (xi_pg_progress_dat), against a local install, with the phone's own 0x056 bytes (the level 75 Beastmaster,
-- r17m host64.log). Headless, read only. No install here: says so and passes (the previews' fixture covers the page).
--   build/luajit tools/fullui_preview/check_progress_dat.lua [kraken-ui/ashita] ["<FINAL FANTASY XI folder>"]   (repo root)
package.path = 'kraken-ui/ashita/addons/libs/?.lua;tools/fullui_preview/?.lua;' .. package.path;
local GAME = arg[2] or ((os.getenv('HOME') or '') .. '/Git/ffxi/FINAL FANTASY XI/');
if (GAME:sub(-1) ~= '/') then GAME = GAME .. '/'; end
local function rd(p) local f = io.open(p, 'rb'); if (not f) then return nil; end local d = f:read('*a'); f:close(); return d; end
local tabs = {};
for r = 1, 9 do
    local v = rd(GAME .. ((r == 1) and 'VTABLE.DAT' or ('ROM%d/VTABLE%d.DAT'):format(r, r)));
    local f = rd(GAME .. ((r == 1) and 'FTABLE.DAT' or ('ROM%d/FTABLE%d.DAT'):format(r, r)));
    if (v and f) then tabs[r] = { v, f }; end
end
if (next(tabs) == nil) then print('check_progress_dat: no game install at ' .. GAME .. ': skipped (pass)'); os.exit(0); end

local clock = 100;
package.loaded['xi_ui_game'] = { now = function () return clock; end, key_items = function () return {}; end };
local Q = require('xi_pg_progress_dat');
Q.path = function (id)   -- VTABLE / FTABLE as res.c's res_file_relpath reads them
    for r, t in pairs(tabs) do
        if (t[1]:byte(id + 1) == r) then
            local x = t[2]:byte(id * 2 + 1) + t[2]:byte(id * 2 + 2) * 256;
            return GAME .. ((r == 1) and 'ROM' or ('ROM' .. r)) .. ('/%d/%d.DAT'):format(math.floor(x / 128), x % 128);
        end
    end
    return nil;
end
local D = require('xi_pg_progress_data');
local bad, checks = 0, 0;
local function ok(c, what) checks = checks + 1; if (not c) then bad = bad + 1; print('FAIL ' .. what); end end

-- 1 every log file reads, and the entries the page leans on are the game's
for kind, files in pairs(Q.FILES) do
    for key in pairs(files) do
        local L = Q.log(kind, key);
        ok(L ~= nil and #Q.entries(L) > 0, kind .. '.' .. key .. ' reads (' .. tostring(L and #L.list) .. ' entries)');
    end
end
local function name(kind, key, id) local L = Q.log(kind, key); local x = L and L.by[id]; return x and x.name; end
ok(name('missions', 'zilart', 4) == 'Welcome t\'Norg', 'Zilart 4: ' .. tostring(name('missions', 'zilart', 4)));
ok(Q.log('missions', 'zilart').by[1] == nil, 'Zilart 1 (a placeholder) is not shown');
ok(name('missions', 'windurst', 15) == 'The Shadow Awaits', 'Windurst 15');
ok(name('missions', 'promathia', 110) == 'The Rites of Life', 'Promathia 110');
ok(Q.log('missions', 'promathia').first == 110, 'Promathia\'s first mission id 110 (101 is its chapter title)');
local soa = Q.log('missions', 'adoulin').by[110];
ok(soa and soa.name == 'Rumors from the West' and soa.chapter == 'The Sacred City of Adoulin', 'Adoulin 110: the mission, not its chapter title');
ok(name('missions', 'rhapsodies', 140) == 'The Ties That Bind', 'Rhapsodies 140');
for _, k in ipairs({ 'zilart', 'promathia', 'acp', 'asa', 'adoulin', 'rhapsodies' }) do
    local b = Q.log('missions', k).begin;
    ok(b and b.desc and b.desc:find('Tales\' Beginning', 1, true), k .. ': the game\'s own "To begin" text');
end
local cap = Q.log('quests', 'jeuno').by[132];
ok(cap and cap.name == 'Shattering Stars' and cap.desc:find('Maat', 1, true), 'Jeuno 132: Shattering Stars and its client');
ok(name('quests', 'other', 106) == 'An Understanding Overlord?', 'the "+" mark off a name');
ok(Q.log('quests', 'outlands').by[0] == nil, '"FR Quest 0"-style placeholders are not shown');
local p = Q.paragraphs(cap.desc);
ok(p[1]:find('^Client: Maat') and p[2] == 'Summary:' and #p == 3, 'the game\'s lines joined into paragraphs');
for id = 128, 137 do ok(name('quests', 'jeuno', id) == D.KNOWN.jeuno[id][1], 'the level-cap chain\'s ids: ' .. id .. ' ' .. tostring(name('quests', 'jeuno', id))); end

-- 2 the phone's own log, as the page reads it
local M = dofile('tools/fullui_preview/mock.lua');
for _, pk in ipairs(M.progress.bst_packets()) do D.on_packet('in', pk.id, pk.data); end
clock = clock + 10;
ok(D.missions_known() and D.quests_known(), 'the log reads as whole once the burst is over');
local by = {};
for _, e in ipairs(D.missions()) do by[e.key] = e; end
local w = by.windurst;
ok(w and w.label == 'Windurst missions' and w.state == 'none' and w.ndone == 12 and w.last == 'The Shadow Awaits',
    ('the nation: %s %s %s %s'):format(tostring(w and w.label), tostring(w and w.state), tostring(w and w.ndone), tostring(w and w.last)));
ok(by.zilart.state == 'current' and by.zilart.name == 'Welcome t\'Norg' and by.zilart.ndone == 1 and by.zilart.desc ~= nil, 'Zilart: current, its orders, 1 done');
ok(by.promathia.state == 'begin' and by.promathia.begin:find('Delkfutt', 1, true), 'Promathia 0: not begun, the game\'s note');
ok(by.acp.state == 'begin' and by.asa.state == 'begin', 'ACP / ASA 0: their title entries: not begun');
ok(by.adoulin.state == 'current' and by.adoulin.name == 'Rumors from the West', 'Adoulin 110');
ok(by.rhapsodies.state == 'current' and by.rhapsodies.name == 'The Ties That Bind' and by.rhapsodies.chapter:find('^Chapter One'), 'Rhapsodies 140');
local cur, done = {}, {};
for ai in ipairs(D.AREAS) do
    for _, q in ipairs(D.quests(ai, 'current') or {}) do cur[q.name] = q.named; end
    for _, q in ipairs(D.quests(ai, 'done') or {}) do done[q.name] = q.named; end
end
for _, n in ipairs({ 'The Gobbiebag Part I', 'Chocobo on the Loose!', 'An Explorer\'s Footsteps', 'An Understanding Overlord?', 'The Truth Beckons', 'Trust: San d\'Oria' }) do
    ok(cur[n] == true, 'current quest: ' .. n);
end
for _, n in ipairs({ 'Path of the Beastmaster', 'Wings of Gold', 'Shattering Stars', 'A Journey Begins', 'Records of Eminence', 'Unity Concord', 'Ayame and Kaede' }) do
    ok(done[n] == true, 'completed quest: ' .. n);
end
local nn = 0; for k, v in pairs(cur) do if (not v) then nn = nn + 1; end end for k, v in pairs(done) do if (not v) then nn = nn + 1; end end
ok(nn == 0, 'no unnamed quest (' .. nn .. ')');

-- 3 Japanese: the Japanese file of each log, its placeholders known from the English one's
Q.force_lang = 'ja'; Q.reset();
local zj = Q.log('missions', 'zilart');
ok(zj and zj.by[4] and zj.by[4].name ~= 'Welcome t\'Norg' and zj.by[1] == nil, 'Japanese Zilart: 4 named in Japanese, 1 a placeholder');
local cj = Q.log('missions', 'promathia');
ok(cj and cj.begin and cj.by[110] and cj.first == 110, 'Japanese Promathia: its begin note, 110, first 110');
Q.force_lang = nil; Q.reset();

print(('check_progress_dat: %d checks, %d failed (the game\'s own log DATs at %s)'):format(checks, bad, GAME));
os.exit(bad == 0 and 0 or 1);
