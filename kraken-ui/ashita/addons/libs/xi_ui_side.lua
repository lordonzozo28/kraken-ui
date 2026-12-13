--[[ xi_ui_side.lua (hotfix fix2, Onzozo 19:18Z: "I don't like the run mount items equipment map menu star and controller
down there at the bottom. keep those in the side menu, and brand the fullui something nice and just point those menu
items to that menu button and then lets expose right next to it the normal game menu")

The side pair, low in the bottom-right corner (the bottom bar is gone, under every preset):
  * the brand button (S.BRAND, one constant: renamed in one place): our card - Items, Equipment, Map (with Travel),
    Magic, Abilities; Rest / Auto-run / Mount when they apply (xi_ui_bar B.moves); Trust sets, Layout, Gear Builder; the mode
    switch (Touch / Touch Controller / Game only, fullui.lua's /ui: a segmented row of its own)
  * "Game menu": the game's own main menu (menuwind) with the Up / Down / OK / Back cluster
Both 44 pt and more, a tap each; they yield to the cluster (a game window in front owns the corner). Pure apart from the
pictures' names; xi_ui_float draws them (F.draw_side).

  S.layout(env) -> { brand = { x, y, d }, game = { x, y, d }, rect = { x, y, w, h } } | nil
      env = { W, H, M, foot (the lowest y), avoid = { rects } (the target buttons, the tray, iOS's items) }
  S.rows(place, mode, opt) -> { { key, label, group, lit } ... }   place: xi_ui_bar B.moves' (zone, mh, combat, menu)
  S.card(rows, anchor, env) -> { x, y, w, h, cells = { { x, y, w, h, row } }, seg = the modes' row }   above the button
  S.art(key) -> a row's picture name (fullui/art/<name>.png) ]]
local S = {};
S.BRAND = 'Kraken';   -- the brand's working name: change it here only
S.GAME_LABEL = 'Game';   -- (hot-edges, Onzozo's 17:51 screenshot: "Game menu" showed cut, "...me menu") the label under the game's button
S.ART = { brand = 'fullui/art/brand_kraken', brand_stand_in = 'fullui/art/fan_Menu',
    game = 'fullui/art/brand_gamemenu', game_stand_in = 'fullui/art/ffxi_Game_menu' };
-- the emblem (Onzozo: the Kraken Club itself): cfg.kraken_emblem 'render' (the default: fullui/art/brand_kraken.png, the club
-- rendered from the game's model; the item icon when that file is not there) or 'item' (the game's own item icon, by
-- id, the same G.item_icon the Items page draws with). No icon at all (the preview: no DATs): the painted Menu picture stands in
S.KRAKEN_ID = 17440;
S.EMBLEM_DEFAULT = 'render';   -- (the render shipped: brand_kraken.png, 192 px; the item icon when it is not there)
function S.emblem(cfg, G, Art)
    local how = (type(cfg) == 'table' and cfg.kraken_emblem) or S.EMBLEM_DEFAULT;
    local ref = nil;
    if (how == 'render' and Art and Art.png) then ref = Art.png(S.ART.brand); end
    if (ref == nil and G and G.item_icon) then local ok, r = pcall(G.item_icon, S.KRAKEN_ID); if (ok) then ref = r; end end
    if (ref == nil and Art and Art.png) then ref = Art.png(S.ART.brand_stand_in); end
    return ref;
end
S.D = 52;        -- a button's side (the finger area 52 too)
S.GAP = 10;      -- between the two
S.LABEL = 14;    -- the label under each
S.ROW_H = 44;
S.COL_W = 172;

local function over(a, b) return a[1] < b[1] + b[3] and b[1] < a[1] + a[3] and a[2] < b[2] + b[4] and b[2] < a[2] + a[4]; end
S.over = over;

function S.layout(env)
    local d, g = S.D, S.GAP;
    if (env.nolabel) then d, g = 44, 6; end   -- (the low band: 44 pt, the finger's least)
    local w, h = 2 * d + g, d + (env.nolabel and 0 or S.LABEL);   -- (no labels: turned with the pad open, the low band is 63 pt)
    local x = env.W - env.M - w;
    local y = env.foot - h;
    -- clear of what is there: up past anything in the corner (a few tries), never off the top half
    for _ = 1, 6 do
        local hit = nil;
        for _, a in ipairs(env.avoid or {}) do if (a and a[3] and over({ x - 4, y - 4, w + 8, h + 8 }, a)) then hit = a; break; end end
        if (hit == nil) then break; end
        -- along the foot first (left of it) while the pair stays in the corner's quarter; else up past it
        if (hit[1] - 6 >= env.W * 0.78 and hit[1] - 8 - w >= env.M) then x = hit[1] - 8 - w; else y = hit[2] - 8 - h; end
    end
    if (y < env.H * 0.35) then return nil; end
    if (env.low and y < env.low) then return nil; end   -- (turned with the pad open: the low band or not at all)
    return { brand = { x, y, d }, game = { x + d + g, y, d }, rect = { x, y, w, h }, d = d };
end

-- (hot-kmenu, Onzozo: "Game" read as the Game menu button) the third mode is "Game only" on the card; the keys stay
-- touch / pad / game (mode.txt, /ui's words and the host's)
S.MODES = { { 'touch', 'Touch' }, { 'pad', 'Touch Controller' }, { 'game', 'Game only' } };
-- (hot-edges) opt.tray_pages: the tray's pages (2 or more: "Next tray page", the tap twin of a swipe across the tray);
-- "All actions" (the open tray: the tap twin of a swipe up on it) always
function S.rows(mv, mode, opt)
    local out = {};
    local function add(key, label, group, lit) out[#out + 1] = { key = key, label = label, group = group, lit = lit }; end
    for _, l in ipairs({ 'Items', 'Equipment', 'Map', 'Travel', 'Magic', 'Abilities' }) do add('page:' .. l, l, 'pages'); end
    add('tray:open', 'All actions', 'pages');
    if (((opt or {}).tray_pages or 0) > 1) then add('tray:next', 'Next tray page', 'pages'); end
    mv = mv or {};
    if (mv.rest) then add('rest', 'Rest', 'moves'); end
    if (mv.run) then add('run', 'Auto-run', 'moves'); end
    if (mv.mount) then add('mount', 'Mount', 'moves'); end
    if (mv.dismount) then add('dismount', 'Dismount', 'moves'); end
    add('trusts', 'Trust sets', 'more');
    add('page:Layout', 'Layout', 'more');
    -- (hot-kmenu, Onzozo: "Get rid of history, sortie, and wide scan in the menu") More held those three and Gear Builder:
    -- More is gone, Gear Builder a row of its own (History, Wide Scan and Sortie by their slash commands only)
    add('extra:Gear Builder', 'Gear Builder', 'more');
    -- (Kraken UI, Onzozo 13 Dec: "only one menu to control it") one row: it opens the Kraken UI menu (the host's sheet,
    -- the same one the Touch Controller's Kraken button and three fingers held open)
    local name = 'Touch';
    for _, m in ipairs(S.MODES) do if (m[1] == mode) then name = m[2]; end end
    add('mode:menu', 'Mode: ' .. name, 'mode', false);
    return out;
end

-- the card next to the button, above the pair, right-aligned with it, on the screen: the places (pages, the tray's,
-- the moves, Trust sets, Layout, More) in columns of 44 pt rows, then (hot-kmenu, Onzozo: the modes were mixed in with
-- the places) a hairline and the three modes as one segmented row of their own (S.SEG_H: a picture over the name).
--   env = { W, M, top, foot (the lowest y the card may reach: the pair's top - 8 when nil), keep (iOS's items), title (its height over the card) }
-- -> { x, y, w, h, cells = { { x, y, w, h, row } }, seg = { { x, y, w, h, row } } | nil, rule = y | nil }
S.SEG_H = 54;
S.SEG_GAP = 13;   -- the hairline's room between the places and the modes
function S.card(rows, anchor, env)
    local places, modes = {}, {};
    for _, r in ipairs(rows) do if (r.group == 'mode') then modes[#modes + 1] = r; else places[#places + 1] = r; end end
    local n = #places;
    local seg_h = (#modes > 0) and (S.SEG_H + S.SEG_GAP) or 0;
    local top = env.top or 0;
    local foot = env.foot or (anchor[2] - 8);
    local cols = (n > 7) and 2 or 1;
    local per = math.ceil(n / cols);
    local function size() return cols * S.COL_W + 16, per * S.ROW_H + 16 + seg_h; end
    local w, h, x, y;
    local tt = env.title or 0;   -- (the title over the card: kept clear too)
    -- under iOS's items (env.keep: the turned inner screen's status column) as well as the top: placed, then pushed
    -- down past one it meets (more columns to stay short enough)
    for _ = 1, 3 do
        cols = (n > 7) and 2 or 1; per = math.ceil(n / cols);
        w, h = size();
        while (h > foot - top and cols < 4) do cols = cols + 1; per = math.ceil(n / cols); w, h = size(); end   -- too tall: more columns
        x = math.max(env.M, math.min(env.W - env.M - w, anchor[1] + anchor[3] - w));
        y = math.max(top, foot - h);
        local hit = nil;
        for _, k in ipairs(env.keep or {}) do if (k[3] and over({ x, y - tt, w, h + tt }, k) and k[2] + k[4] + 6 + tt > top) then hit = k; break; end end
        if (hit == nil) then break; end
        top = hit[2] + hit[4] + 6 + tt;
    end
    local cells = {};
    for i, r in ipairs(places) do
        local c, k = math.floor((i - 1) / per), (i - 1) % per;
        cells[#cells + 1] = { x + 8 + c * S.COL_W, y + 8 + k * S.ROW_H, S.COL_W - 4, S.ROW_H - 4, row = r };
    end
    local seg, rule = nil, nil;
    if (#modes > 0) then
        seg = {};
        local sy = y + 8 + per * S.ROW_H + S.SEG_GAP - 4;
        rule = sy - S.SEG_GAP * 0.5;
        local iw = w - 16;
        local sw = iw / #modes;
        for i, r in ipairs(modes) do seg[#seg + 1] = { x + 8 + (i - 1) * sw, sy, sw, S.SEG_H, row = r }; end
    end
    return { x = x, y = y, w = w, h = h, cells = cells, seg = seg, rule = rule };
end

-- a row's painted picture (fullui/art/<name>.png): every row has one (hot-kmenu, Onzozo: no row without its picture, no
-- stand-in: the fan's three-dots More, fan_More, and the Menu picture, S.PLACEHOLDER)
S.ROW_ART = { ['page:Items'] = 'fan_Items', ['page:Equipment'] = 'ffxi_Equipment', ['page:Map'] = 'ffxi_Map', ['page:Travel'] = 'ffxi_Travel',
    ['page:Magic'] = 'fan_Magic', ['page:Abilities'] = 'fan_Abilities', rest = 'ffxi_Rest', mount = 'ffxi_Mount', dismount = 'ffxi_Mount',
    run = 'fan_Auto_run', ['tray:open'] = 'fan_All_actions', ['tray:next'] = 'fan_Next_page',
    trusts = 'ffxi_Trusts', ['page:Layout'] = 'ffxi_Layout', ['extra:Gear Builder'] = 'ffxi_Gear_Builder',
    ['mode:menu'] = 'fan_Touch', ['mode:touch'] = 'fan_Touch', ['mode:pad'] = 'fan_Pad', ['mode:game'] = 'fan_Game_only' };
S.PLACEHOLDER = { fan_More = true, fan_Menu = true };
-- a page by name (extra:<page>): the Menu's picture of that page (ffxi_<Page_name>)
function S.art(key)
    local a = S.ROW_ART[key];
    if (a) then return a; end
    local extra = type(key) == 'string' and key:match('^extra:(.+)$');
    if (extra) then return 'ffxi_' .. extra:gsub('[^%w]+', '_'); end
    return nil;
end

return S;
