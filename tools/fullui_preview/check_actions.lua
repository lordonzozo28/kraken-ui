-- check_actions.lua (actions lane, 8 Dec): run.lua's "actions check" block. The three items of the actions lane, each a
-- check that fails on the code before it (the red / green line of each part is in docs/fullui-actions-handoff.md):
--   A  the one item picker (xi_ui_itempick): its page in the four shapes and three themes (direct, through the page
--      frame), every rule by finger (greyed rows and their reasons, the "n of 8" count, the stepper, Done / Cancel,
--      a choice that left its slot, the max); then through the float layer over the trade and delivery sheets: the
--      buttons greyed with their reason while the host has no xi.ui.offer_item, the picker in the sheet's place and
--      Done handing each choice over when it has, the request gone with its window; the shop's dead Show original gone
--   B  combat: one target-switch rule (A.pick_target) for the chips, follow chips, Targets page and plate; "Cast on"
--      one component (A.cast_on) on Magic and Abilities; Reward (with its food popover) and Sic on the BST pet bar
--   C  travel: Warp II through the same "Cast on" (never <stpc>), the page shut when something is really used, and
--      a weapon swap that displaced more than its own slot put back whole
-- E = { frame (direct draw: press, keep, fn), frame_float, save, SCREENS, MOCK, REG, K, F, ERRORS }.
-- Recorded frames: <rec>/actions/<state>_<shape>.json (render_actions.py renders them). Returns the summary line.
return function (E)
    local MOCK, REG, K, F = E.MOCK, E.REG, E.K, E.F;
    local Page = require('xi_ui_page');
    local Theme = require('xi_ui_theme');
    local G = require('xi_ui_game');
    local n = { pick_states = 0, pick_taps = 0, sheet = 0, handed = 0, saved = 0 };
    local cur = '?';
    local function err(t) ERRORS[#ERRORS + 1] = 'actions ' .. cur .. ': ' .. t; end
    local function texts(cmds) local t = {}; for _, c in ipairs(cmds or {}) do if (c[1] == 'text') then t[#t + 1] = tostring(c[5]); end end return '\n' .. table.concat(t, '\n') .. '\n'; end
    local function drawn(cmds, s) return texts(cmds):find(s, 1, true) ~= nil; end
    local function save(name, scr, cmds, g) if (E.save) then pcall(E.save, 'actions/' .. name, scr, cmds, g or { actions = true }); n.saved = n.saved + 1; end end
    local THEMES = { { '', 'dark' }, { '_ffxi', 'ffxi' }, { '_light', 'light' } };
    local SHAPES = { 'cover', 'inner', 'cover_land', 'inner_land' };

    ---------------------------------------------------------------------------------------------- A: the item picker
    local Pick = require('xi_ui_itempick');
    local keep = { items = MOCK.items, more = MOCK.more_items, rflags = MOCK.rflags, stacks = MOCK.stacks };
    local LS, BAZ = 513, 4112;
    -- the check's own bags, whatever the states before it left in the fake game (a fixed list, not the mock's current one):
    -- the rows every check taps or reads first, so the short landscape shapes have them in sight (Hi-Potion, Hi-Ethers,
    -- the linkshell worn, an Ex scroll, Fire Crystals, the coat worn, Potions in the bazaar), then the rest
    local INV0 = { { 4116, 12 }, { 4132, 8 }, { LS, 1, 19 }, { 4181, 1 }, { 4096, 45 }, { 23468, 1, 5 }, { BAZ, 6, 25 },
        { 4151, 3 }, { 4144, 1 }, { 6468, 4 }, { 4097, 12 }, { 4102, 7 }, { 23423, 1 }, { 28420, 1 }, { 11362, 1 }, { 2488, 99 },
        { 1455, 51 }, { 4155, 2 }, { 4154, 6 }, { 28540, 1 }, { 4365, 3 }, { 17040, 1 }, { 21160, 1, 5 }, { 26419, 1 }, { 4175, 1 } };
    local keep_max0, keep_rf = MOCK.bag_max[0], MOCK.rflags and MOCK.rflags[4181];
    local function inventory()
        MOCK.more_items = MOCK.more_items or {};
        MOCK.more_items[LS] = MOCK.more_items[LS] or { 'Linkshell', 1, 0 };
        MOCK.rflags = MOCK.rflags or {}; MOCK.rflags[4181] = 0x4000;   -- (the scroll is Ex)
        MOCK.bag_max[0] = 81;
        MOCK.items = { [5] = {}, [6] = {}, [8] = {}, [10] = {} };
        local inv = {};
        for i, e in ipairs(INV0) do inv[i] = { e[1], e[2], e[3] }; end
        MOCK.items[0] = inv;
        MOCK.clock = MOCK.clock + 1; G.bags_invalidate();        -- (past the bags' cache)
    end
    local function restore_inv() MOCK.items = keep.items; MOCK.bag_max[0] = keep_max0; if (MOCK.rflags) then MOCK.rflags[4181] = keep_rf; end MOCK.clock = MOCK.clock + 1; G.bags_invalidate(); end
    local function slot_of(id, bag) for i, e in ipairs(MOCK.items[bag or 0]) do if (e[1] == id) then return (bag or 0) == 0 and i or (i - 1); end end return nil; end

    local got, cancelled = nil, 0;
    local function request(o)
        o = o or {};
        got, cancelled = nil, 0;
        local r = Pick.FLOWS.trade({ E = { trade = { mine = {} }, side_list = function () return {}; end } });
        r.done = function (list) got = list; end;
        r.cancel = function () cancelled = cancelled + 1; end;
        if (o.max) then r.max = o.max; end
        if (o.bags) then r.bags = o.bags; end
        Pick.open(r);
        Pick.filter = o.filter or 1;
    end

    for _, sname in ipairs(SHAPES) do
        local scr = E.SCREENS[sname];
        local last = {};
        local function frame(press, keep_touch)
            local claims = {};
            local cmds, ok, e = E.frame(press, keep_touch, function (dl)
                K.frame(scr.W - 12);
                K.spring_set('pg_pick', 1);
                local env = { W = scr.W, H = scr.H, top = scr.sy + 8, foot = scr.H - scr.inset - 8, m = 8 + (scr.land and scr.side or 0),
                    claim = function (owner, x, y, w, h) claims[#claims + 1] = { owner, x, y, w, h }; end };
                local act, pg = Pick.draw_page(dl, env, {});
                last.act, last.pg = act, pg;
            end);
            if (not ok) then err('LUA ERROR ' .. tostring(e)); end
            last.cmds, last.claims = cmds, claims;
            return cmds;
        end
        local function frames(k) local c; for _ = 1, k do c = frame(); end return c; end
        local function tap(x, y) frame({ x, y }); frame(nil, true); n.pick_taps = n.pick_taps + 1; return last.act; end
        local function row(id)
            for _, r in ipairs(Pick.rows_drawn or {}) do if (r.e.id == id) then return r; end end
            return nil;
        end
        local function tap_row(id)
            local r = row(id);
            if (r == nil) then err('no row for item ' .. id .. ' in sight'); return; end
            return tap(r[1] + r[3] * 0.4, r[2] + r[4] * 0.5);
        end
        local function foot(key)   -- the frame's action buttons: Cancel left, Done right
            local pg = last.pg;
            local fy = pg.y0 + pg.h0 - Page.FOOT + 9 + 21;
            local bw = (pg.w0 - 24 - 8) / 2;
            return (key == 'cancel') and (pg.x0 + 12 + bw * 0.5) or (pg.x0 + 12 + bw + 8 + bw * 0.5), fy;
        end
        local function shot(name)
            local cmds = frame();
            local pg = last.pg;
            if (pg.x0 < 0 or pg.x0 + pg.w0 > scr.W + 0.5 or pg.y0 < scr.sy - 0.5 or pg.y0 + pg.h0 > scr.H - scr.inset + 0.5) then err(('the page %d,%d %dx%d leaves the safe band'):format(pg.x0, pg.y0, pg.w0, pg.h0)); end
            for _, c in ipairs(cmds) do
                if (c[1] == 'text' and (c[2][1] < pg.x0 - 0.5 or c[2][1] > pg.x0 + pg.w0)) then err('"' .. tostring(c[5]) .. '" drawn outside the page'); end
                if (c[1] == 'text' and type(c[5]) == 'string' and (c[5]:find('^fullui: ') or c[5]:find('%.lua:%d+:') or c[5]:match('^Choice %d'))) then err('leaked text: ' .. c[5]); end
            end
            for _, r in ipairs(Pick.rows_drawn or {}) do if (r[4] < 44) then err(('a row %d tall (44 wanted)'):format(r[4])); break; end end
            for _, s in ipairs(Pick.steppers or {}) do if (s[4] < 44 or s[3] / 2 < 44) then err(('the stepper\'s halves are %dx%d (44 wanted)'):format(s[3] / 2, s[4])); end end
            save('pick_' .. name .. '_' .. sname, scr, cmds);
            n.pick_states = n.pick_states + 1;
        end

        for _, th in ipairs(THEMES) do
            cur = 'picker ' .. sname .. th[1];
            Theme.apply(th[2]);
            inventory();
            request();
            frames(2);
            local s = Pick.last and Pick.last.spec;
            if (not (s and s.title == 'Add to trade' and s.actions and #s.actions == 2)) then err('the frame has no title or no Cancel / Done'); end
            if (not drawn(last.cmds, '0 of 8 chosen')) then err('no "0 of 8 chosen"'); end
            -- the rules every caller gets: worn, the linkshell in use, the bazaar; and the trade's own (Ex)
            for _, want in ipairs({ 'Equipped', 'Linkshell in use', 'Ex: cannot be traded' }) do
                if (not drawn(last.cmds, want)) then err('no greyed row says "' .. want .. '"'); end
            end
            -- the bazaar's row: said where it is in sight (the short shapes have it below), and refused by the rule always
            if (row(BAZ) and not drawn(last.cmds, 'In your bazaar')) then err('no greyed row says "In your bazaar"'); end
            local baz; for _, e in ipairs(G.bag_items(0)) do if (e.id == BAZ and e.bazaar) then baz = e; end end
            if (baz == nil or select(2, Pick.reason(baz)) ~= 'In your bazaar') then err('the bazaar\'s Potions are not refused as in your bazaar'); end
            -- a greyed row's tap chooses nothing
            tap_row(LS);
            if (#Pick.chosen ~= 0) then err('a tap on the linkshell in use chose it'); end
            -- two rows chosen: a stack (the stepper) and one piece
            tap_row(4096); tap_row(4116);
            frames(1);
            if (#Pick.chosen ~= 2) then err(('%d chosen after two taps'):format(#Pick.chosen)); end
            if (not drawn(last.cmds, '2 of 8 chosen')) then err('the count does not say "2 of 8 chosen"'); end
            if (not drawn(last.cmds, 'Add 2')) then err('Done does not say how many ("Add 2")'); end
            local function stepper_of(id)
                for _, s_ in ipairs(Pick.steppers or {}) do for _, c in ipairs(Pick.chosen) do if (c.key == s_.key and c.id == id) then return s_, c; end end end
            end
            local st, c = stepper_of(4096);
            if (st == nil) then err('no stepper on a chosen stack');
            else
                tap(st[1] + st[3] * 0.25, st[2] + st[4] * 0.5);   -- minus
                if (c.count ~= c.max - 1) then err(('minus: %d of %d'):format(c.count, c.max)); end
                frames(1);
                st = stepper_of(4096);
                tap(st[1] + st[3] * 0.75, st[2] + st[4] * 0.5); tap(st[1] + st[3] * 0.75, st[2] + st[4] * 0.5);   -- plus twice: capped at the stack
                if (c.count ~= c.max) then err(('plus past the stack: %d of %d'):format(c.count, c.max)); end
                tap(st[1] + st[3] * 0.25, st[2] + st[4] * 0.5);
            end
            shot('trade' .. th[1]);
            -- Done: the answer, in order, as { bag, index, id, count }
            local dx, dy = foot('done');
            tap(dx, dy);
            if (got == nil) then err('Done gave no answer');
            else
                local a, b = got[1], got[2];
                if (#got ~= 2 or a.id ~= 4096 or a.bag ~= 0 or a.index ~= slot_of(4096) or a.count ~= 44 or b.id ~= 4116 or b.count ~= 12) then
                    err(('the answer: %s'):format(table.concat((function () local t = {}; for _, c in ipairs(got) do t[#t + 1] = ('%d:%d:%d x%d'):format(c.bag, c.index, c.id, c.count); end return t; end)(), ' ')));
                end
            end
            if (Pick.active()) then err('the picker stayed open after Done'); end
            restore_inv();
        end
        Theme.apply('dark');
        cur = 'picker ' .. sname;
        inventory();
        -- Cancel: the caller's cancel, no answer
        request(); frames(2); tap_row(4096);
        local cx, cy = foot('cancel'); tap(cx, cy);
        if (got ~= nil or cancelled ~= 1 or Pick.active()) then err('Cancel: answer ' .. tostring(got) .. ', cancelled ' .. cancelled); end
        -- Close (the frame's X) is Cancel too
        request(); frames(2);
        local pg = last.pg; tap(pg.x0 + pg.w0 - 26, pg.y0 + 22);
        if (cancelled ~= 1 or Pick.active()) then err('Close did not cancel'); end
        -- Done with nothing chosen does nothing
        request(); frames(2);
        local dx, dy = foot('done'); tap(dx, dy);
        if (got ~= nil or not Pick.active()) then err('Done with nothing chosen answered or closed'); end
        shot('none');
        -- the max: a third refused, and said
        request({ max = 2 }); frames(2);
        tap_row(4096); tap_row(4116); tap_row(4132);
        frames(1);
        if (#Pick.chosen ~= 2) then err(('max 2: %d chosen'):format(#Pick.chosen)); end
        if (not drawn(last.cmds, '2 at most')) then err('a refused third does not say why'); end
        shot('max');
        -- a choice whose item left its slot is dropped (never sent)
        request(); frames(2); tap_row(4116);
        table.remove(MOCK.items[0], slot_of(4116)); MOCK.clock = MOCK.clock + 1; G.bags_invalidate();
        frames(1);
        dx, dy = foot('done'); tap(dx, dy);
        if (got ~= nil or #Pick.chosen ~= 0) then err('a choice that left its slot was kept or sent'); end
        Pick.close('test');
        inventory();
        -- a filter with nothing in it: the empty state, its words
        request({ filter = 4 }); MOCK.items[0] = { { 4116, 3 } }; MOCK.clock = MOCK.clock + 1; G.bags_invalidate();
        frames(2);
        if (not drawn(last.cmds, 'No crystals items in Inventory') and not drawn(last.cmds, 'Nothing here')) then err('an empty filter says nothing'); end
        shot('empty_filter');
        Pick.close('test');
        -- the inventory not read yet: loading (never a half list)
        local mx = MOCK.bag_max; MOCK.bag_max = {}; MOCK.clock = MOCK.clock + 1; G.bags_invalidate();
        request(); frames(2);
        if (not (Pick.last and Pick.last.spec.state == 'loading')) then err('no bags read: not the loading state'); end
        shot('loading');
        MOCK.bag_max = mx; MOCK.clock = MOCK.clock + 1; G.bags_invalidate();
        Pick.close('test');
        -- the request never outlives its owner: not drawn for 0.7 s, it is gone, no answer
        inventory();
        request(); frames(1); tap_row(4096);
        MOCK.clock = MOCK.clock + 0.7;
        if (Pick.active('trade')) then err('the request outlived its window'); end
        if (got ~= nil or cancelled ~= 0) then err('a request gone with its window answered'); end
        restore_inv();
    end

    -- through the float layer: the trade and delivery sheets, their buttons, the picker in the sheet's place
    local here = debug.getinfo(1, 'S').source:match('^@(.*)/') or '.';
    local function scenario(file, name)
        local ok, v = pcall(dofile, here .. '/' .. file);
        if (not ok) then err(file .. ': ' .. tostring(v)); return nil; end
        for _, sc in ipairs(v(MOCK, F, REG, K, E.STAGE)) do if (sc.name == name) then return sc; end end
        err('no scenario ' .. name); return nil;
    end
    local trade_sc, post_sc, shop_sc = scenario('scenarios17.lua', 'econ/trade_items'), scenario('scenarios18.lua', 'econ/post_send'), scenario('scenarios16.lua', 'econ/shop_buy');
    local ui = xi.ui;
    local Flm = package.loaded['xi_ui_float'] or require('xi_ui_float');
    local offered = {};
    for _, sname in ipairs(SHAPES) do
        local scr = E.SCREENS[sname];
        local function ff(sc, press, keep_touch)
            local o = setmetatable({ press = press, keep_touch = keep_touch }, { __index = sc });
            return E.frame_float(scr, o);
        end
        local function tapf(sc, x, y) ff(sc, { x, y }); ff(sc, nil, true); return ff(sc); end
        for _, th in ipairs(THEMES) do
            if (trade_sc) then
                cur = 'trade sheet ' .. sname .. th[1];
                ui.offer_item, ui.offer_state, ui.line_mode = nil, nil, nil;
                trade_sc.setup(scr); Flm.cfg.theme = th[2]; inventory();   -- (the check's own bags)
                K.frame(scr.W - 12);
                local cmds, g;
                for _ = 1, 3 do cmds, g = ff(trade_sc); end
                local b = Pick.buttons and Pick.buttons.trade;
                if (b == nil) then err('no Change items button');
                elseif (b.live) then err('Change items live without the host call');
                else
                    if (not drawn(cmds, Pick.REASON.trade)) then err('the greyed Change items gives no reason'); end
                    local n0 = #REG.cmds;
                    tapf(trade_sc, b[1] + b[3] * 0.5, b[2] + b[4] * 0.5);
                    if (Pick.active() or #REG.cmds ~= n0) then err('a tap on the greyed Change items did something'); end
                end
                if (th[1] == '') then save('trade_greyed_' .. sname, scr, cmds, g); end
                -- the host has the call: live, the picker over the sheet, Done hands each over in order
                -- (typing lane) with offer_state too: the queue starts the first at once, one at a time
                ui.offer_item = function (which, bag, index, count, slot) offered[#offered + 1] = { which, bag, index, count, slot }; return true; end;
                ui.offer_state = function () return 'list', ''; end;
                cmds = ff(trade_sc);
                b = Pick.buttons.trade;
                if (not b.live) then err('Change items still greyed with the host call');
                else
                    tapf(trade_sc, b[1] + b[3] * 0.5, b[2] + b[4] * 0.5);
                    if (not Pick.active('trade')) then err('Change items did not open the picker');
                    else
                        for _ = 1, 2 do cmds, g = ff(trade_sc); end
                        local L = Pick.last;
                        if (L == nil or L.spec.title ~= 'Add to trade') then err('the picker is not drawn over the trade');
                        else
                            local tr = require('xi_ui_trade').last;
                            if (L.rect[2] < scr.sy) then err('the picker leaves the safe top'); end
                            if (not drawn(cmds, '0 of 7 chosen')) then err('the trade\'s free slots are not the max (7 of 8 left: wanted "0 of 7 chosen")'); end
                            local r;
                            for _, rr in ipairs(Pick.rows_drawn or {}) do if (rr.ok and rr.e.count > 1 and r == nil) then r = rr; end end
                            if (r == nil) then err('no row to choose');
                            else
                                tapf(trade_sc, r[1] + r[3] * 0.4, r[2] + r[4] * 0.5);
                                cmds, g = ff(trade_sc);
                                save('trade_picker_' .. sname .. th[1], scr, cmds, g);
                                local pg = L.rect;
                                local bw = (pg[3] - 24 - 8) / 2;
                                local k0 = #offered;
                                tapf(trade_sc, pg[1] + 12 + bw + 8 + bw * 0.5, pg[2] + pg[4] - Page.FOOT + 30);
                                if (#offered ~= k0 + 1) then err(('Done handed over %d (wanted 1)'):format(#offered - k0));
                                else
                                    local o = offered[#offered];
                                    if (o[1] ~= 'trade' or o[2] ~= 0 or o[3] ~= r.e.slot or o[4] ~= r.e.count) then err(('handed over %s %s %s x%s'):format(tostring(o[1]), tostring(o[2]), tostring(o[3]), tostring(o[4]))); else n.handed = n.handed + 1; end
                                    if (type(o[5]) ~= 'number' or o[5] < 1 or o[5] > 8) then err('no empty trade slot handed with it: ' .. tostring(o[5])); end
                                    if (not Pick.run) then err('the hand-over queue is not running after Done'); end
                                end
                                if (Pick.active()) then err('the picker stayed after Done'); end
                                cmds = ff(trade_sc);
                                if (require('xi_ui_trade').last == tr) then err('the trade sheet did not come back'); end
                            end
                        end
                    end
                end
                -- the window goes while the picker is up: gone with it, nothing handed over
                b = Pick.buttons.trade;
                tapf(trade_sc, b[1] + b[3] * 0.5, b[2] + b[4] * 0.5);
                local k1 = #offered;
                REG.front = nil;
                for _ = 1, 40 do ff(trade_sc); end
                if (Pick.active()) then err('the picker outlived the trade window'); end
                if (#offered ~= k1) then err('a picker gone with its window handed something over'); end
                trade_sc.teardown(); Flm.cfg.theme = nil; Theme.apply('dark'); restore_inv();
                ui.offer_item, ui.offer_state = nil, nil; Pick.run = nil;
                n.sheet = n.sheet + 1;
            end
            if (post_sc) then
                cur = 'post sheet ' .. sname .. th[1];
                post_sc.setup(scr); Flm.cfg.theme = th[2];
                K.frame(scr.W - 12);
                local cmds, g;
                for _ = 1, 3 do cmds, g = ff(post_sc); end
                local b = Pick.buttons and Pick.buttons.post;
                if (b == nil) then err('no Send an item button');
                elseif (b.live) then err('Send an item live without the host calls'); end
                if (drawn(cmds, 'Show original')) then err('a dead Show original on the delivery sheet'); end
                -- the item call alone is not enough: the name of whom it goes to needs the line mode (C2)
                ui.offer_item = function () return true; end;
                ui.offer_state = function () return 'list', ''; end;
                cmds = ff(post_sc);
                if (Pick.buttons.post.live) then err('Send an item live without the line mode for the name'); end
                if (th[1] == '') then save('post_greyed_' .. sname, scr, cmds, g); end
                -- (typing lane) with the line mode: live, the picker over the sheet
                ui.line_mode = function () return true; end;
                cmds = ff(post_sc);
                b = Pick.buttons.post;
                if (not b.live) then err('Send an item still greyed with the item call and the line mode');
                else
                    tapf(post_sc, b[1] + b[3] * 0.5, b[2] + b[4] * 0.5);
                    if (not Pick.active('post')) then err('Send an item did not open the picker'); end
                    for _ = 1, 2 do cmds, g = ff(post_sc); end
                    if (th[1] == '') then save('post_picker_' .. sname, scr, cmds, g); end
                    Pick.close('cancel');
                end
                ui.offer_item, ui.offer_state, ui.line_mode = nil, nil, nil;
                post_sc.teardown(); Flm.cfg.theme = nil; Theme.apply('dark');
                n.sheet = n.sheet + 1;
            end
        end
        if (shop_sc) then
            cur = 'shop sheet ' .. sname;
            shop_sc.setup(scr);
            K.frame(scr.W - 12);
            local cmds;
            for _ = 1, 3 do cmds = ff(shop_sc); end
            if (drawn(cmds, 'Show original')) then err('the shop\'s dead Show original is still drawn'); end
            if (not drawn(cmds, 'Done')) then err('the shop has no Done'); end
            shop_sc.teardown();
        end
    end
    ui.offer_item, ui.offer_state, ui.line_mode = nil, nil, nil; Pick.run = nil;
    MOCK.items, MOCK.more_items = keep.items, keep.more;
    Theme.apply('dark');

    ---------------------------------------------------------------------- (typing lane) the hand-over queue
    -- Pick.hand_over / Pick.tick against a fake host that answers offer_item / offer_state as fu_offer.h does: one item
    -- at a time, each into the next empty slot, checked against the trade's own record; another item taken, a refusal,
    -- a failure each stop it with a banner; the dry run presses nothing; delivery waits for the name and the send box.
    do
        cur = 'hand-over queue';
        local Econ = require('xi_ui_econ');
        local Fq = package.loaded['xi_ui_float'] or require('xi_ui_float');
        local calls, st = {}, { s = 'idle', note = '' };
        ui.offer_item = function (which, bag, index, count, slot, dry)
            if (dry) then return true, 'row ' .. index; end
            if (st.s ~= 'idle' and st.s ~= 'done' and st.s ~= 'fail') then return false, 'another item is being put in: one at a time'; end
            if (index == 99) then return false, 'nothing in that bag slot'; end
            calls[#calls + 1] = { which, index, count, slot }; st.s = 'walk'; st.note = '';
            return true;
        end;
        ui.offer_state = function () return st.s, st.note; end;
        ui.line_mode = function () return true; end;
        local function ticks(k) for _ = 1, k or 3 do Pick.tick(); end end
        local HP, HE = { bag = 0, index = 1, id = 4116, count = 12, name = 'Hi-Potion' }, { bag = 0, index = 2, id = 4132, count = 3, name = 'Hi-Ether' };
        -- two to the trade: one at a time, each checked, the second into the next slot
        Econ.reset('trade'); Econ.trade.open = true; Econ.trade.mine[1] = { id = 4096, count = 45 };   -- (slot 1 taken already)
        Pick.hand_over('trade', { HP, HE });
        ticks(5);
        if (#calls ~= 1) then err(('%d offers in flight at once (wanted 1)'):format(#calls)); end
        if (calls[1] and calls[1][4] ~= 2) then err('the first went to slot ' .. tostring(calls[1][4]) .. ' (slot 1 is taken: wanted 2)'); end
        st.s, st.note = 'done', 'in';
        ticks(2);
        if (#calls ~= 1) then err('the next started before the trade showed the first'); end
        Econ.trade.mine[2] = { id = 4116, count = 12 };
        ticks(3);
        if (#calls ~= 2) then err('the second did not start after the first was checked');
        elseif (calls[2][4] ~= 3) then err('the second went to slot ' .. tostring(calls[2][4])); end
        st.s, st.note = 'done', 'in';
        Econ.trade.mine[3] = { id = 4132, count = 3 };
        ticks(4);
        if (Pick.run) then err('the queue did not finish after both were checked'); end
        -- the game took another item than chosen: stopped, said
        Econ.reset('trade'); Econ.trade.open = true; calls = {}; st.s = 'idle';
        Pick.hand_over('trade', { HP, HE });
        ticks(2); st.s, st.note = 'done', 'in';
        Econ.trade.mine[1] = { id = 4097, count = 12 };
        ticks(3);
        if (Pick.run or #calls ~= 1) then err('another item taken: the queue went on'); end
        if (not (Pick.told and Pick.told.text:find('something else', 1, true))) then err('another item taken: not said (' .. tostring(Pick.told and Pick.told.text) .. ')'); end
        -- a refusal and a failure stop it, said with the host's reason
        Econ.reset('trade'); Econ.trade.open = true; calls = {}; st.s = 'idle';
        Pick.hand_over('trade', { { bag = 0, index = 99, id = 1, count = 1, name = 'Ghost' }, HP });
        ticks(3);
        if (Pick.run or #calls ~= 0) then err('a refusal did not stop the queue'); end
        if (not (Pick.told and Pick.told.text:find('nothing in that bag slot', 1, true))) then err('the refusal\'s reason not said'); end
        calls = {}; st.s = 'idle';
        Pick.hand_over('trade', { HP, HE });
        ticks(2); st.s, st.note = 'fail', 'the list wrapped round: the item is not in it (Rare/Ex, or not allowed here)';
        ticks(3);
        if (Pick.run or #calls ~= 1) then err('a failure did not stop the queue'); end
        if (not (Pick.told and Pick.told.text:find('wrapped', 1, true))) then err('the failure\'s reason not said'); end
        -- the dry run: the plans said, nothing started
        calls = {}; st.s = 'idle'; Pick.dry = true;
        Pick.hand_over('trade', { HP, HE });
        ticks(4);
        Pick.dry = false;
        if (#calls ~= 0 or Pick.run) then err('the dry run started something'); end
        -- delivery: the name next (the host's line mode), then the send box again before the next item
        Econ.reset('post'); Econ.post.open = true; Econ.post.mode = 'post'; calls = {}; st.s = 'idle';
        Econ.post.boxes[2][0] = { id = 4096, count = 1 };   -- (the send box's first slot used)
        local front0 = Fq.front;
        Pick.hand_over('post', { HP, HE });
        ticks(2);
        if (calls[1] and calls[1][4] ~= 2) then err('post: the first went to item ' .. tostring(calls[1][4]) .. ' (slot 0 taken: wanted item 2)'); end
        st.s, st.note = 'done', 'name';
        Fq.front = 'inline';
        ticks(4);
        if (#calls ~= 1) then err('post: the next started while the name was being typed'); end
        Econ.post.boxes[2][1] = { id = 4116, count = 12 };
        Fq.front = 'post';
        ticks(3);
        if (#calls ~= 2) then err('post: the second did not start after the first was in the send box'); end
        Pick.run = nil; Fq.front = front0;
        Econ.reset('trade'); Econ.reset('post');
        ui.offer_item, ui.offer_state, ui.line_mode = nil, nil, nil;
        n.queue = 1;
    end

    ---------------------------------------------------------------------- B / K4: one rule for picking a target
    local Ac = require('xi_ui_actions');
    local set0 = xi.game.set_target_index;
    xi.game.set_target_index = function (i) REG.cmds[#REG.cmds + 1] = 'target:' .. i; MOCK.target_index = i; end
    local function since(k) local t = {}; for i = k + 1, #REG.cmds do t[#t + 1] = REG.cmds[i]; end return table.concat(t, ','); end
    local bt0, st0, ti0 = MOCK.battle_index, MOCK.my_status, MOCK.target_index;
    local solo0, ally0 = MOCK.solo, MOCK.alliance_on;
    MOCK.solo, MOCK.alliance_on = false, false;   -- (the party as the mock has it, whatever a state before left)
    n.k4 = 0;
    -- { what, my status, the monster fought, the cursor, picked, asked to fight, the rule's answer, what was sent }
    local CASES = {
        { 'idle, a monster: the cursor alone', 0, 0, 1026, 214, nil, 'cursor', 'target:214' },
        { 'idle, Attack: the fight', 0, 0, 214, 214, true, 'attack', '/attack <t>' },
        { 'engaged, another monster: auto-attack follows', 1, 210, 210, 214, nil, 'switch', 'target:214,/attack <t>' },
        { 'engaged, another monster by Attack: the same', 1, 210, 214, 214, true, 'switch', '/attack <t>' },
        { 'engaged, the one fought, tapped again: nothing (never the toggle)', 1, 210, 210, 210, true, 'same', '' },
        { 'engaged, the one fought, from a party row: the cursor back', 1, 210, 1026, 210, nil, 'same', 'target:210' },
        { 'engaged, the fight not readable: the cursor alone', 1, 0, 210, 214, nil, 'unsure', 'target:214' },
        { 'engaged, another party\'s claim: the cursor alone', 1, 210, 210, 233, nil, 'claimed', 'target:233' },
        { 'engaged, a player: the cursor alone', 1, 210, 210, 1300, true, 'cursor', 'target:1300' },
        { 'engaged, an NPC: the cursor alone', 1, 210, 210, 305, nil, 'cursor', 'target:305' },
    };
    cur = 'K4 rule';
    for _, c in ipairs(CASES) do
        MOCK.my_status, MOCK.battle_index, MOCK.target_index = c[2], c[3], c[4];
        MOCK.clock = MOCK.clock + 1; G.bags_invalidate(); G.mobs_invalidate();
        local k = #REG.cmds;
        local r = Ac.pick_target({ idx = c[5] }, { attack = c[6] });
        if (r ~= c[7] or since(k) ~= c[8]) then err(('%s: %s, sent "%s" (wanted %s, "%s")'):format(c[1], tostring(r), since(k), c[7], c[8])); end
        n.k4 = n.k4 + 1;
    end
    -- every finger's place goes through it: the chips, the plate's swipe, the Targets page, the follow chips
    local tg_sc = scenario('scenarios_targeting.lua', 'v20/tg_engaged');
    local fo_sc = scenario('scenarios_targeting.lua', 'v20/tg_follow');
    local Tgt = require('xi_ui_targets');
    local Fo = require('xi_ui_follow');
    local ctx = F.ctx;
    for _, sname in ipairs(SHAPES) do
        local scr = E.SCREENS[sname];
        local function ff(sc, press, keep_touch) return E.frame_float(scr, setmetatable({ press = press, keep_touch = keep_touch }, { __index = sc })); end
        local function tapf(sc, x, y) ff(sc, { x, y }); ff(sc, nil, true); return ff(sc); end
        if (tg_sc) then
            cur = 'K4 chips ' .. sname;
            local function engage() tg_sc.setup(scr); MOCK.battle_index = 210; MOCK.target_index = 210; MOCK.clock = MOCK.clock + 1; G.bags_invalidate(); G.mobs_invalidate(); for _ = 1, 3 do ff(tg_sc); end end
            engage();
            local on, other;
            for _, r in ipairs(Flm.chip_rects or {}) do if (r.on) then on = r; elseif (other == nil and r[5] ~= 233) then other = r; end end
            if (on == nil or other == nil) then err('no chips to tap (the target\'s and another)');
            else
                local k = #REG.cmds;
                tapf(tg_sc, on[1] + on[3] * 0.5, on[2] + on[4] * 0.5);
                if (since(k):find('/attack', 1, true)) then err('a tap on the chip of the monster fought sent ' .. since(k)); end
                k = #REG.cmds;
                tapf(tg_sc, other[1] + other[3] * 0.5, other[2] + other[4] * 0.5);
                if (since(k) ~= 'target:' .. other[5] .. ',/attack <t>') then err(('a tap on %s\'s chip while fighting sent "%s"'):format(tostring(other[6]), since(k))); end
                n.k4 = n.k4 + 1;
            end
            -- the plate's swipe: the next monster, auto-attack with it
            engage();
            local k = #REG.cmds;
            Flm.cycle_target(ctx, 1);
            local s_ = since(k);
            if (not (s_:match('^target:%d+,/attack <t>$'))) then err('the plate\'s swipe while fighting sent "' .. s_ .. '"'); end
            -- the Targets page
            engage();
            k = #REG.cmds;
            Tgt.pick(ctx, { idx = 214, name = 'Apex Bat', claim = 'none' });
            if (since(k) ~= 'target:214,/attack <t>') then err('the Targets page while fighting sent "' .. since(k) .. '"'); end
            MOCK.battle_index = 214;   -- (the game switched)
            k = #REG.cmds;
            Tgt.pick(ctx, { idx = 214, name = 'Apex Bat', claim = 'none' });
            if (since(k) ~= '') then err('the Targets page on the monster fought sent "' .. since(k) .. '"'); end
            n.k4 = n.k4 + 2;
            tg_sc.teardown();
        end
        if (fo_sc) then
            cur = 'K4 follow ' .. sname;
            fo_sc.setup(scr); MOCK.my_status = 1; MOCK.battle_index = 214; MOCK.target_index = 214; G.mobs_invalidate();
            for _ = 1, 4 do ff(fo_sc); end
            local r;
            for _, c in ipairs(Fo.chips or {}) do if (r == nil and c[5].idx ~= 214 and c[5].idx ~= 233) then r = c; end end
            if (r == nil) then n.fo_none = (n.fo_none or 0) + 1;   -- (the short landscape cover has only the target's in sight)
            else
                local k = #REG.cmds;
                tapf(fo_sc, r[1] + r[3] * 0.5, r[2] + r[4] * 0.5);
                if (since(k) ~= 'target:' .. r[5].idx .. ',/attack <t>') then err('a follow chip while fighting sent "' .. since(k) .. '"'); end
                n.k4 = n.k4 + 1; n.fo = (n.fo or 0) + 1;
            end
            fo_sc.teardown();
        end
    end
    if (fo_sc and (n.fo or 0) < 2) then cur = 'K4 follow'; err(('a follow chip tapped in %d shapes (2 at least)'):format(n.fo or 0)); end
    -- the command in one place: no G.set_target left at the four places (only party rows and the map move the cursor)
    do
        cur = 'K4 source';
        local function src(f) local h = io.open(E.STAGE .. '/addons/libs/' .. f); if (h == nil) then return ''; end local t = h:read('*a'); h:close(); return t; end
        for _, f in ipairs({ 'xi_ui_float.lua', 'xi_ui_targets.lua' }) do
            for line in src(f):gmatch('[^\n]+') do
                if (line:find('G.set_target(', 1, true) and not line:find('member', 1, true) and not line:find('m.tidx', 1, true) and not line:find('function', 1, true) and not line:find('Acts == nil', 1, true) and not line:find('G.set_target(mob.idx)', 1, true)) then
                    err(f .. ': a target picked outside the one rule: ' .. line:gsub('^%s+', ''));
                end
            end
        end
    end
    xi.game.set_target_index = set0;
    MOCK.battle_index, MOCK.my_status, MOCK.target_index = bt0, st0, ti0;
    G.mobs_invalidate();

    ---------------------------------------------------------------------- B / K6: one "Cast on" row
    local CO = Ac.CastOn;
    n.k6 = 0;
    local function labels(items) local t = {}; for _, it in ipairs(items) do t[#t + 1] = it.label; end return table.concat(t, ','); end
    do
        cur = 'K6 rule';
        MOCK.target_index = 210; MOCK.clock = MOCK.clock + 1; G.bags_invalidate();
        local pctx = { party = G.party() };
        -- any player's action: Me and the members here (Mirabelle is in another zone); a monster under the cursor adds nothing
        local l = labels(CO.items(pctx, nil));
        if (l ~= 'Me,Lyralinde,Torvin,Kaito,Brakk') then err('the Magic row offers ' .. l); end
        -- a party member's only (Warp II's kind, o.others): no Me
        l = labels(CO.items(pctx, 5, { others = true }));
        if (l ~= 'Lyralinde,Torvin,Kaito,Brakk') then err('somebody else\'s action offers ' .. l); end
        -- yourself alone: Me
        l = labels(CO.items(pctx, 1));
        if (l ~= 'Me') then err('a self action offers ' .. l); end
        -- a player outside the party under the cursor: offered by name, sent at <t>
        MOCK.target_index = 1300; MOCK.clock = MOCK.clock + 1; G.bags_invalidate();
        local items = CO.items(pctx, 2 + 4 + 1);
        local last_ = items[#items];
        if (not (last_ and last_.label == 'Vantablack' and last_.who == 't')) then err('the cursor\'s player not offered: ' .. labels(items)); end
        -- whom it is sent at: by party slot, never a bare name; a member gone falls back to the first chip
        CO.sel.k6 = 'Torvin';
        local who = CO.who(pctx, 'k6', nil);
        local cure = { name = 'Cure', targets = 31 };
        if (Ac.cast_cmd(cure, who) ~= '/ma "Cure" <p2>') then err('Cure on Torvin: ' .. Ac.cast_cmd(cure, who)); end
        CO.sel.k6 = 'Mirabelle';
        who = CO.who(pctx, 'k6', nil);
        if (who ~= 'me') then err('a member in another zone kept as the choice: ' .. tostring(who)); end
        if (Ac.who_fits('me', 4, { others = true }) or not Ac.who_fits('Kaito', 4)) then err('who_fits'); end
        local mw = { name = 'Manawell', targets = 5 };
        if (Ac.ja_cmd(mw, 'Kaito') ~= '/ja "Manawell" <p3>') then err('Manawell on Kaito: ' .. Ac.ja_cmd(mw, 'Kaito')); end
        if (Ac.ja_cmd({ name = 'Mana Wall', targets = 1 }, 'Kaito') ~= '/ja "Mana Wall" <me>') then err('a self ability went to the chosen member'); end
        MOCK.target_index = ti0;
        n.k6 = n.k6 + 9;
    end
    -- on the pages: the row drawn on Magic and on Abilities (Manawell takes a party member), a chip tap chooses,
    -- the page's next command goes there
    local mg_sc, ab_sc = scenario('scenarios7.lua', 'v7/magic_white'), scenario('scenarios7.lua', 'v7/abilities_ja');
    for _, sname in ipairs(SHAPES) do
        local scr = E.SCREENS[sname];
        local function ff(sc, press, keep_touch) return E.frame_float(scr, setmetatable({ press = press, keep_touch = keep_touch }, { __index = sc })); end
        local function tapf(sc, x, y) ff(sc, { x, y }); ff(sc, nil, true); return ff(sc); end
        for _, pair in ipairs({ { mg_sc, 'magic' }, { ab_sc, 'abil' } }) do
            local sc, key = pair[1], pair[2];
            if (sc) then
                for _, th in ipairs(THEMES) do
                    cur = 'K6 ' .. key .. ' ' .. sname .. th[1];
                    CO.sel[key] = nil;
                    sc.setup(scr); Flm.cfg.theme = th[2];
                    local cmds, g;
                    for _ = 1, 3 do cmds, g = ff(sc); end
                    local R = CO.rect;
                    if (R == nil or R.key ~= key) then err('no Cast on row');
                    else
                        if (labels(R.items or {}) ~= 'Me,Lyralinde,Torvin,Kaito,Brakk') then err('the row offers ' .. labels(R.items or {})); end
                        -- the chip "Kaito": where its words are drawn
                        local cx, cy;
                        for _, c in ipairs(cmds) do if (c[1] == 'text' and c[5] == 'Kaito' and c[2][2] >= R[2] and c[2][2] <= R[2] + R[4]) then cx, cy = c[2][1] + 8, c[2][2] + 6; end end
                        if (cx == nil or cx > R[1] + R[3]) then
                            if (th[1] == '') then n.k6_hidden = (n.k6_hidden or 0) + 1; end   -- (scrolled out of sight on a narrow row: chosen below)
                            CO.sel[key] = 'Kaito';
                        else
                            cmds, g = tapf(sc, cx, cy);
                            if (CO.sel[key] ~= 'Kaito') then err('a tap on Kaito did not choose him: ' .. tostring(CO.sel[key])); end
                        end
                        cmds, g = ff(sc);
                        if (th[1] == '' or sname == 'cover') then save('caston_' .. key .. th[1] .. '_' .. sname, scr, cmds, g); end
                        local who = CO.who(F.ctx, key, nil);
                        if (who ~= 'Kaito') then err('the choice did not hold: ' .. tostring(who)); end
                        n.k6 = n.k6 + 1;
                    end
                    sc.teardown = sc.teardown or function () end;
                    pcall(sc.teardown);
                    Flm.cfg.theme = nil; Theme.apply('dark');
                    CO.sel[key] = nil;
                end
            end
        end
    end

    ---------------------------------------------------------------------- B / K10: Sic and Reward on the BST bar
    n.k10 = 0;
    local PB = Flm.PetBar or require('xi_ui_petbar');
    local bst_sc = scenario('scenarios_petbar.lua', 'v20/petbar_bst_out');
    MOCK.more_items = MOCK.more_items or {};
    MOCK.more_items[17016] = MOCK.more_items[17016] or { 'Pet Food Alpha Biscuit', 4, 0, 0x08 };
    local eq0 = MOCK.equipped and MOCK.equipped[3];
    for _, sname in ipairs(SHAPES) do
        local scr = E.SCREENS[sname];
        local function ff(sc, press, keep_touch) return E.frame_float(scr, setmetatable({ press = press, keep_touch = keep_touch }, { __index = sc })); end
        local function tapf(sc, x, y) ff(sc, { x, y }); ff(sc, nil, true); return ff(sc); end
        local function item(name) for _, r in ipairs(PB.items or {}) do if (r.it.n == name) then return r; end end return nil; end
        local function tap_item(name) local r = item(name); if (r == nil) then err('no ' .. name .. ' on the bar'); return nil; end return tapf(bst_sc, r[1] + r[3] * 0.5, r[2] + r[4] * 0.5); end
        if (bst_sc) then
            for _, th in ipairs(THEMES) do
                cur = 'K10 ' .. sname .. th[1];
                bst_sc.setup(scr); Flm.cfg.theme = th[2]; PB.pending = nil;
                MOCK.clock = MOCK.clock + 1; G.bags_invalidate();
                local cmds, g;
                for _ = 1, 3 do cmds, g = ff(bst_sc); end
                -- no food: Reward greyed, a tap says why, nothing opens, nothing sent
                local k = #REG.cmds;
                cmds, g = tap_item('Reward');
                if (PB.pop ~= nil) then err('Reward with no food opened its popover'); end
                if (#REG.cmds ~= k) then err('Reward with no food sent ' .. since(k)); end
                if (not (PB.flash and PB.flash.text == 'No pet food in your bags')) then err('Reward with no food does not say why'); end
                if (th[1] == '') then save('petbar_nofood_' .. sname, scr, cmds, g); end
                -- Sic: one Ready charge left (40 s on the shared timer): sent at the target
                k = #REG.cmds;
                tap_item('Sic');
                if (not since(k):find('^/pet "Sic" <')) then err('Sic sent "' .. since(k) .. '"'); end
                -- food in the bag: the popover lists it; a tap equips it, Reward follows once it is in the ammo slot
                MOCK.items[0][#MOCK.items[0] + 1] = { 17016, 12 };
                local fslot = #MOCK.items[0];
                MOCK.clock = MOCK.clock + 1; G.bags_invalidate();
                ff(bst_sc);
                tap_item('Reward');
                if (not (PB.pop and PB.pop.kind == 'food')) then err('Reward did not open the food popover');
                else
                    cmds, g = ff(bst_sc);
                    if (not drawn(cmds, 'Alpha')) then err('the popover does not name the food (Alpha)'); end
                    save('petbar_food' .. th[1] .. '_' .. sname, scr, cmds, g);
                    local h = PB.pop_hits and PB.pop_hits[1];
                    if (h == nil or not h.it.food) then err('no food to tap');
                    else
                        k = #REG.cmds;
                        tapf(bst_sc, h[1] + h[3] * 0.5, h[2] + h[4] * 0.5);
                        if (since(k) ~= '/equip ammo "Pet Food Alpha Biscuit"') then err('the food tap sent "' .. since(k) .. '"'); end
                        if (PB.pop ~= nil) then err('the popover stayed after the food tap'); end
                        k = #REG.cmds;
                        ff(bst_sc); ff(bst_sc);
                        if (since(k) ~= '') then err('Reward went before the food was in the ammo slot: ' .. since(k)); end
                        MOCK.equipped[3] = fslot;   -- (the game equipped it)
                        ff(bst_sc);
                        if (since(k) ~= '/ja "Reward" <me>') then err('Reward did not follow its food: "' .. since(k) .. '"'); end
                        n.k10 = n.k10 + 1;
                    end
                end
                -- the food worn already: Reward at once
                PB.pop = nil; MOCK.clock = MOCK.clock + 1; G.bags_invalidate();
                tap_item('Reward'); ff(bst_sc);
                local h = PB.pop_hits and PB.pop_hits[1];
                if (h) then k = #REG.cmds; tapf(bst_sc, h[1] + h[3] * 0.5, h[2] + h[4] * 0.5); if (since(k) ~= '/ja "Reward" <me>') then err('the food worn: sent "' .. since(k) .. '"'); end end
                MOCK.equipped[3] = eq0;
                -- the food never reaches the slot: after 4 s said, no Reward
                PB.pop = nil; MOCK.clock = MOCK.clock + 1; G.bags_invalidate();
                tap_item('Reward'); ff(bst_sc);
                h = PB.pop_hits and PB.pop_hits[1];
                if (h) then
                    tapf(bst_sc, h[1] + h[3] * 0.5, h[2] + h[4] * 0.5);
                    k = #REG.cmds;
                    MOCK.clock = MOCK.clock + 4.5; ff(bst_sc);
                    if (since(k) ~= '' or PB.pending ~= nil) then err('a food never equipped still sent Reward: ' .. since(k)); end
                    if (not (PB.flash and PB.flash.text:find('not equipped', 1, true))) then err('a food never equipped is not said'); end
                end
                -- Reward's recast: refused before the popover, with the time
                MOCK.abil_cd = { { 102, 40 }, { 103, 30 } };
                PB.pop = nil; MOCK.clock = MOCK.clock + 1; G.bags_invalidate(); ff(bst_sc);
                k = #REG.cmds;
                tap_item('Reward');
                if (PB.pop ~= nil or #REG.cmds ~= k) then err('Reward on its recast opened or sent'); end
                if (not (PB.flash and PB.flash.text:find('Reward', 1, true) and PB.flash.text:find('30s', 1, true))) then err('Reward on its recast does not say how long: ' .. tostring(PB.flash and PB.flash.text)); end
                -- no Ready charge: Sic refused, said
                MOCK.abil_cd = { { 102, 90 } }; MOCK.clock = MOCK.clock + 1; G.bags_invalidate(); ff(bst_sc);
                k = #REG.cmds;
                cmds, g = tap_item('Sic');
                if (#REG.cmds ~= k) then err('Sic with no charge sent ' .. since(k)); end
                if (not (PB.flash and PB.flash.text == 'Sic needs 1 charge')) then err('Sic with no charge: ' .. tostring(PB.flash and PB.flash.text)); end
                if (th[1] == '' and sname == 'cover') then save('petbar_nocharge_' .. sname, scr, cmds, g); end
                table.remove(MOCK.items[0], fslot); MOCK.clock = MOCK.clock + 1; G.bags_invalidate();
                pcall(bst_sc.teardown);
                Flm.cfg.theme = nil; Theme.apply('dark'); PB.pending = nil;
                n.k10 = n.k10 + 1;
            end
        end
    end

    MOCK.solo, MOCK.alliance_on = solo0, ally0;
    return ('actions check: picker %d states (4 shapes, 3 themes), %d taps; %d sheets over trade / delivery, %d choices handed over by Done, the hand-over queue %s; K4 %d target picks; K6 %d Cast on checks; K10 %d pet bar runs; %d frames saved'):format(
        n.pick_states, n.pick_taps, n.sheet, n.handed, n.queue and 'checked' or 'NOT RUN', n.k4 or 0, n.k6 or 0, n.k10 or 0, n.saved);
end
