-- check_menugate.lua (r17n): the game's own menu with the cluster is the default for a selection menu (xi_ui_menugate).
-- Our card only for rows read strictly, the game's count, held still; once up, a failure switches ONCE to the game's
-- menu for the rest of that menu; Home Points / Survival Guides always the game's; /fullui menus native: all.
--   build/luajit tools/fullui_preview/check_menugate.lua kraken-ui/ashita
package.path = 'kraken-ui/ashita/addons/libs/?.lua;' .. package.path;
local n, fails = 0, 0;
local function check(c, what) n = n + 1; if (not c) then fails = fails + 1; print('FAIL ' .. what); else print('ok   ' .. what); end end
local CFG = {};
package.loaded['xi_ui_float'] = { cfg = CFG };
local NOTES = {};
package.loaded['xi_ui_fallback'] = { note = function (kind, name, why) NOTES[#NOTES + 1] = { kind = kind, name = name, why = why }; end };
local MG = require('xi_ui_menugate');
-- (r17o) the default is the game's own menu: the card tests below run under /fullui menus auto
CFG.menus = 'auto';
local ROWS = { 'Yes, if possible.', 'What exactly are Op Credits?', 'Not at this time.' };
local function run(key, frames, dt, rowsf, extra)
    local out, t = {}, 100;
    for i = 1, frames do out[i] = MG.decide(key, rowsf(i), 3, t, extra); t = t + dt; end
    return out;
end
local function same(i) return ROWS; end

-- stable, strict: our card after 4 frames and 0.25 s, nothing of ours before (no flash of the game's menu either)
MG.clear(); NOTES = {};
local r = run('rasdin', 20, 1 / 30, same);
check(r[1] == 'wait' and r[3] == 'wait', 'a new menu waits while it settles (' .. r[1] .. ', ' .. r[3] .. ')');
local first_card; for i, v in ipairs(r) do if (v == 'card' and not first_card) then first_card = i; end end
check(first_card ~= nil and first_card >= 8 and first_card <= 10, 'our card once held still for 0.25 s (frame ' .. tostring(first_card) .. ')');
local after = true; for i = first_card or 1, 20 do if (r[i] ~= 'card') then after = false; end end
check(after and #NOTES == 0, 'then it stays our card, nothing logged');

-- flicker while our card is up: once to the game's menu, and it stays there (no back and forth)
MG.clear(); NOTES = {};
r = run('rasdin', 40, 1 / 30, function (i) if (i == 15) then return { ROWS[1], '', ROWS[3] }; end return ROWS; end);
check(r[14] == 'card' and r[15] == 'native', 'a row lost while our card is up: the game\'s menu (' .. tostring(r[14]) .. ' -> ' .. tostring(r[15]) .. ')');
local stays = true; for i = 15, 40 do if (r[i] ~= 'native') then stays = false; end end
check(stays, 'and it stays the game\'s menu when the row reads again (one switch per menu)');
check(#NOTES == 1 and NOTES[1].kind == 'native' and NOTES[1].why:find('while our card was up', 1, true), 'one fallbacks line: ' .. tostring(NOTES[1] and NOTES[1].why));
-- rows changing under our card
MG.clear(); NOTES = {};
r = run('rasdin', 30, 1 / 30, function (i) if (i >= 20) then return { ROWS[1], ROWS[2], 'Something else.' }; end return ROWS; end);
check(r[19] == 'card' and r[20] == 'native', 'rows changing under our card: the game\'s menu');
-- a menu whose rows never settle: the game's within 1 s
MG.clear(); NOTES = {};
r = run('flick', 40, 1 / 30, function (i) return { ROWS[1], ROWS[2], (i % 2 == 0) and ROWS[3] or 'Not at this tim' }; end);
local native_at; for i, v in ipairs(r) do if (v == 'native' and not native_at) then native_at = i; end end
local never_card = true; for _, v in ipairs(r) do if (v == 'card') then never_card = false; end end
check(native_at ~= nil and native_at <= 32 and never_card, 'rows that never hold still: the game\'s menu within a second, never our card (' .. tostring(native_at) .. ')');
check(NOTES[1] and NOTES[1].why == 'its rows never held still', 'logged: ' .. tostring(NOTES[1] and NOTES[1].why));
-- unread rows, U+FFFD, "Choice N", a count mismatch, a loose row: never our card
local function never(rowsf, extra, what, want_why)
    MG.clear(); NOTES = {};
    local rr = run('m', 40, 1 / 30, rowsf, extra);
    local any = false; for _, v in ipairs(rr) do if (v == 'card') then any = true; end end
    check(not any and rr[40] == 'native' and NOTES[1] and NOTES[1].why:find(want_why, 1, true), what .. ' (' .. tostring(NOTES[1] and NOTES[1].why) .. ')');
end
never(function () return { ROWS[1], '', ROWS[3] }; end, nil, 'a row not read: the game\'s menu', 'row 2 not read');
never(function () return { ROWS[1], 'Op \239\191\189redits', ROWS[3] }; end, nil, 'a glyph not read (U+FFFD): the game\'s menu', 'row 2 not read');
never(function () return { ROWS[1], 'Choice 2', ROWS[3] }; end, nil, '"Choice N": the game\'s menu', 'row 2 not read');
never(function () return { ROWS[1], ROWS[2] }; end, nil, 'fewer rows than the game\'s: the game\'s menu', '2 rows read, the game has 3');
never(same, { loose = true }, 'a row named through other text (loose): the game\'s menu', 'loose');
-- Home Point / Survival Guide: always the game's, at once
MG.clear(); NOTES = {};
r = run('query', 3, 1 / 30, same, { always = "a Home Point: the game's own menu" });
check(r[1] == 'native' and r[3] == 'native' and NOTES[1].why:find('Home Point', 1, true), 'a Home Point: the game\'s own menu from the first frame');
-- (r17o) the default (no /fullui menus auto): every menu the game's own from the first frame, one line
for _, mode in ipairs({ 'native', false }) do
    MG.clear(); NOTES = {}; CFG.menus = mode or nil;
    r = run('rasdin', 20, 1 / 30, same);
    check(r[1] == 'native' and r[20] == 'native' and #NOTES == 1 and NOTES[1].why:find('the default', 1, true), (mode and '/fullui menus native' or 'the default') .. ': the game\'s own menu from the first frame, one fallbacks line');
end
check(MG.mode() == 'native', 'no setting saved: native');
CFG.menus = 'auto';
-- a new menu (another key) is decided afresh
MG.clear(); NOTES = {};
run('a', 40, 1 / 30, function () return { '', '', '' }; end);
r = run('b', 20, 1 / 30, same);
check(r[20] == 'card', 'the next menu is decided afresh');
-- (r17o) MG.sync: the host told once per change. Native: menu_card('') and the window handed to the game; card (auto,
-- read and still): menu_card(short), nothing handed over
local UI = { calls = {} };
UI.menu_card = function (n) UI.calls[#UI.calls + 1] = 'card:' .. n; end
local passed = {};
local function pass(n) passed[#passed + 1] = n; end
local M3 = { options = { { text = ROWS[1] }, { text = ROWS[2] }, { text = ROWS[3] } } };
CFG.menus = nil; MG.clear(); MG.card_name = nil; UI.calls = {}; passed = {};
local hw = MG.sync('menu    query', 'query', M3, UI, pass, 100, {});
check(hw == 'native' and passed[1] == 'query' and UI.calls[1] == 'card:', 'default: an NPC menu handed to the game, the host told no card (' .. tostring(UI.calls[1]) .. ')');
CFG.menus = 'auto'; MG.clear(); MG.card_name = nil; UI.calls = {}; passed = {};
local t3 = 100; for _ = 1, 12 do hw = MG.sync('menu    query', 'query', M3, UI, pass, t3, {}); t3 = t3 + 1 / 30; end
check(hw == 'card' and #passed == 0 and UI.calls[#UI.calls] == 'card:query', '/fullui menus auto, read and still: the host told our card (' .. table.concat(UI.calls, ' ') .. ')');
local nc = 0; for _, c_ in ipairs(UI.calls) do if (c_ == 'card:query') then nc = nc + 1; end end
check(nc == 1, 'told once, not every frame');
MG.clear(); MG.card_name = nil; UI.calls = {}; passed = {};
hw = MG.sync('menu    query', 'query', M3, UI, pass, 100, { always = "a Home Point: the game's own menu" });
check(hw == 'native' and passed[1] == 'query', 'a Home Point under auto: still the game\'s own');
MG.clear(); MG.card_name = nil; UI.calls = {}; passed = {};
hw = MG.sync('menu    query', 'query', nil, UI, pass, 100, {});
for _ = 1, 40 do hw = MG.sync('menu    query', 'query', nil, UI, pass, 100 + _ / 30, {}); end
check(hw == 'native', 'a menu the host named nothing of: the game\'s own');
print(('check_menugate: %d checks, %d failed'):format(n, fails));
os.exit(fails == 0 and 0 or 1);
