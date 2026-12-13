--[[ xi_ui_drive.lua: the menu driver. Reaches any game window the way a player does: the pad's Main Menu button
(xi.ui.pad('menu'), the game's own input), then a row of each menu on the way (xi.ui.row_tap: the cursor to the row,
Enter), never a window opened cold by name (xi.ui.menu_open of "inventor" killed the game twice on the phone: the Items
window's setup reads state only the main menu fills).

The way there is planned, not hand-written: D.EDGES is a graph of menu edges, each { from, to, and how }:
  pad = 'menu' | 'window'   the pad's button (from '' : nothing of the game's open)
  tap = 'Items'             the row with that text (the host's model text, else its fixed caption)
  key = 'right'             a key (Enter, Escape, the arrows)
seeded below from host/fullui_names.inc's captions and the phone's logs, and grown by what is seen: a window that opens
over another (the player's own way, or the driver's) is an edge, kept in fullui-routes.lua beside the fallback log.
D.open plans the shortest way from what is in front now (breadth first, guesses last) and walks it one step at a time,
each step checked: the window it expects in front within STEP_WAIT, else it fails fast. A failure presses Escape only
while a window the drive opened itself is in front, gives every hold back and says why (fullui.log, the fallback log).

While a drive runs, the windows on its way are held (xi.ui.hold, 15 s at most: the host neither replaces them with a page
of ours nor lifts them), so the player sees Full UI's own page and a status line, never the menus flashing past. At the
end the target is either the game's own (opts.own: xi.ui.own, shown as it is with Full UI's Back), or kept held for a
caller that drives it further (opts.hold: Drop, Sort; the caller gives it back with D.release), or simply left.
Nothing here builds or sends a packet. --]]
local D = {};

D.STEP_WAIT = 2.5;    -- seconds for the window a step expects
D.LIMIT = 12;         -- a whole drive
D.SETTLE = 0.2;       -- after a window shows, before acting on it (its rows laid out)
D.HOLD = 15;          -- the host's own cap
D.ESC_MAX = 6;
D.FILE = 'fullui-routes.lua';
D.sim = nil;          -- the checks: a fake game (xi_ui_drive's own check: tools/fullui_preview/check_drive.lua)
D.cur = nil;          -- the drive running
D.last = nil;         -- { ok, why, target, t }

-- the seed: (*) seen on the phone (fullui.log), the rest from captions and the cold-safe names, to be confirmed
D.SEED = {
    { from = '', to = 'menuwind', pad = 'menu' },                 -- (*) the pad's Main Menu (replaced by our Menu page)
    { from = 'menuwind', to = 'equip', tap = 'Equipment' },       -- (*) item 2 -> equip, 2026-12-06
    { from = 'menuwind', to = 'inventor', tap = 'Items' },
    { from = 'menuwind', to = 'mgcmenu', tap = 'Magic' },
    { from = 'menuwind', to = 'abimenu', tap = 'Abilities' },
    { from = 'menuwind', to = 'linkshel', tap = 'Linkshell' },
    { from = 'menuwind', to = 'region', tap = 'Region Info' },
    { from = 'menuwind', to = 'map0', tap = 'Map' },
    -- (fixes 12-11) the main menu's Trade (host/fullui_names.inc: menuwind 7 "Trade"): an NPC targeted, the handover
    -- window (its OK / Cancel: handover 9 / 10)
    { from = 'menuwind', to = 'handover', tap = 'Trade', guess = true },
    { from = 'menuwind', to = 'socialme', key = 'right', guess = true },   -- the main menu's second page (same place, 15 items)
    { from = 'socialme', to = 'missionm', tap = 'Missions' },
    { from = 'socialme', to = 'quest00', tap = 'Quests' },
    { from = 'socialme', to = 'macro', tap = 'Macros' },
    { from = 'socialme', to = 'configwi', tap = 'Config' },
    { from = 'inventor', to = 'itmsortw', pad = 'window', guess = true },  -- the Items window's options: Sort (Auto, Manual)
};

local function now() if (D.sim and D.sim.now) then return D.sim.now(); end if (xi and xi.clock) then local ok, v = pcall(xi.clock); if (ok and v) then return v; end end return os.clock(); end
local function short(n) return (tostring(n or ''):gsub('^menu%s+', ''):gsub('%s+$', '')):lower(); end
local function ui(fn, ...)
    if (D.sim) then local f = D.sim[fn]; if (f == nil) then return nil; end return f(...); end
    local f = xi and xi.ui and xi.ui[fn];
    if (f == nil) then return nil; end
    local ok, r, r2 = pcall(f, ...);
    if (ok) then return r, r2; end
    return nil;
end
local function FB() local ok, m = pcall(require, 'xi_ui_fallback'); return ok and m or nil; end
local logged = {};
local function flog(s, every)
    if (not every) then if (logged[s]) then return; end logged[s] = true; end
    if (D.sim and D.sim.log) then D.sim.log(s); return; end
    if (xi and xi.log) then pcall(xi.log, '[fullui drive] ' .. s); end
end
D.flog = flog;

-------------------------------------------------------------------------------- the graph

D.EDGES = {};          -- from -> { edge... }
local function key_of(e) return e.from .. '>' .. e.to; end
function D.add(e, src)
    if (type(e) ~= 'table' or type(e.to) ~= 'string' or e.to == '') then return; end
    e.from = short(e.from); e.to = short(e.to);
    if (e.from == e.to or not (e.pad or e.tap or e.key)) then return; end
    local list = D.EDGES[e.from] or {};
    D.EDGES[e.from] = list;
    for i, x in ipairs(list) do
        if (x.to == e.to) then
            -- a seen edge outranks a guess; a seen one's way replaces the guess's
            if (src == 'seen' or x.guess) then
                list[i] = { from = e.from, to = e.to, pad = e.pad, tap = e.tap, key = e.key, guess = (src ~= 'seen') and e.guess or nil, seen = (src == 'seen') or x.seen };
            end
            return list[i];
        end
    end
    local n = { from = e.from, to = e.to, pad = e.pad, tap = e.tap, key = e.key, guess = e.guess, seen = src == 'seen' or nil };
    list[#list + 1] = n;
    return n;
end
function D.reset() D.EDGES = {}; for _, e in ipairs(D.SEED) do D.add(e, 'seed'); end end
D.reset();

-- the learned edges: kept beside the fallback log (one Lua table; a bad file is ignored)
local function routes_path() local f = FB(); return (f and f.dir() or '') .. D.FILE; end
function D.load()
    if (D.sim) then return; end
    local f = io.open(routes_path(), 'rb');
    if (f == nil) then return; end
    local s = f:read('*a'); f:close();
    local chunk = load and load(s, 'routes', 't', {}) or nil;
    local ok, t = pcall(chunk or function () return nil; end);
    if (ok and type(t) == 'table') then for _, e in ipairs(t) do D.add(e, 'seen'); end end
end
function D.save()
    if (D.sim) then return; end
    local out = { 'return {\n' };
    for from, list in pairs(D.EDGES) do
        for _, e in ipairs(list) do
            if (e.seen) then
                out[#out + 1] = ('  { from = %q, to = %q%s%s%s },\n'):format(from, e.to, e.pad and (', pad = %q'):format(e.pad) or '',
                    e.tap and (', tap = %q'):format(e.tap) or '', e.key and (', key = %q'):format(e.key) or '');
            end
        end
    end
    out[#out + 1] = '}\n';
    pcall(function () local f = io.open(routes_path(), 'wb'); if (f) then f:write(table.concat(out)); f:close(); end end);
end

-- the way from `from` to `to`: a list of edges, fewest guesses first, then fewest steps (nil: none known)
function D.plan(from, to)
    from, to = short(from), short(to);
    if (from == to) then return {}; end
    local best = { [from] = { g = 0, n = 0, path = {} } };
    local queue = { from };
    local qi = 1;
    while (qi <= #queue) do
        local at = queue[qi]; qi = qi + 1;
        local b = best[at];
        for _, e in ipairs(D.EDGES[at] or {}) do
            local g, n = b.g + (e.guess and 1 or 0), b.n + 1;
            local o = best[e.to];
            if (o == nil or g < o.g or (g == o.g and n < o.n)) then
                local p = {};
                for i, x in ipairs(b.path) do p[i] = x; end
                p[#p + 1] = e;
                best[e.to] = { g = g, n = n, path = p };
                queue[#queue + 1] = e.to;
            end
        end
    end
    return best[to] and best[to].path or nil;
end

-------------------------------------------------------------------------------- what is in front

-- the window in front: its short name ('' none) and its rows { item, text } (the model's text, else the caption)
local function front()
    local t = ui('items');
    if (type(t) ~= 'table') then return '', {}; end
    local rows, cursor = {}, nil;
    for i, r in ipairs(t) do rows[i] = { item = r.item or i, text = r.text or r.cap }; if (r.cursor) then cursor = rows[i]; end end
    local name = short(t.name);
    -- the model's painted text when the host has it (the same window in front)
    local m = ui('model');
    local w1 = type(m) == 'table' and (m[1] or (m.items and m)) or nil;
    if (w1 and short(w1.name) == name) then
        for _, it in ipairs(w1.items or {}) do
            local s = it.text;
            if (type(s) == 'string' and s ~= '' and not s:find('\239\191\189', 1, true)) then
                for _, r in ipairs(rows) do if (r.item == it.item and (r.text == nil or r.text == '')) then r.text = s; end end
            end
        end
    end
    return name, rows, cursor;
end
D.front = front;
-- the first row whose text (lower case) matches a Lua pattern
function D.row_match(rows, pat)
    for _, r in ipairs(rows or {}) do if (type(r.text) == 'string' and r.text:lower():find(pat)) then return r.item; end end
    return nil;
end
local function row_for(rows, text)
    local want = tostring(text):lower();
    for _, r in ipairs(rows) do if (type(r.text) == 'string' and r.text:lower() == want) then return r.item; end end
    return nil;
end

-------------------------------------------------------------------------------- learning by watching

D.watch = { front = '', rows = {}, cursor = nil };
--[[ each frame (fullui.lua): a window that opens over another is an edge from the row the other had its cursor on.
     windows: the open windows' short names (xi.ui.windows). Only an edge whose way is known (the row's
     text) is learned; a swap (one window for another in its place) is reported, not learned. --]]
function D.observe(windows)
    local w = D.watch;
    local t = now();
    if (t - (w.t or -1) < 0.1) then return; end   -- (ten times a second is enough to see a window open)
    w.t = t;
    local name, rows, cur = front();
    if (name == w.front) then
        if (name ~= '' and D.cur == nil) then w.cursor = cur and cur.text or nil; end
        return;
    end
    local prev, prev_cursor = w.front, w.cursor;
    D.watch = { front = name, rows = rows, cursor = cur and cur.text or nil, t = t };
    if (D.cur ~= nil or prev == '' or name == '') then return; end
    local under = false;
    for _, s in ipairs(windows or {}) do if (short(s) == prev) then under = true; end end
    if (under and type(prev_cursor) == 'string' and prev_cursor ~= '') then
        local had = D.EDGES[prev] and (function () for _, e in ipairs(D.EDGES[prev]) do if (e.to == name and e.seen) then return true; end end end)();
        if (not had) then
            D.add({ from = prev, to = name, tap = prev_cursor }, 'seen');
            D.save();
            flog(('learned: %s "%s" -> %s (the player\'s own way)'):format(prev, prev_cursor, name));
            local f = FB(); if (f) then f.edge(prev, name, 'tap', prev_cursor, true); end
        end
    elseif (not under) then
        local f = FB(); if (f) then f.edge(prev, name, 'swap', nil, false); end
    end
end

-------------------------------------------------------------------------------- the drive

D.enabled = false;    -- (r17h) the master switch (/fullui drive on, fullui.lua): off, nothing is driven
-- (r17i) on for ONE action (Items' "Try the new Drop (beta)"), the saved switch untouched: fullui's drive_sync follows
-- D.wanted the next frame (the host told as for /fullui drive on) and goes off again when the action ends (D.once_end) or
-- by itself at its deadline
D.once = nil;         -- { until_t, label }
function D.once_start(secs, label)
    D.once = { until_t = now() + (tonumber(secs) or 25), label = label };
    flog('on for one action' .. (label and (': ' .. label) or ''), true);
end
function D.once_end()
    if (D.once == nil) then return; end
    D.once = nil;
    flog('the one action is over: off again', true);
end
function D.once_on()
    if (D.once and now() > D.once.until_t) then D.once = nil; flog('the one action ran out of time: off again', true); end
    return D.once ~= nil;
end
function D.wanted(cfg_on) return cfg_on == true or D.once_on(); end
function D.available()
    if (D.sim) then if (D.sim.gate) then return D.sim.gate() == true; end return true; end
    if (D.enabled ~= true) then return false; end
    local u = xi and xi.ui;
    return u ~= nil and u.pad ~= nil and u.row_tap ~= nil and u.items ~= nil and u.hold ~= nil and u.press ~= nil;
end
function D.busy() return D.cur ~= nil; end

-- every hold the drive took, given back (keep: the one to leave held for the caller)
local function release(d, keep)
    for n in pairs(d.held or {}) do if (n ~= keep) then ui('hold', n, 0); end end
    d.held = {};
    if (keep) then d.held[keep] = true; end
end
function D.release(name)
    if (name) then ui('hold', short(name), 0); return; end
    local l = D.kept;
    D.kept = nil;
    if (l) then ui('hold', l, 0); end
end
-- a hold must be the host's own yes (a refusal: the step is not taken; the host would replace the window under the drive)
local function hold(d, n)
    if (n == '') then return true; end
    if (ui('hold', n, D.HOLD) ~= true) then return false; end
    d.held[n] = true;
    return true;
end

local function finish(d, ok, why)
    D.cur = nil;
    d.ok, d.why = ok, why;
    if (ok and d.opts.hold) then release(d, d.target); D.kept = d.target;
    else release(d, nil); end
    if (ok and d.opts.own) then ui('own', d.target); end
    -- (roe) opts.cursor: a Lua pattern on a row's text; the cursor put on that row of the target, no Enter (the game's
    -- own row_tap, cursor only): the player sees where to go and chooses it (Records of Eminence: quest00's
    -- "Current n/30", a count that changes, so a pattern and never a learned edge)
    if (ok and d.opts.cursor) then
        local _, rows = front();
        local item = D.row_match(rows, d.opts.cursor);
        if (item) then ui('row_tap', d.target, item, true); end
        flog(('cursor on %s: %s'):format(d.target, item and ('row ' .. item) or ('no row like "' .. d.opts.cursor .. '"')), true);
    end
    D.last = { ok = ok, why = why, target = d.target, t = now(), label = d.opts.label };
    flog(('%s %s%s (%.1f s, %d steps)'):format(ok and 'reached' or 'failed:', d.target, ok and '' or (': ' .. tostring(why)), now() - d.t0, d.done_n or 0), true);
    if (not ok) then local f = FB(); if (f) then f.note('drive', d.target, why, { at = d.at, steps = d.done_n, label = d.opts.label }); end end
    if (d.opts.done) then pcall(d.opts.done, ok, why); end
end

--[[ open(target, opts) -> true when a drive started (or the target is already in front), false and why.
     opts: { own = the game's window as it is at the end, hold = kept held for the caller (D.release), label = a name for
     the player, cursor = a pattern on a row's text (the cursor put there at the end, no Enter), done = function (ok, why) }.
     One drive at a time. --]]
function D.open(target, opts)
    opts = opts or {};
    target = short(target);
    if (D.cur) then return false, 'busy with ' .. D.cur.target; end
    if (not D.available()) then return false, 'this build cannot press the game\'s menus'; end
    local f = FB(); if (f) then f.mark('drive', target); end
    local at = front();
    local path = D.plan(at, target);
    if (path == nil and at ~= '') then
        return false, ('another game window is open (%s)'):format(at);
    end
    if (path == nil) then
        if (f) then f.note('no_route', target, 'no way known to it', { label = opts.label }); end
        return false, 'no way to it is known yet';
    end
    local d = { target = target, opts = opts, path = path, i = 1, t0 = now(), held = {}, opened = {}, done_n = 0 };
    D.cur = d;
    if (#path == 0) then finish(d, true, nil); return true; end
    d.st, d.t = 'act', now();
    flog(('drive to %s: %s'):format(target, (function () local s = {}; for _, e in ipairs(path) do s[#s + 1] = (e.from ~= '' and e.from or '(none)') .. (e.tap and (' "' .. e.tap .. '"') or e.pad and (' pad:' .. e.pad) or (' key:' .. tostring(e.key))) .. ' -> ' .. e.to .. (e.guess and ' (guess)' or ''); end return table.concat(s, ', '); end)()), true);
    return true;
end

function D.stop(why)
    local d = D.cur;
    if (d and d.st ~= 'back') then d.st, d.t, d.why, d.esc = 'back', now(), why or 'stopped', 0; end
end
-- (hot-flap) a game menu session's Touch Controller (the host's mode switch, not the player's off): the drive dropped where
-- it is, NOT a key pressed (D.stop backs out with Escape: that closed the game's window the session is for, and the
-- session's end brought Full UI back - Onzozo's 18:15 flap)
function D.drop(why)
    local d = D.cur;
    if (d) then finish(d, false, why or 'dropped'); end
end

-- one step, each frame while a drive runs
function D.step()
    local d = D.cur;
    if (d == nil) then return; end
    local t = now();
    local name, rows = front();
    local age = t - d.t;
    local function fail(why)
        d.why, d.at = why, (d.path[d.i] and (d.path[d.i].from .. '>' .. d.path[d.i].to)) or d.target;
        flog(('drive to %s: %s (in front: %s)'):format(d.target, why, name ~= '' and name or 'nothing'), true);
        d.st, d.t, d.esc = 'back', t, 0;
    end
    -- (r17h) the player's own hands: a finger on the game's controls, or a window this drive did not ask for in front
    -- (a trade request, an NPC, a zone change): stopped where it is, nothing more pressed, not even Escape
    if (d.st ~= 'back' and (tonumber(ui('fingers')) or 0) > 0) then
        flog(('drive to %s: stopped, your finger on the controls'):format(d.target), true);
        finish(d, false, 'stopped: your finger on the controls'); return;
    end
    if (d.st ~= 'back' and t - d.t0 > D.LIMIT) then fail('it took too long'); return; end
    if (d.st == 'act') then
        local e = d.path[d.i];
        if (name ~= e.from) then fail(('expected %s in front'):format(e.from ~= '' and e.from or 'nothing')); return; end
        if (name ~= '' and age < D.SETTLE) then return; end
        if (not (hold(d, e.from) and hold(d, e.to))) then fail('the host would not hold the game\'s menu open'); return; end
        local done;
        if (e.pad) then done = ui('pad', e.pad);
        elseif (e.key) then ui('press', e.key); done = true;
        else
            local item = row_for(rows, e.tap);
            if (item == nil) then fail(('no "%s" row in %s'):format(e.tap, e.from)); return; end
            done = ui('row_tap', e.from, item, false);
        end
        if (done ~= true) then fail(e.pad and ('the pad\'s %s button could not be pressed'):format(e.pad) or 'the game took no tap'); return; end
        d.st, d.t = 'wait', t;
    elseif (d.st == 'wait') then
        local e = d.path[d.i];
        if (name == e.to) then
            d.opened[#d.opened + 1] = name;
            d.done_n = d.done_n + 1;
            if (e.guess or not e.seen) then D.add({ from = e.from, to = e.to, pad = e.pad, tap = e.tap, key = e.key }, 'seen'); D.save();
                local f = FB(); if (f) then f.edge(e.from, e.to, e.pad and 'pad' or e.key and 'key' or 'tap', e.pad or e.key or e.tap, true); end end
            d.i = d.i + 1;
            if (d.i > #d.path) then finish(d, true, nil); return; end
            d.st, d.t = 'act', t;
        elseif (name ~= e.from and name ~= '') then
            -- another window came: the way is not what the graph says, or the game put up its own (a trade request, an
            -- NPC): (r17h) never counted as the drive's, never Escaped, never learned; stopped with it showing
            finish(d, false, ('%s came up, not %s'):format(name, e.to));
        elseif (age > D.STEP_WAIT) then fail(('%s did not open'):format(e.to)); end
    elseif (d.st == 'back') then
        -- Escape only while a window this drive opened is in front: never the player's own, never an NPC's
        local ours = false;
        for _, n in ipairs(d.opened) do if (n == name) then ours = true; end end
        if (name == '' or not ours or (d.esc or 0) >= D.ESC_MAX) then finish(d, false, d.why); return; end
        if (age >= 0.35 * (d.esc or 0)) then ui('press', 'escape'); d.esc = (d.esc or 0) + 1; end
    end
end

-- what the drive is doing, for a status line: text, driving
function D.status()
    local d = D.cur;
    if (d) then
        local l = d.opts.label or d.target;
        if (d.st == 'back') then return 'Stopped: closing the game\'s menu', true; end
        return ('Opening %s through the game\'s menu (%d of %d)'):format(l, math.min(d.i, #d.path), #d.path), true;
    end
    local l = D.last;
    if (l and now() - l.t < 5 and not l.ok) then return ('Could not open %s: %s'):format(l.label or l.target, tostring(l.why)), false; end
    return nil;
end

return D;
