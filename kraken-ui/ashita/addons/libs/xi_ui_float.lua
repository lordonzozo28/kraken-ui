--[[
  xi_ui_float -- Full UI's floating layout (addons/libs/xi_ui_float.lua): layout V2. The picture runs
  down to the pad (the host renders the game taller: touch.c layout_float, display_fit); over it, on a
  see-through layer, only what the moment needs, each element sized to its content, iOS's dark
  material, 8 pt from the edges, clear of the status bar and of the picture's middle:

    left, lower part      chat bubbles: new lines rise and fade (8 s; tells and lines naming the player
                          15 s; own lines 4 s, blue); battle lines and NPC talk never; pass-through
    top left              buff chips: debuffs and buffs under 30 s only
    top centre            a toast (tell, invite, treasure) as wide as its text
    right, upper part     party stack (slim cards) while in a party or with trusts; tap: target, expand
    right, under it       target chips: the nearest attackable monster (up to 3 in a fight or a party)
    bottom right          the context cluster: only the actions the target / state needs (Talk, Attack,
                          Check, Tell, Invite, Leader, Join / Decline, Treasure n, Reply), and "more"
    bottom right          the job's own band page as a compact floating panel (round 5): up while engaged,
                          or summoned by the small handle at the foot; anchored above the context cluster
                          at the thumb's side, as wide as its columns, its tiles about 46 pt (the band's
                          page laid out at its own size and drawn scaled: xi_band is not changed), clear
                          of the character in the picture's middle; the handle again puts it away
    a popover             more: Menu / Bags / Chat / Targets / Party in one sheet, anchored at the thumb's side
                          (bottom right; left-handed: left), sized to the screen, a search for menus,
                          key items, items and emotes; drill-in inside it; a tap outside closes it
  The game's own windows (lifted menus, talk, yes / no) are the host's popovers and cards (modern.c);
  while one is up, only it shows.

  Pinning: a long press (0.5 s) on an element opens a small menu: Pin / Unpin, Move. A pinned element
  stays whatever the moment; Move drags it, it snaps to the nearest side (never over the pad, never in
  the picture's middle). A pinned popover is a compact chip (its title and a count) that opens it. Saved
  per screen (cover, inner) and per character: config/addons/fullui/<name>.lua. /fullui pins clear.

  Fingers: only on what is drawn (xi.panel.hits); the rest of the picture stays the game's (camera, tap
  to target). Chat bubbles are pass-through (a tap on the picture is the game's: a bubble does not
  take it). Reads and acts as the pages do (xi_ui_game): plain commands, the game's own targeting; no
  packets.

    local F = require('xi_ui_float')
    F.draw(ctx, w, h, pages)    -- in the strip slot: w, h the picture (points)
    F.add_line(entry, me)       -- a chat line (xi_ui_chat's entry)
--]]

local imgui = require('imgui');
local K = require('xi_ui_ios');
local G = require('xi_ui_game');
local Chat = require('xi_ui_chat');
local Toast = require('xi_ui_toast');
local okmo, Moments = pcall(require, 'xi_ui_moments');   -- (round 13) zone titles, the fight's beats
if (not okmo or type(Moments) ~= 'table') then Moments = nil; end

local F = {};
F.moments = Moments;
F.cfg = { spell_favs = {}, phrases = {}, chat = 'float', life = 8, life_tell = 15, life_own = 4, fade = 1.5, max_cover = 5, max_inner = 7, left = false, dock = true, classic_always = {}, classic = true, coached = false,
    bubble = true, caps = true,
    -- (toggles) xi_ui_parts' settings, and switches that were not read back before (no default here: lost at a restart)
    game_pages = {}, game_parts = {}, npc_chips = true, expbar = true, warps = false, menus = 'native', menus_v = 2, roe_page = 'ours', roe_packets = true, roe_tracker = false, roe_pins = {},   -- (showcase) the NPC speech bubble (host, xi.panel.talk_bubble) and the cap blue: /fullui bubble | caps on | off
    menu_style = 'type_icons', menu_icons = 'ffxi', fan_icons = 'painted',   -- (main menu) the Menu's look (list | grid | type | type_icons | tiles) and its pictures (ffxi | sf): Layout -> Main menu, /fullui menu
    windows = 'ours', menu_curated = false, curated = {}, curated_v = 0,   -- (curate) xi_ui_parts: Other game windows, Short Menu, the Curated preset's memory, its first run
    float_icons = true,   -- (floaticons) a painted icon left of each floating line (xi_ui_floaticons): Customize "Floating text icons"
    confirm = 'attack',   -- (round 9) the pad's Confirm on a mob you are not fighting: 'attack' (/attack <t>) or 'menu' (the game's)
    -- (round 12) the first minutes on the phone: a switch for each piece new since round 9 (Layout -> Safety), and
    -- safe (/fullui safe) turning them all off at once: round 9's floating layer, the one played on the phone
    safe = false, loot_float = true, no_moments = false, no_map = false, drive = false, no_art = false, no_motion = false, no_haptics = false,
    -- (round 15) the drawer model's own, with defaults so a saved choice loads again (only keys here are read back):
    -- the pad ('drawer' or 'classic'), the drawer left open, the band and combat stack pinned, the band's labels,
    -- the capsule's one-time hint seen
    pad = 'drawer', drawer_open = false, bar_tray = true, band_pin = false, combat_pin = false, band_labels = false, tile_names = true, hud_text = 'standard', hinted = false,
    -- (round 16) the drawer model's own first-run tips (round 10's describe the dock and the hub): seen, and a
    -- Layout switch for them (Controls > Tips for the new controls)
    coached_drawer = false, coach_drawer = true,
    -- (round 17) iOS's own compose bar over the system keyboard (host ios_compose.m); off: the drawn bar as round 16
    native_keyboard = true,
    petbar = true,   -- (r17f petbar) Layout -> Controls -> Pet bar: the pet's commands beside the band (xi_ui_petbar)
    -- (r17f logchat) the combined log (xi_ui_log): on by default; its kinds' switches (Layout > Chat)
    log_combined = true, log_hide_others = false, log_hide_miss = false, log_merge = false, chat_tap = 'drawer', flow = {},
    -- (12-11e, Onzozo: "let's not consolidate the hits"; "2 smokestacks horizontally"; "character first 2 letters or first 3
    -- letters") every hit its own line unless combined; the stacks side by side ('side') or one above the other
    -- ('stacked'); the combat column's names cut to 2 or 3 letters (0: whole)
    log_combine_hits = false, log_stacks = 'side', log_actor = 3, log_packets = true,
    band_icons_v = 1,
    pad_v = 2,   -- (r17f2) the pad's drawer behind a handle (a saved file without it: the drawer put away once)
    -- (r17f2, Onzozo: "let's get rid of the monster names ... get rid of my character's name") the game's /names off
    -- while Full UI is on (Layout > Controls > Hide names over heads); names_ours: we turned them off (to restore)
    hide_names = true, names_ours = false,
    my_name = true, chip_names = 'ours',   -- (12-11d) your own name over your head; the game's name under our chips (xi_ui_names)
    -- (12-11 nofl, Onzozo: "i don't like the flurry, lets just get rid of that") the multi-hit overlay is gone; a saved
    -- file's flurry* keys are ignored by the load (only keys with a default here are read) and so never saved again
    map_size = {},   -- (map2) the Map overlay's size per screen and orientation: [screen or screen_land] = 'panel' | 'mini'
    map_size_v = 2 };   -- (r17i) a file from before it: the sizes forgotten once, so the Map opens mini the first time   -- (map2) the Map overlay's size per screen and orientation: [screen or screen_land] = 'panel' | 'mini'   -- (round 17, step 1) the smaller band's settings version
F.broken = {};        -- (round 12) a surface that failed 3 times: off for the session (F.fail)
F.errs = {};          -- its failures, by name
F.auto_safe = false;  -- (round 12) the whole layer failed 3 frames running (fullui.lua): safe for the session, not saved
local SAFE_OFF = { moments = true, dock = true, map = true, art = true, motion = true, haptics = true, native = true };
-- (round 12) a piece's switch: off when it broke this session, when safe mode is on (its round 10-11 pieces), or
-- when its own switch is off
function F.feature(name)
    if (F.broken[name]) then return false; end
    if ((F.cfg.safe or F.auto_safe) and SAFE_OFF[name]) then return false; end
    if (name == 'dock') then return F.cfg.dock ~= false; end
    if (name == 'classic') then return true; end   -- (r17f: all or nothing - never the game's window raw unless asked: Show original)
    return not F.cfg['no_' .. name];
end
function F.safe() return F.cfg.safe or F.auto_safe; end
F.pins = {};          -- [element] = { x, y } top-left, points (pinned) - this screen's (F.screen)
F.saved = {};         -- { cover = { pins }, inner = { pins } }
F.pop = nil;          -- the popover's page: 'Menu' | 'Bags' | 'Chat' | 'Targets' | 'Party'
F.job_up = false;     -- the job's page summoned
F.bubbles = {};
F.screen = 'inner';
local hits = {};
local menu;           -- the long press menu: { id, x, y }
local moving;         -- an element being moved: id
local press = {};     -- the long press: { id, t0, fired }
local rects = {};     -- this frame's elements: [id] = { x, y, w, h }
local W, H = 0, 0;
local M, TOP = 8, 54; -- the margin; the status bar's foot (round 8: the window's safe area + 8 when the host knows it, F.draw)
local function safe_top()
    if (not (xi and xi.panel and xi.panel.safe_top)) then return 0; end
    local ok, v = pcall(xi.panel.safe_top);
    return (ok and type(v) == 'number') and v or 0;
end

local okd, Dock = pcall(require, 'xi_ui_dock');   -- (round 10) the action dock
if (not okd) then Dock = nil; end
local okn, Nat = pcall(require, 'xi_ui_native');   -- (round 17, step 2) iOS's own controls (host ios_native.m)
if (not okn or type(Nat) ~= 'table') then Nat = nil; end
F.Nat = Nat;
-- a native piece's switch (Layout -> iOS controls): off in safe mode, with the master switch off, off iOS
function F.nat(kind) return Nat ~= nil and Nat.use(kind); end
local C = K.C;
local function hit(x, y, w, h) hits[#hits + 1] = { x, y, w, h, FU_HIT_TRACE and debug.getinfo(2, 'l').currentline or nil }; end   -- (r17f: [5] = the caller's line, tests only)
-- (r17f: here, before its first use - the phone's r17d log: "attempt to call global 'flog'" in the chat button, bubbles off)
local function flog(s) if (xi and xi.log) then pcall(xi.log, '[fullui float] ' .. s); end end
-- (round 12) a sheet's, a menu's or the tips' catcher of taps outside it: the whole screen, but turned never the pad's
-- discs or its Type / Utility strip (Onzozo blind-taps the D-pad and Confirm / Cancel: those stay the game's under any
-- sheet of ours); the picture above the discs and the gap between them
local function hit_screen()
    if (not F.land or F.pad_top == nil or F.pad_top >= H) then hit(0, 0, W, H); return; end
    hit(0, 0, W, F.pad_top);
    local g0, g1 = (F.gap and F.gap[1]) or 0, (F.gap and F.gap[2]) or W;
    local foot = F.strip_top or H;
    if (g1 - g0 > 2 and foot - F.pad_top > 2) then hit(g0, F.pad_top, g1 - g0, foot - F.pad_top); end
end
F.hits = function () return hits; end
-- (hot-range) F.swallow_until (set as a card of ours closes on a tap: the game's main menu asked): the whole screen ours till then
function F.swallow_now() if (F.swallow_until and G.now() < F.swallow_until) then hit_screen(); end end

-- iOS's material: a soft shadow, then the dark translucent card
-- (round 10, the remaster) the tokens' glass: K.glass's fill at the alpha asked, its top rim and hairline, a
-- shadow by size (a chip a card's, a panel a floating one's)
local function material(dl, x, y, w, h, r, a)   -- (round 11) the one glass (xi_ui_ios K.surface)
    K.surface(dl, x, y, w, h, r or K.R.card, a or 214, (h > 44) and 2 or 1);
end
F.material = material;

-------------------------------------------------------------------------------- pins, saved

local function char_name(ctx) return ctx.party and ctx.party[1] and ctx.party[1].name or nil; end
local function pins_path(name)
    local root = (xi and xi.info and xi.info.root) or '';
    return root .. 'config/addons/fullui/' .. name:gsub('[^%w_]', '') .. '.lua';
end
local loaded_for;
local function serialise(t, ind)
    ind = ind or '';
    local out = { '{\n' };
    local keys = {};
    for k in pairs(t) do keys[#keys + 1] = k; end
    table.sort(keys, function (a, b) return tostring(a) < tostring(b); end);
    for _, k in ipairs(keys) do
        local v = t[k];
        local key = (type(k) == 'string' and k:match('^[%a_][%w_]*$')) and k or ('[' .. (type(k) == 'string' and ('%q'):format(k) or tostring(k)) .. ']');
        local val = (type(v) == 'table') and serialise(v, ind .. '  ') or (type(v) == 'string' and ('%q'):format(v) or tostring(v));
        out[#out + 1] = ind .. '  ' .. key .. ' = ' .. val .. ',\n';
    end
    out[#out + 1] = ind .. '}';
    return table.concat(out);
end
function F.save(ctx)
    local name = char_name(ctx);
    if (name == nil) then return; end
    F.saved[F.screen] = F.pins;
    local path = pins_path(name);
    local dir = path:match('^(.*)/[^/]*$');
    if (xi and xi.fs and xi.fs.mkdir and dir) then pcall(xi.fs.mkdir, dir); end
    local f = io.open(path, 'wb');
    if (f) then f:write('return ' .. serialise({ pins = F.saved, cfg = F.cfg, favs = Dock and Dock.favs or nil, books = Dock and Dock.books or nil }) .. '\n'); f:close(); end
end
local function load_for(ctx)
    local name = char_name(ctx);
    if (name == nil or name == loaded_for) then return; end
    loaded_for = name;
    local f = io.open(pins_path(name), 'rb');
    if (f == nil) then return; end
    local s = f:read('*a');
    f:close();
    local chunk = load and load(s, 'pins', 't', {}) or nil;
    local ok, t = pcall(chunk or function () return nil; end);
    if (ok and type(t) == 'table') then
        F.saved = type(t.pins) == 'table' and t.pins or {};
        if (type(t.cfg) == 'table') then for k, v in pairs(t.cfg) do if (F.cfg[k] ~= nil and type(v) == type(F.cfg[k])) then F.cfg[k] = v; end end end
        -- (round 17, step 1) the smaller band: names under the icons off by default (a hold shows one); a file from before
        -- it (no band_icons_v) starts with them off once, the switch then keeps what Onzozo sets
        if (type(t.cfg) == 'table' and t.cfg.band_icons_v == nil) then F.cfg.band_labels = false; end
        -- (r17f2) the pad's drawer secondary: a file from before starts with it put away once (its handle opens it)
        if (type(t.cfg) == 'table' and t.cfg.pad_v == nil) then F.cfg.drawer_open = false; end
        -- (r17i, Onzozo liked the mini map; the panel covered his character) a file from before: the Map's sizes forgotten once
        if (type(t.cfg) == 'table' and t.cfg.map_size_v == nil) then F.cfg.map_size = {}; end
        -- (hot-fuback, Onzozo 12 Dec: "Game window.") NPC menus (the moogle's, every NPC's choices, Yes / No, shops) are the
        -- game's own window with the Touch Controller, as the main menu: a file from before (no menus_v 2, "auto" saved
        -- by the old default or the Customize row) moves to 'native' once; the setting stays (/fullui menus auto)
        if (type(t.cfg) == 'table' and (tonumber(t.cfg.menus_v) or 0) < 2) then F.cfg.menus = 'native'; F.cfg.menus_v = 2; end
        F.cfg.fan = nil; F.cfg.band_labels = false;   -- (r17f1) their Layout switches are gone: the round buttons, no names under icons
        F.pins = F.saved[F.screen] or {};
        if (Dock and type(t.favs) == 'table') then Dock.favs = t.favs; end
        if (Dock and type(t.books) == 'table') then Dock.books = t.books; Dock.alias = {}; end   -- (fullui-tray) the tray's pages
    end
end
-- (r17f2, Onzozo: "If we have the nameplates, let's get rid of the monster names. So just do a /names. And by default,
-- can we just get rid of my character's name?") The game's own command (USAGE: /names [on|off], "Turns all name
-- displays on/off"; no packet of ours): off while Full UI is on and Layout > Controls > Hide names over heads is on
-- (the default), on again when the switch or Full UI goes off. cfg.names_ours (saved) remembers that it was us, so a
-- session that starts with Full UI off still gives the names back; F.names_sent: sent this session. in_game: a
-- function (asked only when something is to be sent). Returns the command sent, if any.
-- (visuals, Onzozo: no double names) the game's names go only while our chips name things (Layout > Tap targets on
-- monsters, the drawer model), so turning the chips off brings the plates back; and /names off is said again after
-- each zone change (the phone's log showed it said once a session: a zone that gave the plates back kept them)
F.names_sent = false;
F.names_zone = nil;
function F.names_sync(ui_on, in_game, ctx)
    local want_off = ui_on and F.cfg.hide_names ~= false and F.cfg.follow ~= false and F.cfg.pad ~= 'classic';
    local zone = nil;
    pcall(function () zone = tonumber(AshitaCore:GetMemoryManager():GetParty():GetMemberZone(0)); end);
    if (zone and zone > 0 and zone ~= F.names_zone) then
        if (F.names_zone ~= nil and F.names_sent) then F.names_sent = false; end   -- (a new zone: say it again)
        F.names_zone = zone;
    end
    local cmd;
    if (want_off and not F.names_sent) then cmd = '/names off';
    elseif (not want_off and (F.names_sent or F.cfg.names_ours)) then cmd = '/names on'; end
    if (cmd == nil or (in_game and not in_game())) then return nil; end
    G.cmd(cmd);
    F.names_sent = want_off;
    F.cfg.names_ours = want_off;
    flog('names over heads: ' .. cmd);
    if (ctx or F.ctx) then F.save(ctx or F.ctx); end
    return cmd;
end
-- (visuals) the host's glass on or off this frame, in the theme's look; true when surfaces should ask for it
F.glass_was = nil;
function F.glass_sync(cfg, Th)
    local has = xi and xi.panel and xi.panel.glass_style and xi.panel.glass_live;
    if (not has) then return false; end
    local on = cfg.glass == true and not K.opaque and not F.safe();   -- (r17j: off until Onzozo switches it on: a shader or frame-rate problem shows only on the phone)
    local b = (Th and Th.tok and Th.tok.blur) or { 22, 1.9, 0.92 };
    local key = (on and 1 or 0) .. ':' .. b[1] .. ':' .. b[2] .. ':' .. b[3];
    if (key ~= F.glass_was) then
        pcall(xi.panel.glass_style, b[1], b[2], b[3], on);
        F.glass_was = key;
        flog('glass: ' .. (on and ('blur ' .. b[1] .. ' pt, saturation ' .. b[2] .. ', brightness ' .. b[3]) or 'off'));
    end
    if (not on) then return false; end
    local ok, live = pcall(xi.panel.glass_live);
    return ok and live == true;
end
function F.clear_pins(ctx) F.saved = {}; F.pins = {}; F.save(ctx); end
-- (hot-chat2: no function by a hold alone) the long press menu's Pin / Unpin and Move by taps (Layout > Move and pin):
-- an element pinned where it is now, or let go; Move pins it and the next drag takes it (the snap as the menu's Move)
F.MOVABLE = { { 'party', 'Party list' }, { 'vitals', 'HP / MP / TP' }, { 'buffs', 'Status icons' }, { 'targets', 'Target chips' },
    { 'cast', 'Cast bar' }, { 'job', 'Band handle' } };
function F.pin_set(id, on, ctx)
    if (on) then
        local r = rects[id] or (F.frame_rects or {})[id] or (F.mem_rects or {})[id];
        F.pins[id] = F.pins[id] or { x = r and r[1] or M, y = r and r[2] or TOP };
    else F.pins[id] = nil; if (moving == id) then moving = nil; end end
    F.save(ctx or F.ctx);
end
function F.start_move(id, ctx) F.pin_set(id, true, ctx); moving = id; end
function F.moving_now() return moving; end

-- a pinned element's place, else its own
-- (polish, Onzozo 8 Dec: "in the horizontal mode ... floating in midair. Is it possible to have it aligned to the left side
-- of the screen? ... use the wide real estate") turned, the safe area's sides (the island's) are kept only where the
-- island is: the middle of the side, F.ISLAND_H tall. Above and below it a thing sits at the screen's edge, in only as
-- far as the display's rounded corner needs (F.CORNER_R). F.inset(y, h): the side margin for a thing from y, h tall.
F.ISLAND_H, F.CORNER_R, F.EDGE = 150, 48, 12;
-- (r17j) turned: does a rect reach across the chat's column at the left (or right, Controls on the left)?
function F.beside_chat(r)
    if (not r or not r[3]) then return true; end
    local cw = math.min(math.floor(W * 0.45), 340) + M;
    if (F.cfg and F.cfg.left == true) then return r[1] + r[3] > W - cw; end
    return r[1] < cw;
end
-- (fix2, the phone gate) the turned inner screen keeps iOS's 47 pt side insets clear (the cover turned keeps the
-- polish's corners: its stacks have no room past them); Layout's cfg.edge_inset = true puts the corners back everywhere
function F.strict_inset() return (F.H_full or H) >= 600 and not (F.cfg and F.cfg.edge_inset == true); end
-- (hot-edges, Onzozo's 17:51 screenshot: the capsule, the chevron, the chat tab and the Kraken pair all ~92 pt in) per edge:
-- each side's own inset (F.SIDE_L, F.SIDE_R: the host's full-height avoid bands on that side, iOS's status column taken
-- out, F.keepout keeps it), never one symmetric one. An edge with an inset keeps it whole plus 8; an edge with none is
-- out at the edge, in only as far as the display's rounded corner needs for a thing from y, h tall whose own corners
-- are r round (a pill nests in the display's corner). side: 'left' | 'right' | nil (both: the larger)
F.CORNER_PAD = 2;
function F.corner_in(y, h, r)
    local R = F.CORNER_R;
    r = math.min(r or 0, R - 1);
    local HS = F.H_full or H;   -- (the screen's: the layer's foot is above the home indicator, the drawer)
    local d = math.max(0, math.min(y, HS - (y + h)));
    local dy = R - (d + r);
    if (dy <= 0) then return F.EDGE; end
    local reach = R - r - F.CORNER_PAD;
    local dx = math.sqrt(math.max(0, reach * reach - dy * dy));
    return math.max(F.EDGE, math.ceil(R - r - dx));
end
function F.inset(y, h, side, r)
    if (not F.land) then return M; end
    local sl, sr = F.SIDE_L or F.SIDE or 0, F.SIDE_R or F.SIDE or 0;
    local base = (side == 'left') and sl or (side == 'right') and sr or math.max(sl, sr);
    if (base <= 0) then return F.corner_in(y, h, r); end   -- (no inset on this edge: the corner's only)
    -- (fix2, the phone gate) the turned inner screen: an inset kept whole. The polish's move out into the corners'
    -- room stays behind Layout's cfg.edge_inset (off)
    if (F.strict_inset()) then return base + 8; end
    local mid = H * 0.5;
    -- (fixes 12-11) side ('left' | 'right'): the side away from the phone's island (xi.panel.island_side) has no island
    local away = side ~= nil and F.island ~= nil and side ~= F.island;
    if (not away and y < mid + F.ISLAND_H * 0.5 and y + h > mid - F.ISLAND_H * 0.5) then return base + 8; end
    local d = math.max(0, math.min(y, H - (y + h)));
    local R = F.CORNER_R;
    local e = F.EDGE + ((d < R) and (R - math.sqrt(R * R - (R - d) * (R - d))) or 0);
    return math.floor(math.min(base + 8, e));
end
-- (r17r1, Onzozo: "the time and battery and signal of native iOS covers the party. Can we just move it out?") places
-- iOS draws over that the host's safe area does not report. The inner screen turned (951 x 669 pt): iOS's first
-- reading of the safe area on the phone was 867 x 635 at 0,0 (84 pt kept on the right: its status items, a column at
-- the top right), a later one the whole window, which the layout used. Until the host passes the status bar's frame,
-- that column is kept clear by hand here: nothing placed (place) may cross it. { { x, y, w, h } } or nil
F.KEEPOUT_INNER_LAND = { w = 130, h = 210 };   -- (hot-edges: the status items, 843-924 x 0-97 in Onzozo's 17:51 screenshot; his 130 x 210 estimate)
-- (modes app) the app passes iOS's own status bar frame (xi.panel.status_bar, the layer's points, nil when hidden or an
-- older app): a strip across the top is the safe area's already (nothing kept); anything else (the turned inner screen's
-- column of status items) is kept clear with 6 pt around it. No frame from the app: the hand-set column as before.
function F.keepout_for(w, h, land, sb)
    if (sb == nil and xi and xi.panel and type(xi.panel.status_bar) == 'function') then
        local ok, x, y, bw, bh = pcall(xi.panel.status_bar);
        if (ok and type(x) == 'number' and (bw or 0) > 0 and (bh or 0) > 0) then sb = { x, y, bw, bh }; end
    end
    if (sb) then
        if (sb[3] >= w - 2 and sb[2] <= 1) then sb = nil; if (not land) then return nil; end end   -- (across the top: the safe area keeps it; (hot-edges) turned it does not: the inner screen's column below)
    end
    if (sb) then
        local x0, y0 = math.max(0, sb[1] - 6), math.max(0, sb[2] - 6);
        return { { x0, y0, math.min(w, sb[1] + sb[3] + 6) - x0, math.min(h, sb[2] + sb[4] + 6) - y0 } };
    end
    -- (fix2, Onzozo's 14:12 phone: the pad's drawer open, the layer 951 x 497, the party list under the clock) the turned
    -- inner screen at any height: the column is the screen's, not the layer's
    if (land and math.abs(w - 951) <= 4 and h >= 300) then
        local k = F.KEEPOUT_INNER_LAND;
        return { { w - k.w, 0, k.w, math.min(h, k.h) } };
    end
    return nil;
end
local function keep_clear(x, y, w, h)
    for _, k in ipairs(F.keepout or {}) do
        if (x < k[1] + k[3] and x + w > k[1] and y < k[2] + k[4] and y + h > k[2]) then
            if (x + w * 0.5 >= k[1] + k[3] * 0.5 - W * 0.5 and k[1] > W * 0.5) then x = math.max(M, k[1] - 6 - w);   -- (in from the right)
            else x = math.min(W - M - w, k[1] + k[3] + 6); end
        end
    end
    return x, y;
end
F.keep_clear = keep_clear;
F.ROUND = { vitals = 20 };   -- (hot-edges) a placed thing's own corner radius (a pill nests in the display's corner)
local function place(id, x, y, w, h)
    local p = F.pins[id];
    -- (polish) turned and not pinned: a thing set at a side's margin moves out to that side's edge where it may
    if (not (p and p.x) and F.land) then   -- (hot-edges: with no side inset too, the corners' rule)
        local r = F.ROUND[id];
        if (x <= M + 0.5 or id == 'chat') then x = x - (M - F.inset(y, h, 'left', r)); elseif (x + w >= W - M - 0.5) then x = x + (M - F.inset(y, h, 'right', r)); end
    end
    if (p and p.x) then
        x = math.max(M, math.min(W - M - w, p.x));
        y = math.max(TOP, math.min(H - M - h, p.y));
        -- (round 11) turned: a pinned thing never over a stick's disc (in, toward the middle) or the strip (up)
        if (F.land) then
            for _, a in ipairs(F.av or {}) do
                if (a[4] < H - 1 and a[3] < W * 0.5 and x < a[1] + a[3] and x + w > a[1] and y < a[2] + a[4] and y + h > a[2]) then
                    if (a[2] > H * 0.8) then y = math.max(TOP, a[2] - h - 6);
                    elseif (a[1] + a[3] * 0.5 > W * 0.5) then x = math.max(M, a[1] - w - 6);
                    else x = math.min(W - M - w, a[1] + a[3] + 6); end
                end
            end
        end
    end
    x, y = keep_clear(x, y, w, h);
    rects[id] = { x, y, w, h };
    return x, y;
end

-- the long press (and Move) on an element's zone; true while it is being moved (the caller skips taps)
local function handle(z, id, x, y, w, h)
    local now = G.now();
    if (moving == id) then
        if (z.active) then
            local p = F.pins[id] or { x = x, y = y };
            p.x, p.y = p.x + (z.dx or 0), p.y + (z.dy or 0);
            F.pins[id] = p;
        elseif (z.released) then
            -- snap: the nearer side, out of the middle, inside the picture over the pad
            local p = F.pins[id];
            if (p) then
                p.x = (p.x + w * 0.5 < W * 0.5) and M or (W - M - w);
                p.y = math.max(TOP, math.min(H - M - h, p.y));
                F.pins[id] = p;
            end
            moving = nil;
            F.save(F.ctx);
        end
        return true;
    end
    if (z.active and not z.moved) then
        if (press.id ~= id) then press = { id = id, t0 = now }; end
        if (not press.fired and now - press.t0 >= 0.5) then
            press.fired = true;
            menu = { id = id, x = math.min(W - M - 150, math.max(M, x)), y = math.max(TOP, y - 4) };
        end
    elseif (press.id == id and not z.active) then
        local fired = press.fired;
        press = {};
        if (fired) then return true; end
    end
    return false;
end

local function pin_mark(dl, id, x, y)
    if (F.pins[id]) then K.glyph(dl, 'pin', x, y, 14, C.label2, 1.5); end
end

-------------------------------------------------------------------------------- chat bubbles

local NPC_MODE = { [142] = true, [144] = true, [150] = true, [151] = true, [152] = true, [190] = true };
local TAG_COL = { party = C.teal, ls1 = C.green, ls2 = C.green, tell = C.purple, say = C.label, shout = C.orange, yell = C.orange,
    unity = C.yellow, emote = C.label2, system = C.label2 };

-- (round 8) a bubble is player chat only: a chat channel by its mode, with a sender the line names (an addon's
-- echo - "[trustsets] Summoning ..." - comes in on a chat mode without one); emotes: a line, not an addon's
-- "[name] ..."; never battle, NPC or system lines (Onzozo's screenshot: addon and debug lines as own bubbles)
local CHAT_CH = { say = true, shout = true, yell = true, tell = true, party = true, ls1 = true, ls2 = true, unity = true, emote = true };
function F.is_player_chat(e, me)
    if (e == nil or not CHAT_CH[e.ch or ''] or NPC_MODE[e.mode] or (e.text or '') == '') then return false; end
    if (e.ch == 'emote') then return not (e.text or ''):find('^%s*%[') and (e.text or ''):find('^%a') ~= nil; end
    return e.who ~= nil and e.who ~= '';
end
-- own: a line the player sent (their name as its sender; a tell's ">>who" they sent; an emote starting with their name)
function F.is_own(e, me)
    if (not e.own) then return false; end
    if (e.ch == 'emote') then return me ~= nil and me ~= '' and (e.text or ''):sub(1, #me) == me; end
    return e.who ~= nil;
end
-- (round 15) a skillchain's elements (the game's: level 1 one, level 2 two, light and darkness four)
local SC_EL = { Liquefaction = { 'Fire' }, Scission = { 'Earth' }, Reverberation = { 'Water' }, Detonation = { 'Wind' }, Induration = { 'Ice' },
    Impaction = { 'Thunder' }, Transfixion = { 'Light' }, Compression = { 'Dark' }, Fusion = { 'Fire', 'Light' }, Fragmentation = { 'Wind', 'Thunder' },
    Gravitation = { 'Earth', 'Dark' }, Distortion = { 'Water', 'Ice' }, Light = { 'Fire', 'Wind', 'Thunder', 'Light' }, Darkness = { 'Earth', 'Water', 'Ice', 'Dark' },
    Radiance = { 'Fire', 'Wind', 'Thunder', 'Light' }, Umbra = { 'Earth', 'Water', 'Ice', 'Dark' } };
-- (round 15) Onzozo's audit: a combat line short and by its kind ("Milet > Apex Toad 312"): { who, what, to, num, kind }
-- kind: 'hit' (ours), 'hurt' (to us), 'heal', 'miss', 'kill', 'chain' (skillchain, magic burst), 'other'
local function strip_the(s) return (s or ''):gsub('^[Tt]he ', ''); end
function F.combat_parts(text, party)
    local t = (text or ''):gsub('%s+$', '');
    local function ours(n) return party and party[strip_the(n)] or false; end
    local who, what, rest = t:match('^(.-) uses (.-)%. (.*)$');
    if (not who) then who, what, rest = t:match('^(.-) casts (.-)%. (.*)$'); end
    local burst = false;
    if (rest) then
        if (rest:find('^Magic Burst! ')) then burst = true; rest = rest:gsub('^Magic Burst! ', ''); end
        local to, n = rest:match('^(.-) takes (%d+) points? of damage');
        if (to) then return { who = strip_the(who), what = what, to = strip_the(to), num = n, kind = burst and 'chain' or (ours(to) and 'hurt' or 'hit') }; end
        local to2, h = rest:match('^(.-) recovers (%d+) HP');
        if (to2) then return { who = strip_the(who), what = what, to = strip_the(to2), num = h, kind = 'heal' }; end
        return { who = strip_the(who), what = what, kind = 'other', tail = rest };
    end
    local sc, to3, n3 = t:match('^Skillchain: (%a+)%. (.-) takes (%d+) points? of damage');
    if (sc) then return { who = 'Skillchain', what = sc, to = strip_the(to3), num = n3, kind = 'chain' }; end
    local a, b, n4 = t:match('^(.-) hits (.-) for (%d+) points? of damage');
    if (a) then return { who = strip_the(a), to = strip_the(b), num = n4, kind = ours(b) and 'hurt' or 'hit' }; end
    local a5, b5 = t:match('^(.-) misses (.-)%.?$');
    if (a5) then return { who = strip_the(a5), to = strip_the(b5), num = 'miss', kind = 'miss' }; end
    local a6, b6 = t:match('^(.-) defeats (.-)%.?$');
    if (a6) then return { who = strip_the(a6), to = strip_the(b6), num = 'defeated', kind = 'kill' }; end
    local who7, what7 = t:match('^(.-) uses (.-)%.?$');
    if (who7) then return { who = strip_the(who7), what = what7, kind = 'other' }; end
    return { tail = t, kind = 'other' };
end
local KIND_COL = { hit = C.orange, hurt = C.red, heal = C.green, miss = C.label2, kill = C.yellow, chain = C.purple, other = C.label2 };
F.KIND_COL = KIND_COL;
-- (round 14) the combat stack: the battle lines (xi_ui_chat's 'battle'), plain text rising at the screen's left
F.combat = {};
F.combat_out = false;   -- pulled out (a swipe right on the chat stack or the left edge's grip); cfg.combat_pin keeps it
function F.add_line(e, me)
    if (F.game_on('log')) then return; end   -- (toggles) the game's own chat window: no lines of ours over the picture
    if (e ~= nil and not require('xi_ui_demo').chat_ok(e)) then return; end   -- (fullui-video) /fullui demo: no chat
    -- (r17f logchat) xi_ui_log sorts each line: system rows (gil, items, status, addon notices) to its own list; combat
    -- the game prints on a system mode (exp, drops) with the battle lines; chat kept for the Communication column; NPC
    -- talk and prompts (interactive) never anywhere here
    if (F.Log and e ~= nil) then
        -- (hot-chat e) an NPC's words: Communication (tagged NPC), never System
        local okn, npc = pcall(F.Log.npc_of, e);
        if (okn and npc) then F.Log.add_npc(e, G.now(), npc); return; end
        local okk, k = pcall(F.Log.kind, F, e, me);
        if (okk and k == 'system') then F.Log.add_sys(e, G.now()); return; end
        if (okk and k == 'combat' and e.ch ~= 'battle') then e = F.Log.as_battle(e); end
        if (okk and k == 'chat') then F.Log.add_comm(e, G.now(), F.is_own(e, me)); end
    end
    if (e ~= nil and e.ch == 'battle' and (e.text or '') ~= '') then
        table.insert(F.combat, { e = e, t = G.now() });
        -- (round 15) a skillchain made: its elements' spells pulse on the band for the burst's 8 s
        local sc = (e.text or ''):match('Skillchain: (%a+)');
        if (sc and SC_EL[sc]) then local els = {}; for _, el in ipairs(SC_EL[sc]) do els[el] = true; end F.burst = { name = sc, els = els, t = G.now() }; end
        -- (12-11e cpk) the action packet's own row came first (F.combat_packet): its line is not shown twice
        if (F.cdedupe and not e.pkt and F.cfg.log_packets ~= false) then
            local okq, q = pcall(F.Cf.parse, e.text);
            if (okq and F.cdedupe.text(q, G.now())) then table.remove(F.combat); return; end
        end
        while (#F.combat > 40) do table.remove(F.combat, 1); end
        return;
    end
    if (e == nil or F.cfg.chat == 'page') then return; end
    if (not F.is_player_chat(e, me)) then return; end
    local life = F.cfg.life;
    local hot = e.ch == 'tell' or (me and me ~= '' and (e.text or ''):lower():find(me:lower(), 1, true) ~= nil);
    local own = F.is_own(e, me);
    if (own) then life = F.cfg.life_own; elseif (hot) then life = F.cfg.life_tell; end
    table.insert(F.bubbles, { e = e, t = G.now(), life = life, own = own });
    while (#F.bubbles > 12) do table.remove(F.bubbles, 1); end
end

local bubble_maxw;   -- (round 5) narrower while the job's panel is up beside them
-- (round 14) Onzozo: "two smoke stacks with communication being the right stack and combat text being the left". The
-- combat stack: out while pulled (cfg.combat_pin keeps it; else it goes 8 s after its last line), small lines with
-- a shadow, the newest at the foot, older ones rising and fading; a swipe left on it puts it away, its pin keeps it
local COMBAT_W = 0;
local function draw_combat(ctx, dl, foot)
    COMBAT_W = 0;
    F.combat_right = nil;
    local now = G.now();
    local pinned = F.cfg.combat_pin == true;
    local last = F.combat[#F.combat];
    if (F.combat_out and not pinned and (now - (F.combat_out_t or now)) > 8 and (last == nil or now - last.t > 8)) then F.combat_out = false; end
    if (not (F.combat_out or pinned)) then
        -- the grip at the left edge: a swipe right (or a tap) pulls the stack out (with bubbles up, a swipe on them does)
        F.grip_rect = nil;
        if (F.drawer and #F.bubbles == 0) then
            local gy = foot - 130;
            -- (round 17, step 1: the taller band) never over the left's chips, vitals or cast bar: under them, or none
            for _, id in ipairs({ 'buffs', 'vitals', 'cast', 'targets', 'capsule' }) do   -- (r17f targeting: the left-handed chips too)
                local r = rects[id];
                if (r and r[1] < 22 and r[2] < foot) then gy = math.max(gy, r[2] + r[4] + 4); end
            end
            if (F.plate_rect and F.plate_rect[1] < 22 and F.plate_rect[2] < foot) then gy = math.max(gy, F.plate_rect[2] + F.plate_rect[4] + 4); end
            if (foot - gy < 60) then return; end
            local gh = math.min(130, foot - gy);
            K.rect(dl, 2, gy + gh * 0.5 - 25, 4, 50, K.alpha(C.grab, 70), 2);
            local z = K.zone('##fu_f_combat_grip', 0, gy, 22, gh);
            hit(0, gy, 22, gh);
            F.grip_rect = { 0, gy, 22, gh };   -- (r17f targeting: the left-handed fan keeps off it, next frame)
            if (z.swipe == 'right' or K.hit(z, 'tap', 0, gy, 22, gh)) then F.combat_out, F.combat_out_t = true, now; K.haptic('light'); flog('combat stack out'); end
        end
        return;
    end
    local cw = math.floor(math.min(W * (F.land and 0.28 or 0.42), 300));
    COMBAT_W = cw + 8;
    F.combat_right = M + cw + 8;   -- (r17f: the chip's capsule keeps right of it, next frame)
    local size = K.compact and 11 or 12;
    local lh = size + 4;
    local top = math.max(H * 0.38, TOP + 150);
    for _, id in ipairs({ 'buffs', 'vitals', 'cast', 'targets' }) do   -- (clear of the left's chips above it)
        local r = rects[id];
        if (r and r[1] < M + cw and r[2] + r[4] + 30 > top and r[2] < foot) then top = r[2] + r[4] + 30; end
    end
    local n = math.floor((foot - top) / lh);
    local x0 = M;
    local y = foot;
    local shown = 0;
    -- the party's names: a hit on one of them is a hurt (red), not ours (orange)
    local party = {};
    for _, m in ipairs(ctx.party or {}) do if (m.name) then party[m.name] = true; end end
    lh = size + 8;
    n = math.floor((foot - top) / lh);
    for i = #F.combat, 1, -1 do
        if (shown >= n) then break; end
        local c = F.combat[i];
        local age = now - c.t;
        local a = pinned and math.max(0.55, 1 - age / 60) or math.max(0.35, math.min(1, 1 - (age - 20) / 30));
        if (c.parts == nil) then c.parts = F.combat_parts(c.e.text, party); end
        local p = c.parts;
        -- one line: who (what) > to  num, the number in its kind's colour; fitted to the stack's width
        local segs = {};
        if (p.who) then segs[#segs + 1] = { p.who, C.label, 'semibold' }; end
        if (p.what) then segs[#segs + 1] = { p.what, C.label2 }; end
        if (p.to) then segs[#segs + 1] = { '>', C.label3, 'arrow' }; segs[#segs + 1] = { p.to, C.label }; end
        if (p.num) then segs[#segs + 1] = { p.num, KIND_COL[p.kind] or C.label, 'semibold' }; end
        if (p.tail) then segs[#segs + 1] = { p.tail, C.label2 }; end
        local tw, room = 0, cw - 12;
        for k, sg in ipairs(segs) do
            local w2 = (sg[3] == 'arrow') and 10 or K.tw(sg[1], size, sg[3]);
            if (tw + w2 > room) then sg[1] = K.fit(sg[1], size, math.max(20, room - tw), sg[3]); w2 = K.tw(sg[1], size, sg[3]); end
            sg.w = w2; tw = tw + w2 + ((k < #segs) and 5 or 0);
        end
        y = y - lh;
        shown = shown + 1;
        -- a soft dark backing (the picture behind never washes the words out)
        K.rect(dl, x0 - 4, y - 3, math.min(cw, tw + 12), size + 6, K.alpha(C.backing, math.floor(120 * a)), (size + 6) * 0.5);
        K.rect(dl, x0 - 4, y - 3, 3, size + 6, K.fade(KIND_COL[p.kind] or C.label2, 0.9 * a), 1.5);
        local sx = x0 + 4;
        for _, sg in ipairs(segs) do
            if (sg[3] == 'arrow') then K.glyph(dl, 'chevron_r', sx + 4, y + size * 0.5 + 1, size + 4, K.fade(C.label3, a), 1.6);
            else K.text(dl, sx, y, size, K.fade(sg[2], a), sg[1], sg[3]); end
            sx = sx + sg.w + 5;
        end
    end
    if (#F.combat == 0) then y = foot - lh; K.text(dl, x0, y, size, C.label3, 'No combat yet'); end
    -- the head: its pin
    local hy = y - 22;
    K.glyph(dl, 'swords', x0 + 8, hy + 9, 12, C.label2, 1.4);
    K.text(dl, x0 + 18, hy + 2, 11, C.label2, 'Combat', 'semibold');
    -- (r17f2) no pin glyph in its head (pinning: the hold menus and Layout)
    local z = K.zone('##fu_f_combat', x0, hy - 6, cw, foot - hy + 6);
    hit(x0, hy - 6, cw, foot - hy + 6);
    if (z.swipe == 'left') then F.combat_out = false; F.cfg.combat_pin = false; K.haptic('light'); return; end
    if (z.held or z.down) then F.combat_out_t = now; end
end

-- a tap on a bubble: the chat line opened to answer it (a tell to its sender, else its channel)
local REPLY = { party = '/p ', ls1 = '/l ', ls2 = '/l2 ', say = '/s ', shout = '/sh ', yell = '/y ', unity = '/u ', emote = '/s ' };
local function draw_bubbles(dl, foot, paused, ctx)
    F.chat_btn, F.slash_rect = nil, nil;
    if (F.cfg.chat == 'page') then return; end
    -- (r17f logchat) the combined log (xi_ui_log, F.Log): chat, combat and system rows in one stack, pulled out into
    -- columns; the drawer model (and typing in it). A failure falls back to the stacks below for that frame.
    if (F.Log and F.Log.on(F) and (F.drawer or (F.sit == 'compose' and F.cfg.pad ~= 'classic'))) then
        local okl, err = pcall(F.Log.draw, F, { dl = dl, foot = foot, base = F.stack_base, paused = paused, ctx = ctx, W = W, H = H, M = F.inset(foot - 48, 48, (F.cfg.left == true) and 'right' or 'left'), TOP = TOP,   -- (polish: turned, the chat button and its grip at the edge)
           
            rects = rects, hit = hit, place = place, flog = flog, maxw = bubble_maxw });
        if (okl) then return; end
        F.fail('log', err);
        F.chat_btn = nil;
    end
    local now = G.now();
    COMBAT_W = 0;
    if (ctx and not paused and F.drawer) then local okc = pcall(draw_combat, ctx, dl, foot); if (not okc) then COMBAT_W = 0; end end
    local maxn = (F.screen == 'cover') and F.cfg.max_cover or F.cfg.max_inner;
    local pinned = F.pins.chat ~= nil;
    -- age out; the oldest leave early past the count
    for i = #F.bubbles, 1, -1 do
        local b = F.bubbles[i];
        if (paused) then b.t = b.t + (now - (b.seen or now)); end
        b.seen = now;
        if (not pinned and now - b.t > b.life) then table.remove(F.bubbles, i); end
    end
    while (#F.bubbles > maxn) do table.remove(F.bubbles, 1); end
    for _, b in ipairs(F.bubbles) do b.rect = nil; end   -- (round 14) this frame's only: a bubble past the floor has none
    -- (round 15) Onzozo's audit: one tap to start typing. No bubbles up: a small chat button where the stack would be
    -- (the stack's own tap answers a line when there are some; the band's Utility has Type too)
    local r = 18;
    -- (r17d3, Onzozo: "I tried to hit the chat bubble ... I pressed it again and then it disappeared": a line had come in and
    -- the bubbles took its place) always there in the drawer model: the bubbles start above it, a pulled-out combat
    -- stack beside it
    local cx, cy = M + ((COMBAT_W > 0) and (COMBAT_W + 4) or 26) + r, foot - r - 4;
    local jr0 = rects.job;
    local clear = F.pop == nil and not F.classic_now and not F.gm_covers(cx - r, cy - r, 2 * r, 2 * r);   -- (r17j: never on a game window left to the game)
    for id, rr in pairs(rects) do   -- (never over anything else of ours: the band, pinned buffs, a lifted window...)
        if (id ~= 'chat' and rr[3] and cx + r > rr[1] and cx - r < rr[1] + rr[3] and cy + r > rr[2] and cy - r < rr[2] + rr[4]) then clear = false; end
    end
    if (jr0 and cx + r > jr0[1] and cx - r < jr0[1] + jr0[3] and cy + r > jr0[2] and cy - r < jr0[2] + jr0[4]) then clear = false; end
    local btn = false;
    if (clear and not paused and F.drawer and ctx and ctx.compose and F.cfg.chat_button ~= false) then
        btn = true;
        F.chat_btn = { cx, cy, r };   -- (r17d2) where it is this frame (the previews' tap test)
        local z = K.zone('##fu_f_chatbtn', cx - r - 2, cy - r - 2, 2 * r + 4, 2 * r + 4);
        hit(cx - r - 2, cy - r - 2, 2 * r + 4, 2 * r + 4);
        local pr = K.hit(z, 'press', cx - r - 2, cy - r - 2, 2 * r + 4, 2 * r + 4);
        K.circle(dl, cx, cy, r, K.alpha(C.disc, pr and 230 or 170));
        K.circle(dl, cx, cy, r, K.alpha(C.press_hi, 40), false, 1);
        if (not (F.Targeting and F.Targeting.small and F.Targeting.small(dl, 'Chat_medal', cx, cy, 2 * r, pr))) then K.glyph(dl, 'chat', cx, cy, 18, C.label2, 1.6); end   -- (fanicons)
        if (K.long(z, cx - r - 2, cy - r - 2, 2 * r + 4, 2 * r + 4)) then flog('chat button: a command line (/)'); ctx.compose('/');   -- (r17f1) a hold: "/"
        elseif (K.hit(z, 'tap', cx - r - 2, cy - r - 2, 2 * r + 4, 2 * r + 4)) then K.haptic('light'); flog('chat button: typing'); ctx.compose(''); end
        -- (jobicons lane, Onzozo 8 Dec) the "/" key beside it: an EMPTY command line starting with "/" every time
        local kr = 15;
        local kx = cx + r + 8 + kr;
        local zx, zy, zw, zh = kx - 20, cy - 22, 40, 44;
        local kclear = true;
        for id, rr in pairs(rects) do
            if (id ~= 'chat' and rr[3] and zx + zw > rr[1] and zx < rr[1] + rr[3] and zy + zh > rr[2] and zy < rr[2] + rr[4]) then kclear = false; end
        end
        if (kclear) then
            local zk = K.zone('##fu_f_slashkey', zx, zy, zw, zh);
            hit(zx, zy, zw, zh);
            F.slash_rect = { zx, zy, zw, zh };   -- (r17r1) where it is this frame (the engaged check)
            local pk = K.hit(zk, 'press', zx, zy, zw, zh);
            K.circle(dl, kx, cy, kr, K.alpha(C.disc, pk and 230 or 170));
            K.circle(dl, kx, cy, kr, K.alpha(C.press_hi, 40), false, 1);
            if (not (F.Targeting and F.Targeting.small and F.Targeting.small(dl, 'Command_medal', kx, cy, 2 * kr, pk))) then K.text_c(dl, kx - kr, K.vc(cy - kr, 2 * kr, 17), 2 * kr, 17, C.label2, '/', 'bold'); end
            if (K.hit(zk, 'tap', zx, zy, zw, zh)) then K.haptic('light'); flog('slash key: a command line (/)'); ctx.compose('/'); end
        end
    end
    if (#F.bubbles == 0 or paused) then return; end
    if (btn) then foot = cy - r - 8; end   -- (the stack above the button)
    -- (round 5) narrower than the picture's middle: the character stays in sight; longer lines wrap
    local bw = math.floor(W * ((F.screen == 'cover') and 0.55 or 0.45));
    if (bubble_maxw and bubble_maxw < bw) then bw = math.floor(bubble_maxw); end
    if (COMBAT_W > 0) then bw = math.min(bw, math.floor(W * (F.land and 0.62 or 0.98) - COMBAT_W - M), math.floor(W - M - F.PARTY_W() - 8 - (M + COMBAT_W))); end
    local x0, y = place('chat', M + COMBAT_W, foot - 10, bw, 10);
    y = foot;
    local ztop, zbx = foot, nil;
    if (F.pins.chat) then y = F.pins.chat.y + 10; end
    local floor_y = H * 0.4;
    -- (round 17b) the stack never over another element: its floor is under the lowest thing of ours above the foot in
    -- its column (the plate, vitals, buffs, party, cast bar); with no room, no bubbles (typing on the cover upright)
    do
        local cx0, cx1 = x0, x0 + bw;
        local function under(r)
            if (r and r[3] and r[1] < cx1 and r[1] + r[3] > cx0 and r[2] < foot) then floor_y = math.max(floor_y, r[2] + r[4] + 6); end
        end
        for id, rr in pairs(rects) do if (id ~= 'chat') then under(rr); end end
        under(F.plate_rect);
    end
    F.chat_floor = floor_y;
    local size, cap = K.compact and 14 or 15, 12;
    for i = #F.bubbles, 1, -1 do
        local b = F.bubbles[i];
        local e = b.e;
        if (b.lines == nil or b.bw ~= bw) then   -- laid out once (again if the width changes)
            b.bw = bw;
            local lines = K.wrap(e.text or '', size, bw - 24);
            if (#lines > 4) then lines = { lines[1], lines[2], lines[3], K.fit(lines[4] .. ' ' .. lines[5], size, bw - 24) }; end
            b.lines = lines;
            local tw = 0;
            for _, l in ipairs(lines) do tw = math.max(tw, K.tw(l, size)); end
            local head = b.own and '' or (e.who or Chat.TAG[e.ch] or '');
            b.head = head;
            tw = math.max(tw, K.tw(head, cap, 'semibold'));
            b.w = math.min(bw, tw + 24);
            b.h = 10 + ((head ~= '') and (cap + 3) or 0) + #lines * (size + 3) + 6;
        end
        local age = now - b.t;
        local a = pinned and 1 or math.max(0, math.min(1, (b.life - age) / F.cfg.fade));
        local drift = pinned and 0 or math.min(age, b.life) * 1.5;
        y = y - b.h - 6;
        local by = y - drift;
        if (by < floor_y) then break; end
        local bx = x0;
        b.rect = { bx, by, b.w, b.h };
        ztop = by;
        local bg = b.own and K.alpha(C.tint, 200) or K.alpha(C.elevated, 196);
        K.rect(dl, bx, by, b.w, b.h, K.fade(bg, a), 16);
        local ty = by + 8;
        if (b.head ~= '') then
            K.text(dl, bx + 12, ty, cap, K.fade(TAG_COL[e.ch] or C.label2, a), b.head, 'semibold');
            ty = ty + cap + 3;
        end
        for _, l in ipairs(b.lines) do
            K.text(dl, bx + 12, ty, size, K.fade(b.own and C.on_tint or C.label, a), l);
            ty = ty + size + 3;
        end
    end
    -- (round 14) the drawer model: the stack's touches (only where bubbles are; the rest is the move stick): a tap on
    -- one answers it, a swipe right pulls the combat stack out beside it
    if (F.drawer and ctx and ztop < foot and require('xi_ui_flow').taps(F.cfg, false)) then   -- (fixes 12-11: by default a picture only)
        local z = K.zone('##fu_f_chatstack', x0, ztop, bw, foot - ztop);
        for _, b in ipairs(F.bubbles) do
            local r = b.rect;
            if (r and r[3] > 0) then
                hit(r[1], r[2], r[3], r[4]);
                if (K.hit(z, 'tap', r[1], r[2], r[3], r[4]) and ctx.compose) then
                    local e = b.e;
                    local pre = (e.ch == 'tell' and e.who and not b.own) and ('/t ' .. e.who .. ' ') or (REPLY[e.ch] or '');
                    ctx.compose(pre);
                end
            end
        end
        if (z.swipe == 'right') then F.combat_out, F.combat_out_t = true, now; K.haptic('light'); flog('combat stack out'); end
    end
end

-------------------------------------------------------------------------------- party, targets, buffs

local expanded_card = nil;
-- (round 5) the right-hand stack: its top (under a banner while one is up), its foot (above the job's panel)
-- and each card's touch: 40 pt at least (the card slimmer, its slot the touch)
local stack_top, stack_foot = TOP, nil;
local okArt, Art = pcall(require, 'xi_ui_art');
if (not okArt) then Art = nil; end
do   -- (group pack) the group data and its drawing pieces (fields of F: the main chunk is near Lua's local limit)
    local okg, Gm = pcall(require, 'xi_ui_group'); F.Grp = okg and type(Gm) == 'table' and Gm or nil;
    local okf, Fm = pcall(require, 'xi_ui_frames'); F.Fr = okf and type(Fm) == 'table' and Fm or nil;
end
F.PARTY_W = function () return (K.compact and 124 or 140) + (K.hud_large and 16 or 0); end
-- (round 11) compact by default: a job badge, the name and HP% on one line, a thin HP bar, MP and TP as hairlines
-- (24 pt a row, one glass card for the lot); a row grows (HP, MP, TP in numbers) on a tap or while its HP is under
-- half. Your own row is not here: your HP, MP and TP are in the pad's ticker (portrait) or the vitals (turned).
local function draw_party(ctx, dl)
    if (F.game_on('party')) then return nil; end   -- (toggles) the game's own party list instead
    local all = ctx.party or {};
    -- (group pack) the members dressed by xi_ui_group: buffs, KO, the debuff a spell lifts, the one tap (sug); the
    -- alliance's two other parties under the party as cells
    local groups = nil;
    if (F.Grp) then local okg, g = pcall(F.Grp.frames_cached, ctx); if (okg and type(g) == 'table') then groups = g; end end
    local ally = groups ~= nil and #groups > 1;
    if (#all < 2 and not F.pins.party and not ally) then return nil; end
    local dressed = {};
    for _, m in ipairs(groups and groups[1].members or {}) do dressed[m.name or ''] = m; end
    local party = {};
    for i, m in ipairs(all) do if (i > 1) then party[#party + 1] = dressed[m.name or ''] or m; end end
    local pw = F.PARTY_W();
    local ch, big_h, gap = 30, 44 + (K.hud(10) - 10), 2;   -- (hud review: 26 / 40, before the HP bar was 6 pt high)
    -- (fix2, Onzozo's 14:12 phone: the party list top right, member 1 under iOS's clock) under the Curated preset, turned: the
    -- left edge under our own bars (the HP / MP / TP capsule, last frame's place), never under iOS's status items
    local left = F.land and F.curated_on and F.curated_on() and not F.pins.party;
    local vr = left and (F.mem_rects.vitals or rects.vitals) or nil;
    local ptop = left and math.max(stack_top, vr and (vr[2] + vr[4] + 8) or (stack_top + 52)) or stack_top;
    local br = left and (F.mem_rects.buffs or rects.buffs) or nil;   -- (and under the buffs when they are under the bars)
    if (br and vr and br[2] >= vr[2] + vr[4] - 2 and br[1] < M + pw) then ptop = math.max(ptop, br[2] + br[4] + 8); end
    local room = (stack_foot or H) - ptop - 12;
    -- (round 15) Onzozo's audit: only the single lowest member under half opens its detail by itself (a tap opens any)
    local lowest = nil;
    -- (hud review) never a member who is down: the lowest is the one a Cure can still help
    for _, m in ipairs(party) do if (not m.dead and not m.away and (m.hpp or 1) > 0 and (m.hpp or 1) < 0.5 and (lowest == nil or m.hpp < lowest.hpp)) then lowest = m; end end
    local function hh_of(m) return ((expanded_card == m.name) or m == lowest) and big_h or ch; end
    local h = 0;
    local cut = {};
    -- (hud review) too short for them all at full height: slimmer rows, then no opened row; if some still do not fit, the
    -- one to heal first is always among those shown
    local function need() local t = 0; for _, m in ipairs(party) do t = t + hh_of(m) + gap; end return t; end
    if (not F.pins.party and need() > room) then ch, big_h = 26, 40 + (K.hud(10) - 10); end
    if (not F.pins.party and need() > room and #party * (ch + gap) <= room) then big_h = ch; end   -- (only when that shows them all)
    local keep = (lowest and not F.pins.party) and (hh_of(lowest) + gap) or 0;
    for _, m in ipairs(party) do
        local mh = hh_of(m);
        if (m == lowest) then keep = 0; end
        if (F.pins.party or h + mh + gap + keep <= room) then cut[#cut + 1] = m; h = h + mh + gap; end
    end
    party = cut;
    if (#party == 0) then h = ally and 6 or 30; else h = h - gap + 12; end
    local ah = (ally and F.Fr) and F.Fr.ally_h(groups) or 0;
    if (ah > 0 and (F.pins.party or h + ah + 4 <= room)) then h = h + ah + 4; else ah = 0; end
    local x, y = place('party', left and M or (W - M - pw), ptop, pw, h);
    if (not left) then x = keep_clear(x, y, pw, h); end   -- (fix2) never under iOS's status items
    local z = K.zone('##fu_f_party', x, y, pw, h);
    hit(x, y, pw, h);
    local busy = handle(z, 'party', x, y, pw, h);
    K.glass(dl, x, y, pw, h, K.R.card, 'thin', 2);
    local cy = y + 6;
    local Fr = F.Fr;
    for i, m in ipairs(party) do
        local mh = hh_of(m);
        local big = mh > ch;
        local on = ctx.tidx ~= 0 and ctx.tidx == m.tidx;
        if (on) then K.rect(dl, x + 3, cy - 1, pw - 6, mh, K.fade(C.tint, 0.22), 8); K.stroke(dl, x + 3, cy - 1, pw - 6, mh, K.fade(C.tint, 0.8), 8, 1.2); end
        local pressed = (not busy) and K.hit(z, 'press', x, cy - gap * 0.5, pw, mh + gap);
        if (pressed and not on) then K.rect(dl, x + 3, cy - 1, pw - 6, mh, C.fill, 8); end
        local bs = 16;
        -- (group pack) the one tap where the job's badge is: a coloured dot (a Cure, the debuff's cure, a Raise) that casts
        -- on this member at once; its finger area the card's first 30 pt
        local dot = (Fr and m.sug and F.cfg.heal_dots ~= false) and m.sug or nil;
        if (dot) then
            local fam = tostring(dot.spell or ''):gsub(' [IVX]+$', '');
            local urgent = m == lowest and (fam == 'Cure' or fam == 'Curaga');   -- (the one to heal first: red and larger)
            if (Fr.heal_dot(dl, busy and {} or z, x + 8 + bs * 0.5, cy + ch * 0.5 - 2, urgent and 12.5 or 9.5, dot, 15, urgent)) then
                flog('party: one tap ' .. dot.spell .. ' on ' .. tostring(m.name)); K.haptic('medium'); F.Grp.cast(m, dot.spell);
            end
        elseif (Art) then   -- (r17r2) a trust (no job in its party data): its job from the trusts' list, else no badge
            local jb = F.member_job(m);
            if (jb ~= '') then Art.job(dl, jb, x + 8, cy + ch * 0.5 - 10, bs); end
        end
        local nx = x + 8 + bs + 6;
        local pct = m.dead and 'KO' or (math.floor((m.hpp or 0) * 100 + 0.5) .. '');
        local low = m.dead or (m.hpp or 1) < 0.5;
        local ns, ps = K.hud(12), K.hud(11);
        local pc_w = K.tw(pct, ps, 'semibold');
        -- (group pack) the worst debuff a spell lifts: its icon before the HP
        local fx = 0;
        if (Fr and m.fix and Art) then fx = 14; Art.status(dl, G.status_icon(m.fix.id), x + pw - 10 - pc_w - 3 - 12, cy + 3, 12, true, G.buff_name(m.fix.id)); end
        local nm, nsz = K.fit_shrink(m.name or '?', ns, x + pw - 10 - pc_w - 6 - fx - nx, 'semibold', 9);   -- (hud review: a long name smaller before it is cut)
        K.text(dl, nx, cy + 3 - (nsz - 12) * 0.5, nsz, m.away and C.label2 or C.label, nm, 'semibold');
        K.text_r(dl, x + pw - 10, cy + 3.5 - (ps - 11) * 0.5, ps, low and C.red or C.label2, pct, 'semibold');
        local bx, bw = nx, x + pw - 10 - nx;
        local slim = ch < 30;
        local by2, bh2 = cy + (slim and 23 or 26), slim and 1.5 or 2;
        K.bar(dl, bx, cy + 18, bw, slim and 4 or 6, m.hpp or 0, K.hp_col(m.hpp or 0));
        K.bar(dl, bx, by2, bw * 0.5 - 2, bh2, m.mpp or 0, C.tint);
        K.bar(dl, bx + bw * 0.5 + 2, by2, bw * 0.5 - 2, bh2, math.min(1, (m.tp or 0) / 1000), K.tp_col(m.tp));
        if (big) then
            if (Fr and m.buffs and #m.buffs > 0) then Fr.icons(dl, m.buffs, x + 10, cy + ch + 1, pw - 20, 10, { gap = 2 });
            else local hs = K.hud(10); K.text(dl, x + 10, cy + ch, hs, C.label2, K.fit_shrink(('HP %d · MP %d · TP %d'):format(m.hp or 0, m.mp or 0, m.tp or 0), hs, pw - 20, nil, 9)); end
        end
        -- (group pack) a long press: the member on the Party page (their status and every spell that can go on them)
        local Pp = ctx.pages and ctx.pages.Party;
        if (not busy and Pp and Pp.open_member and K.long(z, x, cy - gap * 0.5, pw, mh + gap)) then F.open('Party', ctx); Pp.open_member(m.name);
        elseif (not busy and not (dot and K.hit(z, 'tap', x, cy - gap * 0.5, 30, mh + gap)) and K.hit(z, 'tap', x, cy - gap * 0.5, pw, mh + gap)) then
            if (m.tidx and m.tidx > 0) then G.set_target(m.tidx); end
            expanded_card = (expanded_card == m.name) and nil or m.name;
        end
        cy = cy + mh + gap;
    end
    if (ah > 0) then
        if (#party > 0) then K.hairline(dl, x + 8, cy + 1, x + pw - 8); end
        local _, t = Fr.ally_grid(ctx, dl, busy and {} or z, x + 8, cy + 4, pw - 16, groups, busy);
        if (t) then
            if ((t.tidx or 0) > 0 and not t.away) then G.set_target(t.tidx); else G.cmd('/target ' .. G.slot_token(t.slot)); end   -- (an alliance member: the cursor alone, as a party row's member pick)
        end
    end
    pin_mark(dl, 'party', x + pw - 6, y - 6);
    return y + h;
end

-- (round 11) the other monsters only while two or more are on your party (claimed): three at most, small, under
-- the party; the targeted one is the plate's. Pinned: always (the nearest).
-- (r17f, Onzozo: "they should be on the right-hand pane up against the right wall, so they're easy to reach with a thumb.
-- So if I press River Crab, I can press attack right next to it") the drawer model's nearby chips in the thumb zone:
-- against the right edge (the left with the controls on the left), the lower middle of the side (45-75% of the
-- height upright, 35-80% turned), nearest lowest, above the band, the drawer's clusters and the capsule; the target
-- among them (ticked) with its main action and an X (the game's cancel) right beside it, to its inside
-- a monster's HP bar by whose fight it is (WoW's: red your party's, grey another's, yellow nobody's yet): the chips' and
-- (hud review) the target plate's, so an enemy's health never looks like a friend's
function F.claim_col(claim) return (claim == 'party') and C.red or (claim == 'other') and (C.gray or C.label3) or (C.yellow or C.orange); end
F.THUMB_CH = 40;
-- (hud review) the side pair's own corner (Kraken, Game): its left edge and its top. What else goes at the right keeps out
-- of it, so the pair never has to move
function F.side_corner()
    local Sd = F.Side;
    local open = F.drawer and F.drawer.open;
    local w = 2 * Sd.D + Sd.GAP;
    local foot = open and (H - 4) or (H - 12);
    local mr = F.land and math.max(F.EDGE, F.inset(foot - Sd.D - Sd.LABEL, Sd.D + Sd.LABEL, 'right', 0)) or M;   -- (as F.draw_side has it)
    foot = F.keep_foot(foot, W - mr - w, W - mr);
    return W - mr - w, foot - (F.pad_low_band and 44 or (Sd.D + Sd.LABEL)), W - mr;
end
-- (r17f targeting) the thumb column's foot: above the home capsule, the band, the drawer's cluster on that side and
-- (fan = true) the open fan; x0..x1 the column. F.thumb_foot_lowered: something pushed it up from the zone's foot
function F.thumb_foot(x0, x1, zone_foot, with_fan)
    local foot = zone_foot;
    local _, hy = F.home_rect_of();
    foot = math.min(foot, hy - 8);
    local j = rects.job;
    if (j and j[1] < x1 and j[1] + j[3] > x0) then foot = math.min(foot, j[2] - 8); end
    for _, a in ipairs(F.av or {}) do
        if (a[2] > F.H_full * 0.3 and a[4] < F.H_full - 1 and a[1] < x1 and a[1] + a[3] > x0) then foot = math.min(foot, a[2] - 8); end
    end
    if (F.drawer and F.drawer.open) then foot = math.min(foot, F.drawer.y - 8);
    elseif (F.side_on and F.side_on() and F.Side) then   -- (hud review) above the side pair's corner
        local sx, sy, sr = F.side_corner();
        if (sx - 4 < x1 and sr + 4 > x0) then foot = math.min(foot, sy - 12); end
    end
    if (with_fan) then   -- (the fan's buttons in this column, last frame's: the chips sit above them)
        for _, b in ipairs(F.fan_boxes or {}) do if (b[1] < x1 and b[3] > x0) then foot = math.min(foot, b[2] - 8); end end
    end
    return foot;
end
-- (r17r2) a party member's job for its badge: the party data's; a trust's (whose data has none) from the trusts'
-- list when every trust of that party name has the one job, else '' (no badge: never the game's "NON")
function F.member_job(m)
    local j = m and m.job or '';
    if (j ~= '' and j ~= 'NON') then return j; end
    if (not (G.is_trust and G.is_trust(m))) then return ''; end
    local Tr = package.loaded['xi_ui_trusts'];
    if (type(Tr) == 'table' and Tr.job_of) then local ok, r = pcall(Tr.job_of, m.name); if (ok and type(r) == 'string') then return r; end end
    return '';
end
-- (r17r3) a chip's name in w points: 13 pt, else 12, else 11; else cut in the middle (UTF-8 whole characters) keeping
-- the end ("Desert Dh...mel 2", "Locus Ghos...Crab"), so two alike still differ
function F.chip_name(name, w)
    name = tostring(name or '?');
    for _, sz in ipairs({ 13, 12, 11 }) do if (K.tw(name, sz, 'semibold') <= w) then return name, sz; end end
    local sz = 11;
    local cps = {};
    for ch in name:gmatch('[%z\1-\127\194-\244][\128-\191]*') do cps[#cps + 1] = ch; end
    local n = #cps;
    local tail_n = math.min(n - 1, 5);
    local last = name:match('(%S+)$') or '';
    if (#last > 0 and #last < #name and K.tw(last, sz, 'semibold') <= w * 0.45) then
        local c = 0; for _ in last:gmatch('[%z\1-\127\194-\244][\128-\191]*') do c = c + 1; end
        tail_n = c;
    end
    local tail = table.concat(cps, '', n - tail_n + 1, n);
    local head_n = n - tail_n;
    while (head_n > 1) do
        local s = (table.concat(cps, '', 1, head_n):gsub('%s+$', '')) .. '...' .. tail;
        if (K.tw(s, sz, 'semibold') <= w) then return s, sz; end
        head_n = head_n - 1;
    end
    return K.fit(name, sz, w, 'semibold'), sz;
end
-- (r17r2, Onzozo: "I'm having trouble accurately pressing on the enemies within range targets") the chips' order, steady:
-- claimed by you first, then the nearest, but two whose distances are within F.CHIP_SWAP_Y yalms keep the order they
-- had (monsters walking about no longer swap places every few frames), and while a finger is on the column and for
-- F.CHIP_HOLD s after it lifts nothing moves at all: the chip under the finger at the press is the one the lift picks
-- (a gone one drops out, a new one joins at the end)
F.CHIP_SWAP_Y, F.CHIP_HOLD = 2.5, 0.8;
F.chip_rank, F.chip_hold_until = {}, 0;
function F.chip_order_of(list)
    local now = K.now or os.clock();
    local prev = F.chip_rank or {};
    local out;
    if (now < (F.chip_hold_until or 0)) then
        out = {};
        local kept, fresh = {}, {};
        for _, t in ipairs(list) do if (prev[t.idx]) then kept[#kept + 1] = t; else fresh[#fresh + 1] = t; end end
        table.sort(kept, function (a, b) return prev[a.idx] < prev[b.idx]; end);
        table.sort(fresh, function (a, b) return a.dist < b.dist; end);
        for _, t in ipairs(kept) do out[#out + 1] = t; end
        for _, t in ipairs(fresh) do out[#out + 1] = t; end
    else
        out = {};
        for i, t in ipairs(list) do out[i] = t; end
        table.sort(out, function (a, b)
            if ((a.claim == 'party') ~= (b.claim == 'party')) then return a.claim == 'party'; end
            if (a.dist ~= b.dist) then return a.dist < b.dist; end
            return a.idx < b.idx;
        end);
        for i = 1, #out - 1 do   -- (near enough to equal: the order they had)
            local a, b = out[i], out[i + 1];
            if ((a.claim == 'party') == (b.claim == 'party') and prev[a.idx] and prev[b.idx] and prev[b.idx] < prev[a.idx]
                and math.abs(a.dist - b.dist) < F.CHIP_SWAP_Y) then out[i], out[i + 1] = b, a; end
        end
    end
    local rank = {};
    for i, t in ipairs(out) do rank[t.idx] = i; end
    F.chip_rank = rank;
    return out;
end
local function draw_targets_thumb(ctx, dl, mobs)
    F.chip_rects = {};
    if (F.sit == 'compose') then F.chip_capsule = nil; return; end   -- (typing: the keyboard's time)
    local Tg = F.Targeting;
    local cur = ctx.tidx ~= 0 and G.entity(ctx.tidx) or nil;
    local list = {};
    if (cur and cur.kind == 'mob') then
        -- (hotfix tgt) the target you picked keeps its chip (its Attack / X beside it) even when it is not fighting you:
        -- the column is your target plus what fights you or your party, nothing else
        for _, t in ipairs(G.mobs(30)) do if (t.idx == ctx.tidx) then list[1] = t; end end
    end
    local maxn = F.Edge and F.Edge.CAP or (Tg and Tg.CHIPS or 3);
    -- (r17r3) more near than fit: pages of them, a "+N" pill above the column turns to the next (the target's chip stays)
    local others = {};
    for _, t in ipairs(mobs) do if (t.idx ~= ctx.tidx) then others[#others + 1] = t; end end
    local per = math.max(1, maxn - #list);
    local pages = math.max(1, math.ceil(#others / per));
    F.chip_page = (F.chip_page or 0) % pages;
    for i = F.chip_page * per + 1, math.min(#others, F.chip_page * per + per) do list[#list + 1] = others[i]; end
    local total = #others + ((list[1] and list[1].idx == ctx.tidx) and 1 or 0);
    -- (spec) claimed by you first, then the nearest: the first is the lowest, at the thumb
    list = F.chip_order_of(list);
    if (#list == 0) then F.chip_capsule = nil; return; end
    local n = #list;
    local ch, gap = Tg and Tg.CHIP_H or F.THUMB_CH, Tg and Tg.CHIP_GAP or 8;
    -- (visuals, Onzozo: "they're not hitting the far right wall, and they're kind of wide") narrow tabs flush with the
    -- screen's side: the pill runs off the edge so only its inner end is round; turned, kept clear of the island
    local pw = Tg and Tg.CHIP_W or 128;
    local left = F.cfg.left == true;
    local x = left and 0 or (W - pw);
    if (F.land and F.strict_inset()) then local sd = left and (F.SIDE_L or 0) or (F.SIDE_R or 0); if (sd > 0) then x = left and sd or (W - pw - sd); end end   -- (fix2) iOS's turned safe area; (hot-edges) this side's own
    -- the thumb zone (spec: 45-75% of the screen's height upright, 35-80% turned), its foot raised over the home
    -- capsule, the band, the drawer and a cluster of the drawer's on this side, and the fan
    local z0, z1 = 0.45, F.land and 0.80 or 0.75;
    if (Tg) then z0, z1 = Tg.zone(F.land); end
    -- (r17r3, Onzozo: "closer to the edge") turned with iOS's status items on this side (F.keepout): the column under them,
    -- flush to the edge, rather than pushed in toward the middle beside them
    do
        local HF0 = F.H_full or H;
        for _, k in ipairs(F.keepout or {}) do
            local kside = (k[1] + k[3] * 0.5 > W * 0.5) ~= (F.cfg.left == true);
            if (kside and F.land and HF0 > 0 and not F.fan_open) then z0 = math.max(z0, (k[2] + k[4] + 6) / HF0); z1 = math.max(z1, math.min(0.82, z0 + 0.36)); end   -- (the open fan's corner: the chips keep above it, as before)
        end
    end
    local HF = F.H_full or H;
    -- (visuals) high on the side; only when the party (or the plate) reaches past the high zone's foot, the old zone
    local under = math.max((rects.party and (rects.party[2] + rects.party[4] + 8)) or 0, (F.plate_rect and (F.plate_rect[2] + F.plate_rect[4] + 8)) or 0);
    local need = under + n * ((Tg and Tg.CHIP_H or 40) + (Tg and Tg.CHIP_GAP or 8));
    if (Tg and need > HF * z1) then
        if (need <= HF * (Tg.ZONE_MAX or 0.62)) then z1 = need / HF;   -- (just under a long party: still above the thumb)
        else z0, z1 = Tg.zone(F.land, true); end
    end
    F.chip_zone = { z0, z1 };   -- (r17r3: the zone used, for the checks)
    local zfoot = math.floor(HF * z1);
    -- (the fan's buttons, last frame's, only where the fan is up for its own reason: open, no target (the context's
    -- Reply, Join ...) or a target that is no monster; a monster's fan shows only while its chip is missing, so the chips never make room for that one)
    local cx0, cx1 = x, x + pw;   -- (the target's capsule beside its chip: its width in the column too)
    if (cur and cur.kind == 'mob') then if (left) then cx1 = cx1 + 230; else cx0 = cx0 - 230; end end
    for _, k in ipairs(F.keepout or {}) do   -- (r17r3) the column may move in beside iOS's items: the fan there counts too
        if (left and k[1] < pw) then cx1 = cx1 + k[3]; elseif (not left and k[1] + k[3] > W - pw) then cx0 = cx0 - k[3]; end
    end
    local foot = F.thumb_foot(cx0, cx1, zfoot, F.fan_open == true or not (cur ~= nil and cur.kind == 'mob'));
    local pbr = F.PetBar and F.PetBar.rect;   -- (r17f petbar) its capsule (a row above the band) in this column: above it
    if (pbr and pbr[1] < x + pw + 160 and pbr[1] + pbr[3] > x - 160) then foot = math.min(foot, pbr[2] - 8); end
    local h = n * (ch + gap) - gap;
    local ytop = math.floor(HF * z0);
    -- above the zone only when pushed up (the drawer or the band open, the fan): never over the plate or the party
    local floor_top = stack_top + 56;
    if (rects.party) then floor_top = math.max(floor_top, rects.party[2] + rects.party[4] + 8); end
    if (F.plate_rect) then floor_top = math.max(floor_top, F.plate_rect[2] + F.plate_rect[4] + 8); end
    if (foot < zfoot - 0.5) then ytop = math.min(ytop, foot - h); end
    ytop = math.max(ytop, floor_top);
    if (F.pad_low_band) then ytop = math.max(ytop, F.pad_low_band); foot = math.max(foot, H - 2); end   -- (fix2, the phone gate) turned, the pad open: the low band only, down to the drawer's top
    -- a pinned page's chip in the same column (last frame's): the chips keep below it, or above it when it is low
    for _, r in ipairs(F.pin_rects or {}) do
        if (r[1] < x + pw and r[1] + r[3] > x and r[2] + r[4] > ytop and r[2] < foot) then
            if (r[2] + r[4] * 0.5 > (ytop + foot) * 0.5) then foot = math.min(foot, r[2] - 6); else ytop = math.max(ytop, r[2] + r[4] + 6); end
        end
    end
    local y = foot - h;
    if (y < ytop) then   -- (short room: fewer chips, the nearest kept)
        n = math.max(0, math.floor((foot - ytop + gap) / (ch + gap)));
        if (n == 0) then F.chip_capsule = nil; return; end
        -- (r17f targeting) the target's chip always among those kept: its capsule (and X) beside it
        for i = n + 1, #list do if (list[i].idx == ctx.tidx) then list[n], list[i] = list[i], list[n]; end end
        h = n * (ch + gap) - gap;
        y = foot - h;
    end
    local MORE_H, MORE_W = 28, 52;
    local more_room = true;
    if (total > n and y - MORE_H - gap * 0.5 - 4 < ytop and n <= 3) then more_room = false;   -- (three chips stay: no pill)
    elseif (total > n and y - MORE_H - gap * 0.5 - 4 < ytop and n > 1) then   -- (r17r3) room for the "+N" pill: one chip fewer
        n = n - 1;
        for i = n + 1, #list do if (list[i].idx == ctx.tidx) then list[n], list[i] = list[i], list[n]; end end
        h = n * (ch + gap) - gap; y = foot - h;
    end
    -- (r17r3) while a finger is on the column (and F.CHIP_HOLD after) it stays where it was pressed: the lift lands
    -- on the chip that was under the finger even if a monster came or went
    if ((K.now or os.clock()) < (F.chip_hold_until or 0) and F.chip_hold_y and F.chip_hold_n == n) then y = F.chip_hold_y; end
    F.chip_hold_y, F.chip_hold_n = y, n;
    F.chip_more = (total > n) and (total - n) or 0;
    x = keep_clear(x, y, pw, h);   -- (r17r1) clear of iOS's status items (F.keepout): in from the edge where they are
    rects.targets = { x, y, pw, h };
    F.chip_more_rect = nil;
    F.chip_more_noroom = not more_room;
    if (F.chip_more > 0 and more_room) then
        -- (r17r3) a small pill on the edge above the column (never beside a chip: the capsule and follow chips are there)
        local my = y - gap * 0.5 - MORE_H - 4;
        local mx = keep_clear(left and x or (x + pw - MORE_W), my, MORE_W, MORE_H);
        local zm = K.zone('##fu_f_chipmore', mx - 2, my - 2, MORE_W + 4, MORE_H + 4);
        hit(mx - 2, my - 2, MORE_W + 4, MORE_H + 4);
        local pm = K.hit(zm, 'press', mx - 2, my - 2, MORE_W + 4, MORE_H + 4);
        if (Tg) then Tg.glass(dl, mx, my, MORE_W, MORE_H, MORE_H * 0.5, nil, pm); else K.glass(dl, mx, my, MORE_W, MORE_H, MORE_H * 0.5, 'thin', 1); end
        K.text_c(dl, mx, K.vc(my, MORE_H, 12), MORE_W, 12, C.label, ('+%d'):format(F.chip_more), 'semibold');
        F.chip_more_rect = { mx - 2, my - 2, MORE_W + 4, MORE_H + 4 };
        if (K.hit(zm, 'tap', mx - 2, my - 2, MORE_W + 4, MORE_H + 4)) then
            F.chip_page = (F.chip_page or 0) + 1; F.chip_hold_until = 0; K.haptic('light');
            flog('targets: the next ' .. per .. ' (page ' .. (F.chip_page % pages + 1) .. ' of ' .. pages .. ')');
        end
    end
    -- (r17r3) the widest the island / a corner moves a chip's content in: the column's finger area that much wider
    -- (the column's finger area: the chips' width from the edge; where the island moves a chip's content in, that part
    -- is the capsule's beside it, never ours)
    local z = K.zone('##fu_f_targets', x, y - gap * 0.5, pw, h + gap);
    hit(x, y - gap * 0.5, pw, h + gap);
    if (z.active) then F.chip_hold_until = (K.now or os.clock()) + F.CHIP_HOLD; end   -- (r17r2) the order held
    F.chip_capsule = nil;
    local tk = (F.Theme and F.Theme.tok) or {};
    local r = ch * 0.5;
    for i = 1, n do
        local t = list[i];
        local cy = y + h - i * (ch + gap) + gap;
        local on = t.idx == ctx.tidx;
        local pressed = K.hit(z, 'press', x, cy - gap * 0.5, pw, ch + gap);
        -- (visuals) the pill runs past the screen's edge: flush. Turned, where the island or a corner is, the content
        -- moves in by its inset (the glass still reaches the edge), so the name never shrinks
        local x0c = x;
        local at_edge = left and (x0c <= 0.5) or (x0c + pw >= W - 0.5);   -- (r17r3: moved in for iOS's items: no inset on top)
        local ein = (F.inset and F.land and at_edge) and math.max(0, F.inset(cy, ch) - 10) or 0;
        local x = left and (x0c + ein) or (x0c - ein);
        local gx, gw = left and (x0c - r) or x, pw + r + ein;
        if (Tg) then Tg.glass(dl, gx, cy, gw, ch, r, nil, pressed); else K.glass(dl, gx, cy, gw, ch, r, pressed and 'ultrathin' or 'thin', 1); end
        if (pressed) then K.rect(dl, gx, cy, gw, ch, K.fade(C.tint, 0.22), r); end   -- (r17r2) which chip the finger is on
        -- (Onzozo: "there's no cursor to tell me if I'm targeting it") the target's chip: the selection fill and ring,
        -- a reticle round its claim dot
        -- (visuals, Onzozo 8 Dec: "is the circle supposed to represent something ... you already got a circle around which
        -- one I have selected. And I think the bar is supposed to mean aggro") every mark says what it is: the
        -- selection is the ring round the chip alone (no reticle, no dot); the bar is the HP gauge (its length the HP
        -- left) in WoW's colours for whose it is: red your party's fight, grey another's, yellow nobody's yet
        if (on) then
            K.rect(dl, gx, cy, gw, ch, tk.sel or K.fade(C.tint, 0.28), r);
            K.stroke(dl, gx, cy, gw, ch, tk.sel_ring or C.tint, r, tk.sel_ring_w or 2);
        end
        -- (r17r3, Onzozo: "less protruding out") a narrow chip, the same height: the name across its width (shrunk to 11 pt,
        -- then cut in the middle so a numbered or look-alike name keeps its end), under it the distance small and the HP
        -- gauge after it
        local pad, edge = 9, 8;
        local ncol = (t.claim == 'other') and C.label2 or C.label;
        local nm, ns = F.chip_name(t.name, pw - pad - edge);
        local l1 = cy + 4;
        if (left) then K.text_r(dl, x + pw - pad, l1, ns, ncol, nm, 'semibold'); else K.text(dl, x + pad, l1, ns, ncol, nm, 'semibold'); end
        local right = (t.tag and (t.tag .. '  ') or '') .. math.floor(t.dist + 0.5) .. "'";   -- (fixes 12-11b) look-alikes: A, B, C
        local ds = K.hud(9);
        local rw = K.tw(right, ds, 'semibold');
        local l2 = cy + ch - 14;
        local hpp = t.hpp or 0;
        local hcol = F.claim_col(t.claim);
        local bw = pw - pad - edge - rw - 5;
        if (left) then
            K.text_r(dl, x + pw - pad, l2 - (ds - 9) * 0.6, ds, t.tag and C.label or C.label2, right, 'semibold');
            K.bar(dl, x + edge, l2 + 4, bw, 3, hpp, hcol);
        else
            K.text(dl, x + pad, l2 - (ds - 9) * 0.6, ds, t.tag and C.label or C.label2, right, 'semibold');
            K.bar(dl, x + pad + rw + 5, l2 + 4, bw, 3, hpp, hcol);   -- (an HP gauge: a track, the fill by what is left)
        end
        -- (r17r3) the finger's row reaches the screen's edge even where the content moved in for the island or a corner
        F.chip_rects[#F.chip_rects + 1] = { x0c, cy, pw, ch, t.idx, t.name, on = on, content_w = pw, inset = ein, hit = { x0c, cy - gap * 0.5, pw, ch + gap } };
        if (K.hit(z, 'tap', x0c, cy - gap * 0.5, pw, ch + gap)) then
            F.pick_target(ctx, { idx = t.idx, kind = 'mob', claim = t.claim, name = t.name }, on);   -- (K4: the one rule)
        end
        -- (visuals) the actions only for a few seconds after the target is picked (tap its chip again: Attack), so they
        -- do not sit under the camera thumb all fight
        if (on and F.capsule_for ~= t.idx) then F.capsule_for, F.capsule_at = t.idx, K.now or os.clock(); end
        local fresh = F.capsule_at and ((K.now or os.clock()) - F.capsule_at) < ((Tg and Tg.CAPSULE_S) or 5) or K.still;
        if (on and fresh) then F.chip_capsule = { x = left and (x + pw + 6) or (x - 6), y = cy, h = ch, left = left }; end
    end
    if (F.chip_capsule) then F.draw_capsule(ctx, dl, F.chip_capsule, 'mob'); end
end

local function draw_targets(ctx, dl, top, many)
    -- (hotfix tgt, Onzozo: "i don't really love the nearby enemies list") the right edge's one owner (F.right_edge_owner):
    -- a game window's cluster or a prompt first; then only what is fighting you or your party (xi_ui_edge), and the
    -- next-target button
    local st = F.edge_frame and F.edge_frame(ctx) or nil;
    if (st) then
        F.chip_rects, F.chip_more_rect = {}, nil;
        if (st.owner ~= 'targets') then F.chip_capsule, F.next_btn, rects.targets = nil, nil, nil; return; end
        rects.targets = nil;
        if (F.drawer ~= nil and not F.pins.targets) then draw_targets_thumb(ctx, dl, st.fight);   -- (the target's chip among them, its capsule beside it)
        else
            local fight = {};   -- (under the party: the target is the plate's)
            for _, t in ipairs(st.fight) do if (t.idx ~= ctx.tidx) then fight[#fight + 1] = t; end end
            if (#fight > 0) then F.draw_fight_list(ctx, dl, top, fight); end
        end
        F.draw_next_target(ctx, dl, st);
        return;
    end
    local mobs = G.mobs(30);
    local ours = 0;
    for _, t in ipairs(mobs) do if (t.claim == 'party') then ours = ours + 1; end end
    local rest = {};
    -- (round 14) Onzozo ran up to a monster and nothing showed: the list was only for two or more of the party's own
    -- claims. In the drawer model the nearest monsters show as chips (up to 3, within 25 yalms, the target left out:
    -- its plate is at the top), any claim (a dot: red yours, purple another's, grey nobody's), a tap targets it
    local near = F.drawer ~= nil;
    for _, t in ipairs(mobs) do if (t.idx ~= ctx.tidx and (t.claim == 'party' or F.pins.targets or (near and t.dist <= 25 and t.claim ~= 'other'))) then rest[#rest + 1] = t; end end
    if (near) then for _, t in ipairs(mobs) do if (t.idx ~= ctx.tidx and t.claim == 'other' and t.dist <= 25) then rest[#rest + 1] = t; end end end   -- (another's claim last)
    mobs = rest;
    if (near and not F.pins.targets) then return draw_targets_thumb(ctx, dl, mobs); end
    if (not F.pins.targets and not near and (ours < 2 or #mobs == 0)) then return; end
    return F.draw_fight_list(ctx, dl, top, mobs);
end
-- the column under the party (no drawer, or pinned): three at most
function F.draw_fight_list(ctx, dl, top, mobs)
    if (#mobs == 0) then return; end
    local near = F.drawer ~= nil;
    local n = math.min(#mobs, 3);
    local pw = F.PARTY_W();
    local ch, gap = 28, 4;
    if (stack_foot and not F.pins.targets) then
        n = math.min(n, math.max(0, math.floor((stack_foot - top - 6 + gap) / (ch + gap))));
        if (n == 0) then return; end
    end
    local h = n * (ch + gap) - gap;
    local x, y = place('targets', W - M - pw, top + 6, pw, h);
    local z = K.zone('##fu_f_targets', x, y - 2, pw, h + 4);
    hit(x, y - 2, pw, h + 4);
    local busy = handle(z, 'targets', x, y, pw, h);
    for i = 1, n do
        local t = mobs[i];
        local cy = y + (i - 1) * (ch + gap);
        local pressed = (not busy) and K.hit(z, 'press', x, cy - gap * 0.5, pw, ch + gap);
        K.glass(dl, x, cy, pw, ch, ch * 0.5, pressed and 'ultrathin' or 'thin', 1);
        local dot = (t.claim == 'party') and C.red or (t.claim == 'other') and C.purple or C.gray;
        K.circle(dl, x + 12, cy + ch * 0.5, 3.5, dot);
        local right = math.floor(t.hpp * 100 + 0.5) .. '%';
        if (near and t.claim ~= 'party') then right = math.floor(t.dist + 0.5) .. "'"; end
        local rw = K.tw(right, 11, 'semibold');
        do local nm, ns = K.fit_shrink(t.name, 11, pw - 31 - rw - 4, 'semibold', 9.5); K.text(dl, x + 21, K.vc(cy, ch, ns), ns, C.label, nm, 'semibold'); end
        K.text_r(dl, x + pw - 10, K.vc(cy, ch, 11), 11, C.label2, right, 'semibold');
        K.bar(dl, x + 21, cy + ch - 5, pw - 31, 1.5, t.hpp, C.red);
        if (not busy and K.hit(z, 'tap', x, cy - gap * 0.5, pw, ch + gap)) then F.pick_target(ctx, { idx = t.idx, kind = 'mob', claim = t.claim, name = t.name }); end
    end
    pin_mark(dl, 'targets', x + pw - 6, y - 6);
end
-- (hotfix tgt) the next-target button: one 44 pt round glass button on the edge, above the column (or where the column
-- would be); a tap the next in the fighting-first order (xi_ui_edge's pool, G.set_target / the one pick rule), a long
-- press the previous. Only when there is something to go to.
function F.draw_next_target(ctx, dl, st)
    F.next_btn = nil;
    local E = F.Edge;
    if (E == nil or st == nil or st.owner ~= 'targets' or F.sit == 'compose') then return; end
    local pool = st.pool or {};
    if (#pool == 0 or (#pool == 1 and pool[1].idx == ctx.tidx)) then return; end
    local s = E.BTN;
    local left = F.cfg.left == true;
    local HF = F.H_full or H;
    local Tg = F.Targeting;
    local floor_top = stack_top + 56;
    if (rects.party) then floor_top = math.max(floor_top, rects.party[2] + rects.party[4] + 8); end
    if (F.plate_rect) then floor_top = math.max(floor_top, F.plate_rect[2] + F.plate_rect[4] + 8); end
    local y;
    local col = rects.targets;
    if (col) then
        y = ((F.chip_more_rect and F.chip_more_rect[2]) or col[2]) - 8 - s;
        if (y < floor_top) then y = col[2] + col[4] + 8; end   -- (no room above: under the column)
    else
        local _, z1 = 0.30, 0.52;
        if (Tg) then _, z1 = Tg.zone(F.land); end
        local zf = math.floor(HF * z1);
        y = F.thumb_foot(left and 0 or (W - s - 8), left and (s + 8) or W, zf, true) - s;
        y = math.max(y, floor_top);
    end
    local ein = (F.inset and F.land) and math.max(0, F.inset(y, s, left and 'left' or 'right', s * 0.5) - 10) or 0;   -- (hot-edges: this edge's own)
    local x = left and (6 + ein) or (W - s - 6 - ein);
    x = keep_clear(x, y, s, s);
    -- never on the fan, the drawer, the band or the home capsule: above them, else (no room) not at all
    local lim = F.thumb_foot(x - 4, x + s + 4, HF, true);
    if (y + s > lim) then y = lim - s; end
    local pr = F.PetBar and F.PetBar.rect or nil;
    if (pr and pr[3] and y + s > pr[2] - 4 and y < pr[2] + pr[4] and x + s > pr[1] and x < pr[1] + pr[3]) then y = pr[2] - 6 - s; end   -- (nor on the pet's bar: above it)
    if (col and y < col[2] + col[4] and y + s > col[2]) then y = col[2] - 8 - s; end   -- (pushed up onto the column: above it)
    -- (fix2, blips) no room this frame (the column moving as the fan shuts, a page opening): held where it was for the
    -- hold's frames; a game window over it or the pad's low band take it at once
    local hard = F.fan_open == true or (F.pad_low_band ~= nil and y < F.pad_low_band) or (F.gm_covers ~= nil and F.gm_covers(x, y, s, s));   -- (the fan open: its buttons are the replacement)
    if (hard) then F.hold('nexttgt', true, true); return; end
    if (y < floor_top) then
        local pb = F.next_last;
        if (pb and (pb[5] ~= W or pb[6] ~= H)) then pb = nil; end
        -- (the old spot taken this frame, by the fan, the cluster or anything drawn: gone at once, never on top of it)
        local taken = pb ~= nil and not F.room_at(pb[1], pb[2], s, s);
        if (pb == nil or F.hold('nexttgt', true, taken) or (F.gm_covers and F.gm_covers(pb[1], pb[2], s, s))) then return; end
        x, y = pb[1], pb[2];
    else F.hold('nexttgt', false); end
    local z = K.zone('##fu_f_nexttgt', x - 2, y - 2, s + 4, s + 4);
    hit(x - 2, y - 2, s + 4, s + 4);
    local pressed = K.hit(z, 'press', x - 2, y - 2, s + 4, s + 4);
    local r = s * 0.5;
    if (Tg) then Tg.glass(dl, x, y, s, s, r, nil, pressed); else K.glass(dl, x, y, s, s, r, pressed and 'ultrathin' or 'thin', 1); end
    K.glyph(dl, left and 'chevron_l' or 'chevron_r', x + r, y + r, 18, C.label, 2);
    local nf = #(st.fight or {});
    if (nf > 0) then   -- (a fight on; hud review: how many are fighting you, where a bare red dot was)
        local bx, by = x + (left and (s - 7) or 7), y + 7;
        K.circle(dl, bx, by, 8, C.red);
        K.text_c(dl, bx - 9, K.vc(by - 8, 16, 11), 18, 11, C.on_color, (nf > 9) and '9+' or tostring(nf), 'bold');
    end
    F.next_btn = { x, y, s, s };
    F.next_last = { x, y, s, s, W, H };   -- (fix2, blips: where it was, for the hold; on this screen only)
    rects.nexttgt = F.next_btn;
    local dir = nil;
    if (K.long(z, x - 2, y - 2, s + 4, s + 4)) then dir = -1;
    elseif (K.hit(z, 'tap', x - 2, y - 2, s + 4, s + 4)) then dir = 1; end
    if (dir) then
        local nx = E.cycle(pool, ctx.tidx or 0, dir);
        if (nx) then
            flog('edge: ' .. (dir > 0 and 'next' or 'previous') .. ' target ' .. tostring(nx.name));
            F.pick_target(ctx, { idx = nx.idx, kind = 'mob', claim = nx.claim, name = nx.name });
        end
    end
end

-- (round 9) every effect on you, as iOS's compact chips under the safe area's top-left: the game's icon and its
-- time, debuffs first with a red tint, two rows at most (then +N). A tap shows the effect's name for a moment;
-- the row's end chip folds it to one "N effects" chip and back. Long press: move / pin, as the others.
F.buffs_folded = F.buffs_folded or false;
local buff_tip = nil;   -- { name, till, x, y }
local buffs_top, buffs_maxw, buffs_x = nil, nil, nil;   -- (polish) buffs_x: turned, the buffs beside the vitals   -- (round 10) under the vitals / beside or under the target plate (F.draw)

-------------------------------------------------------------------------------- (round 10) the target plate, the vitals

-- the strip across the top the plate can use: from the left margin to the party column (or the right margin)
local function top_band(ctx)
    local e = F.inset(TOP, 50);   -- (polish: turned, the top band runs edge to edge above the island)
    local right = W - e;
    for _, k in ipairs(F.keepout or {}) do   -- (r17r1) iOS's status items at the top right: the band ends before them
        if (k[2] < TOP + 50 and k[1] > W * 0.5) then right = math.min(right, k[1] - 6); end
    end
    if ((ctx.party and #ctx.party >= 2) or F.pins.party) then right = right - (K.compact and 132 or 150) - 8; end
    return e, right;
end

-- (polish, Onzozo: "use the wide real estate") turned: the buffs on the vitals' row, to their right, while 200 pt or more is
-- free there (up to the plate beside it, else the party's column); upright: under the vitals as before
function F.buffs_beside(ctx, plate, covered)
    buffs_x = nil;
    local vr = rects.vitals;
    if (not (F.land and vr and not covered and not (F.pins.buffs and F.pins.buffs.x))) then return; end
    local _, rb = top_band(ctx);
    if (plate and plate.beside and plate[2] < vr[2] + vr[4] and plate[2] + plate[4] > vr[2]) then rb = plate[1] - 8; end
    local bx = vr[1] + vr[3] + 8;
    if (rb - bx >= 200) then buffs_x, buffs_top, buffs_maxw = bx, vr[2] + 7, math.min(520, rb - bx); end
end
-- The target plate: what you have targeted, top centre (iOS's Live Activity look): a claim dot, the name, its HP
-- as a bar and a %, the distance. It springs down when the target changes. A tap: the fight menu (Actions).
-- Where the top is too narrow for chips beside it (the cover), it spans the left of the top and the chips go under.
local plate_idx = 0;
-- (round 11) the next / previous monster near (a swipe across the plate; the d-pad still does it too)
local function cycle_target(ctx, dir)
    local st = F.edge_frame and F.edge_frame(ctx) or nil;
    if (st) then   -- (hotfix tgt) the same fighting-first order as the edge's button
        local nx = F.Edge.cycle(st.pool, ctx.tidx or 0, dir);
        if (nx) then flog('plate: swipe to ' .. tostring(nx.name)); F.pick_target(ctx, { idx = nx.idx, kind = 'mob', claim = nx.claim, name = nx.name }); end
        return;
    end
    local mobs = G.mobs(30);
    if (#mobs == 0) then return; end
    local cur = 0;
    for i, m in ipairs(mobs) do if (m.idx == ctx.tidx) then cur = i; end end
    local nx = mobs[((cur - 1 + dir) % #mobs) + 1];
    if (nx and nx.idx ~= ctx.tidx) then flog('plate: swipe to ' .. tostring(nx.name)); F.pick_target(ctx, { idx = nx.idx, kind = 'mob', claim = nx.claim, name = nx.name }); end
end
F.cycle_target = cycle_target;
function F.target_gone(e)
    if (e == nil) then return true; end
    if (e.kind ~= 'mob') then return false; end
    return (e.hpp ~= nil and e.hpp <= 0) or e.status == 2 or e.status == 3;
end
local function draw_plate(ctx, dl)
    local idx = ctx.tidx or 0;
    if (idx == 0) then plate_idx = 0; F.plate_rect = nil; return nil; end
    local e = ctx.target_ent or G.entity(idx);
    if (e == nil or e.kind == 'self') then F.plate_rect = nil; return nil; end
    -- (hot-stacks E, Onzozo: "Apollyon Spider ... 0%" and an empty bar after it died) a monster at 0 HP, dead (status 2 / 3)
    -- or gone: no plate, though the game keeps it as the target a moment longer
    if (F.target_gone(e)) then F.plate_rect = nil; return nil; end
    local dir = 0;
    if (idx ~= plate_idx) then
        dir = (F.plate_dir or 0); F.plate_dir = 0;
        plate_idx = idx; K.spring_set('fu_plate', 0); K.spring_set('fu_plate_hp', e.hpp or 0); F.plate_hpp = nil; K.spring_set('fu_plate_flash', 0);
        if (dir ~= 0) then K.spring_set('fu_plate_x', dir * 40); end
    end
    local a = K.appear('fu_plate', true);
    local sx = K.spring('fu_plate_x', 0, 0.3, 0.86);
    local L0, R0 = top_band(ctx);
    local pw = math.floor(math.max(180, math.min(320, W * 0.36)));
    local x = math.floor((W - pw) * 0.5);
    local beside = (x - 8 - L0 >= 150) and (x + pw + 8 <= R0);
    if (not beside) then x, pw = L0, math.max(150, math.min(pw + 80, R0 - L0)); end
    local mob = e.kind == 'mob';
    local engaged = mob and (ctx.status == 1);
    local ph = mob and 48 or 36;
    -- (group pack) the debuffs the party put on it, with the time left (xi_ui_group's timers): a row inside the plate
    local tl = nil;
    if (mob and F.Grp and F.Fr) then local okt, l = pcall(F.Grp.timers, e.sid); if (okt and type(l) == 'table' and #l > 0) then tl = l; ph = ph + 22; end end
    local y = stack_top + math.floor((1 - a) * -14);
    if (F.gm_covers(x, y, pw, ph)) then F.plate_rect = nil; return nil; end   -- (fixes 12-11b) never over a game window
    local z = K.zone('##fu_f_plate', x, y, pw, ph);
    hit(x, y, pw, ph);
    -- the plate follows a finger across (a little), then springs back as the next target comes in
    local drag = (z.active and z.moved and z.axis == 'x') and math.max(-36, math.min(36, (z.tx or 0) * 0.35)) or 0;
    local px = x + sx + drag;
    -- (r17r1, Onzozo: "The disengagement should be the x button next to attack") no Disengage of its own at its end: one
    -- place for it, the X beside Attack; the whole plate opens the fight menu
    local ew = 0;
    local pressed = K.hit(z, 'press', x, y, pw - ew, ph);
    K.glass(dl, px, y, pw, ph, math.min(18, ph * 0.5), pressed and 'regular' or 'thin', 2);
    if (pressed) then K.rect(dl, px, y, pw - ew, ph, K.alpha(C.press_hi, 14), math.min(18, ph * 0.5)); end
    -- (visuals, Onzozo: "is the circle supposed to represent something?") no claim dot on the plate; whose it is shows
    -- in its name's colour only when someone else has it (dimmed), as on the chips
    local right = mob and (math.floor(e.hpp * 100 + 0.5) .. '%') or ((e.kind == 'npc') and 'NPC' or (e.kind == 'party') and 'Party' or 'Player');
    local dist = (e.dist and e.dist > 0) and (('%.1f'):format(e.dist) .. "'") or nil;
    local rw = K.tw(right, 15, 'semibold');
    local dw = dist and (K.tw(dist, 12) + 8) or 0;
    local inner = pw - ew;
    local ty = mob and (y + 8) or K.vc(y, ph, 15);
    do   -- (jobicons lane) a long name shrinks (to 12 pt) before it is cut, its baseline kept with the HP's; (visuals) no
        -- claim dot: another's claim dims the name
        local tg = mob and G.tag_of and G.tag_of(e.idx or idx) or nil;   -- (fixes 12-11b) a look-alike's letter
        local nm, ns = K.fit_shrink((e.name or '?') .. (tg and (' ' .. tg) or ''), 15, inner - 16 - 14 - rw - dw - 6, 'semibold', 12);
        K.text(dl, px + 16, ty + (15 - ns) * 0.75, ns, (e.claim == 'other') and C.label2 or C.label, nm, 'semibold');
    end
    K.text_r(dl, px + inner - 14, ty, 15, (mob and e.hpp < 0.25) and C.red or C.label, right, 'semibold');
    if (dist) then K.text_r(dl, px + inner - 14 - rw - 8, ty + 2, 12, (e.dist > 21) and C.red or C.label2, dist); end
    if (mob) then
        local frac = K.spring('fu_plate_hp', e.hpp, 0.5, 1);   -- (the bar eases down as it is hit: the damage shows as a light trail)
        -- (round 11) a hit: the lost stretch flashes white, the plate's rim warms, then both fade (0.35 s)
        if (F.plate_hpp and e.hpp < F.plate_hpp - 0.004) then K.spring_set('fu_plate_flash', 1); end
        F.plate_hpp = e.hpp;
        local fl = K.spring('fu_plate_flash', 0, 0.35, 1);
        local bx, bw = px + 14, inner - 28;
        K.bar(dl, bx, y + 34, bw, 5, math.max(frac, e.hpp), K.alpha(C.trail, math.floor(150 + 105 * fl)));
        K.bar(dl, bx, y + 34, bw, 5, e.hpp, F.claim_col(e.claim), false);
        if (tl) then F.Fr.timer_chips(dl, tl, bx, y + 46, bw); end
        if (fl > 0.02) then K.stroke(dl, px, y, pw, ph, K.alpha(C.flash, math.floor(180 * fl)), math.min(18, ph * 0.5), 1.5); end
    end
    if (z.swipe == 'left' or z.swipe == 'right') then
        local d = (z.swipe == 'left') and 1 or -1;
        F.plate_dir = d;
        cycle_target(ctx, d);
    elseif (K.hit(z, 'tap', x, y, pw - ew, ph)) then F.open('Actions', ctx); end
    F.plate_rect = { x, y, pw, ph };
    return { x, y, pw, ph, beside = beside };
end

-- The vitals capsule (turned only: the pad's readout is not on screen then): HP, MP, TP of your own, each a
-- caption, its number and a bar, in one capsule at the top left
local function draw_vitals(ctx, dl, maxw)
    local me = ctx.party and ctx.party[1];
    if (me == nil) then return nil; end
    local vw = math.floor(math.min(maxw, K.compact and 210 or 250));
    if (vw < 150) then return nil; end
    local vh = 40;
    local x, y = place('vitals', M, stack_top, vw, vh);
    local z = K.zone('##fu_f_vitals', x, y, vw, vh);
    hit(x, y, vw, vh);
    local vbusy = handle(z, 'vitals', x, y, vw, vh);
    if (not vbusy and K.hit(z, 'tap', x, y, vw, vh)) then F.exp_pop_until = G.now() + 4; flog('vitals: the EXP numbers'); end   -- (hot-chat2) the EXP bar's hold, by a tap
    material(dl, x, y, vw, vh, vh * 0.5, 228);
    local cols = { { 'HP', me.hp, me.hpp, K.hp_col(me.hpp) }, { 'MP', me.mp, me.mpp, C.tint }, { 'TP', me.tp, math.min(1, (me.tp or 0) / 3000), K.tp_col(me.tp) } };
    local pad = 16;   -- (hot-edges: the HP caption clear of the pill's round end)
    local cw = (vw - 2 * pad - 2 * 8) / 3;
    for i, c in ipairs(cols) do
        local cx = x + pad + (i - 1) * (cw + 8);
        local cs, vs = K.hud(10), K.compact and 13 or K.hud(13);
        local vt = tostring(c[2] or 0);
        while (vs > 11 and K.tw(c[1], cs, 'semibold') + K.tw(vt, vs, 'semibold') + 3 > cw) do if (cs > 10) then cs = cs - 1; else vs = vs - 1; end end   -- (never one over the other)
        K.text(dl, cx, y + 6 - (cs - 10) * 0.5, cs, C.label2, c[1], 'semibold');
        K.text_r(dl, cx + cw, y + 5 - (vs - 13) * 0.5, vs, C.label, vt, 'semibold');
        K.bar(dl, cx, y + 25, cw, 4, c[3] or 0, c[4]);
    end
    pin_mark(dl, 'vitals', x + vw - 6, y - 6);
    return y + vh;
end
-- (r17j, Onzozo: cancel a buff "without accidentally doing it ... a double tap or a hold") a double tap on a buff chip (two
-- taps on the same effect within 0.45 s) asks "Cancel <name>?" (iOS's alert: Keep / Cancel it; without it, a third tap
-- within 3 s names and sends it); one packet 0x0F1 (xi_ui_buffcancel). A hold stays the group's move / pin menu.
do
    local okbc, BC = pcall(require, 'xi_ui_buffcancel');
    F.BC = (okbc and type(BC) == 'table') and BC or nil;
end
function F.buff_double(ctx, b, now)
    F.buff_tip_x = nil;
    if (not F.BC) then return false; end
    local a = F.bc_armed;
    if (a and a.id == b.id and a.confirm and now <= a.till) then   -- the fallback's confirming tap
        F.bc_armed = nil;
        local okc, why = F.BC.cancel(b);
        flog(('buff cancel: %s %s'):format(b.name or b.id, okc and 'sent (0x0F1)' or ('refused: ' .. tostring(why))));
        F.buff_tip_x = { name = okc and ('Cancelling ' .. (b.name or 'the effect')) or tostring(why), till = now + 2.5, x = M, y = TOP + 40 };
        return true;
    end
    local last = F.bc_last;
    F.bc_last = { id = b.id, t = now };
    if (not (last and last.id == b.id and now - last.t <= 0.45)) then return false; end
    F.bc_last = nil;
    local okc, why = F.BC.can(b);
    if (not okc) then F.buff_tip_x = { name = tostring(why), till = now + 2.5, x = M, y = TOP + 40 }; flog('buff cancel: ' .. tostring(b.name) .. ' not offered: ' .. tostring(why)); return true; end
    local name = b.name or 'this effect';   -- (1211d polish) never "Status N"
    local bb = { id = b.id, name = b.name, debuff = b.debuff };
    if (F.nat('alerts')) then
        Nat.alert('buffcancel_' .. b.id, 'alert', 'Cancel ' .. name .. '?', nil, { { 'Keep', 'cancel' }, { 'Cancel it', 'destructive' } },
            function (i)
                if (i ~= 2) then flog('buff cancel: ' .. name .. ' kept'); return; end
                local ok2, why2 = F.BC.cancel(bb);
                flog(('buff cancel: %s %s'):format(name, ok2 and 'sent (0x0F1)' or ('refused: ' .. tostring(why2))));
            end);
    else
        F.bc_armed = { id = b.id, confirm = true, till = now + 3 };
        F.buff_tip_x = { name = 'Tap ' .. name .. ' again to cancel it', till = now + 3, x = M, y = TOP + 40 };
    end
    return true;
end
local function draw_buffs(ctx, dl)
    local all = ctx.my_buffs or G.my_buffs();
    local now = G.now();
    if (F.BC) then local msg = F.BC.tick(now, all); if (msg) then flog('buff cancel: ' .. msg); buff_tip = { name = msg, till = now + 2.5, x = buffs_x or M, y = (buffs_top or stack_top) + 30 }; end end
    -- (hot-stacks F, Onzozo: the "<" chip alone under the HP capsule in town) nothing to collapse: no fold chip (pinned too)
    if (#all == 0) then return; end
    local maxw = buffs_maxw or math.floor(F.land and math.min(W * 0.5, 520) or math.min(W * 0.45, 340));   -- (polish: turned, the wide screen: one long row, not the upright two)
    local chh, gap, isz = 26, 4, 20;
    local lay, cx, rows, more = {}, 0, 1, 0;
    local fold_w = 26;
    -- (r17f) turned, unpinned: as many rows as fit above a stick's disc under the column (a timer's width change
    -- wrapping to a 2nd row once put the chips on the left disc); the rest go in the "+N" chip
    local max_rows = 2;
    if (F.land and not (F.pins.buffs and F.pins.buffs.x)) then
        local y0 = buffs_top or stack_top;
        for _, a in ipairs(F.av or {}) do
            if (a[4] < H - 1 and a[3] < W * 0.5 and a[2] > y0 and a[1] < M + maxw and a[1] + a[3] > M) then
                max_rows = math.max(1, math.min(max_rows, math.floor((a[2] - 6 - y0 + gap) / (chh + gap))));
            end
        end
    end
    if (F.buffs_typing) then   -- (round 17b) typing on the cover upright: one "+N" chip, the room is the chat's
        local label = '+' .. #all;
        lay[1] = { label = label, x = 0, row = 1, w = K.tw(label, 11, 'semibold') + 14, typing = true };
    elseif (F.buffs_folded) then
        local label = (#all == 1) and '1 effect' or (#all .. ' effects');
        lay[1] = { label = label, x = 0, row = 1, w = K.tw(label, 11, 'semibold') + 30, fold = true };
    else
        for i, b in ipairs(all) do
            local icon = G.status_icon(b.id);
            local time = (b.secs ~= nil) and G.fmt_secs(b.secs) or nil;
            -- (round 11) an effect with no picture: the generic status glyph (Art.status), never a blank or a raw name
            local cw = 6 + isz + (time and (4 + K.tw(time, K.hud(10), 'semibold')) or 0) + 6;
            local room = maxw - fold_w - gap - ((rows == max_rows) and (K.tw('+99', 11, 'semibold') + 14 + gap) or 0);
            if (cx > 0 and cx + cw > room) then
                if (rows == max_rows) then more = #all - i + 1; break; end
                cx = 0; rows = rows + 1;
            end
            lay[#lay + 1] = { b = b, icon = icon, time = time, x = cx, row = rows, w = cw };
            cx = cx + cw + gap;
        end
        if (more > 0) then
            local label = '+' .. more;
            lay[#lay + 1] = { label = label, x = cx, row = rows, w = K.tw(label, 11, 'semibold') + 14, more = true };
            cx = cx + lay[#lay].w + gap;
        end
        lay[#lay + 1] = { x = cx, row = rows, w = fold_w, fold = true };   -- the fold chip at the row's end
    end
    local bw = 0;
    for _, l in ipairs(lay) do bw = math.max(bw, l.x + l.w); end
    local bh = rows * (chh + gap) - gap;
    local x, y = place('buffs', buffs_x or M, buffs_top or stack_top, bw, bh);
    local z = K.zone('##fu_f_buffs', x, y, bw, bh);
    hit(x, y, bw, bh);
    local busy = handle(z, 'buffs', x, y, bw, bh);
    for _, l in ipairs(lay) do
        local cx2, cy2 = x + l.x, y + (l.row - 1) * (chh + gap);
        local deb = l.b and l.b.debuff;
        material(dl, cx2, cy2, l.w, chh, chh * 0.5, 236);   -- (round 10: one solid dark capsule each: the sky never washes a timer out)
        if (deb) then K.rect(dl, cx2, cy2, l.w, chh, K.fade(C.red, 0.16), chh * 0.5); K.stroke(dl, cx2, cy2, l.w, chh, K.fade(C.red, 0.8), chh * 0.5, 1.5); end
        if (l.b ~= nil) then
            local tx = cx2 + 6;
            if (Art) then Art.status(dl, l.icon, tx, cy2 + (chh - isz) * 0.5, isz, deb, l.b.name);
            elseif (l.icon ~= nil) then K.image(dl, l.icon, tx, cy2 + (chh - isz) * 0.5, isz, isz); end
            tx = tx + isz + 4;
            if (l.time) then
                local low = l.b.secs ~= nil and l.b.secs < 30;
                K.text(dl, tx, K.vc(cy2, chh, K.hud(10)), K.hud(10), deb and C.red_soft or (low and C.orange or C.label2), l.time, 'semibold');
            end
        elseif (l.label ~= nil) then
            K.text(dl, cx2 + (l.fold and 10 or 7), K.vc(cy2, chh, 11), 11, C.label2, l.label, 'semibold');
            if (l.fold) then K.glyph(dl, 'chevron_r', cx2 + l.w - 12, cy2 + chh * 0.5, 18, C.label2, 1.6); end
        else
            K.glyph(dl, 'chevron_l', cx2 + l.w * 0.5, cy2 + chh * 0.5, 22, C.label2, 1.8);   -- (round 10: a chevron, not a bare '<')
        end
        if (not busy and K.hit(z, 'tap', cx2, cy2 - gap * 0.5, l.w, chh + gap)) then
            if (l.typing) then buff_tip = { name = (#all == 1) and '1 effect' or (#all .. ' effects'), till = now + 2.5, x = cx2, y = cy2 + chh + 4 };
            elseif (l.fold) then F.buffs_folded = not F.buffs_folded; buff_tip = nil;
            elseif (l.more) then F.buffs_folded = false;
            elseif (l.b and F.buff_double(ctx, l.b, now)) then buff_tip = F.buff_tip_x or buff_tip;
            elseif (l.b and (l.b.name or l.b.secs)) then buff_tip = { name = (l.b.name or '') .. ((l.b.name and l.b.secs) and '  ' or '') .. (l.b.secs and G.fmt_secs(l.b.secs) or ''), till = now + 2.5, x = cx2, y = cy2 + chh + 4, deb = deb }; end
        end
    end
    if (buff_tip and now < buff_tip.till) then
        local tw = K.tw(buff_tip.name, 13, 'semibold') + 20;
        local tx = math.max(M, math.min(W - M - tw, buff_tip.x));
        material(dl, tx, buff_tip.y, tw, 28, 14, 235);
        K.text(dl, tx + 10, K.vc(buff_tip.y, 28, 13), 13, buff_tip.deb and C.red or C.label, buff_tip.name, 'semibold');
    elseif (buff_tip) then buff_tip = nil; end
    pin_mark(dl, 'buffs', x + bw + 4, y + 2);
end

-------------------------------------------------------------------------------- the context

-- what the moment is, from what is read already (no packets)
function F.situation(ctx)
    local kind = 0;
    if (xi and xi.ui and xi.ui.lifted) then
        local ok, k, _, shown, px, py, front, page = pcall(xi.ui.lifted);
        if (ok) then kind = tonumber(k) or 0; end
        -- (round 9) the window in front by name; a game window our own page replaced (the host closed it): that page
        F.front = ok and type(front) == 'string' and front or '';
        F.own_note(ok and page or nil);   -- (hotfix fix2) one owner per window: a window our page / fan replaced is never the cluster's
        if (ok and page == 'Actions' and F.attack_at and G.now() - F.attack_at < 3) then
            if (F.flog) then F.flog('the action menu opened after our /attack: closed, not ours either'); end
            page = nil;
        end
        if (ok and page == 'Actions' and F.drawer and F.cfg.fan ~= false) then
            -- (r17f, Onzozo: "the game menu ... make them fanned out bigger circle buttons") the drawer model's
            -- answer to the game's action menu (a tap on the picture, Confirm): the fan at the thumb, not a sheet
            if (F.flog) then F.flog('the game opened ' .. F.front .. ': our fan instead'); end
            F.fan_open = true;
            page = nil;
        end
        if (ok and page == 'Menu' and F.cfg and F.cfg.menu_curated == true) then
            -- (hot-range) Curated: the game's main menu stays the game's (the cluster beside it), never our Menu page
            if (F.flog) then F.flog('the game opened menuwind: Curated keeps the game\'s own (opened again as its own)'); end
            local okM, Mn = pcall(require, 'xi_ui_menu');
            if (okM and type(Mn) == 'table' and Mn.open_game_menu) then Mn.open_game_menu(ctx, 'the pad\'s Menu'); end
            page = nil;
        end
        if (ok and type(page) == 'string' and page ~= '') then
            if (F.flog) then F.flog('the game opened ' .. F.front .. ': our ' .. page .. ' page instead'); end   -- (flog: below)
            if (F.Router and F.Router.note) then F.Router.note(F.flog, F.front, page); end   -- (router) the host's own replace list, counted with the rest
            F.open(page, ctx);
        end
        F.lifted_shown = ok and tonumber(shown) or nil;
        F.pop_xy = (ok and tonumber(py) and py > 0) and { px, py } or nil;
        -- (round 8) lifted only while the host shows the window: one it asked room for but has not drawn (yet,
        -- or never - a window it does not lift) keeps the floating elements up (Onzozo: sit=lifted, drawn=0)
        if (ok and shown ~= nil and (tonumber(shown) or 0) == 0) then kind = 0; end
    end
    if (F.warp_holding()) then return 'idle'; end   -- (r17n) our Travel page stands in for the warp NPC's menu
    if (F.front == 'inline') then return 'compose'; end   -- (round 9) the chat line: our compose bar, never lifted
    if (F.Find and F.Find.open) then return 'compose'; end   -- (fullui-tray) the search types in iOS's bar: the HUD stays above it
    if (kind == 2) then return 'talk'; end
    if (kind == 1 or kind == 3) then return 'lifted'; end
    local st = ctx.status or G.my_status();
    -- (r17f) a cutscene (the player's status 4, the event): only the talk / choice cards; the HUD waits (its pill
    -- "Controls" brings it back for the rest of the scene, never stuck)
    if (st == 4 and not F.event_show) then return 'event'; end
    if (st ~= 4) then F.event_show = nil; end
    if (st == 2 or st == 3) then return 'ko'; end
    if (st == 1) then return 'engaged'; end
    local t = ctx.tidx ~= 0 and G.entity(ctx.tidx) or nil;
    ctx.target = t;
    if (t == nil) then return 'idle'; end
    if (t.kind == 'mob') then return 'mob'; end
    if (t.kind == 'npc') then return (t.dist <= 6) and 'npc' or 'npc_far'; end
    if (t.kind == 'party') then return 'member'; end
    if (t.kind == 'pc') then return 'player'; end
    return 'idle';
end

-- (r17f2) a page of ours that knows the window's content from elsewhere (the shop's and the auction's packets, the job
-- change grid, a window the Layout keeps classic): its sheet, whatever the rows' captions
function F.page_owns(name)
    if (F.Jobs and F.Jobs.claims and F.Jobs.claims(name)) then return true; end
    if (F.Market and F.market_sheet) then return true; end
    if (F.cfg and F.cfg.classic_always and F.cfg.classic_always[name]) then return true; end
    return false;
end
local press_raw;
-- (r17f2, Onzozo stuck in "Map / Choice 1..11") Back / Close / a swipe down on a sheet over a game window: the game's cancel,
-- and that window watched - while it stays in front, the cancel again every 0.4 s (4 at most); still there after that, our
-- sheet is dropped anyway and the window left to the game (F.game_window), logged. Never our sheet up with a dead Back.
F.release = nil;   -- { name, tries, t }
local function press_key(k)
    press_raw(k);
    if (k == 'escape' and F.classic_now and F.front and F.front ~= '' and F.front ~= 'inline') then
        F.release = { name = F.front, tries = 1, t = G.now() };
    end
end
press_raw = function (k) if (xi and xi.ui and xi.ui.press) then pcall(xi.ui.press, k); end end
function F.release_step()
    local r = F.release;
    if (r == nil) then return; end
    if (F.front ~= r.name) then flog(('release: %s closed after %d cancel(s)'):format(r.name, r.tries)); F.release = nil; return; end
    if (G.now() - r.t < 0.4) then return; end
    if (r.tries < 4) then r.tries = r.tries + 1; r.t = G.now(); press_raw('escape'); return; end
    flog(('release: %s still open after 4 cancels: our sheet dropped, the window left to the game'):format(r.name));
    F.release_failed = r.name;
    F.release = nil;
end
-- (round 8) a line in the log (fullui's lines, host64.log): never the chat's
-- (round 12) one surface's failure: the log once (its first message, then a count every 100), off for the session
-- after 3 (never a red line on the screen); F.on_error (the previews) hears every one
function F.fail(name, err)
    local n = (F.errs[name] or 0) + 1;
    F.errs[name] = n;
    if (n == 1 or n % 100 == 0) then flog(('error in %s (%d): %s'):format(name, n, tostring(err):sub(1, 240))); end
    if (n >= 3 and not F.broken[name]) then F.broken[name] = true; flog(name .. ': off for this session after 3 errors'); end
    if (F.on_error) then pcall(F.on_error, name, err); end
end
local function guard(name, fn, ...)
    if (F.broken[name]) then return nil; end
    local ok, a, b;
    if (F.traceback) then ok, a, b = xpcall(fn, debug.traceback, ...); else ok, a, b = pcall(fn, ...); end   -- (the previews' FU_TRACEBACK)
    if (ok) then return a, b; end
    F.fail(name, a);
    return nil;
end
F.guard = guard;
F.flog = flog;
-- a context button's command: sent as typed, one tap, and logged
-- (r17q) Disengage: the game's own /attack off through the chat manager's queue, one per tap (a second within 1 s is
-- not sent); from the Rest pill's slot, the chip's buttons, the fan, the plate and Menu > Actions
function F.disengage(from)
    local now = G.now();
    if (F.dis_sent and now - F.dis_sent < 1) then return false; end
    F.dis_sent = now;
    flog('disengage (' .. tostring(from) .. '): /attack off');
    K.haptic('medium');
    G.cmd('/attack off');
    return true;
end
-- (r17q) whether the selected target is the monster you fight
function F.fighting_target(ctx)
    local ti = ctx and ctx.tidx or 0;
    if (ti == 0 or G.my_status() ~= 1) then return false; end
    local ok, bt = pcall(G.battle_target);
    return ok and bt ~= 0 and bt == ti;
end
local function cmd(s) return function () flog('sends ' .. s); G.cmd(s); if (s == '/attack <t>') then F.attack_at = G.now(); F.attack_esc = false; end end; end

-- (round 9) the pad's Confirm on a mob you are not fighting: /attack <t> (the host keeps the press from the game,
-- so its action menu never opens); and the action menu the game opens by itself just after our /attack (Onzozo: "the
-- full menu appeared when I went for attack"): closed once (Escape), within 3 s of it
-- (round 10) Confirm while fighting (a target up): our action menu (the Actions page), never the game's
local function confirm_and_attack(ctx, sit)
    local fighting = sit == 'engaged' and (ctx.tidx or 0) ~= 0 and F.pop == nil;
    local armed = (F.cfg.confirm ~= 'menu') and (sit == 'mob' or fighting);
    if (xi and xi.ui and xi.ui.confirm_attack) then
        local ok, hit_ = pcall(xi.ui.confirm_attack, armed);
        if (ok and hit_) then
            if (sit == 'engaged') then flog('Confirm while fighting: our action menu'); F.open('Actions', ctx);
            else flog('Confirm on ' .. tostring(ctx.target and ctx.target.name) .. ': /attack'); cmd('/attack <t>')(); end
        end
    end
    -- (the action menu the game opens by itself just after our /attack: the host closes it as it does every one
    -- it replaces; our Actions page not opened for it: F.situation)
end

-- (round 9) the compose bar: the game's chat line is open (by any route): never its picture, but iOS's bar under
-- the safe area - the channel chip (Say, Party, LS1, LS2, Tell, Shout, Yell: the line's prefix; a tap lists them),
-- the line's text in a rounded field, Send (Enter) and Cancel (Escape: the game's line closes too). The keyboard
-- is asked for once as the line opens; the keys type into the game's own line, as ever.
local CHANNELS = { { 'Say', '/s ' }, { 'Party', '/p ' }, { 'LS1', '/l ' }, { 'LS2', '/l2 ' }, { 'Tell', '/t ' }, { 'Shout', '/sh ' }, { 'Yell', '/yell ' } };
local PREFIX = { ['/s'] = 'Say', ['/say'] = 'Say', ['/p'] = 'Party', ['/party'] = 'Party', ['/l'] = 'LS1', ['/linkshell'] = 'LS1',
    ['/l2'] = 'LS2', ['/linkshell2'] = 'LS2', ['/t'] = 'Tell', ['/tell'] = 'Tell', ['/sh'] = 'Shout', ['/shout'] = 'Shout', ['/yell'] = 'Yell' };
local compose = { open = false, list = false };
local function chat_line()
    if (not (xi and xi.chat and xi.chat.input)) then return '', false; end
    local ok, txt, open = pcall(xi.chat.input);
    if (not ok) then return '', false; end
    return require('xi_text').game(tostring(txt or '')), open == true;   -- (r17m) the game's line, Shift-JIS, as UTF-8
end
function F.channel_of(txt)
    local w, rest = txt:match('^(/%S+)%s?(.*)$');
    local ch = w and PREFIX[w:lower()] or nil;
    if (ch == nil) then return 'Say', txt, nil; end
    if (ch == 'Tell') then
        local who, body = rest:match('^(%S+)%s?(.*)$');
        return 'Tell', body or '', who;
    end
    return ch, rest, nil;
end
-- the bar's place: x, y, w (44 tall) and the top of the channels' row when it is open above it
function F.compose_box()
    local y = H - 44 - 8;
    -- (round 11) turned with the pad's discs up (no keyboard yet, or a hardware one): between the discs, above the
    -- Type / Utility strip, never over a stick or a pill
    if (F.land and F.pad_top < H and F.gap and F.gap[2] - F.gap[1] > 200) then
        local x0, x1 = F.gap[1] + 8, F.gap[2] - 8;
        y = (F.strip_top or H) - 8 - 44;
        return x0, y, x1 - x0, compose.list and (y - 44) or y;
    end
    return M, y, W - 2 * M, compose.list and (y - 44) or y;
end
-- (round 17) iOS's own compose bar (host ios_compose.m: a real text field riding the system keyboard) while it is up:
-- ours draws nothing and takes no finger; its box stays reserved so the stacks sit above the native bar
function F.native_compose()
    if (not (xi and xi.ui and xi.ui.native_compose)) then return false; end
    local ok, on = pcall(xi.ui.native_compose, F.cfg.native_keyboard ~= false);
    return ok and on == true;
end
-- (r17f integrator) a typing route for sheets (xi_ui_world's search name / comment / level fields): F.text_entry(item,
-- { label, placeholder, window }) picks the window's own text field (xi.ui.pick(item)); the game opens its input line
-- (front 'inline', the 'compose' situation) and the compose bar - iOS's own over the keyboard, else the drawn one -
-- types into it with the label in the chip's place and no chat channel; Send is the game's Enter, which gives the text
-- to the window's own input handler; Cancel its Escape. F.entry is cleared when the line closes, or after 4 s if the
-- game never opens it. Contract: docs/fullui-conventions.md "Typing into a game window".
F.entry = nil;
function F.text_entry(item, opts)
    opts = opts or {};
    F.entry = { item = item, label = opts.label or 'Text', placeholder = opts.placeholder or 'Type, then Send', window = opts.window or F.front, at = G.now() };
    flog(('text entry: %s item %s (%s)'):format(tostring(F.entry.window), tostring(item), F.entry.label));
    if (item and xi and xi.ui and xi.ui.pick) then pcall(xi.ui.pick, item); end
    -- (r17g) the bar opens for this field: its Send never goes to the command queue (xi_ui_compose 'entry')
    local okc, Compose = pcall(require, 'xi_ui_compose');
    if (okc and Compose and xi and xi.ui) then Compose.open_entry(xi.ui, F.entry, G.now()); end
    return true;
end
local function draw_compose(ctx, dl)
    if (F.native_compose()) then
        compose.open, compose.list = true, false;
        local x, y, w = F.compose_box();
        F.compose_rect = { x, y, w, 44 };
        return;
    end
    local txt = chat_line();
    if (not compose.open) then
        compose.open, compose.list = true, false;
        if (xi and xi.ui and xi.ui.keyboard) then pcall(xi.ui.keyboard); end
        flog('the chat line opened: the compose bar');
    end
    local ch, body, who = F.channel_of(txt);
    if (F.entry) then ch, body, who = F.entry.label, txt or '', nil; end   -- (r17f: a window's field, no chat channel)
    local bh = 44;
    -- (step B) on the layer's foot: over iOS's keyboard when it is up (touch.c: H is the keyboard's top), else over the pad
    local x, y, w, ltop = F.compose_box();
    local z = K.zone('##fu_f_compose', x, ltop, w, y + bh - ltop);
    hit(x, ltop, w, y + bh - ltop);
    material(dl, x, y, w, bh, 14, 250);
    F.compose_rect = { x, y, w, bh };
    -- the channel chip
    local chip = (ch == 'Tell' and who) and ('Tell ' .. K.fit(who, 13, 80, 'semibold')) or ch;
    local cw = K.tw(chip, 13, 'semibold') + 26;
    local tint = (TAG_COL and TAG_COL[(ch == 'LS1' and 'ls1') or (ch == 'LS2' and 'ls2') or ch:lower()]) or C.tint;
    K.rect(dl, x + 6, y + 7, cw, 30, K.fade(tint, 0.22), 15);
    K.text(dl, x + 16, K.vc(y + 7, 30, 13), 13, tint, chip, 'semibold');
    K.glyph(dl, compose.list and 'chevron_u' or 'chevron_d', x + 6 + cw - 9, y + 22, 8, tint, 1.4);
    -- Send and Cancel
    local sw = 64;
    local cx = x + w - sw - 6;
    K.rect(dl, cx, y + 7, sw, 30, C.accent_fill, 15);
    K.text_c(dl, cx, K.vc(y + 7, 30, 14), sw, 14, C.on_tint, 'Send', 'semibold');   -- (r17f: on the accent)
    local xw = 30;
    local xx = cx - xw - 6;
    K.glyph(dl, 'xmark', xx + xw * 0.5, y + 22, 12, C.label2, 1.6);
    -- the field: the line's text (as the game holds it, its channel prefix shown by the chip)
    local fx, fw = x + 6 + cw + 6, xx - 6 - (x + 6 + cw + 6);
    K.rect(dl, fx, y + 7, fw, 30, C.fill, 15);
    local shown = (body ~= '') and body or (F.entry and F.entry.placeholder) or ((ch == 'Tell' and not who) and 'Name, then the message' or 'Message');
    local tc = (body ~= '') and C.label or C.label2;
    local fit = shown;
    while (#fit > 1 and K.tw(fit, 15) > fw - 20) do fit = fit:sub(2); end   -- (the end in sight, as a field scrolls)
    K.text(dl, fx + 10, K.vc(y + 7, 30, 15), 15, tc, fit);
    if (body ~= '' and (math.floor(G.now() * 2) % 2) == 0) then
        local caret = fx + 10 + K.tw(fit, 15) + 1;
        dl:AddLine({ caret, y + 13 }, { caret, y + 31 }, C.tint, 2);
    end
    if (K.hit(z, 'tap', cx, y, sw + 6, bh)) then flog('compose: Send'); press_key('enter'); compose.open = false; return; end
    if (K.hit(z, 'tap', xx - 4, y, xw + 8, bh)) then flog('compose: Cancel'); press_key('escape'); compose.open = false; return; end
    if (K.hit(z, 'tap', fx, y, fw, bh)) then if (xi and xi.ui and xi.ui.keyboard) then pcall(xi.ui.keyboard); end end
    if (K.hit(z, 'tap', x, y, cw + 12, bh) and not F.entry) then compose.list = not compose.list; end
    if (compose.list) then   -- the channels: a row of chips above the bar
        local ly = y - 38;
        local lx = x;
        for _, c in ipairs(CHANNELS) do
            local lw = K.tw(c[1], 13, 'semibold') + 22;
            if (lx + lw > x + w) then break; end
            local on = (c[1] == ch);
            material(dl, lx, ly, lw, 32, 16, 245);
            if (on) then K.rect(dl, lx, ly, lw, 32, K.fade(C.tint, 0.3), 16); end
            K.text_c(dl, lx, K.vc(ly, 32, 13), lw, 13, on and C.tint or C.label, c[1], 'semibold');
            if (K.hit(z, 'tap', lx, ly - 4, lw, 40)) then
                local keep = (ch == 'Tell' and who) and body or body;
                local pre = c[2];
                if (c[1] == 'Tell' and who) then pre = '/t ' .. who .. ' '; end
                if (xi and xi.chat and xi.chat.set_input) then pcall(xi.chat.set_input, pre .. keep); end
                flog('compose: channel ' .. c[1]);
                compose.list = false;
            end
            lx = lx + lw + 6;
        end
    end
end
F.draw_compose = draw_compose;

-- the context cluster's actions: { label, style, fn }
function F.actions(ctx, sit)
    local t = ctx.target;
    local a = {};
    local function add(label, style, fn) a[#a + 1] = { label = label, style = style, fn = fn }; end
    if (sit == 'npc') then
        add('Talk', 'filled', function () flog('presses Enter (talk)'); press_key('enter'); end);
        add('Check', 'gray', cmd('/check <t>'));
    elseif (sit == 'mob') then
        add('Attack', 'red', cmd('/attack <t>'));
        add('Check', 'gray', cmd('/check <t>'));
    elseif (sit == 'player' and t) then
        add('Tell', 'filled', function () flog('types /tell ' .. t.name); if (ctx.compose) then ctx.compose('/tell ' .. t.name .. ' '); end end);
        add('Invite', 'gray', cmd('/pcmd add ' .. t.name));
        add('Check', 'gray', cmd('/check <t>'));
    elseif (sit == 'member' and t) then
        add('Check', 'gray', cmd('/check <t>'));
        if (G.is_leader()) then add('Leader', 'gray', cmd('/pcmd leader ' .. t.name)); end
    end   -- (round 11) engaged: nothing here - Disengage is on the target plate, a swipe across it changes the target
    -- the temporary ones: they go when handled. (round 5) Each action once: what the banner up now carries
    -- (an invite's Join / Decline, a tell's reply, the treasure pool's open: a tap on it) is not here too
    local banner = Toast.current();
    local bk = banner and banner.kind or nil;
    if (bk ~= 'invite') then
        for _, q in ipairs(Toast.queue) do
            if (q.kind == 'invite') then
                add('Join', 'green', function () cmd('/join')(); Toast.dismiss(q); end);
                add('Decline', 'gray', function () cmd('/decline')(); Toast.dismiss(q); end);
                break;
            end
        end
    end
    local pool = ctx.pool or G.treasure();
    if (#pool > 0 and bk ~= 'treasure') then add('Treasure ' .. #pool, 'gray', function () F.open('Bags', ctx); if (ctx.open_treasure) then ctx.open_treasure(); end end); end
    if (Chat.last_tell and (Chat.unread[5] or 0) > 0 and not (bk == 'tell' and banner.who == Chat.last_tell)) then
        add('Reply', 'filled', function () Chat.seen(5); flog('types /tell ' .. Chat.last_tell); if (ctx.compose) then ctx.compose('/tell ' .. Chat.last_tell .. ' '); end end);
    end
    -- three at most, then "more" (the newest kept: the oldest context actions are in the popover too)
    while (#a > 3) do table.remove(a, 1); end
    return a;
end

-- (round 11) "more" (the hub) as a round glass button: at the dock's trailing end, or the cluster's
local function more_button(ctx, dl, id, cx, cy)
    local z = K.zone(id, cx - 22, cy - 22, 44, 44);
    hit(cx - 22, cy - 22, 44, 44);
    local pressed = K.hit(z, 'press', cx - 22, cy - 22, 44, 44);
    local r = pressed and 19 or 21;
    K.glass(dl, cx - r, cy - r, 2 * r, 2 * r, r, pressed and 'regular' or 'thin', 2);
    K.glyph(dl, 'compass', cx, cy, 22, C.label, 1.8);   -- (fanicons: the compass, as the Menu)
    local badge = (Chat.unread[1] or 0);
    if (badge > 0) then K.badge(dl, cx + 15, cy - 17, badge); end
    if (K.hit(z, 'tap', cx - 22, cy - 22, 44, 44)) then
        if (F.pop) then F.pop = nil; else F.open((badge > 0) and 'Chat' or 'Menu', ctx); end
    end
end

-- (r17f) iOS's glass with a colour through it (Onzozo: "the attack and check are ... opaque, kind of boring looking. I
-- want it to look like it is iOS"): the thin material, the colour at 55%, a hairline (r17f2: flat, no top sheen)
local function glass_tint(dl, x, y, w, h, r, col, pressed)
    K.glass(dl, x, y, w, h, r, pressed and 'ultrathin' or 'thin', 1);
    if (col) then K.rect(dl, x, y, w, h, K.fade(col, pressed and 0.75 or 0.55), r); end
    dl:AddRect({ x, y }, { x + w, y + h }, K.alpha(C.hi, 46), r, 0, 1);
end
F.glass_tint = glass_tint;
-- (r17f, Onzozo: "an X to hit the back button, so I don't need to pull up the D-pad") the game's own cancel: it clears
-- the target, or backs out one level
function F.cancel(ctx, why)
    flog('cancel (' .. tostring(why) .. '): Escape');
    K.haptic('light');
    press_key('escape');
    F.fan_open = nil;
end
-- a target's main action: Attack a monster, Talk to an NPC or object, Tell a player
-- (actions, K4) a finger picking a target anywhere on the float layer (the chips, the follow chips, the Targets page,
-- the plate's swipe): xi_ui_actions' one rule (A.pick_target), the float's own cmd (it marks our /attack so the action
-- menu the game opens after it is closed). act: the tap asked for the fight (the capsule's Attack, the chip already
-- targeted). Returns the rule's answer.
local okAc, Acts = pcall(require, 'xi_ui_actions');
if (not okAc) then Acts = nil; end
function F.pick_target(ctx, t, act)
    if (t == nil) then return 'none'; end
    if (Acts == nil or Acts.pick_target == nil) then G.set_target(t.idx); return 'cursor'; end
    local r = Acts.pick_target(t, { attack = act, send = function (s) cmd(s)(); end });
    K.haptic((r == 'attack' or r == 'switch') and 'medium' or 'light');
    flog(('target %s: %s'):format(tostring(t.name or t.idx), r));
    F.last_pick = r;
    return r;
end

-- (fixes 12-11, Onzozo: "I can't find a way to target a npc and open a trade menu") Trade with the target, the way a player
-- does: a player, the game's /trade <t>; an NPC, the game's own main menu then its Trade (the menu driver, on for this one
-- action: the pad's Main Menu, the row "Trade", the game's handover window shown as it is with Full UI's Back - items
-- and gil added, OK and Cancel there, by tap). Where the driver cannot, the way by hand is said.
F.trade_pending = nil;
function F.trade_with(ctx, kind)
    local t = ctx.target or (ctx.tidx ~= 0 and G.entity(ctx.tidx)) or nil;
    kind = kind or (t and t.kind) or '';
    F.fan_open = nil;
    K.haptic('light');
    if (kind == 'pc' or kind == 'party') then flog('trade: /trade <t>'); cmd('/trade <t>')(); return; end
    if (kind ~= 'npc') then return; end
    local okD, Drive = pcall(require, 'xi_ui_drive');
    if (okD and type(Drive) == 'table' and Drive.once_start) then
        Drive.once_start(30, 'Trade');
        F.trade_pending = { t = G.now(), name = t and t.name or 'NPC' };
        flog('trade: with ' .. tostring(t and t.name) .. ': the game\'s menu > Trade (driver on for this one action)');
    else
        F.trade_hint();
    end
end
-- (fixes 12-11b) the core path's trace and watchdog (xi_ui_corepath): the game's window's raw cursor (xi.ui.model)
do local okC, CPm = pcall(require, 'xi_ui_corepath'); F.Core = okC and CPm or nil; end
function F.core_cursor()
    if (not (xi and xi.ui and xi.ui.model)) then return nil; end
    local ok, m = pcall(xi.ui.model);
    return (ok and type(m) == 'table') and tonumber(m.cursor) or nil;
end
function F.core_hint(text)
    local okT, Toast = pcall(require, 'xi_ui_toast');
    if (okT and type(Toast) == 'table' and Toast.push) then pcall(Toast.push, { kind = 'info', who = 'Game window', text = text, ttl = 6 }); end
end
function F.trade_hint()
    local okT, Toast = pcall(require, 'xi_ui_toast');
    if (okT and type(Toast) == 'table' and Toast.push) then pcall(Toast.push, { kind = 'info', who = 'Trade', text = 'The pad\'s Menu button, then Trade (the game\'s own menu)', ttl = 6 }); end
end
-- each frame (F.frame_extras): the driver came on for the Trade asked: the game's handover window through its menus
function F.trade_tick(ctx)
    local p = F.trade_pending;
    if (p == nil or ctx == nil) then return; end
    local okD, Drive = pcall(require, 'xi_ui_drive');
    if (okD and Drive and Drive.available and Drive.available() and ctx.open_menu) then
        F.trade_pending = nil;
        ctx.open_menu('handover', 'Trade', true);
    elseif (G.now() - p.t > 1.0) then
        F.trade_pending = nil;
        flog('trade: the menu driver did not come on: the way by hand said');
        F.trade_hint();
    end
end
function F.target_act(ctx, kind)
    local t = ctx.target or (ctx.tidx ~= 0 and G.entity(ctx.tidx)) or nil;
    kind = kind or (t and t.kind) or '';
    if (kind == 'mob') then
        F.pick_target(ctx, t or { idx = ctx.tidx, kind = 'mob' }, true);
        F.fan_open = nil;
        return;
    end
    K.haptic('medium');
    if (kind == 'npc') then flog('presses Enter (talk)'); press_key('enter');
    elseif ((kind == 'pc' or kind == 'party') and t and ctx.compose) then ctx.compose('/tell ' .. t.name .. ' ');
    else cmd('/check <t>')(); end
    F.fan_open = nil;
end
-- the actions and an X beside a chip: cap = { x (the chip's inner edge), y, h, left }. Its buttons, from the chip
-- outward: the main action nearest the chip (Onzozo: "I can press attack right next to it"; the theme's primary red),
-- Check, the blue X (the game's cancel). (r17f targeting: xi_ui_targeting's buttons, the theme's tokens)
function F.draw_capsule(ctx, dl, cap, kind)
    if (F.pad_low_band and not F.fan_open) then F.capsule_rect = nil; return; end   -- (fix2) turned with the pad open: the pad's buttons attack; the chip stays (a tap opens the fan)
    local Tg = F.Targeting;
    local bs = Tg and Tg.capsule_items(kind, F.sit, F.fighting_target(ctx)) or { { label = 'Check', check = true }, { x = true, col = C.tint } };
    local h = math.max(cap.h, 36);
    local y = cap.y + (cap.h - h) * 0.5;
    for _, b in ipairs(bs) do
        if (b.act and b.lit) then b.fn = function () flog('capsule: Attack (engaged on it: nothing sent)'); end
        elseif (b.act) then b.fn = function () F.target_act(ctx, kind); end
        elseif (b.trade) then b.fn = function () F.trade_with(ctx, kind); end
        elseif (b.disengage) then b.fn = function () F.disengage('capsule'); end
        elseif (b.check) then b.fn = cmd('/check <t>');
        else b.fn = function () F.cancel(ctx, 'capsule X'); end end
    end
    -- (visuals, Onzozo 8 Dec: "get rid of the text if you're going to use icons and make them nicer icons") round
    -- icon-only buttons, each a solid icon in SF Symbols' manner: Attack two crossed swords on the theme's red, Check
    -- an eye (look at it), Talk a speech bubble, Tell an envelope, the X on blue. A button is the chip's height round.
    local GLY = { Attack = 'attack', Check = 'eye', Talk = 'bubble', Tell = 'mail', Trade = 'sync', Disengage = 'flag' };
    local gap = 8;
    local w = -gap;
    for _, b in ipairs(bs) do b.glyph = b.x and 'xmark' or GLY[b.label]; b.w = h; w = w + b.w + gap; end
    local floor_x = (not cap.left and F.combat_right) and (F.combat_right + 4) or M;   -- (never over the pulled-out combat stack)
    local ceil_x = (cap.left and F.combat_left) and (F.combat_left - 4) or (W - M);
    local function drop_check()
        for i, b in ipairs(bs) do if (b.check and #bs > 2) then w = w - b.w - gap; table.remove(bs, i); return; end end
    end
    if (not cap.left and cap.x - w < floor_x) then drop_check(); end   -- (no room: Check goes, the action and X stay)
    if (cap.left and cap.x + w > ceil_x) then drop_check(); end
    if ((not cap.left and cap.x - w < floor_x) or (cap.left and cap.x + w > ceil_x)) then y = y - h - 6; end   -- (still none: a row up)
    local x0 = cap.left and cap.x or (cap.x - w);
    if (x0 < M) then x0 = M; end
    if (x0 + w > W - M) then x0 = W - M - w; end
    -- (the finger areas 44 tall, the drawing 40: two over and under)
    local fy, fh = y - (44 - h) * 0.5, math.max(h, 44);
    local z = K.zone('##fu_capsule', x0, fy, w, fh);
    hit(x0, fy, w, fh);
    rects.capsule = { x0, y, w, h };
    local bx = cap.left and x0 or (x0 + w);
    F.capsule_btns = {};
    for _, b in ipairs(bs) do
        local x = cap.left and bx or (bx - b.w);
        local pressed = K.hit(z, 'press', x - gap * 0.5, fy, b.w + gap, fh) or b.lit == true;   -- (r17r1: Attack lit while fighting it)
        local fill;
        if (Tg and b.style) then fill = (b.style == 'pill') and (Tg.tok().pill or {})[2] or (Tg.tok().primary or {})[2]; Tg.primary(dl, x, y, b.w, h, h * 0.5, pressed, (b.style == 'pill') and Tg.tok().pill or nil);
        elseif (Tg) then Tg.glass(dl, x, y, b.w, h, h * 0.5, b.col, pressed);
        else glass_tint(dl, x, y, b.w, h, h * 0.5, b.col, pressed); end
        local fg = b.col and K.on(b.col) or (b.style and K.on(C.red)) or C.label;   -- (r17f themes: the icon on its fill, per theme)
        local gs = b.x and 15 or (b.glyph == 'attack' and 25 or 23);
        -- (fanicons) painted: the fan's pictures on the capsule's buttons too (Cancel's X keeps its white x; 12-11e: Disengage painted)
        if (not (Tg and Tg.paint and Tg.paint(dl, { label = b.label, style = b.style, col = b.col, x = b.x, disengage = b.disengage }, x + b.w * 0.5, y + h * 0.5, b.w, pressed))) then
            K.glyph(dl, b.glyph, x + b.w * 0.5, y + h * 0.5, gs, fg, b.x and 2.2 or 2, fill or b.col or C.surface);
        end
        -- (r17r3) Attack asked: a ring turns while the game takes it; a short shake and a red ring when it did not
        if (b.act and Acts and Acts.attack_state) then
            local st, _, age = Acts.attack_state(ctx.tidx);
            local cxb, cyb, rr = x + b.w * 0.5, y + h * 0.5, h * 0.5 + 3;
            if (st == 'wait' or st == 'sent') then
                local a0 = (K.now or os.clock()) * 7;
                pcall(function () dl:PathArcTo({ cxb, cyb }, rr, a0, a0 + 4.2, 24); dl:PathStroke(C.label, false, 2.5); end);
            elseif (st == 'failed') then
                K.circle(dl, cxb + math.sin((age or 0) * 40) * 2, cyb, rr, C.red, false, 2.5);
            end
        end
        F.capsule_btns[#F.capsule_btns + 1] = { x, y, b.w, h, b.x and (b.disengage and 'X Disengage' or 'X') or b.label };
        if (K.hit(z, 'tap', x - gap * 0.5, fy, b.w + gap, fh)) then flog('capsule: ' .. (b.x and (b.disengage and 'X (Disengage)' or 'X') or b.label)); b.fn(); end
        bx = cap.left and (bx + b.w + gap) or (bx - b.w - gap);
    end
    F.capsule_rect = rects.capsule;
end

-- (r17f, Onzozo: "maybe they're just bigger circle buttons fanned out") the context actions as a fan of round glass
-- buttons from the thumb's corner: the main one largest at the corner, the rest on an arc within one sweep, an X
-- (the game's cancel) on any target; "More" for the rest (our Actions page). Content-sized, no bar.
-- (r17f targeting) the spec's sizes (Attack 68, the rest 54, X 38), the items and the places from xi_ui_targeting
function F.fan_items(ctx, sit)
    local Tg = F.Targeting;
    if (Tg == nil) then return {}; end
    local t = ctx.target or (((ctx.tidx or 0) ~= 0) and G.entity(ctx.tidx)) or nil;
    local fns = {
        act = function (kind) F.target_act(ctx, kind); end,
        trade = function (kind) F.trade_with(ctx, kind); end,
        cmd = cmd, check = cmd('/check <t>'),
        open = function (page) F.open(page, ctx); end,
        fighting = F.fighting_target(ctx), disengage = function () F.disengage('fan'); F.fan_open = nil; end,
        no_menu = F.side_on and F.side_on() or nil, engaged = G.my_status() == 1 };   -- (fix2) Curated: the bar's Menu is the one
    return Tg.fan_items(t, sit, F.fan_open == true, F.acts, fns, G.is_leader());
end
local function draw_fan(ctx, dl, foot, sit)
    local Tg = F.Targeting;
    F.fan_rects = {};
    F.fan_rect = nil;
    local items = F.fan_items(ctx, sit);
    local shown = Tg ~= nil and #items > 0 and not (F.chip_capsule and not F.fan_open) and not F.band_full and not F.gm_on();   -- (r17j: the game-menu cluster's place)
    if (F.band_full) then F.fan_open = nil; end   -- (the open band, its Edit: the band's time)
    if (not shown) then K.spring_set('fu_fan', 0); F.fan_boxes = nil; return 0; end   -- (the target's actions are at its chip; next time it springs out again)
    local left = F.cfg.left == true;
    local col0 = left and M or (W - M - 240);
    foot = math.min(foot, F.thumb_foot(col0, col0 + 240, foot, false));
    local a = K.appear('fu_fan', true);   -- (out of the thumb's corner; K.no_motion: at once)
    local top = math.max(stack_top + 56, (F.plate_rect and (F.plate_rect[2] + F.plate_rect[4] + 8)) or 0);
    local avoid = {};   -- (the HUD drawn before it; never the chips or the capsule: they keep above the fan)
    for _, k in ipairs({ 'party', 'vitals', 'buffs', 'job', 'cast', 'pinned' }) do if (rects[k]) then avoid[#avoid + 1] = rects[k]; end end
    -- (a monster's fan, up only while its chip is missing: clear of the chips; the open fan and an NPC's, the chips
    -- keep above them instead - never both, or each would push the other)
    local tk = (ctx.tidx or 0) ~= 0 and G.entity(ctx.tidx) or nil;
    if (rects.targets and not F.fan_open and tk and tk.kind == 'mob') then avoid[#avoid + 1] = rects.targets; end
    if (F.grip_rect) then avoid[#avoid + 1] = F.grip_rect; end   -- (last frame's, as the chat button: drawn after)
    if (F.chat_btn) then local c = F.chat_btn; avoid[#avoid + 1] = { c[1] - c[3] - 2, c[2] - c[3] - 2, 2 * c[3] + 4, 2 * c[3] + 4 }; end
    for _, c in ipairs((F.Log and F.Log.controls) or {}) do avoid[#avoid + 1] = c; end   -- (hot-burst) the chat drawer's tab and the feather
    if (F.plate_rect) then avoid[#avoid + 1] = F.plate_rect; end
    for _, k in ipairs(F.keepout or {}) do avoid[#avoid + 1] = k; end   -- (r17r1) iOS's status items
    local pos = Tg.fan_layout(items, { W = W, M = M, top = top, foot = foot, left = left, a = a, avoid = avoid });
    local x0, y0, x1, y1 = W, H, 0, 0;
    for i, _ in ipairs(items) do
        local p = pos[i];
        if (p) then local b = p[4]; x0, y0, x1, y1 = math.min(x0, b[1]), math.min(y0, b[2]), math.max(x1, b[3]), math.max(y1, b[4]); end
    end
    if (x1 <= x0) then return 0; end
    F.fan_rect = { x0, y0, x1 - x0, y1 - y0 };   -- (the whole fan: the chips and the tap targets keep off it)
    local n = 0;
    for i, it in ipairs(items) do
        local p = pos[i];
        if (p) then
            local cx, cy, d = p[1], p[2], p[3];
            local f = math.max(d, 44);   -- (the finger area: 44 even for the 38 pt X)
            local fx, fy = cx - f * 0.5, cy - f * 0.5;
            hit(fx, fy, f, f);
            local z = K.zone('##fu_fan_' .. i, fx, fy, f, f);   -- (a zone a button: the empty picture between them is the catcher's)
            F.fan_rects[#F.fan_rects + 1] = { fx, fy, f, f, it.label, x = it.x, d = d, box = p[4] };
            local pressed = K.hit(z, 'press', fx, fy, f, f) or it.lit == true;   -- (r17r1: Attack lit while fighting it)
            Tg.round(dl, cx, cy, d, it, pressed);
            if (K.hit(z, 'tap', fx, fy, f, f)) then
                if (it.x and it.disengage) then flog('fan: X (Disengage)'); it.disengage();
                elseif (it.x) then F.cancel(ctx, 'fan X');
                elseif (it.lit) then flog('fan: Attack (engaged on it: nothing sent)');
                else flog('fan: ' .. it.label .. ' (' .. tostring(sit) .. ')'); K.haptic('light'); it.fn(); F.fan_open = nil; end
            end
            n = n + 1;
        end
    end
    F.fan_catch = F.fan_open and F.fan_rect or nil;   -- (a tap anywhere else puts it away: F.fan_catcher, the frame's last zone)
    F.fan_boxes = {};
    for _, b in ipairs(F.fan_rects) do F.fan_boxes[#F.fan_boxes + 1] = b.box; end   -- (next frame's chips keep above these)
    return n;
end
F.draw_fan = draw_fan;

function F.fan_catcher()
    if (F.Log and F.Log.catch) then pcall(F.Log.catch, F, W, H, hit_screen); end   -- (r17f logchat) a tap outside the log columns
    local r = F.fan_catch;
    F.fan_catch = nil;
    if (r == nil or not F.fan_open) then return; end
    local zo = K.zone('##fu_fan_outside', 0, 0, W, H);   -- (made after every element: ImGui gives the finger to the first made)
    hit_screen();
    if (K.hit(zo, 'tap', 0, 0, W, H)) then   -- (r17f targeting: outside every button, the gaps between them too)
        local on = false;
        for _, b in ipairs(F.fan_rects or {}) do if (K.inside(zo.tap, b[1], b[2], b[3], b[4])) then on = true; end end
        if (not on) then flog('fan: closed (a tap outside)'); F.fan_open = nil; F.fan_closed_at = G.now(); end
    end
end
-- (hotfix fix2, xi_ui_worldtap) a tap on the picture comes to the game as a left click (touch.c click()) through the
-- addons' mouse hook: under the Curated preset (the drawer model) empty ground is nobody's (no playermo, nothing of
-- ours), a tap on yourself opens the menu on you (our fan for self), a tap on someone targets them, empty ground with a
-- target clears it. e: the 'mouse' event (message, x, y in xi.ui.screen()'s pixels, blocked). Returns the decision
do local okWt, Wt = pcall(require, 'xi_ui_worldtap'); F.WorldTap = okWt and type(Wt) == 'table' and Wt or nil; end
function F.curated_on() return F.cfg ~= nil and F.cfg.menu_curated == true; end
function F.world_tap_env(e)
    local sw, sh = 0, 0;
    if (xi and xi.ui and xi.ui.screen) then local okS, a, b = pcall(xi.ui.screen); if (okS) then sw, sh = tonumber(a) or 0, tonumber(b) or 0; end end
    if (sw <= 0 or sh <= 0) then sw, sh = W, F.H_full or H; end
    local u, v = (tonumber(e.x) or 0) / math.max(1, sw), (tonumber(e.y) or 0) / math.max(1, sh);
    local ctx = F.ctx or {};
    local Gd = F.GmGuard;
    local fs = Gd and Gd.short(F.front) or '';
    local s = { msg = tonumber(e.message or e.msg) or 0, on = F.drawer ~= nil and F.curated_on() and not (F.safe and F.safe()), taken = e.blocked == true,
        u = u, v = v, tidx = tonumber(ctx.tidx) or 0,
        window = F.gm_front ~= nil or (fs ~= '' and not (Gd and Gd.HUD[fs])) or F.pop ~= nil,
        quiet = F.fan_open == true or (F.fan_closed_at ~= nil and G.now() - F.fan_closed_at < (F.WorldTap and F.WorldTap.QUIET_S or 0.35)) };
    -- the game's own windows (its chat window, the HUD): their clicks are the game's
    if (xi and xi.ui and xi.ui.windows and xi.ui.menu_map) then
        local okW, wins = pcall(xi.ui.windows);
        local okM, mm = pcall(xi.ui.menu_map);
        local mw, mh = okM and type(mm) == 'table' and tonumber(mm.mw) or 0, okM and type(mm) == 'table' and tonumber(mm.mh) or 0;
        if (okW and type(wins) == 'table' and mw > 0 and mh > 0) then
            local du, dv = (mm.u1 or 1) - (mm.u0 or 0), (mm.v1 or 1) - (mm.v0 or 0);
            local HUDON = { logwindo = 'log', partywin = 'party', targetwi = 'target', buff = 'buffs' };
            for _, w in ipairs(wins) do
                local x0, y0, x1, y1 = tonumber(w.x0), tonumber(w.y0), tonumber(w.x1), tonumber(w.y1);
                local wn = Gd and Gd.short(w.name) or '';
                -- a HUD window counts only when the game's own is switched on (its chat window, party list ...): hidden
                -- under Full UI's own, its place is the picture's
                local counts = wn ~= '' and not (Gd and Gd.HUD[wn]) or (HUDON[wn] ~= nil and F.game_on(HUDON[wn]));
                if (counts and x0 and y0 and x1 and y1 and du > 0 and dv > 0) then
                    local a = (mm.x0 or 0) + (x0 / mw - (mm.u0 or 0)) / du * ((mm.x1 or 1) - (mm.x0 or 0));
                    local c = (mm.x0 or 0) + (x1 / mw - (mm.u0 or 0)) / du * ((mm.x1 or 1) - (mm.x0 or 0));
                    local b = (mm.y0 or 0) + ((y0 - 14) / mh - (mm.v0 or 0)) / dv * ((mm.y1 or 1) - (mm.y0 or 0));
                    local d = (mm.y0 or 0) + (y1 / mh - (mm.v0 or 0)) / dv * ((mm.y1 or 1) - (mm.y0 or 0));
                    if (u >= a and u <= c and v >= b and v <= d) then s.on_game = true; end
                end
            end
        end
    end
    -- the player and the others near, projected (feet and head)
    local Fo = F.Follow;
    local me = ctx.party and ctx.party[1] and ctx.party[1].tidx or 0;
    local order = (Fo and me ~= 0) and (Fo.order or Fo.learn(me, nil)) or nil;
    if (order) then
        local function proj(idx)
            local x, y, z = Fo.ent_pos(idx);
            if (x == nil) then return nil; end
            local fu, fv = Fo.project(order, x, y, z, 0);
            local hu, hv = Fo.project(order, x, y, z, Fo.HEAD or 1.9);
            if (fu == nil) then return nil; end
            return { fu, fv, hu or fu, hv or (fv - 0.12) };
        end
        s.me = proj(me);
        s.ents = {};
        local r = G.radar and G.radar(50) or nil;
        for _, t in ipairs((r and r.list) or {}) do
            if ((t.dist or 99) <= 30) then local p = proj(t.idx); if (p) then s.ents[#s.ents + 1] = p; end end
        end
    end
    return s;
end
function F.on_mouse(e)
    if (type(e) ~= 'table' or F.WorldTap == nil) then return nil; end
    if ((tonumber(e.message or e.msg) or 0) ~= 0x201) then return nil; end
    local okE, s = pcall(F.world_tap_env, e);
    if (not okE or type(s) ~= 'table') then return nil; end
    local act, why = F.WorldTap.decide(s);
    if (act == 'block' or act == 'clear') then
        e.blocked = true;
        if (act == 'clear') then press_key('escape'); end
        F.world_taps = (F.world_taps or 0) + 1;
        flog(('world tap: %s (%s) at %.2f,%.2f'):format(act, tostring(why), s.u or 0, s.v or 0));
    elseif (why ~= 'not curated' and why ~= 'taken already') then
        flog(('world tap: the game\'s (%s) at %.2f,%.2f'):format(tostring(why), s.u or 0, s.v or 0));
    end
    return act, why;
end
local function draw_cluster(ctx, dl, foot, sit, no_more)
    if (F.gm_on()) then return 0; end   -- (r17j) a game window's control cluster is up: its Talk / Check wait
    local acts = F.acts or F.actions(ctx, sit);
    local bh, gap, size = 44, 6, K.compact and 14 or 15;
    local more = no_more and 0 or 44;   -- (round 11: with the dock up, "more" is at the dock's end)
    local ws, total = {}, 0;
    for i, a in ipairs(acts) do ws[i] = math.max(64, K.tw(a.label, size, 'semibold') + 28); total = total + ws[i] + gap; end
    local cw = total + more;
    local x = F.cfg.left and M or (W - M - cw);
    local y = foot - 44;
    local z = K.zone('##fu_f_cluster', x, y, cw, 44);
    hit(x, y, cw, 44);
    F.cluster_rect = { x, y, cw, 44 };
    local bx = x;
    for i, a in ipairs(acts) do
        material(dl, bx, y, ws[i], bh, bh * 0.5, 0);
        if (K.button(dl, z, bx, y, ws[i], bh, a.label, a.style, size)) then flog('tap: ' .. a.label .. ' (' .. tostring(sit) .. ')'); a.fn(); end
        bx = bx + ws[i] + gap;
    end
    if (no_more) then return #acts; end
    -- more: the grid glyph, a round material button
    local cx, cy = bx + more * 0.5, y + 22;
    local pressed = K.hit(z, 'press', bx, y, more, 44);
    material(dl, cx - 19, cy - 19, 38, 38, 19, pressed and 150 or 214);
    K.glyph(dl, 'compass', cx, cy, 22, C.label, 1.8);   -- (fanicons: the compass, as the Menu)
    local badge = (Chat.unread[1] or 0);
    if (badge > 0) then K.badge(dl, cx + 14, cy - 18, badge); end
    if (K.hit(z, 'tap', bx, y, more, 44)) then
        if (F.pop) then F.pop = nil; else F.open((badge > 0) and 'Chat' or 'Menu', ctx); end
    end
    return #acts + 1;
end

-------------------------------------------------------------------------------- the popover

-- (round 9) five segments at most (six were too tight): Targets is opened from the Menu (and the target chips)
local POP_PAGES = { 'Menu', 'Bags', 'Chat', 'Party', 'Status' };
local POP_ALL = { 'Menu', 'Bags', 'Chat', 'Party', 'Status', 'Targets', 'Magic', 'Abilities', 'Actions', 'Trusts', 'Equipment', 'Map', 'Progress', 'Travel', 'Tray' };   -- every page a pin can hold

-- (round 8) the floating job page is its action tiles only (xi_band's K.equip draws nothing there): the
-- Status block (Acc, Atk, Haste ...) and the worn gear moved here, a page of the popover (pinnable as any).
local okS, XS = pcall(require, 'xi_stats');
local okE, XE = pcall(require, 'xi_equip');
if (not okS) then XS = nil; end
if (not okE) then XE = nil; end
local GEAR_S = 40;   -- a gear slot, points
local function status_rows()
    local rows = {};
    if (XS ~= nil and XS.ROWS ~= nil) then
        pcall(XS.tick);
        for _, k in ipairs(XS.ROWS) do
            local ok, v = pcall(XS.value, k);
            rows[#rows + 1] = { title = (XS.LABEL and XS.LABEL[k]) or k, value = ok and tostring(v or '-') or '-' };
        end
    end
    -- (round 9) one Status home: the character, vitals, attributes (the Menu's sections), then the job's stats;
    -- read-only rows are compact (38 pt): 44 pt+ is for rows that do something
    local secs = {};
    local M_ = F.ctx and F.ctx.pages and F.ctx.pages.Menu;
    if (M_ and M_.status_sections) then
        local ok, ms = pcall(M_.status_sections);
        if (ok and type(ms) == 'table') then for _, sec in ipairs(ms) do secs[#secs + 1] = sec; end end
    end
    if (#rows > 0) then secs[#secs + 1] = { header = 'Job stats', rows = rows }; end
    if (#secs == 0) then secs[1] = { header = 'Status', rows = { { title = 'No stats yet', title_col = C.label2 } } }; end
    for _, sec in ipairs(secs) do
        for _, r in ipairs(sec.rows) do if (r.key == nil and r.cmd == nil and r.h == nil) then r.h = 38; end end
    end
    return secs;
end
-- (round 11) the Status page as a profile: you (a job badge, your name, jobs and area), your vitals as bars, your
-- worn gear as the game lays it (a tap: the Equipment page), then the stats in two columns. Read only.
local okEq, EQ = pcall(require, 'xi_ui_equip');
if (not okEq) then EQ = nil; end
local function stat_pairs()
    local out = {};
    local okp, s = pcall(G.player);
    -- (round 15) Onzozo's audit: "Atk 1032" and "Attack 612" both: xi_stats' Atk and Def (the gear's, the true ones)
    -- when it reads them, the menu's Attack and Defense only when it does not
    local has = {};
    if (XS ~= nil and XS.ROWS ~= nil) then for _, k in ipairs(XS.ROWS) do has[k] = true; end end
    if (okp and s) then
        for _, st in ipairs(s.stats or {}) do
            out[#out + 1] = { st.name, tostring(st.base or 0) .. (((st.mod or 0) ~= 0) and ((st.mod > 0 and ' +' or ' ') .. st.mod) or '') };
        end
        if (not has.atk) then out[#out + 1] = { 'Attack', tostring(s.attack or 0) }; end
        if (not has.def) then out[#out + 1] = { 'Defense', tostring(s.defense or 0) }; end
    end
    if (XS ~= nil and XS.ROWS ~= nil) then
        pcall(XS.tick);
        for _, k in ipairs(XS.ROWS) do
            local ok, v = pcall(XS.value, k);
            out[#out + 1] = { (XS.LABEL and XS.LABEL[k]) or k, ok and tostring(v or '-') or '-' };
        end
    end
    return out;
end
F.stat_pairs = stat_pairs;
-- (r17n) the skills the job has (xi_ui_menu's reader: the game's own capped bit), { { header, rows = { { name, value, capped } } } }
function F.skill_groups()
    local okM, Mn = pcall(require, 'xi_ui_menu');
    if (not okM or type(Mn) ~= 'table' or Mn.skills == nil) then return {}; end
    local ok, g = pcall(Mn.skills);
    return (ok and type(g) == 'table') and g or {};
end
-- (round 15) Onzozo's audit, density: a one-line header, a compact vitals row, the gear as the Equipment drawer's own
-- 4 x 4 (a tap opens it), a dense stats table (28 pt rows, 13 pt type)
local ST_ROW, ST_HEAD, ST_VIT, ST_CAP = 28, 34, 40, 22;
local function status_cell(w) return math.floor(math.max(36, math.min(F.land and 40 or 48, (w - 24 - 3 * 4) / 4))); end
local function status_profile_h(w)
    local c = status_cell(w);
    local n = math.ceil(#stat_pairs() / 2);
    local sk = 0;   -- (r17n) the skill tables under the stats
    for _, g in ipairs(F.skill_groups()) do sk = sk + 10 + ST_CAP + math.ceil(#g.rows / 2) * ST_ROW + 4; end
    return 4 + ST_HEAD + ST_VIT + 6 + ST_CAP + 4 * (c + 4) + 6 + ST_CAP + n * ST_ROW + 12 + sk;
end
local function draw_status(ctx, dl, x, y, w, h)
    local z = K.zone('##fu_f_statuspage', x, y, w, h);
    local sc = K.scroll('fu_status');
    local total = status_profile_h(w);
    local off = K.scroll_apply(sc, z, 'y', total - h);
    K.clip(dl, x, y, w, h);
    local okp, s = pcall(G.player);
    s = okp and s or {};
    local m = 8;
    local cy = y - off + 4;
    -- you: one line (the job's mark, the name, the jobs, the zone)
    if (Art) then Art.job(dl, s.job, x + m + 2, cy + 6, 22); end
    local nm = s.name or 'Player';
    K.text(dl, x + m + 30, K.vc(cy, ST_HEAD, 15), 15, C.label, nm, 'bold');
    local il = ((s.lvl or 0) == 99 and (s.ilvl or 0) >= 1 and s.ilvl <= 30) and (' i' .. (99 + s.ilvl)) or '';
    local jobs = ((s.job or '') ~= '' and (s.job .. (s.lvl or 0) .. il) or '') .. (((s.sub or '') ~= '' and (s.slvl or 0) > 0) and ('/' .. s.sub .. s.slvl) or '');
    local nx = x + m + 30 + K.tw(nm, 15, 'bold') + 8;
    local zs = ((s.zone or '') ~= '') and ('  ·  ' .. s.zone) or '';
    if ((s.job or '') ~= '' and (s.lvl or 0) >= 99) then   -- (r17n) the main job's level at the cap (99) in the cap blue
        local jy, lv = K.vc(cy, ST_HEAD, 12), tostring(s.lvl);
        K.text(dl, nx, jy, 12, C.label2, s.job);
        local lx = nx + K.tw(s.job, 12);
        K.text(dl, lx, jy, 12, K.cap_col() or C.label2, lv, 'semibold');
        local rx = lx + K.tw(lv, 12, 'semibold');
        K.text(dl, rx, jy, 12, C.label2, K.fit(jobs:sub(#s.job + #lv + 1) .. zs, 12, x + w - m - rx));
    else
        K.text(dl, nx, K.vc(cy, ST_HEAD, 12), 12, C.label2, K.fit(jobs .. zs, 12, x + w - m - nx));
    end
    cy = cy + ST_HEAD;
    -- vitals: one compact row
    K.rect(dl, x + m, cy, w - 2 * m, ST_VIT - 4, C.grouped, 10);
    local bars = { { 'HP', s.hp or 0, s.hpmax or 0, K.hp_col(((s.hpmax or 0) > 0) and (s.hp or 0) / s.hpmax or 1) },
        { 'MP', s.mp or 0, s.mpmax or 0, C.tint }, { 'TP', s.tp or 0, 3000, K.tp_col(s.tp) } };
    local bw = (w - 2 * m - 20 - 2 * 10) / 3;
    for i, b in ipairs(bars) do
        local bx = x + m + 10 + (i - 1) * (bw + 10);
        K.text(dl, bx, cy + 5, 10, C.label2, b[1], 'semibold');
        K.text_r(dl, bx + bw, cy + 3, 13, C.label, K.fit(tostring(b[2]), 13, bw - 22, 'semibold'), 'semibold');
        K.bar(dl, bx, cy + 23, bw, 4, (b[3] > 0) and (b[2] / b[3]) or 0, b[4]);
        if (b[1] == 'TP') then K.line(dl, bx + bw / 3, cy + 22, bx + bw / 3, cy + 28, K.alpha(C.press_hi, 90), 1); end
    end
    cy = cy + ST_VIT + 6;
    -- gear: the Equipment drawer's 4 x 4 (a tap: the drawer)
    K.text(dl, x + m + 2, K.vc(cy, ST_CAP, 12), 12, C.label2, 'EQUIPMENT', 'semibold');
    K.text_r(dl, x + w - m - 2, K.vc(cy, ST_CAP, 12), 12, C.tint, 'Change', 'semibold');
    cy = cy + ST_CAP;
    local c = status_cell(w);
    local gw = 4 * c + 3 * 4;
    local gx = x + math.floor((w - gw) * 0.5);
    local grid = EQ and EQ.GRID or { 0, 1, 2, 3, 4, 9, 11, 12, 5, 6, 13, 14, 15, 10, 7, 8 };
    for i, slot in ipairs(grid) do
        local col, r = (i - 1) % 4, math.floor((i - 1) / 4);
        local sx, sy = gx + col * (c + 4), cy + r * (c + 4);
        if (EQ and EQ.draw_cell) then EQ.draw_cell(dl, slot, sx, sy, c, false, false);
        else K.rect(dl, sx, sy, c, c, C.elevated, 8); end
    end
    local gh = 4 * (c + 4);
    if (K.hit(z, 'tap', x, cy - ST_CAP, w, gh + ST_CAP) and K.inside(z.tap, x, y, w, h)) then F.open('Equipment', ctx); end
    cy = cy + gh + 6;
    -- stats: two columns, 28 pt rows, 13 pt type
    K.text(dl, x + m + 2, K.vc(cy, ST_CAP, 12), 12, C.label2, 'STATS', 'semibold');
    cy = cy + ST_CAP;
    local pairs_ = stat_pairs();
    local rows = math.ceil(#pairs_ / 2);
    K.rect(dl, x + m, cy, w - 2 * m, rows * ST_ROW + 4, C.grouped, 10);
    local colw = (w - 2 * m) * 0.5;
    for i, p in ipairs(pairs_) do
        local col, r = (i - 1) % 2, math.floor((i - 1) / 2);
        local sx, sy = x + m + col * colw, cy + 2 + r * ST_ROW;
        K.text(dl, sx + 10, K.vc(sy, ST_ROW, 13), 13, C.label2, K.fit(p[1], 13, colw * 0.55));
        K.text_r(dl, sx + colw - 10, K.vc(sy, ST_ROW, 13), 13, C.label, p[2], 'semibold');
        if (r < rows - 1) then K.hairline(dl, sx + 10, sy + ST_ROW - 0.5, sx + colw - 6, C.sep); end
    end
    if (rows > 0) then K.line(dl, x + m + colw, cy + 6, x + m + colw, cy + rows * ST_ROW - 2, C.sep, 1); end
    -- (r17n) the skills the job has, as the stats: two columns; a capped skill's value in the cap blue (the game's bit)
    cy = cy + rows * ST_ROW + 4;
    for _, g in ipairs(F.skill_groups()) do
        cy = cy + 10;
        K.text(dl, x + m + 2, K.vc(cy, ST_CAP, 12), 12, C.label2, g.header:upper(), 'semibold');
        cy = cy + ST_CAP;
        local gr = math.ceil(#g.rows / 2);
        K.rect(dl, x + m, cy, w - 2 * m, gr * ST_ROW + 4, C.grouped, 10);
        for i, r in ipairs(g.rows) do
            local col, ri = (i - 1) % 2, math.floor((i - 1) / 2);
            local sx, sy = x + m + col * colw, cy + 2 + ri * ST_ROW;
            local vs = tostring(r[2]);
            local vw = K.tw(vs, 13, 'semibold');
            K.text(dl, sx + 10, K.vc(sy, ST_ROW, 13), 13, C.label2, K.fit(r[1], 13, colw - 28 - vw));
            K.text_r(dl, sx + colw - 10, K.vc(sy, ST_ROW, 13), 13, r[3] and K.cap_col() or C.label, vs, 'semibold');
            if (ri < gr - 1) then K.hairline(dl, sx + 10, sy + ST_ROW - 0.5, sx + colw - 6, C.sep); end
        end
        if (gr > 0) then K.line(dl, x + m + colw, cy + 6, x + m + colw, cy + gr * ST_ROW - 2, C.sep, 1); end
        cy = cy + gr * ST_ROW + 4;
    end
    K.unclip(dl);
    K.scrollbar(dl, x + w - 4, y, h, off, total);
end

local function status_h(ctx, w)
    do return status_profile_h(w); end
    local hsum = 0;
    for _, sec in ipairs(status_rows()) do
        hsum = hsum + (K.T and K.T.row or 44);
        for _, r in ipairs(sec.rows) do hsum = hsum + (r.h or (K.T and K.T.row) or 44); end
    end
    return (XE and (GEAR_S * 4 + 34) or 0) + hsum + 16;
end
-- the worn gear: xi_equip's 4 x 4 grid at GEAR_S a slot, centred (its draw sizes the grid from the width it
-- is given, at most 0.3 of it: given 4 slots / 0.3, it fills exactly its 4 slots at the right)
local function draw_gear(dl, x, y, w)
    if (XE == nil) then return 0; end
    local g = GEAR_S * 4;
    K.text(dl, x + 12, y + 6, 13, C.label2, 'GEAR');
    local gx = x + math.floor((w - g) / 2);
    local bw = math.ceil(g / 0.3) + 2;
    pcall(XE.draw, dl, gx + g - bw, y + 26, bw, g);
    return g + 34;
end

-- (round 7) the floating layout has no band, so the band's Party page and the pad's Trusts button (the band's
-- Trusts view) had nowhere to show (Onzozo: "can't find the party or trusts"). Party: a page of its own in the
-- popover (the party, the alliance, and Trusts); Trusts: the Trusts view's page floats where the job's does.
local function trusts_on()
    if (not (xi and xi.panel and xi.panel.trusts)) then return false; end
    local ok, on = pcall(xi.panel.trusts);
    return ok and on == true;
end
F.trusts_on = trusts_on;
local function set_trusts(on) if (xi and xi.panel and xi.panel.trusts) then pcall(xi.panel.trusts, on and true or false); end end
-- (step B) a party invite waiting: the system line "<name> invites you to join ..." in the last 60 s, with no answer
-- after it ("joined", "declined", "invitation ...")
local function invite_pending()
    local now = G.now();
    for i = #Chat.lines, math.max(1, #Chat.lines - 60), -1 do
        local e = Chat.lines[i];
        local t = tostring(e.text or ''):lower();
        if (t:find('invites you to', 1, true)) then return (now - (e.t or now)) < 60, e.who or t:match('^(%S+)'); end
        if (t:find('joined the party', 1, true) or t:find('you have joined', 1, true) or t:find('declined', 1, true) or t:find('invitation', 1, true)) then return false; end
    end
    return false;
end
F.invite_pending = invite_pending;

-- (step B, Onzozo: the Party page's actions shown whatever the situation) only what applies now: an invite waiting,
-- the target a player to invite (alone or leading, room left), a party member targeted (lead: make leader, sync,
-- remove), leave only in a party
local function party_actions(ctx)
    local rows = {};
    local party = ctx.party or G.party();
    local n = #party;
    local leader = n <= 1 or G.is_leader();
    local pend = invite_pending();
    if (pend) then
        rows[#rows + 1] = { title = 'Join the party', icon = 'check', icon_bg = C.green, cmd = '/join' };
        rows[#rows + 1] = { title = 'Decline the invite', icon = 'xmark', icon_bg = C.gray, cmd = '/decline' };
    end
    local okt, tidx = pcall(G.target);
    local t = (okt and tidx and tidx > 0) and G.entity(tidx) or nil;
    if (t and t.kind == 'pc' and leader and n < 6) then
        rows[#rows + 1] = { title = 'Invite ' .. t.name, icon = 'plus', icon_bg = C.green, cmd = '/pcmd add <t>' };
    elseif (t and t.kind == 'party' and n > 1 and leader) then
        rows[#rows + 1] = { title = 'Make ' .. t.name .. ' leader', icon = 'crown', icon_bg = C.orange, cmd = '/pcmd leader ' .. t.name };
        rows[#rows + 1] = { title = 'Level Sync to ' .. t.name, icon = 'sync', icon_bg = C.indigo, cmd = '/levelsync <t>' };
        local armed = F.leave_armed and F.leave_armed.key == 'kick:' .. t.name and G.now() < F.leave_armed.t;
        rows[#rows + 1] = { title = armed and ('Tap again to remove ' .. t.name) or ('Remove ' .. t.name), title_col = C.red, icon = 'xmark',
            icon_bg = C.red, cmd = '/pcmd kick ' .. t.name, confirm = 'kick:' .. t.name };
    end
    if (n > 1) then
        local armed = F.leave_armed and F.leave_armed.key == 'leave' and G.now() < F.leave_armed.t;
        rows[#rows + 1] = { title = armed and 'Tap again to leave' or 'Leave the party', title_col = C.red, icon = 'logout', icon_bg = C.red,
            cmd = '/pcmd leave', confirm = 'leave' };
    end
    for _, r in ipairs(rows) do r.key = r.title; end
    if (#rows == 0) then
        rows[1] = { title = (n <= 1) and 'Target a player to invite them' or 'Target a member for more', title_col = C.label2, icon = 'person', icon_bg = C.gray };
    end
    return rows;
end

local function party_rows(ctx)
    local secs = {};
    local rows = {};
    for _, m in ipairs(ctx.party or {}) do
        rows[#rows + 1] = { title = m.name or '?', value = math.floor((m.hpp or 0) * 100 + 0.5) .. '%',
            title_col = m.away and C.label3 or nil, icon = 'person', icon_bg = C.teal, member = m, key = m };
    end
    if (#rows == 0) then rows[1] = { title = 'Not in a party', title_col = C.label2 }; end
    secs[1] = { header = 'Party ' .. #(ctx.party or {}) .. '/6', rows = rows };
    local okA, al = pcall(G.alliance);
    if (okA and type(al) == 'table') then
        for i, p in ipairs(al) do
            if (#p > 0) then
                local ar = {};
                for _, m in ipairs(p) do ar[#ar + 1] = { title = m.name or '?', value = math.floor((m.hpp or 0) * 100 + 0.5) .. '%', icon = 'person', icon_bg = C.indigo, member = m, key = m }; end
                secs[#secs + 1] = { header = 'Alliance ' .. i, rows = ar };
            end
        end
    end
    secs[#secs + 1] = { header = 'Actions', rows = party_actions(ctx) };
    secs[#secs + 1] = { header = 'Trusts', rows = {
        { title = 'Trusts', value = 'parties, summon', icon = 'star', icon_bg = C.purple, chevron = true, trusts = true, key = 'trusts' } } };
    return secs;
end
local function party_h(ctx)
    local n = 0;
    for _, sec in ipairs(party_rows(ctx)) do n = n + 1 + #sec.rows; end
    return n * (K.T and K.T.row or 44) + 16;
end
F.party_rows = party_rows;
F.search = nil;   -- the search's text while it is on (the chat line: /fullui find <text>)

function F.open(name, ctx)
    if (name == 'Layout' and package.loaded['xi_ui_layout']) then package.loaded['xi_ui_layout'].cust = false; package.loaded['xi_ui_layout'].pad = false; end   -- (toggles) Layout opens at its top, never inside Customize
    -- (map2, Onzozo: "You can't move with the map open") the Map is an overlay, never a sheet: the sheet that asked (the
    -- Menu) closes, the map floats with the game live around it
    local Mp = ctx and ctx.map_page;
    if (name == 'Map' and Mp and Mp.ov_open and ctx.pages and ctx.pages.Map) then
        F.pop = nil; F.search = nil;
        Mp.ov_open(ctx, F.map_mode(Mp));
        return;
    end
    F.pop = name;
    F.menu_anchor = nil;   -- (hot-range) the bar's Menu sets it again after this
    F.open_t = G.now();
    if (name == 'Status' or name == 'Party') then K.scroll_reset('fu_' .. name:lower()); end
    if (name == 'Config' and ctx and ctx.pages and ctx.pages.Config) then ctx.pages.Config.stack = {}; K.scroll_reset('pg_config'); end   -- (fullui-config) a fresh open starts at its top
    if (name == 'Magic') then K.scroll_reset('fu_magic'); elseif (name == 'Abilities') then K.scroll_reset('fu_abil');
    elseif (name == 'Actions') then K.scroll_reset('fu_actions'); elseif (name == 'Trusts') then K.scroll_reset('fu_trusts'); end
    if (name == 'Chat') then Chat.seen(1); end
    if (name == 'Equipment' and ctx and ctx.pages and ctx.pages.Equipment) then ctx.pages.Equipment.slot, ctx.pages.Equipment.sel = nil, nil; K.scroll_reset('fu_equip_pick'); end   -- (review) no slot bubble left over from the last visit
end

-- (hotfix, the curate lane: the Trusts page can be the game's, and Magic's Trust group has Summon a set / Save as a
-- set) Party > Trusts, under either preset: the Magic page at its Trust group (kind 8); Magic as the game's: its window
function F.open_trust_group(ctx)
    local okA, A = pcall(require, 'xi_ui_actions');
    local okP, P = pcall(require, 'xi_ui_parts');
    local magic_game = okP and type(P) == 'table' and P.game_page and P.game_page('Magic') == true;
    if (not magic_game and ctx and ctx.pages and ctx.pages.Magic) then
        if (okA and type(A) == 'table' and A.Magic) then A.Magic.kind = 8; A.Magic.open = nil; end
        F.open('Magic', ctx);
        return 'Magic';
    end
    local Mn = ctx and ctx.pages and ctx.pages.Menu;
    local e = Mn and Mn.stub_entry and Mn.stub_entry('Magic') or nil;
    if (e and Mn.activate) then Mn.activate(ctx, e); return 'game'; end
    F.pop = nil;
    return nil;
end

local function search_rows(ctx, q)
    q = q:lower();
    local rows = {};
    local Menu = ctx.pages and ctx.pages.Menu;
    if (Menu and Menu.ENTRIES) then
        for _, e in ipairs(Menu.ENTRIES) do
            if (e.label:lower():find(q, 1, true) or (e.also and e.also:find(q, 1, true))) then rows[#rows + 1] = { title = e.label, icon = e.glyph, icon_bg = C.indigo, entry = e }; end
        end
        for _, em in ipairs(Menu.EMOTES or {}) do
            if (em:find(q, 1, true)) then rows[#rows + 1] = { title = '/' .. em, icon = 'smile', icon_bg = C.yellow, cmd = '/' .. em }; end
        end
    end
    for _, k in ipairs(G.key_items()) do
        if (k.name:lower():find(q, 1, true)) then rows[#rows + 1] = { title = k.name, value = 'Key item', icon = 'key', icon_col = C.yellow }; end
        if (#rows > 60) then break; end
    end
    local okb, items = pcall(G.bag_items, 0);
    if (okb and type(items) == 'table') then
        for _, it in ipairs(items) do
            local nm = it.name or '';
            if (nm:lower():find(q, 1, true)) then rows[#rows + 1] = { title = nm, value = 'x' .. tostring(it.count or 1), icon = 'bag', icon_bg = C.orange, item = it }; end
        end
    end
    return rows;
end

-- (round 5) as wide as its content allows, at most 3/4 of the cover (the picture's left edge stays in
-- sight) and 0.62 of the inner screen; as tall as its content (the page's want_h, when it says), capped
local POP_HEAD = 52;   -- (round 10, the hub) the grabber and the large title
local TAB_H = 50;      -- the tab bar at the sheet's foot
local TAB_GLYPH = { Menu = 'compass', Bags = 'bag', Chat = 'chat', Party = 'people', Status = 'person' };
-- (polish r1) the drawer's height from its page: the body's wanted height (want_h, or the float's own measures for
-- Party / Status / search) plus the frame's chrome from the page's spec; nil when the page does not say (full height)
F.HUG_MIN = 220;
F.measured = {};   -- [page] = its lists' height last frame (a v2 page that does not say want_h)
function F.drawer_hug(ctx, name, w)
    if (F.cfg and F.cfg.old_frame) then return nil; end
    -- (r17i) Items keeps its full height: its record is shorter than its list, and a drawer that shrank as a row was
    -- tapped put the record's buttons under the next tap (Onzozo: a tap on crab meat must never Use it)
    if (name == 'Bags') then return nil; end
    local mod = ctx.pages and ctx.pages[name];
    local sp = {};
    if (mod and mod.spec) then
        local ok, s = pcall(mod.spec, ctx);
        if (ok and type(s) == 'table') then sp = s; end
    end
    local body;
    if (sp.state == 'empty' or sp.state == 'loading') then body = 170;
    elseif (sp.want_h) then body = sp.want_h;
    elseif (name == 'Menu' and F.search and F.search ~= '') then body = 40 + F.search_h(ctx, w - 8);
    elseif (name == 'Party') then local ok, v = pcall(party_h, ctx); body = ok and v or nil;
    elseif (name == 'Status') then local ok, v = pcall(status_h, ctx, w - 8); body = ok and v or nil;
    elseif (mod and mod.want_h) then
        local ok, v = pcall(mod.want_h, ctx, w - 8);
        if (ok and type(v) == 'number') then body = v + ((name == 'Menu') and 40 or 0); end
    elseif (F.measured[name]) then body = F.measured[name];
    end
    if (type(body) ~= 'number' or body <= 0) then return nil; end
    local head = (F.Page and F.Page.HEAD) or 44;
    local chrome = head + ((sp.tabs and #sp.tabs > 0) and ((F.Page and F.Page.TABS) or 44) or 0)
        + ((sp.actions and #sp.actions > 0) and ((F.Page and F.Page.FOOT) or 60) or 0) + 8;
    -- (r17i) a drawer grows but never shrinks while its page stays up: an Items record shorter than the list must not
    -- pull the drawer out from under a finger (a second tap on the row then landed on the world and targeted)
    local h, fn = math.floor(body + chrome), K.frame_no or 0;
    local hold = F.hug_hold;
    if (hold and hold.name == name and fn - hold.fn <= 2) then h = math.max(h, hold.h); end
    F.hug_hold = { name = name, h = h, fn = fn };
    return h;
end
local pop_was = nil;   -- the page up last frame (a sheet coming up springs; a tab switch does not)
F.detent = {};   -- (round 11) [page] = 'large' when dragged up (else medium: fitted to its content, capped)
-- (hot-range, Onzozo: the Menu card opened top-centre, its labels cut) the bar's Menu: a card anchored above the bar's
-- Menu button (F.menu_anchor, set by F.bar_open), as wide as its labels need (Menu.want_w; the screen's limit at most),
-- as tall as its content (the drawer's hug), inside the screen, clear of the context cluster / fan at the side
function F.menu_card_rect(ctx, a)
    local mod = ctx and ctx.pages and ctx.pages.Menu;
    local ww = nil;
    if (mod and mod.want_w) then local ok, v = pcall(mod.want_w, ctx); if (ok and type(v) == 'number') then ww = v; end end
    local w = math.floor(math.min(W - 2 * M, math.max(K.compact and 300 or 340, ww or 360)));
    local foot = a[2] - 8;
    local top = TOP - 4;
    local hug = F.drawer_hug and F.drawer_hug(ctx, 'Menu', w) or nil;
    local h = math.floor(math.max(F.HUG_MIN, math.min(foot - top, hug or (foot - top))));
    local x = math.floor(a[1] + a[3] * 0.5 - w * 0.5);
    for _, r in ipairs({ F.cluster_rect, F.fan_rect }) do   -- (clear of the cluster / fan at the side, where there is room)
        if (r and r[3] and r[2] < foot and r[2] + r[4] > foot - h and x + w > r[1] - 8 and x < r[1] + r[3] + 8) then
            if (r[1] - 8 - w >= M) then x = r[1] - 8 - w; elseif (r[1] + r[3] + 8 + w <= W - M) then x = r[1] + r[3] + 8; end
        end
    end
    x = math.max(M, math.min(W - M - w, x));
    return x, foot - h, w, h;
end
local function pop_rect0(ctx, name)
    if (name == 'Menu' and F.menu_anchor and ((F.Bar and F.Bar.on(F.cfg)) or (F.side_on and F.side_on())) and not (F.search and F.search ~= '')) then return F.menu_card_rect(ctx, F.menu_anchor); end
    -- (round 11) a real bottom sheet: near the full width on the cover, at most 520 at the trailing side on the inner
    local pw = math.floor(K.compact and (W - 2 * M) or math.min(520, W - 2 * M));
    local large = F.detent[name] == 'large';
    local cap = math.floor(large and (H - TOP - M) or math.min(H - TOP - M, H * (K.compact and 0.66 or 0.6)));
    if (F.land) then   -- (round 10) between the pad's discs, under the safe top, above the strip
        pw = math.min(F.gap[2] - F.gap[1] - 16, 520);
        cap = math.floor(math.min(H - TOP - 34, 560));
    end
    F.pop_large = large;
    -- (round 14) the drawer model: Onzozo: "slide out from the right side of the screen as a floating menu that takes
    -- up 1/3 or 1/4th the right side". A side drawer, the safe area's top to the foot: turned a third of the width
    -- (300 to 420), upright on the cover 72% (the pages need it), on the inner half
    if (F.drawer) then
        -- (round 15) Onzozo's audit: the Equipment drawer slim, hugging its 4 x 4 (no tab bar; a caption, close, pin)
        local eq = (name == 'Equipment') and ctx.pages and ctx.pages.Equipment or nil;
        if (eq and eq.slim_w and eq.slot == nil) then
            local ew, eh = eq.slim_w(), eq.slim_h() + ((F.Page and not F.cfg.old_frame) and F.Page.HEAD or 34);   -- (review) the page frame's title bar is 44, the old caption 34: the Look row was cut
            return W - M - ew, TOP - 4, ew, math.min(eh, H - TOP - 8), true;
        end
        local sw;
        if (F.land) then sw = math.floor(math.max(300, math.min(420, W * 0.32)));
        else sw = math.floor(math.max(280, math.min(W - 2 * M, W * (K.compact and 0.74 or 0.5)))); end
        if (name == 'Menu' and ctx.pages and ctx.pages.Menu and ctx.pages.Menu.want_w) then   -- (hot-range) its labels whole where the screen has room
            local okw, ww = pcall(ctx.pages.Menu.want_w, ctx);
            if (okw and type(ww) == 'number') then sw = math.floor(math.max(sw, math.min(ww, W - M - 24))); end
        end
        if (name == 'Gear Builder') then sw = math.floor(W - M - 24); end   -- (Gear Builder: an editor, the whole width but a 24 pt strip at the left, a tap there closes it)
        local sy = TOP - 4;
        local full = math.floor(H - 6 - sy);
        -- (polish r1, the theme spec: "panels hug their content, no empty space at the bottom") the drawer as tall as its
        -- page wants (the frame's title bar, tabs and action bar on top of the body), never past the foot
        local hug = F.drawer_hug and F.drawer_hug(ctx, name, sw) or nil;
        if (hug and not F.detent[name]) then return W - M - sw, sy, sw, math.max(F.HUG_MIN, math.min(full, hug)); end
        return W - M - sw, sy, sw, full;
    end
    local body;
    if (name == 'Menu' and F.search and F.search ~= '') then
        body = 40 + F.search_h(ctx, pw - 8);
    elseif (name == 'Party') then
        body = party_h(ctx);
    elseif (name == 'Status') then
        body = status_h(ctx, pw - 8);
    else
        local mod = ctx.pages and ctx.pages[name];
        if (mod and mod.want_h) then
            local ok, v = pcall(mod.want_h, ctx, pw - 8);
            if (ok and type(v) == 'number') then body = v + ((name == 'Menu') and 40 or 0); end
        end
    end
    local ph = cap;
    if (body and not large) then ph = math.max(260, math.min(cap, POP_HEAD + body + 6 + TAB_H)); end
    if (F.land) then return math.floor(F.gap[1] + (F.gap[2] - F.gap[1] - pw) * 0.5), H - 34 - ph, pw, ph; end
    local x = F.cfg.left and M or (W - M - pw);
    return x, H - M - ph, pw, ph;
end

-- (r17f logchat, Onzozo: the Chat panel stays in sight while typing) typing: the sheet ends above the compose bar (the
-- drawn one, or iOS's riding the keyboard: its box stays reserved), its list shorter, never covered by the bar
local function pop_rect(ctx, name)
    local x, y, w, h, slim = pop_rect0(ctx, name);
    local yfoot = H - 6;
    if (F.sit == 'compose' and y and h) then
        local _, _, _, ct = F.compose_box();
        local foot = ct - 12;   -- (the sheet's shadow clear of the bar too)
        yfoot = foot;
        if (y + h > foot) then
            local ny = math.max(TOP - 4, math.min(y, foot - h));
            h = math.max(80, foot - ny);
            y = ny;
        end
    end
    -- (hot-island) iOS's status corner (F.keepout) is every sheet's exclusion zone: the sheet below it or beside it
    if (x and y and F.Page and F.Page.clear_of) then x, y, w, h = F.Page.clear_of(x, y, w, h, F.keepout, { M, TOP - 4, W - M, yfoot }); end
    if (x and y) then F.pop_last_rect = { x, y, w, h }; end   -- (hot-range: the checks)
    return x, y, w, h, slim;
end
F.pop_rect = pop_rect;
-- the search results' height (their rows, the count's header)
function F.search_h(ctx, w)
    local rows = search_rows(ctx, F.search or '');
    return 34 + math.max(1, #rows) * (K.T and K.T.row or 44) + 8;
end

-- (round 15) the slim Equipment drawer's slot bubble: a compact popover beside the drawer (left of it where the
-- picture has room, else under it), its tail to the slot's cell; { x, y, w, h, tail } or nil
local function eq_bubble_rect(ctx, x, y, pw, ph, hh)
    local eqm = ctx.pages and ctx.pages.Equipment;
    if (not (eqm and eqm.sel ~= nil and eqm.draw_bubble and eqm.slot == nil)) then return nil; end
    local bw = eqm.BUBBLE_W;
    local cr = eqm.sel_rect or { x, y + (hh or 34), 54, 54 };
    local bx, by, bh, tail;
    if (x - 12 - bw >= M) then
        bh = eqm.bubble_h(bw, H - TOP - 16);
        bx = x - 10 - bw;
        by = math.max(TOP, math.min(H - 8 - bh, cr[2] + cr[4] * 0.5 - 40));
        tail = { 'right', cr[2] + cr[4] * 0.5 };
        if (tail[2] < by + 16 or tail[2] > by + bh - 16) then tail = nil; end
    else
        bw = math.min(W - 2 * M, math.max(bw, pw));
        by = y + ph + 10;
        bh = eqm.bubble_h(bw, H - by - 8);
        bx = math.max(M, math.min(W - M - bw, cr[1] + cr[3] * 0.5 - bw * 0.5));
        tail = { 'top', cr[1] + cr[3] * 0.5 };
    end
    if (bh <= 60) then return nil; end
    return { bx, by, bw, bh, tail };
end

-- (fullui-video) the sheet closing: Onzozo's video ("anything else before the video?"). For 0.2 s after the sheet
-- closes, a plain glass card of its size slides away the way it came (down, or right for the side drawer) and fades,
-- with the scrim fading behind it. Drawing only: no hit area, so the next tap is the game's or ours at once. Off with
-- Layout -> Safety -> Animations, iOS's Reduce Motion and in previews (K.no_motion, K.still).
F.POP_CLOSE = 0.2;
function F.draw_pop_ghost(dl)
    local last = F.pop_last;
    if (last ~= nil) then
        F.pop_last = nil;
        if (not (K.no_motion or K.still)) then F.pop_ghost = { r = last, t0 = G.now() }; end
    end
    local g = F.pop_ghost;
    if (g == nil) then return; end
    local p = (G.now() - g.t0) / F.POP_CLOSE;
    if (p >= 1 or p < 0) then F.pop_ghost = nil; return; end
    local e = p * p * (3 - 2 * p);   -- ease in and out
    local x, y, pw, ph, side, name = g.r[1], g.r[2], g.r[3], g.r[4], g.r[5], g.r[6];
    if (side) then x = x + math.floor(e * (pw + M)); else y = y + math.floor(e * math.min(ph * 0.35, 120)); end
    local k = 1 - e;
    K.rect(dl, 0, 0, W, H, K.alpha(C.shade, math.floor((side and 36 or 84) * k)), 0);
    K.rect(dl, x, y, pw, ph, K.alpha(C.surface, math.floor(232 * k)), K.R.card);
    K.stroke(dl, x, y, pw, ph, K.alpha(C.rim, math.floor(60 * k)), K.R.card, 1);
    if (type(name) == 'string') then K.text_c(dl, x, y + 12, pw, 17, K.alpha(C.label, math.floor(255 * k)), name, 'semibold'); end
end

local function draw_popover(ctx, dl)
    local name = F.pop;
    local x, y, pw, ph, slim = pop_rect(ctx, name);
    local eqm = ctx.pages and ctx.pages.Equipment;
    if (eqm) then eqm.outside = slim == true; end
    -- a tap outside closes it (the whole picture is the popover's while it is up); its zone is made last (round 10:
    -- ImGui gives a press to the first item under it, so made first it took every tap on the header and the search)
    hit_screen();
    -- (round 10, the hub) a sheet that springs up from below when it opens (a tab switch keeps it still)
    if (pop_was == nil) then K.spring_set('fu_pop', 0); end
    pop_was = name;
    local a = K.appear('fu_pop', true);
    local side = F.drawer ~= nil;
    F.pop_last = { x, y, pw, ph, side, name };   -- (fullui-video) where it sits at rest: the close animation starts there
    F.pop_ghost = nil;
    if (side) then x = x + math.floor((1 - a) * (pw + M)); else y = y + math.floor((1 - a) * math.min(ph * 0.35, 120)); end
    -- (round 11) a dimming scrim behind the sheet (the picture and the HUD step back); (round 14) the side drawer: light
    K.rect(dl, 0, 0, W, H, K.alpha(C.shade, math.floor((side and 36 or 84) * a)), 0);
    local hh = slim and 34 or (side and 38 or POP_HEAD);
    F.pop_head, F.tab_rect = { x, y, pw, hh }, nil;   -- (r17f) where the title bar and the tab bar are (run.lua's layout checks)
    -- (the base) the one page frame (xi_ui_page): Back, the title, Close; no tab bar, no pin, no second header.
    -- The drawer model's pages all sit in it; the old drawn / UIKit headers below are the float layout's only
    local tab_h;
    local pg;
    if (name == 'Map' and not (ctx.pages and ctx.pages.Map)) then   -- (hardening) the Map page off (switch or a fault): the game's map
        F.pop = nil; F.search = nil; pop_was = nil; G.cmd('/map'); return;
    end
    local modv = ctx.pages and ctx.pages[name];
    if (F.Page and (modv and modv.spec and modv.handle or (side and not F.cfg.old_frame))) then   -- (a v2 page has no other frame: also while typing, the drawer away)
        -- a page's own spec (title, tabs, actions, state); a page with spec + handle draws its body itself (v2)
        local mod = ctx.pages and ctx.pages[name];
        local sp = { title = name, back = (name ~= 'Menu') and 'Menu' or nil };
        ctx.now, ctx.flog, ctx.front, ctx.press, ctx.page_w = G.now(), flog, F.front, press_key, pw;
        ctx.pick = ctx.pick or function (i) if (xi and xi.ui and xi.ui.pick) then pcall(xi.ui.pick, i); end end;
        if (mod and mod.spec) then
            local oks, s = xpcall(function () return mod.spec(ctx); end, debug.traceback); if (not oks and os.getenv('PGTRACE')) then io.stderr:write('SPEC ' .. tostring(s) .. '\n'); end
            if (oks and type(s) == 'table') then for k, v in pairs(s) do sp[k] = v; end end
        end
        local v2 = mod and mod.spec and mod.handle and true or false;
        sp.id, sp.rect, sp.frame_only = 'pop', { x, y, pw, ph }, not v2;
        pg = F.Page.begin(dl, { W = W, H = H, m = M, material = function (d, px, py, w_, h_, r) material(d, px, py, w_, h_, r, 250); end }, sp);
        pg.v2 = v2;
        if (F.on_pop_body) then pcall(F.on_pop_body); end
        F.pop_head, F.tab_rect = { x, y, pw, F.Page.HEAD }, nil;
        if (pg.close or (F.side_swipe and G.now() - F.side_swipe < 0.1)) then F.side_swipe = nil; F.pop = nil; F.search = nil; pop_was = nil; K.haptic('light'); return; end
        if (pg.back and not v2) then F.open('Menu', ctx); F.search = nil; return; end
        hh, tab_h = F.Page.HEAD, 0;
        if (v2) then   -- the page's body in the frame, the frame's catch-all after it, then the page's verdict
            if (pg.ready) then
                K.measure = pg.y;   -- (polish) what the page's lists reach: the drawer hugs it next frame (F.drawer_hug)
                local okd, err = xpcall(function () return mod.draw(ctx, dl, pg); end, debug.traceback);
                if (okd and K.measure and K.measure > pg.y) then F.measured[name] = math.floor(K.measure - pg.y + 4); end
                K.measure = nil; if (not okd and os.getenv('PGTRACE')) then io.stderr:write(tostring(err) .. '\n'); end
                if (not okd and name == 'Map') then   -- (fullui-map) the Map fails safe: the game's own map, a small banner
                    flog('page error: Map: ' .. tostring(err):gsub('\n', ' | '));
                    F.broken.map = true; ctx.pages.Map = nil;   -- (hardening) once is enough: off for the session (/fullui map on)
                    F.Page.finish(dl, pg);   -- (the frame's clip let go)
                    F.pop = nil; F.search = nil; pop_was = nil;
                    G.cmd('/map');
                    pcall(Toast.push, { kind = 'info', who = 'Map', text = 'Showing the game\'s map', ttl = 3 });
                    return;
                end
                if (not okd) then K.text(dl, pg.x + 12, pg.y + 12, 13, C.red, 'fullui: ' .. tostring(err):sub(1, 240)); F.fail('page_' .. name, err); end
            end
            F.Page.finish(dl, pg);
            local okh, act = xpcall(function () return mod.handle(ctx, pg); end, debug.traceback); if (not okh and os.getenv('PGTRACE')) then io.stderr:write('HANDLE ' .. tostring(act) .. '\n'); end
            if (not okh and name == 'Map') then   -- (hardening) its taps failed: the same as its drawing failing
                flog('page error: Map (handle): ' .. tostring(act):gsub('\n', ' | '));
                F.broken.map = true; ctx.pages.Map = nil;
                F.pop = nil; F.search = nil; pop_was = nil;
                G.cmd('/map');
                pcall(Toast.push, { kind = 'info', who = 'Map', text = 'Showing the game\'s map', ttl = 3 });
                return;
            end
            if (not okh) then act = pg.close and 'close' or (pg.back and 'menu') or nil; end
            if (act == 'menu') then F.open('Menu', ctx); F.search = nil; return; end
            local zo = K.zone('##fu_f_outside', 0, 0, W, H);
            if (act == 'close' or (K.hit(zo, 'tap', 0, 0, W, H) and not K.inside(zo.tap, x, y, pw, ph))) then F.pop = nil; F.search = nil; pop_was = nil; end
            return;
        end
    else
    local zh = K.zone('##fu_f_pophead', x, y, pw, hh);
    if (side) then   -- the drawer follows a drag right; a swipe right puts it away (anywhere on it: its body's zone below)
        if (zh.active and zh.moved and zh.axis == 'x') then x = x + math.max(0, zh.tx or 0); end
        if (zh.swipe == 'right' or (F.side_swipe and G.now() - F.side_swipe < 0.1)) then F.side_swipe = nil; F.pop = nil; F.search = nil; pop_was = nil; K.haptic('light'); return; end
    end
    -- (round 11) detents: the header follows a drag; up opens it large, down goes back to medium, down again closes
    if (zh.active and zh.moved and zh.axis == 'y') then y = y + math.max(-40, math.min(200, zh.ty or 0)); end
    if (side) then
    elseif (zh.swipe == 'up') then F.detent[name] = 'large'; K.haptic('light'); pop_was = name; return;
    elseif (zh.swipe == 'down') then
        if (F.detent[name] == 'large') then F.detent[name] = nil; K.haptic('light'); else F.pop = nil; F.search = nil; pop_was = nil; end
        return;
    end
    material(dl, x, y, pw, ph, side and 18 or K.R.sheet, 250);   -- (round 9) near-opaque: the picture's name plates never read through
    if (F.on_pop_body) then pcall(F.on_pop_body); end   -- (r17f: the previews mark where the panel's own drawing starts)
    local title = name;
    local pinned = F.pins['pop_' .. name] ~= nil;
    -- (round 17, step 2) iOS's own chrome: the header as a UIKit view (the system material, the title in the
    -- headline style, SF Symbol buttons, a pan to close) around a clear hole the drawn page shows through and takes
    -- the touches in; Layout -> iOS controls -> Panels off: the drawn header below
    if (F.nat('panels')) then
        local ev = Nat.take('pop');
        -- (r17f2, Onzozo: "the pinning is just kind of a flawed concept here") no pin in a page's header: Pin is in the hold
        -- menus and Layout only (a page pinned before keeps its chip, its hold menu says Unpin)
        Nat.panel('pop', x, y, pw, ph, title, { x, y + hh, pw, ph - hh }, 'xmark:close');
        for _, e in ipairs(ev) do
            if (e.kind == 'button' and e[1] == 'close') then F.pop = nil; F.search = nil; pop_was = nil; return; end
            if (e.kind == 'button' and e[1] == 'pin') then
                if (pinned) then F.pins['pop_' .. name] = nil; else F.pins['pop_' .. name] = { x = W - M - 120, y = H * 0.5 }; F.pop = nil; end
                F.save(ctx);
                return;
            end
            if (e.kind == 'drop') then
                local dx, dy = tonumber(e[1]) or 0, tonumber(e[2]) or 0;
                if ((side and dx > 60) or (not side and dy > 80)) then F.pop = nil; F.search = nil; pop_was = nil; K.haptic('light'); return; end
                if (not side and dy < -60) then F.detent[name] = 'large'; K.haptic('light'); end
            end
        end
        rects.nat_pop = { x, y, pw, hh };
    else
    -- the header: a grabber, the page's large title, the pin and the close
    if (side) then K.rect(dl, x + 4, y + ph * 0.5 - 22, 4, 44, K.alpha(C.grab, 90), 2);   -- (the side's grabber: its left edge)
    else K.grabber(dl, x + pw * 0.5, y + 6); end
    local tsz = slim and 13 or (side and 17 or (K.compact and 22 or 26));   -- (round 15: smaller titles everywhere)
    local bw = slim and 34 or 40;
    local hy = slim and 17 or (side and 19 or 30);
    if (slim) then K.text(dl, x + 14, K.vc(y + 2, hh - 2, tsz), tsz, C.label2, title, 'semibold');
    else K.text(dl, x + 16, y + hy - 14 + (28 - tsz) * 0.5, tsz, C.label, K.fit(title, tsz, pw - 32 - 2 * bw, 'bold'), 'bold'); end
    local cx = x + pw - 8 - bw * 0.5;
    local px = cx - bw;
    K.circle(dl, cx, y + hy, slim and 11 or (side and 12 or 14), C.fill);
    K.glyph(dl, 'xmark', cx, y + hy, slim and 13 or (side and 15 or 18), C.label2, 2);
    -- (r17f2) no pin glyph in the header (pinning: the hold menus and Layout)
    if (K.hit(zh, 'tap', cx - bw * 0.5, y, bw + 8, hh)) then F.pop = nil; F.search = nil; pop_was = nil; return; end
    end   -- (the drawn header)
    -- the tab bar at the foot: the five pages (a page with no tab, Targets / Magic..., highlights none)
    local sel = 0;
    for i, p in ipairs(POP_PAGES) do if (p == name) then sel = i; end end
    local badges = { 0, 0, Chat.unread[1] or 0, 0, 0 };
    local items = {};
    for i, p in ipairs(POP_PAGES) do items[i] = { p, TAB_GLYPH[p] }; end
    tab_h = slim and 0 or TAB_H;
    if (not slim) then
        local ty = y + ph - TAB_H;
        local zt = K.zone('##fu_f_tabbar', x, ty, pw, TAB_H);
        local tapped = K.tabbar(dl, zt, x + 8, ty, pw - 16, TAB_H, items, sel, badges);
        F.tab_rect = { x, ty, pw, TAB_H };
        if (side and zt.swipe == 'right') then F.pop = nil; F.search = nil; pop_was = nil; K.haptic('light'); return; end
        if (tapped) then F.open(POP_PAGES[tapped], ctx); F.search = nil; end
        ph = ph - TAB_H + 6;
    end
    end   -- (the old headers)
    local cy, chh = y + hh, ph - hh - 6;
    if (pg) then cy, chh = pg.y, pg.h; end   -- (the frame's body: under its tabs, above its action bar)
    -- the Menu's search: a field at the top (the iOS keyboard types into the chat line; nothing is sent)
    -- (step B, polish) the search only on the Menu's grid, not its own views (Mount, Emotes...)
    local menu_view = ctx.pages and ctx.pages.Menu and ctx.pages.Menu.view;
    if (name == 'Menu' and not menu_view and F.nat('search')) then
        -- (round 17, step 2) iOS's own search field (UISearchTextField: its clear button, the keyboard's Search key)
        for _, e in ipairs(Nat.take('menu_search')) do
            if (e.kind == 'text') then F.search = e[1] or ''; elseif (e.kind == 'focus' and e[1] == '1' and F.search == nil) then F.search = ''; end
        end
        Nat.search('menu_search', x + 8, cy + 2, pw - 16, 34, 'Search menus, items, key items, emotes', F.search or '', false);
        cy, chh = cy + 40, chh - 40;
    elseif (name == 'Menu' and not menu_view) then
        local zs = K.zone('##fu_f_search', x + 8, cy, pw - 16, 40);
        local q = F.search;
        K.rect(dl, x + 8, cy + 2, pw - 16, 34, C.fill, 10);
        K.glyph(dl, 'search', x + 24, cy + 19, 16, C.label2, 1.6);
        local hint = K.fit('Search menus, items, key items, emotes', 15, pw - 16 - 40);
        K.text(dl, x + 38, K.vc(cy + 2, 34, 15), 15, (q and q ~= '') and C.label or C.label2, (q and q ~= '') and q or hint);
        if (K.hit(zs, 'tap', x + 8, cy, pw - 16, 40) and ctx.compose) then F.search = ''; ctx.compose('/fullui find '); end
        cy, chh = cy + 40, chh - 40;
    end
    imgui.SetCursorScreenPos({ x + 4, cy });
    K.measure = cy;   -- (polish) the page's lists' reach: the drawer hugs it next frame (F.drawer_hug)
    local body_top = cy;
    if (imgui.BeginChild('##fu_f_popbody', { pw - 8, chh }, 0, 8 + 16 + 128)) then
        if (name == 'Menu' and F.search and F.search ~= '') then
            local z = K.zone('##fu_f_results', x + 4, cy, pw - 8, chh);
            local rows = search_rows(ctx, F.search);
            local secs = { { header = #rows .. ' found', rows = (#rows > 0) and rows or { { title = 'Nothing matches', title_col = C.label2 } } } };
            local r = K.list(dl, z, K.scroll('fu_find'), x + 4, cy, pw - 8, chh, secs, { top = -4 });   -- (r17f) the count's header clear of the search field
            if (r) then
                if (r.entry and ctx.pages.Menu.activate) then ctx.pages.Menu.activate(ctx, r.entry);
                elseif (r.cmd) then G.cmd(r.cmd);
                elseif (r.item) then F.open('Bags', ctx); end
                F.search = nil;
            end
        elseif (name == 'Status') then
            draw_status(ctx, dl, x + 4, cy, pw - 8, chh);   -- (round 11) the profile
        elseif (name == 'Party') then
            local z = K.zone('##fu_f_partypage', x + 4, cy, pw - 8, chh);
            local r = K.list(dl, z, K.scroll('fu_party'), x + 4, cy, pw - 8, chh, party_rows(ctx), { top = -6 });   -- (r17f: the first row clear of the title bar)
            if (r and r.trusts) then
                -- (r17f2 safety pass, Onzozo: "Party trusts error out") the Menu's "Not rebuilt yet" card (Close, Open Magic)
                -- (hotfix) Party > Trusts: the Magic page at its Trust group (Summon a set / Save as a set there), either preset
                F.open_trust_group(ctx);
            elseif (r and r.cmd and r.confirm and F.nat('alerts')) then
                -- (round 17, step 2) iOS's own alert: Cancel, and the action in red
                local who = r.confirm:match('^kick:(.*)$');
                local title = who and ('Remove ' .. who .. ' from the party?') or 'Leave the party?';
                local cmd_ = r.cmd;
                Nat.alert('party_' .. r.confirm, 'alert', title, nil, { { 'Cancel', 'cancel' }, { who and 'Remove' or 'Leave', 'destructive' } },
                    function (i) if (i == 2) then flog('sends ' .. cmd_); G.cmd(cmd_); end end);
            elseif (r and r.cmd and r.confirm) then
                -- a second tap within 3 s runs it
                if (F.leave_armed and F.leave_armed.key == r.confirm and G.now() < F.leave_armed.t) then
                    F.leave_armed = nil; flog('sends ' .. r.cmd); G.cmd(r.cmd);
                else F.leave_armed = { key = r.confirm, t = G.now() + 3 }; end
            elseif (r and r.cmd) then
                flog('sends ' .. r.cmd); G.cmd(r.cmd); F.pop = nil;
            elseif (r and r.member and r.member.tidx and r.member.tidx > 0) then
                G.set_target(r.member.tidx);
                F.pop = nil;
            end
        else
            local mod = ctx.pages and ctx.pages[name];
            if (mod and mod.draw) then
                ctx.peek = false;
                local ok, err = xpcall(mod.draw, debug.traceback, ctx, pw - 8, chh);
                if (not ok) then
                    -- (r17f1b) every page error in fullui.log, whole, with its stack (the red line was cut at 100 characters,
                    -- so the phone's Map error could not be read); once per message
                    local msg = tostring(err);
                    F.page_errs = F.page_errs or {};
                    if (not F.page_errs[name .. msg]) then F.page_errs[name .. msg] = true; flog('page error: ' .. tostring(name) .. ': ' .. msg:gsub('\n', ' | ')); end
                    if (name == 'Map') then
                        -- (r17f1b) the Map fails safe: the game's own map, a small banner, never a red line
                        F.broken.map = true; ctx.pages.Map = nil;   -- (hardening) off for the session
                        F.pop = nil; F.search = nil;
                        G.cmd('/map');   -- (r17g) the current area's map, never the game's list of maps
                        pcall(Toast.push, { kind = 'info', who = 'Map', text = 'Showing the game\'s map', ttl = 3 });
                        flog('map: page failed: the game\'s map instead');
                    else
                        K.text(dl, x + 12, cy + 12, 13, C.red, 'fullui: ' .. msg:match('^[^\n]*'):gsub('^.*/libs/', ''):sub(1, 100));
                    end
                end
            end
        end
    end
    imgui.EndChild();
    if (K.measure and K.measure > body_top) then F.measured[name] = math.floor(K.measure - body_top + 4); end
    K.measure = nil;
    -- (round 15) the slim Equipment drawer's slot bubble: a compact popover beside the drawer (left of it where
    -- the picture has room, else under it), its tail to the slot's cell
    local bub = slim and eq_bubble_rect(ctx, x, y, pw, ph, hh) or nil;
    if (bub) then
        local okb, err = pcall(eqm.draw_bubble, ctx, dl, bub[1], bub[2], bub[3], bub[4], bub[5]);
        if (not okb) then F.fail('equip', err); end
    end
    if (pg) then
        F.Page.finish(dl, pg);
        local modp = ctx.pages and ctx.pages[name];
        if (modp and modp.on_page and (pg.tab or pg.action)) then pcall(modp.on_page, ctx, pg); end   -- (v1 + spec: the frame's tab / action to the page)
    end
    if (pg) then if (pg.close) then F.pop = nil; F.search = nil; pop_was = nil; return; end end
    local zo = K.zone('##fu_f_outside', 0, 0, W, H);
    if (K.hit(zo, 'tap', 0, 0, W, H) and not K.inside(zo.tap, x, y, pw, ph + tab_h) and not (bub and K.inside(zo.tap, bub[1], bub[2], bub[3], bub[4]))) then
        -- a tap off the bubble closes the bubble first, then the drawer
        if (bub) then eqm.sel = nil; else F.pop = nil; F.search = nil; end
    end
end

--[[ (round 11) The fight menu as a remaster would: not a sheet but a small menu that grows out of the target plate
     (iOS's context menu: a glass card, a row each with its picture, the plate still in sight above it), the
     game's own menu last and quiet. With no plate (yourself, nothing targeted) it comes up at the trailing side
     above the foot. A tap outside closes it. --]]
local ACT_ROW, ACT_GAME = 48, 40;
local function act_rows(ctx)
    local mod = ctx.pages and ctx.pages.Actions;
    if (mod == nil or mod.rows == nil) then return {}, nil; end
    local ok, rows = pcall(mod.rows, ctx);
    if (not ok or type(rows) ~= 'table') then return {}, nil; end
    local main, game = {}, nil;
    for _, r in ipairs(rows) do if (r.game) then game = r; else main[#main + 1] = r; end end
    return main, game;
end
local function actions_rect(ctx)
    local main, game = act_rows(ctx);
    local pw = math.floor(math.min(W - 2 * M, K.compact and 264 or 284));
    local cols = 1;
    local function height() return 8 + math.ceil(#main / cols) * ACT_ROW + (game and (9 + ACT_GAME) or 0) + 6; end
    local ph = height();
    local pr = F.plate_rect;
    local floor0 = (F.land and F.pad_top < H) and F.pad_top - 8 or H - M;
    if (pr and pr[2] + pr[4] + 12 + ph > floor0 and W >= 2 * pw * 0.8 + 2 * M) then   -- (turned, short: two columns)
        cols = 2; pw = math.floor(math.min(W - 2 * M, 2 * pw * 0.82)); ph = height();
    end
    local x, y, up;
    local floor_ = (F.land and F.pad_top < H) and F.pad_top - 8 or H - M;
    local function place()
        if (pr) then
            x = math.floor(pr[1] + (pr[3] - pw) * 0.5);
            y = pr[2] + pr[4] + 12;
        else
            x = F.cfg.left and M or (W - M - pw);
            y = math.floor((F.pad_top < H and F.pad_top or H) - 60 - ph);
            up = true;
        end
        x = math.max(M, math.min(W - M - pw, x));
        if (y + ph > floor_) then y = math.max(TOP, floor_ - ph); end
    end
    place();
    -- (hot-island) above the safe top (the keyboard up, the cover): two columns where the width has room, never over
    -- the status bar
    if (y < TOP and cols == 1 and W >= 2 * pw * 0.8 + 2 * M) then cols = 2; pw = math.floor(math.min(W - 2 * M, 2 * pw * 0.82)); ph = height(); place(); end
    y = math.max(y, TOP);
    F.act_cols = cols;
    -- (hot-island) iOS's status corner (F.keepout): the card below it or beside it, as every sheet
    if (F.Page and F.Page.clear_of) then x, y, pw, ph = F.Page.clear_of(x, y, pw, ph, F.keepout, { M, TOP, W - M, floor_ }); end
    return x, y, pw, ph, main, game, up;
end
F.actions_rect = actions_rect;

local function draw_actions_pop(ctx, dl)
    local x, y, pw, ph, main, game, up = actions_rect(ctx);
    hit_screen();
    if (pop_was ~= 'Actions') then K.spring_set('fu_actpop', 0); end
    pop_was = 'Actions';
    local a = K.spring('fu_actpop', 1, 0.28, 0.74);
    K.rect(dl, 0, 0, W, H, K.alpha(C.shade, math.floor(60 * math.min(1, a))), 0);
    -- it grows from the plate's middle (from the foot when there is none)
    local k = 0.86 + 0.14 * a;
    local ox = x + pw * 0.5;
    local oy = up and (y + ph) or y;
    local function sx(v) return ox + (v - ox) * k; end
    local function sy(v) return oy + (v - oy) * k; end
    local cx, cy, cw, chh = sx(x), sy(y), pw * k, ph * k;
    K.surface(dl, cx, cy, cw, chh, 14, math.floor(244 * math.min(1, a)), 3);
    if (F.plate_rect and not up) then   -- the little arrow up to the plate
        local tx = math.max(cx + 24, math.min(cx + cw - 24, F.plate_rect[1] + F.plate_rect[3] * 0.5));
        dl:AddTriangleFilled({ tx - 9, cy + 1 }, { tx + 9, cy + 1 }, { tx, cy - 8 }, K.alpha(C.elevated, math.floor(244 * math.min(1, a))));
    end
    if (a < 0.6) then return; end
    local chosen;
    imgui.SetCursorScreenPos({ x, y });
    if (imgui.BeginChild('##fu_f_actbody', { pw, ph }, 0, 8 + 16 + 128)) then
    local z = K.zone('##fu_f_actpop', x, y, pw, ph);
    local ry = y + 8;
    local cols = F.act_cols or 1;
    local cw = pw / cols;
    local y_top = ry;
    for i, r in ipairs(main) do
        local col_ = (i - 1) % cols;
        local x_save, pw_save = x, pw;
        x, pw = x_save + col_ * cw, cw;
        ry = y_top + math.floor((i - 1) / cols) * ACT_ROW;
        local pressed = K.hit(z, 'press', x, ry, pw, ACT_ROW);
        if (pressed) then K.rect(dl, x + 6, ry, pw - 12, ACT_ROW, K.alpha(C.press_hi, 26), 10); end
        local isz = 30;
        local ix, iy = x + 14, ry + (ACT_ROW - isz) * 0.5;
        local drawn = false;
        if (Art and r.art and Art.action(r.art[1], r.art[2]) ~= nil) then drawn = Art.tile(dl, r.art[1], r.art[2], ix, iy, isz); end
        if (not drawn) then
            K.rect(dl, ix, iy, isz, isz, r.icon_bg or C.tint, 8);
            K.glyph(dl, r.icon or 'dot', ix + isz * 0.5, iy + isz * 0.5, isz * 0.66, K.on(r.icon_bg or C.tint), 1.8);
        end
        local tcol = (r.title == 'Disengage') and C.red or C.label;
        local tx = ix + isz + 12;
        local subw = r.sub and math.min(K.tw(r.sub, 13), pw * 0.4) or 0;
        K.text(dl, tx, K.vc(ry, ACT_ROW, 16), 16, tcol, K.fit(r.title, 16, x + pw - 16 - subw - 8 - tx), 'semibold');
        if (r.sub) then K.text_r(dl, x + pw - 16, K.vc(ry, ACT_ROW, 13), 13, C.label2, K.fit(r.sub, 13, subw)); end
        if (r.page) then K.glyph(dl, 'chevron_r', x + pw - 14, ry + ACT_ROW * 0.5, 18, C.label3, 1.8); end
        if (i + cols <= #main) then K.hairline(dl, tx, ry + ACT_ROW, x + pw - 10, C.sep); end
        if (K.hit(z, 'tap', x, ry, pw, ACT_ROW)) then chosen = r; end
        x, pw = x_save, pw_save;
    end
    ry = y_top + math.ceil(#main / cols) * ACT_ROW;
    if (game) then
        K.rect(dl, x, ry + 2, pw, 5, K.alpha(C.shade, 70), 0);   -- (iOS's thick separator between a menu's groups)
        ry = ry + 9;
        local pressed = K.hit(z, 'press', x, ry, pw, ACT_GAME);
        if (pressed) then K.rect(dl, x + 6, ry, pw - 12, ACT_GAME, K.alpha(C.press_hi, 22), 10); end
        K.glyph(dl, 'list', x + 14 + 15, ry + ACT_GAME * 0.5, 18, C.label2, 1.6);
        K.text(dl, x + 56, K.vc(ry, ACT_GAME, 14), 14, C.label2, 'Game menu');
        if (K.hit(z, 'tap', x, ry, pw, ACT_GAME)) then chosen = game; end
    end
    end
    imgui.EndChild();
    if (chosen) then
        K.haptic(chosen.cmd and 'medium' or 'light');
        F.pop = nil; pop_was = nil;
        local mod = ctx.pages and ctx.pages.Actions;
        if (mod and mod.activate) then
            local ok, err = pcall(mod.activate, ctx, chosen);
            if (not ok) then flog('actions: ' .. tostring(err)); end
        end
        return;
    end
    local zo = K.zone('##fu_f_actout', 0, 0, W, H);
    if (K.hit(zo, 'tap', 0, 0, W, H) and not K.inside(zo.tap, x, y, pw, ph)) then F.pop = nil; pop_was = nil; end
end

-- a pinned popover: a compact chip (its title and a count) that opens it
local function draw_pinned_pops(ctx, dl)
    local pins_now = {};
    F.pin_rects = pins_now;   -- (r17f: the thumb chips keep off them, next frame)
    for _, name in ipairs(POP_ALL) do
        local id = 'pop_' .. name;
        if (F.pins[id] and F.pop ~= name) then
            local label = name;
            if (name == 'Bags') then
                local b = G.bags()[1];
                if (b) then label = ('Bags %d/%d'):format(b.count, b.max); end
            elseif (name == 'Chat') then label = 'Chat' .. (((Chat.unread[1] or 0) > 0) and (' ' .. Chat.unread[1]) or '');
            elseif (name == 'Targets') then label = 'Targets ' .. #G.mobs(30); end
            local cw, chh = K.tw(label, 13, 'semibold') + 40, 32;
            local x, y = place(id, W - M - cw, H * 0.5, cw, chh);
            local z = K.zone('##fu_f_' .. id, x, y - 4, cw, chh + 8);   -- (its touch 40 tall)
            hit(x, y - 4, cw, chh + 8);
            pins_now[#pins_now + 1] = { x, y - 4, cw, chh + 8 };
            local busy = handle(z, id, x, y, cw, chh);
            material(dl, x, y, cw, chh, 16, 214);
            K.glyph(dl, 'pin', x + 14, y + 16, 12, C.tint, 1.5);
            K.text(dl, x + 26, K.vc(y, chh, 13), 13, C.label, label, 'semibold');
            if (not busy and K.hit(z, 'tap', x, y - 4, cw, chh + 8)) then F.open(name, ctx); end
        end
    end
end

-------------------------------------------------------------------------------- the long press menu

local function draw_menu(ctx, dl)
    local id = menu.id;
    local mw, rh = 150, 44;
    local items = { F.pins[id] and 'Unpin' or 'Pin', 'Move' };   -- a pinned element's says Unpin
    -- (round 17, step 2) iOS's own menu (UIMenu) from the element held, iOS placing it (Layout -> iOS controls -> Menus)
    if (F.nat('menus')) then
        local r = rects[id] or { menu.x - 20, menu.y - 20, 40, 40 };
        local held = menu;
        if (not Nat.is_up('hud_' .. id)) then
            Nat.menu('hud_' .. id, r[1], r[2], r[3], r[4], '', { { items[1], F.pins[id] and 'pin.slash' or 'pin', '' }, { 'Move', 'arrow.up.and.down.and.arrow.left.and.right', '' } },
                function (i)
                    if (menu == held) then menu = nil; end
                    local rr = rects[id];
                    if (i == 1 and F.pins[id]) then F.pins[id] = nil;
                    elseif (i == 1) then F.pins[id] = { x = rr and rr[1] or M, y = rr and rr[2] or TOP };
                    elseif (i == 2) then
                        if (not F.pins[id]) then F.pins[id] = { x = rr and rr[1] or M, y = rr and rr[2] or TOP }; end
                        moving = id;
                    end
                    if (i) then F.save(ctx); end
                end);
        end
        return;
    end
    hit_screen();   -- (its catcher's zone made last: round 10)
    local mh = #items * rh;
    -- (round 5) anchored to the element held: beside it (on its inner side), its top level with the
    -- element's, a caret pointing at it, the element outlined; else where the finger was
    local r = rects[id];
    local x, y = menu.x, menu.y;
    local caret;
    if (r) then
        local right_side = r[1] + r[3] * 0.5 > W * 0.5;
        x = right_side and (r[1] - 10 - mw) or (r[1] + r[3] + 10);
        if (x < M or x + mw > W - M) then   -- no room beside it: under (or over) it
            x = math.max(M, math.min(W - M - mw, r[1] + r[3] * 0.5 - mw * 0.5));
            y = (r[2] + r[4] + 10 + mh <= H - M) and (r[2] + r[4] + 10) or (r[2] - 10 - mh);
            caret = (y > r[2]) and { 'up', x + mw * 0.5, y } or { 'down', x + mw * 0.5, y + mh };
        else
            y = math.max(TOP, math.min(H - M - mh, r[2]));
            caret = right_side and { 'right', x + mw, y + 22 } or { 'left', x, y + 22 };
        end
        dl:AddRect({ r[1] - 3, r[2] - 3 }, { r[1] + r[3] + 3, r[2] + r[4] + 3 }, C.tint, 13, 0, 2);
    end
    y = math.max(TOP, math.min(y, H - M - mh));
    material(dl, x, y, mw, mh, 13, 245);
    if (caret) then   -- a small triangle of the menu's material toward the element
        local k, cx, cy = 8, caret[2], caret[3];
        local col = K.alpha(C.grouped, 245);
        local pts;
        if (caret[1] == 'right') then pts = { { cx, cy - k }, { cx + k, cy }, { cx, cy + k } };
        elseif (caret[1] == 'left') then pts = { { cx, cy - k }, { cx - k, cy }, { cx, cy + k } };
        elseif (caret[1] == 'up') then pts = { { cx - k, cy }, { cx, cy - k }, { cx + k, cy } };
        else pts = { { cx - k, cy }, { cx, cy + k }, { cx + k, cy } }; end
        if (dl.AddTriangleFilled) then dl:AddTriangleFilled(pts[1], pts[2], pts[3], col); end
    end
    local z = K.zone('##fu_f_menu', x, y, mw, mh);
    for i, it in ipairs(items) do
        local ry = y + (i - 1) * rh;
        if (i > 1) then K.hairline(dl, x, ry, x + mw, C.sep); end
        if (K.hit(z, 'press', x, ry, mw, rh)) then K.rect(dl, x, ry, mw, rh, C.fill, 0); end
        K.text(dl, x + 16, K.vc(ry, rh, 16), 16, C.label, it);
        K.glyph(dl, (it == 'Move') and 'sliders' or 'pin', x + mw - 22, ry + rh * 0.5, 16, C.label, 1.6);
        if (K.hit(z, 'tap', x, ry, mw, rh)) then
            local r = rects[id];
            if (it == 'Pin') then F.pins[id] = { x = r and r[1] or M, y = r and r[2] or TOP };
            elseif (it == 'Unpin') then F.pins[id] = nil;
            else
                if (not F.pins[id]) then F.pins[id] = { x = r and r[1] or M, y = r and r[2] or TOP }; end
                moving = id;
            end
            F.save(ctx);
            menu = nil;
            return;
        end
    end
    local zo = K.zone('##fu_f_menu_out', 0, 0, W, H);
    if (K.hit(zo, 'tap', 0, 0, W, H) and not K.inside(zo.tap, x, y, mw, mh)) then menu = nil; end
end

-- while moving: the guides it snaps to
local function draw_guides(dl)
    local r = rects[moving];
    if (r == nil) then return; end
    dl:AddLine({ M, TOP }, { M, H - M }, K.fade(C.tint, 0.6), 1);
    dl:AddLine({ W - M, TOP }, { W - M, H - M }, K.fade(C.tint, 0.6), 1);
    dl:AddRect({ W * 0.3, H * 0.3 }, { W * 0.7, H * 0.7 }, K.fade(C.red, 0.35), 12, 0, 1);
    K.text_c(dl, W * 0.3, H * 0.5 - 7, W * 0.4, 12, K.fade(C.red, 0.7), 'kept clear');
    dl:AddRect({ r[1] - 2, r[2] - 2 }, { r[1] + r[3] + 2, r[2] + r[4] + 2 }, C.tint, 12, 0, 2);
end

-------------------------------------------------------------------------------- the job's page, the toast

-- (round 5) the job's page: a compact panel at the thumb's side, above the context cluster, as wide as the
-- band's columns at ~46 pt tiles. xi_band lays its page out to the size it is given (three rows, four
-- columns and its worn-gear block) and cannot be drawn narrower without changing it, so its page is laid
-- out at JOB_S's inverse of the panel's size and drawn scaled down into it (gui.cpp, xi.panel.float_page's
-- fifth argument); its fingers are scaled back the same way. Its left edge stays right of the picture's
-- middle (the character): cover 220 pt wide, inner 300; 166 tall (three rows of ~45 pt).
local JOB_S = 0.8;
F.JOB_S = JOB_S;
local function job_rect()
    local w = K.compact and 250 or 300;   -- (round 8: the cover's 250 keeps a 5-across band's tiles at 44 pt and more)
    local h = 166;
    local x = F.cfg.left and M or (W - M - w);
    local y = (H - 22) - 44 - 8 - h;
    if (F.land) then   -- (round 10) turned: between the pad's discs, on the strip
        w = math.min(w, F.gap[2] - F.gap[1] - 16);
        x, y = math.floor(F.gap[1] + (F.gap[2] - F.gap[1] - w) * 0.5), H - 34 - h;
    end
    if (F.pins.job and F.pins.job.x) then x, y = place('job', x, y, w, h); end
    return x, y, w, h;
end

-- (hotfix fix2, Onzozo: "NO action bar visible anywhere") under the Curated preset the tray is up by default wherever the
-- player can act (the Mog House too): the bottom bar's star puts it away and back (cfg.bar_tray, saved)
function F.tray_default() return F.side_on ~= nil and F.side_on(); end   -- (fix2: no star; the tray is simply up)
local function job_shown(sit)
    if (sit == 'talk' or sit == 'lifted' or sit == 'event' or F.pop) then return false; end
    return (sit == 'engaged') or F.job_up or F.pins.job ~= nil or trusts_on() or F.tray_default();
end

-- the page itself (before the rest: the right-hand stack keeps above it)
F.dock_full = false;   -- (round 10) swiped up from the dock: the band's own full page in its place
local function dock_rect()
    local dh = Dock.height(K.compact);
    local x, w = M, W - 2 * M;
    local y = (H - 22) - 44 - 8 - dh;
    if (#(F.acts or {}) == 0) then y = H - 14 - dh; end   -- (round 11) no context buttons under it: the dock on the foot
    if (F.land) then
        w = math.min(F.gap[2] - F.gap[1] - 16, 560);
        x, y = math.floor(F.gap[1] + (F.gap[2] - F.gap[1] - w) * 0.5), math.min(H - 34, (F.strip_top or H) - 6) - dh;   -- (round 11: clear of the strip)
    else
        w = math.min(w, 620); x = math.floor((W - w) * 0.5);
    end
    return x, y, w, dh;
end
-- (round 14) the drawer model: the band as iOS's emoji keyboard (xi_ui_dock D.draw_board) in the dock's and the
-- deck's place: one row, or swiped up its sections across; on the pad's drawer (H is its top) or over the home
-- capsule; pinned it stays up (cfg.band_pin)
F.band_full = false;
-- (round 15) the home capsule's place: on the clusters' top edge while the pad's drawer is open (between them, never
-- over the character), else over the home indicator
local HOME_W, HOME_H = 132, 36;
local function home_rect()
    local dr = F.drawer;
    local HOME_H = (F.Bar and F.Bar.on(F.cfg)) and F.Bar.H or HOME_H;   -- (hotfix bar) Curated's bar is a little taller
    local x = math.floor((W - HOME_W) * 0.5);
    local y = (dr and dr.open) and (H - HOME_H + 4) or (H - HOME_H - 6);
    if (not (dr and dr.open)) then y = F.keep_foot(y + HOME_H, x - 80, x + HOME_W + 80) - HOME_H; end   -- (fixes 12-11b) over the game's chat window, with the Rest pill beside it
    return x, y, HOME_W, HOME_H;
end
F.home_rect_of = home_rect;
-- (round 15) the band's labels: a setting (Layout: Names under actions) for the expanded band and the row; the row over
-- the pad's clusters is icons only
local function band_labels()
    -- (r17r) Names on tiles (Layout), on by default, in every form of the band: the expanded tray, the row, the row over
    -- the pad's clusters (Onzozo's four axe weapon skills looked the same there)
    return F.cfg.tile_names ~= false;
end
F.band_labels = band_labels;
-- (hud review) upright, the open tray above the side pair: only as many rows as fit under the buffs; the rest are on its
-- next page. (Two at least)
function F.board_cap()
    if (F.land or not (F.band_full and F.side_on and F.side_on() and F.Side)) then return nil; end
    local _, ptop = F.side_corner(); ptop = math.min(ptop, H + 4);
    local top = TOP + 60;
    for _, id in ipairs({ 'vitals', 'buffs' }) do
        local r = rects[id] or (F.mem_rects or {})[id];
        if (r and r[2] < H * 0.5) then top = math.max(top, r[2] + r[4] + 6); end
    end
    local _, _, ch = Dock.board_geo(K.compact, false, band_labels());
    return math.max(2, math.floor((ptop - 8 - top - Dock.BOARD_CHROME) / ch));
end
local function board_rect(ctx)
    local land = F.land;
    Dock.rows_cap = F.board_cap();
    local bh = Dock.board_height(K.compact, F.band_full, land, band_labels());
    local w = land and math.min(W - 2 * M, 640) or (W - 2 * M);
    -- (r17f) the one row as wide as its actions, centred, growing outward to the full width (then it scrolls)
    if (not F.band_full and ctx and Dock.row_width) then
        local okw, rw = pcall(Dock.row_width, ctx, K.compact, land, band_labels());
        if (okw and rw) then w = math.min(w, rw); end
    end
    local x = math.floor((W - w) * 0.5);
    local _, hy = home_rect();
    local y = hy - 6 - bh;   -- (directly over the capsule: over the clusters while the drawer is open)
    -- (fix2) the side pair's corner is its own: the tray centred where it fits, else left of the pair, narrower if need be
    if (F.side_on and F.side_on() and F.Side and not F.band_full) then
        local reserve = 2 * F.Side.D + F.Side.GAP + 8;
        local right = W - M - reserve;
        if (x + w > right) then x = math.max(M, right - w); w = math.min(w, right - x); end
        y = math.min(H - 12, (F.drawer and F.drawer.open) and (H - 4) or (H - 12)) - bh;
        local y0 = y;
        y = F.keep_foot(y + bh, x, x + w) - bh;   -- (over the game's chat window, as the capsule was)
        if (y < y0 - 40 and F.game_keep) then   -- (lifted far: beside the game's chat window on the foot instead, when there is room)
            local x0 = x;
            for _, k in ipairs(F.game_keep) do if (k[2] < y0 + bh and k[2] + k[4] > y0 and k[1] < W * 0.5) then x0 = math.max(x0, k[1] + k[3] + 8); end end
            if (right - x0 >= 140) then
                local nw = math.min(w, right - x0);
                local nx = math.floor(x0 + (right - x0 - nw) * 0.5);
                if (F.keep_foot(y0 + bh, nx, nx + nw) >= y0 + bh - 0.5) then x, w, y = nx, nw, y0; end
            end
            if (y < y0 - 40 and y < H * 0.75) then F.board_no_room = true; end   -- (no room on the foot: it waits for the chat window)
        end
    end
    if (F.band_full and not land) then y = math.max(TOP + 60, y); end
    -- (hud review) the open tray keeps clear of the side pair too: beside it where it fits, else its foot above the pair.
    -- Kraken and Game never move for it (Onzozo: "always in the same bottom-right spot")
    if (F.band_full and F.side_on and F.side_on() and F.Side) then
        local pl, ptop = F.side_corner();
        pl = pl - 8;
        if (land) then if (y + bh > ptop - 8) then w = math.min(w, pl - M); x = math.min(x, pl - w); end
        elseif (x + w > pl) then
            y = math.min(y, ptop - 8 - bh);
            if (y < TOP + 60) then bh = math.max(120, bh - (TOP + 60 - y)); y = TOP + 60; end
        end
    end
    -- (hot-stacks D, Onzozo: "tray + bottom bar + pad stack up and eat the lower 55%") turned with the pad drawer open: the
    -- tray at the bottom centre BETWEEN the pad halves (the drawer's middle is the picture's and the layer's), not
    -- stacked above the drawer; as wide as the gap, its actions scrolling. Placement only
    local px, py, pw = F.pad_gap_slot(bh);
    if (px and not F.band_full) then x, y, w = px, py, math.min(w, pw); x = math.floor(px + (pw - w) * 0.5); end
    -- (r17f petbar) the pet bar (xi_ui_petbar): beside the row, the two centred together, else a row above it
    if (F.PetBar) then
        F.PetBar.want = nil;
        if (not F.band_full and F.feature('petbar')) then
            local okp, nx = pcall(F.PetBar.place, ctx, x, y, w, bh, { W = W, M = M, land = land, labels = band_labels(), left = F.cfg.left, cap = 640, Dock = Dock });
            if (okp and nx) then x = nx; else F.PetBar.want = nil; end
        end
    end
    return x, y, w, bh;
end
F.board_rect = board_rect;
local function draw_board(ctx, dl, sit)
    local want = (sit == 'engaged') or F.job_up or F.cfg.band_pin == true or trusts_on() or F.tray_default();
    local show = (sit ~= 'talk' and sit ~= 'lifted' and sit ~= 'event' and not F.pop) and want;
    if (xi and xi.panel and xi.panel.float_page) then pcall(xi.panel.float_page); end
    if (show and F.band_yields()) then show = false; end   -- (hotfix) on the game-menu cluster's place: the bar waits
    if (show and F.pad_low_band and not F.cfg.band_pin and F.pad_gap_slot(10) == nil) then show = false; end   -- (fix2, the phone gate) turned with the pad open: the pad is the controls (the drawer's middle is the stick's, the picture's middle the fight's)
    -- (fix2, blips) wanted but made to wait (a window, the cluster): held through a short one; a page of ours drawn in
    -- its place, or the player putting it away, hides it at once
    if (want and not show and F.pop == nil) then show = not F.hold('tray', true, F.gm_front ~= nil);
    elseif (show) then F.hold('tray', false); else F.holds.tray = nil; end
    if (not show) then F.band_full = false; if (F.PetBar) then F.PetBar.rect = nil; end return nil; end   -- (r17f petbar)
    Dock.land = F.land;
    Dock.board.pinned = F.cfg.band_pin == true;
    Dock.flog = function (s) flog(s); end
    Dock.on_change = function () F.save(ctx); end
    F.board_no_room = nil;
    local x, y, w, h = board_rect(ctx);
    if (F.board_no_room) then F.band_full = false; if (F.PetBar) then F.PetBar.rect = nil; end return nil; end   -- (fix2) never lifted to the picture's middle
    rects.job = { x, y, w, h };
    hit(x, y, w, h);
    Dock.burst = F.burst;
    local okb, r = pcall(Dock.draw_board, ctx, dl, x, y, w, h, F.band_full, band_labels());
    if (not okb) then F.fail('dock', r); F.band_full = false;
    elseif (r == 'expand') then F.band_full = true; K.haptic('light');
    elseif (r == 'collapse') then F.band_full = false; Dock.board.edit = false; K.haptic('light');
    elseif (r == 'pin') then F.cfg.band_pin = not (F.cfg.band_pin == true); K.haptic('light'); flog('band ' .. (F.cfg.band_pin and 'pinned' or 'unpinned')); F.save(ctx); end
    -- (r17f petbar) the pet's capsule; the stacks and the follow chips keep clear of the two together
    local pr = F.PetBar and F.PetBar.want;
    if (F.PetBar) then F.PetBar.rect = pr; end
    if (pr and not F.band_full) then
        local okp, perr = pcall(F.PetBar.draw, ctx, dl, { Dock = Dock, land = F.land, labels = band_labels(), W = W, H = H, M = M, left = F.cfg.left, hit = hit });
        if (not okp) then F.fail('petbar', perr); F.PetBar.rect = nil;
        else
            local x0, y0 = math.min(x, pr[1]), math.min(y, pr[2]);
            local x1, y1 = math.max(x + w, pr[1] + pr[3]), math.max(y + h, pr[2] + pr[4]);
            return { x0, y0, x1 - x0, y1 - y0, dock = true, board = true };
        end
    elseif (F.PetBar) then F.PetBar.rect = nil; end
    return { x, y, w, h, dock = true, board = true };
end

local function draw_job(ctx, dl, sit)
    if (F.drawer and Dock and Dock.draw_board and F.feature('dock')) then return draw_board(ctx, dl, sit); end
    local show = job_shown(sit);
    local ok = xi and xi.panel and xi.panel.float_page;
    if (show and Dock and F.feature('dock') and not F.dock_full) then
        if (ok) then pcall(xi.panel.float_page); end
        local x, y, w, h = dock_rect();
        rects.job = { x, y, w, h };
        hit(x, y, w, h);
        Dock.flog = function (s) flog(s); end
        Dock.on_change = function () F.save(ctx); end
        local okd2, r = pcall(Dock.draw, ctx, dl, x, y, w - 54, h);   -- (round 11) "more" at its trailing end
        if (not okd2) then F.fail('dock', r);   -- (round 12: logged; 3 and the job's page is back in its place)
        elseif (r == 'full') then F.dock_full = true; end
        if (F.pop == nil) then more_button(ctx, dl, '##fu_f_dockmore', x + w - 23, y + h * 0.5 + 4); end
        return { x, y, w, h, dock = true };
    end
    -- (round 13) swiped up from the dock: the command deck, the dock's own look for every action (not the band's grid)
    if (show and Dock and Dock.draw_deck and F.feature('dock') and F.dock_full) then
        if (ok) then pcall(xi.panel.float_page); end
        local x, y, w, dh = dock_rect();
        local foot = y + dh;
        local h = Dock.deck_height(ctx, w, K.compact, F.land and math.floor(H * 0.5) or (foot - (TOP + 150)));   -- (clear of the plate and the buffs)
        y = foot - h;
        rects.job = { x, y, w, h };
        hit(x, y, w, h);
        Dock.flog = function (s) flog(s); end
        Dock.on_change = function () F.save(ctx); end
        local okd3, r = pcall(Dock.draw_deck, ctx, dl, x, y, w, h);
        if (not okd3) then F.fail('dock', r); F.dock_full = false;
        elseif (r == 'close') then F.dock_full = false; K.haptic('light'); end
        return { x, y, w, h, dock = true, deck = true };
    end
    if (show) then
        local x, y, w, h = job_rect();
        if (ok) then pcall(xi.panel.float_page, x, y, w, h, JOB_S); end
        rects.job = { x, y, w, h };
        return { x, y, w, h };
    elseif (ok) then pcall(xi.panel.float_page); end
    return nil;
end

-- its handle: a small grabber on the panel's top while it is up, else at the foot's middle (its touch 96 x 44,
-- less where the context cluster is beside it)
local function draw_job_handle(ctx, dl, sit, jr)
    if (sit == 'talk' or sit == 'lifted' or sit == 'event' or F.pop) then F.rest_rect = nil; F.exp_rect, F.exp_pop_rect = nil, nil; return; end
    local show = jr ~= nil;
    local hx, gy, tx, ty, th;
    if (show) then
        hx, gy = jr[1] + jr[3] * 0.5, jr[2] - 10;
        tx, ty, th = hx - 48, jr[2] - 40, 40;
    else
        hx, gy = W * 0.5, H - 12;
        tx, ty, th = hx - 48, H - 44, 44;
        if (F.land and F.strip_top) then gy, ty = F.strip_top - 14, F.strip_top - 46; end   -- (round 11) turned: above the Type / Utility strip
        local c = F.cluster_rect;
        if (c and c[1] < tx + 96 and c[1] + c[3] > tx) then
            -- the cluster across the middle: the handle beside it, on its outer side, its full 44
            if (not F.cfg.left and c[1] - 8 - 96 >= M) then tx = c[1] - 8 - 96; hx = tx + 48;
            elseif (F.cfg.left and c[1] + c[3] + 8 + 96 <= W - M) then tx = c[1] + c[3] + 8; hx = tx + 48;
            else ty, th = c[2] + c[4], H - (c[2] + c[4]); end
        end
    end
    local z = K.zone('##fu_f_jobhandle', tx, ty, 96, th);
    hit(tx, ty, 96, th);
    if (not show or G.my_status() == 1) then F.draw_rest(ctx, dl, tx, ty, math.min(th, 44), tx, F.cluster_rect, tx + 96); else F.rest_rect = nil; end   -- (r17n2) Rest beside the handle; (r17q) engaged: Disengage there
    local busy = handle(z, 'job', tx, ty, 96, th);
    K.rect(dl, hx - 20, gy, 40, 5, K.alpha(C.grab, show and 150 or 110), 2.5);
    F.job_handle_rect = { tx, ty, 96, th };
    F.draw_expbar_at(dl, hx - 40, gy - 9, 80, z, tx, ty, 96, th, nil);   -- (r17p) the EXP bar above the grabber
    if (not busy and (K.hit(z, 'tap', tx, ty, 96, th) or (z.swipe == 'up' and not show) or (z.swipe == 'down' and show))) then
        if (F.dock_full and show) then F.dock_full = false;   -- (round 10) the full page back to the dock
        else
            F.job_up = not show;
            if (show and trusts_on()) then set_trusts(false); end
        end   -- (put away: the Trusts view goes with it)
    end
    pin_mark(dl, 'job', hx + 30, gy + 2);
end

-------------------------------------------------------------------------------- (round 14) the drawer model

-- touch.c layout_drawer (Onzozo, 7 Dec): the picture whole in both orientations, an invisible move stick on the left half
-- and the camera on the right, the D-pad and the face buttons in a drawer that slides up from the foot when wanted.
-- Asked each frame (xi.panel.drawer: the model unless Layout -> Controls is the classic pad; the drawer open as the
-- player left it, always open in safe mode); nil while the host has not laid it out (the pad as before)
F.drawer = nil;
local function drawer_sync()
    if (not (xi and xi.panel and xi.panel.drawer)) then return nil; end
    local want = (F.cfg.drawer_open == true) or F.safe();
    local ok, up, open, x, y, w, h = pcall(xi.panel.drawer, F.cfg.pad ~= 'classic', want and true or false);
    if (not ok or not up) then return nil; end
    return { open = open and (w or 0) > 0, x = x or 0, y = y or 0, w = w or 0, h = h or 0 };
end
F.drawer_sync = drawer_sync;
-- (hot-stacks D) turned, the pad drawer open: the slot at the bottom centre between its two halves (x, y, w) for a
-- piece h tall (the tray), its foot on the drawer's foot; nil upright, shut or with no room between the halves
function F.pad_gap_slot(h)
    local dr = F.drawer;
    if (not (F.land and dr and dr.open and dr.w > 0 and F.gap)) then return nil; end
    local g0, g1 = F.gap[1] or 0, F.gap[2] or W;
    if (g0 <= dr.x or g1 >= dr.x + dr.w or g1 - g0 < 200) then return nil; end
    return math.floor(g0 + 8), math.floor(dr.y + dr.h - h), math.floor(g1 - g0 - 16);
end
function F.set_drawer(open, ctx)
    F.cfg.drawer_open = open and true or false;
    K.haptic('light');
    flog('the pad drawer ' .. (open and 'opened' or 'put away'));
    if (xi and xi.panel and xi.panel.drawer) then pcall(xi.panel.drawer, F.cfg.pad ~= 'classic', F.cfg.drawer_open); end
    if (ctx) then F.save(ctx); end
end
-- (round 15) the pad's drawer as two floating clusters (the audit: a full-width slab hid a third of the picture and
-- repeated the vitals): a round glass under each of the host's discs (they draw over the layer), nothing between them,
-- so the game shows through the middle and a thumb landing there is a stick (touch.c: the layer never lists it)
local function draw_drawer(ctx, dl, dr)
    if (not dr.open or dr.w <= 0) then return; end
    local R = (dr.h - 20) * 0.5;
    local cy = dr.y + dr.h * 0.5;
    for _, cx in ipairs({ dr.x + 10 + R, dr.x + dr.w - 10 - R }) do
        material(dl, cx - R - 8, cy - R - 8, 2 * R + 16, 2 * R + 16, R + 8, 150);
    end
end
-- the home capsule at the foot's middle (on the drawer's top while it is open): its left half the band (the job's
-- actions), its right half the pad's drawer; a tap or a swipe up opens, a swipe down puts away.
-- (round 15, the audit: two unlabeled glyphs were not self-explanatory) a grid of dots for the shortcuts and a D-pad's
-- cross for the buttons; the open half filled in the tint (its glyph white), the other plain; a one-time hint bubble
-- over it; and, as the emoji keyboard's feel suggests, a swipe up from the bottom edge opens the band
-- (r17n2, Onzozo: "I can't heal without typing anymore") Rest in one tap: a pill left of the home capsule, "Rest" standing
-- and "Stand" while resting (the player's real status: 0 standing, 33 resting), one /heal per tap (the game's own
-- command, the chat manager's queue; a second tap within 1 s is not sent). Only when neither fighting nor in an event:
-- the home capsule itself is gone in talk / events / lifted menus, and the pill is not drawn engaged (1), dead, mounted
-- or where a cluster of ours stands. Never over the game's menus: it lives in the foot's row with the capsule.
-- (r17r1, Onzozo: "The disengagement should be the x button next to attack when actively engaged") engaged (1): the slot is
-- empty (r17q's amber Disengage pill gone: Disengage is the X beside Attack, and Menu > Actions). Dead / events: none
F.REST_STATUS = { [0] = 'Rest', [33] = 'Stand' };
function F.draw_rest(ctx, dl, x, y, ch, hx2, c, xr)
    F.rest_rect = nil;
    if (F.cfg.rest_button == false) then return; end
    local st = tonumber(G.my_status()) or -1;
    local label = F.REST_STATUS[st];
    if (label == nil) then return; end
    local fight = (st == 1);
    if (fight and F.gm_on()) then return; end
    local rw, rh = fight and math.max(62, math.ceil(K.tw(label, 13, 'semibold')) + 22) or 62, ch - 10;
    local ry = y + 5;
    -- left of the capsule (and its handle); (r17q) where a stick's disc or the cluster is there, its right (xr: the
    -- right edge of ours), else none
    local function clear(px)
        if (px < M or px + rw > W - M) then return false; end
        if (c and c[1] < px + rw + 4 and c[1] + c[3] > px - 4 and c[2] + c[4] > y) then return false; end
        for _, a in ipairs(F.av or {}) do
            if (a[4] < F.H_full - 1 and a[1] < px + rw + 4 and a[1] + a[3] > px - 4 and a[2] < y + ch and a[2] + a[4] > y) then return false; end
        end
        for _, k in ipairs({ 'cast', 'targets', 'capsule', 'vitals', 'buffs' }) do   -- (r17q) and off what of ours is there
            local a = rects[k];
            if (a and a[3] and a[1] < px + rw + 4 and a[1] + a[3] > px - 4 and a[2] < y + ch and a[2] + a[4] > y) then return false; end
        end
        return true;
    end
    local rx = ((hx2 < x) and hx2 or x) - 8 - rw;
    if (not clear(rx)) then
        if (xr == nil) then return; end
        rx = xr + 8;
        if (not clear(rx)) then return; end
    end
    if (F.gm_covers(rx - 4, y, rw + 8, ch)) then return; end   -- (fixes 12-11b) never over a game window
    local zr = K.zone('##fu_f_rest', rx - 4, y, rw + 8, ch);
    hit(rx - 4, y, rw + 8, ch);
    local resting = (st == 33);
    local pr = fight and K.hit(zr, 'press', rx - 4, y, rw + 8, ch);
    material(dl, rx, ry, rw, rh, rh * 0.5, (resting or fight) and 236 or 170);
    if (resting) then K.rect(dl, rx + 2, ry + 2, rw - 4, rh - 4, C.green or C.tint, (rh - 4) * 0.5); end
    if (fight) then K.rect(dl, rx, ry, rw, rh, K.fade(C.orange, pr and 0.75 or 0.55), rh * 0.5); end   -- (the whole pill, flat: no band over its top)
    K.text_c(dl, rx, ry + rh * 0.5 - 7, rw, 13, (resting or fight) and C.label or C.label2, label, 'semibold');
    F.rest_rect = { rx - 4, y, rw + 8, ch, label = label };
    if (fight) then
        if (K.hit(zr, 'tap', rx - 4, y, rw + 8, ch)) then F.disengage('pill'); end
        return;
    end
    if (K.hit(zr, 'tap', rx - 4, y, rw + 8, ch)) then
        local now = G.now();
        if (F.rest_sent and now - F.rest_sent < 1) then return; end
        F.rest_sent = now;
        G.cmd('/heal');
        K.haptic('light');
        flog('rest: /heal (' .. label .. ', status ' .. st .. ')');
    end
end
-- (r17p, Onzozo: "I also don't have like my EXP progress marker anywhere") what the character is progressing
-- (xi_ui_expbar: EXP, or limit / capacity / exemplar points from the player's own data), a hairline along the bottom of
-- the home capsule; a long press on the capsule shows the numbers for 4 s. /fullui expbar off hides it (saved)
do local okEb, Eb = pcall(require, 'xi_ui_expbar'); F.ExpBar = (okEb and type(Eb) == 'table') and Eb or nil; end
do local okFi, Fi = pcall(require, 'xi_ui_floaticons'); F.FloatIcons = (okFi and type(Fi) == 'table') and Fi or nil; end   -- (floaticons)
F.exp_st, F.exp_read_at = nil, -1;
function F.exp_state()
    local now = G.now();
    if (F.exp_mock ~= nil) then return F.exp_mock; end   -- (the previews' / checks' state)
    if (now - F.exp_read_at >= 0.25) then
        F.exp_read_at = now;
        local ok, p = pcall(function () return AshitaCore:GetMemoryManager():GetPlayer(); end);
        local ok2, st = pcall(F.ExpBar.read, ok and p or nil);
        F.exp_st = ok2 and st or nil;
    end
    return F.exp_st;
end
function F.draw_expbar(ctx, dl, x, y, cw, ch, z) F.draw_expbar_at(dl, x + 16, y + ch - 7, cw - 32, z, x, y - 4, cw, ch + 8); end
-- the bar at bx, by (bw wide, 3 tall); zx..zh: the zone whose long press shows the numbers (above it)
function F.draw_expbar_at(dl, bx, by, bw, z, zx, zy, zw, zh)
    F.exp_rect = nil;
    if (F.ExpBar == nil or F.cfg.expbar == false) then return; end
    local st = F.exp_state();
    if (st == nil) then return; end
    local now = G.now();
    local x, y, cw = zx, zy + 4, zw;
    F.exp_rect = F.ExpBar.draw(dl, bx, by, bw, 3, st, now, K.no_motion);
    if (K.long(z, zx, zy, zw, zh)) then F.exp_pop_until = now + 4; flog('exp bar: the numbers'); end
    if ((F.exp_pop_until or 0) > now) then
        local a, b = F.ExpBar.line(st);
        local fs = 13;
        -- (floaticons) the bar's kind as a painted icon left of the numbers (EXP's star, limit's crown ...)
        local Fi = F.FloatIcons;
        local isz = (Fi and Fi.on() and select(2, Fi.icon(st.mode)) ~= nil) and Fi.size(fs) or 0;
        local iadv = (isz > 0) and (isz + math.floor(fs * 0.3 + 0.5)) or 0;
        local pw = math.min(W - 2 * M, math.max(K.tw(a, fs, 'semibold') + iadv, b ~= '' and K.tw(b, 12, 'semibold') or 0) + 28);
        local ph = (b ~= '') and 50 or 32;
        local px = math.max(M, math.min(W - M - pw, x + cw * 0.5 - pw * 0.5));
        local py = y - 10 - ph;
        for _, o in ipairs({ F.cluster_rect, F.rest_rect, F.pad_handle }) do   -- (above what of ours is beside it)
            if (o and o[3] and px < o[1] + o[3] and o[1] < px + pw and py < o[2] + o[4] and o[2] < py + ph) then py = o[2] - 8 - ph; end
        end
        material(dl, px, py, pw, ph, 12, 240);
        local af = K.fit(a, fs, pw - 16 - iadv);
        if (iadv > 0) then
            local ax = px + (pw - iadv - K.tw(af, fs, 'semibold')) * 0.5;
            Fi.inline(dl, st.mode, ax, py + 8, fs);
            K.text(dl, ax + iadv, py + 8, fs, C.label, af, 'semibold');
        else
            K.text_c(dl, px, py + 8, pw, fs, C.label, af, 'semibold');
        end
        if (b ~= '') then K.text_c(dl, px, py + 28, pw, 12, C.label2, K.fit(b, 12, pw - 16), 'semibold'); end
        F.exp_pop_rect = { px, py, pw, ph };
    else
        F.exp_pop_rect = nil;
    end
end
do local okB, Bm = pcall(require, 'xi_ui_bar'); F.Bar = (okB and type(Bm) == 'table') and Bm or nil; end   -- (hotfix bar)
-- (hotfix bar) the Curated preset's bottom bar in the capsule's place (xi_ui_bar): the moves, Items / Equipment / Map /
-- Menu, the tray and the pad; every one a tap. Yields to the cluster / fan, hides under a game window it cannot leave
F.bar_rect, F.bar_cells = nil, nil;
-- (fix2) the player casting now (the action packets' list, our own server id, within 10 s)
function F.me_casting(ctx)
    local me = ctx and ctx.party and ctx.party[1] and ctx.party[1].sid or 0;
    for _, c in ipairs((ctx and ctx.casting) or {}) do if (me ~= 0 and c.sid == me and G.now() - (c.t or 0) < 10) then return true; end end
    return false;
end
function F.draw_bar(ctx, dl, sit, jr)
    local Bm = F.Bar;
    local dr = F.drawer;
    F.bar_rect, F.bar_cells = nil, nil;
    local _, hy = home_rect();
    local y = hy;
    local st = tonumber(G.my_status()) or -1;
    local slots = {};
    if (xi and xi.panel and xi.panel.utility_slots) then local ok, t = pcall(xi.panel.utility_slots); if (ok and type(t) == 'table') then slots = t; end end
    local avoid = {};
    for _, r in ipairs({ F.cluster_rect, F.fan_rect }) do if (r and r[3]) then avoid[#avoid + 1] = r; end end
    for _, b in ipairs(F.fan_boxes or {}) do avoid[#avoid + 1] = { b[1], b[2], b[3] - b[1], b[4] - b[2] }; end   -- (the fan's buttons: corners)
    for _, r in ipairs(F.gm_keep or {}) do avoid[#avoid + 1] = r; end
    -- (fix2) where the moves apply: the zone, a Mog House (the Moogle near), a game window or page of ours up
    local zone = ctx.party and ctx.party[1] and ctx.party[1].zone or nil;
    local rd = G.radar and G.radar(50) or nil;
    F.in_mh = Bm.mog_house(rd and rd.list or nil);
    local place = { zone = zone, mh = F.in_mh, menu = F.gm_front ~= nil or F.pop ~= nil, combat = sit == 'engaged' or st == 1 or F.me_casting(ctx) };
    local lay = Bm.layout(Bm.items(st, slots.run == true, place), { W = W, M = M, y = y, avoid = avoid });
    local function covered(r) return F.Keep ~= nil and (F.Keep.hits(r, F.game_keep) ~= nil or F.Keep.hits(r, F.gm_keep) ~= nil); end
    F.home_hidden = (lay == nil) or covered({ lay.x, lay.y, lay.w, lay.h }) or (lay.split ~= nil and covered({ lay.split.x, lay.split.y, lay.split.w, lay.split.h })) or nil;
    if (F.home_hidden) then F.exp_rect, F.exp_pop_rect = nil, nil; return; end
    local band_up, pad_up = jr ~= nil, dr and dr.open;
    local tapped = nil;
    F.bar_cells = {};
    for _, cap in ipairs({ lay, lay.split }) do
        material(dl, cap.x, cap.y, cap.w, cap.h, cap.h * 0.5, 224);
        local z = K.zone('##fu_f_bar' .. cap.y, cap.x, cap.y, cap.w, cap.h);
        hit(cap.x, cap.y, cap.w, cap.h);
        local prev;
        for _, c in ipairs(cap.cells) do
            local cx, cw, it = c[1], c[2], c[3];
            if (prev and prev ~= it.group) then K.rect(dl, cx - Bm.SEP * 0.5 - 0.5, cap.y + 12, 1, cap.h - 24, K.alpha(C.label3, 120), 0); end
            prev = it.group;
            local on = it.lit or (it.key == 'tray' and band_up) or (it.key == 'pad' and pad_up) or (it.page and (F.pop == it.page or (it.page == 'Items' and F.pop == 'Bags')));
            local pr = K.hit(z, 'press', cx, cap.y, cw, cap.h);
            if (on or pr) then K.rect(dl, cx + 2, cap.y + 4, cw - 4, cap.h - 8, on and K.fade(C.tint, 0.85) or C.fill, (cap.h - 8) * 0.5); end
            local col = on and C.label or C.label2;
            -- (fix2) the painted family when the buttons are painted (Layout: Action button icons), else the line glyphs;
            -- the toggles named too (the star's state: lit and "Actions" under it)
            local pic = F.cfg.fan_icons == 'painted' and Bm.art(it) or nil;
            local ref = pic and Art and Art.png and Art.png('fullui/art/' .. pic) or nil;
            if (ref) then local s = 24; pcall(Art.image, dl, ref, cx + (cw - s) * 0.5, cap.y + 4, s, s, 0, pr and K.fade(C.label, 0.75) or nil);
            else K.glyph(dl, it.glyph, cx + cw * 0.5, cap.y + 17, 17, col, 1.5); end
            K.text_c(dl, cx, cap.y + 29, cw, 10, col, K.fit(it.label, 10, cw - 4, 'semibold'), 'semibold');
            F.bar_cells[#F.bar_cells + 1] = { cx, cap.y, cw, cap.h, key = it.key };
            if (it.key == 'pad') then F.pad_handle = { cx, cap.y, cw, cap.h }; end
            if (it.key == 'rest') then F.rest_rect = { cx, cap.y, cw, cap.h, label = it.label }; end
            if (K.hit(z, 'tap', cx, cap.y, cw, cap.h)) then tapped = it; end
        end
    end
    F.bar_rect = { lay.x, lay.y, lay.w, lay.h };
    F.home_rect = F.bar_rect;
    F.draw_expbar_at(dl, lay.x + 20, lay.y + lay.h - 5, lay.w - 40, K.zone('##fu_f_bar_exp', lay.x, lay.y, 1, 1), lay.x, lay.y, lay.w, lay.h);
    if (tapped == nil) then return; end
    local it = tapped;
    K.haptic('light');
    flog('bar: ' .. it.key);
    local P = xi and xi.panel or {};
    if (it.key == 'pad') then F.set_drawer(not pad_up, ctx);
    elseif (it.key == 'tray') then
        if (F.band_full and band_up and F.drawer) then F.band_full = false;
        elseif (F.dock_full and band_up) then F.dock_full = false;
        else
            F.job_up = not band_up;
            F.cfg.bar_tray = not band_up;   -- (fix2) the star's choice, kept: up by default under Curated
            if (band_up) then F.cfg.band_pin = false; end
            if (band_up and trusts_on()) then set_trusts(false); end
            F.save(ctx);
        end
    elseif (it.key == 'rest') then
        local now = G.now();
        if (F.rest_sent and now - F.rest_sent < 1) then return; end
        F.rest_sent = now;
        G.cmd('/heal');
    elseif (it.key == 'run') then if (P.utility_press) then pcall(P.utility_press, 0, 'run'); end
    elseif (it.key == 'mount') then if (P.utility_press) then pcall(P.utility_press, 0, 'mount'); end
    elseif (it.key == 'dismount') then G.cmd('/dismount');
    elseif (it.page) then F.bar_open(ctx, it.page); end
end
-- (hotfix bar) a page of the bar: again shuts it; else as the Menu opens it (Customize's game windows too)
function F.bar_open(ctx, page)
    local pg = (page == 'Items') and 'Bags' or page;
    if (F.pop == pg) then F.pop = nil; F.search = nil; return 'closed'; end
    if (page == 'Menu') then
        F.open('Menu', ctx);
        for _, c in ipairs(F.bar_cells or {}) do if (c.key == 'page:Menu') then F.menu_anchor = { c[1], c[2], c[3], c[4] }; end end   -- (hot-range) the card above its button
        if (F.side_rect and F.Side) then F.menu_anchor = { F.side_rect[1], F.side_rect[2], F.Side.D, F.side_rect[4] }; end   -- (fix2) no bar: above the Kraken button
        return 'Menu';
    end
    local okM, Mn = pcall(require, 'xi_ui_menu');
    local e = okM and type(Mn) == 'table' and Mn.stub_entry and Mn.stub_entry(page) or nil;
    if (e and ctx) then Mn.activate(ctx, e); return page; end
    F.open(pg, ctx);
    return pg;
end
-- (hotfix fix2, Onzozo 19:18Z: "keep those in the side menu, and brand the fullui something nice ... expose right next
-- to it the normal game menu") the bottom bar is gone; the side pair low in the bottom-right corner (xi_ui_side): the
-- brand button (S.BRAND, the Kraken Club's own icon: cfg.kraken_emblem) opens our card next to it, "Game menu" opens
-- the game's own main menu with the Up / Down / OK / Back cluster. Under the Curated preset in Touch (the drawer
-- model), where the bar was; both yield the corner to the cluster
do local okSd, Sd = pcall(require, 'xi_ui_side'); F.Side = okSd and type(Sd) == 'table' and Sd or nil; end
function F.side_on() return F.Side ~= nil and F.drawer ~= nil and F.curated_on() and F.cfg.side ~= false; end
F.side_rect, F.side_card, F.side_open, F.side_more = nil, nil, nil, nil;
F.SIDE_MORE = {};   -- (hot-kmenu, Onzozo: no History, Wide Scan or Sortie in the menu; Gear Builder a card row: no More row)
function F.side_game_menu(ctx)
    local okM, Mn = pcall(require, 'xi_ui_menu');
    if (not okM or type(Mn) ~= 'table') then return 'none'; end
    if (type(Mn.open_game_menu) == 'function') then pcall(Mn.open_game_menu, ctx); return 'open_game_menu'; end   -- (the range lane's)
    local e = Mn.stub_entry and Mn.stub_entry('Game menu') or nil;
    if (e and ctx) then pcall(Mn.activate, ctx, e); return 'activate'; end
    return 'none';
end
-- a card row tapped: pages as the Menu opens them, the moves as the bar sent them, the mode by /ui's own switch
function F.side_do(ctx, key)
    flog('side: ' .. key);
    local P = xi and xi.panel or {};
    local page = key:match('^page:(.+)$');
    if (key == 'more') then F.side_more = not F.side_more; return 'more'; end
    F.side_open, F.side_more = nil, nil;
    F.fan_closed_at = G.now();   -- (the tap that closed it is no world tap)
    if (page) then return F.bar_open(ctx, page); end
    local extra = key:match('^extra:(.+)$');
    if (extra) then
        local okM, Mn = pcall(require, 'xi_ui_menu');
        local e = okM and type(Mn) == 'table' and Mn.stub_entry and Mn.stub_entry(extra) or nil;
        if (e and ctx) then pcall(Mn.activate, ctx, e); return extra; end
        F.open(extra, ctx); return extra;
    end
    if (key == 'trusts') then return F.bar_open(ctx, 'Trusts'); end
    -- (hot-edges) the tray's paging control is gone: its taps here. The tray shown (F.job_up), then opened or paged
    if (key == 'tray:open') then F.job_up = true; F.band_full = true; return 'tray open'; end
    if (key == 'tray:next') then F.job_up = true; if (Dock and Dock.page_step) then Dock.page_step(ctx, 1); end return 'tray next'; end
    if (key == 'rest') then
        local now = G.now();
        if (F.rest_sent and now - F.rest_sent < 1) then return 'rest'; end
        F.rest_sent = now; G.cmd('/heal'); return 'rest';
    elseif (key == 'run') then if (P.utility_press) then pcall(P.utility_press, 0, 'run'); end return 'run';
    elseif (key == 'mount') then if (P.utility_press) then pcall(P.utility_press, 0, 'mount'); end return 'mount';
    elseif (key == 'dismount') then G.cmd('/dismount'); return 'dismount'; end
    local mode = key:match('^mode:(.+)$');
    if (mode == 'menu') then   -- (Kraken UI) the one mode menu, the host's
        local mm = xi and xi.panel and xi.panel.mode_menu;
        local okm, shown = false, false; if (type(mm) == 'function') then okm, shown = pcall(mm, 'the Kraken card'); end
        if (not (okm and shown)) then G.cmd('/ui'); end
        return 'mode menu';
    end
    if (mode) then
        local uc = rawget(_G, 'fullui_ui_command');
        if (type(uc) == 'function') then pcall(uc, mode); else G.cmd('/ui ' .. mode); end
        return 'mode ' .. mode;
    end
    return nil;
end
function F.side_rows(ctx, sit)
    local Bm, st = F.Bar, tonumber(G.my_status()) or -1;
    local mv = {};
    if (Bm and Bm.moves) then
        local zone = ctx.party and ctx.party[1] and ctx.party[1].zone or nil;
        local rd = G.radar and G.radar(50) or nil;
        F.in_mh = Bm.mog_house(rd and rd.list or nil);
        local slots = {};
        if (xi and xi.panel and xi.panel.utility_slots) then local ok, t = pcall(xi.panel.utility_slots); if (ok and type(t) == 'table') then slots = t; end end
        local okm, m = pcall(Bm.moves, { zone = zone, mh = F.in_mh, menu = F.gm_front ~= nil or F.pop ~= nil, combat = sit == 'engaged' or st == 1 or F.me_casting(ctx) });
        mv = okm and type(m) == 'table' and m or {};
        if (st == 5 or st == 85) then mv.dismount, mv.mount = true, nil; end   -- (mounted: Dismount in its place)
    end
    local mode = 'touch';
    local gm = rawget(_G, 'fullui_ui_mode');
    if (type(gm) == 'function') then local ok, m = pcall(gm); if (ok and type(m) == 'string') then mode = m; end end
    local np = 0;
    if (Dock and Dock.book) then local okb, bk = pcall(Dock.book, ctx); if (okb and type(bk) == 'table' and bk.pages) then np = #bk.pages; end end
    local rows = F.Side.rows(mv, mode, { tray_pages = np });
    if (F.side_more) then
        local out = {};
        for _, r in ipairs(rows) do
            out[#out + 1] = r;
            if (r.key == 'more') then r.lit = true; for _, l in ipairs(F.SIDE_MORE) do out[#out + 1] = { key = 'extra:' .. l, label = l, group = 'more' }; end end
        end
        rows = out;
    end
    return rows;
end
-- (hot-fuback) the pair where Sd.layout found no room: its corner as it is (over a game window's edge rather than
-- gone), above a card of ours when one is up (foot: the card's top). Only our own target / Attack buttons, on a layer
-- too short for both (the cover turned, the pad open: check_phone1412), keep the corner from it (nil: it waits, back
-- when they go); a game window never does
function F.side_fallback(Sd, foot, mr, nolabel)
    local d, g = nolabel and 44 or Sd.D, nolabel and 6 or Sd.GAP;
    local w, h = 2 * d + g, d + (nolabel and 0 or Sd.LABEL);
    local x = W - mr - w;
    local y = math.max((TOP or 0) + 8, math.min(H - h - 4, (tonumber(foot) or H) - h));
    local r = { x, y, w, h };
    if (F.fan_rect and Sd.over(r, F.fan_rect)) then return nil; end
    for _, b in ipairs(F.fan_boxes or {}) do if (Sd.over(r, { b[1], b[2], b[3] - b[1], b[4] - b[2] })) then return nil; end end
    return { brand = { x, y, d }, game = { x + d + g, y, d }, rect = r, d = d };
end
function F.draw_side(ctx, dl, sit, jr)
    local Sd = F.Side;
    F.side_rect = nil;
    if (F.side_card_last == nil) then F.side_card = nil; end
    F.side_card_rect = nil;
    local dr = F.drawer;
    local foot = (dr and dr.open) and (H - 4) or (H - 12);
    -- (hot-edges, Onzozo: "push it right, into the corner") the right edge's own margin: the corner's room only, the
    -- labels' 6 pt past the buttons inside it
    local mr = F.land and math.max(F.EDGE, F.inset(foot - Sd.D - Sd.LABEL, Sd.D + Sd.LABEL, 'right', 0)) or M;
    foot = F.keep_foot(foot, W - mr - 2 * Sd.D - Sd.GAP, W - mr);
    local avoid = {};
    local own = { F.cluster_rect or false, F.fan_rect or false, rects.job or false, (F.PetBar and F.PetBar.rect) or false, rects.targets or false, rects.nexttgt or false, rects.capsule or false };   -- (never ipairs over nils; the target chips too)
    for _, r in ipairs(own) do if (r and r[3]) then avoid[#avoid + 1] = r; end end
    for _, b in ipairs(F.fan_boxes or {}) do avoid[#avoid + 1] = { b[1], b[2], b[3] - b[1], b[4] - b[2] }; end   -- (the target buttons)
    for _, r in ipairs(F.gm_keep or {}) do avoid[#avoid + 1] = r; end
    for _, r in ipairs(F.keepout or {}) do avoid[#avoid + 1] = r; end
    local nolabel = F.pad_low_band ~= nil;
    local LB = nolabel and 0 or Sd.LABEL;
    -- (hot-fuback, Onzozo 12 Dec: Full UI over the game's main menu showed NO Kraken / Game, "I then am required to hit the
    -- shortcut with a 3-button press") the mode button is there in EVERY state, same corner: it no longer yields to a game
    -- window in front (the cluster it gave the corner to is gone since hot-flap: the pair hid for nothing), nor to the
    -- game's kept windows. A host card of ours over the foot (a lifted window: an NPC's choices, the moogle's menu; a
    -- talk; F.pop_xy its top) keeps it above the card; no room anywhere: the corner as it is, never none
    local card = (F.lifted_shown or 0) > 0 and F.pop_xy and F.pop_xy[2] and F.pop_xy[2] > 0 and F.pop_xy[2] or nil;
    if (card) then avoid[#avoid + 1] = { 0, card, W, H - card }; end
    local lay = Sd.layout({ W = W, H = H, M = mr, foot = foot, avoid = avoid, nolabel = nolabel, low = card and nil or F.pad_low_band });
    if (lay == nil) then lay = F.side_fallback(Sd, (card and card - 8) or foot, mr, nolabel); end
    -- (hot-kmenu) the card open: the pair stays where it was when the card opened (the pieces put away under the card
    -- never move it, so the card never moves)
    if (F.side_open and F.side_lay and lay and F.side_lay_scr == W .. 'x' .. H) then lay = F.side_lay; end
    F.side_lay, F.side_lay_scr = lay, W .. 'x' .. H;
    F.home_hidden = (lay == nil) or nil;
    if (lay == nil) then F.exp_rect, F.exp_pop_rect = nil, nil; return; end   -- (our own fan has the corner this moment)
    F.side_rect = lay.rect;
    F.home_rect = lay.rect;
    local tapped = nil;
    for _, b in ipairs({ { 'brand', lay.brand, Sd.BRAND }, { 'game', lay.game, Sd.GAME_LABEL } }) do
        local key, bx, by, d = b[1], b[2][1], b[2][2], b[2][3];
        local z = K.zone('##fu_side_' .. key, bx, by, d, d + LB);
        hit(bx, by, d, d + LB);
        local pr = K.hit(z, 'press', bx, by, d, d + LB);
        local on = (key == 'brand' and F.side_open) or pr;
        material(dl, bx, by, d, d, d * 0.5, on and 240 or 210);
        if (on) then K.rect(dl, bx + 3, by + 3, d - 6, d - 6, K.fade(C.tint, 0.85), (d - 6) * 0.5); end
        local ref;
        if (key == 'brand') then ref = Sd.emblem(F.cfg, G, Art);
        else ref = Art and Art.png and (Art.png(Sd.ART.game) or Art.png(Sd.ART.game_stand_in)) or nil; end
        local s = d - 14;
        if (ref) then pcall(Art.image, dl, ref, bx + 7, by + 7, s, s, s * 0.5);
        else K.glyph(dl, key == 'brand' and 'star' or 'list', bx + d * 0.5, by + d * 0.5, 22, C.label, 1.6); end
        if (LB > 0) then K.text_c(dl, bx - 6, by + d + 1, d + 12, 11, C.label, K.fit(b[3], 11, d + 12, 'semibold'), 'semibold'); end
        if (K.hit(z, 'tap', bx, by, d, d + LB)) then
            if (key == 'brand') then   -- (the card this frame: no frame without it)
                K.haptic('light'); F.side_open = not F.side_open or nil; F.side_more = nil;
                flog('side: ' .. Sd.BRAND .. (F.side_open and ' opened' or ' closed'));
            else tapped = key; end
        end
    end
    -- the card, next to the button (above the pair, right-aligned with it)
    if (F.side_open) then
        local rows = F.side_rows(ctx, sit);
        local cd = Sd.card(rows, { lay.rect[1], lay.rect[2], lay.rect[3], lay.rect[4] }, { W = W, M = M, top = TOP + 20, keep = F.keepout, title = 20 });
        F.side_card = cd;
        F.side_card_rect = { cd.x, cd.y - 20, cd.w, cd.h + 20 };   -- (hot-kmenu) its title over it too: nothing of ours under either
        material(dl, cd.x, cd.y, cd.w, cd.h, 16, 236);
        K.text(dl, cd.x + 12, cd.y - 18, 13, C.label2, Sd.BRAND, 'semibold');
        local zc = K.zone('##fu_side_card', cd.x, cd.y, cd.w, cd.h);
        hit(cd.x, cd.y, cd.w, cd.h);
        local function pic(key) local a = Sd.art and Sd.art(key) or Sd.ROW_ART[key]; return a and Art and Art.png and Art.png('fullui/art/' .. a) or nil; end
        for _, c in ipairs(cd.cells) do
            local r = c.row;
            local pr = K.hit(zc, 'press', c[1], c[2], c[3], c[4]);
            if (r.lit or pr) then K.rect(dl, c[1], c[2], c[3], c[4], r.lit and K.fade(C.tint, 0.85) or C.fill, 10); end
            local pref = pic(r.key);
            local ix = c[1] + 6;
            if (pref) then pcall(Art.image, dl, pref, ix, c[2] + (c[4] - 28) * 0.5, 28, 28, 7); end
            K.text(dl, ix + 36, K.vc(c[2], c[4], 15), 15, C.label, K.fit(r.label, 15, c[3] - 46, 'regular'), 'regular');
            if (K.hit(zc, 'tap', c[1], c[2], c[3], c[4])) then tapped = r.key; end
        end
        -- (hot-kmenu) the modes: a hairline, then one segmented row of their own (a picture over each name), the one in
        -- use lit
        if (cd.seg and #cd.seg > 0) then
            local s1, sN = cd.seg[1], cd.seg[#cd.seg];
            K.hairline(dl, cd.x + 14, cd.rule, cd.x + cd.w - 14, C.sep);
            K.rect(dl, s1[1], s1[2], sN[1] + sN[3] - s1[1], s1[4], C.fill, 12);
            for i, c in ipairs(cd.seg) do
                local r = c.row;
                local pr = K.hit(zc, 'press', c[1], c[2], c[3], c[4]);
                if (r.lit or pr) then K.rect(dl, c[1] + 2, c[2] + 2, c[3] - 4, c[4] - 4, r.lit and K.fade(C.tint, 0.85) or C.fill, 10); end
                if (i > 1 and not r.lit and not cd.seg[i - 1].row.lit) then K.line(dl, c[1], c[2] + 12, c[1], c[2] + c[4] - 12, C.sep, 1); end
                local pref = pic(r.key);
                if (pref) then pcall(Art.image, dl, pref, c[1] + (c[3] - 24) * 0.5, c[2] + 5, 24, 24, 6); end
                K.text_c(dl, c[1] + 2, c[2] + c[4] - 20, c[3] - 4, 12, C.label, K.fit(r.label, 12, c[3] - 8, 'semibold'), 'semibold');
                if (K.hit(zc, 'tap', c[1], c[2], c[3], c[4])) then tapped = r.key; end
            end
        end
        F.side_catch = F.side_card_rect;
    end
    if (tapped == nil) then return; end
    K.haptic('light');
    if (tapped == 'game') then F.side_open, F.side_more = nil, nil; flog('side: Game menu (' .. F.side_game_menu(ctx) .. ')'); return; end
    F.side_do(ctx, tapped);
end
-- a tap outside the card (and the pair) puts it away; the tap is ours, never the game's (hit_screen)
function F.side_catcher()
    local r = F.side_catch;
    F.side_catch = nil;
    if (r == nil or not F.side_open) then return; end
    local zo = K.zone('##fu_side_outside', 0, 0, W, H);
    hit_screen();
    if (K.hit(zo, 'tap', 0, 0, W, H)) then
        local on = K.inside(zo.tap, r[1], r[2], r[3], r[4]) or (F.side_rect and K.inside(zo.tap, F.side_rect[1], F.side_rect[2], F.side_rect[3], F.side_rect[4]));
        if (not on) then flog('side: card closed (a tap outside)'); F.side_open, F.side_more = nil, nil; F.fan_closed_at = G.now(); end
    end
end
local function draw_home(ctx, dl, sit, jr)
    local dr = F.drawer;
    F.pad_handle = nil;
    F.rest_rect = nil;
    -- (hot-fuback) the mode button (the Kraken) in every state: a talk, a lifted window (an NPC's choices card), an event too
    if ((sit == 'talk' or sit == 'lifted' or sit == 'event') and not F.pop and F.side_on()) then F.exp_rect, F.exp_pop_rect = nil, nil; return F.draw_side(ctx, dl, sit, jr); end
    if (sit == 'talk' or sit == 'lifted' or sit == 'event' or F.pop) then F.exp_rect, F.exp_pop_rect = nil, nil; return; end
    if (F.side_on()) then return F.draw_side(ctx, dl, sit, jr); end   -- (fix2) the side pair where the bar was (no bar under any preset)
    if (F.Bar and F.Bar.on(F.cfg)) then return F.draw_bar(ctx, dl, sit, jr); end   -- (hotfix bar) Curated's bottom bar (P.BAR_BUILT false: never)
    local x, y, cw, ch = home_rect();
    local c = F.cluster_rect;   -- (the context buttons across the middle: the capsule left of them)
    if (c and c[1] < x + cw and c[1] + c[3] > x and c[2] + c[4] > y) then x = math.max(M, c[1] - 8 - cw); end
    -- (hotfix gm) on a game window in front (one it cannot move off: the drawer's edge, a window down to the foot), the
    -- capsule, its handle and Rest wait; the game-menu cluster drives the window
    F.home_hidden = F.gm_front ~= nil and F.Keep ~= nil and F.Keep.hits({ x - 80, y - 4, cw + 160, ch + 8 }, F.game_keep) ~= nil or nil;
    if (F.home_hidden) then F.exp_rect, F.exp_pop_rect = nil, nil; return; end
    local band_up, pad_up = jr ~= nil, dr and dr.open;
    -- the bottom edge: a swipe up there opens the band (a thin strip either side of the capsule, above the home
    -- indicator; with the drawer open the clusters are there)
    if (not pad_up and not band_up) then
        local ey = H - 14;
        local zl = K.zone('##fu_f_edge_l', M, ey, x - 4 - M, 16);
        local zr = K.zone('##fu_f_edge_r', x + cw + 4, ey, W - M - (x + cw + 4), 16);
        hit(M, ey, x - 4 - M, 16); hit(x + cw + 4, ey, W - M - (x + cw + 4), 16);
        if (zl.swipe == 'up' or zr.swipe == 'up') then F.job_up = true; K.haptic('light'); flog('band: the bottom edge'); end
    end
    -- (r17f2, Onzozo: "the directional pads are good, but they're kind of useless ... we might have to abandon this
    -- keypad") the pad is secondary: the capsule is the band's alone; the pad's drawer waits behind a small handle
    -- beside it (a tap or a swipe up opens it, again or a swipe down puts it away). Its buttons are the game's pad as
    -- ever (the host's virtual pad: the game's own window or target cycle takes them)
    local z = K.zone('##fu_f_home', x, y - 4, cw, ch + 8);
    hit(x, y - 4, cw, ch + 8);
    material(dl, x, y, cw, ch, ch * 0.5, 224);
    if (band_up) then K.rect(dl, x + 3, y + 3, cw - 6, ch - 6, C.tint, (ch - 6) * 0.5); end
    if (band_up or not (F.Targeting and F.Targeting.small and F.Targeting.small(dl, 'Shortcuts', x + cw * 0.5, y + ch * 0.5 - 2, 32))) then K.glyph(dl, 'star', x + cw * 0.5, y + ch * 0.5 - 2, 20, band_up and C.label or C.label2, 1.6); end   -- (fanicons; on the band's blue: the white dots, blue gems drown there)
    F.draw_expbar(ctx, dl, x, y, cw, ch, z);
    -- the pad's handle: a small tab right of the capsule (left of it if something of ours is there)
    local hw2, hh2 = 30, ch - 10;
    local hx2, hy2 = x + cw + 8, y + 5;
    if (c and c[1] < hx2 + hw2 + 4 and c[1] + c[3] > hx2 and c[2] + c[4] > y) then hx2 = x - 8 - hw2; end
    local zp = K.zone('##fu_f_padhandle', hx2 - 4, y - 4, hw2 + 8, ch + 8);
    hit(hx2 - 4, y - 4, hw2 + 8, ch + 8);
    material(dl, hx2, hy2, hw2, hh2, hh2 * 0.5, pad_up and 230 or 150);
    if (pad_up) then K.rect(dl, hx2 + 2, hy2 + 2, hw2 - 4, hh2 - 4, C.tint, (hh2 - 4) * 0.5); end
    if (not (F.Targeting and F.Targeting.small and F.Targeting.small(dl, 'Pad', hx2 + hw2 * 0.5, hy2 + hh2 * 0.5, 22))) then K.glyph(dl, 'gamepad', hx2 + hw2 * 0.5, hy2 + hh2 * 0.5, 14, pad_up and C.label or C.label3, 1.4); end   -- (fanicons)
    F.pad_handle = { hx2 - 4, y - 4, hw2 + 8, ch + 8 };
    F.draw_rest(ctx, dl, x, y, ch, hx2, c, math.max(x + cw, hx2 + hw2));
    local left_tap = K.hit(z, 'tap', x, y - 4, cw, ch + 8);
    local right_tap = K.hit(zp, 'tap', hx2 - 4, y - 4, hw2 + 8, ch + 8);
    local sw, swp = z.swipe, zp.swipe;
    local used = false;
    if (right_tap or (swp == 'up' and not pad_up) or (swp == 'down' and pad_up)) then
        F.set_drawer(not pad_up, ctx); used = true;
    elseif (left_tap or (sw == 'up' and not band_up) or (sw == 'down' and band_up)) then
        if (F.band_full and band_up and F.drawer) then F.band_full = false;
        elseif (F.dock_full and band_up) then F.dock_full = false;
        else
            F.job_up = not band_up;
            if (band_up) then F.cfg.band_pin = false; end
            if (band_up and trusts_on()) then set_trusts(false); end
        end
        K.haptic('light'); used = true;
    end
    -- the hint, once: what each half is (gone at the first use of the capsule, or a tap on it)
    if (not F.cfg.hinted) then
        if (used) then F.cfg.hinted = true; F.save(ctx);
        elseif (#F.bubbles > 0 or F.combat_out == true or (F.Log and F.Log.stack_rect ~= nil) or F.coach_up or F.card_up() or (F.exp_pop_until or 0) > G.now()) then   -- ((r17p) the EXP numbers up: the hint waits)   -- (it waits while chat is up: never over the stack; (round 16) and under the tips)
        else
            local hw = math.min(W - 2 * M, 292);
            local hh = 58;
            local hx, hy = math.floor((W - hw) * 0.5), y - 12 - hh;
            if (band_up and jr) then hy = jr[2] - 10 - hh; end
            material(dl, hx, hy, hw, hh, 14, 244);
            dl:AddTriangleFilled({ x + cw * 0.5 - 8, hy + hh }, { x + cw * 0.5 + 8, hy + hh }, { x + cw * 0.5, hy + hh + 8 }, K.alpha(C.pop2, 244));
            local cx2 = hx + hw * 0.5;
            K.glyph(dl, 'star', hx + 20, hy + 18, 16, C.tint, 1.5);
            K.text(dl, hx + 34, hy + 10, 13, C.label, 'Shortcuts', 'semibold');
            K.glyph(dl, 'gamepad', cx2 + 16, hy + 18, 18, C.tint, 1.5);
            K.text(dl, cx2 + 30, hy + 10, 13, C.label, 'Pad (the tab)', 'semibold');
            K.text_c(dl, hx, hy + 34, hw, 11, C.label2, K.fit('Tap one, or swipe up from the bottom edge', 11, hw - 16), 'semibold');
            -- (no touch of its own: a finger on it reaches what is under it; it goes at the capsule's first use, or
            -- after 20 s in sight)
            local now = G.now();
            if (F.hint_last and now - F.hint_last < 1) then F.hint_acc = (F.hint_acc or 0) + (now - F.hint_last); end
            F.hint_last = now;
            if ((F.hint_acc or 0) > 20) then F.cfg.hinted = true; F.save(ctx); end
        end
    end
    F.home_rect = { x, y, cw, ch };
end

local function draw_toast(ctx, dl)
    local t = Toast.current();
    if (t == nil) then return; end
    local tw = math.min(W - 32, K.compact and 340 or 420);
    local th = Toast.height(K.compact, tw);   -- (hot-fulltext) taller to fit the wrapped body
    local x = (W - tw) * 0.5;
    imgui.SetCursorScreenPos({ x, TOP });
    hit(x, TOP, tw, th);
    pcall(Toast.draw, ctx, tw, th);
end

-- the cast bar: at the side away from the cluster, a row above it (clear of the job's panel and the middle)
local function draw_castbar(ctx, dl, foot, jr)
    local pct = ctx.castpct;
    if (pct == nil) then return nil; end
    -- (round 8) out of the chat column (Onzozo: it read as one more bubble): a capsule centred over the picture's
    -- foot (left of the job's panel when that is up beside it), its progress filling it in the tint
    local right = (jr and jr[1] + jr[3] * 0.5 > W * 0.5) and (jr[1] - 8) or (W - M);
    local cw, chh = math.min(200, right - M), 28;
    local x0 = math.floor(M + (right - M - cw) * 0.5);
    local y0 = foot - 44 - 8 - chh;
    -- (hot-stacks A, Onzozo: "one place for the own cast bar: directly above the action bar, centred") over the tray's
    -- middle when it is up, else centred over the foot's row; never in the stacks' bottom-left corner any more
    if (jr and jr[3]) then
        x0, y0 = math.floor(jr[1] + jr[3] * 0.5 - cw * 0.5), jr[2] - 8 - chh;
        local nw = F.nodule_win;   -- (the burst's nodules on the tray's top edge: the cast bar over them)
        if (nw and nw[2] < jr[2] + 2 and nw[2] + nw[4] > y0) then y0 = nw[2] - 6 - chh; end
        -- (and over the bottom bar, the pad handle and the target's capsule where they stand in its way: last frame's)
        local hb = F.frame_rects and F.frame_rects.home;   -- (the bottom bar as last drawn)
        for _ = 1, 3 do
            local moved = false;
            for _, r in ipairs({ hb or false, F.pad_handle or false, F.capsule_rect or false }) do
                if (r and r[3] and r[1] < x0 + cw and x0 < r[1] + r[3] and r[2] < y0 + chh and y0 < r[2] + r[4]) then y0 = r[2] - 6 - chh; moved = true; end
            end
            if (not moved) then break; end
        end
    else x0 = math.floor((W - cw) * 0.5); end
    local x, y = place('cast', x0, y0, cw, chh);
    local z = K.zone('##fu_f_cast', x, y, cw, chh);
    hit(x, y, cw, chh);
    handle(z, 'cast', x, y, cw, chh);
    material(dl, x, y, cw, chh, chh * 0.5, 230);
    K.rect(dl, x, y, math.max(chh, cw * math.max(0, math.min(1, pct))), chh, K.fade(C.tint, 0.55), chh * 0.5);
    local nm = K.fit(ctx.mycast or 'Casting', 13, cw - 64, 'semibold');
    K.text(dl, x + 14, K.vc(y, chh, 13), 13, C.label, nm, 'semibold');
    K.text_r(dl, x + cw - 14, K.vc(y, chh, 12), 12, C.label2, math.floor(pct * 100 + 0.5) .. '%');
    return y;
end

-- (round 10, the remaster) a game window Full UI has no page for: not lifted raw, a sheet in its place that says
-- what it is and lifts it on a tap (the host keeps it hidden till then: xi.ui.classic). "Always" remembers the
-- window's name; Close is the game's Escape.
local function classic_waiting()
    if (not (xi and xi.ui and xi.ui.classic)) then return false; end
    local ok, v = pcall(xi.ui.classic);
    return ok and v == true;
end
local function classic_show() if (xi and xi.ui and xi.ui.classic) then pcall(xi.ui.classic, 'show'); end end
-- (round 11) the game's windows by their own (8-letter) names, as a player calls them: a prefix each; one not here
-- is just "Game window" (never its internal name)
local FRIENDLY = {
    { 'playermo', 'Actions' }, { 'magic', 'Magic' }, { 'mgcmenu', 'Magic' }, { 'abiselec', 'Abilities' }, { 'abilit', 'Abilities' },
    { 'menuwind', 'Main Menu' }, { 'inventor', 'Inventory' }, { 'equip', 'Equipment' }, { 'configwi', 'Config' }, { 'conf', 'Config' },
    { 'gamepad', 'Gamepad Settings' }, { 'merit', 'Merit Points' }, { 'quest', 'Quests' }, { 'mission', 'Missions' },
    { 'map', 'Map' }, { 'region', 'Region Info' }, { 'cnqframe', 'Conquest' }, { 'query', 'A question' }, { 'fxfilter', 'Chat Filters' },
    { 'auc', 'Auction House' }, { 'shop', 'Shop' }, { 'mogcont', 'Mog House Storage' }, { 'delivery', 'Delivery Box' },
    { 'post', 'Delivery Box' }, { 'bank', 'Storage' }, { 'loot', 'Treasure Pool' }, { 'treasure', 'Treasure Pool' }, { 'trade', 'Trade' },
    { 'link', 'Linkshell' }, { 'evitem', 'Key Items' }, { 'keyitem', 'Key Items' }, { 'currenc', 'Currencies' }, { 'emote', 'Emotes' },
    { 'mount', 'Mounts' }, { 'craft', 'Synthesis' }, { 'synth', 'Synthesis' }, { 'fulllog', 'Chat Log' }, { 'statcom', 'Status' },
    { 'status', 'Status' }, { 'party', 'Party' }, { 'search', 'Search' }, { 'macro', 'Macros' }, { 'job', 'Jobs' }, { 'help', 'Help Desk' },
    { 'friend', 'Friend List' }, { 'blist', 'Blacklist' }, { 'unity', 'Unity' }, { 'roe', 'Records of Eminence' }, { 'eminence', 'Records of Eminence' },
};
F.FRIENDLY = FRIENDLY;
local function pretty(name)
    name = (name or ''):gsub('^menu%s+', ''):gsub('%s+$', ''):lower();
    for _, f in ipairs(FRIENDLY) do if (name:sub(1, #f[1]) == f[1]) then return f[2]; end end
    return 'Game window';
end
F.pretty = pretty;
function F.classic_rect()
    local cw = math.min(W - 2 * M, K.compact and 420 or 460);
    local ch = 190;
    local foot = (F.land and F.pad_top < H) and (F.pad_top - 8) or (H - 22);
    if (F.land) then cw = math.min(cw, F.gap[2] - F.gap[1] - 16); return math.floor(F.gap[1] + (F.gap[2] - F.gap[1] - cw) * 0.5), math.min(H - 34, (F.strip_top or H) - 8) - ch, cw, ch; end
    return math.floor((W - cw) * 0.5), foot - ch, cw, ch;
end
-- (r17f) the safety net (xi_ui_generic): the window Full UI has no page for is a list of its own items in Full UI's
-- sheet (a tap chooses one as the game would), with "Show original" (the game's window lifted as it is, the pad's
-- drawer opened to drive it) and Back; a window with no items gets its keys. Round 10's "Always open" still holds.
local okGen, Gen = pcall(require, 'xi_ui_generic');
if (not okGen) then Gen = nil; end
F.Gen = Gen;
do local okP, Pg = pcall(require, 'xi_ui_page'); F.Page = okP and Pg or nil; end
do local okR, Rt = pcall(require, 'xi_ui_rowtap'); F.RowTap = okR and Rt or nil; end
do local okBd, Bd = pcall(require, 'xi_ui_burstdock'); F.BurstDock = okBd and Bd or nil; end   -- (hot-burst) the bands' burst nodules on the tray's top edge
do local okGm, Gm = pcall(require, 'xi_ui_gamemenu'); F.GameMenu = okGm and Gm or nil; end   -- (r17j) the game-menu control cluster   -- (r17g) a tap on the game's rows   -- (the base) the one page frame
function F.show_original(ctx, name, force)
    -- (r17f1) no more: on the phone it lifted the game's window raw and opened the pad's drawer, the picture squeezed
    -- (storage, 951x647 -> 951x497; Onzozo: "it kind of wrecks the game"). Our sheet stays; logged only
    if (not F.show_original_on and not force) then flog('generic: Show original asked for ' .. tostring(name) .. ': not offered (r17f1)'); return; end
    flog('generic: Show original ' .. tostring(name));
    classic_show();
    if (ctx) then ctx.classic_pass = G.now() + 30; end
    -- (r17g) the pad's drawer is not opened for it: the game's rows take a tap (F.draw_original), and the drawer opens only
    -- when Back did not close the window (a failed release: F.release_step, drawer_for_game)
end
local okTh, Theme = pcall(require, 'xi_ui_theme');   -- (r17f) the three themes' tokens (docs/fullui-theme-spec.md)
if (not okTh) then Theme = nil; end
F.Theme = Theme;
if (Theme) then   -- (r17f) the colour tables this file builds at load follow the theme (rewritten in place on T.apply)
    Theme.hooks = Theme.hooks or {};
    Theme.hooks.float = function ()
        local tc = { party = 'teal', ls1 = 'green', ls2 = 'green', tell = 'purple', say = 'label', shout = 'orange', yell = 'orange',
            unity = 'yellow', emote = 'label2', system = 'label2' };
        for k, v in pairs(tc) do TAG_COL[k] = C[v]; end
        local kc = { hit = 'orange', hurt = 'red', heal = 'green', miss = 'label2', kill = 'yellow', chain = 'purple', other = 'label2' };
        for k, v in pairs(kc) do KIND_COL[k] = C[v]; end
        ACT_LABEL.mob[2] = C.red; ACT_LABEL.npc[2] = C.tint; ACT_LABEL.pc[2] = C.tint; ACT_LABEL.party[2] = C.tint;
    end
end
local okSl, Slots = pcall(require, 'xi_ui_slots');   -- (r17f) who owns which part of the screen
F.Slots = okSl and Slots or nil;
local okTg, Targeting = pcall(require, 'xi_ui_targeting');   -- (r17f targeting) the chips', capsule's and fan's pieces
F.Targeting = okTg and Targeting or nil;
-- (hotfix tgt) the right edge's rules (xi_ui_edge): one owner at a time, the fighting column, the next-target button
local okEd, Edge = pcall(require, 'xi_ui_edge');
F.Edge = (okEd and type(Edge) == 'table') and Edge or nil;
if (F.Edge) then
    local okAxE, AxE = pcall(require, 'xi_action');   -- (the shared parser: a monster's action on one of you)
    if (okAxE and type(AxE) == 'table' and AxE.on) then AxE.on(function (rec) if (F.Edge) then F.Edge.on_action(rec, nil, G.now()); end end); end
end
-- an answer waited for on the right edge: an invite, the treasure's Lot / Pass, a yes / no alert (a raise...)
function F.prompt_up()
    local b = Toast.current and Toast.current() or nil;
    if (b and (b.kind == 'invite' or b.kind == 'treasure')) then return true; end
    if (F.invite_pending and F.invite_pending()) then return true; end
    return F.alert_frame ~= nil and (K.frame_no - F.alert_frame) <= 1;
end
-- once a frame: who you are, the zone, the fighting list, the cycle's pool, town, the owner, and the target kept
-- across a game window (put back on close when the game dropped it)
function F.edge_frame(ctx)
    local E = F.Edge;
    if (E == nil) then return nil; end
    if (F.edge_st and F.edge_st.frame == K.frame_no) then return F.edge_st; end
    ctx = ctx or F.ctx or {};
    local now = G.now();
    local party = ctx.party or G.party();
    local P = E.people(party, G.alliance());
    E.P = P;
    local zone = party[1] and party[1].zone or nil;
    local mobs = G.mobs(30);
    E.tick(zone, mobs, now);
    local town = E.is_town(zone);
    local fight = E.fighting(mobs, P, now);
    local pool = E.ready(now) and E.pool(fight, mobs, town) or {};
    local has = #fight > 0 or (not town and #pool > 0);
    local owner = E.owner({ gm = F.gm_on(), prompt = F.prompt_up(), page = F.page_up(), targets = has });
    local back = E.yield_step(owner, ctx.tidx or 0, function (i) for _, m in ipairs(mobs) do if (m.idx == i) then return true; end end return false; end);
    if (back) then
        flog('edge: the target back after the game window (' .. back .. ')');
        local bm; for _, m in ipairs(mobs) do if (m.idx == back) then bm = m; end end
        F.pick_target(ctx, { idx = back, kind = 'mob', claim = bm and bm.claim, name = bm and bm.name });   -- (K4: the one rule)
    end
    F.edge_st = { frame = K.frame_no, owner = owner, fight = fight, pool = pool, town = town, zone = zone };
    return F.edge_st;
end
-- (hotfix) the action bar (as last drawn) on the game-menu cluster's place (no free spot for the cluster off it), or on a
-- game window in front / one kept with it: it waits while that window is up
function F.band_yields()
    if (not (F.gm_front and F.Keep and F.mem_rects)) then return false; end
    local r = F.mem_rects.job;
    return F.Keep.hits(r, F.gm_keep) ~= nil or F.Keep.hits(r, F.game_keep) ~= nil;   -- (and off the game's window and those kept with it)
end
-- (hotfix) a full page of ours open (not the fight menu's small popover at the plate): the right edge's pieces yield
function F.page_up()
    return F.pop ~= nil and not (F.pop == 'Actions' and not F.pins['pop_Actions']);
end
-- (hotfix) a piece's place (as last drawn) under the open page: not drawn while the page is up (the party list showed
-- through the Treasure page on the inner screen)
function F.under_page(ctx, id)
    if (not F.page_up()) then return false; end
    local r = F.mem_rects and F.mem_rects[id];
    if (not (r and r[3])) then return false; end
    local ok, x, y, w, h = pcall(F.pop_rect, ctx, F.pop);
    if (not (ok and x and w)) then return false; end
    return r[1] < x + w and x < r[1] + r[3] and r[2] < y + h and y < r[2] + r[4];
end
function F.right_edge_owner(ctx)
    local st = F.edge_frame(ctx);
    if (st) then return st.owner; end
    return F.gm_on() and 'gm' or nil;
end
do   -- (r17f logchat) the combined log and its columns (xi_ui_log); the open columns cover what is under them
    local okLg, Lg = pcall(require, 'xi_ui_log');
    F.Log = (okLg and type(Lg) == 'table') and Lg or nil;
    if (F.Log and F.Slots and F.Slots.covers) then F.Slots.covers.logsplit = true; end
end
local okFo, Follow = pcall(require, 'xi_ui_follow');
if (not okFo) then Follow = nil; end
F.Follow = Follow;
-- (r17f, Onzozo: "let the nameplate dynamically follow the target ... so I can just click") the drawer model's tap targets
-- over the monsters' heads (xi_ui_follow), the side chips staying as they are (the fallback when the camera's axes are
-- not known yet); never over our panels
function F.draw_follow(ctx, dl, sit)
    F.follow_n = 0;
    if (Follow == nil) then return 0; end
    if (Follow.chips) then for i = #Follow.chips, 1, -1 do Follow.chips[i] = nil; end end
    Follow.target_chip, Follow.mark = nil, nil;
    if (sit == 'talk' or sit == 'lifted' or sit == 'event' or sit == 'compose' or F.pop) then return 0; end
    local party = G.party();
    local me = party[1] and party[1].tidx or 0;
    if (me == 0) then return 0; end
    local avoid = F.follow_avoid or {};
    F.follow_avoid = avoid;
    for i = #avoid, 1, -1 do avoid[i] = nil; end
    for _, k in ipairs({ 'party', 'targets', 'capsule', 'job', 'fan', 'home', 'vitals', 'buffs', 'chat', 'pinned', 'cast' }) do if (rects[k]) then avoid[#avoid + 1] = rects[k]; end end
    if (F.plate_rect) then avoid[#avoid + 1] = F.plate_rect; end
    if (F.fan_rect) then avoid[#avoid + 1] = F.fan_rect; end   -- (last frame's: drawn after)
    if (F.chat_btn) then avoid[#avoid + 1] = { F.chat_btn[1] - 26, F.chat_btn[2] - 26, 52, 52 }; end   -- (last frame's)
    for _, c in ipairs((F.Log and F.Log.controls) or {}) do avoid[#avoid + 1] = c; end   -- (hot-burst) the chat drawer's tab and the feather
    for k, r in pairs(F.frame_rects or {}) do if (type(r) == 'table' and r[3] and k ~= 'follow') then avoid[#avoid + 1] = r; end end   -- (last frame's: the chat stack, drawn after)
    for _, b in ipairs(F.bubbles or {}) do if (b.rect and b.rect[3]) then avoid[#avoid + 1] = b.rect; end end
    if (F.PetBar and F.PetBar.rect) then avoid[#avoid + 1] = F.PetBar.rect; end   -- (r17f petbar) its capsule
    for _, a in ipairs(F.av or {}) do avoid[#avoid + 1] = a; end
    for _, a in ipairs(F.keepout or {}) do avoid[#avoid + 1] = a; end   -- (hot-island) nor under iOS's status corner
    for _, a in ipairs(F.game_keep or {}) do avoid[#avoid + 1] = a; end   -- (fixes 12-11b) never a chip over a game window
    for _, a in ipairs(F.gm_keep or {}) do avoid[#avoid + 1] = a; end   -- (hotfix gm) nor on the game-menu cluster
    -- the band's row and the home capsule (drawn after): everything from the row's top down
    local okb, _, by = pcall(F.board_rect, ctx);
    local _, hy = F.home_rect_of();
    local foot = (okb and by and (F.job_up or sit == 'engaged' or F.cfg.band_pin == true or F.tray_default())) and by or hy;
    avoid[#avoid + 1] = { 0, foot - 4, W, H - foot + 4 };
    local env = { W = W, H = H, PH = H, top = TOP + 4, me = me, tidx = ctx.tidx or 0, target = ctx.target, avoid = avoid, hit = hit,
        Tg = F.Targeting, now = G.now(), still = K.still or K.no_motion, npcs = F.cfg.npc_chips ~= false,
        town = (F.edge_frame and (F.edge_frame(ctx) or {}).town) or nil,   -- (hotfix tgt) in town: no chips until a tap
        flog = flog, on_tap = function (t, on)
            if (on) then flog('follow: ' .. tostring(t.name) .. ' (the target): its action'); F.target_act(ctx, t.kind or 'mob');
            else flog('follow: target ' .. tostring(t.name)); F.pick_target(ctx, t); end
        end };
    local n = 0;
    -- (r17f, Onzozo: "let the nameplate dynamically follow the target ... so I can just click") the drawer model's tap
    -- targets over the monsters' heads; (targeting) the target's marker in the picture whenever there is one
    if (F.cfg.follow ~= false and F.drawer) then n = Follow.draw(dl, env) or 0; end
    if (F.cfg.marker ~= false and Follow.marker) then Follow.marker(dl, env); end
    F.follow_n = n;
    return n;
end
-- (pg-loot) loot text beside the player (xi_ui_lootfloat): the player's projection the anchor (a stale frame, off the
-- screen, no camera: a fixed spot centre-right); clear of the target bar, the band / tray, the map panel and the stacks;
-- never a finger. /fullui loot float off: the old banner (fullui.lua's 0x0D2) and nothing here.
do local okLf, Lf = pcall(require, 'xi_ui_lootfloat'); F.LootFloat = (okLf and type(Lf) == 'table') and Lf or nil; end
function F.loot_on() return F.LootFloat ~= nil and F.cfg.loot_float ~= false and not F.broken.lootfloat; end
function F.loot_anchor(ctx)
    if (Follow == nil or not (xi and xi.ui and xi.ui.project)) then return nil; end
    local me = ctx.party and ctx.party[1] and ctx.party[1].tidx or 0;
    if (me == 0) then return nil; end
    local x, y, z = Follow.ent_pos(me);
    if (x == nil) then return nil; end
    local order = Follow.order or Follow.learn(me, nil);
    if (order == nil) then return nil; end
    local u, v, _, age = Follow.project(order, x, y, z, (Follow.HEAD or 2) * 0.6);
    if (u == nil or (age ~= nil and age > 0) or u < 0.05 or u > 0.95 or v < 0.1 or v > 0.95) then return nil; end
    return { u * W, v * (F.H_full or H) };
end
function F.draw_lootfloat(ctx, dl, sit)
    local LFm = F.LootFloat;
    if (LFm == nil or F.cfg.loot_float == false) then return 0; end
    if (#LFm.live == 0 and #LFm.queue == 0) then for i = #LFm.rects, 1, -1 do LFm.rects[i] = nil; end return 0; end
    -- (hot-stacks C) the stacks up: the floats enter the chat column at the bottom-left, one line each (LF.sink)
    if (F.Log and F.Log.side_live and F.Log.add_note) then
        return LFm.sink(G.now(), function (e, s, tone) return F.Log.add_note(s, tone, G.now()); end);
    end
    local avoid = F.loot_avoid or {};
    F.loot_avoid = avoid;
    for i = #avoid, 1, -1 do avoid[i] = nil; end
    for k, r in pairs(rects) do if (type(r) == 'table' and r[3] and k ~= 'chat') then avoid[#avoid + 1] = r; end end
    if (F.plate_rect) then avoid[#avoid + 1] = F.plate_rect; end
    if (F.home_rect) then avoid[#avoid + 1] = F.home_rect; end
    if (F.fan_rect) then avoid[#avoid + 1] = F.fan_rect; end
    if (F.moments and F.moments.rect) then avoid[#avoid + 1] = F.moments.rect; end   -- (floaticons) the defeat capsule
    if (F.pad_av) then for _, a in ipairs(F.pad_av) do avoid[#avoid + 1] = a; end end
    if (ctx.map_page and ctx.map_page.ov and ctx.map_page.ov_rects and ctx.map_page.ov_rects.panel) then avoid[#avoid + 1] = ctx.map_page.ov_rects.panel; end
    local okA, anchor = pcall(F.loot_anchor, ctx);
    return LFm.draw(dl, { W = W, H = H, M = M, top = TOP, now = G.now(), anchor = okA and anchor or nil, avoid = avoid,
        still = K.no_motion, snap = K.still });
end
-- (12-11e cpk, Onzozo: "right by construction") the combat column from the action packet (0x028) rather than its English:
-- xi_ui_combatfmt's packet path makes one row a result from the category, the message id and the ids' names; the game's
-- own line for it is then dropped (F.add_line, F.cdedupe; a line that came first is taken out here). An id the table
-- does not know makes no row, so its line shows as text, and is logged once. cfg.log_packets false: the text path only
do
    local okA, Ax = pcall(require, 'xi_action');
    local okC, Cf = pcall(require, 'xi_ui_combatfmt');
    if (okA and okC and type(Ax) == 'table' and type(Cf) == 'table' and Cf.from_record) then
        F.Cf = Cf;
        F.cdedupe = Cf.dedupe(3);
        local function item(id) local it = G.item(id); local n = it and it.Name and (it.Name[1] or it.Name[0]); return n and G.item_name(id) or nil; end
        local function mob(id) return G.res_string('monsters.abilities', id - 256) or G.res_string('monsters.abilities', id); end
        -- (GUESS: Ashita's ability table holds the job abilities 512 on from their packet ids; weapon skills as they are)
        local function ability(id) return G.ability_name(id + 512) or G.ability_name(id); end
        F.combat_R = {
            name = function (id, idx)
                local n = G.name_by_sid(id);
                if ((n == nil or n == '') and idx and idx > 0) then local e = G.entity(idx); n = (e and e.sid == id) and e.name or nil; end
                return n;
            end,
            spell = G.spell_name, ws = function (id) if (id < 256) then return G.ability_name(id); end return mob(id); end,
            ability = ability, mob = mob, item = item,
            pet = function (id) return ability(id) or mob(id); end,
        };
        function F.combat_packet(rec, now)
            if (F.cfg.log_packets == false or F.game_on('log')) then return 0; end
            if (not require('xi_ui_demo').chat_ok({ ch = 'battle' })) then return 0; end
            now = now or G.now();
            local rows, misses = Cf.from_record(rec, F.combat_R);
            -- (hot-stacks B) this action's status results: its game lines become one row (xi_ui_log L.act_open)
            local nst = 0;
            for _, t in ipairs(rec.targets or {}) do for _, r in ipairs(t.results or {}) do local m = Cf.MSG[r.message_id]; if (m and m[1] == 'status') then nst = nst + 1; end end end
            if (nst > 0 and F.Log and F.Log.act_open) then F.Log.act_open(nst, now); end
            for _, k in ipairs(misses) do Cf.note(k, flog, rec); end
            if (#rows == 0) then return 0; end
            F.combat = F.combat or {};
            for i = #F.combat, 1, -1 do   -- the game's line came before its packet: the row stands for it
                local c = F.combat[i];
                if (not c.pkt and now - c.t <= F.cdedupe.w) then
                    c.cf = c.cf or Cf.parse(c.e.text);
                    for _, p in ipairs(rows) do if (Cf.match(c.cf, p)) then table.remove(F.combat, i); break; end end
                end
            end
            for _, p in ipairs(rows) do
                F.cdedupe.packet(p, now);
                F.combat[#F.combat + 1] = { e = { ch = 'battle', text = Cf.text(p), pkt = true }, t = now, cf = p, pkt = true };
                if (p.ev == 'sc' and SC_EL[p.s]) then local els = {}; for _, el in ipairs(SC_EL[p.s]) do els[el] = true; end F.burst = { name = p.s, els = els, t = now }; end
            end
            while (#F.combat > 40) do table.remove(F.combat, 1); end
            return #rows;
        end
        Ax.on(function (rec) F.combat_packet(rec); end);
    end
end
local okPb, PetBar = pcall(require, 'xi_ui_petbar');   -- (r17f petbar) the pet's commands beside the band
F.PetBar = (okPb and type(PetBar) == 'table') and PetBar or nil;
local okJobs, Jobs = pcall(require, 'xi_ui_jobs');
if (not okJobs) then Jobs = nil; end
F.Jobs = Jobs;
-- (r17f) the windows Full UI draws itself (the job change): the host told once per change, so it keeps them hidden
-- (economy) the shop, trade, bazaar, delivery and auction sheets: xi_ui_market says which window is ours
do local okMk, Mk = pcall(require, 'xi_ui_market'); F.Market = (okMk and type(Mk) == 'table') and Mk or nil; end
do local okPk, Pk = pcall(require, 'xi_ui_itempick'); F.Pick = (okPk and type(Pk) == 'table') and Pk or nil; if (F.Pick) then F.Pick.flog = function (s_) flog(s_); end end end   -- (actions) the one item picker
-- (world-windows thread) the Mog House, storage, Config, the map's menus and the system prompts: xi_ui_world, by name
do local okW, Wm = pcall(require, 'xi_ui_world'); F.World = okW and Wm or nil; end
do local okR, Rm = pcall(require, 'xi_ui_router'); F.Router = (okR and type(Rm) == 'table') and Rm or nil; end
do local okG, Gm = pcall(require, 'xi_ui_menugate'); F.MenuGate = (okG and type(Gm) == 'table') and Gm or nil; end   -- (r17n) the game's menu by default
do local okC, Cm = pcall(require, 'xi_ui_choices'); F.Choices = (okC and type(Cm) == 'table') and Cm or nil; end
--[[ (r17n home point warp, Onzozo's recording 2026-12-09: "Travel to another home point" on our card handed him the
game's own menu) with the warps lane on, that option opens our Travel page (its "Warp from this Home Point" list and
cost card) over the open event instead of choosing it in the game: F.warp_hold keeps the page up while the event lasts
(an event otherwise closes every page), the game's menu stays claimed behind it (nothing chosen there), Back returns
to the card. A warp that reaches its zone closes the page. --]]
do local okW, Wp = pcall(require, 'xi_warp'); F.Warp = (okW and type(Wp) == 'table') and Wp or nil; end
F.warp_hold = nil;
-- the option that means "show me the destinations" at this warp NPC, or false
function F.warp_option(m, k)
    local Wp = F.Warp;
    if (not Wp or Wp.OFF or not m or not m.options or not m.options[k]) then return false; end
    local okE, ev = pcall(Wp.event);
    if (not okE or not ev) then return false; end
    local t = tostring(m.options[k].text or ''):lower();
    if (ev.kind == 'home') then return t:find('travel to another home point', 1, true) ~= nil; end
    return t:find('teleport', 1, true) ~= nil or t:find('travel', 1, true) ~= nil;
end
-- the hold: true while our Travel page stands in for the warp NPC's menu
function F.warp_holding()
    local h = F.warp_hold;
    if (not h) then return false; end
    local Wp = F.Warp;
    local okE, ev = pcall(Wp.event);
    if (F.pop ~= 'Travel' or not okE or not ev) then
        F.warp_hold = nil;
        local st = Wp and Wp.state;
        if (F.pop == 'Travel' and st and st.final and not st.failed) then F.pop = nil; end   -- (arrived: the page closes)
        if (F.flog) then F.flog('warp: Travel page released (' .. ((F.pop ~= 'Travel') and 'closed' or 'the event ended') .. ')'); end
        return false;
    end
    return true;
end   -- (fullui-choices) NPC menus   -- (router) every game window's route
--[[ (r17n travel) the menu in front is a Home Point's or a Survival Guide's: 'home' | 'guide' | nil. xi_warp's event
(the server's 0x034) first; when that was missed (a menu number not in its table, a packet before Full UI loaded), the
NPC targeted (its name, as the game shows it), else the NPC's last line (the game's own words at these two). Such a
menu is ALWAYS the game's own window with the docked cluster (Onzozo: "let's not worry about the teleports"). --]]
F.WARP_NPC = { { 'Home Point', 'home' }, { 'Survival Guide', 'guide' } };
F.WARP_SAID = { { 'home point', 'home' }, { 'survival guide', 'guide' }, { 'previous books visited', 'guide' } };
function F.warp_npc()
    if (F.Warp and F.Warp.event) then
        local okE, ev = pcall(F.Warp.event);
        if (okE and ev and (ev.kind == 'home' or ev.kind == 'guide')) then return ev.kind, 'event'; end
    end
    local tidx = F.ctx and tonumber(F.ctx.tidx) or 0;
    if (tidx ~= 0) then
        local okT, e = pcall(G.entity, tidx);
        local nm = okT and e and tostring(e.name or '') or '';
        for _, p in ipairs(F.WARP_NPC) do if (nm:sub(1, #p[1]) == p[1]) then return p[2], 'target'; end end
    end
    if (xi and xi.ui and xi.ui.fullui_talk) then
        local okS, _, say = pcall(F.fullui_talk);
        local s = (okS and type(say) == 'string') and say:lower() or '';
        for _, p in ipairs(F.WARP_SAID) do if (s:find(p[1], 1, true)) then return p[2], 'line'; end end
    end
    return nil;
end
-- the game draws this window itself, where it is, and takes its own input (the host's pass, as for a window whose rows
-- Full UI cannot name): the cluster beside it (F.draw_game_own). '' gives the window back. Once per change.
-- (r17n2) the host's last NPC line (who, say), its words from Full UI's own cleaned copy (xi_ui_chat Chat.talk_fix): the
-- r17n app's converter left the end code's "1" on it
function F.fullui_talk()
    local who, say = xi.ui.fullui_talk();
    local okc, Ch = pcall(require, 'xi_ui_chat');
    if (okc and type(Ch) == 'table' and Ch.talk_fix) then return Ch.talk_fix(who, say); end
    return who, say;
end
F.mg_pass = nil;
function F.pass_game(short)
    short = short or '';
    if (F.mg_pass == short or (short == '' and F.mg_pass == nil)) then return; end
    F.mg_pass = (short ~= '') and short or nil;
    if (xi and xi.ui and xi.ui.game_draws) then pcall(xi.ui.game_draws, short); end
    if (F.flog) then F.flog(short ~= '' and ('menus: ' .. short .. ' handed to the game (its own window, the cluster beside it)') or 'menus: hand-over ended'); end
end
-- (r17f integrator) confyn is the game's shared yes / no: Config's "Save these settings?" (xi_ui_world's alert) and an
-- NPC's yes / no (the prompts' talk card). When an NPC spoke before it (xi.ui.fullui_talk gives a speaker), the
-- talk card has it; else the world's alert.
function F.world_claims(name)
    if (not (F.World and F.World.claims(name))) then return false; end
    -- (router) a menu / alert of the world's with a row it cannot name is not claimed: the never-leak rule has it
    if (F.Router and F.cfg.router ~= false and F.World.items and F.World.rows) then
        local fam = F.World.family(name);
        if (fam == 'menu' or fam == 'alert') then
            local ok, rows = pcall(function () return F.World.rows(F.World.items(name)); end);
            if (ok and type(rows) == 'table') then for _, r in ipairs(rows) do if (not r.known) then return false; end end end
        end
    end
    if (F.World.short(name) == 'confyn' and xi and xi.ui and xi.ui.fullui_talk) then
        local ok, who = pcall(F.fullui_talk);
        if (ok and type(who) == 'string' and who ~= '') then return false; end
    end
    return true;
end
function F.claim_sync()
    if (F.Log and F.Log.pre) then pcall(F.Log.pre, F); end   -- (r17f logchat) the open log columns' layer
    local want = (Jobs and Jobs.claims(F.front)) and Jobs.short(F.front) or '';
    local Market = F.Market;
    if (Market) then
        F.market_sheet = Market.claims(F.front, G.now());
        if (want == '' and F.market_sheet) then want = tostring(F.front or ''):gsub('^menu%s+', ''):gsub('%s+$', ''); end
    end
    if (want == '' and F.world_claims(F.front)) then want = F.World.short(F.front); end
    -- (r17h) an NPC menu Full UI names whole is drawn by Full UI only: the host's own alert / tiles of it stand down
    -- (r17o) THE menu rule, once a frame, for the host and for our pages alike (xi_ui_menugate MG.sync): an NPC event menu
    -- is the game's own window with the cluster (xi.ui.game_draws), unless /fullui menus auto and every row of it read
    -- strictly and held still (xi.ui.menu_card: then our card, the host's own card never). Home Points / Survival Guides
    -- always the game's (known by the event, the NPC targeted or its line, never by rows). The host passes an event menu
    -- it is not told about by itself, from the first frame (modern.c ev_native).
    local fshort = tostring(F.front or ''):gsub('^menu%s+', ''):gsub('%s+$', '');
    if (F.mg_pass and fshort ~= '' and fshort ~= F.mg_pass) then F.mg_pass = nil; end
    local MGs, how = F.MenuGate, nil;
    local Chm = (F.Choices and F.cfg.router ~= false) and F.Choices.get() or nil;
    if (MGs and want == '' and fshort ~= '' and tostring(F.front or ''):find('^menu')) then   -- (a page's claim keeps it: the auction's yes / no)
        local wk = nil;
        if (Chm or fshort == 'query' or G.my_status() == 4) then wk = F.warp_npc(); end
        if (Chm or fshort == 'query' or wk) then
            local extra = { name = F.front };
            if (wk) then extra.always = (wk == 'home') and 'a Home Point: the game\'s own menu' or 'a Survival Guide: the game\'s own menu'; end
            MGs.flog = F.flog;
            how = MGs.sync(F.front, fshort, Chm, xi and xi.ui, F.pass_game, G.now(), extra);
        end
    end
    -- (r17q, Onzozo: "You still have the auction house like menu for weapons, scrolls, furnishing, food, others, back ...")
    -- the auction's selection windows no page of ours owns (auc2's categories, their sub-categories aucweapo /
    -- aucarmor / aucammo ..., auc3 / auc4, the listings auclist) are the game's own window with the cluster, as an NPC's
    -- menu is: the host's tiles of them never. auc1 (Bid / Sell / Sales Status) and the yes / no stay our pages (claimed)
    if (MGs and want == '' and how == nil and fshort:sub(1, 3) == 'auc' and tostring(F.front or ''):find('^menu')) then
        how = 'native';
        F.pass_game(fshort);
    end
    if (want == '' and how == 'card' and Chm and F.Choices.complete(Chm, F.route_win and F.route_win.items)) then want = fshort; end
    -- a hand-over of ours ends when the menu is no longer one the rule keeps the game's
    if (F.mg_pass and how ~= 'native' and not F.warp_npc()) then F.pass_game(''); end
    if (want == '' and F.warp_hold and F.claimed and F.claimed ~= '') then want = F.claimed; end   -- (r17n) the warp NPC's menu stays ours behind our Travel page
    if (F.claimed ~= want and xi and xi.ui and xi.ui.claim) then F.claimed = want; pcall(xi.ui.claim, want); end
    -- (r17f panels) the step gets the keys and the log too: X on the job list finishes with a second Escape, a pending
    -- choice the game never took is dropped (logged) after 3 s
    if (Jobs) then Jobs.step(F.front, G.now(), function (i) if (xi and xi.ui and xi.ui.pick) then pcall(xi.ui.pick, i); end end, press_key, flog); end
end
-- (router) the hand-built pages, registered on top of the archetypes: the first that says the window is its own has it
if (F.Router) then
    F.Router.register('jobs', { match = function () return Jobs ~= nil and Jobs.claims(F.front) == true; end });
    F.Router.register('market', { match = function () return F.Market ~= nil and F.market_sheet ~= nil and F.market_sheet ~= false; end });
    F.Router.register('world', { match = function () return F.world_claims(F.front); end });
    -- (fullui-choices) an NPC's menu the host named from the zone's dialog file: every option, a native list
    if (F.Choices) then
        F.Router.register('choices', { match = function (win) return F.Choices.complete(F.Choices.get(), win and win.items); end });
    end
end
local function draw_classic(ctx, dl)
    local name = F.front or '';
    -- (router) every game window that comes to Full UI's own drawing: its model, its route, recorded once
    -- (fullui.log "router: ..."). override: a page of ours; page: the archetype; original: the game's own window
    local route, own = nil, nil;
    if (F.Router and F.cfg.router ~= false and Gen) then
        local src = Gen.sim or ((F.World and F.World.claims(name) and F.World.items) and F.World.items(name)) or Gen.items();   -- (on the phone all three are xi.ui.items)
        local win = F.Router.from_items(src or { name = name }, name);
        -- the host's model when it has one (the text tap): the window in front, every row with the text the game painted
        if (not Gen.sim and xi and xi.ui and xi.ui.model) then
            local m = F.Router.model();
            if (m[1] and #(m[1].items or {}) >= #win.items) then win = m[1]; F.route_items = F.Router.to_items(win); else F.route_items = nil; end
        else F.route_items = nil; end
        route = F.Router.route(win);
        F.Router.record(flog, win, route);
        F.Router.last = { how = route.how, id = route.id, arch = route.arch, name = win.short, known = route.known, n = route.n };
        own = (route.how == 'override') and route.id or false;
        F.route_win = win;
    end
    -- (fullui-choices) a choice under way walks the game's cursor each frame (keys only once it has moved)
    local Ch = F.Choices;
    local ch_env = Ch and { now = G.now(), rows = F.route_win and F.route_win.items or nil, flog = flog, press = press_key,
        pick = function (i) if (xi and xi.ui and xi.ui.pick) then pcall(xi.ui.pick, i); end end } or nil;
    if (Ch and Ch.walk) then Ch.step(ch_env); end
    -- (r17n) the game's own menu with the docked cluster is the default for a selection menu (xi_ui_menugate): our
    -- card only for rows read strictly, the game's count, held still; Home Points / Survival Guides always the game's
    local MGt = F.MenuGate;
    if (MGt and route and Gen and (own == 'choices' or (not own and route.how == 'page' and route.n > 0 and route.arch ~= 'number' and route.arch ~= 'entry'))) then
        MGt.flog = flog;
        local rows, n_game, extra = {}, nil, { name = name };
        if (own == 'choices') then
            local m = Ch.get();
            for k = 1, #((m and m.options) or {}) do rows[k] = Ch.text(m, k, F.route_win and F.route_win.items) or ''; end
            n_game = #rows;   -- (the host placed every row against the menu's options: the count is the menu's)
            extra.loose = m and m.loose == true;
        else
            for k, it in ipairs((F.route_win and F.route_win.items) or {}) do rows[k] = it.text or ''; end
            local src = Gen.items();
            n_game = (src and #src > 0) and #src or #rows;
        end
        -- (Onzozo: "let's not worry about the teleports": always, warps on or off; r17n travel: known by the event, the
        -- NPC targeted or its line, so a missed packet never puts our card over it)
        local wk, wby = F.warp_npc();
        if (wk) then
            extra.always = ((wk == 'home') and 'a Home Point: the game\'s own menu' or 'a Survival Guide: the game\'s own menu') .. ((wby ~= 'event') and (' (by its ' .. wby .. ')') or '');
        end
        -- (r17o) an NPC menu was decided this frame by claim_sync (MG.sync, the one rule): its verdict, not a second count
        local how = (own == 'choices') and MGt.verdict(name) or nil;
        if (how == nil) then how = MGt.decide(name, rows, n_game, G.now(), extra); end
        -- (r17n travel) a Home Point / Survival Guide: the game draws its own window where it is (the host's pass), not
        -- the host's lifted tiles of it; every depth of the menu the same window and cluster
        -- (r17n merge) the same for any menu the gate keeps native: the host's own tiles of it would be a card again
        if (how == 'native') then F.pass_game((tostring(name):gsub('^menu%s+', ''):gsub('%s+$', ''))); end
        if (how == 'native') then return F.draw_original(ctx, dl, name); end
        if (how == 'wait') then return; end
    end
    if (own == 'choices' and Gen) then
        local m = Ch.get();
        local x, _, w, _ = F.classic_rect();
        local bottom = (F.land and F.pad_top < H) and (F.pad_top - 8) or (H - 22);
        if (F.land) then bottom = math.min(H - 34, (F.strip_top or H) - 8); end
        Gen.draw(dl, { x = x, w = w, bottom = bottom, top = TOP + 8, material = material, hit = hit, flog = flog, name = name,
            title = (m.title ~= '' and #m.options > 3) and 'Choose one' or nil, press = press_key, arch = (#m.options <= 3) and 'confirm' or 'list',
            items = Ch.items(m, ch_env.rows, name),
            page = (F.cfg.router ~= false) and F.Page or nil, penv = { W = W, H = H, m = M, material = function (d, px, py, w_, h_, r) material(d, px, py, w_, h_, r, 248); end },
            W = W, H = H, land = F.land, hit_screen = hit_screen, event = (ctx.status or G.my_status()) == 4,
            claim = F.Slots and F.Slots.claim or nil,
            asked = function ()   -- (the NPC who asked: the talk card's speaker; the question is the menu's own)
                if (not (xi and xi.ui and xi.ui.fullui_talk)) then return nil; end
                local ok, who = pcall(F.fullui_talk);
                return m.title, (ok and type(who) == 'string') and who or nil;
            end,
            pick = function (item, title)
                K.haptic('light');
                if (F.warp_option(m, item)) then   -- (r17n) our destinations list, nothing chosen in the game
                    flog('choices: ' .. tostring(title) .. ' -> our Travel page (warp list)');
                    F.warp_hold = { at = ch_env.now };
                    F.open('Travel', F.ctx);
                    return;
                end
                if (not Ch.confirm(m, item, ch_env.now)) then flog('choices: ' .. tostring(title) .. ' armed: tap again to choose'); pcall(Toast.push, { kind = 'info', who = tostring(title), text = 'Tap it again to choose', ttl = 4 }); return; end
                flog('choices: tapped ' .. tostring(title)); Ch.choose(item, ch_env);
            end,
            show_original = function (force) F.show_original(ctx, name, force); end });
        return;
    end
    if (own == 'jobs' or (own == nil and Jobs and Jobs.claims(name))) then
        local foot = (F.land and F.pad_top < H) and (F.pad_top - 8) or (H - 22);
        K.layer = 'jobs';   -- (its block: F.draw, after the classic test)
        Jobs.draw(dl, { W = W, H = H, top = TOP + 4, foot = foot, m = M, left = F.cfg.left == true, hit = hit, material = material, flog = flog,   -- (m: the margin, the island's side turned)
            front = name, now = G.now(), press = press_key, page = (F.cfg.router ~= false) and F.Page or nil,
            pick = function (i) if (xi and xi.ui and xi.ui.pick) then pcall(xi.ui.pick, i); end end });
        K.layer = nil;
        return;
    end
    if (F.cfg.classic_always[name] or (ctx.classic_pass and G.now() < ctx.classic_pass)) then classic_show(); return; end
    if (own == 'world' or (own == nil and F.world_claims(name))) then return F.draw_world(ctx, dl, name); end
    local x, _, w, _ = F.classic_rect();
    if (own == 'market' or (own == nil and F.Market and F.market_sheet)) then   -- (economy) ours: the shop's sheet in the generic list's place
        local mbottom = (F.land and F.pad_top < H) and (F.pad_top - 8) or (H - 22);
        if (F.land) then mbottom = math.min(H - 34, (F.strip_top or H) - 8); end
        -- (actions) the item picker a sheet opened ("Change items", "Send an item") stands in its sheet's place, in the frame
        if (F.Pick and F.Pick.active(F.market_sheet)) then
            local pt = TOP + 8;
            hit(x, pt, w, mbottom - pt);
            F.Pick.draw_page(dl, { W = W, H = H, m = M, rect = { x, pt, w, mbottom - pt }, claim = F.Slots and F.Slots.claim or nil,
                material = function (d, px, py, w_, h_, r) material(d, px, py, w_, h_, r, 248); end }, ctx);
            return;
        end
        local okN, Nat = pcall(require, 'xi_ui_native');
        local nat = (okN and type(Nat) == 'table' and Nat.use('lists')) and Nat or nil;
        F.Market.draw(dl, { x = x, w = w, bottom = mbottom, top = TOP + 8, material = material, hit = hit, flog = flog, nat = nat, name = name,
            page = (F.cfg.router ~= false) and F.Page or nil,   -- (router) the sheet in the one page frame
            press = press_key, now = G.now(), show_original = function (force) F.show_original(ctx, name, force); end,
            pick = function (i) if (xi and xi.ui and xi.ui.pick) then pcall(xi.ui.pick, i); end end }, F.market_sheet);
        return;
    end
    local bottom = (F.land and F.pad_top < H) and (F.pad_top - 8) or (H - 22);
    if (F.land) then bottom = math.min(H - 34, (F.strip_top or H) - 8); end
    if (Gen == nil) then classic_show(); return; end
    if (F.cfg.windows == 'game') then return F.draw_original(ctx, dl, name); end   -- (curate) Customize: Other game windows, the game's own
    if (route and route.how == 'original' and route.n > 0) then return F.draw_original(ctx, dl, name); end   -- (router) the never-leak rule
    local okN, Nat = pcall(require, 'xi_ui_native');
    local nat = (okN and type(Nat) == 'table' and Nat.use('lists')) and Nat or nil;
    local grec = Gen.draw(dl, { x = x, w = w, bottom = bottom, top = TOP + 8, material = material, hit = hit, flog = flog, nat = nat, name = name,
        title = pretty(name), press = press_key,
        arch = route and route.arch or nil,
        items = F.route_items,   -- (the model's rows, when the host gives the model)
        page = (F.cfg.router ~= false) and F.Page or nil, penv = { W = W, H = H, m = M, material = function (d, px, py, w_, h_, r) material(d, px, py, w_, h_, r, 248); end },   -- (router) the List archetype's frame
        -- (r17f, lane prompts) the cards (xi_ui_prompts) want the screen (the alert's scrim), the event and the slots
        W = W, H = H, land = F.land, hit_screen = hit_screen, event = (ctx.status or G.my_status()) == 4,
        claim = F.Slots and F.Slots.claim or nil,
        asked = function ()   -- (r17f) the NPC's last line before the window (the talk card's source), its last sentence; and who said it
            if (not (xi and xi.ui and xi.ui.fullui_talk)) then return nil; end
            local ok, who, say = pcall(F.fullui_talk);
            if (not ok or type(say) ~= 'string') then return nil; end
            local last = say:match('([^\n]+)%s*$') or say;
            return last, (type(who) == 'string') and who or nil;
        end,
        pick = function (item, title) flog('generic: chose ' .. tostring(title) .. ' (item ' .. tostring(item) .. ') of ' .. name); K.haptic('light');
            if (xi and xi.ui and xi.ui.pick) then pcall(xi.ui.pick, item); end end,
        show_original = function (force) F.show_original(ctx, name, force); end });
    if (type(grec) == 'table' and grec.handback) then return F.draw_original(ctx, dl, name); end   -- (r17n) no card without words
end

-- (router) the game's own window as it is (no drawer opened, nothing squeezed), and one Back of ours (the game's cancel)
-- (r17i, Onzozo on the r17h phone: the op-credit menus came up as the game's own and "the D-pad is covering the
-- selections") a window the host leaves to the game (its rows unnamed: "drawn by the game, not lifted") takes direct row
-- taps as the router's original does: the first moves the cursor, a second (or a tap on the highlighted row) chooses,
-- through the host's instance-bound, range-checked pick; our Back over it. Only while Full UI is on and nothing of ours
-- (a sheet, the menu, the classic lift) has the window
-- (hotfix gm, xi_ui_gmguard) once a frame, after the situation and the sheet are known: is a window the game draws and
-- takes the cursor in at the front (rows read or not, however it was opened)? F.gm_front; a page of ours opened before
-- it came to front is put away; the keep-off recomputed with it (the HUD drawn after this keeps off it and the cluster)
do local okGd, Gd = pcall(require, 'xi_ui_gmguard'); F.GmGuard = okGd and Gd or nil; end
-- (hotfix fix2, Onzozo's 13:56 phone: playermo replaced by our fan AND the cluster, a keep-off left behind, the right edge
-- flickering) ONE owner per window, decided once: the window the host replaced with a page of ours (xi.ui.lifted's page,
-- the fan for the action menu) is ours while it is in front, never the cluster's, rowtap's or the keep-off's. The action
-- menus the host always replaces (FU_REPLACE's "Actions" rows, the chain's "closed too") are ours too unless the player
-- asked for the game's own (its "Game menu" row, F.game_menu_at, the host's 3 s)
F.REPLACED_ALWAYS = { playermo = true, attackmo = true };
F.now = function () return G.now(); end
function F.own_note(page)
    local n = F.GmGuard and F.GmGuard.short(F.front) or tostring(F.front or '');
    if (type(page) == 'string' and n ~= '') then F.owned = { name = n, page = page }; return; end
    if (F.owned and F.owned.name ~= n) then F.owned = nil; end
end
function F.replaced_ours(n)
    if (n == nil or n == '') then return false; end
    if (F.owned and F.owned.name == n) then return true; end
    return F.REPLACED_ALWAYS[n] == true and not (F.game_menu_at and G.now() - F.game_menu_at < 3);
end
F.GM_HOLD = 2;   -- (hotfix fix2) frames a game window is in front before the cluster comes (a window the host closes at once: none)
function F.gm_guard(ctx, sit, classic)
    local Gd, was = F.GmGuard, F.gm_front;
    F.gm_front = nil;
    if (Gd and not classic and xi and xi.ui and xi.ui.items) then
        local okI, t = pcall(xi.ui.items);
        local okW, wins = false, nil;
        if (xi.ui.windows) then okW, wins = pcall(xi.ui.windows); end
        local shown, sname;
        if (xi.ui.game_shown) then local okS, a, b = pcall(xi.ui.game_shown); if (okS) then shown, sname = a, b; end end
        local okD, Drive = pcall(require, 'xi_ui_drive');
        local lifted = sit == 'lifted' or sit == 'talk';
        local ok, d = pcall(Gd.decide, { items = okI and t or nil, front = F.front, shown = shown, shown_name = sname, wins = okW and wins or nil,
            failed = F.release_failed ~= nil and F.game_window ~= nil and F.game_window == F.front,
            busy = okD and type(Drive) == 'table' and Drive.busy and Drive.busy() or false,
            ours = function (n) return lifted or F.replaced_ours(n) or F.page_owns(n) or F.world_claims(F.front) or F.warp_hold ~= nil; end });
        F.gm_front = ok and d or nil;
        -- (fix2: one owner) a replaced window is ours; the action menus (playermo, attackmo) ALWAYS, game_draws too (Onzozo's
        -- 14:12 phone: the battle menu "opened from the game's own window under it" came up as the cluster): our fan
        local gf = F.gm_front;
        if (gf and (F.REPLACED_ALWAYS[gf.short] and F.replaced_ours(gf.short) or (gf.why ~= 'game_draws' and F.replaced_ours(gf.short)))) then
            if (F.REPLACED_ALWAYS[gf.short] and gf.why == 'game_draws' and F.fan_for ~= gf.short and F.drawer and F.cfg.fan ~= false) then
                flog('the game\'s own ' .. gf.short .. ' in front: our fan instead (never the cluster)');
                F.fan_open = true;
            end
            F.fan_for = gf.short;
            F.gm_front = nil;
        elseif (gf == nil or not F.REPLACED_ALWAYS[gf.short]) then F.fan_for = nil; end
    end
    -- (hotfix fix2) hysteresis: the window in front F.GM_HOLD frames running before it is the cluster's (a window shown
    -- and closed in one frame never flips the right edge); gone: off the same frame, the cluster and the keep-off with it
    local cand = F.gm_front;
    if (cand and was == nil) then
        if (F.gm_pend and F.gm_pend.short == cand.short) then F.gm_pend.n = F.gm_pend.n + 1; else F.gm_pend = { short = cand.short, n = 1 }; end
        if (F.gm_pend.n < F.GM_HOLD) then F.gm_front = nil; end
    else
        F.gm_pend = nil;
    end
    if (F.gm_front == nil and was ~= nil) then F.gm_frame = nil; end   -- (gm_on() off this frame: no cluster, no keep-off after "gone")
    local d = F.gm_front;
    if (d and (was == nil or was.short ~= d.short)) then F.gm_since = G.now(); flog(('gamemenu: %s in front, the game\'s own (%s, %d rows): the menu session\'s (the host\'s Touch Controller)'):format(d.short, d.why, d.rows or 0)); end
    if (d == nil and was) then flog('gamemenu: ' .. was.short .. ' gone'); end
    if (d and F.pop and not F.warp_hold and Gd.stale(F.open_t, F.gm_since)) then   -- (as the warps' below: a page left over is put away)
        flog('menus: ' .. tostring(F.pop) .. ' page put away: the game\'s ' .. d.short .. ' in front');
        F.pop, F.search = nil, nil;
    end
    F.keep_now();
end
-- the host's clip of the game's layer for the window in front (Gd.clip), in the layer's pixels; nil with none
function F.gm_clip(mm)
    local d = F.gm_front;
    if (not (d and d.win and F.GmGuard and type(mm) == 'table')) then return nil; end
    return F.GmGuard.clip(d.win, tonumber(mm.mw), tonumber(mm.mh));
end
-- the cluster's place (last drawn) while the guard's window is in front: every other piece of ours yields to it
function F.gm_extra()
    local r = F.gm_front and F.gm_on() and F.gm_rect or nil;
    if (not r) then return nil; end
    return { { r[1] - 4, r[2] - 4, r[3] + 8, r[4] + 8, name = 'cluster' } };
end

function F.draw_game_own(ctx, dl, sit)
    -- (r17n travel) a Home Point / Survival Guide's menu in front: a page of ours over it (the Travel page, the Menu) is
    -- put away, so the game's window and its cluster are what the player sees (never a page over it, never stuck)
    if (F.pop and xi and xi.ui and xi.ui.items and not F.warp_hold) then
        local okP, tp = pcall(xi.ui.items);
        if (okP and type(tp) == 'table' and tp.game_draws == true and #tp > 0 and F.warp_npc()) then
            flog('menus: ' .. tostring(F.pop) .. ' page put away: the ' .. tostring(F.warp_npc() == 'home' and 'Home Point' or 'Survival Guide') .. '\'s own menu in front');
            F.pop = nil;
        end
    end
    -- (hotfix gm) whether the game's window is in front is F.gm_guard's (once a frame, one rule): rows read or not
    local d = F.gm_front;
    if (F.pop or d == nil or not (xi and xi.ui and xi.ui.items)) then
        if (F.game_own and d == nil) then flog('rowtap: ' .. tostring(F.game_own) .. ' gone'); end
        F.game_own = nil; return;
    end
    local okI, t = pcall(xi.ui.items);
    if (not (okI and type(t) == 'table')) then t = {}; end
    local short = d.short;
    if (F.game_own ~= short) then
        F.game_own = short; flog('rowtap: ' .. short .. ' is the game\'s own (' .. tostring(d.rows) .. ' rows, ' .. tostring(d.why) .. '): the menu session, direct taps on');
        -- (r17n) the host left it to the game because a card would have had no words (a system message read blank)
        if (type(t.handback) == 'string' and t.handback ~= '') then
            local okF, Fb = pcall(require, 'xi_ui_fallback');
            if (okF and type(Fb) == 'table' and Fb.note) then pcall(Fb.note, 'handback', short, t.handback); end
        end
    end
    return F.draw_original(ctx, dl, short);
end

function F.draw_original(ctx, dl, name)
    classic_show();
    Gen.clear(); Gen.drawn = nil;
    local now = G.now();
    local RT, GMn = F.RowTap, F.GameMenu;
    -- the window's rows on the screen (xi_ui_rowtap), when the host maps its layer
    local rows, t, short = {}, nil, '';
    if (RT and xi and xi.ui and xi.ui.items and xi.ui.menu_map) then
        local okI, ti = pcall(xi.ui.items);
        local okM, mm = pcall(xi.ui.menu_map);
        if (okI and type(ti) == 'table') then t = ti; short = tostring(ti.name or ''):gsub('^menu%s+', ''):gsub('%s+$', ''); end
        if (okI and okM and short ~= '') then rows = RT.rows(ti, mm, W, H); end
    end
    F.orig_rows = rows;
    F.gm_frame = K.frame_no;
    if (F.Core and F.Core.pending) then F.Core.frame(short, F.core_cursor(), now, flog, F.core_hint); end   -- (fixes 12-11b) the last key's result
    -- (hot-flap, Onzozo's 18:15 phone) no arrow / OK / Back cluster and no Back pill, in any state: the game's own window in
    -- front is the host's game menu session's (host/fu_session.h: the Touch Controller comes up for it). Nothing here
    -- presses a key or sends a command for it; the window's own rows still take a direct tap (F.gm_window)
    -- (r17j) the window's own rect (the host's, else its rows' with the frame round them): the cluster never on it,
    -- and our chat button / grip / fan off it (F.gm_win, read by them next frame)
    local win = GMn and GMn.win_rect(rows, t, W, H) or nil;
    -- (fixes 12-11b) the window's own frame from the game's window list (its title, its slots), not its rows alone
    for _, k in ipairs(F.game_keep or {}) do if (k.name == short) then win = { k[1], k[2], k[3], k[4] }; end end
    F.gm_win = win;
    if (win and RT and short ~= '' and xi.ui.row_tap) then F.gm_window(dl, short, rows, win, now); end
    F.gm_rect = nil;   -- (hot-flap) no cluster: nothing of ours yields to a cluster's place
end

-- (r17j) the game's window itself takes the finger: a tap on a row moves the cursor there (a second chooses, as r17g's
-- direct taps), a tap just above / below the rows steps one, a vertical drag steps one row per row height (never a
-- choice); the window in front changing stops it (GM.drag's memory is the window's)
-- (r17j) the cluster up this frame or the last (the fan, the chat button and its grip are drawn before it)
function F.gm_on() return F.GameMenu ~= nil and F.gm_frame ~= nil and (K.frame_no - F.gm_frame) <= 1; end
-- a rect on the game's window while the cluster is up (the chat button, the log's grip keep off it)
function F.gm_covers(x, y, w, h)
    local r = (F.gm_front ~= nil and F.gm_on()) and F.gm_win or nil;   -- (fix2, blips: this frame's window only, never last frame's cluster)
    if (r ~= nil and x < r[1] + r[3] and r[1] < x + w and y < r[2] + r[4] and r[2] < y + h) then return true; end
    return F.Keep ~= nil and (F.Keep.hits({ x, y, w, h }, F.game_keep) ~= nil or F.Keep.hits({ x, y, w, h }, F.gm_keep) ~= nil);   -- (fixes 12-11b) and every game window kept (hotfix gm: and the cluster)
end
-- (fixes 12-11b, xi_ui_keep) the game's windows this frame: the one in front left to the game and those it opened (the
-- trade's item list, gil box, item card) while the cluster is up; the game's own chat window whenever it is switched on
do local okK, Kp = pcall(require, 'xi_ui_keep'); F.Keep = okK and Kp or nil; end
F.mem_rects = {};
function F.keep_now()
    F.game_keep = {};
    F.gm_keep = F.gm_extra() or {};   -- (hotfix gm) the cluster's place: every other piece of ours yields to it
    if (F.Keep == nil or not (xi and xi.ui and xi.ui.windows and xi.ui.menu_map)) then return; end
    local menu, log = F.gm_front ~= nil, F.game_on('log');   -- (hotfix gm; fix2: the guard's window THIS frame only, never a frame late)
    local gparty, gtarget, gbuffs = F.game_on('party'), F.game_on('target'), F.game_on('buffs');   -- (12-11d)
    if (not menu and not log and not gparty and not gtarget and not gbuffs) then return; end
    local okW, wins = pcall(xi.ui.windows);
    local okM, mm = pcall(xi.ui.menu_map);
    if (okW and okM) then F.game_keep = F.Keep.rects(wins, mm, W, H, { menu = menu, log = log, party = gparty, target = gtarget, buffs = gbuffs, clip = F.gm_front ~= nil and F.gm_clip(mm) or nil, front = F.gm_front and F.gm_front.short or nil }); end   -- (fix2, blips: the clip with the guard's window only, never a one-frame one)
    if (F.screen_kept ~= F.screen) then F.screen_kept = F.screen; F.mem_rects = {}; end
    local names = {};
    for _, k in ipairs(F.game_keep) do names[#names + 1] = k.name; end
    local sig = table.concat(names, ',');
    if (sig ~= F.keep_sig) then F.keep_sig = sig; if (sig ~= '') then flog('keep off the game\'s windows: ' .. sig); end end
end
-- (hot-kmenu, Onzozo: the Kraken card's corner over the action tray) the card open is the one thing in its place: the
-- action tray is put away while it is open (back as it was when it shuts) and every other piece of ours it would
-- cover (its rect when last drawn: the target chips with their capsule and next-target button, the target bar, the
-- buffs ...) waits, as for a kept game window
function F.side_covers(id)
    local cd = F.side_open and F.side_card_last or nil;
    if (cd == nil) then return false; end
    local function on(r) return r ~= nil and r[3] ~= nil and r[1] < cd[1] + cd[3] and cd[1] < r[1] + r[3] and r[2] < cd[2] + cd[4] and cd[2] < r[2] + r[4]; end
    if (on(F.mem_rects[id] or (id == 'plate' and F.plate_rect) or nil)) then return true; end
    if (id == 'targets' and (on(F.mem_rects.capsule) or on(F.mem_rects.nexttgt))) then return true; end
    return false;
end
function F.side_tray_off() return F.side_open == true and F.side_on() and F.side_card_last ~= nil; end
-- a piece of ours (its rect when last drawn) over a kept game window: not drawn this frame
function F.kept(id)
    if (F.side_covers(id)) then return true; end   -- (hot-kmenu) under the open Kraken card
    if (F.Keep == nil) then return false; end
    local r = F.mem_rects[id] or (id == 'plate' and F.plate_rect) or nil;
    if (id ~= 'vitals' and id ~= 'plate' and F.Keep.hits(r, F.gm_keep) ~= nil) then return true; end   -- (hotfix gm) on the cluster's place (it keeps off those two itself)
    if (F.game_keep == nil or #F.game_keep == 0) then return false; end
    -- (fix2, the phone gate: the Records of Eminence over socialme / quest00) our own bars give way only to the window in
    -- front (and the chat window), never to the menus left open under it
    if (id == 'vitals' and F.gm_front ~= nil) then
        local fs = F.gm_front.short;
        for _, k in ipairs(F.game_keep) do if ((k.name == fs or k.name == 'logwindo' or k.name == nil) and F.Keep.hits(r, { k }) ~= nil) then return true; end end
        return false;
    end
    return F.Keep.hits(r, F.game_keep) ~= nil;
end
-- the foot of the bottom row in a column: lifted over a kept window under it (the game's chat window)
function F.keep_foot(foot, x0, x1)
    if (F.Keep == nil or F.game_keep == nil or #F.game_keep == 0) then return foot; end
    return F.Keep.foot(foot, F.game_keep, x0, x1);
end

function F.gm_window(dl, short, rows, win, now)
    local RT, GMn = F.RowTap, F.GameMenu;
    F.orig_tap = F.orig_tap or {};
    F.gm_st = F.gm_st or {};
    local st = F.gm_st;
    hit(win[1], win[2], win[3], win[4]);   -- (the tap is the game's window's, not the picture's)
    local z = K.zone('##fu_gm_win', win[1], win[2], win[3], win[4]);
    local rh = 0;
    for _, r in ipairs(rows) do rh = math.max(rh, r.h); end
    if (z.active and z.moved and z.axis == 'y') then
        local n = GMn.drag(st, short, z.dy, rh);
        if (n ~= 0) then F.gm_step(short, n, rows); end
    elseif (not z.active) then GMn.drag_end(st); end
    if (z.tap) then
        local hitrow;
        for _, r in ipairs(rows) do if (K.inside(z.tap, r.x, r.y, r.w, r.h)) then hitrow = r; end end
        if (hitrow) then
            local only = RT.tap(F.orig_tap, short, hitrow, now);
            local okT, done = pcall(xi.ui.row_tap, short, hitrow.item, only);
            flog(('rowtap: %s, item %d, %s'):format(short, hitrow.item, (okT and done) and (only and 'moved' or 'confirmed') or ('refused (' .. tostring(okT and 'the host said no: another window in front, or not its item' or done) .. ')')));
            K.haptic('light');
        else
            local e = GMn.edge(rows, z.tap);
            if (e) then F.gm_step(short, (e == 'down') and 1 or -1, rows); end
        end
    end
end

-- steps the game's cursor n rows (the guarded arrows), only while `short` is still the window in front
function F.gm_step(short, n, rows)
    local okI, t = pcall(xi.ui.items);
    local now_name = (okI and type(t) == 'table') and tostring(t.name or ''):gsub('^menu%s+', ''):gsub('%s+$', '') or '';
    if (now_name ~= short) then flog('rowscroll: ' .. short .. ' no longer in front (' .. now_name .. '): stopped'); if (F.gm_st) then F.gm_st.drag_name = nil; end return 0; end
    local from = 0;
    for i, r in ipairs(rows or {}) do if (r.cursor) then from = i; end end
    local key = (n > 0) and 'down' or 'up';
    for _ = 1, math.abs(n) do press_raw(key); end
    flog(('rowscroll: %s, %d, %d'):format(short, from, from + n));
    K.haptic('light');
    return n;
end

-- what the cluster keeps clear of: the window always; the vitals, target bar, clock corner, home capsule / pad handle
-- and the pad's parts (hard); the rest of this frame's HUD where there is room (soft)
function F.gm_cluster(ctx, dl, name, t, rows, win, now, short)
    local GMn = F.GameMenu;
    local hard = { { 0, 0, W, TOP } };   -- (the clock / status corner: the safe area's top strip)
    local vit, pl = rects.vitals or (F.mem_rects or {}).vitals, F.plate_rect or (F.mem_rects or {}).plate;   -- (hotfix gm) as last drawn: the place holds still
    if (vit and not (F.Keep and F.Keep.hits(vit, F.game_keep))) then hard[#hard + 1] = vit; end
    if (pl and not (F.Keep and F.Keep.hits(pl, F.game_keep))) then hard[#hard + 1] = pl; end
    if (F.home_rect_of) then local hx, hy, hw, hh = F.home_rect_of(); hard[#hard + 1] = { hx - 46, hy - 4, hw + 92, hh + 8 }; end   -- (with its pad handle either side)
    if (F.pad_handle) then hard[#hard + 1] = F.pad_handle; end
    for _, r in ipairs(F.av or {}) do if (r[4] < H - 1) then hard[#hard + 1] = r; end end
    for _, r in ipairs(F.game_keep or {}) do hard[#hard + 1] = r; end   -- (fixes 12-11b) every game window kept: the item list beside the trade too
    -- (hotfix, the cover mid-fight: Back and Down sat on the action bar's Sleep / Cascade) the action bar and the bottom
    -- bar as drawn this frame: the cluster takes a free spot off them; where none is, the bar yields (F.band_yields)
    if (rects.job) then hard[#hard + 1] = rects.job; end
    if (F.bar_rect and not F.home_hidden) then hard[#hard + 1] = F.bar_rect; end
    -- (hotfix gm) no soft list: the rest of the HUD yields to the cluster (F.gm_keep), never the other way
    local soft = {};
    F.gm_st = F.gm_st or {};
    local foot = H - 8;
    if (F.land and F.pad_top and F.pad_top < H) then foot = F.pad_top - 8; end
    local r = GMn.draw(dl, { K = K, W = W, H = H, M = M, top = TOP, foot = foot, win = win, hard = hard, soft = soft,
        lr = GMn.wants_lr(t, rows), st = F.gm_st, now = now, name = name, hit = hit, material = material, flog = flog,
        press = function (k)
            if (F.Core) then F.Core.press(short, k, F.core_cursor(), now); end   -- (fixes 12-11b) traced: what it did
            if ((k == 'up' or k == 'down') and short ~= '') then return F.gm_step(short, (k == 'down') and 1 or -1, F.orig_rows); end
            press_raw(k);
        end,
        back = function () if (F.Core) then F.Core.press(short, 'escape', F.core_cursor(), now); end flog('router: Back on the game\'s own ' .. tostring(name)); press_key('escape'); end });
    F.gm_rect = r;
    F.gm_hard = hard;
    if (r and F.Slots) then F.Slots.claim('prompt', r[1], r[2], r[3], r[4]); end
    if (r and F.Router and F.Router.last) then   -- (the router's Back: the cluster's)
        for _, b in ipairs((GMn.last and GMn.last.btns) or {}) do if (b[1] == 'escape') then F.Router.last.back = { b[2], b[3], b[4], b[5] }; end end
    end
end

-- (world-windows thread) xi_ui_world's sheet where the safety net's would be: the same place, the same ways out
function F.draw_world(ctx, dl, name)
    if (Gen) then Gen.clear(); end   -- (r17g) the safety net is not up under a world sheet (none of its state left over)
    local x, _, w, _ = F.classic_rect();
    local bottom = (F.land and F.pad_top < H) and (F.pad_top - 8) or (H - 22);
    if (F.land) then bottom = math.min(H - 34, (F.strip_top or H) - 8); end
    local okN, Nat = pcall(require, 'xi_ui_native');
    local nat = (okN and type(Nat) == 'table' and Nat.use('lists')) and Nat or nil;
    local r = F.World.draw(dl, { x = x, w = w, bottom = bottom, top = TOP + 8, material = material, hit = hit, flog = flog, nat = nat, name = name,
        glass = (F.Theme and F.Theme.name ~= 'dark') and F.Theme.glass or nil,   -- (Dark glass: the material every sheet has)
        press = press_key, text_entry = F.text_entry,   -- (a typing window's field: the compose bar)
        page = (F.cfg.router ~= false) and F.Page or nil,   -- (router) the sheet in the one page frame
        pick = function (item, title) flog('world: chose ' .. tostring(title) .. ' (item ' .. tostring(item) .. ') of ' .. name); K.haptic('light');
            if (xi and xi.ui and xi.ui.pick) then pcall(xi.ui.pick, item); end end,
        show_original = function (force) F.show_original(ctx, name, force); end });
    if (r and r.rect and F.Slots) then F.Slots.claim((r.family == 'alert') and 'prompt' or 'sheet', r.rect[1], r.rect[2], r.rect[3], r.rect[4]); end
    if (r and r.family == 'alert') then F.alert_frame = K.frame_no; end   -- (hotfix tgt) a yes / no up: the right edge's prompt
    return r;
end

-- (r17f) a cutscene: the HUD waits; one small pill at the top right brings it back for the rest of the scene
local function draw_event_pill(ctx, dl)
    local C = K.C;
    local label = 'Controls';
    local pw = K.tw(label, 13, 'semibold') + 28;
    local x, y = W - M - pw, TOP;
    hit(x, y, pw, 30);
    material(dl, x, y, pw, 30, 15, 200);
    K.text(dl, x + 14, K.vc(y, 30, 13), 13, C.label, label, 'semibold');
    local z = K.zone('##fu_event_pill', x, y, pw, 30);
    if (K.hit(z, 'tap', x, y, pw, 30)) then F.event_show = true; flog('cutscene: the HUD shown by hand'); K.haptic('light'); end
    F.event_pill = { x, y, pw, 30 };
end

-- (round 10) the first-run tips: four cards over a dimmed picture, once a character (Layout: again)
local COACH = {
    { 'target', 'Your target, up top', 'The plate shows what you have targeted. Tap it for the fight menu.' },
    { 'bolt', 'Your actions, in the dock', 'Tap to use one, long press to keep it. Swipe across for more, or up for every spell and ability.' },
    { 'compass', 'Everything else, one tap away', 'The compass button opens the hub: Menu, Bags, Chat, Party and Status.' },
    { 'sliders', 'Make it yours', 'Long press anything to move or pin it. Menu, then Layout, for the rest.' },
};
-- (round 16) the drawer model's tips: the invisible sticks first (the card's halves drawn over the picture), then
-- the capsule, the band, the pages and the way back out
local COACH_DRAWER = {
    { 'hand', 'The whole screen is the game', 'Drag anywhere on the left half to move, on the right half to look. Pinch to zoom.', halves = true },
    { 'gamepad', 'The capsule at the foot', 'Its left half opens your shortcuts, its right half the pad\'s buttons. Or swipe up from the bottom edge.' },
    { 'bolt', 'Every action, a page per kind', 'Swipe the shortcuts up for all of them. Type to search; long press to edit your favourites.' },
    { 'compass', 'Pages from the right', 'The compass button opens Menu, Bags, Chat, Party and Status. Tap an equipment slot for its bubble.' },
    { 'power', 'Back to the classic screen', 'Tap the Kraken, then Mode (or hold three fingers on the screen): the Kraken UI menu. These tips again: Layout > Reset.' },
};
F.COACH, F.COACH_DRAWER = COACH, COACH_DRAWER;
-- the tips due now: the drawer model's (their own seen flag and switch) or round 10's
function F.coach_deck()
    if (F.drawer) then
        if (F.cfg.coach_drawer == false or F.cfg.coached_drawer) then return nil; end
        return COACH_DRAWER, 'coached_drawer';
    end
    if (F.cfg.coached) then return nil; end
    return COACH, 'coached';
end
F.coach_i = 1;
local function draw_coach(ctx, dl)
    local deck, flag = F.coach_deck();
    if (deck == nil) then return; end
    local COACH = deck;
    local a = K.appear('fu_coach', true);
    K.rect(dl, 0, 0, W, H, K.alpha(C.shade, math.floor(140 * a)), 0);
    hit_screen();
    local c0 = COACH[F.coach_i] or COACH[1];
    if (c0.halves) then   -- the two invisible sticks: each half labelled over the picture, a hairline between
        local mx = math.floor(W * 0.5);
        local cw0 = math.min(W - 2 * M - 16, 360);
        local cy0 = math.floor((H - 248) * 0.5);
        for yy = TOP + 8, H - 40, 14 do
            if (yy + 7 < cy0 or yy > cy0 + 248) then dl:AddLine({ mx, yy }, { mx, yy + 7 }, K.alpha(C.grab, math.floor(90 * a)), 1); end
        end
        local side = (W - cw0) * 0.5;
        local function label(cx, cy, glyph, text, maxw)
            K.glyph(dl, glyph, cx, cy, 26, C.label, 2);
            local t = K.fit(text, 15, maxw, 'semibold');
            K.text_c(dl, cx - maxw * 0.5, cy + 20, maxw, 15, C.label, t, 'semibold');
        end
        if (side >= 120) then   -- turned / wide: beside the card, at its middle
            local cy = cy0 + 100;
            label(side * 0.5, cy, 'hand', 'Move', side - 16);
            label(W - side * 0.5, cy, 'globe', 'Look, pinch to zoom', side - 16);
        else                    -- upright: between the HUD and the card, else (the cover) under the card
            local cy = cy0 - 64;
            if (cy < TOP + 150) then cy = cy0 + 248 + 36; end
            label(W * 0.25, cy, 'hand', 'Move', mx - 24);
            label(W * 0.75, cy, 'globe', 'Look, pinch to zoom', mx - 24);
        end
    end
    local cw = math.min(W - 2 * M - 16, 360);
    local chh = 248;
    local x, y = math.floor((W - cw) * 0.5), math.floor((H - chh) * 0.5 + (1 - a) * 30);
    K.glass(dl, x, y, cw, chh, K.R.sheet, 'thick', 3);
    local c = COACH[F.coach_i] or COACH[1];
    K.circle(dl, x + cw * 0.5, y + 46, 26, C.tint);
    K.glyph(dl, c[1], x + cw * 0.5, y + 46, 30, C.label, 2);
    K.text_c(dl, x, y + 84, cw, 19, C.label, K.fit(c[2], 19, cw - 32, 'bold'), 'bold');
    local lines = K.wrap(c[3], 15, cw - 40);
    for i, ln in ipairs(lines) do if (i <= 3) then K.text_c(dl, x, y + 112 + (i - 1) * 20, cw, 15, C.label2, ln); end end
    for i = 1, #COACH do K.circle(dl, x + cw * 0.5 + (i - (#COACH + 1) * 0.5) * 12, y + chh - 66, 3.5, i == F.coach_i and C.label or C.label3); end
    local z = K.zone('##fu_f_coach', 0, 0, W, H);
    local last = F.coach_i >= #COACH;
    local bw = (cw - 40) * 0.5;
    if (K.button(dl, z, x + 16, y + chh - 54, bw, 40, 'Skip', 'gray', 15)) then F.cfg[flag] = true; F.save(ctx); F.coach_i = 1; flog('tips: skipped (' .. flag .. ')'); end
    if (K.button(dl, z, x + 24 + bw, y + chh - 54, bw, 40, last and 'Done' or 'Next', 'filled', 15)) then
        if (last) then F.cfg[flag] = true; F.save(ctx); F.coach_i = 1; flog('tips: done (' .. flag .. ')'); else F.coach_i = F.coach_i + 1; end
    end
    if (z.swipe == 'left' and not last) then F.coach_i = F.coach_i + 1; elseif (z.swipe == 'right' and F.coach_i > 1) then F.coach_i = F.coach_i - 1; end
end

-- (the previews: the long press menu up, an element being moved)
function F.show_menu(id, x, y) menu = id and { id = id, x = x, y = y } or nil; end
function F.set_moving(id) moving = id; end

-------------------------------------------------------------------------------- the frame

-- (fullui-tray) the search over the keyboard (xi_ui_find): its results card above iOS's bar (or the drawn bar / the chat
-- line), its taps its own (K.block from last frame's rect); a command slot's waits ticked here (xi_ui_dock D.tick)
local okFind, Find = pcall(require, 'xi_ui_find');
if (not okFind or type(Find) ~= 'table') then Find = nil; end
F.Find = Find;
function F.block_find()
    if (Find and Find.open and Find.rect) then local r = Find.rect; K.block('find', r[1], r[2], r[3], r[4]); end
end
function F.draw_find(ctx, dl)
    if (Dock and Dock.tick) then local ok, err = pcall(Dock.tick); if (not ok) then flog('command slot: ' .. tostring(err)); end end
    if (not (Find and Find.open)) then if (Find) then Find.rect = nil; end return; end
    -- (r17j, Onzozo turned: "covered by the keyboard and the search bar ... a little bit higher") iOS's bar up, the layer is
    -- NOT cut at the keyboard (ios_hinge.m tells touch.c no keyboard while it is up): the card sits on the bar's top as
    -- the host tells it (Find.bar_top), its shadow clear; before the keyboard has said where it is, a keyboard's height
    -- guessed (iOS's, with its predictions row: ~250 turned, ~380 upright) so the card is never drawn under the keys.
    -- Without iOS's bar (the drawn bar, the Mac's chat line) the bar the addon draws (F.compose_box).
    pcall(Find.tick, ctx);   -- (the bar's top read before the card is placed: no frame drawn at a guess once it is known)
    if (not Find.open) then Find.rect = nil; return; end
    local bottom;
    if (F.sit == 'compose' and not F.native_compose()) then local _, _, _, ct = F.compose_box(); bottom = ct - 8;
    elseif (Find.bar_top) then bottom = math.min(H - 8, Find.bar_top - 12);
    else bottom = H - ((W > H) and 250 or 380) - 52 - 12; end
    if (bottom < TOP + 96) then bottom = math.min(H - 8, TOP + 96); end   -- (a keyboard over nearly all: the heading and one row)
    K.layer = 'find';
    local ok, err = xpcall(function ()
        Find.draw(ctx, dl, { W = W, H = H, M = M, top = TOP, bottom = bottom, hit = hit, material = material });
    end, debug.traceback);
    K.layer = nil;
    if (not ok) then   -- fail fast: said in the log and on screen, the search shut (the bar's text is never sent)
        flog('search error: ' .. tostring(err):gsub('\n', ' | '));
        pcall(Toast.push, { kind = 'info', who = 'Search', text = 'Search hit an error: closed', ttl = 3 });
        pcall(Find.stop, 'error');
    end
end

-- (r17r1, Onzozo: "I need ability and spell descriptions somewhere") a spell's / an ability's own card (xi_ui_detail),
-- opened by a hold on a tray tile or a page row's info button: modal (every other layer's taps held while it is up,
-- the pad's discs still the game's), Cast / Use through the tray's own path, Close or a tap outside shuts it
function F.card_up() local Dt = Dock and Dock.Detail; return (Dt and Dt.cur) and true or false; end
function F.block_detail()
    local Dt = Dock and Dock.Detail;
    if (Dt and Dt.cur) then K.blocks = { { 'detail', 0, 0, W, H } }; end
end
function F.draw_detail(ctx, dl)
    local Dt = Dock and Dock.Detail;
    if (not (Dt and Dt.cur)) then if (Dt) then Dt.rect = nil; end return; end
    -- opened from a page (Magic, Abilities): the page shut while the card is up (a page is its own window, over
    -- anything drawn here), opened again as it was when the card goes
    if (F.pop and Dt.from == nil) then Dt.from = F.pop; F.pop = nil; end
    K.layer = 'detail';
    hit_screen();
    local ok, res = pcall(Dt.draw, dl, ctx, W, H, TOP);
    if (not ok) then flog('card error: ' .. tostring(res)); Dt.close(); K.layer = nil; return; end
    local r = Dt.rect;
    if (r) then   -- a tap outside the card: shut (four strips around it, after the card's own zone)
        local outs = { { 0, 0, W, r[2] }, { 0, r[2] + r[4], W, H - r[2] - r[4] }, { 0, r[2], r[1], r[4] }, { r[1] + r[3], r[2], W - r[1] - r[3], r[4] } };
        for i, o in ipairs(outs) do
            local z = K.zone('##fu_detail_out' .. i, o[1], o[2], o[3], o[4]);
            if (K.hit(z, 'tap', o[1], o[2], o[3], o[4])) then res = res or 'close'; end
        end
    end
    local from = Dt.from;
    if (res == 'use' or res == 'close') then Dt.from = nil; if (from) then F.open(from, ctx); end end
    if (res == 'use') then
        local it = Dt.cur;
        Dt.close();
        flog('card: use ' .. tostring(it.name));
        if (Dock.run) then pcall(Dock.run, ctx, it); end
    elseif (res == 'close') then Dt.close(); flog('card: closed'); end
    K.layer = nil;
end

-- w, h: the picture (points); returns the count of controls on the screen (for the previews' report)
-- (r17f1) the chat line's prefix ("/", "/t name"), put in once the game's line reports open (the host opens it a
-- frame or more after xi.ui.type); given up after 3 s
-- (fullui-tray, Onzozo: the band's search put "/fullui band" in iOS's bar as chat, and "warp" went out as /say: this layer's
-- ctx.compose called xi.ui.type itself, skipping the purpose) (r17i-tray) the floating layer's ctx.compose: the one
-- compose path (xi_ui_compose C.begin) - the purpose told first (a field's Send handed back to Lua, never the queue),
-- and the game's own chat line given only what C.begin allows. Never xi.ui.type here. Fails closed: no xi_ui_compose,
-- no bar.
function F.compose(pre)
    local okc, Cmp = pcall(require, 'xi_ui_compose');
    if (not (okc and type(Cmp) == 'table' and Cmp.begin and xi and xi.ui)) then flog('compose: xi_ui_compose missing: the bar not opened'); return; end
    local how, _, line = Cmp.begin(xi.ui, pre or '', G.now());
    -- (r17f1) the line once the game says it is open (set before, the opening could wipe it; and a line already open gets
    -- it at once): up to 3 s
    F.compose_pending = line and { text = line, until_t = G.now() + 3 } or nil;
    F.pump_compose();
    local ctx = F.ctx;
    if (ctx and pre and pre:match('^/%a+%d? ') and not pre:match('^/fullui')) then ctx.last_prefix = pre; end   -- (r17d3: the pencil on All / Battle)
    flog('compose: ' .. tostring(how) .. ((pre and pre ~= '') and (' (' .. pre .. ')') or ''));
end
function F.pump_compose()
    local cp = F.compose_pending;
    if (cp == nil) then return; end
    if (G.now() > cp.until_t or not (xi and xi.chat and xi.chat.input)) then F.compose_pending = nil; return; end
    local ok, _, open = pcall(xi.chat.input);
    if (ok and open) then if (xi.chat.set_input) then pcall(xi.chat.set_input, cp.text); end F.compose_pending = nil; end
end

-- (r17i) the Map overlay's size for this screen: the one saved, else mini (Onzozo: "I like that quite a bit")
function F.map_mode(Mp)
    local sizes = type(F.cfg.map_size) == 'table' and F.cfg.map_size or {};
    local v = sizes[Mp.ov_key(F.screen, F.land)];
    return (v == 'panel' or v == 'mini') and v or 'mini';
end
-- (r17i) "Back to map": a pill at the top's middle while the game's map is up after our Map options
function F.map_pill_rect()
    local pw = K.tw('Back to map', 14, 'semibold') + 40;
    return math.floor((W - pw) * 0.5), TOP + 4, pw, 40;
end
-- (r17i) the game's map, a round trip (xi_ui_map P.game_watch): the pill while it is up, ours again once it closed
function F.map_return(ctx, dl, sit)
    local Mov = ctx.map_page;
    if (not (Mov and Mov.game_watch and Mov.ret)) then F.map_pill = nil; return; end
    local okw, what, mode = pcall(Mov.game_watch, F.front, G.now(), press_key);
    if (not okw) then flog('map: the way back failed: ' .. tostring(what)); Mov.ret = nil; F.map_pill = nil; return; end
    if (what == 'reopen') then
        F.map_pill = nil;
        if (F.feature('map') and ctx.pages and ctx.pages.Map and not Mov.ov) then Mov.ov_open(ctx, mode or F.map_mode(Mov)); end
        return;
    end
    if (what ~= 'pill' or sit == 'compose') then F.map_pill = nil; return; end
    local C = K.C;
    local x, y, pw, ph = F.map_pill_rect();
    F.map_pill = { x, y, pw, ph };
    hit(x, y, pw, ph);
    K.layer = 'mappill';
    material(dl, x, y, pw, ph, ph * 0.5, 230);
    K.glyph(dl, 'chevron_l', x + 18, y + ph * 0.5, 18, C.tint, 2);
    K.text(dl, x + 28, K.vc(y, ph, 14), 14, C.label, 'Back to map', 'semibold');
    local z = F.map_pill_z;
    if (z and K.hit(z, 'tap', x, y, pw, ph)) then
        if (Mov.game_back(F.front, G.now(), press_key)) then K.haptic('light'); end
    end
    K.layer = nil;
end
-- (map2) the overlay's rect as a layer's block, made before anything is drawn: the HUD's zones under it (the party
-- list, the vitals) never take a finger that starts on the map
function F.block_map_ov(ctx, sit)
    local Mov = ctx.map_page;
    F.map_pill_z = nil;
    if (F.map_pill and Mov and Mov.ret) then   -- (r17i) Back to map: its block, and its zone first (ImGui gives a press to the first item under it)
        local x, y, pw, ph = F.map_pill_rect();
        K.block('mappill', x, y, pw, ph);
        local was = K.layer; K.layer = 'mappill';
        F.map_pill_z = K.zone('##fu_map_back', x, y, pw, ph);
        K.layer = was;
    end
    if (not (Mov and Mov.ov and Mov.ov_layout) or F.pop or sit == 'compose' or not F.feature('map')) then return; end
    if (sit == 'talk' or sit == 'lifted' or sit == 'event') then return; end   -- (heal) a game window up: it has the fingers, the map steps aside
    local L = Mov.ov_layout(Mov.ov.mode, W, H, TOP, M, F.screen, F.land, Mov.ov_avoid, F.map_keep());
    if (L and L.panel) then K.block('mapov', L.panel[1], L.panel[2], L.panel[3], L.panel[4]); end
end
-- (r17i) the pad's parts the host names (its discs, the strip), never the island's whole-height sides (the margins have them)
-- and the open drawer's whole row (its middle is the move stick's, touch.c)
function F.map_keep()
    local out = {};
    for _, r in ipairs(F.pad_av or {}) do if (type(r) == 'table' and r[4] and r[4] < H - 1) then out[#out + 1] = r; end end
    local d = F.drawer;
    if (type(d) == 'table' and d.open and (d.w or 0) > 0) then out[#out + 1] = { d.x, d.y, d.w, d.h }; end
    return out;
end
function F.draw_map_ov(ctx, dl, sit)
    -- (map2) the Map overlay: under any sheet (not drawn while one is up: a sheet takes the screen), over the HUD; its
    -- rect alone takes fingers. One error: off for the session, the game's /map
    local Mov = ctx.map_page;
    F.map_return(ctx, dl, sit);   -- (r17i) the game's map: Back to map, ours again when it closes
    if (Mov and Mov.ov) then
        if (not F.feature('map')) then Mov.ov_close();
        elseif (not F.pop and sit ~= 'compose' and sit ~= 'talk' and sit ~= 'lifted' and sit ~= 'event') then   -- (heal: a game window up hides it, still open)
            if (type(F.cfg.map_size) ~= 'table') then F.cfg.map_size = {}; end
            -- (r17h) not over the target plate or the party list where there is room (last frame's, as the block had them)
            local env = { W = W, H = H, top = TOP, m = M, screen = F.screen, land = F.land, hit = hit, sizes = F.cfg.map_size, save = function () F.save(ctx); end,
                avoid = Mov.ov_avoid, keep = F.map_keep(), nearby = function () F.pop = 'Map'; end };
            K.layer = 'mapov';
            local okm, errm = xpcall(function () Mov.overlay(ctx, dl, env); end, debug.traceback);
            K.layer = nil;
            local av = {}; if (F.plate_rect) then av[#av + 1] = F.plate_rect; end; if (rects.capsule) then av[#av + 1] = rects.capsule; end; if (rects.party) then av[#av + 1] = rects.party; end; Mov.ov_avoid = av;   -- (r17h: the target's capsule kept clear too)
            if (not okm) then
                flog('page error: Map (overlay): ' .. tostring(errm):gsub('\n', ' | '));
                F.broken.map = true; ctx.pages.Map = nil; Mov.ov_close();
                G.cmd('/map');
                pcall(Toast.push, { kind = 'info', who = 'Map', text = 'Showing the game\'s map', ttl = 3 });
            end
        end
    end
end

-- (fullui-sortie) the content capsule (xi_pg_content: a run's clock, its currency, the sector): placed clear of last
-- frame's HUD; a tap opens the content's page. Its own function: F.draw is at LuaJIT's 60 upvalues
function F.draw_content(ctx, dl, sit)
    F.content_why = 'sit ' .. tostring(sit) .. ', pop ' .. tostring(F.pop);
    if (sit == 'talk' or sit == 'lifted' or sit == 'event' or sit == 'compose' or F.pop) then return; end
    -- (r17h) nothing at all outside a run (one table look-up a frame): no HUD capsule, no avoid list built
    local Ct_ = package.loaded['xi_content'];
    if (not (Ct_ and Ct_.active and Ct_.active())) then return; end
    local okc, Pc = pcall(require, 'xi_pg_content');
    if (not okc or type(Pc) ~= 'table' or not Pc.capsule) then return; end
    local avoid = {};
    for k, r in pairs(F.frame_rects or {}) do if (type(r) == 'table' and r[3] and k ~= 'content') then avoid[#avoid + 1] = { r[1], r[2], r[3], r[4], k }; end end
    for k, r in pairs(rects) do if (type(r) == 'table' and r[3] and k ~= 'content') then avoid[#avoid + 1] = { r[1], r[2], r[3], r[4], k }; end end
    if (F.plate_rect) then avoid[#avoid + 1] = F.plate_rect; end
    if (ctx.map_page and ctx.map_page.ov and ctx.map_page.ov_rects and ctx.map_page.ov_rects.panel) then avoid[#avoid + 1] = ctx.map_page.ov_rects.panel; end
    for _, a in ipairs(F.av or {}) do avoid[#avoid + 1] = a; end
    local r = Pc.capsule(ctx, dl, { W = W, H = H, top = TOP, m = F.inset(TOP, 44),   -- (polish: turned, at the edge above the island)
        avoid = avoid, hit = hit, open = function (name) flog('content: open ' .. tostring(name)); F.open(name, ctx); end });
    rects.content = r;
end

-- (roe3) the Records of Eminence tracker (xi_ui_roetrack): the limited-time objective and 1-3 pinned ones, clear of this
-- frame's HUD and last frame's; not under a sheet, a talk, a cutscene, typing or a lifted window; its one tap opens the
-- RoE page. Its own function: F.draw is at LuaJIT's 60 upvalues
function F.draw_roetrack(ctx, dl, sit)
    F.roetrack_rect = nil;
    if (sit == 'talk' or sit == 'lifted' or sit == 'event' or sit == 'compose' or F.pop or F.gm_on()) then return; end
    local okR, RT = pcall(require, 'xi_ui_roetrack');
    if (not okR or type(RT) ~= 'table') then return; end
    local rows = RT.rows();
    if (#rows == 0) then return; end
    local w, h = RT.size(K.compact, #rows);
    local avoid = {};
    for k, r in pairs(F.frame_rects or {}) do if (type(r) == 'table' and r[3] and k ~= 'roetrack') then avoid[#avoid + 1] = r; end end
    for k, r in pairs(rects) do if (type(r) == 'table' and r[3] and k ~= 'roetrack') then avoid[#avoid + 1] = r; end end
    if (F.plate_rect) then avoid[#avoid + 1] = F.plate_rect; end
    for _, c in ipairs(F.chip_rects or {}) do avoid[#avoid + 1] = c; end
    for _, a in ipairs(F.av or {}) do avoid[#avoid + 1] = a; end
    for _, k in ipairs(F.keepout or {}) do avoid[#avoid + 1] = k; end   -- iOS's status items
    for _, k in ipairs(F.game_keep or {}) do if (k[3]) then avoid[#avoid + 1] = k; elseif (k.x) then avoid[#avoid + 1] = { k.x, k.y, k.w, k.h }; end end
    local function clear(x, y)
        for _, a in ipairs(avoid) do
            if (a[1] and a[3] and x < a[1] + a[3] + 6 and a[1] < x + w + 6 and y < a[2] + a[4] + 6 and a[2] < y + h + 6) then return false; end
        end
        return true;
    end
    -- the left column first (under the vitals / the chat's top), then the right, then beside any piece; top down, never
    -- past 70% of the height. The answer kept while nothing it was placed around moved (one search, not one a frame)
    local key = {};
    for _, a in ipairs(avoid) do key[#key + 1] = math.floor(a[1]) .. ',' .. math.floor(a[2]) .. ',' .. math.floor(a[3]) .. ',' .. math.floor(a[4]); end
    table.sort(key);
    key = W .. 'x' .. H .. ':' .. h .. ':' .. table.concat(key, ';');
    local spot = nil;
    if (F.roetrack_memo and F.roetrack_memo.key == key) then spot = F.roetrack_memo.spot;
    else
        local xs = { { 'left' }, { 'right' } };
        for _, a in ipairs(avoid) do xs[#xs + 1] = { a[1] + a[3] + 8 }; xs[#xs + 1] = { a[1] - w - 8 }; end
        for _, cx in ipairs(xs) do
            for y = TOP + 4, math.floor(H * 0.7) - h, 4 do
                local x = cx[1];
                if (x == 'left') then x = F.inset(y, h, 'left'); elseif (x == 'right') then x = W - F.inset(y, h, 'right') - w; end
                if (x >= M and x + w <= W - M and clear(x, y)) then spot = { x, y }; break; end
            end
            if (spot) then break; end
        end
        F.roetrack_memo = { key = key, spot = spot };
    end
    F.roetrack_avoid = avoid;
    if (spot == nil) then F.roetrack_why = 'no room'; return; end
    local r = RT.draw(dl, spot[1], spot[2], w, rows);
    hit(r[1], r[2], r[3], r[4]);
    local z = K.zone('##fu_roetrack', r[1], r[2], r[3], r[4]);
    if (K.hit(z, 'tap', r[1], r[2], r[3], r[4])) then flog('roe tracker: open the page'); K.haptic('light'); F.open('Records of Eminence', ctx); end
    rects.roetrack = r;
    F.roetrack_rect = r;
end

-- (r17r3) the Attack ask (send once the target took, watch the engage) and the tap-only controls' touches, logged
function F.frame_extras()
    if (F.trade_pending) then pcall(F.trade_tick, F.ctx); end
    if (F.Core and F.Core.pending and not F.gm_on()) then pcall(F.Core.frame, '', nil, G.now(), flog, F.core_hint); end   -- (fixes 12-11b) a key that closed the game's window
    if (Acts) then if (Acts.flog == nil) then Acts.flog = flog; end if (Acts.attack_tick) then pcall(Acts.attack_tick); end end
    if (K.trace == nil) then
        K.trace = function (id, i)
            if (i.up) then flog(('touch %s: %s, %.2f s, %d pt travel%s'):format((id:gsub('^##fu_', '')), i.tap and 'tap' or 'no tap', i.held or 0, math.floor((i.travel or 0) + 0.5), i.why and (' (' .. i.why .. ')') or '')); end
        end;
    end
end
-- (showcase) the switches the host and the kit read: the cap blue (K.caps) and the speech bubble (xi.panel.talk_bubble,
-- sent only when it changes)
local bubble_sent = nil;
-- (toggles) Layout > Customize: the game's own HUD windows (host xi.panel.game_parts: 1 chat log, 2 party list, 32 talk
-- window); an app without it: those rows greyed (xi_ui_parts). Ours of each is not drawn while the game's is
local GP_BIT = { log = 1, party = 2, target = 4, buffs = 8, talk = 32 };   -- (12-11d) the target bar and status icons too
local gp_sent = nil;
function F.game_parts_ok(bit)
    if (xi == nil or xi.panel == nil or xi.panel.game_parts == nil) then return false; end
    if (bit == 1 or bit == 2 or bit == 32) then return true; end
    -- (12-11d) 4 / 8 only from an app that says it hands them over (an older app ignores them: the row stays greyed)
    if (xi.panel.game_parts_bits == nil) then return false; end
    local ok, m = pcall(xi.panel.game_parts_bits);
    return ok and type(m) == 'number' and math.floor(m / bit) % 2 == 1;
end
-- (12-11d) one name over one head (xi_ui_names): this frame's wants, from the chips on screen and the switches
local okNm, Names = pcall(require, 'xi_ui_names');
F.Names = okNm and Names or nil;
function F.names_tick(ui_on, ctx)
    if (F.Names == nil) then return; end
    if (not ui_on or F.safe and F.safe()) then F.Names.tick(nil, false); return; end
    local me = 0;
    pcall(function () me = tonumber(AshitaCore:GetMemoryManager():GetParty():GetMemberTargetIndex(0)) or 0; end);
    local chips = {};
    if (F.cfg.follow ~= false and F.cfg.pad ~= 'classic' and F.Follow and F.Follow.chips_last) then
        for _, r in ipairs(F.Follow.chips_last) do local t = r[5]; if (t and t.idx) then chips[#chips + 1] = t.idx; end end
    end
    F.Names.tick(F.Names.want(F.cfg, me, chips, ctx and ctx.tidx or 0, F.game_on('target')), true);
end
function F.game_on(k) return type(F.cfg.game_parts) == 'table' and F.cfg.game_parts[k] == true and F.game_parts_ok(GP_BIT[k]); end
function F.game_parts_sync()
    if (not F.game_parts_ok(1)) then return; end
    local m = 0;
    for k, b in pairs(GP_BIT) do if (F.game_on(k)) then m = m + b; end end
    if (m ~= gp_sent) then pcall(xi.panel.game_parts, m); gp_sent = m; end
end
function F.showcase_sync()
    F.game_parts_sync();
    K.caps = F.cfg.caps ~= false;
    local want = F.cfg.bubble ~= false;
    if (want ~= bubble_sent and xi and xi.panel and xi.panel.talk_bubble) then pcall(xi.panel.talk_bubble, want); bubble_sent = want; end
end
-- (fix2, Onzozo 19:18Z: "theres also blips where the ui goes away inbetween functions") one rule for every hide
-- decision: a piece that was up last frame goes at once when what replaces it is drawn (repl: our page, the game's own
-- window with its cluster - the guard has already waited its GM_HOLD frames for that one), else only once its hide
-- condition has held more than F.HIDE_FRAMES frames and F.HIDE_GRACE seconds (nothing in its place: the blip Onzozo saw
-- between two functions); it comes back at once. A piece not up last
-- frame (a fresh start, a state the checks set up) hides at once. Per key ('lifted', 'tray', 'side' ...). Changes are
-- logged at debug level (F.vis_log, the last 40; xi.log only with cfg.debug_vis)
F.HIDE_FRAMES, F.HIDE_GRACE, F.HIDE_MAX = 3, 0.2, 12;
F.holds, F.vis_frame, F.vis_log = {}, 0, {};
function F.vis_note(s)
    local l = F.vis_log;
    l[#l + 1] = ('%d %s'):format(F.vis_frame, s);
    if (#l > 40) then table.remove(l, 1); end
    if (F.cfg and F.cfg.debug_vis == true) then flog('vis: ' .. s); end
end
-- (fix2, blips) the spot x, y, w, h free of what is drawn this frame (rects, the open fan's buttons, the plate)
function F.room_at(x, y, w, h)
    local function hit(r) return r and r[3] and x < r[1] + r[3] and r[1] < x + w and y < r[2] + r[4] and r[2] < y + h; end
    for id, r in pairs(rects) do if (id ~= 'nexttgt' and id ~= 'chat' and type(r) == 'table' and hit(r)) then return false; end end
    for _, b in ipairs(F.fan_boxes or {}) do if (hit({ b[1], b[2], b[3] - b[1], b[4] - b[2] })) then return false; end end
    for _, b in ipairs(F.fan_rects or {}) do local q = b.box; if (q and hit({ q[1], q[2], q[3] - q[1], q[4] - q[2] })) then return false; end end
    if (hit(F.plate_rect)) then return false; end
    return true;
end
function F.hold(key, hide, repl)
    local s = F.holds[key];
    local fr = F.vis_frame;
    if (not hide) then
        if (s == nil or not s.vis) then F.vis_note(key .. ' shown'); end
        F.holds[key] = { vis = true, last = fr, n = 0 };
        return false;
    end
    if (s == nil or not s.vis or s.last < fr - 1) then   -- (not up last frame: gone at once)
        if (s == nil or s.vis) then F.vis_note(key .. ' hidden (not up before)'); end
        F.holds[key] = { vis = false, last = fr, n = 0 };
        return true;
    end
    if (s.last == fr) then return false; end   -- (asked twice this frame: the first answer)
    s.n = s.n + 1;
    s.t0 = s.t0 or G.now();
    if (repl or (s.n > F.HIDE_FRAMES and (G.now() - s.t0 >= F.HIDE_GRACE or s.n >= F.HIDE_MAX))) then   -- (the grace, or its frames at 60 fps: a clock that stood still)
        F.vis_note(('%s hidden after %d frames (%s)'):format(key, s.n, repl and 'its replacement drawn' or 'the grace'));
        F.holds[key] = { vis = false, last = fr, n = 0 };
        return true;
    end
    s.last = fr;
    return false;
end
function F.draw(ctx, w, h)
    F.showcase_sync();
    F.ctx = ctx;
    F.frame_extras();
    -- (round 12) the switches applied: motion, haptics, pictures, the Map page (safe mode / Layout -> Safety)
    K.no_motion = not F.feature('motion');
    K.no_haptics = not F.feature('haptics');
    if (okArt and Art) then Art.off = not F.feature('art'); end
    if (ctx.pages and ctx.map_page) then ctx.pages.Map = F.feature('map') and ctx.map_page or nil; end
    ctx.pop_open = function (n) F.open(n, ctx); end   -- (round 9) the Menu's entries open the popover's own pages
    ctx.compose = F.compose   -- (round 14) the band's Type and its search; (r17i-tray) one path: F.compose, xi_ui_compose C.begin
    ctx.pop_open = function (name) F.open(name, ctx); end
    F.pump_compose();   -- (r17f1) the prefix in, once the line is open
    ctx.pop_close = function () F.pop = nil; F.search = nil; end   -- (step B) a spell / ability run closes it
    -- (review) the Menu shut: it opens on its grid next time, not on the view (Emotes, Mount, a card) it was closed on
    if (F.pop_last == 'Menu' and F.pop == nil and ctx.pages and ctx.pages.Menu) then ctx.pages.Menu.view, ctx.pages.Menu.stub = nil, nil; end
    F.pop_last = F.pop;
    W, H = w, h;
    -- (round 17, step 2) iOS's own controls: this frame's spec starts (the views' events read); iOS's Reduce Motion
    -- stills our springs too, Reduce Transparency makes our materials near opaque
    -- (r17f) the theme (xi_ui_theme: Layout -> Appearance, /fullui theme): K.C rewritten in place when it changes;
    -- Automatic follows iOS's dark / light once the host reports it (Nat.env.dark), dark until then
    if (F.Theme) then
        local Th = F.Theme;
        K.hud_large = F.cfg.hud_text == 'large';   -- (hud review) Layout > Large text on the picture
        local want = Th.resolve(F.cfg.theme or 'dark', Nat and Nat.env and Nat.env.dark);
        if (want ~= Th.name) then Th.apply(want); flog('theme: ' .. want); end
    end
    if (Nat) then
        F.pop_head, F.tab_rect, F.event_pill = nil, nil, nil;
        pcall(Nat.begin, w, h, F.cfg, F.feature('native'));
        if (Nat.env.reduce_motion) then K.no_motion = true; end
        K.opaque = Nat.env.reduce_transparency == true;
    end
    -- (visuals, Onzozo: real iOS-style blurred glass) the host blurs the picture under each glass surface (xi.panel.glass,
    -- K.backdrop) in the theme's --blur (THEME_SPEC: blur pt, saturation, brightness); Layout > Appearance > Blurred
    -- glass, off with Reduce Transparency, safe mode or a host without it (the fill alone, as before)
    K.glass_live = F.glass_sync(F.cfg, F.Theme);
    local st = safe_top();
    TOP = (st > 0) and math.floor(st + 8 + 0.5) or 54;   -- (round 8, Onzozo: the first party card was under the clock and the island)
    -- (round 10) landscape: the picture is the whole screen, the pad's discs over its lower corners and the safe area's
    -- sides (the island) told by the host (xi.panel.avoid): the margins in from the sides, the foot above the discs,
    -- a popover between them
    F.land = W > H;
    local av = {};
    if (xi and xi.panel and xi.panel.avoid) then local ok, t = pcall(xi.panel.avoid); if (ok and type(t) == 'table') then av = t; end end
    F.pad_av = av;   -- (r17i) the Map overlay keeps the pad's parts clear (F.map_keep)
    local side, pad_top, gap0, gap1 = 0, H, 0, W;
    local strip_top = nil;
    local side_l, side_r = 0, 0;
    for _, r in ipairs(av) do
        if (r[2] > H * 0.8 and r[1] > W * 0.2 and r[1] + r[3] < W * 0.8) then strip_top = math.min(strip_top or H, r[2]); end   -- (the Type / Utility strip)
        if (r[4] >= H - 1) then
            if (r[1] + r[3] * 0.5 < W * 0.5) then side_l = math.max(side_l, r[1] + r[3]); else side_r = math.max(side_r, W - r[1]); end
        else
            if (r[3] < W * 0.4) then pad_top = math.min(pad_top, r[2]); end
            if (r[1] + r[3] <= W * 0.5) then gap0 = math.max(gap0, r[1] + r[3]); elseif (r[1] >= W * 0.5) then gap1 = math.min(gap1, r[1]); end
        end
    end
    -- (fixes 12-11) which side the island is on, turned (the host's read; nil upright or unknown: both kept off)
    F.island = nil;
    if (F.land and xi and xi.panel and xi.panel.island_side) then
        local ok, sd, raw = pcall(xi.panel.island_side);
        if (ok and (sd == 'left' or sd == 'right')) then F.island = sd; end
        if (ok and F.island_was ~= tostring(raw)) then F.island_was = tostring(raw); flog('turned: the island ' .. tostring(F.island or 'not known') .. ' (orientation ' .. tostring(raw) .. ')'); end
    end
    -- (hot-edges, Onzozo's 17:51 screenshot) per edge: iOS's turned inner screen gives its status column (the clock, the
    -- top right) as the whole right side's safe inset (867 x 635 at 0,0: 84 pt), so every piece sat 92 pt in from both
    -- sides. The column is kept clear as itself (F.keepout); that side's edge under it is free
    F.keepout = F.keepout_for(W, H, W > H);   -- (r17r1) iOS's own status items where the host's safe area misses them
    if (W > H) then
        for _, k in ipairs(F.keepout or {}) do
            if (k[2] <= 1 and k[4] < H * 0.6) then
                -- (a band on the island's side is the island's: kept)
                if (k[1] + k[3] * 0.5 > W * 0.5 and side_r > 0 and side_r <= k[3] + 6 and F.island == 'left') then side_r = 0; end
                if (k[1] + k[3] * 0.5 < W * 0.5 and side_l > 0 and side_l <= k[3] + 6 and F.island == 'right') then side_l = 0; end
            end
        end
    end
    if (F.Page) then F.Page.keepout = F.keepout; end   -- (hot-island) every page frame keeps off it (xi_ui_page P.clear_of)
    side = math.max(side_l, side_r);
    M = 8 + side;
    F.SIDE, F.SIDE_L, F.SIDE_R = side, side_l, side_r;
    F.pad_top, F.gap, F.strip_top, F.av = pad_top, { gap0, gap1 }, strip_top, av;
    -- (round 14) the drawer model: the layer's working foot above the pad's drawer while it is open, else above the
    -- home indicator; the drawer and its home capsule under it
    F.H_full = H;
    F.drawer = guard('drawer', drawer_sync);
    if (F.drawer) then
        if (F.drawer.open) then H = math.floor(F.drawer.y) - 2; else H = H - (F.land and 21 or 34); end   -- (the home indicator's)
        F.pad_top = H;
    end
    -- (fix2, the phone gate) turned with the pad open: our pieces keep to the low band (the lowest 35% of the screen) but
    -- the top HUD ones; the picture between keeps the fight
    F.pad_low_band = (F.land and F.drawer and F.drawer.open and F.H_full >= 600) and math.floor(F.H_full * 0.65 + 0.5) or nil;   -- (the inner screen: the cover turned has no low band to speak of)
    if (F.land) then TOP = math.floor(st + 8 + 0.5); end
    hits = {};
    rects = {};
    F.swallow_now();   -- (hot-range) the touch that closed a card of ours stays ours
    F.keep_now();   -- (fixes 12-11b) the game's windows to keep off, this frame
    local screen = (K.compact and 'cover' or 'inner') .. (F.land and '_land' or '');
    if (screen ~= F.screen) then F.saved[F.screen] = F.pins; F.screen = screen; F.pins = F.saved[screen] or {}; end
    load_for(ctx);
    if (F.cfg.curated_v ~= 2 and loaded_for ~= nil) then   -- (curate 2) the first run of this build: the Curated preset, once, said
        local okP, Pp = pcall(require, 'xi_ui_parts');
        if (okP and type(Pp) == 'table' and Pp.first_run) then Pp.first_run(ctx, function (s) F.say_line = s; pcall(Toast.push, { kind = 'info', who = 'Full UI', text = s, ttl = 6 }); end); end   -- (its chat line: fullui.lua's, as its replies)
    end
    local dl = imgui.GetWindowDrawList();
    if (F.drawer) then guard('drawer', draw_drawer, ctx, dl, F.drawer); end   -- (round 14) under everything of ours
    ctx.status = G.my_status();
    local sit = guard('situation', F.situation, ctx) or 'idle';
    F.sit = sit;
    F.rest_rect = nil;   -- (r17q) drawn again this frame or not at all (an event skips the foot: no stale pill)
    -- a typed search (the chat line, /fullui find ...): live
    if (F.search ~= nil and xi and xi.chat and xi.chat.input) then
        local ok, text = pcall(xi.chat.input);
        if (ok and type(text) == 'string') then
            local q = text:match('^/fullui find%s*(.*)$');
            if (q ~= nil) then F.search = require('xi_text').game(q); end
        end
    end
    local lifted = sit == 'talk' or sit == 'lifted' or sit == 'event';
    -- (round 10) a page opened this moment (the game's window it replaced still counted as lifted for a frame) stays
    if (lifted) then if (G.now() - (F.open_t or -10) > 0.5) then F.pop = nil; end menu = nil; end
    -- (round 10) the pad's Trusts button (trustsets' band view on): our own Trusts page in its place
    if (ctx.pages and ctx.pages.Trusts and trusts_on()) then set_trusts(false); if (not lifted) then F.open('Trusts', ctx); end end
    -- (round 10) the layers over the rest, top first, before anything is drawn (K.block: their taps are theirs)
    K.blocks, K.layer = {}, nil;
    if (menu) then K.block('menu', 0, 0, W, H); end
    if (F.PetBar and F.PetBar.block) then local pb = F.PetBar.block(); if (pb) then K.block('petpop', pb[1], pb[2], pb[3], pb[4]); end end   -- (r17f petbar) its open popover
    if (sit == 'compose') then local cx, cy, cw, ct = F.compose_box(); K.block('compose', cx, ct, cw, cy + 44 - ct); end
    F.block_find();   -- (fullui-tray) the search's results over the keyboard: their taps are theirs
    local act_pop = F.pop == 'Actions' and not F.pins['pop_Actions'];   -- (round 11) the fight menu: a small menu at the plate
    if (act_pop and not lifted) then K.block('pop', 0, 0, W, H);
    elseif (F.pop and not lifted) then
        local px, py, pw, ph, slim = pop_rect(ctx, F.pop);
        K.block('pop', px, py, pw, ph);
        local bub = slim and eq_bubble_rect(ctx, px, py, pw, ph) or nil;
        if (bub) then K.block('pop', bub[1], bub[2], bub[3], bub[4]); end
    end
    F.block_map_ov(ctx, sit);   -- (map2)
    F.block_detail();   -- (r17r1) an action's card: over all, its taps alone
    F.claim_sync();   -- (r17f) the job change: ours
    local classic = (sit == 'lifted') and classic_waiting();
    -- (round 10) the Layout page's Classic view switch, told to the host when it changes (and once a start)
    local want_classic = F.feature('classic');   -- (round 12: safe mode, a failure: off, the game's windows lifted as in round 9)
    if (F.classic_told ~= want_classic and xi and xi.ui and xi.ui.classic) then F.classic_told = want_classic; pcall(xi.ui.classic, want_classic and 'on' or 'off'); end
    if (not want_classic) then classic = false; end
    -- (r17f) a window in a cutscene the host does not lift (none of its kinds) but with items: the generic list
    -- once it has gone unclaimed for Gen.GRACE seconds
    if (sit == 'event' and Gen and F.front ~= '' and F.front ~= 'inline' and not (ctx.classic_pass and G.now() < ctx.classic_pass)) then
        local t = Gen.items();
        if (t and #t > 0 and Gen.due(G.now(), F.front .. '#' .. #t)) then classic = true; end
    elseif (not classic and Gen) then Gen.clear(); end
    if (F.drawer_for_original and sit ~= 'lifted' and sit ~= 'event') then F.drawer_for_original = nil; F.set_drawer(false, ctx); end
    -- (r17f2, Onzozo stuck in the Map list) the router owns "never Choice N" (draw_classic: the game's own window and our Back);
    -- here only the release: a Back whose cancels the game never took drops our claim, the window shown, the pad drawer for it
    F.release_step();
    if (F.release_failed and F.release_failed ~= F.front) then F.release_failed = nil; end   -- (that window gone)
    if (F.release_failed) then
        classic = false;
        if (F.game_window ~= F.front) then
            F.game_window = F.front;
            if (xi and xi.ui and xi.ui.classic) then pcall(xi.ui.classic, 'show'); end
            -- (r17j) the game-menu cluster for it (F.draw_game_own), not the pad's drawer
            flog('release: ' .. F.front .. ' left to the game (claim dropped), the game-menu cluster for it');
            if (F.GameMenu == nil and F.cfg.pad ~= 'classic' and not F.cfg.drawer_open) then F.set_drawer(true); F.drawer_for_game = true; end
        end
    elseif (F.game_window) then
        F.game_window = nil;
        if (F.drawer_for_game) then F.drawer_for_game = nil; F.set_drawer(false); end
    end
    F.classic_now = classic;
    F.gm_guard(ctx, sit, classic);   -- (hotfix gm) a window the game draws in front: the cluster and the keep-off, one rule
    -- (fix2, blips) our pieces under a lifted window: held through a short lift (a window the host lifts for a frame or
    -- two between a card of ours and the next), gone once the replacement is drawn (our page for it, the game's own
    -- window with its cluster, a talk / event) after F.HIDE_FRAMES, else after the grace
    do
        F.vis_frame = F.vis_frame + 1;   -- (the hold's frame count: once a frame, here)
        local repl = sit == 'talk' or sit == 'event' or classic == true or F.gm_front ~= nil or F.game_window ~= nil;
        local hide = F.hold('lifted', lifted, repl);
        if (lifted and not hide) then lifted = false; sit = F.sit_vis or 'idle';
        elseif (not lifted) then F.sit_vis = sit; end
    end
    if (not classic and F.MenuGate and F.MenuGate.cur) then F.MenuGate.clear(); end   -- (r17n) the menu closed: the next is decided afresh
    -- (r17f panels) the job change panel takes the finger over what lies under it (the left-handed combat grip)
    if (classic and F.Jobs and F.Jobs.claims(F.front) and F.Jobs.last) then local jl = F.Jobs.last; K.block('jobs', jl[1], jl[2], jl[3], jl[4]); end
    local coach = (F.coach_deck() ~= nil) and not F.broken.coach and loaded_for ~= nil and not lifted and sit ~= 'compose' and F.pop == nil and menu == nil;
    if (coach) then K.block('coach', 0, 0, W, H); else K.spring_set('fu_coach', 0); end
    F.coach_up = coach;
    F.native_compose();   -- (round 17) the Layout switch told to the host each frame (cheap), before the line opens
    if (not classic) then K.spring_set('fu_classic', 0); end
    local count = 0;
    -- the foot everything bottom sits on (the handle's row under it); the job's panel beside the stack
    local foot = H - 22;
    if (F.land and F.pad_top < H) then foot = F.pad_top - 8; end   -- (round 10) above the pad's discs
    -- (fixes 12-11b) the left column's foot over the game's chat window; (hot-stacks A) only the chat window switched on
    -- (Customize: Chat window): a game menu or a HUD window kept off (playermo at 428 over logwindo at 550, Onzozo's 14:11
    -- fight) chained the foot up to mid-height. The stacks keep their baseline; their rows keep off kept windows
    if (F.game_on('log')) then foot = F.keep_foot(foot, 0, W * 0.5); end
    if (sit == 'compose') then foot = H - 60 - 8; end   -- (step B) the compose bar on the layer's foot: the rest above it
    if (sit == 'compose' and F.land and F.pad_top < H) then local _, cy = F.compose_box(); foot = math.min(F.pad_top - 8, cy - 8); end   -- (round 11) turned: above the discs and the bar
    F.stack_base = foot;   -- (hot-stacks A) the stacks' baseline (xi_ui_log env.base)
    if (sit ~= 'compose' and F.drawer and F.drawer.open and not F.game_on('log')) then F.stack_base = math.max(foot, math.floor(F.drawer.y) - 8); end   -- (on the pad half's top)
    F.compose_rect = nil;
    F.cluster_rect = nil;
    F.capsule_btns, F.capsule_rect, F.chip_rects, F.chip_capsule, F.fan_rects = nil, nil, nil, nil, nil;   -- (r17f targeting: this frame's, drawn below)
    F.bar_rect = nil;   -- (hotfix) the bottom bar: this frame's only (a frame that draws no bar leaves none behind)
    F.side_card_last = F.side_card_rect;   -- (hot-kmenu) the Kraken card as the last frame drew it (none when this frame's draw_side does not run)
    F.side_card_rect = nil;
    F.acts = (not lifted) and guard('actions', F.actions, ctx, sit) or {};   -- (round 11) the context buttons, known before the dock is placed
    local jr = (not F.side_tray_off()) and guard('job', draw_job, ctx, dl, sit) or nil;   -- (hot-kmenu) the tray away under the open Kraken card
    -- (round 5) a banner up: the stacks at the top go under it (never under the banner)
    local banner = (not lifted) and Toast.current() or nil;
    stack_top = banner and (TOP + Toast.height(K.compact, math.min(W - 32, K.compact and 340 or 420)) + 8) or TOP;   -- (hot-fulltext) draw_toast's width
    -- (the stack is on the right: above the job's panel there, else above the cluster's row)
    -- (round 10, turned: the job's page between the discs reaches up past the discs' tops: the cluster above its handle)
    local cfoot = foot;
    if (F.land and jr and jr[2] - 24 < cfoot) then cfoot = jr[2] - 24; end
    stack_foot = (jr and ((jr.dock and not F.land) or jr[1] + jr[3] * 0.5 > W * 0.5)) and (jr[2] - 24) or (cfoot - 44 - 8);   -- (round 8: the panel on the right half, clear of its handle)
    -- (round 8) the inner screen keeps its party stack over a lifted list's popover (not a talk, not an alert in the
    -- middle): above the popover's top when it is under it, else not at all
    if (lifted and sit ~= 'talk' and not K.compact and F.pop_xy and (F.lifted_shown or 0) == 1) then
        local foot2 = F.pop_xy[2] - 8;
        if (foot2 - stack_top >= 2 * 40) then stack_foot = foot2; guard('party', draw_party, ctx, dl); end
    end   -- (round 7: clear of the handle above the panel)
    local bfoot = foot - 52;
    if (jr and jr.dock and not F.land) then bfoot = jr[2] - 24; end
    if (jr and jr.board and not (F.land and F.beside_chat and not F.beside_chat(jr))) then bfoot = math.min(bfoot, jr[2] - 10); end   -- (r17j, Onzozo: turned, the chat stays put at the bottom-left when the tray opens beside it)   -- (round 14) the stacks over the band, in both turns   -- (round 10) the bubbles above the dock (its handle)
    if (sit == 'compose' and not (jr and (jr.dock or jr.board))) then bfoot = foot; end   -- (round 17b) typing: no band or handle under the stack, it runs down to the bar
    guard('confirm', confirm_and_attack, ctx, sit);
    if (sit ~= 'compose' and compose.open) then compose.open, compose.list = false, false; F.entry = nil; end
    if (F.entry and sit ~= 'compose' and G.now() - F.entry.at > 4) then flog('text entry: the game opened no input line'); F.entry = nil; end
    if (not lifted) then
        -- (the cover's popover covers the stacks' side: they wait under it, not peeking out behind it; pinned ones stay)
        local covered = F.pop ~= nil and not act_pop and (K.compact or (F.land and W < 800));   -- (round 10: the turned cover too)
        -- (Gear Builder's drawer is the whole width, an editor: the stacks, pinned ones too, wait under it, not drawn over it)
        local gb_full = F.drawer ~= nil and F.pop == 'Gear Builder';
        if (gb_full) then covered = true; end
        local pins = gb_full and {} or F.pins;
        if (jr and jr.board and F.band_full and F.land and jr[2] < H * 0.5) then covered = true; end
        if (jr and not jr.board and F.drawer and F.land and jr[2] < H * 0.45) then covered = true; end   -- (safe mode's job page on a short turned screen)   -- (round 14) the band's sections up on a short turned screen: the stacks wait under it
        local ptop = ((not covered or pins.party) and not F.kept('party') and not F.under_page(ctx, 'party')) and guard('party', draw_party, ctx, dl) or nil;   -- (hotfix) never on a game window, the cluster or under a page
        if (ptop and F.pins.party and rects.party and rects.party[1] < W * 0.5) then ptop = nil; end   -- (pinned away: the chips keep the right)
        -- (fixes 12-11) a game window's cluster up (its d-pad on the right wall): the monsters' strip waits (the menu's time, as the fan's)
        if (F.Edge) then guard('edge', F.edge_frame, ctx); end   -- (hotfix tgt) the edge's owner every frame (the target kept across a game window)
        if ((not covered or pins.targets) and not (F.gm_on() and F.land and H < 520)) and not F.kept('targets') then guard('targets', draw_targets, ctx, dl, ptop or stack_top - 6, sit == 'engaged' or (ctx.party and #ctx.party > 1)); end
        -- (round 10) the top: the target plate in the middle, the vitals (turned) and the chips at the left
        buffs_top, buffs_maxw = nil, nil;
        local plate = (not covered and not F.kept('plate') and not F.game_on('target')) and guard('plate', draw_plate, ctx, dl) or nil;   -- (12-11d) the game's own target bar instead
        if (covered or not plate) then F.plate_rect = nil; end   -- (fixes 12-11b: not drawn, kept off a game window, too)   -- (r17f panels: a plate not drawn claims no slot; the open band's Edit turned said "job over plate")
        local lw = plate and plate.beside and (plate[1] - 8 - M) or math.floor(math.min(W * 0.45, 340));
        local ltop = (plate and not plate.beside) and (plate[2] + plate[4] + 8) or stack_top;
        if (F.pins.party and rects.party and rects.party[1] < W * 0.5 and rects.party[2] < ltop + 80) then ltop = math.max(ltop, rects.party[2] + rects.party[4] + 8); end   -- (round 14: the vitals under a party pinned at the left)
        if ((F.land or F.drawer) and not covered) then   -- (round 15: the drawer's middle no longer repeats them)
            local saved = stack_top; stack_top = ltop;
            local vb = (not F.kept('vitals')) and guard('vitals', draw_vitals, ctx, dl, lw) or nil;
            stack_top = saved;
            if (vb) then ltop = vb + 8; end
        end
        if (plate or F.land or F.drawer) then buffs_top, buffs_maxw = ltop, lw; end
        F.buffs_beside(ctx, plate, covered);   -- (polish: turned, the buffs on the vitals' row; F.draw is at the upvalue limit)
        F.buffs_typing = (sit == 'compose' and K.compact);   -- (round 17b) the cover upright (the layer over the keys is wider than tall: not F.land's sense)
        -- (fix2) the buffs ride the vitals' row: the vitals kept off a game window, the buffs with them (never slid into
        -- the vitals' empty place, onto the window's title, now the HUD's windows no longer hide them)
        if ((not covered or pins.buffs) and not F.kept('buffs') and not ((F.land or F.drawer) and not covered and F.kept('vitals') and not pins.buffs) and not F.game_on('buffs')) then guard('buffs', draw_buffs, ctx, dl); end   -- (12-11d) the game's own status icons instead
        local cy = (not F.kept('cast')) and guard('castbar', draw_castbar, ctx, dl, foot, jr) or nil;
        if (cy and not F.pins.cast) then bfoot = cy - 8; end   -- (the bubbles above it: never under or over it)
        guard('pinned', draw_pinned_pops, ctx, dl);
        guard('follow', F.draw_follow, ctx, dl, sit);
        if (not F.kept('content')) then guard('content', F.draw_content, ctx, dl, sit); end   -- (fullui-sortie)
        F.roetrack_rect = nil;
        if (F.cfg.roe_tracker == true and not covered and not F.kept('roetrack')) then guard('roetrack', F.draw_roetrack, ctx, dl, sit); end   -- (roe3) the RoE tracker, off by default
        local dock_up = jr and jr.dock;
        if (F.drawer and F.cfg.fan ~= false and sit ~= 'compose') then
            if (F.pop == nil and not F.side_tray_off()) then count = count + (guard('fan', F.draw_fan, ctx, dl, cfoot, sit) or 0); else F.fan_open = nil; F.fan_rect = nil; F.fan_boxes = nil; end
        elseif (F.pop == nil and not (dock_up and #F.acts == 0)) then count = count + (guard('cluster', draw_cluster, ctx, dl, cfoot, sit, dock_up) or 0); end
        if (sit ~= 'compose' and F.drawer) then guard('home', draw_home, ctx, dl, sit, jr);   -- (round 14) the band and the pad's drawer
        elseif (sit ~= 'compose') then guard('handle', draw_job_handle, ctx, dl, sit, jr); end   -- (round 10: the compose bar is on the foot)
    elseif (F.drawer) then guard('home', draw_home, ctx, dl, sit, jr);   -- (hot-fuback) a lifted window / talk: the mode button stays
    end
    -- the bubbles: on the left, not under the job's panel when it is up beside them
    bubble_maxw = nil;
    if (jr and jr[1] + jr[3] * 0.5 > W * 0.5) then bubble_maxw = jr[1] - 2 * M; end
    F.save_ctx = ctx;
    guard('bubbles', draw_bubbles, dl, lifted and (H - M) or bfoot, F.pop == 'Chat', ctx);
    if (Moments and F.feature('moments')) then   -- (round 13) under the sheets and menus, over the HUD; never a finger
        guard('moments', function () Moments.update(ctx); Moments.draw(dl, W, H, TOP, F.plate_rect, rects); end);
    end
    if (F.loot_on() and not F.page_up()) then guard('lootfloat', F.draw_lootfloat, ctx, dl, sit); end   -- (pg-loot) over the HUD, never a finger
    guard('toast', draw_toast, ctx, dl);
    if (Dock and Dock.flush_callout) then guard('callout', Dock.flush_callout, dl); end   -- (round 17, step 1) the band's hold callout over the stacks
    guard('side_catch', F.side_catcher);
    guard('fan_catch', F.fan_catcher);
    -- (r17f) the slot registry (xi_ui_slots): this frame's elements by owner, for the overlap assertions and for
    -- surfaces that ask Sl.room before they place themselves (next frame)
    if (F.Slots) then
        local Sl = F.Slots;
        Sl.begin(W, H);
        for id, r in pairs(rects) do if (type(r) == 'table' and r[3]) then Sl.claim(id, r[1], r[2], r[3], r[4]); end end
        if (F.plate_rect) then Sl.claim('plate', F.plate_rect[1], F.plate_rect[2], F.plate_rect[3], F.plate_rect[4]); end
        for _, c in ipairs((F.Follow and F.Follow.chips) or {}) do Sl.claim('follow', c[1], c[2], c[3], c[4]); end
        for _, b in ipairs(F.fan_rects or {}) do local q = b.box; if (q) then Sl.claim('fan', q[1], q[2], q[3] - q[1], q[4] - q[2]); end end   -- (r17f targeting: each button and its label)
    end   -- (r17f) the open fan's catcher of a tap elsewhere: after the HUD's zones
    if (F.PetBar) then guard('petbar', F.PetBar.flush, ctx, dl); end   -- (r17f petbar) its popover over the stacks, its slot claims
    if (classic) then guard('classic', draw_classic, ctx, dl); end
    if (not classic) then guard('gameown', F.draw_game_own, ctx, dl, sit); end   -- (r17i) the game's own window: its rows take a tap
    if (sit == 'event') then guard('event', draw_event_pill, ctx, dl); end   -- (r17f) a cutscene: the HUD back on a tap (lane prompts: beside a choice card too)
    if (sit == 'compose') then K.layer = 'compose'; guard('compose', draw_compose, ctx, dl); end   -- (round 9) over the rest (the stacks start under it)
    F.draw_find(ctx, dl);   -- (fullui-tray) the search over the keyboard, over the HUD and the bar's foot
    F.draw_map_ov(ctx, dl, sit);   -- (map2) the Map overlay (its own function: this one is at LuaJIT's 60 upvalues)
    if (F.pop and not lifted) then
        K.layer = 'pop';
        local okp = true;
        if (act_pop) then okp = guard('fightmenu', draw_actions_pop, ctx, dl) ~= 'x'; else okp = guard('sheet', draw_popover, ctx, dl) ~= 'x'; end
        if (F.broken.sheet or F.broken.fightmenu) then F.pop = nil; F.broken.sheet, F.broken.fightmenu = nil, nil; F.errs.sheet, F.errs.fightmenu = 0, 0; end   -- (a sheet that keeps failing closes; it may open again)
    else pop_was = nil; if (F.pop == nil) then F.draw_pop_ghost(dl); end end
    K.layer = nil;
    if (moving) then guard('guides', draw_guides, dl); end
    if (menu) then K.layer = 'menu'; guard('menu', draw_menu, ctx, dl); if (F.broken.menu) then menu = nil; F.broken.menu = nil; end end
    if (coach) then K.layer = 'coach'; guard('coach', draw_coach, ctx, dl); end
    if (not lifted) then F.draw_detail(ctx, dl); end   -- (r17r1) an action's card, over the sheets
    K.blocks, K.layer = {}, nil;   -- (the job's page and the band pages draw with no layers)
    for id, _ in pairs(rects) do if (id ~= 'chat' and id ~= 'cast') then count = count + 1; end end
    if (xi and xi.panel and xi.panel.hits) then pcall(xi.panel.hits, hits); end
    F.count = count;
    for id, r in pairs(rects) do if (type(r) == 'table' and r[3]) then F.mem_rects[id] = r; end end   -- (fixes 12-11b) F.kept's memory
    if (F.plate_rect) then F.mem_rects.plate = F.plate_rect; end
    F.frame_rects = rects;   -- (round 17b) this frame's elements, read by the previews' overlap check
    if (F.BurstDock) then local okbd, ebd = pcall(F.BurstDock.update, F, W, H, M); if (not okbd) then F.fail('burstdock', ebd); end end   -- (hot-burst) the nodules' window, told to the bands
    if (Nat) then if (Nat.inject) then Nat.run_inject(); end pcall(Nat.finish); end   -- (round 17, step 2) the native pieces said this frame, sent as one
    -- (round 7) a line in the log when what the layer shows changes (at most every 2 s): proof for a live run
    local now = os.time();
    local sig = ('sit=%s party=%d tidx=%d drawn=%d host=%s pop=%s job=%s trusts=%s %dx%d'):format(tostring(sit), #(ctx.party or {}),
        tonumber(ctx.tidx) or 0, count, tostring(F.lifted_shown or 0), tostring(F.pop), tostring(jr ~= nil), tostring(trusts_on()), W, H);
    if (sig ~= F.diag_sig and now - (F.diag_t or -10) >= 2) then   -- (to the log only: print is the chat's, a bubble)
        F.diag_sig, F.diag_t = sig, now;
        flog(sig);
    end
    return count;
end

return F;
