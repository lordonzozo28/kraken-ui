-- check_search.lua (pg-social): headless checks of the Search page (xi_pg_search), no drawing. From the repo root:
--   ~/Git/xoa-fullui/build/luajit tools/fullui_preview/check_search.lua
-- The /sea line from the filters (taps only, no field), no invented results, Players nearby from the entity table
-- (radar 'pc' rows, never the party), a person's Tell (compose prefilled), Invite (/pcmd add), Check (only in range:
-- target first, then /check <t>), names checked before any command, Back / Close.
package.path = 'kraken-ui/ashita/addons/libs/?.lua;' .. package.path;
local zero = setmetatable({}, { __index = function () return 0; end });
local K = setmetatable({ C = zero, T = zero, R = zero, compact = true, frame_no = 1 }, { __index = function () return function () return nil; end end });
K.rgba = function () return 0; end
package.loaded['xi_ui_ios'] = K;
package.loaded['imgui'] = {};
local G = require('xi_ui_game');
local clock = 1000;
G.now = function () return clock; end
local sent = {};
G.cmd = function (s) sent[#sent + 1] = s; end
local RADAR = { list = {
    { idx = 1200, name = 'Lyra', kind = 'party', dist = 3 }, { idx = 1300, name = 'Selene', kind = 'pc', dist = 7.6 },
    { idx = 210, name = 'Goblin Smithy', kind = 'mob', dist = 9 }, { idx = 1301, name = 'Bad Name; /say hi', kind = 'pc', dist = 12 },
    { idx = 1302, name = 'Torvin', kind = 'pc', dist = 30 } } };
G.radar = function () return RADAR; end
local target = 0;
G.target = function () return target; end
G.set_target = function (i) target = i; end
local S = require('xi_pg_search');

local bad, checks = 0, 0;
local function ok(c, what) checks = checks + 1; if (not c) then bad = bad + 1; print('FAIL ' .. what); end end
local composed = nil;
local ctx = { compose = function (s) composed = s; end };
local function find(secs, key) for _, s in ipairs(secs) do for _, r in ipairs(s.rows) do if (r.key == key) then return r; end end end return nil; end

-- the filters build the real /sea line
ok(S.command() == '/sea', 'no filters: /sea (this area)');
local secs = S.sections(ctx);
S.act(ctx, find(secs, 'area'));
ok(S.command() == '/sea all', 'All areas: /sea all');
S.act(ctx, find(secs, 'job'));
ok(S.view == 'job' and S.spec(ctx).back == 'Search', 'Job opens the job list, Back is Search');
S.act(ctx, find(S.sections(ctx), 'job:WHM'));
ok(S.view == nil and S.job == 'WHM', 'a job picked');
S.act(ctx, find(S.sections(ctx), 'level'));
S.act(ctx, find(S.sections(ctx), 'lv:5'));
ok(S.command() == '/sea all WHM 75-98', 'the line: ' .. S.command());
ok(find(S.sections(ctx), 'res') == nil, 'no results section before a search');
S.act(ctx, find(S.sections(ctx), 'go'));
ok(#sent == 1 and sent[1] == '/sea all WHM 75-98', 'Search sends it');
local res = find(S.sections(ctx), 'res');
ok(res and res.title:find('log') and res.pc == nil, 'results: where they are, no invented names');
S.act(ctx, find(S.sections(ctx), 'type'));
ok(composed == '/sea ' and S.close, 'Type a search: compose with /sea (the one typing path)');
S.close = nil;

-- Players nearby: pcs only, valid names only
local names = {};
for _, s in ipairs(S.sections(ctx)) do if (s.header == 'Players nearby') then for _, r in ipairs(s.rows) do names[#names + 1] = r.pc or '-'; end end end
ok(table.concat(names, ',') == 'Selene,Torvin', 'nearby: ' .. table.concat(names, ','));
S.act(ctx, find(S.sections(ctx), 'pc:Selene'));
ok(S.view == 'pc:Selene' and S.spec(ctx).title == 'Selene', 'a person: their name the title');
ok(find(S.sections(ctx), 'check') ~= nil and S.sections(ctx)[1].footer == nil, 'Check while in range (no out-of-range note)');
S.act(ctx, find(S.sections(ctx), 'tell'));
ok(composed == '/t Selene ' and S.close, 'Tell: compose prefilled /t Selene');
S.close = nil; S.view = 'pc:Selene';
S.act(ctx, find(S.sections(ctx), 'invite'));
ok(sent[#sent] == '/pcmd add Selene', 'Invite: /pcmd add Selene');
S.view = 'pc:Selene';
local n0 = #sent;
S.act(ctx, find(S.sections(ctx), 'check'));
ok(target == 1300 and #sent == n0, 'Check: the target first, nothing sent yet');
S.tick();
ok(sent[#sent] == '/check <t>' and #sent == n0 + 1, 'then /check <t>');
-- out of range: no Check
S.view = 'pc:Kaito';
ok(find(S.sections(ctx), 'check') == nil and S.sections(ctx)[1].footer ~= nil, 'out of range: no Check row, the note');
K.frame_no = 10; S.spec(ctx); K.frame_no = 20; S.spec(ctx);
ok(S.view == nil, 'opened afresh: the main list');
S.view = 'pc:Kaito';
S.view = 'pc:Bad Name; /say hi';
n0 = #sent;
S.act(ctx, { key = 'invite' });
ok(#sent == n0 and S.view == nil, 'a name that is not a name: nothing sent');
ok(not S.valid_name('Ab') and not S.valid_name('Abc1') and S.valid_name('Rinna'), 'names: letters, 3 to 15');

-- Back / Close
S.view = 'job';
ok(S.handle(ctx, { back = true }) == nil and S.view == nil, 'Back from a sub view: the main list');
ok(S.handle(ctx, { back = true }) == 'menu', 'Back from the main list: the Menu');
ok(S.handle(ctx, { close = true }) == 'close', 'Close closes');

-- every command the page can send: /sea, /pcmd add <name>, /check <t>
for _, s in ipairs(sent) do ok(s:match('^/sea') or s:match('^/pcmd add %a+$') or s == '/check <t>', 'a real command: ' .. s); end
local src = io.open('kraken-ui/ashita/addons/libs/xi_pg_search.lua'):read('*a');
ok(not src:find('menu_open') and not src:find('Packet') and not src:find('/say'), 'no menu_open, no packets, no /say');

print(('check_search: %d checks, %d failed'):format(checks, bad));
os.exit(bad == 0 and 0 or 1);
