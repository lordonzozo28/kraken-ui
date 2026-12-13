-- scenarios2.lua: phase 2 states (Menu, Bags, Treasure); see scenarios.lua.
return function (MOCK, F, REG, K, base, full)
    local Menu = require('xi_ui_menu');
    local Bags = require('xi_ui_bags');
    local function m(view, ex) return function () base(); Menu.view = view; K.scroll_reset('menu_view'); K.scroll_reset('menu_grid');
        if (view or ex) then full(); end end end
    local function b(sel, filter, detail, ex)
        return function ()
            base(); Bags.sel = sel; Bags.filter = filter or 1; Bags.detail = nil; MOCK.pool_on = true;
            if (ex or detail or (filter or 1) ~= 1 or sel ~= 0) then full(); end
            if (detail) then
                for _, e in ipairs(require('xi_ui_game').bag_items(sel)) do if (e.id == detail) then Bags.detail = e; end end
            end
        end
    end
    return {
        { name = 'phase2/menu', page = 'Menu', setup = m(nil) },
        { name = 'phase2/menu_full', page = 'Menu', setup = m(nil, true) },
        { name = 'phase2/menu_scrolled', page = 'Menu', frames = 1, setup = function () m(nil, true)(); K.scroll('menu_grid').y = 999; end },
        { name = 'phase2/menu_logout_armed', page = 'Menu', setup = function () m(nil, true)(); Menu.confirm('Log out', '/logout'); K.scroll('menu_grid').y = 999; end },
        { name = 'phase2/menu_status', page = 'Menu', setup = m('status') },
        { name = 'phase2/menu_status_scrolled', page = 'Menu', frames = 1, setup = function () m('status')(); K.scroll('menu_view').y = 380; end },
        { name = 'phase2/menu_keyitems', page = 'Menu', setup = m('keyitems') },
        { name = 'phase2/menu_party', page = 'Menu', setup = m('party') },
        { name = 'phase2/menu_party_kick_armed', page = 'Menu', frames = 1, setup = function () m('party')(); Menu.confirm('kick:Brakk', '/pcmd kick Brakk'); K.scroll('menu_view').y = 9999; end },
        { name = 'phase2/menu_emotes', page = 'Menu', setup = m('emotes') },
        { name = 'phase2/menu_mount', page = 'Menu', setup = m('mount') },
        { name = 'phase2/bags_inventory', page = 'Bags', setup = b(0) },
        { name = 'phase2/bags_inventory_full', page = 'Bags', setup = b(0, 1, nil, true) },
        { name = 'phase2/bags_usable', page = 'Bags', setup = b(0, 2) },
        { name = 'phase2/bags_wardrobe', page = 'Bags', setup = b(8) },
        { name = 'phase2/bags_empty_filter', page = 'Bags', setup = b(6, 3) },
        { name = 'phase2/bags_detail_use', page = 'Bags', setup = b(0, 1, 4116) },
        { name = 'phase2/bags_detail_equip', page = 'Bags', setup = b(0, 1, 23468) },
        { name = 'phase2/bags_treasure', page = 'Bags', setup = b('treasure') },
    };
end
