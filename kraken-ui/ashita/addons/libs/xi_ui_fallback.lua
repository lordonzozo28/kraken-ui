--[[ xi_ui_fallback.lua: fallback telemetry. Every time the player is left with the game's own interface (a window
Full UI cannot draw as its own, a sheet's "show", a hint that says "use the game's menu", an open the host refused, a
menu drive that failed), one line of JSON goes to fullui-fallbacks.log: the phone's Documents (beside fullui.log, pulled
the same way: tools/fullui_fallback/pull.sh), elsewhere the addon's config folder. tools/fullui_fallback/report.py ranks
the worst gaps; docs/fullui-acceptance.md's runs pass only with none.

Two sources, one record shape:
  the host's signal   xi.ui.game_shown() -> 'raw' | 'lifted' | nil, short name: what the player sees of the game's own
                      interface for the window in front (FB.tick each frame opens and closes an episode per window)
  Lua's own           FB.note(kind, name, why): a hint, a refusal, a failed drive (no window on screen to watch)
A record: { v, t, sess, kind, level, name, dur, origin, from, zone, arch, n, known, rows, texts, why, pager }
  kind    'window' (an episode) | 'hint' | 'refused' | 'drive' | 'no_route' | 'edge' (a menu edge seen, for the driver)
  level   'raw' (the game's window as it is) | 'lifted' (its rows in our popover) | 'told' (we told the player to use it)
  origin  'ours' (a page of ours or the driver opened it) | 'npc' (an NPC or event) | 'menu' (from a game menu) | 'game'
Reads the host's state only; writes one file; nothing is sent or pressed. --]]
local FB = {};

FB.FILE = 'fullui-fallbacks.log';
FB.V = 1;
FB.MIN_S = 0.25;        -- an episode shorter than this (a window the host is closing) is not one
FB.MAX_ROWS = 24;
FB.sim = nil;           -- the checks: { write = function (line) } in place of the file
FB.cur = nil;           -- the open episode
FB.marks = {};          -- origin signals: kind -> { t, what }
FB.prev = { front = '', t = 0, talk_t = -100 };
FB.counts = { window = 0, hint = 0, refused = 0, drive = 0, no_route = 0, edge = 0 };
FB.sess = tostring(os.time and os.time() or 0);
FB.off = false;         -- a write error turns it off for the session (never an error a frame)

local function now() if (xi and xi.clock) then local ok, v = pcall(xi.clock); if (ok and v) then return v; end end return os.clock(); end

-- the folder: the phone's Documents (HOME is the app's container there), else the addon's config folder
function FB.dir()
    if (FB.dir_cached) then return FB.dir_cached; end
    local home = os.getenv and os.getenv('HOME') or nil;
    local d;
    if (home and home:find('/Containers/Data/Application/', 1, true)) then d = home .. '/Documents/';
    else
        local root = (xi and xi.info and xi.info.root) or '';
        d = root .. 'config/addons/fullui/';
        if (xi and xi.fs and xi.fs.mkdir) then pcall(xi.fs.mkdir, d); end
    end
    FB.dir_cached = d;
    return d;
end

-- JSON for the record's plain values (strings, numbers, booleans, lists of strings)
local function jstr(s)
    s = tostring(s);
    s = s:gsub('[%c"\\]', function (c)
        if (c == '"') then return '\\"'; elseif (c == '\\') then return '\\\\'; elseif (c == '\n') then return '\\n'; end
        return ('\\u%04x'):format(c:byte());
    end);
    return '"' .. s .. '"';
end
local function json(v)
    local t = type(v);
    if (t == 'string') then return jstr(v); end
    if (t == 'number') then return (v ~= v or v == math.huge or v == -math.huge) and 'null' or (v == math.floor(v) and ('%d'):format(v) or ('%.2f'):format(v)); end
    if (t == 'boolean') then return tostring(v); end
    if (t == 'table') then
        if (#v > 0 or next(v) == nil) then
            local o = {};
            for i, x in ipairs(v) do o[i] = json(x); end
            return '[' .. table.concat(o, ',') .. ']';
        end
        local keys = {};
        for k in pairs(v) do keys[#keys + 1] = tostring(k); end
        table.sort(keys);
        local o = {};
        for _, k in ipairs(keys) do o[#o + 1] = jstr(k) .. ':' .. json(v[k]); end
        return '{' .. table.concat(o, ',') .. '}';
    end
    return 'null';
end
FB.json = json;

function FB.write(rec)
    if (FB.off) then return false; end
    rec.v, rec.sess = FB.V, FB.sess;
    rec.t = rec.t or (os.date and os.date('!%Y-%m-%dT%H:%M:%SZ') or '');
    FB.counts[rec.kind] = (FB.counts[rec.kind] or 0) + 1;
    local line = json(rec);
    if (FB.sim) then FB.sim.write(line); return true; end
    local ok, err = pcall(function ()
        local f = io.open(FB.dir() .. FB.FILE, 'ab');
        if (f == nil) then error('cannot open ' .. FB.dir() .. FB.FILE); end
        f:write(line, '\n');
        local size = f:seek('end') or 0;
        f:close();
        -- (r17m) never a dead end and never without end: at 1 MB it becomes .1 (the one before goes), a new one starts
        if (size >= 1024 * 1024 and os and os.rename) then
            local p = FB.dir() .. FB.FILE;
            pcall(os.remove, p .. '.1'); pcall(os.rename, p, p .. '.1');
        end
    end);
    if (not ok) then
        FB.off = true;
        if (xi and xi.log) then pcall(xi.log, '[fullui] fallback telemetry off for the session: ' .. tostring(err)); end
    end
    return ok;
end

-- an origin signal: 'ours' (a page asked the game for a window), 'drive' (the menu driver is at work)
function FB.mark(kind, what) FB.marks[kind] = { t = now(), what = what }; end
local function marked(kind, within, t) local m = FB.marks[kind]; return m ~= nil and (t - m.t) <= within, m and m.what or nil; end

local function short(n) return (tostring(n or ''):gsub('^menu%s+', ''):gsub('%s+$', '')):lower(); end
FB.short = short;

-- the window's structure and text, as the router reads it (model when the host has the text tap, else the captions)
local function describe(rec, name)
    local okR, R = pcall(require, 'xi_ui_router');
    local win;
    if (okR and R) then
        local m = R.model();
        for _, w in ipairs(m) do if (w.short == name) then win = w; break; end end
        if (win == nil and m[1] and m[1].short == name) then win = m[1]; end
        if (win) then
            rec.arch = R.classify(win);
            rec.known, rec.n = R.known(win);
        end
    end
    if (win == nil) then return; end
    rec.rows, rec.texts = {}, {};
    for i, it in ipairs(win.items or {}) do
        if (i > FB.MAX_ROWS) then rec.rows[#rec.rows + 1] = ('... %d more'):format(#win.items - FB.MAX_ROWS); break; end
        rec.rows[#rec.rows + 1] = it.text or '';
    end
    for i, t in ipairs(win.texts or {}) do if (i <= 6) then rec.texts[#rec.texts + 1] = t.s; end end
    rec.pager = win.pager == true or nil;
    rec.model = (win.shim ~= true) or nil;
end

-- where the window came from, at the moment it showed
local function origin_of(rec, name, t, env)
    local ours, what = marked('ours', 3, t);
    local drv, dwhat = marked('drive', 3, t);
    if (drv) then rec.origin, rec.via = 'ours', 'drive:' .. tostring(dwhat);
    elseif (ours) then rec.origin, rec.via = 'ours', tostring(what);
    elseif ((env and env.event) or (t - (FB.prev.talk_t or -100)) <= 10 or FB.prev.front:sub(1, 4) == 'rem4') then rec.origin = 'npc';
    elseif (FB.prev.front ~= '' and FB.prev.front ~= name and FB.prev.under) then rec.origin = 'menu';
    else rec.origin = 'game'; end
    if (FB.prev.front ~= '' and FB.prev.front ~= name) then rec.from = FB.prev.front; end
    if (rec.origin == 'npc' and env and env.talk) then local ok, s = pcall(env.talk); if (ok and type(s) == 'string') then rec.said = require('xi_text').game(s); if (#rec.said > 160) then local k = #rec.said - 159; while (k <= #rec.said and rec.said:byte(k) >= 0x80 and rec.said:byte(k) < 0xC0) do k = k + 1; end rec.said = rec.said:sub(k); end end end
end

local function close_episode(t)
    local e = FB.cur;
    FB.cur = nil;
    if (e == nil) then return; end
    e.dur = math.floor((t - e.t0) * 10 + 0.5) / 10;
    e.t0 = nil;
    if (e.dur < FB.MIN_S) then return; end
    FB.write(e);
end
FB.close = function () close_episode(now()); end

--[[ each frame. env (all optional): { event = true while a cutscene / event holds the player, zone = function -> name,
     talk = function -> the NPC's last line, windows = function -> the open windows' short names } --]]
function FB.tick(env)
    local t = now();
    local level, name;
    if (xi and xi.ui and xi.ui.game_shown) then
        local ok, l, n = pcall(xi.ui.game_shown);
        if (ok) then level, name = l, n; end
    end
    name = name and short(name) or nil;
    -- the window in front now (for 'from' and 'npc'): the host's front name, whatever is shown
    local front = '';
    if (xi and xi.ui and xi.ui.lifted) then
        local ok, _, _, _, _, _, f = pcall(xi.ui.lifted);
        if (ok and type(f) == 'string') then front = short(f); end
    end
    if (front:sub(1, 4) == 'rem4') then FB.prev.talk_t = t; end
    local e = FB.cur;
    if (e and (level == nil or name ~= e.name)) then close_episode(t); e = nil; end
    if (level and name and name ~= '' and e == nil) then
        e = { kind = 'window', level = level, name = name, t0 = t };
        if (env and env.zone) then local ok, z = pcall(env.zone); if (ok and z) then e.zone = tostring(z); end end
        origin_of(e, name, t, env);
        local okD = pcall(describe, e, name);
        if (not okD) then e.rows = nil; end
        local okR, R = pcall(require, 'xi_ui_router');
        if (okR and R and R.last and R.last.name == name) then e.route = R.last.how; e.why = R.last.id or nil; end
        FB.cur = e;
    elseif (e and level == 'raw' and e.level ~= 'raw') then e.level = 'raw'; end
    if (front ~= FB.prev.front) then
        -- under: the window before is still open below the new one (a child window, opened from it)
        local under = false;
        if (front ~= '' and FB.prev.front ~= '' and env and env.windows) then
            local ok, list = pcall(env.windows);
            if (ok and type(list) == 'table') then for _, w in ipairs(list) do if (short(w) == FB.prev.front) then under = true; end end end
        end
        FB.prev = { front = front, t = t, talk_t = FB.prev.talk_t, under = under };
    end
end

--[[ a fallback with no window to watch: kind 'hint' (Full UI told the player to use the game's menu), 'refused' (an open
     the host would not do), 'drive' (the menu driver failed), 'no_route' (no way known to a window). --]]
function FB.note(kind, name, why, extra)
    local rec = { kind = kind, level = 'told', name = short(name), why = why and tostring(why) or nil };
    for k, v in pairs(extra or {}) do rec[k] = v; end
    return FB.write(rec);
end

-- a menu edge the driver or the player went through: the report lists them, the driver learns them (xi_ui_drive)
function FB.edge(from, to, how, value, seen)
    return FB.write({ kind = 'edge', from = short(from), to = short(to), how = how, value = value, seen = seen and true or nil });
end

return FB;
