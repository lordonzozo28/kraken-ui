-- phone_states.lua (hot-gate, the phone reality): mock frames built from the phone's own log lines (fixtures/phone_*.log,
-- cut by phone_extract.sh: our lines only) and Onzozo's real saved settings (fixtures/phone_rinna.lua, loaded through
-- xi_ui_float's own load_for, so the upgrade / first-run migrations run exactly as fullui.lua runs them at load).
-- Three kits passed the preview on 12-11 and broke on the phone because the mock's open-window list and settings were
-- not the phone's; these states are the phone's.
--   PS.parse(path)          -> the log's events, in order: { t, kind = hud|front|sit|replaced|keep|model|bar|..., ... }
--   PS.at(ev, t)            -> the snapshot at time t: hud windows (rects), the window in front (rect, rows), the canvas
--   PS.windows(snap, front) -> xi.ui.windows()'s list ('menu    name    ', x0, y0, x1, y1, front)
--   PS.items(snap, scr)     -> xi.ui.items()'s table for the window in front (rows scaled to the screen)
--   PS.STATES               -> the five states (a .. e): their log, time, shapes and what they set up
--   PS.SCREEN               -> the phone's turned inner screen (951 x 668: the log's menu target 950x668, the canvas
--                              951x647 with the home indicator's 21 under it; 951x497 with the pad drawer open)
-- Used by check_phone.lua (asserts) and render_phone.py (pictures). Preview tooling only.
local PS = {};
local HERE = (debug.getinfo(1, 'S').source:match('^@(.*)/') or 'tools/fullui_preview');
PS.HERE = HERE;
PS.FIX = HERE .. '/fixtures';
-- the phone's HUD set: the game's own always-up windows (never a window the player drives). The log's hud line has
-- them and, engaged, the action menu (playermo) and the gauges (gaugewin, casttime) as well.
PS.HUD = { helpwind = true, titlewin = true, partywin = true, netstat = true, buff = true, logwindo = true, targetwi = true,
    gaugewin = true, casttime = true, playermo = true };
PS.MW, PS.MH = 950, 668;   -- the menu layer ("menu target 950x668")
-- (hot-edges) the safe insets the phone measured turned (host64_1514.log: "safe 867x635 at 0,0"): none on the left
-- (the island's side), 84 pt on the right: iOS's status column (the clock, top right), given as the whole side's
PS.SCREEN = { W = 951, H = 668, sy = 0, inset = 21, land = true, side = 0, side_l = 0, side_r = 84, phone = true };

local function pad8(n) return n .. string.rep(' ', math.max(0, 8 - #n)); end
PS.pad8 = pad8;

function PS.parse(path)
    local f = assert(io.open(path, 'rb'), 'phone_states: no ' .. path);
    local ev = {};
    for line in f:lines() do
        local t, rest = line:match('^%S+ (%d%d:%d%d:%d%d) (.*)$');
        if (t) then
            local e = { t = t, line = rest };
            local hud = rest:match('^hud windows: (.*)$');
            if (hud) then
                e.kind, e.wins = 'hud', {};
                for n, a, b, c, d in hud:gmatch('([%w_]+)%s*@(%d+),(%d+),(%d+),(%d+)') do
                    e.wins[#e.wins + 1] = { n = n, x0 = tonumber(a), y0 = tonumber(b), x1 = tonumber(c), y1 = tonumber(d) };
                end
            elseif (rest:match('^in front: ')) then
                e.kind = 'front';
                local n, a, b, c, d, k = rest:match('^in front: menu%s+(%S+)%s+at (%d+),(%d+)%-(%d+),(%d+).-(%d+) items');
                if (n) then e.name, e.rect, e.n = n, { tonumber(a), tonumber(b), tonumber(c), tonumber(d) }, tonumber(k); else e.name = nil; end
            elseif (rest:match('sit=')) then
                e.kind = 'sit';
                e.sit, e.party, e.tidx, e.W, e.H = rest:match('sit=(%S+) party=(%d+) tidx=(%d+).- (%d+)x(%d+)$');
                e.party, e.tidx, e.W, e.H = tonumber(e.party), tonumber(e.tidx), tonumber(e.W), tonumber(e.H);
                e.job = rest:match('job=(%a+)') == 'true';
            elseif (rest:match('^replaced: ')) then e.kind, e.name = 'replaced', rest:match('menu%s+(%S+)');
            elseif (rest:match('keep off the game.s windows: ')) then
                e.kind, e.keep = 'keep', {};
                for n in (rest:match('windows: (.*)$') or ''):gmatch('[^,%s]+') do e.keep[#e.keep + 1] = n; end
            elseif (rest:match('^model: {name=')) then
                e.kind, e.name, e.rows = 'model', rest:match('name="([^"]+)"'), {};
                for body in rest:gmatch('{item=(.-)}') do
                    local r = { item = tonumber(body:match('^(%d+)')), x0 = tonumber(body:match('x0=(%-?%d+)')), y0 = tonumber(body:match('y0=(%-?%d+)')),
                        x1 = tonumber(body:match('x1=(%-?%d+)')), y1 = tonumber(body:match('y1=(%-?%d+)')), text = body:match('text="([^"]*)"'),
                        cursor = body:match('cursor=true') ~= nil, grey = body:match('grey=true') ~= nil };
                    e.rows[#e.rows + 1] = r;
                end
            elseif (rest:match('%] bar: ')) then e.kind, e.what = 'bar', rest:match('bar: (.*)$');
            elseif (rest:match('pad drawer')) then e.kind, e.open = 'drawer', rest:match('opened') ~= nil;
            elseif (rest:match('%] fan: ')) then e.kind, e.what = 'fan', rest:match('fan: (.*)$');
            elseif (rest:match('gamemenu: ')) then e.kind, e.what = 'gamemenu', rest:match('gamemenu: (.*)$');
            else e.kind = 'other'; end
            ev[#ev + 1] = e;
        end
    end
    f:close();
    return ev;
end

-- the snapshot at t: the last of each kind at or before t (the hud line: the last before t, else the first after it,
-- as the host logs it only when the list changes and at 10 s ticks)
function PS.at(ev, t)
    local s = { t = t };
    for _, e in ipairs(ev) do
        if (e.t <= t) then
            if (e.kind == 'hud') then s.hud = e; end
            if (e.kind == 'front') then s.front = e.name and e or nil; end
            if (e.kind == 'sit') then s.sit = e; end
            if (e.kind == 'model' and #e.rows > 0) then s.models = s.models or {}; s.models[e.name] = e; end
        end
    end
    if (s.hud == nil) then for _, e in ipairs(ev) do if (e.kind == 'hud') then s.hud = e; break; end end end
    if (s.sit == nil) then for _, e in ipairs(ev) do if (e.kind == 'sit') then s.sit = e; break; end end end
    return s;
end

-- xi.ui.windows(): the hud list plus the window in front (named, rect), `drop` names taken out, `front` the name
function PS.windows(s, front, drop, add)
    local w, seen = {}, {};
    drop = drop or {};
    for _, h in ipairs((s.hud and s.hud.wins) or {}) do
        if (not drop[h.n]) then
            w[#w + 1] = { name = 'menu    ' .. pad8(h.n), x0 = h.x0, y0 = h.y0, x1 = h.x1, y1 = h.y1, front = (h.n == front) };
            seen[h.n] = w[#w];
        end
    end
    for _, a in ipairs(add or {}) do
        if (seen[a.n]) then local x = seen[a.n]; x.x0, x.y0, x.x1, x.y1 = a.x0, a.y0, a.x1, a.y1; x.front = (a.n == front);
        else w[#w + 1] = { name = 'menu    ' .. pad8(a.n), x0 = a.x0, y0 = a.y0, x1 = a.x1, y1 = a.y1, front = (a.n == front) }; seen[a.n] = w[#w]; end
    end
    if (front and not seen[front] and s.front and s.front.name == front) then
        local r = s.front.rect;
        w[#w + 1] = { name = 'menu    ' .. pad8(front), x0 = r[1], y0 = r[2], x1 = r[3], y1 = r[4], front = true };
    end
    return w;
end

-- the menu layer -> the screen (the host's menu map: the whole screen)
-- (12-11h) PS.BOX set (x0, y0, x1, y1 points: the interface fitted into the safe area): through it
function PS.to_screen(r, scr)
    local b = PS.BOX;
    if (b) then
        local kx, ky = (b[3] - b[1]) / PS.MW, (b[4] - b[2]) / PS.MH;
        return { b[1] + r[1] * kx, b[2] + r[2] * ky, (r[3] - r[1]) * kx, (r[4] - r[2]) * ky };
    end
    local sx, sy = scr.W / PS.MW, scr.H / PS.MH; return { r[1] * sx, r[2] * sy, (r[3] - r[1]) * sx, (r[4] - r[2]) * sy };
end

-- xi.ui.items() for the window in front: its rows from the last model line (rows scaled to the screen)
function PS.items(s, name, scr, game_draws)
    local t = { name = 'menu    ' .. pad8(name), kind = 0, pager = false, game_draws = game_draws };
    local m = s.models and s.models[name];
    local sx, sy = scr.W / PS.MW, scr.H / PS.MH;
    for i, r in ipairs((m and m.rows) or {}) do
        t[i] = { item = r.item, cap = r.text or '', x0 = math.floor(r.x0 * sx), y0 = math.floor(r.y0 * sy), x1 = math.floor(r.x1 * sx), y1 = math.floor(r.y1 * sy),
            cursor = r.cursor, grey = r.grey };
    end
    return t;
end

-- the screens a state runs on: the phone's own turned inner screen, and run.lua's other shapes
function PS.screen(SCREENS, shape)
    if (shape == 'inner_land') then return PS.SCREEN; end
    return SCREENS[shape];
end

-- the party: me and the trusts (placeholders: the trusts' own names, never another player's)
PS.TRUSTS = { 'Monberaux', 'Iroha', 'Trust C' };

---------------------------------------------------------------------------- the five states
-- env: { MOCK, REG, Fl, G, scr } ; each setup(env) sets the mock to the phone's frame
PS.STATES = {
    { id = 'a', name = 'a_engaged', log = 'phone_1411.log', t = '14:11:50', shapes = { 'inner_land' },
      what = '14:11 engaged with Apollyon Spider B, 3 trusts, playermo (7 rows) open; logwindo, buff, helpwind, gaugewin, casttime; pad closed',
      engaged = true, party = 4, target = { idx = 402, name = 'Apollyon Spider B', hpp = 64 }, front = 'playermo', pad = false, tray = false,
      add = { { n = 'casttime', x0 = 16, y0 = 94, x1 = 144, y1 = 118 } }, canvas = { 951, 647 } },
    { id = 'b', name = 'b_engaged_pad', log = 'phone_1411.log', t = '14:12:19', shapes = { 'inner_land' },
      what = '14:12 the same, the pad drawer open (951x497), the tray toggled on',
      engaged = true, party = 4, target = { idx = 402, name = 'Apollyon Spider B', hpp = 64 }, front = 'playermo', pad = true, tray = true,
      add = { { n = 'casttime', x0 = 16, y0 = 94, x1 = 144, y1 = 118 } }, canvas = { 951, 497 } },
    { id = 'c', name = 'c_moghouse_loop', log = 'phone_1357.log', t = '13:56:59', shapes = { 'inner_land' },
      what = '13:57 Mog House idle: the playermo open / replaced / gone loop, replayed frame by frame (600 frames)',
      engaged = false, party = 1, pad = false, tray = false, loop = true, canvas = { 951, 647 } },
    { id = 'd', name = 'd_game_menu_row', log = 'phone_1404.log', t = '14:04:29', shapes = { 'inner_land' },
      what = '14:04 the Menu card\'s Game menu row tapped, nothing targeted, an NPC near',
      engaged = false, party = 1, pad = false, tray = false, npc_near = true, game_menu = true, canvas = { 951, 647 } },
    { id = 'e', name = 'e_roe_quest01', log = 'phone_1115.log', t = '11:17:21', shapes = { 'inner_land', 'inner', 'cover' },
      what = '11:15 the Records of Eminence window quest01 (8 rows) in front, socialme and quest00 under it',
      engaged = false, party = 1, pad = false, tray = false, front = 'quest01', drop = { comyn = true }, game_draws = true, real_window = true },
    -- (12-11h, Onzozo's 15:14 phone: the game's Status menu under iOS's clock) a game menu session: the interface fitted
    -- into the safe area (host/fu_safebox.h, mirrored by PS.menu_box), nothing masked, the Touch Controller for it
    { id = 'f', name = 'f_game_menu_status', log = 'phone_1514.log', t = '15:14:40', shapes = { 'inner_land' },
      what = '15:14 the game\'s main menu (menuwind) and its Status list (statcom2, 12 rows) in front, solo, idle: under the clock',
      engaged = false, party = 1, pad = false, tray = false, front = 'statcom2', game_draws = true, real_window = true, session = true,
      canvas = { 951, 647 } },
    { id = 'g', name = 'g_status_content', log = 'phone_1514.log', t = '15:15:00', shapes = { 'inner_land' },
      what = '15:15 Status, its content panes up (level, persona, joblevel), then Equipment (equip at 126,34-316,242): drawn, not masked',
      engaged = false, party = 1, pad = false, tray = false, front = 'statcom2', game_draws = true, real_window = true, session = true,
      add = { { n = 'joblevel', x0 = 130, y0 = 48, x1 = 382, y1 = 224 }, { n = 'equip', x0 = 126, y0 = 34, x1 = 316, y1 = 242 } },
      canvas = { 951, 647 } },
    -- (hot-edges, Onzozo's 17:51 screenshot, marked up) idle, solo, BLM, the tray on its 2-row page (2 pages: the Kraken
    -- card's Next tray page), monsters near (the next-target chevron): each zone at its own edge, on every phone shape
    { id = 'i', name = 'i_edges_1751', log = 'phone_1357.log', t = '13:57:01', shapes = { 'inner_land', 'cover_land', 'inner', 'cover' },
      what = '17:51 idle in a cave, solo, BLM, the tray on its 2-row page (16 spells), monsters near: the edges Onzozo marked',
      engaged = false, party = 1, pad = false, tray = true, tray_rows = 2, job = 4, mobs_near = true, edges = true },
    -- (hot-flap, Onzozo's 18:15 phone) Game menu > page 2 > Shut Down: menuwind, socialme over it, then the game's "Shut down?"
    -- Yes/No prompt (comyn) in front, its rect animating as the game laid it out (414 -> 526): the interface flipped
    -- between the strip and Full UI every second. Replayed frame by frame from the log (PS.flap_frames)
    { id = 'j', name = 'j_shutdown_prompt', log = 'phone_1815.log', t = '18:14:51', shapes = { 'inner_land' },
      what = '18:14:45-18:14:55 menuwind -> socialme -> comyn ("Shut down?") with its moving rect: no flap, no cluster, names stable, one box',
      engaged = false, party = 1, pad = false, tray = false, flap = true, canvas = { 951, 647 } },
};

-- (12-11h) host/fu_safebox.h's fu_menu_box_pts, the same rule in Lua (the preview's menu map while Full UI or a game menu
-- session's pad is up): the clear rect (the safe area, the turned phone's 47 pt sides and 21 pt foot, iOS's status column
-- kept off by its side or its foot, else (hot-flap) the inner screen's 130 x 210 column the same way; a session's strip
-- along the foot, inp.foot) and the target fitted into it, centred.
-- in = { W, H, safe = { x, y, w, h } | nil, sb = { x, y, w, h } | nil, phone = true }; returns x0, y0, x1, y1 (points)
function PS.menu_box(inp, mw, mh)
    local W, H = inp.W, inp.H;
    local l, t, r, b = 0, 0, 0, 0;
    if (inp.safe and inp.safe[3] > 0) then l, t, r, b = inp.safe[1], inp.safe[2], W - inp.safe[1] - inp.safe[3], H - inp.safe[2] - inp.safe[4]; end
    local alt_t, l0, r0;
    if (inp.phone and W > H) then
        l, r, b = math.max(l, 47), math.max(r, 47), math.max(b, 21);
        l0, r0 = l, r;
        local sb = inp.sb;
        if (not sb and H >= 600) then sb = { W - 130, 0, 130, 210 }; end   -- (hot-flap) the turned inner screen's column, 130 x 210
        if (sb and sb[3] > 0 and not (sb[3] >= W - 2 and sb[2] <= 1)) then
            if (sb[1] + sb[3] * 0.5 > W * 0.5) then r = math.max(r, W - sb[1] + 6); else l = math.max(l, sb[1] + sb[3] + 6); end
            alt_t = math.max(t, sb[2] + sb[4] + 6);
        end
        if (inp.foot and inp.foot > 0 and inp.foot < H * 0.5) then b = math.max(b, inp.foot); end   -- (hot-flap) a session's strip
    end
    local function fit(x0, y0, x1, y1)
        local cw, ch = x1 - x0, y1 - y0;
        local k = math.min(cw / mw, ch / mh);
        local w, h = mw * k, mh * k;
        local bx, by = x0 + (cw - w) * 0.5, y0 + (ch - h) * 0.5;
        return { bx, by, bx + w, by + h };
    end
    local bx = fit(l, t, W - r, H - b);
    if (alt_t) then
        local b2 = fit(l0, alt_t, W - r0, H - b);
        if (b2[3] - b2[1] > bx[3] - bx[1]) then bx = b2; end
    end
    return bx;
end

-- set the mock to a state's frame (MOCK, REG, Fl, G as run.lua has them); returns the snapshot
function PS.setup(st, env, scr, snap)
    local MOCK, REG, Fl, G = env.MOCK, env.REG, env.Fl, env.G;
    snap = snap or PS.at(PS.parse(PS.FIX .. '/' .. st.log), st.t);
    -- the party: me (the fixture's settings are Rinna's) and the trusts
    for i = 1, 5 do
        if (i < (st.party or 1)) then
            local m = MOCK.members[i] or {};
            m.name = PS.TRUSTS[i]; m.zone = MOCK.members[0].zone; m.hpp = 100 - i * 9; m.tidx = 1024 + i; m.sid = 0x10001 + i;
            MOCK.members[i] = m;
        else
            MOCK.members[i] = nil;
        end
    end
    MOCK.solo = (st.party or 1) <= 1;
    MOCK.alliance_on = false;
    if (st.target) then
        MOCK.mobs[st.target.idx] = { name = st.target.name, dist = 3.1, hpp = st.target.hpp, claim = 0x10001 };
        MOCK.target_index, MOCK.battle_index = st.target.idx, st.engaged and st.target.idx or 0;
    else
        MOCK.target_index, MOCK.battle_index = 0, 0;
    end
    MOCK.my_status = st.engaged and 1 or 0;
    if (st.npc_near) then MOCK.npcs[305] = { name = 'Rhea Myuliah', dist = 3.0 }; end
    -- the windows: the phone's own list, the one in front its rows
    REG.windows = PS.windows(snap, st.front, st.drop, st.add);
    if (st.front) then
        REG.front = 'menu    ' .. pad8(st.front);
        REG.items = PS.items(snap, st.front, scr, st.game_draws);
    else
        REG.front, REG.items = nil, nil;
    end
    REG.island = 'left';   -- (the log: "turned: the island left (orientation 1)")
    if (st.job) then MOCK.main_job = st.job; end
    if (st.edges) then Fl.fan_open, Fl.fan_for, Fl.side_open = nil, nil, nil; end   -- (the earlier states' fan: not this frame's)
    if (st.mobs_near) then
        MOCK.mobs[410] = MOCK.mobs[410] or { name = 'Goblin Gambler', dist = 12.0, hpp = 100 };
        MOCK.mobs[411] = MOCK.mobs[411] or { name = 'Goblin Smithy', dist = 14.5, hpp = 100 };
    end
    -- (hot-edges) the tray's 2-row page: 16 of BLM's spells placed by the tray's own API, a second page beside it
    if (st.tray_rows and env.Fl.ctx) then
        local Dk = require('xi_ui_dock');
        local ctx = env.Fl.ctx;
        local key = Dk.job_key(ctx);
        Dk.books, Dk.alias = {}, {};
        Dk.favs[key] = nil;
        local names = { 'Haste', 'Aquaveil', 'Blink', 'Stoneskin', 'Invisible', 'Sneak', 'Warp', 'Retrace',
            'Mana Wall', 'Cure IV', 'Reraise II', 'Myrkr', 'Vidohunir', 'Cataclysm', 'Retribution', 'Burn' };
        local favs = { own = true };
        for i = 1, math.min(#names, st.tray_rows * Dk.COLS) do favs[#favs + 1] = { k = 'ma', name = names[i], p = i }; end
        Dk.favs[key] = favs;
        Dk.book(ctx);
        Dk.page_add(ctx, 'Two');
        Dk.page_go(ctx, 1);
    end
    Fl.cfg.drawer_open = st.pad == true;
    Fl.job_up = st.tray == true;
    G.mobs_invalidate();
    return snap;
end

-- (c) the loop: the fixture's playermo events in order, as frames (10 frames a logged second, 600 in all)
function PS.loop_frames(ev, n)
    local seq, open = {}, false;
    local last;
    for _, e in ipairs(ev) do
        local changed = false;
        if (e.kind == 'front') then
            local now = e.name == 'playermo';
            if (now ~= open) then open = now; changed = true; end
        end
        if (e.kind == 'hud') then seq.hud = seq.hud or e; end
        if (changed or e.kind == 'replaced') then
            local h, m, s = e.t:match('(%d+):(%d+):(%d+)');
            local secs = tonumber(h) * 3600 + tonumber(m) * 60 + tonumber(s);
            seq[#seq + 1] = { secs = secs, open = open, replaced = e.kind == 'replaced', rect = e.rect };
        end
    end
    local frames = {};
    local i = 1;
    while (#frames < n and #seq > 0) do
        local a = seq[((i - 1) % #seq) + 1];
        local b = seq[(i % #seq) + 1];
        local gap = math.max(3, math.min(40, ((b.secs - a.secs) % 86400) * 10));
        for k = 1, gap do if (#frames < n) then frames[#frames + 1] = { open = a.open, replaced = a.replaced and k == 1, rect = a.rect }; end end
        i = i + 1;
    end
    return frames, seq.hud;
end

-- (j, hot-flap) the 18:14:45-18:14:55 sequence as frames (10 a logged second): the window in front and its rect (comyn's
-- moving one, model by model), the hud list as logged; models of a window not in front are ignored
function PS.flap_frames(ev)
    local seq, hud, front, rect = {}, nil, nil, nil;
    local function secs(t) local h, m, s = t:match('(%d+):(%d+):(%d+)'); return tonumber(h) * 3600 + tonumber(m) * 60 + tonumber(s); end
    for _, e in ipairs(ev) do
        if (e.kind == 'hud') then hud = hud or e; end
        local nf, nr = nil, nil;
        if (e.kind == 'front' and e.name) then nf, nr = e.name, e.rect; end
        if (e.kind == 'model' and e.name and #e.rows > 0) then
            local x0, y0, x1, y1 = 1e9, 1e9, -1e9, -1e9;
            for _, r in ipairs(e.rows) do x0, y0, x1, y1 = math.min(x0, r.x0), math.min(y0, r.y0), math.max(x1, r.x1), math.max(y1, r.y1); end
            nf, nr = e.name, { x0 - 58, y0 - 66, x1 + 10, y1 + 6 };   -- (the window's frame round its rows, as comyn's 130,348-382,436 round 188,414-372,430)
            if (e.name == 'menuwind') then nr = { 822, 48, 934, 250 }; end
        end
        if (e.kind == 'other' and front == 'menuwind' and e.line:match('^%s+socialme%s+@')) then nf, nr = 'socialme', { 822, 48, 934, 250 }; end
        if (nf) then front, rect = nf, nr; seq[#seq + 1] = { secs = secs(e.t), front = front, rect = rect, rows = e.rows }; end
    end
    local frames = {};
    for i, a in ipairs(seq) do
        local b = seq[i + 1];
        local n = b and math.max(1, math.min(40, (b.secs - a.secs) * 10)) or 30;
        for _ = 1, n do frames[#frames + 1] = a; end
    end
    return frames, hud;
end

-- the settings: Onzozo's file where fullui's load_for reads it (xi.info.root .. config/addons/fullui/<name>.lua)
function PS.install_settings(root, name)
    os.execute("mkdir -p '" .. root .. "config/addons/fullui'");
    local src = assert(io.open(PS.FIX .. '/phone_rinna.lua', 'rb')); local s = src:read('*a'); src:close();
    local f = assert(io.open(root .. 'config/addons/fullui/' .. name .. '.lua', 'wb')); f:write(s); f:close();
end

return PS;
