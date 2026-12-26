--[[ xi_ui_tape.lua (heal): Full UI's session tapes, recorded on the phone and replayed headlessly before an install.

What Full UI reads from the game goes through a few tables: xi_ui_game (G.*) and the host's xi.ui / xi.chat / xi.game /
xi.res. The recorder wraps their functions in place. Twice a second (a "sample" frame) every call made that frame is
noted, its arguments and its answers; only answers that changed since the last sample are written. Between samples a
wrapped call costs one test. Packets in (less the entity updates Full UI never reads), chat lines, Full UI's own errors
and the player's marks are written as they come. A replay (tools/fullui_preview/replay.lua) answers the same calls from
the tape over the preview's fake game, feeds the packets and lines through the same handlers, and draws the HUD and
every page in the four shapes at points along it (with run.lua's tap test), so a page that breaks on real data breaks
there, not on the phone.

The file: config/addons/fullui/tapes/<yyyymmdd-hhmmss>.lua, plain Lua calls, one a line:
  V(version, { meta })                      the header
  S(t, { ["G.party()"] = { n = 1, {...} } }) a sample: the answers that changed (n: how many values were returned)
  E(t, kind, ...)                           an event: 'pkt' id hex | 'out' id hex | 'text' mode text | 'err' where msg | 'mark' note
At most MAX_BYTES a file (then the tape stops: /fullui tape on starts a new one), the KEEP newest files kept.
(r17i) Players' chat, tells, typed lines and outgoing packet bytes are never recorded; NPC and game lines are.
/fullui tape on | off | mark [note] | status. ]]
local T = {};
T.VERSION = 1;
T.PERIOD = 0.5;                 -- seconds between samples
T.MAX_BYTES = 2 * 1024 * 1024;   -- (r17i) 2 MB a tape, 5 kept: at most 10 MB on the phone
T.KEEP = 5;
T.DENY_PKT = { [0x00D] = true, [0x00E] = true,   -- (PC / NPC updates: many a second, read from memory instead)
    [0x017] = true, [0x0CC] = true };              -- (r17i) chat and linkshell messages: people's words, never on a tape
-- (r17i) what the player types never reaches a tape: outgoing packets are kept as their id alone (no bytes: a say, a
-- tell, a search or a comment is in them); chat lines only from the game and NPCs, never a player's channel
T.PLAYER_MODES = { [0] = 1, [1] = 1, [2] = 1, [3] = 1, [4] = 1, [5] = 1, [6] = 1, [7] = 1, [8] = 1, [9] = 1, [10] = 1, [11] = 1,
    [12] = 1, [13] = 1, [14] = 1, [15] = 1, [26] = 1, [27] = 1, [212] = 1, [213] = 1, [214] = 1, [220] = 1, [221] = 1, [222] = 1 };
-- functions never recorded nor answered from a tape: the clock, commands, pure helpers, pictures
T.SKIP = { ['G.now'] = true, ['G.time'] = true, ['G.cmd'] = true, ['G.fmt_secs'] = true, ['G.parse_action'] = true,
    ['G.status_icon'] = true, ['G.item_icon'] = true, ['G.mobs_invalidate'] = true, ['G.set_target'] = true,
    ['xi.ui.haptic'] = true, ['xi.chat.set_input'] = true, ['xi.ui.keyboard'] = true };
T.NS = { 'ui', 'game', 'res' };   -- xi's namespaces recorded (xi.panel draws, xi.fs writes, xi.chat (the input line): never)

T.on = false;
T.sampling = false;
T.path = nil;
T.bytes = 0;
T.stopped = nil;   -- why the tape stopped by itself ('full', 'error')
local file;
local last, seen, delta = {}, {}, {};
local last_t = -1e9;
local now_f = function () return os.clock(); end

-------------------------------------------------------------------------------- serialising
local function ser(v, depth, budget)
    local t = type(v);
    if (t == 'number') then
        if (v ~= v or v == math.huge or v == -math.huge) then return '0'; end
        if (v == math.floor(v) and math.abs(v) < 2 ^ 53) then return string.format('%d', v); end
        return string.format('%.17g', v);
    elseif (t == 'string') then return (string.format('%q', v):gsub('\\\n', '\\n'));
    elseif (t == 'boolean') then return tostring(v);
    elseif (t == 'table') then
        if (depth > 5) then return 'nil'; end
        local keys = {};
        for k in pairs(v) do local kt = type(k); if (kt == 'number' or kt == 'string') then keys[#keys + 1] = k; end end
        table.sort(keys, function (a, b)
            local ta, tb = type(a), type(b);
            if (ta ~= tb) then return ta == 'number'; end
            return a < b;
        end);
        local o = {};
        for _, k in ipairs(keys) do
            budget[1] = budget[1] - 1;
            if (budget[1] < 0) then break; end
            local s = ser(v[k], depth + 1, budget);
            if (s ~= 'nil') then
                o[#o + 1] = '[' .. ((type(k) == 'number') and ser(k, 0, budget) or string.format('%q', k)) .. ']=' .. s;
            end
        end
        return '{' .. table.concat(o, ',') .. '}';
    end
    return 'nil';   -- (functions, userdata, cdata: not recorded)
end
T.ser = function (v) return ser(v, 0, { 4000 }); end

-- a call's key: name(args) when every argument is a plain value; nil (not recorded) otherwise
local function key_of(name, ...)
    local n = select('#', ...);
    if (n == 0) then return name .. '()'; end
    local a = {};
    for i = 1, n do
        local v = select(i, ...);
        local t = type(v);
        if (t == 'nil') then a[i] = 'nil';
        elseif (t == 'number' or t == 'string' or t == 'boolean') then a[i] = ser(v, 0, { 1 });
        else return nil; end
    end
    return name .. '(' .. table.concat(a, ',') .. ')';
end
T.key_of = key_of;

local function pack(...) return { n = select('#', ...), ... }; end

-------------------------------------------------------------------------------- recording
local function write(s)
    if (not file) then return; end
    local ok = pcall(file.write, file, s, '\n');
    T.bytes = T.bytes + #s + 1;
    if (not ok) then T.stop('error'); return; end
    if (T.bytes > T.MAX_BYTES) then T.stop('full'); end
end

local function note(name, f, ...)
    local k = key_of(name, ...);
    if (k == nil or seen[k]) then return f(...); end
    local r = pack(f(...));
    seen[k] = true;
    local s = ser(r, 0, { 4000 });
    if (last[k] ~= s) then
        last[k] = s;
        delta[#delta + 1] = '[' .. string.format('%q', k) .. ']=' .. s;
    end
    return unpack(r, 1, r.n);
end

local wrapped = setmetatable({}, { __mode = 'k' });   -- wrapper -> the function it wraps
-- every function of tbl wrapped in place (prefix: 'G.', 'xi.ui.'); again on the same table: only new ones
function T.wrap(tbl, prefix)
    if (type(tbl) ~= 'table') then return 0; end
    local n = 0;
    for k, f in pairs(tbl) do
        local name = prefix .. tostring(k);
        local typed = name:find('compose', 1, true) or name:find('input', 1, true) or name:find('line_mode', 1, true) or name:find('keyboard', 1, true);
        if (type(f) == 'function' and wrapped[f] == nil and not T.SKIP[name] and not typed) then   -- (r17i: nothing that carries typed text)
            local w = function (...)
                if (not T.sampling) then return f(...); end
                return note(name, f, ...);
            end
            wrapped[w] = f;
            tbl[k] = w;
            n = n + 1;
        end
    end
    return n;
end
-- G and xi's namespaces
function T.wrap_all(G)
    local n = T.wrap(G, 'G.');
    if (xi) then for _, ns in ipairs(T.NS) do n = n + T.wrap(xi[ns], 'xi.' .. ns .. '.'); end end
    return n;
end

function T.start(dir, meta, clock)
    if (clock) then now_f = clock; end
    if (file) then T.stop(); end
    if (xi and xi.fs and xi.fs.mkdir) then pcall(xi.fs.mkdir, dir); end
    local name = os.date('%Y%m%d-%H%M%S') .. '.lua';
    local f = io.open(dir .. '/' .. name, 'w');
    if (not f) then T.on = false; return false, 'cannot write ' .. dir; end
    if (f.setvbuf) then pcall(f.setvbuf, f, 'full', 16384); end
    file, T.path, T.bytes, T.on, T.stopped = f, dir .. '/' .. name, 0, true, nil;
    last, seen, delta, last_t = {}, {}, {}, -1e9;
    write(('V(%d, %s)'):format(T.VERSION, ser(meta or {}, 0, { 200 })));
    -- the KEEP newest (an index of names: no directory listing needed)
    local idx = dir .. '/index.txt';
    local names = {};
    local fi = io.open(idx, 'r');
    if (fi) then for l in fi:lines() do if (l:match('^%d+%-%d+%.lua$')) then names[#names + 1] = l; end end fi:close(); end
    names[#names + 1] = name;
    while (#names > T.KEEP) do os.remove(dir .. '/' .. table.remove(names, 1)); end
    local fo = io.open(idx, 'w');
    if (fo) then fo:write(table.concat(names, '\n'), '\n'); fo:close(); end
    return true;
end

function T.stop(why)
    T.sampling = false;
    if (file) then pcall(file.close, file); end
    file = nil;
    T.on = false;
    T.stopped = why;
end

-- once a frame, before Full UI draws: a sample frame every PERIOD
function T.frame()
    if (not T.on) then T.sampling = false; return; end
    local t = now_f();
    if (t - last_t >= T.PERIOD) then T.sampling = true; last_t = t; else T.sampling = false; end
end
-- after Full UI drew: the sample's changes written
function T.flush()
    if (not T.sampling) then return; end
    T.sampling = false;
    if (#delta > 0) then write(('S(%.3f, {%s})'):format(last_t, table.concat(delta, ','))); end
    seen, delta = {}, {};
end

local function hex(s)
    return (tostring(s or ''):gsub('.', function (c) return string.format('%02x', c:byte()); end));
end
function T.event(kind, a, b)
    if (not T.on) then return; end
    if ((kind == 'pkt' or kind == 'out') and T.DENY_PKT[a]) then return; end
    if (kind == 'out') then b = ''; end
    if (kind == 'text' and (T.PLAYER_MODES[tonumber(a) or -1] or tonumber(a) == nil)) then return; end
    local t = now_f();
    if (kind == 'pkt' or kind == 'out') then write(('E(%.3f, %q, %d, %q)'):format(t, kind, tonumber(a) or 0, hex(b)));
    else write(('E(%.3f, %q, %s, %s)'):format(t, kind, ser(a, 0, { 50 }), ser(b, 0, { 50 }))); end
end
function T.mark(note_) T.event('mark', note_ or '', nil); if (file) then pcall(file.flush, file); end end

-------------------------------------------------------------------------------- reading (the replay)
local function unhex(s) return (s:gsub('%x%x', function (h) return string.char(tonumber(h, 16)); end)); end
T.unhex = unhex;
-- a tape file read back: { meta, samples = { { t, delta } }, events = { { t, kind, a, b } } } (nil, why: unreadable)
function T.load(path)
    local chunk, err = loadfile(path);
    if (not chunk) then return nil, err; end
    local tape = { path = path, meta = {}, samples = {}, events = {} };
    local env = {
        V = function (v, meta) tape.version, tape.meta = v, meta or {}; end,
        S = function (t, d) tape.samples[#tape.samples + 1] = { t = t, d = d }; end,
        E = function (t, kind, a, b)
            if ((kind == 'pkt' or kind == 'out') and type(b) == 'string') then b = unhex(b); end
            tape.events[#tape.events + 1] = { t = t, kind = kind, a = a, b = b };
        end };
    setfenv(chunk, env);
    local ok, e = pcall(chunk);
    if (not ok) then
        -- (a tape cut short by a crash: its last line half written) what was read stands
        if (#tape.samples == 0) then return nil, e; end
        tape.cut = tostring(e);
    end
    return tape;
end
-- the answers in force at sample i (each key's latest up to it)
function T.state_at(tape, i)
    local st = {};
    for j = 1, math.min(i, #tape.samples) do for k, v in pairs(tape.samples[j].d) do st[k] = v; end end
    return st;
end
local function copy(v) if (type(v) ~= 'table') then return v; end local c = {}; for k, x in pairs(v) do c[k] = copy(x); end return c; end
-- the replay's side of T.wrap: every function of tbl answers from store() when it holds the call's key (the fake's
-- own function still runs first, so what it records, a command sent, is kept); otherwise the fake's answer
function T.answer(tbl, prefix, store)
    if (type(tbl) ~= 'table') then return 0; end
    local n = 0;
    for k, f in pairs(tbl) do
        local name = prefix .. tostring(k);
        if (type(f) == 'function' and not T.SKIP[name]) then
            tbl[k] = function (...)
                local r = pack(f(...));
                local st = store();
                if (st) then
                    local key = key_of(name, ...);
                    local v = key and st[key];
                    if (v ~= nil) then T.answered = (T.answered or 0) + 1; local c = copy(v); return unpack(c, 1, c.n or #c); end
                end
                return unpack(r, 1, r.n);
            end
            n = n + 1;
        end
    end
    return n;
end

return T;
