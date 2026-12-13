-- xi_pg_social.lua (pg-social): the Friends page in the one frame (xi_ui_page), two tabs: Friends and Blacklist.
--   Friends: the game has no slash command for its friend list and its window is not on the host's open list, so the
--   page says where it is (the game's own Social menu) and shows no names it cannot read. Send a tell opens compose
--   with /t (the one typing path).
--   Blacklist: the game's own commands, /blacklist add <name> (compose prefilled: the name is typed there) and
--   /blacklist delete <name>, a removal armed first ("Tap again to remove <name>", 3 s), never by one tap.
--   The list itself: the incoming blacklist packet (0x041 from the server, read only; GUESS at its layout: 12 entries
--   of a 4-byte id and a 16-byte name from 0x04, the count at 0xF5). Shown only once a packet passed every check
--   (sizes, the count, every name letters only); else a placeholder, never half-read names.
local K = require('xi_ui_ios');
local G = require('xi_ui_game');
local C = K.C;

local P = { tab = 1, armed = nil, list = nil, sent = {} };
P.TABS = { 'Friends', 'Blacklist' };

local function valid_name(n) return type(n) == 'string' and #n >= 3 and #n <= 15 and n:match('^%a+$') ~= nil; end
P.valid_name = valid_name;

-- (GUESS) the server's blacklist packet: nil unless every check passes
function P.parse_blacklist(data)
    if (type(data) ~= 'string' or #data < 0xF6) then return nil; end
    local num = data:byte(0xF6);   -- (1-based: offset 0xF5)
    if (num == nil or num > 12) then return nil; end
    local out = {};
    for i = 0, num - 1 do
        local o = 0x04 + i * 20;
        local raw = data:sub(o + 5, o + 20);
        local name = raw:match('^([^%z]*)');
        if (not valid_name(name)) then return nil; end
        out[#out + 1] = name;
    end
    table.sort(out);
    return out;
end

function P.on_packet(dir, id, data)
    if (dir ~= 'in' or id ~= 0x041) then return; end
    local l = P.parse_blacklist(data);
    if (l) then P.list, P.sent = l, {}; if (P.flog) then P.flog('blacklist: ' .. #l .. ' read'); end end
end

local function friends_sections()
    return {
        { header = 'Friend list', rows = {
            { key = 'f_where', title = 'In the game\'s Social menu', sub = 'The game has no command for it', h = 52, icon = 'info', icon_bg = C.gray } },
          footer = 'This page cannot read the friend list.' },
        { rows = { { key = 'tell', title = 'Send a tell', icon = 'chat', icon_bg = C.purple } } } };
end

local function black_sections()
    local rows = {};
    if (P.list == nil) then
        rows[1] = { key = 'b_wait', title = 'Not read yet', sub = 'The game sends the list as you log in', h = 52, title_col = C.label2 };
    else
        for _, n in ipairs(P.list) do
            local armed = P.armed and P.armed.name == n and G.now() < P.armed.t;
            rows[#rows + 1] = { key = 'b:' .. n, name = n, title = armed and ('Tap again to remove ' .. n) or n,
                title_col = armed and C.red or nil, sub = P.sent[n], h = P.sent[n] and 52 or nil,
                icon = armed and 'xmark' or 'person', icon_bg = armed and C.red or C.gray };
        end
        if (#rows == 0) then rows[1] = { key = 'b_none', title = 'Nobody blacklisted', title_col = C.label2 }; end
    end
    return {
        { header = 'Blacklist', rows = rows, footer = (P.list and #P.list > 0) and 'Tap a name, then again, to remove it.' or nil },
        { rows = { { key = 'add', title = 'Add a name', sub = 'Opens the line with /blacklist add', h = 52, icon = 'plus', icon_bg = C.red } } } };
end

function P.sections() return (P.tab == 2) and black_sections() or friends_sections(); end

local function measure(secs)
    local total = 12;
    for _, s in ipairs(secs) do
        total = total + (s.header and 24 or 6) + (s.footer and 22 or 0);
        for _, r in ipairs(s.rows) do total = total + (r.h or K.T.row); end
    end
    return total;
end

function P.spec(ctx)
    return { title = 'Friends', back = 'Menu', tabs = P.TABS, tab = P.tab, want_h = measure(P.sections()) };
end
function P.want_h(ctx) return measure(P.sections()); end

function P.act(ctx, r)
    if (r == nil) then return; end
    if (r.key == 'tell' and ctx.compose) then ctx.compose('/t '); P.close = true;
    elseif (r.key == 'add' and ctx.compose) then ctx.compose('/blacklist add '); P.close = true;
    elseif (r.name and valid_name(r.name)) then
        if (P.armed and P.armed.name == r.name and G.now() < P.armed.t) then
            P.armed = nil;
            local cmd = '/blacklist delete ' .. r.name;
            if (P.flog) then P.flog('friends: ' .. cmd); end
            K.haptic('medium');
            G.cmd(cmd);
            P.sent[r.name] = 'Sent: remove';
        else
            P.armed = { name = r.name, t = G.now() + 3 };
            K.haptic('warning');
        end
    end
end

function P.draw(ctx, dl, pg)
    local z = K.zone('##pg_social_list', pg.x, pg.y, pg.w, pg.h);
    local r = K.list(dl, z, K.scroll('pg_social_' .. P.tab), pg.x, pg.y, pg.w, pg.h, P.sections(), { top = -6 });
    if (r) then P.act(ctx, r); end
end

function P.handle(ctx, pg)
    if (pg.tab and pg.tab ~= P.tab) then P.tab = pg.tab; P.armed = nil; end
    if (P.close or pg.close) then P.close = nil; P.armed = nil; return 'close'; end
    if (pg.back) then P.armed = nil; return 'menu'; end
    return nil;
end

return P;
