-- realbind.lua: run by build/realbind (realbind.cpp: the app's own ImGui Lua binding, a real ImGui frame shaped as
-- gui.cpp's floating layer). Three parts, any failure fails the run:
--   1. the contract: each imgui call the staged libs make, with their argument shapes; what each returns, against
--      what run.lua's mock returns (the doubles must answer in the same shapes as the phone)
--   2. ImGui's real press order: overlapping zones in one window, the job's page (a sibling child after the strip)
--      over the strip's zones, a tap through K.zone (down a frame, up a frame) - the rules run.lua's mock assumes
--   3. run.lua's every state (REALBIND mode): each call also made on the real binding
-- Usage: build/realbind tools/fullui_preview/realbind/realbind.lua <kraken-ui/ashita> <phone addons/libs dir> <rec dir>
local STAGE, PHONELIBS, REC = arg[1], arg[2], arg[3];
local HERE = (arg[0]:match('^(.*)/') or '.');
local fails, notes = {}, {};
local function fail(what, err) fails[#fails + 1] = what .. ': ' .. tostring(err); end
local function check(cond, what) if (not cond) then fail('contract', what); end end

AshitaCore = setmetatable({ GetGuiManager = function () return XI_MANAGER(); end, GetInstallPath = function () return '/nonexistent-realbind/'; end },
    { __index = function () return function () return nil; end; end });
package.path = PHONELIBS .. '/?.lua;' .. package.path;
local imgui = require('imgui');   -- the phone's libs/imgui.lua over the binding
package.loaded['imgui'] = nil;     -- (run.lua puts its own in place later)
local FONT = XI_FONT();

-------------------------------------------------------------------------------- 1. the contract
local function nums(n, ...)
    if (select('#', ...) < n) then return false; end
    for i = 1, n do if (type((select(i, ...))) ~= 'number') then return false; end end
    return true;
end
XI_FRAME(669, 951);
do
    local dl = imgui.GetWindowDrawList();
    check(dl ~= nil, 'GetWindowDrawList: nil');
    check(nums(2, imgui.GetCursorScreenPos()), 'GetCursorScreenPos: not two numbers (the mock gives two)');
    check(nums(2, imgui.GetMousePos()), 'GetMousePos: not two numbers');
    check(nums(2, imgui.GetMouseDragDelta(0)), 'GetMouseDragDelta: not two numbers');
    check(nums(2, imgui.CalcTextSize('Hi')), 'CalcTextSize: not two numbers');
    check(type(imgui.GetFontSize()) == 'number', 'GetFontSize: not a number');
    check(type(imgui.GetIO().DeltaTime) == 'number', 'GetIO().DeltaTime: not a number');
    check(imgui.GetFont() ~= nil, 'GetFont: nil');
    imgui.SetCursorScreenPos({ 10, 10 });
    local x, y = imgui.GetCursorScreenPos();
    check(math.abs(x - 10) < 0.01 and math.abs(y - 10) < 0.01, 'SetCursorScreenPos({x, y}) then Get: ' .. tostring(x) .. ',' .. tostring(y));
    check(type(imgui.InvisibleButton('##rb_a', { 20, 20 })) == 'boolean', 'InvisibleButton: not a boolean');
    check(type(imgui.IsItemActive()) == 'boolean', 'IsItemActive: not a boolean');
    check(type(imgui.IsMouseReleased(0)) == 'boolean', 'IsMouseReleased: not a boolean');
    check(type(imgui.IsMouseDown(0)) == 'boolean', 'IsMouseDown: not a boolean');
    imgui.PushID('x'); imgui.PopID();
    imgui.PushClipRect({ 0, 0 }, { 100, 100 }, true); imgui.PopClipRect();
    imgui.SetWindowFontScale(1.0);
    imgui.Dummy({ 1, 1 });
    -- the text size object (xi.panel.font): .x / .y; what [1] gives (the mock's must give the same)
    local sz = FONT:CalcTextSizeA(18, 1e30, 0, 'Hello');
    check(type(sz) == 'userdata', 'font:CalcTextSizeA: ' .. type(sz) .. ', not an object');
    check(type(sz.x) == 'number' and type(sz.y) == 'number', 'font:CalcTextSizeA: no .x / .y');
    local ok1, v1 = pcall(function () return sz[1]; end);
    notes[#notes + 1] = ('the real ImVec2: [1] %s'):format(ok1 and ('gives ' .. tostring(v1)) or ('raises: ' .. tostring(v1)));
    REAL_V2_INDEX = { ok = ok1, v = v1 };
    -- the draw list, as the staged libs call it
    local W = 0xFFFFFFFF;
    local calls = {
        { 'AddRectFilled', { 1, 1 }, { 9, 9 }, W, 4 }, { 'AddRectFilled', { 1, 1 }, { 9, 9 }, W, 4, 0x30 },
        { 'AddRect', { 1, 1 }, { 9, 9 }, W, 4, 0, 1 }, { 'AddLine', { 1, 1 }, { 9, 9 }, W, 1 },
        { 'AddCircle', { 5, 5 }, 4, W, 0, 1.5 }, { 'AddCircleFilled', { 5, 5 }, 4, W }, { 'AddCircleFilled', { 5, 5 }, 4, W, 24 },
        { 'AddEllipse', { 5, 5 }, { 4, 2 }, W, 0, 0, 1 }, { 'AddTriangleFilled', { 1, 1 }, { 9, 1 }, { 5, 9 }, W },
        { 'AddRectFilledMultiColor', { 1, 1 }, { 9, 9 }, W, W, 0, 0 },
        { 'AddText', FONT, 18, { 1, 1 }, W, 'Hello' }, { 'AddText', { 1, 1 }, W, 'Hello' },
        { 'AddImage', 4242, { 1, 1 }, { 9, 9 } }, { 'AddImage', 4242, { 1, 1 }, { 9, 9 }, { 0, 0 }, { 1, 1 }, W },
        { 'AddImageRounded', 4242, { 1, 1 }, { 9, 9 }, { 0, 0 }, { 1, 1 }, W, 3 },
        { 'PushClipRect', { 0, 0 }, { 50, 50 } }, { 'PopClipRect' }, { 'PushClipRect', { 0, 0 }, { 50, 50 }, true }, { 'PopClipRect' },
        { 'PathClear' }, { 'PathArcTo', { 5, 5 }, 4, 0, 3.14, 12 }, { 'PathStroke', W, 0, 2 },
    };
    for _, c in ipairs(calls) do
        local name = c[1];
        local ok, err = pcall(dl[name], dl, unpack(c, 2));
        check(ok, 'dl:' .. name .. ': ' .. tostring(err));
    end
    -- a string texture (the previews' names): what the phone would do with one (never given one there)
    local okS, errS = pcall(dl.AddImage, dl, 'XI:x', { 1, 1 }, { 9, 9 });
    notes[#notes + 1] = 'a string texture: ' .. (okS and 'accepted (TexID 0)' or ('raises: ' .. tostring(errS)));
    -- xi_ui_ios itself on the binding: its primitives, its fonts from xi.panel.font
end
XI_END();

-------------------------------------------------------------------------------- 2. ImGui's press order
-- frames: the finger over (x, y), then down, then up; draw() makes the zones each frame and returns who is active
local function gesture(x, y, draw)
    local seen = {};
    XI_FRAME(669, 951, x, y, false); draw(seen, 'hover'); XI_END();
    XI_FRAME(669, 951, x, y, true); draw(seen, 'down'); XI_END();
    XI_FRAME(669, 951, x, y, true); draw(seen, 'held'); XI_END();
    XI_FRAME(669, 951, x, y, false); draw(seen, 'up'); XI_END();
    return seen;
end
local function zone(seen, phase, id, x, y, w, h)
    imgui.SetCursorScreenPos({ x, y });
    imgui.InvisibleButton(id, { w, h });
    if (imgui.IsItemActive()) then seen[phase] = id; end
end
-- a) two overlapping zones in one window: the first made under the finger takes the press (run.lua's HOVERED rule)
local a = gesture(75, 75, function (s, ph) zone(s, ph, '##first', 0, 0, 100, 100); zone(s, ph, '##second', 50, 50, 100, 100); end);
check(a.held == '##first', 'overlap in one window: the press went to ' .. tostring(a.held) .. ', the mock gives ##first');
-- b) the job's page (a sibling child made after the strip's) over a strip zone: the page's zone takes it
local b = gesture(150, 150, function (s, ph)
    zone(s, ph, '##strip_wide', 0, 0, 669, 900);
    XI_PAGE(100, 100, 200, 200, function () zone(s, ph, '##page_tile', 100, 100, 200, 200); end);
end);
check(b.held == '##page_tile', 'the job\'s page over the strip: the press went to ' .. tostring(b.held) .. ', the mock gives the page');
-- c) a zone made after a screen-wide catcher (made first) is never pressed: run.lua's tap test makes the catcher last
local c = gesture(30, 30, function (s, ph) zone(s, ph, '##catcher', 0, 0, 669, 951); zone(s, ph, '##button', 10, 10, 60, 60); end);
check(c.held == '##catcher', 'a catcher made first takes the press (' .. tostring(c.held) .. '): the staged code must make catchers last');
-- d) K.zone on the binding: down, held, up is one tap (with the staged xi_ui_ios, its fonts the real one)
xi = { panel = { font = function () return FONT; end }, clock = os.clock };
package.path = STAGE .. '/addons/libs/?.lua;' .. package.path;
package.loaded['imgui'] = imgui;
local K = require('xi_ui_ios');
local tapped = false;
local function kdraw()
    K.frame(669); K.tick();
    local z = K.zone('##kz', 100, 100, 80, 44);
    if (K.hit(z, 'tap', 100, 100, 80, 44)) then tapped = true; end
    local dl = imgui.GetWindowDrawList();
    K.text(dl, 100, 100, 17, K.C.label, 'Tap me');
    K.glass(dl, 10, 10, 200, 60, 14, 'regular', 2);
    K.glyph(dl, 'chevron_d', 50, 50, 20, K.C.label, 1.5);
end
XI_FRAME(669, 951, 120, 120, false); kdraw(); XI_END();
XI_FRAME(669, 951, 120, 120, true); kdraw(); XI_END();
XI_FRAME(669, 951, 120, 120, true); kdraw(); XI_END();
XI_FRAME(669, 951, 120, 120, false); kdraw(); XI_END();
XI_FRAME(669, 951, 120, 120, false); kdraw(); XI_END();
check(tapped, 'K.zone on the real binding: down, held, up gave no tap');
-- e) (round 13) a finger as the phone gives it (gui.cpp: TouchScreen events queued between frames, the mouse away the
-- frame after a lift): a tap at the game's frame rate, a quick tap (down and up between two frames), a slow one
local function touch_tap(frames_between, label)
    tapped = false;
    XI_TOUCH(1, 120, 120);
    for _ = 1, frames_between do XI_FRAME(669, 951, true); kdraw(); XI_END(); end
    XI_TOUCH(2, 120, 120);
    for _ = 1, 4 do XI_FRAME(669, 951, true); kdraw(); XI_END(); end
    check(tapped, 'K.zone with the phone\'s touch events (' .. label .. '): no tap');
end
touch_tap(0, 'down and up between two frames');
touch_tap(1, 'one frame held');
touch_tap(6, 'a slow tap, six frames held');
package.loaded['xi_ui_ios'] = nil;
xi = nil;

for _, n in ipairs(notes) do io.stderr:write('realbind: ', n, '\n'); end
local n_contract = #fails;
io.stderr:write(('realbind: contract and press order: %d failures\n'):format(n_contract));

-------------------------------------------------------------------------------- 3. every state, on the real binding too
local real_fails, first = {}, {};
REALBIND = {
    imgui = imgui, font = FONT,
    frame = function () if (REALBIND.drive) then XI_FRAME(1200, 1200, true); else XI_FRAME(1200, 1200); end end,
    fail = function (what, err)
        real_fails[what] = (real_fails[what] or 0) + 1;
        if (first[what] == nil) then first[what] = tostring(err); end
    end,
};
package.loaded['imgui'] = nil;
arg = { [0] = HERE .. '/../run.lua', STAGE, REC };
local ok, err = pcall(dofile, HERE .. '/../run.lua');   -- (it exits the process itself on a recorded preview error)
XI_END();
if (not ok) then fail('run.lua', err); end
local nreal = 0;
for what, n in pairs(real_fails) do nreal = nreal + 1; fail('real ' .. what, n .. 'x, first: ' .. first[what]); end
io.stderr:write(('realbind: every state on the real binding: %d draw-list and %d imgui calls made there, %d kinds of failure; ImGui assertions %d\n'):format(
    REALBIND.calls or 0, REALBIND.icalls or 0, nreal, XI_ASSERTS()));
if ((REALBIND.calls or 0) < 10000) then fail('realbind', 'too few calls reached the real binding'); end
for _, f in ipairs(fails) do io.stderr:write('REALBIND FAIL ', f, '\n'); end
return #fails;
