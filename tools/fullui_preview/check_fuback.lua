-- check_fuback.lua (hot-fuback, Onzozo 12 Dec: Full UI came up over the game's main menu with NO Kraken / Game at the lower
-- right, "I then am required to hit the shortcut with a 3-button press to get back to a button that can close me out of
-- the menu") - the mode button is there, on the screen and tappable (>= 44 pt), in EVERY state, on the REAL floating
-- layer (run.lua's fake game, as check_gm_sweep):
--   * nothing of the game's up (its place: the corner every other state is measured against);
--   * a game window in front (the game draws it: game_draws) - the main menu, a Yes/No, a shop, an event's question,
--     the phone's quest01, a name no table knows; with the phone's HUD windows; at the left, the right, the centre;
--   * a window lifted as Full UI's own choices card (Onzozo's moogle: Storage, Delivery Box, Change Jobs ...; the host's
--     card over the foot, its top at pop_xy): the button above the card, never on it;
--   * an NPC's talk line (the bubble);
--   * Lua's mode chatter: a mode the app picked (the Full UI button, the sheet) and the mode already on put nothing in
--     the chat log and no "(already)" toast.
-- in the four shapes (cover, inner portrait; cover_land, inner_land).
--   build/luajit -joff tools/fullui_preview/check_fuback.lua [kraken-ui/ashita]
local STAGE = arg and arg[1] or 'kraken-ui/ashita';
local HERE = (arg and arg[0] or ''):match('^(.*)/') or 'tools/fullui_preview';
local f = assert(io.open(HERE .. '/run.lua', 'rb'));
local src = f:read('*a'); f:close();
local cut = src:find('\n%-+ scenarios\nlocal SC0');
assert(cut, 'check_fuback: run.lua has no scenarios marker to cut at');
local body = [==[
ERRORS = {};
local bad, checks = 0, 0;
local function ok(c, what) checks = checks + 1; if (not c) then bad = bad + 1; io.stdout:write('FAIL ', what, '\n'); end end
local Fl = require('xi_ui_float');
xi.log = function () end;
xi.ui.row_tap = function () return true; end
local MW, MH = 950, 668;
local MM = { x0 = 0, y0 = 0, x1 = 1, y1 = 1, u0 = 0, v0 = 0, u1 = 1, v1 = 1, mw = MW, mh = MH, seen = true };
xi.ui.menu_map = function () return MM; end
local HUD = {
    { name = 'menu    helpwind', x0 = 130, y0 = 16, x1 = 820, y1 = 46 }, { name = 'menu    titlewin', x0 = 16, y0 = 16, x1 = 128, y1 = 46 },
    { name = 'menu    partywin', x0 = 822, y0 = 558, x1 = 934, y1 = 652 }, { name = 'menu    netstat ', x0 = 822, y0 = 16, x1 = 934, y1 = 46 },
    { name = 'menu    logwindo', x0 = 16, y0 = 550, x1 = 382, y1 = 652 }, { name = 'menu    targetwi', x0 = 822, y0 = 512, x1 = 934, y1 = 556 } };
local RECTS = { left = { 16, 48, 382, 296 }, right = { 822, 48, 934, 250 }, centre = { 250, 150, 700, 450 } };
local function pad8(n) return n .. string.rep(' ', math.max(0, 8 - #n)); end
-- the host's lifted card (the moogle's choices): its top, in the layer's points (xi.ui.lifted's py); nil none
local POP_Y = nil;
local lifted0 = xi.ui.lifted;
xi.ui.lifted = function ()
    local k, n, sh, px, py, front, page = lifted0();
    if (POP_Y and (tonumber(k) or 0) > 0) then return k, n, 1, 16, POP_Y, front, page; end
    return k, n, sh, px, py, front, page;
end
local function windows(name, rect)
    local w = {};
    for _, h in ipairs(HUD) do w[#w + 1] = h; end
    if (name) then local R = RECTS[rect]; w[#w + 1] = { name = 'menu    ' .. pad8(name), x0 = R[1], y0 = R[2], x1 = R[3], y1 = R[4], front = true }; end
    return w;
end
local function none()
    REG.items, REG.front, REG.windows, REG.replace = nil, nil, windows(nil), nil;
    Fl.pop, Fl.search, Fl.fan_open, Fl.side_open = nil, nil, nil, nil;
    POP_Y = nil;
end
local function game_window(name, rows, rect)
    none();
    REG.windows = windows(name, rect);
    local R = RECTS[rect];
    local t = { name = 'menu    ' .. pad8(name), kind = 0, pager = false, game_draws = true };
    for i = 1, rows do t[i] = { item = i, cap = '', x0 = R[1] + 8, y0 = R[2] + 20 + (i - 1) * 22, x1 = R[3] - 8, y1 = R[2] + 42 + (i - 1) * 22, cursor = i == 1 }; end
    REG.items = t;
    REG.front = 'menu    ' .. pad8(name);
end
-- (Onzozo's phone: the Curated preset, where the Kraken + Game pair is Full UI's mode button; xi_ui_float F.side_on)
local function frames(scr, n, o)
    for _ = 1, n do
        Fl.cfg.menu_curated = true; Fl.cfg.side = nil; frame_float(scr, setmetatable({ name = 'fuback', drawer_model = true }, { __index = o or {} })); end
end
-- the mode button (the Kraken: the side pair's first) up, on the screen, >= 44 pt
local function button(tag, scr, foot)
    local r = Fl.side_rect;
    ok(r ~= nil, tag .. ': the mode button (Kraken) drawn');
    if (r == nil) then return nil; end
    local W, H = scr.W, scr.H;
    ok(r[1] >= 0 and r[2] >= 0 and r[1] + r[3] <= W + 0.5 and r[2] + r[4] <= H + 0.5, tag .. (': on the screen (%d,%d %dx%d of %dx%d)'):format(r[1], r[2], r[3], r[4], W, H));
    ok(math.min(r[3] * 0.5, r[4]) >= 44, tag .. ': 44 pt or more');
    if (foot) then ok(r[2] + r[4] <= foot + 0.5, tag .. (': above the card (its foot %d, the card from %d)'):format(r[2] + r[4], foot)); end
    return r;
end
MOCK.solo, MOCK.alliance_on, MOCK.my_status, MOCK.target_index = true, false, 0, 0;
local NAMES = { 'menuwind', 'myroom', 'confyn', 'comyn', 'shop', 'shopbuy', 'equip', 'query', 'quest01', 'iteminfo', 'mcr1edit', 'zzunknwn' };
for _, sname in ipairs({ 'cover', 'inner', 'cover_land', 'inner_land' }) do
    local scr = SCREENS[sname];
    none(); frames(scr, 4);
    local home = button(sname .. ' nothing up', scr);
    local k = 0;
    for _, name in ipairs(NAMES) do
        for _, rect in ipairs({ 'left', 'right', 'centre' }) do
            k = k + 1;
            game_window(name, ({ 0, 1, 5 })[k % 3 + 1], rect);
            frames(scr, 4);
            local r = button(('%s %s (%s)'):format(sname, name, rect), scr);
            -- (same spot: no state moves it; a game window may not push it about)
            if (r and home) then ok(math.abs(r[1] - home[1]) < 0.5 and math.abs(r[2] - home[2]) < 0.5, ('%s %s (%s): the same spot as with nothing up (%d,%d vs %d,%d)'):format(sname, name, rect, r[1], r[2], home[1], home[2])); end
        end
    end
    -- the moogle's menu as our choices card (a lifted window, kind 1), the host's card from mid-screen to the foot
    none();
    REG.front = 'menu    query   ';
    REG.windows = windows('query', 'centre');
    POP_Y = math.floor(scr.H * 0.55);
    local moogle = { kind = 1, items = { { cap = 'Storage' }, { cap = 'Delivery Box' }, { cap = 'Change Jobs' }, { cap = 'Mog House' }, { cap = 'Nothing' } } };
    frames(scr, 6, { lifted = moogle });
    button(sname .. ' the moogle\'s choices card', scr, POP_Y);
    -- an NPC's line (the bubble), no card top known: the button still there
    none();
    REG.front = 'menu    rem4    ';
    frames(scr, 6, { lifted = { kind = 2, who = 'Moogle', talk = 'Kupo! What can I do for you?' } });
    button(sname .. ' an NPC\'s talk line', scr);
    -- the moogle (Onzozo 12 Dec, "Game window."): talk to it (its line), its menu (myroom) opens: the game's own window
    -- (nothing of ours claims or redraws it: the host's session brings the Touch Controller), the mode button there;
    -- chosen / Back: gone, the button in its place
    none();
    REG.front = 'menu    rem4    ';
    frames(scr, 4, { lifted = { kind = 2, who = 'Moogle', talk = 'Kupo! Welcome home, master!' } });
    button(sname .. ' moogle: its line', scr);
    game_window('myroom', 7, 'left');
    frames(scr, 4);
    ok(Fl.claimed ~= 'myroom' and not Fl.world_claims('menu    myroom  '), sname .. ' moogle: its menu not claimed by us (' .. tostring(Fl.claimed) .. ')');
    local mr = button(sname .. ' moogle: its menu, the game\'s own window', scr);
    if (mr and home) then ok(math.abs(mr[1] - home[1]) < 0.5 and math.abs(mr[2] - home[2]) < 0.5, sname .. ' moogle: the mode button in its place'); end
    none(); frames(scr, 4);
    local back = button(sname .. ' every window closed', scr);
    if (back and home) then ok(math.abs(back[1] - home[1]) < 0.5 and math.abs(back[2] - home[2]) < 0.5, sname .. ': back in its place'); end
end
-- ---- (Onzozo, 12 Dec: "Game window.") NPC menus the game's own window: the setting's migration, once, from the phone's
-- saved file (Onzozo's own settings with "auto" in them, the old default) ----
do
    local ROOT = (os.getenv('TMPDIR') or '/tmp/') .. '/fullui_fuback_' .. tostring(os.time()) .. '/';
    os.execute("mkdir -p '" .. ROOT .. "config/addons/fullui'");
    local src = assert(io.open(HERE .. '/fixtures/phone_rinna.lua', 'rb')); local s = src:read('*a'); src:close();
    local auto = s:gsub('\n    menus = "native",', '\n    menus = "auto",');
    assert(auto ~= s, 'the phone fixture has its menus line');
    local function put(name, body) local f = assert(io.open(ROOT .. 'config/addons/fullui/' .. name .. '.lua', 'wb')); f:write(body); f:close(); end
    put('Mogold', auto);                                                        -- (a file from before: no menus_v)
    put('Mogkept', (auto:gsub('\n    menus = "auto",', '\n    menus = "auto",\n    menus_v = 2,')));   -- (chosen since: kept)
    local root0, name0 = xi.info.root, MOCK.members[0].name;
    xi.info.root = ROOT;
    MOCK.members[0].name = 'Mogold'; frames(SCREENS.inner_land, 2);
    ok(Fl.cfg.menus == 'native' and Fl.cfg.menus_v == 2, 'migration: a saved "auto" from before moves to the game\'s own window once (' .. tostring(Fl.cfg.menus) .. ')');
    MOCK.members[0].name = 'Mogkept'; frames(SCREENS.inner_land, 2);
    ok(Fl.cfg.menus == 'auto', 'migration: "auto" chosen after it is kept (' .. tostring(Fl.cfg.menus) .. ')');
    Fl.cfg.menus = 'native';
    MOCK.members[0].name = name0; xi.info.root = root0;
    local W = require('xi_ui_world');
    ok(not W.claims('menu    myroom  ') and not W.claims('menu    mogext  ') and not W.claims('menu    confyn  '), 'the moogle\'s menus and an NPC\'s yes / no: not ours (the game\'s own window)');
    ok(require('xi_ui_menugate').mode() == 'native', 'NPC choices: the game\'s own window (menus native)');
    local Mk = require('xi_ui_market');
    ok(Mk.claims('menu    shop    ', 0) ~= 'shop' and Mk.claims('menu    shopbuy ', 0) ~= 'shop', 'a shop: the game\'s own window');
end
-- no mode chatter: a mode the app picked (the strip's Full UI button, the sheet), the mode already on, says nothing in
-- the chat log and shows no toast; nor a real change
do
    local UiMode = require('xi_ui_mode');
    local p = UiMode.plan('touch', 'touch', { fullui = 1, game_ok = true });
    ok(p.say == nil, 'the mode already on: nothing said (was "Mode: Touch (already)")');
    local p2 = UiMode.plan('pad', 'touch', { fullui = 0, game_ok = true });
    ok(p2.say == nil and p2.cmd == '/fullui on', 'a change of mode: nothing said, done');
    local p3 = UiMode.plan('touch', 'nope', {});
    ok(p3.refused and p3.say ~= nil, 'a word /ui does not know: the usage (a typed command, answered)');
    local printed, toasts = {}, 0;
    local pr0 = _G.print;
    _G.print = function (...) printed[#printed + 1] = table.concat({ ... }, ' '); end
    local T = require('xi_ui_toast');
    local push0 = T.push;
    T.push = function (t) if (t and t.who == 'Mode') then toasts = toasts + 1; end return push0(t); end
    local uc = rawget(_G, 'fullui_ui_command');
    if (type(uc) == 'function') then
        pcall(uc, 'touch'); pcall(uc, 'touch'); pcall(uc, 'pad'); pcall(uc, 'touch');
    end
    _G.print, T.push = pr0, push0;
    local said = {};
    for _, l in ipairs(printed) do if (l:find('Mode', 1, true) or l:find('[ui]', 1, true)) then said[#said + 1] = l; end end
    ok(type(uc) == 'function', 'fullui_ui_command there');
    ok(#said == 0, 'mode changes: nothing in the chat log (' .. table.concat(said, ' | ') .. ')');
    ok(toasts == 0, 'mode changes: no Mode toast (' .. toasts .. ')');
end
ok(#ERRORS == 0, 'no guarded errors: ' .. table.concat(ERRORS, ' | '));
io.stdout:write(('check_fuback: %d checks, %d failed\n'):format(checks, bad));
os.exit(bad == 0 and 0 or 1);
]==];
arg = { [0] = HERE .. '/run.lua', STAGE, (os.getenv('TMPDIR') or '/tmp') .. '/fullui_fuback' };
local chunk = assert(loadstring(src:sub(1, cut) .. body, '=run.lua+check_fuback'));
chunk();
