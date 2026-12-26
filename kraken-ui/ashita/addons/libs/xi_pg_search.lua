-- xi_pg_search.lua (pg-social): the Search page in the one frame (xi_ui_page).
--   The game's player search is the real /sea command, built from picked filters (area: this one or all; a job; a
--   level range), never from a field: the filters are taps, and "Type a search" hands /sea to xi_ui_compose (the one
--   typing path). The search's RESULTS are not read: the client gets them from the search server and no data we can
--   confirm exposes the list, so the page says where they are (the game's log) and shows no invented rows. The game's
--   own search window is not on the host's open list, so it is never opened from here.
--   Players nearby: the PCs in the entity table (xi_ui_game.radar, the Map page's data), a tap each: Send a tell
--   (compose prefilled /t Name), Invite (/pcmd add Name), Check (target, then /check <t>; only while in range).
local K = require('xi_ui_ios');
local G = require('xi_ui_game');
local C = K.C;

local P = { view = nil, area = 'here', job = nil, lv = 1, sent = nil, check = nil };
local LEVELS = { { 'Any level', nil }, { '1-29', '1-29' }, { '30-49', '30-49' }, { '50-74', '50-74' }, { '75-98', '75-98' }, { '99', '99-99' } };
P.LEVELS = LEVELS;

-- a player's name as the game spells them (letters only, 3 to 15): nothing else is ever put in a command
local function valid_name(n) return type(n) == 'string' and #n >= 3 and #n <= 15 and n:match('^%a+$') ~= nil; end
P.valid_name = valid_name;

-- the /sea line from the filters
function P.command()
    local parts = { '/sea' };
    if (P.area == 'all') then parts[#parts + 1] = 'all'; end
    if (P.job) then parts[#parts + 1] = P.job; end
    local lv = LEVELS[P.lv] and LEVELS[P.lv][2];
    if (lv) then parts[#parts + 1] = lv; end
    return table.concat(parts, ' ');
end

-- the PCs around (not the party), nearest first; {} without the game
function P.nearby()
    local ok, r = pcall(G.radar, 50);
    local out = {};
    if (not ok or type(r) ~= 'table' or type(r.list) ~= 'table') then return out; end
    for _, e in ipairs(r.list) do
        if (e.kind == 'pc' and valid_name(e.name)) then out[#out + 1] = e; end
    end
    return out;
end
local function find_near(name) for _, e in ipairs(P.nearby()) do if (e.name == name) then return e; end end return nil; end

local function main_sections(ctx)
    local secs = {};
    local lv = LEVELS[P.lv] or LEVELS[1];
    secs[1] = { header = 'Search', rows = {
        { key = 'area', title = 'Area', value = (P.area == 'all') and 'All areas' or 'This area', icon = 'globe', icon_bg = C.teal },
        { key = 'job', title = 'Job', value = P.job or 'Any job', icon = 'person', icon_bg = C.indigo, chevron = true },
        { key = 'level', title = 'Level', value = lv[1], icon = 'flag', icon_bg = C.orange, chevron = true },
        { key = 'go', title = 'Search', title_col = C.tint, icon = 'search', icon_bg = C.tint },
        { key = 'type', title = 'Type a search', sub = 'Opens the line with /sea', h = 52, icon = 'chat', icon_bg = C.gray } },
        footer = 'Sends ' .. P.command() };
    if (P.sent) then
        secs[#secs + 1] = { header = 'Results', rows = { { key = 'res', title = 'In the game\'s log', sub = P.sent, h = 52, icon = 'info', icon_bg = C.gray } },
            footer = 'This page cannot read the search list.' };
    end
    local near = {};
    for _, e in ipairs(P.nearby()) do
        near[#near + 1] = { key = 'pc:' .. e.name, pc = e.name, title = e.name, value = ('%d y'):format(math.floor((e.dist or 0) + 0.5)),
            icon = 'person', icon_bg = C.green, chevron = true };
    end
    if (#near == 0) then near[1] = { title = 'Nobody in range', title_col = C.label2 }; end
    secs[#secs + 1] = { header = 'Players nearby', rows = near };
    return secs;
end

local function job_sections()
    local rows = { { key = 'job:', title = 'Any job', check = (P.job == nil) } };
    for _, j in ipairs(G.JOBS or {}) do rows[#rows + 1] = { key = 'job:' .. j, job = j, title = j, check = (P.job == j) }; end
    return { { header = 'Job', rows = rows } };
end

local function level_sections()
    local rows = {};
    for i, l in ipairs(LEVELS) do rows[#rows + 1] = { key = 'lv:' .. i, lv = i, title = l[1], check = (P.lv == i) }; end
    return { { header = 'Level', rows = rows } };
end

local function person_sections(name)
    local e = find_near(name);
    local rows = {
        { key = 'tell', title = 'Send a tell', icon = 'chat', icon_bg = C.purple },
        { key = 'invite', title = 'Invite to the party', icon = 'people', icon_bg = C.green } };
    if (e and (e.idx or 0) > 0) then rows[#rows + 1] = { key = 'check', title = 'Check', icon = 'search', icon_bg = C.indigo }; end
    return { { rows = rows, footer = (e == nil) and 'Out of range: no Check' or nil } };
end

local function sections(ctx)
    if (P.view == 'job') then return job_sections(); end
    if (P.view == 'level') then return level_sections(); end
    if (P.view and P.view:find('^pc:')) then return person_sections(P.view:sub(4)); end
    return main_sections(ctx);
end
P.sections = sections;

local function measure(secs)
    local total = 12;
    for _, s in ipairs(secs) do
        total = total + (s.header and 24 or 6) + (s.footer and 22 or 0);
        for _, r in ipairs(s.rows) do total = total + (r.h or K.T.row); end
    end
    return total;
end

function P.spec(ctx)
    -- a page opened afresh starts at its main list (not on the last person / picker from before)
    if (P.seen_frame and (K.frame_no or 0) - P.seen_frame > 2) then P.view = nil; end
    P.seen_frame = K.frame_no or 0;
    local title, back = 'Search', 'Menu';
    if (P.view == 'job') then title, back = 'Job', 'Search';
    elseif (P.view == 'level') then title, back = 'Level', 'Search';
    elseif (P.view and P.view:find('^pc:')) then title, back = P.view:sub(4), 'Search'; end
    return { title = title, back = back, want_h = measure(sections(ctx)) };
end
function P.want_h(ctx) return measure(sections(ctx)); end

local function run(cmd)
    if (P.flog) then P.flog('search: ' .. cmd); end
    K.haptic('medium');
    G.cmd(cmd);
end
P.run = run;

-- a tap on a row (the tests call it too)
function P.act(ctx, r)
    if (r == nil) then return; end
    if (P.view == 'job') then if (r.key and r.key:find('^job:')) then P.job = r.job; P.view = nil; end return; end
    if (P.view == 'level') then if (r.lv) then P.lv = r.lv; P.view = nil; end return; end
    if (P.view and P.view:find('^pc:')) then
        local name = P.view:sub(4);
        if (not valid_name(name)) then P.view = nil; return; end
        if (r.key == 'tell' and ctx.compose) then ctx.compose('/t ' .. name .. ' '); P.close = true;
        elseif (r.key == 'invite') then run('/pcmd add ' .. name); P.view = nil;
        elseif (r.key == 'check') then
            local e = find_near(name);
            if (e and (e.idx or 0) > 0) then G.set_target(e.idx); P.check = { idx = e.idx, t = G.now() }; end
            P.view = nil;
        end
        return;
    end
    if (r.key == 'area') then P.area = (P.area == 'all') and 'here' or 'all';
    elseif (r.key == 'job') then P.view = 'job'; K.scroll_reset('pg_search_sub');
    elseif (r.key == 'level') then P.view = 'level'; K.scroll_reset('pg_search_sub');
    elseif (r.key == 'go') then local c = P.command(); run(c); P.sent = c;
    elseif (r.key == 'type' and ctx.compose) then ctx.compose('/sea '); P.close = true;
    elseif (r.pc) then P.view = 'pc:' .. r.pc; K.scroll_reset('pg_search_sub'); end
end

-- (Check) the target first, then /check <t> once the game has it (a frame later; 2 s at most, else nothing)
function P.tick()
    local c = P.check;
    if (c == nil) then return; end
    local ok, t = pcall(G.target);
    if (ok and t == c.idx) then P.check = nil; run('/check <t>');
    elseif (G.now() - c.t > 2) then P.check = nil; end
end

function P.draw(ctx, dl, pg)
    P.tick();
    local z = K.zone('##pg_search_list', pg.x, pg.y, pg.w, pg.h);
    local secs = sections(ctx);
    local r = K.list(dl, z, K.scroll(P.view and 'pg_search_sub' or 'pg_search'), pg.x, pg.y, pg.w, pg.h, secs, { top = -6 });
    if (r) then P.act(ctx, r); end
end

function P.handle(ctx, pg)
    if (P.close or pg.close) then P.close = nil; P.view = nil; return 'close'; end
    if (pg.back) then
        if (P.view) then P.view = nil; return nil; end
        return 'menu';
    end
    return nil;
end

return P;
