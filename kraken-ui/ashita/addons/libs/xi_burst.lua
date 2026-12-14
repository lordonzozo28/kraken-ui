--[[
  xi_burst -- the magic burst nodules (addons/libs/xi_burst.lua): half circles that rise out of
  the band's top edge, the foot of the game picture, while a burst window is open, and sink back
  when it closes. Drawn in the game picture's own overlay (a tap there reaches it, not the game),
  scaled by k = DisplaySize.x / 466 on the phone.

    local N = require('xi_burst').new('##ninband_burst')
    N:draw(want, items, o)      every frame. want: the window is open. items (kept from the last
                                frame it was open while sinking): { { name, tier, el, cd, ring, tap }... }
        name   the spell's name, small;  tier  the tier, big and gold ('San', 'V', 'Futae')
        el     its colour: an index into skin.ELEMENT_COLOR or an { r, g, b }
        cd     seconds of recast (0: ready); on recast the nodule darkens, shows the seconds, and a
               tap is refused with o.refuse(item)
        ring   an { r, g, b } pulsing inner ring (Ninja's Futae)
        tap    function (item) called on a tap while the window is open and the spell is ready
        o      { phone = true (scale to the game picture), slots = fixed places (default: one per item),
                 refuse = function (item), pulse = 0-1,
                 on_error = function (text) }
    N.body(dl, x, y, w, h, k, items, rise, live, o)   the drawing alone (geoband's PC window, tests)

  One row; up to five fill the width at their full size (r = 25 k), more shrink to fit.

  A tap queues (xi_burstq): sent once your own weapon skill's lock has passed, confirmed by the
  server's "casting starts", tried again (3 at most) when refused, never after the window. Each
  nodule shows its step in place of its name and tier, with a ring: gold queued, blue casting,
  green landed, gold glow Magic Burst, red refused. The nodules stay up until the result is shown.
--]]

require('common');
local imgui = require('imgui');
local skin  = require('xi_skin');
local XL    = require('xi_land');
local okQ, BQ = pcall(require, 'xi_burstq');
if (not okQ) then BQ = nil; end

local C, rgba = skin.C, skin.rgba;
local B = {};
local okvfx, VFX = pcall(require, 'xi_vfx'); if (not okvfx or type(VFX) ~= 'table') then VFX = nil; end   -- (vfx) plasma nodules

local OUTLINE = 1;
local function otext(dl, x, y, col, str)
    local k = rgba(0, 0, 0, 210);
    for _, d in ipairs({ { -1, -1 }, { 0, -1 }, { 1, -1 }, { -1, 0 }, { 1, 0 }, { -1, 1 }, { 0, 1 }, { 1, 1 } }) do
        dl:AddText({ x + d[1] * OUTLINE, y + d[2] * OUTLINE }, k, str);
    end
    dl:AddText({ x, y }, skin.with_alpha(col, 255), str);
end
local function otext_center(dl, x, y, w, col, str) otext(dl, x + math.floor((w - skin.text_w(str)) / 2), y, col, str); end

local function colour(el)
    if (type(el) == 'table') then return el; end
    return skin.ELEMENT_COLOR[el or 0] or { 200, 200, 220 };
end

local VIEW_RING = { queued = { 243, 200, 75 }, sent = { 243, 200, 75 }, casting = { 79, 195, 255 }, landed = { 61, 220, 132 },
    burst = { 255, 213, 74 }, bad = { 255, 82, 82 } };
local VIEW_TEXT = { queued = { 255, 226, 140 }, sent = { 255, 226, 140 }, casting = { 150, 220, 255 }, landed = { 150, 255, 190 },
    burst = { 255, 230, 120 }, bad = { 255, 150, 150 } };

function B.body(dl, x, y, w, h, k, items, rise, live, o)
    o = o or {};
    k, rise = k or 1, rise or 1;
    if (live == nil) then live = true; end
    if (BQ ~= nil) then pcall(BQ.tick, live); end
    local function u(v) return math.floor(v * k + 0.5); end
    OUTLINE = math.max(1, math.floor(k * 0.5));
    local phone = o.phone ~= false;
    local small, big = (phone and 0.62 or 0.8) * k, (phone and 0.9 or 1.1) * k;
    local n = math.max(1, #items);
    local slots = o.slots or n;   -- geoband keeps five fixed places; Ninja spreads its choices
    local r = u(25);
    if (n > 5) then r = math.floor(math.min(25 * k, w / (2 * n) - 3 * k)); end
    local lift = math.min(u(22), math.floor(r * 0.88));
    local base = y + h + math.floor(r * (1 - rise));   -- circle centres sit on the band's top edge
    for i, it in ipairs(items) do
        local cx = math.floor(x + w * (i - 0.5) / slots);
        local cd = it.cd or 0;
        local wait = cd > 0;
        imgui.SetCursorScreenPos({ cx - r, y });
        local clicked = imgui.InvisibleButton((o.id or '##xi_mb') .. i, { r * 2, h });
        local down = imgui.IsItemActive();
        local ec = colour(it.el);
        if (wait) then ec = { math.floor(ec[1] * 0.35) + 20, math.floor(ec[2] * 0.35) + 20, math.floor(ec[3] * 0.35) + 20 }; end
        dl:AddCircleFilled({ cx, base }, r + u(2), rgba(8, 10, 28, 255), 48);
        dl:AddCircleFilled({ cx, base }, r, wait and rgba(120, 120, 140, 255) or rgba(240, 222, 170, 255), 48);
        dl:AddCircleFilled({ cx, base }, r - math.max(1, u(1.2)), rgba(ec[1], ec[2], ec[3], 255), 48);
        dl:AddCircleFilled({ cx, base }, r - u(4), rgba(math.floor(ec[1] * 0.62), math.floor(ec[2] * 0.62), math.floor(ec[3] * 0.62), 255), 48);
        if (VFX ~= nil and not wait) then pcall(VFX.nodule, dl, cx, base, r - u(3), ec, x, y, x + w, y + h); end   -- (vfx)
        if (it.ring ~= nil and not wait) then
            dl:AddCircle({ cx, base }, r - u(2), rgba(it.ring[1], it.ring[2], it.ring[3], math.floor(150 + 105 * (o.pulse or 0.5))), 48, math.max(1, u(1.5)));
        end
        if (down) then dl:AddCircleFilled({ cx, base }, r - u(2), rgba(255, 255, 255, 60), 48); end
        -- the burst window's time left (o.win = { left, span }): an arc over the nodule draining
        -- from the right, and the seconds just right of its foot
        local wl = o.win and o.win.left or nil;
        if (wl ~= nil and live) then
            local f = math.max(0, math.min(1, wl / math.max(0.1, o.win.span or 8)));
            local wc = wl <= 2 and { 255, 110, 90 } or { 255, 236, 170 };
            local th = math.max(2, u(2));
            pcall(function ()
                dl:PathClear(); dl:PathArcTo({ cx, base }, r + u(3), math.pi, math.pi * 2, 40); dl:PathStroke(rgba(0, 0, 0, 150), false, th);
                dl:PathClear(); dl:PathArcTo({ cx, base }, r + u(3), math.pi, math.pi * (1 + f), 40); dl:PathStroke(rgba(wc[1], wc[2], wc[3], 255), false, th);
            end);
        end
        -- its queue step (xi_burstq): a ring, and the step in place of the name
        local vw = nil;
        if (BQ ~= nil) then local okv, v = pcall(BQ.view, it); if (okv) then vw = v; end end
        if (vw ~= nil) then
            local rc = VIEW_RING[vw.kind] or VIEW_RING.bad;
            local pulse = (vw.kind == 'queued' or vw.kind == 'sent') and (0.55 + 0.45 * (o.pulse or 0.5)) or 1;
            if (vw.kind == 'burst') then dl:AddCircle({ cx, base }, r + u(5), rgba(rc[1], rc[2], rc[3], 120), 48, math.max(2, u(4))); end
            dl:AddCircle({ cx, base }, r + u(1), rgba(rc[1], rc[2], rc[3], math.floor(255 * pulse)), 48, math.max(2, u(3)));
        end
        imgui.SetWindowFontScale(small);
        local fs = imgui.GetFontSize();
        if (vw ~= nil) then
            local tc = VIEW_TEXT[vw.kind] or C.white;
            otext_center(dl, cx - r, base - lift, r * 2, rgba(tc[1], tc[2], tc[3], 255), skin.fit(vw.text or '', math.floor(r * 1.8)));
            imgui.SetWindowFontScale(big * 0.8);
            otext_center(dl, cx - r, base - lift + fs, r * 2, C.gold, skin.fit((it.name or '') .. ' ' .. (it.tier or ''), math.floor(r * 1.8)));
        else
            otext_center(dl, cx - r, base - lift, r * 2, wait and C.dim or C.white, skin.fit(it.name or '', math.floor(r * 1.5)));
            imgui.SetWindowFontScale(big);
            otext_center(dl, cx - r, base - lift + fs, r * 2, wait and C.dim or C.gold, wait and skin.fmt_cd(cd) or (it.tier or ''));
        end
        if (wl ~= nil and live) then
            imgui.SetWindowFontScale(small);
            local secs = ('%d'):format(math.max(0, math.ceil(wl)));
            otext(dl, cx + r + u(4), base - imgui.GetFontSize() - u(1), wl <= 2 and { 255, 140, 120 } or C.white, secs);
        end
        if (clicked and live) then
            if (wait) then if (o.refuse) then o.refuse(it); end
            elseif (it.tap) then
                if (BQ ~= nil) then BQ.tap(it, it.tap); else it.tap(it); end
            end
        end
    end
    OUTLINE = 1;
end

local N = {};
N.__index = N;

function B.new(id) return setmetatable({ id = id or '##xi_burst', v = 0, items = nil }, N); end

local WIN_FLAGS = nil;
function N:draw(want, items, o)
    o = o or {};
    if (BQ ~= nil) then pcall(BQ.tick, want); end
    -- up while a queued tap or its result is still to be shown (taps only while the window is open)
    local live = want;
    if (not want and BQ ~= nil and self.items ~= nil) then local oka, a = pcall(BQ.active); if (oka and a) then want = true; end end
    self.v = self.v + ((want and 1 or 0) - self.v) * 0.25;
    if (live) then self.items = items; end
    if (self.items == nil or self.v < 0.03) then
        if (not want) then self.items, self.v = nil, 0; end
        return;
    end
    local ok, err = pcall(function ()
        if (WIN_FLAGS == nil) then
            WIN_FLAGS = bit.bor(ImGuiWindowFlags_NoTitleBar or 0, ImGuiWindowFlags_NoResize or 0, ImGuiWindowFlags_NoMove or 0,
                ImGuiWindowFlags_NoScrollbar or 0, ImGuiWindowFlags_NoSavedSettings or 0, ImGuiWindowFlags_NoBackground or 0,
                ImGuiWindowFlags_NoFocusOnAppearing or 0, ImGuiWindowFlags_NoNav or 0);
        end
        local ds = imgui.GetIO().DisplaySize;
        local dw, dh = (ds.x or ds[1] or 640), (ds.y or ds[2] or 480);
        local phone = o.phone ~= false;
        -- only the top half of each circle is inside the window: the picture's foot, or in landscape
        -- above the band's bar (xi_land)
        local wx, wy, w, h, k = XL.nodules(dw, dh, phone);
        imgui.SetNextWindowPos({ wx, wy }, ImGuiCond_Always or 0);
        imgui.SetNextWindowSize({ w, h }, ImGuiCond_Always or 0);
        if (ImGuiStyleVar_WindowPadding ~= nil) then imgui.PushStyleVar(ImGuiStyleVar_WindowPadding, { 0, 0 }); end
        if (imgui.Begin(self.id, true, WIN_FLAGS)) then
            local x, y = skin.v2(imgui.GetCursorScreenPos());
            local oo = {}; for kk, vv in pairs(o) do oo[kk] = vv; end
            oo.id = self.id .. '_n';
            B.body(imgui.GetWindowDrawList(), x, y, w, h, k, self.items, self.v, live, oo);
        end
        imgui.End();
        if (ImGuiStyleVar_WindowPadding ~= nil) then imgui.PopStyleVar(1); end
    end);
    if (not ok and o.on_error and self.err ~= tostring(err)) then self.err = tostring(err); o.on_error(tostring(err)); end
end

return B;
