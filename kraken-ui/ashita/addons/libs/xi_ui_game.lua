--[[
  xi_ui_game -- what Full UI reads from the game (addons/libs/xi_ui_game.lua): the party and the
  alliance, buffs, nearby monsters, the cast bar, the bags, the treasure pool, the player's status,
  key items and mounts; and the read-only parse of action packets (0x028) for "X readies Y".

  Reads only: Ashita's memory and resource managers (XI on Anything's emulation of them), never a
  write, never a packet sent. Every read is guarded (pcall): before login, while zoning or on a
  missing method a read gives nil/0 and the page shows less. Commands go out as plain slash
  commands (G.cmd) and targets by xi.game.set_target_index.

    local G = require('xi_ui_game')
--]]

local G = {};
local TRUST_SID = 16777216;   -- (2^24) a party member's server id at or over it: a trust (an alter ego), not a player

local Tx = require('xi_text');   -- (r17m) every string read from the game: Shift-JIS to UTF-8 at the source
local okskin, skin = pcall(require, 'xi_skin');   -- the game's status and item icons (read only)
if (not okskin) then skin = nil; end

-------------------------------------------------------------------------------- guards

local function mm() return AshitaCore and AshitaCore:GetMemoryManager() or nil; end
local function rm() return AshitaCore and AshitaCore:GetResourceManager() or nil; end

-- obj:method(...) or nil, never an error
local Demo = require('xi_ui_demo');   -- (fullui-video) the names seen, for /fullui demo's stand-ins
local function call(obj, method, ...)
    if (obj == nil) then return nil; end
    local f = obj[method];
    if (type(f) ~= 'function') then return nil; end
    local ok, v = pcall(f, obj, ...);
    if (ok) then
        if (type(v) == 'string') then return Tx.game(v); end   -- (r17m) a name / string from the game: UTF-8 here
        return v;
    end
    return nil;
end
G.call = call;
local function num(v) return tonumber(v) or 0; end

function G.now() if (xi and xi.clock) then return xi.clock(); end return os.clock(); end
function G.time() return os.time(); end

-- a slash command, as typed (Ashita's chat manager)
function G.cmd(s)
    if (AshitaCore == nil) then return; end
    s = Tx.to_game(s);   -- (r17m) Full UI's text is UTF-8; the game reads Shift-JIS
    pcall(function () AshitaCore:GetChatManager():QueueCommand(1, s); end);
end

-------------------------------------------------------------------------------- resources

local strings = {};
function G.res_string(tbl, id)
    if (id == nil or id < 0) then return nil; end
    local k = tbl .. ':' .. id;
    local v = strings[k];
    if (v == nil) then
        v = call(rm(), 'GetString', tbl, id) or false;
        if (type(v) ~= 'string' or v == '') then v = false; end
        strings[k] = v;
    end
    return v or nil;
end

-- (r17r2) job 0 is the game's "NON" (none): no abbreviation (a trust's party data carries no job: Onzozo saw "NON")
-- (hot-heat) by id, kept: no key string built per member per read (the party read 300+ times a frame did)
local job_abbr = {};
function G.job(id)
    id = tonumber(id) or 0;
    if (id <= 0) then return ''; end
    local v = job_abbr[id];
    if (v == nil) then v = G.res_string('jobs.names_abbr', id) or ''; if (v ~= '') then job_abbr[id] = v; end end
    return v;
end
-- (1211d polish, Onzozo: "Status 580") a status effect's name: the host's string table, else the game's own names
-- (xi_buff_names, read from the same table), else nil: the caller hides the label, never "Status N"
local okBN, BN = pcall(require, 'xi_buff_names');
if (not okBN or type(BN) ~= 'table') then BN = nil; end
function G.buff_name(id)
    local n = G.res_string('buffs.names', tonumber(id));
    if (n == nil or n == '(None)') then n = BN and BN.name(id) or nil; end
    return n;
end
function G.zone_name(id) return G.res_string('zones.names', id); end

local items = {};
function G.item(id)
    if (id == nil or id <= 0) then return nil; end
    local it = items[id];
    if (it == nil) then
        it = call(rm(), 'GetItemById', id) or false;
        items[id] = it;
    end
    return it or nil;
end
function G.item_name(id)
    local it = G.item(id);
    if (it and it.Name) then local n = it.Name[1] or it.Name[0]; if (n) then return Tx.game(n); end return 'Item ' .. id; end
    return 'Item ' .. tostring(id);
end
function G.spell_name(id)
    local s = call(rm(), 'GetSpellById', id);
    local n = s and s.Name and (s.Name[1] or s.Name[0]); return n and Tx.game(n) or nil;
end
function G.ability_name(id)
    local a = call(rm(), 'GetAbilityById', id);
    local n = a and a.Name and (a.Name[1] or a.Name[0]); return n and Tx.game(n) or nil;
end

function G.status_icon(id) if (skin and skin.status_icon) then local ok, r = pcall(skin.status_icon, id); if (ok) then return r; end end return nil; end
function G.item_icon(id) if (skin and skin.item_icon) then local ok, r = pcall(skin.item_icon, id); if (ok) then return r; end end return nil; end

-------------------------------------------------------------------------------- party

local function member(party, i)
    if (num(call(party, 'GetMemberIsActive', i)) == 0) then return nil; end
    local name = call(party, 'GetMemberName', i);
    if (name == nil or name == '') then return nil; end
    if (Demo.on) then Demo.see(name, (i == 0) and 'self' or 'party', i); end
    local hpp = num(call(party, 'GetMemberHPPercent', i));
    local mpp = num(call(party, 'GetMemberMPPercent', i));
    return {
        slot = i, name = name,
        job = G.job(num(call(party, 'GetMemberMainJob', i))), lvl = num(call(party, 'GetMemberMainJobLevel', i)),
        sub = G.job(num(call(party, 'GetMemberSubJob', i))), slvl = num(call(party, 'GetMemberSubJobLevel', i)),
        hp = num(call(party, 'GetMemberHP', i)), hpp = hpp / 100,
        mp = num(call(party, 'GetMemberMP', i)), mpp = mpp / 100,
        tp = num(call(party, 'GetMemberTP', i)),
        zone = num(call(party, 'GetMemberZone', i)),
        sid = num(call(party, 'GetMemberServerId', i)), tidx = num(call(party, 'GetMemberTargetIndex', i)),
        trust_job = nil,
    };
end

-- (r17r, Onzozo: "I can't just release an individual trust") a trust of yours: a member of your own party (slots 1-5)
-- whose server id is an NPC's (0x01000000 and up; a player's is under it), as trustsets counts them
function G.is_trust(m)
    if (type(m) ~= 'table') then return false; end
    local slot, sid = tonumber(m.slot) or -1, tonumber(m.sid) or 0;
    return slot >= 1 and slot <= 5 and sid >= TRUST_SID;
end
-- the game's own command for releasing one (the client's command list, ROM/168/25.DAT: /returnfaith, /returntrust)
-- with the name the party list shows (the alter ego's own name: "Shantotto" for Shantotto II); quoted with a space
function G.trust_release_cmd(m)
    local n = tostring(m and m.name or ''):gsub('"', '');
    if (n == '') then return nil; end
    if (n:find(' ', 1, true)) then n = '"' .. n .. '"'; end
    return '/returnfaith ' .. n;
end

-- (hot-heat) one read of the party and the alliance a frame: G.frame_begin() (fullui's d3d_present) to G.frame_end()
-- (the strip drawn) every G.party() / G.alliance() answers the frame's one read (it was read 26 times a frame, ~190 KB
-- of tables a frame in a busy alliance). The game's memory does not change inside a frame; outside one (a packet, a
-- line, a command, a check between frames) every call reads afresh. The answer is shared: read it, never change it.
local memo_on, party_memo, ally_memo, frame_serial = false, nil, nil, 0;
function G.frame_begin() memo_on, party_memo, ally_memo = true, nil, nil; frame_serial = frame_serial + 1; end
function G.frame_end() memo_on, party_memo, ally_memo = false, nil, nil; end
function G.in_frame() return memo_on; end
-- this frame's number while inside one (a per-frame cache's key), nil between frames (read afresh)
function G.frame_id() if (memo_on) then return frame_serial; end return nil; end

-- the own party: up to 6 members, slot 0 first; each m.away when out of the player's zone
function G.party()
    if (party_memo ~= nil) then return party_memo; end
    local party = call(mm(), 'GetParty');
    local out = {};
    if (memo_on) then party_memo = out; end
    if (party == nil) then return out; end
    local me = member(party, 0);
    for i = 0, 5 do
        local m = (i == 0) and me or member(party, i);
        if (m ~= nil) then
            m.away = (me ~= nil and m.zone ~= 0 and me.zone ~= 0 and m.zone ~= me.zone);
            out[#out + 1] = m;
        end
    end
    return out;
end

-- the other two parties of an alliance: { { members }, { members } } (slots 6-11, 12-17)
function G.alliance()
    if (ally_memo ~= nil) then return ally_memo; end
    local party = call(mm(), 'GetParty');
    local out = { {}, {} };
    if (memo_on) then ally_memo = out; end
    if (party == nil) then return out; end
    local zone0 = num(call(party, 'GetMemberZone', 0));
    for i = 6, 17 do
        local m = member(party, i);
        if (m ~= nil) then
            m.away = (m.zone ~= 0 and zone0 ~= 0 and m.zone ~= zone0);
            local p = (i < 12) and out[1] or out[2];
            p[#p + 1] = m;
        end
    end
    return out;
end

-- the <pN>/<aNN> name of a party slot, for /target
function G.slot_token(slot)
    if (slot < 6) then return ('<p%d>'):format(slot); end
    local p = math.floor(slot / 6);
    return ('<a%d%d>'):format(p, slot % 6);
end

-- the current target: index, server id
function G.target()
    local t = call(mm(), 'GetTarget');
    if (t == nil) then return 0, 0; end
    local sub = num(call(t, 'GetIsSubTargetActive'));
    local idx = num(call(t, 'GetTargetIndex', sub > 0 and 1 or 0));
    local sid = num(call(t, 'GetServerId', sub > 0 and 1 or 0));
    return idx, sid;
end

-- (fixes 12-11, furniture) can the player target entity i right now? The game's own test, read from its code (this build's
-- FFXiMain, the routine that picks an entity that has you targeted, 0x10159420, and the one that drops a target, 0x1015ac00):
-- Render.Flags0 0x200 (drawn) and 0x2000 (targetable; the game waives it for players, index 0x400 and up), not Flags4 0x80,
-- not Flags2 0x10, status not 2 / 3 (dead). Mog House furniture, event triggers and hidden helpers lack 0x2000: no chip,
-- no Map or Targets row, no tap. Shared by G.mobs, G.radar (Map, Targets, NPC chips, Search) and G.set_target so they
-- cannot disagree. A build whose flags cannot be read (no getter) keeps the old rule: drawn or unknown.
local function bit_on(v, b) return math.floor(v / b) % 2 == 1; end
function G.targetable(ent, i, status)
    ent = ent or call(mm(), 'GetEntity');
    if (ent == nil or i == nil or i <= 0) then return false; end
    local f0 = call(ent, 'GetRenderFlags0', i);
    if (type(f0) ~= 'number') then return true; end
    if (not bit_on(f0, 0x200)) then return false; end
    if (i < 0x400 and not bit_on(f0, 0x2000)) then return false; end
    local f2, f4 = call(ent, 'GetRenderFlags2', i), call(ent, 'GetRenderFlags4', i);
    if (type(f4) == 'number' and bit_on(f4, 0x80)) then return false; end
    if (type(f2) == 'number' and bit_on(f2, 0x10)) then return false; end
    status = status or num(call(ent, 'GetStatus', i));
    return status ~= 2 and status ~= 3;
end

function G.set_target(index)
    if (index and index > 0 and not G.targetable(nil, index)) then return; end
    if (xi and xi.game and xi.game.set_target_index) then
        pcall(xi.game.set_target_index, index);
    end
end

-------------------------------------------------------------------------------- buffs

local VANA_BASE = 0x3C307D70;
local function buff_seconds(raw)
    if (raw == nil or raw == 0x7FFFFFFF or raw == 0) then return nil; end
    local remain = raw - ((os.time() - VANA_BASE) * 60);
    while (remain < -2147483648) do remain = remain + 0xFFFFFFFF; end
    if (remain < 1) then return nil; end
    return math.ceil(remain / 60);
end
G.buff_seconds = buff_seconds;

-- debuffs among the status ids (for the red tint); a short list of the common ones
local DEBUFF = {};
for _, id in ipairs({ 2, 3, 4, 5, 6, 7, 8, 9, 10, 11, 12, 13, 14, 15, 16, 17, 18, 19, 20, 21, 28, 29, 30, 31, 128, 129, 130, 131,
    132, 133, 134, 135, 136, 137, 138, 139, 140, 141, 142, 144, 145, 146, 147, 148, 149, 156, 167, 168, 174, 175, 177, 186, 189,
    192, 193, 194, 223, 259, 260, 261, 262, 263, 264, 298, 378, 379, 380, 381, 382, 383, 384, 385, 386, 387, 388, 389, 390,
    391, 392, 393, 394, 395, 396, 397, 398, 399, 400, 404, 448, 449, 450, 451, 452, 473, 540, 557, 558, 559, 560, 561, 562,
    563, 564, 565, 566, 567, 572, 576, 597, 630, 631 }) do DEBUFF[id] = true; end
G.DEBUFF = DEBUFF;

-- own buffs and debuffs: { { id, name, secs (nil: no timer), debuff } }, debuffs first
function G.my_buffs()
    local p = call(mm(), 'GetPlayer');
    local out = {};
    if (p == nil) then return out; end
    local ids, timers = call(p, 'GetBuffs'), call(p, 'GetStatusTimers');
    if (type(ids) ~= 'table') then return out; end
    for k = 0, 32 do
        local id = ids[k];
        if (id ~= nil and id ~= 255 and id ~= -1 and id > 0) then
            out[#out + 1] = { id = id, name = G.buff_name(id), secs = buff_seconds(timers and timers[k]), debuff = DEBUFF[id] == true };
        end
    end
    table.sort(out, function (a, b)
        if (a.debuff ~= b.debuff) then return a.debuff; end
        return (a.secs or 1e9) < (b.secs or 1e9);
    end);
    return out;
end

-- the other party members' status icons: [server id] = { ids }
function G.party_buffs()
    local party = call(mm(), 'GetParty');
    local out = {};
    if (party == nil) then return out; end
    for i = 0, 4 do
        local sid = num(call(party, 'GetStatusIconsServerId', i));
        if (sid ~= 0) then
            local icons = call(party, 'GetStatusIcons', i);
            local list = {};
            if (type(icons) == 'table') then
                for k = 0, 32 do
                    local id = icons[k];
                    if (id ~= nil and id ~= 255 and id ~= -1 and id > 0) then list[#list + 1] = id; end
                end
            end
            out[sid] = list;
        end
    end
    return out;
end

-- "1:05", "12m", "2h"
function G.fmt_secs(s)
    if (s == nil) then return ''; end
    if (s >= 3600) then return ('%dh'):format(math.floor(s / 3600)); end
    if (s >= 600) then return ('%dm'):format(math.floor(s / 60)); end
    return ('%d:%02d'):format(math.floor(s / 60), s % 60);
end

-------------------------------------------------------------------------------- monsters

-- nearby attackable monsters, nearest first: { idx, name, dist, hpp, claim = 'none'|'party'|'other', sid, claim_id, status, tgt }
-- (a scan of the 1024 NPC slots, at most twice a second)
local mob_cache, mob_at = {}, -1;
function G.mobs(range)
    local now = G.now();
    if (now - mob_at < 0.5 and mob_at >= 0) then return mob_cache; end
    mob_at = now;
    range = range or 30;
    local ent = call(mm(), 'GetEntity');
    local out = {};
    if (ent == nil) then mob_cache = out; return out; end
    local party = {};
    for _, m in ipairs(G.party()) do party[m.sid] = true; end
    for _, p in ipairs(G.alliance()) do for _, m in ipairs(p) do party[m.sid] = true; end end
    for i = 1, 1023 do
        local flags = num(call(ent, 'GetSpawnFlags', i));
        if (flags % 32 >= 16) then   -- 0x10: a monster
            local hpp = num(call(ent, 'GetHPPercent', i));
            local status = num(call(ent, 'GetStatus', i));
            if (hpp > 0 and G.targetable(ent, i, status)) then
                local d = math.sqrt(math.max(0, num(call(ent, 'GetDistance', i))));
                if (d <= range) then
                    local claim = num(call(ent, 'GetClaimStatus', i));
                    local who = 'none';
                    if (claim ~= 0) then who = party[claim] and 'party' or 'other'; end
                    -- (hotfix tgt) the claimer's server id, the monster's status (1 engaged) and its own target's index:
                    -- the right edge's "fighting you" rule (xi_ui_edge)
                    out[#out + 1] = { idx = i, name = call(ent, 'GetName', i) or '?', dist = d, hpp = hpp / 100, claim = who,
                        sid = num(call(ent, 'GetServerId', i)), claim_id = claim, status = status, tgt = num(call(ent, 'GetTargetedIndex', i)) };
                end
            end
        end
    end
    table.sort(out, function (a, b) return a.dist < b.dist; end);
    G.tag_alike(out);
    while (#out > 16) do table.remove(out); end
    mob_cache = out;
    return out;
end
function G.mobs_invalidate() mob_at = -1; end
-- (fixes 12-11b, Onzozo's three "Belabori...Wasp") monsters of the same name near: a letter each (t.tag 'A', 'B', ...) in
-- the order of their entity index, so one keeps its letter while it stays in range; the target strip, the chip over
-- its head and the target bar all show the same letter
function G.tag_alike(list)
    local by = {};
    for _, t in ipairs(list) do t.tag = nil; by[t.name] = by[t.name] or {}; table.insert(by[t.name], t); end
    for _, g in pairs(by) do
        if (#g > 1) then
            table.sort(g, function (a, b) return a.idx < b.idx; end);
            for k, t in ipairs(g) do t.tag = (k <= 26) and string.char(64 + k) or tostring(k); end
        end
    end
end
function G.tag_of(idx) for _, t in ipairs(mob_cache or {}) do if (t.idx == idx) then return t.tag; end end end

-- (round 11) what is around you, for the Map page: { me = { x, y }, list = { { idx, name, kind = 'mob'|'npc'|'pc'|'party',
-- dx, dy (yalms east and north of you), dist, claim, hpp } } }, within range, nearest first (the entity table's own
-- X and Y: the ground's plane; Z is height). At most four times a second; nil without the game.
local radar_cache, radar_at = nil, -1;
function G.radar(range)
    local now = G.now();
    if (radar_cache and now - radar_at < 0.25) then return radar_cache; end
    radar_at = now;
    range = range or 50;
    local ent = call(mm(), 'GetEntity');
    local party = call(mm(), 'GetParty');
    if (ent == nil or party == nil) then radar_cache = nil; return nil; end
    local me = num(call(party, 'GetMemberTargetIndex', 0));
    if (me <= 0) then radar_cache = nil; return nil; end
    local rx = call(ent, 'GetLocalPositionX', me);
    local mx, my = num(rx), num(call(ent, 'GetLocalPositionY', me));
    local nopos = (type(rx) ~= 'number');   -- (round 12) no positions on this build: the list only, no dots at the middle
    local sids = {};
    for _, m in ipairs(G.party()) do sids[m.sid] = true; end
    local out = {};
    for i = 1, 2303 do
        if (i ~= me) then
            local flags = num(call(ent, 'GetSpawnFlags', i));
            if (flags ~= 0) then
                local visible = G.targetable(ent, i);
                local d = math.sqrt(math.max(0, num(call(ent, 'GetDistance', i))));
                if (visible and d <= range) then
                    local kind = (flags % 32 >= 16) and 'mob' or (flags % 4 >= 2) and 'npc' or (flags % 2 == 1) and 'pc' or nil;
                    if (Demo.on and kind == 'pc') then Demo.see(call(ent, 'GetName', i), 'pc'); end
                    local sid = num(call(ent, 'GetServerId', i));
                    if (kind == 'pc' and sids[sid]) then kind = 'party'; end
                    local hpp = num(call(ent, 'GetHPPercent', i));
                    local st = num(call(ent, 'GetStatus', i));
                    if (kind and not (kind == 'mob' and (hpp <= 0 or st == 2 or st == 3))) then
                        local claim = (kind == 'mob') and num(call(ent, 'GetClaimStatus', i)) or 0;
                        out[#out + 1] = { idx = i, name = call(ent, 'GetName', i) or '?', kind = kind, dist = d, hpp = hpp / 100,
                            dx = num(call(ent, 'GetLocalPositionX', i)) - mx, dy = num(call(ent, 'GetLocalPositionY', i)) - my,
                            claim = (claim == 0) and 'none' or (sids[claim] and 'party' or 'other') };
                    end
                end
            end
        end
    end
    table.sort(out, function (a, b) return a.dist < b.dist; end);
    while (#out > 60) do table.remove(out); end
    radar_cache = { list = out, range = range, nopos = nopos, me_x = mx, me_y = my };   -- (world-windows thread: me_x / me_y place the zone map)
    return radar_cache;
end

-- (fullui-map) who the Map page draws: { me = { idx, x, y, z, yaw }, list = { { id (the entity index), x, y, z, kind =
-- 'party' | 'ally' | 'target', name, slot } } } - the party and the alliance in this zone and in the entity table
-- (a member out of range has no place: not drawn), and the target; nil without a place for the player
function G.map_people()
    local ent = call(mm(), 'GetEntity');
    local party = call(mm(), 'GetParty');
    if (ent == nil or party == nil) then return nil; end
    local me = num(call(party, 'GetMemberTargetIndex', 0));
    if (me <= 0) then return nil; end
    local function pos(i)
        local x, y, z = call(ent, 'GetLocalPositionX', i), call(ent, 'GetLocalPositionY', i), call(ent, 'GetLocalPositionZ', i);
        if (type(x) ~= 'number' or type(y) ~= 'number' or type(z) ~= 'number') then return nil; end
        if (x ~= x or y ~= y or z ~= z) then return nil; end
        return x, y, z;
    end
    local mx, my, mz = pos(me);
    if (mx == nil) then return nil; end
    local yaw = tonumber(call(ent, 'GetLocalPositionYaw', me));
    local out = { me = { idx = me, x = mx, y = my, z = mz, yaw = yaw }, list = {} };
    local zone0 = num(call(party, 'GetMemberZone', 0));
    for i = 1, 17 do
        local tidx = num(call(party, 'GetMemberTargetIndex', i));
        local zone = num(call(party, 'GetMemberZone', i));
        if (tidx > 0 and tidx ~= me and num(call(party, 'GetMemberIsActive', i)) ~= 0 and (zone == 0 or zone == zone0)) then
            local flags = num(call(ent, 'GetSpawnFlags', tidx));
            local x, y, z = pos(tidx);
            if (x and flags ~= 0) then
                out.list[#out.list + 1] = { id = tidx, x = x, y = y, z = z, kind = (i < 6) and 'party' or 'ally', slot = i,
                    name = call(party, 'GetMemberName', i) or '?' };
            end
        end
    end
    local t = G.target();
    if (t and t > 0 and t ~= me and num(call(ent, 'GetSpawnFlags', t)) ~= 0) then
        local x, y, z = pos(t);
        if (x) then out.list[#out.list + 1] = { id = t, x = x, y = y, z = z, kind = 'target', name = call(ent, 'GetName', t) or '?' }; end
    end
    return out;
end

-------------------------------------------------------------------------------- casting

-- own cast bar: fraction 0..1 while a cast runs, else nil
local cb_last, cb_seen = -1, 0;
function G.castbar()
    local cb = call(mm(), 'GetCastBar');
    local pct = num(call(cb, 'GetPercent'));
    local now = G.now();
    if (pct ~= cb_last) then cb_last = pct; cb_seen = now; end
    if (pct > 0 and pct < 1 and now - cb_seen < 0.6) then return pct; end
    return nil;
end

-- bit-packed fields of a packet (LSB first), pos in bits from the packet's start
local function bits(data, pos, n)
    local v, mul = 0, 1;
    for k = 0, n - 1 do
        local p = pos + k;
        local byte = data:byte(1 + math.floor(p / 8)) or 0;
        if (math.floor(byte / (2 ^ (p % 8))) % 2 == 1) then v = v + mul; end
        mul = mul * 2;
    end
    return v;
end
G.bits = bits;

-- the name of an entity by server id (monsters: the index is the id's low 12 bits)
function G.name_by_sid(sid)
    local ent = call(mm(), 'GetEntity');
    if (ent == nil) then return nil; end
    local idx;
    if (xi and xi.game and xi.game.entity_by_server_id) then
        local ok, i = pcall(xi.game.entity_by_server_id, sid);
        if (ok) then idx = i; end
    end
    if (idx == nil) then idx = sid % 4096; end
    if (num(call(ent, 'GetServerId', idx)) ~= sid) then return nil, nil; end
    return call(ent, 'GetName', idx), idx;
end

--[[ Parses an incoming action packet (0x028) far enough for "X begins casting / readies Y" (read only).
     Returns { actor = sid, kind = 'cast'|'ready'|'item'|'ranged'|'done'|'interrupt', id, name } or nil. --]]
function G.parse_action(data)
    if (type(data) ~= 'string' or #data < 32) then return nil; end
    local actor = bits(data, 40, 32);
    local cat = bits(data, 82, 4);
    local param = bits(data, 86, 16);
    local ntargets = bits(data, 72, 10);
    local aparam = (ntargets > 0) and bits(data, 213, 17) or 0;
    local r = { actor = actor, cat = cat, param = param };
    if (cat == 8 or cat == 7 or cat == 9 or cat == 12) then
        if (param == 28787) then r.kind = 'interrupt'; return r; end
        if (param ~= 24931) then return nil; end
        if (cat == 8) then
            r.kind = 'cast'; r.id = aparam; r.name = G.spell_name(aparam) or ('Spell ' .. aparam);
        elseif (cat == 7) then
            r.kind = 'ready'; r.id = aparam;
            if (aparam < 256) then r.name = G.ability_name(aparam); end
            if (r.name == nil) then r.name = G.res_string('monsters.abilities', aparam - 256) or G.res_string('monsters.abilities', aparam); end
            r.name = r.name or ('Ability ' .. aparam);
        elseif (cat == 9) then
            r.kind = 'item'; r.id = aparam; r.name = G.item_name(aparam);
        else
            r.kind = 'ranged'; r.name = 'Ranged attack';
        end
        return r;
    end
    if (cat == 4 or cat == 11 or cat == 3 or cat == 5 or cat == 6 or cat == 2) then r.kind = 'done'; return r; end
    return nil;
end

-------------------------------------------------------------------------------- bags

G.BAGS = {
    { id = 0, name = 'Inventory' }, { id = 5, name = 'Satchel' }, { id = 6, name = 'Sack' }, { id = 7, name = 'Case' },
    { id = 8, name = 'Wardrobe' }, { id = 10, name = 'Wardrobe 2' }, { id = 11, name = 'Wardrobe 3' }, { id = 12, name = 'Wardrobe 4' },
    { id = 13, name = 'Wardrobe 5' }, { id = 14, name = 'Wardrobe 6' }, { id = 15, name = 'Wardrobe 7' }, { id = 16, name = 'Wardrobe 8' },
    { id = 1, name = 'Safe' }, { id = 9, name = 'Safe 2' }, { id = 2, name = 'Storage' }, { id = 4, name = 'Locker' },
    { id = 3, name = 'Temporary' },
};
local EQUIP_BAGS = { [0] = true, [8] = true, [10] = true, [11] = true, [12] = true, [13] = true, [14] = true, [15] = true, [16] = true };
local SLOT_NAMES = { 'main', 'sub', 'range', 'ammo', 'head', 'body', 'hands', 'legs', 'feet', 'neck', 'waist', 'ear1', 'ear2', 'ring1', 'ring2', 'back' };

-- the bags the player has (max > 0): { id, name, count, max }
function G.bags()
    local inv = call(mm(), 'GetInventory');
    local out = {};
    if (inv == nil) then return out; end
    for _, b in ipairs(G.BAGS) do
        local max = num(call(inv, 'GetContainerCountMax', b.id));
        if (max > 0) then
            local count = num(call(inv, 'GetContainerCount', b.id));
            out[#out + 1] = { id = b.id, name = b.name, count = count, max = max - ((b.id == 0) and 1 or 0) };
        end
    end
    return out;
end

function G.gil()
    local inv = call(mm(), 'GetInventory');
    local it = call(inv, 'GetContainerItem', 0, 0);
    return it and num(it.Count) or 0;
end

-- a bag's items: { slot, id, name, count, equipped, kind = 'use'|'gear'|'crystal'|'other', it (resource) }
local bag_cache = {};
-- (actions) drop the bags' half-second cache (the previews' fake game changes the bags between frames)
function G.bags_invalidate() bag_cache = {}; end
function G.bag_items(bag)
    local now = G.now();
    local c = bag_cache[bag];
    if (c ~= nil and now - c.at < 0.5) then return c.list; end
    local inv = call(mm(), 'GetInventory');
    local out = {};
    if (inv ~= nil) then
        local max = num(call(inv, 'GetContainerCountMax', bag));
        for i = (bag == 0) and 1 or 0, max - 1 do
            local it = call(inv, 'GetContainerItem', bag, i);
            local id = it and num(it.Id) or 0;
            if (id > 0 and id ~= 65535) then
                local r = G.item(id);
                local t = r and num(r.Type) or 0;
                local kind = 'other';
                if (t == 4 or t == 5) then kind = 'gear';
                elseif (t == 7) then kind = 'use';
                elseif (t == 1 and r and num(r.Targets) > 0) then kind = 'use';   -- food
                elseif (t == 8) then kind = 'crystal'; end
                local flags = num(it.Flags);
                -- (round 14) the flags the lists show: Rare and Ex from the item's resource (0x8000, 0x4000), Aug from
                -- the item's own extra bytes (its first byte 2 or 3: an augment)
                local rf = r and num(r.Flags) or 0;
                local aug = false;
                pcall(function ()
                    local x = it.Extra;
                    local b0 = (type(x) == 'string') and x:byte(1) or (x ~= nil and tonumber(x[0])) or 0;
                    aug = (b0 == 2 or b0 == 3);
                end);
                -- (r17f1) enchanted gear (a Warp Ring, Dimensional rings, a Warp Cudgel): the resource's CanUse flag (0x0200) or
                -- its charges; used with the game's own /item while worn
                local usable = kind == 'gear' and (math.floor(rf / 0x0200) % 2 == 1 or (r and num(r.MaxCharges) > 0));
                out[#out + 1] = { slot = i, id = id, name = G.item_name(id), count = num(it.Count), equipped = (flags == 5 or flags == 19),
                    kind = kind, it = r, bag = bag, rare = math.floor(rf / 0x8000) % 2 == 1, ex = math.floor(rf / 0x4000) % 2 == 1, aug = aug,
                    usable = usable or nil, status = flags, bazaar = (flags == 25) or nil, ls = (flags == 19) or nil };   -- (actions) the item's own status: 25 in your bazaar, 19 the linkshell worn
            end
        end
    end
    bag_cache[bag] = { at = now, list = out };
    return out;
end

-- (1211d polish) an item's id by its name, for its picture where only the name is kept (a tray slot, the tray editor):
-- what you carry first (the inventory and the wardrobes), then the item resources by name; a miss is asked again after 10 s
local id_by_name = {};
function G.item_id(name)
    if (type(name) ~= 'string' or name == '') then return nil; end
    local k = name:lower();
    local v = id_by_name[k];
    if (v ~= nil and (v.id or G.now() - v.at < 10)) then return v.id; end
    local id = nil;
    local bags = { 0 };
    for b in pairs(EQUIP_BAGS or {}) do if (b ~= 0) then bags[#bags + 1] = b; end end   -- (a set: bag id -> true)
    table.sort(bags);
    for _, b in ipairs(bags) do
        local ok, l = pcall(G.bag_items, b);
        for _, e in ipairs(ok and l or {}) do if (e.name and e.name:lower() == k) then id = e.id; break; end end
        if (id) then break; end
    end
    if (id == nil) then
        local r = call(rm(), 'GetItemByName', name, 0);   -- (Ashita v4: the name, language 0 English)
        id = (type(r) == 'table' or type(r) == 'userdata') and tonumber(r.Id) or nil;
        if (id ~= nil and id <= 0) then id = nil; end
    end
    id_by_name[k] = { id = id, at = G.now() };
    return id;
end

-- the command to use an item, or nil: '/item "Name" <me>' (an enemy-targeted one: <t>)
function G.use_command(e)
    -- (r17f1) worn enchanted gear: the game's own /item (it waits out the equip delay and the recast itself)
    if (e.kind == 'gear' and e.usable and e.equipped) then return ('/item "%s" <me>'):format(e.name); end
    if (e.kind ~= 'use' or (e.bag ~= 0 and e.bag ~= 3)) then return nil; end
    local targets = e.it and num(e.it.Targets) or 1;
    local tok = (math.floor(targets / 32) % 2 == 1) and '<t>' or '<me>';
    return ('/item "%s" %s'):format(e.name, tok);
end

-- (round 10) what is worn in a slot (0 main .. 15 back, G.SLOT_NAMES' order): { id, name, bag, slot } or nil
G.SLOT_NAMES = SLOT_NAMES;
G.EQUIP_BAGS = EQUIP_BAGS;
function G.worn(slot)
    local inv = call(mm(), 'GetInventory');
    if (inv == nil) then return nil; end
    local e = call(inv, 'GetEquippedItem', slot);
    local index = e and num(e.Index) or 0;
    if (index == 0) then return nil; end
    local bag, i = math.floor(index / 256) % 256, index % 256;
    local it = call(inv, 'GetContainerItem', bag, i);
    local id = it and num(it.Id) or 0;
    if (id == 0 or id == 65535) then return nil; end
    return { id = id, name = G.item_name(id), bag = bag, slot = i, it = G.item(id) };
end

-- (round 10) the gear for a slot in the bags one can equip from, that the main job wears at its level:
-- { { id, name, bag, worn } } in the bags' order, each name once
-- (r17o) each with its bag slot (idx) and resource (it); all = true: also what the job or level cannot wear (can =
-- false), after the rest, for the picker to show and say why
function G.gear_for(slot, all)
    local p = call(mm(), 'GetPlayer');
    local job, lvl = num(call(p, 'GetMainJob')), num(call(p, 'GetMainJobLevel'));
    local worn = G.worn(slot);
    local out, seen, no = {}, {}, {};
    for _, b in ipairs(G.BAGS) do
        if (EQUIP_BAGS[b.id]) then
            for _, e in ipairs(G.bag_items(b.id)) do
                local r = e.it;
                local slots = r and num(r.Slots) or 0;
                local jobs = r and num(r.Jobs) or 0;
                local need = r and num(r.Level) or 0;
                local fits = math.floor(slots / (2 ^ slot)) % 2 == 1;
                local can = (job == 0 or jobs == 0 or math.floor(jobs / (2 ^ job)) % 2 == 1) and (lvl == 0 or need <= lvl);
                if (e.kind == 'gear' and fits and can and not seen[e.name]) then
                    seen[e.name] = true;
                    out[#out + 1] = { id = e.id, name = e.name, bag = b.id, bag_name = b.name, level = need,
                        worn = worn ~= nil and worn.bag == b.id and worn.slot == e.slot, idx = e.slot, it = r, can = true };
                elseif (all and e.kind == 'gear' and fits and not can) then
                    no[#no + 1] = { id = e.id, name = e.name, bag = b.id, bag_name = b.name, level = need, worn = false, idx = e.slot, it = r, can = false };
                end
            end
        end
    end
    for _, e in ipairs(no) do if (not seen[e.name]) then seen[e.name] = true; out[#out + 1] = e; end end
    return out, worn;
end

-- the command to equip it, or nil: '/equip slot "Name"'
function G.equip_command(e)
    if (e.kind ~= 'gear' or not EQUIP_BAGS[e.bag]) then return nil; end
    local slots = e.it and num(e.it.Slots) or 0;
    -- (step B) the main job must wear it, at its level (else no Equip, and why)
    local p = call(mm(), 'GetPlayer');
    local job, lvl = num(call(p, 'GetMainJob')), num(call(p, 'GetMainJobLevel'));
    local jobs = e.it and num(e.it.Jobs) or 0;
    if (job > 0 and jobs ~= 0 and math.floor(jobs / (2 ^ job)) % 2 == 0) then return nil, nil, 'Not for ' .. G.job(job); end
    local need = e.it and num(e.it.Level) or 0;
    if (lvl > 0 and need > lvl) then return nil, nil, 'Needs level ' .. need; end
    for b = 0, 15 do
        if (math.floor(slots / (2 ^ b)) % 2 == 1) then
            return ('/equip %s "%s"'):format(SLOT_NAMES[b + 1], e.name), SLOT_NAMES[b + 1];
        end
    end
    return nil;
end

-------------------------------------------------------------------------------- treasure

-- the pool: { { i, id, name, count, lot, win_lot, winner, ttl } }
function G.treasure()
    local inv = call(mm(), 'GetInventory');
    local out = {};
    if (inv == nil) then return out; end
    for i = 0, 9 do
        local t = call(inv, 'GetTreasurePoolItem', i);
        local id = t and num(t.ItemId) or 0;
        if (id > 0 and id ~= 65535) then
            local winner = t.WinningEntityName;
            if (type(winner) == 'string') then winner = winner:match('^[^%z]*'); end
            out[#out + 1] = { i = i, id = id, name = G.item_name(id), count = num(t.Count), lot = num(t.Lot), win_lot = num(t.WinningLot),
                winner = (winner ~= '' and winner) or nil, drop = num(t.DropTime) };
        end
    end
    return out;
end

-------------------------------------------------------------------------------- the player

local NATIONS = { [0] = "San d'Oria", [1] = 'Bastok', [2] = 'Windurst' };
local STATS = { 'STR', 'DEX', 'VIT', 'AGI', 'INT', 'MND', 'CHR' };
G.STATS = STATS;

function G.player()
    local p = call(mm(), 'GetPlayer');
    local party = call(mm(), 'GetParty');
    local s = {};
    s.name = call(party, 'GetMemberName', 0) or '';
    s.job, s.lvl = G.job(num(call(p, 'GetMainJob'))), num(call(p, 'GetMainJobLevel'));
    s.sub, s.slvl = G.job(num(call(p, 'GetSubJob'))), num(call(p, 'GetSubJobLevel'));
    s.hp, s.hpmax = num(call(party, 'GetMemberHP', 0)), num(call(p, 'GetHPMax'));
    s.mp, s.mpmax = num(call(party, 'GetMemberMP', 0)), num(call(p, 'GetMPMax'));
    s.tp = num(call(party, 'GetMemberTP', 0));
    s.zone = G.zone_name(num(call(party, 'GetMemberZone', 0)));
    s.stats = {};
    for i = 1, 7 do
        s.stats[i] = { name = STATS[i], base = num(call(p, 'GetStat', i - 1)), mod = num(call(p, 'GetStatModifier', i - 1)) };
    end
    s.attack, s.defense = num(call(p, 'GetAttack')), num(call(p, 'GetDefense'));
    s.nation, s.rank = NATIONS[num(call(p, 'GetNation'))] or '', num(call(p, 'GetRank'));
    s.exp, s.expnext = num(call(p, 'GetExpCurrent')), num(call(p, 'GetExpNeeded'));
    s.merits, s.limit = num(call(p, 'GetMeritPoints')), num(call(p, 'GetLimitPoints'));
    s.ilvl = num(call(p, 'GetItemLevel'));
    s.jp = num(call(p, 'GetJobPointsSpent', num(call(p, 'GetMainJob'))));
    return s;
end

-- (r17f) the 22 jobs' levels (1 WAR .. 22 RUN; 0 not unlocked) and the main / sub job ids, for the Job Change grid
G.JOBS = { 'WAR', 'MNK', 'WHM', 'BLM', 'RDM', 'THF', 'PLD', 'DRK', 'BST', 'BRD', 'RNG', 'SAM', 'NIN', 'DRG', 'SMN', 'BLU', 'COR', 'PUP', 'DNC', 'SCH', 'GEO', 'RUN' };
G.JOB_NAMES = { 'Warrior', 'Monk', 'White Mage', 'Black Mage', 'Red Mage', 'Thief', 'Paladin', 'Dark Knight', 'Beastmaster', 'Bard', 'Ranger',
    'Samurai', 'Ninja', 'Dragoon', 'Summoner', 'Blue Mage', 'Corsair', 'Puppetmaster', 'Dancer', 'Scholar', 'Geomancer', 'Rune Fencer' };
function G.job_levels()
    local p = call(mm(), 'GetPlayer');
    local out = {};
    for j = 1, 22 do out[j] = num(call(p, 'GetJobLevel', j)); end
    return out, num(call(p, 'GetMainJob')), num(call(p, 'GetSubJob'));
end

-- key items the player has: { { id, name } } (a scan, at most every 10 s)
local ki_cache, ki_at = nil, -100;
function G.key_items()
    local now = G.now();
    if (ki_cache ~= nil and now - ki_at < 10) then return ki_cache; end
    ki_at = now;
    local p = call(mm(), 'GetPlayer');
    local out = {};
    if (p ~= nil) then
        for id = 0, 3999 do
            local has = call(p, 'HasKeyItem', id);
            if (has == true or has == 1) then
                out[#out + 1] = { id = id, name = G.res_string('keyitems.names', id) or ('Key item ' .. id) };
            end
        end
    end
    table.sort(out, function (a, b) return a.name:lower() < b.name:lower(); end);   -- (round 11) as a person reads it, case aside
    ki_cache = out;
    return out;
end

-- mounts the player has, from their key items ("... companion"): { name }
function G.mounts()
    local out, seen = {}, {};
    for _, k in ipairs(G.key_items()) do
        local m = k.name:match('([%a][%a%s\']-)%s+companion$');
        if (m ~= nil and not seen[m]) then
            seen[m] = true;
            out[#out + 1] = { name = m };
        end
    end
    return out;
end

-------------------------------------------------------------------------------- the situation (layout V2)

-- one entity by index: { idx, name, kind = 'mob'|'npc'|'pc'|'party'|'self', dist, hpp, claim, status, sid }
function G.entity(idx)
    if (idx == nil or idx <= 0) then return nil; end
    local ent = call(mm(), 'GetEntity');
    if (ent == nil) then return nil; end
    local name = call(ent, 'GetName', idx);
    if (name == nil or name == '') then return nil; end
    local flags = num(call(ent, 'GetSpawnFlags', idx));
    local sid = num(call(ent, 'GetServerId', idx));
    local kind = (flags % 32 >= 16) and 'mob' or ((flags % 2 == 1) and 'pc' or 'npc');
    if (Demo.on and kind == 'pc') then Demo.see(name, 'pc'); end
    local party = G.party();
    if (kind == 'pc') then
        for _, m in ipairs(party) do
            if (m.sid == sid) then kind = (m.slot == 0) and 'self' or 'party'; end
        end
    end
    local claim = num(call(ent, 'GetClaimStatus', idx));
    local mine = {};
    for _, m in ipairs(party) do mine[m.sid] = true; end
    return { idx = idx, name = name, kind = kind, sid = sid, status = num(call(ent, 'GetStatus', idx)),
        dist = math.sqrt(math.max(0, num(call(ent, 'GetDistance', idx)))), hpp = num(call(ent, 'GetHPPercent', idx)) / 100,
        claim = (claim == 0) and 'none' or (mine[claim] and 'party' or 'other') };
end

-- the player's own status: 0 idle, 1 engaged, 2 / 3 KO, 33 resting...
function G.my_status()
    local p = G.party()[1];
    if (p == nil or p.tidx == 0) then return 0; end
    return num(call(call(mm(), 'GetEntity'), 'GetStatus', p.tidx));
end

-- (actions, K4) the monster you are fighting: the player entity's own target (the game's battle target) while
-- engaged; 0 when idle or not known. Not the cursor: the cursor can sit on a party member while you fight.
function G.battle_target()
    if (G.my_status() ~= 1) then return 0; end
    local p = G.party()[1];
    if (p == nil or (p.tidx or 0) == 0) then return 0; end
    return num(call(call(mm(), 'GetEntity'), 'GetTargetedIndex', p.tidx));
end

-- whether the player leads the party (false when not known)
function G.is_leader()
    local party = call(mm(), 'GetParty');
    local me = G.party()[1];
    if (party == nil or me == nil) then return false; end
    local lead = num(call(party, 'GetAlliancePartyLeaderServerId1'));
    return lead ~= 0 and lead == me.sid;
end

return G;
