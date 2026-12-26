-- scenarios_progress.lua: the Progress page (xi_pg_progress.lua: Missions / Quests / Key Items / Currencies in ONE
-- page), drawn directly through the page frame (xi_ui_page: Page.begin / Pr.draw / Page.finish / Pr.handle) in the four
-- shapes. The fixtures are mock.lua's "progress page fixtures" block: the 0x056 quest / mission log, the two
-- Currencies replies, the host's name tables (asked for, served only when a state says so), key item categories.
-- run.lua's "progress page check" block calls this with T = { SCREENS, MOCK, REG, K, ERRORS, save, frame(press, keep, fn) }.
-- Recorded frames: <rec>/progress/<state>_<shape>.json. Returns the counts it checked.
return function (T)
    local MOCK, REG, K, ERRORS = T.MOCK, T.REG, T.K, T.ERRORS;
    local Page = require('xi_ui_page');
    local Pr = require('xi_pg_progress');
    local D = Pr.D;
    local Theme = require('xi_ui_theme');
    local FX = MOCK.progress;
    local count = { states = 0, frames = 0, taps = 0, themes = {} };
    local res_was = xi.res;
    local logged = {};

    local function feed(list) for _, p in ipairs(list) do Pr.on_packet('in', p.id, p.data); end end
    local Q = D.Q;
    local function fresh(o)
        o = o or {};
        Pr.reset(); D.reset(); Pr.sim = nil;
        D.flog = function (s) logged[#logged + 1] = s; end
        -- (r17n missions) o.dat: the game's own log DATs (the fixture) in place of the host's name tables; o.pk: whose log
        FX.on = not o.dat; D.no_names = (o.names == false);
        if (Q) then Q.reset(); Q.sim = o.dat and FX.dat or {}; end
        -- (12-11d quests) o.dat == 'names': the DATs not readable here, the names generated from them (xi_pg_progress_names)
        if (Q and o.dat == 'names') then Q.sim = nil; end
        if (o.log ~= false) then
            if (o.pk == 'bst') then feed(FX.bst_packets()); elseif (o.pk == 'main') then feed(FX.main_packets());
            else feed(FX.packets(o.limit_done ~= false)); end
            D.last56 = MOCK.clock - 10;   -- (the zone-in's burst long over)
        end
        if (o.cur1) then feed({ FX.cur1 }); end
        if (o.cur2) then feed({ FX.cur2 }); end
        xi.res = { key_item = function (id) return { id = id, category = FX.ki_cat[id] or 0 }; end };
        Pr.tab = o.tab or 2;
    end

    for sname, scr in pairs(T.SCREENS) do
        local cur_state = '?';
        local function err(t) ERRORS[#ERRORS + 1] = 'progress ' .. cur_state .. ' ' .. sname .. ': ' .. t; end
        local ctx = {};
        local last = {};
        -- one frame of the page; press: a finger down at { x, y }; keep: the finger of the last frame lifts
        local function frame(press, keep)
            ctx.now = MOCK.clock;
            ctx.flog = D.flog;
            ctx.press = function (k) REG.cmds[#REG.cmds + 1] = 'press:' .. k; end
            ctx.pick = function (i) REG.cmds[#REG.cmds + 1] = 'pick:' .. tostring(i); end
            ctx.open_game = function (what) REG.cmds[#REG.cmds + 1] = 'open:' .. tostring(what); end
            local claims = {};
            local cmds, ok, e = T.frame(press, keep, function (dl)
                K.frame(scr.W - 12);
                K.spring_set('pg_progress', 1);
                local env = { W = scr.W, H = scr.H, top = scr.sy + 8, foot = scr.H - scr.inset - 8, m = 8, now = MOCK.clock,
                    claim = function (owner, x, y, w, h) claims[#claims + 1] = { owner, x, y, w, h }; end };
                ctx.page_w = select(3, Page.rect(env, { id = 'progress' }));
                local spec = Pr.spec(ctx);
                local pg = Page.begin(dl, env, spec);
                if (pg.ready) then Pr.draw(ctx, dl, pg); end
                Page.finish(dl, pg);
                last.go = Pr.handle(ctx, pg);
                last.pg, last.spec = pg, spec;
            end);
            count.frames = count.frames + 1;
            if (not ok) then err('LUA ERROR ' .. tostring(e)); end
            last.cmds, last.claims = cmds, claims;
            return cmds;
        end
        local function tap(x, y) frame({ x, y }); frame(nil, true); last.tap_go = last.go; count.taps = count.taps + 1; return frame(); end
        local function find(s, exact)
            local ls = s:lower();
            for _, c in ipairs(last.cmds or {}) do
                if (c[1] == 'text' and type(c[5]) == 'string' and ((exact and c[5] == s) or (not exact and c[5]:lower():find(ls, 1, true)))) then return c; end
            end
            return nil;
        end
        -- a row of the list by its words, drawn or scrolled out of sight (the list's own sections)
        local function row_of(s, exact)
            local ls = s:lower();
            for _, sec in ipairs((Pr.last and Pr.last.view == 'list' and Pr.last.secs) or {}) do
                for _, f in ipairs({ sec.header or '', sec.footer or '' }) do if (not exact and f:lower():find(ls, 1, true)) then return sec; end end
                for _, r in ipairs(sec.rows) do
                    for _, f in ipairs({ r.title or '', r.sub or '', r.value or '' }) do
                        if ((exact and f == s) or (not exact and tostring(f):lower():find(ls, 1, true))) then return r; end
                    end
                end
            end
            return nil;
        end
        local function want(s) if (not find(s) and not row_of(s)) then err('"' .. s .. '" is not on the page'); end end
        local function wantnot(s) if (find(s) or row_of(s)) then err('"' .. s .. '" should not be on the page'); end end
        local function tap_text(s)
            local c = find(s, true) or find(s);
            local pg = last.pg;
            if (c and c[2][2] + 6 < pg.y + pg.h) then return tap(c[2][1] + 4, c[2][2] + 4); end
            local r = row_of(s, true) or row_of(s);   -- (scrolled out of sight on a short screen: as its tap does)
            if (r == nil or (r.sel == nil and r.pick == nil)) then err('cannot tap "' .. s .. '": not on the page'); return; end
            if (r.pick) then ctx.pick(r.pick); else Pr.sel = r.sel; end
            return frame();
        end
        -- a filter chip: by a finger where it is in sight, else set as its tap would (a long chip row scrolls)
        local function chip(label, set)
            local c = find(label);
            local pg = last.pg;
            if (c and c[2][1] > pg.x0 + 12 and c[2][1] + 8 < pg.x0 + pg.w0 - 12 and c[2][2] < pg.y + 90) then return tap(c[2][1] + 4, c[2][2] + 4); end
            set(); return frame();
        end
        local function tap_tab(i)
            local pg = last.pg;
            return tap(pg.x0 + 12 + (pg.w0 - 24) * (i - 0.5) / #Pr.TABS, pg.y0 + Page.HEAD + 22);
        end
        local function tap_back() local pg = last.pg; return tap(pg.x0 + 24, pg.y0 + 22); end
        local function tap_close() local pg = last.pg; return tap(pg.x0 + pg.w0 - 24, pg.y0 + 22); end
        local function state(name, o, fn)
            cur_state = name;
            fresh(o);
            ctx = { front = o and o.front, search = o and o.search };
            Theme.apply((o and o.theme) or 'dark');
            count.themes[(o and o.theme) or 'dark'] = true;
            frame(); frame();
            -- the frame: on the screen, one sheet claimed, its title bar there
            local pg = last.pg;
            if (pg.x0 < 0 or pg.y0 < scr.sy or pg.x0 + pg.w0 > scr.W + 0.5 or pg.y0 + pg.h0 > scr.H - scr.inset + 0.5) then err('the page is off the safe screen'); end
            if (#last.claims ~= 1 or last.claims[1][1] ~= 'sheet') then err('the page did not claim its sheet'); end
            for _, c in ipairs(last.cmds) do
                if (c[1] == 'text' and type(c[5]) == 'string' and c[5]:find('%.lua:%d+:')) then err('an error drawn: ' .. c[5]); end
            end
            T.save('progress/' .. name .. '_' .. sname, scr, last.cmds, { page = { pg.x0, pg.y0, pg.w0, pg.h0 }, body = { pg.x, pg.y, pg.w, pg.h } });
            if (fn) then fn(); end
            count.states = count.states + 1;
            Theme.apply('dark');
        end

        -- 1 the test case: a level 75 Beastmaster asks "is my limit break done, do I still need the testimony"
        state('quests_limit_done', { tab = 2 }, function ()
            want('Progress'); want('Quests'); want('Missions'); want('Key Items'); want('Currencies');
            if (not find('Menu', true)) then err('no Back to the Menu'); end
            chip('Jeuno', function () Pr.area = 4; end);
            want('Shattering Stars'); want('Level cap 75'); want('Completed'); want('New Worlds Await'); want('The Gobbiebag Part III');
            T.save('progress/quests_jeuno_' .. sname, scr, last.cmds, {});
            tap_text('Shattering Stars');
            if (not (Pr.last and Pr.last.view == 'detail')) then err('a quest row tap did not open its detail'); return; end
            if (Pr.last.state ~= 'done') then err('Shattering Stars is not shown completed'); end
            if (not Pr.last.described) then err('the quest\'s own text is not shown'); end
            if (not Pr.last.note) then err('no word on the testimony'); end
            want('Maat wants to see'); want('no longer needed');
            if (last.spec.back ~= 'Progress' or last.spec.tabs ~= nil) then err('the detail\'s Back is not the list'); end
            T.save('progress/quest_detail_done_' .. sname, scr, last.cmds, {});
            local n0 = #REG.cmds;
            tap_back();
            if (Pr.last.view ~= 'list' or last.tap_go ~= nil) then err('Back from the detail did not return to the list'); end
            if (#REG.cmds ~= n0) then err('Back from the detail pressed a game key with no game window in front'); end
            -- Completed, per area
            chip('Completed', function () Pr.qkind = 2; end);
            if (Pr.qkind ~= 2) then err('the Completed chip did not filter'); end
            want('Save My Sister'); want('Jeuno: completed');
            chip('San d\'Oria', function () Pr.area = 1; end);
            want('Rosel the Armorer'); wantnot('Save My Sister');
            tap_back();
            if (last.tap_go ~= 'menu') then err('Back at the list is not "menu"'); end
        end);
        -- 2 the other answer: the fight still to do
        state('quests_limit_open', { tab = 2, limit_done = false }, function ()
            chip('Jeuno', function () Pr.area = 4; end);
            tap_text('Shattering Stars');
            if (not (Pr.last and Pr.last.view == 'detail' and Pr.last.state == 'current')) then err('Shattering Stars is not shown current'); return; end
            want('Current'); want('testimony');
            T.save('progress/quest_detail_open_' .. sname, scr, last.cmds, {});
            tap_close();
            if (last.tap_go ~= 'close') then err('Close is not "close"'); end
        end);
        -- 3 before the host's name tables: numbered quests, the level-cap chain still named
        state('quests_no_names', { tab = 2, names = false }, function ()
            chip('Jeuno', function () Pr.area = 4; end);
            want('Shattering Stars'); wantnot('Quest 20'); want('under way'); want('could not be read');   -- (review) counted, never "Quest N"
            local said = false;
            for _, s in ipairs(logged) do if (s:find('quest names missing', 1, true)) then said = true; end end
            if (not said) then err('the missing names were not logged'); end
        end);
        -- 4 nothing read yet (the addon loaded after the zone-in): loading, then what is missing
        state('quests_not_read', { tab = 2, log = false }, function ()
            if (last.spec.state ~= 'loading') then err('not "loading" before the log arrives'); end
            MOCK.clock = MOCK.clock + Pr.WAIT + 1;
            frame();
            if (last.spec.state ~= 'empty') then err('not "empty" once the wait is over'); end
            want('Quests not read yet');
            T.save('progress/quests_empty_' .. sname, scr, last.cmds, {});
            if (Pr.claims('quest00')) then err('claims quest00 with nothing to show (it must fall to the generic list)'); end
            feed(FX.packets(true)); frame();
            -- (r17n) the burst still arriving (this fixture's server sends no Crystal War .. Coalition): a placeholder
            if (last.spec.state ~= 'loading') then err('half the log shown while the rest is on its way (' .. tostring(last.spec.state) .. ')'); end
            MOCK.clock = MOCK.clock + D.SETTLE + 0.5; frame();
            if (last.spec.state ~= nil) then err('still not ready after the log arrived'); end
            if (not Pr.claims('menu    quest00')) then err('does not claim quest00 once the log is read'); end
        end);
        -- (review) half an area's log read (its current packet here, its completed one not yet): nothing about it is
        -- stated as fact: no state for a quest, no count on its chip, no totals, "Not read" on the level-cap rows
        state('quests_half_read', { tab = 2 }, function ()
            D.ports[0x00A8] = nil;
            Pr.area = 4; frame(); frame();
            if (D.quest_state(4, D.CAP_FIRST) ~= nil) then err('a quest\'s state given with half its area read: ' .. tostring(D.quest_state(4, D.CAP_FIRST))); end
            if (D.quest_count(4, 'current') ~= nil) then err('a count of current quests with the completed log not read'); end
            if (D.quest_count(1, 'current') == nil) then err('an area read in full has no count'); end
            want('Not read'); want('Not read yet');
            wantnot('Not started'); wantnot('None under way here');
        end);
        -- 5 missions: current per storyline, completed per storyline, the detail
        state('missions', { tab = 1 }, function ()
            want('Moon Reading'); want('Windurst missions'); want('Rank 10'); want('The Sealed Shrine'); want('Rise of the Zilart');
            want('Treasures of Aht Urhgan'); wantnot('Mission 13'); want('A mission is under way');   -- (review) never "Mission N"
            tap_text('Moon Reading');
            if (not (Pr.last and Pr.last.view == 'detail')) then err('a mission row tap did not open its detail'); return; end
            want('The Star Sibyl has summoned'); want('Current');
            T.save('progress/mission_detail_' .. sname, scr, last.cmds, {});
            tap_back();
            chip('Completed', function () Pr.mkind = 2; end);
            if (Pr.mkind ~= 2) then err('the missions\' Completed chip did not filter'); end
            want('Doll of the Dead'); want('Saintly Invitation');
            T.save('progress/missions_completed_' .. sname, scr, last.cmds, {});
        end);
        -- 6 key items: by category, the description
        -- (r17n) the names as the page reads them (the mock's follow res/realres.lua where a checkout has it: the main
        -- tree's run said "Airship pass" / "Map of the Jeuno area" / "magicite" were not on the page)
        local function ki_name(id) for _, k in ipairs(D.key_items().list) do if (k.id == id) then return k.name; end end return '?'; end
        state('keyitems', { tab = 3 }, function ()
            -- the map (category 3) and a key item named unlike it (realres.lua names 5, 6 and 7 all "letter to the consuls")
            local map = ki_name(6);
            local pass_id = 5;
            for _, id in ipairs({ 5, 1, 2, 3, 4, 8, 9 }) do
                local n, same = ki_name(id), 0;
                for _, k in ipairs(D.key_items().list) do if (k.name == n) then same = same + 1; end end
                if (same == 1 and n ~= map) then pass_id = id; break; end
            end
            local pass = ki_name(pass_id);
            want('14 key items'); want(pass); want('Permanent');
            chip('Magical Maps', function () Pr.kcat = 3; end);
            if (Pr.kcat ~= 3) then err('the category chip did not filter'); end
            want(map); wantnot(pass); want('1 key item');
            chip('All', function () Pr.kcat = nil; end);
            tap_text(pass);
            if (not (Pr.last and Pr.last.view == 'detail')) then err('a key item row tap did not open its detail'); return; end
            if (pass_id == 5) then want('the airships'); end
            want('In your key items');
            T.save('progress/keyitem_detail_' .. sname, scr, last.cmds, {});
        end);
        -- 7 currencies: both pages, each known only once the game's own window was opened
        state('currencies', { tab = 4, cur1 = true }, function ()
            want('Gil'); want('Conquest Points (Windurst)'); want('48,210'); want('Sparks of Eminence'); want('99,999');
            chip('Currencies 2', function () Pr.cpage = 2; end);
            if (Pr.cpage ~= 2) then err('the Currencies 2 chip did not switch'); end
            MOCK.clock = MOCK.clock + Pr.WAIT + 1; frame();
            want('Not read yet'); want('Currencies 2 in the game once');
            feed({ FX.cur2 }); frame();
            want('Bayld'); want('734,500'); want('Escha Silt');
            T.save('progress/currencies2_' .. sname, scr, last.cmds, {});
        end);
        -- 8 the game's own Currencies window in front: claimed while its reply is on the way, filled when it comes;
        -- Back is the game's Escape
        state('currencies_window', { tab = 2, front = 'menu    currency' }, function ()
            if (Pr.tab ~= 4) then err('the game\'s Currencies window did not bring its tab'); end
            if (not Pr.claims('menu    currency')) then err('the Currencies window is not claimed while its reply is on the way'); end
            feed({ FX.cur1 }); frame();
            want('Beastman\'s Seals'); want('212');
            local n0 = #REG.cmds;
            tap_back();
            local esc = false;
            for k = n0 + 1, #REG.cmds do if (REG.cmds[k] == 'press:escape') then esc = true; end end
            if (not esc or last.tap_go ~= 'menu') then err('Back did not press the game\'s Escape'); end
        end);
        -- 9 a game window with captioned rows and nothing read: mirrored, a tap picks the game's row
        state('mirror', { tab = 1, log = false, front = 'menu    missionm' }, function ()
            Pr.sim = FX.window('missionm', { 'Nations', 'Zilart', 'Promathia', 'Aht Urhgan' });
            frame();
            if (not Pr.claims('menu    missionm')) then err('a captioned window is not claimed'); end
            want('Zilart'); want('In the game\'s window');
            local n0 = #REG.cmds;
            tap_text('Promathia');
            local picked = false;
            for k = n0 + 1, #REG.cmds do if (REG.cmds[k] == 'pick:3') then picked = true; end end
            if (not picked) then err('a mirrored row tap did not pick the game\'s item'); end
            Pr.sim = FX.window('quest00', { '', '', '' });
            if (Pr.claims('menu    quest00')) then err('an uncaptioned window with nothing read is claimed'); end
            Pr.sim = nil;
        end);
        -- (r17n missions) the test question: a level 75 with few unlocks reads where they are in each storyline. The
        -- phone's own 0x056 bytes (the Beastmaster), named from the game's own log DATs (the fixture)
        state('bst_missions', { tab = 1, dat = true, pk = 'bst' }, function ()
            want('Under way'); want('Windurst missions'); want('No mission under way'); want('12 completed');
            want('Welcome t\'Norg'); want('Rise of the Zilart'); want('Rumors from the West'); want('The Sacred City of Adoulin');
            want('The Ties That Bind'); want('Land of Sacred Serpents'); want('Cavernous Maws');
            want('Not begun'); want('Chains of Promathia'); want('A Crystalline Prophecy'); want('A Shantotto Ascension');
            wantnot('Mission 4'); wantnot('could not be read'); wantnot('next host build'); wantnot('A mission is under way');
            T.save('progress/bst_missions_' .. sname, scr, last.cmds, {});
            -- the nation: between missions, how far, the last one done; the game's own log for the rest
            tap_text('Windurst missions');
            if (not (Pr.last and Pr.last.view == 'detail')) then err('the nation row did not open its detail'); return; end
            want('No mission under way'); want('12 completed'); want('last: The Shadow Awaits'); want('Details in the game\'s log');
            if (not (last.spec.actions and last.spec.actions[1] and last.spec.actions[1].key == 'open_log')) then err('no "Open the game\'s log" on a mission'); end
            T.save('progress/bst_nation_detail_' .. sname, scr, last.cmds, {});
            tap_back();
            -- not begun: the game's own "To begin" note, under its own heading
            tap_text('Chains of Promathia');
            want('Not begun'); want('To Begin CoP'); want('Tales\' Beginning'); want('Delkfutt');
            if (not Pr.last.described) then err('the game\'s "To begin" text is not shown'); end
            T.save('progress/bst_cop_detail_' .. sname, scr, last.cmds, {});
            -- the game's own log, by its button: missionm opened, our page shut
            local n0 = #REG.cmds;
            local pg = last.pg;
            Pr.handle(ctx, { action = 'open_log' });
            local opened = false;
            for k = n0 + 1, #REG.cmds do if (REG.cmds[k] == 'open:missionm') then opened = true; end end
            if (not opened) then err('"Open the game\'s log" did not open missionm'); end
            if (Pr.sel ~= nil) then err('the detail stayed after the game\'s log opened'); end
            frame();
            tap_text('Welcome t\'Norg');
            want('Current'); want('The game\'s orders for'); want('1 completed');
            if (not Pr.last.described) then err('the mission\'s own orders are not shown'); end
            T.save('progress/bst_zilart_detail_' .. sname, scr, last.cmds, {});
        end);
        state('bst_quests', { tab = 2, dat = true, pk = 'bst' }, function ()
            want('All areas'); want('Trust: San d\'Oria'); want('The Gobbiebag Part I'); want('Chocobo on the Loose!');
            want('An Explorer\'s Footsteps'); want('An Understanding Overlord?'); want('The Truth Beckons'); want('Abyssea');
            wantnot('+An Understanding'); wantnot('under way'); wantnot('could not be read'); wantnot('next host build'); wantnot('Crystal War'); wantnot('Coalition');
            T.save('progress/bst_quests_' .. sname, scr, last.cmds, {});
            tap_text('The Gobbiebag Part I');
            if (not (Pr.last and Pr.last.view == 'detail' and Pr.last.described)) then err('a quest\'s own text is not shown'); end
            want('Client:'); want('Jeuno');
            tap_back();
            chip('Completed', function () Pr.qkind = 2; end);
            want('Path of the Beastmaster'); want('Shattering Stars'); want('A Journey Begins'); want('Records of Eminence');
            T.save('progress/bst_quests_done_' .. sname, scr, last.cmds, {});
            chip('Jeuno', function () Pr.area = 4; end);
            want('Level cap'); want('New Worlds Await');
        end);
        -- (12-11d quests) the host cannot open the log DATs: every quest and mission still by the game's own name (the
        -- generated table), and no text but the game's: the detail says "Details in the game's log"
        state('names_missions', { tab = 1, dat = 'names', pk = 'bst' }, function ()
            want('Welcome t\'Norg'); want('Rumors from the West'); want('The Sacred City of Adoulin'); want('The Ties That Bind');
            want('Windurst missions'); want('12 completed'); want('Not begun'); want('Chains of Promathia');
            wantnot('Mission 4'); wantnot('Mission 110'); wantnot('could not be read'); wantnot('next host build'); wantnot('A mission is under way');
            for _, k in ipairs({ 'zilart', 'adoulin', 'rhapsodies' }) do
                local L = Q.log('missions', k);
                if (not (L and L.from == 'names')) then err(k .. ': not read from the generated names (' .. tostring(L and L.from) .. ')'); end
            end
            T.save('progress/names_missions_' .. sname, scr, last.cmds, {});
            tap_text('Welcome t\'Norg');
            if (not (Pr.last and Pr.last.view == 'detail')) then err('the mission row did not open its detail'); return; end
            want('Details in the game\'s log'); wantnot('The game\'s orders for');
            if (Pr.last.described) then err('a mission text shown with no game text to show'); end
        end);
        state('names_quests', { tab = 2, dat = 'names', pk = 'bst' }, function ()
            want('Trust: San d\'Oria'); want('The Gobbiebag Part I'); want('Chocobo on the Loose!'); want('An Explorer\'s Footsteps');
            want('An Understanding Overlord?'); want('The Truth Beckons');
            wantnot('+An Understanding'); wantnot('under way');
            for _, c in ipairs(last.cmds) do if (c[1] == 'text' and type(c[5]) == 'string' and c[5]:match('^Quest %d+$')) then err('a numbered quest: ' .. c[5]); end end wantnot('could not be read'); wantnot('next host build');
            T.save('progress/names_quests_' .. sname, scr, last.cmds, {});
            tap_text('The Gobbiebag Part I');
            if (not (Pr.last and Pr.last.view == 'detail')) then err('the quest row did not open its detail'); return; end
            want('Details in the game\'s log'); wantnot('Client:');
            if (Pr.last.described) then err('a quest text shown with no game text to show'); end
            tap_back();
            chip('Completed', function () Pr.qkind = 2; end);
            want('Path of the Beastmaster'); want('Shattering Stars'); want('Records of Eminence'); want('Unity Concord');
        end);
        -- (r17n) the zone-in's burst half in: placeholders, never half of it
        state('bst_loading', { tab = 1, dat = true, log = false }, function ()
            -- the first few of the burst: the missions' current port and two quest areas, the rest not yet
            for _, p in ipairs(FX.bst_packets()) do
                local port = p.data:byte(0x25) + p.data:byte(0x26) * 256;
                if (port == 0xFFFF or port == 0x0050 or port == 0x0090) then feed({ p }); end
            end
            frame();
            if (Pr.built.state ~= 'loading' or Pr.built.secs ~= nil) then err('missions: half the log shown (' .. tostring(Pr.built.state) .. ')'); end
            Pr.tab = 2; frame();
            if (Pr.built.state ~= 'loading' or Pr.built.secs ~= nil) then err('quests: half the log shown (' .. tostring(Pr.built.state) .. ')'); end
            feed(FX.bst_packets()); MOCK.clock = MOCK.clock + D.SETTLE + 0.5; frame();
            if (Pr.built.state ~= nil or Pr.built.secs == nil) then err('not ready once the log is in'); end
            want('The Gobbiebag Part I');
        end);
        -- Onzozo's main-like state: every storyline far along
        state('main_missions', { tab = 1, dat = true, pk = 'main' }, function ()
            want('Moon Reading'); want('Rank 10'); want('Eternal Mercenary'); want('The Last Verse'); want('Into the Fire');
            want('The Serpentine Labyrinth'); want('Over the Rainbow'); want('Rise of the Zilart');
            T.save('progress/main_missions_' .. sname, scr, last.cmds, {});
            chip('Completed', function () Pr.mkind = 2; end);
            want('Doll of the Dead'); want('The Celestial Nexus'); want('Ancient Vows');
            T.save('progress/main_missions_done_' .. sname, scr, last.cmds, {});
        end);
        -- 10 the name filter, and the other two themes
        state('search', { tab = 3, search = 'magicite' }, function ()
            -- the search narrows to the names holding the word, whatever names this checkout's mock has
            Pr.reset(); ctx.search = ki_name(2):lower():sub(1, 6); Pr.tab = 3; frame();
            local n = 0;
            for _, k in ipairs(D.key_items().list) do if (k.name:lower():find(ctx.search, 1, true)) then n = n + 1; end end
            want(ki_name(2)); want(((n == 1) and '1 key item' or (n .. ' key items')));
            if (n < 14) then
                for _, k in ipairs(D.key_items().list) do if (not k.name:lower():find(ctx.search, 1, true)) then wantnot(k.name); break; end end
            end
        end);
        state('quests_ffxi', { tab = 2, theme = 'ffxi' }, function () chip('Jeuno', function () Pr.area = 4; end); want('Level cap'); end);
        state('missions_light', { tab = 1, theme = 'light' }, function () want('Moon Reading'); end);
        -- every tab by a finger on the frame's own tab bar
        state('tabs', { tab = 2, cur1 = true }, function ()
            for i = 1, #Pr.TABS do
                tap_tab(i);
                if (Pr.tab ~= i) then err('the tab bar\'s segment ' .. i .. ' did not switch'); end
            end
        end);
    end
    Pr.reset(); D.reset(); Pr.sim = nil; FX.on = false; D.no_names = nil; xi.res = res_was;
    if (Q) then Q.reset(); Q.sim = nil; end
    D.flog = nil;
    return count;
end
