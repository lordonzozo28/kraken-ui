-- scenarios_items.lua (the Items page's parity with the game's own Items window; xi_ui_bags): the states and their
-- checks. Each state carries its own check (sc.items_check, called from run.lua's "items parity" block with the frame
-- function), so run.lua only loads this file and calls it.
--   v20/items_list (+ _ffxi, _light)   the header (bag fill n / max, the gil), the flags as drawn icons (no letter pills)
--   v20/items_satchel, items_temporary another bag: its own fill, the gil still there; the Temporary bag's chip
--   v20/items_record_use (+ themes)    a usable item's record: name, description, Use (the game's /item), Drop greyed with
--                                      its reason while the host cannot hold the game's window open
--   v20/items_record_gear              Rare / Ex / Augmented as icon + word, level / jobs / charges / recast, Equip
--   v20/items_record_drop              Drop: asked first (nothing sent on the first tap), then the game's own window
--                                      driven on a fake game: menu_open, down x n, Enter, pick Drop, pick Yes, Escape
--   v20/items_record_confirm           the armed question
--   v20/items_drive_failsafe           every way the drive can go wrong ends with nothing dropped, Escape back, one log
--                                      line; Sort driven; never anything but menu_open / press / pick sent
--   v20/items_trade                    Trade only with a trade target (an NPC: /item .. <t>; a player: /trade <t>)
--   v20/items_page                     the page in the one frame (xi_ui_page): Bags.spec's tabs, actions, state, Back
-- The fake game's Items window (SIM below) follows Bags.GAME's best guesses (docs/fullui-capture-list.md I1-I4).
return function (MOCK, F, REG, K, STAGE)
    local Fl = require('xi_ui_float');
    local G = require('xi_ui_game');
    local Bg = require('xi_ui_bags');
    local Page = require('xi_ui_page');
    local here = debug.getinfo(1, 'S').source:match('^@(.*)/') or '.';
    local ok11, v11 = pcall(dofile, here .. '/scenarios11.lua');
    if (not ok11) then error(v11); end
    local base;
    for _, sc in ipairs(v11(MOCK, F, REG, K, STAGE)) do if (sc.name == 'v14/items') then base = sc; end end
    if (base == nil) then error('scenarios_items: no v14/items'); end
    ITEMS = ITEMS or { rows = 0, icons = 0, records = 0, taps = 0, drives = 0, failsafe = 0, pages = 0 };
    local S = ITEMS;
    local list = {};
    local THEMES = { { '', nil }, { '_ffxi', 'ffxi' }, { '_light', 'light' } };

    ---------------------------------------------------------------------- the fake game's Items window
    local SIM = { front = '' };
    local keep = nil;
    local ROWS = {
        iuse = { { item = 1, cap = 'Use' }, { item = 2, cap = 'Drop' } },
        dropyn = { { item = 1, cap = 'Yes' }, { item = 2, cap = 'No' } },
        itmsortw = { { item = 1, cap = 'Auto' }, { item = 2, cap = 'Manual' }, { item = 3, cap = 'Switch' } },
        menuwind = { { item = 1, cap = 'Status' }, { item = 2, cap = 'Equipment' }, { item = 3, cap = 'Magic' }, { item = 4, cap = 'Items' } },
        sortyn = { { item = 1, cap = 'Yes' }, { item = 2, cap = 'No' } },
    };
    local function item_at(i) return MOCK.items[0][i]; end
    local function log_name(id)
        local m = MOCK.item_more and MOCK.item_more[id];
        if (m and m.LogNameSingular) then return m.LogNameSingular[1]; end
        return G.item_name(id);
    end
    function SIM.on(o)
        o = o or {};
        if (keep == nil) then
            keep = { menu_open = xi.ui.menu_open, press = xi.ui.press, pick = xi.ui.pick, items = xi.ui.items, hold = rawget(xi.ui, 'hold'), log = xi.log, inv = {} };
            for i, e in ipairs(MOCK.items[0]) do keep.inv[i] = e; end
        end
        Bg.DRIVES = true;   -- (the drive itself is what these states test; on the phone: /fullui drive on)
        -- (r17h) the menu driver (xi_ui_drive) reaches the Items window as a player does: the pad's Main Menu, then Items;
        -- the sort menu by the pad's window button. Its sim: these functions, the preview's clock
        local Dr = package.loaded['xi_ui_drive'] or require('xi_ui_drive');
        Dr.sim = { now = function () return MOCK.clock; end,
            items = function () return xi.ui.items(); end, model = function () return nil; end, fingers = function () return 0; end,
            press = function (k) return xi.ui.press(k); end, pick = function (i) return xi.ui.pick(i); end,
            hold = function (n, sec) if (xi.ui.hold == nil) then return nil; end return xi.ui.hold(n, sec); end,
            own = function () return true; end, log = function () end,
            pad = function (k)
                if (o.no_open) then return true; end
                if (k == 'menu' and SIM.front == '') then SIM.front = 'menuwind';
                elseif (k == 'window' and SIM.front == 'inventor' and not o.no_sort) then SIM.front = 'itmsortw'; end
                return true;
            end,
            row_tap = function (name, item)
                if (name == 'menuwind' and SIM.front == 'menuwind' and item == 4) then SIM.front, SIM.cursor = 'inventor', 1 + (o.cursor_off or 0); end
                return true;
            end };
        Dr.cur = nil; Dr.last = nil; Dr.reset();
        SIM.o, SIM.front, SIM.cursor, SIM.dropped, SIM.sorted, SIM.held, SIM.logs = o, '', 1, nil, nil, nil, {}; SIM.released = nil;
        SIM.held_any = {};
        if (o.no_hold) then xi.ui.hold = nil; else xi.ui.hold = function (n, s) if ((s or 0) > 0) then SIM.held = n; SIM.held_any[n] = true; elseif (SIM.held == n) then SIM.released = true; end return true; end end
        xi.log = function (s) if (tostring(s):find('[fullui bags]', 1, true)) then SIM.logs[#SIM.logs + 1] = s; end return keep.log(s); end
        xi.ui.menu_open = function (n)
            keep.menu_open(n);
            if (o.no_open) then return true; end
            if (n == 'inventor') then SIM.front, SIM.cursor = 'inventor', 1 + (o.cursor_off or 0);
            elseif (n == 'itmsortw' and SIM.front == 'inventor' and not o.no_sort) then SIM.front = 'itmsortw'; end
            return true;
        end
        xi.ui.press = function (k)
            keep.press(k);
            local f = SIM.front;
            if (k == 'escape') then SIM.front = (f == 'inventor' or f == '' or f == 'menuwind') and '' or 'inventor';
            elseif (f == 'inventor' and k == 'down') then SIM.cursor = math.min(#MOCK.items[0], SIM.cursor + 1);
            elseif (f == 'inventor' and k == 'enter') then SIM.front = 'iuse'; end
        end
        xi.ui.pick = function (i)
            keep.pick(i);
            local f = SIM.front;
            if (f == 'iuse' and i == 2) then SIM.front = 'dropyn';
            elseif (f == 'iuse') then SIM.front = 'inventor';
            elseif (f == 'dropyn') then
                if (i == 1) then SIM.dropped = item_at(SIM.cursor)[1]; table.remove(MOCK.items[0], SIM.cursor); end
                SIM.front = 'inventor';
            elseif (f == 'itmsortw') then SIM.front = (i == 1) and 'sortyn' or 'inventor';
            elseif (f == 'sortyn') then if (i == 1) then SIM.sorted = true; end SIM.front = 'inventor'; end
        end
        xi.ui.items = function ()
            local f = SIM.front;
            if (f == '') then return keep.items(); end
            local rows = ROWS[f] or {};
            if (f == 'iuse' and o.no_drop) then rows = { ROWS.iuse[1] }; end
            local q = '';
            if (f == 'dropyn') then q = o.question or ('Throw away the ' .. log_name(item_at(SIM.cursor)[1]) .. '?'); end
            local t = { name = f, kind = 1, pager = false, question = q };   -- (the host's shape: the rows are the array part)
            for i, r in ipairs(rows) do t[i] = r; end
            return t;
        end
    end
    function SIM.off()
        if (keep == nil) then return; end
        Bg.DRIVES = false; Bg.COLD_OPEN = false;
        do local Dr = package.loaded['xi_ui_drive']; if (Dr) then Dr.sim = nil; Dr.cur = nil; end end
        xi.ui.menu_open, xi.ui.press, xi.ui.pick, xi.ui.items, xi.ui.hold, xi.log = keep.menu_open, keep.press, keep.pick, keep.items, keep.hold, keep.log;
        MOCK.items[0] = keep.inv;
        keep, SIM.front = nil, '';
    end
    -- the driver run to its end without drawing (its own clock: 50 ms a step)
    local function pump(secs)
        local t = 0;
        local Dr = package.loaded['xi_ui_drive'];
        while ((Bg.drive or (Dr and Dr.cur)) and t < (secs or 60)) do
            MOCK.clock = MOCK.clock + 0.05; t = t + 0.05;
            if (Dr and Dr.cur) then Dr.step(); end   -- (fullui.lua steps the menu driver each frame)
            if (Bg.drive) then Bg.step(); end
        end
    end

    ---------------------------------------------------------------------- helpers for the checks
    local function item(name, bag)
        for _, e in ipairs(G.bag_items(bag or 0)) do if (e.name == name) then return e; end end
        error('scenarios_items: no ' .. name .. ' in the fake bags');
    end
    local function has(cmds, s, plain_find)
        for _, c in ipairs(cmds) do
            if (c[1] == 'text' and type(c[5]) == 'string' and ((plain_find and c[5]:find(s, 1, true)) or c[5] == s)) then return true; end
        end
        return false;
    end
    local function sent(n0)
        local out = {};
        for k = n0 + 1, #REG.cmds do out[#out + 1] = REG.cmds[k]; end
        return out;
    end
    -- a frame drawn (H.c: what it drew); a tap: a finger down at the rect's centre, then lifted
    local function draw(H)
        H.c = H.frame(H.scr, H.sc);
        return H.c;
    end
    local function tap(H, r)
        local sc = H.sc;
        H.frame(H.scr, setmetatable({ press = { r[1] + r[3] * 0.5, r[2] + r[4] * 0.5 } }, { __index = sc }));
        S.taps = S.taps + 1;
        H.c = H.frame(H.scr, setmetatable({ keep_touch = true }, { __index = sc }));
        return H.c;
    end
    local function targets(c, zone)
        local out = {};
        for _, k in ipairs(c) do if (k[1] == 'target' and tostring(k[4]):find(zone)) then out[#out + 1] = { k[2][1], k[2][2], k[3][1], k[3][2] }; end end
        return out;
    end
    -- where an action (or 'back') is in the frame just drawn: the body's own row, or - when the page frame carries the
    -- actions (it asked for Bags.spec this frame) - the frame's bar, by the spec's order; nil: not offered live
    local function rect_of(H, key)
        local r = (Bg.act_rects or {})[key];
        if (r) then return r; end
        if (key == 'back' and Bg.back_rect) then return Bg.back_rect; end
        local sp = Bg.last_spec;
        if (not (sp and Bg.spec_frame == K.frame_no)) then return nil; end
        if (key == 'back') then local ph = Fl.pop_head; return ph and sp.back and { ph[1] + 4, ph[2], 60, ph[4] } or nil; end
        local i;
        for k, a in ipairs(sp.actions or {}) do if (a.key == key) then i = k; end end
        return i and targets(H.c or H.cmds, '^##pg_foot_')[i] or nil;
    end
    local function reset()
        Bg.sel, Bg.filter, Bg.detail, Bg.confirm, Bg.drive, Bg.notice, Bg.selecting, Bg.picked = 0, 1, nil, nil, nil, nil, false, {};
        Bg.detail_at, Bg.use_arm, Bg.many_arm, Bg.beta = nil, nil, nil, nil;   -- (r17i)
        K.scroll_reset('bags_0_1'); K.scroll_reset('bags_chips');
    end
    local function add(name, o)
        for _, th in ipairs(o.themes and THEMES or { THEMES[1] }) do
            list[#list + 1] = { name = 'v20/items_' .. name .. th[1], float = true, frames = 3, drawer_model = true, theme = th[2] or 'dark',
                items_check = o.check,
                setup = function (scr)
                    base.setup(scr);
                    reset();
                    Fl.cfg.theme = th[2];
                    if (o.extra) then o.extra(scr); end
                end,
                teardown = function (scr)
                    if (o.undo) then o.undo(scr); end
                    SIM.off();
                    reset();
                    Fl.cfg.theme = nil;
                    if (base.teardown) then base.teardown(scr); end
                end };
        end
    end

    ---------------------------------------------------------------------- the list: header, icons, bags
    local function check_list(want_fill)
        return function (H)
            local cmds, err = H.cmds, H.err;
            local hd = Bg.head or {};
            if (hd.gil ~= '1,284,520 gil' or not has(cmds, hd.gil)) then err('the header shows no gil'); end
            if (hd.fill ~= want_fill or not has(cmds, want_fill, true)) then err(('the header\'s fill is %s, %s wanted'):format(tostring(hd.fill), want_fill)); end
            if (not has(cmds, 'Sort')) then err('no Sort in the header'); end
            -- (r17g) the drives off: Sort opens the game's own Items window, so it is live
            if (not Bg.game_only() and Bg.sort_rect and Bg.sort_rect[5]) then err('Sort is live though the game\'s window cannot be held open'); end
            -- (12-11l, Onzozo 12 Dec: the circle-slash icon read as nothing) the flags are small worded tags now, each row its count
            local rows = Bg.rows_drawn or {};
            if (#rows == 0) then err('no item rows drawn'); end
            for _, r in ipairs(rows) do
                S.rows = S.rows + 1;
                local want, got = Bg.flags(r[5]), {};
                for _, p in ipairs(r[6] or {}) do
                    got[p[5]] = true;
                    if (p[4] > 16 or p[3] > 40) then err(('%s: the %s tag is %dx%d (a small tag wanted)'):format(r[5].name, p[5], p[3], p[4])); end
                    if (not has(cmds, p[5], true)) then err(('%s: the %s tag has no word'):format(r[5].name, p[5])); end
                    if (p[1] < r[1] or p[1] + p[3] > r[1] + r[3] or p[2] < r[2] or p[2] + p[4] > r[2] + r[4]) then err(('%s: the %s icon outside its row'):format(r[5].name, p[5])); end
                    S.icons = S.icons + 1;
                end
                for _, f in ipairs(want) do if (not got[f]) then err(('%s: no %s icon'):format(r[5].name, f)); end end
            end
        end
    end
    add('list', { themes = true, check = function (H)
        check_list('23 / 80')(H);
        if (not has(H.cmds, 'Satchel', true)) then H.err('no Satchel chip'); end
    end });
    add('satchel', { extra = function () Bg.sel = 5; end, check = check_list('4 / 80') });
    add('temporary', {
        extra = function () MOCK.bag_max[3] = 16; MOCK.items[3] = { { 4116, 2 }, { 4155, 1 } }; Bg.sel = 3; end,
        undo = function () MOCK.bag_max[3] = 0; MOCK.items[3] = nil; end,
        check = function (H)
            check_list('2 / 16')(H);
            local seen = false;
            for _, b in ipairs(G.bags()) do if (b.name == 'Temporary') then seen = true; end end
            if (not seen) then H.err('the Temporary bag is not among the bags'); end
            -- a usable item in Temporary can be used from there
            local e = item('Hi-Potion', 3);
            local acts = Bg.item_actions(F.ctx, e);
            if (not (acts[1] and acts[1].key == 'use' and acts[1].cmd == '/item "Hi-Potion" <me>')) then H.err('no Use for a Temporary item'); end
        end });

    ---------------------------------------------------------------------- the record
    local function record(name) return function () Bg.detail = item(name); end end
    local function check_record(H, e, wants)
        local cmds, err = H.cmds, H.err;
        if (not has(cmds, e.name)) then err('the record without the item\'s name'); end
        for _, w in ipairs(wants or {}) do if (not has(cmds, w, true)) then err('the record without "' .. w .. '"'); end end
        if (not has(cmds, 'Move to another bag')) then err('the record without Move'); end
        if (has(cmds, 'Open in game')) then err('the old "Open in game" button is still drawn'); end
        S.records = S.records + 1;
    end
    add('record_use', { themes = true, extra = record('Hi-Potion'), check = function (H)
        local e = item('Hi-Potion');
        local d1 = (Bg.wrap(e.it.Description[1], K.T.footnote, 200)[1] or ''):sub(1, 12);
        check_record(H, e, { 'Usable item', 'x12 in Inventory', d1 });
        local use = rect_of(H, 'use');
        if (not use) then H.err('no Use button'); return; end
        -- (r17j-items) Drop is the client's own packet, live on a free inventory item; no hint row
        if (not rect_of(H, 'drop')) then H.err('Drop is not live on a free inventory item'); end
        if (rect_of(H, 'trade')) then H.err('Trade offered with no trade target'); end
        if (has(H.cmds, 'Drop, Sort and Move: open the game', true)) then H.err('the hint row is still drawn though Drop / Sort / Move are live'); end
        if (not rect_of(H, 'back')) then H.err('no Back from the record (the frame\'s, or a row of ours)'); end
        local n0 = #REG.cmds;
        -- (r17i) Use asks twice: the first tap arms it (its label "Sure?"), nothing sent; the second uses it
        tap(H, use);
        if (#REG.cmds > n0) then H.err('Use\'s first tap sent ' .. table.concat(sent(n0), ' | ')); end
        if (not has(draw(H), 'Sure?')) then H.err('Use armed: no "Sure?"'); end
        tap(H, rect_of(H, 'use') or use);
        local got = table.concat(sent(n0), ' | ');
        if (got ~= '/item "Hi-Potion" <me>') then H.err('Use sent: ' .. got); end
        if (Bg.detail) then H.err('the record stayed up after Use'); end
        -- Back: to the list, nothing sent
        Bg.detail = e;
        draw(H);
        n0 = #REG.cmds;
        tap(H, rect_of(H, 'back'));
        if (Bg.detail or #REG.cmds > n0) then H.err('Back on the record: still up, or sent ' .. table.concat(sent(n0), ' | ')); end
        if (Fl.pop ~= 'Bags') then H.err('Back on the record left the Items page (' .. tostring(Fl.pop) .. ')'); end
    end });
    add('record_gear', { extra = record('Warp Ring'), check = function (H)
        local e = item('Warp Ring');
        check_record(H, e, { 'Equipment', 'Lv 1', 'All jobs', 'Charges 1', 'Recast 10m', 'Use time 8 s' });
        if (not (has(H.cmds, 'Rare') and has(H.cmds, 'Ex'))) then H.err('Rare / Ex without their words in the record'); end
        if (#(Bg.pills or {}) ~= 2) then H.err(('%d flag icons in the record, 2 wanted'):format(#(Bg.pills or {}))); end
        local eq = rect_of(H, 'equip');
        if (not eq) then H.err('no Equip button'); return; end
        local n0 = #REG.cmds;
        tap(H, eq);
        local got = table.concat(sent(n0), ' | ');
        if (got ~= '/equip ring1 "Warp Ring"') then H.err('Equip sent: ' .. got); end
        -- an augmented item: its icon and word; a worn one: Drop greyed, and why
        Bg.detail = item('Ammurapi Shield');
        local c2 = draw(H);
        if (not has(c2, 'Augmented')) then H.err('no Augmented in an augmented item\'s record'); end
        Bg.detail = item('Arch. Coat +3');
        c2 = draw(H);
        if (not (has(c2, 'Equipped', true) and has(c2, 'Take it off', true) and has(c2, 'Item Lv 119', true) and has(c2, 'BLM', true))) then
            H.err('a worn coat\'s record: Equipped, its level and job, or why Drop is greyed is missing');
        end
        if (rect_of(H, 'drop')) then H.err('Drop is live on a worn item'); end
    end });

    -- Drop, on a game that can hold its window open: asked first, then driven
    local ONLY = { ['menu_open'] = true, ['press'] = true, ['pick'] = true };
    local function only_window(cmds_, err)
        for _, c in ipairs(cmds_) do if (not ONLY[c:match('^([%a_]+):') or '']) then err('the drive sent something that is not the game\'s own window: ' .. c); end end
    end
    -- (r17j-items) Drop: asked first (the item and count named), then ONE 0x028 packet; the change seen: "Dropped"
    add('record_drop', { extra = function () Bg.detail = item('Echo Drops'); end, check = function (H)
        local err = H.err;
        local IP = Bg.IP;
        IP.pending, IP.notice, IP.last_at = nil, nil, nil;
        local e = item('Echo Drops');
        check_record(H, e, { 'x3 in Inventory' });
        local dr = rect_of(H, 'drop');
        if (not dr) then err('no live Drop on a free inventory item'); return; end
        REG.pkts = REG.pkts or {};
        local p0, n0 = #REG.pkts, #REG.cmds;
        local c = tap(H, dr);
        if (#REG.pkts > p0 or #REG.cmds > n0) then err('Drop\'s first tap sent something'); end
        if (not Bg.confirm) then err('Drop did not ask first'); return; end
        c = draw(H);
        if (not has(c, 'Drop Echo Drops x3?', true)) then err('the question does not name the item and count'); end
        if (not (rect_of(H, 'drop_yes') and rect_of(H, 'cancel'))) then err('the question without Drop / Cancel'); return; end
        tap(H, rect_of(H, 'cancel'));
        if (Bg.confirm or #REG.pkts > p0) then err('Cancel on the question did not just cancel'); end
        draw(H);
        tap(H, rect_of(H, 'drop'));
        draw(H);
        tap(H, rect_of(H, 'drop_yes'));
        if (#REG.pkts ~= p0 + 1) then err('Drop confirmed: ' .. (#REG.pkts - p0) .. ' packets, one wanted'); return; end
        local pk = REG.pkts[#REG.pkts];
        local want = { 0x28, 0x06, 0, 0, 3, 0, 0, 0, 0, e.slot, 0, 0 };
        for i = 1, #want do if (pk.b[i] ~= want[i]) then err(('Drop bytes: byte %d is %s, %d wanted'):format(i - 1, tostring(pk.b[i]), want[i])); break; end end
        if (pk.id ~= 0x28 or #pk.b ~= 12) then err('Drop: not a 12-byte 0x028'); end
        if (Bg.detail) then err('the record is still up after the Drop was sent'); end
        c = draw(H);
        if (not has(c, 'Dropping Echo Drops', true)) then err('no line saying what is being done'); end
        tap(H, dr); draw(H);
        if (#REG.pkts ~= p0 + 1) then err('a tap while the drop is in flight sent another'); end
        -- the server's answer: the slot empties; the list says so
        local keep = MOCK.items[0][e.slot];
        MOCK.items[0][e.slot] = { 0, 0 };
        MOCK.clock = MOCK.clock + 0.5;
        c = draw(H);
        if (not has(c, 'Dropped Echo Drops', true)) then err('the list does not say what was dropped'); end
        MOCK.items[0][e.slot] = keep;
        G.bags_invalidate();
        -- no answer in 3 s: "Drop did not go through", never retried
        IP.pending, IP.notice, IP.last_at = nil, nil, nil;
        Bg.detail = item('Echo Drops'); draw(H);
        tap(H, rect_of(H, 'drop')); draw(H); tap(H, rect_of(H, 'drop_yes'));
        local p1 = #REG.pkts;
        MOCK.clock = MOCK.clock + 3.5;
        c = draw(H);
        if (not has(c, 'Drop did not go through', true)) then err('no "Drop did not go through" after 3 s'); end
        MOCK.clock = MOCK.clock + 5; draw(H);
        if (#REG.pkts ~= p1) then err('the drop was retried'); end
        IP.pending, IP.notice, IP.last_at = nil, nil, nil;
        S.drives = S.drives + 1;
    end });
    -- (r17j-items) Move: the row shows the bags the item can go to now; a bag tapped sends ONE 0x029 (whole stack, 0x52)
    add('record_move', { extra = function () Bg.detail = item('Hi-Potion'); Bg.move_pick = '0:' .. Bg.detail.slot; end, check = function (H)
        local err = H.err;
        local IP = Bg.IP;
        IP.pending, IP.notice, IP.last_at = nil, nil, nil;
        local e = item('Hi-Potion');
        Bg.detail_at = MOCK.clock - 5;
        local c = draw(H);
        if (not (has(c, 'To Satchel') and has(c, 'To Sack') and has(c, 'To Case'))) then err('Move: the bags it can go to are not listed'); end
        if (has(c, 'To Wardrobe', true)) then err('Move: a potion offered a Wardrobe'); end
        local r = (Bg.dest_rects or {})[5];
        if (not r) then err('Move: Satchel takes no tap'); return; end
        REG.pkts = REG.pkts or {};
        local p0 = #REG.pkts;
        tap(H, r);
        if (#REG.pkts ~= p0 + 1) then err('Move: ' .. (#REG.pkts - p0) .. ' packets, one wanted'); return; end
        local pk = REG.pkts[#REG.pkts];
        local want = { 0x29, 0x06, 0, 0, e.count, 0, 0, 0, 0, 5, e.slot, 0x52 };
        for i = 1, #want do if (pk.b[i] ~= want[i]) then err(('Move bytes: byte %d is %s, %d wanted'):format(i - 1, tostring(pk.b[i]), want[i])); break; end end
        MOCK.clock = MOCK.clock + 3.5;
        c = draw(H);
        if (not has(c, 'Move did not go through', true)) then err('no "Move did not go through" after 3 s'); end
        IP.pending, IP.notice, IP.last_at = nil, nil, nil;
        Bg.move_pick = nil;
    end });
    add('record_confirm', { extra = function () SIM.on(); Bg.detail = item('Echo Drops'); Bg.confirm = { key = '0:' .. Bg.detail.slot, at = MOCK.clock + 100 }; end,
        check = function (H)
            if (not has(H.cmds, 'Drop Echo Drops x3? It is gone for good.', true) and not has(H.cmds, 'Drop Echo Drops x3?', true)) then H.err('the question does not name the item and its count'); end
            if (has(H.cmds, 'Move to another bag')) then H.err('Move is still offered under the question'); end
            -- a question left alone lapses (10 s): the next Drop asks again
            MOCK.clock = MOCK.clock + 200;
            draw(H);
            if (Bg.confirm) then H.err('the question did not lapse'); end
            -- drop_yes without the question armed does nothing
            local n0 = #REG.cmds;
            Bg.act(F.ctx, 'drop_yes');
            if (Bg.drive or #REG.cmds > n0) then H.err('drop_yes ran without the question'); end
        end });

    ---------------------------------------------------------------------- (r17i) a row tap never uses an item
    -- Onzozo tapped Land Crab Meat on our Items page "and it attempted to eat it". A tap on a row selects it and shows its
    -- actions; the same touch (or a second one at once) never reaches them; Use asks twice ("Sure?"), and a lapsed ask
    -- asks again. Sublime Sushi stands in for the crab meat (food, used on yourself).
    add('row_tap', { check = function (H)
        local err = H.err;
        draw(H);
        local row;
        for _, r in ipairs(Bg.rows_drawn or {}) do if (r[5].name == 'Sublime Sushi') then row = r; end end
        if (not row) then err('no Sublime Sushi row on the list'); return; end
        local n0 = #REG.cmds;
        tap(H, row);
        if (not (Bg.detail and Bg.detail.name == 'Sublime Sushi')) then err('a tap on the row did not select the item'); end
        -- the same spot again at once (a double tap), then each of the record's actions tapped at once: none taken
        tap(H, row);
        for _, k in ipairs({ 'use', 'equip', 'drop', 'trade' }) do local r = rect_of(H, k); if (r) then tap(H, r); end end
        if (#REG.cmds > n0) then err('a tap on a row reached the game: ' .. table.concat(sent(n0), ' | ')); end
        if (not Bg.detail) then err('the record closed under the second tap'); return; end
        -- the guard over: Use arms ("Sure?"), nothing sent
        MOCK.clock = MOCK.clock + 1;
        draw(H);
        local use = rect_of(H, 'use');
        if (not use) then err('no Use on the sushi\'s record'); return; end
        tap(H, use);
        if (#REG.cmds > n0) then err('Use\'s first tap sent ' .. table.concat(sent(n0), ' | ')); end
        if (not has(draw(H), 'Sure?')) then err('Use armed: no "Sure?"'); end
        -- left alone past 3 s: Use again, and it asks again
        MOCK.clock = MOCK.clock + 4;
        if (has(draw(H), 'Sure?')) then err('the armed Use did not lapse'); end
        tap(H, rect_of(H, 'use') or use);
        if (#REG.cmds > n0) then err('a lapsed Use sent ' .. table.concat(sent(n0), ' | ')); end
        draw(H);
        tap(H, rect_of(H, 'use') or use);
        local got = table.concat(sent(n0), ' | ');
        if (got ~= '/item "Sublime Sushi" <me>') then err('Use, asked twice, sent: ' .. got); end
        -- Select: a picked row never runs the bar; the bar asks twice too
        reset(); draw(H);
        Bg.selecting = true; draw(H);
        row = nil;
        for _, r in ipairs(Bg.rows_drawn or {}) do if (r[5].name == 'Sublime Sushi') then row = r; end end
        n0 = #REG.cmds;
        if (row) then tap(H, row); end
        local br = Bg.sel_bar_rect;
        if (#REG.cmds > n0) then err('picking a row sent ' .. table.concat(sent(n0), ' | ')); end
        if (br) then
            tap(H, br);
            if (#REG.cmds > n0) then err('Use / equip all\'s first tap sent ' .. table.concat(sent(n0), ' | ')); end
            if (not has(draw(H), 'Sure? Tap again')) then err('Use / equip all armed: no "Sure? Tap again"'); end
            tap(H, Bg.sel_bar_rect or br);
            if (table.concat(sent(n0), ' | ') ~= '/item "Sublime Sushi" <me>') then err('Use / equip all, asked twice, sent: ' .. table.concat(sent(n0), ' | ')); end
        else err('no selection bar'); end
        Bg.selecting = false;
        -- iOS's own record and a hold's menu: Use asks first ('k': the alert; a hold's menu opens the record), the hint's
        -- words exact
        local acts = Bg.actions(item('Sublime Sushi'), F.ctx);
        local u, hint, dr;
        for _, a in ipairs(acts) do if (a[1] == 'Use') then u = a; end if (a[1] == Bg.HINT) then hint = a; end if (a[1] == 'Drop') then dr = a; end end
        if (not (u and u[3]:find('k', 1, true) and u[5] == 'Use Sublime Sushi?')) then err('iOS\'s record: Use does not ask first'); end
        -- (r17j-items) Drop / Sort / Move live: no hint row; Drop asks first on iOS's record too (its alert names item and count)
        if (hint) then err('iOS\'s record: the hint row is still there though Drop / Sort / Move are live'); end
        if (not (dr and dr[3]:find('k', 1, true) and tostring(dr[5]):find('Drop Sublime Sushi', 1, true))) then err('iOS\'s record: Drop does not ask first naming the item'); end
        S.taps = S.taps + 1;
    end });

    ---------------------------------------------------------------------- the drive's fail-safes, and Sort
    add('drive_failsafe', { extra = function () Bg.detail = nil; end, check = function (H)
        local err = H.err;
        local function case(name, o, start, verify)
            SIM.off(); SIM.on(o);
            Bg.drive, Bg.notice, Bg.confirm = nil, nil, nil;
            MOCK.clock = MOCK.clock + 1;   -- (the bags read anew)
            local n0, inv0 = #REG.cmds, #MOCK.items[0];
            local started = start();
            pump();
            local got = sent(n0);
            only_window(got, function (t) err(name .. ': ' .. t); end);
            local seq = table.concat(got, ' ');
            if (Bg.drive) then err(name .. ': the drive never ended'); Bg.drive = nil; end
            if (seq:find('menu_open', 1, true)) then err(name .. ': a game window opened by name (cold)'); end
            if (o.halts) then   -- (r17h) a question that does not name the item: stopped with the game's window showing, no key after
                if (SIM.front ~= 'dropyn') then err(name .. ': the game\'s question (dropyn) not left showing (' .. SIM.front .. ')'); end
            elseif (SIM.front ~= '') then err(name .. ': the game\'s window (' .. SIM.front .. ') was left open'); end
            verify(seq, started, inv0, function (t) err(name .. ': ' .. t .. ' [' .. seq .. ']'); end);
            S.failsafe = S.failsafe + 1;
        end
        local function drop() return Bg.drive_start('drop', item('Echo Drops')); end
        local function nothing_dropped(seq, inv0, e_)
            if (SIM.dropped or #MOCK.items[0] ~= inv0) then e_('something was dropped'); end
            if (seq:find('pick:2 pick:1', 1, true)) then e_('Yes was picked'); end
            if (not (Bg.notice and Bg.notice.ok == false and Bg.notice.text:find('Nothing dropped', 1, true))) then e_('no "Nothing dropped" notice'); end
        end
        case('no window', { no_open = true }, drop, function (seq, _, inv0, e_)
            nothing_dropped(seq, inv0, e_);
            if (seq ~= '') then e_('something was sent after the main menu did not open'); end
        end);
        case('the cursor elsewhere', { cursor_off = 1, halts = true }, drop, function (seq, _, inv0, e_)
            nothing_dropped(seq, inv0, e_);
            if (seq:sub(-6) ~= 'pick:2') then e_('a key after the question about another item (it must stay, untouched)'); end
        end);
        case('an unreadable question', { question = '', halts = true }, drop, function (seq, _, inv0, e_)
            nothing_dropped(seq, inv0, e_);
            if (seq:sub(-6) ~= 'pick:2') then e_('a key after the unread question (it must stay, untouched)'); end
        end);
        case('no Drop in the item\'s menu', { no_drop = true }, drop, function (seq, _, inv0, e_)
            nothing_dropped(seq, inv0, e_);
            if (seq:find('pick:', 1, true)) then e_('something was picked'); end
            if (not seq:find('press:escape press:escape', 1, true)) then e_('not escaped back out of both windows'); end
        end);
        case('no hold', { no_hold = true }, drop, function (seq, started, inv0, e_)
            nothing_dropped(seq, inv0, e_);
            if (started or seq ~= '') then e_('started without the host\'s hold'); end
        end);
        case('stopped', {}, function () local s = drop(); pump(0.2); Bg.drive_stop(); return s; end, function (seq, _, inv0, e_)
            nothing_dropped(seq, inv0, e_);
            if (not seq:find('press:escape', 1, true)) then e_('Stop did not escape the game\'s window'); end
        end);
        -- one log line per event, however often it happens
        do
            SIM.off(); SIM.on({ no_drop = true });
            local n = 0;
            local lg = xi.log; xi.log = function (s) if (tostring(s):find('no Drop for it', 1, true)) then n = n + 1; end return lg(s); end
            for _ = 1, 2 do MOCK.clock = MOCK.clock + 1; drop(); pump(); end
            if (n > 1) then err('the same failure logged ' .. n .. ' times'); end
        end
        -- Sort
        local function sort() return Bg.drive_start('sort', { bag = 0, name = 'Inventory' }); end
        case('sort', {}, sort, function (seq, _, _, e_)
            if (seq ~= 'pick:1 pick:1 press:escape') then e_('the sort sent something else'); end
            if (not SIM.sorted) then e_('the fake game did not sort'); end
            if (not (Bg.notice and Bg.notice.ok and Bg.notice.text == 'Sorted Inventory')) then e_('no "Sorted" notice'); end
        end);
        case('sort, no sort menu', { no_sort = true }, sort, function (seq, _, _, e_)
            if (SIM.sorted) then e_('sorted anyway'); end
            if (seq ~= 'press:escape') then e_('not escaped back'); end
            if (not (Bg.notice and Bg.notice.ok == false)) then e_('no failure notice'); end
        end);
        -- (r17j-items) Sort from the header: the client's own 0x03A, offered only where there are part stacks to join
        -- (the fixture's inventory has none: greyed, and a tap sends nothing)
        SIM.off();
        Bg.drive, Bg.notice = nil, nil;
        Bg.IP.pending, Bg.IP.notice, Bg.IP.last_at = nil, nil, nil;
        draw(H);
        local sr = Bg.sort_rect;
        if (not sr) then err('no Sort in the header'); return; end
        if (sr[5]) then err('Sort is live with nothing to stack'); end
        REG.pkts = REG.pkts or {};
        local p0 = #REG.pkts;
        tap(H, sr); draw(H);
        if (#REG.pkts ~= p0 or Bg.drive) then err('a greyed Sort sent or drove something'); end
        S.drives = S.drives + 1;
    end });

    ---------------------------------------------------------------------- Trade
    add('trade', { extra = function () MOCK.target_index = 301; G.mobs_invalidate(); Bg.detail = item('Hi-Potion'); end,
        undo = function () MOCK.target_index = 0; end,
        check = function (H)
            local err = H.err;
            local tr = rect_of(H, 'trade');
            if (not tr) then err('no Trade with an NPC targeted'); return; end
            local n0 = #REG.cmds;
            tap(H, tr);
            local got = table.concat(sent(n0), ' | ');
            if (got ~= '/item "Hi-Potion" <t>') then err('Trade to an NPC sent: ' .. got); end
            -- a player targeted: the game's own trade window; an Ex item: greyed, and why
            MOCK.target_index = 1026;
            Bg.detail = item('Hi-Potion');
            draw(H);
            tr = rect_of(H, 'trade');
            if (not tr) then err('no Trade with a player targeted'); return; end
            n0 = #REG.cmds;
            tap(H, tr);
            got = table.concat(sent(n0), ' | ');
            if (got ~= '/trade <t>') then err('Trade to a player sent: ' .. got); end
            Bg.detail = item('Warp Ring');
            local c = draw(H);
            if (rect_of(H, 'trade') or not has(c, 'cannot be traded to a player', true)) then err('an Ex item\'s Trade to a player is live, or greyed without its reason'); end
            -- yourself, a monster, nothing: no Trade at all
            MOCK.target_index = 0;
            Bg.detail = item('Hi-Potion');
            c = draw(H);
            if (rect_of(H, 'trade') or has(c, 'Trade')) then err('Trade shown with no trade target'); end
        end });

    ---------------------------------------------------------------------- the page in the one frame (xi_ui_page)
    add('page', { check = function (H)
        local err, scr = H.err, H.scr;
        local last = {};
        local env = { W = scr.W, H = scr.H, top = (scr.sy or 0) + 8, foot = scr.H - 150, m = 8 };
        local dl = require('imgui').GetWindowDrawList();
        Fl.pop = nil;   -- (the float layer's own Items popover away: the frame alone)
        H.frame(scr, H.sc);
        ashita.events.register('d3d_present', 'items_page_test', function ()
            local ok, res, pg = pcall(Bg.draw_page, dl, env, F.ctx);
            last = ok and { res = res, pg = pg, spec = pg.spec } or { error = res };
        end);
        local function frame(o) local c = H.frame(scr, o or H.sc); if (last.error) then err('draw_page: ' .. tostring(last.error)); end return c; end
        local function keys(spec) local t = {}; for _, a in ipairs(spec.actions or {}) do t[#t + 1] = a.key; end return table.concat(t, ','); end
        local function run()
            -- the list: the filters as the frame's tabs, no actions, no filter capsule of ours, no Back row of ours
            reset();
            local c = frame();
            if (last.error or not last.spec) then return; end
            local sp = last.spec;
            if (sp.title ~= 'Items' or sp.back ~= 'Menu') then err(('the list\'s spec: title %s, back %s'):format(tostring(sp.title), tostring(sp.back))); end
            if (not sp.tabs or #sp.tabs ~= #Bg.FILTERS or sp.tab ~= 1) then err('the list\'s spec has no filter tabs'); end
            if (sp.actions and #sp.actions > 0) then err('the list\'s spec has actions with nothing selected'); end
            if (sp.state) then err('the list\'s spec is in state ' .. tostring(sp.state)); end
            if (Bg.filter_rect) then err('our own filter capsule drawn under the frame\'s tabs'); end
            if (not (has(c, 'Items') and has(c, 'Menu') and has(c, 'Usable') and has(c, '1,284,520 gil'))) then err('the framed list lacks its title, Back, tabs or gil'); end
            local pg = last.pg;
            if (Bg.chips_rect and (Bg.chips_rect[2] < pg.y or Bg.chips_rect[2] + Bg.chips_rect[4] > pg.y + pg.h)) then err('the chips outside the frame\'s body'); end
            H.save('v20/items_page_list_' .. H.sname, scr, c, H.g);
            local tabs = targets(c, '^##pg_tabs_bags$');
            if (#tabs ~= #Bg.FILTERS) then err(#tabs .. ' tab targets'); else
                tap(H, tabs[2]);
                if (Bg.filter ~= 2) then err('the Usable tab tapped: filter ' .. tostring(Bg.filter)); end
            end
            c = frame();
            if (last.spec.tab ~= 2) then err('the spec does not follow the filter'); end
            for _, r in ipairs(Bg.rows_drawn or {}) do if (r[5].kind ~= 'use' and not r[5].usable) then err('the Usable tab lists ' .. r[5].name); break; end end
            -- Back on the list: the framer's (to Menu); Close: the framer's
            pg = last.pg;
            tap(H, { pg.x0 + 4, pg.y0, 60, Page.HEAD });
            if (last.res ~= 'menu') then err('Back on the list returned ' .. tostring(last.res)); end
            frame();
            tap(H, { pg.x0 + pg.w0 - 48, pg.y0, 48, Page.HEAD });
            if (last.res ~= 'close') then err('Close returned ' .. tostring(last.res)); end
            -- the record: the item's actions in the frame's bar, none of ours in the body
            reset(); SIM.on();
            Bg.detail = item('Hi-Potion');
            c = frame(); c = frame();
            sp = last.spec;
            if (sp.title ~= 'Item' or sp.back ~= 'Items') then err(('the record\'s spec: title %s, back %s'):format(tostring(sp.title), tostring(sp.back))); end
            if (keys(sp) ~= 'use,drop') then err('the record\'s actions: ' .. keys(sp)); end
            if (sp.tabs) then err('tabs on the record'); end
            if (not (sp.want_h and sp.want_h > 100)) then err('the record\'s spec has no want_h'); end
            if (Bg.back_rect or next(Bg.act_rects or {}) ~= nil) then err('the body drew its own Back or action row inside the frame'); end
            if (not (has(c, 'Hi-Potion') and has(c, 'Use') and has(c, 'Drop') and has(c, 'Move to another bag'))) then err('the framed record lacks its name or actions'); end
            H.save('v20/items_page_record_' .. H.sname, scr, c, H.g);
            local foot = targets(c, '^##pg_foot_bags$');
            if (#foot ~= 2) then err(#foot .. ' action targets in the frame\'s bar'); return; end
            local n0 = #REG.cmds;
            tap(H, foot[2]);
            if (not Bg.confirm or #REG.cmds > n0) then err('Drop in the frame\'s bar: no question, or sent ' .. table.concat(sent(n0), ' ')); end
            c = frame();
            if (keys(last.spec) ~= 'drop_yes,cancel') then err('the question\'s actions: ' .. keys(last.spec)); end
            if (not has(c, 'gone for good', true)) then err('the framed question is not shown'); end
            foot = targets(c, '^##pg_foot_bags$');
            tap(H, foot[2]);
            if (Bg.confirm) then err('Cancel in the frame\'s bar did not cancel'); end
            c = frame();
            foot = targets(c, '^##pg_foot_bags$');
            n0 = #REG.cmds;
            tap(H, foot[1]);
            if (#REG.cmds > n0) then err('Use\'s first tap in the frame\'s bar sent ' .. table.concat(sent(n0), ' | ')); end
            c = frame();
            local acts_ = last.spec.actions or {};
            if (not (acts_[1] and acts_[1].key == 'use' and acts_[1].label == 'Sure?')) then err('Use armed: the frame\'s bar does not say "Sure?"'); end
            foot = targets(c, '^##pg_foot_bags$');
            tap(H, foot[1]);
            if (table.concat(sent(n0), ' | ') ~= '/item "Hi-Potion" <me>') then err('Use in the frame\'s bar sent ' .. table.concat(sent(n0), ' | ')); end
            -- Back on a record: ours (to the list), not the framer's
            Bg.detail = item('Hi-Potion');
            frame();
            pg = last.pg;
            tap(H, { pg.x0 + 4, pg.y0, 60, Page.HEAD });
            if (Bg.detail or last.res ~= nil) then err('Back on the record: still up, or handed to the framer (' .. tostring(last.res) .. ')'); end
            -- loading: the bags not read yet; empty: nothing anywhere
            SIM.off(); reset();
            local max, items, pool = MOCK.bag_max, MOCK.items, MOCK.pool_on;
            MOCK.bag_max, MOCK.pool_on = {}, false;
            c = frame();
            if (last.spec.state ~= 'loading') then err('no bags read: state ' .. tostring(last.spec.state)); end
            MOCK.bag_max, MOCK.items = max, {};
            MOCK.clock = MOCK.clock + 1;
            c = frame();
            if (last.spec.state ~= 'empty' or not has(c, 'No items')) then err('empty bags: state ' .. tostring(last.spec.state)); end
            MOCK.items, MOCK.pool_on = items, pool;
            MOCK.clock = MOCK.clock + 1;
            S.pages = S.pages + 1;
        end
        local ok, e = pcall(run);
        ashita.events.unregister('d3d_present', 'items_page_test');
        if (not ok) then err('page check: ' .. tostring(e)); end
    end });
    return list;
end
