-- check_macro.lua (pg-macro): the Macros page's reader, its runner's pacing and its rows (xi_pg_macro).
--   build/luajit tools/fullui_preview/check_macro.lua
-- A macro file made here byte by byte in the layout host/touch.c reads (24 + 20 x 380); the runner with a fake clock:
-- one line a step, P.GAP apart, /wait honoured, nothing before the tap; the degrade view with no files.
package.path = 'kraken-ui/ashita/addons/libs/?.lua;' .. package.path;
package.preload.imgui = function ()
    return setmetatable({}, { __index = function () return function () return 0, 0; end; end });
end
local P = require('xi_pg_macro');
local bad, checks = 0, 0;
local function ok(c, what) checks = checks + 1; if (not c) then bad = bad + 1; print('FAIL ' .. what); end end

-- a set file: macro m (0-based) gets lines and a name
local function pad(s, n) s = s or ''; return s:sub(1, n) .. ('\0'):rep(n - math.min(#s, n)); end
local function mcr(macs)
    local parts = { ('\0'):rep(24) };
    for m = 1, 20 do
        local mac = macs[m] or {};
        parts[#parts + 1] = ('\0'):rep(4);
        for l = 1, 6 do parts[#parts + 1] = pad((mac.lines or {})[l], 61); end
        parts[#parts + 1] = pad(mac.name, 9) .. '\0';
    end
    return table.concat(parts);
end
local bytes = mcr({
    [1] = { name = 'Cure4', lines = { '/ma "Cure IV" <stpc>' } },
    [2] = { name = 'Pull', lines = { '/ja "Provoke" <t>', '/wait 2', '/ma "Flash" <t>' } },
    [3] = { name = 'AT', lines = { '/p \253\2\2\1\5\253 on <t>' } },
    [4] = { name = 'Talk', lines = { 'hello all' } },
    [5] = { name = 'Shout', lines = { '/sh selling' } },
    [11] = { lines = { '/heal' } },   -- a macro with no name: listed, not tappable
});
ok(#bytes == P.MCR_SIZE, 'the test file is the real size (' .. #bytes .. ')');
local set = P.parse(bytes);
ok(set and #set == 20, '20 macros a set');
ok(set[1].name == 'Cure4' and set[1].lines[1] == '/ma "Cure IV" <stpc>' and #set[1].lines == 1, 'name and line read');
ok(#set[2].lines == 3 and set[2].lines[2] == '/wait 2', 'empty lines dropped, order kept');
ok(set[3].readable == false and P.why_not(set[3]) ~= nil, 'auto-translate bytes: not run from here');
ok(P.why_not(set[4]) == 'a line of plain text', 'plain text (would be said aloud): not run');
ok(P.why_not(set[5]) == 'a line said aloud', '/sh: not run');
ok(P.why_not(set[1]) == nil and P.why_not(set[2]) == nil, 'command macros run');
ok(P.why_not(set[6]) == 'empty', 'an empty slot');
ok(P.parse(bytes:sub(1, 7000)) == nil and P.parse(nil) == nil, 'a short file is not a macro file');
ok(P.file_of(1, 1) == 'mcr.dat' and P.file_of(1, 2) == 'mcr1.dat' and P.file_of(2, 1) == 'mcr10.dat' and P.file_of(20, 10) == 'mcr199.dat', 'file names');
ok(P.parse_titles(('\0'):rep(24) .. pad('Healer', 16) .. ('\0'):rep(19 * 16))[1] == 'Healer', 'a book name (the GUESSed mcr.ttl layout)');
ok(P.parse_titles('short') == nil, 'a title file of another size: Book N');

-- the plan: the set first, then the lines
local plan = P.plan(3, 7, set[2]);
ok(plan[1] == '/macro book 3' and plan[2] == '/macro set 7' and plan[3] == '/ja "Provoke" <t>' and #plan == 5, 'book, set, then the lines');
ok(#P.plan(3, 7, nil) == 2, 'a set alone: two lines');

-- the runner: one line a step, GAP apart, /wait holds
local sent = {};
P.send = function (l) sent[#sent + 1] = l; end
P.start(plan, 'Pull', 100);
ok(#sent == 1 and sent[1] == '/macro book 3', 'one line at the tap, not a burst');
ok(P.tick(100.1) == 'waiting' and #sent == 1, 'nothing before GAP');
P.tick(100 + P.GAP); ok(#sent == 2, 'the next after GAP');
P.tick(100 + 2 * P.GAP); ok(#sent == 3 and sent[3] == '/ja "Provoke" <t>', 'then the macro');
P.tick(100 + 3 * P.GAP);   -- the /wait 2 line: nothing sent
ok(#sent == 3 and P.run ~= nil, '/wait sends nothing');
P.tick(100 + 3 * P.GAP + 1.5); ok(#sent == 3, '/wait 2 still holding');
ok(P.tick(100 + 3 * P.GAP + 2.01) == 'done' and #sent == 4 and sent[4] == '/ma "Flash" <t>' and P.run == nil, 'after the wait, the last line; done');
ok(P.tick(200) == nil and #sent == 4, 'nothing after done (no auto-run)');
sent = {};
P.start({ '/a', '/wait 99', '/b' }, 'x', 0);
P.tick(0.7); P.tick(31);
ok(#sent == 2, 'a wait is at most 30 s');
P.start({ '/a', '/b' }, 'x', 0); P.stop(); P.tick(5);
ok(#sent == 3, 'Stop stops the rest');

-- the rows: no files -> the degrade view (books, the game's window), no macro rows
P.reset_files();
P.view = 'books';
local secs = P.sections({});
ok(#secs[1].rows == 20 and secs[1].rows[1].title == 'Book 1' and secs[1].footer ~= nil, 'no files: 20 books, a footer says why');
local edit = false; for _, s in ipairs(secs) do for _, r in ipairs(s.rows) do if (r.edit) then edit = true; end end end
ok(edit, 'the game\'s Macros window offered');
P.book, P.set, P.view = 2, 3, 'set';
secs = P.sections({});
ok(secs[1].rows[1].use and #secs == 1, 'no files: a set is "Use this set" only');
-- with the file: macro rows, named ones tappable, an unnamed one not
P.load_set = function () return set; end
secs = P.sections({});
local by = {};
for _, s in ipairs(secs) do for _, r in ipairs(s.rows) do if (r.n) then by[r.n] = r; end end end
ok(by[1] and by[1].key == 'mac:1' and by[1].why == nil, 'Cure4: a named, runnable row');
ok(by[3] and by[3].why ~= nil and by[3].sub:find('press on the pad'), 'AT: listed, sends the set only');
ok(by[11] and by[11].key == nil, 'a macro with no name: not tappable');
ok(by[6] == nil, 'an empty slot is not listed');
ok(P.spec({}).title == 'Set 3' and P.spec({}).back == 'Book 2', 'the title bar: Set 3, back to its book');

-- the page never sends a packet and never opens a game window but through ctx.open_menu
local src = io.open('kraken-ui/ashita/addons/libs/xi_pg_macro.lua'):read('*a');
ok(not src:find('menu_open', 1, true), 'no xi.ui.menu_open');
ok(not src:find('Packet', 1, true), 'no packets');

print(('check_macro: %d checks, %d failed'):format(checks, bad));
os.exit(bad == 0 and 0 or 1);
