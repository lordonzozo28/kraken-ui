--[[ xi_pg_progress_data.lua: what the Progress page (xi_pg_progress.lua) knows, and where each fact is read from.
READ ONLY. Nothing here builds, alters or sends a packet; nothing here opens a window. It reads:

  Key items    (a) host reads that exist: the player's key item bits (AshitaCore player HasKeyItem, through
               xi_ui_game's G.key_items), the name and description (res tables keyitems.names / .descriptions), the
               category number (xi.res.key_item(id).category). Sure of the data; the category NAMES are a best guess.
  Quests       the quest log the server sends the game at every zone-in: packet 0x056, one per port (D.on_packet
               reads it, as xi_ui_econ reads the shop's packets). Current and completed bits per area. If the host
               gives xi.game.quest_log(port) (host ask 2) that is read first. Names and the game's own text ("Client:
               ... Summary: ..."): (r17n) the client's own quest log DATs (xi_pg_progress_dat), the files the game's
               Quests window reads; the host's res tables (host ask 1) first if it ever has them. (12-11d) Where the
               host cannot open those files: the names generated from them (xi_pg_progress_names), no text.
  Missions     the same packet 0x056: port 0xFFFF (current, every storyline), 0xFFFE (Aht Urhgan / Wings current),
               0x00D0 / 0x00D8 (completed bits). Names, the game's "Mission Orders" and its "To begin" text: (r17n) the
               client's own mission log DATs (xi_pg_progress_dat).
  Currencies   the two replies the server sends when the GAME's own Currencies windows open (0x113 page 1, 0x118
               page 2). So page N is known only after the game's window N has been opened once since login.

  HOST ASKS (nothing below needs them to run; each makes a page whole):
    1. res string tables (host/addons/res.c g_tables, read through AshitaCore ResourceManager GetString):
         'quests.<area>'  'quests.<area>.descriptions'     area: D.AREAS[i].key, index = the quest's id in that log
         'missions.<log>' 'missions.<log>.descriptions'    log:  D.LOGS[i].key,  index = the mission's id
    2. xi.game.quest_log(port) -> the 32 data bytes (a string) the client holds for that 0x056 port, or nil:
       so the page is right after an addon reload, before the next zone-in.
    3. xi.game.currencies(page) -> the 0x113 (page 1) / 0x118 (page 2) bytes the client holds, or nil: so Currencies
       fills without the game's window having been opened.

  Offsets are from the packet's start as Ashita hands it over (the 4-byte header included). Every layout marked
  GUESS is from memory of LandSandBoat / Windower's fields and is logged once (D.say) for one live visit to confirm:
  docs/fullui-capture-list.md. --]]
local okG, G = pcall(require, 'xi_ui_game');
if (not okG or type(G) ~= 'table') then G = nil; end

local D = { said = {}, flog = nil };

function D.say(key, msg)
    if (D.said[key]) then return; end
    D.said[key] = true;
    if (type(D.flog) == 'function') then pcall(D.flog, 'progress: ' .. msg);
    elseif (xi and xi.log) then pcall(xi.log, '[fullui float] progress: ' .. msg); end
end

local function u8(d, o) return d:byte(o + 1) or 0; end
local function u16(d, o) return u8(d, o) + u8(d, o + 1) * 256; end
local function u32(d, o) return u16(d, o) + u16(d, o + 2) * 65536; end
local function bit_of(s, n)
    if (type(s) ~= 'string') then return false; end
    local b = s:byte(math.floor(n / 8) + 1);
    if (b == nil) then return false; end
    return math.floor(b / 2 ^ (n % 8)) % 2 == 1;
end
local function hex(s, n)
    local t = {};
    for i = 1, math.min(#s, n or #s) do t[i] = ('%02x'):format(s:byte(i)); end
    return table.concat(t);
end
D.u8, D.u16, D.u32, D.bit = u8, u16, u32, bit_of;

local function res(tbl, id)
    if (D.no_names and tbl ~= 'keyitems.descriptions') then return nil; end   -- (the previews: before the host's name tables)
    return G and G.res_string and G.res_string(tbl, id) or nil;
end
function D.now() return (G and G.now and G.now()) or os.clock(); end

-- (r17n missions) the game's own quest / mission log text (the client's DATs); nil in the previews' "no names" state
local okQ, Q = pcall(require, 'xi_pg_progress_dat');
if (not okQ or type(Q) ~= 'table') then Q = nil; end
D.Q = Q;
local function dat(kind, key)
    if (D.no_names or Q == nil) then return nil; end
    local ok, L = pcall(Q.log, kind, key);
    return ok and L or nil;
end
D.dat = dat;

-------------------------------------------------------------------------------- the 0x056 log

-- GUESS (LandSandBoat's quest_mission_log ports): the current port, the completed port, how many quest bits.
-- (r17n) Checked against the phone (r17m host64.log, the level 75 Beastmaster) and the game's own quest log DATs: the
-- first seven pairs name real quests of that character (Jeuno: Path of the Beastmaster, Wings of Gold, Shattering Stars
-- done; Other Areas: Records of Eminence, Unity Concord). The later areas were one pair off: 0x00E0 / 0x00E8 hold
-- Abyssea's "A Journey Begins" (done) and "The Truth Beckons" (current), so Crystal War is 0x0088 / 0x00C8, Adoulin
-- 0x00F0 / 0x00F8, Coalition 0x0100 / 0x0108 (that server sent no 0x0110 / 0x0118). Crystal War's file has ids 0-127
-- only (the bits past them in 0x0088 are not quests the game's log can show).
D.AREAS = {
    { key = 'sandoria', label = 'San d\'Oria', cur = 0x0050, done = 0x0090 },
    { key = 'bastok', label = 'Bastok', cur = 0x0058, done = 0x0098 },
    { key = 'windurst', label = 'Windurst', cur = 0x0060, done = 0x00A0 },
    { key = 'jeuno', label = 'Jeuno', cur = 0x0068, done = 0x00A8 },
    { key = 'other', label = 'Other Areas', cur = 0x0070, done = 0x00B0 },
    { key = 'outlands', label = 'Outlands', cur = 0x0078, done = 0x00B8 },
    { key = 'ahturhgan', label = 'Aht Urhgan', cur = 0x0080, done = 0x00C0, bits = 128 },   -- (the second half: assaults)
    { key = 'crystalwar', label = 'Crystal War', cur = 0x0088, done = 0x00C8, bits = 128 },
    { key = 'abyssea', label = 'Abyssea', cur = 0x00E0, done = 0x00E8 },
    { key = 'adoulin', label = 'Adoulin', cur = 0x00F0, done = 0x00F8 },
    { key = 'coalition', label = 'Coalition', cur = 0x0100, done = 0x0108 },
};
D.PORT_MISSION_CUR, D.PORT_MISSION_CUR2 = 0xFFFF, 0xFFFE;
D.PORT_MISSION_DONE, D.PORT_MISSION_DONE2 = 0x00D0, 0x00D8;

D.ports = {};   -- [port] = the 32 data bytes
D.zone_at = nil;

-- GUESS: the level-cap chain's ids in the Jeuno log (LandSandBoat's enum), named here so the page answers "is my
-- limit break done" before the host's name tables exist. cap: the level the quest opens.
D.KNOWN = {
    jeuno = {
        [128] = { 'In Defiant Challenge', 55 }, [129] = { 'Atop the Highest Mountains', 60 }, [130] = { 'Whence Blows the Wind', 65 },
        [131] = { 'Riding on the Clouds', 70 }, [132] = { 'Shattering Stars', 75 }, [133] = { 'New Worlds Await', 80 },
        [134] = { 'Expanding Horizons', 85 }, [135] = { 'Beyond the Stars', 90 }, [136] = { 'Dormant Powers Dislodged', 95 },
        [137] = { 'Beyond Infinity', 99 },
    },
};
D.CAP_FIRST, D.CAP_LAST = 128, 137;
-- our own note under a level-cap quest (not the game's text): what a player asks of it
D.CAP_NOTE = {
    [132] = { done = 'Complete. The level 75 cap is open on every job, so your job\'s testimony is no longer needed for it. (Maat can still be fought again on another job for his cap; that fight wants that job\'s testimony.)',
        open = 'Not complete. Maat\'s fight wants your current job\'s testimony (an item in your bags), traded to him at level 66 or more.' },
};

function D.on_packet(dir, id, data)
    if (dir ~= 'in' or type(data) ~= 'string') then return false; end
    if (id == 0x00A) then D.zone_at = D.now(); return true; end
    if (id == 0x056) then
        if (#data < 0x26) then D.say('short56', ('0x056 of %d bytes: not read'):format(#data)); return false; end
        local port = u16(data, 0x24);
        D.ports[port] = data:sub(5, 36);
        D.last56 = D.now();
        D.say('p56_' .. port, ('0x056 port %04x, %d bytes, data %s'):format(port, #data, hex(D.ports[port])));
        return true;
    end
    if (id == 0x113 or id == 0x118) then
        local page = (id == 0x113) and 1 or 2;
        D.cur_raw[page], D.cur_at[page] = data, D.now();
        D.say('cur' .. page, ('0x%03x (Currencies %d), %d bytes: %s'):format(id, page, #data, hex(data, 64)));
        return true;
    end
    return false;
end
function D.handles(dir, id) return dir == 'in' and (id == 0x056 or id == 0x113 or id == 0x118 or id == 0x00A); end

-- the 32 bytes of a port: the host's copy when it gives one (host ask 2), else the last packet seen
local host_at, host_port = {}, {};
function D.port(port)
    if (xi and xi.game and type(xi.game.quest_log) == 'function') then
        local now = D.now();
        if (host_at[port] == nil or now - host_at[port] > 2) then
            host_at[port] = now;
            local ok, s = pcall(xi.game.quest_log, port);
            host_port[port] = (ok and type(s) == 'string' and #s >= 32) and s or nil;
        end
        if (host_port[port]) then return host_port[port]; end
    end
    return D.ports[port];
end

function D.quests_known()
    local any = false;
    for _, a in ipairs(D.AREAS) do if (D.port(a.cur) or D.port(a.done)) then any = true; break; end end
    if (not any) then return false; end
    -- (r17n) never half a log: the page waits for the zone-in's burst to end (or every area's two ports)
    local ports = D.quest_ports();
    local all = true;
    for _, p in ipairs(ports) do if (D.port(p) == nil) then all = false; break; end end
    if (all) then return true; end
    if (D.last56 == nil) then return true; end
    return D.now() - D.last56 > D.SETTLE;
end
-- an area whose two ports the server sent (an area it never sends is left out of the chips once the log is in)
function D.area_read(ai) local a = D.AREAS[ai]; return D.port(a.cur) ~= nil and D.port(a.done) ~= nil; end

local function dat_entry(kind, key, id)
    local L = dat(kind, key);
    local x = L and L.by[id];
    return x, L;
end
function D.quest_name(a, id)
    local n = res('quests.' .. a.key, id);
    if (n) then return n, true; end
    local x = dat_entry('quests', a.key, id);
    if (x and not x.header) then return x.name, true; end
    local k = D.KNOWN[a.key] and D.KNOWN[a.key][id];
    if (k) then return k[1], true; end
    return 'Quest ' .. id, false;
end
function D.quest_desc(a, id)
    local r = res('quests.' .. a.key .. '.descriptions', id);
    if (r) then return r; end
    local x = dat_entry('quests', a.key, id);
    return x and x.desc or nil;
end

-- (r17n missions) the whole log in: every port a page needs read, or the zone-in's burst over (a server that never sends
-- a port - an era server's later areas - must not hold the page in "loading"). ports: a list of port numbers
D.SETTLE = 1.5;
function D.settled(ports)
    local all = true;
    for _, p in ipairs(ports) do if (D.port(p) == nil) then all = false; break; end end
    if (all) then return true; end
    if (D.last56 == nil) then return D.port(ports[1]) ~= nil; end   -- (only the host's copy, after a reload: what it holds is all)
    return D.now() - D.last56 > D.SETTLE;
end
function D.quest_ports()
    local t = {};
    for _, a in ipairs(D.AREAS) do t[#t + 1] = a.cur; t[#t + 1] = a.done; end
    return t;
end

-- 'done' | 'current' | 'none' | nil (that area's log not read yet)
function D.quest_state(ai, id)
    local a = D.AREAS[ai];
    local cur, done = D.port(a.cur), D.port(a.done);
    -- (review) known only with both of the area's logs read: "not started" from half the data was a guess shown as fact
    if (cur == nil or done == nil) then return nil; end
    if (bit_of(done, id)) then return 'done'; end
    if (bit_of(cur, id)) then return 'current'; end
    return 'none';
end

-- the quests of an area: kind 'current' | 'done' -> { { area = ai, id, name, named, state } }, nil while not read
function D.quests(ai, kind)
    local a = D.AREAS[ai];
    local s = D.port((kind == 'done') and a.done or a.cur);
    if (s == nil) then return nil; end
    local done = D.port(a.done);
    if (done == nil) then return nil; end   -- (review) "current" is the current log less the completed one: both, or not known
    local out = {};
    local L = dat('quests', a.key);
    for id = 0, (a.bits or 256) - 1 do
        if (bit_of(s, id) and (kind == 'done' or not bit_of(done, id))) then
            local name, named = D.quest_name(a, id);
            -- (r17n) the game's log has no entry for it: the game's own window cannot show it either; not counted
            if (named or L == nil) then out[#out + 1] = { area = ai, id = id, name = name, named = named, state = kind };
            else D.say('qnoentry_' .. a.key .. id, ('%s quest bit %d set (%s) but the game\'s log has no entry for it: left out'):format(a.key, id, kind)); end
        end
    end
    return out;
end
-- how many, or nil while that area's logs are not read (never a 0 that means "not known")
function D.quest_count(ai, kind) local l = D.quests(ai, kind); return l and #l or nil; end

-- the level-cap chain as rows, whatever the tab: { id, name, cap, state }
function D.caps()
    local ai = 4;
    local out = {};
    for id = D.CAP_FIRST, D.CAP_LAST do
        local k = D.KNOWN.jeuno[id];
        out[#out + 1] = { area = ai, id = id, name = D.quest_name(D.AREAS[ai], id), cap = k[2], state = D.quest_state(ai, id) };
    end
    return out;
end

-------------------------------------------------------------------------------- missions

-- GUESS (LandSandBoat's CQuestMissionLogPacket / Windower's fields, 0xFFFF): eight u32 from 0x04:
--   [0] nation, [1] the nation's mission, [2] Zilart, [3] Promathia, [4] unknown, [5] the add-ons as nibbles
--   (A Crystalline Prophecy, A Moogle Kupo d'Etat, A Shantotto Ascension), [6] Adoulin, [7] Rhapsodies
-- 0xFFFE: [0] Aht Urhgan, [1] Wings of the Goddess. 0x00D0: completed bits, 64 a log: San d'Oria, Bastok, Windurst,
-- Zilart. 0x00D8: Aht Urhgan, Wings. A storyline whose missions run in order has no bits: all before the current one.
-- Phone evidence (r17m host64.log, the level 75 Beastmaster): 0xFFFF 02000000 ffff0000 04000000 00000000 00000000
-- 10000e00 6e000000 8c000000 = Windurst, no nation mission under way, Zilart 4 ("Welcome t'Norg", a real id of the
-- game's Zilart log), Promathia 0, add-ons ACP 0 / AMK 1 / ASA 0, Adoulin 110, Rhapsodies 140 (both real ids);
-- 0x00D0 bytes 16-17 af f5 = Windurst missions 0-3, 5, 7, 8, 10, 12-15 done (rank 6 by the game's ids), Zilart 0 done.
D.LOGS = {
    { key = 'nation', label = 'Nation' },   -- (the label and key become the player's nation's)
    { key = 'zilart', label = 'Rise of the Zilart', word = 2, done = { 0x00D0, 192 } },
    { key = 'promathia', label = 'Chains of Promathia', word = 3, ordered = true },
    { key = 'ahturhgan', label = 'Treasures of Aht Urhgan', port = 0xFFFE, word = 0, done = { 0x00D8, 0 } },
    { key = 'wotg', label = 'Wings of the Goddess', port = 0xFFFE, word = 1, done = { 0x00D8, 64 } },
    { key = 'acp', label = 'A Crystalline Prophecy', word = 5, shift = 0, mask = 16, ordered = true },
    { key = 'amk', label = 'A Moogle Kupo d\'Etat', word = 5, shift = 4, mask = 16, ordered = true },
    { key = 'asa', label = 'A Shantotto Ascension', word = 5, shift = 8, mask = 16, ordered = true },
    { key = 'adoulin', label = 'Seekers of Adoulin', word = 6, ordered = true },
    { key = 'rhapsodies', label = 'Rhapsodies of Vana\'diel', word = 7, ordered = true },
};
D.NATIONS = { [0] = { 'sandoria', 'San d\'Oria' }, [1] = { 'bastok', 'Bastok' }, [2] = { 'windurst', 'Windurst' } };
local NONE = { [0xFFFF] = true, [0xFFFFFFFF] = true };
D.MISSION_PORTS = { D.PORT_MISSION_CUR, D.PORT_MISSION_CUR2, D.PORT_MISSION_DONE, D.PORT_MISSION_DONE2 };

-- (r17n) ready: 0xFFFF read and the burst over (never a storyline from half the log)
function D.missions_known()
    if (D.port(D.PORT_MISSION_CUR) == nil) then return false; end
    return D.settled(D.MISSION_PORTS);
end

local function word(s, i) return u32(s, i * 4); end
function D.mission_name(key, id)
    local n = res('missions.' .. key, id);
    if (n) then return n, true; end
    local x = dat_entry('missions', key, id);
    if (x) then return x.name, true; end
    return 'Mission ' .. id, false;
end
function D.mission_desc(key, id)
    local r = res('missions.' .. key .. '.descriptions', id);
    if (r) then return r; end
    local x = dat_entry('missions', key, id);
    return x and (not x.header) and x.desc or nil;
end

-- every storyline:
--   { key, label, read, raw (the server's number), state, name, named, desc, chapter, begin (the game's "To begin"
--     text), done = { { id, name } }, ndone (nil: not known), last (the last completed's name), rank }
--   state  'current'  a mission of the game's log (name; desc: its "Mission Orders" when the game has them)
--          'none'     no mission under way (0xFFFF: the nation's between two missions; any storyline's, done or not)
--          'begin'    not begun (GUESS, logged): the number is before the storyline's first mission (Promathia 0 with
--                     its first at 101), 1000 (the game's "To begin" entry), or the storyline's own title entry (0)
--          'unknown'  a number the game's log has no entry for (shown by name only in the game's own window)
--          'unread'   that port not sent
function D.missions()
    local cur = D.port(D.PORT_MISSION_CUR);
    if (cur == nil) then return nil; end
    local out = {};
    for _, L in ipairs(D.LOGS) do
        local e = { key = L.key, label = L.label, done = {} };
        local s = (L.port and D.port(L.port)) or (not L.port and cur) or nil;
        local done_port, done_off = L.done and L.done[1], L.done and L.done[2];
        local v;
        if (L.key == 'nation') then
            local nat = word(cur, 0) % 256;
            local N = D.NATIONS[nat];
            if (N) then e.key, e.label = N[1], N[2] .. ' missions'; end
            v = word(cur, 1) % 65536;
            done_port, done_off = D.PORT_MISSION_DONE, nat * 64;
            local p = G and G.call and AshitaCore and G.call(G.call(AshitaCore:GetMemoryManager(), 'GetPlayer'), 'GetRank');
            e.rank = tonumber(p);
            if (e.rank == 0) then e.rank = nil; end
        elseif (s ~= nil) then
            v = word(s, L.word);
            if (L.mask) then v = math.floor(v / 2 ^ L.shift) % L.mask; else v = v % 65536; end
        end
        e.read = (s ~= nil) or L.key == 'nation';
        e.raw = v;
        local log = dat('missions', e.key);
        e.begin = log and log.begin and log.begin.desc or nil;
        e.begin_name = log and log.begin and log.begin.name or nil;   -- (the game's own heading: "To Begin CoP...")
        if (not e.read or v == nil) then e.state = 'unread';
        elseif (NONE[v]) then e.state = 'none';   -- (never "not begun" from it: a storyline done may send it too)
        elseif (v == 1000) then e.state = 'begin';
        else
            local x = log and log.by[v];
            local res_name = res('missions.' .. e.key, v);
            if (res_name) then e.state, e.name, e.named = 'current', res_name, true;
            elseif (x and x.header and x.id == 0 and Q and Q.TITLE0[e.key]) then e.state = 'begin';   -- (the storyline's title, not a mission)
            elseif (x) then e.state, e.name, e.named, e.chapter = 'current', x.name, true, x.header and nil or x.chapter;
                e.header = x.header;
            elseif (log and log.first and v < log.first) then e.state = 'begin';
            elseif (log) then e.state = 'unknown';
            else e.state, e.name, e.named = 'current', 'Mission ' .. v, false; end   -- (no file: the old behaviour, unnamed)
            if (e.state == 'current') then e.current = v; e.desc = D.mission_desc(e.key, v); end
            if (e.state == 'begin') then D.say('m_begin_' .. e.key, ('%s: number %d read as not begun (GUESS: before its first mission %s, or its title entry)'):format(e.key, v, tostring(log and log.first))); end
            if (e.state == 'unknown') then D.say('m_unknown_' .. e.key, ('%s: number %d is not an id of the game\'s log (shown as "in the game\'s log")'):format(e.key, v)); end
        end
        -- completed: the server's bits where it sends them, else (a storyline in order) every mission before the current
        local db = done_port and D.port(done_port);
        if (db) then
            e.ndone = 0;
            for id = 0, 63 do
                if (bit_of(db, done_off + id)) then
                    local n, named = D.mission_name(e.key, id);
                    -- (an id the game's log has no entry for - Zilart's odd placeholders - is not one the game counts)
                    if (named or log == nil) then
                        e.ndone = e.ndone + 1;
                        e.done[#e.done + 1] = { id = id, name = n, named = named };
                        if (named) then e.last = n; end
                    end
                end
            end
        elseif (L.ordered and e.state == 'begin') then
            e.ndone = 0;
        elseif (L.ordered and e.state == 'current' and log) then
            e.ndone = 0;
            for _, x in ipairs(Q.entries(log)) do
                if (x.id < e.current and not x.header) then e.ndone = e.ndone + 1; e.done[#e.done + 1] = { id = x.id, name = x.name, named = true }; e.last = x.name; end
            end
        elseif (L.ordered and e.current) then
            e.before = e.current;   -- (no file: "everything before mission N")
        end
        out[#out + 1] = e;
    end
    return out;
end

-------------------------------------------------------------------------------- key items

-- GUESS: the category numbers of the key item DAT (xi.res.key_item(id).category), in the game's own list order
D.KI_CATS = { [1] = 'Permanent', [2] = 'Temporary', [3] = 'Magical Maps', [4] = 'Mounts', [5] = 'Claim Slips', [6] = 'Active Effects', [7] = 'Voidwatch' };
local ki_info = {};
function D.key_item_info(id)
    local e = ki_info[id];
    if (e) then return e; end
    e = { cat = 0 };
    if (xi and xi.res and type(xi.res.key_item) == 'function') then
        local ok, r = pcall(xi.res.key_item, id);
        if (ok and type(r) == 'table') then e.cat = tonumber(r.category) or 0; end
    end
    e.desc = res('keyitems.descriptions', id);
    ki_info[id] = e;
    return e;
end
function D.ki_cat_name(c)
    if (c == 0) then return 'Other'; end
    return D.KI_CATS[c] or ('Category ' .. c);
end
local function nice(n) local t = n:gsub('^[^%w]+', ''); if (t == '') then t = n; end return (t:gsub('^%l', string.upper)); end

-- { list = { { id, name, cat, desc } } sorted by name, cats = { { cat, label, n } } in number order }
function D.key_items()
    local list, by, cats = {}, {}, {};
    for _, k in ipairs((G and G.key_items and G.key_items()) or {}) do
        local info = D.key_item_info(k.id);
        list[#list + 1] = { id = k.id, name = nice(tostring(k.name)), cat = info.cat, desc = info.desc };
        if (by[info.cat] == nil) then by[info.cat] = { cat = info.cat, label = D.ki_cat_name(info.cat), n = 0, sample = k.name }; cats[#cats + 1] = by[info.cat]; end
        by[info.cat].n = by[info.cat].n + 1;
    end
    table.sort(list, function (a, b) return a.name:lower() < b.name:lower(); end);
    table.sort(cats, function (a, b) return (a.cat == 0 and 1e9 or a.cat) < (b.cat == 0 and 1e9 or b.cat); end);
    if (#cats > 0) then
        local t = {};
        for _, c in ipairs(cats) do t[#t + 1] = ('%d x%d (e.g. %s)'):format(c.cat, c.n, tostring(c.sample)); end
        D.say('kicats', 'key item categories held: ' .. table.concat(t, ', '));
    end
    return { list = list, cats = cats };
end

-------------------------------------------------------------------------------- currencies

D.cur_raw, D.cur_at = {}, {};
-- GUESS (Windower's fields for 0x113 / 0x118, from memory): { label, offset, bytes }, grouped as the game groups them
D.CUR = {
    {
        { 'Conquest', { 'Conquest Points (San d\'Oria)', 0x04, 4 }, { 'Conquest Points (Bastok)', 0x08, 4 }, { 'Conquest Points (Windurst)', 0x0C, 4 },
            { 'Imperial Standing', 0x7C, 4 }, { 'Allied Notes', 0xA4, 4 }, { 'Dominion Notes', 0xB4, 4 } },
        { 'Seals and crests', { 'Beastman\'s Seals', 0x10, 2 }, { 'Kindred\'s Seals', 0x12, 2 }, { 'Kindred\'s Crests', 0x14, 2 },
            { 'High Kindred\'s Crests', 0x16, 2 }, { 'Sacred Kindred\'s Crests', 0x18, 2 }, { 'Ancient Beastcoins', 0x1A, 2 } },
        { 'Fields and grounds', { 'Valor Points', 0x1C, 2 }, { 'Scylds', 0x1E, 2 }, { 'Cruor', 0xAC, 4 }, { 'Resistance Credits', 0xB0, 4 },
            { 'Traverser Stones', 0xC0, 4 }, { 'Voidstones', 0xC4, 4 } },
        { 'Guild points', { 'Fishing', 0x20, 4 }, { 'Woodworking', 0x24, 4 }, { 'Smithing', 0x28, 4 }, { 'Goldsmithing', 0x2C, 4 }, { 'Clothcraft', 0x30, 4 },
            { 'Leathercraft', 0x34, 4 }, { 'Bonecraft', 0x38, 4 }, { 'Alchemy', 0x3C, 4 }, { 'Cooking', 0x40, 4 } },
        { 'Other', { 'Cinders', 0x44, 4 }, { 'Ballista Points', 0x50, 4 }, { 'Fellow Points', 0x54, 4 }, { 'Research Marks', 0x60, 4 },
            { 'Moblin Marbles', 0x68, 4 }, { 'Infamy', 0x6C, 2 }, { 'Prestige', 0x6E, 2 }, { 'Legion Points', 0x70, 4 },
            { 'Sparks of Eminence', 0x74, 4 }, { 'Shining Stars', 0x78, 4 }, { 'Zeni', 0x98, 4 }, { 'Jettons', 0x9C, 4 }, { 'Therion Ichor', 0xA0, 4 },
            { 'Login Points', 0xAA, 2 }, { 'Reclamation Marks', 0xE0, 2 }, { 'Unity Accolades', 0xE4, 4 }, { 'Deeds', 0xF8, 2 } },   -- (roe2) LSB s2c/0x113_currencies_1.h's packed struct, field by field: 0xE0 / 0xE4 / 0xF8 (was 0xDC / 0xE0 / 0xF4)
        { 'Assault points', { 'Leujaoam', 0x80, 4 }, { 'Mamool Ja', 0x84, 4 }, { 'Lebros', 0x88, 4 }, { 'Periqia', 0x8C, 4 }, { 'Ilrusi', 0x90, 4 },
            { 'Nyzul Isle', 0x94, 4 } },
    },
    {
        { 'Adoulin', { 'Bayld', 0x04, 4 }, { 'Kinetic Units', 0x08, 2 }, { 'Coalition Imprimaturs', 0x0A, 1 }, { 'Mystical Canteens', 0x0B, 1 },
            { 'Obsidian Fragments', 0x0C, 4 }, { 'Lebondopt Wings', 0x10, 2 }, { 'Pulchridopt Wings', 0x12, 2 }, { 'Mweya Plasm', 0x14, 4 } },
        { 'Escha and beyond', { 'Escha Beads', 0x4A, 2 }, { 'Escha Silt', 0x4C, 4 }, { 'Potpourri', 0x50, 4 }, { 'Hallmarks', 0x54, 4 },
            { 'Total Hallmarks', 0x58, 4 }, { 'Badges of Gallantry', 0x5C, 4 }, { 'Crafter Points', 0x60, 4 } },
    },
};

-- a page's bytes: the host's copy when it gives one (host ask 3), else the last packet seen; nil: not read yet
function D.currency_raw(page)
    if (xi and xi.game and type(xi.game.currencies) == 'function') then
        local ok, s = pcall(xi.game.currencies, page);
        if (ok and type(s) == 'string' and #s > 8) then return s; end
    end
    return D.cur_raw[page];
end

local function commas(v)
    local s = tostring(math.floor(v));
    local out = s:reverse():gsub('(%d%d%d)', '%1,'):reverse();
    return (out:gsub('^,', ''));
end
D.commas = commas;

-- { { header, rows = { { label, value (number) } } } }, nil while that page is not read. Page 1 leads with gil.
function D.currencies(page)
    local raw = D.currency_raw(page);
    if (raw == nil) then return nil; end
    local out = {};
    if (page == 1 and G and G.gil) then out[1] = { header = 'Carried', rows = { { label = 'Gil', value = G.gil() } } }; end
    for _, grp in ipairs(D.CUR[page]) do
        local sec = { header = grp[1], rows = {} };
        for i = 2, #grp do
            local f = grp[i];
            if (f[2] + f[3] <= #raw) then
                local v = (f[3] == 4) and u32(raw, f[2]) or (f[3] == 2) and u16(raw, f[2]) or u8(raw, f[2]);
                if (f[3] == 4 and v >= 0x80000000) then v = v - 0x100000000; end
                sec.rows[#sec.rows + 1] = { label = f[1], value = v };
            end
        end
        if (#sec.rows > 0) then out[#out + 1] = sec; end
    end
    return out;
end

function D.reset()
    D.ports, D.cur_raw, D.cur_at, D.said = {}, {}, {}, {};
    host_at, host_port, ki_info = {}, {}, {};
    D.last56 = nil;
end

return D;
