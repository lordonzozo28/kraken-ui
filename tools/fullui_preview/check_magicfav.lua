-- check_magicfav.lua (pg-macro): the Magic page's starred spells (xi_ui_spellfav + xi_ui_actions' Magic.rows).
--   build/luajit tools/fullui_preview/check_magicfav.lua
-- Stars are per job, kept in the float layer's cfg (spell_favs) and saved at once; the "Starred" chip comes first only
-- when the job has a star, shows every kind's starred families, and is never the default; a star never casts.
package.path = 'kraken-ui/ashita/addons/libs/?.lua;' .. package.path;
package.preload.imgui = function ()
    return setmetatable({}, { __index = function () return function () return 0, 0; end; end });
end
bit = bit or require('bit');
local bad, checks = 0, 0;
local function ok(c, what) checks = checks + 1; if (not c) then bad = bad + 1; print('FAIL ' .. what); end end

-- the float layer as the stars see it: its cfg and its save
local saves = 0;
package.loaded['xi_ui_float'] = { cfg = { spell_favs = {} }, ctx = {}, save = function () saves = saves + 1; end };
local G = require('xi_ui_game');
G.player = function () return { job = G._job or 'WHM', mp = 500 }; end
local SF = require('xi_ui_spellfav');
local A = require('xi_ui_actions');

G._job = 'WHM';
ok(SF.count() == 0 and not SF.is('Cure'), 'nothing starred at first');
ok(SF.toggle('Cure') == true and SF.is('Cure') and saves == 1, 'a star: on, saved at once');
local F = package.loaded['xi_ui_float'];
ok(F.cfg.spell_favs.WHM and F.cfg.spell_favs.WHM.Cure == true, 'kept in F.cfg.spell_favs[job]');
G._job = 'BLM';
ok(not SF.is('Cure') and SF.count() == 0, 'another job: its own stars');
G._job = 'WHM';
ok(SF.toggle('Cure') == false and not SF.is('Cure') and saves == 2, 'again: off, saved');

-- the Magic page's rows with the spells stubbed (kind 1 White, kind 2 Black)
local SP = { [1] = { { id = 1, name = 'Cure', mp = 8, targets = 63, element = 6 }, { id = 2, name = 'Cure II', mp = 24, targets = 63, element = 6 },
    { id = 3, name = 'Protect', mp = 9, targets = 5, element = 6 } }, [2] = { { id = 10, name = 'Stone', mp = 4, targets = 32, element = 3 } } };
A.spells = function () return SP; end
A.spell_recast = function () return 0; end
A.Magic.kind = nil;
local kinds, sel, secs = A.Magic.rows({});
ok(#kinds == 2 and kinds[sel].id == 1, 'no stars: no Starred chip, White first');
SF.toggle('Cure'); SF.toggle('Stone');
kinds, sel, secs = A.Magic.rows({});
ok(#kinds == 3 and kinds[1].id == 'fav' and kinds[1].label == 'Starred' and kinds[1].count == 2, 'stars: the Starred chip first, its count');
ok(kinds[sel].id == 1, 'the Starred chip is not the default');
local found = {};
for _, s in ipairs(secs) do for _, r in ipairs(s.rows) do found[r.key] = r; end end
ok(found.Cure and found.Cure.fav == true and found.Protect and found.Protect.fav == false, 'a starred row is marked, the others not');
A.Magic.kind = 'fav';
kinds, sel, secs = A.Magic.rows({});
found = {};
for _, s in ipairs(secs) do for _, r in ipairs(s.rows) do found[r.key] = r; end end
ok(kinds[sel].id == 'fav' and found.Cure and found.Stone and not found.Protect, 'Starred: every kind\'s starred families only');
ok(found.Cure.spell.name == 'Cure II', 'a starred family casts its best tier, as anywhere');
SF.toggle('Cure'); SF.toggle('Stone');
kinds, sel = A.Magic.rows({});
ok(A.Magic.kind == nil and kinds[sel].id == 1, 'the last star off: back to the first kind');

-- a star never casts: the source orders the star before the cast
local src = io.open('kraken-ui/ashita/addons/libs/xi_ui_actions.lua'):read('*a');
local si, ci = src:find('if (Magic.star) then', 1, true), src:find('if (Magic.cast) then remember', 1, true);
ok(si and ci and si < ci and src:find('Magic.star = f.name; Magic.cast = nil;', 1, true), 'the star is handled first and returns');

print(('check_magicfav: %d checks, %d failed'):format(checks, bad));
os.exit(bad == 0 and 0 or 1);
