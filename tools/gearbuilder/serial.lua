-- Gear Builder study: a stable, readable Lua writer for the rules files (sorted keys, the usual order first).
local S = {};
local FIRST = { format = 1, job = 2, char = 3, source = 4, settings = 5, toggles = 6, modes = 7, groups = 8, sets = 9, rules = 10,
    id = 1, key = 2, label = 3, group = 4, when = 5, match = 6, cond = 7, weapons = 8, borrow = 9, equip = 10, note = 11,
    k = 1, is = 2, name = 3, slot = 4, item = 5, op = 6, v = 7, any = 8, tag = 9, c = 10,
    tags = 1, items = 2, Name = 1, Augment = 2,
    Main = 1, Sub = 2, Range = 3, Ammo = 4, Head = 5, Neck = 6, Ear1 = 7, Ear2 = 8, Body = 9, Hands = 10,
    Ring1 = 11, Ring2 = 12, Back = 13, Waist = 14, Legs = 15, Feet = 16 };
local function is_list(t)
    local n = 0;
    for _ in pairs(t) do n = n + 1; end
    return n == #t;
end
local function key_str(k)
    if (type(k) == 'string' and k:match('^[%a_][%w_]*$')) then return k; end
    return '[' .. (type(k) == 'string' and ('%q'):format(k) or tostring(k)) .. ']';
end
local function short(t)
    -- small flat tables stay on one line
    local n = 0;
    for _, v in pairs(t) do if (type(v) == 'table') then local m = 0; for _, x in pairs(v) do if (type(x) == 'table') then return false; end m = m + 1; end if (m > 3) then return false; end end n = n + 1; end
    return n <= 6;
end
local function dump(v, ind)
    local t = type(v);
    if (t == 'string') then return ('%q'):format(v); end
    if (t ~= 'table') then return tostring(v); end
    local keys = {};
    for k in pairs(v) do keys[#keys + 1] = k; end
    table.sort(keys, function (a, b)
        if (type(a) == 'number' and type(b) == 'number') then return a < b; end
        local fa, fb = FIRST[a] or 99, FIRST[b] or 99;
        if (fa ~= fb) then return fa < fb; end
        return tostring(a) < tostring(b);
    end);
    local list = is_list(v);
    local parts = {};
    for _, k in ipairs(keys) do
        local s = dump(v[k], ind .. '    ');
        parts[#parts + 1] = list and s or (key_str(k) .. ' = ' .. s);
    end
    if (#parts == 0) then return '{}'; end
    if (short(v)) then
        local one = '{ ' .. table.concat(parts, ', ') .. ' }';
        if (#one + #ind < 120) then return one; end
    end
    return '{\n' .. ind .. '    ' .. table.concat(parts, ',\n' .. ind .. '    ') .. ',\n' .. ind .. '}';
end
function S.dump(v) return 'return ' .. dump(v, ''); end
return S;
