-- xi_pg_config.lua (fullui-config): the game's Config menu as one native page, in the one frame (xi_ui_page), the way
-- Windower's Config plugin and Ashita's config addons do it: the client's settings read and set directly, never the
-- game's Config windows opened and driven.
--   Data: xi.ui.config_get() (lua_xi.c u_config_get): the game's config table (each setting's value, least, most,
--   default), the Chat Filters' and Effects' rows with the game's own names, Character Information, the game's Config
--   strings. Writes: xi.ui.config_set(id, v) is the game's own CONFIG_SET (it clamps and runs the setting's own
--   callback, as the window's item does); config_cycle('chat' | 'effects', row), config_charinfo(v) and
--   config_stylelock(v) are the game's own window code. All run on the game thread at the safe point, guarded.
--   Saved as the game saves its Config: into the character's cnf.dat at logout (and when the app goes to the back).
--   Not here: Gamepad and Key Assignment (the app's own controller settings), the lobby's settings.
--   The map of every item to its setting: docs/fullui-config.md.
local K = require('xi_ui_ios');
local G = require('xi_ui_game');
local C = K.C;
local bit = bit or require('bit');

local P = { stack = {}, log_win = 1, msg = nil };

-------------------------------------------------------------------------------- the data

local D = { t = nil, why = nil, at = -1 };
local function now() local ok, t = pcall(G.now); return ok and t or os.clock(); end
local function data()
    local t = now();
    if (D.at < 0 or t - D.at > 0.25 or t < D.at) then
        D.at = t;
        if (xi and xi.ui and xi.ui.config_get) then
            local ok, r, why = pcall(xi.ui.config_get);
            if (ok) then D.t, D.why = r, why; else D.t, D.why = nil, 'error'; end
        else D.t, D.why = nil, 'none'; end
    end
    return D.t;
end
P.refresh = function () D.at = -1; end

local function val(id) local d = data(); return d and d.v and d.v[id]; end
local function lo(id) local d = data(); return d and d.lo and d.lo[id]; end
local function hi(id) local d = data(); return d and d.hi and d.hi[id]; end
local function str(sid, fb) local d = data(); local s = d and d.str and d.str[sid]; return (s and s ~= '') and s or fb; end

local function said(ok, why, what)
    if (ok) then P.msg = nil; K.haptic('light'); if (P.flog) then pcall(P.flog, what); end
    else P.msg = { t = now() + 4, s = tostring(why or 'The game did not take it') }; K.haptic('warning');
        if (P.flog) then pcall(P.flog, what .. ': ' .. tostring(why)); end end
    P.refresh();
end
local function set(id, v)
    if (not (xi and xi.ui and xi.ui.config_set)) then return; end
    local okc, ok, why = pcall(xi.ui.config_set, id, v);
    if (not okc) then ok, why = false, 'error'; end
    if (ok and D.t and D.t.v) then D.t.v[id] = v; end
    said(ok, why, 'set ' .. id .. ' = ' .. tostring(v));
end
local function call(fn, what, ...)
    if (not (xi and xi.ui and xi.ui[fn])) then return; end
    local okc, ok, why = pcall(xi.ui[fn], ...);
    if (not okc) then ok, why = false, 'error'; end
    said(ok, why, what);
end

-------------------------------------------------------------------------------- the rows

local T = function () return K.T; end
local function title_at(dl, x, y, w, size, s, col) K.text(dl, x, y, size, col or C.label, K.fit(s, size, w)); end

-- a two-line row: its title, the choices under it (iOS's segmented look; each segment's finger area is its own cell)
local SEG_H = 74;
local function seg_row(key, title, items, sel, pick, sub)
    return { key = nil, title = title, h = SEG_H, draw = function (dl, x, y, w, h, row)
        local t = K.T;
        title_at(dl, x, y + 9, w, t.body, title);
        if (sub) then K.text_r(dl, x + w, y + 11, t.footnote, C.label2, K.fit(sub, t.footnote, w * 0.45)); end
        local sy, sh = y + 34, 30;
        local n = #items;
        local r = 8;
        K.rect(dl, x, sy, w, sh, C.track, r);
        local sw = (w - 4) / n;
        for i = 1, n do
            local sx = x + 2 + (i - 1) * sw;
            local on = (i == sel);
            if (on) then K.rect(dl, sx, sy + 2, sw, sh - 4, C.seg_on, r - 2);
            elseif (i > 1 and i ~= (sel or -9) + 1) then dl:AddLine({ sx, sy + sh * 0.28 }, { sx, sy + sh * 0.72 }, C.sep, 1); end
            local z = row.z;
            local inside = row.clip == nil or (sy >= row.clip[1] and sy + sh <= row.clip[2]);
            local pressed = inside and z and K.hit(z, 'press', sx, sy - 6, sw, sh + 12);
            local wt = on and 'semibold' or 'regular';
            K.text_c(dl, sx, K.vc(sy, sh, t.footnote), sw, t.footnote, pressed and C.label2 or C.label, K.fit(items[i], t.footnote, sw - 6, wt), wt);
            if (inside and z and not on and K.hit(z, 'tap', sx, sy - 6, sw, sh + 12)) then pick(i); end
        end
    end };
end

-- a setting of a few values: { { label, value }, ... }
local function seg_id(title, id, opts, sub)
    local v = val(id);
    local items, sel = {}, nil;
    for i, o in ipairs(opts) do items[i] = o[1]; if (o[2] == v) then sel = i; end end
    return seg_row('s' .. id, title, items, sel, function (i) set(id, opts[i][2]); end, sub);
end

-- an on / off setting (on: the value that means ON in the game's window)
local function switch_id(title, id, on, off, sub)
    local v = val(id);
    local is_on = (v == on);
    return { key = 'w' .. id, title = title, sub = sub, h = sub and 50 or nil, switch = is_on, toggle = function () set(id, is_on and off or on); end,
        draw = function (dl, x, y, w, h, row)
            local t = K.T;
            K.switch(dl, 'cfg' .. id, x + w - 51, y + (h - 31) * 0.5, row.switch);
            local tw = w - 51 - 12;
            if (row.sub) then
                local ty = y + (h - t.body - t.footnote - 3) * 0.5;
                title_at(dl, x, ty, tw, t.body, row.title);
                title_at(dl, x, ty + t.body + 3, tw, t.footnote, row.sub, C.label2);
            else title_at(dl, x, K.vc(y, h, t.body), tw, t.body, row.title); end
        end };
end

-- a bit of a packed setting (id 153: Icon Type, Target Expressions, Furniture Camera Collision): the whole value set
local function bit_on(id, b) local v = val(id); return v ~= nil and bit.band(v, bit.lshift(1, b)) ~= 0; end
local function set_bit(id, b, on)
    local v = val(id);
    if (v == nil) then return; end
    local m = bit.lshift(1, b);
    set(id, on and bit.bor(v, m) or bit.band(v, bit.bnot(m)));
end
local function switch_bit(title, id, b, on_when_set, sub)
    local s = bit_on(id, b);
    local is_on = (s == on_when_set);
    local row = switch_id(title, id, -1, -2, sub);
    row.key, row.switch = 'b' .. id .. '_' .. b, is_on;
    row.toggle = function () set_bit(id, b, not s); end;
    return row;
end

-- a number: its title, − value +, a step; fmt(v) the text
local function step_row(key, title, v, lo_, hi_, step, fmt, put, sub)
    return { key = nil, title = title, sub = sub, h = sub and 52 or nil, draw = function (dl, x, y, w, h, row)
        local t = K.T;
        local bw, bh = 40, 30;
        local by = y + (h - bh) * 0.5;
        local vs = (v == nil) and '—' or fmt(v);
        local vw = math.max(48, K.tw(vs, t.body, 'semibold') + 12);
        local px = x + w - bw;
        local vx = px - vw;
        local mx = vx - bw;
        local inside = row.clip == nil or (by >= row.clip[1] and by + bh <= row.clip[2]);
        local z = row.z;
        local function btn(bx, label, can, delta)
            local pressed = inside and can and z and K.hit(z, 'press', bx - 2, by - 7, bw + 4, bh + 14);
            K.rect(dl, bx, by, bw, bh, pressed and C.fill2 or C.fill, 8);
            local col = can and C.label or C.label3;
            local cx, cy = bx + bw * 0.5, by + bh * 0.5;
            if (label == '-') then dl:AddLine({ cx - 7, cy }, { cx + 7, cy }, col, 2);
            else K.glyph(dl, 'plus', cx, cy, 20, col, 2); end
            if (inside and can and z and K.hit(z, 'tap', bx - 2, by - 7, bw + 4, bh + 14)) then put(delta); end
        end
        btn(mx, '-', v ~= nil and v > lo_, -step);
        K.text_c(dl, vx, K.vc(by, bh, t.body), vw, t.body, C.label, vs, 'semibold');
        btn(px, '+', v ~= nil and v < hi_, step);
        local tw = mx - x - 8;
        if (sub) then
            local ty = y + (h - t.body - t.footnote - 3) * 0.5;
            title_at(dl, x, ty, tw, t.body, title);
            title_at(dl, x, ty + t.body + 3, tw, t.footnote, sub, C.label2);
        else title_at(dl, x, K.vc(y, h, t.body), tw, t.body, title); end
    end };
end
local function step_id(title, id, step, fmt, sub, lo0, hi0)
    local v = val(id);
    local l, h = lo(id) or lo0 or 0, hi(id) or hi0 or 100;
    if (h == -1) then h = hi0 or 100; end
    l, h = math.max(l, lo0 or l), math.min(h, hi0 or h);
    return step_row('n' .. id, title, v, l, h, step or 1, fmt or tostring, function (d)
        local n = math.max(l, math.min(h, (v or l) + d));
        if (d > 1 or d < -1) then n = math.max(l, math.min(h, math.floor(((v or l) + d) / math.abs(d) + 0.5) * math.abs(d))); end
        if (n ~= v) then set(id, n); end
    end, sub);
end
local pct = function (v) return v .. '%'; end

-- a row that opens a deeper view
local function link(key, title, sub, glyph, col, open)
    return { key = key, title = title, sub = sub, h = sub and 50 or nil, chevron = true, icon = glyph, icon_bg = col, isz = 30, toggle = open };
end
local function push(view, args) P.stack[#P.stack + 1] = { view = view, args = args }; K.scroll_reset('pg_config'); end

-------------------------------------------------------------------------------- the views

local V = {};

-- the game's Config tabs, iOS Settings' way: grouped, each its own page
local TABS = {
    { 'gameplay', 'Gameplay & Sound', 'speaker', 'red', 'Gameplay' },
    { 'display', 'Display', 'sparkle', 'indigo', 'Misc.' },
    { 'interface', 'Interface', 'sliders', 'gray', 'Misc. 2' },
    { 'style', 'Effects & Style', 'sword', 'orange', 'Misc. 3' },
    { 'keyboard', 'Keyboard & Terms', 'keyboard', 'teal', 'Misc. 4' },
    { 'camera', 'Camera & Mouse', 'target', 'green', 'Mouse/Camera' },
    { 'global', 'Global', 'globe', 'tint', 'Global' },
    { 'windows', 'Chat Windows', 'chat', 'tint', 'Windows' },
    { 'log', 'Chat Log', 'list', 'purple', 'Log' },
    { 'filters', 'Chat Filters', 'shield', 'pink', 'Chat Filters' },
    { 'colors', 'Text Colors', 'pencil', 'yellow', 'Font Colors' },
    { 'effects', 'Effect Filters', 'bolt', 'orange', 'Effects' },
};
local BY = {};
for _, t in ipairs(TABS) do BY[t[1]] = t; end
P.TABS = TABS;

function V.root()
    local function rows(keys)
        local out = {};
        for _, k in ipairs(keys) do
            local t = BY[k];
            out[#out + 1] = link(k, t[2], nil, t[3], C[t[4]] or C.tint, function () push(k); end);
        end
        return out;
    end
    return {
        { header = 'Game', rows = rows({ 'gameplay', 'display', 'interface', 'style', 'keyboard', 'camera', 'global' }) },
        { header = 'Chat', rows = rows({ 'windows', 'log', 'filters', 'colors', 'effects' }),
            footer = 'Saved with your character, as the game saves them.' },
        { header = 'Elsewhere', rows = { { key = nil, title = 'Gamepad, Key Assignment', value = 'The app\'s controls', disabled = true } } },
    };
end

function V.gameplay()
    return {
        { header = 'Sound', rows = { step_id('Sound effects', 9, 5, pct), step_id('Music', 10, 5, pct) } },
        { header = 'Gamma', rows = { step_id('Red', 55, 5), step_id('Green', 56, 5), step_id('Blue', 57, 5) }, footer = 'The picture\'s brightness, each colour (50 is the game\'s own).' },
        { header = 'Battle', rows = { switch_id('Auto-target', 7, 0, 1, 'A new target when yours is defeated') } },
        { header = 'Inventory', rows = { switch_id('Sort automatically', 154, 1, 0), seg_id('Sort type', 202, { { 'Type 1', 0 }, { 'Type 2', 1 } }) } },
    };
end

function V.display()
    local d = data() or {};
    local ci = d.charinfo;
    local rows = {
        seg_id('Damage shown', 19, { { 'Log', 0 }, { 'Both', 1 }, { 'Screen', 2 } }),
        seg_row('charinfo', 'Character information', { 'Show', 'Hide' }, (ci == 0) and 1 or ((ci == 1) and 2 or nil),
            function (i) call('config_charinfo', 'charinfo = ' .. (i - 1), i - 1); end, 'Others can check you'),
        seg_id('Shadows', 58, { { 'High', 2 }, { 'Normal', 0 }, { 'Off', 1 } }),
        switch_id('Weather effects', 59, 1, 0),
        step_id('Characters shown', 60, 1, nil, 'The most drawn at once', 25, 51),
        seg_row('icon', 'Icon type', { 'Type 1', 'Type 2' }, (val(153) == nil) and nil or (bit_on(153, 2) and 1 or 2),
            function (i) set_bit(153, 2, i == 1); end),
        seg_id('Others\' armor', 165, { { 'Normal', 0 }, { 'Static', 1 } }),
    };
    return { { rows = rows } };
end

function V.interface()
    return {
        { header = 'Picture', rows = {
            step_id('Clipping plane', 62, 1, nil, 'How far away things are drawn', 0, 25),
            step_id('Animation frame rate', 64, 1, nil, nil, 0, 3),
            step_id('Background aspect ratio', 67, 1, nil, nil, 0, 5),
            switch_id('Footstep effects', 63, 0, 1) } },
        { header = 'Keyboard and macros', rows = {
            seg_id('Keyboard size', 66, { { 'Full', 0 }, { 'Compact 1', 1 }, { 'Compact 2', 2 } }),
            seg_id('Macro palette size', 157, { { 'Full', 0 }, { 'Compact', 1 } }),
            seg_id('Macro palette position', 158, { { 'Dynamic', 0 }, { 'Static', 1 } }) },
            footer = 'Key Assignment is the app\'s own controller settings.' },
    };
end

function V.style()
    local d = data() or {};
    local sl = val(191);
    local rows = {
        switch_id('Weapon effect', 190, 0, 1),
        seg_row('stylelock', 'Style lock', { 'Normal', 'Static' }, (sl == nil) and nil or ((sl ~= 0) and 2 or 1),
            function (i) if (d.stylelock == false) then said(false, 'Not on this build', 'stylelock'); return; end
                call('config_stylelock', 'stylelock = ' .. (i - 1), i - 1); end),
        switch_id('Area display', 192, 1, 0, 'The area\'s name as you enter it'),
        switch_bit('Target expressions', 153, 7, false),
        switch_id('Party status icons', 194, 1, 0),
        switch_id('Timer display', 195, 1, 0),
        switch_bit('Furniture camera collision', 153, 6, false),
    };
    return { { rows = rows } };
end

function V.keyboard()
    return {
        { rows = { seg_id('Software keyboard', 201, { { 'Off', 0 }, { 'Full', 1 }, { 'Compact', 2 } }) },
            footer = 'On the phone the app types with iOS\'s own keyboard.' },
        { rows = { seg_id('Term filter', 206, { { 'On', 1 }, { 'Name only', 2 }, { 'Off', 0 } }) } },
    };
end

function V.camera()
    local inv = function (t, id) return switch_id(t, id, 1, 0); end
    return {
        { rows = { seg_id('Camera view', 145, { { 'Normal', 0 }, { 'Chase', 1 } }),
            seg_id('Mouse control', 144, { { 'Type 1', 0 }, { 'Type 2', 1 } }),
            switch_id('Screen edge panning', 143, 0, 1) } },
        { header = 'Third person', rows = { inv('Invert up and down', 140), inv('Invert left and right', 139) } },
        { header = 'First person', rows = { inv('Invert up and down', 142), inv('Invert left and right', 141) } },
    };
end

function V.global()
    local v = val(65);
    local opts = { -1, 10, 15, 20, 25, 30, 35, 40, 45, 50, 55, 60 };
    local at = 1;
    for i, o in ipairs(opts) do if (o == v) then at = i; end end
    local ad = step_row('n65', 'Auto disconnect', (v == nil) and nil or at, 1, #opts, 1,
        function (i) return (opts[i] == -1) and 'Off' or (opts[i] .. ' min'); end,
        function (d) local i = math.max(1, math.min(#opts, at + d)); if (opts[i] ~= v) then set(65, opts[i]); end end, 'When you do nothing');
    return { { rows = { switch_id('Chat language filter', 24, 0, 1), ad } } };
end

function V.windows()
    local function win(n, ids)
        local free = function (vv) return (vv == -1) and 'Auto' or tostring(vv); end
        return { header = 'Window ' .. n, rows = {
            switch_id('Reactive sizing', ids[1], 0, 1),
            step_id('Most lines', ids[2], 1, nil, nil, 4, 20),
            step_id('Fewest lines', ids[3], 1, nil, nil, 0, 20),
            step_id('Width', ids[4], 5, free, nil, (n == 2) and -1 or 0, 100),
            step_id('Resize time', ids[5], 1, free, nil, (n == 2) and -1 or 3, 30) } };
    end
    return {
        { header = 'Layout', rows = {
            seg_id('Two windows', 180, { { 'Off', 0 }, { 'Vertical', 1 }, { 'Horizontal', 2 } }),
            seg_id('Timestamp', 181, { { 'Off', 0 }, { '00:00', 1 }, { '00:00:00', 2 } }),
            step_id('Window type', 18, 1, function (vv) return 'Type ' .. (vv + 1); end, nil, 0, 7),
            switch_id('Window effect', 164, 0, 1) } },
        win(1, { 14, 15, 16, 156, 17 }), win(2, { 182, 183, 184, 197, 198 }),
    };
end

-- the Log (conf11s): each kind of line, shown in this window or not (a 64-bit mask a window: two settings)
local LOG = {
    { 'Chat', { { 36, 0 }, { 38, 1 }, { 39, 2 }, { 40, 3 }, { 41, 4 }, { 42, 12 }, { 43, 13 }, { 44, 6 }, { 45, 7 }, { 46, 8 }, { 47, 9 }, { 37, 10 }, { 196, 11 } } },
    { 'For self', { { 48, 33 }, { 49, 34 }, { 50, 35 }, { 51, 36 }, { 52, 37 }, { 53, 38 } } },
    { 'For others', { { 54, 39 }, { 55, 40 }, { 56, 41 }, { 57, 42 }, { 58, 43 }, { 59, 44 } } },
    { 'System', { { 202, 45 }, { 203, 46 }, { 62, 47 } } },
};
P.LOG = LOG;
function V.log()
    local w = P.log_win;
    local base = (w == 1) and 185 or 187;
    local secs = { { rows = { seg_row('logwin', 'Window', { 'Window 1', 'Window 2' }, w, function (i) P.log_win = i; end) },
        footer = 'On: the window shows these lines.' } };
    for _, g in ipairs(LOG) do
        local rows = {};
        for _, e in ipairs(g[2]) do
            local sid, b = e[1], e[2];
            local id = base + ((b >= 32) and 1 or 0);
            local bb = b % 32;
            local name = str(sid, 'Line ' .. sid);
            local r = switch_bit(name, id, bb, true);
            r.key = 'lg' .. w .. '_' .. b;
            rows[#rows + 1] = r;
        end
        secs[#secs + 1] = { header = g[1], rows = rows };
    end
    return secs;
end

local STATE = { [0] = 'Off', [1] = 'On', [2] = 'Some', [3] = 'Off *' };
P.CHAT_STATE = STATE;
function V.filters()
    local d = data() or {};
    local rows = {};
    for i, e in ipairs(d.chat or {}) do
        local s = e.state or 0;
        rows[#rows + 1] = { key = 'cf' .. i, title = (e.name ~= '' and e.name) or ('Filter ' .. i), value = STATE[s] or tostring(s),
            value_col = (s == 1) and C.tint or C.label2, toggle = function () call('config_cycle', 'chat filter ' .. (i - 1), 'chat', i - 1); end };
    end
    if (#rows == 0) then return { { rows = { { title = 'Not found on this build', disabled = true } } } }; end
    return { { rows = rows, footer = 'Tap to change. On: those lines are filtered out, as in the game\'s window.' } };
end

function V.effects()
    local d = data() or {};
    local rows = {};
    for i, e in ipairs(d.effects or {}) do
        local on = e.on == true;
        rows[#rows + 1] = { key = 'fx' .. i, title = (e.name ~= '' and e.name) or ('Effect ' .. i), switch = on,
            toggle = function () call('config_cycle', 'effect ' .. (i - 1), 'effects', i - 1); end,
            draw = function (dl, x, y, w, h, row)
                K.switch(dl, 'cfgfx' .. i, x + w - 51, y + (h - 31) * 0.5, row.switch);
                title_at(dl, x, K.vc(y, h, K.T.body), w - 63, K.T.body, row.title);
            end };
    end
    if (#rows == 0) then return { { rows = { { title = 'Not found on this build', disabled = true } } } }; end
    return { { rows = rows } };
end

-- Font Colors: each kind of line's colour (0x80RRGGBB), as the game's Font Colors window sets it
local COLORS = {
    { 'Chat', { { 36, 27 }, { 38, 29 }, { 39, 30 }, { 40, 31 }, { 41, 179 }, { 42, 203 }, { 43, 204 }, { 44, 176 }, { 45, 32 }, { 46, 33 }, { 47, 34 }, { 37, 28 }, { 196, 155 } } },
    { 'For self', { { 48, 35 }, { 49, 36 }, { 50, 37 }, { 51, 38 }, { 52, 39 }, { 53, 40 } } },
    { 'For others', { { 54, 41 }, { 55, 42 }, { 56, 43 }, { 57, 44 }, { 58, 45 }, { 59, 46 } } },
    { 'System', { { 60, 47 }, { 61, 48 }, { 62, 49 } } },
};
P.COLORS = COLORS;
local function rgb(v) return bit.band(bit.rshift(v, 16), 255), bit.band(bit.rshift(v, 8), 255), bit.band(v, 255); end
local function swatch(dl, x, y, s, v)
    if (v == nil) then K.rect(dl, x, y, s, s, C.fill, 6); return; end
    local r, g, b = rgb(v);
    K.rect(dl, x - 1, y - 1, s + 2, s + 2, C.sep, 7);
    K.rect(dl, x, y, s, s, K.rgba(r, g, b), 6);
end
function V.colors()
    local secs = {};
    for _, g in ipairs(COLORS) do
        local rows = {};
        for _, e in ipairs(g[2]) do
            local sid, id = e[1], e[2];
            local name = str(sid, 'Line ' .. sid);
            rows[#rows + 1] = { key = 'c' .. id, title = name, chevron = true, toggle = function () push('color', { id = id, name = name }); end,
                draw = function (dl, x, y, w, h, row)
                    local v = val(id);
                    swatch(dl, x + w - 26, y + (h - 22) * 0.5, 22, v);
                    local tw = w - 36;
                    title_at(dl, x, K.vc(y, h, K.T.body), tw, K.T.body, row.title);   -- (plain: a dark colour would not read on the glass)
                end };
        end
        secs[#secs + 1] = { header = g[1], rows = rows };
    end
    secs[#secs].footer = 'Each line in its colour, as the chat log shows it.';
    return secs;
end
-- a 0..255 colour channel: steps of 8, ends at 0 and 255
local function step_id_raw(name, c, put)
    return step_row('ch' .. name, name, c, 0, 255, 8, tostring, function (d)
        if (c ~= nil) then put(math.max(0, math.min(255, c + d))); end
    end);
end
function V.color(a)
    local id = a.id;
    local v = val(id);
    local d = data() or {};
    local def = d.def and d.def[id];
    local function chan(name, shift)
        local c = (v == nil) and nil or bit.band(bit.rshift(v, shift), 255);
        return step_id_raw(name, c, function (n)
            local cur = val(id);
            if (cur == nil) then return; end
            local m = bit.lshift(255, shift);
            set(id, bit.bor(bit.band(cur, bit.bnot(m)), bit.lshift(n, shift)));
        end);
    end
    local sample = { key = nil, title = a.name, h = 64, draw = function (dl, x, y, w, h)
        swatch(dl, x, y + 12, 40, v);
        local col = C.label;
        if (v) then local r, g, b = rgb(v); col = K.rgba(r, g, b); end
        K.text(dl, x + 54, y + 12, K.T.body, col, K.fit(a.name, K.T.body, w - 54), 'semibold');
        K.text(dl, x + 54, y + 14 + K.T.body + 2, K.T.footnote, C.label2, (v == nil) and '—' or string.format('#%02X%02X%02X', rgb(v)));
    end };
    local rows = { chan('Red', 16), chan('Green', 8), chan('Blue', 0) };
    local secs = { { rows = { sample } }, { header = 'Colour', rows = rows } };
    if (def and v and def ~= v) then
        secs[#secs + 1] = { rows = { { key = 'reset', title = 'The game\'s own colour', title_col = C.tint, toggle = function () set(id, def); end } } };
    end
    return secs;
end
-------------------------------------------------------------------------------- the page

local function top() return P.stack[#P.stack]; end
local function title_of(e)
    if (e == nil) then return 'Config'; end
    if (e.view == 'color') then return e.args.name; end
    return BY[e.view] and BY[e.view][2] or 'Config';
end

function P.spec(ctx)
    local d = data();
    local e = top();
    local back = (#P.stack == 0) and 'Menu' or title_of(P.stack[#P.stack - 1]);
    local sp = { title = title_of(e), back = back };
    if (d == nil and D.why == 'off') then
        sp.state, sp.empty = 'empty', { glyph = 'gear', title = 'Config is off', sub = 'It stopped after an error this session. The game\'s settings are unchanged.' };
    elseif (d == nil) then
        sp.state = (xi and xi.ui and xi.ui.config_get) and 'loading' or 'empty';
        sp.empty = { glyph = 'gear', title = 'Not on this build', sub = 'This build has no Config page yet.' };
    elseif (not d.ok) then
        sp.state, sp.empty = 'empty', { glyph = 'gear', title = 'Log in to change settings', sub = 'The game reads its settings when your character is in.' };
    end
    return sp;
end

function P.draw(ctx, dl, pg)
    local e = top();
    local fn = V[e and e.view or 'root'] or V.root;
    local secs = fn(e and e.args or {});
    if (P.msg and now() < P.msg.t) then table.insert(secs, 1, { rows = { { title = P.msg.s, title_col = C.red, disabled = true } } });
    else P.msg = nil; end
    local z = K.zone('##pg_config', pg.x, pg.y, pg.w, pg.h);
    local clip = { pg.y, pg.y + pg.h };
    for _, s in ipairs(secs) do for _, r in ipairs(s.rows) do r.z, r.clip = z, clip; end end
    local r = K.list(dl, z, K.scroll('pg_config'), pg.x, pg.y, pg.w, pg.h, secs, { top = -6 });
    if (r and r.toggle) then r.toggle(); end
end

function P.handle(ctx, pg)
    if (pg.close) then P.stack = {}; return 'close'; end
    if (pg.back) then
        if (#P.stack > 0) then P.stack[#P.stack] = nil; K.scroll_reset('pg_config'); return nil; end
        return 'menu';
    end
    return nil;
end

P.V = V;
return P;
