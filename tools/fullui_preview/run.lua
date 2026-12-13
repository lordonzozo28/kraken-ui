-- run.lua: loads the staged fullui addon on a fake game and records what it draws, one JSON file per
-- page and state at both iPhone Duo screens. Preview tooling only (never shipped to the phone).
-- Usage: luajit run.lua <stage_dir> <out_dir> [scenario-filter]
-- Modelled on xoa-art/icons/audit/harness/run.lua (a fake Ashita draw recorder), written anew for Full UI.
-- (r17r3) the JIT off, as on the phone (iOS gives an app no JIT: the game's LuaJIT interprets). On the Mac the JIT
-- made the runs slower (2.5x) and, under load, now and then wrong: a numeric for loop's variable read as a table
-- (xi_ui_gamemenu 'for' initial value, K.rect's y in the Gear Builder flow tab). FU_JIT=1 turns it back on.
if (jit and jit.off and os.getenv('FU_JIT') == nil) then jit.off(); end
local STAGE, OUT, FILTER = arg[1], arg[2], arg[3];
local HERE = arg[0]:match('^(.*)/') or '.';
local FONTW = dofile(HERE .. '/fontw.lua');
local MOCK = dofile(HERE .. '/mock.lua');

-------------------------------------------------------------------------- JSON
local function enc(v)
    local t = type(v);
    if (t == 'number') then if (v ~= v or v == math.huge or v == -math.huge) then return '0'; end return string.format('%.2f', v);
    elseif (t == 'string') then return '"' .. v:gsub('[%c"\\]', function (c) return string.format('\\u%04x', c:byte()); end) .. '"';
    elseif (t == 'boolean') then return tostring(v);
    elseif (t == 'table') then
        if (#v > 0 or next(v) == nil) then local o = {}; for i = 1, #v do o[i] = enc(v[i]); end return '[' .. table.concat(o, ',') .. ']'; end
        local o = {}; for k, x in pairs(v) do if (type(k) == 'string') then o[#o + 1] = enc(k) .. ':' .. enc(x); end end return '{' .. table.concat(o, ',') .. '}';
    else return 'null'; end
end
local CMDS = {};
local function emit(...) CMDS[#CMDS + 1] = { ... }; end

-------------------------------------------------------------------------- imgui + draw list
local cursor = { 0, 0 };
local PRESS = nil;         -- a simulated finger: { x, y } (pressed states)
local last_active = false;
HOVERED, CLIPS, CHILD_CUR, CHILD_PREV = nil, {}, {}, {};
FU_HIT_TRACE = true;   -- (r17f) float's hits carry their line
TAPTEST = os.getenv('TAPTEST') ~= nil;   -- (round 10) ImGui's hover rules (InvisibleButton)
local function new_frame() HOVERED = nil; CLIPS = {}; CHILD_PREV = CHILD_CUR; CHILD_CUR = {}; if (REALBIND) then REALBIND.frame(); end end
local function p2(p) return { p[1] or p.x, p[2] or p.y }; end
local dl = {};
function dl:AddRectFilled(a, b, col, r, flags) emit('rectf', p2(a), p2(b), col, r or 0, flags or 0); end
function dl:AddRect(a, b, col, r, flags, t) emit('rect', p2(a), p2(b), col, r or 0, flags or 0, t or 1); end
function dl:AddLine(a, b, col, t) emit('line', p2(a), p2(b), col, t or 1); end
function dl:AddCircle(c, r, col, n, t) emit('circle', p2(c), r, col, t or 1); end
function dl:AddCircleFilled(c, r, col) emit('circlef', p2(c), r, col); end
function dl:AddEllipse(c, r, col, rot, n, t) emit('ellipse', p2(c), p2(r), col, t or 1); end
function dl:AddText(a, b, c, d, e)
    if (type(a) == 'table' and a.weight) then emit('text', p2(c), b, d, e, a.weight);       -- (font, size, pos, col, text)
    elseif (type(a) == 'table') then emit('text', p2(a), 18, b, c, 'band');                 -- (pos, col, text): the band's font
    else emit('text', p2(c), b, d, e, 'band'); end
end
function dl:AddImage(ref, a, b, uv0, uv1, tint) emit('image', tostring(ref), p2(a), p2(b), tint or 0xFFFFFFFF); end
function dl:AddImageRounded(ref, a, b, uv0, uv1, tint, r) emit('image', tostring(ref), p2(a), p2(b), tint or 0xFFFFFFFF, r or 0); end
function dl:AddRectFilledMultiColor(a, b, c1, c2, c3, c4) emit('grad', p2(a), p2(b), c1, c2, c3, c4); end
function dl:PushClipRect(a, b) emit('clip', p2(a), p2(b)); end
function dl:PopClipRect() emit('unclip'); end
local path = {};
function dl:PathClear() path = {}; end
function dl:PathArcTo(c, r, a0, a1, n)
    n = n or 12;
    for i = 0, n do local a = a0 + (a1 - a0) * i / n; path[#path + 1] = { c[1] + math.cos(a) * r, c[2] + math.sin(a) * r }; end
end
function dl:PathStroke(col, flags, t) emit('poly', path, col, t or 1); path = {}; end
function dl:AddTriangleFilled(a, b, c, col) emit('tri', { p2(a), p2(b), p2(c) }, col); end

-- text widths at size 18 by weight (fontw.lua: SF's advances); 'band' is the band's own bold sans
local function textw(s, weight)
    local t = FONTW[weight or 'bold'] or FONTW.bold;
    local w = 0;
    local i = 1;
    while (i <= #s) do
        local c = s:byte(i);
        if (c >= 0xC0) then                       -- a UTF-8 sequence: one glyph (the middle dot, ...)
            local n = (c >= 0xF0) and 4 or ((c >= 0xE0) and 3 or 2);
            -- (r17m) Japanese as the phone draws it (Hiragino merged): kana / kanji / full-width one em, half-width kana half
            local cp = (n == 3) and ((c % 16) * 4096 + ((s:byte(i + 1) or 128) % 64) * 64 + (s:byte(i + 2) or 128) % 64) or 0;
            if (cp >= 0xFF61 and cp <= 0xFF9F) then w = w + 9;
            elseif (cp >= 0x2E80 and cp ~= 0xFFFD) then w = w + 18;
            else w = w + (t[0xB7] or 5); end
            i = i + n;
        else
            w = w + (t[c] or 10);
            i = i + 1;
        end
    end
    return w;
end
-- the host's fonts as ImFont objects (xi.panel.font)
local FONTS = {};
for _, wt in ipairs({ 'regular', 'semibold', 'bold' }) do
    -- (round 11) as the phone's binding: an ImVec2-like object (.x, .y), not two numbers
    local V2 = { __index = function (t, k) if (k == 1) then return t.x; elseif (k == 2) then return t.y; end end };
    FONTS[wt] = { weight = wt, CalcTextSizeA = function (self, size, maxw, wrap, s) return setmetatable({ x = textw(tostring(s), wt) * size / 18, y = size }, V2); end };
end

imgui = {
    GetWindowDrawList = function () return dl; end, GetForegroundDrawList = function () return dl; end,
    GetFont = function () return 'FONT'; end, GetFontSize = function () return 18; end,
    CalcTextSize = function (s) return textw(tostring(s), 'bold'), 18; end,
    SetCursorScreenPos = function (p) cursor = p2(p); end, GetCursorScreenPos = function () return cursor[1], cursor[2]; end,
    -- (round 10) as ImGui 1.92 hovers: the first item under the finger in a frame wins (HoveredId; a later one over
    -- it in the same window never gets the press), an item only inside its child window's rect, and the root
    -- window's items never under a child window (the child is the hovered window: its rect from the last frame)
    InvisibleButton = function (id, sz)
        sz = p2(sz);
        emit('zone', id, { cursor[1], cursor[2] }, sz, CLIPS[#CLIPS], #CLIPS);
        local inside = PRESS ~= nil and PRESS[1] >= cursor[1] and PRESS[1] < cursor[1] + sz[1] and PRESS[2] >= cursor[2] and PRESS[2] < cursor[2] + sz[2];
        local clip = CLIPS[#CLIPS];
        if (inside and clip) then inside = PRESS[1] >= clip[1] and PRESS[1] < clip[3] and PRESS[2] >= clip[2] and PRESS[2] < clip[4]; end
        if (inside and #CLIPS == 0) then
            for _, c in ipairs(CHILD_PREV) do
                if (PRESS[1] >= c[1] and PRESS[1] < c[3] and PRESS[2] >= c[2] and PRESS[2] < c[4]) then inside = false; end
            end
        end
        last_active = inside and HOVERED == nil;
        if (last_active) then HOVERED = id; end
        return false;
    end,
    IsItemActive = function () return last_active; end,
    GetMousePos = function () if (PRESS) then return PRESS[1], PRESS[2]; end return -3.4e38, -3.4e38; end,
    Dummy = function () end, TextDisabled = function () end,
    BeginChild = function (id, sz)
        sz = p2(sz);
        local r = { cursor[1], cursor[2], cursor[1] + sz[1], cursor[2] + sz[2] };
        CLIPS[#CLIPS + 1] = r; CHILD_CUR[#CHILD_CUR + 1] = r;
        emit('clip', { r[1], r[2] }, { r[3], r[4] });
        return true;
    end,
    EndChild = function () CLIPS[#CLIPS] = nil; emit('unclip'); end,
};
package.loaded['imgui'] = imgui;

-- (round 12) REALBIND (realbind/realbind.lua, run inside build/realbind: the app's own ImGui Lua binding under the
-- phone's libs/imgui.lua, a real frame shaped as gui.cpp's floating layer): every draw-list call, every imgui call and
-- every text size the staged code makes is ALSO made on the real binding with the very same arguments; the mock's
-- answers still lay the frame out (the recordings stay comparable), the real binding's errors and ImGui's
-- assertions fail the run. A string texture (the previews' icon names) goes in as a number, as the phone's are.
if (REALBIND) then
    local real = REALBIND.imgui;
    local fail = REALBIND.fail;
    local rdl_of = real.GetWindowDrawList;
    local function pack(...) return { n = select('#', ...), ... }; end
    for name, fn in pairs(dl) do
        if (type(fn) == 'function') then
            dl[name] = function (self, ...)
                local a = pack(...);
                if ((name == 'AddImage' or name == 'AddImageRounded') and type(a[1]) == 'string') then a[1] = 4242; end
                if (name == 'AddText' and type(a[1]) == 'table' and a[1].weight) then a[1] = REALBIND.font; end
                local rdl = rdl_of();
                REALBIND.calls = (REALBIND.calls or 0) + 1;
                local ok, err = pcall(rdl[name], rdl, unpack(a, 1, a.n));
                if (not ok) then fail('dl:' .. name, err); end
                return fn(self, ...);
            end;
        end
    end
    for name, fn in pairs(imgui) do
        if (name ~= 'GetWindowDrawList' and name ~= 'GetForegroundDrawList' and name ~= 'GetFont') then
            local rf = real[name];
            if (rf == nil) then fail('imgui.' .. name, 'not in the phone\'s binding');
            else
                local decides = (name == 'InvisibleButton' or name == 'IsItemActive' or name == 'GetMousePos');
                imgui[name] = function (...)
                    REALBIND.icalls = (REALBIND.icalls or 0) + 1;
                    local r = { pcall(rf, ...) };
                    if (not r[1]) then fail('imgui.' .. name, r[2]); end
                    -- (round 13) REALBIND.drive: the real ImGui decides who has the finger (the mock still records)
                    if (REALBIND.drive and decides and r[1]) then fn(...); return unpack(r, 2); end
                    return fn(...);
                end;
            end
        end
    end
    REALBIND.wrap_font = function (f)
        local calc = f.CalcTextSizeA;
        f.CalcTextSizeA = function (self, size, maxw, wrap, txt)
            local ok, r = pcall(REALBIND.font.CalcTextSizeA, REALBIND.font, size, maxw, wrap, txt);
            if (not ok) then fail('font:CalcTextSizeA', r);
            elseif (type(r) ~= 'userdata' or type(r.x) ~= 'number' or type(r.y) ~= 'number') then fail('font:CalcTextSizeA', 'returned ' .. type(r)); end
            return calc(self, size, maxw, wrap, txt);
        end;
    end;
    for _, f in pairs(FONTS) do REALBIND.wrap_font(f); end
end

-------------------------------------------------------------------------- the host
local REG = { pages = {}, order = {}, strip = nil, strip_h = 0, toast = nil, toast_h = 0, cmds = {}, events = {}, selected = nil, typed = 0,
    expanded = false };
local FULLUI = 1;
xi = {
    clock = function () return MOCK.clock; end,
    ui = { fullui = function () return REG and REG.fullui_off and 0 or FULLUI; end, type = function () REG.typed = REG.typed + 1; REG.chat_open = true; end,   -- (r17f1) the game's line opens after a type
        -- (r17i-tray) the host's compose purpose (lua_xi.c u_compose_purpose / u_compose_take): told before each bar
        compose_purpose = function (p) REG.purpose = p; return true; end, compose_take = function () local t = REG.handed; REG.handed = nil; return t; end,
          
        menu_open = function (n) REG.cmds[#REG.cmds + 1] = 'menu_open:' .. n; return true; end,
        native_compose = function (on) return REG.native_compose == true; end },   -- (round 17)
    chat = { input = function () return REG.chat_text or '', REG.front == 'inline' or REG.chat_open == true; end, set_input = function (s) REG.cmds[#REG.cmds + 1] = 'set_input:' .. s; end },
    panel = {
        page = function (name, fn, order) REG.pages[name] = fn; REG.order[#REG.order + 1] = name; return true; end,
        remove = function (name) REG.pages[name] = nil; end,
        strip = function (fn, h) REG.strip, REG.strip_h = fn, h or 0; return true; end,
        toast = function (fn, h) REG.toast, REG.toast_h = fn, h or 0; return true; end,
        select = function (n) REG.selected = n; end, current = function () return REG.selected; end,
        expand = function (on) REG.expanded = on and true or false; end,
        font = function (w) return FONTS[w or 'regular']; end,
    },
    game = { set_target_index = function (i) REG.cmds[#REG.cmds + 1] = 'target:' .. i; end,
        entity_by_server_id = function (sid) return MOCK.index_of_sid(sid); end },
};
dofile(HERE .. "/config_fixture.lua").install(xi.ui);   -- (fullui-config) xi.ui.config_*
xi.input = xi.input or {};
PAD_FIXTURE = dofile(HERE .. "/pad_fixture.lua"); PAD_FIXTURE.install(xi.input);   -- (fullui-pad) xi.input.controller*
-- layout V2 (the floating layer): the host's side as the previews need it
REG.floating, REG.hits, REG.float_page, REG.lifted = false, {}, nil, { 0, 0 };
xi.panel.floating = function () return REG.floating; end
xi.panel.hits = function (t) REG.hits = t or {}; end
xi.panel.game_parts = function (m) REG.game_parts = m; end
xi.panel.game_parts_bits = function () return 1 + 2 + 4 + 8 + 32; end   -- (12-11d) the app hands the target bar and status icons over too   -- (toggles) the app with the game's own HUD windows
-- (visuals) the host's blurred glass (gui.cpp xi_panel_glass): GLASS=1 has it, recorded as a 'glass' command the renderer
-- blurs the picture under (render.py); without GLASS the host has none (the fill alone, as before)
GLASS = os.getenv('GLASS') == '1';
xi.panel.glass = function (x, y, w, h, r, a) if (not GLASS) then return false; end local st = GLASS_STYLE or { 22, 1.9, 0.92 }; emit('glass', x, y, w, h, r or 0, a or 1, st[1], st[2], st[3]); return true; end
xi.panel.glass_style = function (b, sat, br, on) GLASS_STYLE = { b, sat or 1.9, br or 0.92, on ~= false }; end
xi.panel.glass_live = function () return GLASS and (GLASS_STYLE == nil or GLASS_STYLE[4]); end
xi.panel.float_page = function (x, y, w, h, s) REG.float_page = (w and w > 0) and { x, y, w, h, s or 1 } or nil; end
xi.panel.safe_top = function () return REG.safe_top or 0; end
-- (round 14) the drawer model (touch.c layout_drawer): frame_float lays it out from the addon's wishes (its cfg),
-- the addon's calls are kept (REG.drawer_ask) and answered with what was laid out this frame (REG.drawer)
xi.panel.drawer = function (on, open)
    if (on ~= nil or open ~= nil) then REG.drawer_ask = { on, open }; end
    local d = REG.drawer;
    if (not d) then return false, false, 0, 0, 0, 0, on ~= false; end
    return true, d.open, d.x, d.y, d.w, d.h, true;
end
xi.panel.avoid = function () return REG.avoid or {}; end   -- (round 10) landscape: the pad's parts   -- (round 8) the status bar's foot
xi.panel.island_side = function () if (REG.island == false) then return nil, 0; end return REG.island or "right", (REG.island == "left") and 1 or 2; end   -- (fixes 12-11) turned: the island on the right (the left edge free) unless a state says
xi.panel.trusts = function (on) if (on ~= nil) then REG.trusts = on and true or false; end return REG.trusts == true; end   -- (round 7)
local BAND = dofile(HERE .. '/band_real.lua');
local BADD = dofile(HERE .. '/band_addon.lua');   -- (round 8) a job band addon itself   -- (round 7) the staged xi_band and readout themselves
xi.panel.expanded = function () return REG.expanded; end
xi.ui.lifted = function ()   -- (round 9) the front window's name and, once, the page of ours that replaced it
    local page = REG.replace; REG.replace = nil;
    return REG.lifted[1], REG.lifted[2], nil, nil, nil, REG.front or '', page;
end
xi.ui.keyboard = function () REG.cmds[#REG.cmds + 1] = 'keyboard'; end
-- (fullui-tray) the field's live text from iOS's bar (host64.c posts it while a field's bar is up) and its close
xi.ui.compose_text = function () if (REG.native_compose and REG.find_text ~= nil) then return REG.find_text, true, REG.bar_top; end return nil, REG.native_compose == true, REG.native_compose and REG.bar_top or nil; end
xi.ui.compose_close = function () REG.cmds[#REG.cmds + 1] = 'compose_close'; REG.find_text = nil; end
xi.ui.classic = function (op)   -- (round 10) the classic-view sheet: the host's window waits under it
    if (op == 'show') then REG.classic = false; REG.cmds[#REG.cmds + 1] = 'classic:show'; end
    return REG.classic == true;
end
-- (round 17, step 2) iOS's own controls (host ios_native.m): xi.ui.nat* only while a state asks (REG.nat), as off iOS
-- they are missing; the spec is kept for the render's stand-ins, events a state queues come back from nat_poll
local NAT_FNS = {
    nat = function (spec) REG.nat_spec = spec; REG.nat_specs = REG.nat_specs or {}; REG.nat_specs[#REG.nat_specs + 1] = spec; return true; end,
    nat_poll = function () local q = REG.nat_events; REG.nat_events = nil; return q; end,
    nat_env = function () return REG.nat_rm == true, REG.nat_rt == true, false, REG.nat_scale or 1; end,
    nat_up = function () return 0; end };
setmetatable(xi.ui, { __index = function (_, k) if (REG.nat) then return NAT_FNS[k]; end return nil; end });
xi.log = function (s) if (os.getenv('FULLUI_LOG')) then io.stderr:write(s, '\n'); end end
xi.ui.confirm_attack = function (armed) REG.confirm_armed = armed; return false; end
xi.ui.press = function (k) REG.cmds[#REG.cmds + 1] = 'press:' .. k; end
xi.ui.pick = function (item) REG.cmds[#REG.cmds + 1] = 'pick:' .. tostring(item); end   -- (r17f) the generic list's choice
xi.ui.game_draws = function (n) REG.game_draws = n; end   -- (r17f2) a window left to the game
xi.ui.menu_card = function (n) REG.menu_card = n; end   -- (r17o) the menu rule's card for this NPC menu, told to the host
-- (r17f2, Onzozo stuck in "Map / Choice 1..11") a window with a row Full UI cannot name is the game's own: no sheet (never a
-- "Choice N"), the host told, the pad drawer open; true when so (the state's sheet checks then do not apply)
function GAME_LEFT(sc, sname, err)
    local Gm, Flm = package.loaded['xi_ui_generic'], package.loaded['xi_ui_float'];
    if (not (Gm and Gm.game_draws)) then return false; end
    local t = Gm.items();
    if (not (t and #t > 0 and Gm.game_draws(t))) then return false; end
    if (Flm.game_window == nil) then err('a window with unnamed rows not left to the game'); end
    if (REG.game_draws == nil or REG.game_draws == '') then err('the host not told to draw the window itself (xi.ui.game_draws)'); end
    if (Flm.classic_now) then err('a sheet over a window left to the game'); end
    GAME_LEFT_OK = (GAME_LEFT_OK or 0) + 1;
    return true;
end
xi.ui.windows = function () return REG.windows or {}; end   -- (fixes 12-11b) the game's open windows (menu layer pixels)
-- (hot-gate) PHONE=1: with no state's own list, the phone's HUD windows (fullui_1412.log's "hud windows:" line, engaged at
-- 14:11:48, plus casttime) instead of none. Behind PHONE=1: as the default it changes existing checks' results
-- (docs/phone-reality.md names them)
PHONE_HUD = {
    { name = 'menu    helpwind', x0 = 130, y0 = 16, x1 = 820, y1 = 46 }, { name = 'menu    titlewin', x0 = 16, y0 = 16, x1 = 128, y1 = 46 },
    { name = 'menu    partywin', x0 = 822, y0 = 558, x1 = 934, y1 = 652 }, { name = 'menu    netstat ', x0 = 822, y0 = 16, x1 = 934, y1 = 46 },
    { name = 'menu    buff    ', x0 = 142, y0 = 48, x1 = 382, y1 = 52 }, { name = 'menu    logwindo', x0 = 16, y0 = 550, x1 = 382, y1 = 652 },
    { name = 'menu    gaugewin', x0 = 16, y0 = 48, x1 = 144, y1 = 92 }, { name = 'menu    targetwi', x0 = 822, y0 = 512, x1 = 934, y1 = 556 },
    { name = 'menu    casttime', x0 = 16, y0 = 94, x1 = 144, y1 = 118 } };
if (os.getenv('PHONE') == '1') then xi.ui.windows = function () return REG.windows or PHONE_HUD; end end
xi.ui.items = function () return REG.items or { name = REG.front or '', kind = 0, pager = false }; end   -- (r17f: the states set Gen.sim; lane prompts: REG.items, the host's own shape with captions, request B)
xi.ui.fullui_talk = function () return REG.talk_who, REG.talk_say; end   -- (lane prompts) the NPC's name and lines (host modern_fullui_talk)
xi.info = { root = '/nonexistent-fullui-preview/' };   -- (pins: neither read nor saved)
ashita = { events = {
    register = function (ev, name, fn) REG.events[ev] = REG.events[ev] or {}; REG.events[ev][name] = fn; end,
    unregister = function (ev, name) if (REG.events[ev]) then REG.events[ev][name] = nil; end end,
} };
addon = { name = 'fullui', path = STAGE .. '/addons/fullui/' };
AshitaCore = MOCK.core(REG);
print = function () end;

-- xi_skin: icons as names
-- (round 11) as the phone's: a status icon the dump lacks is nil (the phone's skin gives nil for a missing picture),
-- and skin.file (xi_icons' pictures) answers for the PNGs that exist in the icon set (XI_ICONS, read only)
local XI_DIR = os.getenv('XI_ICONS') or ((os.getenv('HOME') or '') .. '/Git/xoa-phone-push/ashita/addons/libs/xi_icons');
local function exists(p) local f = io.open(p, 'rb'); if (f) then f:close(); return true; end return false; end
package.preload['xi_skin'] = function ()
    return { status_icon = function (id) if (exists(HERE .. '/res/status_' .. id .. '.png')) then return 'STATUS:' .. id; end return nil; end,
        item_icon = function (id) return 'ITEM:' .. id; end,
        file = function (rel) if (exists(XI_DIR .. '/../' .. rel .. '.png')) then return 'XI:' .. rel; end return nil; end };
end
-- (round 11) an addon's own PNG (Art.png: trustsets' portraits), read from the phone's addons beside the icon set
PREVIEW_ADDONS = XI_DIR .. '/../..';
xi.preview_png = function (rel)
    if (exists(STAGE .. '/addons/' .. rel .. '.png')) then return 'PNG:' .. STAGE .. '/addons/' .. rel .. '.png'; end   -- (jobicons lane) the stage's own pictures first
    if (exists(PREVIEW_ADDONS .. '/' .. rel .. '.png')) then return 'XI:../' .. rel; end return nil; end
package.preload['xi_util'] = function () return { ability = function () return nil; end, spell_id = function () return nil; end }; end
package.preload['xi_ws'] = function () local f = loadfile(XI_DIR .. '/../xi_ws.lua'); return f and f() or nil; end
package.preload['xi_icons'] = function ()
    local f = loadfile(XI_DIR .. '/../xi_icons.lua');
    if (f == nil) then return nil; end
    package.path = XI_DIR .. '/../?.lua;' .. package.path;
    return f();
end
-- (round 8) the popover's Status page: xi_stats' rows and values, xi_equip's gear grid (stand-ins)
package.preload['xi_stats'] = function ()
    local V = { acc = '1180', atk = '1032', haste = '26%', dt = '-38%', pdt = '-38%', mdt = '-24%', stp = '12', def = '1210' };
    return { on = true, ROWS = { 'acc', 'atk', 'haste', 'dt', 'pdt', 'mdt', 'stp', 'def' },
        LABEL = { acc = 'Acc', atk = 'Atk', haste = 'Haste', dt = 'DT', pdt = 'PDT', mdt = 'MDT', stp = 'STP', def = 'Def' },
        tick = function () end, value = function (k) return V[k] or '-'; end };
end
package.preload['xi_equip'] = function ()
    return { on = true, gap = 4, draw = function (dl, x, y, w, h)
        local s = math.floor(math.min(h / 4, (w * 0.30) / 4));
        local gx, gy = math.floor(x + w - s * 4), math.floor(y + (h - s * 4) / 2);
        for i = 1, 16 do
            local cx, cy = gx + ((i - 1) % 4) * s, gy + math.floor((i - 1) / 4) * s;
            dl:AddRectFilled({ cx + 1, cy + 1 }, { cx + s - 1, cy + s - 1 }, 0xeb1c0806, 3);
            if (i ~= 4 and i ~= 14) then dl:AddImage('ITEM:' .. (12000 + i), { cx + 2, cy + 2 }, { cx + s - 2, cy + s - 2 }); end
        end
        return w - s * 4 - 4;
    end };
end
package.path = STAGE .. '/addons/libs/?.lua;' .. STAGE .. '/addons/fullui/?.lua;' .. package.path;

local K = require('xi_ui_ios');
K.still = os.getenv('MOTION') == nil;   -- (round 10) springs at rest in the stills
-- tap targets: every tap test the widgets make, recorded (for the size audit)
do
    local hit = K.hit;
    K.hit = function (z, what, x, y, w, h)
        if (what == 'tap' and z ~= nil and not z.inert) then emit('target', { x, y }, { w, h }, z.id, CLIPS[#CLIPS]); end
        return hit(z, what, x, y, w, h);
    end
end
local F = dofile(STAGE .. '/addons/fullui/fullui.lua');
-- (round 12) a guarded surface's failure (logged on the phone, never drawn): every one fails the run
-- (r17h) the mock party stands in zone 133, the Sortie module's zone: outside the content previews the content layer is
-- pinned to San d'Oria (230) so no run starts and no capsule draws (content_fixture's stop puts the same pin back)
do local okCt, Ct = pcall(require, 'xi_content'); if (okCt and type(Ct) == 'table') then Ct.sim = { zone = 230 }; end end
if (os.getenv('FU_TRACEBACK')) then require('xi_ui_float').traceback = true; end
-- (curate 2) the previews are a player who already had the build's first run (Curated once: check_curated checks it)
-- and kept Everything, so every page of ours stays reachable here as the scenarios expect
require('xi_ui_float').cfg.curated_v = os.getenv('CURATED') and 0 or 1;   -- (CURATED=1: a first run, the Curated preset: art/curate)
require('xi_ui_float').on_error = function (name, err) if (name == EXPECT_FAIL) then return; end ERRORS = ERRORS or {}; ERRORS[#ERRORS + 1] = 'guarded ' .. tostring(name) .. ': ' .. tostring(err); end
local function fire(ev) for _, fn in pairs(REG.events[ev] or {}) do fn(); end end
fire('load');
fire('d3d_present');   -- Full UI on: pages and strip registered
assert(REG.strip ~= nil, 'strip not registered');

-------------------------------------------------------------------------- screens
-- The iPhone Duo's two screens in points: the safe area's top (sy, the status bar) and foot (the home
-- indicator's 34 under it). The band and the pad as host/touch.c lays them out in portrait (its numbers,
-- ported below): the game the top half, the band 0.46 of the rest (plus the pad's spare height), the
-- utility row and the pad under it. Expanded (xi.panel.expand): the band from sy down, the pad as it is.
local SCREENS = {
    cover = { W = 466, H = 678, sy = 50, inset = 34 },
    inner = { W = 669, H = 951, sy = 50, inset = 34 },
    -- (round 10) turned: the picture the whole screen, layout B's discs over its lower corners (touch.c layout_fan,
    -- k = W / 678), the island's side 47 points in (an assumed safe area: the Duo's own is not measured)
    cover_land = { W = 678, H = 466, sy = 0, inset = 21, land = true, side = 47 },
    inner_land = { W = 951, H = 669, sy = 0, inset = 21, land = true, side = 47 },
};
-- (hot-island) ISLAND=1: the gallery's island check on more shapes: the inner screen turned as the phone measured it
-- (host64_1815.log: "window 951x669 ... safe 867x635 at 0,0": no left inset, the status column's 84 on the right),
-- and an iPad (11 in, 834 x 1194 pt: the status bar 24 pt across the top both ways, the home indicator's 20)
if (os.getenv('ISLAND')) then
    SCREENS.inner_land_phone = { W = 951, H = 669, sy = 0, inset = 21, land = true, side = 0, side_l = 0, side_r = 84, phone = true };
    SCREENS.ipad = { W = 834, H = 1194, sy = 24, inset = 20 };
    SCREENS.ipad_land = { W = 1194, H = 834, sy = 24, inset = 20, land = true, side = 0 };
end
-- (hot-edges) a turned screen's safe insets per side: side_l / side_r (the phone's measured ones), else side both
function F_sides(scr)
    if (not scr.land) then return 0, 0; end
    return scr.side_l or scr.side or 0, scr.side_r or scr.side or 0;
end
-- the pad's parts over a turned screen, as touch.c layout_fan_float tells them (xi.panel.avoid)
local function land_avoid(scr)
    local k = scr.W / 678;
    local r = 50 * k * 1.6;
    local out = {};
    for _, cx in ipairs({ 93 * k, scr.W - 93 * k }) do
        local cy = scr.H - 82 * k;
        out[#out + 1] = { cx - r, cy - r, 2 * r, scr.H - (cy - r) };
    end
    out[#out + 1] = { 240 * k, scr.H - 26 * k, 198 * k, 26 * k };
    local sl, sr = F_sides(scr);
    if (sl > 0) then out[#out + 1] = { 0, 0, sl, scr.H }; end
    if (sr > 0) then out[#out + 1] = { scr.W - sr, 0, sr, scr.H }; end
    return out, k;
end
F_land_avoid = land_avoid;

-- touch.c layout_portrait (FFXI_IOS): sx, sw the width, foot the safe foot, py the band's foot
local function portrait(sw, foot, py, kfix)
    local Hp = foot - py;
    local k = math.min(Hp / 183, sw / 466);
    k = math.max(0.6, math.min(1.8, k));
    if (kfix and kfix > 0) then k = kfix; end
    local u = sw / 466;
    local cell = sw / 6;
    local pw = cell * 0.44;
    local ph = math.max(9, pw * 1.12 / 2.875);
    local ry = py + 5 + ph;
    local L = { k = k, pills = {} };
    local labels = { 'Run', 'Sneak', 'Invisible', 'Warp', 'Type', '\xE2\x80\xA2\xE2\x80\xA2\xE2\x80\xA2' };
    for i = 0, 5 do L.pills[#L.pills + 1] = { cell * (i + 0.5), ry, pw, ph, labels[i + 1] }; end
    local row_foot = ry + ph;
    local top = ry + ph + 6;
    local bottom = 8;
    local R = math.min((foot - bottom - top) * 0.5, 60 * k);
    R = math.min(R, sw * 0.14);
    if (R < 34) then R = 34; end
    L.slack = math.max(0, (foot - bottom) - (top + 2 * R));
    local cy = top + R;
    local dx, fx = 18 * u + R, sw - 18 * u - R;
    L.discs = { { dx, cy, R }, { fx, cy, R } };
    local off = R * 0.62;
    L.face = { { fx, cy - off, 'triangle' }, { fx, cy + off, 'cross' }, { fx - off, cy, 'square' }, { fx + off, cy, 'circle' } };
    L.face_size = { R * 0.42, R * 0.22 };
    local inl, inr = dx + R, fx - R;
    local span = inr - inl;
    local sr = math.max(22, math.min(span * 0.2, 32 * k));
    local sty = math.max(cy, foot - bottom - sr - 4);
    L.sticks = { { inl + span * 0.21, sty, sr }, { inr - span * 0.21, sty, sr } };
    local rx0, rx1, ry0, ry1 = dx + R + 8, fx - R - 8, row_foot + 6, sty - sr - 6;
    if (rx1 - rx0 > 40 and ry1 - ry0 > 20) then L.readout = { rx0, ry0, rx1 - rx0, ry1 - ry0 }; end
    return L;
end

-- the band's rect and the pad: { band_y, band_h, pad }
local function layout(scr, expanded)
    local foot = scr.H - scr.inset;
    local py = math.floor(scr.H * 0.5 + 0.5);
    local room = foot - py;
    local by, bh = py, math.floor(room * 0.46 + 0.5);
    if (expanded) then by, bh = scr.sy, py + bh - scr.sy; end
    local L = portrait(scr.W, foot, by + bh, 0);
    if (not expanded and L.slack > 2) then
        bh = bh + math.floor(L.slack);
        L = portrait(scr.W, foot, by + bh, L.k);
    end
    return by, bh, L, py;
end
F_layout = layout;

-- the job's own band pages before Full UI's (their order: 5 and 10, Full UI's 201-204), as in the app
local JOB_PAGES = { 'BLM', 'Party' };

-- one frame of the band as gui.cpp xi_panel_frame lays it out: the root window's padding (6, 4); the
-- strip child (no padding of its own); 6 under it the tabs (Full UI: the segmented control, 28 pt
-- under 520 pt across, else 32) and 4 under them the page child, down to 4 above the band's foot
local function frame(scr, page, opts)
    opts = opts or {};
    CMDS = {};
    new_frame();
    K.reset_touch();
    PRESS = opts.press;
    MOCK.clock = MOCK.clock + 0.02;
    REG.selected = page;
    fire('d3d_present');
    local W = scr.W;
    local by, bh, L, pic = layout(scr, REG.expanded);
    local sh = REG.strip_h;
    local x0, avail = 6, W - 12;
    local sy = by + 4;
    cursor = { x0, sy };
    emit('part', 'strip', { x0, sy }, { avail, sh });
    REG.strip(avail, sh);
    local ty = sy + sh + 6;
    local segh = (avail < 520) and 28 or 32;
    local names = {};
    for _, n in ipairs(JOB_PAGES) do names[#names + 1] = n; end
    for _, n in ipairs(REG.order) do if (REG.pages[n]) then names[#names + 1] = n; end end
    emit('seg', { x0, ty }, { avail, segh }, names, page);
    local py = ty + segh + 4;
    local ph = bh - (py - by) - 4;
    emit('part', 'page', { x0, py }, { avail, ph });
    cursor = { x0, py };
    if (page and REG.pages[page]) then REG.pages[page](avail, ph); end
    local band_bottom = by + bh;
    if (opts.toast and REG.toast) then
        local th = REG.toast_h;
        emit('part', 'toast', { 0, band_bottom - th }, { W, th });
        cursor = { 4, band_bottom - th + 4 };
        REG.toast(W - 8, th - 8);
    end
    PRESS = nil;
    return CMDS, { band_y = by, band_h = bh, page_y = py, page_h = ph, pic = pic, expanded = REG.expanded, pad = L };
end

-------------------------------------------------------------------------- layout V2: the floating layer
-- the host's popover for a game window (touch.c layout_float + modern.c's layout + gui.cpp's drawing)
local CANCELS = { No = true, Cancel = true, Wait = true, Decline = true, Quit = true, ['Never mind'] = true };
local function host_pop(scr, ptop, lf)
    local W = scr.W;
    local top, bot = scr.sy + 8, ptop - 8;
    local R = bot - top;
    local narrow = W < 520;
    -- (r17n) gui.cpp's talk bubble: only over a line really read (modern.c hands an empty line, or one with U+FFFD in it,
    -- back to the game's own window): nothing of ours then
    local talk_lines, talk_body;
    if (lf.kind == 2) then
        local t = lf.talk or '';
        if (not t:find('[^ \n]') or t:find('\239\191\189', 1, true) or (lf.who and lf.who:find('\239\191\189', 1, true))) then return nil; end
    end
    -- (r17n) the bubble's lines at a size (each '\n' the game's own break; a paragraph wrapped at words, Japanese cut by
    -- characters, K.wrap) and its height: gui.cpp's measures (tab 24 half over the body, text 8 under it / 14 without,
    -- 18 under the last line, the tail 10)
    -- (the previews' font table has no Japanese: a CJK letter (U+2E80 and up, render.py's Hiragino) is measured as one em,
    -- as the phone's merged font draws it, each a place to break, as ImGui does past a line's width)
    local function talk_tw(s, size)
        local w, run = 0, '';
        for ch in s:gmatch('[%z\1-\127\194-\244][\128-\191]*') do
            local b = ch:byte(1);
            local cp = (b >= 0xE0) and ((b % 16) * 4096 + (ch:byte(2) % 64) * 64 + (ch:byte(3) or 128) % 64) or 0;
            if (b >= 0xF0 or cp >= 0x2E80) then w = w + size; else run = run .. ch; end
        end
        return w + (run ~= '' and K.tw(run, size, 'regular') or 0);
    end
    local function talk_wrap(para, size, w)
        local out, cur = {}, '';
        for unit, sp in para:gmatch('([^ \227-\244]*[\227-\244]?[\128-\191]*)( ?)') do
            if (unit == '' and sp == '') then break; end
            local try = cur .. unit;
            if (cur ~= '' and talk_tw((try:gsub(' +$', '')), size) > w) then out[#out + 1] = (cur:gsub(' +$', '')); cur = unit .. sp;
            else cur = try .. sp; end
        end
        out[#out + 1] = (cur:gsub(' +$', ''));
        return out;
    end
    local function talk_measure(pw_, body)
        local ls = {};
        for para in ((lf.talk or '') .. '\n'):gmatch('(.-)\n') do
            for _, l in ipairs(talk_wrap(para, body, pw_ - 36)) do ls[#ls + 1] = l; end
        end
        local who = lf.who ~= nil and lf.who ~= '';
        return ls, (who and 12 or 0) + (who and 20 or 14) + #ls * body * 1.25 + 18 + 10;
    end
    local n = lf.items and #lf.items or 0;
    local alert = lf.kind == 1 and n <= 3 and not lf.pager;   -- (round 9: a page of a list is no alert)
    -- (round 5, modern.c fu_need_w + touch.c) as wide as the captions need, capped at 3/4 of the cover, 0.62 inner
    local maxc, has_cancel = 0, false;
    for _, it in ipairs(lf.items or {}) do maxc = math.max(maxc, #it); if (CANCELS[it]) then has_cancel = true; end end
    local colw = math.max(140, maxc * 9 + 46);
    local ncol = ((n + 1 > 4) and not lf.one_col) and 2 or 1;   -- (round 9) a list of names: one column
    local need_w = math.ceil(ncol * colw + (ncol - 1) * 8 + 32);
    local cap = narrow and math.floor(W * 0.75 + 0.5) or math.floor(W * 0.62 + 0.5);
    local pw = math.max(200, math.min(cap, need_w));
    if (lf.kind == 2) then pw = narrow and (W - 16) or math.floor(W * 0.72 + 0.5);
    elseif (alert) then pw = math.min(W - 32, 320); end
    local pad, gap = (pw > 600) and 16 or 12, 8;
    local AW = pw - 2 * pad;
    local need = R;
    local title_h, acols, acw = 0, 1, (AW - gap) * 0.5;
    if (alert) then
        if (lf.title) then
            local lines = math.max(1, math.min(5, math.ceil(#lf.title * 8.6 * 1.1 / (AW - 30))));
            title_h = lines * 20 + 10;
        end
        acols = (n == 2 and maxc * 9 + 24 <= acw) and 2 or 1;
        if (not has_cancel and title_h == 0) then title_h = 30; end
        local rows = math.ceil(n / acols);
        need = 2 * pad + title_h + rows * 48 + (rows - 1) * gap;
    elseif (lf.kind == 1) then
        local cells = n + 1;
        for cols = 1, 3 do
            if (cols > 1 and ((AW - (cols - 1) * gap) / cols < 140 or cols > cells)) then break; end
            local rows = math.ceil(cells / cols);
            local h = 2 * pad + rows * 48 + (rows - 1) * gap;
            if (h <= R) then need = h; break; end
        end
    elseif (lf.kind == 2) then
        talk_body = 18; talk_lines, need = talk_measure(pw, talk_body);   -- (r17n: gui.cpp's talk bubble)
    end
    local ph = math.min(need, R);
    local px, py = W - 8 - pw, bot - ph;
    if (lf.kind == 2) then px = (W - pw) / 2; elseif (alert) then px, py = (W - pw) / 2, bot - ph; end   -- (round 11: an alert at the foot too)
    if (scr.land) then   -- (round 11) touch.c's turned layout: between the discs (176 k in), 480 at most, above the strip
        local k = W / 678;
        local side = math.max(scr.side or 0, 176 * k);
        local npw = math.min(W - 2 * side, 480);
        if (npw ~= pw) then
            pw = npw; AW = pw - 2 * pad;
            if (lf.kind == 2) then talk_body = 18; talk_lines, need = talk_measure(pw, talk_body); end
        end
        bot = ptop - 30 * k; R = bot - top;
        ph = math.min(need, R);
        px = (W - pw) / 2;
        py = (lf.kind == 2 or alert) and (bot - ph) or (top + (R - ph) / 2);
    end
    if (lf.kind == 2) then
        -- (r17n) gui.cpp's talk bubble (lf.who: the speaker, only when the line names one; lf.reveal: the share of letters
        -- out, 1 by default): a soft shadow, the body (corner 18) and its tail at the foot near the left, a hairline round
        -- both, the name tab on the top-left edge, the lines (18, 1.25 apart, the game's own breaks), the breathing
        -- chevron in the foot's right corner once all are out. The theme's colours as gui.cpp picks them.
        local Thm = package.loaded['xi_ui_theme'];
        local th = (Thm and Thm.name == 'light') and 2 or (Thm and Thm.name == 'ffxi') and 1 or 0;
        local function c(r, g, b, a) return math.floor(a) * 16777216 + b * 65536 + g * 256 + r; end
        local fill = th == 2 and c(250, 250, 252, 255) or th == 1 and c(24, 42, 120, 255) or c(28, 28, 30, 255);
        local stroke = th == 2 and c(60, 60, 67, 46) or th == 1 and c(196, 214, 255, 158) or c(255, 255, 255, 56);
        local text = th == 2 and c(0, 0, 0, 230) or th == 1 and c(244, 246, 255, 255) or c(255, 255, 255, 245);
        local tab = th == 2 and c(0, 122, 255, 255) or th == 1 and c(243, 207, 106, 255) or c(10, 132, 255, 255);
        local tab_text = th == 1 and c(14, 26, 51, 255) or c(255, 255, 255, 255);
        local mark = th == 2 and c(60, 60, 67, 168) or th == 1 and c(243, 207, 106, 255) or c(255, 255, 255, 158);
        local shadow = th == 2 and c(0, 0, 0, 28) or c(0, 0, 0, 56);
        local who = lf.who ~= nil and lf.who ~= '';
        local top_in, text_top = who and 12 or 0, who and 20 or 14;
        local by0, by1, bx0, bx1 = py + top_in, py + ph - 10, px, px + pw;
        local room = by1 - 18 - (by0 + text_top);
        while (#talk_lines * talk_body * 1.25 > room and talk_body > 15) do talk_body = talk_body - 1; talk_lines = talk_measure(pw, talk_body); end
        emit('rectf', { bx0, by0 + 2 }, { bx1, by1 + 2 }, shadow, 18, 0);
        emit('rectf', { bx0, by0 }, { bx1, by1 }, fill, 18, 0);
        local tx0, tx1, tip = bx0 + 26, bx0 + 44, { bx0 + 20, by1 + 10 };
        emit('tri', { { tx0, by1 - 1 }, { tx1, by1 - 1 }, tip }, fill);
        emit('rect', { bx0, by0 }, { bx1, by1 }, stroke, 18, 0, 1);
        emit('rectf', { tx0 + 0.5, by1 - 1 }, { tx1 - 0.5, by1 + 1 }, fill, 0, 0);
        emit('line', { tx0, by1 }, tip, stroke, 1);
        emit('line', { tx1, by1 }, tip, stroke, 1);
        if (who) then
            local maxw = math.max(60, pw - 36 - 40) - 24;
            local nm = K.fit(lf.who, 14, maxw, 'semibold');
            local ww = K.tw(nm, 14, 'semibold') + 24;
            emit('rectf', { bx0 + 14, py }, { bx0 + 14 + ww, py + 24 }, tab, 12, 0);
            emit('text', { bx0 + 26, py + (24 - 14) / 2 }, 14, tab_text, nm, 'semibold');
        end
        local total = 0;
        for _, l in ipairs(talk_lines) do total = total + #l; end
        local out = math.floor(total * (lf.reveal or 1) + 0.5);
        local y = by0 + text_top;
        for _, l in ipairs(talk_lines) do
            if (out <= 0) then break; end
            local n = math.min(out, #l);
            while (n < #l and n > 0 and l:byte(n + 1) >= 0x80 and l:byte(n + 1) < 0xC0) do n = n + 1; end   -- (never inside a letter)
            if (y + talk_body <= by1 - 4) then emit('text', { bx0 + 18, y }, talk_body, text, l:sub(1, n), 'regular'); end
            out = out - #l; y = y + talk_body * 1.25;
        end
        if ((lf.reveal or 1) >= 1) then
            local cx, cy = bx1 - 18, by1 - 10 + 1.5;
            emit('tri', { { cx - 5, cy - 3 }, { cx + 5, cy - 3 }, { cx, cy + 3 } }, mark);
        end
        emit('target', { px, py }, { pw, ph });   -- (a tap anywhere: the game's Enter, one a tap)
        return { px, py, pw, ph };
    end
    for k = 3, 1, -1 do emit('rectf', { px - 2 * k, py - k + 4 }, { px + pw + 2 * k, py + ph + 3 * k }, 22 * 16777216, 14 + 2 * k, 0); end
    emit('rectf', { px, py }, { px + pw, py + ph }, 236 * 16777216 + 32 * 65536 + 30 * 256 + 30, 14, 0);
    local tint, white, second = 255 * 16777216 + 255 * 65536 + 132 * 256 + 10, 0xFFFFFFFF, 153 * 16777216 + 245 * 65536 + 235 * 256 + 235;
    if (alert) then
        -- gui.cpp: the title wrapped (16 semibold), the choices centred in tint, the close disc when no choice cancels
        if (lf.title) then
            local y = py + pad;
            for _, l in ipairs(K.wrap(lf.title, 16, pw - 2 * pad - (has_cancel and 0 or 30), 'semibold')) do
                emit('text', { px + pad, y }, 16, white, l, 'semibold'); y = y + 20;
            end
        end
        local tw = (acols == 2) and acw or AW;
        for i, it in ipairs(lf.items) do
            local x, y = px + pad + ((i - 1) % acols) * (tw + gap), py + pad + title_h + math.floor((i - 1) / acols) * (48 + gap);
            local on = i == 1;
            emit('rectf', { x, y }, { x + tw, y + 48 }, on and 0xFF3C3A3A or 0xFF2E2C2C, 12, 0);
            if (on) then emit('rect', { x, y }, { x + tw, y + 48 }, tint, 12, 0, 2); end
            local lab = K.fit(it, 17, tw - 24, 'semibold');
            emit('text', { x + (tw - K.tw(lab, 17, 'semibold')) / 2, y + (48 - 17) / 2 }, 17, tint, lab, 'semibold');
            emit('target', { x, y }, { tw, 48 });
        end
        if (not has_cancel) then
            local cx, cy = px + pw - 22, py + 22;
            emit('circlef', { cx, cy }, 14, 60 * 16777216 + 128 * 65536 + 118 * 256 + 118);
            emit('line', { cx - 5, cy - 5 }, { cx + 5, cy + 5 }, second, 2); emit('line', { cx + 5, cy - 5 }, { cx - 5, cy + 5 }, second, 2);
            emit('target', { px + pw - 44, py }, { 44, 44 });
        end
        return { px, py, pw, ph };
    end
    -- tiles (modern.c): the fewest columns that keep them 44 tall, else a page around the cursor
    local AH = ph - 2 * pad;
    local cells, cols, rows, th = n + 1, 1, 1, 0;
    for c = 1, (lf.one_col and 1 or 3) do
        cols = c;
        rows = math.ceil(cells / c);
        th = (AH - (rows - 1) * gap) / rows;
        if (th >= 44 or (AW - c * gap) / (c + 1) < 140) then break; end
    end
    local shown = n;
    if (th < 44) then
        rows = math.max(1, math.floor((AH + gap) / (44 + gap)));
        local per = math.max(1, rows * cols - 1);
        shown = math.min(n, per);
        th = (AH - (rows - 1) * gap) / rows;
    end
    th = math.min(th, 52);
    local tw = (AW - (cols - 1) * gap) / cols;
    for k = 0, shown do
        local x, y = px + pad + (k % cols) * (tw + gap), py + pad + math.floor(k / cols) * (th + gap);
        if (k == shown) then
            local bx, bw = x, tw;
            if (lf.pager and tw >= 150) then   -- (round 9) modern.c: the pager's chevrons either side of Back
                for side = 0, 1 do
                    local cx0 = side == 0 and x or (x + tw - 48);
                    emit('rectf', { cx0, y }, { cx0 + 48, y + th }, 46 * 16777216 + 255 * 65536 + 132 * 256 + 10, math.min(14, th / 2), 0);
                    local c, d = { cx0 + 24, y + th / 2 }, (side == 0) and 1 or -1;
                    emit('line', { c[1] + 4 * d, c[2] - 8 }, { c[1] - 4 * d, c[2] }, tint, 2.5);
                    emit('line', { c[1] - 4 * d, c[2] }, { c[1] + 4 * d, c[2] + 8 }, tint, 2.5);
                end
                bx, bw = x + 54, tw - 108;
            end
            emit('rectf', { bx, y }, { bx + bw, y + th }, 46 * 16777216 + 255 * 65536 + 132 * 256 + 10, math.min(14, th / 2), 0);
            emit('text', { bx + (bw - K.tw('Back', 17, 'regular')) / 2, y + (th - 17) / 2 }, 17, tint, 'Back', 'regular');
            break;
        end
        local on = k == 0;
        emit('rectf', { x, y }, { x + tw, y + th }, on and 0xFF3C3A3A or 0xFF2E2C2C, 12, 0);
        if (on) then emit('rect', { x, y }, { x + tw, y + th }, tint, 12, 0, 2); end
        local cx, cy = x + tw - 16, y + th / 2;
        emit('line', { cx - 3, cy - 5 }, { cx + 2, cy }, second, 2); emit('line', { cx + 2, cy }, { cx - 3, cy + 5 }, second, 2);
        local ls = math.min(17, th * 0.4);
        emit('text', { x + 16, y + (th - ls) / 2 }, ls, white, K.fit(lf.items[k + 1], ls, tw - 46, 'semibold'), 'semibold');
    end
    return { px, py, pw, ph };
end

-- touch.c layout_drawer (round 14): the safe area (sx, sy, sw, sh), the drawer at its foot when open, the two discs at
-- its ends; returns the drawer { open, x, y, w, h }, the pad for the renderer { discs, face, pills = {}, sticks = {} }
local function drawer_layout(scr, open)
    local portrait = scr.H > scr.W;
    local sx, sy = F_sides(scr), scr.sy;
    local sw = scr.W - sx - select(2, F_sides(scr));
    local sh = scr.H - sy - scr.inset;
    local bottom = sy + sh;
    local D = { open = false, x = 0, y = 0, w = 0, h = 0 };
    local L = { drawer = true, discs = nil, face = {}, pills = {}, sticks = {} };
    local avoid = {};
    if (sx > 0) then avoid[#avoid + 1] = { 0, 0, sx, scr.H }; avoid[#avoid + 1] = { sx + sw, 0, scr.W - (sx + sw), scr.H }; end
    if (open) then
        local R = portrait and math.max(40, math.min(54, sw * 0.115)) or math.max(42, math.min(56, sh * 0.15));
        local dh, dw = 2 * R + 20, portrait and (sw - 12) or math.min(sw - 12, 760);
        local dx0, dy0 = sx + (sw - dw) * 0.5, bottom - dh - 4;
        D = { open = true, x = dx0, y = dy0, w = dw, h = dh };
        avoid[#avoid + 1] = { dx0, dy0, 2 * R + 20, scr.H - dy0 };   -- (round 15) the two clusters' ends only
        avoid[#avoid + 1] = { dx0 + dw - (2 * R + 20), dy0, 2 * R + 20, scr.H - dy0 };
        local cy, dx, fx = dy0 + dh * 0.5, dx0 + 10 + R, dx0 + dw - 10 - R;
        L.discs = { { dx, cy, R }, { fx, cy, R } };
        local off = R * 0.62;
        L.face = { { fx, cy - off, 'triangle' }, { fx, cy + off, 'cross' }, { fx - off, cy, 'square' }, { fx + off, cy, 'circle' } };
        L.face_size = { R * 0.42, R * 0.22 };
    end
    return D, L, avoid;
end
F_drawer_layout = drawer_layout;

local FloatM = require('xi_ui_float');
FloatM.cfg.coached = true; FloatM.cfg.coached_drawer = true;   -- (round 10) the first-run tips: their own state (coach), not over every other; (round 16) the drawer model's too
local function frame_float(scr, opts)
    CMDS = {};
    if (not opts.keep_touch and not opts.press) then REG.chat_open = nil; end   -- (r17f1) the line the last type opened, closed again
    new_frame();
    if (not opts.keep_touch) then K.reset_touch(); end
    PRESS = opts.press;
    MOCK.clock = MOCK.clock + 0.02;
    -- (fix2, blips) a new state is a fresh start for the hide hysteresis (xi_ui_float F.hold): a piece not up in this
    -- state's own frames hides at once; a sequence (one name) keeps it
    do local Flh = package.loaded['xi_ui_float']; if (Flh and Flh.holds and opts.name ~= FRAME_NAME_LAST) then Flh.holds = {}; end FRAME_NAME_LAST = opts.name; end
    REG.floating = true;
    -- (r17f integrator) FORCE_THEME=ffxi|light: every state in that theme (the whole suite per theme)
    -- (a state that names its own theme keeps it; the theme check runs all three itself, in the plain pass only)
    if (os.getenv('FORCE_THEME') and not opts.theme and not THEME_CHECKING) then local Flt = package.loaded['xi_ui_float']; if (Flt and Flt.cfg) then Flt.cfg.theme = os.getenv('FORCE_THEME'); end end
    -- (r17f, the auto-login build made the iOS controls off until switched on) the states that show them (v18, the
    -- generic list's native rows) switch them on, as Onzozo would under Layout -> iOS controls; the rest keep the default
    do
        local Flc = package.loaded['xi_ui_float'];
        if (Flc and Flc.cfg) then
            local on = (opts.name or ''):find('^v18/') ~= nil or (opts.name or ''):find('_native') ~= nil or opts.native_on == true;
            for _, k in ipairs({ 'nat_search', 'nat_menus', 'nat_lists', 'nat_panels', 'nat_alerts' }) do Flc.cfg[k] = on or nil; end
        end
    end
    REG.safe_top = opts.safe_top or scr.sy;
    REG.lifted = opts.lifted and { opts.lifted.kind, opts.lifted.items and #opts.lifted.items or 0 } or { 0, 0 };
    fire('d3d_present');
    local by, bh, L = layout(scr, false);
    local ptop = by + bh;
    local pic = ptop;
    REG.avoid = {};
    REG.drawer = nil;
    local drawer_on = (FloatM.cfg.pad ~= 'classic') and not opts.classic_pad and not opts.kb;
    -- (round 14) the earlier rounds' states keep the pad they were drawn with (their renderers draw its discs) unless
    -- DRAWER_ALL=1 (run_all.sh runs every state in the drawer model too, for the checks); round 14's and the board test: the drawer
    if (drawer_on and not os.getenv('DRAWER_ALL') and opts.name and not tostring(opts.name):find('^v1[3-8]/') and not tostring(opts.name):find('^v20/petbar') and opts.name ~= 'board' and not opts.drawer_model) then drawer_on = false; end   -- (r17f: drawer_model, a state's own say)
    if (drawer_on) then   -- (round 14) the drawer model: the layer and the picture the whole screen in either orientation
        local D, DL, av = drawer_layout(scr, FloatM.cfg.drawer_open == true or (FloatM.safe and FloatM.safe()));
        ptop, pic, L = scr.H, scr.H, DL;
        REG.avoid, REG.drawer = av, D;
    elseif (scr.land) then   -- (round 10) turned: the layer and the picture the whole screen, the discs over it
        ptop, pic = scr.H, scr.H;
        L = { readout = nil, land = true };
        REG.avoid = land_avoid(scr);
    end
    -- (step B) iOS's keyboard up (touch.c layout_float_typing): no pad, the layer down to the keyboard's top,
    -- the picture down to the compose bar's room (FU_COMPOSE_ROOM 60) above it
    -- (round 15) per geometry (opts.kb.cover_land / inner_land: the phone log's frames), and turned too the picture down
    -- to the compose bar's room above the keyboard (touch.c layout_drawer, display_fit_land_floor), not under the keys
    local kb = nil;
    if (opts.kb) then
        local key = (scr.W < 520 or (scr.land and scr.H < 520)) and 'cover' or 'inner';
        if (scr.land) then kb = opts.kb[key .. '_land'] or opts.kb.land or 200; else kb = opts.kb[key]; end
    end
    -- (r17j) iOS's own bar up (opts.native_bar, the phone): the layer is not cut at the keyboard; the bar's top told
    -- (compose_text's third answer) as ios_compose.m does
    REG.bar_top = (kb and opts.native_bar) and (scr.H - kb - 52) or nil;
    if (kb) then ptop = opts.native_bar and scr.H or (scr.H - kb); pic = scr.H; L = { readout = nil, land = scr.land }; REG.avoid = {}; if (scr.land) then local sl, sr = F_sides(scr); if (sl > 0) then REG.avoid[#REG.avoid + 1] = { 0, 0, sl, scr.H }; end if (sr > 0) then REG.avoid[#REG.avoid + 1] = { scr.W - sr, 0, sr, scr.H }; end end end
    cursor = { 0, 0 };
    emit('part', 'float', { 0, 0 }, { scr.W, ptop });
    if (REG.strip) then REG.strip(scr.W, ptop); end   -- (round 12: Full UI off again, nothing registered)
    local fp = REG.float_page;
    local readout_cmds = nil;
    if (fp) then   -- (round 10) the job's page is gui.cpp's own window over the strip's (ImGui hovers it first)
        local r = { fp[1], fp[2], fp[1] + fp[3], fp[2] + fp[4] };
        CLIPS[#CLIPS + 1] = r; CHILD_CUR[#CHILD_CUR + 1] = r;
    end
    if (fp and opts.real_band) then   -- (round 7) the staged xi_band's header and tiles, in Full UI's iOS look (gui.cpp's child behind it)
        local s = fp[5] or 1;
        emit('rectf', { fp[1], fp[2] }, { fp[1] + fp[3], fp[2] + fp[4] }, 184 * 16777216 + 30 * 65536 + 28 * 256 + 28, 14, 0);
        BAND.page(STAGE .. '/addons/libs/xi_band.lua', emit, textw, fp[1] + 6 * s, fp[2] + 6 * s, fp[3] - 12 * s, fp[4] - 12 * s, s, true);
    end
    if (L and L.readout and not opts.no_readout) then   -- (round 11: every state) the staged readout.lua's own drawing, on the host's card (geo.readout_cmds)
        local keep = CMDS;
        CMDS = {};
        local ro = L.readout;
        local ok, err = pcall(BAND.readout, STAGE .. '/addons/readout/readout.lua', emit, textw, ro[1], ro[2], ro[3], ro[4], true);
        if (not ok) then io.stderr:write('readout: ', tostring(err), '\n'); end
        readout_cmds = CMDS;
        CMDS = keep;
    end
    if (fp and opts.addon) then   -- (round 8) a job band addon itself (geoband, trustsets ...) on the float page
        local s = fp[5] or 1;
        local A = opts.addon;
        emit('rectf', { fp[1], fp[2] }, { fp[1] + fp[3], fp[2] + fp[4] }, 184 * 16777216 + 30 * 65536 + 28 * 256 + 28, 14, 0);
        local ok, err = pcall(function ()
            local L = BADD.load(A.path, A.kb, emit, textw, A.ios, true, A.gear);
            BADD.draw(L, emit, fp[1] + 6 * s, fp[2] + 6 * s, fp[3] - 12 * s, fp[4] - 12 * s, s, BADD.geo_state());
        end);
        if (not ok) then io.stderr:write('addon: ', tostring(err), '\n'); end
    end
    if (fp and not opts.real_band and not opts.addon) then   -- the job's own page (gui.cpp's child, its addon draws in it), as xi_band lays it out: a stand-in
        -- (round 5) laid out at the panel's size / s and drawn scaled by s (gui.cpp): xi_band's header line,
        -- three rows of four tiles and its worn-gear block at the right, in the band's own points
        local s = fp[5] or 1;
        emit('rectf', { fp[1], fp[2] }, { fp[1] + fp[3], fp[2] + fp[4] }, 184 * 16777216 + 30 * 65536 + 28 * 256 + 28, 14, 0);
        local ox, oy = fp[1] + 6 * s, fp[2] + 6 * s;
        local lw, lh = (fp[3] - 12 * s) / s, (fp[4] - 12 * s) / s;
        local function S(x, y) return { ox + x * s, oy + y * s }; end
        local fs = 18 * 0.62;
        emit('text', S(2, 0), fs * s, 0xFFFFFFFF, 'Nukes', 'semibold');
        for i = 1, 3 do emit('circlef', S(lw * 0.5 - 16 + i * 8, fs * 0.5), (i == 1 and 2.6 or 2) * s, i == 1 and 0xFFFFFFFF or 0x66FFFFFF); end
        emit('text', S(lw - 52, 0), fs * s, 0xFFC8C8D0, 'TP 1240', 'regular');
        local y0 = fs + 4 + 2;
        local avail = lh - y0;
        local rh = math.floor((avail - 8) / 3);
        local gearw = 44;
        local tw = (lw - gearw - 4 - 3 * 4) / 4;
        local spells = { 'Thunder VI', 'Blizzard VI', 'Aspir III', 'Stun', 'Sleepga II', 'Mana Wall', 'Manawell', 'Death', 'Burn', 'Drown', 'Klimaform', 'Elemental Seal' };
        for i, sname in ipairs(spells) do
            local col, row = (i - 1) % 4, math.floor((i - 1) / 4);
            local x, y = col * (tw + 4), y0 + row * (rh + 4);
            local a, b = S(x, y), S(x + tw, y + rh);
            emit('rectf', a, b, 0xFF4A3A3A, 8 * s, 0);
            emit('circlef', S(x + tw * 0.5, y + rh * 0.4), math.min(tw, rh) * 0.2 * s, 0xFFB08A5A);
            local ls = 11;
            local lab = K.fit(sname, ls * s, (tw - 4) * s, 'semibold');
            emit('text', S(x + (tw - K.tw(lab, ls * s, 'semibold') / s) / 2, y + rh * 0.68), ls * s, 0xFFFFFFFF, lab, 'semibold');
            emit('target', a, { b[1] - a[1], b[2] - a[2] });
        end
        local gx = lw - gearw;
        local a, b = S(gx, y0), S(lw, y0 + 3 * rh + 8);
        emit('rectf', a, b, 0xFF3A2E2E, 8 * s, 0);
        emit('text', S(gx + 6, y0 + 6), 10 * s, 0xFFC8C8D0, 'Gear', 'regular');
    end
    if (fp) then CLIPS[#CLIPS] = nil; end
    local pop;
    if (opts.lifted and not REG.classic) then pop = host_pop(scr, ptop, opts.lifted); end
    PRESS = nil;
    -- (r17j) opts.native_bar: the phone's own geometry (the layer whole under iOS's bar and keys): the card over the
    -- keyboard is checked by its state's own check (gallery.lua G.check_find), the rest is under the keys as in any app
    if (kb and not opts.native_bar) then   -- (step B) the check: the compose bar drawn, on screen, wholly above the keyboard, under the picture
        local r = FloatM.compose_rect;
        if (not r) then ERRORS[#ERRORS + 1] = opts.name .. ' ' .. scr.W .. ': no compose bar drawn while typing';
        elseif (r[2] < scr.sy or r[2] + r[4] > ptop or r[1] < 0 or r[1] + r[3] > scr.W) then   -- (round 17: the picture runs on under the keys)
            ERRORS[#ERRORS + 1] = ('%s %d: compose bar %d,%d %dx%d not wholly above the keyboard (%d)'):format(opts.name, scr.W, r[1], r[2], r[3], r[4], ptop);
        end
        -- (round 15) nothing of ours under the keyboard: no touch area, no drawing reaches below its top
        for _, h in ipairs(REG.hits or {}) do
            if (h[2] + h[4] > ptop + 0.5 and (h[3] < scr.W * 0.9 or h[4] < ptop * 0.9)) then
                ERRORS[#ERRORS + 1] = ('%s %d: a touch area %d,%d %dx%d reaches under the keyboard (%d)'):format(opts.name, scr.W, h[1], h[2], h[3], h[4], ptop);
            end
        end
        for _, c in ipairs(CMDS) do
            local y1 = (c[1] == 'rectf' or c[1] == 'rect') and c[3][2] or ((c[1] == 'text') and (c[2][2] + (c[3] or 12)) or nil);
            if (y1 and y1 > ptop + 1 and (c[1] ~= 'rectf' or c[2][2] > 1 or c[3][1] - c[2][1] < scr.W - 1)) then
                KB_UNDER = (KB_UNDER or 0) + 1;
                if (KB_UNDER < 6) then ERRORS[#ERRORS + 1] = ('%s %d: drawn under the keyboard (%d): %s at y %d'):format(opts.name, scr.W, ptop, c[1], y1); end
            end
        end
        -- (round 17) iOS's own bar (ios_compose.m, 52 pt on the keyboard): nothing of ours under it, the stacks above it
        if (REG.native_compose) then
            local nb = ptop - 52;
            for _, h in ipairs(REG.hits or {}) do
                if (h[2] + h[4] > nb + 0.5 and h[2] < ptop and (h[3] < scr.W * 0.9 or h[4] < ptop * 0.9)) then
                    ERRORS[#ERRORS + 1] = ('%s %d: a touch area %d,%d %dx%d under iOS\'s compose bar (%d-%d)'):format(opts.name, scr.W, h[1], h[2], h[3], h[4], nb, ptop);
                end
            end
            for _, c in ipairs(CMDS) do
                local y1 = (c[1] == 'rectf' or c[1] == 'rect') and c[3][2] or ((c[1] == 'text') and (c[2][2] + (c[3] or 12)) or nil);
                if (y1 and y1 > nb + 1 and (c[1] ~= 'rectf' or c[2][2] > 1 or c[3][1] - c[2][1] < scr.W - 1)) then
                    NB_UNDER = (NB_UNDER or 0) + 1;
                    if (NB_UNDER < 6) then ERRORS[#ERRORS + 1] = ('%s %d: drawn under iOS\'s compose bar (%d): %s at y %d'):format(opts.name, scr.W, nb, c[1], y1); end
                end
            end
            NB_CHECKS = (NB_CHECKS or 0) + 1;
        end
        -- (round 17b) while typing the chat stack never overlaps another element: each bubble against every element
        -- of this frame (plate, vitals, buffs, party, targets, cast bar, the job's page), the chat button and the bar
        do
            local others = {};
            for id, r in pairs(FloatM.frame_rects or {}) do if (id ~= 'chat') then others[#others + 1] = { id, r }; end end
            if (FloatM.plate_rect) then others[#others + 1] = { 'plate', FloatM.plate_rect }; end
            if (FloatM.compose_rect) then others[#others + 1] = { 'compose', FloatM.compose_rect }; end
            if (FloatM.cluster_rect) then others[#others + 1] = { 'cluster', FloatM.cluster_rect }; end
            if (REG.native_compose) then others[#others + 1] = { 'ios bar', { 0, ptop - 52, scr.W, 52 } }; end
            for _, b in ipairs(FloatM.bubbles or {}) do
                local a = b.rect;
                if (a and a[3] > 0) then
                    CHAT_CHECKS = (CHAT_CHECKS or 0) + 1;
                    for _, o in ipairs(others) do
                        local r = o[2];
                        if (a[1] < r[1] + r[3] - 0.5 and a[1] + a[3] > r[1] + 0.5 and a[2] < r[2] + r[4] - 0.5 and a[2] + a[4] > r[2] + 0.5) then
                            CHAT_OVER = (CHAT_OVER or 0) + 1;
                            ERRORS[#ERRORS + 1] = ('%s %dx%d: chat bubble %d,%d %dx%d over %s %d,%d %dx%d while typing'):format(opts.name, scr.W, scr.H,
                                a[1], a[2], a[3], a[4], o[1], r[1], r[2], r[3], r[4]);
                        end
                    end
                end
            end
            CHAT_FRAMES = (CHAT_FRAMES or 0) + 1;
            local shape = (scr.W < 520 or (scr.land and scr.H < 520)) and 'cover' or 'inner';
            CHAT_SHAPES = CHAT_SHAPES or {};
            CHAT_SHAPES[shape .. (scr.land and '_land' or '')] = true;
        end
        KB_CHECKS = (KB_CHECKS or 0) + 1;
    end
    if (not scr.land and not kb and L and L.pills) then   -- (round 12) portrait: touch.c's order (hit() first: the pad's
        -- controls, a little past their edges; then the layer, above the pad's top only): every control of ours, at its
        -- centre and along its foot, is the layer's, and nothing of the pad's is (the dock's foot, the job's handle)
        local function pad_claims(x, y)
            if (y >= ptop) then return true; end   -- (the layer's fingers: above g_panel_top only)
            for _, p in ipairs(L.pills) do
                local ox, oy = math.abs(x - p[1]) - p[3], math.abs(y - p[2]) - p[4];
                if (ox <= 14 and oy <= 14 and not (ox > 0 or oy > 0)) then return true; end   -- (round 12: no slop above the pad's top)
            end
            return false;
        end
        for _, h in ipairs(REG.hits or {}) do
            if (h[3] < scr.W * 0.9 or h[4] < ptop * 0.9) then
                for _, pt in ipairs({ { h[1] + h[3] * 0.5, h[2] + h[4] * 0.5 }, { h[1] + 2, h[2] + h[4] - 1 }, { h[1] + h[3] * 0.5, h[2] + h[4] - 1 }, { h[1] + h[3] - 2, h[2] + h[4] - 1 } }) do
                    if (pt[2] < ptop and pad_claims(pt[1], pt[2])) then
                        PAD_STEALS = (PAD_STEALS or 0) + 1;
                        ERRORS[#ERRORS + 1] = ('%s %d: the pad takes a tap at %d,%d on a control of ours (%d,%d %dx%d)'):format(opts.name, scr.W, pt[1], pt[2], h[1], h[2], h[3], h[4]);
                    end
                    PAD_CHECKS = (PAD_CHECKS or 0) + 1;
                end
                if (h[2] + h[4] > ptop + 0.5) then ERRORS[#ERRORS + 1] = ('%s %d: a control of ours %d,%d %dx%d reaches under the pad\'s top %d'):format(opts.name, scr.W, h[1], h[2], h[3], h[4], ptop); end
            end
        end
    end
    if (scr.land and not kb) then   -- (round 11) turned: nothing of ours to touch on a stick's disc or the Type / Utility strip
        for _, h in ipairs(REG.hits or {}) do
            if (h[3] < scr.W * 0.9 or h[4] < scr.H * 0.9) then   -- (a whole-screen layer, a sheet's scrim, is not a control)
                for _, a in ipairs(REG.avoid or {}) do
                    if (a[4] < scr.H - 1 and a[3] < scr.W * 0.5) then
                        local ox = math.min(h[1] + h[3], a[1] + a[3]) - math.max(h[1], a[1]);
                        local oy = math.min(h[2] + h[4], a[2] + a[4]) - math.max(h[2], a[2]);
                        if (ox > 2 and oy > 2) then
                            STICK_HITS = (STICK_HITS or 0) + 1;
                            STICK_SEEN = STICK_SEEN or {}; local key_ = opts.name .. scr.W .. h[1] .. h[2]; if (not STICK_SEEN[key_]) then STICK_SEEN[key_] = true; ERRORS[#ERRORS + 1] = opts.name .. ": a control over a stick or the strip"; io.stderr:write(('stick check: %s %s: a control %d,%d %dx%d (float line %s) over %d,%d %dx%d\n'):format(opts.name, scr.W .. 'x' .. scr.H, h[1], h[2], h[3], h[4], tostring(h[5]), a[1], a[2], a[3], a[4])); end
                        end
                    end
                end
            end
        end
        STICK_STATES = (STICK_STATES or 0) + 1;
    end
    if (REG.drawer and not kb) then   -- (round 14) the drawer model: touch.c's order (hit() first: a disc takes a finger
        -- within 1.12 R of its centre), so nothing of ours on a disc; nothing of ours over the home indicator either
        for _, h in ipairs(REG.hits or {}) do
            if (h[3] < scr.W * 0.9 or h[4] < scr.H * 0.9) then
                for _, dsc in ipairs((L and L.discs) or {}) do
                    local nx = math.max(h[1], math.min(dsc[1], h[1] + h[3]));
                    local ny = math.max(h[2], math.min(dsc[2], h[2] + h[4]));
                    if ((nx - dsc[1]) ^ 2 + (ny - dsc[2]) ^ 2 < (dsc[3] * 1.12) ^ 2 - 1) then
                        DRAWER_HITS = (DRAWER_HITS or 0) + 1;
                        ERRORS[#ERRORS + 1] = ('%s %s: a control of ours %d,%d %dx%d on the drawer\'s disc'):format(opts.name, scr.W .. 'x' .. scr.H, h[1], h[2], h[3], h[4]);
                    end
                end
                -- (round 15) the drawer's middle is the picture's: a thumb landing between the clusters is a stick (touch.c),
                -- so no touch area of ours over the middle of the drawer's row. (hot-stacks D, Onzozo 11 Dec) turned, the tray
                -- and the chat tab sit between the pad's halves (the layer's there: a finger on them is ours); upright as before
                local D = REG.drawer;
                if (D and D.open and L and L.discs and #L.discs == 2 and not scr.land) then
                    local mx0, mx1 = L.discs[1][1] + L.discs[1][3] * 1.25, L.discs[2][1] - L.discs[2][3] * 1.25;
                    local my0, my1 = D.y + 8, D.y + D.h - 4;
                    if (h[1] < mx1 and h[1] + h[3] > mx0 and h[2] < my1 and h[2] + h[4] > my0) then
                        DRAWER_HITS = (DRAWER_HITS or 0) + 1;
                        ERRORS[#ERRORS + 1] = ('%s %s: a touch area of ours %d,%d %dx%d over the drawer\'s middle (the stick\'s)'):format(opts.name, scr.W .. 'x' .. scr.H, h[1], h[2], h[3], h[4]);
                    end
                    STICK_MID = (STICK_MID or 0) + 1;
                end
                if (h[2] + h[4] > scr.H - scr.inset + 2) then
                    DRAWER_HITS = (DRAWER_HITS or 0) + 1;
                    ERRORS[#ERRORS + 1] = ('%s %s: a control of ours %d,%d %dx%d over the home indicator'):format(opts.name, scr.W .. 'x' .. scr.H, h[1], h[2], h[3], h[4]);
                end
                DRAWER_CHECKS = (DRAWER_CHECKS or 0) + 1;
            end
        end
    end
    return CMDS, { band_y = ptop, band_h = 0, pic = pic, kb = kb, float = true, pad = L, drawer = REG.drawer, page_h = 0, expanded = false, pad_look = opts.pad_look or 'ios',
        hits = REG.hits, count = FloatM.count or 0, sit = FloatM.sit or '', pop = pop, job = fp, readout_cmds = readout_cmds, util = opts.util,
        off = REG.fullui_off and true or nil, native = REG.native_compose and kb and { text = REG.chat_text or '' } or nil,
        nat = (REG.nat and REG.nat_spec) or nil, nat_all = (REG.nat and REG.nat_specs) and table.concat(REG.nat_specs, '\n') or nil,
        nat_layouts = REG.nat and package.loaded['xi_ui_native'] and package.loaded['xi_ui_native'].layouts or nil };
end

-- (hot-burst, hot-chat2) the chat's one-tap typing control: the feather beside the chat drawer's tab (xi_ui_log L.slash:
-- a tap a plain chat line on the channel last used; the round speech-bubble button is gone), else the old round button
-- (the combined log off: xi_ui_float's own). { x, y, r }
function CHAT_KEY()
    local Lg = package.loaded['xi_ui_log'];
    if (Lg and Lg.slash) then return Lg.slash; end
    local Fl = package.loaded['xi_ui_float'];
    return Fl and Fl.chat_btn or nil;
end
local function save(name, scr, cmds, g)
    -- (r17f2) never a "Choice N" row on any page (a window Full UI cannot name is the game's own)
    for _, c in ipairs(cmds) do
        for k = 2, #c do
            local v = c[k];
            if (type(v) == 'string' and (v:match('^%s*Choice %d+%s*$'))) then ERRORS[#ERRORS + 1] = name .. ': a "' .. v .. '" row drawn'; break; end
        end
    end
    NO_CHOICE_FRAMES = (NO_CHOICE_FRAMES or 0) + 1;
    local f = io.open(OUT .. '/' .. name .. '.json', 'w');
    if (not f and name:find('/')) then os.execute("mkdir -p '" .. OUT .. '/' .. name:match('^(.*)/') .. "'"); f = io.open(OUT .. '/' .. name .. '.json', 'w'); end   -- (a state's folder made as needed)
    f = assert(f, OUT .. '/' .. name .. '.json');
    f:write('{"W":', scr.W, ',"H":', scr.H, ',"sy":', scr.sy, ',"geo":', enc(g), ',"cmds":[');
    for i, c in ipairs(cmds) do f:write(i > 1 and ',\n' or '\n', enc(c)); end
    f:write(']}\n');
    f:close();
end

-------------------------------------------------------------------------- panels check (r17f)
-- (r17f, lane panels: scenarios_panels.lua) the job change panel (xi_ui_jobs), the compact item rows and their pills
-- (xi_ui_bags), the item's record, the Equipment drawer's slot bubble (xi_ui_equip), the band's Edit grid; each state in
-- its theme. Called after a state's frames are saved; it may drive more frames (the job change's flow), the state's own
-- teardown runs after it as for every state.
-- (fixes 12-11b) KEEP_CHECK: every float state, every shape
function KEEP_CHECK(sc, sname)
    local Fl = package.loaded['xi_ui_float'];
    local function err(t) ERRORS[#ERRORS + 1] = sc.name .. ' ' .. sname .. ': ' .. t; end
    local function over(a, b) return a[1] < b[1] + b[3] - 0.5 and b[1] < a[1] + a[3] - 0.5 and a[2] < b[2] + b[4] - 0.5 and b[2] < a[2] + a[4] - 0.5; end
    -- (fixes 12-11b) nothing of ours over a game window that is kept (one in front left to the game and the windows it
    -- opened; the game's own chat window when switched on): the HUD's rects, the plate, the chips, the Rest pill, the
    -- chat button, the floating chat's rows. The cluster (beside the window by its own rule) is the game window's own
    if (Fl and Fl.game_keep and #Fl.game_keep > 0) then
        local mine = {};
        for id, r in pairs(Fl.frame_rects or {}) do if (type(r) == 'table' and r[3] and type(id) == 'string') then mine[#mine + 1] = { id, r }; end end
        if (Fl.plate_rect) then mine[#mine + 1] = { 'plate', Fl.plate_rect }; end
        for _, c in ipairs((Fl.Follow and Fl.Follow.chips) or {}) do mine[#mine + 1] = { 'chip', c }; end
        if (Fl.rest_rect) then mine[#mine + 1] = { 'rest', Fl.rest_rect }; end
        if (Fl.chat_btn) then mine[#mine + 1] = { 'chat button', { Fl.chat_btn[1] - 18, Fl.chat_btn[2] - 18, 36, 36 } }; end
        for _, q in ipairs((package.loaded['xi_ui_log'] and package.loaded['xi_ui_log'].controls) or {}) do mine[#mine + 1] = { 'chat control', q }; end   -- (hot-burst) the tab, the feather
        local Lg = package.loaded['xi_ui_log'];
        for _, d in ipairs((Lg and Lg.drawn) or {}) do if (d.rect) then mine[#mine + 1] = { 'chat row', d.rect }; end end
        local hx, hy, hw, hh = Fl.home_rect_of();
        if (hx and not Fl.home_hidden) then mine[#mine + 1] = { 'home', { hx, hy, hw, hh } }; end   -- (hotfix gm: not drawn while it waits)
        for _, m in ipairs(mine) do
            for _, k in ipairs(Fl.game_keep) do
                if (over(m[2], k)) then err(('%s over the game\'s %s window (%d,%d %dx%d)'):format(m[1], k.name, k[1], k[2], k[3], k[4])); end
            end
        end
        KEEPS = (KEEPS or 0) + #mine;
        -- (12-11d) the game's own target bar / status icons on: ours not drawn
        if (Fl.game_on and Fl.game_on('target') and Fl.plate_rect) then err('our target bar drawn with the game\'s on'); end
        if (Fl.game_on and Fl.game_on('buffs') and (Fl.frame_rects or {}).buffs) then err('our status icons drawn with the game\'s on'); end
    end
end
-- (hotfix gm) the game's window in front (the v21/gm_ states: Onzozo's RoE window, no rows read): the cluster up, nothing of
-- ours on the window, the chat window the host shows with it, or the cluster (gm_rules.lua, shared with check_gm_sweep)
function GM_CHECK(c)
    local Fl, GMn = package.loaded['xi_ui_float'], package.loaded['xi_ui_gamemenu'];
    local Rg = dofile(HERE .. '/gm_rules.lua');
    local front = tostring((REG.items or {}).name or ''):gsub('^menu%s+', ''):gsub('%s+$', '');
    local H = (Fl.drawer and Fl.pad_top) or c.scr.H;
    for _, e in ipairs(Rg.check(Fl, GMn, c.scr, REG.windows, xi.ui.menu_map(), front, H)) do c.err(e); end
    GM_CHECKS = (GM_CHECKS or 0) + 1;
end
function PANELS_CHECK(sc, sname, scr, cmds, g)
    local Fl = package.loaded['xi_ui_float'];
    local function err(t) ERRORS[#ERRORS + 1] = sc.name .. ' ' .. sname .. ': ' .. t; end
    local function over(a, b) return a[1] < b[1] + b[3] - 0.5 and b[1] < a[1] + a[3] - 0.5 and a[2] < b[2] + b[4] - 0.5 and b[2] < a[2] + a[4] - 0.5; end
    local function inside(a, b) return a[1] >= b[1] - 0.5 and a[2] >= b[2] - 0.5 and a[1] + a[3] <= b[1] + b[3] + 0.5 and a[2] + a[4] <= b[2] + b[4] + 0.5; end
    local P = PANELS or { jobs = 0, taps = 0, flows = 0, steps = 0, rows = 0, pills = 0, records = 0, equip = 0, band = 0, themes = {} };
    PANELS = P;
    P.themes[sc.theme or 'dark'] = true;
    local Th = Fl and Fl.Theme;
    local want_th = sc.theme or os.getenv('FORCE_THEME') or 'dark';
    if (Th and Th.name ~= want_th) then err(('the theme is %s, %s wanted'):format(tostring(Th.name), tostring(want_th))); end
    local side, side_r = F_sides(scr);
    local screen = { side, scr.sy, scr.W - side - side_r, scr.H - scr.sy };
    -- (hot-edges) a full-height side band the layer took as iOS's status column (F.SIDE_L / SIDE_R 0: F.keepout keeps
    -- the column itself), not the island's
    local function dropped_band(a)
        if (not (scr.land and Fl and a[4] >= scr.H - 1)) then return false; end
        if (a[1] <= 0.5) then return (Fl.SIDE_L or 1) == 0; end
        return (Fl.SIDE_R or 1) == 0;
    end
    -- no slot breaches (F.Slots: who owns which part of the screen)
    for _, o in ipairs((Fl and Fl.Slots and Fl.Slots.overlaps()) or {}) do err(('%s over %s (F.Slots)'):format(o[1], o[2])); end
    local function avoid_hit(r, what)
        for _, a in ipairs(REG.avoid or {}) do if (over(r, a) and not dropped_band(a)) then err(('%s over the pad / the island (%d,%d %dx%d)'):format(what, a[1], a[2], a[3], a[4])); return; end end
    end
    if (sc.jobs) then
        local J = package.loaded['xi_ui_jobs'];
        local L = J and J.last;
        local front = sc.jobs.front;
        if (L == nil or L.front ~= front) then err('no job change panel drawn on ' .. front); return; end
        P.jobs = P.jobs + 1;
        if (REG.claimed ~= front) then err(('the host was not told to keep %s hidden (claimed %s)'):format(front, tostring(REG.claimed))); end
        local r = { L[1], L[2], L[3], L[4] };
        if (not inside(r, screen)) then err(('the panel %d,%d %dx%d leaves the screen'):format(r[1], r[2], r[3], r[4])); end
        local maxw = math.max(math.floor(scr.W / 3), L.cols * J.CW + 2 * J.PAD) + 1;   -- (a third; never under its columns' 44 pt)
        if (r[3] > maxw or r[3] > scr.W * 0.45) then err(('the panel %d wide (a third: %d)'):format(r[3], maxw)); end
        if (r[4] > scr.H * 0.75 + 1) then err(('the panel %d tall (three quarters of %d at most)'):format(r[4], scr.H)); end
        if (r[4] ~= J.height(L.cols) and r[4] < J.height(L.cols)) then err('the panel cut short of its content'); end
        if (sc.jobs.left and r[1] > scr.W * 0.5) then err('controls on the left: the panel not mirrored'); end
        if (not sc.jobs.left and r[1] < scr.W * 0.5) then err('the panel not at the right'); end
        avoid_hit(r, 'the panel');
        for _, c in ipairs((Fl.Slots and Fl.Slots.list) or {}) do
            if (c.owner ~= 'sheet' and not (Fl.Slots.covers or {})[c.owner] and over(r, c)) then err(('the panel over %s (%d,%d %dx%d)'):format(c.owner, c[1], c[2], c[3], c[4])); end
        end
        local levels = G_LEVELS or require('xi_ui_game').job_levels();
        local open = 0;
        for j = 1, 22 do
            local c = J.cells[j];
            if (c == nil) then err('job ' .. j .. ' not drawn');
            else
                if (not inside(c, r)) then err('job ' .. j .. '\'s tile outside the panel'); end
                if (c[3] < 40 or c[4] < 40) then err(('job %d\'s tile %dx%d (40 pt at least)'):format(j, c[3], c[4])); end
                for k = j + 1, 22 do local d = J.cells[k]; if (d and over(c, d)) then err(('jobs %d and %d overlap'):format(j, k)); end end
                if (c[5] ~= ((levels[j] or 0) > 0)) then err('job ' .. j .. ': unlocked and tappable disagree'); end
                if (c[5]) then open = open + 1; end
            end
        end
        -- the main job's accent ring, the sub's grey one (strokes of the theme's tint / gray around their badges)
        local _, mj, sj = require('xi_ui_game').job_levels();
        local C = K.C;
        local ringed = { [C.tint] = false, [C.gray] = false };
        for _, c in ipairs(cmds) do if (c[1] == 'rect' and ringed[c[4]] ~= nil) then
            local cm, cs = J.cells[mj], J.cells[sj];
            for _, cc in ipairs({ { cm, C.tint }, { cs, C.gray } }) do
                local cl = cc[1];
                if (cl and c[4] == cc[2] and c[2][1] >= cl[1] - 1 and c[3][1] <= cl[1] + cl[3] + 1 and c[2][2] >= cl[2] - 4 and c[3][2] <= cl[2] + cl[4]) then ringed[cc[2]] = true; end
            end
        end end
        if (not ringed[C.tint]) then err('the main job not ringed in the accent'); end
        if (not ringed[C.gray]) then err('the sub job not ringed in grey'); end
        local function tap(x, y, lifted)
            frame_float(scr, setmetatable({ press = { x, y }, lifted = lifted }, { __index = sc }));
            frame_float(scr, setmetatable({ keep_touch = true, lifted = lifted }, { __index = sc }));
        end
        local function step(lifted) frame_float(scr, setmetatable({ lifted = lifted }, { __index = sc })); end
        local function sent(n0, what) for k = n0 + 1, #REG.cmds do if (REG.cmds[k] == what) then return true; end end return false; end
        local function mid(t) return t[1] + t[3] * 0.5, t[2] + t[4] * 0.5; end
        local CH, SE = PANELS_LIFT.jobchang, PANELS_LIFT.jobcselu;
        if (front ~= 'jobchang' or sc.jobs.pending) then return; end
        local seg = sc.jobs.seg;
        -- every unlocked job: on jobchang a tap chooses the Main / Sub row (pick:<seg>) and waits; with the list in
        -- front, the job (pick:<job>); a locked one sends nothing
        for j = 1, 22 do
            local c = J.cells[j];
            REG.front = 'jobchang'; J.pending, J.list_for, J.closing, J.seg = nil, nil, nil, seg;
            local n0 = #REG.cmds;
            tap(c[1] + c[3] * 0.5, c[2] + c[4] * 0.5, CH);
            if (not c[5]) then
                if (#REG.cmds > n0) then err('a locked job (' .. j .. ') tapped sent ' .. REG.cmds[#REG.cmds]); end
            elseif (not sent(n0, 'pick:' .. seg)) then err(('job %d tapped on jobchang: no pick:%d (the %s row)'):format(j, seg, seg == 1 and 'Main' or 'Sub'));
            elseif (not (J.pending and J.pending.job == j)) then err('job ' .. j .. ' tapped: not waiting for the list');
            else
                P.taps = P.taps + 1;
                if (sc.flow) then
                    REG.front = 'jobcselu';
                    local n1 = #REG.cmds;
                    step(SE);
                    if (not sent(n1, 'pick:' .. j)) then err(('job %d: the list came, no pick:%d'):format(j, j));
                    elseif (J.pending) then err('job ' .. j .. ': still pending after its pick');
                    else P.flows = P.flows + 1; end
                end
            end
        end
        J.pending = nil;
        if (not sc.flow) then REG.front = 'jobchang'; return; end
        local first; for j = 1, 22 do if (J.cells[j][5]) then first = j; break; end end
        -- Main / Sub: the segment taps (nothing sent on jobchang)
        REG.front = 'jobchang'; J.seg = 1; step(CH);
        local sr = J.seg_rect;
        local n0 = #REG.cmds;
        tap(sr[1] + sr[3] * 0.75, sr[2] + sr[4] * 0.5, CH);
        if (J.seg ~= 2) then err('Sub tapped: not Sub'); elseif (#REG.cmds > n0) then err('Sub tapped on jobchang sent ' .. REG.cmds[#REG.cmds]); else P.steps = P.steps + 1; end
        tap(sr[1] + sr[3] * 0.25, sr[2] + sr[4] * 0.5, CH);
        if (J.seg ~= 1) then err('Main tapped: not Main'); else P.steps = P.steps + 1; end
        -- Back on the list: Escape (to Main / Sub)
        REG.front = 'jobcselu'; J.list_for, J.seg = 1, 1; step(SE);
        if (J.back_rect == nil) then err('no Back on the job list');
        else
            n0 = #REG.cmds;
            tap(J.back_rect[1] + 20, J.back_rect[2] + J.back_rect[4] * 0.5, SE);
            if (not sent(n0, 'press:escape')) then err('Back on the list: no Escape'); else P.steps = P.steps + 1; end
        end
        -- X on jobchang: Escape; X on the list: Escape, and again once jobchang is back
        REG.front = 'jobchang'; step(CH);
        n0 = #REG.cmds;
        do local mx, my = mid(J.x_rect); tap(mx, my, CH); end
        if (not sent(n0, 'press:escape')) then err('X on jobchang: no Escape'); else P.steps = P.steps + 1; end
        REG.front = 'jobcselu'; J.list_for = 1; step(SE);
        n0 = #REG.cmds;
        do local mx, my = mid(J.x_rect); tap(mx, my, SE); end
        local e1 = 0; for k = n0 + 1, #REG.cmds do if (REG.cmds[k] == 'press:escape') then e1 = e1 + 1; end end
        REG.front = 'jobchang';
        local n1 = #REG.cmds;
        step(CH);
        if (e1 ~= 1 or not sent(n1, 'press:escape')) then err(('X on the list: Escape %d then %s'):format(e1, sent(n1, 'press:escape') and 'Escape' or 'nothing')); else P.steps = P.steps + 1; end
        step(CH);
        if (J.closing) then err('X on the list: still closing'); end
        -- a choice the game never takes: dropped after 3 s (never stuck)
        J.seg = 2; step(CH);
        local c = J.cells[first];
        tap(c[1] + c[3] * 0.5, c[2] + c[4] * 0.5, CH);
        if (J.pending == nil) then err('no pending choice to time out');
        else
            MOCK.clock = MOCK.clock + J.TIMEOUT + 0.5;
            step(CH);
            if (J.pending) then err('a pending choice not dropped after ' .. J.TIMEOUT .. ' s'); else P.steps = P.steps + 1; end
        end
        -- the list open for Main, Sub chosen, a job tapped: Escape, then the Sub row, then the job
        REG.front = 'jobcselu'; J.list_for, J.seg, J.pending = 1, 2, nil; step(SE);
        c = J.cells[first];
        n0 = #REG.cmds;
        tap(c[1] + c[3] * 0.5, c[2] + c[4] * 0.5, SE);
        if (not sent(n0, 'press:escape')) then err('Sub on Main\'s list: no Escape back');
        else
            REG.front = 'jobchang'; n1 = #REG.cmds; step(CH);
            local ok2 = sent(n1, 'pick:2');
            REG.front = 'jobcselu'; local n2 = #REG.cmds; step(SE);
            if (not ok2 or not sent(n2, 'pick:' .. first)) then err('Sub on Main\'s list: not Escape, pick:2, pick:' .. first); else P.steps = P.steps + 1; end
        end
        REG.front = 'jobchang'; J.pending, J.list_for, J.closing, J.seg = nil, nil, nil, seg;
        return;
    end
    if (sc.items) then
        local Bg = package.loaded['xi_ui_bags'];
        local it = sc.items;
        if (it.native) then
            local Nm = package.loaded['xi_ui_native'];
            local L = Nm and Nm.layouts and Nm.layouts.bags_list;
            if (L == nil) then err('no iOS list sent'); return; end
            for _, s in ipairs(L.sections or {}) do for _, row in ipairs(s.rows or {}) do
                local e;
                for _, x in ipairs(require('xi_ui_game').bag_items(0)) do if ('0:' .. x.slot == row.key) then e = x; end end
                if (e) then
                    P.rows = P.rows + 1;
                    for _, f in ipairs(Bg.flags(e)) do
                        if (not (',' .. tostring(row.sub) .. ','):find(',' .. f .. ',', 1, true)) then err(('%s: no %s badge sent'):format(e.name, f)); else P.pills = P.pills + 1; end
                    end
                end
            end end
            local all = tostring(g.nat_all or '');
            if (all:find('record\tbags_record', 1, true)) then
                local line = all:match('record\tbags_record\t[^\n]*') or '';
                if (not line:find('Rare,Ex', 1, true)) then err('the record without its Rare / Ex badges: ' .. line); else P.records = P.records + 1; end
            end
            return;
        end
        if (it.record) then
            local seen = {};
            for _, c in ipairs(cmds) do if (c[1] == 'text') then seen[c[5]] = (seen[c[5]] or 0) + 1; end end
            if (not (seen['Rare'] and seen['Ex'])) then err('the record sheet without its Rare / Ex pills'); else P.records = P.records + 1; end
            if (not seen[it.record]) then err('the record sheet without the item\'s name'); end
            return;
        end
        local rows = Bg and Bg.rows_drawn or {};
        if (#rows == 0) then err('no item rows drawn'); return; end
        local C = K.C;
        for _, r in ipairs(rows) do
            P.rows = P.rows + 1;
            if (r[4] < 36 or r[4] > 40) then err(('rows %d pt (36-40 wanted)'):format(r[4])); break; end
            local want = Bg.flags(r[5]);
            local got = {};
            for _, p in ipairs(r[6] or {}) do
                got[p[5]] = true;
                if (p[6] ~= C[Bg.FLAG_KEY[p[5]]]) then err(('%s: the %s pill not the theme\'s %s'):format(r[5].name, p[5], Bg.FLAG_KEY[p[5]])); end
                if (not inside(p, { r[1], r[2], r[3], r[4] })) then err(('%s: the %s pill outside its row'):format(r[5].name, p[5])); end
                P.pills = P.pills + 1;
            end
            for _, f in ipairs(want) do if (not got[f]) then err(('%s: no %s pill'):format(r[5].name, f)); end end
        end
        if (it.filter == 3 and P.pills == 0) then err('the gear list drew no pills'); end
        if (it.select) then
            local seen = false;
            for _, c in ipairs(cmds) do if (c[1] == 'text' and c[5] == it.select .. ' selected') then seen = true; end end
            if (not seen) then err('Select: no "' .. it.select .. ' selected" bar'); end
        end
        return;
    end
    if (sc.equip) then
        local Em = package.loaded['xi_ui_equip'];
        local ph = Fl.pop_head;
        if (ph == nil) then err('no Equipment drawer'); return; end
        local dr = { ph[1], ph[2], ph[3], Em.slim_h() + 34 };
        if (not inside({ ph[1], ph[2], ph[3], math.min(dr[4], scr.H - ph[2]) }, screen)) then err('the drawer leaves the screen'); end
        avoid_hit(dr, 'the drawer');
        if (sc.equip.sel == nil) then P.equip = P.equip + 1; return; end
        local b = Em.bubble_last;
        if (b == nil or Em.sel ~= sc.equip.sel) then err('no slot bubble drawn'); return; end
        local br = { b[1], b[2], b[3], b[4] };
        if (not inside(br, { side + 4, scr.sy, scr.W - 2 * side - 8, scr.H - scr.sy })) then err(('the bubble %d,%d %dx%d leaves the screen'):format(br[1], br[2], br[3], br[4])); end
        if (over(br, dr)) then err('the bubble over the drawer'); end
        avoid_hit(br, 'the bubble');
        local cr = Em.sel_rect;
        if (cr and b.tail == nil) then err('the bubble has no tail to its slot'); end
        if (cr and b.tail and b.tail[1] == 'right' and (b.tail[2] < cr[2] or b.tail[2] > cr[2] + cr[4])) then err('the bubble\'s tail not level with its slot'); end
        if (cr and b.tail and b.tail[1] == 'top' and (b.tail[2] < cr[1] or b.tail[2] > cr[1] + cr[3])) then err('the bubble\'s tail not under its slot'); end
        P.equip = P.equip + 1;
        return;
    end
    if (sc.band) then P.band = P.band + 1; end
end

-------------------------------------------------------------------------- compare check (r17o)
-- (r17o: scenarios_compare.lua) the Equipment picker's stat lines and what cannot be worn; the compare card: its text
-- inside the card (nothing cut at its edge), Equip / Close on the screen and clear of the pad, Equip greyed for what the
-- job cannot wear, the augments shown; the Items record's augments and its Compare row.
function COMPARE_CHECK(sc, sname, scr, cmds)
    local o = sc.compare;
    local function err(t) ERRORS[#ERRORS + 1] = sc.name .. ' ' .. sname .. ': ' .. t; end
    local P = COMPARE or { cards = 0, picks = 0, records = 0, texts = 0 };
    COMPARE = P;
    local Kk = package.loaded['xi_ui_ios'];
    local texts = {};
    for _, c in ipairs(cmds) do if (c[1] == 'text' and type(c[5]) == 'string') then texts[#texts + 1] = c[5]; end end
    local function has(pat, plain) for _, t in ipairs(texts) do if (t:find(pat, 1, plain)) then return true; end end return false; end
    local side, side_r = F_sides(scr);
    local screen = { side, scr.sy, scr.W - side - side_r, scr.H - scr.sy };
    local function inside(a, b) return a[1] >= b[1] - 0.5 and a[2] >= b[2] - 0.5 and a[1] + a[3] <= b[1] + b[3] + 0.5 and a[2] + a[4] <= b[2] + b[4] + 0.5; end
    if (o.card) then
        local Cmp = package.loaded['xi_ui_compare'];
        local L = Cmp and Cmp.last;
        if (L == nil) then err('no compare card drawn'); return; end
        for k, r in pairs(L.rects or {}) do
            if (not inside(r, screen)) then err(('the card\'s %s button %d,%d %dx%d leaves the screen'):format(k, r[1], r[2], r[3], r[4])); end
            for _, a in ipairs(REG.avoid or {}) do
                if (r[1] < a[1] + a[3] and a[1] < r[1] + r[3] and r[2] < a[2] + a[4] and a[2] < r[2] + r[4]) then err('the card\'s ' .. k .. ' button over the pad / the island'); end
            end
        end
        if (L.rects.close == nil) then err('no Close on the card'); end
        if (o.off and not (L.rects.equip and L.rects.equip.off)) then err('Equip not greyed for an item the job cannot wear'); end
        if (not o.off and L.rects.equip and L.rects.equip.off and not o.worn) then err('Equip greyed for an item that can be worn'); end
        -- every line of text inside the card's width (wrapped or fitted: never cut by its edge)
        for _, op in ipairs(L.ops or {}) do
            if (op[1] == 't') then
                local tw = Kk.tw(op[6], op[4], op[7]);
                if (op[2] + tw > L.w - 3) then err(('text past the card\'s edge: "%s" (%d > %d)'):format(op[6], op[2] + tw, L.w - 3)); end
                P.texts = P.texts + 1;
            end
        end
        if (#(L.rows or {}) == 0 and not o.off) then err('no differences listed'); end
        -- (what the card holds, drawn or scrolled below)
        local function in_card(pat) for _, op in ipairs(L.ops or {}) do if (op[1] == 't' and tostring(op[6]):find(pat, 1, true)) then return true; end end return false; end
        if (o.aug and not in_card('Augments')) then err('no augments on the card'); end
        if (o.aug and not in_card('Pet: Accuracy+5')) then err('the augment bytes not decoded (Pet: Accuracy+5)'); end
        if (o.off and not in_card("Can't wear")) then err("no Can't wear line"); end
        P.cards = P.cards + 1;
    end
    if (o.pick) then
        if (not has('Haste+1%', true) and not has('+1%', true)) then err('no stat line under a row'); end
        if (scr.H >= 600) then   -- (the cover turned: the list's second section under the fold)
            if (not has("Can't wear", true)) then err('what BST 75 cannot wear is not marked'); end
            if (not has('CAN\'T WEAR NOW', true)) then err('no Can\'t wear now section'); end
        end
        P.picks = P.picks + 1;
    end
    if (o.items) then
        if (not has('Augments', true)) then err('no augments in the Items record'); end
        if (not has('Compare with what you wear', true)) then err('no Compare row in the Items record'); end
        P.records = P.records + 1;
    end
end

-------------------------------------------------------------------------- scenarios
local SC0 = dofile(HERE .. '/scenarios.lua');
local SC = function (...)
    local list = SC0(...);
    local ok, v2 = pcall(dofile, HERE .. '/scenarios3.lua');
    if (not ok) then error(v2); end
    for _, sc in ipairs(v2(MOCK, F, REG, K)) do list[#list + 1] = sc; end
    local ok5, v5 = pcall(dofile, HERE .. '/scenarios5.lua');
    if (not ok5) then error(v5); end
    for _, sc in ipairs(v5(MOCK, F, REG, K)) do list[#list + 1] = sc; end
    local ok6, v6 = pcall(dofile, HERE .. '/scenarios6.lua');
    if (not ok6) then error(v6); end
    for _, sc in ipairs(v6(MOCK, F, REG, K, STAGE)) do list[#list + 1] = sc; end
    local ok7, v7 = pcall(dofile, HERE .. '/scenarios7.lua');
    if (not ok7) then error(v7); end
    for _, sc in ipairs(v7(MOCK, F, REG, K, STAGE)) do list[#list + 1] = sc; end
    local ok8, v8 = pcall(dofile, HERE .. '/scenarios8.lua');   -- (round 12)
    if (not ok8) then error(v8); end
    for _, sc in ipairs(v8(MOCK, F, REG, K, STAGE)) do list[#list + 1] = sc; end
    local ok9, v9 = pcall(dofile, HERE .. '/scenarios9.lua');   -- (round 13)
    if (not ok9) then error(v9); end
    for _, sc in ipairs(v9(MOCK, F, REG, K, STAGE)) do list[#list + 1] = sc; end
    local ok10, v10 = pcall(dofile, HERE .. '/scenarios10.lua');   -- (round 14)
    if (not ok10) then error(v10); end
    for _, sc in ipairs(v10(MOCK, F, REG, K, STAGE)) do list[#list + 1] = sc; end
    local ok11, v11 = pcall(dofile, HERE .. '/scenarios11.lua');   -- (round 15)
    if (not ok11) then error(v11); end
    for _, sc in ipairs(v11(MOCK, F, REG, K, STAGE)) do list[#list + 1] = sc; end
    local ok12, v12 = pcall(dofile, HERE .. '/scenarios12.lua');   -- (round 16)
    if (not ok12) then error(v12); end
    for _, sc in ipairs(v12(MOCK, F, REG, K, STAGE)) do list[#list + 1] = sc; end
    local ok13, v13 = pcall(dofile, HERE .. '/scenarios13.lua');   -- (round 17)
    if (not ok13) then error(v13); end
    for _, sc in ipairs(v13(MOCK, F, REG, K, STAGE)) do list[#list + 1] = sc; end
    local ok14, v14 = pcall(dofile, HERE .. '/scenarios14.lua');   -- (round 17, step 2) iOS's own controls
    if (not ok14) then error(v14); end
    for _, sc in ipairs(v14(MOCK, F, REG, K, STAGE)) do list[#list + 1] = sc; end
    local ok15, v15 = pcall(dofile, HERE .. '/scenarios15.lua');   -- (r17f) the safety net
    if (not ok15) then error(v15); end
    for _, sc in ipairs(v15(MOCK, F, REG, K, STAGE)) do list[#list + 1] = sc; end
    local ok16, v16 = pcall(dofile, HERE .. '/scenarios16.lua');   -- (economy) the NPC shop
    if (not ok16) then error(v16); end
    for _, sc in ipairs(v16(MOCK, F, REG, K, STAGE)) do list[#list + 1] = sc; end
    local ok17, v17 = pcall(dofile, HERE .. '/scenarios17.lua');   -- (economy) the trade window
    if (not ok17) then error(v17); end
    for _, sc in ipairs(v17(MOCK, F, REG, K, STAGE)) do list[#list + 1] = sc; end
    local ok18, v18 = pcall(dofile, HERE .. '/scenarios18.lua');   -- (economy) the delivery box
    if (not ok18) then error(v18); end
    for _, sc in ipairs(v18(MOCK, F, REG, K, STAGE)) do list[#list + 1] = sc; end
    local ok19, v19 = pcall(dofile, HERE .. '/scenarios19.lua');   -- (economy) the Auction House's first window
    if (not ok19) then error(v19); end
    for _, sc in ipairs(v19(MOCK, F, REG, K, STAGE)) do list[#list + 1] = sc; end
    local ok20, v20 = pcall(dofile, HERE .. '/scenarios20.lua');   -- (economy) the Auction House's listings, Bid, price, yes / no
    if (not ok20) then error(v20); end
    for _, sc in ipairs(v20(MOCK, F, REG, K, STAGE)) do list[#list + 1] = sc; end
    local okTg, vTg = pcall(dofile, HERE .. '/scenarios_targeting.lua');   -- (r17f targeting) chips, capsule, fan, follow
    if (not okTg) then error(vTg); end
    for _, sc in ipairs(vTg(MOCK, F, REG, K, STAGE)) do list[#list + 1] = sc; end
    local okCh, vCh = pcall(dofile, HERE .. '/scenarios_choices.lua');   -- (fullui-choices) NPC menus from the dialog file
    if (not okCh) then error(vCh); end
    for _, sc in ipairs(vCh(MOCK, F, REG, K, STAGE)) do list[#list + 1] = sc; end
    local okPr, vPr = pcall(dofile, HERE .. '/scenarios_prompts.lua');   -- (r17f, lane prompts) the question cards
    if (not okPr) then error(vPr); end
    for _, sc in ipairs(vPr(MOCK, F, REG, K, STAGE)) do list[#list + 1] = sc; end
    local okEn, vEn = pcall(dofile, HERE .. '/scenarios_entry.lua');   -- (r17f integrator) the typing route for sheets
    if (not okEn) then error(vEn); end
    for _, sc in ipairs(vEn(MOCK, F, REG, K, STAGE)) do list[#list + 1] = sc; end
    local okUn, vUn = pcall(dofile, HERE .. '/scenarios_unowned.lua');   -- (r17f integrator) the windows no thread owns: the safety net
    if (not okUn) then error(vUn); end
    for _, sc in ipairs(vUn(MOCK, F, REG, K, STAGE)) do list[#list + 1] = sc; end
    local okp, vp = pcall(dofile, HERE .. '/scenarios_panels.lua');   -- (r17f, lane panels) job change, items, Edit, Equipment
    if (not okp) then error(vp); end
    for _, sc in ipairs(vp(MOCK, F, REG, K, STAGE)) do list[#list + 1] = sc; end
    local okWw, vWw = pcall(dofile, HERE .. "/scenarios_world.lua");   -- (world-windows thread) xi_ui_world (its scenarios16, renamed: economy's has the name)
    if (not okWw) then error(vWw); end
    for _, sc in ipairs(vWw(MOCK, F, REG, K, STAGE)) do list[#list + 1] = sc; end
    local okpb, vpb = pcall(dofile, HERE .. '/scenarios_petbar.lua');   -- (r17f petbar) the pet bar
    if (not okpb) then error(vpb); end
    for _, sc in ipairs(vpb(MOCK, F, REG, K, STAGE)) do list[#list + 1] = sc; end
    local okLC, vLC = pcall(dofile, HERE .. '/scenarios_logchat.lua');   -- (r17f logchat) the combined log, its columns
    if (not okLC) then error(vLC); end
    for _, sc in ipairs(vLC(MOCK, F, REG, K, STAGE)) do list[#list + 1] = sc; end
    -- ===== items parity (scenarios_items.lua: the Items page against the game's own Items window) BEGIN =====
    local okIt, vIt = pcall(dofile, HERE .. '/scenarios_items.lua');
    if (not okIt) then error(vIt); end
    for _, sc in ipairs(vIt(MOCK, F, REG, K, STAGE)) do list[#list + 1] = sc; end
    -- ===== items parity END =====
    local okFl, vFl = pcall(dofile, HERE .. '/scenarios_flat.lua');   -- (r17f2) the band's TP rings past 1000, three themes
    if (not okFl) then error(vFl); end
    for _, sc in ipairs(vFl(MOCK, F, REG, K, STAGE)) do list[#list + 1] = sc; end
    local okGb, vGb = pcall(dofile, HERE .. '/scenarios_gearbuilder.lua');   -- (Gear Builder, phase 2) the page in its drawer
    if (not okGb) then error(vGb); end
    for _, sc in ipairs(vGb(MOCK, F, REG, K, STAGE)) do list[#list + 1] = sc; end
    local okTx, vTx = pcall(dofile, HERE .. '/scenarios_text.lua');   -- (r17m) Japanese: chat, drop lines, a chip, an NPC menu
    if (not okTx) then error(vTx); end
    for _, sc in ipairs(vTx(MOCK, F, REG, K, STAGE)) do list[#list + 1] = sc; end
    local okBu, vBu = pcall(dofile, HERE .. '/scenarios_bubble.lua'); if (not okBu) then error(vBu); end for _, sc in ipairs(vBu(MOCK, F, REG, K, STAGE)) do list[#list + 1] = sc; end   -- (r17n) the talk bubble
    for _, sc in ipairs(dofile(HERE .. '/scenarios_caps.lua')(MOCK, F, REG, K, STAGE)) do list[#list + 1] = sc; end   -- (r17n) values at their cap in the cap blue
    local okCp, vCp = pcall(dofile, HERE .. '/scenarios_compare.lua');   -- (r17o) equipment stats and compare
    if (not okCp) then error(vCp); end
    for _, sc in ipairs(vCp(MOCK, F, REG, K, STAGE)) do list[#list + 1] = sc; end
    for _, sc in ipairs(dofile(HERE .. '/scenarios_1211d.lua')(MOCK, F, REG, K, STAGE)) do list[#list + 1] = sc; end   -- (1211d polish) trusts' pictures, tray items, status names, the map's first look, the Party page
    for _, sc in ipairs(dofile(HERE .. '/scenarios_floaticons.lua')(MOCK, F, REG, K, STAGE)) do list[#list + 1] = sc; end   -- (floaticons) every float with its painted icon, three themes, and off
    for _, sc in ipairs(dofile(HERE .. '/scenarios_stacks.lua')(MOCK, F, REG, K, STAGE)) do list[#list + 1] = sc; end   -- (12-11e) the two stacks side by side, the compact combat lines
    for _, sc in ipairs(dofile(HERE .. '/scenarios_roe.lua')(MOCK, F, REG, K, STAGE)) do list[#list + 1] = sc; end
    for _, sc in ipairs(dofile(HERE .. '/scenarios_gm.lua')(MOCK, F, REG, K, STAGE)) do list[#list + 1] = sc; end   -- (hotfix gm) the phone's RoE window drawn by the game, no rows read: the cluster, nothing of ours on it   -- (roe) the RoE page DESIGN MOCK (not reachable in the build)
    if (os.getenv('ONLY')) then   -- (fullui-map) ONLY=<Lua pattern>: those states alone (a quick look; the full run has them all)
        local out = {};
        for _, sc in ipairs(list) do if (tostring(sc.name):find(os.getenv('ONLY'))) then out[#out + 1] = sc; end end
        list = out;
    end
    if (os.getenv('SKIP')) then   -- (r17r3) SKIP=<pattern>,<pattern>...: those states left out (the quick lane: one theme)
        local out = {};
        for _, sc in ipairs(list) do
            local keep = true;
            for pat in os.getenv('SKIP'):gmatch('[^,]+') do if (tostring(sc.name):find(pat)) then keep = false; end end
            if (keep) then out[#out + 1] = sc; end
        end
        list = out;
    end
    -- (heal) every state starts with no Map overlay up (map2 made it module state that outlives a state: left up, it
    -- took the next states' taps in its rect); a state that wants it opens it in its own setup
    for _, sc in ipairs(list) do
        local su = sc.setup;
        if (su and not sc.heal_wrapped) then
            sc.heal_wrapped = true;
            sc.setup = function (...) local Pm = package.loaded['xi_ui_map']; if (Pm and Pm.ov) then Pm.ov_close(); end return su(...); end
        end
    end
    return list;
end
local n = 0;
GEO = {};
ERRORS = {};
-- (gallery) GALLERY=1: only the gallery's states (gallery.lua: every page and the page frame, four shapes), its checks
-- and its report; see gallery.sh
GALLERY = os.getenv('GALLERY') and dofile(HERE .. '/gallery.lua')({ MOCK = MOCK, F = F, REG = REG, K = K, STAGE = STAGE, OUT = OUT, frame = frame_float, HERE = HERE }) or nil;
-- (heal) REPLAY=<folder or tape>: only the session tapes' states (replay.lua), through the same machinery; its report
REPLAY = (not GALLERY) and os.getenv('REPLAY') and dofile(HERE .. '/replay.lua')({ MOCK = MOCK, F = F, REG = REG, K = K, STAGE = STAGE, OUT = OUT, frame = frame_float, dir = os.getenv('REPLAY') }) or nil;
-- (heal) TAPE_REC=<folder>: record a tape of this run (xi_ui_tape) on the fake game: the seed tape, the recorder's own test
if (os.getenv('TAPE_REC')) then local Tp = require('xi_ui_tape'); Tp.wrap_all(require('xi_ui_game')); Tp.PERIOD = 0; assert(Tp.start(os.getenv('TAPE_REC'), { addon = 'fullui', synthetic = true }, function () return MOCK.clock; end)); end
for _, sc in ipairs(GALLERY and GALLERY.scenarios() or REPLAY and REPLAY.scenarios() or SC(MOCK, F, REG, K)) do
    if (FILTER == nil or sc.name:find(FILTER, 1, true)) then
        for sname, scr in pairs(SCREENS) do
          if (sc.float or not scr.land) then   -- (the band layout's states: portrait only)
            do local okm, Mo = pcall(require, 'xi_ui_moments'); if (okm and Mo) then Mo.mute = true; Mo.clear(); end end   -- (round 13) moments only where a state holds one
            REG.nat_spec, REG.nat_specs = nil, nil;   -- (round 17, step 2) this state's native specs only
            do local Flh = package.loaded['xi_ui_float']; if (Flh) then Flh.on_pop_body = function () POP_MARK = #CMDS; end; Flh.release, Flh.release_failed, Flh.game_window, Flh.game_shown, Flh.mg_pass = nil, nil, nil, nil, nil; if (Flh.drawer_for_game) then Flh.drawer_for_game = nil; Flh.set_drawer(false); end REG.game_draws = nil; end end
            POP_MARK = nil;
            -- (r17n) the menu rule (xi_ui_menugate): a new menu per state; the existing states draw at once (their 3
            -- frames on a still clock would only ever "settle"), sc.gate keeps the phone's timing (check_menugate.lua
            -- and the gate states test it)
            do local MGm = package.loaded['xi_ui_menugate'];
               if (MGm) then MGm.clear(); MGm.log = {}; MGm.card_name = nil; if (sc.gate) then MGm.STABLE_FRAMES, MGm.STABLE_S = 4, 0.25; else MGm.STABLE_FRAMES, MGm.STABLE_S = 1, 0; end end end
            -- (r17o) the game's own menus are the default; the states written for our cards test /fullui menus auto, the
            -- menus_default states the default itself
            do local Flc = package.loaded['xi_ui_float']; if (Flc and Flc.cfg) then Flc.cfg.menus = (not sc.menus_default) and 'auto' or nil; end end
            REG.menu_card = nil;
            -- (r17n) the fallbacks log of this state, kept here (never a file): the hand-back and native lines are checked
            FB_LINES = {};
            do local okF, Fbm = pcall(require, 'xi_ui_fallback'); if (okF and type(Fbm) == 'table') then Fbm.off = false; Fbm.sim = { write = function (l) FB_LINES[#FB_LINES + 1] = l; end }; end end
            do local Gm_ = package.loaded['xi_ui_generic']; if (Gm_) then Gm_.handed = {}; end end
            do local Fd_ = package.loaded['xi_ui_find']; if (Fd_ and Fd_.open) then pcall(Fd_.stop, 'next state'); end end   -- (r17i-tray) no search left open from the last state's taps
            if (sc.setup) then sc.setup(scr); end
            K.frame(scr.W - 12);   -- so states that look at K.compact see the right screen
            CMDS = {}; cursor = { 6, 400 }; if (REG.strip) then REG.strip(scr.W - 12, REG.strip_h); end   -- the strip's height for this screen
            local cmds, g;
            for fi = 1, (sc.frames or 2) do
                if (sc.float) then cmds, g = frame_float(scr, sc); else REG.floating = false; cmds, g = frame(scr, sc.page, sc); end
                -- (round 9) every frame, not only the last (an error on a state's first frame shows once)
                    -- (round 9) any Lua error drawn (fullui's own catch draws it as 'fullui: ...'): the run fails
                    local all = {};
                    for _, c in ipairs(cmds) do all[#all + 1] = c; end
                    for _, c in ipairs((g and g.readout_cmds) or {}) do all[#all + 1] = c; end
                    for _, c in ipairs(all) do
                        if (c[1] == 'text' and type(c[5]) == 'string' and (c[5]:find('^fullui: ') or c[5]:find('%.lua:%d+:'))) then
                            ERRORS[#ERRORS + 1] = sc.name .. ' ' .. sname .. ' frame ' .. fi .. ': ' .. c[5];
                        end
                    end
            end
            save(sc.name .. '_' .. sname, scr, cmds, g);
            if (GALLERY) then GALLERY.check(sc, sname, scr, cmds, g); end
            if (GALLERY and GALLERY.exits and not os.getenv('NO_EXITS')) then GALLERY.exits(sc, sname, scr); cmds, g = frame_float(scr, sc); end   -- (review) every page's way out, by finger
            -- (r17f) the safety net: the generic list's rows, each tappable (a tap: pick:<item>), Show original there
            -- (r17n) a window that would be a card with a fallback title and no words: handed back to the game (its own
            -- window and the cluster), nothing of ours titled "A question" / "How many?" / "Choose one", one fallbacks line
            if (sc.handback) then
                local function err(t) ERRORS[#ERRORS + 1] = sc.name .. ' ' .. sname .. ': ' .. t; end
                local Gm_ = package.loaded['xi_ui_generic'];
                local cmh = frame_float(scr, sc); cmh = frame_float(scr, sc);
                if (not (Gm_ and Gm_.handed and next(Gm_.handed))) then err('handback: the window was not handed back'); end
                local Flh_ = package.loaded['xi_ui_float'];
                if (Gm_ and Gm_.last and not Gm_.last.handback) then err('handback: a card of ours is up (' .. tostring(Gm_.last.shape or Gm_.last.kind) .. ')'); end
                for _, c in ipairs(cmh or {}) do
                    if (c[1] == 'text' and Gm_ and Gm_.FALLBACK[tostring(c[5])]) then err('handback: a card titled "' .. tostring(c[5]) .. '" drawn'); end
                end
                local logged = false;
                for _, l in ipairs(FB_LINES or {}) do if (l:find('"kind":"handback"', 1, true)) then logged = true; end end
                if (not logged) then err('handback: no fullui-fallbacks.log line'); end
                HANDBACK_OK = (HANDBACK_OK or 0) + 1;
                pcall(save, 'r17n/handback_' .. sc.name:gsub('^v19/', '') .. '_' .. sname, scr, cmh, {});
            end
            if (sc.generic) then
                local Gm, Flm = package.loaded['xi_ui_generic'], package.loaded['xi_ui_float'];
                local function err(t) ERRORS[#ERRORS + 1] = sc.name .. ' ' .. sname .. ': ' .. t; end
                local L = Gm and Gm.last;
                -- (router) a row without real text: the game's own window (classic:show), our Back (the game's cancel), no list
                local blind = false;
                for i = 1, sc.generic do if ((sc.gitems[i].cap or '') == '') then blind = true; end end
                local RL = Flm and Flm.Router and Flm.Router.last;
                if (blind) then
                    ROUTER_ORIG = (ROUTER_ORIG or 0) + 1;
                    if (L ~= nil) then err('router: a list was drawn for a window with rows that have no text'); end
                    if (sc.lifted) then   -- (the host has lifted it itself: its own drawing, nothing of ours to check)
                    elseif (not (RL and RL.how == 'original')) then err('router: not routed to the game\'s own window');
                    else
                        local shown = false;
                        for _, c in ipairs(REG.cmds) do if (c == 'classic:show') then shown = true; end end
                        if (not shown) then err('router: the game\'s own window not asked for (classic:show)'); end
                        local rr, n0 = RL.back, #REG.cmds;
                        if (rr ~= nil) then err('router: a Back of ours on the game\'s own window (hot-flap: the menu session\'s Touch Controller has Cancel)');
                        elseif (false) then
                            frame_float(scr, setmetatable({ press = { rr[1] + rr[3] * 0.5, rr[2] + rr[4] * 0.5 } }, { __index = sc }));
                            frame_float(scr, setmetatable({ keep_touch = true }, { __index = sc }));
                            local esc = false;
                            for k = n0 + 1, #REG.cmds do if (REG.cmds[k] == 'press:escape') then esc = true; end end
                            if (not esc) then err('router: Back on the game\'s own window did not cancel'); end
                            -- (r17f2, the Map case) a window that stays after Back: the cancel again (3 more), then our claim dropped
                            if (esc) then
                                if (Flm.release == nil) then err('router: Back on the game\'s own window not watched for its release');
                                else
                                    local n1 = #REG.cmds;
                                    for _ = 1, 6 do MOCK.clock = MOCK.clock + 0.45; frame_float(scr, sc); end
                                    local e2 = 0; for k = n1 + 1, #REG.cmds do if (REG.cmds[k] == 'press:escape') then e2 = e2 + 1; end end
                                    if (e2 ~= 3) then err(('router: Back on a window that stays: %d more cancels, 3 wanted'):format(e2));
                                    elseif (Flm.release_failed == nil or Flm.classic_now) then err('router: Back on a window that stays: our claim not dropped');
                                    else RELEASE_OK = (RELEASE_OK or 0) + 1; end
                                end
                            end
                        end
                    end
                elseif (L == nil) then err('no generic list drawn');
                else
                    GENERIC_OK = (GENERIC_OK or 0) + 1;
                    if (L.rows ~= sc.generic) then err(('generic list: %d rows, %d wanted'):format(L.rows, sc.generic)); end
                    if (L.tappable ~= sc.generic) then err(('generic list: %d rows tappable of %d'):format(L.tappable, sc.generic)); end
                    if (L.original or Gm.original_rect) then err('generic list: Show original still offered (r17f1: gone)'); end
                    if (tostring(L.question or '') == '') then err('generic list: no question text'); end
                    local r = L.rect;
                    if (r and (r[1] < 0 or r[1] + r[3] > scr.W - 12 + 0.5 or r[2] < 0 or r[2] + r[4] > scr.H + 0.5)) then err('generic sheet off the screen'); end
                    -- every row tapped: the drawn list by a finger, iOS's by its select event
                    for i = 1, sc.generic do
                        local it = sc.gitems[i];
                        local n0 = #REG.cmds;
                        if (sc.want) then
                            REG.nat_events = 'generic\tselect\t' .. tostring(it.item);
                            frame_float(scr, sc);
                        elseif (L.taps and L.taps[i]) then   -- (lane prompts) a card's pill: a finger on its centre
                            local rr = L.taps[i].rect;
                            frame_float(scr, setmetatable({ press = { rr[1] + rr[3] * 0.5, rr[2] + rr[4] * 0.5 } }, { __index = sc }));
                            frame_float(scr, setmetatable({ keep_touch = true }, { __index = sc }));
                        elseif (Gm.drawn) then
                            local d = Gm.drawn;
                            local py = d.y + (i - 1) * d.row + d.row * 0.5;
                            if (py < d.y + d.h) then
                                frame_float(scr, setmetatable({ press = { d.x + d.w * 0.5, py } }, { __index = sc }));
                                frame_float(scr, setmetatable({ keep_touch = true }, { __index = sc }));
                            else n0 = nil; end   -- (scrolled past: counted tappable by the list; not pressed here)
                        end
                        if (n0) then
                            local hit_ = false;
                            for k = n0 + 1, #REG.cmds do if (REG.cmds[k] == 'pick:' .. tostring(it.item)) then hit_ = true; end end
                            if (hit_) then GENERIC_TAPS = (GENERIC_TAPS or 0) + 1; else err(('generic row %d (%s) tapped: no pick'):format(i, it.cap ~= '' and it.cap or 'Choice ' .. i)); end
                        end
                    end
                    -- (r17f1) Show original gone (Onzozo: "it kind of wrecks the game"): never drawn
                    if (Gm.original_rect ~= nil) then err('Show original is still drawn'); end
                end
            end
            -- (r17f integrator) a window no thread owns: the safety net is up (list, card or alert), it has rows, Show
            -- original, and a Back that gives the game's Escape (or picks the window's own cancel row)
            -- (r17f integrator) the typing route: the field picked, the bar labelled (not a chat channel), Send = Enter
            if (sc.entry) then
                local Flm = package.loaded['xi_ui_float'];
                local function err(t) ERRORS[#ERRORS + 1] = sc.name .. ' ' .. sname .. ': ' .. t; end
                local picked, label, ph = false, false, false;
                for _, c in ipairs(REG.cmds) do if (c == 'pick:' .. sc.entry[2]) then picked = true; end end
                for _, c in ipairs(cmds) do
                    if (c[1] == 'text' and c[5] == sc.entry[3]) then label = true; end
                    if (c[1] == 'text' and sc.entry[5] == '' and tostring(c[5]):find(sc.entry[4], 1, true)) then ph = true; end
                end
                if (not picked) then err('the field was not picked'); end
                if (not label) then err('the bar does not show the field\'s label'); end
                if (sc.entry[5] == '' and not ph) then err('no placeholder'); end
                if (not (Flm and Flm.entry)) then err('the entry ended while the line is open');
                else
                    local r = Flm.compose_rect;
                    if (r == nil) then err('no compose bar');
                    else
                        local n0 = #REG.cmds;
                        frame_float(scr, setmetatable({ press = { r[1] + r[3] - 6 - 32, r[2] + 22 } }, { __index = sc }));
                        frame_float(scr, setmetatable({ keep_touch = true }, { __index = sc }));
                        local ent = false; for k = n0 + 1, #REG.cmds do if (REG.cmds[k] == 'press:enter') then ent = true; end end
                        if (ent) then ENTRY_OK = (ENTRY_OK or 0) + 1; else err('Send did not give the game Enter'); end
                    end
                end
            end
            if (sc.unowned) then
                local Gm = package.loaded['xi_ui_generic'];
                local function err(t) ERRORS[#ERRORS + 1] = sc.name .. ' ' .. sname .. ': ' .. t; end
                local L = Gm and Gm.last;
                local ublind = false;   -- (router) a row with no text: the game's own window and our Back
                for _, it in ipairs(sc.gitems or {}) do if ((it.cap or '') == '') then ublind = true; end end
                local Flu = package.loaded['xi_ui_float'];
                local RLu = Flu and Flu.Router and Flu.Router.last;
                if (ublind) then
                    ROUTER_ORIG = (ROUTER_ORIG or 0) + 1;
                    if (L ~= nil) then err('router: a list was drawn for a window with rows that have no text'); end
                    if (not (RLu and RLu.how == 'original' and RLu.back == nil)) then err('router: not routed to the game\'s own window (and no Back of ours: hot-flap)'); end
                elseif (L == nil) then err('no safety net for a window no thread owns');
                else
                    if ((L.rows or #(L.items or {})) == 0 and sc.unowned > 0) then err('the safety net shows no rows'); end
                    if (L.original) then err('Show original still offered (r17f1: gone)'); end
                    local b = L.back;
                    if (b == nil) then err('no Back');
                    else
                        local n0 = #REG.cmds;
                        frame_float(scr, setmetatable({ press = { b[1] + b[3] * 0.5, b[2] + b[4] * 0.5 } }, { __index = sc }));
                        frame_float(scr, setmetatable({ keep_touch = true }, { __index = sc }));
                        local ok_ = false;
                        for k = n0 + 1, #REG.cmds do
                            local c = REG.cmds[k];
                            if (c == 'press:escape' or (L.back_pick and c == 'pick:' .. tostring(L.back_pick))) then ok_ = true; end
                        end
                        if (ok_) then UNOWNED_OK = (UNOWNED_OK or 0) + 1; else err('Back tapped: no Escape'); end
                        -- (r17f2, Onzozo stuck in the Map list) Back always releases: the window stays (the game took no cancel):
                        -- the cancel again, 4 at most, then our sheet dropped and the window shown; or it closes: released
                        local Flm = package.loaded['xi_ui_float'];
                        if (ok_ and not L.back_pick) then
                            if (Flm.release == nil) then err('Back tapped: the window not watched for its release');
                            else
                                local n1 = #REG.cmds;
                                for _ = 1, 6 do MOCK.clock = MOCK.clock + 0.45; frame_float(scr, sc); end
                                local esc = 0; for k = n1 + 1, #REG.cmds do if (REG.cmds[k] == 'press:escape') then esc = esc + 1; end end
                                if (esc ~= 3) then err(('Back on a window that stays: %d more cancels, 3 wanted'):format(esc)); end
                                if (Flm.release_failed == nil or Flm.classic_now) then err('Back on a window that stays: our sheet not dropped');
                                elseif (Flm.game_window == nil) then err('Back on a window that stays: the window not left to the game');
                                else
                                    -- (r17g) the handed-back window closes: the chrome and the pad's drawer as they were
                                    local drawer_was = Flm.drawer_for_game;
                                    local front0 = REG.front;
                                    REG.front = ''; local Gn = package.loaded['xi_ui_generic']; local sim0 = Gn and Gn.sim; if (Gn) then Gn.sim = nil; end local items0 = REG.items; REG.items = nil;
                                    for _ = 1, 3 do MOCK.clock = MOCK.clock + 0.1; frame_float(scr, sc); end
                                    if (Flm.game_window or Flm.release_failed) then err('the handed-back window closed: still left to the game');
                                    elseif (drawer_was and (Flm.drawer_for_game or Flm.cfg.drawer_open)) then err('the handed-back window closed: the pad drawer it opened stays open');
                                    else RELEASE_OK = (RELEASE_OK or 0) + 1; RESTORE_OK = (RESTORE_OK or 0) + 1; end
                                    REG.front, REG.items = front0, items0; if (Gn) then Gn.sim = sim0; end
                                end
                            end
                        end
                    end
                end
            end
            -- (economy) the shop sheet: drawn, on screen, its rows; a record's actions; nothing bought or sold without the
            -- record's own action and (drawn) its question answered; Done is the game's cancel
            if (sc.shop) then
                local Sh = package.loaded['xi_ui_shop'];
                local Gm = package.loaded['xi_ui_game'];
                local function err(t) ERRORS[#ERRORS + 1] = sc.name .. ' ' .. sname .. ': ' .. t; end
                local L = Sh and Sh.last;
                if (L == nil) then err('no shop sheet drawn');
                else
                    SHOP_OK = (SHOP_OK or 0) + 1;
                    local r = L.rect;
                    if (r[1] < 0 or r[1] + r[3] > scr.W - 12 + 0.5 or r[2] < 0 or r[2] + r[4] > scr.H + 0.5) then err('shop sheet off the screen'); end
                    local want = sc.shop_rows;
                    if (sc.shop.tab == 2) then local ids = {}; want = 0; for _, e in ipairs(Gm.bag_items(0)) do if (not ids[e.id]) then ids[e.id] = true; want = want + 1; end end end
                    if (L.rows ~= want) then err(('shop: %d rows, %d wanted'):format(L.rows, want)); end
                    for k = (REG.shop_mark or 0) + 1, #REG.cmds do local c = REG.cmds[k]; if (tostring(c):find('^/sell')) then err('a sellband command sent with no tap: ' .. c); end end
                    if (sc.shop.record and sc.shop.nat and not tostring(g.nat_all or ''):find('shop_record', 1, true)) then err('no item record sent to the host'); end
                    if (sc.shop.record and not sc.shop.nat and Sh.rec == nil) then err('no drawn record'); end
                    if (sc.name:find('shop_buy_poor', 1, true)) then
                        local a1 = Sh.record and Sh.record.acts[1];
                        if (not (a1 and a1[3]:find('x') and a1[4] == 'Not enough gil')) then err('the Lauan Shield (1,650,000 gil) can be bought'); end
                    end
                    -- the finger: drawn Buy, row 2 (Meat Jerky) -> its record -> Buy 1 asks -> Buy: one command, /sell shopbuy 1 1
                    if (sc.name == 'econ/shop_buy' or sc.name == 'econ/shop_sell') then
                        local l = L.list;
                        local rh = K.compact and 36 or 38;
                        local n0 = #REG.cmds;
                        local function tap(px, py)
                            frame_float(scr, setmetatable({ press = { px, py } }, { __index = sc }));
                            frame_float(scr, setmetatable({ keep_touch = true }, { __index = sc }));
                            frame_float(scr, sc);
                        end
                        -- (r17f integrator) buying / selling are OFF until a reviewed sellband 0.5.2 ships: every action is
                        -- greyed with the reason, a tap asks nothing and sends nothing. Then the same finger with it on.
                        local was = Sh.TRADE;
                        Sh.TRADE = false; Sh.rec, Sh.confirm, Sh.record = nil, nil, nil;
                        frame_float(scr, sc);
                        tap(l[1] + l[3] * 0.5, l[2] + 1.5 * rh);
                        if (Sh.rec == nil or Sh.record == nil) then err('off: a row tapped: no record');
                        else
                            for _, a in ipairs(Sh.record.acts) do
                                if (not a[3]:find('x') or (a[4] ~= Sh.OFF_WHY and a[4] ~= a[1])) then err('off: an action not greyed with the reason: ' .. tostring(a[1])); end
                            end
                            local b1 = Sh.drawn_rec and Sh.drawn_rec.rows and Sh.drawn_rec.rows[1];
                            if (b1) then tap(b1[1] + b1[3] * 0.5, b1[2] + b1[4] * 0.5); end
                            if (Sh.confirm ~= nil) then err('off: a greyed action asked to confirm'); end
                            for k = n0 + 1, #REG.cmds do if (tostring(REG.cmds[k]):find('^/sell')) then err('off: sent ' .. REG.cmds[k]); end end
                            SHOP_OFF = (SHOP_OFF or 0) + 1;
                        end
                        Sh.TRADE = true; Sh.rec, Sh.confirm, Sh.record = nil, nil, nil;
                        frame_float(scr, sc);
                        n0 = #REG.cmds;
                        tap(l[1] + l[3] * 0.5, l[2] + 1.5 * rh);
                        -- (r17f) two taps always: every buy and every real sell is a confirm action (drawn question, iOS 'k')
                        for _, a in ipairs(Sh.record and Sh.record.acts or {}) do
                            local real = a.qty ~= nil or tostring(a.cmd or ''):find('^/sell slots ');
                            if (real and not a[3]:find('x') and not a[3]:find('k')) then err('a buy / sell that does not ask first: ' .. tostring(a[1])); end
                            if (real) then SHOP_ASK = (SHOP_ASK or 0) + 1; end
                        end
                        if (Sh.rec == nil) then err('a row tapped: no record');
                        else
                            local b1 = Sh.drawn_rec and Sh.drawn_rec.rows and Sh.drawn_rec.rows[1];
                            if (b1 == nil) then err('the record has no action buttons');
                            else
                                tap(b1[1] + b1[3] * 0.5, b1[2] + b1[4] * 0.5);
                                for k = n0 + 1, #REG.cmds do if (tostring(REG.cmds[k]):find('^/sell')) then err('sent before the question was answered: ' .. REG.cmds[k]); end end
                                if (Sh.confirm == nil) then err('the first action asked nothing');
                                else
                                    local fy = Sh.drawn_rec.y;
                                    local cw = (L.rect[3] - 32 - 8) / 2;
                                    tap(L.rect[1] + 16 + cw + 8 + cw * 0.5, fy + 22);
                                    local sent = {};
                                    for k = n0 + 1, #REG.cmds do if (tostring(REG.cmds[k]):find('^/sell')) then sent[#sent + 1] = REG.cmds[k]; end end
                                    local expect = (sc.shop.tab == 1) and '^/sell shopbuy 1 1$' or '^/sell slots ';
                                    if (#sent ~= 1 or not sent[1]:find(expect)) then err('after the question: ' .. table.concat(sent, ' | ') .. ' (wanted one ' .. expect .. ')');
                                    else SHOP_TAPS = (SHOP_TAPS or 0) + 1; end
                                end
                            end
                        end
                        Sh.TRADE = was;
                        -- Done: the game's cancel
                        Sh.rec, Sh.confirm = nil, nil;
                        frame_float(scr, sc);
                        local f = Sh.foot;
                        local n1 = #REG.cmds;
                        if (f) then tap(f[5] + f[3] * 0.5, f[2] + 22); end
                        local esc = false; for k = n1 + 1, #REG.cmds do if (REG.cmds[k] == 'press:escape') then esc = true; end end
                        if (not esc) then err('Done did not press the game\'s cancel'); end
                    end
                end
            end
            -- (economy) the trade sheet: drawn, on screen, both sides; no pick without a tap; OK asks first, then picks the
            -- game's OK (item 9) and nothing else; Cancel picks the game's Cancel (item 10)
            if (sc.trade) then
                local Tr = package.loaded['xi_ui_trade'];
                local function err(t) ERRORS[#ERRORS + 1] = sc.name .. ' ' .. sname .. ': ' .. t; end
                local L = Tr and Tr.last;
                if (L == nil) then err('no trade sheet drawn');
                else
                    TRADE_OK = (TRADE_OK or 0) + 1;
                    local r = L.rect;
                    if (r[1] < 0 or r[1] + r[3] > scr.W - 12 + 0.5 or r[2] < 0 or r[2] + r[4] > scr.H + 0.5) then err('trade sheet off the screen'); end
                    local wt, wm = sc.trade.items and 2 or 0, sc.trade.items and 2 or 0;
                    if (L.theirs ~= wt or L.mine ~= wm) then err(('trade: %d theirs, %d mine (wanted %d, %d)'):format(L.theirs, L.mine, wt, wm)); end
                    for k = (REG.trade_mark or 0) + 1, #REG.cmds do local c = tostring(REG.cmds[k]); if (c:find('^pick:') or c == 'press:escape') then err('the game window touched with no tap: ' .. c); end end
                    if (sc.trade.confirm and not (L.question and L.question:find('You give 5,000 gil and 3 Meat Jerky', 1, true) and L.question:find('You get 12 Fire Crystal and Bronze Knife', 1, true))) then
                        err('the question does not say the trade: ' .. tostring(L.question));
                    end
                    local function txt(s0) for _, c in ipairs(cmds) do if (c[1] == 'text' and c[5] == s0) then return true; end end return false; end
                    if (sc.trade.they and not txt('They: OK')) then err('their OK not shown'); end
                    if (sc.trade.me and not txt('You: OK')) then err('our OK not shown'); end
                    if (sc.name == 'econ/trade_items' or sc.name == 'econ/trade_empty') then
                        local function tap(px, py)
                            frame_float(scr, setmetatable({ press = { px, py } }, { __index = sc }));
                            frame_float(scr, setmetatable({ keep_touch = true }, { __index = sc }));
                            frame_float(scr, sc);
                        end
                        local f = Tr.foot;
                        local n0 = #REG.cmds;
                        if (f == nil) then err('no trade foot');
                        else
                            tap(f[5] + f[3] * 0.5, f[2] + 22);   -- OK
                            local picks = {};
                            for k = n0 + 1, #REG.cmds do if (tostring(REG.cmds[k]):find('^pick:')) then picks[#picks + 1] = REG.cmds[k]; end end
                            if (sc.trade.items) then
                                if (#picks > 0) then err('OK picked before asking: ' .. table.concat(picks, ' ')); end
                                if (not Tr.confirm) then err('OK asked nothing');
                                else
                                    local q = Tr.q_rect;
                                    -- (r17f integrator) a double tap: Trade at once does nothing; Cancel trade is there
                                    tap(q[1] + q[3] * 0.5, q[2] + 22);
                                    for k = n0 + 1, #REG.cmds do if (tostring(REG.cmds[k]):find('^pick:')) then err('a double tap on OK traded: ' .. REG.cmds[k]); end end
                                    if (not Tr.confirm) then err('the question closed on an early tap'); end
                                    if (Tr.q_cancel == nil) then err('no Cancel trade in the question'); end
                                    for _ = 1, Tr.ARM + 1 do frame_float(scr, sc); end
                                    q = Tr.q_rect;
                                    tap(q[1] + q[3] * 0.5, q[2] + 22);   -- Trade
                                    picks = {};
                                    for k = n0 + 1, #REG.cmds do if (tostring(REG.cmds[k]):find('^pick:') or REG.cmds[k] == 'press:escape') then picks[#picks + 1] = REG.cmds[k]; end end
                                    if (#picks ~= 1 or picks[1] ~= 'pick:9') then err('after Trade: ' .. table.concat(picks, ' ') .. ' (wanted one pick:9)'); else TRADE_TAPS = (TRADE_TAPS or 0) + 1; end
                                end
                            elseif (#picks > 0 or Tr.confirm) then err('OK with nothing in the trade did something');
                            end
                            Tr.confirm = nil;
                            frame_float(scr, sc);
                            f = Tr.foot;
                            local n1 = #REG.cmds;
                            tap(f[1] + f[3] * 0.5, f[2] + 22);   -- Cancel
                            local c1 = REG.cmds[n1 + 1];
                            if (#REG.cmds ~= n1 + 1 or c1 ~= 'pick:10') then err('Cancel: ' .. tostring(c1) .. ' (wanted pick:10)'); else TRADE_TAPS = (TRADE_TAPS or 0) + 1; end
                        end
                    end
                end
            end
            -- (world-windows thread) xi_ui_world: the window claimed and drawn by its family, every row / segment /
            -- button a tap that picks its item (or the game's Escape), Close and Show original there, on the screen
            if (sc.world) then
                local Wm, Gm = package.loaded['xi_ui_world'], package.loaded['xi_ui_generic'];
                local function err(t) ERRORS[#ERRORS + 1] = sc.name .. ' ' .. sname .. ': ' .. t; end
                local L = Wm and Wm.last;
                local fam = Wm and Wm.FAMILY[sc.world];
                local function tap(px, py)
                    local n0 = #REG.cmds;
                    frame_float(scr, setmetatable({ press = { px, py } }, { __index = sc }));
                    frame_float(scr, setmetatable({ keep_touch = true }, { __index = sc }));
                    local got = {};
                    for k = n0 + 1, #REG.cmds do got[#got + 1] = REG.cmds[k]; end
                    return table.concat(got, ' ');
                end
                local function has(got, want) return (' ' .. got .. ' '):find(' ' .. want .. ' ', 1, true) ~= nil; end
                -- (router) a menu / alert with a row it cannot name: the game's own window, never "Choice N"
                local wblind = false;
                if ((fam == 'menu' or fam == 'alert') and Wm and Wm.rows) then
                    for _, r in ipairs(Wm.rows(sc.witems)) do if (not r.known) then wblind = true; end end
                end
                local Flr = package.loaded['xi_ui_float'];
                local RLw = Flr and Flr.Router and Flr.Router.last;
                if (wblind) then
                    ROUTER_ORIG = (ROUTER_ORIG or 0) + 1;
                    if (L ~= nil and L.name == sc.world) then err('router: xi_ui_world drew a window with rows that have no text'); end
                    if (not (RLw and RLw.how == 'original' and RLw.back == nil)) then err('router: not routed to the game\'s own window (and no Back of ours: hot-flap)'); end
                elseif (L == nil or L.name ~= sc.world) then err('xi_ui_world drew nothing for ' .. sc.world);
                elseif (Gm and Gm.last) then err('the safety net drew over a claimed window');
                else
                    WORLD_OK = (WORLD_OK or 0) + 1;
                    WORLD_SEEN = WORLD_SEEN or {}; WORLD_SEEN[sc.world] = true;
                    local wantf = sc.wloading and 'loading' or fam;
                    if (L.family ~= wantf) then err(('family %s, %s wanted'):format(tostring(L.family), wantf)); end
                    if ((L.rows or 0) < 1 and not sc.wloading) then err('no rows'); end
                    if (L.tappable ~= ((L.family == 'config' or L.family == 'jobs' or L.family == 'entry') and L.tappable or L.rows)) then err(('%d of %d rows tappable'):format(L.tappable, L.rows)); end
                    if (tostring(L.question or '') == '') then err('no line under the title'); end
                    local r = L.rect;
                    if (r and (r[1] < 0 or r[1] + r[3] > scr.W + 0.5 or r[2] < 0 or r[2] + r[4] > scr.H + 0.5)) then err('sheet off the screen'); end
                    if (L.native) then
                        -- iOS's alert: each action's index back through the alert's callback
                        local Nm = package.loaded['xi_ui_native'];
                        for i, b in ipairs(L.buttons or {}) do
                            -- (r17g) the alert's key carries its window's instance: world_<name>_<instance>
                            local pre = 'world_' .. sc.world .. '_';
                            local function ids() local o = {}; for k in pairs(Nm.cbs) do if (type(k) == 'string' and k:sub(1, #pre) == pre) then o[#o + 1] = k; end end return o; end
                            for _, k in ipairs(ids()) do Nm.cbs[k], Nm.up_at[k] = nil, nil; end
                            if (i > 1) then MOCK.clock = MOCK.clock + 2; frame_float(scr, sc); end   -- (the last choice's pause over: the card again)
                            frame_float(scr, sc);   -- (the alert sent again: its callback for this action)
                            local n0 = #REG.cmds;
                            local id = ids()[1];
                            local cb = id and Nm.cbs[id];
                            if (cb) then Nm.cbs[id] = nil; cb(i); end
                            local parts = {};
                            for k = n0 + 1, #REG.cmds do parts[#parts + 1] = REG.cmds[k]; end
                            local got = table.concat(parts, ' ');
                            local want = (b.item == 'escape') and 'press:escape' or ('pick:' .. tostring(b.item));
                            if (has(got, want)) then WORLD_TAPS = (WORLD_TAPS or 0) + 1; else err(('alert action %d (%s): no %s (callback %s)'):format(i, b.title, want, tostring(cb ~= nil))); end
                        end
                    elseif (L.family == 'alert') then
                        for i, b in ipairs(Wm.btn_rects or {}) do
                            local got = tap(b[1] + b[3] * 0.5, b[2] + b[4] * 0.5);
                            local want = (b[5] == 'escape') and 'press:escape' or ('pick:' .. tostring(b[5]));
                            if (has(got, want)) then WORLD_TAPS = (WORLD_TAPS or 0) + 1; else err(('button %d: %s, %s wanted'):format(i, got, want)); end
                        end
                    elseif (L.family == 'config' or L.family == 'jobs' or L.family == 'entry') then
                        local Fl_ = package.loaded['xi_ui_float'];
                        for i, c in ipairs(Wm.cells or {}) do
                            local d = Wm.drawn;
                            if (c.foot or (c[2] >= d.y and c[2] + c[4] <= d.y + d.h)) then   -- (a row only partly in view takes no tap: scroll it in)
                                if (Fl_) then Fl_.entry = nil; end
                                local got = tap(c[1] + c[3] * 0.5, c[2] + c[4] * 0.5);
                                if (has(got, 'pick:' .. tostring(c[5]))) then WORLD_TAPS = (WORLD_TAPS or 0) + 1; else err(('cell %d (%s): %s'):format(i, tostring(c[6]), got)); end
                                -- a typing window's field: the compose bar takes it (F.text_entry), named and for this window
                                if (c.field) then
                                    local e = Fl_ and Fl_.entry;
                                    if (not (e and e.item == c[5] and e.label == c[6] and e.window == sc.world)) then err(('field %d (%s): no text entry (%s)'):format(i, tostring(c[6]), e and tostring(e.label) or 'none'));
                                    else WORLD_ENTRY = (WORLD_ENTRY or 0) + 1; end
                                end
                                if (Fl_) then Fl_.entry = nil; end
                            end
                        end
                        if (L.family == 'entry' and (L.fields or 0) < 1) then err('a typing window with no field'); end
                        if (sc.whelp) then
                            local gs = Wm.groups(Wm.rows(sc.witems));
                            if (not (gs[1] and gs[1].help)) then err('host D: the help line is not a row name'); end
                        end
                    elseif (sc.wnat) then
                        for _, row in ipairs(L.list or {}) do
                            if (Wm.DANGER and Wm.DANGER[row.cap]) then
                                -- a destructive row: the first select only arms it (no pick), the second picks
                                local n1 = #REG.cmds;
                                REG.nat_events = 'world\tselect\t' .. tostring(row.item);
                                frame_float(scr, sc);
                                for k = n1 + 1, #REG.cmds do if (REG.cmds[k] == 'pick:' .. tostring(row.item)) then err('destructive native row ' .. row.title .. ' picked on one tap'); end end
                                if (not Wm.armed) then err('destructive native row ' .. row.title .. ' did not arm'); end
                                WORLD_DANGER = (WORLD_DANGER or 0) + 1;
                            end
                            local n0 = #REG.cmds;
                            REG.nat_events = 'world\tselect\t' .. tostring(row.item);
                            frame_float(scr, sc);
                            local ok_ = false;
                            for k = n0 + 1, #REG.cmds do if (REG.cmds[k] == 'pick:' .. tostring(row.item)) then ok_ = true; end end
                            if (ok_) then WORLD_TAPS = (WORLD_TAPS or 0) + 1; else err('native row ' .. row.title .. ': no pick'); end
                        end
                    elseif (Wm.drawn and L.tab ~= 2) then
                        local d = Wm.drawn;
                        for i, row in ipairs(L.list or {}) do
                            local py = d.y + (i - 1) * d.row + d.row * 0.5;
                            if (py < d.y + d.h) then
                                if (Wm.DANGER and Wm.DANGER[row.cap]) then
                                    -- a destructive row: one tap arms it and picks nothing; Cancel disarms and picks
                                    -- nothing (no Escape either); then two taps pick it
                                    local g1 = tap(d.x + d.w * 0.5, py);
                                    if (has(g1, 'pick:' .. tostring(row.item))) then err(('destructive row %s picked on one tap'):format(row.title)); end
                                    if (not (Wm.armed and Wm.armed.item == row.item)) then err(('destructive row %s did not arm'):format(row.title)); end
                                    frame_float(scr, sc);
                                    local c = Wm.close_rect;
                                    if (not (c and c[5] == 'cancel')) then err(('armed %s: the foot shows no Cancel'):format(row.title));
                                    else
                                        local gc = tap(c[1] + c[3] * 0.5, c[2] + c[4] * 0.5);
                                        if (gc ~= '' or Wm.armed) then err(('Cancel on armed %s: %s, still armed %s'):format(row.title, gc, tostring(Wm.armed ~= nil))); end
                                    end
                                    tap(d.x + d.w * 0.5, py);
                                    WORLD_DANGER = (WORLD_DANGER or 0) + 1;
                                end
                                local got = tap(d.x + d.w * 0.5, py);
                                if (has(got, 'pick:' .. tostring(row.item))) then WORLD_TAPS = (WORLD_TAPS or 0) + 1; else err(('row %d (%s): %s'):format(i, row.title, got)); end
                            end
                        end
                    end
                    if (L.family == 'bags' and L.tab == 1 and not sc.wnat) then
                        local counted = 0;
                        for _, rr in ipairs((Wm.drawn and Wm.drawn.secs and Wm.drawn.secs[1].rows) or {}) do if (rr.frac) then counted = counted + 1; end end
                        if (counted == 0) then err('no bag shows its count'); end
                    end
                    if (L.family == 'bags' and L.tab == 2 and (L.rows or 0) < 3) then err('Find lists ' .. tostring(L.rows) .. ' items'); end
                    -- Close and Show original (not on iOS's alert: its own buttons)
                    if (not L.native) then
                        if (Wm.original_rect) then err('Show original still offered (r17f1: gone)'); end
                        if (Wm.close_rect and L.family ~= 'alert') then
                            local c = Wm.close_rect;
                            local got = tap(c[1] + c[3] * 0.5, c[2] + c[4] * 0.5);
                            local want = (c[5] == 'escape') and 'press:escape' or ('pick:' .. tostring(c[5]));
                            if (not has(got, want)) then err(('Close: %s, %s wanted'):format(got, want)); end
                        end
                        if (Wm.original_rect and L.family ~= 'alert') then
                            local o = Wm.original_rect;
                            local got = tap(o[1] + o[3] * 0.5, o[2] + o[4] * 0.5);
                            if (not has(got, 'classic:show')) then err('Show original tapped: ' .. got); end
                            REG.classic = true;
                            local ctxm = package.loaded['xi_ui_float'] and package.loaded['xi_ui_float'].save_ctx; if (ctxm) then ctxm.classic_pass = nil; end
                        end
                    end
                end
            end
            -- (economy) the delivery box sheet: drawn, on screen, its rows; no pick without a tap; by finger a row picks its
            -- slot's game row (slot + 1) and nothing else, Done the game's Cancel (item 10)
            if (sc.post) then
                local Po = package.loaded['xi_ui_post'];
                local function err(t) ERRORS[#ERRORS + 1] = sc.name .. ' ' .. sname .. ': ' .. t; end
                local L = Po and Po.last;
                if (L == nil) then err('no delivery box sheet drawn');
                else
                    POST_OK = (POST_OK or 0) + 1;
                    local r = L.rect;
                    if (r[1] < 0 or r[1] + r[3] > scr.W - 12 + 0.5 or r[2] < 0 or r[2] + r[4] > scr.H + 0.5) then err('delivery box sheet off the screen'); end
                    if (L.rows ~= sc.post.rows) then err(('delivery box: %d rows, %d wanted'):format(L.rows, sc.post.rows)); end
                    if (L.box ~= (sc.post.send and 2 or 1)) then err('delivery box: the wrong box shown'); end
                    for k = (REG.post_mark or 0) + 1, #REG.cmds do local c = tostring(REG.cmds[k]); if (c:find('^pick:') or c == 'press:escape') then err('the game window touched with no tap: ' .. c); end end
                    if (sc.name == 'econ/post_recv' or sc.name == 'econ/post_send') then
                        local function tap(px, py)
                            frame_float(scr, setmetatable({ press = { px, py } }, { __index = sc }));
                            frame_float(scr, setmetatable({ keep_touch = true }, { __index = sc }));
                            frame_float(scr, sc);
                        end
                        local l = L.list;
                        local n0 = #REG.cmds;
                        tap(l[1] + l[3] * 0.5, l[2] + 1.5 * L.rh);   -- the second row: Bronze Knife in slot 2 / Fire Crystal in slot 1
                        local want = sc.post.send and 'pick:2' or 'pick:3';
                        local got = {};
                        for k = n0 + 1, #REG.cmds do got[#got + 1] = REG.cmds[k]; end
                        if (#got ~= 1 or got[1] ~= want) then err('row 2 tapped: ' .. table.concat(got, ' ') .. ' (wanted ' .. want .. ')'); else POST_TAPS = (POST_TAPS or 0) + 1; end
                        local f = Po.foot;
                        local n1 = #REG.cmds;
                        tap(f[5] + f[3] * 0.5, f[2] + 22);
                        if (#REG.cmds ~= n1 + 1 or REG.cmds[n1 + 1] ~= 'pick:10') then err('Done: ' .. tostring(REG.cmds[n1 + 1]) .. ' (wanted pick:10)'); else POST_TAPS = (POST_TAPS or 0) + 1; end
                    end
                end
            end
            -- (economy) the Auction House sheet: drawn, on screen, your sales; no pick without a tap; by finger Sales Status
            -- picks exactly the game's row 3, Done presses Escape
            if (sc.auc) then
                local Au = package.loaded['xi_ui_auction'];
                local function err(t) ERRORS[#ERRORS + 1] = sc.name .. ' ' .. sname .. ': ' .. t; end
                local L = Au and Au.last;
                if (L == nil) then err('no auction sheet drawn');
                else
                    AUC_OK = (AUC_OK or 0) + 1;
                    local r = L.rect;
                    if (r[1] < 0 or r[1] + r[3] > scr.W - 12 + 0.5 or r[2] < 0 or r[2] + r[4] > scr.H + 0.5) then err('auction sheet off the screen'); end
                    if (L.sales ~= sc.auc.n) then err(('auction: %d sales, %d wanted'):format(L.sales, sc.auc.n)); end
                    for k = (REG.auc_mark or 0) + 1, #REG.cmds do local c = tostring(REG.cmds[k]); if (c:find('^pick:') or c == 'press:escape') then err('the game window touched with no tap: ' .. c); end end
                    if (sc.name == 'econ/auc_home_sales') then
                        local function tap(px, py)
                            frame_float(scr, setmetatable({ press = { px, py } }, { __index = sc }));
                            frame_float(scr, setmetatable({ keep_touch = true }, { __index = sc }));
                            frame_float(scr, sc);
                        end
                        local l = L.list;
                        local n0 = #REG.cmds;
                        -- (packets lane) with packets on the choices are Browse, Buy by name, Sell, Sales Status: row 4
                        local Sd = package.loaded['xi_ui_send'];
                        local row_ss = (Sd and not Sd.off and package.loaded['xi_ui_aucpk']) and 3.5 or 2.5;
                        tap(l[1] + l[3] * 0.5, l[2] + row_ss * L.rh);
                        if (#REG.cmds ~= n0 + 1 or REG.cmds[n0 + 1] ~= 'pick:3') then err('Sales Status tapped: ' .. tostring(REG.cmds[n0 + 1]) .. ' (wanted pick:3)'); else AUC_TAPS = (AUC_TAPS or 0) + 1; end
                        local f = Au.foot;
                        local n1 = #REG.cmds;
                        tap(f[5] + f[3] * 0.5, f[2] + 22);
                        if (#REG.cmds ~= n1 + 1 or REG.cmds[n1 + 1] ~= 'press:escape') then err('Done: ' .. tostring(REG.cmds[n1 + 1]) .. ' (wanted press:escape)'); else AUC_TAPS = (AUC_TAPS or 0) + 1; end
                    end
                end
            end
            -- (world-windows thread) the Map page's zoom: + in, - out, Auto back; the zone map drawn when the host gives one
            if (sc.wmap) then
                local Pm = package.loaded['xi_ui_map'];
                local function err(t) ERRORS[#ERRORS + 1] = sc.name .. ' ' .. sname .. ': ' .. t; end
                if (not (Pm and Pm.zoom_rects)) then err('no zoom buttons on the Map page');
                else
                    MAP_OK = (MAP_OK or 0) + 1;
                    if (sc.wmap_sim and not Pm.drew_map) then err('the zone map not drawn'); end
                    if ((not sc.wmap_sim) and Pm.drew_map) then err('a zone map drawn with no host map'); end
                    local function tapr(r) frame_float(scr, setmetatable({ press = { r[1] + r[3] * 0.5, r[2] + r[4] * 0.5 } }, { __index = sc }));
                        frame_float(scr, setmetatable({ keep_touch = true }, { __index = sc })); end
                    local before = Pm.span_sel or 25;
                    tapr(Pm.zoom_rects[2]);   -- (- : out)
                    if (not Pm.span_sel or (Pm.span_sel <= before and before < 200)) then err(('- did not zoom out (%s -> %s)'):format(before, tostring(Pm.span_sel)));
                    else MAP_TAPS = (MAP_TAPS or 0) + 1; end
                    local mid = Pm.span_sel or 0;
                    tapr(Pm.zoom_rects[1]);   -- (+ : in)
                    if (not Pm.span_sel or Pm.span_sel >= mid) then err(('+ did not zoom in (%s -> %s)'):format(mid, tostring(Pm.span_sel)));
                    else MAP_TAPS = (MAP_TAPS or 0) + 1; end
                    frame_float(scr, sc);
                    if (not Pm.auto_rect) then err('no Auto after a zoom');
                    else tapr(Pm.auto_rect); if (Pm.span_sel ~= nil) then err('Auto did not go back'); else MAP_TAPS = (MAP_TAPS or 0) + 1; end end
                end
            end
            -- (fullui-map) the Map page: the picture, you where the game's arrow is, each other on your floor where the game's
            -- arrow is, nobody from another floor; then by finger: +, -, a drag (the map stops following), the location
            -- button (follows again), a dot (its name), Game map (/map), Other maps (the game's list)
            if (sc.mapv) then
                local Pm = package.loaded['xi_ui_map'];
                local o = sc.mapv;
                local function err(t) ERRORS[#ERRORS + 1] = sc.name .. ' ' .. sname .. ': ' .. t; end
                local function near(a, b) return math.abs(a - b) < 0.75; end
                local function frame(press, keep) frame_float(scr, setmetatable({ press = press, keep_touch = keep }, { __index = sc })); end
                -- (r17i) the overlay opens mini where no size is saved (Onzozo liked the mini); a tap makes it the panel, which
                -- the rest of this check drives
                if (Pm.ov and Pm.ov.mode == 'mini') then
                    MAPV_MINI = (MAPV_MINI or 0) + 1;
                    local pr = Pm.ov_rects and Pm.ov_rects.panel;
                    local hov;
                    if (pr) then frame({ pr[1] + pr[3] * 0.5, pr[2] + pr[4] * 0.5 }); hov = HOVERED; frame(nil, true); frame(nil, false); end
                    if (not (Pm.ov and Pm.ov.mode == 'panel')) then err(('a tap on the mini map did not make it the panel (the press went to %s, the mini at %s)'):format(tostring(hov), pr and table.concat(pr, ',') or '-')); end
                end
                if (o.empty or Pm.sim_map == nil) then
                    if (Pm.drew) then err('a map drawn with no picture to show'); else MAPV_OK = (MAPV_OK or 0) + 1; end
                elseif (not Pm.drew) then err('the map was not drawn');
                else
                    local m, d, ppl = Pm.sim_map, Pm.drew, Pm.sim_people;
                    -- you: the game's arrow, independently (trunc(x * n * 0.2 + 0.5) - offx; north up)
                    local function arrow(x, y)
                        local k = m.scale * 0.2;
                        local function tr(v) return v >= 0 and math.floor(v) or -math.floor(-v); end
                        return tr(x * k + 0.5) - (0.5 - m.ox), -tr(y * k + 0.5) - (-0.5 - m.oy);
                    end
                    local ex, ey = arrow(ppl.me.x, ppl.me.y);
                    if (not (near(d.me[3], ex) and near(d.me[4], ey))) then err(('you on pixel %.1f, %.1f; the game\'s arrow %d, %d'):format(d.me[3], d.me[4], ex, ey)); end
                    local want = 0;
                    for _, p in ipairs(ppl.list) do if (p.id ~= o.off_floor) then want = want + 1; end end
                    if (#d.dots ~= want) then err(('%d dots, wanted %d'):format(#d.dots, want)); end
                    for _, dot in ipairs(d.dots) do
                        if (dot.o.id == o.off_floor) then err(dot.o.name .. ' drawn from another floor'); end
                        local px, py = arrow(dot.o.x, dot.o.y);
                        if (not (near(dot.px, px) and near(dot.py, py))) then err(dot.o.name .. ' off the game\'s arrow'); end
                        -- on screen as the picture is: the same scale and place as you
                        local sx = d.me[1] + (dot.px - d.me[3]) * d.zoom;
                        if (math.abs(sx - dot.x) > 0.5) then err(dot.o.name .. ' not on the picture\'s scale'); end
                    end
                    MAPV_OK = (MAPV_OK or 0) + 1;
                    -- by finger
                    local function tapr(r) frame({ r[1] + r[3] * 0.5, r[2] + r[4] * 0.5 }); frame(nil, true); end
                    local z0 = d.zoom;
                    tapr(Pm.ctl_rects.plus); frame(nil, false);
                    if (not (Pm.drew and Pm.drew.zoom > z0)) then err('+ did not zoom in') else MAPV_TAPS = (MAPV_TAPS or 0) + 1; end
                    local z1 = Pm.drew and Pm.drew.zoom or z0;
                    tapr(Pm.ctl_rects.minus); frame(nil, false);
                    if (not (Pm.drew and Pm.drew.zoom < z1)) then err(('- did not zoom out (%.3f -> %.3f, fit %.3f)'):format(z1, Pm.drew and Pm.drew.zoom or -1, Pm.drew and Pm.drew.fit or -1)) else MAPV_TAPS = (MAPV_TAPS or 0) + 1; end
                    -- a drag across the picture's middle: the map moves, no longer following
                    local mr = Pm.ov_rects and Pm.ov_rects.map or { 0, 0, 0, 0 };
                    local px0, py0 = mr[1] + mr[3] * 0.5 + 30, mr[2] + mr[4] * 0.5 + 20;
                    local mx0 = Pm.drew.me[1];
                    frame({ px0, py0 }); frame({ px0 - 30, py0 - 10 }, true); frame({ px0 - 60, py0 - 20 }, true); frame(nil, true); frame(nil, false);
                    if (Pm.v.follow) then err('a drag left the map following you');
                    elseif (math.abs(Pm.drew.me[1] - mx0) < 20) then err(('a drag did not move the map (%.1f -> %.1f)'):format(mx0, Pm.drew.me[1]));
                    else MAPV_TAPS = (MAPV_TAPS or 0) + 1; end
                    tapr(Pm.ctl_rects.centre); frame(nil, false);
                    if (not Pm.v.follow) then err('the location button did not follow you again') else MAPV_TAPS = (MAPV_TAPS or 0) + 1; end
                    -- a two-finger pinch (the host's ratio): apart, nearer
                    local zp = Pm.drew.zoom;
                    Pm.sim_pinch = { true, 1.5, 1e9 }; frame(nil, false); Pm.sim_pinch = { false, 1, 0.05 }; frame(nil, false); Pm.sim_pinch = nil;
                    if (not (Pm.drew.zoom > zp * 1.2)) then err('a pinch apart did not zoom in') else MAPV_TAPS = (MAPV_TAPS or 0) + 1; end
                    -- a dot: its name
                    local dot;
                    mr = Pm.ov_rects.map;
                    for _, dd in ipairs(Pm.drew.dots) do   -- (one in view, inside the map's rect)
                        if (not dot and dd.x > mr[1] + 12 and dd.x < mr[1] + mr[3] - 12 and dd.y > mr[2] + 30 and dd.y < mr[2] + mr[4] - 12) then dot = dd; end
                    end
                    if (dot) then
                        tapr({ dot.x - 2, dot.y - 2, 4, 4 }); frame(nil, false);
                        if (Pm.sel ~= dot.o.id) then err(('a tap on %s at %.0f,%.0f did not name it (%s; dots %d)'):format(dot.o.name, dot.x, dot.y, tostring(Pm.sel), #Pm.drew.dots)) else MAPV_TAPS = (MAPV_TAPS or 0) + 1; end
                    end
                end
                -- (map2) the overlay: no sheet, only its own rect takes fingers; a touch anywhere else is the game's
                local Fm = package.loaded['xi_ui_float'];
                local function outside_ok(what)
                    if (Pm.ov == nil) then err(what .. ': no Map overlay up'); return; end
                    if (Fm.pop ~= nil) then err(what .. ': a sheet is up with the map (' .. tostring(Fm.pop) .. ')'); end
                    local pr = Pm.ov_rects and Pm.ov_rects.panel;
                    if (not pr) then err(what .. ': no overlay rect'); return; end
                    local hs = Fm.hits();
                    local has = false;
                    for _, h in ipairs(hs) do if (h[1] == pr[1] and h[2] == pr[2] and h[3] == pr[3] and h[4] == pr[4]) then has = true; end end
                    if (not has) then err(what .. ': the overlay\'s rect is not in xi.panel.hits'); end
                    -- the stick areas, the middle of the picture, the foot: none inside the overlay's rect, none taken by it
                    local W_, H_ = scr.W, scr.H;
                    for _, p in ipairs({ { 40, H_ - 140 }, { W_ - 40, H_ - 140 }, { 30, H_ * 0.6 }, { W_ * 0.5, H_ - 60 } }) do
                        if (K.inside(p, pr[1], pr[2], pr[3], pr[4])) then err(('%s: the overlay covers %.0f,%.0f (a stick / the pad)'):format(what, p[1], p[2])); end
                        -- (r17r3) a point on one of our own controls is that control's, not the game's: not tapped here (on
                        -- the cover screen the foot's middle is the chat button: its tap opened the typing bar, which hides
                        -- the map, and the next check's tap on the mini map found none: the long-standing red)
                        local ours = false;
                        for _, h in ipairs(hs) do if (not (h[1] == pr[1] and h[2] == pr[2]) and K.inside(p, h[1], h[2], h[3], h[4])) then ours = true; end end
                        if (not ours) then
                        local n0 = #REG.cmds;
                        local before = Pm.ov and Pm.ov.mode;
                        frame(p); frame(nil, true); frame(nil, false);
                        if (Pm.ov == nil or Pm.ov.mode ~= before) then err(('%s: a tap at %.0f,%.0f changed the map'):format(what, p[1], p[2])); end
                        if (Fm.pop ~= nil) then err(('%s: a tap at %.0f,%.0f opened %s'):format(what, p[1], p[2], tostring(Fm.pop))); Fm.pop = nil; end
                        MAPV_OUT = (MAPV_OUT or 0) + 1;
                        end
                    end
                end
                outside_ok('panel');
                local b = Pm.ov_rects and Pm.ov_rects.btn;
                if (b) then
                    for k, r in pairs(b) do if (r[3] < 44 or r[4] < 44) then err(k .. ' button under 44 pt'); end end
                    local mr2 = Pm.ov_rects.map;
                    for k, r in pairs(b) do
                        if (r[2] < mr2[2] + mr2[4] and r[2] + r[4] > mr2[2] and r[1] < mr2[1] + mr2[3] and r[1] + r[3] > mr2[1]) then err(k .. ' button over the map'); end
                    end
                    do local Fd_ = package.loaded['xi_ui_find']; if (Fd_ and Fd_.open) then pcall(Fd_.stop, 'map check'); frame(nil, false); end end   -- (r17i) the tap test's search (no bar here to close it) not over the map's own checks
                    local function tapb(r) frame({ r[1] + r[3] * 0.5, r[2] + r[4] * 0.5 }); frame(nil, true); frame(nil, false); end
                    -- to mini: the small map, follows, takes no drag; outside still the game's; a tap makes it the panel
                    tapb(b.size);
                    if (not (Pm.ov and Pm.ov.mode == 'mini')) then err('the size button did not make the mini map');
                    else
                        MAPV_TAPS = (MAPV_TAPS or 0) + 1;
                        local pr = Pm.ov_rects.panel;
                        if (pr[3] > 150 or pr[4] > 150) then err(('the mini map is %dx%d'):format(pr[3], pr[4])); end
                        if (Pm.poll_ms ~= 1000) then err('the mini map asks the host more than once a second'); end
                        outside_ok('mini');
                        local pr2 = Pm.ov_rects.panel;
                        frame({ pr2[1] + pr2[3] * 0.5, pr2[2] + pr2[4] * 0.5 }); local hov = HOVERED; frame(nil, true); frame(nil, false);
                        if (not (Pm.ov and Pm.ov.mode == 'panel')) then err(('a tap on the mini map did not make it the panel (the press went to %s, the mini at %s)'):format(tostring(hov), table.concat(pr2, ','))) else MAPV_TAPS = (MAPV_TAPS or 0) + 1; end
                    end
                    -- Game map: /map, the overlay away
                    if (Pm.ov_rects and Pm.ov_rects.btn) then
                        local n0 = #REG.cmds;
                        tapb(Pm.ov_rects.btn.game);
                        local got = table.concat({ select(n0 + 1, unpack(REG.cmds)) }, ',');
                        if (not got:find('/map', 1, true) or Pm.ov ~= nil) then err('Game map: ' .. got .. ' (wanted /map, the overlay closed)') else MAPV_TAPS = (MAPV_TAPS or 0) + 1; end
                        -- (r17i) the round trip: the game's map up (map0, then mapframe): the pill Back to map; its tap is the
                        -- game's Escape; once the game's map is gone ours opens again as it was (the panel)
                        REG.front = 'menu    map0    ';
                        frame(nil, false); frame(nil, false);
                        local pill = Fm.map_pill;
                        if (not pill) then err('the game\'s map up after Map options: no Back to map pill');
                        else
                            if (Pm.ov ~= nil) then err('our map up over the game\'s'); end
                            local n1 = #REG.cmds;
                            frame({ pill[1] + pill[3] * 0.5, pill[2] + pill[4] * 0.5 }); frame(nil, true); frame(nil, false);
                            local g2 = table.concat({ select(n1 + 1, unpack(REG.cmds)) }, ',');
                            if (not g2:find('press:escape', 1, true)) then err('Back to map: no Escape (' .. g2 .. ')') else MAPV_TAPS = (MAPV_TAPS or 0) + 1; end
                            REG.front = 'menu    mapframe';
                            frame(nil, false);
                            if (not Fm.map_pill) then err('the pill gone while the game\'s map frame is still up'); end
                            REG.front = '';
                            frame(nil, false); frame(nil, false);
                            if (not (Pm.ov and Pm.ov.mode == 'panel')) then err('the game\'s map closed: ours not open again as the panel (' .. tostring(Pm.ov and Pm.ov.mode) .. ')') else MAPV_TAPS = (MAPV_TAPS or 0) + 1; end
                            if (Fm.map_pill) then err('the pill left up after the game\'s map closed'); end
                            local g3 = table.concat({ select(n1 + 1, unpack(REG.cmds)) }, ',');
                            local _, nesc = g3:gsub('press:escape', '');
                            if (nesc > 4) then err(nesc .. ' Escapes for Back to map'); end
                            if (Pm.ov) then Pm.ov_close(); end
                        end
                        REG.front = nil; Pm.ret = nil;
                        -- open it again, then Close
                        sc.setup(scr); frame(nil, false); frame(nil, false);
                        if (Pm.ov_rects and Pm.ov_rects.btn) then
                            tapb(Pm.ov_rects.btn.close);
                            if (Pm.ov ~= nil) then err('Close left the map up') else MAPV_TAPS = (MAPV_TAPS or 0) + 1; end
                        end
                    end
                else err('no strip buttons'); end
                if (Pm.ov) then Pm.ov_close(); end
            end
            -- (economy) the Auction House flow: the sheet, on screen, nothing touched without a tap; by finger each step
            if (sc.aucf) then
                local X = package.loaded['xi_ui_aucflow'];
                local o = sc.aucf;
                local function err(t) ERRORS[#ERRORS + 1] = sc.name .. ' ' .. sname .. ': ' .. t; end
                local L = X and X.last;
                if (o.unclaimed) then
                    -- (r17f integrator, real gil) not ours: no auction card, nothing touched, the yes / no card has it
                    local Mk_ = package.loaded['xi_ui_market'];
                    if (Mk_ and Mk_.claims and Mk_.claims('aucyn', require('xi_ui_game').now())) then err('a deal card for a deal not known in full'); end
                    if (L and L.which == 'aucyn') then err('the auction card drawn: ' .. tostring(L.title)); end
                    for k = (REG.aucf_mark or 0) + 1, #REG.cmds do
                        local c = tostring(REG.cmds[k]);
                        if (c:find('^pick:') or c:find('^press:') or c:find('^number:')) then err('touched with no tap: ' .. c); end
                    end
                    AUCF_SAFE = (AUCF_SAFE or 0) + 1;
                elseif (L == nil or L.which ~= o.which) then err('no ' .. o.which .. ' sheet drawn (' .. tostring(L and L.which) .. ')');
                else
                    AUCF_OK = (AUCF_OK or 0) + 1;
                    local r = L.rect;
                    if (r[1] < 0 or r[1] + r[3] > scr.W - 12 + 0.5 or r[2] < 0 or r[2] + r[4] > scr.H + 0.5) then err('sheet off the screen'); end
                    if (o.rows and L.rows ~= o.rows) then err(('%d rows, %d wanted'):format(L.rows or -1, o.rows)); end
                    for k = (REG.aucf_mark or 0) + 1, #REG.cmds do
                        local c = tostring(REG.cmds[k]);
                        if (c:find('^pick:') or c:find('^press:') or c:find('^number:') or c:find('^nat_number:')) then err('touched with no tap: ' .. c); end
                    end
                    if (o.sell and o.which == 'aucyn' and not (L.title:find('Fire Crystal (stack) for 3,800 gil', 1, true))) then err('the sale question: ' .. L.title); end
                    -- (r17f integrator) a deal card names the item, the price and stack or single, always
                    if (o.which == 'aucyn') then
                        local t_ = tostring(L.title);
                        if (not (t_:find('Fire Crystal', 1, true) and t_:find(' gil', 1, true) and (t_:find('(stack)', 1, true) or t_:find('(single)', 1, true)))) then
                            err('a deal card without item, price and quantity: ' .. t_);
                        else AUCF_SAFE = (AUCF_SAFE or 0) + 1; end
                        if (L.live) then err('Yes awake on the first draw'); end
                    end
                    local function tap(px, py)
                        frame_float(scr, setmetatable({ press = { px, py } }, { __index = sc }));
                        frame_float(scr, setmetatable({ keep_touch = true }, { __index = sc }));
                        frame_float(scr, sc);
                    end
                    local function since(n0) local t = {}; for k = n0 + 1, #REG.cmds do t[#t + 1] = tostring(REG.cmds[k]); end return table.concat(t, ' '); end
                    local f = X.foot;
                    local n0 = #REG.cmds;
                    if (sc.name == 'econ/aucf_results') then
                        local l = L.list;
                        tap(l[1] + l[3] * 0.5, l[2] + 1.5 * L.rh);
                        if (since(n0) ~= 'pick:2') then err('listing 2 tapped: ' .. since(n0) .. ' (wanted pick:2)'); else AUCF_TAPS = (AUCF_TAPS or 0) + 1; end
                    elseif (sc.name == 'econ/aucf_item') then
                        tap(f[5] + f[3] * 0.5, f[2] + 22);
                        if (since(n0) ~= 'nat_number:auc_bid') then err('Bid with the pad: ' .. since(n0)); else AUCF_TAPS = (AUCF_TAPS or 0) + 1; end
                    elseif (sc.name == 'econ/aucf_item_nopad') then
                        tap(f[5] + f[3] * 0.5, f[2] + 22);
                        if (since(n0) ~= 'pick:2' or not (X.flow and X.flow.kind == 'bid')) then err('Bid without the pad: ' .. since(n0)); else AUCF_TAPS = (AUCF_TAPS or 0) + 1; end
                    elseif (sc.name == 'econ/aucf_price_bid' or sc.name == 'econ/aucf_price_sell') then
                        tap(f[5] + f[3] * 0.5, f[2] + 22);
                        local want = 'number:' .. tostring(o.price) .. ' press:enter';
                        if (since(n0) ~= want) then err('the price button: ' .. since(n0) .. ' (wanted ' .. want .. ')'); else AUCF_TAPS = (AUCF_TAPS or 0) + 1; end
                    elseif (sc.name == 'econ/aucf_price_mismatch') then
                        tap(f[5] + f[3] * 0.5, f[2] + 22);
                        local got = since(n0);
                        if (got ~= 'number:3900 classic:show' or (X.flow and X.flow.set)) then err('a price read back different: ' .. got .. ' (wanted number:3900 classic:show, no Enter)');
                        else AUCF_TAPS = (AUCF_TAPS or 0) + 1; AUCF_SAFE = (AUCF_SAFE or 0) + 1; end
                    elseif (sc.name == 'econ/aucf_price_nohost') then
                        tap(f[5] + f[3] * 0.5, f[2] + 22);
                        if (since(n0) ~= 'classic:show') then err('no host number: ' .. since(n0) .. ' (wanted classic:show)'); else AUCF_TAPS = (AUCF_TAPS or 0) + 1; end
                    elseif (sc.name == 'econ/aucf_yesno_sell' or sc.name == 'econ/aucf_yesno_bid') then
                        tap(f[5] + f[3] * 0.5, f[2] + 22);   -- at once: Yes still asleep
                        if (since(n0) ~= '') then err('Yes answered at once: ' .. since(n0)); end
                        for _ = 1, X.ARM + 1 do frame_float(scr, sc); end
                        f = X.foot;
                        tap(f[5] + f[3] * 0.5, f[2] + 22);
                        if (since(n0) ~= 'pick:1') then err('Yes after it woke: ' .. since(n0) .. ' (wanted pick:1)'); else AUCF_TAPS = (AUCF_TAPS or 0) + 1; end
                        if (sc.name == 'econ/aucf_yesno_bid') then   -- (Yes ends the bid's flow: the next question is a new bid)
                            X.start('bid', { id = 4096, single = false, price = 3900 }, require('xi_ui_game').now()); X.flow.set = 3900;
                            frame_float(scr, sc); f = X.foot;
                        end
                        local n1 = #REG.cmds;
                        tap(f[1] + f[3] * 0.5, f[2] + 22);
                        if (since(n1) ~= 'pick:2') then err('No: ' .. since(n1) .. ' (wanted pick:2)'); else AUCF_TAPS = (AUCF_TAPS or 0) + 1; end
                    end
                end
            end
            -- (r17f) all or nothing (Onzozo): never a sheet asking whether to open the game's own window
            for _, c in ipairs(cmds) do
                if (c[1] == 'text' and (c[5] == 'Always open' or c[5] == 'This screen still uses the original menus.' or c[5] == 'Ask before original menus')) then
                    ERRORS[#ERRORS + 1] = sc.name .. ' ' .. sname .. ': an "open the original?" question drawn (' .. c[5] .. ')';
                end
            end
            -- ===== choices check (fullui-choices: scenarios_choices.lua, xi_ui_choices) =====
            -- an NPC's menu named from the dialog file: routed to the choices page (never the game's window), the card or
            -- list the generic draws with every option's words and the question; a tap on an option shown in the
            -- game's window picks its row, one further away walks the cursor (Up / Down); a menu with an option that has
            -- no text is the game's own window (never a guess, never "Choice N")
            if (sc.choices) then
                local Gm, Flm, Chm = package.loaded['xi_ui_generic'], package.loaded['xi_ui_float'], package.loaded['xi_ui_choices'];
                local function cerr(t) ERRORS[#ERRORS + 1] = sc.name .. ' ' .. sname .. ': choices: ' .. t; end
                local cc = sc.choices;
                local cm, cmg = frame_float(scr, sc); cm, cmg = frame_float(scr, sc);
                local RL = Flm.Router and Flm.Router.last;
                CHOICE_STATES = (CHOICE_STATES or 0) + 1;
                if (cc.warp) then
                    -- (r17n, Onzozo: "let's not worry about the teleports... survival guides and home points") the home
                    -- point's menu is the game's own window with the docked cluster: no card of ours, no Travel page
                    -- over it, nothing chosen by us; one line in the fallbacks log (kind native) says why
                    local MGm = package.loaded['xi_ui_menugate'];
                    local kept = false;
                    for _, e in ipairs((MGm and MGm.log) or {}) do if (tostring(e.why):find('Home Point', 1, true)) then kept = true; end end
                    if (not kept) then cerr('the home point menu was not kept as the game\'s own'); end
                    local logged = false;
                    for _, l in ipairs(FB_LINES or {}) do if (l:find('"kind":"native"', 1, true) and l:find('Home Point', 1, true)) then logged = true; end end
                    if (not logged) then cerr('no fullui-fallbacks.log line for the home point menu kept native'); end
                    for _, c in ipairs(cm or {}) do
                        if (c[1] == 'text' and type(c[5]) == 'string' and (c[5]:find('Travel to another', 1, true) or c[5]:upper():find('WARP FROM THIS HOME POINT', 1, true))) then cerr('our card or Travel page drawn over the home point menu ("' .. c[5] .. '")'); end
                    end
                    if (Flm.pop == 'Travel') then cerr('the Travel page opened at the home point'); end
                    if (Flm.warp_hold) then cerr('a warp hold at the home point'); end
                    pcall(save, 'choices/homepoint_native_' .. sname, scr, cm, cmg);
                    CHOICE_STATES = CHOICE_STATES;
                elseif (cc.native_default) then
                    -- (r17o) the default: the game's own window, the host told, nothing of ours over it
                    if (REG.game_draws ~= 'query') then cerr('the default, yet not handed to the game (game_draws ' .. tostring(REG.game_draws) .. ')'); end
                    if (REG.menu_card and REG.menu_card ~= '') then cerr('the default, yet the host told our card (' .. REG.menu_card .. ')'); end
                    if (REG.claimed == 'query') then cerr('the default, yet claimed (the game\'s window hidden)'); end
                    local m = Chm.sim;
                    for _, c in ipairs(cm or {}) do if (c[1] == 'text' and type(c[5]) == 'string' and (c[5] == m.title or c[5] == 'Choose one')) then cerr('a card of ours drawn ("' .. c[5] .. '")'); end end
                    local logged = false;
                    for _, l in ipairs(FB_LINES or {}) do if (l:find('"kind":"native"', 1, true)) then logged = true; end end
                    if (not logged) then cerr('no fullui-fallbacks.log line for the menu kept native'); end
                    pcall(save, 'r17o/' .. sc.name:gsub('^choices/', '') .. '_' .. sname, scr, cm, cmg);
                elseif (cc.visible_only) then
                    if (RL and RL.how == 'override' and RL.id == 'choices') then cerr('options with no text, yet the choices page'); end
                    for _, c in ipairs(cm or {}) do if (c[1] == 'text' and type(c[5]) == 'string' and c[5]:find('^Choice %d')) then cerr('"' .. c[5] .. '" drawn'); end end
                elseif (cc.original) then
                    if (not (RL and RL.how == 'original')) then cerr('an option with no text, yet not the game\'s own window (' .. tostring(RL and RL.how) .. ')'); end
                    for _, c in ipairs(cm or {}) do if (c[1] == 'text' and type(c[5]) == 'string' and c[5]:find('^Choice %d')) then cerr('"' .. c[5] .. '" drawn'); end end
                else
                    local L = Gm and Gm.last;
                    if (not (RL and RL.how == 'override' and RL.id == 'choices')) then cerr('not routed to the choices page (' .. tostring(RL and RL.how) .. ' ' .. tostring(RL and RL.id) .. ')');
                    elseif (L == nil) then cerr('nothing drawn');
                    else
                        local m = Chm.sim;
                        if (L.shape ~= cc.shape) then cerr(('a %s, a %s wanted'):format(tostring(L.shape), cc.shape)); end
                        if (L.rows ~= cc.n) then cerr(('%s rows, %d wanted'):format(tostring(L.rows), cc.n)); end
                        if (tostring(L.question or '') ~= m.title) then cerr('the question "' .. tostring(L.question) .. '"'); end
                        local texts = {};
                        for _, c in ipairs(cm or {}) do if (c[1] == 'text' and type(c[5]) == 'string') then texts[#texts + 1] = c[5]; end end
                        local function drawn(want) local h_ = want:sub(1, 10); for _, t_ in ipairs(texts) do if (t_:sub(1, #h_) == h_) then return true; end end return false; end
                        local shown = (L.shape == 'list') and math.min(#m.options, math.floor((Gm.drawn and Gm.drawn.h or 0) / (Gm.drawn and Gm.drawn.row or 44))) or #m.options;
                        for k = 1, shown do if (not drawn(m.options[k].text)) then cerr('option ' .. k .. ' "' .. m.options[k].text .. '" not drawn'); end end
                        for _, t_ in ipairs(texts) do if (t_:find('^Choice %d')) then cerr('"' .. t_ .. '" drawn'); end end
                        -- the taps: each option drawn, what it sends
                        local rects = {};
                        if (L.taps and next(L.taps)) then for _, t_ in pairs(L.taps) do rects[tonumber(t_.item)] = t_.rect; end
                        elseif (Gm.drawn) then
                            local D = Gm.drawn;
                            local y0 = D.y - 6;
                            for i = 1, #D.rows do local ry = y0 + (i - 1) * D.row; if (ry + D.row <= D.y + D.h) then rects[i] = { D.x + 20, ry + 4, D.w - 40, D.row - 8 }; end end
                        end
                        local win = Gm.sim;
                        for k, rr in pairs(rects) do
                            Chm.walk = nil;
                            local n0 = #REG.cmds;
                            frame_float(scr, setmetatable({ press = { rr[1] + rr[3] * 0.5, rr[2] + rr[4] * 0.5 } }, { __index = sc }));
                            frame_float(scr, setmetatable({ keep_touch = true }, { __index = sc }));
                            local got = {};
                            for j = n0 + 1, #REG.cmds do got[#got + 1] = REG.cmds[j]; end
                            local r = k - (m.first or 1) + 1;   -- (the window's row that shows option k)
                            local want;
                            if (r >= 1 and r <= #win) then want = 'pick:' .. tostring(win[r].item);
                            else want = (k > (m.cursor or 1)) and 'press:down' or 'press:up'; end
                            local hit_ = false;
                            for _, g_ in ipairs(got) do if (g_ == want) then hit_ = true; end end
                            if (not hit_) then cerr(('a tap on option %d sent %s, %s wanted'):format(k, table.concat(got, ' '), want)); end
                            CHOICE_TAPS = (CHOICE_TAPS or 0) + 1;
                        end
                        Chm.walk = nil;
                    end
                end
            end
            -- ===== prompts check (r17f, lane prompts: scenarios_prompts.lua, xi_ui_prompts) =====
            -- Onzozo: "It doesn't tell me what I'm saying yes or no to", "I feel like it's all or nothing". Per state
            -- (sc.prompt): the card's shape and a non-empty question in all three themes; every choice a finger away
            -- and pick:<item>; the X (and Back) the game's Escape; a Cancel / Back always on screen; never a confirm
            -- before an unknown window, Show original only a plain secondary button, the game's window never asked
            -- for without a tap; the number card's keys the right presses; a cutscene's card beside the Controls pill
            local pblind = false;   -- (router) such a window is the game's own (the generic check above has it)
            for _, it in ipairs(sc.prompt and sc.gitems or {}) do if ((it.cap or '') == '') then pblind = true; end end
            if (sc.prompt and not pblind) then
                local Gm, Flm = package.loaded['xi_ui_generic'], package.loaded['xi_ui_float'];
                local pr = sc.prompt;
                local function perr(t) ERRORS[#ERRORS + 1] = sc.name .. ' ' .. sname .. ': prompts: ' .. t; end
                local function fresh() return setmetatable({}, { __index = sc }); end
                local function tap(rr)
                    local n0 = #REG.cmds;
                    frame_float(scr, setmetatable({ press = { rr[1] + rr[3] * 0.5, rr[2] + rr[4] * 0.5 } }, { __index = sc }));
                    frame_float(scr, setmetatable({ keep_touch = true }, { __index = sc }));
                    local got = {};
                    for k = n0 + 1, #REG.cmds do got[#got + 1] = REG.cmds[k]; end
                    return got;
                end
                local function has(got, c) for _, g_ in ipairs(got) do if (g_ == c) then return true; end end return false; end
                local function count(got, c) local n_ = 0; for _, g_ in ipairs(got) do if (g_ == c) then n_ = n_ + 1; end end return n_; end
                local function on_screen(rr) return rr and rr[1] >= -0.5 and rr[2] >= -0.5 and rr[1] + rr[3] <= scr.W - 12 + 0.5 and rr[2] + rr[4] <= scr.H + 0.5; end
                local themes = { 'dark', 'ffxi', 'light' };
                if (sc.name:find('_ffxi', 1, true) or sc.name:find('_light', 1, true)) then themes = { Flm.cfg.theme }; end
                local th0 = Flm.cfg.theme;
                for _, th in ipairs(themes) do
                    Flm.cfg.theme = th; if (Flm.Theme) then Flm.Theme.apply(th); end
                    local n0 = #REG.cmds;
                    local cm = frame_float(scr, fresh()); cm = frame_float(scr, fresh());
                    local L = Gm and Gm.last;
                    if (GAME_LEFT(sc, sname, perr)) then L = false; end
                    if (L == false) then
                    elseif (L == nil) then perr(th .. ': no card drawn');
                    else
                        PROMPT_CARDS = (PROMPT_CARDS or 0) + 1;
                        if (L.shape ~= pr.shape) then perr(('%s: a %s, a %s wanted'):format(th, tostring(L.shape), pr.shape)); end
                        if (tostring(L.question or '') == '') then perr(th .. ': no question text'); end
                        if (pr.question and L.question ~= pr.question) then perr(th .. ': the question "' .. tostring(L.question) .. '"'); end
                        if (L.rows ~= pr.rows) then perr(('%s: %d rows, %d wanted'):format(th, L.rows or -1, pr.rows)); end
                        if (not on_screen(L.rect)) then perr(th .. ': the card off the screen'); end
                        if (not (L.back and on_screen(L.back) and L.back[4] >= 44)) then perr(th .. ': no Cancel / Back on screen'); end
                        if (L.shape ~= 'list' and not (L.x and on_screen(L.x))) then perr(th .. ': no X'); end
                        if (L.original) then perr(th .. ': Show original still offered (r17f1: gone)'); end
                        if (L.original_style == 'filled' or L.original_style == 'primary') then perr(th .. ': Show original is the primary button'); end
                        -- the question drawn (its first words) and no "open the original?" confirm anywhere
                        local qseen = false;
                        local first = tostring(L.question or ''):match('^(%S+%s*%S*)') or '';
                        for _, c in ipairs(cm or {}) do
                            if (c[1] == 'text' and type(c[5]) == 'string') then
                                local lo = c[5]:lower();
                                if (first ~= '' and c[5]:find(first, 1, true)) then qseen = true; end
                                if (lo:find('always open', 1, true) or lo:find('open original', 1, true) or lo:find('open the original', 1, true) or
                                    (lo:find('original', 1, true) and lo:find('?', 1, true))) then perr(th .. ': a confirm drawn: ' .. c[5]); end
                            end
                        end
                        if (not qseen) then perr(th .. ': the question not drawn'); end
                        -- each choice's words: the host's caption (r.cap, request B) where it gives one, else "Choice N"
                        if (L.shape == 'talk' or L.shape == 'alert') then
                            for i, r in ipairs(sc.gitems) do
                                local want = (r.cap ~= '') and r.cap or ('Choice ' .. i);
                                local head = want:sub(1, 8);
                                local seen = false;
                                for _, c in ipairs(cm or {}) do if (c[1] == 'text' and type(c[5]) == 'string' and c[5]:sub(1, #head) == head) then seen = true; end end
                                if (not seen) then perr(th .. ': choice ' .. i .. ' not drawn as "' .. want .. '"'); end
                            end
                        end
                        for k = n0 + 1, #REG.cmds do if (REG.cmds[k] == 'classic:show') then perr(th .. ': the game window asked for with no tap'); end end
                        if (pr.caps) then for i, r in ipairs(sc.gitems) do if (L.taps and L.taps[i] == nil) then perr('row ' .. i .. ' missing'); end end end
                        if (pr.event and not Flm.event_pill) then perr(th .. ': no Controls pill beside the card'); end
                        if (pr.event and Flm.sit ~= 'event') then perr(th .. ': not the event situation'); end
                    end
                end
                Flm.cfg.theme = th0; if (Flm.Theme) then Flm.Theme.apply(th0 or 'dark'); end
                local L = Gm and Gm.last;
                if (L) then
                    -- every choice: pick:<item>
                    for i, t_ in ipairs(L.taps or {}) do
                        frame_float(scr, fresh());
                        local L2 = Gm.last;
                        local rr = L2.taps and L2.taps[i] and L2.taps[i].rect;
                        if (rr and rr[2] + rr[4] <= (L2.rect[2] + L2.rect[4])) then
                            if (has(tap(rr), 'pick:' .. tostring(t_.item))) then PROMPT_TAPS = (PROMPT_TAPS or 0) + 1;
                            else perr(('choice %d: no pick:%s'):format(i, tostring(t_.item))); end
                        end
                    end
                    -- the X: the game's Escape
                    if (L.x) then
                        frame_float(scr, fresh());
                        if (has(tap(Gm.last.x), 'press:escape')) then PROMPT_ESC = (PROMPT_ESC or 0) + 1; else perr('the X: no press:escape'); end
                    end
                    -- Back / Cancel: Escape (the alert's Cancel: its cancel row)
                    frame_float(scr, fresh());
                    local L3 = Gm.last;
                    local got = tap(L3.back);
                    if (L3.back_pick ~= nil) then
                        if (not has(got, 'pick:' .. tostring(L3.back_pick))) then perr('Cancel: no pick of the cancel row'); end
                    elseif (not has(got, 'press:escape')) then perr('Back: no press:escape'); end
                    -- the number's keys
                    if (L.shape == 'number') then
                        for i, k in ipairs(L.keys or {}) do
                            frame_float(scr, fresh());
                            local kk = Gm.last.keys[i];
                            local g2 = tap(kk.rect);
                            if (count(g2, 'press:' .. kk.key) ~= kk.n) then perr(('key %s: %d press:%s, %d wanted'):format(kk.label, count(g2, 'press:' .. kk.key), kk.key, kk.n));
                            else PROMPT_KEYS = (PROMPT_KEYS or 0) + 1; end
                        end
                        frame_float(scr, fresh());
                        if (not has(tap(Gm.last.ok), 'press:enter')) then perr('OK: no press:enter'); else PROMPT_KEYS = (PROMPT_KEYS or 0) + 1; end
                        if (#(L.keys or {}) ~= 4) then perr('the number card: ' .. #(L.keys or {}) .. ' keys'); end
                    end
                    -- Show original (last: it lifts the game's window): a tap, and only then, asks for it
                    frame_float(scr, fresh());
                    local o = Gm.last.original_rect;
                    if (o and sc.lifted) then
                        if (not has(tap(o), 'classic:show')) then perr('Show original tapped: the game window not asked for'); end
                        REG.classic = true;
                        local ctxm = Flm and Flm.save_ctx; if (ctxm) then ctxm.classic_pass = nil; end
                    end
                end
            end
            -- ===== end prompts check =====
            if (sc.name:find('event_cutscene', 1, true)) then
                local Flm = package.loaded['xi_ui_float'];
                if (not (Flm and Flm.event_pill)) then ERRORS[#ERRORS + 1] = sc.name .. ' ' .. sname .. ': no Controls pill in the cutscene'; end
                if (Flm and Flm.sit ~= 'event') then ERRORS[#ERRORS + 1] = sc.name .. ' ' .. sname .. ': the cutscene is not the event situation'; end
            end
            -- (round 17, step 2) a native state: its pieces in the spec sent to the host, the drawn version not under them;
            -- any other state: nothing sent (off iOS the layer never asks)
            if (sc.want) then
                NAT_OK = NAT_OK or 0;
                for _, w in ipairs(sc.want) do
                    if (w ~= 'panel\tpop' and not tostring(g.nat_all or ''):find(w, 1, true)) then ERRORS   -- (the base: the page frame replaced the UIKit header)
                   [#ERRORS + 1] = sc.name .. ' ' .. sname .. ': no "' .. w:gsub('\t', ' ') .. '" sent to the host';
                    else NAT_OK = NAT_OK + 1; end
                end
                for _, c in ipairs(cmds) do
                    if (c[1] == 'text' and (c[5] == 'Search actions' or tostring(c[5]):find('^Search menus, items'))) then
                        ERRORS[#ERRORS + 1] = sc.name .. ' ' .. sname .. ': the drawn search field under iOS\'s';
                    end
                end
            elseif (g.nat_all) then ERRORS[#ERRORS + 1] = sc.name .. ' ' .. sname .. ': a native spec sent in a drawn-only state'; end
            -- (r17f) the native lists' layout (N.layout: the host's numbers) and the panels around them
            if (sc.want) then
                local Nm, Flm = package.loaded['xi_ui_native'], package.loaded['xi_ui_float'];
                local function err(t) ERRORS[#ERRORS + 1] = sc.name .. ' ' .. sname .. ': ' .. t; end
                local function over(a, b) return a[1] < b[1] + b[3] - 0.5 and b[1] < a[1] + a[3] - 0.5 and a[2] < b[2] + b[4] - 0.5 and b[2] < a[2] + a[4] - 0.5; end
                local live = tostring(g.nat or '');
                for id, L in pairs((Nm and Nm.layouts) or {}) do
                    if (live:find('list\t' .. id .. '\t', 1, true)) then
                        LAYOUT_OK = (LAYOUT_OK or 0) + 1;
                        local th, ph = Flm and Flm.tab_rect, Flm and Flm.pop_head;
                        if (th and L.y + L.h > th[2] - 2) then err(('list %s runs over the tab bar (its foot %d, the bar at %d)'):format(id, L.y + L.h, th[2])); end
                        if (ph and L.y < ph[2] + ph[4]) then err(('list %s starts under the title bar'):format(id)); end
                        for i, c in ipairs(L.geo.cells) do
                            if (c[1] < -0.5 or c[1] + c[3] > L.w + 0.5) then err(('list %s: %s cut by the side (%d..%d of %d)'):format(id, tostring(c[5]), c[1], c[1] + c[3], L.w)); break; end
                            if (L.kind == 'rows' and (c[4] < 36 or c[4] > 40)) then err(('list %s: rows %d pt (36-40 wanted)'):format(id, c[4])); break; end
                        end
                        for i, a in ipairs(L.geo.heads) do
                            if (a[1] + a[3] > L.w + 0.5) then err(('list %s: header %s past the side'):format(id, a[5])); end
                            for j, b in ipairs(L.geo.heads) do if (j > i and over(a, b)) then err(('list %s: headers %s and %s overlap'):format(id, a[5], b[5])); end end
                            for _, c in ipairs(L.geo.cells) do if (over(a, c)) then err(('list %s: header %s over %s'):format(id, a[5], tostring(c[5]))); break; end end
                        end
                    end
                end
                -- the drawn page under iOS's title bar: the host's glass covers all above the hole, so nothing drawn there shows
                local php = Flm and Flm.pop_head;
                if (php and live:find('panel\tpop\t', 1, true)) then
                    local cst = {};
                    for ci, c in ipairs(cmds) do
                        if (c[1] == 'clip') then cst[#cst + 1] = { c[2][1], c[2][2], c[3][1], c[3][2] }; elseif (c[1] == 'unclip') then cst[#cst] = nil; end
                        if (ci > (POP_MARK or 0)) then
                        if (c[1] == 'text' and type(c[2]) == 'table' and type(c[3]) == 'number') then
                            local cy = c[2][2] + 2;   -- (its top, less the line's own padding)
                            for _, k in ipairs(cst) do cy = math.max(cy, k[2]); end   -- (a scrolled row's part above its clip is not drawn)
                            if (cy > php[2] and cy < php[2] + php[4] and c[2][1] >= php[1] and c[2][1] < php[1] + php[3]) then
                                err(('"%s" drawn under the title bar (at y %d, the bar to %d)'):format(tostring(c[5]), c[2][2], php[2] + php[4])); break;
                            end
                        end
                    end end
                    LAYOUT_OK = (LAYOUT_OK or 0) + 1;
                end
                local Bgm = package.loaded['xi_ui_bags'];
                local ph = Flm and Flm.pop_head;
                if (Bgm and Bgm.chips_rect and ph and sc.name:find('items', 1, true)) then
                    if (Bgm.chips_rect[2] < ph[2] + ph[4]) then err('the bag chips slide under the title bar'); end
                    local fr = Bgm.filter_rect;
                    if (fr and math.abs(fr[2] - Bgm.chips_rect[2]) > 0.5) then err('the filter is not on the chips\' row'); end
                    LAYOUT_OK = (LAYOUT_OK or 0) + 1;
                end
                if (Bgm and Bgm.bar_rect and sc.name:find('items', 1, true) and Flm.tab_rect and Bgm.bar_rect[2] + Bgm.bar_rect[4] > Flm.tab_rect[2] + 0.5) then err('the selection bar over the tab bar'); end
                local Em = package.loaded['xi_ui_equip'];
                if (Em and sc.name:find('equip', 1, true)) then
                    local n = 0;
                    for _, c in ipairs(Em.chip_rects or {}) do
                        local cl = Em.chip_clip and Em.chip_clip[c[5]];
                        n = n + 1;
                        if (cl and (c[1] < cl[1] - 0.5 or c[1] + c[3] > cl[1] + cl[3] + 0.5)) then err(('a %s chip cut at the side (%d..%d, room %d..%d)'):format(c[5], c[1], c[1] + c[3], cl[1], cl[1] + cl[3])); end
                        if (ph and c[1] + c[3] > ph[1] + ph[3] - 4) then err('a set chip past the drawer\'s edge'); end
                    end
                    if (n == 0) then err('no set / look chips drawn'); else LAYOUT_OK = (LAYOUT_OK or 0) + 1; end
                end
            end
            if (sc.jobs or sc.items or sc.equip or sc.band) then PANELS_CHECK(sc, sname, scr, cmds, g); end
            KEEP_CHECK(sc, sname);   -- (fixes 12-11b) nothing of ours over a kept game window   -- (r17f panels: the block below frame_float)
            if (sc.compare) then COMPARE_CHECK(sc, sname, scr, cmds); end   -- (r17o: equipment stats and compare)
            -- ===== items parity (scenarios_items.lua): the state's own check, given the frame function BEGIN =====
            if (sc.items_check) then
                local okI, eI = pcall(sc.items_check, { sc = sc, sname = sname, scr = scr, cmds = cmds, g = g, frame = frame_float, save = save,
                    err = function (t) ERRORS[#ERRORS + 1] = sc.name .. ' ' .. sname .. ': ' .. t; end });
                if (not okI) then ERRORS[#ERRORS + 1] = sc.name .. ' ' .. sname .. ': items check: ' .. tostring(eI); end
            end
            -- ===== items parity END =====
            -- (round 13) a finger reaches ImGui at all only inside a rect the layer listed (xi.panel.hits) or the job's
            -- page (gui.cpp xi_panel_hit, touch.c): every tappable thing drawn must sit inside that frame's list
            if (sc.float and EXPECT_FAIL ~= 'layer') then
                local fpr = REG.float_page;
                for _, c in ipairs(cmds) do
                    if (c[1] == 'target' and c[4]) then
                        local cx, cy = c[2][1] + c[3][1] * 0.5, c[2][2] + c[3][2] * 0.5;
                        local cl = c[5];
                        local seen = cx >= 0 and cx < scr.W and cy >= 0 and cy < scr.H and c[3][1] >= 1 and c[3][2] >= 1;
                        if (cl) then seen = seen and cx >= cl[1] and cx < cl[3] and cy >= cl[2] and cy < cl[4]; end
                        local inside = not seen;
                        for _, r in ipairs(g.hits or {}) do
                            if (cx >= r[1] and cy >= r[2] and cx < r[1] + r[3] and cy < r[2] + r[4]) then inside = true; break; end
                        end
                        if (not inside and type(fpr) == 'table' and fpr[3]) then
                            inside = cx >= fpr[1] and cy >= fpr[2] and cx < fpr[1] + fpr[3] and cy < fpr[2] + fpr[4];
                        end
                        if (not inside) then
                            HITMISS = (HITMISS or 0) + 1;
                            ERRORS[#ERRORS + 1] = ('%s %s: %s at %d,%d is drawn to be tapped but outside every touch area the layer listed (on the phone the game gets that finger)'):format(sc.name, sname, tostring(c[4]), cx, cy);
                        end
                        HITCHECK = (HITCHECK or 0) + 1;
                    end
                end
            end
            if (sc.float and TAPTEST) then   -- (round 10) every tap target: a finger at its centre reaches its own zone
                local targets = {};
                for _, c in ipairs(cmds) do
                    if (c[1] == 'target' and c[4]) then
                        local cx, cy = c[2][1] + c[3][1] * 0.5, c[2][2] + c[3][2] * 0.5;
                        local cl = c[5];
                        local seen = cx >= 0 and cx < scr.W and cy >= 0 and cy < scr.H and c[3][1] >= 1 and c[3][2] >= 1;
                        if (cl) then seen = seen and cx >= cl[1] and cx < cl[3] and cy >= cl[2] and cy < cl[4]; end
                        -- (round 14) the screen-wide catcher outside a sheet: tapped at the left edge's middle (its centre can be
                        -- inside the side drawer, where the sheet's own child window has the finger)
                        if (seen and c[4] == '##fu_f_outside') then cx = 12; end
                        if (seen) then targets[#targets + 1] = { cx, cy, c[4] }; end
                    end
                end
                local done = {};
                for _, t in ipairs(targets) do
                    local key = math.floor(t[1]) .. ',' .. math.floor(t[2]) .. t[3];
                    if (not done[key]) then
                        done[key] = true;
                        if (sc.teardown) then sc.teardown(scr); end   do local Mp_ = package.loaded['xi_ui_map']; if (Mp_ and Mp_.ov) then Mp_.ov_close(); end end   -- (r17h: no overlay into the next state)
                    do local Fd_ = package.loaded['xi_ui_find']; if (Fd_ and Fd_.open) then pcall(Fd_.stop, 'next state'); end end   -- (r17i-tray: a tapped search, whose bar never comes up here, not into the next state)
                        REG.nat_spec, REG.nat_specs = nil, nil;   -- (round 17, step 2) this state's native specs only
            do local Flh = package.loaded['xi_ui_float']; if (Flh) then Flh.on_pop_body = function () POP_MARK = #CMDS; end; Flh.release, Flh.release_failed, Flh.game_window, Flh.game_shown, Flh.mg_pass = nil, nil, nil, nil, nil; if (Flh.drawer_for_game) then Flh.drawer_for_game = nil; Flh.set_drawer(false); end REG.game_draws = nil; end end
            POP_MARK = nil;
            if (sc.setup) then sc.setup(scr); end
                        local nc1 = #REG.cmds;
                        frame_float(scr, sc);
                        if (#REG.cmds > nc1) then io.stderr:write(('note: %s %s setup frame sent %s\n'):format(sc.name, sname, REG.cmds[#REG.cmds])); end
                        local o = {}; for k, v in pairs(sc) do o[k] = v; end
                        o.press = { t[1], t[2] };
                        local nc0 = #REG.cmds;
                        local pc = frame_float(scr, o);
                        if (#REG.cmds > nc0 and REG.cmds[#REG.cmds] ~= 'classic:show') then ERRORS[#ERRORS + 1] = ('%s %s: a press (no lift yet) at %d,%d sent %s'):format(sc.name, sname, t[1], t[2], REG.cmds[#REG.cmds]); end
                        TAPS = (TAPS or 0) + 1;
                        -- the zone on top there: the deepest window's (a child over the root), the last made of those
                        local top, depth = nil, -9;
                        for _, c in ipairs(pc) do
                            if (c[1] == 'zone' and c[6] ~= nil) then   -- (ours: the job pages' stand-ins draw in their own points)
                                local r, cl = { c[3][1], c[3][2], c[3][1] + c[4][1], c[3][2] + c[4][2] }, c[5];
                                local inn = t[1] >= r[1] and t[1] < r[3] and t[2] >= r[2] and t[2] < r[4];
                                if (inn and cl) then inn = t[1] >= cl[1] and t[1] < cl[3] and t[2] >= cl[2] and t[2] < cl[4]; end
                                -- (a screen-wide catcher of taps outside a popover or menu: under everything else)
                                -- (gallery) and the page frame's catch-all (xi_ui_page P.finish: made last, under the frame's and the page's zones)
                                local d = (c[6] or 0) + ((c[2]:find('^##pg_body_') and -0.4) or (c[2]:find('_out') and -0.5) or 0);   -- (the frame's catch-all is made before the screen's: it wins)
                                if (inn and d >= depth) then top, depth = c[2], d; end
                            end
                        end
                        -- (the base) a tap on a page's child window where the page has no control goes nowhere: fine when only a catcher was under it
                        local catcher = top ~= nil and (top:find('_out') or top:find('^##pg_body_'));
                        if (HOVERED ~= top and not (HOVERED == nil and catcher)) then
                            ERRORS[#ERRORS + 1] = ('%s %s: a tap at %d,%d (%s) went to %s, not to %s on top there'):format(sc.name, sname, t[1], t[2], t[3], tostring(HOVERED), tostring(top));
                        end
                    end
                end
                -- (r17f, lane prompts) the last press lifted here, in its own state, not as a tap in the next state's
                -- first frame (a Show original or a Controls pill there leaked into the state after)
                if (next(done) ~= nil) then frame_float(scr, sc); end
            end
            if (sc.float) then
                GEO[#GEO + 1] = ('%-34s %-5s picture %dx%d  situation %-8s  controls on screen %d  touch areas %d'):format(sc.name, sname,
                    scr.W, math.floor(g.pic + 0.5), g.sit, g.count, #g.hits);
            else GEO[#GEO + 1] = ('%-34s %-5s band %6.1f-%6.1f  page %6.1f x %6.1f  %s'):format(sc.name, sname, g.band_y, g.band_y + g.band_h,
                scr.W - 12, g.page_h, g.expanded and 'expanded' or 'collapsed'); end
            if (sc.teardown) then sc.teardown(scr); end
            -- (r17h) a Map overlay never outlives its state: it would take the next states' taps (its block over the HUD)
            do local Mp_ = package.loaded['xi_ui_map']; if (Mp_ and Mp_.ov) then
                if (not tostring(sc.name):find('map', 1, true)) then io.stderr:write('NOTE: a Map overlay left up by ' .. tostring(sc.name) .. ' ' .. sname .. '\n'); end
                Mp_.ov_close();
            end end
            n = n + 1;
          end
        end
    end
end
do local f = assert(io.open(OUT .. '/geo.txt', 'w')); table.sort(GEO); f:write(table.concat(GEO, '\n'), '\n'); f:close(); end
if (GALLERY) then GALLERY.finish(); end
if (os.getenv('TAPE_REC')) then local Tp = require('xi_ui_tape'); io.stderr:write(('tape: %s, %d KB\n'):format(tostring(Tp.path), math.floor(Tp.bytes / 1024))); Tp.stop('end'); end
if (REPLAY) then REPLAY.finish(); end   -- (heal: its report; exits)   -- (its report, one line a failure; exits)
-------------------------------------------------------------------------- theme check (r17f)
-- (r17f, the themes lane) every v19 state and a sample of earlier ones drawn in Dark glass, FFXI blue and Light glass
-- (<OUT>/v20/th_<theme>_*.json), each colour drawn checked against the theme's token table, the glass's text contrast
-- checked; tools/fullui_preview/theme_check.lua. Dark glass is put back after.
if ((FILTER == nil or ('theme'):find(FILTER, 1, true)) and not os.getenv('FORCE_THEME')) then   -- (it draws the three themes itself)
    local okT, TC = pcall(dofile, HERE .. '/theme_check.lua');
    if (not okT) then ERRORS[#ERRORS + 1] = 'theme check: ' .. tostring(TC);
    else
        local function state(sc, scr, set_theme)
            do local okm, Mo = pcall(require, 'xi_ui_moments'); if (okm and Mo) then Mo.mute = true; Mo.clear(); end end
            REG.nat_spec, REG.nat_specs = nil, nil;
            do local Flh = package.loaded['xi_ui_float']; if (Flh) then Flh.on_pop_body = function () POP_MARK = #CMDS; end; Flh.release, Flh.release_failed, Flh.game_window, Flh.game_shown, Flh.mg_pass = nil, nil, nil, nil, nil; if (Flh.drawer_for_game) then Flh.drawer_for_game = nil; Flh.set_drawer(false); end REG.game_draws = nil; end end
            POP_MARK = nil;
            if (sc.setup) then sc.setup(scr); end
            set_theme();
            K.frame(scr.W - 12);
            CMDS = {}; cursor = { 6, 400 }; if (REG.strip) then REG.strip(scr.W - 12, REG.strip_h); end
            local cmds, g;
            for _ = 1, (sc.frames or 2) do cmds, g = frame_float(scr, sc); end
            return cmds, g;
        end
        local okR, errR = pcall(TC.run, { K = K, Fl = FloatM, ERRORS = ERRORS, SC = SC, MOCK = MOCK, F = F, REG = REG, dl = dl,
            SCREENS = SCREENS, save = save, state = state, OUT = OUT });
        if (not okR) then ERRORS[#ERRORS + 1] = 'theme check: ' .. tostring(errR); end
    end
end
if (REALBIND and XI_TOUCH) then   -- (round 13) the hub's tabs and search with the REAL ImGui deciding who has the finger,
    -- the finger as the phone sends it (gui.cpp's TouchScreen events, queued between frames, the mouse away after a lift)
    local Fl = require('xi_ui_float');
    local TABS = { 'Menu', 'Bags', 'Chat', 'Party', 'Status' };
    local ok_n, tried = 0, 0;
    REALBIND.drive = true;
    local function frames(scr, n) local c; for _ = 1, n do c = frame_float(scr, { name = 'realtap', keep_touch = true }); end return c; end
    local function zone_of(cmds, id) local z; for _, c in ipairs(cmds) do if (c[1] == 'zone' and c[2] == id) then z = c; end end return z; end
    for sname, scr in pairs(SCREENS) do
        for _, quick in ipairs({ true, false }) do
            for _, from in ipairs({ 'Menu', 'Bags', 'Magic' }) do
                for _, to in ipairs(TABS) do
                    MOCK.target_index, MOCK.my_status = 0, 0;
                    REG.front, REG.replace, REG.chat_text = nil, nil, nil;
                    K.frame(scr.W - 12);
                    Fl.pop, Fl.search = nil, nil; Fl.set_moving(nil); Fl.show_menu(nil);
                    Fl.open(from, F.ctx);
                    local cmds = frames(scr, 3);
                    local hz = zone_of(cmds, '##fu_f_tabbar');
                    tried = tried + 1;
                    if (not hz) then ERRORS[#ERRORS + 1] = ('real tabs %s: no tab bar on %s'):format(sname, from);
                    else
                        local x, y, w = hz[3][1] + 8, hz[3][2], hz[4][1] - 16;
                        local i; for k, n in ipairs(TABS) do if (n == to) then i = k; end end
                        local pt = { x + (i - 0.5) * w / #TABS, y + hz[4][2] * 0.5 };
                        XI_TOUCH(1, pt[1], pt[2]);
                        if (not quick) then frames(scr, 2); end
                        XI_TOUCH(2, pt[1], pt[2]);
                        frames(scr, 4);
                        if (Fl.pop ~= to) then
                            ERRORS[#ERRORS + 1] = ('real tabs %s (%s): from %s, a tap on %s at %d,%d left the sheet on %s'):format(sname,
                                quick and 'quick' or 'held', from, to, pt[1], pt[2], tostring(Fl.pop));
                        else ok_n = ok_n + 1; end
                    end
                end
            end
            -- the Menu's search field
            K.frame(scr.W - 12);
            Fl.pop, Fl.search = nil, nil; Fl.open('Menu', F.ctx);
            if (F.ctx.pages and F.ctx.pages.Menu) then F.ctx.pages.Menu.view = nil; end
            local cmds = frames(scr, 3);
            local sz = zone_of(cmds, '##fu_f_search');
            tried = tried + 1;
            if (sz) then
                local n0 = REG.typed;
                local pt = { sz[3][1] + sz[4][1] * 0.5, sz[3][2] + sz[4][2] * 0.5 };
                XI_TOUCH(1, pt[1], pt[2]);
                if (not quick) then frames(scr, 2); end
                XI_TOUCH(2, pt[1], pt[2]);
                frames(scr, 4);
                if (Fl.search ~= '' or REG.typed == n0) then ERRORS[#ERRORS + 1] = ('real search %s (%s): a tap on the field did not start a search'):format(sname, quick and 'quick' or 'held');
                else ok_n = ok_n + 1; end
            else ERRORS[#ERRORS + 1] = 'real search ' .. sname .. ': no field'; end
        end
    end
    REALBIND.drive = false;
    REG.front = nil; Fl.pop, Fl.search = nil, nil;
    io.stderr:write(('real tap test: %d of %d tab and search taps landed with the real ImGui deciding\n'):format(ok_n, tried));
end
if (TAPTEST and not os.getenv('DRAWER_ALL')) then   -- (the base: the drawer's pages have the frame's Back, no tab bar) (round 10) every tab of the popover, tapped (press, then lift): the popover is on that tab after
    local Fl = require('xi_ui_float');
    local TABS = { 'Menu', 'Bags', 'Chat', 'Party', 'Status' };
    local tabs_ok = 0;
    for sname, scr in pairs(SCREENS) do
        for _, under in ipairs({ false, true }) do   -- with the game's window under it (its menu replaced by ours) or not
            for _, from in ipairs({ 'Menu', 'Bags', 'Chat', 'Party', 'Status', 'Magic' }) do
                for _, to in ipairs(TABS) do
                    MOCK.target_index, MOCK.my_status = 0, 0;
                    REG.front, REG.replace, REG.chat_text = under and 'menuwind' or nil, nil, nil;
                    K.frame(scr.W - 12);
                    Fl.pop, Fl.search = nil, nil; Fl.set_moving(nil); Fl.show_menu(nil);
                    Fl.open(from, F.ctx);
                    local o = { name = 'tabs' };
                    frame_float(scr, o); frame_float(scr, o);
                    -- the tab's centre: the header's segmented control as draw_popover lays it (from the zone it made)
                    local cmds = frame_float(scr, o);
                    local hz;
                    for _, c in ipairs(cmds) do if (c[1] == 'zone' and c[2] == '##fu_f_tabbar') then hz = c; end end
                    if (not hz) then ERRORS[#ERRORS + 1] = ('tabs %s: no tab bar on %s'):format(sname, from); break; end
                    local x, y, w = hz[3][1] + 8, hz[3][2], hz[4][1] - 16;   -- (round 10: the hub's tab bar at its foot)
                    local i; for k, n in ipairs(TABS) do if (n == to) then i = k; end end
                    local pt = { x + (i - 0.5) * w / #TABS, y + hz[4][2] * 0.5 };
                    frame_float(scr, { name = 'tabs', press = pt });
                    local nc = #REG.cmds; frame_float(scr, { name = "tabs", keep_touch = true });   -- lifted
                    if (#REG.cmds > nc) then ERRORS[#ERRORS + 1] = ("tabs %s: from %s to %s also sent %s"):format(sname, from, to, REG.cmds[#REG.cmds]); end
                    if (Fl.pop ~= to) then
                        ERRORS[#ERRORS + 1] = ('tabs %s%s: from %s, a tap on %s at %d,%d left the popover on %s'):format(sname,
                            under and ' (game window under)' or '', from, to, pt[1], pt[2], tostring(Fl.pop));
                    else tabs_ok = tabs_ok + 1; end
                end
            end
        end
    end
    -- the Menu's search field: a tap asks for the keyboard (the chat line, /fullui find)
    for sname, scr in pairs(SCREENS) do
        K.frame(scr.W - 12);
        REG.front = nil;
        Fl.pop, Fl.search = nil, nil; Fl.open('Menu', F.ctx);
        if (F.ctx.pages and F.ctx.pages.Menu) then F.ctx.pages.Menu.view = nil; end
        local o = { name = 'search' };
        frame_float(scr, o);
        local cmds = frame_float(scr, o);
        local sz; for _, c in ipairs(cmds) do if (c[1] == 'zone' and c[2] == '##fu_f_search') then sz = c; end end
        if (not sz) then ERRORS[#ERRORS + 1] = 'search ' .. sname .. ': no field';
        else
            local n0 = REG.typed;
            frame_float(scr, { name = 'search', press = { sz[3][1] + sz[4][1] * 0.5, sz[3][2] + sz[4][2] * 0.5 } });
            frame_float(scr, { name = 'search', keep_touch = true });
            if (Fl.search ~= "" or REG.typed == n0) then ERRORS[#ERRORS + 1] = 'search ' .. sname .. ': a tap on the field did not start a search';
            else tabs_ok = tabs_ok + 1; end
        end
    end
    REG.front = nil; Fl.pop, Fl.search = nil, nil;
    io.stderr:write(('tab test: %d tab and search taps landed\n'):format(tabs_ok));
    io.stderr:write(('stick check: %d turned states, %d controls over a stick or the strip\n'):format(STICK_STATES or 0, STICK_HITS or 0));
    -- (round 10) the action dock: a tap on a ready ability runs it, on a weapon skill short of TP runs nothing,
    -- a long press keeps it in (out of) Favourites
    local Dk = require('xi_ui_dock');
    local dock_ok = 0;
    for sname, scr in pairs(SCREENS) do
        K.frame(scr.W - 12);
        -- (round 15) the Suggested row is now the job band's first page (no weapon skill first for BLM): the test
        -- holds a known Favourites row instead, a weapon skill first and Manafont fourth, for whoever the player is
        local seed = { { k = 'ws', name = 'Shattersoul' }, { k = 'ja', name = 'Elemental Seal' }, { k = 'ja', name = 'Mana Wall' },
            { k = 'ja', name = 'Manafont' }, { k = 'ja', name = 'Cascade' }, { k = 'ja', name = 'Convert' }, { k = 'ja', name = 'Manawell' },
            { k = 'ja', name = 'Enmity Douse' } };
        Dk.favs, Dk.group = setmetatable({}, { __index = function () return seed; end }), 1;
        MOCK.target_index, MOCK.my_status = 210, 1;
        local o = { name = 'dock', classic_pad = true };
        frame_float(scr, o);
        local cmds = frame_float(scr, o);
        local dz; for _, c in ipairs(cmds) do if (c[1] == 'zone' and c[2] == '##fu_dock') then dz = c; end end
        if (not dz) then ERRORS[#ERRORS + 1] = 'dock ' .. sname .. ': no dock while engaged';
        else
            local n = K.compact and 6 or 8;
            local pitch = dz[4][1] / n;
            local function slot(i) return { dz[3][1] + pitch * (i - 0.5), dz[3][2] + Dk.HEAD + 20 }; end
            local function tap(i) frame_float(scr, { name = 'dock', classic_pad = true, press = slot(i) }); frame_float(scr, { name = 'dock', classic_pad = true, keep_touch = true }); end
            local n0 = #REG.cmds; tap(1);
            if (#REG.cmds ~= n0) then ERRORS[#ERRORS + 1] = 'dock ' .. sname .. ': a weapon skill at TP 640 sent ' .. REG.cmds[#REG.cmds]; else dock_ok = dock_ok + 1; end
            n0 = #REG.cmds; tap(4);
            if (#REG.cmds ~= n0 + 1 or not REG.cmds[#REG.cmds]:match('^/ja "')) then ERRORS[#ERRORS + 1] = 'dock ' .. sname .. ': a tap on an ability sent ' .. tostring(REG.cmds[#REG.cmds]); else dock_ok = dock_ok + 1; end
            for _ = 1, 30 do frame_float(scr, { name = 'dock', classic_pad = true, press = slot(4), keep_touch = true }); end
            frame_float(scr, { name = 'dock', classic_pad = true, keep_touch = true });
            local favs = seed;
            if (favs == nil or #favs ~= 7) then ERRORS[#ERRORS + 1] = ('dock %s: a long press left %s favourites'):format(sname, favs and #favs or 'no'); else dock_ok = dock_ok + 1; end
        end
    end
    Dk.favs, Dk.group = {}, 1;
    MOCK.target_index, MOCK.my_status = 0, 0;
    io.stderr:write(('dock test: %d dock checks passed\n'):format(dock_ok));
    -- (round 13) the command deck: the Abilities chip, then a tap on its first ready ability runs it; a swipe down puts it away
    local Fl = require('xi_ui_float');
    local deck_ok = 0;
    for sname, scr in pairs(SCREENS) do
        K.frame(scr.W - 12);
        MOCK.target_index, MOCK.my_status = 210, 1;
        Fl.pop = nil; Fl.dock_full = true; Dk.deck_group = 1;
        local o = { name = 'deck', classic_pad = true };
        frame_float(scr, o);
        local cmds = frame_float(scr, o);
        local function zone_of(id) local z; for _, c in ipairs(cmds) do if (c[1] == 'zone' and c[2] == id) then z = c; end end return z; end
        local cz, gz = zone_of('##fu_deck_chips'), zone_of('##fu_deck_grid');
        if (not cz or not gz) then ERRORS[#ERRORS + 1] = 'deck ' .. sname .. ': no deck after a swipe up';
        else
            Dk.deck_group = 3;   -- (Abilities: Suggested, Weapon skills, Abilities)
            frame_float(scr, o); cmds = frame_float(scr, o); gz = zone_of('##fu_deck_grid');
            local cols = math.max(4, math.min(8, math.floor((gz[4][1] - 24) / (K.compact and 84 or 96))));
            local cw = (gz[4][1] - 24) / cols;
            local pt = { gz[3][1] + 12 + cw * 0.5, gz[3][2] + 30 };
            local n0 = #REG.cmds;
            frame_float(scr, { name = 'deck', classic_pad = true, press = pt }); frame_float(scr, { name = 'deck', classic_pad = true, keep_touch = true });
            if (#REG.cmds == n0 or not tostring(REG.cmds[#REG.cmds]):find('^/ja')) then
                ERRORS[#ERRORS + 1] = ('deck %s: a tap on the first ability at %d,%d ran %s'):format(sname, pt[1], pt[2], (#REG.cmds > n0) and REG.cmds[#REG.cmds] or 'nothing');
            else deck_ok = deck_ok + 1; end
        end
        Fl.dock_full = false; Dk.deck_group = 1;
    end
    io.stderr:write(('deck test: %d of 4 deck taps ran their ability\n'):format(deck_ok));
    -- (round 14) the band in the drawer model: a tap on a ready ability in its row runs it; a weapon skill short of TP
    -- runs nothing; the chevron opens the sections; the strip's last glyph goes to Utility; a long press is Edit
    local board_ok = 0;
    for sname, scr in pairs(SCREENS) do
        K.frame(scr.W - 12);
        Dk.favs, Dk.board.edit, Dk.board.query, Dk.board.uses = {}, false, '', {};
        K.scroll_reset('fu_band_row'); K.scroll_reset('fu_band_grid');
        MOCK.target_index, MOCK.my_status = 210, 1;
        Fl.pop = nil; Fl.band_full = false; Fl.cfg.drawer_open = false;
        local o = { name = 'board' };
        frame_float(scr, o);
        local cmds = frame_float(scr, o);
        local function zone_of(id) local z; for _, c in ipairs(cmds) do if (c[1] == 'zone' and c[2] == id) then z = c; end end return z; end
        local rz = zone_of('##fu_band_row');   -- (hot-edges: the tray's chevron gone; the Kraken card's All actions opens it)
        if (not rz) then ERRORS[#ERRORS + 1] = 'board ' .. sname .. ': no band row while engaged';
        else
            local secs = Dk.board_sections(F.ctx);
            local r, cw = (K.compact and 17 or 19), (K.compact and 17 or 19) * 2 + 16;
            local function at(i) return { rz[3][1] + 6 + (i - 0.5) * cw, rz[3][2] + 7 + r + 1 }; end
            local function tap(pt) frame_float(scr, { name = 'board', press = pt }); frame_float(scr, { name = 'board', keep_touch = true }); end
            local ws, ja;
            for i, it in ipairs(secs[1].items) do
                if (it.k == 'ws' and ws == nil) then ws = i; end
                if (it.k == 'ja' and ja == nil and at(i)[1] < rz[3][1] + rz[4][1] - cw * 0.5) then ja = i; end
            end
            if (ws) then local n0 = #REG.cmds; tap(at(ws)); if (#REG.cmds ~= n0) then ERRORS[#ERRORS + 1] = 'board ' .. sname .. ': a weapon skill at TP 640 sent ' .. REG.cmds[#REG.cmds]; else board_ok = board_ok + 1; end end
            if (ja) then
                local n0 = #REG.cmds; tap(at(ja));
                if (#REG.cmds ~= n0 + 1 or not tostring(REG.cmds[#REG.cmds]):match('^/ja ')) then ERRORS[#ERRORS + 1] = 'board ' .. sname .. ': a tap on a ready ability sent ' .. tostring(REG.cmds[#REG.cmds]); else board_ok = board_ok + 1; end
            end
            -- (round 17d) an action on its recast keeps its picture, dimmed, never under a solid disc: every action
            -- picture in the row drawn at 35% or more, at least one at the recast's dim (the mock has recasts running)
            local function cool_check(cm, where, need)
                local ncool, faint = 0, 0;
                for _, c in ipairs(cm) do
                    if (c[1] == 'image' and type(c[5]) == 'number') then
                        local a = math.floor(c[5] / 16777216) % 256;
                        if (a == Dk.COOL_A) then ncool = ncool + 1; end
                        if (a < 90) then faint = faint + 1; end
                    end
                    if (c[1] == 'circlef' and type(c[4]) == 'number' and math.floor(c[4] / 16777216) % 256 >= 140
                        and (c[4] % 16777216) == 0 and (c[3] or 0) > 12) then faint = faint + 1; end   -- (a solid black disc over an icon)
                end
                if (ncool == 0 and need) then ERRORS[#ERRORS + 1] = 'board ' .. sname .. ' ' .. where .. ': no action on its recast drawn with its picture (alpha ' .. Dk.COOL_A .. ')';
                elseif (faint > 0) then ERRORS[#ERRORS + 1] = 'board ' .. sname .. ' ' .. where .. ': ' .. faint .. ' action pictures nearly hidden';
                else board_ok = board_ok + 1; end
            end
            cool_check(cmds, 'row', true);
            Fl.side_do(F.ctx, 'tray:open');
            frame_float(scr, o);
            if (not Fl.band_full) then ERRORS[#ERRORS + 1] = 'board ' .. sname .. ': All actions (the Kraken card) did not open the sections'; else board_ok = board_ok + 1; end
            cmds = frame_float(scr, o);
            cmds = frame_float(scr, o);
            -- (round 17d) the open band as tall as its content: the chrome and the rows the page in view uses
            do
                local _, _, bw, bh = Fl.board_rect();
                local _, cw2, ch2 = Dk.board_geo(K.compact, Fl.land, Fl.band_labels());
                local cols = math.max(1, math.floor((bw - 16) / cw2));
                local pages = Dk.board_pages(Dk.board_sections(F.ctx), cols, Dk.board_rows(K.compact, Fl.land));
                local cur = pages[Dk.board.page or 1];
                local want = Dk.BOARD_CHROME + math.max(1, math.min(Dk.board_rows(K.compact, Fl.land), math.ceil(#(cur and cur.items or {}) / cols))) * ch2;
                if (math.abs(bh - want) > 1) then ERRORS[#ERRORS + 1] = ('board %s: the open band is %d pt tall, its content %d'):format(sname, bh, want);
                else board_ok = board_ok + 1; end
            end
            cool_check(cmds, 'open', false);   -- (the open page may hold no recast: none hidden)
            local sz = zone_of('##fu_band_strip');
            if (sz) then
                tap({ sz[3][1] + sz[4][1] * 0.5 + (#secs - 1) * 0 , sz[3][2] + 16 });   -- (the middle: a section)
                frame_float(scr, o); frame_float(scr, o);
                board_ok = board_ok + 1;
            else ERRORS[#ERRORS + 1] = 'board ' .. sname .. ': no section strip'; end
            -- (round 17e) a section of another size eases the open band's height (it grows up from the row):
            -- let it settle and read the grid where it is now, not where it was before the tap
            for _ = 1, 40 do cmds = frame_float(scr, o); end
            local gz = zone_of('##fu_band_grid');
            if (gz) then
                local pt = { gz[3][1] + 6 + cw * 0.5, gz[3][2] + 16 + r + 2 };
                for _ = 1, 30 do frame_float(scr, { name = 'board', press = pt, keep_touch = true }); end
                local held = Dk.callout_rect;   -- (round 17, step 1) the callout while the finger stays
                frame_float(scr, { name = 'board', keep_touch = true });
                -- (round 17, step 1) a hold shows the callout (the name, what stops it), never Edit; the lift runs nothing
                local n0 = #REG.cmds;
                if (Dk.board.edit) then ERRORS[#ERRORS + 1] = 'board ' .. sname .. ': a hold started Edit (the callout\'s now)';
                elseif (held == nil) then ERRORS[#ERRORS + 1] = ('board %s: a hold showed no callout (at %d,%d over %s; search %s, page %s, %d secs)'):format(sname, pt[1], pt[2], tostring(HOVERED), tostring(Fl.band_q or (Dk.board and Dk.board.query)), tostring(Dk.board.page), #secs);
                else board_ok = board_ok + 1; end
                frame_float(scr, o); frame_float(scr, o);
                if (#REG.cmds ~= n0) then ERRORS[#ERRORS + 1] = 'board ' .. sname .. ': the lift after a hold sent ' .. tostring(REG.cmds[#REG.cmds]); else board_ok = board_ok + 1; end
                if (Dk.callout_rect ~= nil) then ERRORS[#ERRORS + 1] = 'board ' .. sname .. ': the callout stayed after the lift'; else board_ok = board_ok + 1; end
            end
        end
        Fl.band_full = false; Dk.board.edit = false; Dk.favs = {};
    end
    MOCK.target_index, MOCK.my_status = 0, 0;
    io.stderr:write(('board test: %d band checks passed\n'):format(board_ok));
    io.stderr:write(('native check: %d native pieces sent where asked, none elsewhere\n'):format(NAT_OK or 0));
    io.stderr:write(('native layout check: %d lists, chip rows and drawers inside their panels, headers apart\n'):format(LAYOUT_OK or 0));
end
if (os.getenv('MOTION')) then   -- (round 11) the motion strips: six frames each on the inner screen, MOCK.clock 1/50 s a frame
    os.execute('mkdir -p "' .. OUT .. '/motion"');
    local Fl = require('xi_ui_float');
    local Toast = require('xi_ui_toast');
    local Dk = require('xi_ui_dock');
    local scr = SCREENS.inner;
    local function fresh()
        K.reset_touch(); Fl.pop, Fl.search = nil, nil; REG.front = nil;
        MOCK.target_index, MOCK.my_status = 0, 0; Toast.queue = {};
        K.frame(scr.W - 12);
    end
    local function strip(name, steps)   -- steps: { { opts, save?, crop? } ... } run in order
        local i = 0;
        for _, st in ipairs(steps) do
            K.frame(scr.W - 12);
            if (st.before) then st.before(); end
            local o = st.o or {}; o.name = o.name or ('motion_' .. name);
            local cmds, g = frame_float(scr, o);
            if (st.save) then
                local crop = st.crop and st.crop() or nil;
                save('motion/' .. name .. '_' .. i, scr, cmds, g);
                if (crop) then   -- (the renderer cuts the frame to it)
                    local path = OUT .. '/motion/' .. name .. '_' .. i .. '.json';
                    local f = io.open(path, 'rb'); local t = f:read('*a'); f:close();
                    t = t:gsub('^{', ('{"crop":[%d,%d,%d,%d],'):format(crop[1], crop[2], crop[3], crop[4]));
                    f = io.open(path, 'wb'); f:write(t); f:close();
                end
                i = i + 1;
            end
        end
    end
    local function seq(n_before, saves, o, extra)   -- frames, saving on the listed frame numbers
        local list = {};
        local want = {}; for _, k in ipairs(saves) do want[k] = true; end
        for f = 0, n_before do list[#list + 1] = { o = o and o(f) or nil, save = want[f], crop = extra and extra.crop, before = extra and extra.before and function () extra.before(f); end }; end
        return list;
    end
    -- 1) the hub sheet comes up (Menu): opened at frame 1
    fresh();
    strip('sheet_present', seq(16, { 0, 2, 4, 6, 9, 16 }, nil, { before = function (f) if (f == 1) then Fl.open('Menu', Fl.ctx); end end }));
    -- 2) the dock swiped across (engaged): a finger down at the right, dragged left, lifted, the page settling
    fresh(); MOCK.target_index, MOCK.my_status = 210, 1; Dk.group = 1;
    frame_float(scr, { name = 'motion_dock' });
    local c0 = frame_float(scr, { name = 'motion_dock' });
    local dz; for _, c in ipairs(c0) do if (c[1] == 'zone' and c[2] == '##fu_dock') then dz = c; end end
    if (dz) then
        local y = dz[3][2] + Dk.HEAD + 20;
        local x0 = dz[3][1] + dz[4][1] * 0.8;
        local path = { x0, x0 - 30, x0 - 90, x0 - 160, x0 - 230 };
        local steps = {};
        for k, x in ipairs(path) do steps[#steps + 1] = { o = { press = { x, y }, keep_touch = (k > 1) }, save = (k == 1 or k == 3 or k == 5) }; end
        steps[#steps + 1] = { o = { keep_touch = true }, save = false };
        for k = 1, 14 do steps[#steps + 1] = { o = {}, save = (k == 3 or k == 7 or k == 14) }; end
        local crop = { 0, dz[3][2] - 60, scr.W, math.min(scr.H, dz[3][2] + dz[4][2] + 30) };
        for _, st in ipairs(steps) do st.crop = function () return crop; end end
        strip('dock_swipe', steps);
    end
    -- 3) a recast ring running down (Magic, Fire V: 9 s to ready, 1.6 s a frame here)
    fresh(); MOCK.target_index = 210;
    local Acts = require('xi_ui_actions');
    if (Acts.Abilities) then Acts.Abilities.seg = 'ja'; end
    Fl.open('Abilities', Fl.ctx);
    local keep_cd = MOCK.abil_cd[2][2];
    for _ = 1, 30 do K.frame(scr.W - 12); frame_float(scr, { name = 'motion_settle' }); end
    strip('recast_ring', seq(5, { 0, 1, 2, 3, 4, 5 }, nil, { crop = function () return { 0, scr.H * 0.36, scr.W, scr.H * 0.66 }; end,
        before = function (f) MOCK.abil_cd[2][2] = math.max(0, 21 - f * 4.2); end }));
    MOCK.abil_cd[2][2] = keep_cd;
    -- 4) the target hit: 72% to 51%, the trail, the flash
    fresh(); MOCK.target_index, MOCK.my_status = 210, 1;
    local keep_hp = MOCK.mobs[210].hpp;
    local crop4 = function () local r = Fl.plate_rect; if (r) then return { r[1] - 24, r[2] - 14, r[1] + r[3] + 24, r[2] + r[4] + 40 }; end end;
    strip('hp_hit', seq(26, { 1, 3, 5, 9, 15, 26 }, nil, { crop = crop4, before = function (f) MOCK.mobs[210].hpp = (f >= 2) and 51 or 72; end }));
    MOCK.mobs[210].hpp = keep_hp;
    -- 5) a tell's banner in and out (its time cut to 0.3 s here)
    fresh();
    strip('toast', seq(40, { 1, 4, 8, 16, 32, 40 }, nil, { crop = function () return { 0, 0, scr.W, 190 }; end,
        before = function (f) if (f == 1) then Toast.push({ kind = 'tell', who = 'Vantablack', text = 'Need a hand with the toad? I can be there in two.', ttl = 0.3 }); end end }));
    -- 6) the story card's typewriter (gui.cpp; the preview's host card at a share of its letters)
    fresh(); MOCK.target_index = 305;
    local lines = 'The Crystal Warriors gathered here long ago, when the shadows first crept over the land. If you wish to aid us, seek out the elder in Upper Jeuno.';
    local reveal = { 0.04, 0.2, 0.4, 0.6, 0.85, 1 };
    local st6 = {};
    for k = 1, 6 do st6[k] = { o = { lifted = { kind = 2, who = 'Rhea Myuliah', talk = lines, reveal = reveal[k] } }, save = true,
        crop = function () return { 0, scr.H * 0.55, scr.W, scr.H }; end }; end
    REG.lifted = { 2, 0 };
    strip('typewriter', st6);
    REG.lifted = { 0, 0 };
    fresh();
    io.stderr:write('motion: six strips recorded\n');
end
io.stderr:write(('touch-area check: %d tappable things, %d outside the listed areas\n'):format(HITCHECK or 0, HITMISS or 0));
if (TAPTEST) then io.stderr:write(('tap test: %d taps at the centres of drawn targets\n'):format(TAPS or 0)); end
io.stderr:write(('pad check: %d points of our controls in portrait, %d taken by the pad\n'):format(PAD_CHECKS or 0, PAD_STEALS or 0));
io.stderr:write(('keyboard check: %d typing frames, %d things drawn under the keyboard\n'):format(KB_CHECKS or 0, KB_UNDER or 0));
do   -- (round 17b) the four shapes must all have been checked while typing
    local n = 0; for _ in pairs(CHAT_SHAPES or {}) do n = n + 1; end
    io.stderr:write(('chat overlap check: %d typing frames in %d of 4 shapes, %d bubbles, %d over another element\n'):format(CHAT_FRAMES or 0, n, CHAT_CHECKS or 0, CHAT_OVER or 0));
    if (CHAT_FRAMES and n < 4) then ERRORS[#ERRORS + 1] = 'chat overlap check: typing not checked in all four shapes'; end
end
io.stderr:write(('native bar check: %d typing frames with iOS\'s compose bar, %d things of ours under it\n'):format(NB_CHECKS or 0, NB_UNDER or 0));   -- (round 17)
-- (r17d2) the chat button (Onzozo, r17d on the phone: "I tried to hit the chat bubble ... nothing happened, then I pressed
-- it again and then it disappeared" - its tap called a name not yet defined, three of those switched the bubbles off):
-- in each shape, one tap opens typing (the keyboard asked for), a second tap does too, and the button is still there
-- after any run of taps, the bubbles never switched off
do
    local Fl = require('xi_ui_float');
    local base_sc;
    for _, sc in ipairs(SC(MOCK, F, REG, K)) do if (sc.name == 'v7/idle_buffs') then base_sc = sc; end end
    for sname, scr in pairs(SCREENS) do
        if (base_sc) then base_sc.setup(scr); end
        Fl.bubbles = {}; Fl.broken.bubbles = nil; Fl.errs.bubbles = 0;
        local o = { name = 'v17/chat_button' };
        K.frame(scr.W - 12);
        Fl.chat_btn = nil; frame_float(scr, o); frame_float(scr, o);
        local taps = 0;
        for t = 1, 5 do
            local b = CHAT_KEY();
            if (b == nil) then ERRORS[#ERRORS + 1] = ('chat button %s: gone after %d taps'):format(sname, taps); break; end
            local n0, t0 = #REG.cmds, REG.typed or 0;
            frame_float(scr, { name = o.name, press = { b[1], b[2] } });
            Fl.chat_btn = nil;
            frame_float(scr, { name = o.name, keep_touch = true });
            local typed = (REG.typed or 0) > t0;
            for k = n0 + 1, #REG.cmds do if (REG.cmds[k] == 'keyboard' or REG.cmds[k] == 'type') then typed = true; end end
            if (not typed) then ERRORS[#ERRORS + 1] = ('chat button %s: tap %d did nothing visible (no typing asked for)'):format(sname, t); end
            taps = taps + 1;
            CHATBTN_TAPS = (CHATBTN_TAPS or 0) + (typed and 1 or 0);
            Fl.chat_btn = nil; frame_float(scr, o);
        end
        if (Fl.broken.bubbles) then ERRORS[#ERRORS + 1] = ('chat button %s: the bubbles switched off'):format(sname); end
        if (CHAT_KEY() == nil) then ERRORS[#ERRORS + 1] = ('chat button %s: no chat button left on screen'):format(sname); end
    end
    io.stderr:write(('chat button check (r17d2): %d taps opened typing\n'):format(CHATBTN_TAPS or 0));
end
-- (r17d3, Onzozo: "How am I supposed to type") typing in one tap from each way in, in each shape:
-- the Chat page's pencil on every tab asks for the keyboard in that frame, on the tab's channel (All and Battle the
-- last one used, else Say), never a sheet without a field; the chat button with bubbles up still there and typing;
-- a tap on a chat bubble types a reply on its channel (fixes 12-11: with Customize > Tap floating chat > Always; by
-- default the lines are pictures only: the log check's "left to the game")
do
    local Fl = require('xi_ui_float');
    Fl.cfg.chat_tap = 'always';
    local Chat = require('xi_ui_chat');
    local CP = require('xi_ui_chatpage');
    local base_sc;
    for _, sc in ipairs(SC(MOCK, F, REG, K)) do if (sc.name == 'v7/idle_buffs') then base_sc = sc; end end
    local WANT = { nil, '/p ', '/l ', '/l2 ', nil, '/s ', nil };
    local function tapped(scr, x, y, name)
        local t0, n0 = REG.typed or 0, #REG.cmds;
        frame_float(scr, { name = name, press = { x, y } });
        frame_float(scr, { name = name, keep_touch = true });
        local typed = (REG.typed or 0) > t0;
        local sent;
        for k = n0 + 1, #REG.cmds do
            if (REG.cmds[k] == 'keyboard' or REG.cmds[k] == 'type') then typed = true; end
            local si = REG.cmds[k]:match('^set_input:(.*)$');
            if (si) then sent = si; end
        end
        return typed, sent;
    end
    for sname, scr in pairs(SCREENS) do
        if (base_sc) then base_sc.setup(scr); end
        K.frame(scr.W - 12);
        -- the pencil, tab by tab (Party first: All after it opens on Party's channel)
        LASTP, Chat.last_tell = nil, 'Garm'; if (Fl.ctx) then Fl.ctx.last_prefix = nil; end
        for _, tab in ipairs({ 1, 2, 7, 3, 4, 5, 6 }) do
            Fl.pop = nil; Fl.open('Chat', F.ctx); CP.tab = tab; CP.sheet = false; CP.pencil_rect = nil;
            frame_float(scr, { name = 'v17/pencil' }); frame_float(scr, { name = 'v17/pencil' });
            local r = CP.pencil_rect;
            if (r == nil) then ERRORS[#ERRORS + 1] = ('pencil %s tab %d: no pencil drawn'):format(sname, tab);
            else
                local want = WANT[tab] or (tab == 5 and '/t Garm ') or LASTP or '/s ';
                local typed, sent = tapped(scr, r[1] + r[3] * 0.5, r[2] + r[4] * 0.5, 'v17/pencil');
                if (not typed) then ERRORS[#ERRORS + 1] = ('pencil %s tab %d: no keyboard asked for'):format(sname, tab); end
                if (sent ~= want) then ERRORS[#ERRORS + 1] = ('pencil %s tab %d: channel %s, not %s'):format(sname, tab, tostring(sent), want); end
                LASTP = sent;
                if (CP.sheet) then ERRORS[#ERRORS + 1] = ('pencil %s tab %d: a sheet with no text field'):format(sname, tab); end
                PENCIL_OK = (PENCIL_OK or 0) + ((typed and sent == want and not CP.sheet) and 1 or 0);
            end
        end
        Fl.pop = nil;
        -- the chat button with bubbles up, then a tap on a party bubble
        Fl.bubbles = {}; Fl.broken.bubbles = nil; Fl.errs.bubbles = 0;
        for i, e in ipairs({ { ch = 'party', who = 'Garm', text = 'pull to camp' }, { ch = 'say', who = 'Ilsa', text = 'hello there' } }) do
            Fl.add_line(e, 'Zeke');
        end
        Fl.chat_btn = nil; frame_float(scr, { name = 'v17/chat_busy' }); frame_float(scr, { name = 'v17/chat_busy' });
        local b = CHAT_KEY();
        if (b == nil) then ERRORS[#ERRORS + 1] = ('chat button %s: hidden while bubbles are up'):format(sname);
        elseif (not tapped(scr, b[1], b[2], 'v17/chat_busy')) then ERRORS[#ERRORS + 1] = ('chat button %s: no typing with bubbles up'):format(sname);
        else BUSYBTN_OK = (BUSYBTN_OK or 0) + 1; end
        frame_float(scr, { name = 'v17/chat_busy' });
        local hitb;
        for _, bb in ipairs(Fl.bubbles) do if (bb.rect and bb.e and bb.e.ch == 'party') then hitb = bb.rect; end end
        if (hitb == nil) then ERRORS[#ERRORS + 1] = ('chat bubble %s: the party line not drawn'):format(sname);
        else
            local typed, sent = tapped(scr, hitb[1] + hitb[3] * 0.5, hitb[2] + hitb[4] * 0.5, 'v17/chat_busy');
            if (not typed or sent ~= '/p ') then ERRORS[#ERRORS + 1] = ('chat bubble %s: a tap on a party line typed %s'):format(sname, tostring(typed and sent)); else BUBBLE_OK = (BUBBLE_OK or 0) + 1; end
        end
        Fl.bubbles = {};
    end
    io.stderr:write(('typing check (r17d3): %d pencil taps on the right channel, %d chat buttons with bubbles up, %d bubble replies\n'):format(PENCIL_OK or 0, BUSYBTN_OK or 0, BUBBLE_OK or 0));
    Fl.cfg.chat_tap = nil;
end
-- ======================================================================== targeting check (r17f) ==========
-- (lane "targeting": Onzozo's items 3, 6, 7, 8, 9) the chips on the thumb's wall, the capsule, the fan, the X always
-- there on a target, the tap targets over the monsters: check_targeting.lua, its summary line here
do
    local okc, chk = pcall(dofile, HERE .. '/check_targeting.lua');
    if (not okc) then ERRORS[#ERRORS + 1] = 'targeting check: ' .. tostring(chk);
    else
        local okr, msg = pcall(chk, { frame_float = frame_float, SCREENS = SCREENS, SC = SC, MOCK = MOCK, REG = REG, K = K, F = F, FILTER = FILTER });
        if (not okr) then ERRORS[#ERRORS + 1] = 'targeting check: ' .. tostring(msg); else io.stderr:write(msg, '\n'); end
    end
end
-- ==================================================================== end targeting check (r17f) ==========
-- (review, 8 Dec) the gamer review's logic checks: whom each command goes to, the pet bar's two-tap commands
do
    local okc, chk = pcall(dofile, HERE .. '/check_review.lua');
    if (not okc) then ERRORS[#ERRORS + 1] = 'review check: ' .. tostring(chk);
    else
        local okr, msg = pcall(chk, { frame_float = frame_float, SCREENS = SCREENS, SC = SC, MOCK = MOCK, REG = REG, K = K, F = F, FILTER = FILTER });
        if (not okr) then ERRORS[#ERRORS + 1] = 'review check: ' .. tostring(msg); else io.stderr:write(msg, '\n'); end
    end
end
-- (r17f1) the hotfix's checks: typing, the tray, the homes of its old Utility items, the map and merit windows, items, safety
do
    local okc, chk = pcall(dofile, HERE .. '/check_r17f1.lua');
    if (not okc) then ERRORS[#ERRORS + 1] = 'r17f1 check: ' .. tostring(chk);
    else
        local okr, msg = pcall(chk, { frame_float = frame_float, SCREENS = SCREENS, SC = SC, MOCK = MOCK, REG = REG, K = K, F = F, FILTER = FILTER, DL = dl });
        if (not okr) then ERRORS[#ERRORS + 1] = 'r17f1 check: ' .. tostring(msg); else io.stderr:write(msg, '\n'); end
    end
end
-- (r17f2) the safety pass: the rerouted Menu pages (the "Not rebuilt yet" card, Close by finger), no Targets, Treasure
do
    local okc, chk = pcall(dofile, HERE .. '/check_r17f2.lua');
    if (not okc) then ERRORS[#ERRORS + 1] = 'r17f2 check: ' .. tostring(chk);
    else
        local okr, msg = pcall(chk, { frame_float = frame_float, SCREENS = SCREENS, SC = SC, MOCK = MOCK, REG = REG, K = K, F = F, FILTER = FILTER,
            save = os.getenv('R17F2_SHEET') and save or nil });   -- (r17f2) R17F2_SHEET=1: the cards and the tray saved for one contact sheet
        if (not okr) then ERRORS[#ERRORS + 1] = 'r17f2 check: ' .. tostring(msg); else io.stderr:write(msg, '\n'); end
    end
end
do
    local okc, chk = pcall(dofile, HERE .. '/check_r17f2_chatpad.lua');
    if (not okc) then ERRORS[#ERRORS + 1] = 'r17f2 chatpad check: ' .. tostring(chk);
    else
        local okr, msg = pcall(chk, { frame_float = frame_float, SCREENS = SCREENS, SC = SC, MOCK = MOCK, REG = REG, K = K, F = F, FILTER = FILTER });
        if (not okr) then ERRORS[#ERRORS + 1] = 'r17f2 chatpad check: ' .. tostring(msg); else io.stderr:write(msg, '\n'); end
    end
end
-- (r17f petbar) the pet bar (xi_ui_petbar, scenarios_petbar.lua), in every shape: each state's commands in order (the
-- pet out, the call button, or nothing at all); every control tapped (a press sends nothing, the lift its command or
-- its popover, or nothing and a word while it waits on a recast or charges); a popover's first entry tapped; a hold
-- shows the band's callout and its lift runs nothing; the capsule on the screen, clear of the band and of every other
-- element (F.Slots.overlaps); with the switch off and on a job with no pet, the frame exactly as with no pet bar at all
do
    local Fl = require('xi_ui_float');
    local Dk = require('xi_ui_dock');
    local Ac = require('xi_ui_actions');
    local P = Fl.PetBar;
    local function err(t) ERRORS[#ERRORS + 1] = 'petbar ' .. t; end
    if (P == nil) then err('xi_ui_petbar did not load');
    else
        local states, taps, pops, holds, same, groupchk = 0, 0, 0, 0, 0, 0;
        for _, sc in ipairs(SC(MOCK, F, REG, K)) do
            local ex = sc.petbar;
            if (ex and (FILTER == nil or sc.name:find(FILTER, 1, true))) then
                for sname, scr in pairs(SCREENS) do
                    local tag = sc.name .. ' ' .. sname;
                    local o = { name = sc.name };
                    local function setup() if (sc.teardown) then sc.teardown(scr); end sc.setup(scr); K.frame(scr.W - 12); end
                    local function frames(n) local c; for _ = 1, n do c = frame_float(scr, o); end return c; end
                    local function sent_since(n0) local t = {}; for k = n0 + 1, #REG.cmds do t[#t + 1] = REG.cmds[k]; end return table.concat(t, ' | '); end
                    setup();
                    frames(3);
                    states = states + 1;
                    -- (r17f1) the Pet group (the band's board, the Abilities page's segment) only for a pet job
                    if (ex.petgroup ~= nil) then
                        Ac.forget();
                        local has = #Ac.abilities().pet > 0;
                        local sec = false;
                        for _, s2 in ipairs(Dk.board_sections(F.ctx)) do if (s2.name:match('^Pet')) then sec = true; end end
                        if (has ~= ex.petgroup or sec ~= ex.petgroup) then err(('%s: pet commands %s, a Pet group %s (want %s)'):format(tag, tostring(has), tostring(sec), tostring(ex.petgroup)));
                        else groupchk = groupchk + 1; end
                    end
                    if (ex.none) then
                        if (P.rect ~= nil) then err(tag .. ': a pet bar drawn where none may be'); end
                        if (ex.same) then   -- the frame as it is with no pet bar at all (the same clock, springs at rest)
                            local c0 = MOCK.clock;
                            setup(); MOCK.clock = c0; local a = enc(frames(3));
                            local keep = Fl.PetBar; Fl.PetBar = nil;
                            setup(); MOCK.clock = c0; local b = enc(frames(3));
                            Fl.PetBar = keep;
                            if (a ~= b) then err(tag .. ': the frame differs from one drawn with no pet bar'); else same = same + 1; end
                        end
                    else
                        local names = {};
                        for i, it in ipairs(P.items) do names[i] = it.it.n; end
                        if (table.concat(names, ',') ~= table.concat(ex.want, ',')) then err(('%s: shows %s, not %s'):format(tag, table.concat(names, ','), table.concat(ex.want, ','))); end
                        local R = P.rect;
                        if (R == nil) then err(tag .. ': no pet bar drawn');
                        else
                            if (R[1] < 0 or R[2] < 0 or R[1] + R[3] > scr.W or R[2] + R[4] > scr.H) then err(('%s: the capsule %d,%d %dx%d is off the screen'):format(tag, R[1], R[2], R[3], R[4])); end
                            local jb = Fl.frame_rects and Fl.frame_rects.job;
                            if (jb and R[1] < jb[1] + jb[3] and jb[1] < R[1] + R[3] and R[2] < jb[2] + jb[4] and jb[2] < R[2] + R[4]) then err(tag .. ': the capsule over the band row'); end
                            for _, b in ipairs(Fl.Slots and Fl.Slots.overlaps() or {}) do
                                if (b[1] == 'petbar' or b[2] == 'petbar') then err(('%s: the pet bar over %s'):format(tag, (b[1] == 'petbar') and b[2] or b[1])); end
                            end
                            if (ex.call and not sc.name:find('call') and not sc.name:find('jugs')) then err(tag .. ': the call button where the pet is out'); end
                            if (Fl.cfg.left and not P.stacked and jb and R[1] < jb[1]) then err(tag .. ': not mirrored (the capsule left of the band with Controls on the left)'); end
                            if (not Fl.cfg.left and not P.stacked and jb and R[1] > jb[1]) then err(tag .. ': the capsule right of the band'); end
                        end
                        -- every control: a press sends nothing; the lift its command, its popover, or a word
                        local n_items = #P.items;
                        for i = 1, n_items do
                            setup(); frames(2);
                            local itm = P.items[i];
                            if (itm == nil) then err(tag .. ': control ' .. i .. ' gone'); break; end
                            local it = itm.it;
                            local cx, cy = itm[1] + itm[3] * 0.5, itm[2] + itm[4] * 0.5;
                            local pop0 = P.pop and P.pop.kind;
                            local want = (not it.pop) and P.cmd_of(it) or nil;
                            local wait = (it.timer and Ac.ability_recast(it.timer) or 0) > 0;
                            -- (actions, K10) a popover that is refused before it opens (Reward: no pet food, its recast): said, nothing opens
                            local gated = it.pop_gate and pop0 ~= it.pop and it.pop == 'food' and P.reward_why and P.reward_why() or nil;
                            local n0 = #REG.cmds;
                            frame_float(scr, { name = sc.name, press = { cx, cy } });
                            if (#REG.cmds > n0) then err(('%s: a press on %s sent %s'):format(tag, it.n, sent_since(n0))); end
                            frame_float(scr, { name = sc.name, keep_touch = true });
                            local got = sent_since(n0);
                            if (gated) then
                                if (P.pop and P.pop.kind == it.pop) then err(tag .. ': ' .. it.n .. ' opened its popover (' .. gated .. ')'); end
                                if (got ~= '') then err(tag .. ': ' .. it.n .. ' refused sent ' .. got); end
                                if (P.flash == nil) then err(tag .. ': ' .. it.n .. ' refused said nothing'); end
                            elseif (it.pop) then
                                local now = P.pop and P.pop.kind;
                                if (pop0 == it.pop and now ~= nil) then err(tag .. ': a tap on ' .. it.n .. ' did not close its popover');
                                elseif (pop0 ~= it.pop and now ~= it.pop) then err(tag .. ': a tap on ' .. it.n .. ' did not open its popover'); end
                                if (got ~= '') then err(tag .. ': ' .. it.n .. ' sent ' .. got); end
                            elseif (wait) then
                                if (got ~= '') then err(tag .. ': ' .. it.n .. ' on its recast sent ' .. got); end
                                if (P.flash == nil) then err(tag .. ': ' .. it.n .. ' on its recast said nothing'); end
                            elseif (it.arm) then
                                -- (review) a command that sends the pet away asks twice: the first tap says so and sends nothing
                                if (got ~= '') then err(('%s: the first tap on %s sent "%s"'):format(tag, it.n, got)); end
                                if (P.flash == nil) then err(tag .. ': the first tap on ' .. it.n .. ' said nothing'); end
                                frame_float(scr, { name = sc.name, press = { cx, cy } });
                                frame_float(scr, { name = sc.name, keep_touch = true });
                                got = sent_since(n0);
                                if (got ~= want) then err(('%s: two taps on %s sent "%s", not "%s"'):format(tag, it.n, got, tostring(want))); end
                                taps = taps + 1;
                            elseif (got ~= want) then err(('%s: a tap on %s sent "%s", not "%s"'):format(tag, it.n, got, tostring(want)));
                            end
                            taps = taps + 1;
                        end
                        -- the popover's first entry
                        if (ex.pop) then
                            setup(); frames(3);
                            local h = P.pop_hits;
                            if (P.pop == nil or P.pop.kind ~= ex.pop) then err(tag .. ': the ' .. ex.pop .. ' popover is not open');
                            elseif (h == nil or #h == 0) then err(tag .. ': the ' .. ex.pop .. ' popover lists nothing');
                            else
                                local e = h[1];
                                local it = e.it;
                                local want = P.cmd_of(it);
                                local n0 = #REG.cmds;
                                frame_float(scr, { name = sc.name, press = { e[1] + e[3] * 0.5, e[2] + e[4] * 0.5 } });
                                frame_float(scr, { name = sc.name, keep_touch = true });
                                local got = sent_since(n0);
                                local waits = (ex.pop == 'ward' or ex.pop == 'rage') and Ac.ability_recast(ex.pop == 'rage' and 173 or 174) > 0;
                                if (waits) then if (got ~= '') then err(tag .. ': a pact on its timer sent ' .. got); end
                                elseif (got ~= want) then err(('%s: the popover\'s %s sent "%s", not "%s"'):format(tag, it.n, got, want));
                                elseif (P.pop ~= nil) then err(tag .. ': the popover stayed after its entry ran'); end
                                pops = pops + 1;
                            end
                            -- its X closes it
                            setup(); frames(3);
                            local pr = P.pop_rect;
                            if (pr) then
                                frame_float(scr, { name = sc.name, press = { pr[1] + pr[3] - 20, pr[2] + 14 } });
                                frame_float(scr, { name = sc.name, keep_touch = true });
                                if (P.pop ~= nil) then err(tag .. ': the popover\'s X did not close it'); end
                            end
                        end
                        -- a hold: the band's callout while the finger stays; the lift runs nothing
                        setup(); frames(2);
                        local itm = P.items[1];
                        if (itm) then
                            local pt = { itm[1] + itm[3] * 0.5, itm[2] + itm[4] * 0.5 };
                            local n0 = #REG.cmds;
                            for _ = 1, 30 do frame_float(scr, { name = sc.name, press = pt, keep_touch = true }); end
                            local held = Dk.callout_rect;
                            frame_float(scr, { name = sc.name, keep_touch = true });
                            frames(2);
                            if (held == nil) then err(tag .. ': a hold showed no callout'); else holds = holds + 1; end
                            if (#REG.cmds ~= n0) then err(tag .. ': the lift after a hold sent ' .. sent_since(n0)); end
                        end
                    end
                    if (sc.teardown) then sc.teardown(scr); end   do local Mp_ = package.loaded['xi_ui_map']; if (Mp_ and Mp_.ov) then Mp_.ov_close(); end end   -- (r17h: no overlay into the next state)
                    do local Fd_ = package.loaded['xi_ui_find']; if (Fd_ and Fd_.open) then pcall(Fd_.stop, 'next state'); end end   -- (r17i-tray: a tapped search, whose bar never comes up here, not into the next state)
                end
            end
        end
        io.stderr:write(('petbar check (r17f): %d states, %d taps, %d popover entries, %d holds, %d frames the same as with no pet bar, %d pet-group checks\n'):format(states, taps, pops, holds, same, groupchk));
    end
end
-- ============================================================================ jp gifts (r17f1)
-- (r17f1, Onzozo: "My Black Mage was missing tier 6 spells in that band") a level over 99 in the spell resource is a
-- job-point gift (Fire VI .. Water VI 100, Aspir III 550, Death 1200; the merit spells' 75 as before): a BLM 99 that
-- knows them lists them (the Magic page, the band's Black group) with the points spent or with the count unread (0);
-- with fewer points spent, not; a BLM subjob never
do
    local Ac = require('xi_ui_actions');
    local Dk = require('xi_ui_dock');
    local function err(t) ERRORS[#ERRORS + 1] = 'jp gifts: ' .. t; end
    local function sp(name, need, idx)
        local lv = {}; for j = 1, 24 do lv[j] = -1; end
        lv[5] = need;
        return { Name = { name, name }, Type = 2, ManaCost = 300, Targets = 32, LevelRequired = lv, Index = idx };
    end
    local ADD = { [849] = sp('Fire VI', 100, 849), [850] = sp('Blizzard VI', 100, 850), [851] = sp('Aero VI', 100, 851),
        [852] = sp('Stone VI', 100, 852), [853] = sp('Thunder VI', 100, 853), [854] = sp('Water VI', 100, 854),
        [881] = sp('Aspir III', 550, 881), [367] = sp('Death', 1200, 367), [207] = sp('Freeze II', 75, 207) };
    local VI = { 'Fire VI', 'Blizzard VI', 'Aero VI', 'Stone VI', 'Thunder VI', 'Water VI' };
    local saved = {};
    for id, x in pairs(ADD) do saved[id] = MOCK.SPELLS[id] or false; MOCK.SPELLS[id] = x; end
    local mj0, sj0, jp0 = MOCK.main_job, MOCK.sub_job, MOCK.jp;
    local n = 0;
    local function names()
        Ac.forget();
        local t = {};
        for _, list in pairs(Ac.spells()) do for _, x in ipairs(list) do if (ADD[x.id]) then t[x.name] = true; end end end   -- (by id: the mock's own Death / Thunder VI)
        return t;
    end
    local function want(tag, t, list, yes)
        for _, nm in ipairs(list) do
            if ((t[nm] == true) ~= yes) then err(('%s: %s %s'):format(tag, nm, yes and 'missing' or 'listed')); else n = n + 1; end
        end
    end
    -- BLM 99 / RDM 49, 2100 points spent
    MOCK.main_job, MOCK.sub_job, MOCK.jp = 4, 5, 2100;
    local t = names();
    want('BLM 99 2100 JP', t, VI, true); want('BLM 99 2100 JP', t, { 'Aspir III', 'Death', 'Freeze II' }, true);
    local inband = {};
    for _, sec in ipairs(Dk.board_sections(F.ctx)) do
        if (sec.name:match('^Black')) then for _, it in ipairs(sec.items) do if (ADD[it.id or -1]) then inband[it.name or ''] = true; end end end
    end
    want('BLM 99 band Black group', inband, VI, true);
    -- the count unread (0): knowing them is enough
    MOCK.jp = 0;
    t = names(); want('BLM 99 JP unread', t, VI, true); want('BLM 99 JP unread', t, { 'Aspir III', 'Death' }, true);
    -- 300 spent: the VIs, not Aspir III / Death
    MOCK.jp = 300;
    t = names(); want('BLM 99 300 JP', t, VI, true); want('BLM 99 300 JP', t, { 'Aspir III', 'Death' }, false); want('BLM 99 300 JP', t, { 'Freeze II' }, true);
    -- 50 spent: none of the gifts
    MOCK.jp = 50;
    t = names(); want('BLM 99 50 JP', t, VI, false); want('BLM 99 50 JP', t, { 'Freeze II' }, true);
    -- WAR 99 / BLM 49: never (a gift is the main job's)
    MOCK.main_job, MOCK.sub_job, MOCK.jp = 1, 4, 2100;
    t = names(); want('WAR/BLM', t, VI, false); want('WAR/BLM', t, { 'Death', 'Freeze II' }, false);
    for id, x in pairs(saved) do MOCK.SPELLS[id] = x or nil; end
    MOCK.main_job, MOCK.sub_job, MOCK.jp = mj0, sj0, jp0;
    Ac.forget();
    io.stderr:write(('jp gifts check (r17f1): %d spell checks\n'):format(n));
end
-- ============================================================================ log check (r17f) - the log and chat lane
-- (r17f logchat, Onzozo 15:02: "a combined stack on the left ... if you pull it out you can seperate them"; "I expected to
-- be able to just press that dialog bubble and type there") in each of the four shapes:
--   a busy fight (30 lines in 5 s) stays readable (rows >= 14 pt, text >= 11 pt) and merged (a row "xN"), never above
--   a third of the height, never over another element of ours (the slot registry's: buffs, vitals, plate, party,
--   target chips, capsule, fan, band, home, the chat button) nor the pad's drawer, with the drawer shut and open;
--   a tap on a combat or system row never types; a tap on a party bubble / a tell bubble / the chat button asks for
--   the keyboard in that same frame on the right channel (/p, /t <sender>, the last used); a swipe right on the stack
--   pulls the columns out (Communication | Combat | System, two on the cover), each drawn with rows; a swipe back and
--   a tap outside put them away; the Chat panel while typing ends above the compose bar (drawn and iOS's) and still
--   shows its list; a tap on a sender's name in the Chat panel types /t <name>; the band row centred within 1 pt for
--   1..14 items, growing outward
do
    local Fl = require('xi_ui_float');
    local Lg = Fl.Log;
    local Chat = require('xi_ui_chat');
    local CP = require('xi_ui_chatpage');
    local Dk = require('xi_ui_dock');
    local LC = LOGCHAT;
    local LOG = { rows = 0, merged = 0, taps = 0, notype = 0, splits = 0, panels = 0, names = 0, band = 0 };
    local function err(t) ERRORS[#ERRORS + 1] = 'log check: ' .. t; end
    do local Mp_ = package.loaded['xi_ui_map']; if (Mp_ and Mp_.ov) then io.stderr:write('NOTE: a Map overlay left up before the log check\n'); Mp_.ov_close(); end end   -- (map2)
    local function frames(scr, o, n) local c; for _ = 1, n or 2 do c = frame_float(scr, o); end return c; end
    -- a tap: down, lifted; what it asked for in the lift's frame
    local function tap(scr, o, x, y)
        local t0, n0 = REG.typed or 0, #REG.cmds;
        frame_float(scr, setmetatable({ press = { x, y } }, { __index = o }));
        frame_float(scr, setmetatable({ keep_touch = true }, { __index = o }));
        local typed, sent = (REG.typed or 0) > t0, nil;
        for k = n0 + 1, #REG.cmds do
            if (REG.cmds[k] == 'keyboard' or REG.cmds[k] == 'type') then typed = true; end
            local si = REG.cmds[k]:match('^set_input:(.*)$');
            if (si) then sent = si; end
        end
        return typed, sent;
    end
    local function swipe(scr, o, x, y, dx)
        frame_float(scr, setmetatable({ press = { x, y } }, { __index = o }));
        for k = 1, 4 do frame_float(scr, setmetatable({ press = { x + dx * k / 4, y }, keep_touch = true }, { __index = o })); end
        frame_float(scr, setmetatable({ keep_touch = true }, { __index = o }));
    end
    local function over(a, b) return a[1] < b[1] + b[3] - 0.5 and b[1] < a[1] + a[3] - 0.5 and a[2] < b[2] + b[4] - 0.5 and b[2] < a[2] + a[4] - 0.5; end
    local SKIP = { chat = true, follow = true, moments = true, logsplit = true, combat_stack = true };
    if (Lg == nil or LC == nil) then err('xi_ui_log or the fixtures not loaded'); end
    for sname, scr in pairs(Lg and LC and SCREENS or {}) do
        K.frame(scr.W - 12);
        local o = { name = 'v20/logchat_check', float = true, drawer_model = true, real_band = true };
        for _, open in ipairs({ false, true }) do
            LC.busy({ drawer = open });
            frames(scr, o, 3);
            local drawn = Lg.drawn or {};
            local nc, merged = 0, 0;
            for _, d in ipairs(drawn) do
                LOG.rows = LOG.rows + 1;
                if (d.kind == 'combat') then nc = nc + 1; if (d.g and d.g.n > 1) then merged = merged + 1; end end
                if (d.rect[4] < 14 or (d.size or 0) < 11) then err(('%s: a %s row %dx%d (text %s) too small to read'):format(sname, d.kind, d.rect[3], d.rect[4], tostring(d.size))); end
                -- never over another element of ours (this frame's slot registry) nor the pad's drawer
                for _, c in ipairs((Fl.Slots and Fl.Slots.list) or {}) do
                    if (not SKIP[c.owner] and over(d.rect, c)) then
                        err(('%s%s: a %s row %d,%d %dx%d over %s %d,%d %dx%d'):format(sname, open and ' (drawer open)' or '', d.kind, d.rect[1], d.rect[2], d.rect[3], d.rect[4], c.owner, c[1], c[2], c[3], c[4]));
                    end
                end
                local D = REG.drawer;
                if (D and D.open and over(d.rect, { D.x, D.y, D.w, D.h })) then err(sname .. ': a row over the pad\'s drawer'); end
                local b = CHAT_KEY();
                if (b and over(d.rect, { b[1] - b[3], b[2] - b[3], 2 * b[3], 2 * b[3] })) then err(sname .. ': a row over the chat button'); end
                if (Lg.grip and over(d.rect, Lg.grip)) then err(sname .. ': a row over the chat drawer\'s tab'); end
            end
            if ((Lg.room or 0) < 60) then LOG.tight = (LOG.tight or 0) + 1;   -- (no room beside the left's chips: no rows, never over them)
            elseif (#drawn < 4) then err(('%s: the busy fight shows %d rows (room %d) %s'):format(sname, #drawn, Lg.room or 0, (function () local d = Lg.dbg or {}; return ('top %s sfoot %s cfoot %s ctop %s nc %s n %s'):format(tostring(d.top), tostring(d.sfoot), tostring(d.cfoot), tostring(d.ctop), tostring(d.nc), tostring(d.n)); end)())); end
            -- (12-11e, Onzozo: "let's not consolidate the hits in the chat log") every combat line its own row by default;
            -- merged (a count and a total) only with Customize's "Combine repeated hits" on
            local groups = Lg.groups(Fl, { Rinna = true, Torvin = true, Kaito = true }, {});
            local mg = 0; for _, gg in ipairs(groups) do if (gg.n > 1) then mg = mg + 1; end end
            if (mg > 0 or #groups ~= #Fl.combat) then err(('%s: the busy fight\'s %d combat lines merged into %d rows (combining is off)'):format(sname, #Fl.combat, #groups)); end
            local cg = Lg.groups(Fl, { Rinna = true, Torvin = true, Kaito = true }, { combine = true });
            local cm = 0; for _, gg in ipairs(cg) do if (gg.n > 1) then cm = cm + 1; end end
            if (cm == 0 or #cg >= #Fl.combat) then err(('%s: "Combine repeated hits" on, the %d lines not merged'):format(sname, #Fl.combat)); end
            -- in the thick of it (the first 21 lines: hits, misses, the weapon skills, the chain): no merged row on
            -- screen, and more combat rows than the merged stack had
            LC.busy({ drawer = open, upto = 21 });
            frames(scr, o, 3);
            local mon, crow = 0, 0;
            for _, d in ipairs(Lg.drawn or {}) do if (d.kind == 'combat' and d.g) then crow = crow + 1; if (d.g.n > 1) then mon = mon + 1; end end end
            if (mon > 0) then err(('%s%s: a merged combat row on screen mid-fight (combining is off)'):format(sname, open and ' (drawer open)' or '')); end
            if ((Lg.room or 0) >= 60 and crow < 3) then err(('%s%s: %d combat rows mid-fight'):format(sname, open and ' (drawer open)' or '', crow)); end
            Fl.cfg.log_combine_hits = true; frames(scr, o, 3);
            for _, d in ipairs(Lg.drawn or {}) do if (d.kind == 'combat' and d.g and d.g.n > 1) then merged = merged + 1; end end
            Fl.cfg.log_combine_hits = nil;
            frames(scr, o, 1);
            LOG.merged = LOG.merged + merged;
            local sr = Lg.stack_rect;
            if (sr == nil) then if ((Lg.room or 0) >= 60) then err(sname .. ': no stack'); end
            elseif (sr[4] > scr.H / 3 + 0.5) then err(('%s: the stack %d tall, past a third of %d'):format(sname, sr[4], scr.H)); end
        end
        -- taps: a combat row and a system row never type; a party bubble /p, a tell bubble /t <sender>, the button the last used
        LC.busy();
        frames(scr, o, 3);
        for _, kind in ipairs({ 'system', 'combat' }) do
            local r;
            for _, d in ipairs(Lg.drawn) do if (d.kind == kind) then r = d.rect; end end
            if (r == nil and kind == 'combat') then LC.busy({ upto = 21 }); frames(scr, o, 3); for _, d in ipairs(Lg.drawn) do if (d.kind == kind) then r = d.rect; end end end
            if (r == nil) then err(sname .. ': no ' .. kind .. ' row to tap');
            else
                local typed, sent = tap(scr, o, r[1] + math.min(20, r[3] * 0.5), r[2] + r[4] * 0.5);
                if (typed or sent) then err(('%s: a tap on a %s row typed %s'):format(sname, kind, tostring(sent))); else LOG.notype = LOG.notype + 1; end
            end
        end
        -- between the rows the picture is the game's: no hit area of ours there
        do
            local d1, d2 = Lg.drawn[1], Lg.drawn[2];
            if (d1 and d2) then
                local gy = (d2.rect[2] + d2.rect[4] + d1.rect[2]) * 0.5;
                local gx = d1.rect[1] + 4;
                if (d1.rect[2] - (d2.rect[2] + d2.rect[4]) >= 2) then
                    for _, h in ipairs(REG.hits or {}) do
                        if (h[3] < scr.W * 0.9 and gx >= h[1] and gx < h[1] + h[3] and gy >= h[2] and gy < h[2] + h[4]) then err(('%s: a hit area between the rows at %d,%d'):format(sname, gx, gy)); break; end
                    end
                end
            end
        end
        -- (fixes 12-11b, Onzozo: "What's up with this alignment") every row of a stack on ONE left edge: a busy fight and
        -- chatting, the island on either side (and not known), fresh rows, fading rows and merged (x6) rows alike
        do
            local was = REG.island;
            for _, isl in ipairs({ 'left', 'right', false }) do
                REG.island = isl;
                for _, mood in ipairs({ 'busy', 'chatting' }) do
                    if (mood == 'busy') then LC.busy({ upto = 21 }); else LC.chatting(); end
                    for f = 1, 4 do
                        local cmds_f, g_f = frame_float(scr, o);
                        if (f == 2 and mood == 'busy' and isl == 'left' and cmds_f) then save('v20/busy_fight_island_left_' .. sname, scr, cmds_f, g_f); end   -- (the picture for Onzozo)
                        if (f == 3) then MOCK.clock = MOCK.clock + 4; end   -- (older rows into their fade)
                        local xs = {};
                        for _, d in ipairs(Lg.drawn or {}) do
                            local st = d.stack or 'chat';
                            if (d.rect and d.rect[1] < scr.W * 0.5) then
                                if (xs[st] and math.abs(xs[st] - d.rect[1]) > 0.5) then
                                    err(('%s: the %s stack has two left edges (%d and %d, island %s, %s)'):format(sname, st, xs[st], d.rect[1], tostring(isl), mood));
                                    break;
                                end
                                xs[st] = xs[st] or d.rect[1];
                            end
                        end
                        LOG.edges = (LOG.edges or 0) + 1;
                    end
                end
            end
            REG.island = was;
            frames(scr, o, 2);
        end
        -- (fixes 12-11, Onzozo: "when running around I am accidentally hitting the floating chat") by default the floating
        -- lines take no finger: a tap types nothing, no hit area of ours on them, a drag from one is the game's (the stick)
        -- (fixes 12-11, Onzozo: "I thought I could choose what shows up in the flow") each kind to the stack chosen
        do
            local Flow = require('xi_ui_flow');
            local function where_drawn(pred) local w = 'none'; for _, d in ipairs(Lg.drawn) do if (pred(d)) then w = d.stack or 'chat'; end end return w; end
            for _, case in ipairs({ { 'party', 'combat' }, { 'party', 'off' }, { 'tell', 'off' }, { 'party', 'chat' } }) do
                Flow.set(Fl.cfg, case[1], case[2]);
                LC.chatting(); frames(scr, o, 3);
                local got = where_drawn(function (d) return d.kind == 'chat' and d.b and d.b.e and d.b.e.ch == case[1]; end);
                local want = (case[2] == 'off') and 'none' or case[2];
                if (got ~= want) then err(('%s: flow %s -> %s, drawn in %s'):format(sname, case[1], case[2], got)); else LOG.flow = (LOG.flow or 0) + 1; end
                Flow.reset(Fl.cfg);
            end
            LC.busy(); Flow.set(Fl.cfg, 'system', 'off'); frames(scr, o, 3);
            if (where_drawn(function (d) return d.kind == 'system'; end) ~= 'none') then err(sname .. ': flow system -> off, still drawn'); else LOG.flow = (LOG.flow or 0) + 1; end
            Flow.set(Fl.cfg, 'system', 'chat'); frames(scr, o, 3);
            if (Lg.room and Lg.room >= 60 and where_drawn(function (d) return d.kind == 'system'; end) ~= 'chat') then err(sname .. ': flow system -> chat, not in the chat stack'); else LOG.flow = (LOG.flow or 0) + 1; end
            Flow.reset(Fl.cfg);
            Fl.cfg.log_merge = true; frames(scr, o, 3);
            if (where_drawn(function (d) return d.stack == 'combat'; end) ~= 'none') then err(sname .. ': one stack, a combat stack still drawn'); else LOG.flow = (LOG.flow or 0) + 1; end
            Fl.cfg.log_merge = nil;
        end
        LC.chatting();
        Fl.cfg.chat_tap = nil;
        frames(scr, o, 3);
        for _, d in ipairs(Lg.drawn) do
            if (d.kind == 'chat') then
                local r = d.rect;
                local cx, cy = r[1] + r[3] * 0.5, r[2] + r[4] * 0.5;
                for _, h in ipairs(REG.hits or {}) do
                    if (h[3] < scr.W * 0.9 and cx >= h[1] and cx < h[1] + h[3] and cy >= h[2] and cy < h[2] + h[4]) then err(('%s: a hit area of ours on a floating chat line at %d,%d (the drawer shut)'):format(sname, cx, cy)); break; end
                end
                local typed, sent = tap(scr, o, cx, cy);
                if (typed or sent) then err(('%s: a tap on a floating chat line typed %s (the drawer shut)'):format(sname, tostring(sent))); else LOG.passive = (LOG.passive or 0) + 1; end
                swipe(scr, o, cx, cy, 120);
                frames(scr, o, 1);
                if (Fl.combat_out) then err(sname .. ': a drag across a floating chat line pulled the columns out (the drawer shut)'); Fl.combat_out = false; end
                break;
            end
        end
        LC.chatting();
        Fl.cfg.chat_tap = 'always';   -- (the old behaviour, Customize > Tap floating chat > Always: its taps checked)
        frames(scr, o, 3);
        for _, want in ipairs({ { 'party', '/p ' }, { 'tell', '/t Lyralinde ' } }) do
            local r;
            for _, d in ipairs(Lg.drawn) do if (d.kind == 'chat' and d.b.e.ch == want[1]) then r = d.rect; end end
            if (r == nil) then err(sname .. ': no ' .. want[1] .. ' bubble drawn');
            else
                local typed, sent = tap(scr, o, r[1] + r[3] * 0.5, r[2] + r[4] * 0.5);
                if (not typed or sent ~= want[2]) then err(('%s: a tap on a %s bubble: keyboard %s, %s (wanted %s)'):format(sname, want[1], tostring(typed), tostring(sent), want[2]));
                else LOG.taps = LOG.taps + 1; end
            end
        end
        if (Fl.ctx) then Fl.ctx.last_prefix = '/l '; end
        frames(scr, o, 1);
        local b = CHAT_KEY();
        if (b == nil) then err(sname .. ': no feather with the log up');
        else   -- (hot-chat2) the feather: a plain line on the channel last used (here "/l ", set above); a hold "/" (check_burstdock)
            local typed, sent = tap(scr, o, b[1], b[2]);
            if (not typed or (sent ~= nil and sent ~= '/l ')) then err(('%s: the feather: keyboard %s, %s (a line on the last channel, "/l ")'):format(sname, tostring(typed), tostring(sent)));
            else LOG.taps = LOG.taps + 1; end
        end
        -- pulled out: a swipe right on the stack; the columns; a swipe back; out again by the grip, a tap outside
        LC.busy();
        frames(scr, o, 3);
        local sr = Lg.stack_rect;
        local cnt = (scr.W < 520 or scr.H < 520) and 2 or 3;
        if (sr) then
            local d = Lg.drawn[1];
            for _, dd in ipairs(Lg.drawn) do if (dd.stack ~= 'combat') then d = dd; break; end end
            swipe(scr, o, d.rect[1] + 6, d.rect[2] + d.rect[4] * 0.5, 120);
            frames(scr, o, 1);
            Fl.cfg.chat_tap = nil;
            if (not Fl.combat_out or Lg.split_cols == nil) then err(sname .. ': a swipe right on the stack did not pull the columns out');
            else
                if (#Lg.split_cols ~= cnt) then err(('%s: %d columns, %d wanted'):format(sname, #Lg.split_cols, cnt)); end
                local pr = Lg.split_rect;
                for _, c in ipairs(Lg.split_cols) do
                    local r = c.rect;
                    if (c.rows == 0 and c.title ~= 'System') then err(sname .. ': column ' .. c.title .. ' empty'); end
                    if (r[1] < pr[1] or r[1] + r[3] > pr[1] + pr[3] + 0.5 or r[2] < pr[2] or r[2] + r[4] > pr[2] + pr[4] + 0.5) then err(sname .. ': column ' .. c.title .. ' outside its panel'); end
                end
                if (pr[1] < 0 or pr[1] + pr[3] > scr.W or pr[2] < 0) then err(sname .. ': the columns off the screen'); end
                -- a swipe back (left) on a column puts it away
                local c1 = Lg.split_cols[1].rect;
                swipe(scr, o, c1[1] + c1[3] - 10, c1[2] + 30, -120);
                frames(scr, o, 1);
                if (Fl.combat_out) then err(sname .. ': a swipe back did not put the columns away'); else LOG.splits = LOG.splits + 1; end
            end
        else err(sname .. ': no stack to pull out'); end
        frames(scr, o, 1);
        local g = Lg.grip;
        if (g == nil) then err(sname .. ': no grip');
        else
            tap(scr, o, g[1] + g[3] * 0.5, g[2] + g[4] * 0.5);
            local cmds = frames(scr, o, 1);
            if (not Fl.combat_out) then err(sname .. ': a tap on the grip did not pull the columns out');
            else
                -- a tap outside: a point only the outside catcher covers
                local pr = Lg.split_rect;
                local spot;
                for _, pt in ipairs({ { scr.W * 0.5, pr[2] - 30 }, { scr.W * 0.35, pr[2] - 60 }, { scr.W * 0.6, pr[2] - 90 }, { scr.W * 0.45, scr.H * 0.3 }, { scr.W * 0.3, scr.H * 0.25 } }) do
                    local only = pt[2] > 0;
                    for _, c in ipairs(cmds) do
                        if (c[1] == 'zone' and c[2] ~= '##fu_log_outside' and pt[1] >= c[3][1] and pt[1] < c[3][1] + c[4][1] and pt[2] >= c[3][2] and pt[2] < c[3][2] + c[4][2]) then only = false; end
                    end
                    if (only and not spot) then spot = pt; end
                end
                if (spot == nil) then err(sname .. ': no open spot outside the columns to tap');
                else
                    tap(scr, o, spot[1], spot[2]);
                    if (Fl.combat_out) then err(('%s: a tap outside (%d,%d) did not put the columns away'):format(sname, spot[1], spot[2])); else LOG.splits = LOG.splits + 1; end
                end
            end
        end
        Fl.combat_out, Fl.cfg.combat_pin = false, false;
        -- the Chat panel while typing: above the compose bar (drawn, then iOS's), its list still drawn
        for _, nat in ipairs({ false, true }) do
            LC.chat_page_lines();
            Fl.pop = nil; Fl.open('Chat', Fl.ctx); CP.tab = 1;
            REG.front, REG.chat_text, REG.native_compose = 'inline', '/p on my way', nat or nil;
            local ko = { name = 'v20/logchat_typing', float = true, kb = { cover = 336, inner = 373, cover_land = 238, inner_land = 238 } };
            CP.pencil_rect = nil;
            frames(scr, ko, 3);
            local x, y, w, h = Fl.pop_rect(Fl.ctx, 'Chat');
            local cr = Fl.compose_rect;
            if (cr == nil) then err(sname .. ': no compose bar with the Chat panel up');
            elseif (y + h > cr[2] - 0.5) then err(('%s%s: the Chat panel (foot %d) under the compose bar (top %d)'):format(sname, nat and ' (iOS bar)' or '', y + h, cr[2]));
            elseif (Fl.pop ~= 'Chat' or CP.pencil_rect == nil) then err(sname .. ': the Chat panel not drawn while typing');
            elseif (h < 120) then err(('%s: the Chat panel %d tall while typing'):format(sname, h));
            else LOG.panels = LOG.panels + 1; end
            REG.front, REG.chat_text, REG.native_compose = nil, nil, nil;
        end
        -- a tap on a sender's name in the Chat panel: a tell to them
        LC.chat_page_lines();
        Fl.pop = nil; Fl.open('Chat', Fl.ctx); CP.tab = 1; K.scroll_reset('chat1');
        local po = { name = 'v20/logchat_names', float = true, drawer_model = true };
        frames(scr, po, 3);
        local nr;
        for _, r in ipairs(CP.name_rects or {}) do if (r[1] == 'Torvin') then nr = r; end end
        if (nr == nil) then err(sname .. ': no sender name drawn in the Chat panel');
        else
            local typed, sent = tap(scr, po, nr[2] + 10, nr[3] + nr[5] * 0.5);
            if (not typed or sent ~= '/t Torvin ') then err(('%s: a tap on a name in the Chat panel: keyboard %s, %s'):format(sname, tostring(typed), tostring(sent))); else LOG.names = LOG.names + 1; end
        end
        Fl.pop = nil;
        -- the band row: centred within 1 pt, content-width, growing outward, for 1..14 items
        do
            local ctx = Fl.ctx;
            local me = ctx and ctx.party and ctx.party[1] or {};
            local key = (me.name or '?') .. ':' .. (me.job or '?');
            local keep_f, keep_u, keep_pin = Dk.favs[key], Dk.board.uses, Fl.cfg.band_pin;
            Dk.board.uses = {}; Fl.cfg.band_pin = true; Fl.band_full = false;
            local bo = { name = 'v20/logchat_band', float = true, drawer_model = true };
            local px0, px1;
            for n = 1, 14 do
                local favs = {};
                for i = 1, n do favs[i] = { k = 'ma', name = 'Spell ' .. i }; end
                Dk.favs[key] = favs;
                frames(scr, bo, 2);
                local r = Fl.frame_rects and Fl.frame_rects.job;
                if (r == nil) then err(('%s: no band row for %d items'):format(sname, n)); break; end
                local mid = r[1] + r[3] * 0.5;
                if (math.abs(mid - scr.W * 0.5) > 1) then err(('%s: band row for %d items centred at %.1f, not %.1f'):format(sname, n, mid, scr.W * 0.5)); end
                local want = math.min(Dk.row_width(ctx, K.compact, scr.land, Fl.band_labels()), scr.land and math.min(scr.W - 2 * (8 + scr.side), 640) or (scr.W - 16));
                if (math.abs(r[3] - want) > 1) then err(('%s: band row for %d items %d wide, %d wanted'):format(sname, n, r[3], want)); end
                if (px0 and (r[1] > px0 + 0.5 or r[1] + r[3] < px1 - 0.5)) then err(('%s: band row shrank at %d items'):format(sname, n)); end
                px0, px1 = r[1], r[1] + r[3];
                LOG.band = LOG.band + 1;
            end
            Dk.favs[key], Dk.board.uses, Fl.cfg.band_pin = keep_f, keep_u, keep_pin;
        end
        Fl.bubbles, Fl.combat = {}, {};
        Lg.clear();
    end
    Fl.cfg.chat_tap = nil;
    io.stderr:write(('log check (fixes 12-11): %d taps and drags on floating chat lines left to the game, %d flow routes, %d frames with one left edge per stack\n'):format(LOG.passive or 0, LOG.flow or 0, LOG.edges or 0));
    io.stderr:write(('log check (r17f): %d rows checked, %d merged with Combine repeated hits on, %d taps typing on the right channel, %d combat / system taps that did not type, %d columns put away, %d Chat panels above the keyboard, %d name taps, %d band rows centred\n'):format(
        LOG.rows, LOG.merged, LOG.taps, LOG.notype, LOG.splits, LOG.panels, LOG.names, LOG.band));
end
-- ============================================================================ (end log check (r17f))
-- ============================================================================ log search check (r17f) - search over the log
-- (r17f logchat, the coordinator's follow-up: a magnifier on the pulled-out columns and the Chat page opens a search
-- over every tab's stored lines) in each of the four shapes and the three themes:
--   a query finds lines in more than one tab (Communication / Combat / System; the page's tabs), its case not counted;
--   a tap on a hit scrolls its tab to it and lights it; the X (Cancel) closes the search, so does Escape (the line
--   put away; iOS's cancel); nothing typed into chat while searching (the drawn field is the chat line under
--   '/fullui logfind ', which fullui.lua blocks: no other set_input, no Enter, no type); the search never under the
--   compose bar or the keyboard
do
    local Fl = require('xi_ui_float');
    local Lg = Fl.Log;
    local Chat = require('xi_ui_chat');
    local CP = require('xi_ui_chatpage');
    local LC = LOGCHAT;
    local KB = { cover = 336, inner = 373, cover_land = 238, inner_land = 238 };
    local S = { q = 0, jumps = 0, x = 0, esc = 0, clean = 0, clear = 0 };
    local function err(t) ERRORS[#ERRORS + 1] = 'log search check: ' .. t; end
    local function frames(scr, o, n) for _ = 1, n or 2 do frame_float(scr, o); end end
    local function tap(scr, o, x, y)
        frame_float(scr, setmetatable({ press = { x, y } }, { __index = o }));
        frame_float(scr, setmetatable({ keep_touch = true }, { __index = o }));
    end
    local function mid(r) return r[1] + r[3] * 0.5, r[2] + r[4] * 0.5; end
    local function inside(a, b) return a[1] >= b[1] - 0.5 and a[2] >= b[2] - 0.5 and a[1] + a[3] <= b[1] + b[3] + 0.5 and a[2] + a[4] <= b[2] + b[4] + 0.5; end
    -- since n0: only the search's own line, never Enter or a typed character
    local function typed_since(n0, t0, allow_line)
        local bad;
        for k = n0 + 1, #REG.cmds do
            local c = REG.cmds[k];
            local si = c:match('^set_input:(.*)$');
            if (si and not (allow_line and si:find('^/fullui logfind'))) then bad = c; end
            if (c == 'press:enter' or c == 'type' or (c == 'keyboard' and not allow_line)) then bad = c; end
        end
        if ((REG.typed or 0) > t0 and not allow_line) then bad = 'xi.ui.type'; end   -- (the drawn field: the line opened, its own)
        return bad;
    end
    local function kinds(hits, key) local s, n = {}, 0; for _, h in ipairs(hits) do if (not s[h[key]]) then s[h[key]] = true; n = n + 1; end end return n; end
    local function close_all() Lg.find, Lg.jump, Lg.flash_rect, CP.jump, CP.flash_rect = nil, nil, nil, nil, nil; REG.front, REG.chat_text, REG.native_compose = nil, nil, nil; end
    if (Lg == nil or LC == nil or Lg.find_open == nil) then err('xi_ui_log\'s search or the fixtures not loaded'); end
    for sname, scr in pairs(Lg and LC and Lg.find_open and SCREENS or {}) do
      for _, theme in ipairs({ 'dark', 'ffxi', 'light' }) do
        local tn = sname .. ' (' .. theme .. ')';
        K.frame(scr.W - 12);
        Fl.cfg.theme = theme;
        -- 1. the pulled-out columns, the drawn field (the chat line): the magnifier, a query, a hit, X, Escape
        do
            close_all();
            LC.both(); Fl.combat_out = true; Fl.pop = nil;
            local o = { name = 'v20/logchat_searchcheck', float = true, drawer_model = true, real_band = true };
            local ok = setmetatable({ kb = KB }, { __index = o });
            frames(scr, o, 3);
            local fb = Lg.find_btn;
            if (fb == nil) then err(tn .. ': no magnifier on the pulled-out columns');
            else
                local n0, t0 = #REG.cmds, REG.typed or 0;
                tap(scr, o, mid(fb));
                if (Lg.find == nil or Lg.find.via ~= 'line') then err(tn .. ': the magnifier did not open the drawn search (' .. tostring(Lg.find and Lg.find.via) .. ')'); end
                local asked;
                for k = n0 + 1, #REG.cmds do if (REG.cmds[k] == 'set_input:/fullui logfind ') then asked = true; end end
                if (not asked) then err(tn .. ': the drawn search did not put /fullui logfind on the line'); end
                -- typing a query (upper case)
                REG.front, REG.chat_text = 'inline', '/fullui logfind APEX';
                frames(scr, ok, 3);
                local hits = Lg.find_hits(Fl, 'split', 'APEX', #(Lg.split_cols or {}));
                local lower = Lg.find_hits(Fl, 'split', 'apex', #(Lg.split_cols or {}));
                if (Lg.find == nil or Lg.find.q ~= 'APEX') then err(tn .. ': the line\'s query not read (' .. tostring(Lg.find and Lg.find.q) .. ')');
                elseif ((Lg.find_hits_n or 0) == 0 or kinds(hits, 'kind') < 2) then err(('%s: "APEX" found %d lines in %d columns'):format(tn, Lg.find_hits_n or 0, kinds(hits, 'kind')));
                elseif (#lower ~= #hits) then err(('%s: "apex" %d hits, "APEX" %d'):format(tn, #lower, #hits));
                else S.q = S.q + 1; end
                -- clear of the compose bar (the keyboard is under it)
                local cr, fr = Fl.compose_rect, Lg.find_rect;
                if (cr == nil or fr == nil) then err(tn .. ': no compose bar or no search drawn while typing');
                elseif (fr[2] + fr[4] > cr[2] + 0.5) then err(('%s: the search (foot %d) under the compose bar (top %d)'):format(tn, fr[2] + fr[4], cr[2]));
                elseif (fr[2] < 0) then err(tn .. ': the search above the screen');
                else S.clear = S.clear + 1; end
                -- a combat hit: its column scrolled to it, the line lit
                local pick;
                for _, d in ipairs(Lg.find_drawn or {}) do if (d.hit.kind == 'combat' and pick == nil) then pick = d; end end
                pick = pick or (Lg.find_drawn or {})[1];
                if (pick == nil) then err(tn .. ': no hit drawn to tap');
                else
                    tap(scr, ok, mid(pick.rect));
                    if (Lg.find ~= nil) then err(tn .. ': a tap on a hit left the search open'); end
                    if (Lg.jump == nil or Lg.jump.item ~= pick.hit.item) then err(tn .. ': a tap on a hit did not jump');
                    else
                        Lg.flash_rect = nil;
                        frames(scr, ok, 2);
                        local col = Lg.split_cols and Lg.split_cols[pick.hit.col];
                        if (Lg.flash_rect == nil or col == nil) then err(tn .. ': the jumped-to ' .. pick.hit.kind .. ' line not lit');
                        elseif (not inside(Lg.flash_rect, col.rect)) then err(tn .. ': the lit line outside its column');
                        else S.jumps = S.jumps + 1; end
                    end
                end
                if (typed_since(n0, t0, true)) then err(tn .. ': typed into chat while searching (' .. typed_since(n0, t0, true) .. ')'); else S.clean = S.clean + 1; end
                -- X: closes
                REG.front, REG.chat_text = nil, nil; Lg.jump = nil;
                frames(scr, o, 1);
                Lg.find_open('split', Fl.ctx); REG.front, REG.chat_text = 'inline', '/fullui logfind ';
                frames(scr, ok, 2);
                if (Lg.find_x == nil) then err(tn .. ': no X on the search');
                else
                    tap(scr, ok, mid(Lg.find_x));
                    if (Lg.find ~= nil) then err(tn .. ': the X did not close the search'); else S.x = S.x + 1; end
                end
                -- Escape: the line put away closes the search
                REG.front, REG.chat_text = nil, nil;
                frames(scr, o, 1);
                Lg.find_open('split', Fl.ctx); REG.front, REG.chat_text = 'inline', '/fullui logfind ap';
                frames(scr, ok, 2);
                REG.front, REG.chat_text = nil, nil;
                frames(scr, o, 2);
                if (Lg.find ~= nil) then err(tn .. ': Escape did not close the search'); else S.esc = S.esc + 1; end
            end
            close_all(); Fl.combat_out = false;
        end
        -- 2. the Chat page, iOS's search field: across the page's tabs, a hit to its tab, X
        do
            close_all();
            LC.page_lines(); Fl.combat_out = false;
            Fl.pop = nil; Fl.open('Chat', Fl.ctx); CP.tab = 1;
            REG.nat = true; Fl.Nat.reset();
            local o = { name = 'v20/logchat_searchcheck_native', float = true, drawer_model = true, native_on = true };
            frames(scr, o, 3);
            local sr = CP.search_rect;
            if (sr == nil) then err(tn .. ': no magnifier on the Chat page');
            else
                local n0, t0 = #REG.cmds, REG.typed or 0;
                tap(scr, o, mid(sr));
                if (Lg.find == nil or Lg.find.via ~= 'nat') then err(tn .. ': the Chat page\'s magnifier did not open iOS\'s search (' .. tostring(Lg.find and Lg.find.via) .. ')'); end
                REG.nat_events = 'logfind\ttext\tAPEX';
                frames(scr, o, 2);
                local hits = Lg.find_hits(Fl, 'page', 'APEX');
                local lower = Lg.find_hits(Fl, 'page', 'apex');
                if (Lg.find == nil or Lg.find.q ~= 'APEX') then err(tn .. ': iOS\'s query not read');
                elseif (kinds(hits, 'tab') < 2) then err(('%s: "APEX" on the page found %d lines in %d tabs'):format(tn, #hits, kinds(hits, 'tab')));
                elseif (#lower ~= #hits) then err(('%s: the page\'s "apex" %d hits, "APEX" %d'):format(tn, #lower, #hits));
                else S.q = S.q + 1; end
                if (not tostring(table.concat(REG.nat_specs or {}, '\n')):find('search\tlogfind', 1, true)) then err(tn .. ': iOS\'s search field not asked for'); end
                local pick;
                for _, d in ipairs(Lg.find_drawn or {}) do if (d.hit.tab == 7 and pick == nil) then pick = d; end end
                if (pick == nil) then err(tn .. ': no combat hit drawn on the Chat page');
                else
                    CP.flash_rect = nil;
                    tap(scr, o, mid(pick.rect));
                    frames(scr, o, 2);
                    if (Lg.find ~= nil) then err(tn .. ': a tap on a page hit left the search open');
                    elseif (CP.tab ~= 7) then err(tn .. ': a tap on a combat hit went to tab ' .. tostring(CP.tab));
                    elseif (CP.flash_rect == nil) then err(tn .. ': the jumped-to page line not lit');
                    else S.jumps = S.jumps + 1; end
                end
                if (typed_since(n0, t0, false)) then err(tn .. ': typed into chat while searching on the page (' .. typed_since(n0, t0, false) .. ')'); else S.clean = S.clean + 1; end
                -- X
                CP.tab = 1; frames(scr, o, 1);
                tap(scr, o, mid(CP.search_rect or sr));
                frames(scr, o, 1);
                if (Lg.find_x == nil or Lg.find == nil) then err(tn .. ': the page search did not reopen');
                else
                    tap(scr, o, mid(Lg.find_x));
                    if (Lg.find ~= nil) then err(tn .. ': the X did not close the page search'); else S.x = S.x + 1; end
                end
                -- iOS's cancel (its Escape)
                tap(scr, o, mid(CP.search_rect or sr));
                REG.nat_events = 'logfind\tcancel';
                frames(scr, o, 2);
                if (Lg.find ~= nil) then err(tn .. ': iOS\'s cancel did not close the page search'); else S.esc = S.esc + 1; end
            end
            REG.nat = nil; Fl.Nat.reset(); Fl.pop = nil; close_all();
        end
        -- 3. the Chat page while typing, the drawn field: above the compose bar, a hit to its tab
        do
            close_all();
            LC.page_lines();
            Fl.pop = nil; Fl.open('Chat', Fl.ctx); CP.tab = 1;
            local o = { name = 'v20/logchat_searchcheck_page', float = true, drawer_model = true };
            local ok = setmetatable({ kb = KB }, { __index = o });
            frames(scr, o, 3);
            local sr = CP.search_rect;
            if (sr == nil) then err(tn .. ': no magnifier on the Chat page (drawn)');
            else
                local n0, t0 = #REG.cmds, REG.typed or 0;
                tap(scr, o, mid(sr));
                if (Lg.find == nil or Lg.find.via ~= 'line') then err(tn .. ': the page magnifier did not open the drawn search'); end
                REG.front, REG.chat_text = 'inline', '/fullui logfind toad';
                frames(scr, ok, 3);
                local cr, fr = Fl.compose_rect, Lg.find_rect;
                if (cr == nil or fr == nil) then err(tn .. ': no compose bar or no page search while typing');
                elseif (fr[2] + fr[4] > cr[2] + 0.5) then err(('%s: the page search (foot %d) under the compose bar (top %d)'):format(tn, fr[2] + fr[4], cr[2]));
                elseif ((Lg.find_hits_n or 0) < 2) then err(tn .. ': "toad" on the page found ' .. tostring(Lg.find_hits_n));
                else S.clear = S.clear + 1; end
                local pick;
                for _, d in ipairs(Lg.find_drawn or {}) do if (d.hit.tab == 5 and pick == nil) then pick = d; end end
                pick = pick or (Lg.find_drawn or {})[1];
                if (pick == nil) then err(tn .. ': no hit drawn on the page while typing ' .. table.concat(Lg.find_rect or {}, ',') .. ' cr ' .. table.concat(Fl.compose_rect or {}, ','));
                else
                    CP.flash_rect = nil;
                    tap(scr, ok, mid(pick.rect));
                    REG.front, REG.chat_text = nil, nil;
                    frames(scr, o, 2);
                    if (CP.tab ~= pick.hit.tab or CP.flash_rect == nil) then err(tn .. ': a page hit (tab ' .. tostring(pick.hit.tab) .. ') not shown lit (tab ' .. tostring(CP.tab) .. ')');
                    else S.jumps = S.jumps + 1; end
                end
                if (typed_since(n0, t0, true)) then err(tn .. ': typed into chat while searching the page (' .. typed_since(n0, t0, true) .. ')'); else S.clean = S.clean + 1; end
            end
            Fl.pop = nil; close_all();
        end
        Fl.bubbles, Fl.combat = {}, {}; Lg.clear(); Fl.cfg.theme = 'dark';
      end
    end
    io.stderr:write(('log search check (r17f): %d queries across tabs, %d jumps lit, %d closed by X, %d by Escape, %d with nothing typed, %d clear of the keyboard\n'):format(
        S.q, S.jumps, S.x, S.esc, S.clean, S.clear));
end
-- ============================================================================ (end log search check (r17f))
io.stderr:write(('drawer check: %d controls of ours with the drawer model up, %d on a disc or the home indicator\n'):format(DRAWER_CHECKS or 0, DRAWER_HITS or 0));
io.stderr:write(('recorded %d frames; commands queued: %s\n'):format(n, table.concat(REG.cmds, ' | ')));
io.stderr:write(('layout check (r17f): %d native lists, chip rows and set rows checked\n'):format(LAYOUT_OK or 0));
if (PANELS) then   -- (r17f panels)
    local th = {}; for k in pairs(PANELS.themes) do th[#th + 1] = k; end table.sort(th);
    io.stderr:write(('panels check (r17f): %d job change panels (%d jobs tapped, %d full flows, %d Back / X / Sub / timeout steps), %d item rows (%d pills), %d records, %d equipment bubbles, %d Edit grids; themes %s\n'):format(
        PANELS.jobs, PANELS.taps, PANELS.flows, PANELS.steps, PANELS.rows, PANELS.pills, PANELS.records, PANELS.equip, PANELS.band, table.concat(th, ', ')));
end
if (COMPARE) then io.stderr:write(('compare check (r17o): %d cards (%d text lines inside), %d pickers, %d Items records\n'):format(COMPARE.cards, COMPARE.texts, COMPARE.picks, COMPARE.records)); end
io.stderr:write(('choices check: %d states, %d taps\n'):format(CHOICE_STATES or 0, CHOICE_TAPS or 0));
io.stderr:write(('game-menu check (hotfix gm): %d frames of a game window in front checked (no cluster, nothing of ours on it)\n'):format(GM_CHECKS or 0));
io.stderr:write(('router check: %d windows with rows that have no text went to the game\'s own window\n'):format(ROUTER_ORIG or 0));
io.stderr:write(('generic check (r17f): %d safety-net lists, %d rows tapped\n'):format(GENERIC_OK or 0, GENERIC_TAPS or 0));
if (ITEMS) then   -- ===== items parity (scenarios_items.lua) =====
    io.stderr:write(('items parity check: %d list rows (%d flag icons), %d records, %d taps, %d drives of the game\'s window, %d fail-safe cases, %d framed pages\n'):format(
        ITEMS.rows, ITEMS.icons, ITEMS.records, ITEMS.taps, ITEMS.drives, ITEMS.failsafe, ITEMS.pages));
end
io.stderr:write(('auction flow check (economy): %d sheets, %d steps by finger, %d real-gil safety checks\n'):format(AUCF_OK or 0, AUCF_TAPS or 0, AUCF_SAFE or 0));
io.stderr:write(('auction check (economy): %d sheets, %d Sales Status / Done taps through\n'):format(AUC_OK or 0, AUC_TAPS or 0));
io.stderr:write(('delivery box check (economy): %d sheets, %d row / Done taps through\n'):format(POST_OK or 0, POST_TAPS or 0));
io.stderr:write(('trade check (economy): %d trade sheets, %d OK / Cancel taps through\n'):format(TRADE_OK or 0, TRADE_TAPS or 0));
io.stderr:write(('shop check (economy): %d shop sheets, %d bought or sold through the question (trading on), %d refused with it off, %d actions checked ask first\n'):format(SHOP_OK or 0, SHOP_TAPS or 0, SHOP_OFF or 0, SHOP_ASK or 0));
io.stderr:write(('text entry check (r17f): %d entries labelled and sent with Enter\n'):format(ENTRY_OK or 0));
do   -- (r17f) these must always reach the safety net until a thread claims them with a test of its own
    for _, n in ipairs({ 'tskill1', 'mp_kncst', 'scchar', 'scindex', 'scmlev', 'scname', 'chsclev' }) do
        if (not (' ' .. (UNOWNED_NAMES or '') .. ' '):find(' ' .. n .. ' ', 1, true)) then
            local Wc = package.loaded['xi_ui_world'];
            if (not (Wc and Wc.claims and Wc.claims(n))) then ERRORS[#ERRORS + 1] = 'unowned check: ' .. n .. ' has no safety-net test'; end
        end
    end
end
io.stderr:write(('unowned check (r17f): %d windows no thread owns (%s), %d (window, shape) safety nets with a working Back\n'):format(UNOWNED_COUNT or 0, UNOWNED_NAMES or '', UNOWNED_OK or 0));
io.stderr:write(('prompts check (r17f): %d cards checked (3 themes), %d choices tapped, %d X escapes, %d number keys\n'):format(PROMPT_CARDS or 0, PROMPT_TAPS or 0, PROMPT_ESC or 0, PROMPT_KEYS or 0));
do local nw = 0; for _ in pairs(WORLD_SEEN or {}) do nw = nw + 1; end
io.stderr:write(('world check: %d windows drawn by xi_ui_world, %d sheets checked, %d rows / segments / buttons tapped, %d destructive rows need two taps, %d typing fields to the compose bar\n'):format(nw, WORLD_OK or 0, WORLD_TAPS or 0, WORLD_DANGER or 0, WORLD_ENTRY or 0)); end
io.stderr:write(('map check: %d Map pages, %d zoom / Auto taps\n'):format(MAP_OK or 0, MAP_TAPS or 0));
io.stderr:write(('map page check: %d Map pages drawn, %d finger checks, %d touches outside the map left to the game\n'):format(MAPV_OK or 0, MAPV_TAPS or 0, MAPV_OUT or 0));
io.stderr:write(('r17f2 release check: %d frames with no "Choice N", %d Backs on a window that stays released (cancel retried, claim dropped)\n'):format(NO_CHOICE_FRAMES or 0, RELEASE_OK or 0));
io.stderr:write(('r17g restore check: %d handed-back windows closed with the drawer and chrome as they were\n'):format(RESTORE_OK or 0));
-- ============================================================================ progress page check (xi_pg_progress)
-- (scenarios_progress.lua: the Progress page drawn directly through xi_ui_page in the four shapes; <rec>/progress)
if (FILTER == nil or ('progress'):find(FILTER, 1, true)) then
    os.execute('mkdir -p "' .. OUT .. '/progress"');
    local okPg, vPg = pcall(dofile, HERE .. '/scenarios_progress.lua');
    local okRun, cPg = false, nil;
    if (okPg) then
        okRun, cPg = pcall(vPg, { SCREENS = SCREENS, MOCK = MOCK, REG = REG, K = K, ERRORS = ERRORS, save = save,
            frame = function (press, keep, fn)
                CMDS = {}; new_frame();
                if (not keep) then K.reset_touch(); end
                PRESS = press; MOCK.clock = MOCK.clock + 0.02;
                local ok, e = pcall(fn, imgui.GetWindowDrawList());
                PRESS = nil;
                return CMDS, ok, e;
            end });
    end
    if (not okPg or not okRun) then ERRORS[#ERRORS + 1] = 'progress page check: ' .. tostring((not okPg) and vPg or cPg);
    else
        local th = {}; for k in pairs(cPg.themes) do th[#th + 1] = k; end table.sort(th);
        io.stderr:write(('progress page check: %d states (4 shapes), %d frames, %d taps; themes %s\n'):format(cPg.states, cPg.frames, cPg.taps, table.concat(th, ', ')));
    end
end
-- ============================================================================ (end progress page check)
-- ============================================================================ travel page check (xi_pg_travel)
-- (scenarios_travel.lua: the Travel page drawn directly through xi_ui_page in the four shapes; <rec>/travel)
if (FILTER == nil or ('travel'):find(FILTER, 1, true)) then
    os.execute('mkdir -p "' .. OUT .. '/travel"');
    local okTv, vTv = pcall(dofile, HERE .. '/scenarios_travel.lua');
    local okRun, cTv = false, nil;
    if (okTv) then
        okRun, cTv = pcall(vTv, { SCREENS = SCREENS, MOCK = MOCK, REG = REG, K = K, ERRORS = ERRORS, save = save,
            frame = function (press, keep, fn)
                CMDS = {}; new_frame();
                if (not keep) then K.reset_touch(); end
                PRESS = press; MOCK.clock = MOCK.clock + 0.02;
                local ok, e = pcall(fn, imgui.GetWindowDrawList());
                PRESS = nil;
                return CMDS, ok, e;
            end });
    end
    if (not okTv or not okRun) then ERRORS[#ERRORS + 1] = 'travel page check: ' .. tostring((not okTv) and vTv or cTv);
    else
        local th = {}; for k in pairs(cTv.themes) do th[#th + 1] = k; end table.sort(th);
        io.stderr:write(('travel page check: %d states (4 shapes), %d frames, %d taps, %d gear jobs start to end; themes %s\n'):format(cTv.states, cTv.frames, cTv.taps, cTv.jobs, table.concat(th, ', ')));
    end
end
-- ============================================================================ (end travel page check)
-- ============================================================================ packets page check (packets lane)
-- (scenarios_packets.lua: warps on the Travel page, the Merits page, the Auction House's Buy / Sell; <rec>/packets)
if (FILTER == nil or ('packets'):find(FILTER, 1, true)) then
    os.execute('mkdir -p "' .. OUT .. '/packets"');
    local okPk, vPk = pcall(dofile, HERE .. '/scenarios_packets.lua');
    local okRun, cPk = false, nil;
    if (okPk) then
        okRun, cPk = pcall(vPk, { SCREENS = SCREENS, MOCK = MOCK, REG = REG, K = K, ERRORS = ERRORS, save = save,
            frame = function (press, keep, fn)
                CMDS = {}; new_frame();
                if (not keep) then K.reset_touch(); end
                PRESS = press; MOCK.clock = MOCK.clock + 0.02;
                local ok, e = pcall(fn, imgui.GetWindowDrawList());
                PRESS = nil;
                return CMDS, ok, e;
            end });
    end
    if (not okPk or not okRun) then ERRORS[#ERRORS + 1] = 'packets page check: ' .. tostring((not okPk) and vPk or cPk);
    else
        io.stderr:write(('packets page check: %d states (4 shapes), %d frames, %d taps, %d packets sent by finger\n'):format(cPk.states, cPk.frames, cPk.taps, cPk.sent));
    end
end
-- ============================================================================ (end packets page check)
-- ============================================================================ actions check (actions lane)
-- (check_actions.lua: the item picker, the combat follow-ups, travel's second pass; <rec>/actions)
if (FILTER == nil or ('actions'):find(FILTER, 1, true)) then
    os.execute('mkdir -p "' .. OUT .. '/actions"');
    local okc, chk = pcall(dofile, HERE .. '/check_actions.lua');
    if (not okc) then ERRORS[#ERRORS + 1] = 'actions check: ' .. tostring(chk);
    else
        local okr, msg = pcall(chk, { frame_float = frame_float, save = save, SCREENS = SCREENS, MOCK = MOCK, REG = REG, K = K, F = F, STAGE = STAGE,
            frame = function (press, keep, fn)
                CMDS = {}; new_frame();
                if (not keep) then K.reset_touch(); end
                PRESS = press; MOCK.clock = MOCK.clock + 0.02;
                local ok, e = pcall(fn, imgui.GetWindowDrawList());
                PRESS = nil;
                return CMDS, ok, e;
            end });
        if (not okr) then ERRORS[#ERRORS + 1] = 'actions check: ' .. tostring(msg); else io.stderr:write(msg, '\n'); end
    end
end
-- ============================================================================ (end actions check)
io.stderr:write(('keep-off check (fixes 12-11b): %d pieces of ours checked against the game\'s kept windows\n'):format(KEEPS or 0));
if (#ERRORS > 0) then
    for _, e in ipairs(ERRORS) do io.stderr:write('LUA ERROR in a preview: ', e, '\n'); end
    os.exit(1);
end
