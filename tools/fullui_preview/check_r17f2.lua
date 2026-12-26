-- check_r17f2.lua (r17f2 safety pass): run.lua's "r17f2 check" block. The Menu pages Onzozo found broken on r17f (Merits,
-- Currencies, Synthesis / History, Macros, Trusts and Party > Trusts, Search, Quests, Missions, Config) each open the
-- plain "Not rebuilt yet" card - nothing of the game's opened (no menu_open, no pick) - and its Close, tapped by finger,
-- closes the sheet; Trusts' "Open Magic" opens the Magic page. The Menu has no Targets; Treasure shows only with items in
-- the pool and then opens the pool. In every shape. Returns the summary line; failures go to ERRORS (run.lua's).
return function (E)
    local frame_float, SCREENS, SC, MOCK, REG, K, F = E.frame_float, E.SCREENS, E.SC, E.MOCK, E.REG, E.K, E.F;
    local Fl = require('xi_ui_float');
    local Menu = require('xi_ui_menu');
    local n = { menu = 0, treasure = 0, stubs = 0, closes = 0, party = 0, magic = 0 };
    local function err(t) ERRORS[#ERRORS + 1] = 'r17f2: ' .. t; end
    local base_sc;
    for _, sc in ipairs(SC(MOCK, F, REG, K)) do if (sc.name == 'v7/idle_buffs') then base_sc = sc; end end
    local function since(n0) local o = {}; for k = n0 + 1, #REG.cmds do o[#o + 1] = REG.cmds[k]; end return o; end
    local function game_opened(cmds)
        for _, c in ipairs(cmds) do
            local s = tostring(c);
            if (s:match('^menu_open:') or s:match('^pick:') or s == 'classic:show') then return s; end
        end
        return nil;
    end
    local function texts(cmds, want)
        for _, c in ipairs(cmds or {}) do if (c[1] == 'text' and c[5] == want) then return c; end end
        return nil;
    end
    local function tap(scr, o, x, y)
        frame_float(scr, { name = o.name, press = { x, y } });
        frame_float(scr, { name = o.name, keep_touch = true });
    end

    -- ---------------------------------------------------------------- the Menu: no Targets
    for _, e in ipairs(Menu.ENTRIES) do if (e.label == 'Targets') then err('the Menu still has Targets'); end end
    n.menu = n.menu + 1;

    -- ---------------------------------------------------------------- Treasure: only with a pool, then the pool
    do
        local ctx = setmetatable({ pool = {} }, { __index = Fl.ctx or F.ctx });
        local function has_treasure()
            for _, sec in ipairs(Menu.sections(ctx)) do for _, t in ipairs(sec.tiles) do if (t.key.treasure) then return true; end end end
            return false;
        end
        if (has_treasure()) then err('Treasure shown with an empty pool'); else n.treasure = n.treasure + 1; end
        ctx.pool = { { i = 0, id = 4096, name = 'Fire Crystal', count = 1 } };
        if (not has_treasure()) then err('no Treasure with an item in the pool'); else n.treasure = n.treasure + 1; end
        local opened = false;
        ctx.open_treasure = function () opened = true; end
        for _, e in ipairs(Menu.ENTRIES) do if (e.treasure) then Menu.activate(ctx, e); end end
        if (not opened) then err('Treasure did not open the pool'); else n.treasure = n.treasure + 1; end
        ctx.pool = {}; opened = false;
        for _, e in ipairs(Menu.ENTRIES) do if (e.treasure) then Menu.activate(ctx, e); end end
        if (opened) then err('Treasure opened something with an empty pool'); end
    end

    -- ---------------------------------------------------------------- each rerouted page: its card, Close by finger
    -- (packets lane) Merits is a page of its own now (xi_pg_merits), not the card
    do
        local e = Menu.stub_entry('Merits');
        if (e == nil or e.stub or e.page_opt ~= 'Merits') then err('Merits does not open its page'); end
    end
    -- Macros, Config open the game's windows; Currencies, Quests, Missions open Progress; Synthesis, Search the banner; Trusts a page
    local STUBS = {};
    for sname, scr in pairs(SCREENS) do
        if (base_sc) then base_sc.setup(scr); end
        K.frame(scr.W - 12);
        local ctx = Fl.ctx or F.ctx;
        for _, label in ipairs(STUBS) do
            local o = { name = 'r17f2/stub_' .. label:lower() };
            local e = Menu.stub_entry(label);
            if (e == nil) then err('the Menu has no ' .. label);
            elseif (not e.stub) then err(label .. ' is not routed to the card');
            else
                Menu.view = nil; Fl.pop = nil;
                if (E.save and label == STUBS[1]) then local c0, g0 = frame_float(scr, o); E.save('r17f2/tray_' .. sname, scr, c0, g0); end
                Fl.open('Menu', ctx);
                frame_float(scr, o);
                local n0 = #REG.cmds;
                Menu.activate(ctx, e);
                Menu.last_stub = nil;
                local cmds;
                local g4;
                for _ = 1, 4 do cmds, g4 = frame_float(scr, o); end
                if (E.save) then E.save('r17f2/stub_' .. label:lower() .. '_' .. sname, scr, cmds, g4); end
                local g = game_opened(since(n0));
                if (g) then err(('%s %s: the game was asked for (%s)'):format(sname, label, g)); end
                local L = Menu.last_stub;
                if (Fl.pop ~= 'Menu' or Menu.view ~= 'stub' or L == nil or L.label ~= label) then
                    err(('%s %s: no card (pop %s, view %s)'):format(sname, label, tostring(Fl.pop), tostring(Menu.view)));
                elseif (not texts(cmds, 'Close')) then err(('%s %s: no Close drawn'):format(sname, label));
                else
                    n.stubs = n.stubs + 1;
                    local c = L.close;
                    if (c[2] + c[4] > scr.H) then err(('%s %s: Close off the screen'):format(sname, label)); end
                    tap(scr, o, c[1] + c[3] * 0.5, c[2] + c[4] * 0.5);
                    frame_float(scr, o);
                    if (Fl.pop ~= nil or Menu.view ~= nil) then err(('%s %s: Close left pop %s view %s'):format(sname, label, tostring(Fl.pop), tostring(Menu.view)));
                    else n.closes = n.closes + 1; end
                    if (game_opened(since(n0))) then err(('%s %s: Close asked the game for a window'):format(sname, label)); end
                end
            end
        end
        -- Party > Trusts, by finger (hotfix: the Magic page at its Trust group, under either preset: the Trusts page as
        -- ours (Everything) and as the game's (Curated, pg_trusts: no page to browse; Magic's Trust group summons and saves sets))
        local Pp = require('xi_ui_parts');
        local Aa = require('xi_ui_actions');
        Fl.cfg.game_pages = type(Fl.cfg.game_pages) == 'table' and Fl.cfg.game_pages or {};
        local was_tg = Fl.cfg.game_pages.Trusts;
        for _, tgame in ipairs({ false, true }) do
        Fl.cfg.game_pages.Trusts = tgame or nil;
        if (Pp.game_page('Trusts') ~= tgame) then err(sname .. ': could not set the Trusts page to ' .. (tgame and 'the game\'s' or 'ours')); end
        Aa.Magic.kind = nil;
        do
            local o = { name = 'r17f2/party_trusts' };
            Menu.view = nil; Fl.pop = nil; Fl.open('Party', ctx);
            Fl.detent.Party = 'large';   -- (the row in sight: the page at its large detent)
            local cmds;
            for _ = 1, 3 do cmds = frame_float(scr, o); end
            local tb = Fl.tab_rect;
            local t = texts(cmds, 'parties, summon');
            if (t == nil or (tb and t[2][2] + 10 > tb[2])) then   -- (the small screen: scrolled to the end)
                K.scroll('fu_party').y = 2000; K.scroll('pg_party').y = 2000;   -- (group pack: the Party page's own list)
                for _ = 1, 3 do cmds = frame_float(scr, o); end
                tb = Fl.tab_rect;
                t = texts(cmds, 'parties, summon');
            end
            if (os.getenv('R17F2_DEBUG')) then
                for _, c in ipairs(cmds) do if (c[1] == 'text') then io.stderr:write(('DBG %s %s %d,%d\n'):format(sname, tostring(c[5]), c[2][1], c[2][2])); end end
                io.stderr:write(('DBG tab %s pophead %s\n'):format(tb and table.concat(Fl.tab_rect, ',') or '-', Fl.pop_head and table.concat(Fl.pop_head, ',') or '-'));
            end
            if (t and tb and t[2][2] + 10 > tb[2]) then t = nil; end
            if (t == nil) then err(sname .. ': the Party page shows no Trusts row in sight');
            else
                local n0 = #REG.cmds;
                frame_float(scr, { name = o.name, press = { t[2][1] + 4, t[2][2] + 6 } });
                if (os.getenv('R17F2_DEBUG')) then io.stderr:write(('DBG2 %s after press pop %s view %s\n'):format(sname, tostring(Fl.pop), tostring(Menu.view))); end
                frame_float(scr, { name = o.name, keep_touch = true });
                if (os.getenv('R17F2_DEBUG')) then io.stderr:write(('DBG2 %s after lift pop %s view %s\n'):format(sname, tostring(Fl.pop), tostring(Menu.view))); end
                Menu.last_stub = nil;
                for _ = 1, 3 do frame_float(scr, o); if (os.getenv('R17F2_DEBUG')) then io.stderr:write(('DBG2 %s frame pop %s view %s\n'):format(sname, tostring(Fl.pop), tostring(Menu.view))); end end
                -- (hotfix) Party > Trusts opens the Magic page at its Trust group (kind 8), either preset
                if (Fl.pop ~= 'Magic' or Aa.Magic.kind ~= 8) then
                    err(('%s (Trusts page %s): Party > Trusts gave pop %s view %s kind %s (the Magic page at its Trust group wanted)'):format(sname, tgame and 'the game\'s' or 'ours', tostring(Fl.pop), tostring(Menu.view), tostring(Aa.Magic.kind)));
                else n.party = n.party + 1; end
                if (game_opened(since(n0))) then err(sname .. ': Party > Trusts asked the game for a window'); end
            end
            Fl.pop = nil; Menu.view = nil; Fl.detent.Party = nil;
        end
        end
        Fl.cfg.game_pages.Trusts = was_tg; Aa.Magic.kind = nil;
    end

    return ('r17f2 check: Menu without Targets, %d Treasure (hidden empty, the pool with one), %d rerouted pages show the card, %d Closes by finger, %d Party > Trusts (the Magic page at its Trust group, both presets), %d Open Magic')
        :format(n.treasure, n.stubs, n.closes, n.party, n.magic);
end
