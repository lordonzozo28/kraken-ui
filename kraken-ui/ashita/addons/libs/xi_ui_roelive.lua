--[[ xi_ui_roelive.lua (12-11e roe2): Records of Eminence, live. What the server told the game (the packets the host keeps
from login, xi.game.roe / xi.game.currencies: read only), decoded and checked hard; and Set / Remove as the game's own
RoE window sends them, through the one sender (xi_ui_send, lane 'roe').

Layouts (offsets from the packet's start, the 4-byte header included). Source: LandSandBoat src/map/packets (s2c and
c2s, 2026-12, which name atom0s' XiPackets world/server / world/client for each); the 0x113 offsets computed from its
packed struct field by field:
  0x110 UNITY        0x04 Sparks u32:24 (high byte unused), 0x08 Deeds u16, 0x0A Plaudits u16, 0x0C unity shared u8,
                     0x0D unity leader u8. Sent at login and after each Set / Remove.
  0x111 ROE_ACTIVELOG 0x04 records[64], each a u32 { Id :12, Count :20 } (id = v & 0xFFF, progress = v >> 12):
                     records 0-29 the 30 slots (0: empty), 30-62 unused (zero), 63 (0x100) the limited-time objective.
                     0x104 bytes. The server compacts the slots after a removal.
  0x112 ROE_LOG      0x04 Data[128] (1024 completion bits, LSB first), 0x84 Offset u16 (the part, 0-3): objective
                     id = Offset * 1024 + byte * 8 + bit. Four parts at login, one again after a completion.
  0x113 CURRENCIES_1 0x74 Sparks of Eminence i32, 0xE4 Unity Accolades i32 (only when the game's Currencies window
                     opened since login).
  0x10C ROE_START (out) 0x04 ObjectiveId u16, 0x06 padding u16: size 0x08. LSB refuses a timed record, a completed
                     one that is not repeatable, an id past 4095; answers 0x111 + 0x110 when set.
  0x10D ROE_REMOVE (out) 0x04 ObjectiveId u16, 0x06 padding u16: size 0x08. Answered by 0x111 + 0x110.

STRICT checks (a part that fails is not shown: "Not read on this build", the game's window instead; each reason once
to fullui.log, "roe: ..."):
  active     0x111 at least 0x104 bytes; every id in the DAT; progress <= the objective's goal (repeatables too: the
             server resets them at completion); no id twice; records 30-62 all zero (the slot count <= 30); an empty
             slot has no progress
  done       0x112: all four parts seen, each Offset 0-3, no bit for an id the DAT does not have
  sparks     0x110 (else 0x113) <= 99,999;   accolades  0x113 <= 99,999
Never a guessed number: a part not read is nil.

  local RL = require('xi_ui_roelive')
  RL.tick(ctx)             each frame (throttled): reads the host's copies, decodes what changed, floats progress /
                           completion (xi_ui_lootfloat kinds 'roe' / 'roe_done'), resolves a pending Set / Remove
  RL.state()               { active = { {id, progress} } | nil, timed = { id, progress, ends } | nil, done = {[id]=true}
                           | nil, sparks, accolades, parts = { active, done, sparks, accolades = { ok, why } } }
  RL.why_not_set(id) / RL.why_not_remove(id)   nil: allowed now, else the reason (the page greys the button with it)
  RL.set(id, ctx) / RL.remove(id, confirmed, ctx)   true | 'game' (the game's window opened instead) | false, why
  RL.packets_on()          the kill switch: /fullui roe packets off (cfg.roe_packets = false), /fullui packets off, or
                           the lane off: Set / Remove open the game's window (xi_ui_roe, Step 0) instead
--]]
local RL = { last = {}, cur = nil, said = {}, pending = nil, last_send = nil, maybe_done = {}, floats = {} };

RL.SLOTS = 30;
RL.SPARKS_MAX, RL.ACCOLADES_MAX = 99999, 99999;
RL.RATE = 1.0;        -- s between two of our RoE packets (one per confirmed tap)
RL.WAIT = 5.0;        -- s for the server's 0x111 after a Set / Remove
RL.EVERY = 0.25;      -- s between two reads of the host's copies
RL.DONE_WAIT = 5.0;   -- s an objective that left the list waits for its completion bit
RL.flog = function (s) if (xi and xi.log) then pcall(xi.log, '[fullui] roe: ' .. s); end end

local function opt(name) local ok, m = pcall(require, name); if (ok and type(m) == 'table') then return m; end return nil; end
local function now() local G = opt('xi_ui_game'); if (G and G.now) then return G.now(); end return os.clock(); end
RL.now = now;
RL.epoch = function () return os.time(); end   -- (the limited-time block's end; the checks replace it)

-- each reason once a session
function RL.say(key, s) if (RL.said[key]) then return; end RL.said[key] = true; pcall(RL.flog, s); end

local byte = string.byte;
local function u8(s, o) return byte(s, o + 1) or 0; end
local function u16(s, o) return u8(s, o) + u8(s, o + 1) * 256; end
local function u32(s, o) return u16(s, o) + u16(s, o + 2) * 65536; end
RL.u32 = u32;

-------------------------------------------------------------------------------- the DAT

function RL.db()
    local RD = opt('xi_pg_roe_dat');
    if (RD == nil) then return nil; end
    local DB, from = RD.load();
    if (DB and not RL.said_from) then RL.said_from = true; pcall(RL.flog, ('the game\'s RoE data read from the %s%s'):format(
        from == 'file' and 'DATs (55672, 55673)' or (from == 'table' and 'generated table (xi_pg_roe_names)' or tostring(from)),
        RD.why_file and (' (the DATs: ' .. RD.why_file .. ')') or '')); end
    return DB, from;
end

-------------------------------------------------------------------------------- decoding

local function hdr_ok(pk, id) return type(pk) == 'string' and #pk >= 4 and u16(pk, 0) % 512 == id; end

-- 0x111 -> { active = { {id, progress, slot} }, timed = { id, progress } | nil } or nil, why
function RL.decode111(pk, DB)
    if (not hdr_ok(pk, 0x111)) then return nil, 'not a 0x111'; end
    if (#pk < 0x104) then return nil, ('0x111 is %d bytes, not 0x104'):format(#pk); end
    if (DB == nil) then return nil, 'the RoE DAT is not read'; end
    local out, seen = { active = {} }, {};
    local function rec(i)
        local v = u32(pk, 4 + 4 * i);
        return v % 4096, math.floor(v / 4096);
    end
    local function check(id, p, where)
        local r = DB.obj[id];
        if (r == nil) then return ('%s: objective %d is not in the DAT'):format(where, id); end
        local goal = r.nums[2] or 0;
        if (goal > 0 and p > goal) then return ('%s: objective %d progress %d over its goal %d'):format(where, id, p, goal); end
        return nil;
    end
    for i = 0, RL.SLOTS - 1 do
        local id, p = rec(i);
        if (id == 0) then
            if (p ~= 0) then return nil, ('slot %d: empty with progress %d'):format(i + 1, p); end
        else
            local why = check(id, p, 'slot ' .. (i + 1));
            if (why) then return nil, why; end
            if (seen[id]) then return nil, ('objective %d set twice'):format(id); end
            seen[id] = true;
            out.active[#out.active + 1] = { id = id, progress = p, slot = i + 1 };
        end
    end
    for i = RL.SLOTS, 62 do
        if (u32(pk, 4 + 4 * i) ~= 0) then return nil, ('record %d not zero: more than %d slots, or another layout'):format(i + 1, RL.SLOTS); end
    end
    local tid, tp = rec(63);
    if (tid ~= 0) then
        local why = check(tid, tp, 'the limited-time record');
        if (why) then return nil, why; end
        out.timed = { id = tid, progress = tp };
    elseif (tp ~= 0) then return nil, 'the limited-time record: empty with progress';
    end
    return out;
end

-- the 0x112 list (oldest first) -> { [id] = true } or nil, why: the newest of each part, all four needed
function RL.decode112(list, DB)
    if (type(list) ~= 'table' or #list == 0) then return nil, 'no 0x112 since login'; end
    if (DB == nil) then return nil, 'the RoE DAT is not read'; end
    local part = {};
    for _, pk in ipairs(list) do
        if (not hdr_ok(pk, 0x112)) then return nil, 'not a 0x112'; end
        if (#pk < 0x86) then return nil, ('0x112 is %d bytes, not 0x88'):format(#pk); end
        local off = u16(pk, 0x84);
        if (off > 3) then return nil, ('0x112 part %d (0-3 expected)'):format(off); end
        part[off] = pk;
    end
    local have = {};
    for k = 0, 3 do if (part[k] == nil) then have[#have + 1] = k; end end
    if (#have > 0) then return nil, '0x112 parts missing: ' .. table.concat(have, ','); end
    local done = {};
    for k = 0, 3 do
        local pk = part[k];
        for b = 0, 127 do
            local v = u8(pk, 4 + b);
            if (v ~= 0) then
                for bit = 0, 7 do
                    if (math.floor(v / 2 ^ bit) % 2 == 1) then
                        local id = k * 1024 + b * 8 + bit;
                        if (DB.obj[id] == nil) then return nil, ('0x112: objective %d done but not in the DAT'):format(id); end
                        done[id] = true;
                    end
                end
            end
        end
    end
    return done;
end

-- 0x110 -> sparks or nil, why
function RL.decode110(pk)
    if (not hdr_ok(pk, 0x110)) then return nil, 'not a 0x110'; end
    if (#pk < 0x0C) then return nil, ('0x110 is %d bytes'):format(#pk); end
    local s = u32(pk, 4) % 16777216;
    if (s > RL.SPARKS_MAX) then return nil, ('0x110 sparks %d over %d'):format(s, RL.SPARKS_MAX); end
    return s;
end

-- 0x113 -> sparks, accolades (each nil, why when not sane)
function RL.decode113(pk)
    if (not hdr_ok(pk, 0x113)) then return nil, 'not a 0x113', nil, 'not a 0x113'; end
    if (#pk < 0xE8) then return nil, ('0x113 is %d bytes'):format(#pk), nil, ('0x113 is %d bytes'):format(#pk); end
    local s, a = u32(pk, 0x74), u32(pk, 0xE4);
    local sw, aw;
    if (s > RL.SPARKS_MAX) then sw = ('0x113 sparks %d over %d'):format(s, RL.SPARKS_MAX); s = nil; end
    if (a > RL.ACCOLADES_MAX) then aw = ('0x113 accolades %d over %d'):format(a, RL.ACCOLADES_MAX); a = nil; end
    return s, sw, a, aw;
end

-- the limited-time objective changes every 4 hours on the JST clock (LSB roe.cpp: the JST day in 4-hour blocks)
function RL.timed_ends(t) t = t or RL.epoch(); return t - ((t + 9 * 3600) % 14400) + 14400; end

-------------------------------------------------------------------------------- reading the host's copies

local function host(id)
    local g = xi and xi.game;
    if (not (g and type(g.roe) == 'function')) then return nil; end
    local ok, v = pcall(g.roe, id);
    if (ok) then return v; end
    return nil;
end
local function cur1()
    local g = xi and xi.game;
    if (not (g and type(g.currencies) == 'function')) then return nil; end
    local ok, v = pcall(g.currencies, 1);
    return ok and type(v) == 'string' and v or nil;
end

local function part(ok, why) return { ok = ok == true, why = why }; end

-- read everything again (what changed is decoded); -> the new state, the previous one
function RL.read()
    local DB = RL.db();
    local p111, l112, p110, p113 = host(0x111), host(0x112), host(0x110), cur1();
    local key112 = (type(l112) == 'table') and table.concat(l112, '\0|') or '';
    local L = RL.last;
    if (RL.cur and L.p111 == p111 and L.k112 == key112 and L.p110 == p110 and L.p113 == p113 and L.db == DB) then return RL.cur, RL.cur; end
    local prev = RL.cur;
    local s = { parts = {}, at = now() };
    -- active
    if (p111 == nil) then s.parts.active = part(false, 'no 0x111 since login');
    else
        local a, why = RL.decode111(p111, DB);
        if (a) then s.active, s.timed = a.active, a.timed; s.parts.active = part(true);
        else s.parts.active = part(false, why); end
    end
    if (s.timed) then s.timed.ends = RL.timed_ends(); end
    -- done
    local d, dwhy = RL.decode112(l112, DB);
    if (d) then s.done = d; s.parts.done = part(true); else s.parts.done = part(false, dwhy); end
    -- sparks: 0x110 first (login, each Set / Remove), else 0x113
    local sp, sw = nil, 'no 0x110 since login';
    if (p110) then sp, sw = RL.decode110(p110); end
    local s3, s3w, ac, acw = nil, 'the game\'s Currencies window not opened since login', nil, 'the game\'s Currencies window not opened since login';
    if (p113) then s3, s3w, ac, acw = RL.decode113(p113); end
    if (sp == nil and s3 ~= nil) then sp, sw = s3, nil; end
    s.sparks, s.accolades = sp, ac;
    s.parts.sparks = part(sp ~= nil, sp == nil and (sw or s3w) or nil);
    s.parts.accolades = part(ac ~= nil, ac == nil and acw or nil);
    for k, p in pairs(s.parts) do
        if (not p.ok and p.why) then RL.say(k .. ':' .. p.why, ('%s not read: %s (the game\'s window instead)'):format(k, p.why)); end
    end
    if (p111 and p111 ~= L.p111 and not RL.said_hex111) then RL.said_hex111 = true; pcall(RL.flog, ('0x111 first seen, %d bytes, %d set%s'):format(#p111,
        s.active and #s.active or -1, s.timed and (', timed ' .. s.timed.id) or '')); end
    RL.last = { p111 = p111, k112 = key112, p110 = p110, p113 = p113, db = DB, new111 = p111 ~= L.p111 };
    RL.cur = s;
    return s, prev;
end

function RL.state() return RL.cur or (RL.read()); end

-------------------------------------------------------------------------------- floats and the pending Set / Remove

local function toast(text, ttl)
    local T = opt('xi_ui_toast');
    if (T and T.push) then pcall(T.push, { kind = 'info', who = 'Records of Eminence', text = text, ttl = ttl or 4 }); end
end
RL.toast = toast;

local function float(kind, name)
    RL.floats[#RL.floats + 1] = { kind = kind, name = name };
    if (#RL.floats > 40) then table.remove(RL.floats, 1); end
    local F = package.loaded['xi_ui_float'];
    if (F and F.loot_on and not F.loot_on()) then return; end
    local LF = opt('xi_ui_lootfloat');
    if (LF and LF.roe) then pcall(LF.roe, kind, name); end
end

local function name_of(DB, id) local r = DB and DB.obj[id]; return r and r.name or ('Objective ' .. id); end

-- a newer good 0x111 against the one before: progress up -> 'roe'; a repeatable back to 0 -> 'roe_done'; one that left
-- the list without our Remove waits for its completion bit (0x112) -> 'roe_done'
function RL.diff(prev, s, DB)
    if (not (prev and prev.active and s.active)) then return; end
    local pend = RL.pending;
    local old = {};
    for _, a in ipairs(prev.active) do old[a.id] = a.progress; end
    local new = {};
    for _, a in ipairs(s.active) do
        new[a.id] = a.progress;
        local p0 = old[a.id];
        local r = DB.obj[a.id];
        if (p0 and a.progress > p0) then
            float('roe', ('%s %d/%d'):format(name_of(DB, a.id), a.progress, r and r.nums[2] or 0));
        elseif (p0 and a.progress < p0 and r and (r.nums[1] or 0) == 1) then
            float('roe_done', name_of(DB, a.id) .. ' complete');
        end
    end
    for id in pairs(old) do
        if (new[id] == nil and not (pend and pend.kind == 'remove' and pend.id == id)) then RL.maybe_done[id] = s.at; end
    end
    local t0, t1 = prev.timed, s.timed;
    if (t0 and t1 and t0.id == t1.id) then
        local r = DB.obj[t1.id];
        if (t1.progress > t0.progress) then float('roe', ('%s %d/%d'):format(name_of(DB, t1.id), t1.progress, r and r.nums[2] or 0));
        elseif (t1.progress < t0.progress) then float('roe_done', name_of(DB, t1.id) .. ' complete'); end
    elseif (t0 and (t1 == nil or t1.id ~= t0.id)) then
        pcall(RL.flog, ('the limited-time objective %d ended (now %s)'):format(t0.id, t1 and tostring(t1.id) or 'none'));
    end
end

function RL.tick(ctx)
    local t = now();
    if (RL.next_at and t < RL.next_at) then return; end
    RL.next_at = t + RL.EVERY;
    local s, prev = RL.read();
    local DB = RL.db();
    if (s ~= prev and RL.last.new111 and DB) then
        pcall(RL.diff, prev, s, DB);
        local p = RL.pending;
        if (p and s.active) then
            local on = false; for _, a in ipairs(s.active) do if (a.id == p.id) then on = true; end end
            if (p.kind == 'set' and on) then toast('Set: ' .. name_of(DB, p.id)); pcall(RL.flog, 'set ' .. p.id .. ': the server\'s 0x111 has it'); RL.pending = nil;
            elseif (p.kind == 'remove' and not on) then toast('Removed: ' .. name_of(DB, p.id)); pcall(RL.flog, 'remove ' .. p.id .. ': the server\'s 0x111 has it gone'); RL.pending = nil; end
        end
    end
    -- objectives that left the list: their completion bit (a newer 0x112) makes them done
    for id, at in pairs(RL.maybe_done) do
        if (s.done and s.done[id]) then float('roe_done', name_of(DB, id) .. ' complete'); RL.maybe_done[id] = nil;
        elseif (t - at > RL.DONE_WAIT) then RL.maybe_done[id] = nil; pcall(RL.flog, ('objective %d left the list without a completion bit (removed in the game\'s window?)'):format(id)); end
    end
    local p = RL.pending;
    if (p and t - p.at > RL.WAIT) then
        RL.pending = nil;
        toast(('No update from the game in %d s: %s may not have been %s. The game\'s window shows it.'):format(RL.WAIT, name_of(DB, p.id), p.kind == 'set' and 'set' or 'removed'), 6);
        pcall(RL.flog, ('%s %d: no 0x111 within %d s'):format(p.kind, p.id, RL.WAIT));
    end
end

-------------------------------------------------------------------------------- Set / Remove

function RL.packets_on()
    local F = package.loaded['xi_ui_float'];
    if (F and F.cfg and (F.cfg.roe_packets == false or F.cfg.no_packets == true)) then return false, 'RoE packets are off (/fullui roe packets on)'; end
    local S = opt('xi_ui_send');
    if (S == nil) then return false, 'no sender'; end
    if (S.off) then return false, 'packets are off (/fullui packets on)'; end
    if (S.lanes_off and S.lanes_off.roe) then return false, 'the RoE lane is off'; end
    return true;
end

local function is_active(s, id) for _, a in ipairs(s.active or {}) do if (a.id == id) then return a; end end return nil; end

-- nil: Set is allowed by the live state, else why not (the game's own rules as its data and LSB's handler say)
function RL.why_not_set(id)
    local s, DB = RL.state(), RL.db();
    if (DB == nil or not s.parts.active.ok or not s.parts.done.ok) then return 'Not read'; end
    local r = DB.obj[id];
    if (r == nil) then return 'Not in the game\'s list'; end
    if (s.timed and s.timed.id == id) then return 'Limited time: the game sets it'; end
    if (is_active(s, id)) then return 'Set already'; end
    if (s.done[id] and (r.nums[1] or 0) == 0) then return 'Done'; end
    if (#s.active >= RL.SLOTS) then return 'All 30 slots in use'; end
    for _, p in ipairs(r.pre or {}) do
        if (not s.done[p]) then return 'First: ' .. name_of(DB, p); end
    end
    return nil;
end

function RL.why_not_remove(id)
    local s = RL.state();
    if (not s.parts.active.ok) then return 'Not read'; end
    if (not is_active(s, id)) then return 'Not set'; end
    return nil;
end

local function busy()
    local t = now();
    if (RL.pending) then return 'Waiting for the game'; end
    if (RL.last_send and t - RL.last_send < RL.RATE) then return 'Too soon'; end
    return nil;
end
RL.busy = busy;

-- the game's own window (Step 0) in place of a packet
local function game(ctx, why)
    RL.say('game:' .. tostring(why), 'Set / Remove through the game\'s window: ' .. tostring(why));
    local R = opt('xi_ui_roe');
    if (R and R.open) then pcall(R.open, ctx); end
    return 'game';
end
RL.game = game;

local function send(kind, id, ctx)
    local on, why = RL.packets_on();
    if (not on) then return game(ctx, why); end
    local S = opt('xi_ui_send');
    local S_ = S;
    local body = S_.le(id, 2) .. '\0\0';
    local ok, w = S_.send('roe', kind == 'set' and 0x10C or 0x10D, body);
    if (not ok) then
        if (w == 'off' or w == 'lane off') then return game(ctx, w); end
        RL.say('refused:' .. tostring(w), kind .. ' refused by the sender: ' .. tostring(w));
        return false, w;
    end
    RL.last_send = now();
    RL.pending = { kind = kind, id = id, at = RL.last_send };
    pcall(RL.flog, ('%s %d sent (0x%03X), waiting for 0x111'):format(kind, id, kind == 'set' and 0x10C or 0x10D));
    return true;
end

function RL.set(id, ctx)
    id = tonumber(id);
    if (id == nil or id < 1 or id > 4095) then return false, 'id'; end
    local why = RL.why_not_set(id) or busy();
    if (why) then RL.say('set:' .. why, ('set %d refused: %s'):format(id, why)); return false, why; end
    return send('set', id, ctx);
end

-- confirmed: only the confirm card's Remove passes true
function RL.remove(id, confirmed, ctx)
    id = tonumber(id);
    if (confirmed ~= true) then return false, 'confirm'; end
    if (id == nil or id < 1 or id > 4095) then return false, 'id'; end
    local why = RL.why_not_remove(id) or busy();
    if (why) then RL.say('remove:' .. why, ('remove %d refused: %s'):format(id, why)); return false, why; end
    return send('remove', id, ctx);
end

-- the Menu: our page while its objectives are read, else the game's window
function RL.page_ok()
    local F = package.loaded['xi_ui_float'];
    if (F and F.cfg and F.cfg.roe_page == 'game') then return false, 'Customize: the game\'s window'; end
    if (RL.db() == nil) then return false, 'the RoE DAT is not read'; end
    local s = RL.state();
    if (not s.parts.active.ok) then return false, s.parts.active.why; end
    return true;
end

function RL.reset()
    RL.last, RL.cur, RL.said, RL.pending, RL.last_send, RL.maybe_done, RL.floats = {}, nil, {}, nil, nil, {}, {};
    RL.next_at, RL.said_from, RL.said_hex111 = nil, nil, nil;
end

return RL;
