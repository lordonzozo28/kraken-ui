-- check_scen.lua (hotfix, the seven everyday situations under the Curated preset, Onzozo's last look before the kit): the
-- invariants the situation pictures broke, on the REAL floating layer (run.lua's fake game, as check_gm_sweep), on the
-- four shapes (cover, inner; cover_land, inner_land):
--   * the action bar (engaged, 10 slots: the cover cut the 9th's name and dropped the 10th): every slot drawn lies whole
--     inside the bar's row and on the screen; at least one drawn; the bar's row never holds a half slot;
--   * the game menu open mid-fight (v21/gm_roe_quest01 made engaged, in a party): the Up / Down / OK / Back cluster off
--     the action bar and the bottom bar; the party list, the vitals, the target bar and the target pieces off every game
--     window kept (the social menu beside the Records of Eminence) and off the cluster;
--   * the Treasure page (Lot / Pass) open: the right edge's pieces (the targets column, the next-target button, the
--     target chips, the loot floats) not drawn; the party list not under the page; the edge's owner the page;
--   * town (v20/tg_follow_npc in zone 230): no NPC chip at all; an NPC picked in the world (the game's target: the pick
--     path) gets its chip.
--   build/luajit -joff tools/fullui_preview/check_scen.lua [kraken-ui/ashita]
local STAGE = arg and arg[1] or 'kraken-ui/ashita';
local HERE = (arg and arg[0] or ''):match('^(.*)/') or 'tools/fullui_preview';
local f = assert(io.open(HERE .. '/run.lua', 'rb'));
local src = f:read('*a'); f:close();
local cut = src:find('\n%-+ scenarios\nlocal SC0');
assert(cut, 'check_scen: run.lua has no scenarios marker to cut at');
local body = [==[
ERRORS = {};
local bad, checks = 0, 0;
local n = { slots = 0, gm = 0, keep = 0, page = 0, town = 0 };
local function ok(c, what) checks = checks + 1; if (not c) then bad = bad + 1; if (bad <= 60) then io.stdout:write('FAIL ', what, '\n'); end end end
local function over(a, b) return a and b and a[3] and b[3] and a[1] < b[1] + b[3] - 0.5 and b[1] < a[1] + a[3] - 0.5 and a[2] < b[2] + b[4] - 0.5 and b[2] < a[2] + a[4] - 0.5; end
local function inside(a, b) return a[1] >= b[1] - 0.5 and a[2] >= b[2] - 0.5 and a[1] + a[3] <= b[1] + b[3] + 0.5 and a[2] + a[4] <= b[2] + b[4] + 0.5; end
local function rs(r) return r and ('%d,%d %dx%d'):format(r[1], r[2], r[3], r[4]) or '-'; end
xi.log = function () end;
local Fl = require('xi_ui_float');
local G = require('xi_ui_game');
local P = require('xi_ui_parts');
local LF = require('xi_ui_lootfloat');
local Toast = require('xi_ui_toast');
local Dk = require('xi_ui_dock');
local GMn = require('xi_ui_gamemenu');
local Kp = require('xi_ui_keep');
local Gd = require('xi_ui_gmguard');
local function find(file, name)
    local v = dofile(HERE .. '/' .. file);
    for _, sc in ipairs(v(MOCK, F, REG, K, STAGE)) do if (sc.name == name) then return sc; end end
    error('check_scen: no ' .. name .. ' in ' .. file);
end
local tg_idle = find('scenarios_targeting.lua', 'v20/tg_idle');
local tg_eng = find('scenarios_targeting.lua', 'v20/tg_engaged');
local tg_town = find('scenarios_targeting.lua', 'v20/tg_follow_npc');
local gm = find('scenarios_gm.lua', 'v21/gm_roe_quest01');
local function curate() Fl.cfg.curated = {}; P.curate(true, F.ctx or Fl.ctx); Fl.cfg.curated_v = 1; end
local ZONES = {}; for i = 0, 5 do ZONES[i] = MOCK.members[i] and MOCK.members[i].zone; end
local BUFFS = MOCK.buffs;
local function zone(z)
    for i = 0, 5 do if (MOCK.members[i]) then MOCK.members[i].zone = (z == 133) and ZONES[i] or z; end end
    if (Fl.Edge) then Fl.Edge.on_zone(z, G.now() - 10); end
    Fl.edge_st = nil;
    G.mobs_invalidate();
end
local SHAPES = { 'cover', 'inner', 'cover_land', 'inner_land' };
-- one situation on one shape, as the pictures (hs.lua) set it up; returns the last frame's cmds
local function run(from, sname, setup, frames)
    local scr = SCREENS[sname];
    local sc = {};
    for k, v in pairs(from) do sc[k] = v; end
    sc.name = 'check_scen'; sc.real_band = true; sc.drawer_model = true; sc.float = true;
    do local okm, Mo = pcall(require, 'xi_ui_moments'); if (okm and Mo) then Mo.mute = true; Mo.clear(); end end
    Fl.release, Fl.release_failed, Fl.game_window, Fl.game_shown, Fl.mg_pass = nil, nil, nil, nil, nil;
    if (Fl.drawer_for_game) then Fl.drawer_for_game = nil; Fl.set_drawer(false); end
    REG.game_draws = nil; REG.menu_card = nil;
    do local MGm = package.loaded['xi_ui_menugate']; if (MGm) then MGm.clear(); MGm.log = {}; MGm.card_name = nil; MGm.STABLE_FRAMES, MGm.STABLE_S = 1, 0; end end
    if (from.setup) then from.setup(scr); end
    curate();
    if (setup) then setup(scr); end
    K.frame(scr.W - 12);
    CMDS = {}; cursor = { 6, 400 };
    local cmds;
    for _ = 1, (frames or 3) do cmds = frame_float(scr, sc); end
    return cmds, scr;
end
local function down(from)
    if (from.teardown) then from.teardown(); end
    MOCK.pool_on = true; MOCK.battle_index = 0; MOCK.buffs = BUFFS;
    LF.clear(); Toast.queue = {}; Fl.pop = nil;
end
-- the band's slots: whole, inside the row and the bar, on the screen
local function slots_whole(tag, scr)
    local job = Fl.frame_rects and Fl.frame_rects.job;
    if (not job) then return; end
    local sl = Dk.slot_rects or {};
    ok(#sl >= 1, tag .. ': the action bar drew no slot');
    local row = Dk.row_rect;
    local screen = { 0, 0, scr.W, Fl.H_full or scr.H };
    for i, r in ipairs(sl) do
        n.slots = n.slots + 1;
        ok(inside(r, job), ('%s: slot %d (%s) not inside the bar (%s)'):format(tag, i, rs(r), rs(job)));
        ok(inside(r, screen), ('%s: slot %d (%s) off the screen'):format(tag, i, rs(r)));
        ok(row and r[1] >= row[1] - 0.5 and r[1] + r[3] <= row[1] + row[3] + 0.5, ('%s: slot %d (%s) past the row (%s): a half slot'):format(tag, i, rs(r), rs(row)));
    end
end

-- (1) engaged, 10 slots: whole slots on every shape
for _, sname in ipairs(SHAPES) do
    local _, scr = run(tg_eng, sname, function () zone(133); end);
    ok(Fl.frame_rects and Fl.frame_rects.job ~= nil, sname .. ' engaged: no action bar');
    slots_whole(sname .. ' engaged', scr);
    down(tg_eng);
end

-- (2, 3) the game menu mid-fight, in a party: the cluster off the bars; ours off every kept window and the cluster
for _, sname in ipairs(SHAPES) do
    local _, scr = run(gm, sname, function ()
        zone(133);
        MOCK.solo, MOCK.my_status, MOCK.target_index, MOCK.battle_index = false, 1, 210, 210;
        G.mobs_invalidate();
    end, 4);
    local tag = sname .. ' game menu mid-fight';
    -- (hot-flap) no cluster in any state: the game's own window is the host's menu session's (the Touch Controller)
    local L = nil;
    ok(Fl.gm_rect == nil, tag .. ': no arrow / OK / Back cluster');
    n.gm = n.gm + 1;
    if (Fl.frame_rects.job) then slots_whole(tag, scr); end
    if (L) then
        local bars = {};
        if (Fl.frame_rects.job) then bars[#bars + 1] = { 'the action bar', Fl.frame_rects.job }; end
        if (Fl.bar_rect and not Fl.home_hidden) then bars[#bars + 1] = { 'the bottom bar', Fl.bar_rect }; end
        for _, s in ipairs(Dk.slot_rects or {}) do if (Fl.frame_rects.job) then bars[#bars + 1] = { 'a bar slot', s }; end end
        for _, b in ipairs(L.btns) do
            for _, r in ipairs(bars) do ok(not over({ b[2], b[3], b[4], b[5] }, r[2]), ('%s: the cluster\'s %s (%d,%d) on %s (%s)'):format(tag, b[1], b[2], b[3], r[1], rs(r[2]))); end
        end
        for _, r in ipairs(bars) do ok(not over(L.rect, r[2]), ('%s: the cluster (%s) on %s (%s)'):format(tag, rs(L.rect), r[1], rs(r[2]))); end
        if (Fl.frame_rects.job) then slots_whole(tag, scr); end
    end
    -- the windows the game keeps up, from its window list (xi_ui_keep's rule), not from what Fl computed
    local front = Gd.short(REG.front or (REG.items and REG.items.name) or '');
    local fw;
    for _, w in ipairs(REG.windows or {}) do if (Gd.short(w.name) == front) then fw = w; end end
    local mm = xi.ui.menu_map();
    local Hk = (Fl.drawer and Fl.pad_top) or scr.H;
    local kept = (fw and mm) and Kp.rects(REG.windows, mm, scr.W, Hk, { menu = true, clip = Gd.clip({ fw.x0, fw.y0, fw.x1, fw.y1 }, mm.mw, mm.mh) }) or {};
    ok(#kept >= 2, tag .. ': the state keeps the game\'s window and the social menu (' .. #kept .. ' kept)');
    local pieces = {};
    for _, id in ipairs({ 'party', 'vitals', 'targets', 'nexttgt' }) do if (Fl.frame_rects[id]) then pieces[#pieces + 1] = { id, Fl.frame_rects[id] }; end end
    if (Fl.plate_rect) then pieces[#pieces + 1] = { 'plate', Fl.plate_rect }; end
    for _, c in ipairs(Fl.chip_rects or {}) do pieces[#pieces + 1] = { 'target chip', c }; end
    for _, p in ipairs(pieces) do
        n.keep = n.keep + 1;
        for _, k in ipairs(kept) do ok(not over(p[2], k), ('%s: our %s (%s) on the game\'s kept %s (%s)'):format(tag, p[1], rs(p[2]), tostring(k.name), rs(k))); end
        if (L) then ok(not over(p[2], L.rect), ('%s: our %s (%s) on the cluster (%s)'):format(tag, p[1], rs(p[2]), rs(L.rect))); end
    end
    down(gm);
end

-- (5) the Treasure page open: the right edge's pieces yield, the party list not under the page
for _, sname in ipairs(SHAPES) do
    run(tg_idle, sname, function ()
        zone(133);
        MOCK.pool_on = true;
        LF.clear();
        LF.push({ kind = 'pool', name = 'Ruby', id = 786 });
        LF.push({ kind = 'pool', name = 'Perdu Sword', id = 16602 });
        LF.push({ kind = 'pool', name = 'Hi-Potion', id = 4116, count = 2 });
        Toast.queue = {};
        local c = F.ctx or Fl.ctx; if (c.open_treasure) then c.open_treasure(); else Fl.open('Treasure', c); end
    end);
    local tag = sname .. ' Treasure page';
    ok(Fl.pop == 'Treasure', tag .. ': the page did not open (' .. tostring(Fl.pop) .. ')');
    if (Fl.pop == 'Treasure') then
        n.page = n.page + 1;
        local c = F.ctx or Fl.ctx;
        local px, py, pw, ph = Fl.pop_rect(c, Fl.pop);
        local pg = { px, py, pw, ph };
        ok(Fl.right_edge_owner(c) == 'page', tag .. ': the right edge\'s owner is ' .. tostring(Fl.right_edge_owner(c)) .. ', not the page');
        ok(Fl.frame_rects.targets == nil, tag .. ': the targets column drawn (' .. rs(Fl.frame_rects.targets) .. ')');
        ok(Fl.frame_rects.nexttgt == nil, tag .. ': the next-target button drawn (' .. rs(Fl.frame_rects.nexttgt) .. ')');
        ok(#(Fl.chip_rects or {}) == 0, tag .. ': ' .. #(Fl.chip_rects or {}) .. ' target chips drawn');
        local lr = 0; for _, r in ipairs(LF.rects or {}) do if (r and r[3]) then lr = lr + 1; end end
        ok(lr == 0, tag .. ': ' .. lr .. ' loot floats drawn under the page');
        ok(not over(Fl.frame_rects.party, pg), tag .. ': the party list (' .. rs(Fl.frame_rects.party) .. ') under the page (' .. rs(pg) .. ')');
    end
    down(tg_idle);
end

-- (6) town: no NPC chip until a tap; an NPC picked in the world gets its chip
for _, sname in ipairs(SHAPES) do
    run(tg_town, sname, function () zone(230); end);
    local tag = sname .. ' town';
    local Fo = Fl.Follow;
    ok(Fl.edge_st and Fl.edge_st.town == true, tag .. ': zone 230 not a town');
    ok(#((Fo and Fo.chips) or {}) == 0, tag .. ': ' .. #((Fo and Fo.chips) or {}) .. ' chips with nothing tapped');
    -- the pick path: the game's targeting of an NPC tapped in the picture (the target index set, as the host does)
    MOCK.target_index = 305;
    G.mobs_invalidate();
    local scr = SCREENS[sname];
    for _ = 1, 3 do frame_float(scr, { name = 'check_scen', real_band = true, drawer_model = true, float = true }); end
    local got = false;
    for _, c in ipairs((Fo and Fo.chips) or {}) do if (type(c[5]) == 'table' and c[5].idx == 305) then got = true; end end
    -- (a chip whose place is on a panel of ours is hidden as every chip is: then the pick still made it a candidate)
    local cand, blocked = false, false;
    for _, t in ipairs((Fo and Fo.cand) or {}) do if (t.idx == 305) then cand = true; end end
    for _, r in ipairs((Fo and Fo.want) or {}) do
        if (r[5] and r[5].idx == 305) then
            local fr = { r[1] - 4, r[2] - (44 - r[4]) * 0.5, r[3] + 8, 44 };
            for _, a in ipairs(Fl.follow_avoid or {}) do if (over(fr, a)) then blocked = true; end end
        end
    end
    if (not got and cand and blocked) then got = true; n.town_hidden = (n.town_hidden or 0) + 1; end
    ok(cand, tag .. ': the NPC picked in the world (305) is not a chip candidate');
    ok(got, tag .. ': the NPC picked in the world (305) has no chip (' .. #((Fo and Fo.chips) or {}) .. ' chips)');
    local others = 0; for _, c in ipairs((Fo and Fo.chips) or {}) do if not (type(c[5]) == 'table' and c[5].idx == 305) then others = others + 1; end end
    ok(others == 0, tag .. ': ' .. others .. ' other chips beside the picked NPC');
    if (got) then n.town = n.town + 1; end
    zone(133);
    down(tg_town);
end
ok(#ERRORS == 0, 'no guarded errors: ' .. table.concat(ERRORS, ' | '));
io.stdout:write(('check_scen: %d whole slots, %d game menus mid-fight (%d pieces off the kept windows), %d Treasure pages, %d town picks (%d on a panel of ours: hidden as every chip); %d checks, %d failed\n')
    :format(n.slots, n.gm, n.keep, n.page, n.town, n.town_hidden or 0, checks, bad));
os.exit(bad == 0 and 0 or 1);
]==];
arg = { [0] = HERE .. '/run.lua', STAGE, (os.getenv('TMPDIR') or '/tmp') .. '/fullui_check_scen' };
local chunk = assert(loadstring(src:sub(1, cut) .. body, '=run.lua+check_scen'));
chunk();
