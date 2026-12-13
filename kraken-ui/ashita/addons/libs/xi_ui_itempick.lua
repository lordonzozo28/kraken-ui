--[[ xi_ui_itempick.lua: THE item picker (actions lane, review E3). One page on the one frame (xi_ui_page) that every
flow choosing items from the bags uses: Trade's "Change items", Delivery's "Send an item", and whatever comes next.
It draws with the Items page's own pieces (xi_ui_bags: Bags.item_row, its icons, its Rare / Ex / Aug marks, its
filters, the bag chips) so a picked row looks exactly like the row on the Items page.

A caller hands it one request:

  Pick.open({
      owner    = 'trade',                -- who asked (the picker dies with that owner's window: Pick.drop(owner))
      title    = 'Add to trade',
      max      = 8,                      -- how many rows may be chosen (the "n of 8" count)
      bags     = { 0 },                  -- the bags it may choose from (G.BAGS ids, in this order); default Inventory
      eligible = function (e) return ok, why end,   -- false + a short reason: the row is greyed with the reason
      qty      = true,                   -- a stepper on each chosen stack (1 to the stack); else the whole stack
      done     = function (list) end,    -- list = { { bag, index, id, count, name }, ... } in the order chosen
      cancel   = function () end,        -- optional
  })

The page: the bag chips (only the allowed bags the player has), the filters as the frame's tabs, the list with a tick
circle on each row, "n of 8" in the header, and Cancel / Done as the frame's actions (Done says how many and is grey
with nothing chosen). A chosen stack with more than one shows an iOS stepper in place of its count. Rules that hold
for every caller, by construction: an equipped piece, the linkshell in use and an item in your bazaar are never
eligible (Pick.base_reason), whatever the caller's own test says; a row changes under the finger only by its own tap;
a choice whose item is no longer in that bag slot (moved, used, sorted) is dropped, never sent; and the request never
outlives its owner (Pick.drop, M.fresh in xi_ui_market).

  Pick.spec(ctx) / Pick.draw(ctx, dl, pg) / Pick.handle(ctx, pg)   the page frame's protocol (ctx.pages['Pick items'])
  Pick.draw_page(dl, env, ctx)                                     for a host that places the page itself (the sheets)
  Pick.open(req)  Pick.close(why)  Pick.drop(owner)  Pick.active(owner)  Pick.base_reason(e)

Nothing here moves an item: the picker only answers which. No packets, no commands. --]]
local K = require('xi_ui_ios');
local G = require('xi_ui_game');
local okB, Bags = pcall(require, 'xi_ui_bags');
if (not okB or type(Bags) ~= 'table') then Bags = nil; end

local Pick = { req = nil, chosen = {}, bag = nil, filter = 1, last = nil };
Pick.ROW = 44;           -- the conventions' touch size (the Items page's 36 / 38 rows carry no second line)
Pick.STEP_W = 104;       -- the stepper: two 52-wide halves, 32 tall drawn, the row's 44 to the finger

local function flog(s) if (Pick.flog) then pcall(Pick.flog, 'picker: ' .. s); elseif (xi and xi.log) then pcall(xi.log, '[fullui picker] ' .. s); end end
local function key_of(e) return e.bag .. ':' .. e.slot; end

-- what no caller may hand over, whatever it allows: worn, the linkshell in use, in your bazaar (nil: nothing against it)
function Pick.base_reason(e)
    if (e.ls) then return 'Linkshell in use'; end
    if (e.equipped) then return 'Equipped'; end
    if (e.bazaar) then return 'In your bazaar'; end
    return nil;
end
-- the row's verdict: ok, why
function Pick.reason(e)
    local why = Pick.base_reason(e);
    if (why) then return false, why; end
    local r = Pick.req;
    if (r and r.eligible) then
        local okc, ok, w = pcall(r.eligible, e);
        if (not okc) then return false, 'Cannot be chosen'; end
        if (ok == false) then return false, w or 'Cannot be chosen'; end
    end
    return true, nil;
end

function Pick.open(req)
    if (type(req) ~= 'table' or type(req.done) ~= 'function') then return false; end
    req.max = math.max(1, math.min(tonumber(req.max) or 8, 80));
    req.bags = (type(req.bags) == 'table' and #req.bags > 0) and req.bags or { 0 };
    req.title = req.title or 'Choose items';
    Pick.req, Pick.chosen, Pick.bag, Pick.filter, Pick.seen = req, {}, req.bags[1], 1, G.now();
    K.scroll_reset('fu_pick');
    flog(('open for %s: %d at most, bags %s'):format(tostring(req.owner), req.max, table.concat(req.bags, ',')));
    return true;
end
function Pick.active(owner) return Pick.req ~= nil and (owner == nil or Pick.req.owner == owner); end
-- put away: why 'cancel' (the caller's cancel runs), 'done' (done already ran), anything else (the owner went: nothing runs)
function Pick.close(why)
    local r = Pick.req;
    Pick.req, Pick.chosen, Pick.armed = nil, {}, nil;
    if (r == nil) then return; end
    flog(('closed (%s)'):format(tostring(why)));
    if (why == 'cancel' and r.cancel) then pcall(r.cancel); end
end
-- the owner's window went (its sheet starts clean): a request it made goes with it, and no answer is given
function Pick.drop(owner) if (Pick.req and (owner == nil or Pick.req.owner == owner)) then Pick.close('owner gone'); end end

-- the bags offered: the request's, those the player has, in the request's order
local function bags_offered()
    local have = {};
    for _, b in ipairs(G.bags()) do have[b.id] = b; end
    local out = {};
    for _, id in ipairs(Pick.req.bags) do if (have[id]) then out[#out + 1] = have[id]; end end
    return out;
end
local function count_chosen() return #Pick.chosen; end
local function find_chosen(k) for i, c in ipairs(Pick.chosen) do if (c.key == k) then return i, c; end end return nil; end
-- a choice still names what is in its slot (same item); a stack that shrank caps its count
local function settle()
    for i = #Pick.chosen, 1, -1 do
        local c = Pick.chosen[i];
        local now;
        for _, e in ipairs(G.bag_items(c.bag)) do if (e.slot == c.index) then now = e; break; end end
        if (now == nil or now.id ~= c.id or not Pick.reason(now)) then
            table.remove(Pick.chosen, i);
            flog(('a choice left its slot: %s (bag %d slot %d)'):format(tostring(c.name), c.bag, c.index));
        else
            c.max = math.max(1, now.count or 1);
            c.count = math.max(1, math.min(c.count, c.max));
        end
    end
end
-- the answer, in the order chosen
function Pick.result()
    local out = {};
    for _, c in ipairs(Pick.chosen) do out[#out + 1] = { bag = c.bag, index = c.index, id = c.id, count = c.count, name = c.name }; end
    return out;
end

local function toggle(e)
    local k = key_of(e);
    local i = find_chosen(k);
    if (i) then table.remove(Pick.chosen, i); Pick.flash = nil; K.haptic('light'); return; end
    local ok, why = Pick.reason(e);
    if (not ok) then Pick.flash = { text = why, at = G.now() }; K.haptic('warning'); return; end
    if (count_chosen() >= Pick.req.max) then Pick.flash = { text = ('%d at most'):format(Pick.req.max), at = G.now() }; K.haptic('warning'); return; end
    local n = math.max(1, e.count or 1);
    Pick.chosen[#Pick.chosen + 1] = { key = k, bag = e.bag, index = e.slot, id = e.id, name = e.name, count = n, max = n };
    Pick.flash = nil;   -- a choice made: the count again, not the last refusal
    K.haptic('light');
end

-- the list rows for the bag and filter shown: { e, ok, why }
local function rows_for(bag)
    local want = Bags and Bags.FILTERS and Bags.FILTERS[Pick.filter] and Bags.FILTERS[Pick.filter][2] or nil;
    local out = {};
    for _, e in ipairs(G.bag_items(bag)) do
        if (Bags == nil or Bags.matches(e, want)) then
            local ok, why = Pick.reason(e);
            out[#out + 1] = { e = e, ok = ok, why = why };
        end
    end
    return out;
end

-------------------------------------------------------------------------------- the page frame's protocol

function Pick.spec(ctx)
    local r = Pick.req;
    local spec = { id = 'pick', title = r and r.title or 'Choose items', back = (r == nil) and 'Menu' or r.back };   -- (no Back over a sheet: Close is Cancel)
    if (r == nil) then spec.state, spec.empty = 'empty', { glyph = 'bag', title = 'Nothing to choose for' }; return spec; end
    settle();
    local bags = bags_offered();
    if (#G.bags() == 0) then spec.state = 'loading'; return spec; end   -- (the game has not sent the inventory yet: never half a list)
    if (#bags == 0) then
        spec.state, spec.empty = 'empty', { glyph = 'bag', title = 'No bag to choose from', sub = 'This needs items in your Inventory.' };
        spec.actions = { { key = 'cancel', label = 'Cancel', style = 'gray' } };
        return spec;
    end
    spec.tabs, spec.tab = {}, Pick.filter;
    for i, f in ipairs((Bags and Bags.FILTERS) or { { 'All' } }) do spec.tabs[i] = f[1]; end
    local n = count_chosen();
    spec.actions = { { key = 'cancel', label = 'Cancel', style = 'gray' },
        { key = 'done', label = (n > 0) and (r.done_label and r.done_label(n) or ('Done (' .. n .. ')')) or 'Done', style = (n > 0) and 'filled' or 'gray' } };
    return spec;
end

-- the stepper (iOS's UIStepper): minus | plus, the count between it and the name; returns the new count
local function stepper(dl, z, x, y, w, h, n, max)
    local C, T = K.C, K.T;
    local sh = 32;
    local sy = y + (h - sh) * 0.5;
    local half = w * 0.5;
    K.rect(dl, x, sy, w, sh, C.fill, 8);
    K.line(dl, x + half, sy + 7, x + half, sy + sh - 7, C.sep, 1);
    local minus_ok, plus_ok = n > 1, n < max;
    local pm = K.hit(z, 'press', x, y, half, h) and minus_ok;
    local pp = K.hit(z, 'press', x + half, y, half, h) and plus_ok;
    if (pm) then K.rect_f(dl, x, sy, half, sh, C.fill2, 8, 80); end
    if (pp) then K.rect_f(dl, x + half, sy, half, sh, C.fill2, 8, 160); end
    K.line(dl, x + half * 0.5 - 6, sy + sh * 0.5, x + half * 0.5 + 6, sy + sh * 0.5, minus_ok and C.label or C.label3, 2);
    local px = x + half * 1.5;
    K.line(dl, px - 6, sy + sh * 0.5, px + 6, sy + sh * 0.5, plus_ok and C.label or C.label3, 2);
    K.line(dl, px, sy + sh * 0.5 - 6, px, sy + sh * 0.5 + 6, plus_ok and C.label or C.label3, 2);
    if (minus_ok and K.hit(z, 'tap', x, y, half, h)) then n = n - 1; K.haptic('light'); end
    if (plus_ok and K.hit(z, 'tap', x + half, y, half, h)) then n = n + 1; K.haptic('light'); end
    return n;
end

function Pick.draw(ctx, dl, pg)
    local C, T = K.C, K.T;
    local r = Pick.req;
    if (r == nil or Bags == nil) then return; end
    local x, y, w, h = pg.x, pg.y, pg.w, pg.h;
    local m = T.margin;
    Pick.seen = G.now();
    Pick.rows_drawn, Pick.steppers = {}, {};
    -- the bag chips (the allowed bags only; none when there is one)
    local bags = bags_offered();
    local cur;
    for _, b in ipairs(bags) do if (b.id == Pick.bag) then cur = b; end end
    if (cur == nil) then cur = bags[1]; Pick.bag = cur and cur.id; end
    local top = 0;
    if (#bags > 1) then
        local items, sel = {}, 1;
        for i, b in ipairs(bags) do items[i] = { label = b.name, count = b.count }; if (b == cur) then sel = i; end end
        local zc = K.zone('##fu_pick_chips', x, y, w, 38);
        local t = K.chips(dl, zc, K.scroll('fu_pick_chips'), x + m, y + 4, w - 2 * m, 30, items, sel);
        Pick.chips_rect = { x + m, y + 4, w - 2 * m, 30 };
        if (t and bags[t]) then Pick.bag = bags[t].id; cur = bags[t]; K.scroll_reset('fu_pick'); end
        top = 38;
    else Pick.chips_rect = nil; end
    -- the header: how many of how many, or why a tap was refused (2 s)
    local head = 26;
    local n = count_chosen();
    local fl = Pick.flash;
    local word, col = ('%d of %d chosen'):format(n, r.max), (n > 0) and C.tint or C.label2;
    if (fl and G.now() - fl.at < 2) then word, col = fl.text, C.orange; end
    K.text(dl, x + m + 4, K.vc(y + top, head, T.footnote), T.footnote, col, K.fit(word, T.footnote, w * 0.6), 'semibold');
    if (cur) then
        local fill = (cur.name .. '  ' .. cur.count .. ' / ' .. cur.max):upper();
        K.text_r(dl, x + w - m - 4, K.vc(y + top, head, T.footnote), T.footnote, C.label2, K.fit(fill, T.footnote, w * 0.38));
    end
    Pick.head = { word = word, n = n, max = r.max };
    top = top + head;
    -- the list
    local ly, lh = y + top, h - top;
    local list = cur and rows_for(cur.id) or {};
    local rh = Pick.ROW;
    local z = K.zone('##fu_pick_list', x, ly, w, lh);
    local s = K.scroll('fu_pick');
    local total = #list * rh + 12;
    local off = K.scroll_apply(s, z, 'y', total - lh);
    K.clip(dl, x, ly, w, lh);
    local cw = w - 2 * m;
    local tapped;
    for i, row in ipairs(list) do
        local e = row.e;
        local cy = ly - off + (i - 1) * rh;
        if (cy + rh > ly and cy < ly + lh) then
            local ci, c = find_chosen(key_of(e));
            local sub = (not row.ok) and row.why or nil;
            local step = c and r.qty and c.max > 1;
            Bags.item_row(dl, z, e, x + m, cy, cw, rh, { first = i == 1, last = i == #list, tick = row.ok and (ci ~= nil) or false,
                box = { x, ly, w, lh }, dim = not row.ok, sub = sub, sub_col = C.label3, trail_w = step and (Pick.STEP_W + 34) or nil });
            if (step) then
                local sx = x + m + cw - 8 - Pick.STEP_W;
                local cnt = tostring(c.count);
                K.text_r(dl, sx - 8, K.vc(cy, rh, T.sub), T.sub, C.label, cnt, 'semibold');
                local inside = cy + rh * 0.5 >= ly and cy + rh * 0.5 < ly + lh;
                local nn = stepper(dl, inside and z or { inert = true }, sx, cy, Pick.STEP_W, rh, c.count, c.max);
                if (nn ~= c.count) then c.count = nn; end
                Pick.steppers[#Pick.steppers + 1] = { sx, cy, Pick.STEP_W, rh, key = c.key, count = c.count, max = c.max };
            end
            if (cy >= ly and cy + rh <= ly + lh) then Pick.rows_drawn[#Pick.rows_drawn + 1] = { x + m, cy, cw, rh, e = e, ok = row.ok, why = row.why, chosen = ci ~= nil, step = step }; end
            -- the row's tap (not its stepper's): a row cut by the list's edge takes it only while its middle shows
            local tw = cw - (step and (Pick.STEP_W + 8) or 0);
            if (cy + rh * 0.5 >= ly and cy + rh * 0.5 < ly + lh and K.hit(z, 'tap', x + m, cy, tw, rh) and K.inside(z.tap, x, ly, w, lh)) then tapped = e; end
        end
    end
    if (#list == 0) then
        local want = Bags.FILTERS[Pick.filter];
        K.empty(dl, x, ly, w, lh, 'bag', 'Nothing here', ('No %s in %s'):format((Pick.filter == 1) and 'items' or (want[1]:lower() .. ' items'), cur and cur.name or 'this bag'));
    end
    K.unclip(dl);
    K.scrollbar(dl, x + w - 4, ly, lh, off, total);
    Pick.list_rect = { x, ly, w, lh };
    if (tapped) then toggle(tapped); end
end

-- the frame's taps: a tab, Cancel, Done, Close (Close is Cancel), Back (Cancel too: the caller's sheet is the parent)
function Pick.handle(ctx, pg)
    if (Pick.req == nil) then return (pg.close and 'close') or (pg.back and 'menu') or nil; end   -- (opened from the router with no request: Back to the Menu)
    if (pg.tab) then Pick.filter = pg.tab; K.scroll_reset('fu_pick'); end
    local act = pg.action;
    if (pg.back and Pick.req.back and ctx and ctx.pop_open) then Pick.close('cancel'); ctx.pop_open(Pick.req.back); return nil; end   -- (to the page that asked)
    if (pg.close or pg.back) then act = 'cancel'; end
    if (act == 'cancel') then Pick.close('cancel'); return 'close'; end
    if (act == 'done') then
        settle();
        if (count_chosen() == 0) then K.haptic('warning'); return nil; end
        local r, list = Pick.req, Pick.result();
        Pick.close('done');
        flog(('done: %d chosen for %s'):format(#list, tostring(r.owner)));
        K.haptic('medium');
        local ok, err = pcall(r.done, list);
        if (not ok) then flog('the caller failed: ' .. tostring(err):sub(1, 160)); end
        return 'close';
    end
    return nil;
end

-- the whole page placed by its host (an economy sheet's place): env as xi_ui_page's (W, H, m, top, foot, rect, material)
function Pick.draw_page(dl, env, ctx)
    local Page = require('xi_ui_page');
    ctx = ctx or {};
    local spec = Pick.spec(ctx);
    spec.rect = env.rect;
    if (spec.rect == nil) then
        local _, _, w = Page.rect(env, {});
        ctx.page_w = w;
    end
    local pg = Page.begin(dl, env, spec);
    if (pg.ready) then Pick.draw(ctx, dl, pg); end
    Page.finish(dl, pg);
    Pick.last = { rect = { pg.x0, pg.y0, pg.w0, pg.h0 }, body = { pg.x, pg.y, pg.w, pg.h }, spec = spec };
    return Pick.handle(ctx, pg), pg;
end

-------------------------------------------------------------------------------- the flows that use it (E3)
-- How the game is told what was chosen. Full UI never sends a packet: the host drives the game's own windows the way a
-- player does (typing lane, host/fu_offer.h):
--
--   xi.ui.offer_item(which, container, index, count, slot [, dry]) -> true | false, why
--       which 'trade' (the open player trade) or 'post' (the delivery box's send side, in front); slot the window's
--       empty slot (its item: the slot + 1 in the send box, the trade's own slot 1..8); the host picks the slot (the game
--       opens its item list), walks the list's cursor to the item (checking the list's place each step), Enter, the
--       number window if one comes, and stops at the trade window again or, for delivery, at the game's line for the
--       recipient's name (the iOS bar comes up for it, line mode). dry: nothing pressed, the plan back.
--   xi.ui.offer_state() -> stage, note   ('done', 'in' | 'name'; 'fail', why)
--
-- One item at a time: Pick.tick (each frame, fullui.lua) starts the next when the last is done. After each, what the
-- game took is checked against the trade's own record (0x025, xi_ui_econ): another item or count than chosen stops the
-- queue with a banner to put it right in the trade window (nothing is final until both sides press OK). Delivery waits
-- for the name and the send box again before its next item. Any refusal or failure is said once and stops the queue.
Pick.REASON = { trade = 'Not in this build yet', post = 'Not in this build yet' };
Pick.dry = false;          -- (Lua's dry run: each choice's plan logged and said, nothing pressed)
Pick.CHECK_S = 3;          -- the trade's record of a new item within this
Pick.NAME_S = 90;          -- delivery: the name typed and the send box back within this
Pick.FLOWS = {
    trade = function (env)
        local E = env and env.E;
        local T = E and E.trade;
        local mine = (T and E.side_list) and E.side_list(T.mine) or {};
        local used = 0;   -- (the trade's slots already holding an item: the game has eight)
        for _, it in ipairs(mine) do if (not it.gil) then used = used + 1; end end
        return { owner = 'trade', title = 'Add to trade', max = 8 - used, bags = { 0 }, qty = true,
            done_label = function (n) return ('Add ' .. n); end,
            eligible = function (e)
                if (e.ex) then return false, 'Ex: cannot be traded'; end
                return true;
            end };
    end,
    post = function (env)
        local E = env and env.E;
        local used = 0;
        if (E and E.post and E.post.boxes and E.post.boxes[2]) then for _ in pairs(E.post.boxes[2]) do used = used + 1; end end
        return { owner = 'post', title = 'Send an item', max = math.max(0, 8 - used), bags = { 0 }, qty = true,
            done_label = function (n) return ('Send ' .. n); end,
            eligible = function (e)
                if (e.ex) then return false, 'Ex: cannot be sent'; end
                return true;
            end };
    end,
};
-- can this flow hand items to the game in this build? ok, why
function Pick.can_offer(which)
    local ui = xi and xi.ui;
    if (not (ui and type(ui.offer_item) == 'function' and type(ui.offer_state) == 'function')) then return false, Pick.REASON[which] or 'Not in this build yet'; end
    if (which == 'post' and not (ui.line_mode or ui.text_line)) then return false, Pick.REASON.post; end   -- (C2: the recipient's name)
    return true, nil;
end

local function econ() local ok, E = pcall(require, 'xi_ui_econ'); return ok and type(E) == 'table' and E or nil; end
local function say(text, kind)
    local ok, Toast = pcall(require, 'xi_ui_toast');
    if (ok and Toast and Toast.push) then pcall(Toast.push, { kind = kind or 'info', who = 'Items', text = text, ttl = 5 }); end
end
-- the window's first empty slot, as offer_item takes it (nil: none). used: slots taken by this run already
function Pick.free_slot(which, E, used)
    used = used or {};
    if (which == 'trade') then
        local mine = (E and E.trade and E.trade.mine) or {};
        for s = 1, 8 do if (mine[s] == nil and not used[s]) then return s; end end
        return nil;
    end
    local out = (E and E.post and E.post.boxes and E.post.boxes[2]) or {};
    for s = 0, 7 do if (out[s] == nil and not used[s + 1]) then return s + 1; end end
    return nil;
end
-- what the trade's record holds now: { [id .. ':' .. count] = n }
local function trade_marks(E)
    local m = {};
    for _, it in pairs((E and E.trade and E.trade.mine) or {}) do
        if (it.id and it.id ~= 65535) then local k = it.id .. ':' .. (it.count or 1); m[k] = (m[k] or 0) + 1; end
    end
    return m;
end
local function stop(r, text, kind)
    Pick.run = nil;
    Pick.told = { which = r.which, text = text, at = G.now() };
    flog(('%s: stopped: %s'):format(r.which, text));
    if (text and text ~= '') then say(text, kind or 'warning'); end
    if (K.haptic) then K.haptic(kind == 'success' and 'success' or 'warning'); end
end

-- hand the choices over: queued, one at a time (Pick.tick). Returns how many are queued
function Pick.hand_over(which, list)
    if (Pick.run) then say('Still putting the last ones in'); return 0; end
    local q = {};
    for _, c in ipairs(list or {}) do q[#q + 1] = c; end
    if (#q == 0) then return 0; end
    Pick.run = { which = which, list = q, i = 1, used = {}, done = 0 };
    flog(('%s: %d to hand over%s'):format(which, #q, Pick.dry and ' (dry run)' or ''));
    Pick.tick();
    return #q;
end

-- each frame: the queue's next step
function Pick.tick()
    local r = Pick.run;
    if (not r) then return; end
    local ui = xi and xi.ui;
    if (not (ui and ui.offer_item and ui.offer_state)) then stop(r, 'This build cannot hand items over'); return; end
    local E = econ();
    local now = G.now();
    if (r.cur == nil) then
        local c = r.list[r.i];
        if (c == nil) then
            local n = r.done;
            Pick.run = nil;
            flog(('%s: all %d handed over'):format(r.which, n));
            if (n > 0 and not Pick.dry) then say(r.which == 'trade' and ('Added %d to the trade'):format(n) or ('%d ready to send'):format(n), 'success'); end
            return;
        end
        local slot = Pick.free_slot(r.which, E, r.used);
        if (slot == nil) then stop(r, ('No free slot for %s'):format(c.name or 'the item')); return; end
        local ok, res, why = pcall(ui.offer_item, r.which, c.bag, c.index, c.count, slot, Pick.dry or nil);
        if (not ok or res ~= true) then
            stop(r, ('%s was not added: %s'):format(c.name or 'An item', tostring(ok and why or res)));
            return;
        end
        if (Pick.dry) then
            flog(('%s: dry run: %s x%d -> %s'):format(r.which, tostring(c.name), c.count, tostring(why)));
            say(('%s x%d: %s'):format(c.name or '?', c.count, tostring(why)));
            r.i = r.i + 1;
            return;
        end
        r.used[slot] = true;
        r.cur = { c = c, slot = slot, at = now, marks = trade_marks(E) };
        flog(('%s: %s x%d into slot %d (bag %d slot %d)'):format(r.which, tostring(c.name), c.count, slot, c.bag, c.index));
        return;
    end
    local cur = r.cur;
    if (cur.checking) then   -- the game's record of what it took
        if (r.which == 'trade') then
            local m = trade_marks(E);
            local want = cur.c.id .. ':' .. cur.c.count;
            if ((m[want] or 0) > (cur.marks[want] or 0)) then
                r.done, r.cur, r.i = r.done + 1, nil, r.i + 1;
                flog(('trade: %s x%d checked in the trade'):format(tostring(cur.c.name), cur.c.count));
                return;
            end
            for k, n in pairs(m) do
                if (n > (cur.marks[k] or 0)) then
                    stop(r, ('The trade took something else than %s x%d: put it right in the trade window'):format(cur.c.name or '?', cur.c.count));
                    return;
                end
            end
            if (now - cur.checking > Pick.CHECK_S) then stop(r, ('%s: the trade shows nothing new yet. Check the trade window'):format(cur.c.name or '?')); end
            return;
        end
        -- delivery: the name typed (the game's line) and the send box in front again
        local F = package.loaded['xi_ui_float'];
        local front = F and F.front or '';
        local out = (E and E.post and E.post.boxes and E.post.boxes[2]) or {};
        local s = out[cur.slot - 1];
        if (front == 'post' and s and s.id == cur.c.id) then
            r.done, r.cur, r.i = r.done + 1, nil, r.i + 1;
            flog(('post: %s x%d in the send box'):format(tostring(cur.c.name), s.count or 0));
            return;
        end
        if (now - cur.checking > Pick.NAME_S) then stop(r, ('%s: waiting for the name timed out'):format(cur.c.name or '?')); end
        return;
    end
    local okS, st, note = pcall(ui.offer_state);
    if (not okS) then stop(r, 'The hand-over stopped'); return; end
    if (st == 'done') then
        cur.checking = now;
        if (note == 'name') then say(('Who gets the %s? Type the name, then Done'):format(cur.c.name or 'item')); end
        return;
    end
    if (st == 'fail') then stop(r, ('%s was not added: %s'):format(cur.c.name or 'An item', tostring(note))); return; end
    if (st == 'idle') then stop(r, 'The hand-over did not start'); return; end
end

-- the flow's button on its sheet (one call at the call site): live, it opens the picker for that flow; greyed, it
-- says why under its label and a tap only says so again (a warning tap). Returns true when it opened the picker.
function Pick.offer_button(dl, z, x, y, w, h, label, which, env)
    local C = K.C;
    local can, why = Pick.can_offer(which);
    Pick.buttons = Pick.buttons or {};
    Pick.buttons[which] = { x, y, w, h, live = can, why = why, label = label };
    if (can) then
        if (K.button(dl, z, x, y, w, h, label, 'gray', 14)) then
            local make = Pick.FLOWS[which];
            local req = make and make(env) or nil;
            if (req and (req.max or 1) < 1) then K.haptic('warning'); flog(which .. ': full, nothing more fits'); return false; end
            if (req) then
                req.done = function (list) Pick.hand_over(which, list); end;
                return Pick.open(req);
            end
        end
        return false;
    end
    -- greyed: the label and its reason on two lines, the fill flat, no press state
    K.rect(dl, x, y, w, h, K.fade(C.fill, 0.6), h * 0.5);
    local ls, rs = 14, 10.5;
    local ty = y + (h - ls - rs - 2) * 0.5;
    K.text_c(dl, x, ty, w, ls, C.label3, K.fit(label, ls, w - 12, 'semibold'), 'semibold');
    K.text_c(dl, x, ty + ls + 2, w, rs, C.label3, K.fit(why or '', rs, w - 12));
    if (K.hit(z, 'tap', x, y, w, h)) then K.haptic('warning'); flog(('%s: %s is greyed (%s)'):format(which, label, tostring(why))); end
    return false;
end

-- the request is the owner's window's: drawn last more than AWAY s ago, it went with that window (no answer given)
Pick.AWAY = 0.6;
local active0 = Pick.active;
function Pick.active(owner)
    if (Pick.req and Pick.seen and G.now() - Pick.seen > Pick.AWAY) then Pick.close('its window went'); end
    return active0(owner);
end

return Pick;
