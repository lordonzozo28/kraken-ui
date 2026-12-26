--[[ xi_pg_pad.lua (fullui-pad, Onzozo 12 Dec: "omg it just works, but the button mappings aren't right" / "the orientation
of the touch controller face buttons needs to be the same for the 8 bit do"): Layout > Controller, the Bluetooth
controller's page. Opened from Layout (xi_ui_layout L.pad), drawn in Layout's list as Customize is.

  Controller     the connected controller's name (the first that is not the touch controls')
  Press a button the controller as the game gets it, each button lit while it is down (xi.ashita_native.xpad(0): the
                 game's pad 0, XInput, after the face buttons' layout and this controller's remap)
  Face buttons   Automatic / By position / By the letters printed. An 8BitDo on iOS names its buttons by their letters
                 (its A at the right): read by position, the bottom one confirms and the right one cancels, as the
                 Touch Controller's do (runtime/portable/padface.h, the one table both use)
  Confirm button Bottom (the Touch Controller's) / Right (this controller only: its bottom and right swapped)
  Buttons        each button and the game function it does; a tap gives it the next one
  Reset          this controller back to the defaults

Saved by the controller's name by the host (xi.input.controller / controller_set, lua_xi.c: <data dir>/controllers.txt),
in every mode, the game's own map (padsin000, Config > Gamepad) untouched: the Touch Controller keeps it. An app without
xi.input.controller says the page comes with the next app update and changes nothing. Nothing here acts before the
game or sends anything to the server. --]]
local K = require('xi_ui_ios');
local C = K.C;

local P = {};

-- the game's functions in padsin000's order, in FFXiPadConfig.exe's words (its dialog; host/modern.c GAMEPAD_ROWS)
P.FUNCS = {
    [0] = 'Autorun', [1] = 'Macro Palette (Ctrl)', [2] = 'Change View', [3] = 'Macro Palette (Alt)', [4] = 'Heal / Lock Target',
    [5] = 'Cancel', [6] = 'Main Menu', [7] = 'Select / Confirm', [8] = 'Active Window', [9] = 'Hide Menus', [12] = 'Logout',
    [21] = 'Menu Up', [22] = 'Menu Down', [23] = 'Menu Left', [24] = 'Menu Right', [25] = 'Soft Keyboard', [28] = 'Target Nearby NPC',
    [31] = 'Map',
};
-- the order a tap steps through them (then Nothing)
P.CYCLE = { 7, 5, 6, 8, 0, 1, 3, 4, 2, 9, 12, 21, 22, 23, 24, 28, 31 };
-- the game's default map (ffxi.reg padsin000 = FFXiPadConfig.exe's default table): function -> XInput code
P.DEFAULT = { 8, 9, 13, 12, 10, 0, 1, 3, 2, 15, -1, -1, 14, -33, -33, 32, 32, -36, -36, 35, 35, 6, 7, 5, 4, -1, -1 };
-- Config > Gamepad's button names (host/modern.c PAD_BUTTONS) -> XInput code
local CHOICE_CODE = { A = 3, B = 0, X = 1, Y = 2, LB = 8, RB = 11, LT = 9, RT = 12, ['L Stick'] = 10, ['R Stick'] = 13, Start = 14,
    Back = 15, ['D-Pad Up'] = 6, ['D-Pad Down'] = 7, ['D-Pad Left'] = 5, ['D-Pad Right'] = 4 };
-- Config > Gamepad's row labels -> the function
local ROW_FUNC = { ['Select / Confirm'] = 7, Cancel = 5, ['Active Window'] = 8, ['Main Menu'] = 6, Autorun = 0, ['Macro Palette (Ctrl)'] = 1,
    ['Macro Palette (Alt)'] = 3, ['Heal / Lock Target'] = 4, ['Change View'] = 2, ['Target Nearby NPC'] = 28, Map = 31, ['Hide Menus'] = 9,
    Logout = 12, ['Soft Keyboard'] = 25, Up = 21, Down = 22, Left = 23, Right = 24 };

-- the controller's buttons by XInput code (padface.h: the face ones by position; label: what an 8BitDo prints there)
P.BUTTONS = {
    { code = 3, name = 'Bottom', label = 'B', bit = 12 }, { code = 0, name = 'Right', label = 'A', bit = 13 },
    { code = 1, name = 'Left', label = 'Y', bit = 14 }, { code = 2, name = 'Top', label = 'X', bit = 15 },
    { code = 8, name = 'LB', bit = 8 }, { code = 11, name = 'RB', bit = 9 }, { code = 9, name = 'LT', trig = 'lt' }, { code = 12, name = 'RT', trig = 'rt' },
    { code = 6, name = 'D-pad Up', bit = 0 }, { code = 7, name = 'D-pad Down', bit = 1 }, { code = 5, name = 'D-pad Left', bit = 2 },
    { code = 4, name = 'D-pad Right', bit = 3 }, { code = 10, name = 'L stick click', bit = 6 }, { code = 13, name = 'R stick click', bit = 7 },
    { code = 14, name = 'Start', bit = 4 }, { code = 15, name = 'Back', bit = 5 },
};
local BY_CODE = {};
for _, b in ipairs(P.BUTTONS) do BY_CODE[b.code] = b; end

local function api() return type(xi) == 'table' and type(xi.input) == 'table' and type(xi.input.controller) == 'function' and xi.input or nil; end
function P.available() return api() ~= nil; end

-- the game's map now: XInput code -> function (Config > Gamepad's rows when the host has them, else the default)
function P.game_map()
    local by_code = {};
    local I = type(xi) == 'table' and type(xi.input) == 'table' and xi.input or nil;
    local got = false;
    if (I and type(I.pad_row) == 'function') then
        for i = 0, 60 do
            local ok, label, kind, choice = pcall(I.pad_row, i);
            if (not ok or label == nil) then break; end
            local f, c = ROW_FUNC[label], CHOICE_CODE[choice or ''];
            if (f and (tonumber(kind) or 0) > 0) then got = true; if (c and by_code[c] == nil) then by_code[c] = f; end end
        end
    end
    if (not got) then for f = 0, #P.DEFAULT - 1 do local c = P.DEFAULT[f + 1]; if (c >= 0 and c < 16 and by_code[c] == nil) then by_code[c] = f; end end end
    return by_code;
end

-- the controller's settings (nil: none connected or no host support)
function P.current(name)
    local I = api();
    if (not I) then return nil; end
    local ok, c = pcall(I.controller, name);
    return ok and type(c) == 'table' and c or nil;
end

local function identity() local t = {}; for i = 0, 15 do t[i + 1] = i; end return t; end
local function save(c, face, codes)
    local I = api();
    if (not I or not c) then return nil; end
    local ok, r = pcall(I.controller_set, { name = c.name, face = face or c.face, codes = codes or c.codes });
    if (P.flog) then pcall(P.flog, ('controller %s: face %s, codes %s'):format(tostring(c.name), tostring(face or c.face), table.concat(codes or c.codes or {}, ','))); end
    return ok and r or nil;
end
function P.reset(name)
    local c = P.current(name);
    if (c) then return save(c, 'auto', identity()); end
end
function P.set_face(c, face) return save(c, face, nil); end
-- Confirm on the right: this controller's bottom and right swapped (codes 3 and 0), the game's map as it is
function P.confirm_right(c) local k = c and c.codes; return k ~= nil and k[4] == 0 and k[1] == 3; end
function P.set_confirm(c, right)
    local k = {};
    for i = 1, 16 do k[i] = (c.codes and c.codes[i]) or (i - 1); end
    if (right) then k[4], k[1] = 0, 3; else k[4], k[1] = 3, 0; end
    return save(c, nil, k);
end
-- button code b given the next function in P.CYCLE (after the last: nothing, then the first again)
function P.cycle(c, b, map)
    local k = {};
    for i = 1, 16 do k[i] = (c.codes and c.codes[i]) or (i - 1); end
    local now = k[b + 1];
    local f_now = (now >= 0) and map[now] or nil;
    local at = 0;
    for i, f in ipairs(P.CYCLE) do if (f == f_now) then at = i; end end
    local f_next = P.CYCLE[at + 1];
    local code = -1;
    if (f_next) then for cc, ff in pairs(map) do if (ff == f_next) then code = cc; end end end
    if (f_next and code < 0) then return P.cycle_skip(c, b, map, at + 1); end
    k[b + 1] = code;
    return save(c, nil, k);
end
function P.cycle_skip(c, b, map, from)   -- (a function on no button in the game's map: not offered)
    local k = {};
    for i = 1, 16 do k[i] = (c.codes and c.codes[i]) or (i - 1); end
    for i = from + 1, #P.CYCLE do
        for cc, ff in pairs(map) do if (ff == P.CYCLE[i]) then k[b + 1] = cc; return save(c, nil, k); end end
    end
    k[b + 1] = -1;
    return save(c, nil, k);
end

-- what button code b does now: the function's name
function P.does(c, b, map)
    local to = c and c.codes and c.codes[b + 1];
    if (to == nil) then to = b; end
    if (to < 0) then return 'Nothing'; end
    local f = map[to];
    return f and P.FUNCS[f] or 'Nothing';
end

-- the live state: { [bit] = true, lt = 0..255, rt = 0..255 } (P.mock_live in the previews)
function P.live()
    if (P.mock_live) then return P.mock_live; end
    local N = type(xi) == 'table' and xi.ashita_native;
    if (type(N) ~= 'table' or type(N.xpad) ~= 'function') then return nil; end
    local ok, buttons, lt, rt = pcall(N.xpad, 0);
    if (not ok or not buttons) then return nil; end
    local t = { lt = lt or 0, rt = rt or 0 };
    for b = 0, 15 do if (math.floor(buttons / 2 ^ b) % 2 == 1) then t[b] = true; end end
    return t;
end
local function down(live, btn)
    if (not live) then return false; end
    if (btn.trig) then return (tonumber(live[btn.trig]) or 0) > 30; end
    return live[btn.bit] == true;
end

-- the controller drawn: shoulders and triggers, the D-pad, Back / Start, the face diamond, the stick clicks; each lit while down
function P.draw_pad(dl, x, y, w, h, c, live)
    local cx = x + w * 0.5;
    local lit, off, edge = C.tint, C.fill, C.label3;
    local function key(bt, bx, by, bw, bh, r, text)
        local on = down(live, bt);
        K.rect(dl, bx, by, bw, bh, on and lit or off, r);
        if (not on) then K.stroke(dl, bx, by, bw, bh, edge, r, 1); end
        local s = K.fit(text, 11, bw - 2);
        K.text(dl, bx + (bw - K.tw(s, 11)) * 0.5, by + (bh - 11) * 0.5, 11, on and C.on_color or C.label, s);
    end
    local labels = c and c.face_now == 'labels';
    local sw = math.min(56, w * 0.16);
    key(BY_CODE[9], x + 6, y + 4, sw, 20, 8, 'LT');
    key(BY_CODE[8], x + 6, y + 28, sw, 20, 8, 'LB');
    key(BY_CODE[12], x + w - 6 - sw, y + 4, sw, 20, 8, 'RT');
    key(BY_CODE[11], x + w - 6 - sw, y + 28, sw, 20, 8, 'RB');
    local mw = math.min(48, w * 0.15);
    key(BY_CODE[15], cx - 4 - mw, y + 16, mw, 20, 10, 'Back');
    key(BY_CODE[14], cx + 4, y + 16, mw, 20, 10, 'Start');
    local d, gy = math.min(24, w * 0.075), y + h * 0.66;
    local dx = x + w * 0.2;
    key(BY_CODE[6], dx - d * 0.5, gy - d * 1.5, d, d, 5, 'U');
    key(BY_CODE[7], dx - d * 0.5, gy + d * 0.5, d, d, 5, 'D');
    key(BY_CODE[5], dx - d * 1.5, gy - d * 0.5, d, d, 5, 'L');
    key(BY_CODE[4], dx + d * 0.5, gy - d * 0.5, d, d, 5, 'R');
    local fx = x + w * 0.8;
    local function face(code, ox, oy)
        local bt = BY_CODE[code];
        key(bt, fx + ox - d * 0.5, gy + oy - d * 0.5, d, d, d * 0.5, labels and bt.label or bt.name:sub(1, 1));
    end
    face(2, 0, -d); face(3, 0, d); face(1, -d, 0); face(0, d, 0);
    key(BY_CODE[10], cx - 4 - mw, gy + d * 0.6, mw, 20, 10, 'L3');
    key(BY_CODE[13], cx + 4, gy + d * 0.6, mw, 20, 10, 'R3');
end

-- Layout's list when the Controller view is open
function P.sections(ctx, back)
    local rows_back = { { key = 'pad_back', title = 'Back to Layout', title_col = C.tint, toggle = back } };
    local out = { { key = 'pad_back', rows = rows_back, footer = 'Controller. Your Bluetooth controller, saved by its name.' } };
    if (not P.available()) then
        out[#out + 1] = { header = 'Controller', rows = { { key = 'pad_none', title = 'Comes with the next app update', title_col = C.label3,
            sub = 'This app cannot read a controller\'s buttons for Full UI yet', h = 46 } } };
        return out;
    end
    local c = P.current();
    if (c == nil) then
        out[#out + 1] = { header = 'Controller', rows = { { key = 'pad_none', title = 'No controller connected', title_col = C.label2,
            sub = 'Pair one in iOS Settings > Bluetooth, then press a button', h = 46 } } };
        return out;
    end
    local map = P.game_map();
    local live = P.live();
    out[#out + 1] = { header = 'Controller', rows = {
        { key = 'pad_name', title = tostring(c.name), sub = (c.saved and 'Your settings for this controller' or 'The defaults'), h = 46, icon = 'gamepad', icon_bg = C.tint },
    } };
    out[#out + 1] = { header = 'Press a button', footer = 'Each button lights while you press it: what the game gets.', rows = {
        { key = 'pad_live', h = 150, draw = function (dl, x, y, w, h) P.draw_pad(dl, x, y, w, h, c, live); end },
    } };
    local auto_says = (c.auto == 'labels') and 'Reads it by the letters printed on it' or 'Reads it by position';
    out[#out + 1] = { header = 'Face buttons', footer = 'Bottom confirms, right cancels, as on screen.', rows = {
        { key = 'pad_face_auto', title = 'Automatic', sub = auto_says, h = 46, check = (c.face == 'auto'), toggle = function () P.set_face(c, 'auto'); end },
        { key = 'pad_face_pos', title = 'By position', sub = 'Xbox, PlayStation: the button where it is', h = 46, check = (c.face == 'position'), toggle = function () P.set_face(c, 'position'); end },
        { key = 'pad_face_lab', title = 'By the letters printed', sub = 'Nintendo, 8BitDo: A at the right', h = 46, check = (c.face == 'labels'), toggle = function () P.set_face(c, 'labels'); end },
    } };
    local right = P.confirm_right(c);
    out[#out + 1] = { header = 'Confirm button', rows = {
        { key = 'pad_conf_bottom', title = 'Bottom', sub = 'As the Touch Controller', h = 46, check = not right, toggle = function () P.set_confirm(c, false); end },
        { key = 'pad_conf_right', title = 'Right', sub = 'This controller only: bottom cancels', h = 46, check = right, toggle = function () P.set_confirm(c, true); end },
    } };
    local rows = {};
    for _, b in ipairs(P.BUTTONS) do
        local does = P.does(c, b.code, map);
        local changed = c.codes and c.codes[b.code + 1] ~= b.code;
        local title = b.name;
        if (b.label and c.face_now == 'labels') then title = b.name .. ' (' .. b.label .. ')'; end
        rows[#rows + 1] = { key = 'pad_btn_' .. b.code, title = title, value = does, value_col = changed and C.orange or C.label2,
            toggle = function () P.cycle(c, b.code, map); end };
    end
    out[#out + 1] = { header = 'Buttons', rows = rows, footer = 'Tap one for its next function.' };
    out[#out + 1] = { header = 'Reset', rows = {
        { key = 'pad_reset', title = 'Reset to default', title_col = C.tint, toggle = function () P.reset(c.name); end },
    }, footer = 'Saved for ' .. tostring(c.name) .. ', in every mode.' };
    return out;
end

return P;
