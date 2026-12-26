-- check_curated.lua (curate, Onzozo 11 Dec: "purely be a full UI overhaul on everyday actions, but when you want to get
-- into menus we let the game display that normally") the Curated preset (xi_ui_parts P.curate, Layout > Customize), on
-- the REAL Full UI (run.lua's fake game, as check_roe):
--   not the default; on: every OURS part Full UI's, every GAME part the game's, the Short Menu on;
--   each GAME Menu entry routes to the game's own window (ctx.open_menu as the game's own, or the menu driver for RoE),
--     each OURS entry to Full UI's page; Trusts: no page, the Magic list; the Menu shows Full UI's pages + Game menu;
--   the other game windows: no sheet of ours claims them (market, job change, the world's);
--   off ("Back to how it was"): every cfg value exactly as before, from the defaults and from a hand-set start
--     (values changed, keys that had none), and on twice is still one undo.
--   build/luajit -joff tools/fullui_preview/check_curated.lua [kraken-ui/ashita]
local STAGE = arg and arg[1] or 'kraken-ui/ashita';
local HERE = (arg and arg[0] or ''):match('^(.*)/') or 'tools/fullui_preview';
local f = assert(io.open(HERE .. '/run.lua', 'rb'));
local src = f:read('*a'); f:close();
local cut = src:find('\n%-+ scenarios\nlocal SC0');
assert(cut, 'check_curated: run.lua has no scenarios marker to cut at');
local body = [==[
local bad, checks = 0, 0;
local function ok(c, what) checks = checks + 1; if (not c) then bad = bad + 1; io.stdout:write('FAIL ', what, '\n'); end end
local Fl = require('xi_ui_float');
local Menu = require('xi_ui_menu');
local P = require('xi_ui_parts');
local c = Fl.cfg;
c.curated_v = 0;   -- (run.lua's players had the first run; this one has not)
local function copy(v) if (type(v) ~= 'table') then return v; end local t = {}; for k, x in pairs(v) do t[k] = copy(x); end return t; end
local function snap() local t = {}; for k, v in pairs(c) do if (k ~= 'curated' and k ~= 'curated_v' and k ~= 'hinted') then t[k] = copy(v); end end return t; end
local function diff(a, b)
    local out = {};
    for k, v in pairs(a) do if (not P.same(v, b[k])) then out[#out + 1] = k; end end
    for k in pairs(b) do if (a[k] == nil) then out[#out + 1] = k; end end
    table.sort(out);
    return table.concat(out, ', ');
end

-- the first run of this build: Curated once, said once (before it: today's full set)
ok(type(c.curated) == 'table' and not P.curated(c) and c.curated_v == 0, 'before the first run: Curated off, not yet run');
ok(P.preset_now(c) == 'everything', 'before the first run: the Everything preset (' .. P.preset_now(c) .. ')');
local src_f = io.open(STAGE .. '/addons/libs/xi_ui_float.lua'):read('*a');
for _, k in ipairs({ 'curated = {}', 'windows = ', 'menu_curated = ', 'curated_v = 0' }) do ok(src_f:find(k, 1, true), 'a default in xi_ui_float (kept at a restart): ' .. k); end
ok(src_f:find('Pp.first_run(ctx', 1, true), 'xi_ui_float runs the first run once the character\'s settings are read');
-- the Menu routes: a fake ctx that records what an entry opened
local REC = {};
local rctx = setmetatable({ pages = F.ctx.pages or {}, pop_open = function (p) REC[#REC + 1] = { 'page', p }; end,
    open_menu = function (n, l, own) REC[#REC + 1] = { 'game', n, own }; end,
    open_driven = function (n, l, o) REC[#REC + 1] = { 'driven', n }; return true; end,
    expand = function () end, pop_close = function () end }, { __index = F.ctx });
local gm = xi.ui.game_menu;
xi.ui.game_menu = function () REC[#REC + 1] = { 'ENTER (xi.ui.game_menu)', 'action menu' }; end   -- (hot-range: never, it targets)
local ogm = Menu.open_game_menu;   -- (hot-range) the main menu's one way: recorded as the game's menuwind
Menu.open_game_menu = function () REC[#REC + 1] = { 'game', 'menuwind', true }; end
local function route(label)
    REC = {};
    local e = (label == 'Game menu') and nil or Menu.stub_entry(label);
    if (label == 'Game menu') then for _, x in ipairs(Menu.ENTRIES) do if (x.game_menu) then e = x; end end end
    if (e == nil) then return 'no entry'; end
    Menu.activate(rctx, e);
    local r = REC[1];
    if (r == nil) then return 'nothing'; end
    return r[1], r[2], r[3];
end
local function shown()
    local t = {};
    for _, s in ipairs(Menu.sections(setmetatable({ pool = {}, pop_open = rctx.pop_open, pages = rctx.pages }, { __index = F.ctx }))) do
        for _, it in ipairs(s.tiles or s.items or s) do if (type(it) == 'table' and it.label) then t[it.label] = true; end end
    end
    return t;
end
local GAME = { 'Quests', 'Missions', 'Key Items', 'Currencies', 'Records of Eminence', 'Linkshell', 'Merits', 'Macros', 'Config',
    'Search', 'Synthesis', 'Party', 'Standing', 'Status', 'Region Info', 'Game menu' };
local OURS = { Equipment = 'Equipment', Magic = 'Magic', Abilities = 'Abilities', Items = 'Bags', Map = 'Map', Travel = 'Travel' };

-- before: Full UI's pages where they are
local before_menu = shown();
ok(not before_menu['Game menu'], 'no Game menu entry while Curated is off');
local k0, p0 = route('Quests');
ok(k0 == 'page' and p0 == 'Progress', 'off: Quests opens the Progress page (' .. tostring(k0) .. ' ' .. tostring(p0) .. ')');

-- on: the first run
local s0 = snap();
local said = {};
ok(P.first_run(F.ctx, function (l) said[#said + 1] = l; end) == true and P.curated(c) and c.curated_v == P.CURATED_V, 'the first run turns Curated on');
ok(#said == 1 and said[1] == 'Full UI: the curated layout is on. Layout > Customize > Preset to switch back.', 'and says so in one line');
ok(P.first_run(F.ctx, function (l) said[#said + 1] = l; end) == false and #said == 1, 'only once');
ok(P.preset_now(c) == 'curated', 'the Curated preset now');
for _, id in ipairs(P.CURATED.ours) do local p = P.BY[id]; ok(p ~= nil, 'part ' .. id); if (p and not P.why_not(p, c)) then ok(P.is_ours(p, c), 'ours: ' .. id); end end
for _, id in ipairs(P.CURATED.game) do local p = P.BY[id]; ok(p ~= nil, 'part ' .. id); if (p and not P.why_not(p, c)) then ok(not P.is_ours(p, c), 'the game\'s: ' .. id); end end
ok(c.menus ~= 'auto' and c.roe_page == 'game' and c.windows == 'game' and c.menu_curated == true, 'RoE, other windows the game\'s; NPC menus the game\'s own window (hot-fuback, Onzozo: "Game window."; the preset leaves the setting); the Short Menu');
-- (fix2) the 12-11f profile (curated_v 1, menus = "native" written by the preset, its memory "auto"): put back, once
do
    local u = { curated_v = 1, menus = 'native', curated = { on = true, was = { menus = 'auto', windows = 'ours' } }, windows = 'game' };
    ok(P.upgrade(u) and u.curated_v == P.CURATED_V and u.menus == 'native' and u.curated.was.menus == nil and u.windows == 'game', 'the 12-11f profile upgraded: NPC menus stay the game\'s own window (hot-fuback, Onzozo: "Game window."; was: back to "auto")');
    local u2 = { curated_v = 1, menus = 'native', curated = { on = true, was = { windows = 'ours' } } };
    ok(P.upgrade(u2) and u2.menus == 'native', 'a "native" the player chose (not the preset\'s) stays');
    ok(not P.upgrade({ curated_v = 2, menus = 'native' }), 'upgraded once');
end
for _, l in ipairs(GAME) do
    local k, n, own = route(l);
    ok((k == 'game' and own == true and type(n) == 'string') or (k == 'game' and (l == 'Linkshell' or l == 'Region Info')) or (k == 'driven' and n == 'quest00'),
        ('GAME %s -> the game\'s window (%s %s %s)'):format(l, tostring(k), tostring(n), tostring(own)));
end
for l, pg in pairs(OURS) do
    local k, n = route(l);
    ok(k == 'page' and n == pg, ('OURS %s -> Full UI\'s %s (%s %s)'):format(l, pg, tostring(k), tostring(n)));
end
local kt, nt = route('Trusts');
ok(kt == 'page' and nt == 'Magic', 'Trusts: no page of its own, the Magic list (' .. tostring(kt) .. ' ' .. tostring(nt) .. ')');
local m = shown();
ok(m['Game menu'], 'the Menu has Game menu');
for l in pairs(m) do ok(P.SHORT_MENU[l], 'the Menu shows only its own: ' .. l); end
local MENU = { 'Magic', 'Abilities', 'Layout', 'Game menu', 'Items', 'Equipment', 'Map' };   -- (fix2: no bar, they stay)
ok(P.BAR_BUILT == false, 'no bottom bar under any preset (Onzozo 19:18Z): Items, Equipment, Map stay in the Menu');
local more = {};
for l in pairs(P.MORE_MENU) do if (before_menu[l]) then MENU[#MENU + 1] = l; more[#more + 1] = l; end end   -- (the ones this build has)
local n = 0; for _ in pairs(m) do n = n + 1; end
ok(n == #MENU, ('the Menu: exactly %d entries (%d)'):format(#MENU, n));
for _, l in ipairs(MENU) do ok(m[l], 'the Menu has ' .. l); end
for _, l in ipairs({ 'Trusts', 'Quests', 'Progress', 'Linkshell', 'Merits', 'Config', 'Travel', 'Status', 'Treasure', 'Log out' }) do ok(not m[l], 'the Menu leaves out ' .. l); end
do   -- the More group: last, below Magic / Abilities / Layout / Game menu
    local secs = Menu.sections(setmetatable({ pool = {}, pop_open = rctx.pop_open, pages = rctx.pages }, { __index = F.ctx }));
    local last = secs[#secs];
    ok(#more == 0 or (last and last.header == 'More' and #last.tiles == #more), 'the More group last, with ' .. table.concat(more, ', '));
    ok(#more >= 1, 'More has the pages with no game window (' .. #more .. ')');   -- (hud review: Gear Builder; the rest by their commands)
end
ok(table.concat(P.BAR, ',') == 'Items,Equipment,Map,Menu', 'the bottom bar\'s order: Items, Equipment, Map, Menu');
-- the bar itself, drawn (the drawer model) in three shapes: its order, its moves only when they apply, every cell a tap
do
    local Bm = require('xi_ui_bar');
    ok(not Bm.on(c), 'Curated: no bottom bar');
    local FIELD = { zone = 102 };   -- (fix2) La Theine Plateau: a field, mounts allowed
    local function keys(st, place) local t = {}; for _, it in ipairs(Bm.items(st, false, place or FIELD)) do t[#t + 1] = it.key; end return table.concat(t, ','); end
    ok(keys(0) == 'rest,run,mount,page:Items,page:Equipment,page:Map,page:Menu,tray,pad', 'standing in a field: ' .. keys(0));
    -- (hotfix fix2, Onzozo: Rest, Run and Mount idle indoors) a town: no Mount; a Mog House: no Run, no Mount; a menu up: no Rest
    ok(keys(0, { zone = 243 }) == 'rest,run,page:Items,page:Equipment,page:Map,page:Menu,tray,pad', 'standing in Jeuno: no Mount (' .. keys(0, { zone = 243 }) .. ')');
    ok(keys(0, { zone = 243, mh = true }) == 'rest,page:Items,page:Equipment,page:Map,page:Menu,tray,pad', 'in a Mog House: Rest only (' .. keys(0, { zone = 243, mh = true }) .. ')');
    ok(keys(0, { zone = 102, menu = true }) == 'run,mount,page:Items,page:Equipment,page:Map,page:Menu,tray,pad', 'a menu up: no Rest');
    ok(keys(0, { zone = 147 }):find('mount') == nil, 'a dungeon (Beadeaux): no Mount');
    ok(Bm.mog_house({ { kind = 'npc', name = 'Moogle', dist = 4 } }) and not Bm.mog_house({ { kind = 'npc', name = 'Nomad Moogle', dist = 4 } })
        and not Bm.mog_house({ { kind = 'npc', name = 'Moogle', dist = 4 }, { kind = 'mob', name = 'Apex Bat', dist = 6 } }), 'a Mog House: the Moogle near, no monster');
    ok(Bm.art({ page = 'Items' }) == 'fan_Items' and Bm.art({ key = 'tray' }) == 'fan_Shortcuts' and Bm.art({ key = 'run' }) == nil, 'the bar\'s painted pictures');
    for _, it in ipairs(Bm.items(0, false, FIELD)) do
        local a = Bm.art(it);
        if (a) then local fh = io.open(STAGE .. '/addons/fullui/art/' .. a .. '.png', 'rb'); ok(fh ~= nil, 'the picture ' .. a .. ' ships'); if (fh) then fh:close(); end end
    end
    ok(keys(1) == 'page:Items,page:Equipment,page:Map,page:Menu,tray,pad', 'fighting: no moves (' .. keys(1) .. ')');
    ok(keys(33):find('^rest,') and not keys(33):find('mount'), 'resting: Stand, no Mount');
    ok(keys(85):find('run,dismount,', 1, true), 'mounted: Run, Dismount');
    -- (fix2) the side pair, drawn in all four shapes: the brand button and Game menu, 44 pt and more, low right, clear of
    -- the target buttons, the tray, the cluster and iOS's items; the card's rows; a tap on each page row opens it
    local Sd = require('xi_ui_side');
    for _, sn in ipairs({ 'inner', 'cover', 'inner_land', 'cover_land' }) do
        local scr = SCREENS[sn];
        local O = { name = 'curated_side', drawer_model = true };
        MOCK.my_status = 0; Fl.pop = nil; Fl.job_up = false; Fl.cfg.hinted = true; Fl.side_open = nil;
        for _ = 1, 3 do frame_float(scr, O); end
        local sr = Fl.side_rect;
        ok(sr ~= nil and Fl.bar_rect == nil, sn .. ': the side pair drawn, no bar');
        if (sr) then
            local W, H = Fl.W_now or scr.W, scr.H;
            ok(Sd.D >= 44 and sr[1] + sr[3] > scr.W * 0.6 and sr[2] + sr[4] > scr.H * 0.6, sn .. ': low in the bottom-right corner, 44 pt+ (' .. table.concat(sr, ',', 1, 4) .. ')');
            for _, r in ipairs({ Fl.cluster_rect, Fl.fan_rect, Fl.rects and Fl.rects.job }) do if (r and r[3]) then ok(not Sd.over(sr, r), sn .. ': clear of a piece of ours'); end end
            for _, k in ipairs(Fl.keepout or {}) do ok(not Sd.over(sr, k), sn .. ': clear of iOS\'s items'); end
            ok(sr[1] >= 0 and sr[1] + sr[3] <= scr.W and sr[2] >= 0 and sr[2] + sr[4] <= scr.H, sn .. ': on the screen');
            local function tap(x, y) frame_float(scr, { name = O.name, drawer_model = true, press = { x, y } }); frame_float(scr, { name = O.name, drawer_model = true, keep_touch = true }); end
            tap(sr[1] + Sd.D * 0.5, sr[2] + Sd.D * 0.5);
            ok(Fl.side_open == true and Fl.side_card ~= nil, sn .. ': a tap on ' .. Sd.BRAND .. ' opens its card');
            local cd = Fl.side_card;
            if (cd) then
                local labels = {};
                for _, cl in ipairs(cd.cells) do labels[#labels + 1] = cl.row.label; end
                local all = table.concat(labels, ',');
                -- (hot-edges) All actions (and Next tray page with 2+ tray pages): the tray's paging control's taps
                ok(all:find('^Items,Equipment,Map,Travel,Magic,Abilities,All actions,[%a ,]-Rest,Auto%-run') ~= nil and all:find('Trust sets,Layout,Gear Builder$') ~= nil, sn .. ': the card\'s rows (' .. all .. ')');
                -- (hot-kmenu) the modes their own segmented row, "Game only"
                local sg = {}; for _, cl in ipairs(cd.seg or {}) do sg[#sg + 1] = cl.row.label; end
                ok(#sg == 1 and sg[1]:match('^Mode: ') ~= nil, sn .. ': the modes\' row, one way to the Kraken UI menu (' .. table.concat(sg, ',') .. ')');
                ok(cd.x >= 0 and cd.x + cd.w <= scr.W and cd.y >= 0 and cd.y + cd.h <= sr[2] + 1, sn .. ': the card on the screen, above the pair');
                for _, cl in ipairs(cd.cells) do ok(cl[4] >= 40, sn .. ': ' .. cl.row.label .. ' a finger tall'); break; end
            end
            local want = { ['page:Items'] = 'Bags', ['page:Equipment'] = 'Equipment', ['page:Map'] = 'Map' };
            for key, pg in pairs(want) do
                Fl.pop = nil; Fl.side_open = true;
                for _ = 1, 2 do frame_float(scr, O); end
                local hitc; for _, cl in ipairs((Fl.side_card or {}).cells or {}) do if (cl.row.key == key) then hitc = cl; end end
                if (hitc) then tap(hitc[1] + hitc[3] * 0.5, hitc[2] + hitc[4] * 0.5); end
                local MapP = package.loaded['xi_ui_map'];
                local got = (key == 'page:Map' and MapP and MapP.ov ~= nil) and 'Map' or Fl.pop;
                ok(got == pg and not Fl.side_open, ('%s: %s opens %s (%s)'):format(sn, key, pg, tostring(got)));
                if (MapP and MapP.ov_close) then MapP.ov_close(); end
            end
            Fl.pop = nil; Fl.side_open = nil;
            for _ = 1, 2 do frame_float(scr, O); end
            local sr2 = Fl.side_rect or sr;
            tap(sr2[1] + Sd.D + Sd.GAP + Sd.D * 0.5, sr2[2] + Sd.D * 0.5);
            ok(not Fl.side_open, sn .. ': Game menu tapped (the card shut)');
            Fl.pop = nil;
            if (package.loaded['xi_ui_float'].GameMenu and package.loaded['xi_ui_float'].GameMenu.reset) then pcall(package.loaded['xi_ui_float'].GameMenu.reset); end
        end
    end
    -- the emblem: the Kraken Club's own icon by default, the render when asked and there, the item icon when it is not
    do
        local asked = {};
        local Gs = { item_icon = function (id) asked[#asked + 1] = id; return 'item' .. id; end };
        local As = { png = function (rel) if (rel == Sd.ART.brand) then return asked.render_there and 'render' or nil; end return 'png:' .. rel; end };
        ok(Sd.emblem({}, Gs, As) == 'item17440', 'the emblem: no render there, the Kraken Club item icon');
        ok(Sd.emblem({ kraken_emblem = 'item' }, Gs, As) == 'item17440', 'the emblem: item asked');
        ok(Sd.emblem({ kraken_emblem = 'render' }, Gs, As) == 'item17440', 'the emblem: render asked, no file: the item icon');
        asked.render_there = true;
        ok(Sd.emblem({ kraken_emblem = 'render' }, Gs, As) == 'render' and Sd.emblem({}, Gs, As) == 'render', 'the emblem: the render by default when there');
        ok(Sd.emblem({ kraken_emblem = 'item' }, Gs, As) == 'item17440', 'the emblem: item asked, the render there too');
        ok(Sd.emblem({ kraken_emblem = 'item' }, {}, As) == 'png:' .. Sd.ART.brand_stand_in, 'the emblem: no item icon (the preview): the stand-in');
        ok(Sd.BRAND == 'Kraken', 'the brand: Kraken (one constant)');
    end
    Fl.pop = nil;
end
-- Travel: the Map's third tab
local Mp = F.ctx.pages and F.ctx.pages.Map;
if (Mp and Mp.spec) then
    local sp = Mp.spec(F.ctx);
    ok(sp.tabs and sp.tabs[3] == 'Travel', 'the Map page has a Travel tab');
end
-- trusts: the saved sets as Magic's Trust actions and tray commands
local Tr = require('xi_ui_trusts');
local Ac = require('xi_ui_actions');
local oD, oS = Tr.DATA, Tr.STORE;
Tr.DATA = { trusts = {}, default_sets = {} }; Tr.STORE = { sets = { { name = 'Main', trusts = { 'Shantotto II', 'Kupipi', 'Ayame (UC)' } } } }; Tr.flush();
local rows = Ac.trust_set_rows(F.ctx);
ok(#rows == 2 and rows[1].tset and rows[1].title == 'Summon Main' and rows[2].save, 'the saved sets: Summon Main, Save trusts out as a set');
local st = Tr.set_by_name('main');
ok(st and table.concat(st.trusts, ',') == 'Shantotto II,Kupipi,Ayame (UC)', 'a set keeps its exact variants');
ok(Tr.summon_named('Main') == true and Tr.q and Tr.q.names[1] == 'Shantotto II' and Tr.q.i == 1, 'summon a set: the queue, one at a time, first Shantotto II');
ok(Tr.summon_named('Main') == false, 'not twice at once');
Tr.stop();
local Tray = require('xi_pg_tray');
Tr.DATA, Tr.STORE = oD, oS; Tr.flush();
-- the other windows: no sheet of ours claims them
local Mk, J, W = require('xi_ui_market'), require('xi_ui_jobs'), require('xi_ui_world');
local jw = next(J.WINDOWS or {});
ok(jw == nil or J.claims(jw) == false, 'job change: the game\'s window');
local wf = nil; for n in pairs(W.FAMILY or {}) do if (not (W.SHARED or {})[n]) then wf = n; break; end end
ok(wf == nil or W.claims(wf) == false, 'the world\'s sheets: the game\'s window (' .. tostring(wf) .. ')');
ok(Mk.claims('menu    shop    ', 0) == nil and Mk.claims('menu    auc1    ', 0) == nil, 'shops and the auction: the game\'s window');
ok(P.curate(true, F.ctx) == nil, 'on twice: nothing more');

-- Everything: exactly as before
ok(P.apply_preset('everything', F.ctx) == nil and not P.curated(c), 'Preset Everything');
local d = diff(s0, snap());
ok(d == '', 'Everything: every value as before Curated (changed: ' .. d .. ')');
ok(P.preset_now(c) == 'everything', 'the Everything preset');
-- Custom: a switch changed by hand; Everything from there is still exact
P.apply_preset('curated', F.ctx);
P.set('pg_merits', true, F.ctx);
ok(P.preset_now(c) == 'custom', 'a switch changed: Custom (' .. P.preset_now(c) .. ')');
P.apply_preset('curated', F.ctx);
ok(P.preset_now(c) == 'curated', 'Curated again from Custom');
P.apply_preset('everything', F.ctx);
d = diff(s0, snap());
ok(d == '', 'and Everything exact again (changed: ' .. d .. ')');
ok(J.claims(jw or 'x') == ((jw ~= nil) and true or false), 'job change ours again');
ok(not shown()['Game menu'], 'Game menu gone again');
local k1, p1 = route('Quests');
ok(k1 == 'page' and p1 == 'Progress', 'Quests opens the Progress page again');

-- from a hand-set start: values changed by hand, keys that had none
c.menus = 'native'; c.game_pages = { Magic = true, Search = true }; c.chat = 'page'; c.log_merge = nil; c.windows = nil; c.roe_page = 'ours';
c.game_parts = { log = true };
local s1 = snap();
P.apply_preset('curated', F.ctx);
ok(not P.game_page('Magic'), 'Curated: Magic ours even if it was the game\'s');
P.curate(false, F.ctx);
d = diff(s1, snap());
ok(d == '', 'from a hand-set start: exactly as before (changed: ' .. d .. ')');
ok(c.windows == nil and c.game_pages.Magic == true and c.game_pages.Search == true and c.chat == 'page', 'nil kept nil, hand-set kept');
-- Reset all / everything to the game's never turns Curated on
P.all('game', F.ctx); P.all('ours', F.ctx);
ok(not P.curated(c) and c.menu_curated ~= true, 'all game + all ours: Curated still off, the full Menu');
xi.ui.game_menu = gm;
Menu.open_game_menu = ogm;
io.stdout:write(('check_curated: %d checks, %d failed\n'):format(checks, bad));
os.exit(bad == 0 and 0 or 1);
]==];
arg = { [0] = HERE .. '/run.lua', STAGE, (os.getenv('TMPDIR') or '/tmp') .. '/fullui_curated' };
local chunk = assert(loadstring(src:sub(1, cut) .. body, '=run.lua+check_curated'));
chunk();
