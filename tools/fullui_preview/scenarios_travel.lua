-- scenarios_travel.lua: the Travel page (xi_pg_travel.lua: Ready now / Spells / Gear / Items / Places), drawn directly
-- through the page frame (xi_ui_page: Page.begin / Tr.draw / Page.finish) in the four shapes.
-- Three characters: a BLM 99 with Warp, a Warp Ring worn, an Instant Warp (and a Warp Cudgel and a Dimensional Ring
-- not worn); a BST 75 with only a Warp Cudgel and a scroll in the bag; one with nothing. (r17n travel) Onzozo's second
-- character: a BST 75 / WAR 37 with few unlocks (home point in Norg, no Unity, Warp learned on BLM long ago, one Warp
-- Ring in the Wardrobe on its reuse); the same with nothing at all.
-- A small fake game answers the page's commands as the game would: /equip changes what is worn, /item runs the cast bar.
-- run.lua's "travel page check" block calls this with T = { SCREENS, MOCK, REG, K, ERRORS, save, frame(press, keep, fn) }.
-- Recorded frames: <rec>/travel/<state>_<shape>.json. Returns the counts it checked.
return function (T)
    local MOCK, REG, K, ERRORS = T.MOCK, T.REG, T.K, T.ERRORS;
    local Page = require('xi_ui_page');
    local Tr = require('xi_pg_travel');
    local Gm = require('xi_ui_game');
    local Theme = require('xi_ui_theme');
    local count = { states = 0, frames = 0, taps = 0, jobs = 0, themes = {} };
    local player = AshitaCore:GetMemoryManager():GetPlayer();
    local BASE = 0x3C307D70;
    local DIM = 26176;   -- (a stand-in id: a Dimensional Ring whose data gives its delay and reuse)
    local GRIP = 19024;  -- (actions, T8: a stand-in grip)
    local SLOT = { main = 0, sub = 1, range = 2, ammo = 3, head = 4, body = 5, hands = 6, legs = 7, feet = 8, neck = 9, waist = 10,
        ear1 = 11, ear2 = 12, ring1 = 13, ring2 = 14, back = 15 };

    -- what the states change, kept and put back at the end
    local keep = { items = MOCK.items, equipped = MOCK.equipped, more_items = MOCK.more_items, extra = MOCK.extra, cd = MOCK.spell_cd,
        mp = MOCK.members[0].mp, main_job = MOCK.main_job, main_lvl = MOCK.main_lvl, sub_job = MOCK.sub_job, sub_lvl = MOCK.sub_lvl,
        castpct = MOCK.castpct, dim_more = MOCK.item_more and MOCK.item_more[DIM], hp = rawget(player, 'GetHomepoint'), theme = Theme.name };
    local function spell(name, mp, targets, job, lvl, index)
        local lv = {}; for j = 1, 24 do lv[j] = -1; end
        lv[job + 1] = lvl;
        return { Name = { name, name }, Type = 2, ManaCost = mp, Targets = targets, LevelRequired = lv, Index = index };
    end
    local SPELLS = { [261] = spell('Warp', 100, 1, 4, 17, 261), [262] = spell('Warp II', 150, 4, 4, 40, 262), [263] = spell('Escape', 125, 1, 4, 29, 263),
        [241] = spell('Retrace', 150, 1, 4, 55, 241) };
    local function index_of(bag, id)
        for i, e in ipairs(MOCK.items[bag] or {}) do if (e[1] == id) then return bag * 256 + ((bag == 0) and i or (i - 1)); end end
        return nil;
    end
    local function enchanted(charges, next_in)   -- an enchanted item's own bytes: its charges, its next use in N seconds
        local raw = (next_in and next_in > 0) and (os.time() + next_in - BASE - 18000) or 0;
        local function le(v) return string.char(v % 256, math.floor(v / 256) % 256, math.floor(v / 65536) % 256, math.floor(v / 16777216) % 256); end
        return string.char(1, charges, 0, 0x40) .. le(raw) .. le(0);
    end

    local function base(o)
        MOCK.clock = MOCK.clock + 10;   -- (past every cache)
        Tr.reset();
        Tr.logs = {};
        Tr.flog = function (s) Tr.logs[#Tr.logs + 1] = s; end
        for id in pairs(SPELLS) do MOCK.SPELLS[id] = nil; end
        MOCK.spell_cd = {};
        MOCK.castpct = nil;
        MOCK.members[0].mp = 1712;
        MOCK.more_items = { [DIM] = { 'Dim. Ring (Holla)', 5, 1, 0x6000 } };
        MOCK.item_more = MOCK.item_more or {};
        MOCK.item_more[DIM] = { CastDelay = 10, RecastDelay = 600 };
        MOCK.extra = {};
        player.GetHomepoint = function () return o.home or 0; end
        MOCK.main_job, MOCK.main_lvl, MOCK.sub_job, MOCK.sub_lvl = o.job, o.lvl, o.sub, o.slvl;
        MOCK.items = { [0] = o.inv or {}, [8] = o.wardrobe or {} };
        MOCK.equipped = {};
        for slot, v in pairs(o.worn or {}) do MOCK.equipped[slot] = index_of(v[1], v[2]); end
        for _, id in ipairs(o.spells or {}) do MOCK.SPELLS[id] = SPELLS[id]; end
        for _, id in ipairs(o.unlearned or {}) do   -- (r17n travel) the job casts it, the scroll not read
            local c = {}; for k, v in pairs(SPELLS[id]) do c[k] = v; end
            c.known = false; MOCK.SPELLS[id] = c;
        end
    end
    local STATES = {
        blm = function () base({ job = 4, lvl = 99, sub = 5, slvl = 49, home = 230, spells = { 261, 262, 263, 241 },
            inv = { { 4116, 12 }, { 4181, 3 }, { 28540, 1, 5 }, { 17040, 1 }, { 21160, 1, 5 } }, wardrobe = { { DIM, 1 } },
            worn = { [0] = { 0, 21160 }, [13] = { 0, 28540 } } }); end,
        -- the same, nothing ready: Warp on its recast, the ring 5 minutes from its next use, the scrolls in the Satchel
        blm_wait = function ()
            base({ job = 4, lvl = 99, sub = 5, slvl = 49, spells = { 261 }, inv = { { 28540, 1, 5 } }, worn = { [13] = { 0, 28540 } } });
            MOCK.spell_cd = { [261] = 42 };
            MOCK.extra = { [28540] = enchanted(1, 300) };
            MOCK.items[5] = { { 4181, 2 } };
        end,
        blm_nomp = function () base({ job = 4, lvl = 30, sub = 5, slvl = 15, spells = { 261, 262 }, inv = {} }); MOCK.members[0].mp = 40; end,
        bst = function () base({ job = 9, lvl = 75, sub = 1, slvl = 37, inv = { { 17040, 1 }, { 4181, 1 }, { 16602, 1, 5 } }, worn = { [0] = { 0, 16602 } } }); end,
        -- (actions, T8) a staff and its grip worn: the cudgel into main drops the grip; both go back, the staff first
        blm_grip = function ()
            base({ job = 4, lvl = 99, sub = 5, slvl = 49, inv = { { 17040, 1 }, { 21160, 1, 5 }, { GRIP, 1, 5 } }, worn = { [0] = { 0, 21160 }, [1] = { 0, GRIP } } });
            MOCK.more_items[GRIP] = { 'Enki Strap', 4, 0, 0x02 };
            MOCK.grip_falls = true;
        end,
        nothing = function () base({ job = 1, lvl = 20, sub = 2, slvl = 10, inv = { { 4116, 12 } } }); end,
        -- (r17n travel) Onzozo's BST 75 / WAR 37, few unlocks: Warp learned as a BLM once, a Warp Ring on its reuse
        bst_few = function ()
            base({ job = 9, lvl = 75, sub = 1, slvl = 37, home = 230, spells = { 261 }, wardrobe = { { 28540, 1 } } });
            MOCK.extra = { [28540] = enchanted(1, 420) };
        end,
        bst_none = function () base({ job = 9, lvl = 75, sub = 1, slvl = 37, home = 230, inv = { { 4116, 12 } } }); end,
        -- (r17n travel) a BLM 30 who has learned Warp only: Warp II needs 40, Escape is hers at 29 but not learned
        blm_learn = function () base({ job = 4, lvl = 30, sub = 5, slvl = 15, spells = { 261 }, unlearned = { 262, 263 } }); end,
    };
    local function restore()
        for id in pairs(SPELLS) do MOCK.SPELLS[id] = nil; end
        MOCK.items, MOCK.equipped, MOCK.more_items, MOCK.extra, MOCK.spell_cd = keep.items, keep.equipped, keep.more_items, keep.extra, keep.cd;
        MOCK.members[0].mp, MOCK.main_job, MOCK.main_lvl, MOCK.sub_job, MOCK.sub_lvl, MOCK.castpct = keep.mp, keep.main_job, keep.main_lvl, keep.sub_job, keep.sub_lvl, keep.castpct;
        if (MOCK.item_more) then MOCK.item_more[DIM] = keep.dim_more; end
        player.GetHomepoint = keep.hp;
        Theme.apply(keep.theme or 'dark');
        Tr.reset(); Tr.flog = nil;
        MOCK.clock = MOCK.clock + 10;
    end

    for sname, scr in pairs(T.SCREENS) do
        local cur = '?';
        local function err(t) ERRORS[#ERRORS + 1] = 'travel ' .. cur .. ' ' .. sname .. ': ' .. t; end
        local closed = 0;
        local ctx = { pop_close = function () closed = closed + 1; end };   -- (actions, T5: the page shuts on a use)
        local last = {};
        local seen = 0;   -- the commands the fake game has answered

        -- the fake game: what a command of ours does
        local cast_at = nil;
        local function game()
            for k = seen + 1, #REG.cmds do
                local c = REG.cmds[k];
                local slot, name = c:match('^/equip (%w+) "(.+)"$');
                local bare = c:match('^/equip (%w+)$');
                if (slot and SLOT[slot]) then
                    local at = nil;
                    for _, bag in ipairs({ 0, 8 }) do
                        for _, e in ipairs(MOCK.items[bag] or {}) do if (at == nil and Gm.item_name(e[1]) == name) then at = index_of(bag, e[1]); end end
                    end
                    if (MOCK.refuse_equip == name) then at = false; end   -- (actions, T8: the game will not put it on)
                    if (at) then MOCK.equipped[SLOT[slot]] = at; elseif (at == nil) then err('the fake game has no "' .. name .. '" to equip'); end
                    -- (actions, T8) a one-handed club into main: the grip in sub falls off
                    if (at and slot == 'main' and name == 'Warp Cudgel' and MOCK.grip_falls) then MOCK.equipped[1] = nil; end
                elseif (bare and SLOT[bare]) then MOCK.equipped[SLOT[bare]] = nil;
                elseif (c:match('^/item ') and not MOCK.no_cast) then cast_at = MOCK.clock; end
            end
            seen = #REG.cmds;
            if (cast_at) then   -- a 2 s use
                local f = (MOCK.clock - cast_at) / 2;
                if (f >= 1) then MOCK.castpct, cast_at = 0, nil; else MOCK.castpct = math.max(0.01, f); end
            end
        end

        local function frame(press, keep_touch)
            game();
            ctx.now = MOCK.clock;
            local claims = {};
            local cmds, ok, e = T.frame(press, keep_touch, function (dl)
                K.frame(scr.W - 12);
                K.spring_set('pg_travel', 1);
                Tr.tick();   -- (the float layer's part: every frame, page open or not)
                local env = { W = scr.W, H = scr.H, top = scr.sy + 8, foot = scr.H - scr.inset - 8, m = 8 + (scr.land and scr.side or 0), now = MOCK.clock,
                    claim = function (owner, x, y, w, h) claims[#claims + 1] = { owner, x, y, w, h }; end };
                ctx.w = select(3, Page.rect(env, { id = 'travel' }));
                local spec = Tr.spec(ctx);
                local pg = Page.begin(dl, env, spec);
                if (pg.ready) then
                    imgui.SetCursorScreenPos({ pg.x, pg.y });
                    Tr.draw(ctx, pg.w, pg.h);
                end
                Page.finish(dl, pg);
                last.pg, last.spec = pg, spec;
            end);
            count.frames = count.frames + 1;
            if (not ok) then err('LUA ERROR ' .. tostring(e)); end
            last.cmds, last.claims = cmds, claims;
            return cmds;
        end
        local function frames(n) local c; for _ = 1, n do c = frame(); end return c; end
        local function wait(secs) local t = MOCK.clock + secs; while (MOCK.clock < t) do MOCK.clock = MOCK.clock + 0.23; frame(); end end
        local function texts() local t = {}; for _, c in ipairs(last.cmds or {}) do if (c[1] == 'text') then t[#t + 1] = tostring(c[5]); end end return '\n' .. table.concat(t, '\n') .. '\n'; end
        local function drawn(s) return texts():find(s, 1, true) ~= nil; end
        local function row(key)
            local b = Tr.last and Tr.last.built;
            for _, sec in ipairs(b and b.secs or {}) do for _, r in ipairs(sec.rows) do if (r.key == key) then return r, sec; end end end
            return nil;
        end
        local function keys(header)
            local b, t = Tr.last and Tr.last.built, {};
            for _, sec in ipairs(b and b.secs or {}) do if (sec.header == header) then for _, r in ipairs(sec.rows) do t[#t + 1] = tostring(r.key or '-'); end end end
            return table.concat(t, ' ');
        end
        local function sent(n0) local t = {}; for k = n0 + 1, #REG.cmds do t[#t + 1] = REG.cmds[k]; end return table.concat(t, ' | '); end
        -- a tap at a row's middle: the press sends nothing, the lift what the row does
        local function tap(key)
            frames(2);
            local r = row(key);
            if (r == nil or r._y == nil) then err('no row ' .. key .. ' to tap'); return ''; end
            local L = Tr.last;
            local cx, cy = L.x + L.w * 0.5, r._y + (r.h or 36) * 0.5;
            -- (actions) a row below the list's bottom (a short shape, the Cast on row above the list): scrolled into sight
            -- first, as a finger would
            if (cy > L.y + L.h - 4) then
                local s_ = K.scroll('pg_travel');
                s_.y = s_.y + (cy - (L.y + L.h * 0.5)); s_.v = 0;
                frames(2);
                r = row(key);
                if (r == nil or r._y == nil) then err('no row ' .. key .. ' to tap'); return ''; end
                L = Tr.last;
                cx, cy = L.x + L.w * 0.5, r._y + (r.h or 36) * 0.5;
            end
            if (cy < L.y or cy > L.y + L.h) then err('the row ' .. key .. ' is not in sight (y ' .. math.floor(cy) .. ')'); return ''; end
            local n0 = #REG.cmds;
            frame({ cx, cy });
            if (#REG.cmds > n0) then err('a press on ' .. key .. ' sent ' .. sent(n0)); end
            frame(nil, true);
            count.taps = count.taps + 1;
            return sent(n0), n0;
        end
        local function expect(what, got, want) if (got ~= want) then err(('%s: "%s", not "%s"'):format(what, tostring(got), tostring(want))); end end
        local function begin(name, theme)
            cur = name;
            STATES[name:gsub('_ffxi$', ''):gsub('_light$', '')]();
            Theme.apply(theme or 'dark');
            count.themes[theme or 'dark'] = true;
            seen = #REG.cmds;
            cast_at = nil;
            K.scroll_reset('pg_travel');
            frames(3);
            count.states = count.states + 1;
        end
        local function shot(name)
            local cmds = frames(1);
            local pg = last.pg;
            -- the page inside the screen's safe band, its words inside the page
            if (pg.x0 < 0 or pg.x0 + pg.w0 > scr.W or pg.y0 < scr.sy or pg.y0 + pg.h0 > scr.H - scr.inset) then err(('the page %d,%d %dx%d leaves the safe band'):format(pg.x0, pg.y0, pg.w0, pg.h0)); end
            for _, c in ipairs(cmds) do
                if (c[1] == 'text' and (c[2][1] < pg.x0 - 0.5 or c[2][1] > pg.x0 + pg.w0)) then err('"' .. tostring(c[5]) .. '" drawn outside the page'); end
            end
            if (#last.claims ~= 1 or last.claims[1][1] ~= 'sheet') then err('the frame did not claim its sheet'); end
            pcall(T.save, 'travel/' .. name .. '_' .. sname, scr, cmds, { travel = true, page = { pg.x0, pg.y0, pg.w0, pg.h0 } });
        end

        ------------------------------------------------------------------ the BLM: the page, in the three themes
        for _, th in ipairs({ { '', nil }, { '_ffxi', 'ffxi' }, { '_light', 'light' } }) do
            begin('blm' .. th[1], th[2]);
            expect('the title', last.spec.title, 'Travel');
            expect('Back', last.spec.back, 'Menu');
            expect('the state', last.spec.state, nil);
            -- the ways home first: the spell, the ring (worn), the scroll, the cudgel; then the rest in the table's order
            expect('Ready now', keys('Ready now'), 'now:spell:Warp now:gear:Warp Ring now:item:Instant Warp now:gear:Warp Cudgel now:spell:Warp II now:spell:Escape now:spell:Retrace now:gear:Dim. Ring (Holla)');
            expect('Spells', keys('Spells'), 'spell:Warp spell:Warp II spell:Escape spell:Retrace');
            expect('Gear', keys('Gear'), 'gear:Warp Ring gear:Warp Cudgel gear:Dim. Ring (Holla)');
            expect('Items', keys('Items'), 'item:Instant Warp');
            for _, w in ipairs({ 'READY NOW', 'Warp', 'Your home point  ·  100 MP', 'Ready', 'Warp Ring', 'Instant Warp' }) do
                if (not drawn('\n' .. w .. '\n')) then err('"' .. w .. '" is not drawn'); end
            end
            local r = row('gear:Warp Ring');
            if (r and not tostring(r.sub):find('Worn', 1, true)) then err('the worn ring does not say Worn: ' .. tostring(r.sub)); end
            r = row('gear:Dim. Ring (Holla)');
            if (r and not tostring(r.sub):find('Wardrobe  ·  10 s to ready', 1, true)) then err('the Dimensional Ring: ' .. tostring(r.sub)); end
            r = row('gear:Warp Cudgel');
            if (r and not tostring(r.sub):find('about 30 s to ready', 1, true)) then err('the cudgel (no delay in its data): ' .. tostring(r.sub)); end
            r = row('item:Instant Warp');
            if (r and not tostring(r.sub):find('x3', 1, true)) then err('the scrolls are not counted: ' .. tostring(r.sub)); end
            local places = keys('Places');
            if (not places:find('near:301', 1, true)) then err('the Home Point near by is not listed: ' .. places); end
            local b = Tr.last.built;
            local hp = b.secs[#b.secs].rows[1];
            if (hp.title ~= 'Home point' or hp.sub ~= 'Southern San d\'Oria') then err('the home point row: ' .. tostring(hp.title) .. ' / ' .. tostring(hp.sub)); end
            -- the page hugs its content: the frame is given the body's wanted height, and is no taller than it needs
            local want = Tr.want_h(ctx, ctx.w);
            if (last.spec.want_h ~= want or want < 200) then err('want_h ' .. tostring(want) .. ', the spec\'s ' .. tostring(last.spec.want_h)); end
            if (last.pg.h0 > want + 44 + 8 + 0.5) then err(('the page is %d tall for %d of content'):format(last.pg.h0, want)); end
            shot('blm' .. th[1]);
        end
        Theme.apply('dark');

        ------------------------------------------------------------------ the BLM: a tap each
        begin('blm');
        local Ac = require('xi_ui_actions');
        Ac.CastOn.sel.travel = nil;
        closed = 0;
        expect('a tap on Warp', tap('now:spell:Warp'), '/ma "Warp" <me>');
        expect('the page shut after Warp', closed, 1);
        -- (actions, T5) Warp II: the shared Cast on row (party members here, no trusts, never <stpc>)
        if (Tr.on_rect == nil) then err('no Cast on row for Warp II'); end
        local CO = Ac.CastOn;
        local labels = {}; for _, it in ipairs((CO.rect and CO.rect.items) or {}) do labels[#labels + 1] = it.label; end
        expect('Warp II offers', table.concat(labels, ','), 'Lyralinde,Torvin,Kaito,Brakk');
        expect('a tap on Warp II', tap('now:spell:Warp II'), '/ma "Warp II" <p1>');
        CO.sel.travel = 'Torvin';
        expect('Warp II on Torvin', tap('now:spell:Warp II'), '/ma "Warp II" <p2>');
        CO.sel.travel = nil;
        expect('the page shut after Warp II', closed, 3);
        shot('blm_caston');
        expect('a tap on Instant Warp', tap('now:item:Instant Warp'), '/item "Instant Warp" <me>');
        expect('the page shut after the scroll', closed, 4);
        wait(3);   -- (the scroll's use over)
        -- the ring, worn: used at once, nothing equipped, nothing put back
        local n0 = #REG.cmds;
        tap('now:gear:Warp Ring');
        wait(6);
        expect('the worn ring', sent(n0), '/item "Warp Ring" <me>');
        if (Tr.job ~= nil) then err('the worn ring\'s job did not end: ' .. tostring(Tr.job.state)); end
        count.jobs = count.jobs + 1;
        -- after a use made here, its reuse time (the data's 10 minutes) is reckoned on the row
        frames(2);
        local r = row('gear:Warp Ring');
        if (r and not tostring(r.value):match('^~9:%d%d$')) then err('the ring after its use: ' .. tostring(r.value)); end
        if (keys('Ready now'):find('Warp Ring', 1, true)) then err('the ring is still under Ready now after its use'); end
        -- the Dimensional Ring from the Wardrobe: onto the free ring slot, its 10 s counted down, used, the slot emptied again
        n0 = #REG.cmds;
        expect('a tap on the Dimensional Ring', tap('now:gear:Dim. Ring (Holla)'), '/equip ring2 "Dim. Ring (Holla)"');
        frames(3);
        if (not (Tr.job and Tr.job.state == 'wait')) then err('the ring is equipped and the job is not waiting: ' .. tostring(Tr.job and Tr.job.state)); end
        if (not texts():find('Ready in 0:%d%d  ·  tap to cancel')) then err('no countdown on the row'); end
        local top = keys('Ready now');
        if (top:sub(1, 26) ~= 'now:gear:Dim. Ring (Holla)') then err('the running job is not the first row of Ready now: ' .. top); end
        do   -- another piece while one runs: Busy, and its tap does nothing
            local c = row('gear:Warp Cudgel');
            local n1 = #REG.cmds;
            if (c == nil or c.value ~= 'Busy') then err('the cudgel while the ring\'s job runs: ' .. tostring(c and c.value)); else Tr.tap(c); end
            if (#REG.cmds ~= n1 or Tr.job == nil or Tr.job.name ~= 'Dim. Ring (Holla)') then err('a tap on another piece disturbed the running job'); end
        end
        shot('blm_job');
        wait(8);
        if (sent(n0):find('/item', 1, true)) then err('the ring was used before its 10 s: ' .. sent(n0)); end
        wait(14);
        expect('the Dimensional Ring, start to end', sent(n0), '/equip ring2 "Dim. Ring (Holla)" | /item "Dim. Ring (Holla)" <me> | /equip ring2');
        if (Tr.job ~= nil) then err('the job did not end: ' .. tostring(Tr.job.state)); end
        if (MOCK.equipped[14] ~= nil) then err('ring2 is not empty again'); end
        count.jobs = count.jobs + 1;
        -- one log line a step
        local want_log = 'equip wait use cast restore /equip done';
        local got = {};
        for _, l in ipairs(Tr.logs) do local s = l:match('^travel: Dim%. Ring %(Holla%): (%S+)'); if (s and s ~= 'CastDelay') then got[#got + 1] = s; end end   -- (but the once-a-session line of what its data gives)
        expect('the log, a line a step', table.concat(got, ' '), want_log);

        ------------------------------------------------------------------ the BLM with nothing ready
        begin('blm_wait');
        expect('Ready now (nothing)', keys('Ready now'), 'none');
        if (not drawn('\nNothing is ready this moment\n')) then err('no word that nothing is ready'); end
        r = row('spell:Warp');
        if (r and r.value ~= '0:42') then err('Warp\'s recast: ' .. tostring(r.value)); end
        r = row('gear:Warp Ring');
        if (r and not tostring(r.value):match('^[45]:%d%d$')) then err('the ring\'s reuse from its own bytes: ' .. tostring(r.value)); end
        r = row('item:Instant Warp');
        if (r and r.value ~= 'In the Satchel') then err('the scrolls in the Satchel: ' .. tostring(r.value)); end
        expect('a tap on Warp on its recast', tap('spell:Warp'), '');
        expect('a tap on the ring on its reuse', tap('gear:Warp Ring'), '');
        expect('a tap on a scroll in the Satchel', tap('item:Instant Warp'), '');
        if (Tr.job ~= nil) then err('a job began on a ring that is not ready'); end
        shot('blm_wait');

        begin('blm_nomp');
        r = row('spell:Warp');
        if (r and r.value ~= 'MP 40/100') then err('Warp with 40 MP: ' .. tostring(r.value)); end
        r = row('spell:Warp II');
        if (r and r.value ~= 'Needs level 40') then err('Warp II at 30: ' .. tostring(r.value)); end
        closed = 0;
        expect('a tap on Warp without the MP', tap('spell:Warp'), '');
        expect('the page stayed after a refused tap', closed, 0);
        shot('blm_nomp');

        ------------------------------------------------------------------ the BST 75: a cudgel in the bag, a scroll
        begin('bst');
        expect('Ready now', keys('Ready now'), 'now:item:Instant Warp now:gear:Warp Cudgel');
        expect('Spells', keys('Spells'), '');
        shot('bst');
        -- the cudgel: equip, 30 s, use, the sword back
        n0 = #REG.cmds;
        expect('a tap on the cudgel', tap('now:gear:Warp Cudgel'), '/equip main "Warp Cudgel"');
        wait(20);
        expect('the cudgel after 20 s', sent(n0), '/equip main "Warp Cudgel"');
        shot('bst_job');
        wait(22);
        expect('the cudgel, start to end', sent(n0), '/equip main "Warp Cudgel" | /item "Warp Cudgel" <me> | /equip main "Perdu Sword"');
        if (Tr.job ~= nil) then err('the job did not end: ' .. tostring(Tr.job.state)); end
        count.jobs = count.jobs + 1;
        -- cancelled in the wait: never used, the sword back at once
        MOCK.clock = MOCK.clock + 5; frames(2);
        n0 = #REG.cmds;
        tap('now:gear:Warp Cudgel');
        wait(5);
        tap('now:gear:Warp Cudgel');
        wait(40);
        expect('the cudgel cancelled', sent(n0), '/equip main "Warp Cudgel" | /equip main "Perdu Sword"');
        if (Tr.job ~= nil) then err('the cancelled job did not end'); end
        count.jobs = count.jobs + 1;
        -- the game never shows the use (no cast bar): asked three times, then the sword back
        MOCK.clock = MOCK.clock + 5; frames(2);
        MOCK.no_cast = true;
        n0 = #REG.cmds;
        tap('now:gear:Warp Cudgel');
        wait(60);
        MOCK.no_cast = nil;
        expect('the cudgel with no sign of its use', sent(n0), '/equip main "Warp Cudgel" | /item "Warp Cudgel" <me> | /item "Warp Cudgel" <me> | /item "Warp Cudgel" <me> | /equip main "Perdu Sword"');
        if (Tr.job ~= nil) then err('the job with no sign of its use did not end'); end
        count.jobs = count.jobs + 1;
        -- (review) a swap that failed says so: a banner with the piece and the reason
        do
            local Toast = require('xi_ui_toast');
            local t = Toast.queue[#Toast.queue];
            if (not (t and t.who == 'Warp Cudgel' and tostring(t.text):find('No sign of the use', 1, true))) then err('the failed swap raised no banner: ' .. tostring(t and t.text)); end
            Toast.queue = {};
        end
        -- (review) a double tap is one tap: the second does not cancel what the first began
        MOCK.clock = MOCK.clock + 5; frames(2);
        n0 = #REG.cmds;
        tap('now:gear:Warp Cudgel');
        do local c = row('now:gear:Warp Cudgel') or row('gear:Warp Cudgel'); if (c) then Tr.tap(c); end end
        if (Tr.job == nil or Tr.job.cancelled) then err('the second tap of a double tap cancelled the swap'); end
        -- (review) the piece comes off during the wait (a gear set, a weapon swap): never used, said so, the sword back
        wait(5);
        REG.cmds[#REG.cmds + 1] = '/equip main "Perdu Sword"';   -- (the player's own swap, as the fake game hears it)
        wait(40);
        if (sent(n0):find('/item', 1, true)) then err('a piece no longer worn was used: ' .. sent(n0)); end
        if (Tr.job ~= nil) then err('the job of a piece that came off did not end'); end
        if (not (Tr.failed and tostring(Tr.failed.why):find('came off', 1, true))) then err('a piece that came off: ' .. tostring(Tr.failed and Tr.failed.why)); end
        require('xi_ui_toast').queue = {};
        count.jobs = count.jobs + 1;
        -- (review) the zone changes during the wait: never used in the new zone
        MOCK.clock = MOCK.clock + 5; frames(2);
        n0 = #REG.cmds;
        tap('now:gear:Warp Cudgel');
        wait(5);
        local z0 = MOCK.members[0].zone;
        MOCK.members[0].zone = z0 + 1;
        wait(40);
        MOCK.members[0].zone = z0;
        if (sent(n0):find('/item', 1, true)) then err('the piece was used after the zone changed: ' .. sent(n0)); end
        if (Tr.job ~= nil) then err('the job did not end with the zone change'); end
        require('xi_ui_toast').queue = {};
        count.jobs = count.jobs + 1;
        -- (review) defeated, or in an event: nothing reads "Ready", and a tap sends nothing
        for st, word in pairs({ [3] = 'Defeated', [4] = 'In an event' }) do
            MOCK.my_status = st;
            MOCK.clock = MOCK.clock + 5; frames(3);
            expect('Ready now, ' .. word, keys('Ready now'), 'none');
            local rr = row('item:Instant Warp');
            if (not (rr and rr.value == word)) then err(('the scroll while %s: %s'):format(word, tostring(rr and rr.value))); end
            rr = row('gear:Warp Cudgel');
            if (not (rr and rr.value == word)) then err(('the cudgel while %s: %s'):format(word, tostring(rr and rr.value))); end
            expect('a tap on the scroll, ' .. word, tap('item:Instant Warp'), '');
            expect('a tap on the cudgel, ' .. word, tap('gear:Warp Cudgel'), '');
            if (Tr.job ~= nil) then err('a swap began while ' .. word); Tr.job = nil; end
        end
        MOCK.my_status = 0;
        MOCK.clock = MOCK.clock + 5; frames(3);

        ------------------------------------------------------------------ (actions, T5) Warp II alone: nobody here
        begin('blm');
        MOCK.solo = true; MOCK.clock = MOCK.clock + 10; frames(3);
        local r2 = row('spell:Warp II');
        if (not (r2 and r2.value == 'Needs a party member here')) then err('Warp II alone: ' .. tostring(r2 and r2.value)); end
        if (Tr.last and Tr.last.built.cast_on) then err('a Cast on row with nobody to offer'); end
        closed = 0;
        expect('a tap on Warp II alone', tap('spell:Warp II'), '');
        expect('the page stayed (Warp II alone)', closed, 0);
        MOCK.solo = false; MOCK.clock = MOCK.clock + 10; frames(2);

        ------------------------------------------------------------------ (actions, T8) every slot the swap changed, put back
        begin('blm_grip');
        local n1 = #REG.cmds;
        expect('a tap on the cudgel (a grip worn)', tap('now:gear:Warp Cudgel'), '/equip main "Warp Cudgel"');
        wait(3);
        if (MOCK.equipped[1] ~= nil) then err('the fake game kept the grip'); end
        if (not (Tr.job and Tr.job.displaced and Tr.job.displaced[1])) then err('the grip that fell off is not remembered'); end
        shot('grip_job');
        wait(40);
        expect('the cudgel with a grip, start to end', sent(n1), '/equip main "Warp Cudgel" | /item "Warp Cudgel" <me> | /equip main "Marin Staff +1" | /equip sub "Enki Strap"');
        local w0, w1 = Gm.worn(0), Gm.worn(1);
        if (not (w0 and w0.name == 'Marin Staff +1' and w1 and w1.name == 'Enki Strap')) then err('the staff and grip are not both back'); end
        if (Tr.job ~= nil) then err('the grip job did not end'); end
        count.jobs = count.jobs + 1;
        -- the grip will not go back: asked three times, then said (the banner), the staff back
        begin('blm_grip');
        MOCK.refuse_equip = 'Enki Strap';
        n1 = #REG.cmds;
        tap('now:gear:Warp Cudgel');
        wait(70);
        MOCK.refuse_equip = nil;
        if (Tr.job ~= nil) then err('the job with a grip that will not go back did not end'); end
        if (not (Tr.failed and tostring(Tr.failed.why):find('Enki Strap', 1, true))) then err('a grip that would not go back is not said: ' .. tostring(Tr.failed and Tr.failed.why)); end
        local w2 = Gm.worn(0);
        if (not (w2 and w2.name == 'Marin Staff +1')) then err('the staff is not back'); end
        local _, nsub = sent(n1):gsub('/equip sub "Enki Strap"', '');
        if (nsub ~= 3) then err(('the grip asked for %d times (3 wanted)'):format(nsub)); end
        require('xi_ui_toast').queue = {};
        -- cancelled in the wait: both back at once
        begin('blm_grip');
        n1 = #REG.cmds;
        tap('now:gear:Warp Cudgel');
        wait(5);
        tap('now:gear:Warp Cudgel');
        wait(10);
        expect('the cudgel with a grip, cancelled', sent(n1), '/equip main "Warp Cudgel" | /equip main "Marin Staff +1" | /equip sub "Enki Strap"');
        MOCK.grip_falls = nil;
        count.jobs = count.jobs + 2;

        ------------------------------------------------------------------ nothing to travel by
        -- (r17n travel) never an empty page: what would appear here, wrapped, and Places (the home point, the crystals)
        local Toast = require('xi_ui_toast');
        local function toast_says(s_) local t = Toast.queue[#Toast.queue]; return t and tostring(t.text):find(s_, 1, true) ~= nil; end
        begin('nothing');
        expect('the state', last.spec.state, nil);
        if (not drawn('\nNothing to warp with yet\n')) then err('the empty word is not drawn'); end
        if (not texts():gsub('\n', ' '):find(Tr.EMPTY, 1, true)) then err('what would appear here is not said whole'); end
        if (not keys('Places'):find('places:hp', 1, true)) then err('no Places under the empty word: ' .. keys('Places')); end
        shot('nothing');
        if (#REG.cmds ~= seen) then err('the empty page sent ' .. sent(seen)); end
        Toast.queue = {};
        expect('a tap on the empty word', tap('none'), '');
        if (not toast_says('appear here')) then err('a tap on the empty word says nothing'); end

        ------------------------------------------------------------------ (r17n travel) Onzozo's BST 75, few unlocks
        begin('bst_few');
        expect('Ready now (the ring on its reuse)', keys('Ready now'), 'none');
        expect('Spells', keys('Spells'), 'spell:Warp');
        expect('Gear', keys('Gear'), 'gear:Warp Ring');
        r = row('spell:Warp');
        if (not (r and r.value == 'Not your job' and tostring(r.sub):find('BLM 17', 1, true))) then err('Warp learned on BLM, now a BST: ' .. tostring(r and r.value) .. ' / ' .. tostring(r and r.sub)); end
        r = row('gear:Warp Ring');
        if (not (r and tostring(r.value):match('^[67]:%d%d$'))) then err('the ring on its reuse: ' .. tostring(r and r.value)); end
        if (not (r and tostring(r.sub):find('Wardrobe', 1, true))) then err('the ring in the Wardrobe: ' .. tostring(r and r.sub)); end
        local hp = Tr.last.built.secs[#Tr.last.built.secs].rows[1];
        if (not (hp.title == 'Home point' and hp.sub == 'Southern San d\'Oria')) then err('the home point row: ' .. tostring(hp.title) .. ' / ' .. tostring(hp.sub)); end
        shot('bst_few');
        Toast.queue = {};
        expect('a tap on Warp (not her job)', tap('spell:Warp'), '');
        if (not toast_says('Not your job')) then err('a tap on a spell of another job says nothing'); end
        expect('a tap on the ring on its reuse', tap('gear:Warp Ring'), '');
        if (Tr.job ~= nil) then err('a swap began on a ring on its reuse'); end
        expect('a tap on Ready now (nothing ready)', tap('none'), '');
        -- Places: a Home Point near (Home Point #2, 3.4 yalms): targeted; no Survival Guide near: what to do
        expect('a tap on Home Point crystals (one near)', tap('places:hp'), 'target:301');
        Toast.queue = {};
        expect('a tap on Survival Guides', tap('places:sg'), '');
        if (not toast_says('Walk up to a Survival Guide')) then err('a tap on Survival Guides (none near) says nothing'); end
        Toast.queue = {};
        tap('home');
        if (not toast_says('takes you here')) then err('a tap on the home point row says nothing'); end
        do local t_ = sent(seen):gsub('target:301', ''):gsub('[ |]', ''); if (t_ ~= '') then err('the BST\'s page sent ' .. sent(seen)); end end
        begin('bst_none');
        expect('Ready now (nothing at all)', keys('Ready now'), 'none');
        if (not drawn('\nNothing to warp with yet\n')) then err('the BST with nothing: no empty word'); end
        shot('bst_none');
        -- a BLM 30: Warp learned, Warp II her job's at 40, Escape at 29 not learned
        begin('blm_learn');
        r = row('spell:Escape');
        if (not (r and r.value == 'Not learned')) then err('Escape not learned: ' .. tostring(r and r.value)); end
        r = row('spell:Warp II');
        if (not (r and r.value == 'Not learned')) then err('Warp II not learned: ' .. tostring(r and r.value)); end
        if (Tr.last.built.cast_on) then err('a Cast on row for a spell not learned'); end
        if (keys('Ready now'):find('Escape', 1, true)) then err('a spell not learned under Ready now'); end
        expect('a tap on Escape (not learned)', tap('spell:Escape'), '');
        shot('blm_learn');
        Toast.queue = {};
    end
    restore();
    return count;
end
