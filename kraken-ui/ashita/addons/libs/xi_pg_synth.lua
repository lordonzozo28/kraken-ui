--[[ xi_pg_synth.lua (pg-world): the Synthesis launcher in the one page frame (xi_ui_page). Not a synthesis window: the
crystal and the ingredients are picked in the game's own window (picking them here would need the game driven or a
synthesis packet; neither is done). The page says so in one line, lists the crystals you carry (read only, the bags'
own data), and its one button opens the game's own path to it: the game's Items window as it is (ctx.open_menu('inventor',
..., own)), then a crystal, then Use. That window is never opened cold (it faults the game): the button is there only
while the menu driver is on (ctx.Drive.enabled: it gets there as a player does, Main Menu then Items); off, a row says
how to turn it on. No tap uses or spends anything. --]]
local K = require('xi_ui_ios');
local G = require('xi_ui_game');
local C = K.C;

local P = { last = nil };
P.LINE = 'Pick a crystal in the game\'s Items, then Use.';

-- the crystals in the inventory: { { id, name, count } }, the game's element order, one row a kind
function P.crystals()
    local ok, items = pcall(G.bag_items, 0);
    if (not ok or type(items) ~= 'table') then return nil; end
    local by, out = {}, {};
    for _, it in ipairs(items) do
        if (it.kind == 'crystal' and (it.id or 0) > 0) then
            local r = by[it.id];
            if (r == nil) then r = { id = it.id, name = it.name, count = 0 }; by[it.id] = r; out[#out + 1] = r; end
            r.count = r.count + (it.count or 0);
        end
    end
    table.sort(out, function (a, b) return a.id < b.id; end);
    return out;
end

local function drives(ctx) return ctx ~= nil and ctx.open_menu ~= nil and ctx.Drive ~= nil and ctx.Drive.enabled == true; end
P.drives = drives;

local function sections(ctx)
    local secs = { { rows = { { title = P.LINE, title_col = C.label2, icon = 'hammer', icon_bg = C.indigo } } } };
    if (not drives(ctx)) then
        secs[1].rows[2] = { title = 'Open Items from the game\'s menu', sub = 'Or type /fullui drive on', icon = 'bag', icon_col = C.label2 };
    end
    local cr = P.crystals();
    local rows = {};
    for _, c in ipairs(cr or {}) do rows[#rows + 1] = { title = c.name, value = 'x' .. tostring(c.count), icon = 'sparkle', icon_col = C.tint }; end
    if (cr == nil) then rows[1] = { title = 'Your bags are not read yet', title_col = C.label2 };
    elseif (#rows == 0) then rows[1] = { title = 'No crystals in your inventory', title_col = C.label2 }; end
    secs[#secs + 1] = { header = 'Your crystals', rows = rows };
    return secs;
end

local function measure(secs)
    local total = 12;
    for _, s in ipairs(secs) do
        total = total + (s.header and 24 or 6) + (s.footer and 22 or 0);
        for _, r in ipairs(s.rows) do total = total + (r.h or K.T.row); end
    end
    return total;
end

function P.spec(ctx)
    local spec = { id = 'synth', title = 'Synthesis', back = 'Menu', want_h = measure(sections(ctx)) };
    if (drives(ctx)) then spec.actions = { { key = 'items', label = 'Open Items in the game', style = 'filled' } }; end
    return spec;
end
function P.want_h(ctx) return measure(sections(ctx)); end

function P.draw(ctx, dl, pg)
    local secs = sections(ctx);
    local z = K.zone('##pg_synth_list', pg.x, pg.y, pg.w, pg.h);
    K.list(dl, z, K.scroll('pg_synth'), pg.x, pg.y, pg.w, pg.h, secs, { top = -6 });
    P.last = { secs = secs };
end

function P.handle(ctx, pg)
    if (pg.close) then return 'close'; end
    if (pg.back) then return 'menu'; end
    if (pg.action == 'items' and drives(ctx)) then ctx.open_menu('inventor', 'Items', true); return 'close'; end
    return nil;
end

return P;
