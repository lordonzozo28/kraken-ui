-- scenarios17.lua (economy): the trade window between two players as Full UI's own sheet (xi_ui_trade through
-- xi_ui_market). The trade arrives as the game would get it (0x022 start, 0x023 their items, 0x025 ours, 0x022 make
-- when they press OK, our own 0x033 out), the game's `trade` window is in front (its OK row is item 9, Cancel 10, as
-- generated/fullui_names.inc names them) and the sheet stands in for it. run.lua checks each (sc.trade): the sheet drawn and
-- on screen, both sides' rows, the OK capsules, no pick without a tap; and by finger: OK asks first, Trade picks the
-- game's OK (pick:9) and nothing else, Cancel picks the game's Cancel (pick:10).
return function (MOCK, F, REG, K, STAGE)
    local here = debug.getinfo(1, 'S').source:match('^@(.*)/') or '.';
    local ok7, v7 = pcall(dofile, here .. '/scenarios7.lua');
    if (not ok7) then error(v7); end
    local base_sc;
    for _, sc in ipairs(v7(MOCK, F, REG, K, STAGE)) do if (sc.name == 'v7/idle_buffs') then base_sc = sc; end end
    local Mk = require('xi_ui_market');
    local Tr = require('xi_ui_trade');
    local Nat = require('xi_ui_native');
    MOCK.more_items = MOCK.more_items or {};
    for id, nm in pairs({ [4096] = 'Fire Crystal', [16465] = 'Bronze Knife', [4376] = 'Meat Jerky', [4112] = 'Potion' }) do
        if (not MOCK.more_items[id]) then MOCK.more_items[id] = { nm, 7, 1 }; end
    end
    local function le(v, n) local t = {}; for i = 1, n do t[i] = string.char(v % 256); v = math.floor(v / 256); end return table.concat(t); end
    local function pkt(id, body) return le(id + math.ceil((#body + 4) / 4) * 512, 2) .. '\0\0' .. body; end
    local function start() Mk.packet('in', { id = 0x022, data = pkt(0x022, le(0x1000ABC, 4) .. le(0, 4) .. le(1234, 2) .. '\0\0') }); end
    local function theirs(slot, id, n, free) Mk.packet('in', { id = 0x023, data = pkt(0x023, le(n, 4) .. le(1, 2) .. le(id, 2) .. string.char(free, slot) .. string.rep('\0', 26)) }); end
    local function mine(slot, id, n, inv) Mk.packet('in', { id = 0x025, data = pkt(0x025, le(n, 4) .. le(id, 2) .. string.char(slot, inv) .. '\0\0\0\0') }); end
    local function they_ok() Mk.packet('in', { id = 0x022, data = pkt(0x022, le(0x1000ABC, 4) .. le(2, 4) .. le(1234, 2) .. '\0\0') }); end
    local function me_ok() Mk.packet('out', { id = 0x033, data = pkt(0x033, le(2, 4) .. le(1, 2) .. '\0\0') }); end
    local list = {};
    local function add(name, o)
        list[#list + 1] = { name = 'econ/' .. name, float = true, frames = o.nat and 1 or 3, lifted = { kind = 1, items = { 'OK', 'Cancel' } },
            want = o.nat and { 'list\ttrade_t' } or nil, trade = o,
            setup = function (scr)
                base_sc.setup(scr);
                REG.trade_mark = #REG.cmds;
                REG.front = 'trade';
                REG.classic = true;
                Mk.E.reset();
                start();
                Mk.E.trade.with = 'Aldo';
                if (o.items) then
                    theirs(0, 4096, 12, 20); theirs(1, 16465, 1, 20);
                    mine(0, 65535, 5000, 0); mine(1, 4376, 3, 14);
                end
                if (o.they) then they_ok(); end
                if (o.me) then me_ok(); end
                Tr.sim = { { cap = 'OK', item = 9 }, { cap = 'Cancel', item = 10 } };
                Tr.confirm = o.confirm or nil;
                -- (review) the question as the OK tap leaves it: on a sheet in sight (a sheet out of sight for a moment drops its question)
                if (o.confirm and Mk.seen) then Mk.seen.trade = require('xi_ui_game').now(); end
                if (o.nat) then REG.nat = true; Nat.reset(); end
                if (o.theme) then require('xi_ui_float').cfg.theme = o.theme; end
            end,
            teardown = function ()
                REG.front, REG.classic = nil, nil;
                Mk.E.reset();
                Tr.sim, Tr.confirm, Tr.last, Tr.foot, Tr.q_rect = nil, nil, nil, nil, nil;
                if (o.nat) then REG.nat = nil; Nat.reset(); end
                if (o.theme) then require('xi_ui_float').cfg.theme = nil; end
            end };
    end
    add('trade_empty', {});
    add('trade_items', { items = true });
    add('trade_items_native', { items = true, nat = true });
    add('trade_they_ok', { items = true, they = true });
    add('trade_me_ok', { items = true, they = true, me = true });
    add('trade_confirm', { items = true, they = true, confirm = true });
    for _, th in ipairs({ 'ffxi', 'light' }) do
        add('trade_items_' .. th, { items = true, they = true, theme = th });
        add('trade_confirm_' .. th, { items = true, confirm = true, theme = th });
    end
    return list;
end
