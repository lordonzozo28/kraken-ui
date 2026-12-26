-- band_real.lua (round 7): the staged shared xi_band.lua and readout.lua themselves, loaded on stubs of their
-- other libraries, drawing a job page's header and tiles and the readout into the recorder (run.lua's emit).
-- Also: band_real.equal(a, b): the same tiles and header drawn by two copies (the phone's and the staged) with
-- Full UI's iOS look off - their draw calls compared one by one (proof that off draws as before).
-- Preview tooling only (never shipped to the phone).
local M = {};

local function rgba(r, g, b, a) return (a or 255) * 16777216 + (b or 0) * 65536 + (g or 0) * 256 + (r or 0); end
local function colv(c, a)
    if (type(c) == 'table') then return rgba(c[1], c[2], c[3], a or c[4] or 255); end
    return c or rgba(255, 255, 255, a or 255);
end

-- a stub library: every field a function doing nothing (and nil), save what is given
local function stub(fields)
    return setmetatable(fields or {}, { __index = function (t, k) local f = function () return nil; end; rawset(t, k, f); return f; end });
end

-- env: a fresh environment for one copy (its own require, imgui and stubs); emit(...) records, textw(s) widths at 18
local function make_env(emit, textw, ios_on, state)
    local fscale = 1.0;
    local cursor = { 0, 0 };
    local imgui = {
        GetFontSize = function () return 18 * fscale; end,
        SetWindowFontScale = function (s) fscale = s; end,
        SetCursorScreenPos = function (p) cursor = { p[1], p[2] }; end,
        GetCursorScreenPos = function () return cursor[1], cursor[2]; end,
        InvisibleButton = function (id, sz) emit('zone', id, { cursor[1], cursor[2] }, { sz[1], sz[2] }); return false; end,
        IsItemActive = function () return state.down_id ~= nil and false; end,
        IsMouseDown = function () return false; end, IsMouseReleased = function () return false; end,
        Dummy = function () end, TextColored = function (c, s) emit('text', { cursor[1], cursor[2] }, 12, rgba(255, 128, 100), s, 'regular'); end,
        PushID = function () end, PopID = function () end,
        GetMouseDragDelta = function () return 0, 0; end,
    };
    local C = setmetatable({ white = { 255, 255, 255 }, dim = { 150, 160, 190 }, gold = { 255, 207, 107 }, cyan = { 120, 220, 255 },
        amber = { 255, 190, 90 }, green = { 120, 235, 180 }, tp_a = { 120, 190, 255 }, tp_b = { 40, 90, 170 }, tpws_a = { 255, 215, 120 },
        tpws_b = { 170, 110, 30 } }, { __index = function () return { 200, 200, 200 }; end });
    local function tw(s) return textw(tostring(s), 'semibold') * fscale; end
    local function text(dl, x, y, c, s, a) dl:AddText({ x, y }, colv(c, a), tostring(s)); end
    local skin = stub({
        C = C, rgba = rgba, v2 = function (a, b) if (type(a) == 'table') then return a[1] or a.x, a[2] or a.y; end return a, b; end,
        with_alpha = function (c, a) return colv(c, a); end,
        text = text,
        text_center = function (dl, x, y, w, c, s, a) text(dl, x + math.floor((w - tw(s)) / 2), y, c, s, a); end,
        text_right = function (dl, xr, y, c, s, a) text(dl, xr - tw(s), y, c, s, a); end,
        text_w = tw, fit = function (s) return s; end,
        gradient = function (dl, x, y, w, h, top, bot, a) dl:AddRectFilledMultiColor({ x, y }, { x + w, y + h }, colv(top, a), colv(top, a), colv(bot, a), colv(bot, a)); end,
        strip = function (dl, x, y, w, h, f, a, b) dl:AddRectFilled({ x, y }, { x + w, y + h }, rgba(20, 20, 40, 255), 2); dl:AddRectFilled({ x, y }, { x + w * f, y + h }, colv(a), 2); end,
        image = function (dl, ref, x, y, w, h) dl:AddImage(ref, { x, y }, { x + w, y + h }); end,
        fmt_cd = function (cd) return ('%d'):format(math.ceil(cd)); end,
        asset = function () error('no art'); end, status_icon = function (id) return 'STATUS:' .. id; end,
        GILT = { 200, 170, 110 },
    });
    local XL = stub({ cell = function () return nil; end, round = function () return false; end, fan = function () return false; end, on = function () return false; end,
        finish = function () end });
    local XT = stub({ text = function (tp) return 'TP ' .. tostring(tp); end });
    local libs = {
        imgui = imgui, chat = stub(), xi_skin = skin, xi_util = stub({ my_id = function () return 1; end }), xi_actions = stub(), xi_tp = XT, xi_land = XL, xi_mb = stub(),
        xi_burst = stub(), xi_wsready = stub(), xi_fx = stub({ SC_COLOR = {} }), xi_icons = stub(), xi_chain = stub({ tracker = function () return stub(); end, burst = { Fusion = { 'Fire', 'Light' } } }),
        common = true,
        xi_usable = stub({ cfg = {}, leveling = function () return false; end, owns = function () return false; end,
            other_ws = function (have) return have; end, pages = function (_, pages) return pages; end }),
    };
    local env = setmetatable({}, { __index = _G });
    env.require = function (n)
        local v = libs[n];
        if (v == nil) then error('no ' .. n .. ' in the preview'); end
        return v;
    end
    -- (round 9) the phone's shapes: an ImFont and the ImVec2 it measures are USERDATA there (a table here hid the round 8 bug)
    local function vec2(x, y)
        local u = newproxy(true);
        local m = getmetatable(u);
        m.__index = function (_, k) if (k == 'x') then return x; elseif (k == 'y') then return y; end return nil; end
        m.__tostring = function () return ('ImVec2(%g, %g)'):format(x, y); end
        return u;
    end
    local function font(wt)
        local u = newproxy(true);
        local m = getmetatable(u);
        local fields = { wt = wt, CalcTextSizeA = function (_, size, _, _, str) return vec2(textw(tostring(str), wt) * size / 18, size); end };
        m.__index = function (_, k) local v = fields[k]; return v; end
        return u;
    end
    env.xi = { ui = { fullui_ios = function () return ios_on; end }, panel = { readout = function (fn) state.readout = fn; return true; end,
        font = function (wt) return font(wt or 'regular'); end } };
    if (ios_on == nil) then env.xi.ui.fullui_ios = nil; end   -- (an older host: none)
    env.ashita = { events = { register = function (ev, name, fn) state.events = state.events or {}; state.events[ev] = fn; end } };
    env.addon = { name = 'readout' };
    env.AshitaCore = stub();
    env.os = setmetatable({ clock = function () return 100.0; end }, { __index = os });
    return env, imgui;
end

local function load_in(path, env)
    local f = assert(loadfile(path));
    setfenv(f, env);
    return f();
end

-- a dl that records in band points mapped to the screen: x' = ox + x * s
local function proxy(emit, ox, oy, s, imgui)
    local function T(p) return { ox + (p[1] or p.x) * s, oy + (p[2] or p.y) * s }; end
    local d = {};
    function d:AddRectFilled(a, b, c, r) emit('rectf', T(a), T(b), c, (r or 0) * s, 0); end
    function d:AddRect(a, b, c, r, fl, t) emit('rect', T(a), T(b), c, (r or 0) * s, 0, (t or 1) * s); end
    function d:AddLine(a, b, c, t) emit('line', T(a), T(b), c, (t or 1) * s); end
    function d:AddCircle(c, r, col, n, t) emit('circle', T(c), r * s, col, (t or 1) * s); end
    function d:AddCircleFilled(c, r, col) emit('circlef', T(c), r * s, col); end
    function d:AddText(p, c, str, a4, a5)
        if (type(p) ~= 'table' or p[1] == nil and p.x == nil) then   -- (round 8) AddText(font, size, pos, col, str): the system font
            local f, size = p, c;
            emit('text', T(str), size * s, a4, a5, ((type(f) == 'table' or type(f) == 'userdata') and f.wt) or 'regular');
            return;
        end
        emit('text', T(p), imgui.GetFontSize() * s, c, str, 'semibold');
    end
    function d:AddImage(ref, a, b) emit('rectf', T(a), T(b), rgba(90, 90, 96, 255), 4 * s, 0); end
    function d:AddRectFilledMultiColor(a, b, c1, c2, c3, c4) emit('grad', T(a), T(b), c1, c2, c3, c4); end
    return d;
end

-- the page: xi_band's header and twelve tiles in a few states, laid out at w / s x h / s, drawn at (x, y) scaled s
local SPELLS = {
    { label = 'Thunder VI' }, { label = 'Blizzard VI', tone = 'gold' }, { label = 'Aspir III' }, { label = 'Stun', cd = 24 },
    { label = 'Sleepga II', dim = true }, { label = 'Mana Wall', on = true }, { label = 'Manawell', lit = true }, { label = 'Death' },
    { label = 'Burn', tone = 'violet' }, { label = 'Drown', tone = 'red' }, { label = 'Klimaform' }, { label = 'Elemental Seal', badge = 'x2' },
};
function M.page(path, emit, textw, x, y, w, h, s, ios_on)
    local state = {};
    local env, imgui = make_env(emit, textw, ios_on, state);
    local K = load_in(path, env);
    local dl = proxy(emit, x, y, s, imgui);
    local lw, lh = w / s, h / s;
    imgui.SetWindowFontScale(0.62); K.font_scale = 0.62;
    local st = { tp = 1240, tp_bonus = 0, now = 100, pulse = 0 };
    local pages = { { name = 'Nukes' }, { name = 'Enfeebles' }, { name = 'Buffs' } };
    local yy = K.header(dl, 4, 2, lw - 8, st, pages, nil, {});
    local rows, gap = 3, 4;
    local rh = math.floor((lh - yy - 6 - gap * (rows - 1)) / rows);
    local tw = math.floor((lw - 8 - gap * 3) / 4);
    for i, o in ipairs(SPELLS) do
        local c, r = (i - 1) % 4, math.floor((i - 1) / 4);
        local oo = {}; for k, v in pairs(o) do oo[k] = v; end
        K.tile(dl, '##t' .. i, 4 + c * (tw + gap), yy + 2 + r * (rh + gap), tw, rh, oo);
    end
    return K;
end

-- the readout (the staged readout.lua's own draw, its test target and hit) at (x, y, w, h)
function M.readout(path, emit, textw, x, y, w, h, ios_on)
    local state = {};
    local env, imgui = make_env(emit, textw, ios_on, state);
    -- (common's string:args, which its command handler uses)
    string.args = string.args or function (str) local t = {}; for a in str:gmatch('%S+') do t[#t + 1] = a; end return t; end
    env.U = nil;
    load_in(path, env);
    if (state.events and state.events.command) then state.events.command({ command = '/readout test' }); end
    if (state.events and state.events.d3d_present) then state.events.d3d_present(); end
    if (state.readout == nil) then
        -- (its sync shows it only with a character: show it here)
        error('readout: not registered');
    end
    imgui.SetCursorScreenPos({ 0, 0 });
    state.readout_dl = proxy(emit, x, y, 1, imgui);
    imgui.GetWindowDrawList = function () return state.readout_dl; end
    state.readout(w, h);
end

-- the same drawing by two copies with the iOS look off (fullui_ios false, and an older host without it): equal?
function M.equal(path_a, path_b, textw, which)
    local function rec(path, ios_on)
        local out = {};
        local function emit(...) local t = { ... }; for i, v in ipairs(t) do if (type(v) == 'table') then t[i] = table.concat((function () local o = {}; for _, z in ipairs(v) do o[#o + 1] = ('%.3f'):format(z); end return o; end)(), ','); end end out[#out + 1] = table.concat((function () local o = {}; for _, z in ipairs(t) do o[#o + 1] = tostring(z); end return o; end)(), ' '); end
        if (which == 'readout') then M.readout(path, emit, textw, 10, 600, 200, 80, ios_on);
        else M.page(path, emit, textw, 300, 400, 300, 166, 0.8, ios_on); end
        return out;
    end
    for _, mode in ipairs({ false, 'none' }) do
        local on = (mode ~= 'none') and mode or nil;
        local a, b = rec(path_a, on), rec(path_b, on);
        if (#a ~= #b) then return false, ('%s %s: %d calls, %d'):format(which, tostring(mode), #a, #b); end
        for i = 1, #a do if (a[i] ~= b[i]) then return false, ('%s %s: call %d: %s | %s'):format(which, tostring(mode), i, a[i], b[i]); end end
    end
    return true, which .. ': equal';
end

M.make_env, M.load_in, M.proxy, M.stub = make_env, load_in, proxy, stub;
return M;
