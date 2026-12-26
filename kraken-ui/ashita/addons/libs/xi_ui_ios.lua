--[[
  xi_ui_ios -- Full UI's design language: a native iOS app in dark mode, drawn with ImGui's draw
  list inside XI on Anything's band (addons/libs/xi_ui_ios.lua). Everything Full UI draws goes
  through here: colours, type sizes, rounded shapes, inset grouped lists, capsule buttons,
  segmented controls, chips, sheets, banners, line glyphs, and the touch model.

  Touch model: a page is cut into zones (K.zone), each one ImGui InvisibleButton that owns every
  finger landing in it. A zone reports a press (finger down, not moved), a tap (lifted without
  moving), a drag (dx/dy this frame, locked to one axis after 8 pt) and a swipe on release. Widgets
  hit-test the zone's points, so rows can scroll under the finger without losing it. Zones must not
  overlap, except that the one submitted first wins (submit floating buttons first).

    local K = require('xi_ui_ios')
    K.frame(w)                          once per draw call: picks the compact (cover) or regular scale
    K.C.*                               colours (ImGui u32)
    K.T.*                               type sizes for the current scale (title, headline, body, footnote, caption)
    K.text(dl, x, y, size, col, s[, weight])  K.tw(s, size[, weight])  K.fit(s, size, w[, weight])  K.wrap(s, size, w[, weight])
                                        weight: 'regular' (body, the default), 'semibold' (headlines, names, buttons),
                                        'bold'; the system font's own weights when the host has them (xi.panel.font)
    K.zone(id, x, y, w, h)  -> z        z.press z.tap z.active z.moved z.axis z.dx z.dy z.swipe
    K.hit(z, 'tap'|'press', x, y, w, h)
    K.scroll(id) -> s ; K.scroll_apply(s, z, axis, max)
    K.segmented, K.chips, K.button, K.list, K.grid, K.sheet, K.banner, K.nav, K.glyph, K.bar, K.badge
--]]

local imgui = require('imgui');

local K = {};

-------------------------------------------------------------------------------- colours

local function rgba(r, g, b, a)
    a = a or 255;
    return math.floor(a) * 16777216 + math.floor(b) * 65536 + math.floor(g) * 256 + math.floor(r);
end
K.rgba = rgba;

-- a colour's alpha times f (0..1)
function K.fade(c, f)
    local a = math.floor(c / 16777216);
    local rest = c - a * 16777216;
    return math.floor(a * math.max(0, math.min(1, f))) * 16777216 + rest;
end
-- (r17f) a colour with its alpha set to a (0..255, floored as rgba does): a theme key at a drawing's own alpha
function K.alpha(c, a)
    return math.floor(a) * 16777216 + (c % 16777216);
end

K.C = {
    bg        = rgba(0, 0, 0),
    surface   = rgba(22, 23, 28),   -- (round 15) the sheets' and drawers' own colour (K.surface), what a row's fade blends to
    grouped   = rgba(28, 28, 30),       -- #1C1C1E
    elevated  = rgba(44, 44, 46),       -- #2C2C2E
    fill      = rgba(58, 58, 60),       -- #3A3A3C
    fill2     = rgba(72, 72, 74),       -- (pressed fill)
    track     = rgba(118, 118, 128, 61),-- segmented track (0.24)
    seg_on    = rgba(99, 99, 102),      -- segmented: the chosen segment (#636366)
    sep       = rgba(84, 84, 88, 166),  -- rgba(84,84,88,0.65)
    label     = rgba(255, 255, 255),
    label2    = rgba(235, 235, 245, 153), -- secondary 0.6
    label3    = rgba(235, 235, 245, 77),  -- tertiary 0.3
    tint      = rgba(10, 132, 255),     -- #0A84FF
    tint_dim  = rgba(10, 132, 255, 51),
    green     = rgba(48, 209, 88),      -- #30D158
    red       = rgba(255, 69, 58),      -- #FF453A
    orange    = rgba(255, 159, 10),     -- #FF9F0A
    yellow    = rgba(255, 214, 10),     -- #FFD60A
    teal      = rgba(100, 210, 255),    -- #64D2FF
    purple    = rgba(191, 90, 242),     -- #BF5AF2
    pink      = rgba(255, 55, 95),
    indigo    = rgba(94, 92, 230),
    gray      = rgba(142, 142, 147),
    dim       = rgba(0, 0, 0, 128),     -- under a sheet
    bubble    = rgba(58, 58, 60),       -- others' bubbles
    -- (r17f) the drawing's own colours as keys, so each theme sets them (xi_ui_theme); these are Dark glass's, the
    -- literals they replace byte for byte. Keys used with K.alpha carry no alpha of their own.
    shade     = rgba(0, 0, 0),          -- shadows, dimming (K.alpha)
    hi        = rgba(255, 255, 255),    -- a highlight on a coloured tile / button (K.alpha)
    press_hi  = rgba(255, 255, 255),    -- a pressed row's or segment's overlay (K.alpha): dark in Light glass
    rim       = rgba(255, 255, 255, 20),-- glass: the hairline round it (r17f2 flat: no sheen, no brighter top edge)
    ring      = rgba(255, 255, 255, 34),-- a ring's / disc's faint track
    on_color  = rgba(255, 255, 255),    -- text and glyphs on a coloured fill (red, green tiles, badges), a switch's knob
    on_tint   = rgba(255, 255, 255),    -- text on the accent (tint) fill: navy on FFXI blue's gold (= T.tok.on_accent)
    accent_fill = rgba(0, 100, 220),    -- a filled accent control's fill (K.button 'filled', a chosen chip, Send): deeper than
                                        -- the tint, so white text on it reads 4.5:1 (hud review: as Light glass has it)
    on_green  = rgba(0, 0, 0),          -- text on a green button
    grab      = rgba(235, 235, 245),    -- grabbers, handles, ticks (K.alpha)
    disc      = rgba(28, 28, 32),       -- a round control's dark fill (K.alpha)
    pop2      = rgba(44, 44, 48),       -- a callout's arrow (K.alpha)
    fill_b    = rgba(58, 58, 64),       -- an unlit dock disc
    chip_under = rgba(30, 31, 36),      -- what the deck's chips sit on
    red_soft  = rgba(255, 140, 130),    -- a debuff's timer
    flash     = rgba(255, 120, 90),     -- a hit's flash round the target
    backing   = rgba(0, 0, 0),          -- the soft backing under a combat line (K.alpha)
    trail     = rgba(255, 255, 255),    -- the target bar's damage trail (K.alpha)
    tp2       = rgba(100, 210, 255),    -- (r17f2) a weapon skill's TP ring, second lap (1000-2000) over the gold first
    tp3       = rgba(191, 90, 242),     -- (r17f2) its third lap (2000-3000)
    -- (r17n) the game's "at its cap" blue (a capped skill, level 99): a light sky blue on the dark glasses and FFXI
    -- blue (7.3:1 on FFXI blue's navy), a deeper blue on light glass (5.6:1 on white); K.cap_col() picks between them
    cap       = rgba(128, 200, 255),    -- #80C8FF
    cap_ink   = rgba(0, 102, 204),      -- #0066CC
};
local C = K.C;

-- (r17f) the text / glyph colour on a fill: navy-or-white on the accent, the label on a neutral surface, white on a colour
-- (Dark glass: white on all of them, as before)
function K.on(bg)
    if (bg == nil or bg == C.tint or bg == C.accent_fill) then return C.on_tint; end
    if (bg == C.fill or bg == C.fill2 or bg == C.elevated or bg == C.grouped or bg == C.surface or bg == C.seg_on or bg == C.bubble) then return C.label; end
    return C.on_color;
end

-- HP by threshold, MP blue, TP orange turning yellow at 1000
function K.hp_col(frac)
    if (frac > 0.5) then return C.green; end
    if (frac > 0.25) then return C.yellow; end
    return C.red;
end
K.mp_col = C.tint;
-- (hud review) Layout > Text on the picture: Standard (the sizes as they were) or Large (cfg.hud_text = 'large': the tray's
-- names, timers, distances, HP numbers and captions about a third larger). A HUD text's size goes through K.hud(n)
K.hud_large = false;
K.HUD = { [8] = 11, [9] = 12, [10] = 12, [11] = 13, [12] = 14, [13] = 15 };
function K.hud(n) return K.hud_large and (K.HUD[n] or n) or n; end
function K.tp_col(tp) return (tp or 0) >= 1000 and C.yellow or C.orange; end
-- (r17n) a value at its cap, in the game's cap blue: the deeper one where the theme's text is dark (light glass)
K.caps = true;   -- (showcase) /fullui caps off: no cap blue (each caller's own colour), as before
function K.cap_col()
    if (not K.caps) then return nil; end
    local l = C.label % 16777216;
    local lum = (l % 256) + math.floor(l / 256) % 256 + math.floor(l / 65536) % 256;
    return (lum < 384) and C.cap_ink or C.cap;
end

-------------------------------------------------------------------------------- scale

-- Type sizes (pt). The cover screen (466 pt wide) is compact: no large titles, body 15.
-- (round 14, Onzozo: "less padding, pretty much on every menu": the game's own compactness with modern type) single
-- rows 40 / 38 pt, smaller titles and insets; a row's touch is its whole width, and the lists keep 2 pt between
-- (round 15, Onzozo's audit: denser still) rows 36 / 34 pt, headers 24, insets 10 / 8; a row's finger area is its whole width
-- and the 2 pt between, and K.hit's slop (K.SLOP) reaches past its edges so a target is never under 40 pt to the finger
local TYPE_REGULAR = { title = 20, headline = 15, body = 15, sub = 13, footnote = 12, caption = 11, row = 36, margin = 10, bar = 38 };
local TYPE_COMPACT = { title = 18, headline = 14, body = 14, sub = 13, footnote = 12, caption = 11, row = 34, margin = 8, bar = 36 };
K.T = TYPE_REGULAR;
K.compact = false;

-- the fonts by weight: the host's (xi.panel.font) once it has them, else the band's own for all three
K.fonts = {};
local fonts_tried = 0;
local function load_fonts()
    local band = imgui.GetFont and imgui.GetFont() or nil;
    if (fonts_tried < 3 and not K.fonts.host) then
        fonts_tried = fonts_tried + 1;
        if (xi and xi.panel and xi.panel.font) then
            local ok_r, r = pcall(xi.panel.font, 'regular');
            local ok_s, sb = pcall(xi.panel.font, 'semibold');
            local ok_b, b = pcall(xi.panel.font, 'bold');
            if (ok_r and r ~= nil) then
                K.fonts = { regular = r, semibold = (ok_s and sb) or r, bold = (ok_b and b) or band or r, host = true };
                if (K.clear_widths) then K.clear_widths(); end
                return;
            end
        end
    end
    if (not K.fonts.host) then K.fonts = { regular = band, semibold = band, bold = band }; end
end

local last_now = nil;
function K.frame(w)
    K.compact = (w or 600) < 520;
    K.T = K.compact and TYPE_COMPACT or TYPE_REGULAR;
    load_fonts();
    K.font = K.fonts.regular;
    K.base = 18;   -- widths are measured at this size and scaled
    K.clock = os.clock();
    -- (round 10) the wall clock for motion: the host's (xi.clock) when it has one; dt clamped (a hitch is not a leap)
    local now = (xi and xi.clock) and xi.clock() or K.clock;
    K.dt = last_now and math.max(0, math.min(1 / 20, now - last_now)) or 1 / 60;
    if (K.dt == 0) then K.dt = 1 / 60; end
    last_now = now;
    K.now = now;
    return K.T;
end

-------------------------------------------------------------------------------- tokens (round 10, the remaster)
-- One system for every surface; docs/fullui-spec.md is the page that says how they are used.

-- spacing: a 4-pt grid
K.S = { xxs = 2, xs = 4, s = 8, m = 12, l = 16, xl = 24, xxl = 32 };
-- corner radii: controls 10, cards 14, sheets 22, tiles 12, chips and capsules half their height (K.R.cap(h))
K.R = { control = 10, card = 14, sheet = 22, tile = 12, chip = 9 };
function K.R.cap(h) return h * 0.5; end
-- hit targets: never under 44 pt on the inner screen, 40 on the cover (Apple's HIG)
function K.hit_min() return K.compact and 40 or 44; end
K.SLOP = 40;   -- (round 15) the least a list row's finger area is, through slop past its edges

-- elevation: a soft shadow under a raised surface (0 flat, 1 a card, 2 a floating panel, 3 a sheet or alert)
function K.shadow(dl, x, y, w, h, r, level)
    level = level or 1;
    if (level <= 0) then return; end
    -- (round 11) a soft falloff: layers stacking toward the edge (more of them, fainter, further out as it rises)
    local n, a, dy = 2 + level * 2, 5 + level * 2, 1 + level * 1.5;
    for k = n, 1, -1 do K.rect(dl, x - k, y - k + dy, w + 2 * k, h + 2 * k, K.alpha(C.shade, a), r + k); end
end

-- glass: iOS's materials without a live blur (the picture under it is the game's frame: no copy of it to blur).
-- (round 11) A cool dark fill by thickness that reads over a bright sky and a dark cave alike, a hairline rim, a soft
-- shadow by elevation. (r17f2, Onzozo: "every UI element has like a stretch pill across the top ... let's not do it that
-- way") flat: no sheen band in the top half and no brighter top edge; tools/fullui_preview/flat_check.lua holds it.
--   'ultrathin' over the picture where the picture should still read (chips, plates), 'thin' (HUD capsules),
--   'regular' (popovers, menus), 'thick' (sheets), 'chrome' (bars, the tab bar)
K.MAT = { ultrathin = 160, thin = 196, regular = 220, thick = 238, chrome = 228 };
-- (visuals) the host's real glass: the picture under a surface blurred and saturated (xi.panel.glass; K.glass_live is
-- set per frame by xi_ui_float). With it the fill is thinner (K.GLASS_LIVE_K of its opacity, never under the theme's
-- glass_min): the blur, not the fill, keeps text readable over a busy picture
K.GLASS_LIVE_K = 0.82;
function K.backdrop(x, y, w, h, r)
    if (not K.glass_live or w < 4 or h < 4) then return false; end
    local ok, took = pcall(xi.panel.glass, x, y, w, h, r or 0, 1);
    return ok and took == true;
end
function K.surface(dl, x, y, w, h, r, a, level)
    r = r or K.R.card;
    if (K.surface_themed) then return K.surface_themed(dl, x, y, w, h, r, a, level); end   -- (r17f panels: FFXI blue / Light glass; xi_ui_theme sets it, nil in Dark glass)
    if (level ~= 0) then K.shadow(dl, x, y, w, h, r, level or 1); end
    if ((a or 214) <= 0) then return; end
    if (K.backdrop(x, y, w, h, r)) then a = math.floor(a * K.GLASS_LIVE_K + 0.5); end   -- (visuals) blurred under it
    if (K.opaque) then a = math.max(a, 246); end   -- (round 17, step 2) iOS's Reduce Transparency: near opaque
    if (K.glass_min and a < K.glass_min) then a = K.glass_min; end   -- (r17f) a theme's least glass (its contrast check)
    K.rect(dl, x, y, w, h, K.alpha(C.surface, a), r);   -- (r17f) the theme's glass: K.C keys, Dark glass's literals before
    K.stroke(dl, x, y, w, h, C.rim, r, 1);
    if (C.frame_dark and w > 16 and h > 16) then   -- (r17f) FFXI blue: the classic double-frame window (a dark line, a light one)
        K.stroke(dl, x + 1.5, y + 1.5, w - 3, h - 3, C.frame_dark, math.max(0, r - 1.5), 1.5);
        K.stroke(dl, x + 3, y + 3, w - 6, h - 6, C.frame_light, math.max(0, r - 3), 1);
    end
end
function K.glass(dl, x, y, w, h, r, mat, level)
    K.surface(dl, x, y, w, h, r, K.MAT[mat or 'regular'] or 214, level or 1);
end

-- motion: one spring per id, toward a target, iOS's default feel (response 0.35 s, a touch of bounce when
-- asked: damping 0.86 is the system's "smooth", 0.7 its "snappy" pop). Critically sampled at K.dt.
K.springs = {};
function K.spring(id, target, response, damping)
    local s = K.springs[id];
    if (s == nil) then s = { x = target, v = 0 }; K.springs[id] = s; end
    if (K.still or K.no_motion) then s.x, s.v = target, 0; return target; end   -- (previews: every frame at rest; round 12: Layout -> Safety's Animations off, safe mode)
    response, damping = response or 0.35, damping or 0.86;
    local k = (2 * math.pi / response) ^ 2;
    local c = 4 * math.pi * damping / response;
    local dt, steps = K.dt or 1 / 60, 2;
    for _ = 1, steps do
        local h = dt / steps;
        local a = -k * (s.x - target) - c * s.v;
        s.v = s.v + a * h;
        s.x = s.x + s.v * h;
    end
    if (math.abs(s.x - target) < 0.001 and math.abs(s.v) < 0.01) then s.x, s.v = target, 0; end
    return s.x;
end
-- 0..1 toward shown or hidden (a popover's scale and fade, a sheet's rise), with a pop when it comes up
function K.appear(id, shown) return K.spring(id, shown and 1 or 0, shown and 0.32 or 0.22, shown and 0.78 or 1); end
function K.spring_set(id, v) K.springs[id] = { x = v, v = 0 }; end

-------------------------------------------------------------------------------- vectors

local function v2(a, b)
    local t = type(a);
    if (t == 'table' or t == 'userdata') then
        local x = a.x or a[1] or 0;
        local y = a.y or a[2] or 0;
        return x, y;
    end
    return a or 0, b or 0;
end
K.v2 = v2;

-- (hot-heat) the corners handed to the draw list are two kept tables, filled per call: the binding reads them as it is
-- called (an ImVec2 by value), so no two new tables a shape (~700 a frame in a busy fight)
local VA, VB = { 0, 0 }, { 0, 0 };
local function va(x, y) VA[1], VA[2] = x, y; return VA; end
local function vb(x, y) VB[1], VB[2] = x, y; return VB; end
K.va, K.vb = va, vb;

-------------------------------------------------------------------------------- text

local widths = {};
local nwidths = 0;
function K.clear_widths() widths = {}; nwidths = 0; end

local function font_of(weight) return K.fonts[weight or 'regular'] or K.fonts.regular; end

-- width of s at size (pt) in a weight: the font measured at the base size, scaled
local Demo = require('xi_ui_demo');   -- (fullui-video) /fullui demo: names drawn as stand-ins
local Tx = require('xi_text');   -- (r17m) the draw net: every string Full UI measures or draws is UTF-8 (Shift-JIS converted)
function K.tw(s, size, weight)
    s = Tx.u8(tostring(s or ''));
    if (Demo.on) then s = Demo.filter(s); end
    if (s == '') then return 0; end
    -- (hot-heat) by weight, then the string: no key string built per measurement
    local wt = widths[weight or 'regular'];
    if (wt == nil) then wt = {}; widths[weight or 'regular'] = wt; end
    local w = wt[s];
    if (w == nil) then
        local f = font_of(weight);
        if (f ~= nil and f.CalcTextSizeA) then
            w = v2(f:CalcTextSizeA(K.base, 1e9, 0, s));
        else
            w = v2(imgui.CalcTextSize(s));
        end
        nwidths = nwidths + 1;
        if (nwidths > 4000) then widths = {}; nwidths = 0; wt = {}; widths[weight or 'regular'] = wt; end
        wt[s] = w;
    end
    return w * (size or 17) / K.base;
end

function K.text(dl, x, y, size, col, s, weight)
    s = Tx.u8(tostring(s or ''));
    if (Demo.on) then s = Demo.filter(s); end
    if (s == '') then return; end
    local f = font_of(weight);
    if (f ~= nil) then
        dl:AddText(f, size, va(math.floor(x + 0.5), math.floor(y + 0.5)), col, s);
    else
        dl:AddText(va(math.floor(x + 0.5), math.floor(y + 0.5)), col, s);
    end
end

-- right-aligned at x_right / centred in [x, x + w]; vertical centring in a box: K.vc(y, h, size)
function K.text_r(dl, xr, y, size, col, s, weight) K.text(dl, xr - K.tw(s, size, weight), y, size, col, s, weight); end
function K.text_c(dl, x, y, w, size, col, s, weight) K.text(dl, x + (w - K.tw(s, size, weight)) * 0.5, y, size, col, s, weight); end
function K.vc(y, h, size) return y + (h - size) * 0.5; end

-- s cut to fit w with an ellipsis ("..." as three dots: the band's font may lack U+2026)
function K.fit(s, size, w, weight)
    s = Tx.u8(tostring(s or ''));   -- (r17m) cut the UTF-8, never the game's bytes
    if (K.tw(s, size, weight) <= w) then return s; end
    if (w <= K.tw('...', size, weight)) then return ''; end
    local lo, hi = 0, #s;
    while (lo < hi) do
        local mid = math.floor((lo + hi + 1) / 2);
        if (K.tw(s:sub(1, mid) .. '...', size, weight) <= w) then lo = mid; else hi = mid - 1; end
    end
    -- (review) never cut inside a character: back to the start of the UTF-8 sequence the cut fell in
    while (lo > 0 and lo < #s and s:byte(lo + 1) >= 0x80 and s:byte(lo + 1) < 0xC0) do lo = lo - 1; end
    return (s:sub(1, lo):gsub('%s+$', '')) .. '...';
end

-- (jobicons lane, Onzozo 8 Dec: "Apex B...": names cut) s at size, or smaller (down to min_size, half a point a step) until it
-- fits w; only then cut. Returns the text and the size to draw it at. A name keeps its words; the type shrinks a little.
function K.fit_shrink(s, size, w, weight, min_size)
    s = tostring(s or '');
    local sz = size;
    min_size = min_size or math.max(9, size - 3);
    while (sz > min_size and K.tw(s, sz, weight) > w) do sz = sz - 0.5; end
    return K.fit(s, sz, w, weight), sz;
end

-- s in at most n lines of w: one line (shrunk to min_size), else wrapped at min_size, the last line cut. Returns the
-- lines and the size. Words are broken only where a single word is wider than w.
function K.fit_lines(s, size, w, weight, min_size, n)
    s = tostring(s or '');
    local one, sz = K.fit_shrink(s, size, w, weight, min_size);
    if (one == s or (n or 2) < 2) then return { one }, sz; end
    local ls = K.wrap(s, sz, w, weight);
    if (#ls > n) then
        local rest = {};
        for i = n, #ls do rest[#rest + 1] = ls[i]; end
        for i = #ls, n, -1 do ls[i] = nil; end
        ls[n] = K.fit(table.concat(rest, ' '), sz, w, weight);
    end
    return ls, sz;
end

-- word wrap: a list of lines no wider than w (long words are cut)
function K.wrap(s, size, w, weight)
    local lines = {};
    s = Tx.u8(tostring(s or ''));   -- (r17m) UTF-8 first: Japanese has no spaces, so a long run is cut by characters
    local cur = '';
    for w0 in s:gmatch('%S+') do
        local word = w0;
        local try = (cur == '') and word or (cur .. ' ' .. word);
        if (K.tw(try, size, weight) <= w) then
            cur = try;
        else
            if (cur ~= '') then lines[#lines + 1] = cur; end
            -- a word longer than the line: cut it
            while (K.tw(word, size, weight) > w and #word > 1) do
                local n = #word;
                while (n > 1 and K.tw(word:sub(1, n), size, weight) > w) do n = n - 1; end
                -- (r17m) never inside a UTF-8 character (a Japanese line has no spaces: it is cut, not wrapped at words)
                while (n > 1 and word:byte(n + 1) and word:byte(n + 1) >= 0x80 and word:byte(n + 1) < 0xC0) do n = n - 1; end
                local b1 = word:byte(1);   -- (a line narrower than one character: that character whole)
                if (n == 1 and b1 >= 0xC0) then n = (b1 >= 0xF0) and 4 or (b1 >= 0xE0) and 3 or 2; end
                lines[#lines + 1] = word:sub(1, n);
                word = word:sub(n + 1);
            end
            cur = word;
        end
    end
    if (cur ~= '' or #lines == 0) then lines[#lines + 1] = cur; end
    return lines;
end

-- (hot-chat, Onzozo: "The cut off happens way to soon and you never have the option to actually read the full word
-- wrapped message anywhere") THE one helper for game and chat text: the whole text wrapped (n nil / 'full' / 0), or at
-- most n lines cut at a word boundary with an ellipsis. Returns lines, cut (true: the caller must make the whole
-- message one tap away). A word is never split by the cut; a single word too long for the line is K.wrap's
function K.wrap_n(s, size, w, n, weight)
    local lines = K.wrap(s, size, w, weight);
    n = tonumber(n);
    if (n == nil or n <= 0 or #lines <= n) then return lines, false; end
    local out = {};
    for i = 1, n - 1 do out[i] = lines[i]; end
    local last = lines[n];
    while (K.tw(last .. ' \226\128\166', size, weight) > w and last:find(' ', 1, true)) do last = last:gsub('%s+%S+$', ''); end
    out[n] = last .. ' \226\128\166';
    return out, true;
end

-------------------------------------------------------------------------------- shapes

function K.rect(dl, x, y, w, h, col, r)
    if (w <= 0 or h <= 0) then return; end
    dl:AddRectFilled(va(x, y), vb(x + w, y + h), col, math.min(r or 0, h * 0.5, w * 0.5));
end

-- a rect with only its top or bottom corners round (flags: ImDrawFlags_RoundCornersTop = 48, Bottom = 192)
function K.rect_f(dl, x, y, w, h, col, r, flags)
    if (w <= 0 or h <= 0) then return; end
    dl:AddRectFilled(va(x, y), vb(x + w, y + h), col, math.min(r or 0, h * 0.5, w * 0.5), flags or 0);
end

function K.stroke(dl, x, y, w, h, col, r, t)
    dl:AddRect(va(x, y), vb(x + w, y + h), col, math.min(r or 0, h * 0.5, w * 0.5), 0, t or 1);
end

function K.line(dl, x1, y1, x2, y2, col, t)
    dl:AddLine(va(x1, y1), vb(x2, y2), col, t or 1);
end

-- a hairline separator (0.5 pt is a whole device pixel at @2x)
function K.hairline(dl, x1, y, x2, col)
    dl:AddLine(va(x1, y), vb(x2, y), col or C.sep, 0.5);
end

function K.circle(dl, cx, cy, r, col, filled, t)
    if (filled == false) then dl:AddCircle(va(cx, cy), r, col, 0, t or 1);
    else dl:AddCircleFilled(va(cx, cy), r, col, 0); end
end

-- a progress bar on a track
function K.bar(dl, x, y, w, h, frac, col, track)
    if (track ~= false) then K.rect(dl, x, y, w, h, track or C.fill, h * 0.5); end
    frac = math.max(0, math.min(1, frac or 0));
    if (frac > 0) then K.rect(dl, x, y, math.max(h, w * frac), h, col, h * 0.5); end
end

-- a red count badge centred at (cx, cy)
-- (round 11) a ring's arc: frac of the way round from the top, clockwise (a recast, TP), over a faint full ring
function K.ring(dl, cx, cy, r, frac, col, t, track)
    t = t or 2.5;
    if (track ~= false) then dl:AddCircle({ cx, cy }, r, track or C.ring, 0, t); end
    frac = math.max(0, math.min(1, frac or 0));
    if (frac <= 0) then return; end
    local a0 = -math.pi * 0.5;
    dl:PathClear();
    dl:PathArcTo({ cx, cy }, r, a0, a0 + math.pi * 2 * frac, math.max(8, math.floor(40 * frac)));
    dl:PathStroke(col, 0, t);
end

function K.badge(dl, cx, cy, n, col)
    if (n == nil or n == 0) then return; end
    local s = n > 99 and '99+' or tostring(n);
    local size = 12;
    local w = math.max(18, K.tw(s, size, 'semibold') + 10);
    K.rect(dl, cx - w * 0.5, cy - 9, w, 18, col or C.red, 9);
    K.text_c(dl, cx - w * 0.5, cy - 6.5, w, size, C.on_color, s, 'semibold');
end

-------------------------------------------------------------------------------- glyphs

-- Simple line glyphs (no Apple symbol files): name centred at (cx, cy) in a box s pt across.
local G = {};
local function L(dl, ax, ay, bx, by, c, t) dl:AddLine(va(ax, ay), vb(bx, by), c, t); end
local function poly(dl, pts, c, t, closed)
    for i = 1, #pts - 1 do L(dl, pts[i][1], pts[i][2], pts[i + 1][1], pts[i + 1][2], c, t); end
    if (closed) then L(dl, pts[#pts][1], pts[#pts][2], pts[1][1], pts[1][2], c, t); end
end
G.chevron_r = function (dl, x, y, s, c, t) local k = s * 0.22; poly(dl, { { x - k * 0.5, y - k }, { x + k * 0.5, y }, { x - k * 0.5, y + k } }, c, t); end
G.chevron_l = function (dl, x, y, s, c, t) local k = s * 0.22; poly(dl, { { x + k * 0.5, y - k }, { x - k * 0.5, y }, { x + k * 0.5, y + k } }, c, t); end
G.chevron_u = function (dl, x, y, s, c, t) local k = s * 0.22; poly(dl, { { x - k, y + k * 0.5 }, { x, y - k * 0.5 }, { x + k, y + k * 0.5 } }, c, t); end
G.chevron_d = function (dl, x, y, s, c, t) local k = s * 0.22; poly(dl, { { x - k, y - k * 0.5 }, { x, y + k * 0.5 }, { x + k, y - k * 0.5 } }, c, t); end
G.plus = function (dl, x, y, s, c, t) local k = s * 0.3; L(dl, x - k, y, x + k, y, c, t); L(dl, x, y - k, x, y + k, c, t); end
G.xmark = function (dl, x, y, s, c, t) local k = s * 0.24; L(dl, x - k, y - k, x + k, y + k, c, t); L(dl, x - k, y + k, x + k, y - k, c, t); end
G.check = function (dl, x, y, s, c, t) local k = s * 0.28; poly(dl, { { x - k, y }, { x - k * 0.3, y + k * 0.7 }, { x + k, y - k * 0.7 } }, c, t); end
G.person = function (dl, x, y, s, c, t)
    dl:AddCircle({ x, y - s * 0.16 }, s * 0.15, c, 0, t);
    dl:PathClear(); dl:PathArcTo({ x, y + s * 0.34 }, s * 0.28, math.pi * 1.05, math.pi * 1.95, 12); dl:PathStroke(c, 0, t);
end
G.people = function (dl, x, y, s, c, t)
    G.person(dl, x - s * 0.14, y, s * 0.85, c, t);
    dl:AddCircle({ x + s * 0.2, y - s * 0.18 }, s * 0.11, c, 0, t);
    dl:PathClear(); dl:PathArcTo({ x + s * 0.24, y + s * 0.24 }, s * 0.2, math.pi * 1.15, math.pi * 1.9, 10); dl:PathStroke(c, 0, t);
end
G.chat = function (dl, x, y, s, c, t)
    local w, h = s * 0.7, s * 0.5;
    dl:AddRect({ x - w / 2, y - h / 2 - s * 0.05 }, { x + w / 2, y + h / 2 - s * 0.05 }, c, s * 0.16, 0, t);
    poly(dl, { { x - w * 0.25, y + h / 2 - s * 0.05 }, { x - w * 0.35, y + s * 0.34 }, { x - w * 0.02, y + h / 2 - s * 0.05 } }, c, t);
end
G.bag = function (dl, x, y, s, c, t)
    local w, h = s * 0.62, s * 0.5;
    dl:AddRect({ x - w / 2, y - h * 0.3 }, { x + w / 2, y + h * 0.7 }, c, s * 0.08, 0, t);
    dl:PathClear(); dl:PathArcTo({ x, y - h * 0.3 }, s * 0.14, math.pi, math.pi * 2, 10); dl:PathStroke(c, 0, t);
end
G.gear = function (dl, x, y, s, c, t)
    dl:AddCircle({ x, y }, s * 0.14, c, 0, t);
    for i = 0, 7 do
        local a = i * math.pi / 4;
        L(dl, x + math.cos(a) * s * 0.22, y + math.sin(a) * s * 0.22, x + math.cos(a) * s * 0.34, y + math.sin(a) * s * 0.34, c, t * 1.4);
    end
    dl:AddCircle({ x, y }, s * 0.24, c, 0, t);
end
G.map = function (dl, x, y, s, c, t)
    local w, h = s * 0.66, s * 0.5;
    poly(dl, { { x - w / 2, y - h / 2 + 2 }, { x - w / 6, y - h / 2 }, { x + w / 6, y - h / 2 + 2 }, { x + w / 2, y - h / 2 },
        { x + w / 2, y + h / 2 - 2 }, { x + w / 6, y + h / 2 }, { x - w / 6, y + h / 2 - 2 }, { x - w / 2, y + h / 2 } }, c, t, true);
    L(dl, x - w / 6, y - h / 2, x - w / 6, y + h / 2 - 2, c, t); L(dl, x + w / 6, y - h / 2 + 2, x + w / 6, y + h / 2, c, t);
end
G.star = function (dl, x, y, s, c, t)
    local pts = {};
    for i = 0, 9 do
        local r = (i % 2 == 0) and s * 0.34 or s * 0.15;
        local a = -math.pi / 2 + i * math.pi / 5;
        pts[#pts + 1] = { x + math.cos(a) * r, y + math.sin(a) * r };
    end
    poly(dl, pts, c, t, true);
end
G.sparkle = function (dl, x, y, s, c, t)
    local k = s * 0.32;
    poly(dl, { { x, y - k }, { x + k * 0.25, y - k * 0.25 }, { x + k, y }, { x + k * 0.25, y + k * 0.25 }, { x, y + k },
        { x - k * 0.25, y + k * 0.25 }, { x - k, y }, { x - k * 0.25, y - k * 0.25 } }, c, t, true);
end
G.sword = function (dl, x, y, s, c, t)
    local k = s * 0.3;
    L(dl, x - k, y + k, x + k, y - k, c, t * 1.2);
    L(dl, x - k * 0.75, y + k * 0.15, x - k * 0.15, y + k * 0.75, c, t);
    L(dl, x - k, y + k, x - k * 1.2, y + k * 1.2, c, t * 1.5);
end
G.book = function (dl, x, y, s, c, t)
    local w, h = s * 0.32, s * 0.48;
    poly(dl, { { x, y - h / 2 + 2 }, { x - w, y - h / 2 }, { x - w, y + h / 2 }, { x, y + h / 2 + 1 }, { x + w, y + h / 2 }, { x + w, y - h / 2 }, { x, y - h / 2 + 2 } }, c, t);
    L(dl, x, y - h / 2 + 2, x, y + h / 2 + 1, c, t);
end
G.flag = function (dl, x, y, s, c, t)
    local k = s * 0.3;
    L(dl, x - k * 0.8, y - k, x - k * 0.8, y + k * 1.1, c, t);
    poly(dl, { { x - k * 0.8, y - k }, { x + k, y - k * 0.6 }, { x - k * 0.8, y - k * 0.05 } }, c, t);
end
G.search = function (dl, x, y, s, c, t)
    dl:AddCircle({ x - s * 0.06, y - s * 0.06 }, s * 0.2, c, 0, t);
    L(dl, x + s * 0.09, y + s * 0.09, x + s * 0.3, y + s * 0.3, c, t * 1.3);
end
G.link = function (dl, x, y, s, c, t)
    local w, h = s * 0.34, s * 0.2;
    dl:AddRect({ x - w * 1.05, y - h / 2 - s * 0.05 }, { x + w * 0.1, y + h / 2 - s * 0.05 }, c, h / 2, 0, t);
    dl:AddRect({ x - w * 0.1, y - h / 2 + s * 0.05 }, { x + w * 1.05, y + h / 2 + s * 0.05 }, c, h / 2, 0, t);
end
-- (fanicons, Onzozo: "Don't like the 4 square buttons one") the Menu's line glyph: a compass star (four long points, four
-- short), the painted Menu's compass rose in outline. Small sizes (the 20-22 pt more button) get fatter points, longer
-- diagonals and a thicker stroke so it still reads
G.compass = function (dl, x, y, s, c, t)
    local sm = s < 30;
    local pts = {};
    for i = 0, 15 do
        local r = (i % 4 == 0) and s * 0.48 or (i % 2 == 0) and s * (sm and 0.36 or 0.30) or s * (sm and 0.15 or 0.11);
        local a = -math.pi / 2 + i * math.pi / 8;
        pts[#pts + 1] = { x + math.cos(a) * r, y + math.sin(a) * r };
    end
    poly(dl, pts, c, sm and math.max(t, 2.2) or t, true);
    dl:AddCircleFilled({ x, y }, math.max(1.6, s * 0.07), c, 0);
end
-- (fanicons, Onzozo: the 4-square glyph goes everywhere) 'grid' is the compass now, for any caller still asking for it
G.grid = G.compass;
G.power = function (dl, x, y, s, c, t)
    dl:PathClear(); dl:PathArcTo({ x, y + s * 0.03 }, s * 0.26, -math.pi / 2 + 0.75, math.pi * 1.5 - 0.75, 16); dl:PathStroke(c, 0, t);
    L(dl, x, y - s * 0.32, x, y, c, t);
end
G.logout = function (dl, x, y, s, c, t)
    local k = s * 0.28;
    poly(dl, { { x + k * 0.1, y - k }, { x - k, y - k }, { x - k, y + k }, { x + k * 0.1, y + k } }, c, t);
    L(dl, x - k * 0.3, y, x + k * 1.1, y, c, t);
    poly(dl, { { x + k * 0.6, y - k * 0.5 }, { x + k * 1.1, y }, { x + k * 0.6, y + k * 0.5 } }, c, t);
end
G.smile = function (dl, x, y, s, c, t)
    dl:AddCircle({ x, y }, s * 0.32, c, 0, t);
    dl:AddCircleFilled({ x - s * 0.11, y - s * 0.08 }, s * 0.035, c, 0);
    dl:AddCircleFilled({ x + s * 0.11, y - s * 0.08 }, s * 0.035, c, 0);
    dl:PathClear(); dl:PathArcTo({ x, y + s * 0.02 }, s * 0.17, 0.35, math.pi - 0.35, 10); dl:PathStroke(c, 0, t);
end
G.mount = function (dl, x, y, s, c, t)   -- a bird's head and neck (chocobo)
    local k = s * 0.3;
    poly(dl, { { x - k * 0.6, y + k * 1.1 }, { x - k * 0.4, y - k * 0.2 }, { x - k * 0.1, y - k * 0.8 }, { x + k * 0.5, y - k * 0.75 },
        { x + k * 1.0, y - k * 0.45 }, { x + k * 0.45, y - k * 0.3 }, { x + k * 0.2, y + k * 0.1 }, { x + k * 0.4, y + k * 1.1 } }, c, t);
    dl:AddCircleFilled({ x + k * 0.25, y - k * 0.55 }, s * 0.03, c, 0);
end
G.key = function (dl, x, y, s, c, t)
    dl:AddCircle({ x - s * 0.16, y }, s * 0.12, c, 0, t);
    L(dl, x - s * 0.04, y, x + s * 0.34, y, c, t);
    L(dl, x + s * 0.2, y, x + s * 0.2, y + s * 0.12, c, t);
    L(dl, x + s * 0.3, y, x + s * 0.3, y + s * 0.1, c, t);
end
G.chest = function (dl, x, y, s, c, t)
    local w, h = s * 0.66, s * 0.48;
    dl:AddRect({ x - w / 2, y - h / 2 }, { x + w / 2, y + h / 2 }, c, s * 0.08, 0, t);
    L(dl, x - w / 2, y - h * 0.05, x + w / 2, y - h * 0.05, c, t);
    dl:AddRect({ x - s * 0.06, y - h * 0.15 }, { x + s * 0.06, y + h * 0.12 }, c, 1, 0, t);
end
G.target = function (dl, x, y, s, c, t)
    dl:AddCircle({ x, y }, s * 0.3, c, 0, t);
    dl:AddCircle({ x, y }, s * 0.13, c, 0, t);
    L(dl, x, y - s * 0.42, x, y - s * 0.22, c, t); L(dl, x, y + s * 0.22, x, y + s * 0.42, c, t);
    L(dl, x - s * 0.42, y, x - s * 0.22, y, c, t); L(dl, x + s * 0.22, y, x + s * 0.42, y, c, t);
end
G.bolt = function (dl, x, y, s, c, t)
    local k = s * 0.34;
    poly(dl, { { x + k * 0.25, y - k }, { x - k * 0.5, y + k * 0.1 }, { x + k * 0.05, y + k * 0.1 }, { x - k * 0.25, y + k }, { x + k * 0.5, y - k * 0.1 }, { x - k * 0.05, y - k * 0.1 } }, c, t, true);
end
G.info = function (dl, x, y, s, c, t)
    dl:AddCircle({ x, y }, s * 0.32, c, 0, t);
    L(dl, x, y - s * 0.02, x, y + s * 0.16, c, t * 1.2);
    dl:AddCircleFilled({ x, y - s * 0.14 }, s * 0.035, c, 0);
end
G.pencil = function (dl, x, y, s, c, t)
    local k = s * 0.3;
    poly(dl, { { x - k, y + k }, { x - k * 0.9, y + k * 0.45 }, { x + k * 0.6, y - k * 1.05 }, { x + k * 1.05, y - k * 0.6 }, { x - k * 0.45, y + k * 0.9 } }, c, t, true);
end
G.list = function (dl, x, y, s, c, t)
    for i = -1, 1 do
        dl:AddCircleFilled({ x - s * 0.24, y + i * s * 0.2 }, s * 0.04, c, 0);
        L(dl, x - s * 0.12, y + i * s * 0.2, x + s * 0.3, y + i * s * 0.2, c, t);
    end
end
G.coin = function (dl, x, y, s, c, t)
    dl:AddCircle({ x, y }, s * 0.3, c, 0, t);
    dl:AddCircle({ x, y }, s * 0.18, c, 0, t);
end
G.hammer = function (dl, x, y, s, c, t)
    local k = s * 0.3;
    L(dl, x - k, y + k, x + k * 0.3, y - k * 0.3, c, t * 1.2);
    poly(dl, { { x - k * 0.1, y - k * 0.9 }, { x + k * 0.6, y - k * 0.2 }, { x + k, y - k * 0.6 }, { x + k * 0.3, y - k * 1.3 } }, c, t, true);
end
G.globe = function (dl, x, y, s, c, t)
    dl:AddCircle({ x, y }, s * 0.32, c, 0, t);
    dl:AddEllipse({ x, y }, { s * 0.13, s * 0.32 }, c, 0, 0, t);
    L(dl, x - s * 0.32, y, x + s * 0.32, y, c, t);
end
G.trophy = function (dl, x, y, s, c, t)
    local k = s * 0.3;
    dl:PathClear(); dl:PathArcTo({ x, y - k * 0.6 }, k * 0.7, 0, math.pi, 12); dl:PathStroke(c, 0, t);
    L(dl, x - k * 0.7, y - k * 0.6, x + k * 0.7, y - k * 0.6, c, t);
    L(dl, x, y + k * 0.1, x, y + k * 0.7, c, t);
    L(dl, x - k * 0.5, y + k * 0.9, x + k * 0.5, y + k * 0.9, c, t);
end
G.bell = function (dl, x, y, s, c, t)
    local k = s * 0.3;
    dl:PathClear(); dl:PathArcTo({ x, y - k * 0.2 }, k * 0.75, math.pi, math.pi * 2, 12); dl:PathStroke(c, 0, t);
    L(dl, x - k * 0.75, y - k * 0.2, x - k * 0.95, y + k * 0.7, c, t); L(dl, x + k * 0.75, y - k * 0.2, x + k * 0.95, y + k * 0.7, c, t);
    L(dl, x - k * 0.95, y + k * 0.7, x + k * 0.95, y + k * 0.7, c, t);
    dl:AddCircleFilled({ x, y + k * 1.0 }, s * 0.05, c, 0);
end
G.sliders = function (dl, x, y, s, c, t)
    for i = -1, 1 do
        L(dl, x - s * 0.3, y + i * s * 0.2, x + s * 0.3, y + i * s * 0.2, c, t);
        dl:AddCircleFilled({ x + i * s * 0.14, y + i * s * 0.2 }, s * 0.07, c, 0);
    end
end
G.sync = function (dl, x, y, s, c, t)
    dl:PathClear(); dl:PathArcTo({ x, y }, s * 0.28, math.pi * 0.15, math.pi * 0.95, 10); dl:PathStroke(c, 0, t);
    dl:PathClear(); dl:PathArcTo({ x, y }, s * 0.28, math.pi * 1.15, math.pi * 1.95, 10); dl:PathStroke(c, 0, t);
    L(dl, x + s * 0.26, y - s * 0.12, x + s * 0.28, y + s * 0.04, c, t);
    L(dl, x - s * 0.26, y + s * 0.12, x - s * 0.28, y - s * 0.04, c, t);
end
G.crown = function (dl, x, y, s, c, t)
    local k = s * 0.32;
    poly(dl, { { x - k, y + k * 0.6 }, { x - k, y - k * 0.5 }, { x - k * 0.45, y + k * 0.05 }, { x, y - k * 0.7 }, { x + k * 0.45, y + k * 0.05 },
        { x + k, y - k * 0.5 }, { x + k, y + k * 0.6 } }, c, t, true);
end
G.door = function (dl, x, y, s, c, t)
    local w, h = s * 0.4, s * 0.62;
    dl:AddRect({ x - w / 2, y - h / 2 }, { x + w / 2, y + h / 2 }, c, 2, 0, t);
    dl:AddCircleFilled({ x + w * 0.25, y + s * 0.03 }, s * 0.035, c, 0);
end
G.envelope = function (dl, x, y, s, c, t)
    local w, h = s * 0.66, s * 0.46;
    dl:AddRect({ x - w / 2, y - h / 2 }, { x + w / 2, y + h / 2 }, c, 3, 0, t);
    poly(dl, { { x - w / 2 + 1, y - h / 2 + 1 }, { x, y + s * 0.04 }, { x + w / 2 - 1, y - h / 2 + 1 } }, c, t);
end
G.dot = function (dl, x, y, s, c, t) dl:AddCircleFilled({ x, y }, s * 0.16, c, 0); end
-- (visuals, Onzozo 8 Dec: "make them nicer icons ... they look like shit") solid icons in SF Symbols' manner for the
-- target's buttons, drawn from filled triangles (no strokes): a quad as two triangles
local function quad(dl, a, b, c2, d, col) dl:AddTriangleFilled(a, b, c2, col); dl:AddTriangleFilled(a, c2, d, col); end
K.quad = quad;
-- one sword along the unit direction (ux, uy) from the hilt end at (x, y): a tapered blade with its point, a crossguard,
-- a grip and a round pommel; len the whole length
local function sword_f(dl, x, y, ux, uy, len, c)
    local px, py = -uy, ux;                          -- across the blade
    local bw = len * 0.075;                           -- the blade's half width at the guard
    local g0 = len * 0.26;                            -- where the guard is (from the pommel)
    local tipb = len * 0.84;                          -- where the point's taper starts
    local function at(d, w) return { x + ux * d + px * w, y + uy * d + py * w }; end
    quad(dl, at(g0, -bw), at(tipb, -bw * 0.8), at(tipb, bw * 0.8), at(g0, bw), c);           -- the blade
    dl:AddTriangleFilled(at(tipb, -bw * 0.8), at(len, 0), at(tipb, bw * 0.8), c);            -- its point
    quad(dl, at(g0 - len * 0.05, -len * 0.2), at(g0, -len * 0.2), at(g0, len * 0.2), at(g0 - len * 0.05, len * 0.2), c);   -- the guard
    quad(dl, at(len * 0.07, -bw * 0.75), at(g0, -bw * 0.75), at(g0, bw * 0.75), at(len * 0.07, bw * 0.75), c);           -- the grip
    dl:AddCircleFilled(at(len * 0.04, 0), bw * 1.35, c, 0);                                   -- the pommel
end
-- Attack: two swords crossed, points up (SF's "figure.fencing" family; the spec's crossed swords)
G.attack = function (dl, x, y, s, c, t)
    local len, h = s * 0.92, 0.7071;
    sword_f(dl, x - len * 0.33, y + len * 0.33, h, -h, len, c);
    sword_f(dl, x + len * 0.33, y + len * 0.33, -h, -h, len, c);
end
-- Check: an eye (look at it): the almond as two arcs, a solid iris with a light in it
G.eye = function (dl, x, y, s, c, t)
    local w, h = s * 0.46, s * 0.27;
    local r = (w * w + h * h) / (2 * h);              -- the circle through both corners and the top
    local a = math.asin(w / r);
    local th = math.max(1.6, s * 0.075);
    dl:PathClear(); dl:PathArcTo({ x, y + (r - h) }, r, -math.pi / 2 - a, -math.pi / 2 + a, 18); dl:PathStroke(c, 0, th);
    dl:PathClear(); dl:PathArcTo({ x, y - (r - h) }, r, math.pi / 2 - a, math.pi / 2 + a, 18); dl:PathStroke(c, 0, th);
    dl:AddCircleFilled({ x, y }, h * 0.78, c, 0);
end
-- Talk: a solid speech bubble with its tail
G.bubble = function (dl, x, y, s, c, t)
    local w, h = s * 0.74, s * 0.52;
    dl:AddRectFilled({ x - w / 2, y - h / 2 - s * 0.06 }, { x + w / 2, y + h / 2 - s * 0.06 }, c, h * 0.42);
    dl:AddTriangleFilled({ x - w * 0.28, y + h / 2 - s * 0.1 }, { x - w * 0.02, y + h / 2 - s * 0.1 }, { x - w * 0.36, y + s * 0.36 }, c);
end
-- Tell: a solid envelope, its flap cut in the button's colour (bg)
G.mail = function (dl, x, y, s, c, t, bg)
    local w, h = s * 0.74, s * 0.5;
    dl:AddRectFilled({ x - w / 2, y - h / 2 }, { x + w / 2, y + h / 2 }, c, s * 0.06);
    dl:AddLine({ x - w / 2 + 1.5, y - h / 2 + 1.5 }, { x, y + s * 0.04 }, bg or 0xff000000, math.max(1.5, s * 0.06));
    dl:AddLine({ x + w / 2 - 1.5, y - h / 2 + 1.5 }, { x, y + s * 0.04 }, bg or 0xff000000, math.max(1.5, s * 0.06));
end
-- someone else's claim: a padlock
G.lock = function (dl, x, y, s, c, t)
    local w, h = s * 0.56, s * 0.42;
    dl:AddRectFilled({ x - w / 2, y - h * 0.15 }, { x + w / 2, y + h * 0.85 }, c, s * 0.08);
    dl:PathClear(); dl:PathArcTo({ x, y - h * 0.15 }, w * 0.32, math.pi, math.pi * 2, 12); dl:PathStroke(c, 0, math.max(1.6, s * 0.09));
    dl:AddLine({ x - w * 0.32, y - h * 0.15 }, { x - w * 0.32, y - h * 0.05 }, c, math.max(1.6, s * 0.09));
    dl:AddLine({ x + w * 0.32, y - h * 0.15 }, { x + w * 0.32, y - h * 0.05 }, c, math.max(1.6, s * 0.09));
end
-- (round 11) a pet's paw: a pad and four toes
G.paw = function (dl, x, y, s, c, t)
    dl:AddCircleFilled({ x, y + s * 0.12 }, s * 0.17, c, 0);
    for _, p in ipairs({ { -0.22, -0.06 }, { -0.08, -0.2 }, { 0.08, -0.2 }, { 0.22, -0.06 } }) do dl:AddCircleFilled({ x + p[1] * s, y + p[2] * s }, s * 0.075, c, 0); end
end
-- a pushpin (pinning a floating element): its head, a bar, the needle
G.pin = function (dl, x, y, s, c, t)
    local k = s * 0.3;
    dl:AddCircleFilled({ x, y - k * 0.55 }, k * 0.42, c, 0);
    L(dl, x - k * 0.55, y - k * 0.05, x + k * 0.55, y - k * 0.05, c, t);
    L(dl, x, y - k * 0.05, x, y + k, c, t);
end
G.shield = function (dl, x, y, s, c, t)
    local k = s * 0.32;
    poly(dl, { { x, y - k }, { x + k * 0.9, y - k * 0.65 }, { x + k * 0.75, y + k * 0.3 }, { x, y + k }, { x - k * 0.75, y + k * 0.3 }, { x - k * 0.9, y - k * 0.65 } }, c, t, true);
end
G.hand = function (dl, x, y, s, c, t)   -- a raised hand (party invite)
    local k = s * 0.3;
    for i = -1.5, 1.5 do L(dl, x + i * k * 0.4, y - k * (1.0 - math.abs(i) * 0.15), x + i * k * 0.4, y + k * 0.1, c, t); end
    dl:PathClear(); dl:PathArcTo({ x, y + k * 0.1 }, k * 0.62, 0, math.pi, 10); dl:PathStroke(c, 0, t);
end
G.keyboard = function (dl, x, y, s, c, t)
    local w, h = s * 0.7, s * 0.46;
    dl:AddRect({ x - w / 2, y - h / 2 }, { x + w / 2, y + h / 2 }, c, 3, 0, t);
    for i = -1, 1 do dl:AddCircleFilled({ x + i * w * 0.25, y - h * 0.15 }, s * 0.03, c, 0); end
    L(dl, x - w * 0.25, y + h * 0.2, x + w * 0.25, y + h * 0.2, c, t);
end
-- (jobicons lane) the command line's key: a "/" in a rounded box
G.slash = function (dl, x, y, s, c, t)
    local w = s * 0.62;
    dl:AddRect({ x - w / 2, y - w / 2 }, { x + w / 2, y + w / 2 }, c, s * 0.12, 0, t);
    L(dl, x + w * 0.16, y - w * 0.28, x - w * 0.16, y + w * 0.28, c, t * 1.15);
end
G.music = function (dl, x, y, s, c, t)
    local k = s * 0.3;
    L(dl, x - k * 0.3, y + k * 0.7, x - k * 0.3, y - k, c, t);
    L(dl, x - k * 0.3, y - k, x + k * 0.7, y - k * 0.8, c, t);
    L(dl, x + k * 0.7, y - k * 0.8, x + k * 0.7, y + k * 0.5, c, t);
    dl:AddCircleFilled({ x - k * 0.55, y + k * 0.75 }, s * 0.08, c, 0);
    dl:AddCircleFilled({ x + k * 0.45, y + k * 0.55 }, s * 0.08, c, 0);
end
-- (round 14) a game controller (the pad's drawer), a battle line (the combat stack)
G.gamepad = function (dl, x, y, s, c, t)
    local w, h = s * 0.78, s * 0.44;
    dl:AddRect({ x - w / 2, y - h / 2 }, { x + w / 2, y + h / 2 }, c, h * 0.5, 0, t);
    local k = s * 0.09;
    L(dl, x - w * 0.27 - k, y, x - w * 0.27 + k, y, c, t);
    L(dl, x - w * 0.27, y - k, x - w * 0.27, y + k, c, t);
    dl:AddCircleFilled({ x + w * 0.2, y + k * 0.6 }, s * 0.045, c, 0);
    dl:AddCircleFilled({ x + w * 0.31, y - k * 0.6 }, s * 0.045, c, 0);
end
G.swords = function (dl, x, y, s, c, t)
    local k = s * 0.3;
    L(dl, x - k, y + k, x + k, y - k, c, t);
    L(dl, x + k, y + k, x - k, y - k, c, t);
    L(dl, x - k * 0.95, y + k * 0.35, x - k * 0.35, y + k * 0.95, c, t);
    L(dl, x + k * 0.95, y + k * 0.35, x + k * 0.35, y + k * 0.95, c, t);
end
-- (round 15) the capsule's halves: a grid of dots (the shortcuts, as an app grid) and a D-pad's cross (the buttons)
G.dots_grid = function (dl, x, y, s, c, t)
    local k, d = s * 0.22, math.max(1.6, s * 0.075);
    for i = -1, 1 do for j = -1, 1 do dl:AddCircleFilled({ x + i * k, y + j * k }, d, c, 0); end end
end
G.dpad = function (dl, x, y, s, c, t)
    local a, b = s * 0.36, s * 0.12;
    poly(dl, { { x - b, y - a }, { x + b, y - a }, { x + b, y - b }, { x + a, y - b }, { x + a, y + b }, { x + b, y + b },
        { x + b, y + a }, { x - b, y + a }, { x - b, y + b }, { x - a, y + b }, { x - a, y - b }, { x - b, y - b } }, c, t, true);
    dl:AddCircleFilled({ x, y }, math.max(1.2, s * 0.05), c, 0);
end
-- (round 15) the equipment slots' faint glyphs (an empty slot: its shape, never a word)
G.slot_main = function (dl, x, y, s, c, t) local k = s * 0.32; L(dl, x - k, y + k, x + k * 0.8, y - k * 0.8, c, t); L(dl, x - k * 0.75, y + k * 0.25, x - k * 0.25, y + k * 0.75, c, t); end
G.slot_sub = function (dl, x, y, s, c, t)
    local w, h = s * 0.28, s * 0.34;
    poly(dl, { { x - w, y - h }, { x + w, y - h }, { x + w, y }, { x, y + h }, { x - w, y } }, c, t, true);
end
G.slot_range = function (dl, x, y, s, c, t)
    dl:PathClear(); dl:PathArcTo({ x + s * 0.1, y }, s * 0.34, math.pi * 0.6, math.pi * 1.4, 12); dl:PathStroke(c, 0, t);
    L(dl, x + s * 0.1 + math.cos(math.pi * 0.6) * s * 0.34, y + math.sin(math.pi * 0.6) * s * 0.34, x + s * 0.1 + math.cos(math.pi * 1.4) * s * 0.34, y + math.sin(math.pi * 1.4) * s * 0.34, c, t * 0.7);
end
G.slot_ammo = function (dl, x, y, s, c, t) local k = s * 0.3; L(dl, x - k, y + k, x + k, y - k, c, t); poly(dl, { { x + k * 0.4, y - k }, { x + k, y - k }, { x + k, y - k * 0.4 } }, c, t); end
G.slot_head = function (dl, x, y, s, c, t)
    dl:PathClear(); dl:PathArcTo({ x, y + s * 0.08 }, s * 0.28, math.pi, math.pi * 2, 14); dl:PathStroke(c, 0, t);
    L(dl, x - s * 0.36, y + s * 0.1, x + s * 0.36, y + s * 0.1, c, t);
end
G.slot_neck = function (dl, x, y, s, c, t)
    dl:PathClear(); dl:PathArcTo({ x, y - s * 0.12 }, s * 0.26, math.pi * 0.15, math.pi * 0.85, 12); dl:PathStroke(c, 0, t);
    dl:AddCircle({ x, y + s * 0.22 }, s * 0.07, c, 0, t);
end
G.slot_ear = function (dl, x, y, s, c, t) dl:AddCircle({ x, y + s * 0.12 }, s * 0.12, c, 0, t); L(dl, x, y - s * 0.3, x, y, c, t); end
G.slot_body = function (dl, x, y, s, c, t)
    local w, h = s * 0.3, s * 0.32;
    poly(dl, { { x - w * 0.5, y - h }, { x - w, y - h * 0.6 }, { x - w * 0.65, y - h * 0.2 }, { x - w * 0.55, y + h }, { x + w * 0.55, y + h },
        { x + w * 0.65, y - h * 0.2 }, { x + w, y - h * 0.6 }, { x + w * 0.5, y - h } }, c, t, true);
end
G.slot_hands = function (dl, x, y, s, c, t)
    local w, h = s * 0.2, s * 0.3;
    dl:AddRect({ x - w, y - h * 0.2 }, { x + w, y + h }, c, s * 0.06, 0, t);
    for i = 0, 3 do local fx = x - w + w * 0.25 + i * w * 0.5; L(dl, fx, y - h * 0.2, fx, y - h, c, t * 0.8); end
end
G.slot_ring = function (dl, x, y, s, c, t) dl:AddCircle({ x, y + s * 0.05 }, s * 0.22, c, 0, t); dl:AddCircleFilled({ x, y - s * 0.2 }, s * 0.07, c, 0); end
G.slot_back = function (dl, x, y, s, c, t)
    local w, h = s * 0.22, s * 0.34;
    poly(dl, { { x - w * 0.7, y - h }, { x + w * 0.7, y - h }, { x + w * 1.2, y + h }, { x - w * 1.2, y + h } }, c, t, true);
end
G.slot_waist = function (dl, x, y, s, c, t) local w = s * 0.36; dl:AddRect({ x - w, y - s * 0.08 }, { x + w, y + s * 0.08 }, c, 2, 0, t); dl:AddRect({ x - s * 0.08, y - s * 0.12 }, { x + s * 0.08, y + s * 0.12 }, c, 1, 0, t); end
G.slot_legs = function (dl, x, y, s, c, t)
    local w, h = s * 0.24, s * 0.34;
    poly(dl, { { x - w, y - h }, { x + w, y - h }, { x + w, y + h }, { x + w * 0.2, y + h }, { x, y - h * 0.2 }, { x - w * 0.2, y + h }, { x - w, y + h } }, c, t, true);
end
G.slot_feet = function (dl, x, y, s, c, t)
    local k = s * 0.3;
    poly(dl, { { x - k * 0.5, y - k }, { x + k * 0.1, y - k }, { x + k * 0.1, y + k * 0.2 }, { x + k, y + k * 0.5 }, { x + k, y + k * 0.8 }, { x - k * 0.5, y + k * 0.8 } }, c, t, true);
end
-- (12-11e stacks) the compact combat line's marks (xi_ui_combatfmt): small, drawn (never system emoji: the game's font has
-- none), each filling about 0.7 of s so they read at the log's 11-12 pt
local function burst(dl, x, y, ro, ri, n, c, rot)
    for i = 0, n - 1 do
        local a = rot + i * 2 * math.pi / n;
        local a1, a2 = a - math.pi / n, a + math.pi / n;
        dl:AddTriangleFilled({ x + math.cos(a) * ro, y + math.sin(a) * ro }, { x + math.cos(a1) * ri, y + math.sin(a1) * ri }, { x + math.cos(a2) * ri, y + math.sin(a2) * ri }, c);
    end
    dl:AddCircleFilled({ x, y }, ri, c, 0);
end
G.fx_hit = function (dl, x, y, s, c, t)   -- a blade, point up and right
    local k = s * 0.34;
    L(dl, x - k * 0.55, y + k * 0.55, x + k, y - k, c, t * 1.3);
    L(dl, x - k * 0.9, y + k * 0.1, x - k * 0.1, y + k * 0.9, c, t);
    L(dl, x - k * 0.6, y + k * 0.6, x - k, y + k, c, t * 1.4);
end
G.fx_crit = function (dl, x, y, s, c) burst(dl, x, y, s * 0.46, s * 0.17, 8, c, -math.pi / 2); end
G.fx_miss = function (dl, x, y, s, c, t) local k = s * 0.26; L(dl, x - k, y - k, x + k, y + k, c, t * 1.2); L(dl, x - k, y + k, x + k, y - k, c, t * 1.2); end
G.fx_spark = function (dl, x, y, s, c, t, big) burst(dl, x, y, s * (big and 0.48 or 0.4), s * 0.13, 4, c, -math.pi / 2); end
G.fx_ws = function (dl, x, y, s, c) burst(dl, x, y, s * 0.4, s * 0.16, 5, c, -math.pi / 2); end
G.fx_heal = function (dl, x, y, s, c, t) local k = s * 0.3; L(dl, x - k, y, x + k, y, c, t * 1.6); L(dl, x, y - k, x, y + k, c, t * 1.6); end
G.fx_kill = function (dl, x, y, s, c)   -- a skull
    local r = s * 0.27;
    dl:AddCircleFilled({ x, y - s * 0.05 }, r, c, 0);
    dl:AddRectFilled({ x - r * 0.6, y + r * 0.5 }, { x + r * 0.6, y + r * 1.25 }, c, 1);
    local e = K.C.shade or 0xFF000000;
    dl:AddCircleFilled({ x - r * 0.4, y - s * 0.05 }, r * 0.28, e, 0);
    dl:AddCircleFilled({ x + r * 0.4, y - s * 0.05 }, r * 0.28, e, 0);
end
G.fx_up = function (dl, x, y, s, c) local k = s * 0.3; dl:AddTriangleFilled({ x, y - k }, { x + k, y + k * 0.7 }, { x - k, y + k * 0.7 }, c); end
G.fx_down = function (dl, x, y, s, c) local k = s * 0.3; dl:AddTriangleFilled({ x - k, y - k * 0.7 }, { x + k, y - k * 0.7 }, { x, y + k }, c); end
G.fx_drop = function (dl, x, y, s, c, t)   -- a small pouch
    local r = s * 0.26;
    dl:AddCircleFilled({ x, y + r * 0.35 }, r, c, 0);
    L(dl, x - r * 0.55, y - r * 0.85, x + r * 0.55, y - r * 0.85, c, t * 1.2);
end
G.fx_chain = function (dl, x, y, s, c, t) local r = s * 0.17; dl:AddCircle({ x - r * 0.8, y + r * 0.4 }, r, c, 0, t); dl:AddCircle({ x + r * 0.8, y - r * 0.4 }, r, c, 0, t); end
G.fx_shadow = function (dl, x, y, s, c, t) dl:AddCircle({ x, y }, s * 0.26, c, 0, t); dl:AddCircleFilled({ x + s * 0.08, y }, s * 0.16, c, 0); end
G.fx_to = function (dl, x, y, s, c, t) local k = s * 0.16; poly(dl, { { x - k * 0.6, y - k }, { x + k * 0.6, y }, { x - k * 0.6, y + k } }, c, t); end
G.fx_arrow = function (dl, x, y, s, c, t)   -- a ranged shot: an arrow up and right
    local k = s * 0.34;
    L(dl, x - k, y + k, x + k, y - k, c, t * 1.2);
    dl:AddTriangleFilled({ x + k * 1.1, y - k * 1.1 }, { x + k * 0.1, y - k * 0.8 }, { x + k * 0.8, y - k * 0.1 }, c);
end
K.G = G;

--[[ (12-11 nofl, Onzozo: "the weapon skills ... was showing a white box") THE one image path: every picture Full UI draws
goes through K.image. The host draws an unknown texture id as its white texture (host/addons/gui.cpp, the draw loop:
"t && t->gpu ? t->gpu : g_white"), and the binding reads anything that is not a number as id 0 (gui_lua.cpp opt_tex): so
a picture's NAME handed over for its texture (the flurry's weapon skill pill did exactly that) was a white square.
Here a ref that cannot be a texture (nil, 0, a string, a table, false; the previews' tagged strings 'PNG:...' only
while the preview harness runs) draws NOTHING, returns false and is logged once; the caller draws its glyph instead.
  K.image(dl, ref, x, y, w, h, tint, r, uv0, uv1) -> true when drawn ]]
K.img_seen = {};   -- the refused refs already logged (where and what), and the count (the checks)
K.img_refused = 0;
function K.image_ok(ref)
    local t = type(ref);
    if (t == 'number') then return ref ~= 0 and ref == ref; end
    if (t == 'userdata' or t == 'cdata') then return ref ~= nil; end
    if (t == 'string') then return xi ~= nil and xi.preview_png ~= nil and ref:match('^%u+:') ~= nil; end
    return false;
end
local img_tint = nil;
function K.image(dl, ref, x, y, w, h, tint, r, uv0, uv1)
    if (ref == nil or dl == nil) then return false; end   -- (no picture: the caller's glyph; not worth a line)
    if (not K.image_ok(ref)) then
        K.img_refused = K.img_refused + 1;
        local at = debug and debug.getinfo and debug.getinfo(2, 'Sl') or nil;
        local key = ('%s:%s %s'):format(at and at.short_src or '?', at and at.currentline or 0, type(ref));
        if (not K.img_seen[key]) then
            K.img_seen[key] = true;
            if (xi and xi.log) then pcall(xi.log, ('[fullui] image: not a texture (%s %q) at %s: drawn as nothing'):format(type(ref), tostring(ref):sub(1, 40), key)); end
        end
        return false;
    end
    img_tint = img_tint or K.rgba(255, 255, 255);
    tint = tint or img_tint;
    uv0, uv1 = uv0 or { 0, 0 }, uv1 or { 1, 1 };
    if (r and r > 0) then   -- (rounded when the binding has it: the phone's has no AddImageRounded, r17f1)
        local okR, fn = pcall(function () return dl.AddImageRounded; end);
        if (okR and fn ~= nil and pcall(fn, dl, ref, { x, y }, { x + w, y + h }, uv0, uv1, tint, r)) then return true; end
    end
    return (pcall(dl.AddImage, dl, ref, { x, y }, { x + w, y + h }, uv0, uv1, tint)) == true;
end

-- (main menu) an Apple SF Symbol, pre-rendered white (tools/symbols/sf_png.swift -> addons/fullui/art/sym_<name>.png) and
-- tinted col by the image's tint, centred at (cx, cy) in a box s pt across. False when the picture is not there (the
-- caller draws its glyph then).
local sym_art = nil;
function K.symbol(dl, name, cx, cy, s, col)
    if (name == nil) then return false; end
    if (sym_art == nil) then local ok, A = pcall(require, 'xi_ui_art'); sym_art = ok and type(A) == 'table' and A or false; end
    local ref = sym_art and sym_art.png('fullui/art/sym_' .. name) or nil;
    if (ref == nil) then return false; end
    sym_art.image(dl, ref, cx - s * 0.5, cy - s * 0.5, s, s, 0, col or C.label);
    return true;
end

function K.glyph(dl, name, cx, cy, s, col, t, bg)
    local f = G[name] or G.dot;
    f(dl, cx, cy, s, col or C.label, t or math.max(1.5, s / 14), bg);
end

-------------------------------------------------------------------------------- touch

local gest = {};          -- the finger: { id, sx, sy, lx, ly, moved, axis, frame }
K.frame_no = 0;

function K.tick() K.frame_no = K.frame_no + 1; end
function K.reset_touch() gest = {}; end

-- (round 10) layers: ImGui gives a press to the FIRST item under the finger, so an element drawn on top of
-- another (a popover over the party stack, the compose bar over the job handle) loses its taps to the one
-- drawn first. A layer's rect is declared before anything is drawn (K.block, the frame's top layer first);
-- a zone made in another layer is not made at all while the finger is in it (K.layer: the current one).
K.blocks, K.layer = {}, nil;
function K.block(layer, x, y, w, h) K.blocks[#K.blocks + 1] = { layer, x, y, w, h }; end
local function blocked(mx, my)
    for _, b in ipairs(K.blocks) do
        if (b[1] ~= K.layer and mx >= b[2] and mx < b[2] + b[4] and my >= b[3] and my < b[3] + b[5]) then return true; end
    end
    return false;
end

-- (r17r3, Onzozo: "i had to press ... three times when i saw it respond to what i think is a partial detection") a tap
-- is cancelled once the finger travels 8 pt (a drag), and a thumb's quick tap on the phone often travels more: the
-- press lit the control, the lift did nothing. Controls that are only ever tapped (target chips, the actions beside
-- them, the fan's buttons) take a wider slop: K.TAP_SLOP, by the zone id's start. Their touches are traced too
-- (K.trace(id, info) when set: down / up, how long, how far, tap or why not).
K.TAP_SLOP = { { '##fu_gm_', 24 }, { '##fu_f_targets', 24 }, { '##fu_f_chipmore', 24 }, { '##fu_follow_', 24 }, { '##fu_capsule', 24 }, { '##fu_fan_outside', nil }, { '##fu_fan_', 24 } };
local function slop_of(id)
    for _, e in ipairs(K.TAP_SLOP) do if (id:sub(1, #e[1]) == e[1]) then return e[2]; end end
    return nil;
end
K.slop_of = slop_of;
-- One zone: everything under (x, y, w, h). See the header.
function K.zone(id, x, y, w, h)
    local z = { id = id, x = x, y = y, w = w, h = h, dx = 0, dy = 0 };
    if (w < 1 or h < 1) then return z; end
    if (#K.blocks > 0) then
        local mx, my = v2(imgui.GetMousePos());
        if (blocked(mx, my)) then
            if (gest.id == id) then gest = {}; end   -- (a layer came up over a finger already down here: no tap)
            return z;
        end
    end
    imgui.SetCursorScreenPos({ x, y });
    imgui.InvisibleButton(id, { w, h });
    local active = imgui.IsItemActive();
    local mx, my = v2(imgui.GetMousePos());
    local valid = mx > -100000 and my > -100000;
    if (active) then
        if (gest.id ~= id) then
            gest = { id = id, sx = mx, sy = my, lx = mx, ly = my, moved = false, vx = 0, vy = 0, t0 = K.now or 0, slop = slop_of(id) };
            if (gest.slop and K.trace) then pcall(K.trace, id, { down = true, x = mx, y = my }); end
        end
        if (valid) then
            z.dx, z.dy = mx - gest.lx, my - gest.ly;
            gest.lx, gest.ly = mx, my;
        end
        local tx, ty = gest.lx - gest.sx, gest.ly - gest.sy;
        local sl = gest.slop or 8;
        if (not gest.moved and (math.abs(tx) > sl or math.abs(ty) > sl)) then
            gest.moved = true;
            gest.axis = math.abs(tx) > math.abs(ty) and 'x' or 'y';
            -- the first move counts from the press, not from the threshold
            z.dx, z.dy = tx, ty;
        end
        gest.vx = gest.vx * 0.5 + z.dx * 0.5;
        gest.vy = gest.vy * 0.5 + z.dy * 0.5;
        z.active, z.moved, z.axis, z.tx, z.ty = true, gest.moved, gest.axis, tx, ty;
        if (not gest.moved) then z.press = { gest.sx, gest.sy }; z.held = (K.now or 0) - (gest.t0 or 0); end
        z.gest = gest;
    elseif (gest.id == id) then
        -- lifted this frame
        if (gest.long) then   -- (round 11) a long press already handled: no tap on the lift
        elseif (not gest.moved) then
            z.tap = { gest.sx, gest.sy };
        else
            local tx, ty = gest.lx - gest.sx, gest.ly - gest.sy;
            z.axis = gest.axis;
            z.fling_x, z.fling_y = gest.vx, gest.vy;
            if (gest.axis == 'x' and math.abs(tx) > 50) then z.swipe = tx < 0 and 'left' or 'right'; end
            if (gest.axis == 'y' and math.abs(ty) > 40) then z.swipe = ty < 0 and 'up' or 'down'; end
        end
        z.released = true;
        z.x0, z.y0 = gest.sx, gest.sy;   -- (round 14) where a swipe started (the home capsule's halves)
        if (gest.slop and K.trace) then
            local tx, ty = gest.lx - gest.sx, gest.ly - gest.sy;
            pcall(K.trace, id, { up = true, x = gest.lx, y = gest.ly, held = (K.now or 0) - (gest.t0 or 0), travel = math.sqrt(tx * tx + ty * ty),
                tap = z.tap ~= nil, why = gest.long and 'long press' or (gest.moved and ('moved past ' .. gest.slop .. ' pt')) or nil });
        end
        gest = {};
    end
    return z;
end

-- (round 11) a long press (0.45 s, not moved) inside the rect: true once; the lift after it is not a tap
function K.long(z, x, y, w, h)
    if (z == nil or z.inert or not z.active or z.moved or z.gest == nil or z.gest.long) then return false; end
    if ((z.held or 0) < 0.45 or not K.inside(z.press, x, y, w, h)) then return false; end
    z.gest.long = true;
    K.haptic('medium');
    return true;
end

function K.inside(p, x, y, w, h)
    return p ~= nil and p[1] >= x and p[1] < x + w and p[2] >= y and p[2] < y + h;
end

-- did the zone's finger press / tap inside this rect
-- (an inert zone, { inert = true }, is a page drawn under a sheet: it never hits)
-- (round 10) iOS's feedback under the thumb: a light tap for a control that took a tap (once a frame), firmer for
-- the actions that do something in the game (K.haptic('medium')); nothing off the phone
local haptic_frame = -1;
function K.haptic(kind)
    if (K.no_haptics) then return; end   -- (round 12) Layout -> Safety's Haptics off, safe mode
    if (xi and xi.ui and xi.ui.haptic) then pcall(xi.ui.haptic, kind or 'light'); end
end
function K.hit(z, what, x, y, w, h)
    if (z == nil or z.inert) then return false; end
    local p = (what == 'press') and z.press or z.tap;
    local r = K.inside(p, x, y, w, h);
    if (r and what == 'tap' and haptic_frame ~= K.frame_no) then haptic_frame = K.frame_no; K.haptic('light'); end
    return r;
end

-- Scroll state by id: { y, x, v } with a little fling after the finger lifts.
local scrolls = {};
function K.scroll(id)
    local s = scrolls[id];
    if (s == nil) then s = { x = 0, y = 0, v = 0 }; scrolls[id] = s; end
    return s;
end
function K.scroll_reset(id) scrolls[id] = nil; end

-- moves s along axis ('x' or 'y') by the zone's drag; max is how far it may go (content - view)
function K.scroll_apply(s, z, axis, max)
    max = math.max(0, max or 0);
    local k = axis;
    if (z.active and z.moved and z.axis == axis) then
        s[k] = s[k] - (axis == 'x' and z.dx or z.dy);
        s.v = 0;
    elseif (z.released and z.axis == axis) then
        s.v = -(axis == 'x' and (z.fling_x or 0) or (z.fling_y or 0));
    elseif (math.abs(s.v or 0) > 0.3) then
        s[k] = s[k] + s.v;
        s.v = s.v * 0.92;
    else
        s.v = 0;
    end
    if (s[k] < 0) then s[k] = 0; s.v = 0; end
    if (s[k] > max) then s[k] = max; s.v = 0; end
    return s[k];
end

-------------------------------------------------------------------------------- clip

function K.clip(dl, x, y, w, h) dl:PushClipRect({ x, y }, { x + w, y + h }, true); end
function K.unclip(dl) dl:PopClipRect(); end

-------------------------------------------------------------------------------- controls

-- A segmented control (iOS's: a gray track, the chosen segment a lighter gray, its label semibold).
-- items: labels; sel: 1-based; badges: [i] = count. Returns the tapped index. The track is drawn h tall;
-- each segment's target is the zone's whole height (keep the zone 40 pt or more).
function K.segmented(dl, z, x, y, w, h, items, sel, badges)
    local n = #items;
    if (n == 0) then return nil; end
    local r = math.min(9, h * 0.32);
    K.rect(dl, x, y, w, h, C.track, r);
    local sw = (w - 4) / n;
    local size = K.T.footnote;
    local tapped;
    for i = 1, n do
        local sx = x + 2 + (i - 1) * sw;
        if (i == sel) then
            K.rect(dl, sx, y + 2, sw, h - 4, C.seg_on, r - 2);
        elseif (i > 1 and i ~= sel + 1) then
            dl:AddLine({ sx, y + h * 0.28 }, { sx, y + h * 0.72 }, C.sep, 1);
        end
        local pressed = K.hit(z, 'press', sx, z.y, sw, z.h);
        local wt = (i == sel) and 'semibold' or 'regular';
        -- (showcase audit) a label a little too wide for its segment ("Battle" in Chat's seven) is set up to 2 pt
        -- smaller before it is ever cut with "..."
        local lsz = size;
        while (lsz > size - 2 and K.tw(items[i], lsz, wt) > sw - 6) do lsz = lsz - 0.5; end
        local label = K.fit(items[i], lsz, sw - 6, wt);
        K.text_c(dl, sx, K.vc(y, h, lsz), sw, lsz, pressed and C.label2 or C.label, label, wt);
        if (badges and badges[i] and badges[i] > 0) then
            K.badge(dl, math.min(sx + sw - 6, sx + sw * 0.5 + K.tw(label, lsz, wt) * 0.5 + 8), y + 1, badges[i]);
        end
        if (K.hit(z, 'tap', sx, z.y, sw, z.h)) then tapped = i; end
    end
    return tapped;
end

-- (round 10) iOS's switch at (x, y) (51 x 31), sliding with a spring (id: its own motion)
function K.switch(dl, id, x, y, on)
    local f = K.spring('sw_' .. id, on and 1 or 0, 0.28, 0.82);
    local track = on and C.green or C.fill;
    K.rect(dl, x, y, 51, 31, C.fill, 15.5);
    if (f > 0.01) then K.rect(dl, x, y, 51, 31, K.fade(C.green, f), 15.5); end
    local kx = x + 2 + 13.5 + f * 20;
    K.circle(dl, kx, y + 15.5 + 1, 13.5, K.alpha(C.shade, 40));
    K.circle(dl, kx, y + 15.5, 13.5, C.on_color);
end

-- (round 10) iOS's tab bar: a chrome strip with a hairline on top, each tab a glyph over its caption, the chosen
-- one in the tint. items: { { label, glyph } }. Returns the tapped index. Each tab's target is its whole column.
function K.tabbar(dl, z, x, y, w, h, items, sel, badges)
    local n = #items;
    if (n == 0) then return nil; end
    K.hairline(dl, x, y, x + w, C.sep);
    local tw = w / n;
    local tapped;
    for i = 1, n do
        local tx = x + (i - 1) * tw;
        local on = i == sel;
        local pressed = K.hit(z, 'press', tx, z.y, tw, z.h);
        local col = on and C.tint or (pressed and C.label or C.gray);
        local gy = y + h * 0.38;
        K.glyph(dl, items[i][2] or 'dot', tx + tw * 0.5, gy, 22, col, 1.7);
        local cap = K.fit(items[i][1], 11, tw - 4, 'semibold');   -- (round 11: 11 pt, legible)
        K.text_c(dl, tx, y + h * 0.64, tw, 11, col, cap, 'semibold');
        if (badges and badges[i] and badges[i] > 0) then K.badge(dl, tx + tw * 0.5 + 13, gy - 9, badges[i]); end
        if (K.hit(z, 'tap', tx, z.y, tw, z.h)) then tapped = i; end
    end
    return tapped;
end

-- Capsule chips in a row that scrolls across. items: { label, count?, col? }. Returns the tapped index.
-- Each chip's target is the zone's whole height (a 44 pt row for a 36 pt chip). While the row is wider
-- than w, it is laid out so the next chip is seen cut at the edge (never a clean gap there), and a
-- fade and a small chevron mark the side with more.
-- (round 15) a short fade at a scrolled row's cut edge ('right' or 'left') into what it sits on
function K.edge_fade(dl, x, y, w, h, side, under)
    under = under or C.surface;
    if (side == 'bottom') then dl:AddRectFilledMultiColor({ x, y }, { x + w, y + h }, K.fade(under, 0), K.fade(under, 0), K.fade(under, 0.9), K.fade(under, 0.9)); return; end
    if (side == 'left') then dl:AddRectFilledMultiColor({ x, y }, { x + w, y + h }, K.fade(under, 0.9), K.fade(under, 0), K.fade(under, 0), K.fade(under, 0.9));
    else dl:AddRectFilledMultiColor({ x, y }, { x + w, y + h }, K.fade(under, 0), K.fade(under, 0.9), K.fade(under, 0.9), K.fade(under, 0)); end
end
-- (polish r1) a scrolled view's edges: a short fade into what it sits on where more is above or below (iOS's scroll
-- edge effect), so a cut row reads as "more", never as clipped
function K.scroll_edges(dl, x, y, w, h, off, total, under)
    if (total == nil or total <= h + 1) then return; end
    local fh = math.min(22, h * 0.12);
    if (off > 1) then dl:AddRectFilledMultiColor({ x, y }, { x + w, y + fh }, K.fade(under or C.surface, 0.85), K.fade(under or C.surface, 0.85), K.fade(under or C.surface, 0), K.fade(under or C.surface, 0)); end
    if (off < total - h - 1) then K.edge_fade(dl, x, y + h - fh, w, fh, 'bottom', under); end
end
-- (polish r1) a tag: a capsule tinted in its colour with the label in the label colour (status timers, Rare / Ex,
-- counts); ring: a hairline in the colour too (an alert)
function K.tag(dl, x, y, w, h, col, label, size, ring)
    K.rect(dl, x, y, w, h, K.fade(col, 0.24), h * 0.5);
    if (ring) then K.stroke(dl, x, y, w, h, col, h * 0.5, 1.2); end
    K.text_c(dl, x, K.vc(y, h, size), w, size, C.label, label, 'semibold');
end
function K.chips(dl, z, s, x, y, w, h, items, sel, under)
    under = under or C.surface;   -- what the row sits on (for the fade at a cut edge; round 15: the sheet's, not black)
    local size = K.T.footnote;
    local gap, padx = 8, 14;
    local function measure(px)
        local ws, total = {}, 0;
        for i, it in ipairs(items) do
            local label = it.label;
            if (it.count ~= nil) then label = label .. '  ' .. tostring(it.count); end
            ws[i] = { label = label, w = K.tw(label, size, (i == sel) and 'semibold' or 'regular') + px * 2 };
            total = total + ws[i].w + (i > 1 and gap or 0);
        end
        return ws, total;
    end
    local ws, total = measure(padx);
    if (total > w) then
        -- where the edge cuts at rest: at least 30 pt of the next chip seen, and not all of it
        for _ = 1, 6 do
            local cx, cut = 0, nil;
            for i = 1, #ws do
                if (cx + ws[i].w > w) then cut = { i = i, seen = w - cx }; break; end
                cx = cx + ws[i].w + gap;
            end
            if (cut == nil or cut.i < 2) then break; end
            if (cut.seen >= 30 and cut.seen <= ws[cut.i].w - 16) then break; end
            -- too little seen (or none): narrower chips before it; nearly all seen: wider
            local k = (cut.seen < 30) and -math.ceil((30 - cut.seen) / ((cut.i - 1) * 2)) or math.ceil((cut.seen - ws[cut.i].w + 24) / ((cut.i - 1) * 2));
            padx = math.max(9, math.min(20, padx + k));
            ws, total = measure(padx);
            if (padx == 9 or padx == 20) then break; end
        end
    end
    local off = K.scroll_apply(s, z, 'x', total - w);
    K.clip(dl, x, y, w, h);
    local cx = x - off;
    local tapped;
    local hy, hh = math.min(y, z.y or y), math.max(h, z.h or h);
    for i, it in ipairs(items) do
        local cw = ws[i].w;
        if (cx + cw > x and cx < x + w) then
            local on = (i == sel);
            local pressed = K.hit(z, 'press', cx, hy, cw, hh);
            local bg = on and (it.col or C.accent_fill) or C.fill;
            if (pressed) then bg = on and K.fade(bg, 0.7) or C.fill2; end
            K.rect(dl, cx, y, cw, h, bg, h * 0.5);
            K.text_c(dl, cx, K.vc(y, h, size), cw, size, on and K.on(it.col or C.accent_fill) or (it.col or C.label), ws[i].label, on and 'semibold' or 'regular');
            if (K.hit(z, 'tap', cx, hy, cw, hh)) then tapped = i; end
        end
        cx = cx + cw + gap;
    end
    K.unclip(dl);
    -- the side with more: a short fade over the cut chip, and a chevron
    if (total > w) then
        if (off < total - w - 1) then
            K.edge_fade(dl, x + w - 18, y, 18, h, 'right', under);
            K.glyph(dl, 'chevron_r', x + w - 4, y + h * 0.5, 22, C.label2, 2);
        end
        if (off > 1) then
            K.edge_fade(dl, x, y, 18, h, 'left', under);
            K.glyph(dl, 'chevron_l', x + 4, y + h * 0.5, 22, C.label2, 2);
        end
    end
    return tapped;
end

-- A capsule button. style: 'filled' (tint), 'gray', 'plain' (tint text), 'red' (filled destructive),
-- 'red_plain', 'green'. Returns tapped. The rect is the target (keep it >= 44 pt tall where it fits).
function K.button(dl, z, x, y, w, h, label, style, size)
    style = style or 'filled';
    size = size or K.T.headline;
    local pressed = K.hit(z, 'press', x, y, w, h);
    local bg, fg;
    if (style == 'filled') then bg, fg = C.accent_fill, C.on_tint;
    elseif (style == 'green') then bg, fg = C.green, C.on_green;
    elseif (style == 'red') then bg, fg = C.red, C.on_color;
    elseif (style == 'gray') then bg, fg = C.fill, C.label;
    elseif (style == 'red_plain') then bg, fg = nil, C.red;
    else bg, fg = nil, C.tint; end
    if (bg ~= nil) then
        K.rect(dl, x, y, w, h, pressed and K.fade(bg, 0.6) or bg, h * 0.5);
    elseif (pressed) then
        K.rect(dl, x, y, w, h, C.fill, h * 0.5);
    end
    local wt = (bg ~= nil) and 'semibold' or 'regular';
    local l = K.fit(label, size, w - 12, wt);
    K.text_c(dl, x, K.vc(y, h, size), w, size, pressed and K.fade(fg, 0.7) or fg, l, wt);
    return K.hit(z, 'tap', x, y, w, h);
end

-- A round icon button (compose, close): returns tapped
function K.round_button(dl, z, cx, cy, r, glyph, bg, fg)
    local hr = math.max(r, 22);   -- the target: at least 44 pt across
    local pressed = K.hit(z, 'press', cx - hr, cy - hr, hr * 2, hr * 2);
    K.circle(dl, cx, cy, r, pressed and K.fade(bg or C.tint, 0.6) or (bg or C.tint));
    K.glyph(dl, glyph, cx, cy, r * 1.2, fg or K.on(bg));
    return K.hit(z, 'tap', cx - hr, cy - hr, hr * 2, hr * 2);
end

-- An iOS navigation bar: '< back' (tint) at the left, the title centred. Returns whether back was tapped.
function K.nav(dl, z, x, y, w, h, title, back)
    local size = K.T.headline;
    local tapped = false;
    if (back) then
        local bw = K.tw(back, K.T.body) + 30;
        local pressed = K.hit(z, 'press', x, y, bw, h);
        local col = pressed and K.fade(C.tint, 0.5) or C.tint;
        K.glyph(dl, 'chevron_l', x + 9, y + h * 0.5, 28, col, 2.5);
        K.text(dl, x + 20, K.vc(y, h, K.T.body), K.T.body, col, back);
        tapped = K.hit(z, 'tap', x, y, bw, h);
    end
    local tl = K.fit(title, size, w * 0.5, 'semibold');
    K.text_c(dl, x, K.vc(y, h, size), w, size, C.label, tl, 'semibold');
    return tapped;
end

-- Section header text (footnote caps, secondary) at the list's margin
function K.section_header(dl, x, y, text)
    K.text(dl, x, y, K.T.footnote, C.label2, tostring(text):upper());
end

--[[ An inset grouped list in a scrolling zone.
     sections: { { header = 'TITLE', footer = 'text', rows = { row, ... } }, ... }
     row: { key, title, sub (second line), value (right, secondary), value_col, title_col,
            icon = glyph name | { image = ref }, icon_bg (a rounded square behind the glyph),
            chevron, check, h (row height), disabled, draw = fn(dl, x, y, w, h, row) (custom content) }
     Returns the tapped row (or nil), and the content height. --]]
function K.list(dl, z, s, x, y, w, h, sections, opts)
    opts = opts or {};
    local T = K.T;
    local m = opts.margin or T.margin;
    local rad = 12;
    -- measure
    local total = opts.top or 0;
    for _, sec in ipairs(sections) do
        total = total + (sec.header and 24 or 6);
        for _, row in ipairs(sec.rows) do total = total + (row.h or T.row); end
        if (sec.footer) then total = total + 22; end
    end
    total = total + 12;
    local off = K.scroll_apply(s, z, 'y', total - h);
    K.clip(dl, x, y, w, h);
    local cy = y - off + (opts.top or 0);
    local tapped, tapped_d;
    for si, sec in ipairs(sections) do
        if (sec.header) then
            if (cy + 6 + T.footnote <= y + h + 1) then K.section_header(dl, x + m + 12, cy + 6, sec.header); end   -- (pg-social) none past the foot
            cy = cy + 24;
        else
            cy = cy + 6;
        end
        local gx, gw = x + m, w - m * 2;
        local gh = 0;
        for _, row in ipairs(sec.rows) do gh = gh + (row.h or T.row); end
        if (cy + gh > y and cy < y + h) then K.rect(dl, gx, cy, gw, gh, C.grouped, rad); end
        for ri, row in ipairs(sec.rows) do
            local rh = row.h or T.row;
            row._y = cy;   -- (round 11) where it is on screen (a long press finds its row)
            if (cy + rh > y and cy < y + h) then
                local pressed = (not row.disabled) and (row.key ~= nil) and K.hit(z, 'press', gx, cy, gw, rh) and K.inside(z.press, x, y, w, h);
                if (pressed) then
                    local flags = 0;
                    if (#sec.rows == 1) then flags = 0;
                    elseif (ri == 1) then flags = 48;
                    elseif (ri == #sec.rows) then flags = 192;
                    else flags = 256; end   -- ImDrawFlags_RoundCornersNone
                    K.rect_f(dl, gx, cy, gw, rh, C.fill, (flags == 256) and 0 or rad, flags);
                end
                local tx = gx + 12;
                if (row.icon or row.art or row.job or row.sym or row.pic) then
                    local isz = row.isz or math.min(28, rh - 8);
                    local ix, iy = gx + 10, cy + (rh - isz) * 0.5;
                    local okA, Art = pcall(require, 'xi_ui_art');   -- (round 11) pictures: an action's, a job's badge
                    if (not okA) then Art = nil; end
                    if (row.pic and row.pic(dl, ix, iy, isz, row)) then   -- (1211d polish) a row's own picture (a trust's portrait); false: the rest
                    elseif (row.art and Art and (not row.icon or Art.action(row.art[1], row.art[2]) ~= nil)) then   -- (a glyph row: its picture only when there is one)
                        Art.tile(dl, row.art[1], row.art[2], ix, iy, isz, row.art.dim);
                    elseif (row.job and Art) then
                        Art.job(dl, row.job, ix, iy, isz);
                    elseif (type(row.icon) == 'table' and row.icon.image) then
                        K.image(dl, row.icon.image, ix, iy, isz, isz, nil, 7);
                    elseif (row.sym and row.icon_bg) then   -- (main menu) a symbol on its tinted square, as Settings
                        K.rect(dl, ix, iy, isz, isz, row.icon_bg, 7);
                        if (not K.symbol(dl, row.sym, ix + isz * 0.5, iy + isz * 0.5, isz * 0.78, C.on_color)) then
                            K.glyph(dl, row.icon or 'dot', ix + isz * 0.5, iy + isz * 0.5, isz * 0.85, C.on_color);
                        end
                    elseif (row.icon) then
                        if (row.icon_bg) then K.rect(dl, ix, iy, isz, isz, row.icon_bg, 7); end
                        K.glyph(dl, row.icon, ix + isz * 0.5, iy + isz * 0.5, isz * (row.icon_bg and 0.85 or 1.0), row.icon_bg and C.on_color or (row.icon_col or C.tint));
                    end
                    tx = ix + isz + 10;
                end
                local right = gx + gw - 12;
                if (row.chevron) then
                    K.glyph(dl, 'chevron_r', right - 3, cy + rh * 0.5, 26, C.label3, 2);
                    right = right - 20;
                end
                if (row.check) then
                    K.glyph(dl, 'check', right - 8, cy + rh * 0.5, 26, C.tint, 2.2);
                    right = right - 26;
                end
                if (row.draw) then
                    row.draw(dl, tx, cy, right - tx, rh, row);
                else
                    local vw = 0;
                    if (row.value ~= nil and row.value ~= '') then
                        local vs = K.fit(row.value, T.body, (right - tx) * 0.55);
                        vw = K.tw(vs, T.body) + 10;
                        K.text_r(dl, right, K.vc(cy, rh, T.body), T.body, row.value_col or C.label2, vs);
                    end
                    local tw = right - tx - vw;
                    local tc = row.disabled and C.label3 or (row.title_col or C.label);
                    if (row.sub) then
                        local ty = cy + (rh - T.body - T.footnote - 3) * 0.5;
                        K.text(dl, tx, ty, T.body, tc, K.fit(row.title, T.body, tw));
                        K.text(dl, tx, ty + T.body + 3, T.footnote, row.sub_col or C.label2, K.fit(row.sub, T.footnote, tw));
                    else
                        K.text(dl, tx, K.vc(cy, rh, T.body), T.body, tc, K.fit(row.title, T.body, tw));
                    end
                end
                if (ri < #sec.rows) then K.hairline(dl, tx, cy + rh - 0.5, gx + gw); end
                -- (round 15) slop: a row under 40 pt takes a finger up to 40 pt tall (centred on it); where two rows'
                -- slop meet, the nearer row's centre wins (one row only)
                local sl = math.max(0, (K.SLOP - rh) * 0.5);
                -- (group pack) the finger area cut to the list (the same taps: a tap must be inside the list anyway)
                local ty0, ty1 = math.max(cy - sl, y), math.min(cy + rh + sl, y + h);
                if (row.key ~= nil and not row.disabled and ty1 > ty0 and K.hit(z, 'tap', gx, ty0, gw, ty1 - ty0) and K.inside(z.tap, x, y, w, h)) then
                    local d = math.abs(z.tap[2] - (cy + rh * 0.5));
                    if (tapped == nil or d < tapped_d) then tapped, tapped_d = row, d; end
                end
            end
            cy = cy + rh;
        end
        if (sec.footer) then
            if (cy + 5 + T.footnote <= y + h + 1) then K.text(dl, x + m + 12, cy + 5, T.footnote, C.label2, K.fit(sec.footer, T.footnote, w - m * 2 - 24)); end   -- (pg-social) none past the foot
            cy = cy + 22;
        end
    end
    K.unclip(dl);
    K.scroll_edges(dl, x, y, w, h, off, total);
    K.scrollbar(dl, x + w - 4, y, h, off, total);
    if (K.measure) then K.measure = math.max(K.measure, y + total); end   -- (polish: the page frame learns its content's height)
    return tapped, total;
end

-- A thin scroll indicator while there is more than fits
function K.scrollbar(dl, x, y, h, off, total)
    if (total <= h + 1) then return; end
    local bh = math.max(24, h * h / total);
    local by = y + (h - bh) * (off / (total - h));
    K.rect(dl, x, by + 2, 3, bh - 4, C.label3, 1.5);
end

--[[ A grid of tiles (Menu): tiles { key, label, glyph, col, badge, disabled }, cols across, tile height th.
     Scrolls up and down in zone z. Returns the tapped tile. --]]
function K.grid(dl, z, s, x, y, w, h, tiles, cols, th, opts)
    opts = opts or {};
    local gap = opts.gap or 8;
    local rows = math.ceil(#tiles / cols);
    local total = rows * th + (rows - 1) * gap + (opts.top or 0) + 4;
    local off = K.scroll_apply(s, z, 'y', total - h);
    local tw = (w - gap * (cols - 1)) / cols;
    K.clip(dl, x, y, w, h);
    local tapped;
    for i, t in ipairs(tiles) do
        local c, r = (i - 1) % cols, math.floor((i - 1) / cols);
        local tx, ty = x + c * (tw + gap), y - off + (opts.top or 0) + r * (th + gap);
        if (ty + th > y and ty < y + h) then
            local pressed = K.hit(z, 'press', tx, ty, tw, th) and K.inside(z.press, x, y, w, h);
            K.rect(dl, tx, ty, tw, th, pressed and C.fill or C.grouped, 12);
            local gs = math.min(th * 0.42, 24);
            local col = t.disabled and C.label3 or (t.col or C.tint);
            if (opts.inline) then
                -- glyph left, label right (short tiles)
                if (not K.symbol(dl, t.sym, tx + 10 + gs * 0.5, ty + th * 0.5, gs, col)) then K.glyph(dl, t.glyph, tx + 10 + gs * 0.5, ty + th * 0.5, gs, col); end
                K.text(dl, tx + 16 + gs, K.vc(ty, th, K.T.footnote), K.T.footnote, t.disabled and C.label3 or C.label,
                    K.fit(t.label, K.T.footnote, tw - gs - 22));
            else
                if (not K.symbol(dl, t.sym, tx + tw * 0.5, ty + th * 0.36, gs, col)) then K.glyph(dl, t.glyph, tx + tw * 0.5, ty + th * 0.36, gs, col); end
                K.text_c(dl, tx + 2, ty + th - K.T.caption - 7, tw - 4, K.T.caption, t.disabled and C.label3 or C.label,
                    K.fit(t.label, K.T.caption, tw - 8));
            end
            if (t.badge and t.badge > 0) then K.badge(dl, tx + tw - 12, ty + 12, t.badge); end
            if (not t.disabled and K.hit(z, 'tap', tx, ty, tw, th) and K.inside(z.tap, x, y, w, h)) then tapped = t; end
        end
    end
    K.unclip(dl);
    K.scrollbar(dl, x + w - 4, y, h, off, total);
    return tapped, total;
end

--[[ (round 11) The hub's sections of app tiles, as iOS's Settings colours them: a header over each group, each tile
     a coloured rounded square with a white glyph and its name under it, cols across (4 or 5), cells ch tall.
     sections: { { header, tiles = { { key, label, glyph, col, badge, disabled } } } }. Returns the tapped tile. --]]
function K.tile_sections_h(sections, cols, ch)
    local total = 4;
    for _, sec in ipairs(sections) do total = total + 30 + math.ceil(#sec.tiles / cols) * ch + 10; end
    return total;
end
function K.tile_sections(dl, z, s, x, y, w, h, sections, cols, ch)
    local total = K.tile_sections_h(sections, cols, ch);
    local off = K.scroll_apply(s, z, 'y', total - h);
    K.clip(dl, x, y, w, h);
    local tapped;
    local cy = y - off + 4;
    local m = K.compact and 10 or 12;
    local cw = (w - 2 * m) / cols;
    local isz = K.compact and 44 or 48;
    for _, sec in ipairs(sections) do
        K.text(dl, x + m + 4, cy + 8, 13, C.label2, sec.header or '', 'semibold');
        cy = cy + 30;
        local rows = math.ceil(#sec.tiles / cols);
        local gh = rows * ch;
        if (cy + gh > y and cy < y + h) then K.rect(dl, x + m, cy, w - 2 * m, gh, C.grouped, 16); end
        for i, t in ipairs(sec.tiles) do
            local c, r = (i - 1) % cols, math.floor((i - 1) / cols);
            local tx, ty = x + m + c * cw, cy + r * ch;
            if (ty + ch > y and ty < y + h) then
                local pressed = K.hit(z, 'press', tx, ty, cw, ch) and K.inside(z.press, x, y, w, h);
                local ix, iy = tx + (cw - isz) * 0.5, ty + 9;
                local col = t.disabled and C.fill or (t.col or C.tint);
                local q = pressed and 2 or 0;
                K.rect(dl, ix + q, iy + q, isz - 2 * q, isz - 2 * q, col, isz * 0.26);
                K.glyph(dl, t.glyph or 'dot', ix + isz * 0.5, iy + isz * 0.5, isz * 0.56, C.on_color, 2);
                if (pressed) then K.rect(dl, ix + q, iy + q, isz - 2 * q, isz - 2 * q, K.alpha(C.shade, 60), isz * 0.26); end
                K.text_c(dl, tx + 2, iy + isz + 6, cw - 4, 12, t.disabled and C.label3 or C.label, K.fit(t.label, 12, cw - 6, 'semibold'), 'semibold');
                if (t.badge and t.badge > 0) then K.badge(dl, ix + isz - 2, iy + 2, t.badge); end
                if (not t.disabled and K.hit(z, 'tap', tx, ty, cw, ch) and K.inside(z.tap, x, y, w, h)) then tapped = t; end
            end
        end
        cy = cy + gh + 10;
    end
    K.unclip(dl);
    K.scroll_edges(dl, x, y, w, h, off, total);
    K.scrollbar(dl, x + w - 4, y, h, off, total);
    if (K.measure) then K.measure = math.max(K.measure, y + total); end   -- (polish: the page frame learns its content's height)
    return tapped, total;
end

-- A sheet over the page: the page dimmed, a card from the top inset with a grabber. Returns the content
-- rect (x, y, w, h) under the grabber.
function K.sheet(dl, x, y, w, h, inset)
    inset = inset or 8;
    K.rect(dl, x, y, w, h, C.dim, 0);
    local sy = y + inset;
    K.rect_f(dl, x, sy, w, h - inset, C.grouped, 14, 48);
    K.rect(dl, x + w * 0.5 - 18, sy + 5, 36, 5, C.label3, 2.5);
    return x, sy + 14, w, h - inset - 14;
end

-- A sheet's grabber: the short rounded bar centred at (cx, y)
function K.grabber(dl, cx, y, col)
    K.rect(dl, cx - 18, y, 36, 5, col or C.label3, 2.5);
end

-- A notification banner card (toast): rounded, elevated, with an icon disc at the left.
-- Returns the text area x and width.
function K.banner(dl, x, y, w, h, glyph, glyph_bg)
    K.rect(dl, x, y, w, h, K.alpha(C.shade, 90), 16);           -- a soft edge under it
    K.rect(dl, x + 1, y + 1, w - 2, h - 2, C.elevated, 15);
    local r = math.min(17, h * 0.3);
    local cx, cy = x + 12 + r, y + h * 0.5;
    K.circle(dl, cx, cy, r, glyph_bg or C.tint);
    K.glyph(dl, glyph or 'bell', cx, cy, r * 1.3, C.on_color);
    return cx + r + 10, w - (cx + r + 10 - x);
end

-- An alert-style card (centred, rounded 14): title, message; buttons drawn by the caller in the returned row
function K.alert(dl, x, y, w, h, title, msg)
    K.rect(dl, x, y, w, h, C.elevated, 14);
    K.text_c(dl, x, y + 12, w, K.T.headline, C.label, K.fit(title, K.T.headline, w - 24, 'semibold'), 'semibold');
    if (msg) then K.text_c(dl, x, y + 14 + K.T.headline + 4, w, K.T.footnote, C.label2, K.fit(msg, K.T.footnote, w - 24)); end
end

-- an "empty" placeholder centred in a rect
function K.empty(dl, x, y, w, h, glyph, title, sub)
    local cy = y + h * 0.5 - 22;
    if (glyph) then K.glyph(dl, glyph, x + w * 0.5, cy - 6, 30, C.label3); end
    K.text_c(dl, x, cy + 14, w, K.T.headline, C.label2, K.fit(title, K.T.headline, w - 24, 'semibold'), 'semibold');   -- (1211d polish: never past the page's edges)
    if (sub) then K.text_c(dl, x, cy + 16 + K.T.headline + 2, w, K.T.footnote, C.label3, K.fit(sub, K.T.footnote, w - 24)); end
end

return K;
