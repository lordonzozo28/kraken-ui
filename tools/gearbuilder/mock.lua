-- Gear Builder study: an offline LuAshitacast stand-in. Loads profiles read-only; gFunc layers the sets
-- into M.worn the way LuAshitacast's equip queue ends up (the last set to name a slot wins).
local M = {};
M.worn = {};
M.player = { MainJob = 'BLM', SubJob = 'RDM', Status = 'Idle', MPP = 80, HPP = 100, TP = 0 };
M.buffs = {};
M.env = { WeatherElement = 'None', DayElement = 'None', Area = 'Test', Time = 12 };
M.action = nil;
M.target = { Distance = 10 };
M.me_index = 1;
M.files = {};          -- [windows path] = local path (what ashita.fs.exists / loadfile see)
M.printed = {};

local function copy_item(v) if (type(v) == 'table') then local t = {}; for k, x in pairs(v) do t[k] = x; end return t; end return v; end
local SLOTS = { 'Main', 'Sub', 'Range', 'Ammo', 'Head', 'Neck', 'Ear1', 'Ear2', 'Body', 'Hands', 'Ring1', 'Ring2', 'Back', 'Waist', 'Legs', 'Feet' };
M.SLOTS = SLOTS;
local profile_sets = function () return gProfile and gProfile.Sets or {}; end

-- gFunc.Disable shuts a slot to Equip / EquipSet; the Force calls still reach it (LuAshitacast's rule)
M.disabled = {};
local function equip_set_(s, force)
    if (type(s) == 'string') then s = profile_sets()[s]; end
    if (type(s) ~= 'table') then return; end
    for _, slot in ipairs(SLOTS) do
        local v = s[slot];
        if (v ~= nil and (force or not M.disabled[slot]) and (type(v) == 'string' or (type(v) == 'table' and v.Name))) then M.worn[slot] = copy_item(v); end
    end
end
local function equip_set(s) equip_set_(s, false); end

function M.install()
    local chatobj;
    chatobj = setmetatable({}, { __index = function () return function (s) return s; end end });
    chat = { header = function () return chatobj; end, message = function (t) return t; end, error = function (t) return t; end };
    T = function (t) return t; end
    package.preload['common'] = function () return true; end
    gSettings = {};
    gState = { PlayerName = 'Rinna', PlayerId = 100001, Disabled = M.disabled };   -- (Disabled: keyed by slot name here)
    M.queued = {};
    local chatmgr = { QueueCommand = function (_, _, c) M.queued[#M.queued + 1] = c; end };
    local party = { GetMemberTargetIndex = function (_, i) return (i == 0) and M.me_index or nil; end };
    local memmgr = { GetParty = function () return party; end };
    AshitaCore = { GetInstallPath = function () return 'C:\\A\\'; end, GetChatManager = function () return chatmgr; end,
        GetMemoryManager = function () return memmgr; end };
    ashita = { fs = { exists = function (p) return M.files[p] ~= nil; end } };
    local real_loadfile = M.real_loadfile or loadfile;
    M.real_loadfile = real_loadfile;
    loadfile = function (p) return real_loadfile(M.files[p] or p); end
    gFunc = {
        EquipSet = equip_set, ForceEquipSet = function (s) equip_set_(s, true); end,
        Equip = function (slot, item) if (not M.disabled[slot] and item ~= nil) then M.worn[slot] = copy_item(item); end end,
        ForceEquip = function (slot, item) if (item ~= nil) then M.worn[slot] = copy_item(item); end end,
        Disable = function (slot) M.disabled[slot] = true; end, Enable = function (slot) M.disabled[slot] = nil; end,
        Message = function (t) M.printed[#M.printed + 1] = t; end,
    };
    gData = {
        GetPlayer = function () return M.player; end,
        GetBuffCount = function (b) local v = M.buffs[b]; if (type(v) == 'number') then return v; end return v and 1 or 0; end,
        GetEquipment = function ()
            local e = {};
            for slot, v in pairs(M.worn) do e[slot] = { Name = (type(v) == 'table') and v.Name or v }; end
            return e;
        end,
        GetEnvironment = function () return M.env; end,
        GetAction = function () return M.action; end,
        GetActionTarget = function () return M.target; end,
        GetTarget = function () return M.target; end,
        GetPet = function () return nil; end,
        GetPetAction = function () return M.pet_action; end,
        GetEquipSlot = function (name) return name; end,
    };
    print = function (...) local t = {}; for i = 1, select('#', ...) do t[i] = tostring((select(i, ...))); end M.printed[#M.printed + 1] = table.concat(t, ' '); end
end

function M.reset()
    M.worn = {};
    M.disabled = {};
    if (gState) then gState.Disabled = M.disabled; end
    for i = #(M.queued or {}), 1, -1 do M.queued[i] = nil; end
    M.pet_action = nil;
    M.buffs = {};
    M.printed = {};
    M.player.Status, M.player.MPP, M.player.TP = 'Idle', 80, 0;
    M.env.WeatherElement, M.env.DayElement, M.env.Time = 'None', 'None', 12;
    M.target = { Distance = 10, Id = 1001, Name = 'Apex Toad' };
    M.action = nil;
end

-- a stable text for what is worn (augments included)
function M.snapshot()
    local out = {};
    for _, slot in ipairs(SLOTS) do
        local v = M.worn[slot];
        if (v ~= nil) then
            local s = (type(v) == 'table') and (v.Name .. (v.Augment and ('{' .. (type(v.Augment) == 'table' and table.concat(v.Augment, '|') or v.Augment) .. '}') or '')
                .. (v.AugPath and ('<' .. v.AugPath .. '>') or '')) or v;
            out[#out + 1] = slot .. '=' .. s;
        end
    end
    return table.concat(out, ' ');
end

return M;
