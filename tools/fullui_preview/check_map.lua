-- check_map.lua (r17g): Onzozo's "Map doesn't work. I had a choice screen". The Menu's Map (and the dock's) is the game's own /map
-- through the command queue (the current area's map), never the game's list of maps; "Other maps" opens that list.
-- (fullui-map) where our Map page is there (the floating layout), Map opens it; elsewhere /map as before.
--   build/luajit tools/fullui_preview/check_map.lua
package.path = 'kraken-ui/ashita/addons/libs/?.lua;' .. package.path;
local zero = setmetatable({}, { __index = function () return 0; end });
local K = setmetatable({ C = zero, T = zero, R = zero, compact = true, frame_no = 1 }, { __index = function () return function () return nil; end end });
K.rgba = function () return 0; end
package.loaded['xi_ui_ios'] = K;
package.loaded['imgui'] = {};
local G = require('xi_ui_game');
local sent, opened = {}, {};
G.cmd = function (s) sent[#sent + 1] = s; end
xi = { ui = { menu_open = function (n) opened[#opened + 1] = n; end } };
local Menu = require('xi_ui_menu');
local bad, checks = 0, 0;
local function ok(c, what) checks = checks + 1; if (not c) then bad = bad + 1; print('FAIL ' .. what); end end

local ctx = { pages = { Map = {} }, pop_open = function (p) opened[#opened + 1] = 'page:' .. p; end,
    open_menu = function (n) opened[#opened + 1] = n; end, expand = function () end };
local map, other;
for _, e in ipairs(Menu.ENTRIES) do if (e.label == 'Map') then map = e; elseif (e.label == 'Other maps') then other = e; end end
ok(map ~= nil and other ~= nil, 'the Menu has Map and Other maps');
Menu.activate(ctx, map);
ok(#sent == 0 and opened[1] == 'page:Map', 'Map: our Map page where it is there');
sent, opened = {}, {};
Menu.activate({ pages = {}, pop_open = ctx.pop_open, open_menu = ctx.open_menu, expand = ctx.expand }, map);
ok(#sent == 1 and sent[1] == '/map', 'Map, no page of ours: /map through the command queue');
ok(#opened == 0, 'Map, no page of ours: no game menu, no list');
sent, opened = {}, {};
Menu.activate({ pages = { Map = {} }, open_menu = ctx.open_menu, expand = ctx.expand }, map);
ok(#sent == 1 and sent[1] == '/map', 'Map in the band (no popover): /map');
sent, opened = {}, {};
Menu.activate(ctx, other);
ok(#sent == 0 and opened[1] == 'map0', 'Other maps: the game\'s list');
-- the dock's Map and the Map page's full-map button
local src = io.open('kraken-ui/ashita/addons/libs/xi_ui_dock.lua'):read('*a');
ok(src:find("add('Map', 'map', function () if (ctx.pop_open and ctx.pages and ctx.pages.Map) then ctx.pop_open('Map'); else G.cmd('/map'); end end)", 1, true) ~= nil, 'the dock\'s Map: our page, else /map');
local msrc = io.open('kraken-ui/ashita/addons/libs/xi_ui_map.lua'):read('*a') .. io.open('kraken-ui/ashita/addons/libs/xi_ui_float.lua'):read('*a');
ok(not msrc:find("open_game, ctx, 'map0'", 1, true) and not msrc:find("open_game(ctx, 'map0')", 1, true), 'no other Map route opens the list');

-- (hardening) the kill switch and the fault fallback
local fsrc = io.open('kraken-ui/ashita/addons/libs/xi_ui_float.lua'):read('*a');
local usrc = io.open('kraken-ui/ashita/addons/fullui/fullui.lua'):read('*a');
ok(fsrc:find("ctx.pages.Map = F.feature('map') and ctx.map_page or nil", 1, true) ~= nil, 'map off: no Map page (the Menu and dock give /map)');
ok(usrc:find("Float.cfg.no_map = true; Float.save(ctx)", 1, true) ~= nil and usrc:find("Float.cfg.no_map = false; Float.broken.map = nil", 1, true) ~= nil,
    '/fullui map off saves no_map; on clears it and the session\'s failure');
local _, nb = fsrc:gsub("F.broken.map = true; ctx.pages.Map = nil", '');
ok(nb >= 3, 'a Map error (draw, taps, old frame) turns the page off for the session (' .. nb .. ')');
ok(fsrc:find("if (name == 'Map' and not (ctx.pages and ctx.pages.Map)) then", 1, true) ~= nil, 'a pinned or open Map with the page off: /map');
-- the page's ask raises when the host's lookup is off (so the frame gives way), and when the call fails
local Mp = require('xi_ui_map');
local ppl = { me = { x = 1, y = 2, z = 3 }, list = {} };
xi.ui.map_image = function () return nil, 'off'; end
ok(not pcall(Mp.map_here, ppl), 'map_image off: the page errors');
xi.ui.map_image = function () error('boom'); end
ok(not pcall(Mp.map_here, ppl), 'map_image failing: the page errors');
xi.ui.map_image = function () return nil; end
local okn, rn = pcall(Mp.map_here, ppl);
ok(okn and rn == nil, 'no map here (nil): no error, no map');

-- (map2, the second Drop crash) Items never opens the game's Items window: Drop / Sort / Move are a hint, no host call
do
    local okB, Bags = pcall(require, 'xi_ui_bags');
    ok(okB, 'xi_ui_bags loads: ' .. tostring(not okB and Bags or ''));
    if (okB) then
        local asked = {};
        xi.ui.menu_open = function (n) asked[#asked + 1] = n; return true; end
        xi.ui.hold = function () asked[#asked + 1] = 'hold'; return true; end
        local r = Bags.open_game({ open_menu = function (n) asked[#asked + 1] = 'ctx:' .. n; end });
        ok(r == false and #asked == 0, 'Bags.open_game opens nothing (' .. table.concat(asked, ',') .. ')');
        ok(Bags.notice and Bags.notice.text == Bags.HINT, 'Bags.open_game shows the hint');
        local acts = Bags.actions({ name = 'Crab Meat', bag = 0, slot = 3, count = 1, kind = 'food', usable = false }, {});
        local hint, risky = false, {};
        for _, a in ipairs(acts) do
            if (a[1] == Bags.HINT and a[3] == 'x' and a.run == nil) then hint = true; end
            if (a.run == 'game') then risky[#risky + 1] = a[1]; end
        end
        -- (r17j-items) Drop / Sort / Move are the client's own packets now (xi_ui_itempkt): no hint row while all three are
        -- live, and still nothing that opens or drives the game's window
        ok(not hint and #risky == 0, 'the item\'s actions: no hint row (Drop / Sort / Move live), nothing that opens or drives the game\'s window (' .. table.concat(risky, ',') .. ')');
    end
end

-- (r17h) the overlay: a Nearby button in the strip (44 pt, off the map), and not over the target plate or the party
-- list where there is room
do
    local okP, MP = pcall(require, 'xi_ui_map');
    ok(okP and MP.ov_layout ~= nil, 'xi_ui_map loads');
    if (okP) then
        local function over(a, b) return a[1] < b[1] + b[3] and b[1] < a[1] + a[3] and a[2] < b[2] + b[4] and b[2] < a[2] + a[4]; end
        for _, sc in ipairs({ { 'cover', 466, 490, false }, { 'inner', 669, 703, false }, { 'cover', 860, 420, true }, { 'inner', 1020, 669, true } }) do
            local L = MP.ov_layout('panel', sc[2], sc[3], 20, 8, sc[1], sc[4]);
            local nb = L.btn and L.btn.nearby;
            ok(nb and nb[3] >= 44 and nb[4] >= 44 and not over(nb, L.map), sc[1] .. (sc[4] and ' land' or '') .. ': Nearby 44 pt, beside the map');
            -- a plate across the top middle, a party list down the right
            local plate = { math.floor(sc[2] * 0.5) - 110, 24, 220, 56 };
            local party = { sc[2] - 190, 90, 182, 170 };
            local A = MP.ov_layout('panel', sc[2], sc[3], 20, 8, sc[1], sc[4], { plate, party });
            local clear = not over(A.panel, plate);
            ok(clear, sc[1] .. (sc[4] and ' land' or '') .. ': the panel off the target plate (' .. table.concat(A.panel, ',') .. ')');
            ok(A.panel[1] >= 0 and A.panel[1] + A.panel[3] <= sc[2] and A.panel[2] + A.panel[4] <= sc[3], sc[1] .. (sc[4] and ' land' or '') .. ': on the screen');
            local Mi = MP.ov_layout('mini', sc[2], sc[3], 20, 8, sc[1], sc[4], { plate, party });
            ok(not over(Mi.panel, plate) and not over(Mi.panel, party), sc[1] .. (sc[4] and ' land' or '') .. ': the mini off the plate and the party list');
        end
    end
end

-- (r17i) Onzozo: "I hit the circle and it said showing game's map ... How do I get back to your version of the map? Oh, I can't."
do
    local MP = require('xi_ui_map');
    -- the circle (Nearby) opened the page's Nearby tab, which drew with the global imgui (nil on the phone): the page
    -- failed, the Map went off for the session and the game's /map came up. Now the frame's draw list, no global
    local fsrc = io.open('kraken-ui/ashita/addons/libs/xi_ui_map.lua'):read('*a');
    ok(fsrc:find("P.draw_nearby(ctx, pg.w, pg.h, pg.x, pg.y, a)", 1, true) ~= nil, 'Nearby in the page frame draws with the frame\'s draw list');
    do
        local saveK = {};
        local stub = { zone = function () return {}; end, scroll = function () return {}; end, scroll_apply = function () return 0; end,
            tw = function () return 10; end, fit = function (s) return s; end, hit = function () return false; end, inside = function () return false; end,
            alpha = function () return 0; end, rgba = function () return 0; end, fade = function () return 0; end };
        for k, f in pairs(stub) do saveK[k] = rawget(K, k); rawset(K, k, f); end
        rawset(K, 'T', setmetatable({ margin = 8 }, { __index = function () return 12; end }));
        local Gs = { radar = G.radar, player = G.player, target = G.target };
        G.radar = function () return { list = { { name = 'Crab', kind = 'mob', dist = 5, dx = 1, dy = 2, idx = 9 } }, me_x = 0, me_y = 0 }; end
        G.player = function () return { zone = 'Here' }; end
        G.target = function () return 0; end
        local gim = rawget(_G, 'imgui'); imgui = nil;
        local dl = setmetatable({}, { __index = function () return function () end; end });
        MP.tab = 2;
        local okd, errd = pcall(MP.draw, {}, dl, { x = 0, y = 0, w = 320, h = 400, tab = 2 });
        ok(okd, 'Nearby draws with no global imgui (' .. tostring(errd) .. ')');
        imgui = gim; MP.tab = 1;
        G.radar, G.player, G.target = Gs.radar, Gs.player, Gs.target;
        for k, f in pairs(saveK) do rawset(K, k, f); end
    end
    -- the first time the overlay opens: mini, every screen; a saved size kept; a file from before forgets the sizes once
    local flsrc = io.open('kraken-ui/ashita/addons/libs/xi_ui_float.lua'):read('*a');
    ok(flsrc:find("return (v == 'panel' or v == 'mini') and v or 'mini';", 1, true) ~= nil and flsrc:find("Mp.ov_open(ctx, F.map_mode(Mp));", 1, true) ~= nil,
        'the overlay opens mini where no size is saved');
    ok(flsrc:find("map_size_v = 2 };", 1, true) ~= nil and flsrc:find("t.cfg.map_size_v == nil) then F.cfg.map_size = {}; end", 1, true) ~= nil,
        'map_size_v in the cfg defaults; a file from before: the sizes forgotten once (mini first)');
    MP.ov_open({}, nil);
    ok(MP.ov and MP.ov.mode == 'mini', 'ov_open with no size: mini');
    MP.ov_close();
    -- the panel docked to a top corner, the centre (the character) clear; the thumbs' places never under it. The phone's
    -- screens as the previews have them (run.lua SCREENS); the cover screen turned is too small for both: its thumbs
    -- and the drawer's row are kept, the panel in the middle column above them as before
    local function over(a, b) return a[1] < b[1] + b[3] and b[1] < a[1] + a[3] and a[2] < b[2] + b[4] and b[2] < a[2] + a[4]; end
    for _, sc in ipairs({ { 'cover', 466, 678, false }, { 'inner', 669, 951, false }, { 'cover', 678, 466, true }, { 'inner', 951, 669, true } }) do
        local nm = sc[1] .. (sc[4] and ' land' or '');
        local plate = { math.floor(sc[2] * 0.5) - 110, 62, 220, 56 };
        local party = { sc[2] - 190, 128, 182, 170 };
        local ctr = MP.centre(sc[2], sc[3]);
        local small = sc[1] == 'cover' and sc[4];
        for _, av in ipairs({ {}, { plate, party } }) do
            local L = MP.ov_layout('panel', sc[2], sc[3], 58, 8, sc[1], sc[4], av);
            local p = L.panel;
            if (not small) then
                ok(not over(p, ctr), nm .. ' (' .. #av .. ' avoid): the panel off the screen\'s centre (' .. table.concat(p, ',') .. ')');
                ok(p[1] <= 8 or p[1] + p[3] >= sc[2] - 8, nm .. ': docked to a side');
            end
            for _, t in ipairs(MP.thumbs(sc[2], sc[3])) do ok(not over(p, t), nm .. ': off the thumbs\' places (' .. table.concat(p, ',') .. ')'); end
            ok(p[2] <= 58 + 4 or #av > 0, nm .. ': at the top');
            for _, k in ipairs(MP.STRIP) do
                local r = L.btn[k];
                ok(r and r[3] >= 44 and r[4] >= 44 and not over(r, L.map) and r[1] >= p[1] and r[1] + r[3] <= p[1] + p[3] and r[2] + r[4] <= p[2] + p[4],
                    nm .. ': ' .. k .. ' 44 pt, in the panel, off the map');
            end
            if (not small) then ok(not over(p, av[1] or { -9, -9, 1, 1 }), nm .. ': off the target plate'); end
        end
    end
    -- the strip's button for the game's map says what it is (no unlabelled circle)
    ok(MP.GAME_LABEL == 'Map options' and fsrc:find("K.fit(P.GAME_LABEL, 13", 1, true) ~= nil, 'the game\'s map button is labelled ' .. tostring(MP.GAME_LABEL));
    local spec = MP.spec({});
    ok(spec.actions[1].label == 'Map options', 'the page\'s action: Map options');

    -- the round trip: Map options -> /map; the pill while map0 / mapframe are up; Back to map presses Escape (again while a
    -- map window stays), and ours opens again in the size it had
    sent = {};
    local presses = {};
    local function press(k) presses[#presses + 1] = k; end
    local t = 100;
    MP.ret = nil;
    MP.game_open('panel', t);
    ok(#sent == 1 and sent[1] == '/map' and MP.ret and MP.ret.mode == 'panel', 'Map options: /map, the size remembered');
    ok(MP.game_watch('', t + 0.1, press) == nil, 'before the game\'s map shows: no pill');
    ok(MP.game_watch('menu    map0    ', t + 0.3, press) == 'pill', 'map0 in front: the pill');
    ok(MP.game_watch('menu    mapframe', t + 5, press) == 'pill' and #presses == 0, 'mapframe in front (any time later): the pill, no key pressed');
    ok(not MP.game_back('menu    playermo', t + 5, press) and #presses == 0, 'Back with another window in front: nothing pressed');
    ok(MP.game_back('menu    map0    ', t + 5.1, press) and presses[1] == 'escape', 'Back to map: the game\'s Escape');
    MP.game_watch('menu    mapframe', t + 5.2, press);
    ok(#presses == 1, 'no second Escape within half a second');
    MP.game_watch('menu    mapframe', t + 5.7, press);
    ok(#presses == 2 and presses[2] == 'escape', 'still a map window: Escape again');
    for i = 1, 10 do MP.game_watch('menu    mapframe', t + 6 + i, press); end
    ok(#presses == 4, '4 Escapes at most (' .. #presses .. ')');
    local what, mode = MP.game_watch('', t + 20, press);
    ok(what == 'reopen' and mode == 'panel' and MP.ret == nil, 'the game\'s map closed: ours again, panel as it was');
    ok(MP.game_watch('', t + 21, press) == nil, 'once');
    -- closed by the player (the game's own keys): ours again too, in the saved size when it came from the page
    MP.game_open(nil, t + 30);
    MP.game_watch('menu    map0    ', t + 30.5, press);
    what, mode = MP.game_watch('menu    playermo', t + 31, press);
    ok(what == 'reopen' and mode == nil, 'from the page: ours again in the saved size (another window in front, no key pressed)');
    ok(#presses == 4, 'and nothing pressed');
    -- the game's map never came: given up after 4 s
    MP.game_open('mini', t + 40);
    ok(MP.game_watch('', t + 45, press) == nil and MP.ret == nil, 'no game map within 4 s: the watch ends');
    -- the overlay's strip button runs the same: the size kept, the overlay closed
    local fl = io.open('kraken-ui/ashita/addons/libs/xi_ui_map.lua'):read('*a');
    ok(fl:find("local mode = ov.mode;\n        P.ov_close();\n        P.game_open(mode);", 1, true) ~= nil, 'the strip\'s Map options remembers the overlay\'s size');
    ok(flsrc:find("F.map_return(ctx, dl, sit);", 1, true) ~= nil and flsrc:find("Mov.ov_open(ctx, mode or F.map_mode(Mov))", 1, true) ~= nil,
        'the float watches the front window each frame and opens ours again');
    ok(flsrc:find("Mov.game_back(F.front, G.now(), press_key)", 1, true) ~= nil and flsrc:find("'Back to map'", 1, true) ~= nil, 'the pill Back to map presses through press_key');
    ok(MP.is_game_map('menu    map0    ') and MP.is_game_map('menu    mapframe') and not MP.is_game_map('menu    playermo') and not MP.is_game_map(''), 'map windows by short name');
end

print(('check_map: %d checks, %d failed'):format(checks, bad));
os.exit(bad == 0 and 0 or 1);
