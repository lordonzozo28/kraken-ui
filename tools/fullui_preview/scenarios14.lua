-- scenarios14.lua: round 17 step 2's states (preview/v18): iOS's own controls over the game (host ios_native.m).
-- Round 15's states again (scenarios11's) with xi.ui.nat present (REG.nat): the band's search field, Edit as a
-- collection view, the Bags list and its filter menu, the side drawer's and the Equipment drawer's chrome, the Menu's
-- search, an element held (its menu), Log out's alert. The render draws iOS stand-ins from the spec (geo.nat) over
-- the drawn layer. Checks: each state's spec has its piece, the drawn version of that piece is not drawn under it,
-- and with REG.nat off (every other state) no spec is sent at all.
return function (MOCK, F, REG, K, STAGE)
    local Fl = require('xi_ui_float');
    local Nat = require('xi_ui_native');
    local Dk = require('xi_ui_dock');
    local Menu = require('xi_ui_menu');
    local list = {};
    local here = debug.getinfo(1, 'S').source:match('^@(.*)/') or '.';
    local ok11, v11 = pcall(dofile, here .. '/scenarios11.lua');
    if (not ok11) then error(v11); end
    local by = {};
    for _, sc in ipairs(v11(MOCK, F, REG, K, STAGE)) do local stem = sc.name:match('^v14/(.*)$'); if (stem) then by[stem] = sc; end end
    local function add(name, from, extra, want, inject)
        local sc = by[from];
        if (sc == nil) then error('scenarios14: no v14/' .. from); end
        list[#list + 1] = { name = 'v18/' .. name, float = true, frames = 3, real_band = sc.real_band, kb = sc.kb,
            want = want,
            setup = function (scr)
                REG.nat = true; Nat.reset();
                Nat.icon_root = (PREVIEW_ADDONS or '') .. '/../';   -- (the phone mirror's icon set, read only)
                sc.setup(scr);
                if (extra) then extra(); end
                Nat.inject = inject;
            end,
            teardown = function (scr)
                REG.nat = nil; Nat.inject = nil; Nat.reset();
                Dk.board.edit = false;
                do local Bg = package.loaded['xi_ui_bags']; if (Bg) then Bg.selecting, Bg.picked = false, {}; end end
                if (sc.teardown) then sc.teardown(scr); end
            end };
    end
    -- (r17i-tray) the band's search is no longer an iOS search field over the band: fullui-tray made it the search over
    -- the keyboard (xi_ui_find, iOS's compose bar, purpose field), so no native 'search' spec is asked for here
    add('band_search', 'band_search', nil, {});
    add('band_edit', 'band_edit', nil, { 'list\tband_edit' });
    add('items', 'items', nil, { 'list\tbags_list', 'panel\tpop' });
    add('items_filter', 'items', nil, { 'menu\tbags_filter' }, function ()
        local Bg = require('xi_ui_bags');
        local r = Bg.filter_rect or { 0, 0, 100, 36 };
        local items = {};
        for i, f in ipairs(Bg.FILTERS) do items[i] = { f[1], '', (i == 1) and 'c' or '' }; end
        Nat.menu('bags_filter', r[1], r[2], r[3], r[4], 'Show', items, function () end);
    end);
    -- (r17f) a row tapped: the item's own record (a sheet; Move / Sort / Drop disabled with their reasons);
    -- Select: two picked, iOS's toolbar at the list's foot
    add('items_record', 'items', nil, { 'record\tbags_record', 'list\tbags_list' }, function ()
        local Bg = require('xi_ui_bags');
        local G = require('xi_ui_game');
        local e = G.bag_items(0)[1];
        if (e) then Bg.record({}, Nat, e); end
    end);
    add('items_select', 'items', function ()
        local Bg = require('xi_ui_bags');
        local G = require('xi_ui_game');
        Bg.selecting, Bg.picked = true, {};
        for _, e in ipairs(G.bag_items(0)) do if (e.name == 'Hi-Potion' or e.name == 'Hi-Ether') then Bg.picked['0:' .. e.slot] = e; end end
    end, { 'bar\tbags_bar', 'list\tbags_list' });
    add('equip', 'equip', nil, { 'panel\tpop' });
    add('menu_search', 'side_menu', function () Fl.search = 'cu'; end, { 'search\tmenu_search', 'panel\tpop' });
    add('logout_alert', 'side_menu', nil, { 'alert\tconfirm_Log out' }, function () Menu.confirm('Log out', '/logout'); end);
    add('hud_menu', 'fight', nil, { 'menu\thud_party' }, function ()
        local r = Fl.frame_rects and Fl.frame_rects.party or { 300, 120, 120, 200 };
        Nat.menu('hud_party', r[1], r[2], r[3], r[4], '', { { 'Pin', 'pin', '' }, { 'Move', 'arrow.up.and.down.and.arrow.left.and.right', '' } }, function () end);
    end);
    add('layout', 'side_layout', nil, { 'panel\tpop' });
    return list;
end
