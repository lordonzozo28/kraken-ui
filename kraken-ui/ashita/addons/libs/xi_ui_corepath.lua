--[[ xi_ui_corepath.lua (fixes 12-11b, Onzozo: "these basic functions like trading and interacting with NPCs need to be
extremely robust") - the core path's trace and watchdog, for a game window left to the game (the trade window, its item
list, a quantity, a shop, an NPC's menu) driven by the cluster's keys.

Trace: each cluster key on such a window and what it did, one line (fullui.log via flog), so one play session shows
every step - "core: enter on handover (cursor 1) -> inventor (cursor 1)", "core: down on inventor (cursor 1) -> cursor 2",
"core: right on handover (cursor 8) -> no change". Watchdog: CP.STUCK presses in a row with no change on the same
window: logged with the window and the keys, and the way out said once (the pad drawer's buttons drive the game too;
Back closes). It never presses anything itself.

  CP.press(name, key, cursor, now)            a key sent (cursor: the window's raw cursor item, nil unknown)
  CP.frame(name, cursor, now, flog, hint)     each frame while a game window is left to the game (name '' none):
                                              settles the last press (a change, or none after CP.WAIT s)
  CP.reset()                                  the window gone
  CP.log                                      the last 40 lines (the previews' tests read it) ]]
local CP = {};

CP.WAIT, CP.STUCK = 0.7, 3;
CP.log = {};
CP.misses, CP.pending, CP.hinted = 0, nil, {};

local function add(flog, s)
    CP.log[#CP.log + 1] = s;
    while (#CP.log > 40) do table.remove(CP.log, 1); end
    if (type(flog) == 'function') then flog(s); end
end

function CP.reset() CP.pending, CP.misses = nil, 0; end

function CP.press(name, key, cursor, now)
    -- a press on top of one not yet settled: the earlier one is settled by this one's result
    CP.pending = { name = name, key = key, cursor = cursor, t = now, keys = (CP.pending and CP.pending.keys or '') .. key .. ' ' };
end

function CP.frame(name, cursor, now, flog, hint)
    local p = CP.pending;
    if (p == nil) then return; end
    local what = nil;
    if (name ~= p.name) then what = (name == '' and 'closed') or (name .. ' (cursor ' .. tostring(cursor) .. ')');
    elseif (cursor ~= nil and p.cursor ~= nil and cursor ~= p.cursor) then what = 'cursor ' .. tostring(cursor); end
    if (what) then
        add(flog, ('core: %s on %s (cursor %s) -> %s'):format(p.key, p.name, tostring(p.cursor), what));
        CP.pending, CP.misses = nil, 0;
        return;
    end
    if (now - p.t < CP.WAIT) then return; end
    add(flog, ('core: %s on %s (cursor %s) -> no change'):format(p.key, p.name, tostring(p.cursor)));
    CP.misses = CP.misses + 1;
    local keys = p.keys;
    CP.pending = nil;
    if (CP.misses >= CP.STUCK) then
        add(flog, ('core: STUCK? %d presses with no change on %s (%s)'):format(CP.misses, p.name, keys));
        if (not CP.hinted[p.name] and type(hint) == 'function') then
            CP.hinted[p.name] = true;
            hint('Nothing moved: the pad drawer\'s buttons drive the game\'s window too; Back closes it');
        end
        CP.misses = 0;
    end
end

return CP;
