--[[ xi_pg_content.lua (fullui-sortie): the content page and the content capsule - one page for any content module of
the content layer (xi_content), Sortie first. It sits in the one page frame (xi_ui_page): spec, draw, handle.

    local Pc = require('xi_pg_content')
    ctx.pages.Sortie = Pc.page_for('sortie')     -- a page table bound to a module (the Menu's entry opens it)
    Pc.capsule(ctx, dl, env)                     -- the HUD's capsule while a run is on (xi_ui_float F.draw_content)

  Inside (a run on)    Tabs  Now | Sectors | Items.     Actions  Map | Leave
    Now      the clock (time left, red under 5 min), the currency this run and in all, the objectives done;
             Here: the sector you are in (by the foes near you) and its next three open objectives;
             Near you: the Devices, Bitzers, Gadgets, Gates and NMs within 50', nearest first: a tap targets one.
    Sectors  A to H as chips, the sector's count (the game's own report when it gave one); its objectives, a tick
             where proven (the item it gives, held this run) or ticked by you (a tap ticks / unticks; a proven tick
             stays); the NMs; the basement's Reive door.
    Items    the temporary items held, what each is for; those held this run and gone.
    Leave    the exit item ("Obsid. Wing") from bag 3: the first tap arms, the second (within 4 s) uses it.
  Outside              no tabs. The plate (ready, or the time until it is), the last run, the steps in;
                       in the entry area a Target button for the Transposer. Actions  Map | (Target)
  Nothing here sends a packet: G.cmd for /item, the target by index (xi.game.set_target_index). --]]
local K = require('xi_ui_ios');
local Ct = require('xi_content');

local Pc = { tab = {}, sec = {}, armed = nil, last = nil };
Pc.TABS = { 'Now', 'Sectors', 'Items' };

local function C() return K.C; end
local function wall() return (Pc.sim_wall) or os.time(); end

local KIND_GLYPH = { chest = 'chest', casket = 'chest', coffer = 'chest', aurum = 'crown' };
local KIND_WORD = { chest = 'Chest', casket = 'Casket', coffer = 'Coffer', aurum = 'Aurum' };
local NEAR_GLYPH = { device = 'sync', bitzer = 'door', gadget = 'star', gate = 'door', nm = 'target', exit = 'door' };

-------------------------------------------------------------------------------- the rows

local function exit_item(mod, run)
    if (not (mod.exit and run)) then return nil; end
    for n in pairs(run.held or {}) do if (Ct.norm(n):find(mod.exit.item_pat)) then return n; end end
    return nil;
end

local function obj_row(e, mod)
    local c = C();
    local o = e.o;
    local sub = KIND_WORD[o.kind] or o.kind;
    if (o.gives) then sub = sub .. '  ·  ' .. o.gives; end
    if (o.note) then sub = sub .. '  ·  ' .. o.note; end
    if (e.why == 'you') then sub = sub .. '  ·  ticked by you'; end
    return { key = 'o:' .. o.id, title = o.text, sub = sub, icon = KIND_GLYPH[o.kind] or 'dot',
        icon_bg = e.done and c.green or ((o.kind == 'aurum') and c.yellow or (o.kind == 'chest') and c.gray or c.indigo),
        check = e.done, h = 52, oid = o.id, title_col = e.done and c.label2 or nil };
end

local function clock_row(mod, run)
    local c = C();
    local left = Ct.time_left(wall());
    local done, of = 0, #(mod.objectives or {});
    done = Ct.done_count(run);
    return { key = nil, h = 74, draw = function (dl, x, y, w, h)
        local T = K.T;
        local col = (left and left < 300) and c.red or c.label;
        K.text(dl, x, y + 10, 30, col, Ct.clock(left), 'semibold');
        K.text(dl, x, y + 48, T.footnote, c.label2, (run.told and 'left (the game\'s count)') or 'left');
        local cur = mod.currency;
        local rx = x + w;
        if (cur) then
            local g = '+' .. Ct.commas(run.gained) .. ' ' .. (cur.short or '');
            K.text_r(dl, rx, y + 12, T.headline, c.label, g, 'semibold');
            K.text_r(dl, rx, y + 32, T.footnote, c.label2, run.total and (Ct.commas(run.total) .. ' in all') or cur.name);
        end
        K.text_r(dl, rx, y + 50, T.footnote, c.label2, ('%d of %d objectives'):format(done, of));
    end };
end

local function now_secs(mod, run)
    local secs = { { rows = { clock_row(mod, run) } } };
    local here = mod.sector_here and mod.sector_here(Ct) or nil;
    Pc.here = here;
    local key = here or Pc.sec[mod.id] or (mod.sectors and mod.sectors[1] and mod.sectors[1].key);
    local open = {};
    for _, e in ipairs(Ct.objectives(run)) do
        if (e.o.sector == key and not e.done and #open < 3) then open[#open + 1] = obj_row(e, mod); end
    end
    if (#open == 0) then open[1] = { title = 'Every objective here is done', title_col = C().label2 }; end
    local n, of, said = Ct.sector_count(run, key);
    secs[#secs + 1] = { header = (here and ('Here: sector ' .. here) or ('Sector ' .. tostring(key))) .. ('  ·  %d/%d'):format(n, of) .. (said and '' or ' ticked'), rows = open };
    local near = Ct.nearby(mod.near_pats or {});
    local rows = {};
    for i, e in ipairs(near) do
        if (i > 6) then break; end
        rows[#rows + 1] = { key = 'n:' .. tostring(e.idx), title = e.name, value = ('%.0f\''):format(e.dist), icon = NEAR_GLYPH[e.kind] or 'dot',
            icon_bg = (e.kind == 'nm') and C().red or C().teal, ent = e };
    end
    if (#rows == 0) then rows[1] = { title = 'Nothing of note within 50\'', title_col = C().label2 }; end
    secs[#secs + 1] = { header = 'Near you', footer = 'A tap targets it', rows = rows };
    return secs;
end

local function sector_secs(mod, run, key)
    local secs = {};
    local rows = {};
    for _, e in ipairs(Ct.objectives(run)) do if (e.o.sector == key) then rows[#rows + 1] = obj_row(e, mod); end end
    local s;
    for _, q in ipairs(mod.sectors or {}) do if (q.key == key) then s = q; end end
    local n, of, said = Ct.sector_count(run, key);
    local foot = said and 'The count is the game\'s report. A tap ticks one yourself.' or 'A tap ticks one yourself; the game\'s report replaces the count when it comes.';
    secs[1] = { header = ('Objectives  ·  %d/%d'):format(n, of), footer = foot, rows = rows };
    if (s) then
        local nm = { { title = s.minor, sub = 'Minor NM: roams the sector (Widescan shows it)', icon = 'target', icon_bg = C().orange },
            { title = s.major, sub = 'Major NM: behind the Gadget, needs Shard ' .. key, icon = 'crown', icon_bg = C().red } };
        local reive = mod.reive and mod.reive[key];
        if (reive) then nm[#nm + 1] = { title = 'The door shuts (a Reive)', sub = reive .. '. The coffer objective opens it.', icon = 'door', icon_bg = C().gray, h = 52 }; end
        secs[2] = { header = (s.floor == 'basement') and 'Basement' or 'Ground floor', rows = nm };
        local au = run.aurum and run.aurum[key];
        if (au) then secs[2].footer = ('Aurum: %d/%d (the game\'s report)'):format(au[1], au[2]); end
    end
    return secs;
end

local function use_of(mod, name)
    local nn = Ct.norm(name);
    for _, u in ipairs(mod.item_use or {}) do if (nn:find(u.pat)) then return u.use; end end
    return nil;
end
local function item_secs(mod, run)
    local held, gone = {}, {};
    local names = {};
    for n in pairs(run.had or {}) do names[#names + 1] = n; end
    table.sort(names);
    for _, n in ipairs(names) do
        local row = { title = n, sub = use_of(mod, n), icon = 'key', icon_bg = run.held[n] and C().yellow or C().gray };
        if (run.held[n]) then held[#held + 1] = row; else row.title_col = C().label2; gone[#gone + 1] = row; end
    end
    if (#held == 0) then held[1] = { title = 'No temporary items yet', title_col = C().label2 }; end
    local secs = { { header = 'Held', rows = held } };
    if (#gone > 0) then secs[2] = { header = 'Held this run, now gone', rows = gone }; end
    return secs;
end

local function outside_secs(mod)
    local c = C();
    local wait, why = Ct.lockout(mod, wall());
    local plate;
    if (wait == 0) then plate = { title = 'Ready to enter', sub = (why == 'key item') and 'Your plate is charged' or 'The lockout has passed', icon = 'check', icon_bg = c.green };
    elseif (wait) then plate = { title = 'Ready in ' .. Ct.hours(wait), sub = 'From your last entry (' .. Ct.hours((mod.lockout or 0)) .. ' lockout)', icon = 'bell', icon_bg = c.orange };
    else plate = { title = 'Plate not known yet', sub = 'Shown once you have entered with Full UI on', icon = 'info', icon_bg = c.gray }; end
    local rows = { plate };
    local rp = Ct.store and Ct.store.ruspix;
    if (type(rp) == 'table' and rp.s) then rows[#rows + 1] = { title = 'Ruspix\'s plate: ' .. Ct.hours(rp.s) .. ' of charge', sub = 'As the game last said it', icon = 'coin', icon_bg = c.indigo }; end
    local last = Ct.store and Ct.store.last[mod.id];
    if (type(last) == 'table' and last.left) then
        rows[#rows + 1] = { title = ('Last run: +%s %s, %d objectives'):format(Ct.commas(last.gained or 0), mod.currency and mod.currency.short or '', last.done or 0),
            sub = os.date('%a %H:%M', last.t0 or 0), icon = 'flag', icon_bg = c.gray };
    end
    local steps = {};
    for i, s in ipairs((mod.entry and mod.entry.steps) or {}) do
        local t, sub = (type(s) == 'table') and s[1] or s, (type(s) == 'table') and s[2] or nil;
        steps[#steps + 1] = { title = i .. '.  ' .. t, sub = sub, h = 48 };
    end
    local secs = { { header = mod.title, rows = rows }, { header = 'Getting in', footer = mod.entry and mod.entry.where or nil, rows = steps } };
    return secs;
end

-------------------------------------------------------------------------------- the page protocol

function Pc.page_for(mod_id)
    local P = {};
    local function mod() return Ct.mods[mod_id]; end
    local function run() local r = Ct.active(); return (r and r.mod == mod_id) and r or nil; end
    function P.spec(ctx)
        local m = mod();
        if (m == nil) then return { title = 'Content', back = 'Menu', state = 'empty', empty = { glyph = 'flag', title = 'Not loaded' } }; end
        local r = run();
        if (r) then
            local acts = { { key = 'map', label = 'Map', style = 'gray' } };
            local ex = exit_item(m, r);
            if (ex) then acts[2] = { key = 'leave', label = (Pc.armed and wall() < Pc.armed) and 'Tap to leave' or 'Leave', style = (Pc.armed and wall() < Pc.armed) and 'red' or 'gray' }; end
            return { title = m.title, back = 'Menu', tabs = Pc.TABS, tab = Pc.tab[mod_id] or 1, actions = acts };
        end
        local acts = { { key = 'map', label = 'Map', style = 'gray' } };
        if (Ct.near() == m and m.entry and m.entry.target) then acts[2] = { key = 'enter', label = 'Target Transposer', style = 'filled' }; end
        return { title = m.title, back = 'Menu', actions = acts };
    end
    function P.draw(ctx, dl, pg)
        local m = mod();
        if (m == nil) then return; end
        local r = run();
        local secs, y = nil, pg.y;
        local tab = Pc.tab[mod_id] or 1;
        if (r == nil) then secs = outside_secs(m);
        elseif (tab == 1) then secs = now_secs(m, r);
        elseif (tab == 2) then
            local keys, sel = {}, 1;
            local cur = Pc.sec[mod_id] or Pc.here or (m.sectors[1] and m.sectors[1].key);
            for i, s in ipairs(m.sectors or {}) do
                local n, of = Ct.sector_count(r, s.key);
                keys[i] = { label = s.key, count = (n > 0) and (n .. '/' .. of) or nil };
                if (s.key == cur) then sel = i; end
            end
            local zc = K.zone('##pgc_chips', pg.x, y, pg.w, 48);
            local t = K.chips(dl, zc, K.scroll('pgc_chips'), pg.x + 12, y + 6, pg.w - 24, 36, keys, sel, C().surface);
            if (t) then Pc.sec[mod_id] = m.sectors[t].key; cur = Pc.sec[mod_id]; K.scroll_reset('pgc_list'); end
            Pc.chips = { pg.x, y, pg.w, 48 };
            y = y + 48;
            secs = sector_secs(m, r, cur);
        else secs = item_secs(m, r); end
        local h = pg.y + pg.h - y;
        local z = K.zone('##pgc_list', pg.x, y, pg.w, h);
        local row = K.list(dl, z, K.scroll('pgc_list'), pg.x, y, pg.w, h, secs, { top = -6 });
        Pc.last = { tab = r and tab or 0, secs = secs, list = { pg.x, y, pg.w, h }, run = r ~= nil };
        if (row) then
            if (row.oid) then Ct.toggle(row.oid); K.haptic('light');
            elseif (row.ent) then
                if (Ct.sim) then Ct.sim.target = row.ent.idx; else local okG, G = pcall(require, 'xi_ui_game'); if (okG) then G.set_target(row.ent.idx); end end
                K.haptic('light');
                if (Ct.flog) then Ct.flog('content: target ' .. tostring(row.ent.name)); end
            end
        end
    end
    function P.handle(ctx, pg)
        local m = mod();
        if (pg.tab) then
            if (pg.tab ~= (Pc.tab[mod_id] or 1)) then K.scroll_reset('pgc_list'); end
            Pc.tab[mod_id] = pg.tab;
        end
        if (pg.action == 'map') then
            if (ctx.map_page and ctx.map_page.ov_open) then ctx.map_page.ov_open(ctx, 'panel'); return 'close';
            elseif (ctx.pop_open and ctx.pages and ctx.pages.Map) then ctx.pop_open('Map'); return nil; end
            Ct.cmd('/map'); return 'close';
        elseif (pg.action == 'leave' and m) then
            local r = run();
            local ex = exit_item(m, r);
            if (ex and Pc.armed and wall() < Pc.armed) then
                Pc.armed = nil;
                Ct.cmd('/item "' .. ex .. '" <me>');
                return 'close';
            elseif (ex) then Pc.armed = wall() + 4; K.haptic('warning'); end
        elseif (pg.action == 'enter' and m and m.entry) then
            local e = Ct.target_named(m.entry.target);
            if (e == nil) then K.haptic('warning'); if (Ct.flog) then Ct.flog('content: no ' .. m.entry.target .. ' within 50\''); end
            else return 'close'; end
        end
        if (pg.close) then return 'close'; end
        if (pg.back) then return 'menu'; end
        return nil;
    end
    P.mod_id = mod_id;
    return P;
end

-------------------------------------------------------------------------------- the capsule (the HUD, while a run is on)

-- env: W, H, top, avoid = { rects }, hit(x, y, w, h), open(name), room(x, y, w, h) (optional)
-- returns its rect (claimed by the caller) or nil
function Pc.capsule(ctx, dl, env)
    local r = Ct.active();
    if (r == nil) then Pc.cap, Pc.why = nil, 'no run'; return nil; end
    local m = Ct.mod(r);
    local c = C();
    local left = Ct.time_left(wall());
    local here = Pc.here;
    local t1 = Ct.clock(left);
    local t2 = '+' .. Ct.commas(r.gained) .. ' ' .. ((m.currency and m.currency.short) or '');
    local t3 = nil;
    if (here) then local n, of = Ct.sector_count(r, here); t3 = here .. ' ' .. n .. '/' .. of; end
    local fs = K.T.footnote + 1;
    local w = 14 + 16 + 6 + K.tw(t1, fs, 'semibold') + 12 + K.tw(t2, fs) + (t3 and (12 + K.tw(t3, fs)) or 0) + 14;
    local h = 32;
    local function clear(x, y)
        for _, a in ipairs(env.avoid or {}) do
            if (type(a) == 'table' and a[3] and x < a[1] + a[3] and a[1] < x + w and y < a[2] + a[4] and a[2] < y + h) then return false; end
        end
        return x >= 4 and x + w <= env.W - 4 and y >= env.top and y + h <= env.H - 4;
    end
    -- where: the top centre, stepping down; then the left column
    local px, py;
    for i = 0, 8 do
        local x, y = math.floor((env.W - w) * 0.5), env.top + i * 22;
        if (clear(x, y)) then px, py = x, y; break; end
    end
    if (not px) then for i = 0, 16 do local x, y = (env.m or 8), env.top + i * 22; if (clear(x, y)) then px, py = x, y; break; end end end
    if (not px) then
        local big = {};
        for _, a in ipairs(env.avoid or {}) do if (type(a) == 'table' and a[3]) then big[#big + 1] = ('%s %d,%d %dx%d'):format(tostring(a[5] or '?'), a[1], a[2], a[3], a[4]); end end
        Pc.cap, Pc.why = nil, 'no room in ' .. env.W .. 'x' .. env.H .. ' top ' .. env.top .. ' w ' .. math.floor(w) .. ': ' .. table.concat(big, ' | ');
        return nil;
    end
    Pc.why = nil;
    local hot = left and left < 300;
    K.rect(dl, px, py, w, h, K.alpha(c.surface, 235), h * 0.5);
    if (hot) then K.rect(dl, px, py, w, h, K.alpha(c.red, 60), h * 0.5); end
    local x = px + 14;
    K.glyph(dl, m.glyph or 'flag', x + 8, py + h * 0.5, 16, hot and c.red or c.tint);
    x = x + 22;
    K.text(dl, x, K.vc(py, h, fs), fs, hot and c.red or c.label, t1, 'semibold'); x = x + K.tw(t1, fs, 'semibold') + 12;
    K.text(dl, x, K.vc(py, h, fs), fs, c.label2, t2); x = x + K.tw(t2, fs) + 12;
    if (t3) then K.text(dl, x, K.vc(py, h, fs), fs, c.label2, t3); end
    -- the finger: 44 tall, centred on it
    local hy, hh = py - 6, h + 12;
    if (env.hit) then env.hit(px, hy, w, hh); end
    local z = K.zone('##fu_content_cap', px, hy, w, hh);
    if (K.hit(z, 'tap', px, hy, w, hh)) then K.haptic('light'); if (env.open) then env.open(m.title); end end
    Pc.cap = { px, py, w, h };
    return Pc.cap;
end

-------------------------------------------------------------------------------- the wiring (fullui.lua calls these three)

Pc.MODULES = { 'xi_content_sortie' };   -- a new content: its data module here (and a Menu entry with its title)
function Pc.install(ctx)
    Ct.flog = function (t) if (xi and xi.log) then pcall(xi.log, '[fullui content] ' .. t); end end;
    for _, lib in ipairs(Pc.MODULES) do
        local ok, m = pcall(require, lib);
        if (ok and type(m) == 'table') then Ct.register(m); ctx.pages[m.title] = Pc.page_for(m.id);
        elseif (Ct.flog) then Ct.flog(lib .. ' did not load: ' .. tostring(m):sub(1, 200)); end
    end
    ctx.content = Ct;
end
function Pc.tick(ctx) Ct.tick(ctx); end
function Pc.text(mode, line, me) Ct.on_text(mode, line, me); end

return Pc;
