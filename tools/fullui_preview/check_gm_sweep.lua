-- check_gm_sweep.lua (hotfix gm, Onzozo's 12-11e phone: the Records of Eminence window, quest00 then quest01, drawn by the
-- game with rows Full UI could not read, came up with NO control cluster, and our capsule, a status chip and the "<"
-- on its title, our tray / Rest / bar over the game's chat window the host showed with it). The invariant, swept on the
-- REAL floating layer (run.lua's fake game, as check_gamemenu): a window the game draws in front (xi.ui.items()
-- game_draws) => the cluster up beside it, >= 44 pt, on the screen, off the window; nothing of ours on the window, on
-- the chat window shown with it, or on the cluster (gm_rules.lua). Swept over:
--   * EVERY window name in generated/fullui_names.inc, and one no table knows;
--   * the four shapes (cover, inner portrait; cover_land, inner_land);
--   * 0 rows read (the phone's quest01), one row, several rows; a page of ours left open from before (a stale F.pop);
--   * the window where the phone had it (16,48-382,296 of the 950 x 668 menu layer), at the right (822,48-934,250),
--     a big centred one; with the phone's HUD windows (its "hud windows:" line) and its chat window.
-- Every name in every shape with one of the cases (in turn); the phone's quest00 / quest01, a menu, a talk-ish window
-- and the unknown name with every case.
--   build/luajit tools/fullui_preview/check_gm_sweep.lua [kraken-ui/ashita]
local STAGE = arg and arg[1] or 'kraken-ui/ashita';
local HERE = (arg and arg[0] or ''):match('^(.*)/') or 'tools/fullui_preview';
local f = assert(io.open(HERE .. '/run.lua', 'rb'));
local src = f:read('*a'); f:close();
local cut = src:find('\n%-+ scenarios\nlocal SC0');
assert(cut, 'check_gm_sweep: run.lua has no scenarios marker to cut at');
local body = [==[
ERRORS = {};
local bad, checks, frames_n = 0, 0, 0;
local function ok(c, what) checks = checks + 1; if (not c) then bad = bad + 1; if (bad <= (tonumber(os.getenv('GM_FAILS') or '') or 40)) then io.stdout:write('FAIL ', what, '\n'); end end end
local Fl = require('xi_ui_float');
local GMn = require('xi_ui_gamemenu');
local Rg = dofile(HERE .. '/gm_rules.lua');
xi.log = function () end;
xi.ui.row_tap = function () return true; end
local MW, MH = 950, 668;
local MM = { x0 = 0, y0 = 0, x1 = 1, y1 = 1, u0 = 0, v0 = 0, u1 = 1, v1 = 1, mw = MW, mh = MH, seen = true };
xi.ui.menu_map = function () return MM; end
local HUD = {
    { name = 'menu    helpwind', x0 = 130, y0 = 16, x1 = 820, y1 = 46 }, { name = 'menu    titlewin', x0 = 16, y0 = 16, x1 = 128, y1 = 46 },
    { name = 'menu    partywin', x0 = 822, y0 = 558, x1 = 934, y1 = 652 }, { name = 'menu    netstat ', x0 = 822, y0 = 16, x1 = 934, y1 = 46 },
    { name = 'menu    buff    ', x0 = 142, y0 = 48, x1 = 382, y1 = 52 }, { name = 'menu    logwindo', x0 = 16, y0 = 550, x1 = 382, y1 = 652 },
    { name = 'menu    targetwi', x0 = 822, y0 = 512, x1 = 934, y1 = 556 } };
local RECTS = { left = { 16, 48, 382, 296 }, right = { 822, 48, 934, 250 }, centre = { 250, 150, 700, 450 } };
local RECT_ORDER = { 'left', 'right', 'centre' };
-- every layout name the game's tables know
local NAMES, seen = {}, {};
for n in io.open('generated/fullui_names.inc'):read('*a'):gmatch('{ "([%w_]+)", %d+,') do if (not seen[n]) then seen[n] = true; NAMES[#NAMES + 1] = n; end end
NAMES[#NAMES + 1] = 'zzunknwn';   -- (no table knows it)
ok(#NAMES > 150, 'the names table read (' .. #NAMES .. ' names)');
local function pad8(n) return n .. string.rep(' ', math.max(0, 8 - #n)); end
local EXTRA = nil;   -- (hotfix) more windows the game keeps up with the one in front (the engaged pass: its social menu)
local function setup(scr, name, rows, rect)
    local R = RECTS[rect];
    local w = {};
    for _, h in ipairs(HUD) do w[#w + 1] = h; end
    for _, h in ipairs(EXTRA or {}) do w[#w + 1] = h; end
    w[#w + 1] = { name = 'menu    ' .. pad8(name), x0 = R[1], y0 = R[2], x1 = R[3], y1 = R[4], front = true };
    REG.windows = w;
    local t = { name = 'menu    ' .. pad8(name), kind = 0, pager = false, game_draws = true };
    local rh = 22;
    for i = 1, rows do t[i] = { item = i, cap = '', x0 = R[1] + 8, y0 = R[2] + 20 + (i - 1) * rh, x1 = R[3] - 8, y1 = R[2] + 20 + i * rh, cursor = i == 1 }; end
    REG.items = t;
    REG.front = 'menu    ' .. pad8(name);
end
local function clear(scr)
    REG.items, REG.front, REG.windows = nil, nil, nil;
    Fl.pop, Fl.search = nil, nil;
    Fl.release, Fl.release_failed, Fl.game_window = nil, nil, nil;
    frame_float(scr, { name = 'gmsweep', drawer_model = true });
end
local NEVER_CL = {};   -- (fix2) never the cluster: the action menus (always our fan) and the windows that take no cursor
for n in pairs(Fl.REPLACED_ALWAYS or {}) do NEVER_CL[n] = true; end
for n in pairs(require('xi_ui_gmguard').NEVER or {}) do NEVER_CL[n] = true; end
local function case(sname, name, rows, stale, rect)
    local scr = SCREENS[sname];
    if (NEVER_CL[name]) then
        clear(scr);
        setup(scr, name, rows, rect);
        for _ = 1, 3 do frame_float(scr, { name = 'gmsweep', drawer_model = true }); frames_n = frames_n + 1; end
        ok(not Fl.gm_on() and Fl.gm_front == nil, sname .. ' ' .. name .. ': never the cluster (game_draws too)');
        Fl.fan_open = nil;
        clear(scr);
        return;
    end
    clear(scr);
    if (stale) then Fl.pop = 'Menu'; Fl.open_t = MOCK.clock - 5; end
    setup(scr, name, rows, rect);
    for _ = 1, 3 do frame_float(scr, { name = 'gmsweep', drawer_model = true }); frames_n = frames_n + 1; end
    local tag = ('%s %s, %d rows%s, %s'):format(sname, name, rows, stale and ', a stale page' or '', rect);
    ok(Fl.pop == nil, tag .. ': no page of ours left over the game\'s window (' .. tostring(Fl.pop) .. ')');
    local H = (Fl.drawer and Fl.pad_top) or scr.H;
    local errs = Rg.check(Fl, GMn, scr, REG.windows, MM, name, H);
    ok(#errs == 0, tag .. ': ' .. table.concat(errs, '; '));
    clear(scr);
    ok(not Fl.gm_on() or Fl.gm_frame == nil or Fl.gm_front == nil, tag .. ': the window gone, the guard off');
end
MOCK.solo, MOCK.alliance_on, MOCK.my_status, MOCK.target_index = true, false, 0, 0;
local SHAPES = { 'cover', 'inner', 'cover_land', 'inner_land' };
local ROWS = { 0, 1, 5 };
-- every name, every shape: the cases in turn
local k = 0;
for _, name in ipairs(NAMES) do
    for _, sname in ipairs(SHAPES) do
        k = k + 1;
        case(sname, name, ROWS[k % 3 + 1], k % 4 == 0, RECT_ORDER[math.floor(k / 3) % 3 + 1]);
    end
end
-- the phone's own and a few kinds: every case
for _, name in ipairs({ 'quest00', 'quest01', 'menuwind', 'query', 'zzunknwn' }) do
    for _, sname in ipairs(SHAPES) do
        for _, rows in ipairs(ROWS) do
            for _, stale in ipairs({ false, true }) do
                for _, rect in ipairs(RECT_ORDER) do case(sname, name, rows, stale, rect); end
            end
        end
    end
end
-- (hotfix, the cover mid-fight: the cluster's Back and Down on the action bar, the party list on the social menu, the bar's
-- 9th slot cut) engaged, in a party, the target up, the action bar and (Curated) the bottom bar; with the social menu kept
-- beside the window (at the right, where the party list sits; the game window's own place in turn). gm_rules: the cluster
-- off the action bar and the bottom bar, the party list / vitals / target bar / target pieces off every kept window
local eng_n, eng_slots = 0, 0;
do
    local Dk = require('xi_ui_dock');
    local Ec = Fl.Edge;
    MOCK.solo, MOCK.alliance_on, MOCK.my_status, MOCK.target_index, MOCK.battle_index = false, false, 1, 210, 210;
    G = G or require('xi_ui_game');
    for _, cur in ipairs({ true, false }) do
        Fl.cfg.menu_curated = cur;
        for _, social in ipairs({ { name = 'menu    socialme', x0 = 822, y0 = 48, x1 = 934, y1 = 300 }, false }) do
            EXTRA = social and { social } or nil;
            for _, name in ipairs({ 'quest01', 'menuwind', 'zzunknwn' }) do
                for _, sname in ipairs(SHAPES) do
                    for _, rows in ipairs({ 0, 5 }) do
                        for _, rect in ipairs(RECT_ORDER) do
                            if (not (social and rect == 'right')) then
                                MOCK.solo, MOCK.my_status, MOCK.target_index, MOCK.battle_index = false, 1, 210, 210;
                                require('xi_ui_game').mobs_invalidate();
                                case(sname, name, rows, false, rect);
                                eng_n = eng_n + 1;
                            end
                        end
                    end
                end
            end
        end
    end
    EXTRA = nil;
    Fl.cfg.menu_curated = false;
    MOCK.solo, MOCK.my_status, MOCK.target_index, MOCK.battle_index = true, 0, 0, 0;
end
-- (hotfix fix2, Onzozo's 13:56 phone) the negative: a window one of our replacements takes over (the host's xi.ui.lifted
-- page: the fan for playermo, a page for the rest) is never in front for the guard - no cluster, no rowtap, no keep-off,
-- in every shape; and one frame in front is not enough for the cluster (hysteresis: F.GM_HOLD frames)
local neg_n = 0;
do
    for _, sname in ipairs(SHAPES) do
        for _, rp in ipairs({ { 'playermo', 'Actions' }, { 'attackmo', 'Actions' }, { 'inventor', 'Bags' }, { 'equip', 'Equipment' }, { 'mgcmenu', 'Magic' } }) do
            local scr = SCREENS[sname];
            clear(scr);
            setup(scr, rp[1], 5, 'left');
            REG.items.game_draws = nil;   -- (as the phone: the host's own model, not left to the game)
            REG.replace = rp[2];
            local any = false;
            for _ = 1, 3 do frame_float(scr, { name = 'gmsweep', drawer_model = true }); frames_n = frames_n + 1; if (Fl.gm_on() or Fl.gm_front ~= nil or #(Fl.gm_keep or {}) > 0) then any = true; end end
            for _, k in ipairs(Fl.game_keep or {}) do if (k.name == rp[1]) then any = true; end end
            ok(not any, sname .. ' ' .. rp[1] .. ' replaced by our ' .. rp[2] .. ': no cluster, no keep-off');
            Fl.pop, Fl.fan_open = nil, nil;
            neg_n = neg_n + 1;
        end
        -- a window the host leaves (no page), one frame in front then gone: no cluster that frame
        local scr = SCREENS[sname];
        clear(scr);
        setup(scr, 'quest01', 0, 'left');
        REG.items.game_draws = nil;
        frame_float(scr, { name = 'gmsweep', drawer_model = true });
        ok(not Fl.gm_on() and Fl.gm_front == nil, sname .. ' quest01 one frame: no cluster yet (hysteresis)');
        frame_float(scr, { name = 'gmsweep', drawer_model = true });
        ok(Fl.gm_front ~= nil, sname .. ' quest01 two frames: the cluster');
        clear(scr);
        ok(not Fl.gm_on() and #(Fl.gm_keep or {}) == 0 and #(Fl.game_keep or {}) == 0, sname .. ' quest01 gone: the cluster and the keep-off off the same frame');
    end
end
-- the module alone: the rule's other ways in (a failed release, the host's "raw", the window list), and its outs
do
    local Gd = require('xi_ui_gmguard');
    local wins = { { name = 'menu    quest01 ', x0 = 16, y0 = 48, x1 = 382, y1 = 296, front = true } };
    local d = Gd.decide({ items = { name = 'menu    quest01 ', game_draws = true }, wins = wins });
    ok(d and d.short == 'quest01' and d.rows == 0 and d.win and d.win[1] == 16, 'Gd: game_draws with 0 rows is the game\'s own, its rect from the list');
    ok(Gd.decide({ items = { name = 'menu    quest01 ' }, front = 'menu    quest01', wins = wins }).why == 'windows', 'Gd: the window list alone');
    ok(Gd.decide({ items = { name = 'menu    quest01 ' }, front = 'menu    quest01', wins = wins, busy = true }) == nil, 'Gd: not mid-walk of the menu driver');
    ok(Gd.decide({ items = { name = 'menu    quest01 ' }, front = 'menu    quest01', wins = wins, ours = function () return true; end }) == nil, 'Gd: not a window of ours');
    ok(Gd.decide({ items = {}, front = 'quest01', failed = true }).why == 'release', 'Gd: a failed release');
    ok(Gd.decide({ items = {}, shown = 'raw', shown_name = 'quest01' }).why == 'game_shown', 'Gd: the host\'s "raw"');
    ok(Gd.decide({ items = {}, shown = 'raw', shown_name = 'logwindo' }) == nil, 'Gd: never the HUD');
    ok(Gd.decide({ items = {}, front = 'inline', wins = { { name = 'menu    inline', front = true } } }) == nil, 'Gd: never the chat line');
    local c = Gd.clip({ 16, 48, 382, 296 }, MW, MH);
    ok(c[1] == 8 and c[2] == 20 and c[3] == 475 and c[4] == MH, 'Gd.clip: as the host (8,20-475,668)');
    ok(Gd.stale(1, 2) and not Gd.stale(1.8, 2), 'Gd.stale: 0.5 s grace');
end
ok(#ERRORS == 0, 'no guarded errors: ' .. table.concat(ERRORS, ' | '));
-- (fix2, Onzozo 19:18Z: blips) the blink detector over window sequences in all four shapes: a game window up for a while
-- (its cluster, our pieces kept off it: the window is their replacement), one flickering for a frame (the guard's
-- GM_HOLD keeps our pieces), a list lifted for a frame, a replaced playermo for 1 frame: no piece of ours gone 1..3
-- frames between two frames it is up. (A game window up 2 frames or more is drawn by the game in our pieces' place:
-- they give way to it at once, so it never sits over them; that is a replacement, not a blip)
do
    local blips = {};
    for _, sname in ipairs({ 'inner', 'cover', 'inner_land', 'cover_land' }) do
        local scr = SCREENS[sname];
        local seen, f = {}, 0;
        local function step()
            frame_float(scr, { name = 'gmsweep_blink', drawer_model = true }); frames_n = frames_n + 1; f = f + 1;
            local v = {};
            for id, r in pairs(Fl.frame_rects or {}) do if (type(id) == 'string' and type(r) == 'table' and r[3] and id ~= 'follow') then v[id] = true; end end
            if (Fl.side_rect) then v.side = true; end
            for id in pairs(v) do local s0 = seen[id]; if (s0 and s0.gone and not s0.repl and f - s0.last - 1 >= 1 and f - s0.last - 1 <= 3) then blips[#blips + 1] = sname .. ' ' .. id .. ' ' .. (f - s0.last - 1) .. 'f after ' .. tostring(CUR_W) .. ' at ' .. f; end seen[id] = { last = f }; end
            for id, s0 in pairs(seen) do if (not v[id]) then s0.gone = true; if (Fl.fan_open or Fl.pop) then s0.repl = true; end end end
        end
        local function off() REG.items, REG.front, REG.windows, REG.replace = nil, nil, nil, nil; Fl.pop = nil; Fl.fan_open = nil; end
        off(); for _ = 1, 6 do step(); end
        for _, w in ipairs({ { 'quest01', 12 }, { 'quest01', 1 }, { 'mcresult', 1 }, { 'configwi', 10 }, { 'configwi', 1 } }) do
            setup(scr, w[1], 5, 'left'); CUR_W = w[1] .. ' x' .. w[2];
            for _ = 1, w[2] do step(); end
            off();
            for _ = 1, 10 do step(); end
        end
        setup(scr, 'playermo', 7, 'left'); REG.replace = 'Actions'; step(); off(); for _ = 1, 10 do step(); end
    end
    ok(#blips == 0, 'no blips over the window sequences (' .. table.concat(blips, ', ', 1, math.min(#blips, 8)) .. ')');
end
io.stdout:write(('check_gm_sweep: %d names, %d frames, %d checks (%d engaged in a party, %d replaced, %d keep-off pieces), %d failed\n'):format(#NAMES, frames_n, checks, eng_n, neg_n, Rg.kept_n or 0, bad));
os.exit(bad == 0 and 0 or 1);
]==];
arg = { [0] = HERE .. '/run.lua', STAGE, (os.getenv('TMPDIR') or '/tmp') .. '/fullui_gm_sweep' };
local chunk = assert(loadstring(src:sub(1, cut) .. body, '=run.lua+check_gm_sweep'));
chunk();
