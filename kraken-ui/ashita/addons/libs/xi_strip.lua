--[[
  xi_strip -- (strip) the bands in Touch Controller's strip along the foot of a turned screen (Onzozo, 9 Dec: "for
  horizontal, maybe it's just a bottom 1/6 of the screen"). The host (touch.c layout_strip, host/fu_strip.h) lays the
  pad out in the strip and gives the band its middle: xi.panel.landscape() is true (the bar, the narrow tiles, as
  landscape's), xi.panel.land_strip() too. The band's tiles go in one row of tiles at least 44 points across; a page
  with more is cut into pages of a row that a swipe goes through, as the fans' pages of ten (xi_band's K.fan_step).

    S.on() -> bool                        the band is in the strip
    S.grid(w, h) -> cols, rows, cw, ch    the row in an area (host/fu_strip.h fu_strip_grid: change both)
    S.foot() -> 0 or 6                    what the app's own glass takes at the strip's foot
    S.install(XL)                         the strip's row into xi_land's table (its begin, cell, finish, subs, round,
                                          active, seen, mark_closer, closer_recent, nodules): each only while S.on(),
                                          xi_land's own otherwise (portrait, layout B, the L5 panel as before)
--]]
local S = {};
S.TAP, S.GAP, S.MAX_COLS = 44, 3, 10;

local cache, cache_at = false, -1;
function S.on()
    local now = os.clock();
    if (now ~= cache_at) then
        cache_at = now;
        cache = xi ~= nil and type(xi.panel) == 'table' and type(xi.panel.land_strip) == 'function' and xi.panel.land_strip() == true;
    end
    return cache;
end

-- the Matte black pad's glass behind the strip (xi.panel.strip_glass(), Dec 25): the app draws it, frame and all, so nothing here
-- fills the panel, and the tiles end S.FOOT above its foot, off the frame. Asked each frame: it comes on a frame or two late, and an
-- app from before it has no such function.
S.FOOT = 6;
function S.foot()
    local f = xi ~= nil and type(xi.panel) == 'table' and xi.panel.strip_glass or nil;
    if (type(f) ~= 'function') then return 0; end
    local ok, on = pcall(f);
    return (ok and on == true) and S.FOOT or 0;
end

function S.grid(w, h)
    local c = math.floor((w + S.GAP) / (S.TAP + S.GAP));
    if (c > S.MAX_COLS) then c = S.MAX_COLS; end
    if (c < 1) then c = 1; end
    local cw = math.floor((w - (c - 1) * S.GAP) / c);
    local ch = math.floor(h);
    if (ch > math.floor(cw * 1.25)) then ch = math.floor(cw * 1.25); end
    return c, 1, cw, ch;
end

function S.install(XL)
    if (type(XL) ~= 'table' or XL.__strip ~= nil) then return XL; end
    local o = { begin = XL.begin, cell = XL.cell, finish = XL.finish, active = XL.active, round = XL.round, subs = XL.subs,
                seen = XL.seen, mark_closer = XL.mark_closer, closer_recent = XL.closer_recent, nodules = XL.nodules };
    XL.__strip = o;
    local G, SEEN, CLOSER, PER = nil, {}, {}, nil;
    local function call(f, ...) if (f ~= nil) then return f(...); end end
    XL.begin = function (x, y, w, h, key, sub)
        if (not S.on()) then G = nil; return call(o.begin, x, y, w, h, key, sub); end
        h = h - S.foot();
        local cols, rows, cw, ch = S.grid(w, h);
        PER = cols * rows;
        G = { x = x, y = y + math.max(0, math.floor((h - ch) / 2)), cols = cols, cw = cw, ch = ch, per = PER, n = 0,
              key = key or 0, sub = sub or 1 };
    end
    XL.cell = function ()
        if (G == nil) then return call(o.cell); end
        G.n = G.n + 1;
        local i = G.n - (G.sub - 1) * G.per;
        if (i < 1 or i > G.per) then return false; end
        return G.x + ((i - 1) % G.cols) * (G.cw + S.GAP), G.y, G.cw, G.ch;
    end
    XL.finish = function ()
        if (G == nil) then return call(o.finish); end
        SEEN[G.key] = G.n;
        G = nil;
    end
    XL.active = function () if (G ~= nil) then return true; end return call(o.active) == true; end
    XL.round = function () if (G ~= nil) then return false; end return call(o.round) == true; end
    XL.seen = function (key) if (S.on()) then return SEEN[key or 0]; end return call(o.seen, key); end
    XL.subs = function (key)
        if (S.on()) then
            local per = PER or 1;
            return math.max(1, math.ceil((SEEN[key or 0] or per) / per));
        end
        return call(o.subs, key) or 1;
    end
    XL.mark_closer = function ()
        if (G == nil) then return call(o.mark_closer); end
        CLOSER[G.key] = CLOSER[G.key] or {};
        CLOSER[G.key][math.ceil(G.n / G.per)] = os.clock();
    end
    XL.closer_recent = function (key, sub)
        if (S.on()) then
            local t = CLOSER[key] and CLOSER[key][sub];
            return t ~= nil and os.clock() - t < 0.5;
        end
        return call(o.closer_recent, key, sub) == true;
    end
    -- the burst nodules: out of the picture's foot (the strip's top) at its middle, not the L5 panel's place
    XL.nodules = function (dw, dh, phone)
        if (phone and S.on()) then
            local kx, ky = dw / 678, dh / 466;
            local k = 15 * math.min(kx, ky) / 25;
            local x0, x1 = 250 * kx, 576 * kx;
            local h = math.floor(28 * k);
            return math.floor(x0), math.floor(dh) - h, math.floor(x1 - x0), h, k;
        end
        return call(o.nodules, dw, dh, phone);
    end
    return XL;
end

return S;
