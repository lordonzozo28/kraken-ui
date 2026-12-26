--[[
  xi_skygrid -- the "sky grid" nuke picker (addons/libs/xi_skygrid.lua), Onzozo's mockup v2 (2026-12-06).

  One field instead of a grid of nuke tiles. Six soft rainbow columns are the elements (Fire, Stone,
  Aero, Blizzard, Water, Thunder); rows going up are the tiers I..VI. Drag anywhere on the field and a
  beam (the element) and a gold line (the tier) glide after your finger and snap where they meet; a tag
  names the spell. Push up through the cloud deck and the view lifts into the sky: the rows are the
  area nukes (-ga, -ga II, -ga III, -ja). Push down through the rock floor into the cavern: Ancient
  Magic (AM I, AM II). A tap on the field jumps straight to that spot. CAST (the pillar at the right)
  sends the picked spell. Nothing is sent from a drag or a tap on the field.

    SG.draw(dl, id, x, y, w, h, o)   draws the page into x, y, w, h (field + CAST pillar). o:
        o.now        os.clock()
        o.mp         your MP (the pillar's cost turns red when it is short); o.free: Manafont up
        o.spell(el, layer, tier) -> name      el: 1 Fire 2 Ice 3 Wind 4 Earth 5 Thunder 6 Water;
                                              layer 'g' tier 1..6, 's' 1..4 (4 = -ja), 'u' 1..2
        o.info(name) -> known, recast_seconds, mp_cost
        o.cast(name)                          send it (the band's /ma ... <t>)
        o.refuse()                            optional: a tap that cannot cast (haptic)
        o.icon(name) -> texture ref | nil     the band's picture for the spell (xi_icons)
        o.burst      { [el] = true }           a magic burst window's elements: their columns glow gold
        o.swiping    the band's pages are being swiped: no input this frame
    SG.capture       true while a drag that began on the field is held: the band must not swipe pages
                     (the band clears it each frame after reading it; SG.draw sets it again)
    SG.on            false: SG.draw draws nothing (the band falls back to its tiles)

  Art: addons/libs/xi_skygrid/*.png, made by tools/skygrid_art.py (world, clouds, crust; white sprites
  tinted here). World units: ground rows 46..336, cloud deck 380..480 (centre 430), sky rows 540..760,
  rock floor -50..-6, cavern rows -104 / -178. The field shows 514 units of height at a time.
--]]

require('common');
local imgui = require('imgui');
local skin  = require('xi_skin');
local rgba, v2 = skin.rgba, skin.v2;

local SG = { on = true, capture = false, CLOUD_SPAN = 1920 };

-- columns, left to right: the band's element index, colour, names
local DISP = { 1, 4, 3, 2, 6, 5 };
local COL  = { { 255, 90, 50 }, { 236, 176, 72 }, { 90, 226, 128 }, { 128, 222, 255 }, { 72, 134, 255 }, { 186, 112, 255 } };
local GNAME = { 'Fire', 'Stone', 'Aero', 'Blizz.', 'Water', 'Thund.' };
local UNAME = { 'Flare', 'Quake', 'Torn.', 'Freeze', 'Flood', 'Burst' };
local THUNDER = 6;

local WY0, WY1 = -340, 840;          -- world.png's range, bottom .. top
local VISW = 514;                    -- world units shown
local GUT_F = 0.075;
local CLOUD_C, CL_LO, CL_HI = 430, 380, 480;
local CR_TOP, CR_BOT, CR_C = -6, -50, -28;
local CAM_G, CAM_S, CAM_U = -40, 296, -292;
local SLOPE = 0.35;                  -- how hard a layer pushes back (the finger moves 1/SLOPE as far)

local ROWS = {
    { y = -178, l = 'u', t = 2, lb = 'AM2' }, { y = -104, l = 'u', t = 1, lb = 'AM' },
    { y = 46, l = 'g', t = 1, lb = 'I' }, { y = 104, l = 'g', t = 2, lb = 'II' }, { y = 162, l = 'g', t = 3, lb = 'III' },
    { y = 220, l = 'g', t = 4, lb = 'IV' }, { y = 278, l = 'g', t = 5, lb = 'V' }, { y = 336, l = 'g', t = 6, lb = 'VI' },
    { y = 540, l = 's', t = 1, lb = 'ga' }, { y = 610, l = 's', t = 2, lb = 'ga2' }, { y = 680, l = 's', t = 3, lb = 'ga3' },
    { y = 760, l = 's', t = 4, lb = 'ja' },
};

-- state
local st = { col = 1, y = 162, vc = 0, vy = 0, tcol = 1, ty = 162, cam = CAM_G, vcam = 0, last = nil,
             drag = nil, ev = {}, casts = {}, lastside = nil, info = {}, cdmax = {}, menu = false };

---------------------------------------------------------------------------
-- helpers
---------------------------------------------------------------------------
local function clamp(x, a, b) if (x < a) then return a; end if (x > b) then return b; end return x; end
local function ease(x) x = clamp(x, 0, 1); return x * x * (3 - 2 * x); end
local function eout(x) x = clamp(x, 0, 1); return 1 - (1 - x) ^ 3; end
local function col(c, a) return rgba(c[1], c[2], c[3], clamp(math.floor(a), 0, 255)); end
local function mix(a, b, k) return { a[1] + (b[1] - a[1]) * k, a[2] + (b[2] - a[2]) * k, a[3] + (b[3] - a[3]) * k }; end
local WHITE, GOLD, EMBER = { 255, 255, 255 }, { 255, 214, 140 }, { 255, 130, 50 };

-- (skin.file keeps the textures; never keep its refs here: a skin change frees them and makes new ones)
local function T(name) return skin.file('xi_skygrid/' .. name); end
SG.ready = function () return T('world') ~= nil; end

local function sprite(dl, name, cx, cy, w, h, c, a)
    local r = T(name);
    if (r == nil or a <= 0) then return; end
    dl:AddImage(r, { cx - w / 2, cy - h / 2 }, { cx + w / 2, cy + h / 2 }, { 0, 0 }, { 1, 1 }, col(c, a));
end

local function otext(dl, x, y, c, s, a)
    a = a or 255;
    local sh = rgba(0, 0, 0, math.floor(a * 0.85));
    dl:AddText({ x - 1, y }, sh, s); dl:AddText({ x + 1, y }, sh, s); dl:AddText({ x, y - 1 }, sh, s); dl:AddText({ x, y + 1 }, sh, s);
    dl:AddText({ x, y }, col(c, a), s);
end
local function otext_c(dl, cx, y, c, s, a) otext(dl, math.floor(cx - skin.text_w(s) / 2), y, c, s, a); end

-- the push-back of the layers: finger travel (raw) <-> world y
local CL_RAW = CL_LO + (CL_HI - CL_LO) / SLOPE;
local CR_RAW = CR_TOP - (CR_TOP - CR_BOT) / SLOPE;
local function raw_to_y(r)
    if (r > CL_LO) then
        if (r <= CL_RAW) then return CL_LO + (r - CL_LO) * SLOPE; end
        return r - (CL_RAW - CL_HI);
    end
    if (r < CR_TOP) then
        if (r >= CR_RAW) then return CR_TOP + (r - CR_TOP) * SLOPE; end
        return r + (CR_BOT - CR_RAW);
    end
    return r;
end
local function y_to_raw(y)
    if (y > CL_LO) then
        if (y <= CL_HI) then return CL_LO + (y - CL_LO) / SLOPE; end
        return y + (CL_RAW - CL_HI);
    end
    if (y < CR_TOP) then
        if (y >= CR_BOT) then return CR_TOP + (y - CR_TOP) / SLOPE; end
        return y - (CR_BOT - CR_RAW);
    end
    return y;
end
local RAW_MIN, RAW_MAX = y_to_raw(-200), y_to_raw(790);

local function cam_target(y)
    if (y >= 360) then return CAM_G + (CAM_S - CAM_G) * ease((y - 360) / 160); end
    if (y <= 20) then return CAM_G + (CAM_U - CAM_G) * ease((20 - y) / 100); end
    return CAM_G;
end

local function nearest_row(y)
    local best, bd = ROWS[3], 1e9;
    for _, r in ipairs(ROWS) do
        local d = math.abs(r.y - y);
        if (d < bd) then best, bd = r, d; end
    end
    return best;
end
SG.row_at = nearest_row;

local function spring(x, v, target, w, dt)
    local a = w * w * (target - x) - 2 * w * v;
    v = v + a * dt;
    return x + v * dt, v;
end

-- what the band knows of a spell (cached 0.2 s: every node asks each frame); the longest recast seen
-- while it runs is its full length (the node's ring shows what is left of it)
local function info(o, name, now)
    local c = st.info[name];
    if (c == nil or now - c.t > 0.2 or now < c.t) then
        local k, cd, cost = o.info(name);
        c = { t = now, k = k and true or false, cd = cd or 0, cost = cost };
        st.info[name] = c;
        if (c.cd > 0) then st.cdmax[name] = math.max(st.cdmax[name] or 0, c.cd); else st.cdmax[name] = nil; end
    end
    return c.k, c.cd, c.cost;
end

-- the band's page swipe (its drag dx) through the field: a drag picking a spell is no swipe (0); a quick
-- sideways flick from the field, or pushing on past the first / last column, hands the drag to the pages
function SG.filter_dx(dx)
    local d = st.drag;
    if (d == nil) then return dx; end
    if (st.last ~= nil and os.clock() - st.last > 0.25) then st.drag = nil; return dx; end   -- the page is not drawn: no hold
    if (d.mode ~= 'swipe') then return 0; end
    if (d.base == nil or d.base == 0) then return dx; end
    return dx - d.base + (d.base > 0 and 23 or -23);
end

-- a horizontally wrapping strip: screen [ax, bx) from u0 (any real), du per screen unit
local function hstrip(dl, ref, ax, bx, y0, y1, u0, du, v0, v1, c)
    if (bx <= ax) then return; end
    u0 = u0 - math.floor(u0);
    local u1 = u0 + (bx - ax) * du;
    if (u1 <= 1) then
        dl:AddImage(ref, { ax, y0 }, { bx, y1 }, { u0, v0 }, { u1, v1 }, c);
    else
        local mx = ax + (1 - u0) / du;
        dl:AddImage(ref, { ax, y0 }, { mx, y1 }, { u0, v0 }, { 1, v1 }, c);
        dl:AddImage(ref, { mx, y0 }, { bx, y1 }, { 0, v0 }, { u1 - 1, v1 }, c);
    end
end

-- the opening a layer keeps around the beam (world units) from its last crossing
local function hole(kind, now, through_up)
    local e = st.ev[kind];
    if (e == nil) then return 0, 99; end
    local u = now - e.t;
    local through = (e.dir > 0) == through_up;
    if (through) then return 70 + 200 * math.exp(-u / 0.45) * ease(u / 0.18), u; end
    return 90 * (1 - ease(u / 0.45)), u;
end

---------------------------------------------------------------------------
-- the page
---------------------------------------------------------------------------
function SG.draw(dl, id, x, y, w, h, o)
    if (not SG.on) then return; end
    local now = o.now or os.clock();
    local dt = st.last and clamp(now - st.last, 0, 0.1) or 0;
    st.last = now;
    local fs = imgui.GetFontSize();
    local pw = math.max(46, math.floor(w * 0.18));   -- the CAST pillar (Onzozo: easy to hit)
    local fx, fy, fw, fh = x, y, w - pw - 4, h;
    local px = x + w - pw;
    local strip = math.floor(fs + 6);
    local k = (fh - strip) / VISW;
    local gut = math.max(fw * GUT_F, skin.text_w('AM2') + 8);
    local cw = (fw - gut) / 6;
    local function colx(c) return fx + gut + (c - 0.5) * cw; end
    local function sy(wy) return fy + fh - strip - (wy - st.cam) * k; end

    -------------------------------------------------- input: the field
    local menu_open = st.menu and o.menu ~= nil;
    local active = false;
    if (not menu_open) then   -- (the menu's chips take the taps while it is open)
        imgui.SetCursorScreenPos({ fx, fy });
        imgui.InvisibleButton(id .. '_field', { fw, fh - 1 });
        active = imgui.IsItemActive();
    end
    local mx, my = v2(imgui.GetMousePos());
    if (active and st.drag == nil and not o.swiping) then
        st.drag = { x0 = mx, y0 = my, lx = mx, ly = my, moved = false, raw = y_to_raw(st.ty), raw0 = y_to_raw(st.ty),
                    t0 = now, col0 = st.tcol, ty0 = st.ty, cr = st.tcol };
    end
    if (st.drag ~= nil) then
        local d = st.drag;
        if (active) then
            local ddx, ddy = mx - d.lx, my - d.ly;
            local tx, ty = mx - d.x0, my - d.y0;
            d.lx, d.ly = mx, my;
            if (math.abs(tx) + math.abs(ty) > 8) then d.moved = true; end
            if (d.mode == nil and d.moved) then   -- a flick sideways is a page swipe; anything else picks
                if (math.abs(tx) >= 30 and math.abs(tx) > 1.7 * math.abs(ty) and now - d.t0 <= 0.12) then
                    d.mode, d.base = 'swipe', 0;
                    st.tcol, st.ty = d.col0, d.ty0;   -- the pick stays where it was
                elseif (math.abs(ty) >= 12 or now - d.t0 > 0.12) then
                    d.mode = 'pick';
                end
            end
            if (d.moved and d.mode ~= 'swipe') then
                d.cr = d.cr + ddx / (cw * 0.85);
                st.tcol = clamp(d.cr, 1, 6);
                d.raw = clamp(d.raw - ddy / k * 1.9, RAW_MIN, RAW_MAX);
                st.ty = raw_to_y(d.raw);
                if (d.mode == 'pick' and (d.cr > 7.6 or d.cr < -0.6)) then   -- pushed on past the edge column: the pages
                    d.mode, d.base = 'swipe', tx;
                    st.ty = nearest_row(st.ty).y;
                end
            end
        elseif (d.mode == 'swipe') then
            st.tcol = math.floor(st.tcol + 0.5);
            st.drag = nil;
        else   -- let go: a tap jumps there, a drag snaps to the nearest spell
            if (not d.moved) then
                st.tcol = clamp(math.floor((d.x0 - fx - gut) / cw) + 1, 1, 6);
                local wy = st.cam + (fy + fh - strip - d.y0) / k;
                st.ty = nearest_row(wy).y;
            else
                st.tcol = math.floor(st.tcol + 0.5);
                st.ty = nearest_row(st.ty).y;
            end
            st.drag = nil;
        end
    end
    SG.capture = st.drag ~= nil;

    -------------------------------------------------- motion
    local steps = math.max(1, math.ceil(dt / (1 / 60)));
    local sdt = dt / steps;
    for _ = 1, steps do
        st.col, st.vc = spring(st.col, st.vc, st.tcol, 15, sdt);
        st.y, st.vy = spring(st.y, st.vy, st.ty, 15, sdt);
        st.cam, st.vcam = spring(st.cam, st.vcam, cam_target(st.y), 11, sdt);
    end
    -- layer crossings (the bursts and the openings)
    local side = (st.y > CLOUD_C - 20) and 1 or ((st.y < CR_C) and -1 or 0);
    if (st.lastside ~= nil and side ~= st.lastside) then
        if (side == 1 or st.lastside == 1) then st.ev.cloud = { t = now, dir = side == 1 and 1 or -1 }; end
        if (side == -1 or st.lastside == -1) then st.ev.crust = { t = now, dir = side == -1 and -1 or 1 }; end
    end
    st.lastside = side;

    local sel = clamp(math.floor(st.col + 0.5), 1, 6);
    local row = nearest_row(st.y);
    local ecol = COL[sel];
    local el = DISP[sel];
    local name = o.spell(el, row.l, row.t);
    local known, cd, cost = false, 0, nil;
    if (name ~= nil) then known, cd, cost = info(o, name, now); end
    local bx, by = colx(st.col), sy(st.y);
    local above, below = st.y > CLOUD_C - 20, st.y < CR_C;

    imgui.PushClipRect({ fx, fy }, { fx + fw, fy + fh }, true);
    -------------------------------------------------- backdrop
    local wtop, wbot = st.cam + VISW, st.cam - strip / k;
    local world = T('world');
    if (world ~= nil) then
        dl:AddImage(world, { fx, fy }, { fx + fw, fy + fh }, { 0, (WY1 - wtop) / (WY1 - WY0) }, { 1, (WY1 - wbot) / (WY1 - WY0) }, rgba(255, 255, 255, 255));
    else
        dl:AddRectFilledMultiColor({ fx, fy }, { fx + fw, fy + fh }, rgba(40, 50, 110, 255), rgba(40, 50, 110, 255), rgba(10, 8, 24, 255), rgba(10, 8, 24, 255));
    end
    -- the picked column brighter; a burst element's column pulses gold
    local function column_glow(c, cc, a)
        local cx2, hw = colx(c), cw * 0.42;
        dl:AddRectFilledMultiColor({ cx2 - hw, fy }, { cx2, fy + fh }, col(cc, 0), col(cc, a), col(cc, a), col(cc, 0));
        dl:AddRectFilledMultiColor({ cx2, fy }, { cx2 + hw, fy + fh }, col(cc, a), col(cc, 0), col(cc, 0), col(cc, a));
    end
    if (o.burst ~= nil) then
        for c = 1, 6 do if (o.burst[DISP[c]]) then column_glow(c, GOLD, 40 + 35 * math.sin(now * 5)); end end
    end
    column_glow(st.col, ecol, 34 + 10 * math.sin(now * 3));
    -- tier lines and their nodes
    local lx0 = fx + gut * 0.8;
    for _, r in ipairs(ROWS) do
        local yy = sy(r.y);
        if (yy > fy - 4 and yy < fy + fh - strip + 4) then
            local on = r == row;
            dl:AddLine({ lx0, yy }, { fx + fw, yy }, rgba(255, 244, 220, on and 70 or 26), 1);
            for c = 1, 6 do
                local nm = o.spell(DISP[c], r.l, r.t);
                local kn, ncd = false, 0;
                if (nm ~= nil) then kn, ncd = info(o, nm, now); end
                local nx = colx(c);
                if (not kn) then   -- not yours: a faint hollow mark
                    dl:AddCircle({ nx, yy }, 2.2, rgba(150, 140, 165, 90), 10, 1);
                elseif (ncd > 0) then   -- on recast: grey, a ring of what is left, the seconds in the picked column
                    local f = clamp(ncd / (st.cdmax[nm] or ncd), 0, 1);
                    local rr = math.max(4, cw * 0.16);
                    dl:AddCircleFilled({ nx, yy }, rr + 1, rgba(8, 6, 18, 190), 16);
                    dl:AddCircle({ nx, yy }, rr, rgba(110, 104, 124, 200), 16, 1.4);
                    dl:PathClear(); dl:PathArcTo({ nx, yy }, rr, -math.pi / 2, -math.pi / 2 + math.pi * 2 * f, 20);
                    dl:PathStroke(col(mix(COL[c], { 255, 90, 80 }, 0.35), 255), false, 2);
                    sprite(dl, 'glow', nx, yy, 4, 4, { 150, 145, 160 }, 220);
                    if (c == sel and not on) then   -- left of the node: the spell's tag sits to the right
                        local ts = skin.fmt_cd and skin.fmt_cd(ncd) or tostring(ncd);
                        otext(dl, nx - rr - 3 - skin.text_w(ts), yy - fs / 2, { 255, 150, 130 }, ts);
                    end
                else
                    local tw = 0.6 + 0.4 * math.sin(now * 2.6 + c * 1.7 + r.y * 0.01);
                    sprite(dl, 'glow', nx, yy, 7, 7, mix(COL[c], WHITE, 0.4), 200 * tw);
                end
            end
        end
    end
    -- the beam (under the layers; it pierces them below)
    local fan = above and 1.9 or 1.0;
    local boost = 1.0;
    for _, cs in ipairs(st.casts) do local u = (now - cs.t) / cs.dur; if (u >= 0 and u < 1) then boost = boost + 1.6 * (1 - u); end end
    local function beam(y0, y1, a)
        if (y1 <= y0 or a <= 0) then return; end
        local hw = cw * 0.20 * fan;
        local fl = 0.8 + 0.2 * math.sin(now * 13) * math.sin(now * 7.3);
        dl:AddRectFilledMultiColor({ bx - hw, y0 }, { bx, y1 }, col(ecol, 0), col(ecol, 70 * a * fl * math.min(boost, 2)), col(ecol, 70 * a * fl * math.min(boost, 2)), col(ecol, 0));
        dl:AddRectFilledMultiColor({ bx, y0 }, { bx + hw, y1 }, col(ecol, 70 * a * fl * math.min(boost, 2)), col(ecol, 0), col(ecol, 0), col(ecol, 70 * a * fl * math.min(boost, 2)));
        dl:AddRectFilled({ bx - 2.2, y0 }, { bx + 2.2, y1 }, col(mix(ecol, WHITE, 0.5), 120 * a), 0);
        dl:AddLine({ bx, y0 }, { bx, y1 }, col(WHITE, 230 * a), 1.2);
    end
    beam(fy, fy + fh - strip, 1);
    -- embers in the cavern (rising), motes over the ground are in the art
    for i = 1, 22 do
        local seed = i * 97.31;
        local ex = fx + gut + ((seed * 7.13) % 1) * (fw - gut);
        local span = (CR_BOT - WY0);
        local ey = WY0 + ((seed * 3.7 + now * (14 + (i % 3) * 9)) % span);
        local yy = sy(ey);
        if (yy > fy and yy < fy + fh - strip) then sprite(dl, 'glow', ex + 3 * math.sin(now * 2 + i), yy, 6, 6, EMBER, 230 * (0.4 + 0.6 * ((seed * 1.3) % 1))); end
    end
    -------------------------------------------------- the cloud deck
    local hc, uc = hole('cloud', now, true);
    local cref = T('clouds');
    if (cref ~= nil) then
        local cy0, cy1 = sy(CLOUD_C + 100), sy(CLOUD_C - 100);
        if (cy1 > fy and cy0 < fy + fh) then
            local du = 1 / k / SG.CLOUD_SPAN;
            local u0 = (now * 10) / SG.CLOUD_SPAN;
            local c = rgba(255, 255, 255, 255);
            local r = hc * k;
            if (r > 2) then
                hstrip(dl, cref, fx, bx - r, cy0, cy1, u0, du, 0, 1, c);
                hstrip(dl, cref, bx + r, fx + fw, cy0, cy1, u0 + (bx + r - fx) * du, du, 0, 1, c);
                local fe = r * 0.5 / 4;   -- the hole's rim thins out instead of a cut edge
                for j = 0, 3 do
                    local ca = rgba(255, 255, 255, math.floor(255 * (0.7 - 0.17 * j)));
                    local a0 = bx - r + j * fe;
                    hstrip(dl, cref, math.max(fx, a0), a0 + fe, cy0, cy1, u0 + (math.max(fx, a0) - fx) * du, du, 0, 1, ca);
                    local b0 = bx + r - (j + 1) * fe;
                    hstrip(dl, cref, b0, math.min(fx + fw, b0 + fe), cy0, cy1, u0 + (b0 - fx) * du, du, 0, 1, ca);
                end
                local my2 = sy(CLOUD_C);
                sprite(dl, 'glow', bx - r, my2, r * 0.9, (cy1 - cy0) * 0.55, { 230, 230, 255 }, 150);
                sprite(dl, 'glow', bx + r, my2, r * 0.9, (cy1 - cy0) * 0.55, { 230, 230, 255 }, 150);
            else
                hstrip(dl, cref, fx, fx + fw, cy0, cy1, u0, du, 0, 1, c);
            end
            if (not above) then   -- the beam's light on the deck's underside
                sprite(dl, 'glow', bx, sy(CLOUD_C - 40), cw * 2.4, (cy1 - cy0) * 0.5, ecol, 110);
            end
        end
    end
    if (above) then beam(sy(CLOUD_C + 60), sy(CLOUD_C - 60), 1); end
    -------------------------------------------------- the rock floor
    local hk = hole('crust', now, false);
    local kref = T('crust');
    if (kref ~= nil) then
        local ky0, ky1 = sy(6), sy(-64);
        if (ky1 > fy and ky0 < fy + fh) then
            local c = rgba(255, 255, 255, 255);
            local r = hk * k;
            if (r > 2) then
                if (bx - r > fx) then dl:AddImage(kref, { fx, ky0 }, { bx - r, ky1 }, { 0, 0 }, { (bx - r - fx) / fw, 1 }, c); end
                if (bx + r < fx + fw) then dl:AddImage(kref, { bx + r, ky0 }, { fx + fw, ky1 }, { (bx + r - fx) / fw, 0 }, { 1, 1 }, c); end
                local fe = r * 0.4 / 4;
                for j = 0, 3 do
                    local ca = rgba(255, 255, 255, math.floor(255 * (0.7 - 0.17 * j)));
                    local a0, a1 = math.max(fx, bx - r + j * fe), math.max(fx, bx - r + (j + 1) * fe);
                    if (a1 > a0) then dl:AddImage(kref, { a0, ky0 }, { a1, ky1 }, { (a0 - fx) / fw, 0 }, { (a1 - fx) / fw, 1 }, ca); end
                    local b0, b1 = math.min(fx + fw, bx + r - (j + 1) * fe), math.min(fx + fw, bx + r - j * fe);
                    if (b1 > b0) then dl:AddImage(kref, { b0, ky0 }, { b1, ky1 }, { (b0 - fx) / fw, 0 }, { (b1 - fx) / fw, 1 }, ca); end
                end
                sprite(dl, 'glow', bx - r, sy(CR_C), r * 0.5, (ky1 - ky0) * 0.9, EMBER, 170);
                sprite(dl, 'glow', bx + r, sy(CR_C), r * 0.5, (ky1 - ky0) * 0.9, EMBER, 170);
            else
                dl:AddImage(kref, { fx, ky0 }, { fx + fw, ky1 }, { 0, 0 }, { 1, 1 }, c);
            end
        end
    end
    if (below) then beam(sy(10), sy(-60), 1); end
    -------------------------------------------------- the tier line and the crosshair
    do
        local hw = math.max(3, fh * 0.03);
        dl:AddRectFilledMultiColor({ lx0, by - hw }, { fx + fw, by }, col(GOLD, 0), col(GOLD, 0), col(GOLD, 60), col(GOLD, 60));
        dl:AddRectFilledMultiColor({ lx0, by }, { fx + fw, by + hw }, col(GOLD, 60), col(GOLD, 60), col(GOLD, 0), col(GOLD, 0));
        dl:AddLine({ lx0, by }, { fx + fw, by }, col({ 255, 236, 190 }, 235), 1.4);
        for j = 0, 2 do
            local gx = lx0 + ((now * 0.35 + j / 3) % 1) * (fx + fw - lx0);
            sprite(dl, 'glow', gx, by, 10, 10, GOLD, 230);
        end
        local pulse = 1 + 0.15 * math.sin(now * 4);
        sprite(dl, 'glow', bx, by, 52 * pulse, 52 * pulse, ecol, 150);
        sprite(dl, 'streak', bx, by, fw * 0.7, 10, mix(ecol, { 150, 190, 255 }, 0.5), 170);
        sprite(dl, 'glow', bx, by, 16, 16, WHITE, 255);
        sprite(dl, 'ring', bx, by, 26 * pulse, 26 * pulse, mix(ecol, WHITE, 0.4), 220);
    end
    -------------------------------------------------- the layers breaking
    if (st.ev.cloud ~= nil and st.ev.cloud.dir > 0) then
        local u = (now - st.ev.cloud.t) / 0.75;
        if (u >= 0 and u < 1) then
            local kk = (1 - u) ^ 1.5;
            local cyy = sy(CLOUD_C + 10);
            sprite(dl, 'rays', bx, cyy, fh * (1.1 + u), fh * (1.1 + u), { 255, 246, 220 }, 230 * kk);
            sprite(dl, 'glow', bx, cyy, fh * (0.3 + 0.5 * u), fh * (0.3 + 0.5 * u), WHITE, 220 * kk);
            sprite(dl, 'ring', bx, cyy, fh * 1.6 * eout(u), fh * 1.6 * eout(u), { 230, 240, 255 }, 160 * kk);
        end
    end
    if (st.ev.crust ~= nil) then
        local u = (now - st.ev.crust.t) / 0.8;
        if (u >= 0 and u < 1) then
            local kk = (1 - u) ^ 1.5;
            local cyy = sy(CR_C);
            sprite(dl, 'glow', bx, cyy, fh * (0.4 + 0.6 * u), fh * (0.3 + 0.4 * u), EMBER, 240 * kk);
            sprite(dl, 'ring', bx, cyy, fh * 1.3 * eout(u), fh * 1.3 * eout(u), { 255, 160, 80 }, 180 * kk);
            for i = 1, 16 do   -- rock chips thrown out
                local a2 = (i * 2.399) % 6.283;
                local sp = 0.5 + ((i * 0.618) % 0.5);
                local dd = eout(u) * fh * 0.6 * sp;
                sprite(dl, 'glow', bx + math.cos(a2) * dd, cyy + math.sin(a2) * dd * 0.5 + fh * 0.5 * u * u, 5, 5, EMBER, 255 * kk);
            end
        end
    end
    -------------------------------------------------- casts
    for i = #st.casts, 1, -1 do
        local cs = st.casts[i];
        local u = (now - cs.t) / cs.dur;
        if (u >= 1) then table.remove(st.casts, i);
        elseif (u >= 0) then
            local cc = COL[cs.c];
            if (cs.kind == 'g') then
                if (cs.c == THUNDER) then
                    if (u < 0.6) then
                        dl:AddRectFilled({ fx, fy }, { fx + fw, fy + fh }, rgba(0, 0, 0, math.floor(150 * (1 - u / 0.6))), 0);
                        local f = math.floor((now - cs.t) * 15) % 3 + 1;
                        local strobe = (math.floor((now - cs.t) * 15) % 3 == 2) and 0.4 or 1.0;
                        local bw = math.max(24, cw * 1.5);
                        local bref = T('bolt' .. f);
                        local ba = strobe * (1 - u / 0.6) ^ 0.5;
                        local top, bot = fy - 4, math.max(by + 8, fy + fh - strip);   -- sky to ground, through the pick
                        if (bref ~= nil) then
                            dl:AddImage(bref, { bx - bw, top }, { bx + bw, bot }, { 0, 0 }, { 1, 1 }, col(cc, 200 * ba));               -- its glow
                            dl:AddImage(bref, { bx - bw / 2, top }, { bx + bw / 2, bot }, { 0, 0 }, { 1, 1 }, col(mix(cc, WHITE, 0.6), 255 * ba));
                            dl:AddImage(bref, { bx - bw / 2, top }, { bx + bw / 2, bot }, { 0, 0 }, { 1, 1 }, col(WHITE, 255 * ba));
                        end
                        sprite(dl, 'glow', bx, bot, cw * 2.2, fh * 0.12, mix(cc, WHITE, 0.4), 220 * ba);   -- where it hits the ground
                        sprite(dl, 'glow', bx, fy, fw * 0.6, fh * 0.35, mix(cc, WHITE, 0.5), 160 * ba);   -- the sky lit up
                    end
                else   -- a comet down the beam
                    local cu = clamp(u / 0.28, 0, 1);
                    if (cu < 1) then
                        local cyy = fy + (by - fy) * eout(cu);
                        sprite(dl, 'streak', bx, cyy - 14, 10, 46, cc, 220);
                        sprite(dl, 'glow', bx, cyy, 26, 26, mix(cc, WHITE, 0.5), 255);
                    end
                end
                if (u < 0.12) then sprite(dl, 'glow', bx, by, fh * 0.9, fh * 0.9, mix(cc, WHITE, 0.6), 255 * (1 - u / 0.12)); end
                local iu = clamp((u - 0.15) / 0.85, 0, 1);
                sprite(dl, 'glow', bx, by, 30 + fh * 0.5 * iu, 30 + fh * 0.5 * iu, mix(cc, WHITE, 0.4), 255 * (1 - iu) ^ 2);
                sprite(dl, 'shock', bx, by, fh * 1.4 * eout(iu), fh * 1.4 * eout(iu), mix(cc, WHITE, 0.4), 220 * (1 - iu));
            elseif (cs.kind == 's') then
                if (u < 0.12) then dl:AddRectFilled({ fx, fy }, { fx + fw, fy + fh }, col(WHITE, 70 * (1 - u / 0.12)), 0); end
                for _, lag in ipairs({ 0, 0.13, 0.26 }) do
                    local v = (u - lag) / (1 - lag);
                    if (v > 0 and v < 1) then
                        local rx, ry = fw * 0.95 * eout(v), fh * 0.42 * eout(v);
                        sprite(dl, 'shock', bx, by, rx * 2 + 10, ry * 2 + 6, mix(cc, WHITE, 0.5), 230 * (1 - v));
                    end
                end
                sprite(dl, 'glow', bx, by, 40 + fh * u, 40 + fh * u, mix(cc, WHITE, 0.5), 240 * (1 - u) ^ 2);
                for j = 1, 26 do
                    local a2 = (j * 2.399) % 6.283;
                    local sp = 0.5 + ((j * 0.618) % 0.5);
                    local kk = clamp(u / (0.6 + 0.4 * ((j * 0.37) % 1)), 0, 1);
                    if (kk < 1) then
                        local dd = eout(kk) * fw * 0.5 * sp;
                        sprite(dl, 'glow', bx + math.cos(a2) * dd, by + math.sin(a2) * dd * 0.45 + 20 * kk * kk, 5, 5, mix(cc, WHITE, 0.6), 255 * (1 - kk));
                    end
                end
            else   -- 'u': a nova
                if (u < 0.1) then dl:AddRectFilled({ fx, fy }, { fx + fw, fy + fh }, rgba(255, 120, 40, math.floor(90 * (1 - u / 0.1))), 0); end
                local R = fh * (0.15 + 0.85 * eout(u));
                sprite(dl, 'nova', bx, by, R, R, mix(cc, EMBER, 0.6), 255 * (1 - u) ^ 1.2);
                sprite(dl, 'glow', bx, by, R * 0.5, R * 0.5, { 255, 240, 210 }, 255 * (1 - u) ^ 2);
                sprite(dl, 'shock', bx, by, R * 1.15, R * 1.15, { 255, 190, 110 }, 230 * (1 - u));
                for j = 1, 24 do
                    local a2 = (j * 2.399) % 6.283;
                    local sp = 0.4 + ((j * 0.618) % 0.6);
                    local kk = clamp(u / (0.6 + 0.4 * ((j * 0.37) % 1)), 0, 1);
                    if (kk < 1) then
                        local dd = eout(kk) * fh * 0.9 * sp;
                        sprite(dl, 'glow', bx + math.cos(a2) * dd, by + math.sin(a2) * dd - fh * 0.2 * kk + fh * 0.4 * kk * kk, 5, 5, EMBER, 255 * (1 - kk));
                    end
                end
            end
        end
    end
    -------------------------------------------------- labels
    -- the element strip
    dl:AddRectFilledMultiColor({ fx, fy + fh - strip - 6 }, { fx + fw, fy + fh }, rgba(4, 3, 10, 0), rgba(4, 3, 10, 0), rgba(4, 3, 10, 220), rgba(4, 3, 10, 220));
    local names = (st.y < CR_BOT + 10) and UNAME or GNAME;
    for c = 1, 6 do
        local on = c == sel;
        local s2 = skin.fit(names[c], cw - 2);
        local cc = on and COL[c] or mix(COL[c], { 70, 70, 70 }, 0.45);
        local ty = fy + fh - strip + math.floor((strip - fs) / 2);
        otext_c(dl, colx(c), ty, cc, s2);
        if (on) then
            local tw = skin.text_w(s2);
            dl:AddRect({ colx(c) - tw / 2 - 4, ty - 2 }, { colx(c) + tw / 2 + 4, ty + fs + 2 }, col(mix(COL[c], WHITE, 0.3), 255), 4, 0, 1.2);
        end
    end
    -- the gutter: tiers, and where the layers lead
    for _, r in ipairs(ROWS) do
        local yy = sy(r.y);
        if (yy > fy + fs * 0.6 and yy < fy + fh - strip - fs * 0.6) then
            local on = r == row;
            local cc = on and { 255, 236, 160 } or (r.l == 's' and { 205, 220, 255 } or (r.l == 'u' and { 255, 190, 150 } or { 170, 160, 195 }));
            otext_c(dl, fx + gut * 0.5, yy - fs / 2, cc, r.lb);
        end
    end
    if (not above and not below) then
        local yc = sy(CLOUD_C);
        if (yc > fy + fs and yc < fy + fh - strip) then
            otext_c(dl, fx + gut * 0.5, yc - fs, { 240, 236, 255 }, 'AoE');
            local tx = fx + gut * 0.5;
            dl:AddTriangleFilled({ tx, yc + 1 }, { tx - 4, yc + 7 }, { tx + 4, yc + 7 }, rgba(240, 236, 255, 255));
        end
        local yk = sy(CR_C);
        if (yk > fy + fs and yk < fy + fh - strip + fs) then
            local tx = fx + gut * 0.5;
            otext_c(dl, tx, yk - fs - 3, { 255, 190, 140 }, 'AM');
            dl:AddTriangleFilled({ tx - 4, yk - 2 }, { tx + 4, yk - 2 }, { tx, yk + 4 }, rgba(255, 190, 140, 255));
        end
    end
    -- the spell's tag by the crosshair
    if (name ~= nil) then
        local badge = row.l == 's' and 'AoE' or (row.l == 'u' and 'AM' or nil);
        local cds = (known and cd > 0) and (skin.fmt_cd and skin.fmt_cd(cd) or tostring(cd)) or nil;
        local tw = skin.text_w(name) + (badge and (skin.text_w(badge) + 5) or 0) + (cds and (skin.text_w(cds) + 5) or 0);
        local tx = bx + 12;
        if (tx + tw + 10 > fx + fw - 2) then tx = bx - 12 - tw - 10; end
        local ty = clamp(by - fs - 12, fy + 2, fy + fh - strip - fs - 6);
        dl:AddRectFilled({ tx, ty }, { tx + tw + 10, ty + fs + 5 }, rgba(6, 4, 14, 205), 4);
        dl:AddRect({ tx, ty }, { tx + tw + 10, ty + fs + 5 }, col(known and ecol or { 120, 110, 130 }, 240), 4, 0, 1.2);
        otext(dl, tx + 5, ty + 2, known and WHITE or { 150, 140, 160 }, name);
        local ax = tx + 5 + skin.text_w(name) + 5;
        if (badge) then otext(dl, ax, ty + 2, row.l == 's' and { 255, 222, 120 } or { 255, 160, 110 }, badge); ax = ax + skin.text_w(badge) + 5; end
        if (cds) then otext(dl, ax, ty + 2, { 255, 130, 110 }, cds); end
    end
    -------------------------------------------------- the pages menu (over the field)
    if (menu_open) then
        dl:AddRectFilled({ fx, fy }, { fx + fw, fy + fh }, rgba(4, 3, 10, 150), 6);
        local items = o.menu.items or {};
        local mw2 = math.min(fw - 12, 230);
        local chh = fs + 12;
        local ncol = 2;
        local nrow = math.ceil(#items / ncol);
        local mh2 = fs + 10 + nrow * (chh + 5) + 4;
        local mx0, my0 = fx + (fw - mw2) / 2, fy + math.max(4, (fh - mh2) / 2);
        dl:AddRectFilled({ mx0, my0 }, { mx0 + mw2, my0 + mh2 }, rgba(14, 11, 28, 245), 6);
        dl:AddRect({ mx0, my0 }, { mx0 + mw2, my0 + mh2 }, rgba(190, 170, 230, 255), 6, 0, 1.2);
        otext(dl, mx0 + 8, my0 + 4, { 255, 222, 140 }, o.menu.title or 'Pages');
        local cwid = (mw2 - 16 - 6) / ncol;
        for i, it in ipairs(items) do
            local cx3 = mx0 + 8 + ((i - 1) % ncol) * (cwid + 6);
            local cy3 = my0 + fs + 10 + math.floor((i - 1) / ncol) * (chh + 5);
            imgui.SetCursorScreenPos({ cx3, cy3 });
            local hit = imgui.InvisibleButton(id .. '_menu' .. i, { cwid, chh });
            local on = it.on;
            if (type(on) == 'function') then on = on(); end
            dl:AddRectFilled({ cx3, cy3 }, { cx3 + cwid, cy3 + chh }, on and rgba(60, 46, 20, 255) or rgba(24, 20, 40, 255), 5);
            dl:AddRect({ cx3, cy3 }, { cx3 + cwid, cy3 + chh }, on and rgba(255, 210, 120, 255) or rgba(110, 100, 140, 255), 5, 0, 1.2);
            local bx3, byc = cx3 + 6, cy3 + chh / 2;   -- the switch: a box, ticked when the page is shown
            dl:AddRect({ bx3, byc - 4 }, { bx3 + 8, byc + 4 }, on and rgba(255, 220, 140, 255) or rgba(140, 130, 160, 255), 2, 0, 1.2);
            if (on) then dl:AddRectFilled({ bx3 + 2, byc - 2 }, { bx3 + 6, byc + 2 }, rgba(255, 220, 140, 255), 1); end
            otext(dl, bx3 + 13, cy3 + (chh - fs) / 2, on and WHITE or { 170, 160, 190 }, skin.fit(it.label, cwid - 22));
            if (hit and not o.swiping and it.toggle ~= nil) then it.toggle(); end
        end
        if (imgui.IsMouseClicked(0) and (mx < mx0 or mx > mx0 + mw2 or my < my0 or my > my0 + mh2) and mx >= fx and mx <= fx + fw and my >= fy and my <= fy + fh) then
            st.menu = false;   -- a tap outside the menu closes it
        end
    end
    imgui.PopClipRect();
    dl:AddRect({ fx, fy }, { fx + fw, fy + fh }, rgba(150, 140, 170, 255), 6, 0, 1.2);

    -------------------------------------------------- the CAST pillar
    local mst = (o.menu ~= nil) and math.floor(fs + 8) or 0;   -- the pages menu: the strip at the pillar's top
    if (mst > 0) then
        imgui.SetCursorScreenPos({ px, y });
        if (imgui.InvisibleButton(id .. '_menub', { pw, mst }) and not o.swiping) then st.menu = not st.menu; st.drag = nil; end
    end
    imgui.SetCursorScreenPos({ px, y + mst });
    local tap = imgui.InvisibleButton(id .. '_cast', { pw, h - 1 - mst });
    local down = imgui.IsItemActive();
    local afford = cost == nil or o.free or cost <= (o.mp or 0);
    local ready = known and cd <= 0 and afford;
    dl:AddRectFilled({ px, y }, { px + pw, y + h }, rgba(8, 6, 16, 235), 6);
    if (mst > 0) then   -- three bars; gold while the menu is open
        local mc = st.menu and { 255, 214, 140 } or { 170, 160, 195 };
        local gx, gy, gw = px + pw / 2, y + mst / 2, math.min(14, pw * 0.4);
        for j = -1, 1 do dl:AddLine({ gx - gw / 2, gy + j * 3.5 }, { gx + gw / 2, gy + j * 3.5 }, col(mc, 255), 1.6); end
        dl:AddLine({ px + 4, y + mst }, { px + pw - 4, y + mst }, rgba(90, 82, 110, 255), 1);
    end
    -- the spell: its picture and name up top
    local isz = math.max(16, math.min(pw - 14, math.floor(h * 0.24)));
    local icy = y + mst + 3 + isz / 2;
    sprite(dl, 'glow', px + pw / 2, icy, isz * 1.8, isz * 1.8, ecol, 110 * (known and 1 or 0.4));
    local ic = name and o.icon and o.icon(name) or nil;
    if (ic ~= nil) then
        dl:AddImage(ic, { px + pw / 2 - isz / 2, icy - isz / 2 }, { px + pw / 2 + isz / 2, icy + isz / 2 }, { 0, 0 }, { 1, 1 }, rgba(255, 255, 255, known and 255 or 110));
    else
        sprite(dl, 'glow', px + pw / 2, icy, isz * 0.8, isz * 0.8, mix(ecol, WHITE, 0.3), 255);
    end
    dl:AddRect({ px + pw / 2 - isz / 2 - 1, icy - isz / 2 - 1 }, { px + pw / 2 + isz / 2 + 1, icy + isz / 2 + 1 }, col(ecol, 255), 4, 0, 1.2);
    if (cd > 0) then
        dl:AddRectFilled({ px + pw / 2 - isz / 2, icy - isz / 2 }, { px + pw / 2 + isz / 2, icy + isz / 2 }, rgba(4, 4, 16, 170), 4);
        otext_c(dl, px + pw / 2, icy - fs / 2, WHITE, skin.fmt_cd and skin.fmt_cd(cd) or tostring(math.ceil(cd)));
    end
    local ny = icy + isz / 2 + 2;
    if (name ~= nil) then
        local a, b = name:match('^(.-) (%S+)$');
        if (a == nil or skin.text_w(name) <= pw - 4) then a, b = name, nil; end
        otext_c(dl, px + pw / 2, ny, { 225, 215, 245 }, skin.fit(a, pw - 4)); ny = ny + fs;
        if (b ~= nil) then otext_c(dl, px + pw / 2, ny, { 225, 215, 245 }, b); ny = ny + fs; end
    end
    -- the button: the pillar's lower half, big and lit when it will cast (the whole pillar below the bars takes the tap)
    local by0 = math.max(ny + 3, y + math.floor(h * 0.5));
    local bx0, bx1, by1 = px + 3, px + pw - 3, y + h - 3;
    local cc = ready and ecol or { 70, 64, 84 };
    local top_c = col(mix(cc, WHITE, down and 0.45 or 0.2), ready and 255 or 200);
    local bot_c = col(mix(cc, { 0, 0, 0 }, down and 0.15 or 0.45), ready and 255 or 200);
    if (ready) then sprite(dl, 'glow', px + pw / 2, (by0 + by1) / 2, pw * 1.6, (by1 - by0) * 1.5, ecol, down and 200 or (110 + 40 * math.sin(now * 3))); end
    dl:AddRectFilledMultiColor({ bx0, by0 }, { bx1, by1 }, top_c, top_c, bot_c, bot_c);
    dl:AddRect({ bx0, by0 }, { bx1, by1 }, col(ready and mix(ecol, WHITE, 0.5) or { 120, 110, 140 }, 255), 5, 0, down and 2.4 or 1.6);
    local label = 'CAST';
    if (name ~= nil and not known) then label = 'locked';
    elseif (cd > 0) then label = skin.fmt_cd and skin.fmt_cd(cd) or tostring(cd); end
    local foot = nil;
    if (known and cost ~= nil) then foot = { ('MP %d'):format(cost), afford and { 170, 215, 255 } or { 255, 120, 105 } }; end
    local th = fs + (foot and fs or 0);
    local ty0 = by0 + math.floor((by1 - by0 - th) / 2);
    otext_c(dl, px + pw / 2, ty0, ready and WHITE or { 160, 150, 175 }, skin.fit(label, pw - 8));
    if (foot ~= nil) then otext_c(dl, px + pw / 2, ty0 + fs, foot[2], skin.fit(foot[1], pw - 8)); end
    dl:AddRect({ px, y }, { px + pw, y + h }, col(down and ecol or { 150, 140, 170 }, 255), 6, 0, down and 2 or 1.2);
    if (tap and st.menu) then st.menu = false;
    elseif (tap and not o.swiping) then
        if (ready and name ~= nil) then
            o.cast(name);
            st.casts[#st.casts + 1] = { t = now, dur = row.l == 's' and 1.25 or (row.l == 'u' and 1.3 or 1.1), kind = row.l, c = sel };
        elseif (o.refuse ~= nil) then o.refuse(); end
    end
    imgui.SetCursorScreenPos({ x, y });
end

-- for tests: the state
SG._st = st;
SG._raw_to_y, SG._y_to_raw = raw_to_y, y_to_raw;
return SG;
