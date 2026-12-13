--[[ xi_ui_names.lua (12-11d) one name over one head: the game's own per-entity "no name" bit.

Onzozo: "I'd also like to be able to individually toggle on and off my own name without turning off all of them", and no
game name over a monster or NPC that our chip already names (the ghost name). The game reads, every frame, a bit in the
entity's render flags before it draws that entity's name: Render.Flags2 (entity +0x128) 0x08. Found in this build's
code (2026-12-03): DrawName f_100d0600 skips the entity when f_100846a0 (Flags2 >> 3 & 1) is set, before the /names
check; the name string's predicate f_100978e0 gives an empty name with it set. The server sets it for nameless NPCs
(the 0x00E update, packet byte 0x2B 0x20), so it is the game's own "no nameplate" flag: the model is still drawn and
still targetable (no reader hides the model or blocks a target for it; its one side effect is the game's own target
window leaving out that target's HP gauge, so the target is skipped while the game's target bar is switched on).

Local display only: the bit lives in this client's memory; nothing is sent. The game never recomputes it per frame
(an NPC update packet rewrites it from the server's bit, a zone resets the entity), so it is set again every frame
while wanted, and cleared only where we set it (an entity the server made nameless stays so).

  N.tick(want, ui_on) want = { [idx] = true } (the entities whose game name goes) ; ui_on false: everything put back
  N.ours  { [idx] = true } the entities whose bit we set (and only those are ever cleared)
  N.OFF   true after a safety trip (a write that does not read back, or the model's drawn bit lost): nothing more
          is written this session and a "names:" line says why --]]
local N = {};
N.BIT = 0x08;          -- Render.Flags2: no name over this head
N.ours = {};
N.OFF = false;
-- (12-11e) fullui.log only, never the game's chat: the first time per entity per zone, then a count
N.log = function (s) if (xi and xi.log) then pcall(xi.log, '[fullui] names: ' .. s); end end
N.logged, N.zone, N.reapplied = {}, nil, 0

local function ent()
    local ok, e = pcall(function () return AshitaCore:GetMemoryManager():GetEntity(); end);
    return ok and e or nil;
end
local function has(v, b) return math.floor((tonumber(v) or 0) / b) % 2 == 1; end

local function put(e, idx, on)
    local f2 = tonumber(e:GetRenderFlags2(idx)) or 0;
    local now = has(f2, N.BIT);
    if (now == on) then return true; end
    local v = on and (f2 + N.BIT) or (f2 - N.BIT);
    e:SetRenderFlags2(idx, v);
    local back = tonumber(e:GetRenderFlags2(idx)) or 0;
    if (back ~= v) then
        N.OFF = true; N.log(('safety: Flags2 of %d read back %x, not %x: stopped for this session'):format(idx, back, v));
        return false;
    end
    return true;
end

-- the switch off, Full UI off or a safety trip: every bit we set put back
function N.clear(e)
    e = e or ent();
    for idx in pairs(N.ours) do
        if (e) then pcall(put, e, idx, false); end
        N.ours[idx] = nil;
    end
end

function N.tick(want, ui_on)
    if (N.OFF) then if (next(N.ours)) then N.clear(); end return; end
    local e = ent();
    if (e == nil or type(e.SetRenderFlags2) ~= 'function') then return; end
    if (not ui_on) then N.clear(e); return; end
    local zone = nil;
    pcall(function () zone = tonumber(AshitaCore:GetMemoryManager():GetParty():GetMemberZone(0)); end);
    if (zone ~= N.zone) then
        if (N.zone ~= nil and N.reapplied > 0) then N.log(('zone %s: set again %d time(s) after the game rewrote it'):format(tostring(N.zone), N.reapplied)); end
        N.zone, N.logged, N.reapplied = zone, {}, 0;
    end
    want = want or {};
    for idx in pairs(N.ours) do
        if (not want[idx]) then pcall(put, e, idx, false); N.ours[idx] = nil; end
    end
    for idx in pairs(want) do
        local ok, f0, f2 = pcall(function () return tonumber(e:GetRenderFlags0(idx)) or 0, tonumber(e:GetRenderFlags2(idx)) or 0; end);
        if (ok and has(f0, 0x200)) then            -- (drawn: an entity slot in use)
            if (N.ours[idx] or not has(f2, N.BIT)) then   -- (a server-nameless one is left alone, never ours to clear)
                local fresh = not N.ours[idx];
                local was = has(f2, N.BIT);
                local okp, done = pcall(put, e, idx, true);
                if (okp and done and N.ours[idx] and not was) then N.reapplied = N.reapplied + 1; end   -- (the game rewrote it: set once more)
                if (okp and done) then
                    N.ours[idx] = true;
                    -- the model must still be drawn: if the drawn bit went, stop and put everything back
                    local f0b = tonumber(e:GetRenderFlags0(idx)) or 0;
                    if (not has(f0b, 0x200)) then
                        N.OFF = true; N.log(('safety: entity %d lost its drawn bit after the name bit: stopped, put back'):format(idx));
                        N.clear(e); return;
                    end
                    if (fresh and not N.logged[idx]) then N.logged[idx] = true; N.log(('entity %d: its game name hidden (Flags2 0x08)'):format(idx)); end
                elseif (not okp) then
                    N.OFF = true; N.log('safety: ' .. tostring(done) .. ': stopped, put back'); N.clear(e); return;
                end
            end
        end
    end
end

-- the entities whose game name goes this frame: cfg.my_name == false -> yourself; cfg.chip_names ~= 'game' -> each
-- entity a chip names (chips = Fo.chips_last's entities), except the target while the game's own target bar is on
function N.want(cfg, self_idx, chips, target_idx, game_target_on)
    local w = {};
    if (cfg.my_name == false and self_idx and self_idx > 0) then w[self_idx] = true; end
    if (cfg.chip_names ~= 'game') then
        for _, idx in ipairs(chips or {}) do
            if (idx and idx > 0 and idx ~= self_idx and not (game_target_on and idx == target_idx)) then w[idx] = true; end
        end
    end
    return w;
end

return N;
