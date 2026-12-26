--[[ xi_pg_travel.lua: the Travel page - every way the character has to get somewhere, on one page, a tap each.
Onzozo: "travel easily with either consumables or equipment with timers. So like warp scrolls, warp rings, my spells, my
teleports, my survival guides and telepoints."

It sits in the one page frame (xi_ui_page): this module gives the frame its spec and draws the body, nothing else.

    local Tr = require('xi_pg_travel')
    Tr.tick()                                  -- every frame, page open or not: the gear job (equip, wait, use, put back)
    local spec = Tr.spec(ctx)                  -- title 'Travel', back 'Menu', state 'empty' with nothing to travel by
    spec.want_h = Tr.want_h(ctx, w)            -- the body's wanted height at the page's width
    Tr.draw(ctx, w, h)                         -- the body, at the cursor (as xi_ui_trusts: inside the host's child window)

  Sections   Ready now (what works this moment, a way home first) | Spells | Gear | Items | Places
  A row      picture, name, where it takes you, its state: Ready, a recast counting down, charges left,
             Not enough MP, Needs level N. A tap uses it.
  Gear       an enchanted piece not worn: its row equips it, counts its activation delay down, uses it, then puts
             back what was worn (Tr.job, a small state machine; a tap on the row while it runs cancels; one log line
             a step).

  Everything is found by NAME: Tr.TRAVEL below against the spells the character has learned and the items really in
  the bags. Reads only (Ashita's resources, inventory, recast, key items; guarded). It acts only through the game's
  own chat commands by G.cmd: /ma "Warp" <me>, /item "Instant Warp" <me>, /equip ring1 "Warp Ring". No packets.

  (packets lane) Warp from here: while the player stands at a Home Point, a Survival Guide or a Waypoint with the
  game's menu open (xi_warp reads the event the game opened), a section at the top lists every unlocked destination
  with its fee; a tap shows a confirm card (where, what it costs, the gil you have), and its Warp button runs the
  client's own packets for that choice once (xi_warp.go -> xi_ui_send). Onzozo's yes, 2026-12-08.

  GUESS marks what one live visit must confirm (docs/fullui-capture-list.md). --]]
local imgui = require('imgui');
local K = require('xi_ui_ios');
local G = require('xi_ui_game');
local okW, Warp = pcall(require, 'xi_warp');   -- (packets lane) one-tap warps at a Home Point / Survival Guide
if (not okW or type(Warp) ~= 'table') then Warp = nil; end

local Tr = { job = nil, last = nil, used = {}, told = {}, flog = nil };

-------------------------------------------------------------------------------- THE TABLE
-- One line a way to travel, in the order of use (Ready now lists the ways home first, then in this order).
--   { kind, name,  to = where it takes you (left out where not certain: an item then shows the game's own text),
--     home = true (a way home), alt = { other spellings of the name },
--     delay = GUESS seconds from equipping to usable, used only when the item's own data does not give it,
--     ki = the key item a teleport needs (a row without it says so and leaves Ready now; the tap still casts),
--     target = the command's target when the spell's own data is not enough,
--     id = the item's id where it is certain: found by it first (a Japanese client names it otherwise) }
-- kind: 'spell' (/ma), 'gear' (enchanted equipment: /equip, then /item), 'item' (/item).
-- To add one: a line here with the name exactly as the game shows it.
local HOME = 'Your home point';
Tr.TRAVEL = {
    -- home
    { 'spell', 'Warp',              to = HOME, home = true },
    { 'gear',  'Warp Ring',         to = HOME, home = true, delay = 8, id = 28540 },
    { 'item',  'Instant Warp',      to = HOME, home = true, alt = { 'Scroll of Instant Warp' }, id = 4181 },
    { 'gear',  'Warp Cudgel',       to = HOME, home = true, delay = 30, id = 17040 },
    -- spells
    { 'spell', 'Warp II',           to = 'A party member, to their home point' },
    { 'spell', 'Escape',            to = 'Out of this dungeon' },
    { 'spell', 'Retrace',           to = 'Your Campaign nation, in the past' },
    { 'spell', 'Teleport-Holla',    to = 'La Theine Plateau',              ki = 'Holla gate crystal' },
    { 'spell', 'Teleport-Dem',      to = 'Konschtat Highlands',            ki = 'Dem gate crystal' },
    { 'spell', 'Teleport-Mea',      to = 'Tahrongi Canyon',                ki = 'Mea gate crystal' },
    { 'spell', 'Teleport-Altep',    to = 'Eastern Altepa Desert',          ki = 'Altepa gate crystal' },
    { 'spell', 'Teleport-Yhoat',    to = 'Yhoator Jungle',                 ki = 'Yhoator gate crystal' },
    { 'spell', 'Teleport-Vahzl',    to = 'Xarcabard',                      ki = 'Vahzl gate crystal' },
    { 'spell', 'Recall-Jugner',     to = 'Jugner Forest, in the past' },
    { 'spell', 'Recall-Pashh',      to = 'Pashhow Marshlands, in the past' },
    { 'spell', 'Recall-Meriph',     to = 'Meriphataud Mountains, in the past' },
    -- gear (enchanted equipment)
    { 'gear',  'Dim. Ring (Holla)', to = 'La Theine Plateau (Holla)',      delay = 10, alt = { 'Dimensional Ring (Holla)' }, id = 26176 },
    { 'gear',  'Dim. Ring (Dem)',   to = 'Konschtat Highlands (Dem)',      delay = 10, alt = { 'Dimensional Ring (Dem)' }, id = 26177 },
    { 'gear',  'Dim. Ring (Mea)',   to = 'Tahrongi Canyon (Mea)',          delay = 10, alt = { 'Dimensional Ring (Mea)' }, id = 26178 },
    { 'gear',  'Tavnazian Ring',    to = 'Tavnazian Safehold',             delay = 30 },
    { 'gear',  'Nexus Cape',        to = 'To your party leader',           delay = 30 },
    { 'gear',  'Olduum Ring',       delay = 30 },
    { 'gear',  'Homing Ring',       delay = 30 },
    { 'gear',  'Return Ring',       delay = 30 },
    { 'gear',  'Kingdom Earring',   delay = 30, alt = { 'Kgd. Earring' } },
    { 'gear',  'Republic Earring',  delay = 30, alt = { 'Rep. Earring' } },
    { 'gear',  'Federation Earring', delay = 30, alt = { 'Fed. Earring' } },
    { 'gear',  'Duchy Earring',     delay = 30 },
    { 'gear',  'Empire Earring',    delay = 30 },
    { 'gear',  'Maat\'s Cap',       delay = 30 },
    { 'gear',  'Kgd. Stable Collar', delay = 30, alt = { 'Kingdom Stables Collar' } },
    { 'gear',  'Rep. Stable Medal', delay = 30, alt = { 'Republic Stables Medal' } },
    { 'gear',  'Fed. Stable Scarf', delay = 30, alt = { 'Federation Stables Scarf' } },
    -- items
    { 'item',  'Instant Retrace',   to = 'Your Campaign nation, in the past', alt = { 'Scroll of Instant Retrace' } },
};
-- Equipment not named above is still listed when the game's own text for it says it takes you somewhere:
-- "Enchantment: ..." holding one of these words (its row shows that text; delay as DELAY below until the data gives it)
Tr.HINTS = { 'Teleport', 'Warp', 'Recall', 'Retrace', 'Outpost' };
-- Things in the world one walks up to: a name starting like this, when one is near, gets a row (a tap targets it)
Tr.PLACES = { 'Home Point', 'Survival Guide', 'Waypoint', 'Telepoint' };
Tr.DELAY = 30;          -- GUESS: seconds from equipping to usable when neither the item's data nor the table says
Tr.RETRY, Tr.TRIES = 4, 3;   -- the use is asked again after RETRY seconds with no sign of it, TRIES times in all
Tr.ROW = 52;
Tr.EMPTY = 'Warp items you carry and warp spells you can cast appear here';

-------------------------------------------------------------------------------- reads (all guarded)
local function num(v) return tonumber(v) or 0; end
local function mm() if (AshitaCore == nil) then return nil; end local ok, m = pcall(function () return AshitaCore:GetMemoryManager(); end); return ok and m or nil; end
local function rm() if (AshitaCore == nil) then return nil; end local ok, m = pcall(function () return AshitaCore:GetResourceManager(); end); return ok and m or nil; end
local function field(o, k) if (o == nil) then return nil; end local ok, v = pcall(function () return o[k]; end); if (ok) then return v; end return nil; end
local function norm(s) return (tostring(s or ''):lower():gsub('[^%w]', '')); end
local function log(s) if (Tr.flog) then pcall(Tr.flog, 'travel: ' .. s); end end
local function bit_on(v, b) return math.floor(num(v) / (2 ^ b)) % 2 == 1; end
local function clock(s)
    s = math.max(0, math.ceil(s));
    if (s >= 3600) then return ('%d:%02d:%02d'):format(math.floor(s / 3600), math.floor(s / 60) % 60, s % 60); end
    return ('%d:%02d'):format(math.floor(s / 60), s % 60);
end
Tr.clock = clock;

local INDEX = nil;
local function index()
    if (INDEX) then return INDEX; end
    INDEX = { spell = {}, gear = {}, item = {}, id = {} };
    for i, e in ipairs(Tr.TRAVEL) do
        e.kind, e.name, e.order = e[1], e[2], i;
        local m = INDEX[e.kind];
        if (m) then
            m[norm(e.name)] = e;
            for _, a in ipairs(e.alt or {}) do m[norm(a)] = e; end
        end
        if (e.id) then INDEX.id[e.id] = e; end
    end
    return INDEX;
end
function Tr.reindex() INDEX = nil; end   -- (after Tr.TRAVEL is changed at run time)

local function me()
    local p = G.call(mm(), 'GetPlayer');
    local m0 = G.party()[1];
    return { p = p, mj = num(G.call(p, 'GetMainJob')), ml = num(G.call(p, 'GetMainJobLevel')), sj = num(G.call(p, 'GetSubJob')),
        sl = num(G.call(p, 'GetSubJobLevel')), mp = m0 and m0.mp or 0, zone = m0 and m0.zone or 0,
        st = G.my_status and G.my_status() or 0 };
end
-- (review) why nothing here can work this moment, in a word, or nil: defeated, or inside an event (the game takes
-- no command in either; "Ready" there was a lie)
local BLOCK = { [2] = 'Defeated', [3] = 'Defeated', [4] = 'In an event' };
local function blocked() return BLOCK[G.my_status and G.my_status() or 0]; end
-- a member of the party besides the player, in the same zone (Warp II is for somebody else)
local function has_other()
    local pt = G.party();
    for i = 2, #pt do if (pt[i] and not pt[i].away and (pt[i].trust ~= true)) then return true; end end
    return false;
end

-- the game's own text for an item, one line, plain ASCII (never a broken string to ImGui)
local function describe(it)
    local d = field(it, 'Description');
    local s = (type(d) == 'table' or type(d) == 'userdata') and (field(d, 1) or field(d, 0)) or d;
    if (type(s) ~= 'string') then return nil; end
    s = s:gsub('[\128-\255]', ''):gsub('%s+', ' '):gsub('^ ', ''):gsub(' $', '');
    return (s ~= '') and s or nil;
end
local function hinted(it)
    local s = describe(it);
    local tail = s and s:match('Enchantment:%s*(.*)');
    if (tail == nil) then return nil; end
    for _, w in ipairs(Tr.HINTS) do if (tail:find(w, 1, true)) then return s; end end
    return nil;
end

---------------------------------------------------------------- spells: learned, and the main job or the subjob has them
local sp_cache = { key = nil, at = -100, list = {} };
local function spells(m)
    local now = G.now();
    local key = m.mj .. ':' .. m.ml .. ':' .. m.sj .. ':' .. m.sl;
    if (sp_cache.key == key and now - sp_cache.at < 5) then return sp_cache.list; end
    local out = {};
    local r = rm();
    index();
    for _, e in ipairs(Tr.TRAVEL) do
        if (e.kind == 'spell') then
            local sp = G.call(r, 'GetSpellByName', e.name, 2) or G.call(r, 'GetSpellByName', e.name, 0);
            if (type(sp) ~= 'table' and type(sp) ~= 'userdata') then sp = nil; end
            local id = sp and (tonumber(field(sp, 'Index')) or tonumber(field(sp, 'Id')));
            local has = id and id > 0 and G.call(m.p, 'HasSpell', id);
            local lv = sp and field(sp, 'LevelRequired');
            local nm = (m.mj > 0 and lv) and tonumber(field(lv, m.mj + 1)) or -1;
            local ns = (m.sj > 0 and lv) and tonumber(field(lv, m.sj + 1)) or -1;
            nm, ns = nm or -1, ns or -1;
            local s = id and id > 0 and { e = e, id = id, mp = num(field(sp, 'ManaCost')), targets = num(field(sp, 'Targets')),
                can = (nm ~= -1 and nm <= m.ml) or (ns ~= -1 and ns <= m.sl), need = (nm ~= -1) and nm or ns } or nil;
            if (s and (has == true or has == 1)) then
                -- (r17n travel) learned, but neither job has it: which jobs do, and at what level
                if (nm == -1 and ns == -1) then s.can, s.wrong = false, Tr.jobs_of(lv); end
                out[#out + 1] = s;
            elseif (s and (nm ~= -1 or ns ~= -1)) then
                s.unlearned = true;   -- (r17n travel) the main or sub job casts it, the scroll not read yet
                out[#out + 1] = s;
            end
        end
    end
    sp_cache.key, sp_cache.at, sp_cache.list = key, now, out;
    return out;
end
-- the jobs that cast a spell, as the game shortens them, with their level: "BLM 17, RDM 40" (the first three)
function Tr.jobs_of(lv)
    local t = {};
    for j = 1, 22 do
        local n = lv and tonumber(field(lv, j + 1));
        if (n and n ~= -1 and n < 100 and #t < 3) then local ab = G.job(j); t[#t + 1] = ((ab ~= '') and ab or ('job ' .. j)) .. ' ' .. n; end
    end
    return table.concat(t, ', ');
end
local function spell_recast(id)
    local t = num(G.call(G.call(mm(), 'GetRecast'), 'GetSpellTimer', id));
    return (t > 0) and math.ceil(t / 60) or 0;
end
-- the command's target, as xi_ui_actions: yourself alone <me>, an enemy's <t>; a spell for a player (Warp II) goes to
-- whom the page's "Cast on" row says (xi_ui_actions' A.CastOn, key 'travel': party members here, no trusts), never the
-- game's sub-target cursor (<stpc>): nil when there is nobody it can go to
local okA, Acts = pcall(require, 'xi_ui_actions');
if (not okA or type(Acts) ~= 'table') then Acts = nil; end
Tr.ON = { no_trust = true };   -- (a teleport is for a player: a trust is not offered)
local function for_somebody(s)
    if (s.e.target or s.targets == 0 or s.targets == 1) then return false; end
    return Acts ~= nil and Acts.target_of and Acts.target_of(s.targets) == '<stpc>';
end
local function spell_target(s, ctx)
    if (s.e.target) then return s.e.target; end
    if (s.targets == 0 or s.targets == 1) then return '<me>'; end
    if (Acts == nil or Acts.target_of == nil) then return nil; end
    local t = Acts.target_of(s.targets);
    if (t ~= '<stpc>') then return t; end
    local who = Acts.CastOn.who(ctx, 'travel', s.targets, Tr.ON);
    if (who == nil) then return nil; end
    return Acts.player_token(who);
end
Tr.spell_target = spell_target;
-- a teleport's key item: true, false, or nil when the key items cannot be read
local function has_ki(name)
    local ok, list = pcall(G.key_items);
    if (not ok or type(list) ~= 'table' or #list == 0) then return nil; end
    local want = norm(name);
    for _, k in ipairs(list) do if (norm(k.name) == want) then return true; end end
    return false;
end

---------------------------------------------------------------- an enchanted item's own bytes (its charges and timers)
-- GUESS (as Windower's extdata reads them; one live look confirms): byte 1 = 1 on enchanted equipment, byte 2 the
-- charges left, bytes 5-8 the time of the next use, bytes 9-12 the time it is usable after being equipped; both
-- seconds from the game's epoch. The epoch is not certain to the hour (BASE or BASE + 5 h), so a time is believed
-- only when it lands inside the item's own reuse / activation span; otherwise the page says nothing about it.
local BASE = 0x3C307D70;
local OFFS = { BASE + 18000, BASE };
local function xb(x, i)
    if (type(x) == 'string') then return x:byte(i) or 0; end
    if (x == nil) then return 0; end
    return num(field(x, i - 1));
end
local function u32(x, i) return xb(x, i) + xb(x, i + 1) * 256 + xb(x, i + 2) * 65536 + xb(x, i + 3) * 16777216; end
local function span(raw, limit)   -- seconds from now to the time raw, when it is within (0, limit]; else nil
    if (raw <= 0 or limit <= 0) then return nil; end
    local t = G.time();
    for _, off in ipairs(OFFS) do
        local left = raw + off - t;
        if (left > 0 and left <= limit) then return left; end
    end
    return nil;
end
local function extra_of(bag, slot)
    local it = G.call(G.call(mm(), 'GetInventory'), 'GetContainerItem', bag, slot);
    return field(it, 'Extra');
end
-- its first twelve bytes and the clock, for the log (the live capture reads the layout off these lines)
local function hex(x)
    local t = {};
    for i = 1, 12 do t[i] = ('%02x'):format(xb(x, i) % 256); end
    return table.concat(t, ' ') .. ' at ' .. tostring(G.time());
end

---------------------------------------------------------------- gear: enchanted pieces in the bags one equips from
local function worn_in(g)
    for s = 0, 15 do
        if (bit_on(g.slots, s)) then
            local w = G.worn(s);
            if (w and w.bag == g.bag and w.slot == g.islot) then return s; end
        end
    end
    return nil;
end
-- the slot it goes to: its first; of a pair (ears, rings) the free one when the first is taken
local function pick_slot(g)
    local first;
    for s = 0, 15 do if (bit_on(g.slots, s)) then first = s; break; end end
    if (first == nil) then return nil; end
    if ((first == 11 or first == 13) and bit_on(g.slots, first + 1) and G.worn(first) ~= nil and G.worn(first + 1) == nil) then return first + 1; end
    return first;
end
local function gear()
    local idx = index();
    local out, seen = {}, {};
    for _, b in ipairs(G.BAGS) do
        if (G.EQUIP_BAGS[b.id]) then
            for _, e in ipairs(G.bag_items(b.id)) do
                if (e.kind == 'gear' and not seen[e.name]) then
                    local byid = idx.id[tonumber(e.id) or -1];
                    local entry = (byid and byid.kind == 'gear') and byid or idx.gear[norm(e.name)];
                    local text = nil;
                    if (entry == nil) then
                        text = hinted(e.it);
                        if (text) then entry = { kind = 'gear', name = e.name, order = 1000 + #out, hint = true }; end
                    end
                    if (entry) then
                        seen[e.name] = true;
                        local g = { e = entry, name = e.name, id = e.id, bag = b.id, bag_name = b.name, islot = e.slot, it = e.it,
                            slots = num(field(e.it, 'Slots')), text = text or (entry.to == nil and describe(e.it)) or nil };
                        local cd, rd, mc = num(field(e.it, 'CastDelay')), num(field(e.it, 'RecastDelay')), num(field(e.it, 'MaxCharges'));
                        g.delay, g.delay_known = (cd > 0) and cd or (entry.delay or Tr.DELAY), cd > 0;
                        g.recast = rd;
                        g.max = (mc > 0 and mc < 250) and mc or nil;   -- (0 or 255: no count)
                        g.ext = extra_of(b.id, e.slot);
                        g.ench = xb(g.ext, 1) == 1;
                        if (g.ench and g.max) then g.charges = xb(g.ext, 2); end
                        g.worn = worn_in(g);
                        local okc, cmd, _, why = pcall(G.equip_command, e);
                        if (okc and cmd == nil) then g.why = why or 'Cannot be worn'; end
                        out[#out + 1] = g;
                        if (not Tr.told[g.name]) then   -- (once a session: what the data gives for it)
                            Tr.told[g.name] = true;
                            log(('%s: CastDelay %d, RecastDelay %d, MaxCharges %d, bag %d, extra %s'):format(g.name, cd, rd, mc, b.id, hex(g.ext)));
                        end
                    end
                end
            end
        end
    end
    return out;
end
-- seconds until it can be used again: from its own bytes; else, after a use made here, reckoned from its reuse time
local function reuse_left(g)
    if (g.recast > 0) then
        if (g.ench) then return span(u32(g.ext, 5), g.recast + 120) or 0, false; end
        local at = Tr.used[g.name];
        if (at and at + g.recast > G.now()) then return at + g.recast - G.now(), true; end
    end
    return 0, false;
end

---------------------------------------------------------------- items: the transport items carried
local CARRIED = { 0, 3, 5, 6, 7 };   -- Inventory, Temporary (usable from), Satchel, Sack, Case (shown, not usable from)
local function items()
    local idx = index();
    local by, out = {}, {};
    for _, bag in ipairs(CARRIED) do
        for _, e in ipairs(G.bag_items(bag)) do
            local byid = idx.id[tonumber(e.id) or -1];
            local entry = (byid and byid.kind == 'item') and byid or idx.item[norm(e.name)];
            if (entry) then
                local it = by[e.name];
                if (it == nil) then
                    it = { e = entry, name = e.name, id = e.id, count = 0, it = e.it };
                    by[e.name] = it; out[#out + 1] = it;
                end
                it.count = it.count + math.max(1, e.count or 1);
                if (it.cmd == nil and (bag == 0 or bag == 3)) then
                    it.cmd = G.use_command(e) or ('/item "%s" <me>'):format(e.name);
                elseif (it.cmd == nil and it.where == nil) then
                    for _, b in ipairs(G.BAGS) do if (b.id == bag) then it.where = b.name; end end
                end
            end
        end
    end
    return out;
end

---------------------------------------------------------------- places: what can be read, nothing more
local pl_cache = { at = -100, list = {} };
local function places(m)
    local now = G.now();
    if (now - pl_cache.at < 1) then return pl_cache.list; end
    local out = {};
    -- GUESS: Ashita's player gives the home point's zone (GetHomepoint); no row when it gives nothing or no zone name
    local hp = num(G.call(m.p, 'GetHomepoint'));
    local zone = (hp > 0) and G.zone_name(hp) or nil;
    if (not Tr.told['#home']) then Tr.told['#home'] = true; log(('home point: GetHomepoint %d, zone name %s'):format(hp, tostring(zone))); end
    if (zone) then out[#out + 1] = { kind = 'home', name = 'Home point', sub = zone }; end
    local ok, rad = pcall(G.radar, 50);
    if (ok and type(rad) == 'table') then
        local n = 0;
        for _, o in ipairs(rad.list or {}) do
            if (o.kind == 'npc' and n < 3) then
                for _, p in ipairs(Tr.PLACES) do
                    if (tostring(o.name):sub(1, #p) == p) then
                        n = n + 1;
                        out[#out + 1] = { kind = 'near', name = o.name, idx = o.idx, dist = o.dist };
                        break;
                    end
                end
            end
        end
    end
    pl_cache.at, pl_cache.list = now, out;
    return out;
end

-------------------------------------------------------------------------------- the gear job
-- equip -> wait (the activation delay, counted down on the row) -> use -> cast -> restore (what was worn, back) -> gone
-- A piece already worn starts at wait with nothing to put back. One log line a step.
local function step(j, state, why)
    j.state, j.t = state, G.now();
    log(('%s: %s%s'):format(j.name, state, why and (' (' .. why .. ')') or ''));
end
local function finish(j, why)
    log(('%s: done%s [extra %s]'):format(j.name, why and (' (' .. why .. ')') or '', hex(extra_of(j.bag, j.islot))));
    Tr.done = { name = j.name, why = why, at = G.now() };
    Tr.job = nil;
    -- (review) a swap that failed says so where the player looks (a banner), with what it left behind
    if (why ~= nil and why ~= 'used' and why ~= 'cancelled') then
        local okT, Toast = pcall(require, 'xi_ui_toast');
        local text = (j.failed or why);
        text = text:sub(1, 1):upper() .. text:sub(2);
        if (okT and type(Toast) == 'table' and Toast.push) then pcall(Toast.push, { kind = 'info', who = j.name, text = text, ttl = 5 }); end
        Tr.failed = { name = j.name, why = text, at = G.now() };
    end
end
local function is_worn(j)
    local w = G.worn(j.slot);
    return w ~= nil and w.name == j.name;
end
-- (T8) every slot the swap changed, put back: what was worn in each slot before the equip (j.before), and the slots the
-- equip displaced besides its own (a club into main drops a grip from sub; a two-hander drops a shield), found when the
-- piece is on. Put back in a workable order: main first (a grip needs its two-hander), then sub, range, ammo, the rest.
local function worn_names()
    local t = {};
    for slot = 0, 15 do local w = G.worn(slot); t[slot] = w and w.name or false; end
    return t;
end
Tr.worn_names = worn_names;
local function put_back_list(j)
    local out = {};
    for slot = 0, 15 do
        if (slot == j.slot or (j.displaced and j.displaced[slot])) then out[#out + 1] = { slot = slot, name = j.before[slot] }; end
    end
    return out;   -- (slot order is the workable order: main 0, sub 1, range 2, ammo 3, then the armour)
end
local function is_back(e)
    local w = G.worn(e.slot);
    return (e.name == false and w == nil) or (e.name ~= false and w ~= nil and w.name == e.name);
end
local function restore(j, why)
    if (why ~= nil and why ~= 'used' and why ~= 'cancelled') then j.failed = j.failed or why; end   -- (told when the piece is back)
    if (not j.changed) then finish(j, j.failed or why); return; end
    j.rtries = 0;
    j.back = put_back_list(j);
    step(j, 'restore', why);
end

function Tr.start(g)
    if (Tr.job ~= nil or g == nil) then return false; end
    local now = G.now();
    local j = { name = g.name, key = 'gear:' .. g.name, bag = g.bag, islot = g.islot, delay = g.delay, recast = g.recast, zone = me().zone,
        charges = g.charges, next0 = u32(g.ext, 5), tries = 0, t0 = now };
    Tr.job = j;
    if (g.worn ~= nil) then
        j.slot, j.changed = g.worn, false;
        j.ready_at, j.total = now + (span(u32(g.ext, 9), g.delay + 5) or 0), g.delay;
        step(j, 'wait', 'already worn');
        return true;
    end
    j.slot = pick_slot(g);
    if (j.slot == nil) then Tr.job = nil; log(g.name .. ': no slot takes it'); return false; end
    j.before = worn_names();   -- (T8) every slot as it was
    j.prev, j.changed = j.before[j.slot], true;
    j.cmd_equip = ('/equip %s "%s"'):format(G.SLOT_NAMES[j.slot + 1], g.name);
    G.cmd(j.cmd_equip);
    step(j, 'equip', j.cmd_equip);
    return true;
end

function Tr.cancel()
    local j = Tr.job;
    if (j == nil or j.state == 'restore') then return false; end
    j.cancelled = true;
    restore(j, 'cancelled');
    if (Tr.job) then Tr.job.t = G.now() - 1; end   -- (put back at once)
    return true;
end

function Tr.tick()
    if (Warp) then pcall(Warp.tick); end   -- (packets lane) a running warp's next step, page open or not
    local j = Tr.job;
    if (j == nil) then return; end
    local now = G.now();
    if (j.state == 'equip') then
        if (is_worn(j)) then
            -- (T8) what else the equip took off (a grip, a shield, an ammo): put back with the piece's own slot
            local nowt = worn_names();
            j.displaced = {};
            local took = {};
            for slot = 0, 15 do
                if (slot ~= j.slot and nowt[slot] ~= j.before[slot]) then j.displaced[slot] = true; took[#took + 1] = G.SLOT_NAMES[slot + 1]; end
            end
            if (#took > 0) then log(('%s: the equip also changed %s'):format(j.name, table.concat(took, ', '))); end
            -- its own activation time when the bytes give one inside the delay, else the delay from now
            local left = span(u32(extra_of(j.bag, j.islot), 9), j.delay + 5);
            j.ready_at, j.total = now + (left or j.delay), j.delay;
            step(j, 'wait', ('%d s%s, extra %s'):format(math.ceil(j.ready_at - now), left and ' by its own bytes' or '', hex(extra_of(j.bag, j.islot))));
        elseif (now - j.t > 5) then
            finish(j, 'the game did not equip it');
        end
    elseif (j.state == 'wait') then
        -- (review) the wait is only good while the piece is on, in the zone it was put on in, with the player alive
        if (me().zone ~= j.zone and me().zone ~= 0) then restore(j, 'the zone changed before it was ready');
        elseif (BLOCK[G.my_status and G.my_status() or 0] == 'Defeated') then restore(j, 'defeated before it was ready');
        elseif (not is_worn(j)) then
            j.off = j.off or now;
            if (now - j.off > 1.5) then restore(j, 'it came off before it was ready'); end   -- (a gear set mid-swap: a moment's grace)
        elseif (now >= j.ready_at) then
            j.off = nil;
            j.cmd_use = ('/item "%s" <me>'):format(j.name);
            j.tries = 1;
            G.cmd(j.cmd_use);
            step(j, 'use', j.cmd_use);
        end
    elseif (j.state == 'use') then
        local x = extra_of(j.bag, j.islot);
        if (G.castbar() ~= nil) then step(j, 'cast');
        elseif (not is_worn(j) and now - j.t > 1.5) then restore(j, 'it came off before it could be used');
        elseif (me().zone ~= j.zone and me().zone ~= 0) then Tr.used[j.name] = now; restore(j, 'the zone changed');
        elseif ((j.charges and xb(x, 1) == 1 and xb(x, 2) < j.charges) or (xb(x, 1) == 1 and u32(x, 5) ~= j.next0)) then Tr.used[j.name] = now; restore(j, 'used');
        elseif (now - j.t > Tr.RETRY) then
            if (j.tries < Tr.TRIES) then
                j.tries = j.tries + 1;
                G.cmd(j.cmd_use);
                step(j, 'use', 'again, ' .. j.tries .. ' of ' .. Tr.TRIES);
            else
                restore(j, 'no sign of the use');
            end
        end
    elseif (j.state == 'cast') then
        if (G.castbar() == nil) then Tr.used[j.name] = now; restore(j, 'used'); end
    elseif (j.state == 'restore') then
        -- (T8) every slot the swap changed; each pass sends what is not back yet, in the workable order
        j.back = j.back or put_back_list(j);
        local left = {};
        for _, e in ipairs(j.back) do if (not is_back(e)) then left[#left + 1] = e; end end
        if (j.rtries > 0 and #left == 0) then finish(j, j.cancelled and 'cancelled' or j.failed);
        elseif (now - j.t >= ((j.rtries == 0) and 1 or 6)) then
            if (j.rtries >= 3) then
                local names = {};
                for _, e in ipairs(left) do names[#names + 1] = e.name or ('the empty ' .. G.SLOT_NAMES[e.slot + 1]); end
                finish(j, 'could not put back ' .. table.concat(names, ' and '));
            else
                j.rtries = j.rtries + 1;
                for _, e in ipairs(left) do
                    -- (the game's own: no item, the slot emptied; as the Equipment page's Remove)
                    local cmd = (e.name == false) and ('/equip ' .. G.SLOT_NAMES[e.slot + 1]) or ('/equip %s "%s"'):format(G.SLOT_NAMES[e.slot + 1], e.name);
                    G.cmd(cmd);
                    if (j.rtries == 1) then log(('%s: %s'):format(j.name, cmd)); end
                end
                j.t = now;
            end
        end
    end
end

local JOB_WORD = { equip = 'Equipping', wait = 'Ready in', use = 'Using', cast = 'Using', restore = 'Putting back' };

-------------------------------------------------------------------------------- the rows
local function icon_of(row, id, glyph, bg)
    local ic = id and G.item_icon(id) or nil;
    if (ic ~= nil) then row.icon = { image = ic }; else row.icon, row.icon_bg = glyph, bg; end
end
local function join(...)
    local t = {};
    for i = 1, select('#', ...) do local v = select(i, ...); if (v ~= nil and v ~= '') then t[#t + 1] = v; end end
    return table.concat(t, '  ·  ');
end

-- (r17n travel) nothing to warp with: what would appear here, wrapped (never cut on the narrow cover)
local function draw_empty(dl, x, y, w, h, row)
    local C, T = K.C, K.T;
    K.glyph(dl, 'globe', x + 16, y + h * 0.5, 22, C.label2, 2);
    local tx, tw = x + 40, w - 40;
    local lines = K.wrap(row.sub, T.footnote, tw);
    local th = T.body + 4 + math.min(#lines, 3) * (T.footnote + 3);
    local ty = y + (h - th) * 0.5;
    K.text(dl, tx, ty, T.body, C.label, K.fit(row.title, T.body, tw), 'semibold');
    for i, ln in ipairs(lines) do if (i <= 3) then K.text(dl, tx, ty + T.body + 4 + (i - 1) * (T.footnote + 3), T.footnote, C.label2, ln); end end
end

-- the job's row: the step and "tap to cancel", a ring counting the activation delay down
local function draw_job(dl, x, y, w, h, row)
    local C, T = K.C, K.T;
    local j = Tr.job;
    local r = 15;
    local cx, cy = x + w - r - 2, y + h * 0.5;
    local word = j and JOB_WORD[j.state] or 'Done';
    if (j and j.state == 'wait') then
        local left = math.max(0, j.ready_at - G.now());
        K.ring(dl, cx, cy, r, 1 - left / math.max(1, j.total or 1), C.tint, 3);
        K.text_c(dl, cx - r, K.vc(y, h, T.footnote), 2 * r, T.footnote, C.label, tostring(math.ceil(left)), 'semibold');
        word = word .. ' ' .. clock(left);
    else
        K.ring(dl, cx, cy, r, 0, C.tint, 3);
        K.glyph(dl, 'sync', cx, cy, 16, C.tint, 2);
    end
    local tw = w - 2 * r - 12;
    local ty = y + (h - T.body - T.footnote - 3) * 0.5;
    K.text(dl, x, ty, T.body, C.label, K.fit(row.title, T.body, tw));
    local sub = (j and j.state ~= 'restore') and (word .. '  ·  tap to cancel') or word;
    K.text(dl, x, ty + T.body + 3, T.footnote, C.tint, K.fit(sub, T.footnote, tw));
end

local function spell_row(s, m)
    local C = K.C;
    local cd = s.can and spell_recast(s.id) or 0;
    local row = { key = 'spell:' .. s.e.name, title = s.e.name, h = Tr.ROW, isz = 32, e = s.e,
        sub = join(s.e.to, (s.mp > 0) and (s.mp .. ' MP') or nil), icon = 'sparkle', icon_bg = C.indigo };
    local ki = s.e.ki and has_ki(s.e.ki);
    local stop = blocked();
    if (s.unlearned) then row.value, row.value_col = 'Not learned', C.label2; row.sub = join(s.e.to, (not s.can and s.need and s.need > 0) and ('your job at ' .. s.need) or nil);
    elseif (s.wrong) then row.value, row.value_col = 'Not your job', C.red; row.sub = join(s.e.to, (s.wrong ~= '') and ('Main or sub ' .. s.wrong) or nil);
    elseif (stop) then row.value, row.value_col = stop, C.red;
    elseif ((s.e.name == 'Warp II' or for_somebody(s)) and (not has_other() or (Acts and #Acts.CastOn.items(nil, s.targets, Tr.ON) == 0))) then row.value, row.value_col = 'Needs a party member here', C.label2;
    elseif (not s.can) then row.value, row.value_col = 'Needs level ' .. s.need, C.red;
    elseif (s.mp > m.mp) then row.value, row.value_col = ('MP %d/%d'):format(m.mp, s.mp), C.red;
    elseif (cd > 0) then row.value, row.value_col = clock(cd), C.orange;
    elseif (ki == false) then row.value, row.value_col, row.usable = 'No gate crystal', C.orange, true;
    else row.value, row.value_col, row.usable, row.ready = 'Ready', C.green, true, true; end
    row.art = { 'ma', s.e.name, dim = not row.usable };
    if (not row.usable) then row.title_col = C.label2; end
    if (for_somebody(s) and not s.unlearned and not s.wrong) then   -- (T5) whom it goes to is read at the tap (the Cast on row above the list)
        row.act = { kind = 'cmd', spell = s, cast_on = true };
        row.cast_on = s.targets;
    else
        row.act = { kind = 'cmd', cmd = ('/ma "%s" %s'):format(s.e.name, spell_target(s) or '<me>') };
    end
    return row;
end

local function gear_row(g)
    local C = K.C;
    local row = { key = 'gear:' .. g.name, title = g.name, h = Tr.ROW, isz = 32, e = g.e, g = g, act = { kind = 'gear' } };
    icon_of(row, g.id, 'shield', C.teal);
    local j = Tr.job;
    if (j and j.name == g.name) then
        row.draw, row.busy, row.ready = draw_job, true, true;   -- (at the top of Ready now while it runs: its countdown, its cancel)
        return row;
    end
    local left, about = reuse_left(g);
    local count = g.charges and (g.charges .. ' of ' .. g.max .. ' left') or nil;
    local where = (g.worn ~= nil) and 'Worn' or ((g.bag ~= 0) and g.bag_name or nil);
    local wait = (g.worn == nil) and ((g.delay_known and '' or 'about ') .. g.delay .. ' s to ready') or nil;
    -- (r17n travel) a reuse time the item's own bytes do not give (not enchanted as read): said, never invented
    local reuse = (g.recast > 0 and not g.ench and not about and left <= 0) and 'reuse time not readable' or nil;
    row.sub = join(g.e.to or g.text, count, where, wait, reuse);
    local stop = blocked();
    if (stop) then row.value, row.value_col = stop, C.red;
    elseif (g.why) then row.value, row.value_col = g.why, C.red;
    elseif (g.charges == 0) then row.value, row.value_col = 'No charges', C.red;
    elseif (left > 0) then row.value, row.value_col = (about and '~' or '') .. clock(left), C.orange;
    elseif (j ~= nil) then row.value, row.value_col = 'Busy', C.label2;
    else row.value, row.value_col, row.usable, row.ready = 'Ready', C.green, true, true; end
    if (not row.usable) then row.title_col = C.label2; end
    return row;
end

local function item_row(it)
    local C = K.C;
    local row = { key = 'item:' .. it.name, title = it.name, h = Tr.ROW, isz = 32, e = it.e,
        sub = join(it.e.to or describe(it.it), (it.count > 1) and ('x' .. it.count) or nil) };
    icon_of(row, it.id, 'bag', C.orange);
    local stop = blocked();
    if (stop and it.cmd) then row.value, row.value_col, row.title_col = stop, C.red, C.label2; row.act = { kind = 'cmd', cmd = it.cmd };
    elseif (it.cmd) then row.value, row.value_col, row.usable, row.ready = 'Ready', C.green, true, true; row.act = { kind = 'cmd', cmd = it.cmd };
    else row.value, row.value_col, row.title_col = 'In the ' .. tostring(it.where or 'bags'), C.label2, C.label2; row.act = { kind = 'info', text = 'Move it to your inventory to use it' }; end
    return row;
end

local function place_rows(list)
    local C = K.C;
    local rows = {};
    for _, p in ipairs(list) do
        if (p.kind == 'home') then
            rows[#rows + 1] = { key = 'home', title = p.name, sub = p.sub, h = Tr.ROW, isz = 32, icon = 'flag', icon_bg = C.green,
                act = { kind = 'info', text = 'Warp, a Warp Ring or an Instant Warp takes you here' } };
        else
            rows[#rows + 1] = { key = 'near:' .. p.idx, title = p.name, sub = ('%.1f yalms away  ·  tap to target it'):format(p.dist), h = Tr.ROW, isz = 32,
                icon = 'target', icon_bg = C.tint, act = { kind = 'target', idx = p.idx, name = p.name } };
        end
    end
    -- (r17n travel) never a dead tap: the nearest one targeted when one is near, else what to do
    local near = { hp = nil, sg = nil };
    for _, p in ipairs(list) do
        if (p.kind == 'near') then
            if (near.hp == nil and tostring(p.name):sub(1, 10) == 'Home Point') then near.hp = p; end
            if (near.sg == nil and tostring(p.name):sub(1, 14) == 'Survival Guide') then near.sg = p; end
        end
    end
    local function walk_up(key, title, glyph, p, what)
        local act = p and { kind = 'target', idx = p.idx, name = p.name } or { kind = 'info', text = 'Walk up to a ' .. what .. ' and talk to it: its own menu opens' };
        rows[#rows + 1] = { key = key, title = title, sub = p and 'One is near: tap to target it, then talk to it' or 'Their list opens when you talk to one',
            h = Tr.ROW, isz = 32, icon = glyph, icon_bg = C.gray, act = act };
    end
    walk_up('places:hp', 'Home Point crystals', 'pin', near.hp, 'Home Point crystal');
    walk_up('places:sg', 'Survival Guides', 'book', near.sg, 'Survival Guide');
    return rows;
end

-------------------------------------------------------------------------------- (packets lane) warp from here
Tr.pick = nil;   -- the destination row tapped, waiting for its Warp tap: { d, name, cost, at }
Tr.PICK_LIFE = 20;

local function draw_confirm(dl, x, y, w, h, row)
    local C, T = K.C, K.T;
    local z = row.z;
    K.text(dl, x, y + 10, T.body, C.label, K.fit('Warp to ' .. row.place.name, T.body, w), 'semibold');
    K.text(dl, x, y + 12 + T.body, T.footnote, C.label2, K.fit(row.fee_line, T.footnote, w));
    local bw, bh = math.min(130, (w - 10) * 0.5), 40;
    local by = y + h - bh - 10;
    row.cancel_r = { x, by, bw, bh };
    row.go_r = { x + w - bw, by, bw, bh };
    if (z) then
        K.button(dl, z, x, by, bw, bh, 'Cancel', 'gray', T.body);
        K.button(dl, z, x + w - bw, by, bw, bh, 'Warp', 'filled', T.body);
    end
end

local function draw_going(dl, x, y, w, h, row)
    local C, T = K.C, K.T;
    local st = row.st;
    local col = st.failed and C.red or (st.done and C.green or C.tint);
    K.text(dl, x, y + (h - T.body - T.footnote - 3) * 0.5, T.body, C.label, K.fit(st.msg or 'Warping', T.body, w), 'semibold');
    -- (warps guard) after a stop the event was cancelled and the client freed; tap releases the game's menu again
    local sub = st.failed and (st.released and ((st.cancel_sent and 'Warp cancelled, menu released. ' or 'Menu released. ') .. 'Still stuck? Tap here') or 'Tap to release the game\'s menu')
        or (st.final and 'Waiting for the zone' or 'Tap to stop (nothing is decided yet)');
    K.text(dl, x, y + (h - T.body - T.footnote - 3) * 0.5 + T.body + 3, T.footnote, col, K.fit(sub, T.footnote, w));
end

-- the section, or nil when no warp menu is open
local function warp_section(z)
    if (Warp == nil) then return nil; end
    local ev = Warp.event();
    if (ev == nil) then Tr.pick = nil; return nil; end
    local C = K.C;
    local rows = {};
    local st = Warp.state;
    if (st and (not st.failed or G.now() - (st.at or 0) < 30)) then
        rows[#rows + 1] = { key = 'warp:going', h = 60, draw = draw_going, st = st, act = { kind = st.failed and 'warp_release' or 'warp_stop' } };
    end
    local list, err, purse = Warp.places();
    if (Tr.pick and G.now() - Tr.pick.at > Tr.PICK_LIFE) then Tr.pick = nil; end
    if (Warp.OFF) then Tr.pick = nil; end   -- (r17k review) warps off: no confirm card, rows greyed
    if (Tr.pick and not (st and not st.failed and not st.done)) then
        local live = nil;
        for _, r in ipairs(list) do if (r.d == Tr.pick.d) then live = r; end end
        if (live and live.why == nil) then
            local have = purse and purse.gil and ('  ·  you have ' .. Warp.fmt(purse.gil) .. ' gil') or '';
            rows[#rows + 1] = { key = 'warp:confirm', h = 100, draw = draw_confirm, place = live, z = z,
                fee_line = (live.cost or '') .. have, act = { kind = 'warp_confirm' } };
        else
            Tr.pick = nil;
        end
    end
    if (err) then
        rows[#rows + 1] = { title = err, title_col = C.label2, h = Tr.ROW };
    end
    for _, r in ipairs(list) do
        local row = { key = 'warp:' .. r.name, title = r.name, h = Tr.ROW, isz = 32, icon = (ev.kind == 'guide') and 'book' or 'pin',
            icon_bg = r.why and C.gray or C.green, sub = r.why or r.cost, sub_col = r.why and C.label2 or nil,
            act = { kind = 'warp_pick', place = r } };
        if (r.why) then row.title_col = C.label2; end
        if (Warp.OFF) then row.title_col, row.sub, row.sub_col, row.icon_bg, row.act = C.label2, Warp.OFF_WHY, C.label2, C.gray,
            { kind = 'info', text = 'Choose it in the game\'s own menu (warps from here are off)' }; end
        if (Tr.pick and Tr.pick.d == r.d) then row.check = true; end
        rows[#rows + 1] = row;
    end
    local foot = ev.thrifty and 'Thrifty Transit is on: no fee.' or 'The fee comes from your gil, as the game\'s menu charges it.';
    return { header = 'Warp from this ' .. ev.title, rows = rows, footer = foot };
end
Tr.warp_section = warp_section;

local function copy(row, key)
    local c = {};
    for k, v in pairs(row) do c[k] = v; end
    c.key, c._y = key, nil;
    return c;
end

-- the page's content: { secs (K.list's sections), means (how many ways to travel), now (the Ready now rows) }
local built = { at = -100 };
function Tr.build(ctx, force)
    Tr.tick();
    local now = G.now();
    if (not force and not built.dirty and built.secs and now - built.at < 0.25 and now >= built.at) then return built; end
    -- (review) a finger is on the list: its rows hold their places until it lifts (the row tapped is the row pressed;
    -- a countdown ending mid-press no longer re-sorts "Ready now" under the finger). Two seconds at most.
    if (not force and built.secs and Tr.held and now >= Tr.held and now - Tr.held < 2) then return built; end
    local m = me();
    local sp, gr, it = {}, {}, {};
    for _, s in ipairs(spells(m)) do sp[#sp + 1] = spell_row(s, m); end
    for _, g in ipairs(gear()) do gr[#gr + 1] = gear_row(g); end
    for _, i in ipairs(items()) do it[#it + 1] = item_row(i); end
    local ready = {};
    for _, list in ipairs({ sp, gr, it }) do for _, r in ipairs(list) do if (r.ready) then ready[#ready + 1] = copy(r, 'now:' .. r.key); end end end
    table.sort(ready, function (a, b)
        if ((a.busy == true) ~= (b.busy == true)) then return a.busy == true; end
        local ha, hb = a.e.home == true, b.e.home == true;
        if (ha ~= hb) then return ha; end
        return (a.e.order or 0) < (b.e.order or 0);
    end);
    local means0 = #sp + #gr + #it;
    -- (hud review) each way once: the ready ones are under Ready now, so the lists below hold only what is waiting
    local function waiting(list) local o = {}; for _, r in ipairs(list) do if (not r.ready) then o[#o + 1] = r; end end return o; end
    local wsp, wgr, wit = waiting(sp), waiting(gr), waiting(it);
    if (#ready == 0 and means0 == 0) then
        ready[1] = { key = 'none', title = 'Nothing to warp with yet', sub = Tr.EMPTY, h = 78, draw = draw_empty,
            act = { kind = 'info', text = Tr.EMPTY } };
    elseif (#ready == 0) then ready[1] = { key = 'none', title = 'Nothing is ready this moment', title_col = K.C.label2,
        act = { kind = 'info', text = 'Each row below says what it waits for' } }; end
    local secs = {};
    local ws = warp_section(Tr.zone_now);   -- (packets lane) at a warp NPC: its destinations first
    if (ws) then secs[#secs + 1] = ws; end
    secs[#secs + 1] = { header = 'Ready now', rows = ready };
    if (#wsp > 0) then secs[#secs + 1] = { header = 'Spells', rows = wsp }; end
    if (#wgr > 0) then secs[#secs + 1] = { header = 'Gear', rows = wgr }; end
    if (#wit > 0) then secs[#secs + 1] = { header = 'Items', rows = wit }; end
    secs[#secs + 1] = { header = 'Places', rows = place_rows(places(m)) };
    local on, on_name = nil, nil;   -- (T5) the Cast on row's bits: the first learned spell for somebody that can be cast
    for _, r in ipairs(sp) do if (r.cast_on and on == nil and r.value ~= 'Needs a party member here' and not tostring(r.value):find('^Needs level')) then on, on_name = r.cast_on, r.title; end end
    built = { at = now, secs = secs, means = #sp + #gr + #it + (ws and 1 or 0), spells = sp, gear = gr, items = it, ready = ready, cast_on = on, cast_on_name = on_name };
    return built;
end

-------------------------------------------------------------------------------- the page
function Tr.spec(ctx)
    local b = Tr.build(ctx);
    local spec = { id = 'travel', title = 'Travel', back = 'Menu' };   -- (r17n travel) never empty: Places and a word stay
    if (ctx and ctx.w) then spec.want_h = Tr.want_h(ctx, ctx.w); end
    return spec;
end

local TOP = -6;
function Tr.want_h(ctx, w)
    local b = Tr.build(ctx);
    local h = TOP + 12 + (b.cast_on and 44 or 0);
    for _, sec in ipairs(b.secs) do
        h = h + (sec.header and 24 or 6);
        for _, row in ipairs(sec.rows) do h = h + (row.h or K.T.row); end
    end
    return h;
end

Tr.DOUBLE = 0.45;
-- a tap on a row; 'sent' when a spell or an item really went (the page then shuts: T5), else nil
function Tr.tap(row, ctx)
    local a = row and row.act;
    if (a == nil) then return; end
    built.dirty = true;
    if (a.kind == 'cmd') then
        if (not row.usable) then
            K.haptic('warning');
            local okT, Toast = pcall(require, 'xi_ui_toast');
            if (okT and type(Toast) == 'table' and Toast.push and row.value) then pcall(Toast.push, { kind = 'info', who = row.title, text = tostring(row.value), ttl = 3 }); end
            return;
        end
        local c = a.cmd;
        if (a.cast_on) then   -- (T5) at whom "Cast on" says, read now; nobody: refused
            local t = spell_target(a.spell, ctx);
            if (t == nil) then K.haptic('warning'); log(a.spell.e.name .. ': nobody to cast it on'); return; end
            c = ('/ma "%s" %s'):format(a.spell.e.name, t);
        end
        K.haptic('medium');
        log(c);
        G.cmd(c);
        return 'sent';
    elseif (a.kind == 'gear') then
        local j = Tr.job;
        if (j and j.name == row.g.name) then
            if (G.now() - (j.t0 or -100) < Tr.DOUBLE) then return; end   -- (review) a double tap is one tap: it does not cancel what it began
            if (Tr.cancel()) then K.haptic('medium'); else K.haptic('warning'); end
        elseif (j ~= nil or not row.usable) then K.haptic('warning');
        else
            K.haptic('medium');
            -- (actions) the running swap goes to the top of Ready now: the list back to its top, its countdown in sight
            if (Tr.start(row.g)) then K.scroll_reset('pg_travel'); end
        end
    elseif (a.kind == 'warp_pick') then   -- (packets lane) first tap: the confirm card
        if (a.place.why) then
            K.haptic('warning');
            local okT, Toast = pcall(require, 'xi_ui_toast');
            if (okT and type(Toast) == 'table' and Toast.push) then pcall(Toast.push, { kind = 'info', who = row.title, text = tostring(a.place.why), ttl = 3 }); end
            return;
        end
        Tr.pick = { d = a.place.d, at = G.now() };
        K.haptic('light');
        K.scroll_reset('pg_travel');
    elseif (a.kind == 'warp_confirm') then   -- the card: Warp (sends, once) or Cancel
        local tp = ctx and ctx._tap;
        local r = row;
        if (tp and r.go_r and K.inside(tp, r.go_r[1], r.go_r[2], r.go_r[3], r.go_r[4])) then
            local ok, why = Warp.go(r.place);
            Tr.pick = nil;
            log('warp ' .. r.place.name .. ': ' .. (ok and 'going' or tostring(why)));
            K.haptic(ok and 'medium' or 'warning');
        elseif (tp and r.cancel_r and K.inside(tp, r.cancel_r[1], r.cancel_r[2], r.cancel_r[3], r.cancel_r[4])) then
            Tr.pick = nil;
            K.haptic('light');
        end
    elseif (a.kind == 'warp_stop') then
        Warp.cancel();
        K.haptic('light');
    elseif (a.kind == 'warp_release') then   -- (warps guard) free the client again after a stopped warp
        local ok, why = Warp.release();
        log('warp release: ' .. (ok and 'ok' or tostring(why)));
        K.haptic(ok and 'light' or 'warning');
    elseif (a.kind == 'info') then   -- (r17n travel) a row that cannot act says what to do, never a dead tap
        K.haptic('light');
        local okT, Toast = pcall(require, 'xi_ui_toast');
        if (okT and type(Toast) == 'table' and Toast.push) then pcall(Toast.push, { kind = 'info', who = row.title, text = a.text, ttl = 4 }); end
        log('info: ' .. tostring(row.title) .. ': ' .. tostring(a.text));
    elseif (a.kind == 'target') then
        K.haptic('light');
        log('target ' .. tostring(a.name));
        G.set_target(a.idx);
    else
        K.haptic('warning');
    end
end

function Tr.draw(ctx, w, h)
    local dl = imgui.GetWindowDrawList();
    local x0, y0 = K.v2(imgui.GetCursorScreenPos());
    local b = Tr.build(ctx);
    Tr.last = { x = x0, y = y0, w = w, h = h, built = b };
    -- (T5) a spell for somebody (Warp II): the shared "Cast on" row over the list
    Tr.on_rect = nil;
    if (b.cast_on and Acts and Acts.CastOn) then
        local _, rh = Acts.CastOn.draw(dl, ctx, 'travel', x0, y0, w, b.cast_on, { label = (b.cast_on_name or 'Cast') .. ' on', none = 'Needs a party member here', no_trust = true });
        Tr.on_rect = { x0, y0, w, rh };
        y0, h = y0 + rh, h - rh;
    end
    local z = K.zone('##pg_travel', x0, y0, w, h);
    Tr.zone_now = z;
    for _, sec in ipairs(b.secs) do for _, r in ipairs(sec.rows) do if (r.draw == draw_confirm) then r.z = z; end end end
    local row = K.list(dl, z, K.scroll('pg_travel'), x0, y0, w, h, b.secs, { top = TOP });
    if (row and ctx) then ctx._tap = z.tap; end
    local down = z.press ~= nil;
    if (down) then Tr.held = Tr.held or G.now(); else Tr.held = nil; end
    -- (T5) a spell or an item really used: the page shuts (a refused tap leaves it open)
    if (row and Tr.tap(row, ctx) == 'sent' and ctx and ctx.pop_close) then log('used: the page shuts'); ctx.pop_close(); end
end

function Tr.reset()
    Tr.job, Tr.done, Tr.used, Tr.told, Tr.last, Tr.held, Tr.failed = nil, nil, {}, {}, nil, nil, nil;
    Tr.pick = nil;
    built = { at = -100 };
    sp_cache, pl_cache = { key = nil, at = -100, list = {} }, { at = -100, list = {} };
    K.scroll_reset('pg_travel');
end

return Tr;
