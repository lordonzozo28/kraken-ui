-- scenarios20.lua (economy): the Auction House past its first window (xi_ui_aucflow through xi_ui_market), against
-- the asked-for host contract (xi.ui.auction(), xi.ui.nat_number, xi.ui.number) stubbed here: the listings (drawn, iOS's
-- rows, a search), one item's price history with Bid, the price sheet in the game's number window during a bid (with
-- the host's calls and without), and the game's yes / no for a sale (the fee from 0x04C AskCommit) and a bid.
-- run.lua checks each (sc.aucf): the sheet, on screen, nothing touched without a tap; by finger a listing picks its
-- game row, Bid asks the number pad (or picks the game's Bid row without one), the price goes in only on its button
-- (number:<v> then Enter), and Yes sleeps for its first draws then picks the game's Yes.
return function (MOCK, F, REG, K, STAGE)
    local here = debug.getinfo(1, 'S').source:match('^@(.*)/') or '.';
    local ok7, v7 = pcall(dofile, here .. '/scenarios7.lua');
    if (not ok7) then error(v7); end
    local base_sc;
    for _, sc in ipairs(v7(MOCK, F, REG, K, STAGE)) do if (sc.name == 'v7/idle_buffs') then base_sc = sc; end end
    local Mk = require('xi_ui_market');
    local X = require('xi_ui_aucflow');
    local Nat = require('xi_ui_native');
    MOCK.more_items = MOCK.more_items or {};
    local CRYST = { { 4096, 'Fire Crystal', 41 }, { 4097, 'Ice Crystal', 12 }, { 4098, 'Wind Crystal', 33 }, { 4099, 'Earth Crystal', 8 },
        { 4100, 'Lightning Crystal', 0 }, { 4101, 'Water Crystal', 19 }, { 4102, 'Light Crystal', 4 }, { 4103, 'Dark Crystal', 6 } };
    for _, c in ipairs(CRYST) do if (not MOCK.more_items[c[1]]) then MOCK.more_items[c[1]] = { c[2], 7, 1 }; end end
    local function results()
        local rows = {};
        for i, c in ipairs(CRYST) do rows[#rows + 1] = { item = i, id = c[1], stock = c[3], single = false }; end
        return { view = 'results', title = 'Crystals', rows = rows };
    end
    local T0 = 1765000000;
    local function item()
        local h = {};
        local P = { 3800, 3650, 4000, 3700, 3900, 3500, 3750, 4100, 3600, 3800 };
        local who = { 'Aldo', 'Bel', 'Corin', 'Daphne', 'Rinna', 'Fio' };
        for i, p in ipairs(P) do h[#h + 1] = { price = p, single = false, when = T0 - i * 86400 * 2, seller = who[(i % 6) + 1], buyer = who[((i + 2) % 6) + 1] }; end
        return { view = 'item', id = 4096, single = false, stock = 41, item_bid = 2, history = h };
    end
    local function le(v, n) local t = {}; for i = 1, n do t[i] = string.char(v % 256); v = math.floor(v / 256); end return table.concat(t); end
    local function pkt(id, body) return le(id + math.ceil((#body + 4) / 4) * 512, 2) .. '\0\0' .. body; end
    local function ask_commit()
        Mk.packet('out', { id = 0x04E, data = pkt(0x04E, string.char(4, 255, 0, 0) .. le(3800, 4) .. le(7, 2) .. le(4096, 2) .. le(0, 4) .. string.rep('\0', 40)) });
        Mk.packet('in', { id = 0x04C, data = pkt(0x04C, string.char(4, 255, 1, 2) .. le(238, 4) .. le(7, 2) .. le(4096, 2) .. le(0, 4) .. string.rep('\0', 40)) });
    end
    local list = {};
    local function add(name, o)
        list[#list + 1] = { name = 'econ/' .. name, float = true, frames = o.nat and 1 or 3, lifted = { kind = 1, items = o.yesno and { 'Yes', 'No' } or { 'Bid', 'Sort' } },
            want = o.want, aucf = o,
            setup = function (scr)
                base_sc.setup(scr);
                REG.aucf_mark = #REG.cmds;
                do local Fl = require('xi_ui_float'); if (Fl.save_ctx) then Fl.save_ctx.classic_pass = nil; end end   -- (a Show original tapped in the last state)
                REG.front = o.front;
                REG.classic = true;
                Mk.E.reset();
                X.flow, X.query, X.pad_for, X.armed = nil, o.query, nil, 0;
                X.sim = (o.view == 'results') and results() or (o.view == 'item') and item() or false;
                X.sim_items = o.yesno and { { cap = 'Yes', item = 1 }, { cap = 'No', item = 2 } } or (o.front == 'aucnum' and { name = 'aucnum' }) or
                    { { cap = 'Price History', item = 1 }, { cap = 'Bid', item = 2 }, { cap = 'Sort', item = 3 } };
                if (o.host) then
                    -- (r17f integrator) the contract: the value the game's window shows after, read back; o.readback
                    -- stands for a game window that shows something else
                    xi.ui.number = function (v) REG.cmds[#REG.cmds + 1] = 'number:' .. tostring(v); return o.readback or v; end
                    xi.ui.nat_number = function (id, t, m, v) REG.cmds[#REG.cmds + 1] = 'nat_number:' .. id; end
                end
                if (o.flow) then X.start(o.flow, { id = 4096, single = false, price = o.price }, require('xi_ui_game').now()); end
                if (o.flow and o.set) then X.flow.set = o.set; end   -- (the price read back from the game's window)
                if (o.sell) then ask_commit(); end
                if (o.fee_only) then   -- (the server's fee with no AskCommit of ours read: the price unknown)
                    Mk.packet('in', { id = 0x04C, data = pkt(0x04C, string.char(4, 255, 1, 2) .. le(238, 4) .. le(7, 2) .. le(4096, 2) .. le(0, 4) .. string.rep('\0', 40)) });
                end
                if (o.nat) then REG.nat = true; Nat.reset(); end
                if (o.theme) then require('xi_ui_float').cfg.theme = o.theme; end
            end,
            teardown = function ()
                REG.front, REG.classic = nil, nil;
                Mk.E.reset();
                X.sim, X.sim_items, X.flow, X.query, X.pad_for, X.last, X.foot, X.armed = nil, nil, nil, nil, nil, nil, nil, 0;
                xi.ui.number, xi.ui.nat_number = nil, nil;
                do local Fl = require('xi_ui_float'); if (Fl.save_ctx) then Fl.save_ctx.classic_pass = nil; end end   -- (Show original tapped here: not the next state's)
                if (o.nat) then REG.nat = nil; Nat.reset(); end
                if (o.theme) then require('xi_ui_float').cfg.theme = nil; end
            end };
    end
    add('aucf_results', { front = 'auc2', view = 'results', which = 'auc_results', rows = 8 });
    add('aucf_results_native', { front = 'auc2', view = 'results', which = 'auc_results', rows = 8, nat = true, want = { 'list\tauc_results', 'search\tauc_search' } });
    add('aucf_results_search', { front = 'auc2', view = 'results', which = 'auc_results', rows = 2, query = 'li' });
    add('aucf_item', { front = 'auc3', view = 'item', which = 'auc_item', host = true, rows = 8 });
    add('aucf_item_nopad', { front = 'auc3', view = 'item', which = 'auc_item', rows = 8 });
    add('aucf_price_bid', { front = 'aucnum', which = 'auc_price', host = true, flow = 'bid', price = 3900 });
    add('aucf_price_nohost', { front = 'aucnum', which = 'auc_price', flow = 'bid', price = 3900 });
    add('aucf_price_sell', { front = 'aucnum', which = 'auc_price', host = true, flow = 'sell', price = 3800 });
    add('aucf_yesno_sell', { front = 'aucyn', which = 'aucyn', yesno = true, sell = true, flow = 'sell', price = 3800 });
    add('aucf_yesno_bid', { front = 'aucyn', which = 'aucyn', yesno = true, flow = 'bid', price = 3900, set = 3900 });
    -- (r17f integrator, real gil) the card only when the whole deal is known; else not ours (the game's own words on
    -- the yes / no card), and a price the game's window read back different never goes on
    add('aucf_price_mismatch', { front = 'aucnum', which = 'auc_price', host = true, flow = 'bid', price = 3900, readback = 39000 });
    add('aucf_yesno_bid_unset', { front = 'aucyn', which = 'aucyn', yesno = true, flow = 'bid', price = 3900, unclaimed = true });
    add('aucf_yesno_bid_changed', { front = 'aucyn', which = 'aucyn', yesno = true, flow = 'bid', price = 3900, set = 4200, unclaimed = true });
    add('aucf_yesno_fee_only', { front = 'aucyn', which = 'aucyn', yesno = true, fee_only = true, unclaimed = true });
    for _, th in ipairs({ 'ffxi', 'light' }) do
        add('aucf_results_' .. th, { front = 'auc2', view = 'results', which = 'auc_results', rows = 8, theme = th });
        add('aucf_item_' .. th, { front = 'auc3', view = 'item', which = 'auc_item', host = true, rows = 8, theme = th });
        add('aucf_yesno_sell_' .. th, { front = 'aucyn', which = 'aucyn', yesno = true, sell = true, flow = 'sell', price = 3800, theme = th });
    end
    return list;
end
