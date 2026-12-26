--[[ xi_ui_worldtap.lua (hotfix fix2, Onzozo's 13:56 phone: a tap on empty ground with nothing targeted opened the game's
own player menu (playermo), replaced by our fan, closed by the next tap, reopened by the one after - the right edge
flickering; and the middle of the screen is for moving and the camera, where Onzozo hit things by accident).

The source: touch.c turns a quick tap on the picture into a left click (click(), CLICK_MOUSE), and the game takes a
left click on nothing as Confirm: nothing targeted, its menu on you (playermo); a target selected, its menu on that.
The click reaches the game through the addons' mouse hook (host/addons/keys.c: the 'mouse' event, e.blocked keeps a
press from the game), so Full UI decides here, in Lua, before the game sees it:

  Wt.decide(s) -> 'pass' | 'block' | 'clear', why
    s = { on = Full UI's drawer model under the Curated preset, msg = the window message (0x201 the left press),
          taken = ImGui / an addon took it already, window = a game window in front or a page / fan of ours up,
          on_game = the tap on one of the game's own windows (its chat window, a HUD window),
          u, v = the tap, 0..1 of the picture, tidx = the target (0 none),
          me = { u, v, hu, hv } the player's feet and head projected (nil: the camera not known),
          ents = { { u, v, hu, hv }... } the others near (the same), quiet = a closing tap of ours just now }
    'pass'  the game's: a press that is not a left one, Full UI not curated, a window (its rows take the click), the
            game's own windows, a tap ON yourself (the game's menu on you: our fan for self), a tap on someone else
            (the game targets them)
    'pass'  (12-11h) empty ground too: our hit test misses NPCs, so what looks empty is the game's to decide
    'block' only our own closing tap (quiet); 'clear' is no longer given
  Wt.on_body(t, u, v) -> true: (u, v) on the figure whose feet and head project to t (a box round the two) ]]
local Wt = {};
Wt.HALF_W = 0.045;   -- the body box's half width, 0..1 of the picture's width (a 44 pt finger on the inner screen)
Wt.PAD_V = 0.03;     -- above the head / below the feet
Wt.QUIET_S = 0.35;   -- a click this soon after our own closing tap: still that tap's (swallowed)

function Wt.on_body(t, u, v)
    if (type(t) ~= 'table' or t[1] == nil or t[2] == nil) then return false; end
    local hu, hv = t[3] or t[1], t[4] or (t[2] - 0.12);
    local x0, x1 = math.min(t[1], hu) - Wt.HALF_W, math.max(t[1], hu) + Wt.HALF_W;
    local y0, y1 = math.min(t[2], hv) - Wt.PAD_V, math.max(t[2], hv) + Wt.PAD_V;
    return u >= x0 and u <= x1 and v >= y0 and v <= y1;
end

function Wt.decide(s)
    s = s or {};
    if (s.msg ~= 0x201) then return 'pass', 'not a left press'; end
    if (not s.on) then return 'pass', 'not curated'; end
    if (s.taken) then return 'pass', 'taken already'; end
    if (s.quiet) then return 'block', 'our closing tap'; end
    if (s.window) then return 'pass', 'a window in front'; end
    if (s.on_game) then return 'pass', 'on a game window'; end
    local u, v = tonumber(s.u), tonumber(s.v);
    if (u == nil or v == nil) then return 'pass', 'no point'; end
    if (s.me == nil) then
        -- the camera not known: only the middle, where the player stands, may be the player
        if (math.abs(u - 0.5) < 0.08 and v > 0.35 and v < 0.8) then return 'pass', 'the middle (no camera)'; end
    elseif (Wt.on_body(s.me, u, v)) then return 'pass', 'on yourself'; end
    for _, t in ipairs(s.ents or {}) do if (Wt.on_body(t, u, v)) then return 'pass', 'on someone'; end end
    -- (12-11h, Onzozo's 15:20 phone: "can't target npcs sometimes now": dozens of "block (empty ground)" beside an NPC our
    -- projection missed) never block a world tap: what we take for empty ground goes to the game unchanged (it targets
    -- what is there, or does nothing); only our own pieces (taken, quiet) swallow a tap. No 'clear' either: the game's
    -- own click decides the target
    return 'pass', 'empty ground: the game\'s';
end

return Wt;
