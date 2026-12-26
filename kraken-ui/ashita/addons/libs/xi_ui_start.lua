--[[
  xi_ui_start -- (r17d1) Full UI comes on by itself once the character is in the game (Onzozo, 7 Dec: "can we log into
  fullui on for now on"). A saved choice (config/addons/fullui/start.txt, 'on' unless it says 'off'): whichever way
  Full UI is turned (/fullui on | off, Layout, the Utility switch) the new state is saved, so off stays off until it
  is turned on again.

  Never before the game: it waits for the character to be in a zone (the party's first member active, named, in a
  zone, a main job) for 3 s running, so sign-in, character select and the lobby are exactly as before.
  Never with a broken layer: the self-check's needed host calls missing -> it stays off this session (one chat line,
  logged); the layer failing in its first 60 s (Full UI's auto safe mode) -> Full UI off for this session, one chat
  line, logged, and the saved choice left as it was (that off is ours, not the player's).

  Pure: S.step(st, io) is given what it needs and returns what to do; fullui.lua wires it to the game.
    local S = require('xi_ui_start')
    local st = S.new(S.read(path))
    local act = S.step(st, { now, mode, in_game, check_ok, check_why, failed })
      act.cmd   '/fullui on' | '/fullui off' (run it)     act.save  'on' | 'off' (write it)
      act.say   a chat line                              act.log   a log line
--]]

local S = {};
S.SETTLE = 3;          -- seconds in the game before it comes on (the zone in, the first frames)
S.WATCH = 60;          -- seconds after it came on by itself in which a failing layer sends it back off
S.NEEDED = { 'ui.fullui', 'panel.strip', 'panel.floating', 'panel.hits' };

function S.read(path)
    local f = path and io.open(path, 'rb');
    if (f == nil) then return true; end
    local s = f:read('*a') or '';
    f:close();
    return not s:lower():match('^%s*off');
end

function S.write(path, on)
    if (path == nil) then return false; end
    local f = io.open(path, 'wb');
    if (f == nil) then return false; end
    f:write(on and 'on\n' or 'off\n');
    f:close();
    return true;
end

-- the host calls Full UI cannot run without (a missing one: classic this session)
function S.missing(xi)
    local out = {};
    for _, n in ipairs(S.NEEDED) do
        local ns, name = n:match('^(%w+)%.(%w+)$');
        if (not (xi and xi[ns] and type(xi[ns][name]) == 'function')) then out[#out + 1] = n; end
    end
    return out;
end

function S.new(want) return { want = want ~= false, last = nil, ingame_at = nil, done = false, ours = nil, auto_at = nil, fell_back = false }; end

-- one frame. io: now (s), mode (0 off, 1+ on), in_game (bool), missing (a list, from S.missing), failed (the layer
-- went to safe mode)
function S.step(st, io)
    local act = {};
    -- (r17o) the host put Full UI aside before the game (title, character list, lobby): not the player's off, not
    -- saved; it comes back by itself in a zone (its return is not the player's on either)
    if ((tonumber(io.away) or 0) > 0) then st.last = nil; st.ingame_at = nil; return act; end
    local m = (tonumber(io.mode) or 0) > 0;
    -- a change we did not ask for is the player's: saved
    if (st.last ~= nil and m ~= st.last) then
        if (st.ours == m) then st.ours = nil;
        else
            st.want = m;
            act.save = m and 'on' or 'off';
            act.log = 'start: Full UI turned ' .. (m and 'on' or 'off') .. ' by the player (saved)';
            st.done = true;   -- (the player has it in hand: nothing more by itself this session)
        end
    end
    st.last = m;
    -- in the game for a while
    if (io.in_game) then st.ingame_at = st.ingame_at or io.now; else st.ingame_at = nil; end
    if (not st.done and st.want and not m and st.ingame_at and io.now - st.ingame_at >= S.SETTLE) then
        st.done = true;
        local miss = io.missing or {};
        if (#miss > 0) then
            act.say = 'Full UI stays off this session (this app lacks ' .. table.concat(miss, ', ') .. '); the classic screens are up.';
            act.log = 'start: not turned on, missing ' .. table.concat(miss, ', ');
        else
            act.cmd = '/fullui on';
            st.ours, st.auto_at = true, io.now;
            act.log = 'start: Full UI on after login (the saved choice)';
        end
        return act;
    end
    -- the layer failing early after it came on by itself: back to the classic screens, not saved
    if (st.auto_at and m and io.failed and not st.fell_back and io.now - st.auto_at <= S.WATCH) then
        st.fell_back = true;
        st.ours = false;
        act.cmd = '/fullui off';
        act.say = 'Full UI hit an error and is off for this session; the classic screens are up. /fullui on to try again.';
        act.log = 'start: the layer failed after the start, Full UI off this session (the saved choice kept)';
    end
    return act;
end

-- (heal) the addon host's watchdog started this Lua again (xi.watchdog(): restarts this session, why it went down):
-- what to do about it. The first restart: a small note, the layer as it was; a second or later this session: safe
-- mode (round 9's layer, nothing optional), so a fault in a fancy surface cannot loop. nil: a normal start.
function S.after_restart(n, why)
    n = tonumber(n) or 0;
    if (n <= 0) then return nil; end
    local safe = n >= 2;
    return { safe = safe,
        toast = safe and 'Full UI restarted after an error, in safe mode. /fullui safe off' or 'Full UI restarted after an error',
        log = ('start: started again by the watchdog (%d this session; it went down: %s)%s'):format(n, tostring(why or '?'), safe and '; safe mode' or '') };
end

return S;
