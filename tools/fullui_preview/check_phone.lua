-- check_phone.lua (hot-gate, the phone reality): the six-zone plan, piece by piece, on five states built from the
-- phone's own log lines and Onzozo's real saved settings (phone_states.lua; fixtures/phone_*.log, fixtures/phone_rinna.lua),
-- on the REAL floating layer (run.lua's fake game, as check_scen). Three kits passed the preview on 12-11 and broke on
-- the phone: the mock's open windows and settings were not the phone's. These are.
--   zones: own HP/MP/TP top-left, the party list under it on the left, nothing of ours under the status-bar / side insets;
--   the target bar top-centre when targeted, cleared when the target is dead; the action bar shown, directly above the
--   bottom bar; the bottom bar bottom-centre; the right edge one owner (targets / attack engaged with no window in front;
--   the cluster ONLY for a real interactive game window: never for a HUD window, never playermo); the chat tab and
--   stacks bottom-left, nothing of ours in the central 50% box; no duplicates (no compass / satchel on the fan when the
--   bar has Menu and Items); Rest / Run / Mount hidden engaged; the pad open turned: nothing of ours above 35% from the
--   bottom but the top HUD pieces. (c) no cluster, no bar movement, no stale keep-off over 600 frames; (d) the Game
--   menu row: xi.ui.game_menu never called, menuwind asked, the target unchanged; (e) the cluster beside quest01,
--   nothing of ours on it.
-- One line a failure: "FAIL <state> <shape> <zone>: <piece> ...". PHONE_PICS=<dir>: each state x shape's recording
-- (<state>_<shape>.json, for render_phone.py) and its checklist (<state>_<shape>.txt: each zone PASS / FAIL, found).
--   build/luajit -joff tools/fullui_preview/check_phone.lua [kraken-ui/ashita]
local STAGE = arg and arg[1] or 'kraken-ui/ashita';
local HERE = (arg and arg[0] or ''):match('^(.*)/') or 'tools/fullui_preview';
local f = assert(io.open(HERE .. '/run.lua', 'rb'));
local src = f:read('*a'); f:close();
local cut = src:find('\n%-+ scenarios\nlocal SC0');
assert(cut, 'check_phone: run.lua has no scenarios marker to cut at');
PHONE_HERE = HERE;
local body = [==[
ERRORS = {};
local PS = dofile(PHONE_HERE .. '/phone_states.lua');
local PICS = os.getenv('PHONE_PICS');
if (PICS) then os.execute("mkdir -p '" .. PICS .. "'"); end
local bad, checks = 0, 0;
local fails = {};
local function over(a, b) return a and b and a[3] and b[3] and a[1] < b[1] + b[3] - 0.5 and b[1] < a[1] + a[3] - 0.5 and a[2] < b[2] + b[4] - 0.5 and b[2] < a[2] + a[4] - 0.5; end
local function rs(r) return r and r[3] and ('%d,%d %dx%d'):format(r[1], r[2], r[3], r[4]) or '-'; end
xi.log = function () end;
local Fl = require('xi_ui_float');
local G = require('xi_ui_game');
local GMn = require('xi_ui_gamemenu');
local Menu = require('xi_ui_menu');
local Gd = require('xi_ui_gmguard');
-- the host's Game menu call, recorded (the plan: never called from the Menu card; menuwind asked by name instead)
local GAME_MENU_CALLS = 0;
xi.ui.game_menu = function () GAME_MENU_CALLS = GAME_MENU_CALLS + 1; return true; end
xi.ui.menu_map = function () return { x0 = 0, y0 = 0, x1 = 1, y1 = 1, u0 = 0, v0 = 0, u1 = 1, v1 = 1, mw = PS.MW, mh = PS.MH, seen = true }; end
-- Onzozo's settings, where fullui's own load_for reads them; a name not loaded yet so load_for runs (and its migrations)
local ROOT = (os.getenv('TMPDIR') or '/tmp/') .. '/fullui_phone_' .. tostring(os.time()) .. '/';
xi.info.root = ROOT;
PS.install_settings(ROOT, 'Rinna');
local ME = MOCK.members[0];
local SAVED = {}; for i = 0, 5 do SAVED[i] = MOCK.members[i]; end
local SAVED_MOBS = {}; for k, v in pairs(MOCK.mobs) do SAVED_MOBS[k] = v; end
-- the phone's pad drawer: its top at 499 turned (the log's canvas 951x497 = the drawer's top - 2); run.lua's port of
-- touch.c puts it at 511 (R capped at 56). On the phone's screen only, the phone's number (docs/phone-reality.md)
do
    local port = drawer_layout;
    drawer_layout = function (scr, open)
        local D, L, av = port(scr, open);
        if (scr.phone and D and D.open) then
            local dy = 499 - D.y;
            D.y, D.h = 499, D.h - dy;
            for _, a in ipairs(av) do if (a[2] > 300) then a[2] = a[2] + dy; a[4] = scr.H - a[2]; end end
        end
        return D, L, av;
    end
end

-- a state's result: per zone { zone, ok, found }
local R;
local function zone(z, c, found)
    checks = checks + 1;
    R.z[#R.z + 1] = { z, c and true or false, found or '' };
    if (not c) then bad = bad + 1; fails[#fails + 1] = ('FAIL %s %s %s: %s'):format(R.state, R.shape, z, found or ''); end
end

-- every piece of ours drawn this frame: { id, rect, top = a top HUD piece }
local function pieces()
    local t = {};
    for id, r in pairs(Fl.frame_rects or {}) do if (type(r) == 'table' and r[3] and type(id) == 'string' and id ~= 'follow') then t[#t + 1] = { id, r }; end end
    if (Fl.plate_rect) then t[#t + 1] = { 'target bar', Fl.plate_rect }; end
    if (Fl.bar_rect) then t[#t + 1] = { 'bottom bar', Fl.bar_rect }; end   -- (fix2: never drawn now; kept so a bar would show)
    if (Fl.side_rect) then t[#t + 1] = { 'side pair', Fl.side_rect }; end   -- (fix2, Onzozo 19:18Z) Kraken + Game menu
    if (Fl.side_card_rect) then t[#t + 1] = { 'side card', Fl.side_card_rect }; end
    if (Fl.gm_on() and GMn.last) then t[#t + 1] = { 'cluster', GMn.last.rect }; end
    for _, fr in ipairs(Fl.fan_rects or {}) do t[#t + 1] = { 'fan ' .. tostring(fr[5]), fr }; end
    if (Fl.rest_rect and not Fl.bar_rect) then t[#t + 1] = { 'rest', Fl.rest_rect }; end
    local Lg = package.loaded['xi_ui_log'];
    if (type(Lg) == 'table' and type(Lg.grip) == 'table' and Lg.grip[3]) then t[#t + 1] = { 'chat tab', Lg.grip }; end
    return t;
end
local TOP = { vitals = true, party = true, buffs = true, ['target bar'] = true, cast = true };
local function get(t, id) for _, p in ipairs(t) do if (p[1] == id) then return p[2]; end end end

local function run_frames(scr, n, sc)
    local cmds, g;
    for _ = 1, n or 4 do cmds, g = frame_float(scr, sc); end
    return cmds, g;
end
local SC = { name = 'check_phone', real_band = true, drawer_model = true, float = true };

local function front_short() return Gd.short(REG.front or ''); end
local function real_window(name) return name ~= '' and not PS.HUD[name]; end

-- (hot-edges) the display's rounded corner (Fl.CORNER_R), a piece's own corners square (the worst case) but a pill's
-- (the vitals: its height's half): a corner of the piece outside the display's round -> which corner
local ROUNDED = { vitals = 20 };
function corner_cut(r, W, Hs, id)
    local R = Fl.CORNER_R or 48;
    local rr = ROUNDED[id or ''] or 0;
    for _, c in ipairs({ { r[1], r[2], R, R, 'top-left' }, { r[1] + r[3], r[2], W - R, R, 'top-right' },
        { r[1], r[2] + r[4], R, Hs - R, 'bottom-left' }, { r[1] + r[3], r[2] + r[4], W - R, Hs - R, 'bottom-right' } }) do
        local cx = c[1] + ((c[1] < W * 0.5) and rr or -rr) * 0.29;
        local cy = c[2] + ((c[2] < Hs * 0.5) and rr or -rr) * 0.29;
        local inx = (c[3] == R) and cx < R or (c[3] ~= R and cx > c[3]);
        local iny = (c[4] == R) and cy < R or (c[4] ~= R and cy > c[4]);
        if (inx and iny and math.sqrt((cx - c[3]) ^ 2 + (cy - c[4]) ^ 2) > R + 0.5) then return c[5]; end
    end
    return nil;
end
-- (hot-edges, Onzozo's 17:51 screenshot) each zone at its own edge, by that edge's own inset (sides(scr): the phone's
-- measured; the right's status column is no inset below the column), no label cut
function edges(st, scr, P, W, Hs, H)
    local sl = (Fl.SIDE_L or 0);
    local sr = (Fl.SIDE_R or 0);
    local K = package.loaded['xi_ui_ios'];
    local Sd = require('xi_ui_side');
    local function edge_ok(name, r, d, lim, need)
        if (r == nil) then if (need) then zone(name, false, 'not drawn'); end return; end
        zone(name, d <= lim + 0.5 and d >= 0, ('%s, %d pt from its edge (at most %d)'):format(rs(r), d, lim));
    end
    local v = get(P, 'vitals');
    edge_ok('edges: HP/MP/TP capsule at the top-left', v, v and v[1] or 0, (scr.land and sl or 8) + 12, scr.land);
    if (v) then zone('edges: the capsule at the top', v[2] <= (Fl.TOP or 0) + 12 + (scr.sy or 0), 'capsule ' .. rs(v)); end
    local tab = get(P, 'chat tab');
    edge_ok('edges: chat tab at the left edge', tab, tab and tab[1] or 0, (scr.land and sl or 8) + 14, true);
    local Lg = package.loaded['xi_ui_log'];
    if (tab and Lg and Lg.slash) then zone('edges: the feather beside the tab', Lg.slash[1] - Lg.slash[3] - (tab[1] + tab[3]) <= 12, 'feather at ' .. Lg.slash[1] .. ', tab ' .. rs(tab)); end
    local nt = get(P, 'nexttgt');
    edge_ok('edges: nearby-enemies chevron at the right edge', nt, nt and (W - nt[1] - nt[3]) or 0, (scr.land and sr or 0) + 10, scr.land);
    local sp = get(P, 'side pair');
    edge_ok('edges: Kraken + Game at the bottom-right', sp, sp and (W - sp[1] - sp[3]) or 0, (scr.land and sr or 8) + 14, true);
    -- labels: each inside its slot
    local cut = {};
    if (K and K.tw) then
        local slot = Sd.D + 12;
        for _, l in ipairs({ Sd.BRAND, Sd.GAME_LABEL }) do local tw = K.tw(l, 11, 'semibold'); if (tw > slot) then cut[#cut + 1] = ('%s %d > %d'):format(l, tw, slot); end end
        if (v) then
            local cw = (v[3] - 2 * 16 - 2 * 8) / 3;
            local me = (F.ctx or Fl.ctx or {}).party and (F.ctx or Fl.ctx).party[1] or {};
            for _, c in ipairs({ { 'HP', me.hp }, { 'MP', me.mp }, { 'TP', me.tp } }) do
                local need = K.tw(c[1], 10, 'semibold') + 4 + K.tw(tostring(c[2] or 0), 13, 'semibold');
                if (need > cw) then cut[#cut + 1] = ('%s %d > %d'):format(c[1], need, cw); end
            end
        end
    end
    zone('edges: no label cut (each label inside its slot)', #cut == 0, #cut == 0 and ('Kraken / ' .. Sd.GAME_LABEL .. ' / HP MP TP fit') or table.concat(cut, '; '));
    -- the tray's paging control gone; its pages a tap away (the Kraken card's Next tray page)
    local Dk = require('xi_ui_dock');
    zone('edges: no paging control on the tray', Dk.page_dots == nil, 'page dots ' .. tostring(Dk.page_dots));
    local rows = Fl.side_rows(F.ctx or Fl.ctx, 'idle');
    local has = {};
    for _, r in ipairs(rows) do has[r.key] = true; end
    zone('edges: the tray\'s pages by a tap (Kraken: Next tray page, All actions)', has['tray:next'] and has['tray:open'], 'rows tray:next ' .. tostring(has['tray:next']) .. ', tray:open ' .. tostring(has['tray:open']));
    if (has['tray:next']) then
        local b0 = Dk.book(F.ctx or Fl.ctx).cur;
        Fl.side_do(F.ctx or Fl.ctx, 'tray:next');
        local b1 = Dk.book(F.ctx or Fl.ctx).cur;
        zone('edges: Next tray page turns the page', b1 ~= b0, b0 .. ' -> ' .. b1);
        Dk.page_go(F.ctx or Fl.ctx, b0);
    end
    if (st.tray_rows) then zone('edges: the tray on its ' .. st.tray_rows .. '-row page', (Dk.tray_rows or 1) == st.tray_rows, 'rows ' .. tostring(Dk.tray_rows)); end
end

-- the zones every state checks, on this frame
local function plan(st, scr)
    local P = pieces();
    local standin = not scr.phone and st.id == 'e';   -- (e) portrait: the turned log's rects mapped on, a stand-in
    local W, Hs = scr.W, Fl.H_full or scr.H;
    local H = Fl.pad_top or Hs;
    -- the canvas, as the phone logged it
    if (st.canvas) then zone('canvas', W == st.canvas[1] and math.abs(H - st.canvas[2]) <= 1, ('the layer %dx%d (the phone: %dx%d)'):format(W, H, st.canvas[1], st.canvas[2])); end
    -- HP / MP / TP top-left; the party list under it on the left
    local v, pa = get(P, 'vitals'), get(P, 'party');
    -- (fix2) a real window in front whose place (its title's room above it, as Full UI keeps it: xi_ui_keep) reaches
    -- over the vitals' place: the vitals give way to it while it is up (never drawn on the window in front; check_scen
    -- and check_gm_sweep hold that), the menus left open under it never hide them
    local gave = real_window(front_short()) and v == nil and Fl.kept('vitals') and Fl.gm_front ~= nil;
    zone('top-left: own HP/MP/TP', gave or (v ~= nil and v[1] < W * 0.3 and v[2] < H * 0.2), 'vitals at ' .. rs(v) .. (gave and ' (gave way to the stand-in window)' or ''));
    if ((st.party or 1) > 1) then
        zone('left: party list under the vitals', pa ~= nil and v ~= nil and pa[1] + pa[3] * 0.5 < W * 0.3 and pa[2] >= v[2] + v[4] - 1, 'party at ' .. rs(pa) .. ', vitals ' .. rs(v));
    end
    -- the status-bar area and the turned side insets (the island's side and the right's)
    -- (hot-edges) each side's own inset (the phone's measured: none left, the right's 84 pt is iOS's status column,
    -- kept as the column itself: Fl.keepout) and the display's rounded corners
    local sl, sr = F_sides(scr);
    local bands = scr.land and {} or { { 0, 0, W, scr.sy or 0 } };
    -- (the cover turned, not strict: the polish's corners above and below the island are ours; the island's stretch kept)
    local strict = Fl.strict_inset();
    local isl = { (Hs - (Fl.ISLAND_H or 150)) * 0.5, Fl.ISLAND_H or 150 };
    if (scr.land and sl > 0 and (Fl.SIDE_L or 0) > 0 and (strict or Fl.island ~= 'right')) then bands[#bands + 1] = strict and { 0, 0, sl, Hs } or { 0, isl[1], sl, isl[2] }; end
    if (scr.land and sr > 0 and (Fl.SIDE_R or 0) > 0 and (strict or Fl.island ~= 'left')) then bands[#bands + 1] = strict and { W - sr, 0, sr, Hs } or { W - sr, isl[1], sr, isl[2] }; end
    for _, k in ipairs(Fl.keepout or {}) do if (type(k) == 'table' and k[3]) then bands[#bands + 1] = k; end end
    local under = {};
    for _, p in ipairs(P) do for _, b in ipairs(bands) do if (over(p[2], b)) then under[#under + 1] = p[1] .. ' ' .. rs(p[2]); break; end end end
    zone('status bar / side insets: nothing of ours', #under == 0, #under == 0 and 'clear' or table.concat(under, '; '));
    if (scr.land) then
        local cut = {};
        for _, p in ipairs(P) do local c = corner_cut(p[2], W, Hs, p[1]); if (c) then cut[#cut + 1] = p[1] .. ' ' .. rs(p[2]) .. ' (' .. c .. ')'; end end
        zone('rounded corners: nothing of ours cut', #cut == 0, #cut == 0 and 'clear' or table.concat(cut, '; '));
    end
    if (st.edges) then edges(st, scr, P, W, Hs, H); end
    -- the target bar
    local tb = get(P, 'target bar');
    if (st.target and not st.dead) then
        zone('top-centre: target bar', tb ~= nil and math.abs(tb[1] + tb[3] * 0.5 - W * 0.5) < W * 0.12 and tb[2] < H * 0.2, 'target bar at ' .. rs(tb));
    elseif (st.dead) then
        zone('top-centre: target bar cleared (target dead)', tb == nil, 'target bar at ' .. rs(tb));
    end
    -- (fix2, Onzozo 19:18Z) no bottom bar: the side pair (Kraken + Game menu) low in the bottom-right corner, the tray
    -- (action bar) at the bottom centre directly above the layer's foot (the home indicator's / the pad's drawer's top).
    -- Turned with the pad open the pad is the controls: no tray, the pair in the low band
    local bb, ab, sp = get(P, 'bottom bar'), get(P, 'job'), get(P, 'side pair');
    local pad_low = st.pad and scr.land;
    zone('no bottom bar', bb == nil, 'bottom bar at ' .. rs(bb));
    if (not standin and not real_window(fr)) then
        zone('bottom-right: side pair', sp ~= nil and sp[1] + sp[3] >= W * 0.8 and sp[2] + sp[4] >= H - 24 and sp[2] + sp[4] <= H + 0.5, 'side pair at ' .. rs(sp) .. ' (layer foot ' .. H .. ')');
    end
    if (not st.loop and not pad_low and (ab ~= nil or st.engaged or st.tray)) then
        zone('bottom-centre: action bar', ab ~= nil and math.abs(ab[1] + ab[3] * 0.5 - W * 0.5) < W * 0.15 and ab[2] + ab[4] >= H - 24 and ab[2] + ab[4] <= H + 0.5 and not over(ab, sp),
            'action bar ' .. rs(ab) .. ', side pair ' .. rs(sp) .. ' (layer foot ' .. H .. ')');
    end
    -- the right edge: one owner
    local fr = front_short();
    local cl = get(P, 'cluster');
    local tg = get(P, 'targets') or get(P, 'nexttgt') or get(P, 'capsule');
    local owners = {};
    if (cl) then owners[#owners + 1] = 'cluster'; end
    if (tg) then owners[#owners + 1] = 'targets'; end
    if (Fl.pop) then owners[#owners + 1] = 'page ' .. tostring(Fl.pop); end
    zone('right edge: exactly one owner', #owners <= 1, (#owners == 0 and 'none' or table.concat(owners, ' + ')) .. ' (edge owner ' .. tostring(Fl.right_edge_owner(F.ctx or Fl.ctx)) .. ')');
    if (real_window(fr)) then
        -- (hot-flap) the game's own window is the host's menu session's (the Touch Controller): never the old cluster
        zone('right edge: no cluster for the real window ' .. fr .. ' (the menu session\'s)', cl == nil, 'cluster ' .. rs(cl));
    else
        zone('right edge: no cluster' .. (fr ~= '' and (' for the HUD window ' .. fr) or ''), cl == nil, 'cluster ' .. rs(cl));
        if (st.engaged) then zone('right edge: target / attack buttons engaged', tg ~= nil, 'targets ' .. rs(get(P, 'targets')) .. ', capsule ' .. rs(get(P, 'capsule'))); end
    end
    -- bottom-left: the chat tab / stacks; the central box empty
    local ch = get(P, 'chat') or get(P, 'chat tab');
    if (ch) then zone('bottom-left: chat tab / stacks', ch[1] + ch[3] * 0.5 < W * 0.5 and ch[2] + ch[4] * 0.5 > H * 0.5, 'chat at ' .. rs(ch)); end
    local box = { W * 0.25, Hs * 0.25, W * 0.5, Hs * 0.5 };
    local mid = {};
    for _, p in ipairs(P) do if (over(p[2], box) and not (real_window(fr) and p[1] == 'cluster') and not (standin and p[1] == 'bottom bar')) then mid[#mid + 1] = p[1] .. ' ' .. rs(p[2]); end end
    -- (hot-edges) the edges state: its 2-row tray reaches the box on the small screens by design, and (hud review) on the
    -- phone's own shapes too now that its rows hold names on two lines
    if (st.edges) then mid = {}; end
    zone('centre 50% box: nothing of ours', #mid == 0, #mid == 0 and 'clear' or table.concat(mid, '; '));
    -- no duplicates: the bar's Menu / Items not on the fan too
    local keys = {}; for _, c in ipairs(Fl.bar_cells or {}) do keys[c.key or ''] = true; end
    if (sp) then keys['page:Menu'], keys['page:Items'] = true, true; end   -- (fix2: the Kraken card has them)
    for _, c in ipairs((Fl.side_card or {}).cells or {}) do keys[c.row.key or ''] = true; end
    local dup = {};
    for _, fr2 in ipairs(Fl.fan_rects or {}) do
        local l = tostring(fr2[5] or ''):lower();
        if ((keys['page:Menu'] and (l == 'menu' or l:find('compass'))) or (keys['page:Items'] and (l == 'items' or l == 'bags' or l:find('satchel')))) then dup[#dup + 1] = 'fan ' .. l; end
    end
    zone('no duplicates (fan vs the Kraken card)', #dup == 0, #dup == 0 and 'none' or table.concat(dup, ', '));
    -- Rest / Run / Mount hidden engaged
    if (st.engaged) then
        local mv = {};
        for _, k in ipairs({ 'rest', 'run', 'mount' }) do if (keys[k]) then mv[#mv + 1] = k; end end
        if (Fl.rest_rect) then mv[#mv + 1] = 'rest pill ' .. rs(Fl.rest_rect); end
        for _, fr2 in ipairs(Fl.fan_rects or {}) do local l = tostring(fr2[5] or ''); if (l == 'Rest' or l == 'Run' or l == 'Mount') then mv[#mv + 1] = 'fan ' .. l; end end
        zone('Rest/Run/Mount hidden engaged', #mv == 0, #mv == 0 and 'hidden' or table.concat(mv, ', '));
    end
    -- the pad open, turned: nothing of ours above 35% from the bottom but the top HUD pieces
    if (st.pad and scr.land) then
        local hi = {};
        for _, p in ipairs(P) do if (not TOP[p[1]] and p[2][2] < Hs * 0.65 - 0.5) then hi[#hi + 1] = p[1] .. ' ' .. rs(p[2]); end end
        zone('pad open: nothing above 35% from the bottom', #hi == 0, #hi == 0 and 'clear' or table.concat(hi, '; '));
    end
    -- nothing of ours on the window in front when it is a real one (its rect on the screen)
    if (real_window(fr)) then
        local fw; for _, w in ipairs(REG.windows or {}) do if (Gd.short(w.name) == fr) then fw = w; end end
        if (fw) then
            local r = PS.to_screen({ fw.x0, fw.y0, fw.x1, fw.y1 }, scr);
            local on = {};
            for _, p in ipairs(P) do if (p[1] ~= 'cluster' and over(p[2], r)) then on[#on + 1] = p[1] .. ' ' .. rs(p[2]); end end
            zone('nothing of ours on ' .. fr, #on == 0, #on == 0 and ('clear of ' .. rs(r)) or table.concat(on, '; '));
            if (cl) then zone('the cluster beside ' .. fr, not over(cl, r) and (cl[1] >= r[1] + r[3] - 0.5 or cl[1] + cl[3] <= r[1] + 0.5) and cl[1] - (r[1] + r[3]) < W * 0.5,
                'cluster ' .. rs(cl) .. ', ' .. fr .. ' ' .. rs(r)); end
        end
    end
    return P;
end

local function reset(scr)
    for i = 0, 5 do MOCK.members[i] = SAVED[i]; end
    MOCK.members[0] = ME;
    for k in pairs(MOCK.mobs) do MOCK.mobs[k] = SAVED_MOBS[k]; end
    REG.windows, REG.front, REG.items, REG.replace, REG.cmds = nil, nil, nil, nil, {};
    Fl.pop, Fl.search, Fl.release, Fl.game_window, Fl.game_shown, Fl.mg_pass = nil, nil, nil, nil, nil, nil;
    do local okm, Mo = pcall(require, 'xi_ui_moments'); if (okm and Mo) then Mo.mute = true; Mo.clear(); end end
    do local MGm = package.loaded['xi_ui_menugate']; if (MGm) then MGm.clear(); MGm.log = {}; MGm.card_name = nil; MGm.STABLE_FRAMES, MGm.STABLE_S = 1, 0; end end
    REG.game_draws, REG.menu_card = nil, nil;
end

local function save_pic(st, shape, scr, cmds, g, P)
    if (not PICS) then return; end
    -- the game's windows as stand-in boxes "game: <name>" (under ours: drawn first)
    local stand = {};
    for _, w in ipairs(REG.windows or {}) do
        local r = PS.to_screen({ w.x0, w.y0, w.x1, w.y1 }, scr);
        local n = Gd.short(w.name);
        stand[#stand + 1] = { 'rectf', { r[1], r[2] }, { r[1] + r[3], r[2] + r[4] }, w.front and 0x8c3a2a10 or 0x66302820, 4, 0 };
        stand[#stand + 1] = { 'rect', { r[1], r[2] }, { r[1] + r[3], r[2] + r[4] }, w.front and 0xff40c0ff or 0xb0a0a0a0, 4, 0, 1.5 };
        stand[#stand + 1] = { 'text', { r[1] + 4, r[2] + 2 }, 11, w.front and 0xff60d0ff or 0xffd0d0d0, 'game: ' .. n, 'semibold' };
    end
    local all = {};
    local at = 1;
    for i, c in ipairs(cmds) do if (c[1] == 'part') then at = i; end end
    for i = 1, at do all[#all + 1] = cmds[i]; end
    for _, c in ipairs(stand) do all[#all + 1] = c; end
    for i = at + 1, #cmds do all[#all + 1] = cmds[i]; end
    pcall(save, st.name .. '_' .. shape, scr, all, g);
    local fh = io.open(PICS .. '/' .. st.name .. '_' .. shape .. '.txt', 'w');
    if (fh) then
        fh:write(('%s on %s: %s\n'):format(st.name, shape, st.what));
        fh:write(('fixture %s at %s; settings fixtures/phone_rinna.lua (load_for)\n\n'):format(st.log, st.t));
        for _, z in ipairs(R.z) do fh:write(('%s  %s: %s\n'):format(z[2] and 'PASS' or 'FAIL', z[1], z[3])); end
        fh:write('\npieces of ours: ');
        local ids = {}; for _, p in ipairs(P or {}) do ids[#ids + 1] = p[1] .. ' ' .. rs(p[2]); end
        fh:write(table.concat(ids, '; '), '\n');
        fh:close();
    end
end

-- Onzozo's settings load on the first frame of ours (load_for: the party's first name); then the states
frame_float(PS.SCREEN, SC);
local n_states = 0;
for _, st in ipairs(PS.STATES) do
    local ev = PS.parse(PS.FIX .. '/' .. st.log);
    for _, shape in ipairs(st.shapes) do
        local scr = PS.screen(SCREENS, shape);
        R = { state = st.name, shape = shape, z = {} };
        reset(scr);
        local snap = PS.setup(st, { MOCK = MOCK, REG = REG, Fl = Fl, G = G }, scr);
        local ok1, err1 = pcall(function ()
        if (st.loop) then
            -- (c) the playermo loop, frame by frame
            local frames, hud = PS.loop_frames(ev, 600);
            local bar0, moved, gm_frames, stale, nobar = nil, 0, 0, 0, 0;
            local bseen, blips = {}, {};   -- (fix2: the side pair's, the bar gone)
            local cmds, g;
            for i, fr in ipairs(frames) do
                local add = fr.open and { { n = 'playermo', x0 = 16, y0 = 460, x1 = 128, y1 = 548 } } or nil;
                REG.windows = PS.windows({ hud = hud }, fr.open and 'playermo' or nil, { playermo = not fr.open or nil }, add);
                REG.front = fr.open and 'menu    playermo' or nil;
                REG.items = fr.open and { name = 'menu    playermo', kind = 0, pager = false } or nil;
                if (fr.replaced) then REG.replace = 'Actions'; end
                cmds, g = frame_float(scr, SC);
                -- (fix2) the blink detector over the phone's replay: a piece up, gone 1..3 frames, up again
                do
                    local v = {};
                    for id, r in pairs(Fl.frame_rects or {}) do if (type(id) == 'string' and type(r) == 'table' and r[3] and id ~= 'follow') then v[id] = true; end end
                    if (Fl.side_rect) then v.side = true; end
                    for id in pairs(v) do local s0 = bseen[id]; if (s0 and s0.gone and not s0.repl and i - s0.last - 1 >= 1 and i - s0.last - 1 <= 3) then blips[#blips + 1] = id .. ' ' .. (i - s0.last - 1) .. 'f at ' .. i; end bseen[id] = { last = i }; end
                    for id, s0 in pairs(bseen) do if (not v[id]) then s0.gone = true; if (Fl.fan_open or Fl.pop) then s0.repl = true; end end end
                end
                if (Fl.gm_on()) then gm_frames = gm_frames + 1; end
                local b = Fl.side_rect;
                if (b) then
                    if (bar0 == nil) then bar0 = { b[1], b[2], b[3], b[4] }; elseif (math.abs(b[1] - bar0[1]) > 0.5 or math.abs(b[2] - bar0[2]) > 0.5) then moved = moved + 1; end
                else nobar = nobar + 1; end
                if (not fr.open) then
                    for _, k in ipairs(Fl.game_keep or {}) do if (Gd.short(k.name or '') == 'playermo') then stale = stale + 1; break; end end
                    for _, k in ipairs(Fl.gm_keep or {}) do if (Gd.short(k.name or '') == 'playermo') then stale = stale + 1; break; end end
                end
                if (i == #frames) then break; end
            end
            zone('(c) no cluster frame over the loop', gm_frames == 0, gm_frames .. ' of ' .. #frames .. ' frames with the cluster up');
            zone('(c) no side pair movement', moved == 0 and nobar == 0, moved .. ' frames moved, ' .. nobar .. ' frames without the side pair (first at ' .. rs(bar0) .. ')');
            zone('(c) no blips (a piece gone 1-3 frames between two frames it is up)', #blips == 0, #blips == 0 and 'none' or table.concat(blips, ', ', 1, math.min(#blips, 8)));
            zone('(c) no stale keep-off', stale == 0, stale .. ' frames keeping off a gone playermo');
            local P = plan(st, scr);
            save_pic(st, shape, scr, cmds, g, P);
        elseif (st.flap) then
            -- (j, hot-flap) Onzozo's 18:15 Shut down? prompt, frame by frame: Full UI never draws the old cluster, never presses
            -- a key or sends a command for the game's window, never toggles the names; the host's one box (the strip-up
            -- box in both modes) keeps every window clear of the strip and the 130x210 status column; the mode flips are
            -- the host state machine's (tests/fullui_session_test.c j_shutdown_prompt: zero over the 3 s)
            local frames, hud = PS.flap_frames(ev);
            local cl_frames, keys, names_cmds, fronts, boxes = 0, {}, {}, {}, {};
            local box_on = PS.menu_box({ W = 951, H = 669, safe = { 0, 0, 867, 635 }, phone = true, foot = 113 }, PS.MW, PS.MH);
            local box_pad = PS.menu_box({ W = 951, H = 669, safe = { 0, 0, 867, 635 }, phone = true, foot = 113 }, PS.MW, PS.MH);
            PS.BOX = box_on;
            local mm_keep = xi.ui.menu_map;
            xi.ui.menu_map = function () return { x0 = box_on[1] / scr.W, y0 = box_on[2] / scr.H, x1 = box_on[3] / scr.W, y1 = box_on[4] / scr.H, u0 = 0, v0 = 0, u1 = 1, v1 = 1, mw = PS.MW, mh = PS.MH, seen = true }; end
            REG.cmds = {};
            local cmds, g;
            local under = {};
            for i, fr in ipairs(frames) do
                local r = fr.rect or { 822, 48, 934, 250 };
                REG.windows = PS.windows({ hud = hud }, fr.front, nil, { { n = fr.front, x0 = r[1], y0 = r[2], x1 = r[3], y1 = r[4] } });
                REG.front = 'menu    ' .. PS.pad8(fr.front);
                local it = { name = REG.front, kind = 0, pager = false, game_draws = true };
                for k, rw in ipairs(fr.rows or {}) do it[k] = { item = rw.item, cap = rw.text or '', x0 = rw.x0, y0 = rw.y0, x1 = rw.x1, y1 = rw.y1, cursor = rw.cursor, grey = rw.grey }; end
                REG.items = it;
                cmds, g = frame_float(scr, SC);
                if (Fl.gm_on() and Fl.gm_rect ~= nil) then cl_frames = cl_frames + 1; end
                for id in pairs(Fl.frame_rects or {}) do if (type(id) == 'string' and id:find('cluster')) then cl_frames = cl_frames + 1; end end
                fronts[fr.front] = true;
                local s0 = PS.to_screen(r, scr);
                if (over(s0, { 821, 0, 130, 210 }) or s0[2] + s0[4] > 669 - 113 + 0.5) then under[#under + 1] = fr.front .. ' ' .. rs(s0); end
            end
            for _, c in ipairs(REG.cmds or {}) do
                local s0 = tostring(c);
                if (s0:find('^press:') or s0:find('escape') or s0:find('ui_command') or s0:find('^menu_open:')) then keys[#keys + 1] = s0; end
                if (s0:find('/names')) then names_cmds[#names_cmds + 1] = s0; end
            end
            local nf = 0; for _ in pairs(fronts) do nf = nf + 1; end
            zone('(j) the replay ran menuwind, socialme and comyn (' .. #frames .. ' frames)', fronts.menuwind and fronts.socialme and fronts.comyn, nf .. ' windows in front');
            zone('(j) no arrow / OK / Back cluster in any frame', cl_frames == 0, cl_frames .. ' frame(s) with the cluster');
            zone('(j) no key or command sent for the game\'s window', #keys == 0, #keys == 0 and 'none' or table.concat(keys, ', ', 1, math.min(#keys, 6)));
            zone('(j) one box: the same box in both modes', box_on[1] == box_pad[1] and box_on[2] == box_pad[2] and box_on[3] == box_pad[3] and box_on[4] == box_pad[4], rs({ box_on[1], box_on[2], box_on[3] - box_on[1], box_on[4] - box_on[2] }));
            zone('(j) every window of the session clear of the strip and the 130x210 status column', #under == 0, #under == 0 and 'clear' or table.concat(under, '; ', 1, math.min(#under, 4)));
            -- the names over heads with the host's mode as the phone had it (on, the session's pad, on ...): Full UI on or
            -- a session's pad both count as on (fullui.lua): /names said once at most, never toggled
            do
                local sent = {};
                local gc = G.cmd;
                G.cmd = function (c0) sent[#sent + 1] = c0; end
                Fl.names_sent = false;
                local seq = { true, true, false, false, true, false, true, false, true };
                for _, on_ in ipairs(seq) do
                    local session = not on_;   -- (the host's away: a session's pad)
                    Fl.names_sync(on_ or session, function () return true; end, nil);
                end
                G.cmd = gc;
                zone('(j) names over heads stable across the mode flips (at most one /names)', #sent <= 1 and #names_cmds == 0, #sent .. ' sent: ' .. table.concat(sent, ', '));
                local fh = io.open('kraken-ui/ashita/addons/fullui/fullui.lua', 'rb'); local fs = fh and fh:read('*a') or ''; if (fh) then fh:close(); end
                zone('(j) fullui.lua: the session\'s pad counts as on for the names; the driver dropped, never Escape', fs:find('Float.names_sync, on or session', 1, true) ~= nil and fs:find('Drive.drop', 1, true) ~= nil, 'fullui.lua');
            end
            do
                local fh = io.open('host/fu_session.h', 'rb'); local hs = fh and fh:read('*a') or ''; if (fh) then fh:close(); end
                local list = hs:match('static const char ?%* ?const hud%[%] = (%b{})') or '';
                zone('(j) host: comyn is not the HUD (the 1 s flap\'s cause)', list ~= '' and not list:find('"comyn"', 1, true), list ~= '' and 'the HUD list read' or 'not found');
            end
            xi.ui.menu_map = mm_keep;
            local P = pieces();
            save_pic(st, shape, scr, cmds, g, P);
            PS.BOX = nil;
        elseif (st.session) then
            -- (12-11h) a game menu session: the game's interface fitted into the safe area (the host's box, PS.menu_box),
            -- every window inside it and clear of what iOS draws; our keep-offs through the same box; nothing masked; the
            -- Touch Controller's switch not saved as the player's mode
            local SAFE = { 0, 0, 867, 635 };   -- the phone's reading turned (host64_1514.log: "safe 867x635 at 0,0")
            local box = PS.menu_box({ W = 951, H = 669, safe = SAFE, phone = true }, PS.MW, PS.MH);
            PS.BOX = box;
            local mm_keep = xi.ui.menu_map;
            xi.ui.menu_map = function () return { x0 = box[1] / scr.W, y0 = box[2] / scr.H, x1 = box[3] / scr.W, y1 = box[4] / scr.H, u0 = 0, v0 = 0, u1 = 1, v1 = 1, mw = PS.MW, mh = PS.MH, seen = true }; end
            local cmds, g = run_frames(scr, 4, SC);
            local sys = { { 867, 0, 84, 334, 'the status column' }, { 0, 0, 47, 669, 'the island side' }, { 951 - 47, 0, 47, 669, 'the right side' },
                { 0, 648, 951, 21, 'the home indicator' } };
            local function within(r, b) return r[1] >= b[1] - 0.5 and r[2] >= b[2] - 0.5 and r[1] + r[3] <= b[3] + 0.5 and r[2] + r[4] <= b[4] + 0.5; end
            local outside, under = {}, {};
            for _, w in ipairs(REG.windows or {}) do
                local r = PS.to_screen({ w.x0, w.y0, w.x1, w.y1 }, scr);
                local n = Gd.short(w.name);
                if (not within(r, { SAFE[1], SAFE[2], SAFE[1] + SAFE[3], SAFE[2] + SAFE[4] })) then outside[#outside + 1] = n .. ' ' .. rs(r); end
                for _, k in ipairs(sys) do if (over(r, k)) then under[#under + 1] = n .. ' under ' .. k[5]; end end
            end
            zone('every game window inside the safe rect (' .. #(REG.windows or {}) .. ' windows, box ' .. rs({ box[1], box[2], box[3] - box[1], box[4] - box[2] }) .. ')', #outside == 0, #outside == 0 and 'all inside' or table.concat(outside, '; '));
            zone('no game window under the clock / island / home indicator', #under == 0, #under == 0 and 'clear' or table.concat(under, '; '));
            -- iOS's status bar frame as a column (Onzozo's estimate, 130 x 210 at the top right): the box keeps off it too
            local box2 = PS.menu_box({ W = 951, H = 669, safe = { 0, 0, 951, 669 }, sb = { 821, 0, 130, 210 }, phone = true }, PS.MW, PS.MH);
            local under2 = {};
            for _, w in ipairs(REG.windows or {}) do
                PS.BOX = box2;
                local r = PS.to_screen({ w.x0, w.y0, w.x1, w.y1 }, scr);
                PS.BOX = box;
                if (over(r, { 821, 0, 130, 210 })) then under2[#under2 + 1] = Gd.short(w.name) .. ' ' .. rs(r); end
            end
            zone('with a 130x210 status column reported: no window under it', #under2 == 0, #under2 == 0 and 'clear' or table.concat(under2, '; '));
            -- our keep-offs come through the same box (xi.ui.menu_map): each kept window where the game draws it now
            local bad_keep, kept = {}, {};
            for _, k in ipairs(Fl.game_keep or {}) do
                kept[#kept + 1] = tostring(k.name);
                for _, w in ipairs(REG.windows or {}) do
                    if (Gd.short(w.name) == k.name) then
                        local r = PS.to_screen({ w.x0, w.y0, w.x1, w.y1 }, scr);
                        if (math.abs(k[1] - (r[1] - 4 * (box[3] - box[1]) / PS.MW)) > 2 or math.abs(k[1] + k[3] - (r[1] + r[3] + 4 * (box[3] - box[1]) / PS.MW)) > 2) then bad_keep[#bad_keep + 1] = k.name .. ' ' .. rs(k) .. ' vs ' .. rs(r); end
                    end
                end
            end
            zone('our keep-offs mapped through the safe box', #kept > 0 and #bad_keep == 0, 'kept ' .. table.concat(kept, ',') .. (#bad_keep > 0 and (': ' .. table.concat(bad_keep, '; ')) or ''));
            local want = st.id == 'g' and { 'statcom2', 'level', 'persona', 'joblevel', 'equip' } or { 'statcom2', 'menuwind' };
            local miss = {};
            for _, n in ipairs(want) do local f0 = false; for _, k in ipairs(kept) do if (k == n) then f0 = true; end end if (not f0) then miss[#miss + 1] = n; end end
            zone('the session\'s windows (content panes too) are the game\'s: ours keep off them', #miss == 0, #miss == 0 and table.concat(want, ',') or ('missing ' .. table.concat(miss, ',')));
            -- nothing masked: the host draws the game's whole layer with a window in front (no pass clip, no deny list)
            do
                local fh = io.open('host/modern.c', 'rb'); local hs = fh and fh:read('*a') or ''; if (fh) then fh:close(); end
                hs = hs:gsub('%s+', ' '):gsub('%( ', '('):gsub(' %)', ')');   -- (port) upstream's clang-format reflows lines
                zone('nothing masked (host: the whole layer with a game window in front)', hs:find('d3d8_fullui_menu_clip%(NULL%); /%* %(12%-11h%)') ~= nil and hs:find('g_fu_pass_clip', 1, true) == nil and hs:find('fu_pass_denied', 1, true) == nil,
                    'host/modern.c: ' .. (hs ~= '' and 'read' or 'not found'));
                zone('the Touch Controller for the session (host: fu_sess_frame, the strip zooms)', hs:find('fu_sess_frame(state);', 1, true) ~= nil and hs:find('modern_strip_look', 1, true) ~= nil, 'host/modern.c');
            end
            -- the session's pad is not the player's choice: Lua's Start sees it as put aside (away), nothing saved
            do
                local St = require('xi_ui_start');
                local sst = St.new(true);
                local saves = 0;
                local seq = { { 1, 0 }, { 1, 0 }, { 0, 1 }, { 0, 1 }, { 1, 0 }, { 1, 0 } };
                for i, m in ipairs(seq) do local a = St.step(sst, { now = 100 + i, mode = m[1], away = m[2], in_game = true, missing = {} }); if (a.save) then saves = saves + 1; end end
                zone('the session\'s pad is never saved as the player\'s mode', saves == 0, saves .. ' save(s)');
            end
            xi.ui.menu_map = mm_keep;
            local P = pieces();
            save_pic(st, shape, scr, cmds, g, P);
            PS.BOX = nil;
        elseif (st.game_menu) then
            -- (d) the Menu card's Game menu row
            local cmds, g = run_frames(scr, 3, SC);
            local c = F.ctx or Fl.ctx;
            local t0 = MOCK.target_index;
            GAME_MENU_CALLS = 0;
            REG.cmds = {};
            local e; for _, x in ipairs(Menu.ENTRIES) do if (x.game_menu) then e = x; end end
            if (c.pop_open) then c.pop_open('Menu'); end
            local om = c.open_menu;
            if (om) then c.open_menu = function (win, ...) REG.cmds[#REG.cmds + 1] = 'open_menu:' .. tostring(win); return om(win, ...); end end
            -- (fix2) Menu.open_game_menu: the pad's Menu through the menu driver, menuwind asked by name (xi_ui_drive's open)
            -- (the preview has no host pad to press: the driver stands in as check_range's does, the ask recorded)
            local Dv = require('xi_ui_drive');
            local d_open, d_av = Dv.open, Dv.available;
            Dv.available = function () return true; end
            Dv.open = function (target, opts) REG.cmds[#REG.cmds + 1] = 'drive:' .. tostring(target) .. ((opts and opts.own) and ' (own)' or ''); if (opts and opts.done) then opts.done(true); end return true; end
            Menu.activate(c, e);
            for _ = 1, 12 do cmds, g = run_frames(scr, 1, SC); if (Menu.gm) then Menu.game_menu_tick(''); end end
            Dv.open, Dv.available = d_open, d_av;
            Menu.gm = nil;
            c.open_menu = om;
            local asked, tcmd = false, {};
            for _, s in ipairs(REG.cmds) do
                if (tostring(s):find('menuwind')) then asked = true; end
                if (tostring(s):find('^target:')) then tcmd[#tcmd + 1] = s; end
            end
            zone('(d) xi.ui.game_menu never called', GAME_MENU_CALLS == 0, GAME_MENU_CALLS .. ' call(s)');
            zone('(d) menuwind requested', asked, 'host calls: ' .. table.concat(REG.cmds, ', '));
            zone('(d) target unchanged', MOCK.target_index == t0 and #tcmd == 0, 'target ' .. tostring(t0) .. ' -> ' .. tostring(MOCK.target_index) .. (#tcmd > 0 and (', ' .. table.concat(tcmd, ', ')) or ''));
            local P = plan(st, scr);
            save_pic(st, shape, scr, cmds, g, P);
        else
            local cmds, g = run_frames(scr, 4, SC);
            if (os.getenv('DBG')) then io.stderr:write('DBG ', st.name, ' sit=', tostring(Fl.sit), ' kept=', tostring(Fl.kept('vitals')), ' gm=', tostring(Fl.gm_front and Fl.gm_front.short), ' pop=', tostring(Fl.pop), ' mem=', tostring(Fl.mem_rects.vitals and table.concat(Fl.mem_rects.vitals, ',', 1, 4)), ' keep=', (function() local t={} for _,k in ipairs(Fl.game_keep or {}) do t[#t+1]=tostring(k.name)..':'..table.concat(k,',',1,4) end return table.concat(t,' ') end)(), '\n'); end
            local P = plan(st, scr);
            save_pic(st, shape, scr, cmds, g, P);
            if (st.target) then   -- the target dead: the bar cleared
                MOCK.mobs[st.target.idx].hpp, MOCK.mobs[st.target.idx].status = 0, 3;   -- (dead: 0%, status 3)
                G.mobs_invalidate();
                run_frames(scr, 3, SC);
                local tb = Fl.plate_rect;
                zone('top-centre: target bar cleared (target dead)', tb == nil, 'target bar at ' .. rs(tb));
                MOCK.mobs[st.target.idx].hpp, MOCK.mobs[st.target.idx].status = st.target.hpp, nil;
            end
        end
        end);
        if (not ok1) then zone('state ran', false, tostring(err1)); end
        -- the settings really are Onzozo's (load_for ran on the fixture)
        zone('settings: Onzozo\'s fixture loaded', Fl.cfg.windows == 'game' and Fl.cfg.roe_page == 'game' and Fl.cfg.curated_v == require('xi_ui_parts').CURATED_V,   -- (fix2: the v1 -> v2 upgrade ran on Onzozo's file)
           
            'windows=' .. tostring(Fl.cfg.windows) .. ' roe_page=' .. tostring(Fl.cfg.roe_page) .. ' curated_v=' .. tostring(Fl.cfg.curated_v));
        n_states = n_states + 1;
    end
end
for _, l in ipairs(fails) do io.stdout:write(l, '\n'); end
for _, e in ipairs(ERRORS) do io.stdout:write('FAIL guarded error: ', e, '\n'); bad = bad + 1; end
os.execute("rm -rf '" .. ROOT .. "'");
io.stdout:write(('check_phone: %d state x shape runs from the phone\'s log, %d checks, %d failed\n'):format(n_states, checks, bad));
os.exit(bad == 0 and 0 or 1);
]==];
arg = { [0] = HERE .. '/run.lua', STAGE, os.getenv('PHONE_PICS') or ((os.getenv('TMPDIR') or '/tmp') .. '/fullui_check_phone') };
local chunk = assert(loadstring(src:sub(1, cut) .. body, '=run.lua+check_phone'));
chunk();
