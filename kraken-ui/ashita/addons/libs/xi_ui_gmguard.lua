--[[ xi_ui_gmguard.lua (hotfix gm, Onzozo's 12-11e phone: the Records of Eminence window, quest00 then quest01, came up with
no Up / Down / OK / Back cluster, our HP / MP / TP capsule, a status chip and the "<" on its title bar, and our tray, Rest
and bar over the game's chat window) - one rule, decided once a frame in one place:

    a window the game draws and takes the cursor in is in front  =>  the control cluster is up beside it, and nothing
    of ours is on it (its frame and title), on what the host shows with it (its chat window), or on the cluster.

The cluster used to wait for the window's rows (xi.ui.items() with #t > 0): a window whose rows Full UI could not read
(quest01: 0 rows) had none, and the keep-off (xi_ui_keep's opts.menu, "the cluster is up") never came on either.

  Gd.decide(s) -> nil | { short =, why =, rows =, win = { x0, y0, x1, y1 } (menu-layer pixels) | nil }
      s = { items = xi.ui.items(), front = the host's front name, shown = / shown_name = xi.ui.game_shown(),
            wins = xi.ui.windows(), failed = a failed release on the front window, busy = the menu driver mid-walk,
            ours = function (short) -> true when a page / sheet / card of ours has the window }
      In order: the host leaves the window to the game (items.game_draws, any number of rows, 0 too); a release that
      failed (the window left to the game); the host says the game's own window is shown ('raw'); the game's window
      list has a window in front that is not the HUD, not ours and not a step of the menu driver's walk.
  Gd.clip(win, mw, mh) -> { x0, y0, x1, y1 }: what the host lets through of the game's layer while it leaves a window
      to the game (host/modern.c, r17j g_fu_pass_clip): the window and its title, down to the layer's foot, at least
      half the width on its side; the game's chat window (logwindo) under a left-hand window shows through it.
  Gd.stale(open_t, since) -> true: a page of ours opened before the window came to front (0.5 s grace: a page a
      flow opens with the window, the trade's picker, stays) - put away. ]]
local Gd = {};
local okK, Kp = pcall(require, 'xi_ui_keep');
Gd.HUD = (okK and type(Kp) == 'table' and Kp.HUD) or {};
Gd.GRACE = 0.5;
-- (fix2, Onzozo's 14:12 phone) the windows that never take the cursor (the HUD the host lists under "hud windows:"): never in
-- front, by any way in (the host's game_draws included), never the cluster
Gd.NEVER = { logwindo = true, buff = true, helpwind = true, titlewin = true, partywin = true, netstat = true, targetwi = true,
    gaugewin = true, casttime = true, party2 = true, party3 = true };

local function short(name)
    local s = tostring(name or ''):gsub('^menu%s+', ''):gsub('%s+$', '');
    return s;
end
Gd.short = short;

local function rect_of(wins, n)
    local hit;
    for _, w in ipairs(type(wins) == 'table' and wins or {}) do
        if (type(w) == 'table' and short(w.name) == n and tonumber(w.x0) and tonumber(w.y1)) then
            if (w.front or hit == nil) then hit = { tonumber(w.x0), tonumber(w.y0), tonumber(w.x1), tonumber(w.y1) }; end
        end
    end
    return hit;
end
Gd.rect_of = rect_of;

function Gd.decide(s)
    s = s or {};
    local t = s.items;
    local ours = s.ours or function () return false; end
    local function out(n, why) return { short = n, why = why, rows = (type(t) == 'table' and short(t.name) == n) and #t or 0, win = rect_of(s.wins, n) }; end
    -- (fix2, Onzozo's 14:12 phone: "logwindo in front ... the cluster", "buff (36 rows) in front ... the cluster") a HUD
    -- window never takes the cursor: never in front, by any of the ways in
    if (type(t) == 'table' and t.game_draws == true) then
        local n = short(t.name);
        if (n ~= '' and n ~= 'inline' and not Gd.NEVER[n]) then return out(n, 'game_draws'); end
    end
    local fn = short(s.front);
    if (s.failed and fn ~= '' and fn ~= 'inline' and not Gd.NEVER[fn]) then return out(fn, 'release'); end
    if (s.shown == 'raw') then
        local n = short(s.shown_name);
        if (n ~= '' and n ~= 'inline' and not Gd.HUD[n] and not ours(n)) then return out(n, 'game_shown'); end
    end
    if (not s.busy) then
        for _, w in ipairs(type(s.wins) == 'table' and s.wins or {}) do
            local n = type(w) == 'table' and w.front and short(w.name) or '';
            if (n ~= '' and n ~= 'inline' and not Gd.HUD[n] and n == fn and not ours(n)) then return out(n, 'windows'); end
        end
    end
    return nil;
end

function Gd.clip(win, mw, mh)
    if (not win or not mw or not mh or mw <= 0 or mh <= 0) then return nil; end
    local x0, y0, x1, y1 = win[1] - 8, win[2] - 28, win[3] + 8, mh;
    local left = (win[1] + win[3]) * 0.5 < mw * 0.5;
    if (left and x1 < mw * 0.5) then x1 = mw * 0.5; end
    if (not left and x0 > mw * 0.5) then x0 = mw * 0.5; end
    return { math.max(0, x0), math.max(0, y0), math.min(mw, x1), y1 };
end

function Gd.stale(open_t, since)
    return open_t ~= nil and since ~= nil and open_t < since - Gd.GRACE;
end

return Gd;
