--[[ xi_ui_theme.lua (r17f): the three Full UI themes as one token table (docs/fullui-theme-spec.md).

Every drawn surface reads its colours from here, never a literal:
  - K.C (xi_ui_ios) is the palette the code already reads (C.label, C.tint, C.red ...). T.apply(name) rewrites K.C IN
    PLACE, so every module that holds `local C = K.C` follows a theme change live, with no reload.
  - T.tok is the rest of the spec (glass, glass-strong, stroke, inner lines, selection, fills, scrim, text shadow), each
    an ImGui u32 or a small table of them; T.size and T.radius the shared metrics.
  - (r17f2, Onzozo: "every UI element has like a stretch pill across the top ... let's not do it that way") FLAT: no
    sheen, no inner top highlight, no brighter top rim, no vertical gradients. A surface is a solid or translucent
    fill, an optional hairline stroke and a soft shadow. tools/fullui_preview/flat_check.lua fails on any highlight
    band. primary / pill are { rest, pressed-from } pairs read as a solid fill (their [2], the deeper stop).
  - Dark glass keeps K.C exactly as it was before themes (off-mode and the equality tests stay equal).

  T.apply('dark' | 'ffxi' | 'light' | 'auto', ios_dark)   -- 'auto': ios_dark (true / false / nil = dark)
  T.name                                                   -- the theme in effect ('dark', 'ffxi', 'light')
  T.col(key)                                               -- K.C[key] or T.tok[key]
  T.is_light()                                             -- light text-on-dark rules flip

Native (UIKit) pieces get T.native(): { style = 'dark'|'light', tint = {r,g,b,a} or nil } for the host. --]]
local K = require('xi_ui_ios');
local T = {};

local function rgba(r, g, b, a) return K.rgba(r, g, b, math.floor((a or 1) * 255 + 0.5)); end
local function hex(h, a)
    local r, g, b = tonumber(h:sub(2, 3), 16), tonumber(h:sub(4, 5), 16), tonumber(h:sub(6, 7), 16);
    return rgba(r, g, b, a);
end
T.rgba, T.hex = rgba, hex;

-- the palette as it was (round 10 .. r17e): Dark glass's K.C, kept byte for byte
local BASE = {};
for k, v in pairs(K.C) do BASE[k] = v; end
T.BASE = BASE;

-- per theme: overrides of K.C keys (nil: the base) and the spec's extra tokens
local THEMES = {
    dark = {
        C = {},
        tok = {
            glass = rgba(22, 22, 26, .60), glass_strong = rgba(22, 22, 26, .68),   -- (r17f contrast check: spec .38 / .52 read 2.6 / 3.8:1 over a bright sky)
            stroke = rgba(255, 255, 255, .22), stroke_w = 0.5,
            shadow = { rgba(0, 0, 0, .35), rgba(0, 0, 0, .25) },
            text = rgba(255, 255, 255, .96), text2 = rgba(235, 235, 245, .62), text3 = rgba(235, 235, 245, .38),
            sep = rgba(255, 255, 255, .12), accent = hex('#0a84ff'), on_accent = rgba(255, 255, 255),
            fill = rgba(120, 120, 128, .24),
            sel = rgba(255, 255, 255, .16), sel_ring = hex('#0a84ff'), sel_ring_w = 2,
            text_shadow = rgba(0, 0, 0, .35),
            primary = { rgba(255, 105, 95, .95), rgba(230, 40, 32, .92) },
            pill = { rgba(60, 150, 255, .95), rgba(10, 110, 245, .95) },
            scrim = rgba(0, 0, 0, .28),
            blur = { 22, 1.9, .92 },
        },
    },
    ffxi = {
        glass_min = 178,   -- (r17f contrast check: K.surface's thinnest glass, 150-160, read 3.6:1 over a bright sky; 178 reads 4.5)
        C = {
            surface = rgba(24, 42, 120), grouped = rgba(28, 48, 128), elevated = rgba(40, 64, 150), fill = rgba(52, 78, 166),
            fill2 = rgba(64, 92, 182), track = rgba(120, 150, 230, .22), seg_on = rgba(80, 110, 200),
            sep = rgba(170, 195, 255, .22), label = hex('#f4f6ff'), label2 = rgba(200, 214, 255, .78), label3 = rgba(180, 196, 240, .5),
            tint = hex('#f3cf6a'), tint_dim = hex('#f3cf6a', .2),
            green = hex('#62e08a'), red = hex('#ff6a5c'), orange = hex('#ffb04a'), yellow = hex('#f3cf6a'),
            teal = hex('#8fe0ff'), purple = hex('#c99bff'), pink = hex('#ff8fd0'), blue = hex('#7fb0ff'),
            dim = rgba(0, 6, 40, .32), bubble = rgba(40, 64, 150),
            -- (r17f, the shared helpers' keys: xi_ui_ios K.C) the blue glass, its rims, the double frame, navy on gold
            shade = rgba(0, 4, 30), hi = rgba(255, 255, 255), press_hi = rgba(255, 255, 255),
            rim = rgba(196, 214, 255, .62),
            ring = rgba(170, 195, 255, .22), on_color = rgba(255, 255, 255), on_tint = hex('#0e1a33'), accent_fill = hex('#f3cf6a'), on_green = rgba(0, 0, 0),
            grab = rgba(200, 214, 255), disc = rgba(24, 42, 120), pop2 = rgba(40, 64, 150), fill_b = rgba(52, 78, 166),
            chip_under = rgba(28, 48, 128), red_soft = rgba(255, 150, 140), flash = rgba(255, 130, 100),
            backing = rgba(10, 20, 70), trail = rgba(255, 255, 255),
            frame_dark = rgba(8, 14, 50, .6), frame_light = rgba(170, 195, 255, .35),
            tp2 = hex('#8fe0ff'), tp3 = hex('#ff8fd0'),   -- (r17f2) the TP ring's second / third laps: light cyan, pink (chosen over the theme lavender to stand apart from the blue glass; not contrast-measured)
        },
        tok = {
            glass = rgba(30, 52, 140, .70), glass_strong = rgba(24, 42, 120, .78),   -- (r17f contrast check: spec .62 read 3.6:1 over a bright sky)
            stroke = rgba(196, 214, 255, .62), stroke_w = 1,
            inner_dark = rgba(8, 14, 50, .6), inner_light = rgba(170, 195, 255, .35),
            shadow = { rgba(0, 4, 30, .45), rgba(0, 0, 20, .35) },
            text = hex('#f4f6ff'), text2 = rgba(200, 214, 255, .78), text3 = rgba(180, 196, 240, .5),
            sep = rgba(170, 195, 255, .22), accent = hex('#f3cf6a'), on_accent = hex('#0e1a33'),
            fill = rgba(120, 150, 230, .22),
            sel = rgba(243, 207, 106, .30), sel_to = rgba(243, 207, 106, .06), sel_ring = hex('#f3cf6a'), sel_ring_w = 1.5, sel_glow = true,
            text_shadow = rgba(0, 0, 30, .85), text_glow = rgba(0, 10, 60, .45),
            primary = { rgba(255, 120, 100, .95), rgba(190, 40, 40, .95) },
            pill = { rgba(110, 160, 255, .98), rgba(40, 80, 200, .98) },
            scrim = rgba(0, 6, 40, .32),
            blur = { 18, 1.5, .85 },
        },
    },
    light = {
        C = {
            surface = rgba(246, 246, 248), grouped = rgba(242, 242, 247), elevated = rgba(255, 255, 255), fill = rgba(229, 229, 234),
            fill2 = rgba(209, 209, 214), track = rgba(120, 120, 128, .16), seg_on = rgba(255, 255, 255),
            sep = rgba(60, 60, 67, .18), label = rgba(0, 0, 0, .90), label2 = rgba(60, 60, 67, .66), label3 = rgba(60, 60, 67, .40),
            tint = hex('#007aff'), tint_dim = hex('#007aff', .2),
            green = hex('#28b14c'), red = hex('#ff3b30'), orange = hex('#ff9500'), yellow = hex('#d9a400'),
            teal = hex('#0a9fd8'), purple = hex('#9b45d9'), pink = hex('#e5338f'), blue = hex('#007aff'),
            dim = rgba(0, 0, 0, .18), bubble = rgba(255, 255, 255),
            -- (r17f, the shared helpers' keys) light glass: white rims, dark pressed overlays and tracks
            shade = rgba(0, 0, 0), hi = rgba(255, 255, 255), press_hi = rgba(0, 0, 0),
            rim = rgba(255, 255, 255, .75),
            ring = rgba(60, 60, 67, .18), on_color = rgba(255, 255, 255), on_tint = rgba(255, 255, 255), accent_fill = rgba(0, 100, 220), on_green = rgba(0, 0, 0),
            grab = rgba(60, 60, 67), disc = rgba(246, 246, 248), pop2 = rgba(255, 255, 255), fill_b = rgba(229, 229, 234),
            chip_under = rgba(242, 242, 247), red_soft = rgba(215, 40, 30), flash = rgba(255, 80, 60),
            backing = rgba(246, 246, 248), trail = rgba(60, 60, 67),
            tp2 = hex('#0a9fd8'), tp3 = hex('#9b45d9'),   -- (r17f2) the TP ring's second / third laps on light glass
        },
        tok = {
            glass = rgba(250, 250, 252, .66), glass_strong = rgba(250, 250, 252, .80),
            stroke = rgba(255, 255, 255, .75), stroke_w = 0.5,
            shadow = { rgba(0, 0, 0, .22), rgba(0, 0, 0, .14) },
            text = rgba(0, 0, 0, .90), text2 = rgba(60, 60, 67, .66), text3 = rgba(60, 60, 67, .40),
            sep = rgba(60, 60, 67, .18), accent = hex('#007aff'), on_accent = rgba(255, 255, 255),
            fill = rgba(120, 120, 128, .16),
            sel = rgba(0, 122, 255, .14), sel_ring = hex('#007aff'), sel_ring_w = 2,
            text_shadow = nil,
            primary = { rgba(255, 80, 70, .96), rgba(232, 40, 32, .95) },
            pill = { rgba(40, 140, 255, .98), rgba(0, 110, 240, .98) },
            scrim = rgba(0, 0, 0, .18),
            blur = { 24, 1.8, 1.35 },
        },
    },
};
T.THEMES = THEMES;
T.hooks = T.hooks or {};   -- (r17f) name -> fn(theme): run after each apply, for colours a module keeps in its own tables
T.NAMES = { 'dark', 'ffxi', 'light', 'auto' };
T.LABELS = { dark = 'Dark glass', ffxi = 'FFXI blue', light = 'Light glass', auto = 'Automatic' };

-- shared metrics (the spec's shape and type)
T.radius = { panel = 28, alert = 30, party = 18, talk = 28, grouped = 16, tile = 7, item = 6 };
T.size = {
    title = 26, row = 14, chip = 13, caption = 11, header = 11,
    vitals = { 236, 46 }, party_row = 44, avatar = 24, mob_chip = { 150, 40 },
    fan = { primary = 68, other = 54, x = 38 }, band_icon = 38, band_pitch = 47, band_capsule = 52,
    list_row = 38, alert_pill = 46, talk_choice = 42, buff = 30,
};

T.name = 'dark';
T.tok = THEMES.dark.tok;
T.blue = hex('#0a84ff');

function T.resolve(name, ios_dark)
    if (name == 'auto') then return (ios_dark == false) and 'light' or 'dark'; end
    if (THEMES[name] == nil) then return 'dark'; end
    return name;
end

-- the theme in effect: K.C rewritten in place (the base, then the theme's overrides)
function T.apply(name, ios_dark)
    local n = T.resolve(name, ios_dark);
    local th = THEMES[n];
    for k in pairs(K.C) do if (BASE[k] == nil and k ~= 'blue') then K.C[k] = nil; end end   -- (a theme's own keys: FFXI's frame lines)
    for k, v in pairs(BASE) do K.C[k] = v; end
    if (K.C.blue == nil) then K.C.blue = BASE.tint; end
    for k, v in pairs(th.C) do K.C[k] = v; end
    T.name, T.tok = n, th.tok;
    T.blue = K.C.blue;
    -- (r17f integrator) lane panels' K.surface_themed hook is off: lane themes' K.surface carries the theme itself
    -- (fill, rims, glass_min contrast); T.surface stays for reference
    K.surface_themed = nil;
    K.mp_col = K.C.blue;                -- (MP stays blue: FFXI blue's accent is gold)
    K.glass_min = th.glass_min;         -- (the least glass a theme draws: its contrast check, nil in Dark glass)
    for _, fn in pairs(T.hooks) do pcall(fn, n); end   -- (modules' colour tables built at load: xi_ui_float's)
    return n;
end

-- (r17f panels) K.surface in FFXI blue / Light glass: the elevation's shadow, then the theme's glass. No live blur in
-- ImGui, so glass-strong (the spec: "otherwise use glass-strong with no blur"); Reduce Transparency: the opaque surface
function T.surface(dl, x, y, w, h, r, a, level)
    if (level ~= 0) then K.shadow(dl, x, y, w, h, r, level or 1); end
    if ((a or 214) <= 0) then return; end
    local live = K.backdrop and K.backdrop(x, y, w, h, r);   -- (visuals) the host's blur under it
    -- (a: K.surface's opacity, 160 chips .. 248 sheets) a sheet's or drawer's own colour under the glass, so what it
    -- covers (the HUD under a drawer) does not read through it; the thin chips keep the glass alone
    local base = K.opaque and 1 or math.max(0, math.min(1, ((a or 214) - 200) / 55));
    if (live and not K.opaque) then base = base * (K.GLASS_LIVE_K or 1); end
    if (base > 0) then K.rect(dl, x, y, w, h, K.fade(K.C.surface, base), r); end
    T.glass(dl, x, y, w, h, r, true);
end

function T.col(key) return K.C[key] or T.tok[key]; end
function T.is_light() return T.name == 'light'; end

-- for the host's UIKit pieces: the interface style and the FFXI blue tint over the system material
-- (r17f) material: 'glass' (UIGlassEffect, iOS 26 and on; the host falls back to UIVisualEffectView with
-- UIBlurEffectStyleSystemThinMaterialDark / Light below 26); tint: FFXI blue's overlay (r, g, b 0..255, a 0..1), also
-- the UIGlassEffect's tintColor there
function T.native()
    if (T.name == 'light') then return { style = 'light', material = 'glass' }; end
    if (T.name == 'ffxi') then return { style = 'dark', material = 'glass', tint = { 30, 52, 140, 0.62 } }; end
    return { style = 'dark', material = 'glass' };
end

-- every colour a theme may draw with (the previews' "no colour outside the table" check)
-- (r17f) the theme's effective K.C (the base less what the theme overrides, then its own) and its tokens; with rgb, a set
-- of RGB only (0xBBGGRR) so an alpha-faded key (K.fade, K.alpha) still counts as the key
function T.palette(name, rgb)
    local th = THEMES[T.resolve(name)];
    local set = {};
    local function add(v)
        if (type(v) == 'number' and v > 255) then set[rgb and (v % 16777216) or v] = true;
        elseif (type(v) == 'table') then for _, x in pairs(v) do if (type(x) == 'number' and x > 255) then set[rgb and (x % 16777216) or x] = true; end end end
    end
    for k, v in pairs(BASE) do if (th.C[k] == nil) then add(v); end end
    if (th.C.blue == nil and BASE.blue == nil) then add(BASE.tint); end
    for _, v in pairs(th.C) do add(v); end
    for _, v in pairs(th.tok) do add(v); end
    return set;
end

-- a glass panel in the theme: fill, hairline (and FFXI's double frame); (r17f2) flat, no sheen across its top
function T.glass(dl, x, y, w, h, r, strong)
    local t = T.tok;
    K.rect(dl, x, y, w, h, strong and t.glass_strong or t.glass, r);
    dl:AddRect({ x, y }, { x + w, y + h }, t.stroke, r, 0, t.stroke_w or 0.5);
    if (t.inner_dark) then
        dl:AddRect({ x + 2, y + 2 }, { x + w - 2, y + h - 2 }, t.inner_dark, math.max(0, r - 2), 0, 2);
        dl:AddRect({ x + 4, y + 4 }, { x + w - 4, y + h - 4 }, t.inner_light, math.max(0, r - 4), 0, 1);
    end
end

return T;
