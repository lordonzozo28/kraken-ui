--[[
  xi_ui_lootfloat -- (pg-loot lane, Onzozo 8 Dec: "floating icons that float up like how World of Warcraft does combat
  text from either the left or right hand side of a character ... if they have icons, let's use them. If they don't,
  let's just use a key for a key item. I want to know without having to pull up the chat what hit.")

  Loot text beside the player, in the floating layer (xi_ui_float F.draw_lootfloat), in place of the top-middle
  treasure banner (xi_ui_toast's 'treasure'; the other banners stay):
    obtain   an item you obtained (green)            pool   an item into the treasure pool (orange)
    won      someone else's pool win (grey, "Name:") lost   a pool item lost (red)
    key      a key item obtained (yellow, a key)     gil    gil obtained (yellow, a coin): "+1,500 gil"
    exp / limit / cp / ep  (r17p) "+1,234 EXP", "+300 limit points", "+500 capacity points", "+200 exemplar points"
             from the game's own lines about the player ("Rinna gains 1234 experience points."), "Chain #3" beside it
             when the line (or the one just before it) says "EXP chain #3!" / "Limit chain" / "Capacity chain". Only
             those lines: never a float from a value changing (zone-in, a job change, a level down are not gains),
             nothing for gil spent. /fullui loot float exp | gil on | off
    level / skill / ko / lot / pass / quest / mission  (fi2) from the game's own ids first: 0x029 (LF.packet29), 0x0D3
             (LF.lot_packet), 0x056 (LF.progress_packet); their chat lines the fallback, never floated twice. Merit and
             job points, currencies, Records of Eminence: their chat lines only. A packet about you with an id we do not
             float, and a beat-like line nothing matched: fullui.log once each (LF.once), so the gaps show
  Each entry: the game's item icon (a key / coin / bag glyph without one), the name, "x3" past one, Rare / Ex flag
  icons as the Bags lists draw them. Born beside the player (xi.ui.project on the player's position) on the side with
  room, rises ~90 pt over its life and fades: 4 s, 6 s for key items and Rare / Ex. A column: the newest at the base,
  older ones above; at most 5 up, the rest wait (nothing skipped); the same thing again within 1 s adds to its count.
  Never a finger (no zone, no hit). Reduce Motion / Animations off: no rise, a fading stack. /fullui loot float off:
  the old banner for pool drops, nothing for the rest (as before).

    local LF = require('xi_ui_lootfloat')
    LF.push{ kind, name, id, count, who }   LF.text(line, me) -> true when it was a loot line
    LF.draw(dl, env) env = { W, H, top, now, anchor = {x, y} or nil, avoid = { rects }, still, M }
--]]

local K = require('xi_ui_ios');
local G = require('xi_ui_game');
local okFi, Fi = pcall(require, 'xi_ui_floaticons');   -- (floaticons) each row's painted icon, by its kind
if (not okFi or type(Fi) ~= 'table') then Fi = nil; end

local LF = {};
LF.MAX = 5;            -- up at once
LF.LIFE, LF.LIFE_LONG = 4, 6;
LF.RISE = 90;          -- pt over a life
LF.MERGE = 1;          -- s: the same thing again adds to its count
LF.H, LF.GAP = 28, 4;  -- a row, the gap between rows
LF.OFF = 44;           -- pt from the anchor out to the column's near edge (at least)
LF.LANE = 1 / 3;       -- (r17p) the lane's middle: this far in from the screen's edge on its side
LF.live, LF.queue = {}, {};
LF.rects = {};         -- this frame's drawn rows (the checks)
LF.side = 'right';     -- this frame's side
LF.anchor_kind = nil;  -- 'player' | 'fixed' (the checks)

local function now() return G.now(); end

-- the item's Rare / Ex from its resource's flags (0x8000, 0x4000), as the Bags lists read them
local function flags_of(id)
    if (id == nil or id <= 0) then return false, false; end
    local r = G.item(id);
    local rf = r and tonumber(r.Flags) or 0;
    return math.floor(rf / 0x8000) % 2 == 1, math.floor(rf / 0x4000) % 2 == 1;
end

-- a name -> id, for the icon: ids seen in the pool (0x0D2, G.treasure) first, then the resources by name
local by_name = {};
function LF.remember(id, name) if (id and id > 0 and name) then by_name[name:lower()] = id; end end
local id_for1;
local function id_for(name)
    if (name == nil) then return nil; end
    -- (a count's plural: "3 beehive chips" -> "beehive chip")
    return id_for1(name) or (name:find('es$') and id_for1(name:sub(1, -3))) or (name:find('s$') and id_for1(name:sub(1, -2))) or nil;
end
function id_for1(name)
    local k = name:lower();
    if (by_name[k]) then return by_name[k]; end
    for _, p in ipairs(G.treasure() or {}) do if (p.name and p.name:lower() == k) then by_name[k] = p.id; return p.id; end end
    local ok, it = pcall(function ()
        local rm = AshitaCore and AshitaCore:GetResourceManager() or nil;
        return rm and rm.GetItemByName and rm:GetItemByName(name, 0) or nil;   -- (Ashita v4: name, language 0 English)
    end);
    local id = ok and type(it) == 'table' and tonumber(it.Id) or nil;
    if (id and id > 0) then by_name[k] = id; return id; end
    return nil;
end

local function same(a, b) return a.kind == b.kind and a.name == b.name and a.who == b.who; end
LF.POINTS = { exp = true, limit = true, cp = true, ep = true };
-- (floaticons, Onzozo 11 Dec: "anything that would become floating text") the game's other beats about you: a level, a
-- merit or job point, a skill up, a currency, a lot or a pass, a quest, a mission, a record of eminence. Never an
-- item's id looked up; never "x2" (merged ones keep the latest words)
LF.NOTE = { ko = true, level = true, level_down = true, merit = true, jp = true, skill = true, sparks = true, accolades = true,
    conquest = true, imperial = true, allied = true, currency = true, lot = true, pass = true, quest = true,
    quest_done = true, mission = true, roe = true, roe_done = true };
LF.CUR = { sparks = true, accolades = true, conquest = true, imperial = true, allied = true, currency = true };

function LF.push(e)
    if (type(e) ~= 'table' or (e.name == nil and e.kind ~= 'gil')) then return; end
    if (LF.POINTS[e.kind] and (tonumber(e.count) or 0) <= 0) then return; end   -- (r17p) never "+0", never a loss
    local t = now();
    e.count = math.max(1, math.floor(tonumber(e.count) or 1));
    if (LF.CUR[e.kind] and (tonumber(e.count) or 0) <= 0) then return; end
    if (e.id == nil and e.kind ~= 'key' and e.kind ~= 'gil' and not LF.POINTS[e.kind] and not LF.NOTE[e.kind]) then e.id = id_for(e.name); end
    if (e.id) then e.rare, e.ex = flags_of(e.id); end
    -- the same thing within LF.MERGE s: one entry, its count up (gil adds its amount)
    for _, list in ipairs({ LF.live, LF.queue }) do
        for _, o in ipairs(list) do
            if (same(o, e) and t - (o.at or o.born or t) <= LF.MERGE) then
                if (LF.NOTE[e.kind] and not LF.CUR[e.kind]) then o.at = t; return o; end   -- (a note twice: once)
                o.count = o.count + e.count;
                o.at = t;
                if (e.chain and (o.chain == nil or e.chain > o.chain)) then o.chain = e.chain; end
                if (o.born) then o.born = math.max(o.born, t - 0.5); end   -- (seen again: it stays a little longer)
                return o;
            end
        end
    end
    e.at = t;
    e.life = (e.kind == 'key' or e.kind == 'level' or e.kind == 'merit' or e.kind == 'jp' or e.kind == 'quest_done'
        or e.kind == 'roe_done' or e.kind == 'mission' or e.rare or e.ex) and LF.LIFE_LONG or LF.LIFE;
    LF.queue[#LF.queue + 1] = e;
    return e;
end

function LF.clear() LF.live, LF.queue, LF.rects, LF.from_pkt = {}, {}, {}, {}; end
function LF.reset_log() LF.logged, LF.log_n, LF.log_at = {}, 0, -1e9; end

-------------------------------------------------------------------------------- the chat lines (GUESSes: FFXI's English)

local function strip(s) return (s or ''):gsub('[%c]', ''):gsub('^%s+', ''):gsub('%s+$', ''); end
-- "a Beehive Chip" / "an Orichalcum Ingot" / "3 Beehive Chips" / "a pair of Gloves" -> name, count
local function item_words(s)
    s = strip(s):gsub('[%.!]+$', ''):gsub('%s+from%s+.*$', '');
    local n, rest = s:match('^([%d,]+)%s+(.+)$');
    local count = 1;
    if (n) then count = tonumber((n:gsub(',', ''))) or 1; s = rest; end
    s = s:gsub('^[Aa]n? pair of ', ''):gsub('^[Aa]n ', ''):gsub('^[Aa] ', ''):gsub('^[Tt]he ', ''):gsub('^[Ss]ome ', '');
    s = s:gsub('^%l', string.upper);
    return s, count;
end

-- (r17p) the points lines (GUESSes: FFXI's English, the colour codes already out): the player's own gains
local POINT_WORDS = { { 'experience points?', 'exp' }, { 'limit points?', 'limit' }, { 'capacity points?', 'cp' }, { 'exemplar points?', 'ep' } };
local CHAIN_WORDS = { { 'EXP chain', 'exp' }, { 'Limit chain', 'limit' }, { 'Capacity chain', 'cp' }, { 'Exemplar chain', 'ep' } };
LF.chain_seen = nil;   -- { kind, n, at }: a chain line waits 2 s for its gain
LF.opts = { exp = true, gil = true };
local seen_pkt;   -- (r17p1, below)
local function points(t, me)
    for _, cw in ipairs(CHAIN_WORDS) do
        local n = t:match(cw[1] .. ' #(%d+)');
        if (n) then LF.chain_seen = { kind = cw[2], n = tonumber(n), at = now() }; break; end
    end
    for _, pw in ipairs(POINT_WORDS) do
        local who, n = t:match('(%S+) gains? ([%d,]+) ' .. pw[1]);
        if (who == nil) then who, n = t:match('(%S+) earns? ([%d,]+) ' .. pw[1]); end
        if (who and n) then
            if (who ~= me and who ~= 'You') then return true; end   -- (someone else's: not ours, not drawn)
            if (LF.opts.exp == false) then return true; end
            local amount = tonumber((n:gsub(',', ''))) or 0;
            if (seen_pkt(pw[2], amount)) then LF.chain_seen = nil; return true; end   -- (r17p1) its packet's float is up
            local c = LF.chain_seen;
            local chain = (c and c.kind == pw[2] and now() - c.at <= 2) and c.n or nil;
            if (chain) then LF.chain_seen = nil; end
            LF.push({ kind = pw[2], name = pw[2], count = tonumber((n:gsub(',', ''))) or 0, chain = chain });
            return true;
        end
    end
    return false;
end

-- (r17p1) the points from the game's own message packet (0x02D: actor id 0x04, target 0x08, param 0x10, param 2 0x14,
-- message 0x18), keyed on the message id; the chat line is the fallback. Seen on Onzozo's phone (tape 2026-12-09 10:54,
-- an Eschan Worm): 0x02D actor 785752 (Chocobogirl) param 640 message 8, then 3.2 s later the line "Chocobogirl gains
-- 640 experience points." The other ids are the game's message table's (Windower res action_messages): 105 the same
-- as 8, 253 "EXP chain #<param 2>! ... gains <param> experience points.", 371 limit points, 372 "Limit chain", 718
-- capacity points, 735 "Capacity Chain". A packet's gain marks its line as seen (same kind and amount within 8 s):
-- never counted twice.
LF.MSG = { [8] = { 'exp' }, [105] = { 'exp' }, [253] = { 'exp', true }, [371] = { 'limit' }, [372] = { 'limit', true },
    [718] = { 'cp' }, [735] = { 'cp', true } };
LF.from_pkt = {};   -- { kind, count, at }: gains pushed from packets, waiting for their lines
local function u16(d, o) local a, b = d:byte(o + 1, o + 2); return (a or 0) + 256 * (b or 0); end
local function u32(d, o) return u16(d, o) + 65536 * u16(d, o + 2); end
function LF.packet(data, my_id)
    if (type(data) ~= 'string' or #data < 0x1A or my_id == nil or my_id == 0) then return false; end
    local m = LF.MSG[u16(data, 0x18)];
    if (m == nil) then
        if (u32(data, 0x04) == my_id) then LF.once('0x02D:' .. u16(data, 0x18), ('no float for 0x02D message %d (p1 %d, p2 %d)'):format(u16(data, 0x18), u32(data, 0x10), u32(data, 0x14))); end
        return false;
    end
    if (u32(data, 0x04) ~= my_id) then return true; end   -- (someone else's: not ours)
    local n, chain = u32(data, 0x10), m[2] and u32(data, 0x14) or nil;
    if (LF.opts.exp == false or n <= 0) then return true; end
    LF.from_pkt[#LF.from_pkt + 1] = { kind = m[1], count = n, at = now() };
    LF.push({ kind = m[1], name = m[1], count = n, chain = (chain and chain > 0) and chain or nil });
    return true;
end
-------------------------------------------------------------------------------- (fi2) gaps to fullui.log

-- fullui.log only (xi.log, never the game's chat): each key once a session, at most one line a second, LF.LOG_MAX in all
LF.LOG_MAX, LF.LOG_GAP = 60, 1;
LF.logged, LF.log_n, LF.log_at = {}, 0, -1e9;
LF.log = function (s) if (xi and xi.log) then pcall(xi.log, '[fullui] float: ' .. s); end end
function LF.once(key, s)
    if (LF.logged[key]) then return false; end
    local t = now();
    if (LF.log_n >= LF.LOG_MAX or t - LF.log_at < LF.LOG_GAP) then return false; end   -- (rate-limited: the key may log later)
    LF.logged[key], LF.log_n, LF.log_at = true, LF.log_n + 1, t;
    LF.log(s);
    return true;
end

-------------------------------------------------------------------------------- (fi2) the beats by the game's message ids

-- 0x029 (battle message: actor id 0x04, target id 0x08, param 1 0x0C, param 2 0x10, message 0x18), the ids from the
-- game's message table (Windower res action_messages; GUESSes until a tape shows them, fullui.log names each the first
-- time): 9 "<actor> attains level <p1>!", 11 "<actor> falls to level <p1>.", 38 "<target>'s <skill p1> skill rises
-- 0.<p2> points.", 53 "<target>'s <skill p1> skill reaches level <p2>.", and the defeat ids xi_ui_group's timers use
-- (6, 20, 97, 113, 406, 605, 646: the target defeated) for "You were KO'd". A message about you with any other id:
-- fullui.log, once per id.
LF.MSG29 = { [9] = 'level', [11] = 'level_down', [38] = 'skill_rise', [53] = 'skill_reach' };
LF.KO_MSG = { [6] = true, [20] = true, [97] = true, [113] = true, [406] = true, [605] = true, [646] = true };
LF.SKILL = { [1] = 'Hand-to-hand', [2] = 'Dagger', [3] = 'Sword', [4] = 'Great sword', [5] = 'Axe', [6] = 'Great axe',
    [7] = 'Scythe', [8] = 'Polearm', [9] = 'Katana', [10] = 'Great katana', [11] = 'Club', [12] = 'Staff', [25] = 'Archery',
    [26] = 'Marksmanship', [27] = 'Throwing', [28] = 'Guard', [29] = 'Evasion', [30] = 'Shield', [31] = 'Parrying',
    [32] = 'Divine magic', [33] = 'Healing magic', [34] = 'Enhancing magic', [35] = 'Enfeebling magic',
    [36] = 'Elemental magic', [37] = 'Dark magic', [38] = 'Summoning magic', [39] = 'Ninjutsu', [40] = 'Singing',
    [41] = 'Stringed instrument', [42] = 'Wind instrument', [43] = 'Blue magic', [44] = 'Geomancy', [45] = 'Handbell',
    [48] = 'Fishing', [49] = 'Woodworking', [50] = 'Smithing', [51] = 'Goldsmithing', [52] = 'Clothcraft',
    [53] = 'Leathercraft', [54] = 'Bonecraft', [55] = 'Alchemy', [56] = 'Cooking', [57] = 'Synergy' };
-- (the status ids the stacks show, not floats: never logged as gaps) xi_ui_group's applied / worn off
LF.QUIET29 = { [204] = true, [206] = true, [230] = true, [236] = true, [237] = true, [266] = true, [268] = true,
    [271] = true, [277] = true };
local function idpush(kind, e, msg)
    LF.from_pkt[#LF.from_pkt + 1] = { kind = kind, id = msg, at = now() };
    LF.once('id:' .. kind .. ':' .. tostring(msg), ('%s from message id %s'):format(kind, tostring(msg)));
    return LF.push(e);
end
function LF.packet29(data, my_id)
    if (type(data) ~= 'string' or #data < 0x1A or my_id == nil or my_id == 0) then return false; end
    local actor, target = u32(data, 0x04), u32(data, 0x08);
    if (actor ~= my_id and target ~= my_id) then return false; end
    local p1, p2, msg = u32(data, 0x0C), u32(data, 0x10), u16(data, 0x18) % 32768;
    local m = LF.MSG29[msg];
    if (m == 'level' or m == 'level_down') then
        if (p1 >= 1 and p1 <= 99) then
            idpush(m, { kind = m, name = 'Level ' .. p1 .. ((m == 'level') and '!' or '') }, msg);
            return true;
        end
    elseif (m == 'skill_rise' and LF.SKILL[p1] and p2 >= 1 and p2 <= 9) then
        idpush('skill', { kind = 'skill', name = LF.SKILL[p1] .. ' skill +0.' .. p2 }, msg);
        return true;
    elseif (m == 'skill_reach' and LF.SKILL[p1] and p2 >= 1 and p2 <= 999) then
        idpush('skill', { kind = 'skill', name = LF.SKILL[p1] .. ' skill ' .. p2 }, msg);
        return true;
    elseif (LF.KO_MSG[msg]) then
        if (target == my_id) then idpush('ko', { kind = 'ko', name = 'You were KO\'d' }, msg); return true; end
        return false;   -- (you defeated something: the defeat capsule's)
    end
    if (not LF.QUIET29[msg]) then LF.once('0x029:' .. msg, ('no float for 0x029 message %d (actor %s, target %s, p1 %d, p2 %d)'):format(msg, actor == my_id and 'you' or 'other', target == my_id and 'you' or 'other', p1, p2)); end
    return false;
end

-- 0x0D3 (a lot or a drop in the treasure pool: highest lotter 0x04, current lotter id 0x08, current lot 0x12 (65535 a
-- pass), pool index 0x14, drop 0x15 (0: a lot, not the item leaving the pool); Windower fields, a GUESS until a tape
-- shows it): your own lot ("<item> 523") or pass, the item's name from the pool
function LF.lot_packet(data, my_id)
    if (type(data) ~= 'string' or #data < 0x16 or my_id == nil or my_id == 0) then return false; end
    if (u32(data, 0x08) ~= my_id or (data:byte(0x16) or 0) ~= 0) then return false; end
    local lot, idx = u16(data, 0x12), data:byte(0x15) or 255;
    local name, id = nil, nil;
    for _, p in ipairs(G.treasure() or {}) do if (p.i == idx) then name, id = p.name, p.id; end end
    if (name == nil) then LF.once('0x0D3:noitem', 'a lot / pass on pool slot ' .. idx .. ' with no item there'); return false; end
    if (lot == 65535) then idpush('pass', { kind = 'pass', name = name, id = id }, 'lot'); return true; end
    if (lot >= 1 and lot <= 999) then idpush('lot', { kind = 'lot', name = name .. ' ' .. lot, id = id }, 'lot'); return true; end
    return false;
end

-- (fi2) quests and missions by the log the server keeps: packet 0x056 (xi_pg_progress_data reads it for the Progress
-- page, its ports and names). A quest bit newly set in an area's current port: accepted; in its completed port:
-- complete. A storyline's current mission changing: the new one; its completed count rising: the last one complete.
-- Only a CHANGE floats (the first copy of a port, a zone-in's resend: nothing), at most 3 a packet.
LF.qsnap, LF.msnap = {}, nil;
local function bit_of(str, n) local b = str:byte(math.floor(n / 8) + 1); return b ~= nil and math.floor(b / 2 ^ (n % 8)) % 2 == 1; end
function LF.progress_packet(id, D)
    if (id ~= 0x056 or type(D) ~= 'table' or type(D.ports) ~= 'table' or D.AREAS == nil) then return false; end
    local n = 0;
    for _, a in ipairs(D.AREAS) do
        for _, port in ipairs({ a.cur, a.done }) do
            local new = D.ports[port];
            local old = LF.qsnap[port];
            if (new ~= nil) then LF.qsnap[port] = new; end
            if (old ~= nil and new ~= nil and old ~= new) then
                for q = 0, (a.bits or 256) - 1 do
                    if (n < 3 and bit_of(new, q) and not bit_of(old, q)) then
                        local kind = (port == a.done) and 'quest_done' or 'quest';
                        local okN, name = pcall(D.quest_name, a, q);
                        idpush(kind, { kind = kind, name = okN and name or ('Quest ' .. q) }, '0x056');
                        n = n + 1;
                    end
                end
            end
        end
    end
    local okM, ms = pcall(D.missions);
    if (okM and type(ms) == 'table') then
        local prev = LF.msnap;
        LF.msnap = {};
        for _, e in ipairs(ms) do
            LF.msnap[e.key] = { raw = e.raw, ndone = e.ndone, name = e.name, state = e.state };
            local o = prev and prev[e.key];
            if (o and n < 3) then
                if (e.ndone and o.ndone and e.ndone > o.ndone) then
                    idpush('mission', { kind = 'mission', name = tostring(e.last or o.name or e.label) .. ' complete' }, '0x056'); n = n + 1;
                elseif (e.raw ~= o.raw and e.state == 'current' and e.named) then
                    idpush('mission', { kind = 'mission', name = tostring(e.name) }, '0x056'); n = n + 1;
                end
            end
        end
    end
    return n > 0;
end

-- a line's gain already pushed from its packet: consumed (true)
seen_pkt = function (kind, n)
    local t = now();
    for i = #LF.from_pkt, 1, -1 do
        local g = LF.from_pkt[i];
        if (t - g.at > 8) then table.remove(LF.from_pkt, i);
        elseif (g.kind == kind and g.count == n) then table.remove(LF.from_pkt, i); return true; end
    end
    return false;
end

-- (floaticons) the other beats (GUESSes: FFXI's English, the colour codes already out); someone else's: not drawn
LF.CUR_WORDS = { { 'sparks? of eminence', 'sparks', 'sparks' }, { 'unity accolades?', 'accolades', 'accolades' },
    { 'conquest points?', 'conquest', 'conquest points' }, { 'imperial standing', 'imperial', 'imperial standing' },
    { 'allied notes?', 'allied', 'allied notes' }, { 'bayld', 'currency', 'bayld' }, { 'cruor', 'currency', 'cruor' },
    { 'beastman seals?', 'currency', 'beastman seals' }, { 'kindred\'s seals?', 'currency', 'kindred\'s seals' },
    { 'zeni', 'currency', 'zeni' }, { 'gallimaufry', 'currency', 'gallimaufry' }, { 'hallmarks?', 'currency', 'hallmarks' },
    { 'gallantry', 'currency', 'gallantry' }, { 'mog segments?', 'currency', 'mog segments' },
    { 'escha silt', 'currency', 'escha silt' }, { 'escha beads?', 'currency', 'escha beads' } };
local function mine(who, me) return who == nil or who == me or who == 'You' or who == 'you'; end
local function cap(s) return (s or ''):gsub('^%l', string.upper); end
-- (fi2) the game's own ids first: a beat the packets already floated (LF.packet29, LF.lot_packet) is not floated again
-- from its line; a line floated alone says so in fullui.log once per kind (Onzozo's sessions show which ids are missing)
LF.ID_KINDS = { level = true, level_down = true, skill = true, lot = true, pass = true, ko = true, quest = true,
    quest_done = true, mission = true, roe = true, roe_done = true };
local function seen_kind(kind)
    local t = now();
    for i = #LF.from_pkt, 1, -1 do
        local g = LF.from_pkt[i];
        if (t - g.at > 8) then table.remove(LF.from_pkt, i);
        elseif (g.kind == kind and g.id) then table.remove(LF.from_pkt, i); return true; end
    end
    return false;
end
local function tpush(e)
    if (LF.ID_KINDS[e.kind]) then
        if (seen_kind(e.kind)) then return nil; end
        LF.once('text:' .. e.kind, 'a ' .. e.kind .. ' float from its chat line alone (no packet id seen for it): ' .. tostring(e.name));
    end
    return LF.push(e);
end
-- (12-11e roe2) Records of Eminence from the server's own RoE packets (xi_ui_roelive: a newer 0x111 / 0x112), kind
-- 'roe' (progress) or 'roe_done'; its chat line within 8 s is then not floated again
function LF.roe(kind, name)
    if (kind ~= 'roe' and kind ~= 'roe_done') then return nil; end
    return idpush(kind, { kind = kind, name = name }, '0x111');
end
local function notes(t, me)
    local who, n = t:match('^(%S+) was defeated by ') or t:match('^(%S+) falls to the ground'), nil;
    if (who) then if (who == me or who == 'You') then tpush({ kind = 'ko', name = 'You were KO\'d' }); return true; end return false; end
    who, n = t:match('^(%S+) attains level (%d+)');
    if (who) then if (mine(who, me)) then tpush({ kind = 'level', name = 'Level ' .. n .. '!' }); end return true; end
    who, n = t:match('^(%S+) falls to level (%d+)');
    if (who) then if (mine(who, me)) then tpush({ kind = 'level_down', name = 'Level ' .. n }); end return true; end
    for _, mp in ipairs({ { 'merit point', 'merit', 'Merit point' }, { 'job point', 'jp', 'Job point' } }) do
        who = t:match('^(%S+) earns a ' .. mp[1]);
        if (who) then
            local tot = t:match('Total: ?(%d+)');
            if (mine(who, me)) then tpush({ kind = mp[2], name = '+1 ' .. mp[3]:lower() .. (tot and (' (' .. tot .. ')') or '') }); end
            return true;
        end
    end
    local sk, by;
    who, sk, by = t:match('^(%S+)\'s (.-) skill rises ([%d%.]+) points?');
    if (who) then if (mine(who, me)) then tpush({ kind = 'skill', name = cap(sk) .. ' skill +' .. by }); end return true; end
    who, sk, by = t:match('^(%S+)\'s (.-) skill reaches level (%d+)');
    if (who) then if (mine(who, me)) then tpush({ kind = 'skill', name = cap(sk) .. ' skill ' .. by }); end return true; end
    for _, cw in ipairs(LF.CUR_WORDS) do
        local a = t:match('([%d,]+) ' .. cw[1]);
        if (a and t:lower():find(cw[1])) then
            local w2 = t:match('^(%S+) %a+s? ');
            if (w2 == nil or mine(w2, me) or not t:match('^%S+ [oegr]%a+s ')) then
                tpush({ kind = cw[2], name = cw[3], unit = cw[3], count = tonumber((a:gsub(',', ''))) or 0 });
            end
            return true;
        end
    end
    local roe = t:match('^Records of Eminence: (.-)%.?$') or t:match('^Records of Eminence objective "?(.-)"? complete');
    if (roe) then
        local done = t:lower():find('complete', 1, true) ~= nil;
        local prog = t:match('Progress: (%d+/%d+)');
        roe = roe:gsub('%s*Progress:.*$', ''):gsub('[%.!]+$', '');
        tpush({ kind = done and 'roe_done' or 'roe', name = roe .. (prog and (' ' .. prog) or '') });
        return true;
    end
    local q = t:match('^Quest accepted:? (.+)$');
    if (q) then tpush({ kind = 'quest', name = (q:gsub('[%.!]+$', '')) }); return true; end
    q = t:match('^Quest complete[d]?:? (.+)$');
    if (q) then tpush({ kind = 'quest_done', name = (q:gsub('[%.!]+$', '')) }); return true; end
    q = t:match('^Mission complete[d]?:? (.+)$') or t:match('^Mission accepted:? (.+)$');
    if (q) then tpush({ kind = 'mission', name = (q:gsub('[%.!]+$', '')) }); return true; end
    local lw, li, lp = t:match('^(%S+)\'s lot for (.-): (%d+) points?');
    if (lw) then if (mine(lw, me)) then tpush({ kind = 'lot', name = (item_words(li)) .. ' ' .. lp }); end return true; end
    local pw, pi = t:match('^(%S+) passes? on (.-)%.?$');
    if (pw) then if (mine(pw, me)) then tpush({ kind = 'pass', name = (item_words(pi)) }); end return true; end
    return false;
end

-- one chat line: true when it was loot (and pushed)
-- (fi2) a line nothing matched that looks like a beat of yours (a number, a gain, a level ...): fullui.log, once per
-- chat mode and the line's shape (digits as #, your name as <me>)
LF.BEAT_WORDS = { 'obtain', 'earn', 'gain', 'receive', 'level', 'skill', 'point', 'lot', 'pass', 'complete', 'record',
    'quest', 'mission', 'defeat', 'merit', 'eminence', 'accolade', 'notes', 'standing' };
local function unmatched(t, me, mode)
    local low = t:lower();
    local beat = low:find('%d') ~= nil;
    for _, w in ipairs(LF.BEAT_WORDS) do if (beat) then break; end if (low:find(w, 1, true)) then beat = true; end end
    if (not beat) then return; end
    local shape = t;
    if (me and me ~= '') then shape = shape:gsub(me:gsub('%W', '%%%0'), '<me>'); end
    shape = shape:gsub('%d[%d,%.]*', '#'):sub(1, 48);
    LF.once('text:' .. tostring(mode) .. ':' .. shape, ('no float for a line (mode %s): %s'):format(tostring(mode), shape));
end
LF.unmatched = unmatched;

function LF.text(line, me, mode)
    local ok_, r_ = pcall(LF.text1, line, me);
    if (ok_ and r_ == false) then unmatched(strip(line), me, mode); end
    return ok_ and r_;
end
function LF.text1(line, me)
    local t = strip(line);
    if (t == '') then return false; end
    if (points(t, me)) then return true; end
    if (t:match('^[%a ]+ chain #%d+!?$')) then return true; end   -- (a chain line alone: kept for its gain)
    if (notes(t, me)) then return true; end
    local ki = t:match('^Obtained key item: (.+)$');
    if (ki) then LF.push({ kind = 'key', name = (item_words(ki)) }); return true; end
    local g = t:match('^Obtained ([%d,]+) gil') or t:match('^You obtain ([%d,]+) gil');
    local who, g2 = t:match('^(%S+) obtains? ([%d,]+) gil');
    if (g == nil and g2 and (who == me or who == 'You')) then g = g2; end
    if (g) then
        if (LF.opts.gil ~= false) then LF.push({ kind = 'gil', name = 'Gil', count = tonumber((g:gsub(',', ''))) or 1 }); end
        return true;
    end
    if (g2) then return false; end   -- (someone else's share of gil: not yours)
    local tmp = t:match('^You obtain the temporary item: (.+)$');
    if (tmp) then local n, c = item_words(tmp); LF.push({ kind = 'obtain', name = n, count = c }); return true; end
    local ob = t:match('^Obtained: (.+)$') or t:match('^You obtain (.+)$');
    if (ob) then local n, c = item_words(ob); LF.push({ kind = 'obtain', name = n, count = c }); return true; end
    local w, what = t:match('^(%S+) obtains? (.+)$');
    if (w and what and not what:find(' points?', 1) ) then
        local n, c = item_words(what);
        if (w == me or w == 'You') then LF.push({ kind = 'obtain', name = n, count = c });
        else LF.push({ kind = 'won', name = n, count = c, who = w }); end
        return true;
    end
    local lost = t:match('^(.+) was lost%.$') or t:match('^(.+) lost%.$');
    if (lost and #lost < 48 and not lost:find('^You')) then
        local n = item_words(lost);
        if (id_for(n)) then LF.push({ kind = 'lost', name = n }); return true; end   -- (only a real item's name: never "the battle")
    end
    return false;
end

-------------------------------------------------------------------------------- drawing

local COL = { obtain = 'green', pool = 'orange', won = 'label2', lost = 'red', key = 'yellow', gil = 'yellow',
    exp = 'teal', limit = 'purple', cp = 'blue', ep = 'pink',
    level = 'yellow', level_down = 'red', merit = 'purple', jp = 'blue', skill = 'green', sparks = 'orange',
    accolades = 'yellow', conquest = 'red', imperial = 'yellow', allied = 'blue', currency = 'label', lot = 'orange',
    pass = 'label2', quest = 'orange', quest_done = 'green', mission = 'blue', roe = 'teal', roe_done = 'yellow', ko = 'red' };
local GLYPH = { obtain = 'bag', pool = 'chest', won = 'bag', lost = 'chest', key = 'key', gil = 'coin',
    exp = 'star', limit = 'crown', cp = 'trophy', ep = 'sparkle',
    level = 'chevron_u', level_down = 'chevron_d', merit = 'crown', jp = 'trophy', skill = 'chevron_u', sparks = 'sparkle',
    accolades = 'star', conquest = 'flag', imperial = 'globe', allied = 'envelope', currency = 'coin', lot = 'chest',
    pass = 'hand', quest = 'book', quest_done = 'check', mission = 'flag', roe = 'pencil', roe_done = 'trophy', ko = 'xmark' };
local UNIT = { exp = 'EXP', limit = 'limit points', cp = 'capacity points', ep = 'exemplar points' };
LF.COL, LF.GLYPH = COL, GLYPH;

local function fmt_int(n)
    local s = tostring(math.floor(n or 0));
    return (s:reverse():gsub('(%d%d%d)', '%1,'):reverse():gsub('^,', ''));
end
local function label(e)
    if (e.kind == 'gil') then return '+' .. fmt_int(e.count) .. ' gil'; end
    if (UNIT[e.kind]) then return '+' .. fmt_int(e.count) .. ' ' .. UNIT[e.kind]; end
    if (e.unit) then return '+' .. fmt_int(e.count) .. ' ' .. e.unit; end
    local s = e.name or '?';
    if (e.who) then s = e.who .. ': ' .. s; end
    return s;
end
local function size(e)
    local fs = 15;
    local w = 8 + 22 + 6 + K.tw(label(e), fs, 'semibold');
    if (e.kind ~= 'gil' and not UNIT[e.kind] and not LF.NOTE[e.kind] and e.count > 1) then w = w + 6 + K.tw('x' .. e.count, 13, 'semibold'); end
    if (e.chain) then w = w + 6 + K.tw('Chain #' .. e.chain, 12, 'semibold'); end
    if (e.rare) then w = w + 16; end
    if (e.ex) then w = w + 16; end
    return math.floor(w + 10), LF.H;
end

local function over(a, b) return a[1] < b[1] + b[3] and b[1] < a[1] + a[3] and a[2] < b[2] + b[4] and b[2] < a[2] + a[4]; end
local function covered(r, avoid)
    local n = 0;
    for _, a in ipairs(avoid or {}) do if (a and a[3] and a[4] and over(r, a)) then n = n + 1; end end
    return n;
end

-- the oldest up when others wait: it goes sooner (nothing skipped, the wait short)
local function step(t)
    for i = #LF.live, 1, -1 do
        local e = LF.live[i];
        if (t - e.born >= e.life) then table.remove(LF.live, i); end
    end
    if (#LF.queue > 0 and #LF.live >= LF.MAX) then
        local o = LF.live[#LF.live];
        if (o) then o.life = math.min(o.life, t - o.born + 1.2); end
    end
    while (#LF.queue > 0 and #LF.live < LF.MAX) do
        local e = table.remove(LF.queue, 1);
        e.born = t;
        table.insert(LF.live, 1, e);   -- (the newest at the base)
    end
end

-- (hot-stacks C, Onzozo: the limit points and the Records of Eminence drawn centre-right, faded, over the fight) with the
-- stacks up (xi_ui_log side by side), every float enters on the chat side at the bottom-left as a one-line row of the
-- chat column (add(e, text, tone) -> its row, xi_ui_log L.add_note), never in the middle. An entry merged later (x2,
-- more gil) updates its row's words. Nothing drawn here: LF.rects stays empty, LF.anchor_kind 'stack'
function LF.line(e)
    local s = label(e);
    if (e.chain) then s = s .. '  Chain #' .. e.chain; end
    if (e.kind ~= 'gil' and not UNIT[e.kind] and not LF.NOTE[e.kind] and (e.count or 1) > 1) then s = s .. ' x' .. e.count; end
    return s;
end
function LF.sink(t, add)
    for i = #LF.rects, 1, -1 do LF.rects[i] = nil; end
    LF.anchor_kind = 'stack';
    while (#LF.queue > 0) do local e = table.remove(LF.queue, 1); e.born = t; table.insert(LF.live, 1, e); end
    for i = #LF.live, 1, -1 do
        local e = LF.live[i];
        local s = LF.line(e);
        if (e.row == nil) then e.row = add(e, s, COL[e.kind] or 'label'); e.row_s = s;
        elseif (e.row_s ~= s and e.row.e) then e.row.e.text = s; e.row_s = s; e.row.t = t; end
        if (t - e.born >= math.max(e.life, LF.MERGE + 0.5)) then table.remove(LF.live, i); end
    end
    return 0;
end

function LF.draw(dl, env)
    local C = K.C;
    local rects = LF.rects;
    for i = #rects, 1, -1 do rects[i] = nil; end
    local t = env.now or now();
    step(t);
    if (#LF.live == 0) then return 0; end
    local W, H, M = env.W, env.H, env.M or 12;
    local still = env.still;
    -- the anchor: the player's projection, or a fixed spot centre-right of the play area
    local ax, ay = nil, nil;
    if (env.anchor) then ax, ay = env.anchor[1], env.anchor[2]; LF.anchor_kind = 'player';
    else ax, ay = W * 0.62, H * 0.5; LF.anchor_kind = 'fixed'; end
    -- the column's width and height (the rise above the stack)
    local cw, ch = 0, 0;
    for _, e in ipairs(LF.live) do local w = size(e); cw = math.max(cw, w); end
    ch = #LF.live * (LF.H + LF.GAP) + (still and 0 or LF.RISE);
    local base = math.max(env.top + ch, math.min(H - 8, ay)) - LF.H;   -- (the newest row's top)
    -- the side: right unless it is covered or off the screen, then left; both bad: the less covered, slid clear
    -- (r17p, Onzozo: "a little too close to the center of the screen. Can you pull them out a little bit?") the lane a
    -- third of the way in from that side's edge (its middle there), never nearer the player than LF.OFF
    local function col(side)
        local x;
        if (side == 'right') then x = math.max(ax + LF.OFF, W * (1 - LF.LANE) - cw * 0.5);
        else x = math.min(ax - LF.OFF - cw, W * LF.LANE - cw * 0.5); end
        return { x, base + LF.H - ch, cw, ch };
    end
    local function fits(r) return r[1] >= M and r[1] + r[3] <= W - M; end
    local side = 'right';
    local rr, rl = col('right'), col('left');
    local cr, cl = covered(rr, env.avoid), covered(rl, env.avoid);
    if (not fits(rr) or cr > 0) then
        if (fits(rl) and cl == 0) then side = 'left';
        elseif (fits(rl) and (not fits(rr) or cl < cr)) then side = 'left'; end
    end
    local r = (side == 'right') and rr or rl;
    -- (r17p) the lane covers something of ours (the status chips, turned): stepped back toward the player, as far as
    -- the old place beside it, until it is clear
    local function clear_from(sd, c)
        local near = (sd == 'right') and (ax + LF.OFF) or (ax - LF.OFF - cw);
        local x = c[1];
        if (covered(c, env.avoid) == 0 and fits(c)) then return x; end
        local step = (near > x) and 8 or -8;
        while ((step > 0 and x < near) or (step < 0 and x > near)) do
            x = x + step;
            if ((step > 0 and x > near) or (step < 0 and x < near)) then x = near; end
            local t = { x, c[2], c[3], c[4] };
            if (fits(t) and covered(t, env.avoid) == 0) then return x; end
        end
        return nil;
    end
    if (covered(r, env.avoid) > 0) then
        local x = clear_from(side, r);
        if (x) then r[1] = x;
        else   -- (that side has no clear place: the other side's, if it has one)
            local other = (side == 'right') and 'left' or 'right';
            local o = (other == 'right') and rr or rl;
            local x2 = clear_from(other, o);
            if (x2) then side, r = other, o; r[1] = x2; end
        end
    end
    -- still over something above the player (the chips, turned): the column moved down under it, if there is room
    for _ = 1, 3 do
        local moved = false;
        for _, a in ipairs(env.avoid or {}) do
            if (a and a[3] and over(r, a) and a[2] + a[4] < base + LF.H) then
                local dy = a[2] + a[4] + 6 - r[2];
                local t = { r[1], r[2] + dy, r[3], r[4] };
                if (t[2] + t[4] <= H - 8 and covered(t, env.avoid) < covered(r, env.avoid)) then r[2] = t[2]; base = base + dy; moved = true; end
            end
        end
        if (not moved) then break; end
    end
    -- slid sideways clear of what it still covers (the target bar, the band, the map panel), kept on the screen
    for _ = 1, 4 do
        local moved = false;
        for _, a in ipairs(env.avoid or {}) do
            if (a and a[3] and over(r, a)) then
                local nx = (side == 'right') and (a[1] + a[3] + 6) or (a[1] - 6 - r[3]);
                if (nx >= M and nx + r[3] <= W - M) then r[1] = nx; moved = true; end
            end
        end
        if (not moved) then break; end
    end
    r[1] = math.max(M, math.min(W - M - r[3], r[1]));
    LF.side, LF.col = side, r;
    local x0 = r[1];
    local dt = K.dt or (1 / 60);
    for i, e in ipairs(LF.live) do
        local age = t - e.born;
        local w, h = size(e);
        local slot = (i - 1) * (LF.H + LF.GAP);
        -- the slot eased (a new row pushes the rest up smoothly); still: at once
        if (e.slot == nil or still or env.snap) then e.slot = slot;
        else e.slot = e.slot + (slot - e.slot) * math.min(1, dt * 12); end
        if (i > 1) then e.slot = math.max(e.slot, LF.live[i - 1].slot + LF.H + LF.GAP); end   -- (pushed up at once: never two on one spot)
        local rise = still and 0 or (LF.RISE * math.min(1, age / e.life));
        local y = base - e.slot - rise;
        local x = x0 + math.floor((cw - w) * 0.5);   -- (r17p) each row centred in its lane (a short one no nearer the middle)
        -- in 0.15 s, out over the last 30%
        local a = math.min(1, age / 0.15);
        local tail = e.life * 0.7;
        if (age > tail) then a = a * math.max(0, 1 - (age - tail) / (e.life - tail)); end
        if (still and age < 0.15) then a = 1; end
        if (a > 0.01 and y + h > env.top) then
            local tone = C[COL[e.kind] or 'label'] or C.label;
            K.rect(dl, x, y, w, h, K.alpha(C.backing, 150 * a), h * 0.5);
            local ix, iy = x + 6, y + (h - 22) * 0.5;
            local iid = (e.id and e.kind ~= 'key' and e.kind ~= 'gil' and not UNIT[e.kind]) and e.id or nil;
            -- (floaticons) the painted icon of its kind (an item: the game's own icon first), sized to the text and
            -- on the capitals' middle; off / Pictures off: the game's icon or the line glyph as before
            local fi = Fi ~= nil and Fi.draw(dl, Fi.cat(e.kind), ix + 1, math.floor(y + (h - 15) * 0.5 - 1 + 15 * 0.56 - Fi.size(15) * 0.5 + 0.5), Fi.size(15), { a = a, id = iid });
            local ref = (not fi and iid) and G.item_icon(iid) or nil;
            if (fi) then
                -- (drawn)
            elseif (K.image(dl, ref, ix, iy, 22, 22, K.alpha(C.hi, 255 * a))) then
                -- (drawn: K.image, the one image path; a ref that is not a texture falls to the glyph)
            else
                K.circle(dl, ix + 11, iy + 11, 11, K.fade(tone, 0.25 * a), true);
                K.glyph(dl, GLYPH[e.kind] or 'bag', ix + 11, iy + 11, 14, K.fade(tone, a), 1.5);
            end
            local tx = ix + 22 + 6;
            local s = label(e);
            K.text(dl, tx, y + (h - 15) * 0.5 - 1, 15, K.fade(tone, a), s, 'semibold');
            tx = tx + K.tw(s, 15, 'semibold');
            if (e.chain) then
                local c = 'Chain #' .. e.chain;
                K.text(dl, tx + 6, y + (h - 12) * 0.5, 12, K.fade(C.label2, a), c, 'semibold');
                tx = tx + 6 + K.tw(c, 12, 'semibold');
            end
            if (e.kind ~= 'gil' and not UNIT[e.kind] and not LF.NOTE[e.kind] and e.count > 1) then
                local c = 'x' .. e.count;
                K.text(dl, tx + 6, y + (h - 13) * 0.5, 13, K.fade(C.label, a), c, 'semibold');
                tx = tx + 6 + K.tw(c, 13, 'semibold');
            end
            local fy = y + h * 0.5;
            if (e.rare) then K.glyph(dl, 'star', tx + 10, fy, 12 * 1.45, K.fade(C.orange, a), 1.3); tx = tx + 16; end
            if (e.ex) then
                local cx = tx + 10;
                K.circle(dl, cx, fy, 12 * 0.42, K.fade(C.red, a), false, 1.4);
                K.line(dl, cx - 12 * 0.29, fy + 12 * 0.29, cx + 12 * 0.29, fy - 12 * 0.29, K.fade(C.red, a), 1.4);
            end
            rects[#rects + 1] = { x, y, w, h, e = e };
        end
    end
    return #rects;
end

return LF;
