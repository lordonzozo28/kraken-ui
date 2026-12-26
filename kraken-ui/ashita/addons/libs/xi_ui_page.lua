-- xi_ui_page.lua (the base): THE page frame. Every Menu page and every game window sits in this one frame; a page
-- supplies its content and nothing else. The frame owns: where the page sits, the title bar (Back, title, Close),
-- the optional tabs, the optional action bar, the loading placeholder, the empty state, swipe-to-close and the
-- order the touch zones are made in (ImGui gives a press to the FIRST zone under it: the frame's controls are made
-- first, the page's own zones next, the frame's catch-all last in P.finish; a page never makes a full-page zone).
--
--   local pg = Page.begin(dl, env, spec)      -- draws the frame; pg.x, pg.y, pg.w, pg.h is the body
--   if (pg.ready) then ...draw rows / tiles / a custom view inside the body, own zones inside it... end
--   Page.finish(dl, pg)                       -- the catch-all; then read pg.close / pg.back / pg.tab / pg.action
--
-- env:  W, H, top, foot (the safe band), m (margin), left (controls on the left), now, material(dl, x, y, w, h, r)
--       (nil: a flat surface), claim(owner, x, y, w, h) (xi_ui_slots)
--       rect = { x, y, w, h } (a host that places the page itself), frame_only (no body clip)
-- spec: id (unique), title, back (the parent's name, nil at a root), tabs + tab, actions = { { key, label, style } },
--       width = 'side' (default) | 'hug' with hug_w, want_h (the body's wanted height: the page hugs it),
--       state = 'loading' | 'empty' | nil, empty = { glyph, title, sub }
local K = require('xi_ui_ios');
local C = K.C;

local P = {};
P.HEAD, P.TABS, P.FOOT, P.R = 48, 44, 60, 26;   -- (polish r1) a taller bar for the glass controls, the spec's rounder panel

--[[ (hot-island, Onzozo's 12-12 screenshots: the Items page's tabs and bag chips, the Equipment panel's Close and Ammo slot
     under iOS's clock and Wi-Fi, the inner screen turned) the places iOS draws its status items over us: an exclusion
     zone for every page, sheet and popover. P.keepout is the layer's (xi_ui_float sets it each frame from F.keepout:
     { { x, y, w, h } } or nil). P.clear_of moves a panel off them: below the zone when the panel fits there whole (it
     stays at its edge), else to the zone's left, else below it, shorter. lim = { x0, y0, x1, y1 }: where it may go.
     So the title bar, the tabs, the chip rows and the scroll area are clear by construction: they are the panel's. ]]
P.keepout = nil;
P.KEEP_GAP = 6;
local function crosses(x, y, w, h, k) return x < k[1] + k[3] and x + w > k[1] and y < k[2] + k[4] and y + h > k[2]; end
function P.clear_of(x, y, w, h, keep, lim)
    keep = keep or P.keepout;
    if (not keep or not x or not w) then return x, y, w, h; end
    local g = P.KEEP_GAP;
    for _, k in ipairs(keep) do
        if (type(k) == 'table' and k[3] and crosses(x, y, w, h, k)) then
            local x0, y0, x1, y1 = (lim and lim[1]) or 0, (lim and lim[2]) or 0, (lim and lim[3]) or math.huge, (lim and lim[4]) or math.huge;
            local below = k[2] + k[4] + g;
            if (below + h <= y1) then y = math.max(y, below);   -- (whole below it: at its edge still)
            elseif (k[1] - g - w >= x0) then x = k[1] - g - w;   -- (beside it, as tall as it was)
            else y = math.max(y, below); h = math.max(0, math.min(h, y1 - y)); end   -- (no room beside: below, shorter)
        end
    end
    return x, y, w, h;
end

-- the one placement rule: a panel at the trailing side, from the safe top to the foot, as tall as its content
function P.rect(env, spec)
    if (spec.rect) then return spec.rect[1], spec.rect[2], spec.rect[3], spec.rect[4]; end   -- (a host that places it itself)
    local x, y, w, h = P.rect0(env, spec);
    local m = env.m or 8;
    return P.clear_of(x, y, w, h, env.keepout, { m, env.top or m, env.W - m, env.foot or (env.H - m) });
end
function P.rect0(env, spec)
    local W, H, m = env.W, env.H, env.m or 8;
    local land = W > H;
    local w;
    if (spec.width == 'hug' and spec.hug_w) then w = spec.hug_w;
    elseif (land) then w = math.max(300, math.min(420, W * 0.32));
    else w = math.max(280, math.min(W - 2 * m, W * (K.compact and 0.74 or 0.5))); end
    w = math.floor(math.min(w, W - 2 * m));
    local top, foot = env.top or m, env.foot or (H - m);
    local h = foot - top;
    if (spec.want_h) then
        local chrome = P.HEAD + (spec.tabs and P.TABS or 0) + (spec.actions and #spec.actions > 0 and P.FOOT or 0) + 8;
        h = math.max(160, math.min(h, spec.want_h + chrome));
    end
    local x = env.left and m or (W - m - w);
    return x, top, w, math.floor(h);
end

local function placeholder(dl, x, y, w, h)   -- loading: grey rows where the content will be
    local row = K.T and K.T.row or 44;
    local n = math.min(6, math.floor(h / row));
    for i = 0, n - 1 do
        local ry = y + i * row;
        K.rect(dl, x + 12, ry + 8, 28, 28, C.fill, 7);
        K.rect(dl, x + 50, ry + 15, (w - 80) * (0.75 - (i % 3) * 0.15), 12, C.fill, 6);
    end
end

function P.begin(dl, env, spec)
    local x, y, w, h = P.rect(env, spec);
    local a = spec.rect and 1 or K.appear('pg_' .. spec.id, true);
    x = x + math.floor((1 - a) * (w + (env.m or 8)) * (env.left and -1 or 1));
    local pg = { id = spec.id, x0 = x, y0 = y, w0 = w, h0 = h, spec = spec };
    P.last_rect = { x, y, w, h };   -- (fullui-map: where the last page sat, for the previews' finger checks)
    if (env.material) then env.material(dl, x, y, w, h, P.R); else K.rect(dl, x, y, w, h, C.surface, P.R); end
    if (env.claim) then env.claim('sheet', x, y, w, h); end

    -- 1 the title bar: Back (with a parent), the title, Close: always there, always in the same place
    -- (polish r1) iOS 26's bar: Back and Close as small glass controls (a capsule with the chevron and the parent's
    -- name, a 30 pt circle with the xmark), the title 17 semibold centred between them
    local zh = K.zone('##pg_head_' .. spec.id, x, y, w, P.HEAD);
    local cy = y + P.HEAD * 0.5 + 2;
    local bw = 0;
    if (spec.back) then
        local bs = 15;
        local bl = K.fit(spec.back, bs, w * 0.28, 'semibold');
        bw = K.tw(bl, bs, 'semibold') + 34;
        local bx = x + 8;
        local pressed = K.hit(zh, 'press', x, y, bw + 8, P.HEAD);
        K.rect(dl, bx, cy - 15, bw, 30, pressed and C.fill2 or C.fill, 15);
        K.glyph(dl, 'chevron_l', bx + 13, cy, 22, C.label, 2.4);   -- (hud review: the label's colour, as Close beside it; the tint read 3.1:1 here)
        K.text(dl, bx + 24, K.vc(cy - 15, 30, bs), bs, C.label, bl, 'semibold');
        if (K.hit(zh, 'tap', x, y, bw + 8, P.HEAD)) then pg.back = true; end
    end
    local cx = x + w - 23;
    local cpress = K.hit(zh, 'press', x + w - 48, y, 48, P.HEAD);
    K.circle(dl, cx, cy, 15, cpress and C.fill2 or C.fill, true);
    K.glyph(dl, 'xmark', cx, cy, 15, C.label, 2.2);
    if (K.hit(zh, 'tap', x + w - 48, y, 48, P.HEAD)) then pg.close = true; end
    do
        local ts = 17;
        local side = math.max(bw + 14, 46);
        local tl = K.fit(spec.title or '', ts, w - 2 * side, 'semibold');
        K.text_c(dl, x + side, K.vc(cy - 15, 30, ts), w - 2 * side, ts, C.label, tl, 'semibold');
    end
    local by, bh = y + P.HEAD, h - P.HEAD;

    -- 2 the optional tabs
    if (spec.tabs and #spec.tabs > 0) then
        local zt = K.zone('##pg_tabs_' .. spec.id, x, by, w, P.TABS);
        pg.tab = K.segmented(dl, zt, x + 12, by + 6, w - 24, 32, spec.tabs, spec.tab or 1);
        by, bh = by + P.TABS, bh - P.TABS;
    end

    -- 5 the optional action bar (made before the body: its buttons win over anything a page lets spill)
    local acts = spec.actions;
    if (acts and #acts > 0) then
        local fy = y + h - P.FOOT;
        local zf = K.zone('##pg_foot_' .. spec.id, x, fy, w, P.FOOT);
        K.hairline(dl, x, fy, x + w, C.sep);
        local bw = (w - 24 - (#acts - 1) * 8) / #acts;
        for i, act in ipairs(acts) do
            if (K.button(dl, zf, x + 12 + (i - 1) * (bw + 8), fy + 9, bw, 42, act.label, act.style or (i == 1 and 'filled' or 'gray'))) then
                pg.action = act.key;
            end
        end
        bh = bh - P.FOOT;
    end

    -- 3 + 4 the body: the page's, unless the frame is showing loading or empty
    pg.x, pg.y, pg.w, pg.h = x, by, w, bh - 6;
    if (spec.state == 'loading') then placeholder(dl, pg.x, pg.y, pg.w, pg.h);
    elseif (spec.state == 'empty') then
        local e = spec.empty or {};
        K.empty(dl, pg.x, pg.y, pg.w, pg.h, e.glyph, e.title or 'Nothing here', e.sub);
    elseif (spec.frame_only) then pg.ready = true;   -- (the host draws the body in its own child window)
    else
        pg.ready = true;
        K.clip(dl, pg.x, pg.y, pg.w, pg.h);
        pg.clipped = true;
    end
    return pg;
end

-- after the page's own zones: the catch-all (a touch on the page never reaches the game; a swipe to the side closes)
function P.finish(dl, pg)
    if (pg.clipped) then K.unclip(dl); pg.clipped = nil; end
    local z = K.zone('##pg_body_' .. pg.id, pg.x0, pg.y0, pg.w0, pg.h0);
    if (z.swipe == 'right' or z.swipe == 'left') then pg.close = true; K.haptic('light'); end
    return pg;
end

--[[ a sheet's chrome (the economy sheets, the job change): with env.page the one frame (title bar, Close) and the
     sheet's own zone under the title bar; without it the sheet's older look (grabber, title at the left).
     Returns the zone and the page (nil: the older look). P.sheet_end(dl, pg): true when Close was tapped. --]]
function P.sheet(dl, env, id, zone, title, x, y, w, h, fitw)
    local function mat(d, px, py, pw, ph, pr)
        local okT, Th = pcall(require, 'xi_ui_theme');
        if (okT and Th and Th.name and Th.name ~= 'dark' and Th.glass) then Th.glass(d, px, py, pw, ph, K.R.sheet, true);
        else env.material(d, px, py, pw, ph, K.R.sheet, 248); end
    end
    if (not env.page) then
        mat(dl, x, y, w, h);
        local z = K.zone(zone, x, y, w, h);
        K.grabber(dl, x + w * 0.5, y + 6);
        if (title) then K.text(dl, x + 18, y + 16, 18, C.label, K.fit(title, 18, fitw or (w - 36), 'semibold'), 'semibold'); end
        return z, nil;
    end
    local pg = P.begin(dl, { material = mat }, { id = id, title = title or '', rect = { x, y, w, h }, frame_only = true });
    return K.zone(zone, x, y + P.HEAD, w, h - P.HEAD), pg;
end
function P.sheet_end(dl, pg)
    if (not pg) then return false; end
    P.finish(dl, pg);
    return pg.close == true;
end

return P;
