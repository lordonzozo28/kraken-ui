--[[
  xi_util -- the small things every phone band needs (addons/libs/xi_util.lua).

    U.msg(name, text)  U.warn(name, text)   chat lines under the addon's header
    U.send(command)                        a command, as typed
    U.clean(s)                             a game string without its NULs
    U.haptic(kind)                         XI on Anything's haptics ('tick', 'armed', 'error', 'fire')
    U.my_id()  U.my_index()                you, as server id and entity index
    U.entity_by_id(id) -> index, name      an entity by server id (nil when not in range)
    U.is_monster(index)                    whether an entity is a monster
    U.target_info() -> { id, index, name, monster, hpp } or nil   your target (the sub-target while picking)
    U.pet() -> { index, name, hpp, mpp, tp, engaged } or nil
    U.item_name(id)                        an item's name (cached)
    U.equipped(slot) -> id, count          what is in an equipment slot (0 main, 1 sub, 2 range, 3 ammo)
    U.count_items(names) -> { [name] = n } how many of each in the inventory
    U.job_abbr(id)  U.main_job()  U.sub_job()
    U.read_buffs() -> { [status id] = count }
    U.ability(name) -> { id, timer, tp }   a job ability or weapon skill by name (cached)
    U.knows(name)  U.has_ws(name)          you have this ability / weapon skill now
    U.spell_id(name)  U.spell_name(id)  U.knows_spell(name)  U.spell_cd(name) (seconds)
    U.can_cast(name or id) -> bool, why    learned, and your main job (or subjob) is high enough for it
        right now. Levels over 99 are job-point gifts: they count when that many job points are
        spent on the main job. Scholar's Addendum spells count (Addendum is cast on the way).
        why: nil when castable, else 'unknown', 'not learned', 'not on this job or subjob' or 'job points'.
    U.levels() -> main job, sub job, main level, sub level
    U.scan_recast() -> { [timer id] = seconds }, { [timer id] = exact seconds }

  All of it reads the game through AshitaCore and never sends anything except U.send.
--]]

require('common');
local chat = require('chat');

local U = {};

local function mm() return AshitaCore:GetMemoryManager(); end
local function rm() return AshitaCore:GetResourceManager(); end

function U.msg(name, text) print(chat.header(name):append(chat.message(text))); end
function U.warn(name, text) print(chat.header(name):append(chat.error(text))); end
-- Who a friendly spell or ability goes to (Onzozo, 25 Dec, a Paladin alone: "Cannot do protect on myself"; the game's party cursor
-- came up on the only one there and refused). A friend already targeted gets it; alone it is for you, at once, with no cursor;
-- with others here the game asks who (<stpt>), as before. What nobody can do to himself says so instead.
local OTHERS = { Cover = true, Shikikoyo = true, Accomplice = true, Collaborator = true, Devotion = true, Martyr = true, ['Warp II'] = true,
    Raise = true, ['Raise II'] = true, ['Raise III'] = true, Arise = true, Tractor = true, Sacrifice = true };
function U.others_here()   -- somebody else of the party in this zone (trusts and alts count)
    local pt = AshitaCore:GetMemoryManager():GetParty();
    for i = 1, 5 do
        local on = pt:GetMemberIsActive(i);
        if ((on == 1 or on == true) and pt:GetMemberZone(i) == pt:GetMemberZone(0)) then return true; end
    end
    return false;
end
function U.aim(name)   -- -> the target to send, or nil and why
    local ok, others = pcall(U.others_here);
    if (not ok) then return '<stpt>'; end
    local okt, who = pcall(function ()   -- 'me', 'friend' (of the party, or alone any other player), nil
        local mm = AshitaCore:GetMemoryManager(); local tg, pt, ent = mm:GetTarget(), mm:GetParty(), mm:GetEntity();
        local idx = tg:GetTargetIndex(((tg:GetIsSubTargetActive() or 0) > 0) and 1 or 0) or 0;
        if (idx == 0) then return nil; end
        local id = ent:GetServerId(idx) or 0;
        if (id == 0) then return nil; elseif (id == pt:GetMemberServerId(0)) then return 'me'; end
        for i = 1, 5 do local on = pt:GetMemberIsActive(i); if ((on == 1 or on == true) and pt:GetMemberServerId(i) == id) then return 'friend'; end end
        if (not others and idx >= 0x400 and idx < 0x700) then return 'friend'; end
        return nil;
    end);
    who = okt and who or nil;
    if (who == 'friend') then return '<t>'; end
    if (OTHERS[name]) then if (others) then return '<stpt>'; end return nil, 'needs someone else'; end
    if (who == 'me' or not others) then return '<me>'; end
    return '<stpt>';
end
function U.send(command)
    local kind, name = command:match('^/(%a+) "([^"]+)" <stpt>$');
    if (kind == 'ma' or kind == 'ja') then
        local tgt, why = U.aim(name);
        if (tgt == nil) then U.haptic('error'); U.warn(addon.name, name .. ' ' .. why .. '.'); return false; end
        command = ('/%s "%s" %s'):format(kind, name, tgt);
    end
    AshitaCore:GetChatManager():QueueCommand(1, command);
end
function U.clean(s) if (s == nil) then return nil; end return (s:gsub('%z', '')); end
function U.haptic(kind) if (xi ~= nil and xi.haptic ~= nil) then pcall(xi.haptic, kind); end end
local clean = U.clean;

function U.my_id() return mm():GetParty():GetMemberServerId(0); end
function U.my_index() return mm():GetParty():GetMemberTargetIndex(0); end

function U.entity_by_id(id)
    if (id == nil or id == 0) then return nil, nil; end
    local ent = mm():GetEntity();
    local idx = bit.band(id, 0xFFF);
    if (ent:GetServerId(idx) == id) then return idx, clean(ent:GetName(idx)); end
    return nil, nil;
end

function U.is_monster(idx)
    if (idx == nil) then return false; end
    return bit.band(mm():GetEntity():GetSpawnFlags(idx) or 0, 0x10) ~= 0;
end

function U.target_info()
    local tm = mm():GetTarget();
    local slot = ((tm:GetIsSubTargetActive() or 0) > 0) and 1 or 0;
    local idx = tm:GetTargetIndex(slot);
    if (idx == nil or idx == 0) then return nil; end
    local ent = mm():GetEntity();
    local id = ent:GetServerId(idx);
    if (id == nil or id == 0) then return nil; end
    return { id = id, index = idx, name = clean(ent:GetName(idx)) or '?', monster = U.is_monster(idx), hpp = ent:GetHPPercent(idx) or 0 };
end

function U.pet()
    local ok, p = pcall(function ()
        local ent = mm():GetEntity();
        local pi = ent:GetPetTargetIndex(U.my_index());
        if (pi == nil or pi == 0) then return nil; end
        local pl = mm():GetPlayer();
        return { index = pi, name = clean(ent:GetName(pi)) or 'Pet', hpp = ent:GetHPPercent(pi) or 0,
            mpp = pl:GetPetMPPercent() or 0, tp = pl:GetPetTP() or 0, engaged = ent:GetStatus(pi) == 1 };
    end);
    return ok and p or nil;
end

local name_cache = {};
function U.item_name(id)
    if (id == nil or id == 0 or id == 65535) then return nil; end
    local n = name_cache[id];
    if (n == nil) then
        local it = rm():GetItemById(id);
        n = (it ~= nil and clean(it.Name[1])) or false;
        name_cache[id] = n;
    end
    return n or nil;
end

function U.equipped(slot)
    local inv = mm():GetInventory();
    local e = inv:GetEquippedItem(slot);
    if (e == nil or e.Index == 0) then return nil; end
    local it = inv:GetContainerItem(bit.band(e.Index, 0xFF00) / 0x0100, e.Index % 0x0100);
    if (it == nil or it.Id == 0 or it.Id == 65535) then return nil; end
    return it.Id, it.Count;
end

function U.count_items(names)
    local want, out = {}, {};
    for _, n in ipairs(names) do want[n] = true; out[n] = 0; end
    pcall(function ()
        local inv = mm():GetInventory();
        for i = 1, inv:GetContainerCountMax(0) do
            local it = inv:GetContainerItem(0, i);
            if (it ~= nil and it.Id ~= 0 and it.Id ~= 65535) then
                local n = U.item_name(it.Id);
                if (n ~= nil and want[n]) then out[n] = out[n] + (it.Count or 1); end
            end
        end
    end);
    return out;
end

function U.job_abbr(id)
    if (id == nil or id == 0) then return nil; end
    local ok, s = pcall(function () return rm():GetString('jobs.names_abbr', id); end);
    if (ok and type(s) == 'string') then return clean(s); end
    return nil;
end
function U.main_job() local ok, j = pcall(function () return mm():GetPlayer():GetMainJob(); end); return ok and j or 0; end
function U.sub_job() local ok, j = pcall(function () return mm():GetPlayer():GetSubJob(); end); return ok and U.job_abbr(j) or nil; end

function U.read_buffs()
    local out = {};
    local ok, ids = pcall(function () return mm():GetPlayer():GetBuffs(); end);
    if (not ok or ids == nil) then return out; end
    for _, id in pairs(ids) do
        if (id ~= nil and id > 0 and id ~= 255) then out[id] = (out[id] or 0) + 1; end
    end
    return out;
end

local ab_cache = {};
function U.ability(name)
    local a = ab_cache[name];
    if (a == nil) then
        local ok, r = pcall(function () return rm():GetAbilityByName(name, 0); end);
        a = (ok and r ~= nil and r.Id ~= nil) and { id = r.Id, timer = r.RecastTimerId or -1, tp = r.TPCost or 0 } or false;
        ab_cache[name] = a;
    end
    return a or nil;
end
function U.knows(name)
    local a = U.ability(name);
    if (a == nil) then return false; end
    local ok, has = pcall(function () return mm():GetPlayer():HasAbility(a.id); end);
    return ok and (has == true or has == 1);
end
-- weapon skills aimed at yourself (they work engaged or not, with no target): /ws "Name" <me>; the rest <t>
U.SELF_WS = { Myrkr = true, Dagan = true, Starlight = true, Moonlight = true };
function U.ws_target(name) return U.SELF_WS[name] and '<me>' or '<t>'; end

function U.has_ws(name)
    local a = U.ability(name);
    if (a == nil) then return false; end
    local ok, has = pcall(function () return mm():GetPlayer():HasWeaponSkill(a.id); end);
    return ok and (has == true or has == 1);
end

local sp_cache, sp_by_id = {}, {};
function U.spell_id(name)
    local id = sp_cache[name];
    if (id == nil) then
        local ok, r = pcall(function () return rm():GetSpellByName(name, 0); end);
        id = (ok and r ~= nil and (r.Index or r.Id)) or false;
        if (id == 0) then id = false; end
        sp_cache[name] = id;
        if (id) then sp_by_id[id] = name; end
    end
    return id or nil;
end
function U.spell_name(id)
    local n = sp_by_id[id];
    if (n == nil) then
        local ok, r = pcall(function () return rm():GetSpellById(id); end);
        n = (ok and r ~= nil and r.Name ~= nil and clean(r.Name[1])) or false;
        sp_by_id[id] = n;
        if (n) then sp_cache[n] = id; end
    end
    return n or nil;
end
function U.knows_spell(name)
    local id = U.spell_id(name);
    if (id == nil) then return false; end
    local ok, has = pcall(function () return mm():GetPlayer():HasSpell(id); end);
    if (not ok) then return true; end
    return has == true or has == 1;
end
function U.levels()
    local p, party = mm():GetPlayer(), mm():GetParty();
    local mj, sj, ml, sl = U.main_job(), 0, 0, 0;
    pcall(function () sj = p:GetSubJob() or 0; end);
    pcall(function () ml = p:GetMainJobLevel() or 0; end);
    pcall(function () sl = p:GetSubJobLevel() or 0; end);
    if (type(ml) ~= 'number' or ml <= 0) then pcall(function () ml = party:GetMemberMainJobLevel(0); end); end
    if (type(sl) ~= 'number' or sl <= 0) then pcall(function () sl = party:GetMemberSubJobLevel(0); end); end
    return mj or 0, sj or 0, tonumber(ml) or 0, tonumber(sl) or 0;
end
local function jp_spent(job)
    local ok, n = pcall(function () return mm():GetPlayer():GetJobPointsSpent(job); end);
    return ok and tonumber(n) or nil;
end
function U.can_cast(name)
    local id = type(name) == 'number' and name or U.spell_id(name);
    if (id == nil) then return false, 'unknown'; end
    local okh, has = pcall(function () return mm():GetPlayer():HasSpell(id); end);
    if (okh and not (has == true or has == 1)) then return false, 'not learned'; end
    local ok, r = pcall(function () return rm():GetSpellById(id); end);
    local req = ok and r and r.LevelRequired or nil;
    if (type(req) ~= 'table') then return true; end   -- no level data: knowing it is enough
    local mj, sj, ml, sl = U.levels();
    if (ml <= 0) then return true; end                -- levels not read yet: do not dim everything
    local rm_, rs = tonumber(req[mj + 1]) or -1, tonumber(req[sj + 1]) or -1;
    if (rm_ > 0 and rm_ <= 99 and rm_ <= ml) then return true; end
    if (rs > 0 and rs <= 99 and rs <= sl) then return true; end
    if (rm_ > 99 and ml >= 99) then                   -- a job-point gift on the main job
        local spent = jp_spent(mj);
        if (spent == nil or spent >= rm_) then return true; end
        return false, 'job points';
    end
    return false, 'not on this job or subjob';
end
function U.spell_cd(name)
    local id = U.spell_id(name);
    if (id == nil) then return 0; end
    local ok, t = pcall(function () return mm():GetRecast():GetSpellTimer(id); end);
    if (not ok or t == nil or t <= 0) then return 0; end
    return math.ceil(t / 60);
end

function U.scan_recast()
    local rc = mm():GetRecast();
    local t, raw = {}, {};
    for i = 0, 31 do
        local id, timer = rc:GetAbilityTimerId(i), rc:GetAbilityTimer(i);
        if (timer ~= nil and timer > 0 and (id ~= 0 or i == 0)) then t[id] = math.ceil(timer / 60); raw[id] = timer / 60; end
    end
    return t, raw;
end

return U;
