-- scenarios16.lua (economy): the NPC shop as Full UI's own sheet (xi_ui_shop through xi_ui_market). A vendor's goods
-- arrive as the game would get them (0x03C, fed to the market's reader), the game's shop window is in front and lifted,
-- and the sheet stands in for it: Buy (drawn, and iOS's own rows), Sell (drawn and iOS's), and an item's record with its
-- amounts (iOS's sheet). run.lua checks each (sc.shop): the sheet drawn, its rows, on screen, every row opening its record,
-- a buy or sell sent only as sellband's command after the record's own (confirmed) action, Done the game's cancel.
return function (MOCK, F, REG, K, STAGE)
    local here = debug.getinfo(1, 'S').source:match('^@(.*)/') or '.';
    local ok7, v7 = pcall(dofile, here .. '/scenarios7.lua');
    if (not ok7) then error(v7); end
    local base_sc;
    for _, sc in ipairs(v7(MOCK, F, REG, K, STAGE)) do if (sc.name == 'v7/idle_buffs') then base_sc = sc; end end
    local Mk = require('xi_ui_market');
    local Shop = require('xi_ui_shop');
    local Nat = require('xi_ui_native');
    local G = require('xi_ui_game');
    -- the goods of a Bastok general store (prices as LandSandBoat's shop for Brunhilde... as an example)
    MOCK.more_items = MOCK.more_items or {};
    local GOODS = { { 4509, 'Distilled Water', 10, 12 }, { 4376, 'Meat Jerky', 120, 12 }, { 4409, 'Hard-Boiled Egg', 68, 12 },
        { 5682, 'Pebble', 3, 99 }, { 16465, 'Bronze Knife', 145, 1 }, { 12448, 'Bronze Cap', 151, 1 }, { 4112, 'Potion', 910, 12 },
        { 12290, 'Lauan Shield', 1650000, 1 } };
    MOCK.stacks = MOCK.stacks or {};
    for _, g in ipairs(GOODS) do
        if (not MOCK.more_items[g[1]]) then MOCK.more_items[g[1]] = { g[2], 7, 1 }; end
        MOCK.stacks[g[1]] = g[4];
    end
    MOCK.stacks[4096], MOCK.stacks[4097], MOCK.stacks[2488], MOCK.stacks[1455], MOCK.stacks[4116] = 12, 12, 99, 99, 12;
    local function le(v, n) local t = {}; for i = 1, n do t[i] = string.char(v % 256); v = math.floor(v / 256); end return table.concat(t); end
    local function shop_packet()
        local b = { le(0, 2), '\0\0' };
        for i, g in ipairs(GOODS) do b[#b + 1] = le(g[3], 4) .. le(g[1], 2) .. string.char(i - 1, 0) .. le(0, 4); end
        local body = table.concat(b);
        return le(0x03C + ((#body + 4) / 4) * 512, 2) .. '\0\0' .. body;
    end
    local list = {};
    local function add(name, o)
        list[#list + 1] = { name = 'econ/' .. name, float = true, frames = (o.record and o.nat) and 1 or 3, lifted = { kind = 1, items = { 'Buy', 'Sell' } },
            want = o.nat and { 'list\tshop_list' } or nil, shop = o, shop_rows = (o.tab == 2) and nil or #GOODS,
            setup = function (scr)
                base_sc.setup(scr);
                REG.shop_mark = #REG.cmds;
                REG.front = 'shopbuy';
                REG.classic = true;
                Mk.E.reset();
                Mk.packet('in', { id = 0x03C, data = shop_packet() });
                Shop.tab = o.tab or 1;
                Shop.buying, Shop.bought = nil, nil;
                if (o.nat) then REG.nat = true; Nat.reset(); end
                if (o.theme) then require('xi_ui_float').cfg.theme = o.theme; end
                if (o.record and o.nat) then REG.nat_events = 'shop_list\tselect\t' .. o.record; elseif (o.record) then Shop.open_key = o.record; end
                if (o.confirm) then Shop.confirm_first = true; end
            end,
            teardown = function ()
                REG.front, REG.classic = nil, nil;
                Mk.E.reset();
                Shop.tab, Shop.last, Shop.record, Shop.rec, Shop.confirm, Shop.open_key = 1, nil, nil, nil, nil, nil;
                if (o.nat) then REG.nat = nil; Nat.reset(); end
                if (o.theme) then require('xi_ui_float').cfg.theme = nil; end
            end };
    end
    add('shop_buy', { tab = 1 });
    add('shop_buy_native', { tab = 1, nat = true });
    add('shop_buy_record', { tab = 1, record = 'g1' });
    add('shop_buy_record_native', { tab = 1, nat = true, record = 'g1' });
    add('shop_sell', { tab = 2 });
    add('shop_sell_native', { tab = 2, nat = true });
    add('shop_sell_record', { tab = 2, record = 'i4096' });
    add('shop_sell_record_native', { tab = 2, nat = true, record = 'i4096' });
    add('shop_buy_poor', { tab = 1, record = 'g7' });
    add('shop_buy_confirm', { tab = 1, record = 'g1', confirm = true });
    add('shop_sell_confirm', { tab = 2, record = 'i4096', confirm = true });
    -- the three themes (docs/fullui-theme-spec.md): Buy, a record's question and Sell in FFXI blue and Light glass
    for _, th in ipairs({ 'ffxi', 'light' }) do
        add('shop_buy_' .. th, { tab = 1, theme = th });
        add('shop_buy_confirm_' .. th, { tab = 1, record = 'g1', confirm = true, theme = th });
        add('shop_sell_' .. th, { tab = 2, theme = th });
    end
    return list;
end
