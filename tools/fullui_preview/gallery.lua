-- gallery.lua: the gallery check's states and its own checks, run by run.lua in GALLERY=1 mode (see gallery.sh).
-- Every Full UI page (each entry of ctx.pages plus the popover's built-in Status and Party), opened through the float
-- layer's popover in the drawer model, and a demo of the page frame (xi_ui_page: content, loading, empty), in the four
-- shapes, dark theme. run.lua's own machinery does the frames, the drawn-error check, the touch-area check and the tap
-- at the centre of every control (TAPTEST); this file adds the F.Slots overlap assertion and the report.
-- Preview tooling only (never shipped to the phone).
return function (E)
    local MOCK, F, REG, K, OUT = E.MOCK, E.F, E.REG, E.K, E.OUT;
    local Fl = require('xi_ui_float');
    local Gm = require('xi_ui_game');
    local ctx = F.ctx;
    local KB = { cover = 330, inner = 360, cover_land = 200, inner_land = 240 };   -- (iOS's keyboard, as the typing states)
    local G = { names = {}, labels = {} };

    local function base()
        MOCK.clock = MOCK.clock + 10;
        MOCK.solo, MOCK.alliance_on, MOCK.my_status, MOCK.target_index = false, false, 0, 0;
        MOCK.castpct, MOCK.pool_on = nil, false;
        MOCK.buffs = { 33, 40, 41, 43, 42, 612, 580, 71 };
        if (F.Toast) then F.Toast.queue = {}; end
        Fl.pop, Fl.search, Fl.job_up, Fl.bubbles = nil, nil, false, {};
        Fl.set_moving(nil); Fl.show_menu(nil);
        Fl.cfg.theme = 'dark';
        Fl.cfg.drawer_open, Fl.cfg.band_pin, Fl.band_full = false, false, false;
        Fl.combat_out, Fl.cfg.combat_pin = false, false;
        REG.trusts = false;
        REG.front, REG.replace, REG.chat_text = nil, nil, nil;
        if (Gm.mobs_invalidate) then Gm.mobs_invalidate(); end
        ctx.casting = {};
        if (ctx.pages and ctx.pages.Menu) then ctx.pages.Menu.view = nil; end
        do local okM, Mn = pcall(require, 'xi_ui_menu'); if (okM and type(Mn) == 'table') then Mn.style = os.getenv('MENU_STYLE') or Mn.style; Fl.cfg.menu_style = os.getenv('MENU_STYLE') or 'type_icons'; Fl.cfg.menu_icons = os.getenv('MENU_ICONS') or 'ffxi'; if (os.getenv('DEMO')) then require('xi_ui_demo').set(true); end end end   -- (main menu) the look to draw
    end

    -------------------------------------------------------------- the page frame's demo (xi_ui_page)
    local okP, Page = pcall(require, 'xi_ui_page');
    local demo, inner_strip, demo_err = nil, nil, nil;
    local demo_hinted = nil;
    local function draw_demo(W, H, scr)
        local dl = imgui.GetWindowDrawList();
        local side = scr.land and scr.side or 0;
        local foot = scr.H - scr.inset - 8;
        if (REG.drawer and REG.drawer.open) then foot = math.min(foot, REG.drawer.y - 8); end
        local Th = Fl.Theme;
        local env = { W = W, H = H, top = (REG.safe_top or scr.sy) + 8, foot = foot, m = 8 + side, now = MOCK.clock,
            -- (the layer does not know this sheet is up and draws its HUD under it: a solid surface under the glass, to read it)
            material = Th and Th.glass and function (d, x, y, w, h, r) K.rect(d, x, y, w, h, K.C.surface, r); Th.glass(d, x, y, w, h, r, true); end or nil,
            claim = Fl.Slots and Fl.Slots.claim or nil };
        local spec = { id = 'gallery_' .. demo, title = 'Page frame', back = 'Menu', state = (demo ~= 'content') and demo or nil,
            tabs = { 'One', 'Two', 'Three' }, tab = 1,
            actions = { { key = 'ok', label = 'Confirm' }, { key = 'cancel', label = 'Cancel' } },
            empty = { glyph = 'bag', title = 'Nothing here', sub = 'The empty state of the page frame' } };
        -- hosted as the layer hosts its own sheet: in a child window at the page's rect (ImGui hovers the child first)
        local rx, ry, rw, rh = Page.rect(env, spec);
        imgui.SetCursorScreenPos({ rx, ry });
        imgui.BeginChild('##gallery_demo', { rw, rh });
        local pg = Page.begin(dl, env, spec);
        if (pg.ready) then
            local rows = {};
            for i = 1, 6 do rows[i] = { key = 'row' .. i, title = 'Row ' .. i, value = tostring(i * 10), chevron = true }; end
            local z = K.zone('##gallery_demo_list', pg.x, pg.y, pg.w, pg.h);
            K.list(dl, z, K.scroll('gallery_demo'), pg.x, pg.y, pg.w, pg.h, { { rows = rows } }, {});
        end
        Page.finish(dl, pg);
        imgui.EndChild();
        -- the host's part: the page's rect is a touch area of the layer (xi.panel.hits)
        local hits = {};
        for i, h in ipairs(REG.hits or {}) do hits[i] = h; end
        hits[#hits + 1] = { pg.x0, pg.y0, pg.w0, pg.h0 };
        REG.hits = hits;
    end
    local cur_scr = nil;
    local function strip_wrap(W, H)
        inner_strip(W, H);
        if (demo and cur_scr and REG.floating) then
            local ok, err = pcall(draw_demo, W, H, cur_scr);
            if (not ok) then demo_err = tostring(err); end
        end
    end

    -- (pg-social) the Trusts page with data: trustsets' data.lua and sets.lua shapes (the mock has the Shantotto, Kupipi
    -- and Joachim trust spells; the others are "not learned")
    do
        local okT, Tr = pcall(require, 'xi_ui_trusts');
        if (okT and type(Tr) == 'table') then
            Tr.DATA = { trusts = {
                { name = 'Shantotto', job = 'BLM', role = 'nuker', icon = 'shantotto' }, { name = 'Kupipi', job = 'WHM', role = 'healer', icon = 'kupipi' },
                { name = 'Joachim', job = 'BRD', role = 'support', icon = 'joachim' }, { name = 'Valaineral', job = 'PLD', role = 'tank', icon = 'valaineral' },
                { name = 'Apururu (UC)', job = 'WHM', role = 'healer', icon = 'apururu_uc', base = 'Apururu' } },
                default_sets = { { name = 'Default', trusts = { 'Valaineral', 'Kupipi', 'Shantotto' } } } };
            Tr.STORE = { sets = { { name = 'Exp party', trusts = { 'Kupipi', 'Shantotto', 'Joachim' } }, { name = 'Tank + heal', trusts = { 'Valaineral', 'Apururu (UC)' } } } };
            if (Tr.flush) then Tr.flush(); end
        end
    end

    -------------------------------------------------------------- the states
    function G.scenarios()
        local list = {};
        local function add(stem, label, setup, extra)
            local sc = { name = 'gallery/' .. stem, float = true, frames = 3, gallery = true, stem = stem, setup = setup, drawer_model = true };
            for k, v in pairs(extra or {}) do sc[k] = v; end
            list[#list + 1] = sc;
            if (not sc.kb) then G.names[#G.names + 1] = stem; G.labels[stem] = label; end
        end
        local names, seen = {}, {};
        for name in pairs(ctx.pages or {}) do names[#names + 1] = name; seen[name] = true; end
        for _, name in ipairs({ 'Status', 'Party' }) do if (not seen[name]) then names[#names + 1] = name; end end
        table.sort(names);
        for _, name in ipairs(names) do
            local stem = 'page_' .. name:lower();
            -- (heal) the Map is an overlay since map2 (never a sheet): its states say so; it stays up as P.ov, its way out is its Close
            local ovl = (name == 'Map') or nil;
            local function ov_close() local Pm = package.loaded['xi_ui_map']; if (Pm and Pm.ov) then Pm.ov_close(); end end
            add(stem, name, function () base(); Fl.open(name, ctx); end, { overlay = ovl, teardown = function () Fl.pop = nil; ov_close(); end });
            -- the same page while typing (iOS's keyboard up): run.lua's "nothing under the keyboard" checks
            add(stem .. '_kb', name, function () base(); Fl.open(name, ctx); REG.front = 'inline'; REG.chat_text = 'hello'; end,
                { kb = KB, overlay = ovl, teardown = function () Fl.pop = nil; ov_close(); REG.front, REG.chat_text = nil, nil; end });
        end
        -- (pg-social) the Friends page's Blacklist tab with a list read (the parsed shape of the 0x041 packet: names)
        local okSo, So = pcall(require, 'xi_pg_social');
        if (okSo and type(So) == 'table' and ctx.pages and ctx.pages.Friends) then
            add('social_blacklist', 'Friends: blacklist', function () base(); So.tab, So.list, So.sent, So.armed = 2, { 'Goldseller', 'Spammer' }, {}, nil; Fl.open('Friends', ctx); end,
                { teardown = function () Fl.pop = nil; So.tab, So.list, So.armed = 1, nil, nil; end });
        end
        -- (group pack) the group states: the pool with lots and passes, a member's page, the HUD in an alliance with timers
        local okGr, Gr = pcall(require, 'xi_ui_group');
        local pool0 = MOCK.pool;
        local POOL = { { 786, 1, 0, 'Kaito', 842, 40 }, { 16602, 1, 512, 'Torvin', 731, 190 }, { 4116, 2, 0xFFFF, 'Rinna', 312, 270 },
            { 28540, 1, 0, nil, 0, 12 } };
        add('group_treasure', 'Treasure (pool)', function () base(); MOCK.pool, MOCK.pool_on = POOL, true; Fl.open('Treasure', ctx); end,
            { teardown = function () Fl.pop = nil; MOCK.pool, MOCK.pool_on = pool0, false; end });
        add('group_member', 'Party: a member', function () base(); MOCK.alliance_on = true; Fl.open('Party', ctx);
            if (ctx.pages.Party and ctx.pages.Party.open_member) then ctx.pages.Party.open_member('Torvin'); end
            if (okGr) then Gr.invalidate(); Gr.timer_add(0x10003, 33, 'Haste', 140, { approx = true }); end end,
            { teardown = function () Fl.pop = nil; if (ctx.pages.Party) then ctx.pages.Party.view = nil; end end });
        add('group_alliance', 'Party: alliance', function () base(); MOCK.alliance_on = true; Fl.open('Party', ctx); if (okGr) then Gr.invalidate(); end end,
            { teardown = function () Fl.pop = nil; end });
        -- (toggles) Layout > Customize, built from xi_ui_parts: as it opens, scrolled to its foot, and with everything the
        -- game's own (drawn from a copy of the settings: the real ones never change in a preview)
        local okLy, Ly = pcall(require, 'xi_ui_layout');
        local okPa, Pa = pcall(require, 'xi_ui_parts');
        if (okLy and okPa and ctx.pages and ctx.pages.Layout) then
            -- (the gallery's tap checks press the switches: the settings put back after each state, as they were)
            local kept = nil;
            local function copy(t) local o = {}; for k, v in pairs(t) do if (type(v) == 'table') then o[k] = copy(v); else o[k] = v; end end return o; end
            local function keep() kept = copy(Fl.cfg); end
            local function done() Ly.cust, Ly.gallery_scroll, Ly.preview_cfg = false, nil, nil; Fl.pop = nil; package.loaded['xi_ui_ios'].scroll_reset('fu_layout');
                if (kept) then for k in pairs(Fl.cfg) do Fl.cfg[k] = nil; end for k, v in pairs(kept) do Fl.cfg[k] = v; end kept = nil; end end
            add('customize', 'Layout: Customize', function () base(); keep(); Fl.open('Layout', ctx); Ly.cust = true; end, { teardown = done });
            add('customize_foot', 'Layout: Customize (foot)', function () base(); keep(); Ly.gallery_scroll = 'foot'; Fl.open('Layout', ctx); Ly.cust = true; end, { teardown = done });
            add('customize_hud', 'Customize: the game\'s chat log and party list asked for', function () base(); keep(); Fl.cfg.game_parts = { log = true, party = true }; Fl.open('Layout', ctx); Ly.cust = true; end,
                { teardown = done });
            add('customize_game', 'Layout: Customize, all the game\'s', function () base(); keep(); Ly.preview_cfg = Pa.all_game_copy(Fl.cfg); Fl.open('Layout', ctx); Ly.cust = true; end, { teardown = done });
            -- (fullui-pad) Layout > Controller: an 8BitDo connected (its defaults), with the bottom button and LT held, with
            -- no controller, and on an app without the binding (the store put back after each state: the tap checks press rows)
            local okPd, Pd = pcall(require, 'xi_pg_pad');
            if (okPd and PAD_FIXTURE) then
                local function pad_done() Ly.pad = false; Pd.mock_live = nil; PAD_FIXTURE.store = {}; PAD_FIXTURE.connected = '8BitDo Pro 3';
                    xi.input.controller, xi.input.controller_set = PAD_FIXTURE.saved_c or xi.input.controller, PAD_FIXTURE.saved_s or xi.input.controller_set; done(); end
                PAD_FIXTURE.saved_c, PAD_FIXTURE.saved_s = xi.input.controller, xi.input.controller_set;
                add('controller', 'Layout: Controller', function () base(); keep(); Fl.open('Layout', ctx); Ly.pad = true; end, { teardown = pad_done });
                add('controller_pressed', 'Layout: Controller, bottom and LT held', function () base(); keep(); Pd.mock_live = { [12] = true, lt = 255, rt = 0 };
                    Fl.open('Layout', ctx); Ly.pad = true; end, { teardown = pad_done });
                add('controller_foot', 'Layout: Controller (foot)', function () base(); keep(); Ly.gallery_scroll = 'foot'; Fl.open('Layout', ctx); Ly.pad = true; end, { teardown = pad_done });
                add('controller_none', 'Layout: Controller, none connected', function () base(); keep(); PAD_FIXTURE.connected = nil; Fl.open('Layout', ctx); Ly.pad = true; end, { teardown = pad_done });
                add('controller_oldapp', 'Layout: Controller, an app without it', function () base(); keep(); xi.input.controller, xi.input.controller_set = nil, nil;
                    Fl.open('Layout', ctx); Ly.pad = true; end, { teardown = pad_done });
            end
        end
        -- (fullui-config) the Config page's own pages (page_config above is its root)
        local okCf, Cf = pcall(require, 'xi_pg_config');
        if (okCf and ctx.pages and ctx.pages.Config) then
            for _, v in ipairs({ 'gameplay', 'display', 'interface', 'style', 'keyboard', 'camera', 'global', 'windows', 'log', 'filters', 'colors', 'effects', 'color' }) do
                add('config_' .. v, 'Config: ' .. v, function () base(); Fl.open('Config', ctx); Cf.stack = { { view = v, args = (v == 'color') and { id = 29, name = 'Shout' } or {} } }; end,
                    { teardown = function () Fl.pop = nil; Cf.stack = {}; end });
            end
        end
        add('group_hud', 'HUD: alliance, timers', function () base(); MOCK.alliance_on = true; MOCK.target_index = 210; if (ctx.map_page and ctx.map_page.ov_close) then ctx.map_page.ov_close(); end
            if (okGr) then Gr.invalidate(); Gr.timer_add(0x01085000 + 210, 134, 'Dia', 104, { approx = true }); Gr.timer_add(0x01085000 + 210, 13, 'Slow', 172, { approx = true });
                Gr.timer_add(0x01085000 + 210, 4, 'Paralysis', 8, { approx = true }); end end,
            { demo = true, teardown = function () if (okGr) then Gr.timer_clear(0x01085000 + 210); end end });
        -- (pg-macro) History with a session's lines (through Chat.add, as fullui hands them on); Macros in a set view
        -- (no macro files in the preview: the degrade rows), and in a set with a stand-in file's macros
        local Hy, Mc = ctx.pages and ctx.pages.History, ctx.pages and ctx.pages.Macros;
        if (Hy and Hy.on_line) then
            add('history_lines', 'History: a session', function () base(); local Ch = require('xi_ui_chat'); Hy.clear();
                for _, l in ipairs({ { 12, 'Torvin>> are you coming?' }, { 121, 'You obtain 120 gil.' }, { 121, 'You obtain a Crawler Calculus.' },
                    { 36, 'You defeat the Goblin Thug.' }, { 121, 'You buy a Hi-Potion for 1,500 gil.' }, { 121, 'Kaito obtains an Eye of the Giant.' } }) do
                    Hy.on_line(Ch.add(l[1], l[2], 'Onzozo', 1000)); end
                Fl.open('History', ctx); end, { teardown = function () Fl.pop = nil; Hy.clear(); Hy.filter = 1; end });
        end
        -- (pg-macro) the Magic page with a star: the Starred chip first, the starred family open (its star control)
        local okA, Acts = pcall(require, 'xi_ui_actions');
        local okSF, SFv = pcall(require, 'xi_ui_spellfav');
        if (okA and okSF and Acts.Magic) then
            add('magic_starred', 'Magic: starred', function () base();
                local all = Acts.spells(); local fam;
                for _, k in ipairs(Acts.KINDS) do if (fam == nil and all[k.id] and all[k.id][1]) then fam = Acts.family(all[k.id][1].name); end end
                if (fam) then if (not SFv.is(fam)) then SFv.toggle(fam); end Acts.Magic.kind = 'fav'; Acts.Magic.open = fam; end
                Fl.open('Magic', ctx); end,
                { teardown = function () Fl.pop = nil; local st = SFv.store(); for k in pairs(st) do st[k] = nil; end Acts.Magic.kind = nil; Acts.Magic.open = nil; end });
        end
        if (Mc and Mc.sections) then
            add('macros_set_nofiles', 'Macros: a set, no files', function () base(); Mc.reset_files(); Mc.book, Mc.set, Mc.view = 2, 3, 'set'; Fl.open('Macros', ctx); end,
                { teardown = function () Fl.pop = nil; Mc.view = 'books'; end });
            local SET = {};
            for i = 1, 20 do SET[i] = { name = '', lines = {}, readable = true }; end
            SET[1] = { name = 'Cure4', lines = { '/ma "Cure IV" <stpc>' }, readable = true };
            SET[2] = { name = 'Pull', lines = { '/ja "Provoke" <t>', '/wait 2', '/ma "Flash" <t>' }, readable = true };
            SET[3] = { name = 'AT', lines = { '/p ?? on <t>' }, readable = false };
            SET[11] = { name = 'Haste', lines = { '/ma "Haste" <stpc>' }, readable = true };
            add('macros_set', 'Macros: a set', function () base(); Mc.book, Mc.set, Mc.view = 1, 1, 'set'; Mc._load0 = Mc._load0 or Mc.load_set; Mc.load_set = function () return SET; end; Fl.open('Macros', ctx); end,
                { teardown = function () Fl.pop = nil; Mc.view = 'books'; Mc.stop(); if (Mc._load0) then Mc.load_set = Mc._load0; end end });
        end
        -- (fullui-sortie) the content layer inside a run: the Sortie page's three tabs and the HUD's capsule (the fixture:
        -- content_fixture.lua; the page outside a run is the plain page_sortie above)
        local okCt, Ct = pcall(require, 'xi_content');
        local okPc, Pc = pcall(require, 'xi_pg_content');
        if (okCt and okPc and ctx.pages and ctx.pages.Sortie) then
            local fx = dofile(E.HERE .. '/content_fixture.lua');
            local function into(tab)
                return function () base(); if (ctx.map_page and ctx.map_page.ov_close) then ctx.map_page.ov_close(); end fx.start(Ct); Pc.tab.sortie = tab; Pc.sec.sortie = (tab == 2) and 'B' or nil; if (tab) then Fl.open('Sortie', ctx); end end;
            end
            local function out() Fl.pop = nil; fx.stop(Ct); end
            add('sortie_now', 'Sortie: Now', into(1), { teardown = out });
            add('sortie_sectors', 'Sortie: Sectors', into(2), { teardown = out });
            add('sortie_items', 'Sortie: Items', into(3), { teardown = out });
            add('sortie_outside', 'Sortie: outside', function () base(); if (ctx.map_page and ctx.map_page.ov_close) then ctx.map_page.ov_close(); end fx.outside(Ct); Fl.open('Sortie', ctx); end, { teardown = out });
            add('sortie_hud', 'Sortie: the capsule', into(nil), { teardown = out, demo = true, hud = 'content' });
        end
        -- (pg-loot) the loot text beside the player: one pool drop, five at once, a key item, gil, the left side (the
        -- player near the right edge: xi.ui.project mocked for the state), in the four shapes; never a finger
        local okLf, Lf = pcall(require, 'xi_ui_lootfloat');
        if (okLf and type(Lf) == 'table') then
            local Fo = require('xi_ui_follow');
            local proj0, ord0, votes0 = xi.ui.project, Fo.order, Fo.votes;
            local function loot(list, pu)
                return function ()
                    base(); Lf.clear();
                    if (pu) then xi.ui.project = function () return pu, 0.55, 0.3, 0; end; Fo.order, Fo.votes = Fo.ORDERS[1], 20; end
                    for _, e in ipairs(list) do Lf.push(e); end
                end;
            end
            local function loot_out() Lf.clear(); xi.ui.project, Fo.order, Fo.votes = proj0, ord0, votes0; end
            add('loot_single', 'Loot: a pool drop', loot({ { kind = 'pool', name = 'Beehive Chip', id = 786 } }), { demo = true, teardown = loot_out });
            add('loot_five', 'Loot: five at once', loot({ { kind = 'pool', name = 'Beehive Chip', id = 786 }, { kind = 'obtain', name = 'Cotton Cloth', id = 4116, count = 3 },
                { kind = 'won', name = 'Bat Wing', who = 'Torvin', id = 16602 }, { kind = 'lost', name = 'Hide', id = 28540 }, { kind = 'obtain', name = 'Orichalcum Ingot', id = 786 },
                { kind = 'pool', name = 'Dragon Heart', id = 4116 } }), { demo = true, teardown = loot_out });
            add('loot_key', 'Loot: a key item', loot({ { kind = 'key', name = 'Mog Pell (Red)' } }), { demo = true, teardown = loot_out });
            add('loot_gil', 'Loot: gil', loot({ { kind = 'gil', name = 'Gil', count = 1200 } }), { demo = true, teardown = loot_out });
            add('loot_left', 'Loot: left side', loot({ { kind = 'pool', name = 'Beehive Chip', id = 786 }, { kind = 'key', name = 'Mog Pell (Red)' } }, 0.92),
                { demo = true, teardown = loot_out });
        end
        -- (fullui-tray) the search over the keyboard (iOS's bar up, its live text) and the tray's pages
        local okFd, Fd = pcall(require, 'xi_ui_find');
        local Dk = package.loaded['xi_ui_dock'];
        if (okFd and Dk) then
            local function find_state(q, recent)
                return function ()
                    base(); REG.native_compose, REG.find_text = true, q;
                    Fd.recent = recent or {};
                    Fd.start(ctx);
                end;
            end
            local function find_out() Fd.stop('gallery'); REG.native_compose, REG.find_text = nil, nil; Fd.recent = {}; end
            add('find_cure', 'Search: "cure"', find_state('cure'), { kb = KB, native_bar = true, find = true, demo = true, teardown = find_out });
            add('find_cure4', 'Search: "cure 4"', find_state('cure 4'), { kb = KB, native_bar = true, find = true, demo = true, teardown = find_out });
            add('find_warp', 'Search: "warp"', find_state('warp'), { kb = KB, native_bar = true, find = true, demo = true, teardown = find_out });
            add('find_none', 'Search: no match', find_state('zzzq'), { kb = KB, native_bar = true, find = true, demo = true, teardown = find_out });
            add('find_recent', 'Search: recent', find_state('', { 'ma:Cure', 'cmd:Heal (rest)', 'page:Map' }), { kb = KB, native_bar = true, find = true, demo = true, teardown = find_out });
            -- the tray with three pages of yours, the second in view (a heals page), its tools open
            local function pages_setup(tools)
                return function ()
                    base();
                    local key = Dk.job_key(ctx);
                    Dk.books[key], Dk.favs[key], Dk.alias[key] = nil, nil, nil;
                    Dk.tray_put(ctx, { k = 'ja', name = 'Provoke' }, 1);
                    Dk.page_add(ctx, 'Heals');
                    for i, n in ipairs({ 'Cure', 'Cure II', 'Cure III', 'Curaga', 'Raise', 'Erase' }) do Dk.tray_put(ctx, { k = 'ma', name = n }, i); end
                    Dk.tray_put(ctx, { k = 'cmd', name = 'Pull', line = '/ja "Provoke" <t>; /wait 1; /ma "Flash" <t>' }, 9);
                    Dk.tray_put(ctx, { k = 'item', name = 'Echo Drops' }, 10);
                    Dk.page_add(ctx, 'Travel');
                    Dk.page_go(ctx, 2);
                    local okT, Tr = pcall(require, 'xi_pg_tray');
                    if (okT) then Tr.tools = tools; end
                    Fl.open('Tray', ctx);
                end;
            end
            local function pages_out()
                Fl.pop = nil;
                local key = Dk.job_key(ctx);
                Dk.books[key], Dk.favs[key], Dk.alias[key] = nil, nil, nil;
                local okT, Tr = pcall(require, 'xi_pg_tray'); if (okT) then Tr.tools = false; end
            end
            add('tray_pages', 'Tray: three pages', pages_setup(false), { teardown = pages_out });
            add('tray_tools', 'Tray: a page\'s tools', pages_setup(true), { teardown = pages_out });
        end
        -- (pg-world) the Check page with an answer in: the gear card and a bazaar (the reads fed real-shaped packets)
        local okIn, In = pcall(require, 'xi_ui_inspect');
        local okEc, Ec = pcall(require, 'xi_ui_econ');
        if (okIn and okEc and ctx.pages and ctx.pages.Check) then
            local function le(v, n) local t = {}; for i = 1, n do t[i] = string.char(v % 256); v = math.floor(v / 256); end return table.concat(t); end
            local function part(es) local b = { le(0xC9, 2), le(0, 2), le(0x30001, 4), le(1300, 2), string.char(3, #es) };
                for _, e in ipairs(es) do b[#b + 1] = le(e[1], 2) .. string.char(e[2]) .. string.rep('\0', 0x1C - 3); end return table.concat(b); end
            local function check_in()
                local now = Gm.now() - 2;
                In.on_packet(0x0C9, part({ { 21160, 0 }, { 26419, 1 }, { 23423, 4 }, { 23468, 5 }, { 23775, 6 }, { 28420, 10 }, { 28540, 13 } }), now);
                In.on_packet(0x0C9, part({ { 23759, 9 } }), now + 0.1);
            end
            local function bazaar_in()
                local now = Gm.now() - 2;
                Ec.on_packet('out', 0x105, le(0x105, 2) .. le(0, 2) .. le(0x30001, 4) .. le(1300, 2) .. '\0\0', now);
                for i, it in ipairs({ { 4116, 12, 1800 }, { 28540, 1, 450000 }, { 4151, 20, 900 } }) do
                    Ec.on_packet('in', 0x105, le(0x105, 2) .. le(0, 2) .. le(it[3], 4) .. le(it[2], 4) .. le(0, 2) .. le(it[1], 2) .. string.char(i - 1) .. '\0\0\0', now);
                end
            end
            local function out() Fl.pop = nil; In.check, In.asked = nil, nil; Ec.reset('bazaar'); ctx.pages.Check.tab = 1; end
            add('check_card', 'Check: gear card', function () base(); check_in(); ctx.pages.Check.tab = 1; Fl.open('Check', ctx); end, { teardown = out });
            add('check_bazaar', 'Check: a bazaar', function () base(); bazaar_in(); ctx.pages.Check.tab = 2; Fl.open('Check', ctx); end, { teardown = out });
        end
        -- (pg-world) the Wide Scan page with a scan in (0x0F6 start, 0x0F4 entries, 0x0F6 end), a row selected
        if (okIn and ctx.pages and ctx.pages.Scan) then
            local function le(v, n) if (v < 0) then v = v + 65536; end local t = {}; for i = 1, n do t[i] = string.char(v % 256); v = math.floor(v / 256); end return table.concat(t); end
            local function scan_in()
                local now = Gm.now() - 5;
                In.on_packet(0x0F6, le(0xF6, 2) .. le(0, 2) .. string.char(1, 0, 0, 0), now);
                for _, e in ipairs({ { 210, 75, 2, 3, 3, 'Apex Toad' }, { 262, 77, 2, 20, -21, 'Apex Eft' }, { 301, 0, 1, 2, 2, 'Home Point #2' },
                    { 640, 79, 2, -80, 95, 'Locus Colibri' }, { 1300, 0, 0, 4, 3, 'Vantablack' } }) do
                    In.on_packet(0x0F4, le(0xF4, 2) .. le(0, 2) .. le(e[1], 2) .. string.char(e[2], e[3]) .. le(e[4], 2) .. le(e[5], 2) .. e[6] .. string.rep('\0', 16 - #e[6]), now);
                end
                In.on_packet(0x0F6, le(0xF6, 2) .. le(0, 2) .. string.char(2, 0, 0, 0), now + 0.1);
            end
            local function out() Fl.pop = nil; In.scan = { state = 'idle', list = {}, at = 0, began = 0 }; ctx.pages.Scan.tab, ctx.pages.Scan.sel = 1, nil; end
            add('scan_list', 'Wide Scan: results', function () base(); scan_in(); ctx.pages.Scan.tab, ctx.pages.Scan.sel = 1, nil; Fl.open('Scan', ctx); end, { teardown = out });
            add('scan_selected', 'Wide Scan: a row', function () base(); scan_in(); ctx.pages.Scan.tab, ctx.pages.Scan.sel = 1, 210; Fl.open('Scan', ctx); end, { teardown = out });
        end
        if (okP and type(Page) == 'table') then
            for _, st in ipairs({ 'content', 'loading', 'empty' }) do
                add('frame_' .. st, 'xi_ui_page: ' .. st, function (scr)
                    base();
                    demo, cur_scr, demo_err = st, scr, nil;
                    demo_hinted = Fl.cfg.hinted; Fl.cfg.hinted = true;   -- (the home capsule's first-run hint: not under the demo)
                    if (REG.strip ~= strip_wrap) then inner_strip = REG.strip; REG.strip = strip_wrap; end
                end, { demo = true, teardown = function () demo = nil; Fl.cfg.hinted = demo_hinted; if (REG.strip == strip_wrap) then REG.strip = inner_strip; end end });
            end
        else
            ERRORS[#ERRORS + 1] = 'gallery/frame: xi_ui_page did not load: ' .. tostring(Page);
        end
        if (os.getenv('ONLY')) then   -- (pg-social) ONLY=<Lua pattern>: those gallery states alone (a quick look)
            local out = {};
            for _, sc in ipairs(list) do if (tostring(sc.name):find(os.getenv('ONLY'))) then out[#out + 1] = sc; end end
            list = out;
        end
        return list;
    end

    -------------------------------------------------------------- (hot-island) iOS's status corner
    -- (Onzozo's 12-12 screenshots: the Items page's tabs and bag chips, the Equipment panel's Close and its Ammo slot under
    -- the clock and Wi-Fi at the top right, the inner screen turned) no tap target and no text of any state crosses the
    -- place iOS draws its status items: the layer's own keep-out (F.keepout; turned on the inner screen) and, upright
    -- or on a shape with a status bar across the top, the top-right corner above the safe top. The keep-out itself is
    -- checked against the phone: it covers the status column the phone's safe area gives turned ("safe 867x635 at 0,0"
    -- in a 951 wide window, host64_1815.log / fullui_1815.log: x 867 to 951) down to the status items' foot as Onzozo's
    -- 17:51 screenshot shows them (843 to 924 x 0 to 97).
    G.ISLAND_PHONE = { 843, 0, 951 - 843, 97 };
    G.island_n, G.island_rects = 0, 0;
    local function cross(a, k) return a[1] < k[1] + k[3] and a[1] + a[3] > k[1] and a[2] < k[2] + k[4] and a[2] + a[4] > k[2]; end
    function G.status_rects(scr)
        local out = {};
        for _, k in ipairs(Fl.keepout or {}) do out[#out + 1] = { k[1], k[2], k[3], k[4], what = 'the status items (F.keepout)' }; end
        if ((scr.sy or 0) > 0) then out[#out + 1] = { scr.W - 140, 0, 140, scr.sy, what = 'the status bar\'s right end' }; end
        return out;
    end
    function G.island_items(cmds, W, H)
        local items, clips, zones = {}, {}, {};
        -- (a tap target is only where its zone is: a chip of a scrolled row past the row's end never takes the finger)
        for _, c in ipairs(cmds) do if (c[1] == 'zone' and c[3] and c[4]) then zones[c[2]] = { c[3][1], c[3][2], c[3][1] + c[4][1], c[3][2] + c[4][2] }; end end
        local function cut(r)
            for _, c in ipairs(clips) do
                local x0, y0 = math.max(r[1], c[1]), math.max(r[2], c[2]);
                local x1, y1 = math.min(r[1] + r[3], c[3]), math.min(r[2] + r[4], c[4]);
                r[1], r[2], r[3], r[4] = x0, y0, x1 - x0, y1 - y0;
            end
            return r[3] > 0.5 and r[4] > 0.5;
        end
        for _, c in ipairs(cmds) do
            if (c[1] == 'clip') then clips[#clips + 1] = { c[2][1], c[2][2], c[3][1], c[3][2] };
            elseif (c[1] == 'unclip') then clips[#clips] = nil;
            elseif (c[1] == 'target' and c[2] and c[3]) then
                -- (a screen-wide catcher, the scrim's "tap outside": not a control)
                if (not (c[3][1] >= W * 0.9 and c[3][2] >= H * 0.5)) then
                    local r = { c[2][1], c[2][2], c[3][1], c[3][2], id = 'tap target ' .. tostring(c[4]) };
                    local keep = true;
                    for _, cl in ipairs({ c[5] or false, zones[c[4]] or false }) do if (cl and keep) then
                        local x0, y0 = math.max(r[1], cl[1]), math.max(r[2], cl[2]);
                        r[3], r[4] = math.min(r[1] + r[3], cl[3]) - x0, math.min(r[2] + r[4], cl[4]) - y0; r[1], r[2] = x0, y0;
                        keep = r[3] > 0.5 and r[4] > 0.5;
                    end end
                    if (keep) then items[#items + 1] = r; end
                end
            elseif (c[1] == 'text' and type(c[5]) == 'string' and c[5]:find('%S')) then
                local sz = c[3] or 12;
                local okw, w = pcall(K.tw, c[5], sz, c[6]);
                local r = { c[2][1], c[2][2], okw and w or (#c[5] * sz * 0.5), sz, id = 'text "' .. c[5]:sub(1, 40) .. '"' };
                if (cut(r)) then items[#items + 1] = r; end
            end
        end
        return items;
    end
    function G.check_island(sc, sname, scr, cmds)
        if (scr.land and math.abs(scr.W - 951) <= 4) then   -- (the keep-out holds the phone's status corner)
            local ok = false;
            for _, k in ipairs(Fl.keepout or {}) do
                local t = G.ISLAND_PHONE;
                if (k[1] <= t[1] and k[2] <= t[2] and k[1] + k[3] >= t[1] + t[3] and k[2] + k[4] >= t[2] + t[4]) then ok = true; end
            end
            if (not ok) then ERRORS[#ERRORS + 1] = ('%s %s: island: the keep-out does not hold the phone\'s status corner %d,%d %dx%d'):format(sc.name, sname, G.ISLAND_PHONE[1], 0, G.ISLAND_PHONE[3], G.ISLAND_PHONE[4]); end
        end
        local ks = G.status_rects(scr);
        if (#ks == 0) then return; end
        local n = 0;
        for _, a in ipairs(G.island_items(cmds, scr.W, scr.H)) do
            G.island_rects = G.island_rects + 1;
            for _, k in ipairs(ks) do
                G.island_n = G.island_n + 1;
                if (cross(a, k)) then
                    n = n + 1;
                    if (n <= 3) then
                        ERRORS[#ERRORS + 1] = ('%s %s: island: %s (%d,%d %dx%d) under %s (%d,%d %dx%d)'):format(sc.name, sname, a.id,
                            a[1], a[2], a[3], a[4], k.what, k[1], k[2], k[3], k[4]);
                    end
                end
            end
        end
    end

    -------------------------------------------------------------- per state and shape, after its frames (before the taps)
    function G.check(sc, sname, scr, cmds, g)
        G.states = (G.states or 0) + 1;
        -- under the keyboard: run.lua's own check counts a scrolled list's rows below their clip (never seen); here the
        -- same rule on what shows (each rect / text cut by the clips around it), one line a state and shape
        KB_UNDER, NB_UNDER = nil, nil;
        for i = #ERRORS, 1, -1 do if (ERRORS[i]:find('drawn under the keyboard', 1, true)) then table.remove(ERRORS, i); end end
        if (sc.find and g and g.kb) then   -- (r17j) the search over iOS's bar: the layer whole (the keys cover its foot,
            -- as on the phone), so the card itself is checked: on the bar's top, clear of it, its rows by finger
            G.check_find(sc, sname, scr, g);
            G.kb_states = (G.kb_states or 0) + 1;
        elseif (g and g.kb) then
            local ptop, clips, n, first = scr.H - g.kb, {}, 0, nil;
            for _, c in ipairs(cmds) do
                if (c[1] == 'clip') then clips[#clips + 1] = { c[2][2], c[3][2] };
                elseif (c[1] == 'unclip') then clips[#clips] = nil;
                elseif (c[1] == 'rectf' or c[1] == 'rect' or c[1] == 'text') then
                    local y0 = c[2][2];
                    local y1 = (c[1] == 'text') and (y0 + (c[3] or 12)) or c[3][2];
                    local whole = c[1] == 'rectf' and y0 <= 1 and c[3][1] - c[2][1] >= scr.W - 1;   -- (a scrim: the whole screen)
                    for _, k in ipairs(clips) do y0, y1 = math.max(y0, k[1]), math.min(y1, k[2]); end
                    if (not whole and y1 > y0 and y1 > ptop + 1) then
                        n = n + 1;
                        first = first or ('%s to y %d%s'):format(c[1], y1, c[1] == 'text' and (' "' .. tostring(c[5]) .. '"') or '');
                    end
                end
            end
            if (n > 0) then ERRORS[#ERRORS + 1] = ('%s %s: %d drawn under the keyboard (its top %d), the first: %s'):format(sc.name, sname, n, ptop, first); end
            G.kb_states = (G.kb_states or 0) + 1;
        end
        G.check_island(sc, sname, scr, cmds);
        if (sc.demo and demo_err) then ERRORS[#ERRORS + 1] = ('%s %s: %s'):format(sc.name, sname, demo_err); end
        local Sl = Fl.Slots;
        local seen = {};
        for _, o in ipairs((Sl and Sl.overlaps()) or {}) do
            local a, b = o[3], o[4];
            local key = o[1] .. '/' .. o[2];
            if (not seen[key]) then
                seen[key] = true;
                ERRORS[#ERRORS + 1] = ('%s %s: overlap: %s %d,%d %dx%d over %s %d,%d %dx%d (F.Slots)'):format(sc.name, sname,
                    o[1], a[1], a[2], a[3], a[4], o[2], b[1], b[2], b[3], b[4]);
            end
        end
        if (Fl.Theme and Fl.Theme.name and Fl.Theme.name ~= (os.getenv('FORCE_THEME') or 'dark')) then ERRORS[#ERRORS + 1] = ('%s %s: the theme is %s, not dark'):format(sc.name, sname, tostring(Fl.Theme.name)); end
        if (sc.hud == 'content') then   -- (fullui-sortie) the capsule drew, clear of the rest (F.Slots above), and a tap on it opens the page
            local okPc, Pc = pcall(require, 'xi_pg_content');
            local cap = okPc and Pc.cap or nil;
            if (cap == nil) then ERRORS[#ERRORS + 1] = ('%s %s: the content capsule was not drawn (%s; %s; %s)'):format(sc.name, sname, tostring(Pc.why), tostring(Fl.content_why), tostring(Fl.errs and Fl.errs.content));
            else G.content_caps = (G.content_caps or 0) + 1; end
        end
        if (sc.gallery and not sc.demo and not sc.overlay and Fl.pop == nil) then ERRORS[#ERRORS + 1] = ('%s %s: the page did not stay open'):format(sc.name, sname); end
        local Pmo = package.loaded['xi_ui_map'];
        if (sc.overlay and sc.kb == nil and not (Pmo and Pmo.ov)) then ERRORS[#ERRORS + 1] = ('%s %s: the Map overlay did not stay up'):format(sc.name, sname); end
        if (sc.overlay and Fl.pop ~= nil) then ERRORS[#ERRORS + 1] = ('%s %s: a sheet (%s) came up with the Map overlay'):format(sc.name, sname, tostring(Fl.pop)); end
    end

    -------------------------------------------------------------- the exit check: every page has a working way out
    -- (review) "No dead ends": for every page, in every shape, by finger (a press, then the lift):
    --   close    the frame's Close closes the page;
    --   back     the frame's Back, tapped up to 8 times, ends on the Menu (or shut): never stuck on the page;
    --   outside  a tap on the picture beside the page closes it;
    --   deep     every control of the page really tapped (the tap test above only presses), then Close: still closes;
    --            a tap that draws a Lua error, trips a guard or leaves the page with no title bar fails.
    -- The page's settings (Fl.cfg) are put back after every tap, so a switch flipped here does not reach the next state.
    local frame_float = E.frame;
    local function snapshot(t) local c = {}; for k, v in pairs(t) do c[k] = v; end return c; end
    local function restore(t, c) for k in pairs(t) do t[k] = nil; end for k, v in pairs(c) do t[k] = v; end end
    -- (r17j, Onzozo: results "covered by the keyboard and the search bar" turned, gone as more was typed (the card shrank
    -- down behind the keys), "touch it as well from the icon"): the card above iOS's bar in every shape, and a tap on
    -- the first result's icon runs it and puts the bar away
    function G.check_find(sc, sname, scr, g)
        local Fd = package.loaded['xi_ui_find'];
        local function err(t) ERRORS[#ERRORS + 1] = ('%s %s: %s'):format(sc.name, sname, t); end
        if (Fd == nil or not Fd.open) then err('the search is not open'); return; end
        local r = Fd.rect;
        if (r == nil) then err('the search drew no card'); return; end
        local bar = scr.H - g.kb - 52;
        if (r[2] + r[4] > bar - 8) then err(('the search card ends at y %d, under iOS\'s bar (its top %d)'):format(r[2] + r[4], bar)); end
        if (r[2] < 0) then err(('the search card starts above the screen (y %d)'):format(r[2])); end
        local okr, res = pcall(Fd.results, Fd.ctx, Fd.q, 1);
        if (not okr or #res == 0) then return; end   -- (no match: nothing to tap)
        local q = Fd.q;
        local cmds0, ran_e = #REG.cmds, nil;
        local run0 = Fd.run;
        Fd.run = function (c, e) ran_e = e; return run0(c, e); end
        local o = snapshot(sc); o.press = { r[1] + 30, r[2] + 34 + 24 };   -- the first row's icon
        frame_float(scr, o);
        o = snapshot(sc); o.keep_touch = true;
        frame_float(scr, o);
        frame_float(scr, sc);
        Fd.run = run0;
        if (ran_e == nil) then err(('a tap on the first result\'s icon (%d,%d) did not run it ("%s")'):format(r[1] + 30, r[2] + 58, tostring(q))); return; end
        if (Fd.open) then   -- (refused: recast, MP, not learned - the reason on its row, the search still up)
            if (not (Fd.why and Fd.why.text)) then err(('a tap on "%s" neither ran it nor said why'):format(tostring(ran_e.name))); end
            sc.setup(scr); for _ = 1, 3 do frame_float(scr, sc); end
            return;
        end
        local ran = false;
        for i = cmds0 + 1, #REG.cmds do if (REG.cmds[i] == 'compose_close') then ran = true; end end
        if (not ran) then err('a tap on a result ran it but left iOS\'s bar up'); end
        -- the state again as it was (the next shape draws it)
        sc.setup(scr); for _ = 1, 3 do frame_float(scr, sc); end
    end

    function G.exits(sc, sname, scr)
        if (frame_float == nil or sc.kb or sc.demo or not sc.gallery) then return; end
        local page = G.labels[sc.stem];
        local function err(t) ERRORS[#ERRORS + 1] = ('%s %s: exit check: %s'):format(sc.name, sname, t); end
        local last;
        local function scan(what)
            for _, c in ipairs(last or {}) do
                if (c[1] == 'text' and type(c[5]) == 'string' and (c[5]:find('^fullui: ') or c[5]:find('%.lua:%d+:'))) then err(what .. ': drew "' .. c[5]:sub(1, 160) .. '"'); return; end
            end
            for name, n in pairs(Fl.errs or {}) do
                if (n > 0) then err(('%s: %s failed %d time(s)'):format(what, name, n)); Fl.errs[name] = nil; Fl.broken[name] = nil; end
            end
        end
        local function draw(n, o) for _ = 1, n do last = frame_float(scr, o or sc); end end
        local function tap(x, y, what)
            local o = snapshot(sc); o.press = { x, y };
            draw(1, o);
            o = snapshot(sc); o.keep_touch = true;
            draw(1, o);
            draw(2);
            scan(what);
        end
        local cfg0, names0;
        local function open()
            if (sc.teardown) then sc.teardown(scr); end
            if (cfg0) then restore(Fl.cfg, cfg0); Fl.names_sent = names0; end
            sc.setup(scr);
            cfg0 = snapshot(Fl.cfg);
            names0 = Fl.names_sent;   -- (what the settings last told the game goes back with them: no /names resent later)
            Fl.errs, Fl.broken = {}, {};
            draw(3);
            return Fl.pop ~= nil and Fl.pop_head or nil;
        end
        local function close_now(what)   -- the title bar's Close, wherever the page is now
            -- (r17r1) a row's (i) opened an action's card (xi_ui_detail): the page stepped aside under it; its Close first
            local Dt = package.loaded['xi_ui_detail'];
            if (Dt and Dt.cur and Dt.last and Dt.last.close) then
                local c = Dt.last.close;
                tap(c[1] + c[3] * 0.5, c[2] + c[4] * 0.5, what .. ', the card\'s Close');
                if (Dt.cur) then err(what .. ': the card\'s Close did not shut it'); return false; end
            end
            local h = Fl.pop_head;
            if (Fl.pop == nil) then return true; end
            if (h == nil) then err(what .. ': the page is up with no title bar'); return false; end
            tap(h[1] + h[3] - 24, h[2] + h[4] * 0.5, what .. ', then Close');
            if (Fl.pop ~= nil) then err(('%s: Close did not close it (still on %s)'):format(what, tostring(Fl.pop))); return false; end
            return true;
        end
        -- close
        local h = open();
        if (sc.overlay) then   -- (heal) the Map overlay: its strip's Close takes it away, nothing else opened
            local Pm = package.loaded['xi_ui_map'];
            -- (r17r3) since r17i the overlay opens mini (no strip, no Close: the long-standing red): a tap makes it the panel
            if (Pm and Pm.ov and Pm.ov.mode == 'mini' and Pm.ov_rects and Pm.ov_rects.panel) then
                local pr = Pm.ov_rects.panel;
                tap(pr[1] + pr[3] * 0.5, pr[2] + pr[4] * 0.5, 'the mini map (to the panel)');
                if (not (Pm.ov and Pm.ov.mode == 'panel')) then err('a tap on the mini map did not make it the panel'); return; end
            end
            local b = Pm and Pm.ov and Pm.ov_rects and Pm.ov_rects.btn;
            if (not b or not b.close) then err('the Map overlay is not up, or has no Close'); return; end
            tap(b.close[1] + b.close[3] * 0.5, b.close[2] + b.close[4] * 0.5, 'the overlay\'s Close');
            if (Pm.ov ~= nil) then err('the overlay\'s Close left it up') elseif (Fl.pop ~= nil) then err('the overlay\'s Close opened ' .. tostring(Fl.pop)) else G.exit_n = (G.exit_n or 0) + 1; end
            if (sc.teardown) then sc.teardown(scr); end
            return;
        end
        if (Fl.pop ~= nil and h == nil) then   -- a menu (the fight menu: no title bar): a tap on the picture puts it away
            tap(6, scr.H * 0.3, 'a tap beside the menu');
            if (Fl.pop ~= nil) then err('a menu with no title bar: a tap on the picture did not close it'); else G.exit_n = (G.exit_n or 0) + 1; end
            if (sc.teardown) then sc.teardown(scr); end
            sc.setup(scr); draw(2);
            return;
        end
        if (h == nil) then err('the page did not open'); return; end
        if (close_now('opened')) then G.exit_n = (G.exit_n or 0) + 1; end
        -- back (the Menu is the root: it has none)
        if (page ~= 'Menu') then
            h = open();
            local n = 0;
            while (h and Fl.pop ~= nil and Fl.pop ~= 'Menu' and n < 8) do
                h = Fl.pop_head; n = n + 1;
                tap(h[1] + 30, h[2] + h[4] * 0.5, 'Back ' .. n);
            end
            if (Fl.pop ~= nil and Fl.pop ~= 'Menu') then err(('Back tapped %d times: still on %s'):format(n, tostring(Fl.pop)));
            else G.exit_n = (G.exit_n or 0) + 1; end
        end
        -- outside
        h = open();
        if (h) then
            local ox = (h[1] > scr.W - (h[1] + h[3])) and math.max(6, h[1] * 0.5) or math.min(scr.W - 6, (h[1] + h[3] + scr.W) * 0.5);
            if (h[1] > 24 or scr.W - (h[1] + h[3]) > 24) then
                tap(ox, h[2] + 120, 'a tap beside the page');
                if (Fl.pop ~= nil) then err('a tap on the picture beside the page did not close it'); else G.exit_n = (G.exit_n or 0) + 1; end
            end
        end
        -- deep: each control of the page tapped for real, then Close
        h = open();
        local targets, done = {}, {};
        for _, c in ipairs(last or {}) do
            if (h and c[1] == 'target' and c[4]) then
                local cx, cy = c[2][1] + c[3][1] * 0.5, c[2][2] + c[3][2] * 0.5;
                local cl = c[5];
                local seen = cx >= h[1] and cx < h[1] + h[3] and cy >= h[2] and cy < scr.H and c[3][1] >= 1 and c[3][2] >= 1;
                if (cl) then seen = seen and cx >= cl[1] and cx < cl[3] and cy >= cl[2] and cy < cl[4]; end
                local key = math.floor(cx) .. ',' .. math.floor(cy);
                if (seen and not done[key]) then done[key] = true; targets[#targets + 1] = { cx, cy, tostring(c[4]) }; end
            end
        end
        for _, t in ipairs(targets) do
            open();
            local what = ('a tap at %d,%d (%s)'):format(t[1], t[2], t[3]);
            tap(t[1], t[2], what);
            if (close_now(what)) then G.exit_deep = (G.exit_deep or 0) + 1; end
        end
        if (sc.teardown) then sc.teardown(scr); end
        if (cfg0) then restore(Fl.cfg, cfg0); Fl.names_sent = names0; end
        Fl.errs, Fl.broken = {}, {};
        sc.setup(scr); draw(2);   -- (the state as the tap test expects it)
    end

    -------------------------------------------------------------- the report: one line a failure, counts by kind
    local function kind(e)
        if (e:find('exit check:', 1, true)) then return 'exit'; end
        if (e:find(': island: ', 1, true)) then return 'island'; end
        if (e:find('overlap:', 1, true)) then return 'overlap'; end
        if (e:find('under the keyboard', 1, true) or e:find('above the keyboard', 1, true) or e:find('compose bar', 1, true) or e:find('while typing', 1, true)) then return 'keyboard'; end
        if (e:find('a tap at', 1, true) or e:find('a press %(no lift') or e:find('takes a tap', 1, true)) then return 'tap'; end
        if (e:find('outside every touch area', 1, true) or e:find('on the drawer', 1, true) or e:find('over the drawer', 1, true)
            or e:find('home indicator', 1, true) or e:find('over a stick', 1, true) or e:find('under the pad', 1, true)) then return 'touch-area'; end
        return 'lua-error';
    end
    function G.finish()
        local f = assert(io.open(OUT .. '/gallery/index.txt', 'w'));
        for _, stem in ipairs(G.names) do f:write(stem, '\t', G.labels[stem], '\n'); end
        f:close();
        local counts, order = {}, {};
        local uniq, was = {}, {};
        for _, e in ipairs(ERRORS) do if (not was[e]) then was[e] = true; uniq[#uniq + 1] = e; end end
        ERRORS = uniq;
        for _, e in ipairs(ERRORS) do
            local k = kind(e);
            if (not counts[k]) then counts[k] = 0; order[#order + 1] = k; end
            counts[k] = counts[k] + 1;
            io.stdout:write('FAIL ', k, ': ', e, '\n');
        end
        table.sort(order);
        local parts = {};
        for _, k in ipairs(order) do parts[#parts + 1] = k .. ' ' .. counts[k]; end
        io.stdout:write(('gallery: %d pages and frame states, %d state x shape draws (%d with the keyboard up), %d taps, %d exits by finger (%d after a real tap on a control), %d failures%s\n'):format(#G.names, G.states or 0, G.kb_states or 0, TAPS or 0, (G.exit_n or 0) + (G.exit_deep or 0), G.exit_deep or 0,
            #ERRORS, #parts > 0 and (' (' .. table.concat(parts, ', ') .. ')') or ''));
        io.stdout:write(('gallery island: %d tap targets and texts against iOS\'s status corner, %d checks\n'):format(G.island_rects, G.island_n));
        os.exit(#ERRORS > 0 and 1 or 0);
    end
    return G;
end
