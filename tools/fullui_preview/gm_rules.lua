-- gm_rules.lua (hotfix gm): the game-menu invariant, checked on what the REAL floating layer drew this frame. Shared by
-- run.lua's GM_CHECK (the v21/gm_ states) and check_gm_sweep.lua. Computed here from the game's window list itself
-- (not from F.game_keep), so a keep-off that never came on is caught:
--   * (hot-flap) NO cluster (xi_ui_gamemenu's Up / Down / OK / Back) in any state: the game's window is the host's game
--     menu session's (the Touch Controller);
--   * none of our pieces (the HUD's rects, the plate, the follow / target chips, the fan, Rest, the chat button, the
--     chat rows, the home capsule, the RoE tracker, the action bar, the bottom bar) on the game window, on the shown chat
--     window or on the cluster;
--   * (hotfix) the party list, the vitals, the target bar and the target pieces on none of the windows the game keeps up
--     with it (xi_ui_keep's rule from the window list: the social menu beside the Records of Eminence...).
-- R.check(Fl, GMn, scr, wins, mm, front, H) -> { error strings }; H: the layer's picture height (Fl's working H)
local R = {};
local function over(a, b) return a and b and a[3] and b[3] and a[1] < b[1] + b[3] - 0.5 and b[1] < a[1] + a[3] - 0.5 and a[2] < b[2] + b[4] - 0.5 and b[2] < a[2] + a[4] - 0.5; end
R.over = over;
local function short(n) return (tostring(n or ''):gsub('^menu%s+', ''):gsub('%s+$', '')); end
R.HUD = { titlewin = true, helpwind = true, netstat = true, buff = true, partywin = true, targetwi = true, logwindo = true };

-- a window of the game's menu layer on the screen, with its frame (4 round) and title (14 above)
function R.screen(w, mm, W, H)
    local mw, mh = mm.mw, mm.mh;
    local function sx(v) return (mm.x0 + (v / mw - mm.u0) / (mm.u1 - mm.u0) * (mm.x1 - mm.x0)) * W; end
    local function sy(v) return (mm.y0 + (v / mh - mm.v0) / (mm.v1 - mm.v0) * (mm.y1 - mm.y0)) * H; end
    local a, b, c, d = math.max(0, sx(w.x0 - 4)), math.max(0, sy(w.y0 - 14)), math.min(W, sx(w.x1 + 4)), math.min(H, sy(w.y1 + 4));
    return { a, b, c - a, d - b };
end

-- our pieces this frame: { name, rect }
function R.pieces(Fl)
    local out = {};
    for id, r in pairs(Fl.frame_rects or {}) do if (type(r) == 'table' and r[3] and type(id) == 'string') then out[#out + 1] = { id, r }; end end
    if (Fl.plate_rect) then out[#out + 1] = { 'plate', Fl.plate_rect }; end
    for _, c in ipairs((Fl.Follow and Fl.Follow.chips) or {}) do out[#out + 1] = { 'follow chip', c }; end
    for _, c in ipairs(Fl.chip_rects or {}) do out[#out + 1] = { 'target chip', c }; end
    for _, b in ipairs(Fl.fan_rects or {}) do local q = b.box; if (q) then out[#out + 1] = { 'fan', { q[1], q[2], q[3] - q[1], q[4] - q[2] } }; end end
    if (Fl.rest_rect) then out[#out + 1] = { 'Rest', Fl.rest_rect }; end
    if (Fl.chat_btn) then out[#out + 1] = { 'chat button', { Fl.chat_btn[1] - 18, Fl.chat_btn[2] - 18, 36, 36 } }; end
    local Lg = package.loaded['xi_ui_log'];
    for _, d in ipairs((Lg and Lg.drawn) or {}) do if (d.rect) then out[#out + 1] = { 'chat row', d.rect }; end end
    if (Fl.roetrack_rect) then out[#out + 1] = { 'RoE tracker', Fl.roetrack_rect }; end
    if (Fl.bar_rect and not Fl.home_hidden) then out[#out + 1] = { 'bottom bar', Fl.bar_rect }; end   -- (hotfix) Curated's bar
    if (Fl.home_rect_of and not Fl.home_hidden) then local hx, hy, hw, hh = Fl.home_rect_of(); if (hx and hw and hw > 0) then out[#out + 1] = { 'home', { hx, hy, hw, hh } }; end end
    return out;
end

function R.check(Fl, GMn, scr, wins, mm, front, H)
    local errs = {};
    local function err(s) errs[#errs + 1] = s; end
    local W = scr.W;
    H = H or scr.H;
    -- the game's window in front and what shows with it (the host's clip, modern.c r17j)
    local fw;
    for _, w in ipairs(wins or {}) do if (short(w.name) == front) then fw = w; end end
    local game = {};
    if (fw) then
        game[#game + 1] = { front, R.screen(fw, mm, W, H) };
        local x0, y0, x1, y1 = fw.x0 - 8, fw.y0 - 28, fw.x1 + 8, mm.mh;
        local left = (fw.x0 + fw.x1) * 0.5 < mm.mw * 0.5;
        if (left and x1 < mm.mw * 0.5) then x1 = mm.mw * 0.5; end
        if (not left and x0 > mm.mw * 0.5) then x0 = mm.mw * 0.5; end
        for _, w in ipairs(wins or {}) do
            local n = short(w.name);
            if (n == 'logwindo' and w.x0 < x1 and x0 < w.x1 and w.y0 < y1 and y0 < w.y1) then game[#game + 1] = { 'logwindo (shown)', R.screen(w, mm, W, H) }; end
        end
    end
    -- (hot-flap, Onzozo's 18:15 phone) the arrow / OK / Back cluster must not exist in any state: the game's window in front
    -- is the host's game menu session's (the Touch Controller comes up for it)
    if (Fl.gm_rect ~= nil) then err('a control cluster drawn with the game\'s ' .. front .. ' in front (it must not exist)'); end
    local C = nil;
    -- (hotfix) every window the game keeps up with it (the social menu beside the Records of Eminence...), as xi_ui_keep's
    -- rule computes it from the window list here: the party list, the vitals, the target bar and the target pieces off them
    local okKp, Kp = pcall(require, 'xi_ui_keep');
    local okGd, Gd = pcall(require, 'xi_ui_gmguard');
    local kept = {};
    if (okKp and fw) then
        local clip = okGd and Gd.clip({ fw.x0, fw.y0, fw.x1, fw.y1 }, mm.mw, mm.mh) or nil;
        kept = Kp.rects(wins, mm, W, H, { menu = true, clip = clip });
    end
    local KEEP_OFF = { party = true, vitals = true, plate = true, targets = true, nexttgt = true, ['target chip'] = true, ['next-target button'] = true };
    R.kept_n = (R.kept_n or 0);
    for _, p in ipairs(R.pieces(Fl)) do
        if (KEEP_OFF[p[1]]) then
            R.kept_n = R.kept_n + 1;
            for _, k in ipairs(kept) do
                if (over(p[2], k)) then err(('our %s (%d,%d %dx%d) on the game\'s kept %s (%d,%d %dx%d)'):format(p[1], p[2][1], p[2][2], p[2][3], p[2][4], tostring(k.name), k[1], k[2], k[3], k[4])); end
            end
        end
    end
    -- our pieces: off the game's window, what shows with it, and the cluster
    for _, p in ipairs(R.pieces(Fl)) do
        local r = p[2];
        for _, g in ipairs(game) do
            if (over(r, g[2])) then err(('our %s (%d,%d %dx%d) on the game\'s %s (%d,%d %dx%d)'):format(p[1], r[1], r[2], r[3], r[4], g[1], g[2][1], g[2][2], g[2][3], g[2][4])); end
        end
        if (over(r, C)) then err(('our %s (%d,%d %dx%d) on the cluster (%d,%d %dx%d)'):format(p[1], r[1], r[2], r[3], r[4], C[1], C[2], C[3], C[4])); end
    end
    return errs;
end

return R;
