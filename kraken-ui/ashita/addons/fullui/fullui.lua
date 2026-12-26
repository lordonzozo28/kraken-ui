--[[
  fullui -- Full UI's touch HUD for XI on Anything on the iPhone (Ashita v4 addon).

    While Full UI is on (xi.ui.fullui() > 0; /fullui on|both), and only then:
      - a party rail across the band's top on every page (xi.panel.strip): HP / MP / TP cards, tap to
        target, swipe across for the alliance
      - band pages after the job's own: Chat, Targets, Menu, Bags (xi.panel.page); the job's own pages
        (the band's FIGHT pages: archmage, meleeband...) stay first in the same switcher; a swipe across
        a page goes to the next or previous of Full UI's
      - the band as a sheet: on a Full UI page the rail's chevron (or a swipe up on it) pulls the band up
        over the game (xi.panel.expand) and back; down there (the band's own height, ctx.peek) the
        pages show a peek - the newest lines, the nearest targets, the first tiles - and a sub-view or
        an item's sheet pulls the band up by itself (back down when it closes)
      - notification banners over the band's foot (xi.panel.toast): tells, party invites, treasure
    With Full UI off it registers no page, no strip, no banner and reads no chat or packets: the band
    is as it was. Everything is drawn through xi_ui_ios (iOS dark look).

    Reads memory and incoming packets/lines only; acts by plain slash commands, the game's own
    targeting (xi.game.set_target_index) and its own menus (xi.ui.menu_open). Never sends a packet.
--]]

addon.name    = 'fullui';
addon.author  = 'Lord Onzozo';
addon.version = '0.1';
addon.desc    = 'Full UI: party rail, chat, targets, menu and bags as an iOS-style touch HUD in the band.';
addon.link    = '';

-- (hotfix 12-11f) Full UI's own notes (xi.log '[fullui...' lines: roe, float icons, combat ids, corepath, names...) went
-- only to the host's stderr (Documents/host64.log on the phone), never to fullui.log where they were promised. Each one
-- is now also appended to fullui.log beside the host's own lines (the same file, opened "a" a line at a time as the
-- host's fu_log does). Only where that file already exists (the phone's Documents); capped at 3000 lines a session.
do
    local home = os and os.getenv and os.getenv('HOME') or nil;
    local path = home and (home .. '/Documents/fullui.log') or nil;
    local f0 = path and io.open(path, 'r') or nil;
    if (f0) then f0:close(); end
    if (f0 and xi and type(xi.log) == 'function') then
        local raw, n = xi.log, 0;
        xi.log = function (s, ...)
            local r = raw(s, ...);
            if (n < 3000 and type(s) == 'string' and s:sub(1, 7) == '[fullui') then
                n = n + 1;
                local f = io.open(path, 'a');
                if (f) then f:write(os.date('%Y-%m-%d %H:%M:%S '), s, n == 3000 and ' (the last of this session\'s notes)' or '', '\n'); f:close(); end
            end
            return r;
        end
    end
end

local imgui = require('imgui');
local K = require('xi_ui_ios');
local G = require('xi_ui_game');
local Chat = require('xi_ui_chat');
local Demo = require('xi_ui_demo');   -- (fullui-video) /fullui demo | film on|off: stand-in names, chat hidden; off at every launch
local Rail = require('xi_ui_rail');
local Toast = require('xi_ui_toast');
local Compose = require('xi_ui_compose');   -- (r17g) the compose bar's purpose: a field's text is never said
local ChatPage = require('xi_ui_chatpage');
local Targets = require('xi_ui_targets');
local okm, MenuPage = pcall(require, 'xi_ui_menu');
local okb, BagsPage = pcall(require, 'xi_ui_bags');
local Float = require('xi_ui_float');
local okdr, Drive = pcall(require, 'xi_ui_drive');   -- (fullui-driver) game windows reached through the game's own menus
if (not okdr) then Drive = nil; end
local okfb, Fallback = pcall(require, 'xi_ui_fallback');   -- (fullui-driver) every fallback to the game's own UI, logged
if (not okfb) then Fallback = nil; end
-- (heal) session tapes: what Full UI reads, its packets and lines, recorded on the phone for the headless replay
local okTp, Tape = pcall(require, 'xi_ui_tape');
if (not okTp or type(Tape) ~= 'table') then Tape = nil; end
if (Tape) then pcall(Tape.wrap_all, G); end
local function tape_dir() return ((xi and xi.info and xi.info.root) or '') .. 'config/addons/fullui/tapes'; end
local function tape_start()
    if (not Tape or Tape.on or Float.cfg.tape == false or not (xi and xi.info and xi.info.root)) then return; end
    local me = ctx and ctx.party and ctx.party[1];
    pcall(Tape.start, tape_dir(), { addon = 'fullui', os = os.date('%Y-%m-%d %H:%M:%S'), screen = Float.screen, land = Float.land }, G.now);
    if (Tape.on) then pcall(Tape.wrap_all, G); end   -- (a namespace the host filled since the load: wrapped too)
end

local PAGES = {
    { name = 'Chat', mod = ChatPage, order = 201 },
    { name = 'Targets', mod = Targets, order = 202 },
};
if (okm and MenuPage) then PAGES[#PAGES + 1] = { name = 'Menu', mod = MenuPage, order = 203 }; end
if (okb and BagsPage) then PAGES[#PAGES + 1] = { name = 'Bags', mod = BagsPage, order = 204 }; end
-- (step B) the Magic and Abilities pages, from data: the floating popover's (not the band's pages)
local oka, Actions = pcall(require, 'xi_ui_actions')
local okl, Layout = pcall(require, 'xi_ui_layout')   -- (round 10) Full UI's settings
local oke, Equip = pcall(require, 'xi_ui_equip')   -- (round 10) our Equipment page
local okmp, MapPage = pcall(require, 'xi_ui_map')   -- (round 11) our Map page (what is around you)
local okt, Trusts = pcall(require, 'xi_ui_trusts')   -- (round 10) our Trusts page, from trustsets' data;
local okcp, ContentPage = pcall(require, 'xi_pg_content')   -- (fullui-sortie) the content layer: Sortie (xi_content + its modules)
if (not okcp or type(ContentPage) ~= 'table') then ContentPage = nil; end
local okgb, GearBuilder = pcall(require, 'xi_ui_gearbuilder')   -- (Gear Builder, phase 2) sets and rules for LuAshitacast

local on = false;
local floating = false;   -- layout V2: the floating layer over a taller picture (xi.panel.floating)
local ctx = { casting = {}, tsid = 0, tidx = 0, expanded = false, auto = false, peek = false, pages = {} };
ctx.Drive, ctx.Fallback = Drive, Fallback;   -- (fullui-driver)
-- (r17h) the master switch (/fullui drive on | off, Float.cfg.drive, off by default): the driver, its telemetry and the
-- host's pad / own / hold follow it. Off: no driver call at all (map2's behaviour)
-- (r17i) or on for one action (Drive.once: Items' "Try the new Drop (beta)"), cfg.drive untouched; never in safe mode
local function drive_on() return Drive ~= nil and Float.cfg ~= nil and (Float.cfg.drive == true or (Drive.once_on ~= nil and Drive.once_on())) and not (Float.safe and Float.safe()); end
local function drive_sync()
    local want = drive_on();
    if (Drive) then Drive.enabled = want; end
    if (ctx.drive_was ~= want) then
        ctx.drive_was = want;
        if (xi and xi.ui and xi.ui.drive) then pcall(xi.ui.drive, want); end
        if (xi and xi.log) then pcall(xi.log, '[fullui] menu driver ' .. (want and 'on' or 'off')); end
        if (want and not ctx.routes_loaded) then ctx.routes_loaded = true; pcall(Drive.load); end   -- (fullui-driver) the menu edges seen before
    end
end
local strip_h, toast_up, toast_h = 0, false, nil;
local OURS = {};
for _, p in ipairs(PAGES) do OURS[p.name] = true; end

-------------------------------------------------------------------------------- the sheet

local function current_page()
    if (not (xi.panel and xi.panel.current)) then return nil; end
    local ok, n = pcall(xi.panel.current);
    return ok and n or nil;
end

-- the band up over the game (on) or back; auto: opened by a sub-view or an item's sheet, so it goes back
-- down when that closes (ctx.collapse_auto)
function ctx.expand(want, auto)
    if (floating) then return; end   -- (the floating layout: popovers, no band to raise)
    want = want and true or false;
    if (want == ctx.expanded) then
        if (want and not auto) then ctx.auto = false; end
        return;
    end
    ctx.expanded = want;
    ctx.auto = want and (auto and true or false) or false;
    if (xi.panel.expand) then pcall(xi.panel.expand, want); end
end
function ctx.collapse_auto() if (ctx.expanded and ctx.auto) then ctx.expand(false); end end

-------------------------------------------------------------------------------- the keyboard

-- the chat line and the keyboard open, then the line prefilled once the game says it is open
local pending;
function ctx.compose(prefix)
    if (not (xi and xi.ui and xi.ui.type)) then return; end
    -- (r17g, r17i-tray) the one compose path (xi_ui_compose C.begin): chat to the queue, a field back here, never sent
    local _, _, line = Compose.begin(xi.ui, prefix, G.now());
    pending = line and { text = line, until_t = G.now() + 3 } or nil;
    -- (r17d3) the last channel typed on (the Chat page's pencil on All / Battle opens on it)
    if (prefix and prefix:match('^/%a+%d? ') and not prefix:match('^/fullui')) then ctx.last_prefix = prefix; end
end

local function pump_compose()
    if (pending == nil) then return; end
    if (G.now() > pending.until_t) then pending = nil; return; end
    if (not (xi.chat and xi.chat.input)) then pending = nil; return; end
    local ok, _, open = pcall(xi.chat.input);
    if (ok and open) then
        if (pending.text ~= '') then pcall(xi.chat.set_input, pending.text); end
        pending = nil;
    end
end

-------------------------------------------------------------------------------- pages

function ctx.select(name)
    if (floating) then Float.open(name, ctx); return; end
    if (xi.panel.select) then pcall(xi.panel.select, name); end
end

function ctx.open_treasure()
    if (ctx.pages.Treasure) then ctx.select('Treasure'); return; end   -- (group pack) the pool's own page: Lot / Pass
    if (BagsPage and BagsPage.show_treasure) then BagsPage.show_treasure(); end
    ctx.select('Bags');
end

-- a game window opened from a page: the band back down first, so the lifted menu shows over it
-- (round 16) watched: the phone's log showed some names (search, linkshel, synthesi, currency) open nothing,
-- a tap that did nothing at all. Any game window in front within 1.5 s is a success; else a banner says so
-- and the log keeps the name, so a wrong name is never silent again.
local menu_watch = nil;   -- { name, label, t }
-- (r17g) own: the game's window as it is (not replaced by a page; Full UI's Back over it); the host opens it at its own
-- point of the frame (queued), never inside this call
function ctx.open_menu(name, label, own, dopts)
    ctx.expand(false);
    Float.pop = nil;
    if (Fallback and drive_on()) then Fallback.mark('ours', name); end
    -- (fullui-driver) through the game's own menus, as a player: the pad's Main Menu, then a row of each menu on the way.
    -- A window with no known way falls to the host's cold open, which takes only the names proven safe
    if (drive_on() and Drive.available()) then
        local started, why = Drive.open(name, { own = own == true, label = label or name, cursor = dopts and dopts.cursor, done = function (ok, w)
            if (not ok and not dopts) then pcall(Toast.push, { kind = 'info', who = label or name, text = 'Could not open it through the game\'s menu (' .. tostring(w) .. ').' }); end
            if (dopts and dopts.done) then pcall(dopts.done, ok, w); end
        end });
        if (started) then menu_watch = nil; return; end
        if (xi and xi.log) then pcall(xi.log, ('[fullui] menu driver: %s not driven (%s)'):format(tostring(name), tostring(why))); end
        if (dopts) then   -- (roe) only through the game's menus: never the cold open below
            if (Fallback) then Fallback.note('refused', name, why, { label = label }); end
            if (dopts.done) then pcall(dopts.done, false, why); end
            return;
        end
        if (why and why:find('another game window', 1, true)) then
            pcall(Toast.push, { kind = 'info', who = label or name, text = 'Close the game\'s window first.' });
            if (Fallback) then Fallback.note('refused', name, why, { label = label }); end
            return;
        end
    end
    if (dopts) then if (dopts.done) then pcall(dopts.done, false, 'the menu driver is off'); end return; end   -- (roe) never cold
    local asked = false;
    if (xi and xi.ui and xi.ui.menu_open) then
        local ok, r = pcall(xi.ui.menu_open, name, own == true);
        asked = ok and r ~= false;
    end
    menu_watch = asked and { name = name, label = label or name, t = G.now() } or nil;
    -- (r17g-map2) the host opens only the game windows the phone has opened safely: any other is refused, said here
    if (not asked) then
        pcall(Toast.push, { kind = 'info', who = label or name, text = 'Open it from the game\'s own menu.' });
        if (Fallback and drive_on()) then Fallback.note('refused', name, 'no way known and not safe to open cold', { label = label }); end
    end
end

-- (roe) a game window reached ONLY through the game's own menus (never opened cold): the menu driver on for this one
-- action (as the NPC Trade), the drive started the next frame once it is on (ctx.driven_tick), the game's window shown
-- as it is (own) and, with opts.cursor, the cursor on that row. The driver not coming on (no pad here, safe mode, a
-- controller): nothing opened, opts.hint said (the way by hand). opts: { cursor, hint, done(ok, why) }
ctx.driven = nil;   -- { name, label, opts, t }
function ctx.open_driven(name, label, opts)
    opts = opts or {};
    if (Drive == nil or Drive.once_start == nil or (Float.safe and Float.safe())) then
        pcall(Toast.push, { kind = 'info', who = label or name, text = opts.hint or 'Open it from the game\'s own menu.', ttl = 6 });
        return false;
    end
    ctx.expand(false);
    Float.pop = nil;
    Drive.once_start(30, label or name);
    ctx.driven = { name = name, label = label or name, opts = opts, t = G.now() };
    if (xi and xi.log) then pcall(xi.log, ('[fullui] %s: the game\'s own menus to %s (driver on for this one action)'):format(tostring(label or name), tostring(name))); end
    return true;
end
function ctx.driven_tick()
    local p = ctx.driven;
    if (p == nil or Drive == nil) then return; end
    if (Drive.available()) then
        ctx.driven = nil;
        local o = p.opts;
        ctx.open_menu(p.name, p.label, true, { cursor = o.cursor, done = function (ok, w)
            if (Drive.once_end) then Drive.once_end(); end
            if (not ok) then pcall(Toast.push, { kind = 'info', who = p.label, text = ('Could not open it through the game\'s menu (%s). %s'):format(tostring(w), o.hint or ''), ttl = 6 }); end
            if (o.done) then pcall(o.done, ok, w); end
        end });
    elseif (G.now() - p.t > 1.0) then
        ctx.driven = nil;
        if (Drive.once_end) then Drive.once_end(); end
        if (xi and xi.log) then pcall(xi.log, ('[fullui] %s: the menu driver did not come on: the way by hand said'):format(tostring(p.label))); end
        pcall(Toast.push, { kind = 'info', who = p.label, text = p.opts.hint or 'Open it from the game\'s own menu.', ttl = 6 });
    end
end

function ctx.menu_watch_step(front, now)
    local w = menu_watch;
    if (w == nil) then return nil; end
    if (type(front) == 'string' and front ~= '') then
        menu_watch = nil;
        if (xi and xi.log) then pcall(xi.log, '[fullui] menu open ok: ' .. w.name .. ' -> ' .. front); end
        return 'ok';
    end
    if (now - w.t > 1.5) then
        menu_watch = nil;
        if (xi and xi.log) then pcall(xi.log, '[fullui] menu open failed: ' .. w.name .. ' (nothing in front after 1.5 s)'); end
        pcall(Toast.push, { kind = 'info', who = w.label, text = 'The game did not open it. Try the game\'s own menu.' });
        if (Fallback and drive_on()) then Fallback.note('refused', w.name, 'the game opened nothing in 1.5 s', { label = w.label }); end
        return 'failed';
    end
    return nil;
end

local function watch_menu()
    -- (hot-range) the game's main menu asked (xi_ui_menu.open_game_menu): checked each frame
    local Mn = package.loaded['xi_ui_menu'];
    if (type(Mn) == 'table' and Mn.gm and Mn.game_menu_tick and xi and xi.ui and xi.ui.lifted) then
        local okl, _, _, _, _, _, fr = pcall(xi.ui.lifted);
        Mn.game_menu_tick(okl and type(fr) == 'string' and fr or '');
    end
    if (menu_watch == nil or not (xi and xi.ui and xi.ui.lifted)) then return; end
    local ok, _, _, _, _, _, front = pcall(xi.ui.lifted);
    ctx.menu_watch_step(ok and front or nil, G.now());
end

-- per-frame reads shared by the rail and the pages
local function refresh()
    ctx.party = G.party();
    if (ContentPage) then pcall(ContentPage.tick, ctx); end   -- (fullui-sortie) a run starts / ends with the zone
    if (ctx.pages.Travel and ctx.pages.Travel.tick) then pcall(ctx.pages.Travel.tick); end   -- (the base) a travel piece's equip / use / put back goes on with the page shut
    if (ctx.pages.Macros and ctx.pages.Macros.tick) then pcall(ctx.pages.Macros.tick); end   -- (pg-macro) a macro's lines go on with the page shut
    if (ctx.pages.Trusts and ctx.pages.Trusts.tick) then pcall(ctx.pages.Trusts.tick); end   -- (pg-social) a saved party's summoning goes on with the page shut
    if (okgb and GearBuilder and GearBuilder.tick) then pcall(GearBuilder.tick, ctx); end   -- (r17n) a job switched to Gear Builder: /lac load GearBuilder after a job change
    if (ctx.pages.Search and ctx.pages.Search.tick) then pcall(ctx.pages.Search.tick); end   -- (pg-social) Search's Check: /check <t> once the target is set
    do local okGq, Gq = pcall(require, 'xi_ui_group'); if (okGq and type(Gq) == 'table' and Gq.tick) then pcall(Gq.tick); end end   -- (r17k) Lot all / Pass all, one slot per 0.5 s
    ctx.ally = G.alliance();
    ctx.tidx, ctx.tsid = G.target();
    ctx.castpct = G.castbar();
    if (ctx.castpct == nil) then ctx.mycast = nil; end
    -- casting lines age out after 6 s
    local now = G.now();
    for i = #ctx.casting, 1, -1 do
        local c = ctx.casting[i];
        c.ago = math.floor(now - c.t);
        if (now - c.t > 6) then table.remove(ctx.casting, i); end
    end
    ctx.mobs, ctx.buffs, ctx.party_buffs = nil, nil, nil;
end

local frame_seen, refreshed = -1, -1;
local function begin(w)
    K.frame(w);
    local now = G.now();
    if (frame_seen ~= K.frame_no or now - refreshed > 0.1) then
        frame_seen, refreshed = K.frame_no, now;
        refresh();
        pcall(watch_menu);
    end
end

local PEEK_H = 160;   -- a page this short or shorter (the band at its own height) shows a peek
local function draw_page(p, w, h)
    begin(w);
    ctx.swiped = nil;
    ctx.peek = (not ctx.expanded) and h < PEEK_H;
    local ok, err = pcall(p.mod.draw, ctx, w, h);
    if (not ok) then   -- (round 12: to the log, not the screen)
        if (Float.fail) then Float.fail('page ' .. tostring(p.name), err); end
    end
    if (ctx.swiped) then
        for i, q in ipairs(PAGES) do
            if (q == p) then
                local to = PAGES[i + ((ctx.swiped == 'left') and 1 or -1)];
                if (to) then ctx.select(to.name); end
            end
        end
    end
end

-- (round 12) the layer failing as a whole: nothing of ours takes a finger (the game has them all), the log once per
-- message; 3 frames running and the session goes to safe mode (round 9's layer), a banner says so
local fail_run, fail_seen = 0, {};
local function layer_failed(err)
    if (xi and xi.panel and xi.panel.hits) then pcall(xi.panel.hits, {}); end
    local msg = tostring(err):sub(1, 240);
    if (not fail_seen[msg]) then fail_seen[msg] = true; if (xi and xi.log) then pcall(xi.log, '[fullui] the layer failed: ' .. msg); end end
    if (Float.on_error) then pcall(Float.on_error, 'layer', err); end
    if (Tape and Tape.on) then pcall(Tape.event, 'err', 'layer', msg); end
    fail_run = fail_run + 1;
    if (fail_run >= 3 and not Float.safe()) then
        Float.auto_safe = true;
        if (xi and xi.log) then pcall(xi.log, '[fullui] safe mode for this session (the layer failed 3 frames running)'); end
        pcall(Toast.push, { kind = 'info', who = 'Full UI', text = 'Error: now in safe mode. /fullui safe off' });
    end
end

local draw_strip_body;
local function draw_strip(w, h)
    -- (heal) a tape's sample frame around the drawing: the calls it makes, noted
    if (Tape and Tape.on) then pcall(Tape.frame); end
    draw_strip_body(w, h);
    G.frame_end();   -- (hot-heat) between frames every read is fresh again
    if (Tape and Tape.on) then pcall(Tape.flush); end
end
-- (r17o) the one "in game" gate every piece of our chrome obeys: the host's login status 2 (a character in a zone,
-- not zoning). Zoning, logging out, the lobby: nothing of ours is drawn (the host puts Full UI aside before the game)
-- iOS's own pieces of ours (xi_ui_native) taken down: a frame that says none (each one up last frame gets its hide)
local function native_down(w, h)
    local okN, Nat = pcall(require, 'xi_ui_native');
    if (okN and type(Nat) == 'table' and Nat.begin and Nat.finish) then pcall(Nat.begin, w or 0, h or 0, Float.cfg, false); pcall(Nat.finish); end
end
local function chrome_ok()
    if (not (xi and xi.game and xi.game.login_status)) then return true; end
    local ok, st = pcall(xi.game.login_status);
    return (not ok) or st == nil or tonumber(st) == 2;
end
Float.chrome_ok = chrome_ok;
draw_strip_body = function (w, h)
    begin(w);
    if (not chrome_ok()) then   -- (nothing drawn, nothing of ours takes a finger: the game has them all)
        if (xi and xi.panel and xi.panel.hits) then pcall(xi.panel.hits, {}); end
        native_down(w, h);
        return;
    end
    if (floating) then   -- layout V2: everything floats over the picture (w, h: the picture)
        local ok, err = pcall(Float.draw, ctx, w, h);
        if (Float.say_line) then print(Float.say_line); Float.say_line = nil; end   -- (curate 2) the first run's one line, a reply as /fullui's
        if (not ok) then layer_failed(err); else fail_run = 0; end
        return;
    end
    local want = Rail.strip_height(K.compact);
    if (want ~= strip_h) then strip_h = want; xi.panel.strip(draw_strip, strip_h); end
    ctx.can_expand = OURS[current_page() or ''] == true;
    pcall(Rail.draw, ctx, w, h);
end

local function draw_toast(w, h)
    begin(w);
    pcall(Toast.draw, ctx, w, h);
end

-------------------------------------------------------------------------------- events (only while on)

local function on_text(e)
    if (not on or e == nil) then return; end
    if (Tape and Tape.on) then pcall(Tape.event, 'text', e.mode, e.message); end
    local me = ctx.party and ctx.party[1] and ctx.party[1].name or nil;
    local entry = Chat.add(e.mode, e.message, me);
    -- (r17n) what LuAshitacast and the Gear Builder engine say they loaded: the page's state reads it
    if (okgb and GearBuilder and GearBuilder.on_line and type(e.message) == 'string' and (e.message:find('LuAshitacast', 1, true) or e.message:find('Builder', 1, true))) then pcall(GearBuilder.on_line, Chat.clean(e.message)); end
    if (ContentPage) then pcall(ContentPage.text, e.mode, e.message, me); end   -- (fullui-sortie)
    if (entry and ctx.pages.History and ctx.pages.History.on_line) then pcall(ctx.pages.History.on_line, entry); end   -- (pg-macro) this session's tells / loot / gil / kills, in memory
    if (floating) then Float.add_line(entry, me); end
    -- (pg-loot) an item / key item / gil obtained, a pool win or loss: the loot text beside the player
    if (floating and entry and entry.text and entry.who == nil and entry.ch ~= 'tell' and Float.loot_on and Float.loot_on()) then Float.LootFloat.opts.exp, Float.LootFloat.opts.gil = Float.cfg.loot_exp ~= false, Float.cfg.loot_gil ~= false; pcall(Float.LootFloat.text, entry.text, me, e.mode); end
    if (entry and entry.ch == 'tell' and not entry.own and entry.who and not Demo.on) then   -- (fullui-video) no tell toasts while filming
        Toast.push({ kind = 'tell', who = entry.who, text = entry.text });
    end
    -- a party invite as a line too (if the packet was missed)
    if (entry and entry.ch == 'system' and entry.text) then
        local who = entry.text:match('^(%S+) invites you to') or entry.text:match('^(%S+) has invited you');
        if (who) then Toast.push({ kind = 'invite', who = who }); end
    end
end

local pool_seen = {};
local okGp, Group = pcall(require, 'xi_ui_group');   -- (group pack) frames, one-tap casts, timers, treasure, phrases
if (not okGp or type(Group) ~= 'table') then Group = nil; end
local okIn, Inspect = pcall(require, 'xi_ui_inspect');   -- (pg-world) the Check / Wide Scan pages' reads (incoming only)
if (not okIn or type(Inspect) ~= 'table') then Inspect = nil; end
local okMk, Market = pcall(require, 'xi_ui_market');   -- (economy) the shop / trade / bazaar / delivery / auction readers
if (not okMk or type(Market) ~= 'table') then Market = nil; end
local okAx, Action = pcall(require, 'xi_action');   -- the 0x028 parser the compact combat column reads (xi_ui_combatfmt, F.combat_packet)
if (not okAx or type(Action) ~= 'table') then Action = nil; end
local okRl, RoeLive = pcall(require, 'xi_ui_roelive');   -- (roe2) Records of Eminence, live (read only; Set / Remove through xi_ui_send)
if (not okRl or type(RoeLive) ~= 'table') then RoeLive = nil; end
local okPk, Packets = pcall(require, 'xi_ui_packets');   -- (packets lane) warps / AH / merits: the live state they act on
if (not okPk or type(Packets) ~= 'table') then Packets = nil; end
local function on_packet_out(e) if (on and Tape and Tape.on and e) then pcall(Tape.event, 'out', e.id, e.data); end if (on and Market) then pcall(Market.packet, 'out', e); end if (on and Packets and e) then pcall(Packets.packet, 'out', e, ctx); end end
local function on_packet(e)
    if (not on or e == nil) then return; end
    if (Tape and Tape.on) then pcall(Tape.event, 'pkt', e.id, e.data); end
    if (Market) then pcall(Market.packet, 'in', e); end
    if (Packets) then pcall(Packets.packet, 'in', e, ctx); end   -- (packets lane)
    if (Group and (e.id == 0x028 or e.id == 0x029)) then pcall(Group.on_packet, e.id, e.data); end   -- (group pack) buff / debuff timers
    -- (fi2) the beats by the game's message ids (xi_ui_lootfloat): 0x029 a level, a skill up, your KO; 0x0D3 your lot / pass
    if ((e.id == 0x029 or e.id == 0x0D3) and floating and Float.loot_on and Float.loot_on() and Float.LootFloat and Float.LootFloat.packet29) then
        local me_sid = ctx.party and ctx.party[1] and ctx.party[1].sid or 0;
        pcall(e.id == 0x029 and Float.LootFloat.packet29 or Float.LootFloat.lot_packet, e.data or '', me_sid);
    end
    if (ctx.pages.Progress and ctx.pages.Progress.on_packet) then pcall(ctx.pages.Progress.on_packet, 'in', e.id, e.data); end   -- (the base) quest / mission / currency reads
    if (e.id == 0x056 and floating and Float.loot_on and Float.loot_on() and Float.LootFloat and Float.LootFloat.progress_packet) then   -- (fi2) a quest / mission change as a float
        local okD, Dp = pcall(require, 'xi_pg_progress_data');
        if (okD and not (ctx.pages.Progress and ctx.pages.Progress.on_packet)) then pcall(Dp.on_packet, 'in', e.id, e.data); end   -- (its ports read here when the page is not)
        if (okD) then pcall(Float.LootFloat.progress_packet, e.id, Dp); end
    end
    if (Inspect and (e.id == 0x0C9 or e.id == 0x0F4 or e.id == 0x0F6 or e.id == 0x00A)) then pcall(Inspect.on_packet, e.id, e.data, G.now()); end   -- (pg-world) check / wide scan reads
    if (e.id == 0x041 and ctx.pages.Friends and ctx.pages.Friends.on_packet) then pcall(ctx.pages.Friends.on_packet, 'in', e.id, e.data); end   -- (pg-social) the blacklist (read only)
    if (e.id == 0x028 and Action) then pcall(Action.feed, e.data); end   -- the action parser (xi_action): the combat column; read only
    if (e.id == 0x028) then
        local a = G.parse_action(e.data);
        if (a == nil) then return; end
        local mysid = ctx.party and ctx.party[1] and ctx.party[1].sid or 0;
        -- (round 10) a weapon skill by anyone in the party: the dock's chain capsule (its window 3 - 9.5 s after)
        if (a.cat == 3 and a.param and a.param > 0) then
            local inparty = false;
            for _, m in ipairs(ctx.party or {}) do if (m.sid == a.actor) then inparty = true; end end
            if (inparty) then ctx.chain = { who = G.name_by_sid(a.actor), ws = G.ability_name(a.param), t = G.now() }; end
        end
        if (a.actor == mysid) then
            if (a.kind == 'cast') then ctx.mycast = a.name; end
            -- (r17r2) a trust spell of ours finished: the trusts page's id map (which spell called which member)
            if (a.cat == 4 and a.param) then local Tr = package.loaded['xi_ui_trusts']; if (type(Tr) == 'table' and Tr.on_cast) then pcall(Tr.on_cast, a.param, G.now()); end end
            return;
        end
        for i = #ctx.casting, 1, -1 do
            if (ctx.casting[i].sid == a.actor) then table.remove(ctx.casting, i); end
        end
        if (a.kind == 'cast' or a.kind == 'ready' or a.kind == 'item') then
            local who = G.name_by_sid(a.actor);
            if (who) then
                local hostile = (a.actor >= 0x01000000);
                table.insert(ctx.casting, 1, { sid = a.actor, who = who, what = a.name, kind = a.kind, hostile = hostile, t = G.now() });
                while (#ctx.casting > 4) do table.remove(ctx.casting); end
            end
        end
    elseif (e.id == 0x0DC) then
        -- a party invite: the inviter's name at 0x0C (16 bytes)
        local name = (e.data or ''):sub(13, 28):match('^[^%z]*');
        if (name and name ~= '') then Toast.push({ kind = 'invite', who = name }); end
    elseif (e.id == 0x02D) then
        -- (r17p1) a kill's message: EXP / limit / capacity points (and their chains) as floats, keyed on the message id
        if (floating and Float.loot_on and Float.loot_on() and Float.LootFloat and Float.LootFloat.packet) then
            local me_sid = ctx.party and ctx.party[1] and ctx.party[1].sid or 0;
            Float.LootFloat.opts.exp, Float.LootFloat.opts.gil = Float.cfg.loot_exp ~= false, Float.cfg.loot_gil ~= false;
            pcall(Float.LootFloat.packet, e.data or '', me_sid);
        end
    elseif (e.id == 0x0D2) then
        -- an item into the treasure pool: a banner (the pool itself is read from memory)
        local data = e.data or '';
        local id = G.bits(data, 0x10 * 8, 16);
        local old = data:byte(0x16) or 0;   -- 0x15: already in the pool (sent again on zoning)
        if (id > 0 and id ~= 65535 and old == 0) then
            local name = G.item_name(id);
            local n = #G.treasure();
            -- (pg-loot) floating: the loot text beside the player (xi_ui_lootfloat) in place of the top-middle banner
            if (floating and Float.loot_on and Float.loot_on()) then
                Float.LootFloat.remember(id, name);
                Float.LootFloat.push({ kind = 'pool', name = name, id = id });
            else
                Toast.push({ kind = 'treasure', text = (n > 1) and (name .. ' (+' .. (n - 1) .. ' more)') or name });
            end
        end
    end
end

-------------------------------------------------------------------------------- on / off

local function is_floating()
    if (not (xi and xi.panel and xi.panel.floating)) then return false; end
    local ok, f = pcall(xi.panel.floating);
    return ok and f == true;
end

-- the band's pages: Full UI's own only in the band layout (floating: in the popover instead)
local pages_up = false;
local function set_pages(want)
    if (want == pages_up) then return; end
    pages_up = want;
    for _, p in ipairs(PAGES) do
        if (want) then xi.panel.page(p.name, function (w, h) draw_page(p, w, h); end, p.order);
        else xi.panel.remove(p.name); end
    end
end

-------------------------------------------------------------------------------- (round 12) the self-check

-- once each time Full UI comes on: which host calls and which pictures this app has, to fullui.log (and /fullui
-- check to the chat). Nothing in it acts; a missing piece is a line here, and its surface falls back.
local CALLS = {
    ui = { 'fullui', 'lifted', 'press', 'type', 'keyboard', 'confirm_attack', 'menu_open', 'classic', 'haptic', 'game_menu' },
    panel = { 'strip', 'floating', 'hits', 'float_page', 'safe_top', 'avoid', 'font', 'trusts', 'expanded' },
    chat = { 'input', 'set_input' },
    game = { 'set_target_index', 'entity_by_server_id' },
};
local function self_check(to_chat)
    local missing, have = {}, 0;
    for ns, names in pairs(CALLS) do
        for _, n in ipairs(names) do
            if (xi and xi[ns] and type(xi[ns][n]) == 'function') then have = have + 1; else missing[#missing + 1] = ns .. '.' .. n; end
        end
    end
    table.sort(missing);
    local art = {};
    local okA, Art = pcall(require, 'xi_ui_art');
    local okI, XI = pcall(require, 'xi_icons');
    art[#art + 1] = 'icons ' .. ((okI and type(XI) == 'table') and 'yes' or 'no');
    if (okA and Art and Art.action) then
        local found = 0;
        for _, a in ipairs({ { 'ma', 'Fire' }, { 'ma', 'Cure' }, { 'ja', 'Provoke' }, { 'ws', 'Savage Blade' } }) do
            local ok, r = pcall(Art.action, a[1], a[2]);
            if (ok and r ~= nil) then found = found + 1; end
        end
        art[#art + 1] = ('action pictures %d of 4'):format(found);
    end
    local okF, fe = pcall(function () return ashita and ashita.fs and ashita.fs.exists and
        ashita.fs.exists(('%s\\addons\\trustsets\\assets\\portraits\\_role_healer.png'):format(AshitaCore:GetInstallPath())); end);
    art[#art + 1] = 'trust portraits ' .. ((okF and fe) and 'yes' or 'no');
    local fonts = {};
    for _, wt in ipairs({ 'regular', 'semibold', 'bold' }) do
        local ok, f = pcall(function () return xi.panel.font(wt); end);
        fonts[#fonts + 1] = wt .. ((ok and f ~= nil) and '' or ' (none)');
    end
    local line = ('self-check: %d host calls, missing: %s; %s; fonts %s; safe %s'):format(have,
        (#missing > 0) and table.concat(missing, ', ') or 'none', table.concat(art, ', '), table.concat(fonts, ' '), tostring(Float.safe and Float.safe() or false));
    if (xi and xi.log) then pcall(xi.log, '[fullui] ' .. line); end
    if (to_chat) then print('[fullui] ' .. line); end
    return line;
end

local function enable()
    if (on) then return; end
    on = true;
    for _, p in ipairs(PAGES) do ctx.pages[p.name] = p.mod; end
    if (oka and Actions) then ctx.pages.Magic, ctx.pages.Abilities, ctx.pages.Actions = Actions.Magic, Actions.Abilities, Actions.Actions; Actions.flog = function (s) if (xi and xi.log) then pcall(xi.log, '[fullui actions] ' .. s); end end; end
    if (okl and Layout) then ctx.pages.Layout = Layout; Layout.flog = function (s) if (xi and xi.log) then pcall(xi.log, '[fullui] ' .. s); end end; end
    if (oke and Equip) then ctx.pages.Equipment = Equip; Equip.flog = function (s) if (xi and xi.log) then pcall(xi.log, '[fullui equip] ' .. s); end end; end
    do local okpk, Pk = pcall(require, 'xi_ui_itempick'); if (okpk and type(Pk) == 'table' and Pk.handle) then ctx.pages['Pick items'] = Pk; end end   -- (actions) the one item picker (a flow opens it: Pick.open)
    do local okw, Wm = pcall(require, 'xi_ui_world'); if (okw and type(Wm) == 'table' and Wm.page) then ctx.pages['Game window'] = Wm.page; end end   -- (the base) Config, Macros, Search ... in the page frame
    if (okmp and MapPage) then ctx.pages.Map = MapPage; ctx.map_page = MapPage; MapPage.flog = function (s) if (xi and xi.log) then pcall(xi.log, '[fullui map] ' .. s); end end; end
    for pname, lib in pairs({ Progress = 'xi_pg_progress', Travel = 'xi_pg_travel', Tray = 'xi_pg_tray', Party = 'xi_pg_party', Treasure = 'xi_pg_treasure', Macros = 'xi_pg_macro', History = 'xi_pg_history', Standing = 'xi_pg_standing', ['Records of Eminence'] = 'xi_pg_roe', Search = 'xi_pg_search', Friends = 'xi_pg_social', Config = 'xi_pg_config', Merits = 'xi_pg_merits' }) do   -- (packets lane) Merits   -- (fullui-config) Config   -- (pg-social) Search, Friends   -- (pg-status) Standing   -- (pg-macro) Macros, History   -- (group pack) Party, Treasure   -- (the base) the journey pages
        local okp, m = pcall(require, lib);
        if (not okp and xi and xi.log) then pcall(xi.log, '[fullui] ' .. lib .. ' did not load: ' .. tostring(m):sub(1, 200)); end
        if (not okp and os.getenv('PGTRACE')) then io.stderr:write(lib .. ': ' .. tostring(m) .. '\n'); end
        if (okp and type(m) == 'table') then ctx.pages[pname] = m; m.flog = function (t) if (xi and xi.log) then pcall(xi.log, '[fullui ' .. pname:lower() .. '] ' .. t); end end end
    end
    for pname, lib in pairs({ Check = 'xi_pg_check', Scan = 'xi_pg_scan', Synthesis = 'xi_pg_synth' }) do   -- (pg-world) the world pages: Check (gear, bazaar), Wide Scan, the Synthesis launcher
        local okp, m = pcall(require, lib);
        if (not okp and xi and xi.log) then pcall(xi.log, '[fullui] ' .. lib .. ' did not load: ' .. tostring(m):sub(1, 200)); end
        if (okp and type(m) == 'table') then ctx.pages[pname] = m; end
    end
    ctx.open_game = function (what) local Mn = ctx.pages.Menu; if (Mn and Mn.open_game) then Mn.open_game(ctx, (what == 'currencies') and 'currency' or what, what); end end;
    if (ContentPage) then pcall(ContentPage.install, ctx); end   -- (fullui-sortie)
    if (okgb and GearBuilder) then ctx.pages['Gear Builder'] = GearBuilder; GearBuilder.flog = function (s) if (xi and xi.log) then pcall(xi.log, '[fullui gearbuilder] ' .. s); end end; GearBuilder.GB.flog = GearBuilder.flog; GearBuilder.GB.cmd = function (s) G.cmd(s); end; end
    if (okt and Trusts) then ctx.pages.Trusts = Trusts; Trusts.flog = function (s) if (xi and xi.log) then pcall(xi.log, '[fullui trusts] ' .. s); end end; end
    floating = is_floating();
    pcall(self_check);
    set_pages(not floating);
    strip_h = Rail.strip_height(false);
    xi.panel.strip(draw_strip, strip_h);
    ashita.events.register('text_in', 'fullui_text', on_text);
    ashita.events.register('packet_in', 'fullui_packet', on_packet);
    ashita.events.register('packet_out', 'fullui_packet_out', on_packet_out);
    tape_start();   -- (heal)
end

local function disable()
    if (not on) then return; end
    on = false;
    ctx.expand(false);
    set_pages(false);
    if (xi.panel.float_page) then pcall(xi.panel.float_page); end
    if (xi.panel.hits) then pcall(xi.panel.hits, {}); end
    floating = false;
    native_down(0, 0);   -- (r17o) put aside before the game: no piece of ours left up on the title screen
    xi.panel.strip(nil);
    if (toast_up) then xi.panel.toast(nil); toast_up = false; end
    ashita.events.unregister('text_in', 'fullui_text');
    ashita.events.unregister('packet_in', 'fullui_packet');
    ashita.events.unregister('packet_out', 'fullui_packet_out');
    Toast.queue = {};
    pending = nil;
    if (Tape and Tape.on) then pcall(Tape.stop, 'off'); end   -- (heal)
    do local okW, Wp = pcall(require, 'xi_warp'); if (okW and type(Wp) == 'table' and Wp.stop_all) then pcall(Wp.stop_all, 'Full UI off'); end end   -- (r17l) a warp half way: undone
end

local function mode()
    if (not (xi and xi.ui and xi.ui.fullui)) then return 0; end
    local ok, m, away = pcall(xi.ui.fullui);
    return ok and tonumber(m) or 0, ok and tonumber(away) or 0;   -- (r17o) away: put aside before the game
end

-- (r17d1) on by itself after login (xi_ui_start: the saved choice, never before the game, never with a broken layer)
local okS, Start = pcall(require, 'xi_ui_start');
if (not okS) then Start = nil; end
local start_st, start_path = nil, nil;
local function in_game()
    local ok, r = pcall(function ()
        local mm = AshitaCore:GetMemoryManager();
        local party, player = mm:GetParty(), mm:GetPlayer();
        local name = party:GetMemberName(0);
        return party:GetMemberIsActive(0) ~= 0 and type(name) == 'string' and name ~= '' and (tonumber(party:GetMemberZone(0)) or 0) > 0
            and (tonumber(player:GetMainJob()) or 0) > 0;
    end);
    return ok and r == true;
end
-- (r17r3) the three modes (xi_ui_mode): Touch (Full UI on), Touch Controller (off: the original layout), Game (off,
-- and nothing of ours on screen where the app can hide it); one saved choice, start.txt kept in step with it
local okM, UiMode = pcall(require, 'xi_ui_mode');
if (not okM) then UiMode = nil; end
local ui_mode, mode_path, game_applied = nil, nil, nil;
local function mode_load()
    if (UiMode == nil or ui_mode ~= nil) then return; end
    local root = (xi and xi.info and xi.info.root) or '';
    mode_path = root .. 'config/addons/fullui/mode.txt';
    ui_mode = UiMode.read(mode_path, Start and Start.read(root .. 'config/addons/fullui/start.txt') or true);
end
local function mode_save(m)
    if (UiMode == nil or m == nil) then return; end
    ui_mode = m;
    if (xi and xi.fs and xi.fs.mkdir and mode_path) then pcall(xi.fs.mkdir, mode_path:match('^(.*)/[^/]*$')); end
    UiMode.write(mode_path, m);
end
local function start_frame()
    if (Start == nil) then return; end
    if (start_st == nil) then
        start_path = ((xi and xi.info and xi.info.root) or '') .. 'config/addons/fullui/start.txt';
        start_st = Start.new(Start.read(start_path));
    end
    mode_load();
    local md, away = mode();
    local act = Start.step(start_st, { now = (xi and xi.clock) and xi.clock() or os.clock(), mode = md, away = away, in_game = in_game(), missing = Start.missing(xi),
        failed = (Float.auto_safe == true) });
    if (act.log and xi and xi.log) then pcall(xi.log, '[fullui] ' .. act.log); end
    if (act.save) then
        if (xi and xi.fs and xi.fs.mkdir) then pcall(xi.fs.mkdir, start_path:match('^(.*)/[^/]*$')); end
        Start.write(start_path, act.save == 'on');
        -- (r17r3) the player turned Full UI on or off another way: the mode follows (on Touch, off Touch Controller)
        if (UiMode and ui_mode) then
            local nm = UiMode.follow(ui_mode, act.save);
            if (nm ~= ui_mode) then mode_save(nm); if (xi and xi.log) then pcall(xi.log, '[fullui] mode: ' .. nm .. ' (Full UI turned ' .. act.save .. ')'); end end
        end
    end
    -- (modes app) the app's own sheet (three fingers held) or a controller's offer picked a mode: the app did it already;
    -- here it is kept (mode.txt, start.txt) as if typed
    if (xi and xi.panel and type(xi.panel.ui_mode_pending) == 'function') then
        local okp, pm = pcall(xi.panel.ui_mode_pending);
        if (okp and type(pm) == 'string' and UiMode and UiMode.parse(pm)) then
            if (xi.log) then pcall(xi.log, '[fullui] mode from the app: ' .. pm); end
            local okc, uc = pcall(function () return _G.fullui_ui_command; end);
            if (okc and uc) then pcall(uc, pm); end
        end
    end
    -- (r17r3) Game where the app can hide ours: once in the game (never before it), and back when the mode changes
    if (UiMode and UiMode.game_ok(xi)) then
        local want_g = (ui_mode == 'game') and in_game();
        if (want_g ~= game_applied and (want_g or game_applied ~= nil)) then game_applied = want_g; pcall(xi.panel.game_mode, want_g); end
    end
    if (act.say) then print('[fullui] ' .. act.say); end
    if (act.cmd) then pcall(function () AshitaCore:GetChatManager():QueueCommand(1, act.cmd); end); end
end

local names_tick = 29;
local dual_gear_at = nil;   -- two screens: when the Gear Builder was opened from the lower screen
ashita.events.register('d3d_present', 'fullui_present', function ()
    K.tick();
    G.frame_begin();   -- (hot-heat) the party / alliance read once this frame, until the strip is drawn (G.frame_end)
    pcall(start_frame);
    local md, away = mode();
    local want = md > 0;
    if (want and not on) then enable(); elseif (on and not want) then disable(); end
    -- (hot-flap) a game menu session's Touch Controller (the host's switch: away, Full UI coming back by itself) is not
    -- the player's off: the names over heads stay as they are (Onzozo's 18:15 phone: "/names on/off" every second with the
    -- flap), the menu driver is dropped without a key (never an Escape that closes the game's window)
    local session = (not want) and (tonumber(away) or 0) > 0 and in_game();
    -- (r17f2) the names over heads: the game's /names off while Full UI is on (Layout switch), on again after
    names_tick = names_tick + 1;
    if (names_tick >= 30 and Float.names_sync) then names_tick = 0; pcall(Float.names_sync, on or session, in_game, ctx); end
    if (Float.names_tick and not session) then pcall(Float.names_tick, on, ctx); end   -- (12-11d) my own name / no game name over a chip (put back when off)
    if (not on) then
        if (Drive and Drive.busy()) then
            if (session and Drive.drop) then pcall(Drive.drop, 'a game menu session'); else pcall(Drive.stop, 'Full UI off'); pcall(Drive.step); end
        end
        G.frame_end(); return;
    end
    -- two screens (the Thor): the lower screen's Kraken sheet asked for the Gear Builder. Full UI is on only while
    -- the page is open; closed, the host goes back to the game's own view.
    if (xi and xi.panel and xi.panel.dual_gear) then
        if (xi.panel.dual_gear(0)) then pcall(Float.open, 'Gear Builder', ctx); dual_gear_at = os.clock(); end
        if (dual_gear_at ~= nil and Float.pop ~= 'Gear Builder' and os.clock() - dual_gear_at > 1) then
            dual_gear_at = nil; xi.panel.dual_gear(1);
        end
    end
    -- (fullui-driver) the menu driver's step, what it learns by watching, and the fallback telemetry: each frame
    drive_sync();
    if (ctx.driven) then pcall(ctx.driven_tick); end   -- (roe) a drive asked for, once the driver is on
    if (RoeLive) then pcall(RoeLive.tick, ctx); end   -- (roe2) the RoE packets the host keeps: decoded when new, progress floats, a Set / Remove's answer
    if (drive_on() or (Drive and Drive.busy())) then
        local wins = nil;
        local function windows()
            if (wins == nil) then
                wins = {};
                if (xi and xi.ui and xi.ui.windows) then
                    local okw, l = pcall(xi.ui.windows);
                    for _, w in ipairs(okw and type(l) == 'table' and l or {}) do wins[#wins + 1] = tostring(w.name or ''); end
                end
            end
            return wins;
        end
        if (Drive) then
            if (Drive.busy()) then
                local okS, err = pcall(Drive.step);
                if (not okS) then   -- (an error in a step: the drive is over, its holds given back, never one that errors each frame)
                    pcall(Drive.flog, 'step error: ' .. tostring(err), true);
                    local d = Drive.cur; Drive.cur = nil;
                    if (d) then for n in pairs(d.held or {}) do pcall(xi.ui.hold, n, 0); end end
                end
            else
                pcall(Drive.observe, windows());
            end
        end
        if (Fallback) then
            pcall(Fallback.tick, { event = (ctx.status or 0) == 4, windows = windows,
                zone = function () local p = ctx.party and ctx.party[1]; return p and p.zone and G.zone_name(p.zone) or nil; end,
                talk = function () if (xi and xi.ui and xi.ui.fullui_talk) then local _, sy = Chat.talk_fix(xi.ui.fullui_talk()); return sy; end end });
        end
    end
    pump_compose();
    -- (typing lane) the item picker's hand-over queue: one item at a time through the game's own windows
    do local okP, Pick = pcall(require, 'xi_ui_itempick'); if (okP and Pick and Pick.tick) then pcall(Pick.tick); end end
    -- (r17g) a field's text after the bar's Send: to its field, never sent (xi_ui_compose)
    Compose.poll(xi and xi.ui, {
        find = function (t) Float.search = t; end,
        logfind = function (t) local okL, Lg = pcall(require, 'xi_ui_log'); if (okL and Lg and Lg.find_command) then Lg.find_command(t); end end,
        band = function (t) local okF, Find = pcall(require, 'xi_ui_find'); if (okF and Find) then Find.submit(ctx, t); end end,
        act = function (t) local okF, Find = pcall(require, 'xi_ui_find'); if (okF and Find) then Find.submit(ctx, t); end end,   -- (fullui-tray) Return: the top hit
        pagename = function (t) local okT, Tr = pcall(require, 'xi_pg_tray'); if (okT and Tr and Tr.named) then Tr.named(ctx, t); end end,
        setname = function (t) if (okgb and GearBuilder and GearBuilder.named) then GearBuilder.named(ctx, t); end end,   -- (r17n) a Gear Builder set's name
        slash = function (t)   -- (jobicons lane) the command line: "/" first, run through the game's command queue; empty: nothing
            local cmd = Compose.slash_line(t);
            if (cmd) then G.cmd(cmd); if (xi and xi.log) then pcall(xi.log, '[fullui] command line: ' .. cmd:match('^(%S+)')); end end
            Compose.close(xi and xi.ui);
        end,
        slotcmd = function (t) local okT, Tr = pcall(require, 'xi_pg_tray'); if (okT and Tr and Tr.command_typed) then Tr.command_typed(ctx, t); end end,
        entry = function (t)
            local ok, _, open = pcall(xi.chat.input);
            if (ok and open and xi.chat.set_input and xi.ui.press) then   -- the game's own line for the window: its Enter gives it the text
                pcall(xi.chat.set_input, t); pcall(xi.ui.press, 'enter');   -- (typing lane) press takes a key's name: 0x1c pressed nothing
            else
                pcall(Toast.push, { kind = 'info', who = 'Typing', text = 'Type this in the game\'s window', ttl = 4 });
            end
        end,
        flog = function (line) if (xi and xi.log) then pcall(xi.log, '[fullui] ' .. line); end end,
    });
    -- the layout (/fullui layout float | band) may change while on
    local fl = is_floating();
    if (fl ~= floating) then
        floating = fl;
        if (fl) then ctx.expand(false); end
        set_pages(not fl);
        if (not fl) then
            if (xi.panel.float_page) then pcall(xi.panel.float_page); end
            if (xi.panel.hits) then pcall(xi.panel.hits, {}); end
        end
    end
    -- lowered by the host (a tap on the picture above it, the stick, a game window lifted): as it is
    if (ctx.expanded and xi.panel.expanded) then
        local ok, up = pcall(xi.panel.expanded);
        if (ok and not up) then ctx.expanded = false; ctx.auto = false; end
    end
    -- the sheet is only up over Full UI's own pages
    if (ctx.expanded and not OURS[current_page() or '']) then ctx.expand(false); end
    -- the banner slot only while a banner is up (floating: the layer draws it)
    local t = (not floating) and Toast.current() or nil;
    -- (hot-fulltext) the slot as tall as the banner's wrapped body (2 lines, or the whole once tapped open): asked
    -- again when that changes
    local th = (t ~= nil) and (Toast.height(K.compact) + 8) or nil;
    if (t ~= nil and (not toast_up or th ~= toast_h)) then
        toast_up, toast_h = true, th;
        xi.panel.toast(draw_toast, th);
    elseif (t == nil and toast_up) then
        toast_up = false;
        xi.panel.toast(nil);
    end
end);

-- /fullui chat float | page | both, /fullui find <text> (the floating Menu's search: typed, never sent),
-- /fullui pins clear, /fullui router on | off (the host takes /fullui on | both | off, layout, pad)
-- (r17r3) /ui touch | pad | game (and /ui alone: the mode now): the one switch of the three modes, in every mode
-- (this addon runs with Full UI off too). Nothing is sent to the server; before the game the choice is saved and the
-- zone-in brings it.
local function ui_command(rest)
    local function say(s) _G.print('[ui] ' .. s); pcall(Toast.push, { kind = 'info', who = 'Mode', text = s }); end
    if (UiMode == nil) then say('modes are not available'); return; end
    mode_load();
    local w = (rest or ''):match('^%s*(.-)%s*$');
    -- (Kraken UI) /ui menu: the one mode menu (the host's sheet), as the Kraken button opens it
    if (w == 'menu') then
        local mm = xi and xi.panel and xi.panel.mode_menu;
        if (type(mm) == 'function') then local okm, shown = pcall(mm, '/ui menu'); if (okm and shown) then return; end end
        w = '';
    end
    if (w == '') then
        local l = {};
        for _, k in ipairs(UiMode.ORDER) do l[#l + 1] = ((k == ui_mode) and '> ' or '  ') .. UiMode.NAME[k] .. ' (/ui ' .. k .. '): ' .. UiMode.SAYS[k]; end
        for _, x in ipairs(l) do _G.print('[ui] ' .. x); end
        if (not UiMode.game_ok(xi)) then _G.print('[ui] ' .. UiMode.NO_GAME); end
        local lsf = xi and xi.panel and xi.panel.land_style;
        if (UiMode.land_say and type(lsf) == 'function') then
            local okl, cur = pcall(lsf);
            if (okl and cur) then _G.print('[ui] ' .. UiMode.land_say(cur)); end
        end
        return;
    end
    -- (strip) /ui land strip | classic (/ui strip): Touch Controller turned, kept by the app (any mode; it shows in Touch
    -- Controller). Nothing sent to the server.
    local land = UiMode.land_word and UiMode.land_word(w);
    if (land ~= nil) then
        local lsf = xi and xi.panel and xi.panel.land_style;
        if (type(lsf) ~= 'function') then say(UiMode.NO_LAND); return; end
        local okl, now = pcall(lsf, land ~= 'ask' and land or nil);
        if (not okl) then say(UiMode.NO_LAND); return; end
        if (xi and xi.log) then pcall(xi.log, '[fullui] land: ' .. tostring(now) .. (land ~= 'ask' and ' (asked ' .. land .. ')' or '')); end
        say(UiMode.land_say(now));
        return;
    end
    local want = UiMode.parse(w);
    local md, away = mode();
    local p = UiMode.plan(ui_mode, want, { fullui = md, away = away, game_ok = UiMode.game_ok(xi) });
    if (p.log and xi and xi.log) then pcall(xi.log, '[fullui] ' .. p.log); end
    if (p.refused) then say(p.say); return; end
    mode_save(p.save);
    if (Start and start_path) then
        Start.write(start_path, p.start == 'on');
        if (start_st) then
            start_st.want = (p.start == 'on');
            if (p.cmd) then start_st.ours = (p.start == 'on'); start_st.done = true; end   -- (ours: not saved again as the player's)
        end
    end
    if (p.cmd) then pcall(function () AshitaCore:GetChatManager():QueueCommand(1, p.cmd); end); end
    if (p.game ~= nil and UiMode.game_ok(xi)) then
        local g = p.game and in_game();
        game_applied = g; pcall(xi.panel.game_mode, g);
    end
    if (p.say) then say(p.say); end   -- (hot-fuback) a change of mode: nothing in the chat log, no toast
end
_G.fullui_ui_command = ui_command;   -- (the checks: the command, the mode now, a fresh start reading the file again)
_G.fullui_ui_mode = function () mode_load(); return ui_mode, mode_path; end
_G.fullui_ui_relaunch = function (root) ui_mode, mode_path, game_applied, start_st = nil, nil, nil, nil; if (root and xi and xi.info) then xi.info.root = root; end pcall(start_frame); mode_load(); return ui_mode; end

-- (hot-chat2) the channel last said on (iOS's bar sends its channel's prefix with the line): the feather's next line
ashita.events.register('command', 'fullui_chan', function (e)
    local pre = Compose.channel_of and Compose.channel_of((e and e.command) or '');
    if (pre) then ctx.last_prefix = pre; end
end);

-- (hotfix fix2) a tap on the picture is the game's left click: under the Curated preset empty ground is nobody's, a tap
-- on yourself the menu on you (our fan), on someone a target (xi_ui_worldtap, Float.on_mouse: e.blocked keeps it)
ashita.events.register('mouse', 'fullui_mouse', function (e)
    if (on and floating and Float.on_mouse) then pcall(Float.on_mouse, e); end
end);

ashita.events.register('command', 'fullui_ui', function (e)
    local line = (e and e.command) or '';
    local rest = line:match('^/ui%s*(.*)$');
    if (rest == nil or (rest ~= '' and not line:match('^/ui%s'))) then return; end
    e.blocked = true;
    pcall(ui_command, rest);
end);

ashita.events.register('command', 'fullui_command', function (e)
    local line = (e and e.command) or '';
    local sub, rest = line:match('^/fullui%s+(%S+)%s*(.*)$');
    if (sub == nil) then return; end
    sub = sub:lower();
    -- (r17i, Onzozo: "/fullui tape mark ... I didn't get any feedback") every answer is a toast as well as the chat line
    local function print(s)
        _G.print(s);
        pcall(Toast.push, { kind = 'info', who = 'Full UI', text = tostring(s):gsub('^fullui%s*', ''):gsub('^%l', string.upper) });
    end
    local HOST = { on = true, both = true, off = true, layout = true, pad = true };   -- (the host's: host/addons/cmd.c answers them)
    if (sub == 'band' or sub == 'act') then   -- (fullui-tray) the search's Enter in the game's own chat line: the top hit, never sent
        e.blocked = true;
        local okF, Find = pcall(require, 'xi_ui_find');
        if (okF and Find) then Find.submit(ctx, rest or ''); end
    elseif (sub == 'slash') then   -- (jobicons lane) the command line's Send reaching a chat line: run as a command, never said
        e.blocked = true;
        local cmd = Compose.slash_line(rest);
        if (cmd) then G.cmd(cmd); end
    elseif (sub == 'setname') then   -- (r17n) a Gear Builder set's name, from the chat line (the Mac)
        e.blocked = true;
        if (okgb and GearBuilder and GearBuilder.named) then GearBuilder.named(ctx, rest or ''); end
    elseif (sub == 'pagename' or sub == 'slotcmd') then   -- (fullui-tray) the tray's typed fields, from the chat line
        e.blocked = true;
        local okT, Tr = pcall(require, 'xi_pg_tray');
        if (okT and Tr) then if (sub == 'pagename') then Tr.named(ctx, rest or ''); else Tr.command_typed(ctx, rest or ''); end end
    elseif (sub == 'tape') then   -- (heal) /fullui tape on | off | mark [note] | status: the session tape (xi_ui_tape)
        e.blocked = true;
        local m, note = rest:match('^(%S*)%s*(.*)$');
        m = (m or ''):lower();
        if (not Tape) then print('fullui tape: not available');
        elseif (m == 'off') then Float.cfg.tape = false; pcall(Float.save, ctx); Tape.stop('off'); print('fullui tape: off');
        elseif (m == 'on') then Float.cfg.tape = true; pcall(Float.save, ctx); tape_start(); print('fullui tape: ' .. (Tape.on and ('recording to ' .. tostring(Tape.path)) or 'could not start'));
        elseif (m == 'mark') then Tape.mark(note); print(Tape.on and 'Marked. Keep playing.' or 'fullui tape: not recording (/fullui tape on), nothing marked');
        else print(('fullui tape: %s%s, %d KB%s'):format(Tape.on and 'recording to ' or 'off', Tape.on and tostring(Tape.path) or '', math.floor((Tape.bytes or 0) / 1024), Tape.stopped and (' (stopped: ' .. Tape.stopped .. ')') or '')); end
    elseif (sub == 'find') then
        e.blocked = true;
        Float.search = (rest ~= '' and rest) or nil;
    elseif (sub == 'logfind') then   -- (r17f logchat) the log's search, typed into the chat line: never sent
        e.blocked = true;
        local okL, Lg = pcall(require, 'xi_ui_log');
        if (okL and Lg and Lg.find_command) then Lg.find_command(rest); end
    elseif (sub == 'chat') then
        e.blocked = true;
        local m = rest:lower();
        if (m == 'float' or m == 'page' or m == 'both') then Float.cfg.chat = m; Float.save(ctx); end
        print('fullui chat: ' .. Float.cfg.chat .. ' (/fullui chat float | page | both)');
    elseif (sub == 'theme') then   -- (r17f) /fullui theme dark | ffxi | light | auto (Layout -> Appearance -> Theme)
        e.blocked = true;
        local m = rest:lower();
        if (m == 'dark' or m == 'ffxi' or m == 'light' or m == 'auto') then Float.cfg.theme = m; Float.save(ctx); end
        print('fullui theme: ' .. (Float.cfg.theme or 'dark') .. ' (/fullui theme dark | ffxi | light | auto)');
    elseif (sub == 'router') then   -- (r17f2) /fullui router on | off: off is the old list for a window with unnamed rows (saved)
        e.blocked = true;
        local m = rest:lower();
        if (m == 'off') then Float.cfg.router = false; Float.save(ctx); elseif (m == 'on') then Float.cfg.router = nil; Float.save(ctx); end
        print('fullui router: ' .. ((Float.cfg.router == false) and 'off' or 'on') .. ' (/fullui router on | off)');
    elseif (sub == 'drive') then   -- (r17h) /fullui drive on | off (saved, off by default): the menu driver (xi_ui_drive)
        e.blocked = true;             -- off: exactly map2 (the Menu's opens as before, Items' Drop / Sort / Move the hint)
        local m = rest:lower();
        if (m == 'off') then Float.cfg.drive = false; Float.save(ctx); if (Drive and Drive.busy()) then pcall(Drive.stop, 'switched off'); end
        elseif (m == 'on') then Float.cfg.drive = true; Float.save(ctx); end
        drive_sync();
        print('fullui drive: ' .. (Float.cfg.drive == true and 'on' or 'off') .. ' (/fullui drive on | off)');
    elseif (sub == 'packets') then   -- (packets lane) /fullui packets on | off: off (saved) stops every warp / AH / merit send
        e.blocked = true;
        local m = rest:lower();
        if (m == 'off') then Float.cfg.no_packets = true; Float.save(ctx);
        elseif (m == 'on') then Float.cfg.no_packets = false; Float.save(ctx); end
        if (Packets) then Packets.set_off(Float.cfg.no_packets == true); end
        print('fullui packets: ' .. (Float.cfg.no_packets and 'off' or 'on') .. ' (/fullui packets on | off; warps, Auction House, merits)');
    elseif (sub == 'use') then   -- (toggles) /fullui use [<part> ours | game | off | on]: xi_ui_parts (Layout > Customize)
        e.blocked = true;
        local okP, Parts = pcall(require, 'xi_ui_parts');
        if (not okP or type(Parts) ~= 'table') then print('fullui use: the parts list did not load'); return; end
        local id, v = rest:lower():match('^(%S+)%s+(%S+)$');
        if (id == 'all' and (v == 'ours' or v == 'game')) then
            print('fullui use: ' .. Parts.all(v, ctx) .. ' switched to ' .. (v == 'ours' and 'Full UI\'s' or 'the game\'s own (or off)'));
        elseif (id and Parts.BY[id] and (v == 'ours' or v == 'on' or v == 'game' or v == 'off')) then
            local why = Parts.set(id, v == 'ours' or v == 'on', ctx);
            print('fullui use: ' .. id .. ': ' .. (why or ((v == 'ours' or v == 'on') and 'Full UI\'s' or 'the game\'s own / off')));
        else
            print('fullui use <part> ours | game   (all ours | all game; Layout > Customize)');
            for _, l in ipairs(Parts.lines()) do print(l); end
        end
    elseif (sub == 'roe') then   -- (roe2) /fullui roe packets on | off (saved, on by default): off, Set / Remove open the game's window
        e.blocked = true;          --        /fullui roe page ours | game (saved): the Menu's Records of Eminence (Customize has it too)
        local what, m = rest:lower():match('^(%S*)%s*(%S*)$');
        if (what == 'packets') then
            if (m == 'off') then Float.cfg.roe_packets = false; Float.save(ctx); elseif (m == 'on') then Float.cfg.roe_packets = true; Float.save(ctx); end
        elseif (what == 'tracker') then   -- (roe3) /fullui roe tracker on | off (saved, off by default)
            if (m == 'off') then Float.cfg.roe_tracker = false; Float.save(ctx); elseif (m == 'on') then Float.cfg.roe_tracker = true; Float.save(ctx); end
        elseif (what == 'page') then
            if (m == 'game') then Float.cfg.roe_page = 'game'; Float.save(ctx); elseif (m == 'ours') then Float.cfg.roe_page = 'ours'; Float.save(ctx); end
        end
        print('fullui roe: packets ' .. (Float.cfg.roe_packets == false and 'off (Set / Remove open the game\'s window)' or 'on') .. ', page '
            .. (Float.cfg.roe_page == 'game' and 'the game\'s window' or 'Full UI\'s (the game\'s window when not read)') .. ', tracker ' .. (Float.cfg.roe_tracker == true and 'on' or 'off')
            .. ' (/fullui roe packets on | off, /fullui roe page ours | game, /fullui roe tracker on | off)');
    elseif (sub == 'trustset') then   -- (curate 2) /fullui trustset <name>: a saved trust set summoned (the tray's command), one at a time
        e.blocked = true;
        local ok, why = false, 'trusts are not available';
        if (okt and Trusts and Trusts.summon_named) then ok, why = Trusts.summon_named(rest); end
        pcall(Toast.push, { kind = 'info', who = 'Trusts', text = ok and ('Summoning ' .. rest) or tostring(why), ttl = 4 });
    elseif (sub == 'warps') then   -- (r17n) /fullui warps on | off (saved, off by default): the one-tap warps of the Travel page
        e.blocked = true;
        local m = rest:lower();
        if (m == 'off') then Float.cfg.warps = false; Float.save(ctx); elseif (m == 'on') then Float.cfg.warps = true; Float.save(ctx); end
        if (Packets and Packets.warps_sync) then Packets.warps_sync(); end
        print('fullui warps: ' .. (Float.cfg.warps == true and 'on' or 'off') .. ' (/fullui warps on | off; Home Points and Survival Guides stay the game\'s own menu either way)');
    elseif (sub == 'menus') then   -- (r17n) /fullui menus native | auto (saved; hot-fuback: native by default): selection menus as the game's own + the cluster
        e.blocked = true;
        local m = rest:lower();
        if (m == 'native') then Float.cfg.menus = 'native'; Float.save(ctx); elseif (m == 'auto') then Float.cfg.menus = 'auto'; Float.save(ctx); end
        print('fullui menus: ' .. (Float.cfg.menus == 'native' and 'native (every selection menu: the game\'s own window and the cluster)' or 'auto (our card only for a menu read whole and steady)') .. ' (/fullui menus native | auto)');
    elseif (sub == 'warp') then   -- (warps guard) /fullui warp release: free the client after a warp of ours stopped half way
        e.blocked = true;
        local okW, Wp = pcall(require, 'xi_warp');
        if (okW and Wp and rest:lower() == 'release') then
            local ok, why = Wp.release();
            print('fullui warp: ' .. (ok and 'released the game\'s menu' or tostring(why)));
        else print('fullui warp: /fullui warp release (after a warp stopped half way)'); end
    elseif (sub == 'map') then   -- (hardening) /fullui map on | off: off (saved) is the game's /map for the Map button, the page
        e.blocked = true;          -- and its floor lookup never run; on clears this session's failure too
        local m = rest:lower();
        if (m == 'off') then Float.cfg.no_map = true; Float.save(ctx);
        elseif (m == 'on') then Float.cfg.no_map = false; Float.broken.map = nil; Float.save(ctx); end
        local dead = xi and xi.ui and xi.ui.map_off and select(2, pcall(xi.ui.map_off)) == true;
        print('fullui map: ' .. (Float.cfg.no_map and 'off' or 'on') .. ((not Float.cfg.no_map and (Float.broken.map or dead)) and ' (off for this session: it failed)' or '')
            .. ' (/fullui map on | off)');
    elseif (sub == 'phrase' or sub == 'phrases') then   -- (group pack) the Party page's quick phrases: add <text> | del <n> | reset
        e.blocked = true;
        local verb, arg = (rest or ''):match('^(%S*)%s*(.*)$');
        verb = (verb or ''):lower();
        local list = {};
        for _, p in ipairs((Group and Group.phrases(Float.cfg)) or {}) do list[#list + 1] = p; end
        if (verb == 'add' and arg ~= '') then list[#list + 1] = arg:sub(1, 60); Float.cfg.phrases = list; Float.save(ctx);
        elseif (verb == 'del' and tonumber(arg) and list[tonumber(arg)]) then table.remove(list, tonumber(arg)); Float.cfg.phrases = list; Float.save(ctx);
        elseif (verb == 'reset') then Float.cfg.phrases = {}; Float.save(ctx); end
        local shown = {};
        for i, p in ipairs((Group and Group.phrases(Float.cfg)) or {}) do shown[#shown + 1] = i .. ' ' .. p; end
        print('fullui phrases: ' .. table.concat(shown, ' | ') .. ' (/fullui phrase add <text> | del <n> | reset)');
    elseif (sub == 'loot') then   -- (pg-loot) /fullui loot float on | off (saved): off is the old treasure banner
        e.blocked = true;
        local m = rest:lower():gsub('^float%s*', '');
        local what, v = m:match('^(%a+)%s+(%a+)$');   -- (r17p) /fullui loot float exp | gil on | off
        if ((what == 'exp' or what == 'gil') and (v == 'on' or v == 'off')) then Float.cfg['loot_' .. what] = (v == 'on'); Float.save(ctx);
        elseif (m == 'off') then Float.cfg.loot_float = false; Float.save(ctx); if (Float.LootFloat) then Float.LootFloat.clear(); end
        elseif (m == 'on') then Float.cfg.loot_float = true; Float.save(ctx); end
        print(('fullui loot float: %s, exp %s, gil %s (/fullui loot float on | off, /fullui loot float exp | gil on | off)'):format(
            (Float.cfg.loot_float == false) and 'off' or 'on', (Float.cfg.loot_exp == false) and 'off' or 'on', (Float.cfg.loot_gil == false) and 'off' or 'on'));
    elseif (sub == 'expbar') then   -- (r17p) /fullui expbar on | off (saved)
        e.blocked = true;
        local m = rest:lower();
        if (m == 'off') then Float.cfg.expbar = false; Float.save(ctx); elseif (m == 'on') then Float.cfg.expbar = true; Float.save(ctx); end
        print('fullui expbar: ' .. ((Float.cfg.expbar == false) and 'off' or 'on') .. ' (/fullui expbar on | off)');
    elseif (sub == 'confirm') then   -- (round 9) the pad's Confirm on a mob: /attack (the default) or the game's menu
        e.blocked = true;
        local m = rest:lower();
        if (m == 'menu' or m == 'attack') then Float.cfg.confirm = m; Float.save(ctx); end
        print('fullui confirm: ' .. Float.cfg.confirm .. ' (/fullui confirm attack | menu)');
    elseif (sub == 'safe') then   -- (round 12) /fullui safe [on|off]: round 9's floating layer (no dock, classic sheet, map,
        e.blocked = true;          -- pictures, motion, haptics) - saved; off also clears this session's failures
        local m = rest:lower();
        if (m == 'off') then Float.cfg.safe = false; Float.auto_safe = false; Float.broken = {}; Float.errs = {};
        else Float.cfg.safe = true; end
        Float.save(ctx);
        print('fullui safe: ' .. (Float.cfg.safe and 'on' or 'off') .. ' (/fullui safe on | off)');
    elseif (sub == 'moment') then   -- (round 13) /fullui moment: the area's title card now (to see it without travelling)
        e.blocked = true;
        local M = Float.moments;
        if (M and Float.feature('moments')) then
            local ok, name = pcall(function () return G.zone_name(M.zone_id or 0); end);
            M.zone_test((ok and type(name) == 'string' and name ~= '') and name or "Vana'diel");
        else print('fullui: Moments are off (Layout -> Safety)'); end
    elseif (sub == 'check') then   -- (round 12) the self-check to the chat
        e.blocked = true;
        pcall(self_check, true);
    elseif (sub == 'bubble' or sub == 'caps') then   -- (showcase) /fullui bubble on | off: the NPC speech bubble (off: the story card); /fullui caps on | off: values at their cap in blue
        e.blocked = true;
        local m = rest:lower():gsub('%s+', '');
        if (m == 'on' or m == 'off') then Float.cfg[sub] = (m == 'on'); Float.save(ctx); end
        if (Float.showcase_sync) then pcall(Float.showcase_sync); end
        print(('fullui %s: %s (/fullui %s on | off)'):format(sub, (Float.cfg[sub] ~= false) and 'on' or 'off', sub));
    elseif (sub == 'demo' or sub == 'film') then   -- (fullui-video) for filming: drawing only, never saved
        e.blocked = true;
        local m = rest:lower():gsub('%s+', '');
        if (m == 'on' or m == 'off') then
            Demo.set(m == 'on');
            if (Demo.on and Float.bubbles) then for i = #Float.bubbles, 1, -1 do if (not Demo.chat_ok(Float.bubbles[i].e)) then table.remove(Float.bubbles, i); end end end
        elseif (m ~= '') then print(('fullui demo: \'%s\' is not on or off'):format(m)); end
        print('fullui demo: ' .. (Demo.on and 'on: names drawn as stand-ins, chat shows system and battle lines only' or 'off') .. ' (/fullui demo on | off)');
    elseif (sub == 'menu') then   -- (main menu) /fullui menu list | grid | type | type_icons | tiles (saved, live)
        e.blocked = true;
        local m = rest:lower():gsub('^%s+', ''):gsub('%s+$', '');
        local okM, Mn = pcall(require, 'xi_ui_menu');
        local ic = m:match('^icons%s*(%a*)$');
        if (ic ~= nil) then   -- /fullui menu icons ffxi | sf
            if (ic == 'ffxi' or ic == 'sf') then Float.cfg.menu_icons = ic; Float.save(ctx);
            elseif (ic ~= '') then print(('fullui menu icons: \'%s\' is not an icon set'):format(ic)); end
        elseif (m ~= '') then
            if (okM and type(Mn) == 'table' and Mn.STYLES and Mn.STYLES[m]) then Float.cfg.menu_style = m; Float.save(ctx);
            else print(('fullui menu: \'%s\' is not a look'):format(m)); end
        end
        print(('fullui menu: %s, icons %s (/fullui menu type_icons | list | grid | type | tiles, /fullui menu icons ffxi | sf)'):format(
            (okM and type(Mn) == 'table' and Mn.cur_style) and Mn.cur_style() or 'type_icons', (okM and type(Mn) == 'table' and Mn.cur_icons) and Mn.cur_icons() or 'ffxi'));
    elseif (sub == 'icon') then   -- (12-11e) /fullui icon <Name> <n>: a painted button's numbered alternate (Layout -> Button pictures)
        e.blocked = true;
        local okT, Tg = pcall(require, 'xi_ui_targeting');
        local nm, n = rest:match('^%s*(%a+)%s*(%d*)');
        local hit = nil;
        for _, a in ipairs((okT and type(Tg) == 'table' and Tg.ALTS) or {}) do if (nm and a[1]:lower() == nm:lower()) then hit = a; end end
        if (hit and tonumber(n)) then
            Float.cfg.fan_alt = type(Float.cfg.fan_alt) == 'table' and Float.cfg.fan_alt or {};
            local v = math.floor(tonumber(n)); Float.cfg.fan_alt[hit[1]] = (v >= 2 and v <= #hit[3]) and v or nil; Float.save(ctx);
            print(('fullui icon: %s is %s'):format(hit[1], hit[3][v] or hit[3][0]));
        else
            local names = {}; for _, a in ipairs((okT and type(Tg) == 'table' and Tg.ALTS) or {}) do names[#names + 1] = a[1] .. ' 1-' .. #a[3]; end
            print('fullui icon: /fullui icon <name> <n> - ' .. table.concat(names, ', '));
        end
    elseif (sub == 'pins') then
        e.blocked = true;
        if (rest:lower() == 'clear') then Float.clear_pins(ctx); print('fullui: pins cleared'); else print('fullui pins: /fullui pins clear'); end
    elseif (not HOST[sub]) then
        e.blocked = true;
        print(('Full UI: unknown command \'%s\''):format(sub));
    end
end);

-- (heal) the addon host's watchdog (host/addons/core.c): asked to start this Lua again by itself after a native fault or
-- 5 s of errors (1 s / 5 s / 20 s, 3 tries in 10 minutes, then Full UI off with the game's own windows back); a
-- restart says so, and a second one this session comes up in safe mode (xi_ui_start.after_restart)
if (xi and xi.watchdog) then
    local okw, n, why = pcall(xi.watchdog);
    local r = okw and okS and Start and Start.after_restart and Start.after_restart(n, why) or nil;
    if (r) then
        if (xi.log) then pcall(xi.log, '[fullui] ' .. r.log); end
        if (r.safe) then Float.auto_safe = true; end
        pcall(Toast.push, { kind = 'info', who = 'Full UI', text = r.toast });
    end
end

ashita.events.register('load', 'fullui_load', function ()
    if (not (xi and xi.panel and xi.panel.page and xi.panel.strip and xi.ui and xi.ui.fullui)) then
        print('[fullui] needs XI on Anything\'s Full UI (xi.ui.fullui, xi.panel.strip); nothing to do here.');
    end
end);

ashita.events.register('unload', 'fullui_unload', function ()
    disable();
    if (Float.names_sync) then pcall(Float.names_sync, false, in_game, ctx); end   -- (r17f2) the names back
    if (Float.names_tick) then pcall(Float.names_tick, false, ctx); end   -- (12-11d) every name bit we set put back
end);

-- for the preview harness
return { self_check = self_check, ctx = ctx, PAGES = PAGES, enable = enable, disable = disable, Toast = Toast, Chat = Chat, Rail = Rail,
    draw_page = draw_page, draw_strip = draw_strip, draw_toast = draw_toast, on_text = on_text, on_packet = on_packet, OURS = OURS };
