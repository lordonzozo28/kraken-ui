--[[ xi_ui_roe.lua: Records of Eminence, reached as a player reaches it (Onzozo: "records of eminence is such a big thing ...
I don't see that menu anywhere").

Where it is in the game (the phone's fullui.log, 2026-12-09 09:14, the host's model of the Quests window): the Quests
window (layout quest00) is two blocks. Its rows 1 "Current" and 2 "Completed" are the quest log; under the game's own
heading "Records of Eminence" its row 3 "Current <n>/30" (the objectives set), row 4 "Objective List" (every
objective, by category) and row 5 "Vana'Bout Plaudits"; its foot shows Sparks, Unity Accolades, Deeds and the number
completed. So: the game's main menu > (its second column) > Quests > Records of Eminence.

R.open(ctx): the game's own menus only, never a window opened cold (ctx.open_driven: the menu driver on for this one
action, as the NPC Trade): the pad's Main Menu, the second column, "Quests", and the cursor put on "Current <n>/30" (no
Enter: the player chooses, Current or Objective List, with the docked cluster or a tap). The Quests window is the game's
own (Full UI's Back over it; nothing of ours is drawn over it). Where the driver cannot come on (no pad on this host,
a controller, safe mode) nothing opens and the way by hand is said (R.HOW).

Searched as "roe", "eminence", "objectives" (R.ALSO: the Menu's search, Spotlight); the Progress page's Quests tab has
it as an action. (12-11e roe2) R.go: Full UI's own RoE page (xi_pg_roe) while the RoE packets are read (xi_ui_roelive),
else this; the page keeps "The game's window" (R.open) one tap away. --]]
local R = {};

R.LABEL = 'Records of Eminence';
R.WINDOW = 'quest00';                   -- the Quests window (host FU_OPEN_OK has it; here it is only ever driven)
R.CURSOR = '^current %d+/%d+';          -- quest00 row 3, "Current 19/30" on the phone (row 1 is the quests' "Current")
R.HOW = 'The game\'s menu, then Quests: Records of Eminence is its lower half.';
R.ALSO = { 'roe', 'eminence', 'objectives', 'records', 'sparks' };   -- the words the searches know it by

R.last = nil;   -- { ok, why } the last open's end (the checks)

-- (12-11e) what the host kept of the RoE packets since login (xi.game.roe, raw), written once a session to the log
-- file only, so Onzozo's first run shows their real layout on this build: id, size and the first bytes in hex
R.dumped = false;
function R.dump_packets()
    if (R.dumped) then return; end
    R.dumped = true;
    local g = xi and xi.game;
    if (not (g and g.roe and xi.log)) then return; end
    local function hx(s) return (s:sub(1, 96):gsub('.', function (c) return string.format('%02x', c:byte()); end)); end
    for _, id in ipairs({ 0x110, 0x111 }) do
        local okp, pk = pcall(g.roe, id);
        pcall(xi.log, string.format('[fullui] roe: 0x%03x %s', id, (okp and type(pk) == 'string') and (#pk .. ' bytes ' .. hx(pk)) or 'none since login'));
    end
    local okl, list = pcall(g.roe, 0x112);
    for i, pk in ipairs((okl and type(list) == 'table') and list or {}) do pcall(xi.log, string.format('[fullui] roe: 0x112 #%d %d bytes %s', i, #pk, hx(pk))); end
end
function R.open(ctx)
    pcall(R.dump_packets);
    R.last = nil;
    if (type(ctx) ~= 'table' or type(ctx.open_driven) ~= 'function') then
        local okT, Toast = pcall(require, 'xi_ui_toast');
        if (okT and type(Toast) == 'table' and Toast.push) then pcall(Toast.push, { kind = 'info', who = R.LABEL, text = R.HOW, ttl = 6 }); end
        return false;
    end
    return ctx.open_driven(R.WINDOW, R.LABEL, { cursor = R.CURSOR, hint = R.HOW, done = function (ok, why) R.last = { ok = ok, why = why }; end });
end

-- (roe2) the Menu's, the search's and the Progress page's way in: Full UI's own page (xi_pg_roe) while its objectives
-- are read and Customize has it (cfg.roe_page ~= 'game'), else the game's window as above. -> true when something opened
R.PAGE = 'Records of Eminence';
function R.go(ctx)
    local okL, RL = pcall(require, 'xi_ui_roelive');
    local ok, why = false, 'no live module';
    if (okL and type(RL) == 'table') then ok, why = RL.page_ok(); end
    if (ok and type(ctx) == 'table' and ctx.pages and ctx.pages[R.PAGE] and ctx.pop_open) then
        R.last_go = 'page';
        ctx.pop_open(R.PAGE);
        return true;
    end
    R.last_go = 'game';
    if (okL and type(RL) == 'table' and why) then RL.say('go:' .. tostring(why), 'the Menu opens the game\'s window: ' .. tostring(why)); end
    return R.open(ctx);
end

-- does a search's text name it ("roe", "emin", "objective" ...)
function R.matches(q)
    q = tostring(q or ''):lower():gsub('^%s+', ''):gsub('%s+$', '');
    if (q == '') then return false; end
    if (R.LABEL:lower():find(q, 1, true)) then return true; end
    for _, w in ipairs(R.ALSO) do if (w:sub(1, #q) == q or q:sub(1, #w) == w) then return true; end end
    return false;
end

return R;
