--[[
  xi_land -- the bands in landscape (addons/libs/xi_land.lua), Onzozo's mockup L5: the band is a small
  panel at the foot's middle of the game (touch.c's layout_landscape), with a 22 pt bar (the page
  dots, TP and its bonus; the host's Utility pill at its right end) and under it the page as a grid
  as many across as fit (8 on a phone). Every band's tile function asks for its next cell, so its tiles reflow into four columns in
  the order they are drawn: always the same places, a closer glowing where it is.

    L.on() -> bool                      the band is landscape's panel (xi.panel.landscape)
    L.bar(dl, x, y, w, pages, page, tp, bonus) -> y below the bar
    L.begin(x, y, w, h, key)  L.finish()  around one page's drawing (key: the page): the grid's area,
                                        4 by 4, or 4 by 5 when the page has more than 16 tiles
    L.cell() -> x, y, w, h | false | nil   the next cell (false: past the 16th, not drawn; nil: no grid)
    L.place(x, y, w, h) -> x, y, w, h | nil  the same for a tile drawn by someone else (lockstyle's)
    L.nodules(dw, dh, phone) -> x, y, w, h, k   the burst nodules' window in the game picture (its
                                        DisplaySize): the picture's foot, or in landscape above the bar
--]]

require('common');
local imgui = require('imgui');
local skin = require('xi_skin');
local okt, XT = pcall(require, 'xi_tp');

local L = {};
L.BAR = 22;
L.GAP = 3;

---------------------------------------------------------------------------
-- Layout B, "thumb discs and fans" (Onzozo 2026-12-02): the host (touch.c's layout_landscape, when
-- xi.panel.fan() is true) makes the panel the whole width of the screen's foot, see-through, 232
-- design points high (the design: 678 by 466, as before), with one disc under each thumb (drag: the
-- stick; a tap on its rim: the D-pad / a face button). A page is ten round tiles, five fanned around
-- each disc; a page with more tiles is cut into pages of ten that a swipe goes through. The same
-- numbers are in touch.c (FAN_*): change both.
--   L.fan()                  -> bool: the host is in the fan layout
--   L.geometry(pw, ph)       -> { k, slots = { {cx, cy, r} x10 }, strip = { x, y, w, h } } in panel units
--   L.subs(key)              -> how many pages of ten the page (key) is
--   L.begin(x, y, w, h, key, sub)  the page's tiles of that ten only (L.cell is false for the rest)
--   L.round()                -> bool: the cell just given is a fan's (K.tile draws it round)
--   L.mark_closer()          a tile L.cell refused would close the chain: its ten's dot glows
--   L.strip(dl, pw, ph, dots, cur, tp, bonus, chain)   the status strip at the foot's middle; chain (optional):
--                            { win = xi_wsready.window(...), col, name }: its name, seconds and a draining line
---------------------------------------------------------------------------
L.PER = 10;
L.FAN_DISC_X, L.FAN_DISC_UP = 93, 82;      -- a disc's centre: from its side edge, up from the foot
L.FAN_R, L.FAN_TILE = 124, 24;             -- the fan's radius about the disc's centre (Onzozo: further out of the discs); a tile's radius
L.FAN_ANGLES = { 84, 114, 144, 174, 204 }; -- the right fan, degrees anticlockwise from east; the left is its mirror
L.FAN_H = 232;                             -- the panel's height (the top tiles inside it)
L.STRIP = { 240, 24, 198, 20, 84 };        -- the strip: x, up from the foot, w, h; its right 84 the host's Type and Utility pills

local fan_cache, fan_at = false, -1;
function L.fan()
    local now = os.clock();
    if (now ~= fan_at) then
        fan_at = now;
        fan_cache = L.on() and xi.panel.fan ~= nil and xi.panel.fan() == true;
    end
    return fan_cache;
end

local GEO = nil;
function L.geometry(pw, ph)
    if (GEO ~= nil and GEO.pw == pw and GEO.ph == ph) then return GEO; end
    local k = pw / 678;
    local g = { pw = pw, ph = ph, k = k, slots = {} };
    local cy = ph - L.FAN_DISC_UP * k;
    for side = 1, 2 do   -- the right fan first (the free thumb's), top to bottom; then the left
        local cx = side == 1 and (pw - L.FAN_DISC_X * k) or (L.FAN_DISC_X * k);
        for _, a in ipairs(L.FAN_ANGLES) do
            local rad = math.rad(a);
            local dx = math.cos(rad) * L.FAN_R * k;
            if (side == 2) then dx = -dx; end
            g.slots[#g.slots + 1] = { math.floor(cx + dx + 0.5), math.floor(cy - math.sin(rad) * L.FAN_R * k + 0.5), math.floor(L.FAN_TILE * k) };
        end
    end
    g.strip = { math.floor(L.STRIP[1] * k), math.floor(ph - L.STRIP[2] * k), math.floor(L.STRIP[3] * k), math.floor(L.STRIP[4] * k), math.floor(L.STRIP[5] * k) };
    GEO = g;
    return g;
end

local CLOSER = {};   -- [key][sub] = when a tile of that ten last wanted to close the chain
function L.subs(key)
    return math.max(1, math.ceil((L.seen(key) or L.PER) / L.PER));
end
function L.closer_recent(key, sub)
    local t = CLOSER[key] and CLOSER[key][sub];
    return t ~= nil and os.clock() - t < 0.5;
end

-- the strip: a dot for every page of ten (the one shown long and gold; one holding a closer pulsing
-- green), then TP with its bonus. Its right end is the host's Type and Utility pills.
function L.strip(dl, pw, ph, dots, cur, tp, bonus, chain)
    local g = L.geometry(pw, ph);
    local x, y, w, h = g.strip[1], g.strip[2], g.strip[3], g.strip[4];
    local fs = imgui.GetFontSize();
    dl:AddRectFilled({ x, y }, { x + w, y + h }, skin.rgba(10, 14, 40, 80), h / 2);   -- see-through (Onzozo: no dark bar)
    dl:AddRect({ x, y }, { x + w, y + h }, skin.rgba(176, 190, 232, 70), h / 2, 0, 1);
    local mid = y + h / 2;
    local dx = x + 10;
    for i, d in ipairs(dots) do
        local on = i == cur;
        local col = on and skin.rgba(255, 207, 107, 255) or skin.rgba(120, 136, 190, 255);
        if (d.closer and not on) then col = skin.rgba(120, 240, 170, math.floor(170 + 85 * math.sin(os.clock() * 6))); end
        dl:AddRectFilled({ dx, mid - 2 }, { dx + (on and 10 or 4), mid + 2 }, col, 2);
        dx = dx + (on and 13 or 7);
    end
    local text = okt and XT and XT.text(tp or 0, bonus or 0) or ('TP ' .. tostring(tp or 0));
    local room = x + w - g.strip[5] - dx - 8;
    local cw = 0;
    if (chain ~= nil and chain.win ~= nil) then   -- the open chain: its name and seconds, and a line draining along the strip's foot
        local ctext = (chain.win.open and '%s %.0fs' or '%s in %.0fs'):format((chain.name or ''):sub(1, 5), math.ceil(chain.win.left));
        cw = skin.text_w(ctext) + 8;
        local c = chain.win.open and chain.col or { 255, 196, 90 };
        skin.text(dl, x + w - g.strip[5] - cw, math.floor(mid - fs / 2), c, ctext);
        local f = math.max(0, math.min(1, chain.win.frac));
        local lx, lw = x + h / 2, w - h;
        dl:AddRectFilled({ lx, y + h - 3 }, { lx + lw, y + h - 1 }, skin.rgba(0, 0, 0, 150), 1);
        dl:AddRectFilled({ lx, y + h - 3 }, { lx + math.floor(lw * f), y + h - 1 }, skin.rgba(c[1], c[2], c[3], 255), 1);
    end
    if (cw > 0 and skin.text_w(text) > room - cw) then text = ('TP %d'):format(tp or 0); end   -- tight with the chain's seconds: TP alone, not cut
    skin.text(dl, dx + 6, math.floor(mid - fs / 2), (tp or 0) >= 1000 and skin.C.gold or skin.C.white, skin.fit and skin.fit(text, room - cw) or text);
end

local cache, cache_at = false, -1;
function L.on()
    local now = os.clock();
    if (now ~= cache_at) then
        cache_at = now;
        cache = xi ~= nil and xi.panel ~= nil and xi.panel.landscape ~= nil and xi.panel.landscape() == true;
    end
    return cache;
end

local G = nil;
local SEEN = {};
function L.seen(key) return SEEN[key or 0]; end   -- how many tiles each page drew last time: more than 16 takes a fifth row (never dropped)
function L.begin(x, y, w, h, key, sub)
    if (not L.on()) then G = nil; return; end
    if (L.fan()) then   -- the panel, whole (its DisplaySize, whatever area the band passed)
        local ds = imgui.GetIO().DisplaySize;
        local pw, ph = (ds and (ds.x or ds[1])) or w, (ds and (ds.y or ds[2])) or h;
        G = { fan = L.geometry(pw, ph), n = 0, key = key or 0, sub = sub or 1, round = false };
        return;
    end
    local g = L.GAP;
    local cols = math.max(4, math.min(11, math.floor((w + g) / (30 + g))));   -- as many as fit at 30 pt (the wide panel: 9)
    local rows = math.max(2, math.ceil((SEEN[key or 0] or 16) / cols));   -- bar and two rows; a third only when needed
    G = { x = x, y = y, cols = cols, cw = math.floor((w - (cols - 1) * g) / cols), ch = math.floor((h - (rows - 1) * g) / rows),
          n = 0, rows = rows, key = key or 0 };
end
-- The Matte black pad (xi_matte): a tab's groups of square tiles side by side, two rows upright, one in the strip. What does
-- not fit goes on to the right (K.matte_pages slides it). Names stand over the groups upright, before them in the strip.
--   ns: tiles in each group; lw: each name's width (nil: no name); returns the layout L.matte_group draws from
function L.matte_layout(w, h, ns, lw, strip, k)
    local R = strip and 1 or 2;
    local G1, named, C, extra = 14 * k, false, 0, 0;
    local col = {};
    for i, n in ipairs(ns) do
        if (lw[i] ~= nil) then named = true; end
        col[i] = math.max(1, math.ceil(n / R));
        if (#ns == 1 and n <= 12 and R == 2) then col[i] = 6; end   -- (one group: rows of six, the second as full as it gets)
        C = C + col[i];
        if (i > 1) then extra = extra + G1; end
        if (strip and lw[i] ~= nil) then extra = extra + lw[i] + 8; end
    end
    local top = (named and not strip) and 13 * k or 0;
    local s = math.floor(math.min(strip and 66 or 74, (h - top - (strip and 1 or 2) - (R - 1) * 6) / R));
    local fit = (w - extra - 5 * (C - 1)) / C;
    if (fit < s and fit >= 48) then s = math.floor(fit); end
    local gap = math.min(8, h - top - 2 * s);
    local lay = { s = s, R = R, top = top, py = s + gap, w = w, col = col, at = {}, strip = strip };
    lay.over = C * s + 5 * (C - 1) + extra > w + 0.5;
    local widest = strip and s + 10 or w;
    lay.px = lay.over and s + 7 or math.min(widest, (w - extra - s) / math.max(1, math.max(C, strip and 1 or 6) - 1));
    if (#ns > 1 and not lay.over) then   -- (groups keep together: the room goes between them)
        lay.px = math.min(lay.px, s + 16);
    end
    local x = 0;
    for i = 1, #ns do
        if (i > 1) then x = x + G1 - (lay.px - s); end
        if (strip and lw[i] ~= nil) then lay.at[i] = { x = x + lw[i] + 8, name = x }; else lay.at[i] = { x = x, name = x }; end
        x = lay.at[i].x + col[i] * lay.px;
    end
    lay.total = x - (lay.px - s);
    lay.max = lay.over and math.max(0, lay.total - w) or 0;
    return lay;
end
-- group i of a layout, its left end at x (slid by what the page is slid), its top at y; view: what is on the glass
function L.matte_group(lay, i, x, y, key, v0, v1)
    G = { matte = true, lay = lay, x = x + lay.at[i].x, y = y + lay.top, s = lay.s, px = lay.px, py = lay.py, n = 0, key = 'matte' .. key,
          cols = lay.col[i], down = lay.over and lay.R > 1, R = lay.R, v0 = v0, v1 = v1, count = SEEN['matte' .. key] or 0 };
end
function L.matte() return G ~= nil and G.matte == true; end
function L.matte_gap() if (G == nil or not G.matte) then return 0, 0, 60; end return G.px - G.s, G.R > 1 and G.py - G.s or 0, G.px; end
function L.matte_edges() if (G == nil or not G.matte or G.lay.over) then return nil; end return G.v0 - 4, G.v1 + 4; end   -- (names stay inside these)
function L.matte_seen(key) return SEEN['matte' .. key]; end
function L.finish()
    if (G ~= nil) then SEEN[G.key] = G.n; end
    G = nil;
end
function L.active() return G ~= nil; end
function L.round() return G ~= nil and G.round == true; end
function L.mark_closer()
    if (G == nil or (G.fan == nil and not G.matte)) then return; end
    CLOSER[G.key] = CLOSER[G.key] or {};
    CLOSER[G.key][G.matte and 1 or math.ceil(G.n / L.PER)] = os.clock();
end
function L.cell()
    if (G == nil) then return nil; end
    G.n = G.n + 1;
    if (G.matte) then
        local i = G.n - 1;
        local c, r = i % G.cols, math.floor(i / G.cols);
        if (G.down) then c, r = math.floor(i / 2), i % 2; end   -- (it slides: the first ones stay at the left)
        if (r >= G.R) then return false; end   -- (only until the next frame, which has the room)
        local x = math.floor(G.x + c * G.px + 0.5);
        if (x + G.s <= G.v0 - 4 or x >= G.v1 + 4) then return false; end
        return x, math.floor(G.y + r * G.py), G.s, G.s;
    end
    if (G.fan ~= nil) then
        local i = G.n - (G.sub - 1) * L.PER;
        G.round = i >= 1 and i <= L.PER;
        if (not G.round) then return false; end
        local s = G.fan.slots[i];
        return s[1] - s[3], s[2] - s[3], s[3] * 2, s[3] * 2;
    end
    if (G.n > G.rows * G.cols) then return false; end   -- (only until the next frame, which has the room)
    local i = G.n - 1;
    return G.x + (i % G.cols) * (G.cw + L.GAP), G.y + math.floor(i / G.cols) * (G.ch + L.GAP), G.cw, G.ch;
end

-- a tile that is not a band's own (lockstyle's): where it goes now; nil past the 16th
-- a tile's name fitted to its cell (landscape's are narrow): the font a little smaller, then cut to fit
L.FONT = 0.52;
function L.fit(label, w)
    if (type(label) ~= 'string') then return label; end
    return skin.fit ~= nil and skin.fit(label, w - 4) or label;
end

function L.place(x, y, w, h)
    local a, b, c, d = L.cell();
    if (a == false) then return nil; end
    if (a == nil) then return x, y, w, h; end
    return a, b, c, d;
end

-- the bar: the page dots, then TP with its bonus; its right end left to the host's Utility pill. No dark
-- band behind it (Onzozo): the dots and TP float over the game. With the fans (a band drawing its own
-- landscape page: geoband, archmage, bardband, meleeband) it is the slim strip at the foot instead.
function L.bar(dl, x, y, w, pages, page, tp, bonus, chain)
    if (L.fan()) then
        local ds = imgui.GetIO().DisplaySize;
        local pw, ph = (ds and (ds.x or ds[1])) or w, (ds and (ds.y or ds[2])) or 232;
        local dots = {};
        for i = 1, (pages or 1) do dots[i] = {}; end
        imgui.PushClipRect({ 0, 0 }, { pw, ph }, false);
        L.strip(dl, pw, ph, dots, page or 1, tp, bonus, chain);
        imgui.PopClipRect();
        return y;
    end
    local fs = imgui.GetFontSize();
    local C = skin.C;
    local h = L.BAR;
    local mid = y + math.floor((h - 2 - fs) / 2);
    local dx = x + 4;
    for i = 1, (pages or 1) do
        local on = i == page;
        dl:AddRectFilled({ dx, mid + fs / 2 - 2 }, { dx + (on and 10 or 4), mid + fs / 2 + 2 },
            on and skin.rgba(255, 207, 107, 255) or skin.rgba(86, 102, 156, 255), 2);
        dx = dx + (on and 13 or 7);
    end
    local text = okt and XT and XT.text(tp or 0, bonus or 0) or ('TP ' .. tostring(tp or 0));
    local tcol = (tp or 0) >= 1000 and C.gold or C.white;
    skin.text(dl, dx + 6, mid, tcol, text);
    if (chain ~= nil and chain.win ~= nil) then   -- the open chain: its name and seconds after TP, a line draining along the bar's foot
        local c = chain.col or { 140, 230, 170 };
        local ctext = (chain.win.open and '%s %.1fs' or '%s in %.1fs'):format(chain.name or '', chain.win.left);
        skin.text(dl, dx + 6 + skin.text_w(text) + 12, mid, c, ctext);
        local f = math.max(0, math.min(1, chain.win.frac));
        dl:AddRectFilled({ x + 4, y + h - 3 }, { x + w - 4, y + h - 1 }, skin.rgba(0, 0, 0, 150), 1);
        dl:AddRectFilled({ x + 4, y + h - 3 }, { x + 4 + math.floor((w - 8) * f), y + h - 1 }, skin.rgba(c[1], c[2], c[3], 255), 1);
    end
    return y + h;
end

-- the burst nodules' window in the game picture (dw, dh: its DisplaySize): x, y, w, h and the scale k
-- (r = 25 k). Portrait: across the picture's foot (the band's top edge). Landscape: five half-rounds
-- about 30 points across rising out of the band bar's top, over its width.
function L.nodules(dw, dh, phone)
    if (phone and L.fan()) then   -- out of the strip's top, over its width
        local kx, ky = dw / 678, dh / 466;
        local k = 15 * math.min(kx, ky) / 25;
        local x0, x1, base = L.STRIP[1] * kx, (L.STRIP[1] + L.STRIP[3]) * kx, (466 - L.STRIP[2]) * ky;
        local h = math.floor(28 * k);
        return math.floor(x0), math.floor(base) - h, math.floor(x1 - x0), h, k;
    end
    if (phone and L.on()) then
        local kx, ky = dw / 678, dh / 466;
        local k = 15 * math.min(kx, ky) / 25;
        local x0, x1, base = 250 * kx, 576 * kx, 336 * ky;
        local h = math.floor(28 * k);
        return math.floor(x0), math.floor(base) - h, math.floor(x1 - x0), h, k;
    end
    local k = phone and math.max(1, dw / 466) or 1;
    local w = phone and dw or math.min(dw, 466);
    local h = math.floor(28 * k);
    return math.floor((dw - w) / 2), dh - h, w, h, k;
end

return L;
