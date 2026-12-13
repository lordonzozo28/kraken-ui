-- check_r17f1.lua (r17f1 hotfix): run.lua's "r17f1 check" block. What Onzozo hit on the phone with r17f, each as a check
-- that fails on the r17f code:
--   typing   the feather (hot-chat2: a tap an EMPTY line with no channel used yet, no leftover "/s " / "/p "; a hold, a
--            shortcut: a line with just "/"), the
--            log search and the Menu search ask for the keyboard (xi.ui.type), in all four shapes; a prefix goes in
--            only once the game's line is open. (The host half - the request reaching a keyboard-up state with a stale
--            text input - is tests/fullui_type_test.c.)
--   tray     no Utility section and nothing of it (Type, Run, Mount, Trusts, Sound reset, Mute, Full UI off) in the band
--   homes    Menu holds Trusts and Mount; Menu > Layout holds Full UI (its tap sends /fullui off), Sound reset and Mute
--            as labelled rows, in all four shapes, by finger
--   map      the game's map windows (map0, mapv1, mapv2, mapscan) and the merit windows are never claimed by our sheets
--   items    Use for a worn enchanted ring (/item "Warp Ring" <me>) on its record and its equipment slot; not worn:
--            Use shown disabled with its reason; the Usable filter lists it; the action menu's Items opens Usable
--   safety   no "Show original" anywhere; no red flash on engaging; the round-buttons and names-under switches gone
-- Returns the summary line; failures go to ERRORS (run.lua's).
local HERE_R17 = (debug.getinfo(1, 'S').source:match('^@(.*)/[^/]*$') or '.');
return function (E)
    local frame_float, SCREENS, SC, MOCK, REG, K, F = E.frame_float, E.SCREENS, E.SC, E.MOCK, E.REG, E.K, E.F;
    local Fl = require('xi_ui_float');
    local n = { typing = 0, tray = 0, homes = 0, map = 0, items = 0, safety = 0 };
    local function err(t) ERRORS[#ERRORS + 1] = 'r17f1: ' .. t; end
    local base_sc;
    for _, sc in ipairs(SC(MOCK, F, REG, K)) do if (sc.name == 'v7/idle_buffs') then base_sc = sc; end end
    local function since(n0) local o = {}; for k = n0 + 1, #REG.cmds do o[#o + 1] = REG.cmds[k]; end return o; end
    local function texts(cmds, want)
        local out = {};
        for _, c in ipairs(cmds) do if (c[1] == 'text' and c[5] == want) then out[#out + 1] = c; end end
        return out;
    end

    -- ---------------------------------------------------------------- typing: the chat tab's hold, the feather's tap
    for sname, scr in pairs(SCREENS) do
        if (base_sc) then base_sc.setup(scr); end
        K.frame(scr.W - 12);
        if (Fl.ctx) then Fl.ctx.last_prefix = '/p '; end   -- (a channel used before: the tap must not reuse it)
        Fl.bubbles = {}; if (Fl.broken) then Fl.broken.bubbles = nil; end if (Fl.errs) then Fl.errs.bubbles = 0; end Fl.pop = nil;
        if (Fl.set_drawer) then Fl.set_drawer(true, Fl.ctx or F.ctx); end   -- (the round chat button rides the open drawer)
        local o = { name = 'r17f1/chat_button', float = true, drawer_model = true, real_band = true };
        Fl.chat_btn = nil; frame_float(scr, o); frame_float(scr, o);
        -- (hot-burst, hot-chat2) the round speech-bubble button gone; the chat drawer's tab has no hold; a TAP on the
        -- feather types a plain chat line (an EMPTY line with no channel used yet: no leftover "/s " / "/p "; after one,
        -- that channel), its hold an empty "/" line
        local Lg = package.loaded['xi_ui_log'];
        if (Fl.chat_btn ~= nil) then err(sname .. ': a round chat button still drawn beside the tab'); end
        if (Lg == nil or Lg.grip == nil) then err(sname .. ': no chat drawer tab (chat ' .. tostring(Fl.cfg.chat) .. ', drawer ' .. tostring(Fl.drawer) .. ', sit ' .. tostring(Fl.sit) .. ', log ' .. tostring(Fl.Log and Fl.Log.on and Fl.Log.on(Fl)) .. ', pad ' .. tostring(Fl.cfg.pad) .. ')'); end
        local b = Lg and Lg.slash;
        if (b == nil) then err(sname .. ': no feather beside the tab');
        else
            local function opened(press_n)
                local t0, n0 = REG.typed, #REG.cmds;
                frame_float(scr, { name = o.name, float = true, drawer_model = true, real_band = true, press = { b[1], b[2] } });
                for _ = 1, press_n do frame_float(scr, { name = o.name, float = true, drawer_model = true, real_band = true, press = { b[1], b[2] }, keep_touch = true }); end
                frame_float(scr, { name = o.name, float = true, drawer_model = true, real_band = true, keep_touch = true });
                frame_float(scr, { name = o.name, float = true, drawer_model = true, real_band = true, keep_touch = true });
                local pre;
                for _, c in ipairs(since(n0)) do local si = c:match('^set_input:(.*)$'); if (si) then pre = si; end end
                return REG.typed > t0, pre;
            end
            for _, c in ipairs({ Fl.ctx, F.ctx }) do if (c) then c.last_prefix = nil; end end
            local typed, pre = opened(0);
            if (not typed) then err(sname .. ': a tap on the feather asked for no keyboard'); end
            if (pre ~= nil and pre ~= '') then err(sname .. ': a tap on the feather prefilled "' .. pre .. '" with no channel used (must be empty)'); end
            if (typed and (pre == nil or pre == '')) then n.typing = n.typing + 1; end
            frame_float(scr, o); frame_float(scr, o);
            typed, pre = opened(35);
            if (not typed or pre ~= '/') then err(('%s: a hold on the feather gave %s, not a "/" line'):format(sname, tostring(pre)));
            else n.typing = n.typing + 1; end
        end
    end
    -- the log search and the Menu search: each asks for the keyboard (the same route as the chat button)
    do
        local Lg = package.loaded['xi_ui_log'];
        local okM, Menu = pcall(require, 'xi_ui_menu');
        local ctx = Fl.ctx or F.ctx;
        if (ctx and ctx.compose) then
            local t0 = REG.typed;
            ctx.compose('/fullui logfind ');   -- (what the log search's field sends)
            if (REG.typed == t0) then err('the log search asked for no keyboard'); else n.typing = n.typing + 1; end
            t0 = REG.typed;
            ctx.compose('/fullui find ');      -- (the Menu's and the band's search field)
            if (REG.typed == t0) then err('the Menu search asked for no keyboard'); else n.typing = n.typing + 1; end
        else err('no ctx.compose to check the searches with'); end
        local _ = Lg, okM, Menu;
    end

    -- ---------------------------------------------------------------- the tray: no Utility
    do
        local Dk = require('xi_ui_dock');
        local secs = Dk.board_sections and Dk.board_sections(Fl.ctx or F.ctx) or nil;
        if (secs == nil) then err('the band\'s sections not readable');
        else
            local bad = { Utility = true };
            for _, s in ipairs(secs) do
                if (bad[s.name]) then err('the tray still has a ' .. s.name .. ' section'); end
                for _, it in ipairs(s.items or {}) do
                    if (it.k == 'util') then err('the tray still has the utility item ' .. tostring(it.name)); end
                end
            end
            n.tray = n.tray + 1;
        end
    end

    -- ---------------------------------------------------------------- homes: Menu and Layout, by finger
    do
        local Menu = require('xi_ui_menu');
        local have = {};
        for _, e in ipairs(Menu.ENTRIES or {}) do have[e.label] = true; end
        for _, l in ipairs({ 'Trusts', 'Mount', 'Layout', 'Map' }) do
            if (not have[l]) then err('Menu has no ' .. l); else n.homes = n.homes + 1; end
        end
        local Ly = require('xi_ui_layout');
        local rows = {};
        for _, sec in ipairs(Ly.sections_raw(Fl.ctx or F.ctx) or {}) do for _, r in ipairs(sec.rows or {}) do rows[r.key or ''] = r; end end
        for _, k in ipairs({ 'sound_reset', 'mute' }) do   -- (Kraken UI: no Mode section, the Kraken button's menu is the one place)
            if (rows[k] == nil) then err('Layout has no ' .. k .. ' row'); elseif (not rows[k].title or rows[k].title == '') then err('Layout ' .. k .. ' has no label'); else n.homes = n.homes + 1; end
        end
        for _, k in ipairs({ 'fan', 'band_labels' }) do if (rows[k]) then err('Layout still has the ' .. k .. ' switch'); end end
        -- (Kraken UI, Onzozo 13 Dec: "only one menu to control it") by finger: Menu > Layout shows no mode row of its own
        -- in any shape (the Kraken button's menu is the one place)
        for sname, scr in pairs(SCREENS) do
            if (base_sc) then base_sc.setup(scr); end
            K.frame(scr.W - 12);
            Fl.pop = nil; K.scroll_reset('fu_layout'); Fl.open('Layout', Fl.ctx or F.ctx);
            local o = { name = 'r17f1/layout' };
            local cmds;
            for _ = 1, 4 do cmds = frame_float(scr, o); end
            if (texts(cmds, 'Touch Controller')[1] ~= nil) then err(sname .. ': Menu > Layout still has a Touch Controller row (one menu: the Kraken\'s)');
            else n.homes = n.homes + 1; end
            Fl.pop = nil;
        end
    end

    -- ---------------------------------------------------------------- the map and merit windows: the game's own
    for _, w in ipairs({ 'map0', 'mapv1', 'mapv2', 'mapscan', 'merit1', 'merit2', 'merit3' }) do
        local name = ('menu    %-8s'):format(w);
        if (Fl.world_claims and Fl.world_claims(name)) then err(w .. ' is claimed by our sheet (the game\'s own window must show)');
        else n.map = n.map + 1; end
    end

    -- the Map page with a map picture on the phone's binding (no AddImageRounded): drawn, no error line on the page
    do
        local MapP = require('xi_ui_map');
        local dl = E.DL;
        local had = dl.AddImageRounded;
        dl.AddImageRounded = nil;
        MapP.sim_map = { image = 'MAP:mapsim', w = 512, h = 512, ox = 256, oy = 256, sx = 2, sy = -2 };
        for sname, scr in pairs(SCREENS) do
            if (base_sc) then base_sc.setup(scr); end
            K.frame(scr.W - 12);
            Fl.pop = nil; Fl.open('Map', Fl.ctx or F.ctx);
            local cmds;
            for _ = 1, 3 do cmds = frame_float(scr, { name = 'r17f1/map' }); end
            local bad, img = nil, false;
            for _, c in ipairs(cmds) do
                if (c[1] == 'text' and type(c[5]) == 'string' and (c[5]:find('attempt', 1, true) or c[5]:find('xi_ui_map', 1, true))) then bad = c[5]; end
                if (c[1] == 'image' and c[2] == 'MAP:mapsim') then img = true; end
            end
            if (bad) then err(sname .. ': the Map page shows an error: ' .. bad);
            elseif (not img) then err(sname .. ': the Map page drew no map picture without AddImageRounded');
            else n.map = n.map + 1; end
            Fl.pop = nil;
        end
        dl.AddImageRounded = had; MapP.sim_map = nil;

        -- (r17f1b) the phone's real draw-list exports only (host/addons/gui_lua_gen.inc's ImDrawList table), a radar
        -- whose entries miss numbers, and a page that throws: never a red line; a throw opens the game's map instead
        local allowed, fh = {}, io.open(HERE_R17 .. '/../../host/addons/gui_lua_gen.inc', 'r');
        if (fh) then
            local src = fh:read('*a'); fh:close();
            local blk = src:match('methods_ImDrawList%[%]%s*=%s*(%b{})') or '';
            for nm in blk:gmatch('"([%w_]+)"') do allowed[nm] = true; end
        end
        local removed = {};
        if (next(allowed)) then
            for k, v in pairs(dl) do if (type(v) == 'function' and k:match('^[A-Z]') and not allowed[k]) then removed[k] = v; dl[k] = nil; end end
        else err('the phone\'s draw-list exports not found in gui_lua_gen.inc'); end
        local G = require('xi_ui_game');
        local radar0 = G.radar;
        G.radar = function () return { list = { { kind = 'mob', name = nil, idx = 210, dist = nil, dx = nil, dy = 3 }, { kind = 'npc', dist = 4 } } }; end
        MapP.sim_map = { image = 'MAP:mapsim', w = 512, h = 512, ox = 256, oy = 256, sx = 2, sy = -2 };
        for sname, scr in pairs(SCREENS) do
            if (base_sc) then base_sc.setup(scr); end
            K.frame(scr.W - 12);
            Fl.pop = nil; Fl.open('Map', Fl.ctx or F.ctx);
            local cmds;
            for _ = 1, 3 do cmds = frame_float(scr, { name = 'r17f1/map_phone' }); end
            for _, c in ipairs(cmds) do
                if (c[1] == 'text' and type(c[5]) == 'string' and c[5]:find('fullui:', 1, true)) then err(sname .. ': Map on the phone binding / a bad radar: ' .. c[5]); break; end
            end
            if (Fl.pop ~= nil or MapP.ov == nil) then err(sname .. ': Map on the phone binding closed itself (or came up as a sheet)'); else n.map = n.map + 1; end   -- (map2: an overlay)
            Fl.pop = nil; if (MapP.ov) then MapP.ov_close(); end
        end
        for k, v in pairs(removed) do dl[k] = v; end
        G.radar = radar0; MapP.sim_map = nil;
        -- a Map page that throws: the game's map, no red line
        local draw0, ov0 = MapP.draw, MapP.overlay;
        MapP.draw = function () error('attempt to test the fail-safe'); end
        MapP.overlay = MapP.draw;   -- (map2: the Map is an overlay)
        for sname, scr in pairs(SCREENS) do
            if (base_sc) then base_sc.setup(scr); end
            K.frame(scr.W - 12);
            Fl.pop = nil; Fl.open('Map', Fl.ctx or F.ctx);
            local n0 = #REG.cmds;
            local cmds = frame_float(scr, { name = 'r17f1/map_throws' });
            local red, game = false, false;
            for _, c in ipairs(cmds) do if (c[1] == 'text' and type(c[5]) == 'string' and c[5]:find('fullui:', 1, true)) then red = true; end end
            for k = n0 + 1, #REG.cmds do local ck = tostring(REG.cmds[k]); if (ck:find('map0', 1, true) or ck:find('/map', 1, true)) then game = true; end end   -- (r17g: the current area's map, /map)
            if (red) then err(sname .. ': a throwing Map page drew a red line'); end
            if (Fl.pop == 'Map' or MapP.ov ~= nil) then err(sname .. ': a throwing Map page stayed open'); end
            if (not game) then err(sname .. ': a throwing Map page did not open the game\'s map (' .. table.concat(REG.cmds, ' ', n0 + 1) .. ')'); end
            if (not red and Fl.pop ~= 'Map' and game) then n.map = n.map + 1; end
            Fl.pop = nil; if (MapP.ov) then MapP.ov_close(); end
        end
        MapP.draw, MapP.overlay = draw0, ov0;
        Fl.broken.map = nil;   -- (map2: one failure turns the Map off for the session; the next checks start fresh)
    end

    -- ---------------------------------------------------------------- items: the worn warp ring
    do
        local G = require('xi_ui_game');
        local B = require('xi_ui_bags');
        local Eq = require('xi_ui_equip');
        local ring = { kind = 'gear', usable = true, equipped = true, name = 'Warp Ring', bag = 8, it = { Flags = 0x0200 + 0x8000 + 0x4000, MaxCharges = 1 } };
        if (G.use_command(ring) ~= '/item "Warp Ring" <me>') then err('a worn Warp Ring has no Use (' .. tostring(G.use_command(ring)) .. ')'); else n.items = n.items + 1; end
        local loose = { kind = 'gear', usable = true, equipped = false, name = 'Warp Ring', bag = 0, it = ring.it };
        if (G.use_command(loose) ~= nil) then err('an unworn Warp Ring offers a Use that the game would refuse'); end
        local acts = B.actions(loose);
        local dis = false;
        for _, a in ipairs(acts) do if (a[1] == 'Use' and a[3] == 'x' and (a[4] or ''):find('Equip it first')) then dis = true; end end
        if (not dis) then err('an unworn Warp Ring\'s record has no disabled Use with its reason'); else n.items = n.items + 1; end
        if (not (B.matches and B.matches(ring, 'use'))) then err('the Usable filter leaves the Warp Ring out'); else n.items = n.items + 1; end
        if (Eq.worn_use == nil or Eq.worn_use({ name = 'Warp Ring', it = ring.it }) ~= '/item "Warp Ring" <me>') then err('the equipment slot of a worn Warp Ring has no Use');
        else n.items = n.items + 1; end
        if (Eq.worn_use({ name = 'Leather Ring', it = { Flags = 0x0800 } }) ~= nil) then err('a plain ring got a Use'); end
        -- the action menu's Items: the usable list
        local Act = require('xi_ui_actions').Actions;
        B.filter = 1;
        local ctx = Fl.ctx or F.ctx;
        local rows = Act.rows(ctx);
        for _, r in ipairs(rows) do if (r.title == 'Items') then Act.activate(ctx, r); end end
        if (B.filter ~= 2) then err('the action menu\'s Items opened Bags without the Usable filter'); else n.items = n.items + 1; end
        B.filter = 1; Fl.pop = nil;
    end

    -- ---------------------------------------------------------------- safety
    do
        if (Fl.show_original_on) then err('Show original is on'); end
        local Mo = package.loaded['xi_ui_moments'];
        if (Mo and Mo.engage_flash) then err('the red engage flash is on'); end
        n.safety = n.safety + 1;
    end

    return ('r17f1 check: %d typing, %d tray, %d homes (Layout > Full UI by finger in each shape), %d map / merit windows the game\'s own, %d item Use, %d safety')
        :format(n.typing, n.tray, n.homes, n.map, n.items, n.safety);
end
