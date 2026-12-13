-- scenarios8.lua: round 12's states (preview/v11): the first five minutes on the phone - the Utility pop-up's Full UI
-- switch, a weapon skill ready on the dock, the Chat tab, safe mode (/fullui safe) and the Layout page's Safety
-- section, a surface that keeps failing (the dock: three errors and the job's page is back in its place), the whole
-- layer failing (safe mode by itself, a banner), and Full UI turned off again (nothing of ours drawn or touched).
return function (MOCK, F, REG, K, STAGE)
    local Fl = require('xi_ui_float');
    local Chat = F.Chat;
    local Toast = F.Toast;
    local G = require('xi_ui_game');
    local ctx = F.ctx;
    local function base(opts)
        opts = opts or {};
        MOCK.clock = MOCK.clock + 10;
        MOCK.solo = opts.party ~= true;
        MOCK.alliance_on = false;
        MOCK.my_status = opts.status or 0;
        MOCK.target_index = opts.target or 0;
        MOCK.castpct = nil;
        MOCK.pool_on = false;
        MOCK.buffs = opts.buffs or { 33, 40, 41, 43, 42, 612, 580, 71, 69, 251, 116, 13, 4, 134, 3 };
        Toast.queue = {};
        Chat.clear();
        Fl.pop, Fl.search, Fl.job_up, Fl.bubbles = nil, nil, false, {};
        Fl.pins, Fl.saved = {}, {};
        Fl.buffs_folded = false;
        Fl.set_moving(nil); Fl.show_menu(nil);
        REG.trusts = false;
        REG.front, REG.replace, REG.chat_text = nil, nil, nil;
        G.mobs_invalidate();
        ctx.casting = {};
    end
    local list = {};
    local function add(name, setup, extra)
        local sc = { name = 'v11/' .. name, float = true, setup = setup, frames = 3 };
        for k, v in pairs(extra or {}) do sc[k] = v; end
        list[#list + 1] = sc;
    end
    -- the Utility pop-up open (touch.c: its rows over the layer's foot), Full UI lit; the previews draw the pop-up
    add('util_on', function () base({ party = true }); end, { util = 'on' });
    -- a weapon skill ready: TP over 1000, the dock's ring gold, the ticker's TP full
    add('ws_ready', function () base({ target = 210, status = 1, party = true }); MOCK.members[0].tp = 1520; end,
        { real_band = true, teardown = function () MOCK.members[0].tp = 640; end });
    -- the Chat tab with a party's talk in it
    add('chat_tab', function ()
        base({ party = true });
        Chat.add(13, '(Lyralinde) Pulling the next toad, ready?', 'Rinna');
        Chat.add(13, '(Torvin) Ready.', 'Rinna');
        Chat.add(12, '>>Vantablack : Need a hand with the toad? I can be there in two.', 'Rinna');
        Chat.add(9, '(Rinna) Go!', 'Rinna');
        Fl.open('Chat', ctx);
    end);
    -- safe mode: the job's own page in the dock's place, no pictures (designed glyphs), no motion
    add('safe_engaged', function () base({ target = 210, status = 1, party = true }); Fl.cfg.safe = true; end,
        { real_band = true, teardown = function () Fl.cfg.safe = false; end });
    add('layout_safety', function () base({ party = true }); Fl.open('Layout', ctx); K.scroll('fu_layout').y = 236; end);
    -- the dock failing every frame: logged, and after three the job's page in its place (not a red line)
    local Dock = require('xi_ui_dock');
    local dock_draw = Dock.draw;
    add('dock_broken', function ()
        base({ target = 210, status = 1, party = true });
        EXPECT_FAIL = 'dock';
        Dock.draw = function () error('a test failure'); end;
    end, { frames = 5, real_band = true, teardown = function ()
        Dock.draw = dock_draw;
        EXPECT_FAIL = nil;
        if ((Fl.errs.dock or 0) >= 3) then   -- (a full run of its frames: the tap test's runs are shorter)
            if (not Fl.broken.dock) then ERRORS[#ERRORS + 1] = 'dock_broken: the dock was not switched off after 3 errors'; end
            if (REG.float_page == nil) then ERRORS[#ERRORS + 1] = 'dock_broken: the job\'s page did not come back in the dock\'s place'; end
        end
        Fl.broken, Fl.errs = {}, {};
    end });
    -- the whole layer failing: nothing of ours takes a finger, three frames and safe mode for the session, a banner
    local fdraw = Fl.draw;
    add('layer_broken', function ()
        base({ party = true });
        EXPECT_FAIL = 'layer';
        Fl.auto_safe = false;
        LAYER_FAILS = 0;
        Fl.draw = function (c, w, h) LAYER_FAILS = LAYER_FAILS + 1; if (LAYER_FAILS <= 3) then error('a test failure'); end return fdraw(c, w, h); end;
    end, { frames = 5, teardown = function ()
        Fl.draw = fdraw;
        EXPECT_FAIL = nil;
        if ((LAYER_FAILS or 0) >= 4) then
            if (not Fl.auto_safe) then ERRORS[#ERRORS + 1] = 'layer_broken: no safe mode after 3 failed frames'; end
            local t = Toast.current();
            if (not (t and t.kind == 'info')) then ERRORS[#ERRORS + 1] = 'layer_broken: no banner saying so'; end
        end
        Fl.auto_safe = false; Fl.broken, Fl.errs = {}, {}; Toast.queue = {};
    end });
    -- Full UI off again: nothing registered, nothing drawn, no touch areas (the app as it always is)
    add('off_again', function () base({ party = true }); REG.fullui_off = true; end, { teardown = function ()
        if (REG.strip ~= nil) then ERRORS[#ERRORS + 1] = 'off_again: the strip is still registered with Full UI off'; end
        if (#(REG.hits or {}) > 0) then ERRORS[#ERRORS + 1] = 'off_again: touch areas left with Full UI off'; end
        REG.fullui_off = nil;
    end, util = 'off' });
    return list;
end
