--[[ xi_gb.lua (Gear Builder, phase 2): the rules files Full UI's Gear Builder page reads and writes.

The engine is LuAshitacast's GearBuilder.lua in the character's folder (config/addons/luashitacast/<Name>_<id>/), with
builder/<JOB>.rules.lua (data only) and builder/switch.lua beside it (docs/gear-builder-spec.md). This module:
  - finds and reads them (data loaded with no globals: a file cannot run code);
  - checks a rules table with the engine's OWN validate (the engine file run in a sandbox), so the page can never save
    a file the engine would refuse; with no engine file, a smaller check of its own;
  - writes them: checked first, the old file kept as <JOB>.rules.prev.lua (one tap back: GB.revert), written to a
    .tmp then renamed, then /lac fwd gbreload when the builder is running;
  - answers Try it with the engine itself (the sandbox: a fake gData / gFunc, the rules in memory): which rules
    fired in order, which did not and why, what each slot ends up wearing and which rule put it on;
  - Save as set: /lac fwd gbcapture has the engine write builder/worn.lua with LuAshitacast's own augment strings;
    without the builder running, the worn names (an augmented item flagged: its augment can't be read here).
No packet, no game call but G.cmd's /lac lines. Pure Lua apart from xi.info.root / io / G: the previews and
tools/gearbuilder/gb_test.lua run it offline. --]]
local GB = {};

GB.SLOTS = { 'Main', 'Sub', 'Range', 'Ammo', 'Head', 'Neck', 'Ear1', 'Ear2', 'Body', 'Hands', 'Ring1', 'Ring2', 'Back',
    'Waist', 'Legs', 'Feet' };
GB.SLOT_LABEL = { Main = 'Main', Sub = 'Sub', Range = 'Range', Ammo = 'Ammo', Head = 'Head', Neck = 'Neck', Ear1 = 'Ear 1',
    Ear2 = 'Ear 2', Body = 'Body', Hands = 'Hands', Ring1 = 'Ring 1', Ring2 = 'Ring 2', Back = 'Back', Waist = 'Waist',
    Legs = 'Legs', Feet = 'Feet' };
-- the game's equipment slot numbers (G.worn: 0 main .. 15 back) to LuAshitacast's names
GB.FROM_GAME = { [0] = 'Main', 'Sub', 'Range', 'Ammo', 'Head', 'Body', 'Hands', 'Legs', 'Feet', 'Neck', 'Waist', 'Ear1', 'Ear2',
    'Ring1', 'Ring2', 'Back' };
GB.MOMENTS = { 'idle', 'engaged', 'resting', 'precast', 'midcast', 'ability', 'weaponskill', 'preshot', 'midshot', 'item', 'pet', 'command' };
GB.MOMENT_LABEL = { idle = 'Idle', engaged = 'Engaged', resting = 'Resting', precast = 'Precast', midcast = 'Midcast',
    ability = 'Job abilities', weaponskill = 'Weapon skills', preshot = 'Ranged: before', midshot = 'Ranged: shot',
    item = 'Items', pet = 'Pet moves', command = 'Right after a command' };

function GB.copy(v)
    if (type(v) ~= 'table') then return v; end
    local t = {};
    for k, x in pairs(v) do t[k] = GB.copy(x); end
    return t;
end

GB.dir = nil;          -- the character's LuAshitacast folder ('.../Rinna_100001/'); GB.locate sets it
GB.engine_path = nil;  -- the engine file (default: GB.dir .. 'GearBuilder.lua'); the previews point it at tools/
GB.flog = nil;
local function log(s) if (GB.flog) then pcall(GB.flog, s); end end

local function sep(p) return (p:find('\\', 1, true) and not p:find('/', 1, true)) and '\\' or '/'; end
function GB.join(dir, name) return dir .. name:gsub('/', sep(dir)); end

-- the folder for this character: <root>config/addons/luashitacast/<Name>_<server id>/
function GB.locate(name, sid)
    if (name == nil or name == '' or sid == nil or sid == 0) then return nil; end
    local root = (xi and xi.info and xi.info.root) or '';
    local dir = root .. 'config/addons/luashitacast/' .. name .. '_' .. tostring(sid) .. '/';
    -- Another character: its own files, never the last one's cached copy.
    if (dir ~= GB.dir) then GB.cache = {}; end
    GB.dir = dir;
    return GB.dir;
end

function GB.read(path)
    local f = io.open(path, 'rb');
    if (f == nil) then return nil; end
    local s = f:read('*a');
    f:close();
    return s;
end
local function write(path, s)
    -- (r17n) never a job profile: only builder/<name>.lua (and builder/*.tmp) and the engine GearBuilder.lua are written
    local p_ = tostring(path):gsub('\\', '/');
    if (not (p_:find('/builder/[^/]+%.lua$') or p_:find('/builder/[^/]+%.tmp$') or p_:find('/GearBuilder%.lua$'))) then
        return false, 'not a Gear Builder file (only builder/*.lua and GearBuilder.lua are written): ' .. p_;
    end
    local f, err = io.open(path, 'wb');
    if (f == nil) then return false, err; end
    local okw, ew = f:write(s);
    local okc, ec = f:close();
    if (not okw) then return false, ew; end
    if (not okc) then return false, ec; end
    -- A full disk can cut a write short without an error.
    if (GB.read(path) ~= s) then return false, 'the file did not read back whole'; end
    return true;
end

-- a data file's table: loaded with no globals at all (as the engine loads it)
function GB.load_table(src, name)
    if (type(src) ~= 'string') then return nil, 'no file'; end
    local f, err = loadstring(src, '=' .. (name or 'rules'));
    if (f == nil) then return nil, err; end
    setfenv(f, {});
    local ok, t = pcall(f);
    if (not ok) then return nil, t; end
    if (type(t) ~= 'table') then return nil, 'the file returns no table'; end
    return t;
end

-- an error for people: "<path>/BLM.rules.lua:2: x" reads "line 2: x"
function GB.plain(err)
    err = tostring(err or '');
    return (err:gsub('[^%s]*%.lua:(%d+):%s*', 'line %1: '));
end

function GB.paths(job)
    local d = GB.dir or '';
    return {
        rules = GB.join(d, 'builder/' .. job .. '.rules.lua'),
        prev = GB.join(d, 'builder/' .. job .. '.rules.prev.lua'),
        tmp = GB.join(d, 'builder/' .. job .. '.rules.tmp'),
        switch = GB.join(d, 'builder/switch.lua'),
        worn = GB.join(d, 'builder/worn.lua'),
        engine = GB.engine_path or GB.join(d, 'GearBuilder.lua'),
        profile = GB.join(d, job .. '.lua'),
    };
end

-------------------------------------------------------------------------------- writing (stable, readable)
local FIRST = { format = 1, job = 2, char = 3, source = 4, settings = 5, toggles = 6, modes = 7, texts = 8, groups = 9, sets = 10, rules = 11,
    id = 1, key = 2, label = 3, group = 4, when = 5, match = 6, cond = 7, weapons = 8, borrow = 9, equip = 10, note = 11,
    k = 1, is = 2, name = 3, slot = 4, item = 5, op = 6, v = 7, any = 8, tag = 9, c = 10,
    tags = 1, items = 2, Name = 1, Augment = 2,
    Main = 1, Sub = 2, Range = 3, Ammo = 4, Head = 5, Neck = 6, Ear1 = 7, Ear2 = 8, Body = 9, Hands = 10,
    Ring1 = 11, Ring2 = 12, Back = 13, Waist = 14, Legs = 15, Feet = 16 };
local function is_list(t) local n = 0; for _ in pairs(t) do n = n + 1; end return n == #t; end
local function key_str(k)
    if (type(k) == 'string' and k:match('^[%a_][%w_]*$')) then return k; end
    return '[' .. (type(k) == 'string' and ('%q'):format(k) or tostring(k)) .. ']';
end
local function short(t)
    local n = 0;
    for _, v in pairs(t) do
        if (type(v) == 'table') then
            local m = 0;
            for _, x in pairs(v) do if (type(x) == 'table') then return false; end m = m + 1; end
            if (m > 3) then return false; end
        end
        n = n + 1;
    end
    return n <= 6;
end
local function dump(v, ind)
    local t = type(v);
    if (t == 'string') then return ('%q'):format(v); end
    if (t ~= 'table') then return tostring(v); end
    local keys = {};
    for k in pairs(v) do if (type(k) ~= 'string' or k:sub(1, 1) ~= '_') then keys[#keys + 1] = k; end end   -- (_x: the page's own)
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
function GB.dump(t, head)
    return (head and ('-- ' .. head .. '\n') or '') .. 'return ' .. dump(t, '') .. '\n';
end

-------------------------------------------------------------------------------- the engine in a sandbox
local engine_src, engine_from = nil, nil;
local function engine_source()
    local p = GB.paths('X').engine;
    if (engine_src == nil or engine_from ~= p) then
        engine_src, engine_from = GB.read(p), p;
        -- (r17n) a character with no engine in its folder yet (Onzozo's BST, 2026-12-08): the copy Full UI ships checks the
        -- file and answers Try it, so a save is never checked by the small shape check alone
        if (engine_src == nil and GB.engine_path == nil) then engine_src = GB.read(GB.ship_path()); end
    end
    return engine_src;
end
function GB.forget_engine() engine_src, engine_from = nil, nil; end

-- one engine instance over a world we make up: W = { player, buffs = {name = true}, env, action, target, worn = {},
-- files = { [path] = table }, printed = {} }. Returns the profile table, or nil and why.
local function instance(W)
    local src = engine_source();
    if (src == nil) then return nil, 'no engine file'; end
    local f, err = loadstring(src, '=GearBuilder.lua');
    if (f == nil) then return nil, err; end
    local function copy(v) if (type(v) == 'table') then local t = {}; for k, x in pairs(v) do t[k] = x; end return t; end return v; end
    local function equip_set(s)
        if (type(s) ~= 'table') then return; end
        for _, slot in ipairs(GB.SLOTS) do
            local v = s[slot];
            if (v ~= nil and (type(v) == 'string' or (type(v) == 'table' and v.Name))) then
                W.worn[slot] = copy(v);
                if (W.on_equip) then W.on_equip(slot); end
            end
        end
    end
    local chatobj = setmetatable({}, { __index = function () return function (s) return s; end end });
    local env = {
        ipairs = ipairs, pairs = pairs, type = type, tostring = tostring, tonumber = tonumber, select = select, next = next,
        pcall = pcall, error = error, setfenv = setfenv, setmetatable = setmetatable, unpack = unpack,
        table = table, string = string, math = math, os = { clock = os.clock, time = os.time },
        io = { open = function () return nil; end },   -- (no file is written from Try it)
        print = function (...) local t = {}; for i = 1, select('#', ...) do t[i] = tostring((select(i, ...))); end W.printed[#W.printed + 1] = table.concat(t, ' '); end,
        chat = { header = function () return chatobj; end, message = function (t) return t; end, error = function (t) return t; end },
        gSettings = {}, gState = { PlayerName = 'Try', PlayerId = 1 },
        AshitaCore = { GetInstallPath = function () return 'TRY\\'; end },
        ashita = { fs = { exists = function (p) return W.files[p] ~= nil; end } },
        loadfile = function (p) local t = W.files[p]; if (t == nil) then return nil, 'no file'; end return function () return t; end; end,
        gFunc = {
            EquipSet = equip_set, ForceEquipSet = equip_set,
            Equip = function (slot, item) W.worn[slot] = copy(item); end, ForceEquip = function (slot, item) W.worn[slot] = copy(item); end,
            Disable = function () end, Enable = function () end, Message = function () end,
        },
        gData = {
            GetPlayer = function () return W.player; end,
            GetBuffCount = function (b) return W.buffs[b] and 1 or 0; end,
            GetEquipment = function () local e = {}; for s, v in pairs(W.worn) do e[s] = { Name = (type(v) == 'table') and v.Name or v }; end return e; end,
            GetEnvironment = function () return W.env; end,
            GetAction = function () return W.action; end,
            GetActionTarget = function () return W.target; end,
            GetPet = function () return W.pet; end,
            GetPetAction = function () return W.pet_action; end,
        },
    };
    env._G = env;
    setfenv(f, env);
    local ok, P = pcall(f);
    if (not ok or type(P) ~= 'table') then return nil, 'the engine did not load: ' .. tostring(P); end
    env.gProfile = P;
    return P;
end

local CD = 'TRY\\config\\addons\\luashitacast\\Try_1\\';

-- the engine's own check; nil when the file is good, else the first problem (as the engine would say it)
function GB.check(t, job)
    if (type(t) ~= 'table') then return 'not a rules table'; end
    local W = { worn = {}, files = {}, printed = {}, player = { MainJob = job }, buffs = {}, env = {} };
    local P = instance(W);
    if (P and P._gb and P._gb.validate) then
        local ok, r = pcall(P._gb.validate, t, job);
        if (not ok) then return 'check failed: ' .. tostring(r); end
        return r;
    end
    -- (no engine file here) the shape only
    if (t.format ~= 1) then return 'format is not 1'; end
    if (t.job ~= job) then return 'the file is for ' .. tostring(t.job); end
    if (type(t.sets) ~= 'table' or type(t.rules) ~= 'table') then return 'sets or rules missing'; end
    for i, r in ipairs(t.rules) do
        for _, s in ipairs(r.equip or {}) do if (type(s) == 'string' and t.sets[s] == nil) then return ('rule %d: no set %s'):format(i, s); end end
    end
    return nil;
end

-------------------------------------------------------------------------------- reading and saving
GB.cache = {};   -- [job] = { data, err, at }
function GB.load(job, force)
    local c = GB.cache[job];
    if (c and not force) then return c.data, c.err; end
    local p = GB.paths(job);
    local t, err = GB.load_table(GB.read(p.rules), job .. '.rules.lua');
    if (t) then err = GB.check(t, job); end
    GB.cache[job] = { data = t, err = err, prev = GB.read(p.prev) ~= nil };
    return t, err;
end
function GB.has_prev(job) local c = GB.cache[job]; return c and c.prev or false; end

-- is the builder switched on for this job (switch.lua)
function GB.switched(job)
    local sw = GB.load_table(GB.read(GB.paths(job).switch), 'switch.lua');
    return type(sw) == 'table' and sw[job] == 'builder';
end

GB.HEAD = "Gear Builder rules: %s. Data only: no code runs from this file. Saved by Full UI's Gear Builder.";

-- the character's builder/ folder, made when it is not there yet (a phone whose install never added it: the first
-- save made the file in a folder that did not exist and failed). xi.fs.mkdir makes every missing parent; off the
-- host (the previews, the tests) the shell does. -> true when the folder is there after
function GB.ensure_dir()
    if (GB.dir == nil) then return false; end
    local d = GB.join(GB.dir, 'builder');
    -- (only inside LuAshitacast's own config folder: config/addons/luashitacast/ must be there. r17n: the character's
    -- folder is made when it is missing (a character that never had a LuAshitacast profile, as LuAshitacast's own
    -- /lac newlua would make it); never a folder anywhere else)
    if (xi and xi.fs and xi.fs.is_dir) then
        local parent = GB.dir:gsub('[^/\\]+[/\\]$', '');
        local ok, r = pcall(xi.fs.is_dir, parent);
        if (ok and not r) then return false; end
    end
    if (xi and xi.fs and xi.fs.mkdir) then pcall(xi.fs.mkdir, d);
    elseif (not (xi and xi.fs)) then os.execute(("mkdir -p '%s' 2>/dev/null"):format(d:gsub("'", "'\\''"))); end
    if (xi and xi.fs and xi.fs.is_dir) then local ok, r = pcall(xi.fs.is_dir, d); if (ok) then return r and true or false; end end
    local probe = GB.join(d, '.gb_probe');
    local f = io.open(probe, 'w');
    if (f == nil) then return false; end
    f:close(); os.remove(probe);
    return true;
end
-- what the player reads when a save fails (the file's path and the system's words go to the log, not the page)
local function plain_fail(what, detail)
    -- No character folder in the log: it names the character.
    local d = tostring(detail);
    for _, dir in ipairs({ GB.dir or '', (GB.dir or ''):gsub('\\', '/') }) do
        if (dir ~= '') then
            local i, j = d:find(dir, 1, true);
            while (i) do d = d:sub(1, i - 1) .. '<character>/' .. d:sub(j + 1); i, j = d:find(dir, i + 12, true); end
        end
    end
    log(('save failed: %s: %s'):format(what, d));
    return false, what;
end

-- check, keep the old file as .prev, write .tmp, rename into place; then the engine reloads it (when it runs)
function GB.save(job, t, why)
    local bad = GB.check(t, job);
    if (bad) then log('save refused (' .. job .. '): ' .. bad); return false, bad; end
    local p = GB.paths(job);
    local s = GB.dump(t, GB.HEAD:format(job));
    local back = GB.load_table(s, 'written');   -- (what we write reads back the same)
    if (back == nil or GB.check(back, job) ~= nil) then return false, 'the written file did not read back'; end
    if (not GB.ensure_dir()) then return plain_fail('the Gear Builder folder could not be made on this device', GB.dir); end
    local old = GB.read(p.rules);
    if (old) then local ok, e = write(p.prev, old); if (not ok) then return plain_fail('the old file could not be kept, so nothing changed', e); end end
    local ok, e = write(p.tmp, s);
    if (not ok) then return plain_fail('the file could not be written on this device', e); end
    -- Rename over the old file. Only where that is refused (Windows) is
    -- the old one removed first; the .prev copy is the way back.
    local okr, er = os.rename(p.tmp, p.rules);
    if (not okr) then
        os.remove(p.rules);
        okr, er = os.rename(p.tmp, p.rules);
    end
    if (not okr) then
        local okw, ew = write(p.rules, s);
        os.remove(p.tmp);
        if (not okw) then return plain_fail('the file could not be written on this device', tostring(er) .. ' / ' .. tostring(ew)); end
    end
    GB.cache[job] = { data = t, err = nil, prev = old ~= nil };
    log(('saved %s (%s)'):format(job, why or 'edit'));
    if (GB.cmd and GB.switched(job) and GB.gb_loaded()) then pcall(GB.cmd, '/lac fwd gbreload'); end   -- (r17n: only to a loaded engine)
    return true;
end

-- one step back: the .prev file and the current one swap places
function GB.revert(job)
    local p = GB.paths(job);
    local prev, cur = GB.read(p.prev), GB.read(p.rules);
    if (prev == nil) then return false, 'nothing to go back to'; end
    local t = GB.load_table(prev, 'prev');
    if (t == nil or GB.check(t, job) ~= nil) then return false, 'the old file does not check out'; end
    local ok, e = write(p.rules, prev);
    if (not ok) then return plain_fail('the old file could not be put back, so nothing changed', e); end
    if (cur) then
        ok, e = write(p.prev, cur);
        if (not ok) then log('revert: the newer file was not kept: ' .. tostring(e)); end
    end
    GB.cache[job] = nil;
    GB.load(job, true);
    log('reverted ' .. job);
    if (GB.cmd and GB.switched(job) and GB.gb_loaded()) then pcall(GB.cmd, '/lac fwd gbreload'); end   -- (r17n: only to a loaded engine)
    return true;
end

-------------------------------------------------------------------------------- reading the model
function GB.set_names(t)
    local out = {};
    for n in pairs(t and t.sets or {}) do out[#out + 1] = n; end
    table.sort(out, function (a, b) return a:lower() < b:lower(); end);
    return out;
end
function GB.slot_count(s) local n = 0; for _ in pairs(s and s.items or {}) do n = n + 1; end return n; end
-- the rules that put a set on (equip, weapons, a mode value's set)
function GB.uses(t, name)
    local out = {};
    for i, r in ipairs(t and t.rules or {}) do
        local hit = r.weapons == name;
        for _, s in ipairs(r.equip or {}) do if (s == name) then hit = true; end end
        if (hit) then out[#out + 1] = i; end
    end
    return out;
end
function GB.all_tags(t)
    local seen, out = {}, {};
    for _, n in ipairs(GB.set_names(t)) do
        for _, tg in ipairs(t.sets[n].tags or {}) do if (not seen[tg]) then seen[tg] = true; out[#out + 1] = tg; end end
    end
    table.sort(out);
    return out;
end
-- "always wear": pieces a tag's sets must keep on (data: GB.ALWAYS, a rules file's own always = {} on top). Onzozo's:
-- every idle set wears the Shneddick Ring. A set with that tag that puts on its slots (a ring) without the piece takes
-- it off over the base set; a set that leaves those slots out keeps what's on and is fine.
GB.ALWAYS = { idle = { 'Shneddick Ring' } };
local RING_LIKE = { Ring1 = 'Ring2', Ring2 = 'Ring1', Ear1 = 'Ear2', Ear2 = 'Ear1' };
local function piece_slots(t, piece)   -- the slots the piece goes in, from any set that wears it (default: rings)
    for _, s in pairs(t and t.sets or {}) do
        for sl, v in pairs(s.items or {}) do
            local n = (type(v) == 'table') and v.Name or v;
            if (n == piece) then return RING_LIKE[sl] and { sl, RING_LIKE[sl] } or { sl }; end
        end
    end
    return (piece:find('Ring')) and { 'Ring1', 'Ring2' } or nil;
end
function GB.always(t)
    local out = {};
    for tg, l in pairs(GB.ALWAYS) do out[tg] = l; end
    for tg, l in pairs(t and t.always or {}) do out[tg] = l; end
    return out;
end
-- the sets that break it: { { set =, tag =, piece =, slot = (where the fix puts it) } }
function GB.always_misses(t)
    local out = {};
    for tg, pieces in pairs(GB.always(t)) do
        for _, n in ipairs(GB.set_names(t)) do
            local st = t.sets[n];
            local tagged = false;
            for _, x in ipairs(st.tags or {}) do if (x == tg) then tagged = true; end end
            if (tagged) then
                for _, piece in ipairs(pieces) do
                    local sl = piece_slots(t, piece) or {};
                    local wears, sets_one = false, nil;
                    for _, s_ in ipairs(sl) do
                        local v = st.items[s_];
                        if (v ~= nil) then
                            sets_one = sets_one or s_;
                            if (((type(v) == 'table') and v.Name or v) == piece) then wears = true; end
                        end
                    end
                    if (sets_one and not wears) then out[#out + 1] = { set = n, tag = tg, piece = piece, slot = sets_one }; end
                end
            end
        end
    end
    table.sort(out, function (a, b) return a.set:lower() < b.set:lower(); end);
    return out;
end
-- a copy of t with each miss fixed (the piece in the slot the set had taken)
function GB.always_fix(t, misses)
    local t2 = GB.copy(t);
    for _, ms in ipairs(misses or GB.always_misses(t)) do
        local st = t2.sets[ms.set];
        if (st) then st.items[ms.slot] = ms.piece; end
    end
    return t2;
end
function GB.item_name(v) if (type(v) == 'table' and v.text) then return 'the ' .. v.text .. ' you named'; end return (type(v) == 'table') and v.Name or v; end
function GB.item_aug(v)
    if (type(v) ~= 'table' or v.Augment == nil) then return nil; end
    return (type(v.Augment) == 'table') and table.concat(v.Augment, ', ') or v.Augment;
end
function GB.group(t, key) for _, g in ipairs(t and t.groups or {}) do if (g.key == key) then return g; end end return nil; end
function GB.toggle(t, key) for _, x in ipairs(t and t.toggles or {}) do if (x.key == key) then return x; end end return nil; end
function GB.mode(t, key) for _, x in ipairs(t and t.modes or {}) do if (x.key == key) then return x; end end return nil; end

-- a condition as words ("Magic Burst on", "MP under 51%", "subjob NIN or DNC")
local OPW = { ['<'] = 'under', ['<='] = 'at most', ['>'] = 'over', ['>='] = 'at least', ['=='] = 'is' };
-- a long name list for people: the first three and how many more
function GB.short_list(l)
    if (#l <= 4) then return table.concat(l, ', '); end
    return ('%s, %s, %s and %d more'):format(l[1], l[2], l[3], #l - 3);
end

function GB.cond_text(c, t)
    if (type(c) ~= 'table') then return '?'; end
    if (type(c.label) == 'string') then return c.label; end   -- (a composite the importer named: "no shadows, Yonin up")
    local k = c.k;
    if (k == 'not') then
        local x = c.c;
        if (type(x) == 'table' and x.label == nil and (x.k == 'any' or x.k == 'all')) then
            local p = {};
            for _, y in ipairs(x.c or {}) do p[#p + 1] = GB.cond_text(y, t); end
            return (x.k == 'any' and 'none of: ' or 'not all of: ') .. table.concat(p, ', ');
        end
        if (type(x) == 'table' and x.k == 'toggle') then return GB.cond_text({ k = 'toggle', key = x.key, is = (x.is == false) }, t); end
        if (type(x) == 'table' and x.k == 'subjob') then return 'sub not ' .. table.concat(x.any or {}, ' / '); end
        return 'not ' .. GB.cond_text(x, t);
    end
    if (k == 'any' or k == 'all') then
        local p = {};
        for _, x in ipairs(c.c or {}) do p[#p + 1] = GB.cond_text(x, t); end
        return table.concat(p, k == 'any' and ' or ' or ' and ');
    end
    if (k == 'toggle') then local tg = GB.toggle(t, c.key); return ((tg and tg.label) or c.key) .. ((c.is == false) and ' off' or ' on'); end
    if (k == 'mode') then local m = GB.mode(t, c.key); return ((m and m.label) or c.key) .. ' ' .. tostring(c.is); end
    if (k == 'mode_tag') then local m = GB.mode(t, c.key); return ((m and m.label) or c.key) .. ' is ' .. tostring(c.tag); end
    if (k == 'buff') then
        local BUFF_ID = { [66] = 'Copy Image', [444] = 'Copy Image (2)', [445] = 'Copy Image (3)', [446] = 'Copy Image (4+)' };
        return tostring(BUFF_ID[c.name] or c.name) .. ((c.is == false) and ' down' or ' up');
    end
    if (k == 'buff_sum') then
        local p = {};
        for _, x in ipairs(c.parts or {}) do p[#p + 1] = x.name .. ' ' .. tostring(x.v) .. (x.each and ' each' or ''); end
        return 'estimate ' .. (OPW[c.op] or c.op or '') .. ' ' .. tostring(c.v) .. ' (' .. table.concat(p, ', ') .. ')';
    end
    if (k == 'time') then return ('game time %02d:00 to %02d:00'):format(c.from or 0, c.to or 0); end
    if (k == 'mpp') then return 'MP ' .. (OPW[c.op] or c.op or '') .. ' ' .. tostring(c.v) .. '%'; end
    if (k == 'hpp') then return 'HP ' .. (OPW[c.op] or c.op or '') .. ' ' .. tostring(c.v) .. '%'; end
    if (k == 'tp') then return 'TP ' .. (OPW[c.op] or c.op or '') .. ' ' .. tostring(c.v); end
    if (k == 'status') then return 'status ' .. tostring(c.is); end
    if (k == 'subjob') then return 'sub ' .. table.concat(c.any or {}, ' or '); end
    if (k == 'worn') then return tostring(c.item) .. ' in ' .. ((c.slot == 'either') and 'a hand' or tostring(c.slot)); end
    if (k == 'name') then return c.any and GB.short_list(c.any) or tostring(c.is); end
    if (k == 'name_has') then return 'a name with ' .. tostring(c.is); end
    if (k == 'new_target') then return 'the first ' .. tostring(c.v or 6) .. ' s on a new target'; end
    if (k == 'family') then return tostring(c.is) .. ' family'; end
    if (k == 'skill') then return tostring(c.is); end
    if (k == 'type') then return tostring(c.is); end
    if (k == 'element') then return tostring(c.is); end
    if (k == 'dist') then return 'target ' .. (OPW[c.op] or c.op or '') .. ' ' .. tostring(c.v) .. ' yalms'; end
    if (k == 'obi') then
        return ({ both = 'day and weather match', either = 'day or weather match', one = 'day or weather, not both', none = 'no day or weather' })[c.is] or 'day / weather';
    end
    if (k == 'pet') then
        if (c.is == false) then return 'no pet'; end
        return 'pet ' .. tostring(c.name or 'out') .. (c.status and (' and ' .. tostring(c.status):lower()) or '');
    end
    if (k == 'text') then
        if (c.is == false) then return 'no ' .. tostring(c.key) .. ' named'; end
        return tostring(c.key) .. ((c.is ~= nil) and (' is ' .. tostring(c.is)) or ' named');
    end
    return k;
end

-- MATCH as a sentence and its kind: ('Every spell', 'ANY'), ('The spell is Impact', 'SPELL'), ...
function GB.match_text(r)
    local m = r.match or {};
    if (#m == 0) then return 'Anything', 'ANY'; end
    local c = m[1];
    if (c.k == 'name') then
        if (c.any) then return 'One of ' .. GB.short_list(c.any), 'NAMES'; end
        return 'It is ' .. tostring(c.is), 'NAME';
    end
    if (c.k == 'family') then return 'The ' .. tostring(c.is) .. ' family', 'FAMILY'; end
    if (c.k == 'skill') then return tostring(c.is), 'SKILL'; end
    if (c.k == 'type') then return tostring(c.is), 'TYPE'; end
    return GB.cond_text(c), 'MATCH';
end

-------------------------------------------------------------------------------- Try it
-- what a spell is, for Try it's picker (the game's resources when there are, else this short list)
GB.SPELLS = {
    { 'Fire VI', 'Elemental Magic', 'Fire', 'Black Magic' }, { 'Thunder VI', 'Elemental Magic', 'Thunder', 'Black Magic' },
    { 'Blizzard VI', 'Elemental Magic', 'Ice', 'Black Magic' }, { 'Firaja', 'Elemental Magic', 'Fire', 'Black Magic' },
    { 'Impact', 'Elemental Magic', 'Dark', 'Black Magic' }, { 'Death', 'Dark Magic', 'Dark', 'Black Magic' },
    { 'Aspir III', 'Dark Magic', 'Dark', 'Black Magic' }, { 'Drain III', 'Dark Magic', 'Dark', 'Black Magic' },
    { 'Stun', 'Dark Magic', 'Thunder', 'Black Magic' }, { 'Sleepga II', 'Enfeebling Magic', 'Dark', 'Black Magic' },
    { 'Cure IV', 'Healing Magic', 'Light', 'White Magic' }, { 'Haste', 'Enhancing Magic', 'Wind', 'White Magic' },
    { 'Utsusemi: Ni', 'Ninjutsu', 'Water', 'Ninjutsu' },
};
GB.ELEMENTS = { 'None', 'Fire', 'Ice', 'Wind', 'Earth', 'Thunder', 'Water', 'Light', 'Dark' };

-- S: { job, sub, spell = { name, skill, element, type }, moment = 'precast'|'midcast'|'engaged'|..., toggles = { key = true },
--      modes = { key = value }, groups_off = { key = true }, day, weather, dist, mpp, buffs = { name = true }, status }
-- Returns { fired = { {i, rule} }, skipped = { {i, rule, why} }, worn = { slot = item }, src = { slot = rule index },
--           base = { slot = item } (what was on before the moment), notes, err }
function GB.try(t0, S)
    local job = S.job or (t0 and t0.job);
    local t = GB.copy(t0);   -- (the engine adds its own keys to what it loads: never the page's table)
    local W = {
        worn = {}, printed = {}, buffs = S.buffs or {}, pet = nil,
        player = { MainJob = job, SubJob = S.sub or 'RDM', Status = (S.status or 'Idle'), MPP = S.mpp or 80, HPP = 100, TP = S.tp or 0 },
        env = { WeatherElement = S.weather or 'None', DayElement = S.day or 'None', Area = 'Try' },
        target = { Distance = S.dist or 10 },
        files = { [CD .. 'builder\\switch.lua'] = { [job] = 'builder' }, [CD .. 'builder\\' .. job .. '.rules.lua'] = t },
    };
    local P, err = instance(W);
    if (P == nil) then return { err = err }; end
    local okl, el = pcall(P.OnLoad);
    if (not okl) then return { err = tostring(el) }; end
    if (P.HandleDefault == nil) then return { err = W.printed[#W.printed] or 'the rules did not load' }; end
    local st = P._gb.state;
    for k, v in pairs(S.toggles or {}) do st.toggles[k] = v; end
    for k, v in pairs(S.modes or {}) do st.modes[k] = v; end
    for k, v in pairs(S.groups_off or {}) do st.groups_off[k] = v; end
    -- what is on before the moment: the default (idle) pass, its mode weapons
    for _, m in ipairs(t.modes or {}) do
        local cur = st.modes[m.key];
        for _, v in ipairs(m.values or {}) do if (v.key == cur and v.set and t.sets[v.set]) then for s, x in pairs(t.sets[v.set].items) do W.worn[s] = x; end end end
    end
    local mom = S.moment or 'midcast';
    local status = (mom == 'engaged') and 'Engaged' or ((mom == 'resting') and 'Resting' or 'Idle');
    W.player.Status = status;
    pcall(P.HandleDefault);
    local base = {};
    for s, v in pairs(W.worn) do base[s] = v; end
    local fired, skipped, src, cur = {}, {}, {}, nil;
    local index = {};
    for i, r in ipairs(t.rules) do index[r] = i; end
    P._gb.on_rule = function (r) fired[#fired + 1] = { index[r], r }; cur = index[r]; end
    P._gb.on_skip = function (r, why) skipped[#skipped + 1] = { index[r], r, why }; end
    W.on_equip = function (slot) src[slot] = cur; end
    local sp = S.spell or {};
    W.action = { Name = sp.name or sp[1], Skill = sp.skill or sp[2], Element = sp.element or sp[3], Type = sp.type or sp[4] or 'Spell' };
    local h = ({ precast = 'HandlePrecast', midcast = 'HandleMidcast', ability = 'HandleAbility', weaponskill = 'HandleWeaponskill',
        item = 'HandleItem', preshot = 'HandlePreshot', midshot = 'HandleMidshot' })[mom];
    local ok, e;
    if (h) then
        if (mom == 'midcast') then pcall(P.HandlePrecast); fired, skipped, src = {}, {}, {}; end
        ok, e = pcall(P[h]);
    else
        fired, skipped, src = {}, {}, {};
        if (mom == 'pet') then W.pet_action = { Name = W.action.Name }; end   -- (Try it on a pet move: the move is the spell's name)
        ok, e = pcall(P.HandleDefault);
        W.pet_action = nil;
    end
    P._gb.on_rule, P._gb.on_skip = nil, nil;
    local worn = {};
    for s, v in pairs(W.worn) do worn[s] = v; end
    -- (rules of other moments are not "skipped": only this moment's)
    return { fired = fired, skipped = skipped, worn = worn, src = src, base = base, notes = W.printed, err = (not ok) and tostring(e) or nil };
end

-- why, in words, for a skipped rule
function GB.why_text(t, r, why)
    if (why[1] == 'off') then return 'switched off'; end
    if (why[1] == 'group_off') then local g = GB.group(t, why[2]); return ((g and g.label) or why[2]) .. ' rules are off'; end
    if (why[1] == 'group_done') then local g = GB.group(t, why[2]); return 'an earlier ' .. ((g and g.label) or why[2]) .. ' rule won'; end
    local list = (why[1] == 'match') and r.match or r.cond;
    local c = list and list[why[2]];
    return 'not: ' .. GB.cond_text(c, t);
end

-------------------------------------------------------------------------------- Save as set
GB.capture_at = nil;
-------------------------------------------------------------------------------- tray tiles (Onzozo: "my toggles ... Spaekona,
-- Kraken Club modes ... able to be put in the hotbar"). A tile is a plain command slot (xi_pages 'cmd', saved as any
-- other), its line the job profile's own word through LuAshitacast ("/lac fwd spaekona"), so it works with the job's
-- own profile and with the builder alike. What a line is (a toggle, a mode's cycle, a mode's value) is read back from
-- the rules file by its words, so nothing new is saved in the tray. Its state: the builder's builder/state.lua (asked
-- with /lac fwd gbstate after a tap, while the builder runs), else what the taps made of the file's defaults.
local function word(l) return (type(l) == 'table') and l[1] or l; end
-- (12-11l) a job's gear modes when the builder does not run it: the hand profile's own Cfg block (Modes / Toggles: the
-- converted profiles' "/lac fwd mode <group> <value>" and "/lac fwd toggle <name>"), else the job band's GEAR tiles
-- (xi_gear_hand: the bespoke profiles' words). Read as data only (no code from the profile runs); 30 s cache.
local function cfg_block(src)
    if (type(src) ~= 'string') then return nil; end
    src = '\n' .. src;
    local a = src:find('\nlocal Cfg = {', 1, true);
    if (a == nil) then return nil; end
    local i, depth, q = src:find('{', a, true), 0, nil;
    local j = i;
    while (j <= #src) do
        local ch = src:sub(j, j);
        if (q) then
            if (ch == '\\') then j = j + 1; elseif (ch == q) then q = nil; end
        elseif (ch == "'" or ch == '"') then q = ch;
        elseif (ch == '-' and src:sub(j, j + 1) == '--') then local e = src:find('\n', j, true); j = (e or #src) - 0;
        elseif (ch == '{') then depth = depth + 1;
        elseif (ch == '}') then depth = depth - 1; if (depth == 0) then return GB.load_table('return ' .. src:sub(i, j), 'Cfg'); end end
        j = j + 1;
    end
    return nil;
end
local function nice(v) return (tostring(v):gsub('_', ' ')); end
function GB.from_cfg(cfg)
    if (type(cfg) ~= 'table') then return nil; end
    local t = { modes = {}, toggles = {}, from = 'profile' };
    local gs = {};
    for g, list in pairs(type(cfg.Modes) == 'table' and cfg.Modes or {}) do if (type(list) == 'table' and #list > 0) then gs[#gs + 1] = g; end end
    table.sort(gs);
    for _, g in ipairs(gs) do
        local m = { key = g, label = nice(g), bare = false, default = cfg.Modes[g][1], values = {} };
        for _, v in ipairs(cfg.Modes[g]) do m.values[#m.values + 1] = { key = tostring(v), label = nice(v) }; end
        t.modes[#t.modes + 1] = m;
    end
    local ts = {};
    for k, v in pairs(type(cfg.Toggles) == 'table' and cfg.Toggles or {}) do ts[#ts + 1] = k; end
    table.sort(ts);
    for _, k in ipairs(ts) do t.toggles[#t.toggles + 1] = { key = k, label = nice(k), default = cfg.Toggles[k] == true }; end
    return t;
end
function GB.from_hand(list)
    if (type(list) ~= 'table' or #list == 0) then return nil; end
    local t = { modes = {}, toggles = {}, from = 'band' };
    local by = {};
    for _, e in ipairs(list) do
        if (type(e) == 'table' and type(e.line) == 'string') then
            if (e.kind == 'cycle') then   -- (each tap steps the profile to its next value: one tile)
                local m = { key = e.label or e.line, label = e.label or e.line, cmd = e.line:lower(), bare = false, default = e.default, values = {}, notiles = true };
                for _, v in ipairs(e.values or {}) do m.values[#m.values + 1] = { key = tostring(v), label = tostring(v) }; end
                t.modes[#t.modes + 1] = m;
            elseif (e.kind == 'toggle' or e.group == nil) then
                t.toggles[#t.toggles + 1] = { key = e.line, label = e.label or e.line, line = e.line:lower(), cmd = e.line:lower(), default = e.default == true, item = e.item };
            else
                local m = by[e.group];
                if (m == nil) then m = { key = e.group, label = e.group, cycle = false, values = {} }; by[e.group] = m; t.modes[#t.modes + 1] = m; end
                m.values[#m.values + 1] = { key = e.line, label = e.label or e.line, line = e.line:lower(), item = e.item };
                if (e.default == true) then m.default = e.line; end
            end
        end
    end
    return t;
end
local okH, HAND = pcall(require, 'xi_gear_hand');
if (not okH or type(HAND) ~= 'table') then HAND = {}; end
GB.HAND = HAND;
GB.pcache = {};
function GB.profile_gear(job, now)
    now = now or os.clock();
    local c = GB.pcache[job];
    if (c and c.dir == GB.dir and now - c.at < 30) then return c.t; end
    local t = nil;
    if (GB.dir) then t = GB.from_cfg(cfg_block(GB.read(GB.paths(job).profile))); end
    if (t == nil or (#t.modes == 0 and #t.toggles == 0)) then t = GB.from_hand(GB.HAND[job]);
    elseif (type(GB.HAND[job]) == 'table') then   -- (a profile's mode value the band also names: its label, its item)
        local by = {};
        for _, e in ipairs(GB.HAND[job]) do if (type(e) == 'table' and e.line) then by[e.line:lower()] = e; end end
        for _, m in ipairs(t.modes) do for _, v in ipairs(m.values) do
            local e = by[('mode ' .. m.key .. ' ' .. v.key):lower()];
            if (e) then v.label, v.item = e.label or v.label, e.item; end
        end end
    end
    GB.pcache[job] = { t = t, at = now, dir = GB.dir };
    return t;
end
-- the gear table Full UI shows for a job: the builder's rules while it runs the job, else the profile's (or band's)
function GB.gear_table(job)
    if (GB.switched(job)) then return (GB.load(job)); end
    return GB.profile_gear(job);
end

-- the slots a job's file offers: toggles, each mode's cycle (unless cycle = false), each mode's values
function GB.gear_slots(job)
    local t = GB.gear_table(job);
    local out = {};
    if (type(t) ~= 'table') then return out; end
    for _, tg in ipairs(t.toggles or {}) do
        local w = word(tg.cmd) or ('toggle ' .. tg.key:lower());
        if (tg.cmd == nil) then w = tg.line or ('toggle ' .. tg.key:lower()); end
        out[#out + 1] = { k = 'cmd', name = (tg.label or tg.key):sub(1, 24), line = '/lac fwd ' .. w, sec = 'Toggles' };
    end
    for _, m in ipairs(t.modes or {}) do
        local w = word(m.cmd) or ('mode ' .. m.key:lower());
        if (m.cycle ~= false) then out[#out + 1] = { k = 'cmd', name = ((m.label or m.key) .. ': next'):sub(1, 24), line = '/lac fwd ' .. w, sec = m.label or m.key }; end
        for _, v in ipairs(m.notiles and {} or m.values or {}) do
            local line = (m.bare ~= false) and ('/lac fwd ' .. v.key) or ('/lac fwd ' .. w .. ' ' .. v.key);   -- (w: its word, or "mode <key>")
            if (v.line) then line = '/lac fwd ' .. v.line; end   -- (a band's own words)
            out[#out + 1] = { k = 'cmd', name = (v.label or v.key):sub(1, 24), line = line, sec = m.label or m.key };
        end
    end
    return out;
end
-- a command line's gear meaning for a job: { kind = 'toggle'|'cycle'|'value', key, val, label } or nil
GB.gear_memo = {};
function GB.gear_of(job, line)
    if (job == nil or type(line) ~= 'string') then return nil; end
    local t = GB.gear_table(job);
    if (type(t) ~= 'table') then return nil; end
    local mk = job .. '\0' .. line;
    local c = GB.gear_memo[mk];
    if (c and c.t == t) then return c.g; end
    local g = nil;
    local ws = {};
    local rest = line:lower():match('^/lac%s+fwd%s+(.-)%s*$');
    for x in (rest or ''):gmatch('%S+') do ws[#ws + 1] = x; end
    local a, b, c3 = ws[1], ws[2], ws[3];
    local whole = table.concat(ws, ' ');
    for _, tg in ipairs(t.toggles or {}) do
        if (g == nil and tg.line and tg.line == whole) then g = { kind = 'toggle', key = tg.key, label = tg.label or tg.key, def = tg.default == true }; end
    end
    for _, m in ipairs(t.modes or {}) do
        for _, v in ipairs(m.values or {}) do
            if (g == nil and v.line and v.line == whole) then g = { kind = 'value', key = m.key, val = v.key, label = v.label or v.key, m = m }; end
        end
    end
    if (g == nil and a and #ws <= 3) then
        local function has(l, x) if (type(l) ~= 'table') then return l ~= nil and l:lower() == x; end for _, y in ipairs(l) do if (y:lower() == x) then return true; end end return false; end
        for _, tg in ipairs(t.toggles or {}) do
            if (g == nil and ((has(tg.cmd, a) and b == nil) or (a == 'toggle' and b == tg.key:lower() and c3 == nil))) then
                g = { kind = 'toggle', key = tg.key, label = tg.label or tg.key, def = tg.default == true };
            end
        end
        for _, m in ipairs(t.modes or {}) do
            if (g == nil) then
                local function val(x) if (x == nil) then return nil; end x = m.alias and m.alias[x] or x; for _, v in ipairs(m.values or {}) do if (v.key:lower() == x) then return v; end end end
                local by_mode = (a == 'mode' and b == m.key:lower());   -- "mode <key> [value]"
                local v;
                if (by_mode) then v = val(c3);
                elseif (c3 == nil and b == nil and m.bare ~= false) then v = val(a);
                elseif (c3 == nil and b and has(m.cmd, a)) then v = val(b); end
                if (v) then g = { kind = 'value', key = m.key, val = v.key, label = v.label or v.key, m = m };
                elseif ((by_mode and c3 == nil) or (b == nil and has(m.cmd, a))) then g = { kind = 'cycle', key = m.key, label = m.label or m.key, m = m }; end
            end
        end
    end
    GB.gear_memo[mk] = { t = t, g = g };
    return g;
end
GB.shadow = {};   -- [job] = { toggles = {}, modes = {} } what the taps made of the defaults (the job profile runs)
local function shadow(job)
    local sh = GB.shadow[job];
    if (sh == nil) then sh = { toggles = {}, modes = {} }; GB.shadow[job] = sh; end
    return sh;
end
local live = { at = -1 };
local function engine_state(job, now)
    if (now - live.at < 1 and live.job == job) then return live.st; end
    live.at, live.job = now, job;
    local st = GB.load_table(GB.read(GB.join(GB.dir or '', 'builder/state.lua')), 'state.lua');
    live.st = (type(st) == 'table' and st.job == job) and st or nil;
    return live.st;
end
local function mode_now(job, m, st)
    local v = (st and st.modes and st.modes[m.key]) or shadow(job).modes[m.key] or m.default;
    return v;
end
-- -> text (a mode's value / On / Off), on (a toggle on, a value the mode holds)
function GB.gear_state(job, g, now)
    local st = GB.switched(job) and engine_state(job, now or os.clock()) or nil;
    if (g.kind == 'toggle') then
        local on = st and st.toggles and st.toggles[g.key];
        if (on == nil) then on = shadow(job).toggles[g.key]; end
        if (on == nil) then on = g.def; end
        return on and 'On' or 'Off', on == true;
    end
    if (g.kind == 'value' and GB.worn_fn) then   -- (12-11l) a weapon set: lit while its item is the one in hand
        for _, v in ipairs(g.m.values or {}) do
            if (v.key == g.val and type(v.item) == 'table' and v.item.slot) then
                local ok, nm = pcall(GB.worn_fn, v.item.slot);
                if (ok and nm ~= nil) then local on = (tostring(nm):lower() == tostring(v.item.name):lower()); return on and 'On' or '', on; end
            end
        end
    end
    local cur = mode_now(job, g.m, st);
    if (g.kind == 'value') then return (cur == g.val) and 'On' or '', cur == g.val; end
    for _, v in ipairs(g.m.values or {}) do if (v.key == cur) then return v.label or v.key, true; end end
    return tostring(cur or ''), false;
end
-- after a tile's line ran: what the taps make of the state; the builder is asked for its own
function GB.gear_ran(job, line, now)
    local g = GB.gear_of(job, line);
    if (g == nil) then return false; end
    local sh = shadow(job);
    local _, on = GB.gear_state(job, g, now);
    if (g.kind == 'toggle') then sh.toggles[g.key] = not on;
    elseif (g.kind == 'value') then sh.modes[g.key] = g.val;
    else
        local cur, vals = mode_now(job, g.m, GB.switched(job) and engine_state(job, now or os.clock()) or nil), g.m.values or {};
        for i, v in ipairs(vals) do if (v.key == cur) then sh.modes[g.key] = vals[i % #vals + 1].key; break; end end
        if (sh.modes[g.key] == nil and vals[1]) then sh.modes[g.key] = vals[1].key; end
    end
    if (GB.switched(job)) then live.at = -1; return true, '/lac fwd gbstate'; end
    return true;
end

-- ask the engine for what is worn (its augment strings are LuAshitacast's own); GB.capture_poll reads the answer
function GB.capture_request(now)
    GB.ensure_dir();   -- (the engine writes builder/worn.lua: its folder must be there)
    GB.capture_at = now or os.time();
    -- (r17n) only a loaded engine answers gbcapture; else no line is sent and the page reads the names at once
    if (GB.cmd and GB.gb_loaded() and GB.lac.run and GB.lac.run.ok) then pcall(GB.cmd, '/lac fwd gbcapture'); return true; end
    if (GB.cmd and GB.lac.prof_seq == 0) then pcall(GB.cmd, '/lac fwd gbcapture'); return true; end   -- (not known: ask, as before)
    return false;
end
-- the engine's builder/worn.lua once it is newer than the request: { items = { Slot = item } } or nil
function GB.capture_poll()
    if (GB.capture_at == nil) then return nil; end
    local t = GB.load_table(GB.read(GB.paths('X').worn), 'worn.lua');
    if (type(t) == 'table' and type(t.items) == 'table' and (t.at or 0) >= GB.capture_at - 2) then GB.capture_at = nil; return t; end
    return nil;
end
-- without the engine: the names worn now (G.worn), and the slots whose item carries an augment it can't read here
function GB.worn_by_name(worn_fn)
    local items, unsure = {}, {};
    for g = 0, 15 do
        local w = worn_fn and worn_fn(g);
        if (w and w.name and w.name ~= '') then
            local slot = GB.FROM_GAME[g];
            items[slot] = w.name;
            if (w.aug) then unsure[slot] = true; end
        end
    end
    return { items = items, unsure = unsure };
end

-- a name for a new set that is not taken ("Set 3")
function GB.free_name(t, base)
    base = base or 'Set';
    if (t.sets[base] == nil) then return base; end
    for i = 2, 999 do if (t.sets[base .. ' ' .. i] == nil) then return base .. ' ' .. i; end end
    return base .. ' ' .. os.time();
end



-------------------------------------------------------------------------------- (r17n) on and off for a job, from the page
-- Onzozo's BST (2026-12-08): the page could make sets but had no way to switch the builder on, the character's folder had
-- no engine (part G writes only Rinna's), and the page said "Runs after /lac load GearBuilder." whatever LuAshitacast was
-- running. Now:
--   * Full UI ships the engine (addons/fullui/GearBuilder.lua, the bundle's 1b3649cc byte for byte); turning the
--     builder on copies it into the character's folder when that has none (one there is never written over);
--   * builder/switch.lua is written from the page (data only, the other jobs kept);
--   * the page sends /lac load GearBuilder (or /lac load, back to the job's own profile) through the command queue,
--     as a typed line, and again after a job change while the job is switched on (GB.tick);
--   * what runs is read from what LuAshitacast and the engine SAY in the chat log (GB.on_line), never assumed from the
--     switch file: "[LuAshitacast] Loaded profile: X", "Profile not found matching: X", "[Builder] BST: 12 rules, 5
--     sets.", "[Builder] BST: the job profile is running (why).", "[Builder] No rules (why) and the job profile did not
--     load: ...". Until one of those lines is seen the page says it does not know.
-- Never a job profile written: the only files written here are GearBuilder.lua (only when absent) and builder/*.lua.
function GB.ship_path()
    if (GB.ship) then return GB.ship; end
    return ((xi and xi.info and xi.info.root) or '') .. 'addons/fullui/GearBuilder.lua';
end
function GB.engine_file() return GB.dir and GB.join(GB.dir, 'GearBuilder.lua') or nil; end
function GB.engine_here() local p = GB.engine_file(); return p ~= nil and GB.read(p) ~= nil; end

-- the engine into the character's folder, only when it has none -> ok, what ('there' | 'added') or why not
function GB.install_engine()
    local dest = GB.engine_file();
    if (dest == nil) then return false, 'no character yet'; end
    if (GB.read(dest) ~= nil) then return true, 'there'; end
    local src = GB.read(GB.ship_path());
    if (src == nil) then return plain_fail("Full UI's copy of the engine is missing (addons/fullui/GearBuilder.lua)", GB.ship_path()); end
    if (not GB.ensure_dir()) then return plain_fail('the Gear Builder folder could not be made on this device', GB.dir); end
    local ok, e = write(dest, src);
    if (not ok) then return plain_fail('the engine could not be written on this device', e); end
    if (GB.read(dest) ~= src) then return plain_fail('the engine did not read back the same', dest); end
    GB.forget_engine();
    log('engine added');
    return true, 'added';
end

-- builder/switch.lua: { JOB = 'builder' } (no file: every job off) -> table, or nil and why (a file that does not read)
function GB.read_switch()
    local src = GB.read(GB.paths('X').switch);
    if (src == nil) then return {}; end
    local t, err = GB.load_table(src, 'switch.lua');
    if (t == nil) then return nil, err; end
    return t;
end
function GB.set_switch(job, on)
    if (GB.dir == nil or job == nil) then return false, 'no character yet'; end
    local sw, err = GB.read_switch();
    if (sw == nil) then return false, 'builder/switch.lua does not read (' .. GB.plain(err) .. '), so it was not changed'; end
    sw[job] = on and 'builder' or nil;
    if (not GB.ensure_dir()) then return plain_fail('the Gear Builder folder could not be made on this device', GB.dir); end
    local p = GB.paths(job);
    local s = GB.dump(sw, "Gear Builder: the jobs that run their builder/<JOB>.rules.lua (a job left out runs its own profile). Data only. Saved by Full UI.");
    local ok, e = write(p.switch .. '.tmp', s);
    if (not ok) then return plain_fail('the switch file could not be written on this device', e); end
    local moved = os.rename(p.switch .. '.tmp', p.switch);
    if (not moved) then os.remove(p.switch); moved = os.rename(p.switch .. '.tmp', p.switch); end
    if (not moved) then
        local okw, ew = write(p.switch, s);
        os.remove(p.switch .. '.tmp');
        if (not okw) then return plain_fail('the switch file could not be written on this device', ew); end
    end
    if (GB.switched(job) ~= (on == true)) then return plain_fail('the switch file did not read back', p.switch); end
    log(('switch: %s %s'):format(job, on and 'builder' or 'its own profile'));
    return true;
end

-- what LuAshitacast and the engine said last (chat lines, cleaned of colour codes)
GB.lac = { seq = 0, profile = nil, prof_seq = 0, prof_at = nil, notfound = nil, run = nil };
GB.pend = nil;   -- { kind = 'on' | 'off' | 'load', job, at, seq } a command we sent, waiting for LuAshitacast's line
function GB.on_line(text, now)
    if (type(text) ~= 'string') then return nil; end
    now = now or os.clock();
    local L = GB.lac;
    text = text:gsub('^%[%d+:%d+:?%d*%]%s*', '');
    local body = text:match('^%[LuAshitacast%]%s*(.*)$');
    if (body) then
        local f = body:match('^Loaded profile:%s*(.-)%s*$');
        local nf = (f == nil) and body:match('^Profile not found matching:%s*(.-)%s*$') or nil;
        if (f == nil and nf == nil) then return nil; end
        L.seq = L.seq + 1;
        L.profile, L.notfound, L.prof_seq, L.prof_at, L.run = f, nf, L.seq, now, nil;
        log(f and ('LuAshitacast loaded ' .. f) or ('LuAshitacast: no profile for ' .. nf));
        return f and 'loaded' or 'notfound';
    end
    body = text:match('^%[Builder%]%s*(.*)$');
    if (body == nil) then return nil; end
    local j, nr, ns = body:match('^(%u%u%u): (%d+) rules, (%d+) sets%.');
    local run;
    if (j) then run = { job = j, ok = true, rules = tonumber(nr), sets = tonumber(ns) };
    else
        local j2, why = body:match('^(%u%u%u): the job profile is running %((.*)%)%.?$');
        if (j2) then run = { job = j2, ok = false, why = why };
        else
            local why3 = body:match('^No rules %((.-)%) and the job profile did not load');
            if (why3) then run = { ok = false, why = why3, noprof = true };
            elseif (body:match('^The job profile did not load')) then run = { ok = false, why = 'its job profile has an error', noprof = true }; end
        end
    end
    if (run == nil) then return nil; end
    L.seq = L.seq + 1;
    run.seq, run.at = L.seq, now;
    L.run = run;
    log('builder said: ' .. body:sub(1, 120));
    return run.ok and 'running' or 'fallback';
end

local function is_gb(f) return type(f) == 'string' and f:lower():match('^gearbuilder') ~= nil; end
-- GearBuilder.lua is what LuAshitacast last loaded (or nothing was said: then assume it may be, as before r17n)
function GB.gb_loaded() return GB.lac.prof_seq == 0 or is_gb(GB.lac.profile); end
-- the page's line on what runs for this job now: { state, text, col ('green' | 'orange' | 'red' | 'gray'), act, act_label }
--   state: 'builder' (the rules run) | 'inside' (GearBuilder.lua is loaded, the job profile runs inside it) |
--          'job' (the job's own profile) | 'none' (nothing loaded) | 'wait' (we asked; no answer yet) |
--          'silent' (we asked, LuAshitacast never answered) | 'unknown' (nothing said since Full UI started)
--   act: what the one button does: 'on' | 'off' | 'load' | 'check' | nil
function GB.live(job, now)
    now = now or os.clock();
    local L = GB.lac;
    local sw = job and GB.switched(job) or false;
    local J = job or 'this job';
    local pd = GB.pend;
    if (pd and L.seq > pd.seq) then
        -- (answered: the load line came; for 'on', the builder's own line follows it at once, give it 2 s)
        if (pd.kind ~= 'on' or (L.run and L.run.seq > pd.seq) or now - (L.prof_at or now) > 2) then GB.pend = nil; pd = nil; end
    end
    if (pd and now - pd.at < 6) then
        return { state = 'wait', col = 'gray', text = (pd.kind == 'off') and ('Asked LuAshitacast to load ' .. J .. "'s own profile...")
            or 'Asked LuAshitacast to load Gear Builder...' };
    end
    if (pd) then
        return { state = 'silent', col = 'red', act = (pd.kind == 'off') and 'off' or 'load', act_label = 'Send again',
            text = 'LuAshitacast did not answer "' .. ((pd.kind == 'off') and '/lac load' or '/lac load GearBuilder') .. '". Is LuAshitacast loaded?' };
    end
    if (L.prof_seq == 0) then
        return { state = 'unknown', col = 'gray', act = sw and 'load' or 'check', act_label = sw and 'Load it now' or 'Check',
            text = sw and ('Switched on for ' .. J .. '. Not known if it runs: LuAshitacast has said nothing since Full UI started.')
                or 'Not known what runs: LuAshitacast has said nothing since Full UI started.' };
    end
    if (L.notfound) then
        return { state = 'none', col = sw and 'red' or 'orange', act = sw and 'load' or 'on', act_label = sw and 'Load Gear Builder' or 'Use Gear Builder',
            text = 'LuAshitacast found no profile (' .. tostring(L.notfound) .. '): nothing changes your gear.' };
    end
    if (is_gb(L.profile)) then
        local r = L.run;
        if (r and r.ok and r.job == job) then
            return { state = 'builder', col = 'green', act = 'off', act_label = 'Use ' .. J .. '.lua',
                text = ('Active: Gear Builder runs %s now (%d rules, %d sets).'):format(J, r.rules or 0, r.sets or 0) };
        end
        if (r and r.ok) then
            return { state = 'other', col = 'orange', act = sw and 'load' or 'check', act_label = sw and 'Load it now' or 'Check',
                text = 'Gear Builder last said it runs ' .. tostring(r.job) .. ', not ' .. J .. '.' };
        end
        if (r and r.noprof) then
            return { state = 'none', col = sw and 'red' or 'orange', act = sw and 'load' or 'on', act_label = sw and 'Load it again' or 'Use Gear Builder',
                text = ('Gear Builder is loaded but runs nothing for %s (%s) and there is no %s.lua.'):format(J, tostring(r.why), J) };
        end
        if (r and r.job == job and r.why ~= 'switched off') then
            return { state = 'inside', col = 'red', act = 'load', act_label = 'Load it again',
                text = ('Gear Builder fell back to %s.lua: %s'):format(J, GB.plain(r.why)) };
        end
        if (sw and now - (L.prof_at or now) < 3) then return { state = 'wait', col = 'gray', text = 'Gear Builder loaded; waiting for its line...' }; end
        if (sw) then
            return { state = 'inside', col = 'orange', act = 'load', act_label = 'Load it again',
                text = 'GearBuilder.lua is loaded but has not said it runs ' .. J .. '.' };
        end
        return { state = 'inside', col = 'gray', act = 'on', act_label = 'Use Gear Builder',
            text = 'Off for ' .. J .. ': its own profile runs (inside GearBuilder.lua).' };
    end
    -- another profile: the job's own (or one Onzozo loaded by hand)
    local own = job and L.profile and L.profile:lower() == (job .. '.lua'):lower();
    if (sw) then
        return { state = 'job', col = 'orange', act = 'load', act_label = 'Load Gear Builder',
            text = ('Switched on for %s, but LuAshitacast runs %s.'):format(J, tostring(L.profile)) };
    end
    return { state = 'job', col = 'gray', act = 'on', act_label = 'Use Gear Builder',
        text = own and ('Off: ' .. J .. "'s own profile runs (" .. L.profile .. ').') or ('Off: LuAshitacast runs ' .. tostring(L.profile) .. '.') };
end

-- the page's button: on (engine in, switch on, load), off (switch off, the job's own profile), load (send the load
-- again), check (ask LuAshitacast to load what it would for the job, which makes it say) -> ok, why
function GB.act(kind, job, now)
    now = now or os.clock();
    if (job == nil or GB.dir == nil) then return false, 'no character yet'; end
    local line;
    if (kind == 'on') then
        if (GB.read(GB.paths(job).rules) == nil) then return false, 'save a set first: there is no rules file for ' .. job .. ' yet'; end
        local ok, why = GB.install_engine();
        if (not ok) then return false, why; end
        ok, why = GB.set_switch(job, true);
        if (not ok) then return false, why; end
        line = '/lac load GearBuilder';
    elseif (kind == 'off') then
        local ok, why = GB.set_switch(job, false);
        if (not ok) then return false, why; end
        line = '/lac load';
    elseif (kind == 'load') then
        if (not GB.engine_here()) then local ok, why = GB.install_engine(); if (not ok) then return false, why; end end
        line = '/lac load GearBuilder';
    elseif (kind == 'check') then line = '/lac load';
    else return false, 'unknown'; end
    GB.pend = { kind = kind, job = job, at = now, seq = GB.lac.seq };
    if (GB.cmd) then pcall(GB.cmd, line); end
    log(('%s for %s: sent %s'):format(kind, job, line));
    return true, line;
end

-- every frame (fullui's refresh): after a job change (and at the first job seen), a job switched on gets
-- /lac load GearBuilder once LuAshitacast has done its own load for the job (its line), or after 10 s without one. For
-- 20 s after, a later load of another profile (LuAshitacast's own, late) gets one more.
GB.tk = { job = nil };
function GB.tick(job, now)
    now = now or os.clock();
    local tk, L = GB.tk, GB.lac;
    if (job ~= tk.job) then GB.tk = { job = job, at = now, seq = L.seq, next = now + 1 }; return; end
    if (job == nil or GB.dir == nil or tk.over or now < (tk.next or 0)) then return; end
    tk.next = now + 0.5;
    if (tk.sent == nil) then
        if (not GB.switched(job)) then tk.over = true; return; end
        if (L.seq <= tk.seq and now - tk.at < 10) then return; end
        if (is_gb(L.profile) and L.prof_seq > tk.seq) then tk.sent = now; tk.seq2 = L.seq; return; end
        if (is_gb(L.profile) and L.run and L.run.ok and L.run.job == job) then tk.over = true; return; end   -- (already running it)
        if (not GB.engine_here()) then tk.over = true; log('job ' .. job .. ': switched on but no engine in the folder: not loaded'); return; end
        tk.sent, tk.seq2, tk.again = now, L.seq, 0;
        GB.pend = { kind = 'load', job = job, at = now, seq = L.seq };
        if (GB.cmd) then pcall(GB.cmd, '/lac load GearBuilder'); end
        log('job ' .. job .. ': switched on: sent /lac load GearBuilder');
        return;
    end
    if (now - tk.sent > 20) then tk.over = true; return; end
    if (L.prof_seq > (tk.seq2 or 0) and L.profile and not is_gb(L.profile) and (tk.again or 0) < 1 and GB.switched(job)) then
        tk.again = (tk.again or 0) + 1;
        tk.seq2 = L.seq;
        GB.pend = { kind = 'load', job = job, at = now, seq = L.seq };
        if (GB.cmd) then pcall(GB.cmd, '/lac load GearBuilder'); end
        log('job ' .. job .. ': LuAshitacast loaded ' .. tostring(L.profile) .. ' after ours: sent /lac load GearBuilder again');
    end
end

-------------------------------------------------------------------------------- (r17n) rules for a set, a rule's match, a set's name
-- a rule's name from what it does, for a rule still called by the page's own words ("New rule" or this)
function GB.auto_label(r)
    local m = r.match and r.match[1];
    if (m and m.k == 'name') then return m.any and GB.short_list(m.any) or tostring(m.is); end
    local w = {};
    for _, x in ipairs(r.when or {}) do w[#w + 1] = GB.MOMENT_LABEL[x] or x; end
    return (#w > 0) and table.concat(w, ', ') or 'New rule';
end
function GB.is_auto_label(r) return r.label == nil or r.label == 'New rule' or r.label == GB.auto_label(r); end
-- a new rule at the end that puts the set on at that moment -> t2, its index
function GB.rule_for_set(t, name, moment)
    local t2 = GB.copy(t);
    local n = #t2.rules + 1;
    local r = { id = 'u' .. os.time() .. '_' .. n, when = { moment }, equip = { name } };
    r.label = GB.auto_label(r);
    t2.rules[n] = r;
    return t2, n;
end
-- the rule's MATCH as names (none: anything); the label follows when it was the page's own
function GB.set_match(t, i, names)
    local t2 = GB.copy(t);
    local r = t2.rules[i];
    if (r == nil) then return nil; end
    local auto = GB.is_auto_label(t.rules[i]);
    if (names == nil or #names == 0) then r.match = nil;
    elseif (#names == 1) then r.match = { { k = 'name', is = names[1] } };
    else r.match = { { k = 'name', any = GB.copy(names) } }; end
    if (auto) then r.label = GB.auto_label(r); end
    return t2;
end
function GB.match_names(r)
    local m = r and r.match and r.match[1];
    if (m == nil or m.k ~= 'name') then return {}; end
    if (m.any) then return GB.copy(m.any); end
    return { m.is };
end
-- a set renamed everywhere it is used -> t2, or nil and why
function GB.rename_set(t, old, new)
    new = tostring(new or ''):gsub('[%c"\\]', ''):gsub('%s+', ' '):gsub('^%s+', ''):gsub('%s+$', '');
    if (new == '') then return nil, 'a set needs a name'; end
    if (#new > 32) then return nil, 'a name of 32 letters at most'; end
    if (t.sets[old] == nil) then return nil, 'no set ' .. tostring(old); end
    if (new == old) then return nil, 'the same name'; end
    for n in pairs(t.sets) do if (n:lower() == new:lower() and n ~= old) then return nil, 'there is a set ' .. n .. ' already'; end end
    local t2 = GB.copy(t);
    t2.sets[new], t2.sets[old] = t2.sets[old], nil;
    for _, r in ipairs(t2.rules) do
        for k, s in ipairs(r.equip or {}) do if (s == old) then r.equip[k] = new; end end
        if (r.weapons == old) then r.weapons = new; end
    end
    for _, m in ipairs(t2.modes or {}) do for _, v in ipairs(m.values or {}) do if (v.set == old) then v.set = new; end end end
    return t2, new;
end
-- the line that equips a set now (a name with a space in quotes: LuAshitacast splits its arguments on spaces)
function GB.equip_line(name)
    if (tostring(name):find('%s')) then return '/lac fwd set "' .. name .. '"'; end
    return '/lac fwd set ' .. name;
end

-- the other characters' rules files for this job (Onzozo's second character: copy the first one's as a start)
function GB.others(job)
    local out = {};
    if (GB.dir == nil or not (xi and xi.fs and xi.fs.list)) then return out; end
    local parent = GB.dir:gsub('[^/\\]+[/\\]$', '');
    local mine = GB.dir:match('([^/\\]+)[/\\]$');
    local ok, names = pcall(xi.fs.list, parent, true);
    if (not ok or type(names) ~= 'table') then return out; end
    table.sort(names);
    for _, n in ipairs(names) do
        if (n ~= mine and n:match('^[%w]+_%d+$')) then
            local p = GB.join(parent .. n .. '/', 'builder/' .. job .. '.rules.lua');
            if (GB.read(p) ~= nil) then out[#out + 1] = { who = n:match('^(.-)_%d+$'), path = p }; end
        end
    end
    return out;
end
function GB.copy_from(job, path)
    local t, err = GB.load_table(GB.read(path), job .. '.rules.lua');
    if (t == nil) then return false, GB.plain(err); end
    return GB.save(job, t, 'copied from ' .. (path:match('luashitacast[/\\]([^/\\]+)') or 'another character'));
end

-------------------------------------------------------------------------------- (easy) one card per situation
-- The Simple view's model: a situation is a set with a fixed name and the one rule that puts it on. "Put on the gear,
-- tap Save": the set is what is worn, the rule is made with it (tagged easy = key, so it is found again).
GB.EASY = {
    idle     = { title = 'Standing around', set = 'Idle', when = 'idle', tag = 'idle',
                 hint = 'In town and between fights: movement speed, refresh, defense.' },
    engaged  = { title = 'Fighting', set = 'Fighting', when = 'engaged', tag = 'engaged',
                 hint = 'Weapons out, hitting things: accuracy, attack, Store TP.' },
    ws       = { title = 'Weapon skills', set = 'Weapon skill', when = 'weaponskill', tag = 'ws',
                 hint = 'For the moment you use a weapon skill: strength, WS damage.' },
    pet      = { title = 'Pet moves', set = 'Pet move', when = 'pet', tag = 'pet',
                 hint = 'While your pet uses a move (Ready, Blood Pact): pet attack, pet accuracy.' },
    ranged   = { title = 'Shooting', set = 'Ranged', when = 'midshot', tag = 'ranged',
                 hint = 'While you shoot: ranged accuracy, ranged attack.' },
    fastcast = { title = 'Starting a spell', set = 'Fast cast', when = 'precast', tag = 'precast',
                 hint = 'As you press cast, so spells cast faster: Fast Cast.' },
    nuke     = { title = 'Black magic', set = 'Nuke', when = 'midcast', skill = 'Elemental Magic', tag = 'nuke',
                 hint = 'While a nuke casts: magic attack, magic burst.' },
    heal     = { title = 'Cures', set = 'Cure', when = 'midcast', skill = 'Healing Magic', tag = 'cure',
                 hint = 'While a cure casts: cure potency, MND.' },
    enhance  = { title = 'Buffs', set = 'Enhancing', when = 'midcast', skill = 'Enhancing Magic', tag = 'enhancing',
                 hint = 'While an enhancing spell casts: enhancing skill and duration.' },
    enfeeble = { title = 'Debuffs', set = 'Enfeebling', when = 'midcast', skill = 'Enfeebling Magic', tag = 'enfeebling',
                 hint = 'While an enfeeble casts: magic accuracy, enfeebling skill.' },
    dark     = { title = 'Dark magic', set = 'Dark', when = 'midcast', skill = 'Dark Magic', tag = 'dark',
                 hint = 'While dark magic casts: dark skill, magic accuracy.' },
    ninjutsu = { title = 'Ninjutsu', set = 'Ninjutsu', when = 'midcast', skill = 'Ninjutsu', tag = 'ninjutsu',
                 hint = 'While ninjutsu casts: ninjutsu skill, magic accuracy.' },
    song     = { title = 'Songs', set = 'Songs', when = 'midcast', skill = 'Singing', tag = 'song',
                 hint = 'While a song plays: song potency and duration.' },
    blue     = { title = 'Blue magic', set = 'Blue magic', when = 'midcast', skill = 'Blue Magic', tag = 'blue',
                 hint = 'While blue magic casts: blue skill, the spell\'s own stats.' },
    geo      = { title = 'Geomancy', set = 'Geomancy', when = 'midcast', skill = 'Geomancy', tag = 'geo',
                 hint = 'While a geo or indi spell casts: geomancy skill, duration.' },
    resting  = { title = 'Resting', set = 'Resting', when = 'resting', tag = 'resting',
                 hint = 'While you /heal: MP and HP back faster.' },
    ability  = { title = 'Job abilities', set = 'Abilities', when = 'ability', tag = 'ability',
                 hint = 'For the moment you use a job ability: its own boost.' },
};
GB.EASY_ORDER = { 'idle', 'engaged', 'ws', 'pet', 'ranged', 'fastcast', 'nuke', 'heal', 'enhance', 'enfeeble', 'dark',
    'ninjutsu', 'song', 'blue', 'geo', 'resting', 'ability' };
-- what each job needs first (the rest is under "More situations")
GB.EASY_JOB = {
    WAR = { 'idle', 'engaged', 'ws' }, MNK = { 'idle', 'engaged', 'ws' }, THF = { 'idle', 'engaged', 'ws' },
    SAM = { 'idle', 'engaged', 'ws' }, DNC = { 'idle', 'engaged', 'ws' }, PUP = { 'idle', 'engaged', 'ws', 'pet' },
    DRG = { 'idle', 'engaged', 'ws' }, DRK = { 'idle', 'engaged', 'ws', 'fastcast', 'dark' },
    BST = { 'idle', 'engaged', 'ws', 'pet' }, RNG = { 'idle', 'ranged', 'ws' }, COR = { 'idle', 'engaged', 'ws', 'ranged' },
    PLD = { 'idle', 'engaged', 'ws', 'fastcast', 'heal' }, RUN = { 'idle', 'engaged', 'ws', 'fastcast', 'enhance' },
    NIN = { 'idle', 'engaged', 'ws', 'fastcast', 'ninjutsu' }, BLU = { 'idle', 'engaged', 'ws', 'fastcast', 'blue' },
    BLM = { 'idle', 'fastcast', 'nuke', 'enfeeble', 'resting' }, WHM = { 'idle', 'fastcast', 'heal', 'enhance', 'enfeeble' },
    RDM = { 'idle', 'engaged', 'ws', 'fastcast', 'enfeeble', 'enhance', 'nuke' },
    SCH = { 'idle', 'fastcast', 'nuke', 'heal', 'enhance' }, SMN = { 'idle', 'fastcast', 'pet', 'resting' },
    BRD = { 'idle', 'fastcast', 'song' }, GEO = { 'idle', 'fastcast', 'geo', 'nuke' },
};
function GB.easy_keys(job, all)
    local base = GB.EASY_JOB[job or ''] or { 'idle', 'engaged', 'ws' };
    if (not all) then return base; end
    local out, seen = {}, {};
    for _, k in ipairs(base) do out[#out + 1] = k; seen[k] = true; end
    for _, k in ipairs(GB.EASY_ORDER) do if (not seen[k]) then out[#out + 1] = k; end end
    return out;
end
local function easy_match(r, e)
    local m = r.match;
    if (e.skill == nil) then return m == nil or #m == 0; end
    return m ~= nil and #m == 1 and m[1].k == 'skill' and m[1].is == e.skill;
end
-- the easy rule for a situation: the one tagged with it, else one that is exactly it (that moment, that set)
function GB.easy_rule_of(t, key)
    local e = GB.EASY[key];
    for i, r in ipairs(t and t.rules or {}) do if (r.easy == key) then return i, r; end end
    for i, r in ipairs(t and t.rules or {}) do
        if (#(r.when or {}) == 1 and r.when[1] == e.when and r.equip and r.equip[1] == e.set and easy_match(r, e)) then return i, r; end
    end
    return nil;
end
-- a MATCH that names the skill (not under a not: "Enfeebling Magic, or Dispel" counts)
local function names_skill(l, skill)
    for _, c in ipairs(l or {}) do
        if (type(c) == 'table') then
            if (c.k == 'skill' and c.is == skill) then return true; end
            if ((c.k == 'any' or c.k == 'all') and names_skill(c.c, skill)) then return true; end
        end
    end
    return false;
end
-- the other rules that already put gear on at that moment (the player's own: Save would go over them)
function GB.easy_others(t, key)
    local e = GB.EASY[key];
    local mine = GB.easy_rule_of(t, key);
    local out = {};
    for i, r in ipairs(t and t.rules or {}) do
        if (i ~= mine and r.off ~= true) then
            local at = false;
            for _, w in ipairs(r.when or {}) do if (w == e.when) then at = true; end end
            if (at and (e.skill == nil or names_skill(r.match, e.skill))) then out[#out + 1] = r.label or r.id; end
        end
    end
    return out;
end
-- what the card shows: { saved, pieces, set, rule (index), others = {labels} }
function GB.easy_state(t, key)
    local e = GB.EASY[key];
    local st = t and t.sets and t.sets[e.set];
    local ri = t and GB.easy_rule_of(t, key) or nil;
    return { saved = st ~= nil and ri ~= nil, pieces = st and GB.slot_count(st) or 0, set = e.set, rule = ri,
        others = t and GB.easy_others(t, key) or {}, set_only = st ~= nil and ri == nil };
end
-- t2 with the situation's set made from items (what is worn) and its rule there: -> t2
function GB.easy_put(t, key, items, job)
    local e = GB.EASY[key];
    local t2 = GB.copy(t or { format = 1, job = job, char = '', source = "started in Full UI's Gear Builder", sets = {}, rules = {} });
    t2.sets = t2.sets or {}; t2.rules = t2.rules or {};
    local old = t2.sets[e.set];
    local tags = old and GB.copy(old.tags or {}) or {};
    local has = false;
    for _, x in ipairs(tags) do if (x == e.tag) then has = true; end end
    if (not has) then tags[#tags + 1] = e.tag; end
    t2.sets[e.set] = { tags = tags, items = GB.copy(items or {}) };
    local i = GB.easy_rule_of(t2, key);
    if (i == nil) then
        local r = { id = 'e_' .. key, when = { e.when }, equip = { e.set }, easy = key, label = e.title };
        if (e.skill) then r.match = { { k = 'skill', is = e.skill } }; end
        -- (where it goes: an idle or fighting base first, so anything the player made later still goes over it)
        if (e.when == 'idle' or e.when == 'engaged' or e.when == 'resting') then table.insert(t2.rules, 1, r);
        else t2.rules[#t2.rules + 1] = r; end
    else t2.rules[i].easy = key; t2.rules[i].off = nil; end
    return t2;
end

-- the first-open walkthrough: seen once per character (builder/fullui_easy.lua; data only)
function GB.easy_seen()
    if (GB.easy_seen_mem) then return true; end
    if (GB.dir == nil) then return false; end
    local t = GB.load_table(GB.read(GB.join(GB.dir, 'builder/fullui_easy.lua')), 'fullui_easy.lua');
    GB.easy_seen_mem = type(t) == 'table' and t.tutorial == 1;
    return GB.easy_seen_mem;
end
function GB.mark_easy_seen()
    GB.easy_seen_mem = true;
    if (GB.dir == nil or not GB.ensure_dir()) then return false; end
    return write(GB.join(GB.dir, 'builder/fullui_easy.lua'), '-- Full UI Gear Builder: the walkthrough was seen.\nreturn { tutorial = 1 };\n');
end

return GB;
