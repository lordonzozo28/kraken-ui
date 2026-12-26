-- check_prompt.lua (r17g): Onzozo's "Config: Save these settings?" over an NPC's live Yes. The game's shared yes / no (confyn)
-- for 10 s with an NPC's question, then the question gone (the talk timed out): Full UI must never invent one (no card: the
-- game's own window), and a Yes chosen on a card after its window went (or became another instance) is dropped.
--   build/luajit tools/fullui_preview/check_prompt.lua
package.path = 'kraken-ui/ashita/addons/libs/?.lua;' .. package.path;
local zero = setmetatable({}, { __index = function () return 0; end });
local K = setmetatable({ C = zero, T = zero, R = zero, compact = true, frame_no = 1 }, { __index = function () return function () return nil; end end });
K.fit = function (s) return s; end; K.wrap = function (s) return { s }; end; K.tw = function () return 10; end
K.zone = function () return {}; end; K.hit = function () return false; end; K.button = function () return false; end
package.loaded['xi_ui_ios'] = K;
package.loaded['imgui'] = {};
local clock = 0;
local G = require('xi_ui_game');
G.now = function () return clock; end
-- (hot-fuback, Onzozo 12 Dec: "Game window.") NPC questions are the game's own window by default; the cards below are the
-- /fullui menus auto setting's (kept behind it)
local FCFG = { menus = 'native' };
package.loaded['xi_ui_float'] = { cfg = FCFG };
local W = require('xi_ui_world');
local bad, checks = 0, 0;
local function ok(c, what) checks = checks + 1; if (not c) then bad = bad + 1; print('FAIL ' .. what); end end
W.sim = { name = 'confyn', question = 'Will you accept the quest?', { item = 1, text = 'Yes', cap = 'Yes' }, { item = 2, text = 'No', cap = 'No' } };
ok(not W.claims('menu    confyn  ') and not W.claims('menu    myroom  '), 'by default an NPC\'s yes / no and the moogle\'s menu are the game\'s own windows (not claimed)');
FCFG.menus = 'auto';

local alerts, picks, logs = {}, {}, {};
local env = { name = 'menu    confyn  ', x = 0, w = 400, top = 0, bottom = 800, flog = function (l) logs[#logs + 1] = l; end,
    hit = function () end, press = function (k) picks[#picks + 1] = 'key:' .. k; end, pick = function (item) picks[#picks + 1] = item; end,
    material = function () end,
    nat = { use = function () return true; end, alert = function (key, kind, title, msg, acts, cb) alerts[#alerts + 1] = { key = key, title = title, msg = msg, cb = cb }; end } };
local function items(q) return { name = 'confyn', question = q, { item = 1, text = 'Yes', cap = 'Yes' }, { item = 2, text = 'No', cap = 'No' } }; end
local function frame(q) W.sim = items(q); local claimed = W.claims(env.name); if (claimed) then W.draw(nil, env); end; return claimed; end

-- 0-10 s: the NPC's own question: its card, its words
local seen_invented = false;
for t = 0, 10, 0.1 do
    clock = t;
    frame('Will you accept the quest?');
    for _, a in ipairs(alerts) do if (a.msg:find('Save these settings', 1, true) or a.title == 'Config') then seen_invented = true; end end
end
ok(#alerts > 0 and alerts[#alerts].msg == 'Will you accept the quest?', 'the NPC\'s card has the game\'s question');
local card = alerts[#alerts];
-- 10 s on: the question gone (the talk's line timed out) while the window is still up
for t = 10.1, 20, 0.1 do
    clock = t;
    local claimed = frame('');
    ok(not claimed, ('%.1f s: no question from the game: not claimed (the game\'s own window)'):format(t));
    for _, a in ipairs(alerts) do if (a.msg:find('Save these settings', 1, true) or a.title == 'Config') then seen_invented = true; end end
end
ok(not seen_invented, 'never "Config: Save these settings?" (invented) on the shared yes / no');
-- the old card's Yes after its window stopped being ours: dropped
local n = #picks;
card.cb(1);
ok(#picks == n, 'a Yes on the card after its window went: nothing picked');
-- a new instance of the same window (closed, opened again): the old card's Yes is dropped, the new card's works
clock = 30; frame('Trade the item?'); clock = 30.1; frame('Trade the item?');
local new = alerts[#alerts];
ok(new.key ~= card.key, 'a new instance: a new card');
n = #picks; card.cb(1);
ok(#picks == n, 'the old instance\'s Yes on the new window: dropped');
new.cb(1);
ok(#picks == n + 1 and picks[#picks] == 1, 'the new card\'s Yes: picked');
-- windows that are not shared keep their fixed words (the KO prompt)
W.sim = { name = 'dead', { item = 1, text = 'Home Point', cap = 'Home Point' } };
ok(W.claims('menu    dead    ') and W.own_question('dead', W.sim) ~= nil, 'the KO prompt keeps its fixed line');

print(('check_prompt: %d checks, %d failed'):format(checks, bad));
os.exit(bad == 0 and 0 or 1);
