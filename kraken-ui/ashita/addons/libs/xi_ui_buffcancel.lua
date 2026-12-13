--[[
  xi_ui_buffcancel -- (r17j, Onzozo 8 Dec: "you can cancel a buff by just pressing on it [in the game's status window]. I
  can't do that now with tapping, so I'd like some sort of ability to do that without accidentally doing it. So if
  it's either a double tap or a hold") the game's own buff cancel, the third packet exception (Onzozo's packet rule: what a
  player could do in the normal UI at that moment, no exploits, no bursts).

  THE LAYOUT (offsets from the packet's start, the 4-byte header included, as the treasure page and xi_ui_itempkt):
    0x0F1 Cancel (8 bytes, size 2: byte 1 = 0x04)
      Windower addons/libs/packets/fields.lua outgoing[0x0F1] "Cancel": Buff uint16 @04, _unknown2 uint8 @06,
        _unknown3 uint8 @07.
      host/addons/lua/windower_ffxi.lua ffxi.cancel_buff(id): out(0x0F1, u16(id) .. u16(0)) (our Windower shim, the
        same bytes the "cancel" addon sends). Agree: the effect's id, little-endian, then two zero bytes.
    The server takes it only for an effect the player may cancel (a debuff or a no-cancel effect is ignored there); we
    offer it only on a buff that is not a debuff.

  THE RULES: a double tap on a buff chip arms it; the confirm (iOS's alert, or a third tap within 3 s naming it) sends
  ONE packet. Never a loop or a retry, one in flight (BC.pending), BC.GAP after any packet of ours, never while zoning,
  in an event or knocked out. After the send it watches the effect: still there after BC.WAIT: "did not go through".

    local BC = require('xi_ui_buffcancel')
    BC.can(b) -> true | false, why        (b: a G.my_buffs row { id, name, debuff })
    BC.cancel(b) -> true | false, why      (sends; call only after the confirm)
    BC.packet(id) -> the bytes (a table), for the tests;  BC.tick(now, buffs) -> the result line once, or nil
--]]
local G = require('xi_ui_game');
local BC = { GAP = 0.5, WAIT = 3.0, pending = nil, last_at = nil };

function BC.packet(id)
    id = tonumber(id);
    if (id == nil or id ~= math.floor(id) or id <= 0 or id > 1023) then return nil; end
    return { 0xF1, 0x04, 0x00, 0x00, id % 256, math.floor(id / 256) % 256, 0x00, 0x00 };
end

--[[ BC.send(bytes): the buffs lane of the one sender xi_ui_send (r17k: its S.send is the only outgoing-packet call site). --]]
function BC.send(bytes)
    local id = 0xF1;
    if (type(bytes) ~= 'table' or bytes[1] ~= id or #bytes ~= 8) then return false; end
    return (require('xi_ui_send').send_bytes('buffs', bytes));   -- (r17k) the one sender's buffs lane
end

local function login_status()
    local ok, v = pcall(function () return AshitaCore:GetMemoryManager():GetPlayer():GetLoginStatus(); end);
    return ok and tonumber(v) or nil;
end
local function too_soon(now)
    if (BC.last_at and now - BC.last_at < BC.GAP and now >= BC.last_at) then return true; end
    for _, m in ipairs({ 'xi_ui_itempkt', 'xi_ui_group' }) do
        local ok, L = pcall(require, m);
        local at = ok and type(L) == 'table' and (L.last_at or (type(L.last_packet) == 'table' and L.last_packet.at)) or nil;
        if (type(at) == 'number' and now - at < BC.GAP and now >= at) then return true; end
    end
    return false;
end

function BC.can(b)
    if (type(b) ~= 'table' or BC.packet(b.id) == nil) then return false, 'No effect'; end
    if (b.debuff) then return false, 'The game does not cancel that'; end
    if (login_status() ~= 2) then return false, 'Not while zoning'; end
    local st = G.my_status();
    if (st == 4) then return false, 'Not during an event'; end
    if (st == 2 or st == 3) then return false, 'Not while knocked out'; end
    if (BC.pending) then return false, 'Waiting for the last one to go through'; end
    return true;
end

function BC.cancel(b)
    local okc, why = BC.can(b);
    if (not okc) then return false, why; end
    local now = G.now();
    if (too_soon(now)) then return false, 'A moment: one at a time'; end
    local bytes = BC.packet(b.id);
    BC.last_at = now;
    if (not BC.send(bytes)) then return false, 'did not go through'; end
    BC.pending = { id = b.id, name = b.name or 'The effect', at = now };
    return true;
end

-- the effect gone: done; still there after BC.WAIT: "did not go through" (once; never a retry)
function BC.tick(now, buffs)
    local p = BC.pending;
    if (not p) then return nil; end
    local still = false;
    for _, b in ipairs(buffs or {}) do if (b.id == p.id) then still = true; break; end end
    if (not still) then BC.pending = nil; return p.name .. ' cancelled'; end
    if (now - p.at >= BC.WAIT) then BC.pending = nil; return 'Cancel ' .. p.name .. ' did not go through'; end
    return nil;
end

return BC;
