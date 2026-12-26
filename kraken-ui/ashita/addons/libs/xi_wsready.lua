--[[
  xi_wsready -- weapon skill readiness and window countdowns, drawn the same way in every band
  (addons/libs/xi_wsready.lua). DRAFT for the mockup (ws-ready/DESIGN.md).

    R.window(c, now)                     -> nil or { open = bool, left = s, frac = 0-1 }
                                            open false: the chain is not closable yet (left: s until it is)
                                            open true:  left: s until it closes, frac: the share left
    R.tile_tp(dl, x, y, w, h, tp, bonus) a WS tile filling from its foot with TP (0-1000); at 1000
                                         a bright rim; 1000 / 2000 / 3000 as three pips (with the bonus)
    R.tile_window(dl, x, y, w, h, win, col)   a closer tile's countdown: a bar along its foot
    R.round_tp(dl, cx, cy, r, tp, bonus)      the same for a round (landscape fan) tile: the ring
                                              fills up both sides from 6 o'clock
    R.round_window(dl, cx, cy, r, win, col)   a draining arc just outside the ring
    R.bar(dl, x, y, w, win, col)         a full-width countdown line (the header, the fan strip)
    R.col(win, col) -> colour            the window's colour: amber before it opens, red in its last 2 s
    R.tile_status(dl, x, y, w, h, v)     the WS queue's step on a tile (xi_wsq view: Sent..., Engaging..., ✓, why)
    R.round_status(dl, cx, cy, r, v)     the same on a round tile
    R.ws_opts(o, tp, bonus, win, name)   a WS tile's options: o.tp / o.tp_bonus / o.win / o.wsv
    R.under(dl, x, y, w, h, o)           a band's own tile, before its label: the TP fill (o.tp)
    R.over(dl, x, y, w, h, o, col)       ... after it: the closer's bar (o.win) and the queue's step (o.wsv)
    R.chain_info(c, now, col) -> nil or { win, col, name }   for xi_land's bar / strip
    R.note(c, now, col) -> text, colour  the header's "Fragmentation 5.0s" / "Fragmentation in 1.4s"
    R.fire(name, send)                   a WS tap: xi_wsq when loaded, else /ws as typed
--]]

local imgui = require('imgui');
local skin = require('xi_skin');
local rgba = skin.rgba;

local R = {};

R.FILL  = { 255, 176, 64 };    -- TP rising
R.READY = { 255, 222, 120 };   -- 1000 or more
R.OPENS = { 255, 196, 90 };    -- the chain not closable yet
R.LAST  = { 255, 110, 90 };    -- its last 2 seconds
R.LAST_S = 2;

local okW, WQ = pcall(require, 'xi_wsq');
if (not okW or type(WQ) ~= 'table') then WQ = nil; end
R.wsq = WQ;

function R.col(win, col)
    if (win == nil) then return col; end
    if (not win.open) then return R.OPENS; end
    if (win.left <= R.LAST_S) then return R.LAST; end
    return col;
end

function R.window(c, now)
    if (c == nil or c.till == nil or now >= c.till) then return nil; end
    local at = c.at or c.hit or now;
    if (now < at) then return { open = false, left = at - now, frac = 1 - (at - now) / math.max(0.1, at - (c.hit or (at - 3))) }; end
    return { open = true, left = c.till - now, frac = (c.till - now) / math.max(0.1, c.till - at) };
end

-- an arc (imgui angles: 0 at 3 o'clock, clockwise); drawn as short lines when the path API is missing
function R.arc(dl, cx, cy, r, a0, a1, col, th)
    if (math.abs(a1 - a0) < 0.01) then return; end
    local ok = pcall(function ()
        dl:PathClear(); dl:PathArcTo({ cx, cy }, r, a0, a1, 32); dl:PathStroke(col, false, th);
    end);
    if (ok) then return; end
    local n = math.max(4, math.floor(math.abs(a1 - a0) / 0.15));
    local px, py = cx + math.cos(a0) * r, cy + math.sin(a0) * r;
    for i = 1, n do
        local a = a0 + (a1 - a0) * i / n;
        local qx, qy = cx + math.cos(a) * r, cy + math.sin(a) * r;
        dl:AddLine({ px, py }, { qx, qy }, col, th);
        px, py = qx, qy;
    end
end

local function tiers(tp, bonus) local t = (tp or 0) + ((tp or 0) >= 1000 and (bonus or 0) or 0); return t >= 1000, t >= 2000, t >= 3000; end

function R.tile_tp(dl, x, y, w, h, tp, bonus)
    tp = tp or 0;
    local f = math.max(0, math.min(1, tp / 1000));
    if (tp < 1000) then
        local top = math.floor(y + h - 1 - (h - 2) * f);
        dl:AddRectFilled({ x + 1, top }, { x + w - 1, y + h - 1 }, rgba(R.FILL[1], R.FILL[2], R.FILL[3], 70), 4);
        if (f > 0.02) then dl:AddLine({ x + 3, top }, { x + w - 3, top }, rgba(R.FILL[1], R.FILL[2], R.FILL[3], 230), 2); end
        return;
    end
    dl:AddRect({ x, y }, { x + w, y + h }, rgba(R.READY[1], R.READY[2], R.READY[3], 255), 6, 0, 2);
    local t1, t2, t3 = tiers(tp, bonus);
    local px = x + 5;
    for _, on in ipairs({ t1, t2, t3 }) do
        if (on) then dl:AddCircleFilled({ px + 3, y + 5 }, 2.6, rgba(R.READY[1], R.READY[2], R.READY[3], 255));
        else dl:AddCircle({ px + 3, y + 5 }, 2.6, rgba(R.READY[1], R.READY[2], R.READY[3], 120), 10, 1); end
        px = px + 8;
    end
end

function R.tile_window(dl, x, y, w, h, win, col)
    if (win == nil) then return; end
    local c = R.col(win, col);
    local bw = w - 8;
    dl:AddRectFilled({ x + 4, y + h - 4 }, { x + 4 + bw, y + h - 1 }, rgba(0, 0, 0, 190), 1);
    local f = math.max(0, math.min(1, win.frac));
    dl:AddRectFilled({ x + 4, y + h - 4 }, { x + 4 + math.floor(bw * f), y + h - 1 }, rgba(c[1], c[2], c[3], 255), 1);
end

function R.round_tp(dl, cx, cy, r, tp, bonus)
    tp = tp or 0;
    local f = math.max(0, math.min(1, tp / 1000));
    local down = math.pi / 2;
    if (tp < 1000) then
        if (f <= 0.01) then return; end
        local col = rgba(R.FILL[1], R.FILL[2], R.FILL[3], 240);
        R.arc(dl, cx, cy, r - 1, down, down + math.pi * f, col, 3);
        R.arc(dl, cx, cy, r - 1, down - math.pi * f, down, col, 3);
        return;
    end
    R.arc(dl, cx, cy, r - 1, 0, math.pi * 2, rgba(R.READY[1], R.READY[2], R.READY[3], 255), 3);
    local t1, t2, t3 = tiers(tp, bonus);
    for i, on in ipairs({ t1, t2, t3 }) do   -- three pips across the foot of the ring
        local a = down + (2 - i) * 0.32;
        local px, py = cx + math.cos(a) * (r - 7), cy + math.sin(a) * (r - 7);
        if (on) then dl:AddCircleFilled({ px, py }, 2.6, rgba(R.READY[1], R.READY[2], R.READY[3], 255), 10);
        else dl:AddCircle({ px, py }, 2.6, rgba(R.READY[1], R.READY[2], R.READY[3], 130), 10, 1); end
    end
end

function R.round_window(dl, cx, cy, r, win, col)
    if (win == nil) then return; end
    local c = R.col(win, col);
    local top = -math.pi / 2;
    local f = math.max(0, math.min(1, win.frac));
    R.arc(dl, cx, cy, r + 5, 0, math.pi * 2, rgba(0, 0, 0, 150), 4);
    R.arc(dl, cx, cy, r + 5, top, top + math.pi * 2 * f, rgba(c[1], c[2], c[3], 255), 4);
end

function R.bar(dl, x, y, w, win, col, th)
    if (win == nil) then return; end
    th = th or 3;
    local c = R.col(win, col);
    local f = math.max(0, math.min(1, win.frac));
    dl:AddRectFilled({ x, y }, { x + w, y + th }, rgba(0, 0, 0, 140), 1);
    dl:AddRectFilled({ x, y }, { x + math.floor(w * f), y + th }, rgba(c[1], c[2], c[3], 255), 1);
end

-- the WS queue's step (xi_wsq): a small dark pill across the tile's top
local STATUS = { packet = { 255, 222, 120 }, engage = { 255, 196, 90 }, sent = { 255, 222, 120 }, ok = { 120, 230, 150 }, bad = { 255, 120, 100 } };
function R.tile_status(dl, x, y, w, h, v)
    if (v == nil or v.text == nil) then return; end
    local c = STATUS[v.kind] or STATUS.sent;
    local fs = imgui.GetFontSize();
    local t = skin.fit and skin.fit(v.text, w - 6) or v.text;
    dl:AddRectFilled({ x + 1, y + 1 }, { x + w - 1, y + fs + 3 }, rgba(4, 6, 18, 215), 4);
    skin.text_center(dl, x, y + 2, w, c, t);
end
function R.round_status(dl, cx, cy, r, v)
    if (v == nil or v.text == nil) then return; end
    local c = STATUS[v.kind] or STATUS.sent;
    local fs = imgui.GetFontSize();
    local t = skin.fit and skin.fit(v.text, r * 2 + 10) or v.text;
    local tw = skin.text_w(t) + 8;
    dl:AddRectFilled({ cx - tw / 2, cy - fs / 2 - 2 }, { cx + tw / 2, cy + fs / 2 + 2 }, rgba(4, 6, 18, 225), 5);
    skin.text_center(dl, cx - tw / 2, cy - fs / 2, tw, c, t);
end

-- a WS tile's options in one place: the fill (when the weapon has it), the closer's window, the queue's step
function R.ws_opts(o, tp, bonus, win, name)
    o.tp, o.tp_bonus, o.win = tp, bonus, win;
    if (WQ ~= nil and name ~= nil) then local ok, v = pcall(WQ.view, name); if (ok) then o.wsv = v; end end
    return o;
end

function R.under(dl, x, y, w, h, o) if (o.tp ~= nil) then R.tile_tp(dl, x, y, w, h, o.tp, o.tp_bonus); end end
function R.over(dl, x, y, w, h, o, col)
    if (o.win ~= nil) then R.tile_window(dl, x, y, w, h, o.win, col or { 140, 230, 170 }); end
    if (o.wsv ~= nil) then R.tile_status(dl, x, y, w, h, o.wsv); end
end

function R.chain_info(c, now, col)
    local win = R.window(c, now);
    if (win == nil) then return nil; end
    return { win = win, col = R.col(win, col), name = c.sc or (c.props and c.props[1]) or c.name or 'Chain' };
end

function R.note(c, now, col)
    local ci = R.chain_info(c, now, col);
    if (ci == nil) then return nil, nil; end
    return (ci.win.open and '%s %.1fs' or '%s in %.1fs'):format(ci.name, ci.win.left), ci.col;
end

function R.fire(name, send)
    if (WQ ~= nil) then return WQ.fire(name, send); end
    local okU, U = pcall(require, 'xi_util');
    send(('/ws "%s" %s'):format(name, (okU and U.ws_target and U.ws_target(name)) or '<t>'));
    return true;
end

return R;
