-- check_kmenu.lua (hot-kmenu, Onzozo's two phone screenshots, inner turned: the Kraken card's corner over the action tray,
-- rows with no picture, the modes mixed in with the places): the Kraken card open on the REAL floating layer (run.lua's
-- fake game, as check_phone), on the four phone shapes and the iPad's two (SCREENS_IPAD: fullui-ipad's numbers):
--   the card never over the action tray (put away while the card is open, back when it shuts), nor any other piece
--     of ours (the side pair, the target chips, the chevron, the capsule, the party, the chat tab ...) nor iOS's items;
--   no History, Wide Scan, Sortie or More row (Onzozo: their slash commands only); Gear Builder a row of its own;
--   every row a painted picture that ships (fullui/art/<name>.png), never a stand-in (S.PLACEHOLDER);
--   the modes their own segmented row (S.card's seg), apart from the places, "Game only" (the key still 'game');
--   the card shut: the tray back as it was.
-- States: idle with the tray on its 2-row page (2 pages, monsters near: i_edges_1751), and
-- engaged with a target (the target chips on the right edge). KMENU_PICS=<dir>: each state x shape's recording
-- (<state>_<shape>.json, for render_phone.py).
--   build/luajit -joff tools/fullui_preview/check_kmenu.lua [kraken-ui/ashita]
local STAGE = arg and arg[1] or 'kraken-ui/ashita';
local HERE = (arg and arg[0] or ''):match('^(.*)/') or 'tools/fullui_preview';
local f = assert(io.open(HERE .. '/run.lua', 'rb'));
local src = f:read('*a'); f:close();
local cut = src:find('\n%-+ scenarios\nlocal SC0');
assert(cut, 'check_kmenu: run.lua has no scenarios marker to cut at');
KMENU_HERE = HERE;
local body = [==[
ERRORS = {};
local PS = dofile(KMENU_HERE .. '/phone_states.lua');
local PICS = os.getenv('KMENU_PICS');
if (PICS) then os.execute("mkdir -p '" .. PICS .. "'"); end
local bad, checks = 0, 0;
local function ok(c, what) checks = checks + 1; if (not c) then bad = bad + 1; io.stdout:write('FAIL ', what, '\n'); end end
local function rs(r) return r and r[3] and ('%d,%d %dx%d'):format(r[1], r[2], r[3], r[4]) or '-'; end
xi.log = function () end;
local Fl = require('xi_ui_float');
local G = require('xi_ui_game');
local Sd = require('xi_ui_side');
local ROOT = (os.getenv('TMPDIR') or '/tmp/') .. '/fullui_kmenu_' .. tostring(os.time()) .. '/';
xi.info.root = ROOT;
PS.install_settings(ROOT, 'Rinna');
local ME = MOCK.members[0];
local SAVED = {}; for i = 0, 5 do SAVED[i] = MOCK.members[i]; end
local SAVED_MOBS = {}; for k, v in pairs(MOCK.mobs) do SAVED_MOBS[k] = v; end
-- the iPad Pro 13's two shapes (fullui-ipad's SCREENS_IPAD, the same numbers), when this tree's run.lua has none
local IPAD = rawget(_G, 'SCREENS_IPAD') or {
    ipad = { W = 1032, H = 1376, sy = 24, inset = 20, tablet = true },
    ipad_land = { W = 1376, H = 1032, sy = 0, inset = 20, land = true, side = 0, tablet = true },
};
local SHAPES = { 'inner_land', 'cover_land', 'inner', 'cover', 'ipad_land', 'ipad' };
local function screen(sn) if (IPAD[sn]) then return IPAD[sn]; end return PS.screen(SCREENS, sn); end

-- every piece of ours drawn this frame but the card: { id, rect }
local function pieces()
    local t = {};
    for id, r in pairs(Fl.frame_rects or {}) do if (type(r) == 'table' and r[3] and type(id) == 'string' and id ~= 'follow') then t[#t + 1] = { id, r }; end end
    if (Fl.plate_rect) then t[#t + 1] = { 'target bar', Fl.plate_rect }; end
    if (Fl.side_rect) then t[#t + 1] = { 'side pair', Fl.side_rect }; end
    for _, fr in ipairs(Fl.fan_rects or {}) do t[#t + 1] = { 'fan ' .. tostring(fr[5]), fr }; end
    for _, b in ipairs(Fl.fan_boxes or {}) do t[#t + 1] = { 'target button', { b[1], b[2], b[3] - b[1], b[4] - b[2] } }; end
    local Lg = package.loaded['xi_ui_log'];
    if (type(Lg) == 'table' and type(Lg.grip) == 'table' and Lg.grip[3]) then t[#t + 1] = { 'chat tab', Lg.grip }; end
    return t;
end
local function over(a, b) return a[1] < b[1] + b[3] - 0.5 and b[1] < a[1] + a[3] - 0.5 and a[2] < b[2] + b[4] - 0.5 and b[2] < a[2] + a[4] - 0.5; end

local function reset()
    for i = 0, 5 do MOCK.members[i] = SAVED[i]; end
    MOCK.members[0] = ME;
    for k in pairs(MOCK.mobs) do MOCK.mobs[k] = SAVED_MOBS[k]; end
    REG.windows, REG.front, REG.items, REG.replace, REG.cmds = nil, nil, nil, nil, {};
    Fl.pop, Fl.search, Fl.release, Fl.game_window, Fl.game_shown, Fl.mg_pass = nil, nil, nil, nil, nil, nil;
    Fl.side_open, Fl.side_more, Fl.band_full = nil, nil, nil;
    do local okm, Mo = pcall(require, 'xi_ui_moments'); if (okm and Mo) then Mo.mute = true; Mo.clear(); end end
end
local SC = { name = 'check_kmenu', real_band = true, drawer_model = true, float = true };
local function frames(scr, n) local cmds, g; for _ = 1, n or 4 do cmds, g = frame_float(scr, SC); end return cmds, g; end

-- the pictures: every row's file ships, none a stand-in, no two places alike (Mount / Dismount one picture)
do
    local rows = Sd.rows({ rest = true, run = true, mount = true, dismount = true }, 'touch', { tray_pages = 2 });
    local seen = {};
    for _, r in ipairs(rows) do
        local a = Sd.art(r.key);
        ok(a ~= nil, 'a picture for ' .. r.label .. ' (' .. r.key .. ')');
        if (a) then
            ok(not Sd.PLACEHOLDER[a], r.label .. ': ' .. a .. ' is a stand-in, not its picture');
            local fh = io.open(STAGE .. '/addons/fullui/art/' .. a .. '.png', 'rb');
            ok(fh ~= nil, r.label .. ': the picture ' .. a .. '.png ships');
            if (fh) then local d = fh:read(64) or ''; fh:close(); ok(d:sub(1, 8) == '\137PNG\r\n\26\n', r.label .. ': ' .. a .. ' is a PNG'); end
            if (seen[a] and not (r.key:find('mount') and seen[a]:find('mount'))) then ok(false, r.label .. ' and ' .. seen[a] .. ' share ' .. a); end
            seen[a] = seen[a] or r.key;
        end
    end
    -- the modes: their own group, "Game only" (the key 'game' as saved settings and the host's /ui words have it)
    local m = {};
    for _, r in ipairs(rows) do if (r.group == 'mode') then m[#m + 1] = r.key .. '=' .. r.label; end end
    -- (Kraken UI, Onzozo 13 Dec: "only one menu") one row on the card: it opens the Kraken UI menu (the host's sheet)
    ok(#m == 1 and m[1]:match('^mode:menu=Mode: ') ~= nil, 'the modes: one row to the Kraken UI menu: ' .. table.concat(m, ','));
    ok(Sd.GAME_LABEL ~= 'Game only', 'the Game menu button keeps its own name');
end

frame_float(PS.SCREEN, SC);   -- (Onzozo's settings load on the first frame of ours)
local edges;
for _, st in ipairs(PS.STATES) do if (st.id == 'i') then edges = st; end end
assert(edges, 'check_kmenu: phone_states has no i_edges_1751');
local STATES = {
    { name = 'kmenu_idle', base = edges },
    { name = 'kmenu_engaged', base = edges, engaged = true },
};
local runs = 0;
for _, ks in ipairs(STATES) do
    for _, sn in ipairs(SHAPES) do
        local scr = screen(sn);
        reset();
        local st = {};
        for k, v in pairs(ks.base) do st[k] = v; end
        if (ks.engaged) then st.engaged, st.target = true, { idx = 410, name = 'Goblin Gambler', hpp = 72 }; end
        local okr, err = pcall(function ()
            PS.setup(st, { MOCK = MOCK, REG = REG, Fl = Fl, G = G }, scr);
            frames(scr, 4);
            local tj = Fl.frame_rects and Fl.frame_rects.job; local tray0 = tj and { tj[1], tj[2], tj[3], tj[4] } or nil;
            local tag = ks.name .. ' ' .. sn;
            ok(Fl.side_rect ~= nil, tag .. ': the side pair drawn');
            ok(tray0 ~= nil, tag .. ': the action tray up before the card');
            Fl.side_open = true;
            local cmds, g = frames(scr, 4);
            local cd = Fl.side_card_rect;
            ok(cd ~= nil and Fl.side_open, tag .. ': the card open');
            if (cd) then
                local W, H = scr.W, scr.H;
                ok(cd[1] >= 0 and cd[1] + cd[3] <= W and cd[2] >= 0 and cd[2] + cd[4] <= H, tag .. ': the card on the screen (' .. rs(cd) .. ')');
                ok(Fl.frame_rects.job == nil, tag .. ': the action tray put away under the card');
                local lab = {};
                for _, cl in ipairs(Fl.side_card.cells) do lab[#lab + 1] = cl.row.label; end
                local all = ',' .. table.concat(lab, ',') .. ',';
                for _, gone in ipairs({ 'History', 'Wide Scan', 'Sortie', 'More' }) do ok(not all:find(',' .. gone .. ',', 1, true), tag .. ': no ' .. gone .. ' row (' .. all .. ')'); end
                ok(all:find(',Gear Builder,', 1, true) ~= nil, tag .. ': Gear Builder a row of its own');
                for _, p in ipairs(pieces()) do
                    ok(not over(cd, p[2]), ('%s: the card %s over the %s %s'):format(tag, rs(cd), p[1], rs(p[2])));
                end
                for _, k in ipairs(Fl.keepout or {}) do ok(not over(cd, k), tag .. ': the card over iOS\'s ' .. rs(k)); end
                -- the modes: a row of their own under the places, every place cell above it
                local c = Fl.side_card;
                ok(c and c.seg and #c.seg == 1, tag .. ': the modes one row to the Kraken UI menu (' .. tostring(c and c.seg and #c.seg) .. ')');
                if (c and c.seg) then
                    local top = math.huge; for _, s in ipairs(c.seg) do top = math.min(top, s[2]); ok(s[4] >= 44 and s.row.group == 'mode', tag .. ': ' .. s.row.label .. ' a mode, a finger tall'); end
                    for _, cl in ipairs(c.cells) do ok(cl.row.group ~= 'mode' and cl[2] + cl[4] + 6 <= top, tag .. ': ' .. cl.row.label .. ' above the modes'); end
                end
                for _, cl in ipairs(c and c.cells or {}) do ok(cl[4] >= 40 and cl[1] >= cd[1] and cl[1] + cl[3] <= cd[1] + cd[3] + 0.5 and cl[2] + cl[4] <= cd[2] + cd[4] + 0.5, tag .. ': ' .. cl.row.label .. ' inside the card, a finger tall'); end
            end
            if (PICS) then pcall(save, ks.name .. '_' .. sn, scr, cmds, g); end
            -- shut: the tray as it was
            Fl.side_open, Fl.side_more = nil, nil;
            frames(scr, 3);
            local t1 = Fl.frame_rects and Fl.frame_rects.job;
            ok(t1 ~= nil and tray0 ~= nil and math.abs(t1[1] - tray0[1]) < 1 and math.abs(t1[2] - tray0[2]) < 1, tag .. ': the card shut, the tray back (' .. rs(t1) .. ' was ' .. rs(tray0) .. ')');
        end);
        if (not okr) then ok(false, ks.name .. ' ' .. sn .. ': ran (' .. tostring(err) .. ')'); end
        runs = runs + 1;
    end
end
for _, e in ipairs(ERRORS) do io.stdout:write('FAIL guarded error: ', e, '\n'); bad = bad + 1; end
os.execute("rm -rf '" .. ROOT .. "'");
io.stdout:write(('check_kmenu: %d state x shape runs, %d checks, %d failed\n'):format(runs, checks, bad));
os.exit(bad == 0 and 0 or 1);
]==];
arg = { [0] = HERE .. '/run.lua', STAGE, os.getenv('KMENU_PICS') or ((os.getenv('TMPDIR') or '/tmp') .. '/fullui_check_kmenu') };
local chunk = assert(loadstring(src:sub(1, cut) .. body, '=run.lua+check_kmenu'));
chunk();
