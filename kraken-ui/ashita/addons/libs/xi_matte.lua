--[[
  xi_matte -- the Matte black pad's look for the job bands and the target box (addons/libs/xi_matte.lua; Onzozo 2026-12-25:
  "Matte black it is", "I need the built one to match everything on the concept"). The app draws the black controller and
  its glass; here is what goes on the glass, one look for every job:

    M.on() -> bool        the app has the look (xi.panel.pad_look), it is the one drawn (xi.panel.skin() == 'matte') and the
                          pad is upright. Turned, on a second screen, in Full UI's iOS look or on an older app: false,
                          and every band draws as it always has
    M.strip() -> bool     the same look in Touch Controller's strip, the screen turned (Onzozo 2026-12-26)
    M.header(dl, x, y, w, id, o) -> y below, tab    one line of tabs, the whole width (tab: the one tapped); what the band has to
                          say stands in the open tab's place
    M.tile(dl, id, x, y, s, o) -> tapped, down      a round picture in a dark square, its name over the picture's foot
                          (o: xi_band's K.tile options, and what the bands with their own tiles pass)
    M.target(dl, x, y, w, h, t)                     the small painted window: name, HP, bar
  xi_band's K.matte_pages lays the tabs (xi_tabs) out with these (the grid: xi_land's L.matte_layout).
--]]

require('common');
local imgui = require('imgui');
local skin = require('xi_skin');
local XL = require('xi_land');
local U = require('xi_util');
local XR = require('xi_wsready');
local XF = require('xi_fx');
local XS = require('xi_strip');
local rgba = skin.rgba;

local M = {};
M.HEAD = 22;     -- the header's height, down to the tiles, times the scale
-- The app gives the band 480 x 160 units on every screen and sets their size itself: nothing written under 11 units, nothing
-- to tap under 46 (Onzozo: "the buttons are too small"; the tabs are 46 wide, the header's height is what they have, and a swipe turns the page).
M.MIN = 11;
function M.scale(w, h) return math.max(1, math.min(1.6, w / 400, h / 130)); end
M.WHITE, M.GREY, M.NAME, M.GOLD, M.RED = { 255, 255, 255 }, { 138, 143, 172 }, { 199, 199, 204 }, { 245, 197, 66 }, { 255, 69, 58 };
M.TRACK, M.RIM, M.FACE, M.GEM = { 44, 44, 46 }, { 58, 58, 62 }, { 6, 7, 10 }, { 120, 178, 250 };
M.TP = { 255, 159, 40 };

local function yes(f) if (type(f) ~= 'function') then return false; end local ok, on = pcall(f); return ok and on == true; end
local function look()
    local p = xi and xi.panel;
    if (p == nil or p.pad_look == nil or type(p.skin) ~= 'function') then return false; end
    local ok, name = pcall(p.skin);
    if (not ok or name ~= 'matte') then return false; end
    return not (yes(p.dual) or yes(p.floating) or yes(xi.ui and xi.ui.fullui_ios));
end
function M.on() return not XL.on() and look(); end
function M.strip() return XL.on() and not XL.fan() and XS.on() and look(); end

local function col(c, a) return rgba(c[1], c[2], c[3], math.max(0, math.min(255, math.floor(a or 255)))); end

---------------------------------------------------------------------------
-- Text: the system font by weight and size (xi.panel.font); without it the band's own font
---------------------------------------------------------------------------
local function font(wt)
    local f = xi and xi.panel and xi.panel.font;
    if (type(f) ~= 'function') then return nil; end
    local ok, r = pcall(f, wt);
    return ok and r or nil;
end
function M.w(wt, size, str)
    local f = font(wt);
    if (f == nil or f.CalcTextSizeA == nil) then return skin.text_w(str); end
    local ok, a = pcall(f.CalcTextSizeA, f, size, 1e9, 0, str);
    if (not ok) then return skin.text_w(str); end
    if (type(a) == 'number') then return a; end
    if (type(a) == 'table' or type(a) == 'userdata') then return tonumber(a.x or a[1]) or 0; end
    return 0;
end
function M.text(dl, wt, size, x, y, c, str, a)
    local f = font(wt);
    if (f ~= nil) then dl:AddText(f, size, { x, y }, col(c, a), str); else dl:AddText({ math.floor(x), math.floor(y) }, col(c, a), str); end
end
-- letters set apart by sp (points)
function M.spaced_w(wt, size, str, sp)
    local w = 0;
    for ch in str:gmatch('[^\128-\191][\128-\191]*') do w = w + M.w(wt, size, ch) + sp; end
    return math.max(0, w - sp);
end
function M.spaced(dl, wt, size, x, y, c, str, sp)
    for ch in str:gmatch('[^\128-\191][\128-\191]*') do
        if (ch ~= ' ') then M.text(dl, wt, size, x, y, c, ch); end
        x = x + M.w(wt, size, ch) + sp;
    end
    return x - sp;
end
function M.fit(wt, size, str, w)
    if (M.w(wt, size, str) <= w) then return str; end
    while (#str > 2 and M.w(wt, size, str .. '.') > w) do str = str:sub(1, -2); end
    return (str:gsub('[ .]+$', '')) .. '.';
end

---------------------------------------------------------------------------
-- The header
---------------------------------------------------------------------------
M.JOBS = { WAR = 'Warrior', MNK = 'Monk', WHM = 'White Mage', BLM = 'Black Mage', RDM = 'Red Mage', THF = 'Thief', PLD = 'Paladin', DRK = 'Dark Knight',
    BST = 'Beastmaster', BRD = 'Bard', RNG = 'Ranger', SAM = 'Samurai', NIN = 'Ninja', DRG = 'Dragoon', SMN = 'Summoner', BLU = 'Blue Mage', COR = 'Corsair',
    PUP = 'Puppetmaster', DNC = 'Dancer', SCH = 'Scholar', GEO = 'Geomancer', RUN = 'Rune Fencer' };
--[[
  o: tabs = { { name, hint = colour } }, cur, now, swiping, k
     note, note_color     something to say (casting, a refusal, the open chain): in the open tab's place
     extra, extra_color   a word at the right end (THF's TH 4)
     win, win_color       the open chain's time (xi_wsready's window): a line under the tabs
--]]
M.SHORT = { ['JOB ABILITIES'] = { 'ABILITIES', 'JA' } };
function M.header(dl, x, y, w, id, o)
    local k = o.k or 1;
    local H, TS, SP = o.head or M.HEAD * k, 11.5 * k, 0.05;
    local n, cur, tapped = #o.tabs, math.max(1, math.min(o.cur or 1, #o.tabs)), nil;
    local tw_all = w;
    if (o.extra ~= nil) then
        local ew = M.w('bold', 11 * k, o.extra);
        M.text(dl, 'bold', 11 * k, x + w - ew, y + (H - 16 * k) / 2, o.extra_color or M.GREY, o.extra);
        tw_all = w - ew - 6 * k;
    end
    -- each tab as wide as its name and an even share of the room; shorter names where there is none
    local names, tw, sum, pad = {}, {}, 0, 0;
    for cut = 0, 2 do
        sum = 0;
        for i, t in ipairs(o.tabs) do
            local s = M.SHORT[t.name];
            names[i] = (cut > 0 and s ~= nil) and s[cut] or t.name;
            tw[i] = M.spaced_w('bold', TS, names[i], TS * SP); sum = sum + tw[i];
        end
        pad = (tw_all - sum) / n;
        if (pad >= 12 * k) then break; end
    end
    if (pad < 5) then   -- (many of your own pages: each cut to an even share)
        for i in ipairs(o.tabs) do names[i] = M.fit('bold', TS, names[i], tw_all / n - 6); tw[i] = M.w('bold', TS, names[i]) + #names[i] * TS * SP; end
        pad = nil;
    end
    local ty, tx = y + (H - 17 * k) / 2, x;
    local on_x, on_w = x, w;
    for i, t in ipairs(o.tabs) do
        local cw = pad ~= nil and tw[i] + pad or tw_all / n;
        local on = i == cur;
        if (on) then on_x, on_w = tx, cw;
        else M.spaced(dl, 'bold', TS, tx + (cw - tw[i]) / 2, ty, t.hint or M.GREY, names[i], TS * SP); end
        imgui.SetCursorScreenPos({ tx, y - 2 });
        if (imgui.InvisibleButton('##mt_tab' .. id .. i, { cw, H + 2 }) and not o.swiping) then tapped = i; end
        if (i == 1 and o.on_name ~= nil) then pcall(o.on_name); end
        tx = tx + cw;
    end
    -- the open tab: its name, or what there is to say
    if (o.note ~= nil and o.note ~= '') then
        local ns = 11 * k;
        local str = M.fit('bold', ns, o.note, math.min(w - 16 * k, math.max(on_w - 8, 150 * k)));
        local nw = M.w('bold', ns, str) + 12 * k;
        local nx = math.max(x, math.min(x + w - nw, on_x + (on_w - nw) / 2));
        if (nw > on_w) then dl:AddRectFilled({ nx, y - 1 }, { nx + nw, y + H - 5 * k }, rgba(20, 20, 24, 255), 5 * k); end
        M.text(dl, 'bold', ns, nx + 6 * k, ty + 0.3, o.note_color or M.GOLD, str);
        M.said = { nx, nw };
    else
        M.said = nil;
        M.spaced(dl, 'bold', TS, on_x + (on_w - tw[cur]) / 2, ty, M.GOLD, names[cur], TS * SP);
    end
    local uy = y + H - 5 * k;
    dl:AddRectFilled({ x, uy + 0.5 }, { x + w, uy + 1.2 }, col(M.TRACK, 200), 0);
    dl:AddRectFilled({ on_x + 5, uy }, { on_x + on_w - 5, uy + 1.8 * k }, col(M.GOLD), 0.8);
    if (o.win ~= nil) then XR.bar(dl, x, uy, w, o.win, o.win_color or M.GOLD, 2); end
    return y + H, tapped;
end

---------------------------------------------------------------------------
-- A tile
---------------------------------------------------------------------------
local can_round = nil;
local function round_image(dl, ref, x, y, s, tint, flip)   -- flip: turned the other way (Back is Next's picture)
    local u0, u1 = flip and 1 or 0, flip and 0 or 1;
    if (can_round ~= false) then
        can_round = pcall(function () dl:AddImageRounded(ref, { x, y }, { x + s, y + s }, { u0, 0 }, { u1, 1 }, tint, s / 2); end);
        if (can_round) then return; end
    end
    local q = math.floor(s * 0.146);
    dl:AddImage(ref, { x + q, y + q }, { x + s - q, y + s - q }, { u0, 0 }, { u1, 1 }, tint);
end
local function centred(dl, wt, size, cx, y, c, str, a)   -- on a picture: a soft dark edge, then the word
    local tx = cx - M.w(wt, size, str) / 2;
    for _, d in ipairs({ { -0.7, 0 }, { 0.7, 0 }, { 0, -0.7 }, { 0, 0.9 } }) do M.text(dl, wt, size, tx + d[1], y + d[2], { 0, 0, 0 }, str, 170); end
    M.text(dl, wt, size, tx, y, c, str, a);
end
M.centred, M.round_image = centred, round_image;

function M.tile(dl, id, x, y, s, o)
    local gx, gy, pitch = XL.matte_gap();   -- the finger's area reaches halfway to the next tile
    imgui.SetCursorScreenPos({ x - gx / 2, y - gy / 2 });
    local clicked = imgui.InvisibleButton(id, { s + gx, s + gy });
    local down = imgui.IsItemActive() == true;
    local cd = o.cd ~= nil and o.cd > 0;
    local dim = (o.dim or o.look == 'dim') and true or false;
    local gold = not dim and not cd and (o.on or o.lit or o.tone == 'gold' or o.tone == 'armed' or o.look == 'ready' or o.look == 'lit') and true or false;
    local r = math.max(4, s * 0.19);
    local z = math.max(1, math.min(1.7, s / 50));   -- the lettering grows with the tile
    local small = math.max(M.MIN, 7.5 * z);
    local cx, cy, cr = x + s / 2, y + s / 2, s / 2 - 1;

    -- the dark square, the round picture in it, its thin light ring
    dl:AddRectFilled({ x, y }, { x + s, y + s }, col(M.FACE), r);
    dl:AddRect({ x, y }, { x + s, y + s }, col(M.RIM, dim and 130 or 255), r, 0, 1);
    local tint = dim and rgba(95, 95, 100, 255) or (cd and rgba(125, 125, 130, 255)) or rgba(255, 255, 255, 255);
    local pic = o.icon;
    if (type(o.pics) == 'table' and o.pics[1] ~= nil and o.pics[2] ~= nil) then   -- two in one (GEO's sets)
        local ps = s * 0.52;
        round_image(dl, o.pics[1], cx - ps, cy - ps / 2 - s * 0.06, ps, tint);
        round_image(dl, o.pics[2], cx, cy - ps / 2 - s * 0.06, ps, tint);
    elseif (pic ~= nil) then
        round_image(dl, pic, cx - cr, cy - cr, cr * 2, tint, o.flip);
        for i = 0, math.floor(cr * 0.62) do   -- the picture darkens towards its foot, under the name
            local yy = cy + cr - i - 1;
            local half = math.sqrt(math.max(0, cr * cr - (yy - cy) * (yy - cy)));
            if (half > 1) then dl:AddLine({ cx - half, yy }, { cx + half, yy }, rgba(0, 0, 0, math.floor(165 * (1 - i / (cr * 0.62)))), 1); end
        end
    elseif (o.disc ~= nil) then   -- one of the alts: the job's emblem on its role's colour, darker towards the foot
        dl:AddCircleFilled({ cx, cy }, cr, o.disc, 48);
        for i = 0, math.floor(cr * 1.1) do
            local yy = cy + cr - i - 1;
            local half = math.sqrt(math.max(0, cr * cr - (yy - cy) * (yy - cy)));
            if (half > 1) then dl:AddLine({ cx - half, yy }, { cx + half, yy }, rgba(0, 0, 0, math.floor(205 * (1 - i / (cr * 1.1)))), 1); end
        end
        if (dim) then dl:AddCircleFilled({ cx, cy }, cr, rgba(0, 0, 0, 150), 48); end
        if (o.ref ~= nil) then local ps = s * 0.46; dl:AddImage(o.ref, { cx - ps / 2, cy - ps * 0.68 }, { cx + ps / 2, cy + ps * 0.32 }, { 0, 0 }, { 1, 1 }, dim and rgba(150, 150, 156, 255) or rgba(255, 255, 255, 255));
        else local f = o.fallback or ''; centred(dl, 'bold', 17 * z, cx, cy - 15 * z, dim and M.GREY or M.WHITE, f); end
    elseif (o.ref ~= nil) then
        local ps = s * 0.5;
        dl:AddImage(o.ref, { cx - ps / 2, cy - ps * 0.62 }, { cx + ps / 2, cy + ps * 0.38 }, { 0, 0 }, { 1, 1 }, tint);
    elseif (not cd and o.top == nil) then
        local f = o.fallback or (type(o.label) == 'string' and o.label:sub(1, 2)) or '';
        f = M.fit('bold', 13 * z, tostring(f), s - 8);
        M.text(dl, 'bold', 13 * z, cx - M.w('bold', 13 * z, f) / 2, cy - 12 * z, dim and M.GREY or (o.fallback_color or M.NAME), f);
    end
    XR.arc(dl, cx, cy, cr, 0, math.pi * 2, rgba(200, 204, 214, dim and 60 or 150), 1);
    if (down) then dl:AddCircleFilled({ cx, cy }, cr, rgba(255, 255, 255, 45), 40); end

    -- a weapon skill: the ring fills from its foot with TP; 1000, 2000 and 3000 as three dots along the top
    if (o.tp ~= nil and not dim) then
        local f = math.max(0, math.min(1, o.tp / 1000));
        if (f < 1) then
            local foot = math.pi / 2;
            if (f > 0.01) then
                XR.arc(dl, cx, cy, cr, foot, foot + math.pi * f, col(M.TP), 2);
                XR.arc(dl, cx, cy, cr, foot - math.pi * f, foot, col(M.TP), 2);
            end
        else
            local t = o.tp + (o.tp_bonus or 0);
            for i = 1, 3 do dl:AddCircleFilled({ cx + (i - 2) * 6 * z, y + 5 * z }, 1.8 * z, t >= i * 1000 and col(M.GOLD) or rgba(120, 120, 126, 255), 10); end
        end
    end

    -- the rim: gold for what is ready or on; the chain's colour when this would close it
    local sc = o.glow or XF.SC_COLOR[o.fx_sc or ''];
    if (sc ~= nil) then
        M.closer = true;   -- (K.matte_pages: this page has something for the open chain)
        dl:AddRect({ x, y }, { x + s, y + s }, col(sc, 175 + 80 * math.sin(os.clock() * 5)), r, 0, 2);
    elseif (gold) then
        for i = 4, 1, -1 do dl:AddRect({ x - i, y - i }, { x + s + i, y + s + i }, col(M.GOLD, 78 - i * 17), r + i, 0, 1.6); end   -- (the concept's glow)
        dl:AddRect({ x, y }, { x + s, y + s }, col(M.GOLD), r, 0, 2.2);
    elseif (o.outline ~= nil) then
        dl:AddRect({ x, y }, { x + s, y + s }, col(o.outline, 230), r, 0, 1.5);
    end
    local warn = math.max(o.alert or 0, o.warn or 0);
    if (warn > 0) then dl:AddRect({ x - 1, y - 1 }, { x + s + 1, y + s + 1 }, col(o.alert and M.RED or M.GOLD, 90 + 165 * warn), r + 1, 0, 2); end

    -- the name over the picture's foot
    local bar = o.bar ~= nil or o.win ~= nil;
    if (type(o.label) == 'string' and o.label ~= '') then
        local size, room = math.max(M.MIN, 8.8 * z), pitch - 6;   -- (as wide as its column)
        local c = (dim or cd) and M.GREY or (o.label_color or M.WHITE);
        local foot = y + s - 4.5 - (bar and 2 or 0);
        local one, two = o.label, nil;
        if (M.w('bold', size, one) > s * 0.92) then   -- as wide as the tile: two lines, broken where they come out most even
            local best = nil;
            for at in o.label:gmatch('()%s+') do
                local l1, l2 = o.label:sub(1, at - 1), o.label:sub(at):gsub('^%s+', '');
                local n = math.max(M.w('bold', size, l1), M.w('bold', size, l2));
                if (l1 ~= '' and l2 ~= '' and (best == nil or n < best)) then best, one, two = n, l1, l2; end
            end
        end
        local e0, e1 = XL.matte_edges();
        local function line(str, yy)
            str = M.fit('bold', size, str, room);
            local half, at = M.w('bold', size, str) / 2, cx;
            if (e0 ~= nil) then at = math.max(e0 + half, math.min(e1 - half, cx)); end   -- the end columns: not over the glass's edge
            centred(dl, 'bold', size, at, yy, c, str);
        end
        if (two ~= nil) then line(one, foot - size * 2); line(two, foot - size); else line(one, foot - size); end
    end
    -- over the picture: the seconds to wait, a timer or a state
    if (cd) then centred(dl, 'bold', 13 * z, cx, cy - 11 * z, M.WHITE, skin.fmt_cd(o.cd));
    elseif (o.top ~= nil and (pic == nil or o.top_color ~= nil)) then
        centred(dl, 'bold', math.max(M.MIN, 10 * z), cx, cy - 9 * z, o.top_color or M.NAME, M.fit('bold', math.max(M.MIN, 10 * z), tostring(o.top), pitch - 4));
    end
    -- the corner: a count, a chain's name, a wide card's note
    local badge, bc = o.badge, o.badge_color;
    if (badge == nil) then badge, bc = o.mark or o.right_short or o.right, o.right_color; end
    if (badge ~= nil) then
        badge = M.fit('bold', small, tostring(badge), s - 4);
        local bw = M.w('bold', small, badge) + 5;
        dl:AddRectFilled({ x + s - bw, y }, { x + s, y + small + 2.5 }, rgba(0, 0, 0, 205), 3);
        M.text(dl, 'bold', small, x + s - bw + 2.5, y + 0.3, bc or M.WHITE, badge);
    end
    if (o.badge_left ~= nil) then M.text(dl, 'bold', small, x + 3, y + 1, o.badge_left_color or M.WHITE, tostring(o.badge_left)); end
    if (o.pips ~= nil) then
        local n = #o.pips;
        for i, p in ipairs(o.pips) do dl:AddCircleFilled({ badge ~= nil and x + i * 6 * z or cx + (i - (n + 1) / 2) * 6 * z, y + 5 * z }, 1.8 * z, col(p[1], p[2] and 255 or 80), 10); end
    end
    -- the foot: a gauge, or the time left to close the chain
    local f, fc = nil, nil;
    if (o.win ~= nil) then f, fc = o.win.frac, XR.col(o.win, sc or M.GOLD); elseif (o.bar ~= nil) then f, fc = o.bar[1], o.bar[2] or M.GOLD; end
    if (f ~= nil) then
        f = math.max(0, math.min(1, f));
        dl:AddRectFilled({ x + 6, y + s - 4 }, { x + s - 6, y + s - 2 }, col(M.TRACK), 1);
        if (f > 0) then dl:AddRectFilled({ x + 6, y + s - 4 }, { x + 6 + (s - 12) * f, y + s - 2 }, col(fc), 1); end
    end
    if (o.wsv ~= nil and o.wsv.text ~= nil) then   -- the weapon skill queue's step (xi_wsq): Sent, Engaging, why not
        dl:AddRectFilled({ x, y }, { x + s, y + small + 3 }, rgba(0, 0, 0, 220), 3);
        local wt = M.fit('bold', small, o.wsv.text, s - 4);
        M.text(dl, 'bold', small, cx - M.w('bold', small, wt) / 2, y + 0.8, o.wsv.kind == 'bad' and M.RED or M.GOLD, wt);
    end
    return clicked == true, down;
end

---------------------------------------------------------------------------
-- The target window (the app paints it, and the red light at its left): t = { name, hpp }, nil: empty
---------------------------------------------------------------------------
function M.target(dl, x, y, w, h, t)
    if (t == nil) then return; end
    local pad, size = 3, math.min(16, math.max(7, h * 0.44));
    local pct = ('%d%%'):format(t.hpp or 0);
    local pw = M.w('bold', size, pct);
    M.text(dl, 'bold', size, x + pad, y + 2, M.WHITE, M.fit('bold', size, tostring(t.name or ''), w - pad * 2 - pw - 6));
    M.text(dl, 'bold', size, x + w - pad - pw, y + 2, M.GOLD, pct);
    local by = y + h - 3 - 3;
    local f = math.max(0, math.min(1, (t.hpp or 0) / 100));
    dl:AddRectFilled({ x + pad, by }, { x + w - pad, by + 3 }, col(M.TRACK), 2);
    if (f > 0) then dl:AddRectFilled({ x + pad, by }, { x + pad + math.max(3, (w - pad * 2) * f), by + 3 }, col(M.RED), 2); end
end

return M;
