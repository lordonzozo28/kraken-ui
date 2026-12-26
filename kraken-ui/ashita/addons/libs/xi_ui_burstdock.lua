--[[ xi_ui_burstdock.lua (hot-burst, Onzozo 11 Dec: "i love the magic burst pop up nodules but i think they need to be
smaller and move up to the action bar edge"): where the bands' magic burst nodules go while Full UI is on.

  The nodules are the bands' (xi_burst.lua in the phone's libs: half circles that rise out of the window xi_land's
  L.nodules gives, their centres on its foot, drawn while a skillchain on your target can be burst; a tap casts). With
  Full UI on, the band is not on the screen: its old place (the picture's foot, or the turned strip) is under the home
  capsule and the drawer. Here they sit on the TOP EDGE of Full UI's tray (the band's row, xi_ui_float's board: the
  actions Onzozo taps from), rising out of it, about 70% of their old size and never under 44 points across (a nodule is a
  tap target), never over the cluster, the vitals, the chat controls, the fan, the chips or iOS's status items.

  Full UI's side (a different addon, a different Lua state from the bands):
    BD.update(F, W, H)   once a frame, after the HUD is drawn (xi_ui_float F.draw): F.nodule_win = { x, y, w, h, r }
                         in points (nil: no tray up), told to every addon as the plugin event 'xi_nodules'
                         ("x y w h r W H", or "off") when it changes and once a second
  The bands' side (xi_band.lua installs it into xi_land's table, as xi_strip):
    BD.install(XL)       XL.nodules(dw, dh, phone) -> Full UI's window in the picture's units while it is fresh (told in
                         the last 2.5 s), xi_land's own otherwise (Full UI off: nothing changed)
  The maths alone (the previews and the checks): BD.place(tray, W, H, land, avoid, M) and BD.r_old(W, H, land). --]]
local BD = {};

BD.EVENT = 'xi_nodules';
BD.TAP = 44;          -- a nodule's width at least (2 r), and the window's height at least
BD.SCALE = 0.7;       -- of the old radius
BD.FRESH = 2.5;       -- seconds a told window holds
BD.GAP = 4;           -- clear of what it keeps off

-- the radius the nodules had (xi_land L.nodules, the phone's libs, 12-05), in the picture's points: upright r = 25 k,
-- k = max(1, W / 466); turned (layout B's strip) r = 15 min(W / 678, H / 466)
function BD.r_old(W, H, land)
    if (land) then return 15 * math.min(W / 678, H / 466); end
    return 25 * math.max(1, W / 466);
end

local function over(a, b) return a[1] < b[1] + b[3] and b[1] < a[1] + a[3] and a[2] < b[2] + b[4] and b[2] < a[2] + a[4]; end
BD.over = over;

-- the window over the tray's top edge: x, y, w, h, r (nil: no room). tray = { x, y, w, h } (points); avoid: rects it
-- keeps off; M: the side margin. Its foot is the tray's top (the nodules' centres there: only their upper halves show,
-- rising out of it); as wide as the tray, at least six nodules' room, centred on it; cut short of anything in its band.
function BD.place(tray, W, H, land, avoid, M)
    if (tray == nil or tray[3] == nil or tray[3] <= 0) then return nil; end
    M = M or 8;
    local r = math.max(BD.TAP * 0.5, math.floor(BD.r_old(W, H, land) * BD.SCALE + 0.5));
    local h = math.max(BD.TAP, r + 8);
    local y = tray[2] - h;
    local cx = tray[1] + tray[3] * 0.5;
    local want = math.max(tray[3], math.ceil(14 * r));
    local x0 = math.max(M, cx - want * 0.5);
    local x1 = math.min(W - M, cx + want * 0.5);
    -- keep off: a rect in the window's rows cuts the side it is on (left of the tray's middle: the window starts after
    -- it; right: it ends before it); one across the middle leaves no room
    for _, a in ipairs(avoid or {}) do
        if (a and a[3] and a[4] and a[2] < y + h and a[2] + a[4] > y and a[1] < x1 and a[1] + a[3] > x0) then
            local ac = a[1] + a[3] * 0.5;
            if (a[1] + a[3] <= cx) or (ac < cx and a[1] + a[3] - cx < cx - a[1]) then x0 = math.max(x0, a[1] + a[3] + BD.GAP);
            else x1 = math.min(x1, a[1] - BD.GAP); end
        end
    end
    if (x1 - x0 < 2 * (2 * r + 6)) then return nil; end   -- (room for two at least)
    return math.floor(x0), math.floor(y), math.floor(x1 - x0), math.floor(h), r;
end

-- what the nodules keep off on Full UI's layer this frame (F's last-drawn rects)
function BD.avoid_of(F)
    local av = {};
    local function add(r) if (type(r) == 'table' and r[3] and r[4]) then av[#av + 1] = r; end end
    for id, r in pairs(F.frame_rects or {}) do
        if (id ~= 'job' and id ~= 'chat' and id ~= 'combat_stack' and id ~= 'logsplit' and id ~= 'follow' and id ~= 'moments' and id ~= 'cast') then add(r); end   -- (hot-stacks: the cast bar stands above the nodules)
    end
    add(F.cluster_rect); add(F.plate_rect); add(F.rest_rect); add(F.pad_handle); add(F.capsule_rect);
    for _, b in ipairs(F.fan_rects or {}) do add(b); end
    for _, c in ipairs(F.chip_rects or {}) do add(c); end
    for _, k in ipairs(F.keepout or {}) do add(k); end
    if (F.PetBar) then add(F.PetBar.rect); end
    local Lg = F.Log;
    if (Lg) then for _, r in ipairs(Lg.controls or {}) do add(r); end end   -- the chat drawer's tab and the feather
    if (F.home_rect_of) then local ok, x, y, w, h = pcall(F.home_rect_of); if (ok and x) then add({ x, y, w, h }); end end
    return av;
end

BD.sent, BD.sent_at = nil, -1e9;
local function tell(s, now)
    if (s == BD.sent and now - BD.sent_at < 1) then return; end
    BD.sent, BD.sent_at = s, now;
    if (xi and xi.addons and xi.addons.send) then pcall(xi.addons.send, 'ashita.plugin_event:' .. BD.EVENT, s); end
end

-- Full UI, once a frame after the HUD: the tray's top edge
function BD.update(F, W, H, M)
    local tray = F.frame_rects and F.frame_rects.job;
    local now = (xi and xi.clock and xi.clock()) or os.clock();
    F.nodule_win = nil;
    if (tray and not F.pop and not F.band_full and F.drawer ~= nil) then
        local x, y, w, h, r = BD.place(tray, W, H, F.land, BD.avoid_of(F), M or 8);
        if (x) then F.nodule_win = { x, y, w, h, r }; end
    end
    local n = F.nodule_win;
    tell(n and ('%d %d %d %d %d %d %d'):format(n[1], n[2], n[3], n[4], n[5], W, H) or 'off', now);
end

-- the bands: the told window, read
BD.got, BD.got_at = nil, -1e9;
function BD.take(s, now)
    local x, y, w, h, r, W, H = tostring(s or ''):match('^(%-?%d+) (%-?%d+) (%d+) (%d+) (%d+) (%d+) (%d+)$');
    if (x) then BD.got = { tonumber(x), tonumber(y), tonumber(w), tonumber(h), tonumber(r), tonumber(W), tonumber(H) };
    else BD.got = nil; end
    BD.got_at = now or os.clock();
end
-- the window in the picture's units (dw, dh: its DisplaySize), or nil (none told, stale, or Full UI said off)
function BD.window(dw, dh, now)
    local g = BD.got;
    if (g == nil or (now or os.clock()) - BD.got_at > BD.FRESH or g[6] <= 0) then return nil; end
    local s = dw / g[6];
    return math.floor(g[1] * s), math.floor(g[2] * s), math.floor(g[3] * s), math.floor(g[4] * s), g[5] * s / 25;
end

function BD.install(XL)
    if (type(XL) ~= 'table' or XL.__burstdock ~= nil) then return XL; end
    local own = XL.nodules;
    XL.__burstdock = own;
    XL.nodules = function (dw, dh, phone)
        if (phone ~= false) then
            local x, y, w, h, k = BD.window(dw, dh);
            if (x) then return x, y, w, h, k; end
        end
        if (own) then return own(dw, dh, phone); end
    end
    if (ashita and ashita.events and ashita.events.register) then
        pcall(ashita.events.register, 'plugin_event', 'xi_burstdock', function (e)
            if (e and e.name == BD.EVENT) then BD.take(e.data, os.clock()); end
        end);
    end
    return XL;
end

return BD;
