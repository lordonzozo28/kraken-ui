-- scenarios19.lua (economy): the Auction House's first window (`auc1`: Bid, Sell, Sales Status) as Full UI's own sheet
-- (xi_ui_auction through xi_ui_market), with and without your sales as the game last told them (0x04C Info for work
-- slots 0-6, as LandSandBoat's s2c_0x04c_auc.cpp builds them). run.lua checks each (sc.auc): the sheet drawn and on
-- screen, the sales rows, no pick without a tap; by finger Sales Status picks exactly the game's row 3, Done is Escape.
return function (MOCK, F, REG, K, STAGE)
    local here = debug.getinfo(1, 'S').source:match('^@(.*)/') or '.';
    local ok7, v7 = pcall(dofile, here .. '/scenarios7.lua');
    if (not ok7) then error(v7); end
    local base_sc;
    for _, sc in ipairs(v7(MOCK, F, REG, K, STAGE)) do if (sc.name == 'v7/idle_buffs') then base_sc = sc; end end
    local Mk = require('xi_ui_market');
    local Au = require('xi_ui_auction');
    local Nat = require('xi_ui_native');
    MOCK.more_items = MOCK.more_items or {};
    for id, nm in pairs({ [4096] = 'Fire Crystal', [13014] = 'Leaping Boots', [4112] = 'Potion' }) do
        if (not MOCK.more_items[id]) then MOCK.more_items[id] = { nm, 7, 1 }; end
    end
    local function le(v, n) local t = {}; for i = 1, n do t[i] = string.char(v % 256); v = math.floor(v / 256); end return table.concat(t); end
    -- 0x04C Info (5) for one work slot: Command, AucWorkIndex, Result, pad, 12 bytes of Param, then the Parcel
    local function sale(w, id, single, price)
        local parcel = '\3\0\1\0' .. ('Rinna' .. string.rep('\0', 16)):sub(1, 16) .. le(id, 2) .. string.char(single and 1 or 0, 2) .. le(price, 4) .. le(0, 12);
        local body = string.char(5, w, 1, 0) .. string.rep('\0', 12) .. parcel;
        Mk.packet('in', { id = 0x04C, data = le(0x04C + math.ceil((#body + 4) / 4) * 512, 2) .. '\0\0' .. body });
    end
    local list = {};
    local function add(name, o)
        list[#list + 1] = { name = 'econ/' .. name, float = true, frames = o.nat and 1 or 3, lifted = { kind = 1, items = { 'Bid', 'Sell', 'Sales Status' } },
            want = o.nat and { 'list\tauc_choices' } or nil, auc = o,
            setup = function (scr)
                base_sc.setup(scr);
                REG.auc_mark = #REG.cmds;
                REG.front = 'auc1';
                REG.classic = true;
                Mk.E.reset();
                if (o.sales) then sale(0, 4096, false, 3800); sale(1, 13014, true, 1250000); sale(3, 4112, true, 900); end
                Au.sim = { { cap = 'Bid', item = 1 }, { cap = 'Sell', item = 2 }, { cap = 'Sales Status', item = 3 } };
                if (o.nat) then REG.nat = true; Nat.reset(); end
                if (o.theme) then require('xi_ui_float').cfg.theme = o.theme; end
            end,
            teardown = function ()
                REG.front, REG.classic = nil, nil;
                Mk.E.reset();
                Au.sim, Au.last, Au.foot = nil, nil, nil;
                if (o.nat) then REG.nat = nil; Nat.reset(); end
                if (o.theme) then require('xi_ui_float').cfg.theme = nil; end
            end };
    end
    add('auc_home', { n = 0 });
    add('auc_home_sales', { sales = true, n = 3 });
    add('auc_home_native', { nat = true, n = 0 });
    add('auc_home_sales_native', { sales = true, nat = true, n = 3 });
    for _, th in ipairs({ 'ffxi', 'light' }) do add('auc_home_sales_' .. th, { sales = true, n = 3, theme = th }); end
    return list;
end
