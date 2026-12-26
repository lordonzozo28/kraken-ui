--[[
  xi_ui_parts -- (toggles, Onzozo: "start adding toggle for everything that we've customized ... default game chat window
  or name plates or party ... anything that doesn't break the game. Let's just expose a ui toggle") ONE registry of
  every piece of the game's interface Full UI replaces, hides or adds. Each part:
    id, name, group, ours (what Full UI does, one line), game (what you get instead, one line)
    kind   'swap': Full UI's or the game's own | 'add': a piece of ours, on or off
    get(cfg) -> true while Full UI's is used; set(cfg, ours)
    avail(cfg) -> nil when the row can be switched, else the reason it can't (shown greyed, never hidden):
           'host' rows wait for the app's per-window pass; 'never' rows would strand a touch player
    when   'any' (switched at once) | 'calm' (not while fighting: the row waits)
  The Customize page (Layout > Customize) and /fullui use are built from it; the old one-off commands (/fullui bubble,
  caps, menus, map, warps, loot, expbar...) set the very same settings, so they stay as they were.
  Nothing here sends a packet; the only command any row says is the game's own /names (as the chips always did).
--]]

local P = {};

local function F() return package.loaded['xi_ui_float']; end
local function nonfalse(k) return function (c) return c[k] ~= false; end, function (c, v) c[k] = v and true or false; end; end
local function noflag(k) return function (c) return not c[k]; end, function (c, v) c[k] = not v; end; end

-- the game's menus a page of ours can hand back to (the host opens these by name: modern.c FU_OPEN_OK)
local GAME_PAGES = {
    { id = 'pg_equipment', label = 'Equipment', menu = 'equip' },
    { id = 'pg_magic', label = 'Magic', menu = 'mgcmenu' },
    { id = 'pg_abilities', label = 'Abilities', menu = 'abimenu' },
    { id = 'pg_merits', label = 'Merits', menu = 'merit1' },
    { id = 'pg_macros', label = 'Macros', menu = 'macro' },
    { id = 'pg_config', label = 'Config', menu = 'configwi' },
};
P.GAME_PAGES = GAME_PAGES;

local HOST = 'Needs the next app update';
local function host_ok(bit) local p = F(); return p and p.game_parts_ok and p.game_parts_ok(bit); end

P.GROUPS = { 'Over the picture', 'Talking to people', 'Menu and pages', 'Controls', 'Look and feel' };

local L = {};
local function add(t) L[#L + 1] = t; t.when = t.when or 'any'; return t; end

-- Over the picture
do local g, s = nonfalse('hide_names');
add({ id = 'names', group = 'Over the picture', name = 'Names over heads', kind = 'swap', get = g, set = s,
    ours = 'Hidden: the target chips name things', game = 'The game\'s own name plates',
    avail = function (c) if (c.follow == false or c.pad == 'classic') then return 'The game\'s plates show while the target chips are off'; end end }); end
-- (fixes 12-11, Onzozo: "I'd also like to be able to individually toggle on and off my own name without turning off all
-- of them") (12-11d) the game's own per-entity "no name" bit (Render.Flags2 0x08, xi_ui_names): your name alone goes,
-- the others stay as the Names row has them. Local display only; put back when switched on or Full UI goes off
add({ id = 'my_name', group = 'Over the picture', name = 'My own name', kind = 'swap',
    get = function (c) return c.my_name ~= false; end, set = function (c, v) c.my_name = v and true or false; end,
    ours = 'Your name over your head', game = 'Your name hidden, the others kept',
    avail = function () local p = F(); if (p and p.Names and p.Names.OFF) then return 'Stopped by its safety this session (see fullui.log)'; end end });
-- (12-11d, Onzozo: the game's faint name over a monster our chip already names) the same bit on each entity a chip names
add({ id = 'chip_names', group = 'Over the picture', name = 'Game names under chips', kind = 'swap',
    get = function (c) return c.chip_names ~= 'game'; end, set = function (c, v) c.chip_names = v and 'ours' or 'game'; end,
    ours = 'Only the chip names it', game = 'The game\'s name too, over the chip',
    avail = function (c) if (c.follow == false or c.pad == 'classic') then return 'Comes with the target chips'; end
        local p = F(); if (p and p.Names and p.Names.OFF) then return 'Stopped by its safety this session (see fullui.log)'; end end });
do local g, s = nonfalse('npc_chips');
add({ id = 'npc_chips', group = 'Over the picture', name = 'NPC chips', kind = 'add', get = g, set = s,
    ours = 'Names over NPCs near you: tap to target, Talk or Trade', game = 'Only the NPC you have targeted',
    avail = function (c) if (c.follow == false) then return 'Comes with the target chips'; end end }); end
do local g, s = nonfalse('follow');
add({ id = 'chips', group = 'Over the picture', name = 'Target chips', kind = 'swap', get = g, set = s,
    ours = 'Tap a name chip to target', game = 'Tap the monster itself (the game\'s cursor)' }); end
add({ id = 'chat_float', group = 'Over the picture', name = 'Chat over the picture', kind = 'add',
    get = function (c) return c.chat ~= 'page'; end, set = function (c, v) c.chat = v and 'float' or 'page'; end,
    ours = 'Lines float up and fade', game = 'On the Chat page only' });
do local g, s = nonfalse('log_combined');
add({ id = 'log', group = 'Over the picture', name = 'Combined log', kind = 'add', get = g, set = s,
    ours = 'Chat and battle in one list', game = 'Separate tabs' }); end
add({ id = 'log_stacks', group = 'Over the picture', name = 'Chat and combat apart', kind = 'add',
    get = function (c) return c.log_merge ~= true; end, set = function (c, v) c.log_merge = (not v) or nil; end,
    ours = 'Two stacks: chat at the foot, combat above it', game = 'One combined stack',
    avail = function (c) if (c.log_combined == false or c.chat == 'page') then return 'Comes with the combined log'; end end });
-- (12-11e, Onzozo: "when I meant 2 smokestacks, I meant 2 smokestacks horizontally on the same plane") the combat column
-- at the left edge and chat beside it (default), or the fixes 12-11 arrangement: combat above chat
add({ id = 'log_side', group = 'Over the picture', name = 'Stacks side by side', kind = 'swap',
    get = function (c) return c.log_stacks ~= 'stacked'; end, set = function (c, v) c.log_stacks = v and 'side' or 'stacked'; end,
    ours = 'Side by side: combat at the edge, chat beside it', game = 'One above the other: combat over chat',
    avail = function (c) if (c.log_combined == false or c.chat == 'page') then return 'Comes with the combined log'; end
        if (c.log_merge == true) then return 'Comes with chat and combat apart'; end end });
-- (12-11e, Onzozo: "let's not consolidate the hits in the chat log") off: every hit and miss its own line
add({ id = 'log_combine', group = 'Over the picture', name = 'Combine repeated hits', kind = 'add', default = false,
    get = function (c) return c.log_combine_hits == true; end, set = function (c, v) c.log_combine_hits = v and true or false; end,
    ours = 'Repeats in one row: "x4, 1,284 total"', game = 'Every hit and miss its own line',
    avail = function (c) if (c.log_combined == false or c.chat == 'page') then return 'Comes with the combined log'; end end });
do local g, s = nonfalse('loot_float');
add({ id = 'loot', group = 'Over the picture', name = 'Treasure with Lot and Pass', kind = 'add', get = g, set = s,
    ours = 'A card for each drop', game = 'A banner; Treasure in the Menu' }); end
do local g, s = nonfalse('expbar');
add({ id = 'expbar', group = 'Over the picture', name = 'EXP bar', kind = 'add', get = g, set = s,
    ours = 'A hairline of EXP or points', game = 'Off' }); end
do local g, s = noflag('no_moments');
add({ id = 'moments', group = 'Over the picture', name = 'Moments', kind = 'add', get = g, set = s,
    ours = 'Zone titles, fight start, foe defeated', game = 'Off' }); end
do local g, s = nonfalse('petbar');
add({ id = 'petbar', group = 'Over the picture', name = 'Pet bar', kind = 'add', get = g, set = s,
    ours = 'Your pet\'s commands beside the band', game = 'Off' }); end
add({ id = 'game_log', group = 'Over the picture', name = 'Chat window', kind = 'swap', host = 1,
    get = function (c) return not (c.game_parts or {}).log; end, set = function (c, v) c.game_parts = c.game_parts or {}; c.game_parts.log = not v or nil; end,
    ours = 'Chat bubbles and the Chat page', game = 'The game\'s own log (to read; type with the bar)',
    avail = function () if (not host_ok(1)) then return HOST; end end });
add({ id = 'game_party', group = 'Over the picture', name = 'Party list', kind = 'swap', host = 2,
    get = function (c) return not (c.game_parts or {}).party; end, set = function (c, v) c.game_parts = c.game_parts or {}; c.game_parts.party = not v or nil; end,
    ours = 'Party frames and one-tap casts', game = 'The game\'s own party list (to read, not to tap)',
    avail = function () if (not host_ok(2)) then return HOST; end end });
add({ id = 'game_target', group = 'Over the picture', name = 'Target bar', kind = 'swap', host = 4,
    get = function (c) return not (c.game_parts or {}).target; end, set = function (c, v) c.game_parts = c.game_parts or {}; c.game_parts.target = not v or nil; end,
    ours = 'The target bar at the top', game = 'The game\'s own target window',
    avail = function () if (not host_ok(4)) then return HOST; end end });
add({ id = 'game_buffs', group = 'Over the picture', name = 'Status icons', kind = 'swap', host = 8,
    get = function (c) return not (c.game_parts or {}).buffs; end, set = function (c, v) c.game_parts = c.game_parts or {}; c.game_parts.buffs = not v or nil; end,
    ours = 'Icons with timers under your bars', game = 'The game\'s own row of icons',
    avail = function () if (not host_ok(8)) then return HOST; end end });

-- Talking to people
do local g, s = nonfalse('bubble');
add({ id = 'bubble', group = 'Talking to people', name = 'Speech bubble', kind = 'swap', get = g, set = s,
    ours = 'The NPC\'s words in a bubble, typed out', game = 'The story card' }); end
add({ id = 'game_talk', group = 'Talking to people', name = 'Talk window', kind = 'swap', host = 32,
    get = function (c) return not (c.game_parts or {}).talk; end, set = function (c, v) c.game_parts = c.game_parts or {}; c.game_parts.talk = not v or nil; end,
    ours = 'The bubble or the card', game = 'The game\'s own message window',
    avail = function () if (not host_ok(32)) then return HOST; end end });
add({ id = 'menus', group = 'Talking to people', name = 'NPC choices as cards', kind = 'swap',
    get = function (c) return c.menus == 'auto'; end, set = function (c, v) c.menus = v and 'auto' or 'native'; end,   -- (hot-fuback) off by default: the game's own window
    ours = 'A card when every choice was read', game = 'The game\'s own list, with the arrows and OK' });
add({ id = 'confirm', group = 'Talking to people', name = 'Confirm attacks', kind = 'swap',
    get = function (c) return c.confirm ~= 'menu'; end, set = function (c, v) c.confirm = v and 'attack' or 'menu'; end,
    ours = 'Confirm on a monster: attack it', game = 'Confirm on a monster: the game\'s menu' });
add({ id = 'toasts', group = 'Talking to people', name = 'Tells and invites', kind = 'add',
    get = function () return true; end, set = function () end, ours = 'A card for each', game = 'Off',
    avail = function () return 'Always on: with the game\'s log hidden it is the only place they show'; end });

-- Menu and pages
do local g, s = noflag('no_map');
add({ id = 'map', group = 'Menu and pages', name = 'Map', kind = 'swap', get = g, set = s,
    ours = 'The area\'s map with you and your party', game = 'The game\'s own /map' }); end
for _, pg in ipairs(GAME_PAGES) do
    add({ id = pg.id, group = 'Menu and pages', name = pg.label, kind = 'swap', page = pg.label, menu = pg.menu,
        get = function (c) return not (c.game_pages or {})[pg.label]; end,
        set = function (c, v) c.game_pages = c.game_pages or {}; c.game_pages[pg.label] = (not v) or nil; end,
        ours = 'Full UI\'s page', game = 'The game\'s own window' });
end
-- (curate, Onzozo 11 Dec: "we should purely be a full UI overhaul on everyday actions, but when you want to get into menus
-- we let the game display that normally") the pages of ours that have a game window to stand back for: off, the Menu
-- entry (and the entries merged into it) opens the game's own window, the cluster beside it. ROUTE: the window each
-- Menu entry opens then (menuwind, the game's own main menu, where no window of its own opens by name)
local MORE_PAGES = {
    { id = 'pg_progress', label = 'Progress', name = 'Quests, missions, key items', ours = 'Full UI\'s Progress page', game = 'The game\'s own windows' },
    { id = 'pg_standing', label = 'Standing', ours = 'Full UI\'s cards: Unity, Campaign, Conquest', game = 'The game\'s own menu' },
    { id = 'pg_search', label = 'Search', ours = 'Full UI\'s Search page', game = 'The game\'s own menu' },
    { id = 'pg_synthesis', label = 'Synthesis', ours = 'Full UI\'s Synthesis page', game = 'The game\'s own menu' },
    { id = 'pg_party', label = 'Party', name = 'Party options', ours = 'Full UI\'s Party page', game = 'The game\'s own menu' },
    { id = 'pg_status', label = 'Status', ours = 'Full UI\'s Status page', game = 'The game\'s own menu' },
    { id = 'pg_trusts', label = 'Trusts', name = 'Trusts page', ours = 'Browse, summon and save sets', game = 'No page: trusts from Magic, sets in the tray' },
};
P.MORE_PAGES = MORE_PAGES;
P.ROUTE = { Equipment = 'equip', Magic = 'mgcmenu', Abilities = 'abimenu', Merits = 'merit1', Macros = 'macro', Config = 'configwi',
    Progress = 'quest00', Quests = 'quest00', Missions = 'missionm', ['Key Items'] = 'menuwind', Currencies = 'menuwind',
    Standing = 'menuwind', Search = 'menuwind', Synthesis = 'menuwind', Party = 'menuwind', Status = 'menuwind' };
for _, pg in ipairs(MORE_PAGES) do
    add({ id = pg.id, group = 'Menu and pages', name = pg.name or pg.label, kind = 'swap', page = pg.label,
        get = function (c) return not (c.game_pages or {})[pg.label]; end,
        set = function (c, v) c.game_pages = c.game_pages or {}; c.game_pages[pg.label] = (not v) or nil; end,
        ours = pg.ours, game = pg.game });
end
-- (curate) every other game window a sheet of ours stands in for (shops, the auction, delivery, trade, job change, the
-- world's alerts, the generic list): off, the game's own window and the cluster (xi_ui_market / jobs / world claims,
-- xi_ui_float draw_classic)
add({ id = 'windows', group = 'Menu and pages', name = 'Other game windows', kind = 'swap',
    get = function (c) return c.windows ~= 'game'; end, set = function (c, v) c.windows = v and 'ours' or 'game'; end,
    ours = 'Full UI\'s sheet: shops, auction, delivery, trade, alerts', game = 'The game\'s own window, the Touch Controller for it' });
-- (curate) the Menu cut to Full UI's own pages and one "Game menu" entry (the game's own main menu)
add({ id = 'menu_short', group = 'Menu and pages', name = 'Short Menu', kind = 'add', default = false,
    get = function (c) return c.menu_curated == true; end, set = function (c, v) c.menu_curated = v and true or false; end,
    ours = 'Full UI\'s pages and one Game menu entry', game = 'Every entry' });
add({ id = 'pg_items', group = 'Menu and pages', name = 'Items', kind = 'swap', get = function () return true; end, set = function () end,
    ours = 'Full UI\'s bags', game = 'The game\'s own window', avail = function () return 'The game\'s item window cannot be opened from the Menu yet'; end });
-- (12-11e roe2) the Menu's Records of Eminence: Full UI's page (the game's window by itself whenever the objectives are
-- not read on this build) or always the game's own window, through its menus
add({ id = 'pg_roe', group = 'Menu and pages', name = 'Records of Eminence', kind = 'swap',
    get = function (c) return c.roe_page ~= 'game'; end, set = function (c, v) c.roe_page = v and 'ours' or 'game'; end,
    ours = 'Full UI page (the game\'s window when not read)', game = 'The game\'s window (Quests)' });
add({ id = 'roe_tracker', group = 'Over the picture', name = 'Records of Eminence tracker', kind = 'add', default = false,
    get = function (c) return c.roe_tracker == true; end, set = function (c, v) c.roe_tracker = v and true or false; end,
    ours = 'The limited-time objective and up to 3 pinned ones', game = 'Off' });   -- (roe3)
add({ id = 'warps', group = 'Menu and pages', name = 'One-tap warps', kind = 'add', default = false,
    get = function (c) return c.warps == true; end, set = function (c, v) c.warps = v and true or false; end,
    ours = 'Travel warps you from the page', game = 'Off: walk to the Home Point' });

-- Controls
do local g, s = nonfalse('native_keyboard');
add({ id = 'keyboard', group = 'Controls', name = 'iOS keyboard bar', kind = 'add', get = g, set = s,
    ours = 'iOS\'s own text bar over the keyboard', game = 'Full UI\'s drawn bar',
    note = 'The game\'s own chat line needs the next app update' }); end
add({ id = 'pad', group = 'Controls', name = 'Pad in a drawer', kind = 'swap', when = 'calm',
    get = function (c) return c.pad ~= 'classic'; end, set = function (c, v) c.pad = v and 'drawer' or 'classic'; end,
    ours = 'The pad behind a handle', game = 'The classic pad, always out' });
do local g, s = nonfalse('dock');
add({ id = 'dock', group = 'Controls', name = 'Action dock', kind = 'add', get = g, set = s,
    ours = 'Favourites under your thumb', game = 'The band\'s grid' }); end
add({ id = 'band', group = 'Controls', name = 'Job band', kind = 'add', get = function () return true; end, set = function () end,
    ours = 'Your actions on glass', game = 'Off', avail = function () return 'The way to act on a touch screen: use Pad or Game mode instead'; end });
add({ id = 'sticks', group = 'Controls', name = 'Movement sticks', kind = 'add', get = function () return true; end, set = function () end,
    ours = 'Move and look with your thumbs', game = 'Off', avail = function () return 'The only way to move on glass'; end });

-- Look and feel
do local g, s = noflag('no_motion');
add({ id = 'motion', group = 'Look and feel', name = 'Animations', kind = 'add', get = g, set = s,
    ours = 'Sheets slide and fade', game = 'They just appear' }); end
do local g, s = noflag('no_haptics');
add({ id = 'haptics', group = 'Look and feel', name = 'Haptics', kind = 'add', get = g, set = s,
    ours = 'A light tap under your thumb', game = 'Off' }); end
do local g, s = noflag('no_art');
add({ id = 'art', group = 'Look and feel', name = 'Pictures', kind = 'add', get = g, set = s,
    ours = 'Icons and trust portraits', game = 'Drawn symbols' }); end
do local g, s = nonfalse('caps');
add({ id = 'caps', group = 'Look and feel', name = 'Caps in blue', kind = 'add', get = g, set = s,
    ours = 'Capped levels and skills in blue', game = 'Plain' }); end
-- (fanicons, Onzozo 11 Dec: "I'm not in love with these icons") the round action buttons' pictures: painted emblems
-- (addons/fullui/art/fan_*.png) or the white line symbols; (Onzozo picked the painted medallions, 11 Dec) painted by default
add({ id = 'fan_icons', group = 'Look and feel', name = 'Action button icons', kind = 'add',
    get = function (c) return c.fan_icons == 'painted'; end, set = function (c, v) c.fan_icons = v and 'painted' or 'line'; end,
    ours = 'Painted emblems', game = 'White line symbols' });
-- (floaticons, Onzozo 11 Dec: "can we generate icons for this stuff, like the floating text for gold, XP, limit points")
-- a painted icon left of every floating line: loot, points, banners, the defeat capsule, the EXP numbers
do local g, s = nonfalse('float_icons');
add({ id = 'float_icons', group = 'Look and feel', name = 'Floating text icons', kind = 'add', get = g, set = s,
    ours = 'A painted icon beside each floating line', game = 'Text only' }); end
do local g, s = nonfalse('tile_names');
add({ id = 'tile_names', group = 'Look and feel', name = 'Names on tiles', kind = 'add', get = g, set = s,
    ours = 'A name under each band tile', game = 'Icons only' }); end
-- (12-11f heat, Onzozo: "the game is starting to HOT") the game's own frame-rate pick (Config > Modern > Performance >
-- Frame Rate, kept by the app across starts) from Customize: 30 fps halves the game's work and ours. Off by default;
-- read from the app each time, so the Config pick and this row always agree
local function fr() return xi and xi.panel and type(xi.panel.frame_rate) == 'function' and xi.panel.frame_rate or nil; end
add({ id = 'battery', group = 'Look and feel', name = 'Battery saver (30 fps)', kind = 'add', default = false,
    get = function () local f = fr(); if (f == nil) then return false; end local ok, d = pcall(f); return ok and d == 2; end,
    set = function (_, v) local f = fr(); if (f) then pcall(f, v and 2 or 1); end end,
    ours = '30 frames a second: cooler, longer battery', game = '60 frames a second',
    avail = function () if (fr() == nil) then return 'Needs the 12-11f app'; end end });
-- (hot-strip, Onzozo 11 Dec: "make the background standard again, just match the fullui schemes. lets hide the job specific
-- ones in a layout menu") the pad's per-job skins (pictures and colours) as an option, off by default: off, the pad and
-- Touch Controller's strip in Full UI's dark glass. Kept by the app (Documents/pad-skins.txt), read from it each time;
-- no setting saved (every phone from before) reads off
local function ps() return xi and xi.panel and type(xi.panel.pad_skins) == 'function' and xi.panel.pad_skins or nil; end
add({ id = 'pad_skins', group = 'Controls', name = 'Job pad skins', kind = 'add', default = false,
    get = function () local f = ps(); if (f == nil) then return false; end local ok, on = pcall(f); return ok and on == true; end,
    set = function (_, v) local f = ps(); if (f) then pcall(f, v and true or false); end end,
    ours = 'The pad in your job\'s colours and pictures', game = 'Full UI\'s dark glass',
    avail = function () if (ps() == nil) then return 'Needs the 12-11h app'; end end });
-- (matte, Onzozo 25 Dec: "Matte black it is") the pad's look when no job skin is loaded: the black controller (the app's
-- default) or crystal, the look before. Kept by the app (Documents/pad-look.txt), read from it each time
local function pl() return xi and xi.panel and type(xi.panel.pad_look) == 'function' and xi.panel.pad_look or nil; end
add({ id = 'pad_look', group = 'Controls', name = 'Matte black pad', kind = 'add', default = true,
    get = function () local f = pl(); if (f == nil) then return false; end local ok, on = pcall(f); return ok and on == true; end,
    set = function (_, v) local f = pl(); if (f) then pcall(f, v and true or false); end end,
    ours = 'The pad as a matte black controller', game = 'Crystal and mythril, the look before',
    avail = function () if (pl() == nil) then return 'Needs the Matte black app'; end end });

-- (hot-flap, Onzozo 11 Dec: "i don't like the transition either" / "needs to be like a zoom in and zoom out animation") how a
-- game menu session's switch between Full UI and the Touch Controller looks: Zoom (iOS's app open: the piece leaving
-- shrinks a little and fades, the one arriving grows into place, ~220 ms), Fade (~150 ms), None. Kept by the app
-- (Documents/transition.txt, xi.panel.transition), read from it each time; a choice of three, so not one of the switch
-- rows (P.LIST) - its own section in Customize
local function tr() return xi and xi.panel and type(xi.panel.transition) == 'function' and xi.panel.transition or nil; end
P.TRANSITION = { id = 'transition', group = 'Look and feel', name = 'Transition', default = 'zoom',
    choices = { { id = 'zoom', name = 'Zoom', sub = 'The pad grows in as Full UI shrinks away (default)' },
        { id = 'fade', name = 'Fade', sub = 'A short cross-fade' },
        { id = 'none', name = 'None', sub = 'Switch at once' } },
    get = function () local f = tr(); if (f == nil) then return 'zoom'; end local ok, v = pcall(f); return (ok and (v == 'fade' or v == 'none')) and v or 'zoom'; end,
    set = function (v) local f = tr(); if (f and (v == 'zoom' or v == 'fade' or v == 'none')) then pcall(f, v); end end,
    avail = function () if (tr() == nil) then return 'Needs the 12-11j app'; end end };

P.LIST = L;
P.BY = {};
for _, p in ipairs(L) do P.BY[p.id] = p; end

local function cfg() local f = F(); return f and f.cfg or nil; end
function P.why_not(p, c) c = c or cfg() or {}; return p.avail and p.avail(c) or nil; end
function P.is_ours(p, c) c = c or cfg() or {}; local ok, v = pcall(p.get, c); return (not ok) or v ~= false; end

-- busy: the player is fighting (a 'calm' row waits)
P.fighting = false;
local function fighting()
    if (P.fighting) then return true; end
    local okG, G = pcall(require, 'xi_ui_game');
    if (not okG or type(G) ~= 'table' or not G.my_status) then return false; end
    local ok, st = pcall(G.my_status);
    return ok and st == 1;
end

-- one row switched; returns nil or why it was not. ctx: to save (xi_ui_float's file)
function P.set(id, ours, ctx)
    local p = P.BY[id];
    if (p == nil) then return 'no part "' .. tostring(id) .. '"'; end
    local c = cfg();
    if (c == nil) then return 'Full UI is not loaded'; end
    local why = P.why_not(p, c);
    if (why) then return why; end
    if (p.when == 'calm' and fighting()) then return 'Not while fighting'; end
    p.set(c, ours and true or false);
    P.after(ctx);
    return nil;
end

-- every switchable row at once: 'ours' (Reset all to Full UI) or 'game' (everything to the game's own / off)
function P.all(which, ctx)
    local c = cfg();
    if (c == nil) then return 0; end
    local n = 0;
    -- twice: a row greyed by another (names, while the chips are off) is switched once that one has been
    for _ = 1, 2 do
        for _, p in ipairs(L) do
            if (not P.why_not(p, c) and not (p.when == 'calm' and fighting()) and not (which == 'ours' and p.default == false)) then
                local want = (which == 'ours');   -- (a row off by default, the warps: left as it is by 'ours')
                if (P.is_ours(p, c) ~= want) then p.set(c, want); n = n + 1; end
            end
        end
    end
    P.after(ctx);
    return n;
end

-- after a change: saved, and the pieces that read their switch once told (the bubble and the caps: F.showcase_sync)
function P.after(ctx)
    local f = F();
    if (f == nil) then return; end
    if (f.save) then pcall(f.save, ctx or f.ctx); end
    if (f.showcase_sync) then pcall(f.showcase_sync); end
    if (f.game_parts_sync) then pcall(f.game_parts_sync); end
end

-- the Menu's page rows: the game's own window for this entry? (xi_ui_menu Menu.activate)
function P.game_page(label)
    local c = cfg();
    return c ~= nil and type(c.game_pages) == 'table' and c.game_pages[label] == true;
end

-- (curate) the Menu entry's way when Customize has it as the game's: the window to open (a name for ctx.open_menu), or
-- nil: Full UI's page as always. e: a Menu entry (xi_ui_menu ENTRIES). An entry merged into a page follows that page
-- second result: a page of ours instead (Trusts: the Magic page, where the trusts are cast)
P.ROUTE_PAGE = { Trusts = 'Magic' };
function P.game_route(e)
    if (type(e) ~= 'table' or e.label == nil) then return nil; end
    if (not (P.game_page(e.label) or (e.merged and P.game_page(e.merged)))) then return nil; end
    if (P.ROUTE_PAGE[e.label]) then return nil, P.ROUTE_PAGE[e.label]; end
    return P.ROUTE[e.label] or e.menu or 'menuwind';
end
-- a Menu entry left out: the Short Menu keeps Full UI's own pages only; a page as the game's with no window to open
-- (Trusts: Magic casts them) goes; the Progress tile goes when its entries are the game's (they show instead)
-- (curate 2, Onzozo: "streamlined") the Menu: the lists that feed the action bar, Layout, and the game's own main menu.
-- Items, Equipment and Map belong on the bottom bar; until that bar is built (P.BAR_BUILT) they stay here too
P.BAR_BUILT = false;   -- (fix2, Onzozo 19:18Z) no bottom bar under any preset: the side pair (xi_ui_side) has its entries; xi_ui_bar stays for its moves and Mog House rules
P.SHORT_MENU = { Magic = true, Abilities = true, Layout = true, ['Game menu'] = true };
P.BAR = { 'Items', 'Equipment', 'Map', 'Menu' };   -- the bottom bar's order (the bar itself: not built yet)
if (not P.BAR_BUILT) then P.SHORT_MENU.Items, P.SHORT_MENU.Equipment, P.SHORT_MENU.Map = true, true, true; end
-- (hotfix bar, the coordinator: nothing unreachable) Full UI's pages with no game window to stand back for: a small
-- "More" group under the rest, Curated's Menu only
-- (hud review) Gear Builder only: History, Wide Scan and Sortie are by their slash commands, as in the Kraken menu
P.MORE_MENU = { ['Gear Builder'] = true };
for l in pairs(P.MORE_MENU) do P.SHORT_MENU[l] = true; end
-- the Menu section an entry shows in: More for these under the Short Menu, else its own
function P.menu_sec(e)
    local c = cfg() or {};
    if (type(e) == 'table' and c.menu_curated == true and P.MORE_MENU[e.label]) then return 'More'; end
    return type(e) == 'table' and e.sec or nil;
end
function P.menu_hides(e)
    local c = cfg() or {};
    if (type(e) ~= 'table') then return false; end
    if (e.game_menu and c.menu_curated ~= true) then return true; end
    if (c.menu_curated == true and not P.SHORT_MENU[e.label]) then return true; end
    if (e.label == 'Trusts' and P.game_page('Trusts')) then return true; end
    if (e.label == 'Progress' and P.game_page('Progress')) then return true; end
    return false;
end
-- (curate) a merged entry shown again because its page is the game's (Quests, Missions, Key Items, Currencies)
function P.unmerged(e) return type(e) == 'table' and e.merged ~= nil and P.game_page(e.merged); end
function P.windows_game() local c = cfg(); return c ~= nil and c.windows == 'game'; end

-- (curate) THE preset, one row of Customize (Onzozo: "a curated view": Full UI on everyday actions, the game's own windows
-- for the menus). Not a part: it flips the parts below, remembering each cfg value it changed (cfg.curated.was, saved;
-- a key that had no value is NIL), so "Back to how it was" puts them back exactly. Not the default.
P.CURATED = {
    ours = { 'chips', 'chat_float', 'log', 'game_log', 'game_party', 'game_target', 'game_buffs', 'keyboard', 'dock', 'loot',
        'map', 'pg_equipment', 'pg_magic', 'pg_abilities', 'menu_short' },
    game = { 'pg_progress', 'pg_roe', 'pg_standing', 'pg_merits', 'pg_macros', 'pg_config', 'pg_search', 'pg_synthesis',
        'pg_party', 'pg_status', 'pg_trusts', 'windows' },   -- (fix2) NOT 'menus': the selection menus stay "auto" (menus =
    -- "native" made the battle menu playermo the game's own, game_draws, the cluster: Onzozo's 14:12 phone)
};
local NIL = '<nil>';
P.NIL = NIL;
local function copy(v) if (type(v) ~= 'table') then return v; end local t = {}; for k, x in pairs(v) do t[k] = copy(x); end return t; end
local function same(a, b)
    if (type(a) ~= 'table' or type(b) ~= 'table') then return a == b; end
    for k, v in pairs(a) do if (not same(v, b[k])) then return false; end end
    for k in pairs(b) do if (a[k] == nil) then return false; end end
    return true;
end
P.same = same;
function P.curated(c) c = c or cfg() or {}; return type(c.curated) == 'table' and c.curated.on == true; end
-- each listed part's value in a preset: 'curated' (the lists above) or 'everything' (today's full set: all Full UI's,
-- the full Menu)
local function want(id, preset)
    if (preset == 'curated') then
        for _, x in ipairs(P.CURATED.game) do if (x == id) then return false; end end
        return true;
    end
    return id ~= 'menu_short';
end
local function listed() local t = {}; for _, id in ipairs(P.CURATED.ours) do t[#t + 1] = id; end for _, id in ipairs(P.CURATED.game) do t[#t + 1] = id; end return t; end
local function force(c, preset) for _, id in ipairs(listed()) do local p = P.BY[id]; if (p and not P.why_not(p, c) and P.is_ours(p, c) ~= want(id, preset)) then p.set(c, want(id, preset)); end end end
-- the preset the switches are in now: 'curated' | 'everything' | 'custom' (a switch changed by hand)
function P.preset_now(c)
    c = c or cfg() or {};
    for _, preset in ipairs({ 'curated', 'everything' }) do
        local all = true;
        for _, id in ipairs(listed()) do local p = P.BY[id]; if (p and not P.why_not(p, c) and P.is_ours(p, c) ~= want(id, preset)) then all = false; break; end end
        if (all) then return preset; end
    end
    return 'custom';
end
P.PRESETS = { { id = 'curated', name = 'Curated', sub = 'Full UI for everyday play; menus the game\'s own' },
    { id = 'everything', name = 'Everything', sub = 'Every page and sheet of Full UI\'s' } };
-- Customize > Preset: 'curated' (remembering every value it changes), 'everything' (those values back exactly, then
-- the listed switches all Full UI's)
function P.apply_preset(id, ctx)
    local c = cfg();
    if (c == nil) then return 'Full UI is not loaded'; end
    if (id == 'curated') then
        if (P.curated(c)) then force(c, 'curated'); P.after(ctx); return nil; end
        return P.curate(true, ctx);
    elseif (id == 'everything') then
        if (P.curated(c)) then P.curate(false, ctx); end
        force(c, 'everything');
        P.after(ctx);
        return nil;
    end
    return 'no preset "' .. tostring(id) .. '"';
end
-- (curate 2) the first run of this build: Curated once (cfg.curated_v), said in one line of ours. say: the reply path
P.FIRST_LINE = 'Full UI: the curated layout is on. Layout > Customize > Preset to switch back.';
-- (fix2) curated_v 2: a profile the 12-11f preset already curated (curated_v 1) had menus = "native" written by it; put
-- back to what it was ("auto") when the preset's memory says so, once, silently. P.CURATED_V: this build's
P.CURATED_V = 2;
function P.upgrade(c)
    if (c == nil or c.curated_v ~= 1) then return false; end
    c.curated_v = P.CURATED_V;
    -- (hot-fuback, Onzozo 12 Dec: "Game window.") this upgrade put the NPC menus back to "auto" (our cards) from the preset's
    -- memory; they are the game's own window now: the memory of them is dropped, the setting left as it is ('native')
    if (P.curated(c) and type(c.curated.was) == 'table' and c.curated.was.menus ~= nil) then c.curated.was.menus = nil; end
    return true;
end
function P.first_run(ctx, say)
    local c = cfg();
    if (c == nil or c.curated_v == P.CURATED_V) then return false; end
    if (c.curated_v == 1) then P.upgrade(c); P.after(ctx); return false; end
    c.curated_v = P.CURATED_V;
    P.curate(true, ctx);
    if (say) then pcall(say, P.FIRST_LINE); end
    return true;
end
-- on: the preset (nothing when it is on already); off: every value it changed back. Returns nil or why not
function P.curate(on, ctx)
    local c = cfg();
    if (c == nil) then return 'Full UI is not loaded'; end
    if (on) then
        if (P.curated(c)) then return nil; end
        local before = {};
        for k, v in pairs(c) do if (k ~= 'curated' and k ~= 'curated_v') then before[k] = copy(v); end end
        for _, side in ipairs({ { P.CURATED.ours, true }, { P.CURATED.game, false } }) do
            for _, id in ipairs(side[1]) do
                local p = P.BY[id];
                if (p and not P.why_not(p, c) and P.is_ours(p, c) ~= side[2]) then p.set(c, side[2]); end
            end
        end
        local was = {};
        for k, v in pairs(c) do if (k ~= 'curated' and k ~= 'curated_v' and not same(v, before[k])) then was[k] = (before[k] == nil) and NIL or before[k]; end end
        for k, v in pairs(before) do if (c[k] == nil) then was[k] = v; end end
        c.curated = { on = true, was = was };
    else
        if (not P.curated(c)) then return nil; end
        for k, v in pairs(c.curated.was or {}) do if (v == NIL) then c[k] = nil; else c[k] = copy(v); end end
        c.curated = {};
    end
    P.after(ctx);
    return nil;
end

-- a copy of cfg with every switchable row the game's own / off (previews of the Customize page; nothing real changes)
function P.all_game_copy(c)
    local t = {};
    for k, v in pairs(c or {}) do if (type(v) == 'table') then t[k] = {}; for a, b in pairs(v) do t[k][a] = b; end else t[k] = v; end end
    for _ = 1, 2 do for _, p in ipairs(L) do if (not P.why_not(p, t)) then p.set(t, false); end end end
    return t;
end

-- self-check (suite: check_parts): every row reads, a switchable row round-trips, a greyed row says why
function P.check(c)
    local bad = {};
    for _, p in ipairs(L) do
        local ok, v = pcall(p.get, c);
        if (not ok or type(v) ~= 'boolean') then bad[#bad + 1] = p.id .. ': get'; end
        if (not P.why_not(p, c)) then
            local was = v;
            p.set(c, not was); local now = p.get(c);
            p.set(c, was); local back = p.get(c);
            if (now ~= (not was) or back ~= was) then bad[#bad + 1] = p.id .. ': round trip'; end
        end
    end
    return bad;
end

-- /fullui use: the list, one line each
function P.lines()
    local c = cfg() or {};
    local out = {};
    for _, p in ipairs(L) do
        local why = P.why_not(p, c);
        out[#out + 1] = string.format('  %-11s %-5s %s%s', p.id, P.is_ours(p, c) and 'ours' or (p.kind == 'add' and 'off' or 'game'), p.name,
            why and (' (' .. why .. ')') or '');
    end
    return out;
end

return P;
