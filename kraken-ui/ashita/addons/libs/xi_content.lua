--[[ xi_content.lua (fullui-sortie): the content layer. ONE framework for instanced content: Sortie first, and the
same pieces for Odyssey, Dynamis [D], Omen, Ambuscade, Vagary later (a data module each, no new drawing code).

What the framework does for every content module (no drawing here: xi_pg_content draws the page and the capsule,
xi_ui_map draws the landmarks):

  a run        starts when you zone into one of the module's areas, ends when you leave it. Kept in
               config/addons/fullui/<char>_content.lua so a reload, a crash or a disconnect inside keeps the
               clock, the count and the ticks (a run younger than its limit is picked up again).
  the clock    the module's limit from the moment you entered, corrected by the game's own lines
               ("Exiting in N minutes", "extended by N minutes"): the countdown the HUD shows.
  the count    the module's currency from its chat line (Gallimaufry: "... received N gallimaufry for a total of T.").
  items        the temporary items held (bag 3, read; and the obtain / lose lines) and every one held this run.
  objectives   the module's list (sector, kind, text). A tick comes from proof only: an item the objective gives
               (held now or this run), a line the module maps to it, or Onzozo's own tap (a manual tick, marked so).
               Per-sector counts come from the game's own report line when the module has one.
  landmarks    things worth a pin on the map (the module names them by pattern: "Diaphanous Device #A", the NMs)
               learned from the radar as you pass them: their real place, kept per area for the next run. Nothing
               is placed from a guide's grid square as if it were a place: those are hints, drawn as a square.
  re-entry     the module's lockout (Sortie: 20 h from entry, the plate recharging) as a time you can read
               outside, and the entry steps (where to go, what to target).

  Reads only: the party's zone, the chat lines, bag 3, the key items, the radar. It sends nothing but the commands a
  page button asks for (C.cmd: /item "Obsidian Wing" <me>, a target by index). No packets.

    local Ct = require('xi_content')
    Ct.register(require('xi_content_sortie'))
    Ct.tick(ctx, now)                    every refresh (cheap: the zone, then a radar look once a second)
    Ct.on_text(mode, line, me, now)      every chat line
    Ct.active()                          the run going on here, or nil: { mod, t0, ends, gained, total, held, had, ... }
    Ct.near()                            a module whose entry area you are in (the entry steps), or nil
    Ct.markers(zone_id, me)              landmarks + hints for the Map: { { x, y, z, label, kind, done } }
    Ct.time_left(now)                    seconds, or nil
    Ct.objectives(run)                   the module's objectives with .done / .why for this run
--]]
local Ct = { mods = {}, by_zone = {}, run = nil, store = nil, char = nil, sim = nil };
Ct.VERSION = 1;

local G_ok, G = pcall(require, 'xi_ui_game');
if (not G_ok) then G = nil; end

local function now_s() return (G and G.now and G.now()) or os.clock(); end
local function wall() return os.time(); end
local function log(s) if (Ct.flog) then pcall(Ct.flog, s); elseif (xi and xi.log) then pcall(xi.log, '[fullui content] ' .. s); end end

-------------------------------------------------------------------------------- the store (one file a character)

local function store_path(name)
    local root = (xi and xi.info and xi.info.root) or '';
    return root .. 'config/addons/fullui/' .. tostring(name):gsub('[^%w_]', '') .. '_content.lua';
end
local function ser(v, ind)
    ind = ind or '';
    if (type(v) == 'table') then
        local keys = {};
        for k in pairs(v) do keys[#keys + 1] = k; end
        table.sort(keys, function (a, b) return tostring(a) < tostring(b); end);
        local out = { '{\n' };
        for _, k in ipairs(keys) do
            local key = (type(k) == 'string' and k:match('^[%a_][%w_]*$')) and k or ('[' .. (type(k) == 'string' and ('%q'):format(k) or tostring(k)) .. ']');
            out[#out + 1] = ind .. '  ' .. key .. ' = ' .. ser(v[k], ind .. '  ') .. ',\n';
        end
        out[#out + 1] = ind .. '}';
        return table.concat(out);
    elseif (type(v) == 'string') then return ('%q'):format(v);
    elseif (type(v) == 'number') then return (v ~= v or v == math.huge or v == -math.huge) and '0' or tostring(v);
    elseif (type(v) == 'boolean') then return tostring(v); end
    return 'nil';
end
function Ct.load(name)
    Ct.char, Ct.store = name, { v = Ct.VERSION, runs = {}, last = {}, marks = {} };
    if (Ct.sim_store) then Ct.store = Ct.sim_store; return; end
    local f = io.open(store_path(name), 'rb');
    if (f == nil) then return; end
    local s = f:read('*a'); f:close();
    local chunk = load and load(s, 'content', 't', {}) or nil;
    local ok, t = pcall(chunk or function () return nil; end);
    if (ok and type(t) == 'table' and t.v == Ct.VERSION) then
        Ct.store = t;
        t.runs, t.last, t.marks = type(t.runs) == 'table' and t.runs or {}, type(t.last) == 'table' and t.last or {}, type(t.marks) == 'table' and t.marks or {};
    end
end
local dirty_at = nil;
function Ct.save(force)
    if (Ct.char == nil or Ct.store == nil or Ct.sim_store) then return; end
    local t = now_s();
    if (not force and dirty_at and t - dirty_at < 5) then return; end   -- (at most every 5 s; leaving forces it)
    dirty_at = t;
    local path = store_path(Ct.char);
    local dir = path:match('^(.*)/[^/]*$');
    if (xi and xi.fs and xi.fs.mkdir and dir) then pcall(xi.fs.mkdir, dir); end
    local f = io.open(path, 'wb');
    if (f) then f:write('return ' .. ser(Ct.store) .. '\n'); f:close(); end
end

-------------------------------------------------------------------------------- modules

--[[ a module: { id, title, short (the capsule's word), zones = { ids }, zone_names = { exact names }, limit (s),
       lockout (s, from entry), entry = { area = name, steps = { ... }, target = pattern, ki_ready, ki_wait },
       exit = { item = name } (a temporary item that leaves), currency = { name, short, line = pattern },
       sectors = { { key, name, floor = 'ground'|'basement', ... } }, objectives = { { id, sector, kind, text, item } },
       items = { [pattern] = objective id } (an item name that proves an objective),
       report = pattern (the game's per-sector count line), landmarks = { { pattern, kind, label } },
       hints = { { grid = 'D-4', floor, label, kind } } (a guide's square: drawn as a square, never as a place),
       rules = { { pattern, fn(run, caps...) } } (more lines of its own) } --]]
function Ct.register(mod)
    if (type(mod) ~= 'table' or not mod.id) then return; end
    Ct.mods[mod.id] = mod;
    for _, z in ipairs(mod.zones or {}) do Ct.by_zone[z] = mod; end
end

local function mod_for(zid, zname)
    if (zid and Ct.by_zone[zid]) then return Ct.by_zone[zid]; end
    for _, m in pairs(Ct.mods) do
        for _, n in ipairs(m.zone_names or {}) do if (zname and zname == n) then return m; end end
    end
    return nil;
end

-------------------------------------------------------------------------------- runs

local function new_run(mod, zid, t_wall)
    return { mod = mod.id, zone = zid, t0 = t_wall, ends = t_wall + (mod.limit or 3600), gained = 0, total = nil,
        held = {}, had = {}, ticks = {}, manual = {}, reports = {}, aurum = {}, lines = 0, kills = 0 };
end

function Ct.active() return Ct.run and Ct.mods[Ct.run.mod] and Ct.run or nil; end
function Ct.mod(run) run = run or Ct.run; return run and Ct.mods[run.mod] or nil; end

function Ct.time_left(t)
    local r = Ct.active();
    if (r == nil) then return nil; end
    return math.max(0, r.ends - (t or wall()));
end

-- the zone, every refresh: a run starts, carries on, or ends
function Ct.zone_changed(zid, zname, t_wall)
    t_wall = t_wall or wall();
    local mod = mod_for(zid, zname);
    local r = Ct.run;
    if (r and (mod == nil or r.mod ~= mod.id)) then   -- left
        log(('run ends: %s, %d %s, %d objectives'):format(r.mod, r.gained, (Ct.mods[r.mod] and Ct.mods[r.mod].currency and Ct.mods[r.mod].currency.name) or '', Ct.done_count(r)));
        r.left = t_wall;
        if (Ct.store) then Ct.store.last[r.mod] = { t0 = r.t0, left = t_wall, gained = r.gained, done = Ct.done_count(r) }; Ct.store.runs[r.mod] = nil; end
        Ct.run = nil;
        Ct.save(true);
    end
    if (mod and Ct.run == nil) then
        local keep = Ct.store and Ct.store.runs[mod.id];
        if (type(keep) == 'table' and keep.ends and keep.ends > t_wall and keep.zone == zid) then   -- (a reload or a reconnect inside)
            Ct.run = keep;
            for _, k in ipairs({ 'held', 'had', 'ticks', 'manual', 'reports', 'aurum' }) do if (type(keep[k]) ~= 'table') then keep[k] = {}; end end
            log('run picked up again: ' .. mod.id .. ', ' .. math.floor((keep.ends - t_wall) / 60) .. ' min left');
        else
            Ct.run = new_run(mod, zid, t_wall);
            if (Ct.store) then Ct.store.last[mod.id] = { t0 = t_wall }; end
            log('run starts: ' .. mod.id .. ' (zone ' .. tostring(zid) .. ')');
        end
        if (Ct.store) then Ct.store.runs[mod.id] = Ct.run; end
        Ct.save(true);
    end
end

-------------------------------------------------------------------------------- objectives

function Ct.objectives(run)
    run = run or Ct.active();
    local mod = Ct.mod(run);
    if (mod == nil) then return {}; end
    local out = {};
    for _, o in ipairs(mod.objectives or {}) do
        local why = nil;
        if (run.ticks[o.id]) then why = run.ticks[o.id];
        elseif (run.manual[o.id]) then why = 'you'; end
        out[#out + 1] = { o = o, done = why ~= nil, why = why };
    end
    return out;
end
function Ct.done_count(run, sector)
    local n = 0;
    for _, e in ipairs(Ct.objectives(run)) do if (e.done and (sector == nil or e.o.sector == sector)) then n = n + 1; end end
    return n;
end
-- a sector's count as the game said it (its report line), else as ticked here: done, of
function Ct.sector_count(run, key)
    local mod = Ct.mod(run);
    local of = 0;
    for _, o in ipairs((mod and mod.objectives) or {}) do if (o.sector == key and o.counted ~= false) then of = of + 1; end end
    local rep = run.reports[key];
    if (rep) then return rep[1], rep[2], true; end
    local n = 0;
    for _, e in ipairs(Ct.objectives(run)) do if (e.done and e.o.sector == key and e.o.counted ~= false) then n = n + 1; end end
    return n, of, false;
end
function Ct.toggle(id)
    local r = Ct.active();
    if (r == nil or r.ticks[id]) then return; end   -- (a proven tick is not Onzozo's to take away)
    r.manual[id] = (not r.manual[id]) or nil;
    log('objective ' .. tostring(id) .. ((r.manual[id]) and ' ticked by hand' or ' unticked'));
    Ct.save();
end

local function tick(run, id, why)
    if (run.ticks[id]) then return; end
    run.ticks[id] = why;
    run.manual[id] = nil;
    log('objective ' .. id .. ': ' .. why);
end

-- an item name as the patterns read it: case, apostrophes, '#' and '.' aside ("Ra'Kaznar key #A" and "Ra'Kaznar Key A"
-- both "rakaznar key a")
function Ct.norm(name)
    return (tostring(name):lower():gsub('[\'#%.]', ''):gsub('%s+', ' '):gsub('^ ', ''):gsub(' $', ''));
end
-- an item name to the objective it proves (o.item: a pattern on the normalised name, e.g. '%f[%w]key a$')
local function prove_by_item(run, mod, name)
    local low = Ct.norm(name);
    for _, o in ipairs(mod.objectives or {}) do
        if (o.item and low:find(o.item)) then tick(run, o.id, 'item'); end
    end
end

-------------------------------------------------------------------------------- the chat

-- the framework's own lines (shared by every module), then the module's
local COMMON = {
    -- "Onzozo received 42 gallimaufry for a total of 12345."   (the currency word from the module)
    { kind = 'currency' },
    { pat = 'You obtain the temporary item: (.-)!', fn = function (run, mod, item)
        item = item:gsub('^an? ', ''):gsub('%.$', '');
        run.held[item] = true; run.had[item] = true;
        prove_by_item(run, mod, item);
    end },
    { pat = 'You lose the temporary item: (.-)%.', fn = function (run, mod, item) run.held[item:gsub('^an? ', '')] = nil; end },
    { pat = 'Exiting in (%d+) minutes?', fn = function (run, mod, n) run.ends = wall() + tonumber(n) * 60; run.told = true; end },
    { pat = 'Exiting in (%d+) seconds?', fn = function (run, mod, n) run.ends = wall() + tonumber(n); run.told = true; end },
    { pat = 'has been extended by (%d+) minutes?', fn = function (run, mod, n) run.ends = run.ends + tonumber(n) * 60; end },
    { pat = '[Tt]ime remaining: (%d+) minutes?', fn = function (run, mod, n) run.ends = wall() + tonumber(n) * 60; run.told = true; end },
};

function Ct.on_text(mode, line, me, t)
    if (type(line) ~= 'string') then return; end
    local r = Ct.active();
    -- outside a run: a module's own outside lines (the plate's charge)
    if (r == nil) then
        for _, m in pairs(Ct.mods) do
            for _, rule in ipairs(m.outside or {}) do
                local caps = { line:match(rule.pat) };
                if (caps[1] ~= nil and Ct.store) then pcall(rule.fn, Ct.store, m, (table.unpack or unpack)(caps)); Ct.save(); end
            end
        end
        return;
    end
    local mod = Ct.mods[r.mod];
    line = line:gsub('\30%a', ''):gsub('\31.', ''):gsub('[%c]', '');   -- (the game's colour codes)
    local hit = false;
    local cur = mod.currency;
    if (cur and cur.line) then
        local who, n, total = line:match(cur.line);
        if (who) then
            hit = true;
            if (me == nil or who == me) then r.gained = r.gained + (tonumber(n) or 0); r.total = tonumber(total) or r.total; end
        end
    end
    for _, rule in ipairs(COMMON) do
        if (rule.pat) then
            local caps = { line:match(rule.pat) };
            if (caps[1] ~= nil) then hit = true; pcall(rule.fn, r, mod, (table.unpack or unpack)(caps)); end
        end
    end
    if (mod.report) then
        local key, a, b, c, d = line:match(mod.report);
        if (key) then
            hit = true;
            r.reports[key] = { tonumber(a), tonumber(b) };
            if (c) then r.aurum[key] = { tonumber(c), tonumber(d) }; end
        end
    end
    for _, rule in ipairs(mod.rules or {}) do
        local caps = { line:match(rule.pat) };
        if (caps[1] ~= nil) then hit = true; pcall(rule.fn, r, (table.unpack or unpack)(caps)); end
    end
    if (hit) then r.lines = r.lines + 1; Ct.save(); end
end
Ct.tick_objective = tick;

-------------------------------------------------------------------------------- the world: the zone, bag 3, the radar

local last_zone, look_at, bag_at = false, -10, -10;
function Ct.tick(ctx, t)
    t = t or now_s();
    local me = ctx and ctx.party and ctx.party[1] or nil;
    if (me and me.name and me.name ~= Ct.char) then Ct.load(me.name); end
    local zid = me and me.zone or nil;
    if (Ct.sim and Ct.sim.zone) then zid = Ct.sim.zone; end
    if (zid ~= last_zone) then
        last_zone = zid;
        local zname = (Ct.sim and Ct.sim.zone_name) or (zid and G and G.zone_name and G.zone_name(zid)) or nil;
        Ct.zone_name = zname;
        Ct.zone_changed(zid, zname);
    end
    local r = Ct.active();
    if (r == nil) then return; end
    local mod = Ct.mods[r.mod];
    -- bag 3: what is held, every 2 s (the lines can be missed: a reload, a chest opened while away)
    if (t - bag_at > 2) then
        bag_at = t;
        local items = (Ct.sim and Ct.sim.temp) or (G and G.bag_items and select(2, pcall(G.bag_items, 3))) or nil;
        if (type(items) == 'table') then
            local now_held = {};
            for _, it in ipairs(items) do
                local n = type(it) == 'table' and it.name or it;
                if (type(n) == 'string') then now_held[n] = true; if (not r.had[n]) then r.had[n] = true; prove_by_item(r, mod, n); end end
            end
            r.held = now_held;
        end
    end
    -- the radar: landmarks learned where they stand, once a second
    if (t - look_at > 1 and mod.landmarks) then
        look_at = t;
        Ct.learn(mod, zid);
    end
end

-- a landmark's key: the module, the area, the name
function Ct.learn(mod, zid)
    if (Ct.store == nil) then return; end
    local rad = (Ct.sim and Ct.sim.radar) or (G and G.radar and select(2, pcall(G.radar, 50))) or nil;
    local ppl = (Ct.sim and Ct.sim.people) or (G and G.map_people and select(2, pcall(G.map_people))) or nil;
    if (type(rad) ~= 'table' or type(rad.list) ~= 'table' or type(ppl) ~= 'table' or not ppl.me) then return; end
    local zkey = tostring(zid);
    Ct.store.marks[zkey] = Ct.store.marks[zkey] or {};
    local marks = Ct.store.marks[zkey];
    local changed = false;
    for _, e in ipairs(rad.list) do
        if (type(e) == 'table' and type(e.name) == 'string') then
            for _, lm in ipairs(mod.landmarks) do
                if (e.name:find(lm.pat)) then
                    local x, y = ppl.me.x + (tonumber(e.dx) or 0), ppl.me.y + (tonumber(e.dy) or 0);
                    local old = marks[e.name];
                    if (old == nil or math.abs(old.x - x) > 3 or math.abs(old.y - y) > 3) then
                        marks[e.name] = { x = math.floor(x * 10 + 0.5) / 10, y = math.floor(y * 10 + 0.5) / 10, z = ppl.me.z and math.floor(ppl.me.z * 10 + 0.5) / 10 or nil,
                            kind = lm.kind, label = (lm.label and e.name:gsub(lm.pat, lm.label)) or e.name, roams = lm.roams };
                        changed = true;
                        if (old == nil) then log('landmark learned: ' .. e.name); end
                    end
                    break;
                end
            end
        end
    end
    if (changed) then Ct.save(); end
end

-- the Map's pins for an area: learned places (on your floor: within 8 yalms up or down of you) and hint squares
function Ct.markers(zid, me_z)
    local mod = mod_for(zid, nil);   -- (only the module's own area: a map of elsewhere gets nothing)
    if (mod == nil or Ct.store == nil) then return nil; end
    local r = Ct.active();
    if (r and r.mod ~= mod.id) then r = nil; end
    local out = { places = {}, squares = {} };
    for name, m in pairs(Ct.store.marks[tostring(zid)] or {}) do
        if (type(m) == 'table' and m.x and m.y and not m.roams) then
            local same = (me_z == nil or m.z == nil or math.abs(m.z - me_z) < 8);
            if (same) then out.places[#out.places + 1] = { x = m.x, y = m.y, label = m.label or name, kind = m.kind, done = r and mod.done_mark and mod.done_mark(r, name) or false }; end
        end
    end
    table.sort(out.places, function (a, b) return a.label < b.label; end);
    out.floor_of_hint = mod.floor_of_hint;
    for _, h in ipairs(mod.hints or {}) do out.squares[#out.squares + 1] = h; end
    return out;
end

-------------------------------------------------------------------------------- outside: the entry steps, the lockout

-- a module whose entry area you are in, or whose lockout you may want to read: { mod, ready, wait (s) }
function Ct.near(ctx)
    if (Ct.active()) then return nil; end
    local zname = Ct.zone_name;
    for _, m in pairs(Ct.mods) do
        if (m.entry and zname and zname == m.entry.area) then return m; end
    end
    return nil;
end
-- the lockout: seconds until the next entry (nil: not known, 0: ready); the key items say ready when they can
function Ct.lockout(mod, t_wall)
    t_wall = t_wall or wall();
    local ki = (Ct.sim and Ct.sim.ki) or (G and G.key_items and select(2, pcall(G.key_items))) or nil;
    if (type(ki) == 'table' and mod.entry) then
        for _, k in ipairs(ki) do
            local n = type(k) == 'table' and k.name or k;
            if (mod.entry.ki_ready and type(n) == 'string' and Ct.norm(n) == Ct.norm(mod.entry.ki_ready)) then return 0, 'key item'; end
        end
    end
    local last = Ct.store and Ct.store.last[mod.id];
    if (last and last.t0 and mod.lockout) then return math.max(0, last.t0 + mod.lockout - t_wall), 'last entry'; end
    return nil, nil;
end

-------------------------------------------------------------------------------- helpers for the pages

function Ct.clock(s)
    if (s == nil) then return '--:--'; end
    s = math.max(0, math.floor(s));
    if (s >= 3600) then return ('%d:%02d:%02d'):format(math.floor(s / 3600), math.floor(s / 60) % 60, s % 60); end
    return ('%d:%02d'):format(math.floor(s / 60), s % 60);
end
function Ct.hours(s)
    if (s == nil) then return nil; end
    s = math.max(0, math.floor(s));
    local h, m = math.floor(s / 3600), math.floor(s / 60) % 60;
    if (h > 0) then return ('%dh %02dm'):format(h, m); end
    return ('%d min'):format(m);
end
function Ct.commas(n)
    local s = tostring(math.floor(tonumber(n) or 0));
    local out = s:reverse():gsub('(%d%d%d)', '%1,'):reverse();
    return (out:gsub('^,', ''));
end
function Ct.cmd(s) log('sends ' .. s); if (Ct.sim) then Ct.sim.sent = Ct.sim.sent or {}; table.insert(Ct.sim.sent, s); return; end if (G and G.cmd) then G.cmd(s); end end
function Ct.target_named(pat)
    local rad = (Ct.sim and Ct.sim.radar) or (G and G.radar and select(2, pcall(G.radar, 50))) or nil;
    if (type(rad) ~= 'table' or type(rad.list) ~= 'table') then return nil; end
    for _, e in ipairs(rad.list) do
        if (type(e) == 'table' and type(e.name) == 'string' and e.name:find(pat)) then
            log('targets ' .. e.name);
            if (Ct.sim) then Ct.sim.target = e.idx; elseif (G and G.set_target) then G.set_target(e.idx); end
            return e;
        end
    end
    return nil;
end
-- the named things near you now (a pattern list): { { name, dist, idx } }, nearest first
function Ct.nearby(pats)
    local rad = (Ct.sim and Ct.sim.radar) or (G and G.radar and select(2, pcall(G.radar, 50))) or nil;
    local out = {};
    if (type(rad) ~= 'table' or type(rad.list) ~= 'table') then return out; end
    for _, e in ipairs(rad.list) do
        if (type(e) == 'table' and type(e.name) == 'string') then
            for _, p in ipairs(pats) do if (e.name:find(p.pat)) then out[#out + 1] = { name = e.name, dist = tonumber(e.dist) or 0, idx = e.idx, kind = p.kind }; break; end end
        end
    end
    table.sort(out, function (a, b) return a.dist < b.dist; end);
    return out;
end

-- (previews and checks) a clean slate
function Ct.reset()
    Ct.run, Ct.store, Ct.char = nil, nil, nil;
    last_zone, look_at, bag_at = false, -10, -10;
end

return Ct;
