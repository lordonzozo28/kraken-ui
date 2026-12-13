-- check_pad.lua (fullui-pad, Onzozo 12 Dec: "the orientation of the touch controller face buttons needs to be the same for
-- the 8 bit do"): Layout > Controller (xi_pg_pad) on the REAL floating layer, with xi.input.controller* as the host
-- gives them (pad_fixture.lua):
--   shapes     the page draws in every gallery shape and on an iPad both ways: the controller's name, the live view,
--              the face buttons' choice, every button's function, Reset; no Lua error
--   live       a button held lights its key (the bottom one, LT): two more lit than at rest
--   by name    a choice is kept for that controller's name only; another controller keeps its defaults; the page
--              shows each one's own; the defaults forget it (nothing saved)
--   confirm    Confirm on the right swaps this controller's bottom and right only (the game's map untouched)
--   remap      a tap on a button gives it the next function
--   reset      Reset to default (its row tapped) forgets the controller
--   degrade    no controller: says so; an app without the binding: "Comes with the next app update", nothing set
--   RENDER=<dir> also writes the renders' recordings there (render.py draws them)
--   build/luajit tools/fullui_preview/check_pad.lua [kraken-ui/ashita]
local STAGE = arg and arg[1] or 'kraken-ui/ashita';
local HERE = (arg and arg[0] or ''):match('^(.*)/') or 'tools/fullui_preview';
local f = assert(io.open(HERE .. '/run.lua', 'rb'));
local src = f:read('*a'); f:close();
local cut = src:find('\n%-+ scenarios\nlocal SC0');
assert(cut, 'check_pad: run.lua has no scenarios marker to cut at');
local body = [==[
ERRORS = ERRORS or {};
local bad, checks = 0, 0;
local function ok(c, what) checks = checks + 1; if (not c) then bad = bad + 1; io.stdout:write('FAIL ', what, '\n'); end end
local Fl = require('xi_ui_float');
local Ly = require('xi_ui_layout');
local Pd = require('xi_pg_pad');
local FX = PAD_FIXTURE;
local RENDER = os.getenv('RENDER');
local O = { name = 'pad', float = true, drawer_model = true, real_band = true };
local cmds, geo;
SCREENS.ipad = SCREENS.ipad or { W = 834, H = 1194, sy = 24, inset = 20 };
SCREENS.ipad_land = SCREENS.ipad_land or { W = 1194, H = 834, sy = 24, inset = 20, land = true, side = 0 };
local function drawn()
    local t = {};
    for _, c in ipairs(cmds or {}) do if (c[1] == 'text' and type(c[5]) == 'string') then t[#t + 1] = c[5]; end end
    return (table.concat(t, ' '):gsub('%s+', ' '));
end
local function has(s) return drawn():find(s, 1, true) ~= nil; end
local function open(scr, foot)
    K.frame(scr.W - 12);
    Fl.pop = nil;
    Ly.gallery_scroll = foot and 'foot' or nil;
    K.scroll_reset('fu_layout');
    Fl.open('Layout', CTX or Fl.ctx or {});
    Ly.pad = true;
    for _ = 1, 3 do cmds, geo = frame_float(scr, O); end
end
-- the rects drawn in the tint (a lit key) inside the live view's row
local function lit_count()
    local n = 0;
    for _, c in ipairs(cmds or {}) do
        if (c[1] == 'rectf' and c[4] == K.C.tint and (c[3][1] - c[2][1]) < 70 and (c[3][2] - c[2][2]) < 40) then n = n + 1; end
    end
    return n;
end
local function save_as(name, scr) if (RENDER) then save(name, scr, cmds, geo); end end
local function fresh() FX.store, FX.connected = {}, '8BitDo Pro 3'; Pd.mock_live = nil; end

local SHAPES = { 'cover', 'inner', 'cover_land', 'inner_land', 'ipad', 'ipad_land' };
for _, sn in ipairs(SHAPES) do
    local scr = SCREENS[sn];
    fresh();
    local e0 = #ERRORS;
    open(scr);
    ok(#ERRORS == e0, sn .. ': a Lua error drawing the page: ' .. tostring(ERRORS[#ERRORS]));
    ok(has('8BitDo Pro 3'), sn .. ': the controller\'s name');
    ok(has('PRESS A BUTTON') or has('Press a button'), sn .. ': the live view\'s header');
    if (not scr.land) then ok(has('Automatic') and has('By position'), sn .. ': the face buttons\' choice'); end
    local rest = lit_count();   -- (the page's other small tinted squares: the controller's icon)
    save_as('pad/pad_' .. sn, scr);
    Pd.mock_live = { [12] = true, lt = 255, rt = 0 };
    open(scr);
    ok(lit_count() - rest == 2, sn .. ': the bottom button and LT held: ' .. (lit_count() - rest) .. ' keys lit, want 2');
    save_as('pad/pad_pressed_' .. sn, scr);
    Pd.mock_live = nil;
    open(scr, true);
    ok(has('Reset to default'), sn .. ': Reset at the foot');
    ok(has('Logout') and has('Hide Menus'), sn .. ': the buttons\' functions');
    save_as('pad/pad_foot_' .. sn, scr);
end

-- the face buttons by name: the 8BitDo's choice is its own
fresh();
local c = Pd.current();
ok(c and c.name == '8BitDo Pro 3' and c.face == 'auto' and c.face_now == 'labels' and not c.saved, '8BitDo: automatic, read by its letters, nothing saved');
ok(Pd.does(c, 3, Pd.game_map()) == 'Select / Confirm' and Pd.does(c, 0, Pd.game_map()) == 'Cancel', 'by position: bottom confirms, right cancels');
ok(Pd.does(c, 1, Pd.game_map()) == 'Main Menu' and Pd.does(c, 2, Pd.game_map()) == 'Active Window', 'left the main menu, top the active window');
Pd.set_face(c, 'position');
ok(FX.store['8BitDo Pro 3'] and FX.store['8BitDo Pro 3'].face == 'position', 'By position kept for the 8BitDo');
local x = Pd.current('Xbox Wireless Controller');
ok(x and x.face == 'auto' and x.face_now == 'position' and not x.saved, 'another controller keeps its defaults');
FX.connected = 'Xbox Wireless Controller';
open(SCREENS.inner);
ok(has('Xbox Wireless Controller') and has('The defaults'), 'the page shows the Xbox one\'s own');
FX.connected = '8BitDo Pro 3';
open(SCREENS.inner);
ok(has('Your settings for this controller'), 'and the 8BitDo\'s, saved');
Pd.set_face(Pd.current(), 'auto');
ok(FX.store['8BitDo Pro 3'] == nil, 'Automatic again: the defaults, nothing saved');

-- Confirm on the right, this controller only
fresh();
Pd.set_confirm(Pd.current(), true);
c = Pd.current();
ok(Pd.confirm_right(c) and Pd.does(c, 3, Pd.game_map()) == 'Cancel' and Pd.does(c, 0, Pd.game_map()) == 'Select / Confirm', 'Confirm right: right confirms, bottom cancels');
ok(Pd.current('Xbox Wireless Controller').codes[4] == 3, 'another controller untouched');
Pd.set_confirm(Pd.current(), false);
ok(FX.store['8BitDo Pro 3'] == nil, 'Confirm bottom again: the defaults');

-- a tap gives a button the next function
fresh();
c = Pd.current();
local map = Pd.game_map();
Pd.cycle(c, 8, map);   -- LB: Autorun -> the next in P.CYCLE (Macro Palette (Ctrl))
c = Pd.current();
ok(Pd.does(c, 8, map) == 'Macro Palette (Ctrl)', 'LB tapped: ' .. Pd.does(c, 8, map));
open(SCREENS.inner, true);
ok(has('Macro Palette (Ctrl)'), 'the new function on its row');

-- Reset (the row tapped through the layer)
local function tap_text(scr, text)
    for _, cm in ipairs(cmds or {}) do
        if (cm[1] == 'text' and cm[5] == text) then
            frame_float(scr, setmetatable({ press = { cm[2][1] + 4, cm[2][2] + 6 } }, { __index = O }));
            frame_float(scr, setmetatable({ keep_touch = true }, { __index = O }));
            for _ = 1, 2 do cmds, geo = frame_float(scr, O); end
            return true;
        end
    end
    return false;
end
ok(FX.store['8BitDo Pro 3'] ~= nil, 'something to reset');
open(SCREENS.inner, true);
ok(tap_text(SCREENS.inner, 'Reset to default'), 'Reset drawn to tap');
ok(FX.store['8BitDo Pro 3'] == nil, 'Reset to default forgets the controller');
ok(not Pd.current().saved, 'and the page reads its defaults');

-- degrade
fresh();
FX.connected = nil;
open(SCREENS.inner);
ok(has('No controller connected'), 'none connected: said');
FX.connected = '8BitDo Pro 3';
local kc, ks = xi.input.controller, xi.input.controller_set;
xi.input.controller, xi.input.controller_set = nil, nil;
local sets = FX.sets;
open(SCREENS.inner);
ok(has('Comes with the next app update'), 'an app without the binding: said');
ok(Pd.reset('8BitDo Pro 3') == nil and FX.sets == sets, 'and nothing set');
xi.input.controller, xi.input.controller_set = kc, ks;

fresh();
Ly.pad = false; Ly.gallery_scroll = nil; Fl.pop = nil;
io.stdout:write(('check_pad: %d checks, %d failed\n'):format(checks, bad));
os.exit(bad == 0 and 0 or 1);
]==];
arg = { [0] = HERE .. '/run.lua', STAGE, os.getenv('RENDER') or ((os.getenv('TMPDIR') or '/tmp') .. '/fullui_pad') };
local chunk = assert(loadstring(src:sub(1, cut) .. body, '=run.lua+check_pad'));
chunk();
