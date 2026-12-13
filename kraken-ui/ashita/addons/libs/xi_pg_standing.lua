--[[ xi_pg_standing.lua (pg-status): the Standing page - five read-only status cards, one page: Records of Eminence,
Unity, Campaign, Besieged, Conquest. It sits in the one page frame (xi_ui_page): this module gives the frame its spec
and draws the body, nothing else (no title bar, no close of its own).

    local St = require('xi_pg_standing')
    local spec = St.spec(ctx)                 -- title 'Standing', back 'Menu', actions, want_h
    local pg = Page.begin(dl, env, spec)
    if (pg.ready) then St.draw(ctx, dl, pg); end
    Page.finish(dl, pg)
    local go = St.handle(ctx, pg)             -- nil: stay; 'menu': back to the Menu; 'close': the page shut

  WHAT IS READ (read only; nothing here builds or sends a packet):
    the Currencies reply the server sends when the GAME's own Currencies window opens (0x113, already kept by the
    Progress page's reader, xi_pg_progress_data: the same module, so no second reader): Sparks of Eminence, Unity
    Accolades, Allied Notes, Imperial Standing, Conquest Points (the player's nation's, or all three);
    the player's nation and rank (AshitaCore player GetNation / GetRank, through xi_ui_game's G.player).
  WHAT IS NOT READ (placeholders, never a number of ours): the Records of Eminence objectives and their progress
    (0x111 / 0x112, not parsed), the Unity leader and ranking, the Campaign front, Al Zahbi's Besieged state, the
    regions' Conquest standings (0x05E, not parsed). Each card says where the game shows it.
  INTERACTIVE: only the game's own windows on the host's whitelist, through ctx.open_game (Menu.open_game ->
    ctx.open_menu): Region Info ('region') and, while nothing is read, Currencies ('currency'). A row tap opens nothing
    else. No new packet is asked for: a page that would need one says so in its hand-off. --]]
local K = require('xi_ui_ios');
local okD, D = pcall(require, 'xi_pg_progress_data');
if (not okD or type(D) ~= 'table') then D = nil; end
local okG, G = pcall(require, 'xi_ui_game');
if (not okG or type(G) ~= 'table') then G = nil; end

local S = { flog = nil, last = nil };
S.NOT_READ = 'Not read';

local NATION_CP = { ["San d'Oria"] = 'Conquest Points (San d\'Oria)', Bastok = 'Conquest Points (Bastok)', Windurst = 'Conquest Points (Windurst)' };

-- the Currencies page 1 values by label, or nil while the game's window has not been opened since login
function S.values()
    if (D == nil) then return nil; end
    local ok, secs = pcall(D.currencies, 1);
    if (not ok or type(secs) ~= 'table') then return nil; end
    local v = {};
    for _, s in ipairs(secs) do for _, r in ipairs(s.rows or {}) do v[r.label] = r.value; end end
    return v;
end

function S.player()
    if (G == nil or type(G.player) ~= 'function') then return nil; end
    local ok, p = pcall(G.player);
    if (not ok or type(p) ~= 'table') then return nil; end
    return p;
end

-- the cards as list sections (pure: the check feeds it). v: S.values() or nil; p: S.player() or nil
function S.cards(v, p)
    local C = K.C;
    local function num(label)
        if (v == nil or type(v[label]) ~= 'number') then return S.NOT_READ, C.label3; end
        return (D and D.commas or tostring)(v[label]), (v[label] == 0) and C.label3 or C.label;
    end
    local function row(title, label, icon, col)
        local val, vc = num(label);
        return { title = title, value = val, value_col = vc, icon = icon, icon_col = col };
    end
    local function later(title, where)   -- (not read: where the game shows it, never a number)
        return { title = title, value = where, value_col = C.label3, icon = 'info', icon_col = C.gray };
    end
    local nation = p and p.nation ~= '' and p.nation or nil;
    local rank = p and tonumber(p.rank) or nil;
    if (rank and rank <= 0) then rank = nil; end

    local secs = {};
    secs[#secs + 1] = { header = 'Records of Eminence', rows = {
        row('Sparks of Eminence', 'Sparks of Eminence', 'star', C.yellow),
        later('Objectives', 'In the game'),
    }, footer = 'Objectives: the game\'s own Records of Eminence.' };
    secs[#secs + 1] = { header = 'Unity', rows = {
        row('Unity Accolades', 'Unity Accolades', 'people', C.purple),
        later('Leader and ranking', 'In the game'),
    } };
    secs[#secs + 1] = { header = 'Campaign', rows = {
        row('Allied Notes', 'Allied Notes', 'flag', C.orange),
        later('The front', 'In the game'),
    } };
    secs[#secs + 1] = { header = 'Besieged', rows = {
        row('Imperial Standing', 'Imperial Standing', 'shield', C.teal),
        later('Al Zahbi', 'In the game'),
    } };
    local cq = {};
    cq[#cq + 1] = { title = 'Nation', value = nation or S.NOT_READ, value_col = nation and C.label or C.label3, icon = 'globe', icon_col = C.tint };
    cq[#cq + 1] = { title = 'Rank', value = rank and tostring(rank) or S.NOT_READ, value_col = rank and C.label or C.label3, icon = 'trophy', icon_col = C.yellow };
    if (nation and NATION_CP[nation]) then
        cq[#cq + 1] = row('Conquest Points', NATION_CP[nation]);
    else   -- (the nation not read: all three, each named, none guessed as "yours")
        for _, n in ipairs({ "San d'Oria", 'Bastok', 'Windurst' }) do cq[#cq + 1] = row('Conquest Points (' .. n .. ')', NATION_CP[n]); end
    end
    cq[#cq + 1] = { key = 'region', title = 'Region control', value = 'Region Info', value_col = C.tint, chevron = true, open = 'region', icon = 'map', icon_col = C.green };
    secs[#secs + 1] = { header = 'Conquest', rows = cq };
    return secs;
end

function S.build(ctx)
    local v = S.values();
    local b = { read = v ~= nil, secs = S.cards(v, S.player()) };
    S.built = b;
    if (not b.read and S.flog) then
        if (not S.said_unread) then S.said_unread = true; pcall(S.flog, 'standing: currencies (0x113) not read yet: values shown as Not read'); end
    end
    return b;
end

local function list_h(secs)
    local total = -6 + 12;
    for _, sec in ipairs(secs) do
        total = total + (sec.header and 24 or 6) + (sec.footer and 22 or 0);
        for _, row in ipairs(sec.rows) do total = total + (row.h or (K.T and K.T.row) or 44); end
    end
    return total;
end

function S.want_h(ctx, w)
    local b = S.build(ctx);
    return list_h(b.secs) + 4 + (b.read and 0 or 24);
end

function S.spec(ctx)
    local b = S.build(ctx);
    local spec = { id = 'standing', title = 'Standing', back = 'Menu' };
    if (ctx and type(ctx.open_game) == 'function') then
        spec.actions = { { key = 'region', label = 'Region Info', style = 'gray' } };
        if (not b.read) then table.insert(spec.actions, 1, { key = 'currency', label = 'Read values', style = 'gray' }); end
    end
    spec.want_h = S.want_h(ctx, ctx and ctx.page_w);
    return spec;
end

function S.draw(ctx, dl, pg)
    ctx = ctx or {};
    local C, T = K.C, K.T;
    local b = S.built or S.build(ctx);
    local y = pg.y;
    if (not b.read) then
        K.text(dl, pg.x + 22, y + 4, T.footnote, C.label2, K.fit('Values come from the game\'s Currencies window.', T.footnote, pg.w - 44));
        y = y + 24;
    end
    local h = pg.y + pg.h - y;
    local z = K.zone('##pgs_list', pg.x, y, pg.w, h);
    local row = K.list(dl, z, K.scroll('pgs_list'), pg.x, y, pg.w, h, b.secs, { top = -6 });
    local n = 0;
    for _, s in ipairs(b.secs) do n = n + #s.rows; end
    S.last = { rows = n, read = b.read, secs = b.secs, list = { x = pg.x, y = y, w = pg.w, h = h } };
    if (row and row.open) then S.want_open = row.open; end   -- (opened in handle, after the frame's catch-all)
end

local function open(ctx, what)
    if (type(ctx.open_game) ~= 'function') then return; end
    if (what == 'currency') then ctx.open_game('currencies', 1); elseif (what == 'region') then ctx.open_game('region'); end
end

-- after Page.finish: the frame's Back / Close / action. Returns nil (stay), 'menu' or 'close'.
function S.handle(ctx, pg)
    ctx = ctx or {};
    local want = S.want_open;
    S.want_open = nil;
    if (pg.back) then return 'menu'; end
    if (pg.close) then return 'close'; end
    if (pg.action == 'region' or pg.action == 'currency') then want = pg.action; end
    if (want) then open(ctx, want); end
    return nil;
end

function S.reset()
    S.built, S.last, S.want_open, S.said_unread = nil, nil, nil, nil;
    K.scroll_reset('pgs_list');
end

return S;
