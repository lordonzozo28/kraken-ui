-- pad_fixture.lua (fullui-pad): xi.input.controller / controller_set as lua_xi.c gives them (input.c's store by name,
-- padface.h's auto rule as on iOS), for the previews. M.connected: the controller's name (nil: none). M.store: the
-- saved settings by name, as <data dir>/controllers.txt keeps them. (an app without the binding: a check sets xi.input.controller to nil)
local M = { connected = '8BitDo Pro 3', store = {}, sets = 0 };
local function auto(name) local n = tostring(name or ''):lower(); return (n:find('8bitdo', 1, true) and not n:find('xbox', 1, true)) and 'labels' or 'position'; end
local function identity() local t = {}; for i = 0, 15 do t[i + 1] = i; end return t; end
local function view(name)
    local s = M.store[name];
    local face = s and s.face or 'auto';
    local codes = {};
    for i = 1, 16 do codes[i] = s and s.codes[i] or (i - 1); end
    return { name = name, face = face, face_now = (face == 'auto') and auto(name) or face, auto = auto(name), codes = codes, saved = s ~= nil };
end
function M.install(I)
    I.controller = function (name)
        name = name or M.connected;
        if (name == nil) then return nil; end
        return view(name);
    end
    I.controller_set = function (t)
        local name = t.name or M.connected;
        if (name == nil) then return nil; end
        M.sets = M.sets + 1;
        local codes = {};
        local default = (t.face or 'auto') == 'auto';
        for i = 1, 16 do codes[i] = (t.codes and tonumber(t.codes[i])) or (i - 1); if (codes[i] ~= i - 1) then default = false; end end
        M.store[name] = (not default) and { face = t.face or 'auto', codes = codes } or nil;
        return view(name);
    end
end
M.identity = identity;
return M;
