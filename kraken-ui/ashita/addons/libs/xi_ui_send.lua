--[[ xi_ui_send.lua (packets lane): THE one place Full UI sends a game packet for an action a player can do right there
with the game's own menus (Onzozo, 2026-12-08: "if we can use packets, let's use them", never for anything cheaty).

(r17k) EVERY packet Full UI sends goes through S.send here: the Items page (0x028 / 0x029 / 0x03A), the buff cancel
(0x0F1) and the treasure pool's Lot / Pass (0x041 / 0x042) are lanes too. tools/fullui_preview/check_no_packets.sh allows
exactly one outgoing-packet call in the whole Full UI tree (the marked one in S.send) and pins S.LANES.

Rules S.send enforces, whatever the caller asks:
  * a lane may send only its own packet ids, each at its exact size (S.LANES): a warp the event packets, the Auction
    House 0x04E with only the three commands the game's own AH window sends for a bid or a sale, merits 0x0BE edit
    mode only, job points 0x0BF and the job point list request 0x0C0;
  * every packet is built here from numbers the caller checked against live state (the callers say which);
  * (r17k) one shared gap: S.GAP (0.5 s) between any two of our packets, whatever the lane. The one exception is a
    warp's own recorded sequence (step to step inside one warp keeps xi_warp's Superwarp pacing, never faster);
  * a lane has a burst limit (S.BURST sends in S.WINDOW seconds: a warp is the 4-5 packets the client itself sends for
    one choice, everything else one packet a tap), so a stuck loop can never flood the server;
  * S.off (cfg 'packets off', `/fullui packets off`) stops every send at once; S.send then returns false, 'off';
  * each send is one line in fullui.log (S.flog) with the lane, the id and the bytes.

Packet layouts, each checked against two references (LandSandBoat src/map/packets/c2s at 2026-12-07, which runs the
real retail client, and atom0s' XiPackets world/client; Windower's packets/fields.lua as a third where it has one):
  0x016 CHARREQ     size 0x08   0x04 ActIndex u16 (our own index), 0x06 pad
  0x05B EVENTEND    size 0x14   0x04 UniqueNo u32 (the NPC's server id), 0x08 EndPara u32 (option | extra << 16),
                                0x0C ActIndex u16 (the NPC's index), 0x0E Mode u16 (1 update pending, 0 end),
                                0x10 EventNum u16 (the zone), 0x12 EventPara u16 (the menu / event id)
  0x114 MAP_MARKERS size 0x04   no body
  0x04E AUC         size 0x3C   0x04 Command u8, 0x05 AucWorkIndex i8, 0x06 Result 0, 0x07 ResultStatus 0,
                                0x08 Param (12 bytes, by command), 0x14 Parcel (40 bytes, zero from the client)
  0x0BE MERITS      size 0x0C   0x04 Kind u8 (3 edit), 0x05 Param1 u8 (1 raise, 0 lower), 0x06 Param2 u16, 0x08 0
  0x0BF JOB_POINTS  size 0x08   0x04 Index u16 (job << 5 | point), 0x06 pad
  0x0C0 JOB_POINTS_MENU size 0x04  no body (the game sends it when its Job Points menu opens; the server answers 0x08D)
  0x10C ROE_START   size 0x08   0x04 ObjectiveId u16, 0x06 padding u16   (12-11e roe2: the RoE window's Set)
  0x10D ROE_REMOVE  size 0x08   0x04 ObjectiveId u16, 0x06 padding u16   (its Remove; LSB c2s/0x10c_roe_start.h,
                                0x10d_roe_remove.h, XiPackets world/client/0x010C, 0x010D)

  S.send(lane, id, body)  body = the bytes after the 4-byte header (a string); true, or false + why
  S.le(v, n)              n little-endian bytes of v
  S.ours()                true while one of our sends is going through the addons' packet_out handlers
  S.release(lane, id, body)  (warps guard) an incoming packet to our own client (S.IN): 0x052 only, to free it
--]]
local S = { off = false, log = {}, burst = {}, last = nil, sending = false };

S.LANES = {
    warp    = { [0x016] = 0x08, [0x05B] = 0x14, [0x114] = 0x04 },
    auction = { [0x04E] = 0x3C },
    merits  = { [0x0BE] = 0x0C, [0x0BF] = 0x08, [0x0C0] = 0x04 },
    items   = { [0x028] = 0x0C, [0x029] = 0x0C, [0x03A] = 0x08 },   -- (r17k) xi_ui_itempkt: drop / move / sort
    buffs   = { [0x0F1] = 0x08 },                                   -- (r17k) xi_ui_buffcancel
    treasure = { [0x041] = 0x08, [0x042] = 0x08 },                  -- (r17k) xi_pg_treasure: Lot / Pass
    roe     = { [0x10C] = 0x08, [0x10D] = 0x08 },                   -- (12-11e roe2) xi_ui_roelive: RoE Set / Remove
};
S.GAP = 0.5;   -- (r17k) the shared minimum gap between any two of our packets
-- 0x04E: the commands the game's AH window sends for a bid (0x0E) and a sale (0x04 ask the fee, 0x0B put it up)
S.AUC_OK = { [0x04] = true, [0x0B] = true, [0x0E] = true };
S.WINDOW = 2.0;
S.BURST = { warp = 6, auction = 1, merits = 1, items = 4, buffs = 4, treasure = 4, roe = 2 };   -- (roe2) roe: one a tap, xi_ui_roelive keeps 1 s   -- (r17k) items, buffs, treasure: the 0.5 s gap is their pace
S.flog = nil;
S.now = function ()   -- (r17k) the same clock as every caller (xi_ui_game's G.now)
    local ok, G = pcall(require, 'xi_ui_game');
    if (ok and type(G) == 'table' and type(G.now) == 'function') then return G.now(); end
    if (xi and xi.clock) then return xi.clock(); end
    return os.clock();
end

function S.le(v, n)
    v = math.floor(tonumber(v) or 0);
    if (v < 0) then v = v + 2 ^ (8 * n); end
    local t = {};
    for i = 1, n do t[i] = string.char(v % 256); v = math.floor(v / 256); end
    return table.concat(t);
end

local function hex(s) return (s:gsub('.', function (c) return string.format('%02X', c:byte()); end)); end
local function note(s) S.log[#S.log + 1] = s; if (#S.log > 40) then table.remove(S.log, 1); end if (S.flog) then pcall(S.flog, s); end end

-- the checks on a packet's contents, by id (a second line of defence: the callers build them right)
local function body_ok(id, body)
    if (id == 0x04E) then
        if (not S.AUC_OK[body:byte(1)]) then return false, 'auction command not allowed'; end
        if (body:byte(3) ~= 0 or body:byte(4) ~= 0) then return false, 'auction result not 0'; end
        local p = body:byte(5) + body:byte(6) * 256 + body:byte(7) * 65536 + body:byte(8) * 16777216;
        if (p < 1 or p > 999999999) then return false, 'auction price out of range'; end
        if (body:sub(17) ~= string.rep('\0', #body - 16)) then return false, 'auction parcel not empty'; end
    elseif (id == 0x0BE) then
        if (body:byte(1) ~= 3 or (body:byte(2) ~= 0 and body:byte(2) ~= 1)) then return false, 'merit kind not edit'; end
    elseif (id == 0x10C or id == 0x10D) then   -- (roe2) ObjectiveId u16 1-4095, the padding zero
        local oid = body:byte(1) + body:byte(2) * 256;
        if (oid < 1 or oid > 4095 or body:byte(3) ~= 0 or body:byte(4) ~= 0) then return false, 'roe objective id out of range'; end
    elseif (id == 0x05B) then
        local mode = body:byte(11) + body:byte(12) * 256;
        if (mode ~= 0 and mode ~= 1) then return false, 'event mode not 0/1'; end
    end
    return true;
end

S.lanes_off = { warp = true };   -- (r17n) a lane switched off: warps unless /fullui warps on (xi_ui_packets.warps_sync)
function S.send(lane, id, body)
    if (S.off) then return false, 'off'; end
    if (S.lanes_off and S.lanes_off[lane]) then note(('send refused: the %s lane is off'):format(tostring(lane))); return false, 'lane off'; end
    local L = S.LANES[lane];
    local size = L and L[id];
    if (size == nil) then note(('send refused: lane %s may not send 0x%03X'):format(tostring(lane), id or -1)); return false, 'not allowed'; end
    body = body or '';
    if (#body + 4 ~= size) then note(('send refused: 0x%03X is %d bytes, not %d'):format(id, #body + 4, size)); return false, 'size'; end
    local ok, why = body_ok(id, body);
    if (not ok) then note('send refused: ' .. why); return false, why; end
    local now = S.now();
    -- (r17k) the shared gap; a warp step after a warp step keeps the warp's own pacing (xi_warp's Superwarp delays)
    if (S.last and S.last.ok and now >= S.last.at and now - S.last.at < S.GAP and not (lane == 'warp' and S.last.lane == 'warp')) then
        note(('send refused: 0x%03X within %.1f s of our last packet'):format(id, S.GAP)); return false, 'too soon';
    end
    local b = S.burst[lane] or {};
    local keep = {};
    for _, t in ipairs(b) do if (now - t < S.WINDOW) then keep[#keep + 1] = t; end end
    if (#keep >= (S.BURST[lane] or 1)) then note(('send refused: %s burst (%d in %.1f s)'):format(lane, #keep, S.WINDOW)); return false, 'burst'; end
    keep[#keep + 1] = now;
    S.burst[lane] = keep;
    local h = id % 512 + (size / 4) * 512;
    local pkt = S.le(h, 2) .. '\0\0' .. body;
    local bytes = {};
    for i = 1, #pkt do bytes[i] = pkt:byte(i); end
    S.sending = true;
    local sent, err = pcall(function () AshitaCore:GetPacketManager():AddOutgoingPacket(id, bytes); end);   -- fullui-packet-ok: xi_ui_send lanes
    S.sending = false;
    S.last = { lane = lane, id = id, at = now, ok = sent };
    note(('send %s 0x%03X %s%s'):format(lane, id, hex(pkt), sent and '' or (' FAILED ' .. tostring(err))));
    if (not sent) then return false, 'inject failed'; end
    return true;
end

function S.ours() return S.sending; end

-- (warps guard) S.release(lane, id, body): an INCOMING packet to our own client, never to the server. Only what
-- Superwarp's reset() injects to give the client back its control after a warp stopped half way (general_release +
-- release(menu)): 0x052 EVENTUCOFF, Mode u32 at 0x04 (LandSandBoat s2c/0x052_eventucoff.h, atom0s XiPackets
-- world/server/0x0052): 0 standard control back, 1 clear "waiting for the server", 2 | event id << 8 cancel that event.
S.IN = {
    warp = { [0x052] = 0x08 },
};
S.IN_BURST = 6;   -- at most this many incoming in S.WINDOW seconds (a release is 3-4)
function S.release(lane, id, body)
    -- (not stopped by S.off: it only frees our own client, nothing reaches the server)
    local L = S.IN[lane];
    local size = L and L[id];
    if (size == nil) then note(('release refused: lane %s may not inject 0x%03X'):format(tostring(lane), id or -1)); return false, 'not allowed'; end
    body = body or '';
    if (#body + 4 ~= size) then note(('release refused: 0x%03X is %d bytes, not %d'):format(id, #body + 4, size)); return false, 'size'; end
    if (id == 0x052 and (body:byte(1) > 2 or (body:byte(1) ~= 2 and body:sub(2) ~= '\0\0\0'))) then note('release refused: 0x052 mode'); return false, 'mode'; end
    local now = S.now();
    local keep = {};
    for _, t in ipairs(S.in_burst or {}) do if (now - t < S.WINDOW) then keep[#keep + 1] = t; end end
    if (#keep >= S.IN_BURST) then note('release refused: burst'); return false, 'burst'; end
    keep[#keep + 1] = now;
    S.in_burst = keep;
    local pkt = S.le(id % 512 + (size / 4) * 512, 2) .. '\0\0' .. body;
    local bytes = {};
    for i = 1, #pkt do bytes[i] = pkt:byte(i); end
    local sent, err = pcall(function () AshitaCore:GetPacketManager():AddIncomingPacket(id, bytes); end);   -- fullui-packet-ok: xi_ui_send release (incoming)
    note(('release %s 0x%03X %s%s'):format(lane, id, hex(pkt), sent and '' or (' FAILED ' .. tostring(err))));
    return sent == true;
end

-- (r17k) S.send_bytes(lane, bytes): for the callers that build the whole packet as a byte table, header included (items,
-- buffs, treasure). The header must be exactly what S.send would write (id, size, sync 0); then the body goes to S.send.
function S.send_bytes(lane, bytes)
    if (type(bytes) ~= 'table' or #bytes < 4) then return false, 'bytes'; end
    local id = bytes[1] + (bytes[2] % 2) * 256;
    local L = S.LANES[lane];
    local size = L and L[id];
    if (size == nil or #bytes ~= size or bytes[2] ~= math.floor(id / 256) + (size / 4) * 2 or bytes[3] ~= 0 or bytes[4] ~= 0) then
        note(('send refused: %s bytes do not match their header'):format(tostring(lane))); return false, 'header';
    end
    local t = {};
    for i = 5, #bytes do t[#t + 1] = string.char(bytes[i]); end
    return S.send(lane, id, table.concat(t));
end

return S;
