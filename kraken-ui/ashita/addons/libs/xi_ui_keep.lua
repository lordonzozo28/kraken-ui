--[[ xi_ui_keep.lua (fixes 12-11b) - the game's own windows are never under a piece of ours.

Onzozo's trade, in pictures: our HP / MP / TP capsule over the trade window's title, a player's name chip over its item list,
the Rest pill, the tray handle and the round chat buttons over the game's own chat window ("Say"). One rule in one
place: each frame the screen rects the game's windows hold (Kp.rects), and every piece of ours either keeps off them
or is not drawn while they are up.

  Kp.rects(wins, mm, W, H, opts) -> { { x, y, w, h, name = }... } : wins = xi.ui.windows() (the game's open windows, its
      menu layer's pixels: x0, y0, x1, y1, name, front), mm = xi.ui.menu_map(). opts.menu: a game window is in front and
      left to the game (the cluster is up): every open window that is not the HUD counts (the trade window, its item
      list, its gil box, the item's card); opts.log: the game's own chat window is switched on (Customize: Chat window):
      its window counts always. Each window's frame with its title bar (14 px above, 4 round), as the host clips it
      opts.clip (hotfix gm, menu-layer pixels): the part of the game's layer the host lets through with a window in front
      (xi_ui_gmguard Gd.clip): the HUD windows in it count, as much of each as shows; opts.extra: screen rects kept as
      they are (the game-menu cluster's place: every piece of ours yields to it)
  Kp.hits(r, keep) -> the first keep rect r overlaps, or nil
  Kp.foot(foot, keep, x0, x1) -> a foot above any kept rect under it in the column x0 .. x1 (the bottom row lifted over
      the game's chat window)
  Kp.HUD: the windows that are the game's HUD, not a window the player drives (never kept for opts.menu) ]]
local Kp = {};

Kp.HUD = { titlewin = true, helpwind = true, netstat = true, buff = true, partywin = true, targetwi = true, logwindo = true,
    inline = true, party2 = true, party3 = true, mapwindo = true, compass = true, comyn = true, resynus = true,
    gaugewin = true, casttime = true };   -- (fix2, Onzozo's 14:12 phone: the gauge and the cast bar are HUD too: never in front, never kept)

local function short(name)
    local s = tostring(name or ''):gsub('^menu%s+', ''):gsub('%s+$', '');
    return s;
end
Kp.short = short;

local function over(a, b) return a[1] < b[1] + b[3] and b[1] < a[1] + a[3] and a[2] < b[2] + b[4] and b[2] < a[2] + a[4]; end
Kp.over = over;

function Kp.rects(wins, mm, W, H, opts)
    local out = {};
    if (type(wins) ~= 'table' or type(mm) ~= 'table') then return out; end
    local mw, mh = tonumber(mm.mw) or 0, tonumber(mm.mh) or 0;
    local du, dv = (mm.u1 or 1) - (mm.u0 or 0), (mm.v1 or 1) - (mm.v0 or 0);
    if (mw <= 0 or mh <= 0 or du <= 0 or dv <= 0) then return out; end
    local function sx(px) return ((mm.x0 or 0) + (px / mw - (mm.u0 or 0)) / du * ((mm.x1 or 1) - (mm.x0 or 0))) * W; end
    local function sy(py) return ((mm.y0 or 0) + (py / mh - (mm.v0 or 0)) / dv * ((mm.y1 or 1) - (mm.y0 or 0))) * H; end
    opts = opts or {};
    for _, w in ipairs(wins) do
        local n = short(w.name);
        local keep = (n == 'logwindo' and opts.log) or (n == 'partywin' and opts.party) or (n == 'targetwi' and opts.target) or (n == 'buff' and opts.buffs)
            or (opts.menu and not Kp.HUD[n] and n ~= '') or (opts.front ~= nil and n == opts.front);   -- (fix2) the window in front, always   -- (12-11d) the game's party list, target bar and status icons when switched on
        local x0, y0, x1, y1 = tonumber(w.x0), tonumber(w.y0), tonumber(w.x1), tonumber(w.y1);
        -- (fix2: the chat window only - no other HUD window ever hides a piece of ours)
        -- (hotfix gm) a HUD window the host lets through with the window in front (opts.clip, xi_ui_gmguard Gd.clip: the
        -- game's chat window under the Records of Eminence): kept, the part of it that shows
        local cl = opts.clip;
        if (not keep and cl and n == 'logwindo' and x0 and y0 and x1 and y1 and x0 < cl[3] and cl[1] < x1 and y0 < cl[4] and cl[2] < y1) then
            keep = true;
            x0, y0, x1, y1 = math.max(x0, cl[1] + 4), math.max(y0, cl[2] + 14), math.min(x1, cl[3] - 4), math.min(y1, cl[4] - 4);
        end
        if (keep and x0 and y0 and x1 and y1 and x1 > x0 and y1 > y0) then
            local a, b = sx(x0 - 4), sy(y0 - 14);
            local c, d = sx(x1 + 4), sy(y1 + 4);
            a, b, c, d = math.max(0, a), math.max(0, b), math.min(W, c), math.min(H, d);
            if (c - a >= 8 and d - b >= 8) then out[#out + 1] = { a, b, c - a, d - b, name = n }; end
        end
    end
    for _, r in ipairs(opts.extra or {}) do if (r and r[3]) then out[#out + 1] = r; end end   -- (hotfix gm) the cluster's own place
    return out;
end

function Kp.hits(r, keep)
    if (not r or not r[3]) then return nil; end
    for _, k in ipairs(keep or {}) do if (over(r, k)) then return k; end end
    return nil;
end

function Kp.foot(foot, keep, x0, x1)
    local f = foot;
    for _, k in ipairs(keep or {}) do
        if (k[1] < x1 and k[1] + k[3] > x0 and k[2] < f and k[2] + k[4] > f - 40) then f = math.min(f, k[2] - 8); end
    end
    return f;
end

return Kp;
