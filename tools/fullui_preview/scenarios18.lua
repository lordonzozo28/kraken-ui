-- scenarios18.lua (economy): the delivery box as Full UI's own sheet (xi_ui_post through xi_ui_market). The box opens
-- as the game would hear it (0x04B DeliOpen / PostOpen, then a long 0x04B per slot: Stat, From / To, ItemNo, Stack), the
-- game's `delivery` (receive) or `post` (send) window is in front, its rows 1-8 the slots, 9 OK, 10 Cancel. run.lua checks
-- each (sc.post): the sheet drawn and on screen, its rows, no pick without a tap; by finger a row picks exactly its
-- slot's game row and Done the game's Cancel.
return function (MOCK, F, REG, K, STAGE)
    local here = debug.getinfo(1, 'S').source:match('^@(.*)/') or '.';
    local ok7, v7 = pcall(dofile, here .. '/scenarios7.lua');
    if (not ok7) then error(v7); end
    local base_sc;
    for _, sc in ipairs(v7(MOCK, F, REG, K, STAGE)) do if (sc.name == 'v7/idle_buffs') then base_sc = sc; end end
    local Mk = require('xi_ui_market');
    local Po = require('xi_ui_post');
    local Nat = require('xi_ui_native');
    MOCK.more_items = MOCK.more_items or {};
    for id, nm in pairs({ [4096] = 'Fire Crystal', [16465] = 'Bronze Knife', [4376] = 'Meat Jerky', [4112] = 'Potion', [13014] = 'Leaping Boots' }) do
        if (not MOCK.more_items[id]) then MOCK.more_items[id] = { nm, 7, 1 }; end
    end
    local function le(v, n) if (v < 0) then v = v + 256 ^ n; end local t = {}; for i = 1, n do t[i] = string.char(v % 256); v = math.floor(v / 256); end return table.concat(t); end
    local function pkt(body) return le(0x04B + math.ceil((#body + 4) / 4) * 512, 2) .. '\0\0' .. body; end
    -- 0x04B: Command, BoxNo, PostWorkNo, ItemWorkNo, ItemStacks, Result, 3 params, then the slot's state
    local function open(cmd) Mk.packet('in', { id = 0x04B, data = pkt(string.char(cmd) .. le(-1, 1) .. le(-1, 1) .. le(-1, 1) .. le(-1, 4) .. '\1' .. le(-1, 3) .. string.rep('\0', 0x48)) }); end
    local function slot(box, s, id, n, who, stat)
        local name = (who .. string.rep('\0', 16)):sub(1, 16);
        local st = le(stat, 4) .. name .. le(1, 4) .. le(0, 4) .. le(s, 4) .. le(id, 2) .. '\0\0' .. le(0, 4) .. le(n, 4) .. string.rep('\0', 28);
        Mk.packet('in', { id = 0x04B, data = pkt(string.char(0x0C) .. le(box, 1) .. le(s, 1) .. le(-1, 1) .. le(n, 4) .. '\1' .. le(-1, 3) .. st) });
    end
    local WIN = {};
    for i = 1, 8 do WIN[#WIN + 1] = { cap = '', item = i }; end
    WIN[#WIN + 1] = { cap = 'OK', item = 9 }; WIN[#WIN + 1] = { cap = 'Cancel', item = 10 };
    local list = {};
    local function add(name, o)
        list[#list + 1] = { name = 'econ/' .. name, float = true, frames = o.nat and 1 or 3, lifted = { kind = 1, items = { 'OK', 'Cancel' } },
            want = (o.nat and o.items) and { 'list\tpost_list' } or nil, post = o,
            setup = function (scr)
                base_sc.setup(scr);
                REG.post_mark = #REG.cmds;
                REG.front = o.send and 'post' or 'delivery';
                REG.classic = true;
                Mk.E.reset();
                open(o.send and 0x0E or 0x0D);
                if (o.items and not o.send) then
                    slot(1, 0, 4096, 12, 'Aldo', 7); slot(1, 2, 16465, 1, 'Bel', 7); slot(1, 3, 4112, 3, 'AH Bastok', 7);
                    slot(1, 5, 13014, 1, 'Moogle', 7);
                elseif (o.items) then
                    slot(2, 0, 4376, 3, 'Bel', 3); slot(2, 1, 4096, 12, 'Aldo', 1);
                end
                Po.sim = WIN;
                if (o.nat) then REG.nat = true; Nat.reset(); end
                if (o.theme) then require('xi_ui_float').cfg.theme = o.theme; end
            end,
            teardown = function ()
                REG.front, REG.classic = nil, nil;
                Mk.E.reset();
                Po.sim, Po.last, Po.foot = nil, nil, nil;
                if (o.nat) then REG.nat = nil; Nat.reset(); end
                if (o.theme) then require('xi_ui_float').cfg.theme = nil; end
            end };
    end
    add('post_recv', { items = true, rows = 4 });
    add('post_recv_native', { items = true, nat = true, rows = 4 });
    add('post_recv_empty', { rows = 0 });
    add('post_send', { items = true, send = true, rows = 2 });
    add('post_send_native', { items = true, send = true, nat = true, rows = 2 });
    for _, th in ipairs({ 'ffxi', 'light' }) do
        add('post_recv_' .. th, { items = true, rows = 4, theme = th });
        add('post_send_' .. th, { items = true, send = true, rows = 2, theme = th });
    end
    return list;
end
