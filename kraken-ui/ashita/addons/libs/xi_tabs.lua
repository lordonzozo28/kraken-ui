--[[
  xi_tabs -- the job bands' five tabs in the Matte black look (addons/libs/xi_tabs.lua; Onzozo 2026-12-26: "do a fight (which
  is fight shortcuts) job abilities, magic, items, pet (hidden when no pet) and on the job abilities, lets cluster sub job
  abilities"). The same five on every job, made from the band's own pages and from what the character has (xi_usable):

    FIGHT           the band's fight page: weapon skills and what a fight wants, twelve in view
    JOB ABILITIES   all of the main job's, then the support job's in a group of their own with its name
    MAGIC           the main job's, then the support job's; no tab with no spells
    ITEMS           what can be used from the bag, with how many are left; then the profile's gear buttons and lockstyle
    PET             only while a pet is out: its commands and the abilities that need it

    X.tabs(K, pages, st, own) -> { { name, groups = { { label, abbr, list | draw, key } } } }
        own (a band that draws its own pages, at 99): fight, gear = draw; ja = { { label, draw } }; menus = { { name, label,
        pic, draw } }: each a button on MAGIC that opens it, with Back (a long list of spells gets such buttons too: X.kinds). A group's list is specs (xi_band's K.spec_tile), its draw
        a page's own draw(dl, x, y, w, rh, st)
  A spec may say tab = 'ja' | 'pet' | 'fight' | 'gear' for itself; a page drawn by hand is placed by its name (PAGE_TAB).
  Nothing changes under a finger: the tabs are kept while the screen is touched. They are worked out four times a second, and
  at once when the pet, the job, the level, the weapon or a buff changes. pages may be a function that gives them.
--]]
require('common');
local imgui = require('imgui');
local U = require('xi_util');
local V = require('xi_usable');

local X = { FULL = 12, SUB_SPELLS = 12, LONG = 24, open = {} };
local ME = '<me>';

local function set(l) local o = {}; for _, n in ipairs(l) do o[n] = true; end return o; end
-- abilities that do nothing without a pet: on PET, and only while one is out
local NEEDS_PET = set({ 'Reward', 'Spur', 'Run Wild', 'Snarl', 'Unleash', 'Familiar', 'Spirit Link', 'Spirit Bond', 'Steady Wing', 'Full Circle',
    'Lasting Emanation', 'Ecliptic Attrition', 'Life Cycle', 'Radial Arcana', 'Mending Halation', 'Concentric Pulse', 'Dematerialize',
    'Avatar\'s Favor', 'Apogee', 'Mana Cede', 'Astral Flow', 'Astral Conduit', 'Repair', 'Deactivate', 'Maintenance', 'Cooldown', 'Role Reversal',
    'Ventriloquy', 'Tactical Switch', 'Heady Artifice', 'Overdrive' });
X.NEEDS_PET = NEEDS_PET;
-- /pet commands: name, target, level, recast timer
local T = '<t>';
local PETS = {
    BST = { { 'Fight', T, 1 }, { 'Heel', ME, 10 }, { 'Stay', ME, 15 }, { 'Sic', T, 25, 102 }, { 'Snarl', ME, 45 }, { 'Spur', ME, 83 }, { 'Run Wild', ME, 93 }, { 'Leave', ME, 35 } },
    SMN = { { 'Assault', T, 1 }, { 'Retreat', ME, 1 }, { 'Release', ME, 1 } },
    PUP = { { 'Deploy', T, 1, 207 }, { 'Retrieve', ME, 10, 209 } },
    DRG = { { 'Restoring Breath', ME, 90, 239 }, { 'Smiting Breath', T, 90, 238 }, { 'Steady Wing', ME, 95, 70 }, { 'Dismiss', ME, 1, nil, true } },
};
local MANEUVERS = { 'Fire Maneuver', 'Ice Maneuver', 'Wind Maneuver', 'Earth Maneuver', 'Thunder Maneuver', 'Water Maneuver', 'Light Maneuver', 'Dark Maneuver' };
local PAGE_TAB = { JUGS = 'ja', STANCES = 'ja', PET = 'pet' };

---------------------------------------------------------------------------
-- The bag: what can be used from it (the inventory and the temporary items), and enchanted gear you are wearing
---------------------------------------------------------------------------
local MED = { 'potion', 'ether', 'elixir', 'remedy', 'echo drops', 'antidote', 'eye drops', 'holy water', 'panacea', 'catholicon', 'reraise', 'body boost',
    'mana boost', 'revitalizer', 'silent oil', 'prism powder', 'deodorizer', 'tincture', ' drink', 'gambir', 'salve', 'wing', 'vaccine', 'balm', 'icarus' };
local ROAD = { 'warp', 'glyph', 'teleport', 'recall' };
local KIT = { 'quiver', 'pouch', 'toolbag', 'card case', 'bolt case', 'cluster' };
local function has(n, l) for _, w in ipairs(l) do if (n:find(w, 1, true)) then return true; end end return false; end
-- medicines, warps, food and the rest, then what only opens into ammunition or tools
function X.item_rank(name)
    local n = name:lower();
    if (has(n, ROAD)) then return 2; end
    if (has(n, KIT)) then return 4; end
    if (has(n, MED)) then return 1; end
    return 3;
end
local bag = { at = -10, list = {} };
function X.items()
    local now = os.clock();
    if (now - bag.at < 1.0) then return bag.list; end
    bag.at = now;
    local out, by, seen = {}, {}, 0;
    pcall(function ()
        local inv, rm = AshitaCore:GetMemoryManager():GetInventory(), AshitaCore:GetResourceManager();
        local function add(it, worn)
            local r = rm:GetItemById(it.Id);
            local name = r and r.Name and U.clean(r.Name[1]) or nil;
            if (name == nil or name == '') then return; end
            seen = seen + 1;
            local kind, flags, tg = tonumber(r.Type) or 0, tonumber(r.Flags) or 0, tonumber(r.Targets) or 0;
            if (worn) then
                if ((kind ~= 4 and kind ~= 5) or bit.band(flags, 0x200) == 0) then return; end   -- (CanUse: a Warp Ring you are wearing)
            elseif (kind ~= 7 or bit.band(flags, 0x80) ~= 0) then return; end   -- (a spell scroll is not for a fight)
            local e = by[name];
            if (e == nil) then
                e = { n = name, count = 0, tgt = bit.band(tg, 32) ~= 0 and T or ME, worn = worn, at = #out + 1 };
                by[name] = e; out[#out + 1] = e;
            end
            e.count = e.count + math.max(1, tonumber(it.Count) or 1);
        end
        for _, b in ipairs({ 0, 3 }) do
            for i = 1, inv:GetContainerCountMax(b) or 0 do
                local it = inv:GetContainerItem(b, i);
                if (it ~= nil and it.Id ~= 0 and it.Id ~= 65535) then add(it, false); end
            end
        end
        for slot = 4, 15 do
            local e = inv:GetEquippedItem(slot);
            local index = e and tonumber(e.Index) or 0;
            if (index ~= 0) then
                local it = inv:GetContainerItem(math.floor(index / 256) % 256, index % 256);
                if (it ~= nil and it.Id ~= 0 and it.Id ~= 65535) then add(it, true); end
            end
        end
    end);
    if (seen == 0 and #bag.list > 0 and (bag.empty or 0) < 10) then bag.empty = (bag.empty or 0) + 1; return bag.list; end   -- (between zones the bag reads empty)
    bag.empty = 0;
    for _, e in ipairs(out) do e.rank = e.worn and 2 or X.item_rank(e.n); end
    table.sort(out, function (a, b) if (a.rank ~= b.rank) then return a.rank < b.rank; end if (a.n ~= b.n) then return a.n < b.n; end return a.at < b.at; end);
    bag.list = {};
    for _, e in ipairs(out) do
        bag.list[#bag.list + 1] = { t = 'item', n = e.n, tgt = e.tgt, label = e.n, item = e.n, badge = not e.worn and tostring(e.count) or nil, always = true };
    end
    return bag.list;
end
function X.forget() bag = { at = -10, list = {} }; X.open = {}; X.last = nil; end

---------------------------------------------------------------------------
-- Whose is it: the main job's, or only the support job's?
---------------------------------------------------------------------------
local OWNER = nil;
local function owner(name)
    if (OWNER == nil) then
        OWNER = {};
        for j, l in pairs(V.JA) do for _, a in ipairs(l) do local n = type(a) == 'table' and a[1] or a; OWNER[n] = OWNER[n] or {}; OWNER[n][j] = true; end end
        for j, l in pairs(V.SP_OF) do for _, n in ipairs(l) do OWNER[n] = OWNER[n] or {}; OWNER[n][j] = true; end end
    end
    return OWNER[name];
end
local function base(n) while (n ~= nil) do if (owner(n)) then return owner(n); end n = V.lower(n); end return nil; end
local function up(n)   -- (a waltz's lower tier belongs to the job that lists a higher one)
    local o = base(n);
    if (o ~= nil) then return o; end
    for _, tier in ipairs({ ' II', ' III', ' IV', ' V' }) do if (owner(n .. tier)) then return owner(n .. tier); end end
    return nil;
end
local function subs_ja(name, main, sub)
    local o = up(name);
    return o ~= nil and sub ~= nil and o[sub] == true and not o[main];
end
local function subs_ma(name, info)
    local only = false;
    pcall(function ()
        local id = U.spell_id(name);
        local req = AshitaCore:GetResourceManager():GetSpellById(id).LevelRequired;
        local m, s = tonumber(req[info.job + 1]) or -1, tonumber(req[info.sub + 1]) or -1;
        only = not (m > 0 and (m <= info.level or m > 99)) and s > 0 and s <= info.sublevel;
    end);
    return only;
end

-- Spells by what they are for, in the order they came: { { name, label, list } }, those with any
local KIND = {
    { 'HEALING', 'Healing', { 'Cure', 'Cura', 'Raise', 'Reraise', 'Arise', 'Poisona', 'Paralyna', 'Blindna', 'Silena', 'Stona', 'Viruna', 'Cursna', 'Erase', 'Esuna', 'Sacrifice', 'Full Cure' } },
    { 'WARP AND TELEPORT', 'Travel', { 'Warp', 'Escape', 'Retrace', 'Teleport', 'Recall', 'Tractor' } },
    { 'ENFEEBLING AND DARK', 'Enfeeble, dark', { 'Dia', 'Bio', 'Slow', 'Paralyze', 'Silence', 'Blind', 'Gravity', 'Addle', 'Distract', 'Frazzle', 'Sleep', 'Bind', 'Break', 'Dispel', 'Poison',
        'Inundation', 'Stun', 'Drain', 'Aspir', 'Absorb', 'Flash', 'Repose', 'Burn', 'Frost', 'Choke', 'Rasp', 'Shock', 'Drown', 'Impact', 'Death', 'Kaustra' } },
    { 'NUKES', 'Nukes', { 'Fire', 'Blizzard', 'Thunder', 'Stone', 'Water', 'Aero', 'Fira', 'Blizza', 'Thunda', 'Watera', 'Aera', 'Flare', 'Freeze', 'Burst', 'Quake', 'Flood', 'Tornado',
        'Banish', 'Holy', 'Comet', 'Meteor', 'Pyrohelix', 'Cryohelix', 'Ionohelix', 'Geohelix', 'Hydrohelix', 'Anemohelix', 'Luminohelix', 'Noctohelix' } },
    { 'SONGS ON THE ENEMY', 'On the enemy', { 'Foe', 'Horde', 'Battlefield', 'Carnage', 'Massacre', 'Magic Finale', 'Pining', 'Maiden' } },
    { 'INDI, AROUND YOU', 'Around you', { 'Indi-' } }, { 'GEO, PLACED', 'Placed', { 'Geo-' } },
};
function X.kind(n, job)
    if (n:find('Threnody', 1, true) or n:find('Lullaby', 1, true) or n:find('Elegy', 1, true)) then return 5; end
    if (job == 'BRD' and n:find('Carol', 1, true)) then return nil; end   -- (Fire Carol is a song)
    if (n == 'Stoneskin' or n:find(' Spikes', 1, true) or n:find('storm', 1, true)) then return nil; end   -- (not a Stone; Shock Spikes, Firestorm)
    for i, k in ipairs(KIND) do
        for _, w in ipairs(k[3]) do
            if (n:sub(1, #w) == w) then return i; end
        end
    end
    return nil;
end
function X.kinds(list, job)
    local by, out = {}, {};
    for _, t in ipairs(list) do
        local i = X.kind(t.n or '', job) or 0;
        local m = by[i];
        if (m == nil) then
            local k = KIND[i];
            m = { name = k and k[1] or (job == 'BRD' and 'SONGS' or 'BUFFS'), label = k and k[2] or (job == 'BRD' and 'Songs' or 'Buffs'), list = {} };
            by[i] = m; out[#out + 1] = m;
        end
        m.list[#m.list + 1] = t;
    end
    return out;
end

---------------------------------------------------------------------------
-- The tabs
---------------------------------------------------------------------------
local function key_of(t)
    if (t.t == 'ja' or t.t == 'sp' or t.t == 'pet') then return 'ja|' .. t.n; end
    if (t.t == 'fn' and type(t.label) == 'string' and owner(t.label)) then return 'ja|' .. t.label; end   -- (PUP's Activate, with what it chooses)
    if (t.t == 'fn') then return 'fn|' .. tostring(t.key or t.label); end
    if (t.t == 'lac') then return 'lac|' .. tostring(t.cmd); end
    return tostring(t.t) .. '|' .. tostring(t.n or '');
end
local function rows_of(p, st)
    local out = {};
    for r = 1, #p.rows do
        local specs = p.rows[r];
        if (type(specs) == 'function') then specs = specs(st); end
        for _, t in ipairs(specs or {}) do out[#out + 1] = t; end
    end
    return out;
end
local function is_sp(t) return t.sp == true or t.t == 'sp'; end

local function build(K, pages, st, own)
    local info = V.info();
    local main, sub = U.job_abbr(info.job) or '', U.job_abbr(info.sub);
    if (sub == '' or info.sub == 0) then sub = nil; end
    local pet = st.pet ~= nil;
    own = own or {};
    local function wants_pet(t) return t.tab == 'pet' or (t.t == 'pet' and t.needs_pet ~= false) or (t.n ~= nil and NEEDS_PET[t.n] == true); end

    -- every page's buttons, as this character can use them
    local lists, hand, edited, by_name = {}, {}, {}, {};
    for i, p in ipairs(pages) do
        if (p.slots ~= nil) then edited[#edited + 1] = p;
        elseif (p.rows ~= nil) then lists[#lists + 1] = { name = p.name, raw = rows_of(p, st) }; by_name[p.name] = lists[#lists];
        else hand[#hand + 1] = p; end
    end
    local function taker()   -- a button once
        local used = {};
        local function mark(l) V.mark(l, used); end
        local got = {};
        return function (t)
            if (t.t == 'top' or t.hint) then return nil; end
            local r = V.resolve(K, t, st, used);
            if (r == nil) then return nil; end
            local k = key_of(r);
            if (got[k]) then return nil; end
            got[k] = true;
            return r;
        end, mark;
    end

    -- JOB ABILITIES, MAGIC, PET, the gear buttons and the weapon skills, from every page and then from the job's own lists
    local ja, sp, sja, ma, sma, petl, gear, ws = {}, {}, {}, {}, {}, {}, {}, {};
    local take, mark = taker();
    for _, l in ipairs(lists) do mark(l.raw); end
    local tools, style = {}, nil;
    local function sort(t, page)
        local r = take(t);
        if (r == nil) then return; end
        if (wants_pet(r) or (page == 'PET' and pet and r.tab == nil)) then if (pet) then petl[#petl + 1] = r; end return; end
        if (r.t == 'ja' or r.t == 'sp') then
            if (subs_ja(r.n, main, sub)) then sja[#sja + 1] = r; elseif (is_sp(r)) then sp[#sp + 1] = r; else ja[#ja + 1] = r; end
        elseif (r.t == 'ma') then
            if (subs_ma(r.n, info)) then sma[#sma + 1] = r; else ma[#ma + 1] = r; end
        elseif (r.t == 'ws') then ws[#ws + 1] = r;
        elseif (r.tab == 'ja') then ja[#ja + 1] = r;
        elseif (r.t == 'lockstyle') then style = r;
        elseif (r.t == 'item') then return;   -- (the bag's own list has it)
        elseif (r.t == 'ra' or r.ra or r.ws) then return;   -- (on FIGHT)
        elseif (r.t == 'lac' and (r.cmd == 'warp' or r.cmd == 'unlock' or r.cmd == 'status')) then tools[#tools + 1] = r;
        else gear[#gear + 1] = r; end
    end
    for _, l in ipairs(lists) do for _, t in ipairs(l.raw) do sort(t, l.name); end end
    for _, t in ipairs(V.job_ja(main)) do sort(t); end
    if (sub ~= nil) then for _, t in ipairs(V.job_ja(sub, true, st)) do sort(t); end end
    if (own.menus == nil) then for _, t in ipairs(V.job_ma(K, main)) do sort(t); end end
    if (sub ~= nil) then
        for _, t in ipairs(V.job_ma(K, sub)) do if (#sma < X.SUB_SPELLS) then sort(t); end end
    end
    if (pet) then
        for _, j in ipairs({ main, sub }) do
            local lv = j == main and info.level or info.sublevel;
            for _, c in ipairs(PETS[j] or {}) do
                if (lv >= c[3] and (j == main or j ~= 'DRG')) then sort({ t = 'pet', n = c[1], tgt = c[2], timer = c[4], sp = c[5] }); end
            end
            if (j == 'PUP' and j ~= main) then for _, n in ipairs(MANEUVERS) do sort({ t = 'pet', n = n, tgt = ME, timer = 210, label = n:match('^%a+') }); end end
        end
    end
    for _, t in ipairs(sp) do ja[#ja + 1] = t; end
    for _, t in ipairs(tools) do gear[#gear + 1] = t; end
    gear[#gear + 1] = style or { t = 'lockstyle' };

    -- FIGHT: the band's fight page; a mage's own page first where there is no other
    local fight = {};
    do
        local get, mk = taker();
        local first = lists[1];
        local f = by_name.FIGHT;
        if (main == 'SMN' and pet and by_name.PACTS ~= nil) then f = by_name.PACTS; end
        local raw = {};
        if (f == nil) then f = first; elseif (first ~= f and f == by_name.FIGHT and first.name ~= 'PET') then
            local n = 0;   -- (six of its spells, then its fight page)
            mk(first.raw);
            for _, t in ipairs(first.raw) do if (n < 6) then local r = get(t); if (r ~= nil and not wants_pet(r)) then fight[#fight + 1] = r; n = n + 1; end end end
        end
        if (f ~= nil) then
            mk(f.raw);
            for _, t in ipairs(f.raw) do
                local r = get(t);
                if (r ~= nil and (pet or not wants_pet(r)) and r.t ~= 'lockstyle' and r.tab ~= 'gear') then fight[#fight + 1] = r; end
            end
        end
        local have, nws = {}, 0;
        for _, t in ipairs(fight) do have[key_of(t)] = true; if (t.t == 'ws' or t.ws) then nws = nws + 1; end end
        local more = {};
        for _, t in ipairs(ws) do if (not have[key_of(t)]) then more[#more + 1] = t; end end
        -- twelve in view: what has another tab gives its place, from the end, to the weapon skills left over
        local room = X.FULL - math.min(#more, 3);
        for i = #fight, 1, -1 do
            if (#fight <= room) then break; end
            local k = fight[i].t;
            if (k == 'ja' or k == 'ma' or k == 'sp' or (k == 'pet' and f ~= by_name.PACTS)) then table.remove(fight, i); end
        end
        for _, t in ipairs(more) do fight[#fight + 1] = t; end
        -- places left: a cure and Flash, abilities, Protect and Shell, other spells
        if (#fight < X.FULL) then
            local pick, at = {}, 0;
            for _, t in ipairs(fight) do have[key_of(t)] = true; end
            for _, l in ipairs({ ja, ma, sja, sma }) do
                for _, t in ipairs(l) do
                    at = at + 1;
                    local r = V.rank(t);
                    if (r ~= nil and not is_sp(t) and not have[key_of(t)]) then have[key_of(t)] = true; pick[#pick + 1] = { t, r * 1000 + at }; end
                end
            end
            table.sort(pick, function (a, b) return a[2] < b[2]; end);
            for _, p in ipairs(pick) do if (#fight < X.FULL) then fight[#fight + 1] = p[1]; end end
        end
    end

    -- the tabs themselves
    local tabs = {};
    local function group(o) return o; end
    local function name_of(j) return (K.MT.JOBS[j] or j or ''):upper(); end
    local function add(name, groups)
        local g = {};
        for i, q in ipairs(groups) do
            if (q.draw ~= nil or #(q.list or {}) > 0) then q.key = name .. '_' .. (q.label or '') .. i; g[#g + 1] = q; end
        end
        if (#g > 0) then
            if (#g == 1 and not g[1].always) then g[1].label = nil; end
            tabs[#tabs + 1] = { name = name, groups = g };
        end
    end
    if (own.fight ~= nil) then add('FIGHT', { { draw = own.fight } });
    elseif (edited[1] ~= nil and edited[1].name == 'FIGHT') then add('FIGHT', { { list = rows_of(edited[1], st), edited = true } }); table.remove(edited, 1);
    else add('FIGHT', { { list = fight } }); end
    for _, p in ipairs(edited) do add(tostring(p.name or 'MINE'):upper(), { p.rows ~= nil and { list = rows_of(p, st) } or { draw = p.draw } }); end   -- (your own pages, as you made them)

    local g = { { label = name_of(main), abbr = main, list = ja } };
    for _, p in ipairs(hand) do if (PAGE_TAB[p.name] == 'ja') then g[#g + 1] = { label = p.name, draw = p.draw }; end end
    for _, q in ipairs(own.ja or {}) do g[#g + 1] = q; end
    g[#g + 1] = { label = sub and name_of(sub) or nil, abbr = sub, list = sja, always = #sja > 0 };
    add('JOB ABILITIES', g);

    g = {};
    -- (Onzozo: rather a menu than a long list) more spells than two rows hold twice: a button for each kind, one for the support job's
    local menus = own.menus;
    if (menus == nil and #ma + #sma > X.LONG) then menus = X.kinds(ma, main); end
    if (menus == nil) then
        g[1] = { label = name_of(main), abbr = main, list = ma };
        g[2] = { label = sub and name_of(sub) or nil, abbr = sub, list = sma, always = #sma > 0 };
    else
        if (#sma > 0) then local all = {}; for i, m in ipairs(menus) do all[i] = m; end menus = all; menus[#menus + 1] = { name = name_of(sub), label = K.MT.JOBS[sub] or sub, list = sma }; end
        local menu = nil;
        for _, m in ipairs(menus) do if (m.name == X.open[main]) then menu = m; end end
        if (menu ~= nil) then   -- one of them, with the way back first
            local back = { t = 'fn', key = 'xt_back', label = 'Back', extra = function () return { fallback = '<' }; end,
                fn = function () X.open[main] = nil; X.last = nil; end };
            if (menu.list ~= nil) then
                local l = { back };
                for _, t in ipairs(menu.list) do l[#l + 1] = t; end
                g[1] = { label = menu.name, list = l, always = true };
            else g[1], g[2] = { list = { back } }, { label = menu.name, draw = menu.draw }; end
        else
            local l = {};
            for _, m in ipairs(menus) do
                if (m.list ~= nil and #m.list <= 2) then for _, t in ipairs(m.list) do l[#l + 1] = t; end   -- (one or two: no menu for them)
                else
                    local pic = m.pic or (m.list and m.list[1].n);
                    l[#l + 1] = { t = 'fn', key = 'xt_' .. m.name, label = m.label or m.name, extra = function () return { icon = pic and K.XI.ma(pic) or nil, right = '>' }; end,
                        fn = function () X.open[main] = m.name; X.last = nil; end };
                end
            end
            g[1] = { list = l };
        end
    end
    add('MAGIC', g);

    local items = X.items();
    add('ITEMS', { { label = 'ITEMS', list = items }, own.gear and { label = 'GEAR', draw = own.gear, always = true } or { label = 'GEAR', list = gear, always = true } });

    if (pet) then
        g = {};
        local drawn = {};
        for _, p in ipairs(hand) do
            if (PAGE_TAB[p.name] == 'pet') then
                g[#g + 1] = { draw = p.draw };
                for _, n in ipairs(p.has or {}) do drawn[n] = true; end
            end
        end
        local l = {};
        for _, t in ipairs(petl) do if (not (t.n ~= nil and drawn[t.n])) then l[#l + 1] = t; end end
        g[#g + 1] = { list = l };
        add('PET', g);
    end
    return tabs;
end

function X.tabs(K, pages, st, own)
    local touched = imgui.IsMouseDown(0) == true or imgui.IsMouseReleased(0) == true;
    local info = V.info();
    local id = tostring(K.name) .. info.job;
    local last = X.last;
    if (touched and last ~= nil and last.id == id) then return last.tabs; end
    local nb = 0;
    for b in pairs(st.buffs or {}) do nb = nb + (tonumber(b) or 0) + 1000; end
    local now = os.clock();
    local sig = table.concat({ id, info.level, tostring(info.sub), info.sublevel, tostring(st.pet and (st.pet.name or true)), tostring(st.main_w), nb, tostring(X.open), tostring(V.cfg.all) }, '|');
    if (last ~= nil and last.sig == sig and now - last.at < 0.25 and now >= last.at) then return last.tabs; end
    if (type(pages) == 'function') then pages = pages(); end
    local tabs = build(K, pages, st, own);
    X.last = { id = id, tabs = tabs, sig = sig, at = now };
    return tabs;
end

return X;
