-- check_pages.lua (fullui-tray): the page / slot model (xi_pages) and the search's ranking.
--   build/luajit tools/fullui_preview/check_pages.lua
package.path = 'kraken-ui/ashita/addons/libs/?.lua;' .. package.path;
local P = require('xi_pages');
local bad, checks = 0, 0;
local function ok(c, what) checks = checks + 1; if (not c) then bad = bad + 1; print('FAIL ' .. what); end end

-- a saved tray (the old favourites list) is page 1 as it was
local books = {};
local legacy = { own = true, { k = 'ma', name = 'Cure', p = 1 } };
local b = P.book(books, 'Onzozo:WHM', legacy);
ok(#b.pages == 1 and b.pages[1] == legacy and b.pages[1].name == 'Frequent', 'legacy favourites become page 1, the same table');
ok(P.add(b, 'Heals') == 2 and b.cur == 2 and b.pages[2].own == true, 'a new page is current and the player\'s (empty stays empty)');
ok(P.add(b, 'Heals') == 3 and b.pages[3].name == 'Heals 2', 'a name in use gets a number');
ok(P.move(b, 3, 1) and b.pages[1].name == 'Heals 2' and b.cur == 1 and b.pages[3].name == 'Heals', 'moving keeps the page in view');
ok(P.rename(b, 1, '  Pulls  ') and b.pages[1].name == 'Pulls', 'rename trims');
ok(not P.rename(b, 1, '   '), 'an empty name is refused');
ok(P.go(b, 0) == 3 and P.go(b, 4) == 1, 'go wraps round (a swipe)');
P.go(b, 2);
ok(P.remove(b, 1) and #b.pages == 2 and b.pages[b.cur].name == 'Frequent', 'removing another page keeps the one in view');
ok(P.remove(b, b.cur) and #b.pages == 1 and not P.remove(b, 1), 'the last page stays');
for i = 2, P.MAX_PAGES do P.add(b); end
ok(#b.pages == P.MAX_PAGES and P.add(b) == nil, 'at most MAX_PAGES pages');
local m = P.mend({ cur = 9, pages = { 'junk', { name = '' } } });
ok(#m.pages == 1 and m.pages[1].name == 'Frequent' and m.cur == 1, 'a broken book is mended, not thrown away');

-- command slots: never plain text
ok(P.cmd_slot('hello there') == nil, 'a slot line that is not a command is refused');
ok(P.cmd_slot('') == nil, 'an empty line is refused');
local s1 = P.cmd_slot('/ja "Provoke" <t>; /wait 1; /ma "Flash" <t>');
ok(s1 and s1.name == 'Provoke' and #P.lines(s1) == 3, 'a macro: three lines, named by its first action');
local s2 = P.cmd_slot('/p pull; then rest');
ok(s2 and #P.lines(s2) == 1, 'a chat line with a ; stays one line');
ok(P.cmd_slot('/heal', 'Rest').name == 'Rest', 'a label names it');
local sent, t = {}, 0;
ok(P.Run.start(P.lines(s1), function (l) sent[#sent + 1] = l; end, 0) == 'waiting' and #sent == 1, 'the macro waits at /wait');
ok(P.Run.tick(0.5) == 'waiting' and #sent == 1, 'still waiting');
ok(P.Run.tick(1.1) == 'done' and #sent == 2 and sent[2] == '/ma "Flash" <t>', 'then the rest');
local st, why = P.Run.start({ '/a', '/b' }, function (l) if (l == '/a') then error('refused'); end end, 0);
ok(st == 'failed' and tostring(why):find('line 1'), 'a refused line stops the macro (fail fast)');

-- the search's ranking
local E = { { name = 'Cure' }, { name = 'Cure IV' }, { name = 'Curaga' }, { name = 'Warp' }, { name = 'Warp II' }, { name = 'Warp Ring' },
    { name = 'Instant Warp' }, { name = 'Echo Drops' }, { name = 'Heal (rest)' } };
local r = P.search(E, 'cure 4');
ok(r[1] and r[1].name == 'Cure IV', '"cure 4" finds Cure IV first');
r = P.search(E, 'warp');
ok(r[1].name == 'Warp' and #r == 4, '"warp": Warp first, every warp found (' .. #r .. ')');
r = P.search(E, 'drops');
ok(r[1] and r[1].name == 'Echo Drops', 'a word inside the name');
ok(#P.search(E, 'zzz') == 0 and #P.search(E, '') == 0, 'nothing for nonsense or empty');
r = P.search({ { name = 'Cure' }, { name = 'Cura', rank = 30 } }, 'cur');
ok(r[1].name == 'Cura', 'rank (on a page, run lately) lifts a result');

print(('check_pages: %d checks, %d failed'):format(checks, bad));
os.exit(bad == 0 and 0 or 1);
