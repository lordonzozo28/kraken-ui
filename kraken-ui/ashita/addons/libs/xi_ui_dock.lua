--[[
  xi_ui_dock -- Full UI's action dock (addons/libs/xi_ui_dock.lua), round 10: the job's actions as one row of
  round slots over the picture's foot, in Full UI's own look, in place of the band's floating 3-row grid.

    Groups (a swipe across the dock goes to the next; its dots in the header):
      Favourites   yours, up to 8 a character and job (a long press on a slot in any group adds it here; a long
                   press here takes it out). Empty: Suggested - the job's own picks, fight or calm, worked out
                   once a job and kept in place (a slot never moves under the thumb).
      Weapon skills, Abilities, then each kind of Magic, a row at a time.
    Each slot: the action's picture (xi_ui_art: the icon set, else its element's designed disc), its name under it,
      the recast as a dark sweep with the seconds, TP as a ring round a weapon skill (gold at 1000), a pulsing
      ring on a weapon skill while a party member's skillchain window is open (the chain capsule says whose).
    A tap runs the game's own command (/ma, /ja, /ws, /pet): never a packet. Not ready (recast, TP): no
      command, a warning tap and the reason in the header for a moment.
    A swipe up on the dock: the band's own full page (the classic grid; xi_ui_float), the same brains.

    local D = require('xi_ui_dock')
    D.height(compact)                       the dock's height for a width
    D.draw(ctx, dl, x, y, w, h)             -> 'full' when swiped up
    D.favs                                  { [char:job] = { { k, name } ... } } (xi_ui_float saves it)
--]]

local K = require('xi_ui_ios');
local G = require('xi_ui_game');
local oka, A = pcall(require, 'xi_ui_actions');
if (not oka) then A = nil; end
local okart, Art = pcall(require, 'xi_ui_art');   -- (round 11) pictures, never initials
if (not okart or type(Art) ~= 'table') then Art = nil; end

local D = { favs = {}, books = {}, group = 1, flash = nil };
-- (fullui-tray) the pages: one model for the tray, the band and the search (xi_pages). D.favs[key] is the book's
-- current page itself (the same table), so everything that arranges "the tray" arranges the page in view
local P = require('xi_pages');
D.P = P;
local C = K.C;
local MAXF = 24;   -- (the base: the tray's grid, 3 rows of 8)
D.COLS, D.ROWS = 8, 3;   -- (round 15: the band's Frequent row holds 16; the job band's first page can seed up to 14)

local function raw_key(ctx)
    local me = ctx.party and ctx.party[1];
    if (me) then D.me = me; end   -- (Gear Builder tiles: whose rules file)
    return (me and me.name or '?') .. ':' .. (me and me.job or '?');
end
-- the book and D.favs kept one: a page put in D.favs (the Layout's reset, a new order from the native editor, a saved
-- tray loaded) becomes the current page; nil there after it was the page (a reset) empties the page, its name kept
D.alias = {};
local function sync(key)
    local book = P.book(D.books, key, rawget(D.favs, key) or D.favs[key]);
    local pg = book.pages[book.cur];
    local fav = D.favs[key];
    if (fav == nil) then
        if (D.alias[key] == pg and (#pg > 0 or pg.own)) then pg = { name = pg.name }; book.pages[book.cur] = pg; end
    elseif (fav ~= pg and fav ~= D.alias[key]) then   -- (a new table put there: it is the page now; the old alias after a
        fav.name = pg.name;                            -- page change is just stale and gives way)
        book.pages[book.cur] = fav;
        pg = fav;
    end
    D.favs[key] = pg;
    D.alias[key] = pg;
    return book;
end
local function job_key(ctx)
    local key = raw_key(ctx);
    sync(key);
    return key;
end
D.job_key = job_key;
function D.book(ctx) return sync(raw_key(ctx)); end

-------------------------------------------------------------------------------- the groups

local function slot_of(k, a)
    return { k = k, name = a.name, id = a.id, targets = a.targets, timer = a.timer, mp = a.mp, tp = a.tp };
end

local function lookup(k, name)
    if (k == 'item' or k == 'cmd') then return nil; end
    if (A == nil) then return nil; end
    if (k == 'ma') then
        for _, list in pairs(A.spells()) do for _, s in ipairs(list) do if (s.name == name) then return slot_of('ma', s); end end end
    else
        local all = A.abilities();
        for _, a in ipairs(all[k] or {}) do if (a.name == name) then return slot_of(k, a); end end
    end
    return nil;
end

-- (fullui-tray) an item by name: the first usable one in the inventory, or worn gear that is used while worn
function D.item_entry(name)
    if (G.bag_items == nil) then return nil; end
    local bags = { 0 };
    for _, b in ipairs(G.EQUIP_BAGS or {}) do if (b ~= 0) then bags[#bags + 1] = b; end end
    local count, first = 0, nil;
    for _, b in ipairs(bags) do
        local ok, list = pcall(G.bag_items, b);
        for _, e in ipairs(ok and list or {}) do
            if (e.name == name and G.use_command(e)) then count = count + (e.count or 1); first = first or e; end
        end
    end
    return first, count;
end
-- a slot of any kind as it stands now: a spell / ability with its numbers, an item with its count, a command
local function resolve(f)
    if (f.k == 'cmd') then return { k = 'cmd', name = f.name, line = f.line }; end
    if (f.k == 'item') then
        local e, n = D.item_entry(f.name);
        return { k = 'item', name = f.name, count = n, gone = (e == nil) or nil, why = (e == nil) and 'None to use' or nil };
    end
    return lookup(f.k, f.name) or { k = f.k, name = f.name, gone = true };
end
D.resolve = resolve;

-- (round 15) the job bands' own first pages (archmage's NUKE and ABILITY, geoband's BUBBLES, bardband's SONGS / SING,
-- the ninja's shadows and blades, meleeband's FIGHT) as the band's Suggested row: the same defaults the job's band opens
-- with, each entry the first of its alternatives the player knows ('k:A|B|C'); the rest filled as before
local JOB_FIRST = {
    BLM = { 'ma:Thunder VI|Thunder V|Thunder IV', 'ma:Blizzard VI|Blizzard V|Blizzard IV', 'ma:Fire VI|Fire V|Fire IV', 'ma:Stone VI|Stone V',
        'ma:Aero VI|Aero V', 'ma:Water VI|Water V', 'ja:Manafont', 'ja:Mana Wall', 'ja:Elemental Seal', 'ma:Death', 'ma:Stun',
        'ma:Sleepga II|Sleep II|Sleep', 'ja:Cascade', 'ma:Comet' },
    GEO = { 'ma:Indi-Fury|Indi-Acumen|Indi-Precision', 'ma:Geo-Frailty|Geo-Malaise|Geo-Torpor', 'ja:Entrust', 'ma:Indi-Haste',
        'ja:Blaze of Glory', 'ja:Full Circle', 'ja:Ecliptic Attrition', 'ja:Life Cycle', 'ja:Dematerialize', 'ja:Radial Arcana',
        'ma:Geo-Wilt|Geo-Torpor', 'ws:Exudation|Realmrazer|Black Halo' },
    BRD = { 'ma:Honor March', 'ma:Victory March', 'ma:Valor Minuet V|Valor Minuet IV', 'ma:Mage\'s Ballad III|Mage\'s Ballad II',
        'ja:Nightingale', 'ja:Troubadour', 'ja:Soul Voice', 'ja:Pianissimo', 'ja:Marcato', 'ma:Horde Lullaby II|Foe Lullaby II',
        'ma:Knight\'s Minne V', 'ma:Blade Madrigal', 'ws:Rudra\'s Storm|Mordant Rime|Evisceration' },
    NIN = { 'ma:Utsusemi: San|Utsusemi: Ni|Utsusemi: Ichi', 'ws:Blade: Hi|Blade: Metsu|Blade: Shun', 'ws:Blade: Ten|Blade: Chi',
        'ja:Yonin|Innin', 'ja:Futae', 'ja:Issekigan', 'ma:Migawari: Ichi', 'ma:Kurayami: Ni', 'ma:Hojo: Ni', 'ja:Sange',
        'ma:Katon: San|Hyoton: San|Huton: San' },
    WAR = { 'ja:Berserk', 'ja:Warcry', 'ja:Aggressor', 'ja:Restraint', 'ja:Blood Rage', 'ja:Retaliation', 'ja:Provoke', 'ja:Mighty Strikes' },
};
-- meleeband's FIGHT: the weapon skills first in a fight (WAR's list above is its abilities, after them)
local MELEE = { WAR = true, MNK = true, THF = true, PLD = true, DRK = true, BST = true, RNG = true, SAM = true, DRG = true, BLU = true,
    COR = true, PUP = true, DNC = true, RUN = true };
D.JOB_FIRST, D.MELEE = JOB_FIRST, MELEE;
local function first_known(spec)
    local k, names = spec:match('^(%a+):(.*)$');
    for name in (names or ''):gmatch('[^|]+') do local sl = lookup(k, name); if (sl) then return sl; end end
    return nil;
end
-- Suggested, once a job: the job band's first page (JOB_FIRST) when it has one; else in a fight the weapon skills
-- first, then abilities with a recast, then the main kind's top spells; calm, the abilities and the spells
local suggest = {};
local function suggested(ctx, fight)
    local key = job_key(ctx) .. (fight and ':fight' or ':calm');
    if (suggest[key] and #suggest[key] > 0) then return suggest[key]; end
    local out = {};
    if (A == nil) then return out; end
    local me = ctx.party and ctx.party[1];
    local job = me and me.job or '';
    local ab = A.abilities();
    local seen = {};
    local function put(sl) if (sl and not seen[sl.k .. ':' .. sl.name]) then seen[sl.k .. ':' .. sl.name] = true; out[#out + 1] = sl; end end
    if (MELEE[job] and fight) then for i = 1, math.min(4, #ab.ws) do put(slot_of('ws', ab.ws[i])); end end
    for _, spec in ipairs(JOB_FIRST[job] or {}) do put(first_known(spec)); end
    if (#out < 4) then   -- (no band for the job, or little known yet): as before
        if (fight) then for i = 1, math.min(3, #ab.ws) do put(slot_of('ws', ab.ws[i])); end end
        for _, a in ipairs(ab.ja) do if (#out < (fight and 5 or 4)) then put(slot_of('ja', a)); end end
        local sp = A.spells();
        local best, bestn = nil, 0;
        for kid, list in pairs(sp) do if (kid ~= 8 and #list > bestn) then best, bestn = list, #list; end end
        if (best) then for i = #best, 1, -1 do if (#out < 8) then put(slot_of('ma', best[i])); end end end
    end
    while (#out > 14) do table.remove(out); end
    suggest[key] = out;
    return out;
end

-- every group: { name, slots }
local function groups(ctx, n)
    local out = {};
    local fight = G.my_status() == 1;
    local favs = D.favs[job_key(ctx)];
    if (favs and (#favs > 0 or favs.own)) then   -- (the base: an emptied tray stays empty)
        local slots = {};
        for _, f in ipairs(favs) do slots[#slots + 1] = resolve(f); end
        out[#out + 1] = { name = 'Favourites', slots = slots, favs = true, own = favs.own == true };
    else
        out[#out + 1] = { name = 'Suggested', slots = suggested(ctx, fight), favs = true, suggested = true };
    end
    do   -- (12-11l) the job's gear modes as their own page, second: the builder's while it runs the job, else the job
        -- profile's own Modes / Toggles or the job band's GEAR words (xi_gb.gear_table). RNG's weapon sets came back here.
        local okg, GBm = pcall(require, 'xi_gb');
        local me = ctx.party and ctx.party[1];
        if (okg and type(GBm) == 'table' and me and me.job and me.job ~= '') then
            if (GBm.dir == nil and me.name and me.sid and me.sid ~= 0) then GBm.locate(me.name, me.sid); end
            local oks, l = false, nil;
            if (GBm.dir) then oks, l = pcall(GBm.gear_slots, me.job); end
            if (oks and type(l) == 'table' and #l > 0) then
                local pages = math.ceil(#l / n);
                for p = 1, pages do
                    local slots = {};
                    for i = (p - 1) * n + 1, math.min(#l, p * n) do slots[#slots + 1] = l[i]; end
                    out[#out + 1] = { name = 'Gear' .. ((pages > 1) and (' ' .. p) or ''), slots = slots, gear = true };
                end
            end
        end
    end
    if (A ~= nil) then
        local ab = A.abilities();
        local function chunked(name, k, list)
            local pages = math.ceil(#list / n);
            for p = 1, pages do
                local slots = {};
                for i = (p - 1) * n + 1, math.min(#list, p * n) do slots[#slots + 1] = slot_of(k, list[i]); end
                out[#out + 1] = { name = name .. ((pages > 1) and (' ' .. p) or ''), slots = slots };
            end
        end
        chunked('Weapon skills', 'ws', ab.ws);
        chunked('Abilities', 'ja', ab.ja);
        if (#ab.pet > 0) then chunked('Pet', 'pet', ab.pet); end
        local sp = A.spells();
        for _, kd in ipairs(A.KINDS) do
            if (kd.id ~= 8 and sp[kd.id] and #sp[kd.id] > 0) then chunked(kd.label, 'ma', sp[kd.id]); end
        end
    end
    return out;
end

-------------------------------------------------------------------------------- state of a slot

local cd_max = {};
local function state(s, tp, mp)
    if (A == nil or s.gone) then return 0, 0, false; end
    local left = 0;
    if (s.k == 'ma') then left = A.spell_recast(s.id or 0);
    elseif (s.k ~= 'ws' and s.timer and s.timer >= 0) then left = A.ability_recast(s.timer); end
    local key = s.k .. ':' .. (s.name or '');
    if (left > 0) then cd_max[key] = math.max(cd_max[key] or 0, left); else cd_max[key] = nil; end
    local frac = (left > 0) and (left / math.max(1, cd_max[key] or left)) or 0;
    local short = (s.k == 'ws' and tp < 1000) or (s.tp and s.tp > 0 and tp < s.tp) or (s.k == 'ma' and (s.mp or 0) > mp);
    return left, frac, short;
end

local function command(s)
    if (s.k == 'item') then local e = D.item_entry(s.name); return e and G.use_command(e) or nil; end
    if (s.k == 'cmd') then return nil; end   -- (its lines run through P.Run: D.run)
    if (A == nil) then return nil; end
    if (s.k == 'ma') then return A.cast_cmd(s); elseif (s.k == 'ws') then return A.ws_cmd(s);
    elseif (s.k == 'pet') then return A.pet_cmd(s); end
    return A.ja_cmd(s);
end

-- (Gear Builder tiles) a command slot that is one of the job's gear toggles / modes ("/lac fwd spaekona"): its state
-- on the tile. xi_gb reads the rules file by the line's words; nothing new is saved in the tray.
local okgb, GB = pcall(require, 'xi_gb');
if (not okgb or type(GB) ~= 'table') then GB = nil; end
if (GB) then   -- (12-11l) what is in hand, for a weapon set's tile (xi_gb.gear_state)
    local SL = { Main = 0, Sub = 1, Range = 2, Ammo = 3 };
    GB.worn_fn = function (name) local i = SL[name]; if (i == nil or G.worn == nil) then return nil; end local w = G.worn(i); return w and w.name or false; end
end
local function gear_job()
    local me = D.me;
    if (GB == nil or me == nil or me.job == nil or me.job == '') then return nil; end
    if (GB.dir == nil and me.name and me.sid and me.sid ~= 0) then GB.locate(me.name, me.sid); end
    return GB.dir and me.job or nil;
end
function D.gear(s)
    if (s == nil or s.k ~= 'cmd' or GB == nil) then return nil; end
    local job = gear_job();
    if (job == nil) then return nil; end
    local ok, g = pcall(GB.gear_of, job, s.line);
    return ok and g or nil, job;
end
local function gear_badge(dl, s, cx, cy, r)
    local g, job = D.gear(s);
    if (g == nil) then return; end
    local ok, text, on = pcall(GB.gear_state, job, g, G.now());
    if (not ok) then return; end
    if (on) then K.circle(dl, cx, cy, r + 2, C.green, false, 2.5); end
    if (text and text ~= '') then
        local ts = 9;
        local tw = math.min(K.tw(text, ts, 'bold') + 8, r * 2 + 8);
        local by = cy + r * 0.62;
        K.rect(dl, cx - tw * 0.5, by - 6, tw, 13, on and C.green or C.fill_b, 6.5);
        K.text_c(dl, cx - tw * 0.5, K.vc(by - 6, 13, ts), tw, ts, on and (C.on_color or C.label) or C.label, K.fit(text, ts, tw - 4, 'bold'), 'bold');
    end
end
D.gear_badge = gear_badge;

-- an arc of a ring: frac of the way round from the top, clockwise
local function arc(dl, cx, cy, r, frac, col, t)
    if (frac <= 0) then return; end
    local a0 = -math.pi * 0.5;
    dl:PathClear();
    dl:PathArcTo({ cx, cy }, r, a0, a0 + math.pi * 2 * math.min(1, frac), 40);
    dl:PathStroke(col, 0, t);
end
-- (r17f2, Onzozo) the TP ring round a weapon skill: three laps. 0-1000 fills as before (orange, gold once full at 1000),
-- then 1000-2000 a second lap over it in K.C.tp2, then 2000-3000 a third in K.C.tp3; a full third lap is 3000.
-- The colours are theme keys (xi_ui_ios's base, xi_ui_theme's per theme), readable on each theme's glass.
D.TP_LAP = 1000;
local function tp_ring(dl, cx, cy, r, tp, t)
    tp = math.max(0, math.min(3 * D.TP_LAP, tp or 0));
    arc(dl, cx, cy, r, math.min(1, tp / D.TP_LAP), tp >= D.TP_LAP and C.yellow or C.orange, t);
    if (tp > D.TP_LAP) then arc(dl, cx, cy, r, math.min(1, (tp - D.TP_LAP) / D.TP_LAP), C.tp2 or C.teal, t); end
    if (tp > 2 * D.TP_LAP) then arc(dl, cx, cy, r, math.min(1, (tp - 2 * D.TP_LAP) / D.TP_LAP), C.tp3 or C.purple, t); end
end
D.tp_ring = tp_ring;
-- the recast's shade: a pie from the top, the part still to wait
local function pie(dl, cx, cy, r, frac, col)
    if (frac <= 0) then return; end
    local a0 = -math.pi * 0.5;
    -- (a stroke as thick as the radius along the half radius: a pie, with the calls the binding surely has)
    dl:PathClear();
    dl:PathArcTo({ cx, cy }, r * 0.5, a0, a0 + math.pi * 2 * math.min(1, frac), 40);
    dl:PathStroke(col, 0, r);
end
-- (round 17d, Onzozo: "a number on a black disc, you cannot tell which action it is") an action waiting on its recast:
-- its picture stays, dimmed (Art.disc at COOL_A, about 40%), a light dark scrim over the part still to wait (the radial
-- sweep), a bright hairline arc for the part done, and the time on top with a shadow so it reads over any picture
D.COOL_A = 140;            -- the picture's alpha while waiting (of 255: 55%; under the sweep about 44%)
D.COOL_SCRIM = 50;         -- the sweep's dark over the part still to wait (of 255)
local function cooldown(dl, cx, cy, r, frac, left, fs)
    pie(dl, cx, cy, r - 1, frac, K.alpha(C.shade, D.COOL_SCRIM));
    if (frac > 0 and frac < 1) then   -- the part done: from where the sweep ends round to the top
        local a0 = -math.pi * 0.5;
        dl:PathClear();
        dl:PathArcTo({ cx, cy }, r - 0.5, a0 + math.pi * 2 * frac, a0 + math.pi * 2, 40);
        dl:PathStroke(K.alpha(C.hi, 150), 0, 1.5);
    end
    local t = (left >= 60) and (math.floor(left / 60) .. 'm') or tostring(left);
    local ty = K.vc(cy - fs * 0.6, fs + 3, fs);
    K.text_c(dl, cx - r + 1, ty + 1, 2 * r, fs, K.alpha(C.shade, 200), t, 'bold');
    K.text_c(dl, cx - r, ty, 2 * r, fs, C.on_color, t, 'bold');   -- (r17f: over the action's picture, white in every theme)
end
D.cooldown = cooldown;

-------------------------------------------------------------------------------- drawing

D.HEAD = 22;
function D.height(compact) return D.HEAD + (compact and 46 or 54) + 22; end

local press = nil;   -- { slot index, group, t0, fired }
local function flash(text, col) D.flash = { text = text, col = col or C.orange, till = G.now() + 1.6 }; end

-- (the base, Onzozo: "multiple rows, maybe up to 3 ... like on iOS home screen, you can put stuff in different spots ...
-- group my AOEs and then my tier 6 nukes"; "if you remove everything, they all come back. We should be able to have
-- that be empty") the tray is a grid of D.ROWS x D.COLS places per job: each favourite has its place p (1 .. 24, row
-- by row), gaps allowed; .own once the player has arranged it: then nothing is ever filled in for them, empty included
local function own_favs(ctx, seed)
    local key = job_key(ctx);
    local favs = D.favs[key];
    if (favs == nil or (#favs == 0 and not favs.own)) then
        favs = {};
        if (seed) then for i, o in ipairs(suggested(ctx, G.my_status() == 1)) do if (i <= MAXF) then favs[#favs + 1] = { k = o.k, name = o.name, p = i }; end end end
        D.favs[key] = favs;
    end
    local used = {};
    for _, f in ipairs(favs) do if (f.p and not used[f.p] and f.p >= 1 and f.p <= MAXF) then used[f.p] = true; else f.p = nil; end end
    local free = 1;
    for _, f in ipairs(favs) do
        if (f.p == nil) then while (used[free]) do free = free + 1; end f.p = free; used[free] = true; end   -- (favourites saved before the grid: in order)
    end
    return favs;
end
local function changed() if (D.on_change) then pcall(D.on_change); end end
-- the tray as it stands: { own, n, rows, cols, cells = { [p] = slot } } (rows / cols: the box that holds what is placed)
function D.layout(ctx)
    local favs = D.favs[job_key(ctx)];
    local out = { own = favs ~= nil and favs.own == true, n = 0, rows = 1, cols = 0, cells = {} };
    if (not out.own) then return out; end
    for _, f in ipairs(own_favs(ctx)) do
        if (f.p and f.p <= MAXF) then
            out.cells[f.p] = resolve(f);
            out.n = out.n + 1;
            out.rows = math.max(out.rows, math.ceil(f.p / D.COLS));
            out.cols = math.max(out.cols, (f.p - 1) % D.COLS + 1);
        end
    end
    return out;
end
function D.tray_has(ctx, it)
    for _, f in ipairs(D.favs[job_key(ctx)] or {}) do if (f.k == it.k and f.name == it.name) then return f.p or true; end end
    return nil;
end
-- put an action at a place (p nil: the first free one); what was there swaps to where it came from, or goes
function D.tray_put(ctx, it, p)
    local favs = own_favs(ctx, true);
    local at, from = {}, nil;
    for i, f in ipairs(favs) do at[f.p] = i; if (f.k == it.k and f.name == it.name) then from = i; end end
    if (p == nil) then
        if (from) then favs.own = true; return favs[from].p; end
        p = 1; while (at[p]) do p = p + 1; end
        if (p > MAXF) then flash('The tray is full (' .. MAXF .. ')', C.orange); K.haptic('warning'); return nil; end
    end
    favs.own = true;
    local there = at[p];
    if (from) then
        if (there and there ~= from) then favs[there].p = favs[from].p; end
        favs[from].p = p;
    else
        if (there) then table.remove(favs, there); end
        favs[#favs + 1] = { k = it.k, name = it.name, p = p, line = it.line };   -- (fullui-tray: a command slot keeps its line)
    end
    K.haptic('light'); changed();
    return p;
end
function D.tray_remove(ctx, p)
    local favs = own_favs(ctx, true);
    favs.own = true;
    for i, f in ipairs(favs) do if (f.p == p) then table.remove(favs, i); K.haptic('light'); changed(); return true; end end
    changed();
    return false;
end
function D.tray_clear(ctx) local key = job_key(ctx); D.favs[key] = { own = true }; changed(); end
function D.tray_reset(ctx) D.favs[job_key(ctx)] = nil; suggest = {}; changed(); end   -- (back to the job's suggested set)

local function toggle_fav(ctx, s, in_favs)
    local key = job_key(ctx);
    local favs = D.favs[key];
    if (favs == nil or (#favs == 0 and not favs.own)) then favs = own_favs(ctx, in_favs); end
    favs = own_favs(ctx);
    favs.own = true;
    for i, f in ipairs(favs) do
        if (f.k == s.k and f.name == s.name) then
            table.remove(favs, i);
            flash('Removed ' .. s.name, C.label2);
            K.haptic('warning');
            if (D.on_change) then pcall(D.on_change); end
            return;
        end
    end
    if (#favs >= MAXF) then flash('The tray is full (' .. MAXF .. ')', C.orange); K.haptic('warning'); return; end
    favs[#favs + 1] = { k = s.k, name = s.name, line = s.line };
    own_favs(ctx);
    flash('Added ' .. s.name, C.green);
    K.haptic('success');
    if (D.on_change) then pcall(D.on_change); end
end

function D.draw(ctx, dl, x, y, w, h)
    local compact = K.compact;
    local n = compact and 6 or 8;
    local gs = groups(ctx, n);
    if (D.group > #gs) then D.group = 1; end
    local g = gs[D.group];
    local me = ctx.party and ctx.party[1] or {};
    local tp, mp = me.tp or 0, me.mp or 0;
    local now = G.now();
    -- the card
    K.glass(dl, x, y, w, h, K.R.sheet, 'thin', 2);
    local z = K.zone('##fu_dock', x, y, w, h);
    -- header: the group's name, its dots, the chain capsule or a flash, TP at the right
    local hy = y + 6;
    K.text(dl, x + 14, hy, 12, C.label, K.fit(g.name, 12, w * 0.3, 'semibold'), 'semibold');
    local nd = math.min(#gs, 12);
    local dx0 = x + 14 + math.min(K.tw(g.name, 12, 'semibold'), w * 0.3) + 10;
    for i = 1, nd do
        local on = (i == math.min(D.group, nd));
        K.circle(dl, dx0 + (i - 1) * 9, hy + 6.5, on and 3 or 2.2, on and C.label or C.label3);
    end
    -- (round 13) the way to everything: a grabber on the dock's top edge, and the group's name a button (the command deck)
    K.rect(dl, x + w * 0.5 - 14, y + 3, 28, 4, K.alpha(C.grab, 70), 2);
    if (K.hit(z, 'tap', x, y, math.min(w * 0.45, dx0 + nd * 9 - x + 8), D.HEAD - 2)) then K.haptic('light'); return 'full'; end
    local tpt = 'TP ' .. tp;
    K.text_r(dl, x + w - 14, hy, 12, tp >= 1000 and C.yellow or C.label2, tpt, 'semibold');
    local mid_x, mid_w = dx0 + nd * 9 + 8, (x + w - 14 - K.tw(tpt, 12, 'semibold') - 8) - (dx0 + nd * 9 + 8);
    local chain = ctx.chain and (now - ctx.chain.t) < 9.5 and ctx.chain or nil;
    if (D.flash and now < D.flash.till) then
        K.text_c(dl, mid_x, hy, mid_w, 12, D.flash.col, K.fit(D.flash.text, 12, mid_w), 'semibold');
    elseif (chain and mid_w > 80) then
        -- the chain capsule: whose weapon skill, and the window (3 s .. 9.5 s after it) as a filling bar
        local el = now - chain.t;
        local open = el >= 3;
        local cw = math.min(mid_w, 220);
        local cx = mid_x + (mid_w - cw) * 0.5;
        local col = open and C.green or C.orange;
        K.rect(dl, cx, hy - 2, cw, 17, K.fade(col, 0.22), 8.5);
        local f = open and (1 - (el - 3) / 6.5) or (el / 3);
        K.rect(dl, cx, hy - 2, math.max(17, cw * math.max(0, math.min(1, f))), 17, K.fade(col, 0.35), 8.5);
        K.text_c(dl, cx, hy, cw, 11, C.label, K.fit((open and 'Chain now · ' or 'Chain · ') .. (chain.ws or chain.who or ''), 11, cw - 12, 'semibold'), 'semibold');
    end
    -- the slots
    local sy = y + D.HEAD;
    local pitch = w / n;
    local r = math.min(pitch * 0.5 - 5, compact and 23 or 27);
    local slots = g.slots or {};
    if (#slots == 0) then
        K.text_c(dl, x, sy + r - 6, w, 13, C.label3, g.suggested and 'Long press any action to add it here' or 'Nothing here', 'semibold');
    end
    local ws_open = chain and (now - chain.t) >= 3 and tp >= 1000;
    local row_short = nil;
    for i = 1, math.min(n, #slots) do
        local s = slots[i];
        local cx, cy = x + pitch * (i - 0.5), sy + r + 2;
        local left, frac, short = state(s, tp, mp);
        local down = K.hit(z, 'press', cx - pitch * 0.5, sy - 4, pitch, 2 * r + 24);
        local dim = short or left > 0 or s.gone;
        -- (round 11) the action's picture filling the slot (the icon set, else its element's designed disc), pressed: smaller
        local pr = down and (r - 2) or r;
        K.circle(dl, cx, cy + 1.5, pr + 1, K.alpha(C.shade, 70));
        if (Art) then Art.disc(dl, s.k, s.name, cx, cy, pr, (left > 0) and D.COOL_A or dim);
        else K.circle(dl, cx, cy, pr, C.elevated); K.glyph(dl, (s.k == 'ws') and 'sword' or (s.k == 'ma') and 'sparkle' or 'bolt', cx, cy, pr, C.label, 1.8); end
        if (s.k == 'cmd') then gear_badge(dl, s, cx, cy, pr); end
        if (down) then K.circle(dl, cx, cy, pr, K.alpha(C.shade, 70)); end
        if (left > 0) then cooldown(dl, cx, cy, r, frac, left, 15); end
        -- rings: TP round a weapon skill (gold, full, at 1000; r17f2: two more laps to 3000), the chain window's pulse, else a hairline
        if (s.k == 'ws') then
            K.circle(dl, cx, cy, r + 1.5, K.alpha(C.ring, 30), false, 2.5);
            tp_ring(dl, cx, cy, r + 1.5, tp, 2.5);
            if (ws_open) then
                local p = 0.5 + 0.5 * math.sin(now * 6);
                K.circle(dl, cx, cy, r + 5 + p * 1.5, K.fade(C.green, 0.5 + 0.4 * p), false, 2);
            end
        else
            K.circle(dl, cx, cy, r, K.alpha(C.ring, 26), false, 1);
        end
        pcall(D.marks, dl, s, cx, cy, r);   -- (r17r) skillchain dots, a tier badge
        if (row_short == nil) then   -- (r17r) the row's names: unique short ones (D.shorts), not clipped alike
            local ns = {}; for j = 1, math.min(n, #slots) do ns[#ns + 1] = slots[j].name or '?'; end
            local okS, L = pcall(D.shorts, ns, pitch - 4, 10); row_short = okS and L or {};
        end
        local lab = row_short[s.name or '?'] or K.fit(s.name or '?', 10, pitch - 4, 'semibold');
        K.text_c(dl, cx - pitch * 0.5, cy + r + 4, pitch, 10, s.gone and C.label3 or (dim and C.label2 or C.label), lab, 'semibold');
        -- the touch: tap runs it, a long press puts it in (or out of) Favourites
        local tx, ty, tw, th = cx - pitch * 0.5, sy - 4, pitch, 2 * r + 24;
        if (z.active and not z.moved and K.inside(z.press, tx, ty, tw, th)) then
            if (press == nil or press.i ~= i or press.g ~= D.group) then press = { i = i, g = D.group, t0 = now }; end
            if (not press.fired and now - press.t0 >= 0.5) then press.fired = true; toggle_fav(ctx, s, g.favs); end
        end
        if (K.hit(z, 'tap', tx, ty, tw, th)) then
            local fired = press and press.fired and press.i == i;
            press = nil;
            if (not fired) then
                if (s.gone) then flash(s.name .. ': not this job', C.label2); K.haptic('warning');
                elseif (left > 0) then flash(s.name .. ' · ' .. left .. 's', C.orange); K.haptic('warning');
                elseif (short) then flash(s.name .. ((s.k == 'ws') and ' · TP ' .. tp or ' · not enough'), C.orange); K.haptic('warning');
                else
                    local cmd = command(s);
                    if (cmd) then K.haptic('medium'); G.cmd(cmd); if (D.flog) then pcall(D.flog, 'dock: ' .. cmd); end end
                end
            end
        end
    end
    if (z.released) then press = nil; end
    if (z.swipe == 'left') then D.group = D.group % #gs + 1; K.haptic('light');
    elseif (z.swipe == 'right') then D.group = (D.group - 2) % #gs + 1; K.haptic('light');
    elseif (z.swipe == 'up') then return 'full'; end
    return nil;
end

-------------------------------------------------------------------------------- the command deck (round 13)
-- Swiped up from the dock: every action of the job in the dock's own look, as a sheet over the picture's foot -
-- not the band's grid. Chips across the top choose the group (Favourites or Suggested, Weapon skills, Abilities,
-- Pet, each kind of Magic); the grid scrolls; a tap runs the action, a long press keeps it in (or out of)
-- Favourites, as on the dock. A swipe down (or the grabber) puts it away. -> 'close' when put away.
D.deck_group = 1;
local deck_press = nil;
-- the deck's height: its header and chips and the chosen group's rows (at most room; the HUD stays clear above it)
function D.deck_height(ctx, w, compact, room)
    local gs = groups(ctx, 999);
    local g = gs[math.min(D.deck_group, #gs)] or { slots = {} };
    local cols = math.max(4, math.min(8, math.floor((w - 24) / (compact and 84 or 96))));
    local cw = (w - 24) / cols;
    local r = math.min(cw * 0.5 - 12, compact and 25 or 29);
    local rows = math.max(1, math.ceil(#(g.slots or {}) / cols));
    local want = 48 + 42 + rows * (2 * r + 42) + 10;
    return math.floor(math.max(math.min(room, 200), math.min(room, want)));
end
function D.draw_deck(ctx, dl, x, y, w, h)
    local gs = groups(ctx, 999);
    if (D.deck_group > #gs) then D.deck_group = 1; end
    local g = gs[D.deck_group];
    local me = ctx.party and ctx.party[1] or {};
    local tp, mp = me.tp or 0, me.mp or 0;
    local now = G.now();
    K.glass(dl, x, y, w, h, K.R.sheet, 'thick', 3);
    -- the grabber, the title, TP / MP on the right
    K.rect(dl, x + w * 0.5 - 18, y + 6, 36, 5, K.alpha(C.grab, 110), 2.5);
    local zh = K.zone('##fu_deck_head', x, y, w, 44);
    K.text(dl, x + 16, y + 16, 20, C.label, 'Commands', 'bold');
    local info = 'TP ' .. tp .. '   MP ' .. mp;
    K.text_r(dl, x + w - 16, y + 20, 13, tp >= 1000 and C.yellow or C.label2, info, 'semibold');
    if (zh.swipe == 'down' or K.hit(zh, 'tap', x + w * 0.5 - 48, y, 96, 24)) then return 'close'; end
    -- the groups
    local items = {};
    for i, gg in ipairs(gs) do items[i] = { label = gg.name }; end
    local cy0 = y + 48;
    local zc = K.zone('##fu_deck_chips', x + 12, cy0 - 4, w - 24, 40);
    local t = K.chips(dl, zc, K.scroll('fu_deck_chips'), x + 12, cy0, w - 24, 32, items, D.deck_group, C.chip_under);
    if (t and t ~= D.deck_group) then D.deck_group = t; K.scroll_reset('fu_deck_grid'); end
    -- the grid
    local gy = cy0 + 42;
    local gh = y + h - gy - 8;
    local cols = math.max(4, math.min(8, math.floor((w - 24) / (K.compact and 84 or 96))));
    local cw = (w - 24) / cols;
    local r = math.min(cw * 0.5 - 12, K.compact and 25 or 29);
    local ch = 2 * r + 42;
    local slots = g.slots or {};
    local rows = math.ceil(#slots / cols);
    local z = K.zone('##fu_deck_grid', x, gy, w, gh);
    local s = K.scroll('fu_deck_grid');
    local off = K.scroll_apply(s, z, 'y', rows * ch + 8 - gh);
    K.clip(dl, x, gy, w, gh);
    if (#slots == 0) then
        K.text_c(dl, x, gy + 30, w, 14, C.label3, g.suggested and 'Long press any action to keep it here' or 'Nothing here', 'semibold');
    end
    for i, sl in ipairs(slots) do
        local col, row = (i - 1) % cols, math.floor((i - 1) / cols);
        local tx, ty = x + 12 + col * cw, gy + row * ch - off;
        if (ty + ch > gy and ty < gy + gh) then
            -- (round 15) a cell cut by the grid's edge: its finger area only the part in sight
            local hy0 = math.max(ty, gy);
            local hh0 = math.min(ty + ch, gy + gh) - hy0;
            local cx, ccy = tx + cw * 0.5, ty + r + 6;
            local left, frac, short = state(sl, tp, mp);
            local down = K.hit(z, 'press', tx, hy0, cw, hh0);
            local dim = short or left > 0 or sl.gone;
            local pr = down and (r - 2) or r;
            K.circle(dl, cx, ccy + 1.5, pr + 1, K.alpha(C.shade, 70));
            if (Art) then Art.disc(dl, sl.k, sl.name, cx, ccy, pr, (left > 0) and D.COOL_A or dim);
            else K.circle(dl, cx, ccy, pr, C.elevated); K.glyph(dl, (sl.k == 'ws') and 'sword' or (sl.k == 'ma') and 'sparkle' or 'bolt', cx, ccy, pr, C.label, 1.8); end
            if (sl.k == 'cmd') then gear_badge(dl, sl, cx, ccy, pr); end
            if (down) then K.circle(dl, cx, ccy, pr, K.alpha(C.shade, 70)); end
            if (left > 0) then cooldown(dl, cx, ccy, r, frac, left, 15); end
            if (sl.k == 'ws') then
                K.circle(dl, cx, ccy, r + 1.5, K.alpha(C.ring, 30), false, 2.5);
                tp_ring(dl, cx, ccy, r + 1.5, tp, 2.5);
            else
                K.circle(dl, cx, ccy, r, K.alpha(C.ring, 26), false, 1);
            end
            pcall(D.marks, dl, sl, cx, ccy, r);   -- (r17r)
            K.text_c(dl, tx, ccy + r + 6, cw, 11, sl.gone and C.label3 or (dim and C.label2 or C.label), K.fit(sl.name or '?', 11, cw - 6, 'semibold'), 'semibold');
            local sub = (sl.k == 'ma' and (sl.mp or 0) > 0) and ((sl.mp) .. ' MP') or ((sl.k == 'ws') and 'Weapon skill') or ((left > 0) and 'Recast') or 'Ready';
            K.text_c(dl, tx, ccy + r + 21, cw, 10, (sl.k == 'ma' and (sl.mp or 0) > mp) and C.red or C.label3, sub, 'regular');
            -- the touch: as the dock's
            if (z.active and not z.moved and K.inside(z.press, tx, hy0, cw, hh0)) then
                if (deck_press == nil or deck_press.i ~= i or deck_press.g ~= D.deck_group) then deck_press = { i = i, g = D.deck_group, t0 = now }; end
                if (not deck_press.fired and now - deck_press.t0 >= 0.5) then deck_press.fired = true; toggle_fav(ctx, sl, g.favs); end
            end
            if (K.hit(z, 'tap', tx, hy0, cw, hh0)) then
                local fired = deck_press and deck_press.fired and deck_press.i == i;
                deck_press = nil;
                if (not fired) then
                    if (sl.gone) then flash(sl.name .. ': not this job', C.label2); K.haptic('warning');
                    elseif (left > 0) then flash(sl.name .. ' · ' .. left .. 's', C.orange); K.haptic('warning');
                    elseif (short) then flash(sl.name .. ((sl.k == 'ws') and ' · TP ' .. tp or ' · not enough'), C.orange); K.haptic('warning');
                    else
                        local cmd = command(sl);
                        if (cmd) then K.haptic('medium'); G.cmd(cmd); if (D.flog) then pcall(D.flog, 'deck: ' .. cmd); end end
                    end
                end
            end
        end
    end
    K.unclip(dl);
    K.scrollbar(dl, x + w - 6, gy, gh, off, rows * ch + 8);
    if (z.released) then deck_press = nil; end
    -- the flash (a reason, an added favourite) over the grid's foot
    if (D.flash and now < D.flash.till) then
        local ft = D.flash.text;
        local fw = math.min(w - 40, K.tw(ft, 13, 'semibold') + 28);
        local fx, fy = x + (w - fw) * 0.5, y + h - 44;
        K.surface(dl, fx, fy, fw, 30, 15, 240, 1);
        K.text_c(dl, fx, K.vc(fy, 30, 13), fw, 13, D.flash.col, K.fit(ft, 13, fw - 16, 'semibold'), 'semibold');
    end
    return nil;
end

-------------------------------------------------------------------------------- the band (round 14)
-- Onzozo (7 Dec): "a multi row (like iOS native emoji selections) band slides up from the bottom or from the top of the
-- already slid out dpad and face drawer that has the shortcuts available that have been defaulted from our bands
-- logic, but also searchable editable small icons just like the emojis. You can pin the band".
-- Small round icons in sections that run across (filled down, then along, as iOS's emoji keyboard), a strip of the
-- sections' glyphs along the foot (a tap goes there; the one in view lit), a search field and Edit along the top.
-- Frequent first: your Favourites (else the job's Suggested) and what you use most. Each icon: its picture, the
-- recast as a sweep with the seconds, TP as a ring round a weapon skill (gold at 1000), dim when not ready.
-- Collapsed: one row of Frequent, the picture kept clear. A tap runs the game's own command; a long press goes to
-- Edit (the icons wobble: a tap on one of yours takes it out, on any other adds it); Done ends it.
-- The last section, Utility, is the utility row's (gone with the pad): Type, Run, the utility addon's four slots
-- (Sneak, Invisible, the warp item ...), Mount, Trusts, the Map, Sound reset, Mute, Full UI off.
D.board = { x = 0, edit = false, query = '', uses = {}, cat = 1, page = 1 };
local CAT_GLYPH = { Frequent = 'star', ['Weapon skills'] = 'sword', Abilities = 'bolt', Pet = 'paw', White = 'shield', Black = 'sparkle',
    Songs = 'music', Ninjutsu = 'hand', Summoning = 'crown', Blue = 'globe', Geomancy = 'map', Utility = 'sliders', Results = 'search' };

local function util_items(ctx)
    local out = {};
    local function add(name, glyph, fn, extra)
        local it = { k = 'util', name = name, glyph = glyph, fn = fn };
        if (extra) then for kk, v in pairs(extra) do it[kk] = v; end end
        out[#out + 1] = it;
    end
    local P = xi and xi.panel or {};
    local slots = {};
    if (P.utility_slots) then local ok, t = pcall(P.utility_slots); if (ok and type(t) == 'table') then slots = t; end end
    add('Type', 'keyboard', function () if (ctx.compose) then ctx.compose(''); end end);
    add('Command', 'slash', function () if (ctx.compose) then ctx.compose('/'); end end);   -- (jobicons lane) an empty "/" line
    add('Run', 'chevron_u', function () if (P.utility_press) then pcall(P.utility_press, 0, 'run'); end end, { lit = slots.run == true });
    for i = 1, 4 do
        local sl = slots[i];
        if (sl and sl.label and sl.label ~= '') then
            add(sl.label, 'sparkle', function () if (P.utility_press) then pcall(P.utility_press, i, 'tap'); end end, { left = math.ceil(sl.cd or 0), lit = sl.lit, warn = sl.warn });
        end
    end
    add('Mount', 'mount', function () if (P.utility_press) then pcall(P.utility_press, 0, 'mount'); end end);
    add('Trusts', 'people', function () if (ctx.pop_open) then ctx.pop_open('Trusts'); end end);
    -- (fullui-map) our Map page where the floating layout has it; else the current area's map (the game's /map)
    add('Map', 'map', function () if (ctx.pop_open and ctx.pages and ctx.pages.Map) then ctx.pop_open('Map'); else G.cmd('/map'); end end);
    add('Sound reset', 'sync', function () if (P.sound_reset) then pcall(P.sound_reset); end end);
    local muted = false;
    if (P.mute) then local ok, m = pcall(P.mute); muted = ok and m == true; end
    add(muted and 'Unmute' or 'Mute', 'bell', function () if (P.mute) then pcall(P.mute, not muted); end end, { lit = muted });
    -- (Kraken UI, Onzozo 13 Dec: "only one menu to control it") the mode is changed in the Kraken UI menu only
    add('Kraken UI', 'power', function ()
        local mm = xi and xi.panel and xi.panel.mode_menu;
        local okm, shown = false, false; if (type(mm) == 'function') then okm, shown = pcall(mm, 'the band\'s Utility'); end
        if (not (okm and shown)) then G.cmd('/ui'); end
    end);
    return out;
end

-- the sections: { name, items, page = i (a page of yours), glyph }: your pages first (the one in view filled with what
-- you use most while it is the job's Suggested set), then every action by kind. (fullui-tray) No query any more: the
-- search is xi_ui_find's, over the keyboard
local function page_items(pg)
    local items = {};
    local by_p = {};
    for _, f in ipairs(pg) do by_p[#by_p + 1] = f; end
    table.sort(by_p, function (a, b) return (a.p or 999) < (b.p or 999); end);
    for _, f in ipairs(by_p) do items[#items + 1] = resolve(f); end
    return items;
end
-- (hot-heat) the board's sections built once a frame (three callers a frame rebuilt every group's slots each time): kept
-- for the rest of the frame (fullui's G.frame_begin .. G.frame_end); between frames (a test, a command) built afresh
local bs_frame, bs_ctx, bs_val = -1, nil, nil;
local board_sections_build;
local function board_sections(ctx)
    if (G.in_frame and G.in_frame() and bs_val ~= nil and bs_frame == K.frame_no and bs_ctx == ctx) then return bs_val; end
    local v = board_sections_build(ctx);
    if (G.in_frame and G.in_frame()) then bs_frame, bs_ctx, bs_val = K.frame_no, ctx, v; else bs_val = nil; end
    return v;
end
board_sections_build = function (ctx)
    local gs = groups(ctx, 999);
    local book = D.book(ctx);
    local out = {};
    for pi, pg in ipairs(book.pages) do
        local items;
        if (pi == book.cur) then
            local g = gs[1] or { slots = {} };
            items = {};
            for _, sl in ipairs(g.slots or {}) do items[#items + 1] = sl; end
            local seen = {};
            for _, sl in ipairs(items) do seen[sl.k .. ':' .. (sl.name or '')] = true; end
            local used = {};
            for key, n in pairs(D.board.uses) do used[#used + 1] = { key, n }; end
            table.sort(used, function (a, b) return a[2] > b[2]; end);
            for _, u in ipairs(used) do
                if (#items >= 16 or g.own or pi > 1) then break; end   -- (the base: an arranged tray is the player's alone)
                if (not seen[u[1]]) then
                    local k, name = u[1]:match('^([^:]+):(.*)$');
                    local sl = k and lookup(k, name);
                    if (sl) then items[#items + 1] = sl; seen[u[1]] = true; end
                end
            end
        else
            items = page_items(pg);
        end
        out[#out + 1] = { name = pg.name, items = items, favs = true, page = pi, glyph = (pi == 1) and 'star' or 'dots_grid' };
    end
    for i, g in ipairs(gs) do if (i > 1) then out[#out + 1] = { name = g.name, items = g.slots or {} }; end end
    -- (r17f1) no Utility section (Onzozo: run, mount, check, the warp ring, trusts "not necessary" in the tray): typing is the
    -- round chat button and a bubble; Full UI off, Sound reset and Mute are rows in Menu > Layout; Mount and Trusts in the Menu
    if (D.utility_section) then out[#out + 1] = { name = 'Utility', items = util_items(ctx) }; end
    return out;
end
-- the section of the page in view
function D.cur_section(ctx, secs)
    local book = D.book(ctx);
    for _, s in ipairs(secs) do if (s.page == book.cur) then return s; end end
    return secs[1];
end
-- (fullui-tray) the pages: to one (a swipe on the tray wraps round), a new one, its name, its place, away
local function to_page(ctx, i)
    local key = raw_key(ctx);
    local book = sync(key);
    P.go(book, i);
    D.favs[key] = book.pages[book.cur];
    D.alias[key] = D.favs[key];
    suggest = {};
    changed();
    return book.cur;
end
function D.page_go(ctx, i) return to_page(ctx, i); end
function D.page_step(ctx, d) local b = D.book(ctx); if (#b.pages < 2) then return b.cur; end K.haptic('light'); return to_page(ctx, b.cur + d); end
function D.page_add(ctx, name)
    local book = D.book(ctx);
    local i, why = P.add(book, name);
    if (not i) then flash(why, C.orange); K.haptic('warning'); return nil, why; end
    return to_page(ctx, i);
end
function D.page_rename(ctx, i, name)
    local ok, why = P.rename(D.book(ctx), i, name);
    if (not ok) then flash(why, C.orange); K.haptic('warning'); return false, why; end
    changed();
    return true;
end
function D.page_move(ctx, i, to)
    local book = D.book(ctx);
    local ok, why = P.move(book, i, to);
    if (ok) then K.haptic('light'); return to_page(ctx, book.cur) ~= nil; end
    return false, why;
end
function D.page_remove(ctx, i)
    local book = D.book(ctx);
    local ok, why = P.remove(book, i);
    if (not ok) then flash(why, C.orange); K.haptic('warning'); return false, why; end
    D.favs[raw_key(ctx)] = nil; D.alias[raw_key(ctx)] = nil;   -- (re-aliased to the page now in view)
    to_page(ctx, book.cur);
    return true;
end
D.board_sections = board_sections;   -- (r17f1) the tests read it

-- (round 15) icons ~40 pt (r 20 / 18 on the cover), a label under each only when labels are on (Layout: the expanded
-- band's labels; the collapsed row over the pad's clusters never has them)
-- (round 17, step 1) smaller, like the emoji keyboard's: 36 pt icons on a 46 pt pitch on the cover, 38 on 48 inside,
-- a square cell; with names on the cell is 12 pt taller. More rows: 4 / 5 upright, 3 / 4 turned
-- (hud review) names whole, on two lines: the cell 22 pt taller with names on. large_*: Layout > Text on the picture > Large
D.ICON = { cover = { r = 18, pitch = 46 }, inner = { r = 19, pitch = 48 }, large_cover = { r = 21, pitch = 60 }, large_inner = { r = 22, pitch = 62 } };
D.LABEL_H = 22;
-- a tile's name in w pt: { line, line }, size. Whole on up to two lines when every word fits its line (a point smaller if
-- that is what it takes), else the tray's short form, else cut. Kept: the same few names every frame
D.labels_kept, D.labels_n = {}, 0;
function D.label(nm, short, size, w)
    local key = nm .. '|' .. tostring(short) .. '|' .. size .. '|' .. math.floor(w);
    local got = D.labels_kept[key];
    if (got) then return got[1], got[2]; end
    local ls, sz = nil, size;
    for s = size, size - 1, -1 do
        local fits = true;
        for word in nm:gmatch('%S+') do if (K.tw(word, s, 'semibold') > w) then fits = false; end end
        local l = fits and K.wrap(nm, s, w, 'semibold') or nil;
        if (l and #l > 0 and #l <= 2) then ls, sz = l, s; break; end
    end
    if (ls == nil) then ls = { K.fit(short or nm, size, w, 'semibold') }; end
    if (D.labels_n > 400) then D.labels_kept, D.labels_n = {}, 0; end
    D.labels_kept[key] = { ls, sz }; D.labels_n = D.labels_n + 1;
    return ls, sz;
end
local function board_geo(compact, land, labels)
    local g = D.ICON[(K.hud_large and 'large_' or '') .. (compact and 'cover' or 'inner')];
    local cw = g.pitch;
    local ch = g.pitch + (labels and D.LABEL_H or 0);
    return g.r, cw, ch;
end
D.board_geo = board_geo;
local function board_rows(compact, land)
    if (land) then return compact and 3 or 4; end
    -- (hud review) D.rows_cap (xi_ui_float's board_rect): the whole rows that fit between the buffs and the side pair
    return math.min(compact and 4 or 5, D.rows_cap or 5);
end
D.board_rows = board_rows;
-- (r17f, Onzozo on THF: "4 abilities there, and then a bunch of space to the right ... just center it, and as it expands
-- it can go wide") the collapsed row's own width for its items: the icons, the side inset and the chevron; the caller
-- centres it and caps it at the screen (then it scrolls as before)
function D.row_width(ctx, compact, land, labels)
    local okS, secs = pcall(board_sections, ctx);
    local cs = okS and secs and D.cur_section(ctx, secs) or nil;
    local n = (cs and #cs.items) or 0;
    local _, cw = board_geo(compact, land, labels);
    local okL, lay = pcall(D.layout, ctx);
    D.tray_rows = (okL and lay.own) and lay.rows or 1;
    if (okL and lay.own) then return 6 + math.max(lay.cols, 3) * cw + 6, lay.n; end   -- (the grid: as wide as its last used column; (hot-edges) no chevron column)
    return 6 + math.max(n, 3) * cw + 6, n;   -- (three at least: the hint text of an empty row fits)
end
-- the band's height: collapsed one row; expanded the top bar, the section's title, its grid and the glyph strip
function D.board_height(compact, expanded, land, labels)
    local r, cw, ch = board_geo(compact, land, labels);
    if (not expanded) then return ch * (D.tray_rows or 1) + 10; end   -- (the base: one to three rows)
    -- (round 17d, Onzozo: "a big mostly empty box when a section has one row") the grid only as tall as the page in view
    -- needs (its rows, up to the limit; the last draw's count, D.board.rows_used), eased when a swipe changes it
    local lim = board_rows(compact, land);
    local rows = math.max(1, math.min(lim, D.board.rows_used or lim));
    local eased = K.spring('fu_band_rows', rows, 0.25, 0.95);
    if (type(eased) ~= 'number' or eased ~= eased) then eased = rows; end
    return math.floor(D.BOARD_CHROME + math.max(1, math.min(lim, eased)) * ch + 0.5);
end
-- the open band's chrome: 4 + the top bar 40 + the section's title 20 + the glyph strip 34 + 2
D.BOARD_CHROME = 100;

-- (round 17, step 1) the hold callout, as the emoji keyboard's: the icon larger in a bubble over the finger, its name
-- and what stops it (recast, MP, TP) under it. Held 0.45 s: shown while the finger stays; the lift runs nothing.
local function callout_detail(it, tp, mp, left, short)
    if (it.gone) then return 'Not this job', C.label3; end
    if (left and left > 0) then return 'Ready in ' .. ((left >= 60) and (math.floor(left / 60) .. 'm ' .. (left % 60) .. 's') or (left .. 's')), C.orange; end
    if (it.k == 'ws') then return (tp >= 1000) and ('TP ' .. tp) or ('TP ' .. tp .. ' / 1000'), (tp >= 1000) and C.yellow or C.orange; end
    if (it.k == 'ma' and (it.mp or 0) > 0) then return 'MP ' .. it.mp, short and C.orange or C.tint; end
    if (it.k == 'util') then return 'Utility', C.label2; end
    return (it.k == 'pet') and 'Pet command' or 'Ability', C.label2;
end
-- (r17r1, Onzozo: "I need ability and spell descriptions somewhere") a hold's lift opens the action's own card
-- (xi_ui_detail: the game's description, costs, times, recast now); never the action itself
local okDt, Dt = pcall(require, 'xi_ui_detail');
if (not okDt or type(Dt) ~= 'table') then Dt = nil; end
D.Detail = Dt;
function D.hold_lift(hd)
    if (Dt == nil or hd == nil or hd.it == nil or (D.board and D.board.edit)) then return; end
    local ok = Dt.open(hd.it);
    if (ok and D.flog) then pcall(D.flog, 'band: card ' .. tostring(hd.it.name)); end
end
-- drawn last of all of ours (xi_ui_float calls D.flush_callout after the stacks): nothing of ours over the finger's bubble
D.pending = nil;
function D.draw_callout(ctx, dl, it, cx, cy, r, bx0, bx1, tp, mp) D.pending = { ctx, it, cx, cy, r, bx0, bx1, tp, mp }; end
function D.flush_callout(dl)
    local p = D.pending;
    D.pending = nil;
    if (p == nil) then D.callout_rect = nil; return; end
    D.paint_callout(p[1], dl, p[2], p[3], p[4], p[5], p[6], p[7], p[8], p[9]);
end
function D.paint_callout(ctx, dl, it, cx, cy, r, bx0, bx1, tp, mp)
    local left, short = 0, false;
    if (it.k ~= 'util') then local l2, _, s2 = state(it, tp, mp); left, short = l2, s2; end
    local name = it.name or '?';
    local det, dcol = callout_detail(it, tp, mp, left, short);
    local R = math.floor(r * 1.35);
    local w = math.max(2 * R + 24, math.min(260, math.max(K.tw(name, 14, 'semibold'), K.tw(det, 12, 'semibold')) + 28));
    local h = 2 * R + 14 + 18 + 16 + 10;
    local x = math.max(bx0 + 4, math.min(bx1 - 4 - w, cx - w * 0.5));
    local y = cy - r - 10 - h;
    if (y < 4) then y = 4; end
    K.surface(dl, x, y, w, h, 16, 246, 3);
    -- the tail down to the finger's icon
    local tx = math.max(x + 18, math.min(x + w - 18, cx));
    dl:AddTriangleFilled({ tx - 9, y + h - 1 }, { tx + 9, y + h - 1 }, { tx, y + h + 8 }, K.alpha(C.surface, 246));
    local icy = y + 8 + R;
    if (it.k == 'util') then
        K.circle(dl, x + w * 0.5, icy, R, it.lit and K.fade(C.tint, 0.9) or C.fill_b);
        K.glyph(dl, it.glyph or 'dot', x + w * 0.5, icy, R * 1.2, C.label, 1.8);
    elseif (Art) then Art.disc(dl, it.k, it.name, x + w * 0.5, icy, R, it.gone or short or left > 0);
    else K.circle(dl, x + w * 0.5, icy, R, C.elevated); end
    K.text_c(dl, x, y + 2 * R + 14, w, 14, C.label, K.fit(name, 14, w - 16, 'semibold'), 'semibold');
    K.text_c(dl, x, y + 2 * R + 14 + 18, w, 12, dcol, K.fit(det, 12, w - 16, 'semibold'), 'semibold');
    D.callout_rect = { x, y, w, h + 8 };
end

local board_press = nil;
-- why an action cannot go now (nil: it can): not this job, its recast, TP or MP, no such item left
local function not_ready(it, tp, mp)
    if (it.k == 'util' or it.k == 'cmd') then return nil; end
    local left, _, short = state(it, tp, mp);
    if (it.gone) then return it.why or 'Not this job', C.label2; end
    if (left > 0) then return 'Ready in ' .. left .. 's', C.orange; end
    if (short) then return (it.k == 'ws') and ('TP ' .. tp) or 'Not enough MP', C.orange; end
    return nil;
end
D.not_ready = not_ready;
-- (fullui-tray) one way an action is run from the tray, the band and the search: the game's own command (never a packet);
-- a command slot's lines in order (P.Run: '/wait' between them; a line that fails stops the rest). -> true | false, why
local function run_item(ctx, it, tp, mp)
    if (it.k == 'util') then
        K.haptic('medium');
        if (D.flog) then pcall(D.flog, 'band: ' .. it.name); end
        pcall(it.fn);
        return true;
    end
    local why, col = not_ready(it, tp, mp);
    if (why) then flash(it.name .. ' · ' .. why, col); K.haptic('warning'); return false, why; end
    local key = it.k .. ':' .. (it.name or '');
    if (it.k == 'cmd') then
        local lines = P.lines(it);
        do   -- (Gear Builder tiles) the state the tap makes; the builder writes its own when asked
            local g, job = D.gear(it);
            if (g) then
                local okr, _, ask = pcall(GB.gear_ran, job, it.line, G.now());
                if (okr and ask) then local l2 = {}; for i, l in ipairs(lines) do l2[i] = l; end l2[#l2 + 1] = ask; lines = l2; end
            end
        end
        local st, err = P.Run.start(lines, G.cmd, G.now());
        if (st == 'failed') then flash(it.name .. ' · ' .. tostring(err), C.red); K.haptic('error'); return false, err; end
        K.haptic('medium');
        D.board.uses[key] = (D.board.uses[key] or 0) + 1;
        if (D.flog) then pcall(D.flog, ('band: command %s (%d lines)'):format(it.name or '?', #lines)); end
        return true;
    end
    local cmd = command(it);
    if (not cmd) then flash(it.name .. ' · cannot be used now', C.orange); K.haptic('warning'); return false, 'Cannot be used now'; end
    K.haptic('medium'); G.cmd(cmd);
    D.board.uses[key] = (D.board.uses[key] or 0) + 1;
    if (D.flog) then pcall(D.flog, 'band: ' .. cmd); end
    return true;
end
function D.run(ctx, it)
    local me = ctx.party and ctx.party[1] or {};
    return run_item(ctx, it, me.tp or 0, me.mp or 0);
end
function D.tick() if (P.Run.q) then local st, err = P.Run.tick(G.now()); if (st == 'failed') then flash('Command stopped · ' .. tostring(err), C.red); end end end

local function is_fav(ctx, it)
    for _, f in ipairs(D.favs[job_key(ctx)] or {}) do if (f.k == it.k and f.name == it.name) then return true; end end
    return false;
end

-- one icon: its picture (or a Utility glyph), recast, TP ring, name under it; the wobble and the badge while editing.
-- (round 15) on the small icons too: the TP ring counts the weapons' TP Bonus (xi_tp, meleeband's), a weapon skill that
-- can close an open skillchain window pulses green, a spell of the element a skillchain just made pulses violet with the
-- burst's seconds left; the label only when labels is true
local okxt, XT = pcall(require, 'xi_tp');
if (not okxt or type(XT) ~= 'table') then XT = nil; end
function D.tp_bonus()
    if (XT == nil or XT.bonus == nil) then return 0; end
    local function nm(slot) local ok, w = pcall(G.worn, slot); return (ok and w and w.name) or ''; end
    local ok, b = pcall(XT.bonus, nm(0), nm(1), nm(2), false);
    return (ok and tonumber(b)) or 0;
end
local NUKES = { 'Fir', 'Flare', 'Blizz', 'Freeze', 'Aer', 'Tornado', 'Ston', 'Quake', 'Thund', 'Burst', 'Water', 'Flood', 'Banish', 'Holy',
    'Comet', 'Drain', 'Aspir', 'Death', 'Meteor', 'Katon', 'Hyoton', 'Huton', 'Doton', 'Raiton', 'Suiton', 'Kaustra', 'Impact' };
local function nuke(name)
    if (name:find('helix', 1, true)) then return true; end
    if (name == 'Stoneskin') then return false; end
    for _, w in ipairs(NUKES) do if (name:find(w, 1, true) == 1) then return true; end end
    return false;
end
local function burst_left(it, now)
    local B = D.burst;
    if (B == nil or it.k ~= 'ma' or Art == nil or Art.element == nil or not nuke(it.name or '')) then return 0; end
    local left = 8 - (now - B.t);
    if (left <= 0) then return 0; end
    local el = Art.element(it.name or '');
    return (el and B.els[el]) and left or 0;
end
-- (r17r, Onzozo: "In the small menu, if I have the 4 axe weapon skills laid out, there's no way to tell between them
-- visually") every tile a short name, unique in the tray, by one rule for every kind:
--   the whole name if it fits; else its tier kept ("II", "IV", "Ni") and the words no sibling shares ("Raging Axe" beside
--   "Smash Axe": "Raging"); else the first such word cut with a stop ("Decimation": "Decim."); two the same: longer
--   prefixes, then the whole name fitted. D.shorts(names, maxw, size) -> { [name] = label }
local TIER_ROMAN = { I = true, II = true, III = true, IV = true, V = true, VI = true, VII = true };
local TIER_NIN = { Ichi = true, Ni = true, San = true, Go = true };
function D.tier(name)
    local base, t = tostring(name or ''):match('^(.-)%s+([IVX]+)$');
    if (base and TIER_ROMAN[t]) then return base, t; end
    base, t = tostring(name or ''):match('^(.-):%s*(%a+)$');
    if (base and TIER_NIN[t]) then return base, t; end
    return tostring(name or ''), nil;
end
local function words(s) local w = {}; for x in tostring(s):gmatch('[^%s:]+') do w[#w + 1] = x; end return w; end
function D.shorts(names, maxw, size)
    size = size or 9;
    local function fits(t) return K.tw(t, size, 'semibold') <= maxw; end
    local seen = {};
    for _, n in ipairs(names) do for _, w in ipairs(words((D.tier(n)))) do seen[w] = (seen[w] or 0) + 1; end end
    local function cut(word, tier, n)
        local t = (#word > n) and (word:sub(1, n) .. '.') or word;
        return t .. (tier and (' ' .. tier) or '');
    end
    local out, plan = {}, {};
    -- a family of tiers (Utsusemi: Ichi / Ni / San, Fire .. Fire VI) one form for all: the base as long as it fits with
    -- every tier the tray has of it ("Utsu. Ichi", "Utsu. Ni", "Utsu. San"; never a mix of cut and whole)
    local fam = {};
    for _, n in ipairs(names) do local b, t = D.tier(n); if (t) then fam[b] = fam[b] or {}; table.insert(fam[b], t); end end
    local fam_form = {};
    for b, ts in pairs(fam) do
        local has_plain = false; for _, n in ipairs(names) do if (n == b) then has_plain = true; end end
        if (#ts + (has_plain and 1 or 0) >= 2) then
            local function all_fit(form) for _, t in ipairs(ts) do if (not fits(form .. ' ' .. t)) then return false; end end return (not has_plain) or fits(form); end
            local pick = nil;
            if (all_fit(b)) then pick = b;
            else for k = math.min(#b - 1, 10), 3, -1 do local f = b:sub(1, k):gsub('[%s:]+$', '') .. '.'; if (all_fit(f)) then pick = f; break; end end end
            if (pick) then fam_form[b] = pick; end
        end
    end
    for _, n in ipairs(names) do
        local b0, t0 = D.tier(n);
        if (fam_form[b0]) then out[n] = t0 and (fam_form[b0] .. ' ' .. t0) or fam_form[b0]; end
    end
    for _, n in ipairs(names) do if (out[n] == nil) then
        local base, tier = D.tier(n);
        local own = {};
        for _, w in ipairs(words(base)) do if ((seen[w] or 0) <= 1) then own[#own + 1] = w; end end
        if (#own == 0) then own = words(base); end
        local cands = { n };
        if (tier) then cands[#cands + 1] = table.concat(words(base), ' ') .. ' ' .. tier; end
        cands[#cands + 1] = table.concat(own, ' ') .. (tier and (' ' .. tier) or '');
        cands[#cands + 1] = own[1] .. (tier and (' ' .. tier) or '');
        for k = 8, 3, -1 do cands[#cands + 1] = cut(own[1], tier, k); end
        plan[n] = cands;
        local pick = nil;
        for _, c in ipairs(cands) do if (fits(c)) then pick = c; break; end end
        out[n] = pick or cands[#cands];
    end end
    -- two the same: walk each of them on to its next candidate that fits and is free
    for _ = 1, 4 do
        local by, clash = {}, false;
        for _, n in ipairs(names) do local l = out[n]; by[l] = by[l] or {}; table.insert(by[l], n); end
        for l, ns in pairs(by) do
            if (#ns > 1) then
                clash = true;
                for j = 2, #ns do
                    local n = ns[j];
                    local base, tier = D.tier(n);
                    local alt = nil;
                    local ws_ = words(base);
                    local tries = { };
                    for k = 2, 6 do if (ws_[k]) then tries[#tries + 1] = ws_[k]:sub(1, 5) .. (tier and (' ' .. tier) or ''); end end
                    for k = 3, 8 do tries[#tries + 1] = cut(table.concat(ws_, ''), tier, k); end
                    tries[#tries + 1] = K.fit(n, size, maxw, 'semibold');
                    for _, c in ipairs(tries) do if (fits(c) and by[c] == nil and c ~= l) then alt = c; break; end end
                    out[n] = alt or (l:sub(1, math.max(1, #l - 1)) .. j);
                end
            end
        end
        if (not clash) then break; end
    end
    return out;
end
D.SHORT = {};
D.short_sig = nil;
-- the tray's labels, once for its whole set of names (every section and page: unique across the tray)
local function shorts_for(ctx, cw)
    local okS, secs = pcall(board_sections, ctx);
    local names, have = {}, {};
    if (okS and type(secs) == 'table') then
        for _, sc in ipairs(secs) do for _, it in ipairs(sc.items or {}) do
            local n = it.name;
            if (type(n) == 'string' and n ~= '' and not have[n]) then have[n] = true; names[#names + 1] = n; end
        end end
    end
    table.sort(names);
    local sig = math.floor(cw) .. '|' .. table.concat(names, '|');
    if (sig ~= D.short_sig) then D.SHORT = D.shorts(names, cw - 2, K.hud(9)); D.short_sig = sig; end
    return D.SHORT;
end
D.shorts_for = shorts_for;

-- (r17r) a weapon skill's skillchain properties as small corner dots (xi_ws: BG-wiki's data), each property's colour
local WSD = nil;   -- (loaded on first use: the phone's xi_ws)
-- (the theme's own tokens, looked up when drawn: no colour outside the token table)
local SC_TOK = {
    Light = 'label', Darkness = 'indigo', Fusion = 'orange', Fragmentation = 'pink', Gravitation = 'gray', Distortion = 'teal',
    Liquefaction = 'red', Scission = 'yellow', Reverberation = 'tint', Detonation = 'green', Induration = 'teal', Impaction = 'purple',
    Transfixion = 'label', Compression = 'indigo',
};
local EL_TOK = { Fire = 'red', Ice = 'teal', Wind = 'green', Earth = 'yellow', Thunder = 'purple', Water = 'tint', Light = 'label', Dark = 'indigo' };
local SC_COL = setmetatable({}, { __index = function (_, k) return C[SC_TOK[k] or 'label2']; end });
D.SC_COL = SC_COL;
function D.ws_props(name)
    if (WSD == nil) then local okws, w = pcall(require, 'xi_ws'); WSD = (okws and type(w) == 'table') and w or false; end
    if (not WSD or type(WSD.ws) ~= 'table') then return nil; end
    local p = WSD.ws[name or ''];
    return (type(p) == 'table' and #p > 0) and p or nil;
end
local function marks(dl, it, cx, cy, r)
    if (it.k == 'ws') then
        local p = D.ws_props(it.name);
        if (p) then
            local n = math.min(3, #p);
            for j = 1, n do
                local dx, dy = cx + r * 0.78 - (j - 1) * 5.5, cy + r * 0.78;
                K.circle(dl, dx, dy, 3.2, K.alpha(C.shade, 160));
                K.circle(dl, dx, dy, 2.4, SC_COL[p[j]] or C.label2);
            end
        end
    elseif (it.k == 'ma' or it.k == 'song') then
        local _, t = D.tier(it.name);
        if (t) then   -- the tier as a corner badge (I, II, ..., Ichi Ni San as 1 2 3)
            local tt = ({ Ichi = '1', Ni = '2', San = '3', Go = '5' })[t] or t;
            local ts = K.hud(8);
            local tw = K.tw(tt, ts, 'bold') + 6;
            local bx, by = cx + r * 0.62, cy - r * 0.95;
            local col = C[EL_TOK[(Art and Art.element and Art.element(it.name)) or ''] or 'indigo'];
            K.rect(dl, bx - tw * 0.5, by, tw, ts + 3, K.alpha(C.shade, 200), (ts + 3) * 0.5);
            K.stroke(dl, bx - tw * 0.5, by, tw, ts + 3, col, (ts + 3) * 0.5, 1);
            K.text_c(dl, bx - tw * 0.5, by + 1, tw, ts, C.label, tt, 'bold');
        end
    end
end
D.marks = marks;

local function board_icon(ctx, dl, it, cx, cy, r, cw, tp, mp, down, now, i, labels)
    local left, frac, short = 0, 0, false;
    if (it.k == 'util') then left = it.left or 0; else left, frac, short = state(it, tp + ((it.k == 'ws') and (D.bonus or 0) or 0), mp); end
    local dim = short or left > 0 or it.gone;
    if (D.board.edit) then cx = cx + math.sin(now * 18 + i * 1.7) * 1.2; cy = cy + math.cos(now * 15 + i) * 0.8; end
    local pr = down and (r - 2) or r;
    K.circle(dl, cx, cy + 1, pr + 0.5, K.alpha(C.shade, 60));
    if (it.k == 'util') then
        K.circle(dl, cx, cy, pr, it.lit and K.fade(C.tint, 0.9) or C.fill_b);
        K.glyph(dl, it.glyph or 'dot', cx, cy, pr * 1.2, C.label, 1.6);
        if (it.warn) then K.circle(dl, cx, cy, pr + 2, C.orange, false, 1.5); end
    elseif (Art) then Art.disc(dl, it.k, it.name, cx, cy, pr, (left > 0) and D.COOL_A or dim);
    else K.circle(dl, cx, cy, pr, C.elevated); K.glyph(dl, (it.k == 'ws') and 'sword' or (it.k == 'ma') and 'sparkle' or 'bolt', cx, cy, pr, C.label, 1.6); end
    if (it.k == 'cmd') then gear_badge(dl, it, cx, cy, pr); end
    if (down) then K.circle(dl, cx, cy, pr, K.alpha(C.shade, 70)); end
    if (left > 0) then
        if (it.k ~= 'util') then cooldown(dl, cx, cy, r, frac, left, K.hud(12));
        else
            K.circle(dl, cx, cy, pr, K.alpha(C.shade, 120));
            K.text_c(dl, cx - r, K.vc(cy - 7, 14, 12), 2 * r, 12, C.label, (left >= 60) and (math.floor(left / 60) .. 'm') or tostring(left), 'bold');
        end
    end
    if (it.k == 'ws') then
        local eff = tp + (D.bonus or 0);
        K.circle(dl, cx, cy, r + 1.5, K.alpha(C.ring, 30), false, 2);
        tp_ring(dl, cx, cy, r + 1.5, eff, 2);
        if ((D.bonus or 0) > 0 and eff < 1000) then arc(dl, cx, cy, r + 1.5, math.min(1, eff / 1000), K.fade(C.yellow, 0.5), 1); end
        if (D.chain_open and eff >= 1000) then   -- the closer: a skillchain window is open and this can go now
            local p = 0.5 + 0.5 * math.sin(now * 6);
            K.circle(dl, cx, cy, r + 4.5 + p * 1.5, K.fade(C.green, 0.55 + 0.4 * p), false, 2.2);
        end
    end
    local bl = burst_left(it, now);
    if (bl > 0 and left <= 0) then
        local p = 0.5 + 0.5 * math.sin(now * 7);
        K.circle(dl, cx, cy, r + 4 + p * 1.5, K.fade(C.purple, 0.55 + 0.4 * p), false, 2.2);
        local bs = K.hud(9);
        K.circle(dl, cx + r * 0.72, cy - r * 0.72, bs - 1.5, C.purple);
        K.text_c(dl, cx + r * 0.72 - 8, K.vc(cy - r * 0.72 - 6, 12, bs), 16, bs, C.label, tostring(math.ceil(bl)), 'bold');
    end
    if (it.k ~= 'util' and it.k ~= 'cmd' and it.k ~= 'page') then pcall(marks, dl, it, cx, cy, r); end
    if (labels) then   -- (hud review) the whole name, on two lines where it needs them; the short one only where it cannot fit
        local nm = it.name or it.label or '?';
        local ls, sz = D.label(nm, (it.k ~= 'util') and D.SHORT[nm] or nil, (labels == 2) and 9 or K.hud(9), cw - 2);
        for li, l in ipairs(ls) do
            K.text_c(dl, cx - cw * 0.5, cy + r + 3 + (li - 1) * (sz + 1), cw, sz, it.gone and C.label3 or C.label, l, 'semibold');   -- (r17r: the name stays readable while the icon dims)
        end
    end
    if (D.board.edit and it.k ~= 'util') then   -- the badge: minus on yours, plus on the rest
        local mine = is_fav(ctx, it);
        local bx, by = cx - r * 0.72, cy - r * 0.72;
        K.circle(dl, bx, by, 7, mine and C.red or C.green);
        dl:AddLine({ bx - 3.5, by }, { bx + 3.5, by }, C.label, 1.6);
        if (not mine) then dl:AddLine({ bx, by - 3.5 }, { bx, by + 3.5 }, C.label, 1.6); end
    end
end

-- x, y, w, h: the band's card; expanded: a page of the section and the strip (else one row). -> 'expand' / 'collapse' /
-- 'pin' / nil. labels: names under the icons (round 15: a setting; the row over the pad's clusters never has them).
-- (round 15, the audit: "closer to the emoji picker") expanded is a fixed grid, one section a page (a long section over
-- several), swiped across a page at a time, the section's title over the grid, the sections' glyphs along the foot
function D.icon(ctx, dl, it, cx, cy, r, cw, down, i, labels)   -- (the tray editor draws the same icons)
    local me = ctx.party and ctx.party[1] or {};
    local was = D.board.edit; D.board.edit = false;
    local ok, err = pcall(board_icon, ctx, dl, it, cx, cy, r, cw, me.tp or 0, me.mp or 0, down, G.now(), i or 1, labels);
    D.board.edit = was;
    if (not ok) then error(err, 0); end
end
function D.board_pages(secs, cols, rows)
    local pages = {};
    local per = math.max(1, cols * rows);
    for si, sec in ipairs(secs) do
        local n = math.max(1, math.ceil(#sec.items / per));
        for p = 1, n do
            local items = {};
            for i = (p - 1) * per + 1, math.min(#sec.items, p * per) do items[#items + 1] = sec.items[i]; end
            pages[#pages + 1] = { sec = si, name = sec.name, items = items, part = p, parts = n };
        end
    end
    return pages;
end
-- (round 17, step 2) Edit as iOS's own collection view (Layout -> iOS controls -> Lists): the sections side by side as
-- the emoji keyboard's, Frequent reordered by a drag (UICollectionView's own), a tap adds or removes as the drawn Edit
-- does, a hold's context menu (Add / Remove, Move to the start). Recasts and TP rings are not shown while editing.
local function item_key(it) return (it.k or '') .. ':' .. (it.name or ''); end
D.item_key = item_key;
function D.edit_sections(ctx, secs, Nat)
    local out, sig = {}, {};
    for si, sec in ipairs(secs) do
        local rows = {};
        for _, it in ipairs(sec.items) do
            if (it.k ~= 'util') then
                local fav = is_fav(ctx, it);
                local p = Nat and Nat.icon_path and Nat.icon_path(it.k, it.name);
                rows[#rows + 1] = { key = item_key(it), title = it.name or '?', image = p and ('file:' .. p) or 'sf:sparkles',
                    flags = fav and 'c' or '', menu = { { fav and 'Remove from Frequent' or 'Add to Frequent', fav and 'minus.circle' or 'plus.circle', fav and 'd' or '' },
                        { 'Move to the start', 'arrow.up.to.line', fav and '' or 'x' } } };
                sig[#sig + 1] = rows[#rows].key .. (fav and '*' or '');
            end
        end
        out[#out + 1] = { key = 's' .. si, title = sec.name or '', rows = rows };
    end
    return out, table.concat(sig, ',');
end
function D.edit_event(ctx, secs, e)
    local function find(key)
        for si, sec in ipairs(secs) do for _, it in ipairs(sec.items) do if (item_key(it) == key) then return it, si; end end end
    end
    if (e.kind == 'select') then
        local it, si = find(e[1] or '');
        if (it) then toggle_fav(ctx, it, secs[si] and secs[si].page ~= nil); end
    elseif (e.kind == 'menu') then
        local it, si = find(e[1] or '');
        local pick = tonumber(e[2]);
        if (it and pick == 1) then toggle_fav(ctx, it, secs[si] and secs[si].page ~= nil);
        elseif (it and pick == 2) then
            local favs = D.favs[job_key(ctx)] or {};
            for i, f in ipairs(favs) do if (f.k == it.k and f.name == it.name) then table.remove(favs, i); table.insert(favs, 1, f); break; end end
            if (D.on_change) then pcall(D.on_change); end
        end
    elseif (e.kind == 'order' and secs[tonumber(tostring(e[1]):match('^s(%d+)$') or 0)] and secs[tonumber(tostring(e[1]):match('^s(%d+)$'))].page == D.book(ctx).cur) then
        -- Frequent's new order (an action dragged in from another section joins it)
        local favs = {};
        for key in tostring(e[2] or ''):gmatch('[^,]+') do
            local it = find(key);
            if (it and #favs < MAXF) then favs[#favs + 1] = { k = it.k, name = it.name }; end
        end
        D.favs[job_key(ctx)] = favs;
        K.haptic('light');
        if (D.on_change) then pcall(D.on_change); end
    end
end
function D.draw_board(ctx, dl, x, y, w, h, expanded, labels)
    local B = D.board;
    local compact = K.compact;
    local me = ctx.party and ctx.party[1] or {};
    local tp, mp = me.tp or 0, me.mp or 0;
    local now = G.now();
    D.bonus = D.tp_bonus();
    local chain = ctx.chain and (now - ctx.chain.t) < 9.5 and ctx.chain or nil;
    D.chain_open = chain ~= nil and (now - chain.t) >= 3;
    local secs = board_sections(ctx);
    local book = D.book(ctx);
    local r, cw, ch = board_geo(compact, D.land, labels);
    if (labels) then local okS, eS = pcall(shorts_for, ctx, cw); D.short_err = (not okS) and tostring(eS) or nil; end
    D.pending = nil;
    K.glass(dl, x, y, w, h, K.R.sheet, 'thin', 2);
    local ret = nil;
    if (not expanded) then
        -- one row: the page in view, scrolling across; the chevron at the right end opens the rest. (fullui-tray) A swipe
        -- across a tray that does not scroll goes to the next page of yours (round), its dots under the chevron
        local items = D.cur_section(ctx, secs).items;
        local lay = D.layout(ctx);
        local grid = lay.own and lay.n > 0;
        if (grid) then items = {}; for p = 1, MAXF do if (lay.cells[p]) then lay.cells[p].p = p; items[#items + 1] = lay.cells[p]; end end end
        -- (hot-edges, Onzozo crossed out the tray's "^" and page dots) the row the whole tray: a swipe across goes to the next
        -- page, a swipe up opens the rest; their taps are the Kraken card's "Next tray page" and "All actions" rows
        local gx, gw = x + 6, w - 12;
        local n_fit = math.max(1, math.floor(gw / cw));
        if (not grid and #items > 0 and #items <= n_fit) then gx = x + 6 + math.floor((gw - #items * cw) * 0.5); end   -- (r17f) the icons centred in the row
        -- (hotfix, the cover mid-fight: 10 slots, the 9th's name cut and the 10th gone) more than fit: the slots that fit
        -- whole, spread over the row (the pitch a little wider), the rest a scroll away in whole slots (the offset snaps
        -- to a slot); never a half-drawn slot. pitch: the slots' spacing in the row
        local ncols = grid and math.min(lay.cols, D.COLS) or #items;
        local pitch = cw;
        if (ncols > n_fit) then pitch = gw / n_fit; end
        local cy = labels and (y + 6 + r) or (y + h * 0.5);
        if (grid) then cy = labels and (y + 6 + r) or (y + 5 + ch * 0.5); end
        local z = K.zone('##fu_band_row', x, y, w, h);
        local s = K.scroll('fu_band_row');
        local rcall = nil;
        if (B.hold and not z.active) then local hd = B.hold; B.hold = nil; D.hold_lift(hd); end   -- (r17r1) the lift: the card
        local span = ncols * pitch - gw;
        local off = K.scroll_apply(s, z, 'x', span);
        if (span > 0) then off = math.max(0, math.min(span, math.floor(off / pitch + 0.5) * pitch)); end   -- (hotfix) whole slots
        if (#book.pages > 1 and span <= 0) then
            if (z.swipe == 'left') then D.page_step(ctx, 1); elseif (z.swipe == 'right') then D.page_step(ctx, -1); end
        end
        local cy0, y0, h0 = cy, y, h;
        D.tile_rects = {};   -- (r17r1) this frame's tiles and their finger areas (the previews' hold and tap checks)
        D.slot_rects = {};   -- (hotfix) this frame's drawn slots, whole (the previews' fit check: inside the row and the screen)
        D.row_rect = { gx, y, gw, h };
        K.clip(dl, gx, y, gw, h);
        for i, it in ipairs(items) do
            local cx = gx + (i - 0.5) * pitch - off;
            if (grid) then   -- its place: the column across, the row down
                local col, row = (it.p - 1) % D.COLS, math.floor((it.p - 1) / D.COLS);
                cx = gx + (col + 0.5) * pitch - off;
                cy, y, h = cy0 + row * ch, y0 + 5 + row * ch, ch;
            end
            if (cx - pitch * 0.5 >= gx - 0.5 and cx + pitch * 0.5 <= gx + gw + 0.5) then   -- (hotfix) whole slots only
                D.slot_rects[#D.slot_rects + 1] = { cx - cw * 0.5, y, cw, h };
                -- (round 15) its finger area clipped to the row's, never under the chevron
                local tx, ty = math.max(gx, cx - cw * 0.5), y;
                local tw = math.min(gx + gw, cx + cw * 0.5) - tx;
                board_icon(ctx, dl, it, cx, cy, r, cw, tp, mp, tw > 0 and K.hit(z, 'press', tx, ty, tw, h), now, i, labels);
                if (tw > 0) then D.tile_rects[#D.tile_rects + 1] = { tx, ty, tw, h, it = it }; end
                if (tw > 0 and K.long(z, tx, ty, tw, h)) then B.hold = { key = (it.k or '') .. ':' .. (it.name or ''), it = it }; end   -- (round 17, step 1) the callout
                if (tw > 0 and B.hold and B.hold.key == (it.k or '') .. ':' .. (it.name or '') and z.active) then rcall = { it, cx, cy }; end
                if (B.preview_callout == i) then rcall = { it, cx, cy }; end
                if (tw > 0 and K.hit(z, 'tap', tx, ty, tw, h)) then run_item(ctx, it, tp, mp); end
            end
        end
        cy, y, h = cy0, y0, h0;
        K.unclip(dl);
        if (rcall) then D.draw_callout(ctx, dl, rcall[1], rcall[2], rcall[3], r, x, x + w, tp, mp); end
        if (#items == 0) then   -- (round 17, step 1: a hold is the callout's now) a tap opens the band in Edit
            K.text_c(dl, gx, K.vc(y, h, 12), gw, 12, C.label3, 'Tap to choose your actions', 'semibold');
            if (K.hit(z, 'tap', gx, y, gw, h)) then if (ctx.pages and ctx.pages.Tray and ctx.pop_open) then ctx.pop_open('Tray'); else B.edit = true; ret = 'expand'; end end
        end
        D.page_dots = nil;
        if (z.swipe == 'up') then ret = 'expand'; end
        if (z.swipe == 'down') then ret = 'collapse'; end
    else
        -- the top bar: the search field, Edit / Done, the pin, the chevron down
        local tz = K.zone('##fu_band_top', x, y, w, 40);
        local bw = 50;
        local sx, sw = x + 10, w - 10 - bw - 36 - 34 - 6;
        -- (fullui-tray, Onzozo: the field put "/fullui band" in the chat line and "warp" went out as /say) the field opens the
        -- search over the keyboard (xi_ui_find: iOS's bar as a search field, the results above it, nothing ever sent)
        K.rect(dl, sx, y + 7, sw, 28, C.fill, 14);
        K.glyph(dl, 'search', sx + 15, y + 21, 13, C.label2, 1.6);
        K.text(dl, sx + 28, K.vc(y + 7, 28, 13), 13, C.label2, K.fit('Search actions and items', 13, sw - 40));
        if (K.hit(tz, 'tap', sx, y, sw, 40)) then
            local okF, Find = pcall(require, 'xi_ui_find');
            if (okF and type(Find) == 'table') then Find.start(ctx); ret = 'collapse'; end
        end
        K.text_c(dl, x + w - 36 - bw, K.vc(y + 7, 28, 14), bw, 14, C.tint, B.edit and 'Done' or 'Edit', 'semibold');
        if (K.hit(tz, 'tap', x + w - 36 - bw, y, bw, 40) and not B.edit and ctx.pages and ctx.pages.Tray and ctx.pop_open) then ctx.pop_open('Tray'); ret = 'collapse';   -- (the base) Edit: the tray editor's page
        elseif (K.hit(tz, 'tap', x + w - 36 - bw, y, bw, 40)) then B.edit = not B.edit; if (not B.edit and D.on_change) then pcall(D.on_change); end end
        local px = x + w - 36 - bw - 34;
        K.glyph(dl, 'pin', px + 17, y + 21, 15, B.pinned and C.tint or C.label2, 1.6);
        if (K.hit(tz, 'tap', px, y, 34, 40)) then ret = 'pin'; end
        K.glyph(dl, 'chevron_d', x + w - 20, y + 21, 15, C.label2, 2);
        if (K.hit(tz, 'tap', x + w - 36, y, 36, 40) or tz.swipe == 'down') then ret = 'collapse'; B.edit = false; end
        -- the pages: a fixed grid of cols x rows, centred
        local rows = board_rows(compact, D.land);
        local gw = w - 16;
        local cols = math.max(1, math.floor(gw / cw));
        local gx = x + math.floor((w - cols * cw) * 0.5);
        local pages = D.board_pages(secs, cols, rows);
        local okN, Nat = pcall(require, 'xi_ui_native');
        local nat_edit = B.edit and okN and type(Nat) == 'table' and Nat.use('lists');
        B.page = math.max(1, math.min(#pages, math.floor(B.page or 1)));
        local ty0 = y + 40;
        -- (round 17d) the grid as tall as the band was sized for (D.board_height: the rows the page in view uses)
        local gy, gh = ty0 + 20, math.max(ch, math.min(rows * ch, h - D.BOARD_CHROME));
        if (nat_edit) then   -- (round 17, step 2) the grid as iOS's own (above); the drawn one not made
            for _, e in ipairs(Nat.take('band_edit')) do D.edit_event(ctx, secs, e); end
            local nsecs, sig = D.edit_sections(ctx, secs, Nat);
            Nat.list('band_edit', x + 4, ty0, w - 8, 20 + gh, 'grid', cw, true, sig, nsecs);   -- (r17f) sections one under another, each header its own line (paging side by side let headers print over each other)
            B.rows_used = rows;
            K.text_c(dl, x, gy + gh + 8, w, 11, C.label3, 'Drag to reorder Frequent \194\183 hold for more', 'semibold');
        else
        local z = K.zone('##fu_band_grid', x, ty0, w, 20 + gh);
        local drag = (z.active and z.moved and z.axis == 'x') and (z.tx or 0) or 0;
        if (z.swipe == 'left' and B.page < #pages) then B.page = B.page + 1; K.haptic('light');
        elseif (z.swipe == 'right' and B.page > 1) then B.page = B.page - 1; K.haptic('light'); end
        local pos = K.spring('fu_band_page', B.page, 0.3, 0.9);
        local pw = w;
        local off = (pos - 1) * pw - drag;
        local call = nil;
        if (B.hold and not z.active) then local hd = B.hold; B.hold = nil; D.hold_lift(hd); end   -- (r17r1) the lift: the card
        K.clip(dl, x + 2, ty0, w - 4, 20 + gh);
        for pi, pg in ipairs(pages) do
            local px0 = x + (pi - 1) * pw - off;
            if (px0 + pw > x and px0 < x + w) then
                local dx = px0 - x;
                -- the section's title, its part when it runs over pages
                local title = pg.name:upper() .. ((pg.parts > 1) and ('  ' .. pg.part .. '/' .. pg.parts) or '');
                K.text(dl, gx + dx + 4, ty0 + 4, 11, C.label2, title, 'semibold');
                for i, it in ipairs(pg.items) do
                    local col, row = (i - 1) % cols, math.floor((i - 1) / cols);
                    local tx, ty = gx + dx + col * cw, gy + row * ch;
                    local cx, cy = tx + cw * 0.5, labels and (ty + r + 2) or (ty + ch * 0.5);
                    local live = (pi == B.page) and drag == 0;
                    board_icon(ctx, dl, it, cx, cy, r, cw, tp, mp, live and K.hit(z, 'press', tx, ty, cw, ch), now, pg.sec * 100 + i, labels);
                    -- (round 17, step 1) a hold: the callout (Edit is the top bar's); in Edit a hold does nothing more
                    if (live and not B.edit and K.long(z, tx, ty, cw, ch)) then B.hold = { key = (it.k or '') .. ':' .. (it.name or ''), it = it }; end
                    if (live and B.hold and B.hold.key == (it.k or '') .. ':' .. (it.name or '') and z.active) then call = { it, cx, cy }; end
                    if (live and B.preview_callout == i) then call = { it, cx, cy }; end
                    if (live and K.hit(z, 'tap', tx, ty, cw, ch)) then
                        if (B.edit and it.k ~= 'util') then toggle_fav(ctx, it, secs[pg.sec] and secs[pg.sec].page == book.cur);
                        elseif (not B.edit) then run_item(ctx, it, tp, mp); end
                    end
                end
                if (#pg.items == 0) then K.text(dl, gx + dx + 8, gy + 8, 12, C.label3, secs[pg.sec] and secs[pg.sec].page and 'An empty page: Edit to fill it' or 'Nothing here', 'semibold'); end
            end
        end
        K.unclip(dl);
        if (call) then D.draw_callout(ctx, dl, call[1], call[2], call[3], r, x, x + w, tp, mp); end
        local cur = pages[B.page];
        B.cat = cur and cur.sec or 1;
        -- (fullui-tray) a page of yours in view is the one the tray shows
        local cs = secs[B.cat];
        if (cs and cs.page and cs.page ~= book.cur and not (z.active and z.moved)) then D.page_go(ctx, cs.page); end
        B.rows_used = cur and math.max(1, math.ceil(#cur.items / cols)) or rows;
        if (B.edit) then B.rows_used = rows; end   -- (editing: the whole grid, room to drag into)
        -- the strip: the sections' glyphs (a tap: that section's first page)
        local sy = gy + gh + 2;
        local n = #secs;
        local sp = math.min(40, (w - 20) / math.max(1, n));
        local sx1 = x + (w - sp * n) * 0.5;
        local sz = K.zone('##fu_band_strip', x, sy, w, 32);
        for i, sec in ipairs(secs) do
            local cx = sx1 + (i - 0.5) * sp;
            local on = (i == B.cat);
            if (on) then K.rect(dl, cx - 15, sy + 2, 30, 26, K.alpha(C.press_hi, 34), 13); end
            K.glyph(dl, sec.glyph or CAT_GLYPH[sec.name] or CAT_GLYPH[(sec.name or ''):match('^(%S+)') or ''] or 'dot', cx, sy + 15, 15, on and C.label or C.label2, 1.5);
            if (K.hit(sz, 'tap', cx - sp * 0.5, sy, sp, 32)) then
                for pi, pg in ipairs(pages) do if (pg.sec == i) then B.page = pi; break; end end
            end
        end
        -- the page dots of the section in view (a long one), at the strip's right
        if (cur and cur.parts > 1) then
            for k = 1, cur.parts do
                K.circle(dl, x + w - 14 - (cur.parts - k) * 8, ty0 + 10, (k == cur.part) and 2.6 or 2, (k == cur.part) and C.label or C.label3);
            end
        end
        end   -- (the drawn grid)
    end
    -- the flash (a reason, an added favourite) over the band's top
    if (D.flash and now < D.flash.till) then
        local ft = D.flash.text;
        local fw = math.min(w - 40, K.tw(ft, 13, 'semibold') + 28);
        local fx, fy = x + (w - fw) * 0.5, y - 36;
        K.surface(dl, fx, fy, fw, 28, 14, 240, 1);
        K.text_c(dl, fx, K.vc(fy, 28, 13), fw, 13, D.flash.col, K.fit(ft, 13, fw - 16, 'semibold'), 'semibold');
    end
    return ret;
end

return D;
