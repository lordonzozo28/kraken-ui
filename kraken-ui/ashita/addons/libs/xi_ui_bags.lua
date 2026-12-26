--[[
  xi_ui_bags -- Full UI's Items page (addons/libs/xi_ui_bags.lua): the game's own Items window, one for one.
    Header: the bag's fill (n / max), the gil, Sort, Select. A row of bag chips (Inventory, Satchel, Sack, Case,
    Wardrobes 1-8, Safe, Safe 2, Storage, Locker, Temporary: the ones the player has) with counts, the Treasure pool
    first while it has items; the filters All / Usable / Gear / Crystals / Other (the page frame's tabs when it frames
    us, else a capsule on the chips' row).
    The items as a list (two columns on the inner screen): icon, name, count, E for equipped, and Rare / Ex / Augmented
    as small drawn icons (Bags.flag_icon: a star, a barred ring, a sparkle), never letter pills.
    Tap an item: its record in the body - picture, name, kind, count, bag, the flags with their words, level / jobs /
    charges / recast / stack where the data has them, the description - and every action the game's window offers:
      Use     /item "Name" <me>|<t>            Equip   /equip slot "Name"
      Trade   only with a trade target: an NPC /item "Name" <t>, a player /trade <t> (the game's trade window)
      Drop    (r17j-items) asked first ("Drop Crab Meat x3?", a second tap), then the client's own Drop packet (0x028)
      Sort    (the header) the client's own Sort packet (0x03A) for the bag shown, offered when it has part stacks
      Move    the bags it can go to now, a tap one: the client's own Move packet (0x029)
    Drop, Sort and Move are xi_ui_itempkt's (Onzozo's yes: each exactly what the game's Items window does at that moment;
    one packet a tap, checked against memory right before it). Everything else is a chat command of the game's (G.cmd);
    the menu driver (xi_ui_drive, off by default) only opens the game's own windows, with xi.ui.menu_open / press / pick. What is not known from the code (window names, item numbers, the list's order) is a
    BEST GUESS in Bags.GAME, listed in docs/fullui-capture-list.md; every step that does not see what it expects
    escapes back out and logs once (never a blind Yes).
    Treasure: the pool's items with the best lot so far, and a button that opens the game's own treasure window.
    The peek (ctx.peek: the band at its own height): the current bag's list alone, no chips or filter.

    The page frame (xi_ui_page): Bags.spec(ctx, w) is the frame's spec (title, back, tabs, the selected item's actions,
    state); Bags.draw(ctx, dl, pg) is the body in the frame (Bags.draw(ctx, w, h): the body at the cursor, as before);
    Bags.handle(ctx, pg) takes the frame's taps ('menu' / 'close' / nil); Bags.on_page for a framer that keeps Back;
    Bags.draw_page(dl, env, ctx) does it all. A host that never asks for the spec gets a body that carries its own
    filter, Back row and action row. No title bar or close button is drawn here.

    local Bags = require('xi_ui_bags')
    Bags.draw(ctx, w, h);  Bags.show_treasure();  Bags.step(now) (the driver: also on d3d_present by itself)
--]]

local imgui = require('imgui');
local K = require('xi_ui_ios');
local G = require('xi_ui_game');

local Bags = {};
local IP = require('xi_ui_itempkt');
-- (r17o) the item's own text (augments, who wears it) and the compare card
local okI, Info = pcall(require, 'xi_item_info');
if (not okI) then Info = nil; end
local okC, Cmp = pcall(require, 'xi_ui_compare');
if (not okC) then Cmp = nil; end
Bags.compare = nil;    -- (r17o) 'bag:slot' of the record whose compare card is up
Bags.IP = IP;
Bags.move_pick = nil;  -- (r17j-items) Move tapped: 'bag:slot' of the item whose destinations show
-- (step B) a description as the game breaks it: its own lines kept, each wrapped to the width
function Bags.wrap(s, size, w)
    local out = {};
    s = tostring(s or ''):gsub('\r\n', '\n'):gsub('\r', '\n');
    for para in (s .. '\n'):gmatch('(.-)\n') do
        if (para:match('%S')) then for _, l in ipairs(K.wrap(para, size, w)) do out[#out + 1] = l; end end
    end
    if (#out == 0) then out[1] = ''; end
    return out;
end
Bags.sel = 0;          -- a bag id, or 'treasure'
Bags.filter = 1;
Bags.detail = nil;     -- the item whose sheet is up

local FILTERS = { { 'All', nil }, { 'Usable', 'use' }, { 'Gear', 'gear' }, { 'Crystals', 'crystal' }, { 'Other', 'other' } };
Bags.FILTERS = FILTERS;
-- (r17f1) a filter's test: Usable takes enchanted gear too (a Warp Ring: used while worn)
function Bags.matches(e, want) return want == nil or e.kind == want or (want == 'use' and e.usable == true); end
-- (r17f1) the action menu's Items (the game's own was its usable list): Bags on Inventory with Usable shown
function Bags.show_usable() Bags.filter = 2; Bags.detail = nil; end
local KIND_NAME = { use = 'Usable item', gear = 'Equipment', crystal = 'Crystal', other = 'Item' };

function Bags.show_treasure() Bags.sel = 'treasure'; Bags.detail = nil; end

local function fmt_int(n)
    local s = tostring(math.floor(n or 0));
    local out = s:reverse():gsub('(%d%d%d)', '%1,'):reverse();
    return (out:gsub('^,', ''));
end

-- an item's picture (the game's icon); false when the host has none (then nothing is drawn)
local function icon(dl, id, x, y, s)
    local ref = G.item_icon(id);
    if (ref == nil) then return false; end
    return K.image(dl, ref, x, y, s, s);
end

-- the item's flags as small drawn icons (never letter pills): Rare a star (orange), Ex a barred ring (red: it does not
-- change hands), Augmented a sparkle (teal); the conventions' colours as theme tokens (K.C follows the theme).
-- Bags.pills: what the last call drew ({ x, y, w, h, flag, colour }, the checks)
Bags.FLAG_KEY = { Rare = 'orange', Ex = 'red', Aug = 'teal' };
Bags.FLAG_WORD = { Rare = 'Rare', Ex = 'Ex', Aug = 'Augmented' };
function Bags.flags(e) local t = {}; if (e.rare) then t[#t + 1] = 'Rare'; end if (e.ex) then t[#t + 1] = 'Ex'; end if (e.aug) then t[#t + 1] = 'Aug'; end return t; end
function Bags.flag_icon(dl, f, cx, cy, s, col)
    if (f == 'Rare') then K.glyph(dl, 'star', cx, cy, s * 1.45, col, 1.3);
    elseif (f == 'Ex') then
        K.circle(dl, cx, cy, s * 0.42, col, false, 1.4);
        K.line(dl, cx - s * 0.29, cy + s * 0.29, cx + s * 0.29, cy - s * 0.29, col, 1.4);
    else K.glyph(dl, 'sparkle', cx, cy, s * 1.5, col, 1.3); end
end
-- in a row: the icons alone, right to left from rx; returns the width used
local function draw_flags(dl, e, rx, cy, size)
    local used = 0;
    local fl = Bags.flags(e);
    local drawn = {};
    -- (12-11l, Onzozo's mark: the red circle-slash alone read as nothing) each flag a small worded tag: Rare, Ex, Aug
    local ts = size;
    for i = #fl, 1, -1 do
        local f = fl[i];
        local c = K.C[Bags.FLAG_KEY[f]];
        local tw = K.tw(f, ts, 'bold') + 8;
        local th = ts + 5;
        local x = rx - used - tw;
        K.stroke(dl, x, cy - th * 0.5, tw, th, c, th * 0.5, 1.2);
        K.text_c(dl, x, cy - ts * 0.5 - 1, tw, ts, c, f, 'bold');
        drawn[#drawn + 1] = { x, cy - th * 0.5, tw, th, f, c };
        used = used + tw + 3;
    end
    Bags.pills = drawn;
    return used;
end
Bags.draw_flags = draw_flags;
-- in the record: each icon with its word, left to right from x; returns the width used
local function draw_flags_words(dl, e, x, cy, size)
    local used = 0;
    local drawn = {};
    local s = size + 2;
    for _, f in ipairs(Bags.flags(e)) do
        local c = K.C[Bags.FLAG_KEY[f]];
        local word = Bags.FLAG_WORD[f];
        Bags.flag_icon(dl, f, x + used + s * 0.5, cy, s, c);
        K.text(dl, x + used + s + 3, cy - size * 0.5 - 1, size, c, word, 'semibold');
        local w = s + 3 + K.tw(word, size, 'semibold');
        drawn[#drawn + 1] = { x + used, cy - s * 0.5, w, s, f, c };
        used = used + w + 12;
    end
    Bags.pills = drawn;
    return used;
end
Bags.selecting = false;   -- (round 14) many at once: ticks on the rows, a bar at the foot
Bags.picked = {};
Bags.queue = {};

local function bag_name(id) for _, b in ipairs(G.BAGS) do if (b.id == id) then return b.name; end end return 'a bag'; end
local function item_key(e) return e.bag .. ':' .. e.slot; end
local function item_desc(e)
    if (Info) then return table.concat(Info.desc(e.it), '\n'); end   -- (r17o) the game's text as UTF-8, its own line breaks
    return e.it and e.it.Description and (e.it.Description[1] or e.it.Description[0]) or '';
end
-- (r17o) the item's augments from its own extra bytes (nil: none)
function Bags.augments(e)
    if (Info == nil or e == nil or e.kind ~= 'gear') then return nil; end
    local x = Cmp and Cmp.extra_at(e.bag, e.slot);
    return Info.augments(e.it, x);
end
-- (r17o) what the item would replace: the piece worn in its first slot (nil: none, or not gear)
function Bags.compare_pair(e)
    if (Cmp == nil or e == nil or e.kind ~= 'gear') then return nil; end
    local slots = tonumber(e.it and e.it.Slots) or 0;
    local slot;
    for b = 0, 15 do if (math.floor(slots / (2 ^ b)) % 2 == 1) then slot = b; break; end end
    if (slot == nil) then return nil; end
    local wl = { [0] = 'Main', 'Sub', 'Range', 'Ammo', 'Head', 'Body', 'Hands', 'Legs', 'Feet', 'Neck', 'Waist', 'Ear', 'Ear', 'Ring', 'Ring', 'Back' };
    local a = Cmp.entry(e.id, e.it, Cmp.extra_at(e.bag, e.slot), { name = e.name, where = wl[slot] .. '  \194\183  ' .. bag_name(e.bag) });
    local w = G.worn(slot);
    local b = (w and not (w.bag == e.bag and w.slot == e.slot)) and Cmp.entry(w.id, w.it, Cmp.extra_at(w.bag, w.slot), { name = w.name }) or nil;
    return a, b, slot, w;
end

Bags.confirm = nil;    -- Drop asked: { key = 'bag:slot', at }
Bags.notice = nil;     -- the last driven action's outcome: { text, ok, at }
-- (r17i, Onzozo: he tapped Land Crab Meat on our Items page "and it attempted to eat it") a tap on a row selects it and
-- shows its actions, nothing more. With Drop greyed for the hint, the record's action bar held Use alone, one wide
-- filled button across the page's foot where the list's lower rows had been: a second tap there (or the same touch
-- landing late) ate the item. So: the record's actions take no tap for TAP_GUARD seconds after it opened, and Use asks
-- twice - the first tap arms it (its label "Sure?"), a second within USE_ARM seconds uses it.
Bags.TAP_GUARD = 0.45;
Bags.USE_ARM = 3;
Bags.use_arm = nil;    -- { key = 'bag:slot', at } Use armed for that item
Bags.detail_at = nil;  -- when the record opened (the guard)
local function open_detail(ctx, e)
    Bags.detail, Bags.confirm, Bags.use_arm, Bags.compare, Bags.reading = e, nil, nil, nil, nil;
    Bags.detail_at = G.now();
    if (ctx.expand) then ctx.expand(true, true); end
end
local function close_detail(ctx)
    Bags.detail, Bags.confirm, Bags.use_arm, Bags.compare, Bags.reading = nil, nil, nil, nil, nil;
    if (ctx.collapse_auto) then ctx.collapse_auto(); end
end

-------------------------------------------------------------------------------- what the game shows of an item

-- the item's own lines under its name, where the data has them: level / item level / jobs (gear), charges, recast,
-- use time, stack size. Read from the resource under pcall (a field a build lacks is skipped).
function Bags.facts(e)
    local r, out = e.it, {};
    if (r == nil) then return out; end
    local function n(k) local ok, v = pcall(function () return r[k]; end); return ok and tonumber(v) or 0; end
    if (e.kind == 'gear') then
        local parts = {};
        if (n('Level') > 0) then parts[#parts + 1] = 'Lv ' .. n('Level'); end
        if (n('ItemLevel') > 0) then parts[#parts + 1] = 'Item Lv ' .. n('ItemLevel'); end
        local jobs, names = n('Jobs'), {};
        for j = 1, #G.JOBS do if (math.floor(jobs / (2 ^ j)) % 2 == 1) then names[#names + 1] = G.JOBS[j]; end end
        if (#names >= #G.JOBS) then parts[#parts + 1] = 'All jobs';
        elseif (#names > 0) then parts[#parts + 1] = table.concat(names, ' '); end
        if (#parts > 0) then out[#out + 1] = table.concat(parts, ' \194\183 '); end
        if (Info and Cmp) then   -- (r17o) the main job and level now: who cannot wear it, and why
            local okw, why = Info.wear(r, Cmp.me());
            if (not okw) then out[#out + 1] = "Can't wear: " .. tostring(why); end
        end
    end
    local parts = {};
    local max = n('MaxCharges');
    if (max > 0) then
        -- the charges left: the item's own extra bytes (an enchanted item: byte 1 is 1, byte 2 the charges), if read
        local left;
        pcall(function ()
            local it = AshitaCore:GetMemoryManager():GetInventory():GetContainerItem(e.bag, e.slot);
            local x = it and it.Extra;
            local b0 = (type(x) == 'string') and x:byte(1) or (x ~= nil and tonumber(x[0])) or nil;
            local b1 = (type(x) == 'string') and x:byte(2) or (x ~= nil and tonumber(x[1])) or nil;
            if (b0 == 1 and b1 ~= nil and b1 <= max) then left = b1; end
        end);
        parts[#parts + 1] = left and ('Charges ' .. left .. ' / ' .. max) or ('Charges ' .. max);
    end
    if (n('RecastDelay') > 0) then parts[#parts + 1] = 'Recast ' .. G.fmt_secs(n('RecastDelay')); end
    if (n('CastTime') > 0 and (e.kind == 'use' or max > 0)) then parts[#parts + 1] = 'Use time ' .. n('CastTime') .. ' s'; end
    if (n('StackSize') > 1) then parts[#parts + 1] = 'Stacks to ' .. n('StackSize'); end
    if (#parts > 0) then out[#out + 1] = table.concat(parts, ' \194\183 '); end
    return out;
end

-- whom an item could be traded to: the target when it is an NPC or another player (nil: no Trade offered)
function Bags.trade_target()
    local idx = G.target();
    local t = ((idx or 0) > 0) and G.entity(idx) or nil;
    if (t and (t.kind == 'npc' or t.kind == 'pc' or t.kind == 'party')) then return t; end
    return nil;
end

-------------------------------------------------------------------------------- the game's own Items window, driven

-- BEST GUESS (docs/fullui-capture-list.md, rows I1-I4: one live visit each confirms or corrects these). Known from
-- host/fullui_names.inc: iuse = { 1 Use, 2 Drop }, itmsortw = { Auto, Manual, Switch }, sortyn = { Yes, No }.
-- Guessed: that the sort menu opens by its name over the Items window; that the list opens with its cursor on the
-- first item and holds the bag's filled slots in slot order (so 'down' n - 1 times reaches item n); that the drop's
-- question is a window with a Yes row whose question text names the item. Every guess is checked as far as the game
-- lets us see (the window in front, its captions, its question) and a mismatch escapes back out.
Bags.GAME = { list = 'inventor', sub = 'iuse', drop_item = 2, sort = 'itmsortw', sort_item = 1, sort_ask = 'sortyn',
    wait = 2.0, key_gap = 0.18, limit = 16, hold = 15, holds = { 'inventor', 'iuse', 'itmsortw', 'sortyn', 'menuwind' } };
-- (r17g, after a native fault on the phone: xi.ui.menu_open of "inventor", cold, twice) the Items window is never opened
-- by name. (fullui-driver) The menu driver (xi_ui_drive) reaches it as a player does: the pad's Main Menu, then Items;
-- the sort menu the same way, from the Items window (its options button). Bags.DRIVES: nil follows the driver (on where
-- the host can press the pad: xi.ui.pad), false forces the hint, true forces it on.
local okDr, Drive = pcall(require, 'xi_ui_drive');
if (not okDr) then Drive = nil; end
Bags.Drive = Drive;
Bags.DRIVES = nil;
function Bags.drives()
    if (Bags.DRIVES ~= nil) then return Bags.DRIVES; end
    return Drive ~= nil and Drive.available();
end
function Bags.game_only() return not Bags.drives() and xi ~= nil and xi.ui ~= nil and xi.ui.menu_open ~= nil; end
-- (r17h) the windows an Items drive opens itself (the main menu on the way, the Items window, its item menu, the sort
-- menu and its question): the only ones it may press Escape on
function Bags.own_window(front)
    if (front == 'menuwind') then return true; end
    for _, n in ipairs(Bags.GAME.holds) do if (front == n) then return true; end end
    return false;
end
Bags.drive = nil;      -- { kind = 'drop' | 'sort', e, name, st, t, t0, pos, sent, next, ok, why }
local GAME = Bags.GAME;
local logged = {};
local function flog(s)
    if (logged[s]) then return; end   -- (once per event, never per frame)
    logged[s] = true;
    if (Bags.flog) then pcall(Bags.flog, s); elseif (xi and xi.log) then pcall(xi.log, '[fullui bags] ' .. s); end
end
local function ui(fn, ...)
    local f = xi and xi.ui and xi.ui[fn];
    if (f == nil) then return nil; end
    local ok, r = pcall(f, ...);
    if (ok) then return r; end
    return nil;
end
-- the game's window in front: its short name ('' none), its rows, its question
local function front_items()
    local t = ui('items');
    if (type(t) ~= 'table') then return '', {}, ''; end
    local name = tostring(t.name or ''):gsub('^menu%s+', ''):gsub('%s+$', '');
    -- (the host's shape: the rows are the table's array part; the review build read t.rows, which the host never gives,
    -- so every pick was blind)
    local rows = {};
    for i, r in ipairs(t) do rows[i] = r; end
    if (#rows == 0 and type(t.rows) == 'table') then rows = t.rows; end
    return name, rows, tostring(t.question or '');
end
-- can the game's Items window be driven here? In the floating layout the host closes that window for our page
-- (modern.c FU_REPLACE), so it needs the host's hold (xi.ui.hold(name, seconds): not replaced meanwhile; a host ask)
-- (r17g-map2) the game's Items window opened cold (xi.ui.menu_open('inventor')) faults the game: its setup reads a
-- pointer only the main menu fills. The driver below opens it that way, so it stays off until it reaches the window
-- as a player does (the main menu driven to Items). Not a switch to flip: Bags.DRIVES alone must not bring it back.
-- (r17h) the menu driver (xi_ui_drive, /fullui drive on) is that way; COLD_OPEN stays false: nothing opens it by name.
Bags.COLD_OPEN = false;
function Bags.can_drive()
    if (not Bags.drives()) then return false, Bags.HINT; end
    if (not (xi and xi.ui and xi.ui.press and xi.ui.pick and xi.ui.items and Drive)) then
        return false, 'This build cannot drive the game\'s Items window.';
    end
    local floating = false;
    if (xi.panel and xi.panel.floating) then local ok, v = pcall(xi.panel.floating); floating = ok and v == true; end
    if (floating and not xi.ui.hold) then return false, 'Drop, Sort and Move need the game\'s own Items window, which this build cannot hold open yet.'; end
    return true;
end
-- every name the game's question may use for the item (the short name, the log names), lower case
-- (review) does the game's question name this item, as a whole name? "potion" is not named by "hi-potion", by
-- "potions" nor by "potion +1" (a blind Yes on a neighbour's row drops the wrong thing for good).
function Bags.names_item(q, nm)
    if (q == nil or nm == nil or nm == '') then return false; end
    local from = 1;
    while (true) do
        local a, b = q:find(nm, from, true);
        if (a == nil) then return false; end
        local pre, post = q:sub(a - 1, a - 1), q:sub(b + 1);
        if (not pre:find("[%w%-']") and not post:find("^[%w%-']") and not post:find('^ ?%+%d')) then return true; end
        from = a + 1;
    end
end
local function item_names(e)
    local out, seen = {}, {};
    local function add(s) s = (type(s) == 'string') and s:lower() or ''; if (#s >= 3 and not seen[s]) then seen[s] = true; out[#out + 1] = s; end end
    add(e.name);
    for _, k in ipairs({ 'Name', 'LogNameSingular', 'LogNamePlural' }) do
        pcall(function () local v = e.it[k]; if (type(v) == 'string') then add(v); else add(v[1]); add(v[0]); add(v[2]); end end);
    end
    return out;
end
-- BEST GUESS: the item's place in the game's list (1 the first): its rank among the bag's filled slots
local function list_pos(e)
    for i, x in ipairs(G.bag_items(e.bag)) do if (x.slot == e.slot and x.id == e.id) then return i; end end
    return nil;
end
-- every hold given back (a hold left behind would keep the game's window from our page)
local function release()
    if (Drive and Drive.busy()) then Drive.stop('the Items drive ended'); end
    for _, n in ipairs(GAME.holds) do ui('hold', n, 0); end
    if (Drive) then Drive.release(); end
end
Bags.release = release;
local function finish(d, now)
    Bags.drive = nil;
    release();
    if (d.beta and Drive and Drive.once_end) then Drive.once_end(); flog(('drop %s (beta, once): %s; the menu driver off again'):format(d.name, d.ok and 'done' or tostring(d.why))); end
    local what = (d.kind == 'sort') and { 'Sorted ' .. d.name, 'Not sorted: ' } or { 'Dropped ' .. d.name, 'Nothing dropped: ' };
    Bags.notice = { text = d.ok and what[1] or (what[2] .. tostring(d.why or 'stopped')), ok = d.ok == true, at = now };
    if (d.ok and d.kind == 'drop' and Bags.detail and item_key(Bags.detail) == item_key(d.e)) then Bags.detail, Bags.confirm = nil, nil; end
    K.haptic(d.ok and 'medium' or 'light');
end
function Bags.drive_start(kind, e, opts)
    if (Bags.drive) then return false; end
    local now = G.now();
    local can, why = Bags.can_drive();
    local d = { kind = kind, e = e, name = e.name or '?', st = 'open', t = now, t0 = now, beta = opts and opts.beta or nil };
    if (can and kind == 'drop') then
        d.pos, d.names = list_pos(e), item_names(e);
        if (d.pos == nil) then can, why = false, 'the item is no longer there'; end
    end
    if (can) then
        -- the hold must be the host's own yes (a refusal: nothing is opened, nothing is pressed)
        local floating = false;
        if (xi.panel and xi.panel.floating) then local ok, v = pcall(xi.panel.floating); floating = ok and v == true; end
        -- (fullui-driver) through the game's own menus: the main menu, then Items (held: never replaced by our page)
        local okO, started, dwhy = pcall(Drive.open, GAME.list, { hold = true, label = 'Items' });
        if (not (okO and started)) then can, why = false, (okO and dwhy) or 'the menu driver failed'; end
        local _ = floating;
    end
    if (not can) then
        d.ok, d.why = false, why;
        flog(('%s %s: not started (%s)'):format(kind, d.name, tostring(why)));
        finish(d, now);
        return false;
    end
    Bags.drive = d;
    return true;
end
function Bags.drive_stop()
    local d = Bags.drive;
    if (d and d.st ~= 'close') then d.ok, d.why, d.st, d.t, d.esc, d.next = false, 'stopped', 'close', G.now(), 0, G.now(); end
end
function Bags.driving() return Bags.drive ~= nil; end
-- one step (each frame while a drive runs): waits for the window it expects, acts once, moves on; anything else
-- within GAME.wait seconds fails, and a failure presses the game's Escape until nothing of the game's is in front
function Bags.step(now)
    local d = Bags.drive;
    if (d == nil) then return; end
    now = now or G.now();
    local front, rows, q = front_items();
    local age = now - d.t;
    local function go(st) d.st, d.t = st, now; end
    local function fail(why)
        d.ok, d.why = false, why;
        flog(('%s %s failed at %s: %s (in front: %s, %d items, question "%s")'):format(d.kind, d.name, d.st, why, (front ~= '') and front or 'nothing', #rows, q));
        go('close'); d.esc, d.next = 0, now;
    end
    local function row_by(cap)
        for _, r in ipairs(rows) do if (tostring(r.cap or ''):lower() == cap) then return r.item; end end
        return nil;
    end
    local function has_caps() for _, r in ipairs(rows) do if (tostring(r.cap or '') ~= '') then return true; end end return false; end
    -- (r17h) stopped with the game's window showing (no Escape): the player's finger on the controls, or a window that
    -- is not this drive's in front (a trade request, an NPC, a zone change)
    local function halt(why)
        d.ok, d.why = false, why;
        flog(('%s %s stopped at %s: %s (in front: %s)'):format(d.kind, d.name, d.st, why, (front ~= '') and front or 'nothing'));
        finish(d, now);
    end
    if (d.st ~= 'close' and d.st ~= 'open' and (tonumber(ui('fingers')) or 0) > 0) then halt('your finger on the controls'); return; end
    if (d.st ~= 'close' and d.st ~= 'open' and d.st ~= 'ask' and front ~= '' and not Bags.own_window(front)) then halt('another window came up'); return; end
    if (d.st ~= 'close' and now - d.t0 > GAME.limit) then fail('it took too long'); return; end
    -- the hard end: whatever state it is in, it is over (the holds given back, our page again)
    if (now - d.t0 > GAME.limit + 4) then
        d.ok, d.why = (d.ok == true and d.st == 'close'), d.why or 'it took too long';
        flog(('%s %s: ended at the hard deadline in %s'):format(d.kind, d.name, d.st));
        finish(d, now);
        return;
    end
    if (d.st == 'open') then
        -- (fullui-driver) the menu driver walks there; its own failure is this drive's
        if (Drive and Drive.busy()) then d.t = now;
        elseif (front == GAME.list) then
            if (d.kind == 'sort') then
                local okO, started, dwhy = pcall(Drive.open, GAME.sort, { hold = true, label = 'Sort' });
                if (okO and started) then go('sortw'); else fail('the sort menu: ' .. tostring(okO and dwhy or 'the menu driver failed')); end
            else d.sent, d.next = 0, now + 0.3; go('move'); end
        elseif (Drive and Drive.last and Drive.last.ok == false and Drive.last.target == GAME.list) then fail('the game\'s menu: ' .. tostring(Drive.last.why));
        elseif (age > GAME.wait) then fail('the game\'s Items window did not open'); end
    elseif (d.st == 'move') then
        if (front ~= GAME.list) then fail('the game\'s Items window closed');
        elseif (now >= d.next) then
            if (d.sent < d.pos - 1) then ui('press', 'down'); d.sent, d.next = d.sent + 1, now + GAME.key_gap;
            else
                -- the row under the game's cursor, when the host can read it (xi.ui.model): it must be this item
                local m = ui('model');
                local w1 = type(m) == 'table' and (m[1] or (m.items and m)) or nil;
                local cur;
                for _, it in ipairs(w1 and w1.items or {}) do if (it.cursor and type(it.text) == 'string' and it.text ~= '' and not it.text:find('\239\191\189', 1, true)) then cur = it.text:lower(); end end
                local match = cur == nil;
                for _, nm in ipairs(d.names or {}) do if (cur and Bags.names_item(cur, nm)) then match = true; end end   -- (review: a whole name)
                if (not match) then fail('the game\'s cursor is on another item');
                else ui('press', 'enter'); go('sub'); end
            end
        end
    elseif (d.st == 'sub') then
        if (front == GAME.sub) then
            local it = row_by('drop');
            if (it == nil) then fail(has_caps() and 'the game offers no Drop for it' or 'the item\'s menu could not be read');
            else ui('pick', it); go('ask'); end
        elseif (age > GAME.wait) then fail('the item\'s menu did not open'); end
    elseif (d.st == 'ask') then
        local yes = row_by('yes');
        if (yes ~= nil and front ~= '' and front ~= GAME.sub and front ~= GAME.list) then
            -- Yes only when the game's own question names this item (never a blind Yes)
            local ql, named = q:lower(), false;
            for _, nm in ipairs(d.names or {}) do if (Bags.names_item(ql, nm)) then named = true; end end   -- (review: a whole name, never a neighbour's)
            if (#rows > 3) then fail('the game\'s question was not a yes or no');
            elseif (named) then ui('pick', yes); d.ok = true; go('after');
            elseif (q == '') then halt('the game\'s question could not be read');   -- (r17h) a mismatch: never Yes, never Escape
            else halt('the game asked about something else'); end
        elseif (age > GAME.wait) then fail('the game did not ask'); end
    elseif (d.st == 'sortw') then
        if (Drive and Drive.busy()) then d.t = now;
        elseif (front == GAME.sort) then
            local it = row_by('auto');
            if (it == nil) then fail('the sort menu could not be read'); else ui('pick', it); go('sortask'); end
        elseif (age > GAME.wait) then fail('the game\'s sort menu did not open'); end
    elseif (d.st == 'sortask') then
        if (front == GAME.sort_ask) then
            local it = row_by('yes');
            if (it == nil) then fail('the sort\'s question could not be read'); else ui('pick', it); d.ok = true; go('after'); end
        elseif (front == GAME.list and age > 0.5) then d.ok = true; go('after');   -- (sorted without a question)
        elseif (age > GAME.wait) then fail('the sort did not start'); end
    elseif (d.st == 'after') then
        if (age > 0.5) then d.esc, d.next = 0, now; go('close'); end
    elseif (d.st == 'close') then
        if (front == '' and age > 0.2) then finish(d, now);
        elseif (front ~= '' and not Bags.own_window(front)) then finish(d, now);   -- (r17h) Escape only on this drive's own windows
        elseif (front ~= '' and now >= d.next) then
            if (d.esc >= 6) then flog(('%s %s: %s still in front after 6 Escapes'):format(d.kind, d.name, front)); finish(d, now);
            else ui('press', 'escape'); d.esc, d.next = d.esc + 1, now + 0.35; end
        end
    end
end
-- the driver runs by itself (the page is not drawn while the game's window is in front)
if (ashita and ashita.events and ashita.events.register) then
    pcall(ashita.events.register, 'd3d_present', 'fullui_bags_drive', function ()
        if (Bags.drive == nil) then return; end
        local ok, err = pcall(Bags.step);
        if (not ok and Bags.drive) then   -- (an error in a step: the drive is over, never a stuck one that errors each frame)
            local d = Bags.drive;
            d.ok, d.why = false, 'an error in the driver';
            flog('drive error: ' .. tostring(err));
            pcall(ui, 'press', 'escape');
            pcall(finish, d, G.now());
            Bags.drive = nil;
        end
    end);
end
-- what the driver is doing, or what it just did (5 s): text, colour key, driving
function Bags.status()
    local it, iok = IP.status();   -- (r17j-items) the Drop / Sort / Move packet: waiting, done, or did not go through
    if (it) then return it, (iok == nil) and 'label2' or (iok and 'green' or 'orange'), false; end
    local d = Bags.drive;
    if (d) then
        local t = (d.kind == 'sort') and ('Sorting ' .. d.name) or ('Dropping ' .. d.name);
        if (d.st == 'open') then t = t .. ': opening the game\'s Items window';
        elseif (d.st == 'move') then t = t .. (': item %d of %d'):format((d.sent or 0) + 1, d.pos or 1);
        elseif (d.st == 'close') then t = (d.ok and 'Done' or 'Stopped') .. ': closing the game\'s window'; end
        return t, 'label2', true;
    end
    local n = Bags.notice;
    if (n and G.now() - n.at < 5) then return n.text, n.ok and 'green' or 'orange', false; end
    return nil;
end
-- Move: the game's own Items window (the game moves items there), held open against our replacing it
Bags.HINT = 'Drop, Sort and Move: open the game\'s main menu, then Items.';
function Bags.open_game(ctx)
    -- (r17g-map2, after the second Drop crash: the game's Items window opened from here killed the game on the phone)
    -- nothing opens the game's Items window from Full UI any more: a hint, and nothing else
    if (not Bags.drives()) then
        flog('items: Drop / Sort / Move asked: the hint (the game\'s own menu does these)');
        local okF, Fb = pcall(require, 'xi_ui_fallback'); if (okF and Fb) then Fb.note('hint', GAME.list, Bags.HINT); end
        Bags.notice = { text = Bags.HINT, ok = false, at = G.now() };
        pcall(K.haptic, 'light');
        return false;
    end
    if (Bags.game_only()) then
        -- no hold asked for, nothing driven: the game's window, as the Menu's own "open the game's window" does
        flog('items: the game\'s own Items window opened (Drop, Sort and Move are the game\'s there)');
        if (ctx) then ctx.classic_pass = G.now() + 60; end   -- (the game's window as it is, as the Menu's own way: no sheet of ours over it)
        if (ctx and ctx.open_menu) then ctx.open_menu(GAME.list, 'Items'); else ui('menu_open', GAME.list); end
        return true;
    end
    local can, why = Bags.can_drive();
    if (not can) then Bags.notice = { text = why, ok = false, at = G.now() }; return false; end
    -- (fullui-driver) Move: the game's own Items window, reached through its menus and shown as it is (the game moves
    -- items there); our Back over it. Counted as a fallback by the telemetry: the game's window is what the player sees
    if (ctx) then ctx.classic_pass = G.now() + 60; end
    if (ctx and ctx.open_menu) then ctx.open_menu(GAME.list, 'Items', true);
    elseif (Drive) then Drive.open(GAME.list, { own = true, label = 'Items' }); end
    return true;
end

-------------------------------------------------------------------------------- an item's actions

-- every action the game offers for the item: { key, label, style, cmd, off }, and why the greyed ones are
-- (use / equip / trade run cmd, the game's own command; drop asks first, then drives the game's window)
function Bags.item_actions(ctx, e)
    local acts, why = {}, {};
    local function off(s) for _, x in ipairs(why) do if (x == s) then return; end end why[#why + 1] = s; end
    local use = G.use_command(e);
    local eq, slot, eqwhy = G.equip_command(e);
    if (use) then acts[#acts + 1] = { key = 'use', label = Bags.use_armed(e) and 'Sure?' or 'Use', style = 'filled', cmd = use, ask = true };   -- (r17i: asks twice)
    elseif (e.kind == 'use') then acts[#acts + 1] = { key = 'use', label = 'Use', off = true }; off('Use it from Inventory or Temporary.');
    elseif (e.usable) then acts[#acts + 1] = { key = 'use', label = 'Use', off = true, why = 'Equip it first: it is used while worn' }; off('Equip it first: it is used while worn.'); end   -- (r17f1)
    if (eq) then acts[#acts + 1] = { key = 'equip', label = 'Equip', style = 'filled', cmd = eq, slot = slot };
    elseif (e.kind == 'gear') then acts[#acts + 1] = { key = 'equip', label = 'Equip', off = true }; off(eqwhy and (eqwhy .. '.') or 'Equip it from Inventory or a Wardrobe.'); end
    local tr = Bags.trade_target();
    if (tr and e.bag == 0 and not e.equipped) then
        if (tr.kind == 'npc') then acts[#acts + 1] = { key = 'trade', label = 'Trade', style = 'gray', cmd = ('/item "%s" <t>'):format(e.name) };
        elseif (e.ex) then acts[#acts + 1] = { key = 'trade', label = 'Trade', off = true }; off('Ex: it cannot be traded to a player.');
        else acts[#acts + 1] = { key = 'trade', label = 'Trade', style = 'gray', cmd = '/trade <t>' }; end
    end
    -- (r17j-items) Drop: the client's own packet, after its question; greyed with the reason the game would give
    local drop = { key = 'drop', label = 'Drop', style = 'red_plain' };
    local dok, dwhy = IP.can_drop(e);
    if (e.equipped) then drop.off = true; off('Take it off before dropping it.');
    elseif (not dok) then drop.off = true; drop.hint = IP.OFF.drop or nil; off(tostring(dwhy) .. '.'); end
    acts[#acts + 1] = drop;
    return acts, why;
end
function Bags.drop_question(e)
    return IP.drop_question(e) .. ' It is gone for good.';
end
-- (r17i) Use armed for this item (its second tap within USE_ARM seconds uses it); the record's actions guarded
function Bags.use_armed(e)
    local a = Bags.use_arm;
    return a ~= nil and e ~= nil and a.key == item_key(e) and G.now() - a.at <= Bags.USE_ARM;
end
function Bags.guarded() return Bags.detail_at ~= nil and G.now() - Bags.detail_at < Bags.TAP_GUARD and G.now() >= Bags.detail_at; end
-- a tap on an action (ours or the page frame's): key as in item_actions, or drop_yes / cancel / move / sort / stop /
-- move_to:<bag> (r17j-items: Move's destination)
function Bags.act(ctx, key, arg)
    local e = Bags.detail;
    if (key == 'sort') then   -- (r17j-items) the client's own Sort for the bag shown: one packet
        local ok, why = IP.sort(type(arg) == 'number' and arg or Bags.sel);
        if (not ok and why) then IP.notice = { text = why, ok = false, at = G.now() }; end
        K.haptic(ok and 'medium' or 'light');
        return ok;
    end
    if (key == 'stop') then return Bags.drive_stop(); end
    if (key == 'cancel') then Bags.confirm = nil; return; end
    if (e == nil or Bags.drive) then return; end
    -- (r17i) the touch that opened the record never reaches its actions
    if (Bags.guarded()) then flog('items: ' .. tostring(key) .. ' tapped as the record opened: not taken'); return; end
    -- (r17j-items) Move: the first tap shows the bags it can go to; a tap on one sends the one Move packet
    if (key == 'move') then Bags.move_pick = (Bags.move_pick ~= item_key(e)) and item_key(e) or nil; K.haptic('light'); return; end
    local dst = tonumber(tostring(key):match('^move_to:(%d+)$'));
    if (dst) then
        if (Bags.move_pick ~= item_key(e)) then return; end
        Bags.move_pick = nil;
        local ok, why = IP.move(e, dst);
        if (not ok and why) then IP.notice = { text = why, ok = false, at = G.now() }; end
        K.haptic(ok and 'medium' or 'light');
        if (ok) then close_detail(ctx); end
        return ok;
    end
    if (key == 'drop_yes') then
        -- only from the armed question (never from one tap): one packet
        if (Bags.confirm and Bags.confirm.key == item_key(e)) then
            Bags.confirm = nil;
            local ok, why = IP.drop(e);
            if (not ok and why) then IP.notice = { text = why, ok = false, at = G.now() }; end
            K.haptic(ok and 'medium' or 'light');
            if (ok) then close_detail(ctx); end
            return ok;
        end
        return;
    end
    for _, a in ipairs(Bags.item_actions(ctx, e)) do
        if (a.key == key and not a.off) then
            if (key == 'drop') then Bags.confirm = { key = item_key(e), at = G.now() }; K.haptic('light');
            elseif (a.ask and not Bags.use_armed(e)) then   -- (r17i) Use: the first tap arms it ("Sure?")
                Bags.use_arm = { key = item_key(e), at = G.now() };
                K.haptic('light');
            elseif (a.cmd) then Bags.use_arm = nil; G.cmd(a.cmd); K.haptic('medium'); close_detail(ctx); end
            return;
        end
    end
end
-- is the page frame drawing our tabs and actions? (it asked for Bags.spec this frame; slack: the frame before, for a
-- height asked before the spec)
function Bags.framed(slack) return Bags.spec_frame ~= nil and K.frame_no - Bags.spec_frame <= (slack or 0) and K.frame_no >= Bags.spec_frame; end

-------------------------------------------------------------------------------- the item's record

local BACK_H, ACT_H, MOVE_H, DEST_H = 40, 54, 44, 36;
local function detail_parts(ctx, e, w, framed)
    local T = K.T;
    local p = { m = T.margin + 4, framed = framed };
    local tw = w - p.m * 2;
    local desc = item_desc(e);
    p.lines = (desc ~= '') and Bags.wrap(desc, T.footnote, tw) or {};
    p.facts = Bags.facts(e);
    p.flags = Bags.flags(e);
    p.acts, p.why = Bags.item_actions(ctx, e);
    p.whyl = {};
    for _, s in ipairs(p.why) do for _, l in ipairs(K.wrap(s, T.caption, tw)) do p.whyl[#p.whyl + 1] = l; end end
    p.asking = Bags.confirm ~= nil and Bags.confirm.key == item_key(e);
    p.ask = p.asking and K.wrap(Bags.drop_question(e), T.sub, tw, 'semibold') or {};
    p.status = Bags.status();
    -- (r17j-items) Move: one row; tapped, a row for each bag it can go to now
    p.dests = (Bags.move_pick == item_key(e)) and IP.dests(e) or nil;
    p.move_h = MOVE_H + 6 + (p.dests and (math.max(1, #p.dests) * (DEST_H + 4)) or 0);
    -- (r17o) its augments (teal, under the facts) and, for gear, Compare with what is worn
    p.augs = {};
    for _, a in ipairs(Bags.augments(e) or {}) do for _, l in ipairs(K.wrap(a, T.footnote, tw)) do p.augs[#p.augs + 1] = l; end end
    p.cmp = Cmp ~= nil and e.kind == 'gear' and Bags.compare_pair(e) ~= nil;
    if (p.cmp) then p.move_h = p.move_h + MOVE_H + 6; end
    p.top = (framed and 4 or BACK_H) + 46 + ((#p.flags > 0) and 20 or 0) + #p.facts * (T.footnote + 4) + 6
        + ((#p.augs > 0) and ((#p.augs + 1) * (T.footnote + 3) + 2) or 0);
    p.foot = (p.status and 20 or 0) + (p.asking and (#p.ask * (T.sub + 3) + 8) or (#p.whyl * (T.caption + 3) + 4 + p.move_h)) + (framed and 0 or ACT_H);
    p.h = p.top + #p.lines * (T.footnote + 3) + 8 + p.foot;
    return p;
end
local function dim_button(dl, x, y, w, h, label, size)
    local C = K.C;
    K.rect(dl, x, y, w, h, K.fade(C.fill, 0.5), h * 0.5);
    K.text_c(dl, x, K.vc(y, h, size), w, size, C.label3, K.fit(label, size, w - 12, 'semibold'), 'semibold');
end

local function draw_detail(ctx, dl, x, y, w, h, framed)
    local C, T = K.C, K.T;
    local e = Bags.detail;
    -- (r17o) the compare card in the record's place: Equip the record's own (the same /equip), Close back to the record
    if (Cmp and Bags.compare and Bags.compare == item_key(e)) then
        local a, b = Bags.compare_pair(e);
        if (a) then
            local eq, _, why = G.equip_command(e);
            if (e.equipped) then why = nil; end
            local res = Cmp.draw(dl, x, y, w, h, a, b, { why = (not e.equipped and why) and ("Can't equip: " .. why) or nil,
                equip_off = e.equipped or eq == nil, equip = e.equipped and 'Worn' or 'Equip', zone = '##fu_bags_cmp' });
            if (res == 'equip' and eq and not e.equipped) then Bags.compare = nil; Bags.act(ctx, 'equip');
            elseif (res == 'close') then Bags.compare = nil; end
            return;
        end
        Bags.compare = nil;
    end
    if (Bags.confirm and G.now() - Bags.confirm.at > 10) then Bags.confirm = nil; end   -- (a question left alone lapses)
    -- (hot-fulltext, Onzozo: "you never have the option to actually read the full word wrapped message anywhere") the
    -- description cut short on a short page: its reader, the whole text wrapped (scrolled when longer than the page);
    -- its back row returns to the record
    if (Bags.reading and Bags.reading == item_key(e)) then
        local m = T.margin + 4;
        local zr = K.zone('##fu_bags_read', x, y, w, h);
        local bw = K.tw(e.name or 'Item', T.body) + 34;
        local col = K.hit(zr, 'press', x, y, w, BACK_H) and K.fade(C.tint, 0.5) or C.tint;
        K.glyph(dl, 'chevron_l', x + m + 3, y + BACK_H * 0.5, 26, col, 2.2);
        K.text(dl, x + m + 14, K.vc(y, BACK_H, T.body), T.body, col, K.fit(e.name or 'Item', T.body, w - m * 2 - 14));
        Bags.back_rect = { x, y, math.min(w, bw + m), BACK_H };
        local lines = Bags.wrap(item_desc(e), T.footnote, w - m * 2);
        Bags.read_lines = lines;
        local total = #lines * (T.footnote + 3) + 12;
        local bh = h - BACK_H;
        local off = K.scroll_apply(K.scroll('fu_bags_read'), zr, 'y', total - bh);
        K.clip(dl, x, y + BACK_H, w, bh);
        for i, l in ipairs(lines) do K.text(dl, x + m, y + BACK_H + 4 - off + (i - 1) * (T.footnote + 3), T.footnote, C.label, l); end
        K.unclip(dl);
        if (off < total - bh - 1) then K.edge_fade(dl, x, y + h - 14, w, 14, 'bottom'); end
        if (K.hit(zr, 'tap', x, y, w, BACK_H)) then Bags.reading = nil; end
        return;
    end
    local p = detail_parts(ctx, e, w, framed);
    local m = p.m;
    local z = K.zone('##fu_bags_sheet', x, y, w, h);
    Bags.act_rects, Bags.back_rect, Bags.move_rect = {}, nil, nil;
    local cy = y + 4;
    if (not framed) then
        -- no frame's Back for the record: a Back row of the body's own (not a title bar)
        local bw = K.tw('Items', T.body) + 34;
        local pressed = K.hit(z, 'press', x, y, bw + m, BACK_H);
        local col = pressed and K.fade(C.tint, 0.5) or C.tint;
        K.glyph(dl, 'chevron_l', x + m + 3, y + BACK_H * 0.5, 26, col, 2.2);
        K.text(dl, x + m + 14, K.vc(y, BACK_H, T.body), T.body, col, 'Items');
        Bags.back_rect = { x, y, bw + m, BACK_H };
        if (K.hit(z, 'tap', x, y, bw + m, BACK_H)) then close_detail(ctx); return; end
        cy = y + BACK_H;
    end
    -- the picture, the name, what it is and where
    local isz = 40;
    local tx = icon(dl, e.id, x + m, cy, isz) and (x + m + isz + 12) or (x + m);
    K.text(dl, tx, cy + 2, T.headline, C.label, K.fit(e.name, T.headline, x + w - m - tx, 'semibold'), 'semibold');
    local sub = (KIND_NAME[e.kind] or 'Item') .. ' \194\183 ' .. (((e.count or 1) > 1) and ('x' .. e.count .. ' in ') or 'in ') .. bag_name(e.bag) .. (e.equipped and ' \194\183 Equipped' or '');
    K.text(dl, tx, cy + 4 + T.headline + 3, T.footnote, C.label2, K.fit(sub, T.footnote, x + w - m - tx));
    cy = cy + 46;
    if (#p.flags > 0) then draw_flags_words(dl, e, x + m, cy + 8, T.footnote); cy = cy + 20; else Bags.pills = {}; end
    for _, f in ipairs(p.facts) do
        K.text(dl, x + m, cy, T.footnote, f:find("^Can't wear") and C.orange or C.label, K.fit(f, T.footnote, w - m * 2)); cy = cy + T.footnote + 4;
    end
    if (#p.augs > 0) then   -- (r17o) the augments, from the item's own bytes
        K.text(dl, x + m, cy, T.footnote, C.teal, 'Augments', 'semibold'); cy = cy + T.footnote + 3;
        for _, l in ipairs(p.augs) do K.text(dl, x + m, cy, T.footnote, C.teal, l); cy = cy + T.footnote + 3; end
        cy = cy + 2;
    end
    cy = cy + 6;
    -- the foot, from the bottom up: the action row (ours only without the frame's), Move or the question, the reasons
    -- (it follows the words where the page is taller than the record, and keeps to the page's foot where it is not)
    local fy = math.min(y + h - p.foot, cy + #p.lines * (T.footnote + 3) + 10);
    local maxl = math.max(0, math.floor((fy - cy - 4) / (T.footnote + 3)));
    -- (hot-fulltext) whole when it fits; on a short page cut at a word, its last line ending "... More", and one tap
    -- on the words opens the reader (above) with the whole text
    if (#p.lines > 0 and maxl < 1 and fy - cy >= T.footnote) then maxl = 1; end
    Bags.desc_cut, Bags.desc_rect = (#p.lines > maxl), nil;
    for i = 1, math.min(#p.lines, maxl) do
        local l = p.lines[i];
        if (i == maxl and #p.lines > maxl) then
            local more = 'More';
            local mw = K.tw(more, T.footnote, 'semibold') + 8;
            local room = w - m * 2 - mw;
            while (K.tw(l .. ' \226\128\166', T.footnote) > room and l:find(' ', 1, true)) do l = l:gsub('%s+%S+$', ''); end
            if (K.tw(l .. ' \226\128\166', T.footnote) > room) then l = K.fit(l, T.footnote, room); else l = l .. ' \226\128\166'; end
            K.text_r(dl, x + w - m, cy + (i - 1) * (T.footnote + 3), T.footnote, C.tint, more, 'semibold');
        end
        K.text(dl, x + m, cy + (i - 1) * (T.footnote + 3), T.footnote, C.label2, l);
    end
    if (Bags.desc_cut and maxl > 0) then
        Bags.desc_rect = { x, cy - 4, w, maxl * (T.footnote + 3) + 6 };
        local r = Bags.desc_rect;
        if (K.hit(z, 'tap', r[1], r[2], r[3], r[4])) then Bags.reading = item_key(e); K.scroll_reset('fu_bags_read'); K.haptic('light'); end
    end
    local by = fy;
    if (p.status) then
        local text, colk, driving = Bags.status();
        local sw = driving and (K.tw('Stop', T.footnote, 'semibold') + 16) or 0;
        K.text(dl, x + m, K.vc(by, 20, T.footnote), T.footnote, C[colk] or C.label2, K.fit(text or '', T.footnote, w - m * 2 - sw));
        if (driving) then
            K.text_r(dl, x + w - m, K.vc(by, 20, T.footnote), T.footnote, C.tint, 'Stop', 'semibold');
            Bags.act_rects.stop = { x + w - m - sw, by - 10, sw + m, 40 };
            if (K.hit(z, 'tap', x + w - m - sw, by - 10, sw + m, 40)) then Bags.act(ctx, 'stop'); end
        end
        by = by + 20;
    end
    if (p.asking) then
        for i, l in ipairs(p.ask) do K.text(dl, x + m, by + 2 + (i - 1) * (T.sub + 3), T.sub, C.label, l, 'semibold'); end
        by = by + #p.ask * (T.sub + 3) + 8;
    else
        for i, l in ipairs(p.whyl) do K.text(dl, x + m, by + (i - 1) * (T.caption + 3), T.caption, C.orange, l); end
        by = by + #p.whyl * (T.caption + 3) + 4;
        -- (r17o) Compare: its whole text beside what is worn in its slot, and what changes
        Bags.cmp_rect = nil;
        if (p.cmp) then
            local pr = K.hit(z, 'press', x + m, by, w - m * 2, MOVE_H);
            K.rect(dl, x + m, by, w - m * 2, MOVE_H, pr and C.fill or C.grouped, 12);
            K.text(dl, x + m + 12, by + 7, T.sub, C.label, 'Compare with what you wear');
            local _, wb = Bags.compare_pair(e);
            K.text(dl, x + m + 12, by + 9 + T.sub, T.caption, C.label3, K.fit(wb and ('Worn: ' .. tostring(wb.name)) or 'Nothing worn there', T.caption, w - m * 2 - 40));
            K.glyph(dl, 'chevron_r', x + w - m - 14, by + MOVE_H * 0.5, 22, C.label3, 2);
            Bags.cmp_rect = { x + m, by, w - m * 2, MOVE_H };
            if (K.hit(z, 'tap', x + m, by, w - m * 2, MOVE_H) and not Bags.guarded()) then Bags.compare = item_key(e); K.scroll_reset('fu_cmp'); K.haptic('light'); end
            by = by + MOVE_H + 6;
        end
        -- (r17j-items) Move: the client's own Move packet to the bag picked (the bags it can go to now)
        Bags.move_rect, Bags.dest_rects = nil, {};
        local mok, mwhy = true, nil;
        if (e.equipped) then mok, mwhy = false, 'Take it off first';
        elseif (IP.OFF.move) then mok, mwhy = false, IP.HINT;
        else local b0 = IP.blocked(); if (b0) then mok, mwhy = false, b0; elseif (#IP.dests(e) == 0) then mok, mwhy = false, 'No bag here can take it now'; end end
        local can = mok and not Bags.drive;
        local pressed = can and K.hit(z, 'press', x + m, by, w - m * 2, MOVE_H);
        K.rect(dl, x + m, by, w - m * 2, MOVE_H, pressed and C.fill or C.grouped, 12);
        K.text(dl, x + m + 12, by + 7, T.sub, can and C.label or C.label3, 'Move to another bag');
        K.text(dl, x + m + 12, by + 9 + T.sub, T.caption, C.label3, K.fit(can and (p.dests and 'Pick the bag' or 'Satchel, Sack, Case or a Wardrobe') or (mwhy or ''), T.caption, w - m * 2 - 40));
        K.glyph(dl, p.dests and 'chevron_d' or 'chevron_r', x + w - m - 14, by + MOVE_H * 0.5, 22, C.label3, 2);
        Bags.move_rect = { x + m, by, w - m * 2, MOVE_H, can };
        if (can and K.hit(z, 'tap', x + m, by, w - m * 2, MOVE_H)) then Bags.act(ctx, 'move'); end
        by = by + MOVE_H + 6;
        if (p.dests) then
            if (#p.dests == 0) then K.text(dl, x + m + 12, K.vc(by, DEST_H, T.footnote), T.footnote, C.label3, 'No bag here can take it now'); end
            for _, d in ipairs(p.dests) do
                local dp = K.hit(z, 'press', x + m + 16, by, w - m * 2 - 16, DEST_H);
                K.rect(dl, x + m + 16, by, w - m * 2 - 16, DEST_H, dp and C.fill or C.grouped, 10);
                K.text(dl, x + m + 28, K.vc(by, DEST_H, T.sub), T.sub, C.tint, 'To ' .. d.name);
                Bags.dest_rects[d.id] = { x + m + 16, by, w - m * 2 - 16, DEST_H };
                if (K.hit(z, 'tap', x + m + 16, by, w - m * 2 - 16, DEST_H)) then Bags.act(ctx, 'move_to:' .. d.id); end
                by = by + DEST_H + 4;
            end
        end
    end
    if (framed) then return; end
    -- our own action row: the same actions the frame's bar would carry
    local row = p.asking and { { key = 'drop_yes', label = 'Drop', style = 'red' }, { key = 'cancel', label = 'Cancel', style = 'gray' } } or p.acts;
    if (Bags.drive) then row = {}; end
    local gap = 8;
    local bw = (#row > 0) and ((w - m * 2 - gap * (#row - 1)) / #row) or 0;
    local tapped;
    for i, a in ipairs(row) do
        local bx = x + m + (i - 1) * (bw + gap);
        if (a.off) then dim_button(dl, bx, by, bw, 44, a.label, T.body);
        else
            Bags.act_rects[a.key] = { bx, by, bw, 44 };
            if (K.button(dl, z, bx, by, bw, 44, a.label, a.style, T.body)) then tapped = a.key; end
        end
    end
    if (tapped) then Bags.act(ctx, tapped); end
end

-------------------------------------------------------------------------------- treasure

local function draw_treasure(ctx, dl, z, x, y, w, h, pool)
    local C, T = K.C, K.T;
    local rows = {};
    for _, p in ipairs(pool) do
        local sub = p.winner and ('Highest lot: ' .. p.winner .. ' ' .. p.win_lot) or 'No lots yet';
        rows[#rows + 1] = { h = T.row + 6, p = p, title = p.name, sub = sub, value = 'x' .. (p.count or 1),
            icon = { image = G.item_icon(p.id) } };
        if (rows[#rows].icon.image == nil) then rows[#rows].icon = 'chest'; rows[#rows].icon_bg = C.orange; end
    end
    if (#rows == 0) then rows[1] = { title = 'The pool is empty', title_col = C.label2 }; end
    local secs = {
        { header = 'Treasure pool', rows = rows },
        -- (r17g-map2) the row that opened the game's treasure window is gone: 'loot' opened cold is refused by the host,
        -- and the group play lane is building the pool's own Lot / Pass from packets
        { rows = {}, footer = 'Lot or pass from the game\'s menu (Treasure) for now.' },
    };
    K.list(dl, z, K.scroll('bags_treasure'), x, y, w, h, secs, { top = -6 });   -- (r17f: the first row clear of the title bar)
end

-------------------------------------------------------------------------------- items

-- (round 14) the selection's bar: how many, Use / Equip when they all can (the game's own commands, one each,
-- a second apart: the game queues them), and what only the game's window does; the queue run
function Bags.sel_bar(ctx, dl, z, x, y, w, h)
    local C = K.C;
    if (Bags.selecting) then
        local n, cmds = 0, {};
        for _, e in pairs(Bags.picked) do
            n = n + 1;
            local c = G.use_command(e) or G.equip_command(e);
            if (c) then cmds[#cmds + 1] = c; end
        end
        local by = y + h - 40;
        K.rect(dl, x + 6, by, w - 12, 36, C.elevated, 12);
        K.text(dl, x + 16, K.vc(by, 36, 13), 13, C.label, n .. ' selected', 'semibold');
        local can = n > 0 and #cmds == n;
        -- (r17i) asks twice: the first tap arms it ("Sure?"), a second within USE_ARM seconds runs them
        local armed = Bags.many_arm ~= nil and G.now() - Bags.many_arm <= Bags.USE_ARM;
        local lbl = can and (armed and 'Sure? Tap again' or 'Use / equip all') or ((n > 0) and 'Drop, sort, move: one item at a time' or 'Tap items to pick them');
        K.text_r(dl, x + w - 16, K.vc(by, 36, 12), 12, can and C.tint or C.label3, lbl, 'semibold');
        Bags.sel_bar_rect = { x + w * 0.5, by, w * 0.5, 36 };
        if (can and not Bags.row_took and K.hit(z, 'tap', x + w * 0.5, by, w * 0.5, 36)) then
            if (not armed) then Bags.many_arm = G.now(); K.haptic('light');
            else
                Bags.many_arm = nil;
                for i, c in ipairs(cmds) do
                    if (i == 1) then G.cmd(c); elseif (Bags.queue) then Bags.queue[#Bags.queue + 1] = { c, G.now() + (i - 1) * 1.2 }; end
                end
                Bags.selecting, Bags.picked = false, {};
                K.haptic('medium');
            end
        end
    end
    if (Bags.queue) then
        for i = #Bags.queue, 1, -1 do local q = Bags.queue[i]; if (G.now() > q[2] + 5) then table.remove(Bags.queue, i); elseif (G.now() >= q[2]) then G.cmd(q[1]); table.remove(Bags.queue, i); end end
    end
end

-- (round 17, step 2; r17f compact) the items as iOS's own list (UICollectionView, layout 'rows'; Layout -> iOS
-- controls -> Lists): a 36 / 38 pt row an item (the game's own picture, the name, small Rare / Ex / Aug / E badges, the
-- count), a tap opens the item's own record (N.record: a sheet with its words and its actions), Select picks many
-- with a bottom action bar (N.bar). Every action is the game's own command or window; one with no safe route yet is
-- shown disabled with its reason (Bags.actions), never hidden.
local BAG_NAME = bag_name;
function Bags.badges(e)
    local t = {};
    if (e.equipped) then t[#t + 1] = 'E'; end
    for _, f in ipairs(Bags.flags(e)) do t[#t + 1] = f; end
    return t;
end
-- the record's actions for an item (iOS's own record sheet): { title, sf, flags, reason, confirm, run = command |
-- function | 'game' }: the same actions as the drawn record's (Bags.item_actions), a greyed one with its reason
function Bags.actions(e, ctx)
    local acts = {};
    local ia, why = Bags.item_actions(ctx or {}, e);
    local SF = { use = 'hand.tap', equip = 'tshirt', trade = 'arrow.left.arrow.right' };
    for _, a in ipairs(ia) do
        if (a.key == 'drop' and a.hint) then
            -- an action switched off (IP.OFF): the hint row below
        elseif (a.key == 'drop') then
            -- (r17j-items) Drop: asked first (iOS's alert names the item and count), then the one Drop packet
            acts[#acts + 1] = { 'Drop', 'trash', a.off and 'xd' or 'dk', a.off and (why[#why] or '') or '', Bags.drop_question(e),
                run = (not a.off) and function () local ok, w = IP.drop(e); if (not ok and w) then IP.notice = { text = w, ok = false, at = G.now() }; end end or nil };
        elseif (a.ask and not a.off) then
            -- (r17i) Use asks first on iOS's record too (its alert: Cancel / Use); from a hold's menu, the record first
            acts[#acts + 1] = { 'Use', SF.use, 'k', '', ('Use %s?'):format(e.name or 'this item'), run = a.cmd };
        else
            acts[#acts + 1] = { a.label .. (a.slot and (' ' .. a.slot) or ''), SF[a.key] or 'hand.tap', a.off and 'x' or '', a.off and (a.why or why[1] or '') or '', '', run = a.cmd };
        end
    end
    -- (r17j-items) Move: one row a bag it can go to now (one Move packet a tap); Sort: the bag's own (one Sort packet)
    local off_any = IP.OFF.drop or IP.OFF.move or IP.OFF.sort;
    if (not IP.OFF.move) then
        local dests = (not e.equipped) and IP.dests(e) or {};
        for _, d in ipairs(dests) do
            local dst = d.id;
            acts[#acts + 1] = { 'Move to ' .. d.name, 'tray.and.arrow.down', '', '', '', run = function () local ok, w = IP.move(e, dst); if (not ok and w) then IP.notice = { text = w, ok = false, at = G.now() }; end end };
        end
        if (#dests == 0) then
            local w = e.equipped and 'Take it off first' or (IP.blocked() or 'No bag here can take it now');
            acts[#acts + 1] = { 'Move to bag', 'tray.and.arrow.down', 'x', w, '' };
        end
    end
    if (not IP.OFF.sort) then
        local sok, swhy = IP.can_sort(e.bag);
        acts[#acts + 1] = { 'Sort ' .. BAG_NAME(e.bag), 'arrow.up.arrow.down', sok and '' or 'x', sok and '' or (swhy or ''), '',
            run = sok and function () local ok, w = IP.sort(e.bag); if (not ok and w) then IP.notice = { text = w, ok = false, at = G.now() }; end end or nil };
    end
    if (off_any) then acts[#acts + 1] = { Bags.HINT, 'info.circle', 'x', '', '' }; end   -- (only for an action switched off)
    if (not Bags.drives()) then return acts; end
    acts[#acts + 1] = { 'Open the game\'s Items window', 'rectangle.stack', '-', '', '', run = 'game' };
    return acts;
end
local function run_action(ctx, a)
    if (a == nil or a.run == nil) then return; end
    if (a.run == 'game') then Bags.open_game(ctx);
    elseif (type(a.run) == 'function') then a.run(); K.haptic('medium');
    else G.cmd(a.run); K.haptic('medium'); end
end
function Bags.record(ctx, Nat, e)
    local desc = item_desc(e);
    local acts = Bags.actions(e, ctx);
    local sub = (KIND_NAME[e.kind] or 'Item') .. ' \194\183 ' .. ((e.count or 1) > 1 and ('x' .. e.count .. ' in ') or 'in ') .. BAG_NAME(e.bag);
    return Nat.record('bags_record', { title = e.name or '?', sub = sub, image = Nat.item_image(e.id), body = desc,
        badges = table.concat(Bags.badges(e), ',') }, acts, function (i) run_action(ctx, acts[i or 0]); end);
end
-- the selection's commands: Use / Equip for every picked item that has one (the game queues them a second apart)
function Bags.picked_cmds()
    local n, cmds = 0, {};
    for _, e in pairs(Bags.picked) do n = n + 1; local c = G.use_command(e) or G.equip_command(e); if (c) then cmds[#cmds + 1] = c; end end
    return n, cmds;
end
local function run_many(cmds)
    for i, c in ipairs(cmds) do
        if (i == 1) then G.cmd(c); else Bags.queue[#Bags.queue + 1] = { c, G.now() + (i - 1) * 1.2 }; end
    end
    K.haptic('medium');
end
-- the header line of a bag's list: its fill (n / max; the bag's name too where there is room), the gil (always: the
-- game's window shows it on every bag), Sort (the game's own sort, driven; grey where it cannot be), Select / Done
local function head_line(ctx, dl, z, x, y, w, hh, bag, box)
    local C, T = K.C, K.T;
    local m = T.margin;
    local ty = K.vc(y, hh, T.footnote);
    local function tap(tx, tw)
        local r = K.hit(z, 'tap', tx, y, tw, hh);
        if (r and box) then r = K.inside(z.tap, box[1], box[2], box[3], box[4]); end
        return r;
    end
    local rx = x + w - m - 4;
    local sel = Bags.selecting and 'Done' or 'Select';
    local selw = K.tw(sel, T.footnote, 'semibold');
    K.text_r(dl, rx, ty, T.footnote, C.tint, sel, 'semibold');
    if (tap(rx - selw - 7, selw + 14)) then Bags.selecting = not Bags.selecting; Bags.picked = {}; K.haptic('light'); end
    rx = rx - selw - 14;
    local can = not Bags.drive and (IP.can_sort(bag.id));   -- (r17j-items) the client's own Sort packet, where there are stacks to join
    local sw = K.tw('Sort', T.footnote, 'semibold');
    K.text_r(dl, rx, ty, T.footnote, can and C.tint or C.label3, 'Sort', 'semibold');
    Bags.sort_rect = { rx - sw - 7, y, sw + 14, hh, can };
    if (can and tap(rx - sw - 7, sw + 14)) then Bags.act(ctx, 'sort', bag.id); end
    rx = rx - sw - 14;
    local gil = fmt_int(G.gil()) .. ' gil';
    K.text_r(dl, rx, ty, T.footnote, C.yellow, gil);
    rx = rx - K.tw(gil, T.footnote) - 10;
    local fill = bag.count .. ' / ' .. bag.max;
    local label = (bag.name .. '  ' .. fill):upper();
    if (K.tw(label, T.footnote) > rx - (x + m + 4)) then label = fill; end
    K.text(dl, x + m + 4, ty, T.footnote, C.label2, label);
    Bags.head = { fill = fill, gil = gil, label = label };
end

local function draw_items_native(ctx, dl, Nat, x, y, w, h, bag, list)
    local C, T = K.C, K.T;
    local m = T.margin;
    local head = 24;
    local bar_h = Bags.selecting and 44 or 0;   -- (the toolbar 40 and its gap)
    local foot = 6;                               -- (r17f) the list ends clear of the tab bar
    local rows, sig = {}, { 'r17f', tostring(bag.id), tostring(Bags.filter), Bags.selecting and 'S' or '' };
    local by_key = {};
    for _, e in ipairs(list) do
        local key = bag.id .. ':' .. e.slot;
        by_key[key] = e;
        local picked = Bags.selecting and Bags.picked[key] ~= nil;
        local menu = {};
        for i, a in ipairs(Bags.actions(e, ctx)) do menu[i] = { a[1], a[2], (a[3]:gsub('k', '')), a[4] }; end   -- (a hold: the same actions, the reasons as subtitles; Drop never runs from a hold)
        rows[#rows + 1] = { key = key, title = e.name or '?', sub = table.concat(Bags.badges(e), ','), trailing = 'x' .. (e.count or 1),
            image = Nat.item_image(e.id), flags = (Bags.selecting and 's' or '') .. (picked and 'c' or ''), menu = menu };
        sig[#sig + 1] = key .. (e.name or '') .. e.count .. (picked and '*' or '') .. (e.equipped and 'E' or '');
    end
    for _, ev in ipairs(Nat.take('bags_list')) do
        local e = by_key[ev[1] or ''];
        if (e and ev.kind == 'select') then
            if (Bags.selecting) then Bags.picked[ev[1]] = (Bags.picked[ev[1]] == nil) and e or nil; K.haptic('light');
            else Bags.record(ctx, Nat, e); end
        elseif (e and ev.kind == 'menu') then
            local a = Bags.actions(e, ctx)[tonumber(ev[2]) or 0];
            if (a and a[3]:find('k')) then Bags.record(ctx, Nat, e);   -- (one that asks first: through its record, never straight from a hold)
            elseif (a and not a[3]:find('x')) then run_action(ctx, a); end
        end
    end
    -- the drawn header line: the bag's fill, the gil, Sort, Select / Done
    head_line(ctx, dl, K.zone('##fu_bags_nathead', x, y, w, head), x, y, w, head, bag);
    if (#list == 0) then
        K.empty(dl, x, y + head, w, h - head, 'bag', 'Empty', nil);
    else
        Nat.list('bags_list', x, y + head, w, h - head - bar_h - foot, 'rows', Nat.row_h(K.compact), false, table.concat(sig, '|'), { { key = 'items', title = '', rows = rows } });
        Bags.list_rect = { x, y + head, w, h - head - bar_h - foot };
    end
    -- Select: iOS's own toolbar at the list's foot (how many, Use / Equip all when each has one, Move / Drop disabled)
    if (Bags.selecting) then
        local n, cmds = Bags.picked_cmds();
        local can = n > 0 and #cmds == n;
        local armed = Bags.many_arm ~= nil and G.now() - Bags.many_arm <= Bags.USE_ARM;   -- (r17i) asks twice
        Nat.bar('bags_bar', x + 4, y + h - foot - 40, w - 8, 40, (n == 0) and 'Tap items to pick them' or (n .. ' selected'), {
            { armed and 'Sure?' or 'Use / Equip', 'hand.tap', can and '' or 'x' }, { 'Move', 'tray.and.arrow.down', 'x' }, { 'Drop', 'trash', 'xd' } });
        Bags.bar_rect = { x + 4, y + h - foot - 40, w - 8, 40 };
        for _, ev in ipairs(Nat.take('bags_bar')) do
            if (ev.kind == 'button' and ev[1] == '1' and can) then
                if (not armed) then Bags.many_arm = G.now(); K.haptic('light');
                else Bags.many_arm = nil; run_many(cmds); Bags.selecting, Bags.picked = false, {}; end
            end
        end
    else Bags.bar_rect = nil; end
    if (Bags.queue) then
        for i = #Bags.queue, 1, -1 do local q = Bags.queue[i]; if (G.now() > q[2] + 5) then table.remove(Bags.queue, i); elseif (G.now() >= q[2]) then G.cmd(q[1]); table.remove(Bags.queue, i); end end
    end
    return head;
end

-- (actions) ONE item row, the Items page's and every picker's (xi_ui_itempick): the grouped cell, a tick circle when
-- picking, the icon, the name, the flags (Rare / Ex / Aug as Bags.flag_icon), E for equipped, the count; o = {
--   first, last (the group's rounded ends), tick (nil: no circle; true / false: picked or not), box (the list's rect:
--   pressed only inside it), dim (greyed: it cannot be picked), sub (a second line: why it is greyed), trail_w (room
--   kept at the right for the caller's own control, e.g. a stepper), count (the count to show in place of e.count) }
-- Returns the x where the name starts (the caller's own drawing goes after it). Bags.pills: the flags drawn.
function Bags.item_row(dl, z, e, cx, cy, cw, rh, o)
    local C, T = K.C, K.T;
    o = o or {};
    local flags = (o.first and o.last) and 0 or (o.first and 48 or (o.last and 192 or 256));
    local box = o.box;
    local pressed = K.hit(z, 'press', cx, cy, cw, rh) and (box == nil or K.inside(z.press, box[1], box[2], box[3], box[4]));
    K.rect_f(dl, cx, cy, cw, rh, (pressed and not o.dim) and C.fill or C.grouped, (flags == 256) and 0 or 12, flags);
    local lx = cx;
    if (o.tick ~= nil) then
        local on = o.tick == true;
        K.circle(dl, cx + 16, cy + rh * 0.5, 9, on and C.tint or C.label3, on, 1.5);
        if (on) then K.glyph(dl, 'check', cx + 16, cy + rh * 0.5, 10, C.label, 2); end
        lx = cx + 24;
    end
    local tx = icon(dl, e.id, lx + 8, cy + (rh - 24) * 0.5, 24) and (lx + 40) or (lx + 12);
    local n = o.count or e.count or 1;
    local cnt = (o.trail_w == nil) and ('x' .. n) or '';   -- (12-11l, Onzozo: x1 too) every row its count, flags left of it
    local cntw = (cnt ~= '') and (K.tw(cnt, T.sub) + 8) or (o.trail_w or 0);
    local ew = e.equipped and (K.tw('E', 9, 'bold') + 8 + 3) or 0;   -- (r17f panels: E as the flags' tiny bold pill)
    local fw = draw_flags(dl, e, cx + cw - 10 - cntw - ew, cy + rh * 0.5, 9);
    local nw = cx + cw - tx - 12 - cntw - ew - fw;
    local tc = o.dim and C.label3 or C.label;
    if (o.sub) then
        local ty = cy + (rh - T.sub - T.caption - 2) * 0.5;
        K.text(dl, tx, ty, T.sub, tc, K.fit(e.name, T.sub, nw));
        K.text(dl, tx, ty + T.sub + 2, T.caption, o.sub_col or C.label2, K.fit(o.sub, T.caption, nw));
    else
        K.text(dl, tx, K.vc(cy, rh, T.sub), T.sub, tc, K.fit(e.name, T.sub, nw));
    end
    if (cnt ~= '') then K.text_r(dl, cx + cw - 12, K.vc(cy, rh, T.sub), T.sub, o.dim and C.label3 or C.label2, cnt); end
    if (e.equipped) then
        local pw = ew - 3;
        local bx = cx + cw - 10 - cntw - pw;
        K.rect(dl, bx, cy + rh * 0.5 - 6.5, pw, 13, K.fade(C.tint, 0.18), 4);
        K.text(dl, bx + 4, cy + rh * 0.5 - 5.5, 9, C.tint, 'E', 'bold');
    end
    if (not o.last) then K.hairline(dl, tx, cy + rh - 0.5, cx + cw); end
    return tx;
end

local function draw_items(ctx, dl, z, x, y, w, h, bag)
    local C, T = K.C, K.T;
    local all = G.bag_items(bag.id);
    local okN, Nat = pcall(require, 'xi_ui_native');
    if (okN and type(Nat) == 'table' and Nat.use('lists') and not ctx.peek and not Bags.detail) then
        local want0 = FILTERS[Bags.filter][2];
        local list0 = {};
        for _, e in ipairs(all) do if (Bags.matches(e, want0)) then list0[#list0 + 1] = e; end end
        draw_items_native(ctx, dl, Nat, x, y, w, h, bag, list0);
        return;
    end
    local want = FILTERS[Bags.filter][2];
    local list = {};
    for _, e in ipairs(all) do if (Bags.matches(e, want)) then list[#list + 1] = e; end end
    local s = K.scroll('bags_' .. tostring(bag.id) .. '_' .. Bags.filter);
    local cols = K.compact and 1 or 2;
    local m = T.margin;
    local rh = K.compact and 36 or 38;   -- (round 14) denser: Onzozo "less padding"; (r17f panels) the conventions' 36-40 pt
    Bags.rows_drawn = {};                -- (r17f panels) the rows on screen: { x, y, w, h, item, pills } (run.lua's panels check)
    local gap = 6;
    if (cols == 2 and (w - m * 2 - gap) / 2 < 190) then cols = 1; end   -- (round 12) narrow pages: one column, whole names
    local head = ctx.peek and 4 or 26;
    local rows = math.ceil(#list / cols);
    local total = head + rows * rh + 12 + (Bags.selecting and 44 or 0);   -- (r17f panels: the last rows clear of Select's bar)
    local off = K.scroll_apply(s, z, 'y', total - h);
    K.clip(dl, x, y, w, h);
    -- the header: the bag's fill and the gil
    local hy = y - off;
    if (not ctx.peek) then head_line(ctx, dl, z, x, hy, w, 26, bag, { x, y, w, h }); end
    local cw = (w - m * 2 - gap * (cols - 1)) / cols;
    local tapped;
    Bags.row_took = false;   -- (r17i) a tap a row took is not also the selection bar's
    for i, e in ipairs(list) do
        local c, r = (i - 1) % cols, math.floor((i - 1) / cols);
        local cx, cy = x + m + c * (cw + gap), y - off + head + r * rh;
        if (cy + rh > y and cy < y + h) then
            -- grouped background per column, separators between rows
            local first, last = (r == 0), (r == rows - 1) or (i + cols > #list);
            local key = bag.id .. ':' .. e.slot;
            local tick = nil;
            if (Bags.selecting) then tick = Bags.picked[key] ~= nil; end
            Bags.item_row(dl, z, e, cx, cy, cw, rh, { first = first, last = last, tick = tick, box = { x, y, w, h } });
            if (cy >= y and cy + rh <= y + h) then Bags.rows_drawn[#Bags.rows_drawn + 1] = { cx, cy, cw, rh, e, Bags.pills }; end
            -- (a row cut by the list's edge takes a tap only while its middle is in the list; r17i: never one on Select's bar)
            if (cy + rh * 0.5 >= y and cy + rh * 0.5 < y + h and K.hit(z, 'tap', cx, cy, cw, rh) and K.inside(z.tap, x, y, w, h)
                and not (Bags.selecting and K.inside(z.tap, x, y + h - 44, w, 44))) then
                Bags.row_took = true;
                if (Bags.selecting) then Bags.picked[key] = (Bags.picked[key] == nil) and e or nil; K.haptic('light');
                else tapped = e; end
            end
        end
    end
    if (#list == 0) then
        K.empty(dl, x, y + head, w, h - head, 'bag', (want and 'Nothing here' or 'Empty'), want and ('No ' .. FILTERS[Bags.filter][1]:lower() .. ' items in ' .. bag.name) or nil);
    end
    K.unclip(dl);
    K.scrollbar(dl, x + w - 4, y, h, off, total);
    if (Bags.selecting or Bags.queue) then Bags.sel_bar(ctx, dl, z, x, y, w, h); end
    if (tapped) then open_detail(ctx, tapped); end
end

-------------------------------------------------------------------------------- the page

-- (round 5) the height its content needs at width w: the item's record as tall as its words and actions (the page
-- hugs it); the lists take the room they are given
function Bags.want_h(ctx, w)
    local e = Bags.detail;
    if (e == nil) then return nil; end
    return detail_parts(ctx, e, w, Bags.framed(1)).h + 6;
end

-- the driver's line at a list's foot (what it is doing and Stop, or what it just did)
local STATUS_H = 34;
local function draw_status(ctx, dl, x, y, w)
    local C, T = K.C, K.T;
    local text, colk, driving = Bags.status();
    local z = K.zone('##fu_bags_status', x, y, w, STATUS_H);
    local m = T.margin;
    K.rect(dl, x + m, y + 2, w - m * 2, STATUS_H - 4, C.grouped, 10);
    local sw = driving and (K.tw('Stop', T.footnote, 'semibold') + 20) or 0;
    K.text(dl, x + m + 10, K.vc(y, STATUS_H, T.footnote), T.footnote, C[colk] or C.label2, K.fit(text or '', T.footnote, w - m * 2 - 20 - sw));
    Bags.act_rects = Bags.act_rects or {};
    Bags.act_rects.stop = nil;
    if (driving) then
        K.text_r(dl, x + w - m - 10, K.vc(y, STATUS_H, T.footnote), T.footnote, C.tint, 'Stop', 'semibold');
        Bags.act_rects.stop = { x + w - m - sw, y, sw, STATUS_H };
        if (K.hit(z, 'tap', x + w - m - sw, y, sw, STATUS_H)) then Bags.act(ctx, 'stop'); end
    end
end

-- the body at (x0, y0, w, h): the chips, the filter (unless the page frame carries it as tabs), the list or the pool;
-- or the selected item's record. Its own zones only, all inside the body.
function Bags.body(ctx, dl, x0, y0, w, h, framed)
    pcall(IP.tick);   -- (r17j-items) the inventory settled, and a sent packet's outcome
    local C, T = K.C, K.T;
    if (framed == nil) then framed = Bags.framed(); end
    if (ctx.flog and not Bags.flog) then Bags.flog = ctx.flog; end
    Bags.chips_rect, Bags.filter_rect, Bags.bar_rect, Bags.act_rects, Bags.back_rect, Bags.move_rect = nil, nil, nil, {}, nil, nil;
    local pool = ctx.pool or G.treasure();
    local bags = G.bags();
    if (Bags.sel == 'treasure' and #pool == 0) then Bags.sel = 0; end
    if (Bags.detail) then draw_detail(ctx, dl, x0, y0, w, h, framed); return; end
    local m = K.compact and 8 or 12;
    local top = ctx.peek and 0 or 38;   -- (r17f) one tight row: the chips and the filter, 30 pt, under the title bar
    local fw = framed and 0 or (K.compact and 92 or 104);   -- the filter capsule (the frame's tabs when it frames us)
    local st_h = (not ctx.peek and Bags.status() ~= nil) and STATUS_H or 0;
    h = h - st_h;
    local zc = K.zone('##fu_bags_chips', x0, y0, w - fw - (framed and 0 or m), top);
    local zf = (fw > 0) and K.zone('##fu_bags_filter', x0 + w - fw - m, y0, fw + m, top) or nil;
    -- (round 17, step 2) with iOS's own list the drawn header (24 pt) sits at the list's top: the list's zone
    -- starts under it (an earlier zone over it took the header's taps)
    local zl;
    local okN, Nat = pcall(require, 'xi_ui_native');
    if (okN and type(Nat) == 'table' and Nat.use('lists') and not ctx.peek and Bags.sel ~= 'treasure') then
        zl = K.zone('##fu_bags_list', x0, y0 + top + 24, w, h - top - 24);
    else
        zl = K.zone('##fu_bags_list', x0, y0 + top, w, h - top);
    end
    -- chips: treasure first while the pool has items, then the bags
    local items, keys, sel = {}, {}, nil;
    if (#pool > 0) then
        items[#items + 1] = { label = 'Treasure', count = #pool, col = C.orange };
        keys[#keys + 1] = 'treasure';
    end
    for _, b in ipairs(bags) do
        items[#items + 1] = { label = b.name, count = b.count };
        keys[#keys + 1] = b;
    end
    local cur;
    for i, k in ipairs(keys) do
        if ((k == 'treasure' and Bags.sel == 'treasure') or (type(k) == 'table' and k.id == Bags.sel)) then sel = i; cur = k; end
    end
    if (cur == nil and keys[1] ~= nil) then
        for i, k in ipairs(keys) do if (type(k) == 'table') then sel, cur = i, k; Bags.sel = k.id; break; end end
    end
    local t;
    local chw = w - fw - m * 2;
    if (not ctx.peek) then t = K.chips(dl, zc, K.scroll('bags_chips'), x0 + m, y0 + 4, chw, 30, items, sel); Bags.chips_rect = { x0 + m, y0 + 4, chw, 30 }; end
    if (t) then
        local k = keys[t];
        Bags.sel = (k == 'treasure') and 'treasure' or k.id;
    end
    -- the filter capsule (not for the pool; the frame's tabs when it frames us)
    if (zf and Bags.sel ~= 'treasure' and not ctx.peek) then
        local fx = x0 + w - fw - m + 6;
        local pressed = K.hit(zf, 'press', zf.x, zf.y, zf.w, zf.h);
        local on = Bags.filter ~= 1;
        K.rect(dl, fx, y0 + 4, fw - 6, 30, pressed and C.fill2 or (on and C.tint_dim or C.fill), 15);
        K.glyph(dl, 'sliders', fx + 16, y0 + 19, 18, on and C.tint or C.label2);
        K.text(dl, fx + 29, K.vc(y0 + 4, 30, T.footnote), T.footnote, on and C.tint or C.label,
            K.fit(FILTERS[Bags.filter][1], T.footnote, fw - 6 - 36));
        Bags.filter_rect = { fx, y0 + 4, fw - 6, 30 };
        if (K.hit(zf, 'tap', zf.x, zf.y, zf.w, zf.h)) then
            if (okN and type(Nat) == 'table' and Nat.use('menus')) then
                -- (round 17, step 2) iOS's own menu from the capsule (UIMenu), the shown filter ticked
                local mi = {};
                local SF = { 'bag', 'cross.vial', 'shield.lefthalf.filled', 'diamond', 'shippingbox' };
                for i, f in ipairs(FILTERS) do mi[i] = { f[1], SF[i], (i == Bags.filter) and 'c' or '' }; end
                Nat.menu('bags_filter', fx, y0 + 4, fw - 6, 30, 'Show', mi, function (i) if (i) then Bags.filter = i; end end);
            else Bags.filter = (Bags.filter % #FILTERS) + 1; end
        end
    end
    if (zl.swipe == 'left' or zl.swipe == 'right') then ctx.swiped = zl.swipe; end
    -- the body
    if (cur == nil) then
        K.empty(dl, x0, y0 + top, w, h - top, 'bag', 'No bags read', 'The game has not sent the inventory yet.');
    elseif (cur == 'treasure') then
        draw_treasure(ctx, dl, zl, x0, y0 + top, w, h - top, pool);
    else
        draw_items(ctx, dl, zl, x0, y0 + top, w, h - top, cur);
    end
    if (st_h > 0) then draw_status(ctx, dl, x0, y0 + h, w); end
end

-- Bags.draw(ctx, w, h): the body at the cursor (the band's page, a host that frames us itself);
-- Bags.draw(ctx, dl, pg): the body in the page frame's body rect (a framer that took Bags.spec and calls Bags.handle)
function Bags.draw(ctx, a, b)
    if (type(b) == 'table') then Bags.body(ctx, a, b.x, b.y, b.w, b.h, true); return; end
    local dl = imgui.GetWindowDrawList();
    local x0, y0 = K.v2(imgui.GetCursorScreenPos());
    Bags.body(ctx, dl, x0, y0, a, b);
end

-------------------------------------------------------------------------------- the page frame (xi_ui_page)

-- the frame's spec for this frame: the title, Back's parent, the filters as tabs (a list), the selected item's
-- actions (its record; the armed Drop question: Drop / Cancel), the state. w: the page's width, for want_h.
-- Asking for the spec tells the body the frame carries the tabs and the actions this frame (Bags.framed).
function Bags.spec(ctx, w)
    ctx = ctx or {};
    Bags.spec_frame = K.frame_no;
    local e = Bags.detail;
    local spec = { id = 'bags', title = e and 'Item' or 'Items', back = e and 'Items' or 'Menu' };
    Bags.last_spec = spec;
    w = w or ctx.page_w;
    local bags = G.bags();
    local pool = ctx.pool or G.treasure();
    if (#bags == 0 and #pool == 0) then
        spec.state = 'loading';   -- (the game has not sent the inventory yet)
        return spec;
    end
    if (e) then
        if (Bags.confirm and G.now() - Bags.confirm.at > 10) then Bags.confirm = nil; end
        local acts = {};
        if (Bags.drive) then acts[1] = { key = 'stop', label = 'Stop', style = 'gray' };
        elseif (Bags.confirm and Bags.confirm.key == item_key(e)) then
            acts = { { key = 'drop_yes', label = 'Drop', style = 'red' }, { key = 'cancel', label = 'Cancel', style = 'gray' } };
        else
            for _, a in ipairs((Bags.item_actions(ctx, e))) do
                if (not a.off) then acts[#acts + 1] = { key = a.key, label = a.label, style = a.style }; end
            end
        end
        spec.actions = acts;
        spec.want_h = detail_parts(ctx, e, w or 300, true).h + 6;
        return spec;
    end
    local total = 0;
    for _, b in ipairs(bags) do total = total + b.count; end
    if (total == 0 and #pool == 0) then
        spec.state, spec.empty = 'empty', { glyph = 'bag', title = 'No items', sub = 'Your bags are empty.' };
        return spec;
    end
    if (Bags.sel ~= 'treasure') then
        spec.tabs, spec.tab = {}, Bags.filter;
        for i, f in ipairs(FILTERS) do spec.tabs[i] = f[1]; end
    end
    return spec;
end
-- after Page.finish: the frame's taps (a tab, an action, Back, Close). Returns 'menu' (Back at the list: to the
-- parent) or 'close' for the framer to act on; Back from an item's record is ours (to the list) and returns nil.
function Bags.handle(ctx, pg)
    if (pg.tab) then Bags.filter = pg.tab; end
    if (pg.action) then Bags.act(ctx, pg.action); end
    if (pg.close) then Bags.detail, Bags.confirm = nil, nil; return 'close'; end
    if (pg.back) then
        if (Bags.detail) then close_detail(ctx); return nil; end
        return 'menu';
    end
    return nil;
end
-- a framer that keeps Back and Close to itself: the frame's tab and action alone
function Bags.on_page(ctx, pg)
    if (pg.tab) then Bags.filter = pg.tab; end
    if (pg.action) then Bags.act(ctx, pg.action); end
end
-- the whole page in the one frame by ourselves: spec, frame, body, taps (env as xi_ui_page's)
function Bags.draw_page(dl, env, ctx)
    local Page = require('xi_ui_page');
    local _, _, w = Page.rect(env, {});
    local pg = Page.begin(dl, env, Bags.spec(ctx, w));
    if (pg.ready) then Bags.draw(ctx, dl, pg); end
    Page.finish(dl, pg);
    return Bags.handle(ctx, pg), pg;
end

return Bags;
