--[[ xi_ui_inspect.lua (pg-world): the reads behind the Check and Wide Scan pages, from packets the game RECEIVES anyway
(fullui.lua's packet_in forwards them here; nothing is ever sent from this file). No drawing.

  I.on_packet(id, data, now)   packet_in: 0x0C9 (a check's equipment), 0x0F4 (a Wide Scan entry), 0x0F6 (Wide Scan's start / end)
  I.check                      the last check: { sid, idx, name, gear = { [slot 0-15] = { id, name } }, n, at, last, done } or nil
  I.check_ready(now)           the check, only once it is whole (no half-loaded data): the second part in, or QUIET s of silence
  I.asked / I.ask(now, who)    a /check asked for (the page shows its placeholder until the answer or WAIT s)
  I.scan                       { state = 'idle' | 'scanning' | 'done', list = { entry }, at, began }
  I.scan_rows(kind, now)       the finished scan, nearest first: { idx, name, lvl, kind = 'mob' | 'npc' | 'pc', dist, approx }

Layouts (GUESS: from LandSandBoat's packet writers and atom0s' XiPackets as remembered, not yet seen on the phone):
  in 0x0C9 equip inspect   0x04 server id u32, 0x08 entity index u16, 0x0A kind u8 (3 = equipment; 1 = the general
                           card: linkshell, title - not read), 0x0B count u8, then count entries of 0x1C bytes at 0x0C:
                           +0 item id u16, +2 equipment slot u8 (0 main .. 15 back), +4 the item's extra bytes (24).
                           The server sends the 16 slots as two packets of up to 8 each.
  in 0x0F4 tracking list   0x04 entity index u16, 0x06 level u8, 0x07 kind u8 (GUESS: 0 a player, 1 an NPC, 2 a monster),
                           0x08 x i16, 0x0A z i16 (GUESS: yalms from you when the scan ran), 0x0C name[16]
  in 0x0F6 tracking state  0x04 state u8 (GUESS: 1 the scan began, 2 it ended)
Every parse is bounds-checked and pcall'd by the caller; a value out of range drops the entry, never a wrong row. --]]
local I = {};
I.G = nil;          -- xi_ui_game (entity reads); set by the pages, so the checks can run without the game
I.WAIT = 4;         -- seconds a /check waits for its answer before the page says the game's own window has it
I.QUIET = 0.6;      -- seconds of silence after the first part that make a check whole
I.check = nil;
I.asked = nil;      -- { at, who }
I.scan = { state = 'idle', list = {}, at = 0, began = 0 };

local function u8(s, o) return s:byte(o + 1) or 0; end
local function u16(s, o) return u8(s, o) + u8(s, o + 1) * 256; end
local function u32(s, o) return u16(s, o) + u16(s, o + 2) * 65536; end
local function i16(s, o) local v = u16(s, o); return v >= 32768 and v - 65536 or v; end
local function str(s, o, n) return (s:sub(o + 1, o + n):match('^[^%z]*')) or ''; end
I.u8, I.u16, I.u32, I.i16, I.str = u8, u16, u32, i16, str;

I.SLOTS = { [0] = 'Main', 'Sub', 'Ranged', 'Ammo', 'Head', 'Body', 'Hands', 'Legs', 'Feet', 'Neck', 'Waist',
    'Ear 1', 'Ear 2', 'Ring 1', 'Ring 2', 'Back' };
-- the card's order: as the game's own equipment window, four by four
I.ORDER = { 0, 1, 2, 3, 4, 9, 11, 12, 5, 6, 13, 14, 15, 10, 7, 8 };

local function item_name(id)
    if (I.G and I.G.item_name) then local ok, n = pcall(I.G.item_name, id); if (ok and type(n) == 'string') then return n; end end
    return 'Item ' .. tostring(id);
end
local function entity(idx)
    if (I.G and I.G.entity and idx and idx > 0) then local ok, e = pcall(I.G.entity, idx); if (ok and type(e) == 'table') then return e; end end
    return nil;
end

function I.ask(now, who) I.asked = { at = now or 0, who = who }; end

local function on_check(d, now)
    if (#d < 0x0C or u8(d, 0x0A) ~= 3) then return; end   -- (only the equipment kind)
    local sid, idx, n = u32(d, 4), u16(d, 8), u8(d, 0x0B);
    if (n > 8 or #d < 0x0C + n * 0x1C) then return; end   -- (a length that does not add up: not this layout)
    local c = I.check;
    if (c == nil or c.sid ~= sid or c.done or now - (c.last or 0) > 5) then
        local e = entity(idx);
        c = { sid = sid, idx = idx, name = e and e.name or nil, gear = {}, n = 0, parts = 0, at = now };
        I.check = c;
    end
    for k = 0, n - 1 do
        local o = 0x0C + k * 0x1C;
        local id, slot = u16(d, o), u8(d, o + 2);
        if (id > 0 and id < 65535 and slot <= 15) then
            if (c.gear[slot] == nil) then c.n = c.n + 1; end
            c.gear[slot] = { id = id, name = item_name(id) };
        end
    end
    c.parts, c.last = c.parts + 1, now;
    if (c.parts >= 2) then c.done = true; end
    I.asked = nil;
end

function I.check_ready(now)
    local c = I.check;
    if (c == nil) then return nil; end
    if (not c.done and (now or 0) - (c.last or 0) >= I.QUIET) then c.done = true; end
    return c.done and c or nil;
end

I.KIND = { [0] = 'pc', 'npc', 'mob' };
local function on_scan(d, now)
    if (#d < 0x1C) then return; end
    local S = I.scan;
    if (S.state ~= 'scanning') then S.state, S.list, S.began = 'scanning', {}, now; end   -- (an entry with no start seen: a scan began)
    local idx, lvl, kind = u16(d, 4), u8(d, 6), I.KIND[u8(d, 7)];
    local name = str(d, 0x0C, 16);
    if (idx == 0 or idx > 2303 or kind == nil or name == '' or name:find('[%c]')) then return; end
    S.list[#S.list + 1] = { idx = idx, lvl = lvl, kind = kind, x = i16(d, 8), z = i16(d, 0x0A), name = name };
    S.at = now;
end
local function on_scan_state(d, now)
    local st = u8(d, 4);
    local S = I.scan;
    if (st == 1) then S.state, S.list, S.began, S.at = 'scanning', {}, now, now;
    elseif (st == 2) then S.state, S.at = 'done', now; end
end

function I.on_packet(id, data, now)
    if (type(data) ~= 'string') then return false; end
    now = now or 0;
    if (id == 0x0C9) then on_check(data, now); return true; end
    if (id == 0x0F4) then on_scan(data, now); return true; end
    if (id == 0x0F6) then on_scan_state(data, now); return true; end
    if (id == 0x00A) then I.check, I.asked = nil, nil; I.scan = { state = 'idle', list = {}, at = 0, began = 0 }; return true; end   -- (a zone: all gone)
    return false;
end

-- a scan with no end seen within 3 s of its last entry is whole (the end packet may be missed)
function I.scan_state(now)
    local S = I.scan;
    if (S.state == 'scanning' and #S.list > 0 and (now or 0) - S.at > 3) then S.state = 'done'; end
    return S.state;
end

-- kind: nil (all) | 'mob' | 'other' (people and NPCs)
function I.scan_rows(kind, now)
    if (I.scan_state(now) ~= 'done') then return nil; end
    local out = {};
    for _, e in ipairs(I.scan.list) do
        if (kind == nil or (kind == 'mob') == (e.kind == 'mob')) then
            local live = entity(e.idx);
            local r = { idx = e.idx, name = e.name, lvl = e.lvl, kind = e.kind };
            if (live and live.name == e.name and type(live.dist) == 'number') then r.dist, r.near = live.dist, live.dist <= 50;
            else r.dist, r.approx = math.sqrt(e.x * e.x + e.z * e.z), true; end
            out[#out + 1] = r;
        end
    end
    table.sort(out, function (a, b) if (a.dist ~= b.dist) then return a.dist < b.dist; end return a.name < b.name; end);
    return out;
end

return I;
