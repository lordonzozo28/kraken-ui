-- roe_packets.lua (12-11e roe2): synthetic Records of Eminence packets in the documented layouts (xi_ui_roelive's
-- header: LandSandBoat s2c 0x110 / 0x111 / 0x112 / 0x113), whole with the 4-byte header, for the checks and the
-- previews. Nothing here is the game's: the states are made up, the layout is the documented one.
--   P.p111(active = { {id, progress} }, timed = {id, progress} | nil)   P.p112(done = {[id]=true}) -> 4 packets
--   P.p110(sparks)   P.p113(sparks, accolades)   P.host(st) -> xi.game.roe / currencies stand-ins for a state
local P = {};
local function le(v, n) local t = {}; for i = 1, n do t[i] = string.char(v % 256); v = math.floor(v / 256); end return table.concat(t); end
P.le = le;
local function hdr(id, size) return le(id + (size / 4) * 512, 2) .. '\0\0'; end
local function put(s, o, b) return s:sub(1, o) .. b .. s:sub(o + #b + 1); end
P.put = put;

function P.p111(active, timed)
    local s = hdr(0x111, 0x104) .. string.rep('\0', 0x100);
    for i, a in ipairs(active or {}) do s = put(s, 4 + 4 * (i - 1), le(a[1] + a[2] * 4096, 4)); end
    if (timed) then s = put(s, 4 + 4 * 63, le(timed[1] + timed[2] * 4096, 4)); end
    return s;
end

function P.p112(done)
    local out = {};
    for k = 0, 3 do
        local bytes = {};
        for b = 1, 128 do bytes[b] = 0; end
        for id in pairs(done or {}) do
            if (math.floor(id / 1024) == k) then
                local r = id % 1024;
                local b = math.floor(r / 8) + 1;
                bytes[b] = bytes[b] + 2 ^ (r % 8);
            end
        end
        local t = {};
        for b = 1, 128 do t[b] = string.char(bytes[b]); end
        out[#out + 1] = hdr(0x112, 0x88) .. table.concat(t) .. le(k, 2) .. '\0\0';
    end
    return out;
end

function P.p110(sparks) return hdr(0x110, 0x14) .. le(sparks, 4) .. le(12, 2) .. le(0, 2) .. '\1\2' .. string.rep('\255', 6); end

function P.p113(sparks, accolades)
    local s = hdr(0x113, 0x100) .. string.rep('\0', 0xFC);
    if (sparks) then s = put(s, 0x74, le(sparks, 4)); end
    if (accolades) then s = put(s, 0xE4, le(accolades, 4)); end
    return s;
end

-- a state -> the host's two accessors: st = { active, timed, done, sparks, accolades, no113, p111 (raw override) }
function P.host(st)
    local p111 = st.p111 or (st.active and P.p111(st.active, st.timed)) or nil;
    local l112 = st.l112 or (st.done and P.p112(st.done)) or {};
    local p110 = st.sparks and P.p110(st.sparks) or nil;
    local p113 = (not st.no113) and P.p113(st.sparks113 or st.sparks, st.accolades) or nil;
    return function (id) if (id == 0x111) then return p111; elseif (id == 0x110) then return p110; elseif (id == 0x112) then return l112; end return nil; end,
        function (page) if (page == 1) then return p113; end return nil; end;
end

return P;
