--[[ xi_ui_bar.lua (hotfix bar, Onzozo: "I want this to feel streamlined ... second nature on where to go and find things")
The Curated preset's bottom bar, in the home capsule's place at the foot's middle, under the action tray: one glass
capsule of 44 pt targets, three groups left to right:

    moves    the movement states, each only when it applies: Rest / Stand (standing or resting), Auto-run (standing or
             mounted; lit while it runs), Mount / Dismount (standing / mounted). The existing actions: the game's /heal,
             the utility addon's run and mount (xi.panel.utility_press), the game's /dismount
    pages    Items, Equipment, Map, Menu (xi_ui_parts P.BAR's order): the Menu's own routing (xi_ui_menu Menu.activate),
             so a page Customize leaves to the game opens the game's window as it does from the Menu
    toggles  the tray (the home capsule's left half: the job's actions) and the pad (its drawer, the controller's buttons)

Every one is a tap. It yields: the context cluster / fan beside it pushes it aside; a game window's control cluster
(F.gm_on) or a game window kept (xi_ui_keep) under it hides it while it cannot get off them.

  B.on(cfg) -> bool                      Curated's bar (the Short Menu on, P.BAR_BUILT, cfg.bar ~= false)
  B.items(st, run_lit, place) -> { item... }  item = { key, label, glyph, group = 'move'|'page'|'tog' }; place: B.moves'
  B.moves(place) -> { rest, run, mount }  where each move applies (fix2: zone, Mog House, a menu up)
  B.mog_house(radar list) -> true in a Mog House (the Moogle near, no one else)
  B.art(it) -> the painted picture's name (fullui/art/<name>.png) or nil
  B.layout(items, env) -> lay | nil      env = { W, M, y, avoid = { rects } }; lay = { x, y, w, h, cells = { { x, w, it } },
                                         split = a second capsule for the moves when the row is cramped (x, y, w, cells) }
Pure apart from B.on (reads xi_ui_parts); xi_ui_float draws it (F.draw_bar). ]]
local B = {};
B.H = 48;            -- the capsule's height (its targets 44 inside)
B.PAGE_W = 54;       -- a page's cell: an icon over its name
B.MOVE_W = 54;
B.TOG_W = 44;
B.PAD = 4;           -- inside the capsule, each end
B.SEP = 9;           -- between two groups (a hairline in it)

B.PAGES = { Items = 'bag', Equipment = 'shield', Map = 'map', Menu = 'compass' };
B.MOUNTED = { [5] = true, [85] = true };

function B.on(cfg)
    if (type(cfg) ~= 'table' or cfg.menu_curated ~= true or cfg.bar == false) then return false; end
    local okP, P = pcall(require, 'xi_ui_parts');
    return okP and type(P) == 'table' and P.BAR_BUILT == true;
end

-- (hotfix fix2, Onzozo: Rest, Run and Mount all showed idle indoors) where each move applies. place = { zone = the game's
-- zone id, mh = in a Mog House (the zone-in packet's flag), menu = a game window or a page of ours in front }:
--   Rest   standing (or resting: Stand), never with a menu up
--   Run    outdoors: anywhere but a Mog House
--   Mount  where mounts are allowed: the field zones below (B.FIELD), never a town, a Mog House or indoors
-- the outdoor field zones (the game's zone ids) where a mount (or a chocobo) can be called
B.FIELD = {};
for _, z in ipairs({ 100, 101, 102, 103, 104, 105, 106, 107, 108, 109, 110, 111, 112, 113, 114, 115, 116, 117, 118, 119, 120,
    121, 122, 123, 124, 125, 126, 127, 128,                       -- the original continents' fields (Ronfaure .. Valley of Sorrows)
    24, 25, 51, 52, 61, 65, 79,                                     -- Lufaise, Misareaux; Wajaom, Bhaflau, Zhayolm, Mamook, Caedarva
    81, 82, 83, 84, 88, 89, 90, 91, 95, 96, 97, 98, 136, 137,       -- the [S] fields
    260, 261, 262, 263, 264, 265, 266, 267, 268 }) do            -- Adoulin's fields (Yahse .. Morimar, Marjami, Kamihr)
    B.FIELD[z] = true;
end
function B.moves(place)
    place = place or {};
    local mh = place.mh == true;
    if (place.combat) then return { rest = false, run = false, mount = false }; end   -- (fix2) fighting or casting: no moves
    return { rest = not place.menu, run = not mh, mount = not mh and B.FIELD[tonumber(place.zone) or -1] == true };
end
-- a Mog House: the Moogle (an NPC named exactly "Moogle": outside a Mog House they are Nomad / Green Thumb ... Moogles)
-- within MH_DIST yalms and no monster near. list: G.radar's ({ name, kind, dist }...)
B.MH_DIST = 12;
function B.mog_house(list)
    local moogle = false;
    for _, t in ipairs(list or {}) do
        if (t.kind == 'npc' and t.name == 'Moogle' and (t.dist or 99) <= B.MH_DIST) then moogle = true; end
        if (t.kind == 'mob') then return false; end
    end
    return moogle;
end
-- (hotfix fix2) the painted family (Onzozo's pick, 12-11): the bar's pictures, fullui/art/<name>.png; Run has none (its glyph)
B.ART = { Items = 'fan_Items', Equipment = 'ffxi_Equipment', Map = 'ffxi_Map', Menu = 'fan_Menu', rest = 'ffxi_Rest',
    mount = 'ffxi_Mount', dismount = 'ffxi_Mount', tray = 'fan_Shortcuts', pad = 'fan_Pad' };
function B.art(it) return it and (B.ART[it.page or ''] or B.ART[it.key or '']) or nil; end

-- the cells for the player's status now (0 standing, 1 fighting, 33 resting, 5 / 85 mounted; other: none of the moves)
function B.items(st, run_lit, place)
    st = tonumber(st) or -1;
    local mv = B.moves(place);
    local out = {};
    local function add(t) out[#out + 1] = t; end
    if (st == 0 and mv.rest) then add({ key = 'rest', label = 'Rest', glyph = 'person', group = 'move' }); end
    if (st == 33) then add({ key = 'rest', label = 'Stand', glyph = 'person', group = 'move', lit = true }); end
    if ((st == 0 and mv.run) or (B.MOUNTED[st] and not (place and place.combat))) then add({ key = 'run', label = 'Run', glyph = 'chevron_u', group = 'move', lit = run_lit == true }); end
    if (st == 0 and mv.mount) then add({ key = 'mount', label = 'Mount', glyph = 'mount', group = 'move' }); end
    if (B.MOUNTED[st]) then add({ key = 'dismount', label = 'Dismount', glyph = 'mount', group = 'move', lit = true }); end
    local okP, P = pcall(require, 'xi_ui_parts');
    local order = (okP and type(P) == 'table' and P.BAR) or { 'Items', 'Equipment', 'Map', 'Menu' };
    for _, l in ipairs(order) do add({ key = 'page:' .. l, label = l, page = l, glyph = B.PAGES[l] or 'dot', group = 'page' }); end
    add({ key = 'tray', label = 'Actions', glyph = 'star', group = 'tog' });
    add({ key = 'pad', label = 'Pad', glyph = 'gamepad', group = 'tog' });
    return out;
end

local function width_of(it) return (it.group == 'page' and B.PAGE_W) or (it.group == 'move' and B.MOVE_W) or B.TOG_W; end
local function cells(items, x0)
    local out, x, prev = {}, x0 + B.PAD, nil;
    for _, it in ipairs(items) do
        if (prev and prev ~= it.group) then x = x + B.SEP; end
        local w = width_of(it);
        out[#out + 1] = { x, w, it };
        x = x + w;
        prev = it.group;
    end
    return out, (x + B.PAD) - x0;
end
B.cells = cells;
local function over(a, b) return a[1] < b[1] + b[3] and b[1] < a[1] + a[3] and a[2] < b[2] + b[4] and b[2] < a[2] + a[4]; end
local function clear(r, env)
    if (r[1] < env.M or r[1] + r[3] > env.W - env.M) then return false; end
    for _, a in ipairs(env.avoid or {}) do if (a and a[3] and over({ r[1] - 4, r[2], r[3] + 8, r[4] }, a)) then return false; end end
    return true;
end
-- a capsule of these items on the row at y: centred, else just left / right of what is in the way
local function place(items, env, y)
    local _, w = cells(items, 0);
    local tries = { math.floor((env.W - w) * 0.5) };
    for _, a in ipairs(env.avoid or {}) do
        if (a and a[3] and a[2] < y + B.H and a[2] + a[4] > y) then tries[#tries + 1] = a[1] - 8 - w; tries[#tries + 1] = a[1] + a[3] + 8; end
    end
    tries[#tries + 1] = env.M; tries[#tries + 1] = env.W - env.M - w;
    for _, x in ipairs(tries) do
        x = math.floor(x);
        if (clear({ x, y, w, B.H }, env)) then local cs = cells(items, x); return { x = x, y = y, w = w, h = B.H, cells = cs }; end
    end
    return nil;
end
function B.layout(items, env)
    local lay = place(items, env, env.y);
    if (lay) then return lay; end
    -- cramped (a cluster beside it): the pages and toggles on the row, the moves as their own capsule over its start
    local main, moves = {}, {};
    for _, it in ipairs(items) do if (it.group == 'move') then moves[#moves + 1] = it; else main[#main + 1] = it; end end
    if (#moves == 0) then return nil; end
    lay = place(main, env, env.y);
    if (lay == nil) then return nil; end
    local sp = place(moves, { W = env.W, M = env.M, avoid = env.avoid }, env.y - B.H - 6);
    if (sp == nil) then return nil; end
    lay.split = sp;
    return lay;
end

return B;
