--[[
  xi_ui_itempkt -- (r17j-items) the Items page's Drop, Sort and Move as the client's own packets, the second exception
  to "Full UI sends no packets" (Onzozo: convenience actions are fine when each does exactly what a player could do in the
  game's own Items window at that moment, as Windower's Treasury / SellNPC do: no exploits, no duplication, no range or
  speed tricks, no bursts).

  THE LAYOUTS (offsets from the packet's start, the 4-byte header included; the header is { id, size << 1, 0, 0 }: id
  in the low 9 bits, the size in 4-byte words above it, the sync bytes the client fills, exactly as xi_pg_treasure's
  Lot / Pass send it through Ashita's packet manager, the same call):
    0x028 Drop (12 bytes, size 3: byte 1 = 0x06)
      Windower addons/libs/packets/fields.lua outgoing[0x028] "Drop Item": Count uint32 @04, Bag uint8 @08,
        Inventory Index uint8 @09, _junk1 uint16 @0A
      LandSandBoat src/map/packets/c2s/0x028_item_dump.h (base 8f07f3219e82) GP_CLI_COMMAND_ITEM_DUMP: uint32 ItemNum,
        uint8 Category, uint8 ItemIndex (after the 4-byte header: @04, @08, @09). Agree.
    0x029 Move (12 bytes, size 3: byte 1 = 0x06)
      Windower outgoing[0x029] "Move Item": Count uint32 @04, Bag uint8 @08, Target Bag uint8 @09, Current Index uint8
        @0A, Target Index uint8 @0B ("This byte is 0x52 when moving items between bags").
      LandSandBoat 0x029_item_move.h GP_CLI_COMMAND_ITEM_MOVE: uint32 ItemNum, uint8 Category1, uint8 Category2, uint8
        ItemIndex1, uint8 ItemIndex2 (@04, @08, @09, @0A, @0B); its process(): ItemIndex2 < 82 unites with that slot's
        stack, 82 (0x52) or more puts the item in the first free slot. Agree: we send the whole stack and 0x52, the
        client's own "move to another bag".
    0x03A Sort (8 bytes, size 2: byte 1 = 0x04)
      Windower outgoing[0x03A] "Sort Item": Bag uint8 @04, _unknown1 uint8 @05, _unknown2 uint16 @06.
      LandSandBoat 0x03a_item_stack.h GP_CLI_COMMAND_ITEM_STACK: uint32 Category @04 (the bag in its low byte, the
        rest 0). Agree. (LandSandBoat counts a second sort of one bag within 1 s as "lightluggage": IP.SORT_GAP 2 s.)

  THE RULES (every send): one packet per confirmed tap, never a loop or a retry, never more than one in flight
  (IP.pending), IP.GAP (0.5 s) after any packet of ours (these and the treasure page's Lot / Pass), never while zoning,
  in an event, knocked out, or before the inventory has settled (IP.blocked). Checked against live memory right before
  the send (IP.check_*): the slot holds that item with at least that count, not equipped, its lock flag 0 (not in the
  bazaar, not a worn linkshell, not furniture), the bag one the Items window reaches anywhere (the client's Mog House /
  Nomad Moogle access is not read here, so Safe, Storage, Locker and Temporary are never touched), the destination has
  room and takes the item (Wardrobes: gear only). After the send it waits for the slot (Sort: the bag) to change; no
  change in IP.WAIT (3 s): "Drop did not go through" (Sort / Move alike) and nothing else.

    local IP = require('xi_ui_itempkt')
    IP.drop(e) / IP.move(e, dst) / IP.sort(bag)   true | false, why     (e: a G.bag_items row)
    IP.can_drop(e) / IP.can_move(e, dst) / IP.can_sort(bag) / IP.blocked() / IP.dests(e) / IP.tick(now)
    IP.packet(kind, ...)  the bytes (a table), for the tests
--]]
local G = require('xi_ui_game');

local IP = { GAP = 0.5, WAIT = 3, SORT_GAP = 2, SETTLE = 3 };
IP.OFF = { drop = false, move = false, sort = false };   -- an action switched off: greyed with IP.HINT, nothing sent
IP.HINT = 'Open the game\'s main menu, then Items.';
IP.pending = nil;      -- { kind, bag, slot, dst, id, count, name, sig, at }
IP.notice = nil;       -- { text, ok, at }
IP.last_at = nil;      -- our last item packet
IP.sort_at = {};       -- [bag] = the last sort of that bag
IP.sent = 0;           -- packets sent (the tests)

-- the bags the Items window reaches anywhere (no Mog House or Nomad Moogle): Inventory, Satchel, Sack, Case, Wardrobes
IP.REACH = { [0] = true, [5] = true, [6] = true, [7] = true, [8] = true, [10] = true, [11] = true, [12] = true, [13] = true,
    [14] = true, [15] = true, [16] = true };
local WARDROBE = { [8] = true, [10] = true, [11] = true, [12] = true, [13] = true, [14] = true, [15] = true, [16] = true };
local NAMES = {};
for _, b in ipairs(G.BAGS) do NAMES[b.id] = b.name; end
function IP.bag_name(id) return NAMES[id] or 'a bag'; end

local function num(v) return tonumber(v) or 0; end
local function inv()
    local ok, r = pcall(function () return AshitaCore:GetMemoryManager():GetInventory(); end);
    return ok and r or nil;
end
-- the slot as memory holds it now (never the lists' half-second cache)
function IP.slot(bag, slot)
    local i = inv();
    if (i == nil) then return nil; end
    local ok, it = pcall(function () return i:GetContainerItem(bag, slot); end);
    if (not ok or it == nil) then return nil; end
    local okr, r = pcall(function () return { id = num(it.Id), count = num(it.Count), flags = num(it.Flags) }; end);
    return okr and r or nil;
end
local function bag_max(bag)
    local i = inv();
    if (i == nil) then return 0; end
    local ok, m = pcall(function () return i:GetContainerCountMax(bag); end);
    return ok and num(m) or 0;
end
-- worn: the game's equipment table names this bag and slot
function IP.worn(bag, slot)
    local i = inv();
    if (i == nil) then return false; end
    for s = 0, 15 do
        local ok, e = pcall(function () return i:GetEquippedItem(s); end);
        local idx = (ok and e) and num(e.Index) or 0;
        if (idx ~= 0 and math.floor(idx / 256) % 256 == bag and idx % 256 == slot) then return true; end
    end
    return false;
end
-- a bag's contents as one string (Sort's change)
local function bag_sig(bag)
    local t = {};
    for s = (bag == 0) and 1 or 0, bag_max(bag) - 1 do
        local x = IP.slot(bag, s);
        t[#t + 1] = x and (x.id .. 'x' .. x.count) or '?';
    end
    return table.concat(t, ',');
end
local function slot_sig(bag, slot) local x = IP.slot(bag, slot); return x and (x.id .. 'x' .. x.count .. 'f' .. x.flags) or '?'; end

-------------------------------------------------------------------------------- the moment

-- the player's state: the login status (2: in a zone), the zone, the status (4 an event, 2 / 3 knocked out)
local function login_status()
    local ok, v = pcall(function () return AshitaCore:GetMemoryManager():GetPlayer():GetLoginStatus(); end);
    return ok and tonumber(v) or nil;
end
local function zone()
    local ok, v = pcall(function () return AshitaCore:GetMemoryManager():GetParty():GetMemberZone(0); end);
    return ok and num(v) or 0;
end
IP.ready_since = nil;
IP.seen = false;
IP.last_zone = nil;
-- every frame (the page's draw and the d3d_present tick): when the game has been in a zone, with its inventory, for
-- IP.SETTLE seconds; and the sent packet's outcome
function IP.tick(now)
    now = now or G.now();
    local ready = login_status() == 2 and bag_max(0) > 0 and zone() > 0;
    local z = zone();
    if (not ready or (IP.last_zone ~= nil and z ~= IP.last_zone)) then IP.ready_since = nil;
    elseif (IP.ready_since == nil) then
        -- loaded while already in a zone with the inventory there: settled; after a zone-in: wait IP.SETTLE
        IP.ready_since = IP.seen and now or (now - IP.SETTLE);
    end
    IP.seen, IP.last_zone = true, ready and z or nil;
    local p = IP.pending;
    if (p) then
        local sig = (p.kind == 'sort') and bag_sig(p.bag) or slot_sig(p.bag, p.slot);
        if (sig ~= p.sig) then
            IP.pending = nil;
            local t = (p.kind == 'drop') and ('Dropped ' .. p.label) or ((p.kind == 'move') and ('Moved ' .. p.label .. ' to ' .. IP.bag_name(p.dst)) or ('Sorted ' .. IP.bag_name(p.bag)));
            IP.notice = { text = t, ok = true, at = now };
            pcall(G.bags_invalidate);
        elseif (now - p.at > IP.WAIT) then
            IP.pending = nil;
            local w = (p.kind == 'drop') and 'Drop' or ((p.kind == 'move') and 'Move' or 'Sort');
            IP.notice = { text = w .. ' did not go through', ok = false, at = now };
        end
    end
end
-- why nothing may be sent now (nil: it may)
function IP.blocked(now)
    now = now or G.now();
    local ls = login_status();
    if (ls ~= 2) then return 'Not while zoning'; end
    if (bag_max(0) <= 0 or IP.ready_since == nil or now - IP.ready_since < IP.SETTLE) then return 'The inventory is still loading'; end
    local st = G.my_status();
    if (st == 4) then return 'Not during an event'; end
    if (st == 2 or st == 3) then return 'Not while knocked out'; end
    if (IP.pending) then return 'Waiting for the last one to go through'; end
    return nil;
end

-------------------------------------------------------------------------------- the checks (live memory)

local function item_res(id) local ok, r = pcall(G.item, id); return ok and r or nil; end
local function res_flags(id) local r = item_res(id); return r and num(r.Flags) or 0; end
local function is_gear(id) local r = item_res(id); local t = r and num(r.Type) or 0; return t == 4 or t == 5; end
local function stack_size(id) local r = item_res(id); return r and num(r.StackSize) or 1; end
local function room(bag)
    for _, b in ipairs(G.bags()) do if (b.id == bag) then return b.count < b.max; end end
    return false;
end
-- the slot holds e's item, at least e's count, free (lock flag 0, not worn) in a bag the Items window reaches
local function held(e)
    if (type(e) ~= 'table' or type(e.bag) ~= 'number' or type(e.slot) ~= 'number' or type(e.id) ~= 'number') then return false, 'No item'; end
    if (not IP.REACH[e.bag] or bag_max(e.bag) <= 0) then return false, 'Only from Inventory, Satchel, Sack, Case or a Wardrobe here'; end
    if (e.bag == 0 and e.slot == 0) then return false, 'Gil cannot be moved or dropped'; end
    local x = IP.slot(e.bag, e.slot);
    if (x == nil or x.id ~= e.id) then return false, 'The item has moved: look again'; end
    if (x.count < (e.count or 1) or (e.count or 1) < 1) then return false, 'There are fewer than that now'; end
    if (x.flags == 5 or IP.worn(e.bag, e.slot)) then return false, 'Take it off first'; end
    if (x.flags == 25) then return false, 'It is in your bazaar'; end
    if (x.flags == 19) then return false, 'It is your linkshell in use'; end
    if (x.flags ~= 0) then return false, 'The game has it locked now'; end
    return true;
end
function IP.can_drop(e)
    if (IP.OFF.drop) then return false, IP.HINT; end
    local why = IP.blocked();
    if (why) then return false, why; end
    if (type(e) == 'table' and e.bag ~= 0) then return false, 'Drop works from Inventory: move it there first'; end
    local ok, w = held(e);
    if (not ok) then return false, w; end
    if ((e.count or 1) > 99) then return false, 'At most 99 at a time'; end
    -- (stricter than the game: a linkshell or a storage slip carries more than itself; drop those in the game's menu)
    if (math.floor(res_flags(e.id) / 0x0100) % 2 == 1) then return false, 'Drop a linkshell in the game\'s own menu'; end
    if (tostring(e.name or ''):find('^Storage Slip')) then return false, 'Drop a storage slip in the game\'s own menu'; end
    return true;
end
function IP.can_move(e, dst)
    if (IP.OFF.move) then return false, IP.HINT; end
    local why = IP.blocked();
    if (why) then return false, why; end
    local ok, w = held(e);
    if (not ok) then return false, w; end
    if (type(dst) ~= 'number' or dst == e.bag or not IP.REACH[dst] or bag_max(dst) <= 0) then return false, 'Not a bag it can go to here'; end
    if (WARDROBE[dst] and not is_gear(e.id)) then return false, 'A Wardrobe holds gear only'; end
    if (not room(dst)) then return false, IP.bag_name(dst) .. ' is full'; end
    return true;
end
-- the bags e can be moved to now: { { id, name } }
function IP.dests(e)
    local out = {};
    if (type(e) ~= 'table') then return out; end
    for _, b in ipairs(G.BAGS) do
        if (b.id ~= e.bag and IP.can_move(e, b.id)) then out[#out + 1] = { id = b.id, name = b.name }; end
    end
    return out;
end
-- Sort: the game's sort joins part stacks of one item; with none to join it changes nothing, so it is not offered
function IP.can_sort(bag)
    if (IP.OFF.sort) then return false, IP.HINT; end
    local why = IP.blocked();
    if (why) then return false, why; end
    if (not IP.REACH[bag] or bag_max(bag) <= 0) then return false, 'Sort Inventory, Satchel, Sack, Case or a Wardrobe here'; end
    if (IP.sort_at[bag] and G.now() - IP.sort_at[bag] < IP.SORT_GAP) then return false, 'Sorted a moment ago'; end
    local part = {};
    for s = (bag == 0) and 1 or 0, bag_max(bag) - 1 do
        local x = IP.slot(bag, s);
        if (x and x.id > 0 and x.id ~= 65535 and x.flags == 0 and x.count < stack_size(x.id)) then
            if (part[x.id]) then return true; end
            part[x.id] = true;
        end
    end
    return false, 'Nothing to stack';
end

-------------------------------------------------------------------------------- the packets

local function u32(t, v) v = math.floor(v); for k = 0, 3 do t[#t + 1] = math.floor(v / 2 ^ (8 * k)) % 256; end end
-- the bytes, header included (see the layouts above)
function IP.packet(kind, a, b, c, d, e)
    if (kind == 'drop') then   -- a count, b bag, c slot
        local t = { 0x28, 0x06, 0x00, 0x00 };
        u32(t, a); t[9], t[10], t[11], t[12] = b, c, 0x00, 0x00;
        return t;
    elseif (kind == 'move') then   -- a count, b source bag, c destination bag, d source slot, e destination slot (0x52)
        local t = { 0x29, 0x06, 0x00, 0x00 };
        u32(t, a); t[9], t[10], t[11], t[12] = b, c, d, e;
        return t;
    elseif (kind == 'sort') then   -- a bag
        return { 0x3A, 0x04, 0x00, 0x00, a, 0x00, 0x00, 0x00 };
    end
    return nil;
end
--[[ IP.send(kind, bytes): the items lane of the one sender xi_ui_send (r17k: its S.send is the only outgoing-packet
     call site). The id follows the kind and must be the bytes' own. --]]
function IP.send(kind, bytes)
    local id = ({ drop = 0x28, move = 0x29, sort = 0x3A })[kind];
    if (id == nil or type(bytes) ~= 'table' or bytes[1] ~= id) then return false; end
    return (require('xi_ui_send').send_bytes('items', bytes));   -- (r17k) the one sender's items lane
end

-- the 0.5 s after any packet of ours (the treasure page's Lot / Pass: xi_ui_group's last_packet.at)
local function too_soon(now)
    if (IP.last_at and now - IP.last_at < IP.GAP) then return true; end
    local okG, Grp = pcall(require, 'xi_ui_group');
    local lp = okG and type(Grp) == 'table' and Grp.last_packet or nil;
    if (type(lp) == 'table' and type(lp.at) == 'number' and now - lp.at < IP.GAP and now >= lp.at) then return true; end
    return false;
end
local function go(kind, bytes, p)
    local now = G.now();
    if (too_soon(now)) then return false, 'A moment: one at a time'; end
    p.kind, p.at = kind, now;
    p.sig = (kind == 'sort') and bag_sig(p.bag) or slot_sig(p.bag, p.slot);
    IP.last_at = now;
    IP.notice = nil;
    if (not IP.send(kind, bytes)) then return false, 'The game did not take it'; end
    IP.sent = IP.sent + 1;
    IP.pending = p;
    if (kind == 'sort') then IP.sort_at[p.bag] = now; end
    local line = ('[fullui items] %s sent: %s'):format(kind, p.label or IP.bag_name(p.bag));
    if (IP.log) then pcall(IP.log, line); elseif (xi and xi.log) then pcall(xi.log, line); end
    return true;
end
local function label(e) return (e.name or 'the item') .. (((e.count or 1) > 1) and (' x' .. e.count) or ''); end
function IP.drop_question(e) return ('Drop %s?'):format(label(e)); end
-- one confirmed tap: one packet (or none, with why)
function IP.drop(e)
    local ok, why = IP.can_drop(e);
    if (not ok) then return false, why; end
    return go('drop', IP.packet('drop', e.count or 1, e.bag, e.slot), { bag = e.bag, slot = e.slot, id = e.id, count = e.count, label = label(e) });
end
function IP.move(e, dst)
    local ok, why = IP.can_move(e, dst);
    if (not ok) then return false, why; end
    local x = IP.slot(e.bag, e.slot);
    return go('move', IP.packet('move', x.count, e.bag, dst, e.slot, 0x52), { bag = e.bag, slot = e.slot, dst = dst, id = e.id, count = x.count, label = label(e) });
end
function IP.sort(bag)
    local ok, why = IP.can_sort(bag);
    if (not ok) then return false, why; end
    return go('sort', IP.packet('sort', bag), { bag = bag, label = IP.bag_name(bag) });
end
-- what is going on, or what just happened (5 s): text, ok
function IP.status(now)
    now = now or G.now();
    local p = IP.pending;
    if (p) then return ((p.kind == 'drop') and 'Dropping ' or ((p.kind == 'move') and 'Moving ' or 'Sorting ')) .. (p.label or ''), nil; end
    local n = IP.notice;
    if (n and now - n.at < 5) then return n.text, n.ok; end
    return nil;
end

if (ashita and ashita.events and ashita.events.register) then
    pcall(ashita.events.register, 'd3d_present', 'fullui_itempkt_tick', function () pcall(IP.tick); end);
end

return IP;
