--[[
  xi_ui_menu -- Full UI's Menu page (addons/libs/xi_ui_menu.lua): a dense grid, one tap per entry.
    Own views (a navigation bar back to the grid):
      Status     the player's data (job, HP/MP, stats, attack/defence, progress)
      Key Items  the key items the player has (a memory scan, every 10 s at most)
      Party      /pcmd add <t>, /levelsync, /join, /decline; make leader; remove (kick) and leave
                 with a second tap to confirm
      Emotes     plain /emote commands
      Mount      the mounts the player has (their "... companion" key items): /mount "Name"
    Log out / Shut down: /logout, /shutdown, on a second tap within 3 s.
    Treasure: the Bags page's pool list, shown only while the pool has items (r17f2). Entries marked stub (r17f2 safety
    pass: pages found broken on r17f) open a plain "Not rebuilt yet" card with Close. Everything else opens the game's own window by its layout
    name (xi.ui.menu_open, through ctx.open_menu, which first lowers the band), which the native
    layer then shows as tiles.
    The peek (ctx.peek: the band at its own height): one row of compact tiles (glyph beside label),
    scrolling. An own view raises the band (ctx.expand(true, true)); Back lowers it again.

    local Menu = require('xi_ui_menu')
    Menu.draw(ctx, w, h)
--]]

local imgui = require('imgui');
local K = require('xi_ui_ios');
local G = require('xi_ui_game');

local Menu = {};
Menu.view = nil;     -- nil: the grid; else 'status' | 'keyitems' | 'party' | 'emotes' | 'mount' | 'stub'
Menu.stub = nil;     -- (r17f2) the entry the 'stub' view stands for
Menu.last_stub = nil;   -- (r17f2, tests) what the last stub frame drew: { label, close = rect, alt = rect, back = rect }
local armed = nil;   -- { key, until_t }: a destructive entry waiting for its second tap

-- menu_open names: the parent's list and the layouts modern.c knows (mgcmenu, abimenu, configwi);
-- the ones marked guess are unverified guesses at the client's layout names
-- (round 11) grouped as the hub shows them, each with its iOS Settings colour
local ENTRIES = {
    { label = 'Status', glyph = 'person', view = 'status', sec = 'Character', col = 'gray' },
    { label = 'Equipment', glyph = 'shield', menu = 'equip', page = 'Equipment', sec = 'Character', col = 'indigo' },
    { label = 'Gear Builder', glyph = 'shield', page = 'Gear Builder', float_only = true, sec = 'Character', col = 'teal' },   -- (Gear Builder, phase 2) sets and rules
    { label = 'Magic', glyph = 'sparkle', menu = 'mgcmenu', page = 'Magic', sec = 'Character', col = 'purple' },
    { label = 'Abilities', glyph = 'bolt', menu = 'abimenu', page = 'Abilities', sec = 'Character', col = 'orange' },
    { label = 'Merits', glyph = 'trophy', page_opt = 'Merits', needs = 'Merits', menu = 'merit1', sec = 'Character', col = 'yellow' },   -- (packets lane) Full UI's own page (merits and job points, spent by packet)
    { label = 'Items', glyph = 'bag', menu = 'inventor', sec = 'Inventory', col = 'teal' },
    { label = 'Progress', glyph = 'flag', page_opt = 'Progress', needs = 'Progress', sec = 'World', col = 'red' },   -- (the base) missions, quests, key items, currencies: one page
    { label = 'Travel', glyph = 'globe', page_opt = 'Travel', needs = 'Travel', sec = 'World', col = 'teal', float_only = true },
    { label = 'Sortie', glyph = 'flag', page_opt = 'Sortie', needs = 'Sortie', sec = 'World', col = 'purple', float_only = true },   -- (fullui-sortie) the content layer's page
    { merged = 'Progress', label = 'Key Items', glyph = 'key', view = 'keyitems', sec = 'Inventory', col = 'yellow' },
    { label = 'Treasure', glyph = 'chest', treasure = true, sec = 'Inventory', col = 'green' },
    { merged = 'Progress', label = 'Currencies', glyph = 'coin', menu = 'currency', guess = true, ptab = 4, sec = 'Inventory', col = 'orange' },
    { label = 'Synthesis', glyph = 'hammer', menu = 'cmbmenu', guess = true, banner = true, page_opt = 'Synthesis', sec = 'Inventory', col = 'indigo' },   -- (r16: synthesi opened nothing on the phone; cmbmenu is the DAT window captioned Crystal Synthesis / History)
    { label = 'Emotes', glyph = 'smile', view = 'emotes', sec = 'Actions', col = 'yellow' },
    { label = 'Rest', glyph = 'heart', cmd = '/heal', sec = 'Actions', col = 'green' },   -- (r17n2, Onzozo: "I can't heal without typing anymore") /heal: rest, again to stand
    { label = 'Mount', glyph = 'mount', view = 'mount', sec = 'Actions', col = 'orange' },
    { label = 'Macros', glyph = 'list', page_opt = 'Macros', menu = 'macro', sec = 'Actions', col = 'gray' },   -- (pg-macro) our Macros page when it is there; else the game's window
    { label = 'Party', glyph = 'people', view = 'party', sec = 'Social', col = 'green' },
    { label = 'History', glyph = 'list', page_opt = 'History', needs = 'History', float_only = true, sec = 'Social', col = 'teal' },   -- (pg-macro) this session's tells, loot, gil, kills
    { label = 'Trusts', glyph = 'people', page = 'Trusts', float_only = true, alt = 'Magic', sec = 'Social', col = 'purple' },   -- (r17f1) out of the tray, here; (pg-social) the page again (v2, its own paced queue)
    -- (r17n, Onzozo: "the main menu ... doesn't need the check feature because that's not part of the game's menus") Check is on the
    -- fanned target buttons and the target chips only (the game's own /check). xi_pg_check stays in the build but nothing opens it now
    { label = 'Linkshell', glyph = 'link', menu = 'linkshel', guess = true, sec = 'Social', col = 'teal' },
    { label = 'Search', glyph = 'search', page_opt = 'Search', needs = 'Search', sec = 'Social', col = 'tint' },   -- (pg-social) our Search page: the real /sea from picked filters, players nearby
    { label = 'Friends', glyph = 'people', page_opt = 'Friends', needs = 'Friends', sec = 'Social', col = 'green' },   -- (pg-social) friend list (where it is) and the blacklist
    { merged = 'Search', label = 'Search', glyph = 'search', menu = 'scsibori', guess = true, banner = true, sec = 'Social', col = 'tint' },   -- (r16: search opened nothing; scsibori is the window captioned Area / Name / Job ... Comment)
    -- (r17g, Onzozo: "Map doesn't work. I had a choice screen") Map is the current area's map: the game's own /map (the command
    -- queue), drawn by the game with our Back; the game's list of every map is "Other maps"
    -- (fullui-map) our Map page when it is there (the area's own map picture, you, your party, your target); else /map
    { label = 'Map', glyph = 'map', page_opt = 'Map', cmd = '/map', sec = 'World', col = 'green' },
    { label = 'Wide Scan', glyph = 'target', page_opt = 'Scan', needs = 'Scan', sec = 'World', col = 'red', float_only = true },   -- (pg-world) the last Wide Scan, nearest first; Track and map options in the game's map
    { label = 'Other maps', glyph = 'map', menu = 'map0', sec = 'World', col = 'green' },
    { merged = 'Progress', label = 'Quests', glyph = 'book', menu = 'quest00', ptab = 2, sec = 'World', col = 'orange' },
    { merged = 'Progress', label = 'Missions', glyph = 'flag', menu = 'missionm', ptab = 1, sec = 'World', col = 'red' },
    { label = 'Records of Eminence', glyph = 'trophy', roe = true, also = 'roe objectives sparks', sec = 'World', col = 'yellow' },   -- (roe) the game's own: menu > Quests > Records of Eminence, driven (xi_ui_roe)
    { label = 'Standing', glyph = 'trophy', page_opt = 'Standing', needs = 'Standing', sec = 'World', col = 'purple' },   -- (pg-status) RoE, Unity, Campaign, Besieged, Conquest: read-only cards
    { label = 'Region Info', glyph = 'globe', menu = 'region', sec = 'World', col = 'tint' },
    { label = 'Edit tray', glyph = 'pencil', page_opt = 'Tray', needs = 'Tray', float_only = true, sec = 'System', col = 'tint' },   -- (the base) the tray editor
    -- (curate) the game's own main menu, as the pad's Menu button opened it before Full UI: only with Customize's Short Menu
    -- (the Curated preset), where the entries Full UI leaves to the game are reached through it
    { label = 'Game menu', glyph = 'list', game_menu = true, menu = 'menuwind', sec = 'System', col = 'indigo' },
    { label = 'Layout', glyph = 'sliders', page = 'Layout', float_only = true, sec = 'System', col = 'gray' },   -- (round 10) Full UI's own settings
    { label = 'Config', glyph = 'gear', menu = 'configwi', page_opt = 'Config', sec = 'System', col = 'gray' },   -- (fullui-config) the native page (xi_pg_config) when it loaded; else the game's own Config window (r17j)
    { label = 'Unpin all', glyph = 'pin', cmd = '/fullui pins clear', sec = 'System', col = 'indigo' },
    { label = 'Log out', glyph = 'logout', cmd = '/logout', confirm = true, sec = 'System', col = 'orange' },
    { label = 'Shut down', glyph = 'power', cmd = '/shutdown', confirm = true, sec = 'System', col = 'red' },
};
local SECTIONS = { 'Character', 'Inventory', 'Actions', 'Social', 'World', 'System', 'More' };   -- (hotfix bar) More: Curated's pages with no game window
Menu.ENTRIES = ENTRIES;
-- (main menu) each entry's Apple SF Symbol (one set, one weight: tools/symbols/sf_png.swift); the glyph above stays the
-- fallback when the picture is not on the phone
local SYM = {
    Status = 'person.text.rectangle', Equipment = 'shield', ['Gear Builder'] = 'square.stack.3d.up', Magic = 'wand.and.stars',
    Abilities = 'bolt', Merits = 'rosette', Items = 'bag', Progress = 'flag', Travel = 'signpost.right', Sortie = 'flag.2.crossed',
    ['Key Items'] = 'key', Treasure = 'shippingbox', Currencies = 'banknote', Synthesis = 'hammer', Emotes = 'face.smiling',
    Rest = 'zzz', Mount = 'bird', Macros = 'command', Party = 'person.3', History = 'clock.arrow.circlepath',
    Trusts = 'person.badge.plus', Linkshell = 'link', Search = 'magnifyingglass', Friends = 'person.2', Map = 'map',
    ['Wide Scan'] = 'dot.radiowaves.left.and.right', ['Other maps'] = 'rectangle.stack', Quests = 'book', Missions = 'flag.checkered',
    Standing = 'chart.bar', ['Records of Eminence'] = 'rosette', ['Region Info'] = 'globe', Layout = 'slider.horizontal.3',
    Config = 'gearshape', ['Game menu'] = 'command', ['Unpin all'] = 'pin.slash', ['Log out'] = 'rectangle.portrait.and.arrow.right', ['Shut down'] = 'power',
};
Menu.SYM = SYM;
-- (main menu) the hub's look: 'list' (A: Settings rows, the default), 'grid' (B: symbol tiles), 'type' (C: text, two
-- columns), 'type_icons' (C's columns with A's small squares), 'tiles' (the round-11 coloured app tiles). One line to
-- change; the gallery sets it from MENU_STYLE
Menu.style = 'type_icons';   -- (Onzozo, 10 Dec: "do a+c") C's two columns with A's small squares
Menu.icons = 'ffxi';   -- the squares' pictures: 'ffxi' (generated art, addons/fullui/art/ffxi_*.png) or 'sf' (Apple's symbols)
Menu.STYLES = { list = true, grid = true, type = true, type_icons = true, tiles = true };
-- the look now: the saved choice (Layout -> Main menu, /fullui menu ...: Float.cfg.menu_style), else Menu.style
local function style()
    local Fl = package.loaded['xi_ui_float'];
    local v = type(Fl) == 'table' and type(Fl.cfg) == 'table' and Fl.cfg.menu_style or nil;
    if (v ~= nil and Menu.STYLES[v]) then return v; end
    return Menu.style;
end
Menu.cur_style = style;
local function icon_set()
    local Fl = package.loaded['xi_ui_float'];
    local v = type(Fl) == 'table' and type(Fl.cfg) == 'table' and Fl.cfg.menu_icons or nil;
    if (v == 'ffxi' or v == 'sf') then return v; end
    return Menu.icons;
end
Menu.cur_icons = icon_set;
-- an entry's square at (x, y), s across: the FFXI-style picture (its own backdrop, corners rounded), else Apple's symbol
-- white on the entry's colour, else the drawn glyph
local menu_art = nil;
local function entry_icon(dl, t, x, y, s)
    if (icon_set() == 'ffxi') then
        if (menu_art == nil) then local ok, A = pcall(require, 'xi_ui_art'); menu_art = ok and type(A) == 'table' and A or false; end
        local ref = menu_art and menu_art.png(Menu.tile_art(t.label)) or nil;
        if (ref ~= nil) then menu_art.image(dl, ref, x, y, s, s, s * 0.24); return; end
    end
    K.rect(dl, x, y, s, s, t.col or K.C.tint, s * 0.24);
    if (not K.symbol(dl, t.sym, x + s * 0.5, y + s * 0.5, s * 0.78, K.C.on_color)) then K.glyph(dl, t.glyph or 'dot', x + s * 0.5, y + s * 0.5, s * 0.8, K.C.on_color); end
end
Menu.entry_icon = entry_icon;
-- (12-11e) a main menu tile's picture: ffxi_<Label>.png, or a numbered alternate (ffxi_alt_<Label>_t<n>.png) when
-- cfg.fan_alt[<Label>] picks one (/fullui icon Magic 2 picks the fan's and the menu's alternate 2 together)
function Menu.tile_art(label)
    local l = tostring(label):gsub(' ', '_');
    local Fl = package.loaded['xi_ui_float'];
    local alt = type(Fl) == 'table' and type(Fl.cfg) == 'table' and type(Fl.cfg.fan_alt) == 'table' and tonumber(Fl.cfg.fan_alt[l]) or nil;
    if (alt and alt > 1 and menu_art and menu_art.png('fullui/art/ffxi_alt_' .. l .. '_t' .. math.floor(alt))) then return 'fullui/art/ffxi_alt_' .. l .. '_t' .. math.floor(alt); end
    return 'fullui/art/ffxi_' .. l;
end
-- (main menu, C) the entries most players open most: a small accent beside them
local FREQUENT = { Equipment = true, Magic = true, Abilities = true, Items = true, Map = true, Travel = true };

local EMOTES = { 'wave', 'bow', 'cheer', 'clap', 'joy', 'laugh', 'nod', 'no', 'yes', 'point', 'salute', 'kneel', 'sit', 'doze',
    'think', 'praise', 'welcome', 'goodbye', 'hurray', 'amazed', 'angry', 'blush', 'cry', 'smile', 'grin', 'huh', 'panic',
    'poke', 'shocked', 'sigh', 'sulk', 'surprised', 'toss', 'upset', 'stagger', 'fume', 'dance1', 'dance2', 'dance3', 'dance4', 'jobemote' };
Menu.EMOTES = EMOTES;

local function is_armed(key) return armed ~= nil and armed.key == key and G.now() < armed.until_t; end
-- a destructive action: arms on the first tap, runs on the second
-- (round 17, step 2) as iOS's own alert (UIAlertController: Cancel and the action in red; Layout -> iOS controls ->
-- Alerts), else the drawn second tap
local ASK = {
    ['Log out'] = { 'Log out?', 'You return to the character screen.' },
    ['Shut down'] = { 'Shut down?', 'The game closes.' },
};
local function confirm(key, cmd)
    local okN, Nat = pcall(require, 'xi_ui_native');
    if (okN and type(Nat) == 'table' and Nat.use('alerts')) then
        local q = ASK[key] or { tostring(key) .. '?', nil };
        Nat.alert('confirm_' .. tostring(key), 'alert', q[1], q[2], { { 'Cancel', 'cancel' }, { tostring(key), 'destructive' } },
            function (i) if (i == 2) then G.cmd(cmd); end end);
        return false;
    end
    if (is_armed(key)) then
        armed = nil;
        G.cmd(cmd);
        return true;
    end
    armed = { key = key, until_t = G.now() + 3 };
    return false;
end
Menu.confirm = confirm;

local function open_menu(ctx, name, label)
    if (ctx) then ctx.classic_pass = G.now() + 3; end   -- (round 10) asked for by name: the game's window at once, no sheet
    if (ctx and ctx.open_menu) then ctx.open_menu(name, label); return; end
    if (xi and xi.ui and xi.ui.menu_open) then pcall(xi.ui.menu_open, name); end
end
Menu.open_game = open_menu;   -- (round 11) the Map page's "Open the full map"

local function open_view(ctx, v)
    Menu.view = v;
    K.scroll_reset('menu_view');
    if (ctx.expand) then ctx.expand(true, true); end
end

-------------------------------------------------------------------------------- the grid

local BROWN = K.rgba(172, 132, 92);
local function grid_cols(w) return math.max(4, math.min(5, math.floor((w - 20) / 80))); end
local GRID_CH = 84;
local function sections(ctx)
    local C = K.C;
    local pool = ctx.pool or G.treasure();
    local by, out = {}, {};
    for _, e in ipairs(ENTRIES) do
      -- (r17f2, Onzozo: "Treasure should only matter if there's a treasure pool") Treasure only with items in the pool; (the base) merged pages: one tile
      local pgs = ctx.pages or {};
      -- (curate) Customize's Short Menu and the pages left to the game (xi_ui_parts menu_hides / unmerged)
      local hide, unm, psec = false, false, nil;
      do local okP, Parts = pcall(require, 'xi_ui_parts'); if (okP and type(Parts) == 'table' and Parts.menu_hides) then hide = Parts.menu_hides(e); unm = Parts.unmerged(e); psec = Parts.menu_sec and Parts.menu_sec(e); end end
      if (not hide and (not e.float_only or ctx.pop_open ~= nil) and not (e.treasure and #pool == 0) and not (e.needs and pgs[e.needs] == nil) and not (e.merged and pgs[e.merged] ~= nil and not unm)) then
        local col = (e.col == 'brown') and BROWN or (e.col and C[e.col]) or C.tint;
        local t = { key = e, label = e.label, glyph = e.glyph, col = col, sym = SYM[e.label] };
        if (e.confirm and is_armed(e.label)) then t.label = 'Tap again'; t.col = C.red; end
        if (e.treasure) then t.badge = #pool; end
        local sec = psec or e.sec or 'System';
        if (by[sec] == nil) then by[sec] = { header = sec, tiles = {} }; end
        by[sec].tiles[#by[sec].tiles + 1] = t;
      end
    end
    for _, n in ipairs(SECTIONS) do if (by[n]) then out[#out + 1] = by[n]; end end
    return out;
end

Menu.sections = sections;   -- (r17f2, tests)

local function draw_grid(ctx, dl, x, y, w, h)
    local C = K.C;
    local z = K.zone('##fu_menu', x, y, w, h);
    if (z.swipe == 'left' or z.swipe == 'right') then ctx.swiped = z.swipe; end
    if (ctx.peek) then   -- one row of compact tiles in the band's own height (the band layout's peek)
        local tiles = {};
        for _, sec in ipairs(sections(ctx)) do for _, t in ipairs(sec.tiles) do tiles[#tiles + 1] = t; end end
        local th = math.max(40, math.min(48, h - 10));
        local t = K.grid(dl, z, K.scroll('menu_grid'), x + 4, y + 4, w - 8, h - 4, tiles, K.compact and 3 or 4, th, { gap = 6, inline = true });
        if (t) then Menu.activate(ctx, t.key); end
        return;
    end
    -- (main menu) the three looks for Onzozo to pick from
    if (style() == 'list') then local t = Menu.draw_list(ctx, dl, z, x, y, w, h); if (t) then Menu.activate(ctx, t.key); end return; end
    if (style() == 'grid') then local t = Menu.draw_glyphs(ctx, dl, z, x, y, w, h); if (t) then Menu.activate(ctx, t.key); end return; end
    if (style() == 'type' or style() == 'type_icons') then local t = Menu.draw_type(ctx, dl, z, x, y, w, h); if (t) then Menu.activate(ctx, t.key); end return; end
    -- (round 11) the hub: sections (Character, Inventory, Actions, Social, World, System) of app tiles
    local t = K.tile_sections(dl, z, K.scroll('menu_grid'), x, y, w, h, sections(ctx), grid_cols(w), GRID_CH);
    if (t) then Menu.activate(ctx, t.key); end
end

-------------------------------------------------------------------------------- (main menu) the three looks

-- A: an inset grouped list as Settings: a small tinted square with the white symbol, the name, a chevron; 40 pt rows
function Menu.draw_list(ctx, dl, z, x, y, w, h)
    local C = K.C;
    local secs = {};
    for _, sec in ipairs(sections(ctx)) do
        local rows = {};
        for _, t in ipairs(sec.tiles) do
            local pic = nil;
            if (icon_set() == 'ffxi') then
                if (menu_art == nil) then local ok, A = pcall(require, 'xi_ui_art'); menu_art = ok and type(A) == 'table' and A or false; end
                local ref = menu_art and menu_art.png(Menu.tile_art(t.label)) or nil;
                if (ref ~= nil) then pic = { image = ref }; end
            end
            rows[#rows + 1] = { key = t, title = t.label, icon = pic or t.glyph, title_col = (t.col == C.red and t.label == 'Tap again') and C.red or nil,
                sym = (pic == nil) and t.sym or nil, icon_bg = (pic == nil) and t.col or nil, isz = 28, h = 40, chevron = true,
                value = (t.badge and t.badge > 0) and tostring(t.badge) or nil };
        end
        secs[#secs + 1] = { header = sec.header, rows = rows };
    end
    local row = K.list(dl, z, K.scroll('menu_grid'), x, y, w, h, secs, { margin = K.compact and 8 or 10 });
    return row and row.key or nil;
end

local function sec_label(dl, x, y, text) K.text(dl, x, y, 13, K.C.label2, text, 'semibold'); end

-- B: an even grid of glass tiles, one monochrome symbol each in the theme's tint, the name under it; no pictures
function Menu.draw_glyphs(ctx, dl, z, x, y, w, h)
    local C = K.C;
    local secs = sections(ctx);
    local m, gap = K.compact and 10 or 12, 8;
    local cols = math.max(3, math.min(5, math.floor((w - 2 * m + gap) / (76 + gap))));
    local cw = (w - 2 * m - gap * (cols - 1)) / cols;
    local ch = 76;
    local total = 4;
    for _, sec in ipairs(secs) do total = total + 28 + math.ceil(#sec.tiles / cols) * (ch + gap); end
    total = total + 8;
    local off = K.scroll_apply(K.scroll('menu_grid'), z, 'y', total - h);
    K.clip(dl, x, y, w, h);
    local cy, tapped = y - off + 4, nil;
    for _, sec in ipairs(secs) do
        sec_label(dl, x + m + 4, cy + 6, sec.header);
        cy = cy + 28;
        for i, t in ipairs(sec.tiles) do
            local c, r = (i - 1) % cols, math.floor((i - 1) / cols);
            local tx, ty = x + m + c * (cw + gap), cy + r * (ch + gap);
            if (ty + ch > y and ty < y + h) then
                local pressed = K.hit(z, 'press', tx, ty, cw, ch) and K.inside(z.press, x, y, w, h);
                K.rect(dl, tx, ty, cw, ch, pressed and C.fill or C.grouped, 14);
                local col = (t.label == 'Tap again') and C.red or C.tint;
                if (not K.symbol(dl, t.sym, tx + cw * 0.5, ty + 28, 28, col)) then K.glyph(dl, t.glyph or 'dot', tx + cw * 0.5, ty + 28, 26, col); end
                K.text_c(dl, tx + 2, ty + ch - 24, cw - 4, 12, C.label, K.fit(t.label, 12, cw - 8, 'semibold'), 'semibold');
                if (t.badge and t.badge > 0) then K.badge(dl, tx + cw - 12, ty + 12, t.badge); end
                if (K.hit(z, 'tap', tx, ty, cw, ch) and K.inside(z.tap, x, y, w, h)) then tapped = t; end
            end
        end
        cy = cy + math.ceil(#sec.tiles / cols) * (ch + gap);
    end
    K.unclip(dl);
    K.scroll_edges(dl, x, y, w, h, off, total);
    K.scrollbar(dl, x + w - 4, y, h, off, total);
    if (K.measure) then K.measure = math.max(K.measure, y + total); end
    return tapped;
end

-- C: text first, no icons: each section's names in two columns of 44 pt rows with hairlines; a small tint bar beside
-- the entries most players open most
function Menu.draw_type(ctx, dl, z, x, y, w, h)
    local C = K.C;
    local icons = (style() == 'type_icons');
    local secs = sections(ctx);
    local m, gap, rh = K.compact and 12 or 16, 16, 44;
    local cw = (w - 2 * m - gap) / 2;
    local total = 4;
    for _, sec in ipairs(secs) do total = total + 30 + math.ceil(#sec.tiles / 2) * rh + 6; end
    total = total + 8;
    local off = K.scroll_apply(K.scroll('menu_grid'), z, 'y', total - h);
    K.clip(dl, x, y, w, h);
    local cy, tapped = y - off + 4, nil;
    for _, sec in ipairs(secs) do
        sec_label(dl, x + m, cy + 10, tostring(sec.header):upper());
        cy = cy + 30;
        local n = #sec.tiles;
        local per = math.ceil(n / 2);
        for i, t in ipairs(sec.tiles) do
            local c, r = (i <= per) and 0 or 1, (i <= per) and (i - 1) or (i - per - 1);   -- down the first column, then the second
            local tx, ty = x + m + c * (cw + gap), cy + r * rh;
            if (ty + rh > y and ty < y + h) then
                local pressed = K.hit(z, 'press', tx - 6, ty, cw + 12, rh) and K.inside(z.press, x, y, w, h);
                if (pressed) then K.rect(dl, tx - 6, ty + 2, cw + 12, rh - 4, C.fill, 8); end
                local armed_now = (t.label == 'Tap again');
                local big = FREQUENT[t.label];
                local lx = tx;
                if (icons) then   -- (the fourth look) A's small square before the name
                    local isz = 28;
                    local iy = ty + (rh - isz) * 0.5;
                    entry_icon(dl, t, tx, iy, isz);
                    lx = tx + isz + 10;
                else
                    if (big) then K.rect(dl, tx, ty + rh * 0.5 - 8, 3, 16, C.tint, 1.5); end
                    lx = tx + (big and 10 or 0);
                end
                local tc = armed_now and C.red or ((t.key.cmd and t.key.confirm) and C.red or C.label);
                local fs = icons and 15 or 16;
                local wt = (big and not icons) and 'semibold' or nil;
                K.text(dl, lx, K.vc(ty, rh, fs), fs, tc, K.fit(t.label, fs, cw - (lx - tx) - 18, wt), wt);
                if (t.badge and t.badge > 0) then K.badge(dl, tx + cw - 10, ty + rh * 0.5, t.badge); end
                if (r < ((c == 0) and per or (n - per)) - 1) then K.hairline(dl, tx, ty + rh - 0.5, tx + cw); end
                if (K.hit(z, 'tap', tx - 6, ty, cw + 12, rh) and K.inside(z.tap, x, y, w, h)) then tapped = t; end
            end
        end
        cy = cy + per * rh + 6;
    end
    K.unclip(dl);
    K.scroll_edges(dl, x, y, w, h, off, total);
    K.scrollbar(dl, x + w - 4, y, h, off, total);
    if (K.measure) then K.measure = math.max(K.measure, y + total); end
    return tapped;
end

-- (hot-range) THE way to the game's own main menu (menuwind), for the Menu card's "Game menu" row, the Actions page's,
-- every Curated entry whose game window is the main menu, and the pad's Menu under Curated (xi_ui_float: the host's
-- replace of menuwind by our Menu page answered with this). The classic pad's Menu button through the menu driver
-- (on for this one action): xi.ui.pad('menu'), menuwind held while it opens, then xi.ui.own (shown as the game's, not
-- replaced; the cluster beside it). No key that targets (no Enter), no target change. Then it checks menuwind is in
-- front within Menu.GM_FRAMES frames of the driver being done; not: once more the same way; still not: one line, "The
-- game's menu didn't open", nothing else. Our card closes first and the closing touch is kept ours (F.swallow_until).
Menu.GM_FRAMES = 20;
Menu.GM_WAIT_ON = 1.0;    -- s for the driver to come on before the try counts as failed
Menu.gm = nil;            -- { tries, frames, phase = 'on' | 'drive' | 'check', t, label }
Menu.gm_last = nil;       -- (tests) 'open' | 'failed'
local function gm_say(text)
    local okT, Toast = pcall(require, 'xi_ui_toast');
    if (okT and type(Toast) == 'table' and Toast.push) then pcall(Toast.push, { kind = 'info', who = 'Game menu', text = text, ttl = 4 }); end
end
local function gm_log(s) if (xi and xi.log) then pcall(xi.log, '[fullui] game menu: ' .. s); end end
local function gm_drive() local ok, D = pcall(require, 'xi_ui_drive'); return ok and type(D) == 'table' and D or nil; end
local function gm_try(g)
    local D = gm_drive();
    g.frames, g.t = 0, G.now();
    local Fl = package.loaded['xi_ui_float'];
    if (D == nil or D.once_start == nil or (type(Fl) == 'table' and Fl.safe and Fl.safe())) then g.phase = 'check'; return; end
    if (D.available and D.available()) then g.phase = 'drive'; else D.once_start(30, 'Game menu'); g.phase = 'on'; end
end
function Menu.open_game_menu(ctx, label)
    if (ctx and ctx.pop_close) then ctx.pop_close(); end
    local Fl = package.loaded['xi_ui_float'];
    if (type(Fl) == 'table') then Fl.swallow_until = G.now() + 0.35; end   -- (the touch that closed the card stays ours)
    if (Menu.gm and G.now() - (Menu.gm.t0 or 0) < 6) then gm_log('asked again while on its way: one ask'); return; end
    gm_log('asked (' .. tostring(label or 'Game menu') .. ')');
    Menu.gm = { tries = 1, label = label, t0 = G.now() };
    Menu.gm_last = nil;
    gm_try(Menu.gm);
end
-- each frame (fullui.lua): front = the game's window in front, its short name ('' none)
function Menu.game_menu_tick(front)
    local g = Menu.gm;
    if (g == nil) then return; end
    local D = gm_drive();
    if (front == 'menuwind') then
        Menu.gm, Menu.gm_last = nil, 'open';
        gm_log('menuwind in front (try ' .. g.tries .. ')');
        if (g.phase == 'on' and D and D.once_end) then D.once_end(); end
        return;
    end
    if (g.phase == 'on') then
        if (D and D.available and D.available()) then g.phase = 'drive';
        elseif (G.now() - g.t > Menu.GM_WAIT_ON) then g.phase = 'check'; g.frames = Menu.GM_FRAMES; end
    end
    if (g.phase == 'drive') then
        g.phase = 'wait';
        local ok, why = D.open('menuwind', { own = true, label = 'Game menu', done = function (okd, w)
            if (D.once_end) then D.once_end(); end
            if (not okd) then gm_log('the drive failed: ' .. tostring(w)); end
            if (Menu.gm == g) then g.phase = 'check'; end
        end });
        if (not ok) then gm_log('not driven: ' .. tostring(why)); if (D.once_end) then D.once_end(); end g.phase = 'check'; end
        return;
    end
    if (g.phase ~= 'check') then return; end
    g.frames = g.frames + 1;
    if (g.frames < Menu.GM_FRAMES) then return; end
    if (g.tries < 2) then
        g.tries = 2;
        gm_log('menuwind not in front: once more');
        gm_try(g);
        return;
    end
    Menu.gm, Menu.gm_last = nil, 'failed';
    gm_log('menuwind did not open');
    gm_say('The game\'s menu didn\'t open');
end

-- an entry chosen (the grid, or the floating layout's search)
function Menu.activate(ctx, e)
    -- (r17f2 safety pass) a page Onzozo found broken on r17f (garbled "Choice N" lists, screen crops, a raw game window
    -- with no way out, "the game did not open it"): a plain card until the page is rebuilt; nothing of the game's opened
    if (e.stub) then Menu.open_stub(ctx, e); return; end
    -- (curate) Customize has this page as the game's (the Curated preset, or its own row): the game's own window, the
    -- cluster beside it; the Game menu entry: the game's own main menu
    do
        local okP, Parts = pcall(require, 'xi_ui_parts');
        local win, page = nil, nil;
        if (okP and type(Parts) == 'table' and Parts.game_route) then win, page = Parts.game_route(e); end
        if (page and ctx and ctx.pop_open) then
            if (page == 'Magic') then local okA, A = pcall(require, 'xi_ui_actions'); if (okA and type(A) == 'table' and A.Magic) then A.Magic.kind = 8; end end
            ctx.pop_open(page);
            return;
        end
        -- (hot-range, Onzozo 11 Dec: "Game menu" targeted the Porter Moogle) the game's MAIN menu (menuwind), never
        -- xi.ui.game_menu (the host's Enter: the action menu, which with nothing targeted picks the nearest NPC)
        if (e.game_menu or win == 'menuwind') then Menu.open_game_menu(ctx, e.label); return; end
        if (win) then
            if (ctx) then ctx.classic_pass = G.now() + 3; end
            if (ctx and ctx.open_menu) then ctx.open_menu(win, e.label, true); elseif (xi and xi.ui and xi.ui.menu_open) then pcall(xi.ui.menu_open, win, true); end
            return;
        end
    end
    if (e.roe) then local okR, R = pcall(require, 'xi_ui_roe'); if (okR and type(R) == 'table') then R.go(ctx); end return; end   -- (roe2) our page while read, else the game's own menus
    -- (r17j, Onzozo: "it says it's not built yet") no tile leads nowhere: Missions / Quests / Currencies open the Progress
    -- page on their tab; Config, Macros, Merits open the game's own window (FU_OPEN_OK has them; the game-menu
    -- buttons drive it); Synthesis and Search (their window names unproven) say where they are
    if (e.ptab and ctx.pages and ctx.pages.Progress and ctx.pop_open) then
        local okP, Pp = pcall(require, 'xi_pg_progress');
        if (okP and type(Pp) == 'table') then Pp.tab = e.ptab; end
        ctx.pop_open('Progress');
        return;
    end
    -- (pg-world) a banner tile with a page of ours (Synthesis: the launcher) opens the page; without it, the banner
    if (e.banner and e.page_opt and ctx.pages and ctx.pages[e.page_opt] and ctx.pop_open) then ctx.pop_open(e.page_opt); return; end
    if (e.banner) then
        local okT, Toast = pcall(require, 'xi_ui_toast');
        if (okT and type(Toast) == 'table' and Toast.push) then pcall(Toast.push, { kind = 'info', who = e.label, text = 'Open it from the game\'s own menu', ttl = 3 }); end
        return;
    end
    if (e.treasure) then   -- (r17f2) the pool itself (Lot / Pass), never the plain Bags
        local pool = ctx.pool or G.treasure();
        if (#pool > 0 and ctx.open_treasure) then ctx.open_treasure(); end
        return;
    end
    -- (round 9) in the floating layout the popover's own pages are the home of these: Status, Party, Items (Bags)
    local home = ({ status = 'Status', party = 'Party' })[e.view or ''] or ({ inventor = 'Bags' })[e.menu or ''] or e.page
        or (e.page_opt and ctx.pages and ctx.pages[e.page_opt] and e.page_opt) or nil;
    -- (toggles) Layout > Customize: this page as the game's own window (xi_ui_parts; only menus the host opens by name)
    do
        local okP, Parts = pcall(require, 'xi_ui_parts');
        if (okP and type(Parts) == 'table' and e.menu and Parts.game_page(e.label)) then open_menu(ctx, e.menu, e.label); return; end
    end
    if (home and ctx.pop_open) then ctx.pop_open(home); return; end
    if (e.view) then open_view(ctx, e.view);
    elseif (e.menu) then open_menu(ctx, e.menu, e.label);
    elseif (e.treasure and ctx.open_treasure) then ctx.open_treasure();
    elseif (e.cmd and e.confirm) then confirm(e.label, e.cmd);
    elseif (e.cmd) then G.cmd(e.cmd); end
end

-------------------------------------------------------------------------------- views

-- (r17f2 safety pass) the "Not rebuilt yet" card: the page's title, a line, Close (the Menu's sheet closes; in the
-- band, back to the grid). Trusts also offers the Magic page (the trust spells are there, and it works)
function Menu.stub_entry(label)
    for _, e in ipairs(ENTRIES) do if (e.label == label) then return e; end end
    return nil;
end
function Menu.open_stub(ctx, e)
    if (type(e) == 'string') then e = Menu.stub_entry(e) or { label = e, glyph = 'info', stub = true }; end
    Menu.stub = e;
    armed = nil;
    if (ctx and ctx.pop_open) then ctx.pop_open('Menu'); end
    open_view(ctx, 'stub');
end
local function close_stub(ctx)
    Menu.view = nil;
    Menu.stub = nil;
    if (ctx.pop_close and ctx.pop_open) then ctx.pop_close();
    elseif (ctx.collapse_auto) then ctx.collapse_auto(); end
end
local STUB_H = 250;
local function draw_stub(ctx, dl, z, x, y, w, h)
    local C, T = K.C, K.T;
    local e = Menu.stub or { label = 'Page' };
    local m = 16;
    local msg = (e.label or 'This page') .. ' is not rebuilt yet. It stays closed for now rather than show a broken window.';
    local lines = K.wrap(msg, T.footnote, w - 2 * m);
    local nb = (e.alt and ctx.pop_open) and 2 or 1;
    -- the buttons always on the sheet: the picture goes first when the room is short, then the text is cut
    local room = h - nb * 52 - 8;
    local icon = room >= 54 + T.headline + 6 + #lines * (T.footnote + 4) + 28;
    local cx = x + w * 0.5;
    local cy = y + (icon and 18 or 10);
    if (icon) then
        K.circle(dl, cx, cy + 22, 22, C.fill);
        K.glyph(dl, e.glyph or 'info', cx, cy + 22, 22, C.label2, 1.6);
        cy = cy + 54;
    end
    K.text_c(dl, x, cy, w, T.headline, C.label, K.fit(e.label, T.headline, w - 2 * m, 'semibold'), 'semibold');
    cy = cy + T.headline + 6;
    for _, l in ipairs(lines) do
        if (cy + T.footnote > y + room) then break; end
        K.text_c(dl, x, cy, w, T.footnote, C.label2, l);
        cy = cy + T.footnote + 4;
    end
    cy = math.max(y + 4, math.min(cy + 10, y + room));
    local out = { label = e.label };
    if (e.alt and ctx.pop_open) then
        out.alt = { x + m, cy, w - 2 * m, 44 };
        if (K.button(dl, z, x + m, cy, w - 2 * m, 44, 'Open ' .. e.alt, 'gray', T.body)) then
            Menu.view = nil; Menu.stub = nil;
            ctx.pop_open(e.alt);
            Menu.last_stub = out;
            return;
        end
        cy = cy + 52;
    end
    out.close = { x + m, cy, w - 2 * m, 44 };
    Menu.last_stub = out;
    if (K.button(dl, z, x + m, cy, w - 2 * m, 44, 'Close', 'filled', T.body)) then close_stub(ctx); end
end

-------------------------------------------------------------------------------- (r17n) caps
-- Onzozo: "whenever you hit a cap ... it turns the text blue". From the game's data only, never a guess:
--   skills   the game's own capped bit: 0x8000 of each skill word (Ashita GetCombatSkill(i):IsCapped(),
--            GetCraftSkill(i):IsCapped(); the host's ashita_memory reads the player's CombatSkills / CraftSkills words).
--            A skill the job lacks comes as 0 with that bit set (LandSandBoat), so a skill at 0 is left out, never blue.
--            A craft's bit is the game's own: at the cap of its present rank.
--   level    99, the game's level cap (a synced or restricted level reads lower and stays plain)
--   merits   merit points at the most the player can hold (MeritPointsMax, read; nothing when it reads 0)
--   job pts  2100 spent: every one of the 10 categories at 20 (1 + .. + 20 = 210 each)
Menu.LEVEL_CAP, Menu.JP_SPENT_CAP = 99, 2100;
Menu.SKILLS = {
    { 'Combat skills', 'combat', { { 1, 'Hand-to-Hand' }, { 2, 'Dagger' }, { 3, 'Sword' }, { 4, 'Great Sword' }, { 5, 'Axe' },
        { 6, 'Great Axe' }, { 7, 'Scythe' }, { 8, 'Polearm' }, { 9, 'Katana' }, { 10, 'Great Katana' }, { 11, 'Club' },
        { 12, 'Staff' }, { 25, 'Archery' }, { 26, 'Marksmanship' }, { 27, 'Throwing' }, { 28, 'Guard' }, { 29, 'Evasion' },
        { 30, 'Shield' }, { 31, 'Parrying' }, { 22, 'Automaton Melee' }, { 23, 'Automaton Archery' }, { 24, 'Automaton Magic' } } },
    { 'Magic skills', 'combat', { { 32, 'Divine Magic' }, { 33, 'Healing Magic' }, { 34, 'Enhancing Magic' },
        { 35, 'Enfeebling Magic' }, { 36, 'Elemental Magic' }, { 37, 'Dark Magic' }, { 38, 'Summoning Magic' }, { 39, 'Ninjutsu' },
        { 40, 'Singing' }, { 41, 'String Instrument' }, { 42, 'Wind Instrument' }, { 43, 'Blue Magic' }, { 44, 'Geomancy' },
        { 45, 'Handbell' } } },
    { 'Crafts', 'craft', { { 0, 'Fishing' }, { 1, 'Woodworking' }, { 2, 'Smithing' }, { 3, 'Goldsmithing' }, { 4, 'Clothcraft' },
        { 5, 'Leathercraft' }, { 6, 'Bonecraft' }, { 7, 'Alchemy' }, { 8, 'Cooking' }, { 9, 'Synergy' }, { 11, 'Digging' } } },
};
-- one skill word: its value and the game's capped bit (the methods, else the word's own bits as ashita_memory reads them)
local function skill_of(sk, craft)
    if (type(sk) ~= 'table') then return 0, false; end
    local v, c = tonumber(G.call(sk, 'GetSkill')), G.call(sk, 'IsCapped');
    local raw = tonumber(sk.Raw);
    if (v == nil and raw) then v = craft and math.floor((raw % 8192) / 32) or (raw % 32768); end
    if (c == nil and raw) then c = raw >= 32768; end
    return v or 0, c == true;
end
-- { { header, rows = { { name, value, capped } } } }, a group only when it has a skill above 0
function Menu.skills()
    local p = G.call(G.call(AshitaCore, 'GetMemoryManager'), 'GetPlayer');
    local out = {};
    if (p == nil) then return out; end
    for _, grp in ipairs(Menu.SKILLS) do
        local rows = {};
        for _, e in ipairs(grp[3]) do
            local craft = grp[2] == 'craft';
            local v, c = skill_of(G.call(p, craft and 'GetCraftSkill' or 'GetCombatSkill', e[1]), craft);
            if (v > 0) then rows[#rows + 1] = { e[2], v, c }; end
        end
        if (#rows > 0) then out[#out + 1] = { header = grp[1], rows = rows }; end
    end
    return out;
end
-- merit points at their most (MeritPointsMax read; false when it is not)
function Menu.merits_full(merits)
    local mx = tonumber(G.call(G.call(G.call(AshitaCore, 'GetMemoryManager'), 'GetPlayer'), 'GetMeritPointsMax')) or 0;
    return mx > 0 and (tonumber(merits) or 0) >= mx;
end

local function status_sections()
    local s = G.player();
    local C = K.C;
    local function n(v)   -- (round 12) 10,000 and over with thousands separators (experience, limit points)
        v = tonumber(v) or 0;
        local t = tostring(math.floor(v));
        if (math.abs(v) < 10000) then return t; end
        local k;
        repeat t, k = t:gsub('^(-?%d+)(%d%d%d)', '%1,%2'); until k == 0;
        return t;
    end
    local job = (s.job ~= '' and (s.job .. ' ' .. s.lvl) or '');
    local secs = {
        { header = 'Character', rows = {
            { title = s.name ~= '' and s.name or 'Player', value = job, value_col = (s.lvl >= Menu.LEVEL_CAP) and K.cap_col() or nil },   -- (r17n) level 99 in the cap blue
            { title = 'Area', value = s.zone or '' },
            { title = 'Nation', value = (s.nation ~= '' and (s.nation .. '  Rank ' .. s.rank)) or '' },
        } },
        { header = 'Vitals', rows = {
            { title = 'HP', value = n(s.hp) .. ' / ' .. n(s.hpmax), value_col = K.hp_col(s.hpmax > 0 and s.hp / s.hpmax or 1) },
            { title = 'MP', value = n(s.mp) .. ' / ' .. n(s.mpmax), value_col = C.tint },
            { title = 'TP', value = n(s.tp), value_col = K.tp_col(s.tp) },
        } },
    };
    if (s.sub ~= '' and s.slvl > 0) then   -- (r17n) the support job its own row: the main level's blue is the main's alone
        table.insert(secs[1].rows, 2, { title = 'Support job', value = s.sub .. ' ' .. s.slvl });
    end
    -- (round 9) item level: the game keeps it as the levels over 99 (Onzozo's GEO read 20 = item level 119); shown
    -- only where that reading is sure (level 99, 1..30 over), else left out rather than a wrong number
    if (s.lvl == 99 and (s.ilvl or 0) >= 1 and s.ilvl <= 30) then
        table.insert(secs[1].rows, { title = 'Item level', value = tostring(99 + s.ilvl) });
    end
    local stats = {};
    for _, st in ipairs(s.stats) do
        local mod = (st.mod ~= 0) and ((st.mod > 0 and '  +' or '  ') .. st.mod) or '';
        stats[#stats + 1] = { title = st.name, value = n(st.base) .. mod };
    end
    secs[#secs + 1] = { header = 'Attributes', rows = stats };
    secs[#secs + 1] = { header = 'Combat', rows = { { title = 'Attack', value = n(s.attack) }, { title = 'Defense', value = n(s.defense) } } };
    secs[#secs + 1] = { header = 'Progress', rows = {
        { title = 'Experience', value = n(s.exp) .. ' / ' .. n(s.expnext) },
        { title = 'Limit points', value = n(s.limit) },
        { title = 'Merit points', value = n(s.merits), value_col = Menu.merits_full(s.merits) and K.cap_col() or nil },
        { title = 'Job points spent', value = n(s.jp), value_col = (s.jp >= Menu.JP_SPENT_CAP) and K.cap_col() or nil },
    } };
    -- (r17n) the skills the job has, a capped one's value in the cap blue
    for _, g in ipairs(Menu.skills()) do
        local rows = {};
        for _, r in ipairs(g.rows) do rows[#rows + 1] = { title = r[1], value = tostring(r[2]), value_col = r[3] and K.cap_col() or nil }; end
        secs[#secs + 1] = { header = g.header, rows = rows };
    end
    return secs;
end

Menu.status_sections = status_sections;

local function keyitem_sections()
    local list = G.key_items();
    if (#list == 0) then return { { header = '0 key items', rows = { { title = 'No key items read', title_col = K.C.label2 } } } }; end
    -- (round 11) as Contacts lists them: a capital to start each name, and a section a letter once there are many
    -- (the game marks some with a leading note sign, the mounts' "♪Chocobo companion": the list leaves it off)
    local function nice(n) local t = n:gsub('^[^%w]+', ''); if (t == '') then t = n; end return (t:gsub('^%l', string.upper)); end
    local sorted = {};
    for _, k in ipairs(list) do sorted[#sorted + 1] = { id = k.id, name = nice(k.name) }; end
    table.sort(sorted, function (a, b) return a.name:lower() < b.name:lower(); end);
    list = sorted;
    local function row(k) return { key = 'ki' .. k.id, title = k.name, icon = 'key', icon_col = K.C.yellow }; end
    if (#list <= 24) then
        local rows = {};
        for _, k in ipairs(list) do rows[#rows + 1] = row(k); end
        return { { header = #list .. ' key items', rows = rows } };
    end
    local secs, cur = {}, nil;
    for _, k in ipairs(list) do
        local l = k.name:sub(1, 1):upper();
        if (not l:match('%a')) then l = '#'; end
        if (cur == nil or cur.letter ~= l) then
            cur = { letter = l, header = (#secs == 0) and (#list .. ' key items  ·  ' .. l) or l, rows = {} };
            secs[#secs + 1] = cur;
        end
        cur.rows[#cur.rows + 1] = row(k);
    end
    return secs;
end

local function party_sections(ctx)
    local C = K.C;
    local secs = {
        { header = 'Party', rows = {
            { key = 'invite', title = 'Invite target', icon = 'plus', icon_bg = C.green, cmd = '/pcmd add <t>' },
            { key = 'sync', title = 'Level Sync to target', icon = 'sync', icon_bg = C.indigo, cmd = '/levelsync <t>' },
            { key = 'join', title = 'Join invite', icon = 'check', icon_bg = C.tint, cmd = '/join' },
            { key = 'decline', title = 'Decline invite', icon = 'xmark', icon_bg = C.gray, cmd = '/decline' },
        } },
    };
    local others = {};
    for _, m in ipairs(ctx.party or G.party()) do if (m.slot ~= 0) then others[#others + 1] = m; end end
    if (#others > 0) then
        local lead, kick = {}, {};
        for _, m in ipairs(others) do
            lead[#lead + 1] = { key = 'lead:' .. m.name, title = m.name, value = m.job, icon = 'crown', icon_bg = C.orange, cmd = '/pcmd leader ' .. m.name };
            local ka = is_armed('kick:' .. m.name);
            kick[#kick + 1] = { key = 'kick:' .. m.name, title = ka and ('Tap again to remove ' .. m.name) or ('Remove ' .. m.name),
                title_col = C.red, icon = 'xmark', icon_bg = C.red, cmd = '/pcmd kick ' .. m.name, confirm = true };
        end
        secs[#secs + 1] = { header = 'Make leader', rows = lead };
        secs[#secs + 1] = { header = 'Remove from party', rows = kick, footer = 'Removing asks for a second tap.' };
    end
    local la = is_armed('leave');
    secs[#secs + 1] = { rows = { { key = 'leave', title = la and 'Tap again to leave the party' or 'Leave party', title_col = C.red,
        icon = 'logout', icon_bg = C.red, cmd = '/pcmd leave', confirm = true } } };
    return secs;
end

local function mount_sections()
    local C = K.C;
    local rows = {};
    for _, mt in ipairs(G.mounts()) do
        rows[#rows + 1] = { key = 'm:' .. mt.name, title = mt.name, icon = 'mount', icon_bg = C.orange, cmd = ('/mount "%s"'):format(mt.name) };
    end
    if (#rows == 0) then rows[1] = { title = 'No mounts found in key items', title_col = C.label2 }; end
    return {
        { header = 'Ride', rows = rows },
        { rows = {
            { key = 'dismount', title = 'Dismount', icon = 'door', icon_bg = C.gray, cmd = '/dismount' },
            { key = 'mountwin', title = 'Mount list in game', icon = 'list', icon_bg = C.indigo, menu = 'mount', chevron = true },
        } },
    };
end

local TITLES = { status = 'Status', keyitems = 'Key Items', party = 'Party', emotes = 'Emotes', mount = 'Mount', stub = 'Page' };

local function draw_view(ctx, dl, x, y, w, h)
    local T = K.T;
    local navh = 44;
    local zn = K.zone('##fu_menu_nav', x, y, w, navh);
    local z = K.zone((Menu.view == 'stub') and '##fu_menu_stub' or '##fu_menu_view', x, y + navh, w, h - navh);
    local title = (Menu.view == 'stub' and Menu.stub and Menu.stub.label) or TITLES[Menu.view] or '';
    Menu.nav_rect = { x + 4, y, 90, navh };
    if (K.nav(dl, zn, x + 4, y, w - 8, navh, title, 'Menu') or z.swipe == 'right') then
        Menu.view = nil;
        Menu.stub = nil;
        armed = nil;
        if (ctx.collapse_auto) then ctx.collapse_auto(); end
        return;
    end
    K.hairline(dl, x, y + navh - 0.5, x + w);
    if (Menu.view == 'stub') then draw_stub(ctx, dl, z, x, y + navh, w, h - navh); return; end
    if (Menu.view == 'emotes') then
        -- (step B, polish) three columns, plain capitalised names ("Dance 1"), a Motion only switch (the game's own
        -- "motion" word: the gesture without its chat line), a fade where the list is cut
        local C = K.C;
        local zt = K.zone('##fu_emote_motion', x, y + navh, w, 40);
        local lbl = Menu.emote_motion and 'Motion only: on' or 'Motion only: off';
        if (K.button(dl, zt, x + 10, y + navh + 6, w - 20, 30, lbl, Menu.emote_motion and 'filled' or 'gray', K.T.footnote)) then
            Menu.emote_motion = not Menu.emote_motion;
        end
        local tiles = {};
        for _, e in ipairs(EMOTES) do
            local nice = (e == 'jobemote') and 'Job emote' or e:gsub('^%l', string.upper):gsub('(%a)(%d)$', '%1 %2');
            tiles[#tiles + 1] = { key = e, label = nice, glyph = 'smile', col = C.yellow };
        end
        local gy = y + navh + 42;
        local gh = h - navh - 42;
        local t = K.grid(dl, z, K.scroll('menu_view'), x + 6, gy, w - 12, gh, tiles, 3, 44, { gap = 6, inline = true });
        local under = C.bg;
        dl:AddRectFilledMultiColor({ x, y + h - 18 }, { x + w, y + h }, K.fade(under, 0), K.fade(under, 0), K.fade(under, 0.9), K.fade(under, 0.9));
        if (t) then G.cmd('/' .. t.key .. (Menu.emote_motion and ' motion' or '')); end
        return;
    end
    local secs;
    if (Menu.view == 'status') then secs = status_sections();
    elseif (Menu.view == 'keyitems') then secs = keyitem_sections();
    elseif (Menu.view == 'party') then secs = party_sections(ctx);
    elseif (Menu.view == 'mount') then secs = mount_sections();
    else secs = {}; end
    local row, total = K.list(dl, z, K.scroll('menu_view'), x, y + navh, w, h - navh, secs, { top = -6 });   -- (r17f: the first row clear of the title bar)
    if (total and total > h - navh) then   -- (step B, polish) a fade where the list is cut
        local under = K.C.bg;
        dl:AddRectFilledMultiColor({ x, y + h - 18 }, { x + w, y + h }, K.fade(under, 0), K.fade(under, 0), K.fade(under, 0.9), K.fade(under, 0.9));
    end
    if (row) then
        if (row.confirm) then confirm(row.key, row.cmd);
        elseif (row.menu) then open_menu(ctx, row.menu, row.label or (row.key and row.key.label));
        elseif (row.cmd) then G.cmd(row.cmd); end
    end
end

-- (main menu) the hub's content height in the current look
function Menu.hub_h(ctx, w)
    local secs = sections(ctx);
    local total = 0;
    if (style() == 'list') then
        total = 12;
        for _, sec in ipairs(secs) do total = total + 24 + #sec.tiles * 40; end
    elseif (style() == 'grid') then
        local m, gap = K.compact and 10 or 12, 8;
        local cols = math.max(3, math.min(5, math.floor((w - 2 * m + gap) / (76 + gap))));
        total = 12;
        for _, sec in ipairs(secs) do total = total + 28 + math.ceil(#sec.tiles / cols) * 84; end
    elseif (style() == 'type' or style() == 'type_icons') then
        total = 12;
        for _, sec in ipairs(secs) do total = total + 36 + math.ceil(#sec.tiles / 2) * 44; end
    else
        return K.tile_sections_h(secs, grid_cols(w), GRID_CH) + 4;
    end
    return total + 4;
end

-- (hot-range, Onzozo: "Game me...", "Gear Buil..." in a card with room to spare) the width the hub's two columns need for
-- every label whole (the type looks: the icon, the name, its gaps), nil for the tile grids (they wrap to their width)
function Menu.want_w(ctx)
    if (Menu.view ~= nil or not (style() == 'type' or style() == 'type_icons')) then return nil; end
    local icons = (style() == 'type_icons');
    local fs, m, gap = icons and 15 or 16, K.compact and 12 or 16, 16;
    local widest = 0;
    for _, sec in ipairs(sections(ctx)) do
        for _, t in ipairs(sec.tiles) do
            local wt = (FREQUENT[t.label] and not icons) and 'semibold' or nil;
            widest = math.max(widest, K.tw(t.label or '', fs, wt) + (icons and 38 or 10) + 18 + 2);
        end
    end
    return math.ceil(2 * widest + gap + 2 * m + 8);
end

-- (round 5) the height its content needs at width w (the floating popover fits to it)
function Menu.want_h(ctx, w)
    local T = K.T;
    if (Menu.view == nil) then return Menu.hub_h(ctx, w); end
    if (Menu.view == 'emotes') then return nil; end
    if (Menu.view == 'stub') then return 44 + STUB_H + ((Menu.stub and Menu.stub.alt) and 52 or 0); end
    local secs;
    if (Menu.view == 'status') then secs = status_sections();
    elseif (Menu.view == 'keyitems') then secs = keyitem_sections();
    elseif (Menu.view == 'party') then secs = party_sections(ctx);
    elseif (Menu.view == 'mount') then secs = mount_sections();
    else return nil; end
    local total = 44 + 8;
    for _, sec in ipairs(secs or {}) do
        total = total + (sec.header and 34 or 12);
        for _, row in ipairs(sec.rows or {}) do total = total + (row.h or T.row); end
    end
    return total;
end

function Menu.draw(ctx, w, h)
    local dl = imgui.GetWindowDrawList();
    local x0, y0 = K.v2(imgui.GetCursorScreenPos());
    if (armed ~= nil and G.now() >= armed.until_t) then armed = nil; end
    if (Menu.view == nil) then draw_grid(ctx, dl, x0, y0, w, h);
    else draw_view(ctx, dl, x0, y0, w, h); end
end

return Menu;
