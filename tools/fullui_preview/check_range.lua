-- check_range.lua (hot-range, Onzozo 11 Dec: the Menu card's "Game menu" picked the Porter Moogle instead of opening the
-- game's main menu; its labels cut, "Game me...") on the
-- REAL floating layer (run.lua's fake game, as check_corenpc):
--   the game's main menu: Menu.open_game_menu, the one way (the Menu card's Game menu row, the Actions page's, the pad's
--     Menu under Curated): the pad's Menu through the menu driver, menuwind asked as the game's own (never
--     xi.ui.game_menu / Enter), checked in front, the cluster beside it, no target change; from idle, a target,
--     engaged, a Mog House, a card open; once more when it did not open, then one line; then Quests and back out to play
--   the Menu card: anchored above the bar's Menu button, inside the screen, on 4 shapes; no label cut while the card
--     could grow (check_labels' rule: K.fit / ellipsis drawn in the card)
-- RANGE_PICS=<dir>: menu_card_<shape> recordings there (render_hotfix.py).
--   build/luajit -joff tools/fullui_preview/check_range.lua [kraken-ui/ashita]
local STAGE = arg and arg[1] or 'kraken-ui/ashita';
local HERE = (arg and arg[0] or ''):match('^(.*)/') or 'tools/fullui_preview';
local f = assert(io.open(HERE .. '/run.lua', 'rb'));
local src = f:read('*a'); f:close();
local cut = src:find('\n%-+ scenarios\nlocal SC0');
assert(cut, 'check_range: run.lua has no scenarios marker to cut at');
local body = [==[
local bad, checks = 0, 0;
local function ok(c, what) checks = checks + 1; if (not c) then bad = bad + 1; io.stdout:write('FAIL ', what, '\n'); end end
local Fl = require('xi_ui_float');
local Menu = require('xi_ui_menu');
local G = require('xi_ui_game');
local D = require('xi_ui_drive');
local P = require('xi_ui_parts');
local PICS = os.getenv('RANGE_PICS');
local LOG = {};
xi.log = function (s) LOG[#LOG + 1] = s; end
local O = { name = 'range', drawer_model = true };
local function fr(scr, x) x = x or {}; for k, v in pairs(O) do if (x[k] == nil) then x[k] = v; end end return frame_float(scr, x); end
local function frames(scr, n) local cm, g; for _ = 1, n or 1 do MOCK.clock = MOCK.clock + 0.05; cm, g = fr(scr); end return cm, g; end
local function tap(scr, x, y) fr(scr, { press = { x, y } }); return fr(scr, { keep_touch = true }); end
local function since(n0) local o = {}; for k = n0 + 1, #REG.cmds do o[#o + 1] = tostring(REG.cmds[k]); end return o; end
local function has(list, pat) for _, s in ipairs(list) do if (s:find(pat)) then return true; end end return false; end
local function over(a, b) return a[1] < b[1] + b[3] - 0.5 and b[1] < a[1] + a[3] - 0.5 and a[2] < b[2] + b[4] - 0.5 and b[2] < a[2] + a[4] - 0.5; end
local function save_pic(name, scr, cm, g) if (PICS) then pcall(save, name, scr, cm, g); end end
local Toast = require('xi_ui_toast');
local function toasts(pat) local n = 0; for _, t in ipairs(Toast.queue or {}) do if (tostring(t.text):find(pat, 1, true)) then n = n + 1; end end return n; end
Fl.cfg.hinted = true;

-------------------------------------------------------------------------------- 1. the game's main menu
-- a fake game for the driver: the pad's Menu opens menuwind (held while the drive runs, then the game's own); the
-- host's Enter (xi.ui.game_menu) would target the nearest NPC: counted, must stay 0
local GM = { enter = 0, pads = 0, owns = 0, fail = 0 };
local real = { available = D.available, open = D.open, once_start = D.once_start, once_end = D.once_end, busy = D.busy };
xi.ui.game_menu = function () GM.enter = GM.enter + 1; MOCK.target_index = 305; end
D.available = function () return D.once ~= nil; end
D.open = function (target, opts)
    GM.pads = GM.pads + 1;
    GM.asked = target;
    if (GM.fail > 0) then GM.fail = GM.fail - 1; if (opts.done) then opts.done(false, 'nothing opened'); end return true; end
    REG.front = target;
    if (opts.own) then GM.owns = GM.owns + 1; end
    if (opts.done) then opts.done(true); end
    return true;
end
local function menu_entry(label) for _, e in ipairs(Menu.ENTRIES) do if (e.label == label or (label == 'Game menu' and e.game_menu)) then return e; end end end
local function settle(scr, n) for _ = 1, n or 30 do frames(scr, 1); if (Menu.gm == nil) then break; end end end
P.apply_preset('curated', Fl.ctx);
local scr = SCREENS.inner_land;
K.frame(scr.W - 12);
local cases = {
    { 'idle', function () MOCK.target_index = 0; end },
    { 'a target', function () MOCK.target_index = 305; end },
    { 'engaged', function () MOCK.target_index = 305; MOCK.members[0].status = 1; end },
    { 'a Mog House', function () MOCK.target_index = 0; MOCK.zone = 0x100; end },
    { 'a card open', function () MOCK.target_index = 0; Fl.open('Menu', Fl.ctx); end },
};
for _, cs in ipairs(cases) do
    local what = 'game menu from ' .. cs[1];
    REG.front, REG.windows, REG.items = '', {}, nil;
    GM.enter, GM.pads, GM.owns, GM.asked = 0, 0, 0, nil;
    cs[2]();
    frames(scr, 2);
    local t0 = MOCK.target_index;
    local n0 = #REG.cmds;
    Menu.activate(Fl.ctx, menu_entry('Game menu'));
    ok(Fl.pop == nil, what .. ': our card closed');
    ok(Fl.swallow_until and Fl.swallow_until > G.now(), what .. ': the closing touch kept ours');
    settle(scr, 40);
    ok(GM.asked == 'menuwind' and GM.owns == 1, what .. ': menuwind asked as the game\'s own (' .. tostring(GM.asked) .. ', ' .. GM.owns .. ')');
    ok(Menu.gm_last == 'open', what .. ': menuwind in front (' .. tostring(Menu.gm_last) .. ')');
    ok(GM.enter == 0 and not has(since(n0), '^press:enter'), what .. ': no Enter, no xi.ui.game_menu');
    ok(MOCK.target_index == t0 and not has(since(n0), '^target:'), what .. ': no target change');
    REG.windows = { { name = 'menu    menuwind', x0 = 822, y0 = 48, x1 = 934, y1 = 250, front = true } };
    REG.items = { name = 'menuwind', kind = 0, pager = false, game_draws = true, { item = 1, cap = 'Status', x0 = 830, y0 = 60, x1 = 926, y1 = 76, cursor = true } };
    frames(scr, 3);
    ok(Fl.gm_on(), what .. ': the cluster beside the game\'s menu');
    MOCK.members[0].status = 0; MOCK.zone = nil;
end
-- the Actions page's "Game menu" row: the same way
do
    REG.front, REG.windows, REG.items = '', {}, nil;
    GM.enter, GM.asked = 0, nil;
    local A = require('xi_ui_actions');
    A.Actions.activate(Fl.ctx, { title = 'Game menu', game = true });
    settle(scr, 40);
    ok(GM.asked == 'menuwind' and GM.enter == 0, 'the Actions page\'s Game menu: menuwind, never Enter');
end
-- the pad's Menu under Curated: the host's replace answered with the game's own
do
    REG.front, REG.windows, REG.items = '', {}, nil;
    GM.asked = nil;
    REG.replace = 'Menu';
    frames(scr, 1);
    ok(Fl.pop ~= 'Menu', 'Curated: the pad\'s Menu does not open our Menu page');
    settle(scr, 40);
    ok(GM.asked == 'menuwind', 'Curated: the pad\'s Menu opens the game\'s own again');
end
-- not opened: once more, then one line and nothing else
do
    REG.front, REG.windows, REG.items = '', {}, nil;
    Toast.queue = {};
    GM.fail, GM.pads = 2, 0;
    Menu.activate(Fl.ctx, menu_entry('Game menu'));
    settle(scr, 80);
    ok(GM.pads == 2, 'not opened: tried twice (' .. GM.pads .. ')');
    ok(Menu.gm_last == 'failed' and toasts("The game's menu didn't open") == 1, 'not opened: one line');
    GM.fail = 0;
end
-- Quests from the game's main menu (Curated: the game's window) and back out to play
do
    REG.front, REG.windows, REG.items = '', {}, nil;
    Menu.activate(Fl.ctx, menu_entry('Game menu'));
    settle(scr, 40);
    local asked = {};
    local om = Fl.ctx.open_menu;
    Fl.ctx.open_menu = function (n, l, own) asked[#asked + 1] = n; REG.front = n; end
    Menu.activate(Fl.ctx, menu_entry('Quests'));
    Fl.ctx.open_menu = om;
    ok(#asked == 1 or GM.asked == 'menuwind', 'Quests: the game\'s window asked (' .. table.concat(asked, ',') .. ')');
    REG.front, REG.windows, REG.items = '', {}, nil;
    frames(scr, 3);
    ok(not Fl.gm_on() and Fl.pop == nil, 'back out to play: nothing of ours left up');
end
for k, v in pairs(real) do D[k] = v; end
D.once = nil;
P.curate(false, Fl.ctx);

-------------------------------------------------------------------------------- 4. the Menu card
P.apply_preset('curated', Fl.ctx);
Toast.queue = {};
for _, sn in ipairs({ 'inner', 'inner_land', 'cover', 'cover_land' }) do
    local s = SCREENS[sn];
    K.frame(s.W - 12);
    REG.front, REG.windows, REG.items = '', {}, nil;
    Fl.pop = nil;
    frames(s, 2);
    -- (fix2, Onzozo 19:18Z: no bottom bar) the card anchored above the Kraken button (the side pair's left one)
    local mb = Fl.side_rect and { Fl.side_rect[1], Fl.side_rect[2], Fl.Side.D, Fl.side_rect[4] } or nil;
    ok(mb ~= nil, sn .. ': the Kraken button');
    if (mb) then
        Fl.bar_open(Fl.ctx, 'Menu');
        local cm, g = frames(s, 4);
        ok(Fl.pop == 'Menu', sn .. ': the bar\'s Menu opens the card');
        local r = Fl.pop_last_rect;
        ok(r ~= nil, sn .. ': the card drawn');
        if (r) then
            ok(r[1] >= 0 and r[2] >= 0 and r[1] + r[3] <= s.W and r[2] + r[4] <= s.H, sn .. ': the card inside the screen');
            ok(r[2] + r[4] <= mb[2] + 1, sn .. ': the card above the bar (' .. (r[2] + r[4]) .. ' <= ' .. mb[2] .. ')');
            local mcx = mb[1] + mb[3] * 0.5;
            ok(mcx >= r[1] - 1 and mcx <= r[1] + r[3] + 1, sn .. ': the card over the Menu button (' .. mcx .. ' in ' .. r[1] .. '..' .. (r[1] + r[3]) .. ')');
            -- no label cut: K.fit's "..." never in a label drawn inside the card
            local cutl = {};
            for _, c in ipairs(cm) do
                if (c[1] == 'text') then
                    for k = 2, #c do local v = c[k]; if (type(v) == 'string' and (v:find('…', 1, true) or v:find('%.%.%.$'))) then cutl[#cutl + 1] = v; end end
                end
            end
            ok(#cutl == 0, sn .. ': no label cut in the card (' .. table.concat(cutl, ' | ') .. ')');
        end
        save_pic('menu_card_' .. sn, s, cm, g);
        Fl.pop = nil;
    end
end
P.curate(false, Fl.ctx);

io.stdout:write(('check_range: %d checks, %d failed\n'):format(checks, bad));
os.exit(bad == 0 and 0 or 1);
]==];
arg = { [0] = HERE .. '/run.lua', STAGE, os.getenv('RANGE_PICS') or ((os.getenv('TMPDIR') or '/tmp') .. '/fullui_range') };
local chunk = assert(loadstring(src:sub(1, cut) .. body, '=run.lua+check_range'));
chunk();
