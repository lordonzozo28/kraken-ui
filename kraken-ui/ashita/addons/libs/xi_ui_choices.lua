--[[ xi_ui_choices.lua (fullui-choices): an NPC's event menu as a native list - every option, not the three rows the
game's window shows at a time.

Onzozo: "The choice menus is a little awkward as I have to pull up the dpad which sits on top the chat window."

The host names the menu from the zone's dialog file (host/fullui_choices.h: the NPC's line, then the menu entry after
it) and only when the letters the game drew in the window's rows agree with it (xi.ui.event_menu: title, options,
the option in the window's first row, the option under the cursor). This module turns that into the generic list's
rows (xi_ui_generic draws it: the alert card for a short yes / no, the page frame's list for a longer one) and chooses
an option the way a player does:

  - shown in the game's window now: xi.ui.pick on its row (the cursor to it, then Enter)
  - further down or up: Down / Up one at a time, each only once the game's cursor has moved (read back each frame
    from the named rows), Enter when it is on the option. 3 s without getting there: stopped, logged, nothing chosen.

Never "Choice N" and never a guess: an option with no text (one the event fills, not on screen) means the whole menu
is not ours (C.complete false) and the router's own rules take the window. No packets: keys and picks only. --]]
local C = {};

C.sim = nil;          -- the previews: an event_menu table in place of the host's
C.walk = nil;         -- a choice under way: { target, t0, last, at, presses }
C.STEP = 0.12;        -- s between key presses at the least
C.WAIT = 0.35;        -- s for the cursor to move before a key is pressed again
C.GIVE_UP = 3.0;

function C.get()
    if (C.sim) then return C.sim; end
    if (not (xi and xi.ui and xi.ui.event_menu)) then return nil; end
    local ok, m = pcall(xi.ui.event_menu);
    if (ok and type(m) == 'table' and type(m.options) == 'table' and #m.options > 0) then return m; end
    return nil;
end

-- the text of option k (1-based): the file's, else the letters read in the row that shows it (model rows)
function C.text(m, k, rows)
    local o = m.options[k];
    if (o == nil) then return nil; end
    if (o.known and o.text ~= '') then return o.text; end
    local r = k - (m.first or 1) + 1;   -- (the window's row that shows option k, when it does)
    local row = rows and rows[r];
    local t = row and row.text;
    if (type(t) == 'string' and t ~= '' and not t:find('\239\191\189', 1, true)) then return t; end
    return nil;
end

-- every option has its text: the menu is ours
function C.complete(m, rows)
    if (not m) then return false; end
    for k = 1, #m.options do if (not C.text(m, k, rows)) then return false; end end
    return true;
end

--[[ the generic list's window (xi.ui.items' shape) made of the whole menu: one row per option, item = the option's
     number, the cursor's option checked, the question as the window's question --]]
function C.items(m, rows, name)
    local t = { name = name or 'menu    query', question = m.title or '', event_menu = true };
    for k = 1, #m.options do
        t[k] = { item = k, cap = C.text(m, k, rows) or '', cursor = m.cursor == k };
    end
    return t;
end

--[[ (r17h) an option that spends or leaves (gil, buy / sell / pay, a warp, an exit) needs a second tap on it within
     4 s: the first only arms it (C.armed), never a choice --]]
C.RISKY = { 'gil', 'pay', 'buy', 'sell', 'purchase', 'trade', 'warp', 'teleport', 'leave', 'exit', 'depart', 'travel' };
C.armed = nil;        -- { k, entry, win, at }
function C.risky(m, k)
    local t = ((m.options[k] and m.options[k].text or '') .. ' ' .. (m.title or '')):lower();
    for _, w in ipairs(C.RISKY) do if (t:find(w, 1, true)) then return true; end end
    return false;
end
-- true: choose it now; false: armed (tap again)
function C.confirm(m, k, now)
    if (not C.risky(m, k)) then C.armed = nil; return true; end
    local a = C.armed;
    if (a and a.k == k and a.entry == m.entry and a.win == m.win and now - a.at <= 4) then C.armed = nil; return true; end
    C.armed = { k = k, entry = m.entry, win = m.win, at = now };
    return false;
end

--[[ choose option k. env: { now, rows (the model's rows, front window), pick(item), press(key), flog }
     (r17h) bound to the menu in front now (its window instance and dialog entry): another window, or the same window
     with another menu, stops the walk. The choice itself is always xi.ui.pick on the option's own row (the host checks
     the item and the window instance, under the crash guard); Down / Up only move the cursor, Enter is never sent. --]]
function C.choose(k, env)
    local m = C.get();
    if (not m) then return false; end
    C.walk = { target = k, t0 = env.now, at = -1, last = nil, presses = 0, win = m.win, entry = m.entry };
    if (env.flog) then env.flog(('choices: chose option %d'):format(k)); end
    return C.step(env);
end

-- one frame of a choice under way; true while walking
function C.step(env)
    local w = C.walk;
    if (not w) then return false; end
    local m = C.get();
    local now = env.now;
    local function stop(why)
        if (env.flog) then env.flog(('choices: option %d %s (%d keys)'):format(w.target, why, w.presses)); end
        C.walk = nil;
        return false;
    end
    if (not m) then return stop(w.presses > 0 and 'chosen or the menu gone' or 'not chosen: the menu is no longer named'); end
    if (m.win ~= w.win or m.entry ~= w.entry) then return stop('not chosen: another window or menu in front'); end
    if (now - w.t0 > C.GIVE_UP) then return stop('not reached in 3 s: nothing chosen'); end
    -- shown in the window now: its row's item, the cursor to it and Enter in one
    local r = w.target - (m.first or 1) + 1;
    local rows = env.rows or {};
    if (r >= 1 and r <= #rows and rows[r].item) then
        if (now - w.at < C.STEP) then return true; end
        if (env.pick) then env.pick(rows[r].item); end
        w.presses = w.presses + 1;
        return stop('picked on row ' .. r);
    end
    local cur = m.cursor;
    if (cur == nil) then return true; end   -- (the cursor on the question, or not read this frame: wait)
    if (cur == w.target) then return true; end   -- (on it but its row not read yet: wait for the row, then pick it)
    -- a key only once the last one moved the cursor (or it had time to)
    if (w.last ~= nil and w.last == cur and now - w.at < C.WAIT) then return true; end
    if (now - w.at < C.STEP) then return true; end
    env.press(cur < w.target and 'down' or 'up');
    w.presses, w.last, w.at = w.presses + 1, cur, now;
    if (w.presses > 2 * #m.options + 4) then return stop('too many keys: stopped'); end
    return true;
end

return C;
