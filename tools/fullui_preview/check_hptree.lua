-- check_hptree.lua (r17n travel): a Home Point's and a Survival Guide's whole menu tree, every depth, on the REAL floating
-- layer (run.lua's fake game, as check_gamemenu). Onzozo's second character (a BST 75, few unlocks) "can't get around
-- because of teleporting jank"; r17m's log shows our card and the game's window trading places at a Home Point.
-- Decided in r17n: these menus are ALWAYS the game's own window with the docked cluster. Walked here as the host
-- presents them, both ways a menu reaches Full UI:
--   named    the host named every row from the zone's dialog (the choices route): Full UI must hand it to the game
--            (xi.ui.game_draws, the host's pass) and never claim it (a claim hides the game's window)
--   unnamed  rows the host cannot name: the host passes it itself
-- Depths: the first menu, the destination categories, a multi-page destination list (Left / Right), the gil / tab cost
-- confirm, a yes / no (set this home point), each with the talk window between. At each one, four shapes:
--   no card of ours, no claim, the Travel page not raised (warps on too), the cluster up and off the window,
--   Up / Down / OK / Back send their keys once, a row tap moves the cursor and a second chooses, a drag steps rows,
--   no touch area of ours over the game's window (nothing steals its taps), the chat button / log grip off it,
--   a page of ours that was open is put away. Also: the warp event missed (a packet before Full UI loaded) - known by
--   the NPC targeted or its line. Back at every depth sends the game's cancel, and the menu gone takes the cluster away.
--   build/luajit tools/fullui_preview/check_hptree.lua [kraken-ui/ashita]
local STAGE = arg and arg[1] or 'kraken-ui/ashita';
local HERE = (arg and arg[0] or ''):match('^(.*)/') or 'tools/fullui_preview';
local f = assert(io.open(HERE .. '/run.lua', 'rb'));
local src = f:read('*a'); f:close();
local cut = src:find('\n%-+ scenarios\nlocal SC0');
assert(cut, 'check_hptree: run.lua has no scenarios marker to cut at');
local body = [==[
local bad, checks = 0, 0;
local function ok(c, what) checks = checks + 1; if (not c) then bad = bad + 1; io.stdout:write('FAIL ', what, '\n'); end end
local Fl = require('xi_ui_float');
local GM = require('xi_ui_gamemenu');
local Gen = require('xi_ui_generic');
local Ch = require('xi_ui_choices');
local MG = require('xi_ui_menugate');
local W = require('xi_warp');
local S = require('xi_ui_send');
local LOG = {};
xi.log = function (s) LOG[#LOG + 1] = s; end
local TAPS = {};
xi.ui.row_tap = function (name, item, only) TAPS[#TAPS + 1] = { name, item, only }; return true; end
xi.ui.claim = function (n) REG.claimed = n; end
local PASS = nil;   -- the host's pass name (modern_fullui_pass), cleared by the host when another window is in front
xi.ui.game_draws = function (n) PASS = (n ~= '' and n) or nil; REG.game_draws = n; end
xi.ui.menu_card = function (n) CARD = (n ~= '' and n) or nil; end   -- (r17o) the menu rule's card, told to the host
MOCK.npcs[302] = { name = 'Survival Guide', dist = 2.1 };

-- the r17i / r17m query window (16,460-382,548 in Onzozo's 951 x 669 landscape inner), scaled to the shape
local function window(scr, caps, cur, pager, game_draws)
    local sx, sy = scr.W / 951, scr.H / 669;
    local t = { name = 'menu    query', kind = 0, pager = pager == true, game_draws = game_draws == true };
    for i = 1, 3 do
        local y0 = 470 + (i - 1) * 25;
        t[i] = { item = i, cap = game_draws and '' or caps[i], text = caps[i], cursor = i == cur,
            x0 = math.floor(30 * sx), y0 = math.floor(y0 * sy), x1 = math.floor(370 * sx), y1 = math.floor((y0 + 25) * sy) };
    end
    return t;
end
local function menu(title, opts, cursor)
    local m = { title = title, entry = 7, first = 1, cursor = cursor or 1, win = 1, options = {} };
    for i, o in ipairs(opts) do m.options[i] = { text = o, known = true }; end
    return m;
end
local function over(a, b) return a and b and a[3] and b[3] and a[1] < b[1] + b[3] and b[1] < a[1] + a[3] and a[2] < b[2] + b[4] and b[2] < a[2] + a[4]; end

-- the warp event (the server's 0x034) as scenarios_choices builds it: a Home Point (8701) or a Survival Guide (8500)
local function le(v, n) return S.le(v, n); end
local function pkt(id, body_) local size = math.ceil((#body_ + 4) / 4) * 4; body_ = body_ .. string.rep('\0', size - 4 - #body_); return le(id + (size / 4) * 512, 2) .. '\0\0' .. body_; end
local function event(kind)
    W.on_packet('in', 0x00B, pkt(0x00B, string.rep('\0', 0x20)));
    W.state = nil;
    if (kind == nil) then W.sim = nil; return; end
    local npc = (kind == 'home') and 301 or 302;
    W.sim = { names = { [npc] = (kind == 'home') and 'Home Point #2' or 'Survival Guide' }, me = 1024, ki = {} };
    local p = {}; for i = 1, 32 do p[i] = 0; end
    local function setbit(x) local b = math.floor(x / 8) + 1; p[b] = p[b] + 2 ^ (x % 8); end
    local function put(o, s_) for i = 1, #s_ do p[o + i] = s_:byte(i); end end
    if (kind == 'home') then
        for _, i in ipairs({ 31, 37, 0, 1 }) do setbit(32 + i); end   -- (a few home points only: the BST's)
        put(20, le(52000, 4));
    else
        for _, i in ipairs({ 0, 1, 2 }) do setbit(96 + i); end
        put(8, le(52000, 4));
    end
    local ev = le(0x01000000 + npc, 4) .. string.char(unpack(p)) .. le(npc, 2) .. le(252, 2) .. le((kind == 'home') and 8701 or 8500, 2) .. le(8, 2) .. le(252, 2) .. '\0\0';
    W.on_packet('in', 0x034, pkt(0x034, ev));
end

--[[ the trees, depth by depth. talk = the line the game prints (its talk window, rem4li2, in front first);
     named: every option read from the dialog file (the choices route) or not (the host passes it itself) --]]
local HP = {
    { talk = "A home point can be set as a spot for you to return to Vana'diel when you have been knocked out. You can also use a home point to teleport to other home points.",
      title = 'What will you do?', named = true, rows = { 'Travel to another home point.', 'Set this as your home point.', 'Other settings.', 'On second thought, never mind.' } },
    { talk = 'You may teleport from here to any other home point you have registered.',
      title = 'Teleport where?', named = false, rows = { 'On second thought, none.', 'Select from favorites.', 'Current region.' } },
    { talk = nil, title = 'Teleport where?', named = false, pager = true, rows = { 'Nowhere.', 'Home Point #1.', 'Home Point #2.' } },
    { talk = 'It costs 200 gil to teleport to Home Point #1 in Ceizak Battlegrounds.',
      title = 'Teleport?', named = true, rows = { 'Add to favorites.', 'Yes, please.', 'No, thanks.' } },
    { talk = 'Set this as your home point?', title = 'Set this as your home point?', named = true, rows = { 'Yes.', 'No.', '' }, n = 2 },
};
local SG = {
    { talk = "Before you lies a survival guide penned by the Adventurers' Mutual Aid Network. It touches on such topics as teleportation and battle records.",
      title = 'What chapter will you read?', named = true, rows = { 'None.', 'Teleportation Assistance.', 'Field Support.', 'Other mysteries.' } },
    { talk = 'The meticulously illuminated text within explains that adventurers may travel to the location of any previous books visited after paying a sum of gil or the requisite amount of tabs.',
      title = 'Where will you travel?', named = false, rows = { 'On second thought, none.', 'Select from amongst favorites.', "San d'Oria." } },
    { talk = nil, title = 'Where will you travel?', named = false, pager = true, rows = { 'Nowhere.', 'Southern San d\'Oria.', 'Northern San d\'Oria.' } },
    { talk = 'It costs 1,000 gil or 50 tabs to travel there.', title = 'How will you pay?', named = true, rows = { 'Pay with gil.', 'Pay with tabs.', 'Never mind.' } },
};

-- the host for one frame: the window in front as it presents it (passed: the game draws it; else lifted, its rows ours)
local HOST = { front = nil };
local function host(scr, d, cur)
    local short = 'query';
    if (HOST.front ~= short) then PASS = nil; REG.game_draws = nil; end   -- (a new window in front clears the pass)
    HOST.front = short;
    local passed = (PASS == short) or not d.named;
    HOST.card = false;
    local caps = { d.rows[1], d.rows[2], d.rows[3] };
    local t = window(scr, caps, cur or 1, d.pager, passed);
    if (d.n) then t[3] = nil; end
    REG.front = 'menu    query';
    REG.items = t;
    REG.talk_say = d.talk or REG.talk_say;
    if (passed) then
        Gen.sim, Ch.sim = nil, nil; REG.classic = false;
        return nil;
    end
    Gen.sim = t;
    Ch.sim = menu(d.title, (d.n and { d.rows[1], d.rows[2] }) or d.rows, cur);
    -- (r17n1) HOST.tiles: the host shows its own alert card of the menu (gui.cpp tiles, Onzozo's 09:10 Home Point #2):
    -- Full UI's classic view is not asked, so draw_classic never runs; only the pass stops that card
    if (HOST.tiles) then REG.classic = false; HOST.card = true; return { kind = 1, items = {} }; end
    if (REG.classic == nil) then REG.classic = true; end
    return { kind = 1, items = {} };
end
local function talk(scr, d)
    HOST.front = 'rem4li2'; PASS = nil; REG.game_draws = nil;   -- (the talk window: another window, the pass cleared)
    REG.front = 'menu    rem4li2'; REG.items = { name = 'menu    rem4li2', kind = 2 }; REG.talk_say = d.talk;
    Gen.sim, Ch.sim, REG.classic = nil, nil, nil;
    frame_float(scr, { name = 'hptree', drawer_model = true, lifted = { kind = 2, items = {} } });
end
local function gone(scr)
    HOST.front = nil;
    REG.front = ''; REG.items = nil; Gen.sim, Ch.sim, REG.classic = nil, nil, nil;
    frame_float(scr, { name = 'hptree', drawer_model = true });
end
local function frame(scr, d, cur, o)
    local lifted = host(scr, d, cur);
    local opts = { name = 'hptree', drawer_model = true, lifted = lifted };
    for k, v in pairs(o or {}) do opts[k] = v; end
    return frame_float(scr, opts);
end
local function presses(n0, k) local n = 0; for i = n0 + 1, #REG.cmds do if (REG.cmds[i] == 'press:' .. k) then n = n + 1; end end return n; end
local function btn(key) for _, b in ipairs((GM.last and GM.last.btns) or {}) do if (b[1] == key) then return b; end end end
local function tap(scr, d, x, y) frame(scr, d, 1, { press = { x, y } }); frame(scr, d, 1, { keep_touch = true }); end

local DEPTHS, PASSES = 0, 0;
local function walk(tree, kind, sname, how)
    local scr = SCREENS[sname];
    xi.ui.menu_map = function () return { x0 = 0, y0 = 0, x1 = 1, y1 = 1, u0 = 0, v0 = 0, u1 = 1, v1 = 1, mw = scr.W, mh = scr.H, seen = true }; end
    Fl.cfg.warps = (how == 'warps_on');
    MOCK.target_index = (kind == 'home') and 301 or 302;
    if (how == 'no_event_no_target') then MOCK.target_index = 0; end
    event((how == 'no_event' or how == 'no_event_no_target') and nil or kind);
    MG.clear(); REG.claimed = nil; Fl.claimed = nil; PASS = nil; Fl.mg_pass = nil; REG.classic = nil;
    for di, d in ipairs(tree) do
        local tag = ('%s %s %s depth %d (%s)'):format(kind, sname, how, di, d.title);
        if (d.talk) then talk(scr, d); talk(scr, d); end
        -- a page of ours open when the menu comes up (the hub's Menu): put away for the game's window
        if (di == 2) then Fl.pop = 'Menu'; end
        local cm;
        for _ = 1, 4 do cm = frame(scr, d, 1); end
        DEPTHS = DEPTHS + 1;
        ok(Fl.pop == nil, tag .. ': no page of ours over the menu (pop ' .. tostring(Fl.pop) .. ')');
        ok(REG.claimed ~= 'query', tag .. ': the menu not claimed (a claim hides the game\'s window)');
        ok(PASS == 'query' or not d.named, tag .. ': a named menu handed to the game (xi.ui.game_draws)');
        if (HOST.tiles) then ok(not HOST.card, tag .. ': the host\'s own alert card of it stood down (the pass asked before it showed)'); end
        if (PASS == 'query' and d.named) then PASSES = PASSES + 1; end
        local words = 0;
        for _, c in ipairs(cm or {}) do
            if (c[1] == 'text' and type(c[5]) == 'string') then
                for _, r in ipairs(d.rows) do if (r ~= '' and c[5] == r) then words = words + 1; end end
                if (c[5] == 'Choose one' or c[5]:upper():find('WARP FROM THIS', 1, true) or c[5]:find('^Choice %d')) then words = words + 100; end
            end
        end
        ok(words == 0, tag .. ': no card or list of ours with the menu\'s words (' .. words .. ')');
        ok(Fl.warp_hold == nil, tag .. ': no warp hold');
        -- (hot-flap) no cluster, no Back of ours: the game's own window is the host's menu session's (the Touch Controller)
        local L = GM.last;
        ok(Fl.gm_rect == nil, tag .. ': no arrow / OK / Back cluster (the menu session\'s Touch Controller instead)');
        local win = Fl.gm_win;
        ok(win ~= nil, tag .. ': the game\'s window placed');
        if (win) then
            -- nothing of ours takes the window's taps but the window's own zone (row taps / drag)
            local thieves = {};
            for _, c in ipairs(cm or {}) do
                if (c[1] == 'zone' and not tostring(c[2]):find('^##fu_gm_') and c[3] and c[4]) then
                    local z = { c[3][1], c[3][2], c[4][1], c[4][2] };
                    if (z[3] < scr.W * 0.9 or z[4] < scr.H * 0.9) then   -- (the whole-screen gesture layer under all is not ours to judge)
                        if (over(z, win)) then thieves[#thieves + 1] = tostring(c[2]); end
                    end
                end
            end
            ok(#thieves == 0, tag .. ': no touch area of ours on the game\'s window (' .. table.concat(thieves, ', ') .. ')');
            do local c = CHAT_KEY(); if (c) then ok(not over({ c[1] - c[3], c[2] - c[3], 2 * c[3], 2 * c[3] }, win), tag .. ': the chat button off the window'); end end
        end
        -- a row tap: the cursor first, then the choice; a drag of two rows: two Downs, never a choice
        local rows = Fl.orig_rows or {};
        ok(#rows >= 2, tag .. ': the rows placed (' .. #rows .. ')');
        if (#rows >= 2) then
            local t0 = #TAPS;
            local r2 = rows[2];
            tap(scr, d, r2.x + 20, r2.y + r2.h * 0.5);
            ok(#TAPS == t0 + 1 and TAPS[#TAPS][2] == r2.item and TAPS[#TAPS][3] == true, tag .. ': a tap on row 2 moves the cursor there');
            MOCK.clock = MOCK.clock + 0.3;
            tap(scr, d, r2.x + 20, r2.y + r2.h * 0.5);
            ok(#TAPS == t0 + 2 and TAPS[#TAPS][3] == false, tag .. ': a second tap on it chooses it');
            frame(scr, d, 1); frame(scr, d, 1);
            local x, y0 = rows[1].x + 40, rows[1].y + 2;
            local c0, ta = #REG.cmds, #TAPS;
            frame(scr, d, 1, { press = { x, y0 } });
            for i = 1, 10 do frame(scr, d, 1, { press = { x, y0 + i * (2 * rows[1].h + 2) / 10 }, keep_touch = true }); end
            frame(scr, d, 1, { keep_touch = true });
            ok(presses(c0, 'down') == 2 and presses(c0, 'enter') == 0 and #TAPS == ta, tag .. ': a drag of two rows, two Downs, no choice (' .. presses(c0, 'down') .. ')');
            frame(scr, d, 1); frame(scr, d, 1);
        end
        -- (hot-flap) Back is the Touch Controller's Cancel now: nothing of ours presses Escape on its own
        frame(scr, d, 1);
        Fl.release = nil;
        ok(Fl.pop ~= 'Travel', tag .. ': the Travel page not raised');
    end
    -- the menu over (the game ended the event): the cluster gone, the hand-over ended
    event(nil);
    MOCK.target_index = 0; REG.talk_say = nil;
    gone(scr); gone(scr); gone(scr);
    ok(not Fl.gm_on(), kind .. ' ' .. sname .. ' ' .. how .. ': the menu gone, the cluster gone');
    ok(Fl.mg_pass == nil, kind .. ' ' .. sname .. ' ' .. how .. ': the hand-over ended with the menu');
    Fl.cfg.warps = nil;
end

for _, sname in ipairs({ 'cover', 'cover_land', 'inner', 'inner_land' }) do
    walk(HP, 'home', sname, 'event');
    walk(SG, 'guide', sname, 'event');
end
-- warps on: still the game's own menu, never the Travel page over it
walk(HP, 'home', 'inner_land', 'warps_on');
walk(SG, 'guide', 'cover', 'warps_on');
-- the warp event missed: known by the NPC targeted, else by its line
walk(SG, 'guide', 'inner', 'no_event');
walk(HP, 'home', 'cover_land', 'no_event');
walk(HP, 'home', 'inner_land', 'no_event_no_target');
-- (r17n1) the host's own alert card, no classic view (Onzozo's 09:10 Home Point #2, "What will you do?" over the game's
-- menu): every depth, by the event, by the NPC targeted alone, by its line alone
HOST.tiles = true;
for _, sname in ipairs({ 'cover', 'inner', 'cover_land', 'inner_land' }) do walk(HP, 'home', sname, 'event'); walk(SG, 'guide', sname, 'event'); end
walk(HP, 'home', 'cover', 'no_event');
walk(SG, 'guide', 'inner_land', 'no_event');
walk(HP, 'home', 'inner', 'no_event_no_target');
HOST.tiles = nil;
-- (r17o) a plain NPC menu (not a warp NPC), named and held still: the game's own by default (handed over, the host told
-- no card); under /fullui menus auto our card (the gate's rule), never handed over
for _, mode in ipairs({ 'default', 'auto' }) do
    local scr = SCREENS.inner_land;
    Fl.cfg.menus = (mode == 'auto') and 'auto' or nil;
    event(nil); MOCK.target_index = 305; REG.talk_say = 'Will you participate in an operation today?';
    MG.clear(); MG.card_name = nil; PASS = nil; Fl.mg_pass = nil; REG.classic = nil; REG.claimed = nil; CARD = nil;
    local d = { title = 'Will you participate in an operation today?', named = true, rows = { 'Yes, if possible.', 'What exactly are Op Credits?', 'Not at this time.' } };
    for _ = 1, 20 do frame(scr, d, 1); MOCK.clock = MOCK.clock + 0.03; end
    if (mode == 'auto') then
        ok(PASS == nil and Fl.mg_pass == nil, 'auto: a plain NPC menu not handed to the game');
        ok(MG.cur and MG.cur.card == true and CARD == 'query', 'auto: a plain NPC menu, named and still: our card, the host told (' .. tostring(CARD) .. ')');
    else
        ok(PASS == 'query' and CARD ~= 'query', 'default: a plain NPC menu handed to the game, no card told (' .. tostring(PASS) .. ')');
        ok(REG.claimed ~= 'query', 'default: not claimed (the game\'s window stays visible)');
    end
    gone(scr); gone(scr);
    MOCK.target_index = 1026; REG.talk_say = nil; REG.claimed = nil; Fl.cfg.menus = nil;
end
io.stdout:write(('check_hptree: %d checks, %d failed (%d menu depths walked, %d named menus handed to the game)\n'):format(checks, bad, DEPTHS, PASSES));
os.exit(bad == 0 and 0 or 1);
]==];
arg = { [0] = HERE .. '/run.lua', STAGE, (os.getenv('TMPDIR') or '/tmp') .. '/fullui_hptree' };
local chunk = assert(loadstring(src:sub(1, cut) .. body, '=run.lua+check_hptree'));
chunk();
