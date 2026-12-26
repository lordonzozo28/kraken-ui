--[[
  xi_ui_mode -- (r17r3, Onzozo 9 Dec: "I think we should have 3 modes for this UI") the one saved choice of how the game is
  played on this device (config/addons/fullui/mode.txt):

    touch  Touch             today's Full UI: the floating layer, the pages, the drawer pad
    pad    Touch Controller  the original layout: the classic pad and the bands, the game's own menus (Full UI off,
                             exactly as /fullui off draws)
    game   Game              nothing of ours on screen: the game's own menus, for a Bluetooth controller (gear swaps and
                             the addons keep running). Needs the app to hide the pad and the bands (xi.panel.game_mode):
                             an app without it refuses Game, nothing changed.

  It rides on the switches there already: touch is Full UI on, pad and game are Full UI off (start.txt, xi_ui_start,
  stays in step: /fullui on | off and the Utility menu's Full UI switch change the mode too). Nothing is ever sent to
  the server by a change of mode, and nothing happens before the game (xi_ui_start's rules).

  Pure (fullui.lua wires it):
    M.read(path, start_on) -> 'touch' | 'pad' | 'game'   (no file: from the Full UI choice, on -> touch, off -> pad)
    M.write(path, mode) -> ok
    M.parse(word) -> a mode or nil ('touch', 'pad', 'controller', 'game', 'classic' ...)
    M.game_ok(xi) -> whether this app can hide everything of ours
    M.plan(cur, want, io) -> { save, start, cmd, game, say, log, refused }   io = { fullui (0/1+), away, game_ok }
                                 (say: a refusal's only; a change of mode says nothing)
    M.follow(cur, saved) -> the mode after xi_ui_start saved a player's Full UI on / off ('on' | 'off')

  (strip) Touch Controller turned: a strip along the foot (the default; the picture above it) or the layout before it
  (the discs and the fans over the whole picture). The app keeps the choice (Documents/touch-land.txt; its Utility menu
  switches it too, no Lua needed); /ui land strip | classic, /ui strip:
    M.land_word(rest) -> 'strip' | 'classic' | 'ask' | nil   (nil: not a /ui land command)
    M.land_say(style) -> the line for it
--]]
local M = {};

M.ORDER = { 'touch', 'pad', 'game' };
M.NAME = { touch = 'Touch', pad = 'Touch Controller', game = 'Game only' };   -- (hot-kmenu) "Game only": never read as the Game menu button; the key stays game
M.SAYS = {
    touch = 'Tap the picture: pages, chips and a pad in a drawer',
    pad = 'The original layout: the classic pad and bands, the game\'s menus',
    game = 'Only the game and its menus, for a Bluetooth controller',
};
M.NO_GAME = 'Game mode comes with the next app update (the app must hide the pad and bands)';

local WORDS = { touch = 'touch', full = 'touch', fullui = 'touch', on = 'touch',
    pad = 'pad', controller = 'pad', classic = 'pad', original = 'pad', touchcontroller = 'pad', off = 'pad',
    game = 'game', bluetooth = 'game', plain = 'game' };
function M.parse(w)
    w = tostring(w or ''):lower():gsub('[%s_%-]', '');
    return WORDS[w];
end

function M.read(path, start_on)
    local f = path and io.open(path, 'rb');
    if (f) then
        local s = (f:read('*a') or ''):lower():match('^%s*(%a+)');
        f:close();
        if (s == 'touch' or s == 'pad' or s == 'game') then return s; end
    end
    return (start_on == false) and 'pad' or 'touch';
end

function M.write(path, m)
    if (path == nil or M.NAME[m] == nil) then return false; end
    local f = io.open(path, 'wb');
    if (f == nil) then return false; end
    f:write(m .. '\n');
    f:close();
    return true;
end

function M.game_ok(xi) return type(xi) == 'table' and type(xi.panel) == 'table' and type(xi.panel.game_mode) == 'function'; end

-- what to do to go from cur to want. io.fullui: Full UI's state now (0 off); io.away: put aside before the game (the
-- host brings it back in a zone by itself: no command now, the saved choice does it); io.game_ok: the app can hide ours
function M.plan(cur, want, io)
    io = io or {};
    local p = {};
    if (M.NAME[want] == nil) then p.refused = true; p.say = 'Mode: /ui touch | pad | game'; return p; end
    if (want == 'game' and not io.game_ok) then p.refused = true; p.say = M.NO_GAME .. '. Nothing changed.'; p.log = 'mode: game refused (no xi.panel.game_mode)'; return p; end
    local on = (tonumber(io.fullui) or 0) > 0;
    local away = (tonumber(io.away) or 0) > 0;
    p.save = want;
    p.start = (want == 'touch') and 'on' or 'off';
    if (not away) then
        if (want == 'touch' and not on) then p.cmd = '/fullui on'; end
        if (want ~= 'touch' and on) then p.cmd = '/fullui off'; end
    end
    if (io.game_ok) then p.game = (want == 'game'); end
    -- (hot-fuback, Onzozo 12 Dec: "Mode: Touch (already)" over the game's menu) a change of mode says nothing: no chat line,
    -- no toast (the screen changing is the answer); only a refusal is said (p.say above)
    p.say = nil;
    p.log = ('mode: %s -> %s%s'):format(tostring(cur), want, away and ' (before the game: from the saved choice in a zone)' or '');
    return p;
end

M.LAND = {
    strip = 'Touch Controller turned: the strip along the foot, the picture above it (/ui land classic: the discs and fans)',
    classic = 'Touch Controller turned: the discs and fans over the picture (/ui land strip: the strip along the foot)',
};
M.NO_LAND = 'The strip comes with the next app update (the app lays it out). Nothing changed.';
function M.land_word(rest)
    local w = tostring(rest or ''):lower():gsub('^%s+', ''):gsub('%s+$', ''):gsub('%s+', ' ');
    if (w == 'strip') then return 'strip'; end
    local a = w:match('^landscape%s*(.*)$') or w:match('^land%s*(.*)$');
    if (a == nil) then return nil; end
    if (a == '') then return 'ask'; end
    if (a == 'strip' or a == 'bottom' or a == 'foot' or a == 'new') then return 'strip'; end
    if (a == 'classic' or a == 'discs' or a == 'fans' or a == 'old' or a == 'before') then return 'classic'; end
    return 'ask';
end
function M.land_say(style) return M.LAND[style] or M.LAND.strip; end

-- xi_ui_start saved a change of Full UI the player made some other way (/fullui on | off, the Utility menu's switch,
-- Layout's Full UI switch): on is Touch; off is Touch Controller (Game stays Game: it is off too)
function M.follow(cur, saved)
    if (saved == 'on') then return 'touch'; end
    if (saved == 'off') then return (cur == 'game') and 'game' or 'pad'; end
    return cur;
end

return M;
