-- check_standing.lua (pg-status): the Standing page's cards, headless (no drawing). Values only from the game's
-- Currencies reply (0x113, the Progress reader's copy), "Not read" before it (never a number of ours), the player's
-- nation picks its Conquest Points, the interactive bits open only whitelisted game windows through ctx.open_game,
-- Back / Close always exit, nothing is sent.
--   build/luajit tools/fullui_preview/check_standing.lua      (from the repo root)
package.path = 'kraken-ui/ashita/addons/libs/?.lua;' .. package.path;
local zero = setmetatable({}, { __index = function () return 0; end });
local K = setmetatable({ C = zero, T = setmetatable({ row = 44 }, { __index = zero }), R = zero, compact = true, frame_no = 1 }, { __index = function () return function () return nil; end end });
K.tw = function (s) return #tostring(s) * 7; end
package.loaded['xi_ui_ios'] = K;
package.loaded['imgui'] = {};
local player = nil;
package.loaded['xi_ui_game'] = { player = function () return player; end, now = function () return 0; end, gil = function () return 1234; end };
local D = require('xi_pg_progress_data');
local S = require('xi_pg_standing');
local bad, checks = 0, 0;
local function ok(c, what) checks = checks + 1; if (not c) then bad = bad + 1; print('FAIL ' .. what); end end

local function blob(n, fields)
    local b = {}; for i = 1, n do b[i] = 0; end
    for _, f in ipairs(fields) do local v = f[3]; for k = 0, f[2] - 1 do b[f[1] + k + 1] = v % 256; v = math.floor(v / 256); end end
    local t = {}; for i = 1, n do t[i] = string.char(b[i]); end
    return table.concat(t);
end
local function rows_by_title(secs)
    local t = {};
    for _, s in ipairs(secs) do for _, r in ipairs(s.rows) do t[s.header .. '/' .. r.title] = r; end end
    return t;
end
local opened = {};
local ctx = { open_game = function (what, page) opened[#opened + 1] = what; end };

-- 1 nothing read: every value a placeholder, the five cards there, "Read values" offered
local b = S.build(ctx);
ok(not b.read, 'before 0x113: not read');
local heads = {};
for _, s in ipairs(b.secs) do heads[#heads + 1] = s.header; end
ok(table.concat(heads, ',') == 'Records of Eminence,Unity,Campaign,Besieged,Conquest', 'the five cards in order (' .. table.concat(heads, ',') .. ')');
for _, s in ipairs(b.secs) do
    for _, r in ipairs(s.rows) do
        ok(r.value == nil or not tostring(r.value):find('%d'), 'no number before anything is read: ' .. s.header .. '/' .. r.title .. ' = ' .. tostring(r.value));
    end
end
local R = rows_by_title(b.secs);
ok(R['Conquest/Conquest Points (Bastok)'] and R['Conquest/Conquest Points (Windurst)'], 'nation not read: all three Conquest Points, each named');
local sp = S.spec(ctx);
ok(sp.id == 'standing' and sp.title == 'Standing' and sp.back == 'Menu', 'the frame: title, Back to the Menu');
ok(sp.actions and sp.actions[1].key == 'currency' and sp.actions[2].key == 'region', 'not read: Read values, Region Info');
ok(type(sp.want_h) == 'number' and sp.want_h > 200, 'a wanted height');
ok(S.handle(ctx, { action = 'currency' }) == nil and opened[1] == 'currencies', 'Read values opens the game\'s Currencies (whitelisted "currency")');

-- 2 the reply arrives (Windurst, rank 10)
D.on_packet('in', 0x113, blob(0xF8, { { 0x04, 4, 111 }, { 0x08, 4, 222 }, { 0x0C, 4, 48210 }, { 0x74, 4, 99999 }, { 0x7C, 4, 31400 }, { 0xA4, 4, 18340 }, { 0xE4, 4, 6200 } }));
player = { nation = 'Windurst', rank = 10 };
b = S.build(ctx);
R = rows_by_title(b.secs);
ok(b.read, 'after 0x113: read');
ok(R['Records of Eminence/Sparks of Eminence'].value == '99,999', 'Sparks from 0x113 0x74');
ok(R['Unity/Unity Accolades'].value == '6,200', 'Accolades from 0xE4');
ok(R['Campaign/Allied Notes'].value == '18,340', 'Allied Notes from 0xA4');
ok(R['Besieged/Imperial Standing'].value == '31,400', 'Imperial Standing from 0x7C');
ok(R['Conquest/Conquest Points'].value == '48,210' and R['Conquest/Conquest Points (Bastok)'] == nil, 'your nation\'s Conquest Points only (Windurst, 0x0C)');
ok(R['Conquest/Nation'].value == 'Windurst' and R['Conquest/Rank'].value == '10', 'nation and rank');
ok(R['Records of Eminence/Objectives'].value == 'In the game' and R['Besieged/Al Zahbi'].value == 'In the game', 'what is not read says where it is, no number');
sp = S.spec(ctx);
ok(#sp.actions == 1 and sp.actions[1].key == 'region', 'read: only Region Info');

-- 3 taps: the Region row and the action open the whitelisted window; Back / Close exit and open nothing
opened = {};
S.want_open = R['Conquest/Region control'].open;
ok(S.handle(ctx, {}) == nil and opened[1] == 'region', 'the Region control row opens Region Info');
ok(S.handle(ctx, { action = 'region' }) == nil and opened[2] == 'region', 'the action opens Region Info');
local n = #opened;
S.want_open = 'region';
ok(S.handle(ctx, { back = true }) == 'menu' and #opened == n, 'Back goes to the Menu and opens nothing');
ok(S.handle(ctx, { close = true }) == 'close' and #opened == n, 'Close closes and opens nothing');
local rowtaps = 0;
for _, s in ipairs(b.secs) do for _, r in ipairs(s.rows) do if (r.open) then rowtaps = rowtaps + 1; ok(r.open == 'region' or r.open == 'currency', 'a row opens only a whitelisted window'); end end end
ok(rowtaps == 1, 'one tappable row (Region control)');

-- 4 no ctx.open_game (a host without it): no actions, a tap does nothing
local sp2 = S.spec({});
ok(sp2.actions == nil, 'without open_game: no action bar');
ok(S.handle({}, { action = 'region' }) == nil, 'and a stray action is harmless');

-- 5 the page never sends: no packet API is touched
local src = io.open('kraken-ui/ashita/addons/libs/xi_pg_standing.lua'):read('*a');
local code = src:gsub('%-%-%[%[.-%]%]', ''):gsub('%-%-[^\n]*', '');
ok(not code:find('AddOutgoingPacket') and not code:find('menu_open') and not code:find('G%.cmd') and not code:find('/say'), 'no packets, no menu_open, no commands');

print(('check_standing: %d checks, %d failed'):format(checks, bad));
os.exit(bad == 0 and 0 or 1);
