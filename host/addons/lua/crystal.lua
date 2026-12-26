-- require('xi.crystal'): the "crystal & mythril" skin of XI on Anything's phone band (the touch
-- panel's pages, xi.panel), shared by the job bands (archmage, meleeband, trustsets ...) so every band
-- looks like the pad under it. The pictures are the app's own (assets/crystal, xi.panel.art); where a
-- build has none (a PC, an older app) every call still draws, in plain shapes.
--
--   local crystal = require('xi.crystal')
--   local st = crystal.state{ dim = not usable, ready = tp >= 1000, lit = active }
--   if crystal.button('##ws1', x, y, w, h, st, { label = 'Fire VI', icon = tex, cd = recast }) then ... end
--   crystal.dots(dl, cx, y, #pages, page)
--
-- States: 'normal', 'ready' (gold: TP ready, a burst), 'lit' (cyan: on, active), 'dim' (can't now).
-- Coordinates are the page's (ImGui screen positions), as for any draw list call.

local crystal = {}

local imgui
local function im()
    if imgui == nil then
        local ok, m = pcall(require, 'imgui')
        imgui = ok and m or false
    end
    return imgui or nil
end

-- ImGui's packed colour (0xAABBGGRR), kept a positive number
local function rgba(r, g, b, a)
    a = a or 255
    return math.floor(a) * 16777216 + math.floor(b) * 65536 + math.floor(g) * 256 + math.floor(r)
end
crystal.rgba = rgba

crystal.WHITE = rgba(255, 255, 255)
crystal.GOLD = rgba(255, 214, 120)
crystal.CYAN = rgba(150, 220, 255)
crystal.FAINT = rgba(170, 182, 214)
local INK = rgba(4, 8, 24, 235) -- the labels' outline

local TILE = { normal = 'tile_normal', ready = 'tile_ready', lit = 'tile_lit', dim = 'tile_dim' }

-- The app's picture by name: texture id, w, h; nil where there is none (looked up once per skin:
-- xi.panel.set_skin lets the old ids go, and xi.panel.skin()'s generation says when)
local cache = {}
local skin_gen = nil
function crystal.art(name)
    local panel = xi and xi.panel
    if panel and panel.skin then
        local _, gen = panel.skin()
        if gen ~= skin_gen then cache, skin_gen = {}, gen end
    end
    local c = cache[name]
    if c == nil then
        c = false
        local panel = xi and xi.panel
        if panel and panel.art then
            local id, w, h = panel.art(name)
            if id then c = { id, w, h } end
        end
        cache[name] = c
    end
    if c then return c[1], c[2], c[3] end
    return nil
end

-- The tiles' pictures are there (else plain shapes)
function crystal.available()
    return crystal.art('tile_normal') ~= nil
end

-- A tile's state from flags: dim before ready before lit
function crystal.state(o)
    if o == nil then return 'normal' end
    if o.dim then return 'dim' end
    if o.ready then return 'ready' end
    if o.lit then return 'lit' end
    return 'normal'
end

local function text_size(str)
    local g = im()
    if not g then return #str * 7, 13 end
    local a, b = g.CalcTextSize(str)
    if type(a) == 'table' then return a[1] or a.x or 0, a[2] or a.y or 0 end
    return a or 0, b or 0
end
crystal.text_size = text_size

-- Text white (or col) with a dark outline about a point wide: read at a glance over any tile
function crystal.text(dl, x, y, str, col, o)
    o = o or 1.25
    for dy = -1, 1 do
        for dx = -1, 1 do
            if dx ~= 0 or dy ~= 0 then dl:AddText({ x + dx * o, y + dy * o }, INK, str) end
        end
    end
    dl:AddText({ x, y }, col or crystal.WHITE, str)
end

-- Shortened with a dot until it fits in w
function crystal.fit(str, w)
    if text_size(str) <= w then return str end
    while #str > 2 and text_size(str .. '.') > w do str = str:sub(1, #str - 1) end
    return str .. '.'
end

-- Centred across x .. x + w at y (the text's top)
function crystal.text_center(dl, x, y, w, str, col)
    str = crystal.fit(str, w - 2)
    crystal.text(dl, x + math.floor((w - text_size(str)) / 2), y, str, col)
end

-- A picture over x, y, w, h in nine parts: its corners (k of its side) kept square, the edges and
-- middle stretched, so a tile of any shape keeps its silver corners
local function nine(dl, id, x, y, w, h, k, tint)
    local c = math.floor(math.min(w, h) * k)
    local xs = { x, x + c, x + w - c, x + w }
    local ys = { y, y + c, y + h - c, y + h }
    local us = { 0, k, 1 - k, 1 }
    tint = tint or crystal.WHITE
    for j = 1, 3 do
        for i = 1, 3 do
            if xs[i + 1] > xs[i] and ys[j + 1] > ys[j] then
                dl:AddImage(id, { xs[i], ys[j] }, { xs[i + 1], ys[j + 1] }, { us[i], us[j] }, { us[i + 1], us[j + 1] }, tint)
            end
        end
    end
end
crystal.nine = nine

local PLAIN = { -- no pictures: top, bottom, rim
    normal = { { 34, 58, 140 }, { 12, 24, 78 }, { 200, 206, 226 } },
    ready = { { 150, 110, 40 }, { 70, 44, 12 }, { 255, 210, 110 } },
    lit = { { 60, 130, 200 }, { 18, 50, 110 }, { 150, 220, 255 } },
    dim = { { 22, 26, 44 }, { 8, 10, 20 }, { 90, 94, 110 } },
}

-- Just the tile's body in a state (no label): for a band that lays out its own contents
function crystal.frame(dl, x, y, w, h, state, down)
    local id = crystal.art(TILE[state] or TILE.normal)
    if id then
        nine(dl, id, x, y, w, h, 0.24)
    else
        local p = PLAIN[state] or PLAIN.normal
        local t, b = rgba(p[1][1], p[1][2], p[1][3]), rgba(p[2][1], p[2][2], p[2][3])
        dl:AddRectFilledMultiColor({ x, y }, { x + w, y + h }, t, t, b, b)
        dl:AddRect({ x, y }, { x + w, y + h }, rgba(p[3][1], p[3][2], p[3][3]), 6, 0, 2)
    end
    if down then -- pressed: a flash of light inside the frame
        local i = math.floor(math.min(w, h) * 0.08)
        dl:AddRectFilled({ x + i, y + i }, { x + w - i, y + h - i }, rgba(190, 230, 255, 60), 6)
    end
end

-- A whole tile: the frame in its state, then (all optional)
--   o.icon   a texture (the game's status or item icon, any ImGui texture ref), o.icon_size
--   o.draw   function(dl, x, y, size): draws an icon of its own in that square instead
--   o.label  the name, white outlined; o.label2 a second, smaller-weight line (a cost, a count)
--   o.cd     seconds of recast left: darkened with the number over it
--   o.badge  a corner note (top right), o.badge_col
--   o.down   held: lit up
-- With no icon the label sits in the middle (the band's look); with one, under it.
function crystal.tile(dl, x, y, w, h, state, o)
    o = o or {}
    crystal.frame(dl, x, y, w, h, state, o.down)
    local _, fh = text_size('Ag')
    local pad = math.floor(math.min(w, h) * 0.12)
    local has_icon = o.icon ~= nil or o.draw ~= nil
    local lines = (o.label and 1 or 0) + (o.label2 and 1 or 0)
    if has_icon then
        local room = h - pad * 2 - lines * fh
        local isz = o.icon_size or math.max(8, math.min(room, w - pad * 2))
        local ix, iy = x + math.floor((w - isz) / 2), y + pad + math.floor((room - isz) / 2)
        if o.icon ~= nil then
            dl:AddImage(o.icon, { ix, iy }, { ix + isz, iy + isz }, { 0, 0 }, { 1, 1 }, state == 'dim' and rgba(150, 150, 170) or crystal.WHITE)
        else
            o.draw(dl, ix, iy, isz)
        end
        local ty = y + h - pad - lines * fh + 1
        if o.label then crystal.text_center(dl, x + 2, ty, w - 4, o.label, o.label_col); ty = ty + fh end
        if o.label2 then crystal.text_center(dl, x + 2, ty, w - 4, o.label2, o.label2_col or crystal.FAINT) end
    elseif lines > 0 then
        local ty = y + math.floor((h - lines * fh) / 2)
        if o.label then crystal.text_center(dl, x + 2, ty, w - 4, o.label, o.label_col); ty = ty + fh end
        if o.label2 then crystal.text_center(dl, x + 2, ty, w - 4, o.label2, o.label2_col or crystal.FAINT) end
    end
    if o.cd ~= nil and o.cd > 0 then
        local i = math.floor(math.min(w, h) * 0.08)
        dl:AddRectFilled({ x + i, y + i }, { x + w - i, y + h - i }, rgba(2, 4, 16, 160), 6)
        local s = o.cd >= 60 and ('%d:%02d'):format(math.floor(o.cd / 60), math.floor(o.cd % 60)) or tostring(math.ceil(o.cd))
        crystal.text_center(dl, x, y + math.floor((h - fh) / 2), w, s, crystal.WHITE)
    end
    if o.badge ~= nil then
        local bw = text_size(o.badge)
        crystal.text(dl, x + w - pad - bw, y + pad * 0.6, o.badge, o.badge_col or crystal.GOLD)
    end
end

-- A tile that is a button: true when tapped (a dim one too: the band decides), and held, whether a
-- finger is on it. swiping: pass true while the band is being swiped across, so a swipe is never a tap.
function crystal.button(id, x, y, w, h, state, o, swiping)
    local g = im()
    o = o or {}
    local tapped, held = false, false
    if g then
        g.SetCursorScreenPos({ x, y })
        tapped = g.InvisibleButton(id, { w, h })
        held = g.IsItemActive()
    end
    local dl = g and g.GetWindowDrawList()
    if dl then
        local down = o.down
        o.down = held or down
        crystal.tile(dl, x, y, w, h, state, o)
        o.down = down
    end
    return tapped and not swiping, held
end

-- The page dots: n of them centred on cx (their middle at cy), the cur'th lit
function crystal.dots(dl, cx, cy, n, cur, size)
    size = size or 9
    local gap = math.floor(size * 0.45)
    local x = cx - (n * size + (n - 1) * gap) / 2
    local on, off = crystal.art('dot'), crystal.art('dot_off')
    for i = 1, n do
        local x0, y0 = x + (i - 1) * (size + gap), cy - size / 2
        local id = i == cur and on or off
        if id then
            dl:AddImage(id, { x0, y0 }, { x0 + size, y0 + size }, { 0, 0 }, { 1, 1 }, crystal.WHITE)
        else
            dl:AddCircleFilled({ x0 + size / 2, cy }, size / 2, i == cur and rgba(120, 190, 255) or rgba(40, 56, 100))
        end
    end
end

return crystal
