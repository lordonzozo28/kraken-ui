-- check_progress_names.lua (12-11d quests): the generated quest / mission names (xi_pg_progress_names, from the game's own
-- log DATs by tools/progress_names/gen_progress_names.lua) and the Progress data read through them when the host cannot
-- open the DATs. Headless, read only. With a local install it also proves the table is the DATs' names, entry for entry.
--   build/luajit tools/fullui_preview/check_progress_names.lua [kraken-ui/ashita] ["<FINAL FANTASY XI folder>"]   (repo root)
package.path = 'kraken-ui/ashita/addons/libs/?.lua;tools/fullui_preview/?.lua;' .. package.path;
local GAME = arg[2] or ((os.getenv('HOME') or '') .. '/Git/ffxi/FINAL FANTASY XI/');
if (GAME:sub(-1) ~= '/') then GAME = GAME .. '/'; end
local bad, checks = 0, 0;
local function ok(c, what) checks = checks + 1; if (not c) then bad = bad + 1; print('FAIL ' .. what); end end

local clock = 100;
package.loaded['xi_ui_game'] = { now = function () return clock; end, key_items = function () return {}; end };
local N = require('xi_pg_progress_names');
local Q = require('xi_pg_progress_dat');
Q.path = function () return nil; end   -- (the host cannot open the files: the generated names only)
local D = require('xi_pg_progress_data');

-- 1 every log the page knows has its names, and only names
for kind, files in pairs(Q.FILES) do
    for key, fid in pairs(files) do
        ok(type(N[fid]) == 'table' and #N[fid] > 0, ('%s.%s: file %d in the table'):format(kind, key, fid));
        local L = Q.log(kind, key);
        ok(L and L.from == 'names' and #Q.entries(L) > 0, ('%s.%s read from the names (%s)'):format(kind, key, tostring(L and L.from)));
        for _, x in ipairs((L and L.list) or {}) do
            if (x.desc ~= nil) then ok(false, ('%s.%s %d has a description'):format(kind, key, x.id)); break; end
        end
    end
end

-- 2 well-known names, by the ids the server's 0x056 log uses
local function name(kind, key, id) local L = Q.log(kind, key); local x = L and L.by[id]; return x and x.name; end
local SAMPLES = {
    { 'quests', 'jeuno', 132, 'Shattering Stars' }, { 'quests', 'jeuno', 128, 'In Defiant Challenge' },
    { 'quests', 'jeuno', 27, 'The Gobbiebag Part I' }, { 'quests', 'jeuno', 92, 'Chocobo on the Loose!' },
    { 'quests', 'windurst', 26, 'Rock Racketeer' }, { 'quests', 'bastok', 60, 'Ayame and Kaede' },
    { 'quests', 'other', 106, 'An Understanding Overlord?' },
    { 'missions', 'sandoria', 0, 'Smash the Orcish Scouts' }, { 'missions', 'sandoria', 15, 'The Shadow Lord' },
    { 'missions', 'bastok', 0, 'The Zeruhn Report' }, { 'missions', 'windurst', 15, 'The Shadow Awaits' },
    { 'missions', 'zilart', 4, 'Welcome t\'Norg' }, { 'missions', 'promathia', 110, 'The Rites of Life' },
    { 'missions', 'adoulin', 110, 'Rumors from the West' }, { 'missions', 'rhapsodies', 140, 'The Ties That Bind' },
};
for _, s in ipairs(SAMPLES) do
    local n = name(s[1], s[2], s[3]);
    ok(n == s[4], ('%s.%s %d: %s (want %s)'):format(s[1], s[2], s[3], tostring(n), s[4]));
end
ok(Q.log('missions', 'zilart').by[1] == nil, 'Zilart 1 (a placeholder) is not named');
ok(Q.log('quests', 'outlands').by[0] == nil, '"FR Quest 0"-style placeholders are not named');
ok(Q.log('missions', 'promathia').first == 110, 'Promathia\'s first mission 110 (its chapter titles kept)');
local soa = Q.log('missions', 'adoulin').by[110];
ok(soa and soa.chapter == 'The Sacred City of Adoulin', 'Adoulin 110 under its chapter');
for id = 128, 137 do ok(name('quests', 'jeuno', id) == D.KNOWN.jeuno[id][1], 'the level-cap chain ' .. id); end

-- 3 the page's data through them: the phone's own log (the level 75 Beastmaster), every quest named, no text invented
local M = dofile('tools/fullui_preview/mock.lua');
for _, pk in ipairs(M.progress.bst_packets()) do D.on_packet('in', pk.id, pk.data); end
clock = clock + 10;
local nq, unnamed = 0, 0;
for ai in ipairs(D.AREAS) do
    for _, kind in ipairs({ 'current', 'done' }) do
        for _, q in ipairs(D.quests(ai, kind) or {}) do
            nq = nq + 1;
            if (not q.named or q.name:match('^Quest %d+$')) then unnamed = unnamed + 1; end
            ok(D.quest_desc(D.AREAS[ai], q.id) == nil, 'no quest text without the game\'s: ' .. q.name);
        end
    end
end
ok(nq > 10 and unnamed == 0, ('the Beastmaster\'s %d quests all named (%d not)'):format(nq, unnamed));
local by = {};
for _, e in ipairs(D.missions()) do by[e.key] = e; end
ok(by.zilart.name == 'Welcome t\'Norg' and by.zilart.named and by.zilart.desc == nil, 'Zilart current: named, no orders');
ok(by.windurst and by.windurst.last == 'The Shadow Awaits' and by.windurst.ndone == 12, 'Windurst: 12 done, the last named');
ok(by.promathia.state == 'begin' and by.promathia.begin == nil, 'Promathia: not begun, no "To begin" text invented');

-- 4 with a local install: the table is the DATs' own names, entry for entry
local function rd(p) local f = io.open(p, 'rb'); if (not f) then return nil; end local d = f:read('*a'); f:close(); return d; end
local tabs = {};
for r = 1, 9 do
    local v = rd(GAME .. ((r == 1) and 'VTABLE.DAT' or ('ROM%d/VTABLE%d.DAT'):format(r, r)));
    local f = rd(GAME .. ((r == 1) and 'FTABLE.DAT' or ('ROM%d/FTABLE%d.DAT'):format(r, r)));
    if (v and f) then tabs[r] = { v, f }; end
end
local install = next(tabs) ~= nil;
if (install) then
    local function install_path(id)   -- VTABLE / FTABLE as res.c's res_file_relpath reads them
        for r, t in pairs(tabs) do
            if (t[1]:byte(id + 1) == r) then
                local x = t[2]:byte(id * 2 + 1) + t[2]:byte(id * 2 + 2) * 256;
                return GAME .. ((r == 1) and 'ROM' or ('ROM' .. r)) .. ('/%d/%d.DAT'):format(math.floor(x / 128), x % 128);
            end
        end
    end
    for kind, files in pairs(Q.FILES) do
        for key in pairs(files) do
            Q.path = install_path; Q.reset();
            local F = Q.log(kind, key);
            Q.path = function () return nil; end; Q.reset();
            local G = Q.log(kind, key);
            local same = F ~= nil and G ~= nil and F.from == 'file' and G.from == 'names' and #F.list == #G.list;
            local e1, e2 = Q.entries(F), Q.entries(G);
            same = same and #e1 == #e2 and F.first == G.first;
            for i = 1, (same and #e1 or 0) do
                local x, y = e1[i], e2[i];
                if (x.id ~= y.id or x.name ~= y.name or x.header ~= y.header or x.chapter ~= y.chapter or x.depth ~= y.depth) then
                    same = false; print(('  %s.%s %d: %s / %s'):format(kind, key, x.id, x.name, y.name)); break;
                end
            end
            ok(same, ('%s.%s: the table matches the DAT (%d / %d entries)'):format(kind, key, #e1, #e2));
        end
    end
    Q.path = function () return nil; end; Q.reset();
end

print(('check_progress_names: %d checks, %d failed (%s)'):format(checks, bad, install and ('the table against the DATs at ' .. GAME) or 'no install here: the table alone'));
os.exit(bad == 0 and 0 or 1);
