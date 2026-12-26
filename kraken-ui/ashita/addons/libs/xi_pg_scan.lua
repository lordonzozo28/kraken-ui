--[[ xi_pg_scan.lua (pg-world): the Wide Scan page in the one page frame (xi_ui_page).
  The list   the last Wide Scan the game ran (xi_ui_inspect: incoming 0x0F4 entries, 0x0F6 start / end; read only),
             nearest first, filtered by the tabs All | Monsters | Others. While a scan is still arriving the frame's
             placeholder shows (never half a list). Distance: the live entity's own when it is loaded (exact), else the
             scan's offset (marked "~").
  A row      selects it: Target (only while it is loaded and within 50 yalms: the game's own targeting), and Track,
             which hands over to the game's own map window (map0, one the host opens) with the pad's Up / Down / OK /
             Back: the game's Wide Scan list there has Track. No tracking packet is built or sent.
  Map options  markers and the map's own toggles stay the game's (their state is not readable from Lua): the row opens
             the same game map window.
  Nothing scanned yet: the way to run one (the game's map, Wide Scan) and the same button. --]]
local K = require('xi_ui_ios');
local G = require('xi_ui_game');
local I = require('xi_ui_inspect');
local C = K.C;

local P = { tab = 1, sel = nil, last = nil };
P.TABS = { 'All', 'Monsters', 'Others' };
local KIND = { nil, 'mob', 'other' };
local KIND_NAME = { mob = 'Monster', npc = 'NPC', pc = 'Player' };
I.G = I.G or G;

local function open_map(ctx)
    -- the game's own map window as it is (own: Full UI's Back over it, the pad's cluster to drive it); a name the host opens
    if (ctx and ctx.open_menu) then ctx.open_menu('map0', 'Map', true); return true; end
    return false;
end

local function find(rows, idx)
    for _, r in ipairs(rows or {}) do if (r.idx == idx) then return r; end end
    return nil;
end

local function yalms(r) return (r.approx and '~' or '') .. tostring(math.floor(r.dist + 0.5)) .. ' y'; end

local function sections(ctx, now)
    local st = I.scan_state(now);
    if (st == 'scanning') then return {}, 'loading'; end
    local map_row = { key = 'map', title = 'Map options and markers', sub = 'In the game\'s map', icon = 'map', icon_bg = C.green, chevron = true };
    local rows = I.scan_rows(KIND[P.tab], now);
    if (rows == nil) then
        return { { header = 'No scan yet', rows = { { title = 'Run Wide Scan in the game', sub = 'Map, then Wide Scan', icon = 'target', icon_col = C.label2 } },
            footer = 'The results list here, nearest first.' }, { rows = { map_row } } }, 'none';
    end
    local secs = {};
    local sel = P.sel and find(rows, P.sel) or nil;
    if (P.sel and sel == nil) then P.sel = nil; end
    if (sel) then
        local acts = {};
        if (sel.near) then acts[#acts + 1] = { key = 'target', title = 'Target ' .. sel.name, icon = 'target', icon_bg = C.tint }; end
        acts[#acts + 1] = { key = 'track', title = 'Track in the game', sub = 'Map, Wide Scan, ' .. sel.name .. ', Track', icon = 'map', icon_bg = C.red, chevron = true };
        secs[#secs + 1] = { header = sel.name, rows = acts };
    end
    local list = {};
    for _, r in ipairs(rows) do
        local sub = (KIND_NAME[r.kind] or '') .. (((r.lvl or 0) > 0) and ('  ·  Lv ' .. r.lvl) or '');
        list[#list + 1] = { key = 'row:' .. r.idx, row = r, h = 50, title = r.name, sub = sub, value = yalms(r), check = (sel == r) or nil,
            icon = (r.kind == 'mob') and 'target' or 'person', icon_col = (r.kind == 'mob') and C.red or C.green };
    end
    if (#list == 0) then list[1] = { title = 'None of these in the scan', title_col = C.label2 }; end
    local n = #list;
    secs[#secs + 1] = { header = ((#rows == 0) and 'Nothing' or (#rows .. ' found')) .. '  ·  nearest first', rows = list,
        footer = ('Scanned %ds ago'):format(math.max(0, math.floor(now - (I.scan.at or now)))) };
    secs[#secs + 1] = { rows = { map_row } };
    return secs, 'list', n;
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
    local secs, st = sections(ctx, G.now());
    local spec = { id = 'scan', title = 'Wide Scan', back = 'Menu', tabs = P.TABS, tab = P.tab, want_h = measure(secs) };
    if (st == 'loading') then spec.state = 'loading'; end
    return spec;
end
function P.want_h(ctx) return measure((sections(ctx, G.now()))); end

function P.draw(ctx, dl, pg)
    local now = G.now();
    local secs, st = sections(ctx, now);
    local z = K.zone('##pg_scan_list', pg.x, pg.y, pg.w, pg.h);
    local r = K.list(dl, z, K.scroll('pg_scan_' .. P.tab), pg.x, pg.y, pg.w, pg.h, secs, { top = -6 });
    P.last = { tab = P.tab, state = st, secs = secs };
    if (r == nil) then return; end
    if (r.row) then P.sel = (P.sel ~= r.row.idx) and r.row.idx or nil; K.scroll_reset('pg_scan_' .. P.tab); return; end
    if (r.key == 'target') then
        local sel = P.sel and find(I.scan_rows(KIND[P.tab], now), P.sel);
        if (sel and sel.near) then G.set_target(sel.idx); P.close = true; end
    elseif (r.key == 'track' or r.key == 'map') then
        if (open_map(ctx)) then P.close = true; end
    end
end

function P.handle(ctx, pg)
    if (P.close or pg.close) then P.close = nil; P.sel = nil; return 'close'; end
    if (pg.back) then
        if (P.sel) then P.sel = nil; return nil; end
        return 'menu';
    end
    if (pg.tab and pg.tab ~= P.tab) then P.tab = pg.tab; P.sel = nil; end
    return nil;
end

return P;
