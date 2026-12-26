--[[
  xi_fx -- the element effects of the phone bands (addons/libs/xi_fx.lua): fire, water, wind,
  thunder, ice, earth, light, dark and the gold TP shimmer, drawn with the ImGui draw list from a
  fixed pseudo-random field (they animate with time and cost nothing to load).

    F.fx(dl, kind, x, y, w, h, t, amount)   kind: 'fire' 'water' 'wind' 'thunder' 'ice' 'earth'
                                            'light' 'dark' 'tp'; clipped to the rectangle
    F.FX_OF[skillchain]                     the effect of a skillchain property (its first element)
    F.SC_COLOR[skillchain]                  its colour { r, g, b }
--]]

require('common');
local imgui = require('imgui');
local skin  = require('xi_skin');
local rgba  = skin.rgba;

local F = {};
F.SC_COLOR = {
    Light = { 248, 238, 190 }, Radiance = { 248, 238, 190 }, Darkness = { 150, 110, 200 }, Umbra = { 150, 110, 200 },
    Gravitation = { 170, 130, 90 }, Fragmentation = { 140, 200, 250 }, Distortion = { 110, 160, 250 }, Fusion = { 240, 120, 80 },
    Compression = { 150, 110, 200 }, Liquefaction = { 240, 96, 64 }, Induration = { 130, 210, 250 }, Reverberation = { 96, 150, 250 },
    Transfixion = { 240, 238, 210 }, Scission = { 214, 176, 100 }, Detonation = { 110, 214, 136 }, Impaction = { 196, 140, 250 },
};
F.FX_OF = {
    Liquefaction = 'fire', Fusion = 'fire', Reverberation = 'water', Distortion = 'water',
    Detonation = 'wind', Fragmentation = 'wind', Impaction = 'thunder', Induration = 'ice',
    Scission = 'earth', Gravitation = 'earth', Transfixion = 'light', Light = 'light', Radiance = 'light',
    Compression = 'dark', Darkness = 'dark', Umbra = 'dark',
};

local function rnd(i, k) local v = math.sin(i * 12.9898 + k * 78.233) * 43758.5453; return v - math.floor(v); end
local FX = {};
FX.fire = function (dl, x, y, w, h, t, n)
    for i = 1, n do
        local life = (t * (0.7 + rnd(i, 3) * 0.6) + rnd(i, 2)) % 1;
        local px, py = x + rnd(i, 1) * w + math.sin(t * 6 + i) * 2, y + h - life * (h + 4);
        local sz = (1 - life) * h * 0.5 + 2;
        local a = math.floor((1 - life) * 230);
        dl:AddTriangleFilled({ px - sz * 0.45, py + sz * 0.5 }, { px, py - sz }, { px + sz * 0.45, py + sz * 0.5 }, rgba(255, 110 + math.floor(life * 80), 30, a));
    end
end
FX.water = function (dl, x, y, w, h, t, n)
    for i = 1, n do
        local life = (t * (0.35 + rnd(i, 3) * 0.4) + rnd(i, 2)) % 1;
        local r = 1.5 + rnd(i, 4) * math.max(2, h * 0.22);
        local px, py = x + rnd(i, 1) * w + math.sin(t * 3 + i * 1.7) * 3, y + h + r - life * (h + r * 2);
        dl:AddCircle({ px, py }, r, rgba(170, 220, 255, math.floor(math.min(1, (1 - life) * 1.6) * 220)), 12, 1.2);
    end
end
FX.wind = function (dl, x, y, w, h, t, n)
    for i = 1, n do
        local life = (t * (0.5 + rnd(i, 3) * 0.5) + rnd(i, 2)) % 1;
        local px, py = x - 20 + life * (w + 40), y + rnd(i, 1) * h + math.sin(t * 4 + i) * h * 0.15;
        local len = 8 + rnd(i, 4) * 16;
        dl:AddLine({ px, py }, { px + len, py - len * 0.18 }, rgba(190, 255, 210, math.floor(math.sin(life * math.pi) * 200)), 1.5);
    end
end
FX.thunder = function (dl, x, y, w, h, t, n)
    local f = math.floor(t * 7);
    for b = 1, math.max(1, math.floor(n / 5)) do
        if (rnd(f, b) > 0.35) then
            local px, py = x + rnd(f, b + 10) * w, y;
            for k = 1, 4 do
                local nx, ny = px + (rnd(f * 3 + k, b) - 0.5) * h * 0.9, y + h * k / 4;
                dl:AddLine({ px, py }, { nx, ny }, rgba(210, 180, 255, 230), 2);
                px, py = nx, ny;
            end
        end
    end
end
FX.ice = function (dl, x, y, w, h, t, n)
    for i = 1, n do
        local a = math.sin(t * (2 + rnd(i, 3) * 3) + i);
        local px, py = x + rnd(i, 1) * w, y + rnd(i, 2) * h;
        local r = 1.5 + rnd(i, 4) * math.max(2, h * 0.2);
        local col = rgba(200, 240, 255, math.floor(a * a * 230));
        dl:AddTriangleFilled({ px - r * 0.6, py }, { px, py - r }, { px + r * 0.6, py }, col);
        dl:AddTriangleFilled({ px - r * 0.6, py }, { px, py + r }, { px + r * 0.6, py }, col);
    end
end
FX.earth = function (dl, x, y, w, h, t, n)
    for i = 1, n do
        local life = (t * (0.3 + rnd(i, 3) * 0.4) + rnd(i, 2)) % 1;
        local px, py = x + rnd(i, 1) * w - life * 10, y - 2 + life * (h + 4);
        local r = 1 + rnd(i, 4) * math.max(1.5, h * 0.12);
        dl:AddRectFilled({ px - r, py - r }, { px + r, py + r }, rgba(214, 170, 100, math.floor(math.sin(life * math.pi) * 220)), 1);
    end
end
FX.light = function (dl, x, y, w, h, t, n)
    for i = 1, n do
        local a = math.sin(t * (3 + rnd(i, 3) * 3) + i);
        local px, py = x + rnd(i, 1) * w, y + rnd(i, 2) * h;
        local r = 1.5 + rnd(i, 4) * math.max(2, h * 0.18);
        local col = rgba(255, 255, 230, math.floor(a * a * 240));
        dl:AddLine({ px - r, py }, { px + r, py }, col, 1);
        dl:AddLine({ px, py - r }, { px, py + r }, col, 1);
    end
end
FX.dark = function (dl, x, y, w, h, t, n)
    local cx, cy = x + w / 2, y + h / 2;
    for i = 1, n do
        local life = (t * (0.3 + rnd(i, 3) * 0.3) + rnd(i, 2)) % 1;
        local ang = rnd(i, 1) * 6.283 + life * 2.5;
        local px, py = cx + math.cos(ang) * (1 - life) * w * 0.55, cy + math.sin(ang) * (1 - life) * h * 0.7;
        dl:AddCircleFilled({ px, py }, 1 + rnd(i, 4) * math.max(1.5, h * 0.12), rgba(170, 110, 240, math.floor(math.sin(life * math.pi) * 220)));
    end
end
FX.tp = function (dl, x, y, w, h, t, n)
    for i = 1, n do
        local life = (t * (0.6 + rnd(i, 3) * 0.6) + rnd(i, 2)) % 1;
        dl:AddCircleFilled({ x + rnd(i, 1) * w, y + h - life * (h + 6) }, 1.2 + (1 - life) * 1.3, rgba(255, 214, 120, math.floor((1 - life) * 230)));
    end
end
function F.fx(dl, kind, x, y, w, h, t, amount)
    local f = FX[kind];
    if (f == nil or w <= 2 or h <= 2) then return; end
    local n = math.floor(math.max(3, w / 14) * (amount or 1));
    imgui.PushClipRect({ x, y }, { x + w, y + h }, true);
    pcall(f, dl, x, y, w, h, t, n);
    imgui.PopClipRect();
end


return F;
