--[[
  archmage / skin.lua -- textures and hand-drawn widgets, "astral" theme.

  A Windurstian archmage's grimoire: midnight-indigo vellum in a frame of
  moon-silver with cut corners and ember-star studs, gauges as glass tubes with
  silver caps, buttons as silver plaques that take an ember or element colour
  when lit, headers marked with a small silver crystal. Everything is painted
  through the ImGui draw list, and every widget has a plain-shape fallback, so a
  missing PNG costs the artwork and never the button. Same widget set and call
  signatures as duelist's and animator's skins.
--]]

require('common');
local imgui = require('imgui');
local ffi   = require('ffi');

local skin = { tex = {}, status_tex = {}, ok = true };

---------------------------------------------------------------------------
-- Colour helpers. ImGui packs colours as 0xAABBGGRR; built with plain
-- arithmetic so the value stays a positive number on its way into C++.
---------------------------------------------------------------------------
local function rgba(r, g, b, a)
    a = a or 255;
    return math.floor(a) * 16777216 + math.floor(b) * 65536 + math.floor(g) * 256 + math.floor(r);
end
skin.rgba = rgba;

local function with_alpha(c, a)
    return rgba(c[1], c[2], c[3], a);
end
skin.with_alpha = with_alpha;

skin.C = {
    white = { 240, 240, 255 }, dim = { 176, 172, 214 }, faint = { 116, 110, 160 },
    gold  = { 255, 200, 120 }, amber = { 255, 170, 80 }, red = { 255, 112, 104 },
    green = { 140, 230, 170 }, cyan = { 150, 210, 255 }, black = { 0, 0, 0 },
    silver = { 214, 210, 244 }, violet = { 186, 150, 255 },
    hp_a  = { 244, 112, 104 }, hp_b = { 150, 34, 44 },
    mp_a  = { 120, 176, 250 }, mp_b = { 36, 70, 160 },
    tp_a  = { 240, 200, 104 }, tp_b = { 150, 100, 26 },
    tpws_a = { 150, 240, 170 }, tpws_b = { 30, 130, 84 },
};

-- Element order everywhere in this addon: Fire Ice Wind Earth Thunder Water Light Dark
skin.ELEMENT_COLOR = {
    { 240, 96, 64 }, { 130, 210, 250 }, { 110, 214, 136 }, { 214, 176, 100 },
    { 196, 140, 250 }, { 96, 150, 250 }, { 248, 238, 190 }, { 170, 130, 214 },
};

local GILT_HI, GILT, GILT_LO, INK = { 244, 242, 255 }, { 170, 164, 220 }, { 70, 64, 124 }, { 8, 8, 24 };
skin.GILT, skin.INK = GILT, INK;

-- ImGui multi-return calls come back as two numbers in current Ashita builds;
-- tolerate a table in case a build hands one back instead.
local function v2(a, b)
    if (type(a) == 'table') then return a[1] or a.x or 0, a[2] or a.y or 0; end
    return a or 0, b or 0;
end
skin.v2 = v2;

---------------------------------------------------------------------------
-- Textures
---------------------------------------------------------------------------
local d3d, d3d8dev;
do
    local ok, lib = pcall(require, 'd3d8');
    if (ok and lib ~= nil) then
        d3d = lib;
        local ok2, dev = pcall(lib.get_device);
        if (ok2) then d3d8dev = dev; end
    end
    if (d3d8dev == nil) then skin.ok = false; end
end

local function to_ref(texture)
    return tonumber(ffi.cast('uint32_t', texture));
end

-- Asset PNG by name (assets\<name>.png). Returns an ImGui texture ref or nil.
function skin.asset(name)
    local t = skin.tex[name];
    if (t ~= nil) then return t and t.ref or nil; end
    skin.tex[name] = false;
    if (d3d8dev == nil) then return nil; end
    local ok, res = pcall(function ()
        local path = ('%s\\addons\\%s\\assets\\%s.png'):format(AshitaCore:GetInstallPath(), addon.name, name);
        if (not ashita.fs.exists(path)) then return nil; end
        local ptr = ffi.new('IDirect3DTexture8*[1]');
        if (ffi.C.D3DXCreateTextureFromFileA(d3d8dev, path, ptr) ~= ffi.C.S_OK) then return nil; end
        local texture = d3d.gc_safe_release(ffi.cast('IDirect3DTexture8*', ptr[0]));
        return { texture = texture, ref = to_ref(texture) };
    end);
    if (ok and res ~= nil) then
        skin.tex[name] = res;
        return res.ref;
    end
    return nil;
end

-- A PNG under addons\\libs by its path there, without the extension ('xi_icons/ja/00058'): the
-- shared icons (xi_icons). Returns an ImGui texture ref or nil (remembered either way).
skin.file_tex = {};
function skin.file(rel)
    local t = skin.file_tex[rel];
    if (t ~= nil) then return t and t.ref or nil; end
    skin.file_tex[rel] = false;
    if (d3d8dev == nil) then return nil; end
    local ok, res = pcall(function ()
        local path = ('%s\\addons\\libs\\%s.png'):format(AshitaCore:GetInstallPath(), (rel:gsub('/', '\\')));
        if (not ashita.fs.exists(path)) then return nil; end
        local ptr = ffi.new('IDirect3DTexture8*[1]');
        if (ffi.C.D3DXCreateTextureFromFileA(d3d8dev, path, ptr) ~= ffi.C.S_OK) then return nil; end
        local texture = d3d.gc_safe_release(ffi.cast('IDirect3DTexture8*', ptr[0]));
        return { texture = texture, ref = to_ref(texture) };
    end);
    if (ok and res ~= nil) then
        skin.file_tex[rel] = res;
        return res.ref;
    end
    return nil;
end

-- The game's own icon for an item id (its inventory picture).
skin.item_tex = {};
function skin.item_icon(id)
    if (id == nil or id <= 0) then return nil; end
    local t = skin.item_tex[id];
    if (t ~= nil) then return t and t.ref or nil; end
    skin.item_tex[id] = false;
    if (d3d8dev == nil) then return nil; end
    local ok, res = pcall(function ()
        local it = AshitaCore:GetResourceManager():GetItemById(id);
        if (it == nil or it.Bitmap == nil or it.ImageSize == nil or it.ImageSize == 0) then return nil; end
        local ptr = ffi.new('IDirect3DTexture8*[1]');
        if (ffi.C.D3DXCreateTextureFromFileInMemoryEx(d3d8dev, it.Bitmap, it.ImageSize, 0xFFFFFFFF, 0xFFFFFFFF, 1, 0,
                ffi.C.D3DFMT_A8R8G8B8, ffi.C.D3DPOOL_MANAGED, ffi.C.D3DX_DEFAULT, ffi.C.D3DX_DEFAULT, 0xFF000000, nil, nil, ptr) ~= ffi.C.S_OK) then
            return nil;
        end
        local texture = d3d.gc_safe_release(ffi.cast('IDirect3DTexture8*', ptr[0]));
        return { texture = texture, ref = to_ref(texture) };
    end);
    if (ok and res ~= nil) then
        skin.item_tex[id] = res;
        return res.ref;
    end
    return nil;
end

-- The game's own status icon for a buff / debuff id (the ones in the status bar).
function skin.status_icon(id)
    if (id == nil or id < 0) then return nil; end
    local t = skin.status_tex[id];
    if (t ~= nil) then return t and t.ref or nil; end
    skin.status_tex[id] = false;
    if (d3d8dev == nil) then return nil; end
    local ok, res = pcall(function ()
        local icon = AshitaCore:GetResourceManager():GetStatusIconByIndex(id);
        if (icon == nil or icon.Bitmap == nil or icon.ImageSize == nil or icon.ImageSize == 0) then return nil; end
        local ptr = ffi.new('IDirect3DTexture8*[1]');
        if (ffi.C.D3DXCreateTextureFromFileInMemoryEx(d3d8dev, icon.Bitmap, icon.ImageSize, 0xFFFFFFFF, 0xFFFFFFFF, 1, 0,
                ffi.C.D3DFMT_A8R8G8B8, ffi.C.D3DPOOL_MANAGED, ffi.C.D3DX_DEFAULT, ffi.C.D3DX_DEFAULT, 0xFF000000, nil, nil, ptr) ~= ffi.C.S_OK) then
            return nil;
        end
        local texture = d3d.gc_safe_release(ffi.cast('IDirect3DTexture8*', ptr[0]));
        return { texture = texture, ref = to_ref(texture) };
    end);
    if (ok and res ~= nil) then
        skin.status_tex[id] = res;
        return res.ref;
    end
    return nil;
end

function skin.release()
    skin.tex = {};
    skin.status_tex = {};
    skin.item_tex = {};
    skin.file_tex = {};
end

---------------------------------------------------------------------------
-- Primitives
---------------------------------------------------------------------------
local WHITE = rgba(255, 255, 255, 255);

function skin.text(dl, x, y, color, str, alpha)
    alpha = alpha or 255;
    dl:AddText({ x + 1, y + 1 }, rgba(0, 0, 0, math.floor(alpha * 0.85)), str);
    dl:AddText({ x, y }, with_alpha(color, alpha), str);
end

function skin.text_w(str)
    local w = imgui.CalcTextSize(str);
    w = v2(w);
    return w;
end

function skin.text_center(dl, x, y, w, color, str, alpha)
    skin.text(dl, x + math.floor((w - skin.text_w(str)) / 2), y, color, str, alpha);
end

function skin.text_right(dl, x_right, y, color, str, alpha)
    skin.text(dl, x_right - skin.text_w(str), y, color, str, alpha);
end

-- Shortens a label until it fits in w pixels.
function skin.fit(str, w)
    if (skin.text_w(str) <= w) then return str; end
    while (#str > 3 and skin.text_w(str .. '.') > w) do str = str:sub(1, #str - 1); end
    return str .. '.';
end

function skin.gradient(dl, x, y, w, h, top, bottom, alpha)
    local a, b = with_alpha(top, alpha or 255), with_alpha(bottom, alpha or 255);
    dl:AddRectFilledMultiColor({ x, y }, { x + w, y + h }, a, a, b, b);
end

function skin.image(dl, ref, x, y, w, h, tint)
    dl:AddImage(ref, { x, y }, { x + w, y + h }, { 0, 0 }, { 1, 1 }, tint or WHITE);
end

local function lozenge(dl, cx, cy, r, col)
    dl:AddTriangleFilled({ cx - r, cy }, { cx, cy - r }, { cx + r, cy }, col);
    dl:AddTriangleFilled({ cx - r, cy }, { cx + r, cy }, { cx, cy + r }, col);
end
skin.lozenge = lozenge;

-- 9-slice window frame. tint is an optional {r,g,b}; pulse 0..1 lights the rails
-- (Manafont), and glow is the {r,g,b} they light up in.
function skin.frame(dl, x, y, w, h, tint, pulse, glow)
    local ref = skin.asset('frame');
    local col = tint and rgba(tint[1], tint[2], tint[3], 255) or WHITE;
    if (ref ~= nil and w >= 68 and h >= 68) then
        local s, u = 32, 32 / 128;
        local xs = { x, x + s, x + w - s, x + w };
        local ys = { y, y + s, y + h - s, y + h };
        local us = { 0, u, 1 - u, 1 };
        for i = 1, 3 do
            for j = 1, 3 do
                dl:AddImage(ref, { xs[i], ys[j] }, { xs[i + 1], ys[j + 1] }, { us[i], us[j] }, { us[i + 1], us[j + 1] }, col);
            end
        end
    else
        skin.gradient(dl, x, y, w, h, { 40, 34, 96 }, { 10, 10, 32 }, 244);
        dl:AddRect({ x, y }, { x + w, y + h }, with_alpha(GILT, 255), 4, 0, 2);
    end
    if (pulse ~= nil and pulse > 0) then
        glow = glow or { 255, 190, 110 };
        local a = math.floor(255 * pulse);
        dl:AddRectFilled({ x + 18, y + 1 }, { x + w - 18, y + 4 }, with_alpha(glow, a), 0);
        dl:AddRectFilled({ x + 18, y + h - 4 }, { x + w - 18, y + h - 1 }, with_alpha(glow, a), 0);
        local g0, g1 = with_alpha(glow, math.floor(60 * pulse)), with_alpha(glow, 0);
        dl:AddRectFilledMultiColor({ x + 6, y + 6 }, { x + w - 6, y + 34 }, g0, g0, g1, g1);
    end
end

-- Inset socket for an icon.
function skin.socket(dl, x, y, size)
    local ref = skin.asset('slot');
    if (ref ~= nil) then
        skin.image(dl, ref, x, y, size, size);
    else
        dl:AddRectFilled({ x, y }, { x + size, y + size }, rgba(8, 8, 26, 255), 4);
        dl:AddRect({ x, y }, { x + size, y + size }, with_alpha(GILT, 200), 4, 0, 1);
    end
end

-- Gauge: a glass tube with gilt caps. frac 0..1; left/right are optional
-- strings drawn inside the tube; marks are fractions that get a tick.
function skin.bar(dl, x, y, w, h, frac, top, bottom, left, right, marks)
    frac = math.max(0, math.min(1, frac or 0));
    local r = math.floor(h / 2);
    local cap = 4;
    local ix, iw = x + cap, w - cap * 2;
    dl:AddRectFilled({ x, y }, { x + w, y + h }, with_alpha(INK, 255), r);
    dl:AddRectFilled({ x + 1, y + 1 }, { x + w - 1, y + h - 1 }, rgba(6, 6, 20, 255), r);
    local fw = math.floor(iw * frac);
    if (fw > 1) then
        dl:AddRectFilledMultiColor({ ix, y + 2 }, { ix + fw, y + h - 2 },
            with_alpha(top, 255), with_alpha(top, 255), with_alpha(bottom, 255), with_alpha(bottom, 255));
        dl:AddRectFilled({ ix, y + 3 }, { ix + fw, y + 3 + math.max(1, math.floor(h / 4)) }, rgba(255, 255, 255, 62), 0);   -- glass shine
        if (frac < 1) then
            dl:AddRectFilled({ ix + fw - 1, y + 2 }, { ix + fw, y + h - 2 }, rgba(255, 250, 230, 220), 0);                   -- meniscus
        end
    end
    if (marks ~= nil) then
        for _, m in ipairs(marks) do
            local mx = ix + math.floor(iw * m);
            dl:AddRectFilled({ mx, y + 2 }, { mx + 1, y + h - 2 }, with_alpha(GILT, 150), 0);
        end
    end
    dl:AddRectFilledMultiColor({ x + 1, y + 2 }, { x + cap, y + h - 2 },
        with_alpha(GILT_HI, 255), with_alpha(GILT, 255), with_alpha(GILT_LO, 255), with_alpha(GILT, 255));
    dl:AddRectFilledMultiColor({ x + w - cap, y + 2 }, { x + w - 1, y + h - 2 },
        with_alpha(GILT_HI, 255), with_alpha(GILT, 255), with_alpha(GILT_LO, 255), with_alpha(GILT, 255));
    dl:AddRect({ x, y }, { x + w, y + h }, with_alpha(GILT, 210), r, 0, 1);
    local fs = imgui.GetFontSize();
    local ty = y + math.floor((h - fs) / 2);
    if (left ~= nil) then skin.text(dl, x + cap + 5, ty, skin.C.white, left); end
    if (right ~= nil) then skin.text_right(dl, x + w - cap - 5, ty, skin.C.white, right); end
end

-- Thin unlabelled gauge (timer strips).
function skin.strip(dl, x, y, w, h, frac, top, bottom)
    frac = math.max(0, math.min(1, frac or 0));
    dl:AddRectFilled({ x, y }, { x + w, y + h }, rgba(6, 6, 20, 235), 1);
    local fw = math.floor(w * frac);
    if (fw > 0) then skin.gradient(dl, x, y, fw, h, top, bottom); end
end

local function fmt_cd(sec)
    if (sec >= 3600) then return ('%dh'):format(math.floor(sec / 3600)); end
    if (sec >= 60) then return ('%d:%02d'):format(math.floor(sec / 60), sec % 60); end
    return tostring(sec);
end
skin.fmt_cd = fmt_cd;

--[[
  Icon button. Returns true on click.
    o.cd       seconds of recast left (shades the icon, prints the time)
    o.dim      draw greyed (not up / not usable right now); still clickable
    o.lit      gilt ring (this is on, or this is the thing to press)
    o.alert    0..1 pulsing red ring
    o.badge    short string under the icon's bottom edge, inside the square
    o.tip      tooltip text
    o.fallback short text shown if the texture is missing
    o.socket   draw the gilt socket behind the icon (game status icons)
--]]
function skin.icon_button(dl, id, ref, x, y, size, o)
    o = o or {};
    imgui.SetCursorScreenPos({ x, y });
    local clicked = imgui.InvisibleButton(id, { size, size });
    local hovered = imgui.IsItemHovered();
    local down    = imgui.IsItemActive();
    local dy = down and 1 or 0;
    local fs = imgui.GetFontSize();

    if (o.socket) then skin.socket(dl, x, y + dy, size); end
    if (ref ~= nil) then
        local pad = o.socket and math.max(2, math.floor(size * 0.12)) or 0;
        skin.image(dl, ref, x + pad, y + pad + dy, size - pad * 2, size - pad * 2);
    else
        if (not o.socket) then
            skin.gradient(dl, x, y + dy, size, size, { 70, 56, 150 }, { 20, 16, 56 });
            dl:AddRect({ x, y + dy }, { x + size, y + size + dy }, with_alpha(GILT, 255), 4, 0, 1);
        end
        if (o.fallback) then skin.text_center(dl, x, y + dy + math.floor((size - fs) / 2), size, skin.C.white, o.fallback); end
    end

    if (o.dim) then
        dl:AddRectFilled({ x + 1, y + 1 + dy }, { x + size - 1, y + size - 1 + dy }, rgba(6, 6, 22, 165), 5);
    end
    if (o.cd ~= nil and o.cd > 0) then
        dl:AddRectFilled({ x + 1, y + 1 + dy }, { x + size - 1, y + size - 1 + dy }, rgba(4, 4, 16, 180), 5);
        skin.text_center(dl, x, y + dy + math.floor((size - fs) / 2), size, skin.C.white, fmt_cd(o.cd));
    end
    if (o.lit) then
        dl:AddRect({ x, y + dy }, { x + size, y + size + dy }, rgba(255, 226, 130, 255), 6, 0, 2);
    end
    if (o.alert ~= nil and o.alert > 0) then
        dl:AddRect({ x - 1, y - 1 + dy }, { x + size + 1, y + size + 1 + dy }, rgba(255, 90, 70, math.floor(255 * o.alert)), 7, 0, 2);
    end
    if (o.badge ~= nil and not (o.cd ~= nil and o.cd > 0)) then
        skin.text_right(dl, x + size - 2, y + size - fs + 1 + dy, o.badge_color or skin.C.white, o.badge);
    end
    if (hovered) then
        dl:AddRect({ x, y + dy }, { x + size, y + size + dy }, rgba(255, 255, 255, 210), 6, 0, 1);
        if (o.tip ~= nil) then imgui.SetTooltip(o.tip); end
    end
    return clicked;
end

--[[
  Chip: a plaque-shaped mode button. Returns true on click.
    o.active   lit state
    o.tone     'gold' (default) | 'red' | 'green' | 'blue'
    o.tip      tooltip
    o.dim      greyed label
--]]
local TONES = {
    gold  = { top = { 255, 206, 128 }, bot = { 206, 104, 40 }, text = { 44, 14, 6 },     rim = { 255, 236, 200 } },
    violet = { top = { 170, 130, 255 }, bot = { 76, 46, 170 }, text = { 248, 244, 255 }, rim = GILT },
    red   = { top = { 232, 84, 70 },   bot = { 140, 26, 36 },  text = { 255, 240, 226 }, rim = GILT },
    green = { top = { 70, 176, 128 },  bot = { 24, 100, 76 },  text = { 240, 255, 240 }, rim = GILT },
    blue  = { top = { 96, 150, 236 },  bot = { 34, 66, 150 },  text = { 240, 246, 255 }, rim = GILT },
};

function skin.chip(dl, id, label, x, y, w, h, o)
    o = o or {};
    imgui.SetCursorScreenPos({ x, y });
    local clicked = imgui.InvisibleButton(id, { w, h });
    local hovered = imgui.IsItemHovered();
    local down    = imgui.IsItemActive();
    local dy = down and 1 or 0;
    local tone = TONES[o.tone or 'gold'] or TONES.gold;
    local fs = imgui.GetFontSize();
    local y0, y1 = y + dy, y + h + dy;
    local r = math.min(5, math.floor(h / 2));

    if (o.active) then
        dl:AddRectFilled({ x, y0 }, { x + w, y1 }, with_alpha(INK, 255), r);
        dl:AddRectFilledMultiColor({ x + 2, y0 + 2 }, { x + w - 2, y1 - 2 },
            with_alpha(tone.top, 255), with_alpha(tone.top, 255), with_alpha(tone.bot, 255), with_alpha(tone.bot, 255));
        dl:AddRectFilled({ x + 3, y0 + 2 }, { x + w - 3, y0 + 3 }, rgba(255, 255, 255, 110), 0);
        dl:AddRect({ x, y0 }, { x + w, y1 }, with_alpha(tone.rim, 255), r, 0, 1);
        local tx = x + math.floor((w - skin.text_w(label)) / 2);
        dl:AddText({ tx, y0 + math.floor((h - fs) / 2) }, with_alpha(tone.text, 255), label);
    else
        dl:AddRectFilled({ x, y0 }, { x + w, y1 }, rgba(8, 8, 28, hovered and 210 or 140), r);
        dl:AddRect({ x, y0 }, { x + w, y1 }, with_alpha(GILT, hovered and 255 or 120), r, 0, 1);
        skin.text_center(dl, x, y0 + math.floor((h - fs) / 2), w, o.dim and skin.C.faint or (hovered and skin.C.white or skin.C.dim), label);
    end
    if (hovered and o.tip ~= nil) then imgui.SetTooltip(o.tip); end
    return clicked;
end

-- Section header: gilt lozenge, caps, and a rule running to the right edge.
-- Returns clicked (for collapse toggles) and the height used.
function skin.header(dl, id, title, x, y, w, open, color)
    local fs = imgui.GetFontSize();
    local h = fs + 5;
    imgui.SetCursorScreenPos({ x, y });
    local clicked = imgui.InvisibleButton(id, { w, h });
    local hovered = imgui.IsItemHovered();
    color = color or skin.C.gold;
    local cy = y + 2 + math.floor(fs / 2);
    lozenge(dl, x + 5, cy, 5, with_alpha(INK, 255));
    lozenge(dl, x + 5, cy, 4, with_alpha(color, 255));
    skin.text(dl, x + 15, y + 2, color, title, hovered and 255 or 232);
    local tx = x + 15 + skin.text_w(title) + 8;
    local rx = x + w;
    if (open ~= nil) then
        skin.text_right(dl, x + w, y + 2, hovered and skin.C.white or skin.C.faint, open and '-' or '+');
        rx = x + w - 16;
    end
    if (tx + 12 < rx) then
        dl:AddRectFilledMultiColor({ tx, cy }, { rx - 6, cy + 1 },
            with_alpha(color, 190), with_alpha(color, 30), with_alpha(color, 30), with_alpha(color, 190));
        lozenge(dl, rx - 3, cy, 2, with_alpha(color, 150));
    end
    return clicked, h;
end

return skin;
