--[[ xi_ui_find.lua (fullui-tray): the search over the keyboard, as iOS's Spotlight.

Onzozo (r17h): tapping "Search actions" put "/fullui band" in the chat line; "warp" + Enter went out as /say and nothing
filtered. Now:
  * Find.start(ctx) opens iOS's own bar over the keyboard as a search field (xi_ui_compose kind 'act': its Send is handed
    back to Lua, never to the command queue, whatever it holds).
  * As it is typed (xi.ui.compose_text) the results live above the bar: your pages' slots first, then every spell,
    ability, weapon skill and pet command the job has, the usable items you carry (or wear), the game's everyday commands
    and Full UI's pages. Best first ("Top hit"); "cure 4" finds Cure IV.
  * A tap on a result runs it as the tray does (xi_ui_dock D.run: the target rules of xi_ui_actions, recast / TP / MP
    refused with the reason); Return runs the top hit. Then the bar goes away (xi.ui.compose_close).
  * Empty: what you ran from here last. Nothing typed here is ever sent as text.
Hosts: with compose_text the results follow each letter; without it (an older app) they come on Return and a tap runs
one; off iOS (the Mac's chat line) the query is the chat line after "/fullui act " (the addon blocks that command, so
Enter there runs the top hit too and nothing is said).

    Find.start(ctx)   Find.stop(why)   Find.submit(ctx, text)   Find.query_now()
    Find.results(ctx, q, max)  -> { { name, k, sub, run = f(), icon = { k, name } | glyph } ... }
    Find.draw(ctx, dl, env)    env = { W, H, M, top, bottom, hit(x, y, w, h), material(dl, x, y, w, h, r, a) }
--]]
local K = require('xi_ui_ios');
local G = require('xi_ui_game');
local P = require('xi_pages');
local Compose = require('xi_ui_compose');
local okart, Art = pcall(require, 'xi_ui_art');
if (not okart or type(Art) ~= 'table') then Art = nil; end
local C = K.C;

local Find = { open = false, q = '', at = 0, mode = nil, recent = {}, last_up = 0, shown = {} };
Find.MAX = 8;
Find.ROW = 48;

-- the game's everyday commands (the ones a player types; none that cannot be taken back at once)
Find.COMMANDS = {
    { 'Heal (rest)', '/heal' }, { 'Sit', '/sit' }, { 'Check', '/check <t>' }, { 'Follow', '/follow <t>' },
    { 'Assist', '/assist <t>' }, { 'Disengage', '/attack off' }, { 'Lock on', '/lockon' }, { 'Ranged attack', '/ra <t>' },
    { 'Dismount', '/dismount' }, { 'Release trusts', '/refa all' }, { 'Lockstyle on', '/lockstyle on' },
    { 'Mode: the Kraken UI menu (Touch, Touch Controller, Game)', '/ui menu' },   -- (Kraken UI: the one menu)
    { 'Recast times', '/recast' }, { 'Wave', '/wave' }, { 'Bow', '/bow' }, { 'Cheer', '/cheer' }, { 'Clock', '/clock' },
};

local function flog(s) if (xi and xi.log) then pcall(xi.log, '[fullui find] ' .. s); end end
local function D() local ok, Dk = pcall(require, 'xi_ui_dock'); return ok and Dk or nil; end
local function ui() return xi and xi.ui or nil; end
local function native_bar()
    local u = ui();
    if (not (u and u.native_compose)) then return false; end
    local ok, on = pcall(u.native_compose, true);
    return ok and on == true;
end

-------------------------------------------------------------------------------- opening and closing

function Find.start(ctx)
    Find.open, Find.q, Find.at, Find.sel, Find.bar_top = true, '', G.now(), nil, nil;
    Find.ctx = ctx;
    Find.cache = nil;
    local u = ui();
    local _, has_live = Compose.live(u);
    -- live: iOS's bar tells each letter; send: an older iOS app (the results on Return); line: no iOS bar (the Mac): the
    -- game's chat line holding "/fullui act " (a command the addon blocks), its text read back each frame
    Find.mode = Compose.ios_bar(u) and (has_live and 'live' or 'send') or 'line';
    Find.sent_q = nil;
    if (ctx and ctx.compose) then ctx.compose('/fullui act '); elseif (u) then Compose.open(u, '/fullui act ', G.now()); end
    flog('opened (' .. Find.mode .. ')');
    K.haptic('light');
end

function Find.stop(why)
    if (not Find.open) then return; end
    Find.open = false;
    Find.q = '';
    flog('closed: ' .. tostring(why));
    if (Find.mode == 'line') then   -- the chat line: emptied and shut, never left holding the query
        if (xi and xi.chat and xi.chat.set_input) then pcall(xi.chat.set_input, ''); end
        if (why ~= 'line closed' and xi and xi.ui and xi.ui.press) then pcall(xi.ui.press, 'escape'); end
    elseif (why ~= 'bar away') then
        Compose.close(ui());
    end
    if (Compose.field and Compose.field.kind == 'act') then Compose.field = nil; end
end

-- the query as it stands, and whether the bar (or line) is still up for it
function Find.query_now()
    if (Find.mode == 'live') then
        local t = Compose.live(ui());
        if (t == nil) then return nil, false; end
        return t, true;
    elseif (Find.mode == 'line') then
        if (not (xi and xi.chat and xi.chat.input)) then return Find.q, true; end
        local ok, text, open = pcall(xi.chat.input);
        local q = ok and type(text) == 'string' and text:match('^/fullui act%s?(.*)$') or nil;
        if (q == nil) then return nil, false; end
        return require('xi_text').game(q), open ~= false;   -- (r17m) the game's line is Shift-JIS: searched as UTF-8
    end
    return Find.q, native_bar();
end

-- each frame: the query followed, the search closed once its bar went away (after the bar had time to come up)
function Find.tick(ctx)
    if (not Find.open) then return; end
    Find.ctx = ctx;
    local q, up = Find.query_now();
    local now = G.now();
    if (up) then Find.last_up = now; end
    if (Find.mode ~= 'line') then Find.bar_top = Compose.bar_top(ui()); end
    if (q ~= nil and q ~= Find.q) then Find.q = q; Find.sel = nil; end
    if (Compose.field and Compose.field.kind ~= 'act' and now - Find.at > 0.2) then Find.open = false; flog('closed: another field took the bar'); return; end
    if (not up and now - Find.at > 1.2 and now - Find.last_up > 0.35) then
        Find.stop(Find.mode == 'line' and 'line closed' or 'bar away');
    end
end

-------------------------------------------------------------------------------- what is searched

local function key_of(k, name) return (k or '') .. ':' .. (name or ''); end

-- every entry, made once a second at most (a search is typed for a few seconds; the bags and recasts change slowly)
function Find.entries(ctx)
    local now = G.now();
    if (Find.cache and now - Find.cache.at < 1 and Find.cache.ctx == ctx) then return Find.cache.list; end
    local list, seen = {}, {};
    local Dk = D();
    local function add(e) local k = key_of(e.k, e.name); if (not seen[k]) then seen[k] = true; list[#list + 1] = e; end end
    -- 1 your pages' slots (a little ahead of the rest: you put them there)
    if (Dk and Dk.book) then
        local okb, book = pcall(Dk.book, ctx);
        for _, row in ipairs(okb and P.all_slots(book) or {}) do
            local f, pname = row[1], row[3];
            local sl = Dk.resolve(f);
            add({ k = sl.k, name = sl.name, slot = sl, line = f.line, rank = 6, sub = 'On ' .. pname });
        end
    end
    -- 2 every action of the job
    local okA, A = pcall(require, 'xi_ui_actions');
    if (okA and A) then
        local okS, sp = pcall(A.spells);
        local labels = {};
        for _, kd in ipairs(A.KINDS or {}) do labels[kd.id] = kd.label; end
        for kid, l in pairs(okS and sp or {}) do
            for _, s in ipairs(l) do add({ k = 'ma', name = s.name, slot = Dk and Dk.resolve({ k = 'ma', name = s.name }) or s, sub = labels[kid] or 'Magic' }); end
        end
        local okB, ab = pcall(A.abilities);
        if (okB and ab) then
            for _, grp in ipairs({ { 'ws', 'Weapon skill' }, { 'ja', 'Ability' }, { 'pet', 'Pet command' } }) do
                for _, a in ipairs(ab[grp[1]] or {}) do add({ k = grp[1], name = a.name, slot = Dk and Dk.resolve({ k = grp[1], name = a.name }) or a, sub = grp[2] }); end
            end
        end
    end
    -- 3 the items you can use: carried, or worn and used while worn
    if (G.bag_items) then
        local bags = { 0 };
        for _, b in ipairs(G.EQUIP_BAGS or {}) do if (b ~= 0) then bags[#bags + 1] = b; end end
        local count = {};
        for _, b in ipairs(bags) do
            local ok, l = pcall(G.bag_items, b);
            for _, e in ipairs(ok and l or {}) do
                if (G.use_command(e)) then count[e.name] = (count[e.name] or 0) + (e.count or 1); end
            end
        end
        for name, n in pairs(count) do add({ k = 'item', name = name, slot = { k = 'item', name = name, count = n }, sub = (n > 1) and ('Item \195\151' .. n) or 'Item' }); end
    end
    -- 4 the everyday commands, 5 Full UI's pages
    for _, c in ipairs(Find.COMMANDS) do add({ k = 'cmd', name = c[1], slot = { k = 'cmd', name = c[1], line = c[2] }, sub = c[2] }); end
    do   -- (Gear Builder tiles) the job's gear toggles and modes: "kraken", "spaekona" find them
        local okg, GB = pcall(require, 'xi_gb');
        local me = ctx and ctx.party and ctx.party[1];
        if (okg and type(GB) == 'table' and me and me.job and me.job ~= '' and GB.dir) then   -- (12-11l: every job, GB.gear_table)
            local oks, l = pcall(GB.gear_slots, me.job);
            for _, sl in ipairs(oks and l or {}) do add({ k = 'cmd', name = sl.name, slot = sl, sub = 'Gear: ' .. (sl.sec or 'mode') }); end
        end
    end
    do   -- (roe) Records of Eminence: the game's own window, through its menus ("roe", "eminence", "objectives")
        local okR, R = pcall(require, 'xi_ui_roe');
        if (okR and type(R) == 'table') then add({ k = 'roe', name = R.LABEL, also = table.concat(R.ALSO, ' '), sub = 'The game\'s menu: Quests' }); end
    end
    for name in pairs((ctx and ctx.pages) or {}) do
        if (name ~= 'Tray') then add({ k = 'page', name = name, page = name, sub = 'Open page' }); end
    end
    -- what you ran from here, a little ahead
    for _, e in ipairs(list) do local r = Find.recent_rank(e); if (r > 0) then e.rank = (e.rank or 0) + r; end end
    Find.cache = { at = now, list = list, ctx = ctx };
    return list;
end

function Find.recent_rank(e)
    for i, r in ipairs(Find.recent) do if (r == key_of(e.k, e.name)) then return math.max(1, 6 - i); end end
    return 0;
end

function Find.results(ctx, q, max)
    q = P.trim(q);
    if (q == '') then   -- empty: what you ran from here last
        local out = {};
        local all = Find.entries(ctx);
        for _, rk in ipairs(Find.recent) do
            for _, e in ipairs(all) do if (key_of(e.k, e.name) == rk) then out[#out + 1] = e; break; end end
            if (#out >= (max or Find.MAX)) then break; end
        end
        return out;
    end
    return P.search(Find.entries(ctx), q, max or Find.MAX);
end

-------------------------------------------------------------------------------- running one

-- -> true, or false and why (the result stays up with the reason)
function Find.run(ctx, e)
    if (e == nil) then return false, 'nothing found'; end
    local ok, why = true, nil;
    if (e.k == 'page') then
        if (ctx and ctx.pop_open) then ctx.pop_open(e.page); else ok, why = false, 'no pages here'; end
    elseif (e.k == 'roe') then
        local okR, R = pcall(require, 'xi_ui_roe');
        ok = okR and type(R) == 'table' and R.go(ctx) == true;   -- (roe2) our page while read, else the game's menus
        if (not ok) then why = 'the game\'s menu could not be driven here'; end
    else
        local Dk = D();
        if (Dk == nil or Dk.run == nil) then return false, 'the tray is not here'; end
        ok, why = Dk.run(ctx, e.slot or e);
    end
    flog(('run %s %s: %s'):format(tostring(e.k), tostring(e.name), ok and 'ok' or tostring(why)));
    if (ok) then
        local rk = key_of(e.k, e.name);
        for i = #Find.recent, 1, -1 do if (Find.recent[i] == rk) then table.remove(Find.recent, i); end end
        table.insert(Find.recent, 1, rk);
        while (#Find.recent > 8) do table.remove(Find.recent); end
        Find.cache = nil;
        Find.stop('ran ' .. tostring(e.name));
    else
        Find.why = { key = key_of(e.k, e.name), text = why, till = G.now() + 2.5 };
    end
    return ok, why;
end

-- Return (the bar's Send, the Mac's Enter): the top hit of the text sent
function Find.submit(ctx, text)
    text = tostring(text or ''):gsub('^/fullui%s+%a+%s?', '');   -- (a bar that showed the game's line: its command off)
    if (not Find.open) then Find.open = true; Find.at = G.now(); Find.mode = Find.mode or 'send'; end
    Find.q = text;
    local res = Find.results(ctx, Find.q, 1);
    if (#res == 0) then
        Find.why = { key = '', text = 'No match for "' .. P.trim(Find.q) .. '"', till = G.now() + 2.5 };
        K.haptic('warning');
        return false;
    end
    if (Find.mode == 'send') then   -- (an app without live text: Return shows them; the next tap runs one)
        if (Find.sent_q ~= Find.q) then Find.sent_q = Find.q; return true; end
    end
    return Find.run(ctx, res[1]);
end

-------------------------------------------------------------------------------- drawing

local function status_of(e, Dk, me)
    if (e.k == 'page' or e.k == 'cmd' or e.k == 'roe' or Dk == nil or e.slot == nil) then return nil; end
    local why, col = Dk.not_ready(e.slot, me.tp or 0, me.mp or 0);
    if (why) then return why, col; end
    if (e.k == 'ma' and (e.slot.mp or 0) > 0) then return 'MP ' .. e.slot.mp, C.label3; end
    return nil;
end

function Find.draw(ctx, dl, env)
    if (not Find.open) then return; end
    Find.tick(ctx);
    if (not Find.open) then return; end
    local Dk = D();
    local me = ctx.party and ctx.party[1] or {};
    local res = Find.results(ctx, Find.q, Find.MAX);
    local W, M = env.W, env.M or 8;
    local land = W > env.H;
    local w = math.min(W - 2 * M, land and 520 or 600);
    local x = math.floor((W - w) * 0.5);
    local room = env.bottom - env.top - 8;
    local rows = math.max(1, math.min(#res, Find.MAX, math.floor((room - 34) / Find.ROW)));
    local empty = (#res == 0);
    local h = 34 + (empty and 52 or rows * Find.ROW) + 6;
    if (h > room) then h = room; end
    local y = env.bottom - h;
    env.hit(x, y, w, h);
    env.material(dl, x, y, w, h, 18, 246);
    Find.rect = { x, y, w, h };
    -- the heading: what this is, and a way out that is not the keyboard's
    local q = P.trim(Find.q);
    K.text(dl, x + 16, y + 11, 12, C.label2, (q == '') and 'RECENT' or ((Find.mode == 'send' and Find.sent_q ~= Find.q) and 'RETURN TO SEARCH' or 'TOP HITS'), 'semibold');
    local z = K.zone('##fu_find', x, y, w, h);
    K.text_r(dl, x + w - 16, y + 11, 12, C.tint, 'Cancel', 'semibold');
    if (K.hit(z, 'tap', x + w - 80, y, 80, 32)) then Find.stop('cancel'); return; end
    if (empty) then
        local msg = (q == '') and 'Type a spell, an ability, an item or a command' or ('No match for "' .. K.fit(q, 13, w - 140) .. '"');
        K.text_c(dl, x, y + 34 + 16, w, 13, C.label3, msg, 'semibold');
        return;
    end
    local why = Find.why and G.now() < Find.why.till and Find.why or nil;
    local ry = y + 34;
    for i = 1, rows do
        local e = res[i];
        local top = (i == 1 and q ~= '');
        if (top) then K.rect(dl, x + 6, ry, w - 12, Find.ROW, K.fade(C.tint, 0.16), 12); end
        local down = K.hit(z, 'press', x, ry, w, Find.ROW);
        if (down) then K.rect(dl, x + 6, ry, w - 12, Find.ROW, C.fill, 12); end
        local cx, cy, r = x + 30, ry + Find.ROW * 0.5, 15;
        if (e.k == 'page') then K.circle(dl, cx, cy, r, C.fill_b); K.glyph(dl, 'book', cx, cy, r * 1.1, C.label, 1.6);
        elseif (e.k == 'roe') then K.circle(dl, cx, cy, r, C.fill_b); K.glyph(dl, 'trophy', cx, cy, r * 1.1, C.yellow, 1.6);
        elseif (Art) then Art.disc(dl, e.k, e.name, cx, cy, r, false);
        else K.circle(dl, cx, cy, r, C.elevated); end
        local tx = x + 54;
        local st, scol = status_of(e, Dk, me);
        if (why and why.key == key_of(e.k, e.name)) then st, scol = why.text, C.orange; end
        local rw = st and math.min(150, K.tw(st, 12, 'semibold') + 8) or 0;
        local tw = w - (tx - x) - 16 - rw - (top and 54 or 0);
        K.text(dl, tx, ry + 7, 15, C.label, K.fit(e.name or '?', 15, tw, 'semibold'), 'semibold');
        K.text(dl, tx, ry + 27, 12, C.label2, K.fit(e.sub or '', 12, tw));
        local rx = x + w - 16;
        if (top) then   -- Return runs it
            K.rect(dl, rx - 46, cy - 11, 46, 22, C.fill, 6);
            K.text_c(dl, rx - 46, K.vc(cy - 11, 22, 11), 46, 11, C.label2, 'return', 'semibold');
            rx = rx - 54;
        end
        if (st) then K.text_r(dl, rx, K.vc(ry, Find.ROW, 12), 12, scol or C.label3, K.fit(st, 12, 150, 'semibold'), 'semibold'); end
        if (i < rows) then K.hairline(dl, tx, ry + Find.ROW, x + w - 12); end
        if (K.hit(z, 'tap', x, ry, w, Find.ROW)) then Find.run(ctx, e); return; end
        ry = ry + Find.ROW;
    end
end

return Find;
