--[[ xi_pg_check.lua (pg-world): the Check page in the one page frame (xi_ui_page): another player's gear and their bazaar.
Two tabs:
  Gear     the last check's equipment as a card, slot by slot in the game's own order (xi_ui_inspect: incoming 0x0C9,
           read only). "Check <name>" sends the game's own /check <t> for the player you target; the page shows its
           placeholder until the whole answer is in (both parts, never half), and if nothing reaches Full UI in
           xi_ui_inspect.WAIT seconds it says the game's own window has it (the host may not forward the packet).
  Bazaar   the bazaar you have open in the game (xi_ui_econ: incoming 0x105, read only), item, count, price. Buying
           stays in the game's bazaar window: nothing here buys, a row tap does nothing (no buy packet, ever).
Open with the Menu's Check tile. Back: the Menu. Close: shut. --]]
local K = require('xi_ui_ios');
local G = require('xi_ui_game');
local I = require('xi_ui_inspect');
local okE, E = pcall(require, 'xi_ui_econ');
if (not okE or type(E) ~= 'table') then E = nil; end
local C = K.C;

local P = { tab = 1, last = nil };
P.TABS = { 'Gear', 'Bazaar' };
I.G = I.G or G;
if (E and E.G == nil) then E.G = G; end

local function n_gil(v)
    local t = tostring(math.floor(tonumber(v) or 0));
    local k;
    repeat t, k = t:gsub('^(-?%d+)(%d%d%d)', '%1,%2'); until k == 0;
    return t .. ' g';
end

-- the player you could check now: { idx, name } or nil (a monster's /check is a chat line, not a card: not offered)
local function target_player()
    local idx = G.target();
    if ((idx or 0) <= 0) then return nil; end
    local e = G.entity(idx);
    if (e == nil or not (e.kind == 'pc' or e.kind == 'party' or e.kind == 'self')) then return nil; end
    return { idx = idx, name = e.name };
end

-------------------------------------------------------------------------------- Gear

local function gear_state(now)
    local c = I.check_ready(now);
    if (c) then return 'card', c; end
    if (I.asked and now - I.asked.at < I.WAIT) then return 'loading'; end
    if (I.asked) then return 'missed'; end
    if (I.check and not I.check.done) then return 'loading'; end
    return 'none';
end

local function check_row(tp)
    if (tp) then return { key = 'check', title = 'Check ' .. tp.name, sub = 'The game\'s own /check', icon = 'info', icon_bg = C.tint }; end
    return { title = 'Target a player to check them', title_col = C.label2, icon = 'target', icon_col = C.label3 };
end

local function gear_sections(ctx, now)
    local st, c = gear_state(now);
    local tp = target_player();
    if (st == 'card') then
        local rows = {};
        for _, slot in ipairs(I.ORDER) do
            local g = c.gear[slot];
            rows[#rows + 1] = { h = 38, title = g and g.name or 'Nothing', title_col = (not g) and C.label3 or nil, value = I.SLOTS[slot] };
        end
        local secs = { { header = (c.name or 'Checked player') .. '  ·  ' .. c.n .. ' of 16', rows = rows,
            footer = ('Checked %ds ago'):format(math.max(0, math.floor(now - (c.at or now)))) } };
        secs[#secs + 1] = { rows = { check_row(tp) } };
        return secs, 'card';
    end
    if (st == 'missed') then
        return { { header = 'No answer read', rows = {
            { title = 'The game\'s own check window', sub = 'Full UI did not read this check', icon = 'info', icon_col = C.label2 },
            check_row(tp) } } }, 'missed';
    end
    return { { rows = { check_row(tp) }, footer = 'Their gear shows here as a card.' } }, st;
end

-------------------------------------------------------------------------------- Bazaar

local function bazaar_state(now)
    local B = E and E.bazaar;
    if (B == nil or not B.open) then return 'none'; end
    if (#B.items == 0) then return (now - (B.at or 0) < 3) and 'loading' or 'bare'; end
    if (now - (B.at or 0) < 0.4) then return 'loading'; end   -- (the list still arriving: one 0x105 an item)
    return 'list';
end

local RESULT = { ok = 'Bought', sold_out = 'Sold out', error = 'The purchase failed' };

local function bazaar_sections(ctx, now)
    local st = bazaar_state(now);
    local B = E and E.bazaar;
    if (st == 'list') then
        local rows = {};
        for _, it in ipairs(B.items) do
            rows[#rows + 1] = { h = 50, title = it.name or ('Item ' .. tostring(it.id)), sub = 'x' .. tostring(it.count or 1),
                value = n_gil(it.price), value_col = C.label };
        end
        local who = B.owner or 'A player';
        local secs = { { header = who .. '\'s bazaar  ·  ' .. #rows .. ((#rows == 1) and ' item' or ' items'), rows = rows,
            footer = 'Buy in the game\'s bazaar window.' } };
        if (B.result and now - (B.result_at or 0) < 10) then
            secs[#secs + 1] = { rows = { { title = RESULT[B.result] or 'The game answered', title_col = (B.result == 'ok') and C.green or C.red,
                icon = (B.result == 'ok') and 'check' or 'xmark', icon_col = (B.result == 'ok') and C.green or C.red } } };
        end
        return secs, 'list';
    end
    if (st == 'bare') then
        return { { rows = { { title = 'Nothing for sale', title_col = C.label2, icon = 'bag', icon_col = C.label3 } } } }, 'bare';
    end
    return { { header = 'No bazaar open', rows = {
        { title = 'Open one in the game', sub = 'Target the player, then Bazaar', icon = 'bag', icon_col = C.label2 } },
        footer = 'Its list shows here.' } }, st;
end

-------------------------------------------------------------------------------- the page

local function sections(ctx, now)
    if (P.tab == 2) then return bazaar_sections(ctx, now); end
    return gear_sections(ctx, now);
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
    local now = G.now();
    local secs, st = sections(ctx, now);
    local spec = { id = 'check', title = 'Check', back = 'Menu', tabs = P.TABS, tab = P.tab, want_h = measure(secs) };
    if (st == 'loading') then spec.state = 'loading'; end   -- (never half the card: the frame's placeholder)
    return spec;
end
function P.want_h(ctx) return measure((sections(ctx, G.now()))); end

function P.draw(ctx, dl, pg)
    local now = G.now();
    local secs, st = sections(ctx, now);
    local z = K.zone('##pg_check_list', pg.x, pg.y, pg.w, pg.h);
    local r = K.list(dl, z, K.scroll('pg_check_' .. P.tab), pg.x, pg.y, pg.w, pg.h, secs, { top = -6 });
    P.last = { tab = P.tab, state = st, secs = secs };
    if (r and r.key == 'check') then
        local tp = target_player();
        if (tp) then I.ask(now, tp.name); G.cmd('/check <t>'); end
    end
end

function P.handle(ctx, pg)
    if (pg.close) then return 'close'; end
    if (pg.back) then return 'menu'; end
    if (pg.tab and pg.tab ~= P.tab) then P.tab = pg.tab; end
    return nil;
end

return P;
