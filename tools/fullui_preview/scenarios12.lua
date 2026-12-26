-- scenarios12.lua: round 16's states (preview/v15). The menu grid's game windows watched: the phone's log showed
-- Search, Linkshell, Synthesis and Currencies asked for by names that opened nothing (a tap that did nothing at
-- all). Now any window in front within 1.5 s is a success, else a banner says so and the log keeps the name.
return function (MOCK, F, REG, K, STAGE)
    local Fl = require('xi_ui_float');
    local Toast = F.Toast;
    local G = require('xi_ui_game');
    local Menu = require('xi_ui_menu');
    local ctx = F.ctx;
    local function err(s) ERRORS[#ERRORS + 1] = 'v15/menu_watch: ' .. s; end
    local function base()
        MOCK.clock = MOCK.clock + 10;
        MOCK.solo, MOCK.alliance_on, MOCK.my_status, MOCK.target_index = true, false, 0, 0;
        Toast.queue = {};
        Fl.pop, Fl.search, Fl.bubbles = nil, nil, {};
        REG.front, REG.replace = nil, nil;
    end
    local function entry(label)
        for _, e in ipairs(Menu.ENTRIES) do if (e.label == label) then return e; end end
    end
    local list = {};
    local function add(name, setup, extra)
        local sc = { name = 'v15/' .. name, float = true, setup = setup, frames = 2 };
        for k, v in pairs(extra or {}) do sc[k] = v; end
        list[#list + 1] = sc;
    end
    -- checks only (no picture): the names, a success, a failure, one banner only, the label carried
    add('menu_watch_checks', function ()
        base();
        if (entry('Synthesis').menu ~= 'cmbmenu') then err('Synthesis is not cmbmenu'); end
        do   -- (r17k) Search is our page first (pg-social); the game's scsibori stays its fallback tile
            local fb = false;
            for _, e in ipairs(Menu.ENTRIES or {}) do if (e.label == 'Search' and e.menu == 'scsibori') then fb = true; end end
            if (not fb) then err('Search has no scsibori fallback'); end
        end
        if (entry('Quests').menu ~= 'quest00') then err('Quests moved off quest00 (it opened on the phone)'); end
        local now = G.now();
        -- a window in front: ok, no banner
        ctx.open_menu('quest00', 'Quests');
        if (ctx.menu_watch_step('', now + 0.2) ~= nil) then err('decided before 1.5 s with nothing in front'); end
        if (ctx.menu_watch_step('quest00', now + 0.4) ~= 'ok') then err('a window in front was not a success'); end
        if (#Toast.queue ~= 0) then err('a banner after a success'); end
        if (ctx.menu_watch_step('', now + 5) ~= nil) then err('still watching after a success'); end
        -- nothing in front: one banner, with the tile's label, after 1.5 s
        ctx.open_menu('currency', 'Currencies');
        if (ctx.menu_watch_step(nil, now + 1.0) ~= nil) then err('gave up before 1.5 s'); end
        if (ctx.menu_watch_step(nil, now + 1.6) ~= 'failed') then err('nothing in front after 1.5 s was not a failure'); end
        if (ctx.menu_watch_step(nil, now + 3) ~= nil) then err('a second verdict'); end
        if (#Toast.queue ~= 1) then err(#Toast.queue .. ' banners after a failure, not 1');
        elseif (Toast.queue[1].who ~= 'Currencies') then err('the banner names ' .. tostring(Toast.queue[1].who)); end
        -- through the grid: Menu.activate passes the label
        Toast.queue = {};
        local seen;
        local open0 = ctx.open_menu;
        ctx.open_menu = function (n, l) seen = { n, l }; end
        local pop0 = ctx.pop_open; ctx.pop_open = nil;
        Menu.activate(ctx, entry('Region Info'));   -- (r17f2: Search is a "Not rebuilt yet" card now; Region Info still opens the game's)
        ctx.open_menu, ctx.pop_open = open0, pop0;
        if (not seen or seen[1] ~= 'region' or seen[2] ~= 'Region Info') then err('the grid did not pass name and label'); end
        ctx.menu_watch_step('x', now);   -- (nothing left watching)
    end, { frames = 1 });
    -- the banner as it shows (the picture)
    add('menu_failed', function ()
        base();
        ctx.open_menu('currency', 'Currencies');
        ctx.menu_watch_step(nil, G.now() + 2);
    end);
    -- (round 16) the drawer model's first-run tips: which deck, its own seen flag, the Layout switch
    add('coach_checks', function ()
        base();
        local d0, c0, cd0, sw0 = Fl.drawer, Fl.cfg.coached, Fl.cfg.coached_drawer, Fl.cfg.coach_drawer;
        local function cerr(s) ERRORS[#ERRORS + 1] = 'v15/coach: ' .. s; end
        Fl.drawer = { open = false };
        Fl.cfg.coached, Fl.cfg.coached_drawer, Fl.cfg.coach_drawer = true, false, true;   -- Onzozo's: round 10's seen long ago
        local deck, flag = Fl.coach_deck();
        if (deck ~= Fl.COACH_DRAWER or flag ~= 'coached_drawer') then cerr('the drawer model did not get its own tips'); end
        if (not deck[1].halves) then cerr('the first card is not the sticks'); end
        Fl.cfg.coach_drawer = false;
        if (Fl.coach_deck() ~= nil) then cerr('the Layout switch off did not stop them'); end
        Fl.cfg.coach_drawer, Fl.cfg.coached_drawer = true, true;
        if (Fl.coach_deck() ~= nil) then cerr('shown again once seen'); end
        Fl.drawer = nil; Fl.cfg.coached = false;
        deck, flag = Fl.coach_deck();
        if (deck ~= Fl.COACH or flag ~= 'coached') then cerr('the classic model lost round 10\'s tips'); end
        for i, c in ipairs(Fl.COACH_DRAWER) do
            local lines = K.wrap(c[3], 15, 360 - 40);
            if (#lines > 3) then cerr('card ' .. i .. ' runs to ' .. #lines .. ' lines (3 shown)'); end
            local lc = K.wrap(c[3], 15, math.min(375 - 2 * 8 - 16, 360) - 40);
            if (#lc > 3) then cerr('card ' .. i .. ' runs to ' .. #lc .. ' lines on the cover (3 shown)'); end
        end
        Fl.drawer, Fl.cfg.coached, Fl.cfg.coached_drawer, Fl.cfg.coach_drawer = d0, c0, cd0, sw0;
    end, { frames = 1 });
    for i = 1, 5 do
        add('coach_drawer_' .. i, function () base(); Fl.cfg.coached_drawer = false; Fl.coach_i = i; end,
            { teardown = function () Fl.cfg.coached_drawer = true; Fl.coach_i = 1; end });
    end
    -- (round 17) typing with iOS's own compose bar (ios_compose.m) over the system keyboard, the picture whole under it:
    -- round 15's typing states again (scenarios11's), the native bar up
    do
        local here = debug.getinfo(1, 'S').source:match('^@(.*)/') or '.';
        local ok11, v11 = pcall(dofile, here .. '/scenarios11.lua');
        if (not ok11) then error(v11); end
        for _, sc in ipairs(v11(MOCK, F, REG, K, STAGE)) do
            local stem = sc.name:match('^v14/(type_.*)$');
            if (stem) then
                local s0, t0 = sc.setup, sc.teardown;
                list[#list + 1] = { name = 'v16/' .. stem, float = true, frames = sc.frames, kb = sc.kb,
                    setup = function (scr) REG.native_compose = true; s0(scr); end,
                    teardown = function (scr) REG.native_compose = false; if (t0) then t0(scr); end end };
            end
        end
    end
    return list;
end
