-- scenarios_targeting.lua (r17f, lane "targeting"): Onzozo's targeting items 3, 6, 7, 8, 9 in the drawer model
-- (preview/v20/targeting): the monsters near as chips on the right wall in the thumb zone, the target's chip with its
-- Attack / Check / X capsule, the band open, the pad's drawer open, the controls on the left, the round fan (nothing
-- targeted, a monster, an NPC, a player), fighting, tap targets over the monsters (a fake scene camera: xi.ui.project),
-- and the capsule in the two other themes. run.lua's "targeting check (r17f)" (check_targeting.lua) checks them.
return function (MOCK, F, REG, K, STAGE)
    local Fl = require('xi_ui_float');
    local Dk = require('xi_ui_dock');
    local G = require('xi_ui_game');
    local Fo = require('xi_ui_follow');
    local Toast = F.Toast;
    local ctx = F.ctx;
    local TG = {};
    -- the fake scene camera (xi_ui_follow's axes: D3D x = entity x, up = entity z (FFXI's grows downward), depth =
    -- entity y): the eye 12 yalms south of the player looking north; a point behind it gives nothing
    TG.CAM_Y = -52;
    function TG.project(a, b, c)
        local depth = c - TG.CAM_Y;
        if (depth < 0.5) then return nil; end
        return 0.5 + (a - 100) / depth, 0.62 + b / depth * 1.6, depth;
    end
    -- places on the ground (entity x, y) for the follow states; the rest as the mock has them
    TG.POS = {
        [210] = { 96, -34 }, [214] = { 100, -30 }, [233] = { 90, -24 },
        [251] = { 100, -60 },    -- behind the camera
        [262] = { 160, -30 },    -- off the screen's side
        [301] = { 97.5, -40 }, [305] = { 102.5, -37 },   -- (fixes 12-11) the mock's Home Point and NPC: the NPC chips
        [401] = { 104, -18 }, [402] = { 95, -14 }, [403] = { 110, -6 }, [404] = { 88, -4 },
    };
    TG.EXTRA = { [401] = 'Apex Lizard', [402] = 'Apex Beetle', [403] = 'Apex Wasp', [404] = 'Apex Funguar' };
    -- (jobicons lane, Onzozo 8 Dec: "Apex B...") long names: one fits at 11 pt, two wrap to a second line, one past two lines
    TG.LONG = { [401] = 'Apex Bztavian Battlemaster', [402] = 'Ghost Clot of the Vagary', [403] = 'Apex Lugcrawler Hunter', [404] = 'Apex Ironshell Crabomination of the Deep Undercroft' };
    TG.ALIKE = { [401] = 'Belaboring Wasp', [402] = 'Belaboring Wasp', [403] = 'Belaboring Wasp' };   -- (fixes 12-11b) look-alikes: A, B, C
    local ent = AshitaCore:GetMemoryManager():GetEntity();
    local px, py = ent.GetLocalPositionX, ent.GetLocalPositionY;
    function TG.camera(on, extra)
        if (on) then
            xi.ui.project = TG.project;
            ent.GetLocalPositionX = function (s, i) local p = TG.POS[i]; if (p and i ~= MOCK.members[0].tidx) then return p[1]; end return px(s, i); end;
            ent.GetLocalPositionY = function (s, i) local p = TG.POS[i]; if (p and i ~= MOCK.members[0].tidx) then return p[2]; end return py(s, i); end;
            MOCK.mobs[251].dist, MOCK.mobs[262].dist = 10.5, 12.5;   -- (in range: one behind the camera, one off the side)
            if (extra == 'town') then for i, m in pairs(MOCK.mobs) do if (i ~= 214) then TG.far = TG.far or {}; TG.far[i] = m.dist; m.dist = 40; end end end
            if (extra and extra ~= 'town') then for i, n in pairs(extra == 'long' and TG.LONG or extra == 'alike' and TG.ALIKE or TG.EXTRA) do MOCK.mobs[i] = { name = n, dist = 9 + (i - 400), hpp = 100, claim = 0 }; end end
            Fo.reset();
            for _ = 1, 21 do Fo.learn(MOCK.members[0].tidx); end   -- (the axes from the player, as the phone learns them)
        else
            xi.ui.project = nil;
            ent.GetLocalPositionX, ent.GetLocalPositionY = px, py;
            MOCK.mobs[251].dist, MOCK.mobs[262].dist = 22.5, 27.8;
            for i, _ in pairs(TG.EXTRA) do MOCK.mobs[i] = nil; end
            for i, d in pairs(TG.far or {}) do if (MOCK.mobs[i]) then MOCK.mobs[i].dist = d; end end
            TG.far = nil;
            Fo.reset();
        end
        G.mobs_invalidate();
    end
    local function base(o)
        o = o or {};
        MOCK.clock = MOCK.clock + 10;
        MOCK.solo = o.party == false;
        MOCK.alliance_on = false;
        MOCK.my_status = o.status or 0;
        MOCK.target_index = o.target or 0;
        MOCK.battle_index = o.battle or ((o.status == 1) and o.target) or 0;   -- (r17q) engaged: the target is the one fought
        MOCK.castpct = nil;
        MOCK.pool_on = false;
        Toast.queue = {};
        Fl.pop, Fl.search, Fl.job_up, Fl.bubbles = nil, nil, false, {};
        Fl.combat = {};
        Fl.set_moving(nil); Fl.show_menu(nil);
        Fl.cfg.drawer_open = o.drawer == true;
        Fl.cfg.band_pin = o.band == true;
        Fl.cfg.hinted = true;
        Fl.cfg.menu_curated = o.curated == true;   -- (hotfix bar) Curated's bottom bar
        Fl.cfg.left = o.left == true;
        Fl.cfg.theme = o.theme or 'dark';
        Fl.cfg.follow = nil;
        Fl.band_full = false;
        Fl.combat_out, Fl.cfg.combat_pin = false, false;
        Fl.fan_open = o.fan_open;
        -- (fanicons) the round buttons' pictures: o.fan_icons / o.fan_paint, else FAN_ICONS / FAN_PAINT (the mockups'
        -- knobs), else the default (painted)
        Fl.cfg.fan_icons = o.fan_icons or os.getenv('FAN_ICONS') or 'painted';
        if (Fl.Targeting) then Fl.Targeting.PAINT = o.fan_paint or os.getenv('FAN_PAINT') or 'fill'; end
        Dk.board.edit, Dk.board.query, Dk.board.page = false, '', 1;
        REG.trusts = false;
        REG.front, REG.replace, REG.chat_text = o.front, o.replace, nil;
        G.mobs_invalidate();
        ctx.casting = {};
        ctx.chain = nil;
        K.spring_set('fu_fan', 0);
    end
    local function teardown()
        Fl.cfg.left, Fl.cfg.theme, Fl.cfg.band_pin, Fl.cfg.drawer_open = nil, 'dark', false, false;
        Fl.cfg.menu_curated = false;
        Fl.fan_open = nil;
        Fl.cfg.fan_icons = 'painted';
        if (Fl.Targeting) then Fl.Targeting.PAINT = 'fill'; end
        REG.front, REG.replace = nil, nil;
        MOCK.my_status, MOCK.target_index = 0, 1026;
        if (xi.ui.project) then TG.camera(false); end
    end
    local list = {};
    local function add(name, o, extra)
        local sc = { name = 'v20/tg_' .. name, float = true, frames = 3, drawer_model = true, tg = o,
            setup = function () base(o); if (o.camera) then TG.camera(true, o.extra); end end, teardown = teardown };
        for k, v in pairs(extra or {}) do sc[k] = v; end
        list[#list + 1] = sc;
    end
    add('idle', { });                                                  -- three chips, nothing targeted
    add('selected', { target = 214 });                                 -- the Apex Bat's chip: Attack / Check / X beside it
    add('band', { target = 214, band = true });                        -- the band's row up: the chips over it
    add('drawer', { target = 214, drawer = true });                    -- the pad's drawer open: the chips over its cluster
    add('left', { target = 214, left = true });                        -- the controls on the left: all mirrored
    add('fan_none', { replace = 'Actions', front = 'playermo' });      -- a tap on the picture, nothing targeted: the hub's fan
    add('fan_mob', { target = 214, fan_open = true });                 -- the game's menu on a monster: the fan
    add('fan_npc', { target = 305 });                                  -- an NPC targeted: Talk / Check / X
    add('fan_player', { target = 1300 });                              -- a player: Tell / Check / Invite / X
    add('fan_mob_painted', { target = 214, fan_open = true, fan_icons = 'painted' });   -- (fanicons) the painted emblems (Customize: Action button icons)
    add('fan_player_painted', { target = 1300, fan_icons = 'painted' });
    add('fan_left', { replace = 'Actions', front = 'playermo', left = true });
    add('engaged', { target = 210, status = 1 });                      -- fighting it: (r17r1) Attack lit, Check, the X Disengage (amber)
    add('engaged_other', { target = 214, status = 1, battle = 210 });  -- fighting another: Attack (switch), Check, the X Disengage
    add('fan_engaged', { target = 210, status = 1, fan_open = true }); -- the fan while fighting: Attack lit, Check, the X Disengage
    -- (hotfix bar) Curated's bottom bar: standing (Rest, Run, Mount; the pages; the tray and the pad), fighting with the
    -- fan out (the pages and toggles only, clear of the fan), resting (Stand lit), the pad's drawer open
    add('bar_idle', { target = 214, curated = true });
    add('bar_engaged', { target = 210, status = 1, curated = true });
    add('bar_engaged_band', { target = 210, status = 1, curated = true, band = true });
    add('bar_rest', { status = 33, curated = true });
    add('bar_drawer', { target = 214, curated = true, drawer = true });
    add('follow', { target = 214, camera = true });                    -- tap targets over the monsters' heads
    add('follow_npc', { target = 0, camera = true, extra = 'town' });   -- (fixes 12-11) a town: NPC chips (teal names), one monster
    add('follow_npc_sel', { target = 305, camera = true, extra = 'town' });   -- an NPC's chip picked: Talk / Trade / Check
    -- (fixes 12-11, Onzozo: "I need also to be able to navigate horizontally") a game window left to the game (the r17i
    -- query window, Onzozo's frame scaled): the cluster's cross, Up / Down / Left / Right round OK, Back in its corner
    local function gm_setup(scr)
        base({});
        local sx, sy = scr.W / 951, scr.H / 669;
        local t = { name = 'menu    query', kind = 0, pager = false, game_draws = true };
        for i = 1, 3 do
            local y0 = 470 + (i - 1) * 25;
            t[i] = { item = i, cap = '', x0 = math.floor(30 * sx), y0 = math.floor(y0 * sy), x1 = math.floor(370 * sx), y1 = math.floor((y0 + 25) * sy), cursor = i == 1 };
        end
        REG.items, REG.front = t, 'query';
        TG.mm = xi.ui.menu_map;
        xi.ui.menu_map = function () return { x0 = 0, y0 = 0, x1 = 1, y1 = 1, u0 = 0, v0 = 0, u1 = 1, v1 = 1, mw = scr.W, mh = scr.H, seen = true }; end
    end
    add('gm_cross', {}, { setup = gm_setup, teardown = function () teardown(); REG.items, REG.front = nil, nil; xi.ui.menu_map = TG.mm; end });
    -- (fixes 12-11b, Onzozo's trade with Syndella: our HP capsule over the trade window's title, "Jamal" over its item list,
    -- the Rest pill and round buttons over the game's chat window) the game's windows where his log put them (the menu
    -- layer 950 x 668), kept clear by everything of ours: run.lua's keep-off check on every frame of these states
    local MW, MH = 950, 668;
    local HUD = { { name = 'menu    titlewin', x0 = 16, y0 = 16, x1 = 128, y1 = 46 }, { name = 'menu    helpwind', x0 = 130, y0 = 16, x1 = 820, y1 = 46 },
        { name = 'menu    partywin', x0 = 822, y0 = 618, x1 = 934, y1 = 652 } };
    local TRADE = { { name = 'menu    handover', x0 = 16, y0 = 48, x1 = 198, y1 = 142, front = true }, { name = 'menu    inventor', x0 = 200, y0 = 48, x1 = 382, y1 = 238 },
        { name = 'menu    money   ', x0 = 16, y0 = 240, x1 = 128, y1 = 296 }, { name = 'menu    iteminfo', x0 = 130, y0 = 240, x1 = 496, y1 = 296 } };
    local LOGW = { name = 'menu    logwindo', x0 = 16, y0 = 550, x1 = 382, y1 = 652 };
    local function wins(list) local o = {}; for _, l in ipairs(list) do for _, w in ipairs(l) do o[#o + 1] = w; end end return o; end
    local function trade_setup(log, front)
        return function (scr)
            base({ target = 305, camera = true, extra = 'town' });
            TG.camera(true, 'town');
            local Fl = package.loaded['xi_ui_float'];
            if (log) then Fl.cfg.game_parts = { log = true }; end
            local list = { HUD };
            if (front) then list[#list + 1] = TRADE; end
            if (log) then list[#list + 1] = { LOGW }; end
            REG.windows = wins(list);
            TG.mm = xi.ui.menu_map;
            xi.ui.menu_map = function () return { x0 = 0, y0 = 0, x1 = 1, y1 = 1, u0 = 0, v0 = 0, u1 = 1, v1 = 1, mw = MW, mh = MH, seen = true }; end
            if (front) then
                REG.items = { name = 'menu    handover', kind = 0, pager = false, game_draws = true,
                    { item = 9, cap = 'OK', x0 = 159, y0 = 70, x1 = 193, y1 = 104, cursor = false },
                    { item = 10, cap = 'Cancel', x0 = 159, y0 = 104, x1 = 193, y1 = 138, cursor = true } };
                REG.front = 'handover';
            end
        end
    end
    local function trade_down()
        teardown(); REG.items, REG.front, REG.windows = nil, nil, nil; xi.ui.menu_map = TG.mm;
        local Fl = package.loaded['xi_ui_float']; Fl.cfg.game_parts = {};
    end
    add('trade', {}, { setup = trade_setup(false, true), teardown = trade_down });          -- the trade window, its item list, gil, card
    add('trade_log', {}, { setup = trade_setup(true, true), teardown = trade_down });       -- and the game's own chat window on
    add('game_log', {}, { setup = trade_setup(true, false), teardown = trade_down });       -- the game's chat window on, walking about
    -- (12-11d) the game's own target bar and status icons on (Customize): ours step aside, nothing of ours over them
    add('game_hud', {}, { setup = function (scr)
        trade_setup(false, false)(scr);
        local Fl = package.loaded['xi_ui_float'];
        Fl.cfg.game_parts = { target = true, buffs = true };
        REG.windows[#REG.windows + 1] = { name = 'menu    targetwi', x0 = 822, y0 = 572, x1 = 934, y1 = 616 };
        REG.windows[#REG.windows + 1] = { name = 'menu    buff    ', x0 = 142, y0 = 48, x1 = 382, y1 = 52 };
    end, teardown = trade_down });
    add('follow_max', { target = 0, camera = true, extra = true });    -- seven near: five at most
    add('alike', { target = 402, camera = true, extra = 'alike' });     -- (fixes 12-11b) three Belaboring Wasps: a letter each, strip, chips, bar
    add('follow_long', { target = 401, camera = true, extra = 'long' });   -- long names: wrapped, never cut to "Apex B..."
    add('follow_long_light', { target = 401, camera = true, extra = 'long', theme = 'light' });
    add('follow_long_left', { target = 402, camera = true, extra = 'long', left = true, theme = 'ffxi' });
    add('selected_ffxi', { target = 214, theme = 'ffxi' });
    add('selected_light', { target = 214, theme = 'light' });
    add('fan_mob_light', { target = 214, fan_open = true, theme = 'light' });
    TG.list = list;
    package.loaded['scenarios_targeting_TG'] = TG;   -- (check_targeting.lua reads the camera and the positions)
    return list;
end
